-- scr_song.lua : order list with Renoise-style pattern matrix, song settings
local A = require("app")
local Song = require("song")

local S = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp
local NUM_CH = Song.NUM_CH

S.col, S.sel = 1, 1

local SETTINGS = {
  { name = "BPM", get = function() return A.song.bpm end,
    set = function(v) A.edit(); A.song.bpm = clamp(v, 32, 255, 125) end, step = 1, big = 10 },
  { name = "Speed (ticks per row)", get = function() return A.song.speed end,
    set = function(v) A.edit(); A.song.speed = clamp(v, 1, 31, 6) end, step = 1, big = 3 },
  { name = "Edit step", get = function() return A.song.step end,
    set = function(v) A.edit(); A.song.step = clamp(v, 0, 16, 1) end, step = 1, big = 4 },
  { name = "Pattern length (current)", get = function() return A.curPat().rows end,
    set = function(v) A.edit(); local p = A.curPat(); p.rows = clamp(v, 1, Song.MAX_ROWS, 64); Song.ensureRows(p, p.rows)
      A.row = min(A.row, p.rows - 1) end, step = 1, big = 16 },
  { name = "Rows per beat (highlight)", get = function() return A.settings.rpb end,
    set = function(v) A.settings.rpb = clamp(v, 2, 16, 4); A.saveSettings() end, step = 1, big = 4 },
  { name = "Master volume", get = function() return A.settings.master end,
    set = function(v) A.settings.master = clamp(v, 5, 100, 45); A.engine.master = A.settings.master / 100; A.saveSettings() end,
    step = 5, big = 20 },
  { name = "Swap A/B and X/Y", get = function() return A.settings.swap and "ON" or "OFF" end,
    toggle = function() A.settings.swap = not A.settings.swap; A.held = {}; A.rep = {}; A.saveSettings()
      A.say("Face buttons " .. (A.settings.swap and "swapped" or "normal")) end },
}

-- which tracks of a pattern contain notes (cached until the next edit)
local matrixCache, matrixStamp = {}, -1
local function trackUse(p)
  if matrixStamp ~= A.editCount then matrixCache, matrixStamp = {}, A.editCount end
  local m = matrixCache[p]
  if m then return m end
  m = {}
  local pat = A.song.patterns[p]
  if pat then
    for r = 1, pat.rows do
      local row = pat.data[r]
      for c = 1, NUM_CH do
        if row and row[c].note then m[c] = (m[c] or 0) + 1 end
      end
    end
  end
  matrixCache[p] = m
  return m
end

