-- Rack device presets: every rack device (oscillator module, filter, LFO, each effect type) has its own
-- presets, like the patch display on a hardware rack unit.
--   factory: effects / filter / LFO presets below; oscillator modules take the module part of the factory
--            instrument presets that use the same module
--   user:    saved with "Save device preset" into device_presets.txt in the save folder (all songs see them)
-- A device is named by a key: "fx:<type>", "filter", "lfo", "osc:<module>". DP.kind(L, slot) gives it.
local Song = require("song")
local A = require("app")

local DP = {}

------------------------------------------------------------------ factory presets

-- effects: name, mix, p1, p2, p3, p4 (0..100, see Song.AFX_PARAMS)
DP.FX = {
  drive = {
    { "Warm Tube", 100, 25, 55, 10, 70 }, { "Crunch", 100, 50, 60, 10, 55 }, { "Hard Clip", 100, 60, 70, 50, 45 },
    { "Fuzz Wall", 100, 90, 45, 50, 35 }, { "Wavefolder", 100, 55, 80, 90, 50 }, { "Gentle Saturation", 60, 15, 70, 10, 80 },
  },
  ring = {
    { "Bell Tones", 40, 55, 60, 0, 0 }, { "Metal Key", 60, 50, 80, 0, 0 }, { "Robot", 70, 30, 0, 0, 0 },
    { "Sub Wobble", 50, 10, 0, 0, 0 }, { "Dalek", 100, 40, 0, 0, 0 },
  },
  crush = {
    { "12-Bit Sampler", 100, 30, 15, 0, 0 }, { "8-Bit Console", 100, 57, 30, 0, 0 }, { "Lo-Fi Radio", 70, 45, 45, 0, 0 },
    { "Destroyed", 100, 85, 80, 0, 0 }, { "Gritty Hint", 35, 40, 20, 0, 0 },
  },
  chorus = {
    { "Classic Chorus", 50, 30, 40, 30, 80 }, { "Wide Ensemble", 60, 20, 60, 45, 100 }, { "Slow Shimmer", 45, 10, 70, 50, 90 },
    { "Vibrato", 100, 55, 30, 10, 0 }, { "Subtle Doubler", 30, 25, 20, 60, 70 }, { "String Machine", 70, 40, 55, 35, 100 },
  },
  flanger = {
    { "Jet", 50, 15, 80, 70, 20 }, { "Slow Sweep", 50, 5, 70, 50, 30 }, { "Metallic", 60, 30, 50, 85, 10 },
    { "Through Zero", 50, 20, 90, 40, 5 }, { "Gentle", 35, 15, 40, 30, 40 },
  },
  phaser = {
    { "Classic 4", 50, 25, 70, 40, 20 }, { "Deep 12", 60, 15, 90, 60, 100 }, { "Fast Swirl", 50, 60, 60, 50, 40 },
    { "Slow Space", 45, 5, 80, 30, 60 }, { "Resonant", 55, 20, 70, 85, 80 },
  },
  delay = {
    { "Quarter Echo", 30, 50, 40, 60, 100 }, { "Dotted Eighth", 30, 55, 45, 55, 100 }, { "Slapback", 35, 20, 10, 70, 0 },
    { "Dub Echo", 40, 60, 75, 30, 100 }, { "Long Ambient", 35, 85, 70, 40, 0 }, { "Short Doubler", 25, 8, 15, 80, 0 },
  },
  reverb = {
    { "Small Room", 25, 25, 45, 60, 0 }, { "Plate", 30, 50, 25, 80, 10 }, { "Concert Hall", 35, 75, 40, 90, 20 },
    { "Cathedral", 40, 95, 35, 100, 30 }, { "Dark Chamber", 35, 60, 85, 70, 5 }, { "Ambience", 20, 15, 50, 50, 0 },
  },
  hall = {
    { "Dragon Hall", 35, 60, 40, 60, 70 }, { "Bright Plate", 30, 45, 15, 75, 50 }, { "Vast Cavern", 40, 92, 45, 70, 80 },
    { "Warm Room", 25, 25, 70, 50, 40 }, { "Shimmer Space", 45, 85, 20, 80, 100 }, { "Dark Abyss", 45, 97, 85, 65, 60 },
    { "Drum Plate", 22, 35, 30, 80, 20 },
  },
  comp = {
    { "Gentle Glue", 100, 30, 20, 30, 50 }, { "Punchy Drums", 100, 55, 40, 40, 20 }, { "Squash", 100, 75, 80, 5, 40 },
    { "Limiter", 100, 40, 100, 0, 30 }, { "Bass Even", 100, 50, 50, 20, 60 },
  },
  eq = {
    { "Flat", 100, 50, 50, 50, 50 }, { "Bass Boost", 100, 75, 50, 50, 30 }, { "Bright Air", 100, 45, 50, 75, 60 },
    { "Telephone", 100, 0, 75, 10, 55 }, { "Smile", 100, 70, 35, 70, 50 }, { "Mid Scoop", 100, 55, 25, 55, 45 },
  },
  trem = {
    { "Slow Tremolo", 100, 30, 50, 0, 0 }, { "Fast Tremolo", 100, 60, 60, 0, 0 }, { "Auto Pan", 100, 30, 0, 100, 0 },
    { "Choppy Gate", 100, 55, 100, 0, 100 }, { "Ping Pong Pan", 100, 45, 30, 100, 100 },
  },
}
local FX_KEYS = { "mix", "p1", "p2", "p3", "p4" }

