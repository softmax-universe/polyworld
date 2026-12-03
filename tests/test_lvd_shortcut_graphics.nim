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
    proc applyPresentedSelection() = discard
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
    check shortcutState.armed
    pendingBuild = -1
    window.onButtonPress(KeyB)
    check pendingBuild == -1
    check shortcutState.armed
    window.onButtonRelease(KeyB)
    # The open menu takes another choice without a second prefix.
    tap(KeyF)
    check pendingBuild == FarmBuilding.ord
    check shortcutState.armed
    pendingBuild = -1
    shortcutState.resetShortcut()

    # A building the player cannot pay for is refused with the menu left
    # open, so repeating its key works as soon as the gold arrives.
    let savedGold = run.world.players[0].gold
    run.world.players[0].gold = 0
    buildKey(KeyF)
    check pendingBuild == -1
    check shortcutState.armed
    check run.world.purchaseFeedback(0).len > 0
    tap(KeyF)
    check pendingBuild == -1
    check shortcutState.armed
    run.world.players[0].gold = savedGold
    for press in 0 ..< 2:
      tap(KeyF)
      check pendingBuild == FarmBuilding.ord
      check shortcutState.armed
    pendingBuild = -1
    shortcutState.resetShortcut()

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

    # Selection and focus changes dismiss the open menu; a mouse order does not.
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
    check pendingBuild == -1
    check not buildCancelClick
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
    proc applyPresentedSelection() = discard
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

  test "open Build menu, added control groups and camera locations":
    window = newWindow("LvD interface shortcuts", ivec2(1600, 1000),
      visible = false)
    let previousBindings = customBindingsEnabled
    defer:
      window.close()
      window = nil
      run = nil
      clearPlayerCommands()
      currentShortcuts = DefaultShortcuts
      inputBindings = LvdControlProfile.defaults
      customBindingsEnabled = previousBindings
      hudControlGroups.clearControlGroups()
      cameraBookmarks.clearCameraLocations()
      debugMenuOpen = false
      resetHumanCommunication()
    sk = Silky(uiScale: 1)
    options.playerSlot = 1
    run = newGame(generateMap(DefaultSeed), TickRate * 60)
    run.world.players[0].gold = 10000
    run.world.players[0].wood = 10000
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
    proc applyPresentedSelection() = discard
    keyHandler("onButtonPress")
    keyHandler("onButtonRelease")
    proc tap(button: Button, held: set[Button] = {}) =
      ## Sends one physical press and release, optionally under modifiers.
      window.state.buttonDown = held
      window.onButtonPress(button)
      window.onButtonRelease(button)
      window.state.buttonDown = {}
    inputBindings = LvdControlProfile.defaults
    customBindingsEnabled = true
    currentShortcuts = DefaultShortcuts
    bindingCapture = false
    resetHumanCommunication()
    shortcutState.resetShortcut()
    pendingBuild = -1
    cancelGameplayGestures()
    hudControlGroups.clearControlGroups()
    cameraBookmarks.clearCameraLocations()
    var workers: seq[int32]
    for unit in run.world.units:
      if unit.owner == 0 and unit.kind == PeonUnit: workers.add unit.id
    require workers.len >= 3
    selectedIds = @[workers[0]]
    primaryId = workers[0]
    let before = run.stateHash()

    # Escape and Cancel leave a blueprint for the menu; Escape then closes it.
    tap(KeyB)
    tap(KeyF)
    require pendingBuild == FarmBuilding.ord and shortcutState.armed
    window.onButtonPress(KeyEscape)
    check pendingBuild == -1
    check shortcutState.armed
    window.onButtonPress(KeyEscape)
    check shortcutState.armed
    check matchMenu == HiddenMatchMenu
    window.onButtonRelease(KeyEscape)
    tap(KeyT)
    check pendingBuild == TowerBuilding.ord
    tap(KeyF)
    check pendingBuild == FarmBuilding.ord
    tap(KeyX)
    check pendingBuild == -1
    check shortcutState.armed
    tap(KeyF)
    require pendingBuild == FarmBuilding.ord

    # A right click drops only the blueprint, then is an ordinary order.
    tap(MouseRight)
    check pendingBuild == -1
    check shortcutState.armed
    check buildCancelClick
    buildCancelClick = false
    tap(MouseRight)
    check shortcutState.armed
    check not buildCancelClick
    tap(KeyEscape)
    check not shortcutState.armed
    check matchMenu == HiddenMatchMenu

    # Shift+number adds the selection; Ctrl+number still replaces the group.
    tap(Key3, {KeyLeftControl})
    check hudControlGroups[2] == @[workers[0]]
    selectedIds = @[workers[1], workers[0]]
    primaryId = workers[1]
    tap(Key3, {KeyLeftShift})
    check hudControlGroups[2] == @[workers[0], workers[1]]
    check selectedIds == @[workers[1], workers[0]]
    selectedIds = @[workers[2]]
    primaryId = workers[2]
    tap(Key3, {KeyRightShift})
    tap(Key4, {KeyLeftShift})
    check hudControlGroups[2] == @[workers[0], workers[1], workers[2]]
    check hudControlGroups[3] == @[workers[2]]
    check selectedIds == @[workers[2]]
    tap(Key3)
    check selectedIds == @[workers[0], workers[1], workers[2]]
    tap(Key3, {KeyLeftControl, KeyLeftShift})
    check hudControlGroups[2] == @[workers[0], workers[1], workers[2]]
    selectedIds = @[workers[1]]
    tap(Key3, {KeyLeftControl})
    check hudControlGroups[2] == @[workers[1]]

    # Shift+F key saves the camera target and the bare key jumps back to it.
    let
      home = vec3(12, 0, -7)
      away = vec3(-30, 0, 40)
    cameraTarget = home
    cameraDistance = 12
    followSelection = true
    tap(KeyF2)
    check cameraTarget == home
    check followSelection
    tap(KeyF2, {KeyLeftShift})
    check run.world.purchaseFeedback(0) == "Camera location F2 saved"
    cameraTarget = away
    cameraDistance = 60
    tap(KeyF8, {KeyRightShift})
    check cameraTarget == away
    # Each location brings back the zoom it was saved at.
    cameraDistance = 30
    tap(KeyF2)
    check cameraTarget == home
    check cameraDistance == 12
    check not followSelection
    tap(KeyF8)
    check cameraTarget == away
    check cameraDistance == 60
    tap(KeyF5)
    check cameraTarget == away
    check cameraDistance == 60

    # Other modifiers, menus and replays' saved slots stay out of the way.
    for modifier in [KeyLeftControl, KeyLeftAlt, KeyLeftSuper]:
      tap(KeyF2, {modifier})
      tap(KeyF8, {modifier, KeyLeftShift})
      check cameraTarget == away
    matchMenu = PauseMenu
    tap(KeyF2)
    tap(KeyF8, {KeyLeftShift})
    check cameraTarget == away
    matchMenu = HiddenMatchMenu
    cameraTarget = vec3(1, 0, 1)
    tap(KeyF8)
    check cameraTarget == away
    options.playerSlot = 0
    tap(KeyF2)
    check cameraTarget == home
    options.playerSlot = 1

    # The debug menu moved to F9, and a key the player bound wins its slot.
    debugMenuOpen = false
    tap(KeyF1)
    check not debugMenuOpen
    tap(KeyF9)
    check debugMenuOpen
    debugMenuOpen = false
    inputBindings[DebugInput] = [KeyF3, ButtonUnknown]
    check KeyF3.lvdInputBound
    tap(KeyF3, {KeyLeftShift})
    check not cameraBookmarks[2].saved
    check debugMenuOpen

    run.flushPlayerCommands()
    check run.stateHash() == before
    check not window.visible
