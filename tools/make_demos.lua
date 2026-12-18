-- tools/make_demos.lua : writes the 12 demo songs into gamedata/demos/ (each one plays at least 6 minutes).
--   luajit tools/make_demos.lua [outdir]
-- Every song is composed here from a short description: key, scale, chord progressions for its sections,
-- instruments (factory presets and the song's own user presets), and styles for drums, bass, arpeggio and
-- melody. Melodies are built from motifs that repeat and answer each other, so they are easy to remember.
-- The result is checked: rendered once through the engine, levels set so nothing clips, length >= 6:00.
package.path = "gamedata/?.lua;" .. package.path
local Song = require("song")
local Presets = require("presets")
local Engine = require("engine")

local OUT = arg[1] or "gamedata/demos"
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local OFF = Song.NOTE_OFF
local MIN_SECONDS = 365

------------------------------------------------------------------ music helpers

local SCALES = {
  major = { 0, 2, 4, 5, 7, 9, 11 },
  minor = { 0, 2, 3, 5, 7, 8, 10 },
  dorian = { 0, 2, 3, 5, 7, 9, 10 },
  mixolydian = { 0, 2, 4, 5, 7, 9, 10 },
  harmonic = { 0, 2, 3, 5, 7, 8, 11 },
}

local function rng(seed)
  local x = seed % 2147483648
  return function(a, b)
    x = (x * 1103515245 + 12345) % 2147483648
    local f = x / 2147483648
    if a then return a + floor(f * (b - a + 1)) end
    return f
  end
end

-- note of scale step `st` (0 = tonic, 7 = tonic an octave up) in octave `oct`
local function stepNote(song, st, oct)
  local sc = SCALES[song.scale]
  local o = floor(st / 7)
  local i = st % 7
  return song.tonic + 12 * (oct + o) + sc[i + 1]
end

local function snapTo(n, allowed, tonic)
  if not allowed then return n end
  local best, bd = n, 99
  for d = -3, 3 do
    local pc = (n + d - tonic) % 12
    for _, a in ipairs(allowed) do
      if pc == a and abs(d) < bd then best, bd = n + d, abs(d) end
    end
  end
  return best
end

------------------------------------------------------------------ the songs

-- prog: scale degrees (1..7), one chord per bar, 4 bars per pattern
local SONGS = {
  { file = "01 Dragons Dawn", name = "Dragon's Dawn", bpm = 100, tonic = 9, scale = "minor", seed = 101,
    prog = { A = { 1, 6, 3, 7 }, B = { 4, 5, 3, 6 }, C = { 6, 7, 3, 1 } },
    ins = { kick = "Kick", snare = "Snare", hat = "Closed Hat", perc = "Open Hat", bass = "Dawn Bass", pad = "Warm Pad",
      arp = "Dawn Arp", lead = "Dawn Lead", counter = "Crystal", fx = "Riser", alt = "Vocal Lead" },
    user = {
      { name = "Dawn Bass", from = "Saw Bass", set = { cut = 30, res = 40, fenv = 45, fd = 180, vol = 54, drive = 25 },
        rack = { lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "cut", 10 } } } },
      { name = "Dawn Arp", from = "Saw Pluck", set = { cut = 35, fenv = 50, fd = 140, vol = 40 },
        rack = { fx = { { "delay", 28, 58, 45, 45, 100 }, { "reverb", 20, 55, 40, 85, 5 } }, mod = { { "vel", "cut", 25 } } } },
      { name = "Dawn Lead", from = "Saw Lead", set = { cut = 60, fenv = 25, fd = 400, fs = 40, vol = 40, a = 10, fmodel = "svf24" } },
    },
    drums = "four", bass = "eighth", arp = "up16", leadOct = 5, delay = 18 },

  { file = "02 Ember March", name = "Ember March", bpm = 92, tonic = 2, scale = "harmonic", seed = 202,
    prog = { A = { 1, 6, 4, 5 }, B = { 6, 4, 1, 5 }, C = { 1, 4, 6, 5 } },
    ins = { kick = "Tom", snare = "Ember Snare", hat = "Closed Hat", perc = "Crash", bass = "Ember Low", pad = "Strings",
      arp = "Pizzicato", lead = "Horn Section", counter = "Tubular Bell", fx = "Noise Sweep", alt = "Choir" },
    user = {
      { name = "Ember Snare", from = "Snare", set = { vol = 40, d = 120 }, rack = { fx = { { "eq", 100, 55, 55, 55, 40 }, { "reverb", 30, 60, 40, 90, 5 } } } },
      { name = "Ember Low", from = "Cello", set = { vol = 52, a = 40, transpose = 0 }, rack = { fx = { { "eq", 100, 60, 50, 45, 40 }, { "reverb", 22, 65, 45, 85, 10 } } } },
    },
    drums = "march", bass = "root", arp = "broken8", leadOct = 4, delay = 24 },

  { file = "03 Chip Hoard", name = "Chip Hoard", bpm = 140, tonic = 0, scale = "major", seed = 303,
    prog = { A = { 1, 5, 6, 4 }, B = { 4, 5, 3, 6 }, C = { 4, 1, 5, 6 } },
    ins = { kick = "Chip Kick", snare = "Chip Noise", hat = "Chip Hat", perc = "Chip Blip", bass = "Chip Tri Bass",
      pad = nil, arp = "Chip Arp", lead = "Chip Lead 2", counter = "Chip Bell", fx = "Laser", alt = "Chip Pulse" },
    user = {
      { name = "Chip Kick", from = "Chip Blip", set = { vol = 56, d = 90, penv = 24, pd = 50, transpose = 0 }, rack = { fx = { { "crush", 100, 40, 5 } } } },
      { name = "Chip Hat", from = "Chip Noise", set = { vol = 24, d = 30, transpose = 24, fon = true, ftype = "hp", cut = 65 } },
    },
    drums = "chip", bass = "octave", arp = "up16", leadOct = 5, delay = 12 },

  { file = "04 Glass Caverns", name = "Glass Caverns", bpm = 80, tonic = 4, scale = "dorian", seed = 404,
    prog = { A = { 1, 4, 1, 7 }, B = { 3, 4, 7, 1 }, C = { 4, 3, 7, 1 } },
    ins = { kick = "808 Kick", snare = "Rimshot", hat = "Closed Hat", perc = "Droplet", bass = "Sub Bass", pad = "Glass Pad",
      arp = "Vibes", lead = "Cavern Flute", counter = "Crystal", fx = "Wind", alt = "Cavern Glass" },
    user = {
      { name = "Cavern Flute", from = "Flute", set = { vol = 42, a = 80, r = 500 }, rack = { fx = { { "delay", 25, 58, 40, 55, 100 }, { "reverb", 35, 80, 45, 95, 15 } } } },
      { name = "Cavern Glass", from = "Glass Pad", set = { vol = 38, a = 60, d = 800, s = 60, r = 900, wtScan = 80 },
        rack = { lfo = { [2] = { "tri", 25 } }, mod = { { "lfo2", "pan", 45 } } } },
    },
    drums = "half", bass = "root", arp = "broken8", leadOct = 5, delay = 24 },

  { file = "05 FM Nights", name = "FM Nights", bpm = 115, tonic = 5, scale = "major", seed = 505,
    prog = { A = { 1, 6, 4, 5 }, B = { 2, 5, 1, 6 }, C = { 4, 5, 3, 6 } },
    ins = { kick = "Kick", snare = "Clap", hat = "Closed Hat", perc = "Open Hat", bass = "FM Bass", pad = "FM Pad",
      arp = "Night Keys", lead = "FM Lead", counter = "Music Box", fx = "Zap", alt = "Bright Brass" },
    user = {
      { name = "Night Keys", from = "E.Piano", set = { vol = 40, d = 900 }, rack = { mod = { { "vel", "level", 25 } } } },
    },
    drums = "back", bass = "sync", arp = "stab", leadOct = 5, delay = 18 },

  { file = "06 Acid Wyrm", name = "Acid Wyrm", bpm = 130, tonic = 7, scale = "minor", seed = 606,
    prog = { A = { 1, 1, 6, 7 }, B = { 1, 4, 1, 4 }, C = { 6, 7, 1, 1 } },
    ins = { kick = "Kick", snare = "Clap", hat = "Closed Hat", perc = "Open Hat", bass = "Wyrm 303", pad = "Dark Pad",
      arp = "Saw Pluck", lead = "Sync Lead", counter = "Square Pluck", fx = "Noise Sweep", alt = "Screamer" },
    user = {
      { name = "Wyrm 303", from = "Acid 303", set = { vol = 40, cut = 15, res = 88, fenv = 65 },
        rack = { lfo = { [1] = { "sine", 50, sync = "4/1" } }, mod = { { "lfo1", "cut", 18 }, { "vel", "cut", 20 } } } },
    },
    drums = "four", bass = "acid", arp = "up16", leadOct = 5, delay = 18 },

  { file = "07 Scales of Gold", name = "Scales of Gold", bpm = 105, tonic = 4, scale = "dorian", seed = 707,
    prog = { A = { 1, 4, 1, 4 }, B = { 3, 4, 1, 7 }, C = { 4, 7, 3, 1 } },
    ins = { kick = "Kick", snare = "Snare", hat = "Closed Hat", perc = "Rimshot", bass = "Gold Slap", pad = "Reed Organ",
      arp = "Clav", lead = "Mono Glide", counter = "Marimba", fx = "Zap", alt = "Trumpet" },
    user = {
      { name = "Gold Slap", from = "Rubber Bass", set = { vol = 58, d = 220, s = 40 }, rack = { fx = { { "eq", 100, 62, 45, 58, 40 }, { "comp", 100, 40, 45, 10, 25 } } } },
    },
    drums = "break", bass = "sync", arp = "stab", leadOct = 5, delay = 18 },

  { file = "08 Cloud Temple", name = "Cloud Temple", bpm = 92, tonic = 2, scale = "minor", seed = 808,
    melodyFilter = { 0, 3, 5, 7, 10 },
    prog = { A = { 1, 7, 6, 7 }, B = { 4, 5, 1, 1 }, C = { 6, 7, 1, 1 } },
    ins = { kick = "Tom", snare = "Rimshot", hat = "Closed Hat", perc = "Gamelan", bass = "Sub Bass", pad = "Formant Pad",
      arp = "Koto", lead = "Temple Flute", counter = "Kalimba", fx = "Wind", alt = "Sitar" },
    user = {
      { name = "Temple Flute", from = "Whistle", set = { vol = 42, a = 60, r = 400 }, rack = { fx = { { "delay", 28, 58, 40, 55, 100 }, { "reverb", 38, 85, 45, 95, 15 } } } },
    },
    drums = "half", bass = "root", arp = "broken8", leadOct = 5, delay = 24 },

  { file = "09 Iron Wings", name = "Iron Wings", bpm = 150, tonic = 4, scale = "minor", seed = 909,
    prog = { A = { 1, 6, 7, 1 }, B = { 4, 6, 7, 7 }, C = { 6, 4, 1, 7 } },
    ins = { kick = "Kick", snare = "Snare", hat = "Closed Hat", perc = "Crash", bass = "Iron Bass", pad = "Poly Brass",
      arp = "Square Pluck", lead = "Wing Lead", counter = "Synth Brass", fx = "Riser", alt = "Sync Lead" },
    user = {
      { name = "Iron Bass", from = "Reese", set = { vol = 44, cut = 50, drive = 30, fmodel = "ladder" } },
      { name = "Wing Lead", from = "Saw Lead", set = { vol = 38, cut = 55, fenv = 35, fd = 300, fs = 50, fmodel = "ms20", drive = 20 } },
    },
    drums = "back", bass = "eighth", arp = "up8", leadOct = 5, delay = 12 },

  { file = "10 Midnight Organ", name = "Midnight Organ", bpm = 120, tonic = 5, scale = "major", seed = 1010,
    sevenths = true, swing = true,
    prog = { A = { 2, 5, 1, 6 }, B = { 4, 3, 2, 5 }, C = { 1, 6, 2, 5 } },
    ins = { kick = "Kick", snare = "Brush", hat = "Closed Hat", perc = "Rimshot", bass = "Pluck Bass", pad = "Jazz Organ",
      arp = nil, lead = "Vibes", counter = "Soft Horn", fx = nil, alt = "Flute" },
    user = {
      { name = "Brush", from = "Snare", set = { vol = 30, d = 260, cut = 60 }, rack = { fx = { { "eq", 100, 40, 50, 58, 50 }, { "reverb", 30, 55, 40, 90, 0 } } } },
    },
    drums = "shuffle", bass = "walk", arp = nil, leadOct = 5, delay = 18 },

  { file = "11 Starfall", name = "Starfall", bpm = 138, tonic = 11, scale = "minor", seed = 1111,
    prog = { A = { 1, 6, 3, 7 }, B = { 6, 7, 1, 5 }, C = { 6, 4, 1, 7 } },
    ins = { kick = "Kick", snare = "Clap", hat = "Closed Hat", perc = "Open Hat", bass = "Star Bass", pad = "Sweep Pad",
      arp = "Star Pluck", lead = "Supersaw", counter = "Bell Pad", fx = "Riser", alt = "Vocal Lead" },
    user = {
      { name = "Star Bass", from = "Saw Bass", set = { vol = 50, d = 150, s = 20 } },
      { name = "Star Pluck", from = "Saw Pluck", set = { vol = 38, cut = 40, fenv = 50 }, rack = { fx = { { "delay", 30, 58, 50, 45, 100 }, { "reverb", 25, 65, 40, 90, 5 } } } },
      { name = "Supersaw", from = "Saw Lead", set = { vol = 34, a = 5, cut = 80 },
        rack = { fx = { { "chorus", 40, 30, 45, 30, 100 }, { "delay", 22, 58, 45, 45, 100 }, { "reverb", 28, 70, 40, 95, 10 } } },
        oscs = { { "saw", 100, 0, -18 }, { "saw", 100, 0, -9 }, { "saw", 100, 0, 0 }, { "saw", 100, 0, 9 },
          { "saw", 100, 0, 18 }, { "saw", 70, 12, 4 } } },
    },
    drums = "four", bass = "offbeat", arp = "up16", leadOct = 5, delay = 18 },

  { file = "12 Last Flame", name = "Last Flame", bpm = 76, tonic = 3, scale = "major", seed = 1212,
    prog = { A = { 1, 5, 6, 4 }, B = { 4, 5, 3, 6 }, C = { 4, 5, 1, 6 } },
    ins = { kick = "Kick", snare = "Snare", hat = "Closed Hat", perc = "Crash", bass = "Flame Bass", pad = "Slow Strings",
      arp = "Stage Piano", lead = "Flame Lead", counter = "Harp", fx = nil, alt = "Choir" },
    user = {
      { name = "Flame Bass", from = "Sub Bass", set = { vol = 52 }, rack = { fon = true, fmodel = "ladder", cut = 45, ktrack = 50 } },
      { name = "Flame Lead", from = "Flute", set = { vol = 44, a = 90, r = 600 }, rack = { fx = { { "delay", 25, 67, 45, 55, 100 }, { "reverb", 40, 85, 45, 95, 15 } } } },
    },
    drums = "half", bass = "root", arp = "broken8", leadOct = 5, delay = 24 },
}

