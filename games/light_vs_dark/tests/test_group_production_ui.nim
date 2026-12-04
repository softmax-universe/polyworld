## Actual native HUD and keyboard callbacks, no browser/server.
import std/[importutils, macros]
import windy/internal
import ../presets
include ../graphics
privateAccess(Window)

macro production(name: static[string]): untyped =
  for node in parseStmt(staticRead("../graphics.nim")):
    if node.kind == nnkProcDef and node[0].repr == "runGraphics*":
      for child in node[^1]:
        if child.kind == nnkProcDef and child[0].repr == name: return child
        if child.kind == nnkAsgn and child[1].kind == nnkLambda and
            child[0].repr == "window." & name: return child
  error("Missing production routine: " & name)

proc main() =
  window = newWindow("LvD producer group HUD", ivec2(1280, 900), visible = false)
  window.makeContextCurrent()
  loadExtensions()
  let atlas = buildUiAtlas(factionOrder(DefaultSeed.int64))
  sk = newSilky(window, atlas.atlasImage, atlas.atlas)
  sk.applyThemePatches()
  defer: window.close()
  var target: ScreenshotTarget
  discard target.beginScreenshotFrame(window, enabled = true)
  defer: target.releaseScreenshotTarget()
  glBindFramebuffer(GL_FRAMEBUFFER, target.framebuffer)
  doAssert not window.visible
  run = newLocalMatch(defaultConfig(2), ["", ""])
  run.networked = true
  options.playerSlot = 1
  resetHumanCommunication()
  clearPlayerCommands()
  var matchMenu = HiddenMatchMenu
  var actionCam = initActionCam(subjectMode = true)
  var preferences: Preferences
  var network: NetworkMatch
  var scene: CharacterScene
  let hooks = GraphicsHooks()
  production("playerMode")
  production("selectionTarget")
  production("selectedCount")
  production("clearSelection")
  production("selectAllUnits")
  production("pruneSelection")
  production("selectedCenter")
  production("selectedRadius")
  production("updateCamera")
  proc applyPresentedSelection() =
    ## The fixture sets selection directly without presenting a world frame.
    discard
  production("onButtonPress")
  production("onButtonRelease")
  let w = run.world
  w.players[0].gold = 20000
  w.players[0].wood = 20000
  w.players[0].foodCap = 100
  let worker = w.spawnUnit(0, PeonUnit, tile2(8, 8))
  proc placeGroup(kind: BuildingKind, count: int): seq[int32] =
    for y in countup(10'i32, w.map.side - 10, 6):
      for x in countup(10'i32, w.map.side - 10, 6):
        if w.canPlace(kind, x, y):
          doAssert w.applyBuild(0, worker, kind.ord.int32, x, y)
          w.buildings[^1].state = BuildingComplete
          w.buildings[^1].hp = w.buildings[^1].maxHp
          result.add w.buildings[^1].id
          discard w.applyCancel(0, worker)
          if result.len == count: return
    doAssert false, "Missing space for producer group"
  let
    barracks = placeGroup(BarracksBuilding, 3)
    churches = placeGroup(ChurchBuilding, 2)
  selectedIds = barracks & churches
  primaryId = barracks[0]
  let colors = @[rgbx(230,100,100,255), rgbx(100,100,230,255)]
  proc drawHud(at: Vec2, pressed: set[Button] = {}) =
    sk.uiScale = gameUiScale(window)
    window.state.mousePos = ivec2((at.x * sk.uiScale).int32, (at.y * sk.uiScale).int32)
    window.state.perFrame = PerFrame(buttonPressed: pressed)
    sk.beginUi(window, window.size)
    drawUi(sk, window, transport, cameraTarget, cameraDistance, viewMode,
      primaryId, selectedIds, followSelection, actionCam, colors)
    sk.endUi()
    window.state.perFrame = PerFrame()
  sk.beginUi(window, window.size)
  let build = sk.beginFrame(currentLayout(window).panel(GameUiRegion.BottomRight, PanelBuild)).buildPanels()
  sk.endUi()
  let before = run.stateHash()
  drawHud(build.slots[0].origin + vec2(12), {MouseLeft})
  run.flushPlayerCommands()
  doAssert run.submissions.len == 1
  doAssert run.submissions[0].entityId == barracks[0]
  currentShortcuts = DefaultShortcuts
  inputBindings = LvdControlProfile.defaults
  shortcutState.resetShortcut()
  window.onButtonPress(KeyH)
  window.onButtonRelease(KeyH)
  run.flushPlayerCommands()
  doAssert run.submissions.len == 2
  doAssert run.submissions[1].entityId == barracks[1], "Keyboard must share HUD pending rotation"
  window.onButtonPress(KeyTab)
  window.onButtonPress(KeyTab)
  doAssert buildingTabHeld and primaryId == churches[0]
  doAssert selectedIds == barracks & churches
  window.onButtonRelease(KeyTab)
  doAssert not buildingTabHeld
  drawHud(build.slots[0].origin + vec2(12), {MouseLeft})
  window.onButtonPress(KeyC)
  window.onButtonRelease(KeyC)
  run.flushPlayerCommands()
  doAssert run.submissions.len == 4
  doAssert run.submissions[2].entityId == churches[0]
  doAssert run.submissions[2].first == MageUnit.ord.int32
  doAssert run.submissions[3].entityId == churches[1]
  doAssert run.submissions[3].first == ClericUnit.ord.int32
  window.onButtonPress(KeyTab)
  window.onButtonRelease(KeyTab)
  doAssert primaryId == barracks[0] and selectedIds == barracks & churches
  doAssert run.stateHash() == before
  let
    rally = w.buildings[w.buildingIndex(barracks[0])].origin
    rallySlot = build.slots[w.contextualActions(0, barracks).card]
    rallyButton = rallySlot.origin + vec2(12)
  drawHud(rallyButton, {MouseLeft})
  run.flushPlayerCommands()
  doAssert run.submissions.len == 4, "Clear is disabled with no rally"
  for id in [barracks[0], barracks[2], churches[0]]:
    doAssert w.applySetRally(0, id, rally.x.int32, rally.y.int32)
  drawHud(rallyButton, {MouseLeft})
  run.flushPlayerCommands()
  doAssert run.submissions.len == 6
  for i, id in [barracks[0], barracks[2]]:
    let action = run.submissions[4 + i]
    doAssert action.kind == ActionClearRally and action.entityId == id
    doAssert w.applyReplayAction(action)
    doAssert not w.buildings[w.buildingIndex(id)].hasRally
  doAssert w.buildings[w.buildingIndex(churches[0])].hasRally
  sk.beginUi(window, window.size)
  let panel = sk.beginFrame(currentLayout(window).panel(GameUiRegion.BottomLeft, PanelSelection)).selectionPanels(false)
  sk.endUi()
  drawHud(panel.units[0].origin + vec2(12), {MouseLeft})
  doAssert selectedIds == @[barracks[1]], "Building group portraits must dispatch selection"
  # Capture the displayed entry before the first identical unit completes.
  let queueIndex = w.buildingIndex(barracks[1])
  for _ in 0 ..< 3:
    doAssert w.applyTrain(0, barracks[1], SoldierUnit.ord.int32)
  let tickets = w.buildings[queueIndex].queueTickets
  drawHud(panel.units[1].origin + vec2(12))
  w.buildings[queueIndex].trainTicks = 1
  w.tickWorld(nil)
  let beforeQueueCancel = run.submissions.len
  window.onButtonPress(MouseRight)
  window.onButtonRelease(MouseRight)
  run.flushPlayerCommands()
  doAssert run.submissions.len == beforeQueueCancel + 1
  let cancellation = run.submissions[^1]
  doAssert cancellation.kind == ActionCancelTraining
  doAssert cancellation.entityId == barracks[1] and cancellation.first == tickets[1]
  doAssert w.applyReplayAction(cancellation)
  doAssert w.buildings[queueIndex].queueLength == 1
  doAssert w.buildings[queueIndex].queueTickets[0] == tickets[2]
  # Cancel unfinished sites through the same HUD and X key; no demolition.
  clearPlayerCommands()
  let site = barracks[0]
  w.buildings[w.buildingIndex(site)].state = BuildingUnderConstruction
  w.buildings[w.buildingIndex(site)].buildTicks = 50
  w.buildings[w.buildingIndex(site)].buildTotal = 100
  selectedIds = @[site]
  primaryId = site
  let cancelBefore = run.submissions.len
  drawHud(build.footer[0].origin + vec2(12), {MouseLeft})
  run.flushPlayerCommands()
  doAssert run.submissions.len == cancelBefore + 1
  doAssert run.submissions[^1].kind == ActionCancel
  doAssert run.submissions[^1].entityId == site
  let goldBefore = w.players[0].gold
  doAssert w.applyReplayAction(run.submissions[^1])
  doAssert w.players[0].gold == goldBefore + BuildingTable[BarracksBuilding].gold
  doAssert w.buildings[w.buildingIndex(site)].state == BuildingDying
  clearPlayerCommands()
  let site2 = barracks[1]
  w.buildings[w.buildingIndex(site2)].state = BuildingUnderConstruction
  selectedIds = @[site2, barracks[2]]
  primaryId = site2
  shortcutState.resetShortcut()
  let keyBefore = run.submissions.len
  window.state.buttonDown.incl KeyLeftShift
  window.onButtonPress(KeyX)
  window.onButtonRelease(KeyX)
  window.state.buttonDown.excl KeyLeftShift
  run.flushPlayerCommands()
  doAssert run.submissions.len == keyBefore + 2
  doAssert run.submissions[keyBefore].entityId == site2
  doAssert run.submissions[^1].entityId == barracks[2]
  doAssert run.submissions[^1].kind == ActionCancel
  doAssert not w.applyReplayAction(run.submissions[^1])
  doAssert w.buildings[w.buildingIndex(barracks[2])].state == BuildingComplete
  clearPlayerCommands()
  resetHumanCommunication()
  window.onButtonPress(KeyEnter)
  window.onButtonRelease(KeyEnter)
  let chatBefore = run.submissions.len
  window.onButtonPress(KeyX)
  window.onButtonRelease(KeyX)
  drawHud(build.slots[0].origin + vec2(12), {MouseLeft})
  run.flushPlayerCommands()
  doAssert run.submissions.len == chatBefore
  resetHumanCommunication()
  # Research keyboard uses the ordinary ActionResearch protocol too.
  clearPlayerCommands()
  let smith = barracks[2]
  w.buildings[w.buildingIndex(site2)].state = BuildingComplete
  w.buildings[w.buildingIndex(smith)].kind = BlacksmithBuilding
  w.buildings[w.buildingIndex(smith)].queueLength = 0
  selectedIds = @[smith]
  primaryId = smith
  shortcutState.resetShortcut()
  let researchBefore = run.submissions.len
  window.onButtonPress(KeyB)
  window.onButtonRelease(KeyB)
  window.onButtonPress(KeyD)
  window.onButtonRelease(KeyD)
  run.flushPlayerCommands()
  doAssert run.submissions.len == researchBefore + 1
  doAssert run.submissions[^1].kind == ActionResearch
  doAssert run.submissions[^1].first == TemperedEdges.ord.int32
  doAssert w.buildings[w.buildingIndex(smith)].researchTicks == 0
  echo "PASS producer HUD, Tab cycling, hotkeys, cancel, and pending rotation"

  resetControlGroupInput()
  let guard = w.spawnUnit(0, SoldierUnit, tile2(30, 30))
  selectedIds = @[worker, guard]
  primaryId = worker
  let
    centre = selectedCenter()
    zoom = groupFramingDistance(selectedRadius(centre))
    stateBefore = run.stateHash()
  proc tap(button: Button) =
    window.onButtonPress(button)
    window.onButtonRelease(button)
  window.state.buttonDown = {KeyLeftControl}
  tap(Key1)
  doAssert hudControlGroups[0] == @[worker, guard]
  window.state.buttonDown = {KeyRightControl}
  tap(Key0)
  doAssert hudControlGroups[9] == @[worker, guard]
  window.state.buttonDown = {}

  # A saved group takes precedence over a conflicting standalone key.
  doAssert currentShortcuts.setShortcut(IdlePeonShortcut, "1") == ""
  selectedIds = @[]
  primaryId = NoEntity
  cameraTarget = vec3(32, 0, 32)
  cameraDistance = 120
  let oldTarget = cameraTarget
  window.onButtonPress(Key1)
  doAssert selectedIds == @[worker, guard] and primaryId == worker
  window.onButtonPress(Key1)
  doAssert not controlGroupFocusPending, "Key repeat must not count as a tap"
  window.onButtonRelease(Key1)
  updateCamera(0, focused = true)
  doAssert cameraTarget == oldTarget and cameraDistance == 120
  lastControlGroupTap.at -= 1.0
  tap(Key1)
  doAssert not controlGroupFocusPending, "An old tap cannot focus the camera"
  tap(Key1)
  updateCamera(0, focused = true)
  doAssert cameraTarget == centre and cameraDistance == zoom and not followSelection
  doAssert run.stateHash() == stateBefore
  echo "PASS Ctrl+number assignment, number recall, and double-tap framing"
main()
