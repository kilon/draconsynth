-- widgets.lua : 80s hardware look - knobs, faders, LED buttons, backlit character LCD, CRT monitors.
-- Pure drawing helpers; screens add the mouse regions (A.hit) themselves.
local A = require("app")

local W = {}
local floor, min, max, sin, cos, pi = math.floor, math.min, math.max, math.sin, math.cos, math.pi

W.AMBER = { 1.00, 0.66, 0.18 }
W.GREEN = { 0.35, 1.00, 0.45 }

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

-- vertical tail scales (column borders in the tracker)
function W.tail(x, y1, y2, alpha)
  local lg = love.graphics
  alpha = alpha or 0.5
  local k = 0
  for y = y1, y2 - 6, 9 do
    local shade = (k % 2 == 0) and 1 or 0.75
    lg.setColor(0.55 * shade, 0.22 * shade, 0.06 * shade, alpha)
    lg.rectangle("fill", x - 2, y, 4, 7, 2, 2)
    lg.setColor(1, 0.6, 0.2, alpha * 0.35); lg.line(x - 1, y + 1, x + 1, y + 1)
    k = k + 1
  end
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

-- dark brushed-metal panel with a silkscreened title and corner screws
function W.panel(x, y, w, h, title)
  local lg = love.graphics
  local C = A.COL
  lg.setColor(0.105, 0.075, 0.055); lg.rectangle("fill", x, y, w, h, 4, 4)
  lg.setColor(1, 1, 1, 0.025)
  for yy = y + 2, y + h - 2, 3 do lg.line(x + 3, yy, x + w - 3, yy) end
  lg.setColor(0, 0, 0, 0.5); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 4, 4)
  lg.setColor(C.line[1], C.line[2], C.line[3], 0.6); lg.line(x + 4, y + 1.5, x + w - 4, y + 1.5)
  for _, p in ipairs({ { x + 7, y + 7 }, { x + w - 7, y + 7 }, { x + 7, y + h - 7 }, { x + w - 7, y + h - 7 } }) do
    lg.setColor(0.30, 0.26, 0.22); lg.circle("fill", p[1], p[2], 3)
    lg.setColor(0.10, 0.08, 0.06); lg.line(p[1] - 2, p[2] - 2, p[1] + 2, p[2] + 2)
  end
  if title then
    local tw
    if A.goth then
      tw = W.fireText(W.titleCase(title), x + 14, y + 1, A.goth)
    else
      lg.setFont(A.small); tw = A.small:getWidth(title)
      lg.setColor(C.accent); lg.print(title, x + 16, y + 6)
    end
    lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.45)
    lg.line(x + 22 + tw, y + 15.5, x + w - 16, y + 15.5)
    W.spines(x + 24 + tw, x + w - 18, y + 15, 5, -1, 0.8)
  end
  W.horn(x + 2, y + 2, 1, -1, 6); W.horn(x + w - 2, y + 2, -1, -1, 6)
end

------------------------------------------------------------------ knob

local START, SWEEP = 0.75 * pi, 1.5 * pi

