## Read-only balance audit: gold-equivalent = gold + wood / 2.
## nim c -d:headless --out:tmp/lvd_rules tools/lvd/balance_rules.nim
## tmp/lvd_rules all tmp/lvd-rules.csv 16
## tmp/lvd_rules stats tmp/lvd-rule-stats.csv
## tmp/lvd_rules tech-costs tmp/lvd-tech-costs.csv
## tmp/lvd_rules healer-price tmp/healing-prices.csv 4 --healer-sizes=15,25 --healer-prices=1500,3000
## python3 tools/lvd/balance_rules_report.py tmp/lvd-rules.csv tmp/lvd-rules.html --stats tmp/lvd-rule-stats.csv --tech-costs tmp/lvd-tech-costs.csv
## 16 seeds, mirrored owners, 180-second limit, no timeout counted as a win.
## Field armies must eliminate the opponent. Only defenses have hold goals.
## Tech 1 = soldiers/archers; Tech 2 = riders/catapults/healing;
## Tech 3 = spiders/daemons/skeletons. Passive upgrade levels remain 0/1/2.
## Research is unlocked before combat except explicitly charged unlock studies.
## All Necrolytes auto-heal; heal-off support rows are diagnostic controls only.
## Pure combat excludes mages and Necrolytes; explicit summoner/healer suites
## measure their support roles. Full mages start at 255 mana, fresh ones at 85.
## Adjacent whole-unit counts bracket non-integral equal-resource opponents.
## The concrete suite reads fixed counts from balance_rules.json or --concrete-manifest=PATH.
## prices exports authoritative gold/wood prices for the poster validator.
## CSV suites use isolated workers; --jobs=1 runs serially. FIRST/END select scenarios.
## Hypothetical healer-price diagnostics default to four seeds; --seed-start
## appends extra repeats without rerunning earlier seeds. They are not in `all`.
import std/[os, osproc, strutils, strformat, sets, json, tempfiles]
import polyworld/rngs
import ../../games/light_vs_dark/tests/[trafficfixture, constructionfixture]
import cost_analysis
import arena_bounds
import matchup_lines
import ../../games/light_vs_dark/passiveresearch

type
  Force = enum
    Soldiers, Archers, Riders, Catapults, Spiders, Mages, Necrolytes, GuardTowers, CannonTowers
  Army = object
    kind: Force
    count, healers, soldiers, upgrade, researchCharge, infrastructureCharge: int
    heal, healersPrepared: bool
    summonSpiders: bool
    summonDaemon: bool
    corpses: int
    startingMana: int32
    levels: array[ResearchKind, int32]
  Scenario = object
    rule, label: string
    a, b: Army
    splitRiders, archerLine, closeArcherLine, compactFormations, matchupLines: bool

const Kinds = [SoldierUnit, ArcherUnit, KnightUnit, CatapultUnit, SpiderUnit, MageUnit, ClericUnit]
proc cost2(f: Force): int =
  if f <= Necrolytes:
    let s = unitOf(0, Kinds[f.ord])
    return (2 * s.gold + s.wood).int
  let s = BuildingTable[TowerBuilding]
  let u = towerUpgradeStats(if f == GuardTowers: GuardTowerUpgrade else: CannonTowerUpgrade)
  (2 * (s.gold + u.gold) + s.wood + u.wood).int

proc army(f: Force, count, upgrade: int, healers = 0, heal = false): Army =
  result = Army(kind: f, count: count, healers: healers, upgrade: upgrade, heal: heal)
  for r in [KeenflightArrows, TemperedEdges, RunedPlating, WindrunnerTraining]:
    result.levels[r] = upgrade.int32
  if healers > 0: result.levels[FleshBindResearch] = 1

proc bracket(numerator, denominator: int): seq[int] =
  result.add numerator div denominator
  if numerator mod denominator != 0: result.add (numerator + denominator - 1) div denominator

proc studyInts(prefix: string, defaults: seq[int]): seq[int] =
  for argument in commandLineParams():
    if argument.startsWith(prefix):
      for value in argument[prefix.len .. ^1].split(','):
        result.add parseInt(value)
      return
  defaults

proc isSummoner(a: Army): bool = a.summonSpiders or a.summonDaemon or a.corpses > 0

proc summonSpell(a: Army): SpellKind =
  if a.corpses > 0: RaiseDeadSpell
  elif a.summonDaemon: DaemonSpell
  else: SpidersSpell

proc resources(a: Army): tuple[gold, wood: int] =
  ## Preserve the actual resource split, including paid spell/upgrade research.
  var gold, wood: int
  if a.kind <= Necrolytes:
    let unit = unitOf(0, Kinds[a.kind.ord])
    gold = a.count * unit.gold.int
    wood = a.count * unit.wood.int
  else:
    let tower = BuildingTable[TowerBuilding]
    let upgrade = towerUpgradeStats(if a.kind == GuardTowers: GuardTowerUpgrade else: CannonTowerUpgrade)
    gold = a.count * (tower.gold + upgrade.gold).int
    wood = a.count * (tower.wood + upgrade.wood).int
  let healer = unitOf(0, ClericUnit)
  let soldier = unitOf(0, SoldierUnit)
  gold += a.healers * healer.gold.int + a.soldiers * soldier.gold.int + a.researchCharge
  wood += a.healers * healer.wood.int + a.soldiers * soldier.wood.int
  if a.infrastructureCharge > 0:
    let church = BuildingTable[ChurchBuilding]
    doAssert a.infrastructureCharge * 2 == (2 * church.gold + church.wood).int
    gold += church.gold.int
    wood += church.wood.int
  (gold, wood)

proc manifestArmy(node: JsonNode, upgrade: int): Army =
  let level = if node.hasKey("upgrade"): node["upgrade"].getInt else: upgrade
  result = army(parseEnum[Force](node["kind"].getStr), node["count"].getInt, level,
    node.getOrDefault("healers").getInt, node.getOrDefault("healers").getInt > 0)
  result.soldiers = node.getOrDefault("soldiers").getInt
  result.healersPrepared = node.getOrDefault("healers_prepared").getBool
  result.researchCharge = node.getOrDefault("research_gold").getInt
  if node.hasKey("levels"):
    for kind in ResearchKind: result.levels[kind] = 0
    for name, value in node["levels"]:
      result.levels[parseEnum[ResearchKind](name)] = value.getInt.int32
    if result.healers > 0: result.levels[FleshBindResearch] = 1
  if node.hasKey("summon"):
    let spell = parseEnum[SpellKind](node["summon"].getStr)
    result.summonSpiders = spell == SpidersSpell
    result.summonDaemon = spell == DaemonSpell
    result.startingMana = CasterMaxMana
    result.levels[spellResearch(spell)] = 1
    if spell == RaiseDeadSpell:
      result.corpses = node["corpses"].getInt
      doAssert result.corpses == result.count * (CasterMaxMana div spellMana(spell)).int

