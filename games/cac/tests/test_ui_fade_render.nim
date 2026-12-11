## Exercise the actual GPU group mask, including premultiplied blending,
## layer order, UI scaling, and reallocation when the framebuffer changes.
import opengl, pixie, silky, vmath, windy
import ../scene/cardrenderer

when defined(emscripten):
  {.emit: "#include <emscripten.h>".}

let window = newWindow("UI edge fade test", ivec2(400, 300), visible = false)
window.makeContextCurrent()
loadExtensions()
doAssert glGetString(GL_VERSION) != nil, "The render test needs a working OpenGL context"
let atlas = newAtlasBuilder(64, 2)
let sk = newSilky(window, atlas.atlasImage, atlas.atlas)
var layer: UiFadeLayer
var framebuffer, texture: GLuint
glGenFramebuffers(1, framebuffer.addr)
glGenTextures(1, texture.addr)

proc verify(size: IVec2, scale: float32) =
  glBindTexture(GL_TEXTURE_2D, texture)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x.GLsizei,
    size.y.GLsizei, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
    GL_TEXTURE_2D, texture, 0)
  doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
  glDisable(GL_SCISSOR_TEST)
  glClearColor(0, 0, 1, 1)
  glClear(GL_COLOR_BUFFER_BIT)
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
  var actualFramebuffer: GLint
  glGetIntegerv(GL_FRAMEBUFFER_BINDING, actualFramebuffer.addr)
  doAssert actualFramebuffer.GLuint == framebuffer
  # Later popups retain their normal order above the captured group.
  sk.pushLayer(PopupsLayer)
  sk.drawRect(view * 0.5'f32 - vec2(6), vec2(12), rgbx(0, 255, 255, 255))
  sk.popLayer()
  sk.endUiWithFaces()

  proc sample(point: Vec2): array[4, uint8] =
    glReadPixels(floor(point.x * scale).GLint,
      size.y - 1 - floor(point.y * scale).GLint,
      1, 1, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)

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
  doAssert glGetError() == GL_NO_ERROR

for scale in [1'f32, 2]:
  verify(ivec2(400, 300), scale)
  verify(ivec2(320, 240), scale)
layer.close()
glDeleteTextures(1, texture.addr)
glDeleteFramebuffers(1, framebuffer.addr)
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
