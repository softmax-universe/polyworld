## Player commands for Light vs Dark.
##
## Graphics queues intents. The decide tick applies them through the Game
## `apply*` wrappers that also record the tape.

import
  std/[monotimes, strutils],
  sim, content, replays

type
  PurchaseShortfall* = tuple[gold, wood: int64]

  PlayerCommandKind* = enum
    CommandMove
    CommandAttackMove
    CommandAttack
    CommandAttackGround
    CommandHoldFire
    CommandHoldPosition
    CommandFireOnMove
    CommandAutoHeal
    CommandAutoRaise
    CommandSelfPreservation
    CommandSurrender
    CommandHarvest
    CommandDeposit
    CommandRepair
    CommandBuild
    CommandTrain
    CommandRepeatTraining
    CommandResearch
    CommandCast
    CommandRally
    CommandClearRally
    CommandCancel
    CommandCancelTraining
    CommandCancelResearch
    CommandUpgradeTower

  PlayerCommand* = object
    kind*: PlayerCommandKind
    player*: int32
    entityId*: int32
    first*: int32
    second*: int32
    third*: int32
    append*: bool
    offset*: FixedVec2

  ProductionReservation = object
    world: World
    command: PlayerCommand
    sequence: uint64
    cancelOnAcceptance: bool

var
  pending: seq[PlayerCommand]
  inFlight: seq[ProductionReservation]
  pendingVersion: uint64
  previewBase: World
  previewResult: World
  previewTick: int32
  previewEpoch: uint64
  previewVersion: uint64
  previewAppliedLen: int
  previewNeedsRebuild: bool
  rotationWorld: World
  feedbackWorld: World
  feedbackPlayer = -1'i32
  feedbackMessage: string
  feedbackExpires: int64
  lastProducer = NoEntity
  pendingBuild*: int32 = -1
    ## Building kind ordinal waiting for a map click, or -1.
  attackMoveArmed*: bool
    ## Next ground click is an attack-move.
  attackGroundArmed*: bool
    ## Next map click assigns selected catapults an exact impact point.
  repairArmed*: bool
    ## Next building click assigns selected workers to repair it.
  castArmed*: int32 = -1
    ## Spell kind waiting for a ground or unit target, or -1.

proc setPurchaseFeedback*(world: World, player: int32, message: string) =
  ## Shows a short local notice without changing simulation or replay state.
  if world == nil or player < 0 or player >= world.players.len or
      message.len == 0:
    return
  feedbackWorld = world
  feedbackPlayer = player
  feedbackMessage = message
  feedbackExpires = getMonoTime().ticks + 3_000_000_000'i64

proc purchaseFeedback*(world: World, player: int32): string =
  ## Returns this player's unexpired purchase notice for the current match.
  if world == feedbackWorld and player == feedbackPlayer and
      getMonoTime().ticks < feedbackExpires:
    result = feedbackMessage

proc purchaseCosts(world: World, command: PlayerCommand):
    tuple[gold, wood: int32] =
  ## Returns the cost the HUD reserves for a pending production command.
  if world == nil or command.player < 0 or
      command.player >= world.players.len:
    return
  case command.kind
  of CommandBuild:
    if command.append or command.first notin 0'i32 .. BuildableHigh.ord.int32:
      return
    let stats = BuildingTable[BuildingKind(command.first)]
    result = (stats.gold, stats.wood)
  of CommandTrain:
    if command.append or command.first notin 0'i32 .. UnitKind.high.ord.int32:
      return
    let stats = unitOf(command.player, UnitKind(command.first))
    result = (stats.gold, stats.wood)
  of CommandResearch:
    if command.append or command.first notin 0'i32 .. ResearchKind.high.ord.int32:
      return
    let
      kind = ResearchKind(command.first)
      stats = researchStats(kind, world.researchLevel(command.player, kind) + 1)
    result = (stats.gold, stats.wood)
  of CommandUpgradeTower:
    if command.append or
        command.first notin GuardTowerUpgrade.ord.int32 .. TowerUpgrade.high.ord.int32:
      return
    let stats = towerUpgradeStats(TowerUpgrade(command.first))
    result = (stats.gold, stats.wood)
  else: discard

