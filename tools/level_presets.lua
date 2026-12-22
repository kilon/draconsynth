-- tools/level_presets.lua : measures every factory preset and writes gamedata/presets_levels.lua, so that all presets of a
-- category play equally loud (presets_polish.lua applies the factors).
-- Run from the repo root: luajit tools/level_presets.lua [passes]   (after changing presets, and after level_layered.lua)
-- The loudness is weighted like the ear (no deep bass, a lift above 1.5 kHz), over the loudest 0.4 s of a 2.5 s note
-- (drums: the loudest 0.1 s). Eight processes share the work.
package.path = "gamedata/?.lua;" .. package.path
local OUT = "gamedata/presets_levels.lua"
local PARTS = 8
local SR = 22050
local TARGET = { BASS = -16, ["SW BASS"] = -16, ["LAYERED BASS"] = -16, LEAD = -17, ["SW LEAD"] = -17, ["LAYERED LEADS"] = -17,
  PAD = -20, ["SW PAD"] = -20, ["LAYERED PADS"] = -20, AMBIENT = -20, TEXTURE = -20, SOUNDSCAPE = -19, MOTION = -18,
  STRINGS = -19, ["LAYERED STRINGS"] = -19, CHOIRS = -19, ORCHESTRA = -18, CINEMATIC = -17, FX = -19 }     -- the others: -17
local DRUM = { DRUMS = true, ["SW DRUMS"] = true, ["DRUM KITS"] = true, ["PERC KITS"] = true }
-- drums: a level each (hats sit far below the kick and the snare)
local DRUMT = { Kick = -13, ["808 Kick"] = -13, ["Retro Kick"] = -13, ["Punch Kick"] = -13, ["808 Boom"] = -13, Snare = -14, ["Gated Snare"] = -14,
  ["Linn Snare"] = -14, Clap = -15, ["Clap 84"] = -15, ["Big Clap"] = -15, ["Closed Hat"] = -23, ["Retro Hat"] = -23,
  ["Open Hat"] = -22, ["Open Hat 84"] = -22, Shaker = -23, ["Ride 84"] = -22, Crash = -19, ["Crash 84"] = -19 }
-- kits: one key and one level per layer (kick, snare / clap, closed hat, open hat; drum, wood, metal, shaker)
local KITS = { ["DRUM KITS"] = { { 36, -13 }, { 38, -14 }, { 42, -23 }, { 46, -22 } },
  ["PERC KITS"] = { { 36, -14 }, { 48, -15 }, { 57, -17 }, { 70, -22 } } }
local MELODIC = { { 18, -17 }, { 40, -17 }, { 60, -17 }, { 80, -17 } }        -- four zones of two octaves
local function keysOf(p) return (p.name == "Handpan" or p.name == "Steel Drums") and MELODIC or KITS[p.cat] end
local BASS = { BASS = true, ["SW BASS"] = true, ["LAYERED BASS"] = true }

local function target(p) return DRUMT[p.name] or (p.name == "Digital Arp" and -20) or (DRUM[p.cat] and -15) or TARGET[p.cat] or -17 end

local function biquad(b0, b1, b2, a0, a1, a2)
  b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
  local x1, x2, y1, y2 = 0, 0, 0, 0
  return function(x)
    local y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
    x2, x1, y2, y1 = x1, x, y1, y
    return y
  end
end
local function highpass(f)
  local w = 2 * math.pi * f / SR
  local c, al = math.cos(w), math.sin(w) / 1.414
  return biquad((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al)
end
local function shelf(f, db)
  local A, w = 10 ^ (db / 40), 2 * math.pi * f / SR
  local c, q = math.cos(w), 2 * math.sqrt(10 ^ (db / 40)) * math.sin(w) / 1.414
  return biquad(A * ((A + 1) + (A - 1) * c + q), -2 * A * ((A - 1) + (A + 1) * c), A * ((A + 1) + (A - 1) * c - q),
    (A + 1) - (A - 1) * c + q, 2 * ((A - 1) - (A + 1) * c), (A + 1) - (A - 1) * c - q)
end

local function measure(Presets, Song, Engine, i, key)
  local p = Presets.list[i]
  math.randomseed(1)
  local s = Song.new(); s.instruments[1] = Presets.make(i)
  local e = Engine.new(s, SR)
  local note = key or DRUM[p.cat] and 36 or BASS[p.cat] and 28 or 60
  local win, secs = math.floor(SR * (DRUM[p.cat] and 0.1 or 0.4)), 2.5
  e:trigger(e.voices[1], 1, note)
  local h1, h2, s1, s2 = highpass(60), highpass(60), shelf(1500, 4), shelf(1500, 4)
  local L, R, acc, n, best = {}, {}, 0, 0, 0
  for _ = 1, math.ceil(SR * secs / 256) do
    e:mix(L, R, 256)
    for j = 1, 256 do local a, b = s1(h1(L[j])), s2(h2(R[j])); acc = acc + a * a + b * b end
    n = n + 256
    if n >= win then best = math.max(best, acc / n); acc, n = 0, 0 end
  end
  return 10 * math.log10(best + 1e-12)
end

if arg[1] == "part" then
  local Song, Engine, Presets = require("song"), require("engine"), require("presets")
  local k = tonumber(arg[2])
  for i, p in ipairs(Presets.list) do
    if i % PARTS == k and KITS[p.cat] then
      for j, d in ipairs(keysOf(p)) do
        print(string.format("%.2f\t%.2f\t%s#%d", measure(Presets, Song, Engine, i, d[1]), d[2], p.name, j))
      end
    elseif i % PARTS == k then
      -- the louder of two keys an octave apart (layers and key zones differ over the keyboard)
      local db = measure(Presets, Song, Engine, i)
      if not DRUM[p.cat] then db = math.max(db, measure(Presets, Song, Engine, i, BASS[p.cat] and 40 or 48)) end
      print(string.format("%.2f\t%.2f\t%s", db, target(p), p.name))
    end
  end
  return
end

local levels = {}
local ok, old = pcall(dofile, OUT)
if ok and type(old) == "table" then levels = old end
for pass = 1, tonumber(arg[1] or 4) do
  local pipes, worst, wn, sum, cnt = {}, 0, "", 0, 0
  for k = 0, PARTS - 1 do pipes[#pipes + 1] = assert(io.popen("luajit tools/level_presets.lua part " .. k)) end
  for _, f in ipairs(pipes) do
    for line in f:lines() do
      local db, want, name = line:match("^(%S+)\t(%S+)\t(.*)$")
      local d = want - db
      if math.abs(d) > math.abs(worst) then worst, wn = d, name end
      sum, cnt = sum + d * d, cnt + 1
      levels[name] = math.max(0.03, math.min(60, (levels[name] or 1) * 10 ^ (math.max(-12, math.min(12, d)) / 20)))
    end
    f:close()
  end
  assert(cnt == 600 + 32 * 4, "measured " .. cnt .. " sounds")
  local names = {}
  for k in pairs(levels) do names[#names + 1] = k end
  table.sort(names)
  local f = assert(io.open(OUT, "w"))
  f:write("-- presets_levels.lua : loudness factor per factory preset, and per layer (#1..#4) of the kits (written by tools/level_presets.lua)\nreturn {\n")
  for _, k in ipairs(names) do f:write(string.format("  [%q] = %.3f,\n", k, levels[k])) end
  f:write("}\n")
  f:close()
  print(string.format("pass %d: off by %.1f dB on average, most %.1f dB (%s)", pass, math.sqrt(sum / cnt), worst, wn))
end
