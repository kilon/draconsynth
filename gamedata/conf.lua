-- Same settings on the TrimUI Brick and on the desktop: the layout is 1024x768, exactly the Brick's screen.
-- On the desktop the window can be resized; the whole interface (text included) is redrawn at the new size.
function love.conf(t)
  t.identity = "dragonsynth"
  t.version = "11.5"
  t.window.title = "DraconSynth"
  t.window.icon = "icon.png"
  t.window.width = 1024
  t.window.height = 768
  t.window.resizable = true
  t.window.minwidth = 512
  t.window.minheight = 384
  t.window.vsync = 1
  t.window.highdpi = false
  t.modules.physics = false
  t.modules.video = false
  t.modules.touch = false
end
