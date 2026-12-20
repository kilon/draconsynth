-- scr_instr.lua : instrument editor in the style of an 80s synthesizer front panel:
-- character LCD, knobs, faders, LED buttons and two CRT monitors.
-- Every layer has an oscillator MODULE (VA x6, WAVETABLE, ADDITIVE, FM, SAMPLE), a common section
-- (volume, detune, pan, pitch sweep) and four envelopes in tabs (AMP, FILTER, PITCH, MOD).
-- Brick: up/down choose a control, left/right change it, tap A on a list control opens its drop-down,
-- MENU opens the instrument menu (factory and user presets, FM algorithms, layer tools).
local A = require("app")
local Song = require("song")
local W = require("widgets")
local Engine = require("engine")
local Synth = require("synth")
local Presets = require("presets")
local SE = require("sampedit")

local I = {}
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local clamp = Song.clamp

I.sel = "module"   -- id of the selected control
I.layer = 1        -- layer being edited (1 = the instrument's own sound)
I.vaTab = 1        -- VA oscillator being edited (1..6)
I.envTab = "amp"   -- envelope tab
I.partial = 1      -- additive partial being edited (1..32)
I.browse = "song"  -- PATCH MEMORY shows: "song" (the 64 instruments), "factory" or "user" presets

-- the layer being edited; create = true makes a missing layer real (call A.edit() first)
local DP = require("devpresets")
local function cur(create)
  return Song.getLayer(A.song.instruments[A.ins], I.layer, create == true)
end
I.cur = cur

local function baseName(f) return ((f:match("([^/]+)$") or f):gsub("%.%w+$", "")):sub(1, 16) end

-- single samples: top level of samples/ and folders that are not multi-sample folders
local function sampleList()
  return A.listFiles("samples", A.SAMPLE_EXT, 2, function(dir)
    -- folders of a multi-sample are skipped, except recorded/ and edited/ (their takes are in sub-folders)
    if dir == "samples/recorded" or dir == "samples/edited" then return false end
    for _, n in ipairs(love.filesystem.getDirectoryItems(dir)) do
      if n:lower():match("%.sfz$") or n:lower():match("%.sf2$") then return true end
    end
    return false
  end)
end
local function multiList() return A.listFiles("samples", A.MULTI_EXT, 2) end

-- wavetables: the built-in ones, then WAV files in samples/wavetables/
local function tableList()
  local t = {}
  for _, d in ipairs(Synth.TABLES) do t[#t + 1] = d.name end
  if love.filesystem.getInfo("samples/wavetables") then
    for _, f in ipairs(A.listFiles("samples/wavetables", { wav = true }, 1)) do t[#t + 1] = "file:wavetables/" .. f end
  end
  return t
end
local function tableLabel(n) return (n:gsub("^file:wavetables/", ""):gsub("%.%w+$", "")):upper() end

local function presetName(it)
  if it.wave ~= "multi" or not it.multi then return "-" end
  if not it.multi:lower():match("%.sf2$") then return "(SFZ: no presets)" end
  local sf = A.sf2Info(it.multi)
  if not sf then return "?" end
  local pr = sf.presets[it.preset] or sf.presets[1]
  if not pr then return "?" end
  return string.format("%d/%d %s", it.preset, #sf.presets, pr.name)
end

-- only layer 1 (the instrument) has a name
local function setName(it, n) if I.layer == 1 then it.name = n end end

function I.assignMulti(it, file)
  if it.osc ~= "sample" then
    -- neutral envelope: let the recording speak for itself
    it.a, it.d, it.s, it.r, it.sweep, it.vol = 0, 0, 100, 250, 0, 56
  end
  it.osc, it.wave, it.multi, it.preset = "sample", "multi", file, 1
  if it.layers == nil or it == A.song.instruments[A.ins] then it.name = baseName(file) end
  A.forgetFile(file)
  local m = A.engine:getMulti(file, 1)
  if m then A.say(string.format("%s: %d regions loaded", baseName(file), #m.regions)) end
end

-- low/high pairs never cross: moving one pushes the other
local function keepOrder(it, key)
  if key == "keyLo" and it.keyLo > it.keyHi then it.keyHi = it.keyLo
  elseif key == "keyHi" and it.keyHi < it.keyLo then it.keyLo = it.keyHi
  elseif key == "velLo" and it.velLo > it.velHi then it.velHi = it.velLo
  elseif key == "velHi" and it.velHi < it.velLo then it.velLo = it.velHi end
end

local function selectLayer(k)
  I.layer = (k - 1) % Song.MAX_LAYERS + 1
  local ly = cur()
  A.say(string.format("Layer %d %s  %s", I.layer, Song.MODULE_LABEL[ly.osc] or "", ly.on ~= false and "ON" or "off (turn it on with LAYER ON)"))
end
I.selectLayer = selectLayer

------------------------------------------------------------------ preset browsing

-- every preset in browsing order: the factory presets, then this song's user presets
local function presetList()
  local t = {}
  for i, p in ipairs(Presets.list) do t[#t + 1] = { kind = "factory", i = i, name = p.name, cat = p.cat, osc = p.osc } end
  for i, p in ipairs(A.song.presets or {}) do t[#t + 1] = { kind = "user", i = i, name = p.name, cat = "USER", osc = p.osc } end
  return t
end
I.presetList = presetList

-- position of the current instrument in presetList (by name), or nil for a sound of its own
local function currentPreset(list)
  local name = A.song.instruments[A.ins].name
  if I.presetPos and list[I.presetPos] and list[I.presetPos].name == name then return I.presetPos end
  for k, e in ipairs(list) do if e.name == name then return k end end
  return nil
end
I.currentPreset = function() return currentPreset(presetList()) end

-- load preset k of presetList into the current instrument, and play a short preview of it
local function loadPreset(k, list)
  list = list or presetList()
  local e = list[k]
  if not e then return end
  A.edit()
  local ins = A.song.instruments[A.ins]
  if e.kind == "factory" then Presets.apply(ins, e.i) else Presets.loadUser(A.song, ins, e.i) end
  I.presetPos, I.layer = k, 1
  if I.browse ~= "song" then I.browse = e.kind end
  I.scrollTo = k
  A.engine:previewOn(A.ins, A.last.note or 48)
  I.auditionUntil = love.timer.getTime() + 0.6
  local n = 0
  for _, x in ipairs(list) do if x.cat == e.cat then n = n + 1 end end
  local pos = 0
  for j = 1, k do if list[j].cat == e.cat then pos = pos + 1 end end
  A.say(string.format("%s %d/%d  %s  -> instrument %02d   (%s)", e.cat, pos, n, e.name, A.ins,
    e.kind == "factory" and "factory preset" or "user preset of this song"))
end
I.loadPreset = loadPreset

-- next / previous preset (d = 1 / -1); byCat jumps to the first preset of the next / previous category
function I.stepPreset(d, byCat)
  local list = presetList()
  if #list == 0 then return end
  local k = currentPreset(list)
  if not k then k = d > 0 and 0 or #list + 1 end
  if byCat then
    local cat = list[k] and list[k].cat
    local j = k
    repeat j = (j - 1 + d) % #list + 1 until list[j].cat ~= cat or j == k
    if d < 0 then
      -- to the first preset of that category
      local c2 = list[j].cat
      while list[(j - 2) % #list + 1].cat == c2 and (j - 2) % #list + 1 ~= j do j = (j - 2) % #list + 1 end
    end
    k = j
  else
    k = (k - 1 + d) % #list + 1
  end
  loadPreset(k, list)
end

------------------------------------------------------------------ controls

local ENVK = { amp = { "a", "d", "s", "r" }, filter = { "fa", "fd", "fs", "fr" }, pitch = { "pa", "pd", "ps", "pr" },
  mod = { "ma", "md", "ms", "mr" } }
local ENV_TABS = { "amp", "filter", "pitch", "mod" }
local ENV_LABEL = { amp = "AMP", filter = "FILTER", pitch = "PITCH", mod = "MOD" }
local WAVE_LABEL = { square = "SQR", pulse25 = "P25", pulse12 = "P12", saw = "SAW", tri = "TRI", sine = "SIN", noise = "NOI",
  draw = "DRW" }

local function ms(v) if v >= 1000 then return string.format("%.2fs", v / 1000) end return v .. "ms" end
local function signed(v, unit) return (v > 0 and "+" or "") .. v .. (unit or "") end

-- a control. get/set read and write the edited layer (`ui` controls change screen state, not the song).
local P = {}
local function def(id, t)
  t.id = id
  t.label = t.label or id
  t.short = t.short or t.label:upper()
  P[id] = t
  return t
end
local function field(id, key, t)
  t.get = t.get or function(it) return it[key] end
  t.set = t.set or function(it, v) it[key] = v end
  t.key = key
  return def(id, t)
end

-- preset browser: left/right = previous / next preset, hold A = category, tap A = category list
def("patch", { label = "Preset", short = "PRESET", kind = "patch", ui = true,
  get = function()
    local list = presetList()
    local k = currentPreset(list)
    if not k then return "(own sound)" end
    return list[k].name
  end })

-- layer zone
def("layer", { label = "Layer", short = "LAYER", kind = "layer", zone = true, ui = true, get = function() return I.layer end })
field("on", "on", { label = "Layer on", short = "LAYER ON", kind = "bool", zone = true,
  get = function(it) return it.on ~= false end })
field("keyLo", "keyLo", { label = "Lowest key", short = "KEY LO", kind = "note", lo = 0, hi = Song.MAX_NOTE, zone = true })
field("keyHi", "keyHi", { label = "Highest key", short = "KEY HI", kind = "note", lo = 0, hi = Song.MAX_NOTE, zone = true })
field("velLo", "velLo", { label = "Lowest velocity", short = "VEL LO", lo = 0, hi = 127, step = 1, big = 16, zone = true })
field("velHi", "velHi", { label = "Highest velocity", short = "VEL HI", lo = 0, hi = 127, step = 1, big = 16, zone = true })
field("transpose", "transpose", { label = "Transpose", short = "TRANSP", lo = -48, hi = 48, step = 1, big = 12, bipolar = true,
  zone = true, fmt = function(v) return signed(v, "st") end })

-- module
field("module", "osc", { label = "Oscillator module", short = "MODULE", kind = "enum", opts = Song.MODULES,
  optLabel = function(v) return Song.MODULE_LABEL[v] end,
  set = function(it, v)
    it.osc = v
    if I.layer == 1 and (it.name == "Empty" or it.name == "square") then it.name = Song.MODULE_LABEL[v] end
    if v == "sample" and not (it.sample or it.multi) then A.say("SAMPLE: choose a FILE (or MULTI) below") end
  end })

-- VA (the oscillator in the current tab)
local function vo(it) return it.oscs[I.vaTab] end
def("vaTab", { label = "VA oscillator", short = "OSC", kind = "tab", ui = true, lo = 1, hi = Song.NUM_VA,
  get = function() return I.vaTab end, set = function(_, v) I.vaTab = v end,
  fmt = function(v) return v .. "/" .. Song.NUM_VA end })
def("oscOn", { label = "Oscillator on", short = "OSC ON", kind = "bool",
  get = function(it) return vo(it).on end, set = function(it, v) vo(it).on = v end })
def("oscWave", { label = "Oscillator wave", short = "WAVE", kind = "enum", opts = Song.VA_WAVES,
  optLabel = function(v) return v:upper() end,
  get = function(it) return vo(it).wave end, set = function(it, v) vo(it).wave = v; vo(it).on = true end })
def("vaDraw", { label = "Draw the wave (A: pen on the CRT)", short = "DRAW", kind = "draw", ui = true,
  get = function(it) return vo(it).wave == "draw" and "ON" or "-" end, set = function() end })
def("oscLevel", { label = "Oscillator level", short = "LEVEL", lo = 0, hi = 100, step = 1, big = 10,
  get = function(it) return vo(it).level end, set = function(it, v) vo(it).level = v end })
def("oscCoarse", { label = "Coarse tune (semitones)", short = "COARSE", lo = -24, hi = 24, step = 1, big = 12, bipolar = true,
  get = function(it) return vo(it).coarse end, set = function(it, v) vo(it).coarse = v end,
  fmt = function(v) return signed(v, "st") end })
def("oscFine", { label = "Fine tune (cents)", short = "FINE", lo = -100, hi = 100, step = 1, big = 10, bipolar = true,
  get = function(it) return vo(it).fine end, set = function(it, v) vo(it).fine = v end,
  fmt = function(v) return signed(v, "c") end })

-- WAVETABLE
field("wt", "wt", { label = "Wavetable", short = "TABLE", kind = "enum", opts = tableList, optLabel = tableLabel })
field("wtPos", "wtPos", { label = "Table position", short = "POSITION", lo = 0, hi = 100, step = 1, big = 10 })
field("wtScan", "wtScan", { label = "Scan amount", short = "SCAN", lo = -100, hi = 100, step = 1, big = 10, bipolar = true,
  fmt = function(v) return signed(v) end })
field("wtScanMs", "wtScanMs", { label = "Scan time", short = "SCAN TIME", lo = 10, hi = 10000, step = 10, big = 250, curve = 2, fmt = ms })
field("wtScanMode", "wtScanMode", { label = "Scan mode", short = "SCAN MODE", kind = "enum", opts = Song.SCAN_MODES,
  optLabel = function(v) return Song.SCAN_MODE_LABEL[v] or "ONE SHOT" end,
  get = function(it) return it.wtScanMode or "once" end })
-- MORPH: how the sound moves through the oscillators (Song.morphProgress)
field("morphMode", "morphMode", { label = "Morph mode", short = "MORPH", kind = "enum", opts = Song.MORPH_MODES,
  optLabel = function(v) return Song.MORPH_MODE_LABEL[v] or "PING-PONG" end,
  get = function(it) return it.morphMode or "pingpong" end })
field("morphMs", "morphMs", { label = "Morph time (one pass)", short = "MORPH TIME", lo = 10, hi = 20000, step = 10, big = 250, curve = 2, fmt = ms })
field("morphPos", "morphPos", { label = "Morph start position", short = "POSITION", lo = 0, hi = 100, step = 1, big = 10 })

-- ADDITIVE
def("addShape", { label = "Partial shape", short = "SHAPE", kind = "action",
  opts = function() local t = {} for i, s in ipairs(Synth.PARTIAL_SHAPES) do t[i] = s.name end return t end,
  optLabel = function(v) return v end,
  get = function() return "PICK" end,
  set = function(it, v)
    for i, s in ipairs(Synth.PARTIAL_SHAPES) do if s.name == v then Synth.applyShape(it, i) end end
  end })
def("partial", { label = "Partial", short = "PARTIAL", ui = true, lo = 1, hi = Song.NUM_PARTIALS, step = 1, big = 4,
  get = function() return I.partial end, set = function(_, v) I.partial = v end })
def("partialLevel", { label = "Partial level", short = "LEVEL", lo = 0, hi = 100, step = 1, big = 10,
  get = function(it) return it.partials[I.partial] or 0 end, set = function(it, v) it.partials[I.partial] = v end })

-- FM: 8 operators and the operator matrix (like FM8). The matrix row is the edited operator (I.fmOp),
-- the column (I.fmCol) is the operator it modulates (its own column: feedback) or 9 = OUT.
I.fmOp, I.fmCol = 1, 1
local function fo(it) return it.fmOps[I.fmOp] end
def("fmAlgo", { label = "FM algorithm (fills the matrix)", short = "ALGORITHM", kind = "action",
  opts = function() local t = {} for i, a in ipairs(Song.FM_ALGOS) do t[i] = a.name end return t end,
  optLabel = function(v) return v end,
  get = function() return "PICK" end,
  set = function(it, v)
    for i, a in ipairs(Song.FM_ALGOS) do
      if a.name == v then Song.applyFmAlgo(it, i); A.say("FM algorithm: " .. a.name) end
    end
  end })
def("fmOp", { label = "Operator", short = "OPERATOR", kind = "tab", ui = true, lo = 1, hi = Song.NUM_OPS,
  get = function() return I.fmOp end, set = function(_, v) I.fmOp = v end, fmt = function(v) return "OP " .. v end })
def("fmWave", { label = "Operator wave", short = "WAVE", kind = "enum", opts = Song.FM_WAVES,
  optLabel = function(v) return v:upper() end,
  get = function(it) return fo(it).wave end, set = function(it, v) fo(it).wave = v end })
def("fmRatio", { label = "Operator ratio", short = "RATIO", kind = "enum", opts = Song.FM_RATIOS,
  optLabel = function(v) return string.format("x%g", v) end,
  get = function(it) return fo(it).ratio end, set = function(it, v) fo(it).ratio = v end })
def("fmFine", { label = "Operator fine tune", short = "FINE", lo = -100, hi = 100, step = 1, big = 10, bipolar = true,
  get = function(it) return fo(it).fine end, set = function(it, v) fo(it).fine = v end,
  fmt = function(v) return signed(v, "c") end })
local OP_ENV = { { "fmA", "a", "ATTACK" }, { "fmD", "d", "DECAY" }, { "fmS", "s", "SUSTAIN" }, { "fmR", "r", "RELEASE" } }
for j, e in ipairs(OP_ENV) do
  def(e[1], { label = "Operator " .. e[3]:lower(), short = e[3], lo = 0, hi = j == 3 and 100 or (j == 1 and 5000 or 8000),
    step = j == 3 and 5 or 10, big = j == 3 and 20 or 100, curve = j ~= 3 and 2 or nil,
    get = function(it) return fo(it)[e[2]] end, set = function(it, v) fo(it)[e[2]] = v end,
    fmt = function(v) return j == 3 and (v .. "%") or ms(v) end })
end
def("fmCol", { label = "Matrix column (target)", short = "TARGET", kind = "tab", ui = true, lo = 1, hi = Song.NUM_OPS + 1,
  get = function() return I.fmCol end, set = function(_, v) I.fmCol = v end,
  fmt = function(v) return v > Song.NUM_OPS and "OUT" or (v == I.fmOp and "FEEDBACK" or ("OP " .. v)) end })
def("fmAmt", { label = "Matrix amount", short = "AMOUNT", lo = 0, hi = 100, step = 1, big = 10,
  get = function(it) if I.fmCol > Song.NUM_OPS then return it.fmOut[I.fmOp] end return it.fmMx[I.fmOp][I.fmCol] end,
  set = function(it, v) if I.fmCol > Song.NUM_OPS then it.fmOut[I.fmOp] = v else it.fmMx[I.fmOp][I.fmCol] = v end end })

-- SAMPLE
field("smode", "wave", { label = "Sample mode", short = "MODE", kind = "enum", opts = { "sample", "multi" },
  optLabel = function(v) return v == "multi" and "MULTI" or "SINGLE" end,
  get = function(it) return it.wave == "multi" and "multi" or "sample" end })
field("sample", "sample", { label = "Sample file", short = "FILE", kind = "sample" })
field("multi", "multi", { label = "Multi-sample (SFZ/SF2)", short = "MULTI", kind = "multi" })
field("preset", "preset", { label = "SF2 preset", short = "PRESET", kind = "preset" })
field("root", "root", { label = "Root note", short = "ROOT", kind = "note", lo = 0, hi = Song.MAX_NOTE })
field("loop", "loop", { label = "Force loop", short = "LOOP", kind = "bool" })
def("srec", { label = "Record a sample (A: microphone / resample)", short = "RECORD", kind = "open", ui = true,
  get = function() return "A: REC" end, set = function() end,
  open = function() I.record((cur().osc == "sample" and cur().wave == "multi") and "multi" or "single") end })
def("sedit", { label = "Edit the sample on the CRT (A)", short = "EDIT", kind = "open", ui = true,
  get = function() return "A: EDIT" end, set = function() end, open = function() I.editSample() end })

-- GRANULAR (the sample is the source)
local function pct(v) return floor(v + 0.5) .. "%" end
field("grPos", "grPos", { label = "Grain position", short = "POSITION", lo = 0, hi = 100, step = 1, big = 10, fmt = pct })
field("grSpray", "grSpray", { label = "Position spray (random)", short = "SPRAY", lo = 0, hi = 100, step = 1, big = 10, fmt = pct })
field("grSize", "grSize", { label = "Grain size", short = "SIZE", lo = 5, hi = 1000, step = 5, big = 50, curve = 2, fmt = ms })
field("grDens", "grDens", { label = "Density (grains per second)", short = "DENSITY", lo = 1, hi = 200, step = 1, big = 10, curve = 2,
  fmt = function(v) return v .. "/s" end })
field("grJit", "grJit", { label = "Pitch jitter (cents)", short = "JITTER", lo = 0, hi = 1200, step = 5, big = 100, curve = 2,
  fmt = function(v) return v .. "c" end })
field("grScan", "grScan", { label = "Scan speed (moves the position)", short = "SCAN", lo = -200, hi = 200, step = 1, big = 10,
  bipolar = true, fmt = function(v) return signed(v, "%") end })
field("grRev", "grRev", { label = "Reverse grains (chance)", short = "REVERSE", lo = 0, hi = 100, step = 1, big = 10, fmt = pct })
field("grWin", "grWin", { label = "Grain window", short = "WINDOW", kind = "enum", opts = Song.GRAIN_WINDOWS,
  optLabel = function(v) return v:upper() end })

-- common
field("vol", "vol", { label = "Volume", short = "VOLUME", lo = 0, hi = 64, step = 1, big = 8 })
field("detune", "detune", { label = "Detune (cents)", short = "DETUNE", lo = -100, hi = 100, step = 1, big = 10, bipolar = true,
  fmt = function(v) return signed(v, "c") end })
field("pan", "pan", { label = "Pan", short = "PAN", lo = -32, hi = 32, step = 1, big = 8, bipolar = true,
  fmt = function(v) return v == 0 and "C" or ((v < 0 and "L" or "R") .. abs(v)) end })
field("sweep", "sweep", { label = "Pitch sweep (semitones)", short = "SWEEP", lo = -48, hi = 48, step = 1, big = 12, bipolar = true,
  fmt = function(v) return signed(v, "st") end })
field("sweepMs", "sweepMs", { label = "Sweep time", short = "SW TIME", lo = 1, hi = 2000, step = 5, big = 50, curve = 2, fmt = ms })

-- envelopes: the four faders follow the tab
def("envTab", { label = "Envelope", short = "ENVELOPE", kind = "tab", ui = true, opts = ENV_TABS,
  get = function() return I.envTab end, set = function(_, v) I.envTab = v end,
  fmt = function(v) return ENV_LABEL[v] end })
local ENV_NAMES = { "ATTACK", "DECAY", "SUSTAIN", "RELEASE" }
for j, id in ipairs({ "envA", "envD", "envS", "envR" }) do
  def(id, { label = ENV_NAMES[j]:lower(), short = ENV_NAMES[j], lo = 0, hi = j == 3 and 100 or (j == 1 and 5000 or 8000),
    step = j == 3 and 5 or 10, big = j == 3 and 20 or 100, curve = j ~= 3 and 2 or nil, env = j,
    get = function(it) return it[ENVK[I.envTab][j]] end,
    set = function(it, v) it[ENVK[I.envTab][j]] = v end,
    fmt = function(v) return j == 3 and (v .. "%") or ms(v) end })
end
field("cut", "cut", { label = "Filter cutoff", short = "CUTOFF", lo = 0, hi = 100, step = 1, big = 10,
  fmt = function(v) return v >= 100 and "OPEN" or tostring(v) end })
field("res", "res", { label = "Resonance", short = "RESO", lo = 0, hi = 100, step = 1, big = 10 })
field("ftype", "ftype", { label = "Filter type", short = "TYPE", kind = "enum", opts = Song.FILTER_TYPES,
  optLabel = function(v) return Song.FILTER_TYPE_LABEL[v] end })
field("fmodel", "fmodel", { label = "Filter model", short = "MODEL", kind = "enum", opts = Song.FILTER_MODELS,
  optLabel = function(v) return Song.FILTER_MODEL_LABEL[v] end })
field("drive", "drive", { label = "Filter drive", short = "DRIVE", lo = 0, hi = 100, step = 1, big = 10 })
field("ktrack", "ktrack", { label = "Key tracking", short = "KEY TRK", lo = 0, hi = 100, step = 1, big = 10,
  fmt = function(v) return v .. "%" end })
field("fenv", "fenv", { label = "Filter env amount", short = "ENV AMT", lo = -100, hi = 100, step = 1, big = 10, bipolar = true,
  fmt = function(v) return signed(v) end })
field("penv", "penv", { label = "Pitch env amount (semitones)", short = "AMOUNT", lo = -48, hi = 48, step = 1, big = 12, bipolar = true,
  fmt = function(v) return signed(v, "st") end })
field("menv", "menv", { label = "Mod env amount", short = "AMOUNT", lo = -100, hi = 100, step = 1, big = 10, bipolar = true,
  fmt = function(v) return signed(v) end })
field("mdest", "mdest", { label = "Mod env destination", short = "DEST", kind = "enum", opts = Song.MOD_DESTS,
  optLabel = function(v) return Song.MOD_DEST_LABEL[v] end })

-- RACK: the layer's modules in slots. AUDIO row in signal order (oscillator, filter, 6 effects), MOD row (6 LFOs, matrix).
I.slot = "osc"
I.RACK_AUDIO = { "osc", "filter", "fx1", "fx2", "fx3", "fx4", "fx5", "fx6" }
I.RACK_MOD = { "lfo1", "lfo2", "lfo3", "lfo4", "lfo5", "lfo6", "matrix" }
I.RACK = {}
for _, id in ipairs(I.RACK_AUDIO) do I.RACK[#I.RACK + 1] = id end
for _, id in ipairs(I.RACK_MOD) do I.RACK[#I.RACK + 1] = id end
local function slotNum(id) return tonumber((id or I.slot):match("%d+$")) or 0 end
local function ensureMods(L)
  L.lfos = L.lfos or Song.defaultLfos()
  L.mx = L.mx or Song.defaultMatrix()
  L.afx = L.afx or Song.defaultAfx()
  return L
end
I.ensureMods = ensureMods
function I.slotLoaded(L, id)
  ensureMods(L)
  if id == "osc" or id == "matrix" then return true end
  if id == "filter" then return Song.filterLoaded(L) end
  if id:sub(1, 2) == "fx" then return L.afx[slotNum(id)].type ~= "off" end
  return Song.lfoLoaded(L, slotNum(id))
end
-- Empty FX / LFO slots are not shown. The rack shows the loaded ones and one ADD place: the first empty slot
-- after the last loaded one (else the first empty one); nil when all 6 are in use. kind = "fx" or "lfo".
function I.addSlot(L, kind)
  ensureMods(L)
  local last = 0
  for k = 1, 6 do if I.slotLoaded(L, kind .. k) then last = k end end
  for k = last + 1, 6 do if not I.slotLoaded(L, kind .. k) then return kind .. k end end
  for k = 1, 6 do if not I.slotLoaded(L, kind .. k) then return kind .. k end end
  return nil
end
-- the last loaded slot of a kind (it carries the ADD button)
function I.lastLoaded(L, kind)
  local last
  for k = 1, 6 do if I.slotLoaded(L, kind .. k) then last = kind .. k end end
  return last
end
-- the slots shown: AUDIO = OSC, FILTER, the loaded effects, ADD; MOD = the loaded LFOs, ADD, MATRIX
function I.visibleRack(L)
  local audio, mod = { "osc", "filter" }, {}
  for k = 1, 6 do if I.slotLoaded(L, "fx" .. k) then audio[#audio + 1] = "fx" .. k end end
  local af = I.addSlot(L, "fx"); if af then audio[#audio + 1] = af end
  for k = 1, 6 do if I.slotLoaded(L, "lfo" .. k) then mod[#mod + 1] = "lfo" .. k end end
  local al = I.addSlot(L, "lfo"); if al then mod[#mod + 1] = al end
  mod[#mod + 1] = "matrix"
  return audio, mod, { [af or "-"] = true, [al or "-"] = true }
end
-- ADD: put a new effect / LFO into the ADD slot (its list opens: pick what to load)
function I.addNew(kind)
  local L = cur(true)
  local sl = I.addSlot(L, kind)
  if not sl then A.say(kind == "fx" and "All 6 effect slots are in use" or "All 6 LFOs are in use"); return end
  I.slot = sl
  I.sel = kind == "fx" and "addFx" or "addLfo"
  I.slotMenu(sl)
end

function I.slotLabel(L, id)
  ensureMods(L)
  if id == "osc" then return Song.MODULE_SHORT[L.osc] or "OSC" end
  if id == "matrix" then return "MTRX" end
  if not I.slotLoaded(L, id) then          -- the ADD place (an empty filter: +FILT)
    if id == "filter" then return "+FILT" end
    return "+ADD"
  end
  if id == "filter" then return Song.FILTER_TYPE_LABEL[L.ftype] or "FILT" end
  if id:sub(1, 2) == "fx" then return Song.AFX_SHORT[L.afx[slotNum(id)].type] end
  return "LFO" .. slotNum(id)
end
function I.slotTitle(L, id)
  ensureMods(L)
  if id == "osc" then return "OSCILLATOR " .. (Song.MODULE_LABEL[L.osc] or "") end
  if id == "filter" then return I.slotLoaded(L, id) and ("FILTER " .. (Song.FILTER_TYPE_LABEL[L.ftype] or "")) or "FILTER OFF (bypassed)" end
  if id == "matrix" then return "MOD MATRIX" end
  local k = slotNum(id)
  if id:sub(1, 2) == "fx" then
    local t = L.afx[k].type
    return t == "off" and "+ ADD EFFECT" or ("FX " .. k .. " " .. Song.AFX_LABEL[t])
  end
  return I.slotLoaded(L, id) and ("LFO " .. k) or "+ ADD LFO"
end

def("rack", { label = "Rack slot", short = "RACK", kind = "rack", ui = true, get = function() return I.slot end })

-- effects (the slot open in the rack)
local AFX = require("afx")
local function fxOf(L) return ensureMods(L).afx[max(1, slotNum())] end
def("fxType", { label = "Effect type", short = "EFFECT", kind = "enum", opts = Song.AFX_TYPES,
  optLabel = function(v) return v == "off" and "(empty)" or Song.AFX_LABEL[v] end,
  get = function(L) return fxOf(L).type end,
  set = function(L, v) local k = max(1, slotNum()); ensureMods(L).afx[k] = Song.newAfx(v) end })
def("fxMix", { label = "Effect mix", short = "MIX", lo = 0, hi = 100, step = 1, big = 10,
  get = function(L) return fxOf(L).mix end, set = function(L, v) fxOf(L).mix = v end, fmt = function(v) return v .. "%" end })
for j = 1, 4 do
  def("fxP" .. j, { label = "Effect parameter " .. j, lo = 0, hi = 100, step = 1, big = 10,
    get = function(L) return fxOf(L)["p" .. j] end, set = function(L, v) fxOf(L)["p" .. j] = v end,
    fmtL = function(L) return AFX.paramText(fxOf(L), j) end,
    shortL = function(L) return Song.AFX_PARAMS[fxOf(L).type][j] or "-" end })
end

-- LFOs
local function lfoOf(L) return ensureMods(L).lfos[max(1, slotNum())] end
local function lfoField(id, key, t)
  t.get = function(L) return lfoOf(L)[key] end
  t.set = function(L, v) local o = lfoOf(L); o[key] = v; o.on = true end
  return def(id, t)
end
lfoField("lfoWave", "wave", { label = "LFO wave", short = "WAVE", kind = "enum", opts = Song.LFO_WAVES,
  optLabel = function(v) return Song.LFO_WAVE_LABEL[v] end })
lfoField("lfoRate", "rate", { label = "LFO rate", short = "RATE", lo = 0, hi = 100, step = 1, big = 10,
  fmtL = function(L)
    local o = lfoOf(L)
    if o.sync ~= "off" then return o.sync end
    local hz = Song.lfoHz(o.rate)
    return string.format(hz < 10 and "%.2fHz" or "%.1fHz", hz)
  end })
lfoField("lfoSync", "sync", { label = "LFO tempo sync", short = "SYNC", kind = "enum", opts = Song.LFO_SYNCS,
  optLabel = function(v) return v == "off" and "OFF (Hz)" or v end })
lfoField("lfoDelay", "delay", { label = "LFO delay", short = "DELAY", lo = 0, hi = 5000, step = 10, big = 100, curve = 2, fmt = ms })
lfoField("lfoFade", "fade", { label = "LFO fade in", short = "FADE IN", lo = 0, hi = 5000, step = 10, big = 100, curve = 2, fmt = ms })
lfoField("lfoPhase", "phase", { label = "LFO start phase", short = "PHASE", lo = 0, hi = 100, step = 1, big = 10,
  fmt = function(v) return floor(v * 3.6 + 0.5) .. "deg" end })
lfoField("lfoMode", "mode", { label = "LFO mode", short = "MODE", kind = "enum", opts = Song.LFO_MODES,
  optLabel = function(v) return Song.LFO_MODE_LABEL[v] end })

def("addFx", { label = "Add an effect (A)", short = "ADD SLOT", kind = "open", ui = true,
  get = function() return "+ ADD EFFECT" end, set = function() end, open = function() I.addNew("fx") end })
def("addLfo", { label = "Add an LFO (A)", short = "ADD SLOT", kind = "open", ui = true,
  get = function() return "+ ADD LFO" end, set = function() end, open = function() I.addNew("lfo") end })

-- the rack device's own presets (devpresets.lua): up/down steps them, A = the list
def("devPreset", { label = "Device preset", short = "PRESET", kind = "enum",
  opts = function() return DP.names(cur(), I.slot) end,
  get = function(L) return DP.current(L, I.slot) end,
  set = function(L, v) DP.apply(L, I.slot, v) end,
  fmtL = function(L) return DP.label(L, I.slot) or "-" end })

-- modulation matrix: the cursor cell (I.mxRow, I.mxCol)
I.mxRow, I.mxCol = 1, 1
local function mxOf(L) return ensureMods(L).mx end
def("mxRow", { label = "Matrix row (source)", short = "ROW", kind = "tab", ui = true, lo = 1, hi = Song.MX_SIZE,
  get = function() return I.mxRow end, set = function(_, v) I.mxRow = v end, fmt = function(v) return tostring(v) end })
def("mxCol", { label = "Matrix column (destination)", short = "COLUMN", kind = "tab", ui = true, lo = 1, hi = Song.MX_SIZE,
  get = function() return I.mxCol end, set = function(_, v) I.mxCol = v end, fmt = function(v) return tostring(v) end })
def("mxSrc", { label = "Row source", short = "SOURCE", kind = "enum", opts = Song.MX_SOURCES,
  optLabel = function(v) return Song.MX_SOURCE_LABEL[v] end,
  get = function(L) return mxOf(L).src[I.mxRow] end, set = function(L, v) mxOf(L).src[I.mxRow] = v end })
def("mxDst", { label = "Column destination", short = "DEST", kind = "enum", opts = Song.MX_DESTS,
  optLabel = function(v) return Song.MX_DEST_LABEL[v] end,
  get = function(L) return mxOf(L).dst[I.mxCol] end, set = function(L, v) mxOf(L).dst[I.mxCol] = v end })
def("mxAmt", { label = "Amount", short = "AMOUNT", lo = -100, hi = 100, step = 1, big = 10, bipolar = true,
  get = function(L) return mxOf(L).amt[I.mxRow][I.mxCol] end, set = function(L, v) mxOf(L).amt[I.mxRow][I.mxCol] = v end,
  fmt = function(v) return signed(v) end })

I.P = P

local MODULE_PARAMS = {
  va = { "vaTab", "oscWave", "vaDraw", "oscOn", "oscLevel", "oscCoarse", "oscFine" },
  morph = { "morphMode", "morphMs", "morphPos", "vaTab", "oscWave", "vaDraw", "oscOn", "oscLevel", "oscCoarse", "oscFine" },
  wt = { "wt", "wtPos", "wtScan", "wtScanMs", "wtScanMode" },
  add = { "addShape", "partial", "partialLevel" },
  fm = { "fmAlgo", "fmOp", "fmWave", "fmRatio", "fmFine", "fmA", "fmD", "fmS", "fmR", "fmCol", "fmAmt" },
}
local ENV_EXTRA = { amp = {}, filter = { "fenv" }, pitch = { "penv" }, mod = { "menv", "mdest" } }
local FILTER_PARAMS = { "ftype", "fmodel", "cut", "res", "drive", "fenv", "ktrack" }

-- the controls of the edited layer in D-pad order: preset, layer zone, RACK slot, the open module, envelope
function I.params(it)
  local t = { "patch", "layer", "on", "keyLo", "keyHi", "velLo", "velHi", "transpose", "rack" }
  local function add(list) for _, id in ipairs(list) do t[#t + 1] = id end end
  local sl = I.slot
  if DP.kind(it, sl) and #DP.names(it, sl) > 0 then t[#t + 1] = "devPreset" end
  if sl == "osc" then
    t[#t + 1] = "module"
    local mp = MODULE_PARAMS[it.osc]
    if it.osc == "sample" then
      mp = { "smode", it.wave == "multi" and "multi" or "sample" }
      if it.wave == "multi" then mp[#mp + 1] = "preset" else mp[#mp + 1] = "root" end
      mp[#mp + 1] = "loop"
      mp[#mp + 1] = "srec"; mp[#mp + 1] = "sedit"
    elseif it.osc == "gran" then
      mp = { "sample", "srec", "sedit", "root", "grPos", "grSpray", "grSize", "grDens", "grJit", "grScan", "grRev", "grWin" }
    end
    add(mp or {})
    add({ "vol", "detune", "pan", "sweep", "sweepMs" })
  elseif sl == "filter" then
    add(FILTER_PARAMS)
  elseif sl == "matrix" then
    add({ "mxRow", "mxCol", "mxSrc", "mxDst", "mxAmt" })
  elseif sl:sub(1, 2) == "fx" then
    local f = ensureMods(it).afx[slotNum()]
    if f.type ~= "off" then
      t[#t + 1] = "fxType"
      t[#t + 1] = "fxMix"
      for j = 1, 4 do if Song.AFX_PARAMS[f.type][j] then t[#t + 1] = "fxP" .. j end end
      if sl == I.lastLoaded(it, "fx") and I.addSlot(it, "fx") then t[#t + 1] = "addFx" end
    else
      t[#t + 1] = "addFx"                -- an empty slot: only the ADD button
    end
  else
    if Song.lfoLoaded(ensureMods(it), slotNum()) then
      add({ "lfoWave", "lfoRate", "lfoSync", "lfoDelay", "lfoFade", "lfoPhase", "lfoMode" })
      if sl == I.lastLoaded(it, "lfo") and I.addSlot(it, "lfo") then t[#t + 1] = "addLfo" end
    else
      t[#t + 1] = "addLfo"
    end
  end
  add({ "envTab", "envA", "envD", "envS", "envR" })
  for _, id in ipairs(ENV_EXTRA[I.envTab]) do if id ~= "fenv" or sl ~= "filter" then t[#t + 1] = id end end
  return t
end

local function optsOf(p) return type(p.opts) == "function" and p.opts() or p.opts end

local function valueText(p, it)
  local v = p.get(it)
  if p.kind == "patch" then return p.get()
  elseif p.kind == "rack" then return I.slotTitle(it, I.slot)
  elseif p.fmtL then return p.fmtL(it)
  elseif p.kind == "layer" then
    return string.format("%d/%d %s", I.layer, Song.MAX_LAYERS, it.on ~= false and "ON" or "OFF")
  elseif p.kind == "bool" then return v and "ON" or "OFF"
  elseif p.kind == "sample" or p.kind == "multi" then return v and baseName(v) or "(none)"
  elseif p.kind == "preset" then return presetName(it)
  elseif p.kind == "note" then return Song.noteName(v)
  elseif p.kind == "enum" or p.kind == "action" then return p.optLabel and p.optLabel(v) or tostring(v)
  elseif p.fmt then return p.fmt(v) end
  return tostring(v)
end
I.valueText = valueText

------------------------------------------------------------------ changing values

-- run fn(layer) as one undo step on the edited layer
local function change(fn)
  A.edit()
  fn(cur(true))
end

-- left/right on control p (sgn -1 / +1); big = hold A (or Shift with the mouse)
local function adjust(d, bigStep, id)
  local p = P[id or I.sel]
  if not p then return end
  local sgn = (d == "right" or d == 1) and 1 or -1
  local big = bigStep or A.held.a
  if p.kind == "layer" then selectLayer(I.layer + sgn); return end
  if p.kind == "draw" or p.kind == "open" then return end
  if p.kind == "rack" then
    local a, m = I.visibleRack(cur())
    local list = {}
    for _, id in ipairs(a) do list[#list + 1] = id end
    for _, id in ipairs(m) do list[#list + 1] = id end
    local idx = 1
    for i, id in ipairs(list) do if id == I.slot then idx = i end end
    I.slot = list[(idx - 1 + sgn) % #list + 1]
    return
  end
  if p.kind == "patch" then I.stepPreset(sgn, big); return end
  if p.kind == "tab" then
    if p.opts then
      local o, idx = p.opts, 1
      for i, v in ipairs(o) do if v == p.get() then idx = i end end
      p.set(nil, o[(idx - 1 + sgn) % #o + 1])
    else
      p.set(nil, (p.get() - 1 + sgn) % (p.hi - p.lo + 1) + p.lo)
    end
    return
  end
  if p.ui then
    p.set(nil, clamp(p.get() + sgn * (big and p.big or p.step), p.lo, p.hi, p.lo))
    return
  end
  local it = cur()
  if p.kind == "enum" then
    local o = optsOf(p)
    local idx = 0
    for i, v in ipairs(o) do if v == p.get(it) then idx = i end end
    if idx == 0 then idx = sgn > 0 and 0 or 1 end
    local v = o[(idx - 1 + sgn) % #o + 1]
    change(function(L) p.set(L, v) end)
  elseif p.kind == "action" then
    I.dropdown(p)
  elseif p.kind == "sample" then
    local list = sampleList()
    if #list == 0 then A.say("No samples. Copy .wav/.ogg/.flac files into dragonsynth/gamedata/samples"); return end
    local idx = 0
    for i, f in ipairs(list) do if f == it.sample then idx = i end end
    idx = (idx - 1 + sgn) % #list + 1
    change(function(L)
      L.sample = list[idx]
      if L.osc ~= "gran" then L.wave, L.osc = "sample", "sample" end
      setName(L, baseName(list[idx]))
      if not A.engine:getSample(L.sample) then A.say("Could not load " .. L.sample) end
    end)
  elseif p.kind == "multi" then
    local list = multiList()
    if #list == 0 then A.say("No .sfz or .sf2 files in samples/ (use the AUTO SAMPLER screen, record takes, or copy them there)"); return end
    local idx = 0
    for i, f in ipairs(list) do if f == it.multi then idx = i end end
    idx = (idx - 1 + sgn) % #list + 1
    change(function(L) I.assignMulti(L, list[idx]) end)
  elseif p.kind == "preset" then
    if it.multi and it.multi:lower():match("%.sf2$") then
      local sf = A.sf2Info(it.multi)
      if sf and #sf.presets > 0 then
        change(function(L)
          L.preset = (L.preset - 1 + sgn * (big and 10 or 1)) % #sf.presets + 1
          local pr = sf.presets[L.preset]
          setName(L, pr.name:sub(1, 16))
          local m = A.engine:getMulti(L.multi, L.preset)
          if m then A.say(string.format("%s: %d regions", pr.name, #m.regions)) end
        end)
      end
    end
  elseif p.kind == "note" then
    change(function(L) p.set(L, clamp(p.get(L) + sgn * (big and 12 or 1), 0, Song.MAX_NOTE, 48)); keepOrder(L, p.key) end)
  elseif p.kind == "bool" then
    change(function(L) p.set(L, not p.get(L)) end)
  else
    change(function(L) p.set(L, clamp(p.get(L) + sgn * (big and p.big or p.step), p.lo, p.hi, p.get(L))); keepOrder(L, p.key) end)
  end
end
I.adjust = adjust

-- drop-down list for an enum or action control (tap A on the Brick, click with the mouse)
-- the TABLE list: 256 built-in tables in families, then your WAV tables (each list scrolls, with a scroll bar)
function I.tableMenu()
  local now = cur().wt or "BASIC"
  local groups, order = {}, {}
  for _, n in ipairs(tableList()) do
    local d = Synth.TABLES[Synth.TABLE_BY_NAME[n] or 0]
    local fam = (n:sub(1, 5) == "file:") and "YOUR WAV FILES" or (d and d.family) or "OTHER"
    if not groups[fam] then groups[fam] = {}; order[#order + 1] = fam end
    table.insert(groups[fam], n)
  end
  local function pick(title, names)
    local items = {}
    for _, n in ipairs(names) do
      local d = Synth.TABLES[Synth.TABLE_BY_NAME[n] or 0]
      items[#items + 1] = { label = (n == now and "> " or "  ") .. string.format("%-16s %s", tableLabel(n), d and d.desc or ""):sub(1, 44),
        fn = function() I.sel = "wt"; change(function(L) L.wt = n end); A.say("Wavetable: " .. tableLabel(n)) end }
    end
    A.openMenu(title, items)
    for i, n in ipairs(names) do if n == now then A.menu.sel = i end end
  end
  local all = tableList()
  local items = { { label = string.format("All tables (%d)...", #all), fn = function() pick("ALL WAVETABLES", all) end } }
  for _, fam in ipairs(order) do
    local names = groups[fam]
    local has = false
    for _, n in ipairs(names) do if n == now then has = true end end
    items[#items + 1] = { label = string.format("%s%-16s %3d tables", has and "> " or "  ", fam, #names),
      fn = function() pick(fam .. "  (wavetables)", names) end }
  end
  A.openMenu("WAVETABLE  -  pick a family   (layer " .. I.layer .. ")", items)
  for i = 2, #items do if items[i].label:sub(1, 2) == "> " then A.menu.sel = i end end
end

function I.dropdown(p)
  p = type(p) == "string" and P[p] or p
  if p.id == "wt" then I.tableMenu(); return end
  if p.kind == "sample" or p.kind == "multi" then
    -- the files in samples/ (and its folders: recorded/, edited/, imported modules)
    local list = p.kind == "sample" and sampleList() or multiList()
    if #list == 0 and p.kind ~= "sample" then A.say("No files in samples/ yet: RECORD one, or copy files there"); return end
    local now = cur()[p.kind]
    local items = {}
    local off = 0
    if p.kind == "sample" then
      items[1] = { label = "  ONLINE LIBRARY...  (browse, preview, download)", fn = I.openLibrary }
      off = 1
    end
    for _, f in ipairs(list) do
      items[#items + 1] = { label = (f == now and "> " or "  ") .. f, fn = function()
        change(function(L)
          if p.kind == "sample" then
            L.sample = f
            if L.osc ~= "gran" then L.wave, L.osc = "sample", "sample" end
            setName(L, baseName(f))
            if not A.engine:getSample(f) then A.say("Could not load " .. f) end
          else I.assignMulti(L, f) end
        end)
      end }
    end
    A.openMenu((p.kind == "sample" and "SAMPLE FILE" or "MULTI-SAMPLE") .. string.format("   (layer %d)", I.layer), items)
    for i, f in ipairs(list) do if f == now then A.menu.sel = i + off end end
    return
  end
  local o = optsOf(p)
  local items = {}
  local now = (p.kind == "enum") and p.get(cur()) or nil
  for _, v in ipairs(o) do
    items[#items + 1] = { label = (v == now and "> " or "  ") .. (p.optLabel and p.optLabel(v) or tostring(v)),
      fn = function() change(function(L) p.set(L, v) end) end }
  end
  A.openMenu(p.label:upper() .. string.format("   (layer %d)", I.layer), items)
  if now then for i, v in ipairs(o) do if v == now then A.menu.sel = i end end end
end

------------------------------------------------------------------ rack: load, unload, move

-- swap effect slots a and b of the edited layer
function I.moveFx(a, b)
  if a < 1 or b < 1 or a > Song.NUM_AFX or b > Song.NUM_AFX or a == b then return end
  change(function(L)
    ensureMods(L)
    L.afx[a], L.afx[b] = L.afx[b], L.afx[a]
  end)
  if I.slot == "fx" .. a then I.slot = "fx" .. b end
  A.say(string.format("Effect moved to slot %d", b))
end

-- unload the module in a slot (the oscillator and the matrix stay; the matrix is cleared instead)
function I.unloadSlot(id)
  id = id or I.slot
  if id == "osc" then A.say("Every layer needs its oscillator: change the MODULE instead"); return end
  local k = slotNum(id)
  change(function(L)
    ensureMods(L)
    if id == "filter" then L.fon = false
    elseif id == "matrix" then for r = 1, Song.MX_SIZE do for c = 1, Song.MX_SIZE do L.mx.amt[r][c] = 0 end end
    elseif id:sub(1, 2) == "fx" then L.afx[k] = Song.newAfx("off")
    else
      L.lfos[k].on = nil
      for r = 1, Song.MX_SIZE do
        if L.mx.src[r] == "lfo" .. k then for c = 1, Song.MX_SIZE do L.mx.amt[r][c] = 0 end end
      end
    end
  end)
  A.say(id == "matrix" and "Matrix cleared" or (id:upper() .. " unloaded"))
end

-- tap A on the RACK (or click a slot): what can go in this slot
function I.slotMenu(id)
  id = id or I.slot
  I.slot = id
  local L = cur()
  ensureMods(L)
  local items = {}
  local k = slotNum(id)
  local function item(label, fn) items[#items + 1] = { label = label, fn = fn } end
  local title
  if id == "osc" then I.dropdown("module"); return
  elseif id == "filter" then
    title = "FILTER SLOT"
    for _, t in ipairs(Song.FILTER_TYPES) do
      item((Song.filterLoaded(L) and L.ftype == t and "> " or "  ") .. "Load filter " .. Song.FILTER_TYPE_LABEL[t],
        function() change(function(T) T.fon = true; T.ftype = t end) end)
    end
    item("  Unload (bypass the filter)", function() I.unloadSlot("filter") end)
  elseif id == "matrix" then
    title = "MOD MATRIX"
    item("  Clear all amounts", function() I.unloadSlot("matrix") end)
    item("  Reset sources and destinations", function()
      change(function(T) T.mx = Song.defaultMatrix() end) end)
  elseif id:sub(1, 2) == "fx" then
    title = "EFFECT SLOT " .. k
    local now = L.afx[k].type
    for _, t in ipairs(Song.AFX_TYPES) do
      if t ~= "off" then
        item((now == t and "> " or "  ") .. Song.AFX_LABEL[t], function()
          change(function(T) ensureMods(T).afx[k] = Song.newAfx(t) end)
          if I.sel == "addFx" then I.sel = "fxType" end end)
      end
    end
    item("  (empty) unload", function() I.unloadSlot(id) end)
    item("  Move left  (earlier in the chain)", function() I.moveFx(k, k - 1) end)
    item("  Move right (later in the chain)", function() I.moveFx(k, k + 1) end)
  else
    title = "LFO SLOT " .. k
    for _, w in ipairs(Song.LFO_WAVES) do
      item((Song.lfoLoaded(L, k) and L.lfos[k].wave == w and "> " or "  ") .. "Load LFO " .. k .. ": " .. Song.LFO_WAVE_LABEL[w],
        function()
          change(function(T) local o = ensureMods(T).lfos[k]; o.on = true; o.wave = w end)
          if I.sel == "addLfo" then I.sel = "lfoWave" end
        end)
    end
    item("  Unload (clears its matrix rows)", function() I.unloadSlot(id) end)
  end
  A.openMenu(title .. string.format("   (layer %d)", I.layer), items)
end

------------------------------------------------------------------ the song's instruments: used ones + one empty slot

-- the edited slot is empty (no instrument made there yet)
function I.emptySlot() return not A.insUsed(A.ins) end

-- L1/R1: the used instruments, then the empty slot for a new one (wraps)
function I.stepIns(d)
  A.ins = A.stepIns(A.ins, d, true, true)
  I.layer = 1
  I.emptySel = 1
  -- PATCH MEMORY shows the song's instruments (SONG tab), scrolled to the selected one; on the PRESET control
  -- up/down bring the presets back (I.dir)
  I.browse, I.autoBrowse = "song", I.sel == "patch"
  if I.emptySlot() then A.say(string.format("Slot %02d is empty: A = + NEW INSTRUMENT", A.ins))
  else A.say(string.format("Instrument %02d %s", A.ins, A.song.instruments[A.ins].name)) end
end

-- make an instrument in the empty slot (a plain saw); fromPreset: then the preset browser picks its sound
function I.createIns(fromPreset)
  A.edit()
  local ins = Song.newInstrument("saw", string.format("Instrument %02d", A.ins))
  A.song.instruments[A.ins] = ins
  I.layer, I.slot = 1, "osc"
  if fromPreset then
    I.browse, I.sel, I.autoBrowse = "factory", "patch", false
    I.scrollTo = I.currentPreset and I.currentPreset() or nil
    A.say(string.format("Instrument %02d made: pick its sound (up/down = presets, A = categories)", A.ins))
  else
    I.sel = "module"
    A.say(string.format("Instrument %02d made - a new empty slot follows it", A.ins))
  end
end

------------------------------------------------------------------ input

function I.press(b)
  if SE.active() and SE.press(b) then return end
  if b == "x" then A.engine:previewOn(A.ins, I.PREVIEW_NOTE); return end
  if I.pen then
    if b == "a" then A.edit(); I.penWrite() end
    return
  end
  if b == "l1" or b == "r1" then I.stepIns(b == "l1" and -1 or 1)
  elseif I.emptySlot() then
    -- an empty slot: only the + NEW buttons (A on release), START and the menu
    if b == "start" then A.toggleSong() elseif b == "a" then A.aUsed = false end
  elseif b == "l2" or b == "r2" then selectLayer(I.layer + (b == "l2" and -1 or 1))
  elseif b == "start" then A.toggleSong()
  elseif b == "a" then A.aUsed = false
  elseif b == "b" then
    -- B is back (and a modifier: hold B + D-pad = modulation); A+B resets the control
    A.bUsed = false
    if A.held.a then A.aUsed, A.bUsed = true, true; I.resetSel() end
  end
end

-- the recorder and the sample editor (sampedit.lua) for the edited layer
function I.record(mode)
  local L = cur(true)
  if L.osc ~= "sample" and L.osc ~= "gran" then A.say("Recording is for SAMPLE and GRANULAR layers (MODULE)"); return end
  I.editing = false
  SE.openRec(A.ins, I.layer, mode)
end
function I.editSample()
  I.editing = false
  SE.open(A.ins, I.layer)
end
I.SE = SE

function I.copy()
  A.insClip = Song.copyInstrument(A.song.instruments[A.ins])
  A.say("Instrument copied   (MENU: paste instrument)")
end

function I.release(b)
  if SE.active() and SE.release(b) then return end
  if b == "x" then A.engine:previewOff(); return end
  if I.pen then
    if b == "b" then I.closeDraw() end
    return
  end
  if I.emptySlot() and b == "a" then
    if not A.aUsed then if I.emptySel == 2 then I.createIns(true) else I.createIns(false) end end
    return
  end
  if b == "y" then A.engine:previewOff()
  elseif b == "b" then
    if not A.bUsed and not A.held.a then
      if I.editing then I.setEditing(false); A.say("Edit mode off")
      else A.goScreen("pattern") end
    end
  elseif b == "a" and not A.aUsed then
    -- tap A: a list opens its drop-down, a switch toggles, DRAW / RECORD / EDIT open (values: up/down)
    local p = P[I.sel]
    if p and p.kind == "patch" then I.categoryMenu()
    elseif p and p.kind == "draw" then I.openDraw()
    elseif p and p.kind == "open" then p.open()
    elseif p and p.kind == "rack" then I.slotMenu(I.slot)
    elseif p and (p.kind == "enum" or p.kind == "action") then I.dropdown(p)
    elseif p and p.kind == "bool" then adjust("right")
    elseif p and p.kind == "tab" then adjust("right")
    elseif p and (p.kind == "sample" or p.kind == "multi") then I.dropdown(p)
    elseif p and p.kind == "preset" then adjust("right") end
  end
end

-- up/down walk the controls of this layer's module
-- edit mode (tap A on a knob / value): up/down change it, left/right go to the next control, B leaves it
I.editing = false
function I.setEditing(on)
  I.editing = on and true or false
  if on then A.say("EDIT: up/down change (hold A = bigger)   left/right: next control   B: leave edit mode") end
end

-- A+B: the selected control back to its default
function I.resetSel()
  local p = P[I.sel]
  local it = cur()
  if p and p.key and DEFAULTS[p.key] ~= nil and type(DEFAULTS[p.key]) ~= "table" then
    if it[p.key] ~= DEFAULTS[p.key] then change(function(L) L[p.key] = DEFAULTS[p.key]; keepOrder(L, p.key) end) end
    A.say((p.label or I.sel) .. " reset")
  else
    A.say("This control has no default to reset to")
  end
end

function I.paste()
  if not A.insClip then A.say("Nothing copied yet (X copies the instrument)"); return end
  A.edit()
  A.song.instruments[A.ins] = Song.copyInstrument(A.insClip)
  A.say("Instrument pasted")
end

------------------------------------------------------------------ wave drawing (VA oscillator, wave "draw")
-- I.pen = { x = 1..DRAW_N, y = -1..1 }: the pen on the waveform CRT. D-pad moves it, A draws (hold A and move
-- to draw a line), Y opens the wave tools, B leaves. The oscillator's current wave is copied in first.
local DN = Song.DRAW_N
local PEN_STEP = 1 / 16

function I.openDraw()
  local L = cur(true)
  if L.osc ~= "va" and L.osc ~= "morph" then A.say("Wave drawing is for VA and MORPH oscillators (MODULE: VA)"); return end
  local o = L.oscs[I.vaTab]
  A.edit()
  if o.wave ~= "draw" then
    -- start from the wave the oscillator has now
    local t = {}
    for i = 1, DN do
      local ph = (i - 1) / DN
      local v = I.vaWave(o.wave, ph)
      if o.wave == "saw" then v = v / 0.6 elseif o.wave:match("pulse") or o.wave == "square" then v = v * 2 end
      t[i] = max(-1, min(1, v))
    end
    o.table, o.wave, o.on = t, "draw", true
    if o.level <= 0 then o.level = 100 end
  end
  Song.drawTable(o)
  I.pen = { x = 1, y = o.table[1] }
  I.sel = "vaDraw"
  I.editing = false
  A.say("DRAW: D-pad moves the pen   A: draw (hold A + D-pad: draw a line)   Y: wave tools   X: hear C-3   B: done")
end

function I.closeDraw()
  I.pen = nil
  A.say("Wave drawing done")
end

local function drawOsc() return cur(true).oscs[I.vaTab] end

-- put the pen's value at point x (and a straight line from the last drawn point when moving with A held)
function I.penWrite(fromX)
  local t = Song.drawTable(drawOsc())
  local d = I.pen
  if fromX and fromX ~= d.x then
    local y0 = t[fromX]
    local n = math.abs(d.x - fromX)
    for k = 1, n do
      local x = fromX + (d.x > fromX and k or -k)
      t[x] = y0 + (d.y - y0) * k / n
    end
  end
  t[d.x] = d.y
  A.editCount = A.editCount + 1; A.dirty = true
end

-- the wave tools (Y in draw mode)
local function waveTool(name, fn)
  return { label = name, fn = function()
    A.edit()
    local o = drawOsc()
    local t = Song.drawTable(o)
    local r = fn(t) or t
    for i = 1, DN do t[i] = max(-1, min(1, r[i] or 0)) end
    A.editCount = A.editCount + 1
    I.pen.y = t[I.pen.x]
    A.say("Wave: " .. name)
  end }
end

local function shape(f) return function(t) for i = 1, DN do t[i] = f((i - 1) / DN) end end end

function I.drawMenu()
  A.openMenu("WAVE TOOLS  -  OSC " .. I.vaTab, {
    waveTool("Normalize (loudest point to full)", function(t)
      local m = 0
      for i = 1, DN do m = max(m, math.abs(t[i])) end
      if m > 0 then for i = 1, DN do t[i] = t[i] / m end end
    end),
    waveTool("Remove DC (centre the wave)", function(t)
      local s = 0
      for i = 1, DN do s = s + t[i] end
      for i = 1, DN do t[i] = t[i] - s / DN end
    end),
    waveTool("Smooth", function(t)
      local r = {}
      for i = 1, DN do r[i] = (t[(i - 2) % DN + 1] + 2 * t[i] + t[i % DN + 1]) / 4 end
      return r
    end),
    waveTool("Fade in", function(t) for i = 1, DN do t[i] = t[i] * (i - 1) / (DN - 1) end end),
    waveTool("Fade out", function(t) for i = 1, DN do t[i] = t[i] * (DN - i) / (DN - 1) end end),
    waveTool("Reverse", function(t)
      local r = {}
      for i = 1, DN do r[i] = t[DN + 1 - i] end
      return r
    end),
    waveTool("Invert (upside down)", function(t) for i = 1, DN do t[i] = -t[i] end end),
    waveTool("Mirror (second half = first half reversed)", function(t)
      for i = 1, DN / 2 do t[DN + 1 - i] = -t[i] end
    end),
    waveTool("Double (two cycles)", function(t)
      local r = {}
      for i = 1, DN do r[i] = t[((i - 1) * 2) % DN + 1] end
      return r
    end),
    waveTool("Shift phase by a quarter", function(t)
      local r = {}
      for i = 1, DN do r[i] = t[(i - 1 + DN / 4) % DN + 1] end
      return r
    end),
    waveTool("Quantize (8 steps, bit-crushed)", function(t)
      for i = 1, DN do t[i] = floor(t[i] * 4 + 0.5) / 4 end
    end),
    waveTool("Randomize (new random wave)", function(t)
      local v = 0
      for i = 1, DN do v = max(-1, min(1, v + (math.random() * 2 - 1) * 0.5)); t[i] = v end
    end),
    waveTool("Add noise (rough edges)", function(t)
      for i = 1, DN do t[i] = t[i] + (math.random() * 2 - 1) * 0.15 end
    end),
    waveTool("Shape: sine", shape(function(ph) return math.sin(ph * 2 * math.pi) end)),
    waveTool("Shape: triangle", shape(function(ph) return ph < 0.5 and 4 * ph - 1 or 3 - 4 * ph end)),
    waveTool("Shape: saw", shape(function(ph) return 2 * ph - 1 end)),
    waveTool("Shape: square", shape(function(ph) return ph < 0.5 and 1 or -1 end)),
    waveTool("Clear (silence)", shape(function() return 0 end)),
  })
end

function I.drawDir(d)
  local dr = I.pen
  if d == "left" or d == "right" then
    local from = dr.x
    dr.x = clamp(dr.x + (d == "right" and 1 or -1), 1, DN, 1)
    if A.held.a then A.aUsed = true; I.penWrite(from)
    else dr.y = drawOsc().table[dr.x] end
  else
    dr.y = max(-1, min(1, floor((dr.y + (d == "up" and PEN_STEP or -PEN_STEP)) / PEN_STEP + 0.5) * PEN_STEP))
    if A.held.a then A.aUsed = true; I.penWrite() end
  end
end

-- X anywhere on the instrument screen: hear the instrument on C-3 while X is held
I.PREVIEW_NOTE = 36

function I.dir(d)
  if SE.active() and SE.dir(d) then return end
  if I.pen then I.drawDir(d); return end
  if I.emptySlot() and not A.held.y then
    -- the empty slot: left/right (or up/down) choose + NEW INSTRUMENT / + NEW FROM A PRESET
    I.emptySel = 3 - (I.emptySel or 1)
    return
  end
  -- holding Y plays the preview note: the D-pad walks the piano (left/right = semitone, up/down = octave)
  if A.held.y then
    A.yUsed = true          -- Y + D-pad plays; Y alone opens the menu
    I.previewStep((d == "left" and -1) or (d == "right" and 1) or (d == "up" and 12) or -12)
    return
  end
  -- holding B: the selected control's modulation (up/down = amount, left/right = which source)
  if A.held.b then
    A.bUsed = true
    I.ringDir(({ up = "right", down = "left", left = "up", right = "down" })[d])
    return
  end
  local it = cur()
  -- left/right: previous / next control; up/down: change its value (no edit mode). Lists that read top to
  -- bottom (preset browser, rack slots, drop-downs, files) go up = previous, down = next; values go up = more.
  if d == "left" or d == "right" then
    local list = I.params(it)
    local idx = 1
    for i, id in ipairs(list) do if id == I.sel then idx = i end end
    idx = (idx - 1 + (d == "left" and -1 or 1)) % #list + 1
    I.sel = list[idx]
    I.followBrowse()
  else
    local p = P[I.sel]
    local up = d == "up"
    local k = p and p.kind
    -- the PRESET control after L1/R1 showed the instruments: up/down browse the presets again
    if k == "patch" and I.browse == "song" then I.followBrowse() end
    local numeric = k == "enum" and type((optsOf(p) or {})[1]) == "number"     -- e.g. FM ratios: up = more
    if not numeric and (k == "patch" or k == "rack" or k == "enum" or k == "action" or k == "sample" or k == "multi"
      or k == "preset") then
      up = not up
    end
    adjust(up and "right" or "left"); if A.held.a then A.aUsed = true end
  end
end

-- on the PRESET control PATCH MEMORY becomes the preset browser; leaving it shows the instruments again
function I.followBrowse()
  if I.sel == "patch" then
    if I.autoBrowse or I.browse == "song" then
      local pl = presetList()
      local k = currentPreset(pl)
      I.browse = (k and pl[k].kind == "user") and "user" or "factory"
      I.autoBrowse, I.scrollTo = true, k
      if not k then I.browseFirst = 1 end
    end
  elseif I.autoBrowse then
    I.browse, I.autoBrowse = "song", false
  end
end

------------------------------------------------------------------ menu (MENU button, right-click)

local layerClip = nil

local function factoryMenu()
  local items = {}
  for _, cat in ipairs(Presets.CATEGORIES) do
    items[#items + 1] = { label = cat .. string.format("   (%d)", #Presets.byCat[cat]), fn = function()
      local sub = {}
      for _, i in ipairs(Presets.byCat[cat]) do
        local p = Presets.list[i]
        sub[#sub + 1] = { label = string.format("%-16s %s", p.name, Song.MODULE_LABEL[p.osc] or ""), fn = function()
          A.edit()
          Presets.apply(A.song.instruments[A.ins], i)
          I.layer = 1
          A.say(string.format("Factory preset %s / %s -> instrument %02d   (hold Y to hear it)", cat, p.name, A.ins))
        end }
      end
      A.openMenu("FACTORY PRESETS - " .. cat, sub)
    end }
  end
  A.openMenu(string.format("FACTORY PRESETS (%d, read-only)", #Presets.list), items)
end

-- jump to a category (tap A on PRESET): the browser opens at its first preset
function I.categoryMenu()
  local items = {}
  local list = presetList()
  local cats, seen = {}, {}
  for k, e in ipairs(list) do if not seen[e.cat] then seen[e.cat] = k; cats[#cats + 1] = e.cat end end
  for _, cat in ipairs(cats) do
    local n = 0
    for _, e in ipairs(list) do if e.cat == cat then n = n + 1 end end
    items[#items + 1] = { label = string.format("%-8s (%d)", cat, n), fn = function() loadPreset(seen[cat], list) end }
  end
  A.openMenu("PRESET CATEGORIES  -  then left/right on PRESET steps through them", items)
end

local function songList()
  local out = {}
  for _, f in ipairs(A.listFiles("songs", { dsy = true, btk = true }, 2)) do out[#out + 1] = f end
  return out
end

local function userMenu()
  local s = A.song
  local items = {
    { label = "Save this instrument as a user preset", fn = function()
      A.edit()
      local n = Presets.saveUser(s, A.song.instruments[A.ins])
      if n then A.say(string.format("User preset %d: %s (kept in this song)", n, A.song.instruments[A.ins].name))
      else A.say("This song already has 256 user presets") end
    end },
  }
  for i, p in ipairs(s.presets or {}) do
    items[#items + 1] = { label = string.format("Load  %02d %s", i, p.name), fn = function()
      A.edit()
      Presets.loadUser(s, A.song.instruments[A.ins], i)
      I.layer = 1
      A.say(string.format("User preset %s -> instrument %02d", p.name, A.ins))
    end }
  end
  if #(s.presets or {}) > 0 then
    items[#items + 1] = { label = "Delete a user preset...", fn = function()
      local sub = {}
      for i, p in ipairs(s.presets) do
        sub[#sub + 1] = { label = string.format("Delete %02d %s", i, p.name), fn = function()
          A.edit(); Presets.deleteUser(s, i); A.say("Deleted user preset " .. p.name) end }
      end
      A.openMenu("DELETE A USER PRESET", sub)
    end }
  end
  items[#items + 1] = { label = "Import the user presets of another song...", fn = function()
    local sub = {}
    for _, f in ipairs(songList()) do
      sub[#sub + 1] = { label = f, fn = function()
        local data = love.filesystem.read("songs/" .. f)
        local other = data and Song.deserialize(data)
        if not other then A.say("Could not read " .. f); return end
        A.edit()
        local n = Presets.importUser(s, other)
        A.say(string.format("Imported %d user presets from %s", n, f))
      end }
    end
    if #sub == 0 then A.say("No songs in songs/"); return end
    A.openMenu("IMPORT USER PRESETS FROM", sub)
  end }
  A.openMenu(string.format("USER PRESETS OF THIS SONG (%d)", #(s.presets or {})), items)
end

-- the online sample library (onlinelib.lua): "use on layer" puts the download on the edited layer,
-- with the root note from the file name when it has one (Piano_C4.wav)
function I.openLibrary()
  local OL = require("onlinelib")
  OL.open({ useLabel = "Download and use on instrument " .. A.ins .. " layer " .. I.layer, onUse = function(file, root)
    change(function(L)
      L.sample = file
      if L.osc ~= "gran" then L.wave, L.osc = "sample", "sample" end
      if root then L.root = root end
      setName(L, baseName(file))
    end)
    A.forgetFile(file)
    if not A.engine:getSample(file) then A.say("Could not load " .. file) end
    OL.close()
    A.say("Layer " .. I.layer .. " plays " .. file .. (root and ("  (root " .. Song.noteName(root) .. ")") or ""))
  end })
end

function I.openMenu()
  if SE.active() then SE.menu(); return end
  if I.pen then I.drawMenu(); return end
  local ins = A.song.instruments[A.ins]
  local items = {}
  local L = cur()
  if L.osc == "sample" or L.osc == "gran" then
    items[#items + 1] = { label = "Record a sample (microphone / resample)...", fn = function() I.record("single") end }
    if L.osc == "sample" then
      items[#items + 1] = { label = "Record a take into a multi-sample...", fn = function() I.record("multi") end }
    end
    items[#items + 1] = { label = "Edit the sample (CRT sample editor)", fn = I.editSample }
  end
  -- developer mode: save the edited sound over the factory preset it came from
  if A.isDev() then
    local fi
    for i, p in ipairs(Presets.list) do if p.name:sub(1, 16) == ins.name:sub(1, 16) then fi = i end end
    if fi then
      local pname = Presets.list[fi].name
      items[#items + 1] = { label = "DEV: save over factory preset " .. pname, fn = function()
        if Presets.devSave(ins, fi) then A.say("DEV: factory preset " .. pname .. " saved (presets_dev.lua)")
        else A.say("DEV: could not write presets_dev.lua") end end }
      if Presets.original[fi] then
        items[#items + 1] = { label = "DEV: revert factory preset " .. pname, fn = function()
          if Presets.devRevert(fi) then A.say("DEV: " .. pname .. " is the original again") end end }
      end
    else
      items[#items + 1] = { label = "DEV: (name the instrument like a factory preset to save over it)", dim = true, fn = function() end }
    end
  end
  if I.dstOf(I.sel) then
    local id = I.sel
    items[#items + 1] = { label = "Modulate " .. I.modLabel(id) .. " (pick sources)...", fn = function() I.modMenu(id) end }
  end
  if I.emptySlot() then
    table.insert(items, 1, { label = "+ New instrument (this empty slot)", fn = function() I.createIns(false) end })
    table.insert(items, 2, { label = "+ New instrument from a preset...", fn = function() I.createIns(true) end })
  end
  A.openMenu(string.format("INSTRUMENT %02d  -  %s   (layer %d)", A.ins, ins.name, I.layer), items)
  for _, x in ipairs({
    { label = "Browse presets (PATCH MEMORY)", fn = function()
      I.browse = "factory"; I.sel = "patch"; I.autoBrowse = false; I.scrollTo = I.currentPreset() end },
    { label = "Factory presets by category...", fn = factoryMenu },
    { label = "User presets of this song...", fn = userMenu },
    { label = "Device presets of " .. I.slot:upper() .. "...", fn = function()
      if #optsOf(P.devPreset) > 0 then I.sel = "devPreset"; I.dropdown("devPreset") else A.say("This rack slot has no presets") end end },
    { label = "Save device preset (" .. I.slot:upper() .. ")", fn = I.saveDevPreset },
    { label = "Delete this user device preset", dim = not DP.isUser(cur(), I.slot), fn = I.deleteDevPreset },
    { label = "Rack slot " .. I.slot:upper() .. ": load / change...", fn = function() I.slotMenu(I.slot) end },
    { label = "Rack slot " .. I.slot:upper() .. ": unload", fn = function() I.unloadSlot(I.slot) end },
    { label = "Oscillator module...", fn = function() I.dropdown("module") end },
    { label = "FM algorithm...", fn = function() I.dropdown("fmAlgo") end },
    { label = "Additive partial shape...", fn = function() I.dropdown("addShape") end },
    { label = "Copy instrument", fn = function() I.copy() end },
    { label = "Paste instrument", fn = function() I.paste() end },
    { label = "Layer on / off", fn = function() adjust("right", nil, "on") end },
    { label = "Copy layer", fn = function()
      layerClip = {}
      for k, v in pairs(cur()) do if k ~= "layers" and k ~= "name" then layerClip[k] = Song.copyValue(v) end end
      A.say("Layer " .. I.layer .. " copied") end },
    { label = "Paste layer", fn = function()
      if not layerClip then A.say("Copy a layer first"); return end
      A.edit()
      local it = cur(true)
      for k, v in pairs(layerClip) do it[k] = Song.copyValue(v) end
      A.say("Pasted into layer " .. I.layer) end },
    { label = "Clear layer", fn = function()
      if I.layer == 1 then A.say("Layer 1 is the instrument itself: use Reset to empty"); return end
      A.edit()
      if ins.layers then ins.layers[I.layer] = nil end
      A.say("Layer " .. I.layer .. " cleared") end },
    { label = "Split keyboard: this layer from the cursor key up", fn = function()
      A.edit()
      local it = cur(true)
      it.keyLo, it.on = A.last.note or 48, true
      if it.keyHi < it.keyLo then it.keyHi = Song.MAX_NOTE end
      A.say("Layer " .. I.layer .. " plays from " .. Song.noteName(it.keyLo) .. " up") end },
    { label = "Reset to empty", fn = function()
      A.edit(); A.song.instruments[A.ins] = Song.newInstrument("square", "Empty"); I.layer = 1 end },
    { label = "Online sample library (browse, preview, download)...", fn = I.openLibrary },
  }) do items[#items + 1] = x end
end

------------------------------------------------------------------ mouse helpers

local function fracOf(p, v)
  local f = (v - p.lo) / (p.hi - p.lo)
  if p.curve then f = f ^ (1 / p.curve) end
  return max(0, min(1, f))
end

local function setFrac(p, f)
  f = max(0, min(1, f))
  if p.curve then f = f ^ p.curve end
  local v = p.lo + (p.hi - p.lo) * f
  v = floor(v / (p.step or 1) + 0.5) * (p.step or 1)
  v = clamp(v, p.lo, p.hi, p.lo)
  if p.ui then p.set(nil, v); return end
  if p.get(cur()) ~= v then change(function(L) p.set(L, v); keepOrder(L, p.key) end) end
end

-- holding the mouse on a preview area plays the instrument (like holding Y)
local function previewHit(x, y, w, h)
  A.hit(x, y, w, h, {
    click = function(b) if b == 1 then A.engine:previewOn(A.ins, A.last.note) elseif b == 2 then I.openMenu() end end,
    up = function() A.engine:previewOff() end,
  })
end

local DEFAULTS = Song.newInstrument("square")

------------------------------------------------------------------ modulation display and assignment
-- Every modulatable control shows a green arc outside its knob: dim = the range the modulation can reach,
-- bright = from the set value to where the modulation is now. With no note playing the screen runs a preview
-- (LFOs free-running, envelopes on a repeating virtual note); a playing note shows the engine's live values.

local NDST = Engine.NUM_DST
local DSTI = Engine.DST_ID
local envMod = Engine.envMod
local ENV_PRE = { amp = "amp", filter = "flt", pitch = "pit", mod = "mod" }
local ENV_J = { envA = 1, envD = 2, envS = 3, envR = 4 }
local STAGE = { "A", "D", "S", "R" }

-- the matrix destination a control feeds (nil = it can't be modulated)
local CTRL_DST = { wtPos = "wtpos", cut = "cut", res = "res", drive = "drive", vol = "level", pan = "pan", detune = "fine",
  transpose = "pitch", fmFb = "fmfb" }
local function dstOf(id)
  if id == "lfoRate" then local k = slotNum(); return k >= 1 and ("lfo" .. k .. "rate") or nil end
  if id == "fxMix" then local k = slotNum(); return k >= 1 and ("fx" .. k) or nil end
  local j = ENV_J[id]
  if j then return ENV_PRE[I.envTab] .. STAGE[j] end
  return CTRL_DST[id]
end
I.dstOf = dstOf

local function ctrlLabel(id)
  if id == "fmFb" then return "FM FEEDBACK" end
  local d = dstOf(id)
  return d and Song.MX_DEST_LABEL[d] or (P[id] and P[id].short) or id
end
I.modLabel = ctrlLabel

-- live engine values of the edited layer (A.engine.mon), nil when no voice of it played in the last 0.15 s
local function liveMon(it)
  local e = A.engine
  local m = e and e.mon
  if not m or e.watchL ~= it then return nil end
  local now = love.timer.getTime()
  if m.n ~= I.monN then
    if I.monN then I.monT = now end     -- the first look only records the count
    I.monN = m.n
  end
  if I.monT and now - I.monT < 0.15 then return m end
end

-- the values the modulated parameters take for a set of raw terms
-- T: dv[1..NDST] = matrix sums, md = MOD envelope x amount, fet = filter envelope x amount, scan = table scan
local function derive(it, T)
  local dv, md = T.dv, T.md or 0
  local mdest = it.mdest
  local o = { dv = dv }
  local function mdv(name) return mdest == name and md or 0 end
  o.wtpos = max(0, min(100, (it.wtPos or 0) + (T.scan or 0) + (mdv("wtpos") + dv[8]) * 100))
  o.cutMod = (mdv("cut") + dv[3]) * 100
  o.cut = max(0, min(100, (it.cut or 100) + (T.fet or 0) + o.cutMod))
  o.res = max(0, min(100, (it.res or 0) + dv[4] * 100))
  o.drive = max(0, min(100, (it.drive or 0) + dv[5] * 100))
  o.lvl = max(0, 1 + mdv("level")) * max(0, 1 + dv[6])
  o.pan = (mdv("pan") + dv[7]) * 0.5 * 64
  o.fine = mdv("fine") + dv[2]
  o.pitch = dv[1] * 12
  o.fb = mdv("fb") + dv[9]
  o.env = {}
  for tab, pre in pairs(ENV_PRE) do
    local k, e = ENVK[tab], {}
    for j = 1, 4 do e[j] = envMod(it[k[j]] or 0, j, dv[DSTI[pre .. STAGE[j]]]) end
    o.env[tab] = e
  end
  return o
end

-- source ranges (LFO, key and random are bipolar)
local SRC_LO = { lfo1 = -1, lfo2 = -1, lfo3 = -1, lfo4 = -1, lfo5 = -1, lfo6 = -1, key = -1, rand = -1 }

local function routesOf(it)
  local mx, out = it.mx, {}
  if not mx then return out end
  for r = 1, Song.MX_SIZE do
    local s = mx.src[r]
    if s and s ~= "none" then
      for c = 1, Song.MX_SIZE do
        local d, a = mx.dst[c], mx.amt[r][c] or 0
        if a ~= 0 and d and DSTI[d] then out[#out + 1] = { s = s, d = DSTI[d], a = a / 100, row = r, col = c } end
      end
    end
  end
  return out
end

local function hash(n) local x = math.sin(n * 12.9898 + 78.233) * 43758.5453; return (x - floor(x)) * 2 - 1 end

local function lfoAt(o, tau, tg, cyc)
  local hz = A.engine:lfoHz(o)
  local tms = tau * 1000
  local tot = (o.phase or 0) / 100 + hz * (o.mode == "free" and tg or tau)
  if o.mode == "once" and hz * tau >= 1 then tot = 0.99999 end
  local ph = tot - floor(tot)
  local w, y = o.wave
  if w == "sine" then y = math.sin(ph * 2 * math.pi)
  elseif w == "tri" then y = (ph < 0.25 and 4 * ph) or (ph < 0.75 and 2 - 4 * ph) or (4 * ph - 4)
  elseif w == "saw" then y = 2 * ph - 1
  elseif w == "ramp" then y = 1 - 2 * ph
  elseif w == "square" then y = ph < 0.5 and 1 or -1
  elseif w == "sh" then y = hash(floor(tot) + cyc * 977)
  else
    local n = floor(tot) + cyc * 977
    local a, b = hash(n - 1), hash(n)
    y = a + (b - a) * (0.5 - 0.5 * math.cos(math.pi * ph))
  end
  local d, f = o.delay or 0, o.fade or 0
  if tms < d then y = 0 elseif f > 0 and tms < d + f then y = y * (tms - d) / f end
  return y
end

-- an envelope (tab) on the virtual note: held for `hold` seconds, then released (linear stages, like the engine)
local function envAt(it, tab, tau, hold)
  local k = ENVK[tab]
  local a, d, s, r = it[k[1]] or 0, it[k[2]] or 0, (it[k[3]] or 0) / 100, it[k[4]] or 0
  local function lv(t)
    local ms = t * 1000
    if ms < a then return ms / a end
    ms = ms - a
    if ms < d then return 1 - (1 - s) * ms / d end
    return s
  end
  if tau < hold then return lv(tau) end
  return lv(hold) * max(0, 1 - (tau - hold) * 1000 / max(1, r))
end

-- the preview: raw terms for "now" on a repeating virtual note
local function previewTerms(it, routes)
  local now = love.timer.getTime()
  I.pvT0 = I.pvT0 or now
  local longest, rel = 0, 0
  for tab in pairs(ENV_PRE) do
    local k = ENVK[tab]
    longest = max(longest, (it[k[1]] or 0) + (it[k[2]] or 0))
    rel = max(rel, it[k[4]] or 0)
  end
  local hold = max(1.2, min(6, longest / 1000 + 0.8))
  local relT = max(0.2, min(4, rel / 1000))
  local cycle = hold + relT + 0.3
  local tg = now - I.pvT0
  local cyc = floor(tg / cycle)
  local tau = tg - cyc * cycle
  local sv = {}
  local lfos = it.lfos or {}
  for k = 1, Song.NUM_LFO do if lfos[k] then sv["lfo" .. k] = lfoAt(lfos[k], tau, tg, cyc) end end
  sv.aenv, sv.fenv = envAt(it, "amp", tau, hold), envAt(it, "filter", tau, hold)
  sv.penv, sv.menv = envAt(it, "pitch", tau, hold), envAt(it, "mod", tau, hold)
  sv.vel = 0.45 + 0.55 * (hash(cyc * 31 + 7) * 0.5 + 0.5)
  sv.key = max(-1, min(1, ((A.last and A.last.note or 48) - 48) / 48))
  sv.rand = hash(cyc * 53 + 3)
  local dv = {}
  for j = 1, NDST do dv[j] = 0 end
  for _, e in ipairs(routes) do dv[e.d] = dv[e.d] + (sv[e.s] or 0) * e.a end
  return { dv = dv, md = (it.menv or 0) / 100 * sv.menv, fet = (it.fenv or 0) * sv.fenv,
    scan = it.osc == "wt" and (it.wtScan or 0) * Song.scanProgress(it.wtScanMode, tau * 1000 / max(10, it.wtScanMs or 1000)) or 0 }
end

-- the modulation state of a layer for this frame: cur (now: live or preview), lo / hi (the reachable range),
-- live (a note plays it). nil when nothing modulates the layer.
local function computeState(it)
  local routes = routesOf(it)
  local menv, fenv = (it.menv or 0) / 100, it.fenv or 0
  local scan = it.osc == "wt" and (it.wtScan or 0) or 0
  if #routes == 0 and menv == 0 and fenv == 0 and scan == 0 then return nil end
  local lo, hi = { dv = {} }, { dv = {} }
  for j = 1, NDST do lo.dv[j], hi.dv[j] = 0, 0 end
  for _, e in ipairs(routes) do
    local a, b = (SRC_LO[e.s] or 0) * e.a, e.a
    lo.dv[e.d] = lo.dv[e.d] + min(a, b); hi.dv[e.d] = hi.dv[e.d] + max(a, b)
  end
  lo.md, hi.md = min(0, menv), max(0, menv)
  lo.fet, hi.fet = min(0, fenv), max(0, fenv)
  lo.scan, hi.scan = min(0, scan), max(0, scan)
  local m = liveMon(it)
  local cur = m and { dv = m.dv, md = m.md, fet = m.fet, scan = m.scan } or previewTerms(it, routes)
  return { cur = derive(it, cur), lo = derive(it, lo), hi = derive(it, hi), live = m ~= nil, routes = routes }
end

I.frameN = 0
local function modState(it)
  local c = I.msCache
  if c and c.it == it and c.fr == I.frameN then return c.st end
  local st = computeState(it)
  I.msCache = { it = it, fr = I.frameN, st = st }
  return st
end
I.modState = modState
-- the modulated values now (live or preview), nil when nothing modulates the layer
local function curMod(it) local st = modState(it); return st and st.cur end

-- the value control id takes for derived values D (nil = the control is not modulatable here)
local function modRaw(id, it, D)
  local p = P[id]
  local base = p.get(it)
  local v
  if id == "wtPos" then v = D.wtpos
  elseif id == "cut" then v = D.cut
  elseif id == "res" then v = D.res
  elseif id == "drive" then v = D.drive
  elseif id == "vol" then v = base * D.lvl
  elseif id == "pan" then v = base + D.pan
  elseif id == "detune" then v = base + D.fine * 100
  elseif id == "transpose" then v = base + D.pitch
  elseif id == "lfoRate" then
    local k = max(1, slotNum())
    local o = ensureMods(it).lfos[k]
    if o.sync == "off" then v = base + 31.1 * max(-1, min(1, D.dv[9 + k])) end
  elseif id == "fxMix" then v = base + 100 * D.dv[15 + max(1, slotNum())]
  elseif ENV_J[id] then v = D.env[I.envTab][ENV_J[id]]
  end
  if not v then return nil end
  return max(p.lo, min(p.hi, v))
end

-- the value a control shows while a note plays it (nil: not modulated now)
local function modValue(id, it)
  local st = modState(it)
  if not st or not st.live then return nil end
  local v = modRaw(id, it, st.cur)
  if not v or abs(v - P[id].get(it)) < 0.5 then return nil end
  return v
end
I.modValue = modValue

-- the arc a knob draws: { lo, hi, cur } as knob fractions, nil when the control is not modulated
local function modArc(id, it)
  local st = modState(it)
  if not st then return nil end
  local p = P[id]
  local a, b = modRaw(id, it, st.lo), modRaw(id, it, st.hi)
  if not a or not b or b - a < 0.5 then return nil end
  return { fracOf(p, a), fracOf(p, b), fracOf(p, modRaw(id, it, st.cur) or p.get(it)) }
end
I.modArc = modArc

local function modText(p, v)
  if p.id == "lfoRate" then
    local hz = Song.lfoHz(v)
    return string.format(hz < 10 and "%.2fHz" or "%.1fHz", hz)
  end
  v = floor(v + 0.5)
  return p.fmt and p.fmt(v) or tostring(v)
end

-- the matrix cells that feed dst (amount ~= 0): { row, col, src, amt }
local function cellsTo(it, dst)
  local mx, out = it.mx, {}
  if not mx or not dst then return out end
  for r = 1, Song.MX_SIZE do
    for c = 1, Song.MX_SIZE do
      local a = mx.amt[r][c] or 0
      if mx.dst[c] == dst and mx.src[r] ~= "none" and a ~= 0 then
        out[#out + 1] = { row = r, col = c, src = mx.src[r], amt = a }
      end
    end
  end
  return out
end
I.cellsTo = cellsTo

-- the cell the green ring edits: the source picked last for this destination, else the first one
I.ringSrc = {}
local function ringCell(it, dst)
  local cells = cellsTo(it, dst)
  for _, c in ipairs(cells) do if c.src == I.ringSrc[dst] then return c, cells end end
  return cells[1], cells
end

local function sayCell(dst, c)
  A.say(string.format("%s > %s  %s   (the MOD MATRIX amount)", Song.MX_SOURCE_LABEL[c.src], Song.MX_DEST_LABEL[dst],
    signed(c.amt)))
end

-- set the amount of the ring's cell
local function setRingAmt(dst, v)
  local c = ringCell(cur(), dst)
  if not c then return end
  v = clamp(floor(v + 0.5), -100, 100, 0)
  if v == 0 then v = c.amt > 0 and 1 or -1 end     -- 0 would remove the route: use the menu for that
  if v ~= c.amt then change(function(L) ensureMods(L).mx.amt[c.row][c.col] = v end) end
  c.amt = v
  I.ringSrc[dst] = c.src
  sayCell(dst, c)
end

-- route src to dst in the matrix: its row (or a free one) x its column (or a free one)
function I.assignMod(src, dst, amt)
  local it = cur()
  local mx = ensureMods(it).mx
  local function rowFree(r)
    if mx.src[r] == "none" then return true end
    for c = 1, Song.MX_SIZE do if (mx.amt[r][c] or 0) ~= 0 then return false end end
    return true
  end
  local function colFree(c)
    if mx.dst[c] == "none" then return true end
    for r = 1, Song.MX_SIZE do if (mx.amt[r][c] or 0) ~= 0 then return false end end
    return true
  end
  local row, col
  for r = 1, Song.MX_SIZE do if mx.src[r] == src then row = r; break end end
  for c = 1, Song.MX_SIZE do if mx.dst[c] == dst then col = c; break end end
  if not row then for r = 1, Song.MX_SIZE do if rowFree(r) then row = r; break end end end
  if not col then for c = 1, Song.MX_SIZE do if colFree(c) then col = c; break end end end
  if not row then A.say("MOD MATRIX: all 6 source rows are in use - clear one first"); return false end
  if not col then A.say("MOD MATRIX: all 6 destination columns are in use - clear one first"); return false end
  amt = amt or (dst == "pitch" and 10 or 50)
  change(function(L)
    local m = ensureMods(L).mx
    m.src[row], m.dst[col] = src, dst
    if (m.amt[row][col] or 0) == 0 then m.amt[row][col] = amt end
    local k = tonumber(src:match("^lfo(%d)$"))
    if k then L.lfos[k].on = true end
  end)
  I.mxRow, I.mxCol, I.ringSrc[dst] = row, col, src
  A.say(string.format("%s > %s  %s   drag the green ring (pad: hold B + up/down) for the amount",
    Song.MX_SOURCE_LABEL[src], Song.MX_DEST_LABEL[dst], signed(ensureMods(cur()).mx.amt[row][col])))
  return true
end

function I.removeMod(src, dst)
  change(function(L)
    local m = ensureMods(L).mx
    for r = 1, Song.MX_SIZE do
      for c = 1, Song.MX_SIZE do
        if m.src[r] == src and m.dst[c] == dst then m.amt[r][c] = 0 end
      end
    end
  end)
  A.say(Song.MX_SOURCE_LABEL[src] .. " no longer modulates " .. Song.MX_DEST_LABEL[dst])
end

-- the modulation menu of a control (right-click on it, or MENU > Modulate ... on the Brick)
function I.modMenu(id)
  local dst = dstOf(id)
  if not dst then return false end
  local it = cur()
  local amts = {}
  for _, c in ipairs(cellsTo(it, dst)) do amts[c.src] = c.amt end
  local items = {}
  for _, s in ipairs(Song.MX_SOURCES) do
    if s ~= "none" then
      local a = amts[s]
      items[#items + 1] = { label = string.format("%-10s %s", Song.MX_SOURCE_LABEL[s],
          a and (signed(a) .. "   (A: remove)") or ""),
        fn = function() if a then I.removeMod(s, dst) else I.assignMod(s, dst) end end }
    end
  end
  items[#items + 1] = { label = "Open the MOD MATRIX", fn = function() I.slot = "matrix"; I.sel = "mxAmt" end }
  local p = P[id]
  if p and p.key and DEFAULTS[p.key] ~= nil and type(DEFAULTS[p.key]) ~= "table" then
    items[#items + 1] = { label = "Reset " .. p.short .. " to its default", fn = function()
      change(function(L) L[p.key] = DEFAULTS[p.key]; keepOrder(L, p.key) end) end }
  end
  A.openMenu("MODULATE " .. ctrlLabel(id) .. "  (source: A adds / removes)", items)
  return true
end

-- the Brick: hold B + left/right = the ring's amount, hold B + up/down = which source the ring edits
function I.ringDir(d)
  local dst = dstOf(I.sel)
  if not dst then A.say("This control can't be modulated"); return end
  local c, cells = ringCell(cur(), dst)
  if not c then A.say("Nothing modulates " .. ctrlLabel(I.sel) .. ": MENU > Modulate ... adds a source"); return end
  if d == "left" or d == "right" then
    setRingAmt(dst, c.amt + (d == "right" and 5 or -5))
  else
    local k = 1
    for i, x in ipairs(cells) do if x.src == c.src then k = i end end
    k = (k - 1 + (d == "down" and 1 or -1)) % #cells + 1
    I.ringSrc[dst] = cells[k].src
    sayCell(dst, cells[k])
  end
end

-- mouse for a knob (drag up/down) or fader (drag to position); list controls open their drop-down.
-- ring = { cx, cy, r }: a knob whose green modulation ring can be dragged (the matrix amount of its route)
local grab = nil
local function controlHit(id, x, y, w, h, faderTop, faderH, ring)
  local p = P[id]
  A.hit(x, y, w, h, {
    hover = ring and function(mx, my)
      local d = math.sqrt((mx - ring[1]) ^ 2 + (my - ring[2]) ^ 2)
      if d >= ring[3] + 10 and my < ring[2] + ring[3] * 0.75 then
        local c = ringCell(cur(), dstOf(id))
        if c then A.tip = string.format("Green ring: %s > %s %s  -  drag up/down = amount (MOD MATRIX), right-click: sources",
          Song.MX_SOURCE_LABEL[c.src], Song.MX_DEST_LABEL[dstOf(id)], signed(c.amt)) end
      end
    end or nil,
    click = function(b, mx, my, double)
      I.sel = id
      if p.kind == "enum" or p.kind == "action" then if b == 1 then I.dropdown(p) end return end
      if p.kind == "bool" or p.kind == "tab" then if b == 1 then adjust("right") end return end
      local it = cur()
      -- right-click on a modulatable control: the modulation menu (sources, reset)
      if b == 2 and dstOf(id) then grab = nil; I.modMenu(id); return end
      -- a press on the green ring grabs the modulation amount
      if b == 1 and ring and not double then
        local d = math.sqrt((mx - ring[1]) ^ 2 + (my - ring[2]) ^ 2)
        local dst = dstOf(id)
        local c = dst and d >= ring[3] + 10 and my < ring[2] + ring[3] * 0.75 and ringCell(it, dst)
        if c then grab = { y = my, ring = dst, amt = c.amt }; return end
      end
      if b == 2 or (b == 1 and double and not faderTop) then
        if p.key and DEFAULTS[p.key] ~= nil and type(DEFAULTS[p.key]) ~= "table" and it[p.key] ~= DEFAULTS[p.key] then
          change(function(L) L[p.key] = DEFAULTS[p.key]; keepOrder(L, p.key) end)
        end
        grab = nil
        return
      end
      if b ~= 1 or p.kind then return end
      grab = { y = my, f = fracOf(p, p.get(it)) }
      if faderTop then setFrac(p, 1 - (my - faderTop) / faderH) end
    end,
    drag = function(mx, my)
      if not grab then return end
      if grab.ring then setRingAmt(grab.ring, grab.amt + (grab.y - my) * (A.shiftDown() and 0.25 or 1))
      elseif faderTop then setFrac(p, 1 - (my - faderTop) / faderH)
      else setFrac(p, grab.f + (grab.y - my) / (A.shiftDown() and 600 or 150)) end
    end,
    up = function() grab = nil end,
    wheel = function(dy) I.sel = id; adjust(dy > 0 and "right" or "left", A.shiftDown()) end,
  })
end

local function knob(id, cx, cy, r, it, dim)
  local p = P[id]
  local v = p.get(it)
  local arc = not dim and modArc(id, it)
  local mv = arc and modValue(id, it)
  W.knob(cx, cy, r, fracOf(p, v), { label = p.shortL and p.shortL(it) or p.short,
    value = mv and modText(p, mv) or valueText(p, it), selected = I.sel == id, bipolar = p.bipolar, dim = dim,
    mod = mv and fracOf(p, mv), modArc = arc })
  if arc then controlHit(id, cx - r - 24, cy - r - 24, 2 * r + 48, 2 * r + 58, nil, nil, { cx, cy, r })
  else controlHit(id, cx - r - 18, cy - r - 12, 2 * r + 36, 2 * r + 46) end
end

-- "<" ">" hardware buttons beside an LCD strip
local function stepButtons(id, xl, xr, y, h, dim)
  for k = 1, 2 do
    local x = k == 1 and xl or xr
    W.stepButton(x, y, 22, h, k == 1 and -1 or 1, dim)
    A.hit(x, y, 22, h, {
      click = function(b) if b == 1 then I.sel = id; adjust(k == 1 and "left" or "right", A.shiftDown()) end end,
      repeatFn = function() adjust(k == 1 and "left" or "right", A.shiftDown(), id) end,
    })
  end
end

-- a labelled LCD strip with < > buttons; clicking the strip opens the drop-down of list controls
local function strip(id, x, y, w, it, dim)
  local lg = love.graphics
  local C = A.COL
  local p = P[id]
  lg.setFont(A.small)
  lg.setColor(I.sel == id and C.cursor or (dim and C.dim2 or C.text))
  lg.print(p.short, x, y + 7)
  local sx = x + 86
  W.lcdStrip(sx + 26, y, w - 86 - 52, 28, valueText(p, it), dim)
  stepButtons(id, sx, x + w - 22, y + 2, 24, dim)
  A.hit(sx + 26, y, w - 86 - 52, 28, {
    click = function(b) if b == 1 then I.sel = id; if p.kind == "enum" or p.kind == "action" then I.dropdown(p) end end end,
    wheel = function(dy) I.sel = id; adjust(dy > 0 and "right" or "left") end,
  })
end

I.mouseHelp = "Mouse: click a rack slot (empty: load), drag FX tiles to re-order, drag knobs/points/cells, right-click: menu (knobs: modulate), drag the green ring: amount, piano: play"

I.help = {
  "left/right: previous/next control   up/down: change it (hold A: bigger steps)   A: open a list / toggle   B: back   A+B: reset   L1/R1: instrument   L2/R2: layer   Y: menu",
  "PIANO: hold Y + left/right: semitone, Y + up/down: octave (plays the key)   hold X: hear C-3",
  "PRESET (first control): up/down = previous/next preset, hold A + up/down = category, A = category list   MENU: more",
  "RACK: up/down picks a slot (AUDIO: OSC > FILTER > FX1-6   MOD: LFO1-6, MATRIX), A: load/change its module   MENU: unload, move",
  "EFFECTS (Brick): SELECT + down = page list with every rack slot: FX 1-6, FILTER, LFO 1-6, MATRIX; SELECT + left/right = next slot page",
  "DEVICE PRESET (next control after RACK, the green display in the device header): up/down = previous/next, A = list, MENU: save / delete",
  "Hold X: hear C-3   Y or MENU: copy / paste instrument, presets, layers, modulation, record, edit sample   SELECT+D-pad: pages",
  "SAMPLE / GRANULAR: RECORD (A) = microphone or RESAMPLE, EDIT (A) = the sample editor on the CRT (markers, loop, process menu)",
  "VA: DRAW (A) = draw the wave on the CRT: D-pad moves the pen, A draws (hold A + D-pad = line), Y: wave tools, X: hear it, B: done",
  "ENVELOPE (CRT): tabs AMP / FILTER / PITCH / MOD, ATTACK DECAY SUSTAIN RELEASE + AMOUNT   MATRIX: ROW, COLUMN, SOURCE, DEST, AMOUNT",
  "MODULATION: MENU > Modulate (pick sources)   hold B + up/down: amount of the green ring   hold B + left/right: which source   menus: left/right = page",
}
I.HELP_MAIN = I.help

------------------------------------------------------------------ waveform helpers

local function vaWave(wave, ph, o)
  if wave == "draw" then
    local t = o and o.table
    if type(t) ~= "table" then return 0 end
    local n = #t
    local x = ph * n
    local i = floor(x) % n
    local a = t[i + 1] or 0
    return (a + ((t[(i + 1) % n + 1] or 0) - a) * (x - floor(x))) * 0.6
  elseif wave == "square" then return ph < 0.5 and 0.5 or -0.5
  elseif wave == "pulse25" then return ph < 0.25 and 0.5 or -0.5
  elseif wave == "pulse12" then return ph < 0.125 and 0.5 or -0.5
  elseif wave == "saw" then return (2 * ph - 1) * 0.6
  elseif wave == "tri" then return ph < 0.5 and (4 * ph - 1) or (3 - 4 * ph)
  elseif wave == "sine" then return math.sin(ph * math.pi * 2)
  end
  return (love.math.noise(ph * 40) * 2 - 1) * 0.6
end

I.vaWave = vaWave

-- one cycle of the edited layer's oscillator at phase 0..1 (VA sum, table, additive)
-- MORPH position now: the playing note's (engine monitor), else a repeating preview note
function I.morphNow(it)
  local e = A.engine
  local m = e and e.mon
  if m and e.watchL == it and I.monT and love.timer.getTime() - I.monT < 0.15 and m.scan then return m.scan, true end
  local T = max(0.01, (it.morphMs or 2000) / 1000)
  local mode = it.morphMode or "pingpong"
  local cyc = (mode == "pingpong" and 2.6 or (Song.MORPH_CYCLIC[mode] and 2 or 1.5)) * T + 0.6
  local t = (love.timer.getTime() % cyc)
  return min(1, max(0, Song.morphProgress(mode, (it.morphPos or 0) / 100, t / T))), false
end

local function cycleAt(it, ph, tbl, fi, ff)
  if it.osc == "morph" then
    local u = I.morphNow(it)
    local ja, wa, jb, wb = Song.morphPair(it.oscs, u, Song.MORPH_CYCLIC[it.morphMode])
    local s = 0
    for _, jw in ipairs({ { ja, wa }, { jb, wb } }) do
      local o = jw[1] and it.oscs[jw[1]]
      if o and jw[2] > 0 then
        local r = 2 ^ ((o.coarse + o.fine / 100) / 12)
        s = s + vaWave(o.wave, (ph * r) % 1, o) * o.level / 100 * jw[2]
      end
    end
    return s
  end
  if it.osc == "va" then
    local s, n = 0, 0
    for _, o in ipairs(it.oscs) do if o.on and o.level > 0 then n = n + 1 end end
    for _, o in ipairs(it.oscs) do
      if o.on and o.level > 0 then
        local r = 2 ^ ((o.coarse + o.fine / 100) / 12)
        s = s + vaWave(o.wave, (ph * r) % 1, o) * o.level / 100
      end
    end
    return n > 0 and s / math.sqrt(n) or 0
  elseif it.osc == "fm" then
    -- the operator network, rendered once per change
    local key = tostring(it) .. ":" .. A.editCount
    if I.fmShapeKey ~= key then I.fmShapeKey, I.fmShape = key, Engine.fmCycle(it, 256) end
    local v = I.fmShape[floor(ph * 256) % 256 + 1] or 0
    return max(-1.2, min(1.2, v))
  end
  local x = ph * Synth.N
  local i = floor(x)
  local a = tbl[fi][i] + (tbl[fi][i + 1] - tbl[fi][i]) * (x - i)
  if ff and ff > 0 and tbl[fi + 1] then
    local b = tbl[fi + 1][i] + (tbl[fi + 1][i + 1] - tbl[fi + 1][i]) * (x - i)
    a = a + (b - a) * ff
  end
  return a * 0.8
end

local function wtFrames(it)
  return Synth.getTable(it.wt or "BASIC", A.engine.loadSample)
end

------------------------------------------------------------------ drawing: list, LCD

-- PATCH MEMORY: three tabs - the song's 64 instruments, the factory presets, the song's user presets
local BROWSE_TABS = { { "song", "SONG" }, { "factory", "FACTORY" }, { "user", "USER" } }

local function drawSongList(top, NV, X, LW)
  X, LW = X or 22, LW or 208
  local lg = love.graphics
  local C = A.COL
  local s = A.song
  -- the used instruments, then the empty slot for a new one (and the edited slot, if it is an empty gap)
  local seq = A.insSeq(true)
  local here = 0
  for k, v in ipairs(seq) do if v == A.ins then here = k end end
  if here == 0 then
    here = #seq + 1
    for k, v in ipairs(seq) do if v > A.ins then here = k; break end end
    table.insert(seq, here, A.ins)
  end
  -- the list centres the instrument when it changes; the scroll bar can move it in between
  if I.lastIns ~= A.ins or not I.insFirst then I.insFirst, I.lastIns = here - floor(NV / 2), A.ins end
  I.insFirst = max(1, min(I.insFirst, #seq - NV + 1))
  local first = I.insFirst
  for k = first, min(#seq, first + NV - 1) do
    local i = seq[k]
    local y = top + (k - first) * 24
    local on = i == A.ins
    local used = A.insUsed(i)
    if on then
      lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.18); lg.rectangle("fill", X, y - 2, LW, 22, 3, 3)
      lg.setColor(C.cursor); lg.rectangle("line", X + 0.5, y - 1.5, LW - 1, 21, 3, 3)
    end
    local ins = s.instruments[i]
    lg.setColor(on and { 1, 0.45, 0.15 } or { 0.25, 0.08, 0.04 }); lg.circle("fill", X + 10, y + 9, 3)
    lg.setFont(A.font)
    if used then
      lg.setColor(on and C.cursor or C.text)
      lg.print(string.format("%02d %s", i, ins.name), X + 20, y)
      lg.setFont(A.small); lg.setColor(C.dim)
      lg.print(Song.MODULE_SHORT[ins.osc] or "", X + LW - 24, y + 2)
      local nl = Song.layerCount(ins)
      if nl > 1 then lg.setColor(C.ins); lg.print("x" .. nl, X + LW - 46, y + 2) end
    else
      lg.setColor(on and C.cursor or C.dim)
      lg.print(string.format("%02d + NEW", i), X + 20, y)
    end
    A.hit(X, y - 2, LW, 22, {
      click = function(b) A.ins = i; I.emptySel = 1; if b == 2 then I.openMenu() end end,
      wheel = function(dy) I.stepIns(-dy) end,
    })
  end
  A.scrollBar(X + LW + 4, top - 2, 10, NV * 24 - 2, #seq, NV, first, function(f) I.insFirst = f end)
end

-- factory or user presets with category headers; click loads, the loaded one is lit
local function drawPresetList(top, NV, kind, X, LW)
  X, LW = X or 22, LW or 208
  local lg = love.graphics
  local C = A.COL
  local list = presetList()
  local curK = currentPreset(list)
  local rows = {}
  if kind == "user" then
    rows[1] = { save = true }
  end
  local lastCat
  for k, e in ipairs(list) do
    if e.kind == kind then
      if kind == "factory" and e.cat ~= lastCat then rows[#rows + 1] = { header = e.cat }; lastCat = e.cat end
      rows[#rows + 1] = { k = k, e = e }
    end
  end
  -- scroll: keep the loaded preset in view after it changes
  if I.scrollTo then
    for r, row in ipairs(rows) do
      if row.k == I.scrollTo then I.browseFirst = r - floor(NV / 2) end
    end
    I.scrollTo = nil
  end
  I.browseFirst = max(1, min(I.browseFirst or 1, #rows - NV + 1))
  local first = I.browseFirst
  local function wheel(dy) I.browseFirst = max(1, min((I.browseFirst or 1) - dy * 3, #rows - NV + 1)) end
  for r = first, min(#rows, first + NV - 1) do
    local row = rows[r]
    local y = top + (r - first) * 24
    if row.header then
      lg.setFont(A.small); lg.setColor(C.accent)
      lg.print(row.header, X + 4, y + 4)
      lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.35)
      lg.line(X + 8 + A.small:getWidth(row.header), y + 11.5, X + LW - 2, y + 11.5)
      A.hit(X, y - 2, LW, 22, { wheel = wheel })
    elseif row.save then
      lg.setFont(A.small); lg.setColor(C.text)
      lg.print("+ SAVE CURRENT INSTRUMENT", X + 8, y + 4)
      A.hit(X, y - 2, LW, 22, {
        click = function(b)
          if b ~= 1 then return end
          A.edit()
          local n = Presets.saveUser(A.song, A.song.instruments[A.ins])
          A.say(n and string.format("User preset %d: %s (kept in this song)", n, A.song.instruments[A.ins].name)
            or "This song already has 256 user presets")
        end, wheel = wheel })
    else
      local here = row.k == curK
      if here then
        lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.18); lg.rectangle("fill", X, y - 2, LW, 22, 3, 3)
        lg.setColor(C.cursor); lg.rectangle("line", X + 0.5, y - 1.5, LW - 1, 21, 3, 3)
      end
      lg.setColor(here and { 1, 0.45, 0.15 } or { 0.25, 0.08, 0.04 }); lg.circle("fill", X + 10, y + 9, 3)
      lg.setFont(A.font); lg.setColor(here and C.cursor or C.text)
      lg.print(row.e.name, X + 20, y)
      lg.setFont(A.small); lg.setColor(C.dim)
      lg.print(Song.MODULE_SHORT[row.e.osc] or "", X + LW - 24, y + 2)
      A.hit(X, y - 2, LW, 22, {
        click = function(b)
          if b == 1 then loadPreset(row.k, list)
          elseif b == 2 and row.e.kind == "user" then
            A.openMenu("USER PRESET  " .. row.e.name, {
              { label = "Load into instrument " .. string.format("%02d", A.ins), fn = function() loadPreset(row.k) end },
              { label = "Delete this user preset", fn = function()
                A.edit(); Presets.deleteUser(A.song, row.e.i); A.say("Deleted user preset " .. row.e.name) end },
            })
          elseif b == 2 then I.openMenu() end
        end,
        wheel = wheel,
      })
    end
  end
  A.scrollBar(X + LW + 4, top - 2, 10, NV * 24 - 2, #rows, NV, first, function(f) I.browseFirst = f end)
  if #rows == 0 or (kind == "user" and #rows == 1) then
    lg.setFont(A.small); lg.setColor(C.dim)
    lg.print("No user presets in this song.", X + 8, top + 30)
    lg.print("Save one above, or import them", X + 8, top + 48)
    lg.print("from another song (MENU).", X + 8, top + 66)
  end
end

local function drawList()
  local lg = love.graphics
  local C = A.COL
  local H = A.H - 136
  W.panel(14, 76, 236, H, "PATCH MEMORY")
  W.watermark(36, 500, 130, 0.08)
  -- tabs
  for k, t in ipairs(BROWSE_TABS) do
    local x = 22 + (k - 1) * 74
    W.ledButton(x, 100, 70, 24, t[2], I.browse == t[1], { selected = I.browse == t[1] and I.sel == "patch" })
    A.hit(x, 100, 70, 24, { click = function(b)
      if b ~= 1 then return end
      I.browse, I.autoBrowse = t[1], false
      if t[1] ~= "song" then
        I.scrollTo = I.currentPreset()
        if not I.scrollTo then I.browseFirst = 1 end
      end
    end })
  end
  local top = 134
  local NV = floor((76 + H - 44 - top) / 24)
  if I.browse == "song" then drawSongList(top, NV) else drawPresetList(top, NV, I.browse) end
  -- previous / next preset (also left/right on the PRESET control)
  local by = 76 + H - 38
  local sel = I.sel == "patch"
  W.stepButton(22, by, 26, 28, -1, false)
  A.hit(22, by, 26, 28, { click = function(b) if b == 1 then I.stepPreset(-1, A.shiftDown()) end end,
    repeatFn = function() I.stepPreset(-1) end })
  W.stepButton(216, by, 26, 28, 1, false)
  A.hit(216, by, 26, 28, { click = function(b) if b == 1 then I.stepPreset(1, A.shiftDown()) end end,
    repeatFn = function() I.stepPreset(1) end })
  W.lcdStrip(52, by, 160, 28, P.patch.get(), false)
  if sel then lg.setColor(C.cursor); lg.rectangle("line", 51.5, by - 0.5, 161, 29, 3, 3) end
  A.hit(52, by, 160, 28, {
    click = function(b) I.sel = "patch"; if b == 1 then I.categoryMenu() elseif b == 2 then I.openMenu() end end,
    wheel = function(dy) I.sel = "patch"; I.stepPreset(dy > 0 and -1 or 1) end,
  })
end

local function drawLCD(it)
  local p = P[I.sel]
  local ins = A.song.instruments[A.ins]
  local line1 = string.format("%02d %-10s L%-2d%3s", A.ins, ins.name:sub(1, 10):upper(), I.layer, Song.MODULE_SHORT[it.osc] or "")
  local val = valueText(p, it)
  local name = p.shortL and p.shortL(it) or p.short
  local line2 = name .. string.rep(" ", max(1, 20 - #name - #val)) .. val
  W.lcd(262, 76, 420, 62, { line1:sub(1, 20), line2:sub(1, 20) }, 20)
end

------------------------------------------------------------------ drawing: oscillator module

local MX, MY, MW, MH = 262, 158, 420, 394

local function drawVA(it)
  local lg = love.graphics
  local C = A.COL
  -- tabs: one per oscillator
  for j = 1, Song.NUM_VA do
    local x = 440 + (j - 1) * 38
    local o = it.oscs[j]
    W.ledButton(x, 186, 34, 28, tostring(j), o.on and o.level > 0, { selected = j == I.vaTab and I.sel == "vaTab" })
    if j == I.vaTab then lg.setColor(C.cursor); lg.rectangle("fill", x + 4, 216, 26, 3) end
    A.hit(x, 186, 34, 28, { click = function(b, _, _, double)
      if b ~= 1 then return end
      I.vaTab = j; I.sel = "vaTab"
      if double then adjust("right", nil, "oscOn") end
    end })
  end
  -- wave buttons for the oscillator in the tab
  local o = it.oscs[I.vaTab]
  for k, w in ipairs(Song.VA_WAVES) do
    local x = 274 + (k - 1) * 50
    W.ledButton(x, 228, 46, 28, WAVE_LABEL[w], o.wave == w, { selected = I.sel == "oscWave" and o.wave == w })
    A.hit(x, 228, 46, 28, {
      click = function(b) if b == 1 then I.sel = "oscWave"; change(function(L) P.oscWave.set(L, w) end) end end,
      wheel = function(dy) I.sel = "oscWave"; adjust(dy > 0 and "right" or "left") end,
    })
  end
  W.ledButton(274, 276, 64, 30, "OSC ON", o.on, { selected = I.sel == "oscOn" })
  W.ledButton(362, 186, 64, 28, "DRAW", o.wave == "draw", { selected = I.sel == "vaDraw" })
  A.hit(362, 186, 64, 28, { click = function(b) if b == 1 then I.sel = "vaDraw"; I.openDraw() end end })
  A.hit(274, 276, 64, 30, { click = function(b) if b == 1 then I.sel = "oscOn"; adjust("right") end end })
  knob("oscLevel", 400, 284, 17, it)
  knob("oscCoarse", 490, 284, 17, it)
  knob("oscFine", 580, 284, 17, it)
  if it.osc == "morph" then I.drawMorph(it); return end
  -- overview of all six
  lg.setFont(A.small)
  for j = 1, Song.NUM_VA do
    local y = 352 + (j - 1) * 19
    local oj = it.oscs[j]
    local txt = string.format("OSC %d  %-3s  %-7s LVL %3d  %+3dst %+4dc", j, oj.on and "ON" or "off", oj.wave:upper(), oj.level, oj.coarse, oj.fine)
    if j == I.vaTab then lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.15); lg.rectangle("fill", 272, y - 1, 400, 18, 2, 2) end
    lg.setColor(j == I.vaTab and C.cursor or (oj.on and C.text or C.dim2))
    lg.print(txt, 280, y + 1)
    A.hit(272, y - 1, 400, 18, { click = function(b) if b == 1 then I.vaTab = j; I.sel = "vaTab" end end })
  end
end

-- MORPH: mode, time and start position, and the sequence of the oscillators that are on with the position
function I.drawMorph(it)
  local lg = love.graphics
  local C = A.COL
  if W.rack then W.rackSection(270, 334, 404, 136) end
  strip("morphMode", 276, 342, 262, it)
  knob("morphMs", 580, 352, 12, it)
  knob("morphPos", 645, 352, 12, it)
  local u, live = I.morphNow(it)
  local cyc = Song.MORPH_CYCLIC[it.morphMode]
  local ja, wa, jb, wb, n = Song.morphPair(it.oscs, u, cyc)
  -- one cell per oscillator; the ones that are on are lit by how much of them sounds now
  local x0, y0, cw, chh = 276, 420, 64, 40
  lg.setFont(A.small)
  for j = 1, Song.NUM_VA do
    local o = it.oscs[j]
    local x = x0 + (j - 1) * (cw + 3)
    local on = o.on and o.level > 0
    local w = (j == ja and wa or 0) + (j == jb and wb or 0)
    lg.setColor(0.03, 0.03, 0.04, 0.9); lg.rectangle("fill", x, y0, cw, chh, 3, 3)
    if on then
      lg.setColor(0.2, 0.95, 0.45, 0.12 + 0.75 * w); lg.rectangle("fill", x + 2, y0 + 2, cw - 4, chh - 4, 2, 2)
    end
    lg.setColor(j == I.vaTab and C.cursor or C.line); lg.rectangle("line", x + 0.5, y0 + 0.5, cw - 1, chh - 1, 3, 3)
    lg.setColor(on and (w > 0.5 and { 0.02, 0.08, 0.03 } or C.text) or C.dim2)
    lg.print(tostring(j), x + 5, y0 + 3)
    lg.print(on and (WAVE_LABEL[o.wave] or o.wave:upper()) or "off", x + 5, y0 + 24)
    A.hit(x, y0, cw, chh, { click = function(b) if b == 1 then I.vaTab = j; I.sel = "vaTab" end end })
  end
  lg.setColor(live and C.cursor or C.dim)
  local where = n == 0 and "NO OSCILLATOR ON" or
    (jb and wb > 0 and string.format("OSC %d > %d  %d%%", ja, jb, floor(wb * 100 + 0.5)) or string.format("OSC %d", ja or 0))
  lg.print(string.format("%s   %s", live and "NOW" or "PREVIEW", where), 276, 400)
end

local function drawWT(it)
  local lg = love.graphics
  local C = A.COL
  strip("wt", 274, 186, 398, it)
  knob("wtPos", 312, 270, 17, it)
  knob("wtScan", 400, 270, 17, it)
  knob("wtScanMs", 488, 270, 17, it)
  -- scan mode: ONE SHOT / LOOP / PING-PONG (three LED buttons; pad: the SCAN MODE control, tap A = list)
  lg.setFont(A.small); lg.setColor(I.sel == "wtScanMode" and C.cursor or C.text)
  lg.print("SCAN MODE", 552, 236)
  for k, m in ipairs(Song.SCAN_MODES) do
    local by = 252 + (k - 1) * 22
    W.ledButton(548, by, 118, 20, Song.SCAN_MODE_LABEL[m], (it.wtScanMode or "once") == m,
      { selected = I.sel == "wtScanMode" and (it.wtScanMode or "once") == m })
    A.hit(548, by, 118, 20, {
      click = function(b) if b == 1 then I.sel = "wtScanMode"; change(function(L) L.wtScanMode = m end) end end,
      wheel = function(dy) I.sel = "wtScanMode"; adjust(dy > 0 and "right" or "left", nil, "wtScanMode") end,
    })
  end
  -- 16 frame thumbnails in reading order; the one under the position (live with modulation) lights up and
  -- a marker shows the exact spot. Click or drag across them: the position follows the mouse smoothly.
  local tbl = wtFrames(it)
  local nf = tbl.n
  local m = curMod(it)
  local pos = (m and m.wtpos) or it.wtPos or 0
  local shown = min(16, nf)
  local sp = pos / 100 * (shown - 1)          -- position in thumbnail units
  for j = 0, shown - 1 do
    local fi = floor(j * (nf - 1) / max(1, shown - 1) + 0.5)
    local col, row = j % 8, floor(j / 8)
    local x, y = 274 + col * 50, 340 + row * 64
    local near = abs(j - sp) <= 0.5
    lg.setColor(0.05, 0.04, 0.03); lg.rectangle("fill", x, y, 46, 58, 3, 3)
    local c = near and W.AMBER or { 0.55, 0.36, 0.12 }
    lg.setColor(c)
    local pts = {}
    for k = 0, 44, 2 do
      local t = tbl[fi]
      local v = t[floor(k / 44 * (Synth.N - 1))]
      pts[#pts + 1] = x + 1 + k; pts[#pts + 1] = y + 29 - v * 24
    end
    lg.line(pts)
    if near then
      lg.setColor(C.cursor); lg.rectangle("line", x + 0.5, y + 0.5, 45, 57, 3, 3)
      local mx = x + 23 + (sp - j) * 46
      lg.setColor(1.0, 0.95, 0.55); lg.rectangle("fill", mx - 1, y + 50, 3, 7)
    end
  end
  local rows = floor((shown - 1) / 8) + 1
  local function posAt(mx, my)
    local row = clamp(floor((my - 340) / 64), 0, rows - 1, 0)
    local jf = row * 8 + (mx - 274 - 23) / 50
    return clamp(floor(jf / max(1, shown - 1) * 100 + 0.5), 0, 100, 0)
  end
  local function setPos(mx, my)
    local v = posAt(mx, my)
    if cur().wtPos ~= v then
      if not I.wtDrag then A.edit(); I.wtDrag = true end
      cur(true).wtPos = v
    end
  end
  A.hit(274, 340, 400, rows * 64 - 6, {
    click = function(b, mx, my) if b == 1 then I.sel = "wtPos"; I.wtDrag = false; setPos(mx, my) elseif b == 2 then I.sel = "wtPos"; I.modMenu("wtPos") end end,
    drag = function(mx, my) setPos(mx, my) end,
    up = function() I.wtDrag = false end,
    wheel = function(dy) I.sel = "wtPos"; adjust(dy > 0 and "right" or "left", A.shiftDown(), "wtPos") end,
  })
end

local function drawADD(it)
  local lg = love.graphics
  local C = A.COL
  for k, sh in ipairs(Synth.PARTIAL_SHAPES) do
    local x = 274 + (k - 1) * 57
    W.ledButton(x, 186, 52, 28, sh.name, false, { selected = I.sel == "addShape" })
    A.hit(x, 186, 52, 28, { click = function(b)
      if b == 1 then I.sel = "addShape"; change(function(L) Synth.applyShape(L, k) end) end
    end })
  end
  knob("partial", 330, 262, 17, it)
  knob("partialLevel", 450, 262, 17, it)
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.print("Draw the partials on the", 520, 240)
  lg.print("CRT (mouse) or pick one", 520, 256)
  lg.print("with PARTIAL + LEVEL.", 520, 272)
  -- the resulting cycle
  local tbl = Synth.additiveTable(it)
  lg.setColor(0.05, 0.04, 0.03); lg.rectangle("fill", 274, 330, 398, 136, 4, 4)
  lg.setColor(W.AMBER)
  local pts = {}
  for k = 0, 396, 2 do
    local v = tbl[floor((k / 396 * 2 % 1) * (Synth.N - 1))]
    pts[#pts + 1] = 275 + k; pts[#pts + 1] = 398 - v * 58
  end
  lg.line(pts)
  W.crtText("2 CYCLES", 282, 336, W.AMBER, 0.7)
end

-- FM editor: algorithm, operator tabs + wave, ratio / fine / envelope of the operator, and the operator matrix
local fmGrab = nil
local function drawFM(it)
  local lg = love.graphics
  local C = A.COL
  strip("fmAlgo", 274, 186, 398, it)
  local N = Song.NUM_OPS
  local used = Song.fmUsed(it)
  for k = 1, N do
    local x = 274 + (k - 1) * 30
    W.ledButton(x, 220, 27, 24, tostring(k), used[k], { selected = I.fmOp == k and I.sel == "fmOp", dim = not used[k] })
    if I.fmOp == k then lg.setColor(C.cursor); lg.rectangle("fill", x + 3, 246, 21, 2) end
    A.hit(x, 220, 27, 24, { click = function(b) if b == 1 then I.fmOp, I.sel = k, "fmOp" end end,
      wheel = function(dy) I.sel = "fmOp"; adjust(dy > 0 and "right" or "left", nil, "fmOp") end })
  end
  local op = it.fmOps[I.fmOp]
  for k, w in ipairs(Song.FM_WAVES) do
    local x = 520 + (k - 1) * 38
    local lab = ({ sine = "SIN", tri = "TRI", saw = "SAW", square = "SQR" })[w]
    W.ledButton(x, 220, 35, 24, lab, op.wave == w, { selected = I.sel == "fmWave" and op.wave == w })
    A.hit(x, 220, 35, 24, { click = function(b) if b == 1 then I.sel = "fmWave"; change(function(L) L.fmOps[I.fmOp].wave = w end) end end })
  end
  -- ratio button, then fine and the operator envelope
  W.ledButton(274, 258, 62, 28, "x" .. string.format("%g", op.ratio), I.sel == "fmRatio", { selected = I.sel == "fmRatio" })
  lg.setFont(A.small); lg.setColor(I.sel == "fmRatio" and C.cursor or C.text); lg.print("RATIO", 286, 292)
  A.hit(274, 258, 62, 28, {
    click = function(b) if b == 1 then I.sel = "fmRatio"; I.dropdown("fmRatio") end end,
    wheel = function(dy) I.sel = "fmRatio"; adjust(dy > 0 and "right" or "left", nil, "fmRatio") end,
  })
  for k, id in ipairs({ "fmFine", "fmA", "fmD", "fmS", "fmR" }) do knob(id, 376 + (k - 1) * 62, 272, 11, it) end
  -- the matrix: row = modulator, column = the operator it modulates (diagonal = feedback), last column = OUT
  local x0, y0, lw, cw, rh = 274, 330, 40, 39, 15
  lg.setFont(A.small)
  for c = 1, N + 1 do
    local x = x0 + lw + (c - 1) * cw
    local t = c > N and "OUT" or tostring(c)
    lg.setColor(c == I.fmCol and C.cursor or C.label)
    lg.print(t, x + cw / 2 - A.small:getWidth(t) / 2, y0)
    A.hit(x, y0, cw, 14, { click = function(b) if b == 1 then I.fmCol, I.sel = c, "fmCol" end end })
  end
  -- feedback modulation (FM FEEDBACK in the mod matrix / mod envelope) moves every used operator's feedback
  local lm = curMod(it)
  local fbm = lm and lm.fb or 0
  for r = 1, N do
    local y = y0 + 15 + (r - 1) * rh
    lg.setColor(r == I.fmOp and C.cursor or (used[r] and C.text or C.dim2))
    lg.print("OP" .. r, x0 + 4, y + 1)
    A.hit(x0, y, lw, rh, { click = function(b) if b == 1 then I.fmOp, I.sel = r, "fmOp" end end })
    for c = 1, N + 1 do
      local x = x0 + lw + (c - 1) * cw
      local a = c > N and it.fmOut[r] or it.fmMx[r][c]
      local fb, outc = c == r, c > N
      local am = fb and used[r] and abs(fbm) >= 0.005 and max(0, min(100, floor(a + 100 * fbm + 0.5))) or nil
      if am == a then am = nil end
      lg.setColor(outc and { 0.10, 0.03, 0.02 } or (fb and { 0.12, 0.04, 0.11 } or { 0.05, 0.015, 0.05 }))
      lg.rectangle("fill", x + 1, y, cw - 3, rh - 2, 2, 2)
      if a > 0 then
        local col = outc and C.accent or (fb and { 0.75, 0.45, 1.0 } or C.cursor)
        lg.setColor(col[1], col[2], col[3], 0.5); lg.rectangle("fill", x + 1, y, (cw - 3) * a / 100, rh - 2, 2, 2)
        lg.setColor(C.text)
      else lg.setColor(C.dim2) end
      if am then
        -- live: a bright line at the modulated amount, the number shows it
        lg.setColor(1.0, 0.95, 0.55, 0.30); lg.rectangle("fill", x + 1, y, (cw - 3) * am / 100, rh - 2, 2, 2)
        lg.setColor(1.0, 0.95, 0.55); lg.rectangle("fill", x + 1 + (cw - 4) * am / 100, y, 2, rh - 2)
      end
      local txt = am and tostring(am) or (a > 0 and tostring(a) or ".")
      lg.print(txt, x + cw / 2 - A.small:getWidth(txt) / 2, y)
      if r == I.fmOp and c == I.fmCol then
        lg.setColor(I.sel == "fmAmt" and C.cursor or { C.cursor[1], C.cursor[2], C.cursor[3], 0.5 })
        lg.rectangle("line", x + 1.5, y + 0.5, cw - 4, rh - 3, 2, 2)
      end
      local function get(T) if c > N then return T.fmOut[r] end return T.fmMx[r][c] end
      local function set(T, v) if c > N then T.fmOut[r] = v else T.fmMx[r][c] = v end end
      A.hit(x + 1, y, cw - 3, rh - 2, {
        hover = function() A.tip = string.format("OP %d > %s: drag up/down, wheel, double-click = 0 / 50", r,
          c > N and "OUT (level)" or (c == r and "itself (feedback)" or ("OP " .. c))) end,
        click = function(b, _, my, double)
          I.fmOp, I.fmCol, I.sel = r, c, "fmAmt"
          if b == 2 and c == r then I.modMenu("fmFb"); return end   -- feedback: modulation sources
          if b == 2 or (b == 1 and double) then
            local v = get(cur()) > 0 and 0 or 50
            change(function(T) set(T, v) end)
            fmGrab = nil
            return
          end
          if b == 1 then fmGrab = { y = my, v = get(cur()) } end
        end,
        drag = function(_, my)
          if not fmGrab then return end
          local v = clamp(floor(fmGrab.v + (fmGrab.y - my) * (A.shiftDown() and 0.25 or 1)), 0, 100, 0)
          if get(cur()) ~= v then change(function(T) set(T, v) end) end
        end,
        up = function() fmGrab = nil end,
        wheel = function(dy) I.fmOp, I.fmCol, I.sel = r, c, "fmAmt"; adjust(dy > 0 and "right" or "left", A.shiftDown(), "fmAmt") end,
      })
    end
  end
end

-- RECORD / EDIT buttons (SAMPLE and GRANULAR panels)
local function recEditButtons(x, y)
  W.ledButton(x, y, 120, 30, "RECORD", SE.rec ~= nil, { selected = I.sel == "srec" })
  A.hit(x, y, 120, 30, { click = function(b) if b == 1 then I.sel = "srec"; P.srec.open() end end })
  W.ledButton(x + 130, y, 150, 30, "EDIT SAMPLE", SE.on, { selected = I.sel == "sedit" })
  A.hit(x + 130, y, 150, 30, { click = function(b) if b == 1 then I.sel = "sedit"; I.editSample() end end })
end

local function drawGranModule(it)
  local lg = love.graphics
  local C = A.COL
  strip("sample", 274, 186, 398, it)
  recEditButtons(274, 226)
  knob("root", 640, 240, 15, it)
  local ks = { "grPos", "grSpray", "grSize", "grDens", "grJit", "grScan", "grRev" }
  for k, id in ipairs(ks) do
    local col, row = (k - 1) % 4, floor((k - 1) / 4)
    knob(id, 318 + col * 96, 310 + row * 74, 17, it)
  end
  strip("grWin", 274 + 3 * 96 - 30, 368, 150, it)
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.print("Grains of the sample: POSITION + SPRAY pick where, SIZE + DENSITY how many, SCAN moves through it.", 280, 438)
end

local function drawSampleModule(it)
  local lg = love.graphics
  local C = A.COL
  local isMulti = it.wave == "multi"
  for k, m in ipairs({ "sample", "multi" }) do
    local x = 274 + (k - 1) * 110
    W.ledButton(x, 186, 104, 28, m == "multi" and "MULTI" or "SINGLE", (it.wave == "multi") == (m == "multi"),
      { selected = I.sel == "smode" })
    A.hit(x, 186, 104, 28, { click = function(b) if b == 1 then I.sel = "smode"; change(function(L) L.wave = m end) end end })
  end
  strip(isMulti and "multi" or "sample", 274, 232, 398, it)
  strip("preset", 274, 268, 398, it, not isMulti)
  knob("root", 318, 344, 15, it, isMulti)
  W.ledButton(380, 330, 70, 32, "LOOP", it.loop, { selected = I.sel == "loop" })
  A.hit(380, 330, 70, 32, { click = function(b) if b == 1 then I.sel = "loop"; adjust("right", nil, "loop") end end })
  W.ledButton(470, 330, 200, 32, "HOLD: PREVIEW", A.engine.voices[Song.NUM_CH + 1].active, {})
  previewHit(470, 330, 200, 32)
  recEditButtons(274, 378)
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.print("Files: dragonsynth/gamedata/samples   (AUTO SAMPLER screen downloads SFZ/SF2)", 280, 420)
  lg.print("Imported modules keep their samples in samples/<module>/", 280, 438)
end

------------------------------------------------------------------ drawing: rack

local EX, EY, EW, EH = 262, 294, 420, 420   -- module editor panel under the rack (drawn 20 px higher)
local EDIT_DY = -20
local rackGrab = nil
local rackTiles = {}

local function drawRack(it)
  local lg = love.graphics
  local C = A.COL
  W.panel(262, 146, 420, 120, "RACK")
  lg.setFont(A.small)
  local L = ensureMods(it)
  rackTiles = {}
  local va, vm, isAdd = I.visibleRack(L)
  for row, list in ipairs({ va, vm }) do
    local y = row == 1 and 174 or 222
    lg.setColor(C.dim)
    lg.print(row == 1 and "AUDIO" or "MOD", 272, y + 11)
    if row == 1 then
      -- the signal runs left to right through the audio row
      lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.35)
      lg.setLineWidth(2); lg.line(318, y + 18, 666, y + 18); lg.setLineWidth(1)
    end
    for k, id in ipairs(list) do
      local x = 318 + (k - 1) * 44
      local loaded = I.slotLoaded(L, id)
      local open = I.slot == id
      W.ledButton(x, y, 40, 36, I.slotLabel(L, id), loaded,
        { selected = open and (I.sel == "rack" or I.sel == "addFx" or I.sel == "addLfo"), dim = not loaded and not isAdd[id] })
      if open then lg.setColor(C.cursor); lg.rectangle("fill", x + 4, y + 38, 32, 3) end
      rackTiles[#rackTiles + 1] = { id = id, x = x, y = y }
      A.hit(x, y, 40, 36, {
        click = function(b, _, _, double)
          if b == 2 then I.slotMenu(id); return end
          if b ~= 1 then return end
          I.slot, I.sel = id, "rack"
          if double or not I.slotLoaded(cur(), id) then I.slotMenu(id); return end
          if id:sub(1, 2) == "fx" then rackGrab = id end
        end,
        up = function(mx, my)
          -- drop an effect on another effect slot: they swap places
          local from = rackGrab
          rackGrab = nil
          if not from then return end
          for _, t in ipairs(rackTiles) do
            if t.id ~= from and t.id:sub(1, 2) == "fx" and mx >= t.x and mx < t.x + 40 and my >= t.y and my < t.y + 36 then
              I.moveFx(slotNum(from), slotNum(t.id))
            end
          end
        end,
        wheel = function(dy) I.sel = "rack"; adjust(dy > 0 and "right" or "left", nil, "rack") end,
      })
    end
  end
end

------------------------------------------------------------------ drawing: module editors

local function drawOscEditor(it)
  local lg = love.graphics
  local C = A.COL
  A.shift(0, EY - MY)
  if it.osc == "va" or it.osc == "morph" then
    lg.setFont(A.small); lg.setColor(I.sel == "vaTab" and C.cursor or C.text)
    lg.print("OSC 1-6:", 276, 194)
    drawVA(it)
  elseif it.osc == "wt" then
    drawWT(it)
  elseif it.osc == "add" then
    drawADD(it)
  elseif it.osc == "fm" then
    drawFM(it)
  elseif it.osc == "gran" then
    drawGranModule(it)
  else
    drawSampleModule(it)
  end
  -- module selector strip on the panel's title row
  W.ledButton(MX + MW - 160, MY + 2, 148, 22, "MODULE: " .. (Song.MODULE_SHORT[it.osc] or "?") .. " v", true,
    { selected = I.sel == "module" })
  A.hit(MX + MW - 160, MY + 2, 148, 22, {
    click = function(b) if b == 1 then I.sel = "module"; I.dropdown("module") end end,
    wheel = function(dy) I.sel = "module"; adjust(dy > 0 and "right" or "left", nil, "module") end,
  })
  -- common knob row
  if W.rack then W.rackSection(MX + 6, 474, MW - 12, 78)
  else lg.setColor(C.line[1], C.line[2], C.line[3], 0.4); lg.line(MX + 10, 476.5, MX + MW - 10, 476.5) end
  for k, id in ipairs({ "vol", "detune", "pan", "sweep", "sweepMs" }) do
    knob(id, 304 + (k - 1) * 84, 500, 15, it)
  end
  A.unshift()
end

-- magnitude of the filter at frequency f (for the response display)
local function filterGain(it, f)
  local c = min(100, max(0, it.cut))
  local fc = 40 * 2 ^ (c / 100 * 8)
  local r = it.res / 100
  local kq = it.fmodel == "ms20" and (2 - 1.96 * r) or (2 - 1.9 * r)
  local x = f / fc
  local den = math.sqrt((1 - x * x) ^ 2 + (x * kq) ^ 2)
  local g
  if it.ftype == "hp" then g = x * x / den
  elseif it.ftype == "bp" then g = x / den
  elseif it.ftype == "notch" then g = abs(1 - x * x) / den
  else g = 1 / den end
  if it.fmodel == "svf24" or it.fmodel == "ladder" then g = g * g end
  return g
end

local function drawFilterEditor(it)
  local lg = love.graphics
  local C = A.COL
  local y0 = 326
  W.rackSection(268, 322, 408, 34)
  W.rackSection(268, 361, 408, 101, "FILTER")
  for k, t in ipairs(Song.FILTER_TYPES) do
    local x = 272 + (k - 1) * 58
    W.ledButton(x, y0, 54, 26, Song.FILTER_TYPE_LABEL[t], it.ftype == t and Song.filterLoaded(it),
      { selected = I.sel == "ftype" and it.ftype == t })
    A.hit(x, y0, 54, 26, {
      click = function(b) if b == 1 then I.sel = "ftype"; change(function(L) L.ftype = t; L.fon = true end) end end,
      wheel = function(dy) I.sel = "ftype"; adjust(dy > 0 and "right" or "left", nil, "ftype") end,
    })
  end
  W.ledButton(510, y0, 162, 26, (Song.FILTER_MODEL_LABEL[it.fmodel] or "?") .. " v", true, { selected = I.sel == "fmodel" })
  A.hit(510, y0, 162, 26, {
    click = function(b) if b == 1 then I.sel = "fmodel"; I.dropdown("fmodel") end end,
    wheel = function(dy) I.sel = "fmodel"; adjust(dy > 0 and "right" or "left", nil, "fmodel") end,
  })
  for k, id in ipairs({ "cut", "res", "drive", "fenv", "ktrack" }) do
    knob(id, 304 + (k - 1) * 84, 396, 17, it)
  end
  -- frequency response, 20 Hz .. 11 kHz
  local gx, gy, gw, gh = 274, 470, 398, 222
  W.screenBack(gx, gy, gw, gh)
  local col = W.AMBER
  lg.setColor(col[1], col[2], col[3], 0.15)
  for _, f in ipairs({ 50, 100, 200, 500, 1000, 2000, 5000, 10000 }) do
    local x = gx + gw * math.log(f / 20) / math.log(11025 / 20)
    lg.line(x, gy + 4, x, gy + gh - 4)
  end
  local function Y(db) return gy + 12 + (gh - 34) * (18 - db) / 66 end
  lg.line(gx, Y(0), gx + gw, Y(0))
  local loaded = Song.filterLoaded(it)
  local pts = {}
  for k = 0, gw, 2 do
    local f = 20 * (11025 / 20) ^ (k / gw)
    local g = loaded and filterGain(it, f) or 1
    local db = 20 * math.log10(max(1e-5, g))
    pts[#pts + 1] = gx + k; pts[#pts + 1] = min(gy + gh - 4, max(gy + 4, Y(max(-48, min(18, db)))))
  end
  W.glowLine(pts, col, loaded and 1 or 0.35)
  local m = loaded and curMod(it)
  if m and m.cut and (abs(m.cut - it.cut) >= 0.5 or abs(m.res - it.res) >= 0.5) then
    -- the response right now (cutoff with the filter envelope and modulation), as a bright thin line
    local live = { cut = m.cut, res = m.res, ftype = it.ftype, fmodel = it.fmodel }
    local lp = {}
    for k = 0, gw, 2 do
      local f = 20 * (11025 / 20) ^ (k / gw)
      local db = 20 * math.log10(max(1e-5, filterGain(live, f)))
      lp[#lp + 1] = gx + k; lp[#lp + 1] = min(gy + gh - 4, max(gy + 4, Y(max(-48, min(18, db)))))
    end
    lg.setColor(1.0, 0.95, 0.55, 0.9); lg.setLineWidth(1.5); lg.line(lp); lg.setLineWidth(1)
  end
  W.crtText(loaded and "RESPONSE   20Hz - 11kHz" or "FILTER NOT LOADED (bypass): pick a type to load it", gx + 8, gy + gh - 20, col, 0.8)
  W.screenFront(gx, gy, gw, gh)
end

local function drawFxEditor(it)
  local lg = love.graphics
  local C = A.COL
  local L = ensureMods(it)
  local k = slotNum()
  local f = L.afx[k]
  local y0 = 326
  W.rackSection(268, 322, 408, 36)
  if f.type ~= "off" then W.rackSection(268, 368, 408, 102, "PARAMETERS") end
  W.rackSection(268, 494, 408, 138)
  W.ledButton(274, y0, 230, 28, (f.type == "off" and "+ ADD EFFECT" or Song.AFX_LABEL[f.type]) .. " v", f.type ~= "off",
    { selected = I.sel == "fxType" or (f.type == "off" and I.sel == "addFx") })
  A.hit(274, y0, 230, 28, {
    click = function(b) if b == 1 then I.sel = "fxType"; I.slotMenu(I.slot) end end,
    wheel = function(dy) I.sel = "fxType"; adjust(dy > 0 and "right" or "left", nil, "fxType") end,
  })
  for d = -1, 1, 2 do
    local x = d < 0 and 512 or 576
    W.stepButton(x, y0 + 2, 26, 24, d)
    A.hit(x, y0 + 2, 26, 24, { click = function(b) if b == 1 then I.moveFx(k, k + d) end end })
  end
  lg.setFont(A.small); lg.setColor(C.dim); lg.print("MOVE", 541, y0 + 7)
  W.ledButton(610, y0, 62, 28, "UNLOAD", false, { dim = f.type == "off" })
  A.hit(610, y0, 62, 28, { click = function(b) if b == 1 then I.unloadSlot(I.slot) end end })
  if f.type ~= "off" then
    knob("fxMix", 304, 410, 17, it)
    for j = 1, 4 do
      if Song.AFX_PARAMS[f.type][j] then knob("fxP" .. j, 304 + j * 84, 410, 17, it) end
    end
  else
    lg.setColor(C.dim)
    lg.print("Empty slot. Tap A on the RACK (or click this button) to load:", 282, 380)
    lg.print("distortion, ring mod, bitcrush, chorus, flanger, phaser,", 282, 398)
    lg.print("delay, reverb, compressor, EQ, tremolo / auto-pan.", 282, 416)
  end
  -- the whole chain of this layer
  lg.setColor(C.line[1], C.line[2], C.line[3], 0.4); lg.line(EX + 10, 466.5, EX + EW - 10, 466.5)
  lg.setColor(C.text); lg.print("EFFECT CHAIN (in series)", 280, 476)
  if f.type ~= "off" and I.slot == I.lastLoaded(L, "fx") and I.addSlot(L, "fx") then
    -- ADD: a new effect after this one
    W.ledButton(548, 470, 124, 24, "+ ADD EFFECT", false, { selected = I.sel == "addFx" })
    A.hit(548, 470, 124, 24, { click = function(b) if b == 1 then I.addNew("fx") end end })
  end
  local row = 0
  for j = 1, Song.NUM_AFX do
    local fj = L.afx[j]
    if fj.type == "off" and j ~= k then goto nextFx end         -- empty slots are not listed
    row = row + 1
    local y = 500 + (row - 1) * 22
    local txt
    if fj.type == "off" then txt = string.format("FX %d  + ADD EFFECT", j)
    else
      txt = string.format("FX %d  %-11s MIX %3d", j, Song.AFX_LABEL[fj.type], fj.mix)
      for q = 1, 4 do
        local nm = Song.AFX_PARAMS[fj.type][q]
        if nm then txt = txt .. "  " .. nm:sub(1, 5) .. " " .. AFX.paramText(fj, q) end
      end
    end
    if j == k then lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.15); lg.rectangle("fill", 272, y - 1, 400, 20, 2, 2) end
    lg.setColor(j == k and C.cursor or (fj.type ~= "off" and C.text or C.dim2))
    lg.print(txt:sub(1, 62), 280, y + 2)
    A.hit(272, y - 1, 400, 20, { click = function(b) if b == 1 then I.slot = "fx" .. j; I.sel = "rack" end end })
    ::nextFx::
  end
  lg.setColor(C.dim)
  lg.print("Mouse: drag an FX tile onto another one to swap them.", 280, 640)
  lg.print("Matrix destinations FX1..FX6 MIX modulate the mix.", 280, 658)
end

-- value of an LFO shape at phase ph (for drawing; random shapes use a fixed pattern)
local FIXED_RANDOM = { 0.6, -0.4, 0.9, -0.8, 0.2, -0.1, 0.7, -0.6 }
local function lfoShape(w, ph, cyc)
  if w == "sine" then return math.sin(ph * math.pi * 2)
  elseif w == "tri" then return (ph < 0.25 and 4 * ph) or (ph < 0.75 and 2 - 4 * ph) or (4 * ph - 4)
  elseif w == "saw" then return 2 * ph - 1
  elseif w == "ramp" then return 1 - 2 * ph
  elseif w == "square" then return ph < 0.5 and 1 or -1 end
  local a, b = FIXED_RANDOM[cyc % 8 + 1], FIXED_RANDOM[(cyc + 1) % 8 + 1]
  if w == "sh" then return b end
  return a + (b - a) * (0.5 - 0.5 * math.cos(math.pi * ph))
end

local function drawLfoEditor(it)
  local lg = love.graphics
  local C = A.COL
  local L = ensureMods(it)
  local k = slotNum()
  local o = L.lfos[k]
  local loaded = Song.lfoLoaded(L, k)
  W.rackSection(268, 322, 408, 36)
  W.rackSection(268, 362, 408, 97, "TIMING")
  W.rackSection(268, 462, 408, 34)
  for j, w in ipairs(Song.LFO_WAVES) do
    local x = 274 + (j - 1) * 57
    W.ledButton(x, 326, 53, 28, Song.LFO_WAVE_LABEL[w], o.wave == w and loaded, { selected = I.sel == "lfoWave" and o.wave == w })
    A.hit(x, 326, 53, 28, {
      click = function(b) if b == 1 then I.sel = "lfoWave"; change(function(T) P.lfoWave.set(T, w) end) end end,
      wheel = function(dy) I.sel = "lfoWave"; adjust(dy > 0 and "right" or "left", nil, "lfoWave") end,
    })
  end
  for j, id in ipairs({ "lfoRate", "lfoDelay", "lfoFade", "lfoPhase" }) do knob(id, 304 + (j - 1) * 84, 398, 17, it) end
  W.ledButton(610, 372, 62, 28, "SYNC", o.sync ~= "off", { selected = I.sel == "lfoSync" })
  controlHit("lfoSync", 610, 372, 62, 28)
  lg.setFont(A.small); lg.setColor(I.sel == "lfoSync" and C.cursor or C.dim)
  lg.print(o.sync == "off" and "OFF" or o.sync, 622, 406)
  for j, m in ipairs(Song.LFO_MODES) do
    local x = 274 + (j - 1) * 92
    W.ledButton(x, 466, 88, 26, Song.LFO_MODE_LABEL[m], o.mode == m, { selected = I.sel == "lfoMode" and o.mode == m })
    A.hit(x, 466, 88, 26, { click = function(b) if b == 1 then I.sel = "lfoMode"; change(function(T) P.lfoMode.set(T, m) end) end end })
  end
  if not loaded or (I.slot == I.lastLoaded(L, "lfo") and I.addSlot(L, "lfo")) then
    W.ledButton(556, 466, 116, 26, "+ ADD LFO", false, { selected = I.sel == "addLfo" })
    A.hit(556, 466, 116, 26, { click = function(b) if b == 1 then I.addNew("lfo") end end })
  end
  -- the shape over 2 seconds, with delay and fade in
  local gx, gy, gw, gh = 274, 502, 398, 136
  W.screenBack(gx, gy, gw, gh)
  local col = W.GREEN
  local hz = A.engine:lfoHz(o)
  local span = 2000
  local pts = {}
  for x = 0, gw, 1 do
    local tms = x / gw * span
    local cyc = ((o.phase or 0) / 100 + tms / 1000 * hz)
    if o.mode == "once" then cyc = min(cyc, 0.99999) end
    local y = lfoShape(o.wave, cyc - floor(cyc), floor(cyc))
    if tms < o.delay then y = 0 elseif o.fade > 0 and tms < o.delay + o.fade then y = y * (tms - o.delay) / o.fade end
    pts[#pts + 1] = gx + x; pts[#pts + 1] = gy + gh / 2 - y * (gh / 2 - 14)
  end
  lg.setColor(col[1], col[2], col[3], 0.2); lg.line(gx, gy + gh / 2, gx + gw, gy + gh / 2)
  W.glowLine(pts, col, loaded and 1 or 0.35)
  W.crtText(string.format("LFO %d   %s   2 s", k, P.lfoRate.fmtL(L)), gx + 8, gy + 6, col, 0.8)
  W.screenFront(gx, gy, gw, gh)
  -- where it goes
  local uses = {}
  for r = 1, Song.MX_SIZE do
    if L.mx.src[r] == "lfo" .. k then
      for c = 1, Song.MX_SIZE do
        local a = L.mx.amt[r][c]
        if a ~= 0 then uses[#uses + 1] = Song.MX_DEST_LABEL[L.mx.dst[c]] .. " " .. signed(a) end
      end
    end
  end
  lg.setFont(A.small); lg.setColor(#uses > 0 and C.text or C.dim)
  lg.print(#uses > 0 and ("TO: " .. table.concat(uses, "  ")):sub(1, 62) or "Not routed yet: use the MATRIX (source LFO " .. k .. ")", 280, 648)
  lg.setColor(C.dim); lg.print("RETRIG: new cycle per note  FREE: runs on  ONE SHOT", 280, 668)
end

local mxGrab = nil
local function drawMatrixEditor(it)
  local lg = love.graphics
  local C = A.COL
  local L = ensureMods(it)
  local mx = L.mx
  local N = Song.MX_SIZE
  -- 16 x 16: source names on the left, destination names (vertical) on top, cells with amount bars
  local x0, y0, sw, hh, rh = 274, 322, 74, 54, 15
  local cw = floor((398 + A.extraW() - sw) / N)
  local gx, gy = x0 + sw, y0 + hh
  lg.setFont(A.small)
  -- crosshair of the cursor cell
  lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.10)
  lg.rectangle("fill", x0, gy + (I.mxRow - 1) * rh, sw + N * cw, rh)
  lg.rectangle("fill", gx + (I.mxCol - 1) * cw, y0, cw, hh + N * rh)
  for c = 1, N do
    local x = gx + (c - 1) * cw
    local d = mx.dst[c]
    local selc = I.mxCol == c and (I.sel == "mxDst" or I.sel == "mxCol")
    lg.setColor(selc and C.cursor or (d ~= "none" and C.text or C.dim2))
    lg.print(Song.MX_DEST_SHORT[d] or "?", x + cw / 2 - 7, y0 + hh - 4, -math.pi / 2)
    A.hit(x, y0, cw, hh, {
      hover = function() A.tip = string.format("Column %d: %s   click: change destination", c, Song.MX_DEST_LABEL[d] or "?") end,
      click = function(b) if b == 1 then I.mxCol = c; I.sel = "mxDst"; I.dropdown("mxDst") end end,
      wheel = function(dy) I.mxCol = c; I.sel = "mxDst"; adjust(dy > 0 and "right" or "left", nil, "mxDst") end,
    })
  end
  for r = 1, N do
    local y = gy + (r - 1) * rh
    local s = mx.src[r]
    local selr = I.mxRow == r and (I.sel == "mxSrc" or I.sel == "mxRow")
    lg.setColor(selr and C.cursor or (s ~= "none" and C.text or C.dim2))
    lg.print(Song.MX_SOURCE_LABEL[s] or "?", x0 + 2, y + 1)
    A.hit(x0, y, sw - 2, rh, {
      click = function(b) if b == 1 then I.mxRow = r; I.sel = "mxSrc"; I.dropdown("mxSrc") end end,
      wheel = function(dy) I.mxRow = r; I.sel = "mxSrc"; adjust(dy > 0 and "right" or "left", nil, "mxSrc") end,
    })
    for c = 1, N do
      local x = gx + (c - 1) * cw
      local a = mx.amt[r][c]
      local on = r == I.mxRow and c == I.mxCol
      lg.setColor(0.07, 0.05, 0.04); lg.rectangle("fill", x + 1, y + 1, cw - 2, rh - 2, 2, 2)
      if a ~= 0 then
        local wv = (cw - 4) / 2 * abs(a) / 100
        local mid = x + cw / 2
        if a > 0 then lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.75); lg.rectangle("fill", mid, y + 3, max(1, wv), rh - 6)
        else lg.setColor(0.35, 0.6, 0.9, 0.75); lg.rectangle("fill", mid - max(1, wv), y + 3, max(1, wv), rh - 6) end
        if cw >= 30 then
          lg.setColor(C.text)
          local txt = signed(a)
          lg.print(txt, x + cw / 2 - A.small:getWidth(txt) / 2, y + 1)
        end
      else
        lg.setColor(C.dim2[1], C.dim2[2], C.dim2[3], 0.5); lg.rectangle("fill", x + cw / 2 - 1, y + rh / 2 - 1, 2, 2)
      end
      if on then
        lg.setColor(I.sel == "mxAmt" and C.cursor or { C.cursor[1], C.cursor[2], C.cursor[3], 0.6 })
        lg.rectangle("line", x + 0.5, y + 0.5, cw - 1, rh - 1, 2, 2)
      end
      A.hit(x, y, cw, rh, {
        hover = function() A.tip = string.format("%s > %s  %s   drag up/down, wheel, double-click = 0",
          Song.MX_SOURCE_LABEL[mx.src[r]] or "?", Song.MX_DEST_LABEL[mx.dst[c]] or "?", signed(mx.amt[r][c])) end,
        click = function(b, mx_, my, double)
          I.mxRow, I.mxCol, I.sel = r, c, "mxAmt"
          if b == 2 or (b == 1 and double) then
            if mx.amt[r][c] ~= 0 then change(function(T) ensureMods(T).mx.amt[r][c] = 0 end) end
            mxGrab = nil
            return
          end
          if b == 1 then mxGrab = { y = my, v = mx.amt[r][c] } end
        end,
        drag = function(_, my)
          if not mxGrab then return end
          local v = clamp(floor(mxGrab.v + (mxGrab.y - my) * (A.shiftDown() and 0.25 or 1)), -100, 100, 0)
          if cur().mx.amt[I.mxRow][I.mxCol] ~= v then change(function(T) ensureMods(T).mx.amt[I.mxRow][I.mxCol] = v end) end
        end,
        up = function() mxGrab = nil end,
        wheel = function(dy) I.mxRow, I.mxCol, I.sel = r, c, "mxAmt"; adjust(dy > 0 and "right" or "left", A.shiftDown(), "mxAmt") end,
      })
    end
  end
  local yb = gy + N * rh + 6
  knob("mxAmt", 300, yb + 30, 14, it)
  local s, d, a = mx.src[I.mxRow], mx.dst[I.mxCol], mx.amt[I.mxRow][I.mxCol]
  lg.setColor(C.text)
  lg.print(string.format("%s  >  %s   %s", Song.MX_SOURCE_LABEL[s], Song.MX_DEST_LABEL[d], signed(a)), 344, yb + 4)
  lg.setColor(C.dim)
  lg.print("16 sources x 16 destinations. Cells: drag, wheel,", 344, yb + 22)
  lg.print("double-click = 0. Pad: ROW/COLUMN, AMOUNT.", 344, yb + 38)
  lg.print("Or right-click a knob: pick its sources there.", 344, yb + 54)
end

-- rack devices: each module / effect is its own unit with a logo and a subtitle
I.DEVICE = {
  va = { "Wyrm", "Virtual Analog Synth" }, wt = { "Scale Table", "Wavetable Oscillator" },
  add = { "Hoard", "Additive Oscillator" }, fm = { "Fire FM", "8-Operator FM" },
  sample = { "Lair Sampler", "Sample Player" }, gran = { "Ember Grains", "Granular Oscillator" },
  morph = { "Shapeshifter", "Morph Oscillator" },
  filter = { "Claw", "Filter" }, lfo = { "Pulse", "LFO" }, matrix = { "Rune Matrix", "Modulation Matrix" },
  off = { "Empty Slot", "Load an effect" },
  drive = { "Inferno", "Distortion" }, ring = { "Ouroboros", "Ring Modulator" }, crush = { "Bonecrusher", "Bitcrusher" },
  chorus = { "Choir", "Chorus Ensemble" }, flanger = { "Wingbeat", "Flanger" }, phaser = { "Phase Wyrm", "Phaser" },
  delay = { "Echo Cave", "Delay" }, reverb = { "Cathedral", "Reverb" }, comp = { "Grip", "Compressor" },
  eq = { "Forge", "3-Band EQ" }, trem = { "Tremor", "Tremolo / Auto-pan" },
  hall = { "Dragon Hall", "Plate / Hall Reverb" },
}

-- the rack device of a slot: title table for W.panel ({ name, sub, lcd }) and its colour
function I.deviceName(it, sl)
  local k = tonumber(sl:match("%d+$"))
  local kind, acc, sub
  if sl == "osc" then kind, acc = it.osc, W.ACCENT[it.osc]
  elseif sl == "filter" then kind, acc = "filter", W.ACCENT.filter
  elseif sl == "matrix" then kind, acc = "matrix", W.ACCENT.matrix
  elseif sl:sub(1, 2) == "fx" then
    local f = it.afx and it.afx[k]
    kind = f and f.type or "off"
    acc = W.ACCENT[kind] or W.ACCENT.fx
  else kind, acc = "lfo", W.ACCENT.lfo end
  local d = I.DEVICE[kind] or { (kind or "?"):upper(), "" }
  sub = d[2]
  if sl:sub(1, 2) == "fx" then sub = "FX " .. k .. "  " .. sub
  elseif kind == "lfo" then sub = "LFO " .. (k or "") end
  if sl == "filter" then sub = sub .. "  " .. (Song.FILTER_MODEL_LABEL[it.fmodel] or "") end
  local t = { name = d[1], sub = sub, kind = kind }
  t.lcd = DP.label(it, sl)
  if sl == "osc" then t.right, t.reserve, t.lcdW = false, 162, 116 end
  -- (tests and the plain look read the title as text)
  t.text = (sub .. "  " .. d[1]):upper()
  return t, acc
end

-- the device's patch display (header): selection ring, click = the list, wheel / arrows = previous / next
function I.devPresetHit(r)
  local x, y, w, h = r[1], r[2], r[3], r[4]
  if I.sel == "devPreset" then
    love.graphics.setColor(A.COL.cursor); love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", x - 2, y - 2, w + 4, h + 4, 3, 3); love.graphics.setLineWidth(1)
  end
  if not P.devPreset or #optsOf(P.devPreset) == 0 then return end
  A.hit(x, y, w, h, {
    click = function(b) if b == 1 then I.sel = "devPreset"; I.dropdown("devPreset") end end,
    wheel = function(dy) I.sel = "devPreset"; adjust(dy > 0 and "left" or "right", nil, "devPreset") end,
  })
  for k = 1, 2 do
    local bx = x - 40 + (k - 1) * 19
    W.stepButton(bx, y, 17, h, k == 1 and -1 or 1)
    A.hit(bx, y, 17, h, { click = function(b) if b == 1 then I.sel = "devPreset"; adjust(k == 1 and "left" or "right", nil, "devPreset") end end })
  end
end

-- user device presets (MENU)
function I.saveDevPreset()
  local L = cur(true)
  local name = DP.saveUser(L, I.slot)
  if name then A.say("Device preset saved: " .. name) else A.say("This rack slot has no presets") end
end
function I.deleteDevPreset()
  local name = DP.deleteUser(cur(), I.slot)
  if name then A.say("Device preset deleted: " .. name) end
end

local function drawEditor(it)
  EH = A.H - 50 - EDIT_DY - EY
  local L = ensureMods(it)
  local sl0 = I.slot
  local k0 = slotNum(sl0)
  local title, acc = I.deviceName(it, sl0)
  local lcd = W.panel(EX, EY, EW, EH, title, acc)
  if lcd then I.devPresetHit(lcd) end
  local sl = I.slot
  if sl == "osc" then drawOscEditor(it)
  elseif sl == "filter" then drawFilterEditor(it)
  elseif sl == "matrix" then drawMatrixEditor(it)
  elseif sl:sub(1, 2) == "fx" then drawFxEditor(it)
  else drawLfoEditor(it) end
end

------------------------------------------------------------------ drawing: envelope CRT

-- the envelope CRT: tabs AMP / FILTER / PITCH / MOD, points to drag, the amount and destination below
local ENV_IDS = { "envA", "envD", "envS", "envR" }
local envGrab = nil
local function drawEnvCRT(it, ex, ey, ew, eh)
  local lg = love.graphics
  local col = W.AMBER
  local keys = ENVK[I.envTab]
  local a, d, s, r = it[keys[1]], it[keys[2]], it[keys[3]], it[keys[4]]
  local cw, ch = ew or (310 + A.extraW()), eh or 184
  local geo = {}
  local amountId = (I.envTab == "filter" and "fenv") or (I.envTab == "pitch" and "penv") or (I.envTab == "mod" and "menv") or nil
  local sx, sy, sw, sh = W.crt(ex or 694, ey or 268, cw, ch, ENV_LABEL[I.envTab] .. " ENVELOPE", col, function(w, h)
    W.graticule(w, h, col, 8, 6)
    -- tabs
    local tw = floor((w - 12) / 4)
    for k, t in ipairs(ENV_TABS) do
      local x = 6 + (k - 1) * tw
      local on = t == I.envTab
      lg.setColor(col[1], col[2], col[3], on and 0.35 or 0.08)
      lg.rectangle("fill", x + 1, 4, tw - 4, 17, 3, 3)
      lg.setColor(col[1], col[2], col[3], on and 1 or 0.45)
      lg.rectangle("line", x + 1.5, 4.5, tw - 5, 16, 3, 3)
      if on and I.sel == "envTab" then lg.rectangle("line", x - 0.5, 2.5, tw - 1, 20, 4, 4) end
      W.crtText(ENV_LABEL[t], x + (tw - 4) / 2 - #ENV_LABEL[t] * 3.5, 6, col, on and 1 or 0.6)
    end
    geo.tw = tw
    -- the shape: every point has its own quarter so dragging one never moves the others
    local px, top, bot = 10, 42, h - 24
    local q = (w - 2 * px) / 4
    local function frac(id, v) return fracOf(P[id], v) end
    local xa = px + q * frac("envA", a)
    local xd = px + q + q * frac("envD", d)
    local xs = px + 3 * q
    local xr = xs + q * frac("envR", r)
    local ys = bot - (bot - top) * s / 100
    W.glowLine({ px, bot, xa, top, xd, ys, xs, ys, xr, bot }, col)
    -- ghost envelope: what the modulation does to this envelope's target right now (AMP: level / volume,
    -- FILTER: cutoff, PITCH: pitch). The edited envelope above stays as it is.
    -- ghost envelope: what the modulation does right now (live note or preview) to the envelope's stages
    -- (attack / decay / sustain / release destinations) and to its target (AMP: level, FILTER: cutoff, PITCH: pitch).
    -- The edited envelope above stays as it is.
    local m = curMod(it)
    if m then
      local H = bot - top
      local scale, off = 1, 0
      if I.envTab == "amp" then scale = m.lvl or 1
      elseif I.envTab == "filter" then off = (m.cutMod or 0) / 100 * H
      elseif I.envTab == "pitch" then off = ((m.pitch or 0) + (m.fine or 0)) / max(1, abs(it.penv or 0), 12) * H end
      local e = m.env[I.envTab]
      local ga, gd, gs, gr = e[1], e[2], e[3], e[4]
      if abs(scale - 1) > 0.01 or abs(off) > 0.5 or abs(ga - a) >= 1 or abs(gd - d) >= 1 or abs(gs - s) >= 0.5
        or abs(gr - r) >= 1 then
        local gxa = px + q * frac("envA", ga)
        local gxd = px + q + q * frac("envD", gd)
        local gxr = xs + q * frac("envR", gr)
        local gys = bot - (bot - top) * gs / 100
        local function Y(y) return max(24, min(h - 6, bot - (bot - y) * scale - off)) end
        local gc = { 1.0, 0.95, 0.55 }
        W.glowLine({ px, Y(bot), gxa, Y(top), gxd, Y(gys), xs, Y(gys), gxr, Y(bot) }, gc, 0.9)
        W.crtText("~ MOD", w - 48, 40, gc, 0.9)
      end
    end
    lg.setColor(col[1], col[2], col[3], 0.25)
    for k = 1, 3 do lg.line(px + k * q, top - 4, px + k * q, bot) end
    local pts = { { xa, top, "envA" }, { xd, ys, "envD" }, { xs, ys, "envS" }, { xr, bot, "envR" } }
    for _, pt in ipairs(pts) do
      local hot = I.sel == pt[3] or (envGrab and envGrab.id == pt[3])
      lg.setColor(col[1], col[2], col[3], hot and 1 or 0.7)
      lg.rectangle(hot and "fill" or "line", pt[1] - 4, pt[2] - 4, 8, 8)
    end
    geo.pts, geo.px, geo.q, geo.top, geo.bot = pts, px, q, top, bot
    W.crtText(string.format("A %s  D %s  S %d%%  R %s", ms(a), ms(d), s, ms(r)), 8, 24, col, 0.9)
    -- amount (and destination) row
    if amountId then
      local ap = P[amountId]
      local sel = I.sel == amountId
      W.crtText((sel and "> " or "") .. "AMOUNT " .. valueText(ap, it), 8, h - 18, col, sel and 1 or 0.8)
      if I.envTab == "mod" then
        local dsel = I.sel == "mdest"
        W.crtText((dsel and "> " or "") .. "TO " .. (Song.MOD_DEST_LABEL[it.mdest] or "?") .. " v", w * 0.45, h - 18, col, dsel and 1 or 0.8)
      end
    else
      W.crtText("drag the points   wheel: change", 8, h - 18, col, 0.5)
    end
    -- the preview voice
    local v = A.engine.voices[Song.NUM_CH + 1]
    if I.envTab == "amp" and v.active and v.ins == it then
      local e = v.env or 0
      local x
      if v.stage == 1 then x = px + (xa - px) * e
      elseif v.stage == 2 then x = xa + (xd - xa) * (1 - e) / max(0.001, 1 - s / 100)
      elseif v.stage == 3 then x = (xd + xs) / 2
      else x = xs + (xr - xs) * (1 - e / max(0.001, s > 0 and s / 100 or 1)) end
      W.glowDot(x, bot - (bot - top) * e, col)
    end
  end, { curve = 0.08 })
  -- mouse: drag points (left/right = time, up/down = sustain level), tabs, amount
  local function pointAt(mx, my)
    local best, bd = nil, 1e9
    for _, pt in ipairs(geo.pts or {}) do
      local dx, dy = sx + pt[1] - mx, sy + pt[2] - my
      local dd = dx * dx + dy * dy
      if dd < bd then best, bd = pt[3], dd end
    end
    return best
  end
  local function moveTo(id, mx, my)
    local x, y = mx - sx, my - sy
    local q, px = geo.q, geo.px
    if id == "envA" then setFrac(P.envA, (x - px) / q)
    elseif id == "envD" then
      setFrac(P.envD, (x - px - q) / q)
      setFrac(P.envS, (geo.bot - y) / (geo.bot - geo.top))
    elseif id == "envS" then setFrac(P.envS, (geo.bot - y) / (geo.bot - geo.top))
    elseif id == "envR" then setFrac(P.envR, (x - px - 3 * q) / q) end
  end
  A.hit(sx, sy + 22, sw, sh - 40, {
    click = function(b, mx, my, double)
      if b == 2 then
        -- right-click on a point: modulate that stage (attack / decay / sustain / release); elsewhere: the menu
        local id = pointAt(mx, my)
        for _, pt in ipairs(geo.pts or {}) do
          if pt[3] == id and (sx + pt[1] - mx) ^ 2 + (sy + pt[2] - my) ^ 2 < 24 * 24 then
            I.sel = id
            I.modMenu(id); return
          end
        end
        I.openMenu(); return
      end
      if b ~= 1 then return end
      local id = pointAt(mx, my)
      I.sel = id
      if double then
        local L = cur()
        local key = ENVK[I.envTab][({ envA = 1, envD = 2, envS = 3, envR = 4 })[id]]
        if DEFAULTS[key] ~= nil and L[key] ~= DEFAULTS[key] then change(function(T) T[key] = DEFAULTS[key] end) end
        return
      end
      envGrab = { id = id }
      moveTo(id, mx, my)
    end,
    drag = function(mx, my) if envGrab then moveTo(envGrab.id, mx, my) end end,
    up = function() envGrab = nil end,
    wheel = function(dy, mx, my)
      local id = I.sel
      if not (id == "envA" or id == "envD" or id == "envS" or id == "envR") then id = "envA" end
      I.sel = id
      adjust(dy > 0 and "right" or "left", A.shiftDown(), id)
    end,
  })
  local tw = geo.tw or 68
  for k, t in ipairs(ENV_TABS) do
    A.hit(sx + 6 + (k - 1) * tw, sy + 2, tw - 2, 20, {
      click = function(b) if b == 1 then I.envTab = t; I.sel = "envTab" elseif b == 2 then I.openMenu() end end,
      wheel = function(dy) I.sel = "envTab"; adjust(dy > 0 and "right" or "left", nil, "envTab") end,
    })
  end
  if amountId then
    controlHit(amountId, sx, sy + sh - 20, I.envTab == "mod" and floor(sw * 0.44) or sw, 20)
    if I.envTab == "mod" then controlHit("mdest", sx + floor(sw * 0.45), sy + sh - 20, sw - floor(sw * 0.45), 20) end
  end
end

------------------------------------------------------------------ drawing: module CRT

local function drawLayerMap(lg, col, w, h)
  local ins = A.song.instruments[A.ins]
  local kx = function(k) return 8 + (w - 16) * k / (Song.MAX_NOTE + 1) end
  local area = h - 52
  for k = 1, Song.MAX_LAYERS do
    local L = (k == 1 and ins) or (ins.layers and ins.layers[k])
    if L and (L.on ~= false or k == I.layer) then
      local y1 = 20 + area * (1 - L.velHi / 127)
      local y2 = 20 + area * (1 - L.velLo / 127)
      local x1, bw = kx(L.keyLo), max(2, kx(L.keyHi + 1) - kx(L.keyLo) - 1)
      local a = (k == I.layer) and 1 or 0.45
      if L.on == false then a = 0.25 end
      lg.setColor(col[1], col[2], col[3], 0.12 * a)
      lg.rectangle("fill", x1, y1, bw, max(2, y2 - y1))
      lg.setColor(col[1], col[2], col[3], 0.9 * a)
      lg.rectangle("line", x1 + 0.5, y1 + 0.5, bw, max(2, y2 - y1))
      W.crtText(tostring(k), x1 + 3, y1 + 2, col, a)
    end
  end
  local ky = h - 30
  for k = 0, Song.MAX_NOTE do
    local black = ({ [1] = 1, [3] = 1, [6] = 1, [8] = 1, [10] = 1 })[k % 12]
    lg.setColor(col[1], col[2], col[3], black and 0.15 or 0.45)
    lg.rectangle("fill", kx(k), ky, max(1, (w - 16) / (Song.MAX_NOTE + 1) - 0.5), black and 10 or 16)
  end
  W.crtText(string.format("%d LAYERS ON   KEY ->  VEL ^", Song.layerCount(ins)), 8, 4, col, 0.9)
end

-- FM routing graph from the operator matrix: carriers on the bottom row above OUT, each modulator one row above
-- the highest operator it modulates; loops and feedback drawn as small arcs
local function fmGraph(w, h, it)
  it = it or cur()
  local N = Song.NUM_OPS
  local used = Song.fmUsed(it)
  local mx = it.fmMx
  -- depth = the shortest path down to a carrier (well defined with loops too)
  local depth = {}
  for k = 1, N do if used[k] and it.fmOut[k] > 0 then depth[k] = 0 end end
  for d = 0, N - 2 do
    for i = 1, N do
      if used[i] and not depth[i] then
        for j = 1, N do
          if i ~= j and mx[i][j] > 0 and depth[j] == d then depth[i] = d + 1; break end
        end
      end
    end
  end
  local nodes, byK, cols, maxD = {}, {}, {}, 0
  for k = 1, N do
    if used[k] then
      local n = { k = k, depth = depth[k] or 0 }
      nodes[#nodes + 1] = n; byK[k] = n
      cols[n.depth] = cols[n.depth] or {}
      table.insert(cols[n.depth], n)
      maxD = max(maxD, n.depth)
    end
  end
  -- carriers on the right next to the OUT bus, modulators further left by depth
  local bw, bh = 24, 16
  local colW = min(44, (w - 50 - bw) / max(1, maxD))
  for d = 0, maxD do
    local col = cols[d] or {}
    local rowH = (h - 26) / (#col + 1)
    for i, n in ipairs(col) do
      n.x = floor(w - 40 - bw - d * colW)
      n.y = floor(18 + rowH * i - bh / 2)
    end
  end
  return nodes, byK, bw, bh
end

local function drawFMCRT(lg, col, w, h)
  local it = cur()
  local nodes, byK, bw, bh = fmGraph(w, h, it)
  local bx = w - 24
  lg.setColor(col[1], col[2], col[3], 0.8)
  lg.rectangle("fill", bx, 20, 3, h - 30)
  W.crtText("OUT", bx - 10, h - 14, col, 0.9)
  for _, n in ipairs(nodes) do
    local cy = n.y + bh / 2
    if it.fmOut[n.k] > 0 then W.glowLine({ n.x + bw, cy, bx, cy }, col, 0.4 + 0.5 * it.fmOut[n.k] / 100) end
    for _, t in ipairs(nodes) do
      local a = it.fmMx[n.k][t.k]
      if t ~= n and a > 0 then
        local al = 0.3 + 0.6 * a / 100
        if t.x > n.x then W.glowLine({ n.x + bw, cy, t.x, t.y + bh / 2 }, col, al)
        else
          -- backwards (a loop): over the top of both boxes
          W.glowLine({ n.x + bw / 2, n.y, n.x + bw / 2, min(n.y, t.y) - 6, t.x + bw / 2, min(n.y, t.y) - 6, t.x + bw / 2, t.y }, col, al)
        end
      end
    end
    if it.fmMx[n.k][n.k] > 0 then
      lg.setColor(col[1], col[2], col[3], 0.8); lg.arc("line", "open", n.x + bw / 2, n.y, 6, math.pi, 2 * math.pi)
    end
  end
  for _, n in ipairs(nodes) do
    local a = n.k == I.fmOp and 1 or 0.55
    lg.setColor(col[1], col[2], col[3], 0.15 * a); lg.rectangle("fill", n.x, n.y, bw, bh, 3, 3)
    lg.setColor(col[1], col[2], col[3], a); lg.rectangle("line", n.x + 0.5, n.y + 0.5, bw, bh, 3, 3)
    W.crtText(tostring(n.k), n.x + bw / 2 - 3, n.y + 1, col, a)
  end
  W.crtText("OPERATORS  (click: edit)", 8, 2, col, 0.8)
  return nodes, bw, bh
end

-- additive partial bars, drawn with the mouse or set with PARTIAL + LEVEL
local function drawPartials(lg, col, w, h, it)
  local n = Song.NUM_PARTIALS
  local bw = (w - 16) / n
  local top, bot = 22, h - 16
  for k = 1, n do
    local v = (it.partials[k] or 0) / 100
    local x = 8 + (k - 1) * bw
    local sel = k == I.partial
    lg.setColor(col[1], col[2], col[3], sel and 0.95 or 0.55)
    lg.rectangle("fill", x + 1, bot - (bot - top) * v, bw - 2, (bot - top) * v)
    if sel then lg.setColor(col); lg.rectangle("line", x + 0.5, top, bw - 1, bot - top) end
  end
  W.crtText(string.format("PARTIALS   #%d = %d", I.partial, it.partials[I.partial] or 0), 8, 4, col, 0.9)
end

local function drawModuleCRT(it, mx, my, mw, mh)
  local lg = love.graphics
  local col = W.GREEN
  local p = P[I.sel]
  local zoneView = p.zone
  local title = (zoneView and "LAYER MAP") or (it.osc == "add" and "PARTIALS") or (it.osc == "fm" and "FM OPERATORS")
    or (it.osc == "wt" and "WAVETABLE") or (it.osc == "sample" and (it.wave == "multi" and "KEY MAP" or "SAMPLE")) or (it.osc == "gran" and "GRAINS") or "WAVEFORM"
  local fmNodes, fbw, fbh
  local cw, ch = mw or (310 + A.extraW()), mh or (A.H - 50 - 74 - 460)
  mx, my = mx or 694, my or 460
  local sx, sy, sw, sh = W.crt(mx, my, cw, ch, title, col, function(w, h)
    W.graticule(w, h, col, 8, 6)
    local mid = h / 2
    local m = curMod(it)
    if zoneView then
      drawLayerMap(lg, col, w, h)
    elseif it.osc == "add" then
      drawPartials(lg, col, w, h, it)
    elseif it.osc == "fm" then
      fmNodes, fbw, fbh = drawFMCRT(lg, col, w, h)
    elseif it.osc == "wt" then
      -- frames stacked back to front (dim); the wave at the position (live with modulation) glows in its place
      local tbl = wtFrames(it)
      local nf = tbl.n
      local pos = (m and m.wtpos) or it.wtPos or 0
      local fp = pos / 100 * (nf - 1)
      local nshow = min(nf, 12)
      local span = w - 90
      for j = nshow - 1, 0, -1 do
        local fi = floor(j * (nf - 1) / max(1, nshow - 1) + 0.5)
        local ox, oy = j * 6, -j * 6
        local pts = {}
        for k = 0, span, 3 do
          local v = tbl[fi][floor(k / span * (Synth.N - 1))]
          pts[#pts + 1] = 14 + ox + k; pts[#pts + 1] = mid + 36 + oy - v * 26
        end
        W.glowLine(pts, col, 0.22)
      end
      -- the exact (interpolated) wave, drawn at its depth in the stack
      local fi = min(nf - 2, floor(fp))
      local ff = fp - fi
      if nf < 2 then fi, ff = 0, 0 end
      local A1, B1 = tbl[fi], tbl[min(nf - 1, fi + 1)]
      local dj = fp / max(1, nf - 1) * (nshow - 1)
      local ox, oy = dj * 6, -dj * 6
      local pts = {}
      for k = 0, span, 3 do
        local i = floor(k / span * (Synth.N - 1))
        local v = A1[i] + (B1[i] - A1[i]) * ff
        pts[#pts + 1] = 14 + ox + k; pts[#pts + 1] = mid + 36 + oy - v * 26
      end
      W.glowLine(pts, col, 1)
      W.crtText(string.format("%s   POS %d%s", tableLabel(it.wt or "BASIC"), floor(pos + 0.5),
        (m and m.wtpos and abs(m.wtpos - (it.wtPos or 0)) >= 0.5) and "  (MOD)" or ""), 8, 4, col, 0.9)
    elseif it.osc == "sample" and it.wave == "multi" then
      local m = it.multi and A.engine:getMulti(it.multi, it.preset)
      if m then
        local kx = function(k) return 8 + (w - 16) * k / 128 end
        local area = h - 56
        for _, r in ipairs(m.regions) do
          local y1 = 20 + area * (1 - r.hivel / 127)
          local y2 = 20 + area * (1 - r.lovel / 127)
          lg.setColor(col[1], col[2], col[3], 0.18)
          lg.rectangle("fill", kx(r.lo), y1, max(1, kx(r.hi + 1) - kx(r.lo) - 1), max(2, y2 - y1 - 1))
          lg.setColor(col[1], col[2], col[3], 0.8)
          lg.rectangle("line", kx(r.lo) + 0.5, y1 + 0.5, max(1, kx(r.hi + 1) - kx(r.lo) - 1), max(2, y2 - y1 - 1))
          W.glowLine({ kx(r.root + 12), y1, kx(r.root + 12), y2 }, col, 0.8)
        end
        local ky = h - 32
        for k = 0, 127 do
          local black = ({ [1] = 1, [3] = 1, [6] = 1, [8] = 1, [10] = 1 })[k % 12]
          lg.setColor(col[1], col[2], col[3], black and 0.15 or 0.45)
          lg.rectangle("fill", kx(k), ky, max(1, (w - 16) / 128 - 0.5), black and 12 or 20)
        end
        W.crtText(string.format("%d REGIONS  KEY ->  VEL ^", #m.regions), 8, 4, col, 0.9)
      else
        W.crtText("NO MULTI-SAMPLE LOADED", 8, mid - 8, col)
      end
    elseif it.osc == "gran" then
      local smp = A.engine:getSample(it.sample)
      if smp then
        local pts = {}
        local wy, wh = 24, h - 40
        for k = 0, w - 1, 2 do
          local a = smp.data[floor(k / w * (smp.len - 1)) + 1] or 0
          pts[#pts + 1] = k; pts[#pts + 1] = wy + wh / 2 - a * wh * 0.45
        end
        W.glowLine(pts, col, 0.55)
        -- position and spray zone
        local pos = it.grPos / 100 * w
        local sp = it.grSpray / 100 * w * 0.5
        lg.setColor(col[1], col[2], col[3], 0.14); lg.rectangle("fill", pos - sp, wy, sp * 2, wh)
        lg.setColor(1, 1, 1, 0.7); lg.line(pos, wy, pos, wy + wh)
        -- the grains playing now (voices of this layer)
        local n = 0
        local function grains(v)
          if not (v and v.active and v.ins == it and v.c and v.smp) then return end
          local c = v.c
          local len = v.smp.len
          for j = 1, Song.MAX_GRAINS do
            local gl = c.gLen[j]
            if gl > 0 then
              n = n + 1
              local x = (c.gPos[j] - 1) / max(1, len - 1) * w
              local a = 1 - math.abs(2 * c.gAge[j] / gl - 1)
              lg.setColor(1, 0.85, 0.3, 0.25 + 0.75 * a)
              lg.circle("fill", x, wy + wh / 2 + ((j * 37) % 60 - 30) * wh / 80, 2 + 3 * a)
            end
          end
        end
        for _, v in ipairs(A.engine.voices) do
          grains(v)
          if v.sub then for _, sv in ipairs(v.sub) do grains(sv) end end
        end
        W.crtText(string.format("%s   POS %d%%  SPRAY %d%%  %s  %d/s%s", baseName(it.sample), it.grPos, it.grSpray,
          ms(it.grSize), it.grDens, n > 0 and ("   " .. n .. " GRAINS") or ""), 8, 4, col, 0.9)
      else
        W.crtText("NO SAMPLE: RECORD ONE OR PICK A FILE", 8, mid - 8, col)
      end
    elseif it.osc == "sample" then
      local smp = A.engine:getSample(it.sample)
      if smp then
        local pts = {}
        for k = 0, w - 1 do
          local a = smp.data[floor(k / w * (smp.len - 1)) + 1] or 0
          pts[#pts + 1] = k; pts[#pts + 1] = mid - a * h * 0.42
        end
        W.glowLine(pts, col)
        W.crtText(baseName(it.sample), 8, 4, col, 0.9)
      else
        W.crtText("NO SAMPLE LOADED", 8, mid - 8, col)
      end
    elseif I.pen and (it.osc == "va" or it.osc == "morph") then
      -- draw mode: the oscillator's points, the pen and its value
      local t = Song.drawTable(it.oscs[I.vaTab])
      local x0, ww = 10, w - 20
      local amp = h * 0.38
      lg.setColor(col[1], col[2], col[3], 0.35); lg.line(x0, mid, x0 + ww, mid)
      local pts = {}
      for i = 1, DN do pts[#pts + 1] = x0 + (i - 1) / (DN - 1) * ww; pts[#pts + 1] = mid - t[i] * amp end
      W.glowLine(pts, col)
      for i = 1, DN do lg.setColor(col[1], col[2], col[3], 0.7); lg.rectangle("fill", pts[2 * i - 1] - 1, pts[2 * i] - 1, 2, 2) end
      local px, py = x0 + (I.pen.x - 1) / (DN - 1) * ww, mid - I.pen.y * amp
      local bl = W.blink()
      lg.setColor(1, 1, 1, 0.25 + 0.5 * bl); lg.line(px, 14, px, h - 4); lg.line(x0, py, x0 + ww, py)
      lg.setColor(1, 1, 1, bl); lg.setLineWidth(2); lg.circle("line", px, py, 5); lg.setLineWidth(1)
      -- the pen nib
      lg.polygon("fill", px, py, px + 6, py - 12, px + 10, py - 8)
      W.crtText(string.format("DRAW OSC %d   POINT %d  %+.2f   A: DRAW  Y: TOOLS  B: DONE", I.vaTab, I.pen.x, I.pen.y),
        8, 4, col, 0.95)
    else
      local pts = {}
      -- MORPH blends shapes of different loudness: its display is scaled to fill the screen
      local gain = 1
      if it.osc == "morph" then
        local pk = 0
        for k = 0, 63 do pk = max(pk, abs(cycleAt(it, k / 64))) end
        if pk > 0.02 then gain = 0.9 / pk end
      end
      for k = 0, w - 1, 2 do
        pts[#pts + 1] = k; pts[#pts + 1] = mid - cycleAt(it, (k / w * 2) % 1) * gain * h * 0.4
      end
      W.glowLine(pts, col)
      local n = 0
      for _, o in ipairs(it.oscs) do if o.on and o.level > 0 then n = n + 1 end end
      if it.osc == "morph" then
        local u = I.morphNow(it)
        local ja, wa, jb, wb = Song.morphPair(it.oscs, u, Song.MORPH_CYCLIC[it.morphMode])
        W.crtText(string.format("MORPH  %d OSC   %s", n, ja and (jb and wb > 0 and string.format("%d > %d", ja, jb) or tostring(ja)) or "-"),
          8, 4, col, 0.9)
      else
        W.crtText(string.format("VA  %d OSCILLATOR%s", n, n == 1 and "" or "S"), 8, 4, col, 0.9)
      end
    end
  end)
  if not zoneView and it.osc == "add" then
    -- draw partials with the mouse
    local function paint(mx, my)
      local n = Song.NUM_PARTIALS
      local k = clamp(floor((mx - sx - 8) / ((sw - 16) / n)) + 1, 1, n, 1)
      local v = clamp(floor((1 - (my - sy - 22) / (sh - 38)) * 100 + 0.5), 0, 100, 0)
      I.partial, I.sel = k, "partialLevel"
      local L = cur()
      if L.partials[k] ~= v then
        if not I.painting then A.edit(); I.painting = true end
        cur(true).partials[k] = v
      end
    end
    A.hit(sx, sy, sw, sh, {
      click = function(b, mx, my) if b == 1 then I.painting = false; paint(mx, my) elseif b == 2 then I.openMenu() end end,
      drag = function(mx, my) paint(mx, my) end,
      up = function() I.painting = false end,
      wheel = function(dy) I.sel = "partialLevel"; adjust(dy > 0 and "right" or "left") end,
    })
  elseif not zoneView and (it.osc == "va" or it.osc == "morph") then
    -- EDIT button on the screen: the pen (draw mode); in draw mode the mouse draws too
    local bx, by = sx + sw - 62, sy + sh - 26
    if I.pen then
      local function pen(mx, my, first)
        local x0, ww, amp = 10, sw - 20, sh * 0.38
        local x = clamp(floor((mx - sx - x0) / ww * (DN - 1) + 0.5) + 1, 1, DN, 1)
        local y = max(-1, min(1, (sy + sh / 2 - my) / amp))
        local from = (not first) and I.pen.x or nil
        I.pen.x, I.pen.y = x, y
        I.penWrite(from)
      end
      A.hit(sx, sy, sw, sh, {
        click = function(b, mx, my) if b == 1 then A.edit(); pen(mx, my, true) elseif b == 2 then I.drawMenu() end end,
        drag = function(mx, my) pen(mx, my, false) end,
      })
    else
      previewHit(mx, my, cw, ch)
    end
    W.ledButton(bx, by, 56, 22, I.pen and "DONE" or "EDIT", I.pen ~= nil, {})
    A.hit(bx, by, 56, 22, { click = function(b)
      if b ~= 1 then return end
      if I.pen then I.closeDraw() else I.openDraw() end
    end })
  elseif not zoneView and it.osc == "fm" and fmNodes then
    previewHit(mx, my, cw, ch)
    for _, n in ipairs(fmNodes) do
      A.hit(sx + n.x, sy + n.y, fbw, fbh, { click = function(b) if b == 1 then I.fmOp, I.sel = n.k, "fmOp" end end })
    end
  else
    previewHit(mx, my, cw, ch)
  end
end
I.fmGraph = fmGraph

------------------------------------------------------------------ drawing: layers panel

local function drawLayers(it)
  local lg = love.graphics
  local C = A.COL
  local ins = A.song.instruments[A.ins]
  local RW = 310 + A.extraW()            -- the right column takes a wide window's extra width
  local bs = floor((RW - 20) / Song.MAX_LAYERS)
  W.panel(694, 76, RW, 184, "LAYERS")
  for k = 1, Song.MAX_LAYERS do
    local x, y = 704 + (k - 1) * bs, 102
    local L = (k == 1 and ins) or (ins.layers and ins.layers[k])
    local on = L and L.on ~= false
    W.ledButton(x, y, bs - 3, 49, "LAYER " .. k, on, { selected = k == I.layer, dim = not L })
    A.hit(x, y, bs - 3, 49, {
      click = function(b, mx, my, double)
        if b == 1 then
          I.layer = k
          if double then adjust("right", nil, "on") end
        elseif b == 2 then I.layer = k; I.openMenu() end
      end,
      wheel = function(dy) selectLayer(I.layer - dy) end,
    })
  end
  for k, id in ipairs({ "keyLo", "keyHi", "velLo", "velHi", "transpose" }) do
    knob(id, 726 + (k - 1) * floor((RW - 86) / 4), 174, 12, it)
  end
  W.ledButton(704, 230, 96, 24, "LAYER ON", it.on ~= false, { selected = I.sel == "on" })
  A.hit(704, 230, 96, 24, { click = function(b) if b == 1 then I.sel = "on"; adjust("right") end end })
  lg.setFont(A.small)
  lg.setColor(I.sel == "layer" and C.cursor or C.dim)
  lg.print(string.format("LAYER %d  %s   %d ON", I.layer, Song.MODULE_SHORT[it.osc] or "", Song.layerCount(ins)), 812, 236)
  A.hit(812, 230, 184, 24, { click = function(b) if b == 1 then I.sel = "layer" end end,
    wheel = function(dy) selectLayer(I.layer - dy) end })
end

------------------------------------------------------------------ drawing: piano
local drawPiano

-- preview keyboard under the CRTs: click / drag to play, wheel = octave; on the pad hold Y to play
-- the marked note, Y + left/right = semitone, Y + up/down = octave
I.pianoBase = 3
local pianoKey = nil
local function pianoPlay(note)
  if note == pianoKey then return end
  pianoKey = note
  A.last.note = note
  A.engine:previewOn(A.ins, note)
end
function I.previewStep(d)
  A.last.note = clamp((A.last.note or 48) + d, 0, Song.MAX_NOTE, 48)
  A.engine:previewOn(A.ins, A.last.note)
  A.say("Preview note " .. Song.noteName(A.last.note))
end

drawPiano = function(it)
  local lg = love.graphics
  local C = A.COL
  local RW = 310 + A.extraW()
  local x, y, h = 694, A.H - 50 - 66, 66
  W.frameRect(x, y, RW, h, 3)
  lg.setColor(0.13, 0.03, 0.05); lg.rectangle("fill", x + 3, y + 3, RW - 6, h - 6)
  lg.setColor(C.line); lg.rectangle("line", x + 5.5, y + 5.5, RW - 11, h - 11, 2, 2)
  local kx, ky, kwid, kh = x + 9, y + 9, RW - 18, h - 18
  local nOct = max(2, floor(kwid / (7 * 21)))
  -- keep the preview note on the keyboard
  local note = A.last.note or 48
  if note < I.pianoBase * 12 or note >= (I.pianoBase + nOct) * 12 then
    I.pianoBase = clamp(floor(note / 12) - floor((nOct - 1) / 2), 0, floor(Song.MAX_NOTE / 12) - nOct + 1, 3)
  end
  local lit = {}
  local e = A.engine
  for c = 1, Song.NUM_CH + 1 do
    local v = e.voices[c]
    if v and v.active and v.stage and v.stage < 4 and v.insIdx == A.ins and v.note then lit[v.note] = true end
  end
  local keyAt = W.piano(kx, ky, kwid, kh, I.pianoBase * 12, nOct, lit, note)
  A.hit(kx, ky, kwid, kh, {
    hover = function() A.tip = "Piano: click or drag to play   wheel: octave   pad: hold Y = play, Y+left/right = note, Y+up/down = octave" end,
    click = function(b, mx, my)
      if b == 2 then I.openMenu(); return end
      if b ~= 1 then return end
      pianoKey = nil
      local n = keyAt(mx, my)
      if n then pianoPlay(n) end
    end,
    drag = function(mx, my)
      local n = keyAt(mx, my)
      if n then pianoPlay(n) end
    end,
    up = function() pianoKey = nil; A.engine:previewOff() end,
    wheel = function(dy)
      I.pianoBase = clamp(I.pianoBase + dy, 0, floor(Song.MAX_NOTE / 12) - nOct + 1, 3)
      A.last.note = clamp(note + dy * 12, 0, Song.MAX_NOTE, 48)
    end,
  })
end

function I.draw()
  I.help = SE.active() and (SE.rec and SE.REC_HELP or SE.HELP) or I.HELP_MAIN
  if I.auditionUntil and love.timer.getTime() > I.auditionUntil then
    I.auditionUntil = nil
    if not A.held.y then A.engine:previewOff() end
  end
  local it = cur()
  A.engine.watchL = it      -- the engine reports this layer's live modulation (knobs and CRTs animate)
  I.frameN = I.frameN + 1
  -- the selected control must exist for this module / tab
  local list = I.params(it)
  local found = false
  for _, id in ipairs(list) do if id == I.sel then found = true end end
  if not found then I.sel = "rack" end
  drawList()
  drawLayers(it)
  drawLCD(it)
  drawRack(it)
  A.shift(0, EDIT_DY)
  drawEditor(it)
  A.unshift()
  drawEnvCRT(it)
  drawModuleCRT(it)
  drawPiano(it)
  if SE.active() then
    -- the sample editor / recorder covers the rack and editor panels (and blocks their clicks)
    local x, y, w, h = 262, 146, A.W - 272, A.H - 156
    A.hit(x, y, w, h, {})
    SE.draw(x, y, w, h)
  end
end

------------------------------------------------------------------ Brick layout
-- The controls of I.params (the same D-pad order: up/down choose, left/right change) laid out as pages of
-- knobs: 4 columns x 3 rows. Knobs take one cell, list / text controls (preset, rack slot, wave, ...) two.
-- Sections start a new page: PRESET + ZONE, the open RACK slot, ENVELOPE.
local BIG_COLS, BIG_ROWS, BIG_TOP, BIG_ROW_H = 4, 3, 20, 94
local BIG_CRT_ROWS, BIG_CRT_H, BIG_CRT_ROW_H = 2, 122, 74     -- pages with a CRT: smaller rows under it
local BIG_BROWSER_H = 196

-- the preset browser (PATCH MEMORY): SONG / FACTORY / USER tabs and the list. On the PRESET control it lists
-- the presets (left/right: previous / next, A + left/right: category, tap A: categories), elsewhere the song's
-- 64 instruments (L1/R1).
local function drawBrowserBig(x, y, w, h)
  W.panel(x, y, w, h, nil)
  local tw = 86
  for k, t in ipairs(BROWSE_TABS) do
    local bx = x + 8 + (k - 1) * (tw + 6)
    W.ledButton(bx, y + 7, tw, 22, t[2], I.browse == t[1], { selected = I.browse == t[1] and I.sel == "patch" })
    A.hit(bx, y + 7, tw, 22, { click = function(b)
      if b ~= 1 then return end
      I.browse, I.autoBrowse = t[1], false
      if t[1] ~= "song" then
        I.scrollTo = I.currentPreset()
        if not I.scrollTo then I.browseFirst = 1 end
      end
    end })
  end
  local lg = love.graphics
  lg.setFont(A.small); lg.setColor(A.COL.dim)
  lg.print(I.browse == "song" and "INSTRUMENTS  (L1/R1)" or "PRESETS", x + 8 + 3 * (tw + 6) + 4, y + 11)
  local top = y + 40
  local NV = floor((h - 46) / 24)
  if I.browse == "song" then drawSongList(top, NV, x + 8, w - 30)
  else drawPresetList(top, NV, I.browse, x + 8, w - 30) end
end

local NARROW = { bool = true, note = true, tab = true }   -- short values: one cell is enough
local function bigSpan(id)
  local k = P[id] and P[id].kind
  return (k and not NARROW[k]) and 2 or 1
end

local function sectionOf(id)
  if id == "rack" then return "rack" end
  if id == "envTab" then return "env" end
end

-- pages: { label, ids = { {id, col, row}, ... } }
function I.bigPages(it)
  local list = I.params(it)
  local pages = {}
  local page, col, row
  local section = "PRESET"
  -- the first page of a section shows a CRT on top (envelope: the envelope, else the oscillator / layer
  -- map CRT) and 2 rows of controls under it
  local function newPage(crt)
    page = { label = section, ids = {}, crt = crt,
      rows = (crt == "browser" and 1) or (crt and BIG_CRT_ROWS) or BIG_ROWS }
    pages[#pages + 1] = page
    col, row = 0, 0
  end
  section = "BROWSER"
  newPage("browser")      -- the preset browser (PATCH MEMORY) over the PRESET and LAYER controls
  for _, id in ipairs(list) do
    local s = sectionOf(id)
    if s then
      section = s == "rack" and I.slot:upper() or ("ENV " .. I.envTab:upper())
      newPage(s == "env" and "env" or "module")
    end
    local span = bigSpan(id)
    if col + span > BIG_COLS then col, row = 0, row + 1 end
    if row >= page.rows then
      if page.crt == "browser" then section = "ZONE"; newPage("module") else newPage() end
    end
    page.ids[#page.ids + 1] = { id, col, row }
    col = col + span
  end
  -- number the pages of one section: "RACK: OSC 1/2"
  local count = {}
  for _, p in ipairs(pages) do count[p.label] = (count[p.label] or 0) + 1 end
  local seen = {}
  for _, p in ipairs(pages) do
    if count[p.label] > 1 then
      seen[p.label] = (seen[p.label] or 0) + 1
      p.title = p.label .. " " .. seen[p.label] .. "/" .. count[p.label]
    else p.title = p.label end
  end
  return pages
end

local function bigPageOf(pages)
  for i, p in ipairs(pages) do
    for _, c in ipairs(p.ids) do if c[1] == I.sel then return i end end
  end
  return 1
end

-- The Brick's PAGE list covers the whole rack: BROWSER and ZONE, then every rack slot (OSC, FILTER, FX 1-6 with
-- the effect's name or "(empty)", LFO 1-6, MATRIX), then the envelope. A page of another slot opens that slot.
local function slotPageTitle(L, sl, title)
  local head, num = title:match("^(%S+)%s*(.*)$")          -- "FX1", "1/2"
  head = head:gsub("^(%a+)(%d)$", "%1 %2")
  local what = ""
  if sl:sub(1, 2) == "fx" then
    local f = L.afx and L.afx[slotNum(sl)]
    if f and f.type ~= "off" then what = Song.AFX_LABEL[f.type] else return "EFFECTS: + ADD" end
  elseif sl:sub(1, 3) == "lfo" then
    if not I.slotLoaded(L, sl) then return "LFO: + ADD" end
  elseif sl == "filter" then
    what = I.slotLoaded(L, sl) and (Song.FILTER_TYPE_LABEL[L.ftype] or "") or "OFF"
  end
  local t = head
  if what ~= "" then t = t .. " " .. what end
  if num ~= "" then t = t .. " " .. num end
  return t
end
function I.allPages()
  local L = cur()
  ensureMods(L)
  local here = I.bigPages(L)
  local out = {}
  for _, p in ipairs(here) do
    if p.label == "BROWSER" or p.label == "ZONE" then out[#out + 1] = { title = p.title, slot = I.slot, page = p } end
  end
  local saved = I.slot
  local function slotPages(sl)
    I.slot = sl
    local ps = sl == saved and here or I.bigPages(L)
    for _, p in ipairs(ps) do
      if p.label == sl:upper() then
        out[#out + 1] = { title = slotPageTitle(L, sl, p.title), slot = sl, page = p }
      end
    end
  end
  -- which FX / LFO slots get pages: the loaded ones (the last one carries the ADD button); none loaded = the
  -- ADD place; the open slot always
  local function kindPages(kind)
    local any = false
    for k = 1, 6 do
      local sl = kind .. k
      if I.slotLoaded(L, sl) or sl == saved then slotPages(sl); any = true end
    end
    if not any then local a = I.addSlot(L, kind); if a then slotPages(a) end end
  end
  slotPages("osc")
  slotPages("filter")
  I.slot = saved
  for _, p in ipairs(here) do
    if p.label:sub(1, 4) == "ENV " then out[#out + 1] = { title = p.title, slot = saved, page = p } end
  end
  kindPages("lfo")
  slotPages("matrix")
  kindPages("fx")
  I.slot = saved
  return out
end

function I.pages()
  local all = I.allPages()
  local labels, curI = {}, 1
  for i, e in ipairs(all) do
    labels[i] = e.title
    if e.slot == I.slot then
      for _, c in ipairs(e.page.ids) do if c[1] == I.sel then curI = i end end
    end
  end
  return labels, curI
end

function I.setPage(i)
  local all = I.allPages()
  local e = all[math.max(1, math.min(#all, i))]
  if not e then return end
  if e.slot ~= I.slot then
    I.slot = e.slot
    -- the slot's pages again (they depend on the open slot), the first one of this slot
    for _, x in ipairs(I.allPages()) do
      if x.slot == e.slot and x.title == e.title then e = x; break end
    end
  end
  -- the first control of the page; on a slot's first page the one after RACK (RACK itself would change the slot)
  local ids = e.page.ids
  local first = ids[1] and ids[1][1]
  if first == "rack" and ids[2] then
    first = ids[2][1]
    if first == "devPreset" and ids[3] then first = ids[3][1] end
  end
  if first then I.sel = first; I.followBrowse() end
end

-- a list / text control: label, then [<] LCD [>]; a click on the LCD opens its list (or steps it)
local function textCell(id, x, y, w, it)
  local lg = love.graphics
  local C = A.COL
  local p = P[id]
  local sel = I.sel == id
  lg.setFont(A.small)
  lg.setColor(sel and C.cursor or C.text)
  lg.print(p.short or id, x + 4, y)
  if p.kind == "open" then
    -- a push button (RECORD, EDIT, + ADD EFFECT ...): tap A
    W.ledButton(x + 4, y + 18, w - 8, 28, valueText(p, it), false, { selected = sel })
    A.hit(x + 4, y + 18, w - 8, 28, { click = function(b) if b == 1 then I.sel = id; p.open() end end })
    return
  end
  if sel then lg.setColor(C.cursor); lg.rectangle("line", x + 0.5, y + 15.5, w - 1, 33, 4, 4) end
  W.lcdStrip(x + 28, y + 18, w - 56, 28, valueText(p, it), false)
  stepButtons(id, x + 4, x + w - 26, y + 20, 24, false)
  A.hit(x + 28, y + 18, w - 56, 28, {
    click = function(b)
      if b ~= 1 then return end
      I.sel = id
      if p.kind == "enum" or p.kind == "action" then I.dropdown(p)
      elseif p.kind == "patch" then I.categoryMenu()
      elseif p.kind == "rack" then I.slotMenu(I.slot)
      elseif p.kind == "draw" then I.openDraw()
      elseif p.kind == "open" then p.open()
      else adjust("right") end
    end,
    wheel = function(dy) I.sel = id; adjust(dy > 0 and "right" or "left") end,
  })
end

local function prepare()
  I.help = SE.active() and (SE.rec and SE.REC_HELP or SE.HELP) or I.HELP_MAIN
  if I.auditionUntil and love.timer.getTime() > I.auditionUntil then
    I.auditionUntil = nil
    if not A.held.y then A.engine:previewOff() end
  end
  local it = cur()
  A.engine.watchL = it      -- the engine reports this layer's live modulation (knobs animate)
  I.frameN = I.frameN + 1
  local found = false
  for _, id in ipairs(I.params(it)) do if id == I.sel then found = true end end
  if not found then I.sel = "rack" end
  return it
end

-- the Brick's effect pages: the layer's effect chain on a CRT (FX 1-6 in series, the open one lit, its settings)
local function drawFxCRT(it, x, y, w, h)
  local L = ensureMods(it)
  local k = slotNum()
  local col = W.GREEN
  W.crt(x, y, w, h, "EFFECT CHAIN", col, function(cw, ch)
    local lg = love.graphics
    local rowH = math.floor((ch - 12) / Song.NUM_AFX)
    local shown = 0
    for j = 1, Song.NUM_AFX do
      local f = L.afx[j]
      if f.type ~= "off" or j == k then shown = shown + 1 end
      local yy = 6 + (shown - 1) * rowH
      if f.type == "off" and j ~= k then goto continue end      -- empty slots are not shown
      if j == k then
        lg.setColor(col[1], col[2], col[3], 0.18); lg.rectangle("fill", 4, yy - 1, cw - 8, rowH - 1, 2, 2)
      end
      local txt
      if f.type == "off" then txt = string.format("FX %d  + ADD EFFECT", j)
      else
        local d = I.DEVICE[f.type]
        txt = string.format("FX %d  %-12s MIX %3d", j, d and d[1]:upper() or f.type:upper(), f.mix)
        for q = 1, 4 do
          local nm = Song.AFX_PARAMS[f.type][q]
          if nm then txt = txt .. "  " .. nm:sub(1, 4) .. " " .. AFX.paramText(f, q) end
        end
      end
      W.crtText(txt, 10, yy + math.floor((rowH - 14) / 2), col, j == k and 1 or (f.type == "off" and 0.35 or 0.7))
      ::continue::
    end
    if shown == 0 then W.crtText("No effects yet: + ADD EFFECT (A)", 10, 8, col, 0.8) end
  end)
end

function I.drawBig()
  local lg = love.graphics
  local C = A.COL
  local it = prepare()
  local pages = I.bigPages(it)
  local pi = bigPageOf(pages)
  local page = pages[pi]
  -- the page is one rack device; its name plate: instrument, layer, module
  local ins = A.song.instruments[A.ins]
  local t = string.format("INS %02d %s   L%d/%d   %s", A.ins, (ins.name or ""):upper(), I.layer, Song.MAX_LAYERS,
    (Song.MODULE_LABEL and Song.MODULE_LABEL[it.osc]) or (it.osc or ""):upper())
  -- (the device of the open rack slot: its logo and colour)
  local dev, acc = I.deviceName(it, I.slot)
  W.panel(4, 2, A.W - 8, A.H - 4, { name = dev.name, sub = t }, acc, true)
  if SE.active() then
    SE.draw(10, BIG_TOP + 2, A.W - 20, A.H - BIG_TOP - 10)
    return
  end
  if I.pen then
    -- drawing a wave: the waveform CRT takes the whole page
    drawModuleCRT(it, 10, BIG_TOP + 2, A.W - 20, A.H - BIG_TOP - 10)
    return
  end
  local cw = (A.W - 16) / BIG_COLS
  local top, rowH = BIG_TOP, BIG_ROW_H
  if page.crt == "browser" then
    drawBrowserBig(10, BIG_TOP + 2, A.W - 20, BIG_BROWSER_H)
    top, rowH = BIG_TOP + BIG_BROWSER_H + 6, BIG_CRT_ROW_H
  elseif page.crt then
    if page.crt == "env" then drawEnvCRT(it, 10, BIG_TOP + 2, A.W - 20, BIG_CRT_H)
    elseif I.slot:sub(1, 2) == "fx" and page.label ~= "ZONE" then drawFxCRT(it, 10, BIG_TOP + 2, A.W - 20, BIG_CRT_H)
    else drawModuleCRT(it, 10, BIG_TOP + 2, A.W - 20, BIG_CRT_H) end
    top, rowH = BIG_TOP + BIG_CRT_H + 6, BIG_CRT_ROW_H
  end
  for _, c in ipairs(page.ids) do
    local id, col, row = c[1], c[2], c[3]
    local x, y = floor(8 + col * cw), top + row * rowH
    if P[id].kind then textCell(id, x + 2, y + (page.crt and 6 or 22), floor(cw * bigSpan(id)) - 4, it)
    elseif page.crt then knob(id, floor(x + cw / 2), y + 19, 11, it)
    else knob(id, floor(x + cw / 2), y + 32, 15, it) end
  end
  -- page dots: where this page is among all of them
  local n = #pages
  for i = 1, n do
    lg.setColor(i == pi and C.cursor or C.dim2)
    lg.circle("fill", A.W - 14 - (n - i) * 10, 11, i == pi and 3.5 or 2.5)
  end
end

-- the instrument screen draws in rack style (widgets: rack units, black knobs, plastic buttons)
for _, name in ipairs({ "draw", "drawBig" }) do
  local f = I[name]
  I[name] = function(...)
    W.rack = true
    -- dim text must stay readable on the coloured faceplates: light greys instead of dark purples
    local C = A.COL
    local d1, d2 = C.dim, C.dim2
    C.dim, C.dim2 = W.RACK_DIM, W.RACK_DIM2
    local ok, err = pcall(f, ...)
    C.dim, C.dim2 = d1, d2
    W.rack = false
    if not ok then error(err, 0) end
  end
end

-- an empty slot: the editor gives way to a + NEW INSTRUMENT panel (desktop: over the rack and the CRTs, the
-- PATCH MEMORY list stays; Brick layout: the whole room)
I.emptySel = 1
local function drawEmptyPanel(x, y, w, h, big)
  local lg = love.graphics
  local C = A.COL
  A.hit(x, y, w, h, { click = function() end, wheel = function(dy) I.stepIns(-dy) end })
  W.panel(x, y, w, h, string.format("SLOT %02d  -  EMPTY", A.ins))
  local n = #A.insSeq(false)
  local f = big and A.small or A.font
  lg.setFont(f)
  local ty = y + (big and 34 or 60)
  local lines = {
    n == 0 and "This song has no instruments yet." or string.format("The song has %d instrument%s; this slot comes after them.", n, n == 1 and "" or "s"),
    "Make a new instrument here: it joins the end of the list,",
    "and a new empty slot appears after it.",
  }
  for i, t in ipairs(lines) do
    lg.setColor(i == 1 and C.text or C.dim)
    lg.printf(t, x + 16, ty + (i - 1) * (big and 16 or 24), w - 32, "center")
  end
  local bw = big and floor((w - 44) / 2) or 300
  local bh = big and 40 or 56
  local by = ty + (big and 70 or 110)
  local bx1 = big and x + 16 or floor(x + w / 2 - bw - 12)
  local bx2 = bx1 + bw + 12 + (big and 0 or 12)
  for k, b in ipairs({ { bx1, "+ NEW INSTRUMENT" }, { bx2, "+ NEW FROM A PRESET" } }) do
    W.ledButton(b[1], by, bw, bh, b[2], false, { selected = I.emptySel == k })
    A.hit(b[1], by, bw, bh, { click = function(btn) if btn == 1 then I.emptySel = k; I.createIns(k == 2) end end })
  end
  lg.setFont(A.small); lg.setColor(C.dim)
  lg.printf(big and "A: make it   left/right: choose   L1/R1: instruments" or "A: make it   left/right: choose   L1/R1: the other instruments   Y: menu", x + 16, by + bh + (big and 14 or 24), w - 32, "center")
  if not big then W.watermark(x + w / 2 - 54, by + bh + 80, 54, 0.35) end
end

local pagesOf, setPageOf = I.pages, I.setPage
function I.pages()
  if I.emptySlot() and not SE.active() then return { "NEW INSTRUMENT" }, 1 end
  return pagesOf()
end
function I.setPage(i)
  if I.emptySlot() and not SE.active() then return end
  return setPageOf(i)
end

local drawFull, drawBrick = I.draw, I.drawBig
function I.draw(...)
  drawFull(...)
  if I.emptySlot() and not SE.active() then drawEmptyPanel(262, 76, A.W - 282, A.H - 136, false) end
end
function I.drawBig(...)
  if I.emptySlot() and not SE.active() then drawEmptyPanel(4, 2, A.W - 8, A.H - 4, true); return end
  drawBrick(...)
end

return I
