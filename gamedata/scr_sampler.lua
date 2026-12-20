-- scr_sampler.lua : control Dragon Sampler (on your computer) over Wi-Fi,
-- record multi-samples from a hardware synth and download them into samples/
local A = require("app")
local Song = require("song")
local json = require("json")
local W = require("widgets")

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
    it.osc, it.wave, it.sample, it.name = "sample", "sample", pick, (pick:match("([^/]+)$"):gsub("%.%w+$", "")):sub(1, 16)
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
  if b == "l1" or b == "r1" then S.statusPage = false; S.col = 3 - S.col; return end
  if b == "start" then A.toggleSong(); return end
  if S.col == 1 then
    if b == "a" then A.aUsed = false end
  else
    if b == "a" then
      local it = S.library[S.libSel]
      if it and not S.download then S.startDownload(it) end
    end
  end
end

-- settings: left/right choose, up/down change (no edit mode); A runs a button; B = back
S.editing = false
function S.release(b)
  if b == "a" and S.col == 1 and not A.aUsed then
    local row = ROWS[S.sel]
    if row.action then row.action() end       -- values change with up/down
  elseif b == "b" and not A.held.a then
    if S.editing then S.editing = false; A.say("Edit mode off")
    elseif S.col == 2 then S.col = 1
    else A.goScreen("pattern") end
  end
end

