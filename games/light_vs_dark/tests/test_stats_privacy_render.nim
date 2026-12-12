## Native LvD overlay output cannot depend on hidden live-player statistics.
import std/importutils
import opengl, windy/internal
import polyworld/viewers
import ../presets
include ../ui
privateAccess(Window)

proc main() =
  ## Exercises actual game role selection and the production overlay renderer.
  let window = newWindow("LvD private roster", ivec2(1000, 700),
    visible = false)
  defer:
    window.close()
    run = nil
    options.playerSlot = 0
    hudNetwork = nil
  window.makeContextCurrent()
  loadExtensions()
  pollEvents()
  let builder = newHudAtlas(2048)
  builder.addDefaultFonts()
  builder.addLobbyFonts()
  let badges = loadUnitSymbols()
  doAssert builder.addImage(unitSymbolKey(PeonUnit), badges[PeonUnit])
  let sk = newSilky(window, builder.atlasImage, builder.atlas)
  sk.applyThemePatches()
  var config = defaultLobbyConfig(2)
  config.players[0].name = "Local commander"
  config.players[1].name = "Hidden opponent"
  initializeLocalMatch(config, ["", ""])
  options.playerSlot = 1
  run.world.tick = 96
  resetHumanCommunication()
  resetMatchStats()
  # Hidden windows are not OS-focused. The persistent statistics toggle uses
  # the same production privacy and drawing path as held Tab.
  statsState.toggled = true
  var framebuffer, texture: GLuint
  glGenFramebuffers(1, framebuffer.addr)
  glGenTextures(1, texture.addr)
  defer:
    glDeleteTextures(1, texture.addr)
    glDeleteFramebuffers(1, framebuffer.addr)

  proc secrets(value: int64) =
    ## Changes hidden world totals and graph history without changing identity.
    run.world.players[1].goldGathered = value
    run.world.players[1].woodGathered = value * 2
    run.world.players[1].gold = value.int32
    run.world.players[1].wood = value.int32
    run.world.players[1].unitsLost = value.int32
    for kind in MetricKind:
      run.world.stats.values[1][kind] = value * (kind.ord + 1).int64
    run.history.frames.setLen(0)
    for tick in [0'i32, run.world.tick]:
      var frame = MetricFrame(tick: tick, rows: newSeq[MetricRow](2))
      for kind in MetricKind:
        frame.rows[1].values[kind] = value * (kind.ord + 1).int64
      frame.rows[1].hasCpu = true
      frame.rows[1].hasApm = true
      run.history.frames.add frame
    run.history.tickRate = TickRate
    run.history.interval = TickRate

  proc render(size: IVec2, mouse: Vec2): Image =
    ## Captures the game overlay directly into a native framebuffer.
    if window.size != size:
      window.size = size
      pollEvents()
    sk.uiScale = gameUiScale(window)
    window.state.perFrame = PerFrame()
    window.state.buttonDown = {KeyTab}
    window.state.mousePos = mouse.ivec2
    window.state.mousePrevPos = mouse.ivec2
    glBindTexture(GL_TEXTURE_2D, texture)
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x, size.y, 0,
      GL_RGBA, GL_UNSIGNED_BYTE, nil)
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
      GL_TEXTURE_2D, texture, 0)
    doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
    glViewport(0, 0, size.x, size.y)
    # Two identical frames settle the shared hover regions before comparison.
    for frame in 0 ..< 2:
      glDisable(GL_SCISSOR_TEST)
      glClearColor(28.0 / 255, 38.0 / 255, 34.0 / 255, 1)
      glClear(GL_COLOR_BUFFER_BIT)
      drawStatsOverlay(sk, window, [])
    doAssert glGetError() == GL_NO_ERROR
    result = newImage(size.x, size.y)
    glReadPixels(0, 0, size.x, size.y, GL_RGBA, GL_UNSIGNED_BYTE,
      result.data[0].addr)

  for size in [ivec2(640, 480), ivec2(1600, 1000)]:
    for mouse in [vec2(-100), size.vec2 * vec2(0.7, 0.5)]:
      secrets(10)
      let before = render(size, mouse)
      secrets(900000)
      let after = render(size, mouse)
      doAssert before.data == after.data,
        "Live-player roster pixels revealed hidden totals or history"
      var ink = 0
      for pixel in before.data:
        if pixel != rgbx(28, 38, 34, 255):
          inc ink
      doAssert ink > 1000, "The privacy comparison must render a visible roster"
  echo "PASS production live roster ignores hidden totals and graph history"

  options.playerSlot = 0
  secrets(10)
  let spectatorBefore = render(ivec2(1000, 700), vec2(-100))
  secrets(900000)
  let spectatorAfter = render(ivec2(1000, 700), vec2(-100))
  doAssert spectatorBefore.data != spectatorAfter.data,
    "Spectators must retain the full statistics presentation"
  echo "PASS spectators still render changing full statistics"

  run.world.over = true
  run.world.winner = 1
  discard render(ivec2(1000, 700), vec2(-100))
  run.world.over = false
  run.world.winner = -1
  options.playerSlot = 1
  run.historyPlayback = true
  let fromCachedResults = render(ivec2(1000, 700), vec2(-100))
  resetMatchStats()
  statsState.toggled = true
  let freshRoster = render(ivec2(1000, 700), vec2(-100))
  doAssert fromCachedResults.data == freshRoster.data,
    "Previous final statistics must not leak after returning to live-player history"
  secrets(10)
  doAssert render(ivec2(1000, 700), vec2(-100)).data == freshRoster.data,
    "Rewinding a live player's game must not reveal historical statistics"
  echo "PASS cached results and live-player history cannot bypass roster privacy"

main()