-- filter: name, type, model, cutoff, resonance, drive, env amount, key tracking
DP.FILTER = {
  { "Open Low-pass", "lp", "svf", 100, 0, 0, 0, 0 }, { "Warm Low-pass", "lp", "svf24", 60, 15, 10, 20, 50 },
  { "Acid Ladder", "lp", "ladder", 35, 75, 30, 60, 50 }, { "Screaming MS-20", "lp", "ms20", 45, 80, 50, 40, 50 },
  { "Dark Pad", "lp", "svf24", 30, 10, 0, 15, 30 }, { "Thin High-pass", "hp", "svf", 45, 20, 0, 0, 50 },
  { "Band Talk", "bp", "svf", 55, 55, 10, 30, 50 }, { "Notch Sweep", "notch", "svf", 50, 40, 0, 40, 0 },
  { "Pluck Envelope", "lp", "ladder", 25, 35, 20, 80, 60 }, { "Driven Bass", "lp", "ladder", 40, 40, 70, 45, 30 },
}
local FILTER_KEYS = { "ftype", "fmodel", "cut", "res", "drive", "fenv", "ktrack" }

-- LFO: name, wave, rate, sync, delay (ms), fade (ms), phase, mode
DP.LFO = {
  { "Slow Sine", "sine", 30, "off", 0, 0, 0, "free" }, { "Vibrato", "sine", 62, "off", 300, 600, 0, "retrig" },
  { "Wobble 1/8", "sine", 50, "1/8", 0, 0, 25, "retrig" }, { "Trance Gate 1/16", "square", 50, "1/16", 0, 0, 0, "retrig" },
  { "Ramp 1/4", "saw", 50, "1/4", 0, 0, 0, "retrig" }, { "Sample & Hold", "sh", 60, "off", 0, 0, 0, "free" },
  { "Drift", "smooth", 20, "off", 0, 0, 0, "free" }, { "One-shot Rise", "ramp", 35, "off", 0, 0, 0, "once" },
  { "Triangle Sweep", "tri", 25, "off", 0, 0, 0, "free" }, { "Bar Swell 1/1", "tri", 50, "1/1", 0, 0, 75, "retrig" },
}
local LFO_KEYS = { "wave", "rate", "sync", "delay", "fade", "phase", "mode" }

