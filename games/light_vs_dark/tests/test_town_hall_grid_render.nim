## Captures the Town Hall mine-clearance grid through the real game renderer.
import std/[importutils, os]
import windy/internal
import ../presets
include ../graphics
privateAccess(Window)

const
  FixtureSide = 64'i32
  MineOrigin = Tile2(x: 28, y: 28)
  ValidOrigin = Tile2(x: 35, y: 28)
  InvalidOrigin = Tile2(x: 34, y: 28)

proc minePlacementMap(): MapData =
  ## Provides an unobstructed mine buffer with trees beyond its western edge.
  const Cells = FixtureSide * FixtureSide
  result = MapData(seed: DefaultSeed, side: FixtureSide,
    hallOrigin: @[tile2(10, 44), tile2(50, 44)],
    mines: @[MineSpot(id: FirstMineId, origin: MineOrigin, gold: 100000)],
    passable: newSeq[uint8](Cells), kinds: newSeq[uint8](Cells),
    heights: newSeq[int16](Cells), treeWood: newSeq[int16](Cells))
  let ground = QuadLayer(width: FixtureSide, depth: FixtureSide,
    originX: GridTiles div 2 - FixtureSide div 2,
    originZ: GridTiles div 2 - FixtureSide div 2,
    tiles: newSeq[Tile](Cells))
  for y in 0'i32 ..< FixtureSide:
    for x in 0'i32 ..< FixtureSide:
      let
        index = result.tileIndex(x, y)
        edge = x in [0'i32, FixtureSide - 1] or
          y in [0'i32, FixtureSide - 1]
        wooded = x in 18'i32 .. 21'i32 and y in 23'i32 .. 34'i32 and
          abs(x - 20) + abs(y - 28) < 7
        kind = if wooded: TreeTile
          elif x in 26'i32 .. 32'i32 and y in 26'i32 .. 32'i32: RoadTile
          else: GrassTile
      result.passable[index] = uint8(not edge)
      result.kinds[index] = uint8(kind)
      if wooded: result.treeWood[index] = WoodPerTree
      ground.tiles[index] = Tile(
        flags: TileExists or TileConnectedEast or TileConnectedSouth,
        kind: kind)
      ground.tiles[index].impassable = edge
  result.terrain = @[ground]

proc prepareMinePlacement(): int32 =
  ## Supplies actual scout vision and verifies both sides of the buffer edge.
  var config = defaultConfig(2)
  config.playerSlot = 1
  config.players[0].name = "Town Hall placement"
  config.players[1].name = "Opponent"
  run = newGame(minePlacementMap(), TickRate * 60, config.diplomacySettings)
  run.replayData.config = config.gameConfig()
  run.replayPlayer = ReplayPlayer(data: run.replayData)
  let world = run.world
  world.players[0].gold = 4000
  world.players[0].wood = 2400
  result = world.spawnUnit(0, PeonUnit, tile2(37, 33))
  for at in [tile2(24, 24), tile2(34, 24), tile2(24, 34), tile2(34, 34)]:
    discard world.spawnUnit(0, ArcherUnit, at)
  world.players[0].foodUsed = 0
  for unit in world.units:
    if unit.owner == 0:
      world.players[0].foodUsed += unitOf(0, unit.kind).food
  world.rebuildVision()
  doAssert world.buildingVisible(0, world.buildings[
    world.buildingIndex(FirstMineId)])
  doAssert world.canPlace(0, TownHallBuilding, ValidOrigin.x.int32,
    ValidOrigin.y.int32, result)
  doAssert not world.canPlace(0, TownHallBuilding, InvalidOrigin.x.int32,
    InvalidOrigin.y.int32, result)
  var
    distantBuffer = false
    circleEdge = false
    clearCorner = false
  for cell in world.placementCells(0, ValidOrigin,
      BuildingTable[TownHallBuilding].footprint, result,
      kind = TownHallBuilding):
    if cell.mineClearance and cell.tile.x.int32 < ValidOrigin.x.int32 - 5:
      distantBuffer = true
    if cell.mineClearance:
      let
        dx = cell.tile.x.int32 - 29
        dy = cell.tile.y.int32 - 29
      doAssert dx * dx + dy * dy <= 25
    if cell.tile == tile2(34, 29):
      circleEdge = cell.mineClearance
    if cell.tile == tile2(34, 34):
      clearCorner = not cell.mineClearance
  doAssert distantBuffer and circleEdge and clearCorner

proc pointAtHall(origin: Tile2) =
  ## Uses the actual cursor snapping for the Town Hall's four-by-three cells.
  let
    aspect = window.size.x.float32 / window.size.y.float32
    view = lookAt(rtsCameraEye(cameraTarget, cameraDistance), cameraTarget,
      vec3(0, 1, 0))
    projection = perspective(45'f, aspect, 0.1'f, 1000'f) * view
    size = BuildingTable[TownHallBuilding].footprint
    point = vec3(origin.x.float32 + (size.width div 2).float32 + 0.25'f -
      FixtureSide.float32 / 2, 0,
      origin.y.float32 + (size.depth div 2).float32 + 0.25'f -
      FixtureSide.float32 / 2)
    clip = projection * vec4(point, 1)
    screen = vec2((clip.x / clip.w + 1) * window.size.x.float32 / 2,
      (1 - clip.y / clip.w) * window.size.y.float32 / 2)
  window.state.mousePos = ivec2(screen.x.int32, screen.y.int32)
  sk.mousePos = screen / sk.uiScale
  let
    ground = pickGroundPoint(window.mousePos.vec2, window.size.vec2,
      projection, cameraTarget.y)
    tile = groundTile(ground, FixtureSide.float32 / 2, FixtureSide)
  doAssert tile2(tile[0] - size.width div 2,
    tile[1] - size.depth div 2) == origin

proc captureMinePlacement(): Image =
  ## Reads actual rendered pixels without altering the game image.
  result = newImage(window.size.x, window.size.y)
  glReadPixels(0, 0, window.size.x, window.size.y, GL_RGBA,
    GL_UNSIGNED_BYTE, result.data[0].addr)
  result.flipVertical()

proc main() =
  ## Captures legal and illegal Town Hall previews beside the same mine.
  options.playerSlot = 1
  options.windowWidth = 1600
  options.windowHeight = 1000
  options.pauseOnStart = true
  options.vsync = false
  options.soundMuted = true
  options.soundOverride = true
  configureSoundLaunch(true, true)
  let
    worker = prepareMinePlacement()
    output = absolutePath(getEnv("LVD_TOWN_HALL_GRID_FIXTURE",
      "output/lvd-town-hall-circular-mine-grid.png"))
    invalidOutput = output.parentDir / (output.splitFile.name & "-invalid.png")
  var
    frameCount = 0
    baseline: Image
    initialHash: uint64
    origin = ValidOrigin
  runGraphics(hidden = true, hooks = GraphicsHooks(
    ready: proc(camera: var ActionCam) =
      ## Fits the full mine buffer and the neighboring green preview in view.
      camera.takeManual()
      followSelection = false
      cameraDistance = 24
      cameraTarget = rtsFollowFrame(vec3(-0.5, 0, -2.5), cameraDistance, 0.08)
      uiScaleMode = CustomUiScale
      uiScalePercent = int(100 / window.uiDensity)
      selectedIds = @[worker]
      primaryId = worker
      pendingBuild = -1
      transport.playing = false
      transport.repeating = false
      initialHash = run.stateHash()
      pointAtHall(origin)
    ,
    frame: proc(): bool =
      ## Checks paused state, cursor origin, and completed native framebuffers.
      inc frameCount
      pointAtHall(origin)
      doAssert run.stateHash() == initialHash
      doAssert not window.visible
      if frameCount == 4:
        baseline = captureMinePlacement()
        pendingBuild = TownHallBuilding.ord.int32
      if frameCount == 8:
        let placement = captureMinePlacement()
        doAssert placement.data != baseline.data
        doAssert glGetError() == GL_NO_ERROR
        createDir(output.parentDir)
        placement.writeFile(output)
        echo "Captured ", output
        origin = InvalidOrigin
      if frameCount == 12:
        let invalid = captureMinePlacement()
        doAssert invalid.data != baseline.data
        doAssert glGetError() == GL_NO_ERROR
        invalid.writeFile(invalidOutput)
        echo "Captured ", invalidOutput
        return true
      false
  ))
  doAssert frameCount == 12

main()
