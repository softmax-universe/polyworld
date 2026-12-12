## Native GL fixture of the production endgame overlay with real match history.
import std/[os, unittest, strutils, importutils]
import chroma, pixie, silky, vmath, windy, windy/internal, opengl
import polyworld/[chrome, gameuis, stats, metrics, viewers, lobbies]
import ../[game, sim, ui, presets, symbols, content, resultsactions]

privateAccess(Window)

let window = newWindow("LvD finished match", ivec2(1600,1000), visible=false)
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
sk.uiScale = gameUiScale(window)
var config = defaultConfig()
config.players[0].name = "Treeform"
config.players[1].name = "Commander"
config.maxTicks = 1800
initializeLocalMatch(config, [readFile("games/light_vs_dark/players/base.bas"), ""])
options.playerSlot = 1
for i in 0 ..< config.maxTicks:
  if run.world.over: break
  advanceGame()
let completedRecording = recordingData()
let table = currentStats()
echo "Real match: ", matchResultHeadline(), "; tick=", table.tick,
  "; history frames=", run.history.frames.len,
  "; gold=", table.rows[0].metrics.values[GoldMetric]
var framebuffer, colorTexture: GLuint
glGenFramebuffers(1, framebuffer.addr)
glGenTextures(1, colorTexture.addr)
glBindTexture(GL_TEXTURE_2D, colorTexture)
glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA8.GLint,window.size.x,window.size.y,
  0,GL_RGBA,GL_UNSIGNED_BYTE,nil)
glBindFramebuffer(GL_FRAMEBUFFER,framebuffer)
glFramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,colorTexture,0)
doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
sk.beginUi(window,window.size)
sk.drawRect(vec2(0),window.size.vec2/sk.uiScale,rgbx(28,38,34,255))
sk.endUi()
# Call the actual LvD overlay without first drawing HUD or holding Tab.
ui.drawStatsOverlay(sk,window,[])
let image = newImage(window.size.x,window.size.y)
glReadPixels(0,0,window.size.x,window.size.y,GL_RGBA,GL_UNSIGNED_BYTE,image.data[0].addr)
image.flipVertical()
let output = getEnv("LVD_RESULTS_FIXTURE", getCurrentDir()/"lvd-match-results.png")
image.writeFile(output)
echo "Native fixture: ", output
suite "LvD automatic native results":
  test "actual completed game renders a stats card without Tab":
    check run.world.over
    check not window.buttonDown[KeyTab]
    check table.rows.len == 2
    check table.rows[0].metrics.values[GoldMetric] > 0
    check run.history.frames.len > 1
    let presentation = resultsLayout(currentLayout(window), table)
    let panel = presentation.panel
    check presentation.headline.origin.y >= panel.origin.y
    check presentation.headline.origin.y + presentation.headline.size.y <= panel.origin.y + panel.size.y
    let scale = sk.uiScale
    let sample = (panel.origin+vec2(4))*scale
    check image[int(sample.x),int(sample.y)] != rgbx(28,38,34,255)
