-- app.lua : shared state and helpers for DraconSynth
local Song = require("song")
local MS = require("multisample")

local A = {
  RATE = 22050, BUF = 512, W = 1024, H = 768, BASE_W = 1024, BASE_H = 768,
  screen = "pattern",
  song = nil, engine = nil, fileName = nil, dirty = false,
  patIdx = 1, ordIdx = 1, row = 0, ch = 1, col = 1, ins = 1,
  last = { note = 48, vol = 48, fx = "J", fxp = 0x37 },
  held = {}, rep = {}, aUsed = false, aStamped = false, xUsed = true,
  follow = true, msg = "", msgT = 0, vu = {},
  settings = { swap = false, master = 45, rpb = 4, ip = "192.168.1.10", mono = false },
  autoT = 0, L = {}, R = {},
  sel = nil, undo = {}, redo = {}, gesture = 0, undoGesture = -1, editCount = 0,
  menu = nil,
  screens = {},
  SCREENS = { "pattern", "song", "instrument", "mixer", "sampler", "file", "monitor" },
  TAB_NAMES = { pattern = "PATTERN", song = "SONG", instrument = "INSTR", mixer = "MIXER", sampler = "AUTO SAMPLER", file = "FILE",
    monitor = "MONITOR" },
}

local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp

-- Scream Tracker 3 meets a dragon's lair: black-purple panels, gold frames, yellow and orange text,
-- red cursor bars, violet borders
A.COL = {
  bg = { 0.030, 0.012, 0.030 },    panel = { 0.095, 0.040, 0.085 }, panel2 = { 0.165, 0.070, 0.150 },
  bar = { 0.150, 0.055, 0.130 },   beat = { 0.090, 0.035, 0.080 },  play = { 0.42, 0.10, 0.05 },
  cur = { 0.58, 0.04, 0.07 },      cursor = { 1.00, 0.86, 0.22 },   sel = { 0.95, 0.45, 0.10, 0.30 },
  text = { 1.00, 0.90, 0.48 },     dim = { 0.62, 0.50, 0.66 },      dim2 = { 0.34, 0.22, 0.36 },
  note = { 1.00, 0.88, 0.38 },     ins = { 1.00, 0.62, 0.18 },      vol = { 0.95, 0.80, 0.50 },
  fx = { 1.00, 0.45, 0.16 },       prm = { 1.00, 0.66, 0.36 },
  accent = { 1.00, 0.55, 0.08 },   accent2 = { 0.86, 0.26, 0.04 },  green = { 1.00, 0.62, 0.18 },
  red = { 1.00, 0.20, 0.14 },      dark = { 0.025, 0.008, 0.025 },  line = { 0.46, 0.24, 0.52 },
  good = { 0.62, 0.85, 0.35 },     label = { 1.00, 0.62, 0.14 },    frame = { 0.95, 0.45, 0.06 },
}
-- the header (title band + tab row) and the footer around every screen. Screens are laid out for the
-- old 64 px header / 44 px footer and are drawn moved down by SCREEN_DY, with A.H made SCREEN_DH smaller.
A.HEAD_H, A.FOOT_H = 96, 36
A.TAB_W = 74          -- width of a screen tab in the desktop header
A.SCREEN_DY = A.HEAD_H - 64
A.SCREEN_DH = A.SCREEN_DY - (44 - A.FOOT_H)

function A.say(s) A.msg = s; A.msgT = 4 end

-- Undo without glitches: serializing a whole song takes ~150 ms on the Brick, longer than the audio queue lasts.
-- So the snapshot of the current song is made in the background (A.snapStep, a few ms per frame, while nothing is
-- edited), and a new undo step just takes it. While the song plays, edits that follow each other quickly (a knob
-- turned step by step, a held D-pad) join the previous undo step instead of waiting for a snapshot. Only when neither works is the song
-- serialized at once, after A.audioCushion has queued extra sound.
A.snap = { gen = -1 }
A.MERGE_S = 1.0          -- edits closer together than this can share one undo step
A.SNAP_BUDGET = 0.003    -- seconds of snapshot work per frame
A.lastEditT = -1e9

local function now() return love.timer and love.timer.getTime() or os.clock() end

