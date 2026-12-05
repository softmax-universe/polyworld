## A local riding and spear drill using the ordinary LvD simulation and renderer.
## Run from the repo root: nim r games/light_vs_dark/tests/manual_lizard_riders.nim

import
  std/[os, strutils],
  chroma, silky, vmath, windy,
  polyworld/[actioncam, chrome, cli, menus, pathing, rtscameras,
    sounds, viewers],
  ../[assets, content, controls, factions, game, graphics, lobbies,
    presets, replays, sim]

const
  ArenaSide = 80'i32
  TestCameraPitch = 0.68'f
  PatrolCount = 8
  DrillCount = 4
  PatrolCorners = [
    tile2(32, 34), tile2(48, 34), tile2(48, 43), tile2(32, 43)
  ]

type
  RiderTest = object
    patrols: seq[int32]
    corners: seq[int]
    riders, targets: seq[int32]
    autoplay: bool
    lastTick: int32
  LaunchOptions = object
    framesDirectory: string
    pause, help, verifyControls: bool

proc blueSeed(): int32 =
  ## Chooses the ordinary faction shuffle that gives player one blue skin.
  for seed in 73021'i32 .. 73121'i32:
    if factionOrder(seed.int64)[Faction(0)] == PeterRiver:
      return seed
  raise newException(ValueError, "No blue test faction seed was found.")

