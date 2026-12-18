-- Same settings on the TrimUI Brick and on the desktop:
-- a fixed 1024x768 window, exactly the Brick's screen.
function love.conf(t)
  t.identity = "dragonsynth"
  t.version = "11.5"
  t.window.title = "Dragon Synth"
  t.window.icon = "icon.png"
  t.window.width = 1024
  t.window.height = 768
  t.window.resizable = false
  t.window.vsync = 1
  t.window.highdpi = false
  t.modules.physics = false
  t.modules.video = false
  t.modules.touch = false
end
