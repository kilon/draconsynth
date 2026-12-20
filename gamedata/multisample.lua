-- multisample.lua : SFZ and SoundFont 2 (.sf2) loading for DraconSynth
-- Pure Lua. The host passes an "env" table:
--   env.readText(rel)       -> string or nil
--   env.openRead(rel)       -> { seek = function(pos), read = function(n) -> string, size = function() -> n, close = function() }
--   env.loadAudio(rel)      -> { data = array(1..len+1), len = n, rate = hz } or nil
--   env.ffi                 -> LuaJIT ffi module or nil (makes sample conversion much faster)
-- Regions use DraconSynth note numbers for "root" (48 = C-4 = MIDI 60) and MIDI numbers for lo/hi keys.

local MS = {}
local floor, min, max = math.floor, math.min, math.max

------------------------------------------------------------------ helpers

local function newArray(env, n)
  if env.ffi then return env.ffi.new("float[?]", n + 2) end
  return {}
end

-- 16-bit little endian PCM string -> float array (1-based, with guard at len+1)
function MS.int16ToArray(env, str, count)
  local data = newArray(env, count)
  if env.ffi then
    local p = env.ffi.cast("const int16_t*", str)
    for i = 0, count - 1 do data[i + 1] = p[i] / 32768 end
  else
    local byte = string.byte
    local i = 1
    for pos = 1, count * 2, 4096 do
      local chunk = str:sub(pos, min(count * 2, pos + 4095))
      for k = 1, #chunk - 1, 2 do
        local lo, hi = byte(chunk, k, k + 1)
        local v = lo + hi * 256
        if v >= 32768 then v = v - 65536 end
        data[i] = v / 32768
        i = i + 1
      end
    end
  end
  data[count + 1] = count > 0 and data[count] or 0
  return data
end

local NOTE_BASE = { c = 0, d = 2, e = 4, f = 5, g = 7, a = 9, b = 11 }

-- SFZ key: number or note name like c4 (= 60), f#3, db2
function MS.parseKey(v)
  if v == nil then return nil end
  local n = tonumber(v)
  if n then return floor(n) end
  local l, acc, oct = tostring(v):lower():match("^%s*([a-g])([#b]?)(%-?%d+)%s*$")
  if not l then return nil end
  local k = NOTE_BASE[l] + (acc == "#" and 1 or 0) - (acc == "b" and 1 or 0)
  return (tonumber(oct) + 1) * 12 + k
end

