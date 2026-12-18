-- scr_instr.lua : instrument editor in the style of an 80s synthesizer front panel:
-- character LCD, knobs, envelope faders, LED buttons and two CRT monitors (envelope and waveform / key map).
-- Synth waves, single samples and SFZ / SF2 multi-samples.
local A = require("app")
local Song = require("song")
local W = require("widgets")
local Engine = require("engine")

local I = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp

I.sel = 8      -- starts on TYPE
I.layer = 1    -- layer being edited (1 = the instrument's own sound)

-- the layer being edited; create = true makes a missing layer real (call A.edit() first)
local function cur(create)
  return Song.getLayer(A.song.instruments[A.ins], I.layer, create == true)
end
I.cur = cur

-- The order is the D-pad order on the Brick (top to bottom, left to right on the panel).
-- curve > 1 gives finer control at the low end (times); bipolar knobs light up from the centre.
local PARAMS = {
  { key = "layer", label = "Layer", short = "LAYER", kind = "layer", zone = true },
  { key = "on", label = "Layer on", short = "LAYER ON", kind = "bool", zone = true },
  { key = "keyLo", label = "Lowest key", short = "KEY LO", kind = "note", lo = 0, hi = Song.MAX_NOTE, ctl = "knob", zone = true },
  { key = "keyHi", label = "Highest key", short = "KEY HI", kind = "note", lo = 0, hi = Song.MAX_NOTE, ctl = "knob", zone = true },
  { key = "velLo", label = "Lowest velocity", short = "VEL LO", lo = 0, hi = 127, step = 1, big = 16, ctl = "knob", zone = true },
  { key = "velHi", label = "Highest velocity", short = "VEL HI", lo = 0, hi = 127, step = 1, big = 16, ctl = "knob", zone = true },
  { key = "transpose", label = "Transpose", short = "TRANSP", lo = -48, hi = 48, step = 1, big = 12, ctl = "knob", bipolar = true, zone = true },
  { key = "wave", label = "Type", short = "TYPE", kind = "wave" },
  { key = "vol", label = "Volume", short = "VOLUME", lo = 0, hi = 64, step = 1, big = 8, ctl = "knob" },
  { key = "detune", label = "Detune (cents)", short = "DETUNE", lo = -100, hi = 100, step = 1, big = 10, ctl = "knob", bipolar = true },
  { key = "pan", label = "Pan", short = "PAN", lo = -32, hi = 32, step = 1, big = 8, ctl = "knob", bipolar = true },
  { key = "sweep", label = "Pitch sweep (semitones)", short = "SWEEP", lo = -48, hi = 48, step = 1, big = 12, ctl = "knob", bipolar = true },
  { key = "sweepMs", label = "Sweep time (ms)", short = "SW TIME", lo = 1, hi = 2000, step = 5, big = 50, ctl = "knob", curve = 2 },
  { key = "a", label = "Attack (ms)", short = "ATTACK", lo = 0, hi = 5000, step = 5, big = 50, ctl = "fader", curve = 2 },
  { key = "d", label = "Decay (ms)", short = "DECAY", lo = 0, hi = 5000, step = 10, big = 100, ctl = "fader", curve = 2 },
  { key = "s", label = "Sustain (%)", short = "SUSTAIN", lo = 0, hi = 100, step = 5, big = 20, ctl = "fader" },
  { key = "r", label = "Release (ms)", short = "RELEASE", lo = 0, hi = 5000, step = 10, big = 100, ctl = "fader", curve = 2 },
  { key = "sample", label = "Sample file", short = "SAMPLE", kind = "sample", only = "sample" },
  { key = "multi", label = "Multi-sample (SFZ/SF2)", short = "MULTI", kind = "multi", only = "multi" },
  { key = "preset", label = "SF2 preset", short = "PRESET", kind = "preset", only = "multi" },
  { key = "root", label = "Root note", short = "ROOT", kind = "note", only = "sample", ctl = "knob", lo = 0, hi = Song.MAX_NOTE },
  { key = "loop", label = "Force loop", short = "LOOP", kind = "bool", only = "smp" },
}
local BY_KEY = {}
for i, p in ipairs(PARAMS) do BY_KEY[p.key] = i end
local DEFAULTS = Song.newInstrument("square")
local WAVE_LABEL = { square = "SQR", pulse25 = "P25", pulse12 = "P12", saw = "SAW", tri = "TRI", sine = "SIN",
  noise = "NOI", sample = "SMP", multi = "MLT" }

local function relevant(p, it)
  if not p.only then return true end
  if p.only == "smp" then return it.wave == "sample" or it.wave == "multi" end
  return it.wave == p.only
end

local function baseName(f) return ((f:match("([^/]+)$") or f):gsub("%.%w+$", "")):sub(1, 16) end

-- single samples: top level of samples/ and folders that are not multi-sample folders
local function sampleList()
  return A.listFiles("samples", A.SAMPLE_EXT, 2, function(dir)
    for _, n in ipairs(love.filesystem.getDirectoryItems(dir)) do
      if n:lower():match("%.sfz$") or n:lower():match("%.sf2$") then return true end
    end
    return false
  end)
end

local function multiList() return A.listFiles("samples", A.MULTI_EXT, 2) end

local function presetName(it)
  if it.wave ~= "multi" or not it.multi then return "-" end
  if not it.multi:lower():match("%.sf2$") then return "(SFZ: no presets)" end
  local sf = A.sf2Info(it.multi)
  if not sf then return "?" end
  local pr = sf.presets[it.preset] or sf.presets[1]
  if not pr then return "?" end
  return string.format("%d/%d %s", it.preset, #sf.presets, pr.name)
end

function I.assignMulti(it, file)
  if it.wave ~= "multi" and it.wave ~= "sample" then
    -- neutral envelope: let the recording speak for itself
    it.a, it.d, it.s, it.r, it.sweep, it.vol = 0, 0, 100, 250, 0, 56
  end
  it.wave, it.multi, it.preset = "multi", file, 1
  it.name = baseName(file)
  A.forgetFile(file)
  local m = A.engine:getMulti(file, 1)
  if m then A.say(string.format("%s: %d regions loaded", it.name, #m.regions)) end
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
  A.say(string.format("Layer %d %s", I.layer, ly.on ~= false and "ON" or "off (turn it on with LAYER ON)"))
end
I.selectLayer = selectLayer

local function adjust(d, bigStep)
  local p = PARAMS[I.sel]
  local sgn = d == "right" and 1 or -1
  local big = bigStep or A.held.a
  if p.kind == "layer" then selectLayer(I.layer + sgn); return end
  A.edit()
  local it = cur(true)
  if I.layer > 1 then
    -- a layer has no name of its own: give name changes to a scratch field
    local real = it
    it = setmetatable({}, { __index = real, __newindex = function(_, k, v) if k ~= "name" then real[k] = v end end })
  end
  if p.kind == "wave" then
    local idx = 1
    for i, w in ipairs(Song.WAVES) do if w == it.wave then idx = i end end
    it.wave = Song.WAVES[(idx - 1 + sgn) % #Song.WAVES + 1]
    if it.wave == "sample" and it.sample then it.name = baseName(it.sample)
    elseif it.wave == "multi" and it.multi then it.name = baseName(it.multi)
    elseif it.wave ~= "sample" and it.wave ~= "multi" then
      local known = false
      for _, w in ipairs(Song.WAVES) do if it.name == w then known = true end end
      if known or it.name == "Empty" then it.name = it.wave end
    end
  elseif p.kind == "sample" then
    local list = sampleList()
    if #list == 0 then A.say("No samples. Copy .wav/.ogg/.flac files into dragonsynth/gamedata/samples"); return end
    local idx = 0
    for i, f in ipairs(list) do if f == it.sample then idx = i end end
    idx = (idx - 1 + sgn) % #list + 1
    it.sample, it.wave, it.name = list[idx], "sample", baseName(list[idx])
    if not A.engine:getSample(it.sample) then A.say("Could not load " .. it.sample) end
  elseif p.kind == "multi" then
    local list = multiList()
    if #list == 0 then A.say("No .sfz or .sf2 files in samples/ (use the SAMPLER screen or copy them there)"); return end
    local idx = 0
    for i, f in ipairs(list) do if f == it.multi then idx = i end end
    idx = (idx - 1 + sgn) % #list + 1
    I.assignMulti(it, list[idx])
  elseif p.kind == "preset" then
    if it.multi and it.multi:lower():match("%.sf2$") then
      local sf = A.sf2Info(it.multi)
      if sf and #sf.presets > 0 then
        it.preset = (it.preset - 1 + sgn * (big and 10 or 1)) % #sf.presets + 1
        local pr = sf.presets[it.preset]
        it.name = pr.name:sub(1, 16)
        local m = A.engine:getMulti(it.multi, it.preset)
        if m then A.say(string.format("%s: %d regions", pr.name, #m.regions)) end
      end
    end
  elseif p.kind == "note" then
    it[p.key] = clamp(it[p.key] + sgn * (big and 12 or 1), 0, Song.MAX_NOTE, 48)
  elseif p.kind == "bool" then
    it[p.key] = not (it[p.key] ~= false)
  else
    it[p.key] = clamp(it[p.key] + sgn * (big and p.big or p.step), p.lo, p.hi, it[p.key])
  end
  keepOrder(cur(), p.key)
end


------------------------------------------------------------------ continuous controls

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
  if cur()[p.key] ~= v then
    A.edit()
    local it = cur(true)
    it[p.key] = v
    keepOrder(it, p.key)
  end
end

local function fmt(p, v)
  local k = p.key
  if k == "a" or k == "d" or k == "r" or k == "sweepMs" then
    if v >= 1000 then return string.format("%.2fs", v / 1000) end
    return v .. "ms"
  elseif k == "s" then return v .. "%"
  elseif k == "pan" then return v == 0 and "C" or ((v < 0 and "L" or "R") .. math.abs(v))
  elseif k == "detune" then return (v > 0 and "+" or "") .. v .. "c"
  elseif k == "sweep" then return (v > 0 and "+" or "") .. v .. "st"
  elseif k == "root" or k == "keyLo" or k == "keyHi" then return Song.noteName(v)
  elseif k == "transpose" then return (v > 0 and "+" or "") .. v .. "st"
  end
  return tostring(v)
end

local function valueText(p, it)
  local v = it[p.key]
  if p.kind == "layer" then
    return string.format("%d/%d %s", I.layer, Song.MAX_LAYERS, it.on ~= false and "ON" or "OFF")
  elseif p.key == "on" then return v ~= false and "ON" or "OFF"
  elseif p.kind == "bool" then return v and "ON" or "OFF"
  elseif p.kind == "sample" or p.kind == "multi" then return v and baseName(v) or "(none)"
  elseif p.kind == "preset" then return presetName(it)
  elseif p.kind == "wave" then return v:upper() end
  return fmt(p, v)
end

------------------------------------------------------------------ input

function I.press(b)
  if b == "l1" then A.ins = (A.ins - 2) % Song.MAX_INS + 1
  elseif b == "r1" then A.ins = A.ins % Song.MAX_INS + 1
  elseif b == "l2" or b == "r2" then selectLayer(I.layer + (b == "l2" and -1 or 1))
  elseif b == "y" then A.engine:previewOn(A.ins, A.last.note)
  elseif b == "start" then A.toggleSong()
  elseif b == "a" then A.aUsed = false
  elseif b == "x" then
    A.insClip = Song.copyInstrument(A.song.instruments[A.ins])
    A.say("Instrument copied")
  elseif b == "b" then
    if A.insClip then
      A.edit()
      A.song.instruments[A.ins] = Song.copyInstrument(A.insClip)
      A.say("Instrument pasted")
    end
  end
end

function I.release(b)
  if b == "y" then A.engine:previewOff() end
end

-- up/down skip controls that do nothing for this instrument type
function I.dir(d)
  local it = cur()
  if d == "up" or d == "down" then
    local step = d == "up" and -1 or 1
    for _ = 1, #PARAMS do
      I.sel = (I.sel - 1 + step) % #PARAMS + 1
      if relevant(PARAMS[I.sel], it) then break end
    end
  else
    adjust(d); if A.held.a then A.aUsed = true end
  end
end

local layerClip = nil
local function instrMenu()
  A.openMenu(string.format("INSTRUMENT %02d  -  %s   (layer %d)", A.ins, A.song.instruments[A.ins].name, I.layer), {
    { label = "Copy instrument", fn = function() I.press("x") end },
    { label = "Paste instrument", fn = function() I.press("b") end },
    { label = "Layer on / off", fn = function() local s = I.sel; I.sel = BY_KEY.on; adjust("right"); I.sel = s end },
    { label = "Copy layer", fn = function()
      layerClip = {}
      for k, v in pairs(cur()) do if k ~= "layers" and k ~= "name" then layerClip[k] = v end end
      A.say("Layer " .. I.layer .. " copied") end },
    { label = "Paste layer", fn = function()
      if not layerClip then A.say("Copy a layer first"); return end
      A.edit()
      local it = cur(true)
      for k, v in pairs(layerClip) do it[k] = v end
      A.say("Pasted into layer " .. I.layer) end },
    { label = "Clear layer", fn = function()
      local ins = A.song.instruments[A.ins]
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
      A.edit(); A.song.instruments[A.ins] = Song.newInstrument("square", "Empty") end },
  })
end

-- holding the mouse on a preview area plays the instrument (like holding Y)
local function previewHit(x, y, w, h)
  A.hit(x, y, w, h, {
    click = function(b) if b == 1 then A.engine:previewOn(A.ins, A.last.note) end end,
    up = function() A.engine:previewOff() end,
  })
end

-- mouse for a knob (drag up/down) or fader (drag to position)
local grab = nil
local function controlHit(i, x, y, w, h, faderTop, faderH)
  local p = PARAMS[i]
  A.hit(x, y, w, h, {
    click = function(b, mx, my, double)
      I.sel = i
      local it = cur()
      if b == 2 or (b == 1 and double and not faderTop) then
        if DEFAULTS[p.key] ~= nil and it[p.key] ~= DEFAULTS[p.key] then
          A.edit(); it = cur(true); it[p.key] = DEFAULTS[p.key]; keepOrder(it, p.key)
        end
        grab = nil
        return
      end
      if b ~= 1 then return end
      grab = { y = my, f = fracOf(p, it[p.key]) }
      if faderTop then setFrac(p, 1 - (my - faderTop) / faderH) end
    end,
    drag = function(mx, my)
      if not grab then return end
      if faderTop then setFrac(p, 1 - (my - faderTop) / faderH)
      else setFrac(p, grab.f + (grab.y - my) / (A.shiftDown() and 600 or 150)) end
    end,
    up = function() grab = nil end,
    wheel = function(dy) I.sel = i; adjust(dy > 0 and "right" or "left", A.shiftDown()) end,
  })
end

-- "<" ">" hardware buttons beside an LCD strip
local function stepButtons(i, xl, xr, y, h, dim)
  local lg = love.graphics
  local C = A.COL
  for k = 1, 2 do
    local x = k == 1 and xl or xr
    W.stepButton(x, y, 22, h, k == 1 and -1 or 1, dim)
    A.hit(x, y, 22, h, {
      click = function(b) if b == 1 then I.sel = i; adjust(k == 1 and "left" or "right", A.shiftDown()) end end,
      repeatFn = function() adjust(k == 1 and "left" or "right", A.shiftDown()) end,
    })
  end
end

I.mouseHelp = "Mouse: drag knobs up/down (Shift: fine), drag faders   wheel: change   right/double-click: default   hold a CRT: preview"

I.help = {
  "Up/down: choose control   left/right: change (hold A = bigger)   L1/R1: instrument   L2/R2: layer   hold Y: preview",
  "16 layers: each has its own sound + key/velocity range   MENU/tap X(hold): layer copy, paste, split   X: copy instr   B: paste",
}

local function waveSample(wave, ph)
  if wave == "square" then return ph < 0.5 and 0.8 or -0.8
  elseif wave == "pulse25" then return ph < 0.25 and 0.8 or -0.8
  elseif wave == "pulse12" then return ph < 0.125 and 0.8 or -0.8
  elseif wave == "saw" then return 2 * ph - 1
  elseif wave == "tri" then return ph < 0.5 and (4 * ph - 1) or (3 - 4 * ph)
  elseif wave == "sine" then return math.sin(ph * math.pi * 2)
  end
  return (love.math.noise(ph * 40) * 2 - 1)
end

------------------------------------------------------------------ drawing

local function drawList()
  local lg = love.graphics
  local C = A.COL
  local s = A.song
  W.panel(14, 76, 236, A.H - 136, "PATCH MEMORY")
  W.watermark(36, 520, 130, 0.08)
  lg.setFont(A.font)
  -- 25 patches fit; the list scrolls with the selected one
  local NV = 25
  local first = max(1, min(A.ins - floor(NV / 2), Song.MAX_INS - NV + 1))
  for i = first, first + NV - 1 do
    local y = 100 + (i - first) * 24
    local cur = i == A.ins
    if cur then
      lg.setColor(C.cursor[1], C.cursor[2], C.cursor[3], 0.18); lg.rectangle("fill", 22, y - 2, 220, 22, 3, 3)
      lg.setColor(C.cursor); lg.rectangle("line", 22.5, y - 1.5, 219, 21, 3, 3)
    end
    local ins = s.instruments[i]
    -- patch LED
    lg.setColor(cur and { 1, 0.45, 0.15 } or { 0.25, 0.08, 0.04 }); lg.circle("fill", 32, y + 9, 3)
    lg.setColor(cur and C.cursor or (ins.name == "Empty" and C.dim2 or C.text))
    lg.print(string.format("%02d %s", i, ins.name), 42, y)
    lg.setFont(A.small); lg.setColor(C.dim)
    lg.print(WAVE_LABEL[ins.wave] or "", 214, y + 2)
    local nl = Song.layerCount(ins)
    if nl > 1 then lg.setColor(C.ins); lg.print("x" .. nl, 192, y + 2) end
    lg.setFont(A.font)
    A.hit(22, y - 2, 220, 22, {
      click = function(b) A.ins = i; if b == 2 then instrMenu() end end,
      wheel = function(dy) A.ins = clamp(A.ins - dy, 1, Song.MAX_INS, 1) end,
    })
  end
end

local function drawLCD(it)
  local p = PARAMS[I.sel]
  local ins = A.song.instruments[A.ins]
  local line1 = string.format("%02d %-10s L%-2d%3s", A.ins, ins.name:sub(1, 10):upper(), I.layer, (WAVE_LABEL[it.wave] or ""))
  local val = valueText(p, it)
  local name = p.short
  local line2 = name .. string.rep(" ", max(1, 20 - #name - #val)) .. val
  W.lcd(262, 76, 420, 74, { line1:sub(1, 20), line2:sub(1, 20) }, 20)
end

local function drawOsc(it)
  local lg = love.graphics
  W.panel(262, 158, 420, 176, "OSCILLATOR")
  -- wave select buttons
  for k, w in ipairs(Song.WAVES) do
    local x = 271 + (k - 1) * 45
    W.ledButton(x, 182, 42, 32, WAVE_LABEL[w], it.wave == w, { selected = I.sel == BY_KEY.wave and it.wave == w })
    A.hit(x, 182, 42, 32, {
      click = function(b)
        if b ~= 1 then return end
        I.sel = BY_KEY.wave
        local curIdx
        for i2, w2 in ipairs(Song.WAVES) do if w2 == it.wave then curIdx = i2 end end
        if curIdx ~= k then
          -- step through adjust() so names and sample loading behave like the D-pad
          local guard = 0
          while cur().wave ~= w and guard < #Song.WAVES do adjust("right"); guard = guard + 1 end
        end
      end,
      wheel = function(dy) I.sel = BY_KEY.wave; adjust(dy > 0 and "right" or "left") end,
    })
  end
  -- knobs
  local keys = { "vol", "detune", "pan", "sweep", "sweepMs" }
  for k, key in ipairs(keys) do
    local i = BY_KEY[key]
    local p = PARAMS[i]
    local cx, cy = 304 + (k - 1) * 84, 256
    W.knob(cx, cy, 19, fracOf(p, it[key]), {
      label = p.short, value = fmt(p, it[key]), selected = I.sel == i, bipolar = p.bipolar,
    })
    controlHit(i, cx - 38, cy - 32, 76, 92)
  end
  lg.setColor(1, 1, 1)
end

local function drawEnv(it)
  W.panel(262, 342, 420, 210, "ENVELOPE")
  for k, key in ipairs({ "a", "d", "s", "r" }) do
    local i = BY_KEY[key]
    local p = PARAMS[i]
    local cx = 314 + (k - 1) * 105
    local top, h = 394, 112
    W.fader(cx, top, h, fracOf(p, it[key]), { label = p.short, value = fmt(p, it[key]), selected = I.sel == i })
    controlHit(i, cx - 40, top - 28, 80, h + 52, top, h)
  end
end

local function drawSample(it)
  local lg = love.graphics
  local C = A.COL
  W.panel(262, 560, 420, 164, "SAMPLE")
  local isSmp, isMulti = it.wave == "sample", it.wave == "multi"
  -- file strip: the single sample or the multi-sample file, whichever the type uses
  local fi = isMulti and BY_KEY.multi or BY_KEY.sample
  local fp = PARAMS[fi]
  lg.setFont(A.small)
  lg.setColor(I.sel == fi and C.cursor or C.text); lg.print(isMulti and "MULTI" or "FILE", 274, 591)
  local ftxt = (isSmp or isMulti) and valueText(fp, it) or "(synth wave: no sample)"
  W.lcdStrip(360, 584, 264, 28, ftxt, not (isSmp or isMulti))
  stepButtons(fi, 334, 628, 586, 24, not (isSmp or isMulti))
  if isSmp or isMulti then A.hit(360, 584, 264, 28, {
    click = function() I.sel = fi end, wheel = function(dy) I.sel = fi; adjust(dy > 0 and "right" or "left") end }) end
  -- SF2 preset strip
  local pi = BY_KEY.preset
  lg.setColor(I.sel == pi and C.cursor or (isMulti and C.text or C.dim2)); lg.print("PRESET", 274, 627)
  W.lcdStrip(360, 620, 264, 28, isMulti and presetName(it) or "-", not isMulti)
  stepButtons(pi, 334, 628, 622, 24, not isMulti)
  -- root note knob and loop button
  local ri = BY_KEY.root
  local rp = PARAMS[ri]
  W.knob(318, 674, 14, fracOf(rp, it.root), { label = "ROOT", selected = I.sel == ri, dim = not isSmp })
  lg.setFont(A.small); lg.setColor(isSmp and C.ins or C.dim2); lg.print(Song.noteName(it.root), 346, 668)
  controlHit(ri, 290, 650, 90, 70)
  local li = BY_KEY.loop
  W.ledButton(420, 656, 70, 34, "LOOP", it.loop, { selected = I.sel == li, dim = not (isSmp or isMulti) })
  A.hit(420, 656, 70, 34, { click = function(b) if b == 1 then I.sel = li; adjust("right") end end })
  -- play button
  W.ledButton(510, 656, 112, 34, "HOLD: PREVIEW", A.engine.voices[Song.NUM_CH + 1].active, {})
  previewHit(510, 656, 112, 34)
end

-- envelope CRT: ADSR shape, labels, and a dot that follows the preview voice
local function drawEnvCRT(it)
  local col = W.AMBER
  W.crt(694, 300, 310, 200, "ENVELOPE", col, function(w, h)
    W.graticule(w, h, col, 8, 6)
    local hold = 300
    local total = max(1, it.a + it.d + hold + it.r)
    local px, top, bot = 10, 24, h - 22
    local ew = w - 2 * px
    local function X(t) return px + ew * t / total end
    local function Y(l) return bot - (bot - top) * l end
    local sus = it.s / 100
    local pts = { X(0), Y(0), X(it.a), Y(1), X(it.a + it.d), Y(sus), X(it.a + it.d + hold), Y(sus), X(total), Y(0) }
    W.glowLine(pts, col)
    -- stage markers
    local marks = { { "A", it.a / 2 }, { "D", it.a + it.d / 2 }, { "S", it.a + it.d + hold / 2 }, { "R", it.a + it.d + hold + it.r / 2 } }
    for _, m in ipairs(marks) do W.crtText(m[1], X(m[2]) - 3, bot + 4, col, 0.8) end
    W.crtText(string.format("A %s  D %s  S %d%%  R %s", fmt(PARAMS[BY_KEY.a], it.a), fmt(PARAMS[BY_KEY.d], it.d), it.s,
      fmt(PARAMS[BY_KEY.r], it.r)), 8, 4, col, 0.9)
    -- live dot on the preview voice
    local v = A.engine.voices[Song.NUM_CH + 1]
    if v.active and v.ins == it then
      local e = v.env or 0
      local t
      if v.stage == 1 then t = it.a * e
      elseif v.stage == 2 then t = it.a + it.d * (1 - e) / max(0.001, 1 - sus)
      elseif v.stage == 3 then t = it.a + it.d + hold * 0.5
      else t = it.a + it.d + hold + it.r * (1 - e / max(0.001, sus > 0 and sus or 1)) end
      W.glowDot(X(min(total, max(0, t))), Y(e), col)
    end
  end)
  previewHit(694, 300, 310, 200)
end

-- waveform CRT: live scope while sound plays, otherwise the wave shape, sample, or key map
local function drawWaveCRT(it)
  local lg = love.graphics
  local col = W.GREEN
  local zoneView = PARAMS[I.sel].zone
  local title = (zoneView and "LAYER MAP") or (it.wave == "multi" and "KEY MAP") or (it.wave == "sample" and "SAMPLE") or "WAVEFORM"
  W.crt(694, 508, 310, 216, title, col, function(w, h)
    W.graticule(w, h, col, 8, 6)
    local mid = h / 2
    local pv = A.engine.voices[Song.NUM_CH + 1]
    local live = (Engine.alive(pv) or A.engine.playing) and #A.L >= A.BUF
    if zoneView then
      -- every layer as a box: keys left to right, velocity bottom to top; the edited one glows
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
    elseif live then
      local pts = {}
      for k = 0, w - 1, 2 do
        local i = floor(k / w * (A.BUF - 1)) + 1
        pts[#pts + 1] = k; pts[#pts + 1] = mid - (A.L[i] + A.R[i]) * 0.5 * h * 0.8
      end
      W.glowLine(pts, col)
      W.crtText("LIVE", w - 40, 6, col, 0.5 + 0.5 * math.abs(math.sin(love.timer.getTime() * 4)))
    elseif it.wave == "multi" then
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
        -- keyboard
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
    else
      local pts = {}
      if it.wave == "sample" then
        local smp = A.engine:getSample(it.sample)
        if smp then
          for k = 0, w - 1 do
            local a = smp.data[floor(k / w * (smp.len - 1)) + 1] or 0
            pts[#pts + 1] = k; pts[#pts + 1] = mid - a * h * 0.42
          end
        end
      else
        for k = 0, w - 1, 2 do
          pts[#pts + 1] = k; pts[#pts + 1] = mid - waveSample(it.wave, (k / w * 2) % 1) * h * 0.36
        end
      end
      if #pts >= 4 then W.glowLine(pts, col) else W.crtText("NO SAMPLE LOADED", 8, mid - 8, col) end
      W.crtText(valueText(PARAMS[BY_KEY.wave], it), 8, 4, col, 0.9)
    end
  end)
  previewHit(694, 508, 310, 216)
end

-- LAYERS panel: 16 layer buttons and the zone knobs of the edited layer
local function drawLayers(it)
  local lg = love.graphics
  local C = A.COL
  local ins = A.song.instruments[A.ins]
  W.panel(694, 76, 310, 216, "LAYERS")
  for k = 1, Song.MAX_LAYERS do
    local col, row = (k - 1) % 8, floor((k - 1) / 8)
    local x, y = 704 + col * 37, 98 + row * 30
    local L = (k == 1 and ins) or (ins.layers and ins.layers[k])
    local on = L and L.on ~= false
    W.ledButton(x, y, 34, 26, tostring(k), on, { selected = k == I.layer, dim = not L })
    A.hit(x, y, 34, 26, {
      click = function(b, mx, my, double)
        if b == 1 then
          I.layer = k
          if I.sel == BY_KEY.layer then I.sel = BY_KEY.layer end
          if double then local s = I.sel; I.sel = BY_KEY.on; adjust("right"); I.sel = s end
        elseif b == 2 then I.layer = k; instrMenu() end
      end,
      wheel = function(dy) selectLayer(I.layer - dy) end,
    })
  end
  local zk = { "keyLo", "keyHi", "velLo", "velHi", "transpose" }
  for k, key in ipairs(zk) do
    local i = BY_KEY[key]
    local p = PARAMS[i]
    local cx, cy = 726 + (k - 1) * 56, 198
    W.knob(cx, cy, 14, fracOf(p, it[key]), { label = p.short, value = fmt(p, it[key]), selected = I.sel == i, bipolar = p.bipolar })
    controlHit(i, cx - 27, cy - 24, 54, 70)
  end
  local oi = BY_KEY.on
  W.ledButton(704, 252, 96, 30, "LAYER ON", it.on ~= false, { selected = I.sel == oi })
  A.hit(704, 252, 96, 30, { click = function(b) if b == 1 then I.sel = oi; adjust("right") end end })
  lg.setFont(A.small)
  lg.setColor(I.sel == BY_KEY.layer and C.cursor or C.dim)
  lg.print(string.format("EDITING LAYER %d   %d ON", I.layer, Song.layerCount(ins)), 812, 260)
  A.hit(812, 252, 184, 30, { click = function(b) if b == 1 then I.sel = BY_KEY.layer end end,
    wheel = function(dy) selectLayer(I.layer - dy) end })
end

function I.draw()
  local it = cur()
  if not relevant(PARAMS[I.sel], it) then I.sel = BY_KEY.wave end
  drawList()
  drawLayers(it)
  drawLCD(it)
  drawOsc(it)
  drawEnv(it)
  drawSample(it)
  drawEnvCRT(it)
  drawWaveCRT(it)
end

return I
