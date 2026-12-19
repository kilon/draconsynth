-- synth.lua : single-cycle tables for the oscillator modules.
--   wavetables  - 256 built-in tables (16 frames each; 10 here, 246 more in wavetables.lua) and WAV files
--                 from samples/wavetables/ (Serum style: 2048-sample frames; 256-sample frames work too)
--   additive    - one cycle made from a layer's 32 partials
-- Tables are N = 256 samples, stored 0..N with t[N] = t[0] so lookups can interpolate without wrapping.
-- Pure Lua (FFI float arrays when LuaJIT has them). Tables are built the first time they are needed.
local Song = require("song")

local Synth = {}
local floor, sin, pi, abs, max, min, exp = math.floor, math.sin, math.pi, math.abs, math.max, math.min, math.exp
local TWO_PI = 2 * pi
local N = 256
local FRAMES = 16
Synth.N, Synth.FRAMES = N, FRAMES

local hasFFI, ffi = pcall(require, "ffi")
local function newTable()
  if hasFFI then return ffi.new("float[?]", N + 1) end
  local t = {}
  for i = 0, N do t[i] = 0 end
  return t
end

-- one cycle from harmonic amplitudes (amps[k] for harmonic k; phase "cos" for cosine terms), normalised to peak 1
local SIN = {}
for i = 0, N - 1 do SIN[i] = sin(TWO_PI * i / N) end
local function fromHarmonics(amps, cosine)
  local t = newTable()
  local peak = 0
  local top = 0
  for k in pairs(amps) do if type(k) == "number" and k > top then top = k end end
  top = math.min(top, N / 2 - 1)
  for i = 0, N - 1 do
    local s = 0
    for k = 1, top do
      local a = amps[k]
      if a and a ~= 0 then
        local idx = (k * i + (cosine and N / 4 or 0)) % N
        s = s + a * SIN[idx]
      end
    end
    t[i] = s
    if abs(s) > peak then peak = abs(s) end
  end
  if peak > 0 then for i = 0, N - 1 do t[i] = t[i] / peak end end
  t[N] = t[0]
  return t
end
Synth.fromHarmonics = fromHarmonics

-- one cycle from a function of the phase 0..1 (for shapes that are easier to write directly)
local function fromFunction(fn)
  local t = newTable()
  local peak = 0
  for i = 0, N - 1 do
    local s = fn(i / N)
    t[i] = s
    if abs(s) > peak then peak = abs(s) end
  end
  if peak > 0 then for i = 0, N - 1 do t[i] = t[i] / peak end end
  t[N] = t[0]
  return t
end
Synth.fromFunction = fromFunction

------------------------------------------------------------------ built-in wavetables

local H = 48 -- harmonics used for the bright shapes

local function sawAmps(n) local a = {} for k = 1, n do a[k] = 1 / k end return a end
local function squareAmps(n) local a = {} for k = 1, n do a[k] = (k % 2 == 1) and 1 / k or 0 end return a end
local function triAmps(n)
  local a = {}
  for k = 1, n do a[k] = (k % 2 == 1) and (((k - 1) / 2) % 2 == 0 and 1 or -1) / (k * k) or 0 end
  return a
