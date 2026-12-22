-- tools/make_demos.lua : writes the 36 demo songs into gamedata/demos/ (each one plays at least 6 minutes):
-- 12 songs with drums and melodies (01..12), 12 ambient songs (13..24) made with the ambient presets and
-- 12 synthwave songs (25..36) made with the synthwave presets.
--   tools/make_demos.sh [outdir]                                  all songs, many at once (about half a minute)
--   luajit tools/make_demos.lua [outdir] [all|classic|ambient|synthwave] [number]     e.g. ... all 07 = one song
-- Every song is composed here from a short description: key, scale, chord progressions for its sections,
-- instruments (factory presets and the song's own user presets), and styles for drums, bass, arpeggio and
-- melody. Melodies are built from motifs that repeat and answer each other, so they are easy to remember; their
-- strong beats are chord tones. Drums have ghost notes, fills and a crash where a section starts.
-- The mix is measured: every track is rendered alone and set to the level of its role (MIX, AMIX), then the whole song
-- is rendered once and brought to a peak below 1, so nothing clips. Length >= 6:00.
package.path = "gamedata/?.lua;" .. package.path
local Song = require("song")
local Presets = require("presets")
local Engine = require("engine")

local OUT = arg[1] or "gamedata/demos"
local WHICH = arg[2] or "all"
local floor, ceil, min, max, abs = math.floor, math.ceil, math.min, math.max, math.abs
local OFF = Song.NOTE_OFF
local MIN_SECONDS = 365

------------------------------------------------------------------ music helpers

local SCALES = {
  major = { 0, 2, 4, 5, 7, 9, 11 },
  minor = { 0, 2, 3, 5, 7, 8, 10 },
  dorian = { 0, 2, 3, 5, 7, 9, 10 },
  mixolydian = { 0, 2, 4, 5, 7, 9, 10 },
  harmonic = { 0, 2, 3, 5, 7, 8, 11 },
  lydian = { 0, 2, 4, 6, 7, 9, 11 },
  phrygian = { 0, 1, 3, 5, 7, 8, 10 },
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
      { name = "Chip Kick", from = "Chip Blip", set = { vol = 56, d = 110, penv = 24, pd = 50, transpose = -12 }, rack = { fx = { { "crush", 100, 40, 5 } } } },
      { name = "Chip Hat", from = "Chip Noise", set = { vol = 40, d = 30, transpose = 48, fon = true, ftype = "hp", cut = 65 } },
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
      { name = "Brush", from = "Snare", set = { a = 12, d = 260, cut = 66 }, mute = { 2, 3 }, rack = { fx = { { "eq", 100, 40, 50, 58, 50 }, { "reverb", 30, 55, 40, 90, 0 } } } },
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

------------------------------------------------------------------ the synthwave songs (25..36)

-- the same composer as songs 01..12, with synthwave presets, gated drums, rolling basses and arpeggios
local SYNTHWAVE = {
  { file = "25 Neon Highway", name = "Neon Highway", bpm = 118, tonic = 9, scale = "minor", seed = 2501,
    prog = { A = { 1, 6, 3, 7 }, B = { 4, 6, 7, 5 }, C = { 6, 7, 1, 1 } },
    ins = { kick = "Retro Kick", snare = "Gated Snare", hat = "Retro Hat", perc = "Open Hat 84", bass = "Highway Bass", pad = "Neon Haze",
      arp = "Outrun Arp", lead = "Outrun Lead", counter = "Glass Arp", fx = "Noise Riser", alt = "Vapor Whistle" },
    user = { { name = "Highway Bass", from = "Outrun Bass", set = { d = 200, s = 30 }, rack = { mod = { { "vel", "cut", 30 } } } } },
    drums = "four", bass = "roll", arp = "up16", leadOct = 5, delay = 18 },
  { file = "26 Midnight Drive", name = "Midnight Drive", bpm = 100, tonic = 6, scale = "minor", seed = 2602,
    prog = { A = { 1, 6, 4, 5 }, B = { 6, 4, 1, 5 }, C = { 4, 5, 3, 6 } },
    ins = { kick = "Punch Kick", snare = "Linn Snare", hat = "Retro Hat", perc = "Crash 84", bass = "Night Drive Bass", pad = "Midnight Pad",
      arp = "Juno Arp", lead = "Nightcall Lead", counter = "DX Bells", fx = "Reverse Cymbal", alt = "Midnight Sax" },
    user = { { name = "Midnight Sax", from = "Synth Sax", set = { r = 400 }, rack = { fx = { { "delay", 25, 58, 50, 50, 100 }, { "reverb", 35, 80, 40, 100, 15 } } } } },
    drums = "gated", bass = "eighth", arp = "broken8", leadOct = 5, delay = 22 },
  { file = "27 Chrome Sunset", name = "Chrome Sunset", bpm = 108, tonic = 4, scale = "minor", seed = 2703,
    prog = { A = { 1, 7, 6, 7 }, B = { 6, 7, 1, 4 }, C = { 4, 5, 6, 6 } },
    ins = { kick = "Retro Kick", snare = "Gated Snare", hat = "Shaker", perc = "Open Hat 84", bass = "Chrome Bass", pad = "Sunset Pad",
      arp = "Chrome Pluck", lead = "FM Hero", counter = "Celesta 84", fx = "Noise Riser", alt = "Talkbox Lead" },
    user = { { name = "Chrome Hero", from = "FM Hero", set = { a = 10 }, rack = { fx = { { "chorus", 45, 30, 50, 35, 100 }, { "delay", 28, 58, 55, 50, 100 }, { "reverb", 40, 85, 40, 100, 15 } } } } },
    roleUser = { lead = "Chrome Hero" },
    drums = "back", bass = "octave", arp = "up8", leadOct = 5, delay = 18 },
  { file = "28 Laser Grid", name = "Laser Grid", bpm = 124, tonic = 2, scale = "minor", seed = 2804,
    prog = { A = { 1, 1, 6, 7 }, B = { 4, 4, 6, 5 }, C = { 6, 7, 1, 5 } },
    ins = { kick = "Retro Kick", snare = "Clap 84", hat = "Retro Hat", perc = "Open Hat 84", bass = "Turbo Bass", pad = "Gated Pad",
      arp = "Saw Sequence", lead = "Sync Scream", counter = "Laser Arp", fx = "Noise Riser", alt = "Grid Lead" },
    user = { { name = "Grid Lead", from = "Arcade Lead", set = { vol = 30 }, rack = { fx = { { "delay", 30, 42, 50, 50, 100 }, { "reverb", 25, 60, 40, 90, 10 } } } } },
    drums = "four", bass = "sync", arp = "pingpong", leadOct = 5, delay = 18 },
  { file = "29 Ocean Drive 86", name = "Ocean Drive 86", bpm = 96, tonic = 3, scale = "major", seed = 2905,
    prog = { A = { 1, 5, 6, 4 }, B = { 4, 5, 3, 6 }, C = { 4, 5, 1, 6 } },
    ins = { kick = "Punch Kick", snare = "Linn Snare", hat = "Retro Hat", perc = "Crash 84", bass = "Synth Pop Bass", pad = "Ocean Drive Pad",
      arp = "Beach Piano", lead = "Sunset Lead", counter = "Vibes 84", fx = nil, alt = "Retro Flute" },
    user = { { name = "Beach Piano", from = "DX Piano", set = { d = 1200 }, rack = { fx = { { "chorus", 55, 35, 55, 40, 100 }, { "reverb", 30, 70, 40, 90, 10 } } } } },
    drums = "half", bass = "eighth", arp = "broken8", leadOct = 5, delay = 24 },
  { file = "30 Hologram Heart", name = "Hologram Heart", bpm = 110, tonic = 7, scale = "minor", seed = 3006,
    prog = { A = { 1, 6, 7, 5 }, B = { 6, 4, 7, 1 }, C = { 4, 6, 7, 1 } },
    ins = { kick = "Retro Kick", snare = "Gated Snare", hat = "Retro Hat", perc = "Open Hat 84", bass = "Pulse Rider", pad = "Hologram Pad",
      arp = "Pulse Arp", lead = "Pulse Hero", counter = "Glass Keys", fx = "Noise Riser", alt = "Heart Choir" },
    user = { { name = "Heart Choir", from = "Analog Choir", set = { a = 300 } } },
    drums = "four", bass = "roll", arp = "up16", leadOct = 5, delay = 18 },
  { file = "31 Turbo Knight", name = "Turbo Knight", bpm = 128, tonic = 11, scale = "minor", seed = 3107,
    prog = { A = { 1, 6, 3, 7 }, B = { 6, 7, 1, 5 }, C = { 6, 4, 1, 7 } },
    ins = { kick = "Retro Kick", snare = "Gated Snare", hat = "Retro Hat", perc = "Crash 84", bass = "Outrun Bass", pad = "Horizon Supersaw",
      arp = "Stab Pluck", lead = "Hero Supersaw", counter = "Super Brass", fx = "Noise Riser", alt = "Knight Lead" },
    user = { { name = "Knight Lead", from = "Overdrive Lead", set = { vol = 26 } } },
    drums = "four", bass = "roll", arp = "stab", leadOct = 5, delay = 16 },
  { file = "32 Velvet Night", name = "Velvet Night", bpm = 90, tonic = 0, scale = "minor", seed = 3208,
    prog = { A = { 1, 4, 7, 3 }, B = { 6, 4, 5, 1 }, C = { 4, 5, 3, 6 } },
    ins = { kick = "Punch Kick", snare = "Big Clap", hat = "Shaker", perc = "Crash 84", bass = "Midnight Bass", pad = "Warm Analog",
      arp = "Tine Piano", lead = "Dream Lead", counter = "Celesta 84", fx = nil, alt = "Velvet Sax" },
    user = { { name = "Velvet Sax", from = "Synth Sax", set = { a = 60 }, rack = { fx = { { "chorus", 30, 25, 40, 30, 80 }, { "reverb", 40, 85, 45, 100, 15 } } } } },
    drums = "half", bass = "root", arp = "broken8", leadOct = 5, delay = 24 },
  { file = "33 Arcade Dreams", name = "Arcade Dreams", bpm = 120, tonic = 9, scale = "dorian", seed = 3309,
    prog = { A = { 1, 4, 1, 7 }, B = { 4, 5, 6, 7 }, C = { 3, 4, 7, 1 } },
    ins = { kick = "Retro Kick", snare = "Clap 84", hat = "Retro Hat", perc = "Open Hat 84", bass = "Arcade Bass", pad = "Polysynth Pad",
      arp = "Digital Arp", lead = "Arcade Lead", counter = "Sparkle Arp", fx = "Laser Zap", alt = "Coin Lead" },
    user = { { name = "Coin Lead", from = "Laser Lead", set = { pd = 30 } } },
    drums = "back", bass = "octave", arp = "up16", leadOct = 5, delay = 18 },
  { file = "34 Starfighter", name = "Starfighter", bpm = 132, tonic = 5, scale = "minor", seed = 3410,
    prog = { A = { 1, 7, 6, 7 }, B = { 6, 4, 5, 5 }, C = { 6, 7, 1, 1 } },
    ins = { kick = "Retro Kick", snare = "Gated Snare", hat = "Retro Hat", perc = "Crash 84", bass = "Grid Runner", pad = "Sweeping Night",
      arp = "Outrun Arp", lead = "Fifth Lead", counter = "Crystal Lead", fx = "Noise Riser", alt = "Glide Lead" },
    user = { { name = "Fighter Arp", from = "Outrun Arp", set = { cut = 32 }, rack = { fx = { { "delay", 30, 42, 50, 50, 100 }, { "reverb", 25, 70, 40, 90, 10 } } } } },
    roleUser = { arp = "Fighter Arp" },
    drums = "four", bass = "roll", arp = "up16", leadOct = 5, delay = 16 },
  { file = "35 Retro Romance", name = "Retro Romance", bpm = 92, tonic = 1, scale = "major", seed = 3511,
    prog = { A = { 1, 6, 4, 5 }, B = { 4, 5, 3, 6 }, C = { 4, 5, 1, 1 } },
    ins = { kick = "Punch Kick", snare = "Linn Snare", hat = "Retro Hat", perc = "Crash 84", bass = "Neon Sub", pad = "Juno Strings",
      arp = "Harp Keys", lead = "Chrome Lead", counter = "DX Bells", fx = nil, alt = "Romance Choir" },
    user = { { name = "Romance Choir", from = "Analog Choir", set = { a = 400 } } },
    drums = "half", bass = "root", arp = "broken8", leadOct = 5, delay = 24 },
  { file = "36 Final Run", name = "Final Run", bpm = 116, tonic = 4, scale = "minor", seed = 3612,
    prog = { A = { 1, 6, 3, 7 }, B = { 4, 6, 7, 7 }, C = { 6, 7, 1, 5 } },
    ins = { kick = "Retro Kick", snare = "Gated Snare", hat = "Retro Hat", perc = "Crash 84", bass = "Octave Pump", pad = "Dusk Strings",
      arp = "Echo Pluck", lead = "Neon Lead", counter = "Glass Arp", fx = "Reverse Cymbal", alt = "Final Star" },
    user = { { name = "Final Star", from = "Starlight Lead", set = { a = 20 } } },
    drums = "back", bass = "octave", arp = "up8", leadOct = 5, delay = 18 },
}

------------------------------------------------------------------ building a song

-- tracks
local T = { kick = 1, snare = 2, hat = 3, perc = 4, bass = 5, pad1 = 6, pad2 = 7, pad3 = 8, arp = 9, lead = 10,
  counter = 11, fx = 12, harm = 13, crash = 14, tom = 15 }

-- rack modules for a user preset: fx = { {type, mix, p1..p4} } replaces the effects, lfo = { [k] = {wave, rate, sync=} }
-- loads LFOs, mod = { {source, destination, amount} } adds matrix routes; other fields are copied
local function applyRack(it, t)
  for k, v in pairs(t) do
    if k == "fx" then
      it.afx = Song.defaultAfx()
      for j, f in ipairs(v) do
        f = Presets.hallFromReverb(f)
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

-- the fields of a user preset. A new volume moves the extra layers too, a new cutoff keeps the room of the preset's
-- velocity response, `mute` switches extra layers off
local function applySet(it, u)
  local set = u.set or {}
  if set.vol then for _, l in pairs(it.layers or {}) do l.vol = max(1, min(64, floor(l.vol * set.vol / max(1, it.vol) + 0.5))) end end
  local cut0 = it.cut
  for k, v in pairs(set) do it[k] = v end
  if set.cut and it.mx and cut0 then
    for i = 1, Song.MX_SIZE do for j = 1, Song.MX_SIZE do
      if it.mx.src[i] == "vel" and it.mx.dst[j] == "cut" then it.cut = max(5, floor(it.cut - (it.mx.amt[i][j] or 0) * 0.63 + 0.5)) end
    end end
  end
  for _, k in ipairs(u.mute or {}) do if it.layers and it.layers[k] then it.layers[k].on = false end end
end

local function makeInstruments(spec, s)
  local made = {}
  for _, u in ipairs(spec.user or {}) do
    local it = Presets.make(assert(Presets.find(u.from), "no factory preset " .. u.from))
    applySet(it, u)
    if u.rack then applyRack(it, u.rack) end
    if u.oscs then
      for j, o in ipairs(u.oscs) do it.oscs[j] = { on = true, wave = o[1], level = o[2], coarse = o[3], fine = o[4] } end
    end
    it.name = u.name
    made[u.name] = it
    s.presets[#s.presets + 1] = Song.copyInstrument(it)     -- the song's own user presets
  end
  local idx, n = {}, 0
  -- a layered drum kit (spec.kit): one instrument plays kick, snare and hats on their own keys
  if spec.kit then
    n = 1
    s.instruments[1] = Presets.make(assert(Presets.find(spec.kit), "no kit " .. spec.kit))
    for _, role in ipairs({ "kick", "snare", "hat", "perc" }) do idx[role] = 1 end
  end
  for _, role in ipairs({ "kick", "snare", "hat", "perc", "bass", "pad", "arp", "lead", "counter", "fx", "alt", "crash", "tom" }) do
    local name = (spec.roleUser or {})[role] or spec.ins[role]
    if spec.kit and idx[role] then name = nil end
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

-- Drum styles. k = kick, s = snare / clap, g = ghost snares (level 3), h = hats of the quiet sections, h3 = hats of the loud
-- ones, o = open hat, k2 = the kick of every second bar, k4 = of the last bar of a phrase; row -> volume.
local function every(step, from, vol, soft)
  local t = {}
  for r = from, 15, step do t[r] = (soft and (r / step) % 2 >= 1) and soft or vol end
  return t
end
local function with(t, more) local c = {}; for r, v in pairs(t) do c[r] = v end; for r, v in pairs(more) do c[r] = v end; return c end
local FOUR = { [0] = 60, [4] = 56, [8] = 60, [12] = 56 }
local HAT16 = { [0] = 30, 16, 42, 18, 30, 16, 42, 20, 30, 16, 42, 18, 30, 16, 42, 24 }
local HAT8 = { [0] = 44, [2] = 28, [4] = 42, [6] = 28, [8] = 44, [10] = 28, [12] = 42, [14] = 32 }
local DRUMS = {
  four = { k = FOUR, k4 = with(FOUR, { [14] = 44 }), s = { [4] = 52, [12] = 54 }, g = { [7] = 14, [15] = 18 },
    h = { [2] = 42, [6] = 40, [10] = 42, [14] = 40 }, h3 = HAT16, o = { [2] = 40, [6] = 38, [10] = 40, [14] = 40 } },
  back = { k = { [0] = 60, [6] = 44, [8] = 56, [10] = 48 }, k2 = { [0] = 60, [3] = 40, [8] = 56, [10] = 50 },
    k4 = { [0] = 60, [6] = 46, [10] = 54, [11] = 40, [14] = 46 }, s = { [4] = 56, [12] = 58 }, g = { [7] = 14, [9] = 18, [15] = 14 },
    h = HAT8, h3 = with(HAT8, { [7] = 18, [15] = 20 }), o = { [14] = 34 } },
  half = { k = { [0] = 58, [10] = 46 }, k2 = { [0] = 58, [7] = 36, [10] = 48 }, k4 = { [0] = 58, [10] = 48, [14] = 40 }, s = { [8] = 54 },
    g = { [5] = 12, [13] = 16, [15] = 12 }, h = { [0] = 36, [4] = 28, [8] = 36, [12] = 28 },
    h3 = { [0] = 40, [2] = 22, [4] = 34, [6] = 24, [8] = 40, [10] = 22, [12] = 34, [13] = 16, [14] = 26 }, o = { [6] = 26 } },
  ["break"] = { k = { [0] = 60, [7] = 46, [10] = 54 }, k2 = { [0] = 60, [2] = 44, [10] = 56, [13] = 40 }, k4 = { [0] = 60, [3] = 44, [10] = 54, [11] = 42 },
    s = { [4] = 56, [12] = 58 }, g = { [7] = 16, [9] = 20, [15] = 22, [1] = 12 },
    h = HAT8, h3 = with(HAT8, { [3] = 18, [7] = 16, [11] = 18, [13] = 14 }), o = { [6] = 32 } },
  chip = { k = { [0] = 58, [8] = 58, [10] = 44 }, k2 = { [0] = 58, [6] = 44, [8] = 58 }, k4 = { [0] = 58, [3] = 44, [8] = 58, [11] = 46, [14] = 44 },
    s = { [4] = 50, [12] = 52 }, h = HAT8, h3 = HAT16 },
  shuffle = { k = { [0] = 44, [8] = 40 }, k2 = { [0] = 44, [7] = 26, [8] = 40 }, k4 = { [0] = 44, [10] = 38, [15] = 26 }, s = { [4] = 40, [12] = 42 },
    g = { [7] = 16, [10] = 14, [15] = 18 }, h = { [0] = 40, [4] = 44, [7] = 26, [8] = 40, [12] = 44, [15] = 26 },
    h3 = { [0] = 40, [3] = 20, [4] = 46, [7] = 28, [8] = 40, [11] = 20, [12] = 46, [15] = 28 }, o = { [14] = 18 } },
  gated = { k = { [0] = 60, [8] = 56, [10] = 44 }, k2 = { [0] = 60, [6] = 44, [8] = 56 }, k4 = { [0] = 60, [7] = 42, [8] = 56, [11] = 46, [14] = 46 },
    s = { [4] = 58, [12] = 60 }, g = { [15] = 16 }, h = HAT8, h3 = HAT16, o = { [14] = 34 } },
  march = { k = { [0] = 58, [8] = 54 }, k2 = { [0] = 58, [6] = 40, [8] = 54 }, k4 = { [0] = 58, [8] = 54, [12] = 48, [14] = 50 },
    s = { [4] = 48, [6] = 24, [7] = 28, [12] = 50, [14] = 26, [15] = 32 }, g = { [0] = 26, [2] = 18, [3] = 20, [10] = 20, [11] = 22 },
    h = { [0] = 30, [8] = 30 }, h3 = { [0] = 36, [4] = 26, [8] = 36, [12] = 26 }, o = {} },
}
-- the drum presets are tuned for C-3, the kits have a key per drum; a few sounds want another key
local KIT_NOTE = { kick = 36, snare = 38, hat = 42, perc = 46 }
local SOUND_NOTE = { ["Tom"] = 36, ["Chip Noise"] = 60, ["Chip Blip"] = 48, ["Droplet"] = 48, ["Gamelan"] = 60 }
local function drumNote(spec, role)
  if spec.kit and KIT_NOTE[role] then return KIT_NOTE[role] end
  local name = spec.ins[role]
  if role == "kick" and name == "Tom" then return 30 end              -- a big low drum
  if name == "Gamelan" then return 48 + spec.tonic end
  return SOUND_NOTE[name] or 36
end
local function isHat(spec) return spec.kit or (spec.ins.perc or ""):find("Open Hat") end

-- a fill over the end of a pattern. big: half a bar or more into a new section; small: the last beat
local function drumFill(p, r0, spec, I, big, rnd)
  local sn, tm = drumNote(spec, "snare"), 36
  local function clear(from) for r = from, 15 do for _, t in ipairs({ T.snare, T.hat, T.perc }) do
    local cell = Song.getCell(p, r0 + r, t); cell.note, cell.ins, cell.vol, cell.fx, cell.fxp = nil, nil, nil, nil, nil end end end
  local kind = rnd(1, 3)
  if not I.tom then kind = 1 end
  if big then
    clear(8)
    if kind == 1 then            -- a snare roll that grows, 32nds at the end
      for r = 8, 15 do put(p, r0 + r, T.snare, sn, I.snare, 22 + (r - 8) * 5, r >= 14 and "R" or nil, r >= 14 and 3 or nil) end
    elseif kind == 2 then        -- down the toms
      for i, r in ipairs({ 8, 9, 10, 11, 12, 13, 14, 15 }) do
        put(p, r0 + r, T.tom, tm + ({ 12, 12, 9, 9, 5, 5, 0, 0 })[i], I.tom, (i % 2 == 1) and 52 or 38)
      end
      put(p, r0 + 8, T.snare, sn, I.snare, 48); put(p, r0 + 15, T.snare, sn, I.snare, 54)
    else                         -- snare and toms in threes
      for i, r in ipairs({ 8, 10, 11, 13, 14 }) do
        if i % 2 == 1 then put(p, r0 + r, T.snare, sn, I.snare, 44 + i * 3) else put(p, r0 + r, T.tom, tm + 10 - i * 2, I.tom, 50) end
      end
      put(p, r0 + 15, T.tom, tm, I.tom, 56)
    end
  elseif I.snare then
    if kind == 2 then
      put(p, r0 + 13, T.tom, tm + 9, I.tom, 40); put(p, r0 + 14, T.tom, tm + 5, I.tom, 44); put(p, r0 + 15, T.tom, tm, I.tom, 48)
    elseif kind == 3 then put(p, r0 + 14, T.snare, sn, I.snare, 34); put(p, r0 + 15, T.snare, sn, I.snare, 44)
    else put(p, r0 + 13, T.snare, sn, I.snare, 24); put(p, r0 + 15, T.snare, sn, I.snare, 40, "R", 3) end
  end
end

-- level 1 = hats (and a soft kick on the second half), 2 = verse, 3 = chorus
local function drumBar(p, bar, spec, I, level, fill, rnd)
  local d = DRUMS[spec.drums]
  local r0 = bar * 16
  local function hit(role, tbl, f)
    if not tbl or not I[role] then return end
    for r = 0, 15 do
      local v = tbl[r]
      if v then put(p, r0 + r, T[role], drumNote(spec, role), I[role], max(6, min(64, floor(v * f) + rnd(-2, 2)))) end
    end
  end
  hit("hat", level >= 3 and d.h3 or d.h, level == 1 and 0.75 or 1)
  if level >= 2 then
    hit("kick", (bar == 3 and d.k4) or (bar == 1 and d.k2) or d.k, 1)
    if level >= 3 then hit("snare", d.g, 1) end
    hit("snare", d.s, level >= 3 and 1 or 0.92)
    if isHat(spec) then
      if level >= 3 then
        -- the open hat takes the place of the closed one
        hit("perc", d.o, 1)
        for r in pairs(d.o or {}) do local c = Song.getCell(p, r0 + r, T.hat); c.note, c.ins, c.vol = nil, nil, nil end
      elseif bar == 3 then hit("perc", { [14] = 30 }, 1) end
    else
      hit("perc", bar % 2 == 1 and { [3] = 34, [6] = 26, [11] = 36 } or { [11] = 34 }, level >= 3 and 1 or 0.8)
    end
  end
  if fill and bar == 3 and level >= 2 then drumFill(p, r0, spec, I, fill == "big", rnd) end
end

-- busy: the loud sections (more octaves and passing notes); bar 3 walks to the next chord
local function bassBar(p, bar, spec, I, deg, nextDeg, busy, rnd)
  if not I.bass then return end
  local r0 = bar * 16
  local root = stepNote(spec, deg - 1, 2)
  if root >= 12 * 3 + 5 then root = root - 12 end
  local function near(st) local n = stepNote(spec, st, 2); while n > root + 12 do n = n - 12 end; while n < root - 2 do n = n + 12 end; return n end
  local fifth, third = near(deg + 3), near(deg + 1)
  local nextRoot = stepNote(spec, nextDeg - 1, 2); if nextRoot >= 12 * 3 + 5 then nextRoot = nextRoot - 12 end
  local st = spec.bass
  local function n(r, note, v, fx, fxp) put(p, r0 + r, T.bass, note, I.bass, v, fx, fxp) end
  if st == "root" then
    n(0, root, 54); n(8, busy and fifth or root, 44); n(busy and 11 or 14, busy and root + 12 or fifth, 36)
    if busy then n(14, fifth, 40) end
  elseif st == "eighth" then
    for r = 0, 14, 2 do n(r, (busy and r == 6 and root + 12) or root, (r % 4 == 0) and 54 or 42) end
    if busy then n(13, root + 12, 34) end
  elseif st == "octave" then
    for r = 0, 14, 2 do n(r, (r % 4 == 0) and root or root + 12, (r % 4 == 0) and 54 or 44) end
    if busy then n(7, fifth, 34); n(15, fifth, 34) end
  elseif st == "offbeat" then
    for r = 2, 14, 4 do n(r, root, 54); n(r + 1, (busy and r == 10) and fifth or root + 12, 34) end
    if busy then for r = 0, 12, 4 do n(r, root, 30) end end
  elseif st == "sync" then
    n(0, root, 56); n(3, root, 40); n(6, root + 12, 44); n(8, fifth, 48); n(10, root, 42); n(13, third, 44)
    if busy then n(2, root, 26); n(11, root + 12, 34) end
  elseif st == "walk" then
    local up = rnd() < 0.5
    n(0, root, 52); n(4, up and third or fifth, 44); n(8, up and fifth or third, 46)
    n(12, nextRoot + ((nextRoot > root) and -1 or 1), 44)
    if busy then n(7, root, 24); n(15, nextRoot + ((nextRoot > root) and -1 or 1), 26) end
  elseif st == "roll" then
    for r = 0, 15 do n(r, (r % 8 == 6) and root + 12 or (busy and r == 14 and fifth) or root, (r % 4 == 0) and 54 or (r % 2 == 0) and 42 or 34) end
  elseif st == "acid" then
    for r = 0, 15 do
      if rnd() < (busy and 0.8 or 0.65) or r % 4 == 0 then
        local up = rnd() < 0.3 and 12 or 0
        local slide = rnd() < 0.22 and r % 4 ~= 0
        n(r, root + up + (rnd() < 0.15 and 3 or 0), (r % 4 == 0 or rnd() < 0.3) and 56 or 34, slide and "G" or nil, slide and 0x60 or nil)
      end
    end
  end
  -- the walk into the next chord, on the last beat of the phrase
  if bar == 3 and st ~= "walk" and st ~= "acid" and nextRoot ~= root then
    local d = (nextRoot > root) and -1 or 1
    n(12, stepNote(spec, nextDeg - 1 + 2 * d, nextRoot < stepNote(spec, nextDeg - 1, 2) and 1 or 2), 46)
    n(14, stepNote(spec, nextDeg - 1 + d, nextRoot < stepNote(spec, nextDeg - 1, 2) and 1 or 2), 48)
  end
end

-- the inversion of the chord that moves least from the last one (prev), so the pads glide instead of jumping
local function voiceLead(spec, deg, prev, center)
  local steps = spec.sevenths and { deg + 1, deg + 3, deg + 5 } or { deg - 1, deg + 1, deg + 3 }
  local best, bc
  for inv = 0, 2 do
    for oct = 2, 6 do
      local t = {}
      for i = 1, 3 do t[i] = stepNote(spec, steps[(i + inv - 1) % 3 + 1] + ((i + inv > 3) and 7 or 0), oct) end
      table.sort(t)
      local cost = abs((t[1] + t[2] + t[3]) / 3 - center) * 0.6 + (t[3] - t[1] > 16 and 6 or 0)
      if prev then for i = 1, 3 do cost = cost + abs(t[i] - prev[i]) end end
      if not bc or cost < bc then best, bc = t, cost end
    end
  end
  return best
end

local function padBar(p, bar, spec, I, notes, vol)
  if not I.pad then return end
  for i, note in ipairs(notes) do put(p, bar * 16, T["pad" .. i], note, I.pad, vol) end
end

-- shape: 1..3, another order of the same chord; high: an octave up on the second half bar
local function arpBar(p, bar, spec, I, deg, shape, high)
  if not I.arp or not spec.arp then return end
  local r0 = bar * 16
  local n = voicing(spec, deg, 62, 3)
  local a, b, c = n[1], n[2], n[3]
  local function acc(r) return (r % 8 == 0) and 50 or (r % 4 == 0) and 44 or (r % 2 == 0) and 36 or 28 end
  local function line(seq, step)
    for r = 0, 15, step do
      local note = seq[(r / step) % #seq + 1]
      if high and r >= 8 then note = note + 12 end
      put(p, r0 + r, T.arp, note, I.arp, acc(r))
    end
  end
  if spec.arp == "up16" then
    line(({ { a, b, c, a + 12, b + 12, c + 12, a + 12, c }, { a, c, b, a + 12, c, b + 12, a + 12, b }, { a + 12, c, b, a, b, c, a + 12, b + 12 } })[shape], 1)
  elseif spec.arp == "up8" then
    line(({ { a, b, c, a + 12 }, { a + 12, c, b, c }, { a, c, a + 12, b + 12 } })[shape], 2)
  elseif spec.arp == "broken8" then
    line(({ { a - 12, c - 12, b, c, a + 12, c, b, c - 12 }, { a - 12, a, b, c, b + 12, a + 12, c, b }, { a - 12, c - 12, a, b, c, b, a, c - 12 } })[shape], 2)
  elseif spec.arp == "pingpong" then
    line(({ { a, b, c, a + 12, c, b }, { a, b, a + 12, c, b + 12, c }, { a, c, b, a + 12, b, c } })[shape], 1)
  elseif spec.arp == "stab" then
    -- chord stabs between the beats: the arp track plays the top note, the harmony track the middle one
    for i, r in ipairs(({ { 2, 6, 10, 13 }, { 3, 6, 11, 14 }, { 2, 5, 10, 14 } })[shape]) do
      local v = (i % 2 == 1) and 48 or 38
      put(p, r0 + r, T.arp, c, I.arp, v); put(p, r0 + r, T.harm, b, I.arp, floor(v * 0.85))
      if r < 15 then put(p, r0 + r + 1, T.arp, OFF); put(p, r0 + r + 1, T.harm, OFF) end
    end
  end
end

------------------------------------------------------------------ melodies
-- A motif = rhythm + contour over two bars; the contour is in scale steps from the tonic of the key. When it is played over a
-- chord, the notes on strong beats move to the nearest chord tone and the others stay as passing notes: the line keeps
-- its shape, follows the harmony, and is easy to remember.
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
-- the hook of the chorus: fewer, longer notes
local HOOKS = {
  { 0, 6, 12, 16, 24 }, { 0, 8, 12, 16, 22, 24 }, { 0, 4, 8, 16, 20, 24 }, { 0, 6, 8, 16, 22, 28 }, { 0, 12, 16, 20, 24 },
}
local RUNS = { { 0, 2, 3, 4, 6, 8, 10, 12, 14 }, { 0, 3, 6, 8, 11, 14 }, { 0, 1, 2, 3, 4, 8, 10, 12 }, { 0, 4, 6, 8, 9, 10, 11, 12 }, { 2, 4, 6, 8, 12, 14, 15 } }

local function makeMotif(rnd, hook)
  local rh = hook and HOOKS[rnd(1, #HOOKS)] or RHYTHMS[rnd(1, #RHYTHMS)]
  local st = hook and rnd(3, 5) or rnd(0, 4)
  local m, dir = {}, rnd() < 0.6 and 1 or -1
  for i, r in ipairs(rh) do
    m[i] = { r, st }
    if i == ceil(#rh / 2) then dir = -dir end                -- an arch: up then down, or the other way round
    local mv = ({ 1, 1, 1, 2, 0, 2, -1, 3 })[rnd(1, 8)] * dir
    if st + mv > 8 or st + mv < -2 then mv = -mv end
    st = st + mv
  end
  return m
end

-- the chord tone nearest to scale step st (chord on degree deg). Seventh chords leave the root to the bass; a song with a
-- melody filter (a pentatonic tune) takes only the chord tones that are in it
local KEY                    -- the song being written
local function chordTone(deg, st)
  local best, bd
  for o = -1, 2 do
    for _, c in ipairs(KEY.sevenths and { deg + 1, deg + 3, deg + 5 } or { deg - 1, deg + 1, deg + 3 }) do
      local d = abs(c + o * 7 - st)
      if KEY.melodyFilter then
        local ok = false
        for _, pc in ipairs(KEY.melodyFilter) do if SCALES[KEY.scale][c % 7 + 1] == pc then ok = true end end
        if not ok then d = d + 20 end
      end
      if not bd or d < bd then best, bd = c + o * 7, d end
    end
  end
  return best
end

-- the lead octave: the key note between F-4 and E-5, so melodies stay in the singing range
local function leadBase(spec)
  local oct = spec.leadOct
  while spec.tonic + 12 * oct > 64 do oct = oct - 1 end
  while spec.tonic + 12 * oct < 50 do oct = oct + 1 end
  return oct
end

-- four bars of melody: the motif, then its answer. variant 1 ends open (on the chord's fifth or third), 2 closes on the
-- root, 3 = 1 with ornaments, 4 = 2 with a higher answer. Returns the notes { r, note, len, step, bar }.
local function phrase(spec, prog, motif, variant, oct, rnd)
  local ev = {}
  for half = 0, 1 do
    for i, m in ipairs(motif) do
      local bar = half * 2 + floor(m[1] / 16)
      local deg, st = prog[bar + 1], m[2]
      if half == 1 and variant == 4 and i > #motif / 2 then st = st + 2 end
      local last = half == 1 and i == #motif
      if last then st = (variant % 2 == 0) and chordTone(deg, st) or chordTone(deg, st + 1) end
      if m[1] % 8 == 0 or last or i == 1 then st = chordTone(deg, st) end
      ev[#ev + 1] = { r = half * 32 + m[1], st = st, bar = bar + 1 }
    end
  end
  if variant >= 3 then
    -- ornaments: a passing note into some of the longer notes' followers
    local out = {}
    for i, e in ipairs(ev) do
      out[#out + 1] = e
      local nx = ev[i + 1]
      if nx and nx.r - e.r >= 4 and rnd() < 0.45 then
        local st = nx.st + ((nx.st >= e.st) and -1 or 1)
        out[#out + 1] = { r = nx.r - ((nx.r - e.r >= 6) and 2 or 1), st = st, bar = e.bar, soft = true }
      end
    end
    ev = out
  end
  for i, e in ipairs(ev) do
    e.note = snapTo(stepNote(spec, e.st, oct), spec.melodyFilter, spec.tonic)
    e.len = (ev[i + 1] and ev[i + 1].r or 64) - e.r
  end
  return ev
end

-- a solo: runs and leaps over four bars
local function soloLine(spec, prog, oct, rnd)
  local ev, st = {}, rnd(2, 5)
  for bar = 0, 3 do
    local run = RUNS[rnd(1, #RUNS)]
    local dir = rnd() < 0.5 and 1 or -1
    for _, r in ipairs(run) do
      if bar == 3 and r > 8 then break end
      if r % 8 == 0 then st = chordTone(prog[bar + 1], st) end
      ev[#ev + 1] = { r = bar * 16 + r, st = st, bar = bar + 1, soft = r % 4 ~= 0 }
      if rnd() < 0.2 then dir = -dir end
      if st + dir * 2 > 10 then dir = -1 elseif st + dir * 2 < -2 then dir = 1 end
      st = st + dir * (rnd() < 0.25 and 2 or 1)
    end
  end
  for i, e in ipairs(ev) do
    e.note = snapTo(stepNote(spec, e.st, oct), spec.melodyFilter, spec.tonic)
    e.len = (ev[i + 1] and ev[i + 1].r or 64) - e.r
  end
  return ev
end

local function playLine(p, ev, track, ins, vol)
  for _, e in ipairs(ev) do
    put(p, e.r, track, e.note, ins, floor(vol * ((e.r % 16 == 0) and 1.08 or e.soft and 0.7 or (e.r % 8 == 0) and 1 or 0.86)))
    if e.len > 6 then
      local off = e.r + min(e.len - 1, (e.len >= 14) and 14 or 10)
      if off < 64 then put(p, off, track, OFF) end
    end
  end
end

-- the chord tone 3..9 semitones under each melody note
local function harmonyOf(spec, prog, ev, oct)
  local out = {}
  for i, e in ipairs(ev) do
    local st = e.st - 2
    if e.r % 8 == 0 then st = chordTone(prog[e.bar], e.st - 3); if e.st - st < 2 then st = chordTone(prog[e.bar], e.st - 5) end end
    out[i] = { r = e.r, st = st, note = snapTo(stepNote(spec, st, oct), spec.melodyFilter, spec.tonic), len = e.len, soft = e.soft }
  end
  return out
end

-- the counter melody speaks where the lead holds a note or rests: two to four chord tones in eighths
local function answerOf(spec, prog, ev, oct, rnd)
  local out = {}
  for _, e in ipairs(ev) do
    if e.len >= 6 then
      local r, k = e.r + 4 - e.r % 2, 0
      local st = chordTone(prog[e.bar], e.st + 2)
      local dir = rnd() < 0.5 and 1 or -1
      while r < e.r + e.len and r < 64 and k < 4 do
        local deg = prog[floor(r / 16) + 1]
        st = chordTone(deg, st)
        out[#out + 1] = { r = r, st = st, note = snapTo(stepNote(spec, st, oct), spec.melodyFilter, spec.tonic), len = 2, soft = k % 2 == 1 }
        st = st + dir * 2; r = r + 2; k = k + 1
      end
      if #out > 0 then out[#out].len = 8 end
    end
  end
  return out
end

------------------------------------------------------------------ mix: every track is measured alone and set to its level

local SR = 22050
local function biquad(b0, b1, b2, a0, a1, a2)
  b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
  local x1, x2, y1, y2 = 0, 0, 0, 0
  return function(x) local y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2; x2, x1, y2, y1 = x1, x, y1, y; return y end
end
-- an ear-like weighting: no deep bass, a lift above 1.5 kHz (as tools/level_presets.lua)
local function weighting()
  local w = 2 * math.pi * 60 / SR
  local c, al = math.cos(w), math.sin(w) / 1.414
  local hp = biquad((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al)
  local A = 10 ^ (4 / 40); w = 2 * math.pi * 1500 / SR
  c = math.cos(w); local q = 2 * math.sqrt(A) * math.sin(w) / 1.414
  local sh = biquad(A * ((A + 1) + (A - 1) * c + q), -2 * A * ((A - 1) + (A + 1) * c), A * ((A + 1) + (A - 1) * c - q),
    (A + 1) - (A - 1) * c + q, 2 * ((A - 1) - (A + 1) * c), (A + 1) - (A - 1) * c - q)
  return function(x) return sh(hp(x)) end
end

-- loudness of track c alone (dB): the loudest tenth of its 0.1 s blocks, over up to three patterns it plays the most in
local function trackLevel(s, c)
  local pats = {}
  for _, i in ipairs(s.order) do
    if not pats[i] then
      local n = 0
      for _, row in pairs(s.patterns[i].data) do local cell = row[c]; if cell and cell.note and cell.note ~= OFF then n = n + 1 end end
      pats[i] = n
    end
  end
  local list = {}
  for i, n in pairs(pats) do if n > 0 then list[#list + 1] = i end end
  if #list == 0 then return nil end
  table.sort(list, function(a, b) if pats[a] ~= pats[b] then return pats[a] > pats[b] end return a < b end)
  -- a song of only this track: nothing else has to be rendered
  local order, patterns = s.order, s.patterns
  s.order, s.patterns = {}, {}
  for i = 1, min(3, #list) do
    s.order[i] = i
    local p = Song.getPattern(s, i)
    for r, row in pairs(patterns[list[i]].data) do if row[c] then p.data[r] = p.data[r] or {}; p.data[r][c] = row[c] end end
  end
  math.randomseed(7)
  local e = Engine.new(s, SR)
  e.solo[c] = true
  e:play("song", 1)
  local L, R, wl, wr, blocks = {}, {}, weighting(), weighting(), {}
  while e.playing and not e.looped do
    e:mix(L, R, 2205)
    local a = 0
    for j = 1, 2205 do local x, y = wl(L[j]), wr(R[j]); a = a + x * x + y * y end
    blocks[#blocks + 1] = a / 2205
  end
  s.order, s.patterns = order, patterns
  table.sort(blocks, function(a, b) return a > b end)
  local n, a = max(1, floor(#blocks / 10)), 0
  for i = 1, n do a = a + blocks[i] end
  return 10 * math.log10(a / n + 1e-12)
end

-- want = { [track] = dB }; tracks that cannot reach their level with volume 64 get louder notes, then a make-up EQ
local LIMITED = {}
local function mixTracks(s, want)
  local tr = s.tracks
  local boosted = {}
  for pass = 1, 3 do
    local need, top = {}, 1
    LIMITED.track = nil
    for c = 1, Song.NUM_CH do
      local db = want[c] and trackLevel(s, c)
      if db then
        local v = max(1, tr[c].vol) * 10 ^ ((want[c] - db) / 20)
        if v > 64 then
          -- louder notes first (up to volume 64)
          local loud, seen = 1, {}
          for _, p in pairs(s.patterns) do for _, row in pairs(p.data) do loud = max(loud, row[c] and row[c].vol or 0) end end
          local g = min(v / 64, 64 / loud)
          if g > 1.02 then
            for _, p in pairs(s.patterns) do for _, row in pairs(p.data) do
              local cell = row[c]
              if cell and cell.vol and not seen[cell] then seen[cell] = true; cell.vol = min(64, floor(cell.vol * g + 0.5)) end
            end end
            v = v / g
          end
        end
        if v > 66 and pass == 1 then
          local used = {}
          for _, p in pairs(s.patterns) do for _, row in pairs(p.data) do local cell = row[c]; if cell and cell.ins then used[cell.ins] = true end end end
          for i in pairs(used) do
            local it = s.instruments[i]
            if not boosted[i] then
              boosted[i] = true
              local g = floor(50 + min(12, 20 * math.log10(v / 60)) * 100 / 24 + 0.5)
              local ls = { it }
              for _, l in pairs(it.layers or {}) do if l.on then ls[#ls + 1] = l end end
              for _, l in ipairs(ls) do
                l.afx = l.afx or Song.defaultAfx()
                if l.afx[Song.NUM_AFX].type == "off" then
                  local eq = Song.newAfx("eq"); eq.mix, eq.p1, eq.p2, eq.p3, eq.p4 = 100, g, g, g, 50
                  local at = Song.NUM_AFX
                  while at > 1 and l.afx[at - 1].type == "off" do at = at - 1 end
                  l.afx[at] = eq                       -- after the other effects, so their sound stays
                end
              end
            end
          end
          v = 60
        end
        -- a track that still cannot reach its level stays a little short; it never pulls the others down
        need[c] = v
        if v / 64 > top then top = v / 64; LIMITED.track, LIMITED.db = c, 20 * math.log10(top) end
      end
    end
    for c, v in pairs(need) do tr[c].vol = max(1, min(64, floor(v + 0.5))) end
  end
end

-- dB per role, before the whole mix is brought to its peak
local MIX = { kick = -15, snare = -14.5, hat = -23.5, perc = -23, crash = -20, tom = -17, bass = -17, pad1 = -26, pad2 = -26.5, pad3 = -26,
  arp = -23.5, lead = -17, counter = -23, harm = -24.5, fx = -23 }

------------------------------------------------------------------ arrangement

-- lead: which motif; counter / harm: the answering line and the second voice; sweep: the track filter opens over the section
local SECTIONS = {
  intro  = { prog = "A", drums = 1, pad = 40, sweep = true },
  verse  = { prog = "A", drums = 2, bass = true, pad = 34, arp = 1, lead = "A" },
  verse2 = { prog = "A", drums = 2, bass = true, pad = 34, arp = 2, lead = "A", counter = true },
  build  = { prog = "B", drums = 2, bass = true, pad = 38, arp = 3, lead = "B", fx = true, sweep = true },
  chorus = { prog = "C", drums = 3, bass = true, pad = 42, arp = 1, high = true, lead = "C", counter = true, harm = true, crash = true, busy = true },
  breakd = { prog = "A", drums = 0, pad = 42, lead = "alt" },
  solo   = { prog = "B", drums = 3, bass = true, pad = 34, arp = 2, lead = "solo", crash = true, busy = true },
  outro  = { prog = "A", drums = 1, bass = true, pad = 40, arp = 1 },
}
-- the variant each pattern of a section plays: 1 open, 2 closed, 3 / 4 the same with ornaments
local VARIANTS = { [2] = { 1, 2 }, [4] = { 1, 2, 3, 4 } }

-- genres of songs 01..12 (13..24 are Ambient, 25..36 Synthwave)
local GENRE = { ["Dragon's Dawn"] = "Synthwave", ["Ember March"] = "Orchestral", ["Chip Hoard"] = "Chiptune",
  ["Glass Caverns"] = "Ambient", ["FM Nights"] = "Pop", ["Acid Wyrm"] = "Acid", ["Scales of Gold"] = "Funk",
  ["Cloud Temple"] = "World", ["Iron Wings"] = "Rock", ["Midnight Organ"] = "Jazz", ["Starfall"] = "Trance",
  ["Last Flame"] = "Ballad" }
-- the last chorus of these songs goes up a tone (or a semitone)
local LIFT = { ["Ember March"] = 2, ["Chip Hoard"] = 2, ["FM Nights"] = 1, ["Iron Wings"] = 2, ["Starfall"] = 2, ["Last Flame"] = 2,
  ["Ocean Drive 86"] = 2, ["Turbo Knight"] = 1, ["Starfighter"] = 2, ["Retro Romance"] = 1, ["Final Run"] = 2 }

local function buildSong(spec)
  KEY = spec
  local s = Song.new()
  s.name = spec.name
  s.genre = spec.genre or GENRE[spec.name] or ""
  s.author = "DraconSynth"
  s.bpm, s.speed, s.step = spec.bpm, 6, 1
  for i = 1, Song.MAX_INS do s.instruments[i] = Song.newInstrument("square", "Empty") end
  -- a crash and toms of their own for the section starts and the fills
  local chip = spec.drums == "chip"
  local sw = spec.genre == "Synthwave"
  if not spec.kit and (spec.ins.perc or ""):find("Crash") then spec.ins.perc = sw and "Open Hat 84" or "Open Hat" end
  spec.ins.crash = spec.ins.crash or (sw and "Crash 84") or (not chip and "Crash") or nil
  spec.ins.tom = spec.ins.tom or (sw and "Electro Tom") or (not chip and "Tom") or nil
  local I = makeInstruments(spec, s)
  local rnd = rng(spec.seed)
  local motifs = { A = makeMotif(rnd), B = makeMotif(rnd), C = makeMotif(rnd, true), alt = makeMotif(rnd, true) }
  local base = leadBase(spec)

  -- one pattern per (section, variant, first / last of its section, key)
  local cache, nPat = {}, 0
  local function pattern(sec, variant, first, last, lift)
    local S = SECTIONS[sec]
    first = first and S.crash
    local key = sec .. variant .. (first and "F" or "") .. (last and "L" or "") .. (lift or 0)
    if cache[key] then return cache[key] end
    nPat = nPat + 1
    local p = Song.getPattern(s, nPat)
    local tonic = spec.tonic
    spec.tonic = tonic + (lift or 0)
    rnd = rng(spec.seed * 31 + variant * 7 + #sec * 131 + sec:byte(1))
    local prog = spec.prog[S.prog]
    local used = {}
    local function mark(...) for _, t in ipairs({ ... }) do used[t] = true end end
    local prev
    for bar = 0, 3 do
      local deg, nextDeg = prog[bar + 1], prog[bar + 2] or prog[1]
      local lev = S.drums
      if sec == "intro" and variant == 2 and bar >= 2 then lev = 2 end          -- the drums come in before the verse
      if lev > 0 then
        drumBar(p, bar, spec, I, lev, (last and "big") or (variant % 2 == 0 and "small"), rnd)
        mark(T.kick, T.snare, T.hat, T.perc, T.tom)
      end
      if S.bass then bassBar(p, bar, spec, I, deg, nextDeg, S.busy, rnd); mark(T.bass) end
      if I.pad then
        prev = voiceLead(spec, deg, prev, 57)
        padBar(p, bar, spec, I, prev, S.pad); mark(T.pad1, T.pad2, T.pad3)
      end
      if spec.arp and (S.arp or (sec == "intro" and variant == 2) or (sec == "breakd" and variant == 2)) then
        arpBar(p, bar, spec, I, deg, ((S.arp or 1) + variant - 2) % 3 + 1, S.high and bar % 2 == 1)
        mark(T.arp); if spec.arp == "stab" then mark(T.harm) end
      end
    end
    if S.lead then
      local ins = (S.lead == "alt" and I.alt) or (S.lead == "solo" and (variant > 2 and I.alt or I.lead)) or I.lead
      if ins then
        local ev = S.lead == "solo" and soloLine(spec, prog, base, rnd) or phrase(spec, prog, motifs[S.lead], variant, base, rnd)
        playLine(p, ev, T.lead, ins, 48); mark(T.lead)
        if S.harm and spec.arp ~= "stab" then playLine(p, harmonyOf(spec, prog, ev, base), T.harm, ins, 40); mark(T.harm) end
        if S.counter and I.counter then playLine(p, answerOf(spec, prog, ev, base, rnd), T.counter, I.counter, 42); mark(T.counter) end
      end
    end
    if S.fx and I.fx and last then put(p, 32, T.fx, stepNote(spec, 0, 4), I.fx, 44); mark(T.fx) end
    if first and I.crash then put(p, 0, T.crash, 36, I.crash, 50) end
    mark(T.crash)
    -- tracks this section leaves silent are released at its start
    for c = 1, Song.NUM_CH do if not used[c] then put(p, 0, c, OFF) end end
    -- the track filter of pads and arpeggio: opens over the intro and the build-up, open everywhere else
    for _, c in ipairs({ T.pad1, T.pad2, T.pad3, T.arp }) do
      local cells = S.sweep and { from = (variant == 1) and 0x58 or 0x90, to = (variant == 1) and 0x90 or 0xF0 }
      for r = 0, S.sweep and 60 or 0, 4 do
        local cell = Song.getCell(p, r, c)
        cell.fx, cell.fxp = "Z", cells and floor(cells.from + (cells.to - cells.from) * r / 60) or 0xFF
      end
    end
    spec.tonic = tonic
    cache[key] = nPat
    return nPat
  end

  -- the last pattern: one chord on the key note that rings out
  local function ending(lift)
    nPat = nPat + 1
    local p = Song.getPattern(s, nPat)
    local tonic = spec.tonic
    spec.tonic = tonic + (lift or 0)
    for c = 1, Song.NUM_CH do put(p, 0, c, OFF) end
    if I.kick then put(p, 0, T.kick, drumNote(spec, "kick"), I.kick, 56) end
    if I.crash then put(p, 0, T.crash, 36, I.crash, 44) end
    if I.bass then put(p, 0, T.bass, stepNote(spec, 0, spec.tonic >= 5 and 1 or 2), I.bass, 50); put(p, 24, T.bass, OFF) end
    if I.pad then padBar(p, 0, spec, I, voiceLead(spec, 1, nil, 57), 42) end
    if I.lead then put(p, 0, T.lead, stepNote(spec, 0, base), I.lead, 44); put(p, 24, T.lead, OFF) end
    for _, c in ipairs({ T.pad1, T.pad2, T.pad3 }) do Song.getCell(p, 0, c).fx, Song.getCell(p, 0, c).fxp = "Z", 0xFF; put(p, 32, c, OFF) end
    spec.tonic = tonic
    return nPat
  end

  local patSec = 64 * s.speed * 2.5 / s.bpm
  local plan = { { "intro", 2 }, { "verse", 4 }, { "build", 2 }, { "chorus", 4 }, { "breakd", 2 }, { "verse2", 4 }, { "build", 2 }, { "chorus", 4 } }
  local function count() local n = 0; for _, x in ipairs(plan) do n = n + x[2] end; return n end
  -- grow the middle until the song lasts more than 6 minutes; it always ends on a chorus
  local cycle = { { "solo", 4 }, { "breakd", 2 }, { "build", 2 }, { "chorus", 4 } }
  repeat
    for _, x in ipairs(cycle) do plan[#plan + 1] = { x[1], x[2] } end
  until (count() + 3) * patSec >= MIN_SECONDS
  plan[#plan + 1] = { "outro", 2 }
  local lift = LIFT[spec.name]
  local order = {}
  for i, x in ipairs(plan) do
    local up = lift and i >= #plan - 1 and lift or nil
    local nxt = plan[i + 1] and plan[i + 1][1]
    local big = nxt == "chorus" or nxt == "solo" or nxt == "build"
    for j, v in ipairs(VARIANTS[x[2]]) do order[#order + 1] = pattern(x[1], v, j == 1, big and j == x[2], up) end
  end
  order[#order + 1] = ending(lift)
  s.order = order

  -- mixer: places and echoes; the volumes come from mixTracks
  local tr = s.tracks
  for c = 1, Song.NUM_CH do tr[c].vol = 50 end
  tr[T.hat].pan, tr[T.perc].pan, tr[T.crash].pan, tr[T.tom].pan = 7, -9, -6, 5
  tr[T.pad1].pan, tr[T.pad3].pan = -18, 18
  for _, c in ipairs({ T.pad1, T.pad2, T.pad3 }) do tr[c].send = 14 end
  tr[T.arp].pan, tr[T.arp].send = 14, 28
  tr[T.lead].send = 24
  tr[T.counter].pan, tr[T.counter].send = -16, 34
  tr[T.harm].pan, tr[T.harm].send = 12, 20
  tr[T.fx].send = 36
  s.master = { delay = spec.delay or 18, fb = 36, wet = 50 }
  local want = {}
  for role, t in pairs(T) do want[t] = MIX[role] + ((spec.mix or {})[role] or 0) end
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
  return s, want
end

------------------------------------------------------------------ the ambient songs (13..24)

-- prog: 4 chords (scale degrees) per section, two chords per pattern (each lasts 2 bars);
-- roles: drone (held pedal), pad (chords), tex (texture bed), bells (sparse notes), lead (slow melody),
-- pulse (one note per chord, the preset moves by itself), scape (soundscape swells), shimmer (high notes)
local AMBIENT = {
  { file = "13 Lantern Drift", name = "Lantern Drift", bpm = 66, tonic = 5, scale = "lydian", seed = 1301,
    prog = { A = { 1, 2, 1, 5 }, B = { 4, 2, 6, 5 }, C = { 1, 3, 2, 5 } },
    ins = { drone = "Deep Ocean", pad = "Aurora Pad", tex = "Shimmer Dust", bells = "Lantern Bells", lead = "Glass Harmonics",
      pulse = "Sonar Pulse", scape = "Mountain Echo", shimmer = "Halo" },
    user = { { name = "Lantern Bells", from = "Frozen Time", set = { transpose = 12, d = 4000, s = 20 },
      rack = { fx = { { "delay", 30, 67, 60, 55, 100 }, { "reverb", 50, 95, 35, 100, 25 } } } } } },
  { file = "14 Frost Hollow", name = "Frost Hollow", bpm = 60, tonic = 4, scale = "minor", seed = 1402,
    prog = { A = { 1, 6, 1, 7 }, B = { 6, 4, 1, 5 }, C = { 4, 6, 3, 7 } },
    ins = { drone = "Monolith", pad = "Frozen Lake", tex = "Frost Crackle", bells = "Wind Chimes Bed", lead = "Moonlit Voices",
      scape = "Arctic Night", shimmer = "Starlight Veil" },
    user = { { name = "Ice Voices", from = "Moonlit Voices", set = { cut = 60, a = 1800 },
      rack = { lfo = { [1] = { "sine", 12 } }, mod = { { "lfo1", "wtpos", 30 } } } } },
    roleUser = { lead = "Ice Voices" } },
  { file = "15 Nebula Garden", name = "Nebula Garden", bpm = 72, tonic = 9, scale = "dorian", seed = 1503,
    prog = { A = { 1, 4, 1, 4 }, B = { 7, 4, 5, 1 }, C = { 3, 4, 7, 1 } },
    ins = { drone = "Cosmic Drift", pad = "Nebula", tex = "Granular Mist", bells = "Pulse Chimes", lead = "Celestial",
      pulse = "Deep Pulse", scape = "Deep Space", shimmer = "Glass Rain" },
    user = { { name = "Garden Bells", from = "Pulse Chimes", set = { transpose = 12, r = 3500 },
      rack = { lfo = { [1] = { "square", 50, sync = "1/16" } }, mod = { { "lfo1", "level", -35 } } } } },
    roleUser = { bells = "Garden Bells" } },
  { file = "16 Sunken Temple", name = "Sunken Temple", bpm = 58, tonic = 1, scale = "phrygian", seed = 1604,
    prog = { A = { 1, 2, 1, 7 }, B = { 6, 2, 1, 1 }, C = { 4, 2, 6, 7 } },
    ins = { drone = "Sunken Temple", pad = "Sacred Drone", tex = "Whisper Field", bells = "Temple Fog", lead = "Haunted Choir",
      scape = "Underwater", shimmer = "Bubble Stream" },
    user = { { name = "Deep Choir", from = "Haunted Choir", set = { transpose = -12, a = 2500 } } },
    roleUser = { lead = "Deep Choir" } },
  { file = "17 Ember Sleep", name = "Ember Sleep", bpm = 64, tonic = 2, scale = "minor", seed = 1705,
    prog = { A = { 1, 7, 6, 7 }, B = { 4, 5, 1, 1 }, C = { 6, 3, 4, 5 } },
    ins = { drone = "Wyrm Slumber", pad = "Warm Blanket", tex = "Tape Haze", bells = "Cave Drips", lead = "Ember Reed",
      pulse = "Deep Pulse", scape = "Volcanic Rumble", shimmer = "Gilded Drift" },
    user = { { name = "Ember Reed", from = "Hollow Reed Pad", set = { a = 500, cut = 50 },
      rack = { lfo = { [1] = { "sine", 64, delay = 500, fade = 900 } }, mod = { { "lfo1", "fine", 8 } },
        fx = { { "chorus", 40, 20, 45, 35, 90 }, { "delay", 22, 67, 50, 50, 100 }, { "reverb", 40, 85, 45, 100, 15 } } } } } },
  { file = "18 Glass Cathedral", name = "Glass Cathedral", bpm = 70, tonic = 7, scale = "major", seed = 1806,
    prog = { A = { 1, 4, 1, 5 }, B = { 6, 4, 2, 5 }, C = { 4, 5, 3, 6 } },
    ins = { drone = "Cathedral Air", pad = "Ether Organ", tex = "Crystal Grains", bells = "Floating City", lead = "Lotus",
      scape = "Sky Cathedral", shimmer = "Celestial Gate" },
    user = { { name = "Glass Lotus", from = "Lotus", set = { a = 600 },
      rack = { fx = { { "chorus", 40, 20, 45, 35, 90 }, { "delay", 28, 58, 60, 50, 100 }, { "reverb", 50, 95, 35, 100, 25 } } } } },
    roleUser = { lead = "Glass Lotus" } },
  { file = "19 Desert Stars", name = "Desert Stars", bpm = 62, tonic = 11, scale = "harmonic", seed = 1907,
    prog = { A = { 1, 1, 6, 5 }, B = { 4, 6, 5, 1 }, C = { 6, 5, 4, 5 } },
    ins = { drone = "Ritual Drone", pad = "Solar Wind", tex = "Shifting Sands", bells = "Rain on Tin", lead = "Distant Voices",
      pulse = "Pulse Field", scape = "Desert Night", shimmer = "Starlight Veil" },
    user = { { name = "Dune Drone", from = "Ritual Drone", set = { cut = 40 }, rack = { lfo = { [1] = { "sine", 8 }, [2] = { "smooth", 20 } },
      mod = { { "lfo2", "pan", 30 } } } } },
    roleUser = { drone = "Dune Drone" } },
  { file = "20 Ocean Memory", name = "Ocean Memory", bpm = 68, tonic = 3, scale = "major", seed = 2008,
    prog = { A = { 1, 5, 6, 4 }, B = { 4, 1, 2, 5 }, C = { 6, 4, 1, 5 } },
    ins = { drone = "Abyss", pad = "Velvet Dusk", tex = "Ocean Waves", bells = "Wind Chimes Bed", lead = "Soft Focus",
      pulse = "Sonar Pulse", scape = "Underwater", shimmer = "Liquid Light" },
    user = { { name = "Tide Pad", from = "Velvet Dusk", set = { cut = 45 },
      rack = { lfo = { [1] = { "sine", 18 } }, mod = { { "lfo1", "cut", 15 }, { "lfo1", "level", -15 } } } } },
    roleUser = { pad = "Tide Pad" } },
  { file = "21 Iron Sky", name = "Iron Sky", bpm = 76, tonic = 0, scale = "minor", seed = 2109,
    prog = { A = { 1, 6, 7, 1 }, B = { 4, 6, 5, 5 }, C = { 6, 7, 1, 1 } },
    ins = { drone = "Starship Hum", pad = "Silk Supersaw", tex = "Circuit Hum", bells = "Fractured Glass", lead = "Phantom",
      pulse = "Clockwork Haze", scape = "Lost Signal", shimmer = "Coil Whine" },
    user = { { name = "Iron Phantom", from = "Phantom", set = { a = 400 },
      rack = { fx = { { "flanger", 35, 10, 55, 60, 30 }, { "delay", 25, 58, 55, 45, 100 }, { "reverb", 42, 85, 45, 100, 15 } } } } },
    roleUser = { lead = "Iron Phantom" } },
  { file = "22 Northern Lights", name = "Northern Lights", bpm = 70, tonic = 6, scale = "dorian", seed = 2210,
    prog = { A = { 1, 4, 3, 4 }, B = { 7, 1, 4, 5 }, C = { 3, 4, 5, 1 } },
    ins = { drone = "Ancient Hall", pad = "Northern Lights", tex = "Hollow Wind", bells = "Frozen Time", lead = "Elysium",
      scape = "Aurora Borealis", shimmer = "Halo" },
    user = { { name = "Polar Bells", from = "Frozen Time", set = { transpose = 12, d = 3000 } } },
    roleUser = { bells = "Polar Bells" } },
  { file = "23 Forest of Dreams", name = "Forest of Dreams", bpm = 64, tonic = 2, scale = "lydian", seed = 2311,
    prog = { A = { 1, 2, 5, 1 }, B = { 6, 2, 4, 5 }, C = { 1, 3, 4, 2 } },
    ins = { drone = "Ancient Forest", pad = "Dreamer", tex = "Rustling Leaves", bells = "Pulse Chimes", lead = "Opal",
      pulse = "Breathing Pad", scape = "Forest Dawn", shimmer = "Gilded Drift" },
    user = { { name = "Dream Opal", from = "Opal", set = { a = 500 },
      rack = { lfo = { [1] = { "sine", 64, delay = 600, fade = 1000 } }, mod = { { "lfo1", "fine", 8 } } } } },
    roleUser = { lead = "Dream Opal" } },
  { file = "24 Last Horizon", name = "Last Horizon", bpm = 56, tonic = 9, scale = "minor", seed = 2412,
    prog = { A = { 1, 6, 4, 5 }, B = { 6, 7, 1, 1 }, C = { 4, 5, 6, 7 } },
    ins = { drone = "Dragon's Lair", pad = "Infinite Horizon", tex = "Static Bloom", bells = "Horizon Bell", lead = "Wyrmsong",
      scape = "Eclipse", shimmer = "Last Light" },
    user = { { name = "Horizon Bell", from = "Frozen Time", set = { d = 5000, s = 30 },
      rack = { fx = { { "delay", 35, 67, 65, 50, 100 }, { "reverb", 55, 98, 40, 100, 30 } } } } } },
}

local AT = { drone1 = 1, drone2 = 2, pad1 = 3, pad2 = 4, pad3 = 5, tex = 6, bells = 7, lead = 8, pulse = 9, scape = 10, shimmer = 11 }
-- dB per role (mixTracks)
local AMIX = { drone1 = -20, drone2 = -23, pad1 = -22, pad2 = -23, pad3 = -22, tex = -25, bells = -20, lead = -18, pulse = -22, scape = -21, shimmer = -24 }
local AMB_SECTIONS = {
  intro = { prog = "A", drone = true, tex = 0.8, scape = true },
  rise  = { prog = "A", drone = true, tex = 0.7, pad = 0.7 },
  bloom = { prog = "B", pad = 0.85, bells = true, lead = true, pulse = true, tex = 0.5 },
  drift = { prog = "A", drone = true, pad = 0.8, bells = true, shimmer = true, tex = 0.7 },
  peak  = { prog = "C", pad = 1, bells = true, lead = true, pulse = true, shimmer = true, scape = true, tex = 0.5 },
  fade  = { prog = "A", drone = true, tex = 0.8, pad = 0.6 },
}
-- slow melody rhythms over one pattern (rows 0..63), held long
local SLOW = { { 0, 12, 24, 40 }, { 4, 20, 32, 52 }, { 0, 16, 28, 36, 48 }, { 8, 24, 40, 56 }, { 0, 20, 36, 44 } }

local function buildAmbient(spec)
  KEY = spec
  local s = Song.new()
  s.name, s.author, s.genre = spec.name, "DraconSynth", "Ambient"
  s.bpm, s.speed, s.step = spec.bpm, 6, 1
  for i = 1, Song.MAX_INS do s.instruments[i] = Song.newInstrument("square", "Empty") end
  local made = {}
  for _, u in ipairs(spec.user or {}) do
    local it = Presets.make(assert(Presets.find(u.from), "no factory preset " .. u.from))
    applySet(it, u)
    if u.rack then applyRack(it, u.rack) end
    it.name = u.name
    made[u.name] = it
    s.presets[#s.presets + 1] = Song.copyInstrument(it)
  end
  local I, n = {}, 0
  for _, role in ipairs({ "drone", "pad", "tex", "bells", "lead", "pulse", "scape", "shimmer" }) do
    local name = (spec.roleUser or {})[role] or spec.ins[role]
    if name then
      n = n + 1
      s.instruments[n] = made[name] and Song.copyInstrument(made[name]) or Presets.make(assert(Presets.find(name), "no preset " .. name))
      I[role] = n
    end
  end
  -- note volume: a share of the instrument's own (levelled) volume
  local function V(role, f) return max(4, min(64, floor(s.instruments[I[role]].vol * f + 0.5))) end
  local rnd = rng(spec.seed)
  local base = spec.tonic + 60 > 66 and 4 or 5
  local leadM = {}
  for v = 1, 4 do leadM[v] = SLOW[(rnd(1, #SLOW) + v) % #SLOW + 1] end
  local themes = { rnd(0, 4), rnd(1, 5) }          -- where the melody of a section starts (scale step)

  local cache, nPat = {}, 0
  local function pattern(sec, variant, first)
    local key = sec .. variant .. (first and "F" or "")
    if cache[key] then return cache[key] end
    nPat = nPat + 1
    local p = Song.getPattern(s, nPat)
    local S = AMB_SECTIONS[sec]
    local prog = spec.prog[S.prog]
    local used = {}
    local function mark(t) used[t] = true end
    local half2 = (variant - 1) % 2
    local chords = { prog[half2 * 2 + 1], prog[half2 * 2 + 2] }
    rnd = rng(spec.seed * 17 + variant * 5 + #sec * 101 + sec:byte(1))
    if S.drone and I.drone then
      mark(AT.drone1); mark(AT.drone2)
      if first then
        put(p, 0, AT.drone1, stepNote(spec, 0, 2), I.drone, V("drone", 1))
        put(p, 0, AT.drone2, stepNote(spec, 4, 2), I.drone, V("drone", 0.7))
      end
    end
    if S.tex and I.tex then
      mark(AT.tex)
      if first then put(p, 0, AT.tex, stepNote(spec, 0, 4), I.tex, V("tex", S.tex)) end
    end
    if S.scape and I.scape then
      mark(AT.scape)
      if first then put(p, 0, AT.scape, stepNote(spec, 0, 3), I.scape, V("scape", 0.9)) end
    end
    local prevChord
    for half = 1, 2 do
      local r0, deg = (half - 1) * 32, chords[half]
      if S.pad and I.pad then
        prevChord = voiceLead(spec, deg, half == 2 and prevChord or nil, 56)
        for i, note in ipairs(prevChord) do
          put(p, r0, AT["pad" .. i], note, I.pad, V("pad", S.pad * (i == 2 and 0.85 or 1)))
          mark(AT["pad" .. i])
        end
      end
      if S.pulse and I.pulse then
        put(p, r0, AT.pulse, stepNote(spec, deg - 1, 3), I.pulse, V("pulse", 0.8)); mark(AT.pulse)
      end
      if S.bells and I.bells then
        mark(AT.bells)
        -- small falling or rising figures of chord tones, each note somewhere else between the speakers
        local tones = voicing(spec, deg, 72, 3)
        tones[4], tones[5] = tones[1] + 12, tones[2] + 12
        local r = r0 + 2 * rnd(0, 2)
        while r < r0 + 28 do
          local k, d, n = rnd(1, 5), rnd() < 0.6 and -1 or 1, rnd(1, 4)
          for q = 1, n do
            if r < r0 + 32 then put(p, r, AT.bells, tones[k], I.bells, V("bells", 0.85 - q * 0.12), "X", rnd(48, 208)) end
            k = (k + d - 1) % 5 + 1; r = r + ((n > 2) and 2 or 4)
          end
          r = r + ({ 4, 6, 8, 10 })[rnd(1, 4)]
        end
      end
      if S.shimmer and I.shimmer and rnd() < 0.7 then
        local tones = voicing(spec, deg, 84, 3)
        put(p, r0 + 16, AT.shimmer, tones[rnd(2, 3)], I.shimmer, V("shimmer", 0.6)); mark(AT.shimmer)
        put(p, r0 + 30, AT.shimmer, OFF)
      end
    end
    if S.lead and I.lead then
      mark(AT.lead)
      local rh = leadM[half2 + 1]                 -- the same rhythm comes back, so the melody is recognised
      local st = themes[half2 + 1]
      for i, r in ipairs(rh) do
        local deg = chords[r < 32 and 1 or 2]
        if r % 16 == 0 or i == #rh then st = chordTone(deg, st) end
        put(p, r, AT.lead, stepNote(spec, st, base), I.lead, V("lead", (r % 16 == 0) and 0.9 or 0.75))
        local nextR = rh[i + 1] or 64
        if nextR - r > 10 then put(p, nextR - 3, AT.lead, OFF) end
        local up = i <= #rh / 2
        st = st + ((variant > 2) and (up and 2 or -1) or (up and 1 or -2))
        if st > 7 then st = st - 3 elseif st < -2 then st = st + 3 end
      end
    end
    for c = 1, Song.NUM_CH do if not used[c] then put(p, 0, c, OFF) end end
    cache[key] = nPat
    return nPat
  end

  local patSec = 64 * s.speed * 2.5 / s.bpm
  local order = {}
  local function add(sec, k)
    for i = 1, k do order[#order + 1] = pattern(sec, i, i == 1) end
  end
  add("intro", 2); add("rise", 2); add("bloom", 4); add("drift", 2); add("peak", 4)
  local cycle = { { "drift", 2 }, { "bloom", 4 }, { "peak", 4 } }
  local k = 0
  while (#order + 2) * patSec < MIN_SECONDS + 15 do
    local c = cycle[k % #cycle + 1]
    add(c[1], c[2]); k = k + 1
  end
  add("fade", 2)
  s.order = order

  local tr = s.tracks
  tr[AT.drone1].pan, tr[AT.drone2].pan = -6, 6
  tr[AT.pad1].pan, tr[AT.pad3].pan = -16, 16
  tr[AT.tex].pan, tr[AT.bells].pan, tr[AT.shimmer].pan = -10, 12, -12
  for c = 1, 11 do tr[c].vol, tr[c].send = 54, 20 end
  tr[AT.bells].send, tr[AT.lead].send = 34, 24
  s.master = { delay = 24, fb = 45, wet = 50 }
  local want = {}
  for role, t in pairs(AT) do want[t] = AMIX[role] + ((spec.mix or {})[role] or 0) end
  return s, want
end

------------------------------------------------------------------ check: render, set levels, measure

-- every pattern once, in the order of the song (repeats sound the same); the length comes from the order list
local function render(s, limitSec)
  local order, once, seen = s.order, {}, {}
  for _, i in ipairs(order) do if not seen[i] then seen[i] = true; once[#once + 1] = i end end
  s.order = once
  math.randomseed(1)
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
  s.order = order
  return #order * 64 * s.speed * 2.5 / s.bpm, peak, math.sqrt(sumsq / max(1, frames))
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
        if it then for _, f in ipairs(it.afx or {}) do if f.type == "delay" or f.type == "reverb" or f.type == "hall" then own = true end end end
      end
    end
    if own then s.tracks[c].send = floor(s.tracks[c].send * 0.5) end
  end
end


------------------------------------------------------------------ layered sounds (presets_layered.lua) in the songs
-- role -> layered factory preset; kit = a layered drum kit for kick / snare / hats
local LAYERED = {
  ["01 Dragons Dawn"]   = { pad = "Aurora Stack", counter = "Ice Bells", alt = "Starlit Choir", kit = "House Kit" },
  ["02 Ember March"]    = { pad = "Film Strings", alt = "Royal Fanfare", bass = "Tuba Floor" },
  ["03 Chip Hoard"]     = { lead = "Chip Lead Stack", bass = "Chip Bass Stack" },   -- its own chip drums stay
  ["04 Glass Caverns"]  = { pad = "Glass Garden", counter = "Crystal Bowls", bass = "Trap Sub Stack" },
  ["05 FM Nights"]      = { pad = "Velvet Horizon", bass = "FM Slap Layers", alt = "Tine EP Stack" },
  ["06 Acid Wyrm"]      = { pad = "Phase Weave", kit = "Techno Kit" },      -- its own Wyrm 303 bass stays
  ["07 Scales of Gold"] = { pad = "Gospel Stack", kit = "Breakbeat Kit" },   -- its own Gold Slap bass stays
  ["08 Cloud Temple"]   = { pad = "Cathedral Breath", counter = "Temple Bells", alt = "Monks" },
  ["09 Iron Wings"]     = { pad = "Polysynth Brass", lead = "Hero Lead", kit = "80s Machine Kit" },
  ["10 Midnight Organ"] = { pad = "Jazz Layers", bass = "Upright Bass Duo" },   -- its own brush snare stays
  ["11 Starfall"]       = { lead = "Supersaw Lead", counter = "Celesta Dream", kit = "House Kit" },
  ["12 Last Flame"]     = { pad = "Epic Strings", alt = "Epic Horns", counter = "Glock Stack", fx = "Hope Swell" },
  ["13 Lantern Drift"]  = { shimmer = "Music Box Layers" },
  ["14 Frost Hollow"]   = { bells = "Ice Bells" },
  ["15 Nebula Garden"]  = { scape = "Spiral Galaxy" },
  ["16 Sunken Temple"]  = { bells = "Gamelan Ensemble" },
  ["17 Ember Sleep"]    = { pad = "Woolen Blanket" },
  ["18 Glass Cathedral"] = { bells = "Church Carillon" },
  ["19 Desert Stars"]   = { pad = "Silk Road Pad", scape = "Shifting Dunes" },
  ["20 Ocean Memory"]   = { bells = "Wind Chimes", scape = "Tidal Layers" },
  ["21 Iron Sky"]       = { scape = "Dark Drone Stack" },
  ["22 Northern Lights"] = { pad = "Northern Motion", lead = "Angels" },
  ["23 Forest of Dreams"] = { lead = "Voices of Dawn" },
  ["24 Last Horizon"]   = { scape = "Orbit Layers" },
  ["25 Neon Highway"]   = { pad = "Dream Machine", kit = "Synthwave Kit" },
  ["26 Midnight Drive"] = { bass = "Synthwave Stack", pad = "Velvet Horizon" },
  ["27 Chrome Sunset"]  = { pad = "Synth Brass Wall", kit = "Synthwave Kit" },
  ["28 Laser Grid"]     = { lead = "Laser Lead Stack", kit = "Electro Kit" },
  ["29 Ocean Drive 86"] = { pad = "Synth Strings 80", alt = "Suitcase EP" },
  ["30 Hologram Heart"] = { pad = "Crystal Canopy", counter = "Music Box Layers" },
  ["31 Turbo Knight"]   = { bass = "Fat Moog Stack", kit = "80s Machine Kit" },
  ["32 Velvet Night"]   = { pad = "Warm Ensemble" },   -- its own Velvet Sax stays
  ["33 Arcade Dreams"]  = { lead = "Chip Lead Stack", counter = "Toy Piano Layers" },
  ["34 Starfighter"]    = { pad = "Sunrise Brass", kit = "Synthwave Kit" },
  ["35 Retro Romance"]  = { pad = "Moonlit Strings", lead = "Whistle Lead" },
  ["36 Final Run"]      = { pad = "Aurora Stack", lead = "Octave Lead", kit = "Synthwave Kit" },
}
for _, set in ipairs({ SONGS, AMBIENT, SYNTHWAVE }) do
  for _, spec in ipairs(set) do
    for role, name in pairs(LAYERED[spec.file] or {}) do
      if role == "kit" then spec.kit = name else spec.ins[role] = name end
    end
  end
end

local jobs = {}
local ONLY = arg[3]        -- a song number ("07"): write only this one (tools/make_demos.sh runs many at once)
if WHICH == "all" or WHICH == "classic" then for _, spec in ipairs(SONGS) do jobs[#jobs + 1] = { spec, buildSong } end end
if WHICH == "all" or WHICH == "ambient" then for _, spec in ipairs(AMBIENT) do jobs[#jobs + 1] = { spec, buildAmbient } end end
if WHICH == "all" or WHICH == "synthwave" then
  for _, spec in ipairs(SYNTHWAVE) do
    spec.genre = "Synthwave"
    jobs[#jobs + 1] = { spec, buildSong }
  end
end
-- demos saved over in the app's developer mode are listed in demos/edited.txt: they are kept as they are
-- (FORCE=1 writes them again anyway)
local edited = {}
do
  local f = io.open(OUT .. "/edited.txt", "r")
  if f then for line in f:lines() do if line ~= "" then edited[line] = true end end; f:close() end
end
for _, job in ipairs(jobs) do
  local spec = job[1]
  if ONLY and spec.file:sub(1, 2) ~= ONLY then goto continue end
  if edited[spec.file .. ".dsy"] and os.getenv("FORCE") ~= "1" then
    print(string.format("%-20s kept (edited in developer mode; FORCE=1 to write it again)", spec.name))
    goto continue
  end
  local s, want = job[2](spec)
  trimSends(s)
  -- aim near the final level: every make-up EQ costs CPU on the Brick
  for c in pairs(want) do want[c] = want[c] + (job[2] == buildAmbient and 3.8 or -0.7) end
  mixTracks(s, want)
  -- the mix may not clip at the default master volume (0.45). The output is cut off at 1, so the true peak is measured
  -- with every track at a third of its volume, then all tracks are turned up or down together
  local vols, top = {}, 1
  for c = 1, Song.NUM_CH do vols[c] = s.tracks[c].vol; top = max(top, vols[c]); s.tracks[c].vol = vols[c] / 3 end
  local secs, peak, rms = render(s)
  local gain = min(0.85 / (peak * 3), 64 / top)
  for c = 1, Song.NUM_CH do s.tracks[c].vol = vols[c] > 0 and max(1, floor(vols[c] * gain + 0.5)) or 0 end
  peak, rms = peak * 3 * gain, rms * 3 * gain
  assert(secs >= 360, spec.name .. " is only " .. secs .. " s")
  local data = Song.serialize(s)
  assert(Song.deserialize(data), "round trip " .. spec.name)
  local f = assert(io.open(OUT .. "/" .. spec.file .. ".dsy", "w"))
  f:write(data); f:close()
  local used = {}
  for _, it in ipairs(s.instruments) do if it.name ~= "Empty" then used[#used + 1] = it.name end end
  print(string.format("%-20s %3d BPM  %d:%02d  %2d patterns  %2d orders  peak %.2f  rms %.3f  %d user presets  x%.2f %s [%s]",
    spec.name, spec.bpm, floor(secs / 60), floor(secs) % 60, #s.patterns, #s.order, peak, rms, #s.presets, gain, LIMITED.track and string.format("(track %d %.1f dB short)", LIMITED.track, LIMITED.db) or "", table.concat(used, ", ")))
  total = total + 1
  ::continue::
end
print(total .. " demo songs written to " .. OUT)
