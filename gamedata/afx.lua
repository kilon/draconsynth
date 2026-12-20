-- afx.lua : per-layer audio effects (up to 6 in series per instrument layer).
-- Every effect works on a stereo block bl/br[i0 .. i0+n-1] in place. Parameters are 0..100 (see Song.AFX_PARAMS).
-- Kept cheap for the TrimUI Brick: coefficients are worked out per block, delay lines use FFI arrays when they exist.

local AFX = {}
local floor, min, max, abs, sin, exp, log, sqrt = math.floor, math.min, math.max, math.abs, math.sin, math.exp, math.log, math.sqrt
local cos, tan = math.cos, math.tan
local random = math.random
local PI, TWO_PI = math.pi, math.pi * 2

local okFFI, ffi = pcall(require, "ffi")
local function buffer(n)
  if okFFI and ffi then
    local b = ffi.new("float[?]", n + 1)
    return b
  end
  local t = {}
  for i = 0, n do t[i] = 0 end
  return t
end

local function sat(x)
  if x > 3 then return 1 elseif x < -3 then return -1 end
  local x2 = x * x
  return x * (27 + x2) / (27 + 9 * x2)
end

-- seconds an effect keeps sounding after its input stops
function AFX.tail(fx)
  local t = fx.type
  if t == "delay" then return 1.5 + fx.p2 / 100 * 6
  elseif t == "reverb" then return 1 + fx.p1 / 100 * 5
  elseif t == "hall" then return 1.5 + fx.p1 / 100 * 9
  elseif t == "chorus" or t == "flanger" or t == "phaser" then return 0.3 end
  return 0.05
end

-- HALL: the Griesinger reverb topology described in Dattorro's paper (4 allpass diffusers on the input, then a
-- loop of 2 x (2 allpasses + 1 delay) with slowly modulated delays), ported from Mutable Instruments Rings
-- (rings/dsp/fx/reverb.h + fx_engine.h, Copyright 2014 Emilie Gillet, MIT licence, see licenses/).
-- Delay lengths are scaled from 48 kHz to the engine rate; dscore.c hallGeo / FX_HALL is the same, step for step.
local HALL_LEN = { 150, 214, 319, 527, 2182, 2690, 4501, 2525, 2197, 6312 }
local function hallGeo(rate)
  local sc = rate / 48000
  local base, len, off = {}, {}, 0
  for k = 1, 10 do
    local n = max(2, floor(HALL_LEN[k] * sc + 0.5))
    len[k], base[k] = n, off
    off = off + n + 1
  end
  local size = 1
  while size < off + 2 do size = size * 2 end
  return base, len, size, sc
end
AFX.hallGeo = hallGeo