------------------------------------------------------------------ building a song

-- tracks
local T = { kick = 1, snare = 2, hat = 3, perc = 4, bass = 5, pad1 = 6, pad2 = 7, pad3 = 8, arp = 9, lead = 10,
  counter = 11, fx = 12, harm = 13 }

-- rack modules for a user preset: fx = { {type, mix, p1..p4} } replaces the effects, lfo = { [k] = {wave, rate, sync=} }
-- loads LFOs, mod = { {source, destination, amount} } adds matrix routes; other fields are copied
local function applyRack(it, t)
  for k, v in pairs(t) do
    if k == "fx" then
      it.afx = Song.defaultAfx()
      for j, f in ipairs(v) do
        local x = Song.newAfx(f[1])
        if f[2] then x.mix = f[2] end
        for q = 1, 4 do if f[q + 2] then x["p" .. q] = f[q + 2] end end
        it.afx[j] = x
      end
    elseif k == "lfo" then
      for j, l in pairs(v) do
        local o = Song.newLfo(l[1], l[2]); o.on = true; o.sync = l.sync or "off"
        it.lfos[j] = o
      end
    elseif k == "mod" then
      local mx = it.mx
      for _, rt in ipairs(v) do
        local function find(list, val)
          for i = 1, Song.MX_SIZE do if list[i] == val then return i end end
          for i = Song.MX_SIZE, 1, -1 do
            local free = true
            for q = 1, Song.MX_SIZE do
              if (list == mx.src and mx.amt[i][q] ~= 0) or (list == mx.dst and mx.amt[q][i] ~= 0) then free = false end
            end
            if free then list[i] = val; return i end
          end
          error("matrix full")
        end
        local r, c = find(mx.src, rt[1]), find(mx.dst, rt[2])
        mx.amt[r][c] = rt[3]
      end
    else
      it[k] = v
    end
  end
