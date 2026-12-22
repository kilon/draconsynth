-- presets_polish.lua : the finishing pass over all factory presets (presets.lua runs it once, after every preset file):
--   1. velocity: harder notes are brighter, softer ones darker (velocity -> filter cutoff); velocity 80 sounds as designed
--   2. life: a few cents of random tuning per note on the analog-style sounds, a slow movement on pads that had none
--   3. loudness: presets_levels.lua (measured by tools/level_presets.lua) brings each preset to its category's level
local Song = require("song")
local okL, LEVELS = pcall(require, "presets_levels")
if not okL or type(LEVELS) ~= "table" then LEVELS = {} end

-- velocity -> cutoff amount per category (none: organs, chips, effects and drums keep one brightness)
local VEL = { BASS = 22, LEAD = 24, PAD = 16, KEYS = 40, BELL = 36, BRASS = 32, STRINGS = 24, PLUCK = 34, MORPH = 22,
  AMBIENT = 12, TEXTURE = 10, SOUNDSCAPE = 10,
  ["SW BASS"] = 20, ["SW LEAD"] = 22, ["SW PAD"] = 14, ["SW ARP"] = 30, ["SW KEYS"] = 34,
  ["LAYERED PADS"] = 14, ["LAYERED STRINGS"] = 22, ["LAYERED BRASS"] = 28, ["LAYERED KEYS"] = 34, ["LAYERED BELLS"] = 30,
  ["LAYERED LEADS"] = 20, ["LAYERED BASS"] = 20, SPLITS = 22, VELOCITY = 14, CHOIRS = 18, CINEMATIC = 14, MOTION = 12,
  ORCHESTRA = 26 }
-- random tuning in cents per note (VA sounds)
local DRIFT = { BASS = 2, LEAD = 3, PAD = 5, BRASS = 5, STRINGS = 6, PLUCK = 3, ["SW BASS"] = 2, ["SW LEAD"] = 3, ["SW PAD"] = 5,
  ["SW ARP"] = 3, ["SW KEYS"] = 4, ["LAYERED PADS"] = 5, ["LAYERED STRINGS"] = 6, ["LAYERED BRASS"] = 5, ["LAYERED LEADS"] = 3,
  ORCHESTRA = 5, CHOIRS = 5, AMBIENT = 4 }
local PADS = { PAD = true, ["SW PAD"] = true, ["LAYERED PADS"] = true, AMBIENT = true }

-- the amount of source `s` on destination `d`, and a way to set it
local function hasRoute(L, s, d)
  local mx = L.mx
  if not mx then return false end
  for i = 1, Song.MX_SIZE do
    if (s == nil or mx.src[i] == s) and mx.amt[i] then
      for j = 1, Song.MX_SIZE do if mx.dst[j] == d and (mx.amt[i][j] or 0) ~= 0 then return true end end
    end
  end
  return false
end
local function addRoute(L, s, d, amt)
  L.mx = L.mx or Song.defaultMatrix()
  local mx = L.mx
  local function find(list, v, used)
    for i = 1, Song.MX_SIZE do if list[i] == v then return i end end
    for i = Song.MX_SIZE, 1, -1 do if not used(i) then list[i] = v; return i end end
  end
  local r = find(mx.src, s, function(i) for j = 1, Song.MX_SIZE do if mx.amt[i][j] ~= 0 then return true end end end)
  local c = find(mx.dst, d, function(j) for i = 1, Song.MX_SIZE do if mx.amt[i][j] ~= 0 then return true end end end)
  if r and c then mx.amt[r][c] = amt end
end

local function filterWorks(L)
  return L.fon ~= false and ((L.cut or 100) < 100 or (L.fenv or 0) ~= 0 or (L.drive or 0) > 0 or L.fon == true
    or (L.ftype or "lp") ~= "lp" or (L.fmodel or "svf") ~= "svf")
end

local OPEN = { PAD = true, ["SW PAD"] = true, ["LAYERED PADS"] = true, MOTION = true, CHOIRS = true, CINEMATIC = true,
  AMBIENT = true, TEXTURE = true, SOUNDSCAPE = true }     -- slow sounds: no filter is added only for the velocity (CPU)
local function velocity(L, amt, cat)
  if OPEN[cat] and not filterWorks(L) then return end
  if (L.ftype or "lp") ~= "lp" or hasRoute(L, "vel", "cut") or L.osc == "sample" then return end
  local cut = L.cut or 100
  amt = math.min(amt, math.max(0, math.floor((cut - 6) / 0.63)))
  if amt < 4 then return end
  L.cut = math.floor(cut - amt * 0.63 + 0.5)
  addRoute(L, "vel", "cut", amt)
end

local function life(L, cat)
  local cents = DRIFT[cat]
  if cents and L.osc == "va" and not hasRoute(L, "rand", "fine") then addRoute(L, "rand", "fine", cents) end
  if not PADS[cat] then return end
  for k = 1, Song.NUM_LFO do if L.lfos and L.lfos[k] and L.lfos[k].on then return end end
  L.lfos = L.lfos or Song.defaultLfos()
  local o = Song.newLfo("sine", 20)          -- one cycle in about 5 s, running free so notes do not move in step
  o.on, o.mode = true, "free"
  L.lfos[1] = o
  if filterWorks(L) and (L.ftype or "lp") == "lp" then addRoute(L, "lfo1", "cut", 6) else addRoute(L, "lfo1", "pan", 22) end
end

-- every layer by the same factor; what volume 64 cannot give comes from a make-up EQ after the effects
local function level(p, f, only)
  local ls = { only or p }
  if not only then for _, l in pairs(p.layers or {}) do ls[#ls + 1] = l end end
  for _, l in ipairs(ls) do
    local v = (l.vol or 48) * f
    l.vol = math.max(1, math.min(64, math.floor(v + 0.5)))
    -- (an effect unit only for the EQ costs CPU: layers without effects get one only when they need more than 3 dB)
    if v > ((l.afx and l.afx[1].type ~= "off") and 70 or 91) then
      local a = l.afx or Song.defaultAfx()
      if a[Song.NUM_AFX].type == "off" then
        local g = math.floor(50 + math.min(12, 20 * math.log10(v / 64)) * 100 / 24 + 0.5)
        local eq = Song.newAfx("eq")
        eq.mix, eq.p1, eq.p2, eq.p3, eq.p4 = 100, g, g, g, 50
        local at = Song.NUM_AFX
        while at > 1 and a[at - 1].type == "off" do at = at - 1 end
        a[at] = eq
        l.afx = a
      end
    end
  end
end

return function(list)
  for _, p in ipairs(list) do
    local ls = { p }
    for _, l in pairs(p.layers or {}) do ls[#ls + 1] = l end
    for i, l in ipairs(ls) do
      if VEL[p.cat] then velocity(l, VEL[p.cat], p.cat) end
      if i == 1 or DRIFT[p.cat] then life(l, p.cat) end
    end
    local f = LEVELS[p.name]
    if f and f ~= 1 then level(p, f) end
    for k = 1, Song.MAX_LAYERS do           -- the drums of a kit one by one
      local l = k == 1 and p or (p.layers and p.layers[k])
      f = l and LEVELS[p.name .. "#" .. k]
      if f then level(p, f, l) end
    end
  end
end
