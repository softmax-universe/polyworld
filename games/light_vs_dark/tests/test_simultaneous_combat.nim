## Live orders and impacts share one tick of combat and one death per target.
import polyworld/[metrics, rngs], trafficfixture, constructionfixture

proc arena(): World =
  result = trafficFixture(0, "open", withMine = false).world
  result.rng = initRng(1) # The first two attacks both clear the miss roll.
  for player in result.players.mitems: player.foodUsed = 0

proc fighter(w: World, owner: int32, kind: UnitKind, tile: Tile2): Unit =
  let id = w.spawnUnit(owner, kind, tile)
  result = w.units[w.unitIndex(id)]
  result.selfPreservation = false
  w.players[owner].foodUsed += unitOf(owner, kind).food

proc duel(w: World, left, right: Unit) =
  # Both bodies are within sword reach and remain in their own tiles.
  left.body.pos.x = 40.75'fx
  right.body.pos.x = 41.25'fx
  left.hp = 1
  right.hp = 1
  w.rebuildVision()
  doAssert w.applyAttack(left.owner, left.id, right.id)
  doAssert w.applyAttack(right.owner, right.id, left.id)

block simultaneousLethalSwings:
  for leftOwner in 0'i32 .. 1:
    for reversed in [false, true]:
      let w = arena()
      var left, right: Unit
      if reversed:
        right = w.fighter(1 - leftOwner, SoldierUnit, tile2(41, 40))
        left = w.fighter(leftOwner, SoldierUnit, tile2(40, 40))
      else:
        left = w.fighter(leftOwner, SoldierUnit, tile2(40, 40))
        right = w.fighter(1 - leftOwner, SoldierUnit, tile2(41, 40))
      w.duel(left, right)
      for tick in 0 ..< attackWindupTicks(SoldierUnit):
        w.tickWorld(nil)
        doAssert w.damageEvents.len == 0 and left.hp == 1 and right.hp == 1
      let copy = w.clone()
      w.tickWorld(nil)
      copy.tickWorld(nil)
      doAssert Game(world: w).stateHash() == Game(world: copy).stateHash()
      doAssert w.damageEvents.len == 2
      for unit in [left, right]:
        doAssert unit.state == UnitDying and unit.hp == 0
        doAssert unit.deathTicks == CorpseTicks
        doAssert w.occupancy[w.map.tileIndex(unit.tile)] == NoEntity
        doAssert w.players[unit.owner].foodUsed == 0
        doAssert w.players[unit.owner].unitsLost == 1
        doAssert w.stats.values[unit.owner][KillsMetric] == 1
      w.tickWorld(nil)
      doAssert w.damageEvents.len == 0
      doAssert left.deathTicks == CorpseTicks - 1 and right.deathTicks == CorpseTicks - 1

block dyingArcherReleasesItsArrow:
  let
    w = arena()
    soldier = w.fighter(0, SoldierUnit, tile2(40, 40))
    archer = w.fighter(1, ArcherUnit, tile2(41, 40))
  w.duel(soldier, archer)
  # Stagger the starts so the sword and arrow both release on the lethal tick.
  let windup = max(attackWindupTicks(ArcherUnit), attackWindupTicks(SoldierUnit))
  for unit in [soldier, archer]:
    unit.cooldown = 1 + windup - attackWindupTicks(unit.kind)
  for tick in 0 ..< windup:
    w.tickWorld(nil)
    doAssert w.projectiles.len == 0 and archer.hp == 1
  w.tickWorld(nil)
  doAssert archer.state == UnitDying and soldier.hp == 1
  doAssert w.projectiles.len == 1 and w.projectiles[0].sourceId == archer.id
  let impact = w.projectiles[0].impactTick
  for tick in w.tick + 1 .. impact: w.tickWorld(nil)
  doAssert soldier.state == UnitDying
  doAssert w.stats.values[0][KillsMetric] == 1
  doAssert w.stats.values[1][KillsMetric] == 1

block poisonDoesNotCancelAnAttack:
  let
    w = arena()
    worker = w.fighter(0, PeonUnit, tile2(40, 40))
    victim = w.fighter(1, PeonUnit, tile2(41, 40))
    health = victim.hp
  worker.hp = PoisonCloudDamage
  w.rebuildVision()
  doAssert w.applyAttack(0, worker.id, victim.id)
  let impact = 1 + attackWindupTicks(PeonUnit)
  w.spellEffects.add SpellEffect(kind: PoisonCloudSpell, owner: 1,
    expiresTick: TickRate, nextTick: impact, origin: worker.tile)
  for tick in 1 ..< impact:
    w.tickWorld(nil)
    doAssert victim.hp == health
  w.tickWorld(nil)
  doAssert worker.state == UnitDying
  doAssert victim.hp == health - PoisonCloudDamage -
    attackDamageTenths(w.unitStats(0, PeonUnit), 0) div CombatStatScale
  doAssert w.stats.values[1][KillsMetric] == 1

