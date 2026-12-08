## The analytical search must expose every requested milestone and account for
## food, production prerequisites, required research and the actual mana timer.
import std/[json, math, sets, strutils, tables]
import ../games/light_vs_dark/content
import ../tools/lvd/build_order_plan

let report = buildOrderReport(8)
let scenario = report["scenario"]
doAssert scenario["startingWorkers"].getInt == StartingPeons
doAssert scenario["map"].getStr == "Battle Map"
let expected = {"archers": "ArcherUnit=7", "soldiers": "SoldierUnit=8",
  "mixed": "ArcherUnit=6 SoldierUnit=6 ClericUnit=2 FleshBindResearch=1",
  "riders": "KnightUnit=5", "catapults": "CatapultUnit=2",
  "spiders": "SpiderUnit=8", "daemon": "SummonUnit=1",
  "guard-towers": "GuardTowerUpgrade=2", "cannon-towers": "CannonTowerUpgrade=2"}.toTable

proc atTick(action: JsonNode): int =
  int(round(action["second"].getFloat * TickRate.float))

let goals = report["goals"]
doAssert goals.len == expected.len
for goal in goals:
  let id = goal["id"].getStr
  for pair in expected[id].splitWhitespace:
    let fields = pair.split('=')
    doAssert goal["targets"][fields[0]].getInt == parseInt(fields[1])
  let options = goal["candidates"]
  doAssert options.len >= 2
  doAssert goal["plannedSeconds"].getFloat == options[0]["plannedSeconds"].getFloat
  var hasLargerExpansion = false
  for option in options:
    let
      actions = option["actions"]
      rallies = option["workerRally"]
      expansion = option["expansion"].getBool
    var
      prior = -1
      trainingDone: Table[UnitKind, seq[int]]
      buildingDone: Table[BuildingKind, seq[int]]
      researchDone: Table[ResearchKind, int]
      foodBuildings: seq[tuple[tick, food: int]]
      trainedWorkers, expansionPeons, expansionHalls: int
      foodUsed = StartingPeons.int
      summoned = 0
      towerUpgrades: CountTable[TowerUpgrade]
      upgradedTowers = 0
      casters: HashSet[int]
    for action in actions:
      let
        whenAt = atTick(action)
        name = action["item"].getStr
      doAssert whenAt >= prior
      prior = whenAt
      case action["kind"].getStr
      of "build":
        let kind = parseEnum[BuildingKind](name)
        for need in BuildingTable[kind].requires:
          doAssert buildingDone[need][0] <= whenAt
        let built = whenAt + BuildingTable[kind].buildTicks.int
        buildingDone.mgetOrPut(kind, @[]).add built
        if BuildingTable[kind].foodProvided > 0:
          foodBuildings.add (built, BuildingTable[kind].foodProvided.int)
        if kind == TownHallBuilding: inc expansionHalls
      of "train":
        let kind = parseEnum[UnitKind](name)
        let stats = unitOf(LightPlayer, kind)
        let last = whenAt + stats.trainTicks.int
        if stats.trainedAt != TownHallBuilding:
          doAssert buildingDone[stats.trainedAt][0] <= whenAt
        for need in stats.requires: doAssert buildingDone[need][0] <= whenAt
        foodUsed += stats.food.int
        var foodCap = BuildingTable[TownHallBuilding].foodProvided.int
        for source in foodBuildings:
          if source.tick <= whenAt: foodCap += source.food
        if kind == PeonUnit:
          if rallies[trainedWorkers].getStr == "expansionGold":
            inc expansionPeons
            doAssert buildingDone[TownHallBuilding][0] <= whenAt
          inc trainedWorkers
        doAssert foodUsed <= foodCap
        trainingDone.mgetOrPut(kind, @[]).add last
      of "research":
        let research = parseEnum[ResearchKind](name)
        doAssert buildingDone[researchBuilding(research)][0] <= whenAt
        researchDone[research] = whenAt + researchStats(research, 1).ticks.int
      of "upgrade":
        let upgrade = parseEnum[TowerUpgrade](name)
        doAssert buildingDone[TowerBuilding][upgradedTowers] <= whenAt
        for need in towerUpgradeStats(upgrade).requires:
          doAssert buildingDone[need][0] <= whenAt
        towerUpgrades.inc upgrade
        inc upgradedTowers
      of "cast":
        let spell = parseEnum[SpellKind](name)
        let count = action["count"].getInt
        let caster = action["casterIndex"].getInt
        let manaWait = max(0, count * spellMana(spell).int - CasterStartingMana.int)
        doAssert count in 1 .. 4 and count * spellMana(spell).int <= CasterMaxMana.int
        doAssert caster notin casters
        casters.incl caster
        doAssert researchDone[spellResearch(spell)] <= whenAt
        doAssert trainingDone[MageUnit][caster] + manaWait * CasterManaRegenTicks.int <= whenAt
        summoned += count
      else: doAssert false, name
    doAssert expansionHalls == expansion.int
    if expansion and id in ["spiders", "daemon"]:
      doAssert expansionPeons in [3, 6, 9, 12]
      let split = option["expansionMineSplit"]
      doAssert split[0].getInt + split[1].getInt == expansionPeons
      if expansionPeons > 3: hasLargerExpansion = true
    else:
      doAssert expansionPeons == 3 * expansion.int
    doAssert trainedWorkers == rallies.len
    for name, amount in goal["targets"].pairs:
      let count = amount.getInt
      if name in ["SpiderUnit", "SummonUnit"]:
        doAssert summoned == count
      elif name.endsWith("Upgrade"):
        doAssert towerUpgrades[parseEnum[TowerUpgrade](name)] == count
      elif name.endsWith("Research"):
        doAssert parseEnum[ResearchKind](name) in researchDone
      elif name.endsWith("Building"):
        doAssert buildingDone[parseEnum[BuildingKind](name)].len == count
      else:
        doAssert trainingDone[parseEnum[UnitKind](name)].len == count
  if id in ["spiders", "daemon"]: doAssert hasLargerExpansion
  let minimum = goal["minimumCost"]["items"]
  if id == "guard-towers":
    doAssert minimum["TowerBuilding"].getInt == 2
    doAssert minimum["LumberMillBuilding"].getInt == 1
  elif id == "cannon-towers":
    doAssert minimum["TowerBuilding"].getInt == 2
    doAssert minimum["BarracksBuilding"].getInt == 1
    doAssert minimum["BlacksmithBuilding"].getInt == 1
  elif id == "spiders":
    doAssert minimum["MageUnit"].getInt == 2

echo "LvD build-order model milestones, dependencies, food, and summon mana passed"
