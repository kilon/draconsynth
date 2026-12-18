-- scr_pattern.lua : pattern editor (Renoise-style block editing, undo, context menu)
local A = require("app")
local Song = require("song")

local P = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp
local NUM_CH = Song.NUM_CH
local OFF = Song.NOTE_OFF
local COL_OFF = { 0, 4, 7, 10, 11 }
local COL_W = { 3, 2, 2, 1, 2 }

local function moveRow(d)
  A.row = (A.row + d) % A.curPat().rows
end

local function moveCol(d)
  A.col = A.col + d
  if A.col > 5 then A.col = 1; A.ch = A.ch % NUM_CH + 1
  elseif A.col < 1 then A.col = 5; A.ch = (A.ch - 2) % NUM_CH + 1 end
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
  A.openMenu("PATTERN  -  " .. selTxt, {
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
    { label = "Undo", fn = A.doUndo },
    { label = "Redo", fn = A.doRedo },
  })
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
    local v = clamp((c.ins or A.ins) + up + big * 4, 1, Song.MAX_INS, 1)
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

------------------------------------------------------------------ input

function P.press(b)
  local h = A.held
  if b ~= "x" and h.x then A.xUsed = true end
  if b == "a" then
    if h.x then copyBlock(false); return end
    A.aUsed = false
    A.aStamped = stamp()
    if A.col == 1 then
      local c = A.curCell()
      if c.note and c.note >= 0 then A.engine:previewOn(c.ins or A.ins, c.note, c.vol) end
    end
  elseif b == "b" then
    A.bCombo = (h.x or h.a) and true or false
    if h.x then pasteBlock(false); return end
    if h.a and A.col == 1 then
      A.edit()
      local c = A.curCell()
      c.note, c.ins, c.vol = OFF, nil, nil
      A.aUsed = true
    else
      A.bMoved = false
    end
  elseif b == "x" then
    A.xUsed = false
  elseif b == "y" then
    if h.x then toggleMute(A.ch) else A.togglePattern() end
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
      A.ins = clamp(A.ins + (b == "l2" and -1 or 1), 1, Song.MAX_INS, 1)
      A.say(string.format("Instrument %02d %s", A.ins, A.song.instruments[A.ins].name))
    end
  end
end

function P.release(b)
  if b == "a" then
    A.engine:previewOff()
    if not A.aUsed and A.aStamped and A.col == 1 then moveRow(A.song.step) end
  elseif b == "b" then
    if not A.bMoved and not A.held.a and not A.held.x and not A.bCombo then
      if A.sel then A.sel = nil; A.say("Selection cleared") else clearField() end
    end
    A.bMoved, A.bCombo = false, false
  elseif b == "x" then
    if not A.xUsed then P.openMenu() end
  end
end

function P.dir(d)
  local h = A.held
  if h.x then A.xUsed = true end
  if h.a then adjust(d); A.aUsed = true; return end
  A.follow = false
  if h.b then
    -- Renoise style: hold B and move to mark a block (whole cells, by track)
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
  if d == "up" then moveRow(-1) elseif d == "down" then moveRow(1)
  elseif d == "left" then moveCol(-1) else moveCol(1) end
end

P.help = {
  "A: stamp   hold A+D-pad: edit value   A+B: note off   B: clear   hold B+D-pad: select block   tap X: block menu",
  "Y: play pattern   START: play song   L1/R1: track   L2/R2: instrument   X+L2/R2: undo/redo   X+D-pad: page / pattern",
}

------------------------------------------------------------------ drawing

function P.draw()
  local lg = love.graphics
  local C = A.COL
  local e = A.engine
  local pat = A.curPat()
  local CW, LH = A.CW, A.LH
  local GX = 52
  local CHW = 14 * CW
  local top = 70
  local rowsTop = top + 28
  local rowsBottom = A.H - 52
  local nVis = floor((rowsBottom - rowsTop) / LH)
  local first = max(0, min(A.row - floor(nVis / 2), pat.rows - nVis))
  local playingHere = e.playing and e.curPat == A.patIdx
  local rpb = A.settings.rpb
  local solo = e:anySolo()

  for c = 1, NUM_CH do
    local x = GX + (c - 1) * CHW
    lg.setColor(c == A.ch and C.panel2 or C.panel)
    lg.rectangle("fill", x, top, CHW - 4, 24)
    local muted = e.mute[c] or (solo and not e.solo[c])
    local v = muted and 0 or min(1, A.vu[c] or 0)
    lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.8)
    lg.rectangle("fill", x + 2, top + 19, (CHW - 8) * v, 3)
    lg.setFont(A.small)
    local label = "TRACK " .. c
    if e.solo[c] then label = label .. "  SOLO" elseif e.mute[c] then label = label .. "  MUTE" end
    lg.setColor(muted and C.red or (c == A.ch and C.accent or C.dim))
    lg.print(label, x + 4, top + 3)
  end

  local s1, s2, sc1, sc2
  if A.sel then
    s1, s2 = min(A.sel.r1, A.sel.r2), max(A.sel.r1, A.sel.r2)
    sc1, sc2 = min(A.sel.c1, A.sel.c2), max(A.sel.c1, A.sel.c2)
  end

  lg.setFont(A.font)
  for i = 0, nVis - 1 do
    local r = first + i
    if r >= 0 and r < pat.rows then
      local y = rowsTop + i * LH
      local bg
      if r % (rpb * 4) == 0 then bg = C.bar elseif r % rpb == 0 then bg = C.beat end
      if playingHere and r == e.curRow then bg = C.play end
      if r == A.row then bg = C.cur end
      if bg then lg.setColor(bg); lg.rectangle("fill", 0, y, A.W, LH) end
      if s1 and r >= s1 and r <= s2 then
        lg.setColor(C.sel)
        lg.rectangle("fill", GX + (sc1 - 1) * CHW - 3, y, (sc2 - sc1 + 1) * CHW - 2, LH)
      end
      if r == A.row then
        local cx = GX + (A.ch - 1) * CHW + COL_OFF[A.col] * CW
        lg.setColor(C.cursor)
        lg.rectangle("fill", cx - 2, y, COL_W[A.col] * CW + 4, LH)
      end
      lg.setColor(r % rpb == 0 and C.text or C.dim)
      lg.print(string.format(pat.rows > 100 and "%03d" or "%02d", r), 8, y)

      local row = pat.data[r + 1]
      local parts = {}
      local function add(color, str) parts[#parts + 1] = color; parts[#parts + 1] = str end
      for c = 1, NUM_CH do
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
        add(C.dim2, c < NUM_CH and " " or "")
      end
      lg.setColor(1, 1, 1)
      lg.print(parts, GX, y)
    end
  end
  lg.setColor(C.line)
  for c = 1, NUM_CH - 1 do
    local x = GX + c * CHW - CW * 0.5 - 1
    lg.line(x, top, x, rowsBottom)
  end
end

function P.status()
  if A.sel then
    local r1, r2, c1, c2 = block()
    return string.format("Selection: rows %02d-%02d, tracks %d-%d   (tap X for block menu, B to clear)", r1, r2, c1, c2)
  end
  if A.col >= 4 then
    local c = A.curCell()
    return "Effect " .. (Song.FX_DESC[c.fx or A.last.fx] or "")
  end
  return nil
end

return P
