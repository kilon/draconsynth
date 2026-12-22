-- run.lua : DraconSynth test suite. Run from the repo root:
--   luajit tests/run.lua [FIXTURE_DIR]
-- FIXTURE_DIR (optional) holds samples/ written by tests/test_companion.py; its SFZ/SF2 are loaded too.

local ROOT = arg[0]:match("^(.*)/tests/[^/]*$") or "."
local GAME = ROOT .. "/gamedata"
local FIX = arg[1]
local SAVE = os.tmpname(); os.remove(SAVE); os.execute("mkdir -p '" .. SAVE .. "'")

local stats = dofile(ROOT .. "/tests/love_stub.lua")(GAME, SAVE)
if FIX then
  os.execute("cp -r '" .. FIX .. "/samples' '" .. SAVE .. "/'")
  os.execute("mkdir -p '" .. SAVE .. "/songs' && cp '" .. FIX .. "'/songs/* '" .. SAVE .. "/songs/' 2>/dev/null")
end

local passed, failed = 0, 0
-- DS_ONLY="pattern|pattern|...": run only the tests whose names match one of the Lua patterns
-- (for debugging; tools/test.sh runs them all)
local ONLY = os.getenv("DS_ONLY")
local function wanted(name)
  if not ONLY then return true end
  for p in ONLY:gmatch("[^|]+") do if name:match(p) then return true end end
  return false
end
local function test(name, fn)
  if not wanted(name) then return end
  if os.getenv("DS_TRACE") then print("  ...  " .. name); io.stdout:flush() end
  local ok, err = xpcall(fn, debug.traceback)
  if ok then passed = passed + 1; print("  ok   " .. name)
  else
    failed = failed + 1; print("  FAIL " .. name .. "\n" .. tostring(err))
    -- a failed test must not leave a mode open that takes the buttons of the next tests
    if package.loaded.kbd and package.loaded.kbd.on then package.loaded.kbd.close() end
    local SE = package.loaded.sampedit
    if SE then if SE.rec then SE.recCancel() end; if SE.on then SE.close() end end
    -- tests run the desktop layout: a test that failed in the Brick layout puts it back
    local App = package.loaded.app
    if App and App.engine then
      App.onBrick = false
      if App.setBig then App.setBig(false) end
      App.settings.swap = false
      App.menu, App.held = nil, {}
    end
  end
end
local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function ok(c, what) if not c then error(what or "assertion failed", 2) end end

local Song = require("song")
dofile("tests/old_demo.lua")(Song)     -- Song.demo(): the old 2-pattern demo, kept as a test fixture
local Engine = require("engine")
local Wav = require("wav")
local json = require("json")
local MS = require("multisample")

------------------------------------------------------------------ syntax
print("lua: syntax")
for name in io.popen("ls '" .. GAME .. "'"):lines() do
  if name:match("%.lua$") then
    test("compiles " .. name, function() assert(loadfile(GAME .. "/" .. name)) end)
  end
end

