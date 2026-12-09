## Resource and production-slot search for the uncontested LvD build milestones.
## Uses static game content and an estimated economy. Imports no game simulation.
import std/[algorithm, json, math, sets, strutils]
when isMainModule: import std/os
import ../../games/light_vs_dark/content

type
  Item = enum
    Farm, Barracks, Mill, Stables, Church, Blacksmith, Tower, ExpansionHall,
    Worker, Soldier, Archer, Rider, Catapult, Healer, Warlock,
    Healing, Spiders, Daemon, Guard, Cannon
  Store = enum Gold, Wood
  Count = array[Item, int]
  Target = tuple[id, title: string, items: Count, spiders: int]
  Price = tuple[gold, wood, ticks: int]
  Order = object
    kind, item: string
    second: float
    count: int
    casterIndex: int
  WorkerSlot = object
    store: Store
    availableAt, gatherAt, expansionMine: int
  Job = object
    item: Item
    doneAt: int
    rally: Store
    expansionMine: int
  Policy = object
    goldStart, goldStaff, workers, barracks, churches, warlocks: int
    expansionWorkers: int
    buildFrom: Store
    mill, militaryFirst, spellsFirst, techReserve, archerFirst, rebalance: bool
    expansionFirst: bool
  Economy = object
    hallGoldSeconds, hallWoodSeconds, millWoodSeconds, goldCapPerSecond: float
    buildWalkSeconds, expansionWalkSeconds, expansionGoldSeconds: float
  Plan = object
    policy: Policy
    time: int
    orders: seq[Order]
    rallies: seq[string]
  State = object
    started, complete, busy: Count
    jobs: seq[Job]
    workers: seq[WorkerSlot]
    warlockReady: seq[int]
    funds: array[Store, float]
    tick, foodCap, foodUsed: int

const
  FirstBuilding = Farm
  LastBuilding = ExpansionHall
  FirstUnit = Worker
  LastUnit = Warlock
  Horizon = 900 * TickRate.int
  NominalEconomy = Economy(hallGoldSeconds: 9, hallWoodSeconds: 42,
    millWoodSeconds: 34, goldCapPerSecond: 55, buildWalkSeconds: 2,
    expansionWalkSeconds: 14, expansionGoldSeconds: 12)
  BuildingKinds: array[FirstBuilding .. LastBuilding, BuildingKind] = [
    FarmBuilding, BarracksBuilding, LumberMillBuilding, StablesBuilding,
    ChurchBuilding, BlacksmithBuilding, TowerBuilding, TownHallBuilding]
  UnitKinds: array[FirstUnit .. LastUnit, UnitKind] = [
    PeonUnit, SoldierUnit, ArcherUnit, KnightUnit, CatapultUnit, ClericUnit,
    MageUnit]
  StandardExpansionWorkers = 3
  ResearchKinds: array[Healing .. Daemon, ResearchKind] = [
    FleshBindResearch, SpidersResearch, DaemonResearch]
  TowerUpgrades: array[Guard .. Cannon, TowerUpgrade] = [GuardTowerUpgrade, CannonTowerUpgrade]

func seconds(ticks: int): float = ticks.float / TickRate.float
func ticks(seconds: float): int = ceil(seconds * TickRate.float).int

proc target(id, title: string, entries: openArray[(Item, int)], spiders = 0): Target =
  result = (id, title, default(Count), spiders)
  for (item, count) in entries:
    result.items[item] = count

proc milestones(): seq[Target] =
  ## Array constructors have distinct inferred lengths, so normalize explicitly.
  result = @[
    target("archers", "7 Archers", [(Archer, 7)]),
    target("soldiers", "8 Soldiers", [(Soldier, 8)]),
    target("mixed", "6 Archers + 6 Soldiers + 2 Healers", [(Archer, 6),
      (Soldier, 6), (Healer, 2), (Healing, 1)]),
    target("riders", "5 Riders", [(Rider, 5)]),
    target("catapults", "2 Catapults", [(Catapult, 2)]),
    target("guard-towers", "2 Guard Towers", [(Guard, 2)]),
    target("cannon-towers", "2 Cannon Towers", [(Cannon, 2)]),
    target("spiders", "8 Spiders", [(Spiders, 1)], spiders = 8),
    target("daemon", "1 Daemon", [(Daemon, 1)])]

