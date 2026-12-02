import
  std/os,
  opengl, vmath, windy,
  polyworld/common,
  ../[siegestones, siegestonerenderer]

const Size = 256

let window = newWindow("LvD stone fragment visibility", ivec2(Size, Size),
  visible = false, vsync = false)
window.makeContextCurrent()
loadExtensions()
var framebuffer, texture, depth: GLuint
glGenFramebuffers(1, framebuffer.addr)
glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
glGenTextures(1, texture.addr)
glBindTexture(GL_TEXTURE_2D, texture)
glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, Size, Size, 0,
  GL_RGBA, GL_UNSIGNED_BYTE, nil)
glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
  GL_TEXTURE_2D, texture, 0)
glGenRenderbuffers(1, depth.addr)
glBindRenderbuffer(GL_RENDERBUFFER, depth)
glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, Size, Size)
glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT,
  GL_RENDERBUFFER, depth)
doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
let
  stone = loadSiegeStone(DataRoot / "vehicles/catapult-game.glb")
  view = lookAt(vec3(0, 3, 0), vec3(0), vec3(0, 0, -1))
  projection = ortho(-0.35'f, 0.35'f, -0.35'f, 0.35'f, 0.1'f, 10'f)
  matrix = projection * view
var renderer = initSiegeStoneRenderer(stone)

proc capture(
    sight: openArray[uint8], clip: bool,
    origin = vec2(-1), width = 2
): seq[uint8] =
  ## Renders the actual stone with the production per-fragment sight shader.
  renderer.updateSight(sight, width, origin)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glViewport(0, 0, Size, Size)
  glDepthMask(GL_TRUE)
  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
  glDisable(GL_DEPTH_TEST)
  glDepthMask(GL_FALSE)
  glEnable(GL_BLEND)
  glEnable(GL_CULL_FACE)
  glActiveTexture(GL_TEXTURE2)
  renderer.drawStone(vec3(0), 0, matrix, clip)
  var mask: GLboolean
  var active: GLint
  glGetBooleanv(GL_DEPTH_WRITEMASK, mask.addr)
  glGetIntegerv(GL_ACTIVE_TEXTURE, active.addr)
  doAssert mask == GL_FALSE
  doAssert glIsEnabled(GL_DEPTH_TEST) == GL_FALSE
  doAssert glIsEnabled(GL_BLEND) == GL_TRUE
  doAssert glIsEnabled(GL_CULL_FACE) == GL_TRUE
  doAssert active == GL_TEXTURE2.GLint
  result = newSeq[uint8](Size * Size * 4)
  glReadPixels(0, 0, Size, Size, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)
  doAssert glGetError() == GL_NO_ERROR

proc count(pixels: seq[uint8]): int =
  ## Counts non-background color samples.
  for i in 0 ..< Size * Size:
    if pixels[i * 4] != 0 or pixels[i * 4 + 1] != 0 or
      pixels[i * 4 + 2] != 0:
        inc result

let
  full = capture([255'u8, 255, 255, 255], true)
  hidden = capture([0'u8, 0, 0, 0], true)
  owned = capture([0'u8, 0, 0, 0], false)
  boundary = capture([255'u8, 0, 255, 0], true)
doAssert full.count > 1000
doAssert hidden.count == 0, "Enemy stone must disappear outside current sight"
doAssert owned == full, "Owned stone must stay fully visible through fog"
doAssert boundary.count > 100 and boundary.count < full.count
var
  visibleEdgePixels: int
  depths = newSeq[float32](Size * Size)
glReadPixels(0, 0, Size, Size, GL_DEPTH_COMPONENT, cGL_FLOAT, depths[0].addr)
for y in 0 ..< Size:
  for x in 0 ..< Size:
    let offset = (y * Size + x) * 4
    if x >= Size div 2:
      doAssert boundary[offset] == 0 and boundary[offset + 1] == 0 and
        boundary[offset + 2] == 0,
        "Enemy stone fragments must not spill across a sight-cell boundary"
      doAssert depths[y * Size + x] == 1,
        "Discarded fragments must not write depth into hidden terrain"
    else:
      for channel in 0 ..< 4:
        doAssert boundary[offset + channel] == full[offset + channel],
          "Visible stone fragments must retain their original color"
      if boundary[offset] > 0:
        inc visibleEdgePixels
        doAssert depths[y * Size + x] < 1,
          "Visible opaque stone fragments must write depth"
doAssert visibleEdgePixels > 100
doAssert capture([255'u8, 255, 255, 255], true, vec2(2)).count == 0
doAssert capture([255'u8], true).count == 0
doAssert capture([], true).count == full.count
renderer.close()
renderer.close()
glDeleteRenderbuffers(1, depth.addr)
glDeleteTextures(1, texture.addr)
glDeleteFramebuffers(1, framebuffer.addr)
window.close()
echo "Stone visibility passed: owned=", owned.count,
  ", hidden=", hidden.count, ", clipped boundary=", boundary.count