proc captureCase(name: string, size: IVec2): Image =
  window.size = size
  pollEvents()
  sk.uiScale = gameUiScale(window)
  glBindTexture(GL_TEXTURE_2D, colorTexture)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x, size.y,
    0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  glViewport(0, 0, size.x, size.y)
  glClearColor(28.0/255, 38.0/255, 34.0/255, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  ui.drawStatsOverlay(sk, window, [rgbx(76,154,239,255), rgbx(192,124,234,255)])
  result = newImage(size.x, size.y)
  glReadPixels(0, 0, size.x, size.y, GL_RGBA, GL_UNSIGNED_BYTE, result.data[0].addr)
  result.flipVertical()
  let scale = sk.uiScale
  let slots = statsLayout(currentLayout(window), currentStats(), currentStatsOptions())
  when declared(fittedStatsHeadline):
    if run.world.over and run.world.winner >= 0:
      doAssert sk.fittedStatsHeadline(currentStatsOptions(), slots.headline.size.x).endsWith(" wins"),
        "Long names must not truncate the victory declaration"
  else:
    doAssert false, "Need suffix-preserving headline fitting"
  var ink = 0
  for y in 0 ..< size.y:
    for x in 0 ..< size.x:
      let point = vec2(x.float32, y.float32) / scale
      let pixel = result[x,y]
      if slots.headline.contains(point) and pixel.r > 170 and pixel.g > 130 and pixel.b < 150:
        inc ink
      if not GameUiPanel(origin: slots.panel.origin - vec2(3),
          size: slots.panel.size + vec2(6)).contains(point):
        doAssert pixel == rgbx(28,38,34,255), "Stats escaped the panel: " & name
  doAssert ink > max(1, int(40 * scale * scale)),
    "Headline must be visible within its reserved panel: " & name
  let path = output.parentDir / ("lvd-score-" & name & ".png")
  result.writeFile(path)
  echo "FBO ", name, ": ", size, "; headline ink=", ink, "; ", path

# Render the actual production overlay at compact and full readable scales.
run.recorder.data.config.players[0].name = "A very long departed commander name with spaces and punctuation :)"
run.world.players[1].goldGathered = 900000
run.world.winner = 0 # Winner label is independent of the highest Score.
discard captureCase("compact-winner-not-first", ivec2(640,480))
run.world.winner = -1
discard captureCase("draw", ivec2(1000,700))
run.world.over = false
discard captureCase("time-limit", ivec2(1920,1080))

proc resultsFrame(point: Vec2, pressed = false, released = false) =
  ## Sends one native pointer frame through the production results overlay.
  window.state.perFrame = PerFrame()
  window.state.buttonDown = {}
  window.state.mousePos = ivec2(point.x.int32, point.y.int32)
  if pressed:
    window.state.perFrame.buttonPressed = {MouseLeft}
    window.state.buttonDown = {MouseLeft}
  if released:
    window.state.perFrame.buttonReleased = {MouseLeft}
  # The production HUD ends its own pass before drawing the results overlay.
  sk.beginUi(window, window.size)
  sk.endUi()
  ui.drawStatsOverlay(sk, window, [])

suite "LvD result footer actions":
  test "all three buttons work after a separate HUD pass":
    run.world.over = true
    hudCanRematch = true
    let slots = statsLayout(currentLayout(window), currentStats(), currentStatsOptions())
    check slots.footer.origin.y >= slots.body.origin.y + slots.body.size.y
    check slots.footer.origin.y + slots.footer.size.y <=
      slots.panel.origin.y + slots.panel.size.y
    let width = (slots.footer.size.x - 24) / 3
    for index, action in [ReturnToLobby, Rematch, WatchReplay]:
      let point = (slots.footer.origin +
        vec2(index.float32 * (width + 12) + width / 2, 34)) * sk.uiScale
      matchExitAction = NoMatchExit
      resultsFrame(point)
      resultsFrame(point, pressed = true)
      resultsFrame(point, released = true)
      check matchExitAction == action
    hudCanRematch = false
    matchExitAction = NoMatchExit

  test "normal in-game statistics reserve no result buttons":
    run.world.over = false
    run.world.tick = 30
    check currentStatsOptions().footerHeight == 0
    let slots = statsLayout(currentLayout(window), currentStats(), currentStatsOptions())
    check slots.footer.size.y == 0

  test "in-memory replay starts at zero and reproduces recorded hashes":
    initializeReplayMatch(completedRecording)
    check run.world.tick == 0
    check run.replayMode
    check run.historyPlayback
    check run.maximumTicks == completedRecording.hashes.len.int32
    check run.recorder == nil
    while run.world.tick < run.maximumTicks and not run.world.over:
      advanceGame()
    check run.world.tick == completedRecording.hashes.len.int32
    check run.hashCheck.mismatches == 0

  test "replay results show winner, surrendered player, and Close / Replay again buttons":
    initializeReplayMatch(completedRecording)
    while run.world.tick < run.maximumTicks and not run.world.over:
      advanceGame()
    run.world.over = true
    run.world.winner = 0
    run.world.players[1].surrendered = true
    run.world.players[1].defeated = true
    hudCanRematch = false
    resetResultsDismissed()
    let stats = currentStats()
    check stats.rows[0].outcome == "WINNER"
    check stats.rows[1].outcome == "SURRENDERED"
    check stats.rows[1].fallen
    let opts = currentStatsOptions()
    check opts.headline == "Treeform"
    check opts.headlineSuffix == " wins"
    check "Commander surrendered" in opts.statusText
    let slots = statsLayout(currentLayout(window), stats, opts)
    let width = (slots.footer.size.x - 24) / 3
    for index, action in [ReturnToMenu, ReplayAgain]:
      let point = (slots.footer.origin +
        vec2(index.float32 * (width + 12) + width / 2, 34)) * sk.uiScale
      matchExitAction = NoMatchExit
      resultsFrame(point)
      resultsFrame(point, pressed = true)
      resultsFrame(point, released = true)
      check matchExitAction == action
    # Clicking Close dismisses the dialog while staying on the last tick.
    let closePoint = (slots.footer.origin +
      vec2(2.0'f32 * (width + 12) + width / 2, 34)) * sk.uiScale
    matchExitAction = NoMatchExit
    resultsFrame(closePoint)
    resultsFrame(closePoint, pressed = true)
    resultsFrame(closePoint, released = true)
    check resultsDismissed
    check not resultsDialogVisible()
    check matchExitAction == NoMatchExit
    resetResultsDismissed()

# Release GL resources.
glDeleteTextures(1,colorTexture.addr)
glDeleteFramebuffers(1,framebuffer.addr)
window.close()