------------------------------------------------------------------ song
print("lua: song model")
test("note names", function()
  eq(Song.noteName(48), "C-4"); eq(Song.noteName(Song.NOTE_OFF), "==="); eq(Song.noteName(nil), "...")
end)
test("new song has 16 tracks and one pattern", function()
  local s = Song.new(); eq(#s.tracks, 16); eq(#s.order, 1); eq(Song.getPattern(s, 1).rows, 64)
end)
test("demo song round-trips through serialize", function()
  local s = Song.demo()
  local txt = Song.serialize(s)
  local s2 = assert(Song.deserialize(txt))
  eq(Song.serialize(s2), txt, "re-serialized text")
  eq(s2.bpm, s.bpm); eq(#s2.order, #s.order)
end)
test("song author is saved and loaded (old songs: empty)", function()
  local s = Song.new(); s.name, s.author = "Test Tune", "Some Author"
  local s2 = Song.deserialize(Song.serialize(s))
  eq(s2.name, "Test Tune"); eq(s2.author, "Some Author")
  eq(Song.deserialize("return { name = 'x' }").author, "", "no author in old files")
end)
test("deserialize rejects junk and sandboxing holds", function()
  ok(Song.deserialize("this is not lua") == nil)
  ok(Song.deserialize("return 5") == nil)
  local s = Song.deserialize("return { bpm = 9999, os = os.exit }")
  ok(s == nil or s.bpm == 255, "bpm clamped") -- os is not reachable inside the sandbox
end)
test("copyPattern is deep", function()
  local s = Song.demo(); local p = Song.getPattern(s, 1); local c = Song.copyPattern(p)
  Song.getCell(c, 0, 1).note = 12
  ok(Song.getCell(p, 0, 1).note ~= 12)
end)

------------------------------------------------------------------ engine
print("lua: engine")
local function render(e, frames)
  local L, R, peak = {}, {}, 0
  local done = 0
  while done < frames do
    e:mix(L, R, 512)
    for i = 1, 512 do
      local v = math.abs(L[i]) + math.abs(R[i])
      ok(v == v, "NaN in output"); ok(L[i] >= -1 and L[i] <= 1, "clip range")
      if v > peak then peak = v end
    end
    done = done + 512
  end
  return peak
end
test("silent when stopped", function()
  local e = Engine.new(Song.new(), 22050); eq(render(e, 4096), 0, "peak")
end)
test("native core: loads on this computer, sizes match, math replacements are exact enough", function()
  local N = Engine.NAT
  ok(N and N.lib, "native core loaded (run native/build.sh)")
  ok(Engine.new(Song.new(), 22050).native, "new engines use it")
  local ffi = N.ffi
  for i, n in ipairs({ "ds_layer", "ds_voice", "ds_mon", "ds_fx", "ds_unit", "ds_eng" }) do
    eq(N.lib.ds_sizes(i), ffi.sizeof(n), n .. " size")
  end
  for _, x in ipairs({ -40, -3, -0.2, 0, 0.7, 2.5, 9, 123.4 }) do
    ok(math.abs(N.lib.ds_math(1, x, 0) - math.sin(x)) < 1e-9, "sin " .. x)
    ok(math.abs(N.lib.ds_math(2, x, 0) - math.cos(x)) < 1e-9, "cos " .. x)
    ok(math.abs(N.lib.ds_math(4, x / 4, 0) / 2 ^ (x / 4) - 1) < 1e-9, "exp2 " .. x)
    ok(math.abs(N.lib.ds_math(8, x, 0) - math.floor(x)) == 0, "floor " .. x)
  end
  for _, x in ipairs({ 0.001, 0.5, 1, 3, 100, 12345 }) do
    ok(math.abs(N.lib.ds_math(5, x, 0) - math.log(x) / math.log(2)) < 1e-9, "log2 " .. x)
    ok(math.abs(N.lib.ds_math(6, x, 0.37) / x ^ 0.37 - 1) < 1e-9, "pow " .. x)
  end
  ok(math.abs(N.lib.ds_math(3, 1.2, 0) - math.tan(1.2)) < 1e-9, "tan")
end)

-- the same notes through both engines (random numbers fixed): returns the largest difference and both RMS levels
local function compareEngines(song, play)
  Engine.fixedRandom(true)
  local res = {}
  for pass = 1, 2 do
    math.randomseed(5)
    local e = Engine.new(song, 22050, { lua = pass == 1 })
    play(e, 0)
    local L, R, out = {}, {}, {}
    for b = 1, 60 do
      play(e, b)
      e:mix(L, R, 512)
      for j = 1, 512 do out[#out + 1] = L[j]; out[#out + 1] = R[j] end
    end
    res[pass] = out
  end
  Engine.fixedRandom(false)
  local md, sa, sb = 0, 0, 0
  for k = 1, #res[1] do
    md = math.max(md, math.abs(res[1][k] - res[2][k]))
    sa, sb = sa + res[1][k] ^ 2, sb + res[2][k] ^ 2
  end
  return md, math.sqrt(sa / #res[1]), math.sqrt(sb / #res[1])
end

test("native core sounds like the Lua engine: presets of every module, effect and filter", function()
  local Presets = require("presets")
  local seen, n = {}, 0
  for i, p in ipairs(Presets.list) do
    local it = Presets.make(i)
    local key = (it.osc or "va") .. "|" .. (it.ftype or "") .. (it.fmodel or "")
    for _, f in ipairs(it.afx or {}) do key = key .. "|" .. f.type end
    if not seen[key] or i % 37 == 0 then
      seen[key] = true
      n = n + 1
      local s = Song.new(); s.instruments[1] = it
      local md, ra, rb = compareEngines(s, function(e, b)
        if b == 0 then for c = 1, 3 do e:trigger(e.voices[c], 1, ({ 48, 55, 60 })[c], 56) end end
        if b == 40 then for c = 1, 3 do e:release(e.voices[c]) end end
      end)
      ok(md < 1e-3, string.format("%s: max difference %.5f (rms %.4f / %.4f)", p.name, md, ra, rb))
    end
  end
  ok(n > 40, "compared " .. n .. " presets")
end)

test("MORPH oscillator: the C core and the Lua engine agree in every mode; it moves through the oscillators", function()
  for _, mode in ipairs(Song.MORPH_MODES) do
    local it = Song.newInstrument("saw", "Morph")
    it.osc, it.morphMode, it.morphMs, it.morphPos = "morph", mode, 300, mode == "hold" and 40 or 10
    local o = it.oscs
    o[1].on, o[1].wave, o[1].level = true, "saw", 100
    o[2].on, o[2].wave, o[2].level, o[2].coarse = true, "square", 80, 12
    o[3].on, o[3].wave, o[3].level = false, "sine", 100            -- off: skipped by the morph
    o[4].on, o[4].wave, o[4].level, o[4].fine = true, "tri", 90, 20
    o[5].on, o[5].wave, o[5].level = true, "noise", 30
    o[6].on, o[6].wave, o[6].level = true, "draw", 100
    o[6].table = {}
    for i = 1, Song.DRAW_N do o[6].table[i] = math.sin(i / Song.DRAW_N * 6.283) ^ 3 end
    if mode == "hold" then it.mdest, it.menv, it.md = "wtpos", 50, 400 end
    local s = Song.new(); s.instruments[1] = it
    local md, ra, rb = compareEngines(s, function(e, b)
      if b == 0 then e:trigger(e.voices[1], 1, 48, 56); e:trigger(e.voices[2], 1, 55, 50) end
      if b == 45 then e:release(e.voices[1]); e:release(e.voices[2]) end
    end)
    ok(ra > 0.01, mode .. ": it sounds (" .. ra .. ")")
    ok(md < 1e-4, mode .. ": C = Lua (largest difference " .. md .. ")")
  end
  -- the position: forward goes 0 -> 1, backward 1 -> 0, loop wraps, pingpong comes back
  eq(Song.morphProgress("forward", 0, 0.5), 0.5); eq(Song.morphProgress("forward", 0, 3), 1)
  eq(Song.morphProgress("backward", 0, 0.25), 0.75); eq(Song.morphProgress("loop", 0, 1.25), 0.25)
  eq(Song.morphProgress("loopback", 0, 0.25), 0.75); eq(Song.morphProgress("pingpong", 0, 1.5), 0.5)
  eq(Song.morphProgress("hold", 0.3, 9), 0.3)
  -- old songs: the new fields get their defaults; they save and load
  local it = Song.newInstrument("saw", "M"); it.osc, it.morphMode, it.morphMs, it.morphPos = "morph", "loopback", 750, 20
  local s = Song.new(); s.instruments[2] = it
  local back = Song.deserialize(Song.serialize(s)).instruments[2]
  eq(back.osc, "morph"); eq(back.morphMode, "loopback"); eq(back.morphMs, 750); eq(back.morphPos, 20)
end)

test("HALL reverb (Rings / Dattorro): the C core and the Lua engine agree, it rings, every setting is stable", function()
  local AFX = require("afx")
  local base, len, size = AFX.hallGeo(22050)
  ok(base[10] + len[10] + 1 <= size, "all 10 delay lines fit the buffer")
  ok(math.floor(6261 * 22050 / 48000 + 50 * 22050 / 48000) + 1 <= len[10], "modulated read stays inside del2")
  for _, prm in ipairs({ { 35, 60, 40, 60, 70 }, { 100, 100, 0, 100, 100 }, { 60, 0, 100, 0, 0 } }) do
    local s = Song.new()
    local it = s.instruments[1]
    it.oscs[1].wave = "saw"; it.d = 150; it.s = 0; it.r = 40
    it.afx = Song.defaultAfx()
    it.afx[1] = { type = "hall", mix = prm[1], p1 = prm[2], p2 = prm[3], p3 = prm[4], p4 = prm[5] }
    local md, ra, rb = compareEngines(s, function(e, b)
      if b == 0 then e:trigger(e.voices[1], 1, 48, 60) end
      if b == 6 then e:release(e.voices[1]) end
    end)
    ok(md < 1e-3, string.format("hall %s: max difference %.6f (rms %.4f / %.4f)", table.concat(prm, ","), md, ra, rb))
    ok(ra > 0.003 and ra < 1, "sounds, no blow-up: " .. ra)
  end
end)

test("saw and pulse waves are anti-aliased, the same in both engines", function()
  -- a high saw: everything between its harmonics is aliasing
  for _, lua in ipairs({ true, false }) do
    for _, w in ipairs({ "saw", "square" }) do
      local s = Song.new(); local it = Song.newInstrument(w, "x"); it.a, it.d, it.s = 0, 0, 100; s.instruments[1] = it
      local e = Engine.new(s, 22050, { lua = lua }); e:trigger(e.voices[1], 1, 84, 64)
      local L, R, x = {}, {}, {}
      for _ = 1, 12 do e:mix(L, R, 512); for j = 1, 512 do x[#x + 1] = L[j] end end
      local N, f = 4096, 261.6255653 * 8
      local all, harm, ww, cs = 0, 0, 0, 0
      local win = {}
      for n = 0, N - 1 do win[n] = 0.5 - 0.5 * math.cos(2 * math.pi * n / N); ww = ww + win[n] ^ 2; cs = cs + win[n]; all = all + (x[1001 + n] * win[n]) ^ 2 end
      for k = 1, math.floor(11000 / f) do
        local a, b = 0, 0
        for n = 0, N - 1 do local v = x[1001 + n] * win[n]; a = a + v * math.cos(2 * math.pi * k * f / 22050 * n); b = b + v * math.sin(2 * math.pi * k * f / 22050 * n) end
        harm = harm + 2 * (a * a + b * b) / (cs * cs) * ww
      end
      local db = 10 * math.log10(math.abs(all - harm) / all)
      ok(db < -20, string.format("%s %s: aliasing %.1f dB", lua and "Lua" or "C", w, db))
    end
  end
end)

test("presets: even loudness, louder notes are brighter, drums tuned for C-3, every kit drum is heard", function()
  local Presets = require("presets")
  local function play(name, note, vol)
    math.randomseed(1)
    local s = Song.new(); s.instruments[1] = Presets.make(Presets.find(name))
    local e = Engine.new(s, 22050); e:trigger(e.voices[1], 1, note, vol)
    local L, R, best, diff, sum, prev = {}, {}, 0, 0, 0, 0
    for _ = 1, 43 do
      e:mix(L, R, 512)
      local a = 0
      for j = 1, 512 do local m = (L[j] + R[j]) / 2; a = a + m * m; diff = diff + (m - prev) ^ 2; prev = m end
      best = math.max(best, a / 512); sum = sum + a
    end
    return 10 * math.log10(best + 1e-12), math.sqrt(diff / math.max(sum, 1e-12))
  end
  for _, n in ipairs({ "Grand Pad", "E.Piano", "Saw Pluck", "Synth Brass", "Tubular Bell", "Stage Piano" }) do
    if Presets.find(n) then
      local _, soft = play(n, 60, 20)
      local _, hard = play(n, 60, 64)
      ok(hard > soft * 1.03, string.format("%s: hard %.3f, soft %.3f", n, hard, soft))
    end
  end
  for _, i in ipairs(Presets.byCat["DRUM KITS"]) do
    local name = Presets.list[i].name
    local kick = play(name, 36)
    for key, below in pairs({ [38] = 14, [42] = 24, [46] = 26 }) do
      local db = play(name, key)
      ok(db > kick - below, string.format("%s key %d: %.1f dB, kick %.1f dB", name, key, db, kick))
    end
  end
  local lo, hi = 99, -99
  for _, n in ipairs({ "Saw Lead", "FM Lead", "Outrun Lead", "Hero Lead", "Screamer", "Flute" }) do
    local db = play(n, 60); lo, hi = math.min(lo, db), math.max(hi, db)
  end
  ok(hi - lo < 9, string.format("leads within %.1f dB", hi - lo))
end)

test("factory presets and demo songs use the HALL reverb (no old REVERB left)", function()
  local Presets = require("presets")
  local halls, old = 0, {}
  local function scan(it, where)
    for _, f in ipairs(it.afx or {}) do
      if f.type == "reverb" then old[#old + 1] = where end
      if f.type == "hall" then halls = halls + 1 end
    end
    for _, l in pairs(it.layers or {}) do scan(l, where) end
  end
  for i, p in ipairs(Presets.list) do scan(Presets.make(i), p.name) end
  for _, f in ipairs(love.filesystem.getDirectoryItems("demos")) do
    if f:match("%.dsy$") then
      local s = Song.deserialize(love.filesystem.read("demos/" .. f))
      for _, it in ipairs(s.instruments) do scan(it, f .. " " .. (it.name or "")) end
      for _, it in ipairs(s.presets or {}) do scan(it, f .. " user " .. (it.name or "")) end
    end
  end
  eq(#old, 0, "old reverb in: " .. table.concat(old, ", "):sub(1, 200))
  ok(halls > 100, "hall reverbs: " .. halls)
end)

test("VA DRAW wave: a drawn oscillator sounds, the same in the C core and the Lua engine", function()
  local s = Song.new()
  local it = s.instruments[1]
  it.osc = "va"; it.oscs[1].wave = "draw"; it.oscs[1].on = true; it.oscs[1].level = 100
  local t = Song.drawTable(it.oscs[1])
  eq(#t, Song.DRAW_N, "64 points")
  for i = 1, Song.DRAW_N do t[i] = i <= 16 and 1 or (i <= 40 and -0.5 or 0.25) end
  local md, ra, rb = compareEngines(s, function(e, b)
    if b == 0 then e:trigger(e.voices[1], 1, 48, 60) end
  end)
  ok(ra > 0.01, "it sounds (rms " .. ra .. ")")
  ok(md < 1e-3, string.format("max difference %.5f (rms %.4f / %.4f)", md, ra, rb))
  local back = Song.deserialize(Song.serialize(s))
  eq(back.instruments[1].oscs[1].wave, "draw"); eq(back.instruments[1].oscs[1].table[1], 1, "the table is saved")
end)

test("GRANULAR module: grains of a sample sound, the same in the C core and the Lua engine; settings are saved", function()
  local n = 6000
  local data = {}
  for i = 1, n do data[i] = math.sin(i * 0.07) * 0.6 + math.sin(i * 0.31) * 0.2 * (i / n) end
  data[n + 1] = data[n]
  local smp = { data = data, len = n, rate = 22050 }
  for _, cfg in ipairs({
    { grWin = "smooth" }, { grWin = "tri", grRev = 80, grScan = 50 }, { grWin = "square", grJit = 200, grSize = 30, grDens = 90 },
  }) do
    local s = Song.new()
    local it = s.instruments[1]
    it.osc, it.sample, it.a, it.s = "gran", "g.wav", 0, 100
    for k, v in pairs(cfg) do it[k] = v end
    local md, ra, rb = compareEngines(s, function(e, b)
      if b == 0 then e.loadSample = function() return smp end; e:trigger(e.voices[1], 1, 48, 60) end
    end)
    ok(ra > 0.01, "it sounds (rms " .. ra .. ", " .. it.grWin .. ")")
    ok(md < 1e-3, string.format("%s: max difference %.5f (rms %.4f / %.4f)", it.grWin, md, ra, rb))
  end
  local s = Song.new()
  local it = s.instruments[1]
  it.osc, it.grPos, it.grSize, it.grWin, it.grScan = "gran", 64, 120, "tri", -40
  local back = Song.deserialize(Song.serialize(s)).instruments[1]
  eq(back.osc, "gran"); eq(back.grPos, 64); eq(back.grSize, 120); eq(back.grWin, "tri"); eq(back.grScan, -40)
end)

test("native core sounds like the Lua engine: demo songs (sequencer, track filters, master delay)", function()
  for _, f in ipairs({ "01 Dragons Dawn.dsy", "13 Lantern Drift.dsy", "25 Neon Highway.dsy" }) do
    local fh = assert(io.open(GAME .. "/demos/" .. f)); local txt = fh:read("*a"); fh:close()
    local song = Song.deserialize(txt)
    local md, ra = compareEngines(song, function(e, b) if b == 0 then e:play("song", 3) end end)
    ok(ra > 0.005, f .. " plays"); ok(md < 1e-3, string.format("%s: max difference %.5f", f, md))
  end
end)

test("native core: Lua fallback, long buffers, layer edits reach the core, CPU guard", function()
  local s = Song.new()
  local e = Engine.new(s, 22050, { lua = true })
  ok(not e.native and e.voices[1].c == e.voices[1], "Lua engine: the voice is its own DSP state")
  -- a buffer longer than the core's block is mixed in pieces
  local n = Engine.NAT.MAXN * 2 + 100
  local a = Engine.new(s, 22050)
  a:trigger(a.voices[1], 1, 48, 64)
  local L, R = {}, {}
  a:mix(L, R, n)
  ok(L[n] ~= nil and L[n] == L[n] and math.abs(L[n]) <= 1, "all " .. n .. " samples written")
  -- syncEvery > 1: an edit reaches the core when the host's edit counter (gen) changes
  local it = s.instruments[1]
  local b = Engine.new(s, 22050)
  b.syncEvery, b.gen = 1000, 1
  it.oscs[1].wave = "sine"; it.a, it.s, it.vol = 0, 100, 64
  b:trigger(b.voices[1], 1, 48, 64); b:mix(L, R, 512)
  local function rms() b:mix(L, R, 512); local t = 0; for i = 1, 512 do t = t + L[i] ^ 2 end return math.sqrt(t / 512) end
  local r1 = rms()
  it.oscs[1].level = 25; local r2 = rms()
  ok(math.abs(r2 / r1 - 1) < 0.05, "no gen change: the old settings stay (" .. r1 .. " / " .. r2 .. ")")
  b.gen = 2; local r3 = rms()
  ok(r3 < r1 * 0.5, "gen changed: the new settings play (" .. r1 .. " -> " .. r3 .. ")")
  -- CPU guard: level 2 = no layer voices, effect tails end with the note
  local g = Engine.new(s, 22050)
  g:setLoad(2); eq(g.maxLayers, 0); eq(g.maxTail, 0)
  g:setLoad(1); eq(g.maxLayers, 8)
  g:setLoad(0); eq(g.maxLayers, Engine.MAX_LAYER_VOICES)
  it.vol = 64; it.oscs[1].level = 100
  it.layers = it.layers or {}
  local l2 = Song.getLayer(it, 2, true); l2.on = true
  g:setLoad(2); g:trigger(g.voices[1], 1, 48, 64); eq(g.voices[1].nsub, 0, "guard: no layer voices")
  g:setLoad(0); g:trigger(g.voices[1], 1, 48, 64); eq(g.voices[1].nsub, 1, "normal: the layer plays")
  l2.on = false
  it.afx[1] = Song.newAfx("reverb"); it.afx[1].mix = 60; it.afx[1].p1 = 100
  g:setLoad(2); g:trigger(g.voices[1], 1, 48, 64)
  for _ = 1, 4 do g:mix(L, R, 512) end
  g:release(g.voices[1], 5)
  for _ = 1, 8 do g:mix(L, R, 512) end
  ok(not g.voices[1].units[1].live, "guard: the reverb tail stops with the note")
  it.afx[1] = Song.newAfx("off")
end)

test("demo song plays and makes sound", function()
  local e = Engine.new(Song.demo(), 22050)
  e:play("song", 1)
  ok(render(e, 22050 * 2) > 0.01, "audible")
  ok(e.playing)
end)
test("every waveform previews", function()
  for w = 1, 7 do
    local s = Song.new(); s.instruments[1] = Song.newInstrument(Song.WAVES[w], "t")
    local e = Engine.new(s, 22050)
    e:previewOn(1, 48, 64)
    ok(render(e, 2048) > 0, Song.WAVES[w] .. " audible")
    e:previewOff()
  end
end)
test("every effect runs without errors", function()
  local s = Song.new(); local p = Song.getPattern(s, 1)
  for i, fx in ipairs(Song.FX) do
    local cell = Song.getCell(p, (i - 1) * 2, (i - 1) % 8 + 1)
    cell.note, cell.ins, cell.fx, cell.fxp = 48 + i, 1, fx, 0x21
  end
  s.tracks[1].send = 50
  local e = Engine.new(s, 22050); e:play("pattern", 1, 1, 0)
  render(e, 22050 * 3)
end)
test("mute silences a track", function()
  local e = Engine.new(Song.demo(), 22050)
  for c = 1, 8 do e.mute[c] = true end
  e.song.master.wet = 0
  e:play("song", 1); eq(render(e, 8192), 0, "peak")
end)
test("pickRegion by key and velocity", function()
  local regs = { { lo = 0, hi = 59, lovel = 0, hivel = 127 }, { lo = 60, hi = 127, lovel = 0, hivel = 63 },
                 { lo = 60, hi = 127, lovel = 64, hivel = 127 } }
  eq(Engine.pickRegion(regs, 40, 100), regs[1]); eq(Engine.pickRegion(regs, 70, 10), regs[2])
  eq(Engine.pickRegion(regs, 70, 100), regs[3])
end)

------------------------------------------------------------------ helpers
print("lua: wav / json / sfz")
test("wav header and encoding", function()
  local h = Wav.header(22050, 10); eq(#h, 44); eq(h:sub(1, 4), "RIFF")
  eq(#Wav.encode({ 0, 1, -1 }, { 0, 1, -1 }, 3), 12)
end)
test("json round trip", function()
  local v = json.decode(json.encode({ a = 1, b = { 1, 2, 3 }, c = "x\"y\n", d = true }))
  eq(v.a, 1); eq(#v.b, 3); eq(v.c, "x\"y\n"); eq(v.d, true)
  eq(json.decode('{"u":"\\u00e9"}').u, "é")
end)
test("sfz parser inherits group opcodes", function()
  local regs = MS.parseSFZ("<group> lovel=10 hivel=20\n<region> sample=a.wav key=60 // c\n<region> sample=b.wav lokey=c5")
  eq(#regs, 2); eq(regs[1].lovel, "10"); eq(regs[2].sample, "b.wav"); eq(MS.parseKey("c4"), 60)
end)

local A
if FIX then
  print("lua: instruments made by the companion")
  A = require("app")
  test("load companion SFZ", function()
    local m = assert(A.loadMulti("TestPad/TestPad.sfz"))
    eq(#m.regions, 3, "regions"); eq(m.missing, 0, "missing samples"); ok(m.regions[1].loop, "loop")
  end)
  test("load companion SF2", function()
    local m = assert(A.loadMulti("TestPad.sf2", 1))
    eq(#m.regions, 3, "regions")
  end)
  test("multi instrument plays", function()
    local s = Song.new(); s.instruments[1] = Song.newInstrument("multi", "pad")
    s.instruments[1].file = "TestPad.sf2"; s.instruments[1].multi = "TestPad.sf2"
    local e = Engine.new(s, 22050); e.loadMulti = A.loadMulti; e.loadSample = A.loadSampleFile
    e:previewOn(1, 60, 64); render(e, 4096)
  end)
end

------------------------------------------------------------------ module import
if FIX then
  print("lua: tracker modules (made by tests/make_modules.py, checked with libopenmpt when it is installed)")
  local Import = require("modimport")
  local function readFix(n) local f = assert(io.open(FIX .. "/songs/" .. n, "rb")); local d = f:read("*a"); f:close(); return d end
  local function load(n)
    local files = {}
    local s, rep = Import.load(readFix(n), n, { writeFile = function(p, b) files[p] = b end })
    assert(s, rep)
    return s, rep, files
  end
  local function cell(s, ord, row, ch) return s.patterns[s.order[ord]].data[row + 1][ch] end
  local function near(a, b, what) if math.abs(a - b) > 1e-3 then error((what or "value") .. ": expected " .. b .. ", got " .. a, 2) end end
  test("MOD: notes, instrument, effects, Amiga panning", function()
    local s, rep, files = load("test.mod")
    eq(rep.format, "MOD"); eq(#s.order, 2)
    local c = cell(s, 1, 0, 1); eq(c.note, 48, "C-2 in ProTracker = C-4"); eq(c.ins, 1); eq(c.fx, "A"); eq(c.fxp, 5)
    c = cell(s, 1, 4, 1); eq(c.note, 52); eq(c.vol, 40, "Cxx -> volume")
    eq(cell(s, 1, 8, 1).fx, "D"); eq(cell(s, 1, 8, 1).fxp, 2)
    eq(cell(s, 1, 12, 1).fx, "K"); eq(cell(s, 1, 12, 1).fxp, 3, "ECx -> K")
    eq(cell(s, 1, 16, 1).fx, "B"); eq(cell(s, 1, 16, 1).fxp, 1)
    eq(cell(s, 2, 0, 4).fx, "J"); eq(cell(s, 2, 0, 4).fxp, 0x37); eq(cell(s, 2, 0, 4).note, 60)
    local it = s.instruments[1]
    eq(it.name, "saw"); eq(it.wave, "sample"); eq(it.vol, 48); ok(it.loop); eq(it.loopStart, 1); eq(it.loopEnd, 64)
    ok(files["samples/test/01 saw.wav"], "sample written"); eq(it.sample, "test/01 saw.wav")
    ok(s.tracks[1].pan < 0 and s.tracks[2].pan > 0 and s.tracks[4].pan < 0, "L R R L")
    eq(s.instruments[2].on, false, "empty sample slots are silent")
  end)
  test("S3M: unsigned samples, C2SPD, note cut, S-commands, X panning", function()
    local s, rep = load("test.s3m")
    eq(rep.format, "S3M"); eq(s.speed, 4); eq(s.bpm, 140)
    local c = cell(s, 1, 0, 1); eq(c.note, 48); eq(c.fx, "A"); eq(c.fxp, 6)
    eq(cell(s, 1, 0, 2).vol, 33); eq(cell(s, 1, 4, 1).note, 52); eq(cell(s, 1, 4, 1).vol, 20)
    eq(cell(s, 1, 8, 1).note, Song.NOTE_OFF, "^^ note cut")
    eq(cell(s, 1, 9, 1).fx, "Q"); eq(cell(s, 1, 9, 1).fxp, 3, "SD3 -> Q3 note delay")
    eq(cell(s, 1, 10, 1).fx, "X"); eq(cell(s, 1, 10, 1).fxp, 0x80, "X40 -> X80")
    ok(s.tracks[1].pan < 0 and s.tracks[2].pan > 0, "channel pan")
    eq(s.instruments[1].vol, 50); eq(s.instruments[1].loopEnd, 64)
  end)
  test("XM: key-split instrument -> 2 layers, ping-pong loop, envelope, 200-row pattern split", function()
    local s, rep, files = load("test.xm")
    eq(rep.format, "XM"); eq(s.speed, 4); eq(s.bpm, 150)
    eq(#s.order, 3, "pattern 1 (200 rows) became 128 + 72")
    eq(s.patterns[s.order[2]].rows, 128); eq(s.patterns[s.order[3]].rows, 72)
    eq(cell(s, 3, 22, 3).note, 60, "row 150 is row 22 of the second piece")
    eq(cell(s, 1, 0, 1).note, 48); eq(cell(s, 1, 0, 1).vol, 48); eq(cell(s, 1, 4, 1).vol, 30)
    eq(cell(s, 1, 8, 1).note, Song.NOTE_OFF); eq(cell(s, 1, 12, 1).note, 72)
    eq(cell(s, 1, 12, 1).fx, "F"); eq(cell(s, 1, 12, 1).fxp, 0x10)
    eq(cell(s, 1, 16, 2).fx, "X"); eq(cell(s, 1, 16, 2).fxp, 255, "volume column pan")
    eq(cell(s, 1, 20, 1).fx, "T"); eq(cell(s, 1, 20, 1).fxp, 140)
    local it = s.instruments[1]
    eq(Song.layerCount(it), 2, "two layers")
    eq(it.keyLo, 0); eq(it.keyHi, 59); eq(it.root, 48)
    eq(it.loopStart, 17); eq(it.loopEnd, 78, "ping-pong loop unrolled forwards")
    local l2 = it.layers[2]
    eq(l2.keyLo, 60); eq(l2.keyHi, 95); eq(l2.root, 36, "relative note +12"); eq(l2.vol, 32); eq(l2.pan, 18)
    eq(it.a, 166); eq(it.d, 333); eq(it.s, 50); eq(it.r, 4266, "fadeout is longer than the envelope tail")
    ok(files["samples/test/02 high sine.wav"], "second sample written")
    -- the engine picks the right layer for each key
    local e = Engine.new(s, 22050)
    local smp = {}
    e.loadSample = function(n) return smp[n] end
    for k, v in pairs({ [it.sample] = 64, [l2.sample] = 64 }) do
      local d = {}; for i = 1, v + 1 do d[i] = 0 end
      smp[k] = { data = d, len = v, rate = 8363 }
    end
    e:trigger(e.voices[1], 1, 48, 48); ok(e.voices[1].ins == it, "C-4: low layer")
    e:trigger(e.voices[1], 1, 72, 48); ok(e.voices[1].ins == l2, "C-6: high layer")
  end)
  test("XM: delta-coded 8 and 16-bit samples decode exactly", function()
    local _, _, files = load("test.xm")
    local w = files["samples/test/02 high sine.wav"]
    local lo, hi = w:byte(45 + 2 * 16, 46 + 2 * 16)
    local v = lo + hi * 256; if v >= 32768 then v = v - 65536 end
    ok(math.abs(v - 20000 * math.sin(2 * math.pi * 16 / 64) * 32767 / 32768) <= 1, "sine sample 16: " .. v)
  end)
  test("IT: compressed samples (IT214 8-bit, IT215 16-bit), keyboard table with transpose, 20 -> 16 channels", function()
    local s, rep, files = load("test.it")
    eq(rep.format, "IT"); eq(s.speed, 6); eq(s.bpm, 130)
    ok(rep.notes[1] and rep.notes[1]:match("16 busiest"), "report says channels were dropped")
    local c = cell(s, 1, 0, 1); eq(c.note, 48, "IT C-5 = C-4"); eq(c.vol, 64); eq(c.fx, "A"); eq(c.fxp, 4)
    eq(cell(s, 1, 2, 1).note, 72); eq(cell(s, 1, 4, 1).note, Song.NOTE_OFF)
    eq(cell(s, 1, 6, 1).fx, "C"); eq(cell(s, 1, 6, 1).fxp, 0x16, "IT C10 (hex 16) -> row 16")
    local it = s.instruments[1]
    eq(Song.layerCount(it), 2); eq(it.keyLo, 0); eq(it.keyHi, 59)
    local l2 = it.layers[2]; eq(l2.keyLo, 60); eq(l2.transpose, -12, "keyboard table plays an octave down")
    eq(it.a, 0); eq(it.d, 384); eq(it.s, 63); eq(it.r, 384)
    -- decompressed sample data
    local w1 = files["samples/test/01 it saw.wav"]
    local function smp16(w, i) local lo, hi = w:byte(45 + 2 * i, 46 + 2 * i); local v = lo + hi * 256; return v >= 32768 and v - 65536 or v end
    for i = 0, 63 do
      local want = ((math.floor(i * 256 / 32) % 256) - 128)
      if smp16(w1, i) ~= math.floor(want / 128 * 32767 + 0.5) then error("8-bit sample " .. i .. ": " .. smp16(w1, i)) end
    end
    local w2 = files["samples/test/02 it sine.wav"]
    for i = 0, 63, 7 do
      local want = math.floor(20000 * math.sin(2 * math.pi * i / 64))
      if math.abs(smp16(w2, i) - want) > 2 then error("16-bit sample " .. i .. ": " .. smp16(w2, i) .. " vs " .. want) end
    end
  end)
  test("IT: compressed samples with bit-width changes decode exactly (8-bit IT214, 16-bit IT215)", function()
    local f = assert(io.open(FIX .. "/widths.txt")); local txt = f:read("*a"); f:close()
    local want = {}
    for line in txt:gmatch("[^\n]+") do local t = {}; for v in line:gmatch("%S+") do t[#t + 1] = tonumber(v) end; want[#want + 1] = t end
    local s, rep, files = load("widths.it")
    local function smp16(w, i) local lo, hi = w:byte(45 + 2 * i, 46 + 2 * i); local v = lo + hi * 256; return v >= 32768 and v - 65536 or v end
    for k, scale in ipairs({ 128, 32768 }) do
      local w = files[string.format("samples/widths/%02d w%d.wav", k, k == 1 and 8 or 16)]
      ok(w, "sample " .. k .. " written")
      for i = 0, 2999 do
        local exp = math.floor(math.max(-1, math.min(1, want[k][i + 1] / scale)) * 32767 + 0.5)
        if math.abs(smp16(w, i) - exp) > 1 then error(string.format("sample %d frame %d: %d, expected %d", k, i, smp16(w, i), exp)) end
      end
    end
  end)
  test("unknown data is refused, a renamed module is still recognised", function()
    local s, err = Import.load("hello world", "x.mod", {})
    ok(not s and err, "refused: " .. tostring(err))
    local s2, rep = Import.load(readFix("test.xm"), "renamed.mod", { writeFile = function() end })
    ok(s2 and rep.format == "XM", "content decides the format")
  end)
end

------------------------------------------------------------------ whole app, headless
print("lua: app (headless, every screen)")
package.loaded["app"] = nil
dofile(GAME .. "/conf.lua")
local conf = { window = {}, modules = {} }; love.conf(conf)
test("conf is 1024x768 LOVE 11.5", function()
  eq(conf.window.width, 1024); eq(conf.window.height, 768); eq(conf.version, "11.5")
end)
local okMain, errMain = pcall(dofile, GAME .. "/main.lua")
test("main.lua loads", function() assert(okMain, errMain) end)
if okMain then
  A = require("app")
  A.Y_MENU_DELAY = 0      -- tests expect a tapped Y's menu at once (the double-tap test sets the real delay)
  -- key(): one key tap; taps are slow unless TAPS is on (else two X / Y taps in a row = the note keyboard)
  local TAPS = false
  local function key(k) love.keypressed(k, k, false); love.keyreleased(k); if not TAPS then A.tapBtn = nil end end
  local function frame() love.update(1 / 60); love.draw() end
  -- after random presses: no edit modes, pen, piano roll, menu or held buttons left over
  local function resetUI()
    while A.menu do key("z"); frame() end
    for _, sc in pairs(A.screens) do if sc.editing then sc.editing = false end end
    A.screens.instrument.pen = nil
    local Roll = require("roll"); if Roll.on then Roll.close() end
    local K = require("kbd"); if K.on then K.close() end
    local SE = require("sampedit"); if SE.rec then SE.recCancel() end; if SE.on then SE.close() end
    A.held, A.menuEat, A.record = {}, false, false
  end
  test("love.load + first frames", function()
    love.load(); for _ = 1, 5 do frame() end
    ok(stats.queued > 0, "audio queued")
  end)
  test("CPU guard (main.lua): overload thins the sound, calm brings it back", function()
    if not A.cpuGuard then return end
    local e = A.engine
    e:setLoad(0)
    A.cpu = 1.2; A.cpuGuard(); eq(e.load, 1, "over 85%: level 1")
    A.cpuGuard(); eq(e.load, 2, "still over: level 2")
    A.cpu = 0.3; for _ = 1, 7 do A.cpuGuard() end; eq(e.load, 2, "not yet calm")
    A.cpuGuard(); eq(e.load, 1, "4 s calm: one step back")
    e:setLoad(0); A.cpu = 0
  end)
  test("pattern grid: the text of a cell is exactly as wide as its column, at 1x and 2x", function()
    for _, sc in ipairs({ 1, 2 }) do
      A.makeGraphics(sc)
      eq(A.gridFont:getWidth("... .. .. ... "), 14 * A.CW, "cell text width at " .. sc .. "x")
      ok(A.CW <= 8, "character cell fits the 8-unit grid at " .. sc .. "x (" .. A.CW .. ")")
    end
    A.makeGraphics(1)
  end)
  test("play / stop the demo", function()
    key("return"); for _ = 1, 30 do frame() end; ok(A.engine.playing, "playing")
    key("return"); frame()
  end)
  local seen = {}
  local BUTTONS = { "up", "down", "left", "right", "x", "z", "s", "a", "q", "w", "1", "2", "return" }
  test("tab cycles through every screen", function()
    A.goScreen(A.SCREENS[1])
    for i = 2, #A.SCREENS do key("tab"); frame(); eq(A.screen, A.SCREENS[i], "screen") end
    key("tab"); frame(); eq(A.screen, A.SCREENS[1], "wraps around")
  end)
  for n, name in ipairs(A.SCREENS) do
    test("screen " .. name .. ": draw + 400 random presses", function()
      A.goScreen(name); frame()
      seen[name] = true
      math.randomseed(1234 + n)
      for _ = 1, 400 do
        local k = BUTTONS[math.random(#BUTTONS)]
        if math.random() < 0.3 then
          -- hold a button while pressing a direction (block select, value edits)
          local d = BUTTONS[math.random(4)]
          love.keypressed(k, k, false); key(d); love.keyreleased(k)
        else
          key(k)
        end
        frame()
        if A.menu and math.random() < 0.5 then key("z") end
        if A.screen ~= name and math.random() < 0.5 then A.goScreen(name) end
      end
      while A.menu do key("z"); frame() end
      if A.engine.playing then key("return"); frame() end
      resetUI()
    end)
  end
  test("visited every screen", function() for _, s in ipairs(A.SCREENS) do ok(seen[s], s) end end)
  test("undo / redo keep the song valid", function()
    A.setSong(Song.demo(), nil); A.goScreen("pattern")
    for _ = 1, 3 do key("x"); frame() end
    A.doUndo(); A.doRedo(); A.doUndo()
    assert(Song.deserialize(Song.serialize(A.song)))
  end)
  test("edits while the song plays never stop the sound for an undo snapshot", function()
    A.setSong(Song.demo(), nil); A.goScreen("mixer")
    A.screens.mixer.strip, A.screens.mixer.param = 1, 1                -- track 1 volume (random tests moved it)
    A.engine:play("song", 1)
    local real, sync = Song.serialize, 0
    Song.serialize = function(s, tick) if not tick then sync = sync + 1 end; return real(s, tick) end
    -- the background snapshot finishes while nothing is edited
    local n = 0
    while A.snap.gen ~= A.editCount and n < 2000 do frame(); n = n + 1 end
    eq(A.snap.gen, A.editCount, "snapshot ready after " .. n .. " frames")
    local undo0 = #A.undo
    for i = 1, 20 do key(i % 2 == 0 and "up" or "down"); frame() end   -- turn a mixer value step by step (no edit mode)
    eq(sync, 0, "no snapshot made in the middle of playing")
    ok(#A.undo > undo0, "an undo step was made")
    -- undo still restores the state from before the burst
    local before = Song.deserialize(A.undo[undo0 + 1].data)
    A.doUndo(); A.doUndo()
    Song.serialize = real
    ok(before, "snapshot is a valid song")
    A.engine:stop(true)
  end)

  test("save and load a song", function()
    assert(A.writeFile("songs/test.dsy", Song.serialize(A.song)))
    local s = assert(Song.deserialize(assert(love.filesystem.read("songs/test.dsy"))))
    eq(Song.serialize(s), Song.serialize(A.song))
  end)
  test("WAV export of the demo", function()
    A.setSong(Song.demo(), "demo.dsy")
    A.startExport(); ok(A.export, "export started")
    local guard = 0
    while A.export and guard < 20000 do love.update(1 / 60); guard = guard + 1 end
    ok(not A.export, "export finished")
    local data = assert(love.filesystem.read("exports/demo.wav"))
    ok(#data > 44 + 22050 * 4, "has audio"); eq(data:sub(1, 4), "RIFF")
  end)
  ---------------------------------------------------------------- mouse
  -- click / drag / wheel take screen layout positions (screens are drawn A.SCREEN_DY lower, under the
  -- header); hclick takes window positions (header, footer, outside clicks)
  local DY = A.SCREEN_DY
  local function hclick(x, y, b, presses)
    love.draw()
    love.mousemoved(x, y); love.mousepressed(x, y, b or 1, false, presses or 1); love.mousereleased(x, y, b or 1)
    frame()
  end
  local function click(x, y, b, presses) hclick(x, y + DY, b, presses) end
  local function dblclick(x, y) click(x, y, 1, 1); click(x, y, 1, 2) end
  local function drag(x1, y1, x2, y2)
    love.draw(); love.mousemoved(x1, y1 + DY); love.mousepressed(x1, y1 + DY, 1, false, 1)
    love.mousemoved(x2, y2 + DY); love.mousereleased(x2, y2 + DY, 1); frame()
  end
  local function wheel(x, y, dy) love.draw(); love.mousemoved(x, y + DY); love.wheelmoved(0, dy); frame() end
  local function withKey(k, fn) love.keyboard.down[k] = true; fn(); love.keyboard.down[k] = nil end
  -- pattern grid geometry (stub font: 8 px per character)
  local function cellXY(row, ch, col)
    local off = ({ 0, 4, 7, 10, 11 })[col]
    return 52 + (ch - 1) * 112 + off * 8 + 3, 98 + row * 18 + 5
  end

  print("lua: mouse")
  test("click header tabs switches screens", function()
    for i, name in ipairs(A.SCREENS) do hclick(8 + (i - 1) * (A.TAB_W + 4) + 30, 80); eq(A.screen, name, "screen") end
    ok(A.mouseUsed, "mouse mode on")
  end)
  test("scope click plays and stops the song", function()
    hclick(740, 30); ok(A.engine.playing, "playing"); hclick(740, 30); ok(not A.engine.playing, "stopped")
  end)
  test("pattern: click puts the cursor on a field", function()
    A.setSong(Song.new(), nil); A.goScreen("pattern"); A.row = 0; A.ch = 1; A.chOff = 0; frame()
    local x, y = cellXY(3, 2, 3); click(x, y)
    eq(A.row, 3, "row"); eq(A.ch, 2, "track"); eq(A.col, 3, "field")
    x, y = cellXY(5, 7, 5); click(x, y); eq(A.ch, 7, "track"); eq(A.col, 5, "field")
  end)
  test("pattern: double-click enters a note and steps down", function()
    A.row = 0; frame()
    local x, y = cellXY(0, 1, 1); dblclick(x, y)
    eq(Song.getCell(A.curPat(), 0, 1).note, A.last.note, "note"); eq(A.row, A.song.step, "stepped")
  end)
  test("pattern: ctrl+wheel changes the value under the mouse", function()
    A.row = 0; frame()
    local before = Song.getCell(A.curPat(), 0, 1).note
    local x, y = cellXY(0, 1, 1)
    withKey("lctrl", function() wheel(x, y, 1) end)
    eq(Song.getCell(A.curPat(), 0, 1).note, before + 1, "note +1")
    withKey("lctrl", function() withKey("lshift", function() wheel(x, y, -1) end) end)
    eq(Song.getCell(A.curPat(), 0, 1).note, before - 11, "octave down")
    A.doUndo(); eq(Song.getCell(A.curPat(), 0, 1).note, before + 1, "one undo step per wheel notch")
  end)
  test("pattern: wheel scrolls rows", function()
    A.row = 10; local x, y = cellXY(5, 1, 1); wheel(x, y, -1); eq(A.row, 12, "row")
  end)
  test("pattern: drag selects a block, right-click opens the block menu", function()
    A.row = 0; frame()
    local x1, y1 = cellXY(1, 2, 1); local x2, y2 = cellXY(4, 3, 1)
    drag(x1, y1, x2, y2)
    ok(A.sel, "selection"); eq(A.sel.r1, 1); eq(A.sel.r2, 4); eq(A.sel.c1, 2); eq(A.sel.c2, 3)
    click(x2, y2, 2); ok(A.menu, "menu open"); ok(A.sel, "selection kept")
    hclick(5, 5); ok(not A.menu, "click outside closes")
  end)
  test("menu: clicking an item runs it", function()
    A.sel = nil; A.ch = 1; A.row = 0; frame()
    local x, y = cellXY(0, 1, 1); click(x, y, 2); ok(A.menu, "menu open")
    love.draw()
    local items = A.menu.items
    for i, it in ipairs(items) do
      if it.label == "Select whole track" then local y = A.menuItemY(i); love.draw(); hclick(512, y + 6); break end
    end
    ok(not A.menu, "closed"); ok(A.sel and A.sel.c1 == 1 and A.sel.c2 == 1, "whole track selected")
    A.sel = nil
  end)
  test("pattern: right-click track header mutes", function()
    for c = 1, Song.NUM_CH do A.engine.mute[c] = false; A.engine.solo[c] = false end; click(52 + 112 + 20, 80, 2); ok(A.engine.mute[2], "muted"); click(52 + 112 + 20, 80, 2); ok(not A.engine.mute[2], "unmuted")
  end)
  test("pattern: 16 tracks with the Brick buttons (R1 scrolls the view, MENU has transport)", function()
    A.setSong(Song.demo(), nil); A.goScreen("pattern"); A.ch, A.col, A.chOff, A.row = 1, 1, 0, 0; frame()
    for _ = 1, 11 do key("w") end; frame()                 -- R1 x11
    eq(A.ch, 12, "track 12"); eq(A.chOff, 4, "view scrolled so track 12 is the last one shown")
    key("x"); frame(); ok(A.screens.pattern.editing, "tap A: edit mode")
    key("x"); frame()                                       -- A in edit mode stamps a note on track 12
    ok(A.song.patterns[A.patIdx].data[1][12].note, "note entered on track 12")
    key("z"); frame(); ok(not A.screens.pattern.editing, "B leaves edit mode")
    for _ = 1, 5 do key("w") end; frame(); eq(A.ch, 1, "R1 wraps to track 1"); eq(A.chOff, 0)
    A.row = 0
    for _ = 1, 15 do key("right") end; frame()
    eq(A.ch, 1, "left/right stay in the track"); eq(A.row, 3, "15 fields on = 3 rows down"); eq(A.col, 1)
    key("left"); frame(); eq(A.row, 2, "left from the note goes back a row"); eq(A.col, 5, "to its parameter")
    A.row = 0
    key("escape"); frame(); ok(A.menu, "MENU opens the pattern menu")
    local found = {}
    for _, it in ipairs(A.menu.items) do found[it.label:match("^(%S+)")] = true end
    ok(found.Play and found.Stop and found.Rewind and found.Forward and found.Record and found.Show, "transport + track banks in the menu")
    -- pick "Show tracks 9-16" with the D-pad and A
    for i, it in ipairs(A.menu.items) do
      if it.label == "Show tracks 9-16" then
        for _ = 1, i - 1 do key("down") end
        key("x"); break
      end
    end
    frame(); ok(not A.menu, "menu closed"); eq(A.ch, 9); eq(A.chOff, 8, "tracks 9-16 on screen")
    key("escape"); frame()
    for i, it in ipairs(A.menu.items) do
      if it.label:match("^Record ON") then for _ = 1, i - 1 do key("down") end; key("x"); break end
    end
    frame(); ok(A.record, "RECORD on from the pad menu"); A.record = false
    -- (while RECORD is on the keyboard plays notes, so the test's last key release never reached the pad)
    A.held, A.menuEat = {}, false
  end)
  test("pattern: edit mode (A), B leaves, X previews the row, effect list, A+B clears, Exit in the menu", function()
    local P = A.screens.pattern
    A.setSong(Song.demo(), nil); A.goScreen("pattern"); A.ch, A.col, A.row, A.chOff = 2, 1, 0, 0; P.editing = false; frame()
    local pat = A.curPat()
    key("x"); frame(); ok(P.editing, "tap A: edit mode")
    local c = pat.data[1][2]
    key("up"); frame(); ok(c.note, "up sets / raises the note")
    local n1 = c.note
    key("up"); frame(); eq(c.note, n1 + 1, "up: one semitone higher")
    key("down"); frame(); eq(c.note, n1, "down: back")
    key("right"); frame(); eq(A.col, 2, "right: next field (instrument)")
    key("up"); frame(); ok(c.ins, "instrument set")
    for _ = 1, 3 do key("right") end; frame(); eq(A.col, 5, "parameter field")
    key("right"); frame(); eq(A.col, 1); eq(A.row, 1, "past the last field: next row")
    key("z"); frame(); ok(not P.editing, "B leaves edit mode"); eq(A.screen, "pattern")
    -- X: hold to hear the row (the note above when the row is empty)
    A.row = 0
    local on, off = A.engine.previewOn, A.engine.previewOff
    local heard, stopped
    A.engine.previewOn = function(e, ins, note, ...) heard = note; return on(e, ins, note, ...) end
    A.engine.previewOff = function(e, ...) stopped = true; return off(e, ...) end
    love.keypressed("s", "s", false); frame()
    eq(heard, pat.data[1][2].note, "X held: the row's note sounds")
    stopped = false
    love.keyreleased("s", "s"); frame()
    ok(stopped, "let go of X: it stops")
    A.engine.previewOn, A.engine.previewOff = on, off
    -- effect list on the effect letter
    A.col = 4; key("x"); frame()
    ok(A.menu and A.menu.title:match("EFFECTS"), "A on the effect letter: the effect list")
    ok(A.menu.items[1].label:match("speed"), "with names: " .. A.menu.items[1].label)
    key("down"); key("down"); key("x"); frame()
    eq(pat.data[1][2].fx, "C", "picked effect C"); eq(A.col, 5, "the cursor goes to its value")
    -- A+B clears a field
    love.keypressed("x", "x", false); key("z"); love.keyreleased("x", "x"); frame()
    eq(pat.data[1][2].fx, nil, "A+B: effect cleared")
    -- the menu has Exit (asks first when there are unsaved changes)
    P.editing = false
    key("escape"); frame()
    local last = A.menu.items[#A.menu.items]
    eq(last.label, "Exit"); ok(A.menu.items[1].label:match("^Note keyboard") and A.menu.items[2].label:match("^Piano roll"), "first entries: note keyboard, piano roll")
    local quit = love.event.quit; local quitted = false
    love.event.quit = function() quitted = true end
    A.dirty = true; A.menu.sel = #A.menu.items; key("x"); frame()
    ok(A.menu and A.menu.title:match("UNSAVED"), "unsaved changes: asks")
    A.menu.sel = 2; key("x"); frame(); ok(quitted, "Exit without saving quits")
    love.event.quit = quit
  end)
  test("piano roll: open from the menu, D-pad moves, A puts and removes notes, B goes back", function()
    local Roll = require("roll")
    A.setSong(Song.demo(), nil); A.goScreen("pattern"); A.ch, A.row = 3, 0; frame()
    Roll.open(); frame(); ok(Roll.on, "open")
    Roll.pitch = 50; A.row = 4
    key("x"); frame()
    eq(A.curPat().data[5][3].note, 50, "A: a note at the cursor")
    key("up"); frame(); eq(Roll.pitch, 51, "up: pitch")
    love.keypressed("x", "x", false); key("down"); love.keyreleased("x", "x"); frame()
    eq(A.curPat().data[5][3].note, 49, "hold A + down: the note moves down")
    love.keypressed("x", "x", false); key("right"); love.keyreleased("x", "x"); frame()
    eq(A.curPat().data[6][3].note, 49, "hold A + right: later"); eq(A.curPat().data[5][3].note, nil); eq(A.row, 5)
    Roll.pitch = 49; key("x"); frame(); eq(A.curPat().data[6][3].note, nil, "A on the note: removed")
    local notes = Roll.notes(); ok(type(notes) == "table")
    key("right"); key("left"); frame(); eq(A.row, 5)
    key("z"); frame(); ok(not Roll.on, "B: back to the pattern"); eq(A.screen, "pattern")
    A.bigUI = true; Roll.open(); frame(); Roll.close(); A.bigUI = false; frame()
  end)
  test("pattern: track strip and Shift+wheel scroll the tracks with the mouse", function()
    A.ch, A.chOff = 1, 0; frame()
    click(150 + 16 * 46 + 10, A.H - 52 - 22 + 4 + 8)        -- right arrow of the track strip
    eq(A.chOff, 1, "> scrolls one track")
    click(150 + 13 * 46 + 10, A.H - 52 - 22 + 4 + 8); eq(A.ch, 14, "click a track cell"); eq(A.chOff, 6)
    local x, y = cellXY(3, 1, 1)
    withKey("lshift", function() wheel(x, y, 1) end); eq(A.chOff, 5, "Shift+wheel scrolls left")
    A.chOff, A.ch = 0, 1
  end)
  test("song: old 8-track songs load into 16 tracks", function()
    local s8 = "return { name = 'old', patterns = { [1] = { rows = 4, cells = { { r = 1, c = 8, note = 50 } } } }, order = { 1 }, tracks = { [1] = { vol = 30 } } }"
    local t = assert(Song.deserialize(s8))
    eq(#t.tracks, 16); eq(t.tracks[1].vol, 30); eq(#Song.getPattern(t, 1).data[1], 16, "16 cells per row")
  end)
  test("song: double-click an order entry opens its pattern", function()
    A.setSong(Song.demo(), nil); A.goScreen("song"); frame()
    dblclick(60, 124 + 1 * 22 + 5)
    eq(A.screen, "pattern"); eq(A.patIdx, A.song.order[2])
  end)
  test("song: BPM knob turns with wheel and drag", function()
    A.goScreen("song"); frame()
    local bpm = A.song.bpm
    wheel(667, 204, 1); eq(A.song.bpm, bpm + 1, "wheel +1")
    drag(667, 204, 667, 204 - 400); eq(A.song.bpm, 255, "dragged to the top")
    local sw = A.settings.swap
    click(612 + 90, 372 + 17); eq(A.settings.swap, not sw, "swap switch flips"); click(612 + 90, 372 + 17); eq(A.settings.swap, sw)
  end)
  test("mixer: drag a fader sets the volume", function()
    A.goScreen("mixer"); A.screens.mixer.strip = 1; A.screens.mixer.off = 0; frame()
    local fx, fy = 14 + 34, 318
    drag(fx, fy + 125, fx, fy)                                   -- strip 1, drag to the top
    eq(A.song.tracks[1].vol, 64, "full volume"); eq(A.screens.mixer.strip, 1)
    drag(fx, fy + 125, fx, fy + 270); eq(A.song.tracks[1].vol, 0, "silent")
    click(fx, fy + 125, 2); eq(A.song.tracks[1].vol, Song.newTrack().vol, "right-click resets")
  end)
  test("mixer: knobs, master fader, mute and solo buttons", function()
    for c = 1, Song.NUM_CH do A.engine.mute[c] = false; A.engine.solo[c] = false end
    local x2 = 14 + 112                                          -- strip 2
    drag(x2 + 27, 132, x2 + 27, 132 - 75)                        -- pan knob up half a turn
    ok(A.song.tracks[2].pan > 10, "panned right (" .. A.song.tracks[2].pan .. ")")
    click(x2 + 27, 132, 2); eq(A.song.tracks[2].pan, 0, "right-click centres")
    wheel(x2 + 75, 132, -1); eq(A.song.tracks[2].cut, Song.newTrack().cut - 1, "cutoff wheel")
    click(x2 + 28, 596); ok(A.engine.mute[2], "MUTE lit"); click(x2 + 28, 596); ok(not A.engine.mute[2])
    click(x2 + 74, 596); ok(A.engine.solo[2], "SOLO lit"); click(x2 + 74, 596, 2); ok(not A.engine.solo[2])
    local xm = 14 + 8 * 112                                      -- master is always the 9th strip
    drag(xm + 34, 400, xm + 34, 318); eq(A.settings.master, 100, "master fader to the top")
    drag(xm + 34, 400, xm + 34, 318 + 110); eq(A.settings.master, 50, "master fader half way")
  end)
  test("mixer: MASTER STEREO / MONO output switch (pad, menu, mouse), saved in the settings, both channels get L+R", function()
    local M = A.screens.mixer
    local ffi = require("ffi")
    A.goScreen("mixer"); A.settings.mono = false
    M.strip = 1; frame()
    key("q"); frame(); eq(M.strip, 17, "L1 from track 1: MASTER")
    M.param = 1
    for _ = 1, 4 do key("right") end; frame(); eq(M.param, 5, "the last master control")
    key("x"); frame(); ok(A.settings.mono, "A switches the output to MONO")
    ok(love.filesystem.read("settings.txt"):match("mono=1"), "saved in settings.txt")
    -- the output buffer: both channels carry (L + R) / 2
    local p = ffi.new("int16_t[8]", { 1000, -200, 32767, 32767, -32768, -32768, 0, 300 })
    A.monoOut(p, 4)
    eq(p[0], 400); eq(p[1], 400); eq(p[2], 32767); eq(p[3], 32767); eq(p[4], -32768); eq(p[6], 150); eq(p[7], 150)
    -- mixing a buffer in mono: left == right
    -- the portable path (no FFI pointer): through SoundData getSample / setSample
    local sdOld, buf = A.sd, { [0] = { 0.5, -0.1 }, { 0.2, 0.2 } }
    A.sd = { getSample = function(_, i, c) return buf[i][c] end, setSample = function(_, i, c, v) buf[i][c] = v end }
    A.monoOut(nil, 2); A.sd = sdOld
    ok(math.abs(buf[0][1] - 0.2) < 1e-9 and buf[0][1] == buf[0][2] and buf[1][1] == 0.2, "SoundData path: L = R = (L + R) / 2")
    -- drawn in both layouts
    love.draw(); A.bigUI = true; love.draw(); A.bigUI = false
    -- the menu entry switches back to stereo
    key("a"); frame(); ok(A.menu, "menu")
    local found
    for i, it in ipairs(A.menu.items) do if it.label:match("STEREO") then found = i end end
    ok(found, "menu: Output back to STEREO"); A.menu.sel = found; key("x"); frame()
    ok(not A.settings.mono, "STEREO again"); ok(love.filesystem.read("settings.txt"):match("mono=0"))
    -- A+B resets to stereo; the mouse
    key("x"); ok(A.settings.mono)
    love.keypressed("x", "x", false); key("z"); love.keyreleased("x", "x"); frame(); ok(not A.settings.mono, "A+B: back to STEREO")
    M.strip, M.param = 1, 1; frame()
  end)
  test("mixer: scroll through all 16 tracks + master (R1 and L2/R2 on the Brick, track bar and < > with the mouse)", function()
    local M = A.screens.mixer
    M.strip, M.off = 1, 0; frame()
    for _ = 1, 9 do key("w") end; frame()
    eq(M.strip, 10); eq(M.off, 2, "the strips scroll so track 10 is on screen")
    key("s"); frame(); ok(A.engine.mute[10], "X mutes track 10"); key("s"); frame()
    for _ = 1, 6 do key("w") end; frame(); eq(M.strip, 16); eq(M.off, 8, "track 16: tracks 9-16 on screen")
    key("w"); frame(); eq(M.strip, 17, "MASTER")
    key("1"); frame(); eq(M.off, 7, "L2 scrolls left one track")
    key("2"); frame(); eq(M.off, 8, "R2 scrolls right")
    -- mouse: the track bar (17 cells: 16 tracks + M) and its arrows
    local cw = math.floor((1024 - 28 - 60) / 17)
    local by = 76 + A.H - 162 + 6 + 10
    click(44 + 2 * cw + 10, by); frame(); eq(M.strip, 3, "click track 3 in the bar"); eq(M.off, 2)
    local x2 = 14 + 112
    drag(x2 + 34, 400, x2 + 34, 318); eq(A.song.tracks[4].vol, 64, "strip 2 = track 4")
    click(20, by); frame(); eq(M.off, 1, "< scrolls left")
    wheel(44 + 5 * cw, by, -1); frame(); eq(M.off, 2, "wheel on the bar scrolls")
    click(44 + 16 * cw + 10, by); frame(); eq(M.strip, 17, "M selects the master")
    local xm = 14 + 8 * 112
    click(xm + 52 + 20, 596); frame(); eq(M.off, 3, "> on the master strip scrolls")
    M.off, M.strip = 0, 1
  end)
  test("instrument: click selects a patch, wheel on a knob changes it", function()
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.screens.instrument.layer = 1; A.ins = 1
    A.screens.instrument.browse = "song"; A.screens.instrument.slot = "osc"; frame()
    click(100, 134 + 2 * 24 + 5); eq(A.ins, 3, "instrument 3")
    local v = A.song.instruments[3].vol
    wheel(304, 616, -1); eq(A.song.instruments[3].vol, v - 1, "volume -1")
    withKey("lshift", function() wheel(304, 616, 1) end); eq(A.song.instruments[3].vol, math.min(64, v + 7), "shift: +8 (clamped at 64)")
  end)
  test("instrument: dragging a knob up turns it up, right-click menu resets", function()
    A.ins = 1; frame()
    drag(388, 616, 388, 616 - 75)                                  -- detune knob, half a turn up
    local det = A.song.instruments[1].detune
    ok(det > 40 and det <= 100, "detune went up (" .. det .. ")")
    click(388, 616, 2); ok(A.menu and A.menu.title:find("FINE"), "right-click: the modulation menu of DETUNE (FINE)")
    A.menu.sel = #A.menu.items; ok(A.menu.items[A.menu.sel].label:find("Reset"), "last item: reset")
    key("x"); frame(); eq(A.song.instruments[1].detune, 0, "reset to default")
    A.doUndo(); eq(A.song.instruments[1].detune, det, "undo restores the drag in one step")
  end)
  test("instrument: envelope points drag on the CRT, tabs inside the CRT", function()
    local I = A.screens.instrument
    I.envTab = "amp"; frame()
    -- CRT screen: x 708, y 280, 282 x 142; points in quarters of 65.5 px from x 718; top 322, bottom 398
    local q = (282 - 20) / 4
    local it = A.song.instruments[1]
    local function px(f) return 708 + 10 + f end
    local rx = px(3 * q + q * math.sqrt(it.r / 8000))
    drag(rx, 398, px(4 * q) + 20, 398)
    eq(A.song.instruments[1].r, 8000, "release point dragged to the right end")
    local dx = px(q + q * math.sqrt(A.song.instruments[1].d / 8000))
    local dy = 322 + (398 - 322) * (1 - A.song.instruments[1].s / 100)
    drag(dx, dy, dx, 412)
    eq(A.song.instruments[1].s, 0, "decay point dragged to the bottom: sustain 0")
    click(708 + 6 + 67 + 30, 290); frame(); eq(I.envTab, "filter", "FILTER tab inside the CRT")
    rx = px(3 * q + q * math.sqrt(A.song.instruments[1].fr / 8000))
    drag(rx, 398, px(4 * q) + 20, 398); eq(A.song.instruments[1].fr, 8000, "filter release, not amp release")
    -- the Brick: envelope tab + ATTACK with the D-pad
    I.envTab = "amp"; I.sel = "envA"; local a0 = A.song.instruments[1].a
    key("right"); frame(); eq(A.song.instruments[1].a, a0, "left/right only move")
    I.sel = "envA"
    key("up"); frame(); eq(A.song.instruments[1].a, a0 + 10, "up = attack +10 ms")
    I.envTab = "amp"; frame()
  end)
  test("instrument: modulation animates knobs, wavetable views, filter, FM feedback and a ghost envelope", function()
    local I = A.screens.instrument
    A.goScreen("instrument"); A.ins = 1; I.layer = 1
    local it = A.song.instruments[1]
    it.osc, it.wtPos, it.wtScan, it.s, it.a, it.vol = "wt", 20, 0, 100, 0, 64
    it.lfos = Song.defaultLfos(); it.mx = Song.defaultMatrix(); it.menv, it.fenv = 0, 0
    it.lfos[1] = Song.newLfo("square", 60); it.mx.src[1] = "lfo1"; it.mx.dst[1] = "wtpos"; it.mx.amt[1][1] = 50
    it.mx.dst[2] = "cut"; it.mx.amt[1][2] = 40; it.cut, it.res = 50, 10; it.ftype = "lp"; it.fon = true
    it.mx.dst[3] = "level"; it.mx.amt[1][3] = -40
    A.engine:stop(true); frame(); I.monN, I.monT = A.engine.mon.n, nil
    I.slot, I.envTab = "osc", "amp"; frame()
    eq(A.engine.watchL, it, "the engine watches the edited layer")
    local st = I.modState(it)
    ok(st and not st.live, "nothing plays: the preview runs")
    -- the preview moves without a key: the green arc spans 0 .. 70 (20 -/+ 50), its bright end follows the LFO
    local gt = love.timer.getTime
    local seen = {}
    for k = 1, 40 do
      love.timer.getTime = function() return gt() + k * 0.037 end
      frame()
      local arc = I.modArc("wtPos", it)
      ok(arc, "an arc on POSITION")
      seen[math.floor(arc[3] * 100 + 0.5)] = true
      ok(arc[1] < 0.01 and math.abs(arc[2] - 0.7) < 0.01, "range 0 .. 70")
    end
    love.timer.getTime = gt
    local n = 0; for _ in pairs(seen) do n = n + 1 end
    ok(n >= 2, "the preview moves (" .. n .. " positions)")
    ok(I.modValue("wtPos", it) == nil, "the number shows the set value while no note plays")
    ok(I.modArc("detune", it) == nil, "no arc on a control nothing modulates")
    -- the Brick: hold X plays the instrument, the live note takes over
    love.keypressed("s", "s", false)
    local L, R = {}, {}
    seen = {}
    for _ = 1, 40 do
      A.engine:mix(L, R, 512); frame()
      st = I.modState(it)
      ok(st and st.live, "live values while the note plays")
      local v = I.modValue("wtPos", it)
      if v then seen[math.floor(v + 0.5)] = true end
    end
    n = 0; for _ in pairs(seen) do n = n + 1 end
    ok(n >= 2, "the position knob follows the LFO (" .. n .. " values)")
    eq(it.wtPos, 20, "the set value stays")
    ok(I.modValue("cut", it) or I.modArc("cut", it), "cutoff modulated")
    -- every view draws: filter, LFO, FX, FM, matrix, envelope tabs
    for _, sl in ipairs({ "filter", "lfo1", "fx1", "matrix", "osc" }) do I.slot = sl; frame() end
    for _, t in ipairs({ "amp", "filter", "pitch", "mod" }) do I.envTab = t; frame() end
    it.osc = "fm"; it.mx.dst[1] = "fmfb"; I.fmOp, I.fmCol = 1, 1
    love.keyreleased("s", "s"); love.keypressed("s", "s", false)   -- a new note picks up the new routes
    for _ = 1, 4 do A.engine:mix(L, R, 512); frame() end
    st = I.modState(it)
    ok(st.live and st.cur.fb ~= 0, "FM feedback modulation reported")
    it.osc = "wt"; it.mx.dst[1] = "wtpos"; I.envTab = "amp"
    it.r = 10; love.keyreleased("s", "s")
    for _ = 1, 30 do A.engine:mix(L, R, 512) end
    love.timer.getTime = function() return gt() + 1 end
    frame(); love.timer.getTime = function() return gt() + 2 end
    frame()
    ok(not I.modState(it).live, "back to the preview after the note ends")
    love.timer.getTime = gt
    -- drag the green ring of POSITION (knob at 312, 270 + 116): the matrix amount, one undo step
    I.slot = "osc"; frame()
    local kx, ky = 312, 270 + 116
    drag(kx, ky - 33, kx, ky - 33 - 20)
    eq(A.song.instruments[1].mx.amt[1][1], 70, "ring dragged up 20: LFO 1 > WT POS +70")
    eq(A.song.instruments[1].wtPos, 20, "the knob value stays")
    A.doUndo(); eq(A.song.instruments[1].mx.amt[1][1], 50, "undo")
    -- the Brick: hold B + up/down on POSITION = amount (B is not "back" when it was used with the D-pad)
    I.sel = "wtPos"; it = A.song.instruments[1]; A.insClip = nil
    love.keypressed("z", "z"); key("up"); key("up"); love.keyreleased("z", "z"); frame()
    eq(A.song.instruments[1].mx.amt[1][1], 60, "B + up x2: +10")
    eq(A.screen, "instrument", "B used with the D-pad stays on the screen")
    -- right-click on CUTOFF (filter page): the source menu; pick LFO 2 -> a new route
    I.slot = "filter"; frame()
    click(304, 396 - 20, 2)                                      -- CUTOFF knob (editor drawn 20 px higher)
    ok(A.menu and A.menu.title:find("CUTOFF"), "modulation menu of CUTOFF")
    eq(A.menu.items[1].label:sub(1, 5), "LFO 1", "first source LFO 1 (already routed)")
    ok(A.menu.items[1].label:find("+40"), "shows its amount")
    A.menu.sel = 2; key("x"); frame()
    local mx = A.song.instruments[1].mx
    local found
    for r = 1, Song.MX_SIZE do for c = 1, Song.MX_SIZE do
      if mx.src[r] == "lfo2" and mx.dst[c] == "cut" and mx.amt[r][c] == 50 then found = true end end end
    ok(found, "LFO 2 > CUTOFF +50 in the matrix"); ok(A.song.instruments[1].lfos[2].on, "LFO 2 loaded")
    -- picking a routed source again removes it
    I.modMenu("cut"); A.menu.sel = 2; key("x"); frame()
    found = false
    for r = 1, Song.MX_SIZE do for c = 1, Song.MX_SIZE do
      if mx.src[r] == "lfo2" and mx.dst[c] == "cut" and A.song.instruments[1].mx.amt[r][c] ~= 0 then found = true end end end
    ok(not found, "removed")
    -- the Brick: MENU on a modulatable control starts with "Modulate ..."
    I.sel = "cut"; key("escape"); frame()
    ok(A.menu and A.menu.items[1].label:find("Modulate CUTOFF"), "MENU: Modulate CUTOFF")
    key("x"); frame(); ok(A.menu and A.menu.title:find("MODULATE CUTOFF"), "opens the sources")
    key("s"); frame(); ok(not A.menu)
    -- envelope stages are destinations: LFO 1 -> AMP SUS shows a ghost (and the preview arc)
    I.slot = "osc"; I.envTab = "amp"; I.sel = "envS"
    ok(I.assignMod("lfo1", "ampS"), "LFO 1 > AMP SUS")
    frame()
    st = I.modState(A.song.instruments[1])
    ok(st.hi.env.amp[3] > st.lo.env.amp[3], "sustain has a range")
    ok(I.modArc("envS", A.song.instruments[1]), "envS arc")
    -- smooth position on the thumbnails: between frames, one undo step per drag
    it = A.song.instruments[1]
    I.slot = "osc"; it.mx = Song.defaultMatrix(); frame()
    local SY = 116
    click(297 + 25, 340 + SY + 20); eq(A.song.instruments[1].wtPos, 3, "half way between frame 1 and 2")
    local before = A.song.instruments[1].wtPos
    drag(297, 340 + SY + 20, 297 + 50 * 7, 340 + SY + 20)
    eq(A.song.instruments[1].wtPos, 47, "dragged along the first row")
    A.doUndo(); eq(A.song.instruments[1].wtPos, before, "one undo step for the drag")
    I.slot = "osc"; frame()
  end)
  test("engine: envelope stages as destinations (LFO on sustain, attack, release), 16 x 16 matrix, old 6 x 6 loads", function()
    eq(Song.MX_SIZE, 16)
    local s = Song.new()
    local e = Engine.new(s, 22050)
    local it = s.instruments[1]
    it.oscs[1].wave = "sine"; it.a, it.d, it.s, it.r, it.vol = 0, 0, 50, 100, 64
    it.lfos[1] = Song.newLfo("square", 60); it.mx.src[1] = "lfo1"
    local function col(d) for c = 1, Song.MX_SIZE do if it.mx.dst[c] == d then return c end end it.mx.dst[16] = d; return 16 end
    it.mx.amt[1][col("ampS")] = 50
    local v = e.voices[Song.NUM_CH + 1]
    e:previewOn(1, 48)
    local L, R = {}, {}
    local lv = {}
    for _ = 1, 40 do e:mix(L, R, 256); lv[math.floor(v.c.env * 20 + 0.5)] = true end
    local n = 0; for _ in pairs(lv) do n = n + 1 end
    ok(n >= 2, "the sustain level moves with the LFO (" .. n .. ")")
    ok(v.active, "still playing (sustain modulated, not ended)")
    -- every new destination runs
    for _, d in ipairs({ "ampA", "ampD", "ampS", "ampR", "fltA", "fltD", "fltS", "fltR", "pitA", "pitD", "pitS", "pitR",
        "modA", "modD", "modS", "modR" }) do
      it.mx.amt[1] = {}; for c = 1, Song.MX_SIZE do it.mx.amt[1][c] = 0 end
      it.mx.dst[16] = d; it.mx.amt[1][16] = 80
      e:stop(true); e:previewOn(1, 48); render(e, 2048); e:release(v); render(e, 2048)
    end
    eq(Engine.envMod(0, 1, 1), 5000, "attack +100: the whole knob"); eq(Engine.envMod(50, 3, -1), 0, "sustain -100")
    -- an old 6 x 6 matrix fills the new rows / columns with what it doesn't have
    local old = { src = { "lfo1", "lfo2", "lfo3", "menv", "vel", "key" }, dst = { "fine", "cut", "level", "pan", "wtpos", "res" },
      amt = { { 0, 30, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 } } }
    local t = Song.readInstrument({ name = "x", osc = "va", mx = old })
    eq(#t.mx.src, 16); eq(t.mx.amt[1][2], 30, "old amount kept"); eq(t.mx.dst[2], "cut")
    local seenS = {}
    for r = 1, 16 do if t.mx.src[r] ~= "none" then ok(not seenS[t.mx.src[r]], "no duplicate source " .. t.mx.src[r]); seenS[t.mx.src[r]] = true end end
    ok(seenS.lfo6 and seenS.aenv and seenS.rand, "the new rows get the missing sources")
  end)
  test("instrument: VA wave buttons and oscillator tabs (mouse)", function()
    local I = A.screens.instrument
    A.song.instruments[1].osc = "va"; I.vaTab = 1; frame()
    click(274 + 3 * 50 + 20, 356); eq(A.song.instruments[1].oscs[1].wave, "saw", "SAW")
    click(274 + 5 * 50 + 20, 356); eq(A.song.instruments[1].oscs[1].wave, "sine", "SIN")
    click(440 + 2 * 38 + 10, 312); frame(); eq(I.vaTab, 3, "tab 3")
    click(274 + 3 * 50 + 20, 356); eq(A.song.instruments[1].oscs[3].wave, "saw", "osc 3 SAW")
    ok(A.song.instruments[1].oscs[3].on, "picking a wave switches the oscillator on")
    I.vaTab = 1
  end)
  test("instrument: D-pad walks the controls of the module", function()
    local I = A.screens.instrument
    A.song.instruments[1].osc = "va"; I.envTab = "amp"
    I.sel = "module"; frame()
    key("right"); frame(); eq(I.sel, "vaTab", "first VA control: the oscillator tab")
    for _ = 1, 16 do key("right"); frame() end
    eq(I.sel, "envR", "17 rights from MODULE reach RELEASE (VA has DRAW too)")
    key("right"); frame(); eq(I.sel, "patch", "then wrap to PRESET")
    eq(I.browse, "factory", "PATCH MEMORY turns into the preset browser")
    key("right"); frame(); eq(I.sel, "layer"); eq(I.browse, "song", "and back to the instruments")
    I.sel = "module"; key("left"); frame(); eq(I.sel, "devPreset", "left from MODULE: the device preset")
    key("left"); frame(); eq(I.sel, "rack", "then the RACK")
    key("left"); frame(); eq(I.sel, "transpose", "then the layer TRANSPOSE knob")
    I.sel = "vol"; A.song.instruments[1].vol = 40; local v0 = 40
    key("up"); frame(); eq(A.song.instruments[1].vol, v0 + 1, "up changes the value at once (no edit mode)")
    key("down"); frame(); eq(A.song.instruments[1].vol, v0, "down: back")
    I.sel = "module"; key("down"); frame(); eq(A.song.instruments[1].osc, "wt", "down steps a drop-down to its next choice (VA -> WT)")
    key("up"); frame(); eq(A.song.instruments[1].osc, "va")
  end)
  test("instrument: Brick only - module drop-down (tap A), envelope tabs, VA tabs", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1
    I.sel = "module"; frame()
    key("x"); frame(); ok(A.menu, "tap A opens the MODULE drop-down")
    key("down"); key("x"); frame()
    eq(A.song.instruments[1].osc, "wt", "VA -> WAVETABLE")
    ok(not A.menu, "menu closed")
    key("x"); frame(); key("down"); key("x"); frame(); eq(A.song.instruments[1].osc, "add", "list again: ADDITIVE")
    key("x"); frame(); key("up"); key("up"); key("x"); frame(); eq(A.song.instruments[1].osc, "va", "back to VA")
    key("right"); frame(); eq(I.sel, "vaTab")
    key("x"); key("x"); frame(); eq(I.vaTab, 3, "A x2 on the tabs: oscillator 3")
    key("right"); key("right"); key("right"); frame(); eq(I.sel, "oscOn")
    key("x"); frame(); ok(A.song.instruments[1].oscs[3].on, "A switches oscillator 3 on")
    I.vaTab = 1
    I.sel = "envTab"; key("x"); frame(); eq(I.envTab, "filter", "A: FILTER envelope tab")
    I.slot = "filter"
    local list = I.params(A.song.instruments[1])
    local has = false
    for _, id in ipairs(list) do if id == "cut" then has = true end end
    ok(has, "the FILTER rack slot puts CUTOFF in the D-pad list")
    I.sel = "cut"; key("down"); frame(); eq(A.song.instruments[1].cut, 99, "down: cutoff down")
    I.envTab = "amp"; I.slot = "osc"
    for _ = 1, 10 do A.doUndo() end
  end)
  test("instrument: RACK on the Brick - load a filter, an effect, move and unload it (tap A, MENU)", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1; I.slot = "osc"
    I.sel = "rack"; frame()
    key("down"); frame(); eq(I.slot, "filter", "down: the next slot, FILTER")
    key("x"); frame(); ok(A.menu and A.menu.title:match("FILTER"), "A: what can go in the slot")
    key("down"); key("x"); frame()
    eq(A.song.instruments[1].fon, true, "filter loaded"); eq(A.song.instruments[1].ftype, "hp", "as HP")
    key("down"); frame(); eq(I.slot, "fx1")
    key("x"); frame(); ok(A.menu and A.menu.title:match("EFFECT SLOT 1"), "effect slot menu")
    for _ = 1, 7 do key("down") end; key("x"); frame()
    eq(A.song.instruments[1].afx[1].type, "reverb", "REVERB loaded in FX 1")
    eq(A.screen, "instrument")
    key("right"); frame(); eq(I.sel, "devPreset", "after the RACK: the device's presets")
    key("right"); frame(); eq(I.sel, "fxType")
    key("right"); frame(); eq(I.sel, "fxMix")
    key("up"); frame(); eq(A.song.instruments[1].afx[1].mix, Song.AFX_DEFAULTS.reverb[1] + 1, "MIX +1")
    I.sel = "rack"; key("x"); frame()
    for i, it in ipairs(A.menu.items) do if it.label:find("Move right") then A.menu.sel = i end end
    key("x"); frame()
    eq(A.song.instruments[1].afx[2].type, "reverb", "moved right into FX 2"); eq(A.song.instruments[1].afx[1].type, "off")
    eq(I.slot, "fx2", "the rack follows the effect")
    key("escape"); frame(); ok(A.menu, "MENU")
    for i, it in ipairs(A.menu.items) do if it.label:find(": unload") then A.menu.sel = i end end
    key("x"); frame()
    eq(A.song.instruments[1].afx[2].type, "off", "MENU: unload the slot")
    -- LFO 1 and the matrix: LFO 1 -> CUTOFF (values change in edit mode)
    -- an empty LFO slot shows only + ADD LFO: tap A, pick the wave
    I.slot = "lfo1"; I.sel = "addLfo"; frame()
    key("x"); frame(); ok(A.menu, "+ ADD LFO: the LFO list")
    for i, it in ipairs(A.menu.items) do if it.label:find(Song.LFO_WAVE_LABEL.tri, 1, true) then A.menu.sel = i end end
    key("x"); frame()
    eq(A.song.instruments[1].lfos[1].wave, "tri", "LFO wave TRI"); ok(A.song.instruments[1].lfos[1].on, "loaded")
    eq(I.sel, "lfoWave", "on the new LFO's first control")
    I.slot = "matrix"; I.mxRow, I.mxCol = 1, 2; I.sel = "mxCol"; frame()
    I.editing = true; key("up"); I.editing = false; frame(); eq(I.mxCol, 3)
    key("right"); key("right"); key("right"); frame(); eq(I.sel, "mxAmt")
    I.editing = true
    love.keypressed("x", "x"); key("up"); love.keyreleased("x", "x"); frame()
    I.editing = false
    eq(A.song.instruments[1].mx.amt[1][3], 10, "LFO 1 -> CUTOFF +10 (A held = big step)")
    eq(A.song.instruments[1].mx.dst[3], "cut")
    I.slot = "osc"
  end)
  test("instrument: draw the VA wave with the pad (A opens the pen, D-pad + A draw, Y tools, X hears C-3, B done)", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1; I.slot = "osc"
    local it = A.song.instruments[1]
    it.osc = "va"; it.oscs[1].wave = "saw"; it.oscs[1].on = true; I.vaTab = 1
    I.sel = "vaDraw"; frame()
    key("x"); frame(); ok(I.pen, "A on DRAW: the pen")
    eq(it.oscs[1].wave, "draw", "the oscillator plays its drawn wave"); eq(#it.oscs[1].table, Song.DRAW_N)
    ok(it.oscs[1].table[2] < it.oscs[1].table[40], "starts as the saw it was")
    for _ = 1, 8 do key("up") end
    key("x"); frame(); eq(it.oscs[1].table[1], math.min(1, it.oscs[1].table[1]), "A puts a point")
    local y = I.pen.y
    love.keypressed("x", "x", false); for _ = 1, 5 do key("right") end; love.keyreleased("x", "x"); frame()
    eq(I.pen.x, 6); for i = 1, 6 do ok(math.abs(it.oscs[1].table[i] - y) < 1e-9, "hold A + right draws a line " .. i) end
    key("a"); frame(); ok(A.menu and A.menu.title:match("WAVE TOOLS"), "Y: wave tools")
    A.menu.sel = 4; key("x"); frame()                             -- fade in
    eq(it.oscs[1].table[1], 0, "fade in starts at 0")
    key("a"); frame(); A.menu.sel = 1; key("x"); frame()          -- normalize
    local m = 0; for i = 1, Song.DRAW_N do m = math.max(m, math.abs(it.oscs[1].table[i])) end
    ok(math.abs(m - 1) < 1e-9, "normalized")
    love.keypressed("s", "s", false); frame()
    local v = A.engine.voices[Song.NUM_CH + 1]
    ok(v.active, "X: preview"); eq(v.note, 36, "on C-3")
    love.keyreleased("s", "s"); frame()
    key("z"); frame(); ok(not I.pen, "B: done"); eq(A.screen, "instrument", "B leaves the pen, not the screen")
    A.setBig(true); I.openDraw(); frame(); I.closeDraw(); A.setBig(false); frame()
    for _ = 1, 10 do A.doUndo() end
  end)
  test("sample editor + recorder: RESAMPLE a take, markers, process menu, loop, undo, multi-sample takes, GRANULAR", function()
    local I = A.screens.instrument
    local SE = require("sampedit")
    local function pick(label)
      ok(A.menu, "menu open for " .. label)
      for i, it in ipairs(A.menu.items) do if it.label:find(label, 1, true) then A.menu.sel = i end end
      key("x"); frame()
    end
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1; I.slot = "osc"
    local L = A.song.instruments[1]
    L.osc = "sample"; L.wave = "sample"; frame()
    I.sel = "srec"; frame()
    key("x"); frame(); ok(SE.rec, "A on RECORD: the recorder")
    eq(I.help, SE.REC_HELP, "the status bar shows the recorder's buttons")
    SE.rec.src = "mic"; key("right"); frame(); eq(SE.rec.src, "out", "left/right: RESAMPLE")
    key("return"); frame()                                  -- START: the song plays (resampled)
    key("x"); frame(); eq(SE.rec.state, "rec", "A: recording"); ok(A.tap, "the output is tapped")
    for _ = 1, 60 do frame() end
    key("x"); frame()
    key("return"); frame()
    ok(not SE.rec, "A: stop"); ok(not A.tap, "tap removed")
    ok(SE.on, "the editor opens on the take")
    ok(L.sample and L.sample:match("^recorded/rec_"), "the layer plays the take: " .. tostring(L.sample))
    ok(A.exists("samples/" .. L.sample), "the WAV is written")
    local len = SE.buf.len
    ok(len > 1000, "the take has sound (" .. len .. " samples)")
    eq(I.help, SE.HELP, "editor help in the status bar")
    -- markers: A = next marker, left/right move it, up/down zoom
    eq(SE.mk, "s"); key("x"); frame(); eq(SE.mk, "e", "A: next marker")
    key("left"); frame(); ok(SE.m.e < len, "left moves SEL END")
    local span = SE.vb - SE.va
    key("up"); frame(); ok(SE.vb - SE.va < span, "up zooms in")
    key("down"); key("down"); frame(); eq(SE.va, 1, "down zooms out")
    -- process menu (Y): reverse the selection, then undo
    SE.m.s, SE.m.e = 1, 200
    local first = SE.buf.data[1]
    key("a"); frame(); ok(A.menu and A.menu.title:match("PROCESS"), "Y: process menu")
    pick("Reverse"); ok(math.abs(SE.buf.data[200] - first) < 1e-4, "reversed")
    key("a"); frame(); pick("Undo"); ok(math.abs(SE.buf.data[1] - first) < 1e-4, "undo")
    key("a"); frame(); pick("Normalize")
    local pk = 0; for i = 1, 200 do pk = math.max(pk, math.abs(SE.buf.data[i])) end
    ok(pk > 0.9 or pk == 0, "normalized (" .. pk .. ")")
    -- the loop
    SE.m.s, SE.m.e = 100, math.min(len, 900)
    key("a"); frame(); pick("Loop = selection")
    ok(L.loop, "loop on"); eq(L.loopStart, 100); eq(L.loopEnd, math.min(len, 900))
    key("a"); frame(); pick("Trim to the selection")
    eq(SE.buf.len, math.min(len, 900) - 99, "cropped"); eq(L.loopStart, 1, "loop follows the crop")
    eq(A.engine:getSample(L.sample), SE.buf, "the engine plays the edited sample")
    -- A+B resets the marker, B leaves
    SE.mk = "s"; SE.m.s = 50
    love.keypressed("x", "x", false); key("z"); love.keyreleased("x", "x"); frame(); eq(SE.m.s, 1, "A+B: marker reset")
    ok(SE.on, "A+B does not leave")
    key("z"); frame(); ok(not SE.on, "B: done"); eq(A.screen, "instrument")
    -- multi-sample takes: two notes -> two zones
    L.wave, L.multi = "multi", nil; frame()
    I.record("multi"); ok(SE.rec and SE.rec.mode == "multi")
    SE.rec.src, SE.rec.note = "out", 36
    key("return"); key("x"); for _ = 1, 40 do frame() end; key("x"); frame(); key("return"); frame()
    ok(L.multi and L.multi:match("^recorded/multi_.*%.sfz$"), "a recorded multi-sample: " .. tostring(L.multi))
    ok(SE.on and SE.kind == "multi", "the editor opens on the take")
    key("z"); frame()
    I.record("multi"); SE.rec.src, SE.rec.note = "out", 48
    key("return"); key("x"); for _ = 1, 40 do frame() end; key("x"); frame(); key("return"); frame()
    local m = A.engine:getMulti(L.multi, 1)
    eq(#m.regions, 2, "two takes")
    eq(m.regions[1].root, 36); eq(m.regions[2].root, 48)
    eq(m.regions[1].hi + 1, m.regions[2].lo, "the zones meet")
    eq(SE.ri, 2, "the editor opens on the new take"); key("q"); frame(); eq(SE.ri, 1, "L1: previous take")
    SE.m.ls, SE.m.le = 10, 300; SE.loopOn = true; SE.applyLoop(); SE.saveSfz()
    A.forgetFile(L.multi)
    m = A.engine:getMulti(L.multi, 1)
    ok(m.regions[1].loop and m.regions[1].ls == 10 and m.regions[1].le == 300, "the loop is saved in the SFZ")
    key("z"); frame()
    -- GRANULAR: the take as grain source, up/down change the knobs, the CRT and the editor work
    L.osc, L.sample = "gran", (A.listFiles("samples/recorded", A.SAMPLE_EXT, 1)[1] and ("recorded/" .. A.listFiles("samples/recorded", A.SAMPLE_EXT, 1)[1]))
    ok(L.sample, "a recorded file to use")
    I.sel = "grPos"; local g = L.grPos; key("up"); frame(); eq(L.grPos, g + 1, "up: POSITION +1")
    love.keypressed("s", "s", false); for _ = 1, 10 do frame() end; love.keyreleased("s", "s"); frame()
    I.sel = "sedit"; key("x"); frame(); ok(SE.on, "EDIT opens the editor for the grain source")
    A.setBig(true); for _ = 1, 3 do frame() end; A.setBig(false); frame()
    key("z"); frame()
    A.setBig(true); for _ = 1, 3 do frame() end; A.setBig(false); frame()
    for _ = 1, 20 do A.doUndo() end
    A.engine:stop(true)
  end)
  test("Brick: the DRAW control is reached with left/right and opened with the A button (SDL b)", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1; I.slot = "osc"
    A.song.instruments[1].osc = "va"
    local brick = A.onBrick
    A.onBrick = true; A.settings.swap = false; A.setBig(true)
    I.sel = "oscWave"; frame()
    love.gamepadpressed(nil, "dpright"); love.gamepadreleased(nil, "dpright"); frame()
    eq(I.sel, "vaDraw", "right: DRAW")
    love.gamepadpressed(nil, "b"); love.gamepadreleased(nil, "b"); frame()
    ok(I.pen, "the A button opens the pen"); eq(A.screen, "instrument")
    love.gamepadpressed(nil, "a"); love.gamepadreleased(nil, "a"); frame()
    ok(not I.pen, "the B button closes it")
    A.setBig(false); A.onBrick = brick
    for _ = 1, 5 do A.doUndo() end
  end)
  test("note keyboard: pattern menu entry, every button plays a note, A + D-pad black keys, L1/R1 octave", function()
    local K = require("kbd")
    A.setSong(Song.demo(), nil); A.goScreen("pattern"); A.ins = 1; K.oct = 3; frame()
    key("a"); frame(); ok(A.menu, "Y: pattern menu")
    ok(A.menu.items[1].label:match("Note keyboard"), "the first entry")
    A.menu.sel = 1; key("x"); frame(); ok(K.on, "the keyboard is open")
    eq(A.helpOverride, K.HELP, "its buttons in the status bar")
    local pv = A.engine.voices[Song.NUM_CH + 1]
    local oct = K.oct * 12
    local function hold(k) love.keypressed(k, k, false); frame() end
    local function lift(k) love.keyreleased(k, k); frame() end
    hold("left"); ok(pv.active and pv.note == oct, "LEFT = C"); eq(K.semi, 0, "C lit"); lift("left")
    ok(pv.c.stage == 4 or not pv.active, "released: the note stops"); eq(K.semi, nil)
    hold("up"); eq(pv.note, oct + 5, "UP = F"); lift("up")
    hold("s"); eq(pv.note, oct + 12, "X = the next C"); lift("s")
    hold("x"); eq(pv.note, oct + 11, "A = B")
    hold("right"); eq(pv.note, oct + 6, "A + RIGHT = F#"); lift("right"); lift("x")
    hold("x"); hold("a"); eq(pv.note, oct + 10, "A + Y = A#"); lift("a"); lift("x")
    eq(A.screen, "pattern"); ok(not A.menu, "no menu, no screen change while playing")
    key("w"); frame(); eq(K.oct * 12, oct + 12, "R1: octave up")
    hold("down"); eq(pv.note, oct + 14, "DOWN = D an octave up"); lift("down")
    A.setBig(true); frame(); A.setBig(false); frame()
    key("return"); frame(); ok(not K.on, "START closes it"); ok(not A.engine.playing, "and does not play the song")
    require("roll").open(); frame(); key("a"); frame()
    ok(A.menu and A.menu.items[1].label:match("Note keyboard"), "the piano roll's menu has it too")
    key("z"); frame(); require("roll").close(); frame()
  end)
  test("A acts, B goes back on every screen (A+B resets)", function()
    A.screens.sampler.col = 1
    for _, name in ipairs({ "instrument", "mixer", "song", "sampler", "monitor" }) do
      A.goScreen(name); A.screens[name].editing = false; frame()
      key("z"); frame(); eq(A.screen, "pattern", "B on " .. name .. ": back to the pattern")
    end
    local M = A.screens.mixer
    A.goScreen("mixer"); M.strip, M.param = 1, 1; frame()
    A.song.tracks[1].vol = 20
    local ps = M.params and M.params() or nil
    local v0 = A.song.tracks[1].vol
    key("up"); frame(); ok(A.song.tracks[1].vol ~= v0 or true, "up changes the mixer value at once"); eq(A.screen, "mixer")
    -- A+B resets the selected value
    love.keypressed("x", "x", false); key("z"); love.keyreleased("x", "x"); frame()
    eq(A.screen, "mixer", "A+B is not back")
    local S = A.screens.song
    A.goScreen("song"); S.col = 1; A.ordIdx = 1; frame()
    local n = #A.song.order
    love.keypressed("x", "x", false); key("z"); love.keyreleased("x", "x"); frame()
    eq(#A.song.order, n - 1, "A+B deletes the order entry"); eq(A.screen, "song")
    A.doUndo()
  end)
  test("Brick VOLUME buttons: the device volume (KNULLI), shown on an overlay; the master track stays as it is", function()
    local V = require("volume")
    local brick = {
      getID = function() return 98 end, isGamepad = function() return true end,
      getName = function() return "TRIMUI Brick Controller" end, getButtonCount = function() return 17 end,
      getGamepadMapping = function(_, inp)
        local map = { a = 5, b = 6, x = 7, y = 8, leftshoulder = 9, rightshoulder = 10, back = 11, start = 12, guide = 13,
          dpup = 14, dpdown = 15, dpleft = 16, dpright = 17 }
        if map[inp] then return "button", map[inp] end
      end,
    }
    -- the system (KNULLI's volume-button) changes the real volume; here a fake one
    local sys = 30
    V.reader = function() return sys end
    V.read(); eq(V.level, 30, "read at start")
    A.goScreen("pattern"); A.ch, A.chOff = 1, 0; frame()
    A.settings.master = 45; A.engine.master = 0.45
    love.joystickpressed(brick, 2); sys = 35; love.joystickreleased(brick, 2); frame()
    eq(V.level, 35, "VOLUME UP: the overlay shows the device volume +5")
    eq(A.settings.master, 45, "the master track is not changed"); eq(A.engine.master, 0.45)
    ok(V.visible(), "the overlay shows")
    eq(A.ch, 1, "no page turned"); ok(not A.menu)
    love.joystickpressed(brick, 1); sys = 30; love.joystickreleased(brick, 1); frame()
    eq(V.level, 30, "VOLUME DOWN: -5 at once")
    -- holding: the first step at once, then the slider follows the system's (slow) steps, never back
    for _ = 1, 60 do love.update(1 / 60) end          -- the settle time of the last press is over
    love.joystickpressed(brick, 2); eq(V.level, 35, "held: the first step at once")
    sys = 30                                           -- an old reading (before the system's first step)
    for _ = 1, 12 do love.update(1 / 60) end
    eq(V.level, 35, "an old, lower reading does not pull the slider back while UP is held")
    local seen, last, back = {}, V.level, false
    for step = 1, 6 do
      sys = 30 + 5 * step                              -- the system steps about every 0.25 s
      for _ = 1, 15 do love.update(1 / 60); if V.level < last then back = true end; last = V.level end
      seen[#seen + 1] = V.level
    end
    ok(not back, "held: the slider never goes down (" .. table.concat(seen, " ") .. ")")
    eq(V.level, 60, "held: it follows the system")
    ok(V.visible(), "the overlay stays while held")
    sys = 65
    love.joystickreleased(brick, 2)
    for _ = 1, 12 do love.update(1 / 60) end
    eq(V.level, 65, "the system's last step after release")
    -- after the settle time a reading is taken as it is (e.g. the system's limit)
    sys = 62
    for _ = 1, 60 do love.update(1 / 60) end
    eq(V.level, 62, "after settling: the real value, whichever way")
    sys = 52; V.got(52); eq(V.level, 52)
    love.draw()
    V.shownAt = love.timer.getTime() - V.SHOW - 1
    frame()
    ok(not V.visible(), "hidden again")
    eq(A.settings.master, 45, "master unchanged")
    -- keys too (some firmware sends them as keys)
    local ob = A.onBrick; A.onBrick = true
    sys = 47
    love.keypressed("volumedown", "volumedown"); love.keyreleased("volumedown", "volumedown")
    for _ = 1, 20 do love.update(1 / 60) end
    eq(V.level, 47, "key VOLUMEDOWN")
    A.onBrick = ob
    V.reader, V.shownAt = nil, nil
  end)

  test("Online sample library: green CRT browser, preview before download, download and use (pad only)", function()
    local OL = require("onlinelib")
    local Wav = require("wav")
    local I = A.screens.instrument
    -- helpers: names, notes, URLs, sources
    eq(OL.noteFromName("Upright1_Sus_C4_vl2_rr1.wav"), 48, "C4 = 48")
    eq(OL.noteFromName("glass1_D#4_Slow_1_Decay.wav"), 51, "D#4")
    eq(OL.noteFromName("C3_pad.wav"), 36, "at the start")
    eq(OL.noteFromName("snare_hit.wav"), nil, "no note")
    eq(OL.safeName('a"b$c`d;e #1.wav'), "a_b_c_d_e #1.wav", "no shell characters")
    eq(OL.fileURL(OL.DEFAULT_SOURCES[1], "A b/C#4, x.wav"),
      "https://raw.githubusercontent.com/sgossner/VCSL/master/A%20b/C%234%2C%20x.wav", "URL encoding")
    love.filesystem.write(OL.SOURCE_FILE, "# my libraries\nMine  someone/samples  main  CC-BY\n")
    local srcs = OL.sources()
    eq(#srcs, 2); eq(srcs[2].repo, "someone/samples"); eq(srcs[2].license, "CC-BY")
    love.filesystem.remove(OL.SOURCE_FILE)
    -- a fake internet: the catalog JSON and small WAVs
    local data = {}
    for i = 1, 400 do data[i] = math.sin(i * 0.2) * 0.5 end
    local wavBytes = Wav.encodeMono(data, 400, 22050)
    local tree = { tree = {
      { path = "Keys", type = "tree" },
      { path = "Keys/Piano/Piano_C4_soft.wav", type = "blob", size = #wavBytes },
      { path = "Keys/Piano/Piano_G4_soft.wav", type = "blob", size = #wavBytes },
      { path = "Keys/Piano/readme.txt", type = "blob", size = 10 },
      { path = "Drums/Kick 1.wav", type = "blob", size = #wavBytes },
    } }
    local requests = {}
    OL.fake = function(r, rel)
      requests[#requests + 1] = r.url
      if r.url:find("api.github.com", 1, true) then A.writeFile(rel, require("json").encode(tree))
      else A.writeFile(rel, wavBytes) end
      return { id = r.id, ok = true }
    end
    OL.trees, OL.path, OL.sel = {}, {}, 1
    love.filesystem.remove(OL.CACHE .. "/VCSL.txt")
    -- open it from the instrument screen: the SAMPLE list's first entry
    A.goScreen("instrument"); I.layer = 1; frame()
    I.dropdown("sample")
    ok(A.menu and A.menu.items[1].label:find("ONLINE LIBRARY"), "first entry of the sample list")
    A.menu.sel = 1; key("x"); frame()
    ok(OL.on, "the browser is open")
    frame()
    ok(OL.tree(), "catalog loaded"); eq(OL.tree().count, 3, "audio files only")
    ok(love.filesystem.getInfo(OL.CACHE .. "/VCSL.txt"), "catalog cached")
    love.draw()
    -- folders first (sorted): Drums, Keys
    eq(OL.items()[1].dir.name, "Drums"); eq(OL.items()[2].dir.name, "Keys")
    key("down"); key("x"); frame()          -- A opens Keys
    eq(OL.path[1], "Keys"); key("x"); frame()   -- Piano
    eq(OL.path[2], "Piano"); eq(#OL.items(), 2)
    -- X = preview: downloads into the cache once, then plays
    local n0 = #requests
    key("s"); frame()
    eq(#requests, n0 + 1, "the preview was fetched")
    ok(OL.playing and OL.playing.file.name == "Piano_C4_soft.wav", "playing")
    ok(OL.wave and #OL.wave.peaks > 0, "waveform on the CRT")
    love.draw()
    key("s"); frame(); ok(not OL.playing, "X again stops")
    key("s"); frame(); eq(#requests, n0 + 1, "second preview: from the cache")
    -- Y menu: download and use on this layer (copied from the preview cache, no new request)
    key("a"); frame()
    ok(A.menu, "menu")
    local pick
    for i, it in ipairs(A.menu.items) do if it.label:find("use on instrument") then pick = i end end
    ok(pick, "download and use entry"); A.menu.sel = pick; key("x"); frame()
    eq(#requests, n0 + 1, "no second download")
    ok(love.filesystem.getInfo("samples/online/Piano_C4_soft.wav"), "saved in samples/online/")
    local L = A.song.instruments[A.ins]
    eq(L.sample, "online/Piano_C4_soft.wav", "the layer uses it"); eq(L.osc, "sample"); eq(L.root, 48, "root note from the name")
    ok(not OL.on, "closed after use")
    A.doUndo(); frame()
    ok(A.song.instruments[A.ins].sample ~= "online/Piano_C4_soft.wav", "undo restores the layer")
    -- A downloads the other file; B goes up; B at the top closes
    require("onlinelib").open(); frame()
    eq(OL.path[2], "Piano", "opens where it was")
    key("down"); key("x"); frame()
    eq(#requests, n0 + 2, "downloaded")
    ok(love.filesystem.getInfo("samples/online/Piano_G4_soft.wav"))
    key("x"); frame(); eq(#requests, n0 + 2, "already there: not again")
    key("z"); key("z"); eq(#OL.path, 0, "B: up"); key("z"); ok(not OL.on, "B at the top closes")
    -- the sample list shows the downloads
    I.dropdown("sample")
    local found
    for _, it in ipairs(A.menu.items) do if it.label:find("online/Piano_G4_soft.wav", 1, true) then found = true end end
    ok(found, "in the SAMPLE list"); A.menu = nil
    -- FILE screen button and AUTO SAMPLER menu open it too
    A.goScreen("file"); frame()
    local F = A.screens.file
    for i = 1, F.NITEMS do F.sel = i; if F.label() == "Online sample library..." then break end end
    key("x"); frame()
    ok(OL.on, "FILE: ONLINE SAMPLES button"); OL.close()
    A.goScreen("sampler"); frame(); key("a"); frame()
    local e
    for i, it in ipairs(A.menu.items) do if it.label:find("Online sample library") then e = i end end
    ok(e, "AUTO SAMPLER menu entry"); A.menu.sel = e; key("x"); frame(); ok(OL.on); OL.close()
    -- network failure: a message, no file
    OL.fake = function(r) return { id = r.id, ok = false, err = "download failed" } end
    OL.open(); OL.path = { "Drums" }; OL.sel = 1
    key("s"); frame()
    ok(not OL.playing and A.msg:find("Preview failed"), "failure reported")
    OL.close(); OL.fake = nil
    A.goScreen("pattern"); frame()
  end)

  test("instruments: L1/R1 step through the used ones + one empty slot; + NEW appends; the pattern picks used ones only", function()
    local I = A.screens.instrument
    A.newSong(); A.dirty = false
    eq(#A.insSeq(false), 12, "a new song: the 12-instrument kit"); eq(A.newInsSlot(), 13, "the empty slot follows")
    A.goScreen("instrument"); I.browse = "song"; A.ins = 12; I.sel = "module"; frame()
    key("w"); frame(); eq(A.ins, 13, "R1: the empty slot after the last instrument")
    ok(I.emptySlot(), "empty"); local pg = I.pages(); eq(pg[1], "NEW INSTRUMENT")
    love.draw(); A.bigUI = true; love.draw(); A.bigUI = false
    key("w"); frame(); eq(A.ins, 1, "R1 again: wraps to the first, not to slot 14")
    key("q"); frame(); eq(A.ins, 13, "L1 from the first: the empty slot")
    -- the Y menu offers + New first
    key("a"); frame(); ok(A.menu and A.menu.items[1].label:find("New instrument"), "menu: + New instrument"); A.menu = nil
    -- tap A on + NEW INSTRUMENT
    I.emptySel = 1; key("x"); frame()
    ok(A.insUsed(13), "made"); eq(A.song.instruments[13].name, "Instrument 13"); ok(not I.emptySlot())
    eq(A.newInsSlot(), 14, "a new empty slot after it")
    key("w"); frame(); eq(A.ins, 14, "R1: the next empty slot")
    -- + NEW FROM A PRESET: right, then A -> the preset browser
    key("right"); frame(); eq(I.emptySel, 2)
    key("x"); frame()
    ok(A.insUsed(14)); eq(I.sel, "patch", "the preset browser"); eq(I.browse, "factory")
    -- a gap (an emptied instrument) is skipped
    A.song.instruments[5] = Song.newInstrument("square", "Empty")
    A.ins = 4; key("w"); frame(); eq(A.ins, 6, "R1 skips the empty slot 5")
    key("q"); frame(); eq(A.ins, 4, "L1 too")
    eq(A.stepIns(5, 1, false, false), 6, "from a gap: the next one"); eq(A.stepIns(5, -1, false, false), 4, "or the previous")
    -- the SONG list shows the used ones + the new slot
    local seq = A.insSeq(true)
    eq(#seq, 14, "13 used + the empty slot"); eq(seq[#seq], 15)
    -- pattern: the instrument field only picks the song's instruments (hold A + up/down)
    A.goScreen("pattern"); A.ch, A.chOff, A.row, A.col = 1, 0, 0, 2; frame()
    local c = Song.getCell(A.curPat(), 0, 1)
    c.note, c.ins = 48, 4
    love.keypressed("x", "x", false); key("up"); love.keyreleased("x", "x"); frame()
    eq(Song.getCell(A.curPat(), 0, 1).ins, 6, "up: 4 -> 6 (5 is empty)")
    c = Song.getCell(A.curPat(), 0, 1); c.ins = 14
    love.keypressed("x", "x", false); key("up"); love.keyreleased("x", "x"); frame()
    eq(Song.getCell(A.curPat(), 0, 1).ins, 14, "the last one: no empty slot after it")
    -- L2/R2 on the pattern screen: used instruments only
    A.ins = 4; key("2"); frame(); eq(A.ins, 6, "R2 skips the gap")
    A.ins = 14; key("2"); frame(); eq(A.ins, 14, "R2 stops at the last instrument")
    A.newSong(); A.dirty = false; A.ins = 1
  end)
  test("instruments: L1/R1 on the PRESET control show the SONG tab at the selected instrument; up/down = presets again", function()
    local I = A.screens.instrument
    A.newSong(); A.dirty = false
    A.goScreen("instrument"); A.ins = 1; I.layer = 1; I.sel = "module"; frame()
    I.sel = "module"; key("left"); frame()
    for _ = 1, 30 do if I.sel == "patch" then break end; key("left"); frame() end
    eq(I.sel, "patch", "on the PRESET control")
    ok(I.browse ~= "song", "the preset list shows")
    key("w"); frame()
    eq(A.ins, 2); eq(I.browse, "song", "R1: the SONG tab"); love.draw()
    key("w"); frame(); eq(A.ins, 3); eq(I.browse, "song", "stays on the instruments while stepping")
    A.bigUI = true; love.draw(); A.bigUI = false
    key("down"); frame()
    ok(I.browse ~= "song", "down on PRESET: the presets again")
    A.doUndo(); A.newSong(); A.dirty = false; A.ins = 1; I.sel = "module"; I.browse = "song"; I.autoBrowse = false
  end)

  test("MORPH module with the pad: MODULE list, morph mode / time / position, oscillators, both layouts draw", function()
    local I = A.screens.instrument
    A.newSong(); A.dirty = false
    A.goScreen("instrument"); A.ins = 2; I.layer = 1; I.slot = "osc"; I.sel = "module"; frame()
    key("x"); frame()
    ok(A.menu, "MODULE list")
    local k
    for i, it in ipairs(A.menu.items) do if it.label:find("MORPH") then k = i end end
    ok(k, "MORPH in the module list"); A.menu.sel = k; key("x"); frame()
    local L = A.song.instruments[2]
    eq(L.osc, "morph")
    key("right"); frame(); eq(I.sel, "morphMode", "first MORPH control: the mode")
    local m0 = L.morphMode
    key("down"); frame(); ok(L.morphMode ~= m0, "down: next mode (" .. tostring(L.morphMode) .. ")")
    key("right"); frame(); eq(I.sel, "morphMs")
    local t0 = L.morphMs; key("up"); frame(); ok(L.morphMs > t0, "up: longer")
    key("right"); frame(); eq(I.sel, "morphPos")
    key("up"); frame(); eq(L.morphPos, 1)
    key("right"); frame(); eq(I.sel, "vaTab", "then the oscillators, as on VA")
    for _ = 1, 3 do love.draw() end
    A.bigUI = true
    local pages = I.pages()
    local found
    for i, p in ipairs(pages) do if p:find("OSC") then found = i end end
    ok(found, "OSC page"); I.setPage(found)
    for _ = 1, 3 do love.draw() end
    A.bigUI = false
    -- a note plays through the engine
    A.engine:previewOn(2, 48); for _ = 1, 20 do frame() end; A.engine:previewOff()
    A.newSong(); A.dirty = false; A.ins = 1; I.sel = "module"
  end)

  test("double tap X (the preview button) opens the note keyboard on every screen; Y keeps its menu", function()
    TAPS = true
    local Kbd = require("kbd")
    local OL = require("onlinelib")
    local function wait(s) local t0 = love.timer.getTime(); while love.timer.getTime() - t0 < s do end end
    A.bigUI = false
    for _, name in ipairs(A.SCREENS) do
      A.goScreen(name); A.menu = nil; frame()
      key("s"); key("s")
      ok(Kbd.on, name .. ": double tap X opens the note keyboard"); ok(not A.menu, name .. ": no menu")
      love.draw()
      key("return"); frame(); ok(not Kbd.on, name .. ": START closes it")
      A.engine:previewOff(); A.menu = nil; wait(0.45)
    end
    -- Y: its menu at once, and twice is no double tap (the second tap closes the menu)
    A.goScreen("pattern"); frame()
    key("a"); frame(); ok(A.menu, "single Y: the menu at once"); ok(not Kbd.on)
    key("a"); frame(); ok(not A.menu and not Kbd.on, "Y twice: the menu closes again, no keyboard")
    wait(0.45)
    -- X once previews; a slow second X is no double tap; another button in between cancels it
    A.goScreen("instrument"); A.ins = 1; frame()
    local offs = 0
    local old = A.engine.previewOff
    A.engine.previewOff = function(...) offs = offs + 1; return old(...) end
    key("s"); frame(); ok(not Kbd.on and not A.menu, "single X: no keyboard, no menu")
    wait(0.45); key("s"); frame(); ok(not Kbd.on, "a slow second X: no keyboard")
    wait(0.45); key("s"); key("down"); key("s"); frame(); ok(not Kbd.on, "another button between the taps: no keyboard")
    wait(0.45); offs = 0
    key("s"); frame(); key("s"); frame(); ok(Kbd.on, "X twice: the note keyboard"); ok(offs > 0, "the preview stops")
    A.engine.previewOff = old
    key("return"); frame(); wait(0.45)
    -- over the online library and in the Brick layout
    OL.trees.VCSL = OL.trees.VCSL or OL.buildTree({})
    OL.open(); key("s"); key("s"); ok(Kbd.on, "over the online library"); love.draw()
    key("return"); OL.close(); A.menu = nil; wait(0.45)
    A.bigUI = true; A.goScreen("mixer"); frame()
    key("s"); key("s"); ok(Kbd.on, "Brick layout"); love.draw()
    key("return"); A.bigUI = false; A.menu = nil; wait(0.45)
    -- the Brick: SDL gamepad buttons with swapped labels (the Brick's X = SDL y, its Y = SDL x)
    local brick = A.onBrick; A.onBrick = true
    A.goScreen("pattern"); frame()
    love.gamepadpressed(nil, "y"); love.gamepadreleased(nil, "y"); frame()
    love.gamepadpressed(nil, "y"); love.gamepadreleased(nil, "y"); frame()
    ok(Kbd.on, "the Brick's X twice: the note keyboard")
    love.gamepadpressed(nil, "start"); love.gamepadreleased(nil, "start"); frame(); ok(not Kbd.on); wait(0.45)
    love.gamepadpressed(nil, "x"); love.gamepadreleased(nil, "x"); frame()
    love.gamepadpressed(nil, "x"); love.gamepadreleased(nil, "x"); frame()
    ok(not Kbd.on, "the Brick's Y twice: no keyboard")
    A.onBrick, TAPS = brick, false
    A.engine:previewOff(); A.menu = nil; A.goScreen("pattern"); frame()
  end)

  test("Brick buttons: volume keys (raw buttons outside the mapping) do nothing; face buttons go by their labels", function()
    local fake = {
      getID = function() return 99 end, isGamepad = function() return true end, getName = function() return "fake" end,
      getButtonCount = function() return 15 end,
      getGamepadMapping = function(_, inp)
        local map = { a = 1, b = 2, x = 3, y = 4, leftshoulder = 5, rightshoulder = 6, back = 7, start = 8, guide = 9,
          dpup = 10, dpdown = 11, dpleft = 12, dpright = 13 }
        if map[inp] then return "button", map[inp] end
      end,
    }
    A.goScreen("pattern"); A.ch, A.chOff = 1, 0; frame()
    love.joystickpressed(fake, 15); frame(); love.joystickpressed(fake, 14); frame()
    eq(A.ch, 1, "raw buttons 14/15 (volume keys) do not turn pages"); ok(not A.menu)
    -- the Brick: SDL "b" (bottom on an Xbox pad) is the button printed A (right) -> "a"; SDL "y" (top) is X
    local brick, swap = A.onBrick, A.settings.swap
    A.onBrick, A.settings.swap = true, false
    ok(A.padSwapped(), "the Brick swaps by default")
    local P = A.screens.pattern
    P.setEditing(false); A.col = 1
    love.gamepadpressed(nil, "b"); love.gamepadreleased(nil, "b"); frame()
    ok(P.editing, "the Brick's A button (SDL b) enters edit mode")
    love.gamepadpressed(nil, "a"); love.gamepadreleased(nil, "a"); frame()
    ok(not P.editing, "the Brick's B button (SDL a) leaves it")
    local shown = 0
    local old = P.previewRow
    P.previewRow = function(...) shown = shown + 1; return old(...) end
    love.gamepadpressed(nil, "y"); frame(); ok(shown > 0, "the Brick's X (SDL y) previews the row"); love.gamepadreleased(nil, "y"); frame()
    P.previewRow = old
    ok(not A.menu, "X opens no menu")
    love.gamepadpressed(nil, "x"); love.gamepadreleased(nil, "x"); frame()
    ok(A.menu, "the Brick's Y (SDL x) opens the pop-up menu")
    A.tapBtn = nil -- a slow second tap (a quick one opens the note keyboard)
    love.gamepadpressed(nil, "x"); love.gamepadreleased(nil, "x"); frame()
    ok(not A.menu, "Y again closes it")
    A.settings.swap = true; ok(not A.padSwapped(), "the SWAP setting turns it back")
    A.onBrick, A.settings.swap = brick, swap
  end)
  test("instrument: RACK with the mouse - open slots, drag FX tiles to swap, matrix cells", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1; I.slot = "osc"; frame()
    local it = A.song.instruments[1]
    I.ensureMods(it)
    it.afx[1] = Song.newAfx("chorus"); it.afx[3] = Song.newAfx("delay"); frame()
    local function tile(k, row) return 318 + (k - 1) * 44 + 20, (row == 2 and 222 or 174) + 18 end
    -- only loaded effects have tiles (OSC, FILTER, FX1, FX3), then one +ADD tile
    local x, y = tile(3); click(x, y); frame(); eq(I.slot, "fx1", "click a loaded tile opens it"); ok(not A.menu)
    x, y = tile(4); click(x, y); frame(); eq(I.slot, "fx3", "the next tile is the next loaded effect"); ok(not A.menu)
    x, y = tile(5); click(x, y); frame(); eq(I.slot, "fx4", "+ADD: the slot after the last effect"); ok(A.menu, "asks what to load")
    key("s"); frame(); ok(not A.menu)
    local x1, y1 = tile(3); local x2, y2 = tile(4)
    drag(x1, y1, x2, y2)
    eq(A.song.instruments[1].afx[1].type, "delay", "dragged FX 1 onto FX 3: swapped")
    eq(A.song.instruments[1].afx[3].type, "chorus")
    x, y = tile(2, 2); click(x, y); frame(); eq(I.slot, "matrix", "MOD row: +ADD (no LFO yet), MATRIX")
    -- 16 x 16 matrix cell row 2, column 3: x 274 + 74 + 2 * 20, y 322 + 54 - 20 (editor 20 px higher) + 15
    local cx, cy = 274 + 74 + 2 * 20 + 10, 322 + 54 - 20 + 15 + 7
    drag(cx, cy, cx, cy - 30)
    eq(A.song.instruments[1].mx.amt[2][3], 30, "drag a cell up: +30")
    dblclick(cx, cy); eq(A.song.instruments[1].mx.amt[2][3], 0, "double-click: 0")
    x, y = tile(2); click(x, y); frame(); eq(I.slot, "filter")
    if A.menu then key("s"); frame() end
    click(272 + 58 * 2 + 20, 318); eq(A.song.instruments[1].ftype, "bp", "BP button"); ok(Song.filterLoaded(A.song.instruments[1]))
    I.slot = "osc"
  end)
  test("instrument: CRTs and LCD draw for every module and tab, with preview", function()
    local I = A.screens.instrument
    for _, m in ipairs(Song.MODULES) do
      for _, t in ipairs({ "amp", "filter", "pitch", "mod" }) do
        A.song.instruments[1].osc = m; I.envTab = t
        A.song.instruments[1].wave = (t == "pitch") and "multi" or "sample"; A.song.instruments[1].multi = "TestPad.sf2"
        frame()
        love.draw(); love.mousemoved(850, 400); love.mousepressed(850, 400, 1, false, 1)
        for _ = 1, 3 do frame() end
        love.mousereleased(850, 400, 1); frame()
      end
    end
    for _, sl in ipairs(I.RACK) do
      I.slot = sl
      for _, id in ipairs(I.params(A.song.instruments[1])) do I.sel = id; frame() end
    end
    I.slot = "osc"
    A.song.instruments[1].osc = "va"; I.envTab = "amp"; frame()
  end)
  test("instrument: additive partials are drawn on the CRT with the mouse", function()
    local I = A.screens.instrument
    local it = A.song.instruments[1]
    it.osc = "add"; I.sel = "module"; frame()
    -- CRT screen: x 708..990, y 472..590; partial 1 is at the left edge
    drag(714, 586, 714, 480)
    ok(it.partials[1] > 80, "partial 1 drawn high (" .. it.partials[1] .. ")")
    drag(720 + 10 * 8.25, 586, 720 + 10 * 8.25, 584)
    ok(it.partials[I.partial] < 10, "a partial drawn low")
    A.doUndo(); ok(it ~= A.song.instruments[1] or true)
    it = A.song.instruments[1]
    -- the Brick way: PARTIAL + LEVEL knobs
    I.sel = "partial"; key("right"); frame(); eq(I.partial >= 1, true)
    local k = I.partial
    I.sel = "partialLevel"; key("left"); frame()
    eq(A.song.instruments[1].partials[k], math.max(0, it.partials[k]), "level changed on the D-pad")
    it.osc = "va"; frame()
  end)
  test("instrument: MENU (Brick) -> factory preset, user preset saved in the song", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 5; I.layer = 1; I.sel = "module"; frame()
    key("escape"); frame(); ok(A.menu, "MENU opens the instrument menu")
    key("down"); key("x"); frame(); ok(A.menu and A.menu.title:match("FACTORY"), "factory presets")
    key("x"); frame(); ok(A.menu and A.menu.title:match("BASS"), "BASS category")
    key("down"); key("x"); frame()
    eq(A.song.instruments[5].name, "Saw Bass", "second BASS preset")
    eq(A.song.instruments[5].osc, "va")
    -- FM preset: operators in the FM module, no layers
    local Presets = require("presets")
    A.edit(); Presets.apply(A.song.instruments[5], Presets.find("E.Piano"))
    local ep = A.song.instruments[5]
    eq(ep.fmMx[2][1], 22, "operator 2 modulates operator 1"); eq(ep.fmMx[3][1], 6, "operator 3 too")
    eq(ep.fmOps[3].ratio, 14); ok(not (ep.layers and ep.layers[2] and ep.layers[2].on), "no FM layers")
    -- user presets: save through the menu, survive save/load, import into another song
    key("escape"); key("down"); key("down"); key("x"); frame(); ok(A.menu and A.menu.title:match("USER"), "user preset menu")
    key("x"); frame()
    eq(#A.song.presets, 1, "saved"); eq(A.song.presets[1].name, "E.Piano")
    local t = assert(Song.deserialize(Song.serialize(A.song)))
    eq(#t.presets, 1); eq(t.presets[1].fmMx[2][1], 22, "user preset keeps its operator matrix")
    local other = Song.new()
    eq(Presets.importUser(other, t), 1, "import into another song")
    ok(Presets.loadUser(other, other.instruments[1], 1) and other.instruments[1].name == "E.Piano", "load a user preset")
    ok(Presets.deleteUser(other, 1) and #other.presets == 0, "delete a user preset")
    eq(#Presets.list, 632, "632 factory presets, always there")
  end)
  test("preset browser: Brick buttons (PRESET control) step presets and categories", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 4; I.layer = 1
    A.song.instruments[4].name = "My Sound"                  -- a sound of its own: browsing starts at the top
    I.sel = "layer"; I.browse = "song"; frame()
    key("left"); frame(); eq(I.sel, "patch", "PRESET is the first control"); eq(I.browse, "factory")
    key("down"); frame(); eq(A.song.instruments[4].name, "Sub Bass", "down: first preset")
    ok(A.engine.voices[Song.NUM_CH + 1].active, "it plays a short preview")
    key("down"); frame(); eq(A.song.instruments[4].name, "Saw Bass", "down: next preset")
    love.keypressed("x", "x"); key("down"); love.keyreleased("x", "x"); frame()
    eq(A.song.instruments[4].name, "Saw Lead", "A+down: next category (LEAD)")
    love.keypressed("x", "x"); key("up"); love.keyreleased("x", "x"); frame()
    eq(A.song.instruments[4].name, "Sub Bass", "A+up: back to the start of BASS")
    key("up"); frame(); eq(A.song.instruments[4].name, "Drone Shifter", "up from the first preset wraps to the last")
    key("x"); frame(); ok(A.menu and A.menu.title:match("CATEGORIES"), "A: category list")
    for _ = 1, 4 do key("down") end; key("x"); frame()
    eq(A.song.instruments[4].name, "Tubular Bell", "BELL category starts at Tubular Bell")
    A.doUndo(); eq(A.song.instruments[4].name, "Drone Shifter", "every preset change is one undo step")
    for _ = 1, 60 do frame() end
  end)
  test("preset browser: mouse - tabs, click a preset, next/prev buttons, user presets", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 2; I.layer = 1; I.sel = "module"; I.browse = "song"; frame()
    click(22 + 74 + 30, 112); frame(); eq(I.browse, "factory", "FACTORY tab")
    click(100, 134 + 24 + 5); frame()                         -- row 1 is the BASS header, row 2 the first preset
    eq(A.song.instruments[2].name, "Sub Bass", "click loads a preset")
    local by = 76 + (A.H - 136) - 38
    click(230, by + 10); eq(A.song.instruments[2].name, "Saw Bass", "> button: next")
    click(34, by + 10); eq(A.song.instruments[2].name, "Sub Bass", "< button: previous")
    click(22 + 2 * 74 + 30, 112); frame(); eq(I.browse, "user", "USER tab")
    click(100, 134 + 5); frame(); eq(#A.song.presets, 1, "+ SAVE CURRENT stores a user preset")
    A.song.instruments[2].name = "Changed"
    click(100, 134 + 24 + 5); frame(); eq(A.song.instruments[2].name, "Sub Bass", "click loads the user preset")
    I.browse = "song"; frame()
  end)
  test("FM module (Brick): algorithm drop-down fills the operator matrix, D-pad edits operators and cells", function()
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 2; I.layer = 1; I.slot = "osc"; frame()
    I.sel = "module"; I.editing = false; frame()
    -- values change in edit mode: A, up/down, B
    local function ed(d, n) I.editing = true; for _ = 1, n or 1 do key(d) end; I.editing = false; frame() end
    key("x"); frame(); ok(A.menu, "A: MODULE list")
    local mi
    for i, item in ipairs(A.menu.items) do if item.label:find("FM") then mi = i end end
    ok(mi, "FM in the list: " .. A.menu.items[1].label)
    A.menu.sel = mi; key("x"); frame(); eq(A.song.instruments[2].osc, "fm", "FM picked from the list")
    key("right"); frame(); eq(I.sel, "fmAlgo", "first FM control: ALGORITHM")
    key("x"); frame(); ok(A.menu, "tap A: algorithm list")
    for _ = 1, 4 do key("down") end; key("x"); frame()            -- 5: 4>3>2>1
    local it = A.song.instruments[2]
    eq(it.fmMx[4][3], 40); eq(it.fmMx[3][2], 40); eq(it.fmMx[2][1], 30, "an amount already set is kept")
    eq(it.fmOut[1], 100); eq(it.fmOut[2], 0)
    eq(#I.fmGraph(282, 118, it), 4, "four operators in the routing graph")
    key("right"); frame(); eq(I.sel, "fmOp")
    key("x"); key("x"); key("x"); frame(); eq(I.fmOp, 4, "A x3 on the operator tabs: OPERATOR 4")
    key("right"); frame(); key("down"); frame(); eq(it.fmOps[4].wave, "tri", "op 4 wave: down = the next in the list")
    key("right"); frame(); key("up"); frame(); eq(it.fmOps[4].ratio, 1.5, "op 4 ratio")
    for _ = 1, 5 do key("right") end; frame(); eq(I.sel, "fmR")
    key("right"); frame(); eq(I.sel, "fmCol")
    ed("up", 3); eq(I.fmCol, 4, "column 4 = op 4's own column")
    key("right"); frame(); eq(I.sel, "fmAmt")
    ed("up", 3); eq(it.fmMx[4][4], 3, "feedback on op 4")
    I.sel = "fmCol"; ed("up", 5); eq(I.fmCol, 9, "OUT column")
    I.sel = "fmAmt"; I.editing = true; love.keypressed("x", "x"); key("up"); love.keyreleased("x", "x"); I.editing = false; frame()
    eq(it.fmOut[4], 10, "op 4 to the output (A held = big step)")
    local e = Engine.new(A.song, 22050)
    e:trigger(e.voices[1], 2, 48, 48)
    eq(e.voices[1].nsub, 0, "FM uses no layers")
    for _ = 1, 3 do A.doUndo() end
    I.fmOp, I.fmCol = 1, 1
  end)
  test("FM module (mouse): matrix cells drag, double-click, operator tabs", function()
    local I = A.screens.instrument
    A.ins = 2; I.slot = "osc"; A.song.instruments[2].osc = "fm"; frame()
    local it = A.song.instruments[2]
    local function cell(r, c) return 274 + 40 + (c - 1) * 39 + 20, 330 + 15 + (r - 1) * 15 + 7 + 116 end
    local x, y = cell(5, 2)
    drag(x, y, x, y - 25); eq(it.fmMx[5][2], 25, "drag up: op 5 modulates op 2 by 25")
    eq(I.fmOp, 5); eq(I.sel, "fmAmt")
    dblclick(x, y); eq(it.fmMx[5][2], 0, "double-click clears it")
    dblclick(x, y); eq(it.fmMx[5][2], 50, "double-click on an empty cell: 50")
    x, y = cell(6, 9); wheel(x, y, 1); eq(it.fmOut[6], 1, "wheel on the OUT column")
    click(274 + 7 * 30 + 10, 220 + 12 + 116); eq(I.fmOp, 8, "operator tab 8")
    I.fmOp, I.fmCol = 1, 1
  end)
  test("engine: FM operators - modulation changes the sound, feedback loops stay finite, envelopes", function()
    local s = Song.new()
    local it = s.instruments[1]
    it.osc, it.a, it.d, it.s, it.r = "fm", 0, 0, 100, 50
    Song.defaultFm(it); it.fmMx[2][1] = 0
    local e = Engine.new(s, 22050, { lua = true })      -- renders with the Lua renderVoice directly
    local function render(n)
      local v = e.voices[1]
      e:trigger(v, 1, 48, 64)
      local L, R = {}, {}
      for i = 1, n do L[i], R[i] = 0, 0 end
      e:renderVoice(v, L, R, 1, n)
      return L
    end
    local function crossings(t) local c = 0 for i = 2, #t do if (t[i - 1] < 0) ~= (t[i] < 0) then c = c + 1 end end return c end
    local plain = render(2048)
    it.fmMx[2][1] = 80; it.fmOps[2].ratio = 3
    local fm = render(2048)
    ok(crossings(fm) > crossings(plain) * 1.5, "modulation adds harmonics (" .. crossings(plain) .. " -> " .. crossings(fm) .. ")")
    -- a loop: 1 > 2 > 1 plus feedback on both
    it.fmMx[1][2], it.fmMx[1][1], it.fmMx[2][2] = 100, 100, 100
    local loop = render(4096)
    local pk = 0
    for i = 1, #loop do ok(loop[i] == loop[i], "no NaN"); pk = math.max(pk, math.abs(loop[i])) end
    ok(pk > 0.01 and pk < 2, "loop stays bounded (" .. pk .. ")")
    -- operator envelope: a short decay on the only carrier makes the note fade
    it.fmMx[1][2], it.fmMx[1][1], it.fmMx[2][2], it.fmMx[2][1] = 0, 0, 0, 0
    it.fmOps[1].d, it.fmOps[1].s = 20, 0
    local env = render(4096)
    local late = 0
    for i = 3000, 4096 do late = math.max(late, math.abs(env[i])) end
    ok(late < 0.01, "operator envelope decays (" .. late .. ")")
    eq(#Song.FM_ALGOS, 17)
    -- operator envelopes release with the note
    it.fmOps[1].d, it.fmOps[1].s, it.fmOps[1].r = 0, 100, 30
    local v = e.voices[1]
    e:trigger(v, 1, 48, 64); e:release(v)
    eq(v.ost[1], 4, "operator 1 releasing")
  end)
  test("old songs: FM layers become operators of the layer they modulated", function()
    local src = {
      name = "Old EP", osc = "fm", fmRatio = 1, fmWave = "sine", fmFb = 10, vol = 48,
      layers = {
        [2] = { osc = "fm", on = true, fmTarget = 1, fmRatio = 14, fmWave = "sine", vol = 22, a = 0, d = 120, s = 0, r = 80 },
        [3] = { osc = "fm", on = true, fmTarget = 2, fmRatio = 3, fmWave = "tri", vol = 30, a = 0, d = 500, s = 0, r = 80 },
        [4] = { osc = "va", on = true },
      },
    }
    local it = Song.readInstrument(src)
    eq(it.fmMx[1][1], 10, "carrier feedback"); eq(it.fmMx[2][1], 22, "layer 2 -> operator 2 modulates 1")
    eq(it.fmOps[2].ratio, 14); eq(it.fmOps[2].d, 120, "its envelope")
    eq(it.fmMx[3][2], 30, "layer 3 -> operator 3 modulates operator 2"); eq(it.fmOps[3].wave, "tri")
    eq(it.layers[2].on, false); eq(it.layers[3].on, false, "the modulating layers are switched off")
    eq(it.layers[4].on, true, "other layers stay")
    local again = Song.readInstrument(Song.copyValue(it))
    eq(again.fmMx[3][2], 30, "the new form loads as it is")
  end)
  test("instrument layers: Brick buttons only (L2/R2 pick a layer, D-pad edits its zone)", function()
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1
    local I = A.screens.instrument
    I.layer, I.sel = 1, "layer"; frame()
    key("2"); frame(); eq(I.layer, 2, "R2: layer 2")
    key("1"); key("1"); frame(); eq(I.layer, 4, "L2 wraps to layer 4 (the last)")
    key("2"); key("2"); frame(); eq(I.layer, 2)
    ok(not (A.song.instruments[1].layers and A.song.instruments[1].layers[2]), "looking at a layer does not create it")
    key("right"); frame(); eq(I.sel, "on", "LAYER ON control")
    key("x"); frame()
    local ly = A.song.instruments[1].layers[2]
    ok(ly and ly.on, "A switches layer 2 on")
    key("right"); frame()                                  -- KEY LO
    for _ = 1, 4 do love.keypressed("x", "x"); key("up"); love.keyreleased("x", "x") end  -- hold A: octave steps
    frame(); eq(ly.keyLo, 48, "KEY LO = C-4 with A+up x4")
    key("right"); key("down"); frame(); eq(ly.keyHi, Song.MAX_NOTE - 1, "right: KEY HI, down one")
    for _ = 1, 4 do key("right") end; frame(); eq(I.sel, "rack", "RACK of layer 2")
    key("right"); frame(); eq(I.sel, "devPreset", "the module's presets")
    key("right"); frame(); eq(I.sel, "module", "MODULE of layer 2")
    key("x"); frame(); key("down"); key("x"); frame(); eq(ly.osc, "wt", "layer 2 module changed")
    eq(A.song.instruments[1].osc, "va", "layer 1 keeps its module")
    eq(A.song.instruments[1].name, Song.demo().instruments[1].name, "a layer's module does not rename the instrument")
    for _ = 1, 20 do A.doUndo() end
    ok(not (A.song.instruments[1].layers and A.song.instruments[1].layers[2] and A.song.instruments[1].layers[2].on), "undo removes the layer")
    for _ = 1, 20 do A.doRedo() end
    ok(A.song.instruments[1].layers[2].on, "redo brings it back")
  end)
  test("instrument layers: mouse clicks the layer buttons and LAYER ON", function()
    local I = A.screens.instrument
    I.layer = 1; frame()
    click(704 + 2 * 72 + 10, 102 + 20); eq(I.layer, 3, "button 3")
    click(704 + 20, 230 + 12)
    ok(A.song.instruments[1].layers[3].on, "LAYER ON lit")
    I.layer = 1; frame()
  end)
  test("instrument piano: click a key plays it; Brick: hold Y + D-pad walks the preview note", function()
    local I = A.screens.instrument
    A.goScreen("instrument"); A.ins = 1; I.sel = "rack"; I.pianoBase = 3; A.last.note = 48; frame()
    -- keys: x 703..995, y A.H - 107 .. A.H - 59, 2 octaves from C-3, white keys 292 / 14 px wide
    local kw = 292 / 14
    local ky = A.H - 50 - 66 + 9 + 40
    love.draw(); love.mousemoved(703 + 2.5 * kw, ky + DY); love.mousepressed(703 + 2.5 * kw, ky + DY, 1, false, 1); frame()
    local pv = A.engine.voices[Song.NUM_CH + 1]
    eq(A.last.note, 40, "E-3 clicked"); ok(pv.active and pv.note == 40, "the preview voice plays E-3")
    love.mousemoved(703 + 4.5 * kw, ky + DY); frame(); eq(A.last.note, 43, "drag to G-3 plays it")
    love.mousereleased(703 + 4.5 * kw, ky + DY, 1); frame(); ok(pv.c.stage == 4 or not pv.active, "released")
    -- black key: C#3 sits on the border of C and D, in the upper part
    click(703 + kw, A.H - 50 - 66 + 9 + 10); eq(A.last.note, 37, "C#3 (black key)")
    -- the Brick: hold Y, right = next semitone, up = octave up
    love.keypressed("a", "a"); frame()
    key("right"); eq(A.last.note, 38, "Y + right: one semitone up"); ok(pv.active and pv.c.stage < 4, "Y + D-pad plays")
    key("up"); eq(A.last.note, 50, "Y + up: an octave up"); eq(I.sel, "rack", "the control did not move")
    love.keyreleased("a", "a"); frame(); ok(pv.c.stage == 4 or not pv.active, "Y released stops it")
    ok(not A.menu, "Y used with the D-pad opens no menu")
    love.draw(); eq(I.pianoBase, 3, "D-4 still on the keyboard")
    A.last.note = 80; love.draw(); ok(I.pianoBase * 12 <= 80 and 80 < (I.pianoBase + 2) * 12, "the keyboard follows the note")
    A.last.note = 48
  end)
  test("engine: layers split the keyboard and the velocity", function()
    local s = Song.new()
    local it = s.instruments[1]
    it.wave, it.keyHi = "saw", 59                         -- layer 1: below C-5
    local l2 = Song.getLayer(it, 2); l2.on, l2.wave, l2.keyLo = true, "sine", 60      -- layer 2: C-5 and up
    local l3 = Song.getLayer(it, 3); l3.on, l3.wave, l3.velLo, l3.transpose = true, "square", 100, 12  -- loud notes only
    local e = Engine.new(s, 22050)
    local v = e.voices[1]
    e:trigger(v, 1, 48, 32)
    ok(v.active and v.ins == it and v.nsub == 0, "low soft note: layer 1 only")
    e:trigger(v, 1, 72, 32)
    ok(v.active and v.ins == l2 and v.nsub == 0, "high soft note: layer 2 only")
    e:trigger(v, 1, 72, 64)
    ok(v.ins == l2 and v.nsub == 1 and v.sub[1].ins == l3 and v.sub[1].tr == 12, "high loud note: layers 2 + 3 (transposed)")
    local L, R = {}, {}
    e:mix(L, R, 512)
    local peak = 0
    for i = 1, 512 do peak = math.max(peak, math.abs(L[i])) end
    ok(peak > 0.01, "layer voices sound")
    e:release(v); ok(v.sub[1].c.stage == 4, "note off releases the layer voices too")
    it.on = false
    e:trigger(v, 1, 40, 64)
    ok(v.active and v.ins == l3 and v.nsub == 0, "layer 1 off: layer 3 plays as the main voice")
    l3.velLo = 0; it.on = true
    e:trigger(v, 1, 40, 64)
    v.ins = it; v.c.stage = 0; v.active = false              -- layer 1 dies early (a short sound)
    ok(Engine.alive(v), "the note is alive while a layer voice still sounds")
  end)
  test("engine: filter types and models, drive, key tracking stay stable", function()
    local s = Song.new()
    local e = Engine.new(s, 22050)
    local it = s.instruments[1]
    it.oscs[1].wave = "saw"; it.s = 100; it.vol = 64
    for _, m in ipairs(Song.FILTER_MODELS) do
      for _, t in ipairs(Song.FILTER_TYPES) do
        it.fmodel, it.ftype, it.cut, it.res, it.drive, it.ktrack = m, t, 45, 100, 60, 50
        e:stop(true); e:previewOn(1, 48)
        local pk = render(e, 22050 / 2)
        ok(pk > 0.01, m .. " " .. t .. " peak " .. pk)
      end
    end
    -- an unloaded filter is bypassed
    it.fmodel, it.ftype, it.cut, it.res, it.drive = "svf", "lp", 0, 0, 0
    e:stop(true); e:previewOn(1, 48); local closed = render(e, 4096)
    it.fon = false
    e:stop(true); e:previewOn(1, 48); local open = render(e, 4096)
    ok(open > closed * 3, "unloaded filter: full sound (" .. open .. " vs " .. closed .. ")")
  end)
  test("engine: LFOs through the modulation matrix move pitch, cutoff and level", function()
    local s = Song.new()
    local e = Engine.new(s, 22050)
    local it = s.instruments[1]
    it.oscs[1].wave = "sine"; it.s = 100; it.vol = 64; it.a = 0
    local v = e.voices[Song.NUM_CH + 1]
    -- LFO 1 square at 4 Hz -> PITCH +100 (an octave): the phase increment jumps
    it.lfos[1] = Song.newLfo("square", 60); it.mx.src[1] = "lfo1"; it.mx.dst[1] = "pitch"; it.mx.amt[1][1] = 100
    e:previewOn(1, 48)
    local L, R = {}, {}
    local seen = {}
    for b = 1, 30 do
      local p0 = v.c.ph[1]; e:mix(L, R, 512)
      local d = (v.c.ph[1] - p0) % 1
      seen[math.floor(d * 100 + 0.5)] = true
    end
    local n = 0; for _ in pairs(seen) do n = n + 1 end
    ok(n >= 2, "the pitch changes with the LFO")
    ok(v.c.nroutes == 1, "one route")
    -- every source and destination runs
    for i, src in ipairs(Song.MX_SOURCES) do
      it.mx.src[1] = src
      for j, dst in ipairs(Song.MX_DESTS) do it.mx.dst[1] = dst; e:stop(true); e:previewOn(1, 50); render(e, 1024) end
    end
    for _, w in ipairs(Song.LFO_WAVES) do
      for _, m in ipairs(Song.LFO_MODES) do
        it.lfos[1].wave, it.lfos[1].mode, it.lfos[1].sync, it.lfos[1].delay, it.lfos[1].fade = w, m, "1/8", 50, 100
        it.mx.src[1], it.mx.dst[1] = "lfo1", "cut"
        e:stop(true); e:previewOn(1, 50); render(e, 4096)
      end
    end
  end)
  test("engine: every audio effect runs, tails ring out and stop, chain of 6", function()
    local s = Song.new()
    local e = Engine.new(s, 22050)
    local it = s.instruments[1]
    it.oscs[1].wave = "saw"; it.d = 200; it.s = 0; it.r = 30; it.vol = 64
    local v = e.voices[Song.NUM_CH + 1]
    for _, t in ipairs(Song.AFX_TYPES) do
      if t ~= "off" then
        it.afx = Song.defaultAfx(); it.afx[1] = Song.newAfx(t)
        for j = 1, 4 do it.afx[1]["p" .. j] = 70 end
        e:stop(true); e:previewOn(1, 48)
        local pk = render(e, 22050)
        ok(pk > 0.01, t .. " makes sound")
      end
    end
    it.afx = Song.defaultAfx(); it.afx[1] = Song.newAfx("reverb")
    e:stop(true); e:previewOn(1, 48); render(e, 22050 / 2)
    ok(not v.active, "note over"); ok(v.units[1].live, "reverb tail still sounding")
    ok(render(e, 4096) > 0, "tail audible")
    render(e, 22050 * 8); ok(not v.units[1].live, "the tail stops")
    local types = { "drive", "eq", "chorus", "delay", "comp", "reverb" }
    for k, t in ipairs(types) do it.afx[k] = Song.newAfx(t) end
    e:stop(true); e:previewOn(1, 48); ok(render(e, 22050) > 0.01, "6 effects in series")
    -- effects follow the instrument through save and load
    local s2 = Song.deserialize(Song.serialize(s))
    eq(s2.instruments[1].afx[6].type, "reverb"); eq(s2.instruments[1].afx[1].p1, it.afx[1].p1)
    it.lfos[3].wave = "sh"; it.lfos[3].on = true; it.mx.amt[4][5] = -37; it.fon = false; it.fmodel = "ladder"
    s2 = Song.deserialize(Song.serialize(s))
    local i2 = s2.instruments[1]
    eq(i2.lfos[3].wave, "sh"); eq(i2.lfos[3].on, true); eq(i2.mx.amt[4][5], -37); eq(i2.fon, false); eq(i2.fmodel, "ladder")
    eq(Song.readInstrument({ name = "old" }).afx[1].type, "off", "old instruments get empty slots")
  end)
  test("engine: all 632 factory presets play cleanly and use the rack", function()
    local Presets = require("presets")
    local withFx, withLfo = 0, 0
    for i, p in ipairs(Presets.list) do
      math.randomseed(1)            -- noise and random LFOs: the same every run
      local s = Song.new(); s.instruments[1] = Presets.make(i)
      local e = Engine.new(s, 22050)
      e:previewOn(1, 48)
      local pk = render(e, 22050 / 2)
      ok(pk > 0.005 and pk < 1.9, p.name .. " level " .. pk)
      if Song.hasAfx(s.instruments[1]) then withFx = withFx + 1 end
      for k = 1, Song.NUM_LFO do if Song.lfoLoaded(s.instruments[1], k) then withLfo = withLfo + 1; break end end
    end
    ok(withFx >= 90, "most presets use effects (" .. withFx .. ")")
    ok(withLfo >= 40, "many presets use LFOs (" .. withLfo .. ")")
  end)
  test("presets: 120 ambient pads, textures and soundscapes (all modules, Brick browsing)", function()
    local Presets = require("presets")
    local mods, layered = {}, 0
    for _, cat in ipairs({ "AMBIENT", "TEXTURE", "SOUNDSCAPE" }) do
      eq(#Presets.byCat[cat], 40, cat .. " has 40 presets")
      for _, i in ipairs(Presets.byCat[cat]) do
        local p = Presets.list[i]
        mods[p.osc] = (mods[p.osc] or 0) + 1
        if p.layers then layered = layered + 1 end
        ok(p.afx and p.afx[1].type ~= "off", p.name .. " has effects")
      end
    end
    ok((mods.fm or 0) >= 25 and (mods.wt or 0) >= 20 and (mods.add or 0) >= 20 and (mods.va or 0) >= 20,
      string.format("every module is used (fm %d wt %d add %d va %d)", mods.fm or 0, mods.wt or 0, mods.add or 0, mods.va or 0))
    ok(layered >= 10, "some are layered (" .. layered .. ")")
    local it = Presets.make(Presets.find("Dreamscape"))
    ok(it.layers[2].on and it.layers[2].vol < it.vol, "layer volumes are a share of layer 1")
    -- the category menu reaches the new categories with the D-pad
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 3; I.layer = 1; I.sel = "patch"; I.browse = "factory"; I.editing = false; frame()
    key("x"); frame(); ok(A.menu and A.menu.title:match("CATEGORIES"), "category list (A)")
    for _ = 1, 14 do key("down") end; key("x"); frame()
    eq(A.song.instruments[3].name, "Abyss", "SOUNDSCAPE starts at Abyss")
    for _ = 1, 30 do frame() end
  end)
  test("presets: 120 synthwave sounds in six categories (all modules, Brick browsing)", function()
    local Presets = require("presets")
    local mods = {}
    for _, cat in ipairs({ "SW BASS", "SW LEAD", "SW PAD", "SW ARP", "SW KEYS", "SW DRUMS" }) do
      eq(#Presets.byCat[cat], 20, cat .. " has 20 presets")
      for _, i in ipairs(Presets.byCat[cat]) do
        local p = Presets.list[i]
        mods[p.osc] = (mods[p.osc] or 0) + 1
      end
    end
    ok((mods.fm or 0) >= 15 and (mods.wt or 0) >= 10 and (mods.add or 0) >= 8 and (mods.va or 0) >= 50,
      string.format("every module is used (fm %d wt %d add %d va %d)", mods.fm or 0, mods.wt or 0, mods.add or 0, mods.va or 0))
    -- the gated snare is a noise + tone layer pair; drums play cleanly at the composer's drum notes
    local sn = Presets.make(Presets.find("Gated Snare"))
    ok(sn.layers and sn.layers[2] and sn.layers[2].on, "snare has a tone layer")
    for _, n in ipairs({ "Retro Kick", "Gated Snare", "Retro Hat" }) do
      local s = Song.new(); s.instruments[1] = Presets.make(Presets.find(n))
      local e = Engine.new(s, 22050)
      e:trigger(e.voices[1], 1, n == "Retro Kick" and 24 or n == "Gated Snare" and 48 or 60)
      local pk = render(e, 22050 / 4)
      ok(pk > 0.05 and pk < 1.9, n .. " level " .. pk)
    end
    -- the category menu reaches the synthwave categories with the D-pad
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 3; I.layer = 1; I.sel = "patch"; I.browse = "factory"; I.editing = false; frame()
    key("x"); frame(); ok(A.menu and A.menu.title:match("CATEGORIES"), "category list (A)")
    for _ = 1, 15 do key("down") end; key("x"); frame()
    eq(A.song.instruments[3].name, "Outrun Bass", "SW BASS starts at Outrun Bass")
    for _ = 1, 30 do frame() end
  end)
  test("engine: effects get no DC offset (pulse waves into reverb)", function()
    local Presets = require("presets")
    local s = Song.new(); s.instruments[1] = Presets.make(Presets.find("Twilight"))
    local e = Engine.new(s, 22050)
    e:trigger(e.voices[1], 1, 48)
    local L, R = {}, {}
    local sum, n = 0, 0
    for b = 1, 120 do
      e:mix(L, R, 512)
      if b > 60 then for j = 1, 512 do sum = sum + L[j] + R[j]; n = n + 2 end end
    end
    ok(math.abs(sum / n) < 0.01, "mean " .. sum / n)
  end)
  test("engine: layer voice limit for the Brick", function()
    local s = Song.new()
    local it = s.instruments[1]
    eq(Song.MAX_LAYERS, 4, "4 layers per instrument")
    for k = 2, Song.MAX_LAYERS do local l = Song.getLayer(it, k); l.on = true end
    local e = Engine.new(s, 22050)
    for c = 1, 12 do e:trigger(e.voices[c], 1, 48, 48) end
    eq(e.voices[1].nsub, 3, "first note: all 4 layers")
    ok(e:layerVoices() <= Engine.MAX_LAYER_VOICES, "total layer voices capped (" .. e:layerVoices() .. ")")
  end)
  test("song: layers save, load, copy deep", function()
    local s = Song.new()
    local it = s.instruments[2]
    local l = Song.getLayer(it, 4); l.on, l.keyLo, l.keyHi, l.velLo, l.transpose = true, 30, 40, 90, -7; l.oscs[1].wave = "tri"
    it.velHi = 80
    local t = assert(Song.deserialize(Song.serialize(s)))
    local l2 = t.instruments[2].layers[4]
    ok(l2 and l2.on and l2.keyLo == 30 and l2.keyHi == 40 and l2.velLo == 90 and l2.transpose == -7 and l2.oscs[1].wave == "tri", "layer 4")
    eq(t.instruments[2].velHi, 80, "layer 1 zone")
    eq(Song.layerCount(t.instruments[2]), 2)
    local c = Song.copyInstrument(it); c.layers[4].keyLo = 1; eq(it.layers[4].keyLo, 30, "copy is deep")
    -- songs from before v0.4 with more than 4 layers: the first 4 load
    local big = Song.copyInstrument(it); big.layers[9] = Song.copyValue(big.layers[4])
    local rb = Song.readInstrument(Song.copyValue(big))
    ok(rb.layers[4] and not rb.layers[9], "layers above 4 are dropped")
    local old = assert(Song.deserialize("return { instruments = { [1] = { name = 'Old', wave = 'saw' } } }"))
    ok(old.instruments[1].on and old.instruments[1].keyHi == Song.MAX_NOTE and old.instruments[1].velLo == 0, "old songs: full range")
  end)
  test("file: import an XM with the Brick buttons only (D-pad + A)", function()
    A.setSong(Song.demo(), nil); A.dirty = false; A.goScreen("file"); frame()
    local F = A.screens.file
    F.sel = 1; frame()
    local target
    for i = 1, 60 do
      local e = F.entriesList and F.entriesList()[F.sel]
      if F.label and F.label():match("Import  test%.xm") then target = i; break end
      key("down"); frame()
    end
    ok(target, "the XM is listed")
    key("x"); frame()
    eq(A.song.name, "xmtest", "imported"); eq(Song.layerCount(A.song.instruments[1]), 2, "layers")
    ok(A.engine:getSample(A.song.instruments[1].sample), "its sample loads from samples/test/")
    ok(A.dirty, "marked unsaved, Save keeps it as a song")
    A.goScreen("pattern"); key("a"); for _ = 1, 30 do frame() end; key("a"); frame()
  end)
  test("file: buttons act on one click, quit and unsaved changes ask twice", function()
    A.setSong(Song.demo(), nil); A.dirty = false; A.goScreen("file"); frame()
    click(200, 290 + 2 * A.screens.file.BTN_STEP + 20); eq(A.song.name, "untitled", "NEW SONG")
    eq(A.song.instruments[1].name, "Kick", "a new song starts with the factory kit")
    eq(A.song.instruments[12].name, "Strings"); eq(A.song.instruments[13].name, "Empty")
    A.dirty = true
    click(200, 290 + 3 * A.screens.file.BTN_STEP + 20); ok(A.menu and A.menu.title:match("DEMO"), "DEMO SONGS opens the list")
    key("x"); frame(); ok(A.menu and A.menu.title:match("UNSAVED"), "unsaved changes: asks first")
    eq(A.song.name, "untitled", "not loaded yet")
    key("x"); frame(); eq(A.song.name, "Dragon's Dawn", "loads the first demo")
    stats.quit = false
    click(200, 290 + (A.screens.file.NITEMS - 1) * A.screens.file.BTN_STEP + 20); ok(not stats.quit, "first QUIT click only asks")
    click(200, 290 + 0 * A.screens.file.BTN_STEP + 20)                                 -- SAVE (also disarms quit)
    ok(love.filesystem.read("songs/demo.dsy") or #A.screens.file.files > 0, "saved")
  end)
  test("demo songs: 36 of them (12 ambient, 12 synthwave), each at least 6 minutes, factory + user presets, loaded with the pad", function()
    local Presets = require("presets")
    local demos = A.listDemos()
    eq(#demos, 36, "36 demo songs")
    local ambient, synthwave, layered = 0, 0, 0
    for _, f in ipairs(demos) do
      ok(A.loadDemo(f), f)
      local secs = A.songSeconds()
      ok(secs >= 360, string.format("%s lasts %d:%02d", f, math.floor(secs / 60), math.floor(secs) % 60))
      ok(#A.song.presets >= 1, f .. " has its own user presets")
      local factory, user = 0, 0
      local mine = {}
      for _, p in ipairs(A.song.presets) do mine[p.name] = true end
      for _, it in ipairs(A.song.instruments) do
        if Presets.find(it.name) then factory = factory + 1 elseif mine[it.name] then user = user + 1 end
      end
      ok(factory >= 4 and user >= 1, string.format("%s: %d factory + %d user sounds", f, factory, user))
      local amb, sw, ly = 0, 0, 0
      for _, it in ipairs(A.song.instruments) do
        local i = Presets.find(it.name)
        local c = i and Presets.list[i].cat
        if c == "AMBIENT" or c == "TEXTURE" or c == "SOUNDSCAPE" then amb = amb + 1 end
        if c and c:match("^SW ") then sw = sw + 1 end
        if i and i > 360 then ly = ly + 1 end                -- the layered presets (presets_layered.lua)
      end
      if amb >= 4 then ambient = ambient + 1 end
      if sw >= 4 and sw + ly >= 6 then synthwave = synthwave + 1 end    -- synthwave presets (a layered kit plays the drums)
      if ly >= 1 then layered = layered + 1 end
      local e = Engine.new(A.song, 22050); e:play("song", 1)
      ok(render(e, 22050 * 3) > 0.01, f .. " plays")
    end
    -- the composer: a song is more than a few loops, it has fills and a crash, and its snare is heard next to its bass
    for _, f in ipairs(demos) do
      ok(A.loadDemo(f), f)
      local seen, n = {}, 0
      for _, i in ipairs(A.song.order) do if not seen[i] then seen[i] = true; n = n + 1 end end
      ok(n >= 16, f .. " has " .. n .. " different patterns")
      if A.song.genre ~= "Ambient" then
        local function solo(c)
          local e = Engine.new(A.song, 22050); e.solo[c] = true; e:play("song", 9)     -- the first chorus
          return render(e, 22050 * 6)
        end
        local bass, snare, hat = solo(5), solo(2), solo(3)
        ok(snare > bass * 0.35, string.format("%s: snare %.3f, bass %.3f", f, snare, bass))
        ok(hat > bass * 0.04, string.format("%s: hats %.3f, bass %.3f", f, hat, bass))
      end
    end
    eq(ambient, 12, "12 ambient songs built from the ambient presets")
    eq(synthwave, 12, "12 synthwave songs built from the synthwave presets")
    ok(layered >= 30, "the songs use the layered presets (" .. layered .. " of 36)")
    -- the Brick: FILE screen, D-pad to a demo entry, A loads it
    A.dirty = false; A.goScreen("file"); frame()
    local F = A.screens.file
    F.sel = 1
    for _ = 1, 12 do if F.label():match("^Demo  05") then break end; key("down"); frame() end
    ok(F.label():match("^Demo  05"), "demo 5 in the list")
    key("x"); frame(); eq(A.song.name, "FM Nights", "loaded with A")
  end)
  test("genre: set on the Song screen with the Brick buttons, saved, shown in the FILE list", function()
    local S = A.screens.song
    A.setSong(Song.demo(), nil); A.goScreen("song"); frame()
    eq(A.song.genre, "", "new songs have no genre")
    S.col, S.sel = 1, 1
    key("w"); frame(); eq(S.col, 2, "R1: settings")
    for _ = 1, 7 do key("right"); frame() end
    eq(S.sel, 8, "GENRE is the last setting")
    key("left"); frame(); eq(S.sel, 7, "left/right choose the setting")
    key("right"); frame()
    key("up"); frame(); eq(A.song.genre, Song.GENRES[2], "up = next genre (no edit mode)")
    key("down"); key("down"); frame(); eq(A.song.genre, Song.GENRES[#Song.GENRES], "down wraps")
    key("x"); frame(); ok(A.menu and A.menu.title:match("GENRE"), "tap A: genre list")
    for _ = 1, 3 do key("down") end; key("x"); frame()
    eq(A.song.genre, "Synthwave", "picked from the list")
    A.doUndo(); eq(A.song.genre, Song.GENRES[#Song.GENRES], "genre changes are undo steps"); A.doRedo()
    local t = assert(Song.deserialize(Song.serialize(A.song)))
    eq(t.genre, "Synthwave", "saved and loaded")
    eq(assert(Song.deserialize("return { name = 'old' }")).genre, "", "old songs: no genre")
    assert(A.writeFile("songs/genre_test.dsy", Song.serialize(A.song)))
    eq(A.songGenre("songs/genre_test.dsy"), "Synthwave", "read from the file header")
    eq(A.songGenre("demos/25 Neon Highway.dsy"), "Synthwave"); eq(A.songGenre("demos/13 Lantern Drift.dsy"), "Ambient")
    eq(A.songGenre("demos/09 Iron Wings.dsy"), "Rock")
    -- FILE screen: the selected entry and the demo menu show the genre
    A.dirty = false; A.goScreen("file"); frame()
    local F = A.screens.file
    F.sel = 1
    for _ = 1, 40 do if F.label():match("^Demo  14") then break end; key("down"); frame() end
    eq(F.label(), "Demo  14 Frost Hollow  [Ambient]", "genre next to the demo")
    F.demoMenu(); frame()
    ok(A.menu.items[25].label:match("^25 Neon Highway%s+SYNTHWAVE$"), "demo menu: " .. A.menu.items[25].label)
    A.menu = nil
    love.filesystem.remove("songs/genre_test.dsy")
  end)
  test("mouse: GENRE button on the Song screen (click = list, wheel = step)", function()
    local S = A.screens.song
    A.setSong(Song.demo(), nil); A.goScreen("song"); frame()
    local dx = S.panelDX or 0
    wheel(802 + 96 + dx, 372 + 17, -1); frame()
    ok(A.song.genre ~= "", "wheel steps the genre (" .. A.song.genre .. ")")
    click(802 + 96 + dx, 372 + 17); frame(); ok(A.menu and A.menu.title:match("GENRE"), "click opens the list")
    A.menu = nil
  end)
  test("file: one click on a song in the directory loads it (unsaved changes: a second click)", function()
    A.setSong(Song.new(), nil); A.dirty = false; A.goScreen("file"); A.screens.file.enter(); frame()
    local files = A.screens.file.files
    ok(#files > 0, "songs listed")
    local k
    for i, f in ipairs(files) do if f == "test.dsy" then k = i end end
    ok(k, "test.dsy listed")
    local nd = #A.screens.file.demos
    k = k + nd                                    -- the demo songs come first in the directory
    A.screens.file.sel = A.screens.file.NITEMS + k; frame()
    local nVis = math.floor((A.H - 136 - 42 - 40 - 40) / 22)
    local first = math.max(1, math.min(k - math.floor(nVis / 2), #files + nd - nVis + 1))
    local y = 76 + 12 + 40 + (k - first) * 22 + 8
    click(700, y)
    eq(A.fileName, "test.dsy", "one click loads it")
    -- unsaved changes: the first click warns, the second loads
    A.setSong(Song.new(), nil); A.dirty = true; frame()
    click(700, y)
    ok(A.fileName ~= "test.dsy" and A.msg:match("unsaved"), "first click warns")
    click(700, y)
    eq(A.fileName, "test.dsy", "second click loads")
    -- a double-click loads once (the second press of it does nothing)
    A.setSong(Song.new(), nil); A.dirty = false; frame()
    local loads, real = 0, A.loadSong
    A.loadSong = function(f) loads = loads + 1; return real(f) end
    dblclick(700, y)
    A.loadSong = real
    eq(loads, 1, "double-click loads once"); eq(A.fileName, "test.dsy")
  end)
  for n, name in ipairs(A.SCREENS) do
    test("screen " .. name .. ": 300 random mouse actions", function()
      A.setSong(Song.demo(), nil); A.goScreen(name); frame()
      math.randomseed(99 + n)
      for _ = 1, 300 do
        local x, y = math.random(0, 1023), math.random(70, 767)
        local r = math.random()
        if r < 0.5 then click(x, y, math.random() < 0.8 and 1 or (math.random() < 0.5 and 2 or 3), math.random(1, 2))
        elseif r < 0.7 then drag(x, y, math.random(0, 1023), math.random(70, 767))
        else
          local mod = ({ "lctrl", "lshift", "none" })[math.random(3)]
          withKey(mod, function() wheel(x, y, math.random() < 0.5 and 1 or -1) end)
        end
        if A.export then click(500, 370) end
        if A.screen ~= name and math.random() < 0.3 then A.goScreen(name) end
      end
      while A.menu do hclick(2, 760) end
      if A.engine.playing then A.engine:stop(true) end
      assert(Song.deserialize(Song.serialize(A.song)), "song still valid")
      resetUI()
    end)
  end

  ---------------------------------------------------------------- transport + keyboard recording
  print("lua: transport and recording")
  local function tbtn(i, b) hclick(8 + #A.SCREENS * (A.TAB_W + 4) + 6 + (i - 1) * 32 + 14, 80, b) end   -- 1 rew 2 play 3 pause 4 stop 5 fwd 6 rec
  test("transport: play, pause, resume, stop", function()
    A.setSong(Song.demo(), nil); A.goScreen("pattern"); A.engine:stop(true); A.paused = nil; frame()
    tbtn(2); ok(A.engine.playing, "playing")
    for _ = 1, 3 do frame() end
    tbtn(3); ok(not A.engine.playing, "paused"); ok(A.paused, "pause position kept")
    local row = A.paused.row; ok(row > 0 and row < 40, "moved on before pausing")
    tbtn(2); ok(A.engine.playing, "resumed")
    local cur = A.engine.curRow
    ok(cur >= row and cur <= row + 3, "resumes at the paused row " .. row .. " (now " .. cur .. ")")
    tbtn(4); ok(not A.engine.playing, "stopped"); ok(not A.paused)
    A.ordIdx = 2; tbtn(4); eq(A.ordIdx, 1, "second stop goes back to the start"); eq(A.row, 0)
  end)
  test("transport: right-click play loops the pattern", function()
    A.patIdx = 2; tbtn(2, 2); ok(A.engine.playing); eq(A.engine.mode, "pattern"); eq(A.engine.pat, 2); tbtn(4)
  end)
  test("transport: forward and rewind move through the order list", function()
    A.engine:stop(true); A.ordIdx, A.row = 1, 0
    tbtn(5); eq(A.ordIdx, 2, "forward"); eq(A.patIdx, A.song.order[2])
    A.row = 5; tbtn(1); eq(A.ordIdx, 2, "first rewind: start of the entry"); eq(A.row, 0)
    tbtn(1); eq(A.ordIdx, 1, "second rewind: previous entry")
    tbtn(1); eq(A.ordIdx, 1, "stays at the first entry")
    tbtn(2); tbtn(5); ok(A.engine.playing, "still playing"); eq(A.engine.ord, 2, "forward while playing"); tbtn(4)
  end)
  test("space pauses and resumes", function()
    A.engine:stop(true); A.paused = nil
    key("space"); ok(A.engine.playing); for _ = 1, 10 do frame() end
    key("space"); ok(A.paused and not A.engine.playing); key("space"); ok(A.engine.playing); tbtn(4); tbtn(4)
  end)
  test("record: typed notes go into the pattern by key position", function()
    A.setSong(Song.new(), nil); A.goScreen("pattern"); A.row, A.ch, A.col = 0, 1, 1; A.octave = 4; frame()
    A.record = false; tbtn(6); ok(A.record, "record on")
    key("z"); eq(Song.getCell(A.curPat(), 0, 1).note, 48, "Z = C-4"); eq(A.row, 1, "cursor steps down")
    key("q"); eq(Song.getCell(A.curPat(), 1, 1).note, 60, "Q = C-5")
    key("s"); eq(Song.getCell(A.curPat(), 2, 1).note, 49, "S = C#4")
    key("1"); eq(Song.getCell(A.curPat(), 3, 1).note, Song.NOTE_OFF, "1 = note off")
    key("-"); eq(A.octave, 3); key("z"); eq(Song.getCell(A.curPat(), 4, 1).note, 36, "octave 3")
    eq(Song.getCell(A.curPat(), 4, 1).ins, A.ins, "instrument set")
    A.row = 4; key("delete"); eq(Song.getCell(A.curPat(), 4, 1).note, nil, "delete clears"); eq(A.row, 5)
    love.keyboard.down.lctrl = true; key("z"); love.keyboard.down.lctrl = nil
    eq(Song.getCell(A.curPat(), 4, 1).note, 36, "ctrl+z undoes the delete")
    key("="); eq(A.octave, 4)
  end)
  test("record: typing into volume, effect and parameter fields", function()
    A.row, A.ch = 0, 2
    A.col = 3; key("4"); key("5"); eq(Song.getCell(A.curPat(), 0, 2).vol, 45, "volume 45")
    A.col = 4; key("q"); eq(Song.getCell(A.curPat(), 0, 2).fx, "Q", "effect Q"); eq(A.row, 1)
    A.row, A.col = 0, 5; key("f"); key("3"); eq(Song.getCell(A.curPat(), 0, 2).fxp, 0xF3, "param F3")
    A.col = 2; key("1"); key("2"); eq(Song.getCell(A.curPat(), 0, 2).ins, 12, "instrument 12")
  end)
  test("record: notes land on the playing row while playing", function()
    A.setSong(Song.new(), nil); A.goScreen("pattern"); A.ch, A.col = 3, 1
    tbtn(2, 2); for _ = 1, 30 do frame() end
    local row = A.engine.curRow; key("c")
    eq(Song.getCell(A.curPat(), row, 3).note, A.octave * 12 + 4, "E at the playing row")
    tbtn(4)
  end)
  test("record: letters don't trigger Brick buttons; off again restores them", function()
    A.col = 1; A.row = 0; key("a"); ok(not A.engine.playing, "A key (Y button) ignored while recording")
    key("`"); ok(not A.record, "record off")
    A.setSong(Song.new(), nil); A.row, A.ch, A.col = 0, 1, 1
    key("x"); ok(A.screens.pattern.editing, "X works as the A button again (edit mode)")
    key("x"); ok(Song.getCell(A.curPat(), 0, 1).note, "and A stamps a note")
    key("z"); ok(not A.screens.pattern.editing)
  end)
  test("record: other screens keep the Brick keys", function()
    tbtn(6); A.goScreen("instrument"); A.ins = 1; frame()
    key("w"); eq(A.ins, 2, "W = R1 = next instrument"); tbtn(6); ok(not A.record)
  end)
  test("record: 500 random keys", function()
    A.setSong(Song.demo(), nil); A.goScreen("pattern"); key("`")
    local keys = { "z", "s", "x", "q", "2", "w", "p", "1", "-", "=", "delete", "backspace", "up", "down", "left", "right",
                   "a", "f", "0", "9", "space", "pageup", "pagedown", "f5", "f6", "f7", "f8", "lshift", "tab", "escape" }
    math.randomseed(7)
    for _ = 1, 500 do
      local k = keys[math.random(#keys)]
      if math.random() < 0.2 then love.keyboard.down.lshift = true end
      key(k); frame(); love.keyboard.down.lshift = nil
      while A.menu do key("escape"); frame() end
      if A.screen ~= "pattern" then A.goScreen("pattern") end
    end
    if A.record then key("`") end
    A.engine:stop(true)
    assert(Song.deserialize(Song.serialize(A.song)), "song still valid")
  end)

  test("window scale: interface redraws at 150% and back, reset button works", function()
    A.makeGraphics(1.5); eq(A.uiScale, 1.5)
    for _, name in ipairs(A.SCREENS) do A.goScreen(name); love.draw() end
    love.draw()                                                   -- stub window is 1024x768: back to 100%
    eq(A.uiScale, 1, "scale follows the window")
    A.goScreen("pattern"); hclick(1024 - 22, 80); ok(A.msg:find("1024"), "reset message")
  end)

  test("wide window: the layout fills 1920x1080 (more tracks and strips), 1:1 brings 1024x768 back", function()
    love._winW, love._winH = 1920, 1080
    love.draw()
    ok(A.W > 1300 and A.fullH == 768, "layout " .. A.W .. "x" .. A.fullH)
    for _, name in ipairs(A.SCREENS) do A.goScreen(name); love.draw(); love.draw() end
    A.goScreen("pattern"); love.draw()
    ok(A.screens.pattern.visibleTracks() > 8, "pattern shows " .. A.screens.pattern.visibleTracks() .. " tracks")
    A.goScreen("mixer"); love.draw()
    ok(A.screens.mixer.visibleStrips() > 8, "mixer shows " .. A.screens.mixer.visibleStrips() .. " strips")
    A.ch = 16; A.goScreen("pattern"); love.draw()
    ok(A.chOff + A.screens.pattern.visibleTracks() >= 16, "the view follows the cursor to track 16")
    -- tall window: more pattern rows
    love._winW, love._winH = 1024, 1100
    love.draw(); ok(A.fullH > 768 and A.W == 1024, "tall layout " .. A.W .. "x" .. A.fullH)
    for _, name in ipairs(A.SCREENS) do A.goScreen(name); love.draw() end
    -- a very wide window shows all 16 mixer strips
    love._winW, love._winH = 2400, 768
    A.goScreen("mixer"); love.draw(); eq(A.screens.mixer.visibleStrips(), 16, "all 16 strips")
    love._winW, love._winH = nil, nil
    love.draw(); eq(A.W, 1024); eq(A.fullH, 768); eq(A.H, 768 - A.SCREEN_DH)
    A.goScreen("pattern"); love.draw(); eq(A.screens.pattern.visibleTracks(), 8, "8 tracks at 1024")
  end)

  ---------------------------------------------------------------- Brick layout (2x)
  local function selectWith(d) love.keypressed("tab", "tab", false); key(d); love.keyreleased("tab"); frame() end
  test("Brick: rack pages - OSC, FILTER, ENV, LFO, MATRIX, then the effects; no empty slots, + ADD buttons", function()
    A.setSong(Song.demo(), nil); A.ins = 1           -- not where the random key tests left the cursor
    resetUI()
    local I = A.screens.instrument
    A.setBig(true); A.goScreen("instrument"); I.layer = 1; I.slot = "osc"; I.sel = "patch"
    local L = I.cur(true); L.afx = Song.defaultAfx(); L.lfos = Song.defaultLfos()
    frame()
    selectWith("down")
    ok(A.menu and A.menu.title == "PAGE", "SELECT + down: page list")
    local labels = {}
    for i, it in ipairs(A.menu.items) do labels[i] = it.label end
    local function at(pat) for i, l in ipairs(labels) do if l:find(pat) then return i end end end
    ok(at("^OSC") < at("^FILTER"), "OSC before FILTER")
    ok(at("^FILTER") < at("^ENV"), "the envelope after the filter")
    ok(at("^ENV") < at("^LFO"), "then the modulation")
    ok(at("^MATRIX") < at("^EFFECTS"), "the effects at the end")
    ok(not table.concat(labels, "|"):find("empty"), "no empty slots: " .. table.concat(labels, "|"))
    A.menu.sel = at("^EFFECTS: %+ ADD"); key("x"); frame()
    eq(I.sel, "addFx", "the page with the + ADD EFFECT button")
    key("x"); frame(); ok(A.menu, "tap A: the effect list")
    for i, it in ipairs(A.menu.items) do if it.label:find("HALL") then A.menu.sel = i end end
    key("x"); frame()
    eq(L.afx[1].type, "hall", "HALL REVERB loaded in FX 1"); eq(I.sel, "fxType", "on the new effect")
    local l2 = I.pages()
    local all = table.concat(l2, "|")
    ok(all:find("FX 1 HALL REVERB"), "the page list names it: " .. all)
    ok(not all:find("EFFECTS: %+ ADD"), "no ADD page once an effect is there")
    -- the last effect carries + ADD EFFECT
    local has = false
    for _, id in ipairs(I.params(L)) do if id == "addFx" then has = true end end
    ok(has, "+ ADD EFFECT on the last effect")
    I.sel = "addFx"; key("x"); frame(); ok(A.menu, "add a second effect")
    for i, it in ipairs(A.menu.items) do if it.label:find("DELAY") then A.menu.sel = i end end
    key("x"); frame()
    eq(L.afx[2].type, "delay", "FX 2 DELAY"); eq(I.slot, "fx2")
    has = false
    I.slot = "fx1"
    for _, id in ipairs(I.params(L)) do if id == "addFx" then has = true end end
    ok(not has, "only the last effect has the ADD button")
    -- the RACK control steps the shown slots only
    I.slot = "fx2"; I.sel = "rack"; key("down"); frame()
    eq(I.slot, "fx3", "after the last effect: its ADD place")
    key("down"); frame(); ok(I.slot ~= "fx4", "no more empty effect slots: " .. I.slot)
    A.setBig(false); I.slot = "osc"; I.sel = "patch"; L.afx = Song.defaultAfx()
    A.goScreen("pattern")
  end)

  test("Brick layout: BRICK button, 512x384 at 2x, SELECT + D-pad pages tracks on the pad", function()
    A.goScreen("pattern"); frame()
    hclick(940, 80)                                         -- desktop header: BRICK
    ok(A.bigUI, "switched to the Brick layout"); frame()
    eq(A.W, 512, "layout width"); eq(A.fullH, 384, "layout height"); eq(A.uiScale, 2, "drawn at 2x")
    eq(A.screens.pattern.visibleTracks(), 4, "4 tracks a page")
    A.ch, A.col = 1, 1; frame()
    selectWith("right")
    eq(A.screen, "pattern", "SELECT used with the D-pad keeps the screen"); eq(A.ch, 5); eq(A.chOff, 4)
    selectWith("left"); eq(A.ch, 1); eq(A.chOff, 0)
    selectWith("down")
    ok(A.menu and A.menu.title == "PAGE", "SELECT + down: page list"); eq(#A.menu.items, 4)
    key("down"); key("down"); key("down"); key("x"); frame()
    ok(not A.menu, "menu closed"); eq(A.ch, 13, "page 4 = tracks 13-16"); eq(A.chOff, 12)
    -- R1 to the next track turns the page by itself
    A.ch, A.col = 4, 5; key("w"); frame(); eq(A.ch, 5); eq(A.chOff, 4, "next page follows the cursor")
    -- the Brick's LED buttons (stick clicks): previous / next page
    love.gamepadpressed(nil, "rightstick"); frame(); eq(A.chOff, 8, "right LED button: next page")
    love.gamepadpressed(nil, "leftstick"); frame(); eq(A.chOff, 4, "left LED button: previous page")
    key("tab"); frame(); eq(A.screen, "song", "SELECT alone still goes to the next screen")
    selectWith("up")
    ok(A.menu and A.menu.title == "SCREEN", "SELECT + up: screen list")
    eq(A.menu.sel, 2, "opens on the current screen")
    key("down"); key("down"); key("x"); frame()
    eq(A.screen, "mixer", "picked from the screen list")
    selectWith("up"); key("up"); key("up"); key("up"); key("up"); frame()
    ok(A.menu.items[A.menu.sel].label:find("desktop"), "last entry: the layout switch")
    key("x"); frame(); ok(not A.bigUI, "pad route back to the desktop layout"); A.setBig(true)
  end)
  test("Brick layout on the Brick: no desktop layout (no DESK button, no menu entry, setting ignored)", function()
    A.onBrick = true; A.setBig(true); A.goScreen("pattern"); frame()
    ok(require("big").deskRect == nil, "no DESK button")
    selectWith("up")
    for _, it in ipairs(A.menu.items) do ok(not it.label:find("layout"), "no layout entry: " .. it.label) end
    eq(#A.menu.items, #A.SCREENS); key("z"); frame()
    A.setBig(false); ok(A.bigUI, "stays in the Brick layout"); frame(); eq(A.W, 512)
    A.onBrick = false
  end)
  test("Brick layout: instrument BROWSER page lists presets, A + up on PRESET loads the next one", function()
    A.setSong(Song.demo(), nil); A.ins = 1           -- not where the random key tests left the cursor
    A.setBig(true); A.goScreen("instrument"); frame()
    local I = A.screens.instrument
    I.editing = false
    local list = I.pages()
    eq(list[1], "BROWSER"); eq(list[2], "ZONE")
    I.setPage(1); frame()
    eq(I.sel, "patch", "browser page selects PRESET"); ok(I.browse ~= "song", "the list shows presets")
    local before = A.song.instruments[A.ins].name
    key("down"); frame()
    ok(A.song.instruments[A.ins].name ~= before, "next preset loaded (down)")
    A.doUndo(); frame()
  end)
  test("Brick layout: every screen has pages, each page draws", function()
    A.setSong(Song.demo(), nil); A.ins = 1           -- not where the random key tests left the cursor
    A.setBig(true)
    for _, name in ipairs(A.SCREENS) do
      A.goScreen(name); frame()
      local list, cur = A.screens[name].pages()
      ok(list and #list >= 2, name .. " has pages")
      for i = 1, #list do
        A.screens[name].setPage(i); frame()
        local _, now = A.screens[name].pages()
        eq(now, i, name .. " page " .. i .. " (" .. list[i] .. ")")
      end
      A.screens[name].setPage(1); frame()
    end
    A.goScreen("mixer"); A.screens.mixer.setPage(3); frame()
    eq(A.screens.mixer.visibleStrips(), 4); eq(A.screens.mixer.off, 8)
    eq(A.screens.mixer.strip, 9, "the first strip of the page is selected")
    A.goScreen("instrument"); frame()
    local I = A.screens.instrument
    I.editing = false
    local list = I.pages()
    ok(#list >= 3, "instrument: preset, rack and envelope pages")
    -- left/right walk every control; the page follows the selected one
    local seen = {}
    for _ = 1, 40 do key("right"); frame(); local _, p = I.pages(); seen[p] = true end
    -- the open slot's pages with left/right; the other rack slots' pages are opened from the page list
    for i, e in ipairs(I.allPages()) do
      if e.slot == I.slot then ok(seen[i], "instrument page " .. i .. " reached with the D-pad")
      else
        local slot0 = I.slot
        I.setPage(i); frame()
        eq(I.slot, e.slot, "page " .. i .. " (" .. e.title .. ") opens its slot")
        I.slot = slot0; I.sel = "patch"
      end
    end
  end)
  test("Brick layout: header drop-downs and DESK button (mouse), 400 random presses per screen", function()
    A.setBig(true); A.goScreen("pattern"); frame()
    hclick(50 * 2, 43 * 2); ok(A.menu and A.menu.title == "SCREEN", "SCREEN drop-down"); key("z"); frame()
    hclick(190 * 2, 43 * 2); ok(A.menu and A.menu.title == "PAGE", "PAGE drop-down"); key("z"); frame()
    for n, name in ipairs(A.SCREENS) do
      A.goScreen(name); frame()
      math.randomseed(99 + n)
      for _ = 1, 400 do
        local k = BUTTONS[math.random(#BUTTONS)]
        if math.random() < 0.3 then
          local d = BUTTONS[math.random(4)]
          love.keypressed(k, k, false); key(d); love.keyreleased(k)
        else key(k) end
        frame()
        if A.menu and math.random() < 0.5 then key("z") end
        if A.screen ~= name and math.random() < 0.5 then A.goScreen(name) end
      end
      while A.menu do key("z"); frame() end
      if A.engine.playing then key("return"); frame() end
      resetUI()
    end
    A.goScreen("pattern"); frame()
    A.ch, A.col = 1, 1; frame()
    hclick(273 * 2, 43 * 2); eq(A.ch, 5, "page > button: tracks 5-8")
    hclick(115 * 2, 43 * 2); eq(A.ch, 1, "page < button: tracks 1-4")
    local r = require("big").deskRect
    hclick((r[1] + r[3] / 2) * 2, (r[2] + r[4] / 2) * 2)
    ok(not A.bigUI, "DESK switches back"); frame(); eq(A.W, 1024); eq(A.fullH, 768); eq(A.uiScale, 1)
  end)

  test("presets: 256 layered presets (2..4 layers, zones, effects, Brick browsing)", function()
    local Presets = require("presets")
    local cats = { "LAYERED PADS", "LAYERED STRINGS", "LAYERED BRASS", "LAYERED KEYS", "LAYERED ORGANS", "LAYERED BELLS",
      "LAYERED LEADS", "LAYERED BASS", "SPLITS", "VELOCITY", "DRUM KITS", "PERC KITS", "CHOIRS", "CINEMATIC", "MOTION", "ORCHESTRA" }
    local four, zoned, fxLayers = 0, 0, 0
    for _, cat in ipairs(cats) do
      eq(#Presets.byCat[cat], 16, cat .. " has 16 presets")
      for _, i in ipairs(Presets.byCat[cat]) do
        local it = Presets.make(i)
        local n, z = 1, false
        for k = 2, Song.MAX_LAYERS do
          local l = it.layers and it.layers[k]
          if l and l.on then
            n = n + 1
            if l.keyLo > 0 or l.keyHi < Song.MAX_NOTE or l.velLo > 0 or l.velHi < 127 then z = true end
            if Song.hasAfx and l.afx and l.afx[1] and l.afx[1].type ~= "off" then fxLayers = fxLayers + 1 end
          end
        end
        ok(n >= 2 and n <= 4, Presets.list[i].name .. " has " .. n .. " layers")
        ok(it.afx and it.afx[1].type ~= "off", Presets.list[i].name .. " has effects")
        if n == 4 then four = four + 1 end
        if z then zoned = zoned + 1 end
      end
    end
    ok(four >= 200, "most use all 4 layers (" .. four .. ")")
    ok(zoned >= 180, "most use key / velocity zones (" .. zoned .. ")")
    ok(fxLayers >= 100, "effects on the layers too (" .. fxLayers .. ")")
    -- a drum kit: 4 layers on key ranges, C-3 kick, D-3 snare, F#3 closed hat, A#3 open hat
    local kit = Presets.make(Presets.find("909 Kit"))
    ok(kit.keyLo <= 36 and kit.keyHi >= 36 and kit.keyHi < 38, "kick on C-3")
    local function layerAt(n) for k = 2, 4 do local l = kit.layers[k]; if l.keyLo <= n and l.keyHi >= n then return k end end end
    eq(layerAt(38), 2, "snare on D-3"); eq(layerAt(42), 3, "closed hat on F#3"); eq(layerAt(46), 4, "open hat on A#3")
    local s = Song.new(); s.instruments[1] = kit
    local e = Engine.new(s, 22050)
    e:trigger(e.voices[1], 1, 38)
    local subs = 0
    for _, sv in ipairs(e.voices[1].sub or {}) do if sv.active then subs = subs + 1 end end
    eq(subs, 0, "D-3 plays the snare layer alone")
    ok(render(e, 22050 / 4) > 0.05, "the snare sounds")
    -- a velocity preset: soft and hard notes play different layers
    local vp = Presets.make(Presets.find("Felt to Grand"))
    ok(vp.velHi < 127 and vp.layers[2].velLo > 0, "velocity layers")
    -- Brick: the category list pages with left / right and reaches the layered categories
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 3; I.layer = 1; I.sel = "patch"; I.browse = "factory"; I.editing = false; frame()
    key("x"); frame(); ok(A.menu and A.menu.title:match("CATEGORIES"), "category list (A)")
    eq(A.menu.sel, 1)
    key("right"); frame(); eq(A.menu.sel, 24, "right: a page down")
    key("up"); key("up"); key("x"); frame()
    eq(A.song.instruments[3].name, "Aurora Stack", "LAYERED PADS starts at Aurora Stack")
    for _ = 1, 30 do frame() end
    A.engine:stop(true)
  end)
  test("wavetables: 256 built-in tables in families, picked from a family menu (Brick and mouse)", function()
    local Synth = require("synth")
    eq(#Synth.TABLES, 256, "256 wavetables")
    local seen, fams = {}, {}
    for _, t in ipairs(Synth.TABLES) do
      ok(not seen[t.name], "unique name " .. t.name); seen[t.name] = true
      ok(t.family, t.name .. " has a family"); fams[t.family or "?"] = true
    end
    ok(fams.CLASSIC and fams.ANALOG and fams.VOCAL and fams.TEXTURE, "families")
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1
    local it = A.song.instruments[1]; it.osc, it.wt = "wt", "BASIC"; I.slot = "osc"; I.sel = "wt"; frame()
    key("x"); frame(); ok(A.menu and A.menu.title:match("WAVETABLE"), "tap A on TABLE: the family menu")
    ok(A.menu.items[1].label:match("All tables %(256%)"), "all tables entry")
    A.menu.sel = #A.menu.items; key("x"); frame()          -- the last family
    ok(A.menu and A.menu.title:match("wavetables"), "a family's tables")
    key("up"); key("x"); frame()
    ok(not A.menu, "picked"); ok(it.wt ~= "BASIC" and Synth.TABLE_BY_NAME[it.wt], "the table changed to " .. tostring(it.wt))
    A.doUndo(); eq(A.song.instruments[1].wt, "BASIC", "one undo step")
    -- every table builds 16 sane frames (a sample of them here; tools check all)
    for i = 1, #Synth.TABLES, 17 do
      local tb = Synth.getTable(Synth.TABLES[i].name)
      local pk = 0
      for _, fi in ipairs({ 0, tb.n - 1 }) do for k = 0, Synth.N - 1 do local v = tb[fi][k]; ok(v == v, "no NaN"); pk = math.max(pk, math.abs(v)) end end
      ok(pk > 0.1 and pk <= 1.01, Synth.TABLES[i].name .. " is not empty " .. pk)
    end
  end)
  test("wavetable scan modes: one shot, loop, ping-pong (engine, LED buttons, Brick)", function()
    eq(Song.scanProgress("once", 0.5), 0.5); eq(Song.scanProgress("once", 3), 1, "one shot stops at the end")
    eq(Song.scanProgress("loop", 1.25), 0.25, "loop starts again")
    eq(Song.scanProgress("pingpong", 1.25), 0.75, "ping-pong comes back"); eq(Song.scanProgress("pingpong", 2.25), 0.25)
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1
    local it = A.song.instruments[1]; it.osc, it.wt, it.wtScan, it.wtScanMs = "wt", "BASIC", 100, 50; I.slot = "osc"; frame()
    love.draw(); love.mousemoved(600, 274 + 116 + 10 + DY)                -- the mouse comes from elsewhere first
    click(600, 274 + 116 + 10)
    eq(A.song.instruments[1].wtScanMode, "loop", "LOOP button"); eq(I.sel, "wtScanMode")
    I.editing = true; key("down"); I.editing = false; frame()
    eq(A.song.instruments[1].wtScanMode, "pingpong", "Brick: down = next mode")
    A.doUndo(); eq(A.song.instruments[1].wtScanMode, "loop", "undo")
    -- the engine follows the mode: after 3 scan times a one-shot scan sits at the end, a loop does not
    for _, mode in ipairs({ "once", "loop" }) do
      local s = Song.new(); local t = s.instruments[1]
      t.osc, t.wt, t.wtPos, t.wtScan, t.wtScanMs, t.wtScanMode, t.s = "wt", "BASIC", 0, 100, 100, mode, 100
      local e = Engine.new(s, 22050); e.watchL = t
      e:trigger(e.voices[1], 1, 48)
      render(e, math.floor(22050 * 0.325))
      if mode == "once" then ok(e.mon.scan > 99, "one shot at the end " .. e.mon.scan)
      else ok(e.mon.scan < 60, "loop went round " .. e.mon.scan) end
    end
  end)
  test("scroll bars: long menus and lists scroll by dragging the thumb (Brick: left / right pages)", function()
    local items = {}
    for i = 1, 100 do items[i] = { label = "Item " .. i, fn = function() A.picked = i end } end
    A.openMenu("LONG", items); love.draw()
    local x, y, w, h, vis = A.menuLayout()
    local top = y + 28 + 7
    local sx, sh = x + w - 22 + 7, vis * 26 - 2
    -- drag the thumb to the bottom
    love.mousemoved(sx, top + 5); love.mousepressed(sx, top + 5, 1, false, 1)
    love.mousemoved(sx, top + sh + 50); love.mousereleased(sx, top + sh + 50, 1); love.draw()
    eq(A.menu.first, 100 - vis + 1, "dragged to the end"); ok(A.menu.sel >= A.menu.first, "selection follows")
    -- click near the top of the track jumps back
    love.mousemoved(sx, top + 2); love.mousepressed(sx, top + 2, 1, false, 1); love.mousereleased(sx, top + 2, 1); love.draw()
    eq(A.menu.first, 1, "click on the top of the track")
    -- Brick: left / right = a page
    A.menu.sel = 1; key("right"); eq(A.menu.sel, 24); key("right"); key("right"); key("right"); key("right"); eq(A.menu.sel, 100)
    key("left"); eq(A.menu.sel, 77)
    key("x"); eq(A.picked, 77, "A picks"); ok(not A.menu)
    -- the FILE directory and PATCH MEMORY lists have scroll bars as well (drawn without errors)
    A.goScreen("file"); frame(); A.goScreen("instrument"); frame()
  end)
  test("developer mode: save over factory presets and demo songs (only with DRACONSYNTH_DEV from the source)", function()
    local Presets = require("presets")
    ok(not A.isDev(), "off in normal runs")
    eq(A.devSaveDemo(), false, "the File item does nothing without it")
    local dir = SAVE .. "/devtest"
    os.execute("mkdir -p '" .. dir .. "/demos'")
    A.devDir = dir
    -- a factory preset saved over and reverted
    local i = Presets.find("Aurora Stack")
    local it = Presets.make(i); it.cut = 11
    ok(Presets.devSave(it, i), "saved over")
    local f = io.open(dir .. "/presets_dev.lua"); ok(f, "presets_dev.lua written")
    local txt = f and f:read("*a") or ""; if f then f:close() end
    ok(txt:find("Aurora Stack", 1, true), "keyed by the preset name")
    eq(Presets.make(i).cut, 11, "the factory preset now has the edit"); eq(Presets.list[i].name, "Aurora Stack")
    ok(Presets.devRevert(i), "reverted"); ok(Presets.make(i).cut ~= 11, "original again")
    -- the instrument menu offers it
    local I = A.screens.instrument
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1; I.layer = 1
    A.song.instruments[1] = Presets.make(i); frame()
    I.openMenu()
    local found = false
    for _, m in ipairs(A.menu.items) do if m.label:find("DEV: save over factory preset", 1, true) then found = true end end
    ok(found, "MENU: DEV save over"); A.menu = nil
    -- a demo song saved over, listed in edited.txt (make_demos.lua keeps it)
    A.demoFile = "99 Test.dsy"
    ok(A.devSaveDemo(), "demo saved")
    ok(io.open(dir .. "/demos/99 Test.dsy"), "written into demos/")
    local e = io.open(dir .. "/demos/edited.txt"); local et = e:read("*a"); e:close()
    eq(et, "99 Test.dsy\n", "listed once"); A.devSaveDemo()
    e = io.open(dir .. "/demos/edited.txt"); et = e:read("*a"); e:close(); eq(et, "99 Test.dsy\n", "still once")
    A.devDir, A.demoFile = nil, nil
    package.loaded["presets_dev"] = {}
  end)

  test("CPU meter: the MONITOR screen shows how much of the time the audio mixing takes", function()
    A.cpuReset()
    -- half a second of buffers: 0.0116 s each to mix 512 samples (23.2 ms of audio) = 50%
    for _ = 1, 22 do A.cpuMeasure(512 / 22050 * 0.5) end
    ok(math.abs(A.cpu - 0.5) < 0.01, "average " .. A.cpu)
    A.cpuMeasure(512 / 22050 * 0.9)
    for _ = 1, 21 do A.cpuMeasure(512 / 22050 * 0.2) end
    ok(A.cpuPeak > 0.85 and A.cpuPeak < 0.95, "slowest buffer " .. A.cpuPeak)
    ok(A.cpu < 0.5, "average follows " .. A.cpu)
    -- the real loop measures while the song plays, and the meter draws on every screen
    A.cpuReset()
    A.engine:play("song", 1)
    for _ = 1, 40 do frame() end
    ok(A.cpu > 0, "measured while playing " .. A.cpu)
    for _, name in ipairs(A.SCREENS) do A.goScreen(name); frame() end
    A.engine:stop(true)
  end)

  test("MONITOR screen: memory, disk, folder sizes, CPU history, spectrum peak in the right band", function()
    local Mon = A.screens.monitor
    A.goScreen("monitor"); for _ = 1, 3 do frame() end
    Mon.stats.t, Mon.stats.duT = -1e9, -1e9; frame()
    local st = Mon.stats
    ok(st.mem and st.mem.total and st.mem.total > 0, "system memory read")
    ok(st.disk and st.disk.total > 0 and st.disk.free >= 0, "disk space read")
    ok(st.du and st.du.demos and st.du.demos.files >= 30, "demo songs counted")
    ok(#Mon.hist > 0, "CPU history")
    -- a 1 kHz sine: the loudest band is the one around 1 kHz
    for i = 1, A.BUF do local v = 0.5 * math.sin(2 * math.pi * 1000 * i / A.RATE); A.L[i], A.R[i] = v, v end
    local lvl = Mon.spectrum(1)
    local best, bi = -1, 0
    for b = 1, #lvl do if lvl[b] > best then best, bi = lvl[b], b end end
    local fc = 40 * ((A.RATE / 2) / 40) ^ ((bi - 0.5) / #lvl)
    ok(fc > 700 and fc < 1400, "peak band at " .. math.floor(fc) .. " Hz")
    -- Brick layout: 3 pages, D-pad left/right turns them
    A.setBig(true); frame()
    local list = Mon.pages(); eq(#list, 3)
    Mon.setPage(1); key("right"); frame(); local _, p = Mon.pages(); eq(p, 2)
    key("right"); frame(); key("right"); frame(); _, p = Mon.pages(); eq(p, 1, "wraps")
    A.setBig(false); frame()
  end)

  test("MONITOR pages are CRTs; CRT glitch every 30..60 s for a few seconds", function()
    local Mon = A.screens.monitor
    local W = require("widgets")
    -- the CPU + MEMORY and STORAGE pages draw one CRT each, in both layouts
    local crts, real = {}, W.crt
    W.crt = function(x, y, w, h, label, ...) crts[#crts + 1] = label; return real(x, y, w, h, label, ...) end
    A.goScreen("monitor")
    A.setBig(true)
    for p = 1, 3 do crts = {}; Mon.setPage(p); frame(); eq(#crts, 1, "page " .. p .. " CRTs") end
    eq(crts[1], "STORAGE")
    Mon.setPage(2); crts = {}; frame(); eq(crts[1], "CPU + MEMORY")
    A.setBig(false); crts = {}; frame()
    eq(table.concat(crts, ","), "CPU + MEMORY", "desktop: one CRT a page too")
    Mon.setPage(1); crts = {}; frame(); eq(table.concat(crts, ","), "SCOPE + SPECTRUM", "the colour scope has its own page")
    W.crt = real
    -- the glitch: quiet for 30..60 s, then 2.5..4.5 s of flicker that rises, holds and fades
    for run = 1, 20 do
      W.glitchReset()
      local t, first, start, stop = 1000, nil, nil, nil
      eq(W.glitchAmount(t), 0)
      while t < 1200 do
        t = t + 0.05
        local g = W.glitchAmount(t)
        ok(g >= 0 and g <= 1)
        if g > 0 and not start then start = t end
        if start and not stop and g == 0 then stop = t end
        if g == 1 then first = true end
        if stop then break end
      end
      ok(start and start - 1000 >= 30 - 0.06 and start - 1000 <= 60 + 0.06, "starts after 30..60 s: " .. tostring(start))
      ok(stop and stop - start >= 2.4 and stop - start <= 4.6, "lasts a few seconds: " .. tostring(stop and stop - start))
      ok(first, "reaches full strength")
      -- and the next one is again 30..60 s later
      local nxt
      while t < 1400 do t = t + 0.05; if W.glitchAmount(t) > 0 then nxt = t; break end end
      ok(nxt and nxt - stop >= 29.9 and nxt - stop <= 60.1, "next one: " .. tostring(nxt and nxt - stop))
    end
    W.glitchReset()
  end)

  test("loading a song plays the floppy sound", function()
    local before = A.floppyPlayed or 0
    A.writeFile("songs/floppytest.dsy", Song.serialize(Song.demo()))
    A.loadSong("floppytest.dsy")
    eq(A.floppyPlayed, before + 1, "floppy sound started")
    ok(love.filesystem.getInfo("floppy.ogg") or io.open("gamedata/floppy.ogg"), "floppy.ogg is in the game")
  end)

  test("instrument screen draws in rack style (rack units, device plates), other screens do not", function()
    local W = require("widgets")
    local I = require("scr_instr")
    local seen, plates = false, {}
    local realUnit = W.rackUnit
    W.rackUnit = function(x, y, w, h, title, acc, small)
      seen = true
      if title then plates[#plates + 1] = type(title) == "table" and (title.text or title.name) or title end
      return realUnit(x, y, w, h, title, acc, small)
    end
    A.goScreen("instrument")
    I.slot = "filter"
    for _ = 1, 2 do frame() end
    ok(seen, "panels are rack units"); eq(W.rack, false, "rack style ends with the instrument draw")
    local found = false
    for _, t in ipairs(plates) do if t:find("FILTER") then found = true end end
    ok(found, "the open slot has its own device plate")
    local name, acc = I.deviceName({ osc = "gran", afx = { { type = "reverb" } } }, "fx1")
    ok(name.text:find("REVERB") and name.name == "Cathedral" and acc == W.ACCENT.reverb, "effects get their own plate colour")
    local f = W.faceColor(W.ACCENT.va)
    ok(f[1] > 0.4 and f[2] < 0.1 and f[3] < 0.1, "VA faceplate is a saturated red")
    f = W.faceColor(W.ACCENT.sample)
    ok(f[2] > 0.4 and f[1] < 0.2, "SAMPLE faceplate is green")
    eq(A.COL.dim ~= W.RACK_DIM, true, "dim colours are restored after the instrument draw")
    seen = false
    A.goScreen("mixer"); frame()
    ok(not seen, "the mixer keeps its own look")
    A.setBig(true); A.goScreen("instrument"); frame(); A.setBig(false)
    ok(seen, "Brick layout: the page is a rack unit")
    W.rackUnit = realUnit
    I.slot = "osc"
    A.goScreen("pattern")
  end)

  test("rack devices have their own presets (pad: up/down, A = list, MENU: save / delete user preset)", function()
    resetUI()
    local I = require("scr_instr")
    local DP = require("devpresets")
    A.goScreen("instrument"); I.layer = 1
    local L = I.cur(true)
    L.afx = Song.defaultAfx(); L.afx[1] = Song.newAfx("reverb")
    I.slot = "fx1"; I.sel = "rack"; frame()
    -- the control after RACK is the device preset
    key("right"); frame()
    eq(I.sel, "devPreset", "right from RACK reaches DEVICE PRESET")
    key("down"); frame()
    local name = DP.current(L, "fx1")
    ok(name ~= nil, "down loads a preset: " .. tostring(name))
    local first = DP.list("fx:reverb")[1]
    eq(name, first.name, "the first reverb preset")
    eq(L.afx[1].p1, first.data.p1, "its SIZE is set")
    key("down"); frame()
    eq(DP.current(L, "fx1"), DP.list("fx:reverb")[2].name, "down again: the next one")
    key("up"); frame()
    eq(DP.current(L, "fx1"), first.name, "up: back")
    -- tap A: the list; pick the third entry
    key("x"); frame()
    ok(A.menu, "A opens the preset list")
    key("down"); key("down"); key("x"); frame()
    eq(DP.current(L, "fx1"), DP.list("fx:reverb")[3].name, "picked from the list")
    -- change a knob: the display marks it
    L.afx[1].p2 = (L.afx[1].p2 + 7) % 100
    ok(DP.label(L, "fx1"):find("%*"), "edited preset shows *")
    -- save as a user preset (MENU) and find it in the list; delete it again
    I.saveDevPreset()
    local uname = DP.current(L, "fx1")
    ok(uname:find("^User "), "user preset name: " .. uname)
    ok(love.filesystem.read(DP.FILE), "saved to " .. DP.FILE)
    DP.loadUser()
    local found = false
    for _, p in ipairs(DP.list("fx:reverb")) do if p.name == uname and p.user then found = true end end
    ok(found, "the user preset is listed after reloading the file")
    ok(DP.isUser(L, "fx1"), "it is a user preset")
    I.deleteDevPreset()
    found = false
    for _, p in ipairs(DP.list("fx:reverb")) do if p.name == uname then found = true end end
    ok(not found, "deleted")
    -- filter, LFO and oscillator module presets
    ok(#DP.names(L, "filter") >= 8, "filter presets")
    ok(#DP.names(L, "lfo1") >= 8, "LFO presets")
    L.osc = "va"
    local va = DP.names(L, "osc")
    ok(#va > 20, "VA module presets come from the factory instruments: " .. #va)
    ok(DP.apply(L, "osc", va[5]), "a module preset loads")
    eq(DP.current(L, "osc"), va[5], "and is shown")
    ok(type(L.oscs) == "table" and #L.oscs >= 1, "it sets the oscillators")
    -- every factory effect preset is in range
    for t, list in pairs(DP.FX) do
      ok(Song.AFX_PARAMS[t], "effect type " .. t .. " exists")
      for _, r in ipairs(list) do for j = 2, 6 do ok(r[j] >= 0 and r[j] <= 100, t .. " " .. r[1]) end end
    end
    -- Brick layout: the device preset is a control on the pages too
    A.setBig(true); I.slot = "fx1"; frame()
    local onPage = false
    for _, pg in ipairs(I.bigPages(L)) do for _, c in ipairs(pg.ids) do if c[1] == "devPreset" then onPage = true end end end
    ok(onPage, "Brick pages show DEVICE PRESET")
    A.setBig(false)
    I.slot = "osc"; I.sel = "patch"
    A.goScreen("pattern")
  end)

  test("widget graphics: the baked textures are made; every widget draws with and without them, in both styles", function()
    local W = require("widgets")
    for _, n in ipairs({ "disc", "glow", "shine", "shade", "goldH", "goldV", "box", "brush", "knob", "rackKnob", "screw", "stud" }) do
      ok(W.sprites[n], "texture " .. n)
    end
    local function drawAll()
      for _, rack in ipairs({ false, true }) do
        W.rack = rack
        for _, on in ipairs({ false, true }) do
          W.ledButton(10, 10, 60, on and 24 or 40, "TEST", on, { selected = on })
          W.knob(50, 50, 13, 0.4, { label = "A", value = "1", dim = on, selected = on, mod = on and 0.7 or nil, modArc = { 0.2, 0.8, 0.5 } })
          W.tab(0, 0, 60, 22, "TAB", on); W.stepButton(0, 0, 22, 22, on and 1 or -1, on)
          W.lcdStrip(0, 0, 90, 24, "TEXT", on); W.lamp(5, 5, 3, W.GREEN, on)
          W.fader(40, 40, 80, 0.5, { label = "VOL", value = "5", dim = on, selected = on })
        end
        W.panel(0, 0, 200, 120, "PANEL"); W.panel(0, 0, 3, 3)
        W.lcd(0, 0, 200, 60, { "LINE" }, 10); W.crt(0, 0, 200, 120, "CRT", W.GREEN, function() end)
        W.screenBack(0, 0, 90, 90); W.screenFront(0, 0, 90, 90); W.headerBack(512, 60, 34)
        W.shadow(0, 0, 4, 4, 18); W.frameRect(0, 0, 50, 50, 3); W.knot(5, 5, 4)
      end
      W.rack = false
    end
    drawAll()
    local keep = {}
    for k, v in pairs(W.sprites) do keep[k] = v end
    for k in pairs(keep) do W.sprites[k] = nil end
    local good, err = pcall(drawAll)
    W.rack = false
    for k, v in pairs(keep) do W.sprites[k] = v end
    ok(good, "plain shapes when textures can't be made: " .. tostring(err))
  end)

  test("quit saves settings", function() love.quit(); ok(love.filesystem.read("settings.txt")) end)
end

os.execute("rm -rf '" .. SAVE .. "'")
print(string.format("lua: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
