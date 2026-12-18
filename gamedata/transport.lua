-- transport.lua : transport bar (rewind, play, pause, stop, forward, record) and
-- typing notes with the computer keyboard (tracker style, by key position) while RECORD is on.
local A = require("app")
local Song = require("song")

local T = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp

A.record = false
A.octave = 4
A.paused = nil   -- { mode, ord, pat, row } while paused

------------------------------------------------------------------ transport actions

local function startAt(mode, ord, pat, row)
  A.paused = nil
  A.engine:play(mode, ord, pat, row)
  A.follow = true
end

function T.play(patternOnly)
  local e = A.engine
  if A.paused then
    local p = A.paused
    startAt(p.mode, p.ord, p.pat, p.row)
  elseif not e.playing then
    if patternOnly then startAt("pattern", nil, A.patIdx, 0) else startAt("song", A.ordIdx, nil, 0) end
  end
end

function T.pause()
  local e = A.engine
  if e.playing then
    A.paused = { mode = e.mode, ord = e.curOrd, pat = e.curPat, row = e.curRow or 0 }
    e:stop()
    A.say("Paused")
  elseif A.paused then
    T.play()
  end
end

function T.stop()
  local e = A.engine
  if not e.playing and not A.paused then
    -- second stop: back to the start of the song
    A.ordIdx, A.patIdx, A.row = 1, A.song.order[1], 0
    A.say("Back to the start")
  end
  A.paused = nil
  e:stop()
end

