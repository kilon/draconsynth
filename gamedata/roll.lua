-- roll.lua : piano roll of one track of the current pattern (opened from the pattern MENU).
-- Time runs left to right (one column per row), pitch bottom to top. A note lasts until the next note,
-- a note off or the end of the pattern. Brick: D-pad moves the cursor, A puts / removes a note, B goes back.
local A = require("app")
local Song = require("song")
local W = require("widgets")

local R = { on = false, pitch = 48, low = 36 }
local floor, min, max = math.floor, math.min, math.max
local OFF = Song.NOTE_OFF
local clamp = Song.clamp

R.HELP = {
  "PIANO ROLL: left/right: row   up/down: note   A: put / remove a note   B: back to the pattern   hold X: hear the note",
  "Hold A + up/down: move the note up/down   hold A + left/right: move the note earlier/later   B+up/down: octave",
  "L1/R1: track   L2/R2: instrument   Y: play pattern   START: play song   MENU: pattern menu",
}

function R.open()
  local P = require("scr_pattern")
  R.on = true
  R.prevHelp = P.help
  P.help = R.HELP
  P.editing = false
  -- start on the note under the cursor (or the last one above it)
  local pat = A.curPat()
  for r = A.row, 0, -1 do
    local c = pat.data[r + 1][A.ch]
    if c.note and c.note >= 0 then R.pitch = c.note; break end
  end
  R.low = clamp(R.pitch - 12, 0, Song.MAX_NOTE, 36)
  A.say("Piano roll: track " .. A.ch .. "   (B: back to the pattern)")
end

function R.close()
  local P = require("scr_pattern")
  R.on = false
  P.help = R.prevHelp or P.GRID_HELP
  A.engine:previewOff()
end

