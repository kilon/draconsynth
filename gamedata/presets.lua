-- presets.lua : the 632 factory presets (read-only, always present) and helpers for user presets.
-- A factory preset is a list of fields laid over a fresh instrument; `layers` adds layers 2..16
-- (extra oscillators, drum parts). User presets are whole instruments kept in song.presets.
local Song = require("song")
local Synth = require("synth")

local Presets = {}

Presets.CATEGORIES = { "BASS", "LEAD", "PAD", "KEYS", "BELL", "BRASS", "STRINGS", "PLUCK", "ORGAN", "CHIP", "FX", "DRUMS",
  "AMBIENT", "TEXTURE", "SOUNDSCAPE",       -- 120 ambient pads (presets_ambient.lua)
  "SW BASS", "SW LEAD", "SW PAD", "SW ARP", "SW KEYS", "SW DRUMS",   -- 120 synthwave sounds (presets_synthwave.lua)
  "LAYERED PADS", "LAYERED STRINGS", "LAYERED BRASS", "LAYERED KEYS", "LAYERED ORGANS", "LAYERED BELLS", "LAYERED LEADS",
  "LAYERED BASS", "SPLITS", "VELOCITY", "DRUM KITS", "PERC KITS", "CHOIRS", "CINEMATIC", "MOTION",
  "ORCHESTRA",     -- 256 multi-layer sounds (presets_layered.lua)
  "MORPH" }        -- 16 MORPH oscillator sounds

local list = {}
Presets.list = list

