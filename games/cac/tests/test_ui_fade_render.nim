## Exercise the actual GPU group mask, including premultiplied blending,
## layer order, UI scaling, and reallocation when the framebuffer changes.
import pixie, silky, vmath, windy
when defined(useMetal4):
  import silky/drawers/metal4
else:
  import silky/drawers/ogl
import polyworld/backends/passes/common
from polyworld/renderer import initRenderer
import ../scene/cardrenderer

when defined(emscripten):
  {.emit: "#include <emscripten.h>".}

let window = newWindow("UI edge fade test", ivec2(400, 300), visible = false)
initRenderer(window)
let atlas = newAtlasBuilder(64, 2)
let drawer =
  when defined(useMetal4):
    newDrawer(metalRenderer.ctx.device, atlas.atlasImage,
      ivec2(400, 300), MTLPixelFormatRGBA8Unorm)
  else:
    newDrawer(window, atlas.atlasImage)
let sk = newSilky(window, atlas.atlasImage, atlas.atlas, drawer)
var layer: UiFadeLayer

proc verify(size: IVec2, scale: float32) =
  when defined(useMetal4):
    beginFrame(size.x, size.y, color(0, 0, 1, 1))
  let target = newRenderTarget(size.x, size.y, depth = false)
  setTarget(target)
  clear(color(0, 0, 1, 1), depth = false)
  sk.uiScale = scale
  sk.beginUi(window, size)
  let
    view = size.vec2 / scale
    bounds = rect(view * 0.2'f32, view * 0.6'f32)
    width = min(view.x, view.y) * 0.1'f32
  # Work queued outside the captured group must survive.
  sk.drawRect(vec2(0), vec2(12), rgbx(255, 0, 255, 255))
  layer.beginFadeLayer(sk)
  sk.pushClipRect(bounds)
  sk.drawRect(bounds.xy, bounds.wh, rgbx(255, 0, 0, 255))
  sk.pushLayer(PopupsLayer)
  sk.drawRect(bounds.xy, bounds.wh, rgbx(0, 255, 0, 255))
  sk.popLayer()
  layer.endFadeLayer(sk, bounds, width)
  sk.popClipRect()
  doAssert gpuRenderer.target == target
  # Later popups retain their normal order above the captured group.
  sk.pushLayer(PopupsLayer)
  sk.drawRect(view * 0.5'f32 - vec2(6), vec2(12), rgbx(0, 255, 255, 255))
  sk.popLayer()
  sk.endUiWithFaces()

  let image = captureTargetImage(target)
  proc sample(point: Vec2): array[4, uint8] =
    let pixel = image[floor(point.x * scale).int,
      floor(point.y * scale).int]
    [pixel.r, pixel.g, pixel.b, pixel.a]

  let
    outside = sample(vec2(view.x - 2, view.y - 2))
    edge = sample(vec2(bounds.x, view.y * 0.5'f32))
    middle = sample(vec2(bounds.x + width * 0.5'f32, view.y * 0.5'f32))
    solid = sample(vec2(bounds.x + width * 1.5'f32, view.y * 0.5'f32))
    earlier = sample(vec2(4))
    popup = sample(view * 0.5'f32)
  doAssert outside[2] > 250 and outside[0] < 5 and outside[1] < 5
  doAssert edge[2] > 250 and edge[1] < 5
  # Fade once after composition: green/blue, without red from the covered layer.
  doAssert middle[0] < 5 and middle[1] in 115'u8 .. 140'u8 and
    middle[2] in 115'u8 .. 140'u8
  doAssert solid[1] > 250 and solid[0] < 5 and solid[2] < 5
  doAssert earlier[0] > 250 and earlier[2] > 250 and earlier[1] < 5
  doAssert popup[1] > 250 and popup[2] > 250 and popup[0] < 5
  when defined(useMetal4):
    endFrame(false)
  target.destroy()

for scale in [1'f32, 2]:
  verify(ivec2(400, 300), scale)
  verify(ivec2(320, 240), scale)
layer.close()
when defined(useMetal4):
  drawer.close()
  shutdownMetal()
window.close()
echo "GPU edge fade, grouped overlap, popup order, UI scaling and resizing passed."
when defined(emscripten):
  proc publishResult() =
    {.emit: """
    EM_ASM({
      document.body.replaceChildren();
      document.body.style.cssText = 'background:#080710;color:#faf2da';
      var result = document.createElement('p');
      result.textContent = 'GPU edge fade, grouped overlap, popup order, UI scaling and resizing passed.';
      document.body.appendChild(result);
    });
    """.}
  publishResult()
