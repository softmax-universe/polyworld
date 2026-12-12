## Native actual HUD clicks -> Controls -> authoritative research. No browser.
import std/[importutils, os]
import windy/internal
import ../[presets, researchpresentation], constructionfixture
include ../graphics
privateAccess(Window)

window = newWindow("LvD research HUD", ivec2(1280, 900), visible = false)
window.makeContextCurrent()
loadExtensions()
pollEvents()
let atlas = buildUiAtlas(factionOrder(DefaultSeed.int64))
sk = newSilky(window, atlas.atlasImage, atlas.atlas)
sk.applyThemePatches()
var config = defaultConfig(2)
config.maxTicks = TickRate * 600
config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
run = newLocalMatch(config, ["", ""])
options.playerSlot = 1
resetHumanCommunication()
clearPlayerCommands()
run.world.players[0].gold = 20000
run.world.players[0].wood = 20000
# Add the research producer and its prerequisites alongside the starting Hall.
for kind in [BarracksBuilding, LumberMillBuilding, BlacksmithBuilding]:
  var built = false
  for y in 1'i32 ..< run.world.map.side - 4:
    for x in 1'i32 ..< run.world.map.side - 4:
      if run.world.canPlace(kind, x, y):
        let id = run.world.addFixtureBuilding(0, kind, x, y)
        if kind == BlacksmithBuilding: primaryId = id
        built = true
        break
    if built: break
  doAssert built
selectedIds = @[primaryId]
var director = initActionCam(subjectMode = true)
let colors = @[rgbx(230,100,100,255), rgbx(100,100,230,255)]
proc drawHud(at: Vec2, pressed: set[Button] = {}) =
  sk.uiScale = gameUiScale(window)
  window.state.mousePos = ivec2((at.x * sk.uiScale).int32, (at.y * sk.uiScale).int32)
  window.state.perFrame = PerFrame(buttonPressed: pressed)
  glClearColor(0, 0, 0, 1)
  glClear(GL_COLOR_BUFFER_BIT)
  sk.beginUi(window, window.size)
  drawUi(sk, window, transport, cameraTarget, cameraDistance, viewMode,
    primaryId, selectedIds, followSelection, director, colors)
  sk.endUi()
  window.state.perFrame = PerFrame()

# beginFrame returns the same inner geometry without consuming input.
sk.beginUi(window, window.size)
let build = sk.beginFrame(currentLayout(window).panel(GameUiRegion.BottomRight, PanelBuild)).buildPanels()
let selection = sk.beginFrame(currentLayout(window).panel(
  GameUiRegion.BottomLeft, PanelSelection)).selectionPanels()
sk.endUi()
let click = build.contents.origin + vec2(30,30)
let before = run.stateHash()
drawHud(click, {MouseLeft})
doAssert run.stateHash() == before, "HUD must enqueue, not mutate simulation"
run.networked = true
run.flushPlayerCommands()
doAssert run.submissions.len == 1, "Actual research card click must submit one normal command"
let action = run.submissions[0]
doAssert action.kind == ActionResearch and action.first == TemperedEdges.ord.int32
doAssert action.entityId == primaryId and action.playerId == 0
doAssert run.stateHash() == before, "Network submission must wait for authority"
doAssert run.world.applyReplayAction(action)
run.world.retireProductionReservation(action)
doAssert run.world.researchInProgress(0, TemperedEdges)
# Every unavailable route is a no-op through the actual HUD.
let producerId = primaryId
template producer: untyped = run.world.buildings[run.world.buildingIndex(producerId)]
proc noCommand(at = click) =
  let count = run.submissions.len
  drawHud(at, {MouseLeft})
  run.flushPlayerCommands()
  doAssert run.submissions.len == count
noCommand() # researching
noCommand(build.slots[1].origin + vec2(30)) # other category, busy producer
# Cancel uses the authoritative path, then verify replay/watch/chat guards.
doAssert run.world.applyCancel(0, primaryId)
run.replayMode = true
noCommand()
run.replayMode = false
options.playerSlot = 0
noCommand()
options.playerSlot = 1
doAssert humanCommunicationKey(KeyEnter)
humanCommunicationRelease(KeyEnter)
noCommand()
resetHumanCommunication()
producer.state = BuildingUnderConstruction
doAssert {CancelSiteShortcut, researchShortcut(TemperedEdges)} <=
  run.world.contextualActions(0, selectedIds)
noCommand() # the research card is visible on a foundation and needs Shift
producer.state = BuildingComplete
run.world.players[0].gold = 0
noCommand()
run.world.players[0].gold = 20000
producer.owner = 1
noCommand()
producer.owner = 0
primaryId = NoEntity
selectedIds = @[]
noCommand()
primaryId = run.world.units[0].id
selectedIds = @[primaryId]
noCommand()
primaryId = producerId
selectedIds = @[primaryId]
# Each producer offers only its catalog; each tier clicks through Controls.
run.world.players[0].gold = 0
for kind in ResearchKind:
  for tier in 1'i32 .. researchMaxLevel(kind):
    run.world.players[0].gold += researchStats(kind, tier).gold
