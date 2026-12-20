-- scr_pattern.lua : pattern editor (Renoise-style block editing, undo, context menu)
local A = require("app")
local Song = require("song")
local W = require("widgets")

local P = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp
local NUM_CH = Song.NUM_CH
local VIS = 8          -- tracks on screen at once (8 on the Brick, up to 16 in a wide window); the view scrolls
A.chOff = 0            -- tracks scrolled off to the left

local function big() return A.bigUI and P.drawBig ~= nil end
local function gridX() return big() and 30 or 52 end   -- left edge of the first track (row numbers before it)

-- how many tracks fit across the window (Brick layout: 4, turned in pages)
local function updateVis()
  if big() then VIS = max(1, min(NUM_CH, floor((A.W - gridX() - 6) / (14 * (A.CW or 8.4)))))
  else VIS = max(8, min(NUM_CH, floor((A.W - 52 - 8) / (14 * (A.CW or 8.4))))) end
  return VIS
end
P.visibleTracks = updateVis

-- keep the cursor's track inside the view (Brick layout: whole pages of tracks)
local function followTrack()
  updateVis()
  if big() then A.chOff = floor((A.ch - 1) / VIS) * VIS
  elseif A.ch <= A.chOff then A.chOff = A.ch - 1
  elseif A.ch > A.chOff + VIS then A.chOff = A.ch - VIS end
  A.chOff = max(0, min(NUM_CH - VIS, A.chOff))
end

-- pages: groups of the tracks that fit on screen
function P.pages()
  updateVis()
  local list = {}
  local n = math.ceil(NUM_CH / VIS)
  for i = 1, n do
    local a = (i - 1) * VIS + 1
    list[i] = string.format("TRACKS %d-%d", a, min(NUM_CH, a + VIS - 1))
  end
  return list, min(n, floor((A.ch - 1) / VIS) + 1)
end
function P.setPage(i)
  updateVis()
  A.ch, A.col = min(NUM_CH, (i - 1) * VIS + 1), 1
  A.chOff = max(0, min(NUM_CH - VIS, A.ch - 1))
  followTrack()
end

-- scroll the view by d tracks; the cursor stays in view
local function scrollTracks(d)
  updateVis()
  A.chOff = max(0, min(NUM_CH - VIS, A.chOff + d))
  if A.ch <= A.chOff then A.ch = A.chOff + 1 elseif A.ch > A.chOff + VIS then A.ch = A.chOff + VIS end
end
P.scrollTracks = scrollTracks
local OFF = Song.NOTE_OFF
local COL_OFF = { 0, 4, 7, 10, 11 }
local COL_W = { 3, 2, 2, 1, 2 }

local function moveRow(d)
  A.row = (A.row + d) % A.curPat().rows
end

-- left/right walk the fields of the track (note, instrument, volume, effect, parameter); past the last field
-- the cursor goes on to the next row (and back to the previous one). L1/R1 change the track.
local function moveCol(d)
  A.col = A.col + d
  if A.col > 5 then A.col = 1; moveRow(1)
  elseif A.col < 1 then A.col = 5; moveRow(-1) end
end
P.moveCol = moveCol

-- edit mode (tap A): the cursor blinks, up/down change the field, left/right walk the fields, B leaves it
P.editing = false
function P.setEditing(on)
  P.editing = on and true or false
  A.say(on and "EDIT MODE: up/down change   left/right next field   A: enter last value   B: leave edit mode"
    or "Edit mode off")
end

local function setPattern(i)
  A.patIdx = clamp(i, 1, Song.MAX_PAT, 1)
  A.row = min(A.row, A.curPat().rows - 1)
  A.sel = nil
  A.say(string.format("Pattern %02d", A.patIdx - 1))
end

------------------------------------------------------------------ block helpers

local function block()
  if A.sel then
    local s = A.sel
    return min(s.r1, s.r2), max(s.r1, s.r2), min(s.c1, s.c2), max(s.c1, s.c2)
  end
  return 0, A.curPat().rows - 1, A.ch, A.ch -- whole current track
end

local function copyCell(c) return { note = c.note, ins = c.ins, vol = c.vol, fx = c.fx, fxp = c.fxp } end

