## BASIC map queries must report only buildings this player has seen.
import std/strformat
import bassy, constructionfixture, trafficfixture, ../bots

block sharedBuildingMemory:
  let
    game = newGame(openTrafficMap(4), TickRate * 60,
      DiplomacySettings(teams: @[0'i32, 0, 1, 2]))
    w = game.world
    scoutId = w.spawnUnit(1, PeonUnit, tile2(39, 40))
    scout = w.units[w.unitIndex(scoutId)]
    away = tile2(60, 60)
    edge = tile2(40 - unitOf(1, PeonUnit).sightTiles, 40)

  # Explore the clearing before the enemy starts building in the fog.
  w.rebuildVision()
  w.place(scout, away)
  w.rebuildVision()
  doAssert w.explored(0, 40, 40) and not w.visible(0, 40, 40)
  let site = w.addFixtureBuilding(2, BarracksBuilding, 40, 40,
    state = BuildingUnderConstruction)
  w.rebuildVision()
  doAssert not w.tileOpen(40, 40)
  let policy = &"""
openCount = 0
rowY = 40
while rowY <= 42
  colX = 40
  while colX <= 42
    openCount = openCount + tilePassable(colX, rowY)
    colX = colX + 1
  wend
  rowY = rowY + 1
wend
liveIndex = obsIndexOf({site})
knownId = tileBuilding(42, 42)
enemyHallOpen = tilePassable(72, 3)
peon = nearestOwnIdle({PeonUnit.ord}, homeX, homeY)
placeOk = canPlace({FarmBuilding.ord}, 41, 41)
builderOk = canPlaceFor(peon, {FarmBuilding.ord}, 41, 41)
queueOk = canQueueBuild(peon, {FarmBuilding.ord}, 41, 41)
mineOpen = tilePassable(57, 39)
hallOpen = tilePassable(homeX, homeY)
"""
  game.loadBots([policy, policy, "", policy])

  proc checkMap(known, visible: bool) =
    game.runBotDecisions()
    for player in [0, 1, 3]:
      let brain = game.brains[player]
      doAssert not brain.failed, brain.lastError
      template read(name: string): int32 =
        int32(brain.runtime.getGlobalValue(name).asInt)
      # Player 3 never scouts, even when players 0 and 1 share a sighting.
      let free = int32(player == 3 or not known)
      doAssert read("opencount") == 9 * free, &"Wrong footprint for player {player}"
      doAssert read("knownid") == (if free == 1: NoEntity else: site)
      doAssert read("enemyhallopen") == 1
      doAssert (read("liveindex") >= 0) == (player != 3 and visible)
      doAssert read("placeok") == free
      doAssert read("builderok") == free
      doAssert read("queueok") == free
      doAssert read("mineopen") == 0 and read("hallopen") == 0

  checkMap(known = false, visible = false)
  w.place(scout, edge)
  w.rebuildVision()
  doAssert w.visible(0, 40, 40) and not w.visible(0, 42, 42)
  checkMap(known = true, visible = true)
  w.place(scout, away)
  w.rebuildVision()
  checkMap(known = true, visible = false)
  doAssert not w.applyAttack(0, w.units[0].id, site)

  doAssert w.applyCancel(2, site)
  w.tickWorld(nil)
  doAssert w.tileOpen(40, 40) and not w.hasBuilding(site)
  checkMap(known = true, visible = false)
  let hidden = w.cloneWorldWithoutMap()
  let rememberedHash = game.stateHash()
  w.place(scout, edge)
  w.rebuildVision()
  doAssert w.visible(0, 40, 40) and not w.visible(0, 42, 42)
  checkMap(known = false, visible = false)
  w.restoreWorldKeepingMap(hidden)
  doAssert game.stateHash() == rememberedHash
  checkMap(known = true, visible = false)

  # A smaller replacement overlaps the old footprint. Seeing just its new
  # far edge rules out the whole old Barracks, including the unseen corner.
  let replacement = w.addFixtureBuilding(2, FarmBuilding, 42, 42)
  w.rebuildVision()
  checkMap(known = true, visible = false)
  doAssert w.knownTileOpen(0, 43, 43)
  w.place(w.units[w.unitIndex(scoutId)], tile2(43 + unitOf(1, PeonUnit).sightTiles, 43))
  w.rebuildVision()
  doAssert w.visible(0, 43, 43) and not w.visible(0, 42, 42)
  doAssert w.knownTileOpen(0, 40, 40)
  doAssert w.knownBlocker(0, w.map.tileIndex(42, 42)) == replacement
  doAssert not w.knownTileOpen(0, 43, 43)

block rememberedObstacleOnMineRoute:
  # The only route to the mine goes through a two-tile gap. Scouting changes
  # the player's route estimate independently of any physical terrain edits.
  var map = openTrafficMap()
  for y in 0'i32 ..< map.side:
    if y notin 39'i32 .. 40'i32: map.passable[map.tileIndex(40, y)] = 0
  let
    game = newGame(map, TickRate * 60)
    w = game.world
    site = w.addFixtureBuilding(1, FarmBuilding, 40, 39,
      state = BuildingUnderConstruction)
    scout = w.units[0]
    home = scout.tile
  game.loadBots(["mine = nearestUnsaturatedMine(100)", ""])
  proc checkRoute(expected: int32) =
    w.rebuildVision()
    game.runBotDecisions()
    let brain = game.brains[0]
    doAssert not brain.failed, brain.lastError
    doAssert brain.runtime.getGlobalValue("mine").asInt == expected
  checkRoute(FirstMineId)
  w.place(scout, tile2(39, 39))
  checkRoute(NoEntity)
  w.place(scout, home)
  checkRoute(NoEntity)
  doAssert w.applyCancel(1, site)
  checkRoute(NoEntity)
  w.place(scout, tile2(39, 39))
  checkRoute(FirstMineId)

block queuedMovesCannotProbeTheFog:
  for attackMove in [false, true]:
    let
      w = trafficFixture(0, "open").world
      id = w.spawnUnit(0, SoldierUnit, tile2(20, 20))
      unit = w.units[w.unitIndex(id)]
    discard w.addFixtureBuilding(1, BarracksBuilding, 40, 40)
    w.rebuildVision()
    doAssert w.applyMove(0, id, 21, 20)
    if attackMove:
      doAssert w.applyAttackMove(0, id, 40, 40, append = true)
    else:
      doAssert w.applyMove(0, id, 40, 40, append = true)
    for tick in 0 ..< TickRate * 5:
      w.tickWorld(nil)
      if unit.orderQueue.len == 0: break
    doAssert not w.visible(0, 40, 40)
    doAssert unit.state == UnitMoving and unit.goal == tile2(40, 40)

echo "BASIC passability and placement remember only scouted enemy buildings"
