## Gold miners take separated right/left midpoint lanes to avoid head-on collisions.
import fixxy, ../[content, maps, sim]

proc nearestMine(w: World, hall: Building): Building =
  var best = int32.high
  for b in w.buildings:
    if b.kind == GoldMineBuilding and b.goldLeft > 0:
      let d = tileDistance(hall.origin, b.origin)
      if d < best:
        best = d
        result = b
  doAssert result.id != NoEntity

proc hallFor(w: World, player: int32): Building =
  for b in w.buildings:
    if b.owner == player and b.kind == TownHallBuilding:
      return b
  doAssert false, "Missing Town Hall"

block goldLaneNodesSitOnOppositeSidesOfMidpoint:
  let
    w = newWorld(generateMap(DefaultSeed), TickRate * 120)
    hall = w.hallFor(LightPlayer)
    mine = w.nearestMine(hall)
    toMineNode = w.goldLaneNode(hall, mine, toMine = true)
    toHallNode = w.goldLaneNode(hall, mine, toMine = false)
  doAssert toMineNode != NoTile and toHallNode != NoTile
  doAssert toMineNode != toHallNode
  doAssert tileDistance(toMineNode, toHallNode) >= 2

block minersUseRightLaneOutboundAndLeftLaneReturning:
  let
    w = newWorld(generateMap(DefaultSeed), TickRate * 120)
    hall = w.hallFor(LightPlayer)
    mine = w.nearestMine(hall)
    hallCenter = fixedVec2(
      fixed(hall.origin.x.int32) + fixed(hall.footprint.width) * FixedHalf,
      fixed(hall.origin.y.int32) + fixed(hall.footprint.depth) * FixedHalf
    )
    mineCenter = fixedVec2(
      fixed(mine.origin.x.int32) + fixed(mine.footprint.width) * FixedHalf,
      fixed(mine.origin.y.int32) + fixed(mine.footprint.depth) * FixedHalf
    )
    delta = mineCenter - hallCenter
    rightPerp = fixedVec2(-delta.y, delta.x)
    mid = (hallCenter + mineCenter) * FixedHalf

  # Send all starting Light workers (plus 3 extra) to the gold mine.
  var workers: seq[int32]
  for u in w.units:
    if u.owner == LightPlayer and u.kind == PeonUnit:
      workers.add u.id
      doAssert w.applyHarvest(LightPlayer, u.id, mine.id, 0)
  for _ in 0 ..< 3:
    let spawn = w.freeTileAround(hall.origin, hall.footprint)
    let id = w.spawnUnit(LightPlayer, PeonUnit, spawn)
    workers.add id
    doAssert w.applyHarvest(LightPlayer, id, mine.id, 0)

  let clone = w.clone()
  var
    outboundRight, outboundLeft = 0
    returnLeft, returnRight = 0
    headOnContacts = 0

  for tick in 0 ..< TickRate * 60:
    w.tickWorld(nil)
    clone.tickWorld(nil)
    if tick mod TickRate == 0:
      doAssert Game(world: w).stateHash() == Game(world: clone).stateHash()

    # Sample lateral position near the midpoint band between hall and mine.
    for id in workers:
      let u = w.units[w.unitIndex(id)]
      if u.state notin {UnitToMine, UnitToDropGold}:
        continue
      let rel = u.body.pos - mid
      if length(rel) <= fixed(3):
        let side = dot(rel, rightPerp)
        if u.state == UnitToMine:
          if side > FixedZero: inc outboundRight
          elif side < FixedZero: inc outboundLeft
        elif u.state == UnitToDropGold:
          if side < FixedZero: inc returnLeft
          elif side > FixedZero: inc returnRight

    # Count any head-on close encounters in the midpoint corridor between hall and mine.
    for i in 0 ..< workers.len:
      let a = w.units[w.unitIndex(workers[i])]
      if a.state != UnitToMine or length(a.body.pos - mid) > fixed(2): continue
      for j in 0 ..< workers.len:
        let b = w.units[w.unitIndex(workers[j])]
        if b.state != UnitToDropGold or length(b.body.pos - mid) > fixed(2): continue
        if length(a.body.pos - b.body.pos) < 0.85'fx:
          inc headOnContacts

  doAssert outboundRight > outboundLeft * 4,
    "Outbound miners should overwhelmingly travel on the right side of the midpoint"
  doAssert returnLeft > returnRight * 4,
    "Returning miners should overwhelmingly travel on the left side of the midpoint"
  doAssert headOnContacts < 150,
    "Two-lane gold routing should keep head-on corridor collisions minimal, got " & $headOnContacts
  doAssert w.players[LightPlayer].goldGathered >= GoldPerTrip * 30

echo "Gold two-lane routing tests passed"