func name(item: Item): string =
  case item
  of FirstBuilding .. LastBuilding: $BuildingKinds[item]
  of FirstUnit .. LastUnit: $UnitKinds[item]
  of Healing .. Daemon: $ResearchKinds[item]
  of Guard .. Cannon: $TowerUpgrades[item]

func action(item: Item): string =
  case item
  of FirstBuilding .. LastBuilding: "build"
  of FirstUnit .. LastUnit: "train"
  of Healing .. Daemon: "research"
  of Guard .. Cannon: "upgrade"

proc price(item: Item): Price =
  case item
  of FirstBuilding .. LastBuilding:
    let stats = BuildingTable[BuildingKinds[item]]
    (stats.gold.int, stats.wood.int, stats.buildTicks.int)
  of FirstUnit .. LastUnit:
    let stats = unitOf(LightPlayer, UnitKinds[item])
    (stats.gold.int, stats.wood.int, stats.trainTicks.int)
  of Healing .. Daemon:
    let stats = researchStats(ResearchKinds[item], 1)
    (stats.gold.int, stats.wood.int, stats.ticks.int)
  of Guard .. Cannon:
    let stats = towerUpgradeStats(TowerUpgrades[item])
    (stats.gold.int, stats.wood.int, stats.ticks.int)

proc requirements(item: Item): set[BuildingKind] =
  case item
  of FirstBuilding .. LastBuilding: BuildingTable[BuildingKinds[item]].requires
  of FirstUnit .. LastUnit: unitOf(LightPlayer, UnitKinds[item]).requires
  of Healing .. Daemon: BuildingTable[researchBuilding(ResearchKinds[item])].requires
  of Guard .. Cannon: towerUpgradeStats(TowerUpgrades[item]).requires

proc producer(item: Item): BuildingKind =
  case item
  of FirstUnit .. LastUnit: unitOf(LightPlayer, UnitKinds[item]).trainedAt
  of Healing .. Daemon: researchBuilding(ResearchKinds[item])
  of Guard .. Cannon: TowerBuilding
  else: TownHallBuilding

proc ready(item: Item, state: State, policy: Policy): bool =
  for building in FirstBuilding .. LastBuilding:
    if BuildingKinds[building] in requirements(item) and state.complete[building] == 0:
      return false
  if item <= LastBuilding:
    for worker in state.workers:
      if worker.availableAt <= state.tick and worker.expansionMine == 0: return true
    return false
  if item in FirstUnit .. LastUnit and state.foodUsed == state.foodCap:
    return false
  if item == Worker:
    if policy.expansionWorkers > 0 and state.started[Worker] >= policy.workers:
      if state.complete[ExpansionHall] == 0: return false
      # Expansion workers use their own hall's queue.
      for job in state.jobs:
        if job.item == Worker and job.expansionMine > 0: return false
    else:
      for job in state.jobs:
        if job.item == Worker and job.expansionMine == 0: return false
    return true
  for building in FirstBuilding .. LastBuilding:
    if BuildingKinds[building] == producer(item):
      let upgraded = if building == Tower: state.complete[Guard] + state.complete[Cannon] else: 0
      let used = state.busy[building] + upgraded
      return state.complete[building] > used
  false

