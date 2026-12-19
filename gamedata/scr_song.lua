-- scr_song.lua : order list with Renoise-style pattern matrix, song settings
local A = require("app")
local Song = require("song")
local W = require("widgets")

local S = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp
local NUM_CH = Song.NUM_CH
local MW = floor(320 / NUM_CH)   -- width of one track column in the pattern matrix (wider in a wide window)
local PW = 560                   -- width of the sequencer panel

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
  { name = "Genre", get = function() return (A.song.genre or "") ~= "" and A.song.genre:upper() or "---" end,
    cycle = function(d) S.setGenre(d) end },
}

-- step the song's genre through Song.GENRES (d = 1 / -1), or set it by name
function S.setGenre(d, name)
  local G = Song.GENRES
  local k = 1
  for i, g in ipairs(G) do if g == (A.song.genre or "") then k = i end end
  if name then for i, g in ipairs(G) do if g == name then k = i end end else k = (k - 1 + d) % #G + 1 end
  A.edit()
  A.song.genre = G[k]
  A.say("Genre: " .. (G[k] ~= "" and G[k] or "none") .. "  (shown next to the song in the FILE list once it is saved)")
end

-- pick the genre from a list (tap A on GENRE, or click the GENRE button)
function S.genreMenu()
  local items = {}
  for _, g in ipairs(Song.GENRES) do
    items[#items + 1] = { label = g ~= "" and g or "(none)", fn = function() S.setGenre(0, g) end }
  end
  A.openMenu("GENRE OF THIS SONG", items)
end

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
  if b == "a" and S.col == 2 and not A.aUsed and SETTINGS[S.sel].cycle then S.genreMenu(); return end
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
      elseif it.cycle then it.cycle(d == "right" and 1 or -1)
      else
        local sgn = d == "right" and 1 or -1
        it.set(it.get() + sgn * (A.held.a and it.big or it.step))
        if A.held.a then A.aUsed = true end
      end
    end
  end
end

local function openPattern(ord, ch)
  A.ordIdx = ord
  A.patIdx = A.song.order[ord]
  A.row = 0
  if ch then A.ch, A.col = ch, 1 end
  A.goScreen("pattern")
end

local function orderMenu()
  S.col = 1
  A.openMenu(string.format("ORDER %02d  -  PATTERN %02d", A.ordIdx - 1, A.song.order[A.ordIdx] - 1), {
    { label = "Edit this pattern", fn = function() openPattern(A.ordIdx) end },
    { label = "Play song from here", fn = function() if A.engine.playing then A.engine:stop() end; A.toggleSong(A.ordIdx) end },
    { label = "Add new empty pattern after", fn = function() S.press("y") end },
    { label = "Clone pattern after", fn = function() S.press("x") end },
    { label = "Move entry up", fn = function() S.press("l2") end },
    { label = "Move entry down", fn = function() S.press("r2") end },
    { label = "Delete entry", fn = function() S.press("b") end },
  })
end

local function changePatNum(d, big)
  local order = A.song.order
  A.edit()
  order[A.ordIdx] = clamp(order[A.ordIdx] + d * (big and 10 or 1), 1, Song.MAX_PAT, 1)
  Song.getPattern(A.song, order[A.ordIdx])
end

local function changeSetting(i, d, big)
  local it = SETTINGS[i]
  if it.toggle then it.toggle() elseif it.cycle then it.cycle(d) else it.set(it.get() + d * (big and it.big or it.step)) end
end

S.mouseHelp = "Mouse: click entry  double-click / block: edit pattern  right-click: order menu  wheel: scroll  knobs: drag (Shift fine)  GENRE: click"

S.help = {
  "Order: D-pad move   hold A+D-pad: pattern number   tap A: edit pattern   Y: new   X: clone   B: delete   L2/R2: move entry",
  "L1/R1: order list / settings   Settings: left/right change (hold A = bigger steps), GENRE: tap A = list   START: play",
}

-- knob ranges and panel labels for SETTINGS 1..6 (7 is the swap switch, 8 the genre)
local RANGE = { { 32, 255 }, { 1, 31 }, { 0, 16 }, { 1, Song.MAX_ROWS }, { 2, 16 }, { 5, 100 } }
local SHORT = { "BPM", "SPEED", "STEP", "LENGTH", "BEAT", "MASTER" }

local grab = nil
local function knobHit(i, x, y, w, h)
  local it = SETTINGS[i]
  local lo, hi = RANGE[i][1], RANGE[i][2]
  A.hit(x, y, w, h, {
    click = function(b, mx, my)
      S.col, S.sel = 2, i
      if b == 1 then grab = { y = my, f = (it.get() - lo) / (hi - lo) } end
    end,
    drag = function(mx, my)
      if not grab then return end
      local f = max(0, min(1, grab.f + (grab.y - my) / (A.shiftDown() and 900 or 200)))
      local v = floor(lo + (hi - lo) * f + 0.5)
      if v ~= it.get() then it.set(v) end
    end,
    up = function() grab = nil end,
    wheel = function(dy) S.col, S.sel = 2, i; changeSetting(i, dy, A.shiftDown()) end,
  })
end

local function drawOrder()
  local lg = love.graphics
  local C = A.COL
  local s, e = A.song, A.engine
  local order = s.order
  local LH = 22
  -- a wide window gives the matrix the extra width (up to 64 pixels a track)
  MW = min(64, floor((320 + A.extraW()) / NUM_CH))
  PW = 240 + NUM_CH * MW
  W.panel(20, 76, PW, A.H - 136, "SEQUENCER  +  PATTERN MATRIX")
  if S.col == 1 then lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.7); lg.rectangle("line", 18.5, 74.5, PW + 3, A.H - 133, 5, 5) end
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.print("POS  PATTERN", 44, 102)
  for c = 1, NUM_CH do
    local t = tostring(c)
    lg.print(t, 236 + (c - 1) * MW + (MW - 4 - A.small:getWidth(t)) / 2, 102)
  end
  W.screenBack(28, 120, PW - 16, A.H - 230)
  W.watermark(300, A.H - 300, 170, 0.06)
  lg.setFont(A.font)
  local nVis = floor((A.H - 250) / LH)
  local first = max(1, min(A.ordIdx - floor(nVis / 2), #order - nVis + 1))
  for i = first, min(#order, first + nVis - 1) do
    local y = 124 + (i - first) * LH
    local playing = e.playing and e.mode == "song" and e.curOrd == i
    local cur = i == A.ordIdx
    if cur then
      lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], S.col == 1 and 0.22 or 0.1); lg.rectangle("fill", 30, y - 2, 196, LH - 2, 3, 3)
      if S.col == 1 then lg.setColor(C.cursor); lg.rectangle("line", 30.5, y - 1.5, 195, LH - 3, 3, 3) end
    elseif playing then
      lg.setColor(C.play); lg.rectangle("fill", 30, y - 2, 196, LH - 2, 3, 3)
    end
    -- position LED: lit while this entry plays
    lg.setColor(playing and { 1, 0.45, 0.15 } or { 0.25, 0.08, 0.04 }); lg.circle("fill", 40, y + 8, 3)
    lg.setColor(cur and C.cursor or (playing and C.cursor or C.text))
    lg.print(string.format("%02d   PAT %02d", i - 1, order[i] - 1), 50, y)
    A.hit(30, y - 2, 196, LH - 2, {
      click = function(b, _, _, double)
        S.col, A.ordIdx = 1, i
        if b == 1 and double then openPattern(i) elseif b == 2 then orderMenu() end
      end,
      wheel = function(dy)
        if A.ctrlDown() then S.col, A.ordIdx = 1, i; changePatNum(dy, A.shiftDown())
        else A.ordIdx = clamp(A.ordIdx - dy, 1, #order, 1) end
      end,
    })
    if cur and S.col == 1 then A.arrows(160, 182, y - 1, changePatNum) end
    local use = trackUse(order[i])
    for c = 1, NUM_CH do
      local x = 236 + (c - 1) * MW
      local n = use[c] or 0
      if n > 0 and not e.mute[c] then
        local a = min(1, 0.35 + n / 32)
        lg.setColor(C.accent[1], C.accent[2], C.accent[3], a * 0.3); lg.rectangle("fill", x - 2, y - 2, MW - 2, LH - 2, 4, 4)
        lg.setColor(C.accent[1], C.accent[2], C.accent[3], a); lg.rectangle("fill", x, y, MW - 6, LH - 6, 3, 3)
        lg.setColor(1, 1, 1, 0.18 * a); lg.rectangle("fill", x + 2, y + 1, MW - 10, 4, 2, 2)
      else
        lg.setColor(n > 0 and C.dim2 or { 0.13, 0.08, 0.05 }); lg.rectangle("fill", x, y, MW - 6, LH - 6, 3, 3)
      end
      A.hit(x, y - 2, MW, LH, {
        click = function(b) S.col, A.ordIdx = 1, i; if b == 1 then openPattern(i, c) elseif b == 2 then orderMenu() end end,
        wheel = function(dy) A.ordIdx = clamp(A.ordIdx - dy, 1, #order, 1) end,
      })
    end
  end
  W.screenFront(28, 120, PW - 16, A.H - 230)
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.print("Each block shows how busy a track is in that pattern.", 36, A.H - 92)
end

local function drawSettings()
  local lg = love.graphics
  local C = A.COL
  W.panel(600, 76, 404, 340, "SONG SETTINGS")
  if S.col == 2 then lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.7); lg.rectangle("line", 598.5, 74.5, 407, 343, 5, 5) end
  local it = SETTINGS[S.sel]
  local val = tostring(it.get())
  local name = it.name:upper():gsub(" %(.*%)", ""):sub(1, 20 - #val - 1)
  local line1 = string.format("BPM %3d  SPEED %2d", A.song.bpm, A.song.speed)
  W.lcd(610, 98, 384, 66, { line1, name .. string.rep(" ", max(1, 20 - #name - #val)) .. val }, 20)
  for i = 1, 6 do
    local col, row = (i - 1) % 3, floor((i - 1) / 3)
    local cx, cy = 667 + col * 135, 204 + row * 96
    local lo, hi = RANGE[i][1], RANGE[i][2]
    local v = SETTINGS[i].get()
    W.knob(cx, cy, 17, (v - lo) / (hi - lo), { label = SHORT[i], value = tostring(v), selected = S.col == 2 and S.sel == i })
    knobHit(i, cx - 40, cy - 30, 80, 86)
  end
  local sw = SETTINGS[7]
  W.ledButton(612, 372, 180, 34, "SWAP A/B + X/Y", A.settings.swap, { selected = S.col == 2 and S.sel == 7 })
  A.hit(612, 372, 180, 34, { click = function(b) S.col, S.sel = 2, 7; if b == 1 then sw.toggle() end end })
  -- genre: click = list, wheel = next / previous
  local g = (A.song.genre or "") ~= "" and A.song.genre:upper() or "---"
  W.ledButton(802, 372, 192, 34, "GENRE " .. g, (A.song.genre or "") ~= "", { selected = S.col == 2 and S.sel == 8 })
  A.hit(802, 372, 192, 34, { click = function() S.col, S.sel = 2, 8; S.genreMenu() end,
    wheel = function(dy) S.col, S.sel = 2, 8; S.setGenre(dy > 0 and 1 or -1) end })
end

local function drawInfo()
  local s = A.song
  local order = s.order
  local secs = A.songSeconds()
  local used, nUsed = {}, 0
  for _, p in ipairs(order) do if not used[p] then used[p] = true; nUsed = nUsed + 1 end end
  local col = W.AMBER
  W.crt(600, 424, 404, 300 + A.extraH(), "SONG INFO", col, function(w, h)
    local lines = {
      "SONG    " .. (s.name or "untitled"):upper():sub(1, 26),
      "AUTHOR  " .. ((s.author or "") ~= "" and s.author:upper():sub(1, 26) or "(UNKNOWN)"),
      "GENRE   " .. ((s.genre or "") ~= "" and s.genre:upper() or "(NOT SET)"),
      "FILE    " .. (A.fileName or "(NOT SAVED YET)"):upper() .. (A.dirty and " *" or ""),
      string.format("ORDER   %d ENTRIES", #order),
      string.format("PATTERNS %d DIFFERENT", nUsed),
      string.format("LENGTH  %d:%02d", floor(secs / 60), floor(secs) % 60),
      string.format("UNDO    %d STEPS", #A.undo),
      "",
      "ONE ROW = SPEED x 2.5 / BPM SEC",
      "SPEED 6 @ 125 BPM = 4 ROWS/BEAT",
    }
    for i, l in ipairs(lines) do W.crtText(l, 14, 10 + (i - 1) * 22, col) end
    local blink = floor(love.timer.getTime() * 2) % 2 == 0
    if blink then W.crtText("_", 14, 10 + #lines * 22, col) end
  end, { curve = 0.04, scan = 0.16, bloom = 0.08 })
end

function S.draw()
  drawOrder()
  -- the settings and info panels sit right of the sequencer, wherever it ends
  local dx = (20 + PW + 20) - 600
  S.panelDX = dx
  A.shift(dx, 0)
  drawSettings()
  drawInfo()
  A.unshift()
end

return S
