-- engine.lua : DraconSynth audio engine
-- synth + sample + multi-sample voices, ST3/Renoise style sequencer,
-- per-track mixer (volume, pan, resonant low-pass filter, delay send), master ping-pong delay.
-- The per-sample work runs in the native core (native/dscore.c via native.lua) when it loads, else in the Lua code
-- below (same sound; tests/run.lua compares the two). Voice DSP state lives in v.c: an FFI ds_voice with the native
-- core, the voice table itself with the Lua code. The host can provide:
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

local okN, NAT = pcall(require, "native")
if not okN then NAT = nil end
Engine.NAT = NAT
-- false: new engines use the Lua code even when the native core is there (tests, A/B comparisons)
Engine.useNative = NAT ~= nil
local ffi = NAT and NAT.ffi
local lib = NAT and NAT.lib
local MAXN = NAT and NAT.MAXN or 2048

local function newVoice(native)
  local v = {
    active = false, ins = nil, insIdx = 0, lastIns = 1,
    note = 48, pitch = 48, target = 48, arpOff = 0, vibOff = 0, vibPos = 0,
    phase = 0, pos = 1, smp = nil, noise = 0,
    root = 48, tune = 0, rgain = 1, loopOn = false, ls = 1, le = 1,
    vol = 64, env = 0, stage = 0, relStep = 0, sweepT = 0,
    pan = 0.5, fx = nil, fxp = 0, mem = {}, level = 0, pending = nil,
    tr = 0,                      -- layer transpose (semitones)
    sub = {}, nsub = 0,          -- extra layer voices that follow this voice (instrument layers 2..16)
    panOff = 0,                  -- a layer voice's pan relative to its main voice
  }
  if native then v.c = ffi.new("ds_voice") else v.c = v end
  return v
end
Engine.newVoice = newVoice

-- most extra layer voices sounding at once over all tracks (CPU limit for the Brick)
Engine.MAX_LAYER_VOICES = 24

-- CPU guard (Engine:setLoad): when the audio falls behind, new notes get fewer layer voices and effect tails
-- stop sooner, so an overloaded Brick thins the sound instead of freezing.
--   level 0 = normal, 1 = at most 8 layer voices and tails of 0.5 s, 2 = no layer voices and no tails
Engine.LOAD_LAYERS = { [0] = 24, 8, 0 }
Engine.LOAD_TAIL = { [0] = 1e9, 0.5, 0 }
function Engine:setLoad(level)
  level = max(0, min(2, level or 0))
  self.load = level
  self.maxLayers = min(Engine.MAX_LAYER_VOICES, Engine.LOAD_LAYERS[level])
  self.maxTail = Engine.LOAD_TAIL[level]
end

-- tests: every random number is 0.5 (in the native core too), so the two engines can be compared sample by sample
function Engine.fixedRandom(on)
  random = on and function() return 0.5 end or math.random
  if lib then lib.ds_seed(on and -1 or os.time() % 100000 / 100000) end
end

-- true while the voice or any of its layer voices still sounds
local function alive(v)
  if v.active then return true end
  for j = 1, v.nsub do if v.sub[j].active then return true end end
  return false
end
Engine.alive = alive

function Engine.new(song, rate, opts)
  local self = setmetatable({}, Engine)
  self.rate = rate or 22050
  self.native = Engine.useNative and NAT ~= nil and not (opts and opts.lua)
  self.voices = {}
  for i = 1, PREVIEW do self.voices[i] = newVoice(self.native) end
  self.mute, self.solo = {}, {}
  -- watchL: the layer table the instrument screen edits; renderVoice writes its live modulation into mon
  self.watchL, self.mon = nil, { n = 0, dv = {} }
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
  self.fxctx = {}
  self.dlen = floor(self.rate * 3)
  self.DL, self.DR = {}, {}
  if not self.native then
    for i = 0, self.dlen - 1 do self.DL[i] = 0; self.DR[i] = 0 end
  end
  self.dw = 0
  if self.native then self:initNative() end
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
  local function halt(v)
    if v.active then
      local c = v.c
      if hard then v.active = false; c.stage = 0
      else c.stage = 4; c.relStep = c.env / max(1, 0.015 * self.rate) end
    end
  end
  for c = 1, NUM_CH do
    local v = self.voices[c]
    halt(v)
    for j = 1, v.nsub do halt(v.sub[j]) end
    v.fx = nil; v.arpOff = 0; v.vibOff = 0; v.pending = nil
    if hard then v.units = nil end
  end
  if hard then self.voices[PREVIEW].units = nil end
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

-- set up one voice to play one layer (the sound fields of an instrument or of one of its layers)
function Engine:setupVoice(v, L, note, vol, vel)
  local tnote = note + (L.transpose or 0)
  local c = v.c
  v.ins = L
  v.note, v.pitch, v.target = note, note, note
  v.tr = L.transpose or 0
  c.phase, c.pos = 0, 1
  v.vol = vol or L.vol
  v.rel = v.rel or 1
  v.pan = (L.pan + 32) / 64
  v.sweepT, v.vibPos, v.arpOff, v.vibOff = 0, 0, 0, 0
  c.sweepT = 0
  v.smp, v.root, v.tune, v.rgain = nil, 48, 0, 1
  c.loopOn = false
  v.active = false
  -- module state
  local ph, nz = c.ph, c.nz
  if not ph then ph, nz = {}, {}; c.ph, c.nz = ph, nz end
  for j = 1, Song.NUM_VA do ph[j] = 0; nz[j] = random() * 2 - 1 end
  c.ic1, c.ic2 = 0, 0
  if L.osc == "fm" then
    if not c.oe then c.fph, c.fo1, c.fo2, c.oe, c.ost, c.ors = {}, {}, {}, {}, {}, {} end
    local fph, fo1, fo2, oe, ost, ors = c.fph, c.fo1, c.fo2, c.oe, c.ost, c.ors
    for j = 1, Song.NUM_OPS do
      fph[j], fo1[j], fo2[j], oe[j], ost[j], ors[j] = 0, 0, 0, 0, 1, 0
    end
    c.fmInit = true
  end
  -- filter, pitch and modulation envelopes (block rate)
  c.fe, c.fst, c.frs = 0, 1, 0
  c.pe, c.pst, c.prs = 0, 1, 0
  c.me, c.mst, c.mrs = 0, 1, 0
  c.ic3, c.ic4, c.lz = 0, 0, 0
  self:setupMod(v, L, tnote, vel)
  if L.osc == "sample" or L.osc == "gran" then
    local smp
    if L.osc == "gran" then
      -- GRANULAR: grains of one sample; the first grain starts at once
      smp = self:getSample(L.sample)
      if not smp then return false end
      v.root = L.root or 48
      local gl = c.gLen
      if not gl then c.gPos, c.gInc, c.gAge, c.gLen = {}, {}, {}, {}; gl = c.gLen end
      for j = 1, Song.MAX_GRAINS do gl[j] = 0 end
      c.gT, c.gScan = 0, 0
    elseif L.wave == "multi" then
      local m = self:getMulti(L.multi, L.preset)
      if not m or #m.regions == 0 then return false end
      local r = pickRegion(m.regions, tnote + 12, vel)
      if not r then return false end
      smp = r.smp
      v.root, v.tune, v.rgain = r.root, r.tune, r.gain
      c.loopOn = (r.loop or L.loop) and true or false
      c.ls, c.le = r.ls or 1, r.le or r.smp.len
      if c.le <= c.ls then c.loopOn = false end
      v.pan = min(1, max(0, v.pan + r.pan))
    else
      smp = self:getSample(L.sample)
      if not smp then return false end
      v.root = L.root or 48
      c.loopOn, c.ls, c.le = L.loop and true or false, 1, smp.len
      if L.loop and L.loopStart and L.loopEnd then
        -- loop points from an imported module (frames, 1-based)
        c.ls, c.le = L.loopStart, min(L.loopEnd, smp.len)
        if c.le <= c.ls then c.loopOn = false end
      end
    end
    v.smp = smp
    if self.native then
      local data = smp.data
      if type(data) ~= "cdata" then
        -- a sample held in a Lua table (no FFI when it was loaded, tests): copy it into a C array once
        local cd = smp.cdata
        if not cd then
          cd = ffi.new("float[?]", smp.len + 2)
          for i = 1, smp.len + 1 do cd[i] = data[i] or 0 end
          smp.cdata = cd
        end
        data = cd
      end
      c.smp, c.smpLen, c.smpRate = data, smp.len, smp.rate
    end
  elseif self.native then
    c.smp = nil
  end
  if L.a <= 0 then c.env, c.stage = 1, 2 else c.env, c.stage = 0, 1 end
  c.relLvl, c.frl, c.prl, c.mrl = -1, -1, -1, -1
  v.active = true
  return true
