## Exercises atlas and independent UI images through the selected renderer.

import
  std/os,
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
  let actual = image[x, y]
  doAssert abs(actual.r.int - expected.r.int) <= 2 and
    abs(actual.g.int - expected.g.int) <= 2 and
    abs(actual.b.int - expected.b.int) <= 2 and
    abs(actual.a.int - expected.a.int) <= 2,
    "Unexpected UI pixel at " & $x & "," & $y & ": " & $actual

proc filledImage(value: ColorRGBX): Image =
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
popFrameTarget()
target.destroyFrameTarget()
when defined(useMetal4):
  uiDrawer.close(sk.drawer)
shutdownRenderer()
window.close()
echo "UI image ordering, alpha, row updates and texture filtering passed"
