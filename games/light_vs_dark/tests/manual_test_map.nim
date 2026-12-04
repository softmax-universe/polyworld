## Run from the repository root: nim r games/light_vs_dark/tests/manual_test_map.nim
import std/os
import vmath, windy
import polyworld/[actioncam, cli, inputs, menus, pathing, sounds]
import ../[assets, content, game, graphics, lobbies, presets, replays, resultsactions, sim]

const TestMapSide = 56'i32

proc arenaMap(): MapData =
  ## Flat lanes, woodlots, and two mines for testing ordinary orders.
  const Cells = TestMapSide * TestMapSide
  result = MapData(seed: DefaultSeed, side: TestMapSide,
    hallOrigin: @[tile2(9, 26), tile2(43, 26)],
    mines: @[MineSpot(id: FirstMineId, origin: tile2(6, 38), gold: 50000),
      MineSpot(id: FirstMineId + 1, origin: tile2(47, 38), gold: 50000)],
    passable: newSeq[uint8](Cells), kinds: newSeq[uint8](Cells),
    heights: newSeq[int16](Cells), treeWood: newSeq[int16](Cells))
  var ground = QuadLayer(width: TestMapSide, depth: TestMapSide,
    originX: GridTiles div 2 - TestMapSide div 2,
    originZ: GridTiles div 2 - TestMapSide div 2,
    tiles: newSeq[Tile](Cells))
  for y in 0'i32 ..< TestMapSide:
    for x in 0'i32 ..< TestMapSide:
      let
        index = result.tileIndex(x, y)
        edge = x in [0'i32, TestMapSide - 1] or y in [0'i32, TestMapSide - 1]
        wooded = abs(x - 11) + 2 * abs(y - 10) <= 7 or
          abs(x - 19) + 2 * abs(y - 42) <= 8 or
          abs(x - 45) + 2 * abs(y - 13) <= 8
        kind = if wooded: TreeTile elif y in 25 .. 28: RoadTile else: GrassTile
      result.passable[index] = uint8(not edge)
      result.kinds[index] = uint8(kind)
      if wooded: result.treeWood[index] = WoodPerTree
      ground.tiles[index] = Tile(
        flags: TileExists or TileConnectedEast or TileConnectedSouth, kind: kind)
      ground.tiles[index].impassable = edge
  result.terrain = @[ground]

proc createTestMatch*(): Game =
  ## Use the regular game controls without adding this fixture to match setup.
  var config = defaultConfig(2)
  config.playerSlot = 1
  config.players[0].name = "Test Army"
  config.players[1].name = "Practice Targets"
  result = newGame(arenaMap(), config.maxTicks, config.diplomacySettings)
  result.replayData.config = config.gameConfig()
  result.replayPlayer = ReplayPlayer(data: result.replayData)
  let w = result.world
  w.instantTraining = true
  w.units.setLen(0)
  for slot in w.unitSlot.mitems: slot = -1
  for occupant in w.occupancy.mitems: occupant = NoEntity
  for player in w.players.mitems: player.foodUsed = 0
  var worker = NoEntity
  for kind in UnitKind:
    if kind == SpiderUnit: continue
    let tile = tile2(22 + 3 * (kind.ord.int32 mod 5), 24 + 4 * (kind.ord.int32 div 5))
    let id = w.spawnUnit(0, kind, tile)
    w.units[w.unitIndex(id)].holdPosition = true
    w.players[0].foodUsed += unitOf(0, kind).food
    if kind == PeonUnit: worker = id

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
    doAssert w.applyBuild(0, worker, kind.ord.int32, x.int32, y.int32)
    doAssert w.applyCancel(0, worker)
    let maximum = if kind == TowerBuilding: towerUpgradeStats(upgrade).hp
      else: BuildingTable[kind].hp
    let site = addr w.buildings[^1]
    site.state = BuildingComplete
    site.hp = maximum
    site.maxHp = maximum
    site.builderId = NoEntity
    site.buildTicks = 0
    site.towerUpgrade = upgrade
    w.players[0].foodCap += BuildingTable[kind].foodProvided
  w.units[w.unitIndex(worker)].holdPosition = true
  for queue in w.pathQueues.mitems:
    queue.setLen(0)
  for research in RaiseDeadResearch .. DaemonResearch:
    w.players[0].researchLevels[research] = 1

  for i in 0'i32 ..< 12:
    let kind = [SoldierUnit, ArcherUnit, KnightUnit][i mod 3]
    let id = w.spawnUnit(1, kind, tile2(37 + 2 * (i mod 3), 20 + 3 * (i div 3)))
    w.units[w.unitIndex(id)].holdPosition = true
    w.players[1].foodUsed += unitOf(1, kind).food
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
      cameraTarget = vec3(-2, 0, -2)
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
