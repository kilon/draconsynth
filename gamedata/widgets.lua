-- widgets.lua : 80s hardware look - knobs, faders, LED buttons, backlit character LCD, CRT monitors.
-- Pure drawing helpers; screens add the mouse regions (A.hit) themselves.
local A = require("app")

local W = {}
local floor, min, max, sin, cos, pi, abs = math.floor, math.min, math.max, math.sin, math.cos, math.pi, math.abs

-- phosphor colours: bright yellow-green traces and green text, like a green-screen monitor
W.AMBER = { 0.82, 1.00, 0.25 }
W.GREEN = { 0.42, 1.00, 0.30 }

------------------------------------------------------------------ dragon ornaments
-- Taken from the DraconSynth logo: blackletter titles in fire colours, back spines, tail scales.

local FIRE_DARK = { 0.35, 0.06, 0.0 }
local FIRE = { 1.0, 0.42, 0.08 }
local FIRE_HOT = { 1.0, 0.78, 0.28 }

-- "SONG SETTINGS" -> "Song Settings" (blackletter capitals are hard to read)
local KEEP_CAPS = { WAV = true, SF2 = true, SFZ = true, MIDI = true, LCD = true, CRT = true, LSB = true, MSB = true,
  VA = true, WT = true, FM = true, LFO = true, FX = true, EQ = true, LP = true, HP = true, BP = true }
function W.titleCase(t)
  return (t:gsub("(%a)([%w']*)", function(a, b)
    local word = a .. b
    if KEEP_CAPS[word:upper()] then return word:upper() end
    return a:upper() .. b:lower()
  end))
end

-- blackletter text in fire colours: dark outline, orange body, hot yellow top half
function W.fireText(text, x, y, font)
  local lg = love.graphics
  font = font or A.goth or A.small
  lg.setFont(font)
  lg.setColor(FIRE_DARK)
  lg.print(text, x + 1, y + 1); lg.print(text, x - 1, y + 1); lg.print(text, x, y + 2)
  lg.setColor(FIRE); lg.print(text, x, y)
  local sx, sy, sw, sh = lg.getScissor()
  local fh = font:getHeight()
  -- scissor works in canvas units and ignores A.shift's translation
  local gx, gy = x, y
  if lg.transformPoint then
    local tx, ty = lg.transformPoint(x, y)
    if tx then gx, gy = tx, ty end
  end
  lg.intersectScissor(gx - 2, gy, font:getWidth(text) + 4, fh * 0.48)
  lg.setColor(FIRE_HOT); lg.print(text, x, y)
  if sx then lg.setScissor(sx, sy, sw, sh) else lg.setScissor() end
  return font:getWidth(text)
end

-- a row of back spines between x1 and x2 on line y. dir -1 points up, 1 points down.
-- Spines lean backwards like the dragon's, big and small alternating.
function W.spines(x1, x2, y, size, dir, alpha)
  local lg = love.graphics
  alpha = alpha or 1
  local step = size * 1.6
  local k = 0
  local x = x1
  while x + step * 0.8 <= x2 do
    local h = (k % 3 == 0) and size or size * 0.55
    local tipX = x + step * 0.15
    lg.setColor(FIRE_DARK[1], FIRE_DARK[2], FIRE_DARK[3], alpha)
    lg.polygon("fill", x, y, x + step * 0.8, y, tipX, y + dir * (h + 1))
    lg.setColor(FIRE[1] * 0.85, FIRE[2] * 0.85, FIRE[3], alpha * 0.9)
    lg.polygon("fill", x + 1, y, x + step * 0.75, y, tipX + 0.5, y + dir * h)
    lg.setColor(FIRE_HOT[1], FIRE_HOT[2], FIRE_HOT[3], alpha * 0.55)
    lg.line(x + 2, y, tipX + 0.5, y + dir * (h - 1))
    x = x + step
    k = k + 1
  end
end

-- column border in the tracker: a violet rule with small gold studs every beat bar
function W.tail(x, y1, y2, alpha)
  local lg = love.graphics
  alpha = alpha or 0.5
  local C = A.COL
  lg.setColor(C.line[1], C.line[2], C.line[3], alpha * 1.4); lg.rectangle("fill", x - 1, y1, 2, y2 - y1)
  lg.setColor(0.95, 0.50, 0.08, alpha * 0.6)
  for y = y1 + 2, y2 - 4, 72 do lg.rectangle("fill", x - 1.5, y, 3, 3) end
end

-- curled horn at a corner: sx, sy = which way it points (+1 / -1)
function W.horn(x, y, sx, sy, size)
  local lg = love.graphics
  size = size or 7
  lg.setColor(FIRE_DARK)
  lg.polygon("fill", x, y, x + sx * size, y, x + sx * size * 1.25, y + sy * size * 0.9)
  lg.setColor(FIRE[1], FIRE[2], FIRE[3], 0.9)
  lg.polygon("fill", x, y + sy * 0.5, x + sx * (size - 1.5), y + sy * 0.5, x + sx * size * 1.15, y + sy * size * 0.75)
end

-- faint dragon head watermark
function W.watermark(x, y, h, alpha)
  if not A.dragon then return end
  local lg = love.graphics
  local sc = h / A.dragon:getHeight()
  lg.setColor(1, 1, 1, alpha or 0.07)
  lg.draw(A.dragon, x, y, 0, sc, sc)
end

------------------------------------------------------------------ panel