end

-- modulation matrix: sources and destinations by number (see Song.MX_SOURCES / MX_DESTS)
local SRC_ID = { lfo1 = 1, lfo2 = 2, lfo3 = 3, lfo4 = 4, lfo5 = 5, lfo6 = 6, aenv = 7, fenv = 8, penv = 9, menv = 10,
  vel = 11, key = 12, rand = 13 }
local DST_ID = { pitch = 1, fine = 2, cut = 3, res = 4, drive = 5, level = 6, pan = 7, wtpos = 8, fmfb = 9,
  lfo1rate = 10, lfo2rate = 11, lfo3rate = 12, lfo4rate = 13, lfo5rate = 14, lfo6rate = 15,
  fx1 = 16, fx2 = 17, fx3 = 18, fx4 = 19, fx5 = 20, fx6 = 21,
  -- envelope stages (22..37): AMP, FILTER, PITCH, MOD x attack, decay, sustain, release
  ampA = 22, ampD = 23, ampS = 24, ampR = 25, fltA = 26, fltD = 27, fltS = 28, fltR = 29,
  pitA = 30, pitD = 31, pitS = 32, pitR = 33, modA = 34, modD = 35, modS = 36, modR = 37 }
Engine.NUM_DST = 37
Engine.SRC_ID, Engine.DST_ID = SRC_ID, DST_ID

-- the LFO frequency in Hz (tempo sync: 4 rows per beat at speed 6)
function Engine:lfoHz(o)
  local beats = Song.LFO_SYNC_BEATS[o.sync]
  if beats then return self.bpm * 6 / max(1, self.speed) / 60 / beats end
  return Song.lfoHz(o.rate)
end

-- the matrix cells that do something become a route list; LFOs start at their phase
function Engine:setupMod(v, L, note, vel)
  local c = v.c
  local rs, rd, ra = c.rs, c.rd, c.ra
  if not rs then rs, rd, ra = {}, {}, {}; c.rs, c.rd, c.ra = rs, rd, ra end
  local use = c.luse
  if not use then use = {}; c.luse = use end
  for k = 1, 6 do use[k] = false end
  local n = 0
  local mx = L.mx
  if mx then
    for i = 1, Song.MX_SIZE do
      local si = SRC_ID[mx.src[i]]
      local row = mx.amt[i]
      if si and row then
        for j = 1, Song.MX_SIZE do
          local di = DST_ID[mx.dst[j]]
          local a = row[j] or 0
          if di and a ~= 0 then
            n = n + 1
            rs[n], rd[n], ra[n] = si, di, a / 100
            if si <= 6 then use[si] = true end
          end
        end
      end
    end
  end
  c.nroutes = n
  local dv = c.dv
  if not dv then dv = {}; c.dv = dv end
  for j = 1, Engine.NUM_DST do dv[j] = 0 end
  if n == 0 then return end
  local sv = c.srcv
  if not sv then sv = {}; c.srcv = sv end
  for k = 1, 13 do sv[k] = 0 end
  sv[11] = (vel or 100) / 127
  sv[12] = max(-1, min(1, (note - 48) / 48))
  sv[13] = random() * 2 - 1
  local lph, l0, l1, ldone = c.lph, c.lsh0, c.lsh1, c.ldone
  if not lph then lph, l0, l1, ldone = {}, {}, {}, {}; c.lph, c.lsh0, c.lsh1, c.ldone = lph, l0, l1, ldone end
  for k = 1, Song.NUM_LFO do
    local o = L.lfos and L.lfos[k]
    if o and use[k] then
      local ph0 = (o.phase or 0) / 100
      if o.mode == "free" then ph0 = ph0 + (self.clock or 0) * self:lfoHz(o) end
      lph[k] = ph0 - floor(ph0)
      l0[k], l1[k], ldone[k] = random() * 2 - 1, random() * 2 - 1, false
    end
  end
end

-- does layer L answer this note and velocity?
local function layerPlays(L, note, vel)
  return L and L.on ~= false
    and note >= (L.keyLo or 0) and note <= (L.keyHi or 127)
    and vel >= (L.velLo or 0) and vel <= (L.velHi or 127)
end
Engine.layerPlays = layerPlays

-- extra layer voices sounding now, not counting voice `except`
function Engine:layerVoices(except)
  local n = 0
  for c = 1, #self.voices do
    local v = self.voices[c]
    if v ~= except then
      for j = 1, v.nsub do if v.sub[j].active then n = n + 1 end end
    end
  end
  return n
end

-- start a note: every layer whose key range and velocity range contain it plays. The first one is the
-- voice itself, the others become its layer voices and follow its pitch, volume and pan effects.
-- Every layer keeps its own volume as a ratio to layer 1's (v.rel), so volume effects move them together.
function Engine:trigger(v, insIdx, note, vol)
  local ins = self.song.instruments[insIdx]
  if not ins then return end
  v.insIdx = insIdx
  local vel = vol and min(127, floor(vol * 127 / 64 + 0.5)) or 100
  local nvol = vol or ins.vol
  local base = max(1, ins.vol)
  local main, nsub = false, 0
  local room = nil
  local layers = ins.layers
  for k = 1, Song.MAX_LAYERS do
    local L = (k == 1 and ins) or (layers and layers[k])
    if layerPlays(L, note, vel) then
      if not main then
        v.rel = L.vol / base
        main = self:setupVoice(v, L, note, nvol, vel)
        v.layerK = k
      else
        room = room or ((self.maxLayers or Engine.MAX_LAYER_VOICES) - self:layerVoices(v))
        if nsub < room then
          local sv = v.sub[nsub + 1]
          if not sv then sv = newVoice(self.native); v.sub[nsub + 1] = sv end
          sv.rel = L.vol / base
          if self:setupVoice(sv, L, note, nvol, vel) then
            nsub = nsub + 1
            sv.insIdx = insIdx
            sv.layerK = k
            sv.panOff = sv.pan - 0.5
          end
        end
      end
    end
  end
  for j = nsub + 1, v.nsub do v.sub[j].active = false end
  v.nsub = nsub
  if not main then
    -- no layer of its own sounded: the voice stays silent but carries its layer voices
    v.active = false
    v.ins = ins
    v.note, v.pitch, v.target = note, note, note
    v.vol = nvol
    v.pan = 0.5
    v.arpOff, v.vibOff, v.vibPos = 0, 0, 0
  end
  -- layer voices keep their own pan as an offset from the main voice
  for j = 1, nsub do local sv = v.sub[j]; sv.panOff = sv.pan - v.pan end
end

local function releaseOne(self, v, ms)
  if not v.active then return end
  local L = v.ins
  local c = v.c
  local r = ms or (L and L.r) or 50
  c.stage = 4
  c.relStep = c.env / max(1, r * self.rate / 1000)
  -- the levels the release starts from (release-time modulation recomputes the steps from them; -1 = none)
  if ms then c.relLvl, c.frl, c.prl, c.mrl = -1, -1, -1, -1
  else c.relLvl, c.frl, c.prl, c.mrl = c.env, c.fe, c.pe, c.me end
  -- the other envelopes fall from where they are
  local bm = 16000 / self.rate
  c.fst, c.frs = 4, c.fe / max(1, (ms or L.fr or 200) / bm)
  c.pst, c.prs = 4, c.pe / max(1, (ms or L.pr or 100) / bm)
  c.mst, c.mrs = 4, c.me / max(1, (ms or L.mr or 200) / bm)
  -- FM operators release with their own envelopes
  if L and L.osc == "fm" and c.oe then
    local ops = L.fmOps
    local ost, ors, oe = c.ost, c.ors, c.oe
    for j = 1, Song.NUM_OPS do
      ost[j] = 4
      ors[j] = oe[j] / max(1, (ms or ops[j].r) / bm)
    end
  end
end

function Engine:release(v, ms)
  releaseOne(self, v, ms)
  for j = 1, v.nsub do releaseOne(self, v.sub[j], ms) end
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
    elseif fx == "G" and alive(v) then
      v.target = note
    else
      self:trigger(v, v.lastIns, note, cell.vol)
      if fx == "S" then
        if v.smp then v.c.pos = 1 + floor(p / 256 * v.smp.len) end
        for j = 1, v.nsub do
          local sv = v.sub[j]
          if sv.smp then sv.c.pos = 1 + floor(p / 256 * sv.smp.len) end
        end
      end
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
  if not fx or not alive(v) then return end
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

-- block-rate ADSR used by the filter, pitch and modulation envelopes; bm = block length in ms
local function envStep(e, st, rs, a, d, s, bm)
  if st == 1 then
    if a <= 0 then e = 1; st = 2 else e = e + bm / a; if e >= 1 then e = 1; st = 2 end end
  end
  if st == 2 then
    if d <= 0 then e = s; st = 3 else e = e - (1 - s) * bm / d; if e <= s then e = s; st = 3 end end
  elseif st == 4 then
    e = e - rs
    if e <= 0 then e = 0; st = 0 end
  end
  return e, st
