## Worker submenu and gather orders through the production HUD and key callback.
import std/[macros, importutils]
import windy/internal
import ../presets, trafficfixture
include ../graphics
privateAccess(Window)

macro productionButtonHandler(): untyped =
  ## Reuses the actual input before the HUD gets each click.
  for node in parseStmt(staticRead("../graphics.nim")):
    if node.kind == nnkProcDef and node[0].repr == "runGraphics*":
      for child in node[^1]:
        if child.kind == nnkAsgn and child[0].repr == "window.onButtonPress" and
            child[1].kind == nnkLambda:
          result = child
  if result.kind == nnkEmpty:
    error("Missing Worker input callback")

proc main() =
  ## Exercises menu routing plus independent target selection for two workers.
  var map = trafficFixture(0, "open").world.map
  map.mines.add MineSpot(id: FirstMineId + 1, origin: tile2(24, 28),
    gold: 5000)
  let trees = [map.tileIndex(24, 24), map.tileIndex(62, 44)]
  for tile in trees:
    map.treeWood[tile] = 100
  run = newLocalMatch(defaultConfig(2), ["", ""])
  run.world = newWorld(map, TickRate * 60)
  run.networked = true
  run.world.players[0].gold = 5000
  run.world.players[0].wood = 5000
  run.world.players[0].foodCap = 100
  let
    workers = [run.world.spawnUnit(0, PeonUnit, tile2(24, 25)),
      run.world.spawnUnit(0, PeonUnit, tile2(62, 43))]
    mines = [FirstMineId + 1, FirstMineId]
  options.playerSlot = 1
  viewMode = 1
  selectedIds = @workers
  primaryId = workers[0]
  transport = initPlayer(live = true, durationTicks = TickRate * 60)
  window = newWindow("LvD Worker commands", ivec2(1280, 900), visible = false)
  defer: window.close()
  window.makeContextCurrent()
  loadExtensions()
  pollEvents()
  let builder = buildUiAtlas(factionOrder(run.mapSeed.int64))
  sk = newSilky(window, builder.atlasImage, builder.atlas)
  sk.applyThemePatches()
  sk.uiScale = gameUiScale(window)
  inputBindings = LvdControlProfile.defaults
  customBindingsEnabled = true
  var
    matchMenu = HiddenMatchMenu
    preferences: Preferences
    network: NetworkMatch
    scene: CharacterScene
    actionCam = initActionCam(subjectMode = true)
  proc playerMode(): bool =
    ## Mirrors gameplay ownership for the production callback.
    options.playerSlot > 0 and not run.replayMode
  let hooks = GraphicsHooks()
  proc applyPresentedSelection() = discard
  when defined(windows):
    proc selectionEventPoint(current: Window, button: Button): Vec2 =
      ## These callbacks receive synthetic clicks without a Win32 mouse message.
      current.mousePos.vec2
  productionButtonHandler()
  let
    palette = currentLayout(window).buildCommandPanel().buildPanels()
    colors = @[rgbx(230, 100, 100, 255), rgbx(100, 100, 230, 255)]
    construction = run.world.contextualActions(0, workers) * BuildMenuActions

  proc click(area: GameUiPanel) =
    ## Runs the mouse callback before dispatching the same frame's HUD click.
    window.state.mousePos = ((area.origin + area.size / 2) * sk.uiScale).ivec2
    window.state.perFrame = PerFrame(buttonPressed: {MouseLeft})
    window.onButtonPress(MouseLeft)
    sk.beginUi(window, window.size)
    drawUi(sk, window, transport, cameraTarget, cameraDistance, viewMode,
      primaryId, selectedIds, followSelection, actionCam, colors,
      commandMenuArmed = shortcutState.armed)
    sk.endUi()
    case hudBuildMenuRequest
    of OpenBuildMenu: openWorkerBuildMenu()
    of CloseBuildMenu:
      cancelGameplayGestures()
      pendingBuild = -1
    of KeepBuildMenu: discard
    window.state.perFrame = PerFrame()

  proc click(slot: int) =
    ## Clicks a slot in the main grid.
    click(palette.slots[slot])

  proc acceptSubmissions() =
    ## Mimics authoritative acceptance before the next toggle is pressed.
    for action in run.submissions:
      doAssert run.world.applyReplayAction(action)
    run.submissions.setLen(0)

  proc acceptDodgeToggle(enabled: bool, recipients: openArray[int32]) =
    run.flushPlayerCommands()
    doAssert run.submissions.len == recipients.len,
      "Expected Dodge " & $enabled & " for " & $recipients & ", got " & $run.submissions
    for i, action in run.submissions:
      doAssert action.kind == ActionSelfPreservation and action.entityId == recipients[i]
      doAssert action.first == int32(enabled)
    acceptSubmissions()

  click(3)
  doAssert repairArmed and selectedIds == @workers
  click(3)
  doAssert not repairArmed and selectedIds == @workers
  run.flushPlayerCommands()
  doAssert run.submissions.len == 0

  click(palette.footer[3])
  acceptDodgeToggle(false, workers)
  for id in workers:
    doAssert not run.world.units[run.world.unitIndex(id)].selfPreservation
  click(0)
  doAssert shortcutState.armed and pendingBuild == -1
  click(construction.card)
  doAssert not shortcutState.armed and pendingBuild == -1
  click(0)
  doAssert shortcutState.armed
  # A right click leaves the menu open, with or without a blueprint.
  window.onButtonPress(MouseRight)
  doAssert shortcutState.armed and pendingBuild == -1
  click(0)
  doAssert shortcutState.armed and pendingBuild == TownHallBuilding.ord
  window.onButtonPress(MouseRight)
  doAssert shortcutState.armed and pendingBuild == -1
  buildCancelClick = false
  var farmSlot = 0
  for action in construction:
    if action == BuildFarmShortcut: break
    inc farmSlot
  click(farmSlot)
  doAssert shortcutState.armed and pendingBuild == FarmBuilding.ord
  doAssert run.submissions.len == 0, "Choosing a blueprint must not place it"
  # An unfunded plan is available through the same HUD click as a funded one.
  let savedGold = run.world.players[0].gold
  run.world.players[0].gold = 0
  click(0)
  doAssert shortcutState.armed and pendingBuild == TownHallBuilding.ord
  doAssert run.world.purchaseFeedback(0).len == 0
  run.world.players[0].gold = savedGold
  # Back leaves the blueprint with the menu.
  click(construction.card)
  doAssert not shortcutState.armed and pendingBuild == -1

  click(1)
  run.flushPlayerCommands()
  doAssert pendingBuild == -1 and run.submissions.len == 2
  for index, action in run.submissions:
    doAssert action.kind == ActionHarvest and action.second == 1
    doAssert action.entityId == workers[index] and action.first == trees[index]
  run.submissions.setLen(0)

  window.state.buttonDown = {KeyLeftShift}
  click(2)
  window.state.buttonDown = {}
  run.flushPlayerCommands()
  doAssert run.submissions.len == 2
  for index, action in run.submissions:
    doAssert action.kind == ActionHarvest and action.second == 0 and action.append
    doAssert action.entityId == workers[index] and action.first == mines[index]
  run.submissions.setLen(0)

  for structure in run.world.buildings:
    if structure.owner == 0 and structure.kind == TownHallBuilding:
      selectedIds = @[structure.id]
      primaryId = structure.id
      break
  let townHall = primaryId
  doAssert run.world.selectedProducer(0, selectedIds, PeonUnit) == primaryId
  click(0)
  run.flushPlayerCommands()
  doAssert not shortcutState.armed and run.submissions.len == 1
  doAssert run.submissions[0].kind == ActionTrain
  doAssert run.submissions[0].first == PeonUnit.ord

  clearPlayerCommands()
  run.submissions.setLen(0)
  let catapult = run.world.spawnUnit(0, CatapultUnit, tile2(40, 30))
  selectedIds = @[catapult]
  primaryId = catapult
  click(palette.footer[4])
  window.onButtonPress(KeyP)
  shortcutState.releaseShortcut('P')
  run.flushPlayerCommands()
  doAssert run.submissions.len == 0
  click(palette.footer[1])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 1
  doAssert run.submissions[0].kind == ActionHoldFire
  doAssert run.submissions[0].entityId == catapult
  doAssert run.submissions[0].first == 1
  doAssert not run.world.units[run.world.unitIndex(catapult)].holdFire
  acceptSubmissions()
  click(palette.footer[1])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 1 and run.submissions[0].first == 0
  acceptSubmissions()
  click(0)
  doAssert attackGroundArmed and run.submissions.len == 0
  selectedIds = @[workers[0], catapult]
  primaryId = workers[0]
  click(palette.footer[1])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 2
  for i, action in run.submissions:
    doAssert action.kind == ActionHoldFire and action.first == 1
    doAssert action.entityId == selectedIds[i]
    doAssert not run.world.units[run.world.unitIndex(action.entityId)].holdFire
  doAssert not attackGroundArmed
  acceptSubmissions()
  click(palette.footer[1])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 2
  for action in run.submissions:
    doAssert action.kind == ActionHoldFire and action.first == 0
  acceptSubmissions()

  let archer = run.world.spawnUnit(0, ArcherUnit, tile2(42, 30))
  selectedIds = @[archer]
  primaryId = archer
  click(palette.footer[2])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 1
  doAssert run.submissions[0].kind == ActionHoldPosition
  doAssert run.submissions[0].first == 1
  doAssert not run.world.units[run.world.unitIndex(archer)].standGround
  acceptSubmissions()
  doAssert run.world.units[run.world.unitIndex(archer)].standGround
  click(palette.footer[2])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 1
  doAssert run.submissions[0].kind == ActionHoldPosition
  doAssert run.submissions[0].first == 0
  acceptSubmissions()
  doAssert not run.world.units[run.world.unitIndex(archer)].standGround

  selectedIds = @[workers[0], catapult, archer]
  primaryId = workers[0]
  doAssert run.world.applyHoldPosition(0, archer, true)
  click(palette.footer[2])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 3
  for i, action in run.submissions:
    doAssert action.kind == ActionHoldPosition and action.first == 1
    doAssert action.entityId == selectedIds[i]
  acceptSubmissions()
  click(palette.footer[2])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 3
  for action in run.submissions:
    doAssert action.kind == ActionHoldPosition and action.first == 0
  acceptSubmissions()

  click(palette.footer[3])
  run.flushPlayerCommands()
  doAssert run.submissions.len == 2
  for i, action in run.submissions:
    doAssert action.kind == ActionFireOnMove and action.first == 1
    doAssert action.entityId == [catapult, archer][i]
  acceptSubmissions()
  window.onButtonPress(KeyQ)
  run.flushPlayerCommands()
  doAssert run.submissions.len == 2
  for action in run.submissions:
    doAssert action.kind == ActionFireOnMove and action.first == 0
  acceptSubmissions()

  doAssert run.world.selectedUnitStance(0, selectedIds, SelfPreservationStance) == StanceMixed
  click(palette.footer[4])
  acceptDodgeToggle(true, [workers[0], archer])
  window.onButtonPress(KeyP)
  acceptDodgeToggle(false, [workers[0], archer])

  let
    rival = run.world.spawnUnit(1, ArcherUnit, tile2(43, 31))
    unit = run.world.units[run.world.unitIndex(archer)]
  doAssert run.world.applyHoldFire(0, archer, true)
  doAssert run.world.applyHoldPosition(0, archer, true)
  doAssert run.world.applyMove(0, archer, 43, 30)
  doAssert run.world.applyMove(0, archer, 44, 30, append = true)
  selectedIds.add townHall
  selectedIds.add rival
  attackGroundArmed = true
  click(palette.footer[0])
  doAssert not attackGroundArmed
  run.flushPlayerCommands()
  doAssert run.submissions.len == 3
  for i, action in run.submissions:
    doAssert action.kind == ActionCancel and action.entityId == selectedIds[i]
  doAssert unit.hasGoal and unit.orderQueue.len == 1
  acceptSubmissions()
  doAssert not unit.hasGoal and unit.orderQueue.len == 0
  doAssert unit.holdFire and unit.standGround

  selectedIds = @workers
  primaryId = workers[0]
  openWorkerBuildMenu()
  pendingBuild = FarmBuilding.ord.int32
  click(palette.footer[0])
  doAssert not shortcutState.armed and pendingBuild == -1
  run.flushPlayerCommands()
  doAssert run.submissions.len == workers.len
  for i, action in run.submissions:
    doAssert action.kind == ActionCancel and action.entityId == workers[i]
  acceptSubmissions()
  echo "PASS Worker Build, Back, right-click, Wood, Gold, and direct production"
  echo "PASS Stop, stances, Attack Ground, and mixed-selection HUD"

main()
