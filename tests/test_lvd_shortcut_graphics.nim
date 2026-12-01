## Executes the actual graphics key callback, not a duplicate dispatcher.
import std/[unittest, macros, importutils]
import windy/internal
include ../games/light_vs_dark/graphics
privateAccess(Window)

macro keyHandler(name: static[string]): untyped =
  ## Extracts the final gameplay callback after startup placeholders.
  let source = parseStmt(staticRead("../games/light_vs_dark/graphics.nim"))
  for node in source:
    if node.kind == nnkProcDef and node[0].repr == "runGraphics*":
      for child in node[^1]:
        if child.kind == nnkAsgn and child[0].repr == "window." & name and
            child[1].kind == nnkLambda:
          result = child
  if result.kind == nnkEmpty:
    error("missing production key handler")

suite "LvD production shortcut routing":
  test "left-hand commands preserve actions, cancellation and text input":
    window = newWindow("LvD shortcuts", ivec2(1600, 1000), visible = false)
    defer:
      window.close()
      window = nil
      run = nil
      clearPlayerCommands()
    sk = Silky(uiScale: 1)
    options.playerSlot = 1
    run = newGame(generateMap(DefaultSeed), TickRate * 60)
    run.world.players[0].gold = 10000
    run.world.players[0].wood = 10000
    run.world.players[0].foodCap = 100
    var
      matchMenu = HiddenMatchMenu
      preferences = Preferences()
      network: NetworkMatch
      scene: CharacterScene
      actionCam = initActionCam(subjectMode = true)
    proc playerMode(): bool =
      ## Mirrors the client ownership gate for the production callback.
      options.playerSlot > 0 and not run.replayMode
    let hooks = GraphicsHooks()
    keyHandler("onButtonPress")
    keyHandler("onButtonRelease")
    keyHandler("onFocusChange")
    proc tap(button: Button) =
      ## Sends one physical press and release through the gameplay callback.
      window.onButtonPress(button)
      window.onButtonRelease(button)
    proc buildKey(button: Button) =
      ## Opens the Worker menu before entering a construction key.
      tap(KeyB)
      tap(button)
    inputBindings = LvdControlProfile.defaults
    bindingCapture = false
    currentShortcuts = DefaultShortcuts
    resetHumanCommunication()
    pendingBuild = -1
    cancelGameplayGestures()
    shortcutState.resetShortcut()
    selectedIds = @[run.world.units[0].id]
    window.onButtonPress(KeyB)
    check shortcutState.armed
    window.onButtonPress(KeyB)
    check pendingBuild == -1
    check shortcutState.armed
    window.onButtonRelease(KeyB)
    window.onButtonPress(KeyB)
    check pendingBuild == BarracksBuilding.ord
    check not shortcutState.armed
    pendingBuild = -1
    window.onButtonPress(KeyB)
    check pendingBuild == -1
    check not shortcutState.armed
    window.onButtonRelease(KeyB)
    buildKey(KeyF)
    check pendingBuild == FarmBuilding.ord
    pendingBuild = -1
    shortcutState.resetShortcut()

    # An existing Town Hall keeps its replacement command unavailable.
    buildKey(KeyQ)
    check pendingBuild == -1
    check not shortcutState.armed

    # An unprefixed letter cannot place a building.
    window.onButtonPress(KeyF)
    window.onButtonRelease(KeyF)
    check pendingBuild == -1

    # Escape dismisses the palette without cancelling existing work.
    let firstWorker = selectedIds[0]
    require run.world.applyMove(0, firstWorker, 40, 40)
    window.onButtonPress(KeyB)
    window.onButtonRelease(KeyB)
    require shortcutState.armed
    window.onButtonPress(KeyEscape)
    window.onButtonRelease(KeyEscape)
    check not shortcutState.armed
    check matchMenu == HiddenMatchMenu
    run.flushPlayerCommands()
    check run.world.units[run.world.unitIndex(firstWorker)].state == UnitMoving
    for suffix in [KeyX, KeyA]:
      buildKey(suffix)
      run.flushPlayerCommands()
      check not shortcutState.armed
      check not attackMoveArmed
      check pendingBuild == -1
      check run.world.units[run.world.unitIndex(firstWorker)].state == UnitMoving

    var hall = NoEntity
    for building in run.world.buildings:
      if building.owner == 0 and building.kind == TownHallBuilding: hall = building.id
    selectedIds = @[hall]
    tap(KeyW)
    run.flushPlayerCommands()
    check run.world.buildings[run.world.buildingIndex(hall)].queueLength == 1
    shortcutState.resetShortcut()
    selectedIds = @[run.world.spawnUnit(0, SoldierUnit, tile2(30, 30))]
    window.onButtonPress(KeyA)
    check attackMoveArmed
    window.onButtonRelease(KeyA)
    attackMoveArmed = false
    shortcutState.resetShortcut()
    matchMenu = MatchSettings
    buildKey(KeyB)
    buildKey(KeyF)
    check pendingBuild == -1
    matchMenu = HiddenMatchMenu
    shortcutState.resetShortcut()
    let priorSelection = selectedIds
    selectedIds = @[hall]
    window.state.buttonDown = {KeyLeftSuper}
    tap(KeyW)
    window.state.buttonDown = {}
    selectedIds = priorSelection
    run.flushPlayerCommands()
    check run.world.buildings[run.world.buildingIndex(hall)].queueLength == 1

    # H trains at the Barracks. S stops units and cancels one queued unit.
    shortcutState.resetShortcut()
    let soldier = selectedIds[0]
    let worker = run.world.units[0].id
    let barracks = hall
    selectedIds = @[worker]
    buildKey(KeyQ)
    check pendingBuild == TownHallBuilding.ord
    pendingBuild = -1
    run.world.buildings[run.world.buildingIndex(hall)].kind = BarracksBuilding
    selectedIds = @[barracks, soldier]
    for id in [soldier, worker]:
      require run.world.applyMove(0, id, 40, 40)
      require run.world.applyMove(0, id, 41, 40, append = true)
    tap(KeyH)
    run.flushPlayerCommands()
    check run.world.buildings[run.world.buildingIndex(barracks)].queueLength == 2
    for id in [soldier, worker]:
      check run.world.units[run.world.unitIndex(id)].state == UnitMoving
      check run.world.units[run.world.unitIndex(id)].orderQueue.len == 1
    window.onButtonPress(KeyS)
    window.onButtonPress(KeyS)
    window.onButtonRelease(KeyS)
    run.flushPlayerCommands()
    check run.world.buildings[run.world.buildingIndex(barracks)].queueLength == 1
    check run.world.units[run.world.unitIndex(soldier)].state == UnitIdle
    check run.world.units[run.world.unitIndex(soldier)].orderQueue.len == 0
    check run.world.units[run.world.unitIndex(worker)].state == UnitMoving
    tap(KeyH)
    run.flushPlayerCommands()
    shortcutState.resetShortcut()
    selectedIds = @[soldier, worker]
    tap(KeyS)
    run.flushPlayerCommands()
    for id in [soldier, worker]:
      check run.world.units[run.world.unitIndex(id)].state == UnitIdle
      check run.world.units[run.world.unitIndex(id)].orderQueue.len == 0
    shortcutState.resetShortcut()
    selectedIds = @[soldier]
    window.onButtonPress(KeyA)
    check attackMoveArmed
    window.onButtonPress(KeyEscape)
    check not attackMoveArmed
    check matchMenu == HiddenMatchMenu
    window.onButtonRelease(KeyA)
    shortcutState.resetShortcut()
    inputBindings[AttackMoveInput] = [KeyW, ButtonUnknown]
    window.onButtonPress(KeyA)
    check not attackMoveArmed
    window.onButtonRelease(KeyA)
    window.onButtonPress(KeyW)
    check attackMoveArmed
    window.onButtonRelease(KeyW)
    inputBindings[StopInput] = [KeyJ, ButtonUnknown]
    window.onButtonPress(KeyJ)
    check not attackMoveArmed
    inputBindings = LvdControlProfile.defaults

    # The Barracks owns A even with a soldier in the same selection.
    shortcutState.resetShortcut()
    run.world.buildings.add Building(owner: 0, kind: LumberMillBuilding,
      state: BuildingComplete, hp: 100)
    require run.world.canTrain(barracks, ArcherUnit)
    selectedIds = @[barracks, soldier]
    tap(KeyA)
    run.flushPlayerCommands()
    check not attackMoveArmed
    check run.world.buildings[run.world.buildingIndex(barracks)].queueLength == 3

    # X trains a knight without cancelling units already in the queue.
    for kind in [StablesBuilding, BlacksmithBuilding]:
      run.world.buildings.add Building(owner: 0, kind: kind,
        state: BuildingComplete, hp: 100)
    require run.world.canTrain(barracks, KnightUnit)
    require run.world.applyMove(0, soldier, 40, 40)
    require run.world.applyMove(0, soldier, 41, 40, append = true)
    let beforeKnight = run.world.buildings[run.world.buildingIndex(barracks)].queue
    tap(KeyX)
    run.flushPlayerCommands()
    let producer = run.world.buildings[run.world.buildingIndex(barracks)]
    check producer.queueLength == 4
    for slot in 0 ..< 3:
      check producer.queue[slot] == beforeKnight[slot]
    check producer.queue[3] == KnightUnit.ord.uint8 + 1
    check run.world.units[run.world.unitIndex(soldier)].state == UnitMoving
    check run.world.units[run.world.unitIndex(soldier)].orderQueue.len == 1
    check not shortcutState.armed

    # Selection, mouse orders and focus changes dismiss the pending prefix.
    selectedIds = @[worker]
    window.onButtonPress(KeyB)
    window.onButtonRelease(KeyB)
    require shortcutState.armed
    selectedIds = @[barracks]
    tap(KeyB)
    check not shortcutState.armed
    check pendingBuild == -1
    run.flushPlayerCommands()
    check run.world.buildings[run.world.buildingIndex(barracks)].queueLength == 4
    selectedIds = @[worker]
    window.onButtonPress(KeyB)
    window.onButtonRelease(KeyB)
    selectedIds = @[run.world.units[1].id]
    window.onButtonPress(KeyF)
    window.onButtonRelease(KeyF)
    check not shortcutState.armed
    check pendingBuild == -1
    selectedIds = @[worker]
    window.onButtonPress(KeyB)
    window.onButtonRelease(KeyB)
    window.onButtonPress(MouseRight)
    window.onButtonRelease(MouseRight)
    check not shortcutState.armed
    window.onButtonPress(KeyB)
    window.onButtonRelease(KeyB)
    require shortcutState.armed
    window.onFocusChange()
    check not shortcutState.armed

    # Text and modal owners precede both persistent menu and combat dispatch.
    resetHumanCommunication()
    shortcutState.resetShortcut()
    selectedIds = @[worker]
    window.onButtonPress(KeyB)
    window.onButtonRelease(KeyB)
    require shortcutState.armed
    window.onButtonPress(KeyEnter)
    require humanCommunicationBlocksGameplay()
    check not shortcutState.armed
    for key in [KeyB, KeyF, KeyT, KeyA]:
      window.onButtonPress(key)
      window.onButtonRelease(key)
    check not attackMoveArmed
    check pendingBuild == -1
    resetHumanCommunication()
    matchMenu = MatchSettings
    window.onButtonPress(KeyA)
    check not attackMoveArmed
    window.onButtonRelease(KeyA)
    matchMenu = HiddenMatchMenu
    bindingCapture = true
    window.onButtonPress(KeyA)
    check not attackMoveArmed
    window.onButtonRelease(KeyA)
    bindingCapture = false

    # X abandons previews without clearing the worker's actual orders.
    resetHumanCommunication()
    window.runeInputEnabled = false
    shortcutState.resetShortcut()
    pendingBuild = -1
    cancelGameplayGestures()
    selectedIds = @[worker]
    require run.world.applyMove(0, worker, 40, 40)
    for intent in 0 .. 2:
      case intent
      of 0:
        selectedIds = @[worker]
        buildKey(KeyF)
        require pendingBuild == FarmBuilding.ord
      of 1:
        selectedIds = @[soldier]
        window.onButtonPress(KeyA)
        require attackMoveArmed
      else:
        selectedIds = @[worker]
        lineGesture = LineGesture(active: true, dragging: true)
        rightOrderStarted = true
      window.onButtonPress(KeyX)
      window.onButtonRelease(KeyX)
      run.flushPlayerCommands()
      check pendingBuild == -1
      check not attackMoveArmed
      check attackHeldButtons == {}
      check not lineGesture.active
      check not rightOrderStarted
      check matchMenu == HiddenMatchMenu
      check run.world.units[run.world.unitIndex(worker)].state == UnitMoving
      window.onButtonRelease(KeyA)

    # Shift+X cancels one queued unit while plain X trains Knights.
    selectedIds = @[barracks]
    let index = run.world.buildingIndex(barracks)
    require run.world.buildings[index].queueLength == 4
    window.state.buttonDown = {KeyLeftShift}
    for i in 0 .. 4: window.onButtonPress(KeyX)
    run.flushPlayerCommands()
    check run.world.buildings[index].queueLength == 3
    window.onButtonRelease(KeyX)
    window.onButtonPress(KeyX)
    window.onButtonRelease(KeyX)
    run.flushPlayerCommands()
    check run.world.buildings[index].queueLength == 2
    window.state.buttonDown = {}

    # Mixed selection cancels construction and stops units with the same X.
    run.world.buildings[index].state = BuildingUnderConstruction
    selectedIds = @[worker, barracks]
    window.onButtonPress(KeyX)
    window.onButtonRelease(KeyX)
    run.flushPlayerCommands()
    check run.world.buildings[index].state == BuildingDying
    check run.world.units[run.world.unitIndex(worker)].state == UnitIdle

    # X closes menus, but remains a letter in text fields.
    matchMenu = MatchSettings
    window.onButtonPress(KeyX)
    window.onButtonRelease(KeyX)
    check matchMenu == PauseMenu
    window.onButtonPress(KeyX)
    window.onButtonRelease(KeyX)
    check matchMenu == HiddenMatchMenu
    window.onButtonPress(KeyEnter)
    window.onButtonRelease(KeyEnter)
    require humanCommunicationTyping()
    window.onButtonPress(KeyX)
    window.onButtonRelease(KeyX)
    check humanCommunicationTyping()
    window.onButtonPress(KeyEscape)
    window.onButtonRelease(KeyEscape)
    finishHumanCommunicationFrame()
    check not window.visible

  test "idle worker shortcut cycles focuses and respects input owners":
    window = newWindow("LvD idle worker shortcut", ivec2(1600, 1000),
      visible = false)
    defer:
      window.close()
      window = nil
      run = nil
      clearPlayerCommands()
      currentShortcuts = DefaultShortcuts
      resetHumanCommunication()
    sk = Silky(uiScale: 1)
    options.playerSlot = 1
    run = newGame(generateMap(DefaultSeed), TickRate * 60)
    var
      matchMenu = HiddenMatchMenu
      preferences = Preferences()
      network: NetworkMatch
      scene: CharacterScene
      actionCam = initActionCam(subjectMode = true)
    proc playerMode(): bool =
      ## Mirrors the ordinary client ownership gate for the real callback.
      options.playerSlot > 0 and not run.replayMode
    let hooks = GraphicsHooks()
    keyHandler("onButtonPress")
    keyHandler("onButtonRelease")
    inputBindings = LvdControlProfile.defaults
    currentShortcuts = DefaultShortcuts
    bindingCapture = false
    resetHumanCommunication()
    shortcutState.resetShortcut()
    var workers: seq[int32]
    for unit in run.world.units:
      if unit.owner == 0 and unit.kind == PeonUnit: workers.add unit.id
    require workers.len >= 2
    selectedIds = @[]
    primaryId = NoEntity
    pendingBuild = FarmBuilding.ord
    attackMoveArmed = true
    lineGesture = LineGesture(active: true, dragging: true)
    let before = run.stateHash()
    window.onButtonPress(KeyG)
    check selectedIds == @[workers[0]] and primaryId == workers[0]
    check cameraTarget == renderPoint(run.world.units[run.world.unitIndex(primaryId)])
    check pendingBuild == -1 and not attackMoveArmed and not lineGesture.active
    check not followSelection
    window.onButtonPress(KeyG)
    check primaryId == workers[0]
    window.onButtonRelease(KeyG)
    for id in workers[1 .. ^1]:
      window.onButtonPress(KeyG)
      window.onButtonRelease(KeyG)
      check selectedIds == @[id] and primaryId == id
    window.onButtonPress(KeyG)
    window.onButtonRelease(KeyG)
    check primaryId == workers[0]
    run.flushPlayerCommands()
    check run.stateHash() == before

    for id in workers:
      run.world.units[run.world.unitIndex(id)].state = UnitMoving
    let priorSelection = selectedIds
    window.onButtonPress(KeyG)
    window.onButtonRelease(KeyG)
    check selectedIds == priorSelection
    for id in workers:
      run.world.units[run.world.unitIndex(id)].state = UnitIdle

    for menu in [PauseMenu, MatchSettings]:
      matchMenu = menu
      window.onButtonPress(KeyG)
      window.onButtonRelease(KeyG)
      check selectedIds == priorSelection
    matchMenu = HiddenMatchMenu
    bindingCapture = true
    window.onButtonPress(KeyG)
    window.onButtonRelease(KeyG)
    check selectedIds == priorSelection
    bindingCapture = false
    for modifier in [KeyLeftControl, KeyLeftSuper, KeyLeftAlt]:
      window.state.buttonDown = {modifier}
      window.onButtonPress(KeyG)
      window.onButtonRelease(KeyG)
      check selectedIds == priorSelection
    window.state.buttonDown = {}
    window.onButtonPress(KeyEnter)
    window.onButtonRelease(KeyEnter)
    require humanCommunicationTyping()
    window.onButtonPress(KeyG)
    window.onButtonRelease(KeyG)
    check humanCommunicationTyping() and selectedIds == priorSelection
    resetHumanCommunication()
    for replay in [false, true]:
      options.playerSlot = if replay: 1 else: 0
      run.replayMode = replay
      window.onButtonPress(KeyG)
      window.onButtonRelease(KeyG)
      check selectedIds == priorSelection
    options.playerSlot = 1
    run.replayMode = false

    check currentShortcuts.setShortcut(IdlePeonShortcut, ",") == ""
    window.onButtonPress(KeyG)
    window.onButtonRelease(KeyG)
    check selectedIds == priorSelection
    window.onButtonPress(KeyComma)
    window.onButtonRelease(KeyComma)
    check selectedIds == @[workers[1]]
    check not window.visible
