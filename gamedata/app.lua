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

-- the 12 demo songs that come with DraconSynth (gamedata/demos, read-only)
function A.listDemos()
  return A.listFiles("demos", { dsy = true }, 1)
end
function A.demoTitle(f) return (f:gsub("%.dsy$", "")) end

function A.loadDemo(file)
  local data = love.filesystem.read("demos/" .. file)
  local s = data and Song.deserialize(data)
  if not s then A.say("Could not read demo " .. file); return false end
  A.setSong(s, nil)
  A.playFloppy()
  A.say(string.format("Demo: %s  (%d:%02d)  START plays it - Save keeps your own copy", s.name,
    math.floor(A.songSeconds() / 60), math.floor(A.songSeconds()) % 60))
  return true
end

-- a new song starts with a kit of factory presets on instruments 1-12
A.NEW_KIT = { "Kick", "Snare", "Closed Hat", "Open Hat", "Clap", "Sub Bass", "Saw Bass", "Warm Pad", "E.Piano",
  "Saw Lead", "Saw Pluck", "Strings" }
function A.newSong()
  local Presets = require("presets")
  local s = Song.new()
  for i = 1, Song.MAX_INS do s.instruments[i] = Song.newInstrument("square", "Empty") end
  for i, name in ipairs(A.NEW_KIT) do s.instruments[i] = Presets.make(Presets.find(name)) end
  A.setSong(s, nil)
  A.say("New song: instruments 1-12 are factory presets (MENU on the INSTR screen for all 120)")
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
  Wd.panel(x, y, w, h, nil)
  lg.setColor(focus and C.accent or C.line); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 4, 4)
  if title then
    local t = title
    if A.gothSmall then
      -- keep the menu title on one line
      t = Wd.titleCase(title)
      while #t > 1 and A.gothSmall:getWidth(t) > w - 30 do t = t:sub(1, -2) end
      Wd.fireText(t, x + 12, y + 1, A.gothSmall)
    else
      lg.setFont(A.small); lg.setColor(focus and C.accent or C.dim); lg.print(title, x + 10, y + 4)
    end
  end
end

------------------------------------------------------------------ mouse
-- Screens register clickable regions while they draw: A.hit(x, y, w, h, handlers).
-- handlers: click(button, mx, my, double)  wheel(dy, mx, my)  drag(mx, my)  up(mx, my)
-- button is 1 (left), 2 (right) or 3 (middle). The region drawn last wins.
A.hits = {}
A.mouseUsed = false   -- becomes true at the first mouse action: mouse-only hints are drawn from then on

function A.hit(x, y, w, h, t)
  t.x, t.y, t.w, t.h = x + (A.hitDX or 0), y + (A.hitDY or 0), w, h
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

-- long menus scroll: at most MENU_ROWS items show, the window follows the selection
local MENU_ROWS = 24
function A.menuLayout()
  local m = A.menu
  local n = #m.items
  local vis = math.min(n, MENU_ROWS)
  m.first = m.first or 1
  if m.sel < m.first then m.first = m.sel elseif m.sel > m.first + vis - 1 then m.first = m.sel - vis + 1 end
  m.first = math.max(1, math.min(m.first, n - vis + 1))
  local w = 470
  local h = 34 + vis * 26 + (n > vis and 14 or 0)
  local x, y = floor((A.W - w) / 2), floor((A.H - h) / 2)
  return x, y, w, h, vis
end
-- screen y of item i (scrolling it into view), for tests
function A.menuItemY(i)
  A.menu.sel = i
  local _, y = A.menuLayout()
  return y + 28 + (i - A.menu.first) * 26 + (#A.menu.items > MENU_ROWS and 7 or 0)
end

function A.drawMenu()
  local m = A.menu
  local lg = love.graphics
  local C = A.COL
  local x, y, w, h, vis = A.menuLayout()
  local scroll = #m.items > vis
  lg.setColor(0, 0, 0, 0.45); lg.rectangle("fill", 0, 0, A.W, A.H)
  -- the menu is modal: a click anywhere outside it closes it
  A.hits = {}
  A.hit(0, 0, A.W, A.H, { click = function() A.menu = nil end, wheel = function() end })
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
    A.hit(x + 6, yy - 2, w - 12, 24, {
      hover = function() m.sel = i end,
      click = function(b) if b == 1 then m.sel = i; A.menuPress("a") end end,
      wheel = function(dy) A.menuDir(dy > 0 and "up" or "down") end,
    })
    if i == m.sel then lg.setColor(C.cursor); lg.rectangle("fill", x + 6, yy - 2, w - 12, 24) end
    lg.setColor(i == m.sel and C.dark or (it.dim and C.dim or C.text))
    lg.print(it.label, x + 18, yy + 2)
  end
end

A.clamp = clamp
return A
