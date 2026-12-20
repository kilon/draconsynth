-- DraconSynth
-- A Scream Tracker / Renoise style tracker for the TrimUI Brick (1024x768), LÖVE 11.5.
-- The same files run on the Brick (PortMaster) and on a Linux desktop (fixed 1024x768 window).

local Song   = require("song")
local Engine = require("engine")
local Wav    = require("wav")
local A      = require("app")
local Transport = require("transport")
local Widgets = require("widgets")   -- (W is the screen width here)
local Big = require("big")           -- the Brick layout (2x)

-- the screens are loaded in love.load, behind the loading screen (scr_instr brings the ~1000 factory presets)
local SCREEN_MODULES = { { "pattern", "scr_pattern" }, { "song", "scr_song" }, { "instrument", "scr_instr" },
  { "mixer", "scr_mixer" }, { "sampler", "scr_sampler" }, { "file", "scr_file" }, { "monitor", "scr_monitor" } }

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
  love.filesystem.write("settings.txt", string.format("swap=%d\nmaster=%d\nrpb=%d\nip=%s\nbig=%d\nmono=%d\n",
    s.swap and 1 or 0, s.master, s.rpb, s.ip, A.bigUI and 1 or 0, s.mono and 1 or 0))
end

local function loadSettings()
  local data = love.filesystem.read("settings.txt")
  if not data then return end
  local s = A.settings
  local v = data:match("swap=(%d+)"); if v then s.swap = v == "1" end
  v = data:match("master=(%d+)"); if v then s.master = clamp(v, 5, 100, 45) end
  v = data:match("rpb=(%d+)"); if v then s.rpb = clamp(v, 2, 16, 4) end
  v = data:match("ip=([%d%.]+)"); if v then s.ip = v end
  v = data:match("big=(%d+)"); if v then A.bigUI = v == "1" end
  v = data:match("mono=(%d+)"); if v then s.mono = v == "1" end
end

------------------------------------------------------------------ audio out

-- CPU meter: the time the engine takes to mix a buffer against the time the buffer plays for
-- (100% = the audio only just keeps up). A.cpu = average of the last half second, A.cpuPeak = slowest buffer.
A.cpu, A.cpuPeak = 0, 0
local cpuSum, cpuAudio, cpuMax = 0, 0, 0
local function cpuMeasure(dt)
  local bufT = BUF / RATE
  cpuSum, cpuAudio = cpuSum + dt, cpuAudio + bufT
  if dt / bufT > cpuMax then cpuMax = dt / bufT end
  if cpuAudio >= 0.5 then
    A.cpu, A.cpuPeak = cpuSum / cpuAudio, cpuMax
    cpuSum, cpuAudio, cpuMax = 0, 0, 0
    A.cpuGuard()
  end
end
A.cpuMeasure = cpuMeasure

-- CPU guard: above 85% the engine thins the sound (Engine:setLoad: fewer layer voices, shorter effect tails);
-- after 4 s below 50% it steps back
A.cpuCalm = 0
function A.cpuGuard()
  local e = A.engine
  if not (e and e.setLoad) then return end
  local lv = e.load or 0
  if A.cpu > 0.85 then
    A.cpuCalm = 0
    if lv < 2 then e:setLoad(lv + 1); A.say("CPU overload: fewer layers and shorter effect tails") end
  elseif A.cpu < 0.5 and lv > 0 then
    A.cpuCalm = A.cpuCalm + 1
    if A.cpuCalm >= 8 then A.cpuCalm = 0; e:setLoad(lv - 1) end
  else
    A.cpuCalm = 0
  end
end
function A.cpuReset() A.cpu, A.cpuPeak = 0, 0; cpuSum, cpuAudio, cpuMax = 0, 0, 0 end

-- The source has AUDIO_SLOTS buffers; normally AUDIO_AHEAD are kept queued (short latency). Before a known slow
-- step (an undo, a song snapshot) A.audioCushion fills every slot, so the sound lasts ~190 ms without frames.
local AUDIO_SLOTS, AUDIO_AHEAD = 8, 4
local fillAudio
function A.audioCushion()
  if A.source and not A.export and fillAudio then fillAudio(AUDIO_SLOTS) end
