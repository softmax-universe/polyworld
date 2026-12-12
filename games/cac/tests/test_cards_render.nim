## Verifies shared card baking, atlas sampling, and queued UI retention.

when defined(saveRenderCaptures):
  import std/os
import pixie, silky, vmath, windy
when defined(useMetal4):
  import silky/drawers/metal4
import polyworld/backends/passes/common
from polyworld/renderer import initRenderer, newGameUi, beginGameUi, finishUi,
  drawUiLayer, shutdownRenderer
import ../scene/[cardrenderer, table]
from ../scene/post import initPostFx, beginScene, present
import ../baseset

const
  Width = 800
  Height = 600

let window = newWindow("CaC shared card verification", ivec2(Width, Height),
  visible = false)
initRenderer(window)
when not PassTopLeftOrigin:
  let fixtureTarget = newRenderTarget(Width, Height)
  proc beginFrame(width, height: int, value: Color) =
    ## Clears the hidden offscreen fixture target.
    setTarget(fixtureTarget)
    clear(value)
  proc endFrame(present: bool) =
    ## Completes offscreen GL rendering without presenting a window.
    waitForGpu()
let builder = newAtlasBuilder(5632, 1)
builder.addFaceAssets()
let sources = newAtlasSources(builder, 1)
sources.addSvg("marker", """<svg viewBox="0 0 16 16">
  <rect width="16" height="16" fill="#ffffff"/></svg>""")
let
  sk = newGameUi(window, sources.build())
  state = FaceState(card: baseCards[3], power: -1, toughness: -1)
  projection = ortho(0.0'f, Width.float32, Height.float32, 0.0'f, -100.0'f, 100.0'f)
var
  cards = initCardRenderer()
  solids = initSolidRenderer()

for frame, scale in [1.0'f, 1.25'f]:
  beginFrame(Width, Height, color(0.03, 0.05, 0.08, 1))
  sk.uiScale = scale
  sk.beginGameUi(window, ivec2(Width, Height))
  doAssert sk.atlas.entries[CardBackKey] == builder.atlas.entries[CardBackKey]
  doAssert sk.atlas.entries["marker"].width == int(16 * scale)
  sk.drawImage("marker", vec2(4, 4))
  cards.clear()
  cards.addFace(sk, [vec3(420, 50, 0), vec3(420, 475, 0),
    vec3(720, 475, 0), vec3(720, 50, 0)], state)
  sk.drawFace(state, vec2(40, 50) / scale, vec2(300, 425) / scale)
  cards.addSurface(sk, [vec3(40, 510, 0), vec3(40, 590, 0),
    vec3(100, 590, 0), vec3(100, 510, 0)], CardBackKey)
  cards.draw(sk, projection)
  solids.clear()
  solids.addBox(vec3(600, 540, 0), vec3(100, 40, 10),
    vec4(0.1, 0.7, 0.2, 1))
  solids.draw(projection)
  sk.finishUi()
  sk.drawHudFaces()
  sk.isolatedDrawing(rect(370, 270, 4, 8)):
    sk.drawRect(vec2(368, 268), vec2(12, 12), rgbx(255, 0, 0, 255))
    sk.drawUiLayer(sk.drawer.layers[0], vec2(Width, Height), 2)
  let image = captureTargetImage(gpuRenderer.target)
  endFrame(false)
  doAssert image[8, 8].r > 240, "Face baking lost previously queued UI."
  doAssert (image[22, 8].r > 240) == (scale > 1)
  doAssert image[744, 544].r > 240 and image[744, 544].g < 10,
    "Supplied UI layers must honor their logical scale."
  doAssert image[752, 544].r < 20,
    "Scaled UI layers must retain their clipping bounds."
  var
    changed = 0
    difference = 0
    flippedDifference = 0
  for y in 55 ..< 470:
    for x in 45 ..< 335:
      let
        a = image[x, y]
        b = image[x + 380, y]
      if a.r.int + a.g.int + a.b.int > 80:
        inc changed
      difference += abs(a.r.int - b.r.int) + abs(a.g.int - b.g.int) +
        abs(a.b.int - b.b.int)
      let flipped = image[x + 380, 524 - y]
      flippedDifference += abs(a.r.int - flipped.r.int) +
        abs(a.g.int - flipped.g.int) + abs(a.b.int - flipped.b.int)
  doAssert changed > 60000, "The baked face did not render."
  # World UVs inset by half a texel, so textured edges may interpolate differently.
  doAssert difference < 415 * 290 * 12,
    "World and HUD card face blending differs."
  doAssert flippedDifference > difference * 3,
    "World and HUD card face orientation differs."
  var backPixels = 0
  for y in 512 ..< 588:
    for x in 42 ..< 98:
      let pixel = image[x, y]
      if pixel.r.int + pixel.g.int + pixel.b.int > 70:
        inc backPixels
  doAssert backPixels > 2000, "The shared Silky atlas did not render."
  doAssert image[600, 540].g > image[600, 540].r * 2,
    "The solid card geometry did not render."
  when defined(saveRenderCaptures):
    if frame == 0:
      createDir("tmp/backends")
      image.writeFile("tmp/backends/cac-cards.png")
  echo "Shared cards frame ", frame, ": ", changed,
    " face pixels; consistent world and HUD orientation."