proc parts(target: Target, policy: Policy): Count =
  ## Item multiset after prerequisite closure and chosen optional investments.
  result = target.items
  result[Worker] = policy.workers
  if policy.expansionWorkers > 0:
    result[ExpansionHall] = 1
    result[Worker] += policy.expansionWorkers
  if result[Spiders] > 0 or result[Daemon] > 0:
    result[Warlock] = policy.warlocks
  result[Tower] = max(result[Tower], result[Guard] + result[Cannon])
  var previous: Count
  while result != previous:
    previous = result
    for item in Item:
      if result[item] == 0: continue
      for building in FirstBuilding .. LastBuilding:
        let kind = BuildingKinds[building]
        if kind in requirements(item) or (item > LastBuilding and
            kind != TownHallBuilding and producer(item) == kind):
          result[building] = max(result[building], 1)
  if result[Barracks] > 0: result[Barracks] = policy.barracks
  if result[Church] > 0: result[Church] = policy.churches
  if policy.mill: result[Mill] = max(result[Mill], 1)
  var food = StartingPeons.int
  for unit in FirstUnit .. LastUnit:
    food += result[unit] * unitOf(LightPlayer, UnitKinds[unit]).food.int
  let farmFood = BuildingTable[FarmBuilding].foodProvided.int
  let halls = 1 + result[ExpansionHall]
  let extra = max(0, food - halls * BuildingTable[TownHallBuilding].foodProvided.int)
  result[Farm] = (extra + farmFood - 1) div farmFood

proc income(state: State, economy: Economy): array[Store, float] =
  var
    working: array[Store, int]
    expansion: array[1 .. 2, int]
  for worker in state.workers:
    if worker.gatherAt > state.tick: continue
    if worker.expansionMine > 0: inc expansion[worker.expansionMine]
    else: inc working[worker.store]
  result[Gold] = min(economy.goldCapPerSecond,
    working[Gold].float * GoldPerTrip.float / economy.hallGoldSeconds) / TickRate.float
  for mineWorkers in expansion:
    result[Gold] += min(economy.goldCapPerSecond,
      mineWorkers.float * GoldPerTrip.float / economy.expansionGoldSeconds) / TickRate.float
  let woodCycle = if state.complete[Mill] == 0: economy.hallWoodSeconds else: economy.millWoodSeconds
  result[Wood] = working[Wood].float * WoodPerTrip.float / woodCycle / TickRate.float

proc gatherDelay(store: Store, state: State, economy: Economy): int =
  ## Continuous income begins halfway through an estimated initial round trip.
  let cycle = case store
    of Gold: economy.hallGoldSeconds
    of Wood:
      if state.complete[Mill] > 0: economy.millWoodSeconds else: economy.hallWoodSeconds
  ticks(cycle / 2)

proc settle(state: var State, economy: Economy) =
  var index = 0
  while index < state.jobs.len:
    let job = state.jobs[index]
    if job.doneAt > state.tick:
      inc index
      continue
    state.jobs.del(index)
    inc state.complete[job.item]
    case job.item
    of Farm, ExpansionHall: state.foodCap += BuildingTable[BuildingKinds[job.item]].foodProvided.int
    of Worker:
      let delay = if job.expansionMine > 0: ticks(economy.expansionGoldSeconds / 2)
        else: gatherDelay(job.rally, state, economy)
      state.workers.add WorkerSlot(store: job.rally, availableAt: state.tick,
        gatherAt: state.tick + delay, expansionMine: job.expansionMine)
    of Soldier .. Cannon:
      for building in FirstBuilding .. LastBuilding:
        if producer(job.item) == BuildingKinds[building]:
          dec state.busy[building]
      if job.item == Warlock: state.warlockReady.add state.tick
    else: discard

proc nextEvent(state: State): int =
  result = Horizon
  for job in state.jobs: result = min(result, job.doneAt)
  for worker in state.workers:
    if worker.gatherAt > state.tick: result = min(result, worker.gatherAt)
    if worker.availableAt > state.tick: result = min(result, worker.availableAt)

