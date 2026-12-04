## Combat damage emits presentation events without changing replay hashes.
import trafficfixture

block unitHits:
  let
    world = trafficFixture(0, "open").world
    target = world.spawnUnit(0, SoldierUnit, tile2(40, 40))
    unit = world.units[world.unitIndex(target)]
  world.damageEntity(target, 1, 1)
  doAssert world.damageEvents.len == 1
  doAssert world.damageEvents[0].owner == 0
  doAssert world.damageEvents[0].attacker == 1
  doAssert world.damageEvents[0].tile == tile2(40, 40)
  doAssert world.damageEvents[0].audience == 1'u64
  let hash = Game(world: world).stateHash()
  world.damageEvents.setLen(0)
  doAssert Game(world: world).stateHash() == hash,
    "Presentation events must not participate in replay hashes"
  world.damageEntity(target, unit.hp, 1)
  doAssert unit.state == UnitDying
  doAssert world.damageEvents.len == 1,
    "Lethal damage must retain the victim location"
  world.damageEntity(target, 1, 1)
  doAssert world.damageEvents.len == 1,
    "Dead units must not generate repeated attack alerts"
  world.tickWorld(nil)
  doAssert world.damageEvents.len == 0,
    "Damage events last for exactly one simulation tick"

block ignoredDamage:
  let
    world = trafficFixture(0, "open").world
    target = world.spawnUnit(0, SoldierUnit, tile2(40, 40))
    unit = world.units[world.unitIndex(target)]
  world.damageEntity(target, 0, 1)
  world.damageEntity(target, -1, 1)
  world.damageEntity(target, 1)
  world.damageEntity(target, 1, 0)
  unit.unholyArmorTicks = 10
  world.damageEntity(target, 1, 1)
  unit.unholyArmorTicks = 0
  unit.state = UnitInMine
  world.damageEntity(target, 1, 1)
  world.damageEntity(FirstMineId, 1, 1, friendlyFire = true)
  doAssert world.damageEvents.len == 0,
    "Healing, noncombat loss, blocked hits and neutral mines never alert"
  unit.state = UnitIdle
  world.damageEntity(target, 1, 0, friendlyFire = true)
  doAssert world.damageEvents.len == 1,
    "Accepted friendly splash damage still warns the victim"

block buildingHits:
  let world = trafficFixture(0, "open").world
  var target = NoEntity
  for structure in world.buildings:
    if structure.owner == 0 and structure.kind == TownHallBuilding:
      target = structure.id
      break
  let structure = world.buildings[world.buildingIndex(target)]
  world.damageEntity(target, structure.hp, 1)
  doAssert world.buildings[world.buildingIndex(target)].state == BuildingDying
  doAssert world.damageEvents.len == 1
  let event = world.damageEvents[0]
  doAssert event.owner == 0 and event.attacker == 1
  doAssert event.tile == tile2(
    structure.origin.x.int32 + (structure.footprint.width - 1) div 2,
    structure.origin.y.int32 + (structure.footprint.depth - 1) div 2
  ), "Building alerts point inside the victim footprint"

block audienceAtImpact:
  for relation in RelationState:
    let
      world = trafficFixture(0, "open").world
      target = world.spawnUnit(0, SoldierUnit, tile2(40, 40))
    world.diplomacy = initDiplomacy(2,
      DiplomacySettings(enabled: true, neutralStart: true))
    world.diplomacy.pairs[0].state = relation
    world.damageEntity(target, 1, 1, friendlyFire = true)
    let expected =
      if relation in {Allied, AllianceEnding}: 3'u64
      else: 1'u64
    doAssert world.damageEvents.len == 1
    doAssert world.damageEvents[0].audience == expected,
      "Only current vision-sharing allies receive attack events"
    world.diplomacy.eliminate(0)
    doAssert world.damageEvents[0].audience == expected,
      "Later elimination must not hide the final allied hit"

block poisonDamage:
  let
    world = trafficFixture(0, "open").world
    target = world.spawnUnit(0, SoldierUnit, tile2(40, 40))
  world.spellEffects.add SpellEffect(
    kind: PoisonCloudSpell,
    owner: 1,
    expiresTick: TickRate * 10,
    nextTick: 1,
    origin: tile2(40, 40)
  )
  world.tickWorld(nil)
  doAssert world.units[world.unitIndex(target)].hp < UnitTable[0][SoldierUnit].hp
  doAssert world.damageEvents.len == 1,
    "Early spell damage survives later projectile processing"

block noncombatDeaths:
  let
    world = trafficFixture(0, "open").world
    summonedId = world.spawnUnit(0, SkeletonUnit, tile2(40, 40))
    summoned = world.units[world.unitIndex(summonedId)]
    workerId = world.spawnUnit(0, PeonUnit, tile2(30, 30))
  summoned.mana = 0
  summoned.hp = 1
  summoned.manaRegenTicks = SummonDecayTicks - 1
  world.tickWorld(nil)
  doAssert summoned.state == UnitDying
  doAssert world.damageEvents.len == 0,
    "Natural summon expiry must not masquerade as an attack"
  world.players[0].gold = 10000
  world.players[0].wood = 10000
  doAssert world.applyBuild(0, workerId, FarmBuilding.ord.int32, 30, 30)
  doAssert world.applyCancel(0, world.buildings[^1].id)
  doAssert world.damageEvents.len == 0,
    "Canceling a construction site does not trigger an attack alert"
  doAssert world.applySurrender(0)
  doAssert world.damageEvents.len == 0,
    "Surrender does not produce attack alerts for removed forces"

echo "Damage event tests passed."
