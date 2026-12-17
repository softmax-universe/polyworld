## BASIC sees the original deposit until a player or ally scouts the mine.
import std/strformat
import bassy, trafficfixture, ../bots

const
  LastLoad = 37'i32
  InitialGold = 2 * GoldPerTrip + LastLoad
  Policy = &"""
mineSlot = obsIndexOf({FirstMineId})
mineKind = obsKind(mineSlot)
mineGold = obsResource(mineSlot)
closest = nearestMine(57, 39)
unassigned = nearestUnassignedMine(57, 39, 100)
unsaturated = nearestUnsaturatedMine(100)
"""

proc checkReadings(game: Game, teamGold, minerGold: int32) =
  ## Player 1 shares sight with 0. Player 2 mines. Player 3 never scouts.
  game.runBotDecisions()
  for player, expected in [teamGold, teamGold, minerGold, InitialGold]:
    let brain = game.brains[player]
    doAssert not brain.failed, brain.lastError
    template read(name: string): int32 =
      int32(brain.runtime.getGlobalValue(name).asInt)
    doAssert read("minekind") == ObservedMine
    doAssert read("minegold") == expected, &"Wrong mine balance for player {player}"
    let closest = if expected > 0: FirstMineId else: NoEntity
    doAssert read("closest") == closest
    if player != 2: # Only the miner has workers assigned.
      doAssert read("unassigned") == closest
      doAssert read("unsaturated") == closest

proc extractLoad(w: World, y: int32) =
  ## Use real admission to update the balance and reveal it to the miner.
  let id = w.spawnUnit(2, PeonUnit, tile2(56, y))
  doAssert w.applyHarvest(2, id, FirstMineId, 0)
  for tick in 0 ..< MineTicks + 5:
    w.tickWorld(nil)
    if w.units[w.unitIndex(id)].state == UnitInMine: return
  doAssert false, "Miner never entered the mine"

block sharedSightAndHiddenDepletion:
  var map = openTrafficMap(4)
  map.mines[0].gold = InitialGold
  let
    game = newGame(map, TickRate * 60, DiplomacySettings(teams: @[0'i32, 0, 1, 2]))
    w = game.world
    mine = w.buildingIndex(FirstMineId)
  game.loadBots([Policy, Policy, Policy, Policy])
  w.extractLoad(39)
  game.checkReadings(InitialGold, InitialGold - GoldPerTrip)

  let scout = w.spawnUnit(1, PeonUnit, tile2(56, 40))
  w.rebuildVision()
  doAssert w.buildingVisible(0, w.buildings[mine])
  game.checkReadings(InitialGold - GoldPerTrip, InitialGold - GoldPerTrip)

  # The team sees the next withdrawal but runs no script until the scout leaves.
  w.extractLoad(41)
  w.place(w.units[w.unitIndex(scout)], tile2(65, 65))
  w.rebuildVision()
  doAssert not w.buildingVisible(0, w.buildings[mine])
  game.checkReadings(LastLoad, LastLoad)

  w.extractLoad(40)
  doAssert w.buildings[mine].goldLeft == 0
  game.checkReadings(LastLoad, 0)
  let hidden = w.clone()
  w.place(w.units[w.unitIndex(scout)], tile2(56, 41))
  w.rebuildVision()
  game.checkReadings(0, 0)

  # Restoring a snapshot must also restore each player's own memory.
  game.world = hidden
  game.checkReadings(LastLoad, 0)

block mineKnowledgeSurvivesReplaySeek:
  let
    game = newGame(openTrafficMap(), TickRate * 60)
    w = game.world
    mine = w.buildingIndex(FirstMineId)
    scout = w.spawnUnit(0, PeonUnit, tile2(56, 40))
    other = Game(world: w.clone())
  # Identical terrain, units, exploration and final stock. Only the amounts
  # witnessed before the scout left differ.
  w.buildings[mine].goldLeft = LastLoad
  for world in [w, other.world]:
    world.rebuildVision()
    world.place(world.units[world.unitIndex(scout)], tile2(65, 65))
    world.buildings[mine].goldLeft = 0
    world.rebuildVision()
  doAssert w.knownMineGold(0, w.buildings[mine]) == LastLoad
  doAssert game.stateHash() != other.stateHash()
  other.world.restoreWorldKeepingMap(w.cloneWorldWithoutMap())
  doAssert other.world.knownMineGold(0, other.world.buildings[mine]) == LastLoad
  doAssert game.stateHash() == other.stateHash()

echo "BASIC mine balances and search helpers respect fog and shared vision"