end
local function mix(a, b, f)
  local o = {}
  for k = 1, max(#a, #b) do o[k] = (a[k] or 0) * (1 - f) + (b[k] or 0) * f end
  return o
end
local function gauss(k, c, w) return exp(-((k - c) / w) ^ 2) end

-- each entry: name and a function frame position (0..1) -> table
Synth.TABLES = {
  { name = "BASIC", desc = "sine > triangle > saw > square", frame = function(f)
    local shapes = { { 1 }, triAmps(H), sawAmps(H), squareAmps(H) }
    local x = f * 3
    local i = min(2, floor(x))
    return fromHarmonics(mix(shapes[i + 1], shapes[i + 2], x - i))
  end },
  { name = "PWM", desc = "pulse width 50% > 5%", frame = function(f)
    local w = 0.5 - 0.45 * f
    local a = {}
    for k = 1, H do a[k] = sin(pi * k * w) / k end
    return fromHarmonics(a, true)
  end },
  { name = "HARMONIC", desc = "adds harmonics one by one", frame = function(f)
    local n = 1 + floor(f * 31 + 0.5)
    local a = {}
    for k = 1, n do a[k] = 1 / math.sqrt(k) end
    return fromHarmonics(a)
  end },
  { name = "FORMANT", desc = "a resonant peak sweeps up", frame = function(f)
    local c = 2 + f * 22
    local a = { 0.6 }
    for k = 2, H do a[k] = gauss(k, c, 2.2) / math.sqrt(k) * 3 end
    return fromHarmonics(a)
  end },
  { name = "VOCAL", desc = "vowels A E I O U", frame = function(f)
    local V = { { 7, 11 }, { 4, 17 }, { 3, 21 }, { 5, 8 }, { 3, 7 } }
    local x = f * 4
    local i = min(3, floor(x))
    local fr = x - i
    local f1 = V[i + 1][1] * (1 - fr) + V[i + 2][1] * fr
    local f2 = V[i + 1][2] * (1 - fr) + V[i + 2][2] * fr
    local a = {}
    for k = 1, H do a[k] = (0.25 / k + gauss(k, f1, 1.3) + 0.6 * gauss(k, f2, 1.8)) end
    return fromHarmonics(a)
  end },
  { name = "ORGAN", desc = "drawbar mixes", frame = function(f)
    local bars = { 1, 2, 3, 4, 6, 8, 10, 12, 16 }
    local a = {}
    for j, k in ipairs(bars) do
      local w = (j == 1) and 1 or max(0, min(1, f * 9 - (j - 2))) * (1 / (1 + j * 0.15))
      a[k] = w
    end
    return fromHarmonics(a)
  end },
  { name = "BELL", desc = "sparse bright partials", frame = function(f)
    local parts = { 1, 3, 5, 8, 12, 17, 23, 30, 38 }
    local a = {}
    for j, k in ipairs(parts) do a[k] = (j == 1) and 1 or (0.7 ^ j) * (0.2 + f * 1.6) end
    return fromHarmonics(a)
  end },
  { name = "FOLD", desc = "a sine folded harder and harder", frame = function(f)
    local g = 1 + f * 7
    return fromFunction(function(x) return sin(g * sin(TWO_PI * x)) end)
  end },
  { name = "SYNC", desc = "hard-synced saw, sync ratio 1 > 8", frame = function(f)
    local r = 1 + f * 7
    return fromFunction(function(x) local y = (x * r) % 1; return 2 * y - 1 end)
  end },
  { name = "DIGITAL", desc = "random spectra, seeded", frame = function(f)
    local seed = floor(f * 15 + 0.5) * 7919 + 17
    local a = {}
    for k = 1, 40 do
      seed = (seed * 1103515245 + 12345) % 2147483648
      a[k] = ((seed % 1000) / 1000) ^ 3 / (1 + k * 0.08)
    end
    a[1] = 0.5
    return fromHarmonics(a)
  end },
}
-- the first 10 are the classic tables; wavetables.lua adds 246 more in families (256 in all)
for _, t in ipairs(Synth.TABLES) do t.family = "CLASSIC" end
for _, t in ipairs(require("wavetables")(Synth)) do Synth.TABLES[#Synth.TABLES + 1] = t end
Synth.TABLE_BY_NAME = {}
for i, t in ipairs(Synth.TABLES) do
  assert(not Synth.TABLE_BY_NAME[t.name], "two wavetables named " .. t.name)
  Synth.TABLE_BY_NAME[t.name] = i
end
-- families in order of first appearance
Synth.FAMILIES = {}
do
  local seen = {}
  for _, t in ipairs(Synth.TABLES) do
    if not seen[t.family] then seen[t.family] = true; Synth.FAMILIES[#Synth.FAMILIES + 1] = t.family end
  end
end

local cache = {}
-- frames of a table: { [0..FRAMES-1] = table, n = frame count }
-- name: a built-in name or "file:<path inside samples/>"; loadAudio(rel) loads WAVs for file tables
function Synth.getTable(name, loadAudio)
  local c = cache[name]
  if c then return c end
  local def = Synth.TABLES[Synth.TABLE_BY_NAME[name] or 1]
  if type(name) == "string" and name:sub(1, 5) == "file:" and loadAudio then
    c = Synth.fileTable(loadAudio("samples/" .. name:sub(6)))
  end
  if not c then
    c = { n = FRAMES }
    for fi = 0, FRAMES - 1 do c[fi] = def.frame(fi / (FRAMES - 1)) end
  end
  cache[name] = c
  return c
end

-- a WAV as a wavetable: frames of 2048 (Serum) or 256 samples, otherwise the whole file is one cycle
function Synth.fileTable(smp)
  if not smp or smp.len < 32 then return nil end
  local len = smp.len
  local fl = (len % 2048 == 0) and 2048 or ((len % 256 == 0) and 256 or len)
  local nf = min(64, floor(len / fl))
  local c = { n = nf }
  for fi = 0, nf - 1 do
    c[fi] = fromFunction(function(x) return smp.data[1 + fi * fl + floor(x * fl)] or 0 end)
  end
  return c
end

function Synth.forget(name) cache[name] = nil end

------------------------------------------------------------------ additive

-- the cycle for a layer's partials; cached on the layer until the partials change
function Synth.additiveTable(L)
  local p = L.partials
  local key = table.concat(p, ",")
  if L._addKey == key and L._addTbl then return L._addTbl end
  local amps = {}
  for k = 1, Song.NUM_PARTIALS do amps[k] = (p[k] or 0) / 100 end
  local t = fromHarmonics(amps)
  L._addKey, L._addTbl = key, t
  return t
end

-- shapes for the ADDITIVE module's buttons
Synth.PARTIAL_SHAPES = {
  { name = "SAW", fn = function(k) return 100 / k end },
  { name = "SQR", fn = function(k) return k % 2 == 1 and 100 / k or 0 end },
  { name = "TRI", fn = function(k) return k % 2 == 1 and 100 / (k * k) or 0 end },
  { name = "SINE", fn = function(k) return k == 1 and 100 or 0 end },
  { name = "ORGAN", fn = function(k) local d = { [1] = 100, [2] = 80, [3] = 60, [4] = 50, [6] = 40, [8] = 35 } return d[k] or 0 end },
  { name = "BELL", fn = function(k) local d = { [1] = 100, [3] = 55, [5] = 40, [8] = 50, [12] = 35, [17] = 30, [23] = 20 } return d[k] or 0 end },
  { name = "CLEAR", fn = function(k) return k == 1 and 100 or 0 end },
}
function Synth.applyShape(L, i)
  local sh = Synth.PARTIAL_SHAPES[i]
  for k = 1, Song.NUM_PARTIALS do L.partials[k] = floor(sh.fn(k) + 0.5) end
end

return Synth
