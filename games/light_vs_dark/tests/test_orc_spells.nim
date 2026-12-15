import constructionfixture
import std/strformat, bassy
import trafficfixture,
  ../[bots, multiplayer, rendervisibility, replays]
from ../shortcuts import selectedSpellCaster

proc run(world: World, ticks: int32) =
  ## Advances the authoritative simulation without bots or rendering.
  for tick in 0 ..< ticks:
    world.tickWorld(nil)

proc fixture(): World =
  ## Keeps registered halls while isolating spell subjects on open ground.
  result = trafficFixture(0, "open").world
  for player in result.players.mitems:
    player.gold = 20000
    player.wood = 20000
    player.foodUsed = 0

proc addUnit(world: World, player: int32, kind: UnitKind,
    at: Tile2): Unit =
  ## Spawns a test subject with normal food bookkeeping and no idle combat.
  let id = world.spawnUnit(player, kind, at)
  result = world.units[world.unitIndex(id)]
  result.holdPosition = true
  # These fixtures exercise explicit casts; default-on automation has its own suite.
  result.autoRaise = false
  world.players[player].foodUsed += unitOf(player, kind).food

proc unlock(world: World, player: int32, spell: SpellKind) =
  ## Sets up a researched spell for effect-focused tests.
  world.players[player].researchLevels[spellResearch(spell)] = 1

proc count(world: World, player: int32, kind: UnitKind): int =
  ## Counts living summons without mistaking corpses for successful spawns.
  for unit in world.units:
    if unit.owner == player and unit.kind == kind and unit.hp > 0:
      inc result

block casterManaStartsRegeneratesAndCaps:
  for player in 0'i32 .. 1'i32:
    for kind in [ClericUnit, MageUnit]:
      let
        world = fixture()
        caster = world.addUnit(player, kind, tile2(20, 20))
        patient = world.addUnit(player, SoldierUnit, tile2(22, 20))
      patient.hp = 10
      doAssert caster.mana == 85
      let regenInterval = if kind == MageUnit: 40'i32 else: 20'i32
      world.run(regenInterval - 1)
      doAssert caster.mana == 85
      world.run(1)
      doAssert caster.mana == 86
      doAssert patient.hp == 10, "Unresearched casters must not automatically heal"
      caster.mana = 254
      caster.manaRegenTicks = 0
      world.run(regenInterval * 2)
      doAssert caster.mana == 255

block bothCastersMatchSoldierMovement:
  let world = fixture()
  for player in 0'i32 .. 1'i32:
    for kind in [ClericUnit, MageUnit]:
      doAssert world.unitMoveSpeed(player, kind) == world.unitMoveSpeed(player, SoldierUnit)

block basicAttacksSpendManaAndWaitWhenEmpty:
  for kind in [ClericUnit, MageUnit]:
    let
      world = fixture()
      caster = world.addUnit(0, kind, tile2(20, 20))
      enemy = world.addUnit(1, SoldierUnit, tile2(21, 20))
    world.rebuildVision()
    caster.mana = CasterAttackManaCost
    doAssert world.applyAttack(0, caster.id, enemy.id)
    world.run(attackWindupTicks(kind))
    doAssert caster.mana == CasterAttackManaCost and world.projectiles.len == 0
    world.run(1)
    doAssert caster.mana == 0 and world.projectiles.len == 1
    world.run(world.projectiles[0].impactTick - world.tick)
    let health = enemy.hp
    caster.cooldown = 0
    caster.manaRegenTicks = 0
    world.run(CasterManaRegenTicks - 1)
    doAssert caster.mana == 0 and enemy.hp == health,
      "An empty caster must not make free attacks while waiting for mana"

