-- song.lua : data model, demo song, save/load
-- Pure Lua (works on LuaJIT / Lua 5.1 - 5.4)

local Song = {}

Song.NUM_CH   = 16
Song.MAX_PAT  = 99
Song.MAX_INS  = 64
Song.MAX_ROWS = 128
Song.NOTE_OFF = -1
Song.MAX_NOTE = 95 -- B-7

local floor = math.floor

local NAMES = { "C-", "C#", "D-", "D#", "E-", "F-", "F#", "G-", "G#", "A-", "A#", "B-" }

function Song.noteName(n)
  if n == nil then return "..." end
  if n == Song.NOTE_OFF then return "===" end
  return NAMES[n % 12 + 1] .. floor(n / 12)
end

Song.WAVES = { "square", "pulse25", "pulse12", "saw", "tri", "sine", "noise", "sample", "multi" }

Song.FX = { "A", "B", "C", "D", "E", "F", "G", "H", "J", "K", "Q", "R", "S", "T", "X", "Z" }
Song.FX_DESC = {
  A = "Axx  set speed (ticks per row)",
  B = "Bxx  jump to order position xx",
  C = "Cxx  pattern break, next pattern starts at row xx",
  D = "Dxy  volume slide: x = up, y = down (per tick)",
  E = "Exx  pitch slide down (xx/16 semitone per tick)",
  F = "Fxx  pitch slide up (xx/16 semitone per tick)",
  G = "Gxx  glide to note (speed xx/16 semitone per tick)",
  H = "Hxy  vibrato: x = speed, y = depth",
  J = "Jxy  arpeggio: note, +x, +y semitones",
  K = "Kxx  cut the note after xx ticks",
  Q = "Qxx  delay the note by xx ticks",
  R = "Rxy  retrigger every y ticks (x: volume change, 1-7 up, 9-F down)",
  S = "Sxx  start sample at xx/256 of its length",
  Z = "Zxx  set track filter cutoff (00 closed - FF open)",
  T = "Txx  set tempo (BPM, hex 20-FF)",
  X = "Xxx  pan: 00 left, 80 centre, FF right",
}

local function clamp(v, lo, hi, def)
  v = tonumber(v)
  if v == nil or v ~= v then return def end
  v = floor(v)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end
Song.clamp = clamp

-------------------------------------------------------------- instruments

function Song.newInstrument(wave, name)
  return {
    name = name or wave or "square",
    wave = wave or "square",
    sample = nil,     -- file name inside samples/
    loop = false,
    root = 48,        -- note that plays a single sample at its original pitch (C-4)
    multi = nil,      -- .sfz or .sf2 file inside samples/
    preset = 1,       -- preset number for .sf2 files
    vol = 48,         -- 0..64
    a = 2,            -- attack ms
    d = 200,          -- decay ms
    s = 70,           -- sustain %
    r = 120,          -- release ms
    sweep = 0,        -- pitch sweep start offset in semitones (falls to 0)
    sweepMs = 100,    -- sweep duration ms
    detune = 0,       -- cents
    pan = 0,          -- -32..32
    -- layer zone: the instrument itself is layer 1; layers 2..16 live in .layers[k]
    on = true,        -- layer plays
    keyLo = 0,        -- lowest note that plays this layer (tracker note, C-0)
    keyHi = Song.MAX_NOTE,
    velLo = 0,        -- velocity range 0..127 (the volume column 0..64 is mapped to 0..127)
    velHi = 127,
    transpose = 0,    -- semitones
  }
end

------------------------------------------------------------------ layers
Song.MAX_LAYERS = 16
Song.SOUND_FIELDS = { "wave", "sample", "loop", "root", "multi", "preset", "vol", "a", "d", "s", "r",
  "sweep", "sweepMs", "detune", "pan", "loopStart", "loopEnd" }
Song.ZONE_FIELDS = { "on", "keyLo", "keyHi", "velLo", "velHi", "transpose" }

-- layer k of an instrument (1 = the instrument itself). A new layer starts as a copy of layer 1's sound,
-- switched off, covering every key and velocity.
function Song.newLayer(it)
  local ly = { on = false, keyLo = 0, keyHi = Song.MAX_NOTE, velLo = 0, velHi = 127, transpose = 0 }
  for _, f in ipairs(Song.SOUND_FIELDS) do ly[f] = it[f] end
  return ly
end