end
Engine.envStep = envStep

-- sine lookup (1024 points, linear interpolation)
local SN = 1024
local SINT = {}
for i = 0, SN do SINT[i] = sin(TWO_PI * i / SN) end

local S = {}        -- one block of raw oscillator output
for i = 1, 16 do S[i] = 0 end
local sqrt, tan, PI = math.sqrt, math.tan, math.pi
local abs = math.abs
local Synth = require("synth")

-- an envelope stage under modulation (j: 1 attack, 2 decay, 3 sustain %, 4 release; d = matrix sum -1..1).
-- Times move along the knob's square-law curve, so +1 sweeps the whole knob; sustain moves in percent.
local ENV_HI = { 5000, 8000, 100, 8000 }
local function envMod(base, j, d)
  if d == 0 then return base end
  if j == 3 then return min(100, max(0, base + d * 100)) end
  local hi = ENV_HI[j]
  local f = min(1, max(0, sqrt(max(0, base) / hi) + d))
  return hi * f * f
end
Engine.envMod = envMod

-- naive VA waveforms (same levels as the original single oscillator)
local DRAW_N = Song.DRAW_N
-- PolyBLEP: rounds the jump of a saw / pulse over the two samples around it, so high notes do not alias
local function polyBlep(t, dt)
  if t < dt then t = t / dt; return t + t - t * t - 1 end
  if t > 1 - dt then t = (t - 1) / dt; return t * t + t + t + 1 end
  return 0
end

local function vaPass(w, m, phase, inc, g, noise, add, tab)
  if w == "draw" then
    -- the oscillator's drawn wave: DRAW_N points, linear in between
    for k = 1, m do
      phase = phase + inc
      if phase >= 1 then phase = phase - floor(phase) end
      local s = 0
      if tab then
        local x = phase * DRAW_N
        local i = floor(x)
        local a = tab[i + 1] or 0
        s = (a + ((tab[(i + 1) % DRAW_N + 1] or 0) - a) * (x - i)) * 0.6
      end
      S[k] = (add and S[k] or 0) + s * g
    end
    return phase, noise
  end
  if w == "noise" then
    for k = 1, m do
      phase = phase + inc
      if phase >= 1 then phase = phase - floor(phase); noise = random() * 2 - 1 end
      S[k] = (add and S[k] or 0) + noise * 0.6 * g
    end
    return phase, noise
  end
  local pw = (w == "pulse25" and 0.25) or (w == "pulse12" and 0.125) or 0.5
  local bl = inc > 0 and inc < 0.5
  for k = 1, m do
    phase = phase + inc
    if phase >= 1 then phase = phase - floor(phase) end
    local s
    if w == "saw" then s = (2 * phase - 1 - (bl and polyBlep(phase, inc) or 0)) * 0.6
    elseif w == "tri" then s = (phase < 0.5) and (4 * phase - 1) or (3 - 4 * phase)
    elseif w == "sine" then
      local x = phase * SN; local i = floor(x); local a = SINT[i]
      s = a + (SINT[i + 1] - a) * (x - i)
    else
      s = phase < pw and 0.5 or -0.5
      if bl then
        local q = phase - pw
        if q < 0 then q = q + 1 end
        s = s + 0.5 * (polyBlep(phase, inc) - polyBlep(q, inc))
      end
    end
    S[k] = (add and S[k] or 0) + s * g
  end
  return phase, noise
end

-- FM depth: a matrix amount of 100 moves the target operator's phase by this many cycles
Engine.FM_DEPTH = 2.5
local FMW = { sine = 1, tri = 2, saw = 3, square = 4 }
local OPS = Song.NUM_OPS

-- per render call: the operators that reach the output, in the order they run (8 down to 1), with
-- their modulation sources. A source with a higher number feeds the same sample, lower numbers
-- (and loops) the previous one, like a phase-modulation matrix in hardware.
local fmOrd, fmSrc, fmOutA, fmFb0, fmWv, fmInc, fmFbv = {}, {}, {}, {}, {}, {}, {}
for j = 1, OPS do fmSrc[j] = {} end
local fmN = 0
local function fmSetup(v, L, rate)
  local used = Song.fmUsed(L)
  local mx, out, ops = L.fmMx, L.fmOut, L.fmOps
  fmN = 0
  for j = OPS, 1, -1 do
    if used[j] then
      fmN = fmN + 1
      fmOrd[fmN] = j
      local sl = fmSrc[j]
      local n = 0
      for i = 1, OPS do
        local a = mx[i][j]
        if i ~= j and a > 0 and used[i] then sl[n + 1] = i; sl[n + 2] = a / 100 * Engine.FM_DEPTH; n = n + 2 end
      end
      for q = n + 1, #sl do sl[q] = nil end
      fmOutA[j] = (out[j] or 0) / 100
      fmFb0[j] = mx[j][j] / 100
      fmWv[j] = FMW[ops[j].wave] or 1
    end
  end
end

-- one block (m samples) of the operator network into S[1..m]; f = the note's frequency
local function fmBlock(v, L, f, rate, bm, fbm, m)
  local ops = L.fmOps
  local ph, o1, o2, oe, ost, ors = v.fph, v.fo1, v.fo2, v.oe, v.ost, v.ors
  local fbv = fmFbv
  for q = 1, fmN do
    local j = fmOrd[q]
    local op = ops[j]
    oe[j], ost[j] = envStep(oe[j], ost[j], ors[j], op.a, op.d, op.s / 100, bm)
    fmInc[j] = f * op.ratio * 2 ^ ((op.fine or 0) / 1200) / rate
    local fb = fmFb0[j]
    if fb > 0 or fbm ~= 0 then fb = min(1, max(0, fb + fbm)) end
    fbv[j] = fb * 0.3
  end
  for k = 1, m do
    local sum = 0
    for q = 1, fmN do
      local j = fmOrd[q]
      local p = ph[j] + fmInc[j]
      if p >= 1 then p = p - floor(p) end
      ph[j] = p
      local x = p
      local sl = fmSrc[j]
      for t = 1, #sl, 2 do x = x + o1[sl[t]] * sl[t + 1] end
      local fb = fbv[j]
      if fb > 0 then x = x + fb * (o1[j] + o2[j]) end
      x = x - floor(x)
      local w, y = fmWv[j], 0
      if w == 1 then
        local xx = x * SN; local i = floor(xx); local a = SINT[i]
        y = a + (SINT[i + 1] - a) * (xx - i)
      elseif w == 2 then y = (x < 0.5) and (4 * x - 1) or (3 - 4 * x)
      elseif w == 3 then y = 2 * x - 1
      else y = x < 0.5 and 0.7 or -0.7 end
      y = y * oe[j]
      o2[j] = o1[j]; o1[j] = y
      sum = sum + y * fmOutA[j]
    end
    S[k] = sum
  end
end

-- one cycle of the operator network with every envelope at its peak (for drawing)
function Engine.fmCycle(L, n)
  local v = { fph = {}, fo1 = {}, fo2 = {}, oe = {}, ost = {}, ors = {} }
  for j = 1, OPS do v.fph[j], v.fo1[j], v.fo2[j], v.oe[j], v.ost[j], v.ors[j] = 0, 0, 0, 1, 3, 0 end
  local rate = 2048
  fmSetup(v, L, rate)
  local f = rate / n
  local out = {}
  -- one settling cycle, then the one that is drawn
  for pass = 1, 2 do
    local k = 1
    while k <= n do
      local m = min(16, n - k + 1)
      fmBlock(v, L, f, rate, 0, 0, m)
      for i = 1, m do out[k + i - 1] = S[i] end
      k = k + m
    end
  end
  return out
end

-- soft saturation (tanh-like, exact at 0, limits to +-1)
local function sat(x)
  if x > 3 then return 1 elseif x < -3 then return -1 end
  local x2 = x * x
  return x * (27 + x2) / (27 + 9 * x2)
end
Engine.sat = sat

