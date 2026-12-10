## Deterministic player-wide research, through the authoritative action path.
import constructionfixture
import hallfixture
from trafficfixture import openTrafficMap
import polyworld/tapes, ../[content, maps, replays, sim, controls, multiplayer]

let researchMap = generateMap(DefaultSeed)
proc run(w: World, ticks: int32) =
  for _ in 0 ..< ticks: w.tickWorld(nil)

proc laboratory(): World =
  result = newWorld(researchMap, TickRate * 600)
  result.players[0].gold = 20000
  result.players[0].wood = 20000
  # Reuse registered structures for an isolated research fixture.
  for building in result.buildings.mitems:
    if building.owner == 0: building.kind = BlacksmithBuilding
    elif building.owner == 1: building.kind = BarracksBuilding
  result.retainFixtureHalls()
  # Completed research prerequisites, keeping the Barracks last for lock tests.
  for kind in [LumberMillBuilding, BarracksBuilding]:
    var site = NoTile
    for y in 1'i32 ..< researchMap.side - 4:
      for x in 1'i32 ..< researchMap.side - 4:
        if result.canPlace(kind, x, y):
          site = tile2(x, y)
          break
      if site != NoTile: break
    discard result.addFixtureBuilding(0, kind, site.x.int32, site.y.int32)

proc smith(w: World): int32 =
  for b in w.buildings:
    if b.owner == 0 and b.kind == BlacksmithBuilding: return b.id

block authoritativeResearchStarts:
  let w = laboratory()
  doAssert w.applyReplayAction(ReplayAction(kind: ActionResearch, playerId: 0,
    entityId: w.smith(), first: TemperedEdges.ord.int32)),
    "Research action must start at the owned completed Blacksmith"

block sequentialCompletion:
  let w = laboratory()
  let id = w.smith()
  for level in 1'i32 .. MaxResearchLevel:
    let beforeGold = w.players[0].gold
    let beforeWood = w.players[0].wood
    let cost = researchStats(TemperedEdges, level)
    doAssert w.applyResearch(0, id, TemperedEdges.ord.int32)
    doAssert w.players[0].gold == beforeGold - cost.gold
    doAssert w.players[0].wood == beforeWood - cost.wood
    doAssert not w.applyResearch(0, id, RunedPlating.ord.int32)
    w.run(cost.ticks - 1)
    doAssert w.researchLevel(0, TemperedEdges) == level - 1
    doAssert w.researchInProgress(0, TemperedEdges)
    w.run(1)
    doAssert w.researchLevel(0, TemperedEdges) == level
    doAssert not w.researchInProgress(0, TemperedEdges)
  doAssert not w.canResearch(0, id, TemperedEdges)

block cancellationAndDestruction:
  let w = laboratory()
  let id = w.smith()
  doAssert w.applyResearch(0, id, RunedPlating.ord.int32)
  let gold = w.players[0].gold
  doAssert w.applyCancel(0, id)
  doAssert w.players[0].gold == gold
  doAssert not w.researchInProgress(0, RunedPlating)
  doAssert w.applyResearch(0, id, RunedPlating.ord.int32)
  w.damageEntity(id, 100000)
  doAssert w.buildings[w.buildingIndex(id)].researchTicks == 0
  w.run(researchStats(RunedPlating, 1).ticks)
  doAssert w.researchLevel(0, RunedPlating) == 0