proc writePrices(output: string) =
  var data = %*{"forces": {}, "research": {}}
  for kind in Force:
    let price = army(kind, 1, 0).resources
    data["forces"][$kind] = %*{"gold": price.gold, "wood": price.wood}
  for kind in ResearchKind:
    data["research"][$kind] = newJArray()
    for level in 1'i32 .. researchMaxLevel(kind):
      let price = researchStats(kind, level)
      data["research"][$kind].add %*{"level": level, "gold": price.gold, "wood": price.wood}
  writeFile(output, data.pretty)

proc summonerArmy(spell: SpellKind, count, upgrade: int): Army =
  result = army(Mages, count, upgrade)
  result.startingMana = CasterMaxMana
  result.summonSpiders = spell == SpidersSpell
  result.summonDaemon = spell == DaemonSpell
  result.levels[spellResearch(spell)] = 1
  let research = researchStats(spellResearch(spell), 1)
  result.researchCharge = (2 * research.gold + research.wood).int div 2

proc addBuildingRequirements(kind: BuildingKind, required: var set[BuildingKind]) =
  if kind in required: return
  required.incl kind
  for dependency in BuildingTable[kind].requires:
    addBuildingRequirements(dependency, required)

proc writeTechCosts(output: string) =
  ## Shared prerequisites counted once; opening Town Hall/economy already exist.
  let f = open(output, fmWrite)
  f.writeLine "tech_stage,path,producer_unit,buildings,building_gold,building_wood,research_gold,research_wood,unlock_gold_equivalent,new_from_archers_gold_equivalent,first_producer_gold_equivalent"
  for path in [(1, "Soldiers", SoldierUnit, -1), (1, "Archers", ArcherUnit, -1),
      (2, "Riders", KnightUnit, -1), (2, "Catapults", CatapultUnit, -1),
      (2, "Healing", ClericUnit, FleshBindResearch.ord),
      (3, "Spiders", MageUnit, SpidersResearch.ord),
      (3, "Daemons", MageUnit, DaemonResearch.ord),
      (3, "Skeletons", ClericUnit, RaiseDeadResearch.ord)]:
    let unit = unitOf(0, path[2])
    var buildings: set[BuildingKind]
    addBuildingRequirements(unit.trainedAt, buildings)
    for required in unit.requires: addBuildingRequirements(required, buildings)
    var research: ResearchStats
    if path[3] >= 0:
      let kind = ResearchKind(path[3])
      addBuildingRequirements(researchBuilding(kind), buildings)
      research = researchStats(kind, 1)
    var gold, wood, newGold, newWood: int32
    var names: seq[string]
    for building in buildings:
      let stats = BuildingTable[building]
      gold += stats.gold
      wood += stats.wood
      names.add $building
      if building notin {BarracksBuilding, LumberMillBuilding}:
        newGold += stats.gold
        newWood += stats.wood
    let unlock = (gold + research.gold).float + (wood + research.wood).float / 2
    let fromArchers = (newGold + research.gold).float + (newWood + research.wood).float / 2
    let first = unlock + unit.gold.float + unit.wood.float / 2
    f.writeLine &"{path[0]},{path[1]},{path[2]},{names.join(\" + \")},{gold},{wood},{research.gold},{research.wood},{unlock:.1f},{fromArchers:.1f},{first:.1f}"
  f.close()

