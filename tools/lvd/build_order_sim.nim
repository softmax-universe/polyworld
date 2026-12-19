## Measures planned LvD openings with real commands and a stock game start.
## nim c -d:headless --out:build/lvd_build_sim tools/lvd/build_order_sim.nim
## build/lvd_build_sim PLANS.json RESULTS.json
import std/[algorithm, json, sequtils, sets, strutils, tables]
import ../../games/light_vs_dark/[content, maps, sim]

const
  Seat = LightPlayer
  DefaultLimit = 900
  BuildSearchRadius = 16'i32
  WoodSearchRadius = 22'i32
  BuildTravelLimit = 12 * TickRate
  SummonRallyRadius = 8'i32

type
  Job = enum
    Gold = "gold", Wood = "wood", ExpansionGold = "expansionGold"
  ActionKind = enum
    Build = "build", Train = "train", Research = "research",
    Upgrade = "upgrade", Cast = "cast"
  Action = object
    kind: ActionKind
    item: string
    value, count, casterIndex: int
    issued: bool
    builder, issuedTick: int32
    site: Tile2
  Transfer = object
    tick: int32
    goldWorkers: int
  Opening = object
    world: World
    hall, mine: Building
    expansionMines: array[2, Building]
    expansionMineSplit: array[2, int]
    expansionAssignments: Table[int32, int]
    expansionArrivals: HashSet[int32]
    goldByMine: Table[int32, int64]
    expansionScout: int32
    expansionScoutTick: int32
    expansion: bool
    expansionWorkers, expandGoldWorkers, expandedFromMain: int
    actions: seq[Action]
    jobs: Table[int32, Job]
    summonRallies: Table[int32, Tile2]
    pendingSummons: seq[tuple[caster: Unit, mana: int32]]
    events: JsonNode
    seenUnits, seenBuildings, seenUpgrades, woodScouts: HashSet[int32]
    seenResearch: array[ResearchKind, int32]
    initialGoldWorkers: int
    workerRally: seq[Job]
    builderResource: Job
    nextRally: int
    peonJobs: Table[int32, seq[Job]]
    strict, earliestCast, reassignWhenFunded: bool
    trainingQueueLimit: int
    transfers: seq[Transfer]
    nextTransfer: int
    goldAfterWood: int
    woodWaypoint: Tile2
  Target = object
    actionKind: ActionKind
    value, count: int

proc jsonInt(node: JsonNode, key: string, fallback: int): int =
  if node.hasKey(key): node[key].getInt else: fallback

proc jsonBool(node: JsonNode, key: string, fallback: bool): bool =
  if node.hasKey(key): node[key].getBool else: fallback

proc jsonField(node: JsonNode, key: string): JsonNode =
  if node.hasKey(key): node[key] else: newJNull()

proc seconds(ticks: int32): float = ticks.float / TickRate.float

proc distanceTo(tile, origin: Tile2, size: Footprint): int32 =
  let
    x = clamp(tile.x.int32, origin.x.int32, origin.x.int32 + size.width - 1)
    y = clamp(tile.y.int32, origin.y.int32, origin.y.int32 + size.depth - 1)
  octileDistance(tile.x.int32, tile.y.int32, x, y)

proc doingBuild(unit: Unit): bool = unit.state in {UnitToBuild, UnitBuilding}

proc workforce(opening: Opening): tuple[gold, expansionGold, wood, builders: int] =
  for unit in opening.world.units:
    if unit.owner != Seat or unit.kind != PeonUnit or unit.hp <= 0:
      continue
    if unit.doingBuild: inc result.builders
    elif unit.id in opening.jobs:
      case opening.jobs[unit.id]
      of Gold: inc result.gold
      of Wood: inc result.wood
      of ExpansionGold: inc result.expansionGold

proc record(opening: var Opening, kind, item: string,
    additions = newJObject()) =
  let
    w = opening.world
    workers = opening.workforce()
  var event = %*{
    "tick": w.tick, "second": w.tick.seconds, "kind": kind, "item": item,
    "goldWorkers": workers.gold + workers.expansionGold, "mainGoldWorkers": workers.gold,
    "expansionGoldWorkers": workers.expansionGold, "woodWorkers": workers.wood,
    "builders": workers.builders, "gold": w.players[Seat].gold,
    "wood": w.players[Seat].wood
  }
  for key, value in additions.pairs:
    event[key] = value
  opening.events.add event