block spellResearchIsPaidIndependentAndOneTime:
  let
    world = fixture()
    worker = world.addUnit(0, PeonUnit, tile2(20, 20))
  discard world.addFixtureBuilding(worker.owner, BarracksBuilding, 24, 20)
  discard world.addFixtureBuilding(worker.owner, LumberMillBuilding, 28, 20)
  let
    church = world.addFixtureBuilding(worker.owner, ChurchBuilding, 24, 24)
    tower = world.addFixtureBuilding(worker.owner, TowerBuilding, 28, 24)
  for caster in [ClericUnit, MageUnit]:
    doAssert not world.canTrain(tower, caster)
    doAssert not world.applyTrain(0, tower, caster.ord.int32)
    doAssert world.applyTrain(0, church, caster.ord.int32)
    doAssert not world.canResearch(0, church, DaemonResearch)
    doAssert not world.applyResearch(0, church, DaemonResearch.ord.int32)
    doAssert world.applyCancel(0, church)
  for spell in [DaemonSpell, FleshBindSpell, SpidersSpell,
      RaiseDeadSpell, PoisonCloudSpell, DarkVisionSpell]:
    let
      kind = spellResearch(spell)
      price = researchStats(kind, 1)
    world.players[0].gold += price.gold
    let
      gold = world.players[0].gold
      wood = world.players[0].wood
    doAssert researchBuilding(kind) == ChurchBuilding
    doAssert not world.canResearch(0, tower, kind)
    doAssert not world.applyResearch(0, tower, kind.ord.int32)
    doAssert world.applyResearch(0, church, kind.ord.int32)
    doAssert world.players[0].gold == gold - price.gold
    doAssert world.players[0].wood == wood
    for trainee in [ClericUnit, MageUnit]:
      doAssert not world.canTrain(church, trainee)
      doAssert not world.applyTrain(0, church, trainee.ord.int32),
        "Training and spell research must not overlap in the same producer"
    world.run(price.ticks - 1)
    doAssert world.researchLevel(0, kind) == 0
    world.run(1)
    doAssert world.researchLevel(0, kind) == 1
    doAssert not world.canResearch(0, church, kind)
  for kind in [SummonUnit, SkeletonUnit, SpiderUnit]:
    doAssert not world.canTrain(church, kind)
    doAssert not world.applyTrain(0, church, kind.ord.int32)

block failedSpellsDoNotSpendOrDisturbOrders:
  let
    world = fixture()
    caster = world.addUnit(0, MageUnit, tile2(20, 20))
  caster.mana = 255
  doAssert world.applyMove(0, caster.id, 25, 20)
  let locked = Game(world: world).stateHash()
  doAssert not world.applyCast(0, caster.id, DaemonSpell.ord.int32)
  doAssert Game(world: world).stateHash() == locked
  world.unlock(0, DaemonSpell)
  caster.mana = 254
  let shortMana = Game(world: world).stateHash()
  doAssert not world.applyCast(0, caster.id, DaemonSpell.ord.int32)
  doAssert Game(world: world).stateHash() == shortMana
  caster.mana = 255
  let invalid = Game(world: world).stateHash()
  doAssert not world.applyCast(1, caster.id, DaemonSpell.ord.int32)
  doAssert not world.applyCast(0, caster.id, RaiseDeadSpell.ord.int32)
  doAssert not world.applyCast(0, caster.id, SpellKind.high.ord.int32 + 1)
  doAssert not world.applyCast(0, caster.id, DaemonSpell.ord.int32, 1, 0)
  doAssert Game(world: world).stateHash() == invalid
  for y in 19'i32 .. 21'i32:
    for x in 19'i32 .. 21'i32:
      if x != 20 or y != 20:
        world.blocker[world.map.tileIndex(x, y)] = TreeBlocker
  let blocked = Game(world: world).stateHash()
  doAssert not world.applyCast(0, caster.id, DaemonSpell.ord.int32)
  doAssert Game(world: world).stateHash() == blocked

block eachCasterRejectsTheOtherSpellbookEvenWithEveryResearchUnlocked:
  for player in 0'i32 .. 1'i32:
    let
      world = fixture()
      necrolyte = world.addUnit(player, ClericUnit, tile2(20, 20))
      warlock = world.addUnit(player, MageUnit, tile2(20, 21))
      patient = world.addUnit(player, SoldierUnit, tile2(22, 20))
      corpse = world.addUnit(player, SoldierUnit, tile2(22, 22))
    for spell in SpellKind: world.unlock(player, spell)
    world.damageEntity(corpse.id, corpse.hp)
    world.run(CorpseDelayTicks)
    world.rebuildVision()
    necrolyte.mana = 255
    warlock.mana = 255
    patient.hp -= 1
    for spell in SpellKind:
      var first, second: int32
      case spell
      of DarkVisionSpell, PoisonCloudSpell:
        first = 22
        second = 20
      of FleshBindSpell:
        first = patient.id
      else:
        discard
      for caster in [necrolyte, warlock]:
        let allowed = if caster == necrolyte:
          spell in {RaiseDeadSpell, DarkVisionSpell, FleshBindSpell}
        else:
          spell in {PoisonCloudSpell, SpidersSpell, DaemonSpell}
        doAssert world.canCast(player, caster.id, spell.ord.int32,
          first, second) == allowed
        if not allowed:
          let before = Game(world: world).stateHash()
          doAssert not world.applyCast(player, caster.id, spell.ord.int32,
            first, second)
          doAssert caster.mana == 255
          doAssert Game(world: world).stateHash() == before

