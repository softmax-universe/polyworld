## Unit stances and catapult orders preserve ownership and replay state.
import
  std/strformat,
  bassy, polyworld/tapes,
  trafficfixture, ../[bots, replays]

proc fixture(): tuple[world: World, catapult, worker, foreign: int32] =
  ## Supplies isolated actors on open ground without automatic combat nearby.
  result.world = trafficFixture(0, "open").world
  result.catapult = result.world.spawnUnit(0, CatapultUnit, tile2(20, 20))
  result.worker = result.world.spawnUnit(0, PeonUnit, tile2(20, 25))
  result.foreign = result.world.spawnUnit(1, CatapultUnit, tile2(40, 40))
  result.world.rebuildVision()

proc replaySetup(): Setup =
  ## Names the bounded fixture used for command codec validation.
  Setup(mapSeed: 73021, tickRate: TickRate.uint16, gridTiles: 80,
    decisionTicks: DecisionTicks.uint16, maximumTicks: 4,
    mapHash: 1, contentHash: contentHash(), players: @[
      ReplayPlayerSetup(id: 0, startX: 3, startY: 3),
      ReplayPlayerSetup(id: 1, startX: 72, startY: 72)])

proc rejects(action: ReplayAction) =
  ## Rejects malformed wire payloads before they can reach gameplay authority.
  var rejected = false
  try:
    action.validateAction(replaySetup())
  except ReplayError:
    rejected = true
  doAssert rejected, &"Malformed stance or catapult action was accepted: {action}"

block actionsRoundTripWithPreciseAimAndStance:
  let recorder = initReplayRecorder(replaySetup())
  recorder.recordAction(1, 0, ActionHoldFire, FirstUnitId, 1)
  recorder.recordAction(1, 0, ActionHoldPosition, FirstUnitId, 1)
  recorder.recordAction(2, 0, ActionAttackGround, FirstUnitId, 26, 20,
    offset = fixedVec2(0.25'fx, -0.125'fx), append = true)
  recorder.recordAction(3, 0, ActionHoldFire, FirstUnitId, 0)
  recorder.recordAction(4, 0, ActionHoldPosition, FirstUnitId, 0)
  recorder.recordAction(4, 0, ActionSelfPreservation, FirstUnitId, 0)
  for tick in 1 .. 4: recorder.recordHash(tick.uint64)
  let decoded = decodeReplay(encodeReplay(recorder.data))
  doAssert decoded.actions == recorder.data.actions
  doAssert decoded.actions[2].offset == fixedVec2(0.25'fx, -0.125'fx)
  doAssert decoded.actions[2].append

block malformedFireStanceAndGroundOrdersAreRejected:
  for kind in [ActionHoldFire, ActionHoldPosition, ActionSelfPreservation]:
    for invalid in 0 .. 7:
      var action = ReplayAction(kind: kind, tick: 1, playerId: 0,
        entityId: FirstUnitId, first: 1)
      case invalid
      of 0: action.first = -1
      of 1: action.first = 2
      of 2: action.second = 1
      of 3: action.third = 1
      of 4: action.append = true
      of 5: action.offset = fixedVec2(0.25'fx, 0'fx)
      of 6: action.entityId = FirstBuildingId
      else: action.playerId = 2
      action.rejects()
  for invalid in 0 .. 5:
    var action = ReplayAction(kind: ActionAttackGround, tick: 1, playerId: 0,
      entityId: FirstUnitId, first: 26, second: 20)
    case invalid
    of 0: action.first = -1
    of 1: action.first = 80
    of 2: action.second = 80
    of 3: action.third = 1
    of 4: action.offset = fixedVec2(1'fx, 0'fx)
    else: action.entityId = FirstBuildingId
    action.rejects()

