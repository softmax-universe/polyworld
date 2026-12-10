## Human build queues through authoritative packets and saved playback.
import jsony, polyworld/[rooms, roomclients, tapes]
import ../[multiplayer, presets, sim, replays, content, controls, maps]

const
  FarmCost = BuildingTable[FarmBuilding]
  NeededWood = max(0'i32, FarmCost.wood +
    BuildingTable[LumberMillBuilding].wood - StartingWood)
  WoodTrips = (NeededWood + WoodPerTrip - 1) div WoodPerTrip
  Duration = FarmCost.buildTicks +
    BuildingTable[LumberMillBuilding].buildTicks +
    WoodTrips * (ChopTicks + TickRate * 30) + TickRate * 30

proc clientFor(id: uint32): RoomClient =
  ## Creates a paired room with the ordinary generated match start.
  var config = defaultConfig(2)
  config.maxTicks = Duration
  config.mapSettings = MapSettings(layout: RandomLayout, size: 90, expansions: 0)
  result = RoomClient(identity: lvdIdentity(), participant: id, match: 1,
    began: true, welcomed: true, connected: true)
  result.snapshot = RoomMessage(kind: RoomState, revision: 2, phase: Playing,
    tickRate: uint32(TickRate), payload: config.toJson(), seats: @[
      Seat(owner: 1, name: "Human"), Seat(owner: 2, name: "Human")], participants: @[
      Participant(id: 1, name: "Alice"), Participant(id: 2, name: "Bob")])
  result.initialSnapshot = result.snapshot
  result.appliedSeats = result.snapshot.seats

proc takeCommands(session: NetworkMatch): seq[Command] =
  ## Captures human submissions without changing authoritative state.
  let before = session.game.stateHash()
  session.flushSubmissions()
  doAssert session.game.stateHash() == before,
    "Submitting build plans must not mutate authority"
  for bytes in session.client.outgoing:
    let message = decode(bytes)
    if message.kind == SubmitCommand:
      result.add Command(participant: session.client.participant,
        seat: message.seat, sequence: message.sequence, payload: message.payload)
  session.client.outgoing.setLen(0)

proc buildingAt(w: World, origin: Tile2): Building =
  ## Finds a real construction site without treating plans as buildings.
  result.id = NoEntity
  for building in w.buildings:
    if building.owner == 0 and building.origin == origin:
      return building

