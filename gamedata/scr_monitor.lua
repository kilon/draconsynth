-- scr_monitor.lua : system monitor: audio CPU (with history), system CPU, memory, disk space, and a colour CRT
-- with an oscilloscope and a spectrum analyser of the output.
-- Brick layout pages: SCOPE + SPECTRUM, CPU + MEMORY, STORAGE (each one CRT; CPU/memory and storage are green).
local A = require("app")
local W = require("widgets")

local M = {}
local floor, min, max, sqrt, log = math.floor, math.min, math.max, math.sqrt, math.log
local pi, cos, sin = math.pi, math.cos, math.sin

M.page = 1
M.hist = {}          -- audio CPU history (one value every HIST_DT seconds)
local HIST_N, HIST_DT = 120, 0.25
local histT = 0
local stats = { t = -1e9, disk = nil, mem = nil, sys = nil, du = nil, duT = -1e9 }

------------------------------------------------------------------ measuring

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*a"); f:close()
  return s
end

-- system memory (Linux / the Brick: /proc/meminfo) and this program's resident size
local function readMem()
  local m = {}
  local mi = readFile("/proc/meminfo")
  if mi then
    m.total = tonumber(mi:match("MemTotal:%s+(%d+)"))
    m.avail = tonumber(mi:match("MemAvailable:%s+(%d+)")) or tonumber(mi:match("MemFree:%s+(%d+)"))
  end
  local st = readFile("/proc/self/status")
  if st then m.rss = tonumber(st:match("VmRSS:%s+(%d+)")) end
  return m
end

-- whole-system CPU load from /proc/stat (difference since the last reading), cores and clock
local lastStat
local function readSys()
  local s = {}
  local txt = readFile("/proc/stat")
  if txt then
    local u, n, sy, id, io, irq, sirq = txt:match("cpu%s+(%d+)%s+(%d+)%s+(%d+)%s+(%d+)%s+(%d+)%s+(%d+)%s+(%d+)")
    if u then
      local busy = tonumber(u) + tonumber(n) + tonumber(sy) + tonumber(irq) + tonumber(sirq)
      local total = busy + tonumber(id) + tonumber(io)
      if lastStat and total > lastStat[2] then s.load = (busy - lastStat[1]) / (total - lastStat[2]) end
      lastStat = { busy, total }
    end
    local cores = 0
    for _ in txt:gmatch("\ncpu%d") do cores = cores + 1 end
    s.cores = cores > 0 and cores or nil
  end
  local f = readFile("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq")
  s.mhz = f and tonumber(f:match("%d+")) and floor(tonumber(f:match("%d+")) / 1000) or nil
  local t = readFile("/sys/class/thermal/thermal_zone0/temp")
  s.temp = t and tonumber(t:match("%d+")) and tonumber(t:match("%d+")) / 1000 or nil
  return s
end

-- free / total space of the drive the songs are on (statvfs through the FFI, else "df")
local statvfs
local function readDisk()
  local path = A.absPath and A.absPath("songs") or "."
  if A.ffi and not statvfs then
    statvfs = false
    pcall(function()
      A.ffi.cdef [[
        struct ds_statvfs { unsigned long f_bsize, f_frsize, f_blocks, f_bfree, f_bavail, f_files, f_ffree,
          f_favail, f_fsid, f_flag, f_namemax; int spare[6]; };
        int statvfs(const char *path, struct ds_statvfs *buf);
      ]]
      statvfs = A.ffi.new("struct ds_statvfs")
    end)
  end
  local okC, rc = false, -1
  if statvfs then okC, rc = pcall(function() return A.ffi.C.statvfs(path, statvfs) end) end
  if okC and rc == 0 then
    local fr = tonumber(statvfs.f_frsize); if fr == 0 then fr = tonumber(statvfs.f_bsize) end
    return { total = tonumber(statvfs.f_blocks) * fr, free = tonumber(statvfs.f_bavail) * fr }
  end
  local ok, p = pcall(io.popen, 'df -k "' .. path .. '" 2>/dev/null')
  if ok and p then
    local out = p:read("*a") or ""; p:close()
    local tot, used, avail = out:match("\n%S+%s+(%d+)%s+(%d+)%s+(%d+)")
    if tot then return { total = tonumber(tot) * 1024, free = tonumber(avail) * 1024 } end
  end
