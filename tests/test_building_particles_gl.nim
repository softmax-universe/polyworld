import
  opengl, vmath, windy,
  polyworld/particles

const Size = 320

let window = newWindow("Building fire fragment visibility", ivec2(Size, Size),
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
  eye = vec3(0, 3.4'f, 8)
  center = vec3(0, 2, 0)
  forward = normalize(center - eye)
  right = vec3(1, 0, 0)
  up = normalize(cross(right, forward))
  view = lookAt(eye, center, vec3(0, 1, 0))
  projection = ortho(-2.8'f, 2.8'f, -2.8'f, 2.8'f, 0.1'f, 20'f)
  matrix = projection * view
var system = initParticleSystem()
system.setBuildingFireTime(0)
system.refreshBuildingFire(1, vec3(0), vec3(2, 1.8'f, 2), 2, owner = 0)
system.setBuildingFireTime(1.3)

proc capture(sight: openArray[uint8], viewer = -1'i32): seq[uint8] =
  ## Renders the actual flames and smoke with production fog clipping.
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glViewport(0, 0, Size, Size)
  glDepthMask(GL_TRUE)
  glClearColor(0.5'f, 0.6'f, 0.5'f, 1)
  glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
  system.drawParticles(matrix, right, up, forward,
    visibility = sight, visibilityWidth = 4,
    visibilityOrigin = vec2(-2), viewer = viewer, clipToSight = true)
  result = newSeq[uint8](Size * Size * 4)
  glReadPixels(0, 0, Size, Size, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)
  doAssert glGetError() == GL_NO_ERROR

proc difference(a, b: seq[uint8]): int =
  ## Counts pixels whose rendered colors differ from the empty frame.
  for index in 0 ..< Size * Size:
    let offset = index * 4
    if a[offset] != b[offset] or a[offset + 1] != b[offset + 1] or
      a[offset + 2] != b[offset + 2]:
        inc result

var fullSight, hiddenSight, halfSight: array[16, uint8]
for z in 0 ..< 4:
  for x in 0 ..< 4:
    fullSight[z * 4 + x] = 255
    if x < 2:
      halfSight[z * 4 + x] = 255
let
  full = capture(fullSight)
  hidden = capture(hiddenSight)
  owned = capture(hiddenSight, viewer = 0)
  boundary = capture(halfSight)
doAssert full.difference(hidden) > 1000,
  "An active fire must produce visible flames and smoke."
doAssert owned == full,
  "Owned building effects must remain visible under the owner fog policy."
doAssert boundary.difference(hidden) > 100
doAssert boundary.difference(hidden) < full.difference(hidden)
var flames, smoke: int
for y in 0 ..< Size:
  for x in 0 ..< Size:
    let
      offset = (y * Size + x) * 4
      red = full[offset].int
      green = full[offset + 1].int
      blue = full[offset + 2].int
    if red > green + 20 and green > blue + 10:
      inc flames
    if red < hidden[offset].int - 5 and
      green < hidden[offset + 1].int - 5 and
      blue < hidden[offset + 2].int - 5:
        inc smoke
    if x >= Size div 2:
      for channel in 0 ..< 4:
        doAssert boundary[offset + channel] == hidden[offset + channel],
          "Enemy flame and smoke fragments must not spill into hidden cells."
    else:
      for channel in 0 ..< 4:
        doAssert boundary[offset + channel] == full[offset + channel],
          "Visible fragments must retain their normal flame and smoke color."
doAssert flames > 100, "The active effect must contain orange flame tongues."
doAssert smoke > 100,
  "Gray smoke must alpha-darken the scene instead of adding white light."

system.advanceParticles(10)
doAssert capture(fullSight) == full,
  "Paused simulation time must freeze fire and smoke even as wall time passes."
system.setBuildingFireTime(2.9)
let tail = capture(fullSight)
doAssert tail.difference(hidden) > 20,
  "Smoke should fade naturally after emission stops."
system.setBuildingFireTime(2 + BuildingFireTail + 0.01'f)
doAssert capture(fullSight) == hidden,
  "All flames and smoke must disappear after their finite tail."
system.closeParticles()
glDeleteRenderbuffers(1, depth.addr)
glDeleteTextures(1, texture.addr)
glDeleteFramebuffers(1, framebuffer.addr)
window.close()
echo "Building fire rendering passed: flame pixels=", flames,
  ", smoke pixels=", smoke, ", visible pixels=", full.difference(hidden),
  ", clipped pixels=", boundary.difference(hidden)