-- the notes of the current track: { row, note, length, ins, vol }
function R.notes()
  local pat = A.curPat()
  local out, cur = {}, nil
  for r = 0, pat.rows - 1 do
    local c = pat.data[r + 1][A.ch]
    if c.note then
      if cur then cur.len = r - cur.row; cur = nil end
      if c.note >= 0 then
        cur = { row = r, note = c.note, ins = c.ins, vol = c.vol }
        out[#out + 1] = cur
      end
    end
  end
  if cur then cur.len = pat.rows - cur.row end
  return out
end

-- the note that sounds at row r (or nil)
local function noteAt(r)
  for _, n in ipairs(R.notes()) do
    if r >= n.row and r < n.row + n.len then return n end
  end
end

local function cell(r) return A.curPat().data[r + 1][A.ch] end

-- A: a note starting here at the cursor pitch is removed; another pitch is changed; else a new note
function R.toggle()
  local c = cell(A.row)
  A.edit()
  if c.note and c.note == R.pitch then
    c.note, c.ins, c.vol = nil, nil, nil
    A.say("Note removed")
  else
    c.note, c.ins = R.pitch, c.ins or A.ins
    A.last.note = R.pitch
    A.engine:previewOn(c.ins, R.pitch, c.vol)
    R.sounding = true
  end
end

-- move the note sounding at the cursor: dp semitones, dr rows
local function moveNote(dp, dr)
  local n = noteAt(A.row)
  if not n then A.say("No note here"); return end
  local pat = A.curPat()
  if dp ~= 0 then
    A.edit()
    local c = cell(n.row)
    c.note = clamp(n.note + dp, 0, Song.MAX_NOTE, n.note)
    R.pitch = c.note
    A.engine:previewOn(c.ins or A.ins, c.note, c.vol); R.offAt = love.timer.getTime() + 0.3
  else
    local to = n.row + dr
    if to < 0 or to >= pat.rows then return end
    local dst = cell(to)
    if dst.note and to ~= n.row then
      if dst.note ~= OFF or dr < 0 then A.say("Another note is in the way"); return end
    end
    A.edit()
    local src = cell(n.row)
    local moved = { note = src.note, ins = src.ins, vol = src.vol }
    src.note, src.ins, src.vol = nil, nil, nil
    dst.note, dst.ins, dst.vol = moved.note, moved.ins, moved.vol
    A.row = to
  end
end

local function follow()
  local rows = 24
  if R.pitch < R.low + 2 then R.low = max(0, R.pitch - 2) end
  if R.pitch > R.low + (R.visN or rows) - 3 then R.low = R.pitch - (R.visN or rows) + 3 end
  R.low = clamp(R.low, 0, max(0, Song.MAX_NOTE - (R.visN or rows) + 1), 36)
end

function R.dir(d)
  local h = A.held
  local rows = A.curPat().rows
  if h.a then
    A.aUsed = true
    if d == "up" then moveNote(1, 0) elseif d == "down" then moveNote(-1, 0)
    elseif d == "left" then moveNote(0, -1) else moveNote(0, 1) end
    return
  end
  if h.b then
    A.bUsed = true
    R.pitch = clamp(R.pitch + (d == "up" and 12 or (d == "down" and -12 or 0)), 0, Song.MAX_NOTE, 48)
    follow(); return
  end
  A.follow = false
  if d == "up" then R.pitch = min(Song.MAX_NOTE, R.pitch + 1)
  elseif d == "down" then R.pitch = max(0, R.pitch - 1)
  elseif d == "left" then A.row = (A.row - 1) % rows
  else A.row = (A.row + 1) % rows end
  follow()
  if h.x then A.engine:previewOn(A.ins, R.pitch); R.sounding = true end
end

function R.press(b)
  local h = A.held
  if b == "a" then A.aUsed = false
  elseif b == "b" then A.bUsed = false
  elseif b == "x" then
    local n = noteAt(A.row)
    A.engine:previewOn((n and n.ins) or A.ins, R.pitch, n and n.vol); R.sounding = true
  elseif b == "y" then A.togglePattern()
  elseif b == "start" then A.toggleSong()
  elseif b == "l1" or b == "r1" then
    A.ch = (A.ch - 1 + (b == "l1" and -1 or 1)) % Song.NUM_CH + 1
    A.say("Piano roll: track " .. A.ch)
  elseif b == "l2" or b == "r2" then
    A.ins = clamp(A.ins + (b == "l2" and -1 or 1), 1, Song.MAX_INS, 1)
    A.say(string.format("Instrument %02d %s", A.ins, A.song.instruments[A.ins].name))
  end
end

function R.release(b)
  if b == "a" then
    A.engine:previewOff()
    if not A.aUsed then R.toggle(); R.offAt = love.timer.getTime() + 0.3 end
  elseif b == "b" then
    if not A.bUsed then R.close() end
  elseif b == "x" then
    A.engine:previewOff()
  end
end

-- drawing: same area as the pattern grid
function R.draw()
  local lg = love.graphics
  local C = A.COL
  local e = A.engine
  if R.offAt and love.timer.getTime() > R.offAt then R.offAt = nil; e:previewOff() end
  local isBig = A.bigUI
  local top = isBig and 2 or 70
  local bot = isBig and A.H - 4 or A.H - 52
  local KX = isBig and 30 or 44                      -- keyboard strip width
  local x0, y0 = 4 + KX, top + 16
  local gw, gh = A.W - 8 - KX, bot - y0
  local pat = A.curPat()
  local NH = isBig and 8 or 10                        -- height of one semitone
  R.visN = floor(gh / NH)
  follow()
  -- columns: the whole pattern when it fits, else a window around the cursor
  local colW = max(isBig and 6 or 8, gw / pat.rows)
  local visR = floor(gw / colW)
  local first = max(0, min(A.row - floor(visR / 2), pat.rows - visR))
  W.screenBack(4, top, A.W - 8, bot - top)
  lg.setFont(A.small)
  lg.setColor(C.label)
  lg.print(string.format("PIANO ROLL  TRACK %d  PATTERN %02d   ROW %02d   %s", A.ch, A.patIdx - 1, A.row,
    Song.noteName(R.pitch)), 8, top + 1)
  -- pitch rows and the keyboard
  for k = 0, R.visN - 1 do
    local note = R.low + k
    local y = y0 + gh - (k + 1) * NH
    local black = ({ [1] = true, [3] = true, [6] = true, [8] = true, [10] = true })[note % 12]
    lg.setColor(black and { 0.05, 0.02, 0.05 } or { 0.09, 0.04, 0.09 }); lg.rectangle("fill", x0, y, gw, NH)
    lg.setColor(black and { 0.12, 0.10, 0.12 } or { 0.85, 0.80, 0.70 }); lg.rectangle("fill", 6, y + 0.5, KX - 4, NH - 1)
    if note % 12 == 0 then
      lg.setColor(C.line[1], C.line[2], C.line[3], 0.6); lg.line(x0, y + NH - 0.5, x0 + gw, y + NH - 0.5)
      lg.setColor(0.15, 0.05, 0.02); lg.print(Song.noteName(note), 7, y + NH / 2 - 7)
    end
    if note == R.pitch then
      lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.18); lg.rectangle("fill", x0, y, gw, NH)
    end
  end
  -- beat lines and the play position
  local rpb = A.settings.rpb or 4
  for r = first, min(pat.rows, first + visR) do
    local x = x0 + (r - first) * colW
    if r % (rpb * 4) == 0 then lg.setColor(C.line[1], C.line[2], C.line[3], 0.7)
    elseif r % rpb == 0 then lg.setColor(C.line[1], C.line[2], C.line[3], 0.3)
    else lg.setColor(1, 1, 1, 0.04) end
    lg.line(x + 0.5, y0, x + 0.5, y0 + gh)
  end
  if e.playing and e.curPat == A.patIdx and e.curRow >= first and e.curRow < first + visR then
    lg.setColor(C.play[1], C.play[2], C.play[3], 0.9)
    local x = x0 + (e.curRow - first + 0.5) * colW
    lg.setLineWidth(2); lg.line(x, y0, x, y0 + gh); lg.setLineWidth(1)
  end
  -- notes: bars with the instrument number, brighter for louder notes
  for _, n in ipairs(R.notes()) do
    local k = n.note - R.low
    if k >= 0 and k < R.visN and n.row + n.len > first and n.row < first + visR then
      local a = max(first, n.row)
      local b = min(first + visR, n.row + n.len)
      local x, y = x0 + (a - first) * colW, y0 + gh - (k + 1) * NH
      local v = (n.vol or 64) / 64
      lg.setColor(0.95 * (0.45 + 0.55 * v), 0.55 * (0.45 + 0.55 * v), 0.12, 1)
      lg.rectangle("fill", x + 1, y + 1, (b - a) * colW - 2, NH - 2, 2, 2)
      lg.setColor(1, 0.85, 0.3); lg.rectangle("line", x + 1.5, y + 1.5, (b - a) * colW - 3, NH - 3, 2, 2)
      if n.row >= first then lg.setColor(1, 1, 0.8); lg.rectangle("fill", x + 1, y + 1, 2, NH - 2) end
    end
  end
  -- cursor: the row and pitch cross
  if A.row >= first and A.row < first + visR then
    local k = R.pitch - R.low
    local x, y = x0 + (A.row - first) * colW, y0 + gh - (k + 1) * NH
    lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.25); lg.rectangle("fill", x, y0, colW, gh)
    lg.setColor(C.cursor); lg.setLineWidth(2); lg.rectangle("line", x, y, colW, NH); lg.setLineWidth(1)
  end
  W.screenFront(4, top, A.W - 8, bot - top)
  -- mouse: click puts / removes a note, wheel scrolls the notes (Shift: rows)
  A.hit(x0, y0, gw, gh, {
    click = function(btn, mx, my)
      A.row = clamp(first + floor((mx - x0) / colW), 0, pat.rows - 1, 0)
      R.pitch = clamp(R.low + floor((y0 + gh - my) / NH), 0, Song.MAX_NOTE, 48)
      if btn == 1 then R.toggle(); R.offAt = love.timer.getTime() + 0.3 elseif btn == 2 then R.close() end
    end,
    wheel = function(dy)
      if A.shiftDown() then A.row = clamp(A.row - dy, 0, pat.rows - 1, 0)
      else R.low = clamp(R.low + dy * 2, 0, Song.MAX_NOTE, 36); R.pitch = clamp(R.pitch + dy * 2, 0, Song.MAX_NOTE, 48) end
    end,
  })
end

return R