-- gold frame bar (the window's metal lattice): horizontal from x1 to x2, h pixels high
local FRAME = { { 0.30, 0.04, 0.02 }, { 0.80, 0.28, 0.03 }, { 1.00, 0.62, 0.10 }, { 1.00, 0.86, 0.34 },
  { 0.95, 0.50, 0.07 }, { 0.62, 0.16, 0.02 }, { 0.22, 0.03, 0.02 } }
local function frameCol(t)
  local f = t * (#FRAME - 1) + 1
  local i = math.min(#FRAME - 1, floor(f))
  local u = f - i
  local a, b = FRAME[i], FRAME[i + 1]
  return a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u, a[3] + (b[3] - a[3]) * u
end
function W.frameBar(x1, x2, y, h)
  local lg = love.graphics
  for i = 0, h - 1 do
    lg.setColor(frameCol(h > 1 and i / (h - 1) or 0.5))
    lg.rectangle("fill", x1, y + i, x2 - x1, 1)
  end
end
function W.frameBarV(x, y1, y2, w)
  local lg = love.graphics
  for i = 0, w - 1 do
    lg.setColor(frameCol(w > 1 and i / (w - 1) or 0.5))
    lg.rectangle("fill", x + i, y1, 1, y2 - y1)
  end
end
-- rectangular gold frame, t pixels thick
function W.frameRect(x, y, w, h, t)
  W.frameBar(x, x + w, y, t); W.frameBar(x, x + w, y + h - t, t)
  W.frameBarV(x, y, y + h, t); W.frameBarV(x + w - t, y, y + h, t)
end

-- gold knot ornament where frame bars meet
function W.knot(x, y, r)
  local lg = love.graphics
  r = r or 5
  lg.setColor(0.22, 0.03, 0.02); lg.circle("fill", x, y, r + 1.5)
  lg.setColor(0.85, 0.32, 0.04); lg.circle("fill", x, y, r)
  lg.setColor(1.00, 0.70, 0.18); lg.circle("fill", x - r * 0.2, y - r * 0.25, r * 0.62)
  lg.setColor(1.00, 0.95, 0.60, 0.8); lg.circle("fill", x - r * 0.35, y - r * 0.4, r * 0.22)
  lg.setColor(0.40, 0.06, 0.02); lg.circle("line", x, y, r * 0.75)
end

local PANEL_FILL = { 0.085, 0.035, 0.080 }
local PANEL_EDGE_HI = { 0.42, 0.20, 0.42 }
local PANEL_EDGE_LO = { 0.16, 0.06, 0.15 }

------------------------------------------------------------------ rack style

-- The instrument screen draws in "rack" style (W.rack = true while it draws, scr_instr wraps its draw
-- functions): panels become rack units (metal ears with screws, a brushed gunmetal faceplate, a device name
-- plate with a coloured stripe), knobs become black knobs with a metal skirt and a white pointer, buttons grey
-- plastic with an LED, drop-downs recessed LCD selectors. Other screens keep the dragon-lair look.
W.rack = false
W.RACK_EAR = 7
-- accent colours of the device name plates (modules and effects)
W.ACCENT = {
  va = { 0.95, 0.30, 0.18 }, wt = { 0.20, 0.80, 0.85 }, add = { 0.95, 0.80, 0.25 }, fm = { 0.55, 0.45, 1.00 },
  sample = { 0.40, 0.85, 0.35 }, gran = { 0.95, 0.45, 0.80 }, morph = { 0.10, 0.60, 0.95 }, filter = { 1.00, 0.55, 0.10 },
  lfo = { 0.35, 0.65, 1.00 }, matrix = { 0.70, 0.70, 0.75 }, fx = { 0.95, 0.20, 0.30 },
  drive = { 1.00, 0.35, 0.10 }, ring = { 0.80, 0.55, 0.20 }, crush = { 0.85, 0.85, 0.20 }, chorus = { 0.30, 0.75, 1.00 },
  flanger = { 0.45, 0.60, 1.00 }, phaser = { 0.65, 0.45, 1.00 }, delay = { 0.25, 0.85, 0.70 }, reverb = { 0.55, 0.80, 1.00 },
  comp = { 0.95, 0.70, 0.30 }, eq = { 0.60, 0.90, 0.40 }, trem = { 0.95, 0.55, 0.65 }, hall = { 0.35, 0.40, 0.95 },
  gold = { 1.00, 0.72, 0.20 },
  browser = { 0.25, 0.45, 1.00 }, layers = { 0.30, 0.85, 0.25 }, rack = { 0.85, 0.15, 0.20 },
}
-- panels named only by their title get a colour too
W.TITLE_ACCENT = { ["PATCH MEMORY"] = "browser", LAYERS = "layers", RACK = "rack" }

-- the faceplate colour of a device: the accent's hue, deep and saturated (like Reason's red, green and
-- purple units), dark enough for cream labels
function W.faceColor(acc)
  local mx = max(acc[1], acc[2], acc[3], 0.001)
  local V, SAT = 0.50, 1.7
  local out = {}
  for i = 1, 3 do
    local c = acc[i] / mx * V
    out[i] = max(0.025, V - (V - c) * SAT)
  end
  return out
end
W.RACK_TEXT = { 0.92, 0.89, 0.80 }
W.RACK_DIM, W.RACK_DIM2 = { 0.74, 0.71, 0.68 }, { 0.60, 0.58, 0.56 }

local function rackScrew(x, y)
  local lg = love.graphics
  lg.setColor(0.03, 0.03, 0.04); lg.circle("fill", x, y + 0.5, 3.4)
  lg.setColor(0.62, 0.62, 0.66); lg.circle("fill", x, y, 2.8)
  lg.setColor(0.85, 0.85, 0.88); lg.circle("fill", x - 0.6, y - 0.6, 1.4)
  lg.setColor(0.18, 0.18, 0.20); lg.setLineWidth(1)
  lg.line(x - 1.8, y, x + 1.8, y); lg.line(x, y - 1.8, x, y + 1.8)
end
W.rackScrew = rackScrew

-- a rack device: x, y, w, h like W.panel (the same content area).
-- title: a string, or { name = logo, sub = subtitle, lcd = patch display text, right = false (keep the right
-- end of the header free for the caller's own buttons) }. accent = the device colour; small = compact (Brick).
-- Returns the patch display's rectangle (x, y, w, h) when it drew one.
function W.rackUnit(x, y, w, h, title, accent, small)
  local lg = love.graphics
  local E = W.RACK_EAR
  local T = type(title) == "table" and title or nil
  local key = T and T.name or title or ""
  accent = accent or W.ACCENT[W.TITLE_ACCENT[key:upper()] or "gold"]
  local F = W.faceColor(accent)
  lg.setColor(0, 0, 0, 0.6); lg.rectangle("fill", x + 2, y + 3, w, h)
  -- faceplate: the device colour, lighter at the top, brushed
  lg.setColor(0.03, 0.03, 0.035); lg.rectangle("fill", x - 1, y - 1, w + 2, h + 2)
  local steps = 8
  for i = 0, steps - 1 do
    local k = 1.18 - 0.48 * i / (steps - 1)
    lg.setColor(F[1] * k, F[2] * k, F[3] * k)
    lg.rectangle("fill", x, y + floor(h * i / steps), w, floor(h * (i + 1) / steps) - floor(h * i / steps))
  end
  for yy = y + 2, y + h - 2, 3 do
    lg.setColor(1, 1, 1, ((yy * 7) % 5) * 0.007 + 0.015); lg.line(x + E, yy + 0.5, x + w - E, yy + 0.5)
  end
  lg.setColor(1, 1, 1, 0.16); lg.line(x, y + 0.5, x + w, y + 0.5)
  -- lower lip and a vent grille in the bottom right corner
  lg.setColor(0, 0, 0, 0.35); lg.rectangle("fill", x + E, y + h - 4, w - 2 * E, 4)
  lg.setColor(1, 1, 1, 0.08); lg.line(x + E, y + h - 4.5, x + w - E, y + h - 4.5)
  if h > 80 and w > 120 then
    for v = 0, 5 do
      local vx = x + w - E - 14 - v * 7
      lg.setColor(0, 0, 0, 0.45); lg.rectangle("fill", vx, y + h - 22, 3, 12, 1, 1)
      lg.setColor(1, 1, 1, 0.10); lg.line(vx + 3.5, y + h - 21, vx + 3.5, y + h - 10)
    end
  end
  -- rack rails: dark metal with square holes, a screw at each end
  for k = 0, 1 do
    local ex = k == 0 and x or x + w - E
    lg.setColor(0.10, 0.10, 0.11); lg.rectangle("fill", ex, y, E, h)
    lg.setColor(1, 1, 1, 0.12); lg.line(ex + 0.5, y, ex + 0.5, y + h)
    lg.setColor(0, 0, 0, 0.6); lg.line(ex + E - 0.5, y, ex + E - 0.5, y + h)
    if h > 40 then
      rackScrew(ex + E / 2, y + 9); rackScrew(ex + E / 2, y + h - 9)
      for hy = y + 22, y + h - 24, 16 do
        lg.setColor(0, 0, 0, 0.85); lg.rectangle("fill", ex + E / 2 - 1.5, hy, 3, 5)
        lg.setColor(1, 1, 1, 0.10); lg.line(ex + E / 2 - 1.5, hy + 5.5, ex + E / 2 + 1.5, hy + 5.5)
      end
    end
  end
  if not title then return end
  -- header strip: bypass switch, device logo + subtitle, patch display, emblem
  local hh = small and 17 or 25
  local hx, hw = x + E, w - 2 * E
  lg.setColor(F[1] * 0.45, F[2] * 0.45, F[3] * 0.45); lg.rectangle("fill", hx, y + 1, hw, hh)
  lg.setColor(1, 1, 1, 0.07); lg.rectangle("fill", hx, y + 1, hw, hh / 2)
  lg.setColor(0, 0, 0, 0.5); lg.line(hx, y + hh + 1.5, hx + hw, y + hh + 1.5)
  lg.setColor(1, 1, 1, 0.18); lg.line(hx, y + hh + 2.5, hx + hw, y + hh + 2.5)
  -- bypass switch (on): a slot with a lever at the top
  local bx, by, bh = hx + 4, y + 3, hh - 4
  lg.setColor(0.02, 0.02, 0.02); lg.rectangle("fill", bx, by, 7, bh, 2, 2)
  lg.setColor(0.78, 0.78, 0.80); lg.rectangle("fill", bx + 1, by + 1, 5, bh * 0.45, 1, 1)
  lg.setColor(1, 0.55, 0.10); lg.circle("fill", bx + 3.5, by + bh + 1 - (small and 2 or 3), 1.2)
  -- logo
  local name = T and T.name or title
  local sub = T and T.sub
  local lf = (not small and A.gothSmall) or A.small
  local lx = bx + 14
  local right = x + w - E - 6
  local lcdW = T and T.lcd and (T.lcdW or (small and 120 or 150)) or 0
  local emblem = not (T and T.right == false) and A.dragon and not small
  if emblem then right = right - 26 end
  local lcdX = right - (T and T.reserve or 0) - lcdW
  local room = lcdX - lx - 8 - (lcdW > 0 and 42 or 0)     -- (the caller's < > buttons sit left of the display)
  lg.setFont(lf)
  local t = name
  while #t > 1 and lf:getWidth(t) > room do t = t:sub(1, -2) end
  local ty = floor(y + 1 + (hh - lf:getHeight()) / 2) + (lf == A.gothSmall and 1 or 0)
  lg.setColor(0, 0, 0, 0.6); lg.print(t, lx + 1, ty + 1)
  lg.setColor(W.RACK_TEXT); lg.print(t, lx, ty)
  local used = lf:getWidth(t)
  if sub and room - used > 40 then
    lg.setFont(A.small)
    local st = sub
    while #st > 1 and A.small:getWidth(st) > room - used - 12 do st = st:sub(1, -2) end
    lg.setColor(accent[1], accent[2], accent[3], 0.95)
    lg.print(st, lx + used + 10, floor(y + 1 + (hh - A.small:getHeight()) / 2) + 1)
  end
  local rect
  if lcdW > 0 then
    local ly, lh = y + 3, hh - 4
    lg.setColor(0.02, 0.02, 0.025); lg.rectangle("fill", lcdX, ly, lcdW, lh, 2, 2)
    lg.setColor(0.03, 0.10, 0.04); lg.rectangle("fill", lcdX + 2, ly + 2, lcdW - 4, lh - 4, 1, 1)
    lg.setFont(A.small)
    local lt = T.lcd
    while #lt > 1 and A.small:getWidth(lt) > lcdW - 10 do lt = lt:sub(1, -2) end
    lg.setColor(0.70, 1.0, 0.45); lg.print(lt, lcdX + 5, floor(ly + (lh - A.small:getHeight()) / 2))
    rect = { lcdX, ly, lcdW, lh }
  end
  if emblem then
    local sc = (hh - 4) / A.dragon:getHeight()
    lg.setColor(accent[1], accent[2], accent[3], 0.9)
    lg.draw(A.dragon, x + w - E - 6 - A.dragon:getWidth() * sc, y + 3, 0, sc, sc)
  end
  return rect
end

-- a recessed section inside a device: darker inset with a bevel; label sits on the top edge
function W.rackSection(x, y, w, h, label)
  local lg = love.graphics
  lg.setColor(0, 0, 0, 0.28); lg.rectangle("fill", x, y, w, h, 3, 3)
  lg.setColor(0, 0, 0, 0.45); lg.line(x + 2, y + 0.5, x + w - 2, y + 0.5); lg.line(x + 0.5, y + 2, x + 0.5, y + h - 2)
  lg.setColor(1, 1, 1, 0.13); lg.line(x + 2, y + h - 0.5, x + w - 2, y + h - 0.5); lg.line(x + w - 0.5, y + 2, x + w - 0.5, y + h - 2)
  if label then
    lg.setFont(A.small)
    local lw = A.small:getWidth(label) + 10
    local fh = A.small:getHeight()
    lg.setColor(0.04, 0.04, 0.045); lg.rectangle("fill", x + 8, y - fh / 2, lw, fh, 2, 2)
    lg.setColor(W.RACK_TEXT); lg.print(label, x + 13, floor(y - fh / 2))
  end
end

-- framed panel: gold frame, black-purple face, violet bevel, title strip with yellow capitals
-- (in rack style: a rack unit; accent = its name plate colour)
function W.panel(x, y, w, h, title, accent, small)
  if W.rack then return W.rackUnit(x, y, w, h, title, accent, small) end
  if type(title) == "table" then title = (title.sub and (title.sub .. "  ") or "") .. title.name end
  local lg = love.graphics
  local C = A.COL
  lg.setColor(0, 0, 0, 0.55); lg.rectangle("fill", x + 2, y + 3, w, h, 3, 3)
  W.frameRect(x - 2, y - 2, w + 4, h + 4, 3)
  lg.setColor(PANEL_FILL); lg.rectangle("fill", x + 1, y + 1, w - 2, h - 2)
  -- violet bevel: light top / left, dark bottom / right
  lg.setColor(PANEL_EDGE_HI); lg.rectangle("fill", x + 1, y + 1, w - 2, 2); lg.rectangle("fill", x + 1, y + 1, 2, h - 2)
  lg.setColor(PANEL_EDGE_LO); lg.rectangle("fill", x + 1, y + h - 3, w - 2, 2); lg.rectangle("fill", x + w - 3, y + 1, 2, h - 2)
  lg.setColor(C.line[1], C.line[2], C.line[3], 0.55); lg.rectangle("line", x + 4.5, y + 4.5, w - 9, h - 9, 3, 3)
  if title then
    local sx, sy, sw, sh = x + 6, y + 5, w - 12, 19
    lg.setColor(0.035, 0.010, 0.035); lg.rectangle("fill", sx, sy, sw, sh, 3, 3)
    lg.setColor(C.line); lg.rectangle("line", sx + 0.5, sy + 0.5, sw - 1, sh - 1, 3, 3)
    local t = title:upper()
    lg.setFont(A.font)
    while #t > 1 and A.font:getWidth(t) > sw - 16 do t = t:sub(1, -2) end
    lg.setColor(0.35, 0.10, 0.02); lg.print(t, sx + 9, sy + 2)
    lg.setColor(1.00, 0.84, 0.20); lg.print(t, sx + 8, sy + 1)
  end
  W.knot(x - 1, y - 1, 4); W.knot(x + w + 1, y - 1, 4)
  W.knot(x - 1, y + h + 1, 4); W.knot(x + w + 1, y + h + 1, 4)
end

-- header tab / small push button: black with a violet border, or red with a gold border when active
function W.tab(x, y, w, h, label, active, small)
  local lg = love.graphics
  local C = A.COL
  if active then
    lg.setColor(0.62, 0.05, 0.06); lg.rectangle("fill", x, y, w, h, 3, 3)
    lg.setColor(0.85, 0.15, 0.10); lg.rectangle("fill", x + 2, y + 2, w - 4, h / 2 - 2, 2, 2)
    lg.setColor(C.cursor); lg.setLineWidth(2); lg.rectangle("line", x + 1, y + 1, w - 2, h - 2, 3, 3)
  else
    lg.setColor(0.035, 0.010, 0.035); lg.rectangle("fill", x, y, w, h, 3, 3)
    lg.setColor(C.line); lg.setLineWidth(2); lg.rectangle("line", x + 1, y + 1, w - 2, h - 2, 3, 3)
  end
  lg.setLineWidth(1)
  local f = small and A.small or A.font
  lg.setFont(f)
  local tw = f:getWidth(label)
  -- a long label (AUTO SAMPLER) falls back to the small font, then to two lines
  if tw > w - 6 and not small then f = A.small; lg.setFont(f); tw = f:getWidth(label) end
  if tw > w - 6 and label:find(" ") then
    local a, b = label:match("^(%S+)%s+(.+)$")
    lg.setColor(active and { 1, 0.95, 0.55 } or C.text)
    local fh = f:getHeight()
    lg.print(a, floor(x + w / 2 - f:getWidth(a) / 2), floor(y + h / 2 - fh + 1))
    lg.print(b, floor(x + w / 2 - f:getWidth(b) / 2), floor(y + h / 2 - 1))
    return
  end
  lg.setColor(active and { 1, 0.95, 0.55 } or C.text)
  lg.print(label, floor(x + w / 2 - tw / 2), floor(y + h / 2 - f:getHeight() / 2))
end

-- "LABEL [ value ]" readout: orange label, violet-framed black box with yellow text
function W.valueBox(x, y, w, h, label, value)
  local lg = love.graphics
  local C = A.COL
  lg.setFont(A.font)
  local lw = label and (A.font:getWidth(label) + 8) or 0
  if label then lg.setColor(C.label); lg.print(label, x, floor(y + h / 2 - 8)) end
  local bx, bw = x + lw, w - lw
  if bw < 12 then return end
  lg.setColor(0.035, 0.010, 0.035); lg.rectangle("fill", bx, y, bw, h, 3, 3)
  lg.setColor(C.line); lg.rectangle("line", bx + 0.5, y + 0.5, bw - 1, h - 1, 3, 3)
  local t = value
  while #t > 1 and A.font:getWidth(t) > bw - 12 do t = t:sub(1, -2) end
  lg.setColor(C.text); lg.print(t, bx + 6, floor(y + h / 2 - 8))
end

-- small green scope (header)
function W.miniScope(x, y, w, h, L, R, n, text)
  local lg = love.graphics
  W.frameRect(x, y, w, h, 2)
  lg.setColor(0.015, 0.055, 0.020); lg.rectangle("fill", x + 2, y + 2, w - 4, h - 4)
  local g = W.GREEN
  lg.setColor(g[1], g[2], g[3], 0.12)
  for k = 1, 3 do local gx = floor(x + w * k / 4) + 0.5; lg.line(gx, y + 2, gx, y + h - 2) end
  lg.line(x + 2, floor(y + h / 2) + 0.5, x + w - 2, floor(y + h / 2) + 0.5)
  if #L >= n and w > 8 then
    local pts = {}
    for k = 0, w - 7 do
      local i = floor(k / (w - 6) * (n - 1)) + 1
      pts[#pts + 1] = x + 3 + k
      pts[#pts + 1] = y + h / 2 - max(-1, min(1, (L[i] + R[i]) * 0.5)) * (h - 8) * 0.45
    end
    W.glowLine(pts, W.AMBER, 0.9)
  end
  if text then
    lg.setFont(A.small); lg.setColor(g[1], g[2], g[3], 0.9); lg.print(text, x + 5, y + h - 17)
  end
end

-- CPU meter (top of the header scope): a thin LED bar (green, amber past 60%, red past 85%) with the slowest
-- buffer as a tick, and "CPU nn%" at the right
function W.cpuMeter(x, y, w, load, peak)
  local lg = love.graphics
  local g = W.GREEN
  local function col(v)
    if v >= 0.85 then return { 1, 0.25, 0.15 } elseif v >= 0.6 then return W.AMBER end
    return g
  end
  local txt = string.format("CPU %d%%", floor((load or 0) * 100 + 0.5))
  lg.setFont(A.small)
  local tw = A.small:getWidth(txt)
  local bw = max(8, w - tw - 6)
  local segs = max(4, floor(bw / 5))
  for k = 0, segs - 1 do
    local v = (k + 1) / segs
    local c = col(v)
    local lit = (load or 0) >= v - 0.5 / segs
    lg.setColor(c[1], c[2], c[3], lit and 0.95 or 0.15)
    lg.rectangle("fill", x + k * bw / segs, y + 1, bw / segs - 1, 4)
  end
  if peak and peak > 0 then
    local px = x + min(1, peak) * bw
    local c = col(peak)
    lg.setColor(c[1], c[2], c[3], 0.9); lg.rectangle("fill", px - 1, y, 2, 6)
  end
  local c = col(load or 0)
  lg.setColor(c[1], c[2], c[3], 0.9)
  lg.print(txt, x + w - tw, y - 2)
end

------------------------------------------------------------------ knob

local START, SWEEP = 0.75 * pi, 1.5 * pi

-- frac 0..1; opts: label, value, selected, dim, bipolar
-- maroon knob with a gold rim and an orange pointer; the tick ring lights up to the value
function W.knob(cx, cy, r, frac, opts)
  local lg = love.graphics
  local C = A.COL
  frac = max(0, min(1, frac))
  local dim = opts.dim
  local ang = START + frac * SWEEP
  local a0 = opts.bipolar and (START + SWEEP / 2) or START
  -- modulated (opts.mod = the live value as a fraction): the lit ring follows it, the pointer stays on the set value
  local mang = opts.mod and (START + max(0, min(1, opts.mod)) * SWEEP)
  local ring = mang or ang
  local lo, hi = min(a0, ring), max(a0, ring)
  -- tick ring
  local NT = 22
  lg.setLineWidth(2)
  for k = 0, NT do
    local a = START + k / NT * SWEEP
    local lit = not dim and a >= lo - 0.01 and a <= hi + 0.01 and hi - lo > 0.01
    local long = k == 0 or k == NT or k == NT / 2
    local r1, r2 = r + 4, r + (long and 10 or 8)
    if W.rack then
      -- printed scale on the faceplate: white marks, lit ones amber
      if lit then
        if mang then lg.setColor(1.0, 0.92, 0.55) else lg.setColor(1.0, 0.62, 0.12) end
      elseif dim then lg.setColor(1, 1, 1, 0.12)
      else lg.setColor(0.92, 0.90, 0.85, long and 0.75 or 0.45) end
      if not long and not lit then r2 = r + 6 end
    elseif lit then
      if mang then lg.setColor(1.0, 0.95, 0.55) else lg.setColor(1.0, 0.80, 0.22) end
    elseif dim then lg.setColor(0.45, 0.20, 0.10, 0.35)
    else lg.setColor(0.70, 0.30, 0.06, 0.75) end
    lg.line(cx + cos(a) * r1, cy + sin(a) * r1, cx + cos(a) * r2, cy + sin(a) * r2)
  end
  if mang then
    -- a glowing dot at the exact modulated position
    lg.setColor(1.0, 0.95, 0.55, 0.35); lg.circle("fill", cx + cos(mang) * (r + 7), cy + sin(mang) * (r + 7), 4.5)
    lg.setColor(1.0, 1.0, 0.80); lg.circle("fill", cx + cos(mang) * (r + 7), cy + sin(mang) * (r + 7), 2.2)
  end
  lg.setLineWidth(1)
  if W.rack then
    -- black knob: metal skirt, ridged cap, white pointer line
    lg.setColor(0, 0, 0, 0.6); lg.circle("fill", cx + 1, cy + 3, r + 1.5)
    lg.setColor(0.04, 0.04, 0.045); lg.circle("fill", cx, cy, r + 1)
    lg.setColor(0.50, 0.50, 0.54); lg.circle("fill", cx, cy, r)
    lg.setColor(0.72, 0.72, 0.76); lg.arc("fill", cx, cy, r, pi * 1.05, pi * 1.75)
    lg.setColor(0.08, 0.08, 0.09); lg.circle("fill", cx, cy, r * 0.80)
    if r >= 9 then
      lg.setColor(0, 0, 0, 0.75)
      for k = 0, 23 do
        local a = k / 24 * pi * 2
        lg.line(cx + cos(a) * r * 0.66, cy + sin(a) * r * 0.66, cx + cos(a) * r * 0.80, cy + sin(a) * r * 0.80)
      end
    end
    lg.setColor(0.17, 0.17, 0.19); lg.circle("fill", cx, cy, r * 0.62)
    lg.setColor(0.80, 0.80, 0.84, 0.55); lg.setLineWidth(1.2); lg.arc("line", "open", cx, cy, r * 0.62, pi * 0.95, pi * 1.85)
    lg.setColor(0, 0, 0, 0.6); lg.arc("line", "open", cx, cy, r * 0.62, pi * 1.95, pi * 2.85); lg.setLineWidth(1)
    lg.setColor(0.24, 0.24, 0.26); lg.circle("fill", cx - r * 0.12, cy - r * 0.14, r * 0.40)
    lg.setColor(1, 1, 1, 0.10); lg.circle("fill", cx - r * 0.22, cy - r * 0.26, r * 0.18)
    local px1, py1 = cx + cos(ang) * r * 0.20, cy + sin(ang) * r * 0.20
    local px2, py2 = cx + cos(ang) * r * 0.98, cy + sin(ang) * r * 0.98
    lg.setLineWidth(4); lg.setColor(0, 0, 0, 0.8); lg.line(px1, py1, px2, py2)
    lg.setLineWidth(2); lg.setColor(dim and { 0.45, 0.45, 0.45 } or { 0.97, 0.96, 0.92 }); lg.line(px1, py1, px2, py2)
    lg.setLineWidth(1)
  else
  -- body: shadow, dark rim, maroon dome with a warm highlight
  lg.setColor(0, 0, 0, 0.55); lg.circle("fill", cx + 1, cy + 3, r + 1)
  lg.setColor(0.10, 0.02, 0.02); lg.circle("fill", cx, cy, r + 1)
  lg.setColor(0.62, 0.30, 0.08); lg.circle("line", cx, cy, r)
  lg.setColor(0.26, 0.08, 0.06); lg.circle("fill", cx, cy, r - 1)
  lg.setColor(0.36, 0.13, 0.09); lg.circle("fill", cx - r * 0.08, cy - r * 0.10, r * 0.80)
  lg.setColor(0.46, 0.19, 0.12); lg.circle("fill", cx - r * 0.18, cy - r * 0.22, r * 0.50)
  lg.setColor(1, 0.75, 0.55, 0.12); lg.circle("fill", cx - r * 0.30, cy - r * 0.34, r * 0.24)
  -- pointer
  local px1, py1 = cx + cos(ang) * r * 0.12, cy + sin(ang) * r * 0.12
  local px2, py2 = cx + cos(ang) * r * 0.92, cy + sin(ang) * r * 0.92
  lg.setLineWidth(4); lg.setColor(dim and { 0.35, 0.15, 0.08 } or { 0.80, 0.25, 0.03 }); lg.line(px1, py1, px2, py2)
  lg.setLineWidth(2); lg.setColor(dim and C.dim2 or { 1.0, 0.82, 0.30 }); lg.line(px1, py1, px2, py2)
  lg.setLineWidth(1)
  end
  if opts.selected then
    lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.95); lg.setLineWidth(2)
    lg.circle("line", cx, cy, r + 14); lg.setLineWidth(1)
    if A.ctlEdit then                        -- edit mode (tap A): a blinking white ring
      lg.setColor(1, 1, 1, W.blink()); lg.setLineWidth(3)
      lg.circle("line", cx, cy, r + 10); lg.setLineWidth(1)
    end
  end
  -- modulation ring (opts.modArc = { lo, hi, now } as fractions): green, outside the selection ring.
  -- Dim = the range the modulation reaches, bright = from the set value to where it is now.
  local ma = opts.modArc
  if ma and not dim then
    local G = W.GREEN
    local R = r + 19
    local a1, a2, an = START + ma[1] * SWEEP, START + ma[2] * SWEEP, START + max(0, min(1, ma[3])) * SWEEP
    lg.setLineWidth(3)
    lg.setColor(G[1], G[2], G[3], 0.25); lg.arc("line", "open", cx, cy, R, a1, a2)
    if abs(an - ang) > 0.01 then
      lg.setColor(G[1], G[2], G[3], 0.95); lg.arc("line", "open", cx, cy, R, min(ang, an), max(ang, an))
    end
    lg.setLineWidth(1)
    lg.setColor(G[1], G[2], G[3], 0.3); lg.circle("fill", cx + cos(an) * R, cy + sin(an) * R, 5)
    lg.setColor(0.8, 1, 0.75); lg.circle("fill", cx + cos(an) * R, cy + sin(an) * R, 2.5)
  end
  -- label and value
  lg.setFont(A.small)
  if opts.label then
    local lw = A.small:getWidth(opts.label)
    lg.setColor(opts.selected and C.cursor or (dim and C.dim2 or (W.rack and W.RACK_TEXT or C.text)))
    lg.print(opts.label, floor(cx - lw / 2), cy + r + 15)
  end
  if opts.value then
    local vw = A.small:getWidth(opts.value)
    lg.setColor(dim and C.dim2 or (opts.mod and { 1.0, 0.95, 0.55 } or (W.rack and { 1.0, 0.86, 0.55 } or C.label)))
    lg.print(opts.value, floor(cx - vw / 2), cy + r + 29)
  end
end

------------------------------------------------------------------ fader

-- vertical fader; slot from y to y + h. opts: label, value, selected, dim
function W.fader(cx, y, h, frac, opts)
  local lg = love.graphics
  local C = A.COL
  frac = max(0, min(1, frac))
  for k = 0, 10 do
    local ty = y + h * k / 10
    lg.setColor(C.dim[1], C.dim[2], C.dim[3], 0.7)
    local l = k % 5 == 0 and 9 or 5
    lg.line(cx - 20, ty, cx - 20 + l, ty); lg.line(cx + 20 - l, ty, cx + 20, ty)
  end
  lg.setColor(0, 0, 0); lg.rectangle("fill", cx - 3, y - 4, 6, h + 8, 3, 3)
  lg.setColor(C.accent[1], C.accent[2], C.accent[3], opts.dim and 0.2 or 0.55)
  lg.rectangle("fill", cx - 1, y + h * (1 - frac), 2, h * frac)
  local cy = y + h * (1 - frac)
  lg.setColor(0, 0, 0, 0.5); lg.rectangle("fill", cx - 15, cy - 7, 32, 17, 2, 2)
  lg.setColor(0.34, 0.12, 0.08); lg.rectangle("fill", cx - 16, cy - 9, 32, 18, 2, 2)
  lg.setColor(0.50, 0.20, 0.11); lg.rectangle("fill", cx - 16, cy - 9, 32, 8, 2, 2)
  lg.setColor(0.10, 0.02, 0.02)
  lg.line(cx - 12, cy - 3, cx + 12, cy - 3); lg.line(cx - 12, cy + 3, cx + 12, cy + 3)
  lg.setColor(opts.selected and C.cursor or { 1.0, 0.70, 0.20 }); lg.rectangle("fill", cx - 14, cy - 1, 28, 2)
  if opts.selected then lg.setColor(C.cursor); lg.rectangle("line", cx - 19.5, cy - 11.5, 39, 23, 3, 3) end
  if opts.selected and A.ctlEdit then
    lg.setColor(1, 1, 1, W.blink()); lg.setLineWidth(2); lg.rectangle("line", cx - 22, cy - 14, 44, 28, 3, 3)
    lg.setLineWidth(1)
  end
  lg.setFont(A.small)
  local lw = A.small:getWidth(opts.label)
  lg.setColor(opts.selected and C.cursor or (opts.dim and C.dim2 or C.text))
  lg.print(opts.label, floor(cx - lw / 2), y - 26)
  local vw = A.small:getWidth(opts.value)
  lg.setColor(opts.dim and C.dim2 or C.label)
  lg.print(opts.value, floor(cx - vw / 2), y + h + 10)
end

------------------------------------------------------------------ LED button

function W.ledButton(x, y, w, h, label, on, opts)
  local lg = love.graphics
  local C = A.COL
  opts = opts or {}
  lg.setColor(0, 0, 0, 0.5); lg.rectangle("fill", x + 1, y + 2, w, h, 3, 3)
  if W.rack then
    -- grey plastic button, lighter top half; lit: a warm glow over it
    lg.setColor(0.06, 0.06, 0.07); lg.rectangle("fill", x, y, w, h, 3, 3)
    if on then
      -- lit segment: red, like a selected switch on a hardware unit
      lg.setColor(0.68, 0.08, 0.07); lg.rectangle("fill", x + 1, y + 1, w - 2, h - 2, 3, 3)
      lg.setColor(0.90, 0.22, 0.14); lg.rectangle("fill", x + 2, y + 2, w - 4, h / 2 - 2, 2, 2)
      lg.setColor(1, 0.45, 0.25, 0.25); lg.rectangle("line", x - 0.5, y - 0.5, w + 1, h + 1, 4, 4)
    else
      lg.setColor(0.27, 0.27, 0.29); lg.rectangle("fill", x + 1, y + 1, w - 2, h - 2, 3, 3)
      lg.setColor(1, 1, 1, 0.07); lg.rectangle("fill", x + 2, y + 2, w - 4, h / 2 - 2, 2, 2)
    end
    lg.setColor(0, 0, 0, 0.35); lg.line(x + 3, y + h - 1.5, x + w - 3, y + h - 1.5)
  elseif on then
    lg.setColor(0.55, 0.05, 0.06); lg.rectangle("fill", x, y, w, h, 3, 3)
    lg.setColor(0.78, 0.12, 0.09); lg.rectangle("fill", x + 2, y + 2, w - 4, h / 2 - 2, 2, 2)
  else
    lg.setColor(0.045, 0.014, 0.045); lg.rectangle("fill", x, y, w, h, 3, 3)
    lg.setColor(1, 1, 1, 0.04); lg.rectangle("fill", x + 2, y + 2, w - 4, h / 2 - 2, 2, 2)
  end
  lg.setLineWidth(opts.selected and 2 or 1.5)
  if not W.rack or opts.selected then
    lg.setColor(opts.selected and C.cursor or (on and { 1.0, 0.62, 0.12 } or C.line))
    lg.rectangle("line", x + 1, y + 1, w - 2, h - 2, 3, 3)
  end
  if opts.selected and A.ctlEdit then
    lg.setColor(1, 1, 1, W.blink()); lg.rectangle("line", x - 1.5, y - 1.5, w + 3, h + 3, 4, 4)
  end
  lg.setLineWidth(1)
  -- square LED
  local lx = floor(x + w / 2)
  if W.rack then
    -- round LED
    if on then
      lg.setColor(1, 0.45, 0.08, 0.35); lg.circle("fill", lx, y + 6.5, 5)
      lg.setColor(1, 0.70, 0.20); lg.circle("fill", lx, y + 6.5, 2.6)
    else
      lg.setColor(0.12, 0.04, 0.03); lg.circle("fill", lx, y + 6.5, 2.6)
    end
  elseif on then
    lg.setColor(1, 0.55, 0.10, 0.35); lg.rectangle("fill", lx - 5, y + 2, 10, 9)
    lg.setColor(1, 0.82, 0.25); lg.rectangle("fill", lx - 3, y + 4, 6, 5)
  else
    lg.setColor(0.30, 0.05, 0.04); lg.rectangle("fill", lx - 3, y + 4, 6, 5)
  end
  if h > 36 then
    lg.setFont(A.font)
    local t = label:upper()
    local tw = A.font:getWidth(t)
    lg.setColor(opts.dim and C.dim2 or ((on or opts.selected) and { 1, 0.92, 0.45 } or C.text))
    lg.print(t, floor(lx - tw / 2), floor(y + h / 2 - 6))
  else
    lg.setFont(A.small)
    local tw = A.small:getWidth(label)
    lg.setColor(opts.dim and C.dim2 or (on and { 1, 0.92, 0.45 } or (W.rack and W.RACK_TEXT or C.text)))
    lg.print(label, floor(lx - tw / 2), y + h - 16)
  end
end

------------------------------------------------------------------ LCD

local lcdFont

-- called when the window scale changes: fonts and CRT canvases are remade at the new resolution
local canvases = {}
function W.setScale(sc)
  W.scale = sc
  lcdFont = nil
  canvases = {}
end
local LCD_BG = { 0.020, 0.075, 0.025 }
local LCD_INK = { 0.55, 1.00, 0.30 }

-- bronze monitor bezel with corner screws (LCDs and CRTs)
local function bezel(x, y, w, h, rad)
  local lg = love.graphics
  lg.setColor(0, 0, 0, 0.55); lg.rectangle("fill", x + 2, y + 3, w, h, rad, rad)
  lg.setColor(0.16, 0.07, 0.03); lg.rectangle("fill", x, y, w, h, rad, rad)
  lg.setColor(0.52, 0.30, 0.17); lg.rectangle("fill", x + 1, y + 1, w - 2, h - 2, rad, rad)
  lg.setColor(0.66, 0.42, 0.25); lg.rectangle("fill", x + 3, y + 2, w - 6, h * 0.42, rad, rad)
  lg.setColor(0.46, 0.26, 0.14); lg.rectangle("fill", x + 3, y + h * 0.36, w - 6, h * 0.64 - 3, rad, rad)
  lg.setColor(1, 0.85, 0.6, 0.18); lg.line(x + rad, y + 2.5, x + w - rad, y + 2.5)
end
W.bezel = bezel
local function screw(x, y)
  local lg = love.graphics
  lg.setColor(0.18, 0.09, 0.04); lg.circle("fill", x, y, 3.2)
  lg.setColor(0.72, 0.50, 0.30); lg.circle("fill", x - 0.4, y - 0.4, 2.3)
  lg.setColor(0.25, 0.12, 0.05); lg.line(x - 1.6, y + 1.6, x + 1.6, y - 1.6)
end
W.screw = screw

-- green-screen character display in a bronze bezel: lines is a list of strings, cols characters each
function W.lcd(x, y, w, h, lines, cols)
  local lg = love.graphics
  lcdFont = lcdFont or lg.newFont("DejaVuSansMono-Bold.ttf", 18, "normal", W.scale or 1)
  bezel(x, y, w, h, 6)
  local sx, sy, sw, sh = x + 8, y + 8, w - 16, h - 16
  lg.setColor(0.01, 0.02, 0.01); lg.rectangle("fill", sx - 2, sy - 2, sw + 4, sh + 4, 5, 5)
  lg.setColor(LCD_BG); lg.rectangle("fill", sx, sy, sw, sh, 4, 4)
  lg.setColor(0.10, 0.30, 0.08, 0.25); lg.rectangle("fill", sx + sw * 0.1, sy + 3, sw * 0.8, sh - 6, 6, 6)
  local cw = floor((sw - 8) / cols)
  local lh = floor((sh - 6) / #lines)
  lg.setFont(lcdFont)
  local fw = lcdFont:getWidth("0")
  for li, text in ipairs(lines) do
    local ly = sy + 3 + (li - 1) * lh
    for k = 1, cols do
      local cx = sx + 4 + (k - 1) * cw
      -- unlit dot-matrix cell
      lg.setColor(LCD_INK[1], LCD_INK[2], LCD_INK[3], 0.05); lg.rectangle("fill", cx + 1, ly + 2, cw - 2, lh - 3)
      local ch = text:sub(k, k)
      if ch ~= "" and ch ~= " " then
        local tx, ty = cx + (cw - fw) / 2, ly + (lh - 22) / 2 + 1
        lg.setColor(LCD_INK[1], LCD_INK[2], LCD_INK[3], 0.28); lg.print(ch, tx + 1, ty); lg.print(ch, tx - 1, ty)
        lg.setColor(0.78, 1.0, 0.55); lg.print(ch, tx, ty)
      end
    end
  end
  -- scanlines
  lg.setColor(0, 0, 0, 0.22)
  for gy = sy + 1, sy + sh, 2 do lg.line(sx, gy, sx + sw, gy) end
  screw(x + 4, y + 4); screw(x + w - 4, y + 4); screw(x + 4, y + h - 4); screw(x + w - 4, y + h - 4)
end

-- one-line green display strip (file names, presets) with optional "<" ">" buttons drawn by the caller
function W.lcdStrip(x, y, w, h, text, dim)
  local lg = love.graphics
  if W.rack then
    lg.setColor(0.02, 0.02, 0.025); lg.rectangle("fill", x, y, w, h, 2, 2)
    lg.setColor(1, 1, 1, 0.14); lg.line(x + 1, y + h - 0.5, x + w - 1, y + h - 0.5)
  else
    lg.setColor(0.45, 0.25, 0.13); lg.rectangle("fill", x, y, w, h, 3, 3)
  end
  lg.setColor(dim and { 0.015, 0.035, 0.015 } or LCD_BG); lg.rectangle("fill", x + 2, y + 2, w - 4, h - 4, 2, 2)
  if W.rack then lg.setColor(0, 0, 0, 0.5); lg.rectangle("fill", x + 2, y + 2, w - 4, 2) end
  lg.setFont(A.font)
  local t = text
  while #t > 1 and A.font:getWidth(t) > w - 14 do t = t:sub(1, -2) end
  local ty = y + (h - 17) / 2
  if dim then lg.setColor(0.22, 0.45, 0.16)
  else
    lg.setColor(LCD_INK[1], LCD_INK[2], LCD_INK[3], 0.25); lg.print(t, x + 8, ty)
    lg.setColor(0.70, 1.0, 0.45)
  end
  lg.print(t, x + 7, ty)
end

------------------------------------------------------------------ CRT

local crtShader, shaderTried
local SHADER = [[
extern float time;
extern vec2 res;
extern float curve;
extern float scan;
extern float bloomAmt;
extern float glitch;     // 0..1: the "old TV" moment (W.glitchAmount): rolling band, strong scanlines, flicker, wobble
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 px) {
  // the bulge is measured in pixels (scaled to the longer side), so wide, flat screens curve as gently
  // as square ones instead of stretching their content sideways
  vec2 a = res / max(res.x, res.y);
  vec2 c = (uv - 0.5) * a;
  float d = dot(c, c);
  vec2 q = uv + c * d * curve / a;
  // a slightly broken tube: the picture wobbles sideways a little
  q.x += glitch * (0.004 * sin(q.y * 38.0 + time * 7.0) + 0.002 * sin(q.y * 170.0 - time * 23.0));
  if (q.x < 0.0 || q.x > 1.0 || q.y < 0.0 || q.y > 1.0) return vec4(0.0, 0.0, 0.0, 1.0);
  vec2 o = 1.0 / res;
  vec3 col = Texel(tex, q).rgb;
  vec3 bloom = Texel(tex, q + vec2(o.x * 2.0, 0.0)).rgb + Texel(tex, q - vec2(o.x * 2.0, 0.0)).rgb
             + Texel(tex, q + vec2(0.0, o.y * 2.0)).rgb + Texel(tex, q - vec2(0.0, o.y * 2.0)).rgb;
  col += bloom * bloomAmt;
  col.r = mix(col.r, Texel(tex, q + vec2(o.x * 1.5, 0.0)).r, 0.5);
  float sc = min(0.85, scan + glitch * 0.5);
  float sl = (1.0 - sc) + sc * sin((q.y * res.y + time * glitch * 14.0) * 3.14159);
  // a slow bright band rolling down the screen, with a dark band behind it
  float roll = fract(q.y * 0.8 - time * 0.35);
  float band = smoothstep(0.0, 0.10, roll) * (1.0 - smoothstep(0.10, 0.32, roll));
  float shade = smoothstep(0.45, 0.6, roll) * (1.0 - smoothstep(0.6, 0.8, roll));
  sl *= 1.0 + glitch * (band * 0.7 - shade * 0.35);
  vec2 e = 0.05 / a * min(a.x, a.y);     // the same edge fade width in pixels on every side
  float edge = smoothstep(0.0, e.x, q.x) * smoothstep(0.0, e.y, q.y)
             * smoothstep(0.0, e.x, 1.0 - q.x) * smoothstep(0.0, e.y, 1.0 - q.y);
  float vig = edge * (1.0 - d * 1.1);
  float flick = 0.975 + 0.025 * sin(time * 47.0)
              - glitch * (0.10 + 0.08 * sin(time * 61.0) + 0.06 * sin(time * 13.0));
  return vec4(col * sl * vig * flick, 1.0) * color;
}
]]

-- The "old TV" moment: every 30 to 60 seconds (random) all CRTs flicker for a few seconds, with a rolling band,
-- stronger scanlines and a small wobble. W.glitchAmount(now) gives 0..1 (it rises fast, holds, fades).
local glitch = {}
W.GLITCH_MIN, W.GLITCH_MAX = 30, 60        -- seconds between two moments
W.GLITCH_DUR = { 2.5, 4.5 }                -- how long one lasts
function W.glitchAmount(now)
  local g = glitch
  if not g.nextAt then g.nextAt = now + W.GLITCH_MIN + math.random() * (W.GLITCH_MAX - W.GLITCH_MIN) end
  if not g.start and now >= g.nextAt then
    g.start = now
    g.dur = W.GLITCH_DUR[1] + math.random() * (W.GLITCH_DUR[2] - W.GLITCH_DUR[1])
  end
  if not g.start then return 0 end
  local t = (now - g.start) / g.dur
  if t >= 1 or t < 0 then
    g.start = nil
    g.nextAt = now + W.GLITCH_MIN + math.random() * (W.GLITCH_MAX - W.GLITCH_MIN)
    return 0
  end
  return math.min(1, t * 6, (1 - t) * 3)
end
-- start a moment now (tests, screenshots); W.glitchReset() forgets the schedule
function W.glitchNow(now) glitch.start, glitch.nextAt = nil, now end
function W.glitchReset() glitch = {} end

local function crtCanvas(w, h)
  local key = w .. "x" .. h
  local c = canvases[key]
  if not c then c = love.graphics.newCanvas(w, h, { dpiscale = W.scale or 1 }); canvases[key] = c end
  return c
end

-- glowing phosphor trace
function W.glowLine(pts, col, alpha)
  local lg = love.graphics
  if #pts < 4 then return end
  alpha = alpha or 1
  lg.setLineJoin("bevel")
  lg.setColor(col[1], col[2], col[3], 0.07 * alpha); lg.setLineWidth(8); lg.line(pts)
  lg.setColor(col[1], col[2], col[3], 0.20 * alpha); lg.setLineWidth(4); lg.line(pts)
  lg.setColor(col[1] * 0.6 + 0.4, col[2] * 0.6 + 0.4, col[3] * 0.6 + 0.4, alpha); lg.setLineWidth(1.6); lg.line(pts)
  lg.setLineWidth(1)
end

function W.glowDot(x, y, col)
  local lg = love.graphics
  lg.setColor(col[1], col[2], col[3], 0.15); lg.circle("fill", x, y, 9)
  lg.setColor(col[1], col[2], col[3], 0.4); lg.circle("fill", x, y, 5)
  lg.setColor(1, 1, 1); lg.circle("fill", x, y, 2.2)
end

-- graticule (scope grid) in the phosphor colour
function W.graticule(w, h, col, nx, ny)
  local lg = love.graphics
  lg.setColor(col[1] * 0.5, col[2], col[3] * 0.5, 0.20)
  for k = 1, nx - 1 do local gx = floor(w * k / nx) + 0.5; lg.line(gx, 0, gx, h) end
  for k = 1, ny - 1 do local gy = floor(h * k / ny) + 0.5; lg.line(0, gy, w, gy) end
  lg.setColor(col[1] * 0.5, col[2], col[3] * 0.5, 0.32)
  lg.line(0, floor(h / 2) + 0.5, w, floor(h / 2) + 0.5)
end

-- an 80s monitor: bezel, curved glass, scanlines, glow. drawFn(w, h) draws in screen space 0..w, 0..h.
-- opts (optional): curve (default 0.24), scan (0.26), bloom (0.2). Lower curve for clickable lists.
-- Returns the screen rectangle sx, sy, sw, sh (add sx, sy to content coordinates for mouse regions).
function W.crt(x, y, w, h, label, col, drawFn, opts)
  opts = opts or {}
  local lg = love.graphics
  local C = A.COL
  -- bronze case and screen recess
  bezel(x, y, w, h, 12)
  local sx, sy, sw, sh = x + 14, y + 12, w - 28, h - 42
  lg.setColor(0.02, 0.02, 0.015); lg.rectangle("fill", sx - 5, sy - 5, sw + 10, sh + 10, 16, 16)
  lg.setColor(0.30, 0.16, 0.08); lg.rectangle("line", sx - 5.5, sy - 5.5, sw + 11, sh + 11, 16, 16)
  -- content
  local cv = crtCanvas(sw, sh)
  local prev = lg.getCanvas()
  lg.push("all")
  lg.setCanvas(cv)
  lg.origin()
  if opts.bg then lg.clear(opts.bg[1], opts.bg[2], opts.bg[3], 1) else lg.clear(0.012, 0.060, 0.022, 1) end
  drawFn(sw, sh)
  lg.pop()
  lg.setCanvas(prev)
  if not shaderTried then
    shaderTried = true
    local ok, sh2 = pcall(lg.newShader, SHADER)
    if ok and sh2 then crtShader = sh2 end
  end
  lg.setColor(1, 1, 1)
  if crtShader then
    pcall(crtShader.send, crtShader, "time", love.timer.getTime())
    pcall(crtShader.send, crtShader, "res", { sw * (W.scale or 1), sh * (W.scale or 1) })
    pcall(crtShader.send, crtShader, "curve", opts.curve or 0.24)
    pcall(crtShader.send, crtShader, "scan", opts.scan or 0.26)
    pcall(crtShader.send, crtShader, "bloomAmt", opts.bloom or 0.2)
    pcall(crtShader.send, crtShader, "glitch", W.glitchAmount(love.timer.getTime()))
    lg.setShader(crtShader)
    lg.draw(cv, sx, sy)
    lg.setShader()
  else
    lg.draw(cv, sx, sy)
    local gl = W.glitchAmount(love.timer.getTime())
    lg.setColor(0, 0, 0, 0.28 + gl * 0.3)
    for yy = sy, sy + sh, 3 do lg.line(sx, yy + 0.5, sx + sw, yy + 0.5) end
  end
  -- glass: rounded mask edge and reflection
  lg.setColor(0.03, 0.03, 0.03); lg.setLineWidth(6)
  lg.rectangle("line", sx - 2, sy - 2, sw + 4, sh + 4, 16, 16)
  lg.setLineWidth(1)
  lg.setColor(1, 1, 1, 0.045)
  lg.polygon("fill", sx + 6, sy + 6, sx + sw * 0.55, sy + 6, sx + 6, sy + sh * 0.45)
  -- name plate, speaker grille, power LED and two amber lamps
  lg.setFont(A.small)
  local by = y + h - 24
  lg.setColor(1, 0.85, 0.6, 0.25); lg.print(label, x + 17, by + 1)
  lg.setColor(0.16, 0.06, 0.02); lg.print(label, x + 16, by)
  local gx1 = x + 22 + A.small:getWidth(label) + 10
  local gx2 = x + w - 54
  if gx2 - gx1 > 30 then
    lg.setColor(0.18, 0.08, 0.03); lg.rectangle("fill", gx1, by + 2, gx2 - gx1, 10, 4, 4)
    lg.setColor(0.40, 0.22, 0.12)
    for gx = gx1 + 6, gx2 - 6, 7 do lg.rectangle("fill", gx, by + 5, 3, 4, 1, 1) end
  end
  lg.setColor(col[1], col[2], col[3], 0.3); lg.circle("fill", x + w - 44, by + 7, 5)
  lg.setColor(col); lg.circle("fill", x + w - 44, by + 7, 2.5)
  for k = 0, 1 do
    local lx = x + w - 30 + k * 11
    lg.setColor(1, 0.45, 0.05, 0.35); lg.circle("fill", lx, by + 7, 5.5)
    lg.setColor(1, 0.62, 0.15); lg.circle("fill", lx, by + 7, 3.5)
    lg.setColor(1, 0.95, 0.7); lg.circle("fill", lx - 1, by + 6, 1.2)
  end
  screw(x + 7, y + 7); screw(x + w - 7, y + 7); screw(x + 7, y + h - 7); screw(x + w - 7, y + h - 7)
  return sx, sy, sw, sh
end

-- flat monitor screen drawn straight to the screen (for content that needs exact mouse positions):
-- W.screenBack before the content, W.screenFront after it (scanlines, glass, rounded frame)
function W.screenBack(x, y, w, h)
  local lg = love.graphics
  lg.setColor(0.24, 0.10, 0.24); lg.rectangle("fill", x - 6, y - 6, w + 12, h + 12, 6, 6)
  lg.setColor(0.40, 0.20, 0.42); lg.rectangle("line", x - 5.5, y - 5.5, w + 11, h + 11, 6, 6)
  lg.setColor(0.022, 0.008, 0.022); lg.rectangle("fill", x, y, w, h, 4, 4)
end

function W.screenFront(x, y, w, h)
  local lg = love.graphics
  lg.setColor(0, 0, 0, 0.12)
  for yy = y + 1, y + h, 3 do lg.line(x, yy + 0.5, x + w, yy + 0.5) end
  lg.setColor(0.08, 0.02, 0.08); lg.setLineWidth(3)
  lg.rectangle("line", x - 1, y - 1, w + 2, h + 2, 5, 5)
  lg.setLineWidth(1)
end

-- segmented LED level meter (bottom to top); level 0..1
function W.ledMeter(x, y, w, h, level, segs)
  local lg = love.graphics
  segs = segs or 20
  lg.setColor(0.03, 0.02, 0.015); lg.rectangle("fill", x - 2, y - 2, w + 4, h + 4, 2, 2)
  local sh = h / segs
  local lit = floor(level * segs + 0.5)
  for k = 1, segs do
    local sy = y + h - k * sh
    local t = k / segs
    local col = t > 0.85 and { 1, 0.18, 0.1 } or (t > 0.62 and { 1, 0.82, 0.12 } or { 0.30, 0.95, 0.18 })
    if k <= lit then
      lg.setColor(col[1], col[2], col[3], 0.3); lg.rectangle("fill", x - 1, sy - 0.5, w + 2, sh + 0.5)
      lg.setColor(col)
    else
      lg.setColor(col[1] * 0.18, col[2] * 0.18, col[3] * 0.18)
    end
    lg.rectangle("fill", x, sy + 1, w, sh - 1.5)
  end
end

-- small hardware button with a left / right triangle (dir -1 / 1); the caller adds the mouse region
function W.stepButton(x, y, w, h, dir, dim)
  local lg = love.graphics
  local C = A.COL
  if W.rack then
    lg.setColor(0.06, 0.06, 0.07); lg.rectangle("fill", x, y, w, h, 3, 3)
    lg.setColor(0.27, 0.27, 0.29); lg.rectangle("fill", x + 1, y + 1, w - 2, h - 2, 3, 3)
    lg.setColor(1, 1, 1, 0.07); lg.rectangle("fill", x + 2, y + 2, w - 4, h / 2 - 2, 2, 2)
    lg.setColor(dim and { 0.45, 0.45, 0.45 } or W.RACK_TEXT)
  else
    lg.setColor(0.045, 0.014, 0.045); lg.rectangle("fill", x, y, w, h, 3, 3)
    lg.setColor(C.line); lg.setLineWidth(1.5); lg.rectangle("line", x + 1, y + 1, w - 2, h - 2, 3, 3); lg.setLineWidth(1)
    lg.setColor(dim and C.dim2 or { 1.0, 0.80, 0.15 })
  end
  local cx, cy = x + w / 2, y + h / 2
  if dir < 0 then lg.polygon("fill", cx + 4, cy - 5, cx + 4, cy + 5, cx - 4, cy)
  else lg.polygon("fill", cx - 4, cy - 5, cx - 4, cy + 5, cx + 4, cy) end
end

------------------------------------------------------------------ piano

-- ivory keyboard: nOct octaves from baseNote (a C). lit[note] = true lights a key; mark = the preview note.
-- Returns keyAt(mx, my) -> note or nil.
local WHITE = { 0, 2, 4, 5, 7, 9, 11 }
local BLACK = { [1] = 0, [3] = 1, [6] = 3, [8] = 4, [10] = 5 }   -- semitone -> white key it sits after (0-based)
function W.piano(x, y, w, h, baseNote, nOct, lit, mark)
  local lg = love.graphics
  local nW = nOct * 7
  local kw = w / nW
  local bh, bw = floor(h * 0.60), kw * 0.62
  lg.setColor(0.06, 0.01, 0.02); lg.rectangle("fill", x - 2, y - 2, w + 4, h + 4, 2, 2)
  for i = 0, nW - 1 do
    local note = baseNote + floor(i / 7) * 12 + WHITE[i % 7 + 1]
    local kx = x + i * kw
    local on = lit and lit[note]
    if on then lg.setColor(1.0, 0.62, 0.16) else lg.setColor(0.93, 0.85, 0.66) end
    lg.rectangle("fill", kx + 0.5, y, kw - 1, h, 0, 0, 2)
    if on then lg.setColor(1.0, 0.86, 0.40) else lg.setColor(1.0, 0.96, 0.84) end
    lg.rectangle("fill", kx + 1.5, y + 2, kw - 4, h - 8)
    lg.setColor(0.55, 0.40, 0.25); lg.rectangle("fill", kx + 0.5, y + h - 5, kw - 1, 5)
    lg.setColor(0, 0, 0, 0.35); lg.rectangle("fill", kx + 0.5, y, kw - 1, 3)
    if note == mark then
      lg.setColor(0.85, 0.15, 0.08); lg.rectangle("fill", kx + kw / 2 - 3, y + h - 13, 6, 6)
    end
    if i % 7 == 0 and kw >= 14 then
      lg.setFont(A.small); lg.setColor(0.45, 0.30, 0.18)
      local t = "C" .. floor(note / 12)
      lg.print(t, floor(kx + kw / 2 - A.small:getWidth(t) / 2), y + h - 22)
    end
  end
  for o = 0, nOct - 1 do
    for semi, after in pairs(BLACK) do
      local note = baseNote + o * 12 + semi
      local kx = x + (o * 7 + after + 1) * kw - bw / 2
      local on = lit and lit[note]
      lg.setColor(0.04, 0.01, 0.01); lg.rectangle("fill", kx - 1, y, bw + 2, bh + 2, 0, 0, 2)
      lg.setColor(on and { 0.95, 0.45, 0.08 } or { 0.16, 0.08, 0.07 }); lg.rectangle("fill", kx, y, bw, bh, 0, 0, 2)
      lg.setColor(on and { 1, 0.75, 0.3 } or { 0.34, 0.22, 0.18 }); lg.rectangle("fill", kx + 2, y + 2, bw - 4, bh - 8)
      if note == mark then lg.setColor(0.95, 0.2, 0.1); lg.rectangle("fill", kx + bw / 2 - 2, y + bh - 10, 4, 4) end
    end
  end
  lg.setColor(0, 0, 0, 0.45); lg.rectangle("fill", x, y, w, 2)
  return function(mx, my)
    if mx < x or mx >= x + w or my < y or my >= y + h then return nil end
    if my < y + bh then
      for o = 0, nOct - 1 do
        for semi, after in pairs(BLACK) do
          local kx = x + (o * 7 + after + 1) * kw - bw / 2
          if mx >= kx and mx < kx + bw then return baseNote + o * 12 + semi end
        end
      end
    end
    local i = floor((mx - x) / kw)
    return baseNote + floor(i / 7) * 12 + WHITE[i % 7 + 1]
  end
end

-- edit-mode blink (0.15..1), 2.5 times a second
function W.blink() return (love.timer.getTime() * 2.5) % 1 < 0.55 and 1 or 0.15 end

-- phosphor text inside a CRT
function W.crtText(text, x, y, col, alpha)
  local lg = love.graphics
  lg.setFont(A.small)
  lg.setColor(col[1], col[2], col[3], 0.25 * (alpha or 1)); lg.print(text, x + 1, y)
  lg.setColor(col[1] * 0.7 + 0.3, col[2] * 0.7 + 0.3, col[3] * 0.7 + 0.3, alpha or 1); lg.print(text, x, y)
end

return W