block invalidActorsAndTargetsPreserveTheWorld:
  let (world, catapult, worker, foreign) = fixture()
  for id in [NoEntity, foreign]:
    let before = Game(world: world).stateHash()
    doAssert not world.applyHoldFire(0, id, true)
    doAssert not world.applyHoldPosition(0, id, true)
    doAssert not world.applySelfPreservation(0, id, false)
    doAssert not world.applyAttackGround(0, id, 26, 20)
    doAssert Game(world: world).stateHash() == before
  let before = Game(world: world).stateHash()
  doAssert not world.applyHoldFire(1, catapult, true)
  doAssert not world.applyHoldPosition(1, catapult, true)
  doAssert not world.applyAttackGround(0, worker, 26, 20)
  doAssert not world.applyAttackGround(0, catapult, -1, 20)
  doAssert not world.applyAttackGround(0, catapult, 26, 20,
    offset = fixedVec2(1'fx, 0'fx))
  doAssert not world.applyReplayAction(ReplayAction(kind: ActionHoldFire,
    playerId: 0, entityId: catapult, first: 2))
  doAssert not world.applyReplayAction(ReplayAction(kind: ActionHoldPosition,
    playerId: 0, entityId: worker, first: 2))
  doAssert not world.applyReplayAction(ReplayAction(kind: ActionSelfPreservation,
    playerId: 0, entityId: worker, first: 2))
  doAssert not world.applyReplayAction(ReplayAction(kind: ActionSelfPreservation,
    playerId: 0, entityId: catapult, first: 1))
  doAssert Game(world: world).stateHash() == before

block everyUnitKindAcceptsIndependentPersistentStances:
  for kind in UnitKind:
    let
      world = trafficFixture(0, "open").world
      id = world.spawnUnit(0, kind, tile2(20, 20))
      unit = world.units[world.unitIndex(id)]
      before = Game(world: world).stateHash()
    doAssert unit.selfPreservation == kind.canDodgeCatapultShots
    doAssert world.applySelfPreservation(0, id, false) == kind.canDodgeCatapultShots
    doAssert (Game(world: world).stateHash() != before) == kind.canDodgeCatapultShots
    doAssert world.applyHoldFire(0, id, true)
    doAssert world.applyHoldPosition(0, id, true)
    doAssert unit.holdFire and unit.standGround
    doAssert Game(world: world).stateHash() != before
    let snapshot = world.clone()
    doAssert Game(world: world).stateHash() == Game(world: snapshot).stateHash()
    doAssert snapshot.applyHoldPosition(0, id, false)
    doAssert snapshot.units[snapshot.unitIndex(id)].holdFire
    doAssert unit.standGround
    doAssert Game(world: world).stateHash() != Game(world: snapshot).stateHash()
    doAssert world.applyMove(0, id, 22, 20)
    for tick in 0 ..< TickRate * 15: world.tickWorld(nil)
    doAssert unit.tile == tile2(22, 20)
    doAssert unit.holdFire and unit.standGround
    doAssert world.applyCancel(0, id)
    doAssert not unit.selfPreservation
    doAssert world.applySelfPreservation(0, id, true) == kind.canDodgeCatapultShots
    doAssert unit.selfPreservation == kind.canDodgeCatapultShots
    doAssert unit.holdFire and unit.standGround
    doAssert world.applyHoldFire(0, id, false)
    doAssert not unit.holdFire and unit.standGround
    doAssert world.applyHoldPosition(0, id, false)
    doAssert not unit.standGround

block holdFirePersistsAcrossMovementAndStopAndIsHashed:
  let (world, catapult, _, _) = fixture()
  let before = Game(world: world).stateHash()
  doAssert world.applyHoldFire(0, catapult, true)
  doAssert Game(world: world).stateHash() != before
  let snapshot = world.clone()
  doAssert Game(world: world).stateHash() == Game(world: snapshot).stateHash()
  doAssert snapshot.applyHoldFire(0, catapult, false)
  doAssert world.units[world.unitIndex(catapult)].holdFire
  doAssert Game(world: world).stateHash() != Game(world: snapshot).stateHash()
  doAssert world.applyMove(0, catapult, 23, 20)
  for tick in 0 ..< TickRate * 10: world.tickWorld(nil)
  doAssert world.units[world.unitIndex(catapult)].holdFire
  doAssert world.applyCancel(0, catapult)
  doAssert world.units[world.unitIndex(catapult)].holdFire

