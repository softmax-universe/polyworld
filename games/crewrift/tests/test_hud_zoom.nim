import
  std/importutils,
  windy/internal
include ../graphics

privateAccess(Window)

proc checkZoom() =
  ## Checks the native HUD, replay ribbon and map gestures at the same zoom.
  let window = newGameWindow(
    "Crewrift zoom",
    ivec2(1920, 1080),
    visible = false
  )
  defer:
    shutdownRenderer()
    window.close()
  pollEvents()
  let
    art = newHudArt()
    portrait = portraitKey(0)
  doAssert art.addImage(portrait, newImage(128, 128))
  let sk = newHudUi(window, crewSources(art))
  when RendererBackend == "opengl":
    let texture = sk.atlasTexture()
  var
    transport = initPlayer(live = true, durationTicks = 600)
    actionCam = initActionCam()
    following = false
  for scale in [1.0'f, 1.25'f, 1.5'f, 0.75'f]:
    sk.uiScale = scale
    let
      layout = initGameUiLayout(window.size.vec2 / scale, TransportHeight)
      panel = minimapPanel(layout.size)
      point = panel.origin + panel.minimapSize() * 0.5'f
    window.state.mousePos = (point * scale).ivec2
    window.state.buttonDown = {MouseLeft}
    window.state.perFrame = PerFrame(buttonPressed: {MouseLeft})
    var camera = initCamera(-1)
    camera.updateCamera(window, SimServer(), -1, 0, true, scale, actionCam)
    doAssert not camera.overview
    doAssert abs(camera.target.x) < 1 and abs(camera.target.z) < 1
    clearFrame(color(0, 0, 0, 1))
    sk.beginPixelUi(window)
    when RendererBackend == "opengl":
      doAssert sk.atlasTexture() == texture
    doAssert sk.atlas.entries[portrait] == art.atlas.entries[portrait]
    doAssert sk.atlas.entries[PanelPatch].rasterScale == scale
    doAssert sk.atlas.fonts["Room"].rasterScale == scale
    sk.label("Ship", 20, 20, 200, Ink, "Room")
    let
      first = sk.drawer.layers[NormalLayer][0]
      last = sk.drawer.layers[NormalLayer][2]
      pixels = (last.pos - first.pos) * scale
    doAssert length(pixels - (last.uv - first.uv)) < 0.001
    sk.drawPlate(panel.origin, panel.size, Panel)
    sk.drawReplayControls(window, transport, actionCam, following, layout)
    for layer in sk.drawer.layers:
      for vertex in layer:
        doAssert vertex.texture == 0
    sk.finishUi()
    let
      frame = readFrameImage(window.size.x, window.size.y)
      center = (point * scale).ivec2
      fill = frame[center.x, center.y]
    doAssert fill.b > fill.g and fill.g > fill.r and fill.r > 0

checkZoom()
echo "Crewrift HUD zoom passed."