block summonsSpendManaPerSpawnAndIgnoreFood:
  for player in 0'i32 .. 1'i32:
    for spell in [SpidersSpell, DaemonSpell]:
      let
        world = fixture()
        caster = world.addUnit(player, MageUnit, tile2(20, 20))
        gold = world.players[player].gold
        wood = world.players[player].wood
      world.unlock(player, spell)
      caster.mana = 255
      world.players[player].foodUsed = world.players[player].foodCap
      let food = world.players[player].foodUsed
      doAssert world.applyCast(player, caster.id, spell.ord.int32)
      world.run(SpellWindupTicks - 1)
      doAssert caster.mana == 255 and world.unitCount(player) == 1
      world.run(1)
      doAssert world.players[player].gold == gold
      doAssert world.players[player].wood == wood
      doAssert world.players[player].foodUsed == food
      if spell == SpidersSpell:
        doAssert world.count(player, SpiderUnit) == 4 and caster.mana == 15
      else:
        doAssert world.count(player, SummonUnit) == 1 and caster.mana == 0

block raisingDeadConsumesEachCorpseOnce:
  let
    world = fixture()
    caster = world.addUnit(0, ClericUnit, tile2(20, 20))
  world.unlock(0, RaiseDeadSpell)
  caster.mana = 255
  for x in 21'i32 .. 24'i32:
    let victim = world.addUnit(0, SoldierUnit, tile2(x, 22))
    world.damageEntity(victim.id, victim.hp)
  # The caster's own sight does not cover every corpse; keep the batch visible.
  discard world.addUnit(0, ArcherUnit, tile2(23, 23))
  doAssert not world.canCast(0, caster.id, RaiseDeadSpell.ord.int32)
  world.run(CorpseDelayTicks)
  let food = world.players[0].foodUsed
  doAssert world.applyCast(0, caster.id, RaiseDeadSpell.ord.int32)
  world.run(SpellWindupTicks)
  doAssert world.count(0, SkeletonUnit) == 3 and caster.mana == 45
  doAssert world.players[0].foodUsed == food
  caster.mana = 255
  doAssert world.applyCast(0, caster.id, RaiseDeadSpell.ord.int32)
  world.run(SpellWindupTicks)
  doAssert world.count(0, SkeletonUnit) == 4 and caster.mana == 185
  doAssert not world.applyCast(0, caster.id, RaiseDeadSpell.ord.int32),
    "Consumed corpses must not produce another skeleton"

block corpseTimingAndMarkersFollowRaiseDead:
  let
    world = fixture()
    caster = world.addUnit(0, ClericUnit, tile2(20, 20))
    outside = world.addUnit(1, SoldierUnit, tile2(26, 21))
    edge = world.addUnit(1, SoldierUnit, tile2(26, 20))
    blocked = world.addUnit(1, PeonUnit, tile2(25, 22))
    hidden = world.addUnit(0, SoldierUnit, tile2(50, 50))
  for corpse in [outside, edge, blocked, hidden]:
    world.damageEntity(corpse.id, corpse.hp)
  let spotter = world.addUnit(0, SoldierUnit, blocked.tile)
  world.run(CorpseDelayTicks - 1)
  doAssert not world.corpseReadyToRaise(edge)
  world.run(1)
  doAssert world.corpseReadyToRaise(edge)
  doAssert world.visible(0, edge.tile)
  doAssert not world.corpseReadyToRaise(blocked)
  for _ in world.raiseDeadMarkers(1, 0, [caster.id]):
    doAssert false, "Unresearched Raise Dead must not show markers"
  world.unlock(0, RaiseDeadSpell)
  caster.mana = 0
  var markers: seq[tuple[id: int32, bright: bool]]
  for (corpse, bright) in world.raiseDeadMarkers(1, 0, [caster.id]):
    markers.add (corpse.id, bright)
  doAssert markers == @[(outside.id, false), (edge.id, true)]
  for _ in world.raiseDeadMarkers(1, 0, [spotter.id]):
    doAssert false, "Selection without a caster must hide markers"
  world.run(CorpseTicks - CorpseDelayTicks - 1)
  doAssert world.corpseReadyToRaise(edge)
  world.run(1)
  doAssert not world.corpseReadyToRaise(edge)

