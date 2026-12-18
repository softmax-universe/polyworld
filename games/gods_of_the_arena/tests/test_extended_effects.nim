import polyworld/[metrics, pathing]
import ../[content, maps, replays, sim]

# Initialize navigation for real targeting and terrain-aware displacement.
let navigation = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)

proc fixture(): World =
  result = World(tick: 1, stats: newCombatStats(2), heroes: @[
    Hero(id: 100, class: VanguardKnight, team: RedTeam, level: 6,
      hp: 2000, maxHp: 2000, mana: 1000, maxMana: 1000,
      abilityLevels: [1'i32, 1, 1, 1]),
    Hero(id: 105, class: DruidWarden, team: BlueTeam, level: 1,
      hp: 2000, maxHp: 2000, mana: 1000, maxMana: 1000)],
    footmen: @[Footman(id: 1000, team: BlueTeam, hp: 2000)])
  for i, h in result.heroes: result.stats.teams[i] = h.team.ord
  for cells in result.teamVisible.mitems:
    cells = newSeq[uint8](mapTiles() * mapTiles())
    for cell in cells.mitems: cell = 255

proc strike(w: World, target = 105'i32) =
  w.towerShots.add TowerShot(sourceId: 100, targetId: target, team: RedTeam,
    damage: 100, started: w.tick - 1)
  w.advanceTowerShots()

proc castSpell(w: World) =
  doAssert w.applyCastTarget(100, 0, 105)
  for i in 1..100:
    inc w.tick
    w.advanceSpells()
    if w.heroes[1].hp < 2000: break

echo "Checking sleep, initial protection, wake-on-damage and blocked commands"
block:
  let w = fixture()
  doAssert w.applyEffect(105, SleepEffect, ticks(5), protectedTicks = ticks(1))
  doAssert not w.applyCastTarget(105, 0, 100)
  doAssert w.heroes[1].lastActionError == ActionStunned
  w.strike()
  doAssert w.heroes[1].hp == 2000 and w.effectTicks(105, SleepEffect) > 0
  w.tick += ticks(1)
  w.strike()
  doAssert w.heroes[1].hp < 2000 and w.effectTicks(105, SleepEffect) == 0

for effect in [CycloneEffect, BanishEffect]:
  let w = fixture()
  w.heroes[1].castPoseUntil = ticks(5)
  doAssert w.applyEffect(105, effect, ticks(2))
  doAssert w.heroes[1].castPoseUntil == 0
  doAssert w.untargetable(105)
  doAssert not w.isAttackTarget(w.heroes[0], 105)
  var target: WorldObject
  doAssert not w.spellTarget(105, target)
  w.strike()
  doAssert w.heroes[1].hp == 2000
  doAssert not w.applyCastTarget(100, 0, 105)
  w.tick += ticks(2)
  w.updateExtendedEffects()
  doAssert not w.untargetable(105) and w.spellTarget(105, target)

echo "Checking physical immunity versus spells and ethereal amplification"
for effect in [PhysicalImmunityEffect, EtherealEffect]:
  let w = fixture()
  doAssert w.applyEffect(105, effect, ticks(10), positive = true)
  w.strike()
  doAssert w.heroes[1].hp == 2000
  w.castSpell()
  doAssert w.heroes[1].hp == 2000 - (if effect == EtherealEffect: 105 else: 75)
block:
  let w = fixture()
  doAssert w.applyEffect(100, DisarmEffect, ticks(5))
  w.heroes[0].attackObjectId = 105
  doAssert not w.applyTargetHit(100, 100)
  w.castSpell() # A disarmed unit can still cast.
  doAssert w.heroes[1].hp == 1925
block:
  let w = fixture()
  doAssert w.applyEffect(105, SpellImmunityEffect, ticks(5), positive = true)
  doAssert not w.applyCastTarget(100, 0, 105)
  doAssert not w.applyEffect(105, SleepEffect, ticks(1))
  doAssert w.applyEffect(105, SleepEffect, ticks(1), bypassImmunity = true)

echo "Checking basic/strong/undispellable and positive/negative removal policies"
block:
  let w = fixture()
  doAssert w.applyEffect(105, SleepEffect, ticks(5), removal = StrongRemovable)
  doAssert w.applyEffect(105, DisarmEffect, ticks(5))
  doAssert w.applyEffect(105, PhysicalImmunityEffect, ticks(5),
    removal = Unremovable, positive = true)
  w.applyControl(105, StunControl, ticks(5))
  w.applyControl(105, SilenceControl, ticks(5))
  doAssert w.dispelEffects(105, BasicDispel, positive = false) == 2
  doAssert w.effectTicks(105, SleepEffect) > 0
  doAssert w.effectTicks(105, DisarmEffect) == 0
  doAssert w.heroes[1].controls[StunControl].ends > w.tick
  doAssert w.heroes[1].controls[SilenceControl].ends == 0
  doAssert w.dispelEffects(105, StrongDispel) == 2
  doAssert w.effectTicks(105, SleepEffect) == 0
  doAssert w.effectTicks(105, PhysicalImmunityEffect) > 0
block:
  let w = fixture()
  doAssert w.applyEffect(105, EtherealEffect, ticks(5), positive = true)
  doAssert w.dispelEffects(105, BasicDispel, positive = false) == 0
  doAssert w.effectTicks(105, EtherealEffect) > 0
  doAssert w.dispelEffects(105, BasicDispel, negative = false) == 1

for id in [105'i32, 1000]:
  let w = fixture()
  doAssert w.applyEffect(id, DisarmEffect, ticks(5))
  doAssert not w.applyEffect(id, DisarmEffect, ticks(1))
  doAssert w.applyEffect(id, DisarmEffect, ticks(6))
  doAssert w.effectTicks(id, DisarmEffect) == ticks(6)
  w.tick += ticks(6)
  w.updateExtendedEffects()
  doAssert w.effectTicks(id, DisarmEffect) == 0

echo "Checking fade, detection, invisibility removal and canceled channels"
block:
  let w = fixture()
  doAssert w.applyEffect(105, InvisibilityEffect, ticks(5), fadeTicks = ticks(1), positive = true)
  doAssert w.revealed(RedTeam, w.heroes[1])
  w.tick += ticks(1)
  doAssert not w.revealed(RedTeam, w.heroes[1])
  w.wards.add Ward(team: RedTeam, detecting: true, expires: ticks(10))
  doAssert w.revealed(RedTeam, w.heroes[1])
block:
  let w = fixture()
  doAssert w.applyEffect(100, InvisibilityEffect, ticks(5), positive = true)
  w.castSpell()
  doAssert w.effectTicks(100, InvisibilityEffect) == 0
block:
  let w = fixture()
  w.heroes[1].portalEnds = ticks(3)
  w.heroes[1].hasQueuedCast = true
  doAssert w.applyEffect(105, SleepEffect, ticks(5))
  doAssert w.heroes[1].portalEnds == 0 and not w.heroes[1].hasQueuedCast

proc openSegment(w: World): tuple[a, b: WorldPoint] =
  for layerIndex, layer in layers:
    if layer.water: continue
    for z in 2 ..< layer.depth - 2:
      for x in 2 ..< layer.width - 2:
        if w.knownWalkable(RedTeam, layerIndex, x, z) and
            w.knownWalkable(RedTeam, layerIndex, x + 1, z):
          return (worldPoint(pathPoint(layerIndex, x, z)),
            worldPoint(pathPoint(layerIndex, x + 1, z)))
  doAssert false

echo "Checking swept forced movement, exact endpoint, interruption and snapshot replay"
block:
  let w = navigation.world
  let h = w.heroes[0]
  let segment = w.openSegment()
  h.place(segment.a)
  w.tick = 1
  h.portalEnds = ticks(5)
  h.castPoseUntil = ticks(5)
  doAssert w.applyForcedMovement(h.id, segment.b, ticks(1))
  doAssert h.portalEnds == 0 and h.castPoseUntil == 0
  let saved = w.clone()
  let before = navigation.stateHash()
  for i in 1..ticks(1):
    inc w.tick
    w.updateExtendedEffects()
  doAssert h.position.x == segment.b.x and h.position.z == segment.b.z
  doAssert h.forcedMotion.ends == 0
  let after = navigation.stateHash()
  doAssert after != before
  w.restore(saved)
  for i in 1..ticks(1):
    inc w.tick
    w.updateExtendedEffects()
  doAssert navigation.stateHash() == after
  doAssert not w.applyForcedMovement(h.id, WorldPoint(x: int32.high), ticks(1))

echo "Checking disabled units cannot move during a real simulation tick"
block:
  let g = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.heroTurnTicks = 100000
  let h = w.heroes[0]
  let p = h.position
  let bodyBefore = h.body.pos
  doAssert w.applyEffect(h.id, SleepEffect, ticks(5))
  doAssert not w.applyWalkTo(h.id, 64, 64)
  g.tickWorld(nil)
  doAssert h.body.pos == bodyBefore
  doAssert abs(h.position.x - p.x) <= 1 and abs(h.position.z - p.z) <= 1

echo "Checking forced movement cannot tunnel through building occupancy"
block:
  let w = navigation.world
  let h = w.heroes[0]
  let segment = w.openSegment()
  h.place(segment.a)
  let layer = layers[h.navLayer]
  let x = (segment.b.x + mapTiles().int32 div 2 * WorldScale) div WorldScale - layer.originX
  let z = (segment.b.z + mapTiles().int32 div 2 * WorldScale) div WorldScale - layer.originZ
  let index = z * layer.width + x
  let saved = w.occupancy[h.navLayer][index]
  w.occupancy[h.navLayer][index] = 1
  doAssert w.applyForcedMovement(h.id, segment.b, ticks(1))
  for i in 1..ticks(1):
    inc w.tick
    w.updateExtendedEffects()
  doAssert h.position.x != segment.b.x or h.position.z != segment.b.z
  doAssert h.forcedMotion.ends == 0
  w.occupancy[h.navLayer][index] = saved

echo "Checking ethereal targets accept magic-category attacks"
block:
  let w = fixture()
  w.heroes[0].combat = CombatProfile(enabled: true, weapon: MagicWeapon, defense: HeroDefense)
  doAssert w.applyEffect(105, EtherealEffect, ticks(5), positive = true)
  w.strike()
  doAssert w.heroes[1].hp < 2000

echo "Checking disarm preserves actual movement orders"
block:
  let g = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  w.heroTurnTicks = 100000
  let h = w.heroes[0]
  let segment = w.openSegment()
  h.place(segment.a)
  let before = h.body.pos
  doAssert w.applyEffect(h.id, DisarmEffect, ticks(5))
  let x = (segment.b.x + mapTiles().int32 div 2 * WorldScale) div WorldScale
  let z = (segment.b.z + mapTiles().int32 div 2 * WorldScale) div WorldScale
  doAssert w.applyWalkTo(h.id, x, z)
  for i in 1..10: g.tickWorld(nil)
  doAssert h.body.pos != before