end

-- MONO output (master strip): both channels get (L + R) / 2 (a WAV export stays stereo)
function A.monoOut(p, n)
  if p then
    for i = 0, n - 1 do
      local m = (p[2 * i] + p[2 * i + 1]) / 2
      m = m >= 0 and math.floor(m) or math.ceil(m)
      p[2 * i], p[2 * i + 1] = m, m
    end
  else
    local sd = A.sd
    for i = 0, n - 1 do
      local m = (sd:getSample(i, 1) + sd:getSample(i, 2)) / 2
      sd:setSample(i, 1, m); sd:setSample(i, 2, m)
    end
  end
end

function fillAudio(ahead)
  local src = A.source
  local keepFree = AUDIO_SLOTS - (ahead or AUDIO_AHEAD)
  local L, R = A.L, A.R
  local guard = 0
  local e = A.engine
  local native = e.native and A.ptr
  e.gen, e.syncEvery = A.editCount, 16
  -- at most ~30 ms of mixing per frame: when the audio cannot keep up it stutters, but the screen still answers
  local tStart = love.timer.getTime()
  while src:getFreeBufferCount() > keepFree and guard < AUDIO_SLOTS
    and (guard == 0 or ahead or love.timer.getTime() - tStart < 0.03) do
    local t0 = love.timer.getTime()
    if native then e:mix(nil, nil, BUF); e:toInt16(A.ptr, BUF) else e:mix(L, R, BUF) end
    cpuMeasure(love.timer.getTime() - t0)
    if A.tap then A.tap(native and A.ptr or nil, L, R, BUF) end      -- the recorder's RESAMPLE source
    if native then
      -- the 16-bit buffer is already written
    elseif A.ptr then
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
    if A.settings.mono then A.monoOut(A.ptr, BUF) end
    src:queue(A.sd)
    guard = guard + 1
  end
  if native and guard > 0 then e:copyOut(L, R, BUF) end     -- the scopes show the last buffer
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
  -- the Brick's two LED function buttons (if they come as stick clicks): previous / next page
  leftstick = "pageprev", rightstick = "pagenext",
}
local SWAP = { a = "b", b = "a", x = "y", y = "x" }
local DIRS = { up = true, down = true, left = true, right = true }

-- the screen's edit mode (knobs / fields blink): A.ctlEdit, read by the widgets
function A.updateCtlEdit()
  local sc = A.screens[A.screen]
  A.ctlEdit = sc and sc.editing and true or false
end

local function dispatch(kind, btn)
  local sc = A.screens[A.screen]
  if sc[kind] then sc[kind](btn) end
end

local Kbd = require("kbd")
local Volume = require("volume")
local OL = require("onlinelib")

A.Y_DOUBLE = 0.35    -- seconds: a second tap of the preview button this soon opens the note keyboard
A.Y_MENU_DELAY = 0   -- > 0 (and "y" in TAPPABLE): a single Y tap's menu would wait for a possible second tap
local TAPPABLE = { x = true }   -- X (preview): tapped twice = the note keyboard; Y keeps its menu at once
local tapLog = 0