-- layer k of an instrument; with create == false a missing layer is returned as an unsaved template
function Song.getLayer(it, k, create)
  if k == 1 then return it end
  local ly = it.layers and it.layers[k]
  if ly then return ly end
  ly = Song.newLayer(it)
  if create ~= false then
    it.layers = it.layers or {}
    it.layers[k] = ly
  end
  return ly
end

-- how many layers are switched on
function Song.layerCount(it)
  local n = it.on ~= false and 1 or 0
  if it.layers then for k = 2, Song.MAX_LAYERS do if it.layers[k] and it.layers[k].on then n = n + 1 end end end
  return n
end

local function ins(t)
  local i = Song.newInstrument(t.wave, t.name)
  for k, v in pairs(t) do i[k] = v end
  return i
end

function Song.defaultInstruments()
  local list = {
    ins { name = "Lead",  wave = "square",  vol = 36, a = 2,   d = 300, s = 60, r = 150 },
    ins { name = "Bass",  wave = "saw",     vol = 48, a = 1,   d = 250, s = 50, r = 60 },
    ins { name = "Kick",  wave = "sine",    vol = 64, a = 0,   d = 220, s = 0,  r = 20, sweep = 30, sweepMs = 70 },
    ins { name = "Snare", wave = "noise",   vol = 46, a = 0,   d = 170, s = 0,  r = 30 },
    ins { name = "Hat",   wave = "noise",   vol = 26, a = 0,   d = 45,  s = 0,  r = 10, pan = 8 },
    ins { name = "Pad",   wave = "tri",     vol = 40, a = 300, d = 600, s = 80, r = 700 },
    ins { name = "Pluck", wave = "pulse25", vol = 30, a = 1,   d = 150, s = 30, r = 90, pan = -10 },
    ins { name = "Bell",  wave = "sine",    vol = 44, a = 1,   d = 900, s = 0,  r = 400 },
    ins { name = "Blip",  wave = "pulse12", vol = 30, a = 0,   d = 80,  s = 0,  r = 40 },
    ins { name = "Zap",   wave = "square",  vol = 34, a = 0,   d = 140, s = 0,  r = 30, sweep = 24, sweepMs = 90 },
    ins { name = "Tom",   wave = "sine",    vol = 56, a = 0,   d = 300, s = 0,  r = 40, sweep = 12, sweepMs = 120 },
  }
  for i = #list + 1, Song.MAX_INS do list[i] = Song.newInstrument("square", "Empty") end
  return list
end

function Song.copyInstrument(src)
  local t = {}
  for k, v in pairs(src) do t[k] = v end
  if src.layers then
    t.layers = {}
    for k, ly in pairs(src.layers) do
      local c = {}
      for f, v in pairs(ly) do c[f] = v end
      t.layers[k] = c
    end
  end
  return t
end

-------------------------------------------------------------- patterns

function Song.ensureRows(pat, n)
  for r = #pat.data + 1, n do
    local row = {}
    for c = 1, Song.NUM_CH do row[c] = {} end
    pat.data[r] = row
  end
end

function Song.getPattern(s, i)
  local p = s.patterns[i]
  if not p then
    p = { rows = 64, data = {} }
    s.patterns[i] = p
  end
  Song.ensureRows(p, p.rows)
  return p
end

-- r0 is 0-based row
function Song.getCell(pat, r0, c)
  Song.ensureRows(pat, r0 + 1)
  return pat.data[r0 + 1][c]
end

function Song.cellEmpty(cell)
  return cell.note == nil and cell.ins == nil and cell.vol == nil and cell.fx == nil and cell.fxp == nil
end

function Song.patternEmpty(pat)
  for r = 1, #pat.data do
    local row = pat.data[r]
    for c = 1, Song.NUM_CH do
      if not Song.cellEmpty(row[c]) then return false end
    end
  end
  return true
end

function Song.copyPattern(pat)
  local p = { rows = pat.rows, data = {} }
  for r = 1, #pat.data do
    local row = {}
    for c = 1, Song.NUM_CH do
      local src = pat.data[r][c]
      row[c] = { note = src.note, ins = src.ins, vol = src.vol, fx = src.fx, fxp = src.fxp }
    end
    p.data[r] = row
  end
  return p
end

function Song.firstUnusedPattern(s)
  local used = {}
  for _, p in ipairs(s.order) do used[p] = true end
  for i = 1, Song.MAX_PAT do
    if not used[i] and (s.patterns[i] == nil or Song.patternEmpty(s.patterns[i])) then
      return i
    end
  end
  return nil
