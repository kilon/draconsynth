-- big.lua : the Brick layout. Everything is drawn twice as large: the screens are laid out on 512 x 384
-- (instead of 1024 x 768) and shown at 2x. A compact header holds the SCREEN and PAGE drop-downs, the
-- transport and the scope; screens show fewer tracks / strips / knobs at once and split the rest into pages.
-- Pad: SELECT + up = screen list, SELECT + down = page list, SELECT + left/right = previous / next page.
-- A screen with pages has pages() -> labels, current index and setPage(i).
local A = require("app")
local Widgets = require("widgets")
local Transport = require("transport")

local B = {}
local floor, min, max = math.floor, math.min, math.max
B.W, B.H = 512, 384          -- layout size of the Brick layout
B.HEAD_H, B.FOOT_H = 60, 20

local FULL = { pattern = "Pattern", song = "Song", instrument = "Instrument", mixer = "Mixer",
  sampler = "Auto sampler", file = "File", monitor = "Monitor" }

function B.setBig(on)
  if A.onBrick then A.bigUI = true; return end    -- the Brick has only the Brick layout
  A.bigUI = on and true or false
  if A.saveSettings then A.saveSettings() end
  A.say(A.bigUI and "Brick layout (2x): SELECT+UP screens, SELECT+DOWN pages, SELECT+LEFT/RIGHT turn pages"
    or "Desktop layout")
end
A.setBig = B.setBig

-- the current screen's pages: labels and the current index (nil when it has only one page)
function B.pages()
  local sc = A.screens[A.screen]
  if sc and sc.pages then
    local list, cur = sc.pages()
    if list and #list > 0 then return list, max(1, min(#list, cur or 1)) end
  end
end

