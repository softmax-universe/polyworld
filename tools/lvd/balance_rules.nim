## Read-only balance audit: gold-equivalent = gold + wood / 2.
## nim c -d:headless --out:tmp/lvd_rules tools/lvd/balance_rules.nim
## tmp/lvd_rules all tmp/lvd-rules.csv 16
## tmp/lvd_rules stats tmp/lvd-rule-stats.csv
## python3 tools/lvd/balance_rules_report.py tmp/lvd-rules.csv tmp/lvd-rules.html --stats tmp/lvd-rule-stats.csv
## 16 seeds, mirrored owners, 180-second limit, no timeout counted as a win.
## Research is unlocked before combat except explicitly charged unlock studies.
## All Necrolytes auto-heal; heal-off support rows are diagnostic controls only.
## Pure combat excludes mages and Necrolytes; explicit summoner/healer suites
## measure their support roles. Full mages start at 255 mana, fresh ones at 85.
## Adjacent whole-unit counts bracket non-integral equal-resource opponents.
## Completed scenarios flush independently; FIRST/END support parallel batches.
import std/[os, strutils, strformat, sets]
import polyworld/rngs
import ../../games/light_vs_dark/tests/[trafficfixture, constructionfixture]
import cost_analysis
import ../../games/light_vs_dark/passiveresearch

type
  Force = enum
    Soldiers, Archers, Riders, Catapults, Spiders, Mages, Necrolytes, GuardTowers, CannonTowers
  Army = object
    kind: Force
    count, healers, soldiers, tier, researchCharge: int
    heal: bool
    summonSpiders: bool
    startingMana: int32
    levels: array[ResearchKind, int32]
  Scenario = object
    rule, label: string
    a, b: Army

const Kinds = [SoldierUnit, ArcherUnit, KnightUnit, CatapultUnit, SpiderUnit, MageUnit, ClericUnit]
proc cost2(f: Force): int =
  if f <= Necrolytes:
    let s = unitOf(0, Kinds[f.ord])
    return (2 * s.gold + s.wood).int
  let s = BuildingTable[TowerBuilding]
  let u = towerUpgradeStats(if f == GuardTowers: GuardTowerUpgrade else: CannonTowerUpgrade)
  (2 * (s.gold + u.gold) + s.wood + u.wood).int

proc army(f: Force, count, tier: int, healers = 0, heal = false): Army =
  result = Army(kind: f, count: count, healers: healers, tier: tier, heal: heal)
  for r in [KeenflightArrows, TemperedEdges, RunedPlating, WindrunnerTraining]:
    result.levels[r] = tier.int32
  if healers > 0: result.levels[FleshBindResearch] = 1

proc bracket(numerator, denominator: int): seq[int] =
  result.add numerator div denominator
  if numerator mod denominator != 0: result.add (numerator + denominator - 1) div denominator