end

-------------------------------------------------------------- song

function Song.newTrack()
  return { vol = 64, pan = 0, cut = 100, res = 0, send = 0 }
end

function Song.newMaster()
  return { delay = 3, fb = 35, wet = 70 }
end

function Song.new()
  local s = {
    name = "untitled",
    bpm = 125,
    speed = 6,
    step = 1,
    order = { 1 },
    patterns = {},
    instruments = Song.defaultInstruments(),
    tracks = {},
    master = Song.newMaster(),
  }
  for c = 1, Song.NUM_CH do s.tracks[c] = Song.newTrack() end
  Song.getPattern(s, 1)
  return s
end

local function put(p, r, c, note, insIdx, vol, fx, fxp)
  local cell = Song.getCell(p, r, c)
  if note ~= nil then cell.note = note end
  if insIdx ~= nil then cell.ins = insIdx end
  if vol ~= nil then cell.vol = vol end
  if fx ~= nil then cell.fx = fx; cell.fxp = fxp or 0 end
end

function Song.demo()
  local s = Song.new()
  s.name = "demo"
  s.bpm, s.speed = 125, 6
  local p1, p2 = Song.getPattern(s, 1), Song.getPattern(s, 2)

  -- chord progression: Am  F  C  G   (16 rows each)
  local bass  = { 33, 29, 36, 31 }          -- A-2 F-2 C-3 G-2
  local arpRt = { 57, 53, 60, 55 }          -- A-4 F-4 C-5 G-4
  local arpFx = { 0x37, 0x47, 0x47, 0x47 }  -- minor / major

  for _, p in ipairs({ p1, p2 }) do
    for r = 0, 63, 4 do put(p, r, 1, 36, 3) end                       -- kick
    for r = 4, 63, 8 do put(p, r, 2, 60, 4) end                       -- snare
    for r = 0, 63, 2 do put(p, r, 3, 84, 5, (r % 4 == 2) and 40 or 18) end -- hats
    for bar = 0, 3 do
      for k = 0, 7 do
        local r = bar * 16 + k * 2
        put(p, r, 4, bass[bar + 1] + ((k % 2 == 1) and 12 or 0), 2)  -- octave bass
      end
      for k = 0, 15 do
        local r = bar * 16 + k
        put(p, r, 5, (k % 4 == 0) and arpRt[bar + 1] or nil, (k % 4 == 0) and 7 or nil, nil, "J", arpFx[bar + 1])
      end
    end
  end
  -- fill at the end of pattern 2
  for _, r in ipairs({ 58, 60, 61, 62, 63 }) do put(p2, r, 2, 60, 4, 30 + (r - 58) * 6) end

  -- lead melody + echo channel (pattern 2)
  local mel = {
    { 0, 76 }, { 6, 74 }, { 8, 72 }, { 12, 69 }, { 16, 72 }, { 22, 74 }, { 24, 76 }, { 28, 79 },
    { 32, 76 }, { 38, 74 }, { 40, 72 }, { 44, 67 }, { 48, 69 }, { 54, 72 }, { 56, 74 }, { 60, 72 },
  }
  for i, m in ipairs(mel) do
    local r, n = m[1], m[2]
    local nextR = mel[i + 1] and mel[i + 1][1] or 64
    put(p2, r, 6, n, 1)
    for vr = r + 2, nextR - 1 do put(p2, vr, 6, nil, nil, nil, "H", 0x43) end
    if r + 3 < 64 then put(p2, r + 3, 7, n, 1, 16, "X", 0xD0) end
  end
  put(p2, 62, 6, Song.NOTE_OFF)

  s.order = { 1, 1, 2, 2 }
  s.tracks[3].cut, s.tracks[3].res = 80, 20     -- hats a bit darker
  s.tracks[5].cut, s.tracks[5].res = 62, 45     -- resonant arp
  s.tracks[5].send = 25
  s.tracks[6].send = 40                         -- lead into the delay
  s.tracks[7].pan, s.tracks[7].send = 18, 30
  return s
end

-------------------------------------------------------------- save / load

local function q(v)
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) == "boolean" then return v and "true" or "false" end
  if v == nil then return "nil" end
  return tostring(v)
end

