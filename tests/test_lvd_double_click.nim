## Exercise actual graphics routines using Windy's real multi-click detector.
import std/[unittest, macros, importutils]
import windy/internal
include ../games/light_vs_dark/graphics
privateAccess(Window)

macro graphicsRoutine(name: static[string]): untyped =
  let source = parseStmt(staticRead("../games/light_vs_dark/graphics.nim"))
  for node in source:
    if node.kind == nnkProcDef and node[0].repr == "runGraphics*":
      for child in node[^1]:
        if child.kind == nnkProcDef and child[0].repr == name:
          if name == "applyPresentedSelection":
            # The fixture's hidden window receives synthetic button events.
            child.params[1][^1] = newLit(true)
          return child
        if child.kind == nnkAsgn and child[1].kind == nnkLambda and
            child[0].repr == "window." & name:
          return child
  error("Missing production routine: " & name)

# These are the same templates used by Windy's native and browser backends.
proc handleButtonPress(window: Window, button: Button) =
  handleButtonPressTemplate()
proc handleButtonRelease(window: Window, button: Button) =
  handleButtonReleaseTemplate()

suite "LvD double-left-click selection":
  test "double-click selects eligible matching units in the presented view":
    window = newWindow("LvD double click", ivec2(1600, 1000), visible = false)
    defer:
      window.close()
      window = nil
      run = nil
      clearPlayerCommands()
    sk = Silky(uiScale: gameUiScale(window))
    options.playerSlot = 1
    viewMode = 0
    run = Game(world: newWorld(generateMap(DefaultSeed), TickRate * 60))
    let world = run.world
    let clicked = world.spawnUnit(0, SoldierUnit, tile2(30, 30))
    let nearby = world.spawnUnit(0, SoldierUnit, tile2(33, 30))
    let remote = world.spawnUnit(0, SoldierUnit, tile2(5, 5))
    let enemy = world.spawnUnit(1, SoldierUnit, tile2(27, 30))
    let other = world.spawnUnit(0, ArcherUnit, tile2(30, 33))
    let dying = world.spawnUnit(0, SoldierUnit, tile2(30, 27))
    let dead = world.spawnUnit(0, SoldierUnit, tile2(31, 27))
    let mined = world.spawnUnit(0, SoldierUnit, tile2(32, 27))
    world.units[world.unitIndex(dying)].state = UnitDying
    world.units[world.unitIndex(dead)].hp = 0
    world.units[world.unitIndex(mined)].state = UnitInMine
    let hooks = GraphicsHooks()
    let cameraPitch = RtsCameraPitch
    var
      matchMenu = HiddenMatchMenu
      preferences: Preferences
      actionCam = initActionCam(subjectMode = true)
      buildingArt: BuildingArt
      scene: CharacterScene
      network: NetworkMatch
      presentedProjection: Mat4
      presentedSize = window.size
    when defined(windows):
      proc selectionEventPoint(current: Window, button: Button): Vec2 =
        # These button events have no corresponding native Windows message.
        current.mousePos.vec2
    graphicsRoutine("playerMode")
    graphicsRoutine("selectionTarget")
    graphicsRoutine("selectEntity")
    graphicsRoutine("clearSelection")
    graphicsRoutine("screenPosition")
    graphicsRoutine("pickEntity")
    graphicsRoutine("pickSelectionEntity")
    graphicsRoutine("insideBox")
    graphicsRoutine("boxedUnits")
    graphicsRoutine("selectBox")
    graphicsRoutine("updateWorldSelection")
    graphicsRoutine("applyPresentedSelection")
    graphicsRoutine("cameraView")
    graphicsRoutine("onButtonPress")
    graphicsRoutine("onButtonRelease")
    pendingBuild = -1
    transport = initPlayer(live = true, durationTicks = TickRate * 60, playing = true)
    cameraTarget = renderPoint(world.units[world.unitIndex(clicked)])
    cameraDistance = 17
    presentedProjection = perspective(45'f32, 1.6'f32, 0.1'f32, 1000'f32) * cameraView()

    proc unitScreenPoint(id: int32): Vec2 =
      let unit = world.units[world.unitIndex(id)]
      screenPosition(unitSelectionCentre(unit), presentedProjection)

    proc pointAt(point: Vec2) =
      window.state.mousePos = ivec2(point.x.int32, point.y.int32)
      sk.mousePos = window.mousePos.vec2 / sk.uiScale

    proc press() =
      window.state.perFrame = PerFrame()
      window.handleButtonPress(MouseLeft)

    proc release() =
      window.handleButtonRelease(MouseLeft)
      applyPresentedSelection(true)
      worldSelectionButtons = {}

    proc firstClick() =
      window.state.doubleClickTime = 0
      window.state.tripleClickTimes = [0.0, 0.0]
      press()
      release()

    let point = unitScreenPoint(clicked)
    for id in [clicked, nearby, enemy, other, dying, dead, mined]:
      require insideBox(unitScreenPoint(id), vec2(0), window.size.vec2)
    require not insideBox(unitScreenPoint(remote), vec2(0), window.size.vec2)
    pointAt(point)
    require not mouseOverUi(window, sk.mousePos)
    require pickEntity(presentedProjection) == clicked
    platformDoubleClickInterval = 60
    firstClick()
    require selectedIds == @[clicked]
    press()
    require window.buttonPressed[DoubleClick]
    release()
    check selectedIds == @[clicked, nearby]
    check primaryId == clicked

    # At the drag threshold the second click becomes a box gesture.
    for scale in [0.5'f32, 1'f32, 2'f32]:
      sk.uiScale = scale
      for travel in [1, 9, 10, 12]:
        pointAt(point + vec2(0, 5))
        firstClick()
        press()
        require window.buttonPressed[DoubleClick]
        pointAt(point + vec2(travel.float32, 5))
        release()
        if travel < 10:
          check selectedIds == @[clicked, nearby]
        else:
          check selectedIds == @[clicked]
    sk.uiScale = gameUiScale(window)
    pointAt(point)

    # Add visible matches to an existing group without dropping distant members.
    firstClick()
    selectedIds = @[other, remote]
    primaryId = other
    window.state.buttonDown.incl KeyLeftShift
    press()
    release()
    check selectedIds == @[other, remote, clicked, nearby]
    check primaryId == clicked
    window.state.buttonDown.excl KeyLeftShift

    # The first click primes Windy. The second is blocked at the actual UI point
    # or by a menu, and paused replays ignore group selection.
    for blocked in 0 .. 3:
      if blocked == 0:
        pointAt((attackMinimapArea(currentLayout(window)).origin + vec2(4)) *
          gameUiScale(window))
      else:
        pointAt(point)
      firstClick()
      selectedIds = @[other]
      primaryId = other
      matchMenu = case blocked
        of 1: PauseMenu
        of 2: MatchSettings
        else: HiddenMatchMenu
      run.replayMode = blocked == 3
      transport.playing = not run.replayMode
      press()
      require window.buttonPressed[DoubleClick]
      release()
      check selectedIds == @[other]
      check primaryId == other
      matchMenu = HiddenMatchMenu
      run.replayMode = false
      transport.playing = true

    # Spectators can select the viewed side or all on-screen owners.
    options.playerSlot = 0
    pointAt(point)
    world.rebuildVision()
    for mode in [1'i32, 0'i32]:
      viewMode = mode
      firstClick()
      press()
      release()
      check selectedIds == (if mode == 0: @[clicked, nearby, enemy] else: @[clicked, nearby])
      check primaryId == clicked
      check followSelection
      check not selectionStarted

  test "invalid clicked units cannot seed a type selection":
    let world = newWorld(generateMap(DefaultSeed), TickRate * 60)
    let own = world.spawnUnit(0, SoldierUnit, tile2(30, 30))
    let enemy = world.spawnUnit(1, SoldierUnit, tile2(31, 30))
    for id in [NoEntity, LastUnitId, world.buildings[0].id, enemy]:
      check world.matchingUnitIds(id, 0).len == 0
    check World(nil).matchingUnitIds(own, 0).len == 0
    world.units[world.unitIndex(own)].hp = 0
    check world.matchingUnitIds(own, 0).len == 0
    world.units[world.unitIndex(own)].hp = 100
    for state in [UnitDying, UnitInMine]:
      world.units[world.unitIndex(own)].state = state
      check world.matchingUnitIds(own, 0).len == 0
