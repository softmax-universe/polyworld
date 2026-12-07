## Unit stances share selection, keyboard and authoritative command routing.
import trafficfixture, ../[attackorders, controls, multiplayer, replays, shortcuts]

proc networkGame(world: World): Game =
  ## Supplies the real command validator with the fixture's match metadata.
  let setup = Setup(mapSeed: world.map.seed, tickRate: TickRate.uint16,
    gridTiles: world.map.side.uint16, decisionTicks: DecisionTicks.uint16,
    maximumTicks: world.maximumTicks.uint32, mapHash: 1,
    contentHash: contentHash(), players: @[
      ReplayPlayerSetup(id: 0, startX: 3, startY: 3),
      ReplayPlayerSetup(id: 1, startX: 72, startY: 72)])
  Game(world: world, networked: true, recorder: initReplayRecorder(setup))

proc acceptSubmissions(game: Game) =
  ## Applies accepted network intents before checking the next toggle.
  for action in game.submissions:
    doAssert game.world.applyReplayAction(action)
  game.submissions.setLen(0)

block everyUnitExposesItsStances:
  for kind in UnitKind:
    clearPlayerCommands()
    let
      world = trafficFixture(0, "open").world
      id = world.spawnUnit(0, kind, tile2(25, 25))
      unit = world.units[world.unitIndex(id)]
      game = world.networkGame()
      actions = world.contextualActions(0, [id])
    doAssert HoldFireShortcut in actions
    doAssert HoldPositionShortcut in actions
    doAssert (SelfPreservationShortcut in actions) == kind.canDodgeCatapultShots
    doAssert unit.selfPreservation == kind.canDodgeCatapultShots
    doAssert (world.selectedUnitStance(0, [id], SelfPreservationStance) == StanceOn) ==
      kind.canDodgeCatapultShots
    doAssert (FireOnMoveShortcut in actions) == kind.isRanged
    doAssert (AttackGroundShortcut in actions) == (kind == CatapultUnit)
    doAssert world.performShortcut(0, [id], HoldFireShortcut)
    doAssert world.performShortcut(0, [id], HoldPositionShortcut)
    game.flushPlayerCommands()
    doAssert game.submissions.len == 2
    doAssert game.submissions[0].kind == ActionHoldFire
    doAssert game.submissions[1].kind == ActionHoldPosition
    doAssert not unit.holdFire and not unit.standGround
    for action in game.submissions:
      doAssert action.entityId == id and action.first == 1
    game.acceptSubmissions()
    doAssert unit.holdFire and unit.standGround
    doAssert world.performShortcut(0, [id], HoldFireShortcut)
    doAssert world.performShortcut(0, [id], HoldPositionShortcut)
    game.flushPlayerCommands()
    doAssert game.submissions.len == 2
    for action in game.submissions:
      doAssert action.first == 0
    game.acceptSubmissions()
    doAssert not unit.holdFire and not unit.standGround

