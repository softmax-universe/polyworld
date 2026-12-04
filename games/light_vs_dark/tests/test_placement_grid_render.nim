## Captures the real placement renderer and HUD at a forest-and-rock choke.
import std/[importutils, os]
import windy/internal
import ../presets
include ../graphics
privateAccess(Window)

const
  FixtureSide = 56'i32
  FixtureOrigin = Tile2(x: 27, y: 26)
  FogOrigin = Tile2(x: 35, y: 12)

proc placementMap(): MapData =
  ## Leaves a four-tile choke between a woodlot and solid two-tile boulders.
  const Cells = FixtureSide * FixtureSide
  result = MapData(seed: DefaultSeed, side: FixtureSide,
    hallOrigin: @[tile2(10, 36), tile2(44, 36)],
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
        wooded = x in 19'i32 .. 24'i32 and y in 22'i32 .. 30'i32 and
          abs(x - 23) + abs(y - 26) < 7
        kind = if wooded: TreeTile
          elif x in 25'i32 .. 28'i32: RoadTile
          else: GrassTile
      result.passable[index] = uint8(not edge)
      result.kinds[index] = uint8(kind)
      if wooded: result.treeWood[index] = WoodPerTree
      ground.tiles[index] = Tile(
        flags: TileExists or TileConnectedEast or TileConnectedSouth,
        kind: kind)
      ground.tiles[index].impassable = edge
  for at in [tile2(29, 24), tile2(29, 26), tile2(31, 26), tile2(29, 28)]:
    let anchor = result.tileIndex(at)
    result.boulders.add anchor
    for dy in 0'i32 ..< BoulderSide:
      for dx in 0'i32 ..< BoulderSide:
        let index = anchor + dy * FixtureSide + dx
        result.passable[index] = 0
        result.kinds[index] = uint8(RockTile)
        ground.tiles[index].kind = RockTile
        ground.tiles[index].impassable = true
  result.terrain = @[ground]

proc preparePlacementMatch(): int32 =
  ## Uses normal building ownership and construction placement for the wall.
  var config = defaultConfig(2)
  config.playerSlot = 1
  config.players[0].name = "Wall placement"
  config.players[1].name = "Opponent"
  run = newGame(placementMap(), TickRate * 60, config.diplomacySettings)
  run.replayData.config = config.gameConfig()
  run.replayPlayer = ReplayPlayer(data: run.replayData)
  let world = run.world
  world.players[0].gold = 2000
  world.players[0].wood = 1200
  result = world.spawnUnit(0, PeonUnit, tile2(28, 31))
  doAssert world.applyBuild(0, result, FarmBuilding.ord.int32, 25, 26)
  doAssert world.applyCancel(0, result)
  let wall = addr world.buildings[^1]
  wall.state = BuildingComplete
  wall.hp = wall.maxHp
  wall.buildTicks = 0
  wall.builderId = NoEntity
  discard world.spawnUnit(0, ArcherUnit, tile2(27, 22))
  discard world.spawnUnit(0, SoldierUnit, tile2(33, 29))
  world.players[0].foodCap += BuildingTable[FarmBuilding].foodProvided
  world.players[0].foodUsed = 0
  for unit in world.units:
    if unit.owner == 0:
      world.players[0].foodUsed += unitOf(0, unit.kind).food
  world.rebuildVision()
  doAssert world.canPlace(0, FarmBuilding, FixtureOrigin.x.int32,
    FixtureOrigin.y.int32, result)

proc placementProjection(): Mat4 =
  ## Uses the same camera projection as the game.
  let
    aspect = window.size.x.float32 / window.size.y.float32
    view = lookAt(rtsCameraEye(cameraTarget, cameraDistance), cameraTarget,
      vec3(0, 1, 0))
  perspective(45'f, aspect, 0.1'f, 1000'f) * view

proc placementPixel(point: Vec3, projection: Mat4): Vec2 =
  ## Projects a world point for the pointer and framebuffer checks.
  let clip = projection * vec4(point, 1)
  vec2((clip.x / clip.w + 1) * window.size.x.float32 / 2,
    (1 - clip.y / clip.w) * window.size.y.float32 / 2)

proc pointAtPlacement(origin: Tile2) =
  ## Moves the fixture pointer to the centre tile of a placement footprint.
  let
    projection = placementProjection()
    size = BuildingTable[FarmBuilding].footprint
    point = vec3(origin.x.float32 + size.width.float32 / 2 + 0.25'f -
      FixtureSide.float32 / 2, 0,
      origin.y.float32 + size.depth.float32 / 2 + 0.25'f -
      FixtureSide.float32 / 2)
    screen = placementPixel(point, projection)
  window.state.mousePos = ivec2(screen.x.int32, screen.y.int32)
  sk.mousePos = screen / sk.uiScale
  let
    ground = pickGroundPoint(window.mousePos.vec2, window.size.vec2,
      projection, cameraTarget.y)
    tile = groundTile(ground, FixtureSide.float32 / 2, FixtureSide)
  doAssert tile2(tile[0] - size.width div 2,
    tile[1] - size.depth div 2) == origin

proc capturePlacement(): Image =
  ## Reads the completed game framebuffer, including terrain, ghost and HUD.
  result = newImage(window.size.x, window.size.y)
  glReadPixels(0, 0, window.size.x, window.size.y, GL_RGBA,
    GL_UNSIGNED_BYTE, result.data[0].addr)
  result.flipVertical()

proc main() =
  ## Pauses one deterministic fixture and saves its actual placement frame.
  options.playerSlot = 1
  options.windowWidth = 1600
  options.windowHeight = 1000
  options.pauseOnStart = true
  options.vsync = false
  options.soundMuted = true
  options.soundOverride = true
  configureSoundLaunch(true, true)
  let
    worker = preparePlacementMatch()
    output = absolutePath(getEnv("LVD_PLACEMENT_FIXTURE",
      "output/lvd-placement-grid.png"))
    invalidOutput = output.parentDir / (output.splitFile.name & "-invalid.png")
    fogOutput = output.parentDir / (output.splitFile.name & "-fog.png")
  var
    frameCount = 0
    baseline, fogBaseline: Image
    initialHash: uint64
    origin = FixtureOrigin
  runGraphics(hidden = true, hooks = GraphicsHooks(
    ready: proc(camera: var ActionCam) =
      ## Centers the full scene while leaving room for the standard HUD.
      camera.takeManual()
      followSelection = false
      cameraDistance = 18
      cameraTarget = rtsFollowFrame(vec3(-1, 0, -1), cameraDistance, 0.08)
      uiScaleMode = CustomUiScale
      uiScalePercent = int(100 / window.uiDensity)
      selectedIds = @[worker]
      primaryId = worker
      pendingBuild = -1
      transport.playing = false
      transport.repeating = false
      initialHash = run.stateHash()
      pointAtPlacement(origin)
    ,
    frame: proc(): bool =
      ## Compares placement against the ordinary scene without editing pixels.
      inc frameCount
      pointAtPlacement(origin)
      doAssert run.stateHash() == initialHash
      doAssert not window.visible
      if frameCount == 4:
        baseline = capturePlacement()
        openWorkerBuildMenu()
        pendingBuild = FarmBuilding.ord.int32
      if frameCount == 8:
        let placement = capturePlacement()
        doAssert placement.data != baseline.data
        let
          rock = placementPixel(vec3(1.5, 0.08, -2.5), placementProjection())
          before = baseline[rock.x.int, rock.y.int]
          after = placement[rock.x.int, rock.y.int]
        doAssert run.world.visible(0, tile2(29, 25))
        doAssert after.r.int - after.g.int > before.r.int - before.g.int + 30
        doAssert glGetError() == GL_NO_ERROR
        createDir(output.parentDir)
        placement.writeFile(output)
        echo "Captured ", output
        origin = tile2(29, 26)
        doAssert not run.world.canPlace(0, FarmBuilding, origin.x.int32,
          origin.y.int32, worker)
      if frameCount == 12:
        let invalid = capturePlacement()
        doAssert invalid.data != baseline.data
        doAssert glGetError() == GL_NO_ERROR
        invalid.writeFile(invalidOutput)
        echo "Captured ", invalidOutput
        origin = FogOrigin
        cameraTarget = rtsFollowFrame(vec3(8, 0, -15), cameraDistance, 0.08)
        pendingBuild = -1
      if frameCount == 16:
        doAssert not run.world.visible(0, FogOrigin)
        fogBaseline = capturePlacement()
        pendingBuild = FarmBuilding.ord.int32
      if frameCount == 20:
        let
          fog = capturePlacement()
          border = placementPixel(vec3(5, 0.08, -15.6), placementProjection())
        var brightened = 0
        for dy in -2 .. 2:
          for dx in -2 .. 2:
            let
              x = border.x.int + dx
              y = border.y.int + dy
            brightened = max(brightened, fog[x, y].g.int - fogBaseline[x, y].g.int)
        doAssert brightened > 10, "The grid must reach the cursor in fog"
        doAssert glGetError() == GL_NO_ERROR
        fog.writeFile(fogOutput)
        echo "Captured ", fogOutput
        return true
      false
  ))
  doAssert frameCount == 20

main()
