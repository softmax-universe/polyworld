## Native scoreboard pixels cover every observer row and disappear for players.
import std/importutils
import opengl, windy/internal
import polyworld/viewers
include ../ui
privateAccess(Window)

const Background = rgbx(28, 38, 34, 255)

proc fixture(count: int): seq[ColorRGBX] =
  ## Supplies real score counters without generating unrelated map terrain.
  run = Game(world: World(stats: newCombatStats(count)))
  run.world.players.setLen(count)
  run.world.diplomacy = initDiplomacy(count)
  run.replayData.config.players = unnamedPlayers(count)
  for player in 0 ..< count:
    run.replayData.config.players[player].name = "Commander " & $(player + 1)
    run.world.stats.values[player][KillsMetric] = player.int64
    run.world.players[player].unitsLost = player.int32 + 2
    result.add rgbx(uint8(70 + player mod 4 * 40),
      uint8(210 - player mod 4 * 30), uint8(100 + player mod 3 * 50), 255)
  options.playerSlot = 0
  hudNetwork = nil
  hudResultsNetwork = nil
  resetHumanCommunication()
  resetMatchStats()

proc changedInside(before, after: Image, panel: GameUiPanel,
    scale: float32): int =
  ## Requires altered glyphs to stay in the intended row or score cell.
  doAssert before.width == after.width and before.height == after.height
  for y in 0 ..< before.height:
    for x in 0 ..< before.width:
      if before[x, y] == after[x, y]:
        continue
      inc result
      doAssert panel.contains(vec2(x.float32 + 0.5, y.float32 + 0.5) / scale),
        "A player's changed data moved another row or escaped its score cell"
  doAssert result > 0, "The selected player's values must be drawn"

proc main() =
  ## Exercises the production observer scoreboard and its actual scroll input.
  let window = newWindow("LvD spectator scoreboard", ivec2(1600, 1000),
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
  let sk = newSilky(window, builder.atlasImage, builder.atlas)
  sk.applyThemePatches()
  uiScaleMode = AutoUiScale
  var framebuffer, texture: GLuint
  glGenFramebuffers(1, framebuffer.addr)
  glGenTextures(1, texture.addr)
  defer:
    glDeleteTextures(1, texture.addr)
    glDeleteFramebuffers(1, framebuffer.addr)

  proc render(colors: openArray[ColorRGBX], size: IVec2,
      scroll = 0'f, mouse = vec2(-100)): Image =
    ## Draws only the actual score helper into a native framebuffer.
    if window.size != size:
      window.size = size
      pollEvents()
    sk.uiScale = gameUiScale(window)
    window.state.perFrame = PerFrame(scrollDelta: vec2(0, scroll))
    window.state.mousePos = (mouse * sk.uiScale).ivec2
    window.state.mousePrevPos = window.state.mousePos
    window.state.buttonDown = {}
    glBindTexture(GL_TEXTURE_2D, texture)
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x, size.y, 0,
      GL_RGBA, GL_UNSIGNED_BYTE, nil)
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
      GL_TEXTURE_2D, texture, 0)
    doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
    glViewport(0, 0, size.x, size.y)
    glDisable(GL_SCISSOR_TEST)
    glClearColor(28.0 / 255, 38.0 / 255, 34.0 / 255, 1)
    glClear(GL_COLOR_BUFFER_BIT)
    sk.beginUi(window, window.size)
    sk.drawSpectatorScores(window, colors)
    sk.endUi()
    doAssert glGetError() == GL_NO_ERROR
    result = newImage(size.x, size.y)
    glReadPixels(0, 0, size.x, size.y, GL_RGBA, GL_UNSIGNED_BYTE,
      result.data[0].addr)
    result.flipVertical()

  for count in [4, 8]:
    var colors = fixture(count)
    let size = if count == 4: ivec2(640, 480) else: ivec2(1600, 1000)
    let baseline = render(colors, size)
    let slots = currentLayout(window).spectatorScoreLayout(count)
    doAssert slots.maxScroll == 0, "Common rosters must show every player"
    for player in 0 ..< count:
      let before = render(colors, size)
      run.world.stats.values[player][KillsMetric] += 80
      let after = render(colors, size)
      let row = slots.spectatorScoreRow(player)
      discard changedInside(before, after, row.metrics[1], sk.uiScale)
    let last = count - 1
    let row = slots.spectatorScoreRow(last)
    let beforeName = render(colors, size)
    run.replayData.config.players[last].name = "Final commander"
    discard changedInside(beforeName, render(colors, size), row.name, sk.uiScale)
    let beforeTowers = render(colors, size)
    run.world.buildings.add Building(owner: last.int32, kind: TowerBuilding,
      state: BuildingComplete, hp: 100)
    discard changedInside(beforeTowers, render(colors, size),
      row.metrics[0], sk.uiScale)
    let beforeLosses = render(colors, size)
    run.world.players[last].unitsLost += 80
    discard changedInside(beforeLosses, render(colors, size),
      row.metrics[2], sk.uiScale)
    let beforeColor = render(colors, size)
    colors[last] = rgbx(245, 65, 75, 255)
    discard changedInside(beforeColor, render(colors, size), row.panel, sk.uiScale)
    doAssert baseline.data != render(colors, size).data
  echo "PASS every player row renders its own name, color, towers, kills and deaths"

  let colors = fixture(64)
  let size = ivec2(640, 480)
  discard render(colors, size)
  let slots = currentLayout(window).spectatorScoreLayout(64)
  doAssert slots.maxScroll > 0
  let mouse = slots.body.origin + slots.body.size / 2
  discard render(colors, size, scroll = -10000, mouse = mouse)
  doAssert spectatorScoreScroll == slots.maxScroll
  let beforeLast = render(colors, size)
  run.world.stats.values[63][KillsMetric] += 80
  let afterLast = render(colors, size)
  discard changedInside(beforeLast, afterLast,
    slots.spectatorScoreRow(63, slots.maxScroll).metrics[1], sk.uiScale)
  run.world.stats.values[0][KillsMetric] += 80
  doAssert render(colors, size).data == afterLast.data,
    "Offscreen rows must remain clipped while the final player is visible"
  echo "PASS wheel scrolling reaches the last player in a 64-player roster"

  options.playerSlot = 1
  for replay in [false, true]:
    run.replayMode = replay
    let image = render(colors, size)
    var ink = 0
    for pixel in image.data:
      if pixel != Background:
        inc ink
    doAssert (ink > 0) == replay,
      "Live players see no scoreboard pixels; replay viewers see the roster"
  echo "PASS the scoreboard is absent for players and available in replays"

main()
