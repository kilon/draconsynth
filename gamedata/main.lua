-- Dragon Synth (Dragon Synthesizer)
-- A Scream Tracker / Renoise style tracker for the TrimUI Brick (1024x768), LÖVE 11.5.
-- The same files run on the Brick (PortMaster) and on a Linux desktop (fixed 1024x768 window).

local Song   = require("song")
local Engine = require("engine")
local Wav    = require("wav")
local A      = require("app")

A.screens.pattern    = require("scr_pattern")
A.screens.song       = require("scr_song")
A.screens.instrument = require("scr_instr")
A.screens.mixer      = require("scr_mixer")
A.screens.sampler    = require("scr_sampler")
A.screens.file       = require("scr_file")

local RATE, BUF, W, H = A.RATE, A.BUF, A.W, A.H
local NUM_CH = Song.NUM_CH
local clamp = Song.clamp
local floor, min, max = math.floor, math.min, math.max
local lg = love.graphics
local C = A.COL

------------------------------------------------------------------ settings

function A.saveSettings()
  local s = A.settings
  love.filesystem.write("settings.txt", string.format("swap=%d\nmaster=%d\nrpb=%d\nip=%s\n",
    s.swap and 1 or 0, s.master, s.rpb, s.ip))
end

local function loadSettings()
  local data = love.filesystem.read("settings.txt")
  if not data then return end
  local s = A.settings
  local v = data:match("swap=(%d+)"); if v then s.swap = v == "1" end
  v = data:match("master=(%d+)"); if v then s.master = clamp(v, 5, 100, 45) end
  v = data:match("rpb=(%d+)"); if v then s.rpb = clamp(v, 2, 16, 4) end
  v = data:match("ip=([%d%.]+)"); if v then s.ip = v end
end

------------------------------------------------------------------ audio out

local function fillAudio()
  local src = A.source
  local L, R = A.L, A.R
  local guard = 0
  while src:getFreeBufferCount() > 0 and guard < 8 do
    A.engine:mix(L, R, BUF)
    if A.ptr then
      local p = A.ptr
      for i = 0, BUF - 1 do
        p[2 * i] = L[i + 1] * 32767
        p[2 * i + 1] = R[i + 1] * 32767
      end
    else
      local sd = A.sd
      for i = 1, BUF do
        sd:setSample(i - 1, 1, L[i])
        sd:setSample(i - 1, 2, R[i])
      end
    end
    src:queue(A.sd)
    guard = guard + 1
  end
  if not src:isPlaying() then src:play() end
end

------------------------------------------------------------------ WAV export

function A.startExport()
  A.engine:stop(true)
  local base = (A.fileName or "untitled"):gsub("%.%w+$", "")
  local rel = "exports/" .. base .. ".wav"
  local out = A.openWrite(rel)
  if not out then A.say("Cannot write " .. rel); return end
  out.write(Wav.header(RATE, 0))
  local e = Engine.new(A.song, RATE)
  e.loadSample, e.loadMulti = A.engine.loadSample, A.engine.loadMulti
  e.sampleCache, e.multiCache = A.engine.sampleCache, A.engine.multiCache
  e.master = A.engine.master
  e.mute, e.solo = A.engine.mute, A.engine.solo
  e:play("song", 1)
  A.export = { e = e, out = out, frames = 0, tail = nil, rel = rel, L = {}, R = {}, total = A.songSeconds() }
end

local function finishExport(cancelled)
  local x = A.export
  x.out.rewind()
  x.out.write(Wav.header(RATE, x.frames))
  x.out.close()
  A.export = nil
  if cancelled then A.say("Export cancelled (partial file kept: " .. x.rel .. ")")
  else A.say(string.format("Exported %s  (%d:%02d)", x.rel, floor(x.frames / RATE / 60), floor(x.frames / RATE) % 60)) end
end

local function stepExport()
  local x = A.export
  local t0 = love.timer.getTime()
  while love.timer.getTime() - t0 < 0.03 do
    x.e:mix(x.L, x.R, 2048)
    x.out.write(Wav.encode(x.L, x.R, 2048))
    x.frames = x.frames + 2048
    if x.e.looped and not x.tail then x.tail = x.frames; x.e.playing = false end
    if (x.tail and x.frames - x.tail > RATE * 3) or x.frames > RATE * 900 then
      finishExport(false)
      return
    end
  end
end

------------------------------------------------------------------ input

local KEYMAP = {
  up = "up", down = "down", left = "left", right = "right",
  x = "a", z = "b", s = "x", a = "y", q = "l1", w = "r1", ["1"] = "l2", ["2"] = "r2",
  ["return"] = "start", rshift = "select", backspace = "select", tab = "select", escape = "menu",
}
local PADMAP = {
  dpup = "up", dpdown = "down", dpleft = "left", dpright = "right",
  a = "a", b = "b", x = "x", y = "y", leftshoulder = "l1", rightshoulder = "r1",
  back = "select", start = "start", guide = "menu",
}
local SWAP = { a = "b", b = "a", x = "y", y = "x" }
local DIRS = { up = true, down = true, left = true, right = true }