proc purchaseShortfall*(world: World, player, gold, wood: int32,
    includePending = true): PurchaseShortfall =
  ## Counts how much more each resource needs after local pending purchases.
  if world == nil or player < 0 or player >= world.players.len:
    return
  var reservedGold, reservedWood: int64
  if includePending:
    for reservation in inFlight:
      if reservation.world != world or reservation.command.player != player:
        continue
      let costs = world.purchaseCosts(reservation.command)
      reservedGold += costs.gold
      reservedWood += costs.wood
    for command in pending:
      if command.player != player: continue
      let costs = world.purchaseCosts(command)
      reservedGold += costs.gold
      reservedWood += costs.wood
  let side = world.players[player]
  if gold > 0:
    result.gold = max(0'i64, gold.int64 + reservedGold - side.gold.int64)
  if wood > 0:
    result.wood = max(0'i64, wood.int64 + reservedWood - side.wood.int64)

proc purchaseResourceReason*(world: World, player, gold, wood: int32,
    includePending = true): string =
  ## Explains missing resources, accounting for local pending purchases.
  let shortfall = world.purchaseShortfall(player, gold, wood, includePending)
  var missing: seq[string]
  if shortfall.gold > 0:
    missing.add "gold"
  if shortfall.wood > 0:
    missing.add "wood"
  if missing.len > 0:
    result = "Needs more " & missing.join(" and ")

proc reportPurchaseFailure*(world: World, action: ReplayAction) =
  ## Reports resource failures after authority rejects an otherwise usable purchase.
  let player = action.playerId
  if world == nil or player < 0 or player >= world.players.len or
      world.over or world.players[player].defeated:
    return
  var command = PlayerCommand(player: player, entityId: action.entityId,
    first: action.first, second: action.second, third: action.third,
    append: action.append)
  case action.kind
  of ActionBuild:
    if action.append or not world.canPlanBuildAt(player, action.entityId,
        action.first, action.second, action.third):
      return
    command.kind = CommandBuild
  of ActionTrain:
    if action.append or action.first notin 0'i32 .. UnitKind.high.ord.int32:
      return
    let index = world.buildingIndex(action.entityId)
    if index < 0: return
    let
      building = world.buildings[index]
      stats = unitOf(player, UnitKind(action.first))
    if building.owner != player or building.hp <= 0 or
        building.state != BuildingComplete or building.kind != stats.trainedAt or
        building.queuedProductionCount() >= QueueSlots or building.researchTicks > 0 or
        building.towerUpgradeTicks > 0 or
        not world.techMet(player, stats.requires):
      return
    command.kind = CommandTrain
  of ActionResearch:
    if action.append or action.first notin 0'i32 .. ResearchKind.high.ord.int32:
      return
    let index = world.buildingIndex(action.entityId)
    if index < 0: return
    let
      building = world.buildings[index]
      kind = ResearchKind(action.first)
    if building.owner != player or building.hp <= 0 or
        building.state != BuildingComplete or
        building.kind != researchBuilding(kind) or building.researchTicks > 0 or
        building.queueLength > 0 or building.towerUpgradeTicks > 0 or
        world.researchLevel(player, kind) >= researchMaxLevel(kind) or
        world.researchInProgress(player, kind) or
        not world.techMet(player, BuildingTable[building.kind].requires):
      return
    command.kind = CommandResearch
  of ActionUpgradeTower:
    if action.append or
        action.first notin GuardTowerUpgrade.ord.int32 .. TowerUpgrade.high.ord.int32:
      return
    let index = world.buildingIndex(action.entityId)
    if index < 0: return
    let
      building = world.buildings[index]
      stats = towerUpgradeStats(TowerUpgrade(action.first))
    if building.owner != player or building.hp <= 0 or
        building.state != BuildingComplete or building.kind != TowerBuilding or
        building.towerUpgrade != NoTowerUpgrade or
        building.towerUpgradeTarget != NoTowerUpgrade or
        building.towerUpgradeTicks > 0 or building.researchTicks > 0 or
        building.queueLength > 0 or not world.techMet(player, stats.requires):
      return
    command.kind = CommandUpgradeTower
  else: return
  let costs = world.purchaseCosts(command)
  world.setPurchaseFeedback(player, world.purchaseResourceReason(player,
    costs.gold, costs.wood, includePending = false))

proc matchesOrderSelection*(world: World, original, current: openArray[int32]): bool =
  ## Pruning casualties preserves an order for the surviving selection.
  if current.len == original.len: return current == original
  if current.len == 0 or current.len > original.len: return false
  var next = 0
  for id in original:
    if next < current.len and id == current[next]:
      inc next
    elif id.isUnitId:
      let index = world.unitIndex(id)
      if index >= 0 and world.units[index].hp > 0 and
          world.units[index].state != UnitDying:
        return false
    elif world.entityAlive(id):
      return false
  next == current.len

proc resetPreview() =
  previewBase = nil
  previewResult = nil
  previewAppliedLen = 0
  previewNeedsRebuild = true
  inc pendingVersion

proc addPending(command: PlayerCommand) =
  pending.add command
  inc pendingVersion

proc clearPlayerCommands*() =
  ## Prevent menu transitions from carrying stale orders into another world.
  pending.setLen(0)
  inFlight.setLen(0)
  resetPreview()
  rotationWorld = nil
  feedbackWorld = nil
  feedbackPlayer = -1
  feedbackMessage.setLen(0)
  feedbackExpires = 0
  lastProducer = NoEntity
  pendingBuild = -1
  attackMoveArmed = false
  attackGroundArmed = false
  repairArmed = false
  castArmed = -1

proc queueMove*(player, unitId, x, y: int32, append = false,
    offset = FixedVec2Zero) =
  ## Queues a move for one owned unit.
  addPending PlayerCommand(
    kind: CommandMove,
    append: append,
    player: player,
    entityId: unitId,
    first: x,
    second: y,
    offset: offset
  )

proc queueAttackMove*(player, unitId, x, y: int32, append = false,
    offset = FixedVec2Zero) =
  ## Queues an attack-move for one owned unit.
  addPending PlayerCommand(
    kind: CommandAttackMove,
    append: append,
    player: player,
    entityId: unitId,
    first: x,
    second: y,
    offset: offset
  )

proc queueAttack*(player, unitId, targetId: int32, append = false) =
  ## Queues an attack on one enemy.
  addPending PlayerCommand(
    kind: CommandAttack,
    append: append,
    player: player,
    entityId: unitId,
    first: targetId
  )

proc queueAttackGround*(player, unitId, x, y: int32, append = false,
    offset = FixedVec2Zero) =
  ## Queues a catapult impact point through the ordinary command path.
  addPending PlayerCommand(kind: CommandAttackGround, player: player,
    entityId: unitId, first: x, second: y, append: append, offset: offset)

proc queueHoldFire*(player, unitId: int32, enabled: bool) =
  ## Queues an explicit fire mode so grouped toggles remain deterministic.
  addPending PlayerCommand(kind: CommandHoldFire, player: player,
    entityId: unitId, first: int32(enabled))

proc queueHoldPosition*(player, unitId: int32, enabled: bool) =
  ## Queues a persistent position stance through normal command authority.
  addPending PlayerCommand(kind: CommandHoldPosition, player: player,
    entityId: unitId, first: int32(enabled))

proc queueFireOnMove*(player, unitId: int32, enabled: bool) =
  ## Queues an explicit movement-fire stance through normal command authority.
  addPending PlayerCommand(kind: CommandFireOnMove, player: player,
    entityId: unitId, first: int32(enabled))

proc queueAutoHeal*(player, unitId: int32, enabled: bool) =
  ## Queues an explicit healing mode through normal command authority.
  addPending PlayerCommand(kind: CommandAutoHeal, player: player,
    entityId: unitId, first: int32(enabled))

proc queueAutoRaise*(player, unitId: int32, enabled: bool) =
  ## Queues an explicit corpse-raising mode through normal command authority.
  addPending PlayerCommand(kind: CommandAutoRaise, player: player,
    entityId: unitId, first: int32(enabled))

proc queueSelfPreservation*(player, unitId: int32, enabled: bool) =
  addPending PlayerCommand(kind: CommandSelfPreservation, player: player,
    entityId: unitId, first: int32(enabled))

proc queueHarvest*(player, unitId, target, isTree: int32, append = false) =
  ## Queues a harvest on a mine or tree.
  addPending PlayerCommand(
    kind: CommandHarvest,
    append: append,
    player: player,
    entityId: unitId,
    first: target,
    second: isTree
  )

proc queueBuild*(player, peonId, kindValue, x, y: int32, append = false) =
  ## Queues a building placement.
  addPending PlayerCommand(
    kind: CommandBuild,
    player: player,
    entityId: peonId,
    first: kindValue,
    second: x,
    third: y,
    append: append
  )

proc queueSurrender*(player: int32) =
  ## Queues this player's defeat through the ordinary authoritative commands.
  addPending PlayerCommand(kind: CommandSurrender, player: player)

proc queueDeposit*(player, peonId, depotId: int32, append = false) =
  ## Queues delivery of carried resources to one specific owned depot.
  addPending PlayerCommand(kind: CommandDeposit, player: player,
    entityId: peonId, first: depotId, append: append)

proc queueRepair*(player, peonId, buildingId: int32, append = false) =
  ## Queues repairs to one owned damaged building.
  addPending PlayerCommand(kind: CommandRepair, player: player,
    entityId: peonId, first: buildingId, append: append)

proc queueCast*(player, casterId, spellValue: int32,
    first = 0'i32, second = 0'i32) =
  ## Submits a spell with its unit target, ground point, or empty self payload.
  addPending PlayerCommand(kind: CommandCast, player: player,
    entityId: casterId, first: spellValue, second: first, third: second)

proc queueTrain*(player, buildingId, kindValue: int32, deferred = false) =
  ## Queues one unit for immediate purchase or deferred funding.
  addPending PlayerCommand(
    kind: CommandTrain,
    player: player,
    entityId: buildingId,
    first: kindValue,
    append: deferred
  )

proc queueRepeatTraining*(player, buildingId: int32, enabled: bool) =
  addPending PlayerCommand(kind: CommandRepeatTraining, player: player,
    entityId: buildingId, first: int32(enabled))

proc repeatTrainingEnabled*(world: World, player, buildingId: int32): bool =
  ## Reads the latest local toggle while its authoritative command is pending.
  if world == nil: return false
  let building = world.productionSite(buildingId)
  if building.id == NoEntity or building.owner != player: return false
  template matches(command: PlayerCommand): bool =
    command.kind == CommandRepeatTraining and command.player == player and
      command.entityId == buildingId
  for i in countdown(pending.high, 0):
    if matches(pending[i]): return pending[i].first == 1
  for i in countdown(inFlight.high, 0):
    let reservation = inFlight[i]
    if reservation.world == world and matches(reservation.command):
      return reservation.command.first == 1
  building.repeatTraining

proc selectedProducer*(world: World, player: int32, selected: openArray[int32],
    kind: UnitKind, deferred = false): int32 =
  ## Read-only UI routing. Queue slot zero already includes active production.
  result = NoEntity
  if world == nil or player < 0 or player >= world.players.len: return
  var commands: seq[PlayerCommand]
  for reservation in inFlight:
    if reservation.world == world: commands.add reservation.command
  commands.add pending
  let
    stats = unitOf(player, kind)
    canPayNow = not deferred and world.purchaseResourceReason(player,
      stats.gold, stats.wood).len == 0
  var start = 0
  if rotationWorld == world:
    for i, id in selected:
      if id == lastProducer: start = i + 1
  var bestLoad = int.high
  for offset in 0 ..< selected.len:
    let
      id = selected[(start + offset) mod selected.len]
      structure = world.productionSite(id)
      queueUnpaid = deferred or structure.state == BuildingUnderConstruction
    if structure.id == NoEntity or structure.owner != player or
        structure.hp <= 0 or (not queueUnpaid and not canPayNow) or
        not world.canTrain(id, kind, deferred = queueUnpaid):
      continue
    var load = structure.queuedProductionCount().int
    for command in commands:
      if command.player == player and command.entityId == id and
          (command.kind == CommandTrain or
            (command.kind == CommandResearch and command.append)):
        inc load
    if load < QueueSlots and load < bestLoad:
      result = id
      bestLoad = load

proc selectedTrainingIsDeferred*(world: World, player: int32,
    selected: openArray[int32], kind: UnitKind, deferred = false): bool =
  ## The producer chosen by the ordinary shortcut determines whether it pays now.
  if deferred: return true
  if world == nil or player < 0 or player >= world.players.len: return false
  let id = world.selectedProducer(player, selected, kind)
  if id != NoEntity: return world.productionSite(id).state == BuildingUnderConstruction
  # Keep an unavailable prebuild card free of resource warnings.
  let kindProducer = unitOf(player, kind).trainedAt
  for producer in selected:
    let building = world.productionSite(producer)
    if building.id == NoEntity or building.owner != player or building.kind != kindProducer or
        building.hp <= 0 or building.state == BuildingDying:
      continue
    if building.state == BuildingComplete: return false
    result = true

proc cancellingTicket(world: World, player, buildingId, ticket: int32,
    kind = CommandCancelTraining): bool =
  let cancel = PlayerCommand(kind: kind, player: player,
    entityId: buildingId, first: ticket)
  if cancel in pending: return true
  for reservation in inFlight:
    if reservation.world == world and reservation.command == cancel: return true

proc selectedTrainingCount*(world: World, player: int32,
    selected: openArray[int32], kind: UnitKind): int =
  ## Badges count accepted and pending work across the selected producer union.
  for i, id in selected:
    if id in selected.toOpenArray(0, i - 1): continue
    let b = world.productionSite(id)
    if b.id == NoEntity or b.owner != player or b.hp <= 0 or b.state == BuildingDying: continue
    for slot in 0 ..< b.queueLength.int:
      if b.queue[slot] == uint8(kind.ord + 1) and
          not world.cancellingTicket(player, id, b.queueTickets[slot]):
        inc result
    for command in pending:
      if command.kind == CommandTrain and command.player == player and
          command.entityId == id and command.first == kind.ord.int32: inc result
    for reservation in inFlight:
      let command = reservation.command
      if reservation.world == world and not reservation.cancelOnAcceptance and
          command.kind == CommandTrain and
          command.player == player and command.entityId == id and
          command.first == kind.ord.int32: inc result

proc queueSelectedTrain*(world: World, player: int32, selected: openArray[int32],
    kind: UnitKind, deferred = false): bool =
  let id = world.selectedProducer(player, selected, kind, deferred)
  if id == NoEntity: return false
  queueTrain(player, id, kind.ord.int32,
    deferred or world.productionSite(id).state == BuildingUnderConstruction)
  rotationWorld = world
  lastProducer = id
  true

proc canRequestResearch*(world: World, player, buildingId: int32,
    kind: ResearchKind, deferred = false): bool =
  ## Includes submitted work that the local command queue still holds.
  if not world.canResearch(player, buildingId, kind, deferred = deferred):
    return false
  var
    level = world.nextResearchLevel(player, kind, deferred = deferred)
    load = world.productionSite(buildingId).queuedProductionCount()
  template consider(command: PlayerCommand) =
    if command.player == player:
      if command.kind == CommandResearch and command.first == kind.ord.int32:
        if not deferred: return false
        inc level
      if command.entityId == buildingId and
          command.kind in {CommandResearch, CommandTrain}:
        if not deferred: return false
        if command.kind == CommandTrain or command.append:
          inc load
  for command in pending:
    consider(command)
  for reservation in inFlight:
    if reservation.world == world:
      consider(reservation.command)
  if deferred:
    return level in 1'i32 .. researchMaxLevel(kind) and load < QueueSlots
  let cost = researchStats(kind, level)
  world.purchaseResourceReason(player, cost.gold, cost.wood).len == 0

proc queueResearch*(player, buildingId: int32, kind: ResearchKind, deferred = false) =
  ## Queues research for immediate payment or deferred funding.
  addPending PlayerCommand(kind: CommandResearch, player: player,
    entityId: buildingId, first: kind.ord.int32, append: deferred)

proc canRequestTowerUpgrade*(world: World, player, buildingId: int32,
    kind: TowerUpgrade, deferred = false): bool =
  ## Reflects local pending/in-flight tower upgrades so Shift-clicking across
  ## multiple selected towers advances to the next eligible tower.
  if not world.canUpgradeTower(player, buildingId, kind.ord.int32,
      deferred = deferred):
    return false
  for command in pending:
    if command.kind == CommandUpgradeTower and command.player == player and
        command.entityId == buildingId:
      return false
  for reservation in inFlight:
    if reservation.world == world and
        reservation.command.kind == CommandUpgradeTower and
        reservation.command.player == player and
        reservation.command.entityId == buildingId:
      return false
  if deferred:
    return true
  let stats = towerUpgradeStats(kind)
  world.purchaseResourceReason(player, stats.gold, stats.wood).len == 0

proc queueUpgradeTower*(player, buildingId, upgradeValue: int32,
    deferred = false) =
  ## Queues one permanent tower path through the authoritative command stream.
  addPending PlayerCommand(kind: CommandUpgradeTower, player: player,
    entityId: buildingId, first: upgradeValue, append: deferred)

proc queueSetRally*(player, buildingId, x, y: int32, attackMove = false) =
  ## Queues a rally point.
  addPending PlayerCommand(
    kind: CommandRally,
    player: player,
    entityId: buildingId,
    first: x,
    second: y,
    append: attackMove
  )

proc queueSelectedRally*(world: World, player: int32,
    selected: openArray[int32], x, y: int32, attackMove = false): bool =
  ## Rallies selected producers, including blueprints, through the command queue.
  if world == nil or player < 0 or player >= world.players.len or
      not world.terrainOpen(x, y):
    return false
  for id in selected:
    if world.rallyProducer(player, id).id != NoEntity:
      queueSetRally(player, id, x, y, attackMove = attackMove)
      result = true

proc queueClearRally*(player, buildingId: int32) =
  ## Clears a building's rally through the ordinary command queue.
  addPending PlayerCommand(kind: CommandClearRally, player: player,
    entityId: buildingId)

proc queueCancel*(player, entityId: int32) =
  ## Queues a cancel on one owned entity.
  addPending PlayerCommand(
    kind: CommandCancel,
    player: player,
    entityId: entityId
  )

proc queueCancelTraining*(player, buildingId, ticket: int32) =
  addPending PlayerCommand(kind: CommandCancelTraining, player: player,
    entityId: buildingId, first: ticket)

proc queueCancelResearch*(player, buildingId, ticket: int32) =
  addPending PlayerCommand(kind: CommandCancelResearch, player: player,
    entityId: buildingId, first: ticket)

proc queueSelectedUnresearch*(world: World, player: int32, selected: openArray[int32],
    kind: ResearchKind): bool =
  ## Undoes the newest unpaid research request for the selected producers.
  if world == nil or player < 0 or player >= world.players.len: return false
  template matches(command: PlayerCommand): bool =
    block:
      if command.kind == CommandResearch and command.append and command.player == player and
          command.first == kind.ord.int32 and command.entityId in selected:
        let site = world.productionSite(command.entityId)
        site.id != NoEntity and site.owner == player and site.hp > 0 and
          site.state != BuildingDying
      else:
        false
  for i in countdown(pending.high, 0):
    if matches(pending[i]):
      pending.delete(i)
      previewNeedsRebuild = true
      inc pendingVersion
      return true
  for i in countdown(inFlight.high, 0):
    if inFlight[i].world == world and not inFlight[i].cancelOnAcceptance and
        matches(inFlight[i].command):
      inFlight[i].cancelOnAcceptance = true
      return true
  var bestTicket, bestBuilding: int32
  for id in selected:
    let building = world.productionSite(id)
    if building.id == NoEntity or building.owner != player or building.hp <= 0 or
        building.state == BuildingDying:
      continue
    for order in building.researchQueue:
      if order.kind == kind and order.ticket > bestTicket and
          not world.cancellingTicket(player, id, order.ticket, CommandCancelResearch):
        bestTicket = order.ticket
        bestBuilding = id
  if bestTicket == 0: return false
  queueCancelResearch(player, bestBuilding, bestTicket)
  true

proc queueSelectedUntrain*(world: World, player: int32, selected: openArray[int32],
    kind: UnitKind): bool =
  ## Undo the newest request, preferring waiting units over active training.
  if world == nil or player < 0 or player >= world.players.len: return false
  template matchingTrain(command: PlayerCommand): bool =
    block:
      if command.kind == CommandTrain and command.player == player and
          command.first == kind.ord.int32 and command.entityId in selected:
        let building = world.productionSite(command.entityId)
        building.id != NoEntity and building.owner == player
      else:
        false
  for i in countdown(pending.high, 0):
    if matchingTrain(pending[i]):
      pending.delete(i)
      previewNeedsRebuild = true
      inc pendingVersion
      return true
  for i in countdown(inFlight.high, 0):
    if inFlight[i].world == world and not inFlight[i].cancelOnAcceptance and
        matchingTrain(inFlight[i].command):
      inFlight[i].cancelOnAcceptance = true
      return true

  var bestTicket, bestBuilding: int32
  var bestWaiting = false
  for id in selected:
    let building = world.productionSite(id)
    if building.id == NoEntity or building.owner != player or building.hp <= 0 or
        building.state == BuildingDying: continue
    for slot in 0 ..< building.queueLength:
      let ticket = building.queueTickets[slot]
      if building.queue[slot] != uint8(kind.ord + 1) or ticket <= 0 or
          world.cancellingTicket(player, id, ticket): continue
      let waiting = slot > 0 or building.queueFunding[slot] == TrainingWaiting
      if (waiting and not bestWaiting) or (waiting == bestWaiting and ticket > bestTicket):
        bestTicket = ticket
        bestBuilding = id
        bestWaiting = waiting
  if bestTicket == 0: return false
  queueCancelTraining(player, bestBuilding, bestTicket)
  true

proc applyCommand*(game: Game, command: PlayerCommand): bool =
  ## Applies one queued command through the recording wrappers.
  case command.kind
  of CommandMove:
    game.applyMove(
      command.player, command.entityId, command.first, command.second,
      append = command.append, offset = command.offset
    )
  of CommandAttackMove:
    game.applyAttackMove(
      command.player, command.entityId, command.first, command.second,
      append = command.append, offset = command.offset
    )
  of CommandAttack:
    game.applyAttack(command.player, command.entityId, command.first, command.append)
  of CommandAttackGround:
    game.applyAttackGround(command.player, command.entityId, command.first,
      command.second, append = command.append, offset = command.offset)
  of CommandHoldFire:
    game.applyHoldFire(command.player, command.entityId, command.first != 0)
  of CommandHoldPosition:
    game.applyHoldPosition(command.player, command.entityId, command.first != 0)
  of CommandFireOnMove:
    game.applyFireOnMove(command.player, command.entityId, command.first != 0)
  of CommandAutoHeal:
    game.applyAutoHeal(command.player, command.entityId, command.first != 0)
  of CommandAutoRaise:
    game.applyAutoRaise(command.player, command.entityId, command.first != 0)
  of CommandSelfPreservation:
    game.applySelfPreservation(command.player, command.entityId, command.first != 0)
  of CommandSurrender:
    game.applySurrender(command.player)
  of CommandHarvest:
    game.applyHarvest(
      command.player,
      command.entityId,
      command.first,
      command.second, command.append
    )
  of CommandDeposit:
    game.applyDeposit(command.player, command.entityId, command.first,
      append = command.append)
  of CommandRepair:
    game.applyRepair(command.player, command.entityId, command.first,
      append = command.append)
  of CommandBuild:
    game.applyBuild(
      command.player,
      command.entityId,
      command.first,
      command.second,
      command.third,
      append = command.append
    )
  of CommandTrain:
    game.applyTrain(command.player, command.entityId, command.first, command.append)
  of CommandRepeatTraining:
    game.applyRepeatTraining(command.player, command.entityId, command.first == 1)
  of CommandResearch:
    game.applyResearch(command.player, command.entityId, command.first,
      deferred = command.append)
  of CommandUpgradeTower:
    game.applyUpgradeTower(command.player, command.entityId, command.first,
      deferred = command.append)
  of CommandCast:
    game.applyCast(command.player, command.entityId, command.first,
      command.second, command.third)
  of CommandRally:
    game.applySetRally(
      command.player, command.entityId, command.first, command.second,
      attackMove = command.append
    )
  of CommandClearRally:
    game.applyClearRally(command.player, command.entityId)
  of CommandCancel:
    game.applyCancel(command.player, command.entityId)
  of CommandCancelTraining:
    game.applyCancelTraining(command.player, command.entityId, command.first)
  of CommandCancelResearch:
    game.applyCancelResearch(command.player, command.entityId, command.first)

proc applyPreviewCommand(world: World, command: PlayerCommand): bool =
  ## Applies one local pending command to a read-only preview clone.
  case command.kind
  of CommandMove:
    world.applyMove(command.player, command.entityId, command.first, command.second,
      append = command.append, offset = command.offset)
  of CommandAttackMove:
    world.applyAttackMove(command.player, command.entityId, command.first, command.second,
      append = command.append, offset = command.offset)
  of CommandAttack:
    world.applyAttack(command.player, command.entityId, command.first, command.append)
  of CommandAttackGround:
    world.applyAttackGround(command.player, command.entityId, command.first,
      command.second, append = command.append, offset = command.offset)
  of CommandHoldFire:
    world.applyHoldFire(command.player, command.entityId, command.first != 0)
  of CommandHoldPosition:
    world.applyHoldPosition(command.player, command.entityId, command.first != 0)
  of CommandFireOnMove:
    world.applyFireOnMove(command.player, command.entityId, command.first != 0)
  of CommandAutoHeal:
    world.applyAutoHeal(command.player, command.entityId, command.first != 0)
  of CommandAutoRaise:
    world.applyAutoRaise(command.player, command.entityId, command.first != 0)
  of CommandSelfPreservation:
    world.applySelfPreservation(command.player, command.entityId, command.first != 0)
  of CommandSurrender, CommandCast:
    false
  of CommandHarvest:
    world.applyHarvest(command.player, command.entityId, command.first,
      command.second, command.append)
  of CommandDeposit:
    world.applyDeposit(command.player, command.entityId, command.first,
      append = command.append)
  of CommandRepair:
    world.applyRepair(command.player, command.entityId, command.first,
      append = command.append)
  of CommandBuild:
    world.applyBuild(command.player, command.entityId, command.first,
      command.second, command.third, append = command.append)
  of CommandTrain:
    world.applyTrain(command.player, command.entityId, command.first, command.append)
  of CommandRepeatTraining:
    world.applyRepeatTraining(command.player, command.entityId, command.first == 1)
  of CommandResearch:
    world.applyResearch(command.player, command.entityId, command.first,
      deferred = command.append)
  of CommandUpgradeTower:
    world.applyUpgradeTower(command.player, command.entityId, command.first,
      deferred = command.append)
  of CommandRally:
    world.applySetRally(command.player, command.entityId, command.first, command.second,
      attackMove = command.append)
  of CommandClearRally:
    world.applyClearRally(command.player, command.entityId)
  of CommandCancel:
    world.applyCancel(command.player, command.entityId)
  of CommandCancelTraining:
    world.applyCancelTraining(command.player, command.entityId, command.first)
  of CommandCancelResearch:
    world.applyCancelResearch(command.player, command.entityId, command.first)

proc previewWorld*(world: World): World =
  ## Returns a read-only view of `world` with local pending commands applied so
  ## paused single-player Shift-queues and placement checks reflect them right away.
  if world == nil or pending.len == 0:
    return world
  if previewBase == world and previewResult != nil and
      previewTick == world.tick and previewEpoch == world.restoreEpoch:
    if not previewNeedsRebuild and previewVersion == pendingVersion:
      return previewResult
    if not previewNeedsRebuild and previewAppliedLen <= pending.len:
      for i in previewAppliedLen ..< pending.len:
        discard previewResult.applyPreviewCommand(pending[i])
      previewAppliedLen = pending.len
      previewVersion = pendingVersion
      return previewResult
  previewResult = world.clone()
  for command in pending:
    discard previewResult.applyPreviewCommand(command)
  previewBase = world
  previewTick = world.tick
  previewEpoch = world.restoreEpoch
  previewVersion = pendingVersion
  previewAppliedLen = pending.len
  previewNeedsRebuild = false
  previewResult

proc flushPlayerCommands*(game: Game) =
  ## Drains the human queue on a decision tick.
  if pending.len == 0:
    return
  let commands = pending
  pending.setLen(0)
  resetPreview()
  for command in commands:
    if game.applyCommand(command):
      if game.networked and
          command.kind in {CommandBuild, CommandTrain, CommandRepeatTraining, CommandResearch,
            CommandUpgradeTower, CommandCancelTraining, CommandCancelResearch}:
        inFlight.add ProductionReservation(world: game.world, command: command)
    else:
      let kind = case command.kind
        of CommandBuild: ActionBuild
        of CommandTrain: ActionTrain
        of CommandResearch: ActionResearch
        of CommandUpgradeTower: ActionUpgradeTower
        else: 0'u8
      if kind != 0:
        game.world.reportPurchaseFailure(ReplayAction(kind: kind,
          playerId: command.player, entityId: command.entityId,
          first: command.first, second: command.second, third: command.third,
          append: command.append))

proc reservationIndex(world: World, action: ReplayAction, sequence: uint64): int =
  let kind = case action.kind
    of ActionBuild: CommandBuild
    of ActionTrain: CommandTrain
    of ActionRepeatTraining: CommandRepeatTraining
    of ActionResearch: CommandResearch
    of ActionUpgradeTower: CommandUpgradeTower
    of ActionCancelTraining: CommandCancelTraining
    of ActionCancelResearch: CommandCancelResearch
    else: return -1
  for i, reservation in inFlight:
    let command = reservation.command
    if reservation.world == world and reservation.sequence == sequence and command.kind == kind and
        command.player == action.playerId and command.entityId == action.entityId and
        command.first == action.first and command.second == action.second and
        command.third == action.third and command.append == action.append:
      return i
  -1

proc tagProductionSubmission*(world: World, action: ReplayAction, sequence: uint64) =
  ## Identical train requests can receive different relay outcomes.
  let i = world.reservationIndex(action, 0)
  if i >= 0: inFlight[i].sequence = sequence

proc retireProductionReservation*(world: World, action: ReplayAction,
    sequence = 0'u64): bool {.discardable.} =
  ## Retire a rejected or applied request and report a deferred right-click.
  let i = world.reservationIndex(action, sequence)
  if i < 0: return false
  result = inFlight[i].cancelOnAcceptance
  inFlight.delete(i)

proc settleProductionReservation*(game: Game, action: ReplayAction,
    sequence: uint64, accepted: bool) =
  if game.world.retireProductionReservation(action, sequence) and accepted:
    # A direct purchase can be inserted ahead of deferred training.
    let building = game.world.productionSite(action.entityId)
    if building.id == NoEntity: return
    var ticket = 0'i32
    let kind =
      if action.kind == ActionResearch:
        for order in building.researchQueue:
          if order.kind.ord.int32 == action.first:
            ticket = max(ticket, order.ticket)
        CommandCancelResearch
      else:
        for slot in 0 ..< building.queueLength:
          ticket = max(ticket, building.queueTickets[slot])
        CommandCancelTraining
    if ticket == 0: return
    let cancel = PlayerCommand(kind: kind, player: action.playerId,
      entityId: building.id, first: ticket)
    if game.applyCommand(cancel):
      inFlight.add ProductionReservation(world: game.world, command: cancel)
