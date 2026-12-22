-- presets_layered.lua : 256 multi-layer factory presets (2..4 layers each, Song.MAX_LAYERS), 16 categories of 16:
-- LAYERED PADS, LAYERED STRINGS, LAYERED BRASS, LAYERED KEYS, LAYERED ORGANS, LAYERED BELLS, LAYERED LEADS,
-- LAYERED BASS, SPLITS, VELOCITY, DRUM KITS, PERC KITS, CHOIRS, CINEMATIC, MOTION, ORCHESTRA.
-- They use what layers can do: stacks (sub, body, air, shimmer), key zones (sections, splits, drum kits whose
-- layers cover key ranges), velocity layers (soft / hard, attack transients) and per-layer racks (LFOs, matrix, effects).
-- Levels: presets_layered_levels.lua (written by tools/level_layered.lua) scales each preset's volume.
-- Drum kits (4 layers, each a key range played at the key's pitch): C-2..C#3 kick (C-3 = the kick), D-3..F-3 snare
-- (D-3 = the snare, higher keys tighter), F#3..A-3 closed hat (F#3), A#3 and up open hat / cymbals (A#3 = open hat).
return function(B)
  local o, VA, WT, ADD, FMX, P, E = B.o, B.VA, B.WT, B.ADD, B.FMX, B.P, B.E
  local floor, min, max = math.floor, math.min, math.max
  local Song = require("song")
  local okL, LEVELS = pcall(require, "presets_layered_levels")
  if not okL or type(LEVELS) ~= "table" then LEVELS = {} end

  -- effects
  local CHO  = { "chorus", 45, 30, 50, 35, 100 }
  local ENS  = { "chorus", 60, 40, 60, 40, 100 }
  local FLG  = { "flanger", 35, 15, 60, 40, 30 }
  local PHS  = { "phaser", 35, 20, 60, 40, 50 }
  local DLYD = { "delay", 25, 58, 50, 50, 100 }
  local DLY8 = { "delay", 22, 42, 40, 50, 100 }
  local DLY4 = { "delay", 25, 67, 50, 55, 100 }
  local ROOM = { "reverb", 25, 45, 40, 80, 5 }
  local HALL = { "reverb", 35, 75, 40, 95, 15 }
  local BIG  = { "reverb", 45, 90, 35, 100, 20 }
  local COMP = { "comp", 100, 40, 45, 10, 30 }
  local function DRV(d) return { "drive", 100, d or 40, 55, 0, 60 } end
  local function CRUSH(b) return { "crush", 60, b or 60, 40 } end
  local TREM = { "trem", 100, 55, 40, 0, 0 }
  local LESLIE = { "trem", 100, 62, 25, 70, 0 }

  local function merge(t, x) if x then for k, v in pairs(x) do t[k] = v end end return t end
  -- zone fields on a layer sound
  local function Z(t, lo, hi, vlo, vhi, tr)
    t.keyLo, t.keyHi, t.velLo, t.velHi = lo or 0, hi or 95, vlo or 0, vhi or 127
    t.transpose = tr or t.transpose or 0
    return t
  end

  ------------------------------------------------------------------ sound blocks (each call makes a new table)
  local K = {}
  function K.sawpad(p)
    p = p or {}
    local d = p.det or 8
    return VA({ o("saw", 100, 0, -d), o("saw", 100, 0, d), o(p.w3 or "saw", 60, p.c3 or 12, d / 2) },
      E(p.a or 900, p.d or 1500, p.s or 85, p.r or 2200, merge({ vol = p.vol or 30, cut = p.cut or 45, res = p.res or 15,
        fmodel = p.fmodel or "svf24", fenv = p.fenv or 10, fa = p.a or 900, fd = 2000, fs = 50 }, p.x)))
  end
  function K.sqpad(p)
    p = p or {}
    return VA({ o("square", 100, 0, -(p.det or 6)), o("pulse25", 80, 0, p.det or 6), o("tri", 60, -12) },
      E(p.a or 700, p.d or 1200, p.s or 80, p.r or 2000, merge({ vol = p.vol or 30, cut = p.cut or 40, res = p.res or 10,
        fmodel = p.fmodel or "ladder" }, p.x)))
  end
  function K.wt(tbl, p)
    p = p or {}
    return WT(tbl, p.pos or 0, p.scan or 0, p.ms or 2000, E(p.a or 400, p.d or 1000, p.s or 80, p.r or 1500,
      merge({ vol = p.vol or 40, cut = p.cut or 100, res = p.res or 0, wtScanMode = p.mode }, p.x)))
  end
  function K.sub(p)
    p = p or {}
    return VA({ o(p.wave or "sine", 100) }, E(p.a or 20, p.d or 500, p.s or 90, p.r or 400, merge({ vol = p.vol or 40,
      transpose = p.tr or -12 }, p.x)))
  end
  function K.noise(p)
    p = p or {}
    return VA({ o("noise", 100) }, E(p.a or 800, p.d or 1000, p.s or 70, p.r or 1800, merge({ vol = p.vol or 14,
      cut = p.cut or 60, res = p.res or 30, ftype = p.ftype or "bp", fmodel = "svf" }, p.x)))
  end
  function K.fm2(ratio, idx, p)
    p = p or {}
    return FMX({ { 1, 0, "sine", p.a or 0, p.d or 1500, p.s or 30, p.r or 1200 },
        { ratio, p.fine or 0, "sine", 0, p.md or 800, p.ms or 20, p.r or 1200 } },
      { { 2, 1, idx } }, { [1] = 100 }, E(p.a or 0, p.d or 1500, p.s or 30, p.r or 1200, merge({ vol = p.vol or 40 }, p.x)))
  end
  function K.bell(ratio, p)
    p = p or {}
    return FMX({ { 1, 0, "sine", 0, p.d or 3000, 0, p.r or 2500 }, { ratio, p.fine or 0, "sine", 0, p.md or 1500, 0, 1500 },
        { p.r3 or 1, 7, "sine", 0, p.d or 3000, 0, p.r or 2500 }, { (p.r3 or 1) * 2, 0, "sine", 0, 900, 0, 900 } },
      { { 2, 1, p.idx or 35 }, { 4, 3, 25 } }, { [1] = 100, [3] = 60 },
      E(0, p.d or 3000, 0, p.r or 2500, merge({ vol = p.vol or 44 }, p.x)))
  end
  function K.pluck(w, p)
    p = p or {}
    return VA({ o(w or "saw", 100), o("square", 50, 12, 4) }, E(0, p.d or 450, p.s or 0, p.r or 300,
      merge({ vol = p.vol or 44, cut = p.cut or 30, res = p.res or 25, fenv = p.fenv or 55, fd = p.fd or 250, fs = 0,
        fmodel = "ladder" }, p.x)))
  end
  function K.lead(w, p)
    p = p or {}
    local d = p.det or 7
    return VA({ o(w or "saw", 100, 0, -d), o(w or "saw", 100, 0, d) }, E(p.a or 5, p.d or 400, p.s or 85, p.r or 300,
      merge({ vol = p.vol or 34, cut = p.cut or 60, res = p.res or 20, fenv = p.fenv or 20, fd = 300, fs = 40,
        fmodel = p.fmodel or "ladder" }, p.x)))
  end
  function K.bass(w, p)
    p = p or {}
    return VA({ o(w or "saw", 100), o("square", 60, -12) }, E(p.a or 1, p.d or 400, p.s or 70, p.r or 120,
      merge({ vol = p.vol or 44, cut = p.cut or 35, res = p.res or 25, fenv = p.fenv or 35, fd = p.fd or 220, fs = 20,
        fmodel = p.fmodel or "ladder" }, p.x)))
  end
  function K.string(p)
    p = p or {}
    local d = p.det or 10
    return VA({ o("saw", 100, 0, -d), o("saw", 90, 0, d), o("saw", 70, 0, 0) }, E(p.a or 350, p.d or 800, p.s or 90, p.r or 700,
      merge({ vol = p.vol or 48, cut = p.cut or 48, res = p.res or 10, fmodel = "svf24", fenv = 8, fa = p.a or 350,
        fd = 900, fs = 60 }, p.x)))
  end
  function K.brass(p)
    p = p or {}
    return VA({ o("saw", 100, 0, -4), o("saw", 100, 0, 4), o("square", 40, 0) }, E(p.a or 60, p.d or 500, p.s or 80, p.r or 250,
      merge({ vol = p.vol or 34, cut = p.cut or 30, res = p.res or 15, fenv = p.fenv or 40, fa = p.fa or 80, fd = 400,
        fs = 30, fmodel = "ladder" }, p.x)))
  end
  function K.choir(tbl, p)
    p = p or {}
    return WT(tbl, p.pos or 0, p.scan or 40, p.ms or 4000, E(p.a or 600, p.d or 1500, p.s or 85, p.r or 1600,
      merge({ vol = p.vol or 58, cut = p.cut or 70, res = 0, wtScanMode = "pingpong" }, p.x)))
  end
  function K.organ(reg, p)
    p = p or {}
    -- drawbars 16' 5 1/3' 8' 4' 2 2/3' 2' 1 3/5' 1 1/3' 1' = partials 1 3 2 4 6 8 10 12 16 of a tone an octave down
    local bars = { 1, 3, 2, 4, 6, 8, 10, 12, 16 }
    local parts = {}
    for j = 1, 9 do parts[bars[j]] = (tonumber(reg:sub(j, j)) or 0) * 11 end
    return ADD(parts, E(p.a or 5, p.d or 100, p.s or 100, p.r or 80, merge({ vol = p.vol or 40, transpose = (p.tr or 0) - 12 }, p.x)))
  end
  function K.epiano(p)
    p = p or {}
    return FMX({ { 1, 0, "sine", 0, p.d or 2500, 30, 600 }, { 1, 0, "sine", 0, 1200, 10, 600 },
        { 14, 0, "sine", 0, 120, 0, 100 }, { 1, 3, "sine", 0, p.d or 2500, 30, 600 } },
      { { 2, 1, p.idx or 25 }, { 3, 1, p.tine or 18 }, { 2, 4, 15 } }, { [1] = 100, [4] = 45 },
      E(0, p.d or 2500, 30, 600, merge({ vol = p.vol or 46 }, p.x)))
  end
  function K.piano(p)
    p = p or {}
    return WT("INS PIANO", p.pos or 60, p.scan or -60, p.ms or 1500, E(0, p.d or 3000, p.s or 10, p.r or 500,
      merge({ vol = p.vol or 46, cut = p.cut or 70, fenv = 20, fd = 1500, fs = 30 }, p.x)))
  end
  -- drums: one key each (n = the key it sits on, pitch = the note it sounds)
  local function drumKey(t, n, pitch) return Z(t, n, n, 0, 127, (pitch or n) - n) end
  function K.kick(p)
    p = p or {}
    return VA({ o("sine", 100), o("tri", p.click or 20, 12), o("noise", (p.click or 20) / 5, 24) }, E(0, p.dec or 350, 0, 80, merge({ vol = p.vol or 60,
      penv = p.punch or 24, pa = 0, pd = p.pd or 50, ps = 0, sweep = 16, sweepMs = 12,       -- a fast snap, then the fall
      cut = (p.cut or 45), fenv = 50, fa = 0, fd = 25, fs = 0, fmodel = "svf" }, p.x)))
  end
  function K.snare(p)
    p = p or {}
    return VA({ o("tri", p.body or 60, -5), o("sine", (p.body or 60) * 0.7, 4, 30), o("noise", 100, 24) }, E(0, p.dec or 200, 0, 100, merge({ vol = p.vol or 62,
      penv = 9, pa = 0, pd = 24, ps = 0, cut = min(95, (p.cut or 70) * 0.7 + 28), fenv = 20, fa = 0, fd = 40, fs = 0, res = p.res or 8, ftype = p.ftype or "lp" }, p.x)))
  end
  function K.clap(p)
    p = p or {}
    return VA({ o("noise", 100, 24) }, E(0, p.dec or 240, 0, 120, merge({ vol = p.vol or 64, cut = p.cut or 63, res = 12, drive = 35,
      ftype = "bp", ma = 0, md = 45, ms = 0 }, p.x)))
  end
  -- the claps in front of a clap's tail (rack: a fast falling LFO that fades out with the MOD envelope)
  local function CLAPS(rk) rk.lfo = { [1] = { "ramp", 98, fade = 0 } }; rk.mod = { { "lfo1", "level", 55 }, { "aenv", "lfo1rate", 38 } }; return rk end
  function K.hat(p)
    p = p or {}
    return VA({ o("noise", 80, 24), o("square", 60, 0), o("square", 60, 7, -20), o("square", 50, 10, 30), o("square", 50, 14, 10), o("square", 40, 17, 40) },
      E(0, p.dec or 60, 0, 40, merge({ vol = p.vol or 58, cut = p.cut or 82, res = 8, ftype = "hp", fmodel = "svf24" }, p.x)))
  end
  function K.tom(p)
    p = p or {}
    return VA({ o("sine", 100), o("tri", 20, 12), o("noise", p.noise or 15, 12) }, E(0, p.dec or 400, 0, 100, merge({ vol = p.vol or 56,
      penv = p.bend or 7, pa = 0, pd = 120, ps = 0 }, p.x)))
  end
  function K.cym(p)
    p = p or {}
    return VA({ o("noise", 100, 24), o("square", 50, 3), o("square", 50, 9, 30), o("square", 40, 14, -20), o("square", 40, 19) }, E(0, p.dec or 1800, 0, 1200,
      merge({ vol = p.vol or 34, cut = p.cut or 75, res = 20, ftype = "hp" }, p.x)))
  end
  function K.metal(ratio, p)
    p = p or {}
    return FMX({ { 1, 0, "sine", 0, p.dec or 400, 0, 300 }, { ratio, 13, "sine", 0, p.dec or 400, 0, 300 } },
      { { 2, 1, p.idx or 60 }, { 2, 2, 20 } }, { [1] = 100 }, E(0, p.dec or 400, 0, 300, merge({ vol = p.vol or 46 }, p.x)))
  end
  function K.shaker(p)
    p = p or {}
    return VA({ o("noise", 100, 24) }, E(p.a or 20, p.dec or 120, 0, 60, merge({ vol = p.vol or 36, cut = p.cut or 88,
      res = 10, ftype = "hp" }, p.x)))
  end
  function K.wood(p)
    p = p or {}
    return FMX({ { 1, 0, "sine", 0, p.dec or 120, 0, 80 }, { p.ratio or 3, 0, "sine", 0, 60, 0, 60 } },
      { { 2, 1, p.idx or 40 } }, { [1] = 100 }, E(0, p.dec or 120, 0, 80, merge({ vol = p.vol or 52 }, p.x)))
  end

  -- one preset: name, layer 1 {sound, rack}, more layers { {sound, rack}, ... } (layer vol = % of layer 1)
  local function eqGain(rk, db)
    local g = floor(50 + min(12, db) * 100 / 24 + 0.5)
    table.insert(rk.fx, (rk.fx[1] and rk.fx[1][1] == "comp") and 2 or 1, { "eq", 100, g, g, g, 50 })
  end
  local TWEAK = {}     -- name -> function(sound1, rack1, more): the touches that give a preset its own character
  local function PL(cat, name, l1, more)
    local snd, rk = l1[1], l1[2] or {}
    rk.fx = rk.fx or {}
    more = more or {}
    if TWEAK[name] then TWEAK[name](snd, rk, more) end
    while #more > Song.MAX_LAYERS - 1 do table.remove(more) end      -- 4 layers at most (the first ones matter most)
    -- the level factor scales every layer; past volume 64 a layer gets a make-up EQ (at most +12 dB)
    local lv = LEVELS[name] or 1
    local base = snd.vol
    local v1 = base * lv
    snd.vol = max(1, floor(min(64, v1) + 0.5))
    if v1 > 64.5 then eqGain(rk, 20 * math.log10(v1 / 64)) end
    -- CPU: every layer with effects runs its own effect unit per note channel. A layer that sounds together with
    -- layer 1 (zones overlap) leaves the space (reverb, delay, chorus) to layer 1 and keeps only its character
    -- effects; layers that play alone (splits, velocity layers, drum keys) keep theirs.
    local SPACE = { reverb = true, delay = true, chorus = true }
    local function overlaps(t)
      return (t.keyLo or 0) <= (snd.keyHi or 95) and (t.keyHi or 95) >= (snd.keyLo or 0)
        and (t.velLo or 0) <= (snd.velHi or 127) and (t.velHi or 127) >= (snd.velLo or 0)
    end
    local ls = nil
    if more and #more > 0 then
      ls = {}
      for i, l in ipairs(more) do
        local ls1, lrk = l[1], l[2]
        if lrk and lrk.fx and overlaps(ls1) then
          local keep = {}
          for _, f in ipairs(lrk.fx) do if not SPACE[f[1]] then keep[#keep + 1] = f end end
          lrk.fx = keep
        end
        local want = base * (ls1.vol or 100) / 100 * lv          -- the layer's own volume, scaled
        ls1.vol = min(64, want) / snd.vol * 100
        if want > 64.5 then
          lrk = lrk or {}
          lrk.fx = lrk.fx or {}
          eqGain(lrk, 20 * math.log10(want / 64))
        end
        ls[i + 1] = { ls1, lrk }
      end
    end
    P(cat, name, snd, rk, ls)
  end
  local function L(snd, rk) return { snd, rk } end
  -- a defining extra layer: appended, or it takes the place of the last (least important) one when 4 are used
  local function special(more, l)
    if #more >= Song.MAX_LAYERS - 1 then more[#more] = l else more[#more + 1] = l end
  end


  ------------------------------------------------------------------ per-preset character
  local function add(more, snd, rk) special(more, { snd, rk }) end
  local function VIBR(rk, amt) rk.lfo = rk.lfo or {}; rk.lfo[2] = { "sine", 68, delay = 350, fade = 600 }
    rk.mod = rk.mod or {}; rk.mod[#rk.mod + 1] = { "lfo2", "fine", amt or 12 } end
  local T = TWEAK
  -- brass
  T["Big Band Brass"] = function(s, rk, m) s.cut, s.fenv, s.a = 42, 55, 20; rk.fx = { DRV(25), ROOM } end
  T["Royal Fanfare"] = function(s, rk, m) s.cut = 46; add(m, Z(K.brass({ a = 30, cut = 50, vol = 55 }), 48, 95, 0, 127, 12)); rk.fx = { HALL } end
  T["Trombone Choir"] = function(s, rk, m) s.cut, s.a, s.transpose = 24, 120, -12; add(m, Z(K.brass({ a = 140, cut = 20, vol = 70 }), 0, 95, 0, 127, -12)) end
  T["Epic Horns"] = function(s, rk, m) s.a, s.cut = 180, 26; rk.fx = { ENS, BIG } end
  T["Tuba Floor"] = function(s, rk, m) s.cut, s.transpose, s.fenv = 18, -12, 25; rk.fx = { COMP, ROOM } end
  T["Wagner Horns"] = function(s, rk, m) s.a, s.cut, s.detune = 220, 28, 10
    add(m, Z(K.brass({ a = 250, cut = 24, vol = 60 }), 36, 84, 0, 127, 7)); VIBR(rk, 6); rk.fx = { HALL, BIG } end
  T["Mellow Flugel"] = function(s, rk, m) s.cut, s.fenv = 20, 20
    add(m, Z(K.wt("INS HORN", { pos = 30, a = 120, s = 85, r = 300, vol = 70 }), 36, 95)); VIBR(rk, 10); rk.fx = { ROOM, HALL } end
  T["Funk Brass"] = function(s, rk, m) s.d, s.s, s.fenv, s.cut = 180, 40, 70, 36; rk.fx = { COMP, ROOM } end
  T["Stab Brass"] = function(s, rk, m) s.d, s.s, s.r = 400, 0, 400; rk.fx = { DLY8, BIG } end
  T["Polysynth Brass"] = function(s, rk, m) s.oscs[1] = o("pulse25", 100, 0, -6); s.oscs[2] = o("pulse25", 100, 0, 6); rk.fx = { PHS, ENS, HALL } end
  -- organs
  T["Jazz Layers"] = function(s, rk, m) m[1][1].vol = 35; m[1][1].d = 500 end
  T["Percussive Organ"] = function(s, rk, m) m[1][1].vol = 110; m[1][1].d = 220; rk.fx = { DRV(30), LESLIE, ROOM } end
  T["Soft Flute Organ"] = function(s, rk, m) table.remove(m, 1); table.remove(m, 1); rk.fx = { CHO, HALL } end
  T["Pedal Board"] = function(s, rk, m) s.keyLo, s.keyHi = 0, 59; m[3][1].keyHi = 59; rk.fx = { HALL } end
  T["Gospel Stack"] = function(s, rk, m) rk.fx = { DRV(35), LESLIE, ROOM }; VIBR(rk, 6) end
  -- bells
  T["Church Carillon"] = function(s, rk, m) add(m, K.bell(2.4, { d = 5000, r = 5000, idx = 20, vol = 50, x = { transpose = -12 } })); rk.fx = { BIG } end
  -- leads
  T["Brass Lead"] = function(s, rk, m) s.fenv, s.fa, s.a, s.cut = 55, 90, 40, 38; s.oscs[3] = o("square", 50) end
  T["Fat Mono Lead"] = function(s, rk, m) s.fmodel, s.res, s.drive = "ms20", 35, 40 end
  T["Hollow Lead"] = function(s, rk, m) s.oscs[1] = o("tri", 100); s.oscs[2] = o("square", 40, 12); s.ftype, s.cut, s.res = "bp", 55, 30 end
  T["Prog Lead"] = function(s, rk, m) s.sweep, s.sweepMs = -3, 90; rk.lfo = { [1] = { "tri", 45 } }; rk.mod = { { "lfo1", "cut", 18 } }
    rk.fx = { PHS, DLYD, HALL } end
  T["Hero Lead"] = function(s, rk, m) add(m, Z(K.lead("saw", { vol = 45, cut = 55 }), 0, 95, 0, 127, 7)); rk.fx = { DRV(30), DLYD, HALL } end
  -- bass
  T["Sub Growl"] = function(s, rk, m) s.res, s.cut = 55, 24; rk.lfo = { [1] = { "smooth", 40 } }; rk.mod = { { "lfo1", "cut", 25 } }; rk.fx = { DRV(45), COMP } end
  T["Pluck & Sub"] = function(s, rk, m) s.d, s.s, s.fenv, s.fd = 220, 0, 70, 120 end
  T["Fat Moog Stack"] = function(s, rk, m) s.oscs[2] = o("square", 100, 0, 5); s.oscs[3] = o("saw", 80, -12); s.res, s.cut, s.drive = 40, 26, 30 end
  T["Deep House Bass"] = function(s, rk, m) s.oscs[1] = o("tri", 100); s.oscs[2] = o("sine", 70, 12); s.d, s.s = 300, 40; rk.fx = { COMP, ROOM } end
  T["Trap Sub Stack"] = function(s, rk, m) s.oscs[1] = o("sine", 100); s.oscs[2] = o("tri", 30)
    s.penv, s.pa, s.pd, s.ps, s.r = 12, 0, 80, 0, 600; rk.fx = { DRV(30), COMP } end
  T["Finger Bass Duo"] = function(s, rk, m) s.oscs[1] = o("saw", 100); s.cut = 30; add(m, K.noise({ a = 0, d = 30, s = 0, r = 20, vol = 25, cut = 40 })) end
  T["Doom Bass"] = function(s, rk, m) s.transpose, s.a = -12, 25; rk.fx = { DRV(65), COMP, HALL } end
  -- cinematic
  T["Titan Impact"] = function(s, rk, m) add(m, K.tom({ dec = 1800, bend = 5, noise = 30, vol = 80 })) end
  T["Downer Boom"] = function(s, rk, m) s.penv, s.pd, s.d = -24, 2500, 3000; table.remove(m, 2) end
  T["Metal Hit"] = function(s, rk, m) s.d = 400; m[2][1].vol = 100; m[2][1].fmOps[2].ratio = Song.nearestRatio(3.5) end
  T["Trailer Hit"] = function(s, rk, m) m[2] = L(K.brass({ a = 5, d = 2000, s = 0, r = 1500, cut = 40, fenv = 60, vol = 70 }))
    m[3] = L(Z(K.brass({ a = 5, d = 2000, s = 0, r = 1500, cut = 30, vol = 60 }), 0, 95, 0, 127, -12)) end
  T["Dread Swell"] = function(s, rk, m) s.cut = 14; add(m, K.sawpad({ a = 3500, s = 100, cut = 18, vol = 60, x = { transpose = 1 } })) end
  T["Warp Gate"] = function(s, rk, m) rk.fx = { FLG, DRV(20), BIG }; m[2][1].wtScanMode = "pingpong" end
  T["Tension Strings"] = function(s, rk, m) rk.lfo = { [1] = { "sine", 72 } }; rk.mod = { { "lfo1", "level", -50 } }
    add(m, Z(K.string({ a = 2500, cut = 55, vol = 40 }), 0, 95, 0, 127, 25)) end
  -- orchestra
  T["Battle Orchestra"] = function(s, rk, m) s.a, s.cut = 15, 40; rk.fx = { DRV(15), BIG } end
  T["Heroic Theme"] = function(s, rk, m) VIBR(rk, 5); rk.fx = { ENS, BIG } end
  T["Winter Orchestra"] = function(s, rk, m) rk.fx = { DLYD, BIG } end
  T["Fantasy Tutti"] = function(s, rk, m) VIBR(rk, 8); rk.fx = { CHO, DLYD, BIG } end

  ------------------------------------------------------------------ 1. LAYERED PADS
  local C = "LAYERED PADS"
  local PADS = {
    { "Aurora Stack", "saw", { cut = 50 }, "ANA SAW OPEN", 6 },
    { "Velvet Horizon", "sq", { cut = 38 }, "FORM MID LOW", 5 },
    { "Golden Hour Pad", "saw", { cut = 58, det = 12 }, "BELL 2", 6 },
    { "Deep Ocean Pad", "wt", "SPEC WAVES", "HARM TILT", 5 },
    { "Crystal Canopy", "wt", "BELL 4", "METAL 2", 7 },
    { "Woolen Blanket", "sq", { cut = 30, a = 1500 }, "INS FLUTE", 4 },
    { "Starlit Choir", "wt", "VOX AOU F", "VOX AEIOU M", 6 },
    { "Nebula Bloom", "wt", "MORPH 03", "TEXTURE 02", 8 },
    { "Silk Road Pad", "saw", { cut = 44, det = 5 }, "FORM TWIN 2", 5 },
    { "Polar Dawn", "wt", "SPEC COMB 2", "HARM SPREAD", 6 },
    { "Dream Machine", "saw", { cut = 52, det = 14 }, "PWM PULSE 1", 7 },
    { "Amber Fields", "sq", { cut = 46 }, "ORGAN 06", 5 },
    { "Cathedral Breath", "wt", "ORGAN 01", "VOX OUA M", 8 },
    { "Moonlit Strings", "saw", { cut = 40, a = 1200 }, "INS STRING", 6 },
    { "Glass Garden", "wt", "FM 1:4 SOFT", "BELL 6", 7 },
    { "Infinite Sky", "wt", "MORPH 11", "SPEC SPARKLE", 8 },
  }
  for i, d in ipairs(PADS) do
    local main
    if d[2] == "saw" then main = K.sawpad(d[3])
    elseif d[2] == "sq" then main = K.sqpad(d[3])
    else main = K.wt(d[3], { pos = 10, scan = 60, ms = 6000, a = 1200, d = 2000, s = 85, r = 2500, vol = 40, mode = "pingpong",
      x = { cut = 70, fmodel = "svf24" } }) end
    -- 4 layers: the main pad, a moving wavetable an octave up, a sub on low notes and one colour of its own
    local n = d[5]
    local more = {
      L(Z(K.wt(d[4], { pos = 30, scan = 40, ms = 5000, a = 1600, r = 3000, vol = 55, mode = "pingpong" }), 0, 95, 0, 127, 12),
        { lfo = { [1] = { "sine", 25 } }, mod = { { "lfo1", "pan", 60 } }, fx = { DLYD } }),
      L(Z(K.sub({ a = 900, r = 1800, vol = 45 }), 0, 59)),
    }
    if n == 4 then more[3] = L(K.noise({ a = 1500, r = 2500, vol = 22, cut = 72, ftype = "bp" }), { lfo = { [1] = { "smooth", 30 } },
        mod = { { "lfo1", "cut", 20 } } })
    elseif n == 5 then more[3] = L(Z(K.bell(3.5, { d = 2500, r = 2500, vol = 40 }), 48, 95, 80, 127, 12), { fx = { DLY4 } })
    elseif n == 6 then more[3] = L(Z(K.sawpad({ det = 20, cut = 35, a = 2500, r = 3000, vol = 50 }), 0, 62, 0, 127, -12))
    elseif n == 7 then more[3] = L(Z(K.wt("TEXTURE 0" .. (i % 9 + 1), { pos = 50, scan = 50, ms = 8000, a = 3000, r = 4000, vol = 30,
      mode = "loop" }), 48, 95), { lfo = { [1] = { "sine", 15 } }, mod = { { "lfo1", "level", 40 } } })
    else more[3] = L(Z(K.wt("SPEC SPARKLE", { pos = 0, scan = 100, ms = 9000, a = 4000, r = 4000, vol = 30,
      mode = "pingpong" }), 55, 95, 0, 127, 24)) end
    PL(C, d[1], L(main, { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "cut", 8 } }, fx = { ENS, HALL } }), more)
  end

  ------------------------------------------------------------------ 2. LAYERED STRINGS (sections on key zones)
  C = "LAYERED STRINGS"
  local STR = {
    { "Full Section", 350, 48, 4, true }, { "Chamber Strings", 250, 52, 3, false }, { "Slow Section", 900, 42, 4, true },
    { "Bright Violins", 200, 62, 2, true }, { "Dark Cellos", 400, 42, 2, false }, { "Tremolo Strings", 150, 50, 4, true },
    { "Arco Pizz", 300, 48, 3, true }, { "Film Strings", 600, 46, 4, true }, { "Synth Strings 80", 300, 55, 3, false },
    { "Legato Strings", 500, 44, 4, true }, { "String Swell", 1800, 40, 4, true }, { "Octave Strings", 300, 50, 4, false },
    { "Quartet", 200, 54, 4, false }, { "Cold Strings", 450, 58, 3, true }, { "Warm Ensemble", 400, 40, 4, true },
    { "Epic Strings", 300, 56, 4, true },
  }
  -- section zones covering the keyboard for 1..4 sections (high to low): {keyLo, keyHi, detune}
  local SECTIONS = {
    { { 0, 95, 10 } },
    { { 55, 95, 8 }, { 0, 59, 14 } },
    { { 62, 95, 8 }, { 40, 66, 12 }, { 0, 47, 16 } },
    { { 60, 95, 8 }, { 48, 71, 12 }, { 36, 59, 14 }, { 0, 47, 16 } },
  }
  for i, d in ipairs(STR) do
    local a, cut, nsec, bow = d[2], d[3], d[4], d[5]
    local nm = d[1]
    -- the extra layers first, then as many sections as fit in 4 layers
    local extras = {}
    local pizz = nil
    if nm == "Arco Pizz" then
      pizz = L(Z(K.pluck("tri", { d = 350, cut = 45, fenv = 30, vol = 110 }), 0, 95, 0, 49), { fx = { ROOM } })
      extras[#extras + 1] = pizz
    elseif nm == "Octave Strings" then
      extras[#extras + 1] = L(Z(K.string({ a = a, cut = cut + 8, vol = 60 }), 48, 95, 0, 127, 12))
    elseif nm == "Epic Strings" or nm == "Film Strings" then
      extras[#extras + 1] = L(Z(K.brass({ a = a, vol = 45, cut = 24 }), 36, 72, 90, 127))
      bow = false
      extras.sub = true
    end
    if bow then extras[#extras + 1] = L(Z(K.noise({ a = 5, d = 250, s = 0, r = 150, vol = 30, cut = 75, ftype = "hp" }), 0, 95, 70, 127)) end
    local n = max(1, min(nsec, Song.MAX_LAYERS - #extras - (extras.sub and 1 or 0)))
    local sec = SECTIONS[n]
    local main = Z(K.string({ a = a, cut = cut, det = sec[1][3], vol = 56 }), sec[1][1], sec[1][2])
    if pizz then main.velLo = 50 end
    local rk = { fx = { ENS, HALL } }
    if nm == "Tremolo Strings" then rk.lfo = { [1] = { "square", 78 } }; rk.mod = { { "lfo1", "level", -60 } } end
    if nm == "String Swell" then rk.lfo = { [1] = { "tri", 30, mode = "once" } }; rk.mod = { { "lfo1", "cut", 20 } } end
    local more = {}
    for k = 2, n do
      local t = Z(K.string({ a = a + k * 60, cut = cut - k * 4, det = sec[k][3], vol = 95 }), sec[k][1], sec[k][2])
      if pizz then t.velLo = 50 end
      more[#more + 1] = L(t, k == 2 and { fx = { HALL } } or nil)
    end
    if nm == "Epic Strings" or nm == "Film Strings" then more[#more + 1] = L(Z(K.sub({ a = a, r = 900, vol = 40 }), 0, 59)) end
    for _, x in ipairs(extras) do more[#more + 1] = x end
    PL(C, nm, L(main, rk), more)
  end

  ------------------------------------------------------------------ 3. LAYERED BRASS (sections + velocity bite + breath)
  C = "LAYERED BRASS"
  local BR = { "Brass Section", "Soft Horns", "Big Band Brass", "Royal Fanfare", "Trombone Choir", "Synth Brass Wall",
    "Muted Trumpets", "Epic Horns", "Brass Pad", "Funk Brass", "Mellow Flugel", "Stab Brass", "Tuba Floor",
    "Wagner Horns", "Polysynth Brass", "Sunrise Brass" }
  for i, nm in ipairs(BR) do
    local soft = nm:find("Soft") or nm:find("Mellow") or nm:find("Pad") or nm:find("Muted")
    local a = soft and 150 or 40
    -- trumpets over horns / trombones, a bright layer for hard notes and breath (or the preset's own extra layer)
    local main = Z(K.brass({ a = a, cut = soft and 30 or 32, fenv = soft and 25 or 45, vol = soft and 64 or 34 }), 55, 95, 0, 110)
    local more = {
      L(Z(K.brass({ a = a + 40, cut = soft and 20 or 26, vol = 95, fenv = 32 }), 0, 59, 0, 110)),        -- horns and trombones
      L(Z(K.brass({ a = 10, cut = 48, fenv = 60, vol = 100 }), 0, 95, 101, 127)),                        -- velocity bite
      L(Z(K.noise({ a = 30, d = 300, s = 10, r = 200, vol = 25, cut = 55 }), 36, 95, 0, 127)),           -- breath
    }
    if nm == "Tuba Floor" or nm == "Epic Horns" or nm == "Wagner Horns" then special(more, L(Z(K.sub({ a = a, vol = 50, r = 300 }), 0, 59))) end
    if nm == "Synth Brass Wall" or nm == "Polysynth Brass" then
      special(more, L(Z(K.sawpad({ a = 80, d = 600, s = 70, r = 300, cut = 40, fenv = 30, det = 14, vol = 70 }), 0, 95, 0, 127, 12),
        { fx = { CHO } }))
    end
    if nm == "Stab Brass" or nm == "Funk Brass" then main.s = 30; main.d = 300 end
    if nm == "Muted Trumpets" then main.ftype = "bp"; main.cut = 45; main.res = 30 end
    local rk = { fx = { ROOM, HALL } }
    if nm == "Brass Pad" or nm == "Sunrise Brass" then rk.lfo = { [1] = { "sine", 22 } }; rk.mod = { { "lfo1", "cut", 10 } }; rk.fx = { ENS, HALL } end
    PL(C, nm, L(main, rk), more)
  end

  ------------------------------------------------------------------ 4. LAYERED KEYS (velocity layers + hammer + body)
  C = "LAYERED KEYS"
  local KEYS = { "Grand Layers", "Upright Layers", "Bright Grand", "Felt Piano", "Tine EP Stack", "Reed EP", "DX Ballad",
    "Electric Grand", "Honky Layers", "Toy Piano Layers", "Celeste Keys", "Harpsichord Duo", "Clavinet Stack", "Suitcase EP",
    "Lo-Fi Keys", "Dream Keys" }
  for i, nm in ipairs(KEYS) do
    local ep = nm:find("EP") or nm:find("DX") or nm:find("Electric") or nm:find("Suitcase") or nm:find("Lo%-Fi")
    local soft, hard
    if ep then
      local kind = ({ ["Reed EP"] = { 8, 4, 2 }, ["DX Ballad"] = { 22, 40, 1 }, ["Suitcase EP"] = { 18, 14, 1 },
        ["Lo-Fi Keys"] = { 10, 6, 1 }, ["Electric Grand"] = { 26, 20, 1 } })[nm] or { 14, 8, 1 }
      soft = Z(K.epiano({ idx = kind[1], tine = kind[2] }), 0, 95, 0, 70)
      hard = Z(K.epiano({ idx = kind[1] + 18, tine = kind[2] + 20, vol = 46 }), 0, 95, 71, 127)
      if kind[3] == 2 then   -- reed: odd-harmonic modulator, darker and buzzier
        for _, t in ipairs({ soft, hard }) do t.fmOps[2].ratio = 3; t.fmOps[2].wave = "tri"; t.fmOps[4].fine = 0 end
      end
    elseif nm == "Harpsichord Duo" or nm == "Clavinet Stack" then
      soft = Z(K.pluck("pulse25", { d = 900, cut = 55, fenv = 30 }), 0, 95, 0, 80)
      hard = Z(K.pluck("pulse12", { d = 900, cut = 70, fenv = 40 }), 0, 95, 81, 127)
    elseif nm == "Toy Piano Layers" or nm == "Celeste Keys" then
      local cel = nm:find("Celeste")
      soft = Z(K.bell(cel and 1 or 4, { d = cel and 2500 or 1500, r = 800, idx = cel and 18 or 25 }), 0, 95, 0, 90, cel and 12 or 0)
      hard = Z(K.bell(cel and 1 or 4, { d = cel and 2500 or 1500, r = 800, idx = cel and 30 or 45 }), 0, 95, 91, 127, cel and 12 or 0)
    else
      local felt, up = nm:find("Felt"), nm:find("Upright") or nm:find("Honky")
      soft = Z(K.piano({ pos = 30, cut = felt and 30 or up and 45 or 55, d = felt and 2000 or 3000 }), 0, 95, 0, 60)
      hard = Z(K.piano({ pos = felt and 50 or 80, cut = nm:find("Bright") and 95 or felt and 42 or up and 62 or 80,
        d = up and 1800 or 3000 }), 0, 95, 61, 127)
      if felt then soft.a, hard.a = 12, 8 end
    end
    local fx = ep and { TREM, CHO, ROOM } or { ROOM }
    if nm == "Lo-Fi Keys" then fx = { CRUSH(55), CHO, ROOM } end
    if nm == "Dream Keys" then fx = { CHO, DLYD, BIG } end
    if nm == "Suitcase EP" then fx = { LESLIE, DRV(20), ROOM } end
    if nm == "DX Ballad" then fx = { ENS, DLYD, HALL } end
    if nm == "Upright Layers" or nm == "Honky Layers" then fx = { { "eq", 100, 55, 60, 40, 50 }, ROOM } end
    local more = {
      L(hard, { fx = { unpack(fx) } }),
      L(Z(K.wood({ ratio = 5, dec = 40, vol = 35 }), 0, 95, 0, 127)),                       -- hammer / tine click
      L(Z(K.sub({ a = 0, d = 2500, s = 0, r = 400, vol = 25, tr = 0 }), 0, 47)),           -- low body
    }
    if nm == "Honky Layers" then special(more, L(Z(K.piano({ pos = 60, x = { detune = 18 } }), 0, 95, 0, 127))) end
    if nm == "Harpsichord Duo" then special(more, L(Z(K.pluck("pulse25", { d = 900, cut = 60, vol = 60 }), 0, 95, 0, 127, 12))) end
    if nm == "Electric Grand" then special(more, L(Z(K.piano({ pos = 70, vol = 70 }), 0, 95, 0, 127))) end
    if nm == "Dream Keys" then special(more, L(K.sawpad({ a = 1200, r = 2500, vol = 35, cut = 35 }), { fx = { ENS } })) end
    PL(C, nm, L(soft, { fx = fx }), more)
  end

  ------------------------------------------------------------------ 5. LAYERED ORGANS (drawbars + percussion + click + pedal)
  C = "LAYERED ORGANS"
  local ORG = { { "Gospel Stack", "888800000" }, { "Jazz Layers", "888000000" }, { "Rock Organ Stack", "888888888" },
    { "Church Plenum", "868666666" }, { "Theatre Organ", "808808808" }, { "Soft Flute Organ", "004400000" },
    { "Harmonium Layers", "006666660" }, { "Combo Layers", "800000008" }, { "Cathedral Pipes", "888000888" },
    { "Ballad Organ", "838000000" }, { "Prog Organ", "888888000" }, { "Mellow Drawbars", "806000000" },
    { "Percussive Organ", "888000000" }, { "Pedal Board", "880000000" }, { "Chapel Organ", "008800444" },
    { "Space Organ", "666666666" } }
  for i, d in ipairs(ORG) do
    local main = K.organ(d[2])
    local more = {
      L(Z(K.organ("000800800", { a = 0, d = 350, s = 0, r = 100, vol = 60 }), 36, 95)),          -- percussion (2nd + 3rd)
      L(Z(K.noise({ a = 0, d = 25, s = 0, r = 20, vol = 18, cut = 85, ftype = "hp" }), 0, 95)),  -- key click
      L(Z(K.organ("880000000", { vol = 80 }), 0, 35, 0, 127, -24)),                              -- pedal
    }
    if d[1]:find("Church") or d[1]:find("Cathedral") or d[1]:find("Chapel") then
      special(more, L(K.organ("000008888", { a = 120, r = 600, vol = 50 }), { fx = { BIG } }))
    end
    if d[1] == "Space Organ" then special(more, L(K.wt("ORGAN 12", { scan = 100, ms = 6000, mode = "pingpong", vol = 50 }), { fx = { PHS } })) end
    local fx = { DRV(15), LESLIE, ROOM }
    if d[1]:find("Church") or d[1]:find("Cathedral") or d[1]:find("Chapel") then fx = { BIG } end
    PL(C, d[1], L(main, { fx = fx }), more)
  end

  ------------------------------------------------------------------ 6. LAYERED BELLS (FM bell + overtones + sub + strike)
  C = "LAYERED BELLS"
  local BL = { { "Temple Bells", 3.5 }, { "Tubular Layers", 2.76 }, { "Glock Stack", 5 }, { "Marimba Layers", 4 },
    { "Vibes Stack", 4 }, { "Kalimba Layers", 6 }, { "Music Box Layers", 7 }, { "Gamelan Ensemble", 2.4 }, { "Crystal Bowls", 2 },
    { "Ice Bells", 9 }, { "Church Carillon", 2.76 }, { "Bell Pad Stack", 3.5 }, { "Celesta Dream", 4 }, { "Steel Pan", 2 },
    { "Wind Chimes", 11 }, { "Gong Bells", 1.41 } }
  for i, d in ipairs(BL) do
    local nm, r = d[1], d[2]
    local short = nm:find("Marimba") or nm:find("Kalimba") or nm:find("Steel")
    local dec = short and 900 or 3500
    local main = K.bell(r, { d = dec, r = dec, idx = short and 25 or 38 })
    local more = {
      L(Z(K.bell(r * 2.01, { d = dec * 0.6, r = dec * 0.6, idx = 20, vol = 45 }), 0, 95, 0, 127, 12)),  -- overtone layer
      L(K.sub({ a = 0, d = dec, s = 0, r = dec, vol = 30, tr = 0 })),                                    -- body
      L(Z(K.wood({ ratio = 7, dec = 30, vol = 40 }), 0, 95, 60, 127)),                                    -- strike
    }
    if nm == "Gamelan Ensemble" then special(more, L(K.bell(r, { d = dec, r = dec, fine = 9, vol = 90, x = { detune = 14 } }))) end
    if nm == "Bell Pad Stack" or nm == "Crystal Bowls" then special(more, L(K.sawpad({ a = 1500, r = 3000, vol = 35, cut = 30 }), { fx = { ENS } })) end
    if nm == "Wind Chimes" then special(more, L(Z(K.bell(13, { d = 2500, idx = 30, vol = 60 }), 60, 95, 0, 127, 24), { fx = { DLY8 } })) end
    local rk = { fx = { DLYD, HALL } }
    if nm == "Vibes Stack" then rk.fx = { TREM, HALL } end
    if nm == "Gong Bells" then rk.lfo = { [1] = { "sine", 30 } }; rk.mod = { { "lfo1", "fmfb", 15 } } end
    PL(C, nm, L(main, rk), more)
  end

  ------------------------------------------------------------------ 7. LAYERED LEADS
  C = "LAYERED LEADS"
  local LD = { { "Supersaw Lead", "saw" }, { "Square Duo Lead", "square" }, { "Sync Stack", "WT:SYNC SAW 1-8" },
    { "Fat Mono Lead", "saw" }, { "Hollow Lead", "square" }, { "Octave Lead", "saw" }, { "Formant Lead", "WT:VOX AEIOU M" },
    { "FM Lead Stack", "FM" }, { "Screamer Stack", "saw" }, { "Whistle Lead", "WT:INS FLUTE" }, { "Brass Lead", "saw" },
    { "Glide Lead Stack", "saw" }, { "Chip Lead Stack", "WT:CHIP PULSE" }, { "Prog Lead", "square" }, { "Laser Lead Stack", "WT:FM 1:5 DEEP" },
    { "Hero Lead", "saw" } }
  for i, d in ipairs(LD) do
    local nm, w = d[1], d[2]
    local main
    if w:sub(1, 3) == "WT:" then main = K.wt(w:sub(4), { pos = 20, scan = 50, ms = 800, a = 5, d = 600, s = 80, r = 300, vol = 44,
      x = { cut = 75, fmodel = "ladder", res = 15 } })
    elseif w == "FM" then main = K.fm2(2, 35, { d = 800, s = 60, r = 300 })
    else main = K.lead(w, { det = nm:find("Super") and 14 or 7 }) end
    local more = {
      L(Z(K.lead("square", { vol = 55, det = 4, cut = 50 }), 0, 95, 0, 127, -12)),                       -- octave down body
      L(Z(K.lead("saw", { vol = 60, cut = 85, fenv = 50, d = 200, s = 30 }), 0, 95, 95, 127)),          -- velocity bite
      L(K.sub({ a = 5, vol = 35, r = 300 })),
    }
    if nm == "Octave Lead" or nm == "Hero Lead" then special(more, L(Z(K.lead("saw", { vol = 50 }), 0, 95, 0, 127, 12))) end
    if nm == "Screamer Stack" then special(more, L(K.lead("saw", { vol = 60, cut = 70, x = { drive = 70 } }), { fx = { DRV(70) } })) end
    if nm == "Supersaw Lead" then special(more, L(K.sawpad({ a = 5, d = 500, s = 85, r = 300, det = 22, cut = 65, vol = 70 }), { fx = { ENS } })) end
    local rk = { lfo = { [1] = { "sine", 70, delay = 400, fade = 500 } }, mod = { { "lfo1", "fine", 15 } }, fx = { DLYD, ROOM } }
    if nm == "Glide Lead Stack" then main.sweep, main.sweepMs = -5, 120 end
    PL(C, nm, L(main, rk), more)
  end

  ------------------------------------------------------------------ 8. LAYERED BASS (sub + body + grit + pluck)
  C = "LAYERED BASS"
  local BS = { "Stack Bass", "Reese Layers", "Sub Growl", "Pluck & Sub", "Fat Moog Stack", "FM Slap Layers", "Wobble Stack",
    "Dist Bass", "Synthwave Stack", "Acid Layers", "Upright Bass Duo", "Finger Bass Duo", "Deep House Bass", "Trap Sub Stack",
    "Chip Bass Stack", "Doom Bass" }
  for i, nm in ipairs(BS) do
    local main = K.bass(nm:find("Chip") and "pulse25" or "saw", { cut = nm:find("Acid") and 20 or 32, res = nm:find("Acid") and 70 or 25 })
    local more = {
      L(K.sub({ a = 1, d = 600, s = 90, r = 120, vol = 70, tr = 0 })),
      L(Z(K.bass("square", { vol = 45, cut = 60, x = { drive = 60, ftype = "hp" } }), 0, 95, 0, 127, 12), { fx = { DRV(50) } }),
      L(Z(K.pluck("saw", { d = 150, vol = 60, cut = 50, fenv = 60 }), 0, 95, 90, 127)),
    }
    local rk = { fx = { COMP } }
    if nm:find("Reese") then main.oscs[2] = o("saw", 100, 0, 18); rk.lfo = { [1] = { "sine", 30 } }; rk.mod = { { "lfo1", "cut", 12 } } end
    if nm:find("Wobble") then rk.lfo = { [1] = { "sine", 55, sync = "1/8" } }; rk.mod = { { "lfo1", "cut", 40 } } end
    if nm:find("FM") then main = K.fm2(1, 40, { d = 500, s = 40, r = 120 }) end
    if nm:find("Upright") or nm:find("Finger") then main = K.pluck("tri", { d = 900, s = 20, cut = 40, fenv = 25 }); rk.fx = { COMP, ROOM } end
    if nm:find("Doom") or nm:find("Dist") then rk.fx = { DRV(65), COMP } end
    if nm:find("Synthwave") then rk.fx = { CHO, COMP } end
    PL(C, nm, L(main, rk), more)
  end

  ------------------------------------------------------------------ 9. SPLITS (left hand / right hand)
  C = "SPLITS"
  local SP = {
    { "Bass + Piano", "bass", "piano" }, { "Bass + Pad", "bass", "pad" }, { "Bass + Lead", "bass", "lead" },
    { "Bass + Strings", "bass", "strings" }, { "Bass + Brass", "bass", "brass" }, { "Bass + EP", "bass", "ep" },
    { "Bass + Organ", "bass", "organ" }, { "Bass + Bells", "bass", "bells" }, { "Bass Pad Lead", "bass", "pad", "lead" },
    { "Cello + Violin", "cello", "strings" }, { "Pedal + Manual", "pedal", "organ" }, { "Sub + Supersaw", "sub", "supersaw" },
    { "Bass/Piano/Str", "bass", "piano", "strings" }, { "Pad + Arp Pluck", "pad", "pluck" }, { "Drone + Bells", "drone", "bells" },
    { "Synthwave Split", "swbass", "swpad", "swlead" },
  }
  local function part(kind)
    if kind == "bass" then return K.bass("saw", { cut = 30 }), { fx = { COMP } }
    elseif kind == "sub" then return K.sub({ tr = 0, vol = 50 }), { fx = { COMP } }
    elseif kind == "piano" then return K.piano({ pos = 60 }), { fx = { ROOM } }
    elseif kind == "pad" then return K.sawpad({ a = 400, cut = 52, vol = 50 }), { fx = { ENS, HALL } }
    elseif kind == "lead" then return K.lead("saw", {}), { fx = { DLYD, ROOM } }
    elseif kind == "strings" then return K.string({ a = 250, vol = 48 }), { fx = { ENS, HALL } }
    elseif kind == "brass" then return K.brass({ cut = 40, vol = 56 }), { fx = { ROOM } }
    elseif kind == "ep" then return K.epiano({}), { fx = { TREM, ROOM } }
    elseif kind == "organ" then return K.organ("888800000"), { fx = { LESLIE, ROOM } }
    elseif kind == "bells" then return K.bell(3.5, { d = 2500 }), { fx = { DLY4, HALL } }
    elseif kind == "cello" then return K.string({ a = 250, cut = 44, det = 14, vol = 50 }), { fx = { HALL } }
    elseif kind == "pedal" then return K.organ("880000000"), { fx = { ROOM } }
    elseif kind == "pluck" then return K.pluck("saw", { d = 500, s = 25, cut = 40, vol = 60 }), { fx = { DLYD, ROOM } }
    elseif kind == "supersaw" then return K.sawpad({ a = 5, d = 600, s = 85, r = 400, det = 22, cut = 62, vol = 50 }), { fx = { ENS, DLYD, HALL } }
    elseif kind == "swbass" then return K.bass("square", { cut = 40, fenv = 45 }), { fx = { CHO, COMP } }
    elseif kind == "swpad" then return K.sqpad({ a = 600, cut = 46, vol = 46 }), { lfo = { [1] = { "tri", 25 } }, mod = { { "lfo1", "cut", 10 } }, fx = { CHO, DLYD, HALL } }
    elseif kind == "swlead" then return K.lead("square", { det = 9, cut = 65 }), { lfo = { [1] = { "sine", 68, delay = 300 } }, mod = { { "lfo1", "fine", 12 } }, fx = { CHO, DLYD, HALL } }
    elseif kind == "drone" then return K.wt("MORPH 05", { a = 1500, r = 3000, scan = 80, ms = 8000, mode = "pingpong" }), { fx = { HALL } }
    end
  end
  for i, d in ipairs(SP) do
    local s1, r1 = part(d[2])
    Z(s1, 0, 47)
    local layers = {}
    local s2, r2 = part(d[3])
    local s3, r3
    if d[4] then
      s3, r3 = part(d[4])
      Z(s2, 48, 71); Z(s3, 72, 95)
    else
      Z(s2, 48, 95)
    end
    layers[#layers + 1] = L(s2, r2)
    if s3 then layers[#layers + 1] = L(s3, r3) end
    -- low split doubled an octave down for weight; a soft pad under the right hand when there is room
    if d[2] == "bass" or d[2] == "pedal" or d[2] == "swbass" then layers[#layers + 1] = L(Z(K.sub({ vol = 50 }), 0, 47)) end
    if (d[1]:find("Piano") or d[1]:find("Bells")) and #layers < Song.MAX_LAYERS - 1 then
      layers[#layers + 1] = L(Z(K.sawpad({ a = 800, cut = 35, vol = 45 }), 48, 95))
    end
    PL(C, d[1], L(s1, r1), layers)
  end

  ------------------------------------------------------------------ 10. VELOCITY (soft and hard are different instruments)
  C = "VELOCITY"
  local VL = {
    { "Pad to Pluck", "pad", "pluck" }, { "Soft to Brass", "strings", "brass" }, { "Whisper > Scream", "softlead", "lead" },
    { "Felt to Grand", "felt", "piano" }, { "Breath to Flute", "breath", "flute" }, { "Mellow > Bright", "softep", "ep" },
    { "Hum to Choir", "hum", "choir" }, { "Bell Touch", "softbell", "bell" }, { "Bass Dynamics", "softbass", "bass" },
    { "String Bow Force", "strings", "accent" }, { "Organ Swell", "flutes", "organ" }, { "Glass to Metal", "glass", "metal" },
    { "Ghost to Snap", "softpluck", "pluck" }, { "Dynamic Synth", "synthsoft", "synthhard" }, { "Velocity Morph", "wtsoft", "wthard" },
    { "Four Dynamics", "pad", "pluck" },
  }
  local function vpart(kind)
    if kind == "pad" then return K.sawpad({ a = 300, cut = 38 }), { fx = { ENS, HALL } }
    elseif kind == "pluck" then return K.pluck("saw", { d = 400 }), { fx = { DLYD } }
    elseif kind == "strings" then return K.string({ a = 300, cut = 40 }), { fx = { HALL } }
    elseif kind == "brass" then return K.brass({ a = 20, cut = 40, fenv = 55 }), { fx = { ROOM } }
    elseif kind == "softlead" then return K.lead("tri", { cut = 40 }), { fx = { DLYD } }
    elseif kind == "lead" then return K.lead("saw", { cut = 80, x = { drive = 50 } }), { fx = { DRV(40), DLYD } }
    elseif kind == "felt" then return K.piano({ pos = 20, cut = 30 }), { fx = { ROOM } }
    elseif kind == "piano" then return K.piano({ pos = 90, cut = 90 }), { fx = { ROOM } }
    elseif kind == "breath" then return K.noise({ a = 150, vol = 30, cut = 65 }), { fx = { CHO, HALL } }
    elseif kind == "flute" then return K.wt("INS FLUTE", { pos = 50, a = 80, s = 85, r = 300 }), { lfo = { [1] = { "sine", 68, delay = 300 } }, mod = { { "lfo1", "fine", 10 } }, fx = { HALL } }
    elseif kind == "softep" then return K.epiano({ idx = 10, tine = 5 }), { fx = { TREM, ROOM } }
    elseif kind == "ep" then return K.epiano({ idx = 35, tine = 30 }), { fx = { TREM, ROOM } }
    elseif kind == "hum" then return K.choir("VOX OUA M", { pos = 90, scan = 0, a = 400 }), { fx = { HALL } }
    elseif kind == "choir" then return K.choir("VOX AEIOU F", { a = 200 }), { fx = { ENS, HALL } }
    elseif kind == "softbell" then return K.bell(2, { idx = 15 }), { fx = { HALL } }
    elseif kind == "bell" then return K.bell(3.5, { idx = 50 }), { fx = { DLY4, HALL } }
    elseif kind == "softbass" then return K.bass("tri", { cut = 25, fenv = 15 }), { fx = { COMP } }
    elseif kind == "bass" then return K.bass("saw", { cut = 45, fenv = 50, x = { drive = 40 } }), { fx = { COMP } }
    elseif kind == "accent" then return K.string({ a = 30, cut = 62 }), { fx = { HALL } }
    elseif kind == "flutes" then return K.organ("004400000"), { fx = { ROOM } }
    elseif kind == "organ" then return K.organ("888888000"), { fx = { LESLIE, ROOM } }
    elseif kind == "glass" then return K.wt("BELL 3", { a = 5, d = 1500, s = 0 }), { fx = { HALL } }
    elseif kind == "metal" then return K.metal(1.41, { dec = 900, idx = 70 }), { fx = { HALL } }
    elseif kind == "softpluck" then return K.pluck("tri", { cut = 25, fenv = 20 }), { fx = { ROOM } }
    elseif kind == "synthsoft" then return K.sqpad({ a = 150, cut = 30, vol = 40 }), { fx = { CHO, ROOM } }
    elseif kind == "synthhard" then return K.sawpad({ a = 5, d = 500, s = 60, r = 500, cut = 70, det = 12, vol = 40, x = { fenv = 40, fa = 0, fd = 400, fs = 30 } }), { fx = { PHS, DLYD, ROOM } }
    elseif kind == "wtsoft" then return K.wt("ANA SIN>SAW", { pos = 0, a = 100 }), { fx = { CHO } }
    elseif kind == "wthard" then return K.wt("ANA SIN>SAW", { pos = 100, a = 5 }), { fx = { CHO, DRV(30) } }
    end
  end
  for i, d in ipairs(VL) do
    local s1, r1 = vpart(d[2])
    local s2, r2 = vpart(d[3])
    Z(s1, 0, 95, 0, 80); Z(s2, 0, 95, 81, 127)
    -- a body under both: the same weight at every velocity
    local more = { L(s2, r2), L(Z(K.sub({ vol = 30, tr = 0 }), 0, 95, 0, 127)) }
    if d[1] == "Four Dynamics" then     -- four instruments on four velocity ranges
      s1.velHi = 40
      local m1, mr1 = vpart("strings"); Z(m1, 0, 95, 41, 80)
      local m2, mr2 = vpart("brass"); Z(m2, 0, 95, 110, 127); s2.velHi = 109; s2.vol, s2.s, s2.d = 64, 45, 800
      more = { L(s2, r2), L(m1, mr1), L(m2, mr2) }
    end
    PL(C, d[1], L(s1, r1), more)
  end

  ------------------------------------------------------------------ 11. DRUM KITS (16 drums, one key each)
  C = "DRUM KITS"
  local KITS = {
    { "808 Kit", { punch = 30, dec = 700, click = 5 }, { body = 40, cut = 60 }, 70, 85 },
    { "909 Kit", { punch = 24, dec = 350, click = 25 }, { body = 70, cut = 75 }, 82, 90 },
    { "Acoustic Kit", { punch = 14, dec = 300, click = 30 }, { body = 80, cut = 80 }, 78, 70 },
    { "Electro Kit", { punch = 36, dec = 500, click = 10 }, { body = 30, cut = 55 }, 85, 95 },
    { "80s Machine Kit", { punch = 20, dec = 280, click = 20 }, { body = 60, cut = 68 }, 80, 80 },
    { "Lo-Fi Kit", { punch = 18, dec = 300, click = 15 }, { body = 50, cut = 45 }, 60, 60 },
    { "Industrial Kit", { punch = 28, dec = 450, click = 40 }, { body = 60, cut = 85 }, 88, 100 },
    { "Trap Kit", { punch = 32, dec = 900, click = 5 }, { body = 30, cut = 70 }, 88, 100 },
    { "Dub Kit", { punch = 20, dec = 450, click = 10 }, { body = 70, cut = 50 }, 75, 75 },
    { "Techno Kit", { punch = 26, dec = 400, click = 30 }, { body = 50, cut = 80 }, 86, 95 },
    { "House Kit", { punch = 22, dec = 380, click = 20 }, { body = 60, cut = 72 }, 84, 88 },
    { "Breakbeat Kit", { punch = 16, dec = 260, click = 35 }, { body = 80, cut = 78 }, 80, 72 },
    { "Synthwave Kit", { punch = 24, dec = 420, click = 20 }, { body = 70, cut = 70 }, 82, 85 },
    { "Ambient Kit", { punch = 12, dec = 600, click = 5 }, { body = 40, cut = 50 }, 70, 65 },
    { "Chip Kit", { punch = 30, dec = 200, click = 40 }, { body = 20, cut = 90 }, 92, 100 },
    { "Cinematic Kit", { punch = 20, dec = 900, click = 15 }, { body = 90, cut = 60 }, 75, 70 },
  }
  for i, d in ipairs(KITS) do
    local nm, kp, sp, hc, cc = d[1], d[2], d[3], d[4], d[5]
    local chip = nm:find("Chip")
    -- 4 layers, each a key range played at the key's pitch (C-3 kick, D-3 snare, F#3 closed hat, A#3 open hat)
    local drums = {
      Z(K.kick(kp), 24, 37, 0, 127, 19 - 36),
      Z(K.snare(sp), 38, 41, 0, 127, 50 - 38),
      Z(K.hat({ dec = 60, cut = hc }), 42, 45, 0, 127, 60 - 42),
      Z(K.hat({ dec = 380, cut = hc - 2 }), 46, 59, 0, 127, 60 - 46),
    }
    if nm:find("Breakbeat") or nm:find("House") or nm:find("Trap") or nm:find("Electro") then
      drums[2] = Z(K.clap({ dec = 260, cut = 60 }), 38, 41, 0, 127, 50 - 38)     -- a clap kit
      drums[2].oscs[2] = o("tri", 30, 0)
    end
    if nm:find("Cinematic") or nm:find("Ambient") then drums[4] = Z(K.cym({ dec = 2500, cut = cc - 15 }), 46, 59, 0, 127, 60 - 46) end
    if chip then
      for _, dr in ipairs(drums) do if dr.oscs then for _, os in ipairs(dr.oscs) do if os.wave == "sine" then os.wave = "square" end end end end
    end
    local kfx = { COMP }
    if nm:find("Lo%-Fi") then kfx = { CRUSH(50), COMP } end
    if nm:find("Industrial") then kfx = { DRV(55), COMP } end
    if nm:find("Trap") or nm:find("808") then kfx = { DRV(20), COMP } end
    local sfx = { fx = { nm:find("Synthwave") and { "reverb", 45, 60, 30, 100, 0 } or ROOM } }
    if nm:find("Dub") then sfx = { fx = { DLYD, HALL } } end
    if nm:find("Ambient") or nm:find("Cinematic") then sfx = { fx = { BIG } } end
    if nm:find("Lo%-Fi") then sfx = { fx = { CRUSH(50), ROOM } } end
    if drums[2].ftype == "bp" then CLAPS(sfx) end
    local more = { L(drums[2], sfx), L(drums[3], nm:find("Lo%-Fi") and { fx = { CRUSH(50) } } or nil), L(drums[4], { fx = { HALL } }) }
    PL(C, nm, L(drums[1], { fx = kfx }), more)
  end

  ------------------------------------------------------------------ 12. PERC KITS (percussion, one key each; some melodic)
  C = "PERC KITS"
  local PK = { "Latin Perc", "African Perc", "Asian Perc", "Orchestral Perc", "Taiko Ensemble", "Junkyard Metal", "Glass Perc",
    "Wood Perc", "Tabla Set", "Steel Drums", "Handpan", "Bell Tree Kit", "Toy Box", "Foley Kit", "Clicks & Pops", "Granular Hits" }
  for i, nm in ipairs(PK) do
    local layers = {}
    local melodic = nm == "Steel Drums" or nm == "Handpan"
    if melodic then
      -- melodic: 4 zones of two octaves, a different timbre each (lower = rounder)
      for z = 1, 4 do
        local lo, hi = (z - 1) * 24, min(95, z * 24 - 1)
        local t = nm == "Handpan" and K.bell(2 + z * 0.01, { d = 2200, r = 1500, idx = 16 + z * 5 })
          or K.bell(2, { d = 900, r = 700, idx = 20 + z * 7 })
        layers[#layers + 1] = Z(t, lo, hi)
      end
    else
      -- 4 instruments, each on a key range played at the key's pitch: drums low, woods, metals, shakers high
      local base = ({ ["Latin Perc"] = { 3, 30 }, ["African Perc"] = { 1.5, 20 }, ["Asian Perc"] = { 2.76, 40 },
        ["Orchestral Perc"] = { 1.41, 30 }, ["Taiko Ensemble"] = { 1, 10 }, ["Junkyard Metal"] = { 1.41, 80 },
        ["Glass Perc"] = { 5.4, 30 }, ["Wood Perc"] = { 3, 45 }, ["Tabla Set"] = { 2, 25 }, ["Bell Tree Kit"] = { 7, 30 },
        ["Toy Box"] = { 4, 35 }, ["Foley Kit"] = { 1.2, 60 }, ["Clicks & Pops"] = { 9, 50 }, ["Granular Hits"] = { 2.2, 70 } })[nm]
      local taiko = nm == "Taiko Ensemble"
      layers[1] = Z(taiko and K.tom({ dec = 1100, bend = 4, noise = 25, vol = 60 }) or K.tom({ dec = 350, bend = 4 }), 24, 41, 0, 127, 4)
      layers[2] = Z(taiko and K.tom({ dec = 500, bend = 3, noise = 35, vol = 56 }) or K.wood({ ratio = base[1], dec = 110, idx = base[2] }), 42, 53, 0, 127, 14)
      layers[3] = Z(K.metal(base[1] + 0.13, { dec = 500, idx = base[2] }), 54, 65, 0, 127, 4)
      layers[4] = Z(K.shaker({ dec = 160, cut = 76 }), 66, 95, 0, 127, -12)
    end
    local more = {}
    for k = 2, #layers do more[#more + 1] = L(layers[k], k == 3 and { fx = { HALL } } or nil) end
    local fx = { ROOM }
    if nm:find("Glass") or nm:find("Bell") or nm == "Handpan" then fx = { DLYD, HALL } end
    if nm:find("Granular") then fx = { CRUSH(65), DLY8, HALL } end
    if nm:find("Junkyard") then fx = { DRV(30), ROOM } end
    PL(C, nm, L(layers[1], { fx = fx }), more)
  end

  ------------------------------------------------------------------ 13. CHOIRS (SATB zones + breath + shimmer)
  C = "CHOIRS"
  local CH = { { "Grand Choir", "VOX AEIOU M", "VOX AEIOU F" }, { "Ooh Choir", "VOX OUA M", "VOX OUA F" },
    { "Aah Choir", "VOX AOU M", "VOX AOU F" }, { "Angels", "VOX IEA F", "VOX EIE F" }, { "Monks", "VOX UOAEI M", "VOX OUA M" },
    { "Children Choir", "VOX EIE F", "VOX IEA F" }, { "Gospel Voices", "VOX AEIOU M", "VOX AOU F" },
    { "Dark Choir", "VOX OUA M", "VOX UOAEI M" }, { "Space Choir", "VOX AOU F", "FORM TWIN 1" },
    { "Mmm Choir", "VOX UOAEI M", "VOX UOAEI F" }, { "Vocoder Choir", "FORM MID HIGH", "VOX AEIOU F" },
    { "Choir Pad", "VOX AOU M", "VOX AOU F" }, { "Requiem", "VOX OUA M", "VOX AEIOU F" },
    { "Ethereal Voices", "VOX IEA F", "SPEC SPARKLE" }, { "Chant Layers", "VOX UOAEI M", "VOX AOU M" },
    { "Voices of Dawn", "VOX AEIOU F", "VOX OUA F" } }
  for i, d in ipairs(CH) do
    local nm = d[1]
    local main = Z(K.choir(d[3], { a = 500 }), 62, 95)                     -- sopranos
    local more = {
      L(Z(K.choir(d[2], { a = 580, pos = 30, vol = 95 }), 40, 66)),           -- altos and tenors
      L(Z(K.choir(d[2], { a = 650, pos = 50, vol = 95 }), 0, 47), { fx = { HALL } }), -- basses
      L(K.noise({ a = 400, vol = 18, cut = 70 })),                           -- breath (or the preset's own layer)
    }
    if nm == "Angels" or nm == "Ethereal Voices" or nm == "Space Choir" or nm == "Voices of Dawn" then
      special(more, L(Z(K.wt("SPEC SPARKLE", { a = 1500, r = 3000, scan = 100, ms = 6000, mode = "pingpong", vol = 35 }), 0, 95, 0, 127, 12),
        { fx = { DLYD } }))
    end
    if nm == "Monks" or nm == "Dark Choir" or nm == "Requiem" then special(more, L(K.sub({ a = 800, vol = 35, r = 1500 }))) end
    if nm == "Choir Pad" then special(more, L(K.sawpad({ a = 1000, cut = 32, vol = 45 }))) end
    local rk = { lfo = { [1] = { "sine", 62, delay = 500, fade = 800 } }, mod = { { "lfo1", "fine", 8 } }, fx = { ENS, BIG } }
    PL(C, nm, L(main, rk), more)
  end

  ------------------------------------------------------------------ 14. CINEMATIC (impacts, risers, braams, drones)
  C = "CINEMATIC"
  local CI = { "Titan Impact", "Braam", "Riser Stack", "Downer Boom", "Metal Hit", "Trailer Hit", "Dark Drone Stack",
    "Tension Strings", "Sci-Fi Hit", "Doom Braam", "Glass Shatter", "Heartbeat Pulse", "Dread Swell", "Earthquake",
    "Hope Swell", "Warp Gate" }
  for i, nm in ipairs(CI) do
    local main, more
    if nm:find("Braam") then
      main = K.brass({ a = 80, cut = 30, fenv = 50, vol = 40 })
      more = { L(K.sub({ a = 50, vol = 60, r = 800 })), L(Z(K.brass({ a = 120, cut = 26, vol = 80 }), 0, 95, 0, 127, -12), { fx = { DRV(55) } }),
        L(K.noise({ a = 200, d = 1500, s = 30, r = 1500, vol = 25, cut = 45 })) }
      if nm == "Doom Braam" then special(more, L(Z(K.brass({ a = 150, cut = 20, vol = 70 }), 0, 95, 0, 127, -24))) end
    elseif nm:find("Riser") or nm:find("Swell") or nm:find("Warp") then
      main = K.sawpad({ a = 3000, d = 100, s = 100, r = 1500, cut = 20, vol = 34, x = { penv = 12, pa = 3500, pd = 10, ps = 100 } })
      more = { L(K.noise({ a = 3500, s = 100, r = 1500, vol = 35, cut = 30, x = { fenv = 60, fa = 3500, fd = 10, fs = 100 } })),
        L(Z(K.wt("SYNC SAW 2-16", { a = 3000, scan = 100, ms = 3500, vol = 40 }), 0, 95, 0, 127, 12)),
        L(K.sub({ a = 3000, vol = 40, r = 1500 })) }
      if nm == "Hope Swell" then special(more, L(K.choir("VOX AOU F", { a = 2500, vol = 70 }), { fx = { HALL } })) end
    elseif nm:find("Drone") or nm:find("Tension") then
      main = K.string({ a = 2000, cut = 30, det = 20, vol = 30 })
      more = { L(K.wt("TEXTURE 05", { a = 2500, scan = 80, ms = 9000, mode = "pingpong", vol = 50 })),
        L(K.sub({ a = 2000, vol = 45, r = 3000 })),
        L(Z(K.string({ a = 3000, cut = 45, vol = 50 }), 0, 95, 0, 127, 13), { lfo = { [1] = { "sine", 12 } }, mod = { { "lfo1", "level", 50 } } }) }
    else
      -- impacts and hits: a sub boom, a noise burst, a metal ring and a tail
      main = K.kick({ punch = 20, dec = 2500, click = 30, vol = 60 })
      more = { L(K.noise({ a = 0, d = 500, s = 0, r = 400, vol = 50, cut = 60, ftype = "lp" })),
        L(K.metal(1.41, { dec = 2500, idx = 70, vol = 45 }), { fx = { BIG } }),
        L(K.sub({ a = 0, d = 3000, s = 0, r = 3000, vol = 60, tr = -24 })) }
      if nm == "Glass Shatter" then special(more, L(Z(K.bell(9, { d = 1500, idx = 60, vol = 60 }), 0, 95, 0, 127, 24), { fx = { DLY8 } })) end
      if nm == "Heartbeat Pulse" then main.d = 300 end
      if nm == "Sci-Fi Hit" then special(more, L(K.wt("FM 1:7 DEEP", { a = 0, d = 1200, s = 0, scan = -100, ms = 1200, vol = 50 }))) end
      if nm == "Earthquake" then special(more, L(K.noise({ a = 500, d = 4000, s = 0, r = 2000, vol = 40, cut = 15, ftype = "lp" }))) end
    end
    PL(C, nm, L(main, { fx = { DRV(20), BIG } }), more)
  end

  ------------------------------------------------------------------ 15. MOTION (evolving layers, each moving on its own)
  C = "MOTION"
  local MO = { "Tidal Layers", "Clockwork Garden", "Breathing City", "Drift Layers", "Shifting Dunes", "Pulse Meadow",
    "Spiral Galaxy", "Rain Machine", "Living Pad", "Phase Weave", "Echo Garden", "Kaleidoscope", "Wandering Bells",
    "Night Traffic", "Northern Motion", "Orbit Layers" }
  for i, nm in ipairs(MO) do
    local n = 3 + (i % 2)          -- 3 or 4 layers
    local main = K.wt(({ "MORPH 01", "PWM PULSE 3", "FORM WIDE HIGH", "MORPH 07", "SPEC COMB 1", "HARM ODD" })[(i % 6) + 1],
      { pos = 0, scan = 100, ms = 4000 + i * 500, mode = "pingpong", a = 1500, r = 3000, vol = 40 })
    local more = {}
    local tables = { "TEXTURE 03", "SPEC WAVES", "VOX AOU F", "BELL 5", "MORPH 12", "FOLD SIN SOFT", "HARM SPREAD", "FM 1:3 SOFT" }
    for k = 2, n do
      local t = K.wt(tables[(i + k) % #tables + 1], { pos = 20, scan = 80, ms = 3000 + k * 1300, mode = (k % 2 == 0) and "pingpong" or "loop",
        a = 1000 + k * 300, r = 3000, vol = 70 - k * 4 })
      if k % 3 == 0 then t.transpose = 12 elseif k % 4 == 0 then t.transpose = -12 end
      if k >= 4 then if k % 2 == 0 then Z(t, 0, 62, 0, 127, t.transpose) else Z(t, 57, 95, 0, 127, t.transpose) end end
      local rate = 10 + k * 6
      more[#more + 1] = L(t, { lfo = { [1] = { k % 2 == 0 and "sine" or "smooth", rate }, [2] = { "tri", rate + 7 } },
        mod = { { "lfo1", "level", 45 }, { "lfo2", "pan", 70 } }, fx = (k == 2) and { DLYD } or nil })
    end
    if nm:find("Clockwork") or nm:find("Pulse") or nm:find("Rain") then
      special(more, L(K.pluck("saw", { d = 200, vol = 60 }), { lfo = { [1] = { "square", 60, sync = "1/16" } },
        mod = { { "lfo1", "level", -80 } }, fx = { DLY8 } }))
    end
    PL(C, nm, L(main, { lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "cut", 10 } }, fx = { PHS, HALL } }), more)
  end

  ------------------------------------------------------------------ 16. ORCHESTRA (4 sections spread over the keyboard)
  C = "ORCHESTRA"
  local OR = { "Tutti", "Strings & Horns", "Woodwind Choir", "Harp & Flutes", "Epic Orchestra", "Pastoral", "Fantasy Tutti",
    "Chamber Tutti", "Brass & Timpani", "Film Score", "Winter Orchestra", "Heroic Theme", "Mystery Tutti", "Lullaby Tutti",
    "Battle Orchestra", "Full Orchestra" }
  for i, nm in ipairs(OR) do
    local all = {
      Z(K.string({ a = 250, cut = 52 }), 60, 95),                              -- violins
      Z(K.string({ a = 300, cut = 46, vol = 95 }), 48, 71),                     -- violas
      Z(K.string({ a = 350, cut = 40, vol = 95 }), 36, 59),                     -- cellos
      Z(K.string({ a = 400, cut = 34, vol = 95 }), 0, 47),                      -- basses
      Z(K.brass({ a = 120, cut = 26, vol = 70 }), 36, 66),                      -- horns
      Z(K.brass({ a = 60, cut = 34, vol = 60 }), 55, 84, 90, 127),             -- trumpets (loud only)
      Z(K.wt("INS FLUTE", { pos = 50, a = 120, s = 85, r = 300, vol = 50 }), 67, 95), -- flutes
      Z(K.wt("INS CLARINET", { pos = 40, a = 80, s = 85, r = 250, vol = 45 }), 50, 77), -- clarinets
      Z(K.wt("INS OBOE", { pos = 40, a = 80, s = 85, r = 250, vol = 40 }), 60, 84),
      Z(K.wt("INS BASSOON", { pos = 40, a = 80, s = 85, r = 250, vol = 45 }), 24, 55),
      Z(K.pluck("tri", { d = 1500, cut = 50, fenv = 20, vol = 50 }), 36, 95),   -- harp
      Z(K.bell(5, { d = 1800, vol = 35 }), 72, 95, 0, 127, 12),                -- glockenspiel
      Z(K.tom({ dec = 900, bend = 3, vol = 55 }), 0, 35, 100, 127),            -- timpani on hard low notes
      Z(K.cym({ dec = 2500, vol = 22 }), 0, 95, 124, 127),                     -- cymbal on the hardest notes
      Z(K.choir("VOX AOU F", { a = 700, vol = 40 }), 48, 95),                  -- choir
      Z(K.sub({ a = 300, vol = 30 }), 0, 47),                                  -- weight
    }
    -- 4 sections each: { section, keyLo, keyHi } (high strings / low strings / brass / winds ...), together they
    -- cover the keyboard; trumpets, timpani and cymbals keep their velocity ranges (loud notes only)
    local HI, LO, BR = { 1, 55, 95 }, { 3, 0, 59 }, { 5, 36, 72 }
    local PICK = {
      ["Tutti"] = { HI, LO, BR, { 7, 67, 95 } },
      ["Strings & Horns"] = { HI, LO, BR, { 16, 0, 47 } },
      ["Woodwind Choir"] = { { 7, 67, 95 }, { 8, 48, 72 }, { 9, 60, 84 }, { 10, 0, 55 } },
      ["Harp & Flutes"] = { { 11, 24, 95 }, { 7, 60, 95 }, { 12, 72, 95 }, { 2, 36, 71 } },
      ["Epic Orchestra"] = { HI, LO, BR, { 13, 0, 47 } },
      ["Pastoral"] = { { 8, 48, 95 }, { 7, 67, 95 }, HI, LO },
      ["Fantasy Tutti"] = { { 7, 60, 95 }, { 1, 48, 95 }, { 11, 24, 95 }, { 15, 48, 95 } },
      ["Chamber Tutti"] = { { 1, 60, 95 }, { 2, 48, 71 }, { 3, 0, 59 }, { 8, 50, 77 } },
      ["Brass & Timpani"] = { BR, { 6, 55, 95 }, { 13, 0, 47 }, { 16, 0, 47 } },
      ["Film Score"] = { { 2, 48, 95 }, LO, BR, { 15, 48, 95 } },
      ["Winter Orchestra"] = { { 12, 72, 95 }, { 1, 48, 95 }, { 7, 60, 95 }, { 15, 48, 95 } },
      ["Heroic Theme"] = { { 6, 55, 95 }, BR, { 1, 48, 95 }, { 16, 0, 47 } },
      ["Mystery Tutti"] = { LO, { 10, 24, 55 }, { 15, 48, 95 }, { 12, 72, 95 } },
      ["Lullaby Tutti"] = { { 11, 24, 95 }, { 7, 60, 95 }, { 12, 72, 95 }, { 2, 36, 71 } },
      ["Battle Orchestra"] = { BR, { 6, 55, 95 }, LO, { 13, 0, 47 } },
      ["Full Orchestra"] = { HI, LO, BR, { 7, 60, 95 } },
    }
    local pick, used = {}, {}
    for k, p in ipairs(PICK[nm]) do
      local t = all[p[1]]
      if used[t] then t = Song.copyValue(t) end
      used[t] = true
      t.keyLo, t.keyHi = p[2], p[3]
      pick[k] = t
    end
    local more = {}
    for k = 2, #pick do more[#more + 1] = L(pick[k], k == 2 and { fx = { HALL } } or nil) end
    PL(C, nm, L(pick[1], { fx = { ENS, HALL } }), more)
  end
end
