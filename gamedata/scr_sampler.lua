-- scr_sampler.lua : control Dragon Sampler (on your computer) over Wi-Fi,
-- record multi-samples from a hardware synth and download them into samples/
local A = require("app")
local Song = require("song")
local json = require("json")

local S = {}
local floor, min, max = math.floor, math.min, math.max
local clamp = Song.clamp

local PORT = 8790
local BEACON = 47800

S.col, S.sel, S.libSel = 1, 1, 1
S.hosts = {}          -- discovered { ip, port, name, seen }
S.hostSel = 1
S.octet = 4
S.connected = false
S.host = nil          -- "ip:port" in use
S.info = nil
S.st = nil
S.library = {}
S.test = nil
S.pending = {}        -- request id -> handler
S.nextId = 1
S.pollT = 0
S.download = nil
S.autoFetch = nil

local VEL_LAYERS = { { 100 }, { 64, 127 }, { 40, 80, 127 }, { 32, 64, 96, 127 } }

S.cfg = {
  midi = 1, midi_channel = 1, audio = 1, inputs = "1-2", samplerate = 44100,
  low = 36, high = 96, step = 3, vel = 1, hold = 2.0, release = 1.5,
  program = -1, bank_msb = -1, bank_lsb = -1, loop = false, write_sf2 = true,
}

------------------------------------------------------------------ networking

local perform
local useThread = false

local function netInit()
  if S.netReady then return end
  S.netReady = true
  if love.thread and love.thread.newThread then
    local ok, th = pcall(love.thread.newThread, "netthread.lua")
    if ok and th then
      S.thread = th
      th:start("thread")
      S.reqCh = love.thread.getChannel("dragon_net_req")
      S.resCh = love.thread.getChannel("dragon_net_res")
      useThread = true
    end
  end
  if not useThread then perform = require("netthread") end
  -- discovery socket
  local ok, socket = pcall(require, "socket")
  if ok and socket then
    local udp = socket.udp()
    if udp then
      udp:settimeout(0)
      pcall(function() udp:setoption("reuseaddr", true) end)
      if udp:setsockname("*", BEACON) then S.udp = udp end
    end
  end
end