# Current main's binder and HUD use these features on every selected backend.
proc quad(x, y, width, height, depth: float32): array[4, Vec3] =
  [vec3(x, y, depth), vec3(x, y + height, depth),
    vec3(x + width, y + height, depth), vec3(x + width, y, depth)]

let redImage = newImage(8, 8)
redImage.fill(rgbx(255, 0, 0, 255))
let red = imageTexture(redImage)
var effects = initPostFx()
effects.settings.enabled = true
beginFrame(Width, Height, color(0, 0, 0, 1))
effects.beginScene(ivec2(Width, Height), 0.1, 100)
clear(color(0, 0, 0, 1))
cards.clear()
cards.addTextured(quad(20, 20, 100, 100, 20), red, vec2(8))
cards.addTextured(quad(140, 20, 100, 100, 20), red, vec2(8),
  materialHsv = vec4(1'f32 / 3, 1, 1, 1))
# The second overlapping quad is farther away but must paint over the first.
cards.addTextured(quad(260, 20, 100, 100, 20), red, vec2(8))
cards.addTextured(quad(260, 20, 100, 100, -20), red, vec2(8),
  materialHsv = vec4(1'f32 / 3, 1, 1, 1))
cards.addTextured(quad(380, 20, 100, 100, 20), red, vec2(8))
cards.draw(sk, projection, depthTest = false)
cards.clear()
cards.addTextured(quad(380, 20, 100, 100, -40), red, vec2(8),
  materialHsv = vec4(2'f32 / 3, 1, 1, 1))
cards.draw(sk, projection)
let scene = captureTargetImage(gpuRenderer.target)
doAssert scene[70, 70].r > 245 and scene[70, 70].g < 10,
  "An ordinary textured card lost its pigment."
doAssert scene[190, 70].g > 245 and scene[190, 70].r < 10,
  "Consecutive batches must keep independent material adjustments."
doAssert scene[310, 70].g > 245 and scene[310, 70].r < 10,
  "Binder quads must obey painter order when depth testing is disabled."
doAssert scene[430, 70].b > 245 and scene[430, 70].r < 10,
  "Painter-only card drawing must leave depth available for later scene draws."
doAssert scene[70, 70].a < 5 and scene[190, 70].a < 5 and
  scene[10, 10].a > 250,
  "Card faces must clear scene alpha so FXAA leaves their text sharp."
when PassTopLeftOrigin:
  effects.present(ivec2(Width, Height))
else:
  effects.present(ivec2(Width, Height), fixtureTarget.framebuffer)
endFrame(false)

beginFrame(Width, Height, color(0, 0, 0, 1))
sk.uiScale = 1
sk.beginGameUi(window, ivec2(Width, Height))
sk.pushClipRect(rect(100, 100, 100, 150))
sk.drawFace(state, vec2(40, 50), vec2(300, 425))
sk.popClipRect()
sk.endUiWithFaces()
let clipped = captureTargetImage(gpuRenderer.target)
endFrame(false)
var clippedPixels = 0
for y in 100 ..< 250:
  for x in 100 ..< 200:
    let pixel = clipped[x, y]
    if pixel.r.int + pixel.g.int + pixel.b.int > 60:
      inc clippedPixels
for point in [ivec2(90, 150), ivec2(210, 150), ivec2(150, 90), ivec2(150, 260)]:
  let pixel = clipped[point.x, point.y]
  doAssert pixel.r < 5 and pixel.g < 5 and pixel.b < 5,
    "Cached HUD faces must respect their queued UI clipping bounds."
doAssert clippedPixels > 5000, "Clipping must retain the visible card interior."
red.destroy()
echo "Shared card materials, painter order, FXAA mask, and HUD clipping passed."
when defined(useMetal4):
  sk.drawer.close()
elif not PassTopLeftOrigin:
  fixtureTarget.destroy()
shutdownRenderer()
window.close()