block basicPolicyCanObserveAndRaiseACorpse:
  let
    world = fixture()
    game = newGame(world.map, 100000)
    caster = world.addUnit(0, ClericUnit, tile2(30, 30)).id
    ready = world.addUnit(1, SoldierUnit, tile2(32, 30))
    hidden = world.addUnit(0, SoldierUnit, tile2(50, 50))
  game.world = world
  world.unlock(0, RaiseDeadSpell)
  for dead in [ready, hidden]:
    world.damageEntity(dead.id, dead.hp)
  world.run(CorpseDelayTicks)
  let
    fresh = world.addUnit(1, PeonUnit, tile2(31, 30))
    machine = world.addUnit(1, CatapultUnit, tile2(30, 31))
  for dead in [fresh, machine]:
    world.damageEntity(dead.id, dead.hp)
  world.rebuildVision()
  let source = &"""
candidate = 0
i = 0
while i < obsCount
  if obsKind(i) = 5 and obsRaisable(i) = 1 then
    candidate = obsId(i)
  end if
  i = i + 1
wend
print candidate = {ready.id}
i = obsIndexOf(candidate)
print obsOwner(i) = 1
print obsSub(i) = {SoldierUnit.ord}
print obsX(i) = 32 and obsY(i) = 30
print obsResource(i) = {CorpseTicks - CorpseDelayTicks}
i = obsIndexOf({fresh.id})
print obsKind(i) = 5 and obsRaisable(i) = 0
print obsIndexOf({hidden.id}) = -1
print obsIndexOf({machine.id}) = -1
print canCast({caster}, {RaiseDeadSpell.ord}, 0, 0)
print castSpell({caster}, {RaiseDeadSpell.ord}, 0, 0) = 0
"""
  game.loadBots([source, ""])
  var results: seq[int32]
  game.brains[0].output = proc(event: PrintEvent) =
    if event.kind == ValuePrint: results.add event.value
  game.runBotDecisions()
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert results.len == 10
  for index, value in results:
    doAssert value != 0, &"BASIC corpse assertion {index} failed"
  world.tick += BotCommandDelayTicks
  game.flushDelayedBotActions()
  doAssert world.count(0, SkeletonUnit) == 0
  world.run(SpellWindupTicks)
  doAssert world.count(0, SkeletonUnit) == 1

block partialSummoningPaysOnlyForAvailableSpace:
  let
    world = fixture()
    caster = world.addUnit(0, MageUnit, tile2(20, 20))
  world.unlock(0, SpidersSpell)
  caster.mana = 255
  for y in 19'i32 .. 21'i32:
    for x in 19'i32 .. 21'i32:
      if (x != 20 or y != 20) and (x != 21 or y != 20):
        world.blocker[world.map.tileIndex(x, y)] = TreeBlocker
  doAssert world.applyCast(0, caster.id, SpidersSpell.ord.int32)
  world.run(SpellWindupTicks)
  doAssert world.count(0, SpiderUnit) == 1 and caster.mana == 195,
    "Unavailable summon positions must not consume mana"

block healingRestoresHealthWithoutInvulnerability:
  let
    world = fixture()
    caster = world.addUnit(0, ClericUnit, tile2(20, 20))
    patient = world.addUnit(0, SoldierUnit, tile2(22, 20))
  world.unlock(0, FleshBindSpell)
  world.rebuildVision()
  caster.mana = 255
  patient.hp = 30
  doAssert world.applyCast(0, caster.id,
    FleshBindSpell.ord.int32, patient.id)
  doAssert patient.hp == 55 and caster.mana == 247
  doAssert patient.healEffectTicks > 0
  world.damageEntity(patient.id, 5, 1, tile2(23, 20))
  doAssert patient.hp == 50
  doAssert world.applyAutoHeal(0, caster.id, false)
  world.run(FleshBindEffectTicks)
  doAssert patient.healEffectTicks == 0