block mixedSelectionsUseOneModeAndExcludeUnavailableUnits:
  clearPlayerCommands()
  let
    world = trafficFixture(0, "open").world
    worker = world.spawnUnit(0, PeonUnit, tile2(25, 25))
    archer = world.spawnUnit(0, ArcherUnit, tile2(25, 27))
    catapult = world.spawnUnit(0, CatapultUnit, tile2(25, 29))
    foreign = world.spawnUnit(1, SoldierUnit, tile2(40, 40))
    dying = world.spawnUnit(0, SoldierUnit, tile2(27, 25))
    inside = world.spawnUnit(0, PeonUnit, tile2(27, 27))
    eligible = [worker, archer, catapult]
    selected = @[worker, foreign, archer, dying, inside, catapult,
      NoEntity, world.buildings[0].id]
    game = world.networkGame()
  world.units[world.unitIndex(dying)].state = UnitDying
  world.units[world.unitIndex(inside)].state = UnitInMine
  doAssert world.applyHoldFire(0, archer, true)
  doAssert world.applyHoldPosition(0, worker, true)
  doAssert not world.selectedUnitsHoldFire(0, selected)
  doAssert not world.selectedUnitsHoldPosition(0, selected)
  doAssert world.selectedUnitStance(0, selected) == StanceMixed
  doAssert world.selectedUnitStance(0, selected, HoldPositionStance) == StanceMixed
  for shortcut in [HoldFireShortcut, HoldPositionShortcut]:
    doAssert world.performShortcut(0, selected, shortcut)
  game.flushPlayerCommands()
  doAssert game.submissions.len == eligible.len * 2
  for i, action in game.submissions:
    doAssert action.entityId == eligible[i mod eligible.len]
    doAssert action.first == 1
  game.acceptSubmissions()
  doAssert world.selectedUnitsHoldFire(0, selected)
  doAssert world.selectedUnitsHoldPosition(0, selected)
  doAssert world.selectedUnitStance(0, selected) == StanceOn
  doAssert world.selectedUnitStance(0, selected, HoldPositionStance) == StanceOn
  for shortcut in [HoldFireShortcut, HoldPositionShortcut]:
    doAssert world.performShortcut(0, selected, shortcut)
  game.flushPlayerCommands()
  doAssert game.submissions.len == eligible.len * 2
  for action in game.submissions:
    doAssert action.first == 0
  game.acceptSubmissions()
  doAssert not world.selectedUnitsHoldFire(0, selected)
  doAssert not world.selectedUnitsHoldPosition(0, selected)
  doAssert world.selectedUnitStance(0, selected) == StanceOff
  doAssert world.selectedUnitStance(0, selected, HoldPositionStance) == StanceOff
  let invalid = [foreign, dying, inside, NoEntity, world.buildings[0].id]
  doAssert SelfPreservationShortcut notin world.contextualActions(0, invalid)
  doAssert not world.queueSelectedHoldFire(0, invalid, true)
  doAssert not world.queueSelectedHoldPosition(0, invalid, true)
  game.flushPlayerCommands()
  doAssert game.submissions.len == 0

  doAssert world.applySelfPreservation(0, archer, false)
  doAssert world.selectedUnitStance(0, selected, SelfPreservationStance) == StanceMixed
  doAssert not world.performShortcut(0, [catapult], SelfPreservationShortcut)
  let dodgers = [worker, archer]
  for enabled in [true, false]:
    doAssert world.performShortcut(0, selected, SelfPreservationShortcut)
    game.flushPlayerCommands()
    doAssert game.submissions.len == dodgers.len
    for i, action in game.submissions:
      doAssert action.kind == ActionSelfPreservation and action.entityId == dodgers[i]
      doAssert action.first == int32(enabled)
    game.acceptSubmissions()
    let expected = if enabled: StanceOn else: StanceOff
    doAssert world.selectedUnitStance(0, selected, SelfPreservationStance) == expected
    doAssert not world.units[world.unitIndex(catapult)].selfPreservation
  for id in [foreign, dying, inside]:
    doAssert world.units[world.unitIndex(id)].selfPreservation

  doAssert world.applyFireOnMove(0, archer, true)
  doAssert world.selectedUnitStance(0, selected, FireOnMoveStance) == StanceMixed
  for enabled in [true, false]:
    doAssert world.performShortcut(0, selected, FireOnMoveShortcut)
    game.flushPlayerCommands()
    doAssert game.submissions.len == 2
    for i, action in game.submissions:
      doAssert action.kind == ActionFireOnMove and action.first == int32(enabled)
      doAssert action.entityId == [archer, catapult][i]
      var decoded = decodeSubmission(encodeSubmission(action))
      decoded.tick = action.tick
      doAssert decoded == action
    game.acceptSubmissions()
    let stance = if enabled: StanceOn else: StanceOff
    doAssert world.selectedUnitStance(0, selected, FireOnMoveStance) == stance
  doAssert not world.applyFireOnMove(0, worker, true)
  doAssert not world.applyFireOnMove(1, archer, true)
  for value in [-1'i32, 2'i32]:
    doAssert not world.applyReplayAction(ReplayAction(kind: ActionFireOnMove,
      playerId: 0, entityId: archer, first: value))

block stanceKeysResolveAndSuppressRepeats:
  var state: ShortcutState
  let actions = StanceActions
  doAssert DefaultShortcuts[HoldFireShortcut] == "F"
  doAssert DefaultShortcuts[HoldPositionShortcut] == "V"
  doAssert DefaultShortcuts[FireOnMoveShortcut] == "Q"
  doAssert DefaultShortcuts[SelfPreservationShortcut] == "P"
  for action in actions:
    let key = DefaultShortcuts[action][0]
    let pressed = state.pressShortcut(DefaultShortcuts, key, 0,
      actions = actions)
    doAssert pressed.consumed and pressed.action == action.ord
    doAssert state.pressShortcut(DefaultShortcuts, key, 0,
      actions = actions).action == -1
    state.releaseShortcut(key)

echo "Unit stance palettes, mixed toggles and keyboard intents passed"
