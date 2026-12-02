import
  std/[os, strutils],
  chroma, gltf, opengl, pixie, vmath, windy,
  polyworld/[characters, chargen, shadows],
  ../games/light_vs_dark/[appearances, assets, content, trainingportraits]

const RenderSize = 512

type CaptureTarget = object
  framebuffer, color, depth: GLuint

proc createTarget(): CaptureTarget =
  ## Allocates a fixed-size capture target for hidden and Retina windows.
  glGenFramebuffers(1, result.framebuffer.addr)
  glBindFramebuffer(GL_FRAMEBUFFER, result.framebuffer)
  glGenRenderbuffers(1, result.color.addr)
  glBindRenderbuffer(GL_RENDERBUFFER, result.color)
  glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, RenderSize, RenderSize)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
    GL_RENDERBUFFER, result.color)
  glGenRenderbuffers(1, result.depth.addr)
  glBindRenderbuffer(GL_RENDERBUFFER, result.depth)
  glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24,
    RenderSize, RenderSize)
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT,
    GL_RENDERBUFFER, result.depth)
  if glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE:
    raise newException(ValueError, "Unable to allocate portrait framebuffer.")
  glBindFramebuffer(GL_FRAMEBUFFER, 0)

proc close(target: var CaptureTarget) =
  ## Releases the capture buffers before their OpenGL context closes.
  glDeleteRenderbuffers(1, target.depth.addr)
  glDeleteRenderbuffers(1, target.color.addr)
  glDeleteFramebuffers(1, target.framebuffer.addr)

proc selectedUnits(): set[UnitKind] =
  ## Limits regeneration with --units=KnightUnit,CatapultUnit when requested.
  result = {UnitKind.low .. UnitKind.high}
  for argument in commandLineParams():
    if argument == "--help":
      echo "gen_lvd_portraits [--units=KnightUnit,CatapultUnit]"
      quit(0)
    if not argument.startsWith("--units="):
      raise newException(ValueError, "Unknown portrait option: " & argument)
    result = {}
    for name in argument[8 .. ^1].split(','):
      result.incl parseEnum[UnitKind](name)

proc renderPortrait(
  window: Window,
  output: CaptureTarget,
  scene: CharacterScene,
  model: CharacterModel,
  kind: UnitKind
): Image =
  ## Captures special units whole and other characters in the existing crop.
  let
    height = UnitHeights[kind]
    target = vec3(0, height * 0.82'f, 0)
    extent = height * 0.39'f
    special = kind in {KnightUnit, CatapultUnit}
    clip = model.clipIndex(
      if special: kind.unitClip(IdleAnimation) else: "Idle_Loop")
    facing = if special: 1.25'f else: PI.float32 + 0.25'f
  var
    eye = target + vec3(0, 0.5'f, -10)
    view = lookAt(eye, target, vec3(0, 1, 0))
    projection = ortho(-extent, extent, -extent, extent, 0.02'f, 50'f)
    pose: CharacterPose
  scene.prepareCharacter(pose, model, vec3(0), facing, clip, 0.35'f)
  if special:
    let camera = pose.trainingPortraitCamera()
    eye = camera.eye
    view = camera.view
    projection = camera.projection
  for frame in 0 ..< 4:
    sunDepthPasses(window.size):
      scene.sunDepthPass = true
      scene.drawCharacter(pose)
    scene.sunDepthPass = false
    scene.beginCharacters(window, view, projection, eye)
    glBindFramebuffer(GL_FRAMEBUFFER, output.framebuffer)
    glViewport(0, 0, RenderSize, RenderSize)
    scene.renderer.clearScreen(color(0.10, 0.12, 0.16, 1))
    glEnable(GL_MULTISAMPLE)
    scene.drawCharacter(pose)
    scene.finishCharacters()
    if frame == 3:
      result = newImage(RenderSize, RenderSize)
      glReadPixels(
        0,
        0,
        RenderSize.GLsizei,
        RenderSize.GLsizei,
        GL_RGBA,
        GL_UNSIGNED_BYTE,
        result.data[0].addr
      )
      result.flipVertical()
    window.swapBuffers()
    pollEvents()

proc main() =
  ## Writes all LvD HUD portraits from the actual game roster and loader.
  let
    kinds = selectedUnits()
    manifest = readManifest(ChargenLibrary)
    roster = readCharacterRoster()
    window = newWindow(
      "LvD portraits",
      ivec2(RenderSize, RenderSize),
      visible = false,
      vsync = false,
      msaa = msaa4x
    )
  makeContextCurrent(window)
  loadExtensions()
  var target = createTarget()
  defer:
    target.close()
    window.close()
  initSunShadows(lightRadius = 4, lightDistance = 10)
  let scene = newCharacterScene(window)
  scene.useToonShading()
  scene.setToonHour(12)
  for player in 0'i32 ..< FactionCount:
    for kind in UnitKind:
      if kind notin kinds:
        continue
      let
        model = loadUnitModel(manifest, roster.players[player][kind.ord], kind)
        portrait = renderPortrait(window, target, scene, model, kind)
        output = unitPortraitPath(player, kind)
      createDir(output.parentDir)
      portrait.resize(256, 256).writeFile(output)
      echo output

main()