proc scenarios(suite: string): seq[Scenario] =
  if suite in ["concrete", "skeleton-packages", "daemon-skeletons"]:
    const prefix = "--concrete-manifest="
    var path = currentSourcePath().parentDir / "balance_rules.json"
    for argument in commandLineParams():
      if argument.startsWith(prefix):
        path = argument[prefix.len .. ^1]
        break
    let manifest = parseFile(path)
    for spec in manifest["cases"]:
      let rule = spec["rule"].getStr
      if suite == "skeleton-packages" and rule != "skeleton-summoners": continue
      if suite == "daemon-skeletons" and rule != "daemon-skeletons": continue
      let formation = spec.getOrDefault("formation").getStr
      doAssert formation in ["", "split-riders", "archer-line", "close-archer-line", "compact", "lines"],
        "Unknown battle formation: " & formation
      for upgrade in spec["upgrade_levels"]:
        let level = upgrade.getInt
        result.add Scenario(rule: rule,
          label: spec["id"].getStr & "-u" & $level,
          a: manifestArmy(spec["a"], level), b: manifestArmy(spec["b"], level),
          splitRiders: formation == "split-riders",
          archerLine: formation in ["archer-line", "close-archer-line"],
          closeArcherLine: formation == "close-archer-line",
          compactFormations: formation == "compact", matchupLines: formation == "lines")
    return
  if suite in ["rider-pilot", "rider-target", "rider-controls"]:
    for s in scenarios("field"):
      if suite != "rider-controls" and s.rule == "riders-archers":
        if suite != "rider-pilot" or s.b.count * Archers.cost2 >= s.a.count * Riders.cost2:
          result.add s
      if suite != "rider-controls" and s.rule == "upgraded-archers-base-riders":
        if suite != "rider-pilot" or s.a.researchCharge == 4500: result.add s
      if suite == "rider-controls" and s.rule == "units-catapult" and s.a.kind == Riders:
        result.add s
    if suite == "rider-controls":
      for s in scenarios("towers"):
        if s.a.kind == Riders: result.add s
      for upgrade in 0 .. 2:
        for n in [5, 10]:
          for count in bracket(n * Riders.cost2, Soldiers.cost2):
            result.add Scenario(rule: "rider-soldier-control", label: &"riders{n}-vs-soldiers{count}-u{upgrade}",
              a: army(Riders, n, upgrade), b: army(Soldiers, count, upgrade))
    return
  if suite == "healer-price":
    # Diagnostic only: alter the accounting price/opponent count, never game data.
    let sizes = studyInts("--healer-sizes=", @[5, 10, 15, 20, 25, 30, 35])
    let prices = studyInts("--healer-prices=", @[750, 1500, 3000])
    let church = BuildingTable[ChurchBuilding]
    let infrastructure = if "--new-church" in commandLineParams():
      (2 * church.gold + church.wood).int div 2 else: 0
    for upgrade in 0 .. 2:
      for n in sizes:
        doAssert n > 0 and n mod 5 == 0, "Use positive multiples of five archers"
        let h = n div 5
        for price in prices:
          doAssert price >= 0
          var a = army(Archers, n, upgrade, h, true)
          a.researchCharge = price
          a.infrastructureCharge = infrastructure
          let budget = n * Archers.cost2 + h * Necrolytes.cost2 + 2 * (price + infrastructure)
          let count = budget div Archers.cost2
          result.add Scenario(rule: "healing-price-study",
            label: &"research{price}-church{infrastructure}-a{n}-h{h}-vs{count}-u{upgrade}",
            a: a, b: army(Archers, count, upgrade))
    return
  if suite == "all":
    for base in ["field", "towers", "healers", "upgrades", "siege-armor", "mixed", "healer-unlock", "spiders", "daemons"]:
      result.add scenarios(base)
    return
  if suite == "spider-withdrawal":
    for s in scenarios("spiders"):
      let ca = s.a.count * s.a.kind.cost2 + 2 * s.a.researchCharge
      if s.rule == "spider-summoners" and s.a.startingMana == CasterMaxMana and
          s.b.count * s.b.kind.cost2 <= ca:
        result.add s
    return
  if suite == "daemons":
    for upgrade in 0 .. 2:
      let a = summonerArmy(DaemonSpell, 1, upgrade)
      let budget = a.count * Mages.cost2 + 2 * a.researchCharge
      let spiderResearch = researchStats(SpidersResearch, 1)
      let spiderCharge = (2 * spiderResearch.gold + spiderResearch.wood).int
      for count in bracket(budget - spiderCharge, Mages.cost2):
        result.add Scenario(rule: "daemon-spiders", label: &"daemon1-vs-spider-mages{count}-u{upgrade}",
          a: a, b: summonerArmy(SpidersSpell, count, upgrade))
      for count in [1, 4]:
        let daemons = summonerArmy(DaemonSpell, count, upgrade)
        let budget = count * Mages.cost2 + 2 * daemons.researchCharge
        for tower in [GuardTowers, CannonTowers]:
          for towers in bracket(2 * budget, tower.cost2):
            result.add Scenario(rule: "daemon-towers", label: &"daemon-mages{count}-vs-{tower}{towers}-u{upgrade}",
              a: daemons, b: army(tower, towers, upgrade))
  if suite == "spiders":
    for upgrade in 0 .. 2:
      for opponent in [Soldiers, Archers, Catapults, Riders]:
        result.add Scenario(rule: "spider-numbers", label: &"spiders4-vs-{opponent}4-u{upgrade}",
          a: army(Spiders, 4, upgrade), b: army(opponent, 4, upgrade))
        let research = researchStats(SpidersResearch, 1)
        let charge = (2 * research.gold + research.wood).int
        for mana in [CasterMaxMana, CasterStartingMana]:
          for count in bracket(4 * Mages.cost2 + charge, opponent.cost2):
            var a = army(Mages, 4, upgrade)
            a.researchCharge = charge div 2
            a.levels[SpidersResearch] = 1
            a.summonSpiders = true
            a.startingMana = mana
            result.add Scenario(rule: "spider-summoners", label: &"mana{mana}-mages4-vs-{opponent}{count}-u{upgrade}",
              a: a, b: army(opponent, count, upgrade))
  if suite == "healer-unlock":
    for upgrade in 0 .. 2:
      # Amortize the first healing unlock over a large 1:5 support army.
      for n in [35, 50]:
        let h = n div 5
        let charge = researchStats(FleshBindResearch, 1).gold.int
        for count in bracket(n * Archers.cost2 + h * Necrolytes.cost2 + 2 * charge, Archers.cost2):
          var a = army(Archers, n, upgrade, h, true)
          a.researchCharge = charge
          result.add Scenario(rule: "healer-unlock", label: &"a{n}-h{h}-vs{count}-u{upgrade}", a: a, b: army(Archers, count, upgrade))
  if suite == "mixed":
    for upgrade in 0 .. 2:
      for scale in [1, 2]:
        let a = 4 * scale
        let s = 5 * scale
        let cost = a * Archers.cost2 + s * Soldiers.cost2
        for opponent in [Soldiers, Archers]:
          for count in bracket(cost, opponent.cost2):
            var mixed = army(Archers, a, upgrade)
            mixed.soldiers = s
            result.add Scenario(rule: "mixed-army", label: &"a{a}-s{s}-vs{opponent}{count}-u{upgrade}",
              a: mixed, b: army(opponent, count, upgrade))
  if suite == "field":
    for upgrade in 0 .. 2:
      for n in [7, 17]:
        for multiple in 1 .. 3:
          for count in bracket(n * Archers.cost2 * multiple, Soldiers.cost2):
            result.add Scenario(rule: "archers-soldiers", label: &"{multiple}x-u{upgrade}-a{n}-s{count}",
              a: army(Archers, n, upgrade), b: army(Soldiers, count, upgrade))
      for budget in [4400, 8800]:
        for f in [Soldiers, Archers, Riders]:
          result.add Scenario(rule: "units-catapult", label: &"{f}-{budget}-u{upgrade}",
            a: army(f, 2*budget div f.cost2, upgrade), b: army(Catapults, 2*budget div Catapults.cost2, upgrade))
      for n in [5, 10]:
        for count in bracket(n * Riders.cost2, Archers.cost2):
          result.add Scenario(rule: "riders-archers", label: &"r{n}-a{count}-u{upgrade}",
            a: army(Riders, n, upgrade), b: army(Archers, count, upgrade))
    for n in [7, 15]:
      for research in [2250, 4500]:
        for count in bracket(n * Archers.cost2 + 2 * research, Riders.cost2):
          var a = army(Archers, n, 2)
          a.researchCharge = research
          if research == 2250: a.levels[RunedPlating] = 0
          result.add Scenario(rule: "upgraded-archers-base-riders", label: &"a{n}-r{count}-research{research}",
            a: a, b: army(Riders, count, 0))
  if suite == "towers":
    for upgrade in 0 .. 2:
      for tower in [GuardTowers, CannonTowers]:
        for scale in [1, 2]:
          let count = (if tower == GuardTowers: 3 else: 2) * scale
          let towerCost = count * tower.cost2
          for f in [Soldiers, Archers, Riders, Catapults]:
            for multiple in (if f == Catapults: @[0, 1] else: @[1, 2]):
              # Siege at half cost means the opposing towers are worth 2x.
              let unitBudget = if multiple == 0: towerCost div 2 else: towerCost * multiple
              for units in bracket(unitBudget, f.cost2):
                result.add Scenario(rule: (if f == Catapults: "siege-towers" else: "units-towers"),
                  label: &"{f}-{tower}-x{multiple}-scale{scale}-u{upgrade}-n{units}",
                  a: army(f, units, upgrade), b: army(tower, count, upgrade))
  if suite == "healers":
    for upgrade in 0 .. 2:
      for f in [Soldiers, Archers, Riders, Catapults]:
        for n in [5, 15]:
          let h = n div 5
          for extra in bracket(h * Necrolytes.cost2, f.cost2):
            for healing in [false, true]:
              result.add Scenario(rule: "healer-value", label: &"{f}-n{n}-h{h}-extra{extra}-u{upgrade}-heal{healing}",
                a: army(f, n, upgrade, h, healing), b: army(f, n + extra, upgrade))
  if suite in ["upgrades", "siege-armor"]:
    for f in (if suite == "siege-armor": @[Catapults] else: @[Soldiers, Archers, Riders]):
      let weapon = if f == Archers: KeenflightArrows else: TemperedEdges
      for r in (if f == Catapults: @[RunedPlating] elif f == Riders: @[weapon, RunedPlating, WindrunnerTraining] else: @[weapon, RunedPlating]):
        for upgrade in 1 .. 2:
          for n in [15, 30]:
            let research = researchStats(r, upgrade.int32).gold.int
            for extra in bracket(2 * research, f.cost2):
              var a = army(f, n, 0)
              var b = army(f, n + extra, 0)
              a.levels[r] = upgrade.int32
              a.researchCharge = research
              b.levels[r] = (upgrade - 1).int32
              result.add Scenario(rule: "upgrade-value", label: &"{f}-{r}-upgrade{upgrade}-n{n}-extra{extra}", a: a, b: b)

