-- engine.lua : Dragon Synth audio engine
-- synth + sample + multi-sample voices, ST3/Renoise style sequencer,
-- per-track mixer (volume, pan, resonant low-pass filter, delay send), master ping-pong delay.
-- Pure Lua. The host can provide:
--   engine.loadSample(fileName)        -> { data = array(1..len+1), len = n, rate = hz }
--   engine.loadMulti(fileName, preset) -> { regions = { {lo,hi,lovel,hivel,root,tune,gain,pan,loop,ls,le,smp}, ... } }

local Song = require("song")

local Engine = {}
Engine.__index = Engine

local floor, min, max, sin, cos, ceil = math.floor, math.min, math.max, math.sin, math.cos, math.ceil
local random = math.random
local TWO_PI = math.pi * 2
local BASE_FREQ = 261.6255653 -- C-4 (note 48)
local NUM_CH = Song.NUM_CH
local OFF = Song.NOTE_OFF
local EMPTY = {}
local PREVIEW = NUM_CH + 1

local function newVoice()
  return {
    active = false, ins = nil, insIdx = 0, lastIns = 1,
    note = 48, pitch = 48, target = 48, arpOff = 0, vibOff = 0, vibPos = 0,
    phase = 0, pos = 1, smp = nil, noise = 0,
    root = 48, tune = 0, rgain = 1, loopOn = false, ls = 1, le = 1,
    vol = 64, env = 0, stage = 0, relStep = 0, sweepT = 0,
    pan = 0.5, fx = nil, fxp = 0, mem = {}, level = 0, pending = nil,
  }
end

function Engine.new(song, rate)
  local self = setmetatable({}, Engine)
  self.rate = rate or 22050
  self.voices = {}
  for i = 1, PREVIEW do self.voices[i] = newVoice() end
  self.mute, self.solo = {}, {}
  self.sampleCache, self.multiCache = {}, {}
  self.loadSample, self.loadMulti = nil, nil
  self.master = 0.45
  self.playing = false
  self.song = song
  self.bpm, self.speed = song.bpm, song.speed
  self.tickLen = self.rate * 2.5 / self.bpm
  self.tcut = {}
  -- track buffers and filter state
  self.CL, self.CR, self.used = {}, {}, {}
  self.flt = {}
  for c = 1, NUM_CH do
    self.CL[c], self.CR[c] = {}, {}
    self.flt[c] = { lx1 = 0, lx2 = 0, ly1 = 0, ly2 = 0, rx1 = 0, rx2 = 0, ry1 = 0, ry2 = 0, key = nil }
  end
  self.SL, self.SR = {}, {}
  self.dlen = floor(self.rate * 3)
  self.DL, self.DR = {}, {}
  for i = 0, self.dlen - 1 do self.DL[i] = 0; self.DR[i] = 0 end
  self.dw = 0
  return self
end

function Engine:setSong(song)
  self:stop(true)
  self.song = song
  self.sampleCache, self.multiCache = {}, {}
  self.tcut = {}
end

function Engine:getSample(name)
  if not name then return nil end
  local c = self.sampleCache[name]
  if c == nil then
    c = (self.loadSample and self.loadSample(name)) or false
    self.sampleCache[name] = c
  end
  return c or nil
end

function Engine:getMulti(name, preset)
  if not name then return nil end
  local key = name .. "#" .. tostring(preset or 1)
  local c = self.multiCache[key]
  if c == nil then
    c = (self.loadMulti and self.loadMulti(name, preset or 1)) or false
    self.multiCache[key] = c
  end
  return c or nil
end

function Engine:stop(hard)
  self.playing = false
  for c = 1, NUM_CH do
    local v = self.voices[c]
    if v.active then
      if hard then v.active = false; v.stage = 0
      else v.stage = 4; v.relStep = v.env / max(1, 0.015 * self.rate) end
    end
    v.fx = nil; v.arpOff = 0; v.vibOff = 0; v.pending = nil
  end
  self.tcut = {}
end

function Engine:play(mode, ord, pat, row)
  local s = self.song
  self:stop(true)
  self.mode = mode
  self.ord = ord or 1
  if mode == "song" then
    if self.ord > #s.order then self.ord = 1 end
    self.pat = s.order[self.ord]
  else
    self.pat = pat or 1
  end
  self.row = row or 0
  if self.row >= Song.getPattern(s, self.pat).rows then self.row = 0 end
  self.tick = 0
  self.bpm, self.speed = s.bpm, s.speed
  self.tickLen = self.rate * 2.5 / self.bpm
  self.tickLeft = 0
  self.breakRow, self.jumpOrd = nil, nil
  self.looped = false
  self.curRow, self.curPat, self.curOrd = self.row, self.pat, self.ord
  for c = 1, NUM_CH do
    local v = self.voices[c]
    v.mem = {}; v.fx = nil; v.lastIns = 1; v.pending = nil
  end
  self.playing = true
