-- volume.lua : the Brick's VOLUME buttons set DraconSynth's master volume (the MASTER fader of the mixer's
-- master strip, A.settings.master 5..100) and show a slider overlay while they are used; it slides away
-- V.SHOW seconds after the last press. Holding a button repeats. (The system's own volume keeps working too.)
local A = require("app")
local W = require("widgets")

local V = {}
V.SHOW, V.STEP = 2.5, 5
V.shownAt = nil          -- love.timer time of the last change (nil = hidden)
local held, heldT, repT = nil, 0, 0

local function now() return love.timer.getTime() end

-- change the master volume by d steps
function V.step(d)
  local m = A.settings.master or 45
  m = math.max(5, math.min(100, m + d * V.STEP))
  A.settings.master = m
  if A.engine then A.engine.master = m / 100 end
  V.shownAt = now()
  V.dirty = true
end

function V.press(d) held, heldT, repT = d, 0, 0; V.step(d) end
function V.release() held = nil end

function V.update(dt)
  if held then
    heldT = heldT + dt
    if heldT > 0.45 then
      repT = repT + dt
      while repT >= 0.09 do repT = repT - 0.09; V.step(held) end
    end
  end
  -- settings are written once the overlay has gone (not on every press)
  if V.dirty and not held and (not V.shownAt or now() - V.shownAt > V.SHOW) then
    V.dirty = false
    A.saveSettings()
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
  W.panel(x, y, w, h, "MASTER VOLUME")
  local m = A.settings.master or 45
  -- speaker
  local sx, sy = x + 16, y + 34
  lg.setColor(C.text)
  lg.rectangle("fill", sx, sy - 4, 6, 8)
  lg.polygon("fill", sx + 6, sy - 4, sx + 13, sy - 10, sx + 13, sy + 10, sx + 6, sy + 4)
  lg.setLineWidth(1.5)
  for k = 1, math.min(3, math.ceil(m / 34)) do lg.arc("line", "open", sx + 13, sy, 4 + k * 4, -0.7, 0.7) end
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
  -- the value
  lg.setFont(A.font)
  local t = tostring(m)
  lg.setColor(C.cursor)
  lg.print(t, math.floor(x + w - 14 - A.font:getWidth(t)), math.floor(sy - A.font:getHeight() / 2))
end

return V
