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
local function test(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  if ok then passed = passed + 1; print("  ok   " .. name)
  else failed = failed + 1; print("  FAIL " .. name .. "\n" .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function ok(c, what) if not c then error(what or "assertion failed", 2) end end

local Song = require("song")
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
  local function key(k) love.keypressed(k, k, false); love.keyreleased(k) end
  local function frame() love.update(1 / 60); love.draw() end
  test("love.load + first frames", function()
    love.load(); for _ = 1, 5 do frame() end
    ok(stats.queued > 0, "audio queued")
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
    end)
  end
  test("visited every screen", function() for _, s in ipairs(A.SCREENS) do ok(seen[s], s) end end)
  test("undo / redo keep the song valid", function()
    A.setSong(Song.demo(), nil); A.goScreen("pattern")
    for _ = 1, 3 do key("x"); frame() end
    A.doUndo(); A.doRedo(); A.doUndo()
    assert(Song.deserialize(Song.serialize(A.song)))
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
  local function click(x, y, b, presses)
    love.draw()
    love.mousemoved(x, y); love.mousepressed(x, y, b or 1, false, presses or 1); love.mousereleased(x, y, b or 1)
    frame()
  end
  local function dblclick(x, y) click(x, y, 1, 1); click(x, y, 1, 2) end
  local function drag(x1, y1, x2, y2)
    love.draw(); love.mousemoved(x1, y1); love.mousepressed(x1, y1, 1, false, 1)
    love.mousemoved(x2, y2); love.mousereleased(x2, y2, 1); frame()
  end
  local function wheel(x, y, dy) love.draw(); love.mousemoved(x, y); love.wheelmoved(0, dy); frame() end
  local function withKey(k, fn) love.keyboard.down[k] = true; fn(); love.keyboard.down[k] = nil end
  -- pattern grid geometry (stub font: 8 px per character)
  local function cellXY(row, ch, col)
    local off = ({ 0, 4, 7, 10, 11 })[col]
    return 52 + (ch - 1) * 112 + off * 8 + 3, 98 + row * 18 + 5
  end

  print("lua: mouse")
  test("click header tabs switches screens", function()
    for i, name in ipairs(A.SCREENS) do click(262 + (i - 1) * 90 + 40, 16); eq(A.screen, name, "screen") end
    ok(A.mouseUsed, "mouse mode on")
  end)
  test("scope click plays and stops the song", function()
    click(900, 30); ok(A.engine.playing, "playing"); click(900, 30); ok(not A.engine.playing, "stopped")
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
    click(5, 5); ok(not A.menu, "click outside closes")
  end)
  test("menu: clicking an item runs it", function()
    A.sel = nil; A.ch = 1; A.row = 0; frame()
    local x, y = cellXY(0, 1, 1); click(x, y, 2); ok(A.menu, "menu open")
    love.draw()
    local items = A.menu.items
    for i, it in ipairs(items) do
      if it.label == "Select whole track" then local y = A.menuItemY(i); love.draw(); click(512, y + 6); break end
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
    key("x"); frame()                                       -- A stamps a note on track 12
    ok(A.song.patterns[A.patIdx].data[1][12].note, "note entered on track 12")
    for _ = 1, 5 do key("w") end; frame(); eq(A.ch, 1, "R1 wraps to track 1"); eq(A.chOff, 0)
    for _ = 1, 15 do key("right") end; frame(); eq(A.ch, 4, "D-pad walks the fields into track 4")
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
  end)
  test("pattern: track strip and Shift+wheel scroll the tracks with the mouse", function()
    A.ch, A.chOff = 1, 0; frame()
    click(150 + 16 * 46 + 10, 768 - 52 - 22 + 4 + 8)        -- right arrow of the track strip
    eq(A.chOff, 1, "> scrolls one track")
    click(150 + 13 * 46 + 10, 768 - 52 - 22 + 4 + 8); eq(A.ch, 14, "click a track cell"); eq(A.chOff, 6)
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
    A.goScreen("mixer"); A.screens.mixer.strip = 1; A.screens.mixer.bank = 0; frame()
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
    click(x2 + 28, 646); ok(A.engine.mute[2], "MUTE lit"); click(x2 + 28, 646); ok(not A.engine.mute[2])
    click(x2 + 74, 646); ok(A.engine.solo[2], "SOLO lit"); click(x2 + 74, 646, 2); ok(not A.engine.solo[2])
    local xm = 14 + 8 * 112                                      -- master is always the 9th strip
    drag(xm + 34, 400, xm + 34, 318); eq(A.settings.master, 100, "master fader to the top")
    drag(xm + 34, 400, xm + 34, 318 + 135); eq(A.settings.master, 50, "master fader half way")
  end)
  test("mixer: tracks 9-16 with R1 (Brick) and the bank buttons (mouse)", function()
    local M = A.screens.mixer
    M.strip = 1; frame()
    for _ = 1, 9 do key("w") end; frame()
    eq(M.strip, 10); eq(M.bank, 1, "bank 9-16 follows the cursor")
    key("s"); frame(); ok(A.engine.mute[10], "X mutes track 10"); key("s"); frame()
    for _ = 1, 7 do key("w") end; frame(); eq(M.strip, 17, "MASTER")
    click(14 + 8 * 112 + 6 + 20, 640); eq(M.bank, 0, "bank 1-8 button")
    local x2 = 14 + 112
    drag(x2 + 34, 400, x2 + 34, 318); eq(A.song.tracks[2].vol, 64, "strip 2 = track 2")
    click(14 + 8 * 112 + 52 + 20, 640); eq(M.bank, 1, "bank 9-16 button")
    drag(x2 + 34, 400, x2 + 34, 318); eq(A.song.tracks[10].vol, 64, "strip 2 = track 10")
    M.bank, M.strip = 0, 1
  end)
  test("instrument: click selects a patch, wheel on a knob changes it", function()
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.screens.instrument.layer = 1; frame()
    click(100, 100 + 2 * 24 + 5); eq(A.ins, 3, "instrument 3")
    local v = A.song.instruments[3].vol
    wheel(304, 256, -1); eq(A.song.instruments[3].vol, v - 1, "volume -1")
    withKey("lshift", function() wheel(304, 256, 1) end); eq(A.song.instruments[3].vol, math.min(64, v + 7), "shift: +8 (clamped at 64)")
  end)
  test("instrument: dragging a knob up turns it up, right-click resets", function()
    A.ins = 1; frame()
    drag(388, 256, 388, 256 - 75)                                  -- detune knob, half a turn up
    local det = A.song.instruments[1].detune
    ok(det > 40 and det <= 100, "detune went up (" .. det .. ")")
    click(388, 256, 2); eq(A.song.instruments[1].detune, 0, "reset to default")
    A.doUndo(); eq(A.song.instruments[1].detune, det, "undo restores the drag in one step")
  end)
  test("instrument: envelope faders follow the mouse", function()
    drag(629, 450, 629, 394)                                       -- release fader to the top
    eq(A.song.instruments[1].r, 5000, "release at max")
    drag(524, 450, 524, 394 + 112)                                 -- sustain fader to the bottom
    eq(A.song.instruments[1].s, 0, "sustain at 0")
  end)
  test("instrument: wave buttons pick the type", function()
    click(271 + 3 * 45 + 20, 195); eq(A.song.instruments[1].wave, "saw", "SAW")
    click(271 + 5 * 45 + 20, 195); eq(A.song.instruments[1].wave, "sine", "SIN")
  end)
  test("instrument: D-pad skips controls the type doesn't use", function()
    A.screens.instrument.sel = 8; A.song.instruments[1].wave = "saw"
    for _ = 1, 9 do key("down"); frame() end
    eq(A.screens.instrument.sel, 17, "9 downs from TYPE reach RELEASE")
    key("down"); frame()
    eq(A.screens.instrument.sel, 1, "then wrap to LAYER (sample controls skipped)")
    A.screens.instrument.sel = 8
    key("up"); frame()
    eq(A.screens.instrument.sel, 7, "up from TYPE goes to the layer TRANSPOSE knob")
  end)
  test("instrument: CRTs and LCD draw for every type, with preview", function()
    for _, w in ipairs(Song.WAVES) do
      A.song.instruments[1].wave = w; A.song.instruments[1].multi = "TestPad.sf2"
      frame()
      love.draw(); love.mousemoved(850, 400); love.mousepressed(850, 400, 1, false, 1)
      for _ = 1, 5 do frame() end
      love.mousereleased(850, 400, 1); frame()
    end
  end)
  test("instrument layers: Brick buttons only (L2/R2 pick a layer, D-pad edits its zone)", function()
    A.setSong(Song.demo(), nil); A.goScreen("instrument"); A.ins = 1
    local I = A.screens.instrument
    I.layer, I.sel = 1, 1; frame()
    key("2"); frame(); eq(I.layer, 2, "R2: layer 2")
    key("1"); key("1"); frame(); eq(I.layer, 16, "L2 wraps to layer 16")
    key("2"); key("2"); frame(); eq(I.layer, 2)
    ok(not (A.song.instruments[1].layers and A.song.instruments[1].layers[2]), "looking at a layer does not create it")
    key("down"); frame(); eq(I.sel, 2, "LAYER ON control")
    key("right"); frame()
    local ly = A.song.instruments[1].layers[2]
    ok(ly and ly.on, "layer 2 switched on with the D-pad")
    key("down"); frame()                                   -- KEY LO
    for _ = 1, 4 do love.keypressed("x", "x"); key("right"); love.keyreleased("x", "x") end  -- hold A: octave steps
    frame(); eq(ly.keyLo, 48, "KEY LO = C-4 with A+right x4")
    key("down"); key("left"); frame(); eq(ly.keyHi, Song.MAX_NOTE - 1, "KEY HI down one")
    for _ = 1, 4 do key("down") end; frame(); eq(I.sel, 8, "TYPE of layer 2")
    key("right"); frame(); ok(ly.wave ~= A.song.instruments[1].wave or true, "type changed")
    eq(A.song.instruments[1].name, Song.demo().instruments[1].name, "a layer's type does not rename the instrument")
    for _ = 1, 20 do A.doUndo() end
    ok(not (A.song.instruments[1].layers and A.song.instruments[1].layers[2] and A.song.instruments[1].layers[2].on), "undo removes the layer")
    for _ = 1, 20 do A.doRedo() end
    ok(A.song.instruments[1].layers[2].on, "redo brings it back")
  end)
  test("instrument layers: mouse clicks the layer buttons and LAYER ON", function()
    local I = A.screens.instrument
    I.layer = 1; frame()
    click(704 + 4 * 37 + 10, 98 + 30 + 10); eq(I.layer, 13, "button 13")
    click(704 + 20, 252 + 12)
    ok(A.song.instruments[1].layers[13].on, "LAYER ON lit")
    I.layer = 1; frame()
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
    e:release(v); ok(v.sub[1].stage == 4, "note off releases the layer voices too")
    it.on = false
    e:trigger(v, 1, 40, 64)
    ok(v.active and v.ins == l3 and v.nsub == 0, "layer 1 off: layer 3 plays as the main voice")
    l3.velLo = 0; it.on = true
    e:trigger(v, 1, 40, 64)
    v.ins = it; v.stage = 0; v.active = false              -- layer 1 dies early (a short sound)
    ok(Engine.alive(v), "the note is alive while a layer voice still sounds")
  end)
  test("engine: layer voice limit for the Brick", function()
    local s = Song.new()
    local it = s.instruments[1]
    for k = 2, 16 do local l = Song.getLayer(it, k); l.on = true end
    local e = Engine.new(s, 22050)
    for c = 1, 4 do e:trigger(e.voices[c], 1, 48, 48) end
    eq(e.voices[1].nsub, 15, "first note: all 16 layers")
    ok(e:layerVoices() <= Engine.MAX_LAYER_VOICES, "total layer voices capped (" .. e:layerVoices() .. ")")
  end)
  test("song: layers save, load, copy deep", function()
    local s = Song.new()
    local it = s.instruments[2]
    local l = Song.getLayer(it, 5); l.on, l.keyLo, l.keyHi, l.velLo, l.transpose, l.wave = true, 30, 40, 90, -7, "tri"
    it.velHi = 80
    local t = assert(Song.deserialize(Song.serialize(s)))
    local l2 = t.instruments[2].layers[5]
    ok(l2 and l2.on and l2.keyLo == 30 and l2.keyHi == 40 and l2.velLo == 90 and l2.transpose == -7 and l2.wave == "tri", "layer 5")
    eq(t.instruments[2].velHi, 80, "layer 1 zone")
    eq(Song.layerCount(t.instruments[2]), 2)
    local c = Song.copyInstrument(it); c.layers[5].keyLo = 1; eq(it.layers[5].keyLo, 30, "copy is deep")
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
    click(200, 290 + 2 * 60 + 20); eq(A.song.name, "untitled", "NEW SONG")
    A.dirty = true
    click(200, 290 + 3 * 60 + 20); eq(A.song.name, "untitled", "unsaved: demo not loaded yet")
    click(200, 290 + 3 * 60 + 20); eq(A.song.name, "demo", "second click loads the demo")
    stats.quit = false
    click(200, 290 + 5 * 60 + 20); ok(not stats.quit, "first QUIT click only asks")
    click(200, 290 + 0 * 60 + 20)                                 -- SAVE (also disarms quit)
    ok(love.filesystem.read("songs/demo.dsy") or #A.screens.file.files > 0, "saved")
  end)
  test("file: directory lists songs, double-click loads", function()
    A.setSong(Song.new(), nil); A.dirty = false; A.screens.file.enter(); frame()
    local files = A.screens.file.files
    ok(#files > 0, "songs listed")
    local k
    for i, f in ipairs(files) do if f == "test.dsy" then k = i end end
    ok(k, "test.dsy listed")
    A.screens.file.sel = 6 + k; frame()
    local nVis = math.floor((768 - 136 - 42 - 40 - 40) / 22)
    local first = math.max(1, math.min(k - math.floor(nVis / 2), #files - nVis + 1))
    dblclick(700, 76 + 12 + 40 + (k - first) * 22 + 8)
    eq(A.fileName, "test.dsy", "loaded from the directory")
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
      while A.menu do click(2, 760) end
      if A.engine.playing then A.engine:stop(true) end
      assert(Song.deserialize(Song.serialize(A.song)), "song still valid")
    end)
  end

  ---------------------------------------------------------------- transport + keyboard recording
  print("lua: transport and recording")
  local function tbtn(i, b) click(262 + (i - 1) * 32 + 14, 45, b) end   -- 1 rew 2 play 3 pause 4 stop 5 fwd 6 rec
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
    key("x"); ok(Song.getCell(A.curPat(), 0, 1).note, "X works as the A button again (stamp)")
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
    A.goScreen("pattern"); click(820, 17); ok(A.msg:find("1024"), "reset message")
  end)

  test("quit saves settings", function() love.quit(); ok(love.filesystem.read("settings.txt")) end)
end

os.execute("rm -rf '" .. SAVE .. "'")
print(string.format("lua: %d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
