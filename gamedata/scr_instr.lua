-- scr_instr.lua : instrument editor (synth, sample, SFZ / SF2 multi-samples)
local A = require("app")
local Song = require("song")

local I = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp

I.sel = 1

local PARAMS = {
  { key = "wave", label = "Type", kind = "wave" },
  { key = "sample", label = "Sample file", kind = "sample", only = "sample" },
  { key = "root", label = "Root note", kind = "note", only = "sample" },
  { key = "multi", label = "Multi-sample (SFZ/SF2)", kind = "multi", only = "multi" },
  { key = "preset", label = "SF2 preset", kind = "preset", only = "multi" },
  { key = "loop", label = "Force loop", kind = "bool", only = "smp" },
  { key = "vol", label = "Volume", lo = 0, hi = 64, step = 1, big = 8 },
  { key = "a", label = "Attack (ms)", lo = 0, hi = 5000, step = 5, big = 50 },
  { key = "d", label = "Decay (ms)", lo = 0, hi = 5000, step = 10, big = 100 },
  { key = "s", label = "Sustain (%)", lo = 0, hi = 100, step = 5, big = 20 },
  { key = "r", label = "Release (ms)", lo = 0, hi = 5000, step = 10, big = 100 },
  { key = "sweep", label = "Pitch sweep (semitones)", lo = -48, hi = 48, step = 1, big = 12 },
  { key = "sweepMs", label = "Sweep time (ms)", lo = 1, hi = 2000, step = 5, big = 50 },
  { key = "detune", label = "Detune (cents)", lo = -100, hi = 100, step = 1, big = 10 },
  { key = "pan", label = "Pan", lo = -32, hi = 32, step = 1, big = 8 },
}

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

local function adjust(d)
  local it = A.song.instruments[A.ins]
  local p = PARAMS[I.sel]
  local sgn = d == "right" and 1 or -1
  local big = A.held.a
  A.edit()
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
    it.root = clamp(it.root + sgn * (big and 12 or 1), 0, Song.MAX_NOTE, 48)
  elseif p.kind == "bool" then
    it[p.key] = not it[p.key]
  else
    it[p.key] = clamp(it[p.key] + sgn * (big and p.big or p.step), p.lo, p.hi, it[p.key])
  end
end

function I.press(b)
  if b == "l1" or b == "l2" then A.ins = (A.ins - 2) % Song.MAX_INS + 1
  elseif b == "r1" or b == "r2" then A.ins = A.ins % Song.MAX_INS + 1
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

function I.dir(d)
  if d == "up" then I.sel = (I.sel - 2) % #PARAMS + 1
  elseif d == "down" then I.sel = I.sel % #PARAMS + 1
  else adjust(d); if A.held.a then A.aUsed = true end end
end

