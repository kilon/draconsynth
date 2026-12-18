-- presets_ambient.lua : 120 factory presets for ambient music, in three categories of 40:
-- AMBIENT (pads), TEXTURE (moving, grainy and noisy beds) and SOUNDSCAPE (drones, places, weather).
-- They use every oscillator module (FM operator matrix, wavetables, additive, VA) with the rack:
-- filters, LFOs, the mod matrix and effects. presets.lua calls this file with its builders.
local Song = require("song")

return function(B)
  local add, o, VA, WT, ADD, FM, layers, rack = B.add, B.o, B.VA, B.WT, B.ADD, B.FM, B.layers, B.rack

  -- FM with a free operator matrix (FM8 style).
  -- ops = { {ratio, fine, wave, a, d, s, r}, ... } (operators 1..8), mods = { {src, dst, amount}, ... }
  -- (src == dst = feedback), out = { [op] = level } (the carriers)
  local function FMX(ops, mods, out, t)
    FM(1, t)
    for k, op in ipairs(ops) do
      local d = t.fmOps[k]
      d.ratio, d.fine, d.wave = Song.nearestRatio(op[1]), op[2] or 0, op[3] or "sine"
      d.a, d.d, d.s, d.r = op[4] or 0, op[5] or 0, op[6] or 100, op[7] or 2000
    end
    for _, m in ipairs(mods) do t.fmMx[m[1]][m[2]] = m[3] end
    t.fmOut = { 0, 0, 0, 0, 0, 0, 0, 0 }
    for k, v in pairs(out) do t.fmOut[k] = v end
    return t
  end
  -- a preset: sound + rack (+ extra layers, each { sound, rack }; a layer's vol is a percentage of layer 1's).
  -- rack.gain = make-up gain in dB (an EQ in the first effect slot lifting all three bands, at most +12)
  local function P(cat, name, snd, rk, ls)
    add(cat, name, snd)
    if rk and rk.gain then
      local g = math.floor(50 + math.min(12, rk.gain) * 100 / 24 + 0.5)
      table.insert(rk.fx, 1, { "eq", 100, g, g, g, 50 })
      rk.gain = nil
    end
    if rk then rack(snd, rk) end
    if ls then
      local t = {}
      for k, l in pairs(ls) do
        l[1].on = true
        l[1].vol = math.max(1, math.min(64, math.floor(snd.vol * (l[1].vol or 100) / 100 + 0.5)))
        t[k] = l[2] and rack(l[1], l[2]) or l[1]
      end
      layers(snd, t)
    end
  end

  -- envelopes and effects used again and again
  local function E(a, d, s, r, t)
    t = t or {}
    t.a, t.d, t.s, t.r = a, d, s, r
    return t
  end
  local HALL  = { "reverb", 42, 85, 45, 100, 15 }     -- big dark hall
  local SPACE = { "reverb", 50, 95, 35, 100, 25 }     -- huge, bright, long
  local ROOM  = { "reverb", 32, 65, 45, 90, 10 }
  local CHO   = { "chorus", 40, 20, 45, 35, 90 }      -- slow wide chorus
  local ENS   = { "chorus", 55, 30, 60, 40, 100 }     -- string-machine ensemble
  local DLY   = { "delay", 25, 67, 55, 55, 100 }      -- 1/4 note echoes
  local DLYD  = { "delay", 28, 58, 60, 50, 100 }      -- dotted 1/8
  local PHS   = { "phaser", 30, 12, 60, 40, 50 }
  local FLG   = { "flanger", 35, 10, 55, 60, 30 }
  local saw = function(k) return 100 / k end
  local odd = function(k) return k % 2 == 1 and 100 / k or 0 end

  ------------------------------------------------------------------ AMBIENT (pads)
  local C = "AMBIENT"
  P(C, "Aurora Pad", WT("HARMONIC", 15, 40, 5000, E(1200, 1500, 85, 3000, { vol = 64, cut = 70 })),
    { lfo = { [1] = { "sine", 18 }, [2] = { "tri", 12, phase = 25 } }, mod = { { "lfo1", "wtpos", 18 }, { "lfo2", "pan", 35 } },
      gain = 4, fx = { CHO, HALL } })
  P(C, "Nebula", FMX({ { 1, -7, "sine", 1500, 2000, 80, 3000 }, { 2, 0, "sine", 2500, 3000, 60, 3000 },
      { 1, 7, "sine", 1500, 2000, 80, 3000 }, { 3, 0, "sine", 3000, 3000, 50, 3000 } },
      { { 2, 1, 22 }, { 4, 3, 16 } }, { [1] = 70, [3] = 70 }, E(1500, 2000, 90, 3000, { vol = 31 })),
    { lfo = { [1] = { "sine", 15 } }, mod = { { "lfo1", "pan", 30 } }, fx = { CHO, HALL } })
  P(C, "Dragon Breath", VA({ o("saw", 100, 0, -12), o("saw", 100, 0, 12), o("saw", 70, -12, -5), o("saw", 70, -12, 5), o("noise", 12) },
      E(1500, 1500, 90, 3000, { vol = 64, cut = 35, res = 20, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 14 }, [2] = { "smooth", 22 } }, mod = { { "lfo1", "cut", 14 }, { "lfo2", "pan", 25 } }, fx = { CHO, HALL } })
  P(C, "Velvet Dusk", ADD(function(k) return k % 2 == 1 and 100 / k ^ 1.3 or 30 / k end,
      E(1000, 1200, 85, 2500, { vol = 41, cut = 55, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 16 } }, mod = { { "lfo1", "cut", 8 } }, fx = { CHO, ROOM } })
  P(C, "Halo", ADD({ [1] = 100, [2] = 55, [4] = 40, [8] = 28, [16] = 18, [32] = 10 }, E(1800, 2000, 85, 4000, { vol = 30 })),
    { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "pan", 40 } }, fx = { DLY, SPACE } })
  P(C, "Frozen Lake", WT("BELL", 10, 45, 8000, E(900, 2000, 70, 3500, { vol = 40, cut = 65 })),
    { lfo = { [1] = { "sine", 12 } }, mod = { { "lfo1", "wtpos", 12 } }, fx = { DLYD, SPACE } })
  P(C, "Moonlit Voices", WT("VOCAL", 10, 50, 7000, E(1300, 1500, 90, 3000, { vol = 64, cut = 75 })),
    { lfo = { [1] = { "sine", 14 }, [2] = { "sine", 62, delay = 600, fade = 1200 } }, mod = { { "lfo1", "wtpos", 20 }, { "lfo2", "fine", 6 } },
      gain = 5, fx = { CHO, HALL } })
  P(C, "Silk Supersaw", VA({ o("saw", 100, 0, -25), o("saw", 100, 0, -12), o("saw", 100, 0, 0), o("saw", 100, 0, 12), o("saw", 100, 0, 25), o("saw", 60, -12) },
      E(900, 1200, 90, 2500, { vol = 53, cut = 50, res = 10, fmodel = "svf24" })),
    { fx = { CHO, HALL } })
  P(C, "Glass Harmonics", FMX({ { 1, 0, "sine", 800, 2000, 85, 3000 }, { 4, 0, "sine", 1500, 3000, 40, 2500 }, { 7, 0, "sine", 0, 2500, 10, 2000 } },
      { { 2, 1, 14 }, { 3, 1, 6 } }, { [1] = 100 }, E(800, 2000, 85, 3000, { vol = 31 })),
    { lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "pan", 30 } }, fx = { CHO, SPACE } })
  P(C, "Deep Ocean", VA({ o("sine", 100), o("tri", 60, -12), o("saw", 25, 0, 8) },
      E(1600, 2000, 95, 3500, { vol = 64, cut = 30, res = 15, fmodel = "ladder" })),
    { lfo = { [1] = { "smooth", 12 } }, mod = { { "lfo1", "cut", 18 } }, gain = 7, fx = { HALL } })
  P(C, "Warm Blanket", ADD(function(k) return 100 / k ^ 1.5 end, E(900, 1500, 90, 2500, { vol = 64, cut = 45, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "cut", 10 } }, fx = { ENS, ROOM } })
  P(C, "Cathedral Air", ADD({ [1] = 100, [2] = 60, [3] = 35, [4] = 45, [6] = 20, [8] = 25, [16] = 12 }, E(1500, 1000, 100, 4000, { vol = 19 })),
    { fx = { { "reverb", 50, 95, 50, 100, 20 } } })
  P(C, "Solar Wind", WT("FORMANT", 20, 60, 9000, E(1500, 2000, 85, 3500, { vol = 64 })),
    { lfo = { [1] = { "tri", 15 } }, mod = { { "lfo1", "wtpos", 20 } }, fx = { PHS, HALL } })
  P(C, "Ether Organ", FMX({ { 1, -3 }, { 2, 3 }, { 3, -2 }, { 4, 4 }, { 5, 0 }, { 6, -5 }, { 8, 5 } }, {},
      { 100, 55, 35, 40, 18, 22, 14 }, E(1400, 1000, 100, 3000, { vol = 18 })),
    { lfo = { [1] = { "sine", 16 } }, mod = { { "lfo1", "pan", 30 } }, fx = { CHO, HALL } })
  P(C, "Lunar Tide", WT("PWM", 0, 70, 6000, E(1000, 1500, 85, 2500, { vol = 51, cut = 55, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "wtpos", 25 } }, fx = { ENS, HALL } })
  P(C, "Ancient Hall", VA({ o("saw", 100, 0, -8), o("square", 60, -12, 6), o("tri", 50, 12) },
      E(1100, 1500, 90, 3000, { vol = 53, cut = 40, res = 25, fmodel = "ms20" })),
    { lfo = { [1] = { "sine", 14 } }, mod = { { "lfo1", "cut", 12 } }, fx = { CHO, { "reverb", 45, 90, 55, 100, 20 } } })
  P(C, "Hollow Reed Pad", ADD(odd, E(800, 1200, 90, 2200, { vol = 37, cut = 60, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 64, delay = 700, fade = 1200 } }, mod = { { "lfo1", "fine", 6 } }, fx = { CHO, ROOM } })
  P(C, "Celestial", FMX({ { 1, 0, "sine", 1200, 2000, 85, 3500 }, { 3, 0, "sine", 2000, 3000, 50, 3000 }, { 2, 6, "sine", 1200, 2000, 80, 3500 } },
      { { 2, 1, 16 }, { 2, 3, 10 } }, { [1] = 80, [3] = 50 }, E(1200, 2000, 85, 3500, { vol = 12 })),
    { fx = { DLY, SPACE } })
  P(C, "Mist", VA({ o("tri", 100, 0, -10), o("tri", 100, 0, 10), o("tri", 60, 12), o("noise", 18) },
      E(1800, 1500, 90, 3500, { vol = 19, cut = 50, fmodel = "svf24" })),
    { lfo = { [1] = { "smooth", 20 } }, mod = { { "lfo1", "pan", 35 } }, fx = { CHO, SPACE } })
  P(C, "Amber Glow", WT("ORGAN", 20, 40, 8000, E(1000, 1200, 95, 2500, { vol = 64, cut = 60 })),
    { fx = { { "trem", 100, 30, 15, 70, 0 }, CHO, HALL } })
  P(C, "Starlight Veil", ADD({ [1] = 60, [5] = 30, [9] = 40, [13] = 30, [17] = 25, [21] = 18, [27] = 12 }, E(2000, 2000, 80, 4000, { vol = 55 })),
    { lfo = { [1] = { "sine", 22 }, [2] = { "smooth", 30 } }, mod = { { "lfo1", "pan", 50 }, { "lfo2", "level", -10 } }, fx = { DLYD, SPACE } })
  P(C, "FM Cloud", FMX({ { 1, -6, "sine", 1500, 2000, 85, 3000 }, { 1, 0, "sine", 2000, 3000, 60, 3000 },
      { 1, 6, "sine", 1500, 2000, 85, 3000 }, { 2, 0, "sine", 2500, 3000, 50, 3000 } },
      { { 2, 1, 24 }, { 4, 3, 18 }, { 2, 2, 10 } }, { [1] = 70, [3] = 70 }, E(1500, 2000, 90, 3000, { vol = 33 })),
    { lfo = { [1] = { "sine", 16 } }, mod = { { "lfo1", "fmfb", 25 }, { "lfo1", "pan", 25 } }, fx = { CHO, HALL } })
  P(C, "Twilight", VA({ o("pulse25", 100, 0, -9), o("pulse25", 100, 0, 9), o("sine", 50, -12) },
      E(900, 1500, 85, 2500, { vol = 51, cut = 45, res = 15, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 25 } }, mod = { { "lfo1", "fine", 8 }, { "lfo1", "cut", 6 } }, fx = { ENS, HALL } })
  P(C, "Saturn Rings", FMX({ { 1, 0, "sine", 1000, 2000, 90, 3000 }, { 0.5, 0, "sine", 3000, 3000, 70, 3000 }, { 2, 3, "tri", 1000, 2000, 60, 3000 } },
      { { 2, 1, 20 }, { 2, 3, 12 } }, { [1] = 80, [3] = 35 }, E(1000, 2000, 90, 3000, { vol = 38 })),
    { fx = { { "ring", 15, 20, 100, 0 }, CHO, HALL } })
  P(C, "Golden Hour", VA({ o("saw", 100, 0, -10), o("saw", 100, 0, 10), o("tri", 70, -12) },
      E(1200, 1500, 90, 3000, { vol = 37, cut = 18, res = 20, fenv = 45, fa = 4000, fd = 4000, fs = 60, fmodel = "svf24" })),
    { fx = { CHO, HALL } })
  P(C, "Breathing Pad", VA({ o("saw", 100, 0, -7), o("saw", 100, 0, 7), o("square", 50, -12) },
      E(800, 1500, 90, 2500, { vol = 64, cut = 40, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "level", -30 }, { "lfo1", "cut", 12 } }, gain = 7, fx = { CHO, HALL } })
  P(C, "Sacred Drone", ADD({ [1] = 100, [2] = 70, [3] = 80, [6] = 35, [9] = 20, [12] = 12 }, E(2500, 1000, 100, 4000, { vol = 22 })),
    { lfo = { [1] = { "sine", 10 } }, mod = { { "lfo1", "pan", 25 } }, fx = { { "reverb", 50, 95, 50, 100, 20 } } })
  P(C, "Snowfall Pad", WT("DIGITAL", 20, 30, 9000, E(1200, 1500, 85, 3000, { vol = 64, cut = 55 })),
    { lfo = { [1] = { "smooth", 25 } }, mod = { { "lfo1", "wtpos", 12 } }, gain = 10, fx = { { "crush", 25, 70, 20 }, CHO, SPACE } })
  P(C, "Phantom", FMX({ { 1, 0, "sine", 1000, 2000, 90, 3000 }, { 1, 5, "sine", 1500, 3000, 70, 3000 } },
      { { 2, 1, 18 }, { 1, 1, 22 } }, { [1] = 100 }, E(1000, 2000, 90, 3000, { vol = 24 })),
    { fx = { FLG, HALL } })
  P(C, "Opal", WT("HARMONIC", 40, -30, 6000, E(900, 1500, 85, 2800, { vol = 45 })),
    { lfo = { [1] = { "tri", 18 } }, mod = { { "lfo1", "pan", 35 } }, fx = { DLYD, HALL } })
  P(C, "Dreamer", WT("BASIC", 25, 20, 4000, E(1000, 1500, 85, 3000, { vol = 38, cut = 55, fmodel = "svf24" })),
    { fx = { CHO, HALL } },
    { [2] = { ADD({ [1] = 100, [2] = 30, [4] = 30, [8] = 20 }, E(2000, 2000, 80, 3000, { vol = 60, transpose = 12 })), { fx = { SPACE } } } })
  P(C, "Northern Lights", VA({ o("saw", 100, 0, -14), o("saw", 100, 0, 14), o("saw", 50, 12, 4) },
      E(1300, 1500, 90, 3000, { vol = 64, cut = 50, res = 15, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 17 }, [2] = { "tri", 11 } }, mod = { { "lfo1", "pan", 45 }, { "lfo2", "cut", 12 } }, fx = { PHS, CHO, HALL } })
  P(C, "Distant Voices", WT("VOCAL", 30, -40, 8000, E(1500, 1500, 90, 3500, { vol = 64, cut = 65 })),
    { lfo = { [1] = { "sine", 13 } }, mod = { { "lfo1", "wtpos", 15 } }, fx = { CHO, SPACE } },
    { [2] = { ADD(odd, E(2000, 2000, 85, 3500, { vol = 45, transpose = -12, cut = 40 })), { fx = { HALL } } } })
  P(C, "Monolith", VA({ o("square", 100, -12), o("saw", 60, 0, 5), o("sine", 70, -24) },
      E(1500, 2000, 95, 3500, { vol = 43, cut = 28, res = 30, fmodel = "ladder" })),
    { lfo = { [1] = { "sine", 10 } }, mod = { { "lfo1", "cut", 12 } }, fx = { HALL } })
  P(C, "Elysium", FMX({ { 1, -8, "sine", 1200, 2000, 85, 3500 }, { 2, 0, "sine", 2000, 3000, 55, 3000 },
      { 1, 0, "sine", 1200, 2000, 85, 3500 }, { 3, 0, "sine", 2000, 3000, 45, 3000 },
      { 1, 8, "sine", 1200, 2000, 85, 3500 }, { 2, 0, "sine", 2000, 3000, 55, 3000 } },
      { { 2, 1, 18 }, { 4, 3, 12 }, { 6, 5, 18 } }, { [1] = 60, [3] = 60, [5] = 60 }, E(1200, 2000, 90, 3500, { vol = 15 })),
    { lfo = { [1] = { "sine", 15 } }, mod = { { "lfo1", "pan", 25 } }, fx = { CHO, SPACE } })
  P(C, "Soft Focus", ADD({ [1] = 100, [2] = 20, [3] = 12, [4] = 6 }, E(1000, 1000, 95, 2500, { vol = 33 })),
    { fx = { { "chorus", 65, 25, 70, 45, 100 }, HALL } })
  P(C, "Wyrm Slumber", VA({ o("saw", 100, -12, -6), o("saw", 100, -12, 6), o("sine", 80, -24) },
      E(2000, 2000, 95, 4000, { vol = 64, cut = 22, res = 20, fmodel = "ladder" })),
    { lfo = { [1] = { "smooth", 10 } }, mod = { { "lfo1", "cut", 10 } }, fx = { CHO, HALL } })
  P(C, "Spectral Pad", ADD({ 100, 10, 50, 5, 40, 0, 30, 0, 25, 15, 0, 20, 0, 10, 0, 15 }, E(1000, 1500, 85, 3000, { vol = 64, cut = 60, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 15 }, [2] = { "sine", 21 } }, mod = { { "lfo1", "cut", 18 }, { "lfo2", "pan", 35 } }, fx = { CHO, HALL } })
  P(C, "Infinite", WT("SYNC", 5, 40, 10000, E(2000, 2000, 85, 4500, { vol = 64, cut = 50, fmodel = "svf24" })),
    { gain = 8, fx = { CHO, { "reverb", 55, 98, 40, 100, 30 } } })
  P(C, "Lotus", FMX({ { 1, 0, "sine", 1000, 2000, 90, 3000 }, { 1, 0, "sine", 3000, 3000, 80, 3000 }, { 2, 0, "sine", 4000, 4000, 70, 3000 } },
      { { 3, 2, 16 }, { 2, 1, 20 } }, { [1] = 100 }, E(1000, 2000, 90, 3000, { vol = 25 })),
    { lfo = { [1] = { "sine", 14 } }, mod = { { "lfo1", "fmfb", 15 } }, fx = { CHO, HALL } })

  ------------------------------------------------------------------ TEXTURE (movement, grain, noise)
  C = "TEXTURE"
  P(C, "Shimmer Dust", VA({ o("noise", 100) }, E(800, 1500, 70, 3000, { vol = 52, cut = 70, res = 40, ftype = "hp", transpose = 24 })),
    { lfo = { [1] = { "sh", 55 } }, mod = { { "lfo1", "pan", 60 }, { "lfo1", "cut", 10 } }, fx = { DLYD, SPACE } })
  P(C, "Glass Rain", FMX({ { 2, 0, "sine", 0, 1500, 50, 2000 }, { 7, 0, "sine", 0, 800, 20, 1500 } }, { { 2, 1, 20 } }, { [1] = 100 },
      E(500, 1500, 70, 2500, { vol = 50 })),
    { lfo = { [1] = { "sh", 60 }, [2] = { "sh", 58, phase = 50 } }, mod = { { "lfo1", "pan", 70 }, { "lfo2", "level", -40 } }, fx = { DLY, SPACE } })
  P(C, "Crystal Grains", WT("DIGITAL", 50, 0, 1000, E(600, 1500, 80, 2500, { vol = 64 })),
    { lfo = { [1] = { "sh", 62 }, [2] = { "sine", 20 } }, mod = { { "lfo1", "wtpos", 50 }, { "lfo2", "pan", 40 } }, fx = { DLYD, HALL } })
  P(C, "Tape Haze", VA({ o("saw", 100, 0, -6), o("saw", 100, 0, 6), o("noise", 10) },
      E(800, 1500, 85, 2500, { vol = 60, cut = 55, fmodel = "ladder" })),
    { lfo = { [1] = { "smooth", 42 } }, mod = { { "lfo1", "fine", 12 } }, gain = 12, fx = { { "crush", 30, 80, 35 }, CHO, ROOM } })
  P(C, "Rustling Leaves", VA({ o("noise", 100) }, E(1000, 1500, 70, 2500, { vol = 64, cut = 55, res = 55, ftype = "bp" })),
    { lfo = { [1] = { "smooth", 48 }, [2] = { "smooth", 35 } }, mod = { { "lfo1", "cut", 30 }, { "lfo2", "level", -40 }, { "lfo1", "pan", 40 } },
      fx = { HALL } })
  P(C, "Whisper Field", VA({ o("noise", 100) }, E(1200, 1500, 80, 3000, { vol = 64, cut = 50, res = 70, ftype = "bp", fmodel = "svf24" })),
    { lfo = { [1] = { "smooth", 25 } }, mod = { { "lfo1", "cut", 25 } }, fx = { CHO, HALL } },
    { [2] = { WT("VOCAL", 0, 100, 9000, E(1500, 1500, 85, 3000, { vol = 60, cut = 60 })), { fx = { HALL } } } })
  P(C, "Metal Breath", FMX({ { 1, 0, "sine", 1000, 2000, 80, 3000 }, { 1.5, 0, "sine", 2000, 3000, 60, 3000 }, { 3.5, 0, "sine", 3000, 3000, 40, 3000 } },
      { { 2, 1, 26 }, { 3, 2, 18 } }, { [1] = 100 }, E(1000, 2000, 85, 3000, { vol = 31 })),
    { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "fmfb", 20 }, { "lfo1", "pan", 30 } }, fx = { FLG, HALL } })
  P(C, "Pulse Field", VA({ o("square", 100, 0, -5), o("square", 70, 12, 5) }, E(600, 1000, 90, 2500, { vol = 64, cut = 45, fmodel = "svf24" })),
    { fx = { { "trem", 100, 50, 60, 60, 0 }, DLYD, HALL } })
  P(C, "Granular Mist", WT("DIGITAL", 0, 100, 4000, E(1000, 1500, 80, 3000, { vol = 64, cut = 60 })),
    { lfo = { [1] = { "sh", 70 }, [2] = { "sh", 66, phase = 30 } }, mod = { { "lfo1", "wtpos", 35 }, { "lfo2", "pan", 60 }, { "lfo2", "level", -25 } },
      gain = 10, fx = { CHO, SPACE } })
  P(C, "Bowed Metal", FMX({ { 1, 0, "sine", 1500, 2000, 90, 3000 }, { 3.5, 0, "sine", 2000, 2000, 80, 3000 }, { 7, 0, "sine", 2500, 3000, 50, 3000 } },
      { { 2, 1, 22 }, { 3, 1, 10 }, { 1, 1, 18 } }, { [1] = 100 }, E(1500, 2000, 90, 3000, { vol = 16 })),
    { lfo = { [1] = { "sine", 66, delay = 800, fade = 1500 } }, mod = { { "lfo1", "fine", 6 } }, fx = { HALL } })
  P(C, "Bubble Stream", FMX({ { 1, 0, "sine", 0, 300, 60, 1500 }, { 2, 0, "sine", 0, 200, 30, 800 } }, { { 2, 1, 18 } }, { [1] = 100 },
      E(300, 1000, 80, 2000, { vol = 20 })),
    { lfo = { [1] = { "sh", 66 }, [2] = { "sh", 63, phase = 50 } }, mod = { { "lfo1", "pitch", 12 }, { "lfo2", "pan", 60 } }, fx = { DLYD, HALL } })
  P(C, "Static Bloom", VA({ o("noise", 100), o("saw", 40, 0, 8) },
      E(1500, 2000, 80, 3000, { vol = 64, cut = 10, res = 45, fenv = 60, fa = 5000, fd = 4000, fs = 50, fmodel = "svf24" })),
    { fx = { { "crush", 40, 60, 40 }, HALL } })
  P(C, "Spectral Drift", ADD(function(k) return (k % 3 == 1) and 100 / k ^ 0.8 or 15 / k end, E(1000, 1500, 85, 3000, { vol = 64, cut = 50, res = 35, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 22 }, [2] = { "sine", 17 } }, mod = { { "lfo1", "cut", 30 }, { "lfo2", "pan", 45 } }, gain = 6, fx = { CHO, HALL } })
  P(C, "Fractured Glass", FMX({ { 2, 0, "sine", 300, 1500, 70, 2500 }, { 5.5, 0, "sine", 300, 1000, 40, 2000 } },
      { { 2, 1, 24 } }, { [1] = 100 }, E(300, 1500, 75, 2500, { vol = 24 })),
    { lfo = { [1] = { "sh", 50, sync = "1/16" } }, mod = { { "lfo1", "fx1", 40 } }, fx = { { "ring", 35, 55, 30, 0 }, DLYD, SPACE } })
  P(C, "Pulse Chimes", ADD({ [1] = 100, [3] = 50, [5] = 40, [8] = 45, [12] = 30, [17] = 25 }, E(500, 1500, 80, 3000, { vol = 34 })),
    { lfo = { [1] = { "square", 50, sync = "1/8" } }, mod = { { "lfo1", "level", -45 } }, fx = { DLY, SPACE } })
  P(C, "Swarm", VA({ o("saw", 100, 0, -50), o("saw", 100, 0, -30), o("saw", 100, 0, -10), o("saw", 100, 0, 10), o("saw", 100, 0, 30), o("saw", 100, 0, 50) },
      E(1200, 1500, 90, 2500, { vol = 59, cut = 40, res = 20, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 25 } }, mod = { { "lfo1", "cut", 15 } }, fx = { CHO, HALL } })
  P(C, "Rotor", VA({ o("saw", 100, 0, -6), o("square", 60, 0, 6) }, E(600, 1000, 90, 2000, { vol = 64, cut = 50, fmodel = "svf24" })),
    { fx = { { "phaser", 50, 55, 70, 50, 60 }, { "trem", 100, 55, 20, 100, 0 }, ROOM } })
  P(C, "Dust Devils", VA({ o("noise", 100) }, E(800, 1500, 80, 2500, { vol = 64, cut = 40, res = 75, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 40 }, [2] = { "sine", 33 } }, mod = { { "lfo1", "cut", 35 }, { "lfo2", "pan", 60 } }, fx = { PHS, HALL } })
  P(C, "Ghost Strings", WT("FORMANT", 40, 30, 7000, E(1200, 1500, 85, 3000, { vol = 64 })),
    { lfo = { [1] = { "sine", 62, delay = 600, fade = 1500 } }, mod = { { "lfo1", "fine", 8 } }, fx = { { "flanger", 40, 8, 60, 70, 40 }, HALL } })
  P(C, "Circuit Hum", VA({ o("square", 100, -12), o("pulse12", 40, 7) }, E(600, 1000, 90, 2000, { vol = 64, cut = 40, res = 30, fmodel = "ms20" })),
    { lfo = { [1] = { "sh", 45 } }, mod = { { "lfo1", "cut", 12 } }, fx = { { "ring", 30, 40, 50, 0 }, HALL } })
  P(C, "Rain on Tin", FMX({ { 3, 0, "sine", 0, 400, 30, 800 }, { 7, 0, "sine", 0, 300, 20, 500 }, { 11, 0, "sine", 0, 200, 10, 400 } },
      { { 2, 1, 22 }, { 3, 1, 14 } }, { [1] = 100 }, E(200, 1000, 80, 1500, { vol = 62 })),
    { lfo = { [1] = { "sh", 72 }, [2] = { "sh", 70, phase = 40 } }, mod = { { "lfo1", "level", -60 }, { "lfo2", "pan", 70 }, { "lfo2", "fine", 20 } },
      fx = { HALL } })
  P(C, "Wind Chimes Bed", ADD({ [1] = 100, [4] = 40, [7] = 35, [11] = 30, [15] = 20, [22] = 15 }, E(600, 2000, 70, 3500, { vol = 20 })),
    { lfo = { [1] = { "sh", 40 }, [2] = { "sh", 37, phase = 50 } }, mod = { { "lfo1", "fine", 18 }, { "lfo2", "pan", 60 } }, fx = { DLYD, SPACE } })
  P(C, "Bit Fog", WT("PWM", 30, 50, 5000, E(800, 1500, 85, 2500, { vol = 64, cut = 50 })),
    { lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "wtpos", 25 } }, fx = { { "crush", 60, 45, 30 }, CHO, HALL } })
  P(C, "Throat Singer", WT("VOCAL", 20, 0, 1000, E(800, 1200, 90, 2500, { vol = 57, transpose = -12 })),
    { lfo = { [1] = { "tri", 30 } }, mod = { { "lfo1", "wtpos", 40 } }, fx = { ROOM } })
  P(C, "Comb Pad", VA({ o("saw", 100, 0, -4), o("saw", 80, 0, 4) }, E(900, 1500, 85, 2500, { vol = 32, cut = 60 })),
    { fx = { { "flanger", 55, 6, 70, 85, 60 }, HALL } })
  P(C, "Insect Choir", VA({ o("pulse12", 100, 12, -8), o("pulse12", 100, 12, 8) }, E(800, 1200, 80, 2500, { vol = 53, cut = 60, res = 20 })),
    { lfo = { [1] = { "sine", 78 }, [2] = { "sh", 50 } }, mod = { { "lfo1", "fine", 10 }, { "lfo2", "pan", 50 } }, fx = { HALL } })
  P(C, "Iron Lung", VA({ o("noise", 100), o("sine", 30, -12) }, E(1000, 1500, 85, 2500, { vol = 64, cut = 30, res = 30, fmodel = "ladder" })),
    { lfo = { [1] = { "sine", 24 } }, mod = { { "lfo1", "level", -60 }, { "lfo1", "cut", 20 } }, gain = 10, fx = { ROOM } })
  P(C, "Magnet Field", FMX({ { 1, 0, "sine", 500, 2000, 85, 2500 }, { 1, 2, "saw", 1000, 2000, 70, 2500 } },
      { { 2, 1, 30 }, { 2, 2, 40 } }, { [1] = 100 }, E(600, 2000, 85, 2500, { vol = 30 })),
    { lfo = { [1] = { "sine", 26 }, [2] = { "smooth", 30 } }, mod = { { "lfo1", "fmfb", 45 }, { "lfo2", "pan", 40 } }, fx = { PHS, HALL } })
  P(C, "Prism Sweep", ADD(saw, E(900, 1500, 85, 2500, { vol = 64, cut = 45, res = 30, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 15 } }, mod = { { "lfo1", "cut", 25 } }, fx = { { "phaser", 45, 10, 75, 55, 80 }, HALL } })
  P(C, "Liquid Light", FMX({ { 1, 0, "sine", 800, 2000, 85, 3000 }, { 2, 0, "sine", 1200, 2000, 70, 3000 } },
      { { 2, 1, 25 } }, { [1] = 100 }, E(800, 2000, 85, 3000, { vol = 29 })),
    { lfo = { [1] = { "sine", 30 }, [2] = { "tri", 20 } }, mod = { { "lfo1", "fmfb", 35 }, { "lfo2", "pan", 35 } }, fx = { CHO, DLYD, HALL } })
  P(C, "Hollow Wind", VA({ o("noise", 100) }, E(1500, 2000, 85, 3500, { vol = 33, cut = 45, res = 85, ftype = "bp" })),
    { lfo = { [1] = { "smooth", 20 }, [2] = { "smooth", 27 } }, mod = { { "lfo1", "cut", 30 }, { "lfo2", "pan", 60 } }, fx = { SPACE } })
  P(C, "Shifting Sands", WT("FOLD", 0, 60, 9000, E(1000, 1500, 85, 3000, { vol = 64, cut = 55, fmodel = "svf24" })),
    { lfo = { [1] = { "smooth", 22 } }, mod = { { "lfo1", "wtpos", 25 }, { "lfo1", "pan", 30 } }, fx = { CHO, HALL } })
  P(C, "Sonar Pulse", VA({ o("sine", 100), o("sine", 25, 19) }, E(400, 1000, 90, 3000, { vol = 18 })),
    { lfo = { [1] = { "sine", 50, sync = "1/2" } }, mod = { { "lfo1", "level", -70 } }, fx = { { "delay", 35, 67, 65, 40, 100 }, SPACE } })
  P(C, "Clockwork Haze", VA({ o("saw", 100, 0, -8), o("pulse25", 70, 0, 8) }, E(800, 1500, 85, 2500, { vol = 47, cut = 35, res = 40, fmodel = "svf24" })),
    { lfo = { [1] = { "sh", 50, sync = "1/16" } }, mod = { { "lfo1", "cut", 25 } }, fx = { DLYD, HALL } })
  P(C, "Frost Crackle", VA({ o("noise", 100) }, E(800, 1500, 70, 2500, { vol = 64, cut = 65, ftype = "hp", transpose = 12 })),
    { lfo = { [1] = { "sh", 75 } }, mod = { { "lfo1", "level", -60 }, { "lfo1", "pan", 50 } }, fx = { { "crush", 50, 50, 55 }, HALL } })
  P(C, "Gilded Drift", ADD({ [1] = 100, [2] = 45, [3] = 30, [5] = 25, [8] = 20, [12] = 15 }, E(1200, 1500, 85, 3000, { vol = 30 })),
    { lfo = { [1] = { "smooth", 18 } }, mod = { { "lfo1", "fine", 10 } }, fx = { CHO, DLY, HALL } })
  P(C, "Coil Whine", FMX({ { 1, 0, "sine", 800, 2000, 85, 2500 }, { 13, 0, "sine", 1500, 2000, 50, 2000 }, { 1, 9, "sine", 800, 2000, 85, 2500 } },
      { { 2, 1, 10 }, { 2, 3, 10 } }, { [1] = 70, [3] = 70 }, E(800, 2000, 85, 2500, { vol = 21 })),
    { fx = { ROOM } })
  P(C, "Deep Pulse", VA({ o("sine", 100, -12), o("tri", 50) }, E(500, 1000, 95, 2500, { vol = 20 })),
    { lfo = { [1] = { "sine", 50, sync = "1/4" } }, mod = { { "lfo1", "level", -50 } }, fx = { ROOM } })
  P(C, "Ember Glow", VA({ o("saw", 100, 0, -6), o("saw", 80, 0, 6) }, E(900, 1500, 85, 2500, { vol = 40, cut = 35, res = 30, drive = 40, fmodel = "ladder" })),
    { lfo = { [1] = { "smooth", 20 } }, mod = { { "lfo1", "cut", 20 } }, fx = { { "drive", 35, 30, 45, 0, 55 }, HALL } })
  P(C, "Vapor Trail", WT("HARMONIC", 30, 50, 4000, E(800, 1500, 80, 3000, { vol = 64 })),
    { lfo = { [1] = { "tri", 20 } }, mod = { { "lfo1", "pan", 40 } }, fx = { { "delay", 40, 58, 75, 45, 100 }, SPACE } })

  ------------------------------------------------------------------ SOUNDSCAPE (drones, places, weather)
  C = "SOUNDSCAPE"
  P(C, "Abyss", VA({ o("saw", 100, 0, -10), o("saw", 100, 0, 10), o("noise", 20) },
      E(2500, 2000, 95, 4500, { vol = 24, cut = 20, res = 25, fmodel = "ladder", transpose = -24 })),
    { lfo = { [1] = { "smooth", 12 } }, mod = { { "lfo1", "cut", 15 } }, fx = { { "reverb", 50, 98, 60, 100, 20 } } })
  P(C, "Dragon's Lair", VA({ o("saw", 100, -12, -7), o("square", 70, -12, 7), o("sine", 80, -24) },
      E(2000, 2000, 95, 4000, { vol = 22, cut = 25, res = 30, fmodel = "ms20", drive = 30 })),
    { lfo = { [1] = { "sine", 10 } }, mod = { { "lfo1", "cut", 12 } }, fx = { HALL } },
    { [2] = { VA({ o("noise", 100) }, E(3000, 2000, 80, 4000, { vol = 50, cut = 35, res = 70, ftype = "bp" })),
      { lfo = { [1] = { "smooth", 25 } }, mod = { { "lfo1", "cut", 30 }, { "lfo1", "pan", 60 } }, fx = { HALL } } } })
  P(C, "Cosmic Drift", FMX({ { 1, 0, "sine", 1500, 2000, 90, 4000 }, { 1, 4, "sine", 2000, 2000, 80, 4000 }, { 2, 0, "sine", 2500, 3000, 70, 4000 },
      { 0.5, 0, "sine", 3000, 3000, 70, 4000 }, { 3, -4, "sine", 3500, 3000, 60, 4000 } },
      { { 5, 4, 15 }, { 4, 3, 15 }, { 3, 2, 15 }, { 2, 1, 18 } }, { [1] = 100 }, E(1500, 2000, 90, 4000, { vol = 22 })),
    { lfo = { [1] = { "sine", 12 } }, mod = { { "lfo1", "pan", 35 }, { "lfo1", "fmfb", 15 } }, fx = { CHO, SPACE } })
  P(C, "Arctic Night", VA({ o("noise", 100) }, E(2500, 2000, 85, 4000, { vol = 27, cut = 40, res = 70, ftype = "bp" })),
    { lfo = { [1] = { "smooth", 18 }, [2] = { "smooth", 26 } }, mod = { { "lfo1", "cut", 30 }, { "lfo2", "pan", 60 } }, fx = { SPACE } },
    { [2] = { ADD({ [1] = 100, [3] = 30, [5] = 20, [8] = 25 }, E(3000, 2000, 80, 4000, { vol = 60, transpose = 24 })), { fx = { DLYD, SPACE } } } })
  P(C, "Volcanic Rumble", VA({ o("noise", 100), o("saw", 60, -24) }, E(2000, 2000, 95, 4000, { vol = 37, cut = 15, res = 35, fmodel = "ladder", drive = 50 })),
    { lfo = { [1] = { "smooth", 30 } }, mod = { { "lfo1", "cut", 15 }, { "lfo1", "level", -25 } }, fx = { { "drive", 40, 45, 30, 0, 50 }, HALL } })
  P(C, "Temple Fog", FMX({ { 1, 0, "sine", 0, 4000, 30, 4000 }, { 3.5, 0, "sine", 0, 3000, 20, 3000 } }, { { 2, 1, 24 } }, { [1] = 100 },
      E(20, 4000, 40, 4500, { vol = 53 })),
    { fx = { SPACE } },
    { [2] = { ADD(odd, E(2500, 2000, 85, 4000, { vol = 45, cut = 45 })), { fx = { CHO, HALL } } } })
  P(C, "Underwater", VA({ o("sine", 100), o("tri", 50, 12, 6), o("noise", 10) }, E(1500, 2000, 90, 3500, { vol = 64, cut = 25, res = 40, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 22 }, [2] = { "smooth", 30 } }, mod = { { "lfo1", "cut", 20 }, { "lfo2", "fine", 8 } }, fx = { { "chorus", 60, 35, 70, 50, 100 }, HALL } })
  P(C, "Desert Night", WT("FORMANT", 15, 30, 9000, E(2000, 2000, 85, 4000, { vol = 64, cut = 55 })),
    { lfo = { [1] = { "sine", 64, delay = 1500, fade = 2000 } }, mod = { { "lfo1", "fine", 8 } }, gain = 5, fx = { DLYD, HALL } },
    { [2] = { VA({ o("noise", 100) }, E(3000, 2000, 70, 4000, { vol = 35, cut = 60, ftype = "hp" })), { lfo = { [1] = { "smooth", 20 } }, mod = { { "lfo1", "pan", 60 } } } } })
  P(C, "Sky Cathedral", ADD({ [1] = 100, [2] = 80, [3] = 40, [4] = 60, [6] = 30, [8] = 40, [12] = 15, [16] = 20 }, E(2000, 1500, 100, 5000, { vol = 21 })),
    { fx = { DLY, { "reverb", 55, 98, 55, 100, 30 } } })
  P(C, "Lost Signal", VA({ o("square", 100), o("sine", 60, 19) }, E(1000, 1500, 85, 3000, { vol = 51, cut = 55, res = 30, fmodel = "ms20" })),
    { lfo = { [1] = { "sh", 55 }, [2] = { "sine", 40 } }, mod = { { "lfo1", "cut", 20 }, { "lfo2", "fine", 8 }, { "lfo1", "level", -30 } },
      fx = { { "ring", 30, 30, 0, 0 }, { "crush", 40, 50, 40 }, DLYD, HALL } })
  P(C, "Deep Space", FMX({ { 1, 0, "sine", 2000, 3000, 85, 4500 }, { 1.5, 7, "sine", 3000, 3000, 70, 4500 }, { 0.5, 0, "sine", 4000, 4000, 60, 4500 } },
      { { 2, 1, 20 }, { 3, 2, 18 }, { 3, 3, 15 } }, { [1] = 100 }, E(2000, 3000, 85, 4500, { vol = 16 })),
    { lfo = { [1] = { "sine", 10 } }, mod = { { "lfo1", "fmfb", 20 }, { "lfo1", "pan", 30 } }, fx = { { "reverb", 55, 98, 40, 100, 30 } } })
  P(C, "Forest Dawn", ADD({ [1] = 100, [2] = 40, [3] = 30, [5] = 15 }, E(2000, 2000, 85, 3500, { vol = 42, cut = 60, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 15 } }, mod = { { "lfo1", "cut", 8 } }, fx = { CHO, HALL } },
    { [2] = { VA({ o("noise", 100) }, E(2500, 2000, 70, 3500, { vol = 30, cut = 65, res = 60, ftype = "bp" })),
      { lfo = { [1] = { "sh", 60 } }, mod = { { "lfo1", "cut", 30 }, { "lfo1", "pan", 60 }, { "lfo1", "level", -50 } } } } })
  P(C, "Storm Front", VA({ o("noise", 100) }, E(2000, 2000, 90, 4000, { vol = 64, cut = 30, res = 40, fmodel = "svf24" })),
    { lfo = { [1] = { "smooth", 28 }, [2] = { "smooth", 22 } }, mod = { { "lfo1", "cut", 35 }, { "lfo2", "pan", 60 }, { "lfo1", "level", -30 } }, gain = 6, fx = { HALL } },
    { [2] = { VA({ o("saw", 100, -12, -8), o("saw", 100, -12, 8) }, E(2500, 2000, 90, 4000, { vol = 50, cut = 20, fmodel = "ladder" })), { fx = { HALL } } } })
  P(C, "Ocean Waves", VA({ o("noise", 100) }, E(2000, 2000, 90, 4000, { vol = 64, cut = 40, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 18 }, [2] = { "sine", 13 } }, mod = { { "lfo1", "level", -70 }, { "lfo1", "cut", 25 }, { "lfo2", "pan", 45 } }, gain = 6, fx = { HALL } })
  P(C, "Starship Hum", VA({ o("saw", 100, -12), o("square", 60, -24), o("saw", 40, 7, 6) }, E(1500, 1500, 95, 3000, { vol = 64, cut = 30, res = 20, fmodel = "ladder" })),
    { lfo = { [1] = { "sine", 28 } }, mod = { { "lfo1", "level", -10 } }, gain = 4, fx = { { "phaser", 40, 8, 65, 50, 50 }, HALL } })
  P(C, "Black Hole", FMX({ { 0.5, 0, "sine", 2000, 3000, 90, 5000 }, { 0.5, 3, "saw", 3000, 3000, 80, 5000 } },
      { { 2, 1, 30 }, { 2, 2, 35 }, { 1, 1, 20 } }, { [1] = 100 }, E(2000, 3000, 95, 5000, { vol = 16 })),
    { lfo = { [1] = { "smooth", 12 } }, mod = { { "lfo1", "fmfb", 30 } }, fx = { { "reverb", 50, 98, 70, 100, 20 } } })
  P(C, "Ruins", WT("SYNC", 30, -30, 10000, E(1500, 2000, 85, 4000, { vol = 64, cut = 45, res = 20, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 12 } }, mod = { { "lfo1", "cut", 12 } }, fx = { DLYD, HALL } })
  P(C, "Floating City", FMX({ { 1, 0, "sine", 0, 3000, 40, 4000 }, { 4, 0, "sine", 0, 2000, 20, 3000 }, { 2, 0, "sine", 0, 3000, 30, 4000 }, { 7, 0, "sine", 0, 1500, 10, 2000 } },
      { { 2, 1, 18 }, { 4, 3, 14 } }, { [1] = 70, [3] = 40 }, E(10, 3000, 50, 4000, { vol = 64 })),
    { fx = { DLY, SPACE } },
    { [2] = { WT("HARMONIC", 20, 30, 8000, E(2500, 2000, 85, 4000, { vol = 50, cut = 55 })), { fx = { CHO, HALL } } } })
  P(C, "Aurora Borealis", VA({ o("saw", 100, 0, -12), o("saw", 100, 0, 12), o("saw", 70, 7, 4) }, E(2000, 2000, 90, 4000, { vol = 31, cut = 45, res = 20, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 15 }, [2] = { "tri", 10 } }, mod = { { "lfo1", "pan", 50 }, { "lfo2", "cut", 15 } }, fx = { PHS, HALL } },
    { [2] = { ADD({ [1] = 100, [2] = 40, [4] = 30, [8] = 20 }, E(3000, 2000, 80, 4000, { vol = 45, transpose = 24 })), { fx = { SPACE } } } })
  P(C, "Mountain Echo", WT("HARMONIC", 20, 20, 3000, E(800, 2000, 75, 3500, { vol = 51 })),
    { fx = { { "delay", 40, 67, 70, 40, 100 }, SPACE } })
  P(C, "Cave Drips", FMX({ { 1, 0, "sine", 0, 400, 0, 400 }, { 2, 0, "sine", 0, 150, 0, 150 } }, { { 2, 1, 30 } }, { [1] = 100 },
      E(0, 600, 0, 600, { vol = 40, transpose = 12, penv = 7, pd = 80 })),
    { lfo = { [1] = { "sh", 30 } }, mod = { { "lfo1", "pan", 60 }, { "lfo1", "fine", 30 } }, fx = { { "delay", 45, 58, 70, 45, 100 }, SPACE } })
  P(C, "Ritual Drone", ADD({ [1] = 100, [2] = 80, [3] = 70, [4] = 30, [5] = 20, [6] = 25 }, E(2000, 1500, 100, 4000, { vol = 38, cut = 50, fmodel = "svf24", transpose = -12 })),
    { lfo = { [1] = { "sine", 8 } }, mod = { { "lfo1", "cut", 15 } }, fx = { { "trem", 100, 25, 20, 60, 0 }, HALL } })
  P(C, "Distant Thunder", VA({ o("noise", 100) }, E(2500, 3000, 60, 5000, { vol = 64, cut = 12, res = 20, fmodel = "ladder", transpose = -24 })),
    { lfo = { [1] = { "smooth", 25 } }, mod = { { "lfo1", "level", -50 }, { "lfo1", "cut", 10 } }, fx = { { "reverb", 55, 98, 80, 100, 20 } } })
  P(C, "Eclipse", VA({ o("saw", 100, 0, -9), o("saw", 100, 0, 9), o("square", 60, -12) },
      E(900, 2000, 95, 4500, { vol = 36, cut = 14, res = 35, fenv = 60, fa = 8000, fd = 6000, fs = 60, fmodel = "svf24" })),
    { fx = { CHO, SPACE } })
  P(C, "Nebula Storm", WT("DIGITAL", 40, 50, 8000, E(1500, 2000, 85, 3500, { vol = 64, cut = 55 })),
    { lfo = { [1] = { "smooth", 30 } }, mod = { { "lfo1", "wtpos", 25 }, { "lfo1", "pan", 40 } }, gain = 7, fx = { CHO, HALL } },
    { [2] = { VA({ o("noise", 100) }, E(2500, 2000, 70, 3500, { vol = 35, cut = 40, res = 60, ftype = "bp" })),
      { lfo = { [1] = { "smooth", 35 } }, mod = { { "lfo1", "cut", 30 } } } } })
  P(C, "Frozen Time", ADD({ [1] = 100, [3] = 45, [5] = 35, [8] = 40, [12] = 25, [17] = 20, [23] = 12 }, E(50, 5000, 40, 5000, { vol = 36 })),
    { fx = { DLYD, { "reverb", 55, 98, 40, 100, 30 } } })
  P(C, "Ghost Ship", VA({ o("saw", 100, 0, -15), o("saw", 100, 0, 15) }, E(1500, 2000, 85, 3500, { vol = 64, cut = 35, res = 25, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 14 } }, mod = { { "lfo1", "fine", 10 } }, gain = 8, fx = { { "flanger", 45, 6, 65, 75, 40 }, HALL } },
    { [2] = { VA({ o("noise", 100) }, E(2500, 2000, 70, 3500, { vol = 30, cut = 30, res = 60, ftype = "bp" })),
      { lfo = { [1] = { "smooth", 18 } }, mod = { { "lfo1", "cut", 25 }, { "lfo1", "pan", 50 } } } } })
  P(C, "Machine Dream", FMX({ { 1, 0, "sine", 500, 2000, 80, 3000 }, { 2.5, 0, "square", 1000, 2000, 50, 2500 }, { 5.5, 0, "sine", 0, 1000, 30, 2000 } },
      { { 2, 1, 20 }, { 3, 2, 18 } }, { [1] = 100 }, E(500, 2000, 80, 3000, { vol = 25 })),
    { lfo = { [1] = { "sh", 50, sync = "1/8" } }, mod = { { "lfo1", "fmfb", 25 } }, fx = { { "crush", 35, 55, 30 }, DLYD, HALL } })
  P(C, "Haunted Choir", WT("VOCAL", 40, -40, 9000, E(2000, 2000, 90, 4000, { vol = 64, cut = 60, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 60 }, [2] = { "smooth", 15 } }, mod = { { "lfo1", "fine", 10 }, { "lfo2", "wtpos", 20 } }, gain = 5, fx = { CHO, SPACE } },
    { [2] = { WT("VOCAL", 80, -60, 9000, E(2500, 2000, 85, 4000, { vol = 60, transpose = -12, cut = 45 })), { fx = { HALL } } } })
  P(C, "Celestial Gate", ADD({ [1] = 100, [2] = 50, [4] = 40, [8] = 30, [12] = 15, [16] = 20, [24] = 10 }, E(2000, 2000, 85, 4500, { vol = 22 })),
    { lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "pan", 45 } }, fx = { DLY, SPACE } },
    { [2] = { FMX({ { 1, 5, "sine", 3000, 2000, 80, 4000 }, { 2, 0, "sine", 3000, 3000, 50, 4000 } }, { { 2, 1, 15 } }, { [1] = 100 },
      E(3000, 2000, 85, 4500, { vol = 55, transpose = -12 })), { fx = { HALL } } } })
  P(C, "Magma Flow", VA({ o("saw", 100, -12, -6), o("saw", 100, -12, 6), o("square", 50, -24) },
      E(1500, 2000, 95, 3500, { vol = 15, cut = 25, res = 40, fmodel = "ms20", drive = 50 })),
    { lfo = { [1] = { "sine", 13 } }, mod = { { "lfo1", "cut", 20 } }, fx = { { "drive", 30, 35, 40, 0, 55 }, HALL } })
  P(C, "Lunar Base", VA({ o("square", 100), o("tri", 60, -12) }, E(1200, 1500, 90, 3000, { vol = 36, cut = 45, res = 20, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "fx1", 30 } }, fx = { { "ring", 30, 35, 0, 0 }, DLYD, SPACE } })
  P(C, "Dreamscape", FMX({ { 1, -5, "sine", 1500, 2000, 85, 4000 }, { 2, 0, "sine", 2500, 3000, 50, 4000 }, { 1, 5, "sine", 1500, 2000, 85, 4000 },
      { 3, 0, "sine", 2500, 3000, 40, 4000 }, { 2, 0, "sine", 1500, 2000, 70, 4000 }, { 4, 0, "sine", 2500, 3000, 35, 4000 } },
      { { 2, 1, 16 }, { 4, 3, 14 }, { 6, 5, 12 } }, { [1] = 60, [3] = 60, [5] = 35 }, E(1500, 2000, 90, 4000, { vol = 29 })),
    { lfo = { [1] = { "sine", 14 } }, mod = { { "lfo1", "pan", 35 } }, fx = { CHO, SPACE } },
    { [2] = { WT("BASIC", 10, 10, 6000, E(2500, 2000, 85, 4000, { vol = 45, transpose = -12, cut = 40 })), { fx = { HALL } } } })
  P(C, "Ancient Forest", WT("ORGAN", 10, 30, 9000, E(1500, 2000, 90, 3500, { vol = 64, cut = 50, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 15 } }, mod = { { "lfo1", "cut", 10 } }, fx = { CHO, HALL } },
    { [2] = { VA({ o("noise", 100) }, E(2500, 2000, 70, 3500, { vol = 25, cut = 70, res = 50, ftype = "bp" })),
      { lfo = { [1] = { "sh", 55 } }, mod = { { "lfo1", "cut", 25 }, { "lfo1", "pan", 50 }, { "lfo1", "level", -40 } } } } })
  P(C, "Time Lapse", VA({ o("saw", 100, 0, -8), o("saw", 100, 0, 8), o("tri", 60, 12) }, E(1200, 1500, 90, 3000, { vol = 55, cut = 40, res = 35, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 40 }, [2] = { "sine", 8 } }, mod = { { "lfo1", "cut", 20 }, { "lfo2", "lfo1rate", 60 } }, fx = { DLYD, HALL } })
  P(C, "Solar Flare", WT("FOLD", 10, 70, 7000, E(1500, 2000, 85, 3500, { vol = 31, cut = 60, drive = 30, fmodel = "ms20" })),
    { lfo = { [1] = { "sine", 16 } }, mod = { { "lfo1", "wtpos", 15 } }, fx = { { "drive", 30, 30, 50, 0, 50 }, PHS, HALL } })
  P(C, "Sunken Temple", ADD({ [1] = 100, [2] = 30, [3] = 60, [5] = 40, [7] = 25, [9] = 15 }, E(2000, 2000, 90, 4000, { vol = 64, cut = 42, res = 30, fmodel = "ladder" })),
    { lfo = { [1] = { "smooth", 14 } }, mod = { { "lfo1", "cut", 18 } }, gain = 12, fx = { { "chorus", 50, 15, 60, 45, 100 }, { "reverb", 50, 98, 75, 100, 25 } } })
  P(C, "Wyrmsong", WT("VOCAL", 50, 40, 8000, E(1500, 2000, 90, 3500, { vol = 27, cut = 65 })),
    { lfo = { [1] = { "sine", 62, delay = 1000, fade = 2000 } }, mod = { { "lfo1", "fine", 10 } }, fx = { CHO, HALL } },
    { [2] = { FMX({ { 0.5, 0, "sine", 2000, 3000, 90, 4000 }, { 1, 0, "sine", 2500, 3000, 70, 4000 } }, { { 2, 1, 22 } }, { [1] = 100 },
      E(2000, 3000, 90, 4000, { vol = 50 })), { fx = { HALL } } } })
  P(C, "Infinite Horizon", VA({ o("saw", 100, 0, -20), o("saw", 100, 0, -7), o("saw", 100, 0, 7), o("saw", 100, 0, 20), o("sine", 60, -12) },
      E(1800, 2000, 90, 4500, { vol = 41, cut = 45, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 12 } }, mod = { { "lfo1", "cut", 10 } }, fx = { CHO, { "delay", 30, 67, 65, 50, 100 }, SPACE } })
  P(C, "Last Light", FMX({ { 1, 0 }, { 2, -4 }, { 3, 4 }, { 4, -6 }, { 5, 6 }, { 6, -3 }, { 7, 3 }, { 8, 0 } }, {},
      { 100, 45, 30, 25, 18, 14, 10, 8 }, E(2500, 2000, 95, 5000, { vol = 23, cut = 60, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 10 }, [2] = { "tri", 14 } }, mod = { { "lfo1", "cut", 12 }, { "lfo2", "pan", 30 } }, fx = { CHO, SPACE } })
end
