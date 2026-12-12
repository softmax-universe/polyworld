import
  std/[math, monotimes, os, times],
  chroma, pixie, silky, vmath,
  polyworld/[chrome, gameuis, viewers],
  ../[homes, skins]
when defined(useMetal4):
  import silky/drawers/metal4 as uiDrawer

proc close(a, b: Vec2): bool =
  ## Compares screen and atlas coordinates after a float round trip.
  abs(a.x - b.x) < 0.001'f and abs(a.y - b.y) < 0.001'f

proc checkNative(sk: Silky, index: int) =
  ## Requires one framebuffer pixel per atlas pixel on a fixed-size quad.
  let
    a = sk.drawer.layers[NormalLayer][index]
    b = sk.drawer.layers[NormalLayer][index + 2]
  for pos in [a.pos, b.pos]:
    let pixel = pos * sk.uiScale
    doAssert close(pixel, vec2(round(pixel.x), round(pixel.y)))
  doAssert close((b.pos - a.pos) * sk.uiScale, b.uv - a.uv)

proc checkPlayIcon(sk: Silky, window: Window) =
  ## Resizing at constant scale must keep the same texture and raster.
  let
    atlas = sk.atlas
    texture = sk.atlasTexture()
    size = ivec2(256)
  var target = newFrameTarget(size.x.int, size.y.int)
  pushFrameTarget(target)
  defer:
    popFrameTarget()
    target.destroyFrameTarget()
  clearFrame(color(0, 0, 0, 1))
  sk.beginGameUi(window, size)
  doAssert sk.atlas == atlas
  sk.drawImage("play", vec2(0))
  sk.finishUi()
  doAssert sk.atlasTexture() == texture
  let
    frame = readFrameImage(size.x.int, size.y.int)
    center = atlas.entries["play"].width div 2
  doAssert frame[center, center].r > 220
  doAssert frame[center, 0].r == 0

proc checkZoom() =
  ## Exercises labels, fixed artwork and SVGs through the active game renderer.
  let window = newGameWindow(
    "Light vs Dark",
    ivec2(1672, 942),
    visible = false
  )
  defer:
    shutdownRenderer()
    window.close()
  var target = newFrameTarget(window.size.x.int, window.size.y.int)
  pushFrameTarget(target)
  defer:
    popFrameTarget()
    target.destroyFrameTarget()
  let art = newLvdArt()
  art.addHomeAssets()
  let
    sk = newLvdUi(window, art)
    world = art.atlas.fonts["WorldName"]
    measured = sk.getTextSize("Default", "Player")
    at = vec2(10.3'f, 12.7'f)
  when defined(useMetal4):
    defer:
      uiDrawer.close(sk.drawer)
  when RendererBackend == "opengl":
    let texture = sk.atlasTexture()
    doAssert texture != 0
  doAssert "gold" in art.atlas.entries
  doAssert "play" notin art.atlas.entries
  doAssert "settings" notin art.atlas.entries
  doAssert "button.9patch" notin art.atlas.entries
  doAssert "home-button-single-player" notin art.atlas.entries
  var previousHeight = 0.0'f
  for scale in [0.25'f, 0.5'f, 1.0'f, 1.1'f, 1.25'f, 1.5'f, 2.0'f, 4.0'f]:
    sk.uiScale = scale
    let start = getMonoTime()
    sk.beginPixelUi(window)
    let atlas = sk.atlas
    echo "Scale ", scale, ", atlas side ", atlas.size, ", rebuild ",
      (getMonoTime() - start).inMilliseconds, " ms"
    when RendererBackend == "opengl":
      doAssert sk.atlasTexture() == texture
    doAssert atlas.fonts["WorldName"] == world
    doAssert atlas.entries["gold"] == art.atlas.entries["gold"]
    doAssert close(sk.getTextSize("Default", "Player"), measured)
    for name, font in atlas.fonts:
      if name != "WorldName":
        doAssert font.pixelScale == scale, name
    for name, entry in atlas.entries:
      if name notin art.atlas.entries:
        doAssert entry.rasterScale == scale, name
    discard sk.drawText("Default", "W", at, rgbx(255, 255, 255, 255))
    sk.checkNative(0)
    let
      vertices = sk.drawer.layers[NormalLayer]
      height = (vertices[2].pos.y - vertices[0].pos.y) * scale
    doAssert height > previousHeight
    previousHeight = height
    sk.drawPanel(GameUiPanel(origin: at, size: vec2(220, 70)))
    sk.checkNative(6)
    doAssert sk.getImageSize("play") == vec2(48)
    doAssert sk.getImageSize("settings") == vec2(26)
    doAssert sk.getImageSize("settings.60") == vec2(60)
    for name in ["check.on", "droparrow", "diplomacy.check.on",
        "team.handle", "home-button-single-player", "play", "loop.26",
        "settings", "settings.60", "speed_16x"]:
      let index = sk.drawer.layers[NormalLayer].len
      sk.drawSprite(name, at, sk.getImageSize(name))
      sk.checkNative(index)
    sk.drawSprite("gold", at, vec2(24))
    let last = sk.drawer.layers[NormalLayer][^1]
    doAssert close(last.pos, at + vec2(0, 24))
    for vertex in sk.drawer.layers[NormalLayer]:
      doAssert vertex.texture == 0
    sk.finishUi()
    sk.checkPlayIcon(window)
    when RendererBackend == "opengl":
      doAssert glGetError() == GL_NO_ERROR
  let path = getEnv("LVD_HOME_FIXTURE")
  if path.len > 0:
    uiScaleMode = CustomUiScale
    uiScalePercent = round(100.0'f / window.uiDensity).int
    var focus = 0
    discard sk.drawLvdHome(window, focus)
    sk.finishUi()
    let frame = readFrameImage(window.size.x.int, window.size.y.int)
    frame.writeFile(path)

checkZoom()
echo "LvD native text, SVG controls and scaled game artwork passed."