proc arenaMap(): MapData =
  ## Keeps the practice ground flat, with offscreen halls preserving match rules.
  const Cells = ArenaSide * ArenaSide
  result = MapData(seed: blueSeed(), side: ArenaSide,
    hallOrigin: @[tile2(3, 3), tile2(73, 3)],
    passable: newSeq[uint8](Cells), kinds: newSeq[uint8](Cells),
    heights: newSeq[int16](Cells), treeWood: newSeq[int16](Cells))
  var ground = QuadLayer(width: ArenaSide, depth: ArenaSide,
    originX: GridTiles div 2 - ArenaSide div 2,
    originZ: GridTiles div 2 - ArenaSide div 2,
    tiles: newSeq[Tile](Cells))
  for y in 0'i32 ..< ArenaSide:
    for x in 0'i32 ..< ArenaSide:
      let
        index = result.tileIndex(x, y)
        edge = x in [0'i32, ArenaSide - 1] or
          y in [0'i32, ArenaSide - 1]
        track = (y in [34'i32, 43] and x in 32 .. 48) or
          (x in [32'i32, 48] and y in 34 .. 43)
        kind = if track or y in 47 .. 50: RoadTile else: GrassTile
      result.passable[index] = uint8(not edge)
      result.kinds[index] = uint8(kind)
      ground.tiles[index] = Tile(
        flags: TileExists or TileConnectedEast or TileConnectedSouth,
        kind: kind)
      ground.tiles[index].impassable = edge
  result.terrain = @[ground]

proc createTest(): RiderTest =
  ## Replaces opening workers with twelve real mounted units and practice targets.
  clearPlayerCommands()
  var config = defaultConfig(2)
  config.seed = blueSeed()
  config.maxTicks = 0
  config.playerSlot = 1
  config.players[0].name = "Lizard Riders"
  config.players[1].name = "Practice Targets"
  run = newGame(arenaMap(), 0, config.diplomacySettings)
  run.replayData.config = config.gameConfig()
  run.replayPlayer = ReplayPlayer(data: run.replayData)
  let world = run.world
  world.units.setLen(0)
  for slot in world.unitSlot.mitems:
    slot = -1
  for occupant in world.occupancy.mitems:
    occupant = NoEntity
  for player in world.players.mitems:
    player.foodUsed = 0
    player.foodCap = 100
  for index in 0 ..< PatrolCount:
    let
      upper = index < PatrolCount div 2
      rank = int32(index mod (PatrolCount div 2))
      position =
        if upper: tile2(32 + rank * 4, 34)
        else: tile2(48 - rank * 4, 43)
      id = world.spawnUnit(0, KnightUnit, position)
      corner = if upper: 1 else: 3
    result.patrols.add id
    result.corners.add corner
    world.players[0].foodUsed += unitOf(0, KnightUnit).food
    doAssert run.applyMove(0, id, PatrolCorners[corner].x.int32,
      PatrolCorners[corner].y.int32)
  for index in 0'i32 ..< DrillCount.int32:
    let
      x = 32 + index * 5
      rider = world.spawnUnit(0, KnightUnit, tile2(x, 48))
      target = world.spawnUnit(1, SoldierUnit, tile2(x + 3, 48))
    result.riders.add rider
    result.targets.add target
    world.units[world.unitIndex(target)].holdPosition = true
    world.units[world.unitIndex(target)].holdFire = true
    world.players[0].foodUsed += unitOf(0, KnightUnit).food
    world.players[1].foodUsed += unitOf(1, SoldierUnit).food
  result.autoplay = true
  result.lastTick = -1
  world.rebuildVision()
  for index, rider in result.riders:
    doAssert run.applyAttack(0, rider, result.targets[index])

proc updateTest(test: var RiderTest) =
  ## Reissues patrol corners and keeps the isolated practice targets alive.
  let world = run.world
  if world.tick == test.lastTick:
    return
  test.lastTick = world.tick
  for id in test.targets:
    let index = world.unitIndex(id)
    if index >= 0 and world.units[index].state != UnitDying:
      let target = world.units[index]
      target.hp = unitOf(target.owner, target.kind).hp
  if not test.autoplay:
    return
  for index, id in test.patrols:
    let slot = world.unitIndex(id)
    if slot < 0:
      continue
    let unit = world.units[slot]
    if unit.state == UnitIdle:
      test.corners[index] = (test.corners[index] + 1) mod PatrolCorners.len
      let corner = PatrolCorners[test.corners[index]]
      discard run.applyMove(0, id, corner.x.int32, corner.y.int32)
  for index, id in test.riders:
    let slot = world.unitIndex(id)
    if slot >= 0 and world.units[slot].state == UnitIdle:
      discard run.applyAttack(0, id, test.targets[index])

proc frameArena(camera: var ActionCam) =
  ## Shows the track and drill lane together while retaining normal zoom controls.
  camera.takeManual()
  followSelection = false
  cameraDistance = 27
  cameraTarget = rtsFollowFrame(vec3(0, 0, 1), cameraDistance, 0.16,
    TestCameraPitch)

proc saveFrame(path: string) =
  ## Writes the resolved native framebuffer without changing the rendered scene.
  if path.parentDir.len > 0:
    createDir(path.parentDir)
  window.writeScreenshot(path)

proc drawHelp(autoplay: bool) =
  ## Keeps the local test controls visible above the ordinary unit HUD.
  let
    size = window.size.vec2 / sk.uiScale
    unit = 1 / sk.uiScale
    width = min(770 * unit, size.x - 24 * unit)
    at = vec2((size.x - width) / 2, size.y - 84 * unit)
    titleFont = if sk.uiScale < 1: "H1" else: "Bold"
    detailFont = if sk.uiScale < 1: "WorldName" else: "Default"
  sk.drawRect(at, vec2(width, 60 * unit), rgbx(18, 25, 35, 240))
  sk.drawLabel("Lizard Riders / 8 patrolling / 4 spear drills / " &
    (if autoplay: "Autoplay" else: "Manual control"),
    at + vec2(12, 3) * unit, vec2(width - 24 * unit, 25 * unit),
    font = titleFont)
  sk.drawLabel("Space Pause   F2 Autoplay   F5 Reset   F6 Frame   Scroll Zoom",
    at + vec2(12, 29) * unit, vec2(width - 24 * unit, 24 * unit),
    color = rgbx(174, 193, 213, 255), font = detailFont)

proc readLaunchOptions(): LaunchOptions =
  ## Accepts ordinary screenshot options and an optional PNG sequence directory.
  options.windowWidth = 1600
  options.windowHeight = 1000
  options.specifiedFlags.incl WindowSizeFlag
  let arguments = commandLineParams()
  var index = 0
  while index < arguments.len:
    let argument = arguments[index]
    if options.capture.takeCaptureFlag(arguments, index, argument):
      discard
    elif takeWindowSizeFlag(options.windowWidth, options.windowHeight,
        arguments, index, argument):
      discard
    elif options.soundMuted.takeSoundFlag(argument):
      options.soundOverride = true
    elif argument == "--pause":
      result.pause = true
    elif argument == "--verify-controls":
      result.verifyControls = true
    elif argument in ["--help", "-h"]:
      result.help = true
    elif argument == "--frames-dir":
      inc index
      if index >= arguments.len or arguments[index].len == 0:
        raise newException(ValueError, "--frames-dir requires a directory")
      result.framesDirectory = absolutePath(arguments[index])
    else:
      raise newException(ValueError, "Unknown lizard test option: " & argument)
    inc index
  if result.framesDirectory.len > 0:
    createDir(result.framesDirectory)
    if options.capture.path.len == 0:
      options.capture.path = result.framesDirectory / "final.png"
  if result.verifyControls:
    options.capture.path = "tmp/lizard-rider-controls.png"
    options.capture.frames = 36
    options.capture.framesSpecified = true
  configureCapture(options.capture)

proc main() =
  ## Opens the real game renderer around a resettable, locally controlled fixture.
  let launch = readLaunchOptions()
  if launch.help:
    echo """Lizard Riders test level
Space: pause / F2: autoplay or manual control / F5: reset / F6: frame
Scroll: zoom / Middle drag or arrows: pan / Select and right-click: move
--pause --mute --windowSize 1600x1000
--screenshot output/lizard-riders.png --frames 180
--frames-dir output/lizard-frames --frames 300
--verify-controls runs hidden pause, autoplay, reset and framing checks.
PNG sequences use the renderer's fixed screenshot timestep."""
    return
  options.playerSlot = 1
  options.viewMode = 0
  options.maximumTicks = 0
  options.recordPath = ""
  options.pauseOnStart = launch.pause
  configureSoundLaunch(options.soundMuted, options.soundOverride)
  let preferences = readLvdPreferences()
  configureSounds(false, preferences.mainVolume, preferences.fxVolume,
    preferences.uiVolume, preferences.musicVolume)
  initSounds(MusicPath)
  defer:
    closeSounds()
  var
    test = createTest()
    resetRequested = false
    frame = 0
  runGraphics(hidden = captureActive(), hooks = GraphicsHooks(
    cameraPitch: TestCameraPitch,
    ready: proc(camera: var ActionCam) =
      frameArena(camera)
      uiScaleMode = CustomUiScale
      uiScalePercent = int(100 / window.uiDensity)
      viewMode = 0
      selectedIds = @[test.riders[1]]
      primaryId = selectedIds[0]
      window.title = "Light vs Dark - Lizard Riders"
      echo "Lizard Riders ready: 12 riders, real movement and combat."
    ,
    reload: proc(): bool =
      if not resetRequested:
        return false
      test = createTest()
      resetRequested = false
      true
    ,
    key: proc(button: Button, camera: var ActionCam): bool =
      case button
      of KeyF2:
        test.autoplay = not test.autoplay
        if not test.autoplay:
          for id in test.patrols & test.riders:
            queueCancel(0, id)
      of KeyF5:
        resetRequested = true
      of KeyF6:
        frameArena(camera)
      else:
        return false
      true
    ,
    overlay: proc() =
      drawHelp(test.autoplay)
    ,
    frame: proc(): bool =
      inc frame
      if launch.verifyControls:
        case frame
        of 10:
          window.onButtonPress(KeyF2)
          doAssert not test.autoplay, "F2 must toggle autoplay off."
        of 11:
          window.onButtonPress(KeyF2)
          doAssert test.autoplay, "F2 must toggle autoplay on."
        of 12:
          cameraDistance = 70
          window.onButtonPress(KeyF6)
          doAssert abs(cameraDistance - 27) < 0.0001,
            "F6 must restore test framing."
        of 13:
          window.onButtonPress(KeySpace)
          doAssert not transport.playing, "Space must pause the test."
        of 14:
          window.onButtonPress(KeySpace)
          doAssert transport.playing, "Space must resume the test."
        of 20:
          window.onButtonPress(KeyF5)
          doAssert resetRequested, "F5 must request a fixture reset."
        of 21:
          doAssert not resetRequested and run.world.tick <= 2,
            "F5 must replace the fixture on the next frame."
          doAssert test.patrols.len == PatrolCount and
            test.riders.len == DrillCount
          echo "Verified Space pause, F2 autoplay, F5 reset and F6 framing."
        else:
          discard
      if launch.framesDirectory.len > 0:
        saveFrame(launch.framesDirectory / align($frame, 5, '0') & ".png")
      updateTest(test)
      if captureDue(frame):
        var moving, attacking: int
        for unit in run.world.units:
          if unit.kind == KnightUnit and unit.state == UnitMoving:
            inc moving
          if unit.kind == KnightUnit and unit.state == UnitAttacking:
            inc attacking
        echo "Captured tick ", run.world.tick, ": ", moving,
          " moving riders, ", attacking, " spear drills."
      false
  ))

main()