function S.dir(d)
  if S.statusPage then return end    -- Brick layout, STATUS page: nothing to choose there
  if S.col == 2 then
    if d == "up" then S.libSel = max(1, S.libSel - 1)
    elseif d == "down" then S.libSel = min(max(1, #S.library), S.libSel + 1) end
    return
  end
  local row = ROWS[S.sel]
  -- left/right: previous / next setting; up/down: change it
  -- the manual address: up/down change the chosen number, hold A + left/right picks the number
  if row.adjust then
    if d == "up" or d == "down" then row.adjust(d == "up" and 1 or -1); return end
    if A.held.a then row.change(d == "right" and 1 or -1); A.aUsed = true; return end
  end
  if d == "left" then S.sel = (S.sel - 2) % #ROWS + 1
  elseif d == "right" then S.sel = S.sel % #ROWS + 1
  elseif row.change then
    row.change(d == "up" and 1 or -1, A.held.a)
    if A.held.a then A.aUsed = true end
  end
end

S.mouseHelp = "Mouse: click a button to run it   < > or wheel: change (Shift: bigger)   IP: click a number, wheel changes it   library: double-click downloads"

S.help = {
  "left/right: choose   up/down: change a setting (IP: hold A + left/right picks the number)   A: run a button   B: back   L1/R1: settings / library",
  "Manual address: A, then up/down change the number, hold A + left/right picks the number   Library: up/down + A download   Y: menu (refresh, test, start)",
}

------------------------------------------------------------------ draw

local function rowHandlers(i, row)
  return {
    click = function(b, _, _, double)
      S.col, S.sel = 1, i
      if b == 1 and row.action and (row.button or double) then row.action() end
    end,
    wheel = function(dy)
      S.col, S.sel = 1, i
      if row.adjust then row.adjust(dy * (A.shiftDown() and 10 or 1))
      elseif row.change then row.change(dy, A.shiftDown()) end
    end,
  }
end

local function drawSettings()
  local lg = love.graphics
  local C = A.COL
  W.panel(14, 76, 556, A.H - 136, "AUTO SAMPLER  -  hardware synth -> multi-sample")
  if S.col == 1 then lg.setColor(C.accent[1], C.accent[2], C.accent[3], 0.7); lg.rectangle("line", 12.5, 74.5, 559, A.H - 133, 5, 5) end
  local rh = 29
  local n = 0
  local buttons = {}
  for i, row in ipairs(ROWS) do
    if row.button then
      buttons[#buttons + 1] = i
    else
      local y = 102 + n * rh
      n = n + 1
      local sel = S.col == 1 and i == S.sel
      A.hit(22, y - 3, 540, rh - 4, rowHandlers(i, row))
      lg.setFont(A.small)
      lg.setColor(sel and C.cursor or C.text)
      lg.print(row.label, 32, y + 4)
      if sel then lg.setColor(C.cursor); lg.polygon("fill", 22, y + 4, 22, y + 14, 28, y + 9) end
      local v = tostring(row.value())
      if row.kind == "ip" then
        -- address: the selected number is shown inverted, click a number to pick it
        W.lcdStrip(222, y - 2, 300, 26, "", false)
        lg.setFont(A.font)
        local x = 230
        local k = 0
        for part in v:gmatch("%d+") do
          k = k + 1
          local kk = k
          local txt = part .. (k < 4 and "." or "")
          local tw = A.font:getWidth(part)
          if k == S.octet then
            lg.setColor(0.06, 0.11, 0.03); lg.rectangle("fill", x - 2, y + 1, tw + 4, 20)
            lg.setColor(0.55, 0.68, 0.20)
          else
            lg.setColor(0.06, 0.11, 0.03)
          end
          lg.print(part, x, y + 2)
          lg.setColor(0.06, 0.11, 0.03); lg.print(k < 4 and "." or "", x + tw, y + 2)
          A.hit(x - 2, y - 3, A.font:getWidth(txt) + 2, rh - 4, {
            click = function(b, _, _, double)
              S.col, S.sel, S.octet = 1, i, kk
              if b == 1 and double then row.action() end
            end,
            wheel = function(dy) S.col, S.sel, S.octet = 1, i, kk; row.adjust(dy * (A.shiftDown() and 10 or 1)) end,
          })
          x = x + A.font:getWidth(txt)
        end
      else
        W.lcdStrip(222, y - 2, 300, 26, v, false)
      end
      -- hardware step buttons (manual address: change the selected number)
      for d = -1, 1, 2 do
        local bx = d < 0 and 196 or 526
        W.stepButton(bx, y - 1, 22, 24, d, false)
        local fn = function()
          S.col, S.sel = 1, i
          if row.adjust then row.adjust(d * (A.shiftDown() and 10 or 1)) elseif row.change then row.change(d, A.shiftDown()) end
        end
        A.hit(bx, y - 1, 22, 24, { click = function(b) if b == 1 then fn() end end, repeatFn = fn })
      end
    end
  end
  -- big action buttons
  local by = 102 + n * rh + 14
  for k, i in ipairs(buttons) do
    local row = ROWS[i]
    local bx, bw = 26 + (k - 1) * 272, 260
    local running = S.st and S.st.state == "running"
    local on = (k == 2 and running) or (k == 1 and S.test == "playing...")
    W.ledButton(bx, by, bw, 40, row.label, on, { selected = S.col == 1 and S.sel == i })
    A.hit(bx, by, bw, 40, rowHandlers(i, row))
    lg.setFont(A.small); lg.setColor(C.dim)
    local v = tostring(row.value())
    while #v > 1 and A.small:getWidth(v) > bw do v = v:sub(1, -2) end
    lg.print(v, bx + 4, by + 46)
  end
end

local function drawStatus(x, y, w, h)
  local col = W.AMBER
  local st = S.st
  W.crt(x or 582, y or 76, w or (422 + A.extraW()), h or 290, "STATUS", col, function(w, h)
    local lg = love.graphics
    local stateTxt = not S.connected and "NOT CONNECTED" or string.upper(st and st.state or "...")
    W.crtText(stateTxt, 12, 10, col, S.connected and 1 or (0.55 + 0.45 * math.abs(math.sin(love.timer.getTime() * 3))))
    if st then
      if st.note ~= "" then W.crtText("NOTE " .. st.note, 220, 10, col) end
      -- progress bar
      lg.setColor(col[1], col[2], col[3], 0.4); lg.rectangle("line", 12.5, 34.5, w - 25, 14)
      lg.setColor(col[1], col[2], col[3], 0.9); lg.rectangle("fill", 14, 36, (w - 28) * (st.progress or 0), 11)
      -- input level
      local db = st.peak_db or -120
      local f = max(0, min(1, (db + 60) / 60))
      local segs = 30
      for k = 1, segs do
        local on = k / segs <= f
        local hot = k > segs * 0.9
        lg.setColor(col[1], hot and col[2] * 0.4 or col[2], col[3], on and 0.95 or 0.12)
        lg.rectangle("fill", 14 + (k - 1) * (w - 28) / segs, 56, (w - 28) / segs - 2, 8)
      end
      W.crtText(string.format("LAST PEAK %.1f DB", db), 12, 70, col, 0.8)
      local log = st.log or {}
      for k = max(1, #log - 7), #log do
        W.crtText(tostring(log[k]):sub(1, 52), 12, 92 + (k - max(1, #log - 7)) * 19, col, k == #log and 1 or 0.6)
      end
    else
      local help = {
        "1. ON YOUR COMPUTER RUN:",
        "   python3 dragon_sampler.py",
        "2. BRICK AND COMPUTER ON THE SAME WI-FI.",
        "3. SYNTH MIDI (USB) -> COMPUTER,",
        "   SYNTH AUDIO OUT -> AUDIO INTERFACE.",
        "FOUND AUTOMATICALLY. IF NOT, SET",
        "'MANUAL ADDRESS' AND PRESS A.",
      }
      for k, l in ipairs(help) do W.crtText(l, 12, 36 + (k - 1) * 20, col, 0.85) end
    end
  end, { curve = 0.04, scan = 0.16, bloom = 0.08 })
end

local function drawLibrary(x, y, w, h)
  local lg = love.graphics
  local col = W.GREEN
  x, y, w, h = x or 582, y or 376, w or (422 + A.extraW()), h or (A.H - 436)
  local sx, sy = x + 14, y + 12
  local top = S.download and 64 or 30
  local rowH = 22
  local nVis = floor((h - 42 - top - 6) / rowH)
  -- the list centres the selection when it changes; the scroll bar can move it in between
  if S.lastLib ~= S.libSel or not S.libFirst then S.libFirst, S.lastLib = S.libSel - floor(nVis / 2), S.libSel end
  S.libFirst = max(1, min(S.libFirst, #S.library - nVis + 1))
  local first = S.libFirst
  W.crt(x, y, w, h, "LIBRARY ON COMPUTER", col, function(cw, ch)
    W.crtText(S.col == 2 and "A: DOWNLOAD   Y: MENU" or "LIBRARY", 10, 6, col, 0.8)
    if S.download then
      local d = S.download
      W.crtText(string.format("LOADING %s  %d/%d", d.item.name:upper(), d.idx, #d.item.files), 10, 26, col)
      lg.setColor(col[1], col[2], col[3], 0.4); lg.rectangle("line", 10.5, 46.5, cw - 21, 10)
      lg.setColor(col); lg.rectangle("fill", 12, 48, (cw - 24) * (d.idx - 1) / max(1, #d.item.files), 7)
    end
    for i = first, min(#S.library, first + nVis - 1) do
      local it = S.library[i]
      local ry = top + (i - first) * rowH
      local sel = S.col == 2 and i == S.libSel
      if sel then lg.setColor(col[1], col[2], col[3], 0.85); lg.rectangle("fill", 6, ry - 1, cw - 12, rowH - 2) end
      if sel then
        lg.setFont(A.small); lg.setColor(0.02, 0.06, 0.03)
        lg.print(it.name:upper():sub(1, 34), 12, ry + 3)
        lg.print(string.format("%5.1f MB", (it.bytes or 0) / 1048576), cw - 70, ry + 3)
      else
        W.crtText(it.name:upper():sub(1, 34), 12, ry + 3, col, 0.9)
        W.crtText(string.format("%5.1f MB", (it.bytes or 0) / 1048576), cw - 70, ry + 3, col, 0.6)
      end
    end
    if #S.library == 0 then
      W.crtText(S.connected and "EMPTY. SAMPLE SOMETHING, OR COPY .SF2 /" or "CONNECT TO SEE THE INSTRUMENTS", 10, top, col, 0.8)
      W.crtText(S.connected and ".SFZ FOLDERS INTO DRAGONLIBRARY." or "ON YOUR COMPUTER.", 10, top + 18, col, 0.8)
    end
  end, { curve = 0.04, scan = 0.16, bloom = 0.08 })
  for i = first, min(#S.library, first + nVis - 1) do
    local it = S.library[i]
    local ry = sy + top + (i - first) * rowH
    A.hit(sx + 6, ry - 1, w - 58, rowH - 2, {
      click = function(b, _, _, double)
        S.col, S.libSel = 2, i
        if b == 1 and double and not S.download then S.startDownload(it) end
      end,
      wheel = function(dy) S.col = 2; S.libSel = clamp(S.libSel - dy, 1, max(1, #S.library), 1) end,
    })
  end
  A.scrollBar(x + w - 40, sy + top, 12, nVis * rowH - 2, #S.library, nVis, first, function(f) S.libFirst = f end)
end

function S.draw()
  drawSettings()
  drawStatus()
  drawLibrary()
end

------------------------------------------------------------------ Brick layout
-- pages: SETTINGS (a scrolling list of the rows and buttons), STATUS (the computer's status CRT), LIBRARY
S.statusPage = false
function S.pages()
  if not A.bigUI then return { "SETTINGS", "LIBRARY" }, S.col end
  return { "SETTINGS", "STATUS", "LIBRARY" }, S.statusPage and 2 or (S.col == 2 and 3 or 1)
end
function S.setPage(i)
  if not A.bigUI then S.col = i; return end
  S.statusPage = i == 2
  S.col = i == 3 and 2 or 1
end

local function drawSettingsBig()
  local lg = love.graphics
  local C = A.COL
  W.panel(4, 2, A.W - 8, A.H - 4, "AUTO SAMPLER")
  local rh = 30
  local top = 30
  local nVis = floor((A.H - top - 10) / rh)
  if S.lastSel ~= S.sel or not S.first then S.first, S.lastSel = S.sel - floor(nVis / 2), S.sel end
  S.first = max(1, min(S.first, #ROWS - nVis + 1))
  local vx = 206
  local vw = A.W - vx - 44
  for i = S.first, min(#ROWS, S.first + nVis - 1) do
    local row = ROWS[i]
    local y = top + (i - S.first) * rh
    local sel = i == S.sel
    A.hit(10, y - 2, A.W - 20, rh - 2, rowHandlers(i, row))
    local v = tostring(row.value())
    if row.button then
      local running = S.st and S.st.state == "running"
      local on = (row.label == "START SAMPLING" and running) or (row.label == "TEST NOTE" and S.test == "playing...")
      W.ledButton(14, y, 186, rh - 4, row.label, on, { selected = sel })
      lg.setFont(A.small); lg.setColor(C.dim)
      while #v > 1 and A.small:getWidth(v) > A.W - vx - 14 do v = v:sub(1, -2) end
      lg.print(v, vx, y + 6)
    else
      lg.setFont(A.small)
      lg.setColor(sel and C.cursor or C.text)
      lg.print(row.label, 24, y + 5)
      if sel then lg.setColor(C.cursor); lg.polygon("fill", 12, y + 5, 12, y + 15, 18, y + 10) end
      if row.kind == "ip" then
        -- the number that up/down (with A held) changes is in brackets
        local k = 0
        v = v:gsub("%d+", function(part) k = k + 1; return k == S.octet and "[" .. part .. "]" or part end)
      end
      W.lcdStrip(vx + 24, y, vw - 24, rh - 4, v, false)
      for d = -1, 1, 2 do
        local bx = d < 0 and vx or A.W - 42
        W.stepButton(bx, y + 1, 22, rh - 6, d, false)
        local fn = function()
          S.col, S.sel = 1, i
          if row.adjust then row.adjust(d * (A.shiftDown() and 10 or 1)) elseif row.change then row.change(d, A.shiftDown()) end
        end
        A.hit(bx, y + 1, 22, rh - 6, { click = function(b) if b == 1 then fn() end end, repeatFn = fn })
      end
    end
  end
  A.scrollBar(A.W - 18, top, 10, nVis * rh - 4, #ROWS, nVis, S.first, function(f) S.first = f end)
end

function S.drawBig()
  if S.statusPage then drawStatus(4, 2, A.W - 8, A.H - 4)
  elseif S.col == 2 then drawLibrary(4, 2, A.W - 8, A.H - 4)
  else drawSettingsBig() end
end

-- MENU / tap Y: the buttons of the settings list and the library
function S.openMenu()
  local items = {}
  for _, r in ipairs(ROWS) do
    if r.button and r.action then items[#items + 1] = { label = r.label, fn = r.action } end
  end
  items[#items + 1] = { label = "Connect to the computer found", fn = ROWS[1].action }
  items[#items + 1] = { label = "Refresh the library", fn = function()
    if S.connected then fetchLibrary(); A.say("Refreshing library") else A.say("Connect first") end end }
  items[#items + 1] = { label = "Online sample library (free samples on the internet)...", fn = function() require("onlinelib").open() end }
  A.openMenu("AUTO SAMPLER", items)
end

return S