local function add(cat, name, t)
  t.cat, t.name = cat, name
  list[#list + 1] = t
end

-- VA oscillator: wave, level, coarse (semitones), fine (cents)
local function o(w, l, c, f) return { on = true, wave = w, level = l or 100, coarse = c or 0, fine = f or 0 } end
local function VA(oscs, t)
  t.osc = "va"
  local full = {}
  for j = 1, Song.NUM_VA do full[j] = oscs[j] or { on = false, wave = "saw", level = 100, coarse = 0, fine = 0 } end
  t.oscs = full
  return t
end
local function WT(tbl, pos, scan, scanMs, t)
  t.osc, t.wt, t.wtPos, t.wtScan, t.wtScanMs = "wt", tbl, pos, scan or 0, scanMs or 1000
  return t
end
-- partials from a function k -> level or a table { [k] = level }
local function parts(src)
  local p = {}
  for k = 1, Song.NUM_PARTIALS do
    local v = type(src) == "function" and src(k) or src[k] or 0
    p[k] = math.max(0, math.min(100, math.floor(v + 0.5)))
  end
  return p
end
local function ADD(src, t) t.osc, t.partials = "add", parts(src); return t end
-- FM: operator 1 is the carrier (ratio, t.fmWave, feedback t.fmFb); each entry of ops becomes operator 2, 3, ...
-- and modulates operator `to` (default 1) by its vol (0..100, 64 = 1.6 cycles), with its own envelope.
local function FM(ratio, t, ops)
  t.osc = "fm"
  Song.defaultFm(t)
  t.fmMx[2][1] = 0
  local c = t.fmOps[1]
  c.ratio, c.wave = ratio, t.fmWave or "sine"
  t.fmMx[1][1] = t.fmFb or 0
  t.fmWave, t.fmFb = nil, nil
  for i, op in ipairs(ops or {}) do
    local j = i + 1
    local d = t.fmOps[j]
    -- the old operator layers were not transposed with the carrier: keep their pitch
    d.ratio, d.wave = Song.nearestRatio((op.ratio or 1) * 2 ^ (-(t.transpose or 0) / 12)), op.fmWave or "sine"
    d.a, d.d, d.s, d.r = op.a or 0, op.d or 0, op.s or 100, op.r or 2000
    t.fmMx[j][op.to or 1] = op.vol or 40
    t.fmMx[j][j] = op.fmFb or 0
  end
  return t
end
-- extra layers for any preset
local function layers(t, ls)
  t.layers = t.layers or {}
  for k, l in pairs(ls) do t.layers[k] = l end
  return t
end

local saw = function(k) return 100 / k end
local odd = function(k) return k % 2 == 1 and 100 / k or 0 end

------------------------------------------------------------------ BASS
add("BASS", "Sub Bass", VA({ o("sine", 100), o("tri", 40, 12), o("saw", 8, 12) }, { vol = 60, a = 2, d = 300, s = 88, r = 80, sweep = 5, sweepMs = 12 }))
add("BASS", "Saw Bass", VA({ o("saw", 100), o("saw", 70, 0, 7), o("square", 70, -12) },
  { vol = 52, a = 1, d = 250, s = 60, r = 70, cut = 35, res = 30, fenv = 40, fa = 0, fd = 220, fs = 10 }))
add("BASS", "Acid 303", VA({ o("saw", 100) },
  { vol = 50, a = 1, d = 400, s = 70, r = 40, cut = 18, res = 85, fenv = 60, fd = 180, fs = 0 }))
add("BASS", "FM Bass", FM(1, { vol = 56, a = 1, d = 400, s = 50, r = 80 },
  { { ratio = 1, vol = 44, a = 0, d = 250, s = 15, r = 80 } }))
add("BASS", "Rubber Bass", FM(0.5, { vol = 58, a = 1, d = 300, s = 70, r = 60, fmFb = 20 },
  { { ratio = 1, vol = 30, a = 0, d = 160, s = 0, r = 60 } }))
add("BASS", "Reese", VA({ o("saw", 100, 0, -12), o("saw", 100, 0, 12), o("sine", 60, -12) },
  { vol = 48, a = 5, d = 500, s = 100, r = 120, cut = 45, res = 20 }))
add("BASS", "Growl WT", WT("FORMANT", 10, 70, 400, { vol = 50, a = 2, d = 400, s = 80, r = 90, cut = 70 }))
add("BASS", "Square Sub", VA({ o("square", 100), o("pulse25", 50, 0, 6), o("sine", 80, -12) },
  { vol = 50, a = 1, d = 300, s = 80, r = 60, cut = 50, fenv = 20, fd = 120 }))
add("BASS", "Pluck Bass", ADD(function(k) return k == 1 and 100 or 85 / k end, { vol = 56, a = 0, d = 420, s = 0, r = 60, cut = 30, fenv = 55, fd = 150, res = 20 }))
add("BASS", "Wobble", WT("BASIC", 0, 0, 1000,
  { vol = 50, a = 2, d = 400, s = 100, r = 100, cut = 40, res = 50, ma = 300, md = 300, ms = 0, menv = 90, mdest = "cut" }))

------------------------------------------------------------------ LEAD
add("LEAD", "Saw Lead", VA({ o("saw", 100, 0, -11), o("saw", 100, 0, 2), o("saw", 90, 0, 12), o("saw", 50, 12, -5), o("square", 35, -12) },
  { vol = 40, a = 5, d = 400, s = 80, r = 200, cut = 75, res = 15 }))
add("LEAD", "Square Lead", VA({ o("square", 100, 0, -4), o("pulse25", 70, 0, 6), o("square", 40, 12, 5) }, { vol = 40, a = 3, d = 300, s = 70, r = 150 }))
add("LEAD", "Sync Lead", WT("SYNC", 0, 100, 600, { vol = 40, a = 3, d = 400, s = 80, r = 180 }))
add("LEAD", "FM Lead", FM(1, { vol = 42, a = 5, d = 500, s = 80, r = 200, fmFb = 25 },
  { { ratio = 2, vol = 28, a = 10, d = 600, s = 60, r = 200 } }))
add("LEAD", "Vocal Lead", WT("VOCAL", 0, 100, 1500, { vol = 42, a = 20, d = 500, s = 90, r = 250 }))
add("LEAD", "Flute", ADD({ 100, 25, 12, 5, 2 }, { vol = 44, a = 60, d = 300, s = 85, r = 200, penv = -1, pa = 0, pd = 80 }))
add("LEAD", "Pulse Lead", VA({ o("pulse25", 100), o("pulse12", 60, 0, 10) }, { vol = 40, a = 2, d = 300, s = 70, r = 150 }))
add("LEAD", "Screamer", WT("FOLD", 30, 60, 800, { vol = 36, a = 5, d = 400, s = 80, r = 200, cut = 80, res = 40 }))
add("LEAD", "Mono Glide", VA({ o("saw", 100, 0, -4), o("saw", 70, 0, 5), o("square", 80, -12) },
  { vol = 40, a = 2, d = 400, s = 90, r = 120, cut = 60, res = 30, fenv = 20, fd = 300, sweep = -2, sweepMs = 60 }))
add("LEAD", "Whistle", ADD({ 100, 4, 2 }, { vol = 44, a = 40, d = 300, s = 90, r = 150, penv = 1, pd = 60 }))

------------------------------------------------------------------ PAD
add("PAD", "Warm Pad", VA({ o("saw", 100, 0, -13), o("saw", 90, 0, -3), o("saw", 100, 0, 9), o("tri", 70, -12), o("saw", 30, 12, 6) },
  { vol = 36, a = 600, d = 800, s = 85, r = 1200, cut = 45, res = 10, fenv = 15, fa = 900, fd = 1000, fs = 50 }))
add("PAD", "Glass Pad", WT("HARMONIC", 10, 50, 3000, { vol = 36, a = 500, d = 1000, s = 80, r = 1500 }))
add("PAD", "Choir", WT("VOCAL", 20, 30, 4000,
  { vol = 38, a = 700, d = 900, s = 90, r = 1400, cut = 70 }))
add("PAD", "Additive Pad", ADD(odd, { vol = 36, a = 800, d = 1000, s = 85, r = 1500, cut = 60 }))
add("PAD", "FM Pad", FM(1, { vol = 38, a = 700, d = 1000, s = 90, r = 1500 },
  { { ratio = 2, vol = 18, a = 1500, d = 1500, s = 60, r = 1500 } }))
add("PAD", "Dark Pad", VA({ o("saw", 100, 0, -8), o("saw", 80, 0, 7), o("square", 80, -12, 6) },
  { vol = 40, a = 900, d = 1000, s = 90, r = 1600, cut = 25, res = 25 }))
add("PAD", "Shimmer", ADD({ 100, 0, 0, 40, 0, 0, 0, 30, 0, 0, 0, 0, 0, 0, 0, 20 },
  { vol = 34, a = 1000, d = 1200, s = 80, r = 2000 }))
add("PAD", "Sweep Pad", VA({ o("saw", 100, 0, -14), o("saw", 90, 0, 1), o("saw", 100, 0, 13), o("saw", 50, -12, 4) },
  { vol = 36, a = 400, d = 800, s = 90, r = 1500, cut = 15, res = 45, fenv = 55, fa = 2500, fd = 2500, fs = 40 }))
add("PAD", "Formant Pad", WT("FORMANT", 0, 100, 6000, { vol = 36, a = 800, d = 1000, s = 90, r = 1800 }))
add("PAD", "Digital Pad", WT("DIGITAL", 30, 40, 5000, { vol = 32, a = 600, d = 1000, s = 85, r = 1600, cut = 65 }))

------------------------------------------------------------------ KEYS
add("KEYS", "E.Piano", FM(1, { vol = 48, a = 1, d = 1600, s = 0, r = 400 },
  { { ratio = 1, vol = 22, a = 0, d = 900, s = 0, r = 300 }, { ratio = 14, vol = 6, a = 0, d = 120, s = 0, r = 80 } }))
add("KEYS", "FM Keys", FM(1, { vol = 46, a = 1, d = 1200, s = 20, r = 300 },
  { { ratio = 3, vol = 18, a = 0, d = 600, s = 10, r = 200 } }))
add("KEYS", "Clav", VA({ o("pulse25", 100), o("pulse12", 60, 12) },
  { vol = 44, a = 0, d = 500, s = 0, r = 60, cut = 50, res = 35, fenv = 40, fd = 120 }))
add("KEYS", "Digital Piano", ADD({ 100, 45, 30, 20, 12, 8, 5, 3 },
  { vol = 48, a = 1, d = 1400, s = 0, r = 300, cut = 55, fenv = 40, fd = 600 }))
add("KEYS", "Wurly", FM(1, { vol = 46, a = 1, d = 1000, s = 30, r = 250, fmWave = "sine" },
  { { ratio = 1, vol = 26, a = 0, d = 400, s = 20, r = 200, fmWave = "tri" } }))
add("KEYS", "Harpsichord", VA({ o("saw", 100), o("pulse12", 70, 12) },
  { vol = 42, a = 0, d = 900, s = 0, r = 150, cut = 75, fenv = 25, fd = 300 }))
add("KEYS", "Toy Piano", FM(1, { vol = 44, a = 0, d = 800, s = 0, r = 200 },
  { { ratio = 3.5, vol = 20, a = 0, d = 300, s = 0, r = 100 } }))
add("KEYS", "Soft Keys", WT("BASIC", 15, 0, 1000, { vol = 46, a = 5, d = 1200, s = 20, r = 400, cut = 55, fenv = 25, fd = 500 }))
add("KEYS", "Vibes", FM(1, { vol = 46, a = 0, d = 2000, s = 0, r = 600 },
  { { ratio = 4, vol = 14, a = 0, d = 500, s = 0, r = 300 } }))
add("KEYS", "Stage Piano", ADD(function(k) return 100 / (k ^ 1.3) end,
  { vol = 50, a = 1, d = 1800, s = 0, r = 400, cut = 60, fenv = 35, fd = 900 }))

------------------------------------------------------------------ BELL
add("BELL", "Tubular Bell", FM(1, { vol = 44, a = 0, d = 3000, s = 0, r = 1500 },
  { { ratio = 3.5, vol = 30, a = 0, d = 2500, s = 0, r = 1500 } }))
add("BELL", "Glockenspiel", ADD({ [1] = 100, [3] = 0, [5] = 30, [8] = 40, [12] = 25, [17] = 15 },
  { vol = 44, a = 0, d = 1500, s = 0, r = 800, transpose = 12 }))
add("BELL", "Crystal", FM(1, { vol = 42, a = 0, d = 2500, s = 0, r = 1500 },
  { { ratio = 7, vol = 20, a = 0, d = 1500, s = 0, r = 800 } }))
add("BELL", "Gamelan", FM(1, { vol = 44, a = 0, d = 2200, s = 0, r = 1200 },
  { { ratio = 1.5, vol = 34, a = 0, d = 1800, s = 0, r = 900 } }))
add("BELL", "Music Box", FM(2, { vol = 44, a = 0, d = 1400, s = 0, r = 700 },
  { { ratio = 5, vol = 12, a = 0, d = 400, s = 0, r = 200 } }))
add("BELL", "Chimes", ADD({ [1] = 100, [3] = 55, [5] = 40, [8] = 50, [12] = 35, [17] = 30, [23] = 20 },
  { vol = 42, a = 0, d = 2500, s = 0, r = 1500 }))
add("BELL", "Marimba", FM(1, { vol = 50, a = 0, d = 600, s = 0, r = 200 },
  { { ratio = 4, vol = 22, a = 0, d = 80, s = 0, r = 50 } }))
add("BELL", "Kalimba", FM(1, { vol = 48, a = 0, d = 700, s = 0, r = 300 },
  { { ratio = 6, vol = 14, a = 0, d = 60, s = 0, r = 40 } }))
add("BELL", "Bell Pad", WT("BELL", 30, 60, 3000, { vol = 38, a = 20, d = 2500, s = 50, r = 2000 }))
add("BELL", "Church Bell", FM(1, { vol = 44, a = 0, d = 4000, s = 0, r = 2500, transpose = -12 },
  { { ratio = 2.5, vol = 40, a = 0, d = 3000, s = 0, r = 2000 }, { ratio = 5.5, vol = 10, a = 0, d = 800, s = 0, r = 500 } }))

------------------------------------------------------------------ BRASS
add("BRASS", "Synth Brass", VA({ o("saw", 100, 0, -9), o("saw", 100, 0, 0), o("saw", 100, 0, 8), o("square", 40, -12) },
  { vol = 42, a = 30, d = 500, s = 80, r = 200, cut = 30, res = 10, fenv = 45, fa = 80, fd = 400, fs = 30 }))
add("BRASS", "FM Brass", FM(1, { vol = 44, a = 50, d = 600, s = 85, r = 200 },
  { { ratio = 1, vol = 30, a = 90, d = 500, s = 70, r = 200 } }))
add("BRASS", "Trumpet", WT("FORMANT", 35, 20, 300, { vol = 42, a = 40, d = 400, s = 85, r = 150, penv = -1, pd = 60 }))
add("BRASS", "Horn Section", VA({ o("saw", 100, 0, -10), o("saw", 100, 0, 10), o("saw", 80, -12) },
  { vol = 40, a = 80, d = 600, s = 85, r = 300, cut = 35, fenv = 30, fa = 150, fd = 500, fs = 40 }))
add("BRASS", "Brass Stab", VA({ o("saw", 100, 0, -5), o("saw", 100, 0, 5), o("saw", 60, 12) },
  { vol = 44, a = 5, d = 300, s = 0, r = 150, cut = 30, fenv = 55, fd = 220 }))
add("BRASS", "Soft Horn", FM(1, { vol = 42, a = 120, d = 800, s = 85, r = 300 },
  { { ratio = 1, vol = 16, a = 200, d = 800, s = 60, r = 300 } }))
add("BRASS", "Tuba", FM(0.5, { vol = 50, a = 60, d = 600, s = 85, r = 150 },
  { { ratio = 1, vol = 24, a = 80, d = 500, s = 60, r = 150 } }))
add("BRASS", "Fanfare", ADD(saw, { vol = 42, a = 30, d = 500, s = 80, r = 200, cut = 35, fenv = 40, fa = 60, fd = 400, fs = 35 }))
add("BRASS", "Poly Brass", VA({ o("saw", 100, 0, -14), o("saw", 80, 0, -4), o("saw", 100, 0, 13), o("pulse25", 50) },
  { vol = 40, a = 60, d = 700, s = 80, r = 350, cut = 40, fenv = 30, fa = 200, fd = 600, fs = 40 }))
add("BRASS", "Bright Brass", FM(1, { vol = 44, a = 30, d = 600, s = 85, r = 200, fmFb = 30 },
  { { ratio = 1, vol = 38, a = 60, d = 400, s = 75, r = 200 } }))

------------------------------------------------------------------ STRINGS
add("STRINGS", "Strings", VA({ o("saw", 100, 0, -14), o("saw", 100, 0, -4), o("saw", 100, 0, 6), o("saw", 100, 0, 15), o("saw", 60, 12, 3) },
  { vol = 38, a = 260, d = 800, s = 90, r = 700, cut = 55, res = 5 }))
add("STRINGS", "Violin", WT("FORMANT", 50, -20, 2000, { vol = 40, a = 120, d = 500, s = 90, r = 300, penv = -1, pd = 120 }))
add("STRINGS", "Cello", VA({ o("saw", 100), o("saw", 60, 0, 6), o("pulse25", 40, 0, -5) },
  { vol = 44, a = 130, d = 800, s = 90, r = 400, cut = 40, res = 15, transpose = -12 }))
add("STRINGS", "Pizzicato", ADD(saw, { vol = 48, a = 0, d = 400, s = 0, r = 100, cut = 45, fenv = 35, fd = 120 }))
add("STRINGS", "Orchestra", WT("HARMONIC", 70, 0, 1000, { vol = 38, a = 400, d = 900, s = 90, r = 900, cut = 60 }))
add("STRINGS", "Solina", VA({ o("saw", 100, 0, -15), o("saw", 100, 0, 15), o("saw", 80, 12, -6), o("saw", 80, 12, 6) },
  { vol = 34, a = 200, d = 800, s = 95, r = 800, cut = 60, menv = 15, ma = 0, md = 2000, ms = 100, mdest = "fine" }))
add("STRINGS", "FM Strings", FM(1, { vol = 40, a = 350, d = 900, s = 90, r = 800 },
  { { ratio = 1, vol = 20, a = 400, d = 900, s = 70, r = 800 }, { ratio = 3, vol = 6, a = 500, d = 900, s = 70, r = 800 } }))
add("STRINGS", "Harp", ADD(function(k) return 100 / (k * k) end, { vol = 48, a = 0, d = 1500, s = 0, r = 600 }))
add("STRINGS", "Slow Strings", VA({ o("saw", 100, 0, -16), o("saw", 100, 0, -5), o("saw", 100, 0, 6), o("saw", 100, 0, 15) },
  { vol = 38, a = 1200, d = 1000, s = 95, r = 1500, cut = 45 }))
add("STRINGS", "Tremolo Str", VA({ o("saw", 100, 0, -12), o("saw", 100, 0, 1), o("saw", 100, 0, 12) },
  { vol = 38, a = 200, d = 120, s = 60, r = 600, cut = 55 }))

------------------------------------------------------------------ PLUCK
add("PLUCK", "Saw Pluck", VA({ o("saw", 100, 0, -9), o("saw", 100, 0, 7), o("square", 40, 12) },
  { vol = 44, a = 0, d = 350, s = 0, r = 150, cut = 25, res = 30, fenv = 55, fd = 180 }))
add("PLUCK", "FM Pluck", FM(1, { vol = 46, a = 0, d = 500, s = 0, r = 150 },
  { { ratio = 2, vol = 30, a = 0, d = 150, s = 0, r = 80 } }))
add("PLUCK", "Guitar", ADD(function(k) return 100 / k * (k % 4 == 0 and 0.3 or 1) end,
  { vol = 48, a = 0, d = 1200, s = 0, r = 200, cut = 50, fenv = 40, fd = 400 }))
add("PLUCK", "Koto", FM(1, { vol = 46, a = 0, d = 900, s = 0, r = 200 },
  { { ratio = 3, vol = 22, a = 0, d = 250, s = 0, r = 100 } }))
add("PLUCK", "Harp Pluck", WT("HARMONIC", 40, -40, 400, { vol = 46, a = 0, d = 800, s = 0, r = 300 }))
add("PLUCK", "Square Pluck", VA({ o("square", 100), o("pulse25", 60, 0, 7) }, { vol = 44, a = 0, d = 250, s = 0, r = 100, cut = 35, fenv = 45, fd = 120 }))
add("PLUCK", "Banjo", FM(1, { vol = 46, a = 0, d = 500, s = 0, r = 120, fmFb = 30 },
  { { ratio = 5, vol = 16, a = 0, d = 120, s = 0, r = 60 } }))
add("PLUCK", "Sitar", WT("SYNC", 50, -40, 800, { vol = 44, a = 0, d = 1200, s = 10, r = 300, penv = 1, pd = 40 }))
add("PLUCK", "Dulcimer", ADD({ 100, 60, 40, 50, 30, 20, 10, 8 }, { vol = 44, a = 0, d = 1000, s = 0, r = 400 }))
add("PLUCK", "Pluck Echo", VA({ o("tri", 100), o("pulse25", 40, 12) },
  { vol = 44, a = 0, d = 300, s = 0, r = 300, cut = 40, fenv = 40, fd = 150 }))

------------------------------------------------------------------ ORGAN
add("ORGAN", "Drawbar 888", ADD({ [1] = 100, [2] = 100, [3] = 100 }, { vol = 42, a = 2, d = 100, s = 100, r = 60 }))
add("ORGAN", "Full Organ", ADD({ [1] = 100, [2] = 90, [3] = 80, [4] = 80, [6] = 70, [8] = 70, [10] = 50, [12] = 50, [16] = 40 },
  { vol = 38, a = 2, d = 100, s = 100, r = 60 }))
add("ORGAN", "Jazz Organ", ADD({ [1] = 100, [2] = 80, [3] = 60, [4] = 25 }, { vol = 42, a = 2, d = 150, s = 100, r = 50, penv = 0 }))
add("ORGAN", "Church Organ", ADD({ [1] = 100, [2] = 70, [4] = 60, [8] = 40, [16] = 30, [3] = 40, [6] = 30 },
  { vol = 40, a = 80, d = 200, s = 100, r = 500 }))
add("ORGAN", "Organ Scan", WT("ORGAN", 0, 100, 3000, { vol = 40, a = 5, d = 200, s = 100, r = 200 }))
add("ORGAN", "Combo Organ", VA({ o("square", 100), o("square", 50, 12), o("pulse25", 40, 19) },
  { vol = 38, a = 2, d = 100, s = 100, r = 50, cut = 70 }))
add("ORGAN", "Reed Organ", VA({ o("pulse25", 100), o("pulse25", 80, 0, 7) },
  { vol = 38, a = 40, d = 200, s = 100, r = 150, cut = 50 }))
add("ORGAN", "FM Organ", FM(1, { vol = 42, a = 2, d = 100, s = 100, r = 60 },
  { { ratio = 2, vol = 10, a = 0, d = 100, s = 100, r = 60 } }))
add("ORGAN", "Perc Organ", layers(ADD({ [1] = 100, [2] = 80, [3] = 60 }, { vol = 42, a = 2, d = 100, s = 100, r = 60 }),
  { [2] = ADD({ [3] = 100 }, { on = true, vol = 30, a = 0, d = 300, s = 0, r = 40 }) }))
add("ORGAN", "Calliope", ADD({ 100, 10, 5 }, { vol = 44, a = 30, d = 200, s = 100, r = 100, menv = 10, ma = 400, md = 100, ms = 100, mdest = "fine" }))

------------------------------------------------------------------ CHIP
add("CHIP", "Chip Square", VA({ o("square", 100) }, { vol = 40, a = 0, d = 200, s = 70, r = 40 }))
add("CHIP", "Chip Pulse", VA({ o("pulse12", 100) }, { vol = 40, a = 0, d = 200, s = 70, r = 40 }))
add("CHIP", "Chip Tri Bass", VA({ o("tri", 100) }, { vol = 60, a = 0, d = 200, s = 90, r = 30 }))
add("CHIP", "Chip Arp", VA({ o("pulse25", 100) }, { vol = 38, a = 0, d = 120, s = 30, r = 30 }))
add("CHIP", "Chip Lead 2", VA({ o("square", 100), o("pulse12", 50, 0, 6) }, { vol = 38, a = 0, d = 300, s = 70, r = 60, penv = 2, pd = 40 }))
add("CHIP", "Chip Blip", VA({ o("square", 100) }, { vol = 40, a = 0, d = 60, s = 0, r = 20, penv = 12, pd = 30 }))
add("CHIP", "Chip Bell", FM(2, { vol = 40, a = 0, d = 600, s = 0, r = 100, fmWave = "square" },
  { { ratio = 3, vol = 10, a = 0, d = 200, s = 0, r = 50 } }))
add("CHIP", "Chip Noise", VA({ o("noise", 100) }, { vol = 34, a = 0, d = 150, s = 0, r = 30 }))
add("CHIP", "Chip Wobble", WT("PWM", 0, 100, 400, { vol = 40, a = 0, d = 300, s = 80, r = 60 }))
add("CHIP", "Chip Brass", VA({ o("pulse25", 100), o("square", 60, -12) },
  { vol = 40, a = 20, d = 300, s = 80, r = 80, sweep = -1, sweepMs = 40 }))

------------------------------------------------------------------ FX
add("FX", "Laser", VA({ o("square", 100) }, { vol = 40, a = 0, d = 300, s = 0, r = 50, penv = 36, pd = 250 }))
add("FX", "Riser", VA({ o("saw", 100, 0, -10), o("saw", 100, 0, 10) },
  { vol = 38, a = 3000, d = 100, s = 100, r = 300, penv = -24, pa = 0, pd = 3500, cut = 10, fenv = 80, fa = 3500, fs = 100 }))
add("FX", "Noise Sweep", VA({ o("noise", 100) },
  { vol = 34, a = 800, d = 1500, s = 0, r = 600, cut = 15, res = 60, fenv = 70, fa = 1000, fd = 1500 }))
add("FX", "Zap", FM(1, { vol = 40, a = 0, d = 250, s = 0, r = 50, penv = 24, pd = 200 },
  { { ratio = 3, vol = 40, a = 0, d = 200, s = 0, r = 50 } }))
add("FX", "Wind", VA({ o("noise", 100) },
  { vol = 30, a = 1500, d = 2000, s = 70, r = 2000, cut = 35, res = 70, menv = 40, ma = 2000, md = 3000, ms = 20, mdest = "cut" }))
add("FX", "Alarm", VA({ o("square", 100), o("square", 80, 7) }, { vol = 34, a = 0, d = 100, s = 100, r = 50 }))
add("FX", "UFO", FM(1, { vol = 38, a = 200, d = 2000, s = 80, r = 800, menv = 60, ma = 1500, md = 1500, ms = 50, mdest = "fine" },
  { { ratio = 0.5, vol = 40, a = 300, d = 2000, s = 80, r = 800 } }))
add("FX", "Droplet", VA({ o("sine", 100) }, { vol = 44, a = 0, d = 120, s = 0, r = 30, penv = 24, pd = 60, transpose = 12 }))
add("FX", "Glitch", WT("DIGITAL", 0, 100, 200, { vol = 36, a = 0, d = 250, s = 0, r = 60 }))
add("FX", "Sci-Fi", FM(1.5, { vol = 38, a = 100, d = 1500, s = 60, r = 800, fmFb = 60 },
  { { ratio = 7, vol = 30, a = 600, d = 1500, s = 50, r = 800 } }))

------------------------------------------------------------------ DRUMS
-- Tuned for C-3 (key 36, the preview key and the kick key of the drum kits). Real drums are more than one sound: the
-- kicks have a beater click, the snares a two-tone shell + wires + stick, the clap a burst of short claps + a tail,
-- and the hats and the crash are six out-of-tune squares (as in the old drum machines) + noise.
local function noise(t) return VA({ o("noise", 100, 36) }, t) end
local function metal(n, t)
  return VA({ o("square", 70, 24), o("square", 70, 31, -20), o("square", 60, 34, 30), o("square", 60, 38, 10),
    o("square", 50, 41, 40), o("noise", n, 48) }, t)
end
local function click(t) t.on = true; t.ftype = "hp"; t.fon = true; return noise(t) end
add("DRUMS", "Kick", layers(VA({ o("sine", 100), o("tri", 12, 12) }, { vol = 64, a = 0, d = 320, s = 0, r = 30, transpose = -16,
    penv = 26, pd = 55, pa = 0, sweep = 14, sweepMs = 14 }),
  { [2] = click({ vol = 30, a = 0, d = 14, s = 0, r = 10, cut = 62 }) }))
add("DRUMS", "808 Kick", layers(VA({ o("sine", 100), o("tri", 14, 12) }, { vol = 60, a = 0, d = 1100, s = 0, r = 90,
    transpose = -17, penv = 14, pd = 70, sweep = 12, sweepMs = 18 }),
  { [2] = click({ vol = 12, a = 0, d = 9, s = 0, r = 10, cut = 55 }) }))
add("DRUMS", "Snare", layers(noise({ vol = 50, a = 0, d = 190, s = 0, r = 50, cut = 60, res = 12, ftype = "bp" }),
  { [2] = VA({ o("tri", 100), o("sine", 70, 9, 30) }, { on = true, vol = 50, a = 0, d = 110, s = 0, r = 30, transpose = 6, penv = 9, pd = 22 }),
    [3] = click({ vol = 40, a = 0, d = 30, s = 0, r = 20, cut = 78 }) }))
add("DRUMS", "Closed Hat", metal(70, { vol = 40, a = 0, d = 48, s = 0, r = 15, pan = 6 }))
add("DRUMS", "Open Hat", metal(70, { vol = 36, a = 0, d = 380, s = 0, r = 60, pan = 6 }))
add("DRUMS", "Clap", layers(noise({ vol = 50, a = 6, d = 210, s = 0, r = 60, cut = 63, res = 35, fon = true, ftype = "bp" }),
  { [2] = noise({ on = true, vol = 60, a = 0, d = 48, s = 0, r = 20, cut = 66, res = 30, fon = true, ftype = "bp" }) }))
add("DRUMS", "Tom", layers(VA({ o("sine", 100), o("tri", 25, 12) }, { vol = 58, a = 0, d = 420, s = 0, r = 60, transpose = -4,
    penv = 7, pd = 110, sweep = 9, sweepMs = 20 }),
  { [2] = noise({ on = true, vol = 24, a = 0, d = 45, s = 0, r = 20, cut = 60, fon = true, ftype = "bp" }) }))
add("DRUMS", "Rimshot", FM(1, { vol = 48, a = 0, d = 55, s = 0, r = 20, transpose = 33, sweep = 5, sweepMs = 8 },
  { { ratio = 3.5, vol = 40, a = 0, d = 30, s = 0, r = 20 }, { ratio = 1.5, vol = 20, a = 0, d = 50, s = 0, r = 20 } }))
add("DRUMS", "FM Perc", FM(1, { vol = 50, a = 0, d = 220, s = 0, r = 40, penv = 12, pd = 45, transpose = 12 },
  { { ratio = 1.5, vol = 50, a = 0, d = 80, s = 0, r = 40 }, { ratio = 5, vol = 20, a = 0, d = 25, s = 0, r = 20 } }))
add("DRUMS", "Crash", metal(100, { vol = 40, a = 1, d = 1900, s = 0, r = 700, transpose = 5 }))

assert(#list == 120, "factory presets: " .. #list)

------------------------------------------------------------------ the rack: filters, LFOs, matrix and effects
-- R(name, t) loads rack modules into a preset. t.fx = { {type, mix, p1, p2, p3, p4}, ... } (effect slots 1..6 in series),
-- t.lfo = { [k] = {wave, rate, sync=, delay=, fade=, mode=, phase=} }, t.mod = { {source, destination, amount}, ... }
-- (the matrix rows/columns are filled in order). Other fields (ftype, fmodel, drive, ktrack, cut, ...) are copied.
-- LFO rate 0..100: 30 = 0.37 Hz, 50 = 1.4 Hz, 65 = 3.9 Hz, 70 = 5.4 Hz (vibrato), 80 = 10 Hz
-- Delay TIME with SYNC on (p4 = 100): 17 = 1/16, 42 = 1/8, 50 = 1/4T, 58 = 1/8D, 67 = 1/4
local byName = {}
for _, p in ipairs(list) do byName[p.name] = p end

-- Dec 2026: the presets use the HALL reverb (Rings / Dattorro, much smoother tails) where they were written with
-- the old REVERB. An old spec { "reverb", mix, size, damp, width, pre } becomes { "hall", mix, time, damp, diffuse, mod }:
-- TIME matched to the old decay (size 85 -> 46, 95 -> 66), the level is the same (hall input gain 0.45).
function Presets.hallFromReverb(f)
  if f[1] ~= "reverb" then return f end
  local size = f[3] or 60
  return { "hall", f[2], math.max(0, math.min(100, math.floor((size - 62) * 2 + 0.5))), f[4] or 40, 58, 60 }
end

local function rack(p, t)
  local name = p.name or "layer"
  if t.fx then
    local a = Song.defaultAfx()
    for k, f in ipairs(t.fx) do
      f = Presets.hallFromReverb(f)
      local x = Song.newAfx(f[1])
      if f[2] then x.mix = f[2] end
      for j = 1, 4 do if f[j + 2] then x["p" .. j] = f[j + 2] end end
      a[k] = x
    end
    p.afx = a
    t.fx = nil
  end
  if t.lfo then
    local l = Song.defaultLfos()
    for k, s in pairs(t.lfo) do
      local o = Song.newLfo(s[1], s[2])
      o.on = true
      o.sync, o.delay, o.fade, o.mode, o.phase = s.sync or "off", s.delay or 0, s.fade or 0, s.mode or "retrig", s.phase or 0
      l[k] = o
    end
    p.lfos = l
    t.lfo = nil
  end
  if t.mod then
    local m = Song.defaultMatrix()
    local srcs, dsts = {}, {}
    for r = 1, Song.MX_SIZE do m.src[r], m.dst[r] = "none", "none" end
    local function slot(tbl, list, v)
      for i = 1, #tbl do if tbl[i] == v then return i end end
      assert(#tbl < Song.MX_SIZE, "matrix full in " .. name)
      tbl[#tbl + 1] = v
      list[#tbl] = v
      return #tbl
    end
    for _, rt in ipairs(t.mod) do
      local r = slot(srcs, m.src, rt[1])
      local c = slot(dsts, m.dst, rt[2])
      m.amt[r][c] = rt[3]
    end
    -- unused rows and columns keep useful defaults for editing
    local defS, defD = Song.MX_DEFAULT_SRC, Song.MX_DEFAULT_DST
    for r = 1, Song.MX_SIZE do
      if m.src[r] == "none" then for _, s in ipairs(defS) do local used = false
        for q = 1, Song.MX_SIZE do if m.src[q] == s then used = true end end
        if not used then m.src[r] = s; break end end end
      if m.dst[r] == "none" then for _, d in ipairs(defD) do local used = false
        for q = 1, Song.MX_SIZE do if m.dst[q] == d then used = true end end
        if not used then m.dst[r] = d; break end end end
    end
    p.mx = m
    t.mod = nil
  end
  for k, v in pairs(t) do p[k] = v end
  return p
end
local function R(name, t) return rack(assert(byName[name], name), t) end
local VIB = { "sine", 70, delay = 350, fade = 600 }          -- delayed vibrato

-- BASS
R("Sub Bass", { fx = { { "comp", 100, 40, 35, 10, 30 } } })
R("Saw Bass", { fmodel = "ladder", drive = 20, ktrack = 30, fx = { { "comp", 100, 40, 40, 10, 30 } } })
R("Acid 303", { vol = 40, fmodel = "ladder", drive = 45, res = 80, ktrack = 20, fx = { { "drive", 60, 35, 55, 0, 40 }, { "delay", 18, 58, 35, 40, 100 } } })
R("FM Bass", { fx = { { "eq", 100, 62, 45, 45, 30 }, { "comp", 100, 40, 40, 10, 30 } } })
R("Rubber Bass", { fon = true, fmodel = "ladder", cut = 55, fenv = 25, fd = 200, ktrack = 50, fx = { { "eq", 100, 65, 50, 40, 40 } } })
R("Reese", { fmodel = "svf24", lfo = { [1] = { "sine", 25 } }, mod = { { "lfo1", "cut", 12 } }, fx = { { "chorus", 35, 25, 40, 30, 80 }, { "comp", 100, 35, 40, 10, 30 } } })
R("Growl WT", { vol = 20, fmodel = "ms20", drive = 30, res = 30, lfo = { [1] = { "sine", 50, sync = "1/8" } },
  mod = { { "lfo1", "wtpos", 45 }, { "lfo1", "cut", 20 } }, fx = { { "drive", 40, 30, 50, 0, 45 } } })
R("Square Sub", { fmodel = "ladder", ktrack = 40 })
R("Pluck Bass", { fmodel = "ladder", ktrack = 50, fx = { { "comp", 100, 35, 40, 10, 25 } } })
R("Wobble", { vol = 42, fmodel = "ladder", res = 60, drive = 35, cut = 30, menv = 0, lfo = { [1] = { "tri", 50, sync = "1/8" } },
  mod = { { "lfo1", "cut", 45 } }, fx = { { "drive", 45, 30, 45, 0, 60 }, { "comp", 100, 40, 40, 10, 30 } } })

-- LEAD
R("Saw Lead", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 14 } }, fx = { { "chorus", 30, 30, 35, 30, 80 }, { "delay", 22, 58, 40, 50, 100 } } })
R("Square Lead", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 12 } }, fx = { { "delay", 25, 58, 35, 45, 100 } } })
R("Sync Lead", { vol = 34, drive = 25, fmodel = "ms20", lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 12 }, { "vel", "wtpos", 30 } },
  fx = { { "delay", 20, 42, 35, 45, 100 }, { "reverb", 15, 50, 40, 80, 0 } } })