end

------------------------------------------------------------------ voices

local function pickRegion(regions, key, vel)
  local any
  for i = 1, #regions do
    local r = regions[i]
    if key >= r.lo and key <= r.hi then
      if vel >= r.lovel and vel <= r.hivel then return r end
      any = any or r
    end
  end
  if any then return any end
  local best, bd = nil, 1e9
  for i = 1, #regions do
    local r = regions[i]
    local d = math.abs(r.root + 12 - key)
    if d < bd then best, bd = r, d end
  end
  return best
end
Engine.pickRegion = pickRegion

function Engine:trigger(v, insIdx, note, vol)
  local ins = self.song.instruments[insIdx]
  if not ins then return end
  v.ins, v.insIdx = ins, insIdx
  v.note, v.pitch, v.target = note, note, note
  v.phase, v.pos = 0, 1
  v.vol = vol or ins.vol
  v.pan = (ins.pan + 32) / 64
  v.sweepT, v.vibPos, v.arpOff, v.vibOff = 0, 0, 0, 0
  v.noise = random() * 2 - 1
  v.smp, v.root, v.tune, v.rgain, v.loopOn = nil, 48, 0, 1, false
  if ins.wave == "sample" then
    local smp = self:getSample(ins.sample)
    if not smp then v.active = false; return end
    v.smp, v.root, v.loopOn, v.ls, v.le = smp, ins.root or 48, ins.loop, 1, smp.len
  elseif ins.wave == "multi" then
    local m = self:getMulti(ins.multi, ins.preset)
    if not m or #m.regions == 0 then v.active = false; return end
    local vel = vol and min(127, floor(vol * 127 / 64 + 0.5)) or 100
    local r = pickRegion(m.regions, note + 12, vel)
    if not r then v.active = false; return end
    v.smp, v.root, v.tune, v.rgain = r.smp, r.root, r.tune, r.gain
    v.loopOn = r.loop or ins.loop
    v.ls, v.le = r.ls or 1, r.le or r.smp.len
    if v.le <= v.ls then v.loopOn = false end
    v.pan = min(1, max(0, v.pan + r.pan))
  end
  if ins.a <= 0 then v.env, v.stage = 1, 2 else v.env, v.stage = 0, 1 end
  v.active = true
end

function Engine:release(v, ms)
  if not v.active then return end
  local r = ms or (v.ins and v.ins.r) or 50
  v.stage = 4
  v.relStep = v.env / max(1, r * self.rate / 1000)
end

function Engine:previewOn(insIdx, note, vol)
  self:trigger(self.voices[PREVIEW], insIdx, note, vol)
end

function Engine:previewOff()
  self:release(self.voices[PREVIEW])
end

------------------------------------------------------------------ sequencer

local function bcd(p) return floor(p / 16) * 10 + p % 16 end
local MEMFX = { D = true, E = true, F = true, G = true, H = true, J = true, R = true }

function Engine:rowStart(c, cell)
  local v = self.voices[c]
  local fx, p = cell.fx, cell.fxp or 0
  if fx and MEMFX[fx] then
    if p == 0 then p = v.mem[fx] or 0 else v.mem[fx] = p end
  end
  v.fx, v.fxp = fx, p
  v.arpOff, v.vibOff = 0, 0
  v.pending = nil

  if fx == "A" and p > 0 then self.speed = p
  elseif fx == "T" and p >= 32 then self.bpm = p
  elseif fx == "C" then self.breakRow = bcd(p)
  elseif fx == "B" then self.jumpOrd = bcd(p) + 1
  elseif fx == "Z" then self.tcut[c] = p / 255 * 100
  end

  if cell.ins then v.lastIns = cell.ins end
  local note = cell.note
  if note == OFF then
    self:release(v)
  elseif note then
    if fx == "Q" and p > 0 then
      v.pending = { note = note, ins = v.lastIns, vol = cell.vol, tick = p }
    elseif fx == "G" and v.active then
      v.target = note
    else
      self:trigger(v, v.lastIns, note, cell.vol)
      if fx == "S" and v.smp then v.pos = 1 + floor(p / 256 * v.smp.len) end
    end
  elseif cell.ins then
    local ins = self.song.instruments[cell.ins]
    if ins then v.vol = ins.vol end
  end
  if cell.vol and not v.pending then v.vol = cell.vol end
  if fx == "X" then v.pan = p / 255 end
