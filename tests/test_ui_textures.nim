## Exercises atlas and independent UI images through the selected renderer.

import
  std/[math, os],
  chroma, pixie, silky, vmath, windy,
  polyworld/renderer

when defined(useMetal4):
  import silky/drawers/metal4 as uiDrawer

const Backend =
  when defined(useMetal4): "metal"
  elif defined(useDirectX): "directx"
  elif defined(useVulkan): "vulkan"
  else: "opengl"

proc nearPixel(image: Image, x, y: int, expected: ColorRGBX) =
  ## Allows small backend differences in color rounding.
  let actual = image[x, y]
  doAssert abs(actual.r.int - expected.r.int) <= 2 and
    abs(actual.g.int - expected.g.int) <= 2 and
    abs(actual.b.int - expected.b.int) <= 2 and
    abs(actual.a.int - expected.a.int) <= 2,
    "Unexpected UI pixel at " & $x & "," & $y & ": " & $actual

proc filledImage(value: ColorRGBX): Image =
  ## Creates a small opaque or translucent test image.
  result = newImage(4, 4)
  for pixel in result.data.mitems:
    pixel = value

let stripes = newImage(4, 4)
for y in 0 ..< stripes.height:
  for x in 0 ..< stripes.width:
    stripes[x, y] = if x < 2: rgbx(255, 0, 0, 255)
      else: rgbx(0, 255, 0, 255)

createDir("tmp")
let
  atlasPath = "tmp/ui-textures-" & Backend & ".png"
  builder = newAtlasBuilder(32, 1)
doAssert builder.addImage("stripes", stripes)
builder.write(atlasPath)

# Windows can widen a hidden decorated window to its minimum client width.
# UI coordinates belong to the offscreen target regardless of the window size.
let targetSize = ivec2(64, 64)
let window = newWindow("UI texture composition", targetSize,
  visible = false, vsync = false)
initRenderer(window)
let sk = newGameUi(window, atlasPath)
removeFile(atlasPath)
var target = newFrameTarget(targetSize.x.int, targetSize.y.int)
pushFrameTarget(target)

let
  green = sk.allocateUiTexture(4, 4)
  translucent = sk.allocateUiTexture(4, 4)
  nearest = sk.allocateUiTexture(4, 4, nearest = true)
sk.uploadUiTextureRows(green, filledImage(rgbx(0, 255, 0, 255)), 0, 4)
sk.uploadUiTextureRows(translucent, filledImage(rgbx(128, 128, 0, 128)), 0, 4)
sk.uploadUiTextureRows(nearest, stripes, 0, 4)

clearFrame(color(0, 0, 0, 1))
sk.uiScale = 1
sk.beginGameUi(window, targetSize)
sk.drawRect(vec2(0), vec2(64), rgbx(255, 0, 0, 255))
sk.drawTexture(green, vec2(8), vec2(32), vec2(4))
sk.drawRect(vec2(24), vec2(32), rgbx(0, 0, 255, 255))
sk.drawTexture(translucent, vec2(32), vec2(16), vec2(4))
sk.finishUi()
let composed = readFrameImage(64, 64)
composed.nearPixel(4, 4, rgbx(255, 0, 0, 255))
composed.nearPixel(12, 12, rgbx(0, 255, 0, 255))
composed.nearPixel(28, 28, rgbx(0, 0, 255, 255))
composed.nearPixel(36, 36, rgbx(128, 128, 127, 255))

# Offscreen cards submit a UI layer directly rather than ending a UI frame.
clearFrame(color(0, 0, 0, 1))
sk.beginGameUi(window, targetSize)
sk.drawRect(vec2(0), vec2(64), rgbx(255, 0, 0, 255))
sk.drawTexture(green, vec2(8), vec2(32), vec2(4))
sk.drawRect(vec2(24), vec2(32), rgbx(0, 0, 255, 255))
sk.drawUiLayer(sk.drawer.layers[0], targetSize.vec2, sk.uiScale)
sk.endUiShared()
let layer = readFrameImage(64, 64)
layer.nearPixel(4, 4, rgbx(255, 0, 0, 255))
layer.nearPixel(12, 12, rgbx(0, 255, 0, 255))
layer.nearPixel(28, 28, rgbx(0, 0, 255, 255))

proc drawIndependent(): Image =
  ## Reads back the independently sampled texture after a row update.
  clearFrame(color(0, 0, 0, 1))
  sk.uiScale = 1
  sk.beginGameUi(window, targetSize)
  sk.setUiAtlasMagnification(false)
  sk.drawTexture(nearest, vec2(8), vec2(32), vec2(4))
  sk.finishUi()
  readFrameImage(64, 64)

# Atlas magnification changes must not alter independent texture filtering.
let enlarged = drawIndependent()
enlarged.nearPixel(23, 16, rgbx(255, 0, 0, 255))
enlarged.nearPixel(24, 16, rgbx(0, 255, 0, 255))

# Updating a subset of rows must retain the untouched rows of the image.
for y in 2 ..< stripes.height:
  for x in 0 ..< stripes.width:
    stripes[x, y] = rgbx(0, 0, 255, 255)
sk.uploadUiTextureRows(nearest, stripes, 2, 2)
let updated = drawIndependent()
updated.nearPixel(12, 12, rgbx(255, 0, 0, 255))
updated.nearPixel(32, 12, rgbx(0, 255, 0, 255))
updated.nearPixel(12, 32, rgbx(0, 0, 255, 255))
updated.nearPixel(32, 32, rgbx(0, 0, 255, 255))