proc waitFor(price: Price, state: State, rate: array[Store, float]): int =
  const epsilon = 1e-7
  for store in Store:
    let cost = if store == Gold: price.gold else: price.wood
    let gap = cost.float - state.funds[store]
    if gap <= epsilon: continue
    if rate[store] <= 0: return Horizon
    result = max(result, ceil((gap - epsilon) / rate[store]).int)

proc rebalance(state: var State, needed: Count, economy: Economy): int =
  ## Reassign when a stockpile can pay every remaining expense of its kind.
  ## Return the next possible rebalance tick when a resource is still short.
  var remaining: array[Store, int]
  for item in Item:
    let count = needed[item] - state.started[item]
    let cost = price(item)
    remaining[Gold] += count * cost.gold
    remaining[Wood] += count * cost.wood
  var goldWorkers = 0
  for worker in state.workers:
    if worker.store == Gold and worker.expansionMine == 0: inc goldWorkers
  let rate = income(state, economy)
  result = Horizon
  for store in Store:
    let other = if store == Gold: Wood else: Gold
    if state.funds[other] >= remaining[other].float - 1e-7: continue
    if other == Gold and goldWorkers >= 6: continue
    for worker in state.workers.mitems:
      if worker.store != store or worker.availableAt > state.tick or worker.expansionMine > 0:
        continue
      if state.funds[store] < remaining[store].float - 1e-7:
        let cost = if store == Gold: (remaining[Gold], 0, 0) else: (0, remaining[Wood], 0)
        result = min(result, waitFor(cost, state, rate))
        break
      worker.store = other
      worker.gatherAt = state.tick + gatherDelay(other, state, economy)
      if other == Gold:
        inc goldWorkers
        if goldWorkers == 6: break

proc priority(item: Item, state: State, policy: Policy): int =
  case item
  of Farm:
    if state.foodUsed == state.foodCap: 0 else: 60
  of Barracks: (if state.started[Barracks] == 0: 12 else: 38)
  of Mill: 14
  of Church: (if state.started[Church] == 0: 16 else: 39)
  of Stables, Blacksmith: 18
  of Tower: 10
  of ExpansionHall: (if policy.expansionFirst: 9 else: 27)
  of Worker: (if policy.militaryFirst: 35 else: 5)
  of Spiders, Daemon: (if policy.spellsFirst: 17 else: 30)
  of Healing: (if policy.spellsFirst: 17 else: 29)
  of Warlock, Healer: (if policy.spellsFirst: 25 else: 16)
  of Soldier: (if policy.archerFirst: 24 else: 19)
  of Archer: (if policy.archerFirst: 19 else: 24)
  of Rider, Catapult, Guard, Cannon: 21

proc start(item: Item, state: var State, plan: var Plan, economy: Economy) =
  let price = price(item)
  var doneAt = state.tick + price.ticks
  var rally = Gold
  var expansionMine = 0
  case item
  of FirstBuilding .. LastBuilding:
    var builder = -1
    for index, worker in state.workers:
      if worker.availableAt > state.tick or worker.expansionMine > 0: continue
      if builder < 0 or (worker.store == plan.policy.buildFrom and
          state.workers[builder].store != plan.policy.buildFrom):
        builder = index
    doAssert builder >= 0
    doneAt += ticks(if item == ExpansionHall: economy.expansionWalkSeconds else: economy.buildWalkSeconds)
    let store = state.workers[builder].store
    state.workers[builder].availableAt = doneAt
    state.workers[builder].gatherAt = doneAt + gatherDelay(store, state, economy)
  of Worker:
    var goldWorkers = 0
    for worker in state.workers:
      if worker.store == Gold and worker.expansionMine == 0: inc goldWorkers
    if plan.policy.expansionWorkers > 0 and state.started[Worker] >= plan.policy.workers:
      let firstMineWorkers = (plan.policy.expansionWorkers + 1) div 2
      expansionMine = if state.started[Worker] - plan.policy.workers < firstMineWorkers: 1 else: 2
      plan.rallies.add "expansionGold"
    else:
      if goldWorkers >= plan.policy.goldStaff: rally = Wood
      plan.rallies.add if rally == Gold: "gold" else: "wood"
  of Soldier .. Cannon:
    for building in FirstBuilding .. LastBuilding:
      if producer(item) == BuildingKinds[building]:
        inc state.busy[building]
  if item in FirstUnit .. LastUnit:
    state.foodUsed += unitOf(LightPlayer, UnitKinds[item]).food.int
  inc state.started[item]
  state.funds[Gold] -= price.gold.float
  state.funds[Wood] -= price.wood.float
  state.jobs.add Job(item: item, doneAt: doneAt, rally: rally, expansionMine: expansionMine)
  plan.orders.add Order(kind: action(item), item: name(item),
    second: seconds(state.tick), count: 1, casterIndex: -1)