-- the module part of a layer (what an oscillator module preset carries)
DP.MODULE_FIELDS = {
  va = { "oscs", "wave" }, wt = { "wt", "wtPos", "wtScan", "wtScanMs", "wtScanMode" }, add = { "partials" },
  fm = { "fmOps", "fmMx", "fmOut" },
  sample = { "sample", "wave", "loop", "root", "multi", "preset", "loopStart", "loopEnd" },
  gran = { "sample", "root", "grPos", "grSpray", "grSize", "grDens", "grJit", "grScan", "grRev", "grWin" },
}

------------------------------------------------------------------ devices

local function slotNum(sl) return tonumber(sl:match("%d+$")) end

-- the device key of a rack slot, the table its values live in, and the fields of a preset
function DP.kind(L, sl)
  if sl == "osc" then
    local f = DP.MODULE_FIELDS[L.osc]
    return f and ("osc:" .. L.osc), L, f
  elseif sl == "filter" then return "filter", L, FILTER_KEYS
  elseif sl:sub(1, 3) == "lfo" then
    local o = L.lfos and L.lfos[slotNum(sl)]
    return o and "lfo", o, LFO_KEYS
  elseif sl:sub(1, 2) == "fx" then
    local f = L.afx and L.afx[slotNum(sl)]
    if f and f.type ~= "off" then return "fx:" .. f.type, f, FX_KEYS end
  end
  return nil
end

