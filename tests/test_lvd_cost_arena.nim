## Skirmish benchmarks retain valid victory objects without reachable bases.
import
  ../games/light_vs_dark/tests/trafficfixture,
  ../tools/lvd/cost_analysis
let w = trafficFixture(0, "open").world
w.protectArenaHalls()
for b in w.buildings:
  if b.kind == TownHallBuilding:
    doAssert b.origin.y == 0 and b.state == BuildingComplete and b.hp == b.maxHp
    doAssert w.map.hallOrigin[b.owner] == b.origin
for y in 3'i32 .. 11'i32:
  for x in 0'i32 ..< w.map.side:
    doAssert not w.tileOpen(x, y)
for x in 0'i32 ..< w.map.side:
  doAssert w.tileOpen(x, 12)
# Direct orders cannot walk combatants through the protected border.
for owner in 0'i32 .. 1'i32:
  let x = if owner == 0: 76'i32 else: 0'i32
  let id = w.spawnUnit(owner, SoldierUnit, tile2(x, 16))
  doAssert w.applyMove(owner, id, x, 0)
for tick in 0 ..< 60 * TickRate:
  w.tickWorld(nil)
  doAssert not w.over
  for u in w.units: doAssert u.tile.y >= 12
for b in w.buildings:
  if b.kind == TownHallBuilding: doAssert b.hp == b.maxHp
echo "Protected skirmish halls retain victory state and cannot be reached from the arena"