local function request(method, path, body, handler, saveTo, timeout)
  if not S.host then return end
  local id = S.nextId
  S.nextId = id + 1
  S.pending[id] = handler or function() end
  local r = { id = id, method = method, url = "http://" .. S.host .. path, body = body and json.encode(body) or nil,
              saveTo = saveTo, timeout = timeout }
  if useThread then S.reqCh:push(r)
  else
    local res = perform(r)
    S.results = S.results or {}
    S.results[#S.results + 1] = res
  end
  return id
end

local function busy() return next(S.pending) ~= nil end

local function midiName(n) return Song.noteName(n - 12) end

local function cfgJSON()
  local c = S.cfg
  local info = S.info or {}
  local midi = info.midi_outputs and info.midi_outputs[c.midi] or ""
  local audio = info.audio_inputs and info.audio_inputs[c.audio] and info.audio_inputs[c.audio].name or ""
  return {
    name = "", midi_out = midi, midi_channel = c.midi_channel, audio_in = audio, input_channels = c.inputs,
    samplerate = c.samplerate, low_note = c.low, high_note = c.high, step = c.step,
    velocities = VEL_LAYERS[c.vel], hold = c.hold, release = c.release, program = c.program,
    bank_msb = c.bank_msb, bank_lsb = c.bank_lsb, loop = c.loop, write_sf2 = c.write_sf2,
  }
end

local function fetchLibrary()
  request("GET", "/api/library", nil, function(res)
    if res.ok then
      local t = json.decode(res.body)
      S.library = (t and t.items) or {}
      S.libSel = min(max(1, S.libSel), max(1, #S.library))
      if S.autoFetch then
        for i, it in ipairs(S.library) do
          if it.name == S.autoFetch then S.autoFetch = nil; S.libSel = i; S.startDownload(it) end
        end
      end
    end
  end)
end

local function applyInfo(info)
  S.info = info
  local cfg = info.config or {}
  if info.midi_outputs then
    for i, n in ipairs(info.midi_outputs) do if n == cfg.midi_out then S.cfg.midi = i end end
    S.cfg.midi = min(S.cfg.midi, max(1, #info.midi_outputs))
  end
  if info.audio_inputs then
    for i, d in ipairs(info.audio_inputs) do if d.name == cfg.audio_in then S.cfg.audio = i end end
    S.cfg.audio = min(S.cfg.audio, max(1, #info.audio_inputs))
  end
  for _, k in ipairs({ "midi_channel", "samplerate", "step", "hold", "release", "program", "bank_msb", "bank_lsb", "loop", "write_sf2" }) do
    if cfg[k] ~= nil then S.cfg[k] = cfg[k] end
  end
  if cfg.low_note then S.cfg.low = cfg.low_note end
  if cfg.high_note then S.cfg.high = cfg.high_note end
  if cfg.input_channels then S.cfg.inputs = cfg.input_channels end
  if type(cfg.velocities) == "table" then S.cfg.vel = clamp(#cfg.velocities, 1, #VEL_LAYERS, 1) end
end

function S.connect(hostport)
  netInit()
  S.host = hostport
  S.connected = false
  S.info = nil
  S.pending = {}
  A.say("Connecting to " .. hostport .. " ...")
  request("GET", "/api/info", nil, function(res)
    if res.ok then
      local info = json.decode(res.body)
      if info and info.app == "Dragon Sampler" then
        S.connected = true
        applyInfo(info)
        A.settings.ip = hostport:match("^([^:]+)")
        A.saveSettings()
        A.say("Connected to " .. (info.host or hostport))
        fetchLibrary()
        return
      end
    end
    A.say("No Dragon Sampler at " .. hostport .. " (" .. tostring(res.err) .. ")")
  end)
end

function S.startDownload(item)
  for _, f in ipairs(item.files) do
    if f:find("%.%.") then A.say("Refusing unsafe file name " .. f); return end
  end
  S.download = { item = item, idx = 0, ok = 0, failed = 0 }
  S.nextFile()
end

local function urlEncode(s)
  return (s:gsub("[^%w%-_%./~]", function(c) return string.format("%%%02X", c:byte()) end))
end

function S.nextFile()
  local d = S.download
  d.idx = d.idx + 1
  local f = d.item.files[d.idx]
  if not f then return S.finishDownload() end
  local dir = f:match("^(.*)/[^/]*$")
  A.mkdirs("samples" .. (dir and ("/" .. dir) or ""))
  request("GET", "/files/" .. urlEncode(f), nil, function(res)
    if res.ok then d.ok = d.ok + 1 else d.failed = d.failed + 1 end
    S.nextFile()
  end, A.absPath("samples/" .. f), 60)
end

function S.finishDownload()
  local d = S.download
  S.download = nil
  if d.failed > 0 then A.say(string.format("Download finished with %d errors", d.failed)) end
  -- pick the file to play: .sfz, then .sf2, then a single sample
  local pick, kind
  for _, f in ipairs(d.item.files) do if f:lower():match("%.sfz$") then pick, kind = f, "multi" end end
  if not pick then for _, f in ipairs(d.item.files) do if f:lower():match("%.sf2$") then pick, kind = f, "multi" end end end
  if not pick then for _, f in ipairs(d.item.files) do if f:lower():match("%.wav$") or f:lower():match("%.ogg$") or f:lower():match("%.flac$") then pick, kind = f, "sample" end end end
  if not pick then A.say("Downloaded " .. d.item.name); return end
  -- first empty instrument slot, otherwise the current one
  local slot = A.ins
  for i, it in ipairs(A.song.instruments) do
    if it.name == "Empty" then slot = i; break end
  end
  A.edit()
  local it = A.song.instruments[slot]
  A.forgetFile(pick)
  if kind == "multi" then
    require("scr_instr").assignMulti(it, pick)
    it.vol, it.a, it.d, it.s, it.r, it.sweep = 56, 0, 200, 100, 300, 0
  else
    it.wave, it.sample, it.name = "sample", pick, (pick:match("([^/]+)$"):gsub("%.%w+$", "")):sub(1, 16)
    it.vol, it.a, it.d, it.s, it.r, it.sweep = 56, 0, 200, 100, 300, 0
  end
  A.ins = slot
  A.say(string.format("Downloaded %s (%d files) -> instrument %02d", d.item.name, d.ok, slot))
end

------------------------------------------------------------------ rows

local function cycleList(n, cur, d) if n < 1 then return 1 end return (cur - 1 + d) % n + 1 end

local function inputOptions()
  local opts = {}
  local info = S.info
  local dev = info and info.audio_inputs and info.audio_inputs[S.cfg.audio]
  local n = dev and dev.channels or 2
  for c = 1, n - 1, 2 do opts[#opts + 1] = c .. "-" .. (c + 1) end
  for c = 1, n do opts[#opts + 1] = tostring(c) end
  return opts
end

local function estimate()
  local c = S.cfg
  local notes = floor((c.high - c.low) / max(1, c.step)) + 1
  local total = notes * #VEL_LAYERS[c.vel] * (c.hold + c.release + 0.25)
  return notes * #VEL_LAYERS[c.vel], total
end

local ROWS
ROWS = {
  { label = "Computer", value = function()
      if S.connected then return (S.info and S.info.host or "?") .. "  " .. S.host end
      if #S.hosts > 0 then local h = S.hosts[S.hostSel]; return "found: " .. h.name .. " " .. h.ip end
      return "searching Wi-Fi..."
    end,
    change = function(d) if #S.hosts > 0 then S.hostSel = cycleList(#S.hosts, S.hostSel, d) end end,
    action = function()
      if #S.hosts > 0 then local h = S.hosts[S.hostSel]; S.connect(h.ip .. ":" .. h.port)
      else A.say("No computer found yet - start dragon_sampler.py, or set the address below") end
    end },
  { label = "Manual address", kind = "ip", value = function() return A.settings.ip end,
    change = function(d) S.octet = clamp(S.octet + d, 1, 4, 4) end,
    adjust = function(d)
      local o = {}
      for n in A.settings.ip:gmatch("%d+") do o[#o + 1] = tonumber(n) end
      while #o < 4 do o[#o + 1] = 0 end
      o[S.octet] = (o[S.octet] + d) % 256
      A.settings.ip = table.concat(o, ".", 1, 4)
    end,
    action = function() S.connect(A.settings.ip .. ":" .. PORT) end },
  { label = "MIDI output", value = function()
      local l = S.info and S.info.midi_outputs or {}
      return l[S.cfg.midi] or "(none)"
    end, change = function(d) S.cfg.midi = cycleList(#(S.info and S.info.midi_outputs or {}), S.cfg.midi, d) end },
  { label = "MIDI channel", value = function() return S.cfg.midi_channel end,
    change = function(d) S.cfg.midi_channel = clamp(S.cfg.midi_channel + d, 1, 16, 1) end },
  { label = "Audio input", value = function()
      local l = S.info and S.info.audio_inputs or {}
      return l[S.cfg.audio] and l[S.cfg.audio].name or "(none)"
    end, change = function(d) S.cfg.audio = cycleList(#(S.info and S.info.audio_inputs or {}), S.cfg.audio, d) end },
  { label = "Input channels", value = function() return S.cfg.inputs end,
    change = function(d)
      local opts = inputOptions()
      local i = 1
      for k, v in ipairs(opts) do if v == S.cfg.inputs then i = k end end
      S.cfg.inputs = opts[cycleList(#opts, i, d)]
    end },
  { label = "Sample rate", value = function() return S.cfg.samplerate end,
    change = function() S.cfg.samplerate = S.cfg.samplerate == 44100 and 48000 or 44100 end },
  { label = "Lowest note", value = function() return midiName(S.cfg.low) end,
    change = function(d, big) S.cfg.low = clamp(S.cfg.low + d * (big and 12 or 1), 0, S.cfg.high, 36) end },
  { label = "Highest note", value = function() return midiName(S.cfg.high) end,
    change = function(d, big) S.cfg.high = clamp(S.cfg.high + d * (big and 12 or 1), S.cfg.low, 127, 96) end },
  { label = "Sample every", value = function() return S.cfg.step .. " semitone" .. (S.cfg.step > 1 and "s" or "") end,
    change = function(d) S.cfg.step = clamp(S.cfg.step + d, 1, 12, 3) end },
  { label = "Velocity layers", value = function() return table.concat(VEL_LAYERS[S.cfg.vel], " ") end,
    change = function(d) S.cfg.vel = clamp(S.cfg.vel + d, 1, #VEL_LAYERS, 1) end },
  { label = "Hold note (s)", value = function() return string.format("%.1f", S.cfg.hold) end,
    change = function(d, big) S.cfg.hold = clamp(floor(S.cfg.hold * 10 + 0.5) + d * (big and 10 or 1), 1, 200, 20) / 10 end },
  { label = "Release tail (s)", value = function() return string.format("%.1f", S.cfg.release) end,
    change = function(d, big) S.cfg.release = clamp(floor(S.cfg.release * 10 + 0.5) + d * (big and 10 or 1), 1, 100, 15) / 10 end },
  { label = "Program change", value = function() return S.cfg.program < 0 and "don't send" or string.format("%03d", S.cfg.program + 1) end,
    change = function(d, big) S.cfg.program = clamp(S.cfg.program + d * (big and 10 or 1), -1, 127, -1) end },
  { label = "Bank MSB / LSB", value = function()
      local function f(v) return v < 0 and "-" or tostring(v) end
      return f(S.cfg.bank_msb) .. " / " .. f(S.cfg.bank_lsb)
    end,
    change = function(d, big)
      if big then S.cfg.bank_lsb = clamp(S.cfg.bank_lsb + d, -1, 127, -1)
      else S.cfg.bank_msb = clamp(S.cfg.bank_msb + d, -1, 127, -1) end
    end },
  { label = "Find sustain loops", value = function() return S.cfg.loop and "ON" or "OFF" end,
    change = function() S.cfg.loop = not S.cfg.loop end },
  { label = "Also make .sf2", value = function() return S.cfg.write_sf2 and "ON" or "OFF" end,
    change = function() S.cfg.write_sf2 = not S.cfg.write_sf2 end },
  { label = "TEST NOTE", button = true, value = function()
      if S.test then return S.test end
      return "plays a note, shows the level"
    end,
    action = function()
      if not S.connected then A.say("Connect first"); return end
      S.test = "playing..."
      request("POST", "/api/test", cfgJSON(), function(res)
        local t = res.ok and json.decode(res.body)
        if t and t.ok then
          S.test = string.format("%s peak %.1f dB%s", t.note or "", t.peak_db or -120,
            t.clipped and "  CLIPPING - turn the synth down" or ((t.peak_db or -120) < -40 and "  very quiet" or "  good"))
        else
          S.test = "failed: " .. tostring(t and t.error or res.err)
        end
      end, nil, 15)
    end },
  { label = "START SAMPLING", button = true, value = function()
      local n, secs = estimate()
      if S.st and S.st.state == "running" then return "running - press A to stop" end
      return string.format("%d samples, about %d:%02d", n, floor(secs / 60), floor(secs) % 60)
    end,
    action = function()
      if not S.connected then A.say("Connect first"); return end
      if S.st and S.st.state == "running" then
        request("POST", "/api/stop", {}, function() A.say("Stopping...") end)
        return
      end
      request("POST", "/api/start", cfgJSON(), function(res)
        local t = res.ok and json.decode(res.body)
        if t and t.ok then S.watching = true; A.say("Sampling started")
        else A.say("Could not start: " .. tostring(t and t.error or res.err)) end
      end)
    end },
}

------------------------------------------------------------------ update (runs on every screen)

function S.update(dt)
  if not S.netReady then return end
  -- discovery beacons
  if S.udp then
    for _ = 1, 8 do
      local data, ip, port = S.udp:receivefrom()
      if not data then break end
      local ver, hport, name = data:match("^DRAGONSAMPLER (%S+) (%d+) (.+)$")
      if ver then
        local found
        for _, h in ipairs(S.hosts) do if h.ip == ip and h.port == tonumber(hport) then found = h end end
        if not found then
          found = { ip = ip, port = tonumber(hport), name = name }
          S.hosts[#S.hosts + 1] = found
          if not S.connected and not S.host then S.connect(ip .. ":" .. hport) end
        end
        found.seen = love.timer.getTime()
      end
    end
  end
  -- responses
  local list = {}
  if useThread then
    while true do
      local r = S.resCh:pop()
      if not r then break end
      list[#list + 1] = r
    end
  elseif S.results then
    list, S.results = S.results, nil
  end
  for _, r in ipairs(list) do
    local h = S.pending[r.id]
    S.pending[r.id] = nil
    if h then h(r) end
  end
  -- status polling
  if S.connected and not S.download then
    S.pollT = S.pollT - dt
    if S.pollT <= 0 and not busy() then
      S.pollT = (A.screen == "sampler" or S.watching) and 0.6 or 3
      request("GET", "/api/status", nil, function(res)
        if not res.ok then
          S.fails = (S.fails or 0) + 1
          if S.fails >= 3 then S.connected = false; A.say("Lost connection to the computer") end
          return
        end
        S.fails = 0
        local st = json.decode(res.body)
        if not st then return end
        local was = S.st and S.st.state
        S.st = st
        if S.watching and st.state ~= "running" and was == "running" then
          S.watching = false
          if st.state == "done" and st.result ~= "" then
            A.say("Sampling finished - downloading " .. st.result)
            S.autoFetch = st.result
          end
          fetchLibrary()
        end
      end)
    end
  end
end

------------------------------------------------------------------ input

function S.enter() netInit() end

function S.press(b)
  if b == "l1" or b == "r1" then S.col = 3 - S.col; return end
  if b == "start" then A.toggleSong(); return end
  if S.col == 1 then
    if b == "a" then A.aUsed = false end
    if b == "y" and ROWS[S.sel].action then ROWS[S.sel].action() end
  else
    if b == "a" then
      local it = S.library[S.libSel]
      if it and not S.download then S.startDownload(it) end
    elseif b == "y" then
      if S.connected then fetchLibrary(); A.say("Refreshing library") end
    end
  end
end

function S.release(b)
  if b == "a" and S.col == 1 and not A.aUsed then
    local row = ROWS[S.sel]
    if row.action then row.action() end
  end
end

function S.dir(d)
  if S.col == 2 then
    if d == "up" then S.libSel = max(1, S.libSel - 1)
    elseif d == "down" then S.libSel = min(max(1, #S.library), S.libSel + 1) end
    return
  end
  local row = ROWS[S.sel]
  if A.held.a and row.adjust and (d == "up" or d == "down") then
    row.adjust(d == "up" and 1 or -1); A.aUsed = true; return
  end
  if d == "up" then S.sel = (S.sel - 2) % #ROWS + 1
  elseif d == "down" then S.sel = S.sel % #ROWS + 1
  elseif row.change then
    row.change(d == "right" and 1 or -1, A.held.a)
    if A.held.a then A.aUsed = true end
  end
end

S.help = {
  "Up/down: choose   left/right: change (hold A = bigger)   A: connect / test / start   L1/R1: settings / library",
  "Manual address: left/right picks a number, hold A + up/down changes it, tap A connects   Library: A download, Y refresh",
}

------------------------------------------------------------------ draw

function S.draw()
  local lg = love.graphics
  local C = A.COL
  A.box(14, 76, 556, A.H - 136, "AUTOSAMPLER  -  hardware synth -> multi-sample", S.col == 1)
  lg.setFont(A.small)
  local rh = 29
  for i, row in ipairs(ROWS) do
    local y = 102 + (i - 1) * rh
    local sel = S.col == 1 and i == S.sel
    if row.button then
      lg.setColor(sel and C.cursor or C.accent2)
      lg.rectangle("fill", 22, y - 3, 170, rh - 4)
      lg.setColor(sel and C.dark or C.text)
      lg.print(row.label, 32, y + 4)
    else
      if sel then lg.setColor(C.cursor); lg.rectangle("fill", 22, y - 3, 540, rh - 4) end
      lg.setColor(sel and C.dark or C.dim)
      lg.print(row.label, 32, y + 4)
    end
    local v = tostring(row.value())
    if row.kind == "ip" then
      local parts = {}
      for n in v:gmatch("%d+") do parts[#parts + 1] = n end
      local x = 220
      for k = 1, #parts do
        local txt = parts[k] .. (k < #parts and "." or "")
        lg.setColor(sel and (k == S.octet and C.accent2 or C.dark) or (k == S.octet and C.accent or C.text))
        lg.setFont(A.font)
        lg.print(txt, x, y + 2)
        x = x + A.font:getWidth(txt)
      end
      lg.setFont(A.small)
    else
      lg.setColor((sel and not row.button) and C.dark or C.text)
      lg.setFont(A.font)
      lg.print(v:sub(1, 36), row.button and 206 or 220, y + 2)
      lg.setFont(A.small)
    end
  end

  -- status panel
  A.box(582, 76, 422, 286, "STATUS", false)
  local st = S.st
  lg.setFont(A.font)
  local stateTxt = not S.connected and "not connected" or (st and st.state or "...")
  lg.setColor(S.connected and C.cursor or C.red)
  lg.print(string.upper(stateTxt), 598, 106)
  lg.setColor(C.text)
  if st then
    lg.print(st.note ~= "" and ("Note: " .. st.note) or "", 790, 106)
    lg.setColor(C.dark); lg.rectangle("fill", 598, 134, 390, 16)
    lg.setColor(C.accent); lg.rectangle("fill", 598, 134, 390 * (st.progress or 0), 16)
    -- input level meter
    local db = st.peak_db or -120
    local f = max(0, min(1, (db + 60) / 60))
    lg.setColor(C.dark); lg.rectangle("fill", 598, 158, 390, 10)
    lg.setColor(db > -1 and C.red or C.good); lg.rectangle("fill", 598, 158, 390 * f, 10)
    lg.setFont(A.small); lg.setColor(C.dim)
    lg.print(string.format("last peak %.1f dB", db), 598, 172)
    local log = st.log or {}
    for k = max(1, #log - 7), #log do
      lg.setColor(k == #log and C.text or C.dim)
      lg.print(tostring(log[k]):sub(1, 60), 598, 192 + (k - max(1, #log - 7)) * 19)
    end
  else
    lg.setFont(A.small); lg.setColor(C.dim)
    local help = {
      "1. On your computer run:  python3 dragon_sampler.py",
      "2. Brick and computer on the same Wi-Fi network.",
      "3. Synth MIDI (USB) -> computer, synth audio out ->",
      "   your audio interface inputs.",
      "The computer is found automatically; if not, type",
      "its address in 'Manual address' and press A.",
    }
    for k, l in ipairs(help) do lg.print(l, 598, 134 + (k - 1) * 20) end
  end

  -- library
  A.box(582, 374, 422, A.H - 434, "LIBRARY ON COMPUTER  (A: download)", S.col == 2)
  lg.setFont(A.font)
  if S.download then
    local d = S.download
    lg.setColor(C.cursor)
    lg.print(string.format("Downloading %s  %d/%d", d.item.name, d.idx, #d.item.files), 598, 402)
    lg.setColor(C.dark); lg.rectangle("fill", 598, 426, 390, 12)
    lg.setColor(C.accent); lg.rectangle("fill", 598, 426, 390 * (d.idx - 1) / max(1, #d.item.files), 12)
  end
  local top = S.download and 448 or 402
  local nVis = floor((A.H - 70 - top) / 24)
  local first = max(1, min(S.libSel - floor(nVis / 2), #S.library - nVis + 1))
  for i = first, min(#S.library, first + nVis - 1) do
    local it = S.library[i]
    local y = top + (i - first) * 24
    local sel = S.col == 2 and i == S.libSel
    if sel then lg.setColor(C.cursor); lg.rectangle("fill", 590, y - 2, 406, 22) end
    lg.setColor(sel and C.dark or C.text)
    lg.print(it.name:sub(1, 30), 600, y)
    lg.setColor(sel and C.dark or C.dim)
    lg.print(string.format("%5.1f MB", (it.bytes or 0) / 1048576), 900, y)
  end
  if #S.library == 0 then
    lg.setFont(A.small); lg.setColor(C.dim)
    lg.print(S.connected and "Empty. Sample something, or copy .sf2 / .sfz folders" or "Connect to see instruments on your computer", 598, top)
    if S.connected then lg.print("into the DragonLibrary folder on your computer.", 598, top + 18) end
  end
end

return S