end

local RETRIG = { [1] = -1, [2] = -2, [3] = -4, [4] = -8, [5] = -16, [9] = 1, [10] = 2, [11] = 4, [12] = 8, [13] = 16 }

function Engine:tickFx(v)
  local fx, p, t = v.fx, v.fxp, self.tick
  if v.pending and t >= v.pending.tick then
    local pd = v.pending
    v.pending = nil
    self:trigger(v, pd.ins, pd.note, pd.vol)
    if pd.vol then v.vol = pd.vol end
  end
  if not fx or not v.active then return end
  if fx == "J" then
    local k = t % 3
    v.arpOff = (k == 1 and floor(p / 16)) or (k == 2 and p % 16) or 0
  elseif fx == "F" then
    if t > 0 then v.pitch = min(108, v.pitch + p / 16) end
  elseif fx == "E" then
    if t > 0 then v.pitch = max(-24, v.pitch - p / 16) end
  elseif fx == "G" then
    if t > 0 then
      local d = p / 16
      if v.pitch < v.target then v.pitch = min(v.target, v.pitch + d)
      else v.pitch = max(v.target, v.pitch - d) end
    end
  elseif fx == "H" then
    v.vibPos = v.vibPos + floor(p / 16) * TWO_PI / 32
    v.vibOff = sin(v.vibPos) * (p % 16) / 8
  elseif fx == "D" then
    if t > 0 then
      local up, dn = floor(p / 16), p % 16
      if up > 0 then v.vol = min(64, v.vol + up) else v.vol = max(0, v.vol - dn) end
    end
  elseif fx == "K" then
    if t == p then self:release(v, 3) end
  elseif fx == "R" then
    local y, x = p % 16, floor(p / 16)
    if y > 0 and t > 0 and t % y == 0 then
      local vol = v.vol
      if RETRIG[x] then vol = vol + RETRIG[x]
      elseif x == 6 then vol = vol * 2 / 3
      elseif x == 7 then vol = vol / 2
      elseif x == 14 then vol = vol * 3 / 2
      elseif x == 15 then vol = vol * 2 end
      vol = max(0, min(64, floor(vol)))
      local pitch = v.pitch
      self:trigger(v, v.insIdx, v.note, vol)
      v.pitch = pitch
    end
  end
end

function Engine:advanceRow(pat)
  local s = self.song
  if self.jumpOrd or self.breakRow then
    if self.mode == "song" then
      local nextOrd = self.jumpOrd or (self.ord + 1)
      if self.jumpOrd and self.jumpOrd <= self.ord then self.looped = true end
      if nextOrd > #s.order or nextOrd < 1 then nextOrd = 1; self.looped = true end
      self.ord = nextOrd
      self.pat = s.order[self.ord]
    end
    self.row = self.breakRow or 0
    if self.row >= Song.getPattern(s, self.pat).rows then self.row = 0 end
    self.jumpOrd, self.breakRow = nil, nil
    return
  end
  self.row = self.row + 1
  if self.row >= pat.rows then
    self.row = 0
    if self.mode == "song" then
      self.ord = self.ord + 1
      if self.ord > #s.order then self.ord = 1; self.looped = true end
      self.pat = s.order[self.ord]
    end
  end
end

function Engine:doTick()
  local s = self.song
  local pat = Song.getPattern(s, self.pat)
  if self.tick == 0 then
    self.curRow, self.curPat, self.curOrd = self.row, self.pat, self.ord
    local row = pat.data[self.row + 1]
    for c = 1, NUM_CH do
      self:rowStart(c, (row and row[c]) or EMPTY)
    end
  end
  for c = 1, NUM_CH do self:tickFx(self.voices[c]) end
  self.tick = self.tick + 1
  if self.tick >= self.speed then
    self.tick = 0
    self:advanceRow(pat)
  end
  self.tickLen = self.rate * 2.5 / self.bpm
end

------------------------------------------------------------------ rendering