run.world.players[0].wood = 100000
for kind in ResearchKind:
  producer.kind = researchBuilding(kind)
  doAssert kind in run.world.researchKinds(0, primaryId)
  let targetAction = researchShortcut(kind)
  var slotIndex = 0
  for action in run.world.contextualActions(0, selectedIds):
    if action == targetAction: break
    inc slotIndex
  let at = build.slots[slotIndex].origin + vec2(30)
  for tier in 1'i32 .. researchMaxLevel(kind):
    let count = run.submissions.len
    let baseline = run.stateHash()
    drawHud(at, {MouseLeft})
    run.flushPlayerCommands()
    doAssert run.submissions.len == count + 1
    doAssert run.stateHash() == baseline
    let submitted = decodeSubmission(encodeSubmission(run.submissions[^1]))
    doAssert submitted.kind == ActionResearch and submitted.first == kind.ord.int32
    let gold = run.world.players[0].gold
    doAssert run.world.applyReplayAction(submitted)
    run.world.retireProductionReservation(submitted)
    doAssert run.world.players[0].gold == gold - researchStats(kind,tier).gold
    let card = run.world.researchCard(0, primaryId, kind)
    doAssert card.active and card.ticksRemaining == researchStats(kind,tier).ticks
    for tick in 0 ..< card.ticks: run.world.tickWorld(nil)
    doAssert run.world.researchLevel(0, kind) == tier, $kind & " tier=" & $tier & " defeated=" & $run.world.players[0].defeated
  doAssert run.world.researchCard(0, primaryId, kind).researchStatus ==
    (if researchMaxLevel(kind) == 1: "LEARNED" else: "MAX LEVEL")
  noCommand(at)
# Full production HUD and tooltip in a real offscreen framebuffer.
var framebuffer, texture: GLuint
glGenFramebuffers(1, framebuffer.addr)
glGenTextures(1, texture.addr)
glBindTexture(GL_TEXTURE_2D, texture)
glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, window.size.x, window.size.y,
  0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
glBindFramebuffer(GL_FRAMEBUFFER, framebuffer)
glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0)
doAssert glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE
proc captureHud(): Image =
  ## Reads the actual offscreen HUD for selection and progress assertions.
  result = newImage(window.size.x, window.size.y)
  glReadPixels(0,0,window.size.x,window.size.y,GL_RGBA,GL_UNSIGNED_BYTE,result.data[0].addr)
  result.flipVertical()

proc queuePixel(image: Image, slot: int, offset: Vec2): ColorRGBX =
  ## Samples logical queue coordinates after the real HUD scale is applied.
  let point = (selection.units[slot].origin + offset) * gameUiScale(window)
  image[point.x.int, point.y.int]

proc assertHalfProgress(image: Image, color: ColorRGBX) =
  ## The first queue slot has half a bar on top, in its job's own colour.
  let
    filled = image.queuePixel(0, vec2(8, 2))
    empty = image.queuePixel(0, vec2(48, 2))
  doAssert abs(filled.r.int - color.r.int) < 8 and
    abs(filled.g.int - color.g.int) < 8 and abs(filled.b.int - color.b.int) < 8
  doAssert max(empty.r, max(empty.g, empty.b)) < 100

proc snapshot(name: string) =
  ## Saves the current production HUD as a visual review artifact.
  let image = captureHud()
  image.writeFile(getEnv("LVD_RESEARCH_UI_FIXTURE", getTempDir()) / name)
  var nonblack = 0
  for pixel in image.data:
    if pixel.r > 80: inc nonblack
  doAssert nonblack > 1000, "Actual HUD atlas pixels must render"
  let cardEdge = (build.contents.origin + vec2(0, 1)) * gameUiScale(window)
  if name == "lvd-research-ui.png":
    doAssert image[cardEdge.x.int, cardEdge.y.int].a > 0
producer.kind = BlacksmithBuilding
run.world.players[0].researchLevels[TemperedEdges] = 0
run.world.players[0].researchLevels[RunedPlating] = 0
run.world.players[0].gold = 20000
run.world.players[0].wood = 20000
doAssert run.world.applyResearch(0, primaryId, TemperedEdges.ord.int32)
for _ in 0 ..< researchStats(TemperedEdges,1).ticks div 2: run.world.tickWorld(nil)
drawHud(click)
sleep(550)
drawHud(click)
snapshot("lvd-research-ui.png")
let baseline = run.stateHash()
captureHud().assertHalfProgress(ResearchBarColor)
let filledPixel = captureHud().queuePixel(0, vec2(8, 2))
primaryId = NoEntity
selectedIds = @[]
drawHud(vec2(500,400))
doAssert captureHud().queuePixel(0, vec2(8, 2)) != filledPixel
primaryId = producerId
selectedIds = @[primaryId]
drawHud(vec2(500,400))
captureHud().assertHalfProgress(ResearchBarColor)
doAssert run.stateHash() == baseline,
  "Queue presentation and reselection must not mutate authoritative state"