block destroyedTowerFiresOnItsScheduledTick:
  var shots = 0
  for start in 0'i32 ..< TowerStagger:
    let
      w = arena()
      tower = w.addFixtureBuilding(1, TowerBuilding, 40, 40, GuardTowerUpgrade)
      index = w.buildingIndex(tower)
      worker = w.fighter(0, PeonUnit, tile2(39, 40))
    w.tick = start
    w.buildings[index].hp = 1
    # The tower becomes ready just as the worker finishes the swing.
    w.buildings[index].cooldown = 1 + attackWindupTicks(PeonUnit)
    worker.hp = 1
    w.rebuildVision()
    doAssert w.applyAttack(0, worker.id, tower)
    for tick in 0 ..< attackWindupTicks(PeonUnit):
      w.tickWorld(nil)
      doAssert w.projectiles.len == 0 and w.buildings[index].hp == 1
    w.tickWorld(nil)
    doAssert w.buildings[index].state == BuildingDying
    doAssert w.stats.values[0][StructuresMetric] == 1
    if w.projectiles.len > 0:
      inc shots
      doAssert w.projectiles.len == 1 and w.projectiles[0].sourceId == tower
      let impact = w.projectiles[0].impactTick
      for tick in w.tick + 1 .. impact: w.tickWorld(nil)
      doAssert worker.state == UnitDying
      doAssert w.stats.values[1][KillsMetric] == 1
  doAssert shots == 1

block simultaneousOverkillCreditsOneContributor:
  for reversed in [false, true]:
    let
      w = newWorld(openTrafficMap(3), TickRate * 30)
      victim = w.fighter(2, PeonUnit, tile2(40, 40))
      contributors = if reversed: [1'i32, 0, 0] else: [0'i32, 0, 1]
    victim.hp = 1
    for attacker in contributors:
      w.spellEffects.add SpellEffect(kind: PoisonCloudSpell, owner: attacker,
        expiresTick: TickRate, nextTick: 1, origin: victim.tile)
    w.tickWorld(nil)
    doAssert victim.state == UnitDying and w.players[2].unitsLost == 1
    doAssert w.damageEvents.len == contributors.len
    doAssert w.stats.values[0][KillsMetric] == 1
    doAssert w.stats.values[1][KillsMetric] == 0

block fatalImpactBeatsMineAdmission:
  # An incoming hit must settle before anyone can reserve the last load.
  for reversed in [false, true]:
    let
      w = trafficFixture(0, "open").world
      mine = w.buildingIndex(FirstMineId)
    w.buildings[mine].goldLeft = GoldPerTrip
    var miners: array[2, Unit]
    for i in 0'i32 .. 1:
      let side = if reversed: 1 - i else: i
      miners[side] = w.fighter(side, PeonUnit, tile2(56 + 4 * side, 40))
      doAssert w.applyHarvest(side, miners[side].id, FirstMineId, 0)
    let tower = w.addFixtureBuilding(1, TowerBuilding, 52, 40, GuardTowerUpgrade)
    w.buildings[w.buildingIndex(tower)].cooldown = TickRate
    miners[0].hp = 1
    w.projectiles.add Projectile(kind: TowerArrow, owner: 1, sourceId: tower,
      targetId: miners[0].id, origin: fixedVec2(53'fx, 41'fx), impactTick: 1)
    w.tickWorld(nil)
    doAssert miners[0].state == UnitDying and miners[0].carryGold == 0
    doAssert miners[1].state == UnitInMine and miners[1].carryGold == GoldPerTrip
    doAssert w.buildings[mine].minersInside == 1 and w.buildings[mine].goldLeft == 0

proc cannonSalvo(reversed: bool): array[6, int32] =
  let w = arena()
  var victims: array[6, Unit]
  for i in 0'i32 .. 1:
    let
      group = if reversed: 1 - i else: i
      x = 25 + 20 * group
      tower = w.addFixtureBuilding(0, TowerBuilding, x, 28, CannonTowerUpgrade)
    w.buildings[w.buildingIndex(tower)].cooldown = TickRate
    for j in 0'i32 .. 2:
      let side = if reversed: 2 - j else: j
      victims[3 * group + side] = w.fighter(1, KnightUnit, tile2(x + side, 36))
    w.projectiles.add Projectile(kind: CannonShell, owner: 0, sourceId: tower,
      targetId: victims[3 * group + 1].id, impactTick: 1,
      origin: fixedVec2(fixed(x + 1), 29'fx))
  w.tickWorld(nil)
  for i, victim in victims:
    doAssert victim.hp < unitOf(1, KnightUnit).hp
    result[i] = victim.hp

doAssert cannonSalvo(false) == cannonSalvo(true)

echo "Simultaneous combat, impacts and casualty accounting passed"