function Engine:renderVoice(v, L, R, i0, n)
  local ins = v.ins
  local rate = self.rate
  local att = 1 / max(1, ins.a * rate / 1000)
  local sus = ins.s / 100
  local dec = (1 - sus) / max(1, ins.d * rate / 1000)
  local wave = ins.wave
  local volMul = (v.vol / 64) * self.master * v.rgain
  local lg = min(1, 2 * (1 - v.pan)) * volMul
  local rg = min(1, 2 * v.pan) * volMul
  local env, stage, phase = v.env, v.stage, v.phase
  local relStep = v.relStep
  local sweepSamples = max(1, ins.sweepMs * rate / 1000)
  local sweep = ins.sweep
  local smp = v.smp
  local data, len, pos = nil, 0, v.pos
  local loopOn, ls, le = v.loopOn, v.ls, v.le
  if smp then data, len = smp.data, smp.len end
  local noise = v.noise
  local inc = 0
  local peak = 0
  local s = 0

  for k = 0, n - 1 do
    if k % 16 == 0 then
      local sw = 0
      if sweep ~= 0 and v.sweepT < sweepSamples then sw = sweep * (1 - v.sweepT / sweepSamples) end
      local p = v.pitch + v.arpOff + v.vibOff + sw + ins.detune / 100
      if smp then
        inc = 2 ^ ((p - v.root + v.tune / 100) / 12) * smp.rate / rate
      else
        local f = BASE_FREQ * 2 ^ ((p - 48) / 12)
        if wave == "noise" then inc = min(1, f * 16 / rate) else inc = f / rate end
      end
      v.sweepT = v.sweepT + 16
    end

    if stage == 1 then
      env = env + att
      if env >= 1 then env = 1; stage = 2 end
    elseif stage == 2 then
      env = env - dec
      if env <= sus then env = sus; stage = 3 end
    elseif stage == 4 then
      env = env - relStep
      if env <= 0 then env = 0; stage = 0 end
    end
    if stage == 3 and sus <= 0 then stage = 0 end
    if stage == 0 then break end

    if smp then
      local ip = floor(pos)
      if loopOn then
        if ip > le then
          local span = le - ls + 1
          while ip > le do pos = pos - span; ip = floor(pos) end
        end
      elseif ip > len then
        stage = 0
        break
      end
      local a = data[ip]
      s = a + (data[ip + 1] - a) * (pos - ip)
      pos = pos + inc
    else
      phase = phase + inc
      if phase >= 1 then
        phase = phase - floor(phase)
        if wave == "noise" then noise = random() * 2 - 1 end
      end
      if wave == "square" then s = phase < 0.5 and 0.5 or -0.5
      elseif wave == "pulse25" then s = phase < 0.25 and 0.5 or -0.5
      elseif wave == "pulse12" then s = phase < 0.125 and 0.5 or -0.5
      elseif wave == "saw" then s = (2 * phase - 1) * 0.6
      elseif wave == "tri" then s = (phase < 0.5) and (4 * phase - 1) or (3 - 4 * phase)
      elseif wave == "sine" then s = sin(phase * TWO_PI)
      else s = noise * 0.6 end
    end

    s = s * env
    local idx = i0 + k
    L[idx] = L[idx] + s * lg
    R[idx] = R[idx] + s * rg
    if s > peak then peak = s elseif -s > peak then peak = -s end
  end

  v.env, v.stage, v.phase, v.pos, v.noise = env, stage, phase, pos, noise
  if stage == 0 then v.active = false end
  v.level = max(v.level, peak * (v.vol / 64) * v.rgain)
end

-- RBJ low-pass biquad coefficients for a track
local function filterCoefs(f, cut, res, rate)
  local key = cut * 1000 + res
  if f.key == key then return end
  f.key = key
  local fc = min(rate * 0.45, 40 * 2 ^ (cut / 100 * 8))
  local q = 0.707 + res / 100 * 7
  local w0 = TWO_PI * fc / rate
  local alpha = sin(w0) / (2 * q)
  local cw = cos(w0)
  local a0 = 1 + alpha
  f.b0 = (1 - cw) / 2 / a0
  f.b1 = (1 - cw) / a0
  f.b2 = f.b0
  f.a1 = -2 * cw / a0
  f.a2 = (1 - alpha) / a0
end

function Engine:anySolo()
  for c = 1, NUM_CH do if self.solo[c] then return true end end
  return false
end