doAssert run.world.applyCancel(0, primaryId)
drawHud(vec2(500,400))
doAssert captureHud().queuePixel(0, vec2(8, 2)) != filledPixel
doAssert not run.world.researchQueueCard(primaryId).active
doAssert run.world.applyResearch(0, primaryId, TemperedEdges.ord.int32)
producer.researchTicks = 1
run.world.tickWorld(nil)
drawHud(vec2(500,400))
doAssert not run.world.researchQueueCard(primaryId).active
doAssert captureHud().queuePixel(0, vec2(8, 2)) != filledPixel
# Training uses the same real progress bar, with no fill on waiting slots.
producer.kind = BarracksBuilding
run.world.players[0].foodCap = 100
doAssert run.world.applyTrain(0, primaryId, SoldierUnit.ord.int32)
doAssert run.world.applyTrain(0, primaryId, SoldierUnit.ord.int32)
producer.trainTicks = unitOf(0, SoldierUnit).trainTicks div 2
drawHud(vec2(500,400))
let trainingImage = captureHud()
trainingImage.assertHalfProgress(TrainingBarColor)
doAssert trainingImage.queuePixel(1, vec2(8, 2)) != filledPixel
block blueprintResearch:
  let w = run.world
  var site = NoTile
  for y in 5'i32 ..< w.map.side - 5:
    for x in 5'i32 ..< w.map.side - 5:
      if w.canPlace(BlacksmithBuilding, x, y) and w.tileOpen(x - 1, y) and
          w.occupancy[w.map.tileIndex(x - 1, y)] == NoEntity:
        site = tile2(x, y)
        break
    if site != NoTile: break
  doAssert site != NoTile
  let
    worker = w.spawnUnit(0, PeonUnit, tile2(site.x - 1, site.y))
    blueprint = w.nextBuildingId
  w.players[0].gold = 0
  w.players[0].wood = 0
  w.players[0].researchLevels[TemperedEdges] = 0
  doAssert w.applyBuild(0, worker, BlacksmithBuilding.ord.int32,
    site.x, site.y, append = true)
  doAssert w.ghostProducer(blueprint).id == blueprint and not w.hasBuilding(blueprint)
  primaryId = blueprint
  selectedIds = @[blueprint]
  doAssert researchShortcut(TemperedEdges) in w.contextualActions(0, selectedIds)
  doAssert not w.canRepeatTraining(0, blueprint)
  sk.beginUi(window, window.size)
  let commands = sk.beginFrame(currentLayout(window).panel(
    GameUiRegion.BottomRight, PanelBuild)).buildPanels(
      (w.contextualActions(0, selectedIds) - {CancelSiteShortcut}).card,
      reserveFooter = true)
  sk.endUi()
  let at = commands.slots[0].origin + vec2(20)
  noCommand(at)
  let count = run.submissions.len
  window.state.buttonDown = {KeyLeftShift}
  doAssert window.actionDown(ShiftInput)
  doAssert w.canResearch(0, blueprint, TemperedEdges, deferred = true),
    "The deferred research fixture must be eligible"
  doAssert w.canRequestResearch(0, blueprint, TemperedEdges, deferred = true)
  drawHud(at, {MouseLeft})
  window.state.buttonDown = {}
  run.flushPlayerCommands()
  doAssert run.submissions.len == count + 1
  let queued = run.submissions[^1]
  doAssert queued.kind == ActionResearch and queued.append and queued.entityId == blueprint
  doAssert queued.first == TemperedEdges.ord.int32 and w.applyReplayAction(queued)
  w.retireProductionReservation(queued)
  doAssert w.ghostProducer(blueprint).researchQueue.len == 1
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  drawHud(vec2(500, 400))
  doAssert captureHud().queuePixel(1, vec2(8, 2)) != filledPixel
  if existsEnv("LVD_RESEARCH_UI_FIXTURE"):
    snapshot("lvd-queued-research.png")
  let queuedPortrait = selection.units[1].origin + vec2(22)
  doAssert window.cancelTrainingAt(queuedPortrait)
  run.flushPlayerCommands()
  let cancelled = run.submissions[^1]
  doAssert cancelled.kind == ActionCancelResearch and cancelled.entityId == blueprint
  doAssert w.applyReplayAction(cancelled)
  doAssert w.ghostProducer(blueprint).researchQueue.len == 0
# Selected worker retains cargo and displays armor; newly selected Knight uses
# current player stats rather than a spawn-time cached value.
primaryId = run.world.units[0].id
selectedIds = @[primaryId]
run.world.players[0].researchLevels[RunedPlating] = 2
doAssert run.world.selectedResearchStats(0, PeonUnit)[1] == "Armor: 4"
doAssert run.world.units[0].owner == 0
drawHud(vec2(500,400))
snapshot("lvd-research-worker.png")
run.world.units[0].kind = KnightUnit
drawHud(vec2(500,400))
snapshot("lvd-research-knight.png")
glDeleteTextures(1, texture.addr)
glDeleteFramebuffers(1, framebuffer.addr)
echo "PASS native actual card clicks: all four upgrades, all tiers, authority, locks, replay/watch/chat; full HUD FBO"
window.close()