proc scenarios(suite: string): seq[Scenario] =
  if suite == "all":
    for base in ["field", "towers", "healers", "upgrades", "siege-armor", "mixed", "healer-unlock", "spiders"]:
      result.add scenarios(base)
    return
  if suite == "spiders":
    for tier in 0 .. 2:
      for opponent in [Soldiers, Archers, Catapults, Riders]:
        result.add Scenario(rule: "spider-numbers", label: &"spiders4-vs-{opponent}4-t{tier}",
          a: army(Spiders, 4, tier), b: army(opponent, 4, tier))
        let research = researchStats(SpidersResearch, 1)
        let charge = (2 * research.gold + research.wood).int
        for mana in [CasterMaxMana, CasterStartingMana]:
          for count in bracket(4 * Mages.cost2 + charge, opponent.cost2):
            var a = army(Mages, 4, tier)
            a.researchCharge = charge div 2
            a.levels[SpidersResearch] = 1
            a.summonSpiders = true
            a.startingMana = mana
            result.add Scenario(rule: "spider-summoners", label: &"mana{mana}-mages4-vs-{opponent}{count}-t{tier}",
              a: a, b: army(opponent, count, tier))
  if suite == "healer-unlock":
    for tier in 0 .. 2:
      # Amortize the first healing unlock over a large 1:5 support army.
      for n in [35, 50]:
        let h = n div 5
        let charge = researchStats(FleshBindResearch, 1).gold.int
        for count in bracket(n * Archers.cost2 + h * Necrolytes.cost2 + 2 * charge, Archers.cost2):
          var a = army(Archers, n, tier, h, true)
          a.researchCharge = charge
          result.add Scenario(rule: "healer-unlock", label: &"a{n}-h{h}-vs{count}-t{tier}", a: a, b: army(Archers, count, tier))
  if suite == "mixed":
    for tier in 0 .. 2:
      for scale in [1, 2]:
        let a = 4 * scale
        let s = 5 * scale
        let cost = a * Archers.cost2 + s * Soldiers.cost2
        for opponent in [Soldiers, Archers]:
          for count in bracket(cost, opponent.cost2):
            var mixed = army(Archers, a, tier)
            mixed.soldiers = s
            result.add Scenario(rule: "mixed-army", label: &"a{a}-s{s}-vs{opponent}{count}-t{tier}",
              a: mixed, b: army(opponent, count, tier))
  if suite == "field":
    for tier in 0 .. 2:
      for n in [7, 17]:
        for multiple in 1 .. 3:
          for count in bracket(n * Archers.cost2 * multiple, Soldiers.cost2):
            result.add Scenario(rule: "archers-soldiers", label: &"{multiple}x-t{tier}-a{n}-s{count}",
              a: army(Archers, n, tier), b: army(Soldiers, count, tier))
      for budget in [4400, 8800]:
        for f in [Soldiers, Archers, Riders]:
          result.add Scenario(rule: "units-catapult", label: &"{f}-{budget}-t{tier}",
            a: army(f, 2*budget div f.cost2, tier), b: army(Catapults, 2*budget div Catapults.cost2, tier))
      for n in [5, 10]:
        for count in bracket(n * Riders.cost2, Archers.cost2):
          result.add Scenario(rule: "riders-archers", label: &"r{n}-a{count}-t{tier}",
            a: army(Riders, n, tier), b: army(Archers, count, tier))
    for n in [7, 15]:
      for research in [2250, 4500]:
        for count in bracket(n * Archers.cost2 + 2 * research, Riders.cost2):
          var a = army(Archers, n, 2)
          a.researchCharge = research
          if research == 2250: a.levels[RunedPlating] = 0
          result.add Scenario(rule: "upgraded-archers-base-riders", label: &"a{n}-r{count}-research{research}",
            a: a, b: army(Riders, count, 0))
  if suite == "towers":
    for tier in 0 .. 2:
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
                  label: &"{f}-{tower}-x{multiple}-scale{scale}-t{tier}-n{units}",
                  a: army(f, units, tier), b: army(tower, count, tier))
  if suite == "healers":
    for tier in 0 .. 2:
      for f in [Soldiers, Archers, Riders, Catapults]:
        for n in [5, 15]:
          let h = n div 5
          for extra in bracket(h * Necrolytes.cost2, f.cost2):
            for healing in [false, true]:
              result.add Scenario(rule: "healer-value", label: &"{f}-n{n}-h{h}-extra{extra}-t{tier}-heal{healing}",
                a: army(f, n, tier, h, healing), b: army(f, n + extra, tier))
  if suite in ["upgrades", "siege-armor"]:
    for f in (if suite == "siege-armor": @[Catapults] else: @[Soldiers, Archers, Riders]):
      let weapon = if f == Archers: KeenflightArrows else: TemperedEdges
      for r in (if f == Catapults: @[RunedPlating] elif f == Riders: @[weapon, RunedPlating, WindrunnerTraining] else: @[weapon, RunedPlating]):
        for tier in 1 .. 2:
          for n in [15, 30]:
            let research = researchStats(r, tier.int32).gold.int
            for extra in bracket(2 * research, f.cost2):
              var a = army(f, n, 0)
              var b = army(f, n + extra, 0)
              a.levels[r] = tier.int32
              a.researchCharge = research
              b.levels[r] = (tier - 1).int32
              result.add Scenario(rule: "upgrade-value", label: &"{f}-{r}-tier{tier}-n{n}-extra{extra}", a: a, b: b)

