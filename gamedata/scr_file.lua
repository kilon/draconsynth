-- scr_file.lua : save / load / new / export / quit
local A = require("app")
local Song = require("song")
local W = require("widgets")

local F = {}
local floor, min, max = math.floor, math.min, math.max

F.sel = 1
F.files = {}

local ITEMS = {
  { id = "save", label = "Save" },
  { id = "saveas", label = "Save as new file" },
  { id = "new", label = "New empty song", confirm = true },
  { id = "demo", label = "Demo songs (36)..." },
  { id = "online", label = "Online sample library..." },
  { id = "export", label = "Export song to WAV" },
  { id = "quit", label = "Quit DraconSynth", confirm = true },
}
-- developer mode (DRACONSYNTH_DEV=1 from the source folder): save over the loaded demo song
if A.isDev() then table.insert(ITEMS, 5, { id = "devsave", label = "DEV: save over this factory song" }) end
F.NITEMS = #ITEMS     -- the buttons come before the directory entries
F.BTN_STEP = 52       -- desktop: button spacing (y = 290 + (i - 1) * step)

-- " [Genre]" after a song's name, when its file is tagged with one
local function genreTag(path)
  local g = A.songGenre(path)
  return g ~= "" and ("  [" .. g .. "]") or ""
end

local function entries()
  local list = {}
  for _, it in ipairs(ITEMS) do list[#list + 1] = it end
  for _, f in ipairs(F.demos or {}) do
    list[#list + 1] = { id = "loaddemo", file = f, label = "Demo  " .. A.demoTitle(f) .. genreTag("demos/" .. f), confirm = true }
  end
  for _, f in ipairs(F.files) do
    local ext = (f:match("%.(%w+)$") or ""):lower()
    if ext == "dsy" or ext == "btk" then
      list[#list + 1] = { id = "load", file = f, label = "Load  " .. f .. genreTag("songs/" .. f), confirm = true }
    else
      list[#list + 1] = { id = "import", file = f, label = "Import  " .. f, confirm = true }
    end
  end
  return list
end

-- label of the selected entry (for tests and the LCD)
function F.label() local e = entries()[F.sel]; return e and e.label or "" end

-- size / time of the listed files, read once per listing (the directory is drawn every frame)
local infoCache = {}
local function fileInfo(path)
  local i = infoCache[path]
  if i == nil then i = love.filesystem.getInfo(path) or false; infoCache[path] = i end
  return i or nil
end

function F.enter()
  infoCache = {}
  local exts = { dsy = true, btk = true }
  for k in pairs(require("modimport").EXT) do exts[k] = true end
  F.files = A.listFiles("songs", exts, 2)
  F.demos = A.listDemos()
  F.confirm = nil
  F.sel = min(F.sel, #ITEMS + #F.demos + #F.files)
end

local function activate(e)
  local key = e.id .. ":" .. (e.file or "")
  if e.confirm and (A.dirty or e.id == "quit") and F.confirm ~= key then
    F.confirm = key
    if A.dirty then A.say("You have unsaved changes - press A (or click) again to continue")
    else A.say("Press A (or click) again to quit") end
    return
  end
  F.confirm = nil
  if e.id ~= "quit" then F.busyUntil = love.timer.getTime() + 0.9 end
  if e.id == "save" then A.saveSong(false); F.enter()
  elseif e.id == "saveas" then A.saveSong(true); F.enter()
  elseif e.id == "new" then A.newSong()
  elseif e.id == "demo" then F.demoMenu()
  elseif e.id == "online" then F.busyUntil = nil; require("onlinelib").open()
  elseif e.id == "loaddemo" then A.loadDemo(e.file)
  elseif e.id == "devsave" then A.devSaveDemo()
  elseif e.id == "export" then A.startExport()
  elseif e.id == "quit" then love.event.quit()
  elseif e.id == "load" then A.loadSong(e.file)
  elseif e.id == "import" then A.importModule(e.file) end
end

-- the demo songs as a list (A on the DEMO SONGS button)
function F.demoMenu()
  local items = {}
  for _, f in ipairs(A.listDemos()) do
    local g = A.songGenre("demos/" .. f)
    items[#items + 1] = { label = string.format("%-22s %s", A.demoTitle(f), g:upper()), fn = function()
      if A.dirty then
        A.openMenu("UNSAVED CHANGES - LOAD " .. A.demoTitle(f):upper() .. "?", {
          { label = "Load the demo (changes are lost)", fn = function() A.loadDemo(f) end },
          { label = "Cancel", fn = function() end },
        })
      else
        A.loadDemo(f)
      end
    end }
  end
  if #items == 0 then A.say("No demo songs found (gamedata/demos)"); return end
  A.openMenu("DEMO SONGS  -  each about 6 minutes  -  GENRE", items)
end

function F.press(b)
  if b == "a" then
    local e = entries()[F.sel]
    if e then activate(e) end
  elseif b == "b" then A.goScreen("pattern")
  elseif b == "start" then A.toggleSong()
  end
end

function F.release() end

function F.dir(d)
  local n = #entries()
  if d == "up" then F.sel = (F.sel - 2) % n + 1
  elseif d == "down" then F.sel = F.sel % n + 1 end
  F.confirm = nil
end

F.mouseHelp = "Mouse: click a button   songs: click to load (unsaved changes: click again)   wheel: scroll   right-click: back"

F.help = {
  "D-pad: choose   A: select   B: back to patterns   START: play song",
  "Songs + MOD/S3M/XM/IT modules: gamedata/songs   WAV exports: gamedata/exports   samples, SFZ and SF2: gamedata/samples",
}

local BUTTON_LABEL = { save = "SAVE", saveas = "SAVE AS NEW FILE", new = "NEW SONG", demo = "DEMO SONGS (36)",
  online = "ONLINE SAMPLES", export = "EXPORT TO WAV", quit = "QUIT" }

-- a click runs the entry (buttons, and songs in the directory: one click loads; with unsaved changes the
-- first click warns and a second one loads). The second click of a double-click does not load it again.
local function clickEntry(i, list)
  return function(b, _, _, double)
    if b == 2 then A.goScreen("pattern"); return end
    if b ~= 1 then return end
    if double and F.loaded == i then return end
    if F.sel ~= i then F.confirm = nil end
    F.sel, F.loaded = i, nil
    activate(list[i])
    if not F.confirm then F.loaded = i end
  end
end

-- a 3.5" floppy drive with a busy LED
local function drawDrive(x, y, w)
  local lg = love.graphics
  local busy = (F.busyUntil or 0) > love.timer.getTime() or A.export ~= nil
  W.bezel(x, y, w, 92, 6)
  -- slot and shutter
  lg.setColor(0.08, 0.03, 0.01); lg.rectangle("fill", x + 30, y + 40, w - 60, 10, 3, 3)
  lg.setColor(0.25, 0.12, 0.05); lg.rectangle("fill", x + 34, y + 43, w - 68, 3)
  -- eject button and LED
  lg.setColor(0.30, 0.15, 0.07); lg.rectangle("fill", x + w - 74, y + 62, 44, 16, 3, 3)
  lg.setColor(0, 0, 0, 0.5); lg.rectangle("line", x + w - 73.5, y + 62.5, 43, 15, 3, 3)
  if busy then lg.setColor(0.4, 1, 0.3, 0.35); lg.circle("fill", x + 44, y + 70, 7); lg.setColor(0.45, 1, 0.35)
  else lg.setColor(0.08, 0.2, 0.06) end
  lg.rectangle("fill", x + 38, y + 67, 12, 6, 2, 2)
  lg.setFont(A.small); lg.setColor(0.18, 0.07, 0.02)
  lg.print("DRACON DRIVE  3.5\"", x + 12, y + 10)
  lg.print("BUSY", x + 56, y + 64)
end

function F.draw()
  local lg = love.graphics
  local C = A.COL
  local list = entries()
  -- left: drive, LCD and the action buttons
  W.panel(20, 76, 404, A.H - 136, "DISK")
  drawDrive(40, 100, 364)
  -- the directory: demo songs first, then the user's songs and modules
  local dir = {}
  for _, f in ipairs(F.demos or {}) do dir[#dir + 1] = { path = "demos/" .. f, name = f, demo = true } end
  for _, f in ipairs(F.files) do dir[#dir + 1] = { path = "songs/" .. f, name = f } end
  local files = #dir
  local name = (A.fileName or "untitled"):upper():gsub("%.DSY$", "")
  W.lcd(40, 206, 364, 66, { ("SONG " .. name):sub(1, 18), (A.dirty and "MODIFIED" or "SAVED") ..
    string.rep(" ", 18 - #(A.dirty and "MODIFIED" or "SAVED") - #tostring(files) - 6) .. files .. " FILES" }, 18)
  local step = F.BTN_STEP
  for i = 1, #ITEMS do
    local e = list[i]
    local y = 290 + (i - 1) * step
    local armed = F.confirm == e.id .. ":"
    W.ledButton(40, y, 364, 42, armed and (BUTTON_LABEL[e.id] .. "  -  CLICK AGAIN") or BUTTON_LABEL[e.id],
      armed or (e.id == "export" and A.export ~= nil), { selected = F.sel == i })
    A.hit(40, y, 364, 42, { click = clickEntry(i, list), wheel = function(dy) F.dir(dy > 0 and "up" or "down") end })
  end
  W.watermark(168, 650, 54, 0.35)
  -- right: directory listing on an amber CRT, in the style of an 80s home computer
  local col = W.AMBER
  local x, y, w, h = 440, 76, 564 + A.extraW(), A.H - 136
  local sx, sy = x + 14, y + 12
  local rowH = 22
  local top = 40
  local nVis = floor((h - 42 - top - 40) / rowH)
  local fsel = F.sel - #ITEMS
  -- the list centres the selection when it changes; the scroll bar can move it in between
  if F.lastSel ~= fsel or not F.first then F.first, F.lastSel = fsel - floor(nVis / 2), fsel end
  F.first = max(1, min(F.first, files - nVis + 1))
  local first = F.first
  W.crt(x, y, w, h, "DIRECTORY", col, function(cw, ch)
    -- inverted header line
    lg.setColor(col[1], col[2], col[3], 0.9); lg.rectangle("fill", 10, 8, cw - 20, 22)
    lg.setFont(A.font); lg.setColor(0.08, 0.04, 0.0)
    lg.print('0 "DRACONSYNTH SONGS" DS 2A', 16, 10)
    for k = first, min(files, first + nVis - 1) do
      local d = dir[k]
      local f = d.name
      local ry = top + (k - first) * rowH
      local info = fileInfo(d.path)
      local blocks = info and info.size and math.ceil(info.size / 254) or 0
      local base, ext = f:match("^(.*)%.(%w+)$")
      local line = string.format("%-5d%-24s%-6s%s", blocks, '"' .. (base or f):upper():sub(1, 20) .. '"',
        d.demo and "DEMO" or (ext or ""):upper(), A.songGenre(d.path, info):upper())
      if k == fsel then
        lg.setColor(col[1], col[2], col[3], 0.9); lg.rectangle("fill", 10, ry, cw - 20, rowH - 2)
        lg.setFont(A.font); lg.setColor(0.08, 0.04, 0.0); lg.print(line, 16, ry + 2)
      else
        lg.setFont(A.font); lg.setColor(col[1], col[2], col[3], 0.25); lg.print(line, 17, ry + 2)
        lg.setColor(col[1] * 0.7 + 0.3, col[2] * 0.7 + 0.3, col[3] * 0.7 + 0.3, 0.95); lg.print(line, 16, ry + 2)
      end
    end
    local by = top + max(1, min(files, nVis)) * rowH + 8
    if files == 0 then W.crtText("NO SAVED SONGS YET.", 16, top + 4, col); by = top + 30 end
    lg.setFont(A.font); lg.setColor(col[1] * 0.7 + 0.3, col[2] * 0.7 + 0.3, col[3] * 0.7 + 0.3)
    lg.print(string.format("%d SONGS (%d DEMOS).", files, #(F.demos or {})), 16, by)
    lg.print("READY.", 16, by + 24)
    if floor(love.timer.getTime() * 2) % 2 == 0 then lg.rectangle("fill", 16, by + 48, 10, 16) end
  end, { curve = 0.04, scan = 0.16, bloom = 0.08 })
  for k = first, min(files, first + nVis - 1) do
    local i = #ITEMS + k
    A.hit(sx + 10, sy + top + (k - first) * rowH, w - 66, rowH - 2, {
      click = clickEntry(i, list),
      wheel = function(dy) F.dir(dy > 0 and "up" or "down") end,
    })
  end
  A.scrollBar(x + w - 44, sy + top, 14, nVis * rowH - 2, files, nVis, first, function(f) F.first = f end)
end

------------------------------------------------------------------ Brick layout
-- pages: DISK (the action buttons) and SONGS (the directory)
function F.pages()
  return { "DISK", "SONGS" }, F.sel > #ITEMS and 2 or 1
end
function F.setPage(i)
  local n = #entries()
  if i == 1 then F.sel = 1 elseif n > #ITEMS then F.sel = #ITEMS + 1 end
  F.confirm = nil
end

function F.drawBig()
  local lg = love.graphics
  local list = entries()
  if F.sel <= #ITEMS then
    W.panel(4, 2, A.W - 8, A.H - 4, "DISK")
    local name = (A.fileName or "untitled"):upper():gsub("%.DSY$", "")
    W.lcd(14, 30, A.W - 28, 56, { ("SONG " .. name):sub(1, 22), A.dirty and "MODIFIED" or "SAVED" }, 22)
    local bw = floor((A.W - 40) / 2)
    for i = 1, #ITEMS do
      local e = list[i]
      local col, row = (i - 1) % 2, floor((i - 1) / 2)
      local x, y = 14 + col * (bw + 12), 98 + row * 46
      local armed = F.confirm == e.id .. ":"
      W.ledButton(x, y, bw, 38, armed and "AGAIN = " .. BUTTON_LABEL[e.id] or BUTTON_LABEL[e.id],
        armed or (e.id == "export" and A.export ~= nil), { selected = F.sel == i })
      A.hit(x, y, bw, 38, { click = clickEntry(i, list), wheel = function(dy) F.dir(dy > 0 and "up" or "down") end })
    end
    return
  end
  local dir = {}
  for _, f in ipairs(F.demos or {}) do dir[#dir + 1] = { path = "demos/" .. f, name = f, demo = true } end
  for _, f in ipairs(F.files) do dir[#dir + 1] = { path = "songs/" .. f, name = f } end
  local files = #dir
  local col = W.AMBER
  local x, y, w, h = 4, 2, A.W - 8, A.H - 4
  local sx, sy = x + 14, y + 12
  local rowH, top = 22, 10
  local nVis = floor((h - 42 - top - 8) / rowH)
  local fsel = F.sel - #ITEMS
  if F.lastSel ~= fsel or not F.first then F.first, F.lastSel = fsel - floor(nVis / 2), fsel end
  F.first = max(1, min(F.first, files - nVis + 1))
  local first = F.first
  W.crt(x, y, w, h, string.format("SONGS  %d/%d", fsel, files), col, function(cw)
    lg.setFont(A.font)
    for k = first, min(files, first + nVis - 1) do
      local d = dir[k]
      local base = d.name:match("^(.*)%.%w+$") or d.name
      local g = A.songGenre(d.path, fileInfo(d.path)):upper()
      local line = string.format("%-24s%s", base:upper():sub(1, 23), d.demo and g or ((d.name:match("%.(%w+)$") or ""):upper()))
      local ry = top + (k - first) * rowH
      if k == fsel then
        lg.setColor(col[1], col[2], col[3], 0.9); lg.rectangle("fill", 6, ry, cw - 12, rowH - 2)
        lg.setColor(0.08, 0.04, 0.0); lg.print(line, 12, ry + 2)
      else
        lg.setColor(col[1] * 0.7 + 0.3, col[2] * 0.7 + 0.3, col[3] * 0.7 + 0.3, 0.95); lg.print(line, 12, ry + 2)
      end
    end
    if files == 0 then W.crtText("NO SONGS YET.", 12, top + 4, col) end
  end, { curve = 0.04, scan = 0.16, bloom = 0.08 })
  for k = first, min(files, first + nVis - 1) do
    A.hit(sx, sy + top + (k - first) * rowH, w - 52, rowH - 2, {
      click = clickEntry(#ITEMS + k, list),
      wheel = function(dy) F.dir(dy > 0 and "up" or "down") end,
    })
  end
  A.scrollBar(x + w - 34, sy + top, 14, nVis * rowH - 2, files, nVis, first, function(f) F.first = f end)
end

return F