R("FM Lead", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 12 } }, fx = { { "delay", 22, 58, 40, 45, 100 }, { "reverb", 18, 50, 40, 80, 0 } } })
R("Vocal Lead", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 14 } }, fx = { { "chorus", 30, 25, 35, 30, 80 }, { "reverb", 25, 60, 40, 80, 10 } } })
R("Flute", { penv = 0, lfo = { [1] = { "sine", 68, delay = 250, fade = 500 }, [2] = { "smooth", 55 } },
  mod = { { "lfo1", "fine", 12 }, { "lfo2", "level", 6 } }, fx = { { "reverb", 28, 55, 45, 80, 10 } } })
R("Pulse Lead", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 12 } }, fx = { { "phaser", 35, 30, 60, 40, 40 }, { "delay", 20, 58, 40, 45, 100 } } })
R("Screamer", { vol = 12, fmodel = "ms20", drive = 55, res = 55, lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 16 } },
  fx = { { "drive", 55, 45, 50, 0, 55 }, { "delay", 20, 42, 35, 40, 100 } } })
R("Mono Glide", { fmodel = "ladder", drive = 20, lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 12 } }, fx = { { "delay", 22, 58, 40, 40, 100 } } })
R("Whistle", { penv = 0, lfo = { [1] = { "sine", 70, delay = 200, fade = 400 } }, mod = { { "lfo1", "fine", 18 } }, fx = { { "reverb", 30, 55, 40, 80, 10 } } })

