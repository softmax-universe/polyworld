## BASIC scans, searches and route estimates share the team's last tree sighting.
import std/strformat
import bassy, trafficfixture, ../bots

block sharedTreeMemory:
  var map = openTrafficMap(4)
  # A single tree blocks the only crossing to the mine for players 0 and 3.
  for y in 0'i32 ..< map.side:
    if y != 40: map.passable[map.tileIndex(40, y)] = 0
  let tree = map.tileIndex(40, 40)
  map.treeWood[tree] = WoodPerTree
  let
    game = newGame(map, TickRate * 60, DiplomacySettings(teams: @[0'i32, 0, 1, 2]))
    w = game.world
    cutter = w.spawnUnit(2, PeonUnit, tile2(41, 40))
    policy = &"""
treeStock = 0
slot = 0
while slot < obsCount
  if obsKind(slot) = {ObservedTree} and obsId(slot) = {tree} then
    treeStock = obsResource(slot)
  end if
  slot = slot + 1
wend
closest = nearestTree(40, 40)
walkable = tilePassable(40, 40)
mine = nearestUnsaturatedMine(100)
"""
  game.loadBots([policy, policy, policy, policy])
  w.rebuildVision()
  doAssert w.applyHarvest(2, cutter, tree, 1)

  proc checkReadings(teamStock: int32) =
    game.runBotDecisions()
    # Players 0 and 1 share sight. Player 2 chops. Player 3 never scouts.
    for player, expected in [teamStock, teamStock, w.treeWood[tree].int32, WoodPerTree.int32]:
      let brain = game.brains[player]
      doAssert not brain.failed, brain.lastError
      template read(name: string): int32 =
        int32(brain.runtime.getGlobalValue(name).asInt)
      doAssert read("treestock") == expected, &"Wrong tree stock for player {player}"
      doAssert read("closest") == (if expected > 0: tree else: -1'i32)
      doAssert read("walkable") == int32(expected == 0)
      if player in [0, 3]:
        doAssert read("mine") == (if expected == 0: FirstMineId else: NoEntity)

  proc chopTo(remaining: int32) =
    for tick in 0 ..< ChopTicks + TickRate:
      w.tickWorld(nil)
      if w.treeWood[tree].int32 == remaining: return
    doAssert false, "Worker did not reach the expected tree stock"

  checkReadings(WoodPerTree)
  chopTo(WoodPerTree.int32 - WoodPerChop)
  checkReadings(WoodPerTree)
  let scout = w.spawnUnit(1, PeonUnit, tile2(39, 40))
  w.rebuildVision()
  doAssert w.visible(0, 40, 40)
  checkReadings(WoodPerTree.int32 - WoodPerChop)

  # The next swing is visible between decisions. The rest happen in fog.
  let lastSeen = WoodPerTree.int32 - 2 * WoodPerChop
  chopTo(lastSeen)
  w.place(w.units[w.unitIndex(scout)], tile2(65, 65))
  w.rebuildVision()
  doAssert not w.visible(0, 40, 40)
  chopTo(0)
  doAssert w.tileOpen(40, 40)
  checkReadings(lastSeen)
  let
    worker = w.units[0]
    hall = w.nearestDropOff(0, worker.tile, false)
  doAssert w.applyHarvest(0, worker.id, tree, 1)
  doAssert w.applySetRally(0, hall, 40, 40)
  doAssert w.buildings[w.buildingIndex(hall)].rallyKind == RallyWood
  w.tickWorld(nil)
  doAssert worker.state == UnitToTree and worker.targetTile == tile2(40, 40)
  doAssert w.knownTreeEdits(0).len == 0 and w.knownTreeEdits(2).len == 1
  let hidden = w.cloneWorldWithoutMap()
  let hiddenHash = game.stateHash()
  w.place(w.units[w.unitIndex(scout)], tile2(39, 40))
  w.rebuildVision()
  checkReadings(0)
  doAssert not w.applyHarvest(0, worker.id, tree, 1)
  doAssert w.applySetRally(0, hall, 40, 40)
  doAssert w.buildings[w.buildingIndex(hall)].rallyKind == RallyMove
  w.restoreWorldKeepingMap(hidden)
  doAssert game.stateHash() == hiddenHash and w.knownTreeEdits(0).len == 0
  checkReadings(lastSeen)

block coordinateDistantChoppers:
  var map = openTrafficMap()
  let tree = map.tileIndex(40, 40)
  map.treeWood[tree] = WoodPerTree
  let
    w = newWorld(map, TickRate * 60)
    first = w.spawnUnit(0, PeonUnit, tile2(15, 40))
    second = w.spawnUnit(0, PeonUnit, tile2(16, 40))
    rival = w.spawnUnit(1, PeonUnit, tile2(65, 40))
  w.rebuildVision()
  doAssert not w.visible(0, 39, 40)
  doAssert w.applyMove(1, rival, 39, 40)
  doAssert w.applyHarvest(0, first, tree, 1)
  doAssert w.applyHarvest(0, second, tree, 1)
  # Ignore the hidden rival's destination, but keep our own worker's reservation.
  doAssert w.units[w.unitIndex(first)].goal == tile2(39, 40)
  doAssert w.units[w.unitIndex(second)].goal != tile2(39, 40)
  discard w.spawnUnit(0, PeonUnit, tile2(37, 40))
  w.rebuildVision()
  doAssert w.visible(0, 39, 40) and not w.visible(0, 65, 40)
  doAssert w.approachTile(tile2(40, 40), (1'i32, 1'i32), tile2(15, 40),
    first, observer = 0) == tile2(39, 40)

echo "BASIC tree observations and route estimates respect fog and shared vision"