proc archerMirrorOrders(w: World) =
  # Same attack-move renewal as costMicro. An archer mirror has neither
  # melee threats to kite nor a catapult to close with.
  if w.tick mod 12 != 0: return
  for u in w.units:
    if u.kind == ArcherUnit and u.hp > 0 and u.state != UnitDying and not u.attackMove:
      discard w.applyAttackMove(u.owner, u.id, attackX(u.owner), ArenaCenter)

proc roster(a: Army): MatchupRoster =
  result[Kinds[a.kind.ord]] = a.count
  result[SoldierUnit] += a.soldiers
  result[ClericUnit] += a.healers

proc deployLines(w: World, owner: int32, army, opponent: Army): seq[int32] =
  w.players[owner].researchLevels = army.levels
  result = w.spawnMatchupLines(owner, army.roster, opponent.roster)
  if army.healers > 0:
    w.players[owner].researchLevels[FleshBindResearch] = 1

proc battleWorld(s: Scenario, seed: int32): World =
  ## Block the terrain itself so pathfinding, dodges and separation all see
  ## the same hard edge. No mine, hall or other economy object is in play.
  result = trafficFixture(0, "open", withMine = false).world
  result.protectArenaHalls()
  result.rng = initRng(seed)
  var halfWidth = ArenaWidth div 2
  # Oversized price sweeps may need extra ranks along the deployment axis.
  for army in [s.a, s.b]:
    let back = if army.kind in {GuardTowers, CannonTowers}:
        ((army.count - 1) div 6 * 3).int32
      else: ((army.count - 1) div ArenaHeight.int).int32 + ord(army.healers > 0).int32
    halfWidth = max(halfWidth, FrontDepth + back)
  doAssert halfWidth <= 27, "Army exceeds the fixture capacity: " & s.label
  for y in 0'i32 ..< result.map.side:
    for x in 0'i32 ..< result.map.side:
      if abs(x - ArenaCenter) > halfWidth or y notin ArenaMinY..ArenaMaxY:
        result.map.passable[result.map.tileIndex(x, y)] = 0

proc prepareLineMatch*(label: string, seed: int32): World =
  ## Use the same deployment and research as the recorded benchmark.
  for scenario in scenarios("concrete"):
    if scenario.label != label or not scenario.matchupLines: continue
    result = battleWorld(scenario, seed)
    discard result.deployLines(0, scenario.a, scenario.b)
    discard result.deployLines(1, scenario.b, scenario.a)
    result.rebuildVision()
    return
  raise newException(ValueError, "No line matchup for " & label)

type BattleObserver* = proc(world: World) {.closure.}

proc withdrawSummoners(w: World, summoners: array[2, seq[Unit]]) =
  ## Casters used to walk well beyond weapon range. There is no safe reserve
  ## inside the small field. Take them off the board after spell release so
  ## they cannot soak damage, block a lane or grant vision to their summons.
  if summoners[0].len + summoners[1].len == 0: return
  for group in summoners:
    for caster in group:
      let slot = caster.id - FirstUnitId
      doAssert caster.holdFire and caster.hp > 0
      let cell = w.map.tileIndex(caster.tile)
      if w.occupancy[cell] == caster.id: w.occupancy[cell] = 0
      w.unitSlot[slot] = -1
  var kept = 0
  for unit in w.units:
    let slot = unit.id - FirstUnitId
    if w.unitSlot[slot] < 0: continue
    w.units[kept] = unit
    w.unitSlot[slot] = kept.int32
    inc kept
  w.units.setLen(kept)
  w.rebuildVision()

proc regroupIdle(w: World) =
  ## After armies cross and lose sight, sweep back through the center.
  ## Give no information about enemy positions and leave active orders alone.
  for unit in w.units:
    if unit.hp > 0 and unit.state == UnitIdle and not unit.holdFire:
      let x = if unit.tile.x < ArenaCenter: ArenaMaxX - 1 else: ArenaMinX + 1
      discard w.applyAttackMove(unit.owner, unit.id, x, ArenaCenter)

