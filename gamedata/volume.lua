-- volume.lua : the Brick's VOLUME buttons change the DEVICE volume (KNULLI's own key daemon, triggerhappy, runs
-- /usr/bin/volume-button: knulli-audio setSystemVolume +-5, repeating while held). DraconSynth does not touch
-- its master track; it only shows a "VOLUME" slider overlay with the device volume while the buttons are used
-- (gone V.SHOW seconds after the last press).
-- The first step of a press is shown at once (+-5); after that the slider follows the real value (V.READ_CMD,
-- read in a love.thread so the audio never waits for the shell). The system is slow (each step runs pactl:
-- about 0.25 s a step while held), so the repeats are not guessed, and while a button is down (and V.SETTLE
-- seconds after) a reading only counts when it moves the way the button goes: an old value read before the
-- system's step cannot pull the slider back. The first reading after that is taken as it is.
local A = require("app")
local W = require("widgets")

local V = {}
V.SHOW, V.STEP, V.SETTLE, V.POLL = 2.5, 5, 0.6, 0.15
V.READ_CMD = "knulli-audio getSystemVolume"
V.shownAt = nil          -- love.timer time of the last press (nil = hidden)
V.level = nil            -- device volume 0..100 (nil = not known yet)
V.reader = nil           -- tests: function() -> number (instead of the thread)
local held, readT = nil, 0
local dir, settleT = nil, 0     -- direction of the last press; time left in which readings may only go that way

local function now() return love.timer.getTime() end

------------------------------------------------------------------ reading the device volume (background thread)

local THREAD = [[
local req = love.thread.getChannel("ds_vol_req")
local res = love.thread.getChannel("ds_vol_res")
while true do
  local cmd = req:demand()
  if cmd == "quit" then break end
  local f = io.popen(cmd .. " 2>/dev/null")
  local out = f and f:read("*a") or ""
  if f then f:close() end
  res:push(out)
end
]]

local function startThread()
  if V.thread ~= nil then return V.thread end
  V.thread = false
  if love.thread and love.thread.newThread then
    local ok, th = pcall(love.thread.newThread, THREAD)
    if ok and th then
      th:start()
      V.thread = th
      V.req, V.res = love.thread.getChannel("ds_vol_req"), love.thread.getChannel("ds_vol_res")
    end
  end
  return V.thread
end

-- a reading of the real volume: while a button is down (and shortly after) only a step the same way counts
local function got(v)
  v = math.max(0, math.min(100, v))
  if V.level and dir and (held or settleT > 0) then
    if (dir > 0 and v < V.level) or (dir < 0 and v > V.level) then return end
  end
  V.level = v
end
V.got = got

-- ask for the real volume (the answer arrives in V.update)
function V.read()
  if V.reader then
    local v = tonumber(V.reader())
    if v then got(v) end
    return
  end
  if not A.onBrick or not startThread() then return end
  if V.res:getCount() == 0 and V.req:getCount() == 0 then V.req:push(V.READ_CMD) end
end

------------------------------------------------------------------ buttons

-- a press: its first step is shown at once; the system does the real change
function V.press(d)
  held, dir, readT, settleT = d, d, V.POLL, V.SETTLE
  if V.level then V.level = math.max(0, math.min(100, V.level + d * V.STEP)) end
  V.shownAt = now()
end
function V.release()
  if not held then return end
  held = nil
  settleT = V.SETTLE      -- the system may still finish a step: only that way until then
  readT = V.POLL
end

function V.update(dt)
  if held then V.shownAt = now() end                 -- stays up while the button is held
  if not held and settleT > 0 then
    settleT = settleT - dt
    if settleT <= 0 then readT = 0.01 end             -- then one reading that is taken as it is
  end
  if readT > 0 then
    readT = readT - dt
    if readT <= 0 then
      V.read()
      if held or settleT > 0 then readT = V.POLL end  -- follow the system while it steps
    end
  end
  if V.res then
    while true do
      local out = V.res:pop()
      if not out then break end
      local v = tonumber(tostring(out):match("(%d+)"))
      if v then got(v) end
    end
  end
end

function V.visible()
  return V.shownAt ~= nil and now() - V.shownAt < V.SHOW + 0.25
end

-- the overlay: a framed panel with a speaker, a segmented slider and the value, centred under the header
function V.draw(Wd, H, top)
  if not V.visible() then return end
  local lg = love.graphics
  local C = A.COL
  local age = now() - V.shownAt
  local slide = age > V.SHOW and (age - V.SHOW) / 0.25 or 0          -- slides up and away at the end
  local w = math.min(380, Wd - 40)
  local h = 58
  local x = math.floor((Wd - w) / 2)
  local y = math.floor((top or 70) + 10 - slide * (h + 30))
  W.panel(x, y, w, h, "VOLUME")
  local m = V.level or 0
  -- speaker (a cross when muted)
  local sx, sy = x + 16, y + 34
  lg.setColor(C.text)
  lg.rectangle("fill", sx, sy - 4, 6, 8)
  lg.polygon("fill", sx + 6, sy - 4, sx + 13, sy - 10, sx + 13, sy + 10, sx + 6, sy + 4)
  lg.setLineWidth(1.5)
  if V.level and m == 0 then
    lg.line(sx + 17, sy - 5, sx + 25, sy + 5); lg.line(sx + 17, sy + 5, sx + 25, sy - 5)
  else
    for k = 1, math.min(3, math.ceil(m / 34)) do lg.arc("line", "open", sx + 13, sy, 4 + k * 4, -0.7, 0.7) end
  end
  lg.setLineWidth(1)
  -- segmented slider: 20 LEDs, green -> amber -> red
  local bx, bw = x + 44, w - 44 - 58
  local n = 20
  local sw = bw / n
  local lit = math.floor(m / 100 * n + 0.5)
  for k = 1, n do
    local f = k / n
    local r, g, b = 0.25, 0.95, 0.25
    if f > 0.85 then r, g, b = 1.0, 0.25, 0.15 elseif f > 0.65 then r, g, b = 1.0, 0.75, 0.15 end
    local on = k <= lit
    lg.setColor(r, g, b, on and 1 or 0.16)
    lg.rectangle("fill", bx + (k - 1) * sw + 1, sy - 8, sw - 2, 16, 2, 2)
    if on then lg.setColor(1, 1, 1, 0.25); lg.rectangle("fill", bx + (k - 1) * sw + 2, sy - 7, sw - 4, 5, 1, 1) end
  end
  -- the value ("..." until the first reading)
  lg.setFont(A.font)
  local t = V.level and tostring(m) or "..."
  lg.setColor(C.cursor)
  lg.print(t, math.floor(x + w - 14 - A.font:getWidth(t)), math.floor(sy - A.font:getHeight() / 2))
end

-- read the level once at start-up on the Brick, so the first press already shows the right value
function V.init() V.read() end

return V
