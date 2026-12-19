-- modimport.lua : open tracker modules from other trackers as DraconSynth songs.
--
--   .mod  ProTracker / NoiseTracker / SoundTracker / FastTracker 6-8CHN / xxCH (also MilkyTracker, OpenMPT)
--   .s3m  Scream Tracker 3
--   .xm   FastTracker 2 / MilkyTracker / OpenMPT / Renoise XM export
--   .it   Impulse Tracker / Schism Tracker / OpenMPT (.mptm files are IT inside and load too)
--
-- Every reader turns its file into one neutral form (see "the neutral module" below), and Import.convert turns
-- that into a song. A new format only needs a reader: add it to Import.FORMATS.
--
-- What carries over: notes, instruments (samples with loop points, ping-pong loops unrolled), volumes, panning,
-- speed/tempo, the order list and the common effects. XM/IT instruments with several samples become instrument
-- layers with key ranges. Volume envelopes become attack/decay/sustain/release. More than 16 channels: the 16
-- busiest are kept. Effects DraconSynth does not have are left out; the import report lists what was dropped.
local Song = require("song")

local Import = {}
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local byte, sub, char = string.byte, string.sub, string.char

------------------------------------------------------------------ byte reading

local function reader(data)
  local R = { data = data, len = #data }
  function R.u8(p) return byte(data, p + 1) or 0 end
  function R.s8(p) local v = byte(data, p + 1) or 0; return v >= 128 and v - 256 or v end
  function R.u16(p) local a, b = byte(data, p + 1, p + 2); return (a or 0) + (b or 0) * 256 end
  function R.u16be(p) local a, b = byte(data, p + 1, p + 2); return (a or 0) * 256 + (b or 0) end
  function R.u32(p)
    local a, b, c, d = byte(data, p + 1, p + 4)
    return (a or 0) + (b or 0) * 256 + (c or 0) * 65536 + (d or 0) * 16777216
  end
  function R.str(p, n)
    local s = sub(data, p + 1, p + n):gsub("%z.*", "")
    return (s:gsub("[^%g ]", " "):gsub("%s+$", ""))
  end
  return R
end

-- PCM -> array of floats (1-based)
local function pcm8(R, p, n, unsigned)
  local out = {}
  for i = 1, n do
    local v = byte(R.data, p + i) or 0
    if unsigned then v = v - 128 elseif v >= 128 then v = v - 256 end
    out[i] = v / 128
  end
  return out
end
local function pcm16(R, p, n, unsigned)
  local out, data = {}, R.data
  for i = 1, n do
    local a, b = byte(data, p + 2 * i - 1, p + 2 * i)
    local v = (a or 0) + (b or 0) * 256
    if unsigned then v = v - 32768 elseif v >= 32768 then v = v - 65536 end
    out[i] = v / 32768
  end
  return out
end
-- XM delta-coded samples
local function delta8(R, p, n)
  local out, acc = {}, 0
  for i = 1, n do
    acc = (acc + (byte(R.data, p + i) or 0)) % 256
    out[i] = (acc >= 128 and acc - 256 or acc) / 128
  end
  return out
end
local function delta16(R, p, n)
  local out, acc, data = {}, 0, R.data
  for i = 1, n do
    local a, b = byte(data, p + 2 * i - 1, p + 2 * i)
    acc = (acc + (a or 0) + (b or 0) * 256) % 65536
    out[i] = (acc >= 32768 and acc - 65536 or acc) / 32768
  end
  return out
end

-- IT 2.14 / 2.15 compressed samples (bit stream, blocks of 0x8000 bytes of output)
local function itDecompress(R, p, n, is16, it215)
  local out = {}
  local data = R.data
  local pos = p
  local done = 0
  local blockLen = is16 and 0x4000 or 0x8000
  local maxW = is16 and 17 or 9
  local bits = is16 and 16 or 8
  local full = 2 ^ bits
  while done < n and pos + 2 <= R.len do
    local clen = R.u16(pos)
    pos = pos + 2
    local bp, bitbuf, bitcnt = pos, 0, 0
    local endp = pos + clen
    local function readbits(k)
      while bitcnt < k do
        bitbuf = bitbuf + (byte(data, bp + 1) or 0) * 2 ^ bitcnt
        bp = bp + 1
        bitcnt = bitcnt + 8
      end
      local v = bitbuf % 2 ^ k
      bitbuf = floor(bitbuf / 2 ^ k)
      bitcnt = bitcnt - k
      return v
    end
    local width = maxW
    local d1, d2 = 0, 0
    local count = min(blockLen, n - done)
    local i = 0
    while i < count do
      if bp > endp + 4 then break end
      local value = readbits(width)
      local changed = false
      if width < 7 then
        if value == 2 ^ (width - 1) then
          local nw = readbits(is16 and 4 or 3) + 1
          width = (nw < width) and nw or nw + 1
          changed = true
        end
      elseif width < maxW then
        local border = (is16 and floor(0xFFFF / 2 ^ (17 - width)) - 8) or (floor(0xFF / 2 ^ (9 - width)) - 4)
        if value > border and value <= border + (is16 and 16 or 8) then
          local nw = value - border
          width = (nw < width) and nw or nw + 1
          changed = true
        end
      elseif width == maxW then
        if value >= full then
          width = (value + 1) % 256
          changed = true
        end
      else
        break
      end
      if not changed then
        -- sign-extend a width-bit value to `bits` bits
        local v
        if width < bits then
          v = value % 2 ^ width
          if v >= 2 ^ (width - 1) then v = v - 2 ^ width end
        else
          v = value % full
          if v >= full / 2 then v = v - full end
        end
        d1 = (d1 + v) % full
        if d1 >= full / 2 then d1 = d1 - full end
        d2 = (d2 + d1) % full
        if d2 >= full / 2 then d2 = d2 - full end
        local s = it215 and d2 or d1
        i = i + 1
        out[done + i] = s / (full / 2)
      end
    end
    done = done + count
    pos = endp
  end
  for k = #out + 1, n do out[k] = 0 end
  return out
end
Import.itDecompress = itDecompress

------------------------------------------------------------------ the neutral module
--[[
  mod = {
    format = "MOD", name, channels, speed, tempo,
    orders = { pattern index (0-based) or "skip" ... },
    patterns[p] (0-based) = { rows = n, [row 0-based] = { [ch 1-based] = cell } },
      cell = { note = 0..119 (C-0 = 0, the sample's reference pitch is C-4 = 48) | "off" | nil,
               ins, vol (0..64), fx = ST3 letter ("A".."Z") or nil, fxp (0..255), vfx/vfxp (volume column effect) }
    instruments[i] (1-based) = { name, zones = { { sample = s, keyLo, keyHi, transpose } }, env = {...} or nil, fadeMs }
    samples[s] = { name, data, rate, loopStart, loopEnd (0-based, end exclusive), pingpong, vol, pan (-32..32), root }
    pan[ch] = -32..32
    linear = true when pitch slides are in 1/16 semitones (XM/IT linear)
  }
]]

------------------------------------------------------------------ MOD

local MOD_TAGS = { ["M.K."] = 4, ["M!K!"] = 4, ["M&K!"] = 4, ["FLT4"] = 4, ["4CHN"] = 4, ["6CHN"] = 6, ["8CHN"] = 8,
  ["CD81"] = 8, ["OKTA"] = 8, ["OCTA"] = 8, ["FLT8"] = 8, ["N.T."] = 4 }

local function readMOD(R)
  local tag = R.str(1080, 4)
  local chans = MOD_TAGS[tag]
  if not chans then
    local n = tag:match("^(%d%d)CH$") or tag:match("^(%d%d)CN$")
    if n then chans = tonumber(n) end
    local t = tag:match("^TDZ(%d)$")
    if t then chans = tonumber(t) end
  end
  local nsmp, ordPos, patPos = 31, 950, 1084
  if not chans then
    -- 15-sample Soundtracker module (no tag): check it looks like one
    nsmp, ordPos, patPos, chans = 15, 470, 600, 4
    local len = R.u8(470)
    if R.len < 600 + 1024 or len < 1 or len > 128 then return nil, "not a tracker module" end
    for i = 0, 14 do
      if R.u8(20 + i * 30 + 25) > 64 then return nil, "not a tracker module" end
    end
    for i = 0, 127 do if R.u8(472 + i) > 63 then return nil, "not a tracker module" end end
  end
  local m = { format = nsmp == 15 and "SoundTracker" or "MOD", name = R.str(0, 20), channels = chans,
    speed = 6, tempo = 125, orders = {}, patterns = {}, instruments = {}, samples = {}, pan = {}, linear = false }
  local smp = {}
  for i = 1, nsmp do
    local p = 20 + (i - 1) * 30
    local ft = R.u8(p + 24) % 16
    if ft >= 8 then ft = ft - 16 end
    smp[i] = { name = R.str(p, 22), len = R.u16be(p + 22) * 2, ft = ft, vol = min(64, R.u8(p + 25)),
      ls = R.u16be(p + 26) * 2, ll = R.u16be(p + 28) * 2 }
  end
  local songLen = R.u8(ordPos)
  local maxPat = 0
  for i = 0, 127 do
    local p = R.u8(ordPos + 2 + i)
    if i < songLen then m.orders[#m.orders + 1] = p end
    if p > maxPat and p < 128 then maxPat = p end
  end
  local rowBytes = chans * 4
  for pi = 0, maxPat do
    local base = patPos + pi * 64 * rowBytes
    local pat = { rows = 64 }
    for r = 0, 63 do
      local row = {}
      for c = 1, chans do
        local q = base + r * rowBytes + (c - 1) * 4
        local b0, b1, b2, b3 = R.u8(q), R.u8(q + 1), R.u8(q + 2), R.u8(q + 3)
        local ins = floor(b0 / 16) * 16 + floor(b2 / 16)
        local period = (b0 % 16) * 256 + b1
        local e, prm = b2 % 16, b3
        local cell = {}
        if period > 0 then cell.note = floor(12 * math.log(428 / period) / math.log(2) + 48.5) end
        if ins > 0 then cell.ins = ins end
        -- ProTracker effect -> ST3 letter
        if e == 0 then if prm > 0 then cell.fx, cell.fxp = "J", prm end
        elseif e == 1 then cell.fx, cell.fxp = "F", prm
        elseif e == 2 then cell.fx, cell.fxp = "E", prm
        elseif e == 3 then cell.fx, cell.fxp = "G", prm
        elseif e == 4 then cell.fx, cell.fxp = "H", prm
        elseif e == 5 then cell.fx, cell.fxp = "L", prm
        elseif e == 6 then cell.fx, cell.fxp = "K", prm
        elseif e == 7 then cell.fx, cell.fxp = "R", prm
        elseif e == 8 then cell.fx, cell.fxp = "X", prm
        elseif e == 9 then cell.fx, cell.fxp = "O", prm
        elseif e == 10 then cell.fx, cell.fxp = "D", prm
        elseif e == 11 then cell.fx, cell.fxp = "B", prm
        elseif e == 12 then cell.vol = min(64, prm)
        elseif e == 13 then cell.fx, cell.fxp = "C", prm                    -- row is BCD, like ST3
        elseif e == 14 then
          local x, y = floor(prm / 16), prm % 16
          if x == 1 then cell.fx, cell.fxp = "F", 0xF0 + y
          elseif x == 2 then cell.fx, cell.fxp = "E", 0xF0 + y
          elseif x == 9 then cell.fx, cell.fxp = "Q", y
          elseif x == 10 then cell.fx, cell.fxp = "D", y * 16 + 15
          elseif x == 11 then cell.fx, cell.fxp = "D", 0xF0 + y
          elseif x == 8 then cell.fx, cell.fxp = "X", y * 17
          else cell.fx, cell.fxp = "S", x * 16 + y end
        elseif e == 15 then
          if prm >= 32 then cell.fx, cell.fxp = "T", prm elseif prm > 0 then cell.fx, cell.fxp = "A", prm end
        end
        row[c] = cell
      end
      pat[r] = row
    end
    m.patterns[pi] = pat
  end
  -- sample data follows the patterns
  local p = patPos + (maxPat + 1) * 64 * rowBytes
  for i = 1, nsmp do
    local s = smp[i]
    local n = max(0, min(s.len, R.len - p))
    local sd = { name = s.name, data = pcm8(R, p, n), rate = 8363 * 2 ^ (s.ft / 96), vol = s.vol, pan = 0, root = 48 }
    if s.ll > 2 then sd.loopStart, sd.loopEnd = s.ls, min(n, s.ls + s.ll) end
    if nsmp == 15 and sd.loopStart then
      -- SoundTracker stores the loop start in bytes
      sd.loopStart = floor(s.ls / 2); sd.loopEnd = min(n, sd.loopStart + s.ll)
    end
    m.samples[i] = sd
    m.instruments[i] = { name = s.name, zones = (n > 0) and { { sample = i, keyLo = 0, keyHi = 119, transpose = 0 } } or {} }
    p = p + s.len
  end
  -- Amiga panning: L R R L
  for c = 1, chans do
    local k = (c - 1) % 4
    m.pan[c] = (k == 0 or k == 3) and -20 or 20
  end
  return m
end

------------------------------------------------------------------ S3M

local function readS3M(R)
  if R.str(44, 4) ~= "SCRM" then return nil, "not an S3M file" end
  local ordNum, insNum, patNum = R.u16(32), R.u16(34), R.u16(36)
  local ffi = R.u16(42)
  local m = { format = "S3M", name = R.str(0, 28), speed = R.u8(49), tempo = R.u8(50), orders = {}, patterns = {},
    instruments = {}, samples = {}, pan = {}, linear = false }
  if m.speed == 0 then m.speed = 6 end
  if m.tempo < 32 then m.tempo = 125 end
  local stereo = R.u8(51) >= 128
  -- channels: settings < 16 are PCM channels (0-7 left, 8-15 right)
  local chanMap, chans = {}, 0
  for c = 0, 31 do
    local v = R.u8(64 + c)
    if v < 16 then
      chans = chans + 1
      chanMap[c] = chans
      m.pan[chans] = stereo and (v < 8 and -16 or 16) or 0
    end
  end
  m.channels = chans
  for i = 0, ordNum - 1 do
    local o = R.u8(96 + i)
    if o == 255 then break elseif o == 254 then m.orders[#m.orders + 1] = "skip" else m.orders[#m.orders + 1] = o end
  end
  local pp = 96 + ordNum
  local insPara, patPara = {}, {}
  for i = 1, insNum do insPara[i] = R.u16(pp + (i - 1) * 2) * 16 end
  for i = 1, patNum do patPara[i] = R.u16(pp + insNum * 2 + (i - 1) * 2) * 16 end
  if R.u8(53) == 252 then
    local tp = pp + insNum * 2 + patNum * 2
    for c = 0, 31 do
      local v = R.u8(tp + c)
      if chanMap[c] and floor(v / 32) % 2 == 1 then m.pan[chanMap[c]] = floor(((v % 16) - 7.5) * 32 / 7.5) end
    end
  end
  for i = 1, insNum do
    local p = insPara[i]
    local typ = R.u8(p)
    local name = R.str(p + 48, 28)
    local sd = nil
    if typ == 1 and R.str(p + 76, 4) == "SCRS" then
      local mem = (R.u8(p + 13) * 65536 + R.u16(p + 14)) * 16
      local len, ls, le = R.u32(p + 16), R.u32(p + 20), R.u32(p + 24)
      local flags = R.u8(p + 31)
      local is16 = flags % 8 >= 4
      local c2 = R.u32(p + 32)
      len = min(len, floor((R.len - mem) / (is16 and 2 or 1)))
      if len > 0 then
        local unsigned = ffi == 2
        sd = { name = name, data = is16 and pcm16(R, mem, len, unsigned) or pcm8(R, mem, len, unsigned),
          rate = c2 > 0 and c2 or 8363, vol = min(64, R.u8(p + 28)), pan = 0, root = 48 }
        if flags % 2 == 1 and le > ls then sd.loopStart, sd.loopEnd = ls, min(le, len) end
      end
    end
    m.samples[i] = sd
    m.instruments[i] = { name = name, zones = sd and { { sample = i, keyLo = 0, keyHi = 119, transpose = 0 } } or {} }
  end
  for pi = 1, patNum do
    local p = patPara[pi]
    local pat = { rows = 64 }
    for r = 0, 63 do pat[r] = {} end
    if p > 0 then
      local q, r = p + 2, 0
      local stop = p + 2 + R.u16(p)
      while r < 64 and q < stop do
        local what = R.u8(q); q = q + 1
        if what == 0 then r = r + 1
        else
          local cell = {}
          local ch = chanMap[what % 32]
          if what % 64 >= 32 then
            local n, ins = R.u8(q), R.u8(q + 1); q = q + 2
            if n == 254 then cell.note = "off" elseif n < 254 then cell.note = floor(n / 16) * 12 + n % 16 end
            if ins > 0 then cell.ins = ins end
          end
          if what % 128 >= 64 then cell.vol = min(64, R.u8(q)); q = q + 1 end
          if what >= 128 then
            local cmd, info = R.u8(q), R.u8(q + 1); q = q + 2
            if cmd >= 1 and cmd <= 26 then cell.fx, cell.fxp = char(64 + cmd), info end
          end
          if ch then pat[r][ch] = cell end
        end
      end
    end
    m.patterns[pi - 1] = pat
  end
  return m
end

------------------------------------------------------------------ XM

-- volume envelope (points of { tick, 0..64 }) -> attack / decay / sustain / release in ms
local function envToADSR(pts, susIdx, fadeTicks, tickMs)
  local adsr = { a = 0, d = 0, s = 100, r = 50 }
  if pts and #pts >= 2 then
    local peak = 1
    for i = 2, #pts do if pts[i][2] > pts[peak][2] then peak = i end end
    adsr.a = floor(pts[peak][1] * tickMs)
    local si = susIdx or #pts
    si = max(peak, min(#pts, si))
    adsr.d = floor(max(0, pts[si][1] - pts[peak][1]) * tickMs)
    adsr.s = floor(pts[si][2] / 64 * 100 + 0.5)
    if susIdx and susIdx < #pts then
      adsr.r = floor(max(0, pts[#pts][1] - pts[si][1]) * tickMs)
    end
  end
  if fadeTicks then adsr.r = max(adsr.r, floor(fadeTicks * tickMs)) end
  adsr.a, adsr.d, adsr.r = min(5000, adsr.a), min(5000, adsr.d), min(5000, max(5, adsr.r))
  return adsr
end

-- note -> sample table (indexed 0..n-1) -> key-range zones
local function zonesFromMap(map, n, sampleBase, transposeOf)
  local zones = {}
  local cur = nil
  for k = 0, n - 1 do
    local s = map[k]
    local tr = transposeOf and transposeOf(k) or 0
    if s and s > 0 then
      if cur and cur.sample == sampleBase + s and cur.transpose == tr and cur.keyHi == k - 1 then
        cur.keyHi = k
      else
        cur = { sample = sampleBase + s, keyLo = k, keyHi = k, transpose = tr }
        zones[#zones + 1] = cur
      end
    else
      cur = nil
    end
  end
  return zones
end

local function readXM(R)
  if R.str(0, 17) ~= "Extended Module:" and R.str(0, 17) ~= "Extended Module: " then return nil, "not an XM file" end
  local hs = R.u32(60)
  local songLen, chans, patNum, insNum = R.u16(64), R.u16(68), R.u16(70), R.u16(72)
  local m = { format = "XM", name = R.str(17, 20), channels = chans, speed = R.u16(76), tempo = R.u16(78),
    orders = {}, patterns = {}, instruments = {}, samples = {}, pan = {}, linear = R.u16(74) % 2 == 1 }
  if m.speed == 0 then m.speed = 6 end
  if m.tempo < 32 then m.tempo = 125 end
  for c = 1, chans do m.pan[c] = 0 end
  for i = 0, songLen - 1 do m.orders[#m.orders + 1] = R.u8(80 + i) end
  local p = 60 + hs
  for pi = 0, patNum - 1 do
    local phl = R.u32(p)
    local rows = R.u16(p + 5)
    local psize = R.u16(p + 7)
    local q = p + phl
    local pat = { rows = rows }
    for r = 0, rows - 1 do
      local row = {}
      for c = 1, chans do
        local cell = {}
        if psize > 0 then
          local b = R.u8(q); q = q + 1
          local note, ins, vol, eff, prm
          if b >= 128 then
            if b % 2 == 1 then note = R.u8(q); q = q + 1 end
            if floor(b / 2) % 2 == 1 then ins = R.u8(q); q = q + 1 end
            if floor(b / 4) % 2 == 1 then vol = R.u8(q); q = q + 1 end
            if floor(b / 8) % 2 == 1 then eff = R.u8(q); q = q + 1 end
            if floor(b / 16) % 2 == 1 then prm = R.u8(q); q = q + 1 end
          else
            note, ins, vol, eff, prm = b, R.u8(q), R.u8(q + 1), R.u8(q + 2), R.u8(q + 3); q = q + 4
          end
          if note and note > 0 then
            if note == 97 then cell.note = "off" elseif note <= 96 then cell.note = note - 1 end
          end
          if ins and ins > 0 then cell.ins = ins end
          if vol and vol >= 0x10 then
            if vol <= 0x50 then cell.vol = vol - 0x10
            else
              local hi, lo = floor(vol / 16), vol % 16
              if hi == 6 then cell.vfx, cell.vfxp = "D", lo
              elseif hi == 7 then cell.vfx, cell.vfxp = "D", lo * 16
              elseif hi == 0xB then cell.vfx, cell.vfxp = "H", lo
              elseif hi == 0xC then cell.vfx, cell.vfxp = "X", lo * 17
              elseif hi == 0xF then cell.vfx, cell.vfxp = "G", lo * 16 end
            end
          end
          eff, prm = eff or 0, prm or 0
          if eff > 0 or prm > 0 then
            local x, y = floor(prm / 16), prm % 16
            if eff == 0 then cell.fx, cell.fxp = "J", prm
            elseif eff == 1 then cell.fx, cell.fxp = "F", prm
            elseif eff == 2 then cell.fx, cell.fxp = "E", prm
            elseif eff == 3 then cell.fx, cell.fxp = "G", prm
            elseif eff == 4 then cell.fx, cell.fxp = "H", prm
            elseif eff == 5 then cell.fx, cell.fxp = "L", prm
            elseif eff == 6 then cell.fx, cell.fxp = "K", prm
            elseif eff == 8 then cell.fx, cell.fxp = "X", prm
            elseif eff == 9 then cell.fx, cell.fxp = "O", prm
            elseif eff == 10 then cell.fx, cell.fxp = "D", prm
            elseif eff == 11 then cell.fx, cell.fxp = "B", prm
            elseif eff == 12 then cell.vol = min(64, prm)
            elseif eff == 13 then cell.fx, cell.fxp = "C", prm
            elseif eff == 14 then
              if x == 1 then cell.fx, cell.fxp = "F", 0xF0 + y
              elseif x == 2 then cell.fx, cell.fxp = "E", 0xF0 + y
              elseif x == 9 then cell.fx, cell.fxp = "Q", y
              elseif x == 10 then cell.fx, cell.fxp = "D", y * 16 + 15
              elseif x == 11 then cell.fx, cell.fxp = "D", 0xF0 + y
              else cell.fx, cell.fxp = "S", x * 16 + y end
            elseif eff == 15 then
              if prm >= 32 then cell.fx, cell.fxp = "T", prm elseif prm > 0 then cell.fx, cell.fxp = "A", prm end
            elseif eff == 20 then cell.fx, cell.fxp = "S", 0xC0 + min(15, prm)      -- Kxx key off -> note cut
            elseif eff == 27 then cell.fx, cell.fxp = "Q", prm                       -- Rxy multi retrig
            end
          end
        end
        row[c] = cell
      end
      pat[r] = row
    end
    m.patterns[pi] = pat
    p = p + phl + psize
  end
  -- instruments and their samples
  local tickMs = 2500 / m.tempo
  for i = 1, insNum do
    if p + 29 > R.len then break end
    local ihs = R.u32(p)
    local name = R.str(p + 4, 22)
    local ns = R.u16(p + 27)
    local ins = { name = name, zones = {} }
    m.instruments[i] = ins
    if ns == 0 then
      p = p + ihs
    else
      local shs = R.u32(p + 29)
      local map = {}
      for k = 0, 95 do map[k] = R.u8(p + 33 + k) + 1 end
      local npts, sus, vtype, fade = R.u8(p + 225), R.u8(p + 227), R.u8(p + 233), R.u16(p + 239)
      local pts = nil
      if vtype % 2 == 1 and npts >= 2 then
        pts = {}
        for k = 0, min(12, npts) - 1 do pts[#pts + 1] = { R.u16(p + 129 + k * 4), R.u16(p + 131 + k * 4) } end
      end
      local adsr = envToADSR(pts, (vtype % 4 >= 2) and (sus + 1) or nil, fade > 0 and 65536 / fade or nil, tickMs)
      if not pts and fade == 0 then adsr.r = 5 end     -- no envelope: key off cuts the note
      ins.env = adsr
      local base = #m.samples
      local sh = p + ihs
      local hdrs = {}
      for k = 1, ns do
        local q = sh + (k - 1) * shs
        hdrs[k] = { len = R.u32(q), ls = R.u32(q + 4), ll = R.u32(q + 8), vol = min(64, R.u8(q + 12)),
          ft = R.s8(q + 13), typ = R.u8(q + 14), pan = R.u8(q + 15), rel = R.s8(q + 16), name = R.str(q + 18, 22) }
      end
      local dp = sh + ns * shs
      for k = 1, ns do
        local h = hdrs[k]
        local is16 = floor(h.typ / 16) % 2 == 1
        local n = is16 and floor(h.len / 2) or h.len
        n = max(0, min(n, floor((R.len - dp) / (is16 and 2 or 1))))
        local sd = { name = h.name ~= "" and h.name or name, data = is16 and delta16(R, dp, n) or delta8(R, dp, n),
          rate = 8363 * 2 ^ (h.ft / 128 / 12), vol = h.vol, pan = floor((h.pan - 128) / 4), root = 48 - h.rel }
        local lt = h.typ % 4
        if lt > 0 and h.ll > 0 then
          local d = is16 and 2 or 1
          sd.loopStart, sd.loopEnd = floor(h.ls / d), min(n, floor((h.ls + h.ll) / d))
          sd.pingpong = lt == 2
        end
        m.samples[base + k] = sd
        dp = dp + h.len
      end
      ins.zones = zonesFromMap(map, 96, base)
      p = dp
    end
  end
  return m
end

------------------------------------------------------------------ IT

local function readIT(R)
  if R.str(0, 4) ~= "IMPM" then return nil, "not an IT file" end
  local ordNum, insNum, smpNum, patNum = R.u16(32), R.u16(34), R.u16(36), R.u16(38)
  local cmwt, flags = R.u16(42), R.u16(44)
  local useIns = floor(flags / 4) % 2 == 1
  local m = { format = "IT", name = R.str(4, 26), speed = R.u8(50), tempo = R.u8(51), orders = {}, patterns = {},
    instruments = {}, samples = {}, pan = {}, linear = floor(flags / 8) % 2 == 1, channels = 64 }
  if m.speed == 0 then m.speed = 6 end
  if m.tempo < 32 then m.tempo = 125 end
  for c = 1, 64 do
    local v = R.u8(64 + c - 1)
    m.pan[c] = (v <= 64) and floor((v - 32)) or 0
  end
  for i = 0, ordNum - 1 do
    local o = R.u8(192 + i)
    if o == 255 then break elseif o == 254 then m.orders[#m.orders + 1] = "skip" else m.orders[#m.orders + 1] = o end
  end
  local op = 192 + ordNum
  local insOff, smpOff, patOff = {}, {}, {}
  for i = 1, insNum do insOff[i] = R.u32(op + (i - 1) * 4) end
  for i = 1, smpNum do smpOff[i] = R.u32(op + insNum * 4 + (i - 1) * 4) end
  for i = 1, patNum do patOff[i] = R.u32(op + insNum * 4 + smpNum * 4 + (i - 1) * 4) end
  -- samples
  for i = 1, smpNum do
    local p = smpOff[i]
    local sd = nil
    if p > 0 and R.str(p, 4) == "IMPS" then
      local fl, vol = R.u8(p + 18), R.u8(p + 19)
      local cvt = R.u8(p + 46)
      local len, lb, le, c5 = R.u32(p + 48), R.u32(p + 52), R.u32(p + 56), R.u32(p + 60)
      local slb, sle = R.u32(p + 64), R.u32(p + 68)
      local ptr = R.u32(p + 72)
      local dfp = R.u8(p + 47)
      local name = R.str(p + 20, 26)
      if fl % 2 == 1 and len > 0 then
        local is16 = floor(fl / 2) % 2 == 1
        local compressed = floor(fl / 8) % 2 == 1
        local data
        if compressed then
          data = itDecompress(R, ptr, len, is16, floor(cvt / 4) % 2 == 1)
        else
          local unsigned = cvt % 2 == 0
          local n = min(len, floor((R.len - ptr) / (is16 and 2 or 1)))
          data = is16 and pcm16(R, ptr, n, unsigned) or pcm8(R, ptr, n, unsigned)
          len = n
        end
        sd = { name = name, data = data, rate = c5 > 0 and c5 or 8363, vol = min(64, vol), root = 60 - 12,
          pan = dfp >= 128 and floor((dfp - 128 - 32)) or 0 }
        local loopOn, ppong = floor(fl / 16) % 2 == 1, floor(fl / 64) % 2 == 1
        local susOn, susPP = floor(fl / 32) % 2 == 1, floor(fl / 128) % 2 == 1
        if susOn and sle > slb then
          loopOn, lb, le, ppong = true, slb, sle, susPP
        end
        if loopOn and le > lb then sd.loopStart, sd.loopEnd, sd.pingpong = lb, min(le, len), ppong end
      end
    end
    m.samples[i] = sd
  end
  -- instruments (or samples used directly)
  if useIns then
    local tickMs = 2500 / m.tempo
    for i = 1, insNum do
      local p = insOff[i]
      local ins = { name = "", zones = {} }
      if p > 0 and R.str(p, 4) == "IMPI" then
        ins.name = R.str(p + 32, 26)
        local map, notes = {}, {}
        for k = 0, 119 do
          notes[k] = R.u8(p + 64 + k * 2)
          map[k] = R.u8(p + 65 + k * 2)
        end
        ins.zones = zonesFromMap(map, 120, 0, function(k) return (notes[k] or k) - k end)
        -- IT C-5 is DraconSynth C-4: shift the key ranges like the notes
        for _, z in ipairs(ins.zones) do z.keyLo, z.keyHi = max(0, z.keyLo - 12), z.keyHi - 12 end
        for zi = #ins.zones, 1, -1 do if ins.zones[zi].keyHi < 0 then table.remove(ins.zones, zi) end end
        if cmwt >= 0x200 then
          local fade = R.u16(p + 20)
          local ef, en, slb = R.u8(p + 304), R.u8(p + 305), R.u8(p + 308)
          local pts = nil
          if ef % 2 == 1 and en >= 2 then
            pts = {}
            for k = 0, min(25, en) - 1 do pts[#pts + 1] = { R.u16(p + 307 + 3 + k * 3 + 1), R.u8(p + 307 + 3 + k * 3) } end
          end
          ins.env = envToADSR(pts, floor(ef / 4) % 2 == 1 and (slb + 1) or nil, fade > 0 and 1024 / fade or nil, tickMs)
        else
          local fade = R.u16(p + 24)
          ins.env = envToADSR(nil, nil, fade > 0 and 512 / fade or nil, tickMs)
        end
      end
      m.instruments[i] = ins
    end
  else
    for i = 1, smpNum do
      local sd = m.samples[i]
      m.instruments[i] = { name = sd and sd.name or "", zones = sd and { { sample = i, keyLo = 0, keyHi = 119, transpose = 0 } } or {} }
    end
  end
  -- patterns
  local used = 0
  for pi = 1, patNum do
    local p = patOff[pi]
    local pat = { rows = 64 }
    if p > 0 then
      local plen, rows = R.u16(p), R.u16(p + 2)
      pat.rows = rows
      for r = 0, rows - 1 do pat[r] = {} end
      local q, r, stop = p + 8, 0, p + 8 + plen
      local lastMask, lastNote, lastIns, lastVol, lastCmd, lastPrm = {}, {}, {}, {}, {}, {}
      while r < rows and q < stop do
        local cv = R.u8(q); q = q + 1
        if cv == 0 then r = r + 1
        else
          local ch = (cv - 1) % 64 + 1
          local mask
          if cv >= 128 then mask = R.u8(q); q = q + 1; lastMask[ch] = mask else mask = lastMask[ch] or 0 end
          local cell = {}
          local function setNote(n)
            if n == 255 or (n >= 120 and n < 254) then cell.note = "off"
            elseif n == 254 then cell.note = "off"; cell.cut = true
            elseif n <= 119 then cell.note = n - 12 end
          end
          local function setVol(v)
            if v <= 64 then cell.vol = v
            elseif v >= 128 and v <= 192 then cell.vfx, cell.vfxp = "X", min(255, (v - 128) * 4)
            elseif v >= 85 and v <= 94 then cell.vfx, cell.vfxp = "D", (v - 85) * 16
            elseif v >= 95 and v <= 104 then cell.vfx, cell.vfxp = "D", v - 95
            elseif v >= 105 and v <= 114 then cell.vfx, cell.vfxp = "E", (v - 105) * 4
            elseif v >= 115 and v <= 124 then cell.vfx, cell.vfxp = "F", (v - 115) * 4
            elseif v >= 193 and v <= 202 then
              cell.vfx, cell.vfxp = "G", ({ 0, 1, 4, 8, 16, 32, 64, 96, 128, 255 })[v - 192]
            elseif v >= 203 and v <= 212 then cell.vfx, cell.vfxp = "H", v - 203 end
          end
          local function setCmd(c, prm) if c >= 1 and c <= 26 then cell.fx, cell.fxp = char(64 + c), prm end end
          if mask % 2 == 1 then local n = R.u8(q); q = q + 1; lastNote[ch] = n; setNote(n) end
          if floor(mask / 2) % 2 == 1 then local n = R.u8(q); q = q + 1; lastIns[ch] = n; if n > 0 then cell.ins = n end end
          if floor(mask / 4) % 2 == 1 then local v = R.u8(q); q = q + 1; lastVol[ch] = v; setVol(v) end
          if floor(mask / 8) % 2 == 1 then
            local c, prm = R.u8(q), R.u8(q + 1); q = q + 2
            lastCmd[ch], lastPrm[ch] = c, prm
            setCmd(c, prm)
          end
          if floor(mask / 16) % 2 == 1 and lastNote[ch] then setNote(lastNote[ch]) end
          if floor(mask / 32) % 2 == 1 and lastIns[ch] and lastIns[ch] > 0 then cell.ins = lastIns[ch] end
          if floor(mask / 64) % 2 == 1 and lastVol[ch] then setVol(lastVol[ch]) end
          if floor(mask / 128) % 2 == 1 and lastCmd[ch] then setCmd(lastCmd[ch], lastPrm[ch]) end
          if cell.fx == "C" then cell.fxp = floor(cell.fxp / 10) * 16 + cell.fxp % 10 end   -- IT break row is hex
          pat[r][ch] = cell
          if ch > used then used = ch end
        end
      end
    else
      for r = 0, 63 do pat[r] = {} end
    end
    m.patterns[pi - 1] = pat
  end
  m.channels = max(1, used)
  return m
end

------------------------------------------------------------------ formats

Import.FORMATS = {
  mod = readMOD, s3m = readS3M, xm = readXM, it = readIT, mptm = readIT,
  -- other ProTracker-family extensions
  nst = readMOD, m15 = readMOD, stk = readMOD,
}
Import.EXT = {}
for k in pairs(Import.FORMATS) do Import.EXT[k] = true end

-- pick the reader from the file contents first (renamed files still load), then from the extension
function Import.detect(data, ext)
  if sub(data, 1, 17) == "Extended Module: " or sub(data, 1, 16) == "Extended Module:" then return readXM end
  if sub(data, 1, 4) == "IMPM" then return readIT end
  if sub(data, 45, 48) == "SCRM" then return readS3M end
  if #data > 1084 then
    local tag = sub(data, 1081, 1084)
    if MOD_TAGS[tag] or tag:match("^%d%dCH$") or tag:match("^%d%dCN$") or tag:match("^TDZ%d$") then return readMOD end
  end
  return Import.FORMATS[(ext or ""):lower()]
end

------------------------------------------------------------------ neutral module -> song

local NUM_CH, MAX_ROWS = Song.NUM_CH, Song.MAX_ROWS
local function dec2bcd(n) n = max(0, min(99, n)); return floor(n / 10) * 16 + n % 10 end

-- unroll a ping-pong loop into a forward loop (DraconSynth loops forwards only)
local function unrollPingPong(sd)
  local d, ls, le = sd.data, sd.loopStart, sd.loopEnd
  local out = {}
  for i = 1, le do out[i] = d[i] end
  for i = le - 1, ls + 2, -1 do out[#out + 1] = d[i] end
  sd.data = out
  sd.loopEnd = #out
  sd.pingpong = false
end

-- ST3-style effect -> DraconSynth effect (fx, fxp) or nil, plus a "dropped" name for the report
local function convertFx(fx, p, ctx)
  local x, y = floor(p / 16), p % 16
  if fx == "A" then return p > 0 and "A" or nil, p
  elseif fx == "B" then
    local o = ctx.orderMap[p] or 0
    return "B", dec2bcd(o)
  elseif fx == "C" then return "C", p
  elseif fx == "D" or fx == "K" or fx == "L" then
    -- fine slides (DxF / DFx) happen once per row: spread them over the row's ticks
    if y == 15 and x > 0 then return "D", max(1, floor(x / max(1, ctx.speed - 1) + 0.5)) * 16 end
    if x == 15 and y > 0 then return "D", max(1, floor(y / max(1, ctx.speed - 1) + 0.5)) end
    if fx == "L" and p == 0 then return "G", 0 end
    return "D", p
  elseif fx == "E" or fx == "F" then
    if x == 15 or x == 14 then
      -- fine slides move less than one step of DraconSynth's per-tick slide: leave them out
      return nil, nil, "fine pitch slide"
    end
    return fx, p
  elseif fx == "G" then return "G", p
  elseif fx == "H" or fx == "U" then return "H", fx == "U" and (x * 16 + max(1, floor(y / 4))) or p
  elseif fx == "J" then return "J", p
  elseif fx == "O" then
    local len = ctx.sampleLen or 0
    if len <= 0 then return nil end
    return "S", min(255, floor(p * 256 / len * 256))
  elseif fx == "Q" then return "R", p
  elseif fx == "S" then
    if x == 8 then return "X", y * 17
    elseif x == 12 then return "K", y
    elseif x == 13 then return "Q", y end
    return nil, nil, "S" .. string.format("%X", x) .. "x"
  elseif fx == "T" then
    if p >= 32 then return "T", p end
    return nil, nil, "tempo slide"
  elseif fx == "X" then
    if ctx.format == "S3M" then return "X", min(255, p * 2) end
    return "X", p
  end
  return nil, nil, fx
end

function Import.convert(m, opts)
  opts = opts or {}
  local report = { dropped = {}, notes = {} }
  local function drop(what) report.dropped[what] = (report.dropped[what] or 0) + 1 end
  local s = Song.new()
  s.name = (m.name ~= "" and m.name) or opts.name or "module"
  s.speed = max(1, min(31, m.speed or 6))
  s.bpm = max(32, min(255, m.tempo or 125))
  s.instruments = {}
  for i = 1, Song.MAX_INS do s.instruments[i] = Song.newInstrument("square", "Empty") end

  -- channels: keep the 16 busiest, in their original order
  local count = {}
  for _, pat in pairs(m.patterns) do
    for r = 0, (pat.rows or 64) - 1 do
      local row = pat[r]
      if row then for c, cell in pairs(row) do if cell.note then count[c] = (count[c] or 0) + 1 end end end
    end
  end
  local chans = {}
  local nch = max(m.channels or 0, 1)
  for c = 1, nch do if nch <= NUM_CH or count[c] then chans[#chans + 1] = c end end
  if #chans > NUM_CH then
    table.sort(chans, function(a, b) return count[a] > count[b] end)
    report.notes[#report.notes + 1] = string.format("%d channels with notes: kept the 16 busiest", #chans)
    for k = #chans, NUM_CH + 1, -1 do chans[k] = nil end
  end
  table.sort(chans)
  local chanTo = {}
  for k, c in ipairs(chans) do
    chanTo[c] = k
    s.tracks[k].pan = max(-32, min(32, m.pan and m.pan[c] or 0))
  end

  -- order list: drop skip markers, split patterns longer than 128 rows
  local patMap = {}         -- source pattern -> list of song pattern numbers (pieces)
  local nextPat = 1
  local order = {}
  local orderMap = {}       -- source order index (0-based) -> song order index (0-based)
  local srcIdx = 0
  for _, o in ipairs(m.orders) do
    if o ~= "skip" and m.patterns[o] then
      if not patMap[o] then
        local pieces = {}
        local rows = m.patterns[o].rows or 64
        for start = 0, rows - 1, MAX_ROWS do
          if nextPat > Song.MAX_PAT then break end
          pieces[#pieces + 1] = { idx = nextPat, start = start, rows = min(MAX_ROWS, rows - start) }
          nextPat = nextPat + 1
        end
        patMap[o] = pieces
      end
      orderMap[srcIdx] = #order
      for _, pc in ipairs(patMap[o]) do order[#order + 1] = pc.idx end
    else
      orderMap[srcIdx] = #order
    end
    srcIdx = srcIdx + 1
  end
  if #order == 0 then order = { 1 } end
  s.order = order
  if nextPat > Song.MAX_PAT then report.notes[#report.notes + 1] = "more than 99 patterns: the rest were left out" end

  -- instruments: each zone of an instrument is a layer (up to 16)
  local insCount = 0
  local insSample = {}      -- instrument -> first zone's sample (for the offset effect)
  for i, ins in pairs(m.instruments) do
    if i <= Song.MAX_INS then
      local it = s.instruments[i]
      it.name = (ins.name and ins.name ~= "") and ins.name:sub(1, 16) or string.format("Sample %02d", i)
      local k = 0
      for _, z in ipairs(ins.zones or {}) do
        local sd = m.samples[z.sample]
        if sd and #sd.data > 1 and k < Song.MAX_LAYERS then
          k = k + 1
          local L = Song.getLayer(it, k)
          L.osc, L.wave = "sample", "sample"
          L.sample = opts.samplePath and opts.samplePath(z.sample, sd) or nil
          L.root = max(0, min(Song.MAX_NOTE, sd.root or 48))
          L.vol = sd.vol or 64
          L.pan = max(-32, min(32, sd.pan or 0))
          L.loop = sd.loopStart ~= nil
          if sd.loopStart then L.loopStart, L.loopEnd = sd.loopStart + 1, sd.loopEnd end
          L.on = true
          L.keyLo = max(0, min(Song.MAX_NOTE, z.keyLo))
          L.keyHi = max(0, min(Song.MAX_NOTE, z.keyHi))
          L.velLo, L.velHi = 0, 127
          L.transpose = max(-48, min(48, z.transpose or 0))
          local env = ins.env or { a = 0, d = 0, s = 100, r = 40 }
          L.a, L.d, L.s, L.r = env.a, env.d, env.s, env.r
          L.sweep, L.detune = 0, 0
          insSample[i] = insSample[i] or sd
        end
      end
      if k > 0 then insCount = insCount + 1
      else it.on = false end                   -- an instrument without a sample stays silent
      if #(ins.zones or {}) > Song.MAX_LAYERS then
        report.notes[#report.notes + 1] = string.format("instrument %d has %d key zones: kept %d", i, #ins.zones, Song.MAX_LAYERS)
      end
    end
  end
  report.instruments = insCount

  -- patterns
  local lastIns = {}
  for o, pieces in pairs(patMap) do
    local src = m.patterns[o]
    for _, pc in ipairs(pieces) do
      local pat = { rows = max(1, pc.rows), data = {} }
      Song.ensureRows(pat, pat.rows)
      for r = 0, pc.rows - 1 do
        local row = src[pc.start + r]
        if row then
          for c, cell in pairs(row) do
            local dc = chanTo[c]
            if dc then
              local out = pat.data[r + 1][dc]
              if cell.note == "off" then out.note = Song.NOTE_OFF
              elseif cell.note then out.note = max(0, min(Song.MAX_NOTE, cell.note)) end
              if cell.ins and cell.ins <= Song.MAX_INS then out.ins = cell.ins; lastIns[dc] = cell.ins
              elseif cell.ins then drop("instrument > 64") end
              if cell.vol then out.vol = max(0, min(64, cell.vol)) end
              local ctx = { orderMap = orderMap, speed = s.speed, format = m.format }
              local sd = insSample[lastIns[dc] or 0]
              ctx.sampleLen = sd and #sd.data or 0
              if cell.fx then
                local fx, fxp, what = convertFx(cell.fx, cell.fxp or 0, ctx)
                if fx then out.fx, out.fxp = fx, fxp
                else drop(what or cell.fx) end
                if cell.fx == "A" and cell.fxp and cell.fxp > 0 then ctx.speed = cell.fxp end
              end
              if cell.vfx and not out.fx then
                local fx, fxp = convertFx(cell.vfx, cell.vfxp or 0, ctx)
                if fx then out.fx, out.fxp = fx, fxp end
              elseif cell.vfx then
                drop("volume column effect (effect column busy)")
              end
            end
          end
        end
      end
      s.patterns[pc.idx] = pat
    end
  end
  return s, report
end

------------------------------------------------------------------ whole import

-- 16-bit mono WAV
local function wavMono(data, rate)
  local n = #data
  local function u32(v) return char(v % 256, floor(v / 256) % 256, floor(v / 65536) % 256, floor(v / 16777216) % 256) end
  local function u16(v) return char(v % 256, floor(v / 256) % 256) end
  local rt = floor(rate + 0.5)
  local parts = { "RIFF", u32(36 + n * 2), "WAVE", "fmt ", u32(16), u16(1), u16(1), u32(rt), u32(rt * 2), u16(2), u16(16),
    "data", u32(n * 2) }
  local chunk = {}
  for i = 1, n do
    local v = floor(max(-1, min(1, data[i])) * 32767 + 0.5)
    if v < 0 then v = v + 65536 end
    chunk[#chunk + 1] = char(v % 256, floor(v / 256))
    if #chunk >= 4096 then parts[#parts + 1] = table.concat(chunk); chunk = {} end
  end
  parts[#parts + 1] = table.concat(chunk)
  return table.concat(parts)
end
Import.wavMono = wavMono

-- data: file contents; name: file name; env.writeFile(path, bytes) stores samples under samples/<folder>/
-- returns song, report  or  nil, error
function Import.load(data, name, env)
  local ext = (name or ""):match("%.(%w+)$")
  local readFn = Import.detect(data, ext)
  if not readFn then return nil, "unknown module format" end
  local ok, m, err = pcall(readFn, reader(data))
  if not ok then return nil, "could not read the module: " .. tostring(m) end
  if not m then return nil, err end
  local folder = ((name or "module"):gsub("^.*/", ""):gsub("%.%w+$", ""):gsub("[^%w%-_ ]", "_"))
  -- the 20 s sample limit of DraconSynth, and ping-pong loops unrolled
  local written = {}
  local function samplePath(si, sd)
    if written[si] then return written[si] end
    if sd.pingpong and sd.loopStart then unrollPingPong(sd) end
    local limit = floor(sd.rate * 20)
    if #sd.data > limit then
      for i = #sd.data, limit + 1, -1 do sd.data[i] = nil end
      if sd.loopEnd and sd.loopEnd > limit then sd.loopStart, sd.loopEnd = nil, nil end
    end
    local file = string.format("%s/%02d %s.wav", folder, si, ((sd.name or ""):gsub("[^%w%-_ ]", "_"):sub(1, 20)))
    if env and env.writeFile then env.writeFile("samples/" .. file, wavMono(sd.data, sd.rate)) end
    written[si] = file
    return file
  end
  local song, report = Import.convert(m, { samplePath = samplePath, name = folder })
  report.format = m.format
  report.channels = m.channels
  return song, report
end

-- one line for the footer
function Import.summary(report)
  local t = string.format("%s, %d instruments", report.format or "?", report.instruments or 0)
  local n = 0
  for _ in pairs(report.dropped) do n = n + 1 end
  if n > 0 then
    local names = {}
    for k in pairs(report.dropped) do names[#names + 1] = k end
    table.sort(names)
    t = t .. "; left out: " .. table.concat(names, " ", 1, min(6, #names))
  end
  if report.notes[1] then t = t .. "; " .. report.notes[1] end
  return t
end

return Import