proc battle(s: Scenario, seed, mirror: int, outcomeOnly = false,
    observe: BattleObserver = nil): string =
  let w = battleWorld(s, seed.int32)
  let holdScreen = s.rule == "healer-screen"
  var ids: array[2, seq[int32]]
  var medics: seq[Unit]
  var summoners: array[2, seq[Unit]]
  var spidersSummoned, daemonsSummoned, skeletonsSummoned, summonCasts: array[2, int]
  var stagedCorpses: array[2, seq[Unit]]
  let armies = [s.a, s.b]
  let archerSide = if s.a.kind == Archers: 0 else: 1
  for side in 0 .. 1:
    let owner = (side xor mirror).int32
    let a = armies[side]
    w.players[owner].researchLevels = a.levels
    if s.matchupLines:
      ids[side] = w.deployLines(owner, a, armies[side xor 1])
      for id in ids[side]:
        let unit = w.units[w.unitIndex(id)]
        if unit.kind == ClericUnit: medics.add unit
      continue
    if s.closeArcherLine:
      ids[side] = w.spawnCloseLine(owner, Kinds[a.kind.ord], a.count)
      continue
    if s.compactFormations:
      doAssert a.kind in {Soldiers, Archers} and a.healers == 0
      let soldiers = a.soldiers + (if a.kind == Soldiers: a.count else: 0)
      let archers = if a.kind == Archers: a.count else: 0
      ids[side] = w.spawnCompactArmy(owner, soldiers, archers, archersLead = side == 0)
      continue
    if a.kind == Necrolytes and not a.isSummoner:
      w.players[owner].researchLevels[FleshBindResearch] = 1
    let ranks = FormationRanks - ord(a.healers > 0)
    let width = clamp((a.count + ranks - 1) div ranks, 7, ArenaHeight.int)
    for rank in 0 ..< a.count:
      if a.kind <= Necrolytes:
        var lane = if a.corpses > 0: (rank - (a.count - 1) div 2).int32
          elif a.isSummoner: (rank * 3 - (a.count - 1) * 3 div 2).int32
          else: (rank mod width - min(width - 1, a.count - 1) div 2).int32
        var depth = if a.isSummoner: 0'i32 else: (rank div width).int32
        if s.splitRiders and side == 0:
          # Two four-wide groups leave two lanes empty to reduce overlapping splash.
          const WingWidth = 4
          let wing = if rank mod 2 == 0: -3 else: 3
          let position = rank div 2
          lane = (wing + position mod WingWidth - WingWidth div 2).int32
          depth = (position div WingWidth).int32
        let x = homeX(owner, FrontDepth + depth)
        doAssert w.terrainOpen(x, ArenaCenter + lane), s.label
        let id = w.spawnUnit(owner, Kinds[a.kind.ord], tile2(x, 40 + lane))
        let u = w.units[w.unitIndex(id)]
        u.body.facing = if owner == 0: FixedZero else: FixedPi
        u.autoHeal = a.kind == Necrolytes and not a.isSummoner
        u.autoRaise = false
        u.selfPreservation = true
        if a.isSummoner:
          u.mana = a.startingMana
          u.holdFire = true
          summoners[side].add u
        else:
          ids[side].add id
      else:
        const MaxTowersPerColumn = 6
        let col = (rank div MaxTowersPerColumn).int32
        let colCount = min(MaxTowersPerColumn, a.count - col.int * MaxTowersPerColumn)
        let row = (rank mod MaxTowersPerColumn).int32
        let x = homeX(owner, FrontDepth + col * 3) - owner
        let y = 40 - ((colCount - 1) * 3 div 2).int32 + row * 3
        ids[side].add w.addFixtureBuilding(owner, TowerBuilding, x, y,
          if a.kind == GuardTowers: GuardTowerUpgrade else: CannonTowerUpgrade)
    for rank in 0 ..< a.soldiers:
      let lane = (rank mod 7 - min(6, a.soldiers - 1) div 2).int32
      let depth = (rank div 7).int32
      let x = homeX(owner, FrontDepth - 2 - depth)
      let id = w.spawnUnit(owner, SoldierUnit, tile2(x, 40 + lane))
      let u = w.units[w.unitIndex(id)]
      u.body.facing = if owner == 0: FixedZero else: FixedPi
      ids[side].add id
    for rank in 0 ..< a.healers:
      let x = homeX(owner, FrontDepth + max(3, (a.count + width - 1) div width).int32)
      let id = w.spawnUnit(owner, ClericUnit, tile2(x, 40 + rank.int32 - a.healers.int32 div 2))
      let u = w.units[w.unitIndex(id)]
      u.body.facing = if owner == 0: FixedZero else: FixedPi
      u.autoHeal = a.heal
      u.autoRaise = false
      doAssert u.mana == CasterStartingMana
      if a.healersPrepared:
        u.mana = CasterMaxMana
      ids[side].add id
      medics.add u
  for side in 0 .. 1:
    if armies[side].corpses == 0: continue
    let owner = (side xor mirror).int32
    let frontDir = if owner == 0: 1'i32 else: -1'i32
    let baseX = homeX(owner)
    # Stage every corpse within Raise Dead range (6 tiles) of all casters in the group
    # so seeded spell-release order cannot starve an outer Necrolyte.
    for rank, caster in summoners[side]:
      for col in 1'i32 .. 3'i32:
        let tile = tile2(baseX + frontDir * (col + 1), caster.tile.y.int32)
        doAssert w.tileFree(tile.x, tile.y)
        let id = w.spawnUnit(caster.owner, SoldierUnit, tile)
        let corpse = w.units[w.unitIndex(id)]
        w.players[caster.owner].foodUsed += unitOf(caster.owner, SoldierUnit).food
        w.damageEntity(id, corpse.hp)
        corpse.deathTicks = CorpseTicks - CorpseDelayTicks
        doAssert w.corpseReadyToRaise(corpse)
        stagedCorpses[side].add corpse
    doAssert stagedCorpses[side].len == armies[side].corpses
  w.rebuildVision()
  for side in 0 .. 1:
    for id in ids[side]:
      if id.isUnitId:
        let owner = (side xor mirror).int32
        if s.matchupLines or s.compactFormations or s.closeArcherLine or
            (s.archerLine and side == archerSide):
          continue
        if holdScreen and side == 0:
          doAssert w.applyHoldPosition(owner, id, true)
        else:
          let y = if s.splitRiders and side == 0: w.units[w.unitIndex(id)].tile.y.int32 else: 40'i32
          doAssert w.applyAttackMove(owner, id, attackX(owner), y)
  # Both armies cast concurrently. Wait for release before ordering withdrawal.
  for side in 0 .. 1:
    for caster in summoners[side]:
      doAssert w.applyCast(caster.owner, caster.id, armies[side].summonSpell.ord.int32)
  if observe != nil: observe(w)
  if summoners[0].len > 0 or summoners[1].len > 0:
    for _ in 0 ..< SpellWindupTicks:
      w.tickWorld(nil)
      if observe != nil: observe(w)
  # Only the summoned force participates in elimination.
  for side in 0 .. 1:
    if summoners[side].len == 0: continue
    let spell = armies[side].summonSpell
    let kind = case spell
      of DaemonSpell: SummonUnit
      of RaiseDeadSpell: SkeletonUnit
      else: SpiderUnit
    let perCaster = min(4, (armies[side].startingMana div spellMana(spell)).int)
    var added = 0
    for summon in w.units:
      if summon.kind != kind or summon.owner != (side xor mirror).int32: continue
      inc added
      ids[side].add summon.id
      case kind
      of SpiderUnit: inc spidersSummoned[side]
      of SkeletonUnit: inc skeletonsSummoned[side]
      else: inc daemonsSummoned[side]
      doAssert w.applyAttackMove(summon.owner, summon.id, attackX(summon.owner), ArenaCenter)
    doAssert added == perCaster * summoners[side].len
    for caster in summoners[side]:
      doAssert armies[side].startingMana - caster.mana == perCaster.int32 * spellMana(spell)
      inc summonCasts[side]
    for corpse in stagedCorpses[side]:
      doAssert w.unitIndex(corpse.id) < 0, "Each staged corpse must be raised exactly once"
  w.withdrawSummoners(summoners)
  proc remaining(side: int): tuple[n, hp: int] =
    for id in ids[side]:
      if id.isUnitId:
        let i = w.unitIndex(id)
        if i >= 0 and w.units[i].hp > 0 and w.units[i].state != UnitDying:
          inc result.n
          result.hp += w.units[i].hp
      else:
        let i = w.buildingIndex(id)
        if i >= 0 and w.buildings[i].hp > 0:
          inc result.n
          result.hp += w.buildings[i].hp
  var a = remaining(0)
  var b = remaining(1)
  let orders: proc(w: World) {.closure.} =
    if s.matchupLines: matchupLineOrders()
    elif holdScreen: nil
    elif s.compactFormations: mixedFormationMicro(mirror.int32, s.b.kind == Soldiers)
    elif s.archerLine: archerLineMicro((archerSide xor mirror).int32, s.closeArcherLine)
    elif s.rule != "upgrade-break-even": arenaMicro
    elif s.a.kind == Archers: archerMirrorOrders
    else: nil
  var lastContact = w.tick
  while not w.over and w.tick < 180 * TickRate and a.n > 0 and b.n > 0:
    let before = a.hp + b.hp
    w.tickWorld(orders)
    a = remaining(0)
    b = remaining(1)
    if a.hp + b.hp != before:
      lastContact = w.tick
    elif w.tick - lastContact >= 6 * TickRate and not holdScreen:
      w.regroupIdle()
      lastContact = w.tick
    if observe != nil: observe(w)
  doAssert not w.over or a.n == 0 or b.n == 0, "Premature economic victory: " & s.label
  var healed = 0
  for u in medics: healed += u.healingDoneHp
  if not s.a.heal: doAssert healed == 0
  var spidersAlive, daemonsAlive, skeletonsAlive, magesAlive: array[2, int]
  for u in w.units:
    if u.hp <= 0 or u.state == UnitDying: continue
    let side = (u.owner xor mirror.int32).int
    if u.kind == SpiderUnit: inc spidersAlive[side]
    if u.kind == SummonUnit: inc daemonsAlive[side]
    if u.kind == SkeletonUnit: inc skeletonsAlive[side]
    if u.kind == MageUnit: inc magesAlive[side]
  for side in 0 .. 1:
    if armies[side].isSummoner:
      doAssert remaining(side).n == spidersAlive[side] + daemonsAlive[side] + skeletonsAlive[side],
        "Withdrawn casters must not count as combat survivors"
      for caster in summoners[side]:
        if caster.kind == MageUnit: inc magesAlive[side]
        doAssert caster.holdFire and not caster.autoRaise and not caster.autoHeal and
          caster.castSerial == 1, "Casters cast once and withdraw without firing or healing"
  let outcome = if a.n == 0 and b.n == 0: "draw" elif b.n == 0: "A" elif a.n == 0: "B" else: "timeout"
  if outcomeOnly: return outcome
  let ca = (s.a.count * s.a.kind.cost2 + s.a.healers * Necrolytes.cost2 + s.a.soldiers * Soldiers.cost2).float / 2 + s.a.researchCharge.float + s.a.infrastructureCharge.float
  let cb = (s.b.count * s.b.kind.cost2 + s.b.healers * Necrolytes.cost2 + s.b.soldiers * Soldiers.cost2).float / 2 + s.b.researchCharge.float + s.b.infrastructureCharge.float
  let spellA = if s.a.isSummoner: $s.a.summonSpell else: "none"
  let spellB = if s.b.isSummoner: $s.b.summonSpell else: "none"
  let magesWithdraw = s.a.isSummoner or s.b.isSummoner
  let spiderCastsA = if s.a.summonSpiders: summonCasts[0] else: 0
  let ra = s.a.resources
  let rb = s.b.resources
  doAssert ra.gold.float + ra.wood.float / 2 == ca
  doAssert rb.gold.float + rb.wood.float / 2 == cb
  &"{s.rule},{s.label},{s.a.kind},{s.b.kind},{s.a.count},{s.b.count},{s.a.healers},{s.a.heal},{s.a.upgrade},{s.b.upgrade},{ca:.1f},{cb:.1f},{seed},{mirror},{outcome},{w.tick.float / TickRate.float:.2f},{a.n},{b.n},{a.hp},{b.hp},{healed},{s.a.researchCharge},{s.b.researchCharge},{s.a.soldiers},{s.b.soldiers},{s.a.startingMana},{spidersSummoned[0]},{spidersAlive[0]},{spiderCastsA},{s.b.startingMana},{daemonsSummoned[0]},{daemonsSummoned[1]},{spidersSummoned[1]},{daemonsAlive[0]},{daemonsAlive[1]},{spidersAlive[1]},{summonCasts[1]},{magesAlive[0]},{magesAlive[1]},{magesWithdraw},{spellA},{spellB},{summonCasts[0]},{s.a.infrastructureCharge},{s.b.infrastructureCharge},{ra.gold},{ra.wood},{rb.gold},{rb.wood}" &
    &",{skeletonsSummoned[0]},{skeletonsSummoned[1]},{skeletonsAlive[0]},{skeletonsAlive[1]},{stagedCorpses[0].len},{stagedCorpses[1].len}"