local function copyBlock(cut)
  local r1, r2, c1, c2 = block()
  local pat = A.curPat()
  local clip = { w = c2 - c1 + 1, h = r2 - r1 + 1, rows = {} }
  if cut then A.edit() end
  for r = r1, r2 do
    local row = {}
    for c = c1, c2 do
      local cell = Song.getCell(pat, r, c)
      row[#row + 1] = copyCell(cell)
      if cut then cell.note, cell.ins, cell.vol, cell.fx, cell.fxp = nil, nil, nil, nil, nil end
    end
    clip.rows[#clip.rows + 1] = row
  end
  A.blockClip = clip
  A.say(string.format("%s %d rows x %d tracks", cut and "Cut" or "Copied", clip.h, clip.w))
end

local function pasteBlock(mix)
  local clip = A.blockClip
  if not clip then A.say("Clipboard is empty"); return end
  A.edit()
  local pat = A.curPat()
  for i, row in ipairs(clip.rows) do
    local r = A.row + i - 1
    if r >= pat.rows then break end
    for j, src in ipairs(row) do
      local c = A.ch + j - 1
      if c <= NUM_CH then
        local cell = Song.getCell(pat, r, c)
        if mix then
          for _, k in ipairs({ "note", "ins", "vol", "fx", "fxp" }) do
            if cell[k] == nil then cell[k] = src[k] end
          end
        else
          cell.note, cell.ins, cell.vol, cell.fx, cell.fxp = src.note, src.ins, src.vol, src.fx, src.fxp
        end
      end
    end
  end
  A.say(mix and "Mix-pasted" or "Pasted")
end

local function forBlock(fn)
  local r1, r2, c1, c2 = block()
  local pat = A.curPat()
  A.edit()
  for r = r1, r2 do
    for c = c1, c2 do fn(Song.getCell(pat, r, c), r, c) end
  end
end

local function transpose(d)
  forBlock(function(cell)
    if cell.note and cell.note >= 0 then cell.note = clamp(cell.note + d, 0, Song.MAX_NOTE, cell.note) end
  end)
  A.say("Transposed " .. (d > 0 and "+" or "") .. d)
end

local function interpolate()
  local r1, r2, c1, c2 = block()
  local pat = A.curPat()
  A.edit()
  local done = 0
  for c = c1, c2 do
    local a, b = Song.getCell(pat, r1, c), Song.getCell(pat, r2, c)
    if a.vol and b.vol and r2 > r1 then
      for r = r1, r2 do
        Song.getCell(pat, r, c).vol = floor(a.vol + (b.vol - a.vol) * (r - r1) / (r2 - r1) + 0.5)
      end
      done = done + 1
    end
    if a.fx and a.fx == b.fx and a.fxp and b.fxp and r2 > r1 then
      for r = r1, r2 do
        local cell = Song.getCell(pat, r, c)
        cell.fx = a.fx
        cell.fxp = floor(a.fxp + (b.fxp - a.fxp) * (r - r1) / (r2 - r1) + 0.5)
      end
      done = done + 1
    end
  end
  if done == 0 then A.say("Interpolate needs a volume or effect value on the first and last row")
  else A.say("Interpolated " .. done .. " column(s)") end
end

local function setIns()
  forBlock(function(cell) if cell.note and cell.note >= 0 then cell.ins = A.ins end end)
  A.say(string.format("Instrument %02d set", A.ins))
end

local function clearBlock()
  forBlock(function(cell) cell.note, cell.ins, cell.vol, cell.fx, cell.fxp = nil, nil, nil, nil, nil end)
  A.say("Cleared")
end

local function humanize()
  forBlock(function(cell)
    if cell.note and cell.note >= 0 then
      cell.vol = clamp((cell.vol or A.song.instruments[cell.ins or A.ins].vol) + math.random(-8, 4), 0, 64, 48)
    end
  end)
  A.say("Humanized volumes")
end

local function resizePattern(f)
  local pat = A.curPat()
  local new = clamp(floor(pat.rows * f), 1, Song.MAX_ROWS, pat.rows)
  if new == pat.rows then A.say("Pattern can't change size"); return end
  A.edit()
  if f > 1 then
    -- double: spread rows out (Renoise "Expand")
    local old = Song.copyPattern(pat)
    Song.ensureRows(pat, new)
    for r = 0, new - 1 do
      for c = 1, NUM_CH do
        local d = Song.getCell(pat, r, c)
        if r % 2 == 0 then
          local s = old.data[floor(r / 2) + 1] and old.data[floor(r / 2) + 1][c] or {}
          d.note, d.ins, d.vol, d.fx, d.fxp = s.note, s.ins, s.vol, s.fx, s.fxp
        else
          d.note, d.ins, d.vol, d.fx, d.fxp = nil, nil, nil, nil, nil
        end
      end
    end
  else
    -- halve: keep every second row (Renoise "Shrink")
    for r = 0, new - 1 do
      for c = 1, NUM_CH do
        local s = Song.getCell(pat, r * 2, c)
        local d = Song.getCell(pat, r, c)
        d.note, d.ins, d.vol, d.fx, d.fxp = s.note, s.ins, s.vol, s.fx, s.fxp
      end
    end
  end
  pat.rows = new
  Song.ensureRows(pat, new)
  A.row = min(A.row, new - 1)
  A.sel = nil
  A.say((f > 1 and "Expanded" or "Shrunk") .. " to " .. new .. " rows")
end

local function toggleMute(c)
  A.engine.mute[c] = not A.engine.mute[c]
  A.say((A.engine.mute[c] and "Muted" or "Unmuted") .. " track " .. c)
end

local function toggleSolo(c)
  A.engine.solo[c] = not A.engine.solo[c]
  A.say((A.engine.solo[c] and "Solo" or "Un-solo") .. " track " .. c)
end

function P.openMenu()
  local selTxt = A.sel and "selection" or ("track " .. A.ch)
  local T = require("transport")
  A.openMenu("PATTERN  -  " .. selTxt, {
    { label = "Note keyboard (play notes with the buttons)", fn = function() require("kbd").open() end },
    { label = "Piano roll (track " .. A.ch .. ")", fn = function() require("roll").open() end },
    { label = (A.engine.playing and "Pause" or (A.paused and "Resume" or "Play song")), fn = function()
      if A.engine.playing or A.paused then T.pause() else T.play() end end },
    { label = "Play / stop this pattern (loop)", fn = function() A.togglePattern() end },
    { label = "Stop (twice: back to the start)", fn = T.stop },
    { label = "Rewind (previous order entry)", fn = T.rewind },
    { label = "Forward (next order entry)", fn = T.forward },
    { label = A.record and "Record OFF" or "Record ON (A enters notes on the playing row)", fn = T.toggleRecord },
    { label = "Copy", fn = function() copyBlock(false) end },
    { label = "Cut", fn = function() copyBlock(true) end },
    { label = "Paste at cursor", fn = function() pasteBlock(false) end },
    { label = "Mix-paste (fill empty fields)", fn = function() pasteBlock(true) end },
    { label = "Transpose +1", fn = function() transpose(1) end },
    { label = "Transpose -1", fn = function() transpose(-1) end },
    { label = "Transpose +12 (octave)", fn = function() transpose(12) end },
    { label = "Transpose -12 (octave)", fn = function() transpose(-12) end },
    { label = "Interpolate volume / effect", fn = interpolate },
    { label = "Set current instrument", fn = setIns },
    { label = "Humanize volumes", fn = humanize },
    { label = "Clear", fn = clearBlock },
    { label = "Select whole track", fn = function() A.sel = { r1 = 0, r2 = A.curPat().rows - 1, c1 = A.ch, c2 = A.ch } end },
    { label = "Select whole pattern", fn = function() A.sel = { r1 = 0, r2 = A.curPat().rows - 1, c1 = 1, c2 = NUM_CH } end },
    { label = "Expand pattern x2", fn = function() resizePattern(2) end },
    { label = "Shrink pattern /2", fn = function() resizePattern(0.5) end },
    { label = "Mute / unmute track", fn = function() toggleMute(A.ch) end },
    { label = "Solo / unsolo track", fn = function() toggleSolo(A.ch) end },
    { label = "Show tracks 1-8", fn = function() A.ch = 1; A.chOff = 0 end },
    { label = "Show tracks 9-16", fn = function() A.ch = 9; A.chOff = 8 end },
    { label = "Undo", fn = A.doUndo },
    { label = "Redo", fn = A.doRedo },
    { label = "Note off at cursor", fn = function()
      A.edit(); local c = A.curCell(); c.note, c.ins, c.vol = OFF, nil, nil end },
    { label = "Clear field at cursor", fn = function() P.clearField() end },
    { label = "Effect list (pick an effect for this row)", fn = function() P.fxMenu() end },
    { label = "Exit", fn = function() P.exitApp() end },
  })
end

-- leave DraconSynth (asks first when the song has unsaved changes)
function P.exitApp()
  if not A.dirty then love.event.quit(); return end
  A.openMenu("UNSAVED CHANGES - EXIT?", {
    { label = "Save and exit", fn = function() A.saveSong(false); love.event.quit() end },
    { label = "Exit without saving", fn = function() love.event.quit() end },
    { label = "Cancel", fn = function() end },
  })
end

-- the effects with their names (A on the effect letter): picking one puts it into the cell
function P.fxMenu()
  local items = {}
  for _, f in ipairs(Song.FX) do
    items[#items + 1] = { label = Song.FX_DESC[f] or f, fn = function()
      A.edit()
      local c = A.curCell()
      c.fx, c.fxp, A.last.fx = f, c.fxp or 0, f
      A.col = 5
      A.say(Song.FX_DESC[f] .. "   (now set the value: up/down)")
    end }
  end
  items[#items + 1] = { label = "(no effect: clear)", fn = function()
    A.edit(); local c = A.curCell(); c.fx, c.fxp = nil, nil end }
  A.openMenu("EFFECTS  -  row " .. A.row .. ", track " .. A.ch, items)
end

------------------------------------------------------------------ cell editing

local function stamp()
  local c, L, col = A.curCell(), A.last, A.col
  if col == 1 then
    if c.note == nil then A.edit(); c.note = L.note; c.ins = A.ins; return true end
    if c.note >= 0 then L.note = c.note end
    if c.ins then A.ins = c.ins end
  elseif col == 2 then
    if c.ins == nil then A.edit(); c.ins = A.ins; return true end
    A.ins = c.ins
  elseif col == 3 then
    if c.vol == nil then A.edit(); c.vol = L.vol; return true end
    L.vol = c.vol
  elseif col == 4 then
    if c.fx == nil then A.edit(); c.fx = L.fx; c.fxp = c.fxp or L.fxp; return true end
    L.fx = c.fx
  else
    if c.fxp == nil then A.edit(); c.fx = c.fx or L.fx; c.fxp = L.fxp; return true end
    L.fxp = c.fxp
  end
  return false
end

local function fxIndex(f)
  for i, v in ipairs(Song.FX) do if v == f then return i end end
  return 1
end

local function adjust(d)
  local c, L = A.curCell(), A.last
  local up = (d == "up" and 1) or (d == "down" and -1) or 0
  local big = (d == "right" and 1) or (d == "left" and -1) or 0
  A.edit()
  local col = A.col
  if col == 1 then
    local n = (c.note and c.note >= 0) and c.note or L.note
    n = clamp(n + up + big * 12, 0, Song.MAX_NOTE, 48)
    c.note, c.ins, L.note = n, c.ins or A.ins, n
    A.engine:previewOn(c.ins, n, c.vol)
  elseif col == 2 then
    -- only the song's instruments (the used ones): up/down = next / previous, left/right = 4 at a time
    local v = A.stepIns(c.ins or A.ins, up + big * 4, false, false)
    if not A.insUsed(v) then A.say("This song has no instruments yet: make one on the INSTR screen") end
    c.ins, A.ins = v, v
  elseif col == 3 then
    local v = clamp((c.vol or L.vol) + up + big * 8, 0, 64, 48)
    c.vol, L.vol = v, v
  elseif col == 4 then
    local i = (fxIndex(c.fx or L.fx) - 1 + up + big) % #Song.FX + 1
    c.fx, c.fxp, L.fx = Song.FX[i], c.fxp or 0, Song.FX[i]
  else
    local v = clamp((c.fxp or L.fxp) + up + big * 16, 0, 255, 0)
    c.fxp, c.fx, L.fxp = v, c.fx or L.fx, v
  end
end

local function clearField()
  local c = A.curCell()
  A.edit()
  if A.col == 1 then c.note, c.ins, c.vol = nil, nil, nil
  elseif A.col == 2 then c.ins = nil
  elseif A.col == 3 then c.vol = nil
  else c.fx, c.fxp = nil, nil end
end

P.clearField = clearField
P.adjust = function(d) adjust(d) end

-- hold X: hear this track's row (its note, or the last note above it with this row's instrument / volume)
function P.previewRow()
  local pat = A.curPat()
  local c = A.curCell()
  local note, ins, vol = c.note, c.ins, c.vol
  if not note or note < 0 then
    note = nil
    for r = A.row, 0, -1 do
      local x = pat.data[r + 1][A.ch]
      if x.note and x.note >= 0 then note = x.note; ins = ins or x.ins; break end
      if x.note then break end                    -- a note off: nothing sounds here
    end
  end
  if not note then A.say("Nothing to hear on this row"); return false end
  A.engine:previewOn(ins or A.ins, note, vol)
  return true
end

-- a note changed with up/down in edit mode sounds for a moment
local previewUntil
local function shortPreview() previewUntil = love.timer.getTime() + 0.35 end

------------------------------------------------------------------ mouse

-- character offset inside a track (0..13) -> field: note, instrument, volume, effect, parameter
local FIELD_AT = { [0] = 1, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 5, 5, 5 }

local grab = nil   -- left-drag state: { r, c } where the drag started

local function mouseCell(mx, my, g)
  local pat = A.curPat()
  local r = clamp(g.first + floor((my - g.rowsTop) / A.LH), 0, pat.rows - 1, 0)
  local rel = mx - g.GX
  local vc = clamp(floor(rel / g.CHW) + 1, 1, VIS, 1)
  local k = clamp(floor((rel - (vc - 1) * g.CHW) / A.CW), 0, 13, 0)
  return r, A.chOff + vc, FIELD_AT[k]
end

local function gridHandlers(g)
  return {
    click = function(b, mx, my, double)
      local r, c, col = mouseCell(mx, my, g)
      if b == 1 then
        A.row, A.ch, A.col, A.follow = r, c, col, false
        A.sel = nil
        grab = { r = r, c = c }
        if double then
          -- like tapping A on the Brick: enter the last note / value, preview it
          local stamped = stamp()
          local cell = A.curCell()
          if A.col == 1 and cell.note and cell.note >= 0 then A.engine:previewOn(cell.ins or A.ins, cell.note, cell.vol) end
          if stamped and A.col == 1 then moveRow(A.song.step) end
        end
      elseif b == 2 then
        local inSel = false
        if A.sel then
          local r1, r2, c1, c2 = block()
          inSel = r >= r1 and r <= r2 and c >= c1 and c <= c2
        end
        if not inSel then A.row, A.ch, A.col, A.sel = r, c, col, nil end
        P.openMenu()
      elseif b == 3 then
        A.row = r
        A.engine:play("pattern", nil, A.patIdx, r); A.follow = true
      end
    end,
    drag = function(mx, my)
      if not grab then return end
      local r, c = mouseCell(mx, my, g)
      if r ~= grab.r or c ~= grab.c or A.sel then
        A.sel = { r1 = grab.r, r2 = r, c1 = grab.c, c2 = c }
        A.row, A.ch = r, c
      end
    end,
    up = function() grab = nil; A.engine:previewOff() end,
    wheel = function(dy, mx, my)
      if A.shiftDown() and not A.ctrlDown() then scrollTracks(dy > 0 and -1 or 1); return end
      if A.ctrlDown() then
        -- Ctrl+wheel edits the field under the mouse (Shift: octave / bigger steps)
        local r, c, col = mouseCell(mx, my, g)
        A.row, A.ch, A.col, A.follow = r, c, col, false
        if A.shiftDown() then adjust(dy > 0 and "right" or "left") else adjust(dy > 0 and "up" or "down") end
        A.engine:previewOff()
      else
        A.follow = false
        A.row = clamp(A.row - dy * 2, 0, A.curPat().rows - 1, 0)
      end
    end,
  }
end

------------------------------------------------------------------ input

function P.press(b)
  local Roll = require("roll")
  if Roll.on then Roll.press(b); return end
  local h = A.held
  if b ~= "x" and h.x then
    if not A.xUsed then A.engine:previewOff() end
    A.xUsed = true
  end
  if b == "a" then
    if h.x then copyBlock(false); return end
    A.aUsed = false
    A.aStamped = false
    if P.editing then
      if A.col == 4 then return end                 -- the effect list opens when A is let go
      A.aStamped = stamp()
      if A.col == 1 then
        local c = A.curCell()
        if c.note and c.note >= 0 then A.engine:previewOn(c.ins or A.ins, c.note, c.vol) end
      end
    end
  elseif b == "b" then
    A.bCombo = (h.x or h.a) and true or false
    if h.x then pasteBlock(false); return end
    if h.a and A.col == 1 then
      A.edit()
      local c = A.curCell()
      c.note, c.ins, c.vol = OFF, nil, nil
      A.aUsed = true
    elseif h.a then
      clearField(); A.aUsed = true          -- A+B on another field: clear it
    else
      A.bMoved = false
    end
  elseif b == "x" then
    A.xUsed = false
    P.previewRow()
  elseif b == "y" then
    -- tap Y = the pattern menu (main.lua); X + Y = mute the track
    if h.x then toggleMute(A.ch); A.yUsed, A.xUsed = true, true end
  elseif b == "start" then
    if h.x then toggleSolo(A.ch) else A.toggleSong() end
  elseif b == "l1" or b == "r1" then
    local d = b == "l1" and -1 or 1
    if h.x then
      A.song.step = clamp(A.song.step + d, 0, 16, 1); A.say("Edit step " .. A.song.step)
    else
      A.ch = (A.ch - 1 + d) % NUM_CH + 1
    end
  elseif b == "l2" or b == "r2" then
    if h.x then
      if b == "l2" then A.doUndo() else A.doRedo() end
    else
      A.ins = A.stepIns(A.ins, b == "l2" and -1 or 1, false, false)
      A.say(string.format("Instrument %02d %s", A.ins, A.song.instruments[A.ins].name))
    end
  end
end

function P.release(b)
  local Roll = require("roll")
  if Roll.on then Roll.release(b); return end
  if b == "a" then
    A.engine:previewOff()
    if A.aUsed then return end
    if A.col == 4 then
      if not P.editing then P.editing = true end
      P.fxMenu()
    elseif not P.editing then
      P.setEditing(true)
    elseif A.aStamped and A.col == 1 then
      moveRow(A.song.step)
    end
  elseif b == "b" then
    if not A.bMoved and not A.held.a and not A.held.x and not A.bCombo then
      if A.sel then A.sel = nil; A.say("Selection cleared")
      elseif P.editing then P.setEditing(false) end
    end
    A.bMoved, A.bCombo = false, false
  elseif b == "x" then
    A.engine:previewOff()
  end
end

function P.dir(d)
  local Roll = require("roll")
  if Roll.on then Roll.dir(d); return end
  local h = A.held
  if h.x then
    if not A.xUsed then A.engine:previewOff() end
    A.xUsed = true
  end
  if h.a then adjust(d); A.aUsed = true; shortPreview(); return end
  A.follow = false
  if h.b or (A.record and A.shiftDown()) then
    -- Renoise style: hold B (or Shift while recording) and move to mark a block (whole cells, by track)
    if not A.bMoved or not A.sel then
      A.sel = { r1 = A.row, r2 = A.row, c1 = A.ch, c2 = A.ch }
    end
    A.bMoved = true
    local rows = A.curPat().rows
    if d == "up" then A.row = max(0, A.row - 1) elseif d == "down" then A.row = min(rows - 1, A.row + 1)
    elseif d == "left" then A.ch = max(1, A.ch - 1) else A.ch = min(NUM_CH, A.ch + 1) end
    A.sel.r2, A.sel.c2 = A.row, A.ch
    return
  end
  if h.x then
    if d == "up" then moveRow(-16) elseif d == "down" then moveRow(16)
    elseif d == "left" then setPattern(A.patIdx - 1) else setPattern(A.patIdx + 1) end
    return
  end
  if P.editing and (d == "up" or d == "down") then
    adjust(d); shortPreview(); return
  end
  if d == "up" then moveRow(-1) elseif d == "down" then moveRow(1)
  elseif d == "left" then moveCol(-1) else moveCol(1) end
end

P.GRID_HELP = {
  "Left/right: next field (then next row)   up/down: row   tap A: EDIT MODE (blinking cursor)   B: back / leave   hold X: hear the row",
  "EDIT MODE: up/down change the value   left/right: next field   A: enter the last value   A on the effect letter: effect list   B: leave",
  "Hold A+D-pad: quick edit   A+B: clear the field (note column: note off)   hold B+D-pad: select block   L1/R1: track   L2/R2: instrument   Y: menu (play pattern, piano roll...)   X+Y: mute   START: song",
  "MENU: piano roll, block menu (copy, paste, transpose...), transport, undo/redo, exit   X+L2/R2: undo/redo   X+D-pad: page / pattern",
  "Brick: the two LED buttons under the screen = previous / next page (as SELECT+left/right)",
}
P.help = P.GRID_HELP
P.mouseHelp = "Mouse: click field  drag: select  dbl-click: enter note  Ctrl+wheel: change  Shift+wheel / strip below: tracks  right: menu  middle: play row"

------------------------------------------------------------------ drawing

-- track bank strip under the grid: 16 track cells, the 8 on screen lit; "<" ">" scroll
local function drawTrackBank(y, off)
  local lg = love.graphics
  local C = A.COL
  local e = A.engine
  lg.setFont(A.small)
  lg.setColor(C.dim)
  lg.print(string.format("TRACKS %d-%d / %d", off + 1, off + VIS, NUM_CH), 8, y + 2)
  local x0, cw = 150, 46
  W.stepButton(x0 - 26, y, 22, 18, -1, off == 0)
  A.hit(x0 - 26, y, 22, 18, { click = function(b) if b == 1 then scrollTracks(-1) end end,
    repeatFn = function() scrollTracks(-1) end })
  for c = 1, NUM_CH do
    local x = x0 + (c - 1) * cw
    local inView = c > off and c <= off + VIS
    local lvl = min(1, A.vu[c] or 0)
    lg.setColor(0.035, 0.010, 0.035); lg.rectangle("fill", x, y, cw - 4, 18, 3, 3)
    if inView then lg.setColor(0.22, 0.07, 0.20); lg.rectangle("fill", x, y, cw - 4, 18, 3, 3) end
    lg.setColor(C.line[1], C.line[2], C.line[3], inView and 0.9 or 0.4); lg.rectangle("line", x + 0.5, y + 0.5, cw - 5, 17, 3, 3)
    -- level glow
    if lvl > 0.01 and not e.mute[c] then
      lg.setColor(0.35, 1, 0.2, 0.25 + 0.5 * lvl); lg.rectangle("fill", x + 2, y + 14, (cw - 8) * lvl, 2)
    end
    lg.setColor(c == A.ch and C.cursor or (e.mute[c] and C.red or (inView and C.text or C.dim2)))
    lg.print(tostring(c), x + (cw - 4) / 2 - (c >= 10 and 7 or 3), y + 2)
    if c == A.ch then lg.rectangle("line", x + 0.5, y + 0.5, cw - 5, 17, 3, 3) end
    A.hit(x, y, cw - 4, 18, {
      click = function(b)
        if b == 1 then A.ch = c; A.col = 1 elseif b == 2 then toggleMute(c) elseif b == 3 then toggleSolo(c) end
      end,
      wheel = function(dy) scrollTracks(dy > 0 and -1 or 1) end,
    })
  end
  -- frame around the tracks on screen
  lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.8)
  lg.rectangle("line", x0 + off * cw - 2.5, y - 2.5, VIS * cw + 1, 23, 4, 4)
  local xr = x0 + NUM_CH * cw
  W.stepButton(xr, y, 22, 18, 1, off >= NUM_CH - VIS)
  A.hit(xr, y, 22, 18, { click = function(b) if b == 1 then scrollTracks(1) end end,
    repeatFn = function() scrollTracks(1) end })