proc castDelay(spell: SpellKind, count: int): int =
  max(0, spellMana(spell).int * count - CasterStartingMana.int) * WarlockManaRegenTicks.int

proc spidersPerCast(): int = min(4, (CasterMaxMana div spellMana(SpidersSpell)).int)

proc minimumWarlocks(target: Target): int =
  let capacity = spidersPerCast()
  max(1, (target.spiders + capacity - 1) div capacity)

proc addSummons(target: Target, state: State, plan: var Plan) =
  if target.items[Daemon] == 1:
    plan.time = max(state.tick, state.warlockReady[0] + castDelay(DaemonSpell, 1))
    plan.orders.add Order(kind: "cast", item: $DaemonSpell, count: 1,
      casterIndex: 0, second: seconds(plan.time))
  elif target.spiders > 0:
    # Cast simultaneously. Give each spider to the Warlock who can next afford
    # it. A Warlock cannot spend more than a full mana bar in one cast.
    var load = newSeq[int](state.warlockReady.len)
    let capacity = spidersPerCast()
    for _ in 1 .. target.spiders:
      var best = -1
      for index in 0 ..< load.len:
        if load[index] >= capacity: continue
        if best < 0 or state.warlockReady[index] + castDelay(SpidersSpell, load[index] + 1) <
            state.warlockReady[best] + castDelay(SpidersSpell, load[best] + 1):
          best = index
      doAssert best >= 0
      inc load[best]
    for index, count in load:
      if count > 0:
        plan.time = max(plan.time, state.warlockReady[index] + castDelay(SpidersSpell, count))
    for index, count in load:
      if count > 0:
        plan.orders.add Order(kind: "cast", item: $SpidersSpell, count: count,
          casterIndex: index, second: seconds(plan.time))

proc schedule(target: Target, policy: Policy, economy: Economy): Plan =
  result.policy = policy
  var state = State(funds: [StartingGold.float, StartingWood.float],
    foodCap: BuildingTable[TownHallBuilding].foodProvided.int, foodUsed: StartingPeons.int)
  for index in 0 ..< StartingPeons.int:
    let store = if index < policy.goldStart: Gold else: Wood
    state.workers.add WorkerSlot(store: store, gatherAt: gatherDelay(store, state, economy))
  let needed = parts(target, policy)
  var endpoint = target.items
  if policy.expansionWorkers > 0:
    endpoint[ExpansionHall] = 1
    endpoint[Worker] = policy.workers + policy.expansionWorkers
  if target.items[Spiders] > 0 or target.items[Daemon] > 0:
    endpoint[Warlock] = policy.warlocks
  while state.tick < Horizon:
    state.settle(economy)
    var done = true
    for item in Item:
      if state.complete[item] < endpoint[item]: done = false
    if done:
      result.time = state.tick
      target.addSummons(state, result)
      return
    let
      staffing = if policy.rebalance: rebalance(state, needed, economy) else: Horizon
      rate = income(state, economy)
    var
      delay = min(nextEvent(state) - state.tick, staffing)
      selected = -1
      selectedPriority = int.high
      reserved = -1
      reservePriority = int.high
    for item in Item:
      if state.started[item] >= needed[item] or not ready(item, state, policy): continue
      let
        rank = priority(item, state, policy)
        wait = waitFor(price(item), state, rate)
      delay = min(delay, wait)
      if rank < reservePriority:
        reservePriority = rank
        reserved = item.ord
      if wait == 0 and rank < selectedPriority:
        selectedPriority = rank
        selected = item.ord
    if policy.techReserve and reserved >= 0 and reserved != selected and
        reservePriority <= 18:
      delay = min(staffing, min(nextEvent(state) - state.tick, waitFor(price(Item(reserved)), state, rate)))
      selected = -1
    if selected >= 0:
      start(Item(selected), state, result, economy)
    else:
      doAssert delay > 0
      for store in Store: state.funds[store] += delay.float * rate[store]
      state.tick += delay
  result.time = Horizon