proc observeBattle*(label: string, seed, mirror: int, observe: BattleObserver): string =
  ## Reproduce the exact CSV trial, including spell windup and withdrawal.
  ## The observer may read the world only for the duration of its callback.
  for scenario in scenarios("concrete"):
    if scenario.label == label:
      return scenario.battle(seed, mirror, observe = observe)
  raise newException(ValueError, "Unknown concrete battle: " & label)

const UpgradeStudies = [
  (Archers, KeenflightArrows), (Soldiers, TemperedEdges),
  (Soldiers, RunedPlating), (Archers, RunedPlating),
  (Riders, RunedPlating), (Catapults, RunedPlating),
  (Riders, WindrunnerTraining), (Riders, TemperedEdges)]

proc writeUpgradeBreakEven(output: string, study, tier, first, last, seeds: int,
    previous: JsonNode = nil, complete = false) =
  ## Budget the next research tier. Both sides already own all earlier tiers.
  let (kind, research) = UpgradeStudies[study]
  let price = researchStats(research, tier.int32)
  let unit = unitOf(0, Kinds[kind.ord])
  let unitCost2 = kind.cost2
  let researchCost2 = (2 * price.gold + price.wood).int
  # The historical study capped spend. The matchup poster uses the nearest
  # whole-unit purchase, with half-unit ties rounded up.
  let extra = (researchCost2 + (if previous.isNil: 0 else: unitCost2 div 2)) div unitCost2
  let required = if previous.isNil: (2 * seeds * 3 + 3) div 4 else: seeds + 1
  let totalTrials = 2 * seeds
  let f = open(output, fmWrite)
  defer: f.close()
  for count in first .. last:
    var a = army(kind, count, 0)
    var b = army(kind, count + extra, 0)
    a.levels[research] = tier.int32
    b.levels[research] = tier.int32 - 1
    let scenario = Scenario(rule: "upgrade-break-even",
      label: &"{kind}-{research}-tier{tier}-n{count}", a: a, b: b)
    var wins, draws, timeouts, trials: int
    if not previous.isNil:
      let prefix = previous[count - first]
      doAssert prefix["count"].getInt == count
      wins = prefix["wins"].getInt
      draws = prefix["draws"].getInt
      timeouts = prefix["timeouts"].getInt
      trials = prefix["trials"].getInt
      doAssert trials in 0 .. totalTrials and trials mod 2 == 0
      doAssert min(wins, min(draws, timeouts)) >= 0 and wins + draws + timeouts <= trials
    let completedPairs = trials div 2
    block runTrials:
      if not complete and wins + totalTrials - trials < required: break runTrials
      for seed in completedPairs + 1 .. seeds:
        for mirror in 0 .. 1:
          let outcome = scenario.battle(seed, mirror, outcomeOnly = true)
          inc trials
          case outcome
          of "A": inc wins
          of "draw": inc draws
          of "timeout": inc timeouts
          else: discard
        # Once the target is out of reach, no extra simulation can change a miss.
        if not complete and wins + totalTrials - trials < required: break runTrials
    let row = %*{"unit": $kind, "upgrade": researchName(research), "tier": tier,
      "researchGold": price.gold, "researchWood": price.wood, "unitGold": unit.gold,
      "unitWood": unit.wood, "extraUnits": extra, "count": count, "wins": wins,
      "draws": draws, "timeouts": timeouts, "trials": trials,
      "status": (if wins >= required: "clears" else: "misses")}
    f.writeLine $row
    f.flushFile()
    if not complete and not previous.isNil and wins >= required: break