proc nextTree(opening: Opening, worker: Unit): int32 =
  let
    w = opening.world
    side = w.map.side
    center = opening.hall.origin
  var best = high(int32)
  result = -1
  for y in max(0'i32, center.y.int32 - WoodSearchRadius) ..
      min(side - 1, center.y.int32 + WoodSearchRadius):
    for x in max(0'i32, center.x.int32 - WoodSearchRadius) ..
        min(side - 1, center.x.int32 + WoodSearchRadius):
      let index = w.map.tileIndex(x, y)
      if w.treeWood[index] <= 0 or not w.explored(Seat, x, y): continue
      let tile = tile2(x, y)
      let approach = w.approachTile(tile, (1'i32, 1'i32), worker.tile, worker.id)
      if approach == NoTile: continue
      let depotId = w.nearestDropOff(Seat, approach, true)
      let depotIndex = w.buildingIndex(depotId)
      if depotIndex < 0: continue
      let depot = w.buildings[depotIndex]
      var score = 2 * worker.tile.distanceTo(tile, (1'i32, 1'i32)) +
        3 * approach.distanceTo(depot.origin, depot.footprint)
      for other in w.units:
        if other != worker and other.owner == Seat and
            other.state in {UnitToTree, UnitChopping, UnitToDropWood, UnitDepositWood}:
          if other.targetTile == tile: score += 16 * 10
          elif chebyshev(other.targetTile, tile) <= 1: score += 3 * 10
      if score < best:
        best = score
        result = index

proc expansionHall(opening: Opening): Building =
  for building in opening.world.buildings:
    if building.owner == Seat and building.kind == TownHallBuilding and
        building.id != opening.hall.id and building.state == BuildingComplete and
        building.hp > 0:
      return building

proc expansionAssignment(opening: var Opening, worker: Unit): int =
  if worker.id notin opening.expansionAssignments:
    var assigned: array[2, int]
    for index in opening.expansionAssignments.values: inc assigned[index]
    let split = opening.expansionMineSplit
    let index = if assigned[0] * split[1] <= assigned[1] * split[0]: 0 else: 1
    opening.expansionAssignments[worker.id] = index
  opening.expansionAssignments[worker.id]

proc harvest(opening: var Opening, worker: Unit, job: Job, announce: bool): bool =
  let w = opening.world
  let target = case job
    of Gold: opening.mine.id
    of Wood: opening.nextTree(worker)
    of ExpansionGold: opening.expansionMines[opening.expansionAssignment(worker)].id
  if target < 0:
    if job != Wood: return false
    opening.jobs[worker.id] = job
    if worker.id notin opening.woodScouts:
      let x = opening.woodWaypoint.x.int32 + worker.id mod 5 - 2
      let y = opening.woodWaypoint.y.int32
      if w.applyMove(Seat, worker.id, x, y):
        opening.woodScouts.incl worker.id
        opening.record("scout", "wood", %*{"worker": worker.id, "x": x, "y": y})
    return false
  if not w.applyHarvest(Seat, worker.id, target, int32(job == Wood)):
    return false
  let wasScouting = worker.id in opening.woodScouts
  opening.woodScouts.excl worker.id
  opening.jobs[worker.id] = job
  if announce or wasScouting:
    let side = w.map.side
    let tile = if job == Wood: tile2(target mod side, target div side)
      else: w.buildings[w.buildingIndex(target)].origin
    opening.record("gather", $job,
      %*{"worker": worker.id, "x": tile.x, "y": tile.y, "target": target})
  true

proc summaryCounts(w: World): tuple[
    units: array[UnitKind, int], buildings: array[BuildingKind, int],
    upgrades: array[TowerUpgrade, int]] =
  for unit in w.units:
    if unit.owner == Seat and unit.hp > 0 and unit.state != UnitDying:
      inc result.units[unit.kind]
  for b in w.buildings:
    if b.owner == Seat and b.hp > 0 and b.state == BuildingComplete:
      inc result.buildings[b.kind]
      if b.kind == TowerBuilding:
        inc result.upgrades[b.towerUpgrade]

proc observe(opening: var Opening) =
  let w = opening.world
  for unit in w.units:
    if unit.owner != Seat or unit.hp <= 0 or unit.id in opening.seenUnits: continue
    opening.seenUnits.incl unit.id
    opening.record(if unit.kind.isSummon: "summoned" else: "trained",
      $unit.kind, %*{"entity": unit.id})
    if unit.kind == PeonUnit:
      var source = NoEntity
      var nearest = high(int32)
      for building in w.buildings:
        if building.id notin opening.peonJobs or opening.peonJobs[building.id].len == 0:
          continue
        let distance = unit.tile.distanceTo(building.origin, building.footprint)
        if distance < nearest:
          nearest = distance
          source = building.id
      if source == NoEntity:
        raise newException(ValueError, "Produced Peon has no recorded training order")
      let job = opening.peonJobs[source][0]
      opening.peonJobs[source].delete(0)
      discard opening.harvest(unit, job, true)
  for unit in w.units:
    if unit.owner == Seat and unit.id in opening.expansionAssignments and
        unit.state == UnitInMine and unit.id notin opening.expansionArrivals:
      opening.expansionArrivals.incl unit.id
      opening.record("mineEntered", "expansionGold", %*{"worker": unit.id, "target": unit.sourceId})
  for building in w.buildings:
    if building.owner != Seat or building.state != BuildingComplete: continue
    if building.id notin opening.seenBuildings:
      opening.seenBuildings.incl building.id
      opening.record("built", $building.kind,
        %*{"entity": building.id, "x": building.origin.x, "y": building.origin.y})
    if building.towerUpgrade != NoTowerUpgrade and building.id notin opening.seenUpgrades:
      opening.seenUpgrades.incl building.id
      opening.record("upgraded", $building.towerUpgrade, %*{"entity": building.id})
  for kind in ResearchKind:
    let level = w.researchLevel(Seat, kind)
    if level > opening.seenResearch[kind]:
      opening.seenResearch[kind] = level
      opening.record("researched", $kind, %*{"level": level})

proc woodStillNeeded(opening: Opening): int32 =
  let w = opening.world
  for action in opening.actions:
    case action.kind
    of Build:
      if not action.issued:
        result += BuildingTable[BuildingKind(action.value)].wood
      elif action.builder != NoEntity:
        let index = w.unitIndex(action.builder)
        if index >= 0:
          let u = w.units[index]
          if u.hasBuildPlan and u.targetTile == action.site and not u.buildPlanPaid:
            result += BuildingTable[BuildingKind(action.value)].wood
    of Train:
      if not action.issued: result += unitOf(Seat, UnitKind(action.value)).wood
    of Upgrade:
      if not action.issued: result += towerUpgradeStats(TowerUpgrade(action.value)).wood
    of Research, Cast: discard

proc maintainHarvest(opening: var Opening) =
  let w = opening.world
  var targetGold = -1
  while opening.nextTransfer < opening.transfers.len and
      opening.transfers[opening.nextTransfer].tick <= w.tick:
    inc opening.nextTransfer
  if opening.nextTransfer > 0:
    targetGold = opening.transfers[opening.nextTransfer - 1].goldWorkers
  var assignedGold = 0
  for job in opening.jobs.values:
    if job == Gold: inc assignedGold
  if opening.reassignWhenFunded and w.players[Seat].wood >= opening.woodStillNeeded():
    targetGold = max(assignedGold, opening.goldAfterWood)
  let expansionReady = opening.expandGoldWorkers > 0 and opening.expansionHall().id != NoEntity
  for worker in w.units:
    if worker.owner != Seat or worker.kind != PeonUnit or worker.hp <= 0 or
        worker.id notin opening.jobs or worker.doingBuild or worker.isInsideBuilding or
        worker.id == opening.expansionScout:
      continue
    let job = opening.jobs[worker.id]
    if expansionReady and opening.expandedFromMain < opening.expandGoldWorkers and
        job == Gold and worker.carryGold == 0 and worker.carryWood == 0:
      if opening.harvest(worker, ExpansionGold, true):
        inc opening.expandedFromMain
        dec assignedGold
        continue
    # Finish carrying an existing load before switching, and avoid abandoning
    # a partly chopped tree during an automatic gold transfer.
    if targetGold >= 0 and worker.carryGold == 0 and worker.carryWood == 0 and
        worker.state notin {UnitChopping, UnitDepositGold, UnitDepositWood}:
      if assignedGold < targetGold and job == Wood:
        if opening.harvest(worker, Gold, true): inc assignedGold
      elif assignedGold > targetGold and job == Gold:
        if opening.harvest(worker, Wood, true): dec assignedGold
    if worker.id in opening.woodScouts:
      if w.tick mod 6 == 0:
        discard opening.harvest(worker, Wood, false)
    elif worker.state == UnitIdle and (not worker.orderFailed or w.tick mod TickRate == 0):
      discard opening.harvest(worker, opening.jobs[worker.id], false)

proc buildSite(opening: Opening, builder: Unit, kind: BuildingKind): Tile2 =
  let
    w = opening.world
    size = BuildingTable[kind].footprint
    hall = opening.hall
    mine = opening.mine
    hallEast = hall.origin.x.int32 + hall.footprint.width
    corridorFrom = min(hallEast, mine.origin.x.int32 + mine.footprint.width)
    corridorTo = max(hallEast, mine.origin.x.int32 + mine.footprint.width)
  result = NoTile
  var best = high(int32)
  var trees: seq[Tile2]
  if kind == LumberMillBuilding:
    for y in max(0'i32, hall.origin.y.int32 - WoodSearchRadius) ..
        min(w.map.side - 1, hall.origin.y.int32 + WoodSearchRadius):
      for x in max(0'i32, hall.origin.x.int32 - WoodSearchRadius) ..
          min(w.map.side - 1, hall.origin.x.int32 + WoodSearchRadius):
        if w.treeWood[w.map.tileIndex(x, y)] > 0 and w.explored(Seat, x, y):
          trees.add tile2(x, y)
  for y in hall.origin.y.int32 - BuildSearchRadius .. hall.origin.y.int32 + BuildSearchRadius:
    for x in hall.origin.x.int32 - BuildSearchRadius .. hall.origin.x.int32 + BuildSearchRadius:
      if not w.map.inGrid(x, y) or not w.explored(Seat, x, y): continue
      # Leave space for trained units and loaded workers to exit the Town Hall,
      # especially on the frequently used right-hand route to the opening mine.
      if x + size.width > hall.origin.x.int32 - 1 and x < hallEast + 1 and
          y + size.depth > hall.origin.y.int32 - 1 and
          y < hall.origin.y.int32 + hall.footprint.depth + 1:
        continue
      if x + size.width > corridorFrom and x < corridorTo and
          y + size.depth > min(hall.origin.y.int32, mine.origin.y.int32) - 1 and
          y < max(hall.origin.y.int32 + hall.footprint.depth,
            mine.origin.y.int32 + mine.footprint.depth) + 1:
        continue
      let tile = tile2(x, y)
      var score = 3 * builder.tile.distanceTo(tile, size) +
        tile.distanceTo(hall.origin, hall.footprint)
      if trees.len > 0:
        var distance = high(int32)
        for tree in trees:
          distance = min(distance, tree.distanceTo(tile, size))
        score += 7 * distance
      if score >= best or not w.canPlanBuildAt(Seat, builder.id, kind.ord.int32, x, y):
        continue
      best = score
      result = tile

proc chooseBuilder(opening: Opening): Unit =
  var best = high(int32)
  for worker in opening.world.units:
    if worker.owner != Seat or worker.kind != PeonUnit or worker.hp <= 0 or
        worker.id == opening.expansionScout or worker.doingBuild or
        worker.isInsideBuilding or worker.carryGold != 0 or worker.carryWood != 0 or
        opening.jobs.getOrDefault(worker.id) == ExpansionGold:
      continue
    var score = worker.tile.distanceTo(opening.hall.origin, opening.hall.footprint)
    if opening.jobs.getOrDefault(worker.id) != opening.builderResource:
      score += 200
    if score < best:
      best = score
      result = worker

proc scoutExpansion(opening: var Opening) =
  if opening.expansionScout != NoEntity: return
  let
    w = opening.world
    worker = opening.chooseBuilder()
    first = opening.expansionMines[0].origin
    second = opening.expansionMines[1].origin
  if worker == nil or opening.expansionMines[0].id == NoEntity: return
  let x = (first.x.int32 + second.x.int32) div 2 + 1
  let y = (first.y.int32 + second.y.int32) div 2 + 1
  if w.applyMove(Seat, worker.id, x, y):
    opening.expansionScout = worker.id
    opening.record("scout", "expansion", %*{"worker": worker.id, "x": x, "y": y})

proc expansionSite(opening: Opening, worker: Unit): Tile2 =
  let
    w = opening.world
    first = opening.expansionMines[0]
    second = opening.expansionMines[1]
    centerX = (first.origin.x.int32 + second.origin.x.int32) div 2
    centerY = (first.origin.y.int32 + second.origin.y.int32) div 2
    size = BuildingTable[TownHallBuilding].footprint
  result = NoTile
  if not w.buildingVisible(Seat, first) or not w.buildingVisible(Seat, second):
    return
  var best = high(int64)
  for y in centerY - 6 .. centerY + 7:
    for x in centerX - 6 .. centerX + 7:
      if not w.explored(Seat, x, y) or not w.canPlanBuildAt(Seat, worker.id,
          TownHallBuilding.ord.int32, x, y): continue
      let site = tile2(x, y)
      let depot = Building(kind: TownHallBuilding, origin: site, footprint: size)
      let a = w.miningRouteCost(depot, first).int64
      let b = w.miningRouteCost(depot, second).int64
      if a < 0 or b < 0: continue
      let score = a * opening.expansionMineSplit[0] + b * opening.expansionMineSplit[1] +
        worker.tile.distanceTo(site, size).int64
      if score < best:
        best = score
        result = site

proc finishBuildTracking(opening: var Opening) =
  let w = opening.world
  for action in opening.actions.mitems:
    if action.kind != Build or not action.issued or action.builder == NoEntity: continue
    let index = w.unitIndex(action.builder)
    if index < 0: continue
    let builder = w.units[index]
    var founded = false
    for b in w.buildings:
      if b.owner == Seat and b.origin == action.site and b.kind == BuildingKind(action.value):
        founded = true
        break
    if founded:
      action.builder = NoEntity
    elif not builder.doingBuild or w.tick - action.issuedTick >= BuildTravelLimit:
      if builder.hasBuildPlan:
        discard opening.harvest(builder, opening.jobs.getOrDefault(builder.id), false)
      action.issued = false
      action.builder = NoEntity
      opening.record("retry", action.item, %*{"worker": builder.id})

proc issue(opening: var Opening, action: var Action): bool =
  let w = opening.world
  case action.kind
  of Build:
    let kind = BuildingKind(action.value)
    if not w.canBuild(Seat, kind): return false
    var worker: Unit
    var site = NoTile
    if kind == TownHallBuilding:
      opening.scoutExpansion()
      let index = w.unitIndex(opening.expansionScout)
      if index < 0: return false
      worker = w.units[index]
      if w.tick mod 6 != 0: return false
      site = opening.expansionSite(worker)
    else:
      worker = opening.chooseBuilder()
      if worker == nil: return false
      site = opening.buildSite(worker, kind)
    if site == NoTile: return false
    if w.applyBuild(Seat, worker.id, action.value.int32, site.x, site.y):
      action.builder = worker.id
      action.issuedTick = w.tick
      action.site = site
      if kind == TownHallBuilding: opening.expansionScout = NoEntity
      opening.record("build", action.item,
        %*{"worker": worker.id, "x": site.x, "y": site.y})
      return true
  of Train:
    let kind = UnitKind(action.value)
    let workers = opening.workforce()
    let job = if opening.nextRally < opening.workerRally.len: opening.workerRally[opening.nextRally]
      elif workers.gold < 2: Gold
      else: Wood
    var best: Building
    var busy = high(int32)
    for b in w.buildings:
      if b.owner != Seat or b.kind != unitOf(Seat, kind).trainedAt or
          b.queueLength >= opening.trainingQueueLimit or not w.canTrain(b.id, kind):
        continue
      if kind == PeonUnit and (b.id != opening.hall.id) != (job == ExpansionGold):
        continue
      if b.queueLength < busy:
        busy = b.queueLength
        best = b
    if best.id != NoEntity and w.applyTrain(Seat, best.id, action.value.int32):
      var details = %*{"entity": best.id}
      if kind == PeonUnit:
        opening.peonJobs.mgetOrPut(best.id, @[]).add job
        inc opening.nextRally
        details["job"] = %($job)
      opening.record("train", action.item, details)
      return true
  of Research:
    for b in w.buildings:
      if b.owner == Seat and b.kind == researchBuilding(ResearchKind(action.value)) and
          w.applyResearch(Seat, b.id, action.value.int32):
        opening.record("research", action.item, %*{"entity": b.id})
        return true
  of Upgrade:
    for b in w.buildings:
      if b.owner == Seat and b.kind == TowerBuilding and
          w.applyUpgradeTower(Seat, b.id, action.value.int32):
        opening.record("upgrade", action.item, %*{"entity": b.id})
        return true
  of Cast: discard

proc summonSpace(w: World, tile: Tile2): int =
  for y in tile.y.int32 - 1 .. tile.y.int32 + 1:
    for x in tile.x.int32 - 1 .. tile.x.int32 + 1:
      if (x != tile.x or y != tile.y) and w.tileFree(x, y):
        inc result

proc rallyForSummons(opening: var Opening, caster: Unit) =
  ## Spread out Warlocks as they train, while the other casters and research
  ## are in the queue. Spiders emerge only on the caster's immediate ring.
  let w = opening.world
  let oldRally = opening.summonRallies.getOrDefault(caster.id, NoTile)
  if oldRally != NoTile and (caster.state == UnitMoving or
      (caster.tile == oldRally and w.summonSpace(oldRally) >= 4)):
    return
  opening.summonRallies.del(caster.id)
  var rally = NoTile
  var best = high(int32)
  for y in caster.tile.y.int32 - SummonRallyRadius .. caster.tile.y.int32 + SummonRallyRadius:
    for x in caster.tile.x.int32 - SummonRallyRadius .. caster.tile.x.int32 + SummonRallyRadius:
      let tile = tile2(x, y)
      if not w.tileOpen(tile) or not w.explored(Seat, x, y) or
          (tile != caster.tile and not w.tileFree(x, y)) or w.summonSpace(tile) < 4:
        continue
      var overlaps = false
      for other in opening.summonRallies.values:
        if chebyshev(other, tile) <= 2:
          overlaps = true
          break
      if overlaps: continue
      let cost = octileDistance(x, y, caster.tile.x.int32, caster.tile.y.int32)
      if cost < best:
        rally = tile
        best = cost
  if rally == NoTile: return
  if rally == caster.tile:
    opening.summonRallies[caster.id] = rally
  elif w.applyMove(Seat, caster.id, rally.x, rally.y):
    opening.summonRallies[caster.id] = rally
    opening.record("move", $MageUnit, %*{"entity": caster.id, "x": rally.x, "y": rally.y})

proc castSummons(opening: var Opening) =
  let w = opening.world
  var pending: seq[int]
  var required = 0
  for i, action in opening.actions:
    if not action.issued and action.kind == Cast:
      pending.add i
      required += action.count
  if pending.len == 0: return
  let
    spell = SpellKind(opening.actions[pending[0]].value)
    kind = if spell == SpidersSpell: SpiderUnit else: SummonUnit
    living = w.summaryCounts().units[kind]
  if spell notin {SpidersSpell, DaemonSpell}:
    raise newException(ValueError, "Expected a summon spell")
  let price = spell.spellMana
  # Leave all casters in place until their simultaneous summons resolve.
  for attempt in opening.pendingSummons:
    if attempt.caster.spellReleaseTick != 0: return
  for (caster, mana) in opening.pendingSummons:
    # The caster can regenerate one mana during the windup.
    let count = (mana - caster.mana + price - 1) div price
    if count > 0:
      opening.record("cast", $spell, %*{"entity": caster.id, "count": count})
  opening.pendingSummons.setLen(0)
  # A crowded ring can block some summons. Only count live creatures.
  if living >= required:
    for i in pending: opening.actions[i].issued = true
    return
  var casters: seq[Unit]
  for unit in w.units:
    if unit.owner == Seat and unit.kind == spell.spellCaster and unit.hp > 0:
      casters.add unit
  if casters.len == 0: return
  let stageSpiders = spell == SpidersSpell and required > 4
  if stageSpiders:
    for caster in casters:
      opening.rallyForSummons(caster)
  var approved: seq[Unit]
  if opening.earliestCast or living > 0:
    var need = required - living
    for caster in casters:
      if stageSpiders and caster.tile != opening.summonRallies.getOrDefault(caster.id, NoTile):
        continue
      if w.canCast(Seat, caster.id, spell.ord.int32):
        approved.add caster
        need -= min(4, int(caster.mana div price))
        if need <= 0: break
    if need > 0: return
  else:
    var perCaster = newSeq[int](casters.len)
    for i in pending:
      let action = opening.actions[i]
      if SpellKind(action.value) != spell:
        raise newException(ValueError, "One summon type per opening is supported")
      if action.casterIndex >= casters.len: return
      perCaster[action.casterIndex] += action.count
    for i, count in perCaster:
      if count == 0: continue
      let caster = casters[i]
      if count > 4 or caster.mana < count * price or
          (stageSpiders and caster.tile != opening.summonRallies.getOrDefault(caster.id, NoTile)) or
          not w.canCast(Seat, caster.id, spell.ord.int32): return
      approved.add caster
  for caster in approved:
    if w.applyCast(Seat, caster.id, spell.ord.int32):
      opening.pendingSummons.add (caster, caster.mana)

proc advanceOpening(opening: var Opening) =
  opening.observe()
  opening.finishBuildTracking()
  if opening.expansion and opening.expansionScoutTick >= 0 and
      opening.world.tick >= opening.expansionScoutTick and
      opening.actions.anyIt(it.kind == Build and it.value == TownHallBuilding.ord and not it.issued):
    opening.scoutExpansion()
  opening.maintainHarvest()
  # An action order is a priority list. Idle queues and independent tech can
  # overlap even when actual lumber or walking diverge from the model clock.
  for i in 0 ..< opening.actions.len:
    if opening.actions[i].issued: continue
    if opening.actions[i].kind == Cast: continue
    var action = opening.actions[i]
    if opening.issue(action):
      action.issued = true
      opening.actions[i] = action
    elif opening.strict:
      break
  opening.castSummons()
  opening.observe()

proc parseValue(kind: ActionKind, item: string): int =
  case kind
  of Build: parseEnum[BuildingKind](item).ord
  of Train: parseEnum[UnitKind](item).ord
  of Research: parseEnum[ResearchKind](item).ord
  of Upgrade: parseEnum[TowerUpgrade](item).ord
  of Cast: parseEnum[SpellKind](item).ord

proc parseTarget(item: string, count: int): Target =
  let kind = if item.endsWith("Building"): Build
    elif item.endsWith("Research") or item in ["KeenflightArrows", "TemperedEdges",
        "RunedPlating", "WindrunnerTraining"]: Research
    elif item.endsWith("Upgrade"): Upgrade
    else: Train
  Target(actionKind: kind, value: parseValue(kind, item), count: count)

proc goalMet(opening: Opening, targets: seq[Target]): bool =
  let counts = opening.world.summaryCounts()
  if opening.expansion and (counts.buildings[TownHallBuilding] < 2 or
      opening.expansionArrivals.len < opening.expansionWorkers + opening.expandGoldWorkers):
    return false
  for target in targets:
    let count = case target.actionKind
      of Build: counts.buildings[BuildingKind(target.value)]
      of Train: counts.units[UnitKind(target.value)]
      of Research: opening.world.researchLevel(Seat, ResearchKind(target.value)).int
      of Upgrade: counts.upgrades[TowerUpgrade(target.value)]
      of Cast: 0
    if count < target.count: return false
  true

proc openMatch(map: MapData, candidate: JsonNode): Opening =
  result.world = newWorld(map, 0)
  result.events = newJArray()
  result.initialGoldWorkers = clamp(candidate.jsonInt("initialGoldWorkers", 2), 0, StartingPeons)
  result.builderResource = parseEnum[Job](candidate{"builderResource"}.getStr("gold"))
  result.strict = candidate{"priorityMode"}.getStr == "strict"
  result.earliestCast = candidate.jsonBool("earliestCast", false)
  result.reassignWhenFunded = candidate.jsonBool("reassignWhenFunded", true)
  result.goldAfterWood = candidate.jsonInt("goldWorkersAfterWood", 3)
  result.trainingQueueLimit = clamp(candidate.jsonInt("trainingQueueLimit", 1), 1, QueueSlots)
  result.expansion = candidate.jsonBool("expansion", false)
  result.expandGoldWorkers = candidate.jsonInt("expandGoldWorkers", 0)
  result.expansionScoutTick = int32(candidate.jsonInt("expansionScoutSecond", -1)) * TickRate
  result.expansionMineSplit = [2, 1]
  let split = candidate{"expansionMineSplit"}
  if split != nil:
    if split.len != 2 or split[0].getInt <= 0 or split[1].getInt <= 0:
      raise newException(ValueError, "expansionMineSplit needs two positive weights")
    result.expansionMineSplit = [split[0].getInt, split[1].getInt]
  for job in candidate{"workerRally"}.getElems:
    let assignment = parseEnum[Job](job.getStr)
    if assignment == ExpansionGold: inc result.expansionWorkers
    result.workerRally.add assignment
  if result.expansionWorkers > 0: result.expansion = true
  for item in candidate{"workerTransfers"}.getElems:
    let tick = int32(item["second"].getFloat * TickRate.float)
    result.transfers.add Transfer(tick: tick, goldWorkers: item["goldWorkers"].getInt)
  result.transfers.sort(proc(a, b: Transfer): int = cmp(a.tick, b.tick))
  for action in candidate["actions"]:
    let kind = parseEnum[ActionKind](action["kind"].getStr)
    let item = action["item"].getStr
    let value = parseValue(kind, item)
    let count = action.jsonInt("count", 1)
    if count < 1: raise newException(ValueError, "invalid action count: " & item)
    if kind == Cast:
      let casterIndex = action.jsonInt("casterIndex", 0)
      if casterIndex < 0: raise newException(ValueError, "invalid caster index")
      result.actions.add Action(kind: kind, item: item, value: value,
        count: count, casterIndex: casterIndex)
    else:
      for _ in 0 ..< count:
        result.actions.add Action(kind: kind, item: item, value: value, count: 1)
  let w = result.world
  for b in w.buildings:
    if b.owner == Seat and b.kind == TownHallBuilding:
      result.hall = b
      result.seenBuildings.incl b.id
      break
  let waypoint = candidate{"woodWaypoint"}
  let
    woodX = if waypoint != nil: waypoint["x"].getInt.int32
      elif map.settings.layout == NvnLayout: result.hall.origin.x.int32 - 10
      else: result.hall.origin.x.int32 + 1
    woodY = if waypoint != nil: waypoint["y"].getInt.int32
      elif map.settings.layout == NvnLayout: result.hall.origin.y.int32 - 3
      else: result.hall.origin.y.int32 + 11
  result.woodWaypoint = tile2(clamp(woodX, 2, map.side - 3), clamp(woodY, 0, map.side - 1))
  var best = high(int32)
  for b in w.buildings:
    if b.kind == GoldMineBuilding and w.buildingVisible(Seat, b):
      let distance = result.hall.origin.distanceTo(b.origin, b.footprint)
      if distance < best:
        result.mine = b
        best = distance
  var expansions: seq[Building]
  for i, node in map.nodes:
    if node.kind == ExpansionNode and node.player == Seat:
      expansions.add w.buildings[w.buildingIndex(map.mines[i].id)]
  let hallOrigin = result.hall.origin
  expansions.sort(proc(a, b: Building): int =
    cmp(hallOrigin.distanceTo(a.origin, a.footprint), hallOrigin.distanceTo(b.origin, b.footprint)))
  if expansions.len >= 2:
    result.expansionMines = [expansions[0], expansions[1]]
  elif result.expansion:
    raise newException(ValueError, "Two expansion mines are required")
  var workers: seq[Unit]
  for unit in w.units:
    if unit.owner == Seat and unit.kind == PeonUnit:
      workers.add unit
      result.seenUnits.incl unit.id
  let mine = result.mine
  if mine.id == NoEntity:
    raise newException(ValueError, "The generated opening does not reveal a starting mine")
  workers.sort(proc(a, b: Unit): int =
    cmp(a.tile.distanceTo(mine.origin, mine.footprint), b.tile.distanceTo(mine.origin, mine.footprint)))
  result.record("start", "TownHallBuilding", %*{
    "startingWorkers": workers.len, "x": result.hall.origin.x, "y": result.hall.origin.y})
  for index, worker in workers:
    discard result.harvest(worker, if index < result.initialGoldWorkers: Gold else: Wood, true)

type OpeningObserver* = proc(world: World) {.closure.}

proc measure(map: MapData, candidate: JsonNode, targets: seq[Target], limit: int,
    observe: OpeningObserver): JsonNode =
  var opening = openMatch(map, candidate)
  let w = opening.world
  var completed = false
  while not w.over and w.tick < limit * TickRate:
    opening.advanceOpening()
    if observe != nil: observe(w)
    if opening.goalMet(targets):
      completed = true
      break
    var deliveries: seq[tuple[worker: Unit, amount, source: int32]]
    if opening.expansion:
      for unit in w.units:
        if unit.owner == Seat and unit.state in {UnitToDropGold, UnitDepositGold} and unit.carryGold > 0:
          deliveries.add (unit, unit.carryGold, unit.sourceId)
    w.tickWorld(nil)
    for (worker, amount, source) in deliveries:
      if worker.carryGold == 0 and worker.hp > 0:
        opening.goldByMine.mgetOrPut(source, 0) += amount
  let counts = w.summaryCounts()
  var finalCounts = newJObject()
  for kind in UnitKind: finalCounts[$kind] = %counts.units[kind]
  for kind in BuildingKind: finalCounts[$kind] = %counts.buildings[kind]
  for kind in TowerUpgrade: finalCounts[$kind] = %counts.upgrades[kind]
  for kind in ResearchKind: finalCounts[$kind] = %w.researchLevel(Seat, kind)
  var expansion = newJNull()
  if opening.expansion:
    let hall = opening.expansionHall()
    var mines = newJArray()
    var workers = [0, 0]
    for index in opening.expansionAssignments.values: inc workers[index]
    for i, mine in opening.expansionMines:
      mines.add %*{"id": mine.id, "x": mine.origin.x, "y": mine.origin.y,
        "workers": workers[i], "goldGathered": opening.goldByMine.getOrDefault(mine.id)}
    expansion = %*{"hallCompleted": hall.id != NoEntity, "hallX": hall.origin.x,
      "hallY": hall.origin.y, "workersArrived": opening.expansionArrivals.len,
      "mainGoldGathered": opening.goldByMine.getOrDefault(opening.mine.id), "mines": mines}
  result = %*{
    "planId": candidate["planId"], "plannedSeconds": candidate.jsonField("plannedSeconds"),
    "completed": completed, "seconds": w.tick.seconds, "ticks": w.tick,
    "stopReason": (if completed: "goal" elif w.over: "match ended" else: "limit"),
    "goldGathered": w.players[Seat].goldGathered, "woodGathered": w.players[Seat].woodGathered,
    "foodUsed": w.players[Seat].foodUsed, "foodCap": w.players[Seat].foodCap,
    "finalCounts": finalCounts, "expansion": expansion, "finalStateHash": $(Game(world: w).stateHash()),
    "events": opening.events
  }

proc measureBuildOrders*(plans: JsonNode, observe: OpeningObserver = nil): JsonNode =
  ## Run all candidates on fresh copies of the same generated opening.
  ## A read-only observer sees each tick after commands, including the goal tick.
  let
    scenario = plans{"scenario"}
    seed = if scenario == nil: DefaultSeed.int else: scenario.jsonInt("seed", DefaultSeed)
    limit = if scenario == nil: DefaultLimit else: scenario.jsonInt("limitSeconds", DefaultLimit)
    layoutText = if scenario == nil: "Battle Map" else: scenario{"map"}.getStr("Battle Map")
    layout = case layoutText.toLowerAscii
      of "battle map", "battle", "nvn", "vs battle", "vs battle map": NvnLayout
      of "spokes", "spoke": SpokeLayout
      else: raise newException(ValueError, "Unsupported benchmark map: " & layoutText)
    map = generateMap(seed.int32, 2, MapSettings(layout: layout))
  var goals = newJArray()
  for goal in plans["goals"]:
    var targets: seq[Target]
    for item, value in goal["targets"].pairs:
      targets.add parseTarget(item, value.getInt)
    if targets.len == 0 or targets.anyIt(it.count < 1):
      raise newException(ValueError, "missing/invalid build goal")
    var runs = newJArray()
    for candidate in goal["candidates"]:
      let run = measure(map, candidate, targets, limit, observe)
      runs.add run
    goals.add %*{
      "id": goal["id"], "title": goal["title"], "targets": goal["targets"],
      "plannedSeconds": goal.jsonField("plannedSeconds"), "runs": runs
    }
  result = %*{
    "scenario": {
      "seed": seed, "map": map.settings.layout.layoutLabel,
      "mapSide": map.side, "mapHeight": map.height, "mapHash": $map.hash,
      "players": 2, "teams": map.teams,
      "startingGold": StartingGold, "startingWood": StartingWood,
      "startingWorkers": StartingPeons, "tickRate": TickRate,
      "opponent": "idle", "limitSeconds": limit
    },
    "goals": goals
  }

when isMainModule:
  import std/os
  if paramCount() != 2:
    quit "Usage: " & getAppFilename() & " PLANS.json RESULTS.json"
  let inputs = if paramStr(1) == "-": parseJson(stdin.readAll())
    else: parseFile(paramStr(1))
  let output = inputs.measureBuildOrders()
  if paramStr(2) == "-": echo $output
  else: writeFile(paramStr(2), output.pretty & "\n")