proc replayMatches(map: MapData, data: ReplayData, initialFoodCap = -1'i32) =
  let
    playback = newGame(map, Duration, data.header.setup.diplomacySettings)
    cursor = initReplayPlayer(data)
  if initialFoodCap >= 0: playback.world.players[0].foodCap = initialFoodCap
  proc replay(w: World) =
    ## Replays the recorded commands without injecting sites or resources.
    var action: ReplayAction
    while cursor.takeActionAt(uint32(w.tick), action):
      doAssert w.applyReplayAction(action)
  for hash in data.hashes:
    playback.world.tickWorld(replay)
    doAssert playback.stateHash() == hash,
      "The saved production queue must reproduce every authoritative hash"
  doAssert cursor.finished

clearPlayerCommands()
let
  a = prepareNetworkMatch(clientFor(1), ["", ""])
  b = prepareNetworkMatch(clientFor(2), ["", ""])
  event = RoomMessage(kind: BeginMatch, revision: 2, match: 1,
    hash: setupHash(a.client.snapshot))
a.start(event)
b.start(event)
let world = a.game.world
var
  builder: Unit
  first = NoTile
  second = NoTile
  destination = NoTile
  dropped = NoTile
for unit in world.units:
  if unit.owner != 0:
    continue
  for y in unit.tile.y.int32 - 6 .. unit.tile.y.int32 + 6:
    for x in unit.tile.x.int32 - 6 .. unit.tile.x.int32 + 6:
      if tileDistance(unit.tile, tile2(x, y)) == 6 and
          world.canPlace(0, FarmBuilding, x, y, unit.id):
        builder = unit
        first = tile2(x, y)
        break
    if builder != nil:
      break
  if builder != nil:
    break
doAssert builder != nil
for radius in 4'i32 .. 10'i32:
  for y in first.y.int32 - radius .. first.y.int32 + radius:
    for x in first.x.int32 - radius .. first.x.int32 + radius:
      let origin = tile2(x, y)
      if tileDistance(first, origin) == radius and
          world.canPlace(0, LumberMillBuilding, x, y, builder.id):
        second = origin
        break
    if second != NoTile:
      break
  if second != NoTile:
    break
doAssert second != NoTile
for y in second.y.int32 - 3 .. second.y.int32 + 3:
  for x in second.x.int32 - 3 .. second.x.int32 + 3:
    if world.tileFree(x, y) and
      tileDistance(first, tile2(x, y)) >= 4 and
      tileDistance(builder.tile, tile2(x, y)) >= 3 and
      not second.covers(BuildingTable[LumberMillBuilding].footprint, x, y):
        destination = tile2(x, y)
        break
  if destination != NoTile:
    break
doAssert destination != NoTile
for y in first.y.int32 - 10 .. first.y.int32 + 10:
  for x in first.x.int32 - 10 .. first.x.int32 + 10:
    let origin = tile2(x, y)
    if tileDistance(first, origin) >= 6 and tileDistance(second, origin) >= 6 and
        world.canPlace(0, FarmBuilding, x, y, builder.id):
      dropped = origin
      break
  if dropped != NoTile: break
doAssert dropped != NoTile
var workers: seq[Unit]
for unit in world.units:
  if unit.owner == 0 and unit.id != builder.id:
    workers.add unit
doAssert workers.len >= 2
let
  miner = workers[0]
  scoutBuilder = workers[1]
  woodcutter = miner
  tree = world.nearestTree(woodcutter.tile)
var
  mine = NoEntity
  mineDistance = int32.high
  enemyHall: Building
for building in world.buildings:
  if building.kind == TownHallBuilding and building.owner == 1:
    enemyHall = building
  if building.kind == GoldMineBuilding:
    let distance = tileDistance(miner.tile, building.origin)
    if distance < mineDistance:
      mine = building.id
      mineDistance = distance
doAssert mine != NoEntity and tree >= 0
doAssert enemyHall.id != NoEntity and not world.buildingVisible(0, enemyHall)

queueMove(0, builder.id, destination.x.int32, destination.y.int32)
queueBuild(0, builder.id, FarmBuilding.ord.int32,
  first.x.int32, first.y.int32, append = true)
queueBuild(0, builder.id, LumberMillBuilding.ord.int32,
  second.x.int32, second.y.int32, append = true)
queueMove(0, builder.id, destination.x.int32, destination.y.int32,
  append = true)
queueBuild(0, scoutBuilder.id, FarmBuilding.ord.int32,
  enemyHall.origin.x, enemyHall.origin.y)
queueBuild(0, builder.id, FarmBuilding.ord.int32,
  dropped.x.int32, dropped.y.int32, append = true)
var commands = a.takeCommands()
doAssert commands.len == 6
let
  firstOrder = decodeSubmission(commands[1].payload)
  appended = decodeSubmission(commands[2].payload)
doAssert firstOrder.kind == ActionBuild and firstOrder.append
doAssert appended.kind == ActionBuild and appended.append
doAssert appended.entityId == builder.id
doAssert appended.first == LumberMillBuilding.ord.int32
doAssert appended.second == second.x.int32
doAssert appended.third == second.y.int32
doAssert decodeSubmission(appended.encodeSubmission()) == appended
var
  travellingToFarm, started, waited, supplied, completed: bool
  plannedInFog, discoveredHall: bool
  droppedTicket: int32
  waitingTicks = 0
  waitingClone: World
for tick in 1'u32 .. uint32(Duration):
  let packet = RoomMessage(kind: TickPacket,
    seats: a.client.snapshot.seats, match: 1, tick: tick,
    commands: commands)
  a.applyPacket(packet)
  b.applyPacket(packet)
  b.client.outgoing.setLen(0)
  commands.setLen(0)
  doAssert a.game.stateHash() == b.game.stateHash(),
    "Queued construction must produce identical peer hashes every tick"
  if tick >= uint32(DecisionTicks) and not discoveredHall:
    if world.buildingVisible(0, enemyHall):
      doAssert plannedInFog and not scoutBuilder.hasBuildPlan
      doAssert world.buildingAt(enemyHall.origin).id == NoEntity
      discoveredHall = true
    else:
      doAssert scoutBuilder.hasBuildPlan and scoutBuilder.targetTile == enemyHall.origin,
        "A hidden enemy Town Hall must allow the farm ghost on both peers"
      plannedInFog = true
  let
    farm = world.buildingAt(first)
    mill = world.buildingAt(second)
  if tick >= uint32(DecisionTicks) and farm.id == NoEntity:
    # The plain scout order prepays. Its refund becomes available once the
    # enemy hall is seen.
    let
      reservedGold = if scoutBuilder.hasBuildPlan: FarmCost.gold else: 0
      reservedWood = if scoutBuilder.hasBuildPlan: FarmCost.wood else: 0
    doAssert world.players[0].gold == StartingGold - reservedGold
    doAssert world.players[0].wood == StartingWood - reservedWood
  if tick == uint32(DecisionTicks):
    doAssert farm.id == NoEntity and mill.id == NoEntity
    doAssert builder.state == UnitMoving
    doAssert not builder.orderQueue[0].buildPaid and not builder.orderQueue[1].buildPaid
    doAssert scoutBuilder.buildPlanPaid
    doAssert builder.orderQueue.len == 4 and builder.orderQueue[^1].kind == ActionBuild
    droppedTicket = builder.orderQueue[^1].buildTicket
    doAssert droppedTicket > 0
    doAssert a.game.applyCancelQueuedBuild(0, builder.id, droppedTicket)
    doAssert builder.orderQueue[^1].buildTicket == droppedTicket
    let snapshot = world.clone()
    let savedBuilder = snapshot.units[snapshot.unitIndex(builder.id)]
    doAssert not savedBuilder.orderQueue[0].buildPaid
    doAssert Game(world: snapshot).stateHash() == a.game.stateHash()
    inc savedBuilder.orderQueue[0].buildTicket
    doAssert Game(world: snapshot).stateHash() != a.game.stateHash()
  if tick == 2 * uint32(DecisionTicks):
    doAssert builder.orderQueue.len == 3 and builder.orderQueue[^1].kind == ActionMove
    doAssert world.buildingAt(dropped).id == NoEntity
  if not travellingToFarm and builder.hasBuildPlan and builder.targetTile == first:
    travellingToFarm = true
    doAssert not builder.buildPlanPaid and farm.id == NoEntity
    let snapshot = world.clone()
    doAssert Game(world: snapshot).stateHash() == a.game.stateHash()
    snapshot.units[snapshot.unitIndex(builder.id)].buildPlanPaid = true
    doAssert Game(world: snapshot).stateHash() != a.game.stateHash()
  if not started and farm.id != NoEntity:
    started = true
    doAssert farm.kind == FarmBuilding
    doAssert discoveredHall, "The first deferred farm needs the scout's refund"
    doAssert mill.id == NoEntity,
      "A future plan must not create a site immediately"
    doAssert world.players[0].gold == StartingGold - FarmCost.gold
    doAssert world.players[0].wood == StartingWood - FarmCost.wood
    doAssert builder.orderQueue.len == 2
    doAssert builder.orderQueue[0].kind == ActionBuild
    doAssert builder.orderQueue[0].third == second.y.int32
  if farm.id != NoEntity and farm.state == BuildingComplete and not supplied:
    doAssert mill.id == NoEntity
    doAssert builder.orderQueue.len > 0 and builder.orderQueue[^1].kind == ActionMove,
      "An unaffordable build must retain the move behind it"
    let plannedMill = Building(origin: second,
      footprint: BuildingTable[LumberMillBuilding].footprint)
    if constructionInRange(plannedMill, builder):
      inc waitingTicks
      if waitingClone == nil:
        waitingClone = world.clone()
      else:
        waitingClone.tickWorld(nil)
        doAssert Game(world: waitingClone).stateHash() == a.game.stateHash(),
          "Clones at an unfunded site must preserve the pending build and move"
    doAssert world.players[0].gold == StartingGold - FarmCost.gold
    doAssert world.players[0].wood == StartingWood - FarmCost.wood
    if waitingTicks >= DecisionTicks * 2:
      waited = true
      queueHarvest(0, miner.id, mine, 0)
      # The second worker supplies one gold load, then the needed lumber.
      queueHarvest(0, woodcutter.id, tree, 1, append = true)
      supplied = true
  if mill.id != NoEntity:
    doAssert waited, "The second site must wait for real harvested resources"
    if mill.state == BuildingUnderConstruction:
      doAssert constructionInRange(mill, builder)
    doAssert farm.id != NoEntity and farm.state == BuildingComplete,
      "The first building must finish before the second site starts"
    if mill.state == BuildingComplete and builder.state == UnitIdle and
        builder.orderQueue.len == 0:
      completed = true
      doAssert builder.tile == destination,
        "The final move must execute after both buildings complete"
      break
  commands = a.takeCommands()
doAssert discoveredHall, "Scouting the enemy Town Hall must clear the farm ghost"
doAssert travellingToFarm and started and waited and completed,
  "Queued builds must resume after harvesting and finish their final move"
doAssert world.players[0].goldGathered >= GoldPerTrip
doAssert world.players[0].woodGathered >= WoodPerTrip

let data = decodeReplay(encodeReplay(a.game.recorder.data))
doAssert data.actions.len == 9
doAssert data.actions[0].kind == ActionMove and not data.actions[0].append
doAssert data.actions[1].kind == ActionBuild and data.actions[1].append
doAssert data.actions[2].kind == ActionBuild and data.actions[2].append
doAssert data.actions[2].third == second.y.int32
doAssert data.actions[3].kind == ActionMove and data.actions[3].append
doAssert data.actions[4].kind == ActionBuild and data.actions[4].entityId == scoutBuilder.id
doAssert data.actions[5].kind == ActionBuild and data.actions[5].entityId == builder.id
doAssert data.actions[6].kind == ActionCancelQueuedBuild
doAssert data.actions[6].entityId == builder.id and data.actions[6].first == droppedTicket
replayMatches(world.map, data)

block invalidBuildPayloadsAreRejected:
  var valid = appended
  valid.tick = uint32(DecisionTicks)
  valid.validateAction(data.header.setup)
  for variant in 0 .. 5:
    var bad = valid
    case variant
    of 0:
      bad.first = BuildableHigh.ord.int32 + 1
    of 1:
      bad.entityId = FirstBuildingId
    of 2:
      bad.second = -1
    of 3:
      bad.third = data.header.setup.gridTiles.int32
    of 4:
      bad.offset = fixedVec2(0.1'fx, 0'fx)
    else:
      bad.kind = ActionKindHigh + 1
    var refused = false
    try:
      bad.validateAction(data.header.setup)
    except ReplayError:
      refused = true
    doAssert refused, "Invalid queued build payload must fail validation"

block aTownHallCanTrainWhileAWorkerTravelsAndKeepsItsRepeatOnBothPeers:
  clearPlayerCommands()
  let
    alice = prepareNetworkMatch(clientFor(1), ["", ""])
    bob = prepareNetworkMatch(clientFor(2), ["", ""])
  alice.start(event)
  bob.start(event)
  let
    w = alice.game.world
    peonCost = unitOf(0, PeonUnit)
    originalFood = w.players[0].foodUsed
  w.players[0].foodCap = originalFood
  bob.game.world.players[0].foodCap = originalFood
  doAssert FarmCost.gold + peonCost.gold <= StartingGold
  doAssert FarmCost.gold + 2 * peonCost.gold > StartingGold
  doAssert 2 * FarmCost.gold + peonCost.gold > StartingGold
  var hallIndex = -1
  for index, building in w.buildings:
    if building.owner == 0 and building.kind == TownHallBuilding:
      hallIndex = index
      break
  doAssert hallIndex >= 0
  let
    hall = w.buildings[hallIndex].id
    worker = w.units[w.unitIndex(builder.id)]
  queueBuild(0, builder.id, FarmBuilding.ord.int32,
    first.x.int32, first.y.int32, append = true)
  queueBuild(0, builder.id, FarmBuilding.ord.int32,
    second.x.int32, second.y.int32, append = true)
  queueRepeatTraining(0, hall, true)
  queueTrain(0, hall, PeonUnit.ord.int32, deferred = true)
  var packets = alice.takeCommands()
  doAssert packets.len == 4
  let
    switchOn = decodeSubmission(packets[2].payload)
    deferredTrain = decodeSubmission(packets[3].payload)
  doAssert switchOn.kind == ActionRepeatTraining and switchOn.first == 1
  doAssert deferredTrain.kind == ActionTrain and deferredTrain.append
  var
    originalTicket, repeatTicket: int32
    startedTraining, startedConstruction, waitedForFood, removedRepeat: bool
  for tick in 1'u32 .. Duration.uint32:
    let packet = RoomMessage(kind: TickPacket,
      seats: alice.client.snapshot.seats, match: 1, tick: tick,
      commands: packets)
    alice.applyPacket(packet)
    bob.applyPacket(packet)
    bob.client.outgoing.setLen(0)
    doAssert alice.game.stateHash() == bob.game.stateHash()
    let
      current = w.buildings[hallIndex]
      farm = w.buildingAt(first)
    if tick == DecisionTicks.uint32:
      doAssert current.repeatTraining and current.queueLength == 1
      originalTicket = current.queueTickets[0]
      doAssert originalTicket > 0 and farm.id == NoEntity
    if not startedTraining and current.queueFunding[0] == TrainingDeferredFunded:
      startedTraining = true
      doAssert farm.id == NoEntity and worker.hasBuildPlan and worker.targetTile == first,
        "An earlier construction plan must let the ready Town Hall fund a worker"
      doAssert current.queueTickets[0] == originalTicket
      doAssert w.players[0].gold == StartingGold - peonCost.gold
      doAssert w.players[0].wood == StartingWood - peonCost.wood
      doAssert w.players[0].foodUsed == originalFood
    if current.queueLength == 1 and current.queueFunding[0] == TrainingDeferredFunded and
        current.trainTicks == 0:
      waitedForFood = true
      doAssert current.queueTickets[0] == originalTicket and w.players[0].foodUsed == originalFood
    if not startedConstruction and farm.id != NoEntity:
      startedConstruction = true
      doAssert startedTraining and w.buildingAt(second).id == NoEntity
      doAssert w.players[0].gold == StartingGold - FarmCost.gold - peonCost.gold
      doAssert w.players[0].wood == StartingWood - FarmCost.wood - peonCost.wood
    if repeatTicket == 0 and w.players[0].unitsTrained == 1:
      doAssert waitedForFood and farm.state == BuildingComplete
      doAssert current.queueLength == 1 and current.queueFunding[0] == TrainingWaiting
      repeatTicket = current.queueTickets[0]
      doAssert repeatTicket > originalTicket
      queueCancelTraining(0, hall, repeatTicket)
      queueRepeatTraining(0, hall, false)
    elif repeatTicket > 0 and current.queueLength == 0 and not current.repeatTraining:
      removedRepeat = true
      doAssert w.players[0].gold == StartingGold - FarmCost.gold - peonCost.gold
      doAssert w.players[0].wood == StartingWood - FarmCost.wood - peonCost.wood
      doAssert w.players[0].foodUsed == originalFood + peonCost.food
      break
    packets = alice.takeCommands()
  doAssert startedTraining and startedConstruction and waitedForFood and repeatTicket > 0 and removedRepeat
  let saved = decodeReplay(encodeReplay(alice.game.recorder.data))
  doAssert saved.actions.len == 6
  doAssert saved.actions[2].kind == ActionRepeatTraining and saved.actions[2].first == 1
  doAssert saved.actions[3].kind == ActionTrain and saved.actions[3].append
  doAssert saved.actions[4].kind == ActionCancelTraining and saved.actions[4].first == repeatTicket
  doAssert saved.actions[5].kind == ActionRepeatTraining and saved.actions[5].first == 0
  replayMatches(w.map, saved, initialFoodCap = originalFood)

block aBarracksBlueprintKeepsTrainingRepeatAndRallyOnBothPeers:
  clearPlayerCommands()
  let
    alice = prepareNetworkMatch(clientFor(1), ["", ""])
    bob = prepareNetworkMatch(clientFor(2), ["", ""])
  alice.start(event)
  bob.start(event)
  let
    w = alice.game.world
    worker = w.units[w.unitIndex(builder.id)]
    logger = w.units[w.unitIndex(woodcutter.id)]
    tree = w.nearestTree(logger.tile)
    barracksCost = BuildingTable[BarracksBuilding]
    soldierCost = unitOf(0, SoldierUnit)
    initialFood = w.players[0].foodUsed
  doAssert tree >= 0
  doAssert StartingWood < barracksCost.wood

  var origin = NoTile
  for radius in 6'i32 .. 10'i32:
    for y in worker.tile.y.int32 - radius .. worker.tile.y.int32 + radius:
      for x in worker.tile.x.int32 - radius .. worker.tile.x.int32 + radius:
        if tileDistance(worker.tile, tile2(x, y)) == radius and
            w.canPlace(0, BarracksBuilding, x, y, worker.id):
          origin = tile2(x, y)
          break
      if origin != NoTile: break
    if origin != NoTile: break
  doAssert origin != NoTile
  var rally = NoTile
  for y in origin.y.int32 - 4 .. origin.y.int32 + 4:
    for x in origin.x.int32 - 4 .. origin.x.int32 + 4:
      let tile = tile2(x, y)
      if tileDistance(origin, tile) == 4 and w.tileFree(x, y):
        rally = tile
        break
    if rally != NoTile: break
  doAssert rally != NoTile
  queueBuild(0, worker.id, BarracksBuilding.ord.int32,
    origin.x.int32, origin.y.int32, append = true)
  queueHarvest(0, logger.id, tree, 1)
  var packets = alice.takeCommands()
  doAssert packets.len == 2

  var
    producer, firstTicket, cancelledTicket: int32
    completedAt: uint32
    laidFoundation, startedTraining, repeated: bool
  for tick in 1'u32 .. Duration.uint32:
    let decision = tick mod DecisionTicks.uint32 == 0
    let packet = RoomMessage(kind: TickPacket,
      seats: alice.client.snapshot.seats, match: 1, tick: tick,
      commands: (if decision: packets else: @[]))
    alice.applyPacket(packet)
    bob.applyPacket(packet)
    alice.client.outgoing.setLen(0)
    bob.client.outgoing.setLen(0)
    if decision: packets.setLen(0)
    doAssert alice.game.stateHash() == bob.game.stateHash()

    if tick == DecisionTicks.uint32:
      for order in worker.plannedBuilds:
        if order.first == BarracksBuilding.ord and tile2(order.second, order.third) == origin:
          producer = order.buildId
      doAssert producer.isPlayerBuildingId and w.buildingIndex(producer) < 0
      doAssert w.productionSite(producer).origin == origin
      queueRepeatTraining(0, producer, true)
      queueTrain(0, producer, SoldierUnit.ord.int32, deferred = true)
      queueTrain(0, producer, SoldierUnit.ord.int32, deferred = true)
      queueSetRally(0, producer, rally.x, rally.y)
      packets = alice.takeCommands()
      doAssert packets.len == 4
      for i, command in packets:
        let action = decodeSubmission(command.payload)
        doAssert action.entityId == producer
        if i == 0:
          doAssert action.kind == ActionRepeatTraining and action.first == 1
        elif i == 3:
          doAssert action.kind == ActionSetRally
          doAssert tile2(action.first, action.second) == rally
        else:
          doAssert action.kind == ActionTrain and action.append
    if producer == NoEntity: continue
    let site = w.productionSite(producer)
    doAssert site.id == producer and site.origin == origin
    if tick == 2 * DecisionTicks.uint32:
      doAssert w.buildingIndex(producer) < 0
      doAssert site.repeatTraining and site.queueLength == 2
      doAssert site.hasRally and site.rally == rally
      firstTicket = site.queueTickets[0]
      cancelledTicket = site.queueTickets[1]
      doAssert firstTicket > 0 and cancelledTicket > firstTicket
      queueCancelTraining(0, producer, cancelledTicket)
      queueClearRally(0, producer)
      packets = alice.takeCommands()
      doAssert packets.len == 2
    if tick == 3 * DecisionTicks.uint32:
      doAssert w.buildingIndex(producer) < 0
      doAssert site.queueLength == 1 and site.queueTickets[0] == firstTicket
      doAssert not site.hasRally and site.rally == NoTile
      doAssert w.players[0].gold == StartingGold
      doAssert w.players[0].wood == StartingWood
      queueSetRally(0, producer, rally.x, rally.y)
      packets = alice.takeCommands()
      doAssert packets.len == 1
    if tick >= 4 * DecisionTicks.uint32:
      doAssert site.hasRally and site.rally == rally
    if tick < 2 * DecisionTicks.uint32: continue

    doAssert site.repeatTraining
    if w.buildingIndex(producer) < 0:
      doAssert site.queueFunding[0] == TrainingWaiting and site.trainTicks == 0
      doAssert w.players[0].gold == StartingGold and w.players[0].foodUsed == initialFood
      continue
    if site.state == BuildingComplete and completedAt == 0: completedAt = tick
    if site.state == BuildingUnderConstruction:
      laidFoundation = true
      doAssert site.queueLength == 1 and site.queueTickets[0] == firstTicket
      doAssert site.queueFunding[0] == TrainingWaiting and site.trainTicks == 0
      doAssert w.players[0].gold == StartingGold - barracksCost.gold
      doAssert w.players[0].foodUsed == initialFood
    elif site.queueFunding[0] == TrainingDeferredFunded:
      if not startedTraining:
        doAssert completedAt > 0 and tick <= completedAt + 1
      startedTraining = true
      doAssert site.queueTickets[0] == firstTicket
      doAssert w.players[0].gold == StartingGold - barracksCost.gold - soldierCost.gold
      doAssert w.players[0].foodUsed == initialFood
    elif w.players[0].unitsTrained == 1:
      doAssert site.queueLength == 1 and site.queueFunding[0] == TrainingWaiting
      doAssert site.queueTickets[0] > cancelledTicket
      doAssert w.players[0].foodUsed == initialFood + soldierCost.food
      let trainee = w.units[^1]
      doAssert trainee.kind == SoldierUnit and trainee.hasGoal and trainee.goal == rally
      repeated = true
      break
  doAssert laidFoundation and startedTraining and repeated
  let saved = decodeReplay(encodeReplay(alice.game.recorder.data))
  doAssert saved.actions.len == 9
  doAssert saved.actions[^3].kind == ActionCancelTraining
  doAssert saved.actions[^3].entityId == producer and saved.actions[^3].first == cancelledTicket
  doAssert saved.actions[^2].kind == ActionClearRally and saved.actions[^2].entityId == producer
  doAssert saved.actions[^1].kind == ActionSetRally and saved.actions[^1].entityId == producer
  replayMatches(w.map, saved)

echo "Build queues: human controls, funding rotation, blueprint training, repeat, peers and replay passed"