-- PAD
R("Warm Pad", { fmodel = "svf24", lfo = { [1] = { "sine", 22 }, [2] = { "tri", 15, phase = 25 } },
  mod = { { "lfo1", "cut", 10 }, { "lfo2", "pan", 30 } }, fx = { { "chorus", 40, 25, 45, 35, 90 }, { "reverb", 35, 70, 40, 90, 10 } } })
R("Glass Pad", { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "wtpos", 15 } }, fx = { { "chorus", 30, 20, 35, 30, 90 }, { "reverb", 40, 75, 30, 90, 10 } } })
R("Choir", { lfo = { [1] = { "sine", 62, delay = 400, fade = 800 } }, mod = { { "lfo1", "fine", 8 } }, fx = { { "chorus", 45, 20, 45, 35, 90 }, { "reverb", 40, 75, 40, 90, 15 } } })
R("Additive Pad", { fon = true, fmodel = "svf24", lfo = { [1] = { "tri", 18 } }, mod = { { "lfo1", "pan", 40 }, { "lfo1", "cut", 8 } },
  fx = { { "chorus", 35, 20, 40, 30, 90 }, { "reverb", 38, 70, 40, 90, 10 } } })
R("FM Pad", { fx = { { "chorus", 40, 25, 40, 30, 90 }, { "reverb", 35, 70, 40, 90, 10 } } })
R("Dark Pad", { fmodel = "ladder", lfo = { [1] = { "sine", 15 } }, mod = { { "lfo1", "cut", 15 } }, fx = { { "chorus", 30, 20, 40, 30, 90 }, { "reverb", 40, 75, 50, 90, 10 } } })
R("Shimmer", { lfo = { [1] = { "sine", 25 } }, mod = { { "lfo1", "pan", 35 } }, fx = { { "delay", 25, 67, 50, 60, 100 }, { "reverb", 45, 85, 30, 100, 20 } } })
R("Sweep Pad", { fmodel = "svf24", lfo = { [1] = { "tri", 12 } }, mod = { { "lfo1", "cut", 20 } }, fx = { { "phaser", 30, 15, 60, 35, 50 }, { "reverb", 35, 70, 40, 90, 10 } } })
R("Formant Pad", { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "pan", 30 } }, fx = { { "phaser", 30, 15, 50, 30, 40 }, { "reverb", 38, 70, 40, 90, 10 } } })
R("Digital Pad", { lfo = { [1] = { "tri", 30, sync = "2/1" } }, mod = { { "lfo1", "wtpos", 20 } }, fx = { { "chorus", 30, 25, 40, 30, 80 }, { "reverb", 35, 65, 40, 90, 10 } } })

