## nim c -r -d:headless -d:release --out:tmp/lvd_fairness tools/lvd/fairness.nim
## Compare physical sides independently of player slots and creation order.
import polyworld/rngs
import ../../games/light_vs_dark/tests/[constructionfixture, trafficfixture]

when defined(fairnessRegressions):
  {.push warning[UnusedImport]: off.}
  import ../../games/light_vs_dark/tests/[
    test_simultaneous_combat, test_simultaneous_movement, test_fair_targeting,
    test_fair_resources, test_spawn_directions]
  {.pop.}

type
  Variant = tuple[leftOwner, firstSide: int32]
  Pair = array[2, int32] # Always left, right.
  Duel = seq[tuple[hp, cooldown: Pair]]

const
  Baseline: Variant = (0'i32, 0'i32)
  Seeds = 128

iterator variants(): Variant =
  for owner in 0'i32 .. 1:
    for first in 0'i32 .. 1:
      yield (owner, first)

proc arena(seed: int32, mine = false): World =
  result = trafficFixture(0, "open", withMine = mine).world
  result.map.seed = seed
  result.rng = initRng(seed)

proc barracks(v: Variant, dy: int32): Pair =
  let w = arena(2026)
  var born: Pair
  let
    centerX = [14'i32, 65'i32]
    exitX = [16'i32, 63'i32]
    goalX = [34'i32, 45'i32]
  for side in [v.firstSide, 1 - v.firstSide]:
    let
      owner = side xor v.leftOwner
      id = w.addFixtureBuilding(owner, BarracksBuilding, centerX[side] - 1, 39)
    w.players[owner].foodUsed = 0
    doAssert w.applySetRally(owner, id, goalX[side], 40 + dy)
    doAssert w.applyTrain(owner, id, SoldierUnit.ord.int32)
  for _ in 0 ..< TickRate * 60:
    w.tickWorld(nil)
    for u in w.units:
      let side = u.owner xor v.leftOwner
      if born[side] == 0:
        born[side] = w.tick
        doAssert u.tile == tile2(exitX[side], 40 + clamp(dy, -2'i32, 2'i32))
      if result[side] == 0 and u.state == UnitIdle and u.tile == tile2(goalX[side], 40 + dy):
        result[side] = w.tick - born[side]
    if min(result[0], result[1]) > 0: break
  doAssert born[0] == born[1] and result[0] > 0 and result[0] == result[1],
    "Barracks dy=" & $dy & " " & $v & " birth=" & $born & " travel=" & $result

proc opening(seed: int32) =
  let
    map = generateMap(seed, 2, MapSettings(layout: NvnLayout))
    w = newWorld(map, TickRate * 120)
  var
    home, entry, first: Pair
    gold30, gold60: array[2, int64]
  for i, node in map.nodes:
    if node.kind == SpawnNode: home[node.player] = map.mines[i].id
  for u in w.units:
    doAssert w.applyHarvest(u.owner, u.id, home[u.owner], 0)
  for _ in 0 ..< TickRate * 60:
    w.tickWorld(nil)
    for u in w.units:
      if entry[u.owner] == 0 and u.state == UnitInMine: entry[u.owner] = w.tick
    for side in 0 .. 1:
      let gold = w.players[side].goldGathered
      if first[side] == 0 and gold > 0: first[side] = w.tick
      if w.tick == TickRate * 30: gold30[side] = gold
      if w.tick == TickRate * 60: gold60[side] = gold
  echo "Battle Map seed=", seed, " entry=", entry, " deposit=", first,
    " gold30=", gold30, " gold60=", gold60
  doAssert entry[0] > 0 and entry[0] == entry[1]
  doAssert first[0] > 0 and first[0] == first[1]
  doAssert gold30[0] > 0 and gold30[0] == gold30[1]
  doAssert gold60[0] > gold30[0] and gold60[0] == gold60[1]

proc duel(v: Variant, seed: int32, lethal = false): Duel =
  let w = arena(seed)
  var soldiers: array[2, Unit]
  for side in [v.firstSide, 1 - v.firstSide]:
    let id = w.spawnUnit(side xor v.leftOwner, SoldierUnit, tile2(39 + side, 40))
    soldiers[side] = w.units[w.unitIndex(id)]
    if lethal: soldiers[side].hp = 1
    soldiers[side].body.pos = fixedVec2(39.75'fx + fixed(side) * FixedHalf, 40.5'fx)
  w.rebuildVision()
  for side in 0'i32 .. 1:
    doAssert w.applyAttack(side xor v.leftOwner, soldiers[side].id, soldiers[1 - side].id)
  for _ in 0 ..< TickRate * 30:
    w.tickWorld(nil)
    # The cooldown shows a swing even if it missed and HP stayed unchanged.
    let hp = [soldiers[0].hp, soldiers[1].hp]
    result.add (hp, [soldiers[0].cooldown, soldiers[1].cooldown])
    if min(hp[0], hp[1]) == 0:
      for side in 0 .. 1:
        doAssert w.entityAlive(soldiers[side].id) == (hp[side] > 0)
      return
  doAssert false, "Duel timed out for seed=" & $seed & " " & $v

proc checkShare(label: string, counts: array[2, int]) =
  let total = counts[0] + counts[1]
  doAssert total > 0 and min(counts[0], counts[1]) * 100 >= 35 * total,
    label & " expected 35%..65% per side, observed " & $counts

