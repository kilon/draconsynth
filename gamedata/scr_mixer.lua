-- scr_mixer.lua : Renoise-style mixer: per-track volume, pan, filter, delay send, mute/solo + master delay
local A = require("app")
local Song = require("song")
local W = require("widgets")

local M = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp
local NUM_CH = Song.NUM_CH

M.strip, M.param = 1, 1
M.bank = 0          -- 0: tracks 1-8 on screen, 1: tracks 9-16 (the strip under the cursor decides)
local VIS = 8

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
}

local function params() return M.strip <= NUM_CH and TRACK_PARAMS or MASTER_PARAMS end

local function getVal(p)
  if M.strip > NUM_CH then
    if p.key == "master" then return A.settings.master end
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
  if p.toggle then A.engine[p.key][s] = v; return end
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
  if b == "l1" then M.strip = (M.strip - 2) % (NUM_CH + 1) + 1
  elseif b == "r1" then M.strip = M.strip % (NUM_CH + 1) + 1
  elseif b == "y" then
    if A.held.x then
      if M.strip <= NUM_CH then A.engine.solo[M.strip] = not A.engine.solo[M.strip] end
    else A.togglePattern() end
  elseif b == "x" then
    if M.strip <= NUM_CH then A.engine.mute[M.strip] = not A.engine.mute[M.strip] end
  elseif b == "start" then A.toggleSong()
  elseif b == "a" then A.aUsed = false
  elseif b == "b" then
    -- reset the selected value
    local p = params()[min(M.param, #params())]
    if p.toggle then A.engine[p.key][M.strip] = false
    elseif M.strip <= NUM_CH then
      A.edit(); A.song.tracks[M.strip][p.key] = Song.newTrack()[p.key]
    elseif p.key ~= "master" then
      A.edit(); A.song.master[p.key] = Song.newMaster()[p.key]
    end
  end
end

function M.release() end

function M.dir(d)
  local n = #params()
  if d == "up" then M.param = (min(M.param, n) - 2) % n + 1
  elseif d == "down" then M.param = min(M.param, n) % n + 1
  else change(d); if A.held.a then A.aUsed = true end end
end

M.mouseHelp = "Mouse: drag knobs up/down (Shift: fine) and faders   wheel: change   click MUTE/SOLO   right/double-click: reset value"

M.help = {
  "L1/R1: choose track 1-16 (or MASTER; the bank of 8 follows)   up/down: control   left/right: change (hold A = bigger)   B: reset",
  "X: mute track   X+Y: solo   Y: play pattern   START: play song   Effect Zxx in a pattern sweeps the track filter",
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
  if s > NUM_CH then return p.key == "master" and A.settings.master or A.song.master[p.key] end
  if p.toggle then return A.engine[p.key][s] and true or false end
  return A.song.tracks[s][p.key]
end

-- knob / fader mouse region: drag (knob: up/down, fader: position), wheel, right/double-click resets
local grab = nil
local function controlHit(s, i, p, x, y, w, h, faderTop, faderH, faderHi)
  A.hit(x, y, w, h, {
    click = function(b, mx, my, double)
      select(s, i)
      if b == 2 or (b == 1 and double and not faderTop) then M.press("b"); grab = nil; return end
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
  if M.strip <= NUM_CH then M.bank = floor((M.strip - 1) / VIS) end
  for slot = 1, VIS + 1 do
    local s = slot > VIS and NUM_CH + 1 or M.bank * VIS + slot
    local x = x0 + (slot - 1) * (sw + 10)
    local master = s > NUM_CH
    local focus = s == M.strip
    W.panel(x, 76, sw, A.H - 136, master and "MASTER" or ("TRACK " .. s))
    if focus then
      lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.7); lg.rectangle("line", x - 1.5, 74.5, sw + 3, A.H - 133, 5, 5)
    end
    A.hit(x, 76, sw, A.H - 136, { click = function() select(s) end })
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
      lg.setFont(A.small); lg.setColor(C.dim)
      lg.print("PING", x + 62, 206); lg.print("PONG", x + 62, 220)
    end

    -- fader and LED meter
    local vi = master and 4 or 1
    local vp = ps[vi]
    local vol = valueOf(s, vp)
    local fy, fh = 318, 270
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
        W.ledButton(bx, 628, 44, 36, key == "mute" and "MUTE" or "SOLO", on, { selected = selIdx == i })
        A.hit(bx, 628, 44, 36, { click = function(b)
          select(s, i)
          if b == 1 then e[key][s] = not e[key][s] elseif b == 2 then e[key][s] = false end
        end })
      end
    else
      -- track bank buttons (the Brick changes banks with L1/R1)
      for k = 0, 1 do
        local bx = x + 6 + k * 46
        W.ledButton(bx, 628, 44, 36, k == 0 and "1-8" or "9-16", M.bank == k, {})
        A.hit(bx, 628, 44, 36, { click = function(b)
          if b ~= 1 then return end
          M.bank = k
          if M.strip <= NUM_CH then M.strip = k * VIS + 1 + (M.strip - 1) % VIS end
        end })
      end
    end
    -- peak readout
    W.lcdStrip(x + 6, 676, sw - 12, 30, db > -48 and string.format("%3ddB", floor(db + 0.5)) or " -inf", db <= -48)
  end
end

return M