-- frac 0..1; opts: label, value, selected, dim, bipolar
function W.knob(cx, cy, r, frac, opts)
  local lg = love.graphics
  local C = A.COL
  frac = max(0, min(1, frac))
  local dim = opts.dim
  local ang = START + frac * SWEEP
  -- scale dots
  for k = 0, 10 do
    local a = START + k / 10 * SWEEP
    lg.setColor(C.dim[1], C.dim[2], C.dim[3], dim and 0.3 or 0.8)
    lg.circle("fill", cx + cos(a) * (r + 11), cy + sin(a) * (r + 11), k % 5 == 0 and 1.8 or 1.1)
  end
  -- LED value ring
  lg.setLineWidth(3)
  lg.setColor(0.05, 0.03, 0.02); lg.arc("line", "open", cx, cy, r + 5, START, START + SWEEP, 32)
  if not dim then
    local a0 = opts.bipolar and (START + SWEEP / 2) or START
    local lo, hi = min(a0, ang), max(a0, ang)
    if hi - lo > 0.01 then
      lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.25); lg.setLineWidth(6)
      lg.arc("line", "open", cx, cy, r + 5, lo, hi, 24)
      lg.setColor(C.accent); lg.setLineWidth(3)
      lg.arc("line", "open", cx, cy, r + 5, lo, hi, 24)
    end
  end
  lg.setLineWidth(1)
  -- body: shadow, knurled skirt, cap, highlight
  lg.setColor(0, 0, 0, 0.45); lg.circle("fill", cx + 1, cy + 3, r)
  lg.setColor(0.13, 0.11, 0.10); lg.circle("fill", cx, cy, r)
  lg.setColor(0.24, 0.21, 0.19)
  for k = 0, 23 do
    local a = k / 24 * 2 * pi
    lg.line(cx + cos(a) * r * 0.8, cy + sin(a) * r * 0.8, cx + cos(a) * (r - 1), cy + sin(a) * (r - 1))
  end
  lg.setColor(0.20, 0.18, 0.16); lg.circle("fill", cx, cy, r * 0.74)
  lg.setColor(0.28, 0.25, 0.22); lg.circle("fill", cx - r * 0.06, cy - r * 0.08, r * 0.62)
  lg.setColor(1, 1, 1, 0.08); lg.circle("fill", cx - r * 0.22, cy - r * 0.26, r * 0.3)
  -- pointer
  lg.setLineWidth(2.5)
  lg.setColor(dim and C.dim or { 0.98, 0.93, 0.82 })
  lg.line(cx + cos(ang) * r * 0.18, cy + sin(ang) * r * 0.18, cx + cos(ang) * r * 0.86, cy + sin(ang) * r * 0.86)
  lg.setLineWidth(1)
  if opts.selected then
    lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.9); lg.circle("line", cx, cy, r + 15)
  end
  -- label and value
  lg.setFont(A.small)
  if opts.label then
    local lw = A.small:getWidth(opts.label)
    lg.setColor(opts.selected and C.cursor or (dim and C.dim2 or C.text))
    lg.print(opts.label, floor(cx - lw / 2), cy + r + 15)
  end
  if opts.value then
    local vw = A.small:getWidth(opts.value)
    lg.setColor(dim and C.dim2 or C.ins)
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
  lg.setColor(0.30, 0.27, 0.24); lg.rectangle("fill", cx - 16, cy - 9, 32, 18, 2, 2)
  lg.setColor(0.40, 0.36, 0.32); lg.rectangle("fill", cx - 16, cy - 9, 32, 8, 2, 2)
  lg.setColor(0.12, 0.10, 0.09)
  lg.line(cx - 12, cy - 3, cx + 12, cy - 3); lg.line(cx - 12, cy + 3, cx + 12, cy + 3)
  lg.setColor(opts.selected and C.cursor or { 0.98, 0.93, 0.82 }); lg.rectangle("fill", cx - 14, cy - 1, 28, 2)
  if opts.selected then lg.setColor(C.cursor); lg.rectangle("line", cx - 19.5, cy - 11.5, 39, 23, 3, 3) end
  lg.setFont(A.small)
  local lw = A.small:getWidth(opts.label)
  lg.setColor(opts.selected and C.cursor or (opts.dim and C.dim2 or C.text))
  lg.print(opts.label, floor(cx - lw / 2), y - 26)
  local vw = A.small:getWidth(opts.value)
  lg.setColor(opts.dim and C.dim2 or C.ins)
  lg.print(opts.value, floor(cx - vw / 2), y + h + 10)
end

------------------------------------------------------------------ LED button