block cancelOnlyUnreleasedCatapultShots:
  for ground in [false, true]:
    let
      (world, catapult, _, _) = fixture()
      enemy = world.spawnUnit(1, SoldierUnit, tile2(26, 20))
      victim = world.units[world.unitIndex(enemy)]
    victim.holdPosition = true
    victim.holdFire = true
    victim.selfPreservation = false
    world.rebuildVision()
    doAssert world.applyHoldFire(0, catapult, true)
    template fire(w: World): bool =
      if ground: w.applyAttackGround(0, catapult, 26, 20)
      else: w.applyAttack(0, catapult, enemy)

    doAssert fire(world)
    for tick in 0 ..< TickRate * 2:
      world.tickWorld(nil)
      if world.projectiles.len > 0: break
    doAssert world.projectiles.len == 1
    let release = world.projectiles[0].launchTick
    while world.tick + 1 < release:
      doAssert fire(world)
      world.tickWorld(nil)
    doAssert world.projectiles.len == 1
    doAssert world.projectiles[0].launchTick == release
    doAssert world.projectiles[0].impactTick == 0

    let stopped = world.clone()
    doAssert stopped.applyCancel(0, catapult)
    doAssert stopped.projectiles.len == 0
    doAssert stopped.units[stopped.unitIndex(catapult)].cooldown == 0
    doAssert fire(stopped)
    stopped.tickWorld(nil)
    doAssert stopped.projectiles.len == 1
    doAssert stopped.projectiles[0].launchTick == release + CatapultWindupTicks

    let moved = world.clone()
    doAssert moved.applyMove(0, catapult, 20, 17)
    moved.tickWorld(nil)
    doAssert moved.projectiles.len == 0
    let retargeted = world.clone()
    doAssert retargeted.applyAttackGround(0, catapult, 26, 21)
    doAssert retargeted.projectiles.len == 0

    world.tickWorld(nil)
    let impact = world.projectiles[0].impactTick
    doAssert impact > release
    let cooldown = world.units[world.unitIndex(catapult)].cooldown
    doAssert world.applyCancel(0, catapult)
    doAssert world.units[world.unitIndex(catapult)].cooldown == cooldown
    for tick in release ..< impact:
      world.tickWorld(nil)
      moved.tickWorld(nil)
    doAssert victim.hp <= 0
    doAssert moved.units[moved.unitIndex(enemy)].hp == unitOf(1, SoldierUnit).hp

block movingCatapultCanCancelAnAutomaticWindup:
  let
    w = trafficFixture(0, "open").world
    catapult = w.spawnUnit(0, CatapultUnit, tile2(30, 30))
    enemy = w.spawnUnit(1, PeonUnit, tile2(30, 36))
  w.units[w.unitIndex(enemy)].holdPosition = true
  w.rebuildVision()
  doAssert w.applyFireOnMove(0, catapult, true)
  doAssert w.applyMove(0, catapult, 30, 48)
  w.tickWorld(nil)
  doAssert w.projectiles.len == 1 and w.projectiles[0].impactTick == 0
  let disabled = w.clone()
  doAssert disabled.applyFireOnMove(0, catapult, false)
  doAssert w.applyHoldFire(0, catapult, true)
  for world in [w, disabled]:
    doAssert world.projectiles.len == 0
    doAssert world.units[world.unitIndex(catapult)].cooldown == 0