-- fresh state for one effect slot
function AFX.newState(t, rate)
  local st = { type = t }
  if t == "chorus" or t == "flanger" then
    st.size = 2048
    st.bl, st.br, st.w, st.ph = buffer(2048), buffer(2048), 0, 0
  elseif t == "delay" then
    st.size = floor(rate * 1.6)
    st.bl, st.br, st.w, st.lpl, st.lpr = buffer(st.size), buffer(st.size), 0, 0, 0
  elseif t == "reverb" then
    -- Schroeder/Freeverb style: 4 combs + 2 allpasses per side, the right side a little longer
    local CL = { 558, 594, 638, 678 }
    local AL = { 278, 220 }
    st.c, st.a = {}, {}
    for side = 1, 2 do
      for k = 1, 4 do
        local n = CL[k] + (side - 1) * 12
        st.c[#st.c + 1] = { b = buffer(n), n = n, i = 0, lp = 0 }
      end
      for k = 1, 2 do
        local n = AL[k] + (side - 1) * 12
        st.a[#st.a + 1] = { b = buffer(n), n = n, i = 0 }
      end
    end
    st.pre = buffer(floor(rate * 0.11)); st.presize = floor(rate * 0.11); st.pw = 0
  elseif t == "hall" then
    st.base, st.len, st.size, st.sc = hallGeo(rate)
    st.b = buffer(st.size)
    st.w, st.lp1, st.lp2, st.ph1, st.ph2, st.v1, st.v2 = 0, 0, 0, 0, 0, 1, 1
  elseif t == "phaser" then
    st.zl, st.zr, st.ph, st.fl, st.fr = {}, {}, 0, 0, 0
    for k = 1, 12 do st.zl[k] = 0; st.zr[k] = 0 end
  elseif t == "eq" then
    st.f = {}
    for k = 1, 3 do st.f[k] = { x1 = 0, x2 = 0, y1 = 0, y2 = 0, u1 = 0, u2 = 0, v1 = 0, v2 = 0 } end
  elseif t == "comp" then
    st.env, st.gain = 0, 1
  elseif t == "ring" or t == "trem" then
    st.ph = 0
  elseif t == "crush" then
    st.hold, st.hl, st.hr = 0, 0, 0
  elseif t == "drive" then
    st.lpl, st.lpr = 0, 0
  end
  return st
end

-- RBJ biquad coefficients (kind = "low", "peak", "high"), gain in dB
local function biquad(f, kind, fc, db, rate)
  local A = 10 ^ (db / 40)
  local w0 = TWO_PI * fc / rate
  local cw, sw = cos(w0), sin(w0)
  local b0, b1, b2, a0, a1, a2
  if kind == "peak" then
    local alpha = sw / (2 * 0.9)
    b0, b1, b2 = 1 + alpha * A, -2 * cw, 1 - alpha * A
    a0, a1, a2 = 1 + alpha / A, -2 * cw, 1 - alpha / A
  else
    local alpha = sw / 2 * sqrt(2)
    local sa = 2 * sqrt(A) * alpha
    if kind == "low" then
      b0 = A * ((A + 1) - (A - 1) * cw + sa)
      b1 = 2 * A * ((A - 1) - (A + 1) * cw)
      b2 = A * ((A + 1) - (A - 1) * cw - sa)
      a0 = (A + 1) + (A - 1) * cw + sa
      a1 = -2 * ((A - 1) + (A + 1) * cw)
      a2 = (A + 1) + (A - 1) * cw - sa
    else
      b0 = A * ((A + 1) + (A - 1) * cw + sa)
      b1 = -2 * A * ((A - 1) + (A + 1) * cw)
      b2 = A * ((A + 1) + (A - 1) * cw - sa)
      a0 = (A + 1) - (A - 1) * cw + sa
      a1 = 2 * ((A - 1) - (A + 1) * cw)
      a2 = (A + 1) - (A - 1) * cw - sa
    end
  end
  f.b0, f.b1, f.b2, f.a1, f.a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
end

-- delay sync values for TIME when SYNC is on (beats)
AFX.SYNC_BEATS = { 0.125, 1 / 6, 0.25, 1 / 3, 0.375, 0.5, 2 / 3, 0.75, 1, 1.5, 2, 3, 4 }
AFX.SYNC_LABEL = { "1/32", "1/16T", "1/16", "1/8T", "1/16D", "1/8", "1/4T", "1/8D", "1/4", "1/4D", "1/2", "1/2D", "1/1" }

-- process slot fx (state st) on bl/br[i0 .. i0+n-1]. ctx: rate, bpm (effective), freq (note Hz), mixMod (-1..1)
function AFX.process(fx, st, bl, br, i0, n, ctx)
  local t = fx.type
  local rate = ctx.rate
  local mix = min(1, max(0, fx.mix / 100 + (ctx.mixMod or 0)))
  if mix <= 0 then return end
  local dry = 1 - mix
  local p1, p2, p3, p4 = fx.p1 / 100, fx.p2 / 100, fx.p3 / 100, fx.p4 / 100
  local i1 = i0 + n - 1

  if t == "drive" then
    local g = 1 + p1 * p1 * 40
    local lpc = 1 - exp(-TWO_PI * (400 * 2 ^ (p2 * 5.5)) / rate)
    local out = p4 * 1.5 / (1 + p1 * 0.6)
    local mode = p3 < 0.34 and 1 or (p3 < 0.67 and 2 or 3)
    local lpl, lpr = st.lpl, st.lpr
    for i = i0, i1 do
      local l, r = bl[i] * g, br[i] * g
      if mode == 1 then l, r = sat(l), sat(r)
      elseif mode == 2 then l, r = max(-0.7, min(0.7, l)), max(-0.7, min(0.7, r))
      else l, r = sin(l * 1.4), sin(r * 1.4) end
      lpl = lpl + (l - lpl) * lpc; lpr = lpr + (r - lpr) * lpc
      bl[i] = bl[i] * dry + lpl * out * mix
      br[i] = br[i] * dry + lpr * out * mix
    end
    st.lpl, st.lpr = lpl, lpr

  elseif t == "ring" then
    local f
    if p2 >= 0.5 then f = (ctx.freq or 261.6) * 0.25 * 2 ^ (p1 * 5) else f = 20 * 2 ^ (p1 * 7) end
    local inc = f / rate
    local ph = st.ph
    local sq = p3
    for i = i0, i1 do
      ph = ph + inc; if ph >= 1 then ph = ph - 1 end
      local s = sin(ph * TWO_PI)
      local m = s * (1 - sq) + (s >= 0 and 1 or -1) * sq
      bl[i] = bl[i] * dry + bl[i] * m * mix
      br[i] = br[i] * dry + br[i] * m * mix
    end
    st.ph = ph

  elseif t == "crush" then
    local levels = 2 ^ (16 - p1 * 14) / 2
    local step = 1 + floor(p2 * 31)
    local hold, hl, hr = st.hold, st.hl, st.hr
    for i = i0, i1 do
      hold = hold - 1
      if hold <= 0 then
        hold = step
        hl = floor(bl[i] * levels + 0.5) / levels
        hr = floor(br[i] * levels + 0.5) / levels
      end
      bl[i] = bl[i] * dry + hl * mix
      br[i] = br[i] * dry + hr * mix
    end
    st.hold, st.hl, st.hr = hold, hl, hr

  elseif t == "chorus" or t == "flanger" then
    local B, C, size = st.bl, st.br, st.size
    local w, ph = st.w, st.ph
    local hz, base, depth, fb, off
    if t == "chorus" then
      hz = 0.05 * 100 ^ p1
      base = (5 + p3 * 25) * rate / 1000
      depth = p2 * 8 * rate / 1000
      fb, off = 0, p4 * 0.5
    else
      hz = 0.02 * 150 ^ p1
      base = (0.5 + p4 * 7.5) * rate / 1000
      depth = base * 0.95 * p2
      fb, off = p3 * 0.9, 0.25
    end
    local inc = hz / rate
    for i = i0, i1 do
      ph = ph + inc; if ph >= 1 then ph = ph - 1 end
      local dl = base + depth * (0.5 + 0.5 * sin(ph * TWO_PI))
      local dr = base + depth * (0.5 + 0.5 * sin((ph + off) * TWO_PI))
      local rp = w - dl; if rp < 0 then rp = rp + size end
      local ri = floor(rp); local fr = rp - ri; local rj = ri + 1; if rj >= size then rj = 0 end
      local yl = B[ri] + (B[rj] - B[ri]) * fr
      rp = w - dr; if rp < 0 then rp = rp + size end
      ri = floor(rp); fr = rp - ri; rj = ri + 1; if rj >= size then rj = 0 end
      local yr = C[ri] + (C[rj] - C[ri]) * fr
      local l, r = bl[i], br[i]
      B[w] = l + yl * fb
      C[w] = r + yr * fb
      w = w + 1; if w >= size then w = 0 end
      bl[i] = l * dry + yl * mix
      br[i] = r * dry + yr * mix
    end
    st.w, st.ph = w, ph

  elseif t == "phaser" then
    local stages = 2 + floor(p4 * 5 + 0.5) * 2
    local hz = 0.05 * 80 ^ p1
    local fb = p3 * 0.85
    local zl, zr = st.zl, st.zr
    local ph, fl, fr = st.ph, st.fl, st.fr
    local k = i0
    while k <= i1 do
      local m = min(16, i1 - k + 1)
      ph = ph + hz * m / rate; if ph >= 1 then ph = ph - floor(ph) end
      local sweep = 0.5 + 0.5 * sin(ph * TWO_PI)
      local fc = 200 * 2 ^ (sweep * p2 * 5 + (1 - p2) * 2)
      local tg = tan(PI * min(fc, rate * 0.45) / rate)
      local a = (tg - 1) / (tg + 1)
      for i = k, k + m - 1 do
        local x = bl[i] + fl * fb
        for s = 1, stages do local y = a * x + zl[s]; zl[s] = x - a * y; x = y end
        fl = x
        local y2 = br[i] + fr * fb
        for s = 1, stages do local y = a * y2 + zr[s]; zr[s] = y2 - a * y; y2 = y end
        fr = y2
        bl[i] = bl[i] * (1 - mix * 0.5) + x * mix * 0.5
        br[i] = br[i] * (1 - mix * 0.5) + y2 * mix * 0.5
      end
      k = k + m
    end
    st.ph, st.fl, st.fr = ph, fl, fr
    if fl ~= fl or fr ~= fr then st.fl, st.fr = 0, 0; for s = 1, 12 do zl[s] = 0; zr[s] = 0 end end

  elseif t == "delay" then
    local B, C, size = st.bl, st.br, st.size
    local d
    if p4 >= 0.5 then
      local idx = 1 + floor(p1 * (#AFX.SYNC_BEATS - 1) + 0.5)
      d = AFX.SYNC_BEATS[idx] * 60 / max(30, ctx.bpm or 125) * rate
    else
      d = (10 + 990 * p1 * p1) * rate / 1000
    end
    d = max(1, min(size - 2, floor(d)))
    local fb = p2 * 0.92
    local lpc = 1 - exp(-TWO_PI * (800 * 2 ^ (p3 * 4)) / rate)
    local w, lpl, lpr = st.w, st.lpl, st.lpr
    for i = i0, i1 do
      local ri = w - d; if ri < 0 then ri = ri + size end
      local yl, yr = B[ri], C[ri]
      lpl = lpl + (yl - lpl) * lpc
      lpr = lpr + (yr - lpr) * lpc
      local l, r = bl[i], br[i]
      -- ping-pong: each side feeds the other
      B[w] = (l + r) * 0.5 + lpr * fb
      C[w] = lpl * fb
      w = w + 1; if w >= size then w = 0 end
      bl[i] = l + yl * mix - l * (mix > 0.5 and (mix - 0.5) or 0)
      br[i] = r + yr * mix - r * (mix > 0.5 and (mix - 0.5) or 0)
    end
    st.w, st.lpl, st.lpr = w, lpl, lpr

  elseif t == "hall" then
    local krt, klp, kap, mamp = 0.35 + 0.63 * p1, 0.95 - 0.7 * p2, 0.45 + 0.3 * p3, p4
    local B, size, base, len, sc = st.b, st.size, st.base, st.len, st.sc
    local o2, a2, o1, a1 = 6261 * sc, 50 * sc * mamp, 4460 * sc, 40 * sc * mamp
    local w, lp1, lp2, ph1, ph2, v1, v2 = st.w, st.lp1, st.lp2, st.ph1, st.ph2, st.v1, st.v2
    local d1, d2 = 0.5 * 32 / rate, 0.3 * 32 / rate
    local b1, b2, b3, b4 = base[1], base[2], base[3], base[4]
    local t1, t2, t3, t4 = b1 + len[1] - 1, b2 + len[2] - 1, b3 + len[3] - 1, b4 + len[4] - 1
    local b5, b6, b7, b8, b9, b10 = base[5], base[6], base[7], base[8], base[9], base[10]
    local t5, t6, t8, t9 = b5 + len[5] - 1, b6 + len[6] - 1, b8 + len[8] - 1, b9 + len[9] - 1
    for i = i0, i1 do
      local l, r = bl[i], br[i]
      w = w - 1; if w < 0 then w = w + size end
      if w % 32 == 0 then
        ph1 = ph1 + d1; ph1 = ph1 - floor(ph1); v1 = cos(TWO_PI * ph1)
        ph2 = ph2 + d2; ph2 = ph2 - floor(ph2); v2 = cos(TWO_PI * ph2)
      end
      local acc = (l + r) * 0.45          -- (Rings: 0.2; here the level of the old reverb)
      local rd
      rd = B[(w + t1) % size]; acc = acc + rd * kap; B[(w + b1) % size] = acc; acc = acc * -kap + rd
      rd = B[(w + t2) % size]; acc = acc + rd * kap; B[(w + b2) % size] = acc; acc = acc * -kap + rd
      rd = B[(w + t3) % size]; acc = acc + rd * kap; B[(w + b3) % size] = acc; acc = acc * -kap + rd
      rd = B[(w + t4) % size]; acc = acc + rd * kap; B[(w + b4) % size] = acc; acc = acc * -kap + rd
      local apout = acc
      -- left branch: del2 -> damping -> 2 allpasses -> del1
      local off = o2 + a2 * v2
      local oi = floor(off)
      local ia = (w + oi + b10) % size
      local a = B[ia]
      acc = apout + (a + (B[(ia + 1) % size] - a) * (off - oi)) * krt
      lp1 = lp1 + klp * (acc - lp1); acc = lp1
      rd = B[(w + t5) % size]; acc = acc + rd * -kap; B[(w + b5) % size] = acc; acc = acc * kap + rd
      rd = B[(w + t6) % size]; acc = acc + rd * kap; B[(w + b6) % size] = acc; acc = acc * -kap + rd
      B[(w + b7) % size] = acc
      local wl = acc * 2
      -- right branch: del1 -> damping -> 2 allpasses -> del2
      off = o1 + a1 * v1
      oi = floor(off)
      ia = (w + oi + b7) % size
      a = B[ia]
      acc = apout + (a + (B[(ia + 1) % size] - a) * (off - oi)) * krt
      lp2 = lp2 + klp * (acc - lp2); acc = lp2
      rd = B[(w + t8) % size]; acc = acc + rd * kap; B[(w + b8) % size] = acc; acc = acc * -kap + rd
      rd = B[(w + t9) % size]; acc = acc + rd * -kap; B[(w + b9) % size] = acc; acc = acc * kap + rd
      B[(w + b10) % size] = acc
      local wr = acc * 2
      bl[i] = l * (1 - mix * 0.5) + wl * mix
      br[i] = r * (1 - mix * 0.5) + wr * mix
    end
    st.w, st.lp1, st.lp2, st.ph1, st.ph2, st.v1, st.v2 = w, lp1, lp2, ph1, ph2, v1, v2

  elseif t == "reverb" then
    local room = 0.70 + p1 * 0.28
    local damp = p2 * 0.6
    local width = p3
    local pre = floor(p4 * (st.presize - 2))
    local c, a = st.c, st.a
    local P, ps, pw = st.pre, st.presize, st.pw
    for i = i0, i1 do
      local l, r = bl[i], br[i]
      local x = (l + r) * 0.12
      if pre > 0 then
        P[pw] = x
        local ri = pw - pre; if ri < 0 then ri = ri + ps end
        x = P[ri]
        pw = pw + 1; if pw >= ps then pw = 0 end
      end
      local outL, outR = 0, 0
      for k = 1, 8 do
        local cb = c[k]
        local bi = cb.i
        local y = cb.b[bi]
        cb.lp = y * (1 - damp) + cb.lp * damp
        cb.b[bi] = x + cb.lp * room
        bi = bi + 1; if bi >= cb.n then bi = 0 end
        cb.i = bi
        if k <= 4 then outL = outL + y else outR = outR + y end
      end
      for k = 1, 4 do
        local ab = a[k]
        local bi = ab.i
        local bv = ab.b[bi]
        local inp = k <= 2 and outL or outR
        local y = -inp + bv
        ab.b[bi] = inp + bv * 0.5
        bi = bi + 1; if bi >= ab.n then bi = 0 end
        ab.i = bi
        if k <= 2 then outL = y else outR = y end
      end
      local wl = outL * (0.5 + width * 0.5) + outR * (0.5 - width * 0.5)
      local wr = outR * (0.5 + width * 0.5) + outL * (0.5 - width * 0.5)
      bl[i] = l * (1 - mix * 0.5) + wl * mix
      br[i] = r * (1 - mix * 0.5) + wr * mix
    end
    st.pw = pw

  elseif t == "comp" then
    local thr = 10 ^ (-p1 * 40 / 20)
    local ratio = 1 + p2 * 19
    local att = 1 - exp(-1 / max(1, (0.1 + p3 * p3 * 100) * rate / 1000))
    local rel = 1 - exp(-1 / max(1, (10 + p4 * 990) * rate / 1000))
    local makeup = (1 / thr) ^ (0.3 * (1 - 1 / ratio))
    local env, gain = st.env, st.gain
    local k = i0
    while k <= i1 do
      local m = min(16, i1 - k + 1)
      local pk = 0
      for i = k, k + m - 1 do
        local x = abs(bl[i]); if x > pk then pk = x end
        x = abs(br[i]); if x > pk then pk = x end
      end
      local co = pk > env and att or rel
      env = env + (pk - env) * (1 - (1 - co) ^ m)
      local target = 1
      if env > thr then target = (env / thr) ^ (1 / ratio - 1) end
      local g0 = gain
      gain = target * makeup
      for i = k, k + m - 1 do
        local g = g0 + (gain - g0) * (i - k + 1) / m
        bl[i] = bl[i] * dry + bl[i] * g * mix
        br[i] = br[i] * dry + br[i] * g * mix
      end
      k = k + m
    end
    st.env, st.gain = env, gain

  elseif t == "eq" then
    local key = fx.p1 * 1e6 + fx.p2 * 1e4 + fx.p3 * 100 + fx.p4
    local F = st.f
    if st.key ~= key then
      st.key = key
      biquad(F[1], "low", 200, (p1 - 0.5) * 24, rate)
      biquad(F[2], "peak", 200 * 2 ^ (p4 * 4.6), (p2 - 0.5) * 24, rate)
      biquad(F[3], "high", 4000, (p3 - 0.5) * 24, rate)
    end
    for b = 1, 3 do
      local f = F[b]
      if not (b == 1 and fx.p1 == 50 or b == 2 and fx.p2 == 50 or b == 3 and fx.p3 == 50) then
        local b0, b1, b2, a1, a2 = f.b0, f.b1, f.b2, f.a1, f.a2
        local x1, x2, y1, y2, u1, u2, v1, v2 = f.x1, f.x2, f.y1, f.y2, f.u1, f.u2, f.v1, f.v2
        for i = i0, i1 do
          local x = bl[i]
          local y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
          x2, x1, y2, y1 = x1, x, y1, y
          bl[i] = y
          x = br[i]
          y = b0 * x + b1 * u1 + b2 * u2 - a1 * v1 - a2 * v2
          u2, u1, v2, v1 = u1, x, v1, y
          br[i] = y
        end
        f.x1, f.x2, f.y1, f.y2, f.u1, f.u2, f.v1, f.v2 = x1, x2, y1, y2, u1, u2, v1, v2
        if y1 ~= y1 or v1 ~= v1 then f.x1, f.x2, f.y1, f.y2, f.u1, f.u2, f.v1, f.v2 = 0, 0, 0, 0, 0, 0, 0, 0 end
      end
    end

  elseif t == "trem" then
    local hz = 0.1 * 200 ^ p1
    local inc = hz / rate
    local ph = st.ph
    for i = i0, i1 do
      ph = ph + inc; if ph >= 1 then ph = ph - 1 end
      local s = sin(ph * TWO_PI)
      s = s * (1 - p4) + (s >= 0 and 1 or -1) * p4
      local gl = 1 - p2 * mix * (0.5 + 0.5 * s)
      local gr = 1 - p2 * mix * (0.5 + 0.5 * (s * (1 - 2 * p3)))
      bl[i] = bl[i] * gl
      br[i] = br[i] * gr
    end
    st.ph = ph
  end
end

-- text of parameter j (1..4) of effect fx, for the knobs
function AFX.paramText(fx, j)
  local t, v = fx.type, fx["p" .. j]
  local f = v / 100
  if t == "drive" and j == 3 then return f < 0.34 and "SOFT" or (f < 0.67 and "HARD" or "FOLD") end
  if t == "ring" and j == 1 then
    if fx.p2 >= 50 then return string.format("x%.2f", 0.25 * 2 ^ (f * 5)) end
    return string.format("%dHz", floor(20 * 2 ^ (f * 7)))
  end
  if t == "ring" and j == 2 then return fx.p2 >= 50 and "KEY" or "FIXED" end
  if t == "crush" and j == 1 then return string.format("%.1fb", 16 - f * 14) end
  if t == "crush" and j == 2 then return "/" .. (1 + floor(f * 31)) end
  if t == "delay" and j == 1 then
    if fx.p4 >= 50 then return AFX.SYNC_LABEL[1 + floor(f * (#AFX.SYNC_BEATS - 1) + 0.5)] end
    return floor(10 + 990 * f * f) .. "ms"
  end
  if t == "delay" and j == 4 then return fx.p4 >= 50 and "ON" or "OFF" end
  if t == "phaser" and j == 4 then return tostring(2 + floor(f * 5 + 0.5) * 2) end
  if t == "comp" and j == 1 then return string.format("%ddB", -floor(f * 40 + 0.5)) end
  if t == "comp" and j == 2 then return string.format("%.1f:1", 1 + f * 19) end
  if t == "eq" and j <= 3 then return string.format("%+ddB", floor((f - 0.5) * 24 + 0.5)) end
  if t == "eq" and j == 4 then return floor(200 * 2 ^ (f * 4.6)) .. "Hz" end
  if (t == "chorus" or t == "flanger" or t == "phaser" or t == "trem") and j == 1 then
    local hz = (t == "chorus" and 0.05 * 100 ^ f) or (t == "flanger" and 0.02 * 150 ^ f) or (t == "phaser" and 0.05 * 80 ^ f) or 0.1 * 200 ^ f
    return string.format(hz < 10 and "%.2fHz" or "%.1fHz", hz)
  end
  return tostring(v)
end

return AFX
