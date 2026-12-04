## Roster-only statistics never render private metrics or cached results.
import
  chroma, opengl, pixie, silky, vmath, windy,
  polyworld/[gameuis, metrics, stats, viewers]

proc roster(count, secret: int): StatsTable =
  ## Creates the same public identities with deliberately different secrets.
  result = StatsTable(kind: RtsStats, tick: 240, winner: -1)
  for slot in countdown(count - 1, 0):
    var row = StatsRow(slot: slot, team: slot mod 2,
      name: "Commander " & $slot,
      subtitle: "Team " & $(slot mod 2 + 1),
      portrait: "roster-test-portrait",
      portraitTint: (if slot mod 2 == 0: rgbx(65, 160, 230, 255)
        else: rgbx(150, 95, 220, 255)),
      selected: slot == 0)
    for kind in MetricKind:
      row.metrics.values[kind] = (secret + 1).int64 *
        (slot + 1).int64 * (kind.ord + 1).int64
    row.metrics.hasCpu = secret mod 2 == 0
    row.metrics.hasApm = secret mod 2 == 0
    row.metrics.instructions = secret
    row.metrics.budget = secret * 2
    row.metrics.commands = secret * 3
    row.fallen = secret mod 2 == 1
    row.outcome = if secret mod 2 == 1: "PRIVATE OUTCOME" else: ""
    result.rows.add row
  result.kills = [secret, secret * 2]

