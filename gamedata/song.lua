-- song.lua : data model, demo song, save/load
-- Pure Lua (works on LuaJIT / Lua 5.1 - 5.4)

local Song = {}

Song.NUM_CH   = 16
Song.MAX_PAT  = 99
Song.MAX_INS  = 64
Song.MAX_ROWS = 128
Song.NOTE_OFF = -1
Song.MAX_NOTE = 95 -- B-7

local floor = math.floor

local NAMES = { "C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-" }

function Song.noteName(n)
  if n == nil then return "..." end
  if n == Song.NOTE_OFF then return "===" end
  return NAMES[n % 12 + 1] .. floor(n / 12)
end

Song.WAVES = { "square", "pulse25", "pulse12", "saw", "tri", "sine", "noise", "sample", "multi" }

-- oscillator modules: every layer has one
Song.MODULES = { "va", "wt", "add", "fm", "sample", "gran", "morph" }
Song.MODULE_LABEL = { va = "VA", wt = "WAVETABLE", add = "ADDITIVE", fm = "FM", sample = "SAMPLE", gran = "GRANULAR",
  morph = "MORPH" }
-- GRANULAR: grain window shapes (smooth = hann-like (4x(1-x))^2, tri, square = flat with short edges)
Song.GRAIN_WINDOWS = { "smooth", "tri", "square" }
Song.MAX_GRAINS = 16
Song.MODULE_SHORT = { va = "VA", wt = "WT", add = "ADD", fm = "FM", sample = "SMP", gran = "GRN", morph = "MRF" }
Song.VA_WAVES = { "square", "pulse25", "pulse12", "saw", "tri", "sine", "noise", "draw" }
-- "draw": the oscillator's own wave, o.table = DRAW_N points in -1..1 (drawn on the instrument screen)
Song.DRAW_N = 64
function Song.drawTable(o)
  local t = o.table
  if type(t) ~= "table" or #t ~= Song.DRAW_N then
    t = {}
    for i = 1, Song.DRAW_N do t[i] = math.sin((i - 1) / Song.DRAW_N * 2 * math.pi) end
    o.table = t
  end
  return t
end
Song.NUM_VA = 6            -- oscillators in the VA module
Song.NUM_PARTIALS = 32     -- additive partials
Song.FM_RATIOS = { 0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4, 4.5, 5, 5.5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 }
Song.FM_WAVES = { "sine", "tri", "saw", "square" }

-- FM module (like FM8): 8 operators phase-modulate each other through an operator matrix.
-- fmMx[src][dst] = amount 0..100 (src == dst: feedback), fmOut[k] = operator k's level to the audio output.
-- Every operator has a ratio, fine tune, wave and its own envelope (a, d ms; s 0..100; r ms).
Song.NUM_OPS = 8
function Song.newFmOp(ratio)
  return { ratio = ratio or 1, fine = 0, wave = "sine", a = 0, d = 0, s = 100, r = 2000 }
end
function Song.defaultFm(L)
  L.fmOps = {}
  for k = 1, Song.NUM_OPS do L.fmOps[k] = Song.newFmOp(1) end
  L.fmMx = {}
  for k = 1, Song.NUM_OPS do L.fmMx[k] = { 0, 0, 0, 0, 0, 0, 0, 0 } end
  L.fmOut = { 100, 0, 0, 0, 0, 0, 0, 0 }
  L.fmMx[2][1] = 30          -- a plain 2-operator sound: operator 2 modulates operator 1
  return L
