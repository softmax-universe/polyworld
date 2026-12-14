## Real production keyboard, camera, selection and order callbacks; no browser.
import std/[unittest, macros, importutils]
import windy/internal
from constructionfixture import addFixtureBuilding, awaitFoundation
from trafficfixture import openTrafficMap, trafficFixture
from ../diplomacies import DiplomacySettings
include ../graphics
privateAccess(Window)
privateAccess(BuildingArt)

macro production(name: static[string]): untyped =
  for node in parseStmt(staticRead("../graphics.nim")):
    if node.kind == nnkProcDef and node[0].repr == "runGraphics*":
      for child in node[^1]:
        if child.kind == nnkProcDef and child[0].repr == name:
          if name == "applyPresentedSelection":
            # The hidden fixture tests input with the focus gate open.
            child.params[1][^1] = newLit(true)
          return child
        if child.kind == nnkAsgn and child[1].kind == nnkLambda and
            child[0].repr == "window." & name: return child
  error("Missing production routine: " & name)

proc main() =
  let hooks = GraphicsHooks()
  window = newWindow("LvD attack input contract", ivec2(1600, 1000), visible = false)
  sk = Silky(uiScale: gameUiScale(window))
  defer:
    window.close()
    window = nil
    run = nil
    clearPlayerCommands()
  var
    matchMenu = HiddenMatchMenu
    actionCam = initActionCam(subjectMode = true)
    preferences: Preferences
    network: NetworkMatch
    presentedProjection: Mat4
    presentedSize: IVec2
    scene: CharacterScene
    buildingArt: BuildingArt
    grove: Grove
    scenery: seq[GrovePlacement]
    # Input can enqueue marks without uploading or drawing their meshes.
    clickMarks, attackClickMarks: ClickMarkSystem
  when defined(windows):
    proc selectionEventPoint(current: Window, button: Button): Vec2 =
      ## The fixture calls callbacks directly, without a Win32 mouse message.
      current.mousePos.vec2
  proc rebakeScene(initial = false) =
    ## The tile overlay shortcut has no terrain to upload in this input fixture.
    discard
  production("playerMode")
  production("selectionTarget")
  production("selectedCount")
  production("selectEntity")
  production("clearSelection")
  production("selectAllUnits")
  production("pruneSelection")
  production("selectedCenter")
  production("selectedRadius")
  production("screenPosition")
  production("pickEntity")
  production("pickSelectionEntity")
  production("structureAtTile")
  production("insideBox")
  production("boxedUnits")
  production("selectBox")
  production("updateCamera")
  production("updateWorldSelection")
  production("applyPresentedSelection")
  production("buildGhostOrigin")
  production("queuePendingBuild")
  production("clickTilePoint")
  production("issueSelectedMove")
  production("issueSelectedCast")
  production("updatePlayerOrder")
  production("onButtonPress")
  production("onButtonRelease")
  let vp = perspective(45'f32, 1.6, 0.1, 1000) *
    lookAt(vec3(0, 22, 18), vec3(0), vec3(0, 1, 0))
  var soldier, other: int32
  var target: Tile2

  proc pointAt(point: Vec2) =
    window.state.mousePos = ivec2(point.x.int32, point.y.int32)
    sk.mousePos = window.mousePos.vec2 / sk.uiScale

  proc pointAtTile(tile: Tile2) =
    pointAt(screenPosition(clickTilePoint(tile.x.int32, tile.y.int32), vp))

  proc fixture(world: World = nil) =
    clearPlayerCommands()
    cancelGameplayGestures()
    shortcutHeldButtons = {}
    shortcutFrameButtons = {}
    attackPressedButtons = {}
    attackMoveArmed = false
    pendingBuild = -1
    resetHumanCommunication()
    shortcutState.resetShortcut()
    inputBindings = LvdControlProfile.defaults
    customBindingsEnabled = true
    mouseKeyAliasesEnabled = false
    bindingCapture = false
    matchMenu = HiddenMatchMenu
    network = nil
    presentedSize = ivec2(0)
    options.playerSlot = 1
    viewMode = 0
    if world == nil:
      run = Game(world: newWorld(generateMap(DefaultSeed), TickRate * 60))
      run.world.buildings.setLen(0)
      run.world.units.setLen(0)
    else:
      run = Game(world: world)
    run.networked = true
    run.recorder = initReplayRecorder(Setup(gridTiles: run.world.map.side.uint16,
      maximumTicks: (TickRate*60).uint32, decisionTicks: DecisionTicks.uint16,
      players: @[ReplayPlayerSetup(id: 0), ReplayPlayerSetup(id: 1)]))
    transport = initPlayer(live = true, durationTicks = TickRate * 60, playing = true)
    cameraTarget = vec3(0)
    followSelection = false
    actionCam.takeManual()
    window.state.buttonDown = {}
    window.state.perFrame = PerFrame()
    let half = run.world.map.side div 2
    soldier = run.world.spawnUnit(0, SoldierUnit, tile2(half-4, half))
    other = run.world.spawnUnit(0, SoldierUnit, tile2(half-4, half+2))
    selectedIds = @[soldier]
    primaryId = soldier
    target = tile2(half+4, half)
    pointAtTile(target)

  proc processInputFrame(focused = true) =
    defer:
      worldSelectionButtons = {}
      mapPingPointerCaptured = false
    applyPresentedSelection(focused)
    updateCamera(0, focused = focused)
    if focused and matchMenu == HiddenMatchMenu and not humanCommunicationBlocksGameplay() and
        not bindingCapture:
      updateWorldSelection(vp)
      updatePlayerOrder(vp, focused = focused)

  proc inputFrame(pressed: set[Button] = {}; released: set[Button] = {}, focused = true) =
    window.state.buttonDown = (window.state.buttonDown + pressed) - released
    window.state.perFrame = PerFrame(buttonPressed: pressed, buttonReleased: released)
    for button in pressed: window.onButtonPress(button)
    for button in released: window.onButtonRelease(button)
    processInputFrame(focused)

  proc pointAtUnit(id: int32) =
    ## Places the cursor on the rendered body used by production picking.
    let unit = run.world.units[run.world.unitIndex(id)]
    pointAt(screenPosition(renderPoint(unit) +
      vec3(0, UnitHeights[unit.kind] * 0.5'f, 0), vp))

  proc pointNearUnit(id: int32, offset: Vec2) =
    ## Aims at ground beside the rendered unit, beyond direct pixel picking.
    let position = renderPoint(run.world.units[run.world.unitIndex(id)])
    pointAt(screenPosition(vec3(position.x + offset.x, cameraTarget.y,
      position.z + offset.y), vp))

  proc leftClick() =
    ## Drives an ordinary primary press and release through the real callbacks.
    inputFrame({MouseLeft})
    inputFrame(released = {MouseLeft})
    run.flushPlayerCommands()

  proc rightClick() =
    inputFrame({MouseRight})
    inputFrame(released = {MouseRight})
    run.flushPlayerCommands()

  proc applySubmittedOrders(append: bool, count = 1) =
    ## Applies the input's authoritative commands to inspect actual unit queues.
    require run.submissions.len == count
    for action in run.submissions:
      check action.append == append
      require run.world.applyReplayAction(action)
    run.submissions.setLen(0)

  proc depotFixture(kind: BuildingKind): int32 =
    ## Places a visible owned building and selects a peon for real right clicks.
    fixture()
    let half = run.world.map.side div 2
    result = run.world.spawnUnit(0, PeonUnit, tile2(half-5, half))
    selectedIds = @[result]
    primaryId = result
    run.world.buildings.add Building(id: FirstBuildingId, owner: 0,
      kind: kind, hp: 500, state: BuildingComplete,
      footprint: BuildingTable[kind].footprint,
      origin: tile2(half+2, half-1))
    run.world.buildingSlot.setLen(run.world.map.mines.len + 1)
    run.world.buildingSlot[run.world.map.mines.len] = 0
    let size = BuildingTable[kind].footprint
    pointAtTile(tile2(half+2+size.width div 2, half-1+size.depth div 2))

  suite "LvD spectator views":
    test "score clicks switch shared sight while paused and toggle back to global":
      fixture(newWorld(openTrafficMap(4), 1000,
        DiplomacySettings(teams: @[0'i32, 1, 0, 1])))
      options.playerSlot = 0
      transport.playing = false
      followSelection = true
      let
        world = run.world
        ally = world.spawnUnit(2, PeonUnit, tile2(25, 25))
        nearby = world.spawnUnit(1, PeonUnit, tile2(26, 25))
        distant = world.spawnUnit(1, PeonUnit, tile2(55, 55))
        scores = currentLayout(window).spectatorScoreLayout(world.players.len)
      world.rebuildVision()
      proc visibleUnit(id: int32): bool =
        shownUnit(world.units[world.unitIndex(id)])
      let name = scores.spectatorScoreRow(0).name
      pointAt((name.origin + name.size / 2) * sk.uiScale)
      leftClick()
      check viewMode == 1
      check visibleUnit(soldier) and visibleUnit(ally) and visibleUnit(nearby)
      check not visibleUnit(distant)
      check selectedIds == @[soldier] and followSelection
      let kills = scores.spectatorScoreRow(1).metrics[ScoreKills]
      pointAt((kills.origin + kills.size / 2) * sk.uiScale)
      leftClick()
      check viewMode == 2
      check visibleUnit(distant) and not visibleUnit(soldier)
      check selectedIds.len == 0 and primaryId == NoEntity and not followSelection
      leftClick()
      check viewMode == 0
      check visibleUnit(soldier) and visibleUnit(distant)
      check not transport.playing and run.submissions.len == 0

  suite "LvD map ping input":
    test "backtick pings the battlefield without changing selection":
      fixture()
      pointAt(screenPosition(vec3(4.23, cameraTarget.y, 0.74), vp))
      let ground = pickGroundPoint(window.mousePos.vec2, window.size.vec2,
        vp, cameraTarget.y)
      let (x, y) = groundTile(ground, mapHalf(), run.world.map.side)
      inputFrame({KeyBacktick})
      check run.submissions.len == 0
      inputFrame({KeyBacktick})
      check run.submissions.len == 0
      inputFrame(released = {KeyBacktick})
      require run.submissions.len == 1
      let action = run.submissions[0]
      check action.kind == ActionPing
      check action.pingKind == NeutralPing
      check action.playerId == 0
      check (action.first, action.second) == (x, y)
      check selectedIds == @[soldier] and primaryId == soldier

      inputFrame({KeyBacktick})
      check run.submissions.len == 1
      inputFrame(released = {KeyBacktick})
      check run.submissions.len == 2

      # Two taps received before the next frame still send both pings.
      window.onButtonPress(KeyBacktick)
      window.onButtonRelease(KeyBacktick)
      window.onButtonPress(KeyBacktick)
      inputFrame(released = {KeyBacktick})
      check run.submissions.len == 4

    test "backtick pings the minimap without moving the camera or starting a drag":
      fixture()
      let
        layout = currentLayout(window)
        minimap = attackMinimapArea(layout).fitMinimap(run.world.map.side, run.world.map.height)
        startingCamera = cameraTarget
      pointAt((minimap.origin + minimap.size * vec2(0.31, 0.41)) * sk.uiScale)
      let tile = attackMinimapTile(layout, sk.mousePos, run.world.map.side,
        run.world.map.height)
      require tile != NoTile
      inputFrame({KeyBacktick})
      inputFrame(released = {KeyBacktick})
      require run.submissions.len == 1
      let action = run.submissions[0]
      check action.kind == ActionPing
      check tile2(action.first, action.second) == tile
      check selectedIds == @[soldier] and primaryId == soldier
      check cameraTarget == startingCamera
      check not minimapPanning and not selectionStarted

    test "hold and release selects each icon at the original battlefield tile":
      for kind in AttackPing .. BrokenHeartPing:
        fixture()
        let ground = pickGroundPoint(window.mousePos.vec2, window.viewSize.vec2,
          vp, cameraTarget.y)
        let (x, y) = groundTile(ground, mapHalf(), run.world.map.side)
        presentedProjection = vp
        presentedSize = window.size
        inputFrame({KeyBacktick})
        require mapPingGesture.target.tile == tile2(x, y)
        mapPingGesture.startedAt = getMonoTime() - MapPingHoldTime
        check mapPingWheelOpen()
        let angle = float32(kind.ord - AttackPing.ord) * PI.float32 / 3
        pointAt((mapPingWheelCenter() + vec2(sin(angle), -cos(angle)) * 53) * sk.uiScale)
        check mapPingWheelSelection(window.mousePos.vec2) == kind
        inputFrame({KeyBacktick})
        check run.submissions.len == 0
        inputFrame(released = {KeyBacktick})
        require run.submissions.len == 1
        let action = run.submissions[0]
        check action.kind == ActionPing and action.pingKind == kind
        check (action.first, action.second) == (x, y)
        check selectedIds == @[soldier] and primaryId == soldier

    test "clamped minimap wheel chooses the visible sector and keeps the marked tile":
      fixture()
      let
        layout = currentLayout(window)
        minimap = attackMinimapArea(layout).fitMinimap(run.world.map.side, run.world.map.height)
      pointAt((minimap.origin + minimap.size * vec2(0.96, 0.04)) * sk.uiScale)
      let tile = attackMinimapTile(layout, sk.mousePos, run.world.map.side,
        run.world.map.height)
      require tile != NoTile
      inputFrame({KeyBacktick})
      mapPingGesture.startedAt = getMonoTime() - MapPingHoldTime
      let center = mapPingWheelCenter()
      check center != sk.mousePos
      check mapPingWheelSelection(window.mousePos.vec2) == NeutralPing
      pointAt((center + vec2(-46, -26)) * sk.uiScale)
      inputFrame(released = {KeyBacktick})
      require run.submissions.len == 1
      let action = run.submissions[0]
      check action.kind == ActionPing and action.pingKind == BrokenHeartPing
      check tile2(action.first, action.second) == tile
      check not minimapPanning and not selectionStarted

    test "center release, Escape and focus loss dismiss the wheel without a ping":
      fixture()
      inputFrame({KeyBacktick})
      mapPingGesture.startedAt = getMonoTime() - MapPingHoldTime
      inputFrame(released = {KeyBacktick})
      check run.submissions.len == 0

      for escape in [true, false]:
        inputFrame({KeyBacktick})
        mapPingGesture.startedAt = getMonoTime() - MapPingHoldTime
        pointAt((mapPingWheelCenter() + vec2(0, -53)) * sk.uiScale)
        if escape:
          inputFrame({KeyEscape})
          check matchMenu == HiddenMatchMenu
          inputFrame(released = {KeyEscape})
        else:
          inputFrame(focused = false)
        check not mapPingGesture.active
        inputFrame(released = {KeyBacktick})
        check run.submissions.len == 0

    test "Alt-left-click still pings without replacing selection":
      fixture()
      inputFrame({KeyLeftAlt, MouseLeft})
      require run.submissions.len == 1
      check run.submissions[0].kind == ActionPing
      check selectedIds == @[soldier] and primaryId == soldier
      inputFrame(released = {KeyLeftAlt, MouseLeft})

  suite "LvD right-click queue replacement":
    test "a casualty during a click or formation drag preserves the survivors' order":
      for attack in [false, true]:
        for drag in [false, true]:
          fixture()
          run.networked = false
          selectedIds.add other
          if attack: inputFrame({KeyA})
          inputFrame({MouseRight})
          var destination = target
          if drag:
            pointAtTile(tile2(target.x.int32, target.y.int32 + 4))
            inputFrame()
            require lineGesture.dragging and lineGesture.targets.len == 2
            for slot in lineGesture.targets:
              if slot.unitId == other: destination = slot.tile
          run.world.damageEntity(soldier, 1000)
          inputFrame(released = {MouseRight})
          require selectedIds == @[other]
          run.flushPlayerCommands()
          let survivor = run.world.units[run.world.unitIndex(other)]
          check survivor.state == UnitMoving
          check survivor.goal == destination
          check survivor.attackMove == attack

    test "ground clicks send the fractional destination through the wire":
      for attack in [false, true]:
        fixture()
        pointAt(screenPosition(vec3(4.23, cameraTarget.y, 0.74), vp))
        if attack: inputFrame({KeyA})
        let ground = pickGroundPoint(window.mousePos.vec2, window.size.vec2,
          vp, cameraTarget.y)
        let expected = groundDestination(
          linePoint(ground.x + mapHalf(), ground.z + mapHalf()), run.world.map.side)
        rightClick()
        require run.submissions.len == 1
        let action = decodeSubmission(run.submissions[0].encodeSubmission())
        check action.kind == (if attack: ActionAttackMove else: ActionMove)
        check action.first == expected.tile.x.int32 and action.second == expected.tile.y.int32
        check action.offset == expected.offset and action.offset != FixedVec2Zero

    test "plain ground click replaces Shift waypoints including small mouse drift":
      for shift in [KeyLeftShift, KeyRightShift]:
        for drift in [vec2(0), vec2(3, 2)]:
          fixture()
          let unit = run.world.units[run.world.unitIndex(soldier)]
          let half = run.world.map.side div 2
          inputFrame({shift})
          for y in [0'i32, 2, -2]:
            pointAtTile(tile2(half + 4, half + y))
            rightClick()
            applySubmittedOrders(true)
          require unit.orderQueue.len == 2
          inputFrame(released = {shift})
          pointAtTile(tile2(half + 1, half + 4))
          inputFrame({MouseRight})
          pointAt(window.mousePos.vec2 + drift)
          let ground = pickGroundPoint(window.mousePos.vec2,
            window.size.vec2, vp, cameraTarget.y)
          let destination = groundTile(ground, mapHalf(), run.world.map.side)
          inputFrame(released = {MouseRight})
          run.flushPlayerCommands()
          applySubmittedOrders(false)
          check unit.orderQueue.len == 0
          check unit.goal == tile2(destination[0], destination[1])
          check unit.state == UnitMoving

    test "plain minimap click replaces the unit's queued route":
      fixture()
      let unit = run.world.units[run.world.unitIndex(soldier)]
      let half = run.world.map.side div 2
      inputFrame({KeyLeftShift})
      for y in [0'i32, 2, -2]:
        pointAtTile(tile2(half + 4, half + y))
        rightClick()
        applySubmittedOrders(true)
      require unit.orderQueue.len == 2
      inputFrame(released = {KeyLeftShift})
      let
        area = attackMinimapArea(currentLayout(window))
        relative = vec2(half.float32 + 1.5'f,
          half.float32 + 4.5'f) / run.world.map.side.float32
      pointAt((area.origin + area.size * relative) * sk.uiScale)
      let destination = attackMinimapTile(currentLayout(window), sk.mousePos,
        run.world.map.side)
      rightClick()
      applySubmittedOrders(false)
      check unit.orderQueue.len == 0
      check unit.goal == destination

    test "right-click keeps the Shift state from its press through release":
      for route in 0 .. 2:
        for append in [false, true]:
          fixture()
          if route == 2:
            selectedIds.add other
          let half = run.world.map.side div 2
          inputFrame({KeyLeftShift})
          for y in [0'i32, 2, -2]:
            pointAtTile(tile2(half + 4, half + y))
            rightClick()
            applySubmittedOrders(true, selectedIds.len)
          for id in selectedIds:
            require run.world.units[run.world.unitIndex(id)].orderQueue.len == 2
          if not append:
            inputFrame(released = {KeyLeftShift})
          pointAtTile(tile2(half + 1, half + 4))
          if route == 1:
            let
              area = attackMinimapArea(currentLayout(window))
              relative = vec2(half.float32 + 1.5'f,
                half.float32 + 4.5'f) / run.world.map.side.float32
            pointAt((area.origin + area.size * relative) * sk.uiScale)
          inputFrame({MouseRight})
          if route == 2:
            pointAtTile(tile2(half + 4, half + 4))
            inputFrame()
            require lineGesture.dragging
          if append:
            inputFrame(released = {KeyLeftShift})
          else:
            inputFrame({KeyLeftShift})
          inputFrame(released = {MouseRight})
          run.flushPlayerCommands()
          applySubmittedOrders(append, selectedIds.len)
          for id in selectedIds:
            let unit = run.world.units[run.world.unitIndex(id)]
            check unit.orderQueue.len == (if append: 3 else: 0)

    test "plain formation drag replaces every selected unit's queued route":
      fixture()
      selectedIds.add other
      let half = run.world.map.side div 2
      inputFrame({KeyLeftShift})
      for y in [0'i32, 2, -2]:
        pointAtTile(tile2(half + 4, half + y))
        rightClick()
        applySubmittedOrders(true, 2)
      for id in selectedIds:
        require run.world.units[run.world.unitIndex(id)].orderQueue.len == 2
      inputFrame(released = {KeyLeftShift})
      pointAtTile(tile2(half, half + 4))
      inputFrame({MouseRight})
      pointAtTile(tile2(half + 4, half + 4))
      inputFrame()
      require lineGesture.dragging
      let destinations = lineGesture.targets
      require destinations.len == 2
      inputFrame(released = {MouseRight})
      run.flushPlayerCommands()
      applySubmittedOrders(false, 2)
      for destination in destinations:
        let unit = run.world.units[run.world.unitIndex(destination.unitId)]
        check unit.orderQueue.len == 0
        check unit.goal == destination.tile
        check unit.goalOffset == destination.offset

    test "short crowded formation drag sends one point to every unit":
      for append in [false, true]:
        fixture()
        let half = run.world.map.side div 2
        for i in 0'i32 ..< 36'i32:
          selectedIds.add run.world.spawnUnit(0, PeonUnit,
            tile2(half - 15 + i mod 6, half - 8 + i div 6))
        if append:
          inputFrame({KeyLeftShift})
        pointAtTile(tile2(half + 1, half))
        inputFrame({MouseRight})
        pointAtTile(target)
        inputFrame()
        require lineGesture.dragging and lineGesture.pointMove
        require lineGesture.targets.len == 1
        let destination = lineGesture.targets[0]
        check destination.tile == target
        inputFrame(released = {MouseRight})
        run.flushPlayerCommands()
        require run.submissions.len == selectedIds.len
        for action in run.submissions:
          check action.kind == ActionMove and action.append == append
          check tile2(action.first, action.second) == destination.tile
          check action.offset == destination.offset

  suite "LvD right-click resource delivery":
    test "town hall accepts either cargo with plain or Shift clicks":
      for wood in [false, true]:
        for append in [false, true]:
          let peon = depotFixture(TownHallBuilding)
          let unit = run.world.units[run.world.unitIndex(peon)]
          if wood: unit.carryWood = 13
          else: unit.carryGold = 17
          if append: inputFrame({KeyLeftShift})
          let before = run.stateHash()
          rightClick()
          require run.submissions.len == 1
          let action = run.submissions[0]
          check action.kind == ActionDeposit
          check action.entityId == peon
          check action.first == FirstBuildingId
          check action.append == append
          check selectedIds == @[peon]
          check run.stateHash() == before
          check targetFlash.kind == HarvestEntityFlash
          check targetFlash.target == FirstBuildingId

    test "lumber mill clicks deposit wood and move workers carrying gold":
      for wood in [false, true]:
        for append in [false, true]:
          let peon = depotFixture(LumberMillBuilding)
          let unit = run.world.units[run.world.unitIndex(peon)]
          if wood: unit.carryWood = 13
          else: unit.carryGold = 17
          if append: inputFrame({KeyLeftShift})
          let before = run.stateHash()
          rightClick()
          require run.submissions.len == 1
          check run.submissions[0].kind == (if wood: ActionDeposit else: ActionMove)
          if wood:
            check run.submissions[0].first == FirstBuildingId
          check run.submissions[0].entityId == peon
          check run.submissions[0].append == append
          check unit.carryWood == (if wood: 13 else: 0)
          check unit.carryGold == (if wood: 0 else: 17)
          check run.stateHash() == before

    test "mixed selections deposit only cargo the clicked depot accepts":
      for kind in [TownHallBuilding, LumberMillBuilding]:
        let woodPeon = depotFixture(kind)
        run.world.units[run.world.unitIndex(woodPeon)].carryWood = 13
        let half = run.world.map.side div 2
        let goldPeon = run.world.spawnUnit(0, PeonUnit, tile2(half-5, half+2))
        let emptyPeon = run.world.spawnUnit(0, PeonUnit, tile2(half-5, half+3))
        run.world.units[run.world.unitIndex(goldPeon)].carryGold = 17
        selectedIds = @[woodPeon, goldPeon, emptyPeon, soldier]
        rightClick()
        let depositors =
          if kind == TownHallBuilding: @[woodPeon, goldPeon] else: @[woodPeon]
        require run.submissions.len == depositors.len
        for index, action in run.submissions:
          check action.kind == ActionDeposit
          check action.entityId == depositors[index]
          check action.first == FirstBuildingId
        check run.world.units[run.world.unitIndex(woodPeon)].carryWood == 13
        check run.world.units[run.world.unitIndex(goldPeon)].carryGold == 17

    test "cancelling a blueprint consumes the click even at a depot":
      let peon = depotFixture(TownHallBuilding)
      run.world.units[run.world.unitIndex(peon)].carryGold = 17
      pendingBuild = FarmBuilding.ord.int32
      rightClick()
      check pendingBuild == -1
      check run.submissions.len == 0

  suite "LvD worker repair input":
    test "one click on a unit, healthy building or empty ground leaves Repair and selects normally":
      for surface in ["unit", "building", "ground"]:
        discard depotFixture(TownHallBuilding)
        run.world.buildings[0].maxHp = run.world.buildings[0].hp
        presentedProjection = vp
        presentedSize = window.size
        inputFrame({KeyR})
        inputFrame(released = {KeyR})
        require repairArmed
        var expected: seq[int32]
        case surface
        of "unit":
          pointAtUnit(other)
          expected = @[other]
        of "building": expected = @[FirstBuildingId]
        else:
          pointAtTile(tile2(target.x, target.y + 7))
          require pickSelectionEntity(vp) == NoEntity
        leftClick()
        check not repairArmed
        check selectedIds == expected
        check run.submissions.len == 0

    test "right-click ground or minimap immediately redirects a worker in single-player":
      for minimap in [false, true]:
        let peon = depotFixture(TownHallBuilding)
        run.networked = false
        run.world.buildings[0].maxHp = 600
        require run.world.applyRepair(0, peon, FirstBuildingId)
        inputFrame({KeyR})
        inputFrame(released = {KeyR})
        require repairArmed
        let half = run.world.map.side div 2
        let destination = tile2(half, half + 4)
        if minimap:
          let area = attackMinimapArea(currentLayout(window))
          let relative = vec2(destination.x.float32 + 0.5, destination.y.float32 + 0.5) /
            run.world.map.side.float32
          pointAt((area.origin + area.size * relative) * sk.uiScale)
        else:
          pointAtTile(destination)
        rightClick()
        let worker = run.world.units[run.world.unitIndex(peon)]
        check not repairArmed
        check selectedIds == @[peon]
        check worker.state == UnitMoving
        check worker.goal == destination

    test "either button repairs a damaged depot even with cargo and respects Shift":
      for primary in [true, false]:
        for append in [false, true]:
          let peon = depotFixture(TownHallBuilding)
          run.world.units[run.world.unitIndex(peon)].carryGold = 17
          run.world.buildings[0].maxHp = 600
          require run.world.performShortcut(0, selectedIds, RepairShortcut)
          if append: inputFrame({KeyLeftShift})
          if primary: leftClick()
          else: rightClick()
          require run.submissions.len == 1
          let order = run.submissions[0]
          check order.kind == ActionRepair
          check order.entityId == peon and order.first == FirstBuildingId
          check order.append == append
          check not repairArmed
          check selectedIds == @[peon]
          check targetFlash.kind == RepairEntityFlash

    test "choosing Repair again cancels targeting":
      let peon = depotFixture(TownHallBuilding)
      for armed in [true, false]:
        inputFrame({KeyR})
        inputFrame(released = {KeyR})
        check repairArmed == armed
      check selectedIds == @[peon]
      check run.submissions.len == 0

    test "a right drag while targeting Repair commits the selected group's line move":
      let peon = depotFixture(TownHallBuilding)
      selectedIds.add other
      require run.world.performShortcut(0, selectedIds, RepairShortcut)
      let half = run.world.map.side div 2
      pointAtTile(tile2(half, half + 4))
      inputFrame({MouseRight})
      pointAtTile(tile2(half + 5, half + 4))
      inputFrame()
      require lineGesture.dragging and lineGesture.targets.len == 2
      inputFrame(released = {MouseRight})
      run.flushPlayerCommands()
      require run.submissions.len == 2
      check not repairArmed
      check selectedIds == @[peon, other]
      for order in run.submissions: check order.kind == ActionMove

  suite "LvD catapult ground targeting":
    test "manual ground aim preserves exact points over friendly bodies":
      fixture()
      run.world.units[run.world.unitIndex(soldier)].kind = CatapultUnit
      selectedIds.add other
      require run.world.armSelectedAttackGround(0, selectedIds)
      inputFrame()
      pointAtUnit(other)
      let
        (origin, direction) = mouseRay(window.mousePos.vec2, window.size.vec2, vp)
        ground = pickSurfacePoint(origin, direction).position
        expected = groundDestination(
          linePoint(ground.x + mapHalf(), ground.z + mapHalf()),
          run.world.map.side)
        before = run.stateHash()
      leftClick()
      require run.submissions.len == 1
      let action = decodeSubmission(run.submissions[0].encodeSubmission())
      check action.kind == ActionAttackGround
      check action.entityId == soldier
      check action.first == expected.tile.x.int32
      check action.second == expected.tile.y.int32
      check action.offset == expected.offset
      check selectedIds == @[soldier, other]
      check run.stateHash() == before
      check not attackGroundArmed
      check not selectionStarted and not lineGesture.active

    test "attack ground centers its locked point under the cursor on slopes and water":
      for onWater in [false, true]:
        fixture()
        run.world.units[run.world.unitIndex(soldier)].kind = CatapultUnit
        let
          ground = QuadLayer(originX: GridTiles div 2 + 2, originZ: GridTiles div 2,
            width: 1, depth: 1, tiles: @[Tile(flags: TileExists,
              tops: (if onWater: [-12'i16, -12, -12, -12] else: [8'i16, 16, 8, 16]))])
          water = QuadLayer(originX: ground.originX, originZ: ground.originZ, water: true,
            width: 1, depth: 1, tiles: @[Tile(flags: TileExists, tops: [-4'i16, -4, -4, -4])])
          aim = vec3(2.78'f, (if onWater: -0.5'f else: 1.78'f), 0.31'f)
        run.world.map.terrain = if onWater: @[ground, water] else: @[ground]
        installImmutableLayers(run.world.map.terrain)
        require run.world.armSelectedAttackGround(0, selectedIds)
        inputFrame()
        pointAt(screenPosition(aim, vp))
        let pixel = window.mousePos.vec2
        if onWater: rightClick() else: leftClick()
        require run.submissions.len == 1
        let action = decodeSubmission(run.submissions[0].encodeSubmission())
        require action.kind == ActionAttackGround and run.world.applyReplayAction(action)
        let
          locked = run.world.units[run.world.unitIndex(soldier)].groundAttackPoint
          marker = movementMarkerPoint(locked, includeWater = true)
        check length(marker - aim) < 0.07'f
        check length(screenPosition(marker, vp) - pixel) < 0.1'f

    test "Shift right targeting queues a point without drawing a formation":
      fixture()
      run.world.units[run.world.unitIndex(soldier)].kind = CatapultUnit
      selectedIds.add other
      require run.world.armSelectedAttackGround(0, selectedIds)
      inputFrame({KeyLeftShift})
      pointAtTile(target)
      inputFrame({MouseRight})
      pointAtTile(tile2(target.x.int32, target.y.int32 + 3))
      inputFrame()
      check not lineGesture.active
      inputFrame(released = {MouseRight})
      run.flushPlayerCommands()
      require run.submissions.len == 1
      check run.submissions[0].kind == ActionAttackGround
      check run.submissions[0].entityId == soldier
      check run.submissions[0].append
      check not attackGroundArmed

    test "minimap aiming orders the selected point without moving the camera":
      fixture()
      run.world.units[run.world.unitIndex(soldier)].kind = CatapultUnit
      require run.world.armSelectedAttackGround(0, selectedIds)
      inputFrame()
      let
        area = attackMinimapArea(currentLayout(window))
        relative = vec2(target.x.float32 + 0.5'f,
          target.y.float32 + 0.5'f) / run.world.map.side.float32
      pointAt((area.origin + area.size * relative) * sk.uiScale)
      let
        mini = attackMinimapTile(currentLayout(window), sk.mousePos,
          run.world.map.side)
        beforeCamera = cameraTarget
      require mini != NoTile
      leftClick()
      require run.submissions.len == 1
      check run.submissions[0].kind == ActionAttackGround
      check run.submissions[0].first == mini.x.int32
      check run.submissions[0].second == mini.y.int32
      check not minimapPanning
      check cameraTarget == beforeCamera

    test "selection changes Escape Stop and menus cancel ground targeting":
      for cancel in 0 .. 3:
        fixture()
        run.world.units[run.world.unitIndex(soldier)].kind = CatapultUnit
        require run.world.armSelectedAttackGround(0, selectedIds)
        inputFrame()
        require attackGroundArmed
        case cancel
        of 0:
          selectedIds = @[other]
          inputFrame()
        of 1: inputFrame({KeyEscape})
        of 2: inputFrame({KeyS})
        else: cancelGameplayGestures()
        check not attackGroundArmed
        if cancel == 1: check matchMenu == HiddenMatchMenu

  suite "LvD production attack input contract":
    test "workers accept A ground and contextual enemy attack orders":
      fixture()
      let half = run.world.map.side div 2
      let worker = run.world.spawnUnit(0, PeonUnit, tile2(half-6, half))
      selectedIds = @[worker]
      primaryId = worker
      inputFrame({KeyA})
      require attackMoveArmed
      inputFrame(released = {KeyA})
      rightClick()
      require run.submissions.len == 1
      check run.submissions[0].entityId == worker
      check run.submissions[0].kind == ActionAttackMove
      applySubmittedOrders(false)
      check run.world.units[run.world.unitIndex(worker)].attackMove
      let enemy = run.world.units[run.world.unitIndex(other)]
      enemy.owner = 1
      for stamp in run.world.visibleStamp[0].mitems:
        stamp = run.world.visionGeneration[0]
      pointAtUnit(other)
      rightClick()
      require run.submissions.len == 1
      check run.submissions[0].entityId == worker
      check run.submissions[0].kind == ActionAttack
      check run.submissions[0].first == other
      applySubmittedOrders(false)
      check run.world.units[run.world.unitIndex(worker)].targetId == other

    test "tap A then right ground attacks once; following right click moves":
      fixture()
      require run.world.hasSelectedMilitary(0, selectedIds)
      require AttackMoveInput.matches(KeyA)
      inputFrame({KeyA})
      require attackMoveArmed
      inputFrame(released = {KeyA})
      require attackMoveArmed
      for i in 0 .. 100: inputFrame()
      check attackMoveArmed
      rightClick()
      require run.submissions.len == 1
      check run.submissions[0].kind == ActionAttackMove
      check not attackMoveArmed
      rightClick()
      require run.submissions.len == 2
      check run.submissions[1].kind == ActionMove

    test "held A repeats Shift orders; release after consumption never re-arms":
      fixture()
      inputFrame({KeyA})
      rightClick()
      check attackMoveArmed
      inputFrame({KeyLeftShift})
      rightClick()
      require run.submissions.len == 2
      for action in run.submissions: check action.kind == ActionAttackMove
      check not run.submissions[0].append
      check run.submissions[1].append
      inputFrame(released = {KeyA, KeyLeftShift})
      check not attackMoveArmed
      rightClick()
      require run.submissions.len == 3
      check run.submissions[2].kind == ActionMove

    test "tapped A left ground orders on press once and preserves selection":
      fixture()
      inputFrame({KeyA})
      inputFrame(released = {KeyA})
      let before = run.stateHash()
      inputFrame({MouseLeft})
      run.flushPlayerCommands()
      require run.submissions.len == 1
      check run.submissions[0].kind == ActionAttackMove
      check run.submissions[0].entityId == soldier
      check selectedIds == @[soldier]
      check primaryId == soldier
      check not attackMoveArmed
      check not selectionStarted
      check not lineGesture.active
      check run.stateHash() == before
      inputFrame(released = {MouseLeft})
      run.flushPlayerCommands()
      check run.submissions.len == 1
      check selectedIds == @[soldier]
      pointAtUnit(other)
      leftClick()
      check selectedIds == @[other]
      check run.submissions.len == 1

    test "held A left drag and double click never start selection or a line":
      fixture()
      inputFrame({KeyA})
      inputFrame({MouseLeft})
      run.flushPlayerCommands()
      require run.submissions.len == 1
      check attackMoveArmed
      pointAtUnit(other)
      for i in 0 .. 2:
        inputFrame()
        check not selectionStarted
        check not lineGesture.active
      inputFrame(released = {MouseLeft})
      run.flushPlayerCommands()
      check run.submissions.len == 1
      check selectedIds == @[soldier]
      pointAtTile(target)
      inputFrame({MouseLeft, DoubleClick, KeyLeftShift})
      inputFrame(released = {MouseLeft, DoubleClick})
      run.flushPlayerCommands()
      require run.submissions.len == 2
      for action in run.submissions:
        check action.kind == ActionAttackMove
        check action.entityId == soldier
      check not run.submissions[0].append
      check run.submissions[1].append
      check selectedIds == @[soldier]
      inputFrame(released = {KeyA, KeyLeftShift})
      check not attackMoveArmed
      rightClick()
      require run.submissions.len == 3
      check run.submissions[2].kind == ActionMove

    test "armed left target attacks enemies without selecting friendlies":
      for owner in [0'i32, 1'i32]:
        fixture()
        let unit = run.world.units[run.world.unitIndex(other)]
        unit.owner = owner
        for stamp in run.world.visibleStamp[0].mitems:
          stamp = run.world.visionGeneration[0]
        inputFrame({KeyA})
        inputFrame(released = {KeyA})
        pointAtUnit(other)
        require pickEntity(vp) == other
        let before = run.stateHash()
        leftClick()
        check selectedIds == @[soldier]
        check primaryId == soldier
        check run.stateHash() == before
        if owner == 1:
          require run.submissions.len == 1
          check run.submissions[0].kind == ActionAttack
          check run.submissions[0].entityId == soldier
          check run.submissions[0].first == other
          check not attackMoveArmed
        else:
          check run.submissions.len == 0
          check attackMoveArmed

    test "armed minimap left click orders without panning or dragging":
      fixture()
      inputFrame({KeyA})
      inputFrame(released = {KeyA})
      let
        area = attackMinimapArea(currentLayout(window))
        relative = vec2(target.x.float32 + 0.5'f,
          target.y.float32 + 0.5'f) / run.world.map.side.float32
      pointAt((area.origin + area.size * relative) * sk.uiScale)
      let mini = attackMinimapTile(currentLayout(window), sk.mousePos,
        run.world.map.side)
      require mini != NoTile
      require run.world.terrainOpen(mini.x.int32, mini.y.int32)
      let beforeCamera = cameraTarget
      inputFrame({MouseLeft})
      run.flushPlayerCommands()
      require run.submissions.len == 1
      check run.submissions[0].kind == ActionAttackMove
      check run.submissions[0].first == mini.x.int32
      check run.submissions[0].second == mini.y.int32
      check not minimapPanning
      check cameraTarget == beforeCamera
      pointAt((area.origin + area.size * 0.75'f) * sk.uiScale)
      inputFrame()
      inputFrame(released = {MouseLeft})
      run.flushPlayerCommands()
      check run.submissions.len == 1
      check selectedIds == @[soldier]
      check not minimapPanning
      check cameraTarget == beforeCamera

    test "unarmed left click double click box and minimap keep normal behavior":
      fixture()
      pointAtUnit(other)
      leftClick()
      check selectedIds == @[other]
      inputFrame({MouseLeft, DoubleClick})
      inputFrame(released = {MouseLeft, DoubleClick})
      check selectedIds.len == 2
      check primaryId == other
      selectEntity(other)
      pointAt(vec2(450, 250))
      inputFrame({MouseLeft})
      pointAt(vec2(850, 650))
      inputFrame()
      inputFrame(released = {MouseLeft})
      check selectedIds.len == 2
      let area = attackMinimapArea(currentLayout(window))
      pointAt((area.origin + area.size * 0.75'f) * sk.uiScale)
      let beforeCamera = cameraTarget
      inputFrame({MouseLeft})
      check minimapPanning
      check cameraTarget != beforeCamera
      inputFrame(released = {MouseLeft})
      check not attackMoveArmed
      run.flushPlayerCommands()
      check run.submissions.len == 0

    test "selection changes cancel held A until release and a fresh press":
      for change in 0 .. 6:
        fixture()
        inputFrame({KeyA})
        require attackMoveArmed
        case change
        of 0:
          selectEntity(other)
        of 1:
          clearSelection()
        of 2:
          selectAllUnits()
        of 3:
          selectBox(@[other], false)
        of 4:
          run.world.units[run.world.unitIndex(soldier)].state = UnitDying
          pruneSelection()
        of 5:
          inputFrame({KeyLeftControl, KeyA})
          inputFrame(released = {KeyLeftControl})
        else:
          selectedIds = @[other]
          primaryId = other
        inputFrame()
        check not attackMoveArmed
        inputFrame({KeyA})
        check not attackMoveArmed
        inputFrame(released = {KeyA})
        check not attackMoveArmed
        if selectedIds.len == 0:
          selectEntity(other)
        inputFrame({KeyA})
        check attackMoveArmed

    test "empty A cannot arm a unit selected while the key is still held":
      fixture()
      clearSelection()
      inputFrame({KeyA})
      check not attackMoveArmed
      pointAtUnit(other)
      leftClick()
      check selectedIds == @[other]
      check not attackMoveArmed
      inputFrame({KeyA})
      check not attackMoveArmed
      inputFrame(released = {KeyA})
      check not attackMoveArmed
      inputFrame({KeyA})
      check attackMoveArmed
      check run.submissions.len == 0

    test "A can arm a rally producer but not a farm or enemy unit":
      discard depotFixture(TownHallBuilding)
      selectEntity(FirstBuildingId)
      inputFrame({KeyA})
      check attackMoveArmed
      discard depotFixture(FarmBuilding)
      selectEntity(FirstBuildingId)
      inputFrame({KeyA})
      check not attackMoveArmed
      fixture()
      run.world.units[run.world.unitIndex(other)].owner = 1
      selectEntity(other)
      inputFrame({KeyA})
      check not attackMoveArmed

  suite "LvD selection event positions":
    test "networked selection is ready for the next key without a server tick":
      for gesture in ["click", "double-click", "drag"]:
        fixture()
        network = NetworkMatch(game: run, client: RoomClient())
        transport.playing = false
        presentedProjection = vp
        presentedSize = window.size
        let tick = run.world.tick
        if gesture == "drag": pointAt(vec2(450, 250))
        else: pointAtUnit(other)
        window.state.buttonDown.incl MouseLeft
        window.onButtonPress(MouseLeft)
        when not defined(linux) or defined(emscripten):
          if gesture == "double-click": window.onButtonPress(DoubleClick)
        if gesture == "drag": pointAt(vec2(850, 650))
        window.state.buttonDown.excl MouseLeft
        window.onButtonRelease(MouseLeft)
        when defined(linux) and not defined(emscripten):
          if gesture == "double-click": window.onButtonPress(DoubleClick)
        else:
          check other in selectedIds
        window.state.buttonDown.incl KeyA
        window.onButtonPress(KeyA)
        check selectedIds.len == (if gesture == "click": 1 else: 2)
        check other in selectedIds
        check attackMoveArmed
        check run.world.tick == tick
        check run.submissions.len == 0
        check network.client.outgoing.len == 0
        window.state.perFrame = PerFrame(buttonPressed: {MouseLeft},
          buttonReleased: {MouseLeft})
        processInputFrame()
        check not attackLeftStarted
        check run.submissions.len == 0

    test "a click picks the unit at the press even if the cursor moves before the frame":
      fixture()
      pointAtUnit(other)
      window.state.buttonDown.incl MouseLeft
      window.onButtonPress(MouseLeft)
      window.state.buttonDown.excl MouseLeft
      window.onButtonRelease(MouseLeft)
      let minimap = attackMinimapArea(currentLayout(window))
      pointAt((minimap.origin + minimap.size * 0.5'f) * sk.uiScale)
      window.state.perFrame = PerFrame(buttonPressed: {MouseLeft},
        buttonReleased: {MouseLeft})
      processInputFrame()
      check selectedIds == @[other]
      check not minimapPanning

    test "a drag completed between frames uses both event positions":
      fixture()
      let start = vec2(450, 250)
      pointAt(start)
      window.state.buttonDown.incl MouseLeft
      window.onButtonPress(MouseLeft)
      pointAt(vec2(850, 650))
      window.state.buttonDown.excl MouseLeft
      window.onButtonRelease(MouseLeft)
      pointAt(start)
      window.state.perFrame = PerFrame(buttonPressed: {MouseLeft},
        buttonReleased: {MouseLeft})
      processInputFrame()
      check selectedIds.len == 2
      check soldier in selectedIds
      check other in selectedIds

    test "short narrow or shallow empty drags fall back to nearby click selection":
      for (width, height, elapsed, fallback) in [
          (125, 125, 70, true),
          (99, 125, 150, true),
          (125, -99, 150, true),
          (100, 100, 100, false),
          (125, 125, 150, false)]:
        fixture()
        pointNearUnit(other, vec2(1.8, 0))
        require pickEntity(vp) == NoEntity
        require pickSelectionEntity(vp) == other
        let start = window.mousePos.vec2
        inputFrame({MouseLeft})
        pointAt(start + vec2(width.float32, height.float32))
        selectionPressTime = getMonoTime() - initDuration(milliseconds = elapsed)
        inputFrame(released = {MouseLeft})
        if fallback:
          check selectedIds == @[other]
        else:
          check selectedIds.len == 0

    test "a double click uses the event position for matching units":
      fixture()
      pointAtUnit(other)
      leftClick()
      window.state.buttonDown.incl MouseLeft
      window.onButtonPress(MouseLeft)
      window.onButtonPress(DoubleClick)
      window.state.buttonDown.excl MouseLeft
      window.onButtonRelease(MouseLeft)
      pointAtTile(target)
      window.state.perFrame = PerFrame(buttonPressed: {MouseLeft, DoubleClick},
        buttonReleased: {MouseLeft, DoubleClick})
      processInputFrame()
      check selectedIds.len == 2
      check primaryId == other

  suite "LvD nearby selection":
    test "double click expands the clicked type only within the presented view":
      fixture()
      let
        half = run.world.map.side div 2
        distant = run.world.spawnUnit(0, SoldierUnit, tile2(half + 32, half))
        distantCentre = renderPoint(run.world.units[run.world.unitIndex(distant)]) +
          vec3(0, UnitHeights[SoldierUnit] * 0.5'f, 0)
        clickedCentre = renderPoint(run.world.units[run.world.unitIndex(other)]) +
          vec3(0, UnitHeights[SoldierUnit] * 0.5'f, 0)
        zoomedOut = perspective(45'f32, 1.6, 0.1, 1000) *
          lookAt(vec3(0, 55, 45), vec3(0), vec3(0, 1, 0))
      require screenPosition(distantCentre, vp).x > window.size.x.float32
      require insideBox(screenPosition(distantCentre, zoomedOut), vec2(0), window.size.vec2)
      presentedSize = window.size
      for projection in [vp, zoomedOut]:
        presentedProjection = projection
        pointAt(screenPosition(clickedCentre, projection))
        leftClick()
        inputFrame({MouseLeft, DoubleClick})
        inputFrame(released = {MouseLeft, DoubleClick})
        if projection == vp:
          check selectedIds == @[other, soldier]
        else:
          check selectedIds == @[other, soldier, distant]
        check primaryId == other

    test "nearby ground single and double clicks use the same unit":
      fixture()
      pointNearUnit(soldier, vec2(1.8, 0))
      require pickEntity(vp) == NoEntity
      require pickSelectionEntity(vp) == soldier
      selectedIds = @[other]
      primaryId = other
      leftClick()
      check selectedIds == @[soldier]
      inputFrame({MouseLeft, DoubleClick})
      inputFrame(released = {MouseLeft, DoubleClick})
      check selectedIds == @[soldier, other]
      check primaryId == soldier
      check run.submissions.len == 0

    test "Ctrl+click selects the clicked type in one click":
      fixture()
      let
        half = run.world.map.side div 2
        archer = run.world.spawnUnit(0, ArcherUnit, tile2(half - 6, half + 4))
        enemy = run.world.spawnUnit(1, SoldierUnit, tile2(half - 6, half - 4))
      discard run.world.spawnUnit(0, SoldierUnit, tile2(half - 32, half))
      pointAtUnit(soldier)
      selectedIds = @[archer]
      primaryId = archer
      inputFrame({KeyLeftControl})
      leftClick()
      check selectedIds == @[soldier, other]
      check primaryId == soldier
      check enemy notin selectedIds
      # Ctrl+Shift unions like a Shift double click.
      selectedIds = @[archer]
      primaryId = archer
      inputFrame({KeyLeftShift})
      leftClick()
      check selectedIds == @[archer, soldier, other]
      check primaryId == soldier
      # Without Ctrl the next click is an ordinary single selection.
      inputFrame(released = {KeyLeftControl, KeyLeftShift})
      leftClick()
      check selectedIds == @[soldier]
      check run.submissions.len == 0

    test "nearest eligible unit wins and ground beyond two tiles clears selection":
      fixture()
      pointNearUnit(soldier, vec2(1.4, 1.4))
      require pickEntity(vp) == NoEntity
      check pickSelectionEntity(vp) == other
      leftClick()
      check selectedIds == @[other]
      run.world.units[run.world.unitIndex(other)].state = UnitDying
      pointNearUnit(soldier, vec2(1.95, 0))
      require pickEntity(vp) == NoEntity
      check pickSelectionEntity(vp) == soldier
      pointNearUnit(soldier, vec2(2.1, 0))
      require pickEntity(vp) == NoEntity
      check pickSelectionEntity(vp) == NoEntity
      leftClick()
      check selectedIds.len == 0
      check primaryId == NoEntity

    test "nearby picking ignores dead hidden and mining units":
      fixture()
      run.world.units[run.world.unitIndex(other)].state = UnitDying
      pointNearUnit(soldier, vec2(1.8, 0))
      let unit = run.world.units[run.world.unitIndex(soldier)]
      for state in [UnitDying, UnitInMine]:
        unit.state = state
        check pickSelectionEntity(vp) == NoEntity
      unit.state = UnitIdle
      unit.hp = 0
      check pickSelectionEntity(vp) == NoEntity
      unit.hp = 100
      unit.owner = 1
      viewMode = 1
      for stamp in run.world.visibleStamp[0].mitems: stamp = 0
      require not shownUnit(unit)
      check pickSelectionEntity(vp) == NoEntity
      viewMode = 0
      check pickSelectionEntity(vp) == soldier

    test "two tile selection reach stays constant at different camera distances":
      fixture()
      run.world.units[run.world.unitIndex(other)].state = UnitDying
      let position = renderPoint(run.world.units[run.world.unitIndex(soldier)])
      for height in [12'f, 22'f, 34'f]:
        let zoom = perspective(45'f, 1.6'f, 0.1'f, 1000'f) *
          lookAt(vec3(0, height, height * 18 / 22), vec3(0), vec3(0, 1, 0))
        for distance in [1.9'f, 2.1'f]:
          pointAt(screenPosition(vec3(position.x + distance, cameraTarget.y,
            position.z), zoom))
          require pickEntity(zoom) == NoEntity
          check pickSelectionEntity(zoom) ==
            (if distance < 2: soldier else: NoEntity)

    test "near a large building edge selects and expands its type":
      fixture()
      run.world.units.setLen(0)
      selectedIds.setLen(0)
      primaryId = NoEntity
      let half = run.world.map.side div 2
      for i in 0 .. 1:
        run.world.buildings.add Building(id: FirstBuildingId + i.int32,
          owner: 0, kind: TownHallBuilding, hp: 100,
          state: BuildingComplete,
          footprint: BuildingTable[TownHallBuilding].footprint,
          origin: tile2(half - 5 + i.int32 * 9, half - 2))
      run.world.buildingSlot.setLen(run.world.map.mines.len + 2)
      for i in 0 .. 1:
        run.world.buildingSlot[run.world.map.mines.len + i] = i.int32
      let
        building = run.world.buildings[0]
        edge = building.origin.x.float32 + building.footprint.width.float32 - mapHalf()
        point = vec3(edge + 1.8'f, cameraTarget.y, buildingCentre(building).z)
      pointAt(screenPosition(point, vp))
      require pickEntity(vp) == NoEntity
      check pickSelectionEntity(vp) == FirstBuildingId
      leftClick()
      check selectedIds == @[FirstBuildingId]
      inputFrame({MouseLeft, DoubleClick})
      inputFrame(released = {MouseLeft, DoubleClick})
      check selectedIds == @[FirstBuildingId, FirstBuildingId + 1]
      check run.submissions.len == 0
      run.world.buildings[0].state = BuildingDying
      check pickSelectionEntity(vp) == NoEntity
      run.world.buildings[0].state = BuildingComplete
      run.world.buildings[0].hp = 0
      check pickSelectionEntity(vp) == NoEntity
      run.world.buildings[0].hp = 100
      run.world.buildings[0].owner = 1
      viewMode = 1
      for stamp in run.world.visibleStamp[0].mitems: stamp = 0
      require not shownBuilding(run.world.buildings[0])
      check pickSelectionEntity(vp) == NoEntity

  suite "LvD production blueprint selection":
    test "an own blueprint accepts training and rally orders and stays selected at foundation":
      let w = trafficFixture(0, "open", withMine = false).world
      fixture(w)
      let
        half = w.map.side div 2
        worker = w.spawnUnit(0, PeonUnit, tile2(half - 8, half))
        site = tile2(half + 4, half - 1)
        cost = BuildingTable[BarracksBuilding]
        savedShortcuts = currentShortcuts
      currentShortcuts = DefaultShortcuts
      defer: currentShortcuts = savedShortcuts
      w.players[0].gold = 0
      w.players[0].wood = 0
      require w.applyBuild(0, worker, BarracksBuilding.ord, site.x, site.y, append = true)
      let plans = w.plannedBuildMarkers(0)
      require plans.len == 1
      let id = plans[0].buildId
      require id.isPlayerBuildingId and not w.hasBuilding(id)
      pointAtTile(tile2(site.x + 1, site.y + 1))
      check pickEntity(vp) == NoEntity
      check pickSelectionEntity(vp) == id
      leftClick()
      require selectedIds == @[id] and primaryId == id
      check run.submissions.len == 0

      inputFrame({KeyH})
      inputFrame(released = {KeyH})
      run.flushPlayerCommands()
      require run.submissions.len == 1
      let action = run.submissions[0]
      require action.kind == ActionTrain and action.entityId == id and action.append
      require w.applyReplayAction(action)
      check w.ghostProducer(id).queueLength == 1
      check w.players[0].gold == 0 and w.players[0].wood == 0

      let destination = tile2(half, half + 4)
      pointAtTile(destination)
      rightClick()
      require run.submissions.len == 2
      let rally = run.submissions[1]
      require rally.kind == ActionSetRally and rally.entityId == id
      check tile2(rally.first, rally.second) == destination
      require w.applyReplayAction(rally)
      var trails: OrderTrailCache
      let ghostTrails = trails.selectedOrderTrails(w, selectedIds, 0)
      require ghostTrails.len == 1 and ghostTrails[0].kind == RallyTrail
      check ghostTrails[0].points[^1] == fixedVec2(
        fixed(destination.x.int32) + FixedHalf,
        fixed(destination.y.int32) + FixedHalf)

      w.players[0].gold = cost.gold
      w.players[0].wood = cost.wood
      require w.awaitFoundation(0, BarracksBuilding, site.x, site.y) == id
      inputFrame()
      check selectedIds == @[id] and primaryId == id
      check w.buildings[w.buildingIndex(id)].queueLength == 1
      check w.productionSite(id).rally == destination
      let foundationTrails = trails.selectedOrderTrails(w, selectedIds, 0)
      require foundationTrails.len == 1 and foundationTrails[0].kind == RallyTrail
      check foundationTrails[0].points[^1] == ghostTrails[0].points[^1]

    test "Shift and a research key queue unpaid work on the selected blueprint":
      let w = trafficFixture(0, "open", withMine = false).world
      fixture(w)
      let
        half = w.map.side div 2
        worker = w.spawnUnit(0, PeonUnit, tile2(half - 8, half))
        savedShortcuts = currentShortcuts
      defer: currentShortcuts = savedShortcuts
      currentShortcuts = DefaultShortcuts
      currentShortcuts[ResearchEdgesShortcut] = "X"
      discard w.addFixtureBuilding(0, BarracksBuilding, half - 8, half - 8)
      w.players[0].gold = 0
      w.players[0].wood = 0
      let id = w.nextBuildingId
      require w.applyBuild(0, worker, BlacksmithBuilding.ord.int32,
        half + 4, half - 1, append = true)
      require w.ghostProducer(id).id == id
      primaryId = id
      selectedIds = @[id]
      inputFrame({KeyLeftShift, KeyX})
      inputFrame(released = {KeyLeftShift, KeyX})
      run.flushPlayerCommands()
      require run.submissions.len == 1
      let command = run.submissions[0]
      check command.kind == ActionResearch and command.append
      check command.first == TemperedEdges.ord.int32 and command.entityId == id

    test "selection drops a cancelled blueprint and ignores a foreign one":
      for owner in 0'i32 .. 1'i32:
        let w = trafficFixture(0, "open", withMine = false).world
        fixture(w)
        let
          half = w.map.side div 2
          workerId = w.spawnUnit(owner, PeonUnit, tile2(half - 8, half))
          worker = w.units[w.unitIndex(workerId)]
          site = tile2(half + 4, half - 1)
        require w.applyBuild(owner, workerId, BarracksBuilding.ord, site.x, site.y,
          append = true)
        var plan: UnitOrder
        for order in worker.plannedBuilds:
          plan = order
        require plan.buildId.isPlayerBuildingId
        pointAtTile(tile2(site.x + 1, site.y + 1))
        leftClick()
        if owner == 0:
          require selectedIds == @[plan.buildId]
          inputFrame({KeyS})
          inputFrame(released = {KeyS})
          run.flushPlayerCommands()
          require run.submissions.len == 1
          let action = run.submissions[0]
          require action.kind == ActionCancel and action.entityId == plan.buildId
          require w.applyReplayAction(action)
          inputFrame()
        check selectedIds.len == 0 and primaryId == NoEntity
        check pickSelectionEntity(vp) == NoEntity

  suite "LvD multiple building selection":
    test "fast drag tightly enclosing a foundation selects the building":
      fixture()
      run.world.units.setLen(0)
      selectedIds.setLen(0)
      primaryId = NoEntity
      let half = run.world.map.side div 2
      run.world.buildings.add Building(id: FirstBuildingId, owner: 0,
        kind: FarmBuilding, hp: 100, state: BuildingUnderConstruction,
        buildTicks: 100, buildTotal: 100,
        footprint: BuildingTable[FarmBuilding].footprint,
        origin: tile2(half - 1, half - 1))
      run.world.buildingSlot.setLen(run.world.map.mines.len + 1)
      run.world.buildingSlot[^1] = 0
      let
        structure = run.world.buildings[0]
        centre = buildingCentre(structure)
        size = vec3(1.675, 0.085, 1.675)
      buildingArt.constructionSizes[FarmBuilding][FoundationStage] = size
      var low = vec2(float32.high)
      var high = vec2(float32.low)
      for x in [-size.x / 2, size.x / 2]:
        for y in [0'f32, size.y]:
          for z in [-size.z / 2, size.z / 2]:
            let corner = screenPosition(centre + vec3(x, y, z), vp)
            low = min(low, corner)
            high = max(high, corner)
      pointAt(low - vec2(2))
      window.state.buttonDown.incl MouseLeft
      window.onButtonPress(MouseLeft)
      pointAt(high + vec2(2))
      window.state.buttonDown.excl MouseLeft
      window.onButtonRelease(MouseLeft)
      pointAt(low)
      window.state.perFrame = PerFrame(buttonPressed: {MouseLeft},
        buttonReleased: {MouseLeft})
      processInputFrame()
      check selectedIds == @[FirstBuildingId]

    test "box and on-screen owned building double click retain group through release":
      fixture()
      run.world.units.setLen(0)
      let half = run.world.map.side div 2
      for i in 0 .. 3:
        run.world.buildings.add Building(id: FirstBuildingId + i.int32,
          owner: (if i == 2: 1'i32 else: 0'i32), kind: BarracksBuilding,
          hp: 100, state: BuildingComplete, footprint: BuildingTable[BarracksBuilding].footprint,
          origin: tile2(half + (if i == 3: 35 else: i * 4 - 4), half))
      run.world.buildingSlot.setLen(run.world.map.mines.len + 4)
      for i in 0 .. 3: run.world.buildingSlot[run.world.map.mines.len + i] = i.int32
      selectedIds.setLen(0)
      primaryId = NoEntity
      viewMode = 0
      pointAt(vec2(250, 200))
      inputFrame({MouseLeft})
      pointAt(vec2(1100, 700))
      inputFrame(released = {MouseLeft})
      check selectedIds == @[FirstBuildingId, FirstBuildingId + 1]
      pointAt(screenPosition(buildingCentre(run.world.buildings[0]) + vec3(0, 1.4, 0), vp))
      inputFrame({MouseLeft, DoubleClick})
      inputFrame(released = {MouseLeft, DoubleClick})
      check selectedIds == @[FirstBuildingId, FirstBuildingId + 1]
      # Shift click toggles one building without collapsing the other.
      pointAt(screenPosition(buildingCentre(run.world.buildings[1]) + vec3(0, 1.4, 0), vp))
      inputFrame({KeyLeftShift, MouseLeft})
      inputFrame(released = {MouseLeft, KeyLeftShift})
      check selectedIds == @[FirstBuildingId]
      inputFrame({KeyLeftShift, MouseLeft})
      inputFrame(released = {MouseLeft, KeyLeftShift})
      check selectedIds == @[FirstBuildingId, FirstBuildingId + 1]
      pointAtTile(tile2(half - 7, half - 5))
      let before = run.stateHash()
      rightClick()
      require run.submissions.len == 2
      for i, action in run.submissions:
        check action.kind == ActionSetRally
        check action.entityId == selectedIds[i]
      check run.stateHash() == before
      let worker = run.world.spawnUnit(0, PeonUnit, tile2(half-8, half))
      selectedIds.add worker
      require issueSelectedMove(0, half-7, half-5)
      run.flushPlayerCommands()
      check run.submissions.len == 5

main()