proc metricHistory(table: StatsTable, secret: int): MetricHistory =
  ## Supplies hidden history that must not affect roster rendering.
  result.tickRate = 24
  result.interval = 120
  for tick in [0'i32, 120'i32, 240'i32]:
    var frame = MetricFrame(tick: tick)
    frame.rows.setLen(table.rows.len)
    for row in table.rows:
      frame.rows[row.slot] = row.metrics
      frame.rows[row.slot].values[GoldMetric] += tick.int64 * secret.int64
    result.frames.add frame

proc presentation(secret: int, restricted = true): StatsOptions =
  ## Passes adversarial scores even when the caller requested only identities.
  result = StatsOptions(rosterOnly: restricted, individualPlayers: true,
    useHudScale: true, statusText: "Elapsed: 00:10 (no time limit)")
  for slot in 0 ..< 64:
    result.scores.add (64 - slot).int64 * secret.int64

block sanitizedDataAndStableOrdering:
  var
    state = StatsState(toggled: true)
    original = roster(6, 999)
  let
    originalGold = original.rows[0].metrics.values[GoldMetric]
    displayed = state.displayedTable(original, options = presentation(999))
  doAssert original.rows[0].metrics.values[GoldMetric] == originalGold
  doAssert original.rows[0].fallen
  doAssert not displayed.complete and displayed.winner == -1
  doAssert displayed.kills == [0, 0]
  for index, slot in [0, 2, 4, 1, 3, 5]:
    let row = displayed.rows[index]
    doAssert row.slot == slot
    doAssert row.name == "Commander " & $slot
    doAssert row.team == slot mod 2
    doAssert row.metrics == default(MetricRow)
    doAssert not row.fallen and row.outcome.len == 0
  var cached = roster(6, 123)
  cached.complete = true
  cached.winner = 1
  cached.rows[0].name = "Cached private results"
  state.sync(true)
  discard state.displayedTable(cached)
  state.sync(false)
  state.automaticFinal = true
  doAssert state.displayedTable(original,
    options = presentation(999)) == displayed
echo "PASS roster data strips secrets, ignores cached results and sorts by seat"

block compactLayout:
  for size in [vec2(640, 480), vec2(1000, 700), vec2(1920, 1080)]:
    let layout = initGameUiLayout(size, 0)
    for count in [2, 16, 64]:
      let
        table = roster(count, 99)
        slots = statsLayout(layout, table, presentation(99))
      doAssert slots.panel.inside(layout.gameAreaSize)
      doAssert slots.panel.size.x <= 560
      doAssert slots.kills.size.y == 0
      doAssert slots.header.origin.y + slots.header.size.y <=
        slots.body.origin.y
      doAssert slots.body.size.y > 0
      if count == 64:
        doAssert slots.maxScroll > 0
    if size.x > 640:
      let table = roster(2, 99)
      doAssert statsLayout(layout, table).panel.size.x >
        statsLayout(layout, table, presentation(99)).panel.size.x
echo "PASS roster layout fits small and large views with scrolling"

proc main() =
  ## Compares actual GL pixels under changed secrets and cached final results.
  let window = newWindow("Roster privacy", ivec2(1000, 700), visible = false)
  defer: window.close()
  window.makeContextCurrent()
  loadExtensions()
  pollEvents()
  let
    builder = newHudAtlas(2048)
    portrait = newImage(64, 64)
  portrait.fill(rgbx(220, 220, 220, 255))
  builder.addDefaultFonts()
  doAssert builder.addImage("roster-test-portrait", portrait)
  let sk = newSilky(window, builder.atlasImage, builder.atlas)
  sk.applyThemePatches()
  sk.uiScale = 1
  var framebuffer, texture: GLuint
  glGenFramebuffers(1, framebuffer.addr)
  glGenTextures(1, texture.addr)
  defer:
    glDeleteTextures(1, texture.addr)
    glDeleteFramebuffers(1, framebuffer.addr)
  glBindTexture(GL_TEXTURE_2D, texture)
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
    GL_TEXTURE_2D, texture, 0)

  proc render(size: IVec2, table: StatsTable, history: MetricHistory,
      options: StatsOptions, state: var StatsState): Image =
    ## Reads a cleared framebuffer after the production overlay has drawn.
    window.size = size
    pollEvents()
    sk.mousePos = size.vec2 / 2
    glBindTexture(GL_TEXTURE_2D, texture)
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
    glDisable(GL_SCISSOR_TEST)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x, size.y, 0,
      GL_RGBA, GL_UNSIGNED_BYTE, nil)
    doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) ==
      GL_FRAMEBUFFER_COMPLETE
    glViewport(0, 0, size.x, size.y)
    glClearColor(0.1, 0.15, 0.2, 1)
    glClear(GL_COLOR_BUFFER_BIT)
    sk.drawStatsOverlay(window, initGameUiLayout(size.vec2, 0), state,
      table, history, options)
    result = newImage(size.x, size.y)
    glReadPixels(0, 0, size.x, size.y, GL_RGBA, GL_UNSIGNED_BYTE,
      result.data[0].addr)
    doAssert glGetError() == GL_NO_ERROR

  for size in [ivec2(640, 480), ivec2(1000, 700), ivec2(1920, 1080)]:
    for count in [2, 16, 64]:
      let
        ordinary = roster(count, 2)
        private = roster(count, 999)
      var
        firstState = StatsState(toggled: true)
        secondState = StatsState(toggled: true)
        cached = roster(count, 123)
      cached.complete = true
      cached.rows[0].name = "Cached private results"
      secondState.sync(true)
      discard secondState.displayedTable(cached)
      secondState.sync(false)
      secondState.automaticFinal = true
      let
        first = render(size, ordinary, ordinary.metricHistory(2),
          presentation(2), firstState)
        second = render(size, private, private.metricHistory(999),
          presentation(999), secondState)
      doAssert first.data == second.data,
        "Private metrics, scores, history and cached results changed roster pixels"
      var painted = 0
      for pixel in first.data:
        if pixel != first.data[0]:
          inc painted
      doAssert painted > 1000, "The roster card must actually render"
  echo "PASS native roster pixels do not expose metrics or cached results"

  let
    ordinary = roster(2, 2)
    private = roster(2, 999)
  var firstState, secondState = StatsState(toggled: true)
  let
    first = render(ivec2(1920, 1080), ordinary, ordinary.metricHistory(2),
      presentation(2, false), firstState)
    second = render(ivec2(1920, 1080), private, private.metricHistory(999),
      presentation(999, false), secondState)
  doAssert first.data != second.data,
    "Full statistics must remain available outside roster-only mode"
  echo "PASS native full statistics still display their changing values"

main()