end

function P.draw()
  if previewUntil and love.timer.getTime() > previewUntil then previewUntil = nil; A.engine:previewOff() end
  local Roll = require("roll")
  if Roll.on then Roll.draw(); return end
  local lg = love.graphics
  local C = A.COL
  local e = A.engine
  local pat = A.curPat()
  local CW, LH = A.CW, A.LH
  local isBig = big()
  local GX = gridX()
  local CHW = 14 * CW
  updateVis()
  A.chOff = max(0, min(NUM_CH - VIS, A.chOff))
  local top = isBig and 2 or 70
  local rowsTop = top + 28
  -- the track bank strip sits below the grid (desktop; the Brick layout has the PAGE drop-down)
  local rowsBottom = isBig and A.H - 4 or A.H - 52 - 22
  local nVis = floor((rowsBottom - rowsTop) / LH)
  local first = max(0, min(A.row - floor(nVis / 2), pat.rows - nVis))
  local playingHere = e.playing and e.curPat == A.patIdx
  local rpb = A.settings.rpb
  local solo = e:anySolo()

  -- the view follows the cursor (D-pad, L1/R1) through all 16 tracks
  followTrack()
  local off = A.chOff

  -- hardware track headers: status LED, name, LED level meter
  for vc = 1, VIS do
    local c = off + vc
    local x = GX + (vc - 1) * CHW
    local muted = e.mute[c] or (solo and not e.solo[c])
    -- header cell: black with a violet frame, red with a gold frame for the cursor's track
    lg.setColor(0, 0, 0, 0.5); lg.rectangle("fill", x + 1, top + 2, CHW - 4, 24, 3, 3)
    lg.setColor(c == A.ch and { 0.55, 0.05, 0.06 } or { 0.045, 0.014, 0.045 }); lg.rectangle("fill", x, top, CHW - 4, 24, 3, 3)
    lg.setColor(1, 1, 1, c == A.ch and 0.10 or 0.04); lg.rectangle("fill", x + 2, top + 2, CHW - 8, 9, 2, 2)
    lg.setLineWidth(c == A.ch and 2 or 1.5)
    lg.setColor(c == A.ch and C.cursor or C.line); lg.rectangle("line", x + 1, top + 1, CHW - 6, 22, 3, 3)
    lg.setLineWidth(1)
    local led = e.solo[c] and { 1, 0.72, 0.2 } or (muted and { 1, 0.2, 0.1 } or nil)
    if led then lg.setColor(led[1], led[2], led[3], 0.35); lg.circle("fill", x + 9, top + 9, 5); lg.setColor(led)
    else lg.setColor(0.30, 0.05, 0.04) end
    lg.rectangle("fill", x + 6, top + 6, 6, 5)
    lg.setFont(A.small)
    local label = "TRACK " .. c
    if e.solo[c] then label = label .. " SOLO" elseif e.mute[c] then label = label .. " MUTE" end
    lg.setColor(muted and C.red or (c == A.ch and { 1, 0.95, 0.55 } or C.text))
    lg.print(label, x + 17, top + 2)
    -- 16-segment level meter
    local v = muted and 0 or min(1, A.vu[c] or 0)
    local segs = 16
    local sw = (CHW - 14) / segs
    for k = 1, segs do
      local t = k / segs
      local on = t <= v + 0.001 and v > 0
      local colr = t > 0.85 and { 1, 0.2, 0.1 } or (t > 0.62 and { 1, 0.82, 0.12 } or { 0.30, 0.95, 0.18 })
      lg.setColor(colr[1], colr[2], colr[3], on and 1 or 0.14)
      lg.rectangle("fill", x + 5 + (k - 1) * sw, top + 18, sw - 1.5, 3)
    end
    A.hit(x, top, CHW - 4, 24, { click = function(b)
      if b == 1 then A.ch = c; A.col = 1 elseif b == 2 then toggleMute(c) elseif b == 3 then toggleSolo(c) end
    end })
  end
  -- pattern number: wheel or click on the left/right part of the row-number column header
  if isBig then
    lg.setFont(A.font); lg.setColor(C.label); lg.print(string.format("%02d", A.patIdx - 1), 5, top + 3)
  else W.lcdStrip(0, top, GX - 4, 24, string.format("P%02d", A.patIdx - 1), false) end
  A.hit(0, top, GX - 4, 24, {
    click = function(b) if b == 1 then setPattern(A.patIdx + 1) elseif b == 2 then setPattern(A.patIdx - 1) end end,
    wheel = function(dy) setPattern(A.patIdx + dy) end,
  })
  A.hit(0, rowsTop, A.W, nVis * LH, gridHandlers({ GX = GX, CHW = CHW, rowsTop = rowsTop, first = first }))

  local s1, s2, sc1, sc2
  if A.sel then
    s1, s2 = min(A.sel.r1, A.sel.r2), max(A.sel.r1, A.sel.r2)
    sc1, sc2 = min(A.sel.c1, A.sel.c2), max(A.sel.c1, A.sel.c2)
  end

  W.screenBack(4, rowsTop - 2, A.W - 8, nVis * LH + 4)
  lg.setFont(A.gridFont or A.font)
  for i = 0, nVis - 1 do
    local r = first + i
    if r >= 0 and r < pat.rows then
      local y = rowsTop + i * LH
      local bg
      if r % (rpb * 4) == 0 then bg = C.bar elseif r % rpb == 0 then bg = C.beat end
      if playingHere and r == e.curRow then bg = C.play end
      if r == A.row then bg = C.cur end
      if bg then lg.setColor(bg); lg.rectangle("fill", 4, y, A.W - 8, LH) end
      if s1 and r >= s1 and r <= s2 then
        local v1, v2 = max(sc1, off + 1) - off, min(sc2, off + VIS) - off
        if v2 >= v1 then
          lg.setColor(C.sel)
          lg.rectangle("fill", GX + (v1 - 1) * CHW - 3, y, (v2 - v1 + 1) * CHW - 2, LH)
        end
      end
      if r == A.row then
        local cx = GX + (A.ch - off - 1) * CHW + COL_OFF[A.col] * CW
        if P.editing then
          -- edit mode: the cursor blinks inside a frame that stays
          lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], (love.timer.getTime() * 2.5) % 1 < 0.55 and 1 or 0.2)
          lg.rectangle("fill", cx - 2, y, COL_W[A.col] * CW + 4, LH)
          lg.setColor(1, 1, 1); lg.rectangle("line", cx - 2.5, y - 0.5, COL_W[A.col] * CW + 5, LH + 1)
        else
          lg.setColor(C.cursor)
          lg.rectangle("fill", cx - 2, y, COL_W[A.col] * CW + 4, LH)
        end
      end
      lg.setColor(r % rpb == 0 and C.text or C.dim)
      lg.print(string.format(pat.rows > 100 and "%03d" or "%02d", r), isBig and 5 or 8, y)

      local row = pat.data[r + 1]
      local parts = {}
      local function add(color, str) parts[#parts + 1] = color; parts[#parts + 1] = str end
      for vc = 1, VIS do
        local c = off + vc
        local cell = row[c]
        local muted = e.mute[c] or (solo and not e.solo[c])
        local cur = (r == A.row and c == A.ch)
        local function colr(base, colIdx, empty)
          if cur and A.col == colIdx then return C.dark end
          if empty then return C.dim2 end
          if muted then return C.dim end
          return base
        end
        local n = cell.note
        add(colr(n == OFF and C.fx or C.note, 1, n == nil), Song.noteName(n))
        add(C.dim2, " ")
        add(colr(C.ins, 2, cell.ins == nil), cell.ins and string.format("%02d", cell.ins) or "..")
        add(C.dim2, " ")
        add(colr(C.vol, 3, cell.vol == nil), cell.vol and string.format("%02d", cell.vol) or "..")
        add(C.dim2, " ")
        add(colr(C.fx, 4, cell.fx == nil), cell.fx or ".")
        add(colr(C.prm, 5, cell.fxp == nil), cell.fxp and string.format("%02X", cell.fxp) or "..")
        add(C.dim2, vc < VIS and " " or "")
      end
      lg.setColor(1, 1, 1)
      lg.print(parts, GX, y)
    end
  end
  -- column borders: dragon tail scales
  for vc = 1, VIS - 1 do
    local x = GX + vc * CHW - CW * 0.5 - 1
    W.tail(x, rowsTop, rowsBottom, 0.55)
  end
  W.screenFront(4, rowsTop - 2, A.W - 8, nVis * LH + 4)
  if not isBig then drawTrackBank(rowsBottom + 4, off) end
  if A.record then
    -- red frame while recording, like Renoise's edit mode
    lg.setColor(C.red); lg.setLineWidth(2)
    lg.rectangle("line", 1, top - 2, A.W - 2, rowsBottom - top + 4)
    lg.setLineWidth(1)
  end
end

-- the Brick layout: the same editor, 4 tracks at a time (PAGE drop-down / SELECT + left/right)
function P.drawBig() P.draw() end

function P.status()
  if A.sel then
    local r1, r2, c1, c2 = block()
    return string.format("Selection: rows %02d-%02d, tracks %d-%d   (MENU: block menu, B: clear)", r1, r2, c1, c2)
  end
  if require("roll").on then return nil end
  if A.col >= 4 then
    local c = A.curCell()
    return "Effect " .. (Song.FX_DESC[c.fx or A.last.fx] or "") .. (A.col == 4 and "   (A: effect list)" or "")
  end
  return nil
end

return P