local function normPath(p)
  p = p:gsub("\\", "/")
  local out = {}
  for seg in p:gmatch("[^/]+") do
    if seg == ".." then
      if #out > 0 then out[#out] = nil end
    elseif seg ~= "." then
      out[#out + 1] = seg
    end
  end
  return table.concat(out, "/")
end
MS.normPath = normPath

------------------------------------------------------------------ SFZ

local function parseOpcodes(seg, t)
  local found = {}
  for s, key, e in seg:gmatch("()([%w_]+)=()") do found[#found + 1] = { s = s, key = key, e = e } end
  for i, f in ipairs(found) do
    local stop = found[i + 1] and (found[i + 1].s - 1) or #seg
    local val = seg:sub(f.e, stop):match("^%s*(.-)%s*$")
    t[f.key] = val
  end
end

-- returns list of merged opcode tables (one per region) and the control table
function MS.parseSFZ(text)
  text = text:gsub("/%*.-%*/", "")
  local control, global, master, group = {}, {}, {}, {}
  local cur = nil
  local regions = {}
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    line = line:gsub("\r", ""):gsub("//.*$", "")
    local pos = 1
    while true do
      local hs, he, name = line:find("<([%w_]+)>", pos)
      local seg = line:sub(pos, hs and (hs - 1) or #line)
      if cur and seg:find("=") then parseOpcodes(seg, cur) end
      if not hs then break end
      name = name:lower()
      if name == "control" then cur = control
      elseif name == "global" then global = {}; cur = global; master = {}; group = {}
      elseif name == "master" then master = {}; cur = master; group = {}
      elseif name == "group" then group = {}; cur = group
      elseif name == "region" then
        cur = {}
        regions[#regions + 1] = { own = cur, group = group, master = master, global = global }
      else cur = {} end
      pos = he + 1
    end
  end
  local out = {}
  for _, r in ipairs(regions) do
    local m = {}
    for _, src in ipairs({ r.global, r.master, r.group, r.own }) do
      for k, v in pairs(src) do m[k] = v end
    end
    out[#out + 1] = m
  end
  return out, control
end

function MS.loadSFZ(env, rel)
  local text = env.readText(rel)
  if not text then return nil, "cannot read " .. rel end
  local list, control = MS.parseSFZ(text)
  local dir = rel:match("^(.*)/[^/]*$") or ""
  local cache = {}
  local regions = {}
  local missing = 0
  for _, o in ipairs(list) do
    if o.sample and (o.trigger or "attack") == "attack" then
      local path = normPath((dir ~= "" and (dir .. "/") or "") .. (control.default_path or "") .. o.sample)
      local smp = cache[path]
      if smp == nil then smp = env.loadAudio(path) or false; cache[path] = smp end
      if smp then
        local key = MS.parseKey(o.key)
        local lo = MS.parseKey(o.lokey) or key or 0
        local hi = MS.parseKey(o.hikey) or key or 127
        local root = MS.parseKey(o.pitch_keycenter) or key or 60
        local tune = (tonumber(o.tune) or 0) + (tonumber(o.transpose) or 0) * 100
        local gain = 10 ^ ((tonumber(o.volume) or 0) / 20)
        local pan = (tonumber(o.pan) or 0) / 200
        local mode = o.loop_mode or o.loopmode
        local loop = mode == "loop_continuous" or mode == "loop_sustain"
        local ls = tonumber(o.loop_start or o.loopstart)
        local le = tonumber(o.loop_end or o.loopend)
        if loop then
          ls = ls and (floor(ls) + 1) or 1
          le = le and (floor(le) + 1) or smp.len
          le = min(le, smp.len)
          if le <= ls + 1 then loop = false end
        end
        regions[#regions + 1] = {
          lo = lo, hi = hi,
          lovel = tonumber(o.lovel) or 0, hivel = tonumber(o.hivel) or 127,
          root = root - 12, tune = tune, gain = gain, pan = pan,
          loop = loop, ls = ls, le = le, smp = smp, file = path,
        }
      else
        missing = missing + 1
      end
    end
  end
  if #regions == 0 then return nil, "no playable regions in " .. rel end
  return { regions = regions, missing = missing }
end

------------------------------------------------------------------ SF2

local function u16(s, i) local a, b = s:byte(i, i + 1); return a + b * 256 end
local function s16(s, i) local v = u16(s, i); if v >= 32768 then v = v - 65536 end; return v end
local function u32(s, i) local a, b, c, d = s:byte(i, i + 3); return a + b * 256 + c * 65536 + d * 16777216 end
local function cstr(s, i, n)
  local t = s:sub(i, i + n - 1)
  local z = t:find("\0", 1, true)
  if z then t = t:sub(1, z - 1) end
  return (t:gsub("%s+$", ""))
end
local function s8(b) if b >= 128 then return b - 256 end return b end

-- Reads the file structure (without sample data). Cached per file by the caller.
function MS.sf2Open(env, rel)
  local f = env.openRead(rel)
  if not f then return nil, "cannot open " .. rel end
  local size = f.size()
  f.seek(0)
  local hdr = f.read(12)
  if not hdr or #hdr < 12 or hdr:sub(1, 4) ~= "RIFF" or hdr:sub(9, 12) ~= "sfbk" then
    f.close(); return nil, rel .. " is not a SoundFont 2 file"
  end
  local pos = 12
  local smplOff, smplSize, pdta
  while pos + 8 <= size do
    f.seek(pos)
    local ch = f.read(8)
    if not ch or #ch < 8 then break end
    local id, csize = ch:sub(1, 4), u32(ch, 5)
    if id == "LIST" then
      local typ = f.read(4)
      if typ == "sdta" then
        local p, stop = pos + 12, pos + 8 + csize
        while p + 8 <= stop do
          f.seek(p)
          local sc = f.read(8)
          local sid, ssz = sc:sub(1, 4), u32(sc, 5)
          if sid == "smpl" then smplOff, smplSize = p + 8, ssz end
          p = p + 8 + ssz + (ssz % 2)
        end
      elseif typ == "pdta" then
        pdta = f.read(csize - 4)
      end
    end
    pos = pos + 8 + csize + (csize % 2)
  end
  f.close()
  if not smplOff or not pdta then return nil, rel .. ": missing sample or preset data" end

  local sub = {}
  local p = 1
  while p + 8 <= #pdta do
    local id, sz = pdta:sub(p, p + 3), u32(pdta, p + 4)
    sub[id] = pdta:sub(p + 8, p + 7 + sz)
    p = p + 8 + sz + (sz % 2)
  end
  for _, need in ipairs({ "phdr", "pbag", "pgen", "inst", "ibag", "igen", "shdr" }) do
    if not sub[need] then return nil, rel .. ": missing " .. need end
  end

  local sf = { rel = rel, smplOff = smplOff, smplSize = smplSize, presets = {}, phdr = {}, inst = {}, shdr = {} }
  local function recs(data, size) local n = floor(#data / size); return n end
  for i = 0, recs(sub.phdr, 38) - 1 do
    local o = i * 38 + 1
    sf.phdr[i + 1] = { name = cstr(sub.phdr, o, 20), program = u16(sub.phdr, o + 20), bank = u16(sub.phdr, o + 22), bag = u16(sub.phdr, o + 24) }
  end
  for i = 0, recs(sub.inst, 22) - 1 do
    local o = i * 22 + 1
    sf.inst[i + 1] = { name = cstr(sub.inst, o, 20), bag = u16(sub.inst, o + 20) }
  end
  for i = 0, recs(sub.shdr, 46) - 1 do
    local o = i * 46 + 1
    local d = sub.shdr
    sf.shdr[i + 1] = {
      name = cstr(d, o, 20), start = u32(d, o + 20), stop = u32(d, o + 24),
      ls = u32(d, o + 28), le = u32(d, o + 32), rate = u32(d, o + 36),
      pitch = d:byte(o + 40), corr = s8(d:byte(o + 41)), link = u16(d, o + 42), typ = u16(d, o + 44),
    }
  end
  sf.pbag, sf.pgen, sf.ibag, sf.igen = sub.pbag, sub.pgen, sub.ibag, sub.igen

  -- presets list (skip terminal EOP record), sorted by bank / program
  for i = 1, #sf.phdr - 1 do
    local ph = sf.phdr[i]
    sf.presets[#sf.presets + 1] = { idx = i, name = ph.name, bank = ph.bank, program = ph.program }
  end
  table.sort(sf.presets, function(a, b)
    if a.bank ~= b.bank then return a.bank < b.bank end
    return a.program < b.program
  end)
  return sf
end

-- generators of one zone -> table op -> { u, s, lo, hi }
local function zoneGens(gen, from, to)
  local z = {}
  for g = from, to - 1 do
    local o = g * 4 + 1
    if o + 3 > #gen then break end
    local op = u16(gen, o)
    z[op] = { u = u16(gen, o + 2), s = s16(gen, o + 2), lo = gen:byte(o + 2), hi = gen:byte(o + 3) }
  end
  return z
end

local function zones(bag, gen, first, last)
  local list = {}
  for b = first, last - 1 do
    local o = b * 4 + 1
    local g0 = u16(bag, o)
    local g1 = (o + 4 <= #bag) and u16(bag, o + 4) or floor(#gen / 4)
    list[#list + 1] = zoneGens(gen, g0, g1)
  end
  return list
end

local function val(z, g, op, default)
  local e = (z and z[op]) or (g and g[op])
  if e then return e.s end
  return default
end

local function range(z, g, op)
  local e = (z and z[op]) or (g and g[op])
  if e then return e.lo, e.hi end
  return 0, 127
end

-- Build playable regions for one preset (number in sf.presets order)
function MS.loadSF2Preset(env, sf, presetNum)
  local pr = sf.presets[presetNum] or sf.presets[1]
  if not pr then return nil, "no presets" end
  local ph, phNext = sf.phdr[pr.idx], sf.phdr[pr.idx + 1]
  local pz = zones(sf.pbag, sf.pgen, ph.bag, phNext.bag)
  local pglobal
  if pz[1] and not pz[1][41] then pglobal = table.remove(pz, 1) end

  local f = env.openRead(sf.rel)
  if not f then return nil, "cannot open " .. sf.rel end
  local cache = {}
  local regions = {}
  local totalSamples = 0
  for _, z in ipairs(pz) do
    local instIdx = z[41] and z[41].u
    local inst, instNext = sf.inst[(instIdx or -1) + 1], sf.inst[(instIdx or -1) + 2]
    if inst and instNext then
      local plo, phi = range(z, pglobal, 43)
      local pvlo, pvhi = range(z, pglobal, 44)
      local iz = zones(sf.ibag, sf.igen, inst.bag, instNext.bag)
      local iglobal
      if iz[1] and not iz[1][53] then iglobal = table.remove(iz, 1) end
      for _, zz in ipairs(iz) do
        local sid = zz[53] and zz[53].u
        local sh = sid and sf.shdr[sid + 1]
        if sh and sh.typ < 0x8000 and sh.typ ~= 2 then
          local klo, khi = range(zz, iglobal, 43)
          local vlo, vhi = range(zz, iglobal, 44)
          klo, khi = max(klo, plo), min(khi, phi)
          vlo, vhi = max(vlo, pvlo), min(vhi, pvhi)
          if klo <= khi and vlo <= vhi then
            local start = sh.start + val(zz, iglobal, 0, 0) + 32768 * val(zz, iglobal, 4, 0)
            local stop = sh.stop + val(zz, iglobal, 1, 0) + 32768 * val(zz, iglobal, 12, 0)
            local lstart = sh.ls + val(zz, iglobal, 2, 0) + 32768 * val(zz, iglobal, 45, 0)
            local lend = sh.le + val(zz, iglobal, 3, 0) + 32768 * val(zz, iglobal, 50, 0)
            local count = stop - start
            if count > 1 and start >= 0 and (start + count) * 2 <= sf.smplSize then
              local key = start .. ":" .. count
              local smp = cache[key]
              if not smp then
                local n = min(count, sh.rate * 20)
                f.seek(sf.smplOff + start * 2)
                local bytes = f.read(n * 2) or ""
                n = floor(#bytes / 2)
                smp = { data = MS.int16ToArray(env, bytes, n), len = n, rate = sh.rate }
                cache[key] = smp
                totalSamples = totalSamples + n
              end
              local root = val(zz, iglobal, 58, -1)
              if root < 0 or root > 127 then root = (sh.pitch <= 127) and sh.pitch or 60 end
              local tune = (val(zz, iglobal, 51, 0) + val(z, pglobal, 51, 0)) * 100
                + val(zz, iglobal, 52, 0) + val(z, pglobal, 52, 0) + sh.corr
              local att = val(zz, iglobal, 48, 0) + val(z, pglobal, 48, 0)
              local pan = (val(zz, iglobal, 17, 0) + val(z, pglobal, 17, 0)) / 1000
              if sh.typ == 4 then pan = 0 end -- left half of a stereo pair, played centred
              local mode = val(zz, iglobal, 54, 0)
              local loop = (mode == 1 or mode == 3)
              local ls, le = lstart - start + 1, lend - start
              if loop and (ls < 1 or le > smp.len or le <= ls + 1) then loop = false end
              regions[#regions + 1] = {
                lo = klo, hi = khi, lovel = vlo, hivel = vhi,
                root = root - 12, tune = tune, gain = 10 ^ (-max(0, att) / 200), pan = pan,
                loop = loop, ls = ls, le = le, smp = smp,
              }
            end
          end
        end
      end
    end
  end
  f.close()
  if #regions == 0 then return nil, "preset has no playable samples" end
  return { regions = regions, name = pr.name, samples = totalSamples }
end

return MS