local function press(btn)
  -- the note keyboard takes every button while it is open (not inside a menu)
  if Kbd.on and not A.menu and not A.export then Kbd.press(btn); return end
  -- double tap of X (the preview button): the note keyboard, on every screen. Only two taps in a row count:
  -- any other button in between, or used together with it, cancels it.
  if A.yMenuAt and btn ~= "y" then A.fireYMenu() end    -- another button after a Y tap: the menu at once
  if A.tapDown and A.tapDown ~= btn then A.tapDownUsed = true end
  if A.tapBtn ~= btn then A.tapBtn, A.tapT = nil, nil end
  if TAPPABLE[btn] and not A.export then
    local now = love.timer.getTime()
    if tapLog < 12 then tapLog = tapLog + 1; print(string.format("DraconSynth: tap %s %.3f", btn, now)) end
    if A.tapBtn == btn and A.tapT and now - A.tapT < A.Y_DOUBLE then
      A.tapBtn, A.tapT, A.yMenuAt = nil, nil, nil
      if btn == "x" and A.engine then A.engine:previewOff() end
      A.menu, A.menuEat = nil, false
      A.held[btn], A.rep[btn] = nil, nil
      print("DraconSynth: double tap " .. btn .. " -> note keyboard")
      Kbd.open()
      return
    end
    A.tapDown, A.tapDownT, A.tapDownUsed = btn, now, false
    if btn == "y" then A.yUsed = false end
  end
  if btn == "pageprev" or btn == "pagenext" then
    -- previous / next page (like SELECT + left/right); inside a menu: its previous / next page
    if A.menu then A.menuDir(btn == "pageprev" and "left" or "right")
    elseif not A.export then Big.stepPage(btn == "pageprev" and -1 or 1) end
    return
  end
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
  -- the online sample library takes every button while it is open
  if OL.on then
    if DIRS[btn] then A.rep[btn] = 0.28 end
    OL.press(btn)
    return
  end
  if DIRS[btn] and A.held.select then
    -- SELECT + D-pad: screen list (up), page list (down), previous / next page
    A.selUsed = true
    Big.selectDir(btn)
    return
  end
  if DIRS[btn] then
    A.rep[btn] = 0.28
    dispatch("dir", btn)
    return
  end
  if btn == "select" then
    -- the screen changes when SELECT is let go (unless it was used with the D-pad)
    A.selUsed = false
    if A.held.x then A.xUsed = true end
    return
  end
  if btn == "menu" then A.openScreenMenu(); return end
  -- Y: tapped = the screen's pop-up menu (on release); held = a modifier some screens use (Y + D-pad)
  if btn == "y" then A.yUsed = false end
  dispatch("press", btn)
end

-- MENU / tap Y: screens with a menu of their own open it; the others go to the File screen
function A.openScreenMenu()
  local scr = A.screens[A.screen]
  if scr and scr.openMenu then scr.openMenu() else A.goScreen("file") end
end

-- the menu of a single Y tap, opened once the double-tap time is over (or at once by the next button)
function A.fireYMenu()
  A.yMenuAt = nil
  if A.menu or Kbd.on or OL.on or A.export then return end
  local scr = A.screens[A.screen]
  if scr and scr.openMenu then scr.openMenu() end
end

local function release(btn)
  -- an X / Y tap (short, not used with another button): remembered for the double tap
  if btn == A.tapDown then
    local now = love.timer.getTime()
    local used = A.tapDownUsed or (btn == "y" and A.yUsed)
    if now - A.tapDownT < A.Y_DOUBLE and not used then A.tapBtn, A.tapT = btn, now else A.tapBtn, A.tapT = nil, nil end
    A.tapDown = nil
  end
  if Kbd.on and not A.held[btn] then Kbd.release(btn); return end
  if not A.held[btn] then return end
  A.held[btn] = nil
  A.rep[btn] = nil
  if OL.on then
    if A.menuEat and not next(A.held) then A.menuEat = false end
    return
  end
  if btn == "select" then
    if not A.selUsed and not A.menu and not A.export then A.nextScreen(A.held.x and -1 or 1) end
    A.selUsed = true
    return
  end
  if A.menuEat then
    -- buttons used inside a menu must not also act on the screen below
    if not next(A.held) then A.menuEat = false end
    return
  end
  if not DIRS[btn] and not A.export and not A.menu then
    dispatch("release", btn)
    if btn == "y" and not A.yUsed and not A.menu then
      local scr = A.screens[A.screen]
      if scr and scr.openMenu then
        -- wait until a second tap (= note keyboard) can no longer come
        if (A.Y_MENU_DELAY or 0) > 0 and A.tapBtn == "y" then A.yMenuAt = love.timer.getTime() + A.Y_MENU_DELAY
        else scr.openMenu() end
      end
    end
  end