local INS_FIELDS = { "name", "wave", "sample", "loop", "root", "multi", "preset", "vol", "a", "d", "s", "r", "sweep", "sweepMs", "detune", "pan",
  "loopStart", "loopEnd",
  "on", "keyLo", "keyHi", "velLo", "velHi", "transpose" }
local LAYER_FIELDS = {}
for _, f in ipairs(Song.SOUND_FIELDS) do LAYER_FIELDS[#LAYER_FIELDS + 1] = f end
for _, f in ipairs(Song.ZONE_FIELDS) do LAYER_FIELDS[#LAYER_FIELDS + 1] = f end
local TRACK_FIELDS = { "vol", "pan", "cut", "res", "send" }

function Song.serialize(s)
  local o = {}
  local function add(x) o[#o + 1] = x end
  add("-- DraconSynth song v2\nreturn {\n")
  add(string.format("name=%s, bpm=%d, speed=%d, step=%d,\n", q(s.name), s.bpm, s.speed, s.step or 1))
  add("order={")
  for _, p in ipairs(s.order) do add(tostring(p) .. ",") end
  add("},\ninstruments={\n")
  for i = 1, Song.MAX_INS do
    local it = s.instruments[i]
    add(" {")
    for _, k in ipairs(INS_FIELDS) do
      if it[k] ~= nil then add(k .. "=" .. q(it[k]) .. ",") end
    end
    if it.layers and next(it.layers) then
      add("layers={")
      for k = 2, Song.MAX_LAYERS do
        local ly = it.layers[k]
        if ly then
          add("[" .. k .. "]={")
          for _, f in ipairs(LAYER_FIELDS) do if ly[f] ~= nil then add(f .. "=" .. q(ly[f]) .. ",") end end
          add("},")
        end
      end
      add("},")
    end
    add("},\n")
  end
  add("},\ntracks={\n")
  for c = 1, Song.NUM_CH do
    local t = s.tracks[c]
    add(" {")
    for _, k in ipairs(TRACK_FIELDS) do add(k .. "=" .. q(t[k]) .. ",") end
    add("},\n")
  end
  add(string.format("},\nmaster={delay=%d,fb=%d,wet=%d},\n", s.master.delay, s.master.fb, s.master.wet))
  add("patterns={\n")
  for i = 1, Song.MAX_PAT do
    local p = s.patterns[i]
    if p and not Song.patternEmpty(p) then
      add(string.format(" [%d]={rows=%d, cells={\n", i, p.rows))
      for r = 1, #p.data do
        for c = 1, Song.NUM_CH do
          local cell = p.data[r][c]
          if not Song.cellEmpty(cell) then
            add(string.format("  {r=%d,c=%d", r - 1, c))
            if cell.note then add(",n=" .. cell.note) end
            if cell.ins then add(",i=" .. cell.ins) end
            if cell.vol then add(",v=" .. cell.vol) end
            if cell.fx then add(",f=" .. q(cell.fx)) end
            if cell.fxp then add(",p=" .. cell.fxp) end
            add("},\n")
          end
        end
      end
      add(" }},\n")
    end
  end
  add("},\n}\n")
  return table.concat(o)
end

local FXSET = {}
for _, f in ipairs(Song.FX) do FXSET[f] = true end
local WAVESET = {}
for _, w in ipairs(Song.WAVES) do WAVESET[w] = true end

-- sound and zone fields of one layer, checked and clamped (old songs have no zone fields: full range, on)
local function readLayer(src, it)
  it.wave    = WAVESET[src.wave] and src.wave or "square"
  it.sample  = type(src.sample) == "string" and src.sample or nil
  it.loop    = src.loop == true
  it.root    = clamp(src.root, 0, Song.MAX_NOTE, 48)
  it.multi   = type(src.multi) == "string" and src.multi or nil
  it.preset  = clamp(src.preset, 1, 999, 1)
  it.vol     = clamp(src.vol, 0, 64, 48)
  it.a       = clamp(src.a, 0, 5000, 2)
  it.d       = clamp(src.d, 0, 5000, 200)
  it.s       = clamp(src.s, 0, 100, 70)
  it.r       = clamp(src.r, 0, 5000, 120)
  it.sweep   = clamp(src.sweep, -48, 48, 0)
  it.sweepMs = clamp(src.sweepMs, 1, 2000, 100)
  it.detune  = clamp(src.detune, -100, 100, 0)
  it.pan     = clamp(src.pan, -32, 32, 0)
  -- sample loop in frames (1-based, inclusive); nil = the whole sample when loop is on
  it.loopStart = type(src.loopStart) == "number" and clamp(src.loopStart, 1, 1e9, 1) or nil
  it.loopEnd   = type(src.loopEnd) == "number" and clamp(src.loopEnd, 1, 1e9, 1) or nil
  it.on        = src.on ~= false
  it.keyLo     = clamp(src.keyLo, 0, Song.MAX_NOTE, 0)
  it.keyHi     = clamp(src.keyHi, 0, Song.MAX_NOTE, Song.MAX_NOTE)
  it.velLo     = clamp(src.velLo, 0, 127, 0)
  it.velHi     = clamp(src.velHi, 0, 127, 127)
  it.transpose = clamp(src.transpose, -48, 48, 0)
end

function Song.deserialize(str)
  local chunk, err
  if setfenv and loadstring then
    chunk, err = loadstring(str, "song")
    if chunk then setfenv(chunk, {}) end
  else
    chunk, err = load(str, "song", "t", {})
  end
  if not chunk then return nil, err end
  local ok, t = pcall(chunk)
  if not ok or type(t) ~= "table" then return nil, "not a song file" end

  local s = Song.new()
  s.patterns = {}
  s.name  = type(t.name) == "string" and t.name or "untitled"
  s.bpm   = clamp(t.bpm, 32, 255, 125)
  s.speed = clamp(t.speed, 1, 31, 6)
  s.step  = clamp(t.step, 0, 16, 1)

  s.order = {}
  if type(t.order) == "table" then
    for _, p in ipairs(t.order) do s.order[#s.order + 1] = clamp(p, 1, Song.MAX_PAT, 1) end
  end
  if #s.order == 0 then s.order = { 1 } end

  if type(t.instruments) == "table" then
    for i = 1, Song.MAX_INS do
      local src = t.instruments[i]
      if type(src) == "table" then
        local it = Song.newInstrument("square", "Empty")
        it.name    = type(src.name) == "string" and src.name or it.name
        readLayer(src, it)
        if type(src.layers) == "table" then
          for k = 2, Song.MAX_LAYERS do
            local ls = src.layers[k]
            if type(ls) == "table" then
              local ly = { }
              readLayer(ls, ly)
              it.layers = it.layers or {}
              it.layers[k] = ly
            end
          end
        end
        s.instruments[i] = it
      end
    end
  end

  if type(t.tracks) == "table" then
    for c = 1, Song.NUM_CH do
      local src = t.tracks[c]
      if type(src) == "table" then
        s.tracks[c] = {
          vol = clamp(src.vol, 0, 64, 64), pan = clamp(src.pan, -32, 32, 0),
          cut = clamp(src.cut, 0, 100, 100), res = clamp(src.res, 0, 100, 0), send = clamp(src.send, 0, 100, 0),
        }
      end
    end
  end
  if type(t.master) == "table" then
    s.master = { delay = clamp(t.master.delay, 1, 48, 3), fb = clamp(t.master.fb, 0, 95, 35), wet = clamp(t.master.wet, 0, 100, 70) }
  end

  if type(t.patterns) == "table" then
    for idx, src in pairs(t.patterns) do
      local i = tonumber(idx)
      if i and i >= 1 and i <= Song.MAX_PAT and type(src) == "table" then
        local p = Song.getPattern(s, floor(i))
        p.rows = clamp(src.rows, 1, Song.MAX_ROWS, 64)
        Song.ensureRows(p, p.rows)
        if type(src.cells) == "table" then
          for _, e in ipairs(src.cells) do
            local r, c = clamp(e.r, 0, Song.MAX_ROWS - 1, 0), clamp(e.c, 1, Song.NUM_CH, 1)
            local cell = Song.getCell(p, r, c)
            if e.n then cell.note = clamp(e.n, -1, Song.MAX_NOTE, nil) end
            if e.i then cell.ins = clamp(e.i, 1, Song.MAX_INS, nil) end
            if e.v then cell.vol = clamp(e.v, 0, 64, nil) end
            if FXSET[e.f] then cell.fx = e.f end
            if e.p then cell.fxp = clamp(e.p, 0, 255, 0) end
          end
        end
      end
    end
  end
  for _, p in ipairs(s.order) do Song.getPattern(s, p) end
  return s
end

return Song