-- KEYS
R("E.Piano", { fx = { { "trem", 100, 50, 25, 100, 0 }, { "chorus", 25, 30, 30, 25, 80 }, { "reverb", 20, 50, 40, 80, 5 } } })
R("FM Keys", { fx = { { "chorus", 30, 30, 35, 30, 80 }, { "reverb", 20, 50, 40, 80, 5 } } })
R("Clav", { fmodel = "ms20", ktrack = 30, mod = { { "vel", "cut", 25 } }, fx = { { "phaser", 25, 40, 50, 30, 30 } } })
R("Digital Piano", { fmodel = "svf24", ktrack = 50, mod = { { "vel", "cut", 30 } }, fx = { { "chorus", 20, 30, 30, 25, 80 }, { "reverb", 22, 55, 40, 80, 5 } } })
R("Wurly", { vol = 36, mod = { { "vel", "level", 20 } }, fx = { { "trem", 100, 55, 30, 0, 0 }, { "drive", 30, 20, 50, 0, 60 }, { "reverb", 18, 45, 40, 80, 5 } } })
R("Harpsichord", { ktrack = 40, fx = { { "eq", 100, 45, 50, 60, 60 }, { "reverb", 22, 50, 40, 80, 5 } } })
R("Toy Piano", { fx = { { "delay", 18, 42, 40, 50, 100 }, { "reverb", 20, 45, 40, 80, 5 } } })
R("Soft Keys", { fmodel = "svf24", ktrack = 40, mod = { { "vel", "cut", 20 } }, fx = { { "chorus", 30, 25, 35, 30, 80 }, { "reverb", 28, 60, 45, 85, 5 } } })
R("Vibes", { fx = { { "trem", 100, 50, 35, 40, 0 }, { "reverb", 30, 60, 40, 85, 5 } } })
R("Stage Piano", { fmodel = "svf24", ktrack = 50, mod = { { "vel", "cut", 30 } }, fx = { { "eq", 100, 55, 48, 58, 50 }, { "reverb", 22, 55, 40, 80, 5 } } })