-- one block (bm ms) of LFO k of voice v; rm = rate modulation in octaves / 3
local function lfoStep(self, v, o, k, bm, rm, tms)
  local hz = self:lfoHz(o)
  if rm ~= 0 then hz = hz * 2 ^ (max(-1, min(1, rm)) * 3) end
  local ph = v.lph[k]
  if o.mode == "once" and v.ldone[k] then
    ph = 0.99999
  else
    ph = ph + hz * bm / 1000
    if ph >= 1 then
      if o.mode == "once" then ph = 0.99999; v.ldone[k] = true
      else ph = ph - floor(ph); v.lsh0[k] = v.lsh1[k]; v.lsh1[k] = random() * 2 - 1 end
    end
  end
  v.lph[k] = ph
  local w = o.wave
  local y
  if w == "sine" then y = sin(ph * TWO_PI)
  elseif w == "tri" then y = (ph < 0.25 and 4 * ph) or (ph < 0.75 and 2 - 4 * ph) or (4 * ph - 4)
  elseif w == "saw" then y = 2 * ph - 1
  elseif w == "ramp" then y = 1 - 2 * ph
  elseif w == "square" then y = ph < 0.5 and 1 or -1
  elseif w == "sh" then y = v.lsh1[k]
  else local a, b = v.lsh0[k], v.lsh1[k]; y = a + (b - a) * (0.5 - 0.5 * cos(math.pi * ph)) end
  local d, f = o.delay or 0, o.fade or 0
  if tms < d then y = 0 elseif f > 0 and tms < d + f then y = y * (tms - d) / f end
  return y
end
Engine.lfoStep = lfoStep

local FTYPE = { lp = 1, hp = 2, bp = 3, notch = 4 }
local FMODEL = { svf = 1, svf24 = 2, ladder = 3, ms20 = 4 }

-- GRANULAR: m samples of grains into S[1..m] (dscore.c grainBlock is the same code in C)
local GWIN = { smooth = 1, tri = 2, square = 3 }
local function grainBlock(v, L, data, len, srate, rate, p, modPos, dvPos, m)
  local NG = Song.MAX_GRAINS
  local gPos, gInc, gAge, gLen = v.gPos, v.gInc, v.gAge, v.gLen
  local span = len - 1
  local inc0 = 2 ^ ((p - v.root + v.tune / 100) / 12) * srate / rate
  local gsz = max(32, floor((L.grSize or 80) * rate / 1000))
  local interval = rate / max(1, L.grDens or 30)
  local pos = (L.grPos or 30) + modPos * 100 + dvPos * 100
  pos = min(100, max(0, pos))
  local center = 1 + pos / 100 * span + v.gScan
  local spray = (L.grSpray or 0) / 100 * span * 0.5
  local jit, rev, win = (L.grJit or 0) / 1200, L.grRev or 0, GWIN[L.grWin] or 1
  local ov = gsz / interval
  local norm = 1 / sqrt(max(1, ov))
  local gT = v.gT
  for k = 1, m do
    gT = gT - 1
    if gT <= 0 then
      gT = gT + interval
      local j = 1
      while j <= NG and gLen[j] > 0 do j = j + 1 end
      if j <= NG then
        local st = center + (random() * 2 - 1) * spray
        while st >= len do st = st - span end
        while st < 1 do st = st + span end
        local inc = inc0
        if jit > 0 then inc = inc * 2 ^ ((random() * 2 - 1) * jit) end
        if rev > 0 and random() * 100 < rev then inc = -inc end
        gPos[j], gInc[j], gAge[j], gLen[j] = st, inc, 0, gsz
      end
    end
    local s = 0
    for j = 1, NG do
      local gl = gLen[j]
      if gl > 0 then
        local x = gAge[j] / gl
        local w
        if win == 1 then w = 4 * x * (1 - x); w = w * w
        elseif win == 2 then w = 1 - abs(2 * x - 1)
        else w = min(1, 10 * min(x, 1 - x)) end
        local ps = gPos[j]
        while ps >= len do ps = ps - span end
        while ps < 1 do ps = ps + span end
        local ip = floor(ps)
        local a = data[ip]
        s = s + (a + (data[ip + 1] - a) * (ps - ip)) * w
        gPos[j] = ps + gInc[j]
        local ag = gAge[j] + 1
        if ag >= gl then gLen[j] = 0 else gAge[j] = ag end
      end
    end
    S[k] = s * norm
  end
  v.gT = gT
  -- scan: the centre moves through the sample (wraps around)
  local sc = v.gScan + m * (L.grScan or 0) / 100 * srate / rate
  if span > 0 then
    while sc >= span do sc = sc - span end
    while sc <= -span do sc = sc + span end
  end
  v.gScan = sc
end