I.help = {
  "Up/down: choose   left/right: change (hold A = bigger steps)   L1/R1, L2/R2: instrument   hold Y: preview",
  "Types: synth waves, sample (one file), multi (SFZ or SF2 from samples/)   X: copy instrument   B: paste",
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

function I.draw()
  local lg = love.graphics
  local C = A.COL
  local s = A.song
  local it = s.instruments[A.ins]
  A.box(20, 76, 230, A.H - 136, "INSTRUMENTS", false)
  lg.setFont(A.font)
  for i = 1, Song.MAX_INS do
    local y = 104 + (i - 1) * 24
    if i == A.ins then lg.setColor(C.cursor); lg.rectangle("fill", 26, y - 2, 218, 22) end
    local w = s.instruments[i].wave
    lg.setColor(i == A.ins and C.dark or (s.instruments[i].name == "Empty" and C.dim or C.text))
    lg.print(string.format("%02d %s", i, s.instruments[i].name), 34, y)
    if i ~= A.ins and (w == "multi" or w == "sample") then
      lg.setColor(C.ins); lg.circle("fill", 236, y + 8, 3)
    end
  end

  A.box(262, 76, 420, A.H - 136, string.format("INSTRUMENT %02d  -  %s", A.ins, it.name), true)
  for i, p in ipairs(PARAMS) do
    local y = 104 + (i - 1) * 32
    if i == I.sel then lg.setColor(C.cursor); lg.rectangle("fill", 270, y - 5, 404, 28) end
    local on = relevant(p, it)
    lg.setColor(i == I.sel and C.dark or (on and C.text or C.dim2))
    lg.print(p.label, 282, y)
    local v = it[p.key]
    if p.kind == "bool" then v = v and "ON" or "OFF"
    elseif p.kind == "sample" then v = v and baseName(v) or "(none)"
    elseif p.kind == "multi" then v = v and baseName(v) or "(none)"
    elseif p.kind == "preset" then v = presetName(it)
    elseif p.kind == "note" then v = Song.noteName(v)
    elseif p.kind == "wave" then v = v:upper() end
    lg.print(tostring(v), 500, y)
  end

  -- envelope
  A.box(694, 76, 310, 230, "ENVELOPE", false)
  local ex, ey, ew, eh = 708, 106, 282, 186
  local hold = 300
  local total = it.a + it.d + hold + it.r
  local function X(t) return ex + ew * t / total end
  local sus = it.s / 100
  lg.setColor(C.dim2); lg.rectangle("line", ex, ey, ew, eh)
  lg.setColor(C.accent); lg.setLineWidth(2)
  lg.line(X(0), ey + eh, X(it.a), ey, X(it.a + it.d), ey + eh * (1 - sus), X(it.a + it.d + hold), ey + eh * (1 - sus), X(total), ey + eh)
  lg.setLineWidth(1)

  -- waveform / key map
  local title = (it.wave == "multi" and "KEY MAP") or (it.wave == "sample" and "SAMPLE") or "WAVEFORM"
  A.box(694, 318, 310, A.H - 378, title, false)
  local wx, wy, ww, wh = 708, 348, 282, A.H - 420
  if it.wave == "multi" then
    local m = it.multi and A.engine:getMulti(it.multi, it.preset)
    lg.setFont(A.small)
    if m then
      -- keyboard strip: 128 keys, regions drawn as bars by velocity layer
      local kx = function(k) return wx + ww * k / 128 end
      lg.setColor(C.dim2); lg.rectangle("fill", wx, wy + wh - 30, ww, 24)
      for k = 0, 127 do
        if ({ [1] = 1, [3] = 1, [6] = 1, [8] = 1, [10] = 1 })[k % 12] then
          lg.setColor(C.dark); lg.rectangle("fill", kx(k), wy + wh - 30, ww / 128, 14)
        end
      end
      local area = wh - 60
      for _, r in ipairs(m.regions) do
        local y1 = wy + area * (1 - r.hivel / 127)
        local y2 = wy + area * (1 - r.lovel / 127)
        lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.55)
        lg.rectangle("fill", kx(r.lo), y1, max(1, kx(r.hi + 1) - kx(r.lo) - 1), max(2, y2 - y1 - 1))
        lg.setColor(C.cursor)
        lg.rectangle("fill", kx(r.root + 12), y1, 2, max(2, y2 - y1 - 1))
      end
      lg.setColor(C.text)
      lg.print(string.format("%d regions   (key across, velocity up)", #m.regions), wx, wy + wh - 4)
    else
      lg.setColor(C.dim); lg.print("Choose an .sfz or .sf2 file", wx + 10, wy + 10)
    end
  else
    local mid = wy + wh / 2
    lg.setColor(C.dim2); lg.line(wx, mid, wx + ww, mid)
    lg.setColor(C.ins)
    local line = {}
    if it.wave == "sample" then
      local smp = A.engine:getSample(it.sample)
      if smp then
        for k = 0, ww - 1 do
          local a = smp.data[floor(k / ww * (smp.len - 1)) + 1] or 0
          line[#line + 1] = wx + k; line[#line + 1] = mid - a * wh * 0.45
        end
      end
    else
      for k = 0, ww - 1 do
        line[#line + 1] = wx + k; line[#line + 1] = mid - waveSample(it.wave, (k / ww * 2) % 1) * wh * 0.4
      end
    end
    if #line >= 4 then lg.line(line) else
      lg.setFont(A.small); lg.setColor(C.dim); lg.print("no sample loaded", wx + 10, mid - 8)
    end
  end
end

return I