block visionKeepsExplorationAfterSightExpires:
  let
    world = fixture()
    caster = world.addUnit(0, ClericUnit, tile2(20, 20))
  world.unlock(0, DarkVisionSpell)
  world.rebuildVision()
  doAssert not world.explored(0, 45, 45)
  caster.mana = 255
  doAssert world.applyCast(0, caster.id, DarkVisionSpell.ord.int32, 45, 45)
  world.run(SpellWindupTicks - 1)
  doAssert not world.explored(0, 45, 45) and caster.mana == 255
  world.run(1)
  doAssert caster.mana == 205
  doAssert world.visible(0, 45, 45) and world.explored(0, 45, 45)
  world.run(2)
  doAssert not world.visible(0, 45, 45)
  doAssert world.explored(0, 45, 45)

block interruptedCastsSpendNothingAndRequireANewWindup:
  for spell in [DarkVisionSpell, RaiseDeadSpell, SpidersSpell, DaemonSpell,
      PoisonCloudSpell]:
    let
      world = fixture()
      caster = world.addUnit(0, spellCaster(spell), tile2(20, 20))
    world.unlock(0, spell)
    var x, y: int32
    case spell
    of DarkVisionSpell:
      x = 45
      y = 45
    of PoisonCloudSpell:
      x = 24
      y = 20
    of RaiseDeadSpell:
      let victim = world.addUnit(0, SoldierUnit, tile2(22, 20))
      world.damageEntity(victim.id, victim.hp)
      world.run(CorpseDelayTicks)
    else: discard
    world.rebuildVision()
    caster.mana = CasterMaxMana
    doAssert world.applyCast(0, caster.id, spell.ord.int32, x, y)
    world.run(SpellWindupTicks - 1)
    doAssert world.applyCancel(0, caster.id)
    doAssert world.applyCast(0, caster.id, spell.ord.int32, x, y)
    world.run(SpellWindupTicks - 1)
    doAssert world.applyMove(0, caster.id, 17, 20)
    world.run(SpellWindupTicks)
    doAssert caster.mana == CasterMaxMana and caster.castSerial == 0
    doAssert world.spellEffects.len == 0 and world.unitCount(0) == 1
    doAssert not world.explored(0, 45, 45)
    doAssert world.spellCooldownLeft(caster, spell) == 0

block deathBeforeReleasePreventsPoisonCloud:
  let
    world = fixture()
    caster = world.addUnit(0, MageUnit, tile2(20, 20))
  world.unlock(0, PoisonCloudSpell)
  world.rebuildVision()
  doAssert world.applyCast(0, caster.id, PoisonCloudSpell.ord.int32, 24, 20)
  world.run(SpellWindupTicks - 1)
  world.damageEntity(caster.id, caster.hp)
  world.run(1)
  doAssert world.spellEffects.len == 0 and caster.castSerial == 0

