## Builds full-body production and summoning portraits from match models.
import std/tables
import opengl, pixie, silky, vmath
import polyworld/[characters, shadows, toon]
import appearances, content, symbols

const
  RenderSize = 256
  PortraitSize = 128

proc trainingPortraitKey(player: int32, kind: UnitKind): string =
  ## Identifies the exact roster slot, including its outfit and faction.
  "lvd_train_" & $player & "_" & $kind.ord

proc trainingPortrait*(sk: Silky, player: int32, kind: UnitKind): string =
  ## Shared lookup for production buttons, tooltips, and the building queue.
  result = trainingPortraitKey(player, kind)
  if result notin sk.atlas.entries:
    result = unitSymbolKey(kind)

proc summonPortrait*(sk: Silky, player: int32, spell: SpellKind): string =
  ## Summoning cards share the production portrait of their actual unit.
  let kind = case spell
    of RaiseDeadSpell: SkeletonUnit
    of SpidersSpell: SpiderUnit
    of DaemonSpell: SummonUnit
    else: return ""
  result = trainingPortraitKey(player, kind)
  if result notin sk.atlas.entries:
    result = ""

proc trainingPortraitCamera*(pose: CharacterPose, elevation = 1.1'f32):
    tuple[view, projection: Mat4, eye: Vec3] =
  ## Fits all posed geometry, including long weapons, before rasterization.
  let bounds = pose.toon.bounds
  if not pose.toon.boundsValid or bounds.max.y <= bounds.min.y:
    raise newException(ValueError, "The training portrait has no posed bounds.")
  let
    center = (bounds.min + bounds.max) * 0.5'f
    distance = max(6'f, (bounds.max - bounds.min).length * 2)
  result.eye = center + normalize(vec3(2, elevation, 4)) * distance
  result.view = lookAt(result.eye, center, vec3(0, 1, 0))
  var extent = 0.05'f
  for x in [bounds.min.x, bounds.max.x]:
    for y in [bounds.min.y, bounds.max.y]:
      for z in [bounds.min.z, bounds.max.z]:
        let point = result.view * vec4(x, y, z, 1)
        extent = max(extent, max(abs(point.x), abs(point.y)))
  extent *= 1.08'f
  result.projection = ortho(-extent, extent, -extent, extent,
    0.02'f, distance * 3)

proc centerModel(image: Image): Image =
  ## Fits the rendered silhouette and its equipment inside the icon.
  var
    left = image.width
    top = image.height
    right, bottom: int
  for y in 0 ..< image.height:
    for x in 0 ..< image.width:
      if image[x, y].a <= 8: continue
      left = min(left, x)
      top = min(top, y)
      right = max(right, x + 1)
      bottom = max(bottom, y + 1)
  if right <= left or bottom <= top:
    raise newException(ValueError, "The training portrait rendered no unit.")
  let
    crop = image.subImage(left, top, right - left, bottom - top)
    fit = (PortraitSize - 12).float32 / max(crop.width, crop.height).float32
    portrait = crop.resize(max(1, int(crop.width.float32 * fit)),
      max(1, int(crop.height.float32 * fit)))
  result = newImage(PortraitSize, PortraitSize)
  result.draw(portrait, translate(vec2(
    ((PortraitSize - portrait.width) div 2).float32,
    ((PortraitSize - portrait.height) div 2).float32)))

proc addTrainingPortraits*(builder: AtlasBuilder, scene: CharacterScene,
    models: openArray[array[UnitKind, CharacterModel]]) =
  ## Renders each distinct model once and packs it into the match's HUD atlas.
  var
    framebuffer, texture, depth: GLuint
    viewport: array[4, GLint]
    clearColor: array[4, GLfloat]
    readFbo, drawFbo, renderbuffer: GLint
  let
    hadScissor = glIsEnabled(GL_SCISSOR_TEST) == GL_TRUE
    hadDepth = glIsEnabled(GL_DEPTH_TEST) == GL_TRUE
    hadCull = glIsEnabled(GL_CULL_FACE) == GL_TRUE
    worldShadows = sunShadowsEnabled
    worldLight = scene.toon.lightDirection
  glGetIntegerv(GL_VIEWPORT, viewport[0].addr)
  glGetFloatv(GL_COLOR_CLEAR_VALUE, clearColor[0].addr)
  glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, readFbo.addr)
  glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, drawFbo.addr)
  glGetIntegerv(GL_RENDERBUFFER_BINDING, renderbuffer.addr)
  defer:
    sunShadowsEnabled = worldShadows
    scene.toon.lightDirection = worldLight
    glBindFramebuffer(GL_READ_FRAMEBUFFER, readFbo.GLuint)
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, drawFbo.GLuint)
    glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer.GLuint)
    glDeleteRenderbuffers(1, depth.addr)
    glDeleteTextures(1, texture.addr)
    glDeleteFramebuffers(1, framebuffer.addr)
    glViewport(viewport[0], viewport[1], viewport[2], viewport[3])
    glClearColor(clearColor[0], clearColor[1], clearColor[2], clearColor[3])
    if hadScissor: glEnable(GL_SCISSOR_TEST)
    if not hadDepth: glDisable(GL_DEPTH_TEST)
    if not hadCull: glDisable(GL_CULL_FACE)
  sunShadowsEnabled = false
  glGenFramebuffers(1, framebuffer.addr)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glGenTextures(1, texture.addr)
  glBindTexture(GL_TEXTURE_2D, texture)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, RenderSize, RenderSize,
    0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST.GLint)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
    texture, 0)
  glGenRenderbuffers(1, depth.addr)
  glBindRenderbuffer(GL_RENDERBUFFER, depth)
  glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT16,
    RenderSize, RenderSize)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT,
    GL_RENDERBUFFER, depth)
  if glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE:
    raise newException(ValueError, "Unable to allocate the training portrait framebuffer.")
  glViewport(0, 0, RenderSize, RenderSize)
  glDisable(GL_SCISSOR_TEST)
  glClearColor(0, 0, 0, 0)
  scene.toon.lightDirection = normalize(vec3(0.3, -0.7, -1))

  let image = newImage(RenderSize, RenderSize)
  var cached: Table[pointer, string]
  for player, roster in models:
    for kind in UnitKind:
      let
        model = roster[kind]
        key = trainingPortraitKey(player.int32, kind)
        identity = cast[pointer](model)
      if identity in cached:
        builder.atlas.entries[key] = builder.atlas.entries[cached[identity]]
        continue
      var pose: CharacterPose
      scene.prepareCharacter(pose, model, vec3(0), 1.25'f,
        model.clipIndex(kind.unitClip(IdleAnimation)), 0)
      let camera = pose.trainingPortraitCamera(
        elevation = (if kind == SpiderUnit: 3.8'f32 else: 1.1'f32))
      scene.toon.view = camera.view
      scene.toon.proj = camera.projection
      scene.toon.cameraPosition = camera.eye
      glDepthMask(GL_TRUE)
      glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
      scene.drawCharacter(pose)
      glReadPixels(0, 0, RenderSize, RenderSize, GL_RGBA, GL_UNSIGNED_BYTE,
        image.data[0].addr)
      image.flipVertical()
      if not builder.addImage(key, image.centerModel()):
        raise newException(ValueError, "The UI atlas is too small for training portraits.")
      cached[identity] = key