local function dispatch(kind, btn)
  local sc = A.screens[A.screen]
  if sc[kind] then sc[kind](btn) end
end

local function press(btn)
  if A.held[btn] then return end
  A.held[btn] = true
  A.gesture = A.gesture + 1
  if A.export then
    if btn == "b" then finishExport(true) end
    return
  end
  if A.menu then
    if DIRS[btn] then A.rep[btn] = 0.28; A.menuDir(btn) else A.menuPress(btn) end
    A.menuEat = true
    return
  end
  if DIRS[btn] then
    A.rep[btn] = 0.28
    dispatch("dir", btn)
    return
  end
  if btn == "select" then
    if A.held.x then A.xUsed = true end
    A.nextScreen(A.held.x and -1 or 1)
    return
  end
  if btn == "menu" then
    if A.screen == "pattern" then A.screens.pattern.openMenu() else A.goScreen("file") end
    return
  end
  dispatch("press", btn)
end

local function release(btn)
  if not A.held[btn] then return end
  A.held[btn] = nil
  A.rep[btn] = nil
  if A.menuEat then
    -- buttons used inside a menu must not also act on the screen below
    if not next(A.held) then A.menuEat = false end
    return
  end
  if not DIRS[btn] and not A.export and not A.menu then dispatch("release", btn) end
end

local function padName(button)
  local b = PADMAP[button]
  if b and A.settings.swap and SWAP[b] then b = SWAP[b] end
  return b
end

function love.keypressed(key, scancode, isrepeat)
  if isrepeat then return end
  local b = KEYMAP[key]
  if b then press(b) end
end
function love.keyreleased(key)
  local b = KEYMAP[key]
  if b then release(b) end
end
function love.gamepadpressed(joy, button)
  local b = padName(button)
  if b then press(b) end
end
function love.gamepadreleased(joy, button)
  local b = padName(button)
  if b then release(b) end
end
function love.gamepadaxis(joy, axis, value)
  local b = (axis == "triggerleft" and "l2") or (axis == "triggerright" and "r2") or nil
  if not b then return end
  if value > 0.5 then press(b) elseif value < 0.3 then release(b) end
end

------------------------------------------------------------------ LÖVE

local canvas

function love.load()
  if os.getenv("DRAGONSYNTH_FULLSCREEN") == "1" then pcall(love.window.setFullscreen, true) end
  if love.mouse then pcall(love.mouse.setVisible, os.getenv("DRAGONSYNTH_FULLSCREEN") ~= "1") end
  A.font = lg.newFont("DejaVuSansMono.ttf", 14)
  A.small = lg.newFont("DejaVuSansMono.ttf", 12)
  A.big = lg.newFont("DejaVuSansMono-Bold.ttf", 22)
  A.CW = A.font:getWidth("0")
  A.LH = 18
  canvas = lg.newCanvas(W, H)
  local ok, img = pcall(lg.newImage, "dragon.png")
  if ok then A.dragon = img; img:setFilter("linear", "linear") end

  A.initPaths()
  loadSettings()

  A.engine = Engine.new(Song.new(), RATE)
  A.engine.loadSample = A.loadSampleFile
  A.engine.loadMulti = A.loadMulti
  A.engine.master = A.settings.master / 100
  A.source = love.audio.newQueueableSource(RATE, 16, 2, 4)
  A.sd = love.sound.newSoundData(BUF, RATE, 16, 2)
  if A.ffi and A.sd.getFFIPointer then
    local ok2, p = pcall(function() return A.ffi.cast("int16_t*", A.sd:getFFIPointer()) end)
    if ok2 then A.ptr = p end
  end

  A.setSong(Song.demo(), nil)
  A.say("Welcome to Dragon Synth - START plays the demo, SELECT switches screens, tap X for the block menu")
end

function love.update(dt)
  for d in pairs(DIRS) do
    if A.held[d] and A.rep[d] and not A.export then
      A.rep[d] = A.rep[d] - dt
      if A.rep[d] <= 0 then
        A.rep[d] = 0.05
        if A.menu then A.menuDir(d) else dispatch("dir", d) end
      end
    end
  end

  local e = A.engine
  if e.playing and A.follow then
    A.row = e.curRow or A.row
    if e.mode == "song" then
      A.patIdx = e.curPat or A.patIdx
      A.ordIdx = e.curOrd or A.ordIdx
    end
    A.row = min(A.row, A.curPat().rows - 1)
  end

  for c = 1, NUM_CH do
    local l = (e.voices[c].level or 0) * 2.2
    A.vu[c] = max(l, (A.vu[c] or 0) * (1 - min(1, dt * 6)))
  end

  if A.msgT > 0 then A.msgT = A.msgT - dt end

  if A.dirty then
    A.autoT = A.autoT + dt
    if A.autoT > 90 then
      A.autoT = 0
      A.writeFile("songs/_autosave.dsy", Song.serialize(A.song))
    end
  end

  A.screens.sampler.update(dt)

  if A.export then stepExport() else fillAudio() end