const BattleCsvHeader =
  "rule,label,a,b,count_a,count_b,healers,healing,upgrade_a,upgrade_b,cost_a,cost_b,seed,mirror,outcome,seconds,left_a,left_b,hp_a,hp_b,healed,research_a,research_b,extra_soldiers_a,extra_soldiers_b,mage_start_mana,spiders_summoned,spiders_alive,spider_casts,mage_start_mana_b,daemons_summoned_a,daemons_summoned_b,spiders_summoned_b,daemons_alive_a,daemons_alive_b,spiders_alive_b,summon_casts_b,mages_alive_a,mages_alive_b,mages_withdraw,summon_spell_a,summon_spell_b,summon_casts_a,infrastructure_a,infrastructure_b,gold_a,wood_a,gold_b,wood_b," &
  "skeletons_a,skeletons_b,live_skeletons_a,live_skeletons_b,corpses_staged_a,corpses_staged_b"

type BattleBatch = object
  firstScenario, endScenario, seedStart, seeds: int

proc trials(batch: BattleBatch): int =
  (batch.endScenario - batch.firstScenario) * batch.seeds * 2

proc scenarioIndex(batch: BattleBatch, trial: int): int =
  batch.firstScenario + trial div (batch.seeds * 2)

proc logScenario(f: File, suite: string, all: seq[Scenario], index: int) =
  f.flushFile()
  echo &"{suite} {index+1}/{all.len}: {all[index].label}"

proc runBattleRange(f: File, suite: string, all: seq[Scenario], batch: BattleBatch,
    first, stop: int, reportProgress: bool) =
  for trial in first ..< stop:
    let
      index = batch.scenarioIndex(trial)
      seed = batch.seedStart + (trial div 2) mod batch.seeds
    f.writeLine battle(all[index], seed, trial mod 2)
    if reportProgress and (trial + 1) mod (batch.seeds * 2) == 0:
      f.logScenario(suite, all, index)

proc runParallelBattles(f: File, suite: string, all: seq[Scenario], batch: BattleBatch,
    jobs: int) =
  ## Each process owns its vision and pathfinding scratch space. The parent
  ## writes only ordered CSV rows, independently of worker completion order.
  let
    total = batch.trials()
    shardSize = min(16, (total - 1) div jobs div 4 + 1)
    shardCount = (total - 1) div shardSize + 1
    temporary = createTempDir("lvd-battles-", "")
    executable = getAppFilename()
  defer: removeDir(temporary)
  var extra: seq[string]
  for argument in commandLineParams():
    if argument.startsWith("--") and not argument.startsWith("--jobs="):
      extra.add argument
  proc shardPath(index: int): string =
    temporary / ($index & ".csv")
  proc launch(index: int): Process =
    let first = index * shardSize
    let range = "--battle-range=" & $first & "," & $min(first + shardSize, total)
    startProcess(executable, args = @[suite, shardPath(index), $batch.seeds,
      $batch.firstScenario, $batch.endScenario, range] & extra, options = {poParentStreams})

  var workers: seq[tuple[index: int, process: Process]]
  defer:
    for worker in workers:
      if worker.process.running: worker.process.terminate()
      discard worker.process.waitForExit()
      worker.process.close()

  let workerCount = min(shardCount, jobs)
  echo &"Running {total} battles on {workerCount} workers"
  for index in 0 ..< workerCount:
    workers.add (index, launch(index))

  var done = newSeq[bool](shardCount)
  var nextLaunch = workers.len
  var nextWrite = 0
  while workers.len > 0:
    var workerFinished = false
    for slot in countdown(workers.high, 0):
      let (index, process) = workers[slot]
      let exitCode = process.peekExitCode()
      if exitCode == -1: continue
      process.close()
      workers.del(slot)
      if exitCode != 0:
        raise newException(IOError, &"Battle shard {index} exited with code {exitCode}")
      done[index] = true
      workerFinished = true
      if nextLaunch < shardCount:
        workers.add (nextLaunch, launch(nextLaunch))
        inc nextLaunch

    while nextWrite < shardCount and done[nextWrite]:
      let first = nextWrite * shardSize
      let stop = min(first + shardSize, total)
      var count = 0
      for row in lines(shardPath(nextWrite)):
        if count == 0:
          if row != BattleCsvHeader:
            raise newException(IOError, "Invalid CSV header in battle shard " & $nextWrite)
        else:
          let trial = first + count - 1
          if trial >= stop:
            raise newException(IOError, "Too many rows in battle shard " & $nextWrite)
          f.writeLine row
          if (trial + 1) mod (batch.seeds * 2) == 0:
            f.logScenario(suite, all, batch.scenarioIndex(trial))
        inc count
      if count != stop - first + 1:
        raise newException(IOError, "Incomplete battle shard " & $nextWrite)
      removeFile(shardPath(nextWrite))
      inc nextWrite
    if not workerFinished: sleep(4)