end

-- SDL names face buttons by their Xbox position (a = bottom); the Brick prints Nintendo labels (A = right,
-- B = bottom, X = top, Y = left), so on the Brick the buttons are matched by label: a <-> b, x <-> y.
-- The SWAP setting flips that again (for pads that already report labels).
function A.padSwapped() return (A.settings.swap and true or false) ~= (A.onBrick and true or false) end
local function padName(button)
  local b = PADMAP[button]
  if b and SWAP[b] and A.padSwapped() then b = SWAP[b] end
  return b
end

-- keys are matched by position (scancode), so every keyboard layout works the same
function love.keypressed(key, scancode, isrepeat)
  scancode = scancode or key
  if A.ctrlDown() and (scancode == "0" or scancode == "kp0") then A.resetWindow(); return end
  if Transport.keypressed(key, scancode, isrepeat) then return end
  if isrepeat then return end
  -- the Brick may also send its volume buttons as keys
  if A.onBrick and (key == "volumeup" or key == "volumedown") then Volume.press(key == "volumeup" and 1 or -1); return end
  local b = KEYMAP[scancode]
  if b then press(b) end
end
function love.keyreleased(key, scancode)
  scancode = scancode or key
  if key == "volumeup" or key == "volumedown" then Volume.release() end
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
-- buttons the controller mapping leaves out (the Brick's LED function buttons come as raw joystick buttons
-- on some firmware): the first two of them turn pages
local rawPage, rawSeen = {}, nil
local function rawPageButtons(joy)
  local id = joy:getID()
  if rawPage[id] then return rawPage[id] end
  local used = {}
  if joy:isGamepad() then
    for _, inp in ipairs({ "a", "b", "x", "y", "back", "guide", "start", "leftstick", "rightstick", "leftshoulder",
      "rightshoulder", "dpup", "dpdown", "dpleft", "dpright", "triggerleft", "triggerright" }) do
      local ok, kind, idx = pcall(joy.getGamepadMapping, joy, inp)
      if ok and kind == "button" and idx then used[idx] = true end
    end
  end
  local free = {}
  for i = 1, joy:getButtonCount() do if not used[i] then free[#free + 1] = i end end
  -- raw buttons outside the SDL mapping: on the Brick the first two are VOLUME DOWN / UP (key codes 114 / 115
  -- come first). They set the master volume with an overlay (volume.lua); the system's volume keeps working.
  -- Other raw buttons are only logged, to map the LED buttons once their numbers are known.
  local map = {}
  if (joy:getName() or ""):find("Brick") then
    if free[1] then map[free[1]] = "voldown" end
    if free[2] then map[free[2]] = "volup" end
  end
  rawPage[id] = map
  print(string.format("DraconSynth: joystick %s, %d buttons, unmapped raw buttons: %s", joy:getName(),
    joy:getButtonCount(), table.concat(free, " ")))
  return map
end
function love.joystickpressed(joy, button)
  local b = rawPageButtons(joy)[button]
  rawSeen = rawSeen or {}
  if not rawSeen[button] then                -- log each button once (helps to map new hardware)
    rawSeen[button] = true
    print("DraconSynth: joystick button " .. button .. (b and (" -> " .. b) or ""))
  end
  if b == "volup" or b == "voldown" then Volume.press(b == "volup" and 1 or -1)
  elseif b then press(b) end
end
function love.joystickreleased(joy, button)
  local b = rawPageButtons(joy)[button]
  if b == "volup" or b == "voldown" then Volume.release() end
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
  -- the pattern grid: a character cell of exactly 8 layout units at every scale (at 2x the 14 px font
  -- rasterises 9 units wide, so the grid takes the largest size that still fits)
  A.gridFont = A.font
  if A.font:getWidth("0") > 8 then
    for _, size in ipairs({ 13.5, 13, 12.5, 12 }) do
      local f = font("DejaVuSansMono-Bold.ttf", size)
      A.gridFont = f
      if f:getWidth("0") <= 8 then break end
    end
  end
  A.CW = A.gridFont:getWidth("0")
  canvas = lg.newCanvas(W, H, { dpiscale = sc })
  A.canvasW, A.canvasH = W, H
  Widgets.setScale(sc)
end

local DESKTOP = os.getenv("DRAGONSYNTH_FULLSCREEN") ~= "1"
A.onBrick = not DESKTOP     -- the Brick (PortMaster launcher): always the Brick layout, no desktop layout

-- back to the standard 1024x768 window (100%)
function A.resetWindow()
  if not DESKTOP then return end
  if love.window.getFullscreen and love.window.getFullscreen() then love.window.setFullscreen(false) end
  love.window.updateMode(BW, BH)
  A.say("Window reset to 1024 x 768 (100%)")
end

-- loading screen: drawn and shown at once between the start-up steps (love.load runs before the first frame)
local bootT0 = love.timer.getTime()
local bootImg
local function bootProgress(frac, label)
  if A.onBrick then print(string.format("DraconSynth start: %-28s %.2f s", label, love.timer.getTime() - bootT0)) end
  if not (lg.present and lg.getDimensions) then return end
  pcall(function()
    local sw, sh = lg.getDimensions()
    lg.origin()
    lg.clear(0.035, 0.010, 0.035, 1)
    if bootImg == nil then
      local ok, img = pcall(lg.newImage, "hdr_title.png")
      bootImg = ok and img or false
      if bootImg then bootImg:setFilter("linear", "linear") end
    end
    local cy = sh * 0.42
    if bootImg then
      local s = min(1, sw * 0.7 / bootImg:getWidth())
      lg.setColor(1, 1, 1, 1)
      lg.draw(bootImg, floor(sw / 2 - bootImg:getWidth() * s / 2), floor(cy - bootImg:getHeight() * s - 20), 0, s, s)
    end
    local bw, bh = floor(sw * 0.6), 26
    local bx, by = floor(sw / 2 - bw / 2), floor(cy + 10)
    lg.setColor(0.85, 0.62, 0.18, 1); lg.setLineWidth(2); lg.rectangle("line", bx, by, bw, bh, 4, 4); lg.setLineWidth(1)
    lg.setColor(0.62, 0.05, 0.06, 1); lg.rectangle("fill", bx + 4, by + 4, (bw - 8) * max(0, min(1, frac)), bh - 8, 2, 2)
    lg.setColor(1, 0.9, 0.45, 1)
    local f = lg.getFont()
    local t = "Loading: " .. label
    lg.print(t, floor(sw / 2 - f:getWidth(t) / 2), by + bh + 14)
    lg.present()
  end)
end
A.bootProgress = bootProgress

function love.load()
  if os.getenv("DRAGONSYNTH_FULLSCREEN") == "1" then pcall(love.window.setFullscreen, true) end
  if love.mouse then pcall(love.mouse.setVisible, os.getenv("DRAGONSYNTH_FULLSCREEN") ~= "1") end
  bootProgress(0.02, "starting")
  for i, sm in ipairs(SCREEN_MODULES) do
    A.screens[sm[1]] = require(sm[2])
    bootProgress(0.05 + 0.45 * i / #SCREEN_MODULES, sm[1] == "instrument" and "instruments and presets" or (sm[1] .. " screen"))
  end
  A.makeGraphics(1)
  bootProgress(0.6, "graphics")
  A.LH = 18
  local okD, dimg = pcall(lg.newImage, "dragon.png")
  if okD then A.dragon = dimg; dimg:setFilter("linear", "linear") end

  A.initPaths()
  A.bigUI = not DESKTOP      -- the Brick starts in the big layout, the desktop in the normal one
  loadSettings()
  if A.onBrick then A.bigUI = true end

  A.engine = Engine.new(Song.new(), RATE)
  A.engine.loadSample = A.loadSampleFile
  A.engine.loadMulti = A.loadMulti
  A.engine.master = A.settings.master / 100
  A.source = love.audio.newQueueableSource(RATE, 16, 2, AUDIO_SLOTS)
  A.sd = love.sound.newSoundData(BUF, RATE, 16, 2)
  if A.ffi and A.sd.getFFIPointer then
    local ok2, p = pcall(function() return A.ffi.cast("int16_t*", A.sd:getFFIPointer()) end)
    if ok2 then A.ptr = p end
  end

  bootProgress(0.7, "audio")
  -- start with the first demo song (an empty song if the demos are missing)
  local demos = A.listDemos()
  if not (demos[1] and A.loadDemo(demos[1])) then A.newSong() end
  bootProgress(0.85, "demo song")
  -- build the song's wavetables and samples now, not on the first note
  A.preloadInstruments()
  local Synth = require("synth")
  for _, it in ipairs(A.song.instruments) do
    for k = 1, Song.MAX_LAYERS do
      local L = (k == 1) and it or (it.layers and it.layers[k])
      if L and L.osc == "wt" then Synth.getTable(L.wt or "BASIC", A.loadSampleFile)
      elseif L and L.osc == "add" then Synth.additiveTable(L) end
    end
  end
  Volume.init()                       -- the device volume, for the VOLUME overlay (Brick)
  bootProgress(1, "ready")
  if A.floppy then A.floppy:stop() end
  A.say("Welcome to DraconSynth - START plays the demo, SELECT switches screens, FILE has 36 demo songs")
end

function love.update(dt)
  if A.yMenuAt and love.timer.getTime() >= A.yMenuAt then A.fireYMenu() end
  Volume.update(dt)
  for d in pairs(DIRS) do
    if A.held[d] and A.rep[d] and not A.export then
      A.rep[d] = A.rep[d] - dt
      if A.rep[d] <= 0 then
        A.rep[d] = 0.05
        if A.menu then A.menuDir(d) elseif OL.on then OL.press(d) else dispatch("dir", d) end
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
  require("sampedit").update(dt)
  OL.update(dt)
  A.screens.monitor.update(dt)

  if A.export then stepExport() else fillAudio() end
  A.snapStep()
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
  end, hover = function()
    A.tip = string.format("Audio CPU %d%% (slowest buffer %d%%): the time the synth takes to mix the sound. Near 100%%"
      .. " the sound breaks up: use fewer layers, voices or effects", floor(A.cpu * 100 + 0.5), floor(A.cpuPeak * 100 + 0.5))
  end })
  Widgets.miniScope(sx, sy, sw, sh, A.L, A.R, BUF, e.playing and (e.mode == "song" and "> SONG" or "> PATT")
    or (A.mouseUsed and "click: play" or nil))

  -- tab row
  local ty = 69
  local tabW = A.TAB_W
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
  local room = W - ix - (DESKTOP and 44 or 8) - 64
  local name = string.format("%02d %s", A.ins, s.instruments[A.ins].name)
  Widgets.valueBox(ix, ty, room, 22, "INS", name)
  -- layout switch: the Brick layout (everything 2x)
  local lx = W - (DESKTOP and 44 or 8) - 60
  Widgets.tab(lx, ty, 56, 22, "BRICK", false, true)
  A.hit(lx, ty, 56, 22, {
    hover = function() A.tip = "Switch to the Brick layout: everything twice as large, tracks and knobs in pages"
      .. "   (pad: SELECT + UP, last entry)" end,
    click = function(b) if b == 1 then Big.setBig(true) end end,
  })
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
  sc = A.helpOverride and { help = A.helpOverride, status = sc.status, mouseHelp = OL.on and OL.mouseHelp or sc.mouseHelp } or sc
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
  -- centred in either layout
  local bx, by = floor((W - 500) / 2), floor((H - 150) / 2)
  A.hit(bx, by, 500, 150, { click = function(b) if b == 1 then finishExport(true) end end })
  A.box(bx, by, 500, 150, "EXPORT", true)
  lg.setFont(A.font); lg.setColor(C.text); lg.print("Exporting " .. x.rel, bx + 20, by + 30)
  local done = x.frames / RATE
  local frac = min(1, done / max(1, x.total))
  lg.setColor(C.dark); lg.rectangle("fill", bx + 20, by + 65, 460, 20)
  lg.setColor(C.accent); lg.rectangle("fill", bx + 20, by + 65, 460 * frac, 20)
  lg.setColor(C.dim)
  lg.print(string.format("%d:%02d rendered      B (or click): cancel", floor(done / 60), floor(done) % 60), bx + 20, by + 100)
