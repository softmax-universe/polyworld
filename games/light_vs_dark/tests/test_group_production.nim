import std/unittest
import ../[content, sim, controls, shortcuts, maps, replays]

proc fixture(): Game =
  clearPlayerCommands()
  result = Game(world: newWorld(generateMap(DefaultSeed), TickRate * 60), networked: true)
  result.recorder = initReplayRecorder(Setup(gridTiles: result.world.map.side.uint16,
    maximumTicks: (TickRate * 60).uint32, decisionTicks: DecisionTicks.uint16,
    players: @[ReplayPlayerSetup(id: 0), ReplayPlayerSetup(id: 1)]))
  let w = result.world
  w.buildings.setLen(0)
  w.buildingSlot.setLen(w.map.mines.len + 3)
  for i in 0 .. 2:
    w.buildings.add Building(id: FirstBuildingId + i.int32, owner: 0,
      kind: BarracksBuilding, state: BuildingComplete, hp: 100,
      footprint: BuildingTable[BarracksBuilding].footprint, origin: tile2(20 + i.int32 * 5, 20))
    w.buildingSlot[w.map.mines.len + i] = i.int32
  w.players[0].gold = 10000
  w.players[0].wood = 10000
  w.players[0].foodCap = 100

let selected = @[FirstBuildingId, FirstBuildingId + 1, FirstBuildingId + 2]
suite "selected producer command routing":
  test "2/2/1 chooses one then rapid clicks balance pending loads without mutation":
    let g = fixture()
    for i, count in [2, 2, 1]:
      for n in 0 ..< count: require g.world.applyTrain(0, selected[i], SoldierUnit.ord.int32)
    let before = g.stateHash()
    for n in 0 ..< 4:
      require g.world.performShortcut(0, selected, TrainSoldierShortcut)
    g.flushPlayerCommands()
    check g.stateHash() == before
    require g.submissions.len == 4
    check g.submissions[0].entityId == selected[2]
    check g.submissions[1].entityId == selected[0]
    check g.submissions[2].entityId == selected[1]
    check g.submissions[3].entityId == selected[2]

  test "network-flushed pending trains reserve all capacity and budget":
    let g = fixture()
    g.world.players[0].gold = unitOf(0, SoldierUnit).gold * 2
    require g.world.performShortcut(0, selected, TrainSoldierShortcut)
    g.flushPlayerCommands()
    require g.world.performShortcut(0, selected, TrainSoldierShortcut)
    g.flushPlayerCommands()
    check not g.world.performShortcut(0, selected, TrainSoldierShortcut)
    require g.submissions.len == 2
    check g.submissions[0].entityId == selected[0]
    check g.submissions[1].entityId == selected[1]
    clearPlayerCommands()
    g.world.players[0].gold = 10000
    for n in 0 ..< QueueSlots * selected.len:
      require g.world.performShortcut(0, selected, TrainSoldierShortcut)
      g.flushPlayerCommands()
    check not g.world.performShortcut(0, selected, TrainSoldierShortcut)
    for id in selected:
      var count = 0
      for action in g.submissions[2 .. ^1]:
        if action.entityId == id: inc count
      check count == QueueSlots

  test "full food allows purchases while wood and producer eligibility still apply":
    let g = fixture()
    let food = g.world.players[0].foodUsed
    g.world.players[0].foodCap = food
    require g.world.queueSelectedTrain(0, selected, SoldierUnit)
    require g.world.queueSelectedTrain(0, selected, SoldierUnit)
    g.flushPlayerCommands()
    check g.submissions.len == 2
    for action in g.submissions: check not action.append
    g.submissions.setLen(0)
    clearPlayerCommands()
    g.world.players[0].wood = 0
    check not g.world.queueSelectedTrain(0, selected, CatapultUnit)
    g.world.players[0].wood = 10000
    g.world.buildings[0].hp = 0
    g.world.buildings[1].owner = 1
    g.world.buildings[2].state = BuildingDying
    check not g.world.queueSelectedTrain(0, selected, SoldierUnit)
    g.world.buildings[2].state = BuildingComplete
    g.networked = false
    let gold = g.world.players[0].gold
    require g.world.queueSelectedTrain(0, selected, SoldierUnit)
    check g.world.selectedTrainingCount(0, selected, SoldierUnit) == 1
    g.flushPlayerCommands()
    check g.world.players[0].gold == gold - unitOf(0, SoldierUnit).gold
    check g.world.players[0].foodUsed == food
    check g.world.buildings[2].queueLength == 1
    check g.world.selectedTrainingCount(0, selected, SoldierUnit) == 1
    check g.submissions.len == 0

  test "ordinary training routes unpaid to unfinished producers even without funds or food":
    let
      g = fixture()
      producer = selected[2]
    g.world.players[0].gold = 0
    g.world.players[0].wood = 0
    let food = g.world.players[0].foodUsed
    g.world.players[0].foodCap = food
    g.world.buildings[2].state = BuildingUnderConstruction
    check g.world.selectedTrainingIsDeferred(0, selected, SoldierUnit)
    check TrainSoldierShortcut in g.world.contextualActions(0, @[producer])
    check CancelSiteShortcut in g.world.contextualActions(0, @[producer])
    require g.world.performShortcut(0, selected, TrainSoldierShortcut)
    g.flushPlayerCommands()
    require g.submissions.len == 1
    let train = g.submissions[0]
    check train.kind == ActionTrain and train.entityId == producer and train.append
    require g.world.applyReplayAction(train)
    g.settleProductionReservation(train, 0, accepted = true)
    check g.world.players[0].gold == 0 and g.world.players[0].foodUsed == food
    check g.world.selectedTrainingCount(0, @[producer], SoldierUnit) == 1
    require g.world.queueSelectedUntrain(0, @[producer], SoldierUnit)
    g.flushPlayerCommands()
    require g.submissions.len == 2
    check g.submissions[1].kind == ActionCancelTraining
    check g.submissions[1].first == g.world.buildings[2].queueTickets[0]
    require g.world.applyReplayAction(g.submissions[1])
    check g.world.selectedTrainingCount(0, @[producer], SoldierUnit) == 0

  test "authority rejection retires reservation and selection changes do not discard it":
    let g = fixture()
    g.world.players[0].gold = unitOf(0, SoldierUnit).gold
    require g.world.queueSelectedTrain(0, @[selected[0]], SoldierUnit)
    g.flushPlayerCommands()
    check not g.world.queueSelectedTrain(0, @[selected[1]], SoldierUnit)
    let action = g.submissions[0]
    g.world.buildings[0].state = BuildingUnderConstruction
    check not g.world.applyReplayAction(action)
    g.world.retireProductionReservation(action)
    require g.world.queueSelectedTrain(0, @[selected[1]], SoldierUnit)

  test "unpaid requests consume a slot but leave the direct purchase budget available":
    let g = fixture()
    let producer = @[selected[0]]
    g.world.players[0].gold = unitOf(0, SoldierUnit).gold
    require g.world.queueSelectedTrain(0, producer, SoldierUnit, deferred = true)
    g.flushPlayerCommands()
    require g.world.queueSelectedTrain(0, producer, SoldierUnit)
    check not g.world.queueSelectedTrain(0, producer, SoldierUnit)
    g.flushPlayerCommands()
    require g.submissions.len == 2
    check g.submissions[0].append
    check not g.submissions[1].append

  test "undoing a submitted direct train uses its ticket ahead of unpaid entries":
    let
      g = fixture()
      producer = selected[0]
      kind = SoldierUnit.ord.int32
    require g.world.applyTrain(0, producer, kind, deferred = true)
    let unpaid = g.world.buildings[0].queueTickets[0]
    require g.world.queueSelectedTrain(0, @[producer], SoldierUnit)
    g.flushPlayerCommands()
    require g.submissions.len == 1
    let train = g.submissions[0]
    g.world.tagProductionSubmission(train, 1)
    require g.world.queueSelectedUntrain(0, @[producer], SoldierUnit)
    require g.world.applyReplayAction(train)
    let paid = g.world.buildings[0].queueTickets[0]
    require paid > unpaid and g.world.buildings[0].queueTickets[1] == unpaid
    g.settleProductionReservation(train, 1, accepted = true)
    require g.submissions.len == 2
    check g.submissions[1].kind == ActionCancelTraining
    check g.submissions[1].first == paid

  test "repeat toggles use the latest local setting while waiting for the relay":
    let
      g = fixture()
      producer = selected[0]
    check not g.world.repeatTrainingEnabled(0, producer)
    queueRepeatTraining(0, producer, true)
    g.flushPlayerCommands()
    check g.world.repeatTrainingEnabled(0, producer)
    queueRepeatTraining(0, producer, false)
    check not g.world.repeatTrainingEnabled(0, producer)
    g.flushPlayerCommands()
    require g.submissions.len == 2
    for action in g.submissions:
      check action.kind == ActionRepeatTraining
      require g.world.applyReplayAction(action)
      g.settleProductionReservation(action, 0, accepted = true)
    check not g.world.repeatTrainingEnabled(0, producer)