block passiveCombatAndMovement:
  let w = laboratory()
  for player in 0'i32 .. 1'i32:
    for level in 1'i32 .. MaxResearchLevel:
      for category in ResearchKind:
        w.players[player].researchLevels[category] =
          min(level, researchMaxLevel(category))
      for kind in UnitKind:
        let base = unitOf(player, kind)
        let actual = w.unitStats(player, kind)
        let armorLevel = if kind == PeonUnit: min(level, 2'i32) else: level
        doAssert actual.armorTenths == base.armorTenths + 20 * armorLevel
        let basicBonus = case kind
          of SoldierUnit: (if level == 1: 20 else: 118)
          of KnightUnit, ClericUnit, MageUnit: 20 * level
          else: 0
        doAssert actual.basicTenths == base.basicTenths + basicBonus
        doAssert actual.piercingTenths == base.piercingTenths +
          (if kind == ArcherUnit: 10 * level else: 0)
        doAssert actual.hp == base.hp and actual.stepTicks == base.stepTicks
        let
          speed = w.unitMoveSpeed(player, kind)
          milliTilesPerSecond = case kind
            of PeonUnit: 1224'i32
            of SoldierUnit, ArcherUnit, MageUnit, ClericUnit: 1046'i32
            of SummonUnit: 897'i32
            of KnightUnit: (if level == 1: 1624'i32 else: 1874'i32)
            of CatapultUnit: 562'i32
            of SkeletonUnit: 747'i32
            of SpiderUnit: 1900'i32
        doAssert abs(speed * fixed(TickRate) -
          fixed(milliTilesPerSecond) / fixed(1000) * 1.2'fx) <= 0.001'fx

block researchStateIsHashedAndCloned:
  let w = laboratory()
  let baseline = Game(world: w).stateHash()
  w.players[0].researchLevels[RunedPlating] = 1
  doAssert Game(world: w).stateHash() != baseline, "Completed research is authoritative"
  w.players[0].researchLevels[RunedPlating] = 0
  let i = w.buildingIndex(w.smith())
  w.buildings[i].researchKind = TemperedEdges
  w.buildings[i].researchLevel = 1
  w.buildings[i].researchTicks = 3
  w.buildings[i].researchTotal = 3
  doAssert Game(world: w).stateHash() != baseline
  let snapshot = w.clone()
  for field in 0 .. 3:
    let altered = w.clone()
    case field
    of 0: altered.buildings[i].researchKind = RunedPlating
    of 1: altered.buildings[i].researchLevel = 2
    of 2: altered.buildings[i].researchTicks = 2
    else: altered.buildings[i].researchTotal = 4
    doAssert Game(world: altered).stateHash() != Game(world: snapshot).stateHash()
  w.run(3)
  doAssert w.researchLevel(0, TemperedEdges) == 1
  doAssert snapshot.researchLevel(0, TemperedEdges) == 0
  doAssert snapshot.buildings[i].researchTicks == 3
  w.restore(snapshot)
  doAssert Game(world: w).stateHash() == Game(world: snapshot).stateHash()

block controlQueueSubmitsWithoutLocalMutation:
  let game = newGame(researchMap, TickRate * 600)
  game.world = laboratory()
  var setup = Setup(mapSeed: researchMap.seed, tickRate: TickRate.uint16,
    gridTiles: researchMap.side.uint16, decisionTicks: DecisionTicks.uint16,
    maximumTicks: uint32(TickRate * 600), mapHash: researchMap.hash,
    contentHash: contentHash(), mapSettings: researchMap.settings)
  for i, origin in researchMap.hallOrigin:
    setup.players.add ReplayPlayerSetup(id: i.int32,
      startX: origin.x.int32, startY: origin.y.int32)
  game.recorder = initReplayRecorder(setup)
  game.networked = true
  let baseline = game.stateHash()
  clearPlayerCommands()
  queueResearch(0, game.world.smith(), TemperedEdges)
  game.flushPlayerCommands()
  doAssert game.stateHash() == baseline
  doAssert game.submissions.len == 1, "Research follows the ordinary command queue"
  let action = game.submissions[0]
  doAssert action.kind == ActionResearch
  let decoded = decodeSubmission(encodeSubmission(action))
  doAssert decoded.first == TemperedEdges.ord.int32
  doAssert decoded.entityId == action.entityId
  let peer = game.world.clone()
  let initial = game.world.clone()
  game.networked = false
  proc decide(w: World) =
    if w.tick == 1:
      doAssert game.applyResearch(0, action.entityId, action.first)
      doAssert not game.applyResearch(0, action.entityId, action.first)
  proc peerDecide(w: World) =
    if w.tick == 1: doAssert w.applyReplayAction(decoded)
  for _ in 0 ..< researchStats(TemperedEdges, 1).ticks:
    game.world.tickWorld(decide)
    peer.tickWorld(peerDecide)
    doAssert game.stateHash() == Game(world: peer).stateHash()
    game.recorder.recordHash(game.stateHash())
  let tape = decodeReplay(encodeReplay(game.recorder.data))
  doAssert tape.actions.len == 1
  doAssert tape.actions[0].kind == ActionResearch
  let playback = Game(world: initial)
  let cursor = initReplayPlayer(tape)
  proc replay(w: World) =
    var replayAction: ReplayAction
    while cursor.takeActionAt(w.tick.uint32, replayAction):
      doAssert w.applyReplayAction(replayAction)
  for hash in tape.hashes:
    playback.world.tickWorld(replay)
    doAssert playback.stateHash() == hash
  doAssert playback.world.researchLevel(0, TemperedEdges) == 1
  var deferred = action
  deferred.append = true
  deferred.validateAction(setup)
  let deferredDecoded = decodeSubmission(encodeSubmission(deferred))
  doAssert deferredDecoded.append and deferredDecoded.kind == ActionResearch
  doAssert deferredDecoded.entityId == deferred.entityId
  doAssert deferredDecoded.first == deferred.first
  for field in 0 .. 4:
    var invalid = action
    case field
    of 0: invalid.first = ResearchKind.high.ord.int32 + 1
    of 1: invalid.second = 1
    of 2: invalid.third = 1
    of 3: invalid.entityId = FirstUnitId
    else: invalid.offset.x = 0.1'fx
    var rejected = false
    try: invalid.validateAction(setup)
    except ReplayError: rejected = true
    doAssert rejected
  var old = tape
  old.header.gameVersion = 30
  var rejected = false
  try: old.validate()
  except ReplayError: rejected = true
  doAssert rejected
  doAssert LvdNetworkProtocol >= 4 # Research requires the packed-seat protocol.

block eligibilityAndPlayerWideLocks:
  let w = laboratory()
  let id = w.smith()
  let i = w.buildingIndex(id)
  let baseline = Game(world: w).stateHash()
  for player in [-1'i32, 1, 100]:
    doAssert not w.applyResearch(player, id, TemperedEdges.ord.int32)
  for value in [-1'i32, ResearchKind.high.ord.int32 + 1, int32.high]:
    doAssert not w.applyResearch(0, id, value)
  doAssert not w.applyResearch(0, NoEntity, TemperedEdges.ord.int32)
  doAssert not w.applyResearch(0, id, KeenflightArrows.ord.int32)
  doAssert Game(world: w).stateHash() == baseline
  w.buildings[i].state = BuildingUnderConstruction
  doAssert not w.canResearch(0, id, TemperedEdges)
  w.buildings[i].state = BuildingComplete
  w.players[0].gold = 749
  doAssert not w.canResearch(0, id, TemperedEdges)
  w.players[0].gold = 20000
  w.players[0].wood = 0
  doAssert w.canResearch(0, id, TemperedEdges)
  # The completed barracks is a normal live prerequisite, never a campaign gate.
  let barracks = w.buildings.high
  w.buildings[barracks].state = BuildingUnderConstruction
  doAssert not w.canResearch(0, id, TemperedEdges)
  w.buildings[barracks].state = BuildingComplete
  doAssert w.applyResearch(0, id, TemperedEdges.ord.int32)
  # Reuse opponent's registered structure as another smith for this lock check.
  var other = -1
  for index, b in w.buildings:
    if b.owner == 1 and b.kind == BarracksBuilding: other = index
  w.buildings[other].owner = 0
  w.buildings[other].kind = BlacksmithBuilding
  doAssert not w.canResearch(0, w.buildings[other].id, TemperedEdges)
  doAssert w.canResearch(0, w.buildings[other].id, RunedPlating)
  doAssert w.applyResearch(0, w.buildings[other].id, RunedPlating.ord.int32)
  w.damageEntity(id, 100000)
  doAssert not w.researchInProgress(0, TemperedEdges)
  doAssert w.researchInProgress(0, RunedPlating)

block healingUnlockCosts750Gold:
  let w = laboratory()
  let id = w.smith()
  w.buildings[w.buildingIndex(id)].kind = ChurchBuilding
  let cost = researchStats(FleshBindResearch, 1)
  doAssert cost.gold == 750 and cost.wood == 0
  w.players[0].gold = 749
  w.players[0].wood = 0
  doAssert not w.canResearch(0, id, FleshBindResearch)
  doAssert not w.applyResearch(0, id, FleshBindResearch.ord.int32)
  w.players[0].gold = 750
  doAssert w.applyResearch(0, id, FleshBindResearch.ord.int32)
  doAssert w.players[0].gold == 0 and w.players[0].wood == 0
  w.run(cost.ticks)
  doAssert w.researchLevel(0, FleshBindResearch) == 1

block categoriesUseTheirOwnResearchLimit:
  for category in ResearchKind:
    let w = laboratory()
    let i = w.buildingIndex(w.smith())
    w.buildings[i].kind = researchBuilding(category)
    doAssert researchMaxLevel(category) ==
      (if category < RaiseDeadResearch: 2 else: 1)
    for level in 1'i32 .. researchMaxLevel(category):
      let cost = researchStats(category, level)
      if category < RaiseDeadResearch:
        doAssert cost.gold == (if level == 1: 750 else: 1500)
        doAssert cost.wood == 0
      else:
        doAssert cost.gold > 0 and cost.wood == 0
      w.players[0].gold = cost.gold
      w.players[0].wood = 0
      let seconds =
        if category == DaemonResearch: 56'i32
        elif category in {TemperedEdges, RunedPlating, RaiseDeadResearch,
            DarkVisionResearch, FleshBindResearch}: 24'i32
        else: 28'i32
      doAssert cost.ticks == seconds * TickRate
      doAssert w.applyResearch(0, w.buildings[i].id, category.ord.int32)
      doAssert w.players[0].gold == 0 and w.players[0].wood == 0
      let paid = Game(world: w).stateHash()
      doAssert not w.applyResearch(0, w.buildings[i].id, category.ord.int32)
      doAssert Game(world: w).stateHash() == paid
      doAssert w.buildings[i].researchLevel == level
      w.run(cost.ticks - 1)
      doAssert w.buildings[i].researchTicks == 1
      doAssert w.researchLevel(0, category) == level - 1
      w.run(1)
      doAssert w.researchLevel(0, category) == level
      doAssert w.buildings[i].researchTicks == 0
      doAssert w.researchLevel(1, category) == 0
    w.players[0].gold = 20000
    w.players[0].wood = 20000
    let completed = Game(world: w).stateHash()
    doAssert not w.canResearch(0, w.buildings[i].id, category)
    doAssert not w.applyResearch(0, w.buildings[i].id, category.ord.int32)
    doAssert Game(world: w).stateHash() == completed
    doAssert researchStats(category, 0) == ResearchStats()
    doAssert researchStats(category, researchMaxLevel(category) + 1) ==
      ResearchStats()
    doAssert researchName(category).len > 0

block actualCombatExistingAndNewUnits:
  let combatMap = openTrafficMap()
  for category in [KeenflightArrows, TemperedEdges, RunedPlating]:
    for newUnit in [false, true]:
      let w = newWorld(combatMap, TickRate * 600)
      let center = combatMap.side div 2
      let kind = if category == KeenflightArrows: ArcherUnit else: SoldierUnit
      if newUnit:
        w.players[0].researchLevels[category] = 2
        w.players[1].researchLevels[category] = 2
      let attacker = w.spawnUnit(0, kind, tile2(center, center))
      let defender = w.spawnUnit(1, PeonUnit, tile2(center + 1, center))
      if kind == SoldierUnit:
        w.units[w.unitIndex(defender)].body.pos.x -= 0.35'fx
      let base = w.clone()
      base.players[0].researchLevels[category] = 0
      base.players[1].researchLevels[category] = 0
      w.players[0].researchLevels[category] = 2
      w.players[1].researchLevels[category] = 2
      w.rebuildVision()
      base.rebuildVision()
      doAssert base.applyAttack(0, attacker, defender)
      doAssert w.applyAttack(0, attacker, defender)
      for _ in 0 ..< 120:
        base.run(1)
        w.run(1)
        let baseHp = base.units[base.unitIndex(defender)].hp
        let hp = w.units[w.unitIndex(defender)].hp
        if baseHp < unitOf(1, PeonUnit).hp:
          let hpDifferenceTenths = case category
            of RunedPlating: 40
            of TemperedEdges: -118
            else: -20
          doAssert abs((hp - baseHp) * CombatStatScale - hpDifferenceTenths) < CombatStatScale
          break
      doAssert base.units[base.unitIndex(defender)].hp < unitOf(1, PeonUnit).hp

block buildingsGainCompletedShieldArmor:
  let w = laboratory()
  let attacker = w.spawnUnit(1, SoldierUnit,
    tile2(researchMap.hallOrigin[0].x.int32 - 1, researchMap.hallOrigin[0].y.int32))
  let target = w.smith()
  let baseline = w.clone()
  w.players[0].researchLevels[RunedPlating] = 2
  w.rebuildVision()
  baseline.rebuildVision()
  doAssert w.applyAttack(1, attacker, target)
  doAssert baseline.applyAttack(1, attacker, target)
  let hp = w.buildings[w.buildingIndex(target)].hp
  for _ in 0 ..< 120:
    w.run(1)
    baseline.run(1)
    let baselineHp = baseline.buildings[baseline.buildingIndex(target)].hp
    if baselineHp < hp:
      doAssert w.buildings[w.buildingIndex(target)].hp == baselineHp + 4
      break
  doAssert w.buildings[w.buildingIndex(target)].hp < hp

block actualKnightMovement:
  let map = openTrafficMap()
  let w = newWorld(map, 1000)
  let center = 25'i32
  let knight = w.spawnUnit(0, KnightUnit, tile2(center, center))
  let ordinary = w.clone()
  w.players[0].researchLevels[WindrunnerTraining] = 2
  doAssert ordinary.applyMove(0, knight, center + 8, center)
  doAssert w.applyMove(0, knight, center + 8, center)
  ordinary.run(2 * TickRate)
  w.run(2 * TickRate)
  doAssert w.units[w.unitIndex(knight)].body.pos.x >
    ordinary.units[ordinary.unitIndex(knight)].body.pos.x

echo "LvD research tests passed"
