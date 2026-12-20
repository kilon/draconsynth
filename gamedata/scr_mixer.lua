-- scr_mixer.lua : Renoise-style mixer: per-track volume, pan, filter, delay send, mute/solo + master delay
local A = require("app")
local Song = require("song")
local W = require("widgets")

local M = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp
local NUM_CH = Song.NUM_CH

M.strip, M.param = 1, 1
M.off = 0           -- tracks scrolled off to the left; the MASTER strip always stays on screen
local VIS = 8        -- track strips on screen: 8 on the Brick, more in a wide window (all 16 once they fit)
local BIG_PITCH = 101  -- strip width + gap in the Brick layout
local function big() return A.bigUI and M.drawBig ~= nil end
local function updateVis()
  if big() then VIS = max(1, min(NUM_CH, floor((A.W - 4 - BIG_PITCH) / BIG_PITCH)))
  else VIS = math.max(8, math.min(NUM_CH, math.floor((A.W - 14 - 112) / 112))) end
  M.off = max(0, min(NUM_CH - VIS, M.off))
  return VIS
end
M.visibleStrips = updateVis

-- keep the selected track's strip on screen (Brick layout: whole pages of strips)
local function follow()
  updateVis()
  if M.strip <= NUM_CH then
    if big() then M.off = floor((M.strip - 1) / VIS) * VIS
    elseif M.strip <= M.off then M.off = M.strip - 1
    elseif M.strip > M.off + VIS then M.off = M.strip - VIS end
  end
  M.off = max(0, min(NUM_CH - VIS, M.off))
  M.lastStrip = M.strip
end

-- pages: groups of the track strips that fit (MASTER is always on screen)
function M.pages()
  updateVis()
  local list = {}
  local n = math.ceil(NUM_CH / VIS)
  for i = 1, n do
    local a = (i - 1) * VIS + 1
    list[i] = string.format("TRACKS %d-%d", a, min(NUM_CH, a + VIS - 1))
  end
  return list, min(n, floor(M.off / VIS) + 1)
end
function M.setPage(i)
  updateVis()
  M.off = max(0, min(NUM_CH - VIS, (i - 1) * VIS))
  if M.strip <= NUM_CH then M.strip = M.off + 1 end
  M.lastStrip = M.strip
end

-- scroll the strips by d tracks (Brick layout: by pages); the selection moves along if it would leave the screen
function M.scroll(d)
  updateVis()
  if big() then d = d * VIS end
  M.off = max(0, min(NUM_CH - VIS, M.off + d))
  if M.strip <= NUM_CH then
    if M.strip <= M.off then M.strip = M.off + 1 elseif M.strip > M.off + VIS then M.strip = M.off + VIS end
  end
  M.lastStrip = M.strip
end

local TRACK_PARAMS = {
  { key = "vol", label = "VOL", lo = 0, hi = 64, step = 1, big = 8 },
  { key = "pan", label = "PAN", lo = -32, hi = 32, step = 1, big = 8 },
  { key = "cut", label = "CUTOFF", lo = 0, hi = 100, step = 1, big = 10 },
  { key = "res", label = "RESO", lo = 0, hi = 100, step = 2, big = 10 },
  { key = "send", label = "DELAY", lo = 0, hi = 100, step = 2, big = 10 },
  { key = "mute", label = "MUTE", toggle = true },
  { key = "solo", label = "SOLO", toggle = true },
}
local MASTER_PARAMS = {
  { key = "delay", label = "TIME", lo = 1, hi = 48, step = 1, big = 3, unit = "t" },
  { key = "fb", label = "FEEDBK", lo = 0, hi = 95, step = 1, big = 10, unit = "%" },
  { key = "wet", label = "LEVEL", lo = 0, hi = 100, step = 2, big = 10, unit = "%" },
  { key = "master", label = "MASTER", lo = 5, hi = 100, step = 5, big = 20 },
  { key = "mono", label = "MONO", toggle = true },   -- output in mono (both sides get L+R): a device setting
}

