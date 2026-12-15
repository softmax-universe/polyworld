## Target preferences must follow the same encounter across slot and ID swaps.
import trafficfixture, constructionfixture

proc pickEnemy(seed: int32, swap, reverse, rotate: bool): tuple[east: bool, tick: int32] =
  let
    w = trafficFixture(0, "open", withMine = false).world
    player = int32(swap)
  w.map.seed = seed
  w.tick = TickRate # Exercise staggered acquisition after the opening sweep.
  proc at(x: int32): Tile2 =
    if rotate: tile2(w.map.side - 1 - x, w.map.side - 1 - 30)
    else: tile2(x, 30)
  let actor = w.spawnUnit(player, SoldierUnit, at(30))
  var targets: array[2, int32]
  for i in 0 .. 1:
    let side = if reverse: 1 - i else: i
    targets[side] = w.spawnUnit(1 - player, PeonUnit, at(27 + 6 * side.int32))
    w.units[w.unitIndex(targets[side])].holdPosition = true
  w.rebuildVision()
  for _ in 0 ..< AcquireStagger:
    w.tickWorld(nil)
    let target = w.units[w.unitIndex(actor)].targetId
    if target != NoEntity:
      doAssert target in targets
      return (target == targets[1], w.tick)
  doAssert false, "A stationary unit must scan within one period"

block mirroredAndReorderedTargets:
  var east, west = false
  for seed in 0'i32 .. 7:
    let choice = pickEnemy(seed, false, false, false)
    doAssert choice == pickEnemy(seed, true, false, false)
    doAssert choice == pickEnemy(seed, false, true, false)
    doAssert choice == pickEnemy(seed, true, true, true)
    if choice.east: east = true
    else: west = true
  doAssert east and west

block adjacentEnemiesReactTogether:
  for tick in TickRate .. TickRate + AcquireStagger:
    let w = trafficFixture(0, "open", withMine = false).world
    w.tick = tick
    let
      first = w.spawnUnit(0, SoldierUnit, tile2(30, 30))
      second = w.spawnUnit(1, SoldierUnit, tile2(31, 30))
    w.rebuildVision()
    w.tickWorld(nil)
    doAssert w.units[w.unitIndex(first)].targetId == second
    doAssert w.units[w.unitIndex(second)].targetId == first

block towerTiesForUnitsAndStructures:
  for structures in [false, true]:
    var selected: bool
    for reverse in [false, true]:
      let
        w = trafficFixture(0, "open", withMine = false).world
        id = w.addFixtureBuilding(0, TowerBuilding, 29, 29, GuardTowerUpgrade)
        tower = w.buildings[w.buildingIndex(id)]
      var targets: array[2, int32]
      for i in 0 .. 1:
        let side = if reverse: 1 - i else: i
        targets[side] = if structures:
          w.addFixtureBuilding(1, FarmBuilding, 25 + 8 * side.int32, 29)
        else:
          w.spawnUnit(1, PeonUnit, tile2(26 + 7 * side.int32, 30))
      w.rebuildVision()
      let
        before = Game(world: w).stateHash()
        target = w.towerTarget(tower)
      doAssert target in targets and w.towerTarget(tower) == target
      doAssert Game(world: w).stateHash() == before
      if reverse: doAssert selected == (target == targets[1])
      else: selected = target == targets[1]
      for _ in 0 ..< TowerStagger:
        w.tickWorld(nil)
        if w.projectiles.len > 0: break
      doAssert w.projectiles.len == 1 and w.projectiles[0].targetId == target

block equalHealingUrgency:
  var healed: Tile2
  for sign in [1'i32, -1]:
    let w = trafficFixture(0, "open", withMine = false).world
    w.players[0].researchLevels[FleshBindResearch] = 1
    discard w.spawnUnit(0, ClericUnit, tile2(30, 30))
    for delta in [sign, -sign]:
      let id = w.spawnUnit(0, SoldierUnit, tile2(30 + delta, 30))
      w.units[w.unitIndex(id)].hp = 20
    w.rebuildVision()
    w.tickWorld(nil)
    var healedCount = 0
    for u in w.units:
      if u.kind == SoldierUnit and u.hp > 20:
        inc healedCount
        if sign == 1: healed = u.tile
        else: doAssert healed == u.tile
    doAssert healedCount == 1

echo "Target ties and scan timing survive mirrored positions and slot and ID swaps"
