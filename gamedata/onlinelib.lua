-- onlinelib.lua : ONLINE SAMPLE LIBRARY - browse free sample libraries on the internet, preview a sample, download it
-- A green CRT browser that opens over any screen (OL.on): main.lua hands it the buttons and draws it in place
-- of the screen. Opened from the instrument screen (sample list first entry, MENU), FILE and AUTO SAMPLER menus.
--
-- Sources are GitHub repositories (the default is the Versilian Community Sample Library, CC0). More can be added
-- in library_sources.txt in the save folder, one per line:  Name  owner/repo  branch  [licence]
-- Catalog: the repository tree from the GitHub API (one request), cached as library_cache/<name>.txt
-- ("size<TAB>path" lines, audio files only). Files come from raw.githubusercontent.com.
-- Network: curl (the Brick, Linux and Windows 10+ have it) inside a love.thread (netthread.lua), so nothing freezes.
-- Previews are kept in library_cache/preview/ (the last PREVIEW_KEEP files); downloads go to samples/online/.
local A = require("app")
local Song = require("song")
local json = require("json")
local W = require("widgets")

local OL = { on = false }
local floor, min, max = math.floor, math.min, math.max

OL.DEFAULT_SOURCES = {
  { name = "VCSL", title = "Versilian Community Sample Library", repo = "sgossner/VCSL", branch = "master", license = "CC0" },
}
OL.SOURCE_FILE = "library_sources.txt"
OL.CACHE = "library_cache"
OL.DEST = "samples/online"
OL.PREVIEW_KEEP = 8
OL.AUDIO = { wav = true, ogg = true, flac = true, mp3 = true }

OL.src = 1
OL.sel, OL.first = 1, 1
OL.path = {}            -- folder names from the root of the catalog
OL.trees = {}           -- source name -> root node
OL.status = ""
OL.busy = nil           -- what is loading: { kind, item }
OL.pending = {}         -- request id -> handler
OL.nextId = 1
OL.previews = {}        -- cache files, oldest first
OL.fake = nil           -- tests: function(request) -> result (no network)

------------------------------------------------------------------ sources

