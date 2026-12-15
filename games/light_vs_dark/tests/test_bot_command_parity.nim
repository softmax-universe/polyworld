## LvD policy fixtures observe delayed orders, including rejected purchases.
import std/[os, strutils], bassy
import trafficfixture, ../[bots, content, diplomacies, maps, replays, sim]

const
  MatchTicks = 40 * 60 * TickRate
  Fixtures = currentSourcePath().parentDir / "fixtures"
  Policies = ["natisk", "natisk-60-40-exp1", "natisk-60-40-exp2", "natisk-60-40-exp3"]

proc fixture(policy: string, delay: int32): Game =
  let teams = @[0'i32, 1]
  result = newGame(generateMap(20261210, 2,
    MapSettings(layout: NvnLayout), teams), MatchTicks,
    DiplomacySettings(teams: teams), delay)
  result.world.players[0].gold = 20000
  result.world.players[0].wood = 20000
  result.loadBots([readFile(Fixtures / (policy & ".bas")), "end\n"])

proc decide(game: Game, tick: int32) =
  game.world.tick = tick
  game.world.rebuildVision()
  game.runBotDecisions()
  for brain in game.brains:
    doAssert not brain.failed, brain.lastError

proc value(game: Game, name: string): int32 =
  game.brains[0].runtime.getGlobal(name)

for policy in Policies:
  for delay in [3'i32, MaxBotCommandDelayTicks]:
    block rejectedBuildDoesNotBecomeSpendingOrIncome:
      let game = fixture(policy, delay)
      game.decide(0)
      var attempts = 0
      for action in game.delayedBotActions:
        if action.kind == ActionBuild and action.playerId == 0:
          inc attempts
          # The worker is lost before its delayed command lands.
          let worker = game.world.units[game.world.unitIndex(action.entityId)]
          worker.owner = 1
      doAssert attempts == 1, policy & " did not issue its opening Barracks"
      doAssert game.value("militarySpent") == 0
      let originalGold = game.world.players[0].gold
      game.decide(delay)
      doAssert game.world.players[0].gold == originalGold
      doAssert game.value("militarySpent") == 0
      doAssert game.value("economySpent") == 0
      doAssert game.value("ledgerIncomeTotal") == 0
      doAssert game.value("economyBank") == 0
      game.decide(TickRate + 1)
      doAssert game.value("ledgerIncomeTotal") == 0
      doAssert game.value("economyBank") == 0

    block noDuplicateMarchWhileAnOrderIsInFlight:
      let game = fixture(policy, delay)
      let start = game.world.map.hallOrigin[0]
      let soldier = game.world.spawnUnit(0, SoldierUnit, start)
      game.decide(0)
      for tick in 1'i32 ..< delay:
        game.decide(tick)
      var orders = 0
      for action in game.delayedBotActions:
        if action.entityId == soldier and action.kind == ActionAttackMove:
          inc orders
      doAssert orders == 1, policy & " duplicated an in-flight march"
      game.decide(delay)
      for action in game.delayedBotActions:
        doAssert action.entityId != soldier or action.kind != ActionAttackMove

    block deferredTrainingDoesNotCountUntilFunded:
      # Isolate the payment observer from the opening policy. The actual policy's
      # observer must handle an accepted queue whose resources disappear en route.
      let source = readFile(Fixtures / (policy & ".bas"))
      let observer = source[0 ..< source.find("sub placeBuilding")]
      let game = fixture(policy, delay)
      var hall: int32
      for building in game.world.buildings:
        if building.owner == 0 and building.kind == TownHallBuilding: hall = building.id
      game.loadBots([observer & "\ncall observePayments()\nif worldTick = 0 then ignored = queueTrain(" &
        $hall & ", 0)\n", "end\n"])
      game.decide(0)
      game.world.players[0].gold = 0
      # Disappearance of existing money is not a payment receipt.
      game.decide(delay)
      doAssert game.value("economySpent") == 0
      doAssert game.value("unpaidEconomy") == unitOf(0, PeonUnit).gold
      game.world.players[0].gold = unitOf(0, PeonUnit).gold
      game.world.tickWorld(proc(w: World) = game.runBotDecisions())
      game.world.tickWorld(proc(w: World) = game.runBotDecisions())
      doAssert game.value("economySpent") == unitOf(0, PeonUnit).gold
      doAssert game.value("unpaidEconomy") == 0
      # Re-reading the same funded ticket cannot count a second purchase.
      game.decide(game.world.tick + 1)
      doAssert game.value("economySpent") == unitOf(0, PeonUnit).gold

# Exercise the actual proxy controller without waiting for its opening economy.
let proxy = readFile(Fixtures / "podlyanka.bas")
let controllerStart = proxy.find("sub proxyCombat()")
let controllerEnd = proxy.find("end sub", controllerStart) + "end sub".len
let controller = proxy[0 ..< proxy.find("sub proxyHomePlace")] &
  proxy[controllerStart ..< controllerEnd] & "\n" & """
if worldTick < pNextDecision then end
pNextDecision = worldTick + tickRate
eHX = 57
eHY = 35
pX = 50
pY = 30
pEnemy = 1
call proxyCombat()
"""
for delay in [3'i32, MaxBotCommandDelayTicks]:
  for targetPresent in [false, true]:
    let game = newGame(openTrafficMap(), MatchTicks,
      DiplomacySettings(teams: @[0'i32, 1]), delay)
    let soldier = game.world.spawnUnit(0, SoldierUnit, tile2(55, 35))
    var target: int32
    if targetPresent: target = game.world.spawnUnit(1, PeonUnit, tile2(58, 35))
    game.loadBots([controller, "end\n"])
    game.decide(0)
    let slot = soldier mod 4096
    doAssert game.brains[0].runtime.getArray("cMode", slot) ==
      (if targetPresent: 2'i32 else: 1'i32),
      "delay " & $delay & " target " & $targetPresent & " mode " &
      $game.brains[0].runtime.getArray("cMode", slot) & " soldiers " &
      $game.value("cN") & " workers " & $game.value("cWN") & " target id " & $target
    doAssert game.world.units[game.world.unitIndex(soldier)].state == UnitIdle
    if targetPresent:
      doAssert game.brains[0].runtime.getArray("cLast", slot) == target
      # A target can cease to be hostile before the command arrives. Refusal
      # must not prevent a retry when it is hostile again and the unit is idle.
      game.world.units[game.world.unitIndex(target)].owner = 0
      game.decide(delay)
      doAssert game.world.units[game.world.unitIndex(soldier)].state == UnitIdle
      game.world.units[game.world.unitIndex(target)].owner = 1
      game.decide(2 * TickRate)
      var retried = false
      for action in game.delayedBotActions:
        if action.kind == ActionAttack and action.entityId == soldier and action.first == target:
          retried = true
      doAssert retried

let daemon = readFile(Fixtures / "chernoknizhnik.bas")
let casterControl = daemon[0 ..< daemon.find("if worldTick < nextEconomy then end")]
for delay in [3'i32, MaxBotCommandDelayTicks]:
  let game = newGame(openTrafficMap(), MatchTicks,
    DiplomacySettings(teams: @[0'i32, 1]), delay)
  let caster = game.world.spawnUnit(0, MageUnit, tile2(20, 20))
  let summon = game.world.spawnUnit(0, SummonUnit, tile2(23, 20))
  let unit = game.world.units[game.world.unitIndex(caster)]
  unit.mana = CasterMaxMana
  unit.holdFire = true
  unit.selfPreservation = true
  game.world.players[0].researchLevels[DaemonResearch] = 1
  game.loadBots([casterControl, "end\n"])
  for tick in 0'i32 ..< delay:
    game.decide(tick)
  var casts, marches: int
  for action in game.delayedBotActions:
    if action.kind == ActionCast and action.entityId == caster: inc casts
    if action.kind == ActionAttackMove and action.entityId == summon: inc marches
  doAssert casts == 1 and marches == 1, "duplicate in-flight Daemon control orders"
  game.decide(delay)
  doAssert unit.castSerial == 0
  for _ in 0 ..< SpellWindupTicks: game.world.tickWorld(nil)
  doAssert unit.castSerial == 1
  doAssert game.value("daemonCastOrders") == 1

echo "LvD delayed bot command and payment checks passed"
