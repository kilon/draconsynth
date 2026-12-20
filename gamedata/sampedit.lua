-- sampedit.lua : the sample editor and the recorder on a CRT (instrument screen, SAMPLE and GRANULAR modules)
--
-- SE.open(ins, layer)    edit the layer's sample (single file) or one take/region of its multi-sample
-- SE.openRec(ins, layer, mode)   record: mode "single" (a new sample for the layer) or "multi" (add a take)
-- While SE.active() the instrument screen hands its pad input, drawing and MENU to this module.
--
-- Editor pad: left/right move the marker (hold A: one sample), up/down zoom, tap A: next marker
-- (SEL START, SEL END, LOOP START, LOOP END), L1/R1: previous/next take (multi) or scroll, L2/R2: marker to the
-- previous/next zero crossing, Y: process menu, X: hear the instrument, A+B: reset the marker, B: done.
-- Recorder pad: A start/stop, left/right source (MIC / RESAMPLE), up/down the take's note, X hear, B cancel.
--
-- Files: edits never touch the original file: the first change of a sample that is not in samples/recorded/
-- or samples/edited/ writes samples/edited/<name>.wav and points the layer to it. A multi-sample (SFZ/SF2) is
-- copied to samples/edited/<name>.sfz + one WAV per region when the editor opens it.

local A = require("app")
local Song = require("song")
local W = require("widgets")
local Wav = require("wav")

local SE = {}
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local ffi = A.ffi

SE.on = false            -- the editor is open
SE.rec = nil             -- the recorder is open (table)
SE.MARKS = { "s", "e", "ls", "le" }
SE.MARK_LABEL = { s = "SEL START", e = "SEL END", ls = "LOOP START", le = "LOOP END" }
SE.UNDO_MAX = 6
SE.MAX_S = 20            -- seconds per recording (the same limit as loaded samples)

SE.HELP = {
  "SAMPLE EDITOR   left/right: move marker (hold A: fine)   up/down: zoom   A: next marker   Y: process   B: done",
  "L1/R1: previous/next take (multi) or scroll   L2/R2: marker to a zero crossing   X: hear the instrument",
  "A+B: reset the marker   MENU: process menu   (mouse: click/drag a marker, wheel = zoom, right-click = menu)",
}
SE.REC_HELP = {
  "RECORDER   A: start / stop   left/right: source MIC or RESAMPLE (records DraconSynth)   up/down: the take's note",
  "X: play the instrument (heard in RESAMPLE)   START: play the song   B: cancel",
}

------------------------------------------------------------------ buffers (1-based floats, data[len+1] = data[len])

local function newBuf(n, rate)
  n = max(2, floor(n))
  local d
  if ffi then d = ffi.new("float[?]", n + 2)
  else d = {}; for i = 1, n + 1 do d[i] = 0 end end
  return { data = d, len = n, rate = rate }
end
local function seal(b) b.data[b.len + 1] = b.data[b.len]; return b end
local function copyRange(b, i, j)
  local n = j - i + 1
  local c = newBuf(n, b.rate)
  local s, d = b.data, c.data
  for k = 1, n do d[k] = s[i + k - 1] end
  return seal(c)
end
SE.newBuf, SE.seal, SE.copyRange = newBuf, seal, copyRange

------------------------------------------------------------------ files

local function stem(path) return ((path:match("([^/]+)$") or path):gsub("%.%w+$", "")) end
local function editable(file) return file and (file:match("^recorded/") or file:match("^edited/")) and true or false end
SE.editable = editable

-- a free "samples/" name: base .. ext, base_2 .. ext, ...
local function freeName(base, ext)
  local name = base .. ext
  local k = 2
  while A.exists("samples/" .. name) do name = base .. "_" .. k .. ext; k = k + 1 end
  return name
end

local function mkdirFor(rel)
  local dir = rel:match("^(.*)/[^/]*$")
  if dir then A.mkdirs(dir) end
end

function SE.writeWav(rel, b)
  mkdirFor(rel)
  return A.writeFile(rel, Wav.encodeMono(b.data, b.len, b.rate))
end

