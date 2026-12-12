## The manual river test map, populated for repeatable renderer comparisons.
## Build with -d:backendBench -d:backendThroughput; add -d:useMetal4 for Metal.
## See tools/bench_lvd_render.py for serialized runs and retained provenance.
import
  std/[json, os, strutils],
  pixie, vmath, windy,
  polyworld/[actioncam, chrome, gameviews, hashes, menus, pathing, profiles,
    rtscameras, viewers],
  ../[content, game, graphics, groves, maps, sim],
  manual_test_map

const
  FixtureVersion = 4
  MapVersion = 3 # Camera modes must not change the map hash or scenery seed.
  FixtureLift = 0.08'f32
  FixtureKinds = [SoldierUnit, ArcherUnit, MageUnit, ClericUnit, KnightUnit]

proc benchmarkCamera(): tuple[name: string, center: Vec3, distance: float32] =
  ## Keeps the all-unit control and a closer forest/river view explicit.
  let name = getEnv("LVD_BENCH_CAMERA", "wide")
  case name
  of "wide": (name, vec3(0, 0, -2), 62'f32)
  of "focused": (name, vec3(-10, 0, -2), 34'f32)
  else:
    raise newException(ValueError, "LVD_BENCH_CAMERA must be wide or focused")

proc setting(name: string, fallback, minimum, maximum: int): int =
  result = parseInt(getEnv(name, $fallback))
  if result < minimum or result > maximum:
    raise newException(ValueError, name & " is outside the supported range")

proc crowdedMap(): MapData =
  ## Retains the test map's river and buildings, adding woods beside the armies.
  result = arenaMap()
  for y in 6'i32 .. 55'i32:
    for x in 3'i32 .. 60'i32:
      let
        flank = x <= 17 or x >= 47
        westBuildings = x in 5'i32 .. 22'i32 and y in 15'i32 .. 40'i32
        eastHall = x in 49'i32 .. 57'i32 and y in 24'i32 .. 33'i32
        eastMine = x in 53'i32 .. 60'i32 and y in 36'i32 .. 43'i32
        index = result.tileIndex(x, y)
      if flank and not westBuildings and not eastHall and not eastMine and
          result.kinds[index] != MarshTile.uint8:
        result.kinds[index] = TreeTile.uint8
        result.treeWood[index] = WoodPerTree
        result.terrain[0].tiles[index].kind = TreeTile
  var hash = HashySeed
  hash.addHashy(MapVersion)
  hash.addHashy(result.side)
  hash.addHashy(result.kinds)
  hash.addHashy(result.heights)
  hash.addHashy(result.treeWood)
  result.hash = hash.uint64

proc crowdedMatch(count: int): Game =
  ## Spreads each population across the same banks instead of filling one corner.
  result = createTestMatch(crowdedMap())
  let world = result.world
  world.units.setLen(0)
  for slot in world.unitSlot.mitems: slot = -1
  for occupant in world.occupancy.mitems: occupant = NoEntity
  for player in world.players.mitems: player.foodUsed = 0
  var positions: seq[Tile2]
  for y in 10'i32 .. 50'i32:
    for x in 19'i32 .. 45'i32:
      let tile = tile2(x, y)
      if world.tileOpen(tile) and world.map.kinds[world.map.tileIndex(tile)] !=
          MarshTile.uint8:
        positions.add tile
  doAssert count <= positions.len, "Not enough open army positions"
  for index in 0 ..< count:
    let
      at = positions[index * (positions.len - 1) div max(1, count - 1)]
      owner = int32(index mod 2)
      kind = FixtureKinds[index mod FixtureKinds.len]
      id = world.spawnUnit(owner, kind, at)
      unit = world.units[world.unitIndex(id)]
    unit.holdPosition = true
    unit.holdFire = true
    unit.animation = if index mod 3 == 0: AttackAnimation else: IdleAnimation
    unit.animationTicks = int32(index * 7 mod 120)
    world.players[owner].foodUsed += unitOf(owner, kind).food
  world.rebuildVision()

proc visibleCenters(target: Vec3, distance: float32): int =
  ## Counts centers in the actual fixed camera, independent of shadow visibility.
  let
    eye = rtsCameraEye(target, distance)
    vp = perspective(45'f32, 1280'f32 / 800'f32, 0.1'f32, 1000'f32) *
      lookAt(eye, target, vec3(0, 1, 0))
    half = run.world.map.side.float32 / 2
  for unit in run.world.units:
    let clip = vp * vec4(unit.tile.x.float32 + 0.5'f32 - half, 0,
      unit.tile.y.float32 + 0.5'f32 - half, 1)
    if clip.w > 0 and abs(clip.x) <= clip.w and abs(clip.y) <= clip.w:
      inc result

proc main() =
  let
    units = setting("LVD_BENCH_UNITS", 300, 1, 600)
    aa = setting("LVD_BENCH_AA", 4, 0, 4)
    fixtureCamera = benchmarkCamera()
    target = rtsFollowFrame(fixtureCamera.center, fixtureCamera.distance,
      FixtureLift)
    screenshot = getEnv("LVD_BENCH_SCREENSHOT")
    trace = getEnv("LVD_BENCH_TRACE")
    traceWarmup = setting("POLYWORLD_BENCH_WARMUP", 240, 0, 100000)
    timingOutput = getEnv("POLYWORLD_BENCH_OUTPUT")
    metadataOutput = getEnv("LVD_BENCH_FIXTURE_OUTPUT",
      if timingOutput.len > 0: timingOutput & ".fixture.json" else: "")
  if aa notin [0, 2, 4]:
    raise newException(ValueError, "LVD_BENCH_AA must be 0, 2, or 4")
  when not defined(backendBench):
    if screenshot.len == 0:
      raise newException(ValueError, "Timing requires -d:backendBench")
  when defined(backendBench):
    doAssert BackendBenchSamples == 1,
      "The HUD/capture target must be single-sample; LVD_BENCH_AA selects world AA"
  options.playerSlot = 0
  options.viewMode = 0
  options.windowWidth = 1280
  options.windowHeight = 800
  options.pauseOnStart = true
  options.vsync = false
  options.soundMuted = true
  options.soundOverride = true
  configureSoundLaunch(true, true)
  run = crowdedMatch(units)
  var
    frames = 0
    initialPhases: seq[int32]
    treeTiles, waterTiles, waterLayers: int
  for unit in run.world.units: initialPhases.add unit.animationTicks
  for wood in run.world.treeWood:
    if wood > 0: inc treeTiles
  for layer in run.world.map.terrain:
    if layer.water:
      inc waterLayers
      for tile in layer.tiles:
        if tile.exists: inc waterTiles
  let
    initialHash = run.stateHash()
    centers = visibleCenters(target, fixtureCamera.distance)
    scenery = grovePlacements(run.world.treeWood, run.mapSeed,
      run.world.map.forestRocks, run.world.map.boulders)
  if fixtureCamera.name == "wide":
    doAssert centers == units, "Every wide-camera benchmark unit must be in view"
  else:
    doAssert centers > 0 and centers <= units,
      "The focused camera must include some benchmark units"
  var metadata = %*{
    "fixtureVersion": FixtureVersion,
    "fixture": "manual_test_map river with dense flanking trees and mixed armies",
    "scope": "Production world and HUD rendering; paused simulation; deterministic animationTicks advanced at 60 Hz in frame hook",
    "unitCount": units, "visibleUnitCenters": centers,
    "treeTiles": treeTiles, "sceneryCount": scenery.len,
    "waterLayers": waterLayers, "waterTiles": waterTiles,
    "buildingCount": run.world.buildings.len,
    "requestedWorldSamples": aa, "captureSamples": 1,
    "treeLod": 2, "shadows": true, "simpleWater": false,
    "ambientOcclusion": true, "width": 1280, "height": 800,
    "uiScaleMode": "Auto",
    "camera": fixtureCamera.name,
    "cameraDistance": fixtureCamera.distance,
    "cameraCenter": [fixtureCamera.center.x, fixtureCamera.center.y,
      fixtureCamera.center.z],
    "cameraFollowLift": FixtureLift,
    "cameraTarget": [target.x, target.y, target.z],
    "seed": run.mapSeed, "mapHash": $run.world.map.hash,
    "initialStateHash": $initialHash, "simulationTick": 0,
    "animationHz": 60, "screenshotOnly": screenshot.len > 0,
    "diagnosticTrace": trace
  }
  runGraphics(hidden = true, hooks = GraphicsHooks(
    configure: proc(preferences: var Preferences) =
      preferences.antiAliasing = case aa
        of 0: AaOff
        of 2: Aa2x
        else: Aa4x
      preferences.treeLod = TreeLod2
      preferences.disableShadows = false
      preferences.simpleWater = false
      preferences.ambientOcclusion = true
      preferences.interpolation = false
      preferences.edgeScrolling = NoEdgeScroll
      preferences.uiScaleMode = AutoUiScale
      preferences.uiScalePercent = 100
      preferences.mainVolume = 0
    ,
    ready: proc(camera: var ActionCam) =
      doAssert window.size == ivec2(1280, 800)
      doAssert window.viewSize == window.size
      doAssert not window.visible
      metadata["contentScale"] = %window.contentScale
      metadata["uiDensity"] = %window.uiDensity
      metadata["uiScale"] = %gameUiScale(window)
      camera.takeManual()
      followSelection = false
      cameraTarget = target
      cameraDistance = fixtureCamera.distance
      transport.playing = false
      transport.repeating = false
      viewMode = 0
      selectedIds.setLen(0)
      primaryId = NoEntity
    ,
    beforeFrame: proc() =
      # Starting or stopping Fluffy clears its stack, so keep both operations
      # outside the renderer's outer profileBlock and the measured interval.
      if trace.len > 0:
        if frames == traceWarmup:
          startRuntimeProfileTrace(absolutePath(trace))
        elif frames == traceWarmup + 10:
          discard finishProfileTrace()
    ,
    frame: proc(): bool =
      doAssert run.world.tick == 0, "Rendering benchmark advanced the simulation"
      inc frames
      if screenshot.len > 0 and frames == 4:
        window.writeScreenshot(absolutePath(screenshot))
        return true
      # Alter only animation phase; units stay in identical places for every run.
      for index, unit in run.world.units:
        unit.animationTicks = initialPhases[index] + int32(frames * TickRate div 60)
      false
  ))
  if trace.len > 0 and profileTraceActive(): discard finishProfileTrace()
  for index, unit in run.world.units: unit.animationTicks = initialPhases[index]
  let verifiedHash = run.stateHash()
  doAssert verifiedHash == initialHash,
    "Rendering changed fixture state beyond the explicit animation clock"
  metadata["verifiedUnchangedStateHash"] = %($verifiedHash)
  metadata["renderedFrames"] = %frames
  if metadataOutput.len > 0:
    let path = absolutePath(metadataOutput)
    createDir(path.parentDir)
    writeFile(path, pretty(metadata) & "\n")
  echo "LVD_RENDER_FIXTURE ", metadata

when isMainModule:
  main()