proc battle(s: Scenario, seed, mirror: int): string =
  let w = trafficFixture(0, "open").world
  w.protectArenaHalls()
  w.rng = initRng(seed.int32)
  var ids: array[2, seq[int32]]
  var medics: seq[Unit]
  var summoners: seq[Unit]
  var spidersSummoned, spiderCasts: int
  let armies = [s.a, s.b]
  for side in 0 .. 1:
    let owner = (side xor mirror).int32
    let a = armies[side]
    w.players[owner].researchLevels = a.levels
    if a.kind == Necrolytes: w.players[owner].researchLevels[FleshBindResearch] = 1
    for rank in 0 ..< a.count:
      if a.kind <= Necrolytes:
        let lane = if a.summonSpiders: (rank * 3 - 4).int32
          else: (rank mod 7 - min(6, a.count - 1) div 2).int32
        let depth = (rank div 7).int32
        let x = if owner == 0: 28 - depth else: 52 + depth
        let id = w.spawnUnit(owner, Kinds[a.kind.ord], tile2(x, 40 + lane))
        let u = w.units[w.unitIndex(id)]
        u.body.facing = if owner == 0: FixedZero else: FixedPi
        u.autoHeal = a.kind == Necrolytes
        u.autoRaise = false
        u.selfPreservation = true
        if a.summonSpiders:
          u.mana = a.startingMana
          u.holdFire = true
          summoners.add u
        ids[side].add id
      else:
        let x = if owner == 0: 28'i32 else: 51'i32
        let y = 40 - ((a.count - 1) * 3 div 2).int32 + rank.int32 * 3
        ids[side].add w.addFixtureBuilding(owner, TowerBuilding, x, y,
          if a.kind == GuardTowers: GuardTowerUpgrade else: CannonTowerUpgrade)
    for rank in 0 ..< a.soldiers:
      let lane = (rank mod 7 - min(6, a.soldiers - 1) div 2).int32
      let depth = (rank div 7).int32
      let x = if owner == 0: 30 + depth else: 50 - depth
      let id = w.spawnUnit(owner, SoldierUnit, tile2(x, 40 + lane))
      let u = w.units[w.unitIndex(id)]
      u.body.facing = if owner == 0: FixedZero else: FixedPi
      ids[side].add id
    for rank in 0 ..< a.healers:
      let x = if owner == 0: 25'i32 else: 55'i32
      let id = w.spawnUnit(owner, ClericUnit, tile2(x, 40 + rank.int32 - a.healers.int32 div 2))
      let u = w.units[w.unitIndex(id)]
      u.body.facing = if owner == 0: FixedZero else: FixedPi
      u.autoHeal = a.heal
      u.autoRaise = false
      doAssert u.mana == CasterStartingMana
      ids[side].add id
      medics.add u
  w.rebuildVision()
  for side in 0 .. 1:
    for id in ids[side]:
      if id.isUnitId and not armies[side].summonSpiders:
        let owner = (side xor mirror).int32
        doAssert w.applyAttackMove(owner, id, if owner == 0: 58 else: 22, 40)
  proc spiderOrders(world: World) =
    if world.tick mod 12 != 0: return
    for caster in summoners:
      if caster.hp <= 0 or caster.state == UnitDying: continue
      let before = world.units.len
      let mana = caster.mana
      if world.applyCast(caster.owner, caster.id, SpidersSpell.ord.int32):
        inc spiderCasts
        let added = world.units.len - before
        doAssert added in 1 .. 4
        doAssert mana - caster.mana == added.int32 * spellMana(SpidersSpell)
        for i in before ..< world.units.len:
          let spider = world.units[i]
          doAssert spider.kind == SpiderUnit and spider.owner == caster.owner
          ids[0].add spider.id
          inc spidersSummoned
          doAssert world.applyAttackMove(spider.owner, spider.id, if spider.owner == 0: 58 else: 22, 40)
    # Mages are mobile producers: preserve mana and stay three tiles behind
    # their live spiders, retreating from nearby melee when no screen remains.
    for rank, caster in summoners:
      if caster.hp <= 0 or caster.state == UnitDying: continue
      var sx, sy, n: int32
      var nearest: Unit
      var distance = int32.high
      for u in world.units:
        if u.hp <= 0 or u.state == UnitDying: continue
        if u.owner == caster.owner and u.kind == SpiderUnit:
          sx += u.tile.x.int32
          sy += u.tile.y.int32
          inc n
        elif u.owner != caster.owner and world.unitVisible(caster.owner, u):
          let d = chebyshev(caster.tile, u.tile)
          if d < distance:
            distance = d
            nearest = u
      var x = caster.tile.x.int32
      var y = caster.tile.y.int32
      if nearest != nil and distance <= 4:
        x += 3 * cmp(caster.tile.x, nearest.tile.x).int32
        y += 3 * cmp(caster.tile.y, nearest.tile.y).int32
      elif n > 0:
        x = sx div n + (if caster.owner == 0: -3 else: 3)
        y = sy div n + rank.int32 * 2 - 3
      x = clamp(x, 12'i32, 67'i32)
      y = clamp(y, 12'i32, 67'i32)
      if chebyshev(caster.tile, tile2(x, y)) > 1 and world.terrainOpen(x, y):
        discard world.applyMove(caster.owner, caster.id, x, y)
  proc decide(world: World) =
    world.spiderOrders()
    costMicro(world)
  if summoners.len > 0:
    w.spiderOrders()
    doAssert spidersSummoned == summoners.len * (s.a.startingMana div spellMana(SpidersSpell)).int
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
  while not w.over and w.tick < 180 * TickRate and a.n > 0 and b.n > 0:
    if summoners.len > 0: w.tickWorld(decide)
    else: w.tickWorld(costMicro)
    a = remaining(0)
    b = remaining(1)
  doAssert not w.over or a.n == 0 or b.n == 0, "Premature economic victory: " & s.label
  var healed = 0
  for u in medics: healed += u.healingDoneHp
  if not s.a.heal: doAssert healed == 0
  var spidersAlive: int
  for u in w.units:
    if u.owner == mirror.int32 and u.kind == SpiderUnit and u.hp > 0 and u.state != UnitDying:
      inc spidersAlive
  let outcome = if a.n == 0 and b.n == 0: "draw" elif b.n == 0: "A" elif a.n == 0: "B" else: "timeout"
  let ca = (s.a.count * s.a.kind.cost2 + s.a.healers * Necrolytes.cost2 + s.a.soldiers * Soldiers.cost2).float / 2 + s.a.researchCharge.float
  let cb = (s.b.count * s.b.kind.cost2 + s.b.healers * Necrolytes.cost2 + s.b.soldiers * Soldiers.cost2).float / 2 + s.b.researchCharge.float
  &"{s.rule},{s.label},{s.a.kind},{s.b.kind},{s.a.count},{s.b.count},{s.a.healers},{s.a.heal},{s.a.tier},{s.b.tier},{ca:.1f},{cb:.1f},{seed},{mirror},{outcome},{w.tick.float / TickRate.float:.2f},{a.n},{b.n},{a.hp},{b.hp},{healed},{s.a.researchCharge},{s.b.researchCharge},{s.a.soldiers},{s.b.soldiers},{s.a.startingMana},{spidersSummoned},{spidersAlive},{spiderCasts}"