proc writeBattleSuite(output, suite: string, all: seq[Scenario], batch: BattleBatch,
    range: seq[int], jobs: int) =
  if range.len == 0 and jobs > 1 and batch.trials() > 1:
    let (f, staged) = createTempFile(".lvd-battles-", ".csv", output.absolutePath().parentDir)
    defer: removeFile(staged)
    block:
      defer: f.close()
      f.writeLine BattleCsvHeader
      f.runParallelBattles(suite, all, batch, min(jobs, batch.trials()))
    moveFile(staged, output)
    echo &"Completed {batch.trials()} battles"
    return

  let f = open(output, fmWrite)
  defer: f.close()
  f.writeLine BattleCsvHeader
  if range.len > 0:
    f.runBattleRange(suite, all, batch, range[0], range[1], reportProgress = false)
  elif batch.trials() > 0:
    f.runBattleRange(suite, all, batch, 0, batch.trials(), reportProgress = true)
  else:
    for index in batch.firstScenario ..< batch.endScenario: f.logScenario(suite, all, index)
  if range.len == 0: echo &"Completed {batch.trials()} battles"

when isMainModule:
  var positional: seq[string]
  for argument in commandLineParams():
    if not argument.startsWith("--"): positional.add argument
  if positional.len < 2:
    quit("Usage: balance_rules SUITE OUTPUT.csv [SEEDS=16] [FIRST=0] [END] [--jobs=N]\nSuites: concrete, skeleton-packages, daemon-skeletons, prices, all, stats, tech-costs, field, towers, healers, upgrades, siege-armor, mixed, healer-unlock, spiders, spider-withdrawal, daemons, healer-price, rider-pilot, rider-target, rider-controls\nCSV suites default to all available CPUs. Use --jobs=1 for a serial run.\nPrice study: --healer-sizes=5,15,25 --healer-prices=750,1500,3000 [--new-church]\nAppend repeats without rerunning old seeds: --seed-start=5", 0)
  let suite = positional[0]
  let output = positional[1]
  if suite == "prices":
    writePrices(output)
    quit(0)
  if suite == "tech-costs":
    writeTechCosts(output)
    quit(0)
  if suite == "break-even" or suite == "upgrade-matchup":
    let majority = suite == "upgrade-matchup"
    if positional.len != (if majority: 8 else: 7):
      quit("Usage: balance_rules break-even OUTPUT.jsonl STUDY TIER FIRST LAST SEEDS\n" &
        "       balance_rules upgrade-matchup OUTPUT.jsonl STUDY TIER FIRST LAST SEEDS PREFIX.json [--complete]")
    let study = parseInt(positional[2])
    let tier = parseInt(positional[3])
    let first = parseInt(positional[4])
    let last = parseInt(positional[5])
    let seeds = parseInt(positional[6])
    if study notin 0 .. UpgradeStudies.high or tier notin 1 .. 2 or first < 1 or
        last < first or last > 100 or seeds < 1:
      quit("Invalid upgrade study, tier, count range or seed count")
    let previous = if majority: parseFile(positional[7]) else: nil
    if majority and previous.len != last - first + 1:
      quit("Resume data must include every army size in the search range")
    let complete = majority and "--complete" in commandLineParams()
    writeUpgradeBreakEven(output, study, tier, first, last, seeds, previous, complete)
    quit(0)
  if suite == "stats":
    let f = open(output, fmWrite)
    f.writeLine "kind,upgrade_level,gold,wood,gold_equivalent,basic_tenths,piercing_tenths,armor_tenths,move_milli,cooldown_ticks"
    for kind in [SoldierUnit, ArcherUnit, KnightUnit, CatapultUnit]:
      let s = unitOf(0, kind)
      for upgrade in 0'i32 .. 2'i32:
        var levels: array[ResearchKind, int32]
        for r in [KeenflightArrows, TemperedEdges, RunedPlating, WindrunnerTraining]: levels[r] = upgrade
        let t = passiveUnitStats(0, kind, levels)
        f.writeLine &"{kind},{upgrade},{s.gold},{s.wood},{s.gold.float + s.wood.float / 2:.1f},{t.basicTenths},{t.piercingTenths},{t.armorTenths},{unitMoveMilliTiles(kind, cavalryLevel = upgrade)},{t.cooldownTicks}"
    f.close()
    quit(0)
  let seeds = if positional.len >= 3: parseInt(positional[2])
    elif suite == "healer-price": 4 else: 16
  let seedStart = studyInts("--seed-start=", @[1])[0]
  doAssert seeds >= 0 and seedStart > 0
  let all = scenarios(suite)
  let startIndex = if positional.len >= 4: clamp(parseInt(positional[3]), 0, all.len) else: 0
  let endIndex = if positional.len >= 5: clamp(parseInt(positional[4]), startIndex, all.len) else: all.len
  doAssert all.len > 0
  var seen: HashSet[string]
  for s in all:
    doAssert s.label notin seen
    seen.incl s.label
    doAssert s.a.count > 0 and s.b.count > 0
    doAssert (s.a.kind notin {Mages, Necrolytes} or
      (s.rule in ["spider-summoners", "daemon-spiders", "daemon-towers", "daemon-skeletons"] and
        s.a.kind == Mages and s.a.isSummoner) or
      (s.rule == "skeleton-summoners" and s.a.kind == Necrolytes and s.a.corpses > 0)) and
      (s.b.kind notin {Mages, Necrolytes} or
       (s.rule == "daemon-spiders" and s.b.kind == Mages and s.b.summonSpiders) or
       (s.rule == "daemon-skeletons" and s.b.kind == Necrolytes and s.b.corpses > 0)),
      "Casters belong in support/summoning studies, not pure combat armies"
  let batch = BattleBatch(firstScenario: startIndex, endScenario: endIndex, seedStart: seedStart, seeds: seeds)
  let range = studyInts("--battle-range=", @[])
  if range.len > 0 and (range.len != 2 or range[0] < 0 or
      range[1] < range[0] or range[1] > batch.trials()):
    quit("Invalid battle range")
  let jobs = studyInts("--jobs=", @[max(1, countProcessors())])[0]
  if jobs < 1: quit("--jobs must be positive")
  writeBattleSuite(output, suite, all, batch, range, jobs)
