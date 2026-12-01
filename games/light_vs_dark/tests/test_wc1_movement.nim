## Measures the 20% boost over WC1 Fast through real pathing and research.
import std/strformat
import trafficfixture

const
  WalkTicks = TickRate * 2
  OrcMoveMilliTiles: array[UnitKind, int32] = [
    PeonUnit: 1224'i32,
    SoldierUnit: 1046'i32,
    ArcherUnit: 1224'i32,
    MageUnit: 874'i32,
    KnightUnit: 1224'i32,
    CatapultUnit: 562'i32,
    ClericUnit: 874'i32,
    SummonUnit: 1121'i32,
    SkeletonUnit: 747'i32,
    SpiderUnit: 1629'i32
  ]

proc run(world: World, ticks: int32) =
  ## Advances authoritative movement without bot or rendering work.
  for tick in 0 ..< ticks:
    world.tickWorld(nil)

proc addUnit(world: World, player: int32, kind: UnitKind,
    at: Tile2): Unit =
  ## Registers one unobstructed subject with normal food accounting.
  let id = world.spawnUnit(player, kind, at)
  result = world.units[world.unitIndex(id)]
  result.holdPosition = true
  world.players[player].foodUsed += unitOf(player, kind).food

proc walkDistance(world: World, unit: Unit): Fixed =
  ## Measures steady straight walking after the initial route is established.
  doAssert world.applyMove(unit.owner, unit.id, 70, unit.tile.y.int32)
  world.run(TickRate)
  let start = unit.body.pos
  world.run(WalkTicks)
  doAssert abs(unit.body.pos.y - start.y) < 0.01'fx
  length(unit.body.pos - start)

proc complete(world: World, worker: Unit, kind: BuildingKind,
    x, y: int32): int32 =
  ## Registers a real producer while skipping unrelated construction time.
  doAssert world.applyBuild(worker.owner, worker.id, kind.ord.int32, x, y)
  result = world.buildings[^1].id
  world.buildings[^1].state = BuildingComplete
  world.buildings[^1].hp = world.buildings[^1].maxHp
  world.buildings[^1].buildTicks = 0
  doAssert world.applyCancel(worker.owner, worker.id)

block allUnitsWalkTwentyPercentFasterThanWc1:
  for player in 0'i32 .. 1'i32:
    for kind in UnitKind:
      let
        world = trafficFixture(0, "open").world
        unit = world.addUnit(player, kind, tile2(20, 20))
        expected = fixed(OrcMoveMilliTiles[kind]) / fixed(1000) * 1.2'fx *
          fixed(WalkTicks) / fixed(TickRate)
        actual = world.walkDistance(unit)
      doAssert abs(actual - expected) < 0.01'fx,
        &"Player {player} {kind} walked {actual}, expected {expected}"

block bothCargoKindsApplyTheLoadedWorkerSpeed:
  for player in 0'i32 .. 1'i32:
    for gold in [false, true]:
      let
        world = trafficFixture(0, "open").world
        worker = world.addUnit(player, PeonUnit, tile2(20, 20))
        expected = 1.046'fx * 1.2'fx * fixed(WalkTicks) / fixed(TickRate)
      if gold: worker.carryGold = GoldPerTrip
      else: worker.carryWood = WoodPerTrip
      doAssert abs(world.walkDistance(worker) - expected) < 0.01'fx
      doAssert worker.carryGold == (if gold: GoldPerTrip else: 0'i32)
      doAssert worker.carryWood == (if gold: 0'i32 else: WoodPerTrip)

block twoMountedUpgradesAffectExistingAndFutureUnits:
  for player in 0'i32 .. 1'i32:
    let
      world = trafficFixture(0, "open").world
      worker = world.addUnit(player, PeonUnit, tile2(18, 18))
      existing = world.addUnit(player, KnightUnit, tile2(30, 30))
    world.players[player].gold = 20000
    world.players[player].wood = 20000
    discard world.complete(worker, BarracksBuilding, 20, 20)
    let stables = world.complete(worker, StablesBuilding, 24, 20)
    doAssert researchMaxLevel(WindrunnerTraining) == 2
    for level in 1'i32 .. 2'i32:
      let cost = researchStats(WindrunnerTraining, level)
      doAssert world.applyResearch(player, stables,
        WindrunnerTraining.ord.int32)
      world.run(cost.ticks - 1)
      doAssert world.researchLevel(player, WindrunnerTraining) == level - 1
      world.run(1)
      doAssert world.researchLevel(player, WindrunnerTraining) == level
      let
        fresh = world.addUnit(player, KnightUnit, tile2(30, 35))
        milliTiles = if level == 1: 1379'i32 else: 1629'i32
        expected = fixed(milliTiles) / fixed(1000) * 1.2'fx *
          fixed(WalkTicks) / fixed(TickRate)
      world.place(existing, tile2(30, 30))
      doAssert abs(world.walkDistance(existing) - expected) < 0.01'fx
      doAssert abs(world.walkDistance(fresh) - expected) < 0.01'fx
    let finalHash = Game(world: world).stateHash()
    doAssert not world.canResearch(player, stables, WindrunnerTraining)
    doAssert not world.applyResearch(player, stables,
      WindrunnerTraining.ord.int32)
    doAssert Game(world: world).stateHash() == finalHash
    let snapshot = world.clone()
    for tick in 0 ..< TickRate:
      world.tickWorld(nil)
      snapshot.tickWorld(nil)
      doAssert Game(world: world).stateHash() ==
        Game(world: snapshot).stateHash()

echo "WC1 walking +20%: all units, cargo, cavalry research and clone stepping passed"