block manualGroundShotUsesItsOffsetThenRunsTheQueuedMove:
  let (world, catapult, _, _) = fixture()
  let
    unit = world.units[world.unitIndex(catapult)]
    offset = fixedVec2(0.25'fx, -0.125'fx)
    aim = fixedVec2(26.75'fx, 20.375'fx)
  doAssert world.applyHoldFire(0, catapult, true)
  doAssert world.applyAttackGround(0, catapult, 26, 20, offset = offset)
  doAssert unit.groundAttack and unit.groundAttackPoint == aim
  let changedAim = world.clone()
  changedAim.units[changedAim.unitIndex(catapult)].groundAttackPoint.x += 0.125'fx
  doAssert Game(world: world).stateHash() != Game(world: changedAim).stateHash()
  doAssert world.applyMove(0, catapult, 20, 23, append = true)
  let snapshot = world.clone()
  var launched, splashed: bool
  for tick in 0 ..< TickRate * 12:
    world.tickWorld(nil)
    snapshot.tickWorld(nil)
    doAssert Game(world: world).stateHash() == Game(world: snapshot).stateHash()
    for shot in world.projectiles:
      if shot.sourceId == catapult and shot.impactTick > 0:
        doAssert shot.kind == SiegeStone and shot.targetId == NoEntity
        doAssert shot.destination == aim
        launched = true
    for shot in world.projectileImpacts:
      if shot.sourceId == catapult:
        doAssert shot.catapultSplashTile() == tile2(26, 20)
        splashed = true
  doAssert launched, "Hold Fire must still allow an explicit manual shot"
  doAssert splashed, "The manual shot must report its splash tile at impact"
  doAssert unit.holdFire and not unit.groundAttack
  doAssert unit.state == UnitIdle and unit.orderQueue.len == 0
  doAssert unit.tile == tile2(20, 23)

block basicCommandsShareTheCatapultControls:
  let (world, catapult, worker, foreign) = fixture()
  let game = newGame(world.map, TickRate * 30)
  game.world = world
  let source = &"""
if worldTick = 0 then
  print unitHoldFire({catapult}) = 0
  print setHoldFire({catapult}, 1) = 0
  print setHoldFire({catapult}, 2) = 0
  print setHoldFire({worker}, 1) = 0
  print setHoldFire({foreign}, 1) = 0
  print unitHoldPosition({worker}) = 0
  print setHoldPosition({worker}, 1) = 0
  print setHoldPosition({worker}, 2) = 0
  print setHoldPosition({foreign}, 1) = 0
  print moveUnit({worker}, 22, 25) = 0
  print cancel({worker}) = 0
  print unitSelfPreservation({worker})
  print setSelfPreservation({worker}, 0) = 0
  print unitSelfPreservation({catapult}) = 0
  print setSelfPreservation({catapult}, 1) = 0
  print setSelfPreservation({worker}, 2) = 0
  print setSelfPreservation({foreign}, 0) = 0
  print attackGround({catapult}, 26.25, 19.875) = 0
elseif worldTick = {BotCommandDelayTicks} then
  print unitHoldFire({catapult})
  print unitHoldFire({worker})
  print unitHoldPosition({worker})
  print unitHoldPosition({foreign}) = 0
  print unitSelfPreservation({worker}) = 0
  print unitSelfPreservation({foreign}) = 0
  print setHoldPosition({worker}, 0) = 0
  print cancel({catapult}) = 0
  print moveUnit({catapult}, 21, 20) = 0
  print queueAttackGround({catapult}, 26.25, 19.875) = 0
  print attackGround({worker}, 26, 20) = 0
  print attackGround({foreign}, 26, 20) = 0
elseif worldTick = {BotCommandDelayTicks * 2} then
  print unitHoldPosition({worker}) = 0
  print unitHoldFire({catapult})
  print queuedOrderCount({catapult}) = 1
  print queuedOrderKind({catapult}, 0) = {ActionAttackGround}
  print queuedOrderX({catapult}, 0) = 26.25
  print queuedOrderY({catapult}, 0) = 19.875
end if
"""
  game.loadBots([source, ""])
  var values: seq[int32]
  game.brains[0].output = proc(event: PrintEvent) =
    ## Collects assertions emitted by the real BASIC host bindings.
    if event.kind == ValuePrint: values.add event.value
  for step in 0 .. 2:
    world.tick = step.int32 * BotCommandDelayTicks
    game.runBotDecisions()
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert values.len == 36
  for index, value in values:
    doAssert value != 0, &"Stance BASIC assertion {index} returned {value}"
  let queued = world.units[world.unitIndex(catapult)].orderQueue[0]
  doAssert queued.kind == ActionAttackGround
  doAssert queued.first == 26 and queued.second == 20,
    &"Unexpected BASIC ground aim: {queued.first}, {queued.second}, {queued.offset}"
  doAssert queued.offset == fixedVec2(0.25'fx, -0.125'fx)

echo "Unit stances, catapult aims, command validation and BASIC passed"