proc planKey(plan: Plan): string =
  result = $plan.policy.goldStart & "/" & $plan.policy.buildFrom & "/" &
    $plan.policy.rebalance & "/" & plan.rallies.join(",")
  for order in plan.orders:
    result.add "/" & order.item
    if order.casterIndex >= 0: result.add ":" & $order.casterIndex & "x" & $order.count

proc groupKey(plan: Plan): string =
  let p = plan.policy
  result = $p.goldStart & "/" & $plan.rallies.len & "/" & $p.barracks &
    "/" & $p.churches & "/" & $p.warlocks & "/" & $p.buildFrom & "/" & $p.mill &
    "/" & $p.rebalance

iterator openings(): tuple[goldStart, goldStaff, workers: int] =
  for goldStart in 1 .. StartingPeons.int:
    for workers in 0 .. 10:
      for goldStaff in goldStart .. min(goldStart + workers, 8):
        yield (goldStart, goldStaff, workers)

iterator investments(target: Target, minimum: Count): tuple[
    barracks, churches, warlocks: int, buildFrom: Store, mill: bool] =
  let
    maxBarracks =
      if minimum[Archer] + minimum[Soldier] >= 6: 3
      elif minimum[Rider] + minimum[Catapult] >= 2: 2
      else: 1
    maxChurches = if target.spiders > 0: 3 elif minimum[Church] > 0: 2 else: 1
    maxWarlocks = max(1, target.spiders)
  for barracks in 1 .. maxBarracks:
    for churches in 1 .. maxChurches:
      for warlocks in target.minimumWarlocks .. maxWarlocks:
        for buildFrom in Store:
          yield (barracks, churches, warlocks, buildFrom, false)
          if minimum[Mill] == 0: yield (barracks, churches, warlocks, buildFrom, true)

iterator priorities(minimum: Count, workers: int, expansion: bool): tuple[
    military, spells, archers, expansion, reserve, rebalance: bool] =
  for military in false .. (workers > 0):
    for spells in false .. (minimum[Church] > 0):
      for archers in false .. (minimum[Archer] > 0 and minimum[Soldier] > 0):
        for reserve in [false, true]:
          for rebalance in [false, true]:
            for expand in false .. expansion:
              yield (military, spells, archers, expand, reserve, rebalance)

iterator expansionStaffing(target: Target, expansion: bool): int =
  if expansion:
    yield StandardExpansionWorkers
    if target.items[Spiders] > 0 or target.items[Daemon] > 0:
      for workers in [6, 9, 12]: yield workers
  else:
    yield 0