-- render one voice. Output goes to L/R, or into the phase-modulation input of the voice it modulates.
function Engine:renderVoice(v, outL, outR, i0, n)
  local L = v.ins
  local rate = self.rate
  local osc = L.osc
  local att = 1 / max(1, L.a * rate / 1000)
  local sus = L.s / 100
  local dec = (1 - sus) / max(1, L.d * rate / 1000)
  local env, stage, relStep = v.env, v.stage, v.relStep
  local bm = 16000 / rate
  local baseVol = (v.vol / 64) * v.rgain * (v.rel or 1)
  local master = self.master
  local mdest, menv = L.mdest, (L.menv or 0) / 100
  local cut0, fenvAmt = L.cut or 100, L.fenv or 0
  local res0, drive0, ktrack = L.res or 0, L.drive or 0, (L.ktrack or 0) / 100
  local ftype, fmodel = FTYPE[L.ftype] or 1, FMODEL[L.fmodel] or 1
  local ic1, ic2, ic3, ic4, lz = v.ic1 or 0, v.ic2 or 0, v.ic3 or 0, v.ic4 or 0, v.lz or 0
  local fa, fd, fs = L.fa or 0, L.fd or 300, (L.fs or 0) / 100
  local pa, pd, ps, penv = L.pa or 0, L.pd or 200, (L.ps or 0) / 100, L.penv or 0
  local ma, md, ms = L.ma or 0, L.md or 500, (L.ms or 0) / 100
  local sweepSamples = max(1, (L.sweepMs or 100) * rate / 1000)
  local sweep = L.sweep or 0
  local detune = (L.detune or 0) / 100
  -- modulation matrix
  local nroutes, rs, rd, ra, dv, srcv, luse, lfos = v.nroutes or 0, v.rs, v.rd, v.ra, v.dv, v.srcv, v.luse, L.lfos
  local modCutRes = false
  -- live values for the instrument screen (only the layer it edits): knobs and CRTs animate with them
  local mon = L == self.watchL and self.mon or nil
  local envModOn = false
  for i = 1, nroutes do
    local d = rd[i]
    if d >= 3 and d <= 5 then modCutRes = true elseif d >= 22 then envModOn = true end
  end
  local sus0 = sus
  local filterOn = L.fon ~= false and (ftype ~= 1 or fmodel ~= 1 or cut0 < 100 or fenvAmt ~= 0 or drive0 > 0 or modCutRes
    or (menv ~= 0 and mdest == "cut"))

  -- module setup
  local smp, data, len, pos, loopOn, ls, le = v.smp, nil, 0, v.pos, v.loopOn, v.ls, v.le
  local tbl, atbl, nva, oscs
  if osc == "sample" or osc == "gran" then
    if not smp then v.active = false; return end
    data, len = smp.data, smp.len
  elseif osc == "wt" then
    tbl = Synth.getTable(L.wt or "BASIC", self.loadSample)
  elseif osc == "add" then
    atbl = Synth.additiveTable(L)
  elseif osc == "fm" then
    if not v.oe then
      -- the module was switched to FM while the note plays: start the operators now
      v.fph, v.fo1, v.fo2, v.oe, v.ost, v.ors = {}, {}, {}, {}, {}, {}
      for j = 1, Song.NUM_OPS do v.fph[j], v.fo1[j], v.fo2[j], v.oe[j], v.ost[j], v.ors[j] = 0, 0, 0, 0, 1, 0 end
    end
    fmSetup(v, L, rate)
  else
    oscs = L.oscs
    nva = 0
    for j = 1, #oscs do local o = oscs[j]; if o.on and o.level > 0 then nva = nva + 1 end end
  end
  local phase = v.phase
  local fb1, fb2 = v.fb1 or 0, v.fb2 or 0
  local peak = 0
  local k0 = 0

  while k0 < n do
    local m = min(16, n - k0)
    -- envelopes and pitch for this block
    local fe, pe, me
    local efa, efd, efs, epa, epd, eps, ema, emd, ems = fa, fd, fs, pa, pd, ps, ma, md, ms
    if envModOn then
      -- envelope stages under modulation (the matrix sums of the previous block)
      att = 1 / max(1, envMod(L.a, 1, dv[22]) * rate / 1000)
      sus = envMod(L.s, 3, dv[24]) / 100
      dec = (1 - sus) / max(1, envMod(L.d, 2, dv[23]) * rate / 1000)
      if stage == 3 and dv[24] ~= 0 then env = sus end
      if stage == 4 and v.relLvl >= 0 and dv[25] ~= 0 then
        relStep = v.relLvl / max(1, envMod(L.r, 4, dv[25]) * rate / 1000); v.relStep = relStep
      end
      efa, efd, efs = envMod(fa, 1, dv[26]), envMod(fd, 2, dv[27]), envMod(fs * 100, 3, dv[28]) / 100
      epa, epd, eps = envMod(pa, 1, dv[30]), envMod(pd, 2, dv[31]), envMod(ps * 100, 3, dv[32]) / 100
      ema, emd, ems = envMod(ma, 1, dv[34]), envMod(md, 2, dv[35]), envMod(ms * 100, 3, dv[36]) / 100
      if v.fst == 3 and dv[28] ~= 0 then v.fe = efs end
      if v.pst == 3 and dv[32] ~= 0 then v.pe = eps end
      if v.mst == 3 and dv[36] ~= 0 then v.me = ems end
      if v.fst == 4 and v.frl >= 0 and dv[29] ~= 0 then v.frs = v.frl / max(1, envMod(L.fr or 200, 4, dv[29]) / bm) end
      if v.pst == 4 and v.prl >= 0 and dv[33] ~= 0 then v.prs = v.prl / max(1, envMod(L.pr or 100, 4, dv[33]) / bm) end
      if v.mst == 4 and v.mrl >= 0 and dv[37] ~= 0 then v.mrs = v.mrl / max(1, envMod(L.mr or 200, 4, dv[37]) / bm) end
    end
    fe, v.fst = envStep(v.fe, v.fst, v.frs, efa, efd, efs, bm); v.fe = fe
    pe, v.pst = envStep(v.pe, v.pst, v.prs, epa, epd, eps, bm); v.pe = pe
    me, v.mst = envStep(v.me, v.mst, v.mrs, ema, emd, ems, bm); v.me = me
    local age = v.sweepT
    -- LFOs and the modulation matrix (dv[d] = sum of source x amount for destination d)
    if nroutes > 0 then
      local tms = age * 1000 / rate
      for k = 1, 6 do
        if luse[k] then srcv[k] = lfoStep(self, v, lfos[k], k, bm, dv[9 + k], tms) end
      end
      srcv[7], srcv[8], srcv[9], srcv[10] = env, fe, pe, me
      for j = 1, 37 do dv[j] = 0 end
      for i = 1, nroutes do
        local d = rd[i]
        dv[d] = dv[d] + srcv[rs[i]] * ra[i]
      end
    end
    local mod = menv * me
    local sw = 0
    if sweep ~= 0 and age < sweepSamples then sw = sweep * (1 - age / sweepSamples) end
    local p = v.pitch + v.tr + v.arpOff + v.vibOff + sw + detune + penv * pe
    if mdest == "fine" then p = p + mod end
    if nroutes > 0 then p = p + dv[1] * 12 + dv[2] end
    local lvl = baseVol
    if mdest == "level" then lvl = lvl * max(0, 1 + mod) end
    local pan = v.pan
    if mdest == "pan" then pan = pan + mod * 0.5 end
    if nroutes > 0 then
      if dv[6] ~= 0 then lvl = lvl * max(0, 1 + dv[6]) end
      pan = pan + dv[7] * 0.5
    end
    pan = min(1, max(0, pan))
    if mon then
      -- raw terms: the matrix sums dv[1..21], the MOD envelope (md), the filter envelope (fet), the table scan
      mon.n = mon.n + 1
      local mdv = mon.dv
      if nroutes > 0 then for j = 1, 37 do mdv[j] = dv[j] end else for j = 1, 37 do mdv[j] = 0 end end
      mon.md, mon.fet, mon.amp = mod, fenvAmt * fe, env
      mon.scan = (L.wtScan or 0) * Song.scanProgress(L.wtScanMode, age / max(1, (L.wtScanMs or 1000) * rate / 1000))
    end
    local lg = min(1, 2 * (1 - pan)) * lvl * master
    local rg = min(1, 2 * pan) * lvl * master
    v.sweepT = age + m
    local ended = false
    local base = i0 + k0 - 1     -- output index of S[1] is base + 1

    -- oscillator block into S[1..m]
    if osc == "gran" then
      grainBlock(v, L, data, len, smp.rate, rate, p, mdest == "wtpos" and mod or 0, nroutes > 0 and dv[8] or 0, m)
    elseif osc == "sample" then
      local inc = 2 ^ ((p - v.root + v.tune / 100) / 12) * smp.rate / rate
      for k = 1, m do
        local ip = floor(pos)
        if loopOn then
          if ip > le then
            local span = le - ls + 1
            while ip > le do pos = pos - span; ip = floor(pos) end
          end
        elseif ip > len then
          ended = true
          for j = k, m do S[j] = 0 end
          break
        end
        local a = data[ip]
        S[k] = a + (data[ip + 1] - a) * (pos - ip)
        pos = pos + inc
      end
    elseif osc == "fm" or osc == "wt" or osc == "add" then
      local f = BASE_FREQ * 2 ^ ((p - 48) / 12)
      if osc == "fm" then
        local fbm = 0
        if mdest == "fb" then fbm = fbm + mod end
        if nroutes > 0 then fbm = fbm + dv[9] end
        fmBlock(v, L, f, rate, bm, fbm, m)
      else
        local inc = f / rate
        local A, B, ff
        if atbl then
          A, B, ff = atbl, atbl, 0
        else
          local nf = tbl.n
          local wp = (L.wtPos or 0) + (L.wtScan or 0) * Song.scanProgress(L.wtScanMode, age / max(1, (L.wtScanMs or 1000) * rate / 1000))
          if mdest == "wtpos" then wp = wp + mod * 100 end
          if nroutes > 0 then wp = wp + dv[8] * 100 end
          wp = min(100, max(0, wp))
          local fp = wp / 100 * (nf - 1)
          local fi = floor(fp)
          ff = fp - fi
          A, B = tbl[fi], tbl[min(nf - 1, fi + 1)]
        end
        local NT = Synth.N
        for k = 1, m do
          phase = phase + inc
          if phase >= 1 then phase = phase - floor(phase) end
          local x = phase
          x = x * NT
          local i = floor(x)
          local fr = x - i
          local a = A[i] + (A[i + 1] - A[i]) * fr
          if ff > 0 then
            local b = B[i] + (B[i + 1] - B[i]) * fr
            a = a + (b - a) * ff
          end
          S[k] = a * 0.7
        end
      end
    elseif osc == "morph" then
      -- MORPH: the oscillators that are on, morphed one into the next in order (Song.morphProgress); only the two
      -- under the position sound, the others keep their phase running so every crossfade is smooth
      local f = BASE_FREQ * 2 ^ ((p - 48) / 12)
      local ph, nz = v.ph, v.nz
      local u = Song.morphProgress(L.morphMode, (L.morphPos or 0) / 100, age / max(1, (L.morphMs or 2000) * rate / 1000))
      if mdest == "wtpos" then u = u + mod end
      if nroutes > 0 then u = u + dv[8] end
      local cyc = Song.MORPH_CYCLIC[L.morphMode]
      if cyc then u = u - floor(u) else u = min(1, max(0, u)) end
      if mon then mon.scan = u end
      local ja, jb, wa, wb = 0, 0, 0, 0
      if nva > 0 then
        local x = cyc and u * nva or u * (nva - 1)
        local a = floor(x)
        local fr = x - a
        if cyc then a = a % nva end
        if a >= nva - 1 and not cyc then a, fr = nva - 1, 0 end
        local b = cyc and (a + 1) % nva or min(nva - 1, a + 1)
        -- the a-th and b-th oscillator that are on (0-based)
        local k = 0
        for j = 1, #oscs do
          local o = oscs[j]
          if o.on and o.level > 0 then
            if k == a then ja = j end
            if k == b then jb = j end
            k = k + 1
          end
        end
        wa, wb = 1 - fr, fr
        if ja == jb then wa, wb = 1, 0 end
      end
      local first = true
      for j = 1, #oscs do
        local o = oscs[j]
        if o.on and o.level > 0 then
          local fj = f * 2 ^ ((o.coarse + o.fine / 100) / 12)
          local inc = (o.wave == "noise") and min(1, fj * 16 / rate) or fj / rate
          local w = (j == ja and wa or 0) + (j == jb and wb or 0)
          if w > 0 then
            ph[j], nz[j] = vaPass(o.wave, m, ph[j], inc, o.level / 100 * w, nz[j], not first, o.table)
            first = false
          else
            local q = ph[j] + inc * m
            ph[j] = q - floor(q)
          end
        end
      end
      if first then for k = 1, m do S[k] = 0 end end
    else
      -- VA: up to 6 oscillators, mixed so one oscillator at level 100 plays at the original level
      local f = BASE_FREQ * 2 ^ ((p - 48) / 12)
      local ph, nz = v.ph, v.nz
      local scale = nva > 0 and 1 / sqrt(nva) or 0
      local first = true
      for j = 1, #oscs do
        local o = oscs[j]
        if o.on and o.level > 0 then
          local fj = f * 2 ^ ((o.coarse + o.fine / 100) / 12)
          local inc = (o.wave == "noise") and min(1, fj * 16 / rate) or fj / rate
          ph[j], nz[j] = vaPass(o.wave, m, ph[j], inc, o.level / 100 * scale, nz[j], not first, o.table)
          first = false
        end
      end
      if first then for k = 1, m do S[k] = 0 end end
    end

    -- per-voice filter: models 1 clean 12 dB SVF, 2 clean 24 dB (two SVFs), 3 ladder 24 dB, 4 MS-20 style 12 dB
    local fmode = 0
    local a1, a2, a3, kq, G, lk, dg, dn, b1, b2, b3
    if filterOn then
      local c = cut0 + fenvAmt * fe + ktrack * (p - 48) * 12.5 / 12
      local r, dr = res0, drive0
      if mdest == "cut" then c = c + mod * 100 end
      if nroutes > 0 then c = c + dv[3] * 100; r = r + dv[4] * 100; dr = dr + dv[5] * 100 end
      c = min(100, max(0, c)); r = min(100, max(0, r)) / 100; dr = min(100, max(0, dr)) / 100
      if dr > 0 then dg, dn = 1 + dr * 7, 1 / (1 + dr * 1.2) end
      if c < 100 or ftype ~= 1 or fmodel ~= 1 then
        fmode = fmodel
        local fc = min(rate * 0.45, 40 * 2 ^ (c / 100 * 8))
        local g = tan(PI * fc / rate)
        if fmodel == 3 then
          G = g / (1 + g)
          lk = 3.9 * r
        else
          kq = fmodel == 4 and (2 - 1.96 * r) or (2 - 1.9 * r)
          a1 = 1 / (1 + g * (g + kq))
          a2 = g * a1
          a3 = g * a2
          -- 24 dB: the second stage is a plain Butterworth (resonance comes from the first)
          b1 = 1 / (1 + g * (g + 1.414))
          b2 = g * b1
          b3 = g * b2
        end
      end
    end

    for k = 1, m do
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
      if stage == 3 and sus0 <= 0 then stage = 0 end
      if stage == 0 then break end
      local s = S[k]
      if dg then s = sat(s * dg) * dn end
      if fmode == 1 or fmode == 2 or fmode == 4 then
        local v3 = s - ic2
        local v1 = a1 * ic1 + a2 * v3
        local v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        if fmode == 4 then ic1 = sat(ic1) end
        local x = s
        if ftype == 1 then s = v2 elseif ftype == 2 then s = x - kq * v1 - v2
        elseif ftype == 3 then s = v1 else s = x - kq * v1 end
        if fmode == 2 then
          v3 = s - ic4
          v1 = b1 * ic3 + b2 * v3
          v2 = ic4 + b2 * ic3 + b3 * v3
          ic3 = 2 * v1 - ic3
          ic4 = 2 * v2 - ic4
          x = s
          if ftype == 1 then s = v2 elseif ftype == 2 then s = x - 1.414 * v1 - v2
          elseif ftype == 3 then s = v1 * 1.414 else s = x - 1.414 * v1 end
        end
      elseif fmode == 3 then
        -- 4 one-pole stages with global feedback; the stages mix into HP / BP / notch
        local u = sat((s - lk * lz) * (1 + lk * 0.25))
        local t = (u - ic1) * G; local y1 = t + ic1; ic1 = y1 + t
        t = (y1 - ic2) * G; local y2 = t + ic2; ic2 = y2 + t
        t = (y2 - ic3) * G; local y3 = t + ic3; ic3 = y3 + t
        t = (y3 - ic4) * G; local y4 = t + ic4; ic4 = y4 + t
        lz = y4
        if ftype == 1 then s = y4
        elseif ftype == 2 then s = u - 4 * y1 + 6 * y2 - 4 * y3 + y4
        elseif ftype == 3 then s = 4 * (y2 - 2 * y3 + y4)
        else s = u - 2 * (y1 - y2) end
      end
      s = s * env
      local idx = base + k
      outL[idx] = outL[idx] + s * lg
      outR[idx] = outR[idx] + s * rg
      if s > peak then peak = s elseif -s > peak then peak = -s end
    end
    if ended then stage = 0 end
    if stage == 0 then break end
    k0 = k0 + m
  end

  v.env, v.stage, v.phase, v.pos = env, stage, phase, pos
  v.fb1, v.fb2 = fb1, fb2
  if ic1 ~= ic1 or ic2 ~= ic2 or ic3 ~= ic3 or ic4 ~= ic4 or lz ~= lz then ic1, ic2, ic3, ic4, lz = 0, 0, 0, 0, 0 end
  v.ic1, v.ic2, v.ic3, v.ic4, v.lz = ic1, ic2, ic3, ic4, lz
  if stage == 0 then v.active = false end
  v.level = max(v.level, peak * (v.vol / 64) * v.rgain * (v.rel or 1))