block poisonCloudCooldownBelongsToEachWarlock:
  const cloud = PoisonCloudSpell.ord.int32
  let
    world = fixture()
    first = world.addUnit(0, MageUnit, tile2(20, 20))
    second = world.addUnit(0, MageUnit, tile2(20, 21))
    selected = [first.id, second.id]
  world.unlock(0, PoisonCloudSpell)
  world.unlock(0, SpidersSpell)
  world.rebuildVision()
  first.mana = CasterMaxMana
  second.mana = CasterMaxMana
  doAssert not world.applyCast(0, first.id, cloud, 60, 60)
  doAssert world.selectedSpellCaster(0, selected, PoisonCloudSpell) == first.id
  doAssert world.applyCast(0, first.id, cloud, 24, 20)
  for i in 1 .. 4:
    doAssert not world.applyCast(0, first.id, cloud, 24, 20)
  world.run(SpellWindupTicks)
  doAssert world.spellEffects.len == 1 and first.mana == 205
  doAssert world.spellCooldownLeft(first, PoisonCloudSpell) == 4 * TickRate
  doAssert world.canCast(0, first.id, SpidersSpell.ord.int32)
  doAssert world.selectedSpellCaster(0, selected, PoisonCloudSpell) == second.id
  doAssert world.applyCast(0, second.id, cloud, 24, 20)
  doAssert world.applyCancel(0, first.id)
  world.run(PoisonCloudCooldownTicks - 1)
  doAssert world.spellEffects.len == 2
  doAssert world.selectedSpellCaster(0, selected, PoisonCloudSpell) == NoEntity
  doAssert not world.canCast(0, first.id, cloud, 23, 20)
  let before = Game(world: world).stateHash()
  doAssert not world.applyCast(0, first.id, cloud, 23, 20)
  doAssert Game(world: world).stateHash() == before
  world.run(1)
  doAssert world.selectedSpellCaster(0, selected, PoisonCloudSpell) == first.id
  doAssert world.canCast(0, first.id, cloud, 23, 20)
  doAssert not world.canCast(0, second.id, cloud, 23, 20)
  doAssert world.applyCast(0, first.id, cloud, 23, 20)
  world.run(SpellWindupTicks)
  doAssert world.spellEffects.len == 3 and first.castSerial == 2

block cloudDamageAndSnapshotsStayDeterministic:
  let
    world = fixture()
    caster = world.addUnit(0, MageUnit, tile2(20, 20))
    enemy = world.addUnit(1, SoldierUnit, tile2(24, 20))
    friendly = world.addUnit(0, SoldierUnit, tile2(24, 21))
  world.unlock(0, PoisonCloudSpell)
  world.rebuildVision()
  caster.mana = 255
  let before = Game(world: world).stateHash()
  doAssert world.applyCast(0, caster.id, PoisonCloudSpell.ord.int32, 24, 20)
  doAssert Game(world: world).stateHash() != before
  let
    snapshot = world.clone()
    initialHp = enemy.hp
    friendlyHp = friendly.hp
  for state in [world, snapshot]:
    state.run(SpellWindupTicks)
    let warlock = state.units[state.unitIndex(caster.id)]
    doAssert warlock.mana == 205
    warlock.holdPosition = true
  let copy = snapshot.units[snapshot.unitIndex(caster.id)]
  inc copy.poisonCloudReadyTick
  doAssert Game(world: world).stateHash() != Game(world: snapshot).stateHash()
  dec copy.poisonCloudReadyTick
  for tick in 0 ..< PoisonCloudDurationTicks + 1:
    world.run(1)
    snapshot.run(1)
    doAssert Game(world: world).stateHash() == Game(world: snapshot).stateHash()
  doAssert enemy.hp < initialHp
  doAssert friendly.hp < friendlyHp,
    "Poison Cloud also harms friendly units in its area"
  doAssert world.spellEffects.len == 0

block summonedMagicExpiresBeforeHealth:
  for kind in [SummonUnit, SkeletonUnit, SpiderUnit]:
    let
      world = fixture()
      summoned = world.addUnit(0, kind, tile2(20, 20))
      health = summoned.hp
    doAssert summoned.mana == 255
    summoned.mana = 1
    world.run(SummonDecayTicks)
    doAssert summoned.mana == 0 and summoned.hp == health
    world.run(SummonDecayTicks)
    doAssert summoned.hp == health - SummonDecayDamage

block completedTrainingWaitsForSummonFilledUnitCap:
  let
    world = fixture()
    worker = world.addUnit(0, PeonUnit, tile2(20, 20))
    caster = world.addUnit(0, MageUnit, tile2(30, 20))
  discard world.addFixtureBuilding(worker.owner, BarracksBuilding, 24, 24)
  let
    church = world.addFixtureBuilding(worker.owner, ChurchBuilding, 28, 24)
    churchIndex = world.buildingIndex(church)
  world.players[0].foodCap = 100
  doAssert world.applyTrain(0, church, MageUnit.ord.int32)
  world.buildings[churchIndex].trainTicks = SpellWindupTicks + 1
  while world.unitCount(0) < UnitsPerPlayer - 1:
    let index = world.unitCount(0)
    discard world.addUnit(0, SpiderUnit,
      tile2(40 + index mod 12, 40 + index div 12))
  world.unlock(0, DaemonSpell)
  caster.mana = 255
  doAssert world.applyCast(0, caster.id, DaemonSpell.ord.int32)
  world.run(SpellWindupTicks)
  doAssert world.unitCount(0) == UnitsPerPlayer
  let
    summoned = world.units[^1]
    gold = world.players[0].gold
    food = world.players[0].foodUsed
  world.run(1)
  doAssert world.buildings[churchIndex].queueLength == 1
  doAssert world.buildings[churchIndex].trainTicks == 0
  doAssert world.players[0].foodUsed == food
  doAssert world.unitCount(0) == UnitsPerPlayer
  world.damageEntity(summoned.id, summoned.hp)
  world.run(1)
  doAssert world.buildings[churchIndex].queueLength == 0
  doAssert world.unitCount(0) == UnitsPerPlayer
  doAssert world.players[0].gold == gold
  doAssert world.players[0].foodUsed == food + unitOf(0, MageUnit).food