-- Fill L[1..n], R[1..n] with samples in -1..1
function Engine:mix(L, R, n)
  local voices = self.voices
  local CL, CR, used = self.CL, self.CR, self.used
  local SL, SR = self.SL, self.SR
  for i = 1, n do L[i] = 0; R[i] = 0; SL[i] = 0; SR[i] = 0 end
  for c = 1, NUM_CH do
    local cl, cr = CL[c], CR[c]
    for i = 1, n do cl[i] = 0; cr[i] = 0 end
    used[c] = false
  end
  for c = 1, #voices do voices[c].level = 0 end

  local i = 1
  while i <= n do
    local chunk = n - i + 1
    if self.playing then
      if self.tickLeft <= 0 then
        self:doTick()
        self.tickLeft = self.tickLeft + self.tickLen
      end
      chunk = min(chunk, max(1, ceil(self.tickLeft)))
    end
    for c = 1, NUM_CH do
      local v = voices[c]
      if v.active and v.ins then
        self:renderVoice(v, CL[c], CR[c], i, chunk)
        used[c] = true
      end
    end
    local pv = voices[PREVIEW]
    if pv.active and pv.ins then self:renderVoice(pv, L, R, i, chunk) end
    if self.playing then self.tickLeft = self.tickLeft - chunk end
    i = i + chunk
  end

  -- track mixer
  local tracks = self.song.tracks
  local solo = self:anySolo()
  local anySend = false
  for c = 1, NUM_CH do
    local f = self.flt[c]
    if used[c] or f.tail then
      local tr = tracks[c]
      local g = tr.vol / 64
      if self.mute[c] or (solo and not self.solo[c]) then g = 0 end
      local pan = tr.pan / 32
      local gl, gr = g * min(1, 1 - pan), g * min(1, 1 + pan)
      local send = tr.send / 100
      local cut = self.tcut[c] or tr.cut
      local cl, cr = CL[c], CR[c]
      if cut < 99.5 then
        filterCoefs(f, cut, tr.res, self.rate)
        local b0, b1, b2, a1, a2 = f.b0, f.b1, f.b2, f.a1, f.a2
        local lx1, lx2, ly1, ly2 = f.lx1, f.lx2, f.ly1, f.ly2
        local rx1, rx2, ry1, ry2 = f.rx1, f.rx2, f.ry1, f.ry2
        for k = 1, n do
          local x = cl[k]
          local y = b0 * x + b1 * lx1 + b2 * lx2 - a1 * ly1 - a2 * ly2
          lx2, lx1, ly2, ly1 = lx1, x, ly1, y
          cl[k] = y
          x = cr[k]
          y = b0 * x + b1 * rx1 + b2 * rx2 - a1 * ry1 - a2 * ry2
          rx2, rx1, ry2, ry1 = rx1, x, ry1, y
          cr[k] = y
        end
        f.lx1, f.lx2, f.ly1, f.ly2 = lx1, lx2, ly1, ly2
        f.rx1, f.rx2, f.ry1, f.ry2 = rx1, rx2, ry1, ry2
        f.tail = used[c] or (ly1 * ly1 + ry1 * ry1) > 1e-10
      else
        f.lx1, f.lx2, f.ly1, f.ly2, f.rx1, f.rx2, f.ry1, f.ry2 = 0, 0, 0, 0, 0, 0, 0, 0
        f.tail = false
      end
      for k = 1, n do
        local l, r = cl[k] * gl, cr[k] * gr
        L[k] = L[k] + l
        R[k] = R[k] + r
        if send > 0 then SL[k] = SL[k] + l * send; SR[k] = SR[k] + r * send end
      end
      if send > 0 and g > 0 then anySend = true end
      voices[c].level = voices[c].level * g
    end
  end

  -- master ping-pong delay
  local m = self.song.master
  if anySend or self.delayTail then
    local DL, DR, size = self.DL, self.DR, self.dlen
    local d = min(size - 1, max(1, floor(m.delay * self.tickLen)))
    local fb, wet = m.fb / 100, m.wet / 100
    local w = self.dw
    local energy = 0
    for k = 1, n do
      local ri = w - d
      if ri < 0 then ri = ri + size end
      local dl, dr = DL[ri], DR[ri]
      L[k] = L[k] + dl * wet
      R[k] = R[k] + dr * wet
      DL[w] = SL[k] + dr * fb
      DR[w] = SR[k] + dl * fb
      energy = energy + dl * dl + dr * dr
      w = w + 1
      if w >= size then w = 0 end
    end
    self.dw = w
    if anySend then self.sinceSend = 0 else self.sinceSend = (self.sinceSend or 0) + n end
    self.delayTail = anySend or self.sinceSend < size or energy > 1e-7
    if not self.delayTail then
      for k = 0, size - 1 do DL[k] = 0; DR[k] = 0 end
    end
  end

  for k = 1, n do
    local l, r = L[k], R[k]
    if l > 1 then l = 1 elseif l < -1 then l = -1 end
    if r > 1 then r = 1 elseif r < -1 then r = -1 end
    L[k], R[k] = l, r
  end
end

return Engine
