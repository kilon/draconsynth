-- love_stub.lua : a minimal fake LÖVE 11.5 so DraconSynth runs headless under plain LuaJIT.
-- Drawing calls do nothing; the filesystem is real (save dir = a temp folder, read falls back to gamedata).
-- Usage: local stub = dofile("tests/love_stub.lua")(gamedataDir, saveDir)

return function(GAME, SAVE)
  local function noop() end
  local function sh(cmd) local p = io.popen(cmd); local o = p:read("*a"); p:close(); return o end
  local function q(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
  -- a directory opens but cannot be read (EISDIR = 21): no "test -d" process per call (the tests call it a lot)
  local function isDir(p)
    local f = io.open(p, "rb")
    if not f then return false end
    local _, _, code = f:read(1)
    f:close()
    return code == 21
  end
  local function isFile(p) local f = io.open(p, "rb"); if f then f:close(); return not isDir(p) end return false end
  local function resolve(rel)
    if isFile(SAVE .. "/" .. rel) or isDir(SAVE .. "/" .. rel) then return SAVE .. "/" .. rel end
    if isFile(GAME .. "/" .. rel) or isDir(GAME .. "/" .. rel) then return GAME .. "/" .. rel end
    return nil
  end

  local stats = { draws = 0, queued = 0, quit = false }

  local function obj(t) return setmetatable(t or {}, { __index = function() return noop end }) end

  local function newFont(_, size)
    size = size or 12
    return obj({
      getWidth = function(_, s) return #tostring(s) * math.floor(size * 0.6) end,
      getHeight = function() return size + 2 end,
      getWrap = function(_, s, w) return w, { s } end,
    })
  end

  local graphics = setmetatable({
    newFont = newFont,
    newImage = function(path)
      if type(path) == "table" then return obj() end          -- from ImageData
      if not resolve(path) then error("no image " .. path) end
      return obj({ getHeight = function() return 64 end, getWidth = function() return 64 end,
                   getDimensions = function() return 64, 64 end })
    end,
    newCanvas = function() return obj() end,
    newQuad = function() return obj() end,
    newMesh = function() return obj() end,
    getDimensions = function() return love._winW or 1024, love._winH or 768 end,
    getWidth = function() return 1024 end,
    getHeight = function() return 768 end,
    getFont = function() return newFont(nil, 14) end,
    print = function() stats.draws = stats.draws + 1 end,
    printf = function() stats.draws = stats.draws + 1 end,
  }, { __index = function() return noop end })

  local ffiOk, ffi = pcall(require, "ffi")
  local function newSoundData(a, rate, bits, ch)
    if type(a) == "string" then
      -- decode a 16-bit PCM WAV, enough for tests
      local p = resolve(a)
      if not p then error("cannot open " .. a) end
      local f = io.open(p, "rb"); local s = f:read("*a"); f:close()
      if s:sub(1, 4) ~= "RIFF" then error("not a wav: " .. a) end
      local pos, nch, sr, data = 13, 1, 22050, ""
      while pos + 8 <= #s do
        local id = s:sub(pos, pos + 3)
        local b1, b2, b3, b4 = s:byte(pos + 4, pos + 7)
        local size = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
        if id == "fmt " then
          nch = s:byte(pos + 10) + s:byte(pos + 11) * 256
          local r1, r2, r3 = s:byte(pos + 12, pos + 14); sr = r1 + r2 * 256 + r3 * 65536
        elseif id == "data" then data = s:sub(pos + 8, pos + 7 + size) end
        pos = pos + 8 + size + (size % 2)
      end
      local frames = math.floor(#data / (2 * nch))
      return obj({
        getSampleRate = function() return sr end,
        getChannelCount = function() return nch end,
        getSampleCount = function() return frames end,
        getBitDepth = function() return 32 end, -- force the portable getSample path
        getSample = function(_, i, c)
          local o = (i * nch + ((c or 1) - 1)) * 2 + 1
          local lo, hi = data:byte(o, o + 1)
          local v = lo + hi * 256
          if v >= 32768 then v = v - 65536 end
          return v / 32768
        end,
      })
    end
    local n = a * (ch or 1)
    local buf = ffiOk and ffi.new("int16_t[?]", n) or {}
    return obj({
      getFFIPointer = ffiOk and function() return buf end or nil,
      setSample = noop, getSampleCount = function() return a end,
    })
  end

  local fs = {
    getSource = function() return "/nonexistent-dragonsynth-source" end, -- forces the save-dir path, like a fused .exe
    getSaveDirectory = function() return SAVE end,
    createDirectory = function(rel) os.execute("mkdir -p " .. q(SAVE .. "/" .. rel)); return true end,
    read = function(rel)
      local p = resolve(rel); if not p or isDir(p) then return nil, "not found" end
      local f = io.open(p, "rb"); local s = f:read("*a"); f:close(); return s, #s
    end,
    write = function(rel, data)
      local dir = (SAVE .. "/" .. rel):match("^(.*)/[^/]*$"); os.execute("mkdir -p " .. q(dir))
      local f = io.open(SAVE .. "/" .. rel, "wb"); if not f then return false end
      f:write(data); f:close(); return true
    end,
    getInfo = function(rel)
      local p = resolve(rel); if not p then return nil end
      if isDir(p) then return { type = "directory" } end
      local f, size = io.open(p, "rb"), nil
      if f then size = f:seek("end"); f:close() end
      return { type = "file", size = size }
    end,
    getDirectoryItems = function(rel)
      local seen, out = {}, {}
      for _, base in ipairs({ SAVE, GAME }) do
        local d = base .. "/" .. rel
        if isDir(d) then
          for name in sh("ls -1A " .. q(d)):gmatch("[^\n]+") do
            if not seen[name] then seen[name] = true; out[#out + 1] = name end
          end
        end
      end
      return out
    end,
    newFile = function(rel)
      local f
      return {
        open = function(_, mode)
          local p = mode == "r" and resolve(rel) or (SAVE .. "/" .. rel)
          if not p then return false end
          f = io.open(p, mode == "r" and "rb" or "wb"); return f ~= nil
        end,
        write = function(_, s) f:write(s) end,
        read = function(_, n) return f:read(n) end,
        seek = function(_, p) f:seek("set", p) end,
        getSize = function() local c = f:seek(); local s = f:seek("end"); f:seek("set", c); return s end,
        close = function() f:close() end,
      }
    end,
    remove = function(rel) return os.remove(SAVE .. "/" .. rel) ~= nil end,
  }

  local clock = 0
  love = {
    graphics = graphics,
    filesystem = fs,
    audio = setmetatable({
      newQueueableSource = function(rate, bits, chans, slots)
        -- always one buffer below the normal fill level (main.lua keeps 4 of the slots queued)
        return obj({ getFreeBufferCount = function() return (slots or 4) - 3 end, isPlaying = function() return true end,
                     queue = function() stats.queued = stats.queued + 1 end })
      end,
      newSource = function(file)
        local f = io.open(GAME .. "/" .. file, "rb")
        if not f then error("no such file: " .. file) end
        f:close()
        return obj({ play = function() stats.played = (stats.played or 0) + 1 end })
      end,
    }, { __index = function() return noop end }),
    sound = { newSoundData = newSoundData },
    -- mapPixel calls the function for every pixel and checks that it returns four real numbers
    image = { newImageData = function(w, h)
      return obj({ mapPixel = function(_, fn)
        for y = 0, h - 1 do for x = 0, w - 1 do
          local r, g, b, a = fn(x, y, 0, 0, 0, 0)
          for _, v in ipairs({ r, g, b, a }) do assert(v == v and v > -10 and v < 10, "pixel value") end
          assert(r and g and b and a and a >= 0 and a <= 1, "four channels, alpha 0..1")
        end end
      end })
    end },
    timer = { getTime = function() clock = clock + 0.001; return clock end, getDelta = function() return 1 / 60 end },
    event = { quit = function() stats.quit = true end },
    window = setmetatable({}, { __index = function() return noop end }),
    mouse = setmetatable({}, { __index = function() return noop end }),
    keyboard = { down = {}, isDown = function(...)
      for _, k in ipairs({ ... }) do if love.keyboard.down[k] then return true end end
      return false
    end },
    math = { noise = function(x) return (math.sin(x * 12.9898) * 43758.5453) % 1 end },
    system = { getOS = function() return "Linux" end },
    -- no love.thread: the sampler screen then uses its synchronous fallback
  }
  package.path = GAME .. "/?.lua;" .. package.path
  return stats
end
