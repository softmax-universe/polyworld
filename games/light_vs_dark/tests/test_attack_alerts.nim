## Attack warnings use the victim's audience, bounded locations, and tick time.
import
  trafficfixture,
  ../attackalerts

proc alertWorld(): World =
  ## Builds only the roster and terrain needed by the presentation observer.
  World(
    players: newSeq[Player](4),
    diplomacy: initDiplomacy(4,
      DiplomacySettings(teams: @[0'i32, 0, 1, 2])),
    map: MapData(side: 80),
    winner: -1
  )

proc observeNext(
    state: var AttackAlerts,
    world: World,
    events: openArray[DamageEvent],
    player = 0'i32
) =
  ## Supplies one applied combat tick without unrelated simulation behavior.
  inc world.tick
  world.damageEvents = @events
  state.observeAttackAlerts(world, player)

block audienceAndVictims:
  let world = alertWorld()
  var state: AttackAlerts
  state.observeAttackAlerts(world, 0)
  state.observeNext(world, [
    DamageEvent(owner: 0, audience: 1, tile: tile2(10, 10)),
    DamageEvent(owner: 1, audience: 3, tile: tile2(30, 30)),
    DamageEvent(owner: 2, audience: 4, tile: tile2(50, 50)),
    DamageEvent(owner: 3, audience: 8, tile: tile2(70, 70)),
    DamageEvent(owner: -1, audience: 1, tile: tile2(20, 60)),
    DamageEvent(owner: 0, audience: 1, tile: NoTile)
  ])
  let alerts = state.activeAttackAlerts(world, 0)
  doAssert alerts.len == 2
  doAssert alerts[0].owner == 0 and alerts[0].tile == tile2(10, 10)
  doAssert alerts[1].owner == 1 and alerts[1].tile == tile2(30, 30)
  doAssert alerts[0].tick == world.tick
  state.observeAttackAlerts(world, 0)
  doAssert state.activeAttackAlerts(world, 0).len == 2,
    "Rendering the same tick cannot create additional warnings"
  doAssert state.activeAttackAlerts(world, -1).len == 0
  doAssert state.activeAttackAlerts(world, 1).len == 0
  doAssert state.activeAttackAlerts(world, 64).len == 0
  world.players[1].defeated = true
  world.diplomacy.eliminate(1)
  doAssert state.activeAttackAlerts(world, 0).len == 2,
    "The known location remains after the attacked ally is eliminated"
  state.observeNext(world, [
    DamageEvent(owner: 1, audience: 2, tile: tile2(40, 60))
  ])
  doAssert state.activeAttackAlerts(world, 0).len == 2,
    "An old ally's new attacks are excluded by their captured audience"

block circularCooldown:
  let
    world = alertWorld()
    hit = DamageEvent(owner: 0, audience: 1, tile: tile2(20, 20))
  var state: AttackAlerts
  state.observeAttackAlerts(world, 0)
  state.observeNext(world, [
    hit,
    DamageEvent(owner: 0, audience: 1, tile: tile2(26, 20)),
    DamageEvent(owner: 1, audience: 3, tile: tile2(24, 24)),
    DamageEvent(owner: 1, audience: 3, tile: tile2(25, 25)),
    DamageEvent(owner: 0, audience: 1, tile: tile2(60, 60))
  ])
  doAssert state.activeAttackAlerts(world, 0).len == 3,
    "Nearby hits merge in a circle while separate battles each ping"
  for age in 1 ..< AttackAlertTicks:
    state.observeNext(world, [hit])
    doAssert state.activeAttackAlerts(world, 0).len == 3
    doAssert state.activeAttackAlerts(world, 0)[0].tick == 1,
      "Repeated hits do not prolong the same pulse"
  for age in AttackAlertTicks ..< AttackAlertCooldownTicks:
    state.observeNext(world, [hit])
    doAssert state.activeAttackAlerts(world, 0).len == 0,
      "The battle cools down briefly after its warning fades"
  state.observeNext(world, [hit])
  doAssert state.activeAttackAlerts(world, 0).len == 1
  doAssert state.activeAttackAlerts(world, 0)[0].tick == world.tick,
    "Continued combat produces a new warning after its cooldown"

block perspectiveAndTimeline:
  let
    world = alertWorld()
    hit = DamageEvent(owner: 0, audience: 1, tile: tile2(20, 20))
  var state: AttackAlerts
  world.damageEvents = @[hit]
  state.observeAttackAlerts(world, 0)
  doAssert state.activeAttackAlerts(world, 0).len == 0,
    "A newly attached observer starts with a silent baseline"
  state.observeNext(world, [hit])
  doAssert state.activeAttackAlerts(world, 0).len == 1
  state.observeAttackAlerts(world, 0, enabled = false)
  state.observeAttackAlerts(world, 0)
  doAssert state.activeAttackAlerts(world, 0).len == 0,
    "Disabling on the same tick clears rather than replaying old events"
  state.observeNext(world, [hit])
  doAssert state.activeAttackAlerts(world, 0).len == 1
  world.tick += 10
  state.observeAttackAlerts(world, 0)
  doAssert state.activeAttackAlerts(world, 0).len == 0
  state.observeNext(world, [hit])
  world.tick = 0
  state.observeAttackAlerts(world, 0)
  doAssert state.activeAttackAlerts(world, 0).len == 0
  state.observeNext(world, [hit])
  state.observeAttackAlerts(world, -1)
  state.observeAttackAlerts(world, 0)
  doAssert state.activeAttackAlerts(world, 0).len == 0
  state.observeNext(world, [hit])
  doAssert state.activeAttackAlerts(world, 0).len == 1
  let replacement = alertWorld()
  replacement.tick = world.tick + 1
  replacement.damageEvents = @[hit]
  state.observeAttackAlerts(replacement, 0)
  doAssert state.activeAttackAlerts(replacement, 0).len == 0
  state.observeNext(replacement, [hit])
  state.resetAttackAlerts()
  doAssert state.activeAttackAlerts(replacement, 0).len == 0
  state.observeAttackAlerts(nil, 0)
  doAssert state.activeAttackAlerts(nil, 0).len == 0

block boundedBattles:
  let world = alertWorld()
  var
    state: AttackAlerts
    hits: seq[DamageEvent]
  for y in countup(4, 76, 8):
    for x in countup(4, 76, 8):
      hits.add DamageEvent(owner: 0, audience: 1,
        tile: tile2(x.int32, y.int32))
  state.observeAttackAlerts(world, 0)
  state.observeNext(world, hits)
  doAssert state.activeAttackAlerts(world, 0).len == MaxAttackAlerts
  for _ in 0 ..< AttackAlertCooldownTicks:
    state.observeNext(world, [])
  doAssert state.activeAttackAlerts(world, 0).len == 0
  state.observeNext(world, hits)
  doAssert state.activeAttackAlerts(world, 0).len == MaxAttackAlerts,
    "Expired cooldown entries leave room for future battles"

block highestAudienceBit:
  let world = alertWorld()
  world.players.setLen(64)
  var state: AttackAlerts
  state.observeAttackAlerts(world, 63)
  state.observeNext(world, [
    DamageEvent(owner: 63, audience: 1'u64 shl 63, tile: tile2(10, 10)),
    DamageEvent(owner: 0, audience: 1, tile: tile2(30, 30))
  ], 63)
  doAssert state.activeAttackAlerts(world, 63).len == 1
  state.observeAttackAlerts(world, 64)
  doAssert state.activeAttackAlerts(world, 64).len == 0
  state.observeAttackAlerts(world, -1)
  doAssert state.activeAttackAlerts(world, -1).len == 0

block actualCombatTicks:
  let
    world = trafficFixture(0, "open").world
    victim = world.spawnUnit(0, SoldierUnit, tile2(39, 40))
    attacker = world.spawnUnit(1, SoldierUnit, tile2(40, 40))
  world.units[world.unitIndex(victim)].hp = 1
  world.units[world.unitIndex(victim)].holdFire = true
  world.rebuildVision()
  doAssert world.applyAttack(1, attacker, victim)
  var
    state: AttackAlerts
    warned = false
  state.observeAttackAlerts(world, 0)
  for _ in 0 ..< TickRate * 10:
    world.tickWorld(nil)
    let hashBefore = Game(world: world).stateHash()
    state.observeAttackAlerts(world, 0)
    let alerts = state.activeAttackAlerts(world, 0)
    doAssert Game(world: world).stateHash() == hashBefore
    if alerts.len > 0:
      doAssert alerts.len == 1 and alerts[0].owner == 0
      doAssert world.units[world.unitIndex(victim)].hp == 0
      warned = true
      break
  doAssert warned, "A real melee kill produces a minimap warning"

block lethalFriendlyFireAndHash:
  let
    world = trafficFixture(0, "open").world
    id = world.spawnUnit(1, SoldierUnit, tile2(40, 40))
  world.diplomacy = initDiplomacy(2,
    DiplomacySettings(teams: @[0'i32, 0]))
  var state: AttackAlerts
  state.observeAttackAlerts(world, 0)
  inc world.tick
  world.damageEntity(id, 10000, 0, friendlyFire = true)
  world.players[1].defeated = true
  world.diplomacy.eliminate(1)
  let hashBefore = Game(world: world).stateHash()
  state.observeAttackAlerts(world, 0)
  let alerts = state.activeAttackAlerts(world, 0)
  doAssert alerts.len == 1 and alerts[0].owner == 1
  doAssert alerts[0].tile == tile2(40, 40),
    "Lethal splash warns at the victim, including its final combat tick"
  doAssert Game(world: world).stateHash() == hashBefore,
    "Observing and drawing warnings never changes authoritative game state"

echo "PASS attack alert audiences, cooldowns, resets, bounds, and combat"
