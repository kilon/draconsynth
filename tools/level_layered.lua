-- tools/level_layered.lua : measures the 256 layered presets (presets_layered.lua) and writes
-- gamedata/presets_layered_levels.lua so every preset plays at a similar loudness.
-- Run from the repo root: luajit tools/level_layered.lua [passes]   (re-run after changing a layered preset)
package.path = "gamedata/?.lua;" .. package.path
local OUT = "gamedata/presets_layered_levels.lua"
local KIT = { ["DRUM KITS"] = true, ["PERC KITS"] = true }
local TARGET = { melodic = 0.17, kit = 0.12 }

local function measure(Presets, Song, Engine, i)
  local p = Presets.list[i]
  math.randomseed(1)
  local s = Song.new(); s.instruments[1] = Presets.make(i)
  local e = Engine.new(s, 22050)
  local notes = KIT[p.cat] and { 36, 38, 42 } or { 48, 55, 60 }
  for c = 1, 3 do e:trigger(e.voices[c], 1, notes[c]) end
  -- the loudest quarter second (so slow attacks and short hits compare fairly)
  local L, R, sum, n, best = {}, {}, 0, 0, 0
  for b = 1, math.floor(22050 * 3 / 512) do
    e:mix(L, R, 512)
    for j = 1, 512 do sum = sum + L[j] * L[j] + R[j] * R[j]; n = n + 2 end
    if n >= 22050 / 2 then best = math.max(best, math.sqrt(sum / n)); sum, n = 0, 0 end
  end
  return best
end

local function write(levels)
  local names = {}
  for k in pairs(levels) do names[#names + 1] = k end
  table.sort(names)
  local f = assert(io.open(OUT, "w"))
  f:write("-- presets_layered_levels.lua : volume factor per layered preset (written by tools/level_layered.lua)\nreturn {\n")
  for _, k in ipairs(names) do f:write(string.format("  [%q] = %.3f,\n", k, levels[k])) end
  f:write("}\n")
  f:close()
end

local levels = {}
local ok, old = pcall(dofile, OUT)
if ok and type(old) == "table" then levels = old end
for pass = 1, tonumber(arg[1] or 3) do
  for k in pairs(package.loaded) do if k:match("^presets") then package.loaded[k] = nil end end
  package.loaded["presets_levels"] = {}      -- without the final loudness factors (tools/level_presets.lua: run it after this)
  local Song, Engine, Presets = require("song"), require("engine"), require("presets")
  local worst = 0
  for i, p in ipairs(Presets.list) do
    if i > 360 then   -- the layered presets come after the 360 others
      local rms = measure(Presets, Song, Engine, i)
      local want = KIT[p.cat] and TARGET.kit or TARGET.melodic
      local f = math.max(0.5, math.min(2, want / math.max(rms, 1e-4)))
      worst = math.max(worst, math.abs(math.log(f)))
      levels[p.name] = math.max(0.1, math.min(6, (levels[p.name] or 1) * f))
    end
  end
  write(levels)
  print(string.format("pass %d: largest correction x%.2f", pass, math.exp(worst)))
end