end
-- ready-made routings (they fill the matrix): mods = { {from, to}, ... }, out = carriers
Song.FM_ALGOS = {
  { name = "1 OP  (sine)", mods = {}, out = { 1 } },
  { name = "2>1", mods = { { 2, 1 } }, out = { 1 } },
  { name = "3>2>1", mods = { { 3, 2 }, { 2, 1 } }, out = { 1 } },
  { name = "2+3>1", mods = { { 2, 1 }, { 3, 1 } }, out = { 1 } },
  { name = "4>3>2>1", mods = { { 4, 3 }, { 3, 2 }, { 2, 1 } }, out = { 1 } },
  { name = "2>1  4>3", mods = { { 2, 1 }, { 4, 3 } }, out = { 1, 3 } },
  { name = "2+3+4>1", mods = { { 2, 1 }, { 3, 1 }, { 4, 1 } }, out = { 1 } },
  { name = "4>3>1  2>1", mods = { { 4, 3 }, { 3, 1 }, { 2, 1 } }, out = { 1 } },
  { name = "4>1+2+3", mods = { { 4, 1 }, { 4, 2 }, { 4, 3 } }, out = { 1, 2, 3 } },
  { name = "6>5>4>3>2>1", mods = { { 6, 5 }, { 5, 4 }, { 4, 3 }, { 3, 2 }, { 2, 1 } }, out = { 1 } },
  { name = "2>1  4>3  6>5", mods = { { 2, 1 }, { 4, 3 }, { 6, 5 } }, out = { 1, 3, 5 } },
  { name = "3>2>1  6>5>4", mods = { { 3, 2 }, { 2, 1 }, { 6, 5 }, { 5, 4 } }, out = { 1, 4 } },
  { name = "8>7>6>5>4>3>2>1", mods = { { 8, 7 }, { 7, 6 }, { 6, 5 }, { 5, 4 }, { 4, 3 }, { 3, 2 }, { 2, 1 } }, out = { 1 } },
  { name = "4>3>2>1  8>7>6>5", mods = { { 4, 3 }, { 3, 2 }, { 2, 1 }, { 8, 7 }, { 7, 6 }, { 6, 5 } }, out = { 1, 5 } },
  { name = "2>1 4>3 6>5 8>7", mods = { { 2, 1 }, { 4, 3 }, { 6, 5 }, { 8, 7 } }, out = { 1, 3, 5, 7 } },
  { name = "2..8 > 1", mods = { { 2, 1 }, { 3, 1 }, { 4, 1 }, { 5, 1 }, { 6, 1 }, { 7, 1 }, { 8, 1 } }, out = { 1 } },
  { name = "8 carriers (organ)", mods = {}, out = { 1, 2, 3, 4, 5, 6, 7, 8 } },
}
-- fill the matrix with algorithm k: modulation amounts and output levels already set are kept,
-- new ones start at 40 (modulation) and an even share of 100 (outputs); feedback stays
function Song.applyFmAlgo(L, k)
  local alg = Song.FM_ALGOS[k]
  if not alg then return end
  if not L.fmMx then Song.defaultFm(L) end
  local keep = {}
  for i = 1, Song.NUM_OPS do
    keep[i] = {}
    for j = 1, Song.NUM_OPS do
      keep[i][j] = L.fmMx[i][j]
      if i ~= j then L.fmMx[i][j] = 0 end
    end
  end
  for _, m in ipairs(alg.mods) do
    local old = keep[m[1]][m[2]]
    L.fmMx[m[1]][m[2]] = old > 0 and old or 40
  end
  local share = math.floor(100 / math.sqrt(#alg.out) + 0.5)
  local oldOut = L.fmOut
  L.fmOut = { 0, 0, 0, 0, 0, 0, 0, 0 }
  for _, c in ipairs(alg.out) do L.fmOut[c] = (oldOut[c] or 0) > 0 and oldOut[c] or share end
end
-- operators that reach the output (directly or through the ones they modulate)
function Song.fmUsed(L)
  local used, mx, out = {}, L.fmMx, L.fmOut
  for k = 1, Song.NUM_OPS do used[k] = (out[k] or 0) > 0 end
  local changed = true
  while changed do
    changed = false
    for i = 1, Song.NUM_OPS do
      if not used[i] then
        for j = 1, Song.NUM_OPS do
          if j ~= i and used[j] and mx[i][j] > 0 then used[i] = true; changed = true; break end
        end
      end
    end
  end
  return used
end
-- where the modulation envelope goes
Song.MOD_DESTS = { "wtpos", "level", "pan", "fine", "cut", "fb" }
Song.MOD_DEST_LABEL = { wtpos = "WT / MORPH POSITION", level = "LEVEL / FM DEPTH", pan = "PAN", fine = "FINE TUNE",
  cut = "FILTER CUTOFF", fb = "FM FEEDBACK" }
local MDSET = {}
for _, d in ipairs(Song.MOD_DESTS) do MDSET[d] = true end
-- filter: response type and circuit model
Song.FILTER_TYPES = { "lp", "hp", "bp", "notch" }
Song.FILTER_TYPE_LABEL = { lp = "LP", hp = "HP", bp = "BP", notch = "NOTCH" }
Song.FILTER_MODELS = { "svf", "svf24", "ladder", "ms20" }
Song.FILTER_MODEL_LABEL = { svf = "CLEAN 12dB", svf24 = "CLEAN 24dB", ladder = "LADDER 24dB", ms20 = "MS-20 12dB" }

-- LFOs: 6 per layer, routed through the modulation matrix
Song.NUM_LFO = 6
Song.LFO_WAVES = { "sine", "tri", "saw", "ramp", "square", "sh", "smooth" }
Song.LFO_WAVE_LABEL = { sine = "SIN", tri = "TRI", saw = "SAW", ramp = "RMP", square = "SQR", sh = "S&H", smooth = "SMTH" }
Song.LFO_MODES = { "retrig", "free", "once" }
Song.LFO_MODE_LABEL = { retrig = "RETRIG", free = "FREE", once = "ONE SHOT" }
-- tempo sync: length of one cycle in beats
Song.LFO_SYNCS = { "off", "4/1", "2/1", "1/1", "1/2", "1/4", "1/8", "1/16", "1/32", "1/2T", "1/4T", "1/8T", "1/16T", "1/4D", "1/8D" }
Song.LFO_SYNC_BEATS = { ["4/1"] = 16, ["2/1"] = 8, ["1/1"] = 4, ["1/2"] = 2, ["1/4"] = 1, ["1/8"] = 0.5, ["1/16"] = 0.25,
  ["1/32"] = 0.125, ["1/2T"] = 4 / 3, ["1/4T"] = 2 / 3, ["1/8T"] = 1 / 3, ["1/16T"] = 1 / 6, ["1/4D"] = 1.5, ["1/8D"] = 0.75 }
-- LFO rate 0..100 to Hz (0.05 .. 40 Hz, exponential)
function Song.lfoHz(rate) return 0.05 * 800 ^ ((rate or 0) / 100) end

function Song.newLfo(wave, rate)
  return { wave = wave or "sine", rate = rate or 50, sync = "off", delay = 0, fade = 0, phase = 0, mode = "retrig" }
end
function Song.defaultLfos()
  local t = {}
  for k = 1, Song.NUM_LFO do t[k] = Song.newLfo("sine", 50) end
  return t
end

-- modulation matrix: 6 sources (rows) x 6 destinations (columns); every cell is an amount -100..100
Song.MX_SIZE = 16

-- MORPH: the 6 VA oscillators (the ones on) are not mixed but morphed one into the next, in order. The morph
-- position u (0..1 over the sequence) moves from morphPos over morphMs (one pass through the sequence):
-- hold (stays at morphPos; the mod matrix can move it), forward 1 > 6 once, backward 6 > 1 once, loop 1 > 6 again
-- and again (the last fades into the first), loopback 6 > 1 again and again, pingpong 1 > 6 > 1 ...
Song.MORPH_MODES = { "forward", "backward", "loop", "loopback", "pingpong", "hold" }
Song.MORPH_MODE_LABEL = { forward = "FORWARD 1>6", backward = "BACKWARD 6>1", loop = "LOOP 1>6", loopback = "LOOP 6>1",
  pingpong = "PING-PONG", hold = "HOLD" }
Song.MORPH_CYCLIC = { loop = true, loopback = true }
-- u (0..1) at x = time / morph time, start = morphPos / 100 (before modulation)
function Song.morphProgress(mode, start, x)
  if mode == "hold" then return start end
  if mode == "forward" then return math.min(1, start + x) end
  if mode == "backward" then return 1 - math.min(1, start + x) end
  local t = start + x
  if mode == "loop" then return t - math.floor(t) end
  if mode == "loopback" then return 1 - (t - math.floor(t)) end
  local f = t % 2
  return f > 1 and 2 - f or f
end

-- the two oscillators under morph position u (0..1) and their weights: ja, wa, jb, wb, n (= oscillators on);
-- the same choice the engines make (engine.lua MORPH, dscore.c osc 7)
function Song.morphPair(oscs, u, cyclic)
  local on = {}
  for j = 1, #oscs do local o = oscs[j]; if o.on and o.level > 0 then on[#on + 1] = j end end
  local n = #on
  if n == 0 then return nil, 0, nil, 0, 0 end
  local x = cyclic and u * n or u * (n - 1)
  local a = math.floor(x)
  local fr = x - a
  if cyclic then a = a % n end
  if a >= n - 1 and not cyclic then a, fr = n - 1, 0 end
  local b = cyclic and (a + 1) % n or math.min(n - 1, a + 1)
  if a == b then return on[a + 1], 1, on[b + 1], 0, n end
  return on[a + 1], 1 - fr, on[b + 1], fr, n
end

-- wavetable scan: how the position travels over the scan time (x = time / scan time)
Song.SCAN_MODES = { "once", "loop", "pingpong" }
Song.SCAN_MODE_LABEL = { once = "ONE SHOT", loop = "LOOP", pingpong = "PING-PONG" }
function Song.scanProgress(mode, x)
  if mode == "loop" then return x - math.floor(x) end
  if mode == "pingpong" then local f = x % 2; return f > 1 and 2 - f or f end
  return math.min(1, x)
end
Song.MX_SOURCES = { "none", "lfo1", "lfo2", "lfo3", "lfo4", "lfo5", "lfo6", "aenv", "fenv", "penv", "menv",
  "vel", "key", "rand" }
Song.MX_SOURCE_LABEL = { none = "---", lfo1 = "LFO 1", lfo2 = "LFO 2", lfo3 = "LFO 3", lfo4 = "LFO 4", lfo5 = "LFO 5",
  lfo6 = "LFO 6", aenv = "AMP ENV", fenv = "FILT ENV", penv = "PITCH ENV", menv = "MOD ENV", vel = "VELOCITY",
  key = "KEY", rand = "RANDOM" }
Song.MX_DESTS = { "none", "pitch", "fine", "cut", "res", "drive", "level", "pan", "wtpos", "fmfb",
  "lfo1rate", "lfo2rate", "lfo3rate", "lfo4rate", "lfo5rate", "lfo6rate", "fx1", "fx2", "fx3", "fx4", "fx5", "fx6",
  "ampA", "ampD", "ampS", "ampR", "fltA", "fltD", "fltS", "fltR", "pitA", "pitD", "pitS", "pitR", "modA", "modD", "modS", "modR" }
Song.MX_DEST_LABEL = { none = "---", pitch = "PITCH", fine = "FINE", cut = "CUTOFF", res = "RESO", drive = "DRIVE",
  level = "LEVEL", pan = "PAN", wtpos = "WT/MORPH", fmfb = "FM FB",
  lfo1rate = "LFO1 RATE", lfo2rate = "LFO2 RATE", lfo3rate = "LFO3 RATE", lfo4rate = "LFO4 RATE", lfo5rate = "LFO5 RATE",
  lfo6rate = "LFO6 RATE", fx1 = "FX1 MIX", fx2 = "FX2 MIX", fx3 = "FX3 MIX", fx4 = "FX4 MIX", fx5 = "FX5 MIX", fx6 = "FX6 MIX",
  ampA = "AMP ATK", ampD = "AMP DEC", ampS = "AMP SUS", ampR = "AMP REL", fltA = "FLT ATK", fltD = "FLT DEC", fltS = "FLT SUS",
  fltR = "FLT REL", pitA = "PIT ATK", pitD = "PIT DEC", pitS = "PIT SUS", pitR = "PIT REL", modA = "MOD ATK", modD = "MOD DEC",
  modS = "MOD SUS", modR = "MOD REL" }
-- a new 16 x 16 matrix: every source has a row, the common destinations a column (rows / columns can be changed)
Song.MX_DEFAULT_SRC = { "lfo1", "lfo2", "lfo3", "lfo4", "lfo5", "lfo6", "aenv", "fenv", "penv", "menv", "vel", "key", "rand",
  "none", "none", "none" }
Song.MX_DEFAULT_DST = { "pitch", "fine", "cut", "res", "drive", "level", "pan", "wtpos", "fmfb", "lfo1rate", "fx1",
  "ampA", "ampD", "ampS", "ampR", "fltA" }
-- short names for the matrix columns
Song.MX_DEST_SHORT = { none = "---", pitch = "PITCH", fine = "FINE", cut = "CUT", res = "RESO", drive = "DRIVE", level = "LEVEL",
  pan = "PAN", wtpos = "WTPOS", fmfb = "FM FB" }
for k = 1, 6 do Song.MX_DEST_SHORT["lfo" .. k .. "rate"] = "LFO" .. k .. "R"; Song.MX_DEST_SHORT["fx" .. k] = "FX" .. k end
for pre, n in pairs({ amp = "AMP", flt = "FLT", pit = "PIT", mod = "MOD" }) do
  for _, st in ipairs({ "A", "D", "S", "R" }) do Song.MX_DEST_SHORT[pre .. st] = n .. " " .. st end
end
function Song.defaultMatrix()
  local m = { src = {}, dst = {}, amt = {} }
  for r = 1, Song.MX_SIZE do
    m.src[r], m.dst[r] = Song.MX_DEFAULT_SRC[r] or "none", Song.MX_DEFAULT_DST[r] or "none"
    m.amt[r] = {}
    for c = 1, Song.MX_SIZE do m.amt[r][c] = 0 end
  end
  return m
end

-- audio effects: up to 6 per layer, in series
Song.NUM_AFX = 6
Song.AFX_TYPES = { "off", "drive", "ring", "crush", "chorus", "flanger", "phaser", "delay", "reverb", "comp", "eq", "trem", "hall" }
Song.AFX_LABEL = { off = "OFF", drive = "DISTORTION", ring = "RING MOD", crush = "BITCRUSH", chorus = "CHORUS",
  flanger = "FLANGER", phaser = "PHASER", delay = "DELAY", reverb = "REVERB", comp = "COMPRESSOR", eq = "EQUALIZER",
  trem = "TREMOLO/PAN", hall = "HALL REVERB" }
Song.AFX_SHORT = { off = "---", drive = "DIST", ring = "RING", crush = "CRUSH", chorus = "CHOR", flanger = "FLNG",
  phaser = "PHAS", delay = "DLY", reverb = "VERB", comp = "COMP", eq = "EQ", trem = "TREM", hall = "HALL" }
-- names of p1..p4 for every type (nil = not used) and the values a new effect starts with {mix, p1, p2, p3, p4}
Song.AFX_PARAMS = {
  off = {}, drive = { "DRIVE", "TONE", "MODE", "LEVEL" }, ring = { "FREQ", "TRACK", "SHAPE" },
  crush = { "BITS", "RATE" }, chorus = { "RATE", "DEPTH", "DELAY", "WIDTH" }, flanger = { "RATE", "DEPTH", "FEEDBK", "DELAY" },
  phaser = { "RATE", "DEPTH", "FEEDBK", "STAGES" }, delay = { "TIME", "FEEDBK", "TONE", "SYNC" },
  reverb = { "SIZE", "DAMP", "WIDTH", "PRE" }, comp = { "THRESH", "RATIO", "ATTACK", "RELEASE" },
  eq = { "LOW", "MID", "HIGH", "MIDFRQ" }, trem = { "RATE", "DEPTH", "PAN", "SHAPE" },
  hall = { "TIME", "DAMP", "DIFFUSE", "MOD" },
}
Song.AFX_DEFAULTS = {
  off = { 100, 0, 0, 0, 0 }, drive = { 100, 40, 60, 0, 60 }, ring = { 50, 40, 0, 0, 0 }, crush = { 100, 50, 40, 0, 0 },
  chorus = { 50, 30, 40, 30, 80 }, flanger = { 50, 20, 60, 50, 20 }, phaser = { 50, 25, 70, 40, 50 },
  delay = { 30, 40, 40, 60, 0 }, reverb = { 30, 60, 40, 80, 0 }, comp = { 100, 50, 50, 20, 40 },
  eq = { 100, 50, 50, 50, 50 }, trem = { 100, 40, 50, 0, 0 }, hall = { 35, 55, 40, 60, 70 },
}
function Song.newAfx(t)
  t = Song.AFX_DEFAULTS[t] and t or "off"
  local d = Song.AFX_DEFAULTS[t]
  return { type = t, mix = d[1], p1 = d[2], p2 = d[3], p3 = d[4], p4 = d[5] }
end
function Song.defaultAfx()
  local t = {}
  for k = 1, Song.NUM_AFX do t[k] = Song.newAfx("off") end
  return t
end
-- rack modules: the filter is loaded when fon is true, or (fon unset) when its settings do something
function Song.filterLoaded(L)
  if L.fon ~= nil then return L.fon end
  return (L.cut or 100) < 100 or (L.fenv or 0) ~= 0 or (L.ftype or "lp") ~= "lp" or (L.fmodel or "svf") ~= "svf"
    or (L.drive or 0) > 0
end
-- an LFO is loaded when switched on or used by the matrix
function Song.lfoUsed(L, k)
  local mx = L.mx
  if not mx then return false end
  local src = "lfo" .. k
  for r = 1, Song.MX_SIZE do
    if mx.src[r] == src then for c = 1, Song.MX_SIZE do if mx.amt[r][c] ~= 0 then return true end end end
  end
  return false
end
function Song.lfoLoaded(L, k)
  local o = L.lfos and L.lfos[k]
  return o ~= nil and (o.on == true or Song.lfoUsed(L, k))
end

-- true when the layer has an effect switched on
function Song.hasAfx(L)
  local fx = L.afx
  if not fx then return false end
  for k = 1, #fx do if fx[k].type ~= "off" then return true end end
  return false
end

local FTSET, FMSET, LWSET, LMSET, MXS, MXD = {}, {}, {}, {}, {}, {}
for _, v in ipairs(Song.FILTER_TYPES) do FTSET[v] = true end
for _, v in ipairs(Song.FILTER_MODELS) do FMSET[v] = true end
for _, v in ipairs(Song.LFO_WAVES) do LWSET[v] = true end
for _, v in ipairs(Song.LFO_MODES) do LMSET[v] = true end
for _, v in ipairs(Song.MX_SOURCES) do MXS[v] = true end
for _, v in ipairs(Song.MX_DESTS) do MXD[v] = true end
local VASET, FMWSET, MODSET = {}, {}, {}
for _, w in ipairs(Song.VA_WAVES) do VASET[w] = true end
for _, w in ipairs(Song.FM_WAVES) do FMWSET[w] = true end
for _, m in ipairs(Song.MODULES) do MODSET[m] = true end

function Song.newVaOsc(wave, level, coarse, fine, on)
  return { on = on ~= false, wave = wave or "saw", level = level or 100, coarse = coarse or 0, fine = fine or 0 }
end

-- six VA oscillators: the first plays `wave`, the others are off
function Song.defaultOscs(wave)
  local t = { Song.newVaOsc(VASET[wave] and wave or "square", 100, 0, 0, true) }
  for j = 2, Song.NUM_VA do t[j] = Song.newVaOsc("saw", 100, 0, 0, false) end
  return t
end

-- a saw: partial k at 100/k
function Song.defaultPartials()
  local t = {}
  for k = 1, Song.NUM_PARTIALS do t[k] = floor(100 / k + 0.5) end
  return t
end

-- deep copy of plain data (numbers, strings, booleans, tables of them); fields starting with _ are caches
function Song.copyValue(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do
    if not (type(k) == "string" and k:sub(1, 1) == "_") then t[k] = Song.copyValue(x) end
  end
  return t
end

Song.FX = { "A", "B", "C", "D", "E", "F", "G", "H", "J", "K", "Q", "R", "S", "T", "X", "Z" }
Song.FX_DESC = {
  A = "Axx  set speed (ticks per row)",
  B = "Bxx  jump to order position xx",
  C = "Cxx  pattern break, next pattern starts at row xx",
  D = "Dxy  volume slide: x = up, y = down (per tick)",
  E = "Exx  pitch slide down (xx/16 semitone per tick)",
  F = "Fxx  pitch slide up (xx/16 semitone per tick)",
  G = "Gxx  glide to note (speed xx/16 semitone per tick)",
  H = "Hxy  vibrato: x = speed, y = depth",
  J = "Jxy  arpeggio: note, +x, +y semitones",
  K = "Kxx  cut the note after xx ticks",
  Q = "Qxx  delay the note by xx ticks",
  R = "Rxy  retrigger every y ticks (x: volume change, 1-7 up, 9-F down)",
  S = "Sxx  start sample at xx/256 of its length",
  Z = "Zxx  set track filter cutoff (00 closed - FF open)",
  T = "Txx  set tempo (BPM, hex 20-FF)",
  X = "Xxx  pan: 00 left, 80 centre, FF right",
}

local function clamp(v, lo, hi, def)
  v = tonumber(v)
  if v == nil or v ~= v then return def end
  v = floor(v)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end
Song.clamp = clamp

-------------------------------------------------------------- instruments

function Song.newInstrument(wave, name)
  local isSmp = wave == "sample" or wave == "multi"
  return Song.defaultFm({
    name = name or wave or "square",
    -- oscillator module (see Song.MODULES) and its settings
    osc = isSmp and "sample" or "va",
    oscs = Song.defaultOscs(wave),             -- VA: 6 x { on, wave, level 0..100, coarse st, fine cents }
    wt = "BASIC", wtPos = 0,                   -- WAVETABLE: table name, position 0..100
    wtScan = 0, wtScanMs = 1000,               --   position moves by wtScan (-100..100) over wtScanMs after note on
    wtScanMode = "once",                       --   once / loop (forward, again and again) / pingpong (forward, back)
    morphMode = "pingpong", morphMs = 2000,    -- MORPH (the VA oscillators morphed in order): mode, time of one pass
    morphPos = 0,                              --   start position 0..100 along the sequence
    partials = Song.defaultPartials(),         -- ADDITIVE: 32 levels 0..100
    -- FM: fmOps, fmMx, fmOut (Song.defaultFm)
    wave = isSmp and wave or "sample",         -- SAMPLE: "sample" (one file) or "multi" (SFZ / SF2)
    sample = nil,     -- file name inside samples/
    loop = false,
    root = 48,        -- note that plays a single sample at its original pitch (C-4)
    multi = nil,      -- .sfz or .sf2 file inside samples/
    preset = 1,       -- preset number for .sf2 files
    -- GRANULAR (plays grains of `sample`): position / spray (% of the sample), grain size ms, density grains/s,
    -- pitch jitter cents, scan speed % (100 = moves through the sample at its own speed), reverse chance %, window
    grPos = 30, grSpray = 10, grSize = 80, grDens = 30, grJit = 0, grScan = 0, grRev = 0, grWin = "smooth",
    vol = 48,         -- 0..64
    a = 2,            -- attack ms
    d = 200,          -- decay ms
    s = 70,           -- sustain %
    r = 120,          -- release ms
    sweep = 0,        -- pitch sweep start offset in semitones (falls to 0)
    sweepMs = 100,    -- sweep duration ms
    detune = 0,       -- cents
    pan = 0,          -- -32..32
    -- layer filter (resonant low-pass) and its envelope
    cut = 100, res = 0,                        -- cutoff 0..100 (100 = open), resonance 0..100
    fa = 0, fd = 300, fs = 0, fr = 200,        -- filter envelope (ms, %, ms)
    fenv = 0,                                  --   amount -100..100 (cutoff points)
    pa = 0, pd = 200, ps = 0, pr = 100,        -- pitch envelope
    penv = 0,                                  --   amount -48..48 semitones
    ma = 0, md = 500, ms = 0, mr = 200,        -- modulation envelope
    menv = 0, mdest = "wtpos",                 --   amount -100..100 to Song.MOD_DESTS
    ftype = "lp", fmodel = "svf",              -- filter type (Song.FILTER_TYPES) and model (Song.FILTER_MODELS)
    drive = 0, ktrack = 0,                     --   drive 0..100, key tracking 0..100 (100 = follows the key)
    lfos = Song.defaultLfos(),                 -- 6 LFOs (Song.newLfo)
    mx = Song.defaultMatrix(),                 -- modulation matrix: src[16], dst[16], amt[16][16]
    afx = Song.defaultAfx(),                   -- 6 audio effect slots (Song.newAfx)
    -- layer zone: the instrument itself is layer 1; layers 2..16 live in .layers[k]
    on = true,        -- layer plays
    keyLo = 0,        -- lowest note that plays this layer (tracker note, C-0)
    keyHi = Song.MAX_NOTE,
    velLo = 0,        -- velocity range 0..127 (the volume column 0..64 is mapped to 0..127)
    velHi = 127,
    transpose = 0,    -- semitones
  })
end

------------------------------------------------------------------ layers
Song.MAX_LAYERS = 4          -- layer 1 + 3 (more layers cost too much CPU on the Brick)
Song.OLD_MAX_LAYERS = 16     -- songs from before v0.4 could have 16: layers 5..16 are dropped when they load
Song.SOUND_FIELDS = { "osc", "oscs", "wt", "wtPos", "wtScan", "wtScanMs", "wtScanMode", "morphMode", "morphMs", "morphPos", "grPos", "grSpray", "grSize", "grDens", "grJit", "grScan", "grRev", "grWin", "partials", "fmOps", "fmMx", "fmOut",
  "wave", "sample", "loop", "root", "multi", "preset", "vol", "a", "d", "s", "r",
  "sweep", "sweepMs", "detune", "pan", "loopStart", "loopEnd",
  "cut", "res", "fa", "fd", "fs", "fr", "fenv", "pa", "pd", "ps", "pr", "penv", "ma", "md", "ms", "mr", "menv", "mdest",
  "ftype", "fmodel", "drive", "ktrack", "fon", "lfos", "mx", "afx" }
Song.ZONE_FIELDS = { "on", "keyLo", "keyHi", "velLo", "velHi", "transpose" }

-- layer k of an instrument (1 = the instrument itself). A new layer starts as a copy of layer 1's sound,
-- switched off, covering every key and velocity.
function Song.newLayer(it)
  local ly = { on = false, keyLo = 0, keyHi = Song.MAX_NOTE, velLo = 0, velHi = 127, transpose = 0 }
  for _, f in ipairs(Song.SOUND_FIELDS) do ly[f] = Song.copyValue(it[f]) end
  return ly
end

-- layer k of an instrument; with create == false a missing layer is returned as an unsaved template
function Song.getLayer(it, k, create)
  if k == 1 then return it end
  local ly = it.layers and it.layers[k]
  if ly then return ly end
  ly = Song.newLayer(it)
  if create ~= false then
    it.layers = it.layers or {}
    it.layers[k] = ly
  end
  return ly
end

-- how many layers are switched on
function Song.layerCount(it)
  local n = it.on ~= false and 1 or 0
  if it.layers then for k = 2, Song.MAX_LAYERS do if it.layers[k] and it.layers[k].on then n = n + 1 end end end
  return n
end

local function ins(t)
  local i = Song.newInstrument(t.wave, t.name)
  for k, v in pairs(t) do if k ~= "wave" then i[k] = v end end
  return i
end

function Song.defaultInstruments()
  local list = {
    ins { name = "Lead",  wave = "square",  vol = 36, a = 2,   d = 300, s = 60, r = 150 },
    ins { name = "Bass",  wave = "saw",     vol = 48, a = 1,   d = 250, s = 50, r = 60 },
    ins { name = "Kick",  wave = "sine",    vol = 64, a = 0,   d = 220, s = 0,  r = 20, sweep = 30, sweepMs = 70 },
    ins { name = "Snare", wave = "noise",   vol = 46, a = 0,   d = 170, s = 0,  r = 30 },
    ins { name = "Hat",   wave = "noise",   vol = 26, a = 0,   d = 45,  s = 0,  r = 10, pan = 8 },
    ins { name = "Pad",   wave = "tri",     vol = 40, a = 300, d = 600, s = 80, r = 700 },
    ins { name = "Pluck", wave = "pulse25", vol = 30, a = 1,   d = 150, s = 30, r = 90, pan = -10 },
    ins { name = "Bell",  wave = "sine",    vol = 44, a = 1,   d = 900, s = 0,  r = 400 },
    ins { name = "Blip",  wave = "pulse12", vol = 30, a = 0,   d = 80,  s = 0,  r = 40 },
    ins { name = "Zap",   wave = "square",  vol = 34, a = 0,   d = 140, s = 0,  r = 30, sweep = 24, sweepMs = 90 },
    ins { name = "Tom",   wave = "sine",    vol = 56, a = 0,   d = 300, s = 0,  r = 40, sweep = 12, sweepMs = 120 },
  }
  for i = #list + 1, Song.MAX_INS do list[i] = Song.newInstrument("square", "Empty") end
  return list
end

function Song.copyInstrument(src)
  return Song.copyValue(src)
end

-------------------------------------------------------------- patterns

function Song.ensureRows(pat, n)
  for r = #pat.data + 1, n do
    local row = {}
    for c = 1, Song.NUM_CH do row[c] = {} end
    pat.data[r] = row
  end
end

function Song.getPattern(s, i)
  local p = s.patterns[i]
  if not p then
    p = { rows = 64, data = {} }
    s.patterns[i] = p
  end
  Song.ensureRows(p, p.rows)
  return p
end

-- r0 is 0-based row
function Song.getCell(pat, r0, c)
  Song.ensureRows(pat, r0 + 1)
  return pat.data[r0 + 1][c]
end

function Song.cellEmpty(cell)
  return cell.note == nil and cell.ins == nil and cell.vol == nil and cell.fx == nil and cell.fxp == nil
end

function Song.patternEmpty(pat)
  for r = 1, #pat.data do
    local row = pat.data[r]
    for c = 1, Song.NUM_CH do
      if not Song.cellEmpty(row[c]) then return false end
    end
  end
  return true
end

function Song.copyPattern(pat)
  local p = { rows = pat.rows, data = {} }
  for r = 1, #pat.data do
    local row = {}
    for c = 1, Song.NUM_CH do
      local src = pat.data[r][c]
      row[c] = { note = src.note, ins = src.ins, vol = src.vol, fx = src.fx, fxp = src.fxp }
    end
    p.data[r] = row
  end
  return p
end

function Song.firstUnusedPattern(s)
  local used = {}
  for _, p in ipairs(s.order) do used[p] = true end
  for i = 1, Song.MAX_PAT do
    if not used[i] and (s.patterns[i] == nil or Song.patternEmpty(s.patterns[i])) then
      return i
    end
  end
  return nil
end

-------------------------------------------------------------- song

function Song.newTrack()
  return { vol = 64, pan = 0, cut = 100, res = 0, send = 0 }
end

function Song.newMaster()
  return { delay = 3, fb = 35, wet = 70 }
end

-- music genres a song can be tagged with (shown next to it in the FILE list); "" = not set
Song.GENRES = { "", "Pop", "Rock", "Synthwave", "Ambient", "Electronic", "Trance", "Techno", "House", "Drum & Bass",
  "Chiptune", "Acid", "Funk", "Jazz", "Ballad", "Orchestral", "Cinematic", "World", "Hip Hop", "Lo-Fi", "Metal",
  "Folk", "Experimental", "Game" }

function Song.new()
  local s = {
    name = "untitled",
    author = "",
    genre = "",
    bpm = 125,
    speed = 6,
    step = 1,
    order = { 1 },
    patterns = {},
    instruments = Song.defaultInstruments(),
    tracks = {},
    master = Song.newMaster(),
    presets = {},     -- user presets kept in the song (the factory presets live in presets.lua)
  }
  for c = 1, Song.NUM_CH do s.tracks[c] = Song.newTrack() end
  Song.getPattern(s, 1)
  return s
end

-- the demo songs live in gamedata/demos (made by tools/make_demos.lua)

-------------------------------------------------------------- save / load

local function q(v)
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) == "boolean" then return v and "true" or "false" end
  if v == nil then return "nil" end
  if type(v) == "table" then
    -- arrays (partials, VA oscillators) and small records
    local o = {}
    for i = 1, #v do o[#o + 1] = q(v[i]) end
    local keys = {}
    for k in pairs(v) do if type(k) == "string" and k:sub(1, 1) ~= "_" then keys[#keys + 1] = k end end
    table.sort(keys)
    for _, k in ipairs(keys) do o[#o + 1] = k .. "=" .. q(v[k]) end
    return "{" .. table.concat(o, ",") .. "}"
  end
  if v ~= v or v == math.huge or v == -math.huge then return "0" end
  return tostring(v)
end

local INS_FIELDS = { "name", "osc", "oscs", "wt", "wtPos", "wtScan", "wtScanMs", "wtScanMode", "morphMode", "morphMs", "morphPos", "grPos", "grSpray", "grSize", "grDens", "grJit", "grScan", "grRev", "grWin", "partials", "fmOps", "fmMx", "fmOut", "wave", "sample", "loop", "root", "multi", "preset", "vol", "a", "d", "s", "r", "sweep", "sweepMs", "detune", "pan",
  "loopStart", "loopEnd",
  "cut", "res", "fa", "fd", "fs", "fr", "fenv", "pa", "pd", "ps", "pr", "penv", "ma", "md", "ms", "mr", "menv", "mdest",
  "ftype", "fmodel", "drive", "ktrack", "fon", "lfos", "mx", "afx",
  "on", "keyLo", "keyHi", "velLo", "velHi", "transpose" }
local LAYER_FIELDS = {}
for _, f in ipairs(Song.SOUND_FIELDS) do LAYER_FIELDS[#LAYER_FIELDS + 1] = f end
for _, f in ipairs(Song.ZONE_FIELDS) do LAYER_FIELDS[#LAYER_FIELDS + 1] = f end
local TRACK_FIELDS = { "vol", "pan", "cut", "res", "send" }

-- one instrument (with its layers) as Lua table text
function Song.serializeInstrument(it)
  local o = { "{" }
  local function add(x) o[#o + 1] = x end
  for _, k in ipairs(INS_FIELDS) do
    if it[k] ~= nil then add(k .. "=" .. q(it[k]) .. ",") end
  end
  if it.layers and next(it.layers) then
    add("layers={")
    for k = 2, Song.MAX_LAYERS do
      local ly = it.layers[k]
      if ly then
        add("[" .. k .. "]={")
        for _, f in ipairs(LAYER_FIELDS) do if ly[f] ~= nil then add(f .. "=" .. q(ly[f]) .. ",") end end
        add("},")
      end
    end
    add("},")
  end
  add("}")
  return table.concat(o)
end

-- tick (optional) is called after every instrument and pattern: A.snapStep runs this in a coroutine and
-- yields there, so the undo snapshot is made a few milliseconds per frame
function Song.serialize(s, tick)
  local o = {}
  local function add(x) o[#o + 1] = x end
  add("-- DraconSynth song v2\nreturn {\n")
  add(string.format("name=%s, author=%s, genre=%s, bpm=%d, speed=%d, step=%d,\n", q(s.name), q(s.author or ""), q(s.genre or ""),
    s.bpm, s.speed, s.step or 1))
  add("order={")
  for _, p in ipairs(s.order) do add(tostring(p) .. ",") end
  add("},\ninstruments={\n")
  for i = 1, Song.MAX_INS do add(" " .. Song.serializeInstrument(s.instruments[i]) .. ",\n"); if tick then tick() end end
  -- the song's own user presets
  add("},\npresets={\n")
  for _, pr in ipairs(s.presets or {}) do add(" " .. Song.serializeInstrument(pr) .. ",\n") end
  add("},\ntracks={\n")
  for c = 1, Song.NUM_CH do
    local t = s.tracks[c]
    add(" {")
    for _, k in ipairs(TRACK_FIELDS) do add(k .. "=" .. q(t[k]) .. ",") end
    add("},\n")
  end
  add(string.format("},\nmaster={delay=%d,fb=%d,wet=%d},\n", s.master.delay, s.master.fb, s.master.wet))
  add("patterns={\n")
  for i = 1, Song.MAX_PAT do
    local p = s.patterns[i]
    if p and not Song.patternEmpty(p) then
      add(string.format(" [%d]={rows=%d, cells={\n", i, p.rows))
      for r = 1, #p.data do
        for c = 1, Song.NUM_CH do
          local cell = p.data[r][c]
          if not Song.cellEmpty(cell) then
            add(string.format("  {r=%d,c=%d", r - 1, c))
            if cell.note then add(",n=" .. cell.note) end
            if cell.ins then add(",i=" .. cell.ins) end
            if cell.vol then add(",v=" .. cell.vol) end
            if cell.fx then add(",f=" .. q(cell.fx)) end
            if cell.fxp then add(",p=" .. cell.fxp) end
            add("},\n")
          end
        end
      end
      add(" }},\n")
      if tick then tick() end
    end
  end
  add("},\n}\n")
  return table.concat(o)
end

local FXSET = {}
for _, f in ipairs(Song.FX) do FXSET[f] = true end
local WAVESET = {}
for _, w in ipairs(Song.WAVES) do WAVESET[w] = true end

-- sound and zone fields of one layer, checked and clamped (old songs have no zone fields: full range, on)
local function nearestRatio(r)
  r = tonumber(r) or 1
  local best, bd = 1, 1e9
  for _, x in ipairs(Song.FM_RATIOS) do if math.abs(x - r) < bd then best, bd = x, math.abs(x - r) end end
  return best
end
Song.nearestRatio = nearestRatio

local function readLayer(src, it)
  -- oscillator module; songs from before the modules had only "wave"
  local oldWave = WAVESET[src.wave] and src.wave or "square"
  if MODSET[src.osc] then it.osc = src.osc
  else it.osc = (oldWave == "sample" or oldWave == "multi") and "sample" or "va" end
  it.wave = (oldWave == "multi") and "multi" or "sample"
  it.oscs = Song.defaultOscs((oldWave ~= "sample" and oldWave ~= "multi") and oldWave or "square")
  if type(src.oscs) == "table" then
    for j = 1, Song.NUM_VA do
      local o = src.oscs[j]
      if type(o) == "table" then
        it.oscs[j] = Song.newVaOsc(VASET[o.wave] and o.wave or "saw", clamp(o.level, 0, 100, 100),
          clamp(o.coarse, -48, 48, 0), clamp(o.fine, -100, 100, 0), o.on == true)
        if type(o.table) == "table" then
          -- a drawn wave: DRAW_N numbers in -1..1
          local t = {}
          for i = 1, Song.DRAW_N do t[i] = clamp(o.table[i], -1, 1, 0) end
          it.oscs[j].table = t
        end
      end
    end
  end
  it.wt       = type(src.wt) == "string" and src.wt or "BASIC"
  it.wtPos    = clamp(src.wtPos, 0, 100, 0)
  it.wtScan   = clamp(src.wtScan, -100, 100, 0)
  it.wtScanMs = clamp(src.wtScanMs, 10, 10000, 1000)
  it.wtScanMode = Song.SCAN_MODE_LABEL[src.wtScanMode] and src.wtScanMode or "once"
  it.morphMode = Song.MORPH_MODE_LABEL[src.morphMode] and src.morphMode or "pingpong"
  it.morphMs  = clamp(src.morphMs, 10, 20000, 2000)
  it.morphPos = clamp(src.morphPos, 0, 100, 0)
  it.partials = Song.defaultPartials()
  if type(src.partials) == "table" then
    for k = 1, Song.NUM_PARTIALS do it.partials[k] = clamp(src.partials[k], 0, 100, 0) end
  end
  Song.defaultFm(it)
  if type(src.fmOps) == "table" then
    for k = 1, Song.NUM_OPS do
      local o, d = src.fmOps[k], it.fmOps[k]
      if type(o) == "table" then
        d.ratio = nearestRatio(o.ratio); d.fine = clamp(o.fine, -100, 100, 0)
        d.wave = FMWSET[o.wave] and o.wave or "sine"
        d.a = clamp(o.a, 0, 10000, 0); d.d = clamp(o.d, 0, 10000, 0)
        d.s = clamp(o.s, 0, 100, 100); d.r = clamp(o.r, 0, 10000, 2000)
      end
      local row = type(src.fmMx) == "table" and src.fmMx[k]
      for j = 1, Song.NUM_OPS do it.fmMx[k][j] = clamp(type(row) == "table" and row[j] or 0, 0, 100, 0) end
      it.fmOut[k] = clamp(type(src.fmOut) == "table" and src.fmOut[k] or 0, 0, 100, 0)
    end
  else
    -- songs from before the operator matrix: the layer's own oscillator becomes operator 1
    -- (Song.readInstrument folds layers that modulated it into operators 2..8)
    local o = it.fmOps[1]
    o.ratio = nearestRatio(src.fmRatio)
    o.wave = FMWSET[src.fmWave] and src.fmWave or "sine"
    it.fmMx[2][1] = 0
    it.fmMx[1][1] = clamp(src.fmFb, 0, 100, 0)
  end
  it.sample  = type(src.sample) == "string" and src.sample or nil
  it.loop    = src.loop == true
  it.root    = clamp(src.root, 0, Song.MAX_NOTE, 48)
  it.multi   = type(src.multi) == "string" and src.multi or nil
  it.preset  = clamp(src.preset, 1, 999, 1)
  it.grPos   = clamp(src.grPos, 0, 100, 30)
  it.grSpray = clamp(src.grSpray, 0, 100, 10)
  it.grSize  = clamp(src.grSize, 5, 1000, 80)
  it.grDens  = clamp(src.grDens, 1, 200, 30)
  it.grJit   = clamp(src.grJit, 0, 1200, 0)
  it.grScan  = clamp(src.grScan, -200, 200, 0)
  it.grRev   = clamp(src.grRev, 0, 100, 0)
  it.grWin   = (src.grWin == "tri" or src.grWin == "square") and src.grWin or "smooth"
  it.vol     = clamp(src.vol, 0, 64, 48)
  it.a       = clamp(src.a, 0, 5000, 2)
  it.d       = clamp(src.d, 0, 5000, 200)
  it.s       = clamp(src.s, 0, 100, 70)
  it.r       = clamp(src.r, 0, 5000, 120)
  it.sweep   = clamp(src.sweep, -48, 48, 0)
  it.sweepMs = clamp(src.sweepMs, 1, 2000, 100)
  it.detune  = clamp(src.detune, -100, 100, 0)
  it.pan     = clamp(src.pan, -32, 32, 0)
  -- sample loop in frames (1-based, inclusive); nil = the whole sample when loop is on
  it.loopStart = type(src.loopStart) == "number" and clamp(src.loopStart, 1, 1e9, 1) or nil
  it.loopEnd   = type(src.loopEnd) == "number" and clamp(src.loopEnd, 1, 1e9, 1) or nil
  it.cut  = clamp(src.cut, 0, 100, 100); it.res = clamp(src.res, 0, 100, 0)
  it.fa   = clamp(src.fa, 0, 10000, 0);  it.fd = clamp(src.fd, 0, 10000, 300)
  it.fs   = clamp(src.fs, 0, 100, 0);    it.fr = clamp(src.fr, 0, 10000, 200)
  it.fenv = clamp(src.fenv, -100, 100, 0)
  it.pa   = clamp(src.pa, 0, 10000, 0);  it.pd = clamp(src.pd, 0, 10000, 200)
  it.ps   = clamp(src.ps, 0, 100, 0);    it.pr = clamp(src.pr, 0, 10000, 100)
  it.penv = clamp(src.penv, -48, 48, 0)
  it.ma   = clamp(src.ma, 0, 10000, 0);  it.md = clamp(src.md, 0, 10000, 500)
  it.ms   = clamp(src.ms, 0, 100, 0);    it.mr = clamp(src.mr, 0, 10000, 200)
  it.menv = clamp(src.menv, -100, 100, 0)
  it.mdest = MDSET[src.mdest] and src.mdest or "wtpos"
  it.ftype  = FTSET[src.ftype] and src.ftype or "lp"
  it.fmodel = FMSET[src.fmodel] and src.fmodel or "svf"
  it.drive  = clamp(src.drive, 0, 100, 0)
  it.ktrack = clamp(src.ktrack, 0, 100, 0)
  if type(src.fon) == "boolean" then it.fon = src.fon else it.fon = nil end
  it.lfos = Song.defaultLfos()
  if type(src.lfos) == "table" then
    for k = 1, Song.NUM_LFO do
      local o, l = src.lfos[k], it.lfos[k]
      if type(o) == "table" then
        l.wave  = LWSET[o.wave] and o.wave or "sine"
        l.rate  = clamp(o.rate, 0, 100, 50)
        l.sync  = Song.LFO_SYNC_BEATS[o.sync] and o.sync or "off"
        l.delay = clamp(o.delay, 0, 10000, 0)
        l.fade  = clamp(o.fade, 0, 10000, 0)
        l.phase = clamp(o.phase, 0, 100, 0)
        l.mode  = LMSET[o.mode] and o.mode or "retrig"
        l.on    = o.on == true or nil
      end
    end
  end
  it.mx = Song.defaultMatrix()
  if type(src.mx) == "table" then
    for r = 1, Song.MX_SIZE do
      if type(src.mx.src) == "table" and MXS[src.mx.src[r]] then it.mx.src[r] = src.mx.src[r] end
      if type(src.mx.dst) == "table" and MXD[src.mx.dst[r]] then it.mx.dst[r] = src.mx.dst[r] end
      local row = type(src.mx.amt) == "table" and src.mx.amt[r]
      if type(row) == "table" then
        for c = 1, Song.MX_SIZE do it.mx.amt[r][c] = clamp(row[c], -100, 100, 0) end
      end
    end
    -- a smaller (older 6 x 6) matrix: the new rows / columns get the sources / destinations it doesn't have yet
    local function fill(list, n, defaults)
      for r = n + 1, Song.MX_SIZE do
        list[r] = "none"
        for _, d in ipairs(defaults) do
          local used = false
          for q = 1, r - 1 do if list[q] == d then used = true end end
          if not used and d ~= "none" then list[r] = d; break end
        end
      end
    end
    if type(src.mx.src) == "table" and #src.mx.src < Song.MX_SIZE then fill(it.mx.src, #src.mx.src, Song.MX_DEFAULT_SRC) end
    if type(src.mx.dst) == "table" and #src.mx.dst < Song.MX_SIZE then fill(it.mx.dst, #src.mx.dst, Song.MX_DEFAULT_DST) end
  end
  it.afx = Song.defaultAfx()
  if type(src.afx) == "table" then
    for k = 1, Song.NUM_AFX do
      local o = src.afx[k]
      if type(o) == "table" and Song.AFX_DEFAULTS[o.type] then
        local f = Song.newAfx(o.type)
        f.mix = clamp(o.mix, 0, 100, f.mix)
        for j = 1, 4 do local key = "p" .. j; f[key] = clamp(o[key], 0, 100, f[key]) end
        it.afx[k] = f
      end
    end
  end
  it.on        = src.on ~= false
  it.keyLo     = clamp(src.keyLo, 0, Song.MAX_NOTE, 0)
  it.keyHi     = clamp(src.keyHi, 0, Song.MAX_NOTE, Song.MAX_NOTE)
  it.velLo     = clamp(src.velLo, 0, 127, 0)
  it.velHi     = clamp(src.velHi, 0, 127, 127)
  it.transpose = clamp(src.transpose, -48, 48, 0)
end

-- an instrument from its table form (checked and clamped)
-- Old FM (before v0.3): an FM layer with fmTarget = k phase-modulated layer k. Such chains become operators of
-- the layer they end in (when it is an FM layer); the modulating layers are switched off.
local function convertOldFm(it, src)
  local srcL = { [1] = src }
  local any = false
  for k = 2, Song.OLD_MAX_LAYERS do
    local ls = type(src.layers) == "table" and src.layers[k]
    if type(ls) == "table" then srcL[k] = ls end
  end
  for k = 1, Song.OLD_MAX_LAYERS do
    if srcL[k] and srcL[k].osc == "fm" and (tonumber(srcL[k].fmTarget) or 0) > 0 then any = true end
  end
  if not any then return end
  local function layer(k) return k == 1 and it or (it.layers and it.layers[k]) end
  local function rootOf(k)
    local guard = 0
    while srcL[k] and srcL[k].osc == "fm" and (tonumber(srcL[k].fmTarget) or 0) > 0 and guard < Song.OLD_MAX_LAYERS do
      k = tonumber(srcL[k].fmTarget); guard = guard + 1
    end
    return k
  end
  local opOf, nOps = {}, {}
  for k = 1, Song.OLD_MAX_LAYERS do
    local s = srcL[k]
    if s and s.osc == "fm" and (tonumber(s.fmTarget) or 0) > 0 then
      local r = rootOf(k)
      local R = layer(r)
      if R and R.osc == "fm" and srcL[r] then
        nOps[r] = nOps[r] or 1
        opOf[r] = opOf[r] or { [r] = 1 }
        if nOps[r] < Song.NUM_OPS then
          nOps[r] = nOps[r] + 1
          opOf[r][k] = nOps[r]
        end
      end
      local L = layer(k)
      if L then L.on = false end
    end
  end
  for r, map in pairs(opOf) do
    local R = layer(r)
    for k, j in pairs(map) do
      if k ~= r then
        local s = srcL[k]
        local o = R.fmOps[j]
        o.ratio = nearestRatio(s.fmRatio)
        o.wave = FMWSET[s.fmWave] and s.fmWave or "sine"
        o.a = clamp(s.a, 0, 10000, 2); o.d = clamp(s.d, 0, 10000, 200)
        o.s = clamp(s.s, 0, 100, 70); o.r = clamp(s.r, 0, 10000, 120)
        R.fmMx[j][j] = clamp(s.fmFb, 0, 100, 0)
        local t = map[tonumber(s.fmTarget)]
        if t then R.fmMx[j][t] = clamp(s.vol, 0, 64, 48) end
      end
    end
  end
end

function Song.readInstrument(src)
  local it = Song.newInstrument("square", "Empty")
  it.name = type(src.name) == "string" and src.name:sub(1, 24) or it.name
  readLayer(src, it)
  if type(src.layers) == "table" then
    for k = 2, Song.MAX_LAYERS do
      local ls = src.layers[k]
      if type(ls) == "table" then
        local ly = {}
        readLayer(ls, ly)
        it.layers = it.layers or {}
        it.layers[k] = ly
      end
    end
  end
  convertOldFm(it, src)
  return it
end

function Song.deserialize(str)
  local chunk, err
  if setfenv and loadstring then
    chunk, err = loadstring(str, "song")
    if chunk then setfenv(chunk, {}) end
  else
    chunk, err = load(str, "song", "t", {})
  end
  if not chunk then return nil, err end
  local ok, t = pcall(chunk)
  if not ok or type(t) ~= "table" then return nil, "not a song file" end

  local s = Song.new()
  s.patterns = {}
  s.name  = type(t.name) == "string" and t.name or "untitled"
  s.author = type(t.author) == "string" and t.author:sub(1, 40) or ""
  s.genre = type(t.genre) == "string" and t.genre:sub(1, 16) or ""
  s.bpm   = clamp(t.bpm, 32, 255, 125)
  s.speed = clamp(t.speed, 1, 31, 6)
  s.step  = clamp(t.step, 0, 16, 1)

  s.order = {}
  if type(t.order) == "table" then
    for _, p in ipairs(t.order) do s.order[#s.order + 1] = clamp(p, 1, Song.MAX_PAT, 1) end
  end
  if #s.order == 0 then s.order = { 1 } end

  if type(t.instruments) == "table" then
    for i = 1, Song.MAX_INS do
      local src = t.instruments[i]
      if type(src) == "table" then s.instruments[i] = Song.readInstrument(src) end
    end
  end
  s.presets = {}
  if type(t.presets) == "table" then
    for _, src in ipairs(t.presets) do
      if type(src) == "table" and #s.presets < 256 then s.presets[#s.presets + 1] = Song.readInstrument(src) end
    end
  end

  if type(t.tracks) == "table" then
    for c = 1, Song.NUM_CH do
      local src = t.tracks[c]
      if type(src) == "table" then
        s.tracks[c] = {
          vol = clamp(src.vol, 0, 64, 64), pan = clamp(src.pan, -32, 32, 0),
          cut = clamp(src.cut, 0, 100, 100), res = clamp(src.res, 0, 100, 0), send = clamp(src.send, 0, 100, 0),
        }
      end
    end
  end
  if type(t.master) == "table" then
    s.master = { delay = clamp(t.master.delay, 1, 48, 3), fb = clamp(t.master.fb, 0, 95, 35), wet = clamp(t.master.wet, 0, 100, 70) }
  end

  if type(t.patterns) == "table" then
    for idx, src in pairs(t.patterns) do
      local i = tonumber(idx)
      if i and i >= 1 and i <= Song.MAX_PAT and type(src) == "table" then
        local p = Song.getPattern(s, floor(i))
        p.rows = clamp(src.rows, 1, Song.MAX_ROWS, 64)
        Song.ensureRows(p, p.rows)
        if type(src.cells) == "table" then
          for _, e in ipairs(src.cells) do
            local r, c = clamp(e.r, 0, Song.MAX_ROWS - 1, 0), clamp(e.c, 1, Song.NUM_CH, 1)
            local cell = Song.getCell(p, r, c)
            if e.n then cell.note = clamp(e.n, -1, Song.MAX_NOTE, nil) end
            if e.i then cell.ins = clamp(e.i, 1, Song.MAX_INS, nil) end
            if e.v then cell.vol = clamp(e.v, 0, 64, nil) end
            if FXSET[e.f] then cell.fx = e.f end
            if e.p then cell.fxp = clamp(e.p, 0, 255, 0) end
          end
        end
      end
    end
  end
  for _, p in ipairs(s.order) do Song.getPattern(s, p) end
  return s
end

return Song