-- BELL
R("Tubular Bell", { fx = { { "reverb", 35, 75, 40, 90, 10 } } })
R("Glockenspiel", { fx = { { "delay", 15, 42, 45, 50, 100 }, { "reverb", 30, 60, 30, 85, 5 } } })
R("Crystal", { fx = { { "delay", 22, 58, 45, 55, 100 }, { "reverb", 35, 70, 30, 90, 10 } } })
R("Gamelan", { fx = { { "chorus", 25, 20, 30, 25, 80 }, { "reverb", 35, 70, 40, 90, 10 } } })
R("Music Box", { lfo = { [1] = { "sine", 55 } }, mod = { { "lfo1", "fine", 5 } }, fx = { { "reverb", 35, 65, 30, 90, 5 } } })
R("Chimes", { lfo = { [1] = { "sine", 22 } }, mod = { { "lfo1", "pan", 40 } }, fx = { { "reverb", 40, 80, 30, 90, 10 } } })
R("Marimba", { fx = { { "eq", 100, 58, 50, 45, 50 }, { "reverb", 20, 45, 40, 80, 5 } } })
R("Kalimba", { fx = { { "delay", 18, 58, 40, 50, 100 }, { "reverb", 22, 50, 40, 80, 5 } } })
R("Bell Pad", { lfo = { [1] = { "sine", 20 } }, mod = { { "lfo1", "wtpos", 15 } }, fx = { { "chorus", 30, 20, 40, 30, 90 }, { "reverb", 40, 75, 40, 90, 10 } } })
R("Church Bell", { fx = { { "reverb", 45, 90, 50, 100, 15 } } })

-- BRASS
R("Synth Brass", { fmodel = "ladder", lfo = { [1] = { "sine", 68, delay = 400, fade = 600 } }, mod = { { "lfo1", "fine", 8 }, { "vel", "cut", 20 } },
  fx = { { "chorus", 30, 25, 35, 30, 80 }, { "reverb", 22, 55, 40, 80, 5 } } })
R("FM Brass", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 8 } }, fx = { { "reverb", 22, 55, 40, 80, 5 } } })
R("Trumpet", { penv = 0, lfo = { [1] = { "sine", 70, delay = 300, fade = 500 } }, mod = { { "lfo1", "fine", 14 }, { "vel", "wtpos", 20 } },
  fx = { { "reverb", 25, 55, 40, 80, 10 } } })
R("Horn Section", { fmodel = "svf24", lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 8 } }, fx = { { "chorus", 35, 25, 40, 30, 90 }, { "reverb", 28, 60, 40, 85, 10 } } })
R("Brass Stab", { vol = 38, fmodel = "ladder", drive = 15, fx = { { "comp", 100, 25, 40, 10, 30 }, { "reverb", 22, 50, 40, 80, 5 } } })
R("Soft Horn", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 8 } }, fx = { { "reverb", 30, 65, 50, 85, 10 } } })
R("Tuba", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 6 } }, fx = { { "eq", 100, 62, 50, 40, 40 }, { "reverb", 18, 50, 50, 80, 5 } } })
R("Fanfare", { fmodel = "svf24", fx = { { "chorus", 25, 25, 35, 30, 80 }, { "reverb", 25, 55, 40, 85, 5 } } })
R("Poly Brass", { fmodel = "ladder", fx = { { "chorus", 35, 25, 40, 30, 90 }, { "reverb", 28, 60, 40, 85, 10 } } })
R("Bright Brass", { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 8 } }, fx = { { "comp", 100, 30, 35, 15, 30 }, { "reverb", 22, 55, 40, 80, 5 } } })

-- STRINGS
R("Strings", { fmodel = "svf24", lfo = { [1] = { "sine", 62, delay = 300, fade = 800 } }, mod = { { "lfo1", "fine", 8 } },
  fx = { { "chorus", 40, 25, 40, 35, 90 }, { "reverb", 35, 70, 40, 90, 10 } } })
R("Violin", { penv = 0, lfo = { [1] = { "sine", 70, delay = 250, fade = 500 } }, mod = { { "lfo1", "fine", 18 } }, fx = { { "reverb", 30, 65, 40, 85, 10 } } })
R("Cello", { fmodel = "svf24", lfo = { [1] = { "sine", 68, delay = 300, fade = 600 } }, mod = { { "lfo1", "fine", 14 } }, fx = { { "reverb", 30, 65, 45, 85, 10 } } })
R("Pizzicato", { ktrack = 50, fx = { { "reverb", 28, 60, 40, 85, 5 } } })
R("Orchestra", { lfo = { [1] = { "sine", 62, delay = 300, fade = 800 } }, mod = { { "lfo1", "fine", 6 } }, fx = { { "chorus", 30, 20, 40, 30, 90 }, { "reverb", 40, 80, 45, 90, 15 } } })
R("Solina", { menv = 0, fx = { { "chorus", 60, 35, 60, 40, 100 }, { "phaser", 25, 15, 50, 20, 30 }, { "reverb", 30, 65, 40, 90, 10 } } })
R("FM Strings", { lfo = { [1] = { "sine", 62, delay = 300, fade = 800 } }, mod = { { "lfo1", "fine", 8 } }, fx = { { "chorus", 35, 25, 40, 30, 90 }, { "reverb", 35, 70, 40, 90, 10 } } })
R("Harp", { fx = { { "reverb", 32, 65, 40, 85, 5 } } })
R("Slow Strings", { vol = 32, fmodel = "svf24", lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "cut", 8 } }, fx = { { "chorus", 40, 20, 45, 35, 90 }, { "reverb", 40, 80, 45, 90, 15 } } })
R("Tremolo Str", { vol = 28, d = 800, s = 90, lfo = { [1] = { "tri", 74 } }, mod = { { "lfo1", "level", -45 } }, fx = { { "chorus", 30, 25, 40, 30, 90 }, { "reverb", 32, 70, 40, 90, 10 } } })

-- PLUCK
R("Saw Pluck", { fmodel = "ladder", ktrack = 40, mod = { { "vel", "cut", 25 } }, fx = { { "delay", 25, 58, 45, 40, 100 }, { "reverb", 18, 50, 40, 80, 5 } } })
R("FM Pluck", { fx = { { "delay", 20, 58, 40, 45, 100 }, { "reverb", 18, 50, 40, 80, 5 } } })
R("Guitar", { fmodel = "svf24", ktrack = 40, fx = { { "chorus", 25, 30, 30, 25, 80 }, { "reverb", 22, 55, 40, 80, 5 } } })
R("Koto", { fx = { { "reverb", 28, 60, 40, 85, 5 } } })
R("Harp Pluck", { fx = { { "delay", 20, 58, 40, 50, 100 }, { "reverb", 25, 60, 40, 85, 5 } } })
R("Square Pluck", { fmodel = "ladder", ktrack = 40, fx = { { "delay", 25, 42, 40, 45, 100 } } })
R("Banjo", { fx = { { "eq", 100, 45, 55, 58, 65 }, { "reverb", 15, 45, 40, 80, 5 } } })
R("Sitar", { penv = 0, lfo = { [1] = { "sine", 30 } }, mod = { { "lfo1", "wtpos", 10 } }, fx = { { "phaser", 20, 20, 40, 30, 30 }, { "reverb", 28, 65, 40, 85, 10 } } })
R("Dulcimer", { fx = { { "chorus", 20, 30, 30, 25, 80 }, { "reverb", 28, 60, 40, 85, 5 } } })
R("Pluck Echo", { fmodel = "ladder", fx = { { "delay", 40, 58, 55, 45, 100 }, { "reverb", 20, 55, 40, 85, 5 } } })

-- ORGAN (the rotary speaker is a tremolo / auto-pan plus a little chorus)
R("Drawbar 888", { fx = { { "trem", 100, 64, 18, 80, 0 }, { "chorus", 25, 55, 25, 20, 80 }, { "reverb", 15, 50, 40, 80, 5 } } })
R("Full Organ", { fx = { { "trem", 100, 64, 15, 80, 0 }, { "reverb", 25, 65, 40, 85, 10 } } })
R("Jazz Organ", { fx = { { "drive", 35, 25, 55, 0, 60 }, { "trem", 100, 64, 22, 80, 0 }, { "reverb", 15, 50, 40, 80, 5 } } })
R("Church Organ", { fx = { { "reverb", 45, 90, 45, 100, 15 } } })
R("Organ Scan", { fx = { { "phaser", 30, 20, 50, 30, 40 }, { "reverb", 20, 55, 40, 85, 5 } } })
R("Combo Organ", { fx = { { "trem", 100, 66, 25, 50, 0 }, { "reverb", 20, 50, 40, 80, 5 } } })
R("Reed Organ", { vol = 28, fx = { { "chorus", 35, 25, 35, 30, 80 }, { "reverb", 22, 55, 40, 80, 5 } } })
R("FM Organ", { fx = { { "trem", 100, 64, 18, 80, 0 }, { "reverb", 18, 50, 40, 80, 5 } } })
R("Perc Organ", { fx = { { "trem", 100, 64, 18, 80, 0 }, { "drive", 25, 20, 55, 0, 60 }, { "reverb", 15, 50, 40, 80, 5 } } })
R("Calliope", { menv = 0, lfo = { [1] = { "sine", 72 } }, mod = { { "lfo1", "fine", 14 } }, fx = { { "reverb", 25, 60, 40, 85, 5 } } })

