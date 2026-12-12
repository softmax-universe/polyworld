## Run from the repository root: nim r games/light_vs_dark/tests/manual_test_map.nim
import std/[math, os]
import vmath, windy
import constructionfixture
import polyworld/[actioncam, cli, inputs, menus, pathing, sounds]
import ../[assets, content, game, graphics, lobbies, presets, replays, resultsactions, sim]

const
  TestMapSide = 64'i32
  RiverSurface = -1'i16

proc riverbedHeight(x, y: int32): int16 =
  ## Samples shared bank corners so the waterline crosses smooth slopes.
  let
    phase = TAU * float32(y) / float32(TestMapSide)
    center = float32(TestMapSide) * 0.5'f + 2.6'f * sin(phase) +
      0.8'f * sin(phase * 2 + 0.5'f)
    halfWidth = 2.6'f + 0.35'f * cos(phase * 2)
    distance = abs(float32(x) - center)
  int16(round(clamp((distance - halfWidth - 1.1'f) * 2.0'f, -3.0'f, 0.0'f)))

proc arenaMap*(): MapData =
  ## Opens the middle field around a shallow ford, with lumber on the flanks.
  const Cells = TestMapSide * TestMapSide
  result = MapData(seed: DefaultSeed, side: TestMapSide,
    hallOrigin: @[tile2(9, 26), tile2(TestMapSide - 13, 26)],
    mines: @[MineSpot(id: FirstMineId, origin: tile2(6, 38), gold: 50000),
      MineSpot(id: FirstMineId + 1, origin: tile2(TestMapSide - 9, 38),
        gold: 50000)],
    passable: newSeq[uint8](Cells), kinds: newSeq[uint8](Cells),
    heights: newSeq[int16](Cells), treeWood: newSeq[int16](Cells))
  var ground = QuadLayer(width: TestMapSide, depth: TestMapSide,
    originX: GridTiles div 2 - TestMapSide div 2,
    originZ: GridTiles div 2 - TestMapSide div 2,
    tiles: newSeq[Tile](Cells))
  let water = QuadLayer(width: ground.width, depth: ground.depth,
    originX: ground.originX, originZ: ground.originZ, water: true,
    tiles: newSeq[Tile](Cells))
  for y in 0'i32 ..< TestMapSide:
    for x in 0'i32 ..< TestMapSide:
      let
        index = result.tileIndex(x, y)
        edge = x in [0'i32, TestMapSide - 1] or y in [0'i32, TestMapSide - 1]
        wooded = abs(x - 8) + 2 * abs(y - 45) <= 7 or
          abs(x - (TestMapSide - 9)) + 2 * abs(y - 45) <= 7
        tops = [riverbedHeight(x, y), riverbedHeight(x + 1, y),
          riverbedHeight(x, y + 1), riverbedHeight(x + 1, y + 1)]
        bed = int16((int32(tops[0]) + tops[1] + tops[2] + tops[3]) div 4)
        wet = min(tops) < RiverSurface
        kind = if wet: MarshTile
          elif wooded: TreeTile
          elif y in 25 .. 28: RoadTile
          else: GrassTile
      result.passable[index] = uint8(not edge)
      result.kinds[index] = uint8(kind)
      result.heights[index] = bed
      if wooded: result.treeWood[index] = WoodPerTree
      ground.tiles[index] = Tile(
        flags: TileExists or TileConnectedEast or TileConnectedSouth,
        kind: kind, tops: tops)
      ground.tiles[index].impassable = edge
      if wet:
        const Surface = [RiverSurface, RiverSurface, RiverSurface, RiverSurface]
        water.tiles[index] = Tile(flags: TileExists, tops: Surface, bottoms: Surface)
  result.terrain = @[ground, water]

proc createTestMatch*(map = arenaMap()): Game =
  ## Use the regular game controls without adding this fixture to match setup.
  var config = defaultConfig(2)
  config.playerSlot = 1
  config.players[0].name = "Test Army"
  config.players[1].name = "Practice Targets"
  result = newGame(map, config.maxTicks, config.diplomacySettings)
  result.replayData.config = config.gameConfig()
  result.replayPlayer = ReplayPlayer(data: result.replayData)
  let w = result.world
  w.instantTraining = true
  w.units.setLen(0)
  for slot in w.unitSlot.mitems: slot = -1
  for occupant in w.occupancy.mitems: occupant = NoEntity
  for player in w.players.mitems: player.foodUsed = 0
  for kind in UnitKind:
    if kind == SpiderUnit: continue
    let tile = tile2(22 + 2 * (kind.ord.int32 mod 3),
      23 + 3 * (kind.ord.int32 div 3))
    let id = w.spawnUnit(0, kind, tile)
    w.units[w.unitIndex(id)].holdPosition = true
    w.players[0].foodUsed += unitOf(0, kind).food

  w.players[0].gold = 30000
  w.players[0].wood = 30000
  for (kind, x, y, upgrade) in [
      (FarmBuilding, 9, 17, NoTowerUpgrade),
      (FarmBuilding, 6, 17, NoTowerUpgrade),
      (BarracksBuilding, 14, 17, NoTowerUpgrade),
      (LumberMillBuilding, 9, 34, NoTowerUpgrade),
      (StablesBuilding, 14, 34, NoTowerUpgrade),
      (ChurchBuilding, 19, 34, NoTowerUpgrade),
      (BlacksmithBuilding, 19, 17, NoTowerUpgrade),
      (TowerBuilding, 18, 23, NoTowerUpgrade),
      (TowerBuilding, 18, 27, GuardTowerUpgrade),
      (TowerBuilding, 18, 30, CannonTowerUpgrade)]:
    discard w.addFixtureBuilding(0, kind, x.int32, y.int32, upgrade)
    w.players[0].gold -= BuildingTable[kind].gold
    w.players[0].wood -= BuildingTable[kind].wood
  for research in RaiseDeadResearch .. DaemonResearch:
    w.players[0].researchLevels[research] = 1

  for i in 0'i32 ..< 12:
    let kind = [SoldierUnit, ArcherUnit, KnightUnit][i mod 3]
    let id = w.spawnUnit(1, kind,
      tile2(TestMapSide - 19 + 2 * (i mod 3), 20 + 3 * (i div 3)))
    w.units[w.unitIndex(id)].holdPosition = true
    w.players[1].foodUsed += unitOf(1, kind).food
  # Guard the east approach to the ford while the original practice targets stay passive.
  for post in [tile2(41, 24), tile2(41, 32)]:
    let id = w.spawnUnit(1, CatapultUnit, post)
    doAssert w.applyHoldPosition(1, id, true)
    w.players[1].foodUsed += unitOf(1, CatapultUnit).food
  w.rebuildVision()

proc bindTestMapDebugKey*() =
  ## Keeps F1 available for graphics diagnostics in the local test map.
  inputBindings[DebugInput][1] = KeyF1

proc main() =
  for argument in commandLineParams():
    if options.soundMuted.takeSoundFlag(argument):
      options.soundOverride = true
    elif argument in ["--help", "-h"]:
      echo "Run from the repo root: nim r games/light_vs_dark/tests/manual_test_map.nim"
      echo "Optional audio flags: --mute or --unmute"
      return
    else:
      raise newException(ValueError, "Unknown test map option " & argument)
  options.playerSlot = 1
  configureSoundLaunch(options.soundMuted, options.soundOverride)
  let preferences = readLvdPreferences()
  configureSounds(false, preferences.mainVolume, preferences.fxVolume,
    preferences.uiVolume, preferences.musicVolume)
  initSounds(MusicPath)
  defer: closeSounds()
  while true:
    run = createTestMatch()
    runGraphics(hooks = GraphicsHooks(ready: proc(camera: var ActionCam) =
      bindTestMapDebugKey()
      camera.takeManual()
      followSelection = false
      cameraTarget = vec3(-5, 0, -6)
      cameraDistance = 37
      for unit in run.world.units:
        if unit.owner == 0 and unit.kind == CatapultUnit:
          primaryId = unit.id
          selectedIds = @[unit.id]
          break
      window.title = "Light vs Dark - Test Map"
      echo "Test map ready"
    ))
    if window.closeRequested or matchExitAction != Rematch: break

when isMainModule:
  main()