end

-- per-layer effects: a voice whose layer has effects renders into an FX unit (one per track and layer),
-- the unit runs the chain and adds the result to the track. Units keep sounding after the note (tails).
local AFX = require("afx")
local function unitFor(self, v, x)
  local units = v.units
  if not units then units = {}; v.units = units end
  local k = x.layerK or 1
  local u = units[k]
  if not u then
    u = { bl = {}, br = {}, st = {}, live = false, quiet = 0 }
    units[k] = u
  end
  if u.L ~= x.ins then u.L = x.ins; u.st = {} end
  u.voice = x
  return u
end

local function runUnit(self, u, L, R, i0, n, fresh)
  local bl, br = u.bl, u.br
  local i1 = i0 + n - 1
  if not fresh then for i = i0, i1 do bl[i] = 0; br[i] = 0 end end
  local fx = u.L.afx
  local x = u.voice
  local ctx = self.fxctx
  ctx.rate = self.rate
  ctx.bpm = self.bpm * 6 / max(1, self.speed)
  ctx.freq = BASE_FREQ * 2 ^ (((x.pitch or 48) + (x.tr or 0) - 48) / 12)
  local tail = 0.05
  -- DC blocker (about 18 Hz): pulse waves and some tables are not centred, and the feedback of
  -- reverbs, delays and choruses would pile that offset up
  local xl, xr, yl, yr = u.dxl or 0, u.dxr or 0, u.dyl or 0, u.dyr or 0
  for i = i0, i1 do
    local a, b = bl[i], br[i]
    yl = a - xl + 0.995 * yl; xl = a
    yr = b - xr + 0.995 * yr; xr = b
    bl[i], br[i] = yl, yr
  end
  if yl ~= yl or yr ~= yr then xl, xr, yl, yr = 0, 0, 0, 0 end
  u.dxl, u.dxr, u.dyl, u.dyr = xl, xr, yl, yr
  for j = 1, #fx do
    local f = fx[j]
    if f.type ~= "off" then
      local st = u.st[j]
      if not st or st.type ~= f.type then st = AFX.newState(f.type, self.rate); u.st[j] = st end
      ctx.mixMod = (x.nroutes or 0) > 0 and x.dv[15 + j] or 0
      AFX.process(f, st, bl, br, i0, n, ctx)
      tail = max(tail, AFX.tail(f))
    end
  end
  local pk = 0
  for i = i0, i1 do
    local l, r = bl[i], br[i]
    if l ~= l or r ~= r then l, r = 0, 0; u.st = {} end
    L[i] = L[i] + l
    R[i] = R[i] + r
    if l > pk then pk = l elseif -l > pk then pk = -l end
  end
  if fresh and x.active then u.quiet = 0
  elseif pk < 2e-4 then u.quiet = u.quiet + n else u.quiet = 0 end
  if x.active then u.since = 0 else u.since = (u.since or 0) + n end
  if u.quiet > tail * self.rate or u.since > (self.maxTail or 1e9) * self.rate then u.live = false; u.st = {} end
  return pk
end

-- render voice x (of channel voice v) straight to L/R, or into its FX unit
function Engine:renderOne(v, x, L, R, i0, n)
  if Song.hasAfx(x.ins) then
    local u = unitFor(self, v, x)
    if not u.fresh then
      local bl, br = u.bl, u.br
      for i = i0, i0 + n - 1 do bl[i] = 0; br[i] = 0 end
      u.fresh, u.live = true, true
    end
    self:renderVoice(x, u.bl, u.br, i0, n)
  else
    self:renderVoice(x, L, R, i0, n)
  end
end