-- CHIP (mostly dry, as the old sound chips)
R("Chip Square", { lfo = { [1] = { "tri", 72, delay = 400, fade = 200 } }, mod = { { "lfo1", "fine", 15 } } })
R("Chip Pulse", { lfo = { [1] = { "tri", 72, delay = 400, fade = 200 } }, mod = { { "lfo1", "fine", 15 } } })
R("Chip Tri Bass", { fx = { { "crush", 100, 55, 0 } } })
R("Chip Arp", { fx = { { "delay", 20, 42, 40, 50, 100 } } })
R("Chip Lead 2", { penv = 0, lfo = { [1] = { "tri", 72, delay = 300, fade = 200 } }, mod = { { "lfo1", "fine", 18 } }, fx = { { "delay", 18, 58, 40, 45, 100 } } })
R("Chip Blip", { fx = { { "crush", 100, 50, 15 } } })
R("Chip Bell", { fx = { { "crush", 100, 45, 10 }, { "delay", 18, 42, 40, 45, 100 } } })
R("Chip Noise", { fx = { { "crush", 100, 60, 30 } } })
R("Chip Wobble", { lfo = { [1] = { "tri", 50, sync = "1/8" } }, mod = { { "lfo1", "wtpos", 40 } } })
R("Chip Brass", { fx = { { "crush", 100, 50, 10 } } })

-- FX
R("Laser", { fx = { { "delay", 30, 42, 45, 50, 100 } } })
R("Riser", { fx = { { "phaser", 35, 20, 70, 45, 60 }, { "reverb", 35, 80, 40, 100, 10 } } })
R("Noise Sweep", { lfo = { [1] = { "sine", 30 } }, mod = { { "lfo1", "pan", 60 } }, fx = { { "reverb", 40, 80, 40, 100, 10 } } })
R("Zap", { fx = { { "delay", 25, 42, 45, 50, 100 } } })
R("Wind", { menv = 0, lfo = { [1] = { "smooth", 35 }, [2] = { "smooth", 28 } }, mod = { { "lfo1", "cut", 35 }, { "lfo2", "pan", 60 } },
  fx = { { "reverb", 40, 85, 40, 100, 10 } } })
R("Alarm", { lfo = { [1] = { "square", 55 } }, mod = { { "lfo1", "pitch", 25 } } })
R("UFO", { menv = 0, lfo = { [1] = { "sine", 62 }, [2] = { "sine", 20 } }, mod = { { "lfo1", "pitch", 20 }, { "lfo2", "pan", 60 } },
  fx = { { "reverb", 35, 75, 40, 100, 10 } } })
R("Droplet", { fx = { { "delay", 30, 58, 50, 55, 100 }, { "reverb", 25, 65, 40, 90, 5 } } })
R("Glitch", { lfo = { [1] = { "sh", 50, sync = "1/16" } }, mod = { { "lfo1", "pitch", 20 } }, fx = { { "crush", 70, 55, 40 } } })
R("Sci-Fi", { fx = { { "ring", 45, 45, 0, 0 }, { "reverb", 35, 75, 40, 100, 10 } } })

-- DRUMS
R("Kick", { fx = { { "drive", 30, 25, 50, 0, 60 }, { "comp", 100, 35, 45, 8, 25 } } })
R("808 Kick", { fx = { { "drive", 45, 30, 42, 0, 60 } } })
R("Snare", { mod = { { "vel", "cut", 10 }, { "rand", "fine", 12 } }, fx = { { "eq", 100, 52, 48, 60, 45 }, { "reverb", 16, 45, 40, 80, 0 } } })
R("Closed Hat", { fon = true, ftype = "hp", fmodel = "svf24", cut = 84, res = 8, mod = { { "rand", "cut", 4 }, { "vel", "ampD", 15 } } })
R("Open Hat", { fon = true, ftype = "hp", fmodel = "svf24", cut = 82, res = 8, mod = { { "rand", "cut", 3 } } })
R("Clap", { fx = { { "reverb", 22, 45, 40, 90, 0 } } })
-- the claps before the tail: a falling saw LFO, fast at first
rack(byName["Clap"].layers[2], { lfo = { [1] = { "ramp", 100 } }, mod = { { "lfo1", "level", 95 }, { "aenv", "lfo1rate", 38 } } })
R("Tom", { mod = { { "vel", "pitch", 4 } }, fx = { { "reverb", 18, 45, 40, 80, 0 } } })
R("Rimshot", { fx = { { "eq", 100, 40, 58, 55, 70 }, { "reverb", 12, 40, 40, 80, 0 } } })
R("FM Perc", { mod = { { "rand", "fine", 20 } }, fx = { { "reverb", 15, 45, 40, 80, 0 } } })
R("Crash", { fon = true, ftype = "hp", fmodel = "svf24", cut = 72, res = 5, fx = { { "reverb", 25, 65, 30, 95, 0 } } })

------------------------------------------------------------------ builders for the preset sets in other files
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
-- rack.gain = make-up gain in dB (an EQ lifting all three bands, at most +12; first in the chain, or after a compressor)
local function P(cat, name, snd, rk, ls)
  add(cat, name, snd)
  if rk and rk.gain then
    local g = math.floor(50 + math.min(12, rk.gain) * 100 / 24 + 0.5)
    table.insert(rk.fx, (rk.fx[1] and rk.fx[1][1] == "comp") and 2 or 1, { "eq", 100, g, g, g, 50 })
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

-- amp envelope fields in one call: E(a, d, s, r, { other fields })
local function E(a, d, s, r, t)
  t = t or {}
  t.a, t.d, t.s, t.r = a, d, s, r
  return t
end
local B = { add = add, o = o, VA = VA, WT = WT, ADD = ADD, FM = FM, layers = layers, rack = rack, parts = parts,
  FMX = FMX, P = P, E = E, noise = noise, metal = metal }
-- 120 ambient pads, textures and soundscapes
require("presets_ambient")(B)
-- 120 synthwave basses, leads, pads, arps, keys and drums
require("presets_synthwave")(B)
-- 256 multi-layer presets (2..16 layers: stacks, key splits, velocity layers, drum kits)
require("presets_layered")(B)
-- 16 MORPH presets: the VA oscillators morphed one into the next (Song.MORPH_MODES)
local function MORPH(oscs, mode, ms, t)
  t.osc = "morph"
  local full = {}
  for j = 1, Song.NUM_VA do full[j] = oscs[j] or { on = false, wave = "saw", level = 100, coarse = 0, fine = 0 } end
  t.oscs, t.morphMode, t.morphMs, t.morphPos = full, mode, ms, t.morphPos or 0
  return t
end
local function M(name, snd, rk) add("MORPH", name, snd); if rk then rack(list[#list], rk) end end
M("Morph Bass", MORPH({ o("saw", 100), o("square", 90, -12), o("pulse25", 80) }, "forward", 450,
  { vol = 52, a = 1, d = 350, s = 70, r = 80, cut = 42, res = 30, fenv = 35, fd = 260, fs = 10 }),
  { fmodel = "ladder", drive = 15, fx = { { "comp", 100, 40, 40, 10, 30 } } })
M("Shape Lead", MORPH({ o("saw", 100), o("square", 90), o("pulse25", 85), o("pulse12", 80) }, "loop", 1400,
  { vol = 48, a = 5, d = 300, s = 85, r = 160, cut = 70, res = 20, detune = 6 }),
  { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 10 } }, fx = { { "delay", 22, 55, 35, 40, 100 } } })
M("Glass Morph", MORPH({ o("sine", 100), o("tri", 80), o("sine", 70, 12), o("tri", 60, 19) }, "pingpong", 6000,
  { vol = 46, a = 600, d = 900, s = 85, r = 1500, cut = 75 }),
  { fx = { { "chorus", 35, 40, 50, 30, 50 }, { "reverb", 40, 85, 40 } } })
M("Wobble Morph", MORPH({ o("saw", 100), o("square", 100, -12), o("tri", 90, -12) }, "loop", 260,
  { vol = 50, a = 1, d = 200, s = 90, r = 90, cut = 48, res = 40 }),
  { fmodel = "ladder", drive = 25, fx = { { "comp", 100, 40, 40, 10, 30 } } })
M("Vowel Sweep", MORPH({ o("tri", 100), o("saw", 85), o("pulse12", 75), o("square", 80) }, "pingpong", 3000,
  { vol = 46, a = 80, d = 500, s = 80, r = 400, cut = 60, res = 45 }),
  { ftype = "bp", fx = { { "chorus", 30, 40, 50, 30, 50 } } })
M("Octave Climb", MORPH({ o("sine", 100), o("sine", 90, 12), o("sine", 80, 24), o("sine", 70, 36) }, "forward", 2000,
  { vol = 50, a = 2, d = 1200, s = 50, r = 900 }),
  { fx = { { "delay", 25, 60, 40, 45, 100 }, { "reverb", 30, 80, 40 } } })