local factoryCache = {}
local function factory(key)
  if factoryCache[key] then return factoryCache[key] end
  local out = {}
  local function row(r, keys)
    local d = {}
    for i, k in ipairs(keys) do d[k] = r[i + 1] end
    out[#out + 1] = { name = r[1], data = d }
  end
  if key:sub(1, 3) == "fx:" then
    for _, r in ipairs(DP.FX[key:sub(4)] or {}) do row(r, FX_KEYS) end
  elseif key == "filter" then for _, r in ipairs(DP.FILTER) do row(r, FILTER_KEYS) end
  elseif key == "lfo" then for _, r in ipairs(DP.LFO) do row(r, LFO_KEYS) end
  elseif key:sub(1, 4) == "osc:" then
    -- the factory instrument presets that use this module (their first layer)
    local mod = key:sub(5)
    local Presets = require("presets")
    local seen = {}
    for i, p in ipairs(Presets.list) do
      if (p.osc or "va") == mod and not seen[p.name] then
        seen[p.name] = true
        local it = Presets.make(i)
        local d = {}
        for _, f in ipairs(DP.MODULE_FIELDS[mod]) do d[f] = Song.copyValue(it[f]) end
        out[#out + 1] = { name = p.name, data = d }
      end
    end
  end
  factoryCache[key] = out
  return out
end
DP.factory = factory

------------------------------------------------------------------ user presets (one file for all songs)

DP.FILE = "device_presets.txt"
local user

local function ser(v, out)
  local t = type(v)
  if t == "number" then out[#out + 1] = string.format("%.17g", v)
  elseif t == "string" then out[#out + 1] = string.format("%q", v)
  elseif t == "boolean" then out[#out + 1] = tostring(v)
  elseif t == "table" then
    out[#out + 1] = "{"
    local n = #v
    for i = 1, n do ser(v[i], out); out[#out + 1] = "," end
    local keys = {}
    for k in pairs(v) do if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
      out[#out + 1] = "[" ; ser(k, out); out[#out + 1] = "]="; ser(v[k], out); out[#out + 1] = ","
    end
    out[#out + 1] = "}"
  else out[#out + 1] = "nil" end
end

function DP.loadUser()
  user = {}
  local txt = love.filesystem.read(DP.FILE)
  if txt then
    local f = load("return " .. txt, "device_presets", "t", {})
    local ok, t = pcall(f or function() end)
    if ok and type(t) == "table" then user = t end
  end
  return user
end

local function saveFile()
  local out = {}
  ser(user, out)
  A.writeFile(DP.FILE, table.concat(out))
end

function DP.userList(key)
  if not user then DP.loadUser() end
  user[key] = user[key] or {}
  return user[key]
end

------------------------------------------------------------------ list, apply, compare

-- every preset of a device: factory first, then the user's
function DP.list(key)
  local t = {}
  for _, p in ipairs(factory(key)) do t[#t + 1] = p end
  for _, p in ipairs(DP.userList(key)) do t[#t + 1] = { name = p.name, data = p.data, user = true } end
  return t
end

function DP.names(L, sl)
  local key = DP.kind(L, sl)
  local t = {}
  if key then for _, p in ipairs(DP.list(key)) do t[#t + 1] = p.name end end
  return t
end

local function same(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function capture(obj, fields)
  local d = {}
  for _, f in ipairs(fields) do d[f] = Song.copyValue(obj[f]) end
  return d
end

-- last loaded preset per device table (weak: a replaced effect forgets it)
local loaded = setmetatable({}, { __mode = "k" })

function DP.apply(L, sl, name)
  local key, obj, fields = DP.kind(L, sl)
  if not key then return false end
  for _, p in ipairs(DP.list(key)) do
    if p.name == name then
      for _, f in ipairs(fields) do
        if p.data[f] ~= nil then obj[f] = Song.copyValue(p.data[f]) end
      end
      if key == "lfo" then obj.on = true end
      if key == "filter" then L.fon = true end
      loaded[obj] = { key = key, name = name, snap = capture(obj, fields) }
      return true
    end
  end
  return false
end

-- the preset the device is on: the loaded one (and whether it was changed since), else a factory /
-- user preset with exactly these values (small lists only), else nil
function DP.current(L, sl)
  local key, obj, fields = DP.kind(L, sl)
  if not key then return nil end
  local l = loaded[obj]
  if l and l.key == key then
    return l.name, not same(l.snap, capture(obj, fields))
  end
  if key:sub(1, 4) ~= "osc:" then
    local now = capture(obj, fields)
    for _, p in ipairs(DP.list(key)) do
      local d = {}
      for _, f in ipairs(fields) do d[f] = p.data[f] end
      if same(d, now) then return p.name, false end
    end
  end
  return nil
end

-- the patch display text: "Hall", "Hall *" (changed) or "(custom)"
function DP.label(L, sl)
  local key = DP.kind(L, sl)
  if not key then return nil end
  local name, changed = DP.current(L, sl)
  if not name then return "(custom)" end
  return name .. (changed and " *" or "")
end

-- store the device's values as a user preset; returns its name
function DP.saveUser(L, sl)
  local key, obj, fields = DP.kind(L, sl)
  if not key then return nil end
  local list = DP.userList(key)
  local base = (DP.current(L, sl) or "User"):gsub(" %d+$", "")
  if base:sub(1, 5) ~= "User " then base = "User " .. base end
  local n, name = 1, nil
  repeat
    name = base .. " " .. n
    local taken = false
    for _, p in ipairs(DP.list(key)) do if p.name == name then taken = true end end
    n = n + 1
  until not taken
  list[#list + 1] = { name = name, data = capture(obj, fields) }
  saveFile()
  loaded[obj] = { key = key, name = name, snap = capture(obj, fields) }
  return name
end

-- delete the user preset the device is on; returns its name
function DP.deleteUser(L, sl)
  local key, obj = DP.kind(L, sl)
  if not key then return nil end
  local name = DP.current(L, sl)
  local list = DP.userList(key)
  for i, p in ipairs(list) do
    if p.name == name then
      table.remove(list, i)
      saveFile()
      loaded[obj] = nil
      return name
    end
  end
  return nil
end

function DP.isUser(L, sl)
  local key = DP.kind(L, sl)
  local name = key and DP.current(L, sl)
  if not name then return false end
  for _, p in ipairs(DP.userList(key)) do if p.name == name then return true end end
  return false
end

return DP