proc candidates(target: Target, economy: Economy, limit: int, expansion = false): seq[Plan] =
  ## Enumerate economy and production investments. Rank the feasible schedules
  ## and include openings which trade off modeled time for different bottlenecks.
  let minimum = parts(target, Policy(barracks: 1, churches: 1, warlocks: target.minimumWarlocks))
  var ranked: seq[Plan]
  var fastest: int = Horizon
  for expansionWorkers in expansionStaffing(target, expansion):
    for opening in openings():
      for investment in investments(target, minimum):
        for priority in priorities(minimum, opening.workers, expansion):
          let policy = Policy(goldStart: opening.goldStart, goldStaff: opening.goldStaff,
            workers: opening.workers, barracks: investment.barracks, churches: investment.churches,
            warlocks: investment.warlocks, buildFrom: investment.buildFrom,
            mill: investment.mill,
            militaryFirst: priority.military, spellsFirst: priority.spells,
            archerFirst: priority.archers, techReserve: priority.reserve,
            rebalance: priority.rebalance, expansionWorkers: expansionWorkers,
            expansionFirst: priority.expansion)
          let plan = schedule(target, policy, economy)
          if plan.time >= Horizon or plan.time > fastest + 120 * TickRate.int: continue
          fastest = min(fastest, plan.time)
          ranked.add plan
  ranked.sort(proc(a, b: Plan): int =
    result = cmp(a.time, b.time)
    if result == 0: result = cmp(a.orders.len, b.orders.len))
  var orders, configurations: HashSet[string]
  for index, plan in ranked:
    if result.len == (limit + 1) div 2: break
    let key = planKey(plan)
    if index > 0 and plan.time > ranked[0].time + 90 * TickRate.int: break
    if key in orders: continue
    result.add plan
    orders.incl key
    configurations.incl groupKey(plan)
  for plan in ranked:
    if result.len == limit: break
    let
      key = planKey(plan)
      group = groupKey(plan)
    if key in orders or group in configurations: continue
    result.add plan
    orders.incl key
    configurations.incl group

proc targetJson(target: Target): JsonNode =
  result = newJObject()
  for item, amount in target.items:
    if amount == 0: continue
    case item
    of Spiders: result[$SpiderUnit] = %target.spiders
    of Daemon: result[$SummonUnit] = %1
    else: result[name(item)] = %amount

proc budgetFloor(target: Target): JsonNode =
  ## Minimum upfront bill, before harvest, with one of each required facility.
  let minimum = parts(target, Policy(barracks: 1, churches: 1, warlocks: target.minimumWarlocks))
  var
    gold, wood: int
    items = newJObject()
  for item, count in minimum:
    if count == 0: continue
    let cost = price(item)
    items[name(item)] = %count
    gold += cost.gold * count
    wood += cost.wood * count
  %*{"gold": gold, "wood": wood, "items": items}

proc planJson(plan: Plan, goalId: string, index: int): JsonNode =
  let policy = plan.policy
  var actions = newJArray()
  for order in plan.orders:
    let item = %*{"kind": order.kind, "item": order.item,
      "count": order.count, "second": order.second}
    if order.casterIndex >= 0: item["casterIndex"] = %order.casterIndex
    actions.add item
  let expansion = policy.expansionWorkers > 0
  let version = if expansion: "-exp-" else: "-"
  let expansionMineSplit =
    if policy.expansionWorkers <= StandardExpansionWorkers: [2, 1]
    else: [(policy.expansionWorkers + 1) div 2, policy.expansionWorkers div 2]
  %*{"planId": goalId & version & $(index + 1), "plannedSeconds": seconds(plan.time),
    "initialGoldWorkers": policy.goldStart, "workerRally": plan.rallies,
    "builderResource": (if policy.buildFrom == Gold: "gold" else: "wood"),
    "reassignWhenFunded": policy.rebalance, "goldWorkersAfterWood": 6,
    "expansion": expansion, "expansionMineSplit": expansionMineSplit,
    "priorityMode": (if policy.techReserve: "strict" else: "opportunistic"),
    "actions": actions}