M("Falling Star", MORPH({ o("sine", 100), o("tri", 90, 12), o("sine", 80, 24), o("tri", 70, 36) }, "backward", 1500,
  { vol = 48, a = 2, d = 1600, s = 30, r = 1400 }),
  { fx = { { "delay", 30, 62, 45, 45, 100 }, { "reverb", 35, 85, 40 } } })
M("Morph Keys", MORPH({ o("tri", 100), o("sine", 100), o("sine", 40, 12) }, "forward", 350,
  { vol = 54, a = 2, d = 900, s = 40, r = 400, cut = 80 }),
  { fx = { { "chorus", 25, 40, 50, 30, 50 } } })
M("Pulse Walk", MORPH({ o("square", 100), o("pulse25", 100), o("pulse12", 100) }, "pingpong", 900,
  { vol = 46, a = 5, d = 400, s = 80, r = 250, cut = 72, res = 15 }),
  { fx = { { "chorus", 30, 40, 50, 30, 50 } } })
M("Breath Morph", MORPH({ o("noise", 35), o("sine", 100), o("tri", 70) }, "forward", 600,
  { vol = 50, a = 40, d = 400, s = 80, r = 300, cut = 65, res = 10 }),
  { lfo = { [1] = VIB }, mod = { { "lfo1", "fine", 8 } }, fx = { { "reverb", 25, 70, 40 } } })
M("Morph Arp", MORPH({ o("square", 100), o("square", 100, 4), o("square", 100, 7), o("square", 100, 12) }, "loop", 240,
  { vol = 40, a = 1, d = 300, s = 70, r = 120, cut = 80 }),
  { fx = { { "delay", 20, 50, 35, 40, 100 } } })
M("Fifth Shifter", MORPH({ o("saw", 100), o("saw", 90, 7), o("saw", 85, 12), o("saw", 80, 19) }, "loop", 2400,
  { vol = 44, a = 300, d = 800, s = 85, r = 900, cut = 55, res = 20, detune = 8 }),
  { fx = { { "chorus", 35, 40, 50, 30, 50 }, { "reverb", 30, 80, 40 } } })
M("LFO Morph Pad", MORPH({ o("saw", 100), o("square", 90), o("tri", 100), o("sine", 100) }, "hold", 2000,
  { vol = 46, a = 500, d = 800, s = 90, r = 1200, cut = 62, res = 15 }),
  { lfo = { [1] = { "tri", 25 } }, mod = { { "lfo1", "wtpos", 70 } }, fx = { { "chorus", 30, 40, 50, 30, 50 }, { "reverb", 35, 85, 40 } } })
M("Velo Morph Keys", MORPH({ o("sine", 100), o("tri", 90), o("saw", 75) }, "hold", 2000,
  { vol = 52, a = 2, d = 1000, s = 45, r = 450, cut = 78 }),
  { mod = { { "vel", "wtpos", 100 } }, fx = { { "chorus", 20, 40, 50, 30, 50 } } })
M("Env Morph Pluck", MORPH({ o("sine", 100), o("tri", 90), o("square", 80), o("saw", 100) }, "hold", 2000,
  { vol = 52, a = 1, d = 500, s = 25, r = 300, cut = 75, menv = 100, mdest = "wtpos", ma = 0, md = 450, ms = 0, mr = 300 }),
  { fx = { { "delay", 18, 55, 35, 40, 100 } } })
M("Drone Shifter", MORPH({ o("sine", 100), o("tri", 90), o("saw", 70), o("square", 65), o("pulse25", 60), o("pulse12", 55) }, "loopback", 12000,
  { vol = 42, a = 1500, d = 1000, s = 90, r = 2500, cut = 55, res = 20, detune = 10 }),
  { fx = { { "chorus", 40, 40, 50, 30, 50 }, { "reverb", 45, 90, 40 } } })

assert(#list == 632, "factory presets: " .. #list)
do
  local seen = {}
  for _, p in ipairs(list) do assert(not seen[p.name], "duplicate preset " .. p.name); seen[p.name] = true end
end

------------------------------------------------------------------ the finishing pass
-- velocity response, small movements and even loudness for every factory preset (presets_polish.lua)
require("presets_polish")(list)

------------------------------------------------------------------ developer overrides
-- presets_dev.lua (written in developer mode) replaces factory presets by name with edited instruments:
-- return { ["Name"] = "<Song.serializeInstrument text>", ... }
Presets.original = {}
local function overrideFrom(i, text)
  local fn = (loadstring or load)("return " .. text)
  local ok, t = pcall(fn)
  if not ok or type(t) ~= "table" then return false end
  local it = Song.readInstrument(t)
  local p = {}
  for k, v in pairs(it) do p[k] = v end
  Presets.original[i] = Presets.original[i] or list[i]
  p.cat, p.name, p.dev = list[i].cat, list[i].name, true
  list[i] = p
  return true
end
do
  local ok, dev = pcall(require, "presets_dev")
  if ok and type(dev) == "table" then
    for name, text in pairs(dev) do
      for i, p in ipairs(list) do if p.name == name then overrideFrom(i, text) end end
    end
  end
end

-- write all overrides (name -> text) to gamedata/presets_dev.lua (developer mode only)
local function writeOverrides(over)
  local A = package.loaded["app"]
  local names = {}
  for n in pairs(over) do names[#names + 1] = n end
  table.sort(names)
  local o = { "-- presets_dev.lua : factory presets edited in developer mode (DRACONSYNTH_DEV=1); they replace the\n",
    "-- definitions in presets*.lua by name. Written by DraconSynth - edit in the app, not by hand.\nreturn {\n" }
  for _, n in ipairs(names) do o[#o + 1] = string.format("  [%q] = %q,\n", n, over[n]) end
  o[#o + 1] = "}\n"
  package.loaded["presets_dev"] = over
  return A and A.devWrite and A.devWrite("presets_dev.lua", table.concat(o)) or false
end
local function currentOverrides()
  local ok, dev = pcall(require, "presets_dev")
  local t = {}
  if ok and type(dev) == "table" then for k, v in pairs(dev) do t[k] = v end end
  return t
end

-- save instrument `it` over factory preset i (developer mode)
function Presets.devSave(it, i)
  local p = list[i]
  if not p then return false end
  local over = currentOverrides()
  local c = Song.copyInstrument(it)
  c.name = p.name:sub(1, 24)
  over[(Presets.original[i] or p).name] = Song.serializeInstrument(c)
  if not writeOverrides(over) then return false end
  return overrideFrom(i, over[(Presets.original[i] or p).name])
end

-- back to the definition in presets*.lua
function Presets.devRevert(i)
  local orig = Presets.original[i]
  if not orig then return false end
  local over = currentOverrides()
  over[orig.name] = nil
  if not writeOverrides(over) then return false end
  list[i] = orig
  Presets.original[i] = nil
  return true
end

-- category -> list of preset indexes
Presets.byCat = {}
for i, p in ipairs(list) do
  Presets.byCat[p.cat] = Presets.byCat[p.cat] or {}
  table.insert(Presets.byCat[p.cat], i)
end

local META = { cat = true, layers = true }

-- turn instrument `it` into factory preset i (layers 2..16 replaced)
function Presets.apply(it, i)
  local p = list[i]
  if not p then return false end
  local fresh = Song.newInstrument("square", p.name)
  for k in pairs(it) do it[k] = nil end
  for k, v in pairs(fresh) do it[k] = v end
  for k, v in pairs(p) do if not META[k] then it[k] = Song.copyValue(v) end end
  it.name = p.name:sub(1, 16)
  if p.layers then
    it.layers = {}
    local base = Song.newInstrument("square")
    for k, ly in pairs(p.layers) do
      local l = Song.newLayer(base)
      l.on = true
      for f, v in pairs(ly) do l[f] = Song.copyValue(v) end
      it.layers[k] = l
    end
  end
  return true
end

-- a fresh instrument made from factory preset i
function Presets.make(i)
  local it = Song.newInstrument("square")
  Presets.apply(it, i)
  return it
end

function Presets.find(name)
  for i, p in ipairs(list) do if p.name == name then return i end end
end

------------------------------------------------------------------ user presets (kept in the song)

-- store a copy of instrument `it` in the song's user presets (same name replaces)
function Presets.saveUser(song, it)
  song.presets = song.presets or {}
  local c = Song.copyInstrument(it)
  for i, p in ipairs(song.presets) do
    if p.name == c.name then song.presets[i] = c; return i end
  end
  if #song.presets >= 256 then return nil end
  song.presets[#song.presets + 1] = c
  return #song.presets
end

function Presets.loadUser(song, it, i)
  local p = song.presets and song.presets[i]
  if not p then return false end
  local c = Song.copyInstrument(p)
  for k in pairs(it) do it[k] = nil end
  for k, v in pairs(c) do it[k] = v end
  return true
end

function Presets.deleteUser(song, i)
  if song.presets and song.presets[i] then table.remove(song.presets, i); return true end
  return false
end

-- copy the user presets of another song into this one; returns how many were added
function Presets.importUser(song, other)
  local n = 0
  for _, p in ipairs(other.presets or {}) do
    if Presets.saveUser(song, p) then n = n + 1 end
  end
  return n
end

-- keep Synth reachable for callers that only require presets
Presets.Synth = Synth

return Presets
