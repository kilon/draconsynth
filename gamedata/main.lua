-- DraconSynth
-- A Scream Tracker / Renoise style tracker for the TrimUI Brick (1024x768), LÖVE 11.5.
-- The same files run on the Brick (PortMaster) and on a Linux desktop (fixed 1024x768 window).

local Song   = require("song")
local Engine = require("engine")
local Wav    = require("wav")
local A      = require("app")
local Transport = require("transport")
local Widgets = require("widgets")   -- (W is the screen width here)

A.screens.pattern    = require("scr_pattern")
A.screens.song       = require("scr_song")
A.screens.instrument = require("scr_instr")
A.screens.mixer      = require("scr_mixer")
A.screens.sampler    = require("scr_sampler")
A.screens.file       = require("scr_file")

local RATE, BUF = A.RATE, A.BUF
local BW, BH = A.BASE_W, A.BASE_H     -- standard layout size (the Brick's screen)
local W, H = BW, BH                   -- current layout size: grows with wide or tall desktop windows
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
    -- screens with a menu of their own open it; the others go to the File screen
    local scr = A.screens[A.screen]
    if scr and scr.openMenu then scr.openMenu() else A.goScreen("file") end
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

-- keys are matched by position (scancode), so every keyboard layout works the same
function love.keypressed(key, scancode, isrepeat)
  scancode = scancode or key
  if A.ctrlDown() and (scancode == "0" or scancode == "kp0") then A.resetWindow(); return end
  if Transport.keypressed(key, scancode, isrepeat) then return end
  if isrepeat then return end
  local b = KEYMAP[scancode]
  if b then press(b) end
end
function love.keyreleased(key, scancode)
  scancode = scancode or key
  if Transport.keyreleased(key, scancode) then return end
  local b = KEYMAP[scancode]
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

------------------------------------------------------------------ mouse

local view = { ox = 0, oy = 0, sc = 1 }        -- where the 1024x768 canvas sits in the window
local mouse = { hit = nil, button = nil, rep = nil, x = 0, y = 0 }

local function toCanvas(x, y) return (x - view.ox) / view.sc, (y - view.oy) / view.sc end

function love.mousepressed(x, y, button, istouch, presses)
  A.mouseUsed = true
  local mx, my = toCanvas(x, y)
  mouse.x, mouse.y = mx, my
  A.gesture = A.gesture + 1                     -- one undo step per click (and its drag)
  local h = A.hitAt(mx, my)
  mouse.hit, mouse.button = h, button
  mouse.rep = h and h.repeatFn and 0.35 or nil
  if h and h.click then h.click(button, mx - h.bx, my - h.by, (presses or 1) >= 2) end
end

function love.mousereleased(x, y, button)
  local mx, my = toCanvas(x, y)
  local h = mouse.hit
  if h and button == mouse.button then
    mouse.hit, mouse.rep = nil, nil
    if h.up then h.up(mx - h.bx, my - h.by) end
  end
end

function love.mousemoved(x, y)
  A.mouseUsed = true
  local mx, my = toCanvas(x, y)
  mouse.x, mouse.y = mx, my
  A.tip = nil
  local h = mouse.hit
  if h then
    if h.drag then h.drag(mx - h.bx, my - h.by) end
  else
    local over = A.hitAt(mx, my)
    if over and over.hover then over.hover(mx - over.bx, my - over.by) end
  end
end

function love.wheelmoved(dx, dy)
  if dy == 0 then return end
  A.mouseUsed = true
  A.gesture = A.gesture + 1
  local h = A.hitAt(mouse.x, mouse.y)
  if h and h.wheel then h.wheel(dy > 0 and 1 or -1, mouse.x - h.bx, mouse.y - h.by) end
end

------------------------------------------------------------------ LÖVE

local canvas

-- Fonts and the screen canvas are made for the current window scale: layout stays in 1024x768 units,
-- but text and graphics are rasterised at the real window size (dpiscale), so they stay sharp.
function A.makeGraphics(sc)
  A.uiScale = sc
  local function font(file, size) return lg.newFont(file, size, "normal", sc) end
  A.font = font("DejaVuSansMono-Bold.ttf", 14)
  A.small = font("DejaVuSansMono-Bold.ttf", 12)
  A.big = font("DejaVuSansMono-Bold.ttf", 22)
  -- blackletter font (Pirata One, SIL OFL) for titles, tabs and big buttons, like the logo
  local okG, g = pcall(font, "PirataOne-Regular.ttf", 21)
  if okG and g then
    A.goth = g
    A.gothSmall = font("PirataOne-Regular.ttf", 17)
  end
  canvas = lg.newCanvas(W, H, { dpiscale = sc })
  A.canvasW, A.canvasH = W, H
  Widgets.setScale(sc)
end

local DESKTOP = os.getenv("DRAGONSYNTH_FULLSCREEN") ~= "1"

-- back to the standard 1024x768 window (100%)
function A.resetWindow()
  if not DESKTOP then return end
  if love.window.getFullscreen and love.window.getFullscreen() then love.window.setFullscreen(false) end
  love.window.updateMode(BW, BH)
  A.say("Window reset to 1024 x 768 (100%)")
end

function love.load()
  if os.getenv("DRAGONSYNTH_FULLSCREEN") == "1" then pcall(love.window.setFullscreen, true) end
  if love.mouse then pcall(love.mouse.setVisible, os.getenv("DRAGONSYNTH_FULLSCREEN") ~= "1") end
  A.makeGraphics(1)
  A.CW = A.font:getWidth("0")
  A.LH = 18
  local okD, dimg = pcall(lg.newImage, "dragon.png")
  if okD then A.dragon = dimg; dimg:setFilter("linear", "linear") end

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

  -- start with the first demo song (an empty song if the demos are missing)
  local demos = A.listDemos()
  if not (demos[1] and A.loadDemo(demos[1])) then A.newSong() end
  if A.floppy then A.floppy:stop() end
  A.say("Welcome to DraconSynth - START plays the demo, SELECT switches screens, FILE has 36 demo songs")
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

  -- holding the mouse on a "<" / ">" button repeats it
  if mouse.hit and mouse.rep then
    mouse.rep = mouse.rep - dt
    if mouse.rep <= 0 then mouse.rep = 0.06; mouse.hit.repeatFn() end
  end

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

local function hdrImage(name)
  local ok, img = pcall(lg.newImage, name)
  if ok then img:setFilter("linear", "linear"); return img end
end

-- header: title band (dragons in the corners, DraconSynth in the middle, song position on the left,
-- scope on the right), then the tab row with the transport, then a gold frame bar
local function drawHeader()
  local s, e = A.song, A.engine
  local HH = A.HEAD_H
  lg.setColor(C.bg); lg.rectangle("fill", 0, 0, W, HH)
  -- a faint ember glow behind the title
  for i = 0, 7 do
    lg.setColor(0.30, 0.05, 0.02, 0.05); lg.ellipse("fill", W / 2, 34, 200 - i * 18, 34 - i * 3)
  end
  A.hdr = A.hdr or { l = hdrImage("hdr_dragon_l.png"), r = hdrImage("hdr_dragon_r.png"), t = hdrImage("hdr_title.png") }
  local hd = A.hdr
  lg.setColor(1, 1, 1)
  local dw = hd.l and floor(hd.l:getWidth() / 2) or 0
  if hd.l then lg.draw(hd.l, 0, 0, 0, 0.5, 0.5) end
  if hd.r then lg.draw(hd.r, W - dw, 0, 0, 0.5, 0.5) end
  local tw = hd.t and floor(hd.t:getWidth() / 2) or A.big:getWidth("DraconSynth")
  local tx = floor(W / 2 - tw / 2)
  if hd.t then lg.draw(hd.t, tx, 2, 0, 0.5, 0.5)
  else Widgets.fireText("DraconSynth", tx, 14, A.goth or A.big) end

  -- song position, left of the title
  local gx, gw = dw + 4, tx - dw - 10
  lg.setFont(A.small)
  local function fit(t) while #t > 1 and A.small:getWidth(t) > gw do t = t:sub(1, -2) end return t end
  local fname = (A.fileName or "unsaved"):gsub("%.dsy$", "")
  lg.setColor(C.dim); lg.print(fit(fname .. (A.dirty and " *" or "")), gx, 5)
  lg.setColor(A.record and C.red or C.text)
  lg.print(fit(string.format("PAT %02d ORD %02d/%02d", A.patIdx - 1, A.ordIdx - 1, #s.order)), gx, 20)
  lg.print(fit(string.format("BPM %d/%d STEP %d", e.playing and e.bpm or s.bpm, e.playing and e.speed or s.speed, s.step)), gx, 35)
  lg.print(fit(string.format("OCT %d INS %02d", A.octave, A.ins)), gx, 50)

  -- oscilloscope, right of the title; it doubles as a transport button
  local sx, sy, sw, sh = tx + tw + 8, 6, W - dw - 12 - (tx + tw + 8), 56
  A.hit(sx, sy, sw, sh, { click = function(b)
    if b == 1 then A.toggleSong() elseif b == 2 then A.togglePattern() end
  end })
  Widgets.miniScope(sx, sy, sw, sh, A.L, A.R, BUF, e.playing and (e.mode == "song" and "> SONG" or "> PATT")
    or (A.mouseUsed and "click: play" or nil))

  -- tab row
  local ty = 69
  local tabW = 80
  local x = 8
  lg.setFont(A.font)
  for _, name in ipairs(A.SCREENS) do
    A.hit(x, ty, tabW, 22, { click = function(b) if b == 1 then A.goScreen(name) end end,
      wheel = function(dy) A.nextScreen(-dy) end })
    Widgets.tab(x, ty, tabW, 22, A.TAB_NAMES[name], A.screen == name)
    x = x + tabW + 4
  end
  -- transport, then the instrument name
  Transport.draw(x + 6, ty)
  local ix = x + 6 + Transport.WIDTH + 8
  local room = W - ix - (DESKTOP and 44 or 8)
  local name = string.format("%02d %s", A.ins, s.instruments[A.ins].name)
  Widgets.valueBox(ix, ty, room, 22, "INS", name)
  -- window size reset button (desktop only)
  if DESKTOP then
    local bx, by = W - 36, ty
    local scaled = math.abs((A.uiScale or 1) - 1) > 0.004 or W ~= BW or (H ~= BH)
    Widgets.tab(bx, by, 28, 22, "1:1", scaled, true)
    A.hit(bx, by, 28, 22, {
      hover = function() A.tip = string.format("Reset the window to 1024 x 768 (now %d%%, layout %d x %d)   Ctrl+0",
        floor((A.uiScale or 1) * 100 + 0.5), W, H) end,
      click = function(b) if b == 1 then A.resetWindow() end end,
    })
  end
  Widgets.frameBar(0, W, HH - 5, 5)
  Widgets.knot(3, HH - 3, 5); Widgets.knot(W - 3, HH - 3, 5)
end

local function drawFooter()
  local sc = A.screens[A.screen]
  local FH = A.FOOT_H
  lg.setColor(C.bg); lg.rectangle("fill", 0, H - FH, W, FH)
  Widgets.frameBar(0, W, H - FH, 4)
  Widgets.knot(3, H - FH + 2, 5); Widgets.knot(W - 3, H - FH + 2, 5)
  lg.setFont(A.small)
  local line1 = sc.help[1]
  local status = sc.status and sc.status()
  if A.tip then lg.setColor(C.cursor); line1 = A.tip
  elseif A.msgT > 0 then lg.setColor(C.cursor); line1 = A.msg
  elseif status then lg.setColor(C.fx); line1 = status
  else lg.setColor(C.label) end
  lg.print(line1, 10, H - FH + 5)
  lg.setColor(C.dim)
  -- screens with more help than fits: the second line rotates every 5 seconds
  local nh = #sc.help
  local line2 = sc.help[nh > 2 and (2 + floor(love.timer.getTime() / 5) % (nh - 1)) or 2]
  if A.mouseUsed and sc.mouseHelp and floor(love.timer.getTime() / 5) % 2 == 0 then line2 = sc.mouseHelp end
  if A.record and A.screen == "pattern" then
    lg.setColor(C.red)
    line2 = string.format("RECORD  oct %d   Z-M, Q-P rows: notes   1/Caps: note off   Del: clear   - =: octave   Shift+arrows: select   `: off", A.octave)
  end
  lg.print(line2, 10, H - FH + 19)
end

-- gold frame bars down both sides of the window, between the header and the footer
local function drawSides()
  Widgets.frameBarV(0, A.HEAD_H - 2, H - A.FOOT_H + 2, 3)
  Widgets.frameBarV(W - 3, A.HEAD_H - 2, H - A.FOOT_H + 2, 3)
end

local function drawExport()
  local x = A.export
  lg.setColor(0, 0, 0, 0.7); lg.rectangle("fill", 0, 0, W, H)
  A.hits = {}
  A.hit(0, 0, W, H, { click = function() end, wheel = function() end })
  A.hit(262, 300, 500, 150, { click = function(b) if b == 1 then finishExport(true) end end })
  A.box(262, 300, 500, 150, "EXPORT", true)
  lg.setFont(A.font); lg.setColor(C.text); lg.print("Exporting " .. x.rel, 282, 330)
  local done = x.frames / RATE
  local frac = min(1, done / max(1, x.total))
  lg.setColor(C.dark); lg.rectangle("fill", 282, 365, 460, 20)
  lg.setColor(C.accent); lg.rectangle("fill", 282, 365, 460 * frac, 20)
  lg.setColor(C.dim)
  lg.print(string.format("%d:%02d rendered      B (or click): cancel", floor(done / 60), floor(done) % 60), 282, 400)
end

function love.draw()
  local ww, wh = lg.getDimensions()
  -- the scale follows the narrower side; the layout grows to fill the rest, so there are no black bars
  local sc = max(0.25, min(ww / BW, wh / BH))
  W, H = max(BW, floor(ww / sc + 0.001)), max(BH, floor(wh / sc + 0.001))
  -- screens see a layout height without the taller header (A.SCREEN_DH) and are drawn moved down
  A.W, A.H, A.fullH = W, H - A.SCREEN_DH, H
  if math.abs(sc - (A.uiScale or 1)) > 0.004 or A.canvasW ~= W or A.canvasH ~= H then A.makeGraphics(sc) end
  A.hits = {}
  lg.setCanvas(canvas)
  lg.clear(C.bg)
  A.shift(0, A.SCREEN_DY)
  A.screens[A.screen].draw()
  A.unshift()
  drawSides()
  drawHeader()
  drawFooter()
  if A.menu then A.drawMenu() end
  if A.export then drawExport() end
  lg.setCanvas()
  lg.clear(0, 0, 0)
  view.ox, view.oy, view.sc = floor((ww - W * sc) / 2), floor((wh - H * sc) / 2), sc
  lg.setColor(1, 1, 1)
  lg.draw(canvas, view.ox, view.oy, 0, sc, sc)
end

function love.quit()
  A.saveSettings()
  if A.dirty and A.song then A.writeFile("songs/_autosave.dsy", Song.serialize(A.song)) end
  return false
end