local function relPath(fromDir, path)
  local a, b = {}, {}
  for s in fromDir:gmatch("[^/]+") do a[#a + 1] = s end
  for s in path:gmatch("[^/]+") do b[#b + 1] = s end
  local k = 1
  while k <= #a and k < #b and a[k] == b[k] do k = k + 1 end
  local out = {}
  for _ = k, #a do out[#out + 1] = ".." end
  for i = k, #b do out[#out + 1] = b[i] end
  return table.concat(out, "/")
end
SE.relPath = relPath

-- SFZ text for regions { file ("samples/..."), lo, hi, lovel, hivel, root (app note), tune, gain, pan, loop, ls, le }
function SE.sfzText(rel, regions)
  local dir = rel:match("^(.*)/[^/]*$") or ""
  local t = { "// DraconSynth multi-sample (recorded / edited in the sample editor)", "" }
  for _, r in ipairs(regions) do
    local line = string.format("<region> sample=%s lokey=%d hikey=%d pitch_keycenter=%d lovel=%d hivel=%d",
      relPath(dir, r.file), r.lo or 0, r.hi or 127, (r.root or 48) + 12, r.lovel or 0, r.hivel or 127)
    if (r.tune or 0) ~= 0 then line = line .. " tune=" .. floor(r.tune + 0.5) end
    if (r.gain or 1) ~= 1 and (r.gain or 1) > 0 then line = line .. string.format(" volume=%.2f", 20 * math.log10(r.gain)) end
    if (r.pan or 0) ~= 0 then line = line .. " pan=" .. floor(r.pan * 200 + 0.5) end
    if r.loop and r.ls and r.le then
      line = line .. string.format(" loop_mode=loop_continuous loop_start=%d loop_end=%d", r.ls - 1, r.le - 1)
    else
      line = line .. " loop_mode=no_loop"
    end
    t[#t + 1] = line
  end
  return table.concat(t, "\n") .. "\n"
end

-- key zones from the roots: each take plays up to half way to its neighbours
function SE.zoneTakes(regions)
  table.sort(regions, function(a, b) return a.root < b.root end)
  for k, r in ipairs(regions) do
    local m = r.root + 12
    r.lo = k == 1 and 0 or (regions[k - 1].hi + 1)
    r.hi = k == #regions and 127 or floor((m + regions[k + 1].root + 12) / 2)
    r.lovel, r.hivel = 0, 127
  end
end

------------------------------------------------------------------ target

function SE.layer() return Song.getLayer(A.song.instruments[SE.ins], SE.lay) end

local function multiOf(L) return L.multi and A.engine:getMulti(L.multi, L.preset) end
function SE.region()
  if SE.kind ~= "multi" then return nil end
  local m = multiOf(SE.layer())
  return m and m.regions[SE.ri], m
end

local function loadTarget()
  local L = SE.layer()
  if SE.kind == "multi" then
    local r = SE.region()
    SE.buf = r and r.smp or nil
    if r then SE.loopOn = r.loop and true or false; SE.m.ls, SE.m.le = r.ls or 1, r.le or r.smp.len end
  else
    SE.file = L.sample
    SE.buf = L.sample and A.engine:getSample(L.sample) or nil
    if SE.buf then
      SE.loopOn = L.loop and true or false
      SE.m.ls, SE.m.le = L.loopStart or 1, min(L.loopEnd or SE.buf.len, SE.buf.len)
    end
  end
  local b = SE.buf
  if b then
    SE.m.s, SE.m.e = 1, b.len
    SE.va, SE.vb = 1, b.len
    SE.clampMarks()
  end
  SE.pk = nil
end

-- copy a multi-sample that is not ours into samples/edited/ (an SFZ + one WAV per sample), so it can be edited
function SE.makeEditableMulti(L)
  local m = multiOf(L)
  if not m then return false end
  local isSf2 = L.multi:lower():match("%.sf2$")
  local base = "edited/" .. stem(L.multi) .. (isSf2 and ("_p" .. (L.preset or 1)) or "")
  local sfz = freeName(base, ".sfz")
  local dir = "samples/" .. sfz:gsub("%.sfz$", "")
  A.mkdirs(dir)
  A.audioCushion()
  local done, regs = {}, {}
  for k, r in ipairs(m.regions) do
    local f = done[r.smp]
    if not f then
      f = dir .. "/r" .. k .. ".wav"
      SE.writeWav(f, r.smp)
      done[r.smp] = f
    end
    regs[k] = { file = f, lo = r.lo, hi = r.hi, lovel = r.lovel, hivel = r.hivel, root = r.root, tune = r.tune,
      gain = r.gain, pan = r.pan, loop = r.loop, ls = r.ls, le = r.le }
  end
  A.writeFile("samples/" .. sfz, SE.sfzText("samples/" .. sfz, regs))
  L.multi, L.preset = sfz, 1
  A.forgetFile(sfz)
  A.say("Made an editable copy: samples/" .. sfz)
  return true
end

function SE.saveSfz()
  if SE.kind ~= "multi" or not SE.sfzDirty then return end
  SE.sfzDirty = false
  local L = SE.layer()
  local m = multiOf(L)
  if not m then return end
  A.writeFile("samples/" .. L.multi, SE.sfzText("samples/" .. L.multi, m.regions))
end

function SE.active() return SE.on or SE.rec ~= nil end

function SE.open(ins, lay)
  SE.ins, SE.lay = ins or A.ins, lay or 1
  local L = SE.layer()
  if L.osc ~= "sample" and L.osc ~= "gran" then A.say("The sample editor is for SAMPLE and GRANULAR layers"); return false end
  A.edit()
  SE.kind = (L.osc == "sample" and L.wave == "multi") and "multi" or "sample"
  if SE.kind == "multi" then
    if not L.multi then A.say("No multi-sample loaded: record a take (MENU) or pick an SFZ/SF2 first"); return false end
    local own = L.multi:lower():match("%.sfz$") and editable(L.multi)
    if not own and not SE.makeEditableMulti(L) then A.say("Cannot read " .. L.multi); return false end
    local m = multiOf(L)
    if not m or #m.regions == 0 then A.say("The multi-sample has no regions"); return false end
    -- the take nearest C-3 (or the last played note)
    local key = (A.last and A.last.note or 36) + 12
    local best, bd = 1, 1e9
    for k, r in ipairs(m.regions) do
      local d = abs(r.root + 12 - key)
      if d < bd then best, bd = k, d end
    end
    SE.ri = best
  else
    if not L.sample then A.say("No sample loaded: record one (A on RECORD) or pick a file first"); return false end
    if not A.engine:getSample(L.sample) then A.say("Cannot read " .. L.sample); return false end
  end
  SE.m = { s = 1, e = 2, ls = 1, le = 2 }
  SE.mk = "s"
  SE.undo = {}
  SE.on = true
  loadTarget()
  if not SE.buf then SE.on = false; return false end
  A.say(SE.HELP[1])
  return true
end

function SE.close()
  SE.saveSfz()
  SE.on = false
  SE.buf, SE.pk, SE.ov = nil, nil, nil
  A.say("Sample editor closed")
end

------------------------------------------------------------------ markers and view

function SE.clampMarks()
  local b, m = SE.buf, SE.m
  if not b then return end
  for _, k in ipairs(SE.MARKS) do m[k] = max(1, min(b.len, floor(m[k] or 1))) end
  if m.s > m.e then m.s, m.e = m.e, m.s end
  if m.ls >= m.le then
    if m.le < b.len then m.le = m.ls + 1 else m.ls = max(1, m.le - 1) end
  end
end

function SE.selRange()
  local m = SE.m
  return min(m.s, m.e), max(m.s, m.e)
end

function SE.viewClamp()
  local b = SE.buf
  local span = max(16, SE.vb - SE.va + 1)
  span = min(span, b.len)
  if SE.va < 1 then SE.va = 1 end
  if SE.va + span - 1 > b.len then SE.va = b.len - span + 1 end
  SE.vb = SE.va + span - 1
end

-- keep the active marker on the screen
local function follow()
  local p = SE.m[SE.mk]
  local span = SE.vb - SE.va + 1
  if p < SE.va then SE.va = p - floor(span / 8)
  elseif p > SE.vb then SE.va = p - span + 1 + floor(span / 8) end
  SE.viewClamp()
end

function SE.zoom(f, at)
  local b = SE.buf
  at = at or SE.m[SE.mk]
  local span = SE.vb - SE.va + 1
  local ns = max(32, min(b.len, floor(span * f)))
  local rel = (at - SE.va) / max(1, span)
  SE.va = floor(at - rel * ns)
  SE.vb = SE.va + ns - 1
  SE.viewClamp()
end

function SE.applyLoop()
  local m = SE.m
  if SE.kind == "multi" then
    local r = SE.region()
    if not r then return end
    r.ls, r.le, r.loop = m.ls, m.le, SE.loopOn and m.le > m.ls + 1
    SE.sfzDirty = true
  else
    local L = SE.layer()
    L.loop, L.loopStart, L.loopEnd = SE.loopOn, m.ls, m.le
  end
  A.editCount = A.editCount + 1; A.dirty = true
end

function SE.moveMark(k, pos)
  local m, b = SE.m, SE.buf
  pos = max(1, min(b.len, floor(pos)))
  if k == "ls" then pos = min(pos, m.le - 1) elseif k == "le" then pos = max(pos, m.ls + 1) end
  pos = max(1, min(b.len, pos))
  if m[k] == pos then return end
  m[k] = pos
  if k == "ls" or k == "le" then SE.applyLoop() end
end

local function zeroCross(d, i, dir, len)
  local j = i
  for _ = 1, 20000 do
    j = j + dir
    if j < 1 or j >= len then return i end
    if (d[j] <= 0 and d[j + 1] > 0) or (d[j] >= 0 and d[j + 1] < 0) then return j end
  end
  return i
end
SE.zeroCross = zeroCross

------------------------------------------------------------------ writing a changed buffer back

function SE.setBuf(nb, noUndo)
  seal(nb)
  SE.buf = nb
  if SE.kind == "multi" then
    local r = SE.region()
    r.smp = nb
    SE.writeWav(r.file, nb)
    SE.sfzDirty = true
  else
    local L = SE.layer()
    if not editable(SE.file) then
      -- the first change: a copy in samples/edited/, the original stays as it is
      SE.file = freeName("edited/" .. stem(SE.file), ".wav")
      L.sample = SE.file
    end
    SE.writeWav("samples/" .. SE.file, nb)
    A.engine.sampleCache[SE.file] = nb
  end
  SE.clampMarks()
  SE.viewClamp()
  SE.applyLoop()
  SE.saveSfz()
  SE.pk, SE.ov = nil, nil
end

local function snapshot()
  local u = SE.undo
  u[#u + 1] = { buf = SE.buf, m = { s = SE.m.s, e = SE.m.e, ls = SE.m.ls, le = SE.m.le }, loopOn = SE.loopOn,
    va = SE.va, vb = SE.vb }
  if #u > SE.UNDO_MAX then table.remove(u, 1) end
end

function SE.undoLast()
  local u = table.remove(SE.undo)
  if not u then A.say("Nothing to undo in the sample editor"); return end
  A.audioCushion()
  SE.m, SE.loopOn = u.m, u.loopOn
  SE.setBuf(u.buf)
  SE.va, SE.vb = u.va, u.vb
  SE.viewClamp()
  A.say("Undone (" .. #SE.undo .. " more)")
end

-- run fn(copy, s, e) -> new buffer (or the copy changed in place) on the selection
function SE.process(name, fn)
  if not SE.buf then return end
  A.audioCushion()
  snapshot()
  local s, e = SE.selRange()
  local b = SE.buf
  local c = newBuf(b.len, b.rate)
  for i = 1, b.len do c.data[i] = b.data[i] end
  local nb = fn(c, s, e) or c
  SE.setBuf(nb)
  A.say(name .. " done   (Y: undo is in the menu)")
end

------------------------------------------------------------------ processing

local P = {}
SE.P = P

function P.normalize(b, s, e)
  local d, pk = b.data, 0
  for i = s, e do pk = max(pk, abs(d[i])) end
  if pk > 0 then local g = 0.98 / pk; for i = s, e do d[i] = d[i] * g end end
end
function P.gain(db) return function(b, s, e)
  local d, g = b.data, 10 ^ (db / 20)
  for i = s, e do d[i] = max(-1, min(1, d[i] * g)) end
end end
function P.fadeIn(b, s, e)
  local d, n = b.data, max(1, e - s)
  for i = s, e do d[i] = d[i] * (i - s) / n end
end
function P.fadeOut(b, s, e)
  local d, n = b.data, max(1, e - s)
  for i = s, e do d[i] = d[i] * (e - i) / n end
end
function P.reverse(b, s, e)
  local d = b.data
  local i, j = s, e
  while i < j do d[i], d[j] = d[j], d[i]; i, j = i + 1, j - 1 end
end
function P.invert(b, s, e) local d = b.data; for i = s, e do d[i] = -d[i] end end
function P.silence(b, s, e) local d = b.data; for i = s, e do d[i] = 0 end end
function P.dc(b, s, e)
  local d, sum = b.data, 0
  for i = s, e do sum = sum + d[i] end
  local off = sum / (e - s + 1)
  for i = s, e do d[i] = d[i] - off end
end
function P.smooth(b, s, e)
  local d, y = b.data, b.data[s]
  for i = s, e do y = y + 0.35 * (d[i] - y); d[i] = y end
end
function P.crush(b, s, e)
  local d = b.data
  for i = s, e do d[i] = floor(d[i] * 32 + 0.5) / 32 end
end
function P.crop(b, s, e)
  local m = SE.m
  local nb = copyRange(b, s, e)
  for _, k in ipairs(SE.MARKS) do m[k] = m[k] - (s - 1) end
  m.s, m.e = 1, nb.len
  SE.va, SE.vb = 1, nb.len
  return nb
end
function P.delete(b, s, e)
  local n = b.len - (e - s + 1)
  if n < 2 then A.say("Cannot delete the whole sample"); return b end
  local nb = newBuf(n, b.rate)
  local d, o = b.data, nb.data
  for i = 1, s - 1 do o[i] = d[i] end
  for i = e + 1, b.len do o[i - (e - s + 1)] = d[i] end
  local m = SE.m
  for _, k in ipairs({ "ls", "le" }) do if m[k] > e then m[k] = m[k] - (e - s + 1) elseif m[k] > s then m[k] = s end end
  m.s, m.e = s, s
  return nb
end
function P.trimSilence(b)
  local d, th = b.data, 0.004
  local a, z = 1, b.len
  while a < z and abs(d[a]) < th do a = a + 1 end
  while z > a and abs(d[z]) < th do z = z - 1 end
  if a == 1 and z == b.len then return b end
  return P.crop(b, a, z)
end
function P.copy(b, s, e) SE.clip = copyRange(b, s, e); A.say("Copied " .. (e - s + 1) .. " samples"); return b end
function P.paste(b)
  local c = SE.clip
  if not c then A.say("Nothing copied yet (process menu: Copy)"); return b end
  local at = SE.m.s
  local n = min(b.len + c.len, b.rate * SE.MAX_S)
  local nb = newBuf(n, b.rate)
  local d, o = b.data, nb.data
  for i = 1, n do
    if i < at then o[i] = d[i]
    elseif i < at + c.len then o[i] = c.data[i - at + 1]
    else o[i] = d[i - c.len] or 0 end
  end
  SE.m.e = min(n, at + c.len - 1)
  return nb
end
function P.speed(f) return function(b)
  local n = max(2, min(floor(b.len / f), b.rate * SE.MAX_S))
  local nb = newBuf(n, b.rate)
  local d, o = b.data, nb.data
  for i = 1, n do
    local p = 1 + (i - 1) * f
    local ip = floor(p)
    if ip >= b.len then o[i] = d[b.len] else o[i] = d[ip] + (d[ip + 1] - d[ip]) * (p - ip) end
  end
  for _, k in ipairs(SE.MARKS) do SE.m[k] = floor((SE.m[k] - 1) / f) + 1 end
  SE.va, SE.vb = 1, n
  return nb
end end

-- loop helpers (they move markers, the audio stays the same except for the crossfade)
function SE.autoLoop()
  local b = SE.buf
  local d = b.data
  local s, e = SE.selRange()
  if e - s < 256 then s, e = floor(b.len * 0.25), b.len - 1 end
  local function up(i) return d[i] <= 0 and d[i + 1] > 0 end
  local le = min(e, b.len - 1)
  while le > s and not up(le) do le = le - 1 end
  if le <= s + 64 then A.say("No loop found: select a longer steady part"); return end
  local minLen = max(64, floor((le - s) * 0.2))
  local cand = {}
  for i = max(2, s), le - minLen do if up(i) then cand[#cand + 1] = i end end
  if #cand == 0 then A.say("No loop found: select a longer steady part"); return end
  local stride = max(1, floor(#cand / 400))
  local WIN = 256
  local best, bestScore = cand[1], math.huge
  for ci = 1, #cand, stride do
    local i = cand[ci]
    local sc = 0
    for k = 1, WIN do
      local a, c = d[max(1, i - k)], d[max(1, le - k)]
      sc = sc + (a - c) * (a - c)
    end
    if sc < bestScore then best, bestScore = i, sc end
  end
  SE.m.ls, SE.m.le = best + 1, le
  SE.loopOn = true
  SE.applyLoop()
  A.say(string.format("Loop found: %d .. %d (%.2f s)", SE.m.ls, SE.m.le, (SE.m.le - SE.m.ls) / b.rate))
end

function P.crossfadeLoop(b)
  local m, d = SE.m, b.data
  local X = floor(min(m.ls - 1, (m.le - m.ls) / 2, b.rate * 0.1))
  if X < 8 then A.say("The loop needs room before LOOP START to crossfade"); return b end
  for j = 0, X - 1 do
    local f = j / X
    local i = m.le - X + j
    d[i] = d[i] * (1 - f) + d[m.ls - X + j] * f
  end
  SE.loopOn = true
end

function SE.snapAll()
  local b = SE.buf
  for _, k in ipairs(SE.MARKS) do
    local p = SE.m[k]
    local a, z = zeroCross(b.data, p, -1, b.len), zeroCross(b.data, p, 1, b.len)
    SE.m[k] = (p - a <= z - p) and a or z
  end
  SE.clampMarks()
  SE.applyLoop()
  A.say("Markers moved to zero crossings")
end

-- the root note from the pitch (autocorrelation) in the selection
function SE.detectRoot()
  local b = SE.buf
  local d = b.data
  local s, e = SE.selRange()
  if e - s < 4096 then s = max(1, floor(b.len / 2 - 2048)); e = min(b.len, s + 4096) end
  local N = min(4096, e - s)
  local lo, hi = floor(b.rate / 1500), floor(b.rate / 40)
  local best, bestV = nil, 0
  local e0 = 0
  for i = 0, N - 1 do e0 = e0 + d[s + i] * d[s + i] end
  if e0 <= 1e-6 then A.say("Too quiet to find a pitch"); return end
  for lag = lo, min(hi, N - 64) do
    local acc = 0
    for i = 0, N - lag - 1, 2 do acc = acc + d[s + i] * d[s + i + lag] end
    acc = acc * 2 / e0
    if acc > bestV then best, bestV = lag, acc end
  end
  if not best or bestV < 0.3 then A.say("No clear pitch found"); return end
  local f = b.rate / best
  local midi = 69 + 12 * math.log(f / 440) / math.log(2)
  local note = max(0, min(Song.MAX_NOTE, floor(midi + 0.5) - 12))
  if SE.kind == "multi" then
    local r = SE.region()
    r.root = note
    SE.sfzDirty = true
    SE.saveSfz()
  else
    SE.layer().root = note
  end
  A.editCount = A.editCount + 1; A.dirty = true
  A.say(string.format("Pitch %.1f Hz: root note %s", f, Song.noteName(note)))
end

-- hear the selection as it is (no instrument)
function SE.playSelection()
  local b = SE.buf
  local s, e = SE.selRange()
  local ok = pcall(function()
    local sd = love.sound.newSoundData(e - s + 1, b.rate, 16, 1)
    for i = s, e do sd:setSample(i - s, max(-1, min(1, b.data[i]))) end
    if SE.src then SE.src:stop() end
    SE.src = love.audio.newSource(sd)
    SE.src:play()
  end)
  if not ok then A.say("Cannot play the selection here") end
end

function SE.menu()
  if SE.rec then return end
  local b = SE.buf
  local s, e = SE.selRange()
  local secs = (e - s + 1) / b.rate
  local function it(label, fn) return { label = label, fn = fn } end
  local function pr(label, f) return it(label, function() SE.process(label, f) end) end
  local items = {
    it("Play the selection (raw)", SE.playSelection),
    it("Loop: " .. (SE.loopOn and "ON (turn off)" or "OFF (turn on)"), function() SE.loopOn = not SE.loopOn; SE.applyLoop() end),
    it("Loop = selection", function() SE.m.ls, SE.m.le = s, max(e, s + 1); SE.loopOn = true; SE.clampMarks(); SE.applyLoop() end),
    it("Find a loop automatically (in the selection)", SE.autoLoop),
    pr("Crossfade the loop (smooth seam)", P.crossfadeLoop),
    it("Snap all markers to zero crossings", SE.snapAll),
    it("Selection = loop", function() SE.m.s, SE.m.e = SE.m.ls, SE.m.le end),
    it("Select all", function() SE.m.s, SE.m.e = 1, b.len end),
    it("Zoom to the selection", function() SE.va, SE.vb = s, max(e, s + 32); SE.viewClamp() end),
    it("Zoom out (whole sample)", function() SE.va, SE.vb = 1, b.len end),
    pr("Normalize", P.normalize),
    pr("Gain +3 dB", P.gain(3)),
    pr("Gain -3 dB", P.gain(-3)),
    pr("Fade in", P.fadeIn),
    pr("Fade out", P.fadeOut),
    pr("Reverse", P.reverse),
    pr("Invert (upside down)", P.invert),
    pr("Silence", P.silence),
    pr("Remove DC offset", P.dc),
    pr("Smooth (soften the highs)", P.smooth),
    pr("Bit-crush (6 bits)", P.crush),
    pr("Trim to the selection (crop)", P.crop),
    pr("Delete the selection", P.delete),
    pr("Trim silence at both ends", P.trimSilence),
    it("Copy the selection", function() P.copy(b, s, e) end),
    pr("Paste at SEL START (insert)", P.paste),
    pr("Speed x2 (an octave up, half as long)", P.speed(2)),
    pr("Speed x0.5 (an octave down, twice as long)", P.speed(0.5)),
    it("Detect the root note (pitch)", SE.detectRoot),
    it("Undo the last process (" .. #SE.undo .. ")", SE.undoLast),
    it(SE.kind == "multi" and "Record another take into this multi-sample" or "Record a new sample (replaces this one)",
      function() local ins, lay, kind = SE.ins, SE.lay, SE.kind; SE.close(); SE.openRec(ins, lay, kind == "multi" and "multi" or "single") end),
    it("Done (leave the editor)", SE.close),
  }
  A.openMenu(string.format("PROCESS  -  %s %.2f s", (s == 1 and e == b.len) and "WHOLE SAMPLE" or "SELECTION", secs), items)
end

------------------------------------------------------------------ recorder

SE.SOURCES = { "mic", "out" }
SE.SOURCE_LABEL = { mic = "MICROPHONE", out = "RESAMPLE (DraconSynth output)" }

-- the Brick's built-in microphone: the codec needs MIC1 boost on (else ALSA read errors) and is read with arecord
function SE.brickMic()
  if SE.brick ~= nil then return SE.brick end
  local id = love.filesystem and A.useIO and io.open("/proc/asound/card0/id", "r")
  local name = id and id:read("*l") or ""
  if id then id:close() end
  SE.brick = name == "audiocodec" and os.execute("command -v arecord >/dev/null 2>&1") ~= false
  return SE.brick
end

function SE.openRec(ins, lay, mode)
  SE.ins, SE.lay = ins or A.ins, lay or 1
  local L = SE.layer()
  if L.osc ~= "sample" and L.osc ~= "gran" then A.say("Recording is for SAMPLE and GRANULAR layers"); return false end
  SE.on = false
  SE.rec = { src = SE.lastSrc or "mic", state = "idle", n = 0, note = (mode == "multi") and (A.last and A.last.note or 36) or (L.root or 36),
    mode = mode or "single", peak = 0, level = 0 }
  A.say(SE.REC_HELP[1])
  return true
end

local function recAppend(v)
  local r = SE.rec
  if r.n >= r.buf.len then return false end
  r.n = r.n + 1
  r.buf.data[r.n] = v
  local a = abs(v)
  if a > r.level then r.level = a end
  if a > r.peak then r.peak = a end
  return true
end

-- resampling: main.lua calls A.tap after every mixed buffer (16-bit interleaved in ptr, or the floats L, R)
local function tap(ptr, L, R, n)
  local r = SE.rec
  if not r or r.state ~= "rec" then return end
  if ptr then
    for i = 0, n - 1 do recAppend((ptr[2 * i] + ptr[2 * i + 1]) / 65536) end
  else
    for i = 1, n do recAppend((L[i] + R[i]) * 0.5) end
  end
  if r.n >= r.buf.len then SE.recStop() end
end
SE.tap = tap

function SE.recStart()
  local r = SE.rec
  if r.state == "rec" then return end
  r.n, r.peak, r.level = 0, 0, 0
  if r.src == "out" then
    r.buf = newBuf(A.RATE * SE.MAX_S, A.RATE)
    A.tap = tap
  elseif SE.brickMic() then
    local raw = A.absPath("samples/recorded/.take.raw")
    A.mkdirs("samples/recorded")
    os.remove(raw)
    r.raw, r.pid, r.off, r.rate = raw, raw .. ".pid", 0, 48000
    r.buf = newBuf(48000 * SE.MAX_S, 48000)
    os.execute('(amixer -c 0 sset "ADCL Input MIC1 Boost" on; amixer -c 0 sset "MIC1 gain volume" 31;'
      .. ' amixer -c 0 sset "ADC volume" 160,160) >/dev/null 2>&1; arecord -q -D hw:0,0 -f S16_LE -r 48000 -c 1 -d '
      .. (SE.MAX_S + 1) .. ' -t raw "' .. raw .. '" >/dev/null 2>&1 & echo $! > "' .. r.pid .. '"')
    r.t0 = love.timer.getTime()
  else
    local devs = love.audio.getRecordingDevices and love.audio.getRecordingDevices() or {}
    if #devs == 0 then A.say("No microphone found: left/right switches the source to RESAMPLE"); return end
    r.dev = devs[1]
    r.buf = newBuf(A.RATE * SE.MAX_S, A.RATE)
    if not r.dev:start(A.RATE, A.RATE, 16, 1) then r.dev = nil; A.say("The microphone did not start"); return end
  end
  r.state = "rec"
  A.say("RECORDING...   A: stop   B: cancel")
end

-- new data from the microphone (every frame while recording)
local function readMic()
  local r = SE.rec
  if r.dev then
    local sd = r.dev:getData()
    while sd do
      for i = 0, sd:getSampleCount() - 1 do if not recAppend(sd:getSample(i)) then break end end
      sd = r.dev:getData()
    end
  elseif r.raw then
    local f = io.open(r.raw, "rb")
    if f then
      f:seek("set", r.off)
      local s = f:read("*a") or ""
      f:close()
      local nb = #s - #s % 2
      if nb > 0 then
        r.off = r.off + nb
        if ffi then
          local p = ffi.cast("const int16_t*", s)
          for i = 0, nb / 2 - 1 do if not recAppend(p[i] / 32768) then break end end
        else
          for i = 1, nb - 1, 2 do
            local lo, hi = s:byte(i, i + 1)
            local v = lo + hi * 256
            if v >= 32768 then v = v - 65536 end
            if not recAppend(v / 32768) then break end
          end
        end
      end
    end
    if r.off == 0 and r.t0 and love.timer.getTime() - r.t0 > 1.5 then
      SE.recCancel()
      A.say("The microphone sends nothing (busy?): try again, or use RESAMPLE")
      return
    end
  end
  if r.n >= r.buf.len then SE.recStop() end
end

local function stopDevices()
  local r = SE.rec
  if A.tap == tap then A.tap = nil end
  if r.dev then pcall(function() r.dev:stop() end) end
  if r.pid then os.execute('kill $(cat "' .. r.pid .. '") 2>/dev/null; rm -f "' .. r.pid .. '"') end
end

function SE.recCancel()
  if not SE.rec then return end
  stopDevices()
  if SE.rec.raw then os.remove(SE.rec.raw) end
  SE.rec = nil
  A.say("Recording cancelled")
end

function SE.update(dt)
  local r = SE.rec
  if r then
    r.level = r.level * 0.85
    if r.state == "rec" and r.src == "mic" then readMic() end
  end
  if SE.on and SE.sfzDirty then
    SE.sfzT = (SE.sfzT or 0) + (dt or 0)
    if SE.sfzT > 1 then SE.sfzT = 0; SE.saveSfz() end
  end
end

function SE.recStop()
  local r = SE.rec
  if not r or r.state ~= "rec" then return end
  if r.src == "mic" then readMic() end
  if not SE.rec then return end
  stopDevices()
  if r.raw then os.remove(r.raw) end
  r.state = "idle"
  -- trim the silence before and after
  local d, th = r.buf.data, 0.003
  local a, z = 1, r.n
  while a < z and abs(d[a]) < th do a = a + 1 end
  while z > a and abs(d[z]) < th do z = z - 1 end
  a = max(1, a - floor(r.buf.rate * 0.005))
  if z - a < r.buf.rate * 0.05 then A.say("Nothing recorded (too quiet or too short): A to try again"); return end
  local take = copyRange(r.buf, a, z)
  SE.store(take, r.mode, r.note)
end

-- a finished take: a WAV in samples/recorded/, then the layer uses it and the editor opens on it
function SE.store(take, mode, note)
  A.audioCushion()
  local stamp = os.date("%Y%m%d_%H%M%S")
  local L = SE.layer()
  A.edit()
  if mode == "multi" and L.osc == "sample" then
    local sfz = (L.wave == "multi" and L.multi and L.multi:lower():match("%.sfz$") and L.multi:match("^recorded/")) and L.multi
    local regions = {}
    if sfz then
      local m = multiOf(L)
      for _, r in ipairs(m and m.regions or {}) do
        if r.root ~= note then
          regions[#regions + 1] = { file = r.file, root = r.root, tune = r.tune, gain = r.gain, pan = r.pan,
            loop = r.loop, ls = r.ls, le = r.le }
        end
      end
    else
      sfz = freeName("recorded/multi_" .. stamp, ".sfz")
    end
    local dir = "samples/" .. sfz:gsub("%.sfz$", "")
    local file = dir .. "/" .. Song.noteName(note):gsub("#", "s") .. "_" .. stamp .. ".wav"
    SE.writeWav(file, take)
    regions[#regions + 1] = { file = file, root = note, loop = false }
    SE.zoneTakes(regions)
    A.writeFile("samples/" .. sfz, SE.sfzText("samples/" .. sfz, regions))
    A.forgetFile(sfz)
    L.wave, L.multi, L.preset = "multi", sfz, 1
    A.say(string.format("Take %s added: %d take%s in samples/%s", Song.noteName(note), #regions, #regions == 1 and "" or "s", sfz))
  else
    local name = freeName("recorded/rec_" .. stamp, ".wav")
    SE.writeWav("samples/" .. name, take)
    A.forgetFile(name)
    A.engine.sampleCache[name] = take
    L.sample, L.root = name, note
    if L.osc == "sample" then L.wave = "sample" end
    L.loop, L.loopStart, L.loopEnd = false, nil, nil
    A.say(string.format("Recorded %.1f s: samples/%s", take.len / take.rate, name))
  end
  A.editCount = A.editCount + 1; A.dirty = true
  local ins, lay = SE.ins, SE.lay
  SE.rec = nil
  SE.lastSrc = nil
  SE.open(ins, lay)
end

------------------------------------------------------------------ pad input

function SE.press(b)
  if SE.rec then
    local r = SE.rec
    if b == "x" then A.engine:previewOn(A.ins, r.note); return true end
    if b == "a" then A.aUsed = false; return true end
    if b == "b" then A.bUsed = false; return true end
    return b ~= "start" and b ~= "select" and b ~= "menu"
  end
  if b == "x" then
    local r = SE.region()
    A.engine:previewOn(A.ins, r and r.root or 36)
    return true
  elseif b == "y" then return true            -- tap Y: the process menu (main.lua opens it on release)
  elseif b == "a" then A.aUsed = false; return true
  elseif b == "b" then
    A.bUsed = false
    if A.held.a then A.aUsed, A.bUsed = true, true; SE.resetMark() end
    return true
  elseif b == "l1" or b == "r1" then
    local _, m = SE.region()
    if m then
      SE.saveSfz()
      SE.ri = (SE.ri - 1 + (b == "r1" and 1 or -1)) % #m.regions + 1
      loadTarget()
      local r = SE.region()
      A.say(string.format("Take %d/%d   root %s", SE.ri, #m.regions, Song.noteName(r.root)))
    else
      local span = SE.vb - SE.va + 1
      SE.va = SE.va + (b == "r1" and span or -span)
      SE.viewClamp()
    end
    return true
  elseif b == "l2" or b == "r2" then
    local k = SE.mk
    SE.moveMark(k, zeroCross(SE.buf.data, SE.m[k], b == "r2" and 1 or -1, SE.buf.len))
    SE.clampMarks(); follow()
    return true
  end
  return b ~= "start" and b ~= "select" and b ~= "menu"
end

function SE.release(b)
  if SE.rec then
    local r = SE.rec
    if b == "x" then A.engine:previewOff()
    elseif b == "a" and not A.aUsed then
      if r.state == "rec" then SE.recStop() else SE.recStart() end
    elseif b == "b" and not A.bUsed then SE.recCancel() end
    return true
  end
  if b == "x" then A.engine:previewOff(); return true end
  if b == "a" and not A.aUsed then
    local i = 1
    for k, n in ipairs(SE.MARKS) do if n == SE.mk then i = k end end
    SE.mk = SE.MARKS[i % #SE.MARKS + 1]
    follow()
    A.say("Marker: " .. SE.MARK_LABEL[SE.mk])
    return true
  end
  if b == "b" and not A.bUsed and not A.held.a then SE.close(); return true end
  return true
end

function SE.resetMark()
  local b, k = SE.buf, SE.mk
  SE.m[k] = (k == "s" or k == "ls") and 1 or b.len
  if k == "ls" or k == "le" then SE.applyLoop() end
  SE.clampMarks()
  A.say(SE.MARK_LABEL[k] .. " reset")
end

function SE.dir(d)
  if SE.rec then
    local r = SE.rec
    if r.state == "rec" then return true end
    if d == "left" or d == "right" then
      r.src = r.src == "mic" and "out" or "mic"
      SE.lastSrc = r.src
      A.say("Source: " .. SE.SOURCE_LABEL[r.src])
    else
      r.note = max(0, min(Song.MAX_NOTE, r.note + (d == "up" and 1 or -1)))
    end
    return true
  end
  if d == "up" then SE.zoom(0.5)
  elseif d == "down" then SE.zoom(2)
  else
    local step = max(1, floor((SE.vb - SE.va + 1) / 128))
    if A.held.a then A.aUsed = true; step = 1 end
    SE.moveMark(SE.mk, SE.m[SE.mk] + (d == "right" and step or -step))
    SE.clampMarks()
    follow()
  end
  return true
end

------------------------------------------------------------------ drawing

local function peaks(cacheKey, b, a, z, n)
  local c = SE[cacheKey]
  if c and c.b == b and c.a == a and c.z == z and c.n == n then return c end
  c = { b = b, a = a, z = z, n = n, lo = {}, hi = {} }
  local d = b.data
  local span = (z - a + 1) / n
  for k = 0, n - 1 do
    local i0 = a + floor(k * span)
    local i1 = min(z, a + floor((k + 1) * span) - 1)
    if i1 < i0 then i1 = i0 end
    local lo, hi = 1, -1
    local st = max(1, floor((i1 - i0 + 1) / 48))
    for i = i0, i1, st do local v = d[i]; if v < lo then lo = v end; if v > hi then hi = v end end
    c.lo[k], c.hi[k] = lo, hi
  end
  SE[cacheKey] = c
  return c
end

local function drawWave(lg, col, c, x0, y0, w, h, alpha)
  local mid = y0 + h / 2
  lg.setColor(col[1], col[2], col[3], alpha)
  for k = 0, c.n - 1 do
    local y1, y2 = mid - c.hi[k] * h / 2, mid - c.lo[k] * h / 2
    lg.line(x0 + k + 0.5, y1, x0 + k + 0.5, max(y2, y1 + 1))
  end
end

local function fmtPos(i, rate) return string.format("%d (%.3fs)", i, (i - 1) / rate) end

function SE.draw(x, y, w, h)
  local lg = love.graphics
  local col = W.GREEN
  if SE.rec then return SE.drawRec(x, y, w, h) end
  local b = SE.buf
  if not b then return end
  local m = SE.m
  local L = SE.layer()
  local r, mm = SE.region()
  local title = r and string.format("SAMPLE EDITOR  -  TAKE %d/%d", SE.ri, #mm.regions) or "SAMPLE EDITOR"
  local WX, WY = 10, 24
  local ww, wh
  local sx, sy, sw, sh = W.crt(x, y, w, h, title, col, function(cw, ch)
    ww, wh = cw - 20, ch - 96
    W.graticule(cw, ch, col, 8, 6)
    local name = r and (r.file or ""):match("([^/]+)$") or (SE.file or "")
    W.crtText(string.format("%s   %.2f s   %d Hz   ROOT %s%s", name, b.len / b.rate, b.rate,
      Song.noteName(r and r.root or L.root or 48), SE.loopOn and "   LOOP" or ""), 8, 4, col, 0.9)
    local va, vb = SE.va, SE.vb
    local span = vb - va + 1
    local function X(i) return WX + (i - va) / span * ww end
    -- selection and loop
    local s, e = SE.selRange()
    if e >= va and s <= vb then
      lg.setColor(col[1], col[2], col[3], 0.16)
      local x1, x2 = max(WX, X(s)), min(WX + ww, X(e + 1))
      lg.rectangle("fill", x1, WY, max(1, x2 - x1), wh)
    end
    if SE.loopOn and m.le >= va and m.ls <= vb then
      lg.setColor(1, 0.8, 0.2, 0.10)
      local x1, x2 = max(WX, X(m.ls)), min(WX + ww, X(m.le + 1))
      lg.rectangle("fill", x1, WY + wh - 10, max(1, x2 - x1), 10)
    end
    lg.setColor(col[1], col[2], col[3], 0.3); lg.line(WX, WY + wh / 2, WX + ww, WY + wh / 2)
    drawWave(lg, col, peaks("pk", b, va, vb, floor(ww)), WX, WY, ww, wh, 0.95)
    -- markers
    local bl = W.blink()
    for _, k in ipairs(SE.MARKS) do
      local p = m[k]
      if p >= va and p <= vb then
        local px = floor(X(p)) + 0.5
        local loop = k == "ls" or k == "le"
        local c = loop and { 1, 0.8, 0.25 } or { 1, 1, 1 }
        local a = (k == SE.mk) and (0.3 + 0.7 * bl) or 0.55
        lg.setColor(c[1], c[2], c[3], a)
        lg.setLineWidth(k == SE.mk and 2 or 1)
        lg.line(px, WY, px, WY + wh)
        lg.setLineWidth(1)
        local lab = ({ s = "S", e = "E", ls = "LS", le = "LE" })[k]
        lg.print(lab, px + 2, loop and (WY + wh - 24) or (WY + 2))
      end
    end
    -- overview of the whole sample with the view
    local oy, oh = WY + wh + 8, 22
    lg.setColor(col[1], col[2], col[3], 0.25); lg.rectangle("line", WX + 0.5, oy + 0.5, ww - 1, oh - 1)
    drawWave(lg, col, peaks("ov", b, 1, b.len, floor(ww)), WX, oy, ww, oh, 0.5)
    lg.setColor(1, 1, 1, 0.5)
    lg.rectangle("line", WX + (va - 1) / b.len * ww + 0.5, oy + 0.5, max(2, span / b.len * ww), oh - 1)
    W.crtText(string.format("%s  %s   ZOOM x%d", SE.MARK_LABEL[SE.mk], fmtPos(m[SE.mk], b.rate),
      max(1, floor(b.len / span + 0.5))), 8, ch - 62, col, 0.95)
    W.crtText("A: MARKER  UP/DN: ZOOM  Y: PROCESS  X: HEAR  B: DONE", 8, ch - 44, col, 0.6)
  end)
  -- mouse: click / drag a marker, wheel zooms, right-click = menu
  local function idx(mx) return SE.va + (mx - sx - WX) / ww * (SE.vb - SE.va + 1) end
  A.hit(sx, sy + WY, sw, wh, {
    click = function(btn, mx)
      if btn == 2 then SE.menu(); return end
      if btn ~= 1 then return end
      local best, bd = nil, 8
      for _, k in ipairs(SE.MARKS) do
        local px = sx + WX + (m[k] - SE.va) / (SE.vb - SE.va + 1) * ww
        if abs(px - mx) < bd then best, bd = k, abs(px - mx) end
      end
      if best then SE.mk = best else SE.moveMark(SE.mk, idx(mx)); SE.clampMarks() end
    end,
    drag = function(mx) SE.moveMark(SE.mk, idx(mx)); SE.clampMarks() end,
    wheel = function(dy, mx) SE.zoom(dy > 0 and 0.5 or 2, mx and idx(mx) or nil) end,
  })
  local bx, by = sx + sw - 8, sy + sh - 30
  local function button(label, bw, fn)
    bx = bx - bw - 6
    W.ledButton(bx, by, bw, 22, label, false, {})
    A.hit(bx, by, bw, 22, { click = function(btn) if btn == 1 then fn() end end })
  end
  button("DONE", 56, SE.close)
  button("PROCESS", 80, SE.menu)
  button("ZOOM +", 64, function() SE.zoom(0.5) end)
  button("ZOOM -", 64, function() SE.zoom(2) end)
  button("MARKER", 72, function() SE.release("a") end)
end

function SE.drawRec(x, y, w, h)
  local lg = love.graphics
  local col = W.GREEN
  local r = SE.rec
  local sx, sy, sw, sh = W.crt(x, y, w, h, r.mode == "multi" and "RECORDER  -  MULTI-SAMPLE TAKE" or "RECORDER", col, function(cw, ch)
    W.graticule(cw, ch, col, 8, 6)
    local rec = r.state == "rec"
    local rate = r.buf and r.buf.rate or A.RATE
    W.crtText("SOURCE: " .. SE.SOURCE_LABEL[r.src], 8, 4, col, 0.95)
    W.crtText("NOTE OF THIS TAKE: " .. Song.noteName(r.note), 8, 22, col, 0.85)
    local t = r.n / rate
    W.crtText(string.format("%s   %.1f / %d s", rec and "* REC" or "READY", t, SE.MAX_S), 8, 40, col,
      rec and (0.4 + 0.6 * W.blink()) or 0.9)
    -- level meter
    local mx, my, mw = 10, 64, cw - 20
    lg.setColor(col[1], col[2], col[3], 0.25); lg.rectangle("line", mx + 0.5, my + 0.5, mw - 1, 14)
    local lv = min(1, r.level)
    lg.setColor(lv > 0.9 and 1 or col[1], lv > 0.9 and 0.3 or col[2], lv > 0.9 and 0.2 or col[3], 0.9)
    lg.rectangle("fill", mx + 2, my + 2, (mw - 4) * lv, 10)
    -- the take so far
    if r.buf and r.n > 1 then
      local wy, wh = 90, ch - 150
      local n = floor(cw - 20)
      local c = peaks("rk", r.buf, 1, max(2, r.n), n)
      drawWave(lg, col, c, 10, wy, n, wh, 0.9)
      SE.rk = nil
    end
    W.crtText("A: " .. (rec and "STOP" or "RECORD") .. "  L/R: SOURCE  UP/DN: NOTE  X: HEAR  B: CANCEL", 8, ch - 44, col, 0.6)
  end)
  local bx, by = sx + sw - 8, sy + sh - 30
  local function button(label, bw, fn)
    bx = bx - bw - 6
    W.ledButton(bx, by, bw, 22, label, label == "STOP", {})
    A.hit(bx, by, bw, 22, { click = function(btn) if btn == 1 then fn() end end })
  end
  button("CANCEL", 70, SE.recCancel)
  button("SOURCE", 70, function() SE.dir("right") end)
  button(r.state == "rec" and "STOP" or "RECORD", 76, function() if SE.rec.state == "rec" then SE.recStop() else SE.recStart() end end)
end

return SE
