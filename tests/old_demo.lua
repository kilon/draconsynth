-- tests/old_demo.lua : the small 2-pattern song that was DraconSynth's first demo; the tests use it as a fixture.
-- (The demo songs users see are in gamedata/demos, written by tools/make_demos.lua.)
return function(Song)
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
end