-- the song as text, for an undo step (fresh snapshot if there is one)
local function playing() return A.engine and A.engine.playing end
local function snapshot()
  if A.snap.gen == A.editCount and A.snap.data and playing() then return A.snap.data end
  if A.audioCushion then A.audioCushion() end
  local data = Song.serialize(A.song)
  if playing() then A.snap = { gen = A.editCount, data = data } end
  return data
end
A.snapshot = snapshot

-- call once a frame: continues the background snapshot of the current song
function A.snapStep(budget)
  local sn = A.snap
  if sn.gen == A.editCount or not playing() then return end              -- only needed while the song plays
  if now() - A.lastEditT < 0.25 then return end           -- still editing
  if not sn.co or sn.coGen ~= A.editCount then
    sn.coGen, sn.co = A.editCount, coroutine.create(function()
      local t0 = now()
      local function tick()
        if now() - t0 > (sn.budget or A.SNAP_BUDGET) then coroutine.yield(); t0 = now() end
      end
      return Song.serialize(A.song, tick)
    end)
  end
  sn.budget = budget
  local ok, data = coroutine.resume(sn.co)
  if not ok then sn.co = nil; sn.gen = -1; return end
  if coroutine.status(sn.co) == "dead" then
    if sn.coGen == A.editCount then A.snap = { gen = A.editCount, data = data } else sn.co = nil end
  end
end