function S.press(b)
  local order = A.song.order
  if b == "l1" or b == "r1" then S.col = 3 - S.col; return end
  if b == "start" then A.toggleSong(A.ordIdx); return end
  if b == "y" and S.col == 2 then A.togglePattern(); return end
  if S.col == 1 then
    if b == "a" then A.aUsed = false
    elseif b == "b" then
      if #order > 1 then
        A.edit()
        table.remove(order, A.ordIdx)
        A.ordIdx = min(A.ordIdx, #order)
      else A.say("The song needs at least one order entry") end
    elseif b == "y" or b == "x" then
      local p = Song.firstUnusedPattern(A.song)
      if not p then A.say("No free patterns left"); return end
      A.edit()
      if b == "x" then
        A.song.patterns[p] = Song.copyPattern(Song.getPattern(A.song, order[A.ordIdx]))
        A.say(string.format("Cloned pattern %02d into %02d", order[A.ordIdx] - 1, p - 1))
      else
        Song.getPattern(A.song, p)
        A.say(string.format("Added empty pattern %02d", p - 1))
      end
      table.insert(order, A.ordIdx + 1, p)
      A.ordIdx = A.ordIdx + 1
    elseif b == "l2" or b == "r2" then
      -- move entry up / down (Renoise drag in the sequencer)
      local j = A.ordIdx + (b == "l2" and -1 or 1)
      if j >= 1 and j <= #order then
        A.edit()
        order[A.ordIdx], order[j] = order[j], order[A.ordIdx]
        A.ordIdx = j
      end
    end
  else
    if b == "a" then A.aUsed = false end
  end
end

function S.release(b)
  if b == "a" and S.col == 1 and not A.aUsed then
    A.patIdx = A.song.order[A.ordIdx]
    A.row = 0
    A.goScreen("pattern")
  end
end

function S.dir(d)
  local order = A.song.order
  if S.col == 1 then
    if A.held.a then
      local delta = (d == "up" and 1) or (d == "down" and -1) or (d == "right" and 10) or -10
      A.edit()
      order[A.ordIdx] = clamp(order[A.ordIdx] + delta, 1, Song.MAX_PAT, 1)
      Song.getPattern(A.song, order[A.ordIdx])
      A.aUsed = true
    elseif d == "up" then A.ordIdx = max(1, A.ordIdx - 1)
    elseif d == "down" then A.ordIdx = min(#order, A.ordIdx + 1) end
  else
    if d == "up" then S.sel = (S.sel - 2) % #SETTINGS + 1
    elseif d == "down" then S.sel = S.sel % #SETTINGS + 1
    else
      local it = SETTINGS[S.sel]
      if it.toggle then it.toggle()
      else
        local sgn = d == "right" and 1 or -1
        it.set(it.get() + sgn * (A.held.a and it.big or it.step))
        if A.held.a then A.aUsed = true end
      end
    end
  end
end

S.help = {
  "Order: D-pad move   hold A+D-pad: pattern number   tap A: edit pattern   Y: new   X: clone   B: delete   L2/R2: move entry",
  "L1/R1: order list / settings   Settings: left/right change (hold A = bigger steps)   START: play from the selected entry",
}

function S.draw()
  local lg = love.graphics
  local C = A.COL
  local s, e = A.song, A.engine
  local order = s.order
  local LH = 22
  A.box(20, 76, 560, A.H - 136, "SEQUENCER  +  PATTERN MATRIX", S.col == 1)
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.print("POS  PATTERN", 36, 102)
  for c = 1, NUM_CH do lg.print(tostring(c), 236 + (c - 1) * 40 + 14, 102) end
  lg.setFont(A.font)
  local nVis = floor((A.H - 250) / LH)
  local first = max(1, min(A.ordIdx - floor(nVis / 2), #order - nVis + 1))
  for i = first, min(#order, first + nVis - 1) do
    local y = 124 + (i - first) * LH
    local playing = e.playing and e.mode == "song" and e.curOrd == i
    if i == A.ordIdx then
      lg.setColor(S.col == 1 and C.cursor or C.cur)
      lg.rectangle("fill", 28, y - 2, 196, LH - 2)
    elseif playing then
      lg.setColor(C.play); lg.rectangle("fill", 28, y - 2, 196, LH - 2)
    end
    local dark = i == A.ordIdx and S.col == 1
    lg.setColor(dark and C.dark or (playing and C.cursor or C.text))
    lg.print(string.format("%s%02d   PAT %02d", playing and ">" or " ", i - 1, order[i] - 1), 32, y)
    local use = trackUse(order[i])
    for c = 1, NUM_CH do
      local x = 236 + (c - 1) * 40
      local n = use[c] or 0
      if n > 0 then
        local a = min(1, 0.35 + n / 32)
        lg.setColor(C.accent[1], C.accent[2], C.accent[3], a)
        if e.mute[c] then lg.setColor(C.dim2) end
      else
        lg.setColor(C.dim2)
      end
      lg.rectangle("fill", x, y, 34, LH - 6)
    end
  end
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.print("Each block shows how busy a track is in that pattern.", 36, A.H - 84)

  A.box(600, 76, 404, 262, "SONG SETTINGS", S.col == 2)
  lg.setFont(A.font)
  for i, it in ipairs(SETTINGS) do
    local y = 106 + (i - 1) * 32
    if i == S.sel then
      lg.setColor(S.col == 2 and C.cursor or C.cur)
      lg.rectangle("fill", 608, y - 5, 388, 28)
    end
    local dark = i == S.sel and S.col == 2
    lg.setColor(dark and C.dark or C.text)
    lg.print(it.name, 618, y)
    lg.print(tostring(it.get()), 920, y)
  end

  A.box(600, 352, 404, A.H - 412, "INFO", false)
  lg.setFont(A.font); lg.setColor(C.text)
  local secs = A.songSeconds()
  local used, nUsed = {}, 0
  for _, p in ipairs(order) do if not used[p] then used[p] = true; nUsed = nUsed + 1 end end
  local lines = {
    "File: " .. (A.fileName or "(not saved yet)") .. (A.dirty and " *" or ""),
    string.format("Order entries: %d", #order),
    string.format("Different patterns: %d", nUsed),
    string.format("Length: about %d:%02d", floor(secs / 60), floor(secs) % 60),
    "",
    "A row lasts speed x 2.5 / BPM seconds.",
    "Speed 6 at 125 BPM = 4 rows per beat.",
    "Undo history: " .. #A.undo .. " steps",
  }
  for i, l in ipairs(lines) do lg.print(l, 616, 384 + (i - 1) * 26) end
end

return S