end

-- size and number of files of DraconSynth's own folders
local function folderSize(dir)
  local bytes, files = 0, 0
  local function scan(rel, depth)
    for _, name in ipairs(love.filesystem.getDirectoryItems(rel)) do
      local full = rel .. "/" .. name
      local info = love.filesystem.getInfo(full)
      if info then
        if info.type == "directory" then
          if depth < 6 then scan(full, depth + 1) end
        else bytes, files = bytes + (info.size or 0), files + 1 end
      end
    end
  end
  pcall(scan, dir, 1)
  return { bytes = bytes, files = files }
end

local DIRS = { { "songs", "SONGS" }, { "samples", "SAMPLES" }, { "exports", "EXPORTS" }, { "demos", "DEMO SONGS" } }

function M.update(dt)
  histT = histT + dt
  while histT >= HIST_DT do
    histT = histT - HIST_DT
    M.hist[#M.hist + 1] = A.cpu or 0
    if #M.hist > HIST_N then table.remove(M.hist, 1) end
  end
  if A.screen ~= "monitor" then return end
  local now = love.timer.getTime()
  if now - stats.t > 1 then
    stats.t = now
    stats.mem = readMem()
    stats.sys = readSys()
    stats.disk = readDisk()
  end
  if now - stats.duT > 10 then
    stats.duT = now
    stats.du = {}
    for _, d in ipairs(DIRS) do stats.du[d[1]] = folderSize(d[1]) end
  end
end
M.stats = stats

------------------------------------------------------------------ spectrum (FFT of the last audio buffer)

local N = 512
local re, im, win = {}, {}, {}
for i = 0, N - 1 do win[i] = 0.5 - 0.5 * cos(2 * pi * i / (N - 1)) end
local BANDS = 40
local bandLvl, bandPeak = {}, {}
for b = 1, BANDS do bandLvl[b], bandPeak[b] = 0, 0 end

local function fft()
  local j = 0
  for i = 0, N - 2 do
    if i < j then re[i], re[j] = re[j], re[i]; im[i], im[j] = im[j], im[i] end
    local k = N / 2
    while k <= j do j = j - k; k = k / 2 end
    j = j + k
  end
  local len = 2
  while len <= N do
    local ang = -2 * pi / len
    local wr, wi = cos(ang), sin(ang)
    for i = 0, N - 1, len do
      local cr, ci = 1, 0
      for k = 0, len / 2 - 1 do
        local a, b = i + k, i + k + len / 2
        local tr = re[b] * cr - im[b] * ci
        local ti = re[b] * ci + im[b] * cr
        re[b], im[b] = re[a] - tr, im[a] - ti
        re[a], im[a] = re[a] + tr, im[a] + ti
        cr, ci = cr * wr - ci * wi, cr * wi + ci * wr
      end
    end
    len = len * 2
  end
end

-- band levels in 0..1 (-72..0 dB), log-spaced from 40 Hz to 11 kHz, with falling peaks
function M.spectrum(dt)
  local L, R = A.L, A.R
  if not L or #L < N then return bandLvl, bandPeak end
  for i = 0, N - 1 do re[i] = (L[i + 1] + R[i + 1]) * 0.5 * win[i]; im[i] = 0 end
  fft()
  local rate = A.RATE or 22050
  local f0, f1 = 40, rate / 2
  for b = 1, BANDS do
    local lo = f0 * (f1 / f0) ^ ((b - 1) / BANDS)
    local hi = f0 * (f1 / f0) ^ (b / BANDS)
    local k1 = max(1, floor(lo / rate * N))
    local k2 = max(k1, min(N / 2 - 1, floor(hi / rate * N)))
    local p = 0
    for k = k1, k2 do
      local m = re[k] * re[k] + im[k] * im[k]
      if m > p then p = m end
    end
    local db = 10 * log(p / (N * N / 16) + 1e-12) / log(10)
    local v = max(0, min(1, (db + 72) / 72))
    bandLvl[b] = max(v, bandLvl[b] - (dt or 0.016) * 1.6)
    if v >= bandPeak[b] then bandPeak[b] = v else bandPeak[b] = max(0, bandPeak[b] - (dt or 0.016) * 0.35) end
  end
  return bandLvl, bandPeak
end

------------------------------------------------------------------ drawing

local function hue(t)
  -- violet (low) -> blue -> cyan -> green -> yellow -> red (high)
  local h = (0.78 - 0.78 * t) * 6
  local i = floor(h) % 6
  local f = h - floor(h)
  local q, u = 1 - f, f
  local rgb = ({ { 1, u, 0 }, { q, 1, 0 }, { 0, 1, u }, { 0, q, 1 }, { u, 0, 1 }, { 1, 0, q } })[i + 1]
  return rgb[1], rgb[2], rgb[3]
end

local function mb(kb) return string.format("%d MB", floor(kb / 1024 + 0.5)) end
local function size(bytes)
  if bytes >= 1024 ^ 3 then return string.format("%.1f GB", bytes / 1024 ^ 3) end
  if bytes >= 1024 ^ 2 then return string.format("%.1f MB", bytes / 1024 ^ 2) end
  return string.format("%d KB", floor(bytes / 1024 + 0.5))
end

-- Everything below is drawn inside green CRTs (W.crt): coordinates are local to the screen (cw x ch).
local G = W.GREEN
local function phosphor(a) love.graphics.setColor(G[1], G[2], G[3], a or 1) end
local function loadCol(frac)                 -- green, amber when busy, red when overloaded
  if frac >= 0.85 then return { 1, 0.3, 0.18 } elseif frac >= 0.6 then return W.AMBER end
  return G
end

-- a labelled phosphor bar: text left, value right, a segmented bar under it (rows of 30 units)
local BAR_H = 30
local function fit(text, w)                  -- cut text to w units
  while #text > 1 and A.small:getWidth(text) > w do text = text:sub(1, -2) end
  return text
end
-- dim = a share, not a load: always green
local function bar(x, y, w, label, value, frac, dim)
  local lg = love.graphics
  W.crtText(fit(label, w - A.small:getWidth(value) - 10), x, y, G, dim and 0.75 or 1)
  W.crtText(value, x + w - A.small:getWidth(value), y, G)
  phosphor(0.35); lg.rectangle("line", x + 0.5, y + 16.5, w - 1, 9)
  frac = max(0, min(1, frac or 0))
  local c = dim and G or loadCol(frac)
  local seg, n = 6, floor((w - 4) / 6)
  local lit = floor(n * frac + 0.5)
  for i = 0, n - 1 do
    if i < lit then lg.setColor(c[1], c[2], c[3], 0.9) else lg.setColor(c[1], c[2], c[3], 0.08) end
    lg.rectangle("fill", x + 2 + i * seg, y + 18, seg - 2, 6)
  end
end

local function heading(text, x, y, w)
  local lg = love.graphics
  W.crtText(text, x, y, G)
  local tw = A.small:getWidth(text) + 8
  phosphor(0.3); lg.line(x + tw, y + 8.5, x + w, y + 8.5)
end

-- which engine renders the sound, and the CPU guard's level (Engine:setLoad)
function M.engineLabel()
  local e = A.engine
  local t = (e and e.native) and "NATIVE ENGINE" or "LUA ENGINE"
  local lv = e and e.load or 0
  if lv == 1 then t = t .. "  GUARD: FEWER LAYERS" elseif lv >= 2 then t = t .. "  GUARD: NO LAYERS/TAILS" end
  return t
end

-- CPU part: audio engine + system bars, then the 30 s history graph in the room that is left (gh)
local function cpuRows(x, y, w, gh)
  local lg = love.graphics
  heading("CPU", x, y, w)
  y = y + 18
  bar(x, y, w, "AUDIO ENGINE", string.format("%d%%  PEAK %d%%", floor((A.cpu or 0) * 100 + 0.5),
    floor((A.cpuPeak or 0) * 100 + 0.5)), A.cpu)
  y = y + BAR_H + 2
  local s = stats.sys or {}
  local info = {}
  if s.cores then info[#info + 1] = s.cores .. " CORES" end
  if s.mhz then info[#info + 1] = s.mhz .. " MHZ" end
  if s.temp then info[#info + 1] = string.format("%d C", floor(s.temp + 0.5)) end
  bar(x, y, w, "SYSTEM " .. table.concat(info, " "), s.load and string.format("%d%%", floor(s.load * 100 + 0.5)) or "N/A",
    s.load or 0)
  y = y + BAR_H + 4
  if gh and gh > 24 then
    phosphor(0.12)
    for k = 1, 3 do local gy = floor(y + gh * k / 4) + 0.5; lg.line(x, gy, x + w, gy) end
    for k = 1, 7 do local gx = floor(x + w * k / 8) + 0.5; lg.line(gx, y, gx, y + gh) end
    phosphor(0.4); lg.rectangle("line", x + 0.5, y + 0.5, w - 1, gh - 1)
    lg.setColor(1, 0.3, 0.18, 0.45); lg.line(x, y + gh * 0.15, x + w, y + gh * 0.15)   -- 100%
    local pts = {}
    local n = #M.hist
    for i = 1, n do
      pts[#pts + 1] = x + w - (n - i) * w / (HIST_N - 1)
      pts[#pts + 1] = y + gh - min(1.15, M.hist[i]) / 1.15 * gh
    end
    if #pts >= 4 then
      phosphor(0.25); lg.setLineWidth(4); lg.line(pts)
      phosphor(0.95); lg.setLineWidth(1.5); lg.line(pts); lg.setLineWidth(1)
    end
    local t1, el = "AUDIO CPU, LAST 30 S", M.engineLabel()
    W.crtText(t1, x + 5, y + 3, G, 0.7)
    local ey = A.small:getWidth(t1) + A.small:getWidth(el) + 24 > w and y + 18 or y + 3
    W.crtText(el, x + w - 5 - A.small:getWidth(el), ey, G, 0.7)
    y = y + gh + 6
  end
  return y
end

local function memRows(x, y, w, room)
  heading("MEMORY", x, y, w)
  y = y + 18
  local m = stats.mem or {}
  if m.total and m.avail then
    local used = m.total - m.avail
    bar(x, y, w, "SYSTEM RAM", mb(used) .. " / " .. mb(m.total), used / m.total)
  else bar(x, y, w, "SYSTEM RAM", "N/A", 0) end
  y = y + BAR_H
  local lua = collectgarbage("count")
  local tex = 0
  local okS, st = pcall(love.graphics.getStats)
  if okS and st and st.texturememory then tex = st.texturememory / 1024 end
  local total = m.total or 1024 * 1024
  local rows = {}
  if m.rss then rows[#rows + 1] = { "DRACONSYNTH", mb(m.rss), m.rss / total } end
  rows[#rows + 1] = { "LUA DATA (SONG, SAMPLES)", mb(lua), lua / total }
  rows[#rows + 1] = { "GRAPHICS (TEXTURES)", mb(tex), tex / total }
  for _, r in ipairs(rows) do
    if y + BAR_H - 4 > room then break end
    bar(x, y, w, r[1], r[2], r[3], true); y = y + BAR_H
  end
  return y
end

local MEM_H = 18 + 4 * BAR_H                 -- height of the memory part
local function drawCpuMem(x, y, w, h)
  W.crt(x, y, w, h, "CPU + MEMORY", G, function(cw, ch)
    local m, iw = 10, cw - 20
    if cw >= 440 then                        -- wide (Brick page): CPU left, memory right
      local lw = floor((iw - 16) * 0.5)
      cpuRows(m, 8, lw, ch - 8 - 18 - 2 * BAR_H - 6 - 8)
      memRows(m + lw + 16, 8, iw - lw - 16, ch - 4)
    else                                     -- narrow (desktop column): CPU above memory
      local gh = ch - 8 - 18 - 2 * BAR_H - 6 - 10 - MEM_H - 6
      local y2 = cpuRows(m, 8, iw, gh)
      memRows(m, y2 + 4, iw, ch - 2)
    end
  end, { curve = 0.08, scan = 0.24 })
end

local function drawStorage(x, y, w, h)
  W.crt(x, y, w, h, "STORAGE", G, function(cw, ch)
    local m, iw = 10, cw - 20
    local cy = 8
    heading("DRIVE", m, cy, iw); cy = cy + 18
    local d = stats.disk
    if d and d.total > 0 then
      local used = d.total - d.free
      bar(m, cy, iw, "USED (FREE " .. size(d.free) .. ")", size(used) .. " / " .. size(d.total), used / d.total)
    else bar(m, cy, iw, "USED", "N/A", 0) end
    cy = cy + BAR_H + 6
    local du = stats.du or {}
    local tot, files = 0, 0
    for _, e in ipairs(DIRS) do
      tot = tot + ((du[e[1]] or {}).bytes or 0); files = files + ((du[e[1]] or {}).files or 0)
    end
    heading(string.format("DRACONSYNTH FILES  %s  (%d)", size(tot), files), m, cy, iw); cy = cy + 18
    for _, e in ipairs(DIRS) do
      if cy + BAR_H - 4 > ch then break end
      local s = du[e[1]] or { bytes = 0, files = 0 }
      bar(m, cy, iw, string.format("%s  (%d)", e[2], s.files), size(s.bytes), tot > 0 and s.bytes / tot or 0, true)
      cy = cy + BAR_H
    end
  end, { curve = 0.08, scan = 0.24 })
end

local CRT_BG = { 0.01, 0.01, 0.03, 1 }
local function drawScope(x, y, w, h)
  local L, R = A.L, A.R
  local lvl, peak = M.spectrum(love.timer.getDelta and love.timer.getDelta() or 0.016)
  W.crt(x, y, w, h, "SCOPE + SPECTRUM", { 0.4, 0.8, 1 }, function(cw, ch)
    local lg = love.graphics
    local sh = floor(ch * 0.4)          -- oscilloscope on top, spectrum below
    -- grid
    lg.setColor(0.25, 0.3, 0.6, 0.18)
    for k = 1, 7 do local gx = floor(cw * k / 8) + 0.5; lg.line(gx, 0, gx, ch) end
    lg.line(0, sh / 2 + 0.5, cw, sh / 2 + 0.5)
    lg.setColor(0.25, 0.3, 0.6, 0.45); lg.line(0, sh + 0.5, cw, sh + 0.5)
    -- left (cyan) and right (magenta) channels
    if L and #L >= A.BUF and cw > 8 then
      for ch2 = 1, 2 do
        local buf = ch2 == 1 and L or R
        local pts = {}
        for k = 0, cw - 1, 2 do
          local i = floor(k / cw * (A.BUF - 1)) + 1
          pts[#pts + 1] = k
          pts[#pts + 1] = sh / 2 - max(-1, min(1, buf[i])) * sh * 0.45
        end
        local c = ch2 == 1 and { 0.3, 0.95, 1 } or { 1, 0.35, 0.9 }
        lg.setColor(c[1], c[2], c[3], 0.25); lg.setLineWidth(4); lg.line(pts)
        lg.setColor(c[1], c[2], c[3], 0.95); lg.setLineWidth(1.5); lg.line(pts)
      end
      lg.setLineWidth(1)
    end
    lg.setFont(A.small)
    lg.setColor(0.3, 0.95, 1); lg.print("L", 6, 3)
    lg.setColor(1, 0.35, 0.9); lg.print("R", 18, 3)
    -- spectrum: rainbow bars from low (violet) to high (red), with falling peak marks
    local top, bot = sh + 6, ch - 16
    local bw = cw / BANDS
    for b = 1, BANDS do
      local r, g, bl = hue((b - 1) / (BANDS - 1))
      local bh = (bot - top) * lvl[b]
      local bx = (b - 1) * bw
      lg.setColor(r, g, bl, 0.18); lg.rectangle("fill", bx + 1, top, bw - 2, bot - top)
      lg.setColor(r, g, bl, 0.95); lg.rectangle("fill", bx + 1, bot - bh, bw - 2, bh)
      lg.setColor(1, 1, 1, 0.9); lg.rectangle("fill", bx + 1, bot - (bot - top) * peak[b] - 2, bw - 2, 2)
    end
    lg.setColor(0.7, 0.75, 1, 0.8)
    for _, f in ipairs({ { 100, "100" }, { 1000, "1K" }, { 10000, "10K" } }) do
      local t = log(f[1] / 40) / log((A.RATE / 2) / 40)
      lg.print(f[2], t * cw - 6, bot + 1)
    end
  end, { curve = 0.06, scan = 0.18, bloom = 0.2, bg = CRT_BG })
end

------------------------------------------------------------------ screen

local PAGES = { "SCOPE + SPECTRUM", "CPU + MEMORY", "STORAGE" }
function M.pages() return PAGES, M.page end
function M.setPage(i) M.page = max(1, min(#PAGES, i)) end

function M.press(b)
  if b == "b" then A.goScreen("pattern")
  elseif b == "start" then A.toggleSong()
  elseif b == "l1" then M.setPage((M.page - 2) % #PAGES + 1)
  elseif b == "r1" then M.setPage(M.page % #PAGES + 1) end
end
function M.release() end
function M.dir(d)
  if d == "left" then M.setPage((M.page - 2) % #PAGES + 1)
  elseif d == "right" then M.setPage(M.page % #PAGES + 1) end
end

M.help = {
  "Left/right or L1/R1: page (SCOPE + SPECTRUM, CPU + MEMORY, STORAGE)   START: play song   Y: menu   B: back",
  "Audio engine = the time the synth takes to mix the sound (100% = it only just keeps up). System = all programs",
}
M.mouseHelp = "Mouse: click the page buttons above the monitor; the numbers update every second, folder sizes every 10 seconds"

-- desktop: the same three pages, one CRT at a time, with page buttons above it
function M.draw()
  local top, bot = 72, A.H - 60
  local bw = 190
  for i, label in ipairs(PAGES) do
    local x = 14 + (i - 1) * (bw + 8)
    W.tab(x, top, bw, 24, label, M.page == i)
    A.hit(x, top, bw, 24, { click = function() M.setPage(i) end })
  end
  local y, h, w = top + 32, bot - top - 32, A.W - 28
  if M.page == 1 then drawScope(14, y, w, h)
  elseif M.page == 2 then drawCpuMem(14, y, w, h)
  else drawStorage(14, y, w, h) end
end

function M.drawBig()
  local w, h = A.W - 8, A.H - 4
  if M.page == 1 then drawScope(4, 2, w, h)
  elseif M.page == 2 then drawCpuMem(4, 2, w, h)
  else drawStorage(4, 2, w, h) end
end

-- MENU / tap Y
function M.openMenu()
  A.openMenu("MONITOR", {
    { label = (A.engine.playing and "Stop" or "Play song"), fn = function() A.toggleSong() end },
    { label = "Play / stop the pattern (loop)", fn = function() A.togglePattern() end },
    { label = "Reset the CPU peak", fn = function() A.cpuReset(); A.say("CPU peak reset") end },
    { label = "Page: SCOPE + SPECTRUM", fn = function() M.setPage(1) end },
    { label = "Page: CPU + MEMORY", fn = function() M.setPage(2) end },
    { label = "Page: STORAGE", fn = function() M.setPage(3) end },
  })
end

return M
