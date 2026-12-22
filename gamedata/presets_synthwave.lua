-- presets_synthwave.lua : 120 factory presets for synthwave / retrowave / outrun, in six categories of 20:
-- SW BASS, SW LEAD, SW PAD, SW ARP (arpeggios and plucks), SW KEYS (poly brass, stabs, FM pianos and bells)
-- and SW DRUMS (big kicks, gated snares, toms, claps, hats, risers). 80s analog polysynths, FM keys and
-- wavetables, with chorus, delays and big reverbs. presets.lua calls this file with its builders (B).
return function(B)
  local o, VA, WT, ADD, FMX, P, E = B.o, B.VA, B.WT, B.ADD, B.FMX, B.P, B.E

  -- effects used again and again
  local CHO   = { "chorus", 45, 30, 50, 35, 100 }     -- 80s stereo chorus
  local JUNO  = { "chorus", 60, 40, 60, 40, 100 }     -- thick ensemble
  local DLYD  = { "delay", 25, 58, 50, 50, 100 }      -- dotted 1/8 echoes
  local DLY8  = { "delay", 22, 42, 40, 50, 100 }      -- 1/8 echoes
  local DLY4  = { "delay", 25, 67, 50, 55, 100 }      -- 1/4 echoes
  local VERB  = { "reverb", 30, 70, 40, 90, 10 }
  local BIG   = { "reverb", 40, 85, 40, 100, 15 }     -- big 80s plate / hall
  local GATE  = { "reverb", 45, 60, 30, 100, 0 }      -- short loud room for gated drums
  local COMP  = { "comp", 100, 40, 45, 10, 30 }
  local PHS   = { "phaser", 30, 20, 60, 40, 50 }
  local VIB   = { "sine", 70, delay = 350, fade = 600 }

  ------------------------------------------------------------------ SW BASS
  local C = "SW BASS"
  P(C, "Outrun Bass", VA({ o("saw", 100, 0, -6), o("saw", 100, 0, 6), o("square", 60, -12) },
      E(1, 300, 50, 80, { vol = 62, cut = 30, res = 35, fenv = 45, fd = 180, fs = 10, fmodel = "ladder", ktrack = 30 })),
    { mod = { { "vel", "cut", 20 } }, gain = 4, fx = { COMP } })
  P(C, "Night Drive Bass", VA({ o("square", 100), o("saw", 70, 0, 5) },
      E(1, 250, 60, 60, { vol = 54, cut = 35, res = 25, fenv = 35, fd = 150, fs = 20, fmodel = "ladder" })),
    { fx = { COMP } })
  P(C, "Pulse Rider", VA({ o("pulse25", 100), o("pulse25", 60, -12, 4) },
      E(0, 180, 30, 50, { vol = 64, cut = 40, res = 30, fenv = 40, fd = 100, fs = 0, fmodel = "ladder" })),
    { gain = 6, fx = { COMP } })
  P(C, "Neon Sub", VA({ o("sine", 100), o("tri", 45, 12) }, E(2, 300, 90, 80, { vol = 16 })), { fx = { COMP } })
  P(C, "Chrome Bass", FMX({ { 1, 0, "sine", 0, 500, 60, 100 }, { 1, 0, "sine", 0, 300, 20, 100 } },
      { { 2, 1, 35 }, { 2, 2, 20 } }, { [1] = 100 }, E(1, 400, 60, 80, { vol = 29 })),
    { fx = { { "eq", 100, 60, 45, 50, 30 }, COMP } })
  P(C, "Analog Pluck Bass", VA({ o("saw", 100), o("saw", 60, -12) },
      E(0, 300, 15, 60, { vol = 40, cut = 30, res = 40, fenv = 60, fd = 120, fs = 0, fmodel = "ladder", ktrack = 40 })),
    { mod = { { "vel", "cut", 25 } }, gain = 7, fx = {} })
  P(C, "Grid Runner", VA({ o("saw", 100, 0, -9), o("saw", 100, 0, 9), o("sine", 60, -12) },
      E(1, 300, 70, 70, { vol = 15, cut = 32, res = 30, drive = 35, fenv = 35, fd = 160, fs = 30, fmodel = "ms20" })),
    { fx = { { "drive", 30, 30, 50, 0, 55 }, COMP } })
  P(C, "Retro Reese", VA({ o("saw", 100, 0, -15), o("saw", 100, 0, 15), o("sine", 50, -12) },
      E(5, 400, 100, 120, { vol = 27, cut = 40, res = 20, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 30 } }, mod = { { "lfo1", "cut", 12 } }, fx = { { "chorus", 30, 25, 40, 30, 80 }, COMP } })
  P(C, "Laser Bass", VA({ o("saw", 100), o("square", 50, -12) },
      E(0, 300, 40, 60, { vol = 64, cut = 45, res = 30, penv = 12, pd = 40, fmodel = "ladder" })),
    { gain = 6, fx = { COMP } })
  P(C, "DX Slap", FMX({ { 1, 0, "sine", 0, 600, 30, 100 }, { 1, 0, "sine", 0, 150, 10, 80 }, { 7, 0, "sine", 0, 40, 0, 40 } },
      { { 2, 1, 45 }, { 3, 1, 15 } }, { [1] = 100 }, E(0, 600, 30, 100, { vol = 64 })),
    { mod = { { "vel", "level", 20 } }, fx = { COMP } })
  P(C, "Moog Rumble", VA({ o("saw", 100), o("square", 80, -12) },
      E(2, 400, 85, 90, { vol = 34, cut = 22, res = 40, drive = 35, fenv = 25, fd = 250, fs = 20, fmodel = "ladder" })),
    { fx = { COMP } })
  P(C, "Sync Bass", WT("SYNC", 20, 40, 300, E(1, 300, 70, 80, { vol = 64, cut = 50, res = 20, fmodel = "ladder" })),
    { mod = { { "vel", "wtpos", 25 } }, gain = 8, fx = { COMP } })
  P(C, "Arcade Bass", WT("PWM", 30, 50, 400, E(0, 250, 60, 60, { vol = 64, cut = 55, fmodel = "ladder" })),
    { fx = { { "crush", 30, 70, 20 }, COMP } })
  P(C, "Synth Pop Bass", VA({ o("square", 100), o("saw", 70, 12) },
      E(1, 300, 70, 70, { vol = 30, cut = 45, res = 20, fenv = 30, fd = 200, fs = 40, fmodel = "svf24" })),
    { fx = { COMP } })
  P(C, "Midnight Bass", VA({ o("tri", 100), o("sine", 80, -12) }, E(3, 400, 90, 100, { vol = 19, cut = 50, fmodel = "ladder" })),
    { fx = { COMP } })
  P(C, "Additive Bass", ADD(function(k) return 100 / k ^ 1.2 end,
      E(0, 350, 40, 70, { vol = 64, cut = 30, res = 25, fenv = 45, fd = 160, fs = 10, fmodel = "ladder" })),
    { fx = { COMP } })
  P(C, "Turbo Bass", VA({ o("saw", 100, 0, -4), o("saw", 100, 0, 4) },
      E(0, 300, 60, 70, { vol = 12, cut = 28, res = 50, drive = 50, fenv = 50, fd = 140, fs = 20, fmodel = "ms20" })),
    { mod = { { "vel", "cut", 30 } }, fx = { { "drive", 35, 40, 50, 0, 50 }, COMP } })
  P(C, "Hollow Bass", VA({ o("pulse12", 100), o("sine", 80, -12) }, E(1, 300, 70, 70, { vol = 39, cut = 45, res = 15, fmodel = "ladder" })),
    { fx = { COMP } })
  P(C, "Octave Pump", VA({ o("saw", 100), o("saw", 60, 12, 5) }, E(1, 300, 90, 80, { vol = 50, cut = 40, res = 25, fmodel = "ladder" })),
    { lfo = { [1] = { "saw", 50, sync = "1/4" } }, mod = { { "lfo1", "level", -45 } }, fx = { COMP } })
  P(C, "Cyber Bass", WT("DIGITAL", 10, 30, 300, E(0, 300, 60, 70, { vol = 64, cut = 40, res = 35, fmodel = "ladder" })),
    { gain = 8, fx = { { "drive", 25, 30, 50, 0, 55 }, COMP } })

  ------------------------------------------------------------------ SW LEAD
  C = "SW LEAD"
  P(C, "Outrun Lead", VA({ o("saw", 100, 0, -8), o("saw", 100, 0, 8), o("saw", 50, 12) },
      E(5, 400, 85, 300, { vol = 44, cut = 70, res = 15, fmodel = "svf24" })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 12 } }, fx = { CHO, DLYD, BIG } })
  P(C, "Neon Lead", VA({ o("square", 100), o("pulse25", 70, 0, 7) }, E(3, 400, 80, 250, { vol = 44, cut = 75 })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 12 } }, fx = { CHO, DLYD, VERB } })
  P(C, "Sunset Lead", VA({ o("saw", 100), o("tri", 70, 12) }, E(10, 500, 85, 350, { vol = 50, cut = 60, res = 10, fmodel = "svf24" })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 10 } }, fx = { DLYD, BIG } })
  P(C, "Hero Supersaw", VA({ o("saw", 100, 0, -20), o("saw", 100, 0, -10), o("saw", 100, 0, 0), o("saw", 100, 0, 10), o("saw", 100, 0, 20), o("saw", 60, 12) },
      E(5, 400, 90, 350, { vol = 37, cut = 80, fmodel = "svf24" })),
    { fx = { CHO, DLYD, BIG } })
  P(C, "Sync Scream", WT("SYNC", 30, 50, 800, E(3, 400, 85, 250, { vol = 33, cut = 75, res = 25, drive = 30, fmodel = "ms20" })),
    { lfo = { [1] = VIB, [2] = { "sine", 35 } }, mod = { { "lfo1", "fine", 12 }, { "lfo2", "wtpos", 20 } },
      fx = { { "drive", 30, 35, 50, 0, 55 }, DLYD, VERB } })
  P(C, "FM Hero", FMX({ { 1, 0, "sine", 5, 500, 85, 300 }, { 2, 0, "sine", 10, 800, 60, 300 }, { 1, 5, "sine", 5, 500, 85, 300 } },
      { { 2, 1, 28 }, { 2, 3, 20 }, { 1, 1, 15 } }, { [1] = 70, [3] = 55 }, E(5, 500, 85, 300, { vol = 18 })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 10 } }, fx = { DLYD, BIG } })
  P(C, "Vapor Whistle", ADD({ 100, 6, 3 }, E(40, 300, 90, 400, { vol = 15 })),
    { lfo = { [1] = { "sine", 70, delay = 200, fade = 400 } }, mod = { { "lfo1", "fine", 16 } }, fx = { DLY4, BIG } })
  P(C, "Laser Lead", VA({ o("square", 100), o("square", 50, 12, 6) }, E(2, 400, 80, 200, { vol = 28, penv = 12, pd = 50 })),
    { fx = { DLY8, VERB } })
  P(C, "Chrome Lead", FMX({ { 1, 0, "sine", 20, 500, 85, 250 }, { 1, 0, "sine", 60, 500, 70, 250 } },
      { { 2, 1, 32 }, { 1, 1, 25 } }, { [1] = 100 }, E(20, 500, 85, 250, { vol = 26 })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 10 } }, fx = { CHO, DLYD, VERB } })
  P(C, "Pulse Hero", VA({ o("pulse12", 100, 0, -6), o("pulse25", 100, 0, 6) }, E(3, 400, 85, 250, { vol = 45, cut = 75 })),
    { lfo = { [1] = VIB, [2] = { "tri", 30 } }, mod = { { "lfo1", "fine", 12 }, { "lfo2", "cut", 8 } }, fx = { CHO, DLYD, VERB } })
  P(C, "Fifth Lead", VA({ o("saw", 100), o("saw", 70, 7) }, E(4, 400, 85, 250, { vol = 47, cut = 70, res = 15, fmodel = "svf24" })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 10 } }, fx = { DLYD, VERB } })
  P(C, "Glide Lead", VA({ o("saw", 100), o("square", 70, -12) },
      E(2, 400, 90, 200, { vol = 49, cut = 60, res = 30, fenv = 20, fd = 300, sweep = -2, sweepMs = 80, fmodel = "ladder" })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 12 } }, fx = { DLYD, VERB } })
  P(C, "Talkbox Lead", WT("VOCAL", 10, 60, 600, E(5, 400, 85, 250, { vol = 64, cut = 75, fmodel = "ms20" })),
    { lfo = { [1] = { "sine", 45 } }, mod = { { "lfo1", "wtpos", 25 } }, gain = 8, fx = { CHO, VERB } })
  P(C, "Crystal Lead", FMX({ { 1, 0, "sine", 2, 800, 70, 400 }, { 4, 0, "sine", 0, 600, 30, 300 }, { 7, 0, "sine", 0, 300, 10, 200 } },
      { { 2, 1, 16 }, { 3, 1, 8 } }, { [1] = 100 }, E(2, 800, 70, 400, { vol = 22 })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 8 } }, fx = { DLYD, BIG } })
  P(C, "Retro Flute", ADD({ 100, 25, 12, 5, 2 }, E(60, 300, 85, 250, { vol = 19 })),
    { lfo = { [1] = { "sine", 68, delay = 250, fade = 500 }, [2] = { "smooth", 55 } }, mod = { { "lfo1", "fine", 12 }, { "lfo2", "level", 6 } },
      fx = { DLYD, BIG } })
  P(C, "Overdrive Lead", VA({ o("saw", 100, 0, -6), o("saw", 100, 0, 6) }, E(3, 400, 90, 250, { vol = 8, cut = 65, res = 20, drive = 50, fmodel = "ms20" })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 14 } }, fx = { { "drive", 55, 50, 45, 0, 45 }, DLYD, VERB } })
  P(C, "Dream Lead", VA({ o("tri", 100), o("sine", 60, 12) }, E(30, 500, 90, 600, { vol = 26 })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 10 } }, fx = { CHO, DLY4, BIG } })
  P(C, "Arcade Lead", VA({ o("square", 100), o("pulse12", 50, 12) }, E(1, 300, 80, 150, { vol = 41 })),
    { lfo = { [1] = { "tri", 72, delay = 300, fade = 200 } }, mod = { { "lfo1", "fine", 15 } }, fx = { { "crush", 50, 50, 15 }, DLY8 } })
  P(C, "Nightcall Lead", VA({ o("pulse25", 100), o("saw", 60, -12) },
      E(5, 500, 80, 300, { vol = 57, cut = 40, res = 25, fenv = 35, fd = 400, fs = 40, fmodel = "svf24" })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 10 } }, fx = { PHS, DLYD, VERB } })
  P(C, "Starlight Lead", WT("HARMONIC", 50, 20, 1500, E(5, 500, 85, 350, { vol = 64 })),
    { lfo = { [1] = VIB, [2] = { "sine", 25 } }, mod = { { "lfo1", "fine", 10 }, { "lfo2", "wtpos", 15 } }, gain = 4, fx = { CHO, DLYD, BIG } })

  ------------------------------------------------------------------ SW PAD
  C = "SW PAD"
  P(C, "Juno Strings", VA({ o("saw", 100, 0, -12), o("saw", 100, 0, 12) }, E(250, 800, 90, 700, { vol = 27, cut = 60, fmodel = "svf24" })),
    { fx = { JUNO, VERB } })
  P(C, "Neon Haze", VA({ o("saw", 100, 0, -14), o("saw", 100, 0, -5), o("saw", 100, 0, 5), o("saw", 100, 0, 14) },
      E(500, 1000, 90, 1200, { vol = 36, cut = 45, res = 10, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "cut", 8 } }, fx = { CHO, BIG } })
  P(C, "Sunset Pad", VA({ o("saw", 100, 0, -10), o("saw", 100, 0, 10), o("tri", 60, -12) },
      E(400, 1000, 90, 1200, { vol = 21, cut = 25, res = 15, fenv = 40, fa = 2000, fd = 2000, fs = 60, fmodel = "svf24" })),
    { fx = { CHO, BIG } })
  P(C, "Vapor Pad", WT("HARMONIC", 30, 30, 4000, E(600, 1000, 85, 1500, { vol = 64, cut = 65 })),
    { lfo = { [1] = { "smooth", 30 } }, mod = { { "lfo1", "fine", 6 } }, fx = { { "crush", 20, 75, 25 }, CHO, BIG } })
  P(C, "Midnight Pad", VA({ o("square", 100, 0, -8), o("square", 100, 0, 8), o("saw", 60, -12) },
      E(600, 1000, 90, 1400, { vol = 47, cut = 30, res = 20, fmodel = "ladder" })),
    { lfo = { [1] = { "sine", 15 } }, mod = { { "lfo1", "cut", 10 } }, fx = { CHO, BIG } })
  P(C, "Chrome Pad", FMX({ { 1, -7, "sine", 500, 1000, 85, 1500 }, { 1, 0, "sine", 800, 1500, 60, 1500 },
      { 1, 7, "sine", 500, 1000, 85, 1500 }, { 2, 0, "sine", 800, 1500, 50, 1500 } },
      { { 2, 1, 26 }, { 4, 3, 18 } }, { [1] = 70, [3] = 70 }, E(500, 1000, 90, 1500, { vol = 17 })),
    { fx = { CHO, BIG } })
  P(C, "Crystal Pad", FMX({ { 1, 0, "sine", 400, 1500, 80, 1500 }, { 3.5, 0, "sine", 600, 1500, 40, 1500 } },
      { { 2, 1, 14 } }, { [1] = 100 }, E(400, 1500, 80, 1500, { vol = 16 })),
    { fx = { CHO, DLY4, BIG } })
  P(C, "Polysynth Pad", VA({ o("pulse25", 100, 0, -8), o("pulse25", 100, 0, 8) }, E(300, 800, 90, 900, { vol = 24, cut = 55, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 30 } }, mod = { { "lfo1", "fine", 6 } }, fx = { JUNO, VERB } })
  P(C, "Analog Choir", WT("VOCAL", 25, 30, 4000, E(500, 900, 90, 1200, { vol = 60, cut = 70 })),
    { lfo = { [1] = { "sine", 62, delay = 400, fade = 800 } }, mod = { { "lfo1", "fine", 8 } }, fx = { CHO, BIG } })
  P(C, "Ocean Drive Pad", VA({ o("saw", 100, 0, -10), o("saw", 100, 0, 10), o("tri", 60, 12) }, E(500, 1000, 90, 1200, { vol = 36, cut = 50, fmodel = "svf24" })),
    { fx = { PHS, CHO, BIG } })
  P(C, "Dusk Strings", VA({ o("saw", 100, 0, -9), o("saw", 100, 0, 9), o("saw", 60, 12, 3) }, E(700, 1000, 95, 1200, { vol = 28, cut = 50, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 62, delay = 300, fade = 800 } }, mod = { { "lfo1", "fine", 6 } }, fx = { JUNO, BIG } })
  P(C, "Wavetable Dream", WT("BASIC", 40, 40, 3000, E(500, 1000, 85, 1300, { vol = 31, cut = 60, fmodel = "svf24" })),
    { lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "wtpos", 15 } }, fx = { CHO, BIG } })
  P(C, "Additive Glow", ADD(function(k) return 100 / k ^ 1.4 end, E(500, 1000, 90, 1300, { vol = 26, cut = 55, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 18 } }, mod = { { "lfo1", "pan", 30 } }, fx = { CHO, BIG } })
  P(C, "Gated Pad", VA({ o("saw", 100, 0, -10), o("saw", 100, 0, 10) }, E(20, 800, 90, 300, { vol = 25, cut = 55, fmodel = "svf24" })),
    { lfo = { [1] = { "square", 50, sync = "1/16" } }, mod = { { "lfo1", "level", -70 } }, fx = { CHO, VERB } })
  P(C, "Sweeping Night", VA({ o("saw", 100, 0, -12), o("saw", 100, 0, 12) }, E(500, 1000, 90, 1300, { vol = 16, cut = 30, res = 40, fmodel = "svf24" })),
    { lfo = { [1] = { "tri", 15 } }, mod = { { "lfo1", "cut", 25 } }, fx = { PHS, BIG } })
  P(C, "Hologram Pad", WT("DIGITAL", 20, 30, 4000, E(500, 1000, 85, 1300, { vol = 64, cut = 60 })),
    { lfo = { [1] = { "sine", 22 } }, mod = { { "lfo1", "wtpos", 20 } }, gain = 4, fx = { CHO, BIG } })
  P(C, "Warm Analog", VA({ o("saw", 100, 0, -6), o("tri", 100, 0, 6) }, E(400, 900, 90, 1000, { vol = 64, cut = 40, res = 15, fmodel = "ladder" })),
    { fx = { CHO, VERB } })
  P(C, "FM Mist", FMX({ { 1, 0, "sine", 700, 1500, 85, 1500 }, { 2, 0, "sine", 1200, 2000, 50, 1500 }, { 0.5, 0, "sine", 1500, 2000, 40, 1500 } },
      { { 2, 1, 16 }, { 3, 1, 10 } }, { [1] = 100 }, E(700, 1500, 85, 1500, { vol = 14 })),
    { fx = { CHO, BIG } })
  P(C, "Retro Organ Pad", ADD({ [1] = 100, [2] = 70, [3] = 40, [4] = 50, [6] = 20, [8] = 25 }, E(300, 800, 100, 900, { vol = 18 })),
    { fx = { JUNO, VERB } })
  P(C, "Horizon Supersaw", VA({ o("saw", 100, 0, -22), o("saw", 100, 0, -11), o("saw", 100, 0, 0), o("saw", 100, 0, 11), o("saw", 100, 0, 22), o("saw", 60, -12) },
      E(600, 1000, 90, 1400, { vol = 32, cut = 50, fmodel = "svf24" })),
    { fx = { CHO, BIG } })

  ------------------------------------------------------------------ SW ARP (arpeggios and plucks)
  C = "SW ARP"
  P(C, "Outrun Arp", VA({ o("saw", 100, 0, -6), o("saw", 100, 0, 6) },
      E(0, 300, 0, 150, { vol = 64, cut = 25, res = 30, fenv = 55, fd = 160, fmodel = "ladder", ktrack = 40 })),
    { mod = { { "vel", "cut", 25 } }, fx = { DLYD, VERB } })
  P(C, "Neon Pluck", VA({ o("square", 100), o("square", 40, 12) }, E(0, 250, 0, 120, { vol = 64, cut = 35, fenv = 45, fd = 120, fmodel = "ladder" })),
    { gain = 4, fx = { DLYD, VERB } })
  P(C, "Chrome Pluck", FMX({ { 1, 0, "sine", 0, 500, 0, 150 }, { 2, 0, "sine", 0, 150, 0, 80 } }, { { 2, 1, 30 } }, { [1] = 100 },
      E(0, 500, 0, 150, { vol = 26 })),
    { fx = { DLYD, VERB } })
  P(C, "Glass Arp", FMX({ { 1, 0, "sine", 0, 700, 0, 300 }, { 3.5, 0, "sine", 0, 400, 0, 200 } }, { { 2, 1, 22 } }, { [1] = 100 },
      E(0, 700, 0, 300, { vol = 21 })),
    { fx = { DLYD, BIG } })
  P(C, "Pulse Arp", VA({ o("pulse25", 100) }, E(0, 150, 20, 60, { vol = 64, cut = 50, fenv = 30, fd = 80, fmodel = "svf24" })),
    { fx = { DLY8, VERB } })
  P(C, "Juno Arp", VA({ o("saw", 100), o("square", 50, -12) }, E(0, 300, 10, 150, { vol = 64, cut = 35, res = 20, fenv = 40, fd = 150, fmodel = "svf24" })),
    { gain = 9, fx = { JUNO, DLYD } })
  P(C, "Sync Pluck", WT("SYNC", 80, -80, 250, E(0, 350, 0, 150, { vol = 62 })), { fx = { DLYD, VERB } })
  P(C, "Crystal Arp", ADD({ [1] = 100, [3] = 45, [5] = 35, [8] = 40, [12] = 25 }, E(0, 500, 0, 250, { vol = 32 })),
    { fx = { DLYD, BIG } })
  P(C, "Bubble Arp", VA({ o("sine", 100), o("tri", 30, 12) }, E(0, 200, 0, 80, { vol = 43, penv = -7, pd = 40 })),
    { fx = { DLY8, VERB } })
  P(C, "Saw Sequence", VA({ o("saw", 100) }, E(0, 250, 20, 80, { vol = 64, cut = 30, res = 50, fenv = 45, fd = 110, fmodel = "ladder" })),
    { lfo = { [1] = { "sine", 12 } }, mod = { { "lfo1", "cut", 15 } }, gain = 6, fx = { DLY8, VERB } })
  P(C, "Stab Pluck", VA({ o("saw", 100, 0, -12), o("saw", 100, 0, 12), o("saw", 50, 12) }, E(0, 220, 0, 100, { vol = 64, cut = 45, fenv = 35, fd = 120, fmodel = "svf24" })),
    { gain = 5, fx = { COMP, DLYD, VERB } })
  P(C, "Harmonic Arp", WT("HARMONIC", 100, -100, 400, E(0, 400, 0, 200, { vol = 64 })), { gain = 5, fx = { DLYD, VERB } })
  P(C, "Digital Arp", WT("DIGITAL", 40, -40, 300, E(0, 250, 0, 100, { vol = 64 })), { gain = 10, fx = { { "crush", 35, 60, 25 }, DLY8 } })
  P(C, "Mallet Arp", FMX({ { 1, 0, "sine", 0, 600, 0, 200 }, { 4, 0, "sine", 0, 80, 0, 50 } }, { { 2, 1, 25 } }, { [1] = 100 },
      E(0, 600, 0, 200, { vol = 24 })),
    { fx = { DLYD, VERB } })
  P(C, "Tri Pluck", VA({ o("tri", 100), o("sine", 40, 12) }, E(0, 350, 0, 200, { vol = 36 })), { fx = { DLYD, VERB } })
  P(C, "Hollow Arp", VA({ o("pulse12", 100) }, E(0, 300, 0, 120, { vol = 64, cut = 45, res = 20, fenv = 30, fd = 150, fmodel = "svf24" })),
    { gain = 4, fx = { DLYD, VERB } })
  P(C, "Echo Pluck", VA({ o("saw", 100), o("tri", 60, 12) }, E(0, 300, 0, 200, { vol = 64, cut = 35, fenv = 40, fd = 150, fmodel = "ladder" })),
    { gain = 7, fx = { { "delay", 40, 58, 65, 45, 100 }, VERB } })
  P(C, "Sparkle Arp", ADD({ [1] = 100, [2] = 40, [4] = 30, [6] = 20, [8] = 25 }, E(0, 300, 0, 200, { vol = 52, transpose = 12 })),
    { fx = { DLYD, BIG } })
  P(C, "Gated Arp", VA({ o("saw", 100, 0, -7), o("saw", 100, 0, 7) }, E(5, 600, 80, 200, { vol = 53, cut = 50, res = 20, fmodel = "svf24" })),
    { lfo = { [1] = { "square", 50, sync = "1/16" } }, mod = { { "lfo1", "level", -70 } }, fx = { DLYD, VERB } })
  P(C, "Laser Arp", VA({ o("square", 100) }, E(0, 200, 0, 80, { vol = 45, penv = 12, pd = 30 })), { fx = { DLY8, VERB } })

  ------------------------------------------------------------------ SW KEYS (poly brass, stabs, FM pianos, bells)
  C = "SW KEYS"
  P(C, "Poly Brass 84", VA({ o("saw", 100, 0, -9), o("saw", 100, 0, 9) },
      E(40, 600, 80, 300, { vol = 64, cut = 30, res = 10, fenv = 45, fa = 80, fd = 400, fs = 35, fmodel = "ladder" })),
    { fx = { CHO, VERB } })
  P(C, "Neon Stab", VA({ o("saw", 100, 0, -6), o("saw", 100, 0, 6), o("square", 50, -12) },
      E(0, 300, 0, 150, { vol = 64, cut = 35, res = 30, fenv = 50, fd = 200, fmodel = "ladder" })),
    { gain = 9, fx = { COMP, DLYD, VERB } })
  P(C, "DX Piano", FMX({ { 1, 0, "sine", 0, 1600, 0, 400 }, { 1, 0, "sine", 0, 900, 0, 300 }, { 14, 0, "sine", 0, 120, 0, 80 } },
      { { 2, 1, 22 }, { 3, 1, 6 } }, { [1] = 100 }, E(1, 1600, 0, 400, { vol = 45 })),
    { mod = { { "vel", "level", 20 } }, fx = { CHO, VERB } })
  P(C, "Tine Piano", FMX({ { 1, 0, "sine", 0, 2000, 10, 400 }, { 1, 0, "sine", 0, 600, 10, 300 }, { 7, 0, "sine", 0, 200, 0, 100 } },
      { { 2, 1, 26 }, { 3, 1, 10 } }, { [1] = 100 }, E(1, 2000, 10, 400, { vol = 57 })),
    { fx = { { "trem", 100, 50, 25, 100, 0 }, CHO, VERB } })
  P(C, "DX Bells", FMX({ { 1, 0, "sine", 0, 2500, 0, 1500 }, { 3.5, 0, "sine", 0, 2000, 0, 1500 } }, { { 2, 1, 30 } }, { [1] = 100 },
      E(0, 2500, 0, 1500, { vol = 46 })),
    { fx = { CHO, BIG } })
  P(C, "Brass Swell", VA({ o("saw", 100, 0, -8), o("saw", 100, 0, 8), o("saw", 60, -12) },
      E(300, 800, 85, 400, { vol = 39, cut = 25, fenv = 45, fa = 600, fd = 600, fs = 50, fmodel = "ladder" })),
    { fx = { CHO, BIG } })
  P(C, "Power Stab", VA({ o("saw", 100), o("saw", 80, 7), o("saw", 70, 12) },
      E(0, 350, 0, 150, { vol = 64, cut = 40, res = 20, fenv = 40, fd = 220, fmodel = "svf24" })),
    { gain = 5, fx = { COMP, BIG } })
  P(C, "Vibes 84", FMX({ { 1, 0, "sine", 0, 2000, 0, 600 }, { 4, 0, "sine", 0, 500, 0, 300 } }, { { 2, 1, 14 } }, { [1] = 100 },
      E(0, 2000, 0, 600, { vol = 46 })),
    { fx = { { "trem", 100, 50, 35, 40, 0 }, VERB } })
  P(C, "Glass Keys", WT("BELL", 40, -30, 800, E(0, 1200, 20, 500, { vol = 64 })), { fx = { CHO, VERB } })
  P(C, "Analog Keys", VA({ o("square", 100), o("saw", 60, 0, 6) }, E(1, 900, 30, 300, { vol = 64, cut = 45, fenv = 30, fd = 400, fmodel = "svf24" })),
    { mod = { { "vel", "cut", 20 } }, gain = 5, fx = { CHO, VERB } })
  P(C, "Clav 84", VA({ o("pulse25", 100), o("pulse12", 60, 12) }, E(0, 500, 0, 60, { vol = 64, cut = 50, res = 35, fenv = 40, fd = 120, fmodel = "ms20" })),
    { mod = { { "vel", "cut", 25 } }, gain = 5, fx = { PHS } })
  P(C, "Organ 85", ADD({ [1] = 100, [2] = 90, [3] = 70, [4] = 40, [6] = 25 }, E(2, 100, 100, 60, { vol = 61 })),
    { fx = { { "trem", 100, 64, 18, 80, 0 }, VERB } })
  P(C, "Marimba Keys", FMX({ { 1, 0, "sine", 0, 600, 0, 200 }, { 4, 0, "sine", 0, 80, 0, 50 } }, { { 2, 1, 22 } }, { [1] = 100 },
      E(0, 600, 0, 200, { vol = 43 })),
    { fx = { VERB } })
  P(C, "Super Brass", FMX({ { 1, 0, "sine", 50, 600, 85, 200 }, { 1, 0, "sine", 90, 500, 70, 200 }, { 1, 7, "sine", 50, 600, 85, 200 } },
      { { 2, 1, 30 }, { 2, 3, 30 }, { 1, 1, 10 } }, { [1] = 70, [3] = 70 }, E(50, 600, 85, 200, { vol = 14 })),
    { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 8 } }, fx = { CHO, VERB } })
  P(C, "Orch Hit 84", VA({ o("saw", 100, 0, -10), o("saw", 100, 0, 10), o("square", 70, -12), o("noise", 30) },
      E(0, 400, 0, 300, { vol = 64, cut = 55, fenv = 30, fd = 300, fmodel = "svf24" })),
    { fx = { COMP, BIG } })
  P(C, "Celesta 84", ADD({ [1] = 100, [4] = 30, [6] = 20, [10] = 15 }, E(0, 1200, 0, 600, { vol = 55, transpose = 12 })),
    { gain = 7, fx = { CHO, BIG } })
  P(C, "Harp Keys", ADD(function(k) return 100 / (k * k) end, E(0, 1500, 0, 600, { vol = 64 })), { fx = { CHO, VERB } })
  P(C, "Chorus Piano", ADD(function(k) return 100 / (k ^ 1.3) end, E(1, 1800, 0, 400, { vol = 64, cut = 60, fenv = 35, fd = 900, fmodel = "svf24" })),
    { mod = { { "vel", "cut", 30 } }, fx = { CHO, VERB } })
  P(C, "Synth Sax", WT("FORMANT", 40, 25, 400, E(30, 400, 85, 200, { vol = 61, penv = -1, pd = 60 })),
    { lfo = { [1] = { "sine", 70, delay = 300, fade = 500 } }, mod = { { "lfo1", "fine", 14 }, { "vel", "wtpos", 20 } }, gain = 5, fx = { VERB } })
  P(C, "Choir Stab", WT("VOCAL", 50, 20, 500, E(5, 500, 0, 300, { vol = 64 })), { gain = 12, fx = { CHO, BIG } })

  ------------------------------------------------------------------ SW DRUMS
  C = "SW DRUMS"
  -- tuned for C-3 (key 36), as the DRUMS category and the drum kits
  local noise, metal = B.noise, B.metal
  local function click(d, cut, vol) return noise(E(0, d, 0, 10, { vol = vol, cut = cut, fon = true, ftype = "hp" })) end
  local function bp(cut, res, t) t.cut, t.res, t.fon, t.ftype = cut, res, true, "bp"; return noise(t) end
  local function claps(vol) return { bp(66, 30, E(0, 50, 0, 20, { vol = vol })),
    { lfo = { [1] = { "ramp", 100 } }, mod = { { "lfo1", "level", 95 }, { "aenv", "lfo1rate", 36 } } } } end
  P(C, "Retro Kick", VA({ o("sine", 100), o("tri", 14, 12) }, E(0, 330, 0, 30, { vol = 50, transpose = -16, penv = 26, pd = 55, sweep = 16, sweepMs = 14 })),
    { fx = { { "drive", 35, 30, 48, 0, 60 }, { "comp", 100, 35, 45, 8, 25 } } }, { [2] = { click(14, 64, 45) } })
  P(C, "Punch Kick", VA({ o("sine", 100), o("tri", 30, 12) }, E(0, 240, 0, 25, { vol = 52, transpose = -14, penv = 30, pd = 42, sweep = 20, sweepMs = 10 })),
    { gain = 4, fx = { { "comp", 100, 35, 50, 8, 25 } } }, { [2] = { click(18, 70, 60) } })
  P(C, "808 Boom", VA({ o("sine", 100), o("tri", 12, 12) }, E(0, 1400, 0, 120, { vol = 44, transpose = -18, penv = 14, pd = 80, sweep = 10, sweepMs = 20 })),
    { fx = { { "drive", 45, 32, 42, 0, 60 } } })
  P(C, "Gated Snare", bp(60, 10, E(0, 230, 0, 40, { vol = 50 })),
    { fx = { { "eq", 100, 54, 48, 60, 45 }, GATE } },
    { [2] = { VA({ o("tri", 100), o("sine", 70, 9, 20) }, E(0, 130, 0, 20, { vol = 95, transpose = 4, penv = 9, pd = 25 })) }, [3] = { click(35, 78, 80) } })
  P(C, "Linn Snare", bp(62, 15, E(0, 210, 0, 40, { vol = 48 })),
    { fx = { { "eq", 100, 52, 50, 58, 45 }, VERB } },
    { [2] = { VA({ o("tri", 100), o("sine", 60, 7) }, E(0, 120, 0, 20, { vol = 90, transpose = 7, penv = 8, pd = 28 })) }, [3] = { click(22, 80, 70) } })
  P(C, "Clap 84", bp(63, 35, E(6, 200, 0, 60, { vol = 50 })), { fx = { VERB } }, { [2] = claps(115) })
  P(C, "Big Clap", bp(60, 30, E(8, 280, 0, 80, { vol = 48 })), { fx = { BIG } }, { [2] = claps(125) })
  P(C, "Electro Tom", VA({ o("sine", 100), o("tri", 20, 12) }, E(0, 450, 0, 40, { vol = 48, transpose = -3, penv = 10, pd = 150, sweep = 8, sweepMs = 20 })), { fx = { GATE } })
  P(C, "Syn Tom", VA({ o("tri", 100), o("noise", 12, 36) }, E(0, 380, 0, 40, { vol = 58, transpose = 0, penv = 14, pd = 130 })), { fx = { VERB } })
  P(C, "Retro Hat", metal(90, E(0, 42, 0, 12, { vol = 44, pan = 6, fon = true, ftype = "hp", fmodel = "svf24", cut = 85, res = 8 })),
    { mod = { { "rand", "cut", 4 }, { "vel", "ampD", 15 } } })
  P(C, "Open Hat 84", metal(90, E(0, 330, 0, 60, { vol = 40, pan = 6, fon = true, ftype = "hp", fmodel = "svf24", cut = 83, res = 8 })))
  P(C, "Shaker", bp(84, 25, E(14, 70, 0, 25, { vol = 56, pan = -8 })),
    { mod = { { "rand", "level", -20 }, { "rand", "cut", 4 } } })
  P(C, "Ride 84", FMX({ { 3.5, 0, "sine", 0, 900, 0, 300 }, { 7, 0, "sine", 0, 900, 0, 300 }, { 11, 0, "sine", 0, 400, 0, 200 } },
      { { 2, 1, 40 }, { 3, 1, 30 }, { 1, 1, 40 } }, { [1] = 100 }, E(0, 1100, 0, 300, { vol = 30, transpose = 24, fon = true, ftype = "hp", cut = 74 })),
    { fx = { VERB } })
  P(C, "Crash 84", metal(100, E(1, 2000, 0, 700, { vol = 38, transpose = 5, fon = true, ftype = "hp", fmodel = "svf24", cut = 71 })), { fx = { BIG } })
  P(C, "Cowbell 808", VA({ o("square", 100), o("square", 80, 6, 60) }, E(0, 260, 0, 40, { vol = 64, cut = 58, res = 20, ftype = "bp", transpose = 37 })),
    { gain = 6, fx = {} })

  P(C, "Rim 84", FMX({ { 1, 0, "sine", 0, 60, 0, 20 }, { 3.5, 0, "sine", 0, 40, 0, 20 } }, { { 2, 1, 40 } }, { [1] = 100 },
      E(0, 60, 0, 20, { vol = 60, transpose = 33 })),
    { fx = { { "eq", 100, 40, 60, 55, 70 }, VERB } })
  P(C, "Laser Zap", VA({ o("square", 100) }, E(0, 250, 0, 50, { vol = 38, penv = 36, pd = 200 })), { fx = { DLY8 } })
  P(C, "Noise Riser", noise(E(2000, 100, 100, 300, { vol = 30, cut = 10, res = 40, fenv = 80, fa = 2500, fd = 100, fs = 100, fmodel = "svf24" })),
    { fx = { PHS, BIG } })
  P(C, "Reverse Cymbal", noise(E(1500, 40, 0, 40, { vol = 48, fon = true, ftype = "hp", cut = 55 })), { fx = { BIG } })
  P(C, "Impact Boom", VA({ o("sine", 100, -12), o("noise", 40) }, E(0, 1500, 0, 800, { vol = 56, cut = 30, penv = 12, pd = 300, fmodel = "ladder" })),
    { fx = { { "reverb", 50, 90, 70, 100, 10 } } })

end
