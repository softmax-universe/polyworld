## Actual native HUD and keyboard callbacks, no browser/server.
import std/[importutils, macros]
import windy/internal
import ../presets, constructionfixture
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
          result.add w.addFixtureBuilding(0, kind, x, y)
          if result.len == count: return
    doAssert false, "Missing space for producer group"
  let
    barracks = placeGroup(BarracksBuilding, 3)
    churches = placeGroup(ChurchBuilding, 2)
  selectedIds = barracks & churches
  primaryId = barracks[0]
  let colors = @[rgbx(230,100,100,255), rgbx(100,100,230,255)]
  proc drawHud(at: Vec2, pressed: set[Button] = {}, scroll = 0'f32) =
    sk.uiScale = gameUiScale(window)
    window.state.mousePos = ivec2((at.x * sk.uiScale).int32, (at.y * sk.uiScale).int32)
    window.state.perFrame = PerFrame(buttonPressed: pressed, scrollDelta: vec2(0, scroll))
    sk.beginUi(window, window.size)
    drawUi(sk, window, transport, cameraTarget, cameraDistance, viewMode,
      primaryId, selectedIds, followSelection, actionCam, colors)
    sk.endUi()
    window.state.perFrame = PerFrame()
  sk.beginUi(window, window.size)
  let build = sk.beginFrame(currentLayout(window).panel(GameUiRegion.BottomRight, PanelBuild)).buildPanels()
  sk.endUi()
  let initialFoodCap = w.players[0].foodCap
  w.players[0].foodCap = w.players[0].foodUsed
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
  w.players[0].foodCap = initialFoodCap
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
  let
    selectionFrame = sk.beginFrame(currentLayout(window).panel(GameUiRegion.BottomLeft, PanelSelection))
    panel = selectionFrame.selectionPanels(false)
  sk.endUi()
  block simultaneousProductionQueues:
    let
      snapshot = w.clone()
      smith = placeGroup(BlacksmithBuilding, 1)[0]
      tower = placeGroup(TowerBuilding, 1)[0]
      site = churches[0]
      first = w.buildingIndex(barracks[0])
      second = w.buildingIndex(barracks[1])
      soldierTicks = unitOf(0, SoldierUnit).trainTicks
      archerTicks = unitOf(0, ArcherUnit).trainTicks
    discard placeGroup(LumberMillBuilding, 1)
    selectedIds = @[barracks[0], barracks[1], smith, site, tower, churches[1]]
    primaryId = barracks[0]
    for kind in [SoldierUnit, ArcherUnit, SoldierUnit]:
      doAssert w.applyTrain(0, barracks[0], kind.ord.int32)
    for kind in [ArcherUnit, SoldierUnit]:
      doAssert w.applyTrain(0, barracks[1], kind.ord.int32)
    w.buildings[first].trainTicks = soldierTicks div 2
    w.buildings[second].trainTicks = archerTicks div 4
    doAssert w.applyResearch(0, smith, TemperedEdges.ord.int32)
    w.buildings[w.buildingIndex(smith)].researchTicks =
      w.buildings[w.buildingIndex(smith)].researchTotal div 2
    w.buildings[w.buildingIndex(site)].state = BuildingUnderConstruction
    w.buildings[w.buildingIndex(site)].buildTicks = 40
    w.buildings[w.buildingIndex(site)].buildTotal = 80
    doAssert w.applyUpgradeTower(0, tower, CannonTowerUpgrade.ord.int32)
    w.buildings[w.buildingIndex(tower)].towerUpgradeTicks =
      w.buildings[w.buildingIndex(tower)].towerUpgradeTotal div 2

    proc pixelsIn(slot: GameUiPanel): seq[ColorRGBX] =
      let
        start = slot.origin * sk.uiScale
        width = (slot.size.x * sk.uiScale).int32
        height = (slot.size.y * sk.uiScale).int32
      doAssert width > 0 and height > 0
      result.setLen(width * height)
      glReadPixels(start.x.int32, window.size.y - start.y.int32 - height,
        width, height, GL_RGBA, GL_UNSIGNED_BYTE, result[0].addr)

    proc barWidth(slot: GameUiPanel, color: ColorRGBX): float32 =
      let
        width = (slot.size.x * sk.uiScale).int32
        pixels = pixelsIn(slot)
      var longest = 0
      for y in 0 ..< pixels.len div width:
        var streak = 0
        for x in 0 ..< width:
          if pixels[y * width + x] == color:
            inc streak
            longest = max(longest, streak)
          else:
            streak = 0
      longest.float32 / sk.uiScale

    drawHud(vec2(0))
    let
      layout = productionQueueLayout(selectionFrame, selectedIds.len)
      firstRow = layout.productionQueueRow(0)
      secondRow = layout.productionQueueRow(1)
    for (row, color, fraction) in [
        (firstRow, TrainingBarColor, 0.5'f),
        (secondRow, TrainingBarColor, 0.75'f),
        (layout.productionQueueRow(2), ResearchBarColor, 0.5'f),
        (layout.productionQueueRow(3), ConstructionBarColor, 0.5'f),
        (layout.productionQueueRow(4), CannonUpgradeBarColor, 0.5'f)]:
      let
        slot = row.items[0]
        actual = barWidth(slot, color)
        expected = (slot.size.x - 2) * fraction
      doAssert abs(actual - expected) < 3,
        "Expected " & $expected & " pixels of " & $color & " progress, saw " & $actual
      doAssert barWidth(row.producer, color) < 4, "A producer portrait showed job progress"
    for waiting in [firstRow.items[1], firstRow.items[2], secondRow.items[1]]:
      doAssert barWidth(waiting, TrainingBarColor) < 3
      doAssert barWidth(waiting, rgbx(42, 44, 49, 255)) < 4

    let
      foodWaitBadge = rgbx(48, 34, 23, 255)
      firstProducer = w.buildingIndex(barracks[0])
      initialTicks = w.buildings[firstProducer].trainTicks
      originalFoodCap = w.players[0].foodCap
    w.players[0].foodCap = w.players[0].foodUsed
    drawHud(vec2(0))
    doAssert barWidth(firstRow.items[0], foodWaitBadge) == 0
    w.buildings[firstProducer].trainTicks = 0
    drawHud(vec2(0))
    let firstItem = firstRow.items[0]
    doAssert abs(barWidth(firstItem, TrainingBarColor) - (firstItem.size.x - 2)) < 3
    doAssert barWidth(firstItem, foodWaitBadge) > 6
    doAssert barWidth(firstRow.items[1], foodWaitBadge) == 0
    w.players[0].foodCap = originalFoodCap
    drawHud(vec2(0))
    doAssert barWidth(firstItem, foodWaitBadge) == 0
    w.buildings[firstProducer].trainTicks = initialTicks
    drawHud(vec2(0))

    let
      idle = layout.productionQueueRow(5)
      waitingArcher = firstRow.items[1]
      interior = waitingArcher.inset(waitingArcher.size.x * 0.25'f)
      archerPixels = pixelsIn(interior)
      soldier = firstRow.items[0].inset(firstRow.items[0].size.x * 0.25'f)
      soldierPixels = pixelsIn(soldier)
      research = layout.productionQueueRow(2).items[0]
      researchArt = research.inset(research.size.x * 0.25'f)
      edgesPixels = pixelsIn(researchArt)
      upgrade = layout.productionQueueRow(4).items[0]
      upgradeArt = upgrade.inset(upgrade.size.x * 0.25'f)
      cannonPixels = pixelsIn(upgradeArt)
    doAssert barWidth(idle.items[0], TrainingBarColor) < 3
    # Deferred work stays visible and cancellable while research occupies slot zero.
    let church = w.buildingIndex(churches[1])
    doAssert w.applyResearch(0, churches[1], RaiseDeadResearch.ord.int32)
    doAssert w.applyTrain(0, churches[1], MageUnit.ord.int32, deferred = true)
    w.buildings[church].researchTicks = w.buildings[church].researchTotal div 2
    let deferredTicket = w.buildings[church].queueTickets[0]
    drawHud(idle.items[1].origin + idle.items[1].size * 0.5'f)
    doAssert barWidth(idle.items[0], ResearchBarColor) > 6
    doAssert barWidth(idle.items[1], rgbx(119, 189, 240, 255)) > 6
    doAssert barWidth(idle.items[1], TrainingBarColor) < 3
    window.onButtonPress(MouseRight)
    window.onButtonRelease(MouseRight)
    run.flushPlayerCommands()
    doAssert run.submissions[^1].kind == ActionCancelTraining
    doAssert run.submissions[^1].entityId == churches[1]
    doAssert run.submissions[^1].first == deferredTicket
    doAssert w.applyReplayAction(run.submissions[^1])
    doAssert w.buildings[church].queueLength == 0

    # Changing the product inside the same producer must change the artwork.
    w.buildings[first].queue[1] = uint8(SoldierUnit.ord + 1)
    w.buildings[w.buildingIndex(smith)].researchKind = KeenflightArrows
    w.buildings[w.buildingIndex(tower)].towerUpgradeTarget = GuardTowerUpgrade
    drawHud(vec2(0))
    doAssert pixelsIn(interior) != archerPixels
    doAssert pixelsIn(researchArt) != edgesPixels
    doAssert pixelsIn(upgradeArt) != cannonPixels
    w.buildings[first].queue[1] = uint8(ArcherUnit.ord + 1)
    w.buildings[second].trainTicks = archerTicks div 2
    drawHud(vec2(0))
    doAssert pixelsIn(interior) == archerPixels
    doAssert abs(barWidth(secondRow.items[0], TrainingBarColor) -
      (secondRow.items[0].size.x - 2) * 0.5) < 3

    # Advance the active Soldier after the HUD frame but before the pending-item click.
    let
      tickets = w.buildings[first].queueTickets
      otherTickets = w.buildings[second].queueTickets
      before = run.submissions.len
    drawHud(firstRow.items[2].origin + firstRow.items[2].size * 0.5'f)
    w.buildings[first].trainTicks = 1
    w.tickWorld(nil)
    doAssert w.buildings[first].queueTickets[0] == tickets[1]
    window.onButtonPress(MouseRight)
    window.onButtonRelease(MouseRight)
    run.flushPlayerCommands()
    doAssert run.submissions.len == before + 1
    let cancel = run.submissions[^1]
    doAssert cancel.kind == ActionCancelTraining and cancel.entityId == barracks[0]
    doAssert cancel.first == tickets[2] and w.applyReplayAction(cancel)
    doAssert w.buildings[first].queueLength == 1 and w.buildings[first].queueTickets[0] == tickets[1]
    doAssert w.buildings[second].queueTickets == otherTickets
    w.buildings[first].trainTicks = archerTicks div 4
    drawHud(vec2(0))
    doAssert abs(barWidth(firstRow.items[0], TrainingBarColor) -
      (firstRow.items[0].size.x - 2) * 0.75) < 3
    doAssert pixelsIn(soldier) != soldierPixels, "The new active item must show the Archer"
    doAssert pixelsIn(interior) != archerPixels, "The promoted Archer left its waiting slot"

    # The last building must remain visible beyond the standard nine extra slots.
    let farms = placeGroup(FarmBuilding, 20)
    selectedIds = farms[0 ..< 10] & @[barracks[0]]
    primaryId = selectedIds[0]
    drawHud(vec2(0))
    let last = productionQueueLayout(selectionFrame, selectedIds.len).productionQueueRow(10)
    doAssert barWidth(last.items[0], TrainingBarColor) > 6
    w.buildings[w.buildingIndex(barracks[0])].queueLength = 0
    drawHud(vec2(0))
    doAssert barWidth(last.items[0], TrainingBarColor) < 4
    drawHud(last.producer.origin + last.producer.size * 0.5'f, {MouseLeft})
    doAssert selectedIds == @[barracks[0]] and primaryId == barracks[0]
    selectedIds = farms & @[barracks[1]]
    primaryId = farms[0]
    let
      overflow = productionQueueLayout(selectionFrame, selectedIds.len)
      lastIndex = selectedIds.high
      lastVisible = overflow.productionQueueRow(lastIndex, overflow.maxFirstRow)
      mouse = overflow.body.origin + overflow.body.size * 0.5'f
    doAssert overflow.maxFirstRow > 0 and overflow.productionQueueRow(lastIndex).producer.size.x == 0
    drawHud(mouse)
    doAssert barWidth(overflow.body, TrainingBarColor) < 4
    drawHud(mouse, scroll = -float32(overflow.maxFirstRow))
    doAssert barWidth(lastVisible.items[0], TrainingBarColor) > 5
    drawHud(lastVisible.producer.origin + lastVisible.producer.size * 0.5'f, {MouseLeft})
    doAssert selectedIds == @[barracks[1]]
    w.restore(snapshot)
    selectedIds = barracks & churches
    primaryId = barracks[0]
    echo "PASS grouped work items, waiting portraits, exact cancellation and promotion"

  let secondProducer = productionQueueLayout(selectionFrame, selectedIds.len).productionQueueRow(1).producer
  drawHud(secondProducer.origin + secondProducer.size * 0.5'f, {MouseLeft})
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

  block rightClickTrainingPortrait:
    clearPlayerCommands()
    selectedIds = churches
    primaryId = churches[0]
    run.networked = false
    let
      snapshot = w.clone()
      mageCard = build.slots[0].origin + vec2(12)
      first = w.buildingIndex(churches[0])
      second = w.buildingIndex(churches[1])
      mage = unitOf(0, MageUnit)

    proc rightClickMage() =
      drawHud(mageCard)
      trainingQueueClick = false
      window.onButtonPress(MouseRight)
      doAssert trainingQueueClick and not rightOrderStarted
      window.onButtonRelease(MouseRight)

    # A right click between a left click and the decision tick undoes the addition.
    let before = run.stateHash()
    drawHud(mageCard, {MouseLeft})
    doAssert w.selectedTrainingCount(0, churches, MageUnit) == 1
    rightClickMage()
    run.flushPlayerCommands()
    doAssert run.stateHash() == before

    # Both waiting Mages are older than the active Mage in the other Sanctum.
    for kind in [ClericUnit, MageUnit, MageUnit, ClericUnit]:
      doAssert w.applyTrain(0, churches[0], kind.ord.int32)
    doAssert w.applyTrain(0, churches[1], MageUnit.ord.int32)
    let tickets = w.buildings[first].queueTickets
    w.players[0].gold = 0
    w.buildings[first].trainTicks = 9
    let foodBefore = w.players[0].foodUsed
    let woodBefore = w.players[0].wood
    rightClickMage()
    run.flushPlayerCommands()
    doAssert w.buildings[first].queueLength == 3
    doAssert w.buildings[first].queueTickets[1] == tickets[1]
    doAssert w.buildings[first].queueTickets[2] == tickets[3]
    doAssert w.buildings[second].queueLength == 1
    doAssert w.players[0].gold == mage.gold and w.players[0].wood == woodBefore + mage.wood
    doAssert w.players[0].foodUsed == foodBefore

    # Two fast presses remove the last waiting Mage and then the active Mage.
    rightClickMage()
    doAssert w.selectedTrainingCount(0, churches, MageUnit) == 1
    rightClickMage()
    doAssert w.selectedTrainingCount(0, churches, MageUnit) == 0
    run.flushPlayerCommands()
    doAssert w.buildings[first].queueLength == 2 and w.buildings[first].trainTicks == 9
    doAssert w.buildings[first].queueTickets[0] == tickets[0]
    doAssert w.buildings[first].queueTickets[1] == tickets[3]
    doAssert w.buildings[second].queueLength == 0
    doAssert w.players[0].gold == 3 * mage.gold and w.players[0].wood == woodBefore + 3 * mage.wood
    doAssert w.players[0].foodUsed == foodBefore
    let empty = run.stateHash()
    rightClickMage()
    run.flushPlayerCommands()
    doAssert run.stateHash() == empty
    w.restore(snapshot)
    run.networked = true

  # Cancel unfinished sites through the HUD and Stop.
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
  window.onButtonPress(KeyS)
  window.onButtonRelease(KeyS)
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

  block deferredProductionAndRepeat:
    clearPlayerCommands()
    let snapshot = w.clone()
    discard placeGroup(StablesBuilding, 1)
    let id = placeGroup(BarracksBuilding, 1)[0]
    let producer = w.buildingIndex(id)
    selectedIds = @[id]
    primaryId = id
    let
      soldier = build.slots[0].origin + vec2(12)
      repeatButton = build.slots[w.contextualActions(0, selectedIds).card + 1].origin + vec2(12)
      before = run.submissions.len
    w.players[0].gold = 0
    w.players[0].wood = 0
    drawHud(soldier, {MouseLeft})
    run.flushPlayerCommands()
    doAssert run.submissions.len == before

    window.state.buttonDown = {KeyLeftShift}
    drawHud(soldier, {MouseLeft})
    window.onButtonPress(KeyX)
    window.onButtonRelease(KeyX)
    window.state.buttonDown = {}
    run.flushPlayerCommands()
    doAssert run.submissions.len == before + 2
    for index, kind in [SoldierUnit, KnightUnit]:
      let action = run.submissions[before + index]
      doAssert action.kind == ActionTrain and action.append
      doAssert action.first == kind.ord.int32 and action.entityId == id
      doAssert w.applyReplayAction(action)
    doAssert w.buildings[producer].queueFunding[0] == TrainingWaiting
    doAssert w.buildings[producer].buildingProgress().work == NoBuildingWork
    doAssert w.players[0].gold == 0

    let repeatBefore = run.submissions.len
    # The pending toggle is visible before either press has gone to the relay.
    for _ in 0 ..< 2:
      drawHud(repeatButton, {MouseLeft})
    run.flushPlayerCommands()
    doAssert run.submissions.len == repeatBefore + 2
    for index, enabled in [true, false]:
      let action = run.submissions[repeatBefore + index]
      doAssert action.kind == ActionRepeatTraining and action.entityId == id
      doAssert action.first == int32(enabled) and w.applyReplayAction(action)
      doAssert w.buildings[producer].repeatTraining == enabled
    w.restore(snapshot)
    clearPlayerCommands()
    echo "PASS Shift-click, Shift+X and the repeat training toggle"

  block productionBeforeConstruction:
    clearPlayerCommands()
    let snapshot = w.clone()
    var origin = NoTile
    for y in 10'i32 ..< w.map.side - 10:
      for x in 10'i32 ..< w.map.side - 10:
        if w.canPlace(BarracksBuilding, x, y) and w.tileOpen(x - 1, y) and
            w.occupancy[w.map.tileIndex(x - 1, y)] == NoEntity:
          origin = tile2(x, y)
          break
      if origin != NoTile: break
    doAssert origin != NoTile
    let
      x = origin.x.int32
      y = origin.y.int32
      builder = w.spawnUnit(0, PeonUnit, tile2(x - 1, y))
      planned = w.nextBuildingId
    w.players[0].gold = 0
    w.players[0].wood = 0
    doAssert w.applyBuild(0, builder, BarracksBuilding.ord.int32, x, y, append = true)
    doAssert w.ghostProducer(planned).id == planned and not w.hasBuilding(planned)
    selectedIds = @[planned]
    primaryId = planned
    let actions = w.contextualActions(0, selectedIds)
    doAssert TrainSoldierShortcut in actions and CancelSiteShortcut in actions
    sk.beginUi(window, window.size)
    let ghostBuild = sk.beginFrame(currentLayout(window).panel(
      GameUiRegion.BottomRight, PanelBuild)).buildPanels(actions.card + 1, reserveFooter = true)
    sk.endUi()
    let
      trainButton = ghostBuild.slots[0].origin + vec2(12)
      clearButton = ghostBuild.slots[actions.card - 1].origin + vec2(12)
      repeatButton = ghostBuild.slots[actions.card].origin + vec2(12)
      clearBefore = run.submissions.len
    drawHud(clearButton, {MouseLeft})
    run.flushPlayerCommands()
    doAssert run.submissions.len == clearBefore
    doAssert w.applySetRally(0, planned, x - 1, y)
    drawHud(clearButton, {MouseLeft})
    run.flushPlayerCommands()
    doAssert run.submissions.len == clearBefore + 1
    let clear = run.submissions[^1]
    doAssert clear.kind == ActionClearRally and clear.entityId == planned
    doAssert w.applyReplayAction(clear)
    doAssert not w.productionSite(planned).hasRally
    let
      before = run.submissions.len
    for _ in 0 ..< 2:
      drawHud(trainButton, {MouseLeft})
    drawHud(repeatButton, {MouseLeft})
    run.flushPlayerCommands()
    doAssert primaryId == planned and run.submissions.len == before + 3
    for action in run.submissions[before .. ^2]:
      doAssert action.kind == ActionTrain and action.append and action.entityId == planned
      doAssert w.applyReplayAction(action)
      w.retireProductionReservation(action)
    doAssert run.submissions[^1].kind == ActionRepeatTraining
    doAssert w.applyReplayAction(run.submissions[^1])
    w.retireProductionReservation(run.submissions[^1])
    let tickets = w.ghostProducer(planned).queueTickets
    doAssert w.ghostProducer(planned).repeatTraining and w.ghostProducer(planned).queueLength == 2

    # Group queue rows can cancel a specific unpaid portrait on a planned site.
    selectedIds.add churches[0]
    let waiting = productionQueueLayout(selectionFrame, selectedIds.len)
      .productionQueueRow(0).items[2]
    drawHud(waiting.origin + waiting.size * 0.5'f)
    window.onButtonPress(MouseRight)
    window.onButtonRelease(MouseRight)
    run.flushPlayerCommands()
    doAssert run.submissions.len == before + 4
    let cancel = run.submissions[^1]
    doAssert cancel.kind == ActionCancelTraining and cancel.entityId == planned
    doAssert cancel.first == tickets[1] and w.applyReplayAction(cancel)
    w.retireProductionReservation(cancel)
    doAssert w.ghostProducer(planned).queueLength == 1 and w.players[0].gold == 0

    selectedIds = @[planned]
    w.players[0].gold = 20000
    w.players[0].wood = 20000
    let foundation = w.awaitFoundation(0, BarracksBuilding, x, y)
    doAssert foundation == planned and w.ghostProducer(planned).id == NoEntity
    doAssert w.productionSite(planned).queueTickets[0] == tickets[0]
    let foundationBefore = run.submissions.len
    drawHud(trainButton, {MouseLeft})
    run.flushPlayerCommands()
    doAssert primaryId == planned and run.submissions.len == foundationBefore + 1
    doAssert run.submissions[^1].kind == ActionTrain and run.submissions[^1].append
    doAssert w.applyReplayAction(run.submissions[^1])
    w.retireProductionReservation(run.submissions[^1])
    doAssert w.productionSite(planned).queueLength == 2
    doAssert w.productionSite(planned).repeatTraining
    doAssert w.productionSite(planned).buildingProgress().work == ConstructionWork
    discard placeGroup(StablesBuilding, 1)
    discard placeGroup(BlacksmithBuilding, 1)
    doAssert w.contextualActions(0, selectedIds) == actions
    doAssert w.selectedProducer(0, selectedIds, KnightUnit, deferred = true) == planned
    shortcutState.resetShortcut()
    let riderBefore = run.submissions.len
    window.state.buttonDown = {KeyLeftShift}
    window.onButtonPress(KeyX)
    window.onButtonRelease(KeyX)
    window.state.buttonDown = {}
    run.flushPlayerCommands()
    doAssert run.submissions.len == riderBefore + 1
    let rider = run.submissions[^1]
    doAssert rider.kind == ActionTrain and rider.entityId == planned and rider.append
    doAssert rider.first == KnightUnit.ord.int32 and w.applyReplayAction(rider)
    w.restore(snapshot)
    clearPlayerCommands()
    echo "PASS planned and unfinished producers queue training, repeat, and exact cancellation"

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
