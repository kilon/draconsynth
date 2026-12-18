-- scr_file.lua : save / load / new / export / quit
local A = require("app")
local Song = require("song")

local F = {}
local floor, min, max = math.floor, math.min, math.max

F.sel = 1
F.files = {}

local ITEMS = {
  { id = "save", label = "Save" },
  { id = "saveas", label = "Save as new file" },
  { id = "new", label = "New empty song", confirm = true },
  { id = "demo", label = "Load demo song", confirm = true },
  { id = "export", label = "Export song to WAV" },
  { id = "quit", label = "Quit Dragon Synth", confirm = true },
}

local function entries()
  local list = {}
  for _, it in ipairs(ITEMS) do list[#list + 1] = it end
  for _, f in ipairs(F.files) do list[#list + 1] = { id = "load", file = f, label = "Load  " .. f, confirm = true } end
  return list
end

function F.enter()
  F.files = A.listFiles("songs", { dsy = true, btk = true }, 1)
  F.confirm = nil
  F.sel = min(F.sel, #ITEMS + #F.files)
end

local function activate(e)
  local key = e.id .. ":" .. (e.file or "")
  if e.confirm and A.dirty and F.confirm ~= key then
    F.confirm = key
    A.say("You have unsaved changes - press A again to continue")
    return
  end
  F.confirm = nil
  if e.id == "save" then A.saveSong(false); F.enter()
  elseif e.id == "saveas" then A.saveSong(true); F.enter()
  elseif e.id == "new" then A.setSong(Song.new(), nil); A.say("New song")
  elseif e.id == "demo" then A.setSong(Song.demo(), nil); A.say("Demo song loaded")
  elseif e.id == "export" then A.startExport()
  elseif e.id == "quit" then love.event.quit()
  elseif e.id == "load" then A.loadSong(e.file) end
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

F.help = {
  "D-pad: choose   A: select   B: back to patterns   START: play song",
  "Songs: dragonsynth/gamedata/songs   WAV exports: gamedata/exports   samples, SFZ and SF2: gamedata/samples",
}

function F.draw()
  local lg = love.graphics
  local C = A.COL
  local list = entries()
  A.box(40, 76, A.W - 80, A.H - 136, "FILE", true)
  lg.setFont(A.font)
  local nVis = floor((A.H - 190) / 28)
  local first = max(1, min(F.sel - floor(nVis / 2), #list - nVis + 1))
  for i = first, min(#list, first + nVis - 1) do
    local y = 108 + (i - first) * 28
    if i == #ITEMS + 1 then lg.setColor(C.line); lg.line(60, y - 6, A.W - 60, y - 6) end
    if i == F.sel then lg.setColor(C.cursor); lg.rectangle("fill", 52, y - 4, A.W - 104, 26) end
    lg.setColor(i == F.sel and C.dark or (list[i].id == "load" and C.ins or C.text))
    lg.print(list[i].label, 70, y)
  end
  if #F.files == 0 then
    lg.setColor(C.dim)
    lg.print("No saved songs yet.", 70, 108 + #ITEMS * 28 + 10)
  end
end

return F
