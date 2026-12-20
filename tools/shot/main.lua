-- tools/shot/main.lua : screenshot harness for tools/screenshot.sh. Loads the real game (as main_real), shows each
-- screen listed in DS_SHOTS ("screen:lua setup,screen2:...") in the Brick layout when DS_BIG=1, saves PNGs into DS_OUT.
require("main_real")
local A = require("app")
local shots, out = {}, os.getenv("DS_OUT") or "."
for w in (os.getenv("DS_SHOTS") or "pattern"):gmatch("[^,]+") do shots[#shots + 1] = w end
local realLoad, realDraw = love.load, love.draw
local n, idx = 0, 1
function love.load(...)
  realLoad(...)
  -- DS_BIG=1: exactly what the Brick shows (Brick layout, no desktop-only buttons)
  if os.getenv("DS_BIG") == "1" then A.bigUI, A.onBrick = true, true else A.bigUI = false end
end
function love.draw()
  realDraw()
  n = n + 1
  local spec = shots[idx]
  if not spec then love.event.quit(); return end
  local name, setup = spec:match("^([^:]+):?(.*)$")
  if n == 2 then
    A.goScreen(name)
    if setup ~= "" then local f = load(setup, "setup", "t", setmetatable({ A = A }, { __index = _G })); f() end
  end
  if n == 40 then
    love.graphics.captureScreenshot(function(img)
      local f = io.open(out .. "/" .. idx .. "_" .. name .. ".png", "wb"); f:write(img:encode("png"):getString()); f:close()
    end)
  end
  if n == 42 then n, idx = 0, idx + 1 end
end
