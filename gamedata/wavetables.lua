-- wavetables.lua : 246 more built-in wavetables (256 with the 10 in synth.lua), in families.
-- Each entry is { name, desc, family, frame = function(f) -> one cycle } with f = frame position 0..1.
-- Frames are computed the first time a table is used (Synth.getTable), so the list costs almost nothing.
return function(S)
  local fromHarmonics, fromFunction = S.fromHarmonics, S.fromFunction
  local floor, sin, cos, pi, abs, max, min, exp, sqrt =
    math.floor, math.sin, math.cos, math.pi, math.abs, math.max, math.min, math.exp, math.sqrt
  local TP = 2 * pi
  local H = 48
  local list = {}
  local function add(family, name, desc, frame)
    list[#list + 1] = { name = name, desc = desc, family = family, frame = frame }
  end

  -- one cycle from sine amps sa[k] and cosine amps ca[k] (either may be nil)
  local function spec(sa, ca)
    return fromFunction(function(x)
      local s = 0
      if sa then for k = 1, #sa do local a = sa[k]; if a ~= 0 then s = s + a * sin(TP * k * x) end end end
      if ca then for k = 1, #ca do local a = ca[k]; if a ~= 0 then s = s + a * cos(TP * k * x) end end end
      return s
    end)
  end
  -- one cycle from a function, without its DC offset
  local function wave(fn)
    local m = 0
    for i = 0, 255 do m = m + fn(i / 256) end
    m = m / 256
    return fromFunction(function(x) return fn(x) - m end)
  end
  local function zeros(n) local a = {} for k = 1, n do a[k] = 0 end return a end
  local function lerp(a, b, f) local o = {} for k = 1, max(#a, #b) do o[k] = (a[k] or 0) * (1 - f) + (b[k] or 0) * f end return o end
  local function gauss(k, c, w) return exp(-((k - c) / w) ^ 2) end
  local function rng(seed)
    local s = seed % 2147483647
    if s <= 0 then s = s + 2147483646 end
    return function() s = (s * 16807) % 2147483647; return s / 2147483647 end
  end

  -- basic spectra (sine phase; pulse uses cosine phase)
  local SH = {}
  SH.sine = function() return { 1 } end
  SH.tri = function(n) local a = zeros(n) for k = 1, n, 2 do a[k] = ((((k - 1) / 2) % 2 == 0) and 1 or -1) / (k * k) end return a end
  SH.saw = function(n) local a = {} for k = 1, n do a[k] = 1 / k end return a end
  SH.square = function(n) local a = zeros(n) for k = 1, n, 2 do a[k] = 1 / k end return a end
  local function pulseC(w, n) local a = {} for k = 1, n do a[k] = sin(pi * k * w) / k end return a end
  local function bandlimit(a, n) local o = {} for k = 1, #a do o[k] = k <= n and a[k] or 0 end return o end

  -- 1. ANALOG: morphs between the classic shapes, and dark > bright sweeps (16)
  local P = { SIN = function() return SH.sine(), nil end, TRI = function() return SH.tri(H), nil end,
    SAW = function() return SH.saw(H), nil end, SQR = function() return SH.square(H), nil end,
    P25 = function() return nil, pulseC(0.25, H) end, P12 = function() return nil, pulseC(0.125, H) end }
  local pairs_ = { { "SIN", "TRI" }, { "SIN", "SAW" }, { "SIN", "SQR" }, { "TRI", "SAW" }, { "TRI", "SQR" }, { "SAW", "SQR" },
    { "SQR", "P25" }, { "SAW", "P12" }, { "TRI", "P25" }, { "SIN", "P12" }, { "P25", "P12" }, { "SAW", "P25" } }
  for _, pr in ipairs(pairs_) do
    add("ANALOG", "ANA " .. pr[1] .. ">" .. pr[2], "morph " .. pr[1] .. " to " .. pr[2], function(f)
      local s1, c1 = P[pr[1]](); local s2, c2 = P[pr[2]]()
      return spec(lerp(s1 or {}, s2 or {}, f), lerp(c1 or {}, c2 or {}, f))
    end)
  end
  for _, nm in ipairs({ "SAW", "SQR", "TRI", "P25" }) do
    add("ANALOG", "ANA " .. nm .. " OPEN", nm .. ": 1 harmonic > all (a filter opening)", function(f)
      local s, c = P[nm]()
      local n = 1 + floor(f * f * (H - 1))
      return spec(s and bandlimit(s, n), c and bandlimit(c, n))
    end)
  end

  -- 2. PWM: pulse width sweeps, plain and mixed with a saw (12)
  local widths = { { 0.5, 0.02 }, { 0.4, 0.1 }, { 0.3, 0.01 }, { 0.12, 0.48 }, { 0.5, 0.25 }, { 0.08, 0.02 } }
  for i, wr in ipairs(widths) do
    for v = 1, 2 do
      add("PWM", string.format("PWM %s %d", v == 1 and "PULSE" or "SAW+", i),
        string.format("pulse width %d%% > %d%%%s", wr[1] * 100, wr[2] * 100, v == 2 and ", with a saw" or ""), function(f)
          local w = wr[1] + (wr[2] - wr[1]) * f
          return spec(v == 2 and lerp(SH.saw(H), {}, 0.5) or nil, pulseC(w, H))
        end)
    end
  end

  -- 3. SYNC: hard sync of four slave shapes over three ratio ranges (12)
  local slaves = { SAW = function(y) return 2 * y - 1 end, SQR = function(y) return y < 0.5 and 1 or -1 end,
    TRI = function(y) return 1 - 4 * abs(y - 0.5) end, SIN = function(y) return sin(TP * y) end }
  for _, nm in ipairs({ "SAW", "SQR", "TRI", "SIN" }) do
    for _, rr in ipairs({ { 1, 4 }, { 1, 8 }, { 2, 16 } }) do
      add("SYNC", string.format("SYNC %s %d-%d", nm, rr[1], rr[2]), string.format("synced %s, ratio %d > %d", nm, rr[1], rr[2]),
        function(f)
          local r = rr[1] + (rr[2] - rr[1]) * f
          return wave(function(x) local y = (x * r) % 1; return slaves[nm](y) * (1 - x * 0.15) end)
        end)
    end
  end

  -- 4. FOLD: wave folding of four sources over three gain ranges (12)
  local folds = { SIN = function(x) return sin(TP * x) end, TRI = function(x) return 1 - 4 * abs(((x + 0.25) % 1) - 0.5) end,
    SAW = function(x) return 2 * ((x + 0.5) % 1) - 1 end, DUO = function(x) return 0.7 * sin(TP * x) + 0.3 * sin(2 * TP * x) end }
  for _, nm in ipairs({ "SIN", "TRI", "SAW", "DUO" }) do
    for gi, gr in ipairs({ { 1, 4 }, { 1, 8 }, { 2, 12 } }) do
      add("FOLD", string.format("FOLD %s %s", nm, ({ "SOFT", "MID", "HARD" })[gi]), string.format("%s folded, gain %d > %d", nm, gr[1], gr[2]),
        function(f)
          local g = gr[1] + (gr[2] - gr[1]) * f
          return wave(function(x) return sin(g * folds[nm](x) * pi / 2) end)
        end)
    end
  end

  -- 5. FM: a sine modulated by a sine of ratio r, index sweeping up (18) + feedback FM (2)
  for _, r in ipairs({ 1, 2, 3, 4, 5, 7 }) do
    for ii, imax in ipairs({ 2, 5, 10 }) do
      add("FM", string.format("FM 1:%d %s", r, ({ "SOFT", "MID", "DEEP" })[ii]), string.format("FM, modulator x%d, index 0 > %d", r, imax),
        function(f)
          local I = imax * f
          return wave(function(x) return sin(TP * x + I * sin(TP * r * x)) end)
        end)
    end
  end
  for v, nm in ipairs({ "FM FEEDBACK", "FM FEEDBACK 2" }) do
    add("FM", nm, "a sine with feedback 0 > " .. (v == 1 and "1.2" or "2.5") .. " (towards a saw)", function(f)
      local b = (v == 1 and 1.2 or 2.5) * f
      return wave(function(x)
        local y = 0
        for _ = 1, 12 do y = sin(TP * x + b * y) end
        return y
      end)
    end)
  end

  -- 6. PD: phase distortion (CZ style) (8)
  local function pdSaw(d) return function(x) local p = x < d and x / d * 0.5 or 0.5 + (x - d) / (1 - d) * 0.5; return cos(TP * p) end end
  add("PD", "PD SAW", "phase-distorted sine > saw", function(f) return wave(pdSaw(0.5 - 0.48 * f)) end)
  add("PD", "PD SQUARE", "phase-distorted sine > square", function(f)
    local d = 0.25 - 0.24 * f
    return wave(function(x)
      local q = (x * 2) % 1
      local p = q < d and q / d * 0.5 or (q < 0.5 and 0.5 or (q < 0.5 + d and 0.5 + (q - 0.5) / d * 0.5 or 1))
      return cos(pi * p) * (x < 0.5 and 1 or -1)
    end)
  end)
  add("PD", "PD PULSE", "a narrowing phase-distorted pulse", function(f)
    local d = 0.5 - 0.45 * f
    return wave(function(x) return x < d and cos(TP * x / d * 0.5) or -1 end)
  end)
  for _, win in ipairs({ { "SAW", function(x) return 1 - x end }, { "TRI", function(x) return 1 - abs(2 * x - 1) end },
      { "TRAP", function(x) return min(1, 2 * (1 - x)) end } }) do
    add("PD", "PD RESO " .. win[1], "resonance sweep with a " .. win[1]:lower() .. " window", function(f)
      local k = 1 + f * 15
      return wave(function(x) return win[2](x) * cos(TP * k * x) end)
    end)
  end
  add("PD", "PD DOUBLE SINE", "a sine with its phase bent twice", function(f)
    local d = 0.5 - 0.4 * f
    return wave(function(x) local q = (x * 2) % 1; local p = q < d and q / d * 0.5 or 0.5 + (q - d) / (1 - d) * 0.5; return sin(TP * p) end)
  end)
  add("PD", "PD SAW-PULSE", "saw bending into a pulse", function(f)
    local d = 0.5 - 0.45 * f
    return wave(function(x) return x < d and cos(pi * x / d) or -cos(pi * (x - d) / (1 - d)) * (1 - f) - f end)
  end)

  -- 7. SHAPER: waveshapers of a sine (14)
  add("SHAPER", "SHP TANH", "a sine driven into tanh, gain 1 > 20", function(f)
    local g = 1 + 19 * f * f
    return wave(function(x) local e = math.exp(2 * g * sin(TP * x)); return (e - 1) / (e + 1) end)
  end)
  add("SHAPER", "SHP CLIP", "a sine hard-clipped harder and harder", function(f)
    local g = 1 + 12 * f
    return wave(function(x) return max(-1, min(1, g * sin(TP * x))) end)
  end)
  add("SHAPER", "SHP ASYM", "asymmetric drive (even harmonics)", function(f)
    local g = 0.2 + 4 * f
    return wave(function(x) local s = sin(TP * x); return s >= 0 and 1 - exp(-g * s) or -(1 - exp(g * s)) * 0.4 end)
  end)
  add("SHAPER", "SHP CUBE", "sine > sine cubed > higher powers", function(f)
    local p = 1 + f * 8
    return wave(function(x) local s = sin(TP * x); return (s >= 0 and 1 or -1) * abs(s) ^ p end)
  end)
  add("SHAPER", "SHP RECTIFY", "a sine rectified bit by bit", function(f)
    return wave(function(x) local s = sin(TP * x); return s >= 0 and s or s * (1 - 2 * f) end)
  end)
  add("SHAPER", "SHP SOFTSQ", "a sine rounded into a square", function(f)
    local k = 1 + f * 40
    return wave(function(x) return math.atan(k * sin(TP * x)) end)
  end)
  for n = 2, 9 do
    add("SHAPER", "CHEBYSHEV " .. n, "a sine > Chebyshev polynomial " .. n, function(f)
      return wave(function(x) local c = cos(TP * x); local tn = cos(n * math.acos(max(-1, min(1, c)))); return c * (1 - f) + tn * f end)
    end)
  end

  -- 8. FORMANT: resonant peaks sweeping over the harmonics (12)
  for wi, w in ipairs({ 1.2, 2.2, 4 }) do
    for ri, rr in ipairs({ { 2, 24 }, { 6, 40 }, { 1, 12 } }) do
      add("FORMANT", string.format("FORM %s %s", ({ "NARROW", "MID", "WIDE" })[wi], ({ "LOW", "HIGH", "SUB" })[ri]),
        string.format("a peak sweeps harmonic %d > %d", rr[1], rr[2]), function(f)
          local c = rr[1] + (rr[2] - rr[1]) * f
          local a = { 0.5 }
          for k = 2, H do a[k] = gauss(k, c, w) * 2.5 / sqrt(k) end
          return fromHarmonics(a)
        end)
    end
  end
  for v, sp in ipairs({ { 4, 12 }, { 3, 20 }, { 8, 30 } }) do
    add("FORMANT", "FORM TWIN " .. v, "two peaks moving apart", function(f)
      local c1, c2 = sp[1], sp[1] + (sp[2] - sp[1]) * f
      local a = { 0.4 }
      for k = 2, H do a[k] = (gauss(k, c1, 1.6) + 0.8 * gauss(k, c2, 2)) / sqrt(k) * 2 end
      return fromHarmonics(a)
    end)
  end

  -- 9. VOCAL: vowel sequences, male and female (12)
  local VOW = { A = { 7, 11 }, E = { 4, 17 }, I = { 3, 21 }, O = { 5, 8 }, U = { 3, 7 } }
  for _, seq in ipairs({ "AEIOU", "OUA", "IEA", "UOAEI", "AOU", "EIE" }) do
    for vi, voice in ipairs({ "M", "F" }) do
      local scale = vi == 1 and 1 or 0.62
      add("VOCAL", "VOX " .. seq .. " " .. voice, (vi == 1 and "male" or "female") .. " vowels " .. seq, function(f)
        local n = #seq
        local x = f * (n - 1)
        local i = min(n - 2, floor(x))
        local fr = x - i
        local v1, v2 = VOW[seq:sub(i + 1, i + 1)], VOW[seq:sub(i + 2, i + 2)]
        local f1 = (v1[1] * (1 - fr) + v2[1] * fr) * scale
        local f2 = (v1[2] * (1 - fr) + v2[2] * fr) * scale
        local a = {}
        for k = 1, H do a[k] = 0.25 / k + gauss(k, f1, 1.2 * scale + 0.3) + 0.6 * gauss(k, f2, 1.6 * scale + 0.4) end
        return fromHarmonics(a)
      end)
    end
  end

  -- 10. HARMONIC: series built up harmonic by harmonic (14)
  local primes = { 1, 2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47 }
  local fib = { 1, 2, 3, 5, 8, 13, 21, 34 }
  local series = {
    { "HARM ODD", "odd harmonics added", function(k) return k % 2 == 1 end, 1 },
    { "HARM EVEN", "the fundamental and even harmonics", function(k) return k == 1 or k % 2 == 0 end, 1 },
    { "HARM PRIME", "prime harmonics", function(k) for _, p in ipairs(primes) do if p == k then return true end end end, 1 },
    { "HARM FIBO", "Fibonacci harmonics", function(k) for _, p in ipairs(fib) do if p == k then return true end end end, 1 },
    { "HARM OCTAVES", "octaves only (1 2 4 8 16 32)", function(k) return k == 1 or k == 2 or k == 4 or k == 8 or k == 16 or k == 32 end, 1 },
    { "HARM THIRDS", "every third harmonic", function(k) return k == 1 or k % 3 == 0 end, 1 },
    { "HARM FLAT", "equal-level harmonics added", function() return true end, 0 },
    { "HARM BRIGHT", "harmonics added, getting louder", function() return true end, -0.5 },
  }
  for _, sr in ipairs(series) do
    add("HARMONIC", sr[1], sr[2], function(f)
      local n = 1 + floor(f * (H - 1) + 0.5)
      local a = zeros(n)
      for k = 1, n do if sr[3](k) then a[k] = 1 / k ^ sr[4] end end
      a[1] = 1
      return fromHarmonics(a)
    end)
  end
  add("HARMONIC", "HARM TILT", "spectral tilt dark > bright", function(f)
    local p = 2.5 - 2.4 * f
    local a = {} for k = 1, H do a[k] = 1 / k ^ p end
    return fromHarmonics(a)
  end)
  add("HARMONIC", "HARM REMOVE", "a saw losing its low harmonics", function(f)
    local lo = 1 + floor(f * 20)
    local a = {} for k = 1, H do a[k] = (k == 1 or k >= lo) and 1 / k or 0 end
    return fromHarmonics(a)
  end)
  add("HARMONIC", "HARM SPREAD", "one harmonic moving up the series", function(f)
    local c = 1 + f * 30
    local a = {} for k = 1, H do a[k] = (k == 1 and 0.6 or 0) + gauss(k, c, 0.7) end
    return fromHarmonics(a)
  end)
  add("HARMONIC", "HARM PAIRS", "harmonic pairs beating outwards", function(f)
    local d = 1 + floor(f * 12)
    local a = zeros(H)
    for c = 4, 40, 8 do if c - d >= 1 then a[c - d] = 1 / c end; if c + d <= H then a[c + d] = 1 / c end end
    a[1] = 1
    return fromHarmonics(a)
  end)
  add("HARMONIC", "HARM 2-3-5", "harmonics 2, 3, 5 fading in", function(f)
    return fromHarmonics({ 1, 0.8 * f, 0.6 * f, 0, 0.5 * f * f })
  end)
  add("HARMONIC", "HARM SQUAREOCT", "square + octave square", function(f)
    local a = SH.square(H)
    for k = 2, H, 4 do a[k] = (a[k] or 0) + f * 2 / k end
    return fromHarmonics(a)
  end)

  -- 11. SPECTRAL: combs, band-pass sweeps, shifts and stretches of a saw spectrum (14)
  for v, nm in ipairs({ "SPEC COMB 1", "SPEC COMB 2", "SPEC COMB 3" }) do
    add("SPECTRAL", nm, "a comb (notches) moving through a saw", function(f)
      local per = 3 + v * 2
      local a = {} for k = 1, H do a[k] = (0.5 + 0.5 * cos(TP * (k / per + f))) / k end
      a[1] = 1
      return fromHarmonics(a)
    end)
  end
  for v, w in ipairs({ 3, 6, 12 }) do
    add("SPECTRAL", "SPEC BAND " .. v, "a band of harmonics sweeping up", function(f)
      local c = 2 + f * 40
      local a = { 0.3 } for k = 2, H do a[k] = (abs(k - c) < w and 1 or 0) / sqrt(k) end
      return fromHarmonics(a)
    end)
  end
  add("SPECTRAL", "SPEC HIGHPASS", "a saw losing lows gently", function(f)
    local c = 1 + f * 24
    local a = {} for k = 1, H do a[k] = (1 / k) * (k / c) ^ 2 / (1 + (k / c) ^ 2) end
    return fromHarmonics(a)
  end)
  add("SPECTRAL", "SPEC NOTCH", "one deep notch moving up", function(f)
    local c = 2 + f * 30
    local a = {} for k = 1, H do a[k] = (1 - gauss(k, c, 2.5)) / k end
    return fromHarmonics(a)
  end)
  add("SPECTRAL", "SPEC STRETCH", "spectral envelope stretching", function(f)
    local s = 0.5 + 2.5 * f
    local a = {} for k = 1, H do a[k] = (1 + cos(k / s)) / k end
    a[1] = 1
    return fromHarmonics(a)
  end)
  add("SPECTRAL", "SPEC SHIFT", "a formant envelope shifting up", function(f)
    local a = {} for k = 1, H do a[k] = (0.5 + 0.5 * sin(k * 0.5 - f * TP)) / sqrt(k) end
    a[1] = 1
    return fromHarmonics(a)
  end)
  add("SPECTRAL", "SPEC ODD>EVEN", "odd harmonics hand over to even ones", function(f)
    local a = {} for k = 1, H do a[k] = (k % 2 == 1 and 1 - f or f) / k end
    a[1] = 1
    return fromHarmonics(a)
  end)
  add("SPECTRAL", "SPEC SPARKLE", "high harmonics glittering in", function(f)
    local a = SH.saw(12)
    local r = rng(4242)
    for k = 13, H do a[k] = (r() < f and 0.6 or 0) / sqrt(k) end
    return fromHarmonics(a)
  end)
  add("SPECTRAL", "SPEC WAVES", "a rippling spectrum", function(f)
    local a = {} for k = 1, H do a[k] = (0.6 + 0.4 * sin(k * (0.3 + f * 1.2))) / k end
    return fromHarmonics(a)
  end)
  add("SPECTRAL", "SPEC HOLLOW", "a saw hollowing out to a square", function(f)
    local a = {} for k = 1, H do a[k] = (k % 2 == 0 and (1 - f) or 1) / k end
    return fromHarmonics(a)
  end)

  -- 12. ORGAN: drawbar registrations morphing (12)
  local BARS = { 0.5, 1.5, 1, 2, 3, 4, 5, 6, 8 }   -- 16' 5 1/3' 8' 4' 2 2/3' 2' 1 3/5' 1 1/3' 1' (as harmonics of 8')
  local REG = { { "888000000", "888888888" }, { "008800000", "008808008" }, { "800000008", "888000888" }, { "006600000", "006666660" },
    { "888800000", "868666666" }, { "004400000", "478800000" }, { "800800800", "808808808" }, { "000080000", "008888000" },
    { "880000000", "880008888" }, { "008000004", "008800444" }, { "838000000", "838300000" }, { "666666666", "800000088" } }
  for i, rg in ipairs(REG) do
    add("ORGAN", string.format("ORGAN %02d", i), "drawbars " .. rg[1] .. " > " .. rg[2], function(f)
      local a = zeros(16)
      for j = 1, 9 do
        local lv = (tonumber(rg[1]:sub(j, j)) * (1 - f) + tonumber(rg[2]:sub(j, j)) * f) / 8
        local hk = BARS[j]
        -- the sub-harmonics (16', 5 1/3') are folded to their nearest whole harmonic of the cycle
        local k = hk < 1 and 1 or floor(hk * 2 + 0.5) / 2
        k = max(1, floor(k + 0.5))
        a[k] = (a[k] or 0) + lv
      end
      if a[1] == 0 then a[1] = 0.05 end
      return fromHarmonics(a)
    end)
  end

  -- 13. BELL and METAL: sparse partial sets, brighter along the table (12)
  for i = 1, 12 do
    local metal = i > 6
    local nm = metal and string.format("METAL %d", i - 6) or string.format("BELL %d", i)
    add(metal and "METAL" or "BELL", nm, metal and "dense clangy partials" or "sparse bell partials", function(f)
      local r = rng(i * 977 + 13)
      local a = zeros(H)
      a[1] = 1
      local cnt = metal and 14 or 7
      for _ = 1, cnt do
        local k = 2 + floor(r() * (metal and 46 or 30))
        a[k] = a[k] + (0.3 + 0.7 * r()) * (0.15 + 1.2 * f) / (metal and 1.2 or 1.6)
      end
      return fromHarmonics(a)
    end)
  end

  -- 14. INSTRUMENT: rough spectra of acoustic instruments, getting brighter (12)
  local INS = {
    { "INS STRING", function(k, b) return (1 / k) * (1 + 0.6 * gauss(k, 6 + 8 * b, 3)) end },
    { "INS CELLO", function(k, b) return (1 / k) * (1 + gauss(k, 3 + 4 * b, 2)) * exp(-k / (8 + 20 * b)) end },
    { "INS BRASS", function(k, b) return exp(-k / (2 + 14 * b)) end },
    { "INS HORN", function(k, b) return exp(-k / (1.5 + 6 * b)) * (k <= 12 and 1 or 0.2) end },
    { "INS REED", function(k, b) return (k % 2 == 1 and 1 or 0.15) / k ^ (1.4 - 0.9 * b) end },
    { "INS CLARINET", function(k, b) return (k % 2 == 1 and 1 or 0.05 * b) / k ^ (1.2 - 0.5 * b) end },
    { "INS OBOE", function(k, b) return gauss(k, 3 + 2 * b, 2.5) + 0.2 / k end },
    { "INS BASSOON", function(k, b) return gauss(k, 2 + b, 1.5) + gauss(k, 7, 2) * b + 0.1 / k end },
    { "INS FLUTE", function(k, b) return k == 1 and 1 or (0.25 * b) / k ^ 2 end },
    { "INS PIANO", function(k, b) return exp(-k / (3 + 10 * b)) * (1 + 0.3 * sin(k * 1.7)) end },
    { "INS CHOIR", function(k, b) return 0.2 / k + gauss(k, 6, 1.5) * (1 - b) + gauss(k, 3, 1) * b + 0.5 * gauss(k, 10, 2) end },
    { "INS GUITAR", function(k, b) return abs(sin(pi * k * 0.13)) / k ^ (1.3 - 0.6 * b) end },
  }
  for _, ins in ipairs(INS) do
    add("INSTRUMENT", ins[1], "an " .. ins[1]:sub(5):lower() .. "-like spectrum, darker > brighter", function(f)
      local a = {} for k = 1, H do a[k] = ins[2](k, f) end
      return fromHarmonics(a)
    end)
  end

  -- 15. DIGITAL: bit reduction, sample-rate reduction, random spectra, chip waves (16)
  for _, nm in ipairs({ "SIN", "SAW", "TRI" }) do
    local fn = ({ SIN = function(x) return sin(TP * x) end, SAW = function(x) return 2 * ((x + 0.5) % 1) - 1 end,
      TRI = function(x) return 1 - 4 * abs(((x + 0.25) % 1) - 0.5) end })[nm]
    add("DIGITAL", "BITS " .. nm, nm .. " at 8 > 1 bits", function(f)
      local steps = 2 ^ (8 - 7 * f)
      return wave(function(x) return floor(fn(x) * steps + 0.5) / steps end)
    end)
    add("DIGITAL", "SRR " .. nm, nm .. " with 64 > 4 steps per cycle", function(f)
      local st = floor(64 * (1 / 16) ^ f + 0.5)
      return wave(function(x) return fn(floor(x * st) / st) end)
    end)
  end
  for i = 1, 8 do
    add("DIGITAL", string.format("RANDOM %d", i), "seeded random spectra", function(f)
      local a = { 0.5 }
      local seed = i * 7919 + floor(f * 15 + 0.5) * 104729
      local r = rng(seed)
      for k = 2, 40 do a[k] = r() ^ 3 / (1 + k * 0.08) end
      return fromHarmonics(a)
    end)
  end
  add("DIGITAL", "CHIP PULSE", "8-bit pulse duties 50 > 25 > 12.5%", function(f)
    local w = f < 0.34 and 0.5 or (f < 0.67 and 0.25 or 0.125)
    return wave(function(x) return x < w and 1 or -1 end)
  end)
  add("DIGITAL", "CHIP TRIANGLE", "4-bit stepped triangle > saw", function(f)
    return wave(function(x)
      local t = 1 - 4 * abs(((x + 0.25) % 1) - 0.5)
      local s = 2 * ((x + 0.5) % 1) - 1
      return floor((t * (1 - f) + s * f) * 8 + 0.5) / 8
    end)
  end)

  -- 16. PULSE TRAIN: impulses and narrow pulse groups (8)
  add("PULSE", "IMPULSE", "an impulse: harmonics 1 > 48 at equal level", function(f)
    local n = 1 + floor(f * 47) local a = {} for k = 1, n do a[k] = 1 end
    return spec(nil, a)
  end)
  for n = 2, 4 do
    add("PULSE", "TRAIN " .. n, n .. " narrow pulses per cycle, growing wider", function(f)
      local w = 0.02 + 0.2 * f / n
      return wave(function(x) local q = (x * n) % 1; return q < w and 1 or 0 end)
    end)
  end
  add("PULSE", "DOUBLE PULSE", "two pulses drifting apart", function(f)
    local d = 0.05 + 0.45 * f
    return wave(function(x) return ((x < 0.04) or (x >= d and x < d + 0.04)) and 1 or 0 end)
  end)
  add("PULSE", "PULSE+SINE", "a sine with a click riding on it", function(f)
    return wave(function(x) return sin(TP * x) * (1 - f) + (x < 0.03 and 3 or 0) * f end)
  end)
  add("PULSE", "RAMP TRAIN", "a saw splitting into 1 > 6 ramps", function(f)
    local n = 1 + floor(f * 5.99)
    return wave(function(x) return 2 * ((x * n) % 1) - 1 + 0.3 * (2 * x - 1) end)
  end)
  add("PULSE", "SPIKE", "a sine pinched into a spike", function(f)
    local p = 1 + f * 12
    return wave(function(x) local c = cos(TP * x); return c >= 0 and c ^ p or -0.2 * (-c) ^ p end)
  end)

  -- 17. MORPH and TEXTURE: seeded spectra morphing into each other, and noisy textures (fills up to 246)
  local need = 246 - #list
  local nMorph = floor(need / 2)
  for i = 1, nMorph do
    add("MORPH", string.format("MORPH %02d", i), "two seeded spectra morphing", function(f)
      local r1, r2 = rng(i * 31337 + 1), rng(i * 7331 + 2)
      local a = {}
      local tilt = 0.5 + (i % 5) * 0.3
      for k = 1, H do
        local x, y = r1() ^ 2, r2() ^ 2
        a[k] = (x * (1 - f) + y * f) / k ^ tilt
      end
      a[1] = max(a[1], 0.6)
      return fromHarmonics(a)
    end)
  end
  for i = 1, need - nMorph do
    add("TEXTURE", string.format("TEXTURE %02d", i), "dense random-phase spectra (airy, noisy)", function(f)
      local r = rng(i * 4447 + 9)
      local ph, am = {}, {}
      local top = 16 + floor((i % 4) * 8 + f * 16)
      for k = 1, top do ph[k] = r() * TP; am[k] = (0.3 + 0.7 * r()) / k ^ (1.2 - 0.6 * f) end
      return wave(function(x)
        local s = 0
        for k = 1, top do s = s + am[k] * sin(TP * k * x + ph[k]) end
        return s
      end)
    end)
  end
  assert(#list == 246, "wavetables: " .. #list)
  return list
end
