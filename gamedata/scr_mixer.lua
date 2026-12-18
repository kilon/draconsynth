-- scr_mixer.lua : Renoise-style mixer: per-track volume, pan, filter, delay send, mute/solo + master delay
local A = require("app")
local Song = require("song")

local M = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp
local NUM_CH = Song.NUM_CH

M.strip, M.param = 1, 1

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

M.help = {
  "L1/R1: choose track (or MASTER)   up/down: choose control   left/right: change (hold A = bigger)   B: reset value",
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

function M.draw()
  local lg = love.graphics
  local C = A.COL
  local e = A.engine
  local sw = 102
  local x0 = 14
  local top = 76
  local h = A.H - 136
  local solo = e:anySolo()
  for s = 1, NUM_CH + 1 do
    local x = x0 + (s - 1) * (sw + 10)
    local master = s > NUM_CH
    local focus = s == M.strip
    A.box(x, top, sw, h, master and "MASTER" or ("TRACK " .. s), focus)
    local ps = master and MASTER_PARAMS or TRACK_PARAMS
    -- fader / meter
    local fx, fy, fw, fh = x + 14, top + 34, 30, 250
    lg.setColor(C.dark); lg.rectangle("fill", fx, fy, fw, fh)
    local vol
    if master then vol = A.settings.master / 100 else vol = A.song.tracks[s].vol / 64 end
    lg.setColor(C.accent2); lg.rectangle("fill", fx, fy + fh * (1 - vol), fw, fh * vol)
    lg.setColor(C.cursor); lg.rectangle("fill", fx - 4, fy + fh * (1 - vol) - 3, fw + 8, 6)
    local lvl
    if master then
      lvl = 0
      for c = 1, NUM_CH do lvl = max(lvl, A.vu[c] or 0) end
    else
      local muted = e.mute[s] or (solo and not e.solo[s])
      lvl = muted and 0 or (A.vu[s] or 0)
    end
    -- dB meter: -48 dB .. 0 dB of the real track peak
    local peak = lvl / 2.2
    lvl = peak > 0 and max(0, min(1, (20 * math.log10(peak) + 48) / 48)) or 0
    local mx = fx + fw + 12
    lg.setColor(C.dark); lg.rectangle("fill", mx, fy, 14, fh)
    lg.setColor(lvl > 0.985 and C.red or C.green); lg.rectangle("fill", mx, fy + fh * (1 - lvl), 14, fh * lvl)
    -- parameter list
    lg.setFont(A.small)
    for i, p in ipairs(ps) do
      local y = fy + fh + 14 + (i - 1) * 34
      local sel = focus and i == min(M.param, #ps)
      if sel then lg.setColor(C.cursor); lg.rectangle("fill", x + 4, y - 3, sw - 8, 32) end
      local v = master and (p.key == "master" and A.settings.master or A.song.master[p.key])
        or (p.toggle and (e[p.key][s] and true or false) or A.song.tracks[s][p.key])
      lg.setColor(sel and C.dark or C.dim)
      lg.print(p.label, x + 10, y)
      local hot = p.toggle and v
      lg.setColor(sel and C.dark or (hot and (p.key == "solo" and C.cursor or C.red) or C.text))
      lg.print(fmt(p, v), x + 10, y + 14)
      if not p.toggle and not sel then
        local frac = (v - p.lo) / (p.hi - p.lo)
        lg.setColor(C.dim2); lg.rectangle("fill", x + 54, y + 18, sw - 64, 6)
        lg.setColor(C.accent); lg.rectangle("fill", x + 54, y + 18, (sw - 64) * frac, 6)
      end
    end
  end
end

return M