function W.ledButton(x, y, w, h, label, on, opts)
  local lg = love.graphics
  local C = A.COL
  opts = opts or {}
  lg.setColor(0, 0, 0, 0.5); lg.rectangle("fill", x + 1, y + 2, w, h, 3, 3)
  lg.setColor(on and { 0.34, 0.22, 0.13 } or { 0.20, 0.17, 0.15 }); lg.rectangle("fill", x, y, w, h, 3, 3)
  lg.setColor(1, 1, 1, 0.07); lg.rectangle("fill", x + 2, y + 2, w - 4, h / 2 - 2, 2, 2)
  lg.setColor(opts.selected and C.cursor or { 0, 0, 0, 0.6 }); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 3, 3)
  if h > 36 then W.horn(x + 3, y + 1, 1, -1, 5); W.horn(x + w - 3, y + 1, -1, -1, 5) end
  local lx = x + w / 2
  if on then
    lg.setColor(1, 0.25, 0.08, 0.35); lg.circle("fill", lx, y + 6, 5)
    lg.setColor(1, 0.45, 0.15)
  else
    lg.setColor(0.25, 0.08, 0.04)
  end
  lg.circle("fill", lx, y + 6, 2.5)
  if h > 36 and A.goth then
    local t = W.titleCase(label)
    local tw = A.goth:getWidth(t)
    if opts.dim then
      lg.setFont(A.goth); lg.setColor(C.dim2); lg.print(t, floor(lx - tw / 2), floor(y + h / 2 - 12))
    elseif on or opts.selected then
      W.fireText(t, floor(lx - tw / 2), floor(y + h / 2 - 12), A.goth)
    else
      lg.setFont(A.goth); lg.setColor(C.text); lg.print(t, floor(lx - tw / 2), floor(y + h / 2 - 12))
    end
  else
    lg.setFont(A.small)
    local tw = A.small:getWidth(label)
    lg.setColor(opts.dim and C.dim2 or (on and C.text or C.dim))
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
local LCD_BG = { 0.55, 0.68, 0.20 }
local LCD_INK = { 0.06, 0.11, 0.03 }