-- render a voice and its layer voices; layer voices follow the main voice's pitch, volume and pan.
function Engine:renderAll(v, L, R, i0, n)
  local any = false
  for j = 1, v.nsub do
    local sv = v.sub[j]
    if sv.active then
      sv.pitch, sv.arpOff, sv.vibOff, sv.vol = v.pitch, v.arpOff, v.vibOff, v.vol
      sv.pan = min(1, max(0, v.pan + sv.panOff))
      sv.level = 0
    end
  end
  local units = v.units
  if units then for _, u in pairs(units) do u.fresh = false end end
  local one = self.renderOne
  do
    if v.active and v.ins then one(self, v, v, L, R, i0, n); any = true end
    for j = 1, v.nsub do
      local sv = v.sub[j]
      if sv.active then
        one(self, v, sv, L, R, i0, n)
        if sv.level > v.level then v.level = sv.level end
        any = true
      end
    end
  end
  units = v.units
  if units then
    for _, u in pairs(units) do
      if u.live and Song.hasAfx(u.L) then
        runUnit(self, u, L, R, i0, n, u.fresh)
        any = true
      else
        u.live = false
      end
    end
  end
  return any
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

-- Fill L[1..n], R[1..n] with samples in -1..1. With the native core L, R may be nil when n <= MAXN:
-- the buffer then stays in the core (Engine:toInt16, Engine:copyOut).
function Engine:mix(L, R, n)
  if not self.native then return self:mixLua(L, R, n) end
  local off = 0
  while off < n do
    local m = min(MAXN, n - off)
    self:mixC(L, R, m, off)
    off = off + m
  end
end

-- the Lua engine (used when the native core is missing)
function Engine:mixLua(L, R, n)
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

  self.clock = (self.clock or 0) + n / self.rate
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
      if self:renderAll(voices[c], CL[c], CR[c], i, chunk) then used[c] = true end
    end
    self:renderAll(voices[PREVIEW], L, R, i, chunk)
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

------------------------------------------------------------------ native core (native/dscore.c)
-- Same work as renderVoice / runUnit / the mixer above, done by ds_render_voice / ds_run_unit / ds_mixdown.
-- A layer's settings are copied into a ds_layer once per mix call (Engine:layerC); voices keep their DSP
-- state in v.c (ds_voice) and get their control values (pitch, volume, pan...) before every render.

local OSC_ID = { va = 1, wt = 2, add = 3, fm = 4, sample = 5, gran = 6, morph = 7 }
local MORPHM = { forward = 1, backward = 2, loop = 3, loopback = 4, pingpong = 5, hold = 6 }
local GWIN_ID = { smooth = 1, tri = 2, square = 3 }
local MDEST_ID = { wtpos = 1, level = 2, pan = 3, fine = 4, cut = 5, fb = 6 }
local VAW = { square = 1, pulse25 = 2, pulse12 = 3, saw = 4, tri = 5, sine = 6, noise = 7, draw = 8 }
local LFOW = { sine = 1, tri = 2, saw = 3, ramp = 4, square = 5, sh = 6, smooth = 7 }
local LFOM = { retrig = 1, free = 2, once = 3 }
local SCANM = { once = 1, loop = 2, pingpong = 3 }
local FXID = {}
for i, t in ipairs(Song.AFX_TYPES) do FXID[t] = i - 1 end

function Engine:initNative()
  local e = ffi.new("ds_eng")
  self.c = e
  e.rate = self.rate
  self.DLb, self.DRb = ffi.new("float[?]", self.dlen), ffi.new("float[?]", self.dlen)
  e.DL, e.DR, e.dlen = self.DLb, self.DRb, self.dlen
  for c = 0, NUM_CH - 1 do e.fkey[c] = -1 end
  self.mon = ffi.new("ds_mon")
  self.clp, self.crp, self.gains = {}, {}, {}
  for c = 1, NUM_CH do
    self.clp[c], self.crp[c] = ffi.cast("float*", e.CL[c - 1]), ffi.cast("float*", e.CR[c - 1])
  end
  self.outLp, self.outRp = ffi.cast("float*", e.outL), ffi.cast("float*", e.outR)
  self.lcache = setmetatable({}, { __mode = "k" })
  self.stamp, self.mixN, self.nextSync = 0, 0, 0
  -- layer settings are copied to C every syncEvery mix calls, and at once when `gen` changes (the host sets
  -- gen to its edit counter) or a layer table is new. 1 = every call (tools, tests).
  self.syncEvery, self.gen = 1, nil
end