end

local function drawHeader()
  local s, e = A.song, A.engine
  -- warm gradient band
  for i = 0, 63 do
    local t = i / 63
    lg.setColor(0.20 - 0.08 * t, 0.10 - 0.04 * t, 0.05 - 0.02 * t)
    lg.rectangle("fill", 0, i, W, 1)
  end
  lg.setColor(C.accent2); lg.rectangle("fill", 0, 63, W, 2)
  if A.dragon then
    lg.setColor(1, 1, 1)
    local sc = 62 / A.dragon:getHeight()
    lg.draw(A.dragon, 4, 1, 0, sc, sc)
  end
  lg.setFont(A.big)
  lg.setColor(0.25, 0.05, 0.0); lg.print("DRAGON SYNTH", 77, 7)
  lg.setColor(C.accent); lg.print("DRAGON SYNTH", 76, 6)
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.print((A.fileName or "unsaved song") .. (A.dirty and " *" or ""), 78, 38)

  local tx = 262
  for _, name in ipairs(A.SCREENS) do
    local active = A.screen == name
    lg.setColor(active and C.accent or C.panel2)
    lg.rectangle("fill", tx, 6, 86, 22)
    lg.setColor(active and C.dark or C.dim)
    local label = A.TAB_NAMES[name]
    lg.print(label, tx + 43 - A.small:getWidth(label) / 2, 10)
    tx = tx + 90
  end

  local info = string.format("PAT %02d  ORD %02d/%02d  BPM %d/%d  STEP %d  INS %02d %s",
    A.patIdx - 1, A.ordIdx - 1, #s.order, e.playing and e.bpm or s.bpm, e.playing and e.speed or s.speed,
    s.step, A.ins, s.instruments[A.ins].name)
  lg.setFont(A.font); lg.setColor(C.text); lg.print(info, 262, 38)

  -- oscilloscope
  local sx, sy, sw, sh = W - 186, 6, 178, 52
  lg.setColor(C.dark); lg.rectangle("fill", sx, sy, sw, sh)
  lg.setColor(C.line); lg.rectangle("line", sx + 0.5, sy + 0.5, sw - 1, sh - 1)
  local L, R = A.L, A.R
  if #L >= BUF then
    local pts = {}
    for k = 0, sw - 1 do
      local i = floor(k / sw * (BUF - 1)) + 1
      pts[#pts + 1] = sx + k
      pts[#pts + 1] = sy + sh / 2 - (L[i] + R[i]) * 0.5 * sh * 0.45
    end
    lg.setColor(C.cursor); lg.line(pts)
  end
  lg.setFont(A.small)
  if e.playing then
    lg.setColor(C.cursor); lg.print(e.mode == "song" and "> SONG" or "> PATT", sx + 4, sy + 38)
  end
end

local function drawFooter()
  local sc = A.screens[A.screen]
  lg.setColor(C.panel); lg.rectangle("fill", 0, H - 44, W, 44)
  lg.setColor(C.accent2); lg.rectangle("fill", 0, H - 44, W, 1)
  lg.setFont(A.small)
  local line1 = sc.help[1]
  local status = sc.status and sc.status()
  if A.msgT > 0 then lg.setColor(C.cursor); line1 = A.msg
  elseif status then lg.setColor(C.fx); line1 = status
  else lg.setColor(C.dim) end
  lg.print(line1, 10, H - 40)
  lg.setColor(C.dim)
  lg.print(sc.help[2], 10, H - 21)
end

local function drawExport()
  local x = A.export
  lg.setColor(0, 0, 0, 0.7); lg.rectangle("fill", 0, 0, W, H)
  A.box(262, 300, 500, 150, "EXPORT", true)
  lg.setFont(A.font); lg.setColor(C.text); lg.print("Exporting " .. x.rel, 282, 330)
  local done = x.frames / RATE
  local frac = min(1, done / max(1, x.total))
  lg.setColor(C.dark); lg.rectangle("fill", 282, 365, 460, 20)
  lg.setColor(C.accent); lg.rectangle("fill", 282, 365, 460 * frac, 20)
  lg.setColor(C.dim)
  lg.print(string.format("%d:%02d rendered      B: cancel", floor(done / 60), floor(done) % 60), 282, 400)
end

function love.draw()
  lg.setCanvas(canvas)
  lg.clear(C.bg)
  A.screens[A.screen].draw()
  drawHeader()
  drawFooter()
  if A.menu then A.drawMenu() end
  if A.export then drawExport() end
  lg.setCanvas()
  lg.clear(0, 0, 0)
  local ww, wh = lg.getDimensions()
  local sc = min(ww / W, wh / H)
  lg.setColor(1, 1, 1)
  lg.draw(canvas, floor((ww - W * sc) / 2), floor((wh - H * sc) / 2), 0, sc, sc)
end

function love.quit()
  A.saveSettings()
  if A.dirty and A.song then A.writeFile("songs/_autosave.dsy", Song.serialize(A.song)) end
  return false
end