proc checkDuels() =
  # Seed 1 lands both opening swings, isolating same-tick lethality.
  let lethal = duel(Baseline, 1, lethal = true)
  doAssert lethal[^1].hp == [0'i32, 0'i32]
  for v in variants():
    doAssert duel(v, 1, lethal = true) == lethal, "Fatal strike timing changed for " & $v
  echo "Mutual kill ticks=", [lethal.len, lethal.len]
  var wins: array[2, int]
  for seed in 0'i32 ..< Seeds:
    let reference = duel(Baseline, seed)
    for v in variants():
      doAssert duel(v, seed) == reference, "Duel changed for seed=" & $seed & " " & $v
    for side in 0 .. 1:
      if reference[^1].hp[side] > 0: inc wins[side]
  echo "Full-health duel wins=", wins, " draws=", Seeds - wins[0] - wins[1]
  checkShare("Decisive duels", wins)

proc crossing(v: Variant): tuple[arrival: Pair, trace: seq[array[2, FixedVec2]]] =
  # Start half a tile apart so both workers must resolve immediate contact.
  const GoalX = [44'i32, 35'i32]
  let w = arena(2026)
  var workers: array[2, Unit]
  for side in [v.firstSide, 1 - v.firstSide]:
    let owner = side xor v.leftOwner
    let id = w.spawnUnit(owner, PeonUnit, tile2(39 + side, 40))
    workers[side] = w.units[w.unitIndex(id)]
    workers[side].body.pos = fixedVec2(39.75'fx + fixed(side) * FixedHalf, 40.5'fx)
    doAssert w.applyMove(owner, id, GoalX[side], 40)
  for _ in 0 ..< TickRate * 12:
    w.tickWorld(nil)
    let positions = [workers[0].body.pos, workers[1].body.pos]
    result.trace.add positions
    doAssert length(positions[0] - positions[1]) >=
      workers[0].body.radius + workers[1].body.radius - 0.002'fx,
      "Overlapping opponents " & $v & " tick=" & $w.tick
    for side in 0'i32 .. 1:
      if result.arrival[side] == 0 and workers[side].state == UnitIdle and
          workers[side].tile == tile2(GoalX[side], 40):
        result.arrival[side] = w.tick
    if min(result.arrival[0], result.arrival[1]) > 0: break
  doAssert min(result.arrival[0], result.arrival[1]) > 0 and
    abs(result.arrival[0] - result.arrival[1]) <= 1,
    "Crossing " & $v & " arrival=" & $result.arrival

proc mineWinner(v: Variant, seed: int32): int =
  let
    w = arena(seed, mine = true)
    mine = w.buildingIndex(FirstMineId)
  w.buildings[mine].goldLeft = GoldPerTrip
  for side in [v.firstSide, 1 - v.firstSide]:
    let
      owner = side xor v.leftOwner
      id = w.spawnUnit(owner, PeonUnit, tile2(56 + 4 * side, 40))
    doAssert w.applyHarvest(owner, id, FirstMineId, 0)
  w.tickWorld(nil)
  doAssert w.buildings[mine].goldLeft == 0 and w.buildings[mine].minersInside == 1
  doAssert w.units[0].carryGold + w.units[1].carryGold == GoldPerTrip
  for u in w.units:
    if u.state == UnitInMine and u.carryGold == GoldPerTrip:
      return u.owner xor v.leftOwner
  doAssert false, "No winner of the last mine load"

proc targetSide(v: Variant, seed: int32): int =
  let
    w = arena(seed)
    id = w.spawnUnit(v.leftOwner, SoldierUnit, tile2(40, 40))
    observer = w.units[w.unitIndex(id)]
  var targets: Pair
  for side in [v.firstSide, 1 - v.firstSide]:
    targets[side] = w.spawnUnit(1 - v.leftOwner, PeonUnit, tile2(37 + 6 * side, 40))
  w.rebuildVision()
  for _ in 0 ..< TickRate:
    w.tickWorld(nil)
    for side in 0 .. 1:
      if observer.targetId == targets[side]: return side
  doAssert false, "No target chosen between two visible workers"

proc checkTies(label: string, choose: proc(v: Variant, seed: int32): int) =
  var counts: array[2, int]
  for seed in 0'i32 ..< Seeds:
    let side = choose(Baseline, seed)
    inc counts[side]
    # Replaying the baseline also checks repeatability of the seeded choice.
    for v in variants():
      doAssert choose(v, seed) == side, label & " changed with seed=" & $seed & " " & $v
  echo label, " left/right=", counts, " seeds=", Seeds, " allowed share=35%..65%"
  checkShare(label, counts)

proc runFairness() =
  echo "LvD fairness, left/right, ", TickRate, " ticks per second, four slot/order variants"
  for dy in [0'i32, -6, 6]:
    let baseline = barracks(Baseline, dy)
    for v in variants():
      doAssert barracks(v, dy) == baseline, "Rally travel changed for " & $v
    echo "Barracks dy=", dy, " travel ticks=", baseline
  for seed in 2026'i32 .. 2033: opening(seed)
  checkDuels()
  let contact = crossing(Baseline)
  for v in variants():
    doAssert crossing(v) == contact, "Worker trajectories changed for " & $v
  echo "Crossing arrival ticks=", contact.arrival
  checkTies("Last gold load", mineWinner)
  checkTies("First auto target", targetSide)
  echo "LvD fairness checks passed"

runFairness()