end

-- header / footer sizes of the two layouts. Desktop screens are laid out for the old 64 px header and are
-- drawn SCREEN_DY lower; Brick-layout screens (drawBig) start right under the header, A.H = the room left.
local DESK_LAYOUT = { head = A.HEAD_H, foot = A.FOOT_H, dy = A.SCREEN_DY, dh = A.SCREEN_DH }
local function setLayout(big)
  if big then
    A.HEAD_H, A.FOOT_H = Big.HEAD_H, Big.FOOT_H
    A.SCREEN_DY, A.SCREEN_DH = Big.HEAD_H, Big.HEAD_H + Big.FOOT_H
    A.BASE_W, A.BASE_H = Big.W, Big.H
  else
    A.HEAD_H, A.FOOT_H = DESK_LAYOUT.head, DESK_LAYOUT.foot
    A.SCREEN_DY, A.SCREEN_DH = DESK_LAYOUT.dy, DESK_LAYOUT.dh
    A.BASE_W, A.BASE_H = BW, BH
  end
end

function love.draw()
  A.updateCtlEdit()
  local ww, wh = lg.getDimensions()
  local big = A.bigUI and A.screens[A.screen].drawBig ~= nil
  setLayout(big)
  local bw, bh = A.BASE_W, A.BASE_H
  -- the scale follows the narrower side; the layout grows to fill the rest, so there are no black bars
  local sc = max(0.25, min(ww / bw, wh / bh))
  W, H = max(bw, floor(ww / sc + 0.001)), max(bh, floor(wh / sc + 0.001))
  -- screens see a layout height without the taller header (A.SCREEN_DH) and are drawn moved down
  A.W, A.H, A.fullH = W, H - A.SCREEN_DH, H
  if math.abs(sc - (A.uiScale or 1)) > 0.004 or A.canvasW ~= W or A.canvasH ~= H then A.makeGraphics(sc) end
  A.hits = {}
  lg.setCanvas(canvas)
  lg.clear(C.bg)
  A.shift(0, A.SCREEN_DY)
  if OL.on then OL.draw(big)
  elseif big then A.screens[A.screen].drawBig() else A.screens[A.screen].draw() end
  if Kbd.on then Kbd.draw() end
  A.unshift()
  A.helpOverride = (Kbd.on and Kbd.HELP) or (OL.on and OL.HELP) or nil
  drawSides()
  if big then Big.drawHeader(W); Big.drawFooter(W, H)
  else drawHeader(); drawFooter() end
  if A.menu then A.drawMenu() end
  if A.export then drawExport() end
  Volume.draw(W, H, big and 60 or A.HEAD_H)
  lg.setCanvas()
  lg.clear(0, 0, 0)
  view.ox, view.oy, view.sc = floor((ww - W * sc) / 2), floor((wh - H * sc) / 2), sc
  lg.setColor(1, 1, 1)
  lg.draw(canvas, view.ox, view.oy, 0, sc, sc)
end

function love.quit()
  local SE = require("sampedit")
  if SE.rec then SE.recCancel() end             -- stop arecord / the microphone
  if SE.on then SE.saveSfz() end
  A.saveSettings()
  if A.dirty and A.song then A.writeFile("songs/_autosave.dsy", Song.serialize(A.song)) end
  return false
end