function B.setPage(i)
  local list = B.pages()
  if not list then return end
  i = max(1, min(#list, i))
  A.screens[A.screen].setPage(i)
end

function B.stepPage(d)
  local list, cur = B.pages()
  if not list then A.say(FULL[A.screen] .. " has one page"); return end
  B.setPage((cur - 1 + d) % #list + 1)
end

function B.pageMenu()
  local list, cur = B.pages()
  if not list then A.say(FULL[A.screen] .. " has one page"); return end
  local items = {}
  for i, l in ipairs(list) do items[i] = { label = l, fn = function() B.setPage(i) end } end
  A.openMenu("PAGE", items)
  A.menu.sel = cur
end

function B.screenMenu()
  local items, cur = {}, 1
  for i, name in ipairs(A.SCREENS) do
    items[i] = { label = FULL[name] or name, fn = function() A.goScreen(name) end }
    if name == A.screen then cur = i end
  end
  if not A.onBrick then
    items[#items + 1] = { label = A.bigUI and "Switch to the desktop layout" or "Switch to the Brick layout (2x)",
      fn = function() B.setBig(not A.bigUI) end }
  end
  A.openMenu("SCREEN", items)
  A.menu.sel = cur
end

-- SELECT held + D-pad
function B.selectDir(d)
  if d == "up" then B.screenMenu()
  elseif d == "down" then B.pageMenu()
  else B.stepPage(d == "right" and 1 or -1) end
end

------------------------------------------------------------------ drawing

-- a drop-down button: label and a small down arrow; click opens the list, wheel steps
local function dropButton(x, y, w, h, label, hot, open, step, tip)
  local lg = love.graphics
  local C = A.COL
  lg.setColor(0.30, 0.06, 0.02); lg.rectangle("fill", x, y, w, h, 3, 3)
  lg.setColor(hot and { 0.55, 0.05, 0.06 } or { 0.035, 0.010, 0.035 }); lg.rectangle("fill", x + 2, y + 2, w - 4, h - 4, 2, 2)
  lg.setColor(hot and C.cursor or C.frame); lg.setLineWidth(1.5)
  lg.rectangle("line", x + 1, y + 1, w - 2, h - 2, 3, 3); lg.setLineWidth(1)
  local f = A.font
  lg.setFont(f)
  local t = label
  while #t > 1 and f:getWidth(t) > w - 24 do t = t:sub(1, -2) end
  lg.setColor(hot and { 1, 0.95, 0.55 } or C.text)
  lg.print(t, x + 7, floor(y + h / 2 - f:getHeight() / 2))
  local ax, ay = x + w - 12, y + h / 2
  lg.setColor(C.cursor); lg.polygon("fill", ax - 5, ay - 3, ax + 5, ay - 3, ax, ay + 3)
  A.hit(x, y, w, h, {
    hover = function() A.tip = tip end,
    click = function(b) if b == 1 then open() end end,
    wheel = function(dy) step(dy > 0 and -1 or 1) end,
  })
end
B.dropButton = dropButton

local function hdrImage(name)
  local ok, img = pcall(love.graphics.newImage, name)
  if ok and img then img:setFilter("linear", "linear"); return img end
end

-- header: a title band (dragons in the corners, the DraconSynth title, song position on the left, scope and
-- the layout switch on the right), then SCREEN v  < PAGE v >  and the transport
function B.drawHeader(W)
  local lg = love.graphics
  local C = A.COL
  local s, e = A.song, A.engine
  local HH = B.HEAD_H
  lg.setColor(C.bg); lg.rectangle("fill", 0, 0, W, HH)
  for i = 0, 5 do
    lg.setColor(0.30, 0.05, 0.02, 0.05); lg.ellipse("fill", W / 2, 15, 90 - i * 12, 15 - i * 2)
  end
  A.hdr = A.hdr or { l = hdrImage("hdr_dragon_l.png"), r = hdrImage("hdr_dragon_r.png"), t = hdrImage("hdr_title.png") }
  local hd = A.hdr
  local BAND = 30
  lg.setColor(1, 1, 1)
  local dsc = hd.l and BAND / hd.l:getHeight() or 0
  local dw = hd.l and floor(hd.l:getWidth() * dsc) or 0
  if hd.l then lg.draw(hd.l, 0, 0, 0, dsc, dsc) end
  if hd.r then lg.draw(hd.r, W - dw, 0, 0, dsc, dsc) end
  local tsc = hd.t and 26 / hd.t:getHeight() or 0
  local tw = hd.t and floor(hd.t:getWidth() * tsc) or A.font:getWidth("DraconSynth")
  local tx = floor(W / 2 - tw / 2)
  if hd.t then lg.draw(hd.t, tx, 2, 0, tsc, tsc)
  else lg.setFont(A.goth or A.font); lg.setColor(C.cursor); lg.print("DraconSynth", tx, 4) end
  -- song position, left of the title
  lg.setFont(A.small)
  local gx, gw = dw + 2, tx - dw - 4
  local function fit(t) while #t > 1 and A.small:getWidth(t) > gw do t = t:sub(1, -2) end return t end
  lg.setColor(A.record and C.red or C.text)
  lg.print(fit(string.format("P%02d %02d/%02d", A.patIdx - 1, A.ordIdx - 1, #s.order)), gx, 1)
  lg.setColor(C.dim)
  lg.print(fit(string.format("%dBPM I%02d", e.playing and e.bpm or s.bpm, A.ins)), gx, 15)
  -- scope (click: play) and the layout switch, right of the title
  local rx = tx + tw + 4
  local bw = A.onBrick and 0 or 44          -- the DESK switch exists only on the desktop
  local sw = W - dw - 4 - (bw > 0 and bw + 4 or 0) - rx
  if sw > 16 then
    A.hit(rx, 3, sw, 24, { click = function(b)
      if b == 1 then A.toggleSong() elseif b == 2 then A.togglePattern() end
    end, hover = function()
      A.tip = string.format("Audio CPU %d%% (slowest buffer %d%%)   click: play song, right-click: play pattern",
        floor(A.cpu * 100 + 0.5), floor(A.cpuPeak * 100 + 0.5))
    end })
    Widgets.miniScope(rx, 3, sw, 24, A.L, A.R, A.BUF, nil)
  end
  B.deskRect = nil
  if bw > 0 then
    local bx = W - dw - bw - 4
    B.deskRect = { bx, 5, bw, 20 }
    Widgets.tab(bx, 5, bw, 20, "DESK", false, true)
    A.hit(bx, 5, bw, 20, {
      hover = function() A.tip = "Switch to the desktop layout (everything smaller, all tracks and knobs at once)" end,
      click = function(b) if b == 1 then B.setBig(false) end end,
    })
  end
  -- row 2: SCREEN drop-down, < PAGE drop-down >, transport
  local y = 32
  dropButton(4, y, 96, 22, A.TAB_NAMES[A.screen] or A.screen, true, B.screenMenu, A.nextScreen,
    "Screen list   (SELECT + UP;  SELECT: next screen)")
  local list, cur = B.pages()
  for k = -1, 1, 2 do
    local x = k < 0 and 104 or 262
    Widgets.stepButton(x, y, 22, 22, k, not list)
    A.hit(x, y, 22, 22, {
      hover = function() A.tip = k < 0 and "Previous page   (SELECT + LEFT)" or "Next page   (SELECT + RIGHT)" end,
      click = function(b) if b == 1 then B.stepPage(k) end end,
      repeatFn = function() B.stepPage(k) end,
    })
  end
  dropButton(128, y, 132, 22, list and list[cur] or "-", false, B.pageMenu, B.stepPage,
    "Page list   (SELECT + DOWN;  SELECT + LEFT/RIGHT: previous / next page)")
  Transport.draw(290, y)
  Widgets.frameBar(0, W, HH - 4, 4)
  Widgets.knot(3, HH - 2, 4); Widgets.knot(W - 3, HH - 2, 4)
end

local SELECT_HELP = "SELECT+UP: screens   SELECT+DOWN: pages   SELECT+LEFT/RIGHT: turn page   SELECT: next screen"

function B.drawFooter(W, H)
  local lg = love.graphics
  local C = A.COL
  local sc = A.screens[A.screen]
  local FH = B.FOOT_H
  lg.setColor(C.bg); lg.rectangle("fill", 0, H - FH, W, FH)
  Widgets.frameBar(0, W, H - FH, 3)
  local status = sc.status and sc.status()
  local line
  if A.tip then lg.setColor(C.cursor); line = A.tip
  elseif A.msgT > 0 then lg.setColor(C.cursor); line = A.msg
  elseif status then lg.setColor(C.fx); line = status
  elseif A.record and A.screen == "pattern" then lg.setColor(C.red); line = "RECORD  oct " .. A.octave .. "   keyboard: notes"
  else
    -- help lines take turns (the SELECT line first), 6 seconds each
    local lines = { SELECT_HELP }
    for _, l in ipairs(A.helpOverride or sc.help or {}) do lines[#lines + 1] = l end
    if A.mouseUsed and sc.mouseHelp and not A.onBrick then lines[#lines + 1] = sc.mouseHelp end
    line = lines[floor(love.timer.getTime() / 6) % #lines + 1]
    lg.setColor(C.label)
  end
  line = B.padOnly(line)
  lg.setFont(A.small)
  -- a line wider than the screen scrolls along
  local tw, room = A.small:getWidth(line), W - 12
  local x = 6
  if tw > room then
    local t = love.timer.getTime() * 45 % (tw + 80)
    x = 6 - max(0, t - 40)
  end
  lg.print(line, floor(x), H - FH + 4)
end

-- the Brick has no mouse or keyboard: drop the mouse / keyboard parts of a footer line
function B.padOnly(line)
  if not A.onBrick or not line then return line end
  line = line:gsub("%s*%([Mm]ouse:[^)]*%)", ""):gsub(" %(or click%)", "")
  return line
end

return B