-- copy layer L's settings into its ds_layer
function Engine:syncLayer(rec, L)
  local c = rec.c
  local osc = OSC_ID[L.osc] or 1
  c.osc = osc
  c.a, c.d, c.s, c.r = L.a or 0, L.d or 0, L.s or 100, L.r or 50
  c.mdest, c.menv = MDEST_ID[L.mdest] or 0, L.menv or 0
  c.cut, c.fenv, c.res, c.drive, c.ktrack = L.cut or 100, L.fenv or 0, L.res or 0, L.drive or 0, L.ktrack or 0
  c.ftype, c.fmodel, c.fon = FTYPE[L.ftype] or 1, FMODEL[L.fmodel] or 1, L.fon ~= false
  c.fa, c.fd, c.fs, c.fr = L.fa or 0, L.fd or 300, L.fs or 0, L.fr or 200
  c.pa, c.pd, c.ps, c.pr, c.penv = L.pa or 0, L.pd or 200, L.ps or 0, L.pr or 100, L.penv or 0
  c.ma, c.md, c.ms, c.mr = L.ma or 0, L.md or 500, L.ms or 0, L.mr or 200
  c.sweepMs, c.sweep, c.detune = L.sweepMs or 100, L.sweep or 0, L.detune or 0
  c.wtPos, c.wtScan, c.wtScanMs, c.wtScanMode = L.wtPos or 0, L.wtScan or 0, L.wtScanMs or 1000, SCANM[L.wtScanMode] or 1
  c.grPos, c.grSpray, c.grSize, c.grDens = L.grPos or 30, L.grSpray or 0, L.grSize or 80, L.grDens or 30
  c.grJit, c.grScan, c.grRev, c.grWin = L.grJit or 0, L.grScan or 0, L.grRev or 0, GWIN_ID[L.grWin] or 1
  c.morphPos, c.morphMs, c.morphMode = L.morphPos or 0, L.morphMs or 2000, MORPHM[L.morphMode] or 5
  rec.tbl = nil
  if osc == 2 then
    local tbl = Synth.getTable(L.wt or "BASIC", self.loadSample)
    local nf = min(64, tbl.n or 0)
    if nf > 0 and type(tbl[0]) == "cdata" then
      rec.tbl = tbl
      for i = 0, nf - 1 do c.frames[i] = tbl[i] end
    else nf = 0 end
    c.nf, c.additive = nf, false
  elseif osc == 3 then
    local t = Synth.additiveTable(L)
    if type(t) == "cdata" then rec.tbl = t; c.frames[0] = t; c.nf = 1 else c.nf = 0 end
    c.additive = true
  elseif osc == 4 then
    local used, ops, mx, out = Song.fmUsed(L), L.fmOps, L.fmMx, L.fmOut
    for j = 1, OPS do
      local op = ops[j]
      c.opRatio[j], c.opFine[j], c.opWave[j] = op.ratio, op.fine or 0, FMW[op.wave] or 1
      c.opA[j], c.opD[j], c.opS[j], c.opR[j] = op.a, op.d, op.s, op.r
      c.fmUsed[j], c.fmOut[j] = used[j] and true or false, out[j] or 0
      for i = 1, OPS do c.fmMx[i][j] = mx[i][j] end
    end
  elseif osc == 1 or osc == 7 then
    local oscs = L.oscs or EMPTY
    for j = 1, Song.NUM_VA do
      local o = oscs[j]
      if o then
        c.vaOn[j], c.vaWave[j] = o.on and true or false, VAW[o.wave] or 1
        c.vaLevel[j], c.vaCoarse[j], c.vaFine[j] = o.level or 0, o.coarse or 0, o.fine or 0
        if o.wave == "draw" and type(o.table) == "table" then
          -- the drawn wave as floats for the C core (kept on the layer's record so it lives as long as it)
          rec.vaTab = rec.vaTab or {}
          local t = rec.vaTab[j] or ffi.new("float[?]", Song.DRAW_N)
          rec.vaTab[j] = t
          for i = 1, Song.DRAW_N do t[i - 1] = o.table[i] or 0 end
          c.vaTab[j] = t
        else c.vaTab[j] = nil end
      else c.vaOn[j] = false end
    end
  end
  local lfos = L.lfos or EMPTY
  for k = 1, Song.NUM_LFO do
    local o = lfos[k]
    if o then
      c.lfoWave[k], c.lfoMode[k], c.lfoHz[k] = LFOW[o.wave] or 7, LFOM[o.mode] or 1, self:lfoHz(o)
      c.lfoDelay[k], c.lfoFade[k] = o.delay or 0, o.fade or 0
    end
  end
  local fx = L.afx or EMPTY
  local has, tail = false, 0.05
  for j = 1, Song.NUM_AFX do
    local f = fx[j]
    local id = f and FXID[f.type] or 0
    c.fxType[j] = id
    if id > 0 then
      has = true
      tail = max(tail, AFX.tail(f))
      c.fxMix[j] = f.mix
      local P = c.fxP[j]
      P[1], P[2], P[3], P[4] = f.p1, f.p2, f.p3, f.p4
    end
  end
  rec.hasAfx, rec.tail = has, tail
end

-- the ds_layer of layer L, up to date for this mix call
function Engine:layerC(L)
  local rec = self.lcache[L]
  if not rec then rec = { c = ffi.new("ds_layer") }; self.lcache[L] = rec end
  if rec.stamp ~= self.stamp then rec.stamp = self.stamp; self:syncLayer(rec, L) end
  return rec
end

local function resetUnitC(u)
  u.st = {}
  local uc = u.c
  for j = 1, Song.NUM_AFX do uc.st[j] = nil end
  uc.bad = 0
end

local function unitForC(self, v, x)
  local units = v.units
  if not units then units = {}; v.units = units end
  local k = x.layerK or 1
  local u = units[k]
  if not u then
    local uc = ffi.new("ds_unit")
    u = { c = uc, blp = ffi.cast("float*", uc.bl), brp = ffi.cast("float*", uc.br), st = {}, live = false, quiet = 0 }
    units[k] = u
  end
  if u.L ~= x.ins then u.L = x.ins; resetUnitC(u) end
  u.voice = x
  return u
end

local function newFxC(t, rate)
  local id = FXID[t] or 0
  local st = { type = t, c = ffi.new("ds_fx") }
  local n1, n2 = lib.ds_fx_size(id, rate, 1), lib.ds_fx_size(id, rate, 2)
  if n1 > 0 then st.b1 = ffi.new("float[?]", n1) end
  if n2 > 0 then st.b2 = ffi.new("float[?]", n2) end
  lib.ds_fx_init(st.c, id, rate, st.b1, st.b2)
  return st
end

local function runUnitC(self, u, Lp, Rp, i0, n, fresh)
  local rec = self:layerC(u.L)
  local fx = u.L.afx
  local uc, sts = u.c, u.st
  for j = 1, #fx do
    local t = fx[j].type
    if t ~= "off" then
      local st = sts[j]
      if not st or st.type ~= t then st = newFxC(t, self.rate); sts[j] = st; uc.st[j] = st.c end
    end
  end
  local x = u.voice
  local freq = BASE_FREQ * 2 ^ (((x.pitch or 48) + (x.tr or 0) - 48) / 12)
  local pk = lib.ds_run_unit(uc, rec.c, x.c, Lp, Rp, i0, n, fresh and 1 or 0, self.rate,
    self.bpm * 6 / max(1, self.speed), freq)
  if uc.bad ~= 0 then resetUnitC(u) end
  if fresh and x.active then u.quiet = 0
  elseif pk < 2e-4 then u.quiet = u.quiet + n else u.quiet = 0 end
  if x.active then u.since = 0 else u.since = (u.since or 0) + n end
  if u.quiet > rec.tail * self.rate or u.since > (self.maxTail or 1e9) * self.rate then
    u.live = false; resetUnitC(u)
  end
  return pk
end

local function renderOneC(self, v, x, Lp, Rp, i0, n)
  local L = x.ins
  local rec = self:layerC(L)
  local c = x.c
  c.pitch, c.tr, c.arpOff, c.vibOff = x.pitch, x.tr or 0, x.arpOff, x.vibOff
  c.vol, c.rel, c.rgain, c.pan = x.vol, x.rel or 1, x.rgain or 1, x.pan
  c.root, c.tune = x.root or 48, x.tune or 0
  if rec.hasAfx then
    local u = unitForC(self, v, x)
    if not u.fresh then lib.ds_unit_clear(u.c, i0, n); u.fresh, u.live = true, true end
    Lp, Rp = u.blp, u.brp
  end
  local mon = L == self.watchL and self.mon or nil
  if lib.ds_render_voice(c, rec.c, Lp, Rp, i0, n, self.master, mon, self.rate) == 0 then x.active = false end
  local pk = c.peak
  if pk > 0 then
    local lv = pk * (x.vol / 64) * (x.rgain or 1) * (x.rel or 1)
    if lv > x.level then x.level = lv end
  end
end

function Engine:renderAllC(v, Lp, Rp, i0, n)
  local any = false
  local nsub, sub = v.nsub, v.sub
  for j = 1, nsub do
    local sv = sub[j]
    if sv.active then
      sv.pitch, sv.arpOff, sv.vibOff, sv.vol = v.pitch, v.arpOff, v.vibOff, v.vol
      sv.pan = min(1, max(0, v.pan + sv.panOff))
      sv.level = 0
    end
  end
  local units = v.units
  if units then for _, u in pairs(units) do u.fresh = false end end
  if v.active and v.ins then renderOneC(self, v, v, Lp, Rp, i0, n); any = true end
  for j = 1, nsub do
    local sv = sub[j]
    if sv.active then
      renderOneC(self, v, sv, Lp, Rp, i0, n)
      if sv.level > v.level then v.level = sv.level end
      any = true
    end
  end
  units = v.units
  if units then
    for _, u in pairs(units) do
      if u.live and self:layerC(u.L).hasAfx then
        runUnitC(self, u, Lp, Rp, i0, n, u.fresh)
        any = true
      else
        u.live = false
      end
    end
  end
  return any
end

-- one mix call of at most MAXN samples into L[off+1 .. off+n], R[...]
function Engine:mixC(L, R, n, off)
  local voices = self.voices
  local e = self.c
  lib.ds_begin(e, n)
  local used = self.used
  for c = 1, NUM_CH do used[c] = false end
  for c = 1, #voices do voices[c].level = 0 end
  self.mixN = self.mixN + 1
  if self.mixN >= self.nextSync or self.gen ~= self.syncGen then
    self.stamp = self.stamp + 1
    self.syncGen, self.nextSync = self.gen, self.mixN + self.syncEvery
  end
  self.clock = (self.clock or 0) + n / self.rate
  local clp, crp = self.clp, self.crp
  local i = 0
  while i < n do
    local chunk = n - i
    if self.playing then
      if self.tickLeft <= 0 then
        self:doTick()
        self.tickLeft = self.tickLeft + self.tickLen
      end
      chunk = min(chunk, max(1, ceil(self.tickLeft)))
    end
    for c = 1, NUM_CH do
      if self:renderAllC(voices[c], clp[c], crp[c], i, chunk) then used[c] = true end
    end
    self:renderAllC(voices[PREVIEW], self.outLp, self.outRp, i, chunk)
    if self.playing then self.tickLeft = self.tickLeft - chunk end
    i = i + chunk
  end

  -- track mixer and master delay
  local tracks = self.song.tracks
  local solo = self:anySolo()
  local gains = self.gains
  for c = 1, NUM_CH do
    local k = c - 1
    e.used[k] = used[c]
    if used[c] or e.ftail[k] then
      local tr = tracks[c]
      local g = tr.vol / 64
      if self.mute[c] or (solo and not self.solo[c]) then g = 0 end
      local pan = tr.pan / 32
      e.g[k], e.gl[k], e.gr[k] = g, g * min(1, 1 - pan), g * min(1, 1 + pan)
      e.send[k], e.cut[k], e.res[k] = tr.send / 100, self.tcut[c] or tr.cut, tr.res
      gains[c] = g
    end
  end
  local m = self.song.master
  e.ddel, e.dfb, e.dwet = floor(m.delay * self.tickLen), m.fb / 100, m.wet / 100
  lib.ds_mixdown(e, n)
  for c = 1, NUM_CH do
    if e.proc[c - 1] then voices[c].level = voices[c].level * gains[c] end
  end
  if L then
    local oL, oR = self.outLp, self.outRp
    for k = 0, n - 1 do L[off + k + 1] = oL[k]; R[off + k + 1] = oR[k] end
  end
end

-- native core: the last mixed buffer (at most MAXN samples) into L[1..n], R[1..n]
function Engine:copyOut(L, R, n)
  local oL, oR = self.outLp, self.outRp
  for k = 0, min(n, MAXN) - 1 do L[k + 1] = oL[k]; R[k + 1] = oR[k] end
end

-- native core: the last mixed buffer as interleaved 16-bit samples into p (an int16_t pointer)
function Engine:toInt16(p, n)
  lib.ds_to_int16(self.c, p, min(n, MAXN))
end

return Engine