# The same atlas sprite uses crisp integer magnification or smooth filtering.
for crisp in [true, false, true]:
  clearFrame(color(0, 0, 0, 1))
  sk.uiScale = 4
  sk.beginGameUi(window, targetSize)
  sk.setUiAtlasMagnification(crisp)
  sk.drawImage("stripes", vec2(2))
  sk.finishUi()
  let atlas = readFrameImage(64, 64)
  if crisp:
    atlas.nearPixel(15, 12, rgbx(255, 0, 0, 255))
    atlas.nearPixel(16, 12, rgbx(0, 255, 0, 255))
  else:
    doAssert atlas[15, 12].r in 100'u8 .. 220'u8
    doAssert atlas[15, 12].g in 30'u8 .. 150'u8

sk.deleteUiTexture(green)
sk.deleteUiTexture(translucent)
sk.deleteUiTexture(nearest)
# Removing a stale image again is safe during screen teardown.
sk.deleteUiTexture(green)
sk.deleteUiTexture(translucent)
sk.deleteUiTexture(nearest)

block:
  # This font ships in the repository, so the fixture needs no game art.
  const
    FontPath = "experiments/voice/assets/IBMPlexSans-Regular.ttf"
    Mark = """<svg viewBox="0 0 16 8">
      <rect width="8" height="8" fill="#0000ff"/>
      <rect x="8" width="8" height="8" fill="#ffff00"/>
    </svg>"""
  let sources = newAtlasSources(builder, 1)
  sources.addSvg("mark", Mark)
  sources.addFont(FontPath, "Label", 14, @["H"], dynamic = true)
  let
    live = newGameUi(window, sources.build(1.25'f))
    measured = live.getTextSize("Label", "H")
    fixed = builder.atlas.entries["stripes"]
  doAssert live.uiScale == 1.25'f
  when defined(useMetal4):
    let borrowed = live.atlasTexture()
  var baseSize = 0
  for scale in [1.0'f, 1.25'f, 2.0'f, 1.0'f]:
    live.uiScale = scale
    # Repeated frames reuse the atlas. Returning to 1x must restore its pixels.
    for frame in 0 .. 1:
      clearFrame(color(0, 1, 0, 1))
      let previous = live.atlas
      live.beginGameUi(window, targetSize)
      when defined(useMetal4):
        doAssert live.atlasTexture() == borrowed
        doAssert borrowed.width == live.atlas.size
        doAssert borrowed.height == live.atlas.size
      if baseSize == 0:
        baseSize = live.atlas.size
      if scale == 2:
        doAssert live.atlas.size > baseSize
      elif scale == 1:
        doAssert live.atlas.size == baseSize
      doAssert (previous == live.atlas) == (frame == 1)
      doAssert live.atlas.entries["stripes"] == fixed
      doAssert live.atlas.entries["mark"].width == int(16 * scale)
      doAssert live.atlas.fonts["Label"].rasterScale == scale
      doAssert live.getTextSize("Label", "H") == measured
      live.drawImage("mark", vec2(4))
      discard live.drawText(
        "Label",
        "H",
        vec2(4.3'f, 14.7'f),
        rgbx(255, 255, 255, 255)
      )
      live.drawImage("stripes", vec2(24, 4))
      let vertices = live.drawer.layers[0]
      doAssert vertices.len == 18
      for index in [0, 6]:
        let
          first = vertices[index]
          last = vertices[index + 2]
          origin = first.pos * scale
          extent = (last.pos - first.pos) * scale
        doAssert abs(origin.x - round(origin.x)) < 0.001'f
        doAssert abs(origin.y - round(origin.y)) < 0.001'f
        doAssert length(extent - (last.uv - first.uv)) < 0.001'f
      for vertex in vertices:
        doAssert vertex.texture == 0
      live.finishUi()
      let
        pixels = readFrameImage(64, 64)
        edge = int(12 * scale)
        row = int(8 * scale)
      # Replacing the atlas preserves the scene already on the render target.
      pixels.nearPixel(0, 0, rgbx(0, 255, 0, 255))
      pixels.nearPixel(edge - 1, row, rgbx(0, 0, 255, 255))
      pixels.nearPixel(edge, row, rgbx(255, 255, 0, 255))
      pixels.nearPixel(int(25 * scale), int(6 * scale), rgbx(255, 0, 0, 255))
  # Direct layer draws must see new glyphs on their first frame too.
  for text in ["é", "W"]:
    clearFrame(color(0, 0, 0, 1))
    live.beginGameUi(window, targetSize)
    doAssert text notin live.atlas.fonts["Label"].entries
    discard live.drawText("Label", text, vec2(4), rgbx(255, 255, 255, 255))
    if text == "é":
      live.drawUiLayer(live.drawer.layers[0], targetSize.vec2, live.uiScale)
      live.endUiShared()
    else:
      live.finishUi()
    doAssert text in live.atlas.fonts["Label"].entries
    doAssert not live.builder.takeGlyphUpdate().success
    let pixels = readFrameImage(64, 64)
    var visible = false
    for pixel in pixels.data:
      if pixel.r > 128:
        visible = true
        break
    doAssert visible, "Missing first frame of " & text
  when defined(useMetal4):
    uiDrawer.close(live.drawer)

popFrameTarget()
target.destroyFrameTarget()
when defined(useMetal4):
  uiDrawer.close(sk.drawer)
shutdownRenderer()
window.close()
echo "UI image ordering, alpha, row updates, filtering and atlas zoom passed"
