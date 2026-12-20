-- kbd.lua : the note preview keyboard: double tap X or Y on any screen (main.lua), or the pattern / piano roll menu
-- Every button plays a note of the current instrument while it is held; the key lights up.
--   white keys: LEFT C, DOWN D, RIGHT E, UP F, Y G, B A, A B, X C (the next C)
--   black keys (hold A + ...): LEFT C#, DOWN D#, RIGHT F#, UP G#, Y A#
--   L1 / R1 (and the page buttons): octave down / up      START or MENU: close
-- main.lua hands every button to K.press / K.release first while K.on.

local A = require("app")
local W = require("widgets")
local Song = require("song")

local K = { on = false, oct = 3 }
local floor, min, max = math.floor, math.min, math.max

K.WHITE = { left = 0, down = 2, right = 4, up = 5, y = 7, b = 9, a = 11, x = 12 }
K.BLACK = { left = 1, down = 3, right = 6, up = 8, y = 10 }     -- with A held
K.WHITE_LABEL = { [0] = "LEFT", [2] = "DOWN", [4] = "RIGHT", [5] = "UP", [7] = "Y", [9] = "B", [11] = "A", [12] = "X" }
K.BLACK_LABEL = { [1] = "A+L", [3] = "A+D", [6] = "A+R", [8] = "A+U", [10] = "A+Y" }
K.HELP = {
  "NOTE KEYBOARD   LEFT DOWN RIGHT UP Y B A X: C D E F G A B C   hold A + LEFT DOWN RIGHT UP Y: C# D# F# G# A#",
  "L1/R1 (or the page buttons): octave down / up   START or MENU: close the keyboard   (open it anywhere: X or Y twice)",
}

function K.open()
  K.on, K.held, K.semi, K.btn = true, {}, nil, nil
  A.say(K.HELP[1])
end

function K.close()
  if K.semi then A.engine:previewOff() end
  K.on, K.held, K.semi, K.btn = false, {}, nil, nil
  A.say("Note keyboard closed")
end

function K.note(semi) return max(0, min(Song.MAX_NOTE, K.oct * 12 + semi)) end

local function play(semi, btn)
  K.semi, K.btn = semi, btn
  A.last.note = K.note(semi)
  A.engine:previewOn(A.ins, K.note(semi))
end

-- true = the button was used by the keyboard
function K.press(b)
  if not K.on then return false end
  if b == "start" or b == "menu" then K.close(); return true end
  if b == "l1" or b == "pageprev" or b == "r1" or b == "pagenext" then
    K.oct = max(0, min(floor(Song.MAX_NOTE / 12) - 1, K.oct + ((b == "l1" or b == "pageprev") and -1 or 1)))
    A.say(string.format("Octave %d (C-%d .. C-%d)", K.oct, K.oct, K.oct + 1))
    return true
  end
  K.held[b] = true
  if K.held.a and b ~= "a" and K.BLACK[b] then
    play(K.BLACK[b], b)                 -- A + D-pad / Y: a black key
  elseif K.WHITE[b] then
    play(K.WHITE[b], b)
  end
  return true
end

function K.release(b)
  if not K.on then return false end
  K.held[b] = nil
  if b == K.btn then
    A.engine:previewOff()
    K.semi, K.btn = nil, nil
  end
  return true
end

-- the keyboard: a panel over the bottom of the screen
function K.draw()
  local lg = love.graphics
  local C = A.COL
  local w = min(A.W - 16, 760)
  local h = A.bigUI and 120 or 170
  local x, y = floor((A.W - w) / 2), A.H - h - 6
  W.panel(x, y, w, h, string.format("NOTE KEYBOARD  -  INS %02d  -  C-%d", A.ins, K.oct))
  local kx, ky, kw, kh = x + 10, y + 26, w - 20, h - 34
  local ww = kw / 8
  lg.setFont(A.small)
  local whites = { 0, 2, 4, 5, 7, 9, 11, 12 }
  for i, s in ipairs(whites) do
    local px = kx + (i - 1) * ww
    local lit = K.semi == s
    lg.setColor(lit and 1 or 0.92, lit and 0.75 or 0.90, lit and 0.25 or 0.82)
    lg.rectangle("fill", px + 1, ky, ww - 2, kh, 3, 3)
    lg.setColor(0.2, 0.1, 0.05); lg.rectangle("line", px + 1.5, ky + 0.5, ww - 3, kh - 1, 3, 3)
    local lab = K.WHITE_LABEL[s]
    lg.setColor(0.25, 0.08, 0.05)
    lg.print(lab, floor(px + ww / 2 - A.small:getWidth(lab) / 2), ky + kh - 30)
    local nn = Song.noteName(K.note(s))
    lg.print(nn, floor(px + ww / 2 - A.small:getWidth(nn) / 2), ky + kh - 16)
  end
  local bwid, bh = ww * 0.62, kh * 0.58
  for s, lab in pairs(K.BLACK_LABEL) do
    -- a black key sits on the border after its white key
    local wi = ({ [1] = 1, [3] = 2, [6] = 4, [8] = 5, [10] = 6 })[s]
    local px = kx + wi * ww - bwid / 2
    local lit = K.semi == s
    lg.setColor(lit and 0.95 or 0.08, lit and 0.55 or 0.04, lit and 0.15 or 0.06)
    lg.rectangle("fill", px, ky, bwid, bh, 2, 2)
    lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.8); lg.rectangle("line", px + 0.5, ky + 0.5, bwid - 1, bh - 1, 2, 2)
    lg.setColor(1, 0.9, 0.5)
    lg.print(lab, floor(px + bwid / 2 - A.small:getWidth(lab) / 2), ky + bh - 16)
  end
  -- the mouse plays it too
  for i, s in ipairs(whites) do
    A.hit(kx + (i - 1) * ww, ky + bh, ww, kh - bh, {
      click = function(btn) if btn == 1 then play(s, "mouse") end end,
      up = function() if K.btn == "mouse" then K.release("mouse") end end })
  end
  for s in pairs(K.BLACK_LABEL) do
    local wi = ({ [1] = 1, [3] = 2, [6] = 4, [8] = 5, [10] = 6 })[s]
    A.hit(kx + wi * ww - bwid / 2, ky, bwid, bh, {
      click = function(btn) if btn == 1 then play(s, "mouse") end end,
      up = function() if K.btn == "mouse" then K.release("mouse") end end })
  end
end

return K