-- backlit character LCD: lines is a list of strings, cols characters each
function W.lcd(x, y, w, h, lines, cols)
  local lg = love.graphics
  lcdFont = lcdFont or lg.newFont("DejaVuSansMono-Bold.ttf", 18, "normal", W.scale or 1)
  -- bezel
  lg.setColor(0.05, 0.04, 0.03); lg.rectangle("fill", x, y, w, h, 5, 5)
  lg.setColor(0.25, 0.22, 0.19); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 5, 5)
  local sx, sy, sw, sh = x + 8, y + 8, w - 16, h - 16
  -- backlight with a brighter middle
  lg.setColor(LCD_BG); lg.rectangle("fill", sx, sy, sw, sh)
  lg.setColor(0.75, 0.86, 0.35, 0.35); lg.rectangle("fill", sx + sw * 0.15, sy + 2, sw * 0.7, sh - 4)
  lg.setColor(0, 0, 0, 0.18); lg.rectangle("fill", sx, sy, sw, 3); lg.rectangle("fill", sx, sy, 4, sh)
  local cw = floor((sw - 8) / cols)
  local lh = floor((sh - 6) / #lines)
  lg.setFont(lcdFont)
  local fw = lcdFont:getWidth("0")
  for li, text in ipairs(lines) do
    local ly = sy + 3 + (li - 1) * lh
    for k = 1, cols do
      local cx = sx + 4 + (k - 1) * cw
      -- unlit 5x8 dot-matrix cell
      lg.setColor(0, 0, 0, 0.07); lg.rectangle("fill", cx + 1, ly + 2, cw - 2, lh - 3)
      local ch = text:sub(k, k)
      if ch ~= "" and ch ~= " " then
        lg.setColor(0, 0, 0, 0.18); lg.print(ch, cx + (cw - fw) / 2 + 1, ly + (lh - 22) / 2 + 2)
        lg.setColor(LCD_INK); lg.print(ch, cx + (cw - fw) / 2, ly + (lh - 22) / 2 + 1)
      end
    end
  end
  -- pixel grid
  lg.setColor(LCD_BG[1], LCD_BG[2], LCD_BG[3], 0.25)
  for gy = sy + 1, sy + sh, 2 do lg.line(sx, gy, sx + sw, gy) end
end

-- one-line LCD strip (file names, presets) with optional "<" ">" buttons drawn by the caller
function W.lcdStrip(x, y, w, h, text, dim)
  local lg = love.graphics
  lg.setColor(0.05, 0.04, 0.03); lg.rectangle("fill", x, y, w, h, 3, 3)
  local bg = dim and { 0.22, 0.26, 0.12 } or LCD_BG
  lg.setColor(bg); lg.rectangle("fill", x + 3, y + 3, w - 6, h - 6)
  lg.setFont(A.font)
  lg.setColor(dim and { 0.12, 0.15, 0.07 } or LCD_INK)
  local t = text
  while #t > 1 and A.font:getWidth(t) > w - 14 do t = t:sub(1, -2) end
  lg.print(t, x + 7, y + (h - 17) / 2)
end

------------------------------------------------------------------ CRT

local crtShader, shaderTried
local SHADER = [[
extern float time;
extern vec2 res;
extern float curve;
extern float scan;
extern float bloomAmt;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 px) {
  vec2 c = uv - 0.5;
  float d = dot(c, c);
  vec2 q = uv + c * d * curve;
  if (q.x < 0.0 || q.x > 1.0 || q.y < 0.0 || q.y > 1.0) return vec4(0.0, 0.0, 0.0, 1.0);
  vec2 o = 1.0 / res;
  vec3 col = Texel(tex, q).rgb;
  vec3 bloom = Texel(tex, q + vec2(o.x * 2.0, 0.0)).rgb + Texel(tex, q - vec2(o.x * 2.0, 0.0)).rgb
             + Texel(tex, q + vec2(0.0, o.y * 2.0)).rgb + Texel(tex, q - vec2(0.0, o.y * 2.0)).rgb;
  col += bloom * bloomAmt;
  col.r = mix(col.r, Texel(tex, q + vec2(o.x * 1.5, 0.0)).r, 0.5);
  float sl = (1.0 - scan) + scan * sin(q.y * res.y * 3.14159);
  float edge = smoothstep(0.0, 0.05, q.x) * smoothstep(0.0, 0.05, q.y)
             * smoothstep(0.0, 0.05, 1.0 - q.x) * smoothstep(0.0, 0.05, 1.0 - q.y);
  float vig = edge * (1.0 - d * 1.1);
  float flick = 0.975 + 0.025 * sin(time * 47.0);
  return vec4(col * sl * vig * flick, 1.0) * color;
}
]]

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
  lg.setColor(col[1], col[2], col[3], 0.10)
  for k = 1, nx - 1 do local gx = floor(w * k / nx) + 0.5; lg.line(gx, 0, gx, h) end
  for k = 1, ny - 1 do local gy = floor(h * k / ny) + 0.5; lg.line(0, gy, w, gy) end
  lg.setColor(col[1], col[2], col[3], 0.18)
  lg.line(0, floor(h / 2) + 0.5, w, floor(h / 2) + 0.5)
end

