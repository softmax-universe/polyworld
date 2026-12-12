import
  std/os,
  opengl, pixie, silky, vmath, windy,
  polyworld/[rtscameras, viewers],
  ../[common, hudassets, maps, scenes, sim, ui]

const RepositoryRoot =
  currentSourcePath().parentDir.parentDir.parentDir.parentDir

proc preview() =
  ## Captures the live HUD without networking, microphones, or saved progress.
  setCurrentDir(RepositoryRoot)
  let
    outputPath =
      if paramCount() > 0: absolutePath(paramStr(1))
      else: RepositoryRoot / "output" / "monster-conversation.png"
    window = newGameWindow(
      "Monster voice preview",
      ivec2(1440, 900),
      vsync = false,
      visible = false
    )
  pollEvents()
  defer:
    window.close()
  let
    sk = newMonsterUi(window)
    world = newWorld(generateMap())
    cameraTarget = rtsFollowFrame(
      vec3(world.creature.position.x, 0, world.creature.position.y),
      34'f, 0.23'f)
    scene = newMonsterScene(window, world.map, sk)
    messages = @[
      Message(role: PlayerMessage,
        text: "Moss, gather wild berries and bring them to Willow."),
      Message(role: CreatureMessage,
        text: "Wild berries. I remember. I'll leave the farm alone.")
    ]
  defer:
    scene.close()
  var chat = initChatUi()
  if paramCount() > 1 and paramStr(2) == "zoomed":
    chat.zoomPercent = 150
  chat.updateScale(window.size.vec2)
  chat.voiceEnabled = true
  chat.voiceHasKey = true
  chat.conversationMode = true
  chat.voiceConnected = true
  chat.voiceListening = true
  chat.voiceStatus = "Listening..."
  for frame in 0 ..< 3:
    scene.drawScene(window, world, cameraTarget, 34'f, 0, chat.selection)
    sk.uiScale = chat.scale
    sk.beginUi(window, window.size)
    discard sk.drawUi(window, world, chat, messages, false, true, "",
      cameraTarget, 34'f, true)
    sk.endUi()
    if frame < 2:
      window.swapBuffers()
      pollEvents()
  let image = newImage(window.size.x, window.size.y)
  glReadPixels(0, 0, window.size.x, window.size.y,
    GL_RGBA, GL_UNSIGNED_BYTE, image.data[0].addr)
  image.flipVertical()
  createDir(outputPath.parentDir)
  image.writeFile(outputPath)
  echo "Saved ", outputPath

preview()