-- Call before any change to the song: one undo step per button press
function A.edit()
  if A.undoGesture ~= A.gesture then
    A.undoGesture = A.gesture
    local fresh = A.snap.gen == A.editCount and A.snap.data and playing()
    if fresh or #A.undo == 0 or not playing() or now() - A.lastEditT >= A.MERGE_S then
      A.undo[#A.undo + 1] = { data = snapshot(), pat = A.patIdx, row = A.row, ch = A.ch }
      if #A.undo > 60 then table.remove(A.undo, 1) end
    end                                                    -- else: joins the previous undo step
    A.redo = {}
  end
  A.dirty = true
  A.editCount = A.editCount + 1
  A.lastEditT = now()
end

local function restore(snap)
  local s = Song.deserialize(snap.data)
  if not s then return end
  for k, v in pairs(s) do A.song[k] = v end
  A.patIdx = snap.pat
  A.row = min(snap.row, Song.getPattern(A.song, A.patIdx).rows - 1)
  A.ch = snap.ch
  A.dirty = true
  A.editCount = A.editCount + 1
  A.undoGesture = -1
end

function A.doUndo()
  local snap = table.remove(A.undo)
  if not snap then A.say("Nothing to undo"); return end
  A.redo[#A.redo + 1] = { data = snapshot(), pat = A.patIdx, row = A.row, ch = A.ch }
  if A.audioCushion then A.audioCushion() end
  restore(snap)
  A.say("Undo (" .. #A.undo .. " left)")
end

function A.doRedo()
  local snap = table.remove(A.redo)
  if not snap then A.say("Nothing to redo"); return end
  A.undo[#A.undo + 1] = { data = snapshot(), pat = A.patIdx, row = A.row, ch = A.ch }
  if A.audioCushion then A.audioCushion() end
  restore(snap)
  A.say("Redo")
end

------------------------------------------------------------------ files

function A.initPaths()
  A.BASE = love.filesystem.getSource()
  A.useIO = false
  local probe = A.BASE .. "/songs/.write_test"
  local f = io.open(probe, "wb")
  if f then
    f:close(); os.remove(probe); A.useIO = true
  else
    for _, d in ipairs({ "songs", "exports", "samples" }) do love.filesystem.createDirectory(d) end
  end
end

-- absolute path for writing (downloads, exports)
function A.absPath(rel)
  if A.useIO then return A.BASE .. "/" .. rel end
  return love.filesystem.getSaveDirectory() .. "/" .. rel
end

function A.mkdirs(relDir)
  if relDir == "" then return end
  if A.useIO then
    os.execute('mkdir -p "' .. A.BASE .. "/" .. relDir .. '"')
  else
    love.filesystem.createDirectory(relDir)
  end
end

function A.writeFile(rel, data)
  if A.useIO then
    local f = io.open(A.BASE .. "/" .. rel, "wb")
    if not f then return false end
    f:write(data); f:close()
    return true
  end
  return love.filesystem.write(rel, data)
end

function A.exists(rel) return love.filesystem.getInfo(rel) ~= nil end

function A.openWrite(rel)
  if A.useIO then
    local f = io.open(A.BASE .. "/" .. rel, "wb")
    if not f then return nil end
    return { write = function(s) f:write(s) end, rewind = function() f:seek("set", 0) end, close = function() f:close() end }
  end
  local f = love.filesystem.newFile(rel)
  if not f:open("w") then return nil end
  return { write = function(s) f:write(s) end, rewind = function() f:seek(0) end, close = function() f:close() end }
end

function A.openRead(rel)
  if A.useIO then
    local f = io.open(A.BASE .. "/" .. rel, "rb")
    if f then
      return {
        seek = function(p) f:seek("set", p) end,
        read = function(n) return f:read(n) end,
        size = function() local c = f:seek(); local s = f:seek("end"); f:seek("set", c); return s end,
        close = function() f:close() end,
      }
    end
  end
  local f = love.filesystem.newFile(rel)
  if not f:open("r") then return nil end
  return {
    seek = function(p) f:seek(p) end,
    read = function(n) return (f:read(n)) end,
    size = function() return f:getSize() end,
    close = function() f:close() end,
  }
end

-- list files with given extensions; depth 2 returns "folder/file" entries too
function A.listFiles(dir, exts, depth, skipDir)
  local out = {}
  local function scan(rel, prefix, d)
    local items = love.filesystem.getDirectoryItems(rel)
    table.sort(items)
    for _, name in ipairs(items) do
      local full = rel .. "/" .. name
      local info = love.filesystem.getInfo(full)
      if info and info.type == "directory" then
        if d > 1 and not (skipDir and skipDir(full)) then scan(full, prefix .. name .. "/", d - 1) end
      else
        local ext = name:match("%.([%w]+)$")
        if ext and exts[ext:lower()] then out[#out + 1] = prefix .. name end
      end
    end
  end
  scan(dir, "", depth or 1)
  return out
end

A.SAMPLE_EXT = { wav = true, ogg = true, mp3 = true, flac = true }
A.MULTI_EXT = { sfz = true, sf2 = true }

------------------------------------------------------------------ audio file loading

local hasFFI, ffi = pcall(require, "ffi")
A.ffi = hasFFI and ffi or nil

function A.loadAudio(rel)
  local ok, sd = pcall(love.sound.newSoundData, rel)
  if not ok or not sd then return nil end
  local rate, ch = sd:getSampleRate(), sd:getChannelCount()
  local n = min(sd:getSampleCount(), rate * 20)
  if n < 2 then return nil end
  local data
  if A.ffi then data = A.ffi.new("float[?]", n + 2) else data = {} end
  if A.ffi and sd.getFFIPointer and sd:getBitDepth() == 16 then
    local p = A.ffi.cast("int16_t*", sd:getFFIPointer())
    if ch == 2 then
      for i = 0, n - 1 do data[i + 1] = (p[2 * i] + p[2 * i + 1]) / 65536 end
    else
      for i = 0, n - 1 do data[i + 1] = p[i] / 32768 end
    end
  elseif ch == 2 then
    for i = 0, n - 1 do data[i + 1] = (sd:getSample(i, 1) + sd:getSample(i, 2)) * 0.5 end
  else
    for i = 0, n - 1 do data[i + 1] = sd:getSample(i) end
  end
  data[n + 1] = data[n]
  return { data = data, len = n, rate = rate }
end

A.msEnv = {
  readText = function(rel) return love.filesystem.read(rel) end,
  openRead = function(rel) return A.openRead(rel) end,
  loadAudio = function(rel) return A.loadAudio(rel) end,
  ffi = A.ffi,
}

local sf2Cache = {}
function A.sf2Info(file)
  local c = sf2Cache[file]
  if c == nil then
    local sf, err = MS.sf2Open(A.msEnv, "samples/" .. file)
    c = sf or false
    sf2Cache[file] = c
    if not sf then A.say("SF2: " .. tostring(err)) end
  end
  return c or nil
end

function A.loadMulti(file, preset)
  local ok, res, err = pcall(function()
    if file:lower():match("%.sf2$") then
      local sf = A.sf2Info(file)
      if not sf then return nil, "cannot read " .. file end
      return MS.loadSF2Preset(A.msEnv, sf, preset)
    end
    return MS.loadSFZ(A.msEnv, "samples/" .. file)
  end)
  if not ok then A.say("Load error: " .. tostring(res)); return nil end
  if not res then A.say(tostring(err)); return nil end
  return res
end

function A.loadSampleFile(name) return A.loadAudio("samples/" .. name) end

function A.forgetFile(file)
  sf2Cache[file] = nil
  if A.engine then
    for k in pairs(A.engine.multiCache) do
      if k:sub(1, #file + 1) == file .. "#" then A.engine.multiCache[k] = nil end
    end
    A.engine.sampleCache[file] = nil
  end
end

function A.preloadInstruments()
  local n = 0
  for _, it in ipairs(A.song.instruments) do
    if it.osc == "sample" and it.wave ~= "multi" and it.sample then A.engine:getSample(it.sample); n = n + 1
    elseif it.osc == "sample" and it.wave == "multi" and it.multi then A.engine:getMulti(it.multi, it.preset); n = n + 1 end
  end
  return n
end

------------------------------------------------------------------ song helpers

function A.curPat() return Song.getPattern(A.song, A.patIdx) end
function A.curCell() return Song.getCell(A.curPat(), A.row, A.ch) end

function A.setSong(s, fileName)
  A.song = s
  A.demoFile = nil
  A.engine:setSong(s)
  A.fileName = fileName
  A.dirty = false
  A.ordIdx, A.patIdx = 1, s.order[1]
  A.row, A.ch, A.col = 0, 1, 1
  A.sel = nil
  A.undo, A.redo = {}, {}
  A.editCount = A.editCount + 1
  A.preloadInstruments()
end

function A.saveSong(asNew)
  local name = A.fileName
  if asNew or not name or name == "_autosave.dsy" or name:match("%.btk$") then
    name = nil
    for i = 1, 999 do
      local n = string.format("song_%03d.dsy", i)
      if not A.exists("songs/" .. n) then name = n; break end
    end
    if not name then A.say("No free file names left"); return end
  end
  A.song.name = (name:gsub("%.%w+$", ""))
  if A.writeFile("songs/" .. name, Song.serialize(A.song)) then
    A.fileName, A.dirty = name, false
    A.say("Saved songs/" .. name)
  else
    A.say("Save failed: could not write songs/" .. name)
  end
end

-- floppy drive sound when a song or module is loaded (desktop and Brick)
function A.playFloppy()
  if A.floppy == nil then
    local ok, src = pcall(love.audio.newSource, "floppy.ogg", "static")
    A.floppy = (ok and src) or false
  end
  if not A.floppy then return end
  pcall(function()
    A.floppy:stop()
    A.floppy:setVolume(math.min(1, (A.settings and A.settings.master or 45) / 45 * 0.8))
    A.floppy:play()
  end)
  A.floppyPlayed = (A.floppyPlayed or 0) + 1
end

------------------------------------------------------------------ developer mode
-- DRACONSYNTH_DEV=1 while running from the source folder (gamedata/, not a .love or a fused exe): the factory
-- presets and the demo songs can be saved over (into gamedata/presets_dev.lua and gamedata/demos/).
function A.detectDev()
  A.devDir = nil
  local env = os.getenv("DRACONSYNTH_DEV")
  if not env or env == "" or env == "0" then return end
  local fs = love.filesystem
  if fs.isFused and fs.isFused() then return end
  local src = fs.getSource and fs.getSource()
  if not src or src:match("%.love$") then return end
  local f = io.open(src .. "/presets.lua", "r")
  if f then f:close(); A.devDir = src end
end
A.detectDev()
function A.isDev() return A.devDir ~= nil end

function A.devWrite(rel, text)
  if not A.devDir then return false end
  local f = io.open(A.devDir .. "/" .. rel, "w")
  if not f then return false end
  f:write(text); f:close()
  return true
end

-- save the song over the demo it was loaded from (developer mode); the demo is listed in demos/edited.txt so
-- tools/make_demos.lua leaves it alone when it writes the demos again
function A.devSaveDemo()
  if not A.devDir then A.say("Developer mode is off (DRACONSYNTH_DEV=1, run from the source folder)"); return false end
  if not A.demoFile then A.say("Load a demo song first (FILE > Demo songs)"); return false end
  if not A.devWrite("demos/" .. A.demoFile, Song.serialize(A.song)) then A.say("Could not write demos/" .. A.demoFile); return false end
  local f = io.open(A.devDir .. "/demos/edited.txt", "r")
  local txt = f and f:read("*a") or ""
  if f then f:close() end
  if not ("\n" .. txt):find("\n" .. A.demoFile .. "\n", 1, true) then
    A.devWrite("demos/edited.txt", txt .. A.demoFile .. "\n")
  end
  A.dirty = false
  A.say("DEV: factory song saved over demos/" .. A.demoFile)
  return true
end

-- the 36 demo songs that come with DraconSynth (gamedata/demos, read-only)
function A.listDemos()
  return A.listFiles("demos", { dsy = true }, 1)
end
function A.demoTitle(f) return (f:gsub("%.dsy$", "")) end

-- the genre a song file is tagged with ("" when it has none, or it is not a .dsy song); only the first
-- line is read (Song.serialize writes the genre there), and the answer is kept until the file changes
local genreCache = {}
function A.songGenre(path, info)
  if not path:lower():match("%.dsy$") then return "" end
  info = info or love.filesystem.getInfo(path)
  if not info then return "" end
  local key = path .. ":" .. tostring(info.size) .. ":" .. tostring(info.modtime)
  if genreCache[key] == nil then
    local head = love.filesystem.read(path, 1024) or ""
    local g = head:match('genre="([^"\n]*)"') or ""
    genreCache[key] = g:sub(1, 16)
  end
  return genreCache[key]
end

function A.loadDemo(file)
  local data = love.filesystem.read("demos/" .. file)
  local s = data and Song.deserialize(data)
  if not s then A.say("Could not read demo " .. file); return false end
  A.setSong(s, nil)
  A.demoFile = file
  A.playFloppy()
  A.say(string.format("Demo: %s  (%d:%02d)  START plays it - Save keeps your own copy", s.name,
    math.floor(A.songSeconds() / 60), math.floor(A.songSeconds()) % 60))
  return true
end

-- a new song starts with a kit of factory presets on instruments 1-12
A.NEW_KIT = { "Kick", "Snare", "Closed Hat", "Open Hat", "Clap", "Sub Bass", "Saw Bass", "Warm Pad", "E.Piano",
  "Saw Lead", "Saw Pluck", "Strings" }
------------------------------------------------------------------ the song's instruments
-- A song has 64 instrument slots, but the buttons only step through the instruments in use (a name other
-- than "Empty") and, on the instrument screen, one empty slot after the last of them: the "+ NEW" slot.
-- Creating an instrument there puts it at the end of the list, and the next empty slot follows it.
function A.insUsed(i)
  local ins = A.song.instruments[i]
  return ins ~= nil and (ins.name ~= "Empty" or (ins.layers ~= nil and next(ins.layers) ~= nil))
end

-- the empty slot offered for a new instrument: after the last used one (or the first gap when slot 64 is used)
function A.newInsSlot()
  local last = 0
  for i = 1, Song.MAX_INS do if A.insUsed(i) then last = i end end
  if last < Song.MAX_INS then return last + 1 end
  for i = 1, Song.MAX_INS do if not A.insUsed(i) then return i end end
end

-- slots in button order: the used instruments, then (withNew) the empty slot for a new one
function A.insSeq(withNew)
  local seq = {}
  for i = 1, Song.MAX_INS do if A.insUsed(i) then seq[#seq + 1] = i end end
  if withNew then
    local n = A.newInsSlot()
    if n and not A.insUsed(n) then
      local k = #seq + 1
      for j, v in ipairs(seq) do if v > n then k = j; break end end
      table.insert(seq, k, n)
    end
  end
  return seq
end

-- the instrument d steps away from `from` in that order (wraps around when wrap)
function A.stepIns(from, d, withNew, wrap)
  local seq = A.insSeq(withNew)
  if #seq == 0 or d == 0 then return from end
  local pos
  for k, v in ipairs(seq) do if v == from then pos = k end end
  if not pos then
    -- `from` is not in the list (an empty gap): the first step lands on its neighbour in that direction
    if d > 0 then
      pos = #seq + 1
      for k, v in ipairs(seq) do if v > from then pos = k; break end end
      d = d - 1
    else
      pos = 0
      for k, v in ipairs(seq) do if v < from then pos = k end end
      d = d + 1
    end
  end
  local k = pos + d
  if wrap then k = (k - 1) % #seq + 1 else k = math.max(1, math.min(#seq, k)) end
  return seq[k]
end

function A.newSong()
  local Presets = require("presets")
  local s = Song.new()
  for i = 1, Song.MAX_INS do s.instruments[i] = Song.newInstrument("square", "Empty") end
  for i, name in ipairs(A.NEW_KIT) do s.instruments[i] = Presets.make(Presets.find(name)) end
  A.setSong(s, nil)
  A.say("New song: instruments 1-12 are factory presets (MENU on the INSTR screen for all 360)")
end

function A.loadSong(file)
  local data = love.filesystem.read("songs/" .. file)
  if not data then A.say("Could not read " .. file); return end
  local s, err = Song.deserialize(data)
  if not s then A.say("Load failed: " .. tostring(err)); return end
  A.setSong(s, file)
  A.playFloppy()
  A.say("Loaded " .. file)
end

-- open a module from another tracker (MOD, S3M, XM, IT, MPTM); its samples go to samples/<module name>/
function A.importModule(file)
  local Import = require("modimport")
  local data = love.filesystem.read("songs/" .. file)
  if not data then A.say("Could not read " .. file); return end
  local folder = (file:gsub("^.*/", ""):gsub("%.%w+$", ""):gsub("[^%w%-_ ]", "_"))
  A.mkdirs("samples/" .. folder)
  local s, rep = Import.load(data, file, { writeFile = A.writeFile })
  if not s then A.say("Import failed: " .. tostring(rep)); return end
  A.setSong(s, nil)
  A.dirty = true
  A.playFloppy()
  A.say("Imported " .. file .. ": " .. Import.summary(rep) .. "  (Save keeps it as a DraconSynth song)")
  return s, rep
end

function A.songSeconds()
  local s, t = A.song, 0
  for _, p in ipairs(s.order) do
    t = t + Song.getPattern(s, p).rows * s.speed * 2.5 / s.bpm
  end
  return t
end

------------------------------------------------------------------ playback / screens

function A.togglePattern()
  if A.engine.playing then A.engine:stop()
  else A.engine:play("pattern", nil, A.patIdx, 0); A.follow = true end
end

function A.toggleSong(fromOrd)
  if A.engine.playing then A.engine:stop()
  else A.engine:play("song", fromOrd or A.ordIdx, nil, 0); A.follow = true end
end

function A.goScreen(name)
  local old = A.screens[A.screen]
  if old and old ~= A.screens[name] and old.editing then old.editing = false end   -- edit modes end with the screen
  A.screen = name
  A.aUsed = true
  local sc = A.screens[name]
  if sc and sc.enter then sc.enter() end
end

function A.nextScreen(d)
  for i, s in ipairs(A.SCREENS) do
    if s == A.screen then
      A.goScreen(A.SCREENS[(i - 1 + (d or 1)) % #A.SCREENS + 1])
      return
    end
  end
end

------------------------------------------------------------------ drawing helpers

-- framed box (menus, export dialog) in the dragon panel style
function A.box(x, y, w, h, title, focus)
  local lg = love.graphics
  local C = A.COL
  local Wd = require("widgets")
  lg.setColor(0, 0, 0, 0.5); lg.rectangle("fill", x + 3, y + 4, w, h, 5, 5)
  Wd.panel(x, y, w, h, title)
  if focus then lg.setColor(C.accent); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 3, 3) end
end

------------------------------------------------------------------ mouse
-- Screens register clickable regions while they draw: A.hit(x, y, w, h, handlers).
-- handlers: click(button, mx, my, double)  wheel(dy, mx, my)  drag(mx, my)  up(mx, my)
-- button is 1 (left), 2 (right) or 3 (middle). The region drawn last wins.
A.hits = {}
A.mouseUsed = false   -- becomes true at the first mouse action: mouse-only hints are drawn from then on

function A.hit(x, y, w, h, t)
  t.x, t.y, t.w, t.h = x + (A.hitDX or 0), y + (A.hitDY or 0), w, h
  -- handlers get mouse positions in the coordinates the region was drawn in (A.shift moves both)
  t.bx, t.by = A.hitDX or 0, A.hitDY or 0
  A.hits[#A.hits + 1] = t
  return t
end

-- draw a group of panels moved by dx, dy (wide or tall windows): graphics and click areas move together
local shiftStack = {}
function A.shift(dx, dy)
  love.graphics.push()
  love.graphics.translate(dx, dy or 0)
  shiftStack[#shiftStack + 1] = { A.hitDX or 0, A.hitDY or 0 }
  A.hitDX, A.hitDY = (A.hitDX or 0) + dx, (A.hitDY or 0) + (dy or 0)
end
function A.unshift()
  love.graphics.pop()
  local t = table.remove(shiftStack)
  A.hitDX, A.hitDY = t[1], t[2]
end

-- extra room beyond the standard 1024 x 768 (desktop windows wider or taller than 4:3)
function A.extraW() return A.W - A.BASE_W end
function A.extraH() return A.H - A.BASE_H end

function A.hitAt(mx, my)
  for i = #A.hits, 1, -1 do
    local h = A.hits[i]
    if mx >= h.x and mx < h.x + h.w and my >= h.y and my < h.y + h.h then return h end
  end
end

local function keyDown(...)
  return love.keyboard and love.keyboard.isDown and love.keyboard.isDown(...) or false
end
function A.shiftDown() return keyDown("lshift", "rshift") end
function A.ctrlDown() return keyDown("lctrl", "rctrl") end

-- "<" and ">" buttons around a value (mouse mode only). fn(direction, big) is called on click
-- and repeats while the button is held. Shift = bigger steps.
function A.arrows(xl, xr, y, fn)
  if not A.mouseUsed then return end
  local lg = love.graphics
  local C = A.COL
  lg.setFont(A.font)
  for k = 1, 2 do
    local x = k == 1 and xl or xr
    local d = k == 1 and -1 or 1
    lg.setColor(C.dark); lg.rectangle("fill", x, y, 18, 20)
    lg.setColor(C.accent); lg.rectangle("line", x + 0.5, y + 0.5, 17, 19)
    lg.print(k == 1 and "<" or ">", x + 5, y + 1)
    A.hit(x, y, 18, 20, {
      click = function(b) if b == 1 then fn(d, A.shiftDown()) end end,
      repeatFn = function() fn(d, A.shiftDown()) end,
      wheel = function(dy) fn(dy > 0 and 1 or -1, A.shiftDown()) end,
    })
  end
end

-- popup menu (Renoise style context menu)
function A.openMenu(title, items)
  A.menu = { title = title, items = items, sel = 1 }
end

function A.menuPress(b)
  local m = A.menu
  if b == "a" then
    local it = m.items[m.sel]
    A.menu = nil
    if it and it.fn then it.fn() end
  elseif b == "b" or b == "x" or b == "y" or b == "menu" then
    A.menu = nil
  end
end

function A.menuDir(d)
  local m = A.menu
  local n = #m.items
  if d == "up" then m.sel = (m.sel - 2) % n + 1
  elseif d == "down" then m.sel = m.sel % n + 1
  -- left / right: a page up / down in long lists
  elseif d == "left" then m.sel = math.max(1, m.sel - (A.menuRows() - 1))
  elseif d == "right" then m.sel = math.min(n, m.sel + (A.menuRows() - 1)) end
end

-- long menus scroll: at most MENU_ROWS items show, the window follows the selection
-- (24 in the desktop layout, fewer in the Brick layout)
function A.menuRows() return math.max(4, math.min(24, floor(((A.fullH or A.H) - 60) / 26))) end
function A.menuLayout()
  local m = A.menu
  local n = #m.items
  local vis = math.min(n, A.menuRows())
  m.first = m.first or 1
  if m.sel < m.first then m.first = m.sel elseif m.sel > m.first + vis - 1 then m.first = m.sel - vis + 1 end
  m.first = math.max(1, math.min(m.first, n - vis + 1))
  local w = math.min(470, A.W - 12)
  local h = 34 + vis * 26 + (n > vis and 14 or 0)
  local x, y = floor((A.W - w) / 2), floor(((A.fullH or A.H) - h) / 2)
  return x, y, w, h, vis
end
-- screen y of item i (scrolling it into view), for tests
function A.menuItemY(i)
  A.menu.sel = i
  local _, y = A.menuLayout()
  return y + 28 + (i - A.menu.first) * 26 + (#A.menu.items > A.menuRows() and 7 or 0)
end

function A.drawMenu()
  local m = A.menu
  local lg = love.graphics
  local C = A.COL
  local x, y, w, h, vis = A.menuLayout()
  local scroll = #m.items > vis
  local FH = A.fullH or A.H
  lg.setColor(0, 0, 0, 0.45); lg.rectangle("fill", 0, 0, A.W, FH)
  -- the menu is modal: a click anywhere outside it closes it
  A.hits = {}
  A.hit(0, 0, A.W, FH, { click = function() A.menu = nil end, wheel = function() end })
  A.hit(x, y, w, h, { click = function() end, wheel = function(dy) A.menuDir(dy > 0 and "up" or "down") end })
  A.box(x, y, w, h, m.title, true)
  lg.setFont(A.font)
  local top = y + 28 + (scroll and 7 or 0)
  if scroll then
    lg.setColor(m.first > 1 and C.cursor or C.dim2)
    lg.polygon("fill", x + w / 2 - 6, y + 31, x + w / 2 + 6, y + 31, x + w / 2, y + 25)
    lg.setColor(m.first + vis - 1 < #m.items and C.cursor or C.dim2)
    lg.polygon("fill", x + w / 2 - 6, y + h - 9, x + w / 2 + 6, y + h - 9, x + w / 2, y + h - 3)
  end
  for i = m.first, m.first + vis - 1 do
    local it = m.items[i]
    local yy = top + (i - m.first) * 26
    A.hit(x + 6, yy - 2, w - (scroll and 34 or 12), 24, {
      hover = function() m.sel = i end,
      click = function(b) if b == 1 then m.sel = i; A.menuPress("a") end end,
      wheel = function(dy) A.menuDir(dy > 0 and "up" or "down") end,
    })
    if i == m.sel then
      lg.setColor(C.cur); lg.rectangle("fill", x + 6, yy - 2, w - 12, 24)
      lg.setColor(1, 0.30, 0.15, 0.6); lg.rectangle("line", x + 6.5, yy - 1.5, w - 13, 23)
    end
    lg.setColor(i == m.sel and { 1, 0.95, 0.55 } or (it.dim and C.dim or C.text))
    lg.print(it.label, x + 18, yy + 2)
  end
  if scroll then A.scrollBar(x + w - 22, top - 2, 14, vis * 26 - 2, #m.items, vis, m.first, function(first)
    m.first = first
    m.sel = math.max(first, math.min(first + vis - 1, m.sel))
  end) end
end

-- a scroll bar for any long list: track at x, y (w x h), n items, vis shown, first = the top one.
-- Click on the track jumps there, drag the thumb, wheel scrolls; set(first) moves the list.
-- Returns the thumb geometry (for tests).
function A.scrollBar(x, y, w, h, n, vis, first, set)
  if n <= vis then return end
  local lg = love.graphics
  local C = A.COL
  local th = math.max(22, h * vis / n)
  local span = n - vis
  local ty = y + (h - th) * (first - 1) / span
  lg.setColor(0.06, 0.03, 0.05); lg.rectangle("fill", x, y, w, h, 4, 4)
  lg.setColor(C.line[1], C.line[2], C.line[3], 0.7); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 4, 4)
  local hot = A.sbGrab and A.sbGrab.y0 == y
  lg.setColor(hot and C.cursor or { C.cursor[1], C.cursor[2], C.cursor[3], 0.75 })
  lg.rectangle("fill", x + 2, ty + 2, w - 4, th - 4, 3, 3)
  lg.setColor(1, 0.95, 0.55, 0.5)
  for k = -1, 1 do lg.line(x + 4, ty + th / 2 + k * 4, x + w - 4, ty + th / 2 + k * 4) end
  local function to(my, off)
    local f = (my - off - y) / math.max(1, h - th)
    set(math.max(1, math.min(span + 1, 1 + math.floor(f * span + 0.5))))
  end
  A.hit(x - 4, y, w + 8, h, {
    click = function(b, mx, my)
      if b ~= 1 then return end
      local off = (my >= ty and my <= ty + th) and (my - ty) or th / 2
      A.sbGrab = { off = off, y0 = y }
      to(my, off)
    end,
    drag = function(mx, my) if A.sbGrab then to(my, A.sbGrab.off) end end,
    up = function() A.sbGrab = nil end,
    wheel = function(dy) set(math.max(1, math.min(span + 1, first - dy * 3))) end,
  })
  return ty, th
end

A.clamp = clamp
return A