proc buildOrderReport(limit: int, filter: string, economy: Economy, mode: string): JsonNode =
  if limit <= 0: raise newException(ValueError, "candidates-per-goal must be positive")
  if mode notin ["both", "one-base", "expansion"]:
    raise newException(ValueError, "mode must be both, one-base, or expansion")
  if min(economy.hallGoldSeconds, min(economy.hallWoodSeconds, economy.millWoodSeconds)) <= 0 or
      economy.goldCapPerSecond <= 0 or economy.expansionGoldSeconds <= 0 or
      economy.buildWalkSeconds < 0 or economy.expansionWalkSeconds < 0:
    raise newException(ValueError, "harvest cycles and throughput must be positive, and construction travel cannot be negative")
  var goals = newJArray()
  for target in milestones():
    if filter != "all" and filter != target.id: continue
    var choices = newJArray()
    let main = if mode == "expansion": @[] else: candidates(target, economy, limit)
    let highTier = target.id in ["mixed", "riders", "catapults", "spiders", "daemon", "guard-towers", "cannon-towers"]
    let expanded = if mode == "expansion" or (highTier and mode == "both"):
        candidates(target, economy, if mode == "expansion": limit else: max(4, limit div 2), expansion = true)
      else: @[]
    if main.len == 0 and expanded.len == 0:
      raise newException(ValueError, "no feasible model schedule for " & target.id)
    for index, plan in main:
      choices.add planJson(plan, target.id, index)
    for index, plan in expanded:
      choices.add planJson(plan, target.id, index)
    let first = if main.len > 0: main[0] else: expanded[0]
    let goal = %*{"id": target.id, "title": target.title, "targets": targetJson(target),
      "plannedSeconds": seconds(first.time), "minimumCost": budgetFloor(target),
      "candidates": choices}
    if expanded.len > 0: goal["expansionPlannedSeconds"] = %seconds(expanded[0].time)
    goals.add goal
  if goals.len == 0: raise newException(ValueError, "unknown milestone " & filter)
  %*{"scenario": {"seed": 42, "map": "Battle Map", "players": 2,
    "tickRate": TickRate, "startingGold": StartingGold, "startingWood": StartingWood,
    "startingWorkers": StartingPeons, "startingFoodCap": BuildingTable[TownHallBuilding].foodProvided,
    "economy": economy}, "goals": goals}

proc buildOrderReport*(limit: int, filter = "all", mode = "both"): JsonNode =
  ## Search from standard initial economy assumptions without a running game.
  buildOrderReport(limit, filter, NominalEconomy, mode)

when isMainModule:
  if paramCount() notin 1 .. 5:
    quit "Usage: build_order_plan output.json [candidates-per-goal] [all|goal-id] [economy.json|-] [both|one-base|expansion]"
  let
    limit = if paramCount() >= 2: parseInt(paramStr(2)) else: 24
    filter = if paramCount() >= 3: paramStr(3) else: "all"
  if limit <= 0: quit "candidates-per-goal must be positive"
  var economy = NominalEconomy
  if paramCount() >= 4 and paramStr(4) != "-":
    let overrides = parseFile(paramStr(4))
    economy.hallGoldSeconds = overrides["hallGoldSeconds"].getFloat
    economy.hallWoodSeconds = overrides["hallWoodSeconds"].getFloat
    economy.millWoodSeconds = overrides["millWoodSeconds"].getFloat
    economy.goldCapPerSecond = overrides["goldCapPerSecond"].getFloat
    economy.buildWalkSeconds = overrides["buildWalkSeconds"].getFloat
    if overrides.hasKey("expansionWalkSeconds"):
      economy.expansionWalkSeconds = overrides["expansionWalkSeconds"].getFloat
    if overrides.hasKey("expansionGoldSeconds"):
      economy.expansionGoldSeconds = overrides["expansionGoldSeconds"].getFloat
  try:
    let mode = if paramCount() == 5: paramStr(5) else: "both"
    let report = buildOrderReport(limit, filter, economy, mode)
    writeFile(paramStr(1), report.pretty & "\n")
  except ValueError as error:
    quit error.msg