function OL.sources()
  local list = {}
  for _, s in ipairs(OL.DEFAULT_SOURCES) do list[#list + 1] = s end
  local txt = love.filesystem.read(OL.SOURCE_FILE)
  if txt then
    for line in txt:gmatch("[^\r\n]+") do
      local name, repo, branch, lic = line:match("^%s*(%S+)%s+([%w%._%-]+/[%w%._%-]+)%s*(%S*)%s*(.-)%s*$")
      if name and not line:match("^%s*#") then
        branch = branch:gsub("[^%w%-%._/]", "")
        list[#list + 1] = { name = name, title = name, repo = repo, branch = branch ~= "" and branch or "main",
                            license = lic ~= "" and lic or "see the repository" }
      end
    end
  end
  return list
end
function OL.source() local l = OL.sources(); OL.src = max(1, min(OL.src, #l)); return l[OL.src] end

-- percent-encode a repository path for a URL (each part; "/" stays)
local function urlPath(p)
  return (p:gsub("[^%w%-%._~/]", function(c) return string.format("%%%02X", c:byte()) end))
end
function OL.fileURL(src, path)
  return "https://raw.githubusercontent.com/" .. src.repo .. "/" .. src.branch .. "/" .. urlPath(path)
end
function OL.treeURL(src)
  return "https://api.github.com/repos/" .. src.repo .. "/git/trees/" .. src.branch .. "?recursive=1"
end

------------------------------------------------------------------ network (curl in a thread)

local useThread, perform = false, nil
local function netInit()
  if OL.netReady then return end
  OL.netReady = true
  if love.thread and love.thread.newThread then
    local ok, th = pcall(love.thread.newThread, "netthread.lua")
    if ok and th then
      OL.thread = th
      th:start("thread", "dragon_lib_req", "dragon_lib_res")
      OL.reqCh = love.thread.getChannel("dragon_lib_req")
      OL.resCh = love.thread.getChannel("dragon_lib_res")
      useThread = true
    end
  end
  if not useThread then perform = require("netthread") end
end

-- fetch url into the save-folder file rel; handler(res) gets { ok, err }
local function fetch(url, rel, handler, timeout)
  netInit()
  local id = OL.nextId
  OL.nextId = id + 1
  OL.pending[id] = handler
  local dir = rel:match("^(.*)/[^/]+$")
  if dir then A.mkdirs(dir) end
  local r = { id = id, url = url, curl = true, saveTo = A.absPath(rel), timeout = timeout or 120 }
  if OL.fake then
    OL.results = OL.results or {}
    OL.results[#OL.results + 1] = OL.fake(r, rel)
  elseif useThread then OL.reqCh:push(r)
  else
    OL.results = OL.results or {}
    OL.results[#OL.results + 1] = perform(r)
  end
  return id
end

------------------------------------------------------------------ catalog

local function newNode(name, parent) return { name = name, parent = parent, dirs = {}, dirList = {}, files = {}, count = 0 } end

-- build the folder tree from { {path, size}, ... }
function OL.buildTree(entries)
  local root = newNode("", nil)
  for _, e in ipairs(entries) do
    local node = root
    local parts = {}
    for part in e.path:gmatch("[^/]+") do parts[#parts + 1] = part end
    for i = 1, #parts - 1 do
      local d = node.dirs[parts[i]]
      if not d then d = newNode(parts[i], node); node.dirs[parts[i]] = d; node.dirList[#node.dirList + 1] = d end
      node = d
    end
    node.files[#node.files + 1] = { name = parts[#parts], path = e.path, size = e.size }
  end
  local function finish(n)
    table.sort(n.dirList, function(a, b) return a.name:lower() < b.name:lower() end)
    table.sort(n.files, function(a, b) return a.name:lower() < b.name:lower() end)
    n.count = #n.files
    for _, d in ipairs(n.dirList) do n.count = n.count + finish(d) end
    return n.count
  end
  finish(root)
  return root
end

local function cacheFile(src) return OL.CACHE .. "/" .. src.name:gsub("[^%w%-_]", "_") .. ".txt" end

-- the GitHub tree JSON -> audio entries
function OL.parseTree(body)
  local t = json.decode(body)
  local out = {}
  if type(t) ~= "table" or type(t.tree) ~= "table" then return nil end
  for _, e in ipairs(t.tree) do
    local ext = e.type == "blob" and e.path and e.path:match("%.(%w+)$")
    if ext and OL.AUDIO[ext:lower()] then out[#out + 1] = { path = e.path, size = tonumber(e.size) or 0 } end
  end
  return out
end

local function loadCache(src)
  local txt = love.filesystem.read(cacheFile(src))
  if not txt then return nil end
  local out = {}
  for size, path in txt:gmatch("(%d+)\t([^\n]+)") do out[#out + 1] = { path = path, size = tonumber(size) } end
  return #out > 0 and out or nil
end

function OL.loadCatalog(refresh)
  local src = OL.source()
  if not refresh then
    local entries = loadCache(src)
    if entries then OL.trees[src.name] = OL.buildTree(entries); OL.status = ""; return end
  end
  if OL.busy then return end
  OL.busy = { kind = "catalog" }
  OL.status = "READING THE CATALOG OF " .. src.name:upper() .. "..."
  local tmp = OL.CACHE .. "/tree.json"
  fetch(OL.treeURL(src), tmp, function(res)
    OL.busy = nil
    local body = res.ok and love.filesystem.read(tmp)
    local entries = body and OL.parseTree(body)
    love.filesystem.remove(tmp)
    if not entries then
      OL.status = res.ok and "THE CATALOG COULD NOT BE READ" or ("NO CONNECTION: " .. tostring(res.err or "?"):upper())
      A.say("Online library: " .. (res.ok and "the catalog could not be read" or "no internet connection (Y: menu > Refresh)"))
      return
    end
    local lines = {}
    for _, e in ipairs(entries) do lines[#lines + 1] = e.size .. "\t" .. e.path end
    A.writeFile(cacheFile(src), table.concat(lines, "\n") .. "\n")
    OL.trees[src.name] = OL.buildTree(entries)
    OL.path, OL.sel, OL.first = {}, 1, 1
    OL.status = ""
    A.say(string.format("%s: %d samples in the catalog", src.name, #entries))
  end, 60)
end

function OL.tree() return OL.trees[OL.source().name] end

-- the folder on show
function OL.node()
  local n = OL.tree()
  if not n then return nil end
  for _, name in ipairs(OL.path) do
    local d = n.dirs[name]
    if not d then OL.path = {}; return OL.tree() end
    n = d
  end
  return n
end

-- list rows: folders, then files
function OL.items()
  local n = OL.node()
  if not n then return {} end
  local out = {}
  for _, d in ipairs(n.dirList) do out[#out + 1] = { dir = d } end
  for _, f in ipairs(n.files) do out[#out + 1] = { file = f } end
  return out
end
function OL.current() return OL.items()[OL.sel] end

------------------------------------------------------------------ preview / download

-- note in a file name ("Piano_C4_vl2.wav", "glass1_D#4_Slow") -> app note number (C4 = 48 = a sample's default root)
function OL.noteFromName(name)
  local base = name:gsub("%.%w+$", "")
  local semis = { C = 0, D = 2, E = 4, F = 5, G = 7, A = 9, B = 11 }
  for l, acc, oct in ("_" .. base .. "_"):gmatch("[_%-%s]([A-G])([#b]?)(%d)[_%-%s]") do
    local n = oct * 12 + semis[l] + (acc == "#" and 1 or acc == "b" and -1 or 0)
    if n >= 0 and n <= Song.MAX_NOTE then return n end
  end
end

local function previewRel(f)
  return OL.CACHE .. "/preview/" .. f.path:gsub("[^%w%-%._]", "_")
end

function OL.stopPreview()
  if OL.srcAudio then pcall(function() OL.srcAudio:stop() end) end
  OL.srcAudio = nil
  OL.playing = nil
end

-- waveform peaks of a SoundData for the CRT (cols columns of max |x|)
local function peaksOf(sd, cols)
  local n, ch = sd:getSampleCount(), sd:getChannelCount()
  local out = {}
  local step = max(1, floor(n / cols))
  local stride = max(1, floor(step / 24))
  for c = 1, cols do
    local p, s0 = 0, (c - 1) * step
    for i = s0, min(n - 1, s0 + step - 1), stride do
      local v = math.abs(sd:getSample(i, 1))
      if ch == 2 then v = max(v, math.abs(sd:getSample(i, 2))) end
      if v > p then p = v end
    end
    out[c] = p
  end
  return out
end

local function playFile(f, rel)
  OL.stopPreview()
  local ok, sd = pcall(love.sound.newSoundData, rel)
  if not ok or not sd then A.say("Cannot play " .. f.name); return end
  OL.wave = { file = f, peaks = peaksOf(sd, 160), dur = sd:getSampleCount() / sd:getSampleRate() }
  local ok2, src = pcall(love.audio.newSource, sd)
  if ok2 and src then
    pcall(function() src:setVolume((A.settings.master or 45) / 100 * 1.6) end)
    src:play()
    OL.srcAudio = src
  end
  OL.playing = { file = f, t0 = love.timer.getTime() }
end

local function remember(rel)
  for i, r in ipairs(OL.previews) do if r == rel then table.remove(OL.previews, i) break end end
  OL.previews[#OL.previews + 1] = rel
  while #OL.previews > OL.PREVIEW_KEEP do love.filesystem.remove(table.remove(OL.previews, 1)) end
end

-- X / PREVIEW: download into the cache (once) and play; again = stop
function OL.preview(f)
  f = f or (OL.current() or {}).file
  if not f then return end
  if OL.playing and OL.playing.file == f then OL.stopPreview(); return end
  local rel = previewRel(f)
  if A.exists(rel) then remember(rel); playFile(f, rel); return end
  if OL.busy then A.say("Wait: still loading " .. (OL.busy.item and OL.busy.item.name or "")); return end
  OL.busy = { kind = "preview", item = f, t0 = love.timer.getTime() }
  fetch(OL.fileURL(OL.source(), f.path), rel, function(res)
    OL.busy = nil
    if not res.ok then A.say("Preview failed: " .. tostring(res.err)); return end
    remember(rel)
    if OL.on then playFile(f, rel) end
  end)
end

-- file names from the catalog go into a curl command line: only safe characters
function OL.safeName(n) return (n:gsub("[^%w%-%._#%(%) ]", "_")) end

-- a free name in samples/online/
local function destName(f)
  local clean = OL.safeName(f.name)
  local base, ext = clean:match("^(.-)(%.%w+)$")
  base, ext = base or clean, ext or ""
  local name, k = base .. ext, 2
  while A.exists(OL.DEST .. "/" .. name) do name = base .. "_" .. k .. ext; k = k + 1 end
  return name
end

local function copyFile(fromRel, toRel)
  local data = love.filesystem.read(fromRel)
  return data and A.writeFile(toRel, data)
end

-- A / DOWNLOAD: into samples/online/ (from the preview cache when it is there); use = put it on the edited layer
function OL.download(f, use)
  f = f or (OL.current() or {}).file
  if not f then return end
  -- already downloaded (same name and size): no second copy
  local have = OL.DEST .. "/" .. OL.safeName(f.name)
  local info = love.filesystem.getInfo(have)
  local function done(rel)
    local file = rel:gsub("^samples/", "")
    A.say("Downloaded " .. file .. (use and "" or "  (instrument screen: SAMPLE list)"))
    if use and OL.onUse then OL.onUse(file, OL.noteFromName(f.name)) end
  end
  if info and (f.size == 0 or info.size == f.size) then done(have); return end
  local rel = OL.DEST .. "/" .. destName(f)
  A.mkdirs(OL.DEST)
  local cached = previewRel(f)
  if A.exists(cached) and copyFile(cached, rel) then done(rel); return end
  if OL.busy then A.say("Wait: still loading " .. (OL.busy.item and OL.busy.item.name or "")); return end
  OL.busy = { kind = "download", item = f, t0 = love.timer.getTime() }
  fetch(OL.fileURL(OL.source(), f.path), rel, function(res)
    OL.busy = nil
    if not res.ok then A.say("Download failed: " .. tostring(res.err)); return end
    done(rel)
  end)
end

------------------------------------------------------------------ open / close / update

-- opts.onUse(file, rootNote): "download and use" puts the sample on the caller's layer
function OL.open(opts)
  opts = opts or {}
  OL.on = true
  OL.onUse = opts.onUse
  OL.useLabel = opts.useLabel
  if not OL.tree() then OL.loadCatalog(false) end
  A.say("ONLINE LIBRARY: X preview   A download / open folder   B back   Y menu")
end

function OL.close()
  OL.stopPreview()
  OL.on = false
end

function OL.update(dt)
  local list = {}
  if OL.reqCh then
    while true do
      local r = OL.resCh:pop()
      if not r then break end
      list[#list + 1] = r
    end
  end
  if OL.results then
    for _, r in ipairs(OL.results) do list[#list + 1] = r end
    OL.results = nil
  end
  for _, r in ipairs(list) do
    local h = OL.pending[r.id]
    OL.pending[r.id] = nil
    if h then h(r) end
  end
  if OL.playing and OL.srcAudio and not OL.srcAudio:isPlaying() then OL.playing = nil end
end

------------------------------------------------------------------ input

local function clampSel()
  local n = #OL.items()
  OL.sel = max(1, min(OL.sel, max(1, n)))
end

function OL.enter(d)
  OL.path[#OL.path + 1] = d.name
  OL.sel, OL.first = 1, 1
end

function OL.back()
  if #OL.path == 0 then OL.close(); return end
  local name = table.remove(OL.path)
  OL.sel, OL.first = 1, 1
  for i, it in ipairs(OL.items()) do if it.dir and it.dir.name == name then OL.sel = i end end
end

function OL.activate()
  local it = OL.current()
  if not it then return end
  if it.dir then OL.enter(it.dir) else OL.download(it.file) end
end

OL.PAGE = 10
function OL.press(b)
  if b == "up" then OL.sel = OL.sel - 1
  elseif b == "down" then OL.sel = OL.sel + 1
  elseif b == "left" or b == "l1" then OL.sel = OL.sel - OL.PAGE
  elseif b == "right" or b == "r1" then OL.sel = OL.sel + OL.PAGE
  elseif b == "a" then OL.activate()
  elseif b == "x" then OL.preview()
  elseif b == "b" then OL.back()
  elseif b == "y" or b == "menu" then OL.openMenu()
  elseif b == "start" then A.toggleSong() end
  clampSel()
end

function OL.openMenu()
  local it = OL.current()
  local items = {}
  if it and it.file then
    items[#items + 1] = { label = "Preview " .. it.file.name, fn = function() OL.preview(it.file) end }
    items[#items + 1] = { label = "Download to samples/online/", fn = function() OL.download(it.file) end }
    if OL.onUse then
      items[#items + 1] = { label = OL.useLabel or "Download and use on this layer", fn = function() OL.download(it.file, true) end }
    end
  elseif it and it.dir then
    items[#items + 1] = { label = "Open " .. it.dir.name, fn = function() OL.enter(it.dir) end }
  end
  if OL.playing then items[#items + 1] = { label = "Stop the preview", fn = OL.stopPreview } end
  if #OL.path > 0 then items[#items + 1] = { label = "Up one folder", fn = OL.back } end
  items[#items + 1] = { label = "Refresh the catalog (download it again)", fn = function() OL.loadCatalog(true) end }
  local srcs = OL.sources()
  for i, s in ipairs(srcs) do
    items[#items + 1] = { label = (i == OL.src and "> " or "  ") .. "Library: " .. s.title .. " (" .. s.license .. ")", fn = function()
      OL.stopPreview()
      OL.src, OL.path, OL.sel, OL.first = i, {}, 1, 1
      if not OL.tree() then OL.loadCatalog(false) end
    end }
  end
  items[#items + 1] = { label = "Close the online library", fn = OL.close }
  A.openMenu("ONLINE LIBRARY", items)
end

OL.HELP = {
  "ONLINE LIBRARY   up/down: choose   left/right (L1/R1): page   A: open folder / download   X: preview (again: stop)   B: back / close",
  "Y: menu (download and use on the layer, other libraries, refresh)   downloads go to samples/online/   more libraries: library_sources.txt",
}
OL.mouseHelp = "Mouse: click = choose, double-click = open / download, right-click = preview, wheel = scroll   buttons under the screen"

------------------------------------------------------------------ draw: a green CRT

local function fmtSize(b)
  if b >= 1048576 then return string.format("%.1f MB", b / 1048576) end
  return string.format("%d KB", floor(b / 1024 + 0.5))
end

local function fit(s, w)
  local f = A.small
  if f:getWidth(s) <= w then return s end
  while #s > 1 and f:getWidth(s .. "..") > w do s = s:sub(1, -2) end
  return s .. ".."
end

function OL.draw(big)
  local lg = love.graphics
  local col = W.GREEN
  -- Brick layout: the whole room under the header; desktop: the screen area the other screens use (76 .. A.H - 60)
  local x, y = big and 4 or 20, big and 2 or 76
  local w = A.W - (big and 8 or 40)
  local btnH = big and 18 or 30
  local h = (big and A.H or A.H - 58) - y - btnH - (big and 6 or 10)
  local src = OL.source()
  local items = OL.items()
  local rowH = big and 15 or 20
  local top = big and 30 or 40
  local waveH = OL.wave and (big and 34 or 60) or 0
  local nVis = max(1, floor((h - 42 - top - waveH - 8) / rowH))
  OL.PAGE = max(1, nVis - 1)
  if OL.lastSel ~= OL.sel then
    if OL.sel < OL.first then OL.first = OL.sel elseif OL.sel > OL.first + nVis - 1 then OL.first = OL.sel - nVis + 1 end
    OL.lastSel = OL.sel
  end
  OL.first = max(1, min(OL.first, #items - nVis + 1))
  local first = OL.first
  local rEdge = #items > nVis and 34 or 14      -- room for the scroll bar
  local label = "ONLINE LIBRARY  -  " .. src.title:upper()
  W.crt(x, y, w, h, label, col, function(cw, ch)
    -- path and status lines
    local where = "/" .. table.concat(OL.path, "/")
    W.crtText(fit(src.name .. ":" .. where:upper(), cw - 150), 10, 4, col, 0.95)
    W.crtText(src.license .. "  " .. (OL.tree() and (OL.node().count .. " FILES") or ""), cw - 140, 4, col, 0.6)
    local st = OL.status
    if OL.busy then
      local dots = string.rep(".", floor(love.timer.getTime() * 3) % 4)
      st = OL.busy.kind == "catalog" and OL.status
        or ((OL.busy.kind == "preview" and "LOADING PREVIEW " or "DOWNLOADING ") .. fit(OL.busy.item.name:upper(), cw - 260)
          .. "  " .. fmtSize(OL.busy.item.size) .. dots)
    elseif OL.playing then st = "> PLAYING " .. OL.playing.file.name:upper() .. "   X: STOP"
    elseif st == "" then st = "X: PREVIEW   A: " .. ((items[OL.sel] or {}).dir and "OPEN" or "DOWNLOAD") .. "   B: BACK   Y: MENU" end
    W.crtText(fit(st, cw - 20), 10, 4 + (big and 12 or 16), col, 0.8)
    lg.setColor(col[1], col[2], col[3], 0.3); lg.line(8, top - 4, cw - 8, top - 4)
    -- rows
    for i = first, min(#items, first + nVis - 1) do
      local it = items[i]
      local ry = top + (i - first) * rowH
      local sel = i == OL.sel
      local name = it.dir and ("[" .. it.dir.name:upper() .. "]") or it.file.name
      local right = it.dir and (it.dir.count .. " FILES") or fmtSize(it.file.size)
      local playing = it.file and OL.playing and OL.playing.file == it.file
      if playing then name = "> " .. name end
      if sel then
        lg.setColor(col[1], col[2], col[3], 0.85); lg.rectangle("fill", 6, ry - 1, cw - 12, rowH - 2)
        lg.setFont(A.small); lg.setColor(0.02, 0.06, 0.03)
        lg.print(fit(name, cw - 100 - rEdge), 12, ry + (big and 1 or 2))
        lg.print(right, cw - rEdge - A.small:getWidth(right), ry + (big and 1 or 2))
      else
        W.crtText(fit(name, cw - 100 - rEdge), 12, ry + (big and 1 or 2), col, it.dir and 1 or 0.85)
        W.crtText(right, cw - rEdge - A.small:getWidth(right), ry + (big and 1 or 2), col, 0.55)
      end
    end
    if not OL.tree() then
      W.crtText(OL.busy and "PLEASE WAIT..." or "NO CATALOG YET: Y > REFRESH (NEEDS WI-FI)", 12, top, col, 0.8)
    elseif #items == 0 then W.crtText("EMPTY FOLDER", 12, top, col, 0.8) end
    -- waveform of the last preview, with the play position
    if OL.wave then
      local wy, wh = ch - waveH - 2, waveH - 6
      lg.setColor(col[1], col[2], col[3], 0.3); lg.line(8, wy - 3, cw - 8, wy - 3)
      local pk = OL.wave.peaks
      local bw = (cw - 20) / #pk
      lg.setColor(col[1], col[2], col[3], 0.85)
      for i, p in ipairs(pk) do
        local hh = max(1, p * wh)
        lg.rectangle("fill", 10 + (i - 1) * bw, wy + (wh - hh) / 2, max(1, bw - 0.5), hh)
      end
      if OL.playing and OL.playing.file == OL.wave.file then
        local t = (love.timer.getTime() - OL.playing.t0) / max(0.01, OL.wave.dur)
        local px = 10 + (cw - 20) * min(1, t)
        lg.setColor(1, 1, 1, 0.9); lg.line(px, wy, px, wy + wh)
      end
      W.crtText(fit(OL.wave.file.name:upper(), cw - 120), 10, wy - (big and 14 or 18), col, 0.6)
      W.crtText(string.format("%.1f S", OL.wave.dur), cw - 60, wy - (big and 14 or 18), col, 0.6)
    end
  end, { curve = 0.04, scan = 0.16, bloom = 0.08 })
  -- mouse rows
  local sx, sy = x + 14, y + 12
  for i = first, min(#items, first + nVis - 1) do
    local ry = sy + top + (i - first) * rowH
    A.hit(sx + 6, ry - 1, w - 58, rowH - 2, {
      click = function(b, _, _, double)
        OL.sel = i
        if b == 2 then local it = items[i]; if it.file then OL.preview(it.file) end
        elseif b == 1 and double then OL.activate() end
      end,
      wheel = function(dy) OL.sel = max(1, min(#items, OL.sel - dy)) end,
    })
  end
  A.scrollBar(x + w - 40, sy + top, 12, nVis * rowH - 2, #items, nVis, first, function(f) OL.first = f end)
  -- buttons under the CRT
  local cur = items[OL.sel]
  local btns = {
    { "PREVIEW", function() OL.preview() end, OL.playing ~= nil },
    { cur and cur.dir and "OPEN" or "DOWNLOAD", OL.activate },
  }
  if OL.onUse then btns[#btns + 1] = { "USE ON LAYER", function() local it = OL.current(); if it and it.file then OL.download(it.file, true) end end } end
  btns[#btns + 1] = { "BACK", OL.back }
  btns[#btns + 1] = { "MENU", OL.openMenu }
  btns[#btns + 1] = { "CLOSE", OL.close }
  local by = y + h + (big and 3 or 6)
  local bw = floor((w - (#btns - 1) * 6) / #btns)
  for i, bt in ipairs(btns) do
    local bx = x + (i - 1) * (bw + 6)
    W.ledButton(bx, by, bw, btnH, bt[1], bt[3])
    A.hit(bx, by, bw, btnH, { click = function(b) if b == 1 then bt[2]() end end })
  end
end

return OL