-- MONO on the master strip: the whole mix in both channels (headphones with one dead side); saved in settings.txt
function M.setMono(on)
  A.settings.mono = on and true or false
  A.saveSettings()
  A.say(on and "Output: MONO (left + right in both channels)" or "Output: STEREO")
end

local function params() return M.strip <= NUM_CH and TRACK_PARAMS or MASTER_PARAMS end

local function getVal(p)
  if M.strip > NUM_CH then
    if p.key == "master" then return A.settings.master end
    if p.key == "mono" then return A.settings.mono and true or false end
    return A.song.master[p.key]
  end
  if p.toggle then return A.engine[p.key][M.strip] and true or false end
  return A.song.tracks[M.strip][p.key]
end

local function change(d)
  local ps = params()
  local p = ps[min(M.param, #ps)]
  local sgn = d == "right" and 1 or -1
  if p.toggle then
    if M.strip > NUM_CH then M.setMono(not A.settings.mono) return end
    A.engine[p.key][M.strip] = not A.engine[p.key][M.strip]
    return
  end
  local v = getVal(p) + sgn * (A.held.a and p.big or p.step)
  v = clamp(v, p.lo, p.hi, v)
  if M.strip > NUM_CH then
    if p.key == "master" then
      A.settings.master = v; A.engine.master = v / 100; A.saveSettings()
    else
      A.edit(); A.song.master[p.key] = v
    end
  else
    A.edit(); A.song.tracks[M.strip][p.key] = v
  end
end

-- set parameter p of strip s to v (used by the mouse)
local function setValue(s, p, v)
  if p.toggle then if s > NUM_CH then M.setMono(v) else A.engine[p.key][s] = v end; return end
  v = clamp(floor(v + 0.5), p.lo, p.hi, p.lo)
  if s > NUM_CH then
    if p.key == "master" then A.settings.master = v; A.engine.master = v / 100; A.saveSettings()
    else A.edit(); A.song.master[p.key] = v end
  else
    A.edit(); A.song.tracks[s][p.key] = v
  end
end

local function select(s, i) M.strip = s; if i then M.param = i end end

function M.press(b)
  if b == "l1" then M.strip = (M.strip - 2) % (NUM_CH + 1) + 1; follow()
  elseif b == "r1" then M.strip = M.strip % (NUM_CH + 1) + 1; follow()
  elseif (b == "l2" or b == "r2") then M.scroll(b == "l2" and -1 or 1)
  elseif b == "y" then
    -- tap Y = menu (main.lua); X + Y = solo
    if A.held.x then
      A.yUsed = true
      if M.strip <= NUM_CH then A.engine.solo[M.strip] = not A.engine.solo[M.strip] end
    end
  elseif b == "x" then
    if M.strip <= NUM_CH then A.engine.mute[M.strip] = not A.engine.mute[M.strip] end
  elseif b == "start" then A.toggleSong()
  elseif b == "a" then A.aUsed = false
  elseif b == "b" then M.bCombo = A.held.a and true or false
  end
  if b == "b" and A.held.a then A.aUsed = true; M.resetSel() end
end

-- the selected value back to its default (A+B, right-click)
function M.resetSel()
    local p = params()[min(M.param, #params())]
    if p.toggle then
      if M.strip > NUM_CH then M.setMono(false) else A.engine[p.key][M.strip] = false end
    elseif M.strip <= NUM_CH then
      A.edit(); A.song.tracks[M.strip][p.key] = Song.newTrack()[p.key]
    elseif p.key ~= "master" then
      A.edit(); A.song.master[p.key] = Song.newMaster()[p.key]
    end
end

-- left/right choose a control, up/down change it (no edit mode); A toggles switches; B = back
M.editing = false
function M.release(b)
  if b == "a" and not A.aUsed then
    local p = params()[min(M.param, #params())]
    if p.toggle then change("right") end      -- switches toggle; values change with up/down
  elseif b == "b" and not A.held.a and not M.bCombo then
    if M.editing then M.editing = false; A.say("Edit mode off") else A.goScreen("pattern") end
  end
end

function M.dir(d)
  local n = #params()
  -- left/right: previous / next control; up/down: change its value (hold A = bigger steps)
  if d == "left" then M.param = (min(M.param, n) - 2) % n + 1
  elseif d == "right" then M.param = min(M.param, n) % n + 1
  else change(d == "up" and "right" or "left"); if A.held.a then A.aUsed = true end end
end

M.mouseHelp = "Mouse: drag knobs and faders   wheel: change   track bar below: click a track, wheel or < > scrolls   right/double-click: reset"

M.help = {
  "L1/R1: choose track 1-16 or MASTER (the strips scroll along)   L2/R2: scroll the strips   left/right: control   up/down: change it (hold A: bigger)   A: switch   A+B: reset   B: back",
  "X: mute track   X+Y: solo   Y: menu   START: play song   MASTER: last control = STEREO / MONO output (A)   Zxx sweeps the track filter",
}

local function fmt(p, v)
  if p.toggle then return v and "ON" or "off" end
  if p.key == "pan" then
    if v == 0 then return "C" end
    return (v < 0 and "L" or "R") .. math.abs(v)
  end
  if p.key == "cut" and v >= 100 then return "open" end
  return tostring(v) .. (p.unit or "")
end

local SHORT = { pan = "PAN", cut = "CUTOFF", res = "RESO", send = "DELAY", delay = "TIME", fb = "FEEDBK", wet = "LEVEL" }

local function valueOf(s, p)
  if s > NUM_CH then
    if p.key == "mono" then return A.settings.mono and true or false end
    return p.key == "master" and A.settings.master or A.song.master[p.key]
  end
  if p.toggle then return A.engine[p.key][s] and true or false end
  return A.song.tracks[s][p.key]
end

-- knob / fader mouse region: drag (knob: up/down, fader: position), wheel, right/double-click resets
local grab = nil
local function controlHit(s, i, p, x, y, w, h, faderTop, faderH, faderHi)
  A.hit(x, y, w, h, {
    click = function(b, mx, my, double)
      select(s, i)
      if b == 2 or (b == 1 and double and not faderTop) then M.resetSel(); grab = nil; return end
      if b ~= 1 then return end
      grab = { y = my, f = (valueOf(s, p) - p.lo) / (p.hi - p.lo) }
      if faderTop then setValue(s, p, (faderHi or p.hi) * (1 - (my - faderTop) / faderH)) end
    end,
    drag = function(mx, my)
      if not grab then return end
      if faderTop then setValue(s, p, (faderHi or p.hi) * (1 - (my - faderTop) / faderH))
      else
        local f = max(0, min(1, grab.f + (grab.y - my) / (A.shiftDown() and 600 or 150)))
        setValue(s, p, p.lo + (p.hi - p.lo) * f)
      end
    end,
    up = function() grab = nil end,
    wheel = function(dy)
      select(s, i)
      setValue(s, p, valueOf(s, p) + dy * (A.shiftDown() and p.big or p.step))
    end,
  })
end

local KNOB_POS = { { 27, 132 }, { 75, 132 }, { 27, 214 }, { 75, 214 } }

function M.draw()
  local lg = love.graphics
  local C = A.COL
  local e = A.engine
  local sw = 102
  local x0 = 14
  local solo = e:anySolo()
  updateVis()
  if M.strip ~= M.lastStrip then follow() end
  local off = M.off
  local PH = A.H - 162                 -- strip height; the track bar sits below
  local bot = 76 + PH
  for slot = 1, VIS + 1 do
    local s = slot > VIS and NUM_CH + 1 or off + slot
    local x = x0 + (slot - 1) * (sw + 10)
    local master = s > NUM_CH
    local focus = s == M.strip
    W.panel(x, 76, sw, PH, master and "MASTER" or M.stripTitle(s, sw))
    if focus then
      lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.7); lg.rectangle("line", x - 1.5, 74.5, sw + 3, PH + 3, 5, 5)
    end
    A.hit(x, 76, sw, PH, { click = function() select(s) end, wheel = function(dy)
      if A.shiftDown() then M.scroll(dy > 0 and -1 or 1) end end })
    local ps = master and MASTER_PARAMS or TRACK_PARAMS
    local selIdx = focus and min(M.param, #ps) or nil

    -- knobs: track pan / cutoff / reso / delay send, master delay time / feedback / level
    local knobs = master and { 1, 2, 3 } or { 2, 3, 4, 5 }
    for k, i in ipairs(knobs) do
      local p = ps[i]
      local v = valueOf(s, p)
      local kx, ky = x + KNOB_POS[k][1], KNOB_POS[k][2]
      W.knob(kx, ky, 13, (v - p.lo) / (p.hi - p.lo), {
        label = SHORT[p.key], value = fmt(p, v), selected = selIdx == i, bipolar = p.key == "pan",
      })
      controlHit(s, i, p, kx - 24, ky - 24, 48, 80)
    end
    if master then
      -- MONO / STEREO output switch (in the free fourth knob place)
      local bx, by = x + 54, 196
      W.ledButton(bx, by, 44, 36, A.settings.mono and "MONO" or "STEREO", A.settings.mono, { selected = selIdx == 5 })
      A.hit(bx, by, 44, 36, { click = function(b)
        select(s, 5)
        if b == 1 then M.setMono(not A.settings.mono) elseif b == 2 then M.setMono(false) end
      end })
    end

    -- fader and LED meter
    local vi = master and 4 or 1
    local vp = ps[vi]
    local vol = valueOf(s, vp)
    local fy, fh = 318, bot - 120 - 318
    local hi = master and 100 or vp.hi
    W.fader(x + 34, fy, fh, vol / hi, { label = master and "MASTER" or "VOL", value = fmt(vp, vol), selected = selIdx == vi })
    controlHit(s, vi, vp, x + 4, fy - 12, 58, fh + 24, fy, fh, hi)
    local lvl
    if master then
      lvl = 0
      for c = 1, NUM_CH do lvl = max(lvl, A.vu[c] or 0) end
    else
      local muted = e.mute[s] or (solo and not e.solo[s])
      lvl = muted and 0 or (A.vu[s] or 0)
    end
    local peak = lvl / 2.2
    local db = peak > 0 and 20 * math.log10(peak) or -99
    W.ledMeter(x + 70, fy, 12, fh, max(0, min(1, (db + 48) / 48)), 24)

    -- mute / solo
    if not master then
      for k, key in ipairs({ "mute", "solo" }) do
        local i = k == 1 and 6 or 7
        local on = e[key][s] and true or false
        local bx = x + (k == 1 and 6 or 52)
        W.ledButton(bx, bot - 80, 44, 36, key == "mute" and "MUTE" or "SOLO", on, { selected = selIdx == i })
        A.hit(bx, bot - 80, 44, 36, { click = function(b)
          select(s, i)
          if b == 1 then e[key][s] = not e[key][s] elseif b == 2 then e[key][s] = false end
        end })
      end
    else
      -- scroll buttons (L2/R2 on the Brick); not needed once all 16 fit
      if VIS < NUM_CH then
        for k = -1, 1, 2 do
          local bx = x + (k < 0 and 6 or 52)
          W.stepButton(bx, bot - 80, 44, 36, k, (k < 0 and off == 0) or (k > 0 and off >= NUM_CH - VIS))
          A.hit(bx, bot - 80, 44, 36, { click = function(b) if b == 1 then M.scroll(k) end end,
            repeatFn = function() M.scroll(k) end })
        end
      end
    end
    -- peak readout
    W.lcdStrip(x + 6, bot - 32, sw - 12, 30, db > -48 and string.format("%3ddB", floor(db + 0.5)) or " -inf", db <= -48)
  end

  -- track bar: all 16 tracks and MASTER; the ones on screen are lit; click jumps, wheel / < > scroll
  local y = bot + 6
  local n = NUM_CH + 1
  local cw = floor((A.W - 28 - 60) / n)
  local bx0 = 14 + 30
  W.stepButton(14, y, 26, 20, -1, off == 0)
  A.hit(14, y, 26, 20, { click = function(b) if b == 1 then M.scroll(-1) end end, repeatFn = function() M.scroll(-1) end })
  for k = 1, n do
    local x = bx0 + (k - 1) * cw
    local master = k > NUM_CH
    local inView = master or (k > off and k <= off + VIS)
    local muted = not master and e.mute[k]
    lg.setColor(0, 0, 0, 0.55); lg.rectangle("fill", x, y, cw - 4, 20, 3, 3)
    if inView then lg.setColor(0.22, 0.07, 0.20); lg.rectangle("fill", x, y, cw - 4, 20, 3, 3) end
    lg.setColor(A.COL.line[1], A.COL.line[2], A.COL.line[3], inView and 0.9 or 0.4); lg.rectangle("line", x + 0.5, y + 0.5, cw - 5, 19, 3, 3)
    local lvl = master and 0 or min(1, A.vu[k] or 0)
    if lvl > 0.01 and not muted then
      lg.setColor(1, 0.5, 0.12, 0.25 + 0.5 * lvl); lg.rectangle("fill", x + 2, y + 16, (cw - 8) * lvl, 2)
    end
    local label = master and "M" or tostring(k)
    lg.setFont(A.small)
    lg.setColor(k == M.strip and C.cursor or (muted and C.red or (inView and C.text or C.dim2)))
    lg.print(label, x + (cw - 4) / 2 - A.small:getWidth(label) / 2, y + 3)
    if k == M.strip then lg.rectangle("line", x + 0.5, y + 0.5, cw - 5, 19, 3, 3) end
    A.hit(x, y, cw - 4, 20, {
      click = function(b) if b == 1 then M.strip = k; follow() elseif b == 2 and not master then e.mute[k] = not e.mute[k] end end,
      wheel = function(dy) M.scroll(dy > 0 and -1 or 1) end,
    })
  end
  lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.8)
  lg.rectangle("line", bx0 + off * cw - 2.5, y - 2.5, VIS * cw + 1, 25, 4, 4)
  local xr = bx0 + n * cw
  W.stepButton(xr, y, 26, 20, 1, off >= NUM_CH - VIS)
  A.hit(xr, y, 26, 20, { click = function(b) if b == 1 then M.scroll(1) end end, repeatFn = function() M.scroll(1) end })
end

-- the Brick layout: 4 track strips (pages: PAGE drop-down, SELECT + left/right, L2/R2) and MASTER
-- a strip's title that fits its panel whole (W.panel would cut "TRACK 10" to "TRACK 1")
function M.stripTitle(s, sw)
  for _, t in ipairs({ "TRACK " .. s, "TRK " .. s, tostring(s) }) do
    if A.font:getWidth(t) <= sw - 28 then return t end
  end
  return tostring(s)
end
local BIG_KNOBS = { { 24, 50 }, { 70, 50 }, { 24, 124 }, { 70, 124 } }
function M.drawBig()
  local lg = love.graphics
  local C = A.COL
  local e = A.engine
  local sw = BIG_PITCH - 7
  local solo = e:anySolo()
  updateVis()
  if M.strip ~= M.lastStrip then follow() end
  local off = M.off
  local top, ph = 2, A.H - 4
  local bot = top + ph
  for slot = 1, VIS + 1 do
    local s = slot > VIS and NUM_CH + 1 or off + slot
    local x = 4 + (slot - 1) * BIG_PITCH
    local master = s > NUM_CH
    local focus = s == M.strip
    W.panel(x, top, sw, ph, master and "MASTER" or M.stripTitle(s, sw))
    if focus then
      lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.8); lg.rectangle("line", x - 1.5, top - 1.5, sw + 3, ph + 3, 5, 5)
    end
    A.hit(x, top, sw, ph, { click = function() select(s) end, wheel = function(dy)
      if A.shiftDown() then M.scroll(dy > 0 and -1 or 1) end end })
    local ps = master and MASTER_PARAMS or TRACK_PARAMS
    local selIdx = focus and min(M.param, #ps) or nil
    local knobs = master and { 1, 2, 3 } or { 2, 3, 4, 5 }
    for k, i in ipairs(knobs) do
      local p = ps[i]
      local v = valueOf(s, p)
      local kx, ky = x + BIG_KNOBS[k][1], top + BIG_KNOBS[k][2]
      W.knob(kx, ky, 10, (v - p.lo) / (p.hi - p.lo), {
        label = SHORT[p.key], value = fmt(p, v), selected = selIdx == i, bipolar = p.key == "pan",
      })
      controlHit(s, i, p, kx - 23, ky - 22, 46, 72)
    end
    -- fader and LED meter
    local vi = master and 4 or 1
    local vp = ps[vi]
    local vol = valueOf(s, vp)
    local fy = top + 204
    local fh = max(20, bot - 56 - fy)
    local hi = master and 100 or vp.hi
    W.fader(x + 34, fy, fh, vol / hi, { label = master and "MASTER" or "VOL", value = fmt(vp, vol), selected = selIdx == vi })
    controlHit(s, vi, vp, x + 4, fy - 12, 58, fh + 24, fy, fh, hi)
    local lvl
    if master then
      lvl = 0
      for c = 1, NUM_CH do lvl = max(lvl, A.vu[c] or 0) end
    else
      local muted = e.mute[s] or (solo and not e.solo[s])
      lvl = muted and 0 or (A.vu[s] or 0)
    end
    local peak = lvl / 2.2
    local db = peak > 0 and 20 * math.log10(peak) or -99
    W.ledMeter(x + 68, fy, 10, fh, max(0, min(1, (db + 48) / 48)), 16)
    if not master then
      for k, key in ipairs({ "mute", "solo" }) do
        local i = k == 1 and 6 or 7
        local on = e[key][s] and true or false
        local bx = x + (k == 1 and 5 or 49)
        W.ledButton(bx, bot - 32, 40, 24, key == "mute" and "M" or "S", on, { selected = selIdx == i })
        A.hit(bx, bot - 32, 40, 24, { click = function(b)
          select(s, i)
          if b == 1 then e[key][s] = not e[key][s] elseif b == 2 then e[key][s] = false end
        end })
      end
    else
      -- MONO / STEREO output switch
      W.ledButton(x + 5, bot - 32, sw - 10, 24, A.settings.mono and "MONO" or "STEREO", A.settings.mono,
        { selected = selIdx == 5 })
      A.hit(x + 5, bot - 32, sw - 10, 24, { click = function(b)
        select(s, 5)
        if b == 1 then M.setMono(not A.settings.mono) elseif b == 2 then M.setMono(false) end
      end })
    end
  end
end

-- MENU / tap Y
function M.openMenu()
  local s = M.strip
  local items = {
    { label = (A.engine.playing and "Stop" or "Play song"), fn = function() A.toggleSong() end },
    { label = "Play / stop the pattern (loop)", fn = function() A.togglePattern() end },
  }
  if s > NUM_CH then
    items[#items + 1] = { label = A.settings.mono and "Output: back to STEREO" or "Output: MONO (left + right in both channels)",
      fn = function() M.setMono(not A.settings.mono) end }
  end
  if s <= NUM_CH then
    items[#items + 1] = { label = (A.engine.mute[s] and "Unmute" or "Mute") .. " track " .. s, fn = function() A.engine.mute[s] = not A.engine.mute[s] end }
    items[#items + 1] = { label = (A.engine.solo[s] and "Unsolo" or "Solo") .. " track " .. s, fn = function() A.engine.solo[s] = not A.engine.solo[s] end }
  end
  items[#items + 1] = { label = "Reset the selected control", fn = M.resetSel }
  A.openMenu(s <= NUM_CH and ("MIXER  -  TRACK " .. s) or "MIXER  -  MASTER", items)
end

return M
