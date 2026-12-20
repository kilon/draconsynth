-- wav.lua : 16-bit stereo PCM WAV encoding (pure Lua)
local Wav = {}
local floor, char, concat = math.floor, string.char, table.concat

local function u32(n)
  return char(n % 256, floor(n / 256) % 256, floor(n / 65536) % 256, floor(n / 16777216) % 256)
end
local function u16(n) return char(n % 256, floor(n / 256) % 256) end

function Wav.header(rate, frames)
  local dataBytes = frames * 4
  return "RIFF" .. u32(36 + dataBytes) .. "WAVE"
      .. "fmt " .. u32(16) .. u16(1) .. u16(2) .. u32(rate) .. u32(rate * 4) .. u16(4) .. u16(16)
      .. "data" .. u32(dataBytes)
end

-- 16-bit mono WAV (recordings, edited samples)
function Wav.headerMono(rate, frames)
  local dataBytes = frames * 2
  return "RIFF" .. u32(36 + dataBytes) .. "WAVE"
      .. "fmt " .. u32(16) .. u16(1) .. u16(1) .. u32(rate) .. u32(rate * 2) .. u16(2) .. u16(16)
      .. "data" .. u32(dataBytes)
end

-- data: 1-based floats (Lua table or FFI array), n frames -> a whole mono WAV file as a string
function Wav.encodeMono(data, n, rate)
  local okF, ffi = pcall(require, "ffi")
  local function s16(v)
    v = v * 32767
    if v > 32767 then v = 32767 elseif v < -32768 then v = -32768 end
    return floor(v + 0.5)
  end
  if okF and ffi.abi("le") then
    local p = ffi.new("int16_t[?]", math.max(1, n))
    for i = 1, n do p[i - 1] = s16(data[i] or 0) end
    return Wav.headerMono(rate, n) .. ffi.string(p, n * 2)
  end
  local t = {}
  for i = 1, n do
    local v = s16(data[i] or 0)
    if v < 0 then v = v + 65536 end
    t[i] = char(v % 256, floor(v / 256))
  end
  return Wav.headerMono(rate, n) .. concat(t)
end

-- L, R: arrays of floats in -1..1
function Wav.encode(L, R, n)
  local t = {}
  for i = 1, n do
    local l = floor(L[i] * 32767 + 0.5)
    local r = floor(R[i] * 32767 + 0.5)
    if l < 0 then l = l + 65536 end
    if r < 0 then r = r + 65536 end
    t[i] = char(l % 256, floor(l / 256), r % 256, floor(r / 256))
  end
  return concat(t)
end

return Wav