-- rewind / forward: first to the start of the current order entry, then one entry at a time
local function jump(d)
  local e, order = A.engine, A.song.order
  local playing = e.playing
  local ord = (playing and e.mode == "song" and e.curOrd) or A.ordIdx
  local row = (playing and e.curRow) or A.row
  if d < 0 and row > 0 and not (playing and row < 4) then
    -- first press goes to the start of the current entry
  else
    ord = clamp(ord + d, 1, #order, ord)
  end
  A.ordIdx, A.patIdx, A.row = ord, order[ord], 0
  if playing and e.mode == "pattern" then startAt("pattern", nil, A.patIdx, 0)
  elseif playing then startAt("song", ord, nil, 0)
  elseif A.paused then A.paused = { mode = A.paused.mode, ord = ord, pat = order[ord], row = 0 } end
  A.say(string.format("Order %02d  -  pattern %02d", ord - 1, order[ord] - 1))
end
function T.rewind() jump(-1) end
function T.forward() jump(1) end

function T.toggleRecord()
  A.record = not A.record
  A.held, A.rep = {}, {}
  if A.record then
    A.say(string.format("RECORD on: type notes on the keyboard (octave %d, -/= change it)   ` turns it off", A.octave))
  else
    A.say("RECORD off: keys work as Brick buttons again")
  end
end

------------------------------------------------------------------ keyboard notes

-- scancodes (key positions, the same on every keyboard layout) -> semitone above the base octave
local PIANO = {
  z = 0, s = 1, x = 2, d = 3, c = 4, v = 5, g = 6, b = 7, h = 8, n = 9, j = 10, m = 11,
  [","] = 12, l = 13, ["."] = 14, [";"] = 15, ["/"] = 16,
  q = 12, ["2"] = 13, w = 14, ["3"] = 15, e = 16, r = 17, ["5"] = 18, t = 19, ["6"] = 20,
  y = 21, ["7"] = 22, u = 23, i = 24, ["9"] = 25, o = 26, ["0"] = 27, p = 28, ["["] = 29, ["]"] = 31,
}
local NOTE_OFF_KEYS = { capslock = true, ["1"] = true, nonusbackslash = true }
local HEX = { ["0"] = 0, ["1"] = 1, ["2"] = 2, ["3"] = 3, ["4"] = 4, ["5"] = 5, ["6"] = 6, ["7"] = 7, ["8"] = 8, ["9"] = 9,
  a = 10, b = 11, c = 12, d = 13, e = 14, f = 15,
  kp0 = 0, kp1 = 1, kp2 = 2, kp3 = 3, kp4 = 4, kp5 = 5, kp6 = 6, kp7 = 7, kp8 = 8, kp9 = 9 }

local sounding = nil   -- scancode of the key whose note is previewing

-- where a typed note goes: the playing row while recording live, otherwise the cursor
local function target()
  local e = A.engine
  if e.playing and A.follow and e.curPat == A.patIdx then return e.curRow or A.row, true end
  return A.row, false
end

local function advance(live)
  if not live then A.row = (A.row + A.song.step) % A.curPat().rows end
end

local function enterNote(note)
  local row, live = target()
  local cell = Song.getCell(A.curPat(), row, A.ch)
  A.gesture = A.gesture + 1
  A.edit()
  if note == Song.NOTE_OFF then
    cell.note, cell.ins, cell.vol = note, nil, nil
  else
    cell.note, cell.ins = note, A.ins
    A.last.note = note
    A.engine:previewOn(A.ins, note, cell.vol)
  end
  advance(live)
end

-- typing into the instrument / volume / effect / parameter fields
local function typeValue(sc)
  local col = A.col
  local cell = A.curCell()
  local v = HEX[sc]
  if col == 2 or col == 3 then
    if not v or v > 9 then return false end
    A.gesture = A.gesture + 1; A.edit()
    if col == 2 then
      local n = ((cell.ins or 0) % 10) * 10 + v
      cell.ins = clamp(n, 1, Song.MAX_INS, 1); A.ins = cell.ins
    else
      cell.vol = min(64, ((cell.vol or 0) % 10) * 10 + v); A.last.vol = cell.vol
    end
    return true
  elseif col == 4 then
    local up = sc:upper()
    for _, f in ipairs(Song.FX) do
      if f == up then
        A.gesture = A.gesture + 1; A.edit()
        cell.fx, cell.fxp, A.last.fx = f, cell.fxp or 0, f
        advance(false)
        return true
      end
    end
    return false
  elseif col == 5 then
    if not v then return false end
    A.gesture = A.gesture + 1; A.edit()
    cell.fxp = ((cell.fxp or 0) % 16) * 16 + v
    cell.fx = cell.fx or A.last.fx
    A.last.fxp = cell.fxp
    return true
  end
  return false
end

local function setOctave(d)
  A.octave = clamp(A.octave + d, 0, 7, 4)
  A.say("Octave " .. A.octave)
end

-- Called first for every key press. Returns true when the key was used here.
function T.keypressed(key, sc, isrepeat)
  local ctrl = A.ctrlDown()
  if ctrl and (sc == "z" or sc == "y") and not isrepeat then
    if sc == "y" or A.shiftDown() then A.doRedo() else A.doUndo() end
    return true
  end
  if sc == "`" or sc == "grave" then if not isrepeat then T.toggleRecord() end; return true end
  if sc == "f5" then if not isrepeat then T.play() end; return true end
  if sc == "f6" then if not isrepeat then T.play(true) end; return true end
  if sc == "f7" then if not isrepeat then T.pause() end; return true end
  if sc == "f8" then if not isrepeat then T.stop() end; return true end
  if sc == "pageup" then T.rewind(); return true end
  if sc == "pagedown" then T.forward(); return true end
  if sc == "space" then
    if not isrepeat then if A.engine.playing then T.pause() else T.play() end end
    return true
  end

  if not A.record or A.screen ~= "pattern" or A.menu or A.export or ctrl then return false end
  if sc == "-" or sc == "kp-" then setOctave(-1); return true end
  if sc == "=" or sc == "kp+" then setOctave(1); return true end
  if sc == "delete" or sc == "backspace" then
    A.gesture = A.gesture + 1
    if A.screens.pattern.clearField then A.screens.pattern.clearField() end
    if sc == "delete" then advance(false) end
    return true
  end
  if isrepeat then return PIANO[sc] ~= nil or HEX[sc] ~= nil end
  if A.col == 1 then
    if NOTE_OFF_KEYS[sc] then enterNote(Song.NOTE_OFF); return true end
    local semi = PIANO[sc]
    if semi then
      enterNote(clamp(A.octave * 12 + semi, 0, Song.MAX_NOTE, 48))
      sounding = sc
      return true
    end
  elseif typeValue(sc) then
    return true
  end
  -- other letters and digits must not fall through to the Brick buttons while recording
  return (#sc == 1) or HEX[sc] ~= nil
end

function T.keyreleased(key, sc)
  if sc == "lshift" or sc == "rshift" then A.bMoved = false end
  if sounding and sc == sounding then
    sounding = nil
    A.engine:previewOff()
    return true
  end
  return A.record and A.screen == "pattern" and (PIANO[sc] ~= nil or HEX[sc] ~= nil or #sc == 1)
end

------------------------------------------------------------------ drawing

local BW, BH, GAP = 28, 22, 4
local BUTTONS = {
  { id = "rew", tip = "Rewind: start of entry, then previous entry (PgUp)" },
  { id = "play", tip = "Play song (F5)   right-click: play pattern (F6)" },
  { id = "pause", tip = "Pause / resume (F7, Space)" },
  { id = "stop", tip = "Stop (F8)   twice: back to the start" },
  { id = "fwd", tip = "Forward: next order entry (PgDn)" },
  { id = "rec", tip = "Record: type notes with the keyboard (` key)" },
}
T.WIDTH = #BUTTONS * (BW + GAP)

local function icon(lg, id, x, y, col)
  lg.setColor(col)
  local cx, cy = x + BW / 2, y + BH / 2
  if id == "play" then lg.polygon("fill", cx - 5, cy - 7, cx - 5, cy + 7, cx + 7, cy)
  elseif id == "pause" then lg.rectangle("fill", cx - 6, cy - 6, 4, 12); lg.rectangle("fill", cx + 2, cy - 6, 4, 12)
  elseif id == "stop" then lg.rectangle("fill", cx - 6, cy - 6, 12, 12)
  elseif id == "rew" then
    lg.polygon("fill", cx, cy - 6, cx, cy + 6, cx - 7, cy); lg.polygon("fill", cx + 7, cy - 6, cx + 7, cy + 6, cx, cy)
  elseif id == "fwd" then
    lg.polygon("fill", cx - 7, cy - 6, cx - 7, cy + 6, cx, cy); lg.polygon("fill", cx, cy - 6, cx, cy + 6, cx + 7, cy)
  elseif id == "rec" then lg.circle("fill", cx, cy, 6)
  end
end

function T.draw(x, y)
  local lg = love.graphics
  local C = A.COL
  local e = A.engine
  if e.playing then A.paused = nil end
  local lit = {
    play = e.playing, pause = A.paused ~= nil, stop = not e.playing and not A.paused, rec = A.record,
  }
  for i, b in ipairs(BUTTONS) do
    local bx = x + (i - 1) * (BW + GAP)
    local on = lit[b.id]
    -- black keys with a gold frame; the lit one turns red
    lg.setColor(0.30, 0.06, 0.02); lg.rectangle("fill", bx, y, BW, BH, 3, 3)
    lg.setColor(on and { 0.62, 0.05, 0.06 } or { 0.035, 0.010, 0.035 })
    lg.rectangle("fill", bx + 2, y + 2, BW - 4, BH - 4, 2, 2)
    lg.setColor(on and C.cursor or { 0.95, 0.50, 0.08 }); lg.setLineWidth(1.5)
    lg.rectangle("line", bx + 1, y + 1, BW - 2, BH - 2, 3, 3); lg.setLineWidth(1)
    local fg = on and { 1, 0.95, 0.55 } or (b.id == "rec" and C.red or { 1.0, 0.80, 0.15 })
    icon(lg, b.id, bx, y, fg)
    A.hit(bx, y, BW, BH, {
      hover = function() A.tip = b.tip end,
      click = function(btn)
        if b.id == "play" then T.play(btn == 2)
        elseif b.id == "pause" then T.pause()
        elseif b.id == "stop" then T.stop()
        elseif b.id == "rew" then T.rewind()
        elseif b.id == "fwd" then T.forward()
        elseif b.id == "rec" then T.toggleRecord() end
      end,
      repeatFn = (b.id == "rew" or b.id == "fwd") and function()
        if b.id == "rew" then T.rewind() else T.forward() end
      end or nil,
    })
  end
end

return T