end

local function makeInstruments(spec, s)
  local made = {}
  for _, u in ipairs(spec.user or {}) do
    local it = Presets.make(assert(Presets.find(u.from), "no factory preset " .. u.from))
    for k, v in pairs(u.set or {}) do it[k] = v end
    if u.rack then applyRack(it, u.rack) end
    if u.oscs then
      for j, o in ipairs(u.oscs) do it.oscs[j] = { on = true, wave = o[1], level = o[2], coarse = o[3], fine = o[4] } end
    end
    it.name = u.name
    made[u.name] = it
    s.presets[#s.presets + 1] = Song.copyInstrument(it)     -- the song's own user presets
  end
  local idx, n = {}, 0
  for _, role in ipairs({ "kick", "snare", "hat", "perc", "bass", "pad", "arp", "lead", "counter", "fx", "alt" }) do
    local name = spec.ins[role]
    if name then
      n = n + 1
      local it = made[name] and Song.copyInstrument(made[name]) or Presets.make(assert(Presets.find(name), "no preset " .. name))
      s.instruments[n] = it
      idx[role] = n
    end
  end
  return idx
end

local function put(p, r, c, note, ins, vol, fx, fxp)
  if r < 0 or r >= p.rows then return end
  local cell = Song.getCell(p, r, c)
  cell.note, cell.ins, cell.vol = note, ins, vol
  if fx then cell.fx, cell.fxp = fx, fxp or 0 end
end

-- chord tones of degree `deg` (1..7) as scale steps from the tonic
local function chordSteps(deg, seventh)
  local t = { deg - 1, deg + 1, deg + 3 }
  if seventh then t[4] = deg + 5 end
  return t
end

-- closest voicing of a chord around note `center`
local function voicing(song, deg, center, n)
  local out = {}
  for i, st in ipairs(chordSteps(deg, song.sevenths)) do
    if i > (n or 3) then break end
    local note = stepNote(song, st, 0)
    while note < center - 6 do note = note + 12 end
    while note > center + 6 do note = note - 12 end
    out[#out + 1] = note
  end
  table.sort(out)
  return out
end

------------------------------------------------------------------ parts (one 16-row bar at a time)

local DRUMS = {
  -- rows of one bar: k = kick, s = snare, h = closed hat, o = open hat / perc; values = volume
  four = { k = { [0] = 64, [4] = 64, [8] = 64, [12] = 64 }, s = { [4] = 52, [12] = 52 },
    h = { [2] = 40, [6] = 40, [10] = 40, [14] = 40, [0] = 18, [4] = 18, [8] = 18, [12] = 18 }, o = { [14] = 26 } },
  back = { k = { [0] = 64, [6] = 40, [8] = 60, [10] = 48 }, s = { [4] = 56, [12] = 56 },
    h = { [0] = 34, [2] = 22, [4] = 34, [6] = 22, [8] = 34, [10] = 22, [12] = 34, [14] = 22 } },
  half = { k = { [0] = 60, [10] = 44 }, s = { [8] = 50 }, h = { [0] = 26, [4] = 20, [8] = 26, [12] = 20 } },
  ["break"] = { k = { [0] = 64, [7] = 44, [10] = 56 }, s = { [4] = 56, [12] = 56, [15] = 18, [9] = 16 },
    h = { [0] = 30, [2] = 20, [4] = 30, [6] = 20, [8] = 30, [10] = 20, [12] = 30, [14] = 20, [3] = 10, [11] = 10 } },
  chip = { k = { [0] = 60, [8] = 60, [10] = 40 }, s = { [4] = 48, [12] = 48 },
    h = { [0] = 30, [2] = 22, [4] = 30, [6] = 22, [8] = 30, [10] = 22, [12] = 30, [14] = 22 } },
  shuffle = { k = { [0] = 50, [8] = 44 }, s = { [4] = 40, [12] = 40 },
    h = { [0] = 30, [3] = 18, [4] = 30, [7] = 18, [8] = 30, [11] = 18, [12] = 30, [15] = 18 } },
  march = { k = { [0] = 60, [8] = 56 }, s = { [4] = 50, [6] = 24, [7] = 28, [12] = 50, [14] = 26, [15] = 30 },
    h = { [0] = 18, [8] = 18 } },
}
local DRUM_NOTE = { kick = 24, snare = 48, hat = 60, perc = 60 }

local function drumBar(p, bar, spec, I, level, lastBar, fill)
  local d = DRUMS[spec.drums]
  local r0 = bar * 16
  local function hit(role, tbl, minLevel)
    if not tbl or not I[role] or level < minLevel then return end
    for r, v in pairs(tbl) do
      local note = DRUM_NOTE[role]
      if role == "kick" and (spec.ins.kick == "808 Kick" or spec.ins.kick == "Tom") then note = 36 end
      put(p, r0 + r, T[role], note, I[role], floor(v * (level >= 3 and 1 or 0.8)))
    end
  end
  hit("hat", d.h, 1)
  hit("kick", d.k, 2)
  hit("snare", d.s, 2)
  if level >= 3 then hit("perc", d.o, 3) end
  if fill and lastBar and I.snare then
    -- snare roll into the next section
    for r = 8, 15 do put(p, r0 + r, T.snare, DRUM_NOTE.snare, I.snare, 20 + (r - 8) * 5) end
  end
end

local function bassBar(p, bar, spec, I, deg, nextDeg, rnd)
  if not I.bass then return end
  local r0 = bar * 16
  local root = stepNote(spec, deg - 1, 2)
  if root >= 12 * 3 + 5 then root = root - 12 end
  local fifth = stepNote(spec, deg + 3, 2); while fifth > root + 12 do fifth = fifth - 12 end
  local third = stepNote(spec, deg + 1, 2); while third > root + 12 do third = third - 12 end
  local st = spec.bass
  local function n(r, note, v, fx, fxp) put(p, r0 + r, T.bass, note, I.bass, v, fx, fxp) end
  if st == "root" then
    n(0, root, 56); n(8, root, 46); n(14, fifth, 36)
  elseif st == "eighth" then
    for r = 0, 14, 2 do n(r, root, (r % 4 == 0) and 54 or 40) end
  elseif st == "octave" then
    for r = 0, 14, 2 do n(r, (r % 4 == 0) and root or root + 12, 50) end
  elseif st == "offbeat" then
    for r = 2, 14, 4 do n(r, root, 54); n(r + 1, root + 12, 30) end
  elseif st == "sync" then
    n(0, root, 58); n(3, root, 40); n(6, root + 12, 44); n(8, fifth, 50); n(10, root, 40); n(13, third, 44)
  elseif st == "walk" then
    local nextRoot = stepNote(spec, (nextDeg or deg) - 1, 2)
    if nextRoot >= 12 * 3 + 5 then nextRoot = nextRoot - 12 end
    n(0, root, 52); n(4, third, 44); n(8, fifth, 46); n(12, nextRoot + ((nextRoot > root) and -1 or 1), 42)
  elseif st == "acid" then
    for r = 0, 15 do
      if rnd() < 0.7 or r % 4 == 0 then
        local up = rnd() < 0.3 and 12 or 0
        local slide = rnd() < 0.2 and r % 4 ~= 0
        n(r, root + up + (rnd() < 0.15 and 3 or 0), (r % 4 == 0 or rnd() < 0.3) and 56 or 36, slide and "G" or nil, slide and 0x60 or nil)
      end
    end
  end
end

local function padBar(p, bar, spec, I, deg, vol)
  if not I.pad then return end
  local notes = voicing(spec, deg, 58, 3)
  for i, note in ipairs(notes) do put(p, bar * 16, T["pad" .. i], note, I.pad, vol) end
end

local function arpBar(p, bar, spec, I, deg, vol)
  if not I.arp or not spec.arp then return end
  local r0 = bar * 16
  local notes = voicing(spec, deg, 64, 3)
  local seq
  if spec.arp == "up16" then
    seq = { notes[1], notes[2], notes[3], notes[1] + 12, notes[2] + 12, notes[3] + 12, notes[1] + 12, notes[3] }
    for r = 0, 15 do put(p, r0 + r, T.arp, seq[r % 8 + 1], I.arp, (r % 4 == 0) and vol or floor(vol * 0.7)) end
  elseif spec.arp == "up8" then
    seq = { notes[1], notes[2], notes[3], notes[1] + 12 }
    for r = 0, 14, 2 do put(p, r0 + r, T.arp, seq[(r / 2) % 4 + 1], I.arp, vol) end
  elseif spec.arp == "broken8" then
    seq = { notes[1] - 12, notes[3] - 12, notes[2], notes[3], notes[1] + 12, notes[3], notes[2], notes[3] - 12 }
    for r = 0, 14, 2 do put(p, r0 + r, T.arp, seq[r / 2 + 1], I.arp, (r == 0) and vol or floor(vol * 0.75)) end
  elseif spec.arp == "stab" then
    -- off-beat chord stabs on three tracks: arp track plays the top note, the harmony track the middle one
    for _, r in ipairs({ 2, 6, 10, 13 }) do
      put(p, r0 + r, T.arp, notes[3], I.arp, vol)
      put(p, r0 + r, T.harm, notes[2], I.arp, floor(vol * 0.8))
      put(p, r0 + r + 1, T.arp, OFF); put(p, r0 + r + 1, T.harm, OFF)
    end
  end
end

-- rhythm templates for a 2-bar phrase: start rows (0..31)
local RHYTHMS = {
  { 0, 4, 6, 8, 12, 16, 20, 24 },
  { 0, 6, 8, 12, 14, 16, 22, 24 },
  { 0, 2, 4, 8, 16, 18, 20, 24 },
  { 0, 8, 10, 12, 16, 24, 28 },
  { 0, 3, 6, 8, 12, 16, 19, 22, 24 },
  { 0, 4, 8, 10, 12, 14, 16, 24 },
  { 0, 6, 12, 16, 22, 24, 28 },
  { 4, 6, 8, 12, 20, 22, 24 },
}

-- a motif: { {row, step}, ... } over two bars; steps are scale steps relative to the bar's chord root
local function makeMotif(rnd, long)
  local rh = RHYTHMS[rnd(1, #RHYTHMS)]
  local m = {}
  local st = ({ 0, 2, 4, 2 })[rnd(1, 4)]
  for i, r in ipairs(rh) do
    if long and i % 2 == 0 and i < #rh then
      -- the chorus motif keeps fewer, longer notes
    else
      if r % 8 == 0 then
        -- strong beats land on chord tones
        local best, bd = 0, 99
        for _, c in ipairs({ -3, 0, 2, 4, 7 }) do if abs(c - st) < bd then best, bd = c, abs(c - st) end end
        st = best
      end
      m[#m + 1] = { r, st }
      local mv = ({ -1, 1, -1, 1, -2, 2, 0, 3, -3, 1 })[rnd(1, 10)]
      st = max(-3, min(8, st + mv))
    end
  end
  return m
end

-- 4 bars of melody: motif over bars 1-2, its answer over bars 3-4 (ends on the root of bar 4)
local function melody(p, spec, I, prog, motif, track, insIdx, oct, vol, variant, shift)
  local events = {}
  for half = 0, 1 do
    for i, ev in ipairs(motif) do
      local bar = half * 2 + floor(ev[1] / 16)
      local deg = prog[bar + 1]
      local st = ev[2]
      if half == 1 then
        if i == #motif then st = 0
        elseif variant == 2 and i % 3 == 0 then st = st + 1 end
      end
      local note = stepNote(spec, deg - 1 + st, oct)
      note = snapTo(note, spec.melodyFilter, spec.tonic)
      events[#events + 1] = { r = half * 32 + ev[1] + (shift or 0), note = note }
    end
  end
  for i, e in ipairs(events) do
    local nextR = events[i + 1] and events[i + 1].r or 64
    local accent = (e.r % 8 == 0) and vol or floor(vol * 0.82)
    put(p, e.r, track, e.note, insIdx, accent)
    local len = nextR - e.r
    if len > 6 and e.r + 6 < 64 then put(p, e.r + min(len - 1, 10), track, OFF) end
  end
  return events
end

------------------------------------------------------------------ arrangement

local SECTIONS = {
  intro  = { prog = "A", drums = 1, bass = false, pad = 44, arp = false, lead = false, fx = false },
  verse  = { prog = "A", drums = 2, bass = true, pad = 34, arp = 36, lead = "A" },
  build  = { prog = "B", drums = 2, bass = true, pad = 38, arp = 40, lead = "B", fill = true, fx = true },
  chorus = { prog = "C", drums = 3, bass = true, pad = 36, arp = 40, lead = "C", counter = true, harm = true },
  breakd = { prog = "A", drums = 0, bass = false, pad = 42, arp = false, lead = "alt" },
  solo   = { prog = "B", drums = 3, bass = true, pad = 32, arp = 40, lead = "solo", counter = true },
  outro  = { prog = "A", drums = 1, bass = true, pad = 40, arp = 28, lead = false },
}

local function buildSong(spec)
  local s = Song.new()
  s.name = spec.name
  s.author = "DraconSynth"
  s.bpm, s.speed, s.step = spec.bpm, 6, 1
  for i = 1, Song.MAX_INS do s.instruments[i] = Song.newInstrument("square", "Empty") end
  local I = makeInstruments(spec, s)
  local rnd = rng(spec.seed)
  local motifs = {
    A = makeMotif(rnd), B = makeMotif(rnd), C = makeMotif(rnd, true), alt = makeMotif(rnd), solo = makeMotif(rnd),
  }

  -- one pattern per (section, variant)
  local cache, nPat = {}, 0
  local function pattern(sec, variant, last)
    local key = sec .. variant .. (last and "L" or "")
    if cache[key] then return cache[key] end
    nPat = nPat + 1
    local p = Song.getPattern(s, nPat)
    local S = SECTIONS[sec]
    local prog = spec.prog[S.prog]
    -- tracks this section leaves silent are released at its start
    local used = {}
    local function mark(t) used[t] = true end
    for bar = 0, 3 do
      local deg, nextDeg = prog[bar + 1], prog[bar % 4 + 2] or prog[1]
      if S.drums > 0 then drumBar(p, bar, spec, I, S.drums, bar == 3, S.fill and last); mark(T.kick); mark(T.snare); mark(T.hat); mark(T.perc) end
      if S.bass then bassBar(p, bar, spec, I, deg, nextDeg, rnd); mark(T.bass) end
      if S.pad and spec.ins.pad then padBar(p, bar, spec, I, deg, S.pad); mark(T.pad1); mark(T.pad2); mark(T.pad3) end
      if S.arp and spec.arp then arpBar(p, bar, spec, I, deg, S.arp); mark(T.arp); if spec.arp == "stab" then mark(T.harm) end end
    end
    if S.lead then
      local m = motifs[S.lead] or motifs.A
      local ins = (S.lead == "alt" and I.alt) or I.lead
      local oct = spec.leadOct + ((S.lead == "C" or S.lead == "solo") and 0 or 0)
      if S.lead == "alt" then oct = spec.leadOct - 1 end
      if ins then
        melody(p, spec, I, prog, m, T.lead, ins, oct, S.lead == "C" and 58 or 50, variant)
        mark(T.lead)
        if S.harm and spec.arp ~= "stab" then
          -- a third below the melody, quieter
          local hm = {}
          for i, ev in ipairs(m) do hm[i] = { ev[1], ev[2] - 2 } end
          melody(p, spec, I, prog, hm, T.harm, ins, oct, 32, variant)
          mark(T.harm)
        end
      end
    end
    if S.counter and I.counter then
      -- the counter line answers the melody: same motif an octave up, two beats later
      melody(p, spec, I, prog, motifs[S.lead] or motifs.C, T.counter, I.counter, spec.leadOct + 1, 26, variant, 8)
      mark(T.counter)
    end
    if S.fx and I.fx and variant == 2 then put(p, 0, T.fx, stepNote(spec, 0, 4), I.fx, 40); mark(T.fx) end
    if sec == "chorus" and variant == 1 and I.perc and spec.ins.perc == "Crash" then put(p, 0, T.perc, 60, I.perc, 50) end
    for c = 1, Song.NUM_CH do if not used[c] then put(p, 0, c, OFF) end end
    cache[key] = nPat
    return nPat
  end

  local rowSec = s.speed * 2.5 / s.bpm
  local patSec = 64 * rowSec
  local order = {}
  local function add(sec, n, fillLast)
    for i = 1, n do order[#order + 1] = pattern(sec, (i - 1) % 2 + 1, fillLast and i == n) end
  end
  add("intro", 2)
  add("verse", 4)
  add("build", 2, true)
  add("chorus", 4)
  add("breakd", 2)
  add("verse", 4)
  add("build", 2, true)
  add("chorus", 4)
  local outroSec = 2 * patSec
  -- grow the middle until the song lasts more than 6 minutes
  local cycle = { { "solo", 4 }, { "breakd", 2 }, { "build", 2, true }, { "chorus", 4 } }
  local k = 0
  while (#order * patSec + outroSec) < MIN_SECONDS do
    local c = cycle[k % #cycle + 1]
    add(c[1], c[2], c[3])
    k = k + 1
  end
  add("outro", 2)
  -- the last pattern lets everything ring out
  s.order = order

  -- mixer
  local tr = s.tracks
  tr[T.kick].vol = 60
  tr[T.hat].pan, tr[T.hat].vol = 8, 50
  tr[T.perc].pan = -8
  tr[T.bass].vol = 58
  tr[T.pad1].pan, tr[T.pad3].pan = -14, 14
  for _, c in ipairs({ T.pad1, T.pad2, T.pad3 }) do tr[c].send, tr[c].vol = 18, 50 end
  tr[T.arp].pan, tr[T.arp].send = 12, 30
  tr[T.lead].send = 26
  tr[T.counter].pan, tr[T.counter].send = -12, 36
  tr[T.harm].pan, tr[T.harm].send = 10, 20
  tr[T.fx].send = 40
  s.master = { delay = spec.delay or 18, fb = 38, wet = 55 }
  if spec.swing then
    -- swing: every off-beat 16th is pushed 2 ticks late
    for _, p in pairs(s.patterns) do
      for r = 1, p.rows, 2 do
        for c = 1, Song.NUM_CH do
          local cell = p.data[r + 1] and p.data[r + 1][c]
          if cell and cell.note and cell.note ~= OFF and not cell.fx then cell.fx, cell.fxp = "Q", 2 end
        end
      end
    end
  end
  return s
end

------------------------------------------------------------------ check: render, set levels, measure

local function render(s, limitSec)
  local e = Engine.new(s, 22050)
  e:play("song", 1)
  local L, R = {}, {}
  local peak, frames, sumsq = 0, 0, 0
  local maxFrames = 22050 * (limitSec or 900)
  while e.playing and not e.looped and frames < maxFrames do
    e:mix(L, R, 512)
    for i = 1, 512 do
      local x = L[i]; if x ~= x then error("NaN in " .. s.name) end
      local a = abs(x); if a > peak then peak = a end
      local b = abs(R[i]); if b > peak then peak = b end
      sumsq = sumsq + x * x
    end
    frames = frames + 512
  end
  return frames / 22050, peak, math.sqrt(sumsq / max(1, frames))
end

os.execute("mkdir -p '" .. OUT .. "'")
local total = 0
-- tracks whose instruments bring their own delay or reverb send less to the master delay
local function trimSends(s)
  for c = 1, Song.NUM_CH do
    local own = false
    for _, p in pairs(s.patterns) do
      for _, row in ipairs(p.data) do
        local cell = row[c]
        local it = cell and cell.ins and s.instruments[cell.ins]
        if it then for _, f in ipairs(it.afx or {}) do if f.type == "delay" or f.type == "reverb" then own = true end end end
      end
    end
    if own then s.tracks[c].send = floor(s.tracks[c].send * 0.5) end
  end
end

for _, spec in ipairs(SONGS) do
  local s = buildSong(spec)
  trimSends(s)
  -- levels: the mix renders unclipped at the default master volume (0.45)
  local secs, peak, rms = render(s)
  local tries = 0
  while peak > 0.97 and tries < 6 do
    for c = 1, Song.NUM_CH do s.tracks[c].vol = floor(s.tracks[c].vol * 0.88) end
    secs, peak, rms = render(s)
    tries = tries + 1
  end
  assert(secs >= 360, spec.name .. " is only " .. secs .. " s")
  local data = Song.serialize(s)
  assert(Song.deserialize(data), "round trip " .. spec.name)
  local f = assert(io.open(OUT .. "/" .. spec.file .. ".dsy", "w"))
  f:write(data); f:close()
  local used = {}
  for _, it in ipairs(s.instruments) do if it.name ~= "Empty" then used[#used + 1] = it.name end end
  print(string.format("%-20s %3d BPM  %d:%02d  %2d patterns  %2d orders  peak %.2f  rms %.3f  %d user presets  [%s]",
    spec.name, spec.bpm, floor(secs / 60), floor(secs) % 60, #s.patterns, #s.order, peak, rms, #s.presets, table.concat(used, ", ")))
  total = total + 1
end
print(total .. " demo songs written to " .. OUT)