-- an 80s monitor: bezel, curved glass, scanlines, glow. drawFn(w, h) draws in screen space 0..w, 0..h.
-- opts (optional): curve (default 0.24), scan (0.26), bloom (0.2). Lower curve for clickable lists.
-- Returns the screen rectangle sx, sy, sw, sh (add sx, sy to content coordinates for mouse regions).
function W.crt(x, y, w, h, label, col, drawFn, opts)
  opts = opts or {}
  local lg = love.graphics
  local C = A.COL
  -- plastic case
  lg.setColor(0, 0, 0, 0.5); lg.rectangle("fill", x + 2, y + 4, w, h, 10, 10)
  lg.setColor(0.20, 0.18, 0.16); lg.rectangle("fill", x, y, w, h, 10, 10)
  lg.setColor(0.27, 0.24, 0.21); lg.rectangle("fill", x + 3, y + 3, w - 6, h * 0.5, 8, 8)
  lg.setColor(0.20, 0.18, 0.16); lg.rectangle("fill", x + 3, y + 12, w - 6, h - 18, 8, 8)
  -- screen recess
  local sx, sy, sw, sh = x + 14, y + 12, w - 28, h - 42
  lg.setColor(0.03, 0.03, 0.03); lg.rectangle("fill", sx - 4, sy - 4, sw + 8, sh + 8, 14, 14)
  -- content
  local cv = crtCanvas(sw, sh)
  local prev = lg.getCanvas()
  lg.push("all")
  lg.setCanvas(cv)
  lg.origin()
  lg.clear(col[1] * 0.03, col[2] * 0.035 + 0.01, col[3] * 0.03, 1)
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
    lg.setShader(crtShader)
    lg.draw(cv, sx, sy)
    lg.setShader()
  else
    lg.draw(cv, sx, sy)
    lg.setColor(0, 0, 0, 0.28)
    for yy = sy, sy + sh, 3 do lg.line(sx, yy + 0.5, sx + sw, yy + 0.5) end
  end
  -- glass: rounded mask edge and reflection
  lg.setColor(0.03, 0.03, 0.03); lg.setLineWidth(6)
  lg.rectangle("line", sx - 2, sy - 2, sw + 4, sh + 4, 16, 16)
  lg.setLineWidth(1)
  lg.setColor(1, 1, 1, 0.045)
  lg.polygon("fill", sx + 6, sy + 6, sx + sw * 0.55, sy + 6, sx + 6, sy + sh * 0.45)
  -- badge and power LED
  lg.setFont(A.small)
  lg.setColor(0.55, 0.50, 0.44); lg.print(label, x + 16, y + h - 24)
  lg.setColor(0.42, 0.38, 0.33); lg.print("DRACON VIDEO", x + w - 104, y + h - 24)
  lg.setColor(col[1], col[2], col[3], 0.3); lg.circle("fill", x + w - 118, y + h - 17, 5)
  lg.setColor(col); lg.circle("fill", x + w - 118, y + h - 17, 2.5)
  return sx, sy, sw, sh
end

-- flat monitor screen drawn straight to the screen (for content that needs exact mouse positions):
-- W.screenBack before the content, W.screenFront after it (scanlines, glass, rounded frame)
function W.screenBack(x, y, w, h)
  local lg = love.graphics
  lg.setColor(0.20, 0.18, 0.16); lg.rectangle("fill", x - 6, y - 6, w + 12, h + 12, 8, 8)
  lg.setColor(0.03, 0.025, 0.02); lg.rectangle("fill", x, y, w, h, 6, 6)
end

function W.screenFront(x, y, w, h)
  local lg = love.graphics
  lg.setColor(0, 0, 0, 0.16)
  for yy = y + 1, y + h, 3 do lg.line(x, yy + 0.5, x + w, yy + 0.5) end
  lg.setColor(1, 1, 1, 0.025)
  lg.polygon("fill", x + 4, y + 4, x + w * 0.45, y + 4, x + 4, y + h * 0.3)
  lg.setColor(0.03, 0.025, 0.02); lg.setLineWidth(4)
  lg.rectangle("line", x - 1, y - 1, w + 2, h + 2, 8, 8)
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
    local col = t > 0.9 and { 1, 0.18, 0.1 } or (t > 0.7 and { 1, 0.62, 0.12 } or { 0.95, 0.42, 0.1 })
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
  lg.setColor(0.20, 0.17, 0.15); lg.rectangle("fill", x, y, w, h, 3, 3)
  lg.setColor(1, 1, 1, 0.06); lg.rectangle("fill", x + 2, y + 2, w - 4, h / 2 - 2, 2, 2)
  lg.setColor(0, 0, 0, 0.6); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 3, 3)
  lg.setColor(dim and C.dim2 or C.text)
  local cx, cy = x + w / 2, y + h / 2
  if dir < 0 then lg.polygon("fill", cx + 4, cy - 5, cx + 4, cy + 5, cx - 4, cy)
  else lg.polygon("fill", cx - 4, cy - 5, cx - 4, cy + 5, cx + 4, cy) end
end

-- phosphor text inside a CRT
function W.crtText(text, x, y, col, alpha)
  local lg = love.graphics
  lg.setFont(A.small)
  lg.setColor(col[1], col[2], col[3], 0.25 * (alpha or 1)); lg.print(text, x + 1, y)
  lg.setColor(col[1] * 0.7 + 0.3, col[2] * 0.7 + 0.3, col[3] * 0.7 + 0.3, alpha or 1); lg.print(text, x, y)
end

return W