when isMainModule:
  if paramCount() < 2:
    quit("Usage: balance_rules SUITE OUTPUT.csv [SEEDS=16] [FIRST=0] [END]\nSuites: all, stats, field, towers, healers, upgrades, siege-armor, mixed, healer-unlock, spiders", 0)
  let suite = paramStr(1)
  let output = paramStr(2)
  if suite == "stats":
    let f = open(output, fmWrite)
    f.writeLine "kind,tier,gold,wood,gold_equivalent,basic_tenths,piercing_tenths,armor_tenths,move_milli,cooldown_ticks"
    for kind in [SoldierUnit, ArcherUnit, KnightUnit, CatapultUnit]:
      let s = unitOf(0, kind)
      for tier in 0'i32 .. 2'i32:
        var levels: array[ResearchKind, int32]
        for r in [KeenflightArrows, TemperedEdges, RunedPlating, WindrunnerTraining]: levels[r] = tier
        let t = passiveUnitStats(0, kind, levels)
        f.writeLine &"{kind},{tier},{s.gold},{s.wood},{s.gold.float + s.wood.float / 2:.1f},{t.basicTenths},{t.piercingTenths},{t.armorTenths},{unitMoveMilliTiles(kind, cavalryLevel = tier)},{t.cooldownTicks}"
    f.close()
    quit(0)
  let seeds = if paramCount() >= 3: parseInt(paramStr(3)) else: 16
  let all = scenarios(suite)
  let startIndex = if paramCount() >= 4: parseInt(paramStr(4)) else: 0
  let endIndex = if paramCount() >= 5: parseInt(paramStr(5)) else: all.len
  doAssert all.len > 0
  var seen: HashSet[string]
  for s in all:
    doAssert s.label notin seen
    seen.incl s.label
    doAssert s.a.count > 0 and s.b.count > 0
    doAssert (s.a.kind notin {Mages, Necrolytes} or
      (s.rule == "spider-summoners" and s.a.kind == Mages and s.a.count == 4 and s.a.summonSpiders)) and
      s.b.kind notin {Mages, Necrolytes},
      "Casters belong in support/summoning studies, not pure combat armies"
  let f = open(output, fmWrite)
  f.writeLine "rule,label,a,b,count_a,count_b,healers,healing,tech_a,tech_b,cost_a,cost_b,seed,mirror,outcome,seconds,left_a,left_b,hp_a,hp_b,healed,research_a,research_b,extra_soldiers_a,extra_soldiers_b,mage_start_mana,spiders_summoned,spiders_alive,spider_casts"
  for i, s in all:
    if i < startIndex or i >= endIndex: continue
    for seed in 1 .. seeds:
      for mirror in 0 .. 1: f.writeLine battle(s, seed, mirror)
    f.flushFile()
    echo &"{suite} {i+1}/{all.len}: {s.label}"
  f.close()
  echo &"Completed {(min(endIndex, all.len) - startIndex) * seeds * 2} battles"