block basicHealingUsesTheSameManaAndCooldownRules:
  let
    world = fixture()
    game = newGame(world.map, 100000)
    caster = world.addUnit(0, ClericUnit, tile2(20, 20))
    patient = world.addUnit(0, SoldierUnit, tile2(22, 20))
  game.world = world
  world.unlock(0, FleshBindSpell)
  world.rebuildVision()
  caster.mana = 255
  patient.hp = 1
  let source = &"""
if worldTick = 0 then
  print spellManaCost({FleshBindSpell.ord}) = 1
  print canCast({caster.id}, {FleshBindSpell.ord}, {patient.id}, 0)
  print castSpell({caster.id}, {FleshBindSpell.ord}, {patient.id}, 0) = 0
elseif worldTick = {BotCommandDelayTicks} then
  print mana({caster.id}) = 247
  print canCast({caster.id}, {FleshBindSpell.ord}, {patient.id}, 0) = 0
end if
"""
  game.loadBots([source, ""])
  var results: seq[int32]
  game.brains[0].output = proc(event: PrintEvent) =
    if event.kind == ValuePrint: results.add event.value
  for step in 0 .. 1:
    world.tick = step.int32 * BotCommandDelayTicks
    game.runBotDecisions()
  doAssert not game.brains[0].failed, game.brains[0].lastError
  doAssert results.len == 5
  for index, value in results:
    doAssert value != 0, &"BASIC Flesh Bind assertion {index} failed"
  doAssert patient.hp == 26

block castingSurvivesNetworkAndReplayCodecs:
  let game = newGame(generateMap(DefaultSeed), TickRate * 10)
  var setup = Setup(mapSeed: DefaultSeed, tickRate: TickRate.uint16,
    gridTiles: game.world.map.side.uint16,
    decisionTicks: DecisionTicks.uint16,
    maximumTicks: game.maximumTicks.uint32, mapHash: game.world.map.hash,
    contentHash: contentHash())
  for player, origin in game.world.map.hallOrigin:
    setup.players.add ReplayPlayerSetup(id: player.int32,
      startX: origin.x.int32, startY: origin.y.int32)
  game.recorder = initReplayRecorder(setup)
  for spell in SpellKind:
    var action = ReplayAction(kind: ActionCast,
      tick: DecisionTicks.uint32, playerId: 0,
      entityId: game.world.units[0].id, first: spell.ord.int32)
    case spell
    of DarkVisionSpell, PoisonCloudSpell:
      action.second = 20
      action.third = 21
    of FleshBindSpell:
      action.second = game.world.units[1].id
    else:
      discard
    let wire = decodeSubmission(encodeSubmission(action))
    doAssert wire.kind == ActionCast and wire.playerId == action.playerId
    doAssert wire.entityId == action.entityId and wire.first == action.first
    doAssert wire.second == action.second and wire.third == action.third
    action.validateAction(setup)
    game.recorder.record(action)
  for tick in 1 .. DecisionTicks:
    game.world.tickWorld(nil)
    game.recorder.recordHash(game.stateHash())
  let decoded = decodeReplay(encodeReplay(game.recorder.data))
  doAssert decoded.actions.len == SpellKind.high.ord + 1
  for index, action in decoded.actions:
    doAssert action.kind == ActionCast and action.first == index.int32

echo "Orc spell mana, research, effects and replay tests passed"
