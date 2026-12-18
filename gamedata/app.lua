-- app.lua : shared state and helpers for Dragon Synth
local Song = require("song")
local MS = require("multisample")

local A = {
  RATE = 22050, BUF = 512, W = 1024, H = 768,
  screen = "pattern",
  song = nil, engine = nil, fileName = nil, dirty = false,
  patIdx = 1, ordIdx = 1, row = 0, ch = 1, col = 1, ins = 1,
  last = { note = 48, vol = 48, fx = "J", fxp = 0x37 },
  held = {}, rep = {}, aUsed = false, aStamped = false, xUsed = true,
  follow = true, msg = "", msgT = 0, vu = {},
  settings = { swap = false, master = 45, rpb = 4, ip = "192.168.1.10" },
  autoT = 0, L = {}, R = {},
  sel = nil, undo = {}, redo = {}, gesture = 0, undoGesture = -1, editCount = 0,
  menu = nil,
  screens = {},
  SCREENS = { "pattern", "song", "instrument", "mixer", "sampler", "file" },
  TAB_NAMES = { pattern = "PATTERN", song = "SONG", instrument = "INSTR", mixer = "MIXER", sampler = "SAMPLER", file = "FILE" },
}

local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp

-- Scream Tracker 3 inspired palette: dark browns, amber and orange
A.COL = {
  bg = { 0.085, 0.055, 0.035 },    panel = { 0.155, 0.098, 0.060 }, panel2 = { 0.23, 0.145, 0.085 },
  bar = { 0.21, 0.125, 0.065 },    beat = { 0.135, 0.085, 0.050 },  play = { 0.42, 0.20, 0.05 },
  cur = { 0.32, 0.19, 0.10 },      cursor = { 1.00, 0.72, 0.26 },   sel = { 0.85, 0.40, 0.10, 0.28 },
  text = { 0.96, 0.87, 0.72 },     dim = { 0.56, 0.42, 0.30 },      dim2 = { 0.33, 0.23, 0.15 },
  note = { 1.00, 0.93, 0.80 },     ins = { 1.00, 0.64, 0.28 },      vol = { 0.88, 0.82, 0.45 },
  fx = { 1.00, 0.42, 0.18 },       prm = { 1.00, 0.60, 0.40 },
  accent = { 1.00, 0.47, 0.10 },   accent2 = { 0.80, 0.25, 0.06 },  green = { 1.00, 0.62, 0.18 },
  red = { 1.00, 0.28, 0.16 },      dark = { 0.07, 0.04, 0.02 },     line = { 0.45, 0.27, 0.13 },
  good = { 0.62, 0.85, 0.35 },
}

function A.say(s) A.msg = s; A.msgT = 4 end

-- Call before any change to the song: one undo step per button press
function A.edit()
  if A.undoGesture ~= A.gesture then
    A.undoGesture = A.gesture
    A.undo[#A.undo + 1] = { data = Song.serialize(A.song), pat = A.patIdx, row = A.row, ch = A.ch }
    if #A.undo > 60 then table.remove(A.undo, 1) end
    A.redo = {}
  end
  A.dirty = true
  A.editCount = A.editCount + 1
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
  A.redo[#A.redo + 1] = { data = Song.serialize(A.song), pat = A.patIdx, row = A.row, ch = A.ch }
  restore(snap)
  A.say("Undo (" .. #A.undo .. " left)")
end

function A.doRedo()
  local snap = table.remove(A.redo)
  if not snap then A.say("Nothing to redo"); return end
  A.undo[#A.undo + 1] = { data = Song.serialize(A.song), pat = A.patIdx, row = A.row, ch = A.ch }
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
    if it.wave == "sample" and it.sample then A.engine:getSample(it.sample); n = n + 1
    elseif it.wave == "multi" and it.multi then A.engine:getMulti(it.multi, it.preset); n = n + 1 end
  end
  return n
end

------------------------------------------------------------------ song helpers

function A.curPat() return Song.getPattern(A.song, A.patIdx) end
function A.curCell() return Song.getCell(A.curPat(), A.row, A.ch) end

function A.setSong(s, fileName)
  A.song = s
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

function A.loadSong(file)
  local data = love.filesystem.read("songs/" .. file)
  if not data then A.say("Could not read " .. file); return end
  local s, err = Song.deserialize(data)
  if not s then A.say("Load failed: " .. tostring(err)); return end
  A.setSong(s, file)
  A.say("Loaded " .. file)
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

function A.box(x, y, w, h, title, focus)
  local lg = love.graphics
  local C = A.COL
  lg.setColor(C.panel); lg.rectangle("fill", x, y, w, h)
  lg.setColor(focus and C.accent or C.line); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1)
  if title then
    lg.setColor(focus and C.accent or C.panel2); lg.rectangle("fill", x + 1, y + 1, w - 2, 20)
    lg.setFont(A.small); lg.setColor(focus and C.dark or C.dim)
    lg.print(title, x + 10, y + 4)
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
  elseif b == "b" or b == "x" or b == "menu" then
    A.menu = nil
  end
end

function A.menuDir(d)
  local m = A.menu
  local n = #m.items
  if d == "up" then m.sel = (m.sel - 2) % n + 1
  elseif d == "down" then m.sel = m.sel % n + 1 end
end

function A.drawMenu()
  local m = A.menu
  local lg = love.graphics
  local C = A.COL
  local w = 380
  local h = 34 + #m.items * 26
  local x, y = floor((A.W - w) / 2), floor((A.H - h) / 2)
  lg.setColor(0, 0, 0, 0.45); lg.rectangle("fill", 0, 0, A.W, A.H)
  A.box(x, y, w, h, m.title, true)
  lg.setFont(A.font)
  for i, it in ipairs(m.items) do
    local yy = y + 28 + (i - 1) * 26
    if i == m.sel then lg.setColor(C.cursor); lg.rectangle("fill", x + 6, yy - 2, w - 12, 24) end
    lg.setColor(i == m.sel and C.dark or (it.dim and C.dim or C.text))
    lg.print(it.label, x + 18, yy + 2)
  end
end

A.clamp = clamp
return A
