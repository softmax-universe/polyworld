## Normal P21/P31, AIsp/AIrr/AIsl/AIv1 and IYO rune lifecycle.
import polyworld/metrics
import ../[content, maps, replays, sim]

# Navigation is needed by generated rune placement and spell commands.
let navigation = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)

proc fixture(): World =
  result = World(tick: 10, nextFootmanId: 1000, stats: newCombatStats(2), heroes: @[
    Hero(id: 100, class: VanguardKnight, team: RedTeam, level: 6,
      hp: 100, maxHp: 10000, mana: 0, maxMana: 10000,
      abilityLevels: [1'i32, 1, 1, 1]),
    Hero(id: 105, class: DruidWarden, team: BlueTeam, level: 1,
      hp: 10000, maxHp: 10000, mana: 0, maxMana: 10000)])
  for i, h in result.heroes: result.stats.teams[i] = h.team.ord
  for cells in result.teamVisible.mitems:
    cells = newSeq[uint8](mapTiles()*mapTiles())
    for cell in cells.mitems: cell = 255

proc advance(w: World, count: int32) =
  for i in 1..count:
    inc w.tick
    w.updateRiver()

echo "Checking authored durations and independent overlapping buff clocks"
doAssert Haste.runeDurationTicks == ticks(30)
doAssert DoublePower.runeDurationTicks == ticks(45)
doAssert Renewal.runeDurationTicks == ticks(30)
doAssert Concealment.runeDurationTicks == ticks(45)
doAssert Echoes.runeDurationTicks == ticks(75)
block:
  let w = fixture()
  let h = w.heroes[0]
  let base = h.heroAttackDamage
  w.releaseRune(h, Haste)
  w.releaseRune(h, DoublePower)
  w.releaseRune(h, Concealment)
  doAssert h.hasRuneBuff(Haste) and h.hasRuneBuff(DoublePower) and h.hasRuneBuff(Concealment)
  doAssert h.heroAttackDamage == base*2
  doAssert h.heroMoveSpeed == referenceStep(522)
  w.advance(ticks(30))
  doAssert not h.hasRuneBuff(Haste)
  doAssert h.hasRuneBuff(DoublePower) and h.hasRuneBuff(Concealment)
  doAssert h.river.buffTicks[DoublePower] == ticks(15)
  w.releaseRune(h, Haste)
  doAssert h.river.buffTicks[DoublePower] == ticks(15)
  w.advance(ticks(15))
  doAssert not h.hasRuneBuff(DoublePower) and not h.hasRuneBuff(Concealment)
  doAssert h.hasRuneBuff(Haste) and h.heroAttackDamage == base

block:
  let w = fixture()
  let h = w.heroes[0]
  w.releaseRune(h, DoublePower)
  w.advance(100)
  w.releaseRune(h, DoublePower)
  doAssert h.river.buffTicks[DoublePower] == ticks(45)

echo "Checking exactly 3000 life and 2000 mana, including the final tick"
block:
  let w = fixture()
  let h = w.heroes[0]
  w.releaseRune(h, Renewal)
  w.advance(ticks(30)-1)
  doAssert h.hp == 3097 and h.mana == 1998
  doAssert h.hasRuneBuff(Renewal)
  w.advance(1)
  doAssert h.hp == 3100 and h.mana == 2000
  doAssert not h.hasRuneBuff(Renewal)
  when defined(replayEvents):
    var health, mana = 0'i64
    for e in w.events:
      if e.target.id == 100 and e.cause == Regeneration:
        if e.kind == Healing: health += e.amount
        if e.kind == ManaChanged: mana += e.amount
    doAssert health == 3000 and mana == 2000

echo "Checking the 100ms full-resource poll and partial-resource recovery"
block:
  let w = fixture()
  let h = w.heroes[0]
  h.hp = h.maxHp
  h.mana = h.maxMana
  w.releaseRune(h, Renewal)
  w.releaseRune(h, DoublePower)
  w.advance(3)
  doAssert h.hasRuneBuff(Renewal)
  w.advance(1)
  doAssert not h.hasRuneBuff(Renewal) and h.hasRuneBuff(DoublePower)
block:
  let w = fixture()
  let h = w.heroes[0]
  h.hp = h.maxHp
  h.mana = h.maxMana-20
  w.releaseRune(h, Renewal)
  w.advance(4)
  doAssert h.hasRuneBuff(Renewal) and h.mana == h.maxMana-12
  w.advance(6)
  doAssert h.mana == h.maxMana and not h.hasRuneBuff(Renewal)

echo "Checking damage and casting remove only the relevant rune buff"
block:
  let w = fixture()
  let h = w.heroes[1]
  for rune in [Renewal, DoublePower, Haste]: w.releaseRune(h, rune)
  var point = h.position
  point.y += WorldScale
  w.towerShots.add TowerShot(sourceId: 100, targetId: 105, damage: 100,
    position: point, started: w.tick-1)
  w.advanceTowerShots()
  doAssert not h.hasRuneBuff(Renewal)
  doAssert h.hasRuneBuff(DoublePower) and h.hasRuneBuff(Haste)
block:
  let w = fixture()
  let h = w.heroes[0]
  h.mana = 1000
  for rune in [Concealment, DoublePower, Haste]: w.releaseRune(h, rune)
  doAssert w.applyCastTarget(h.id, 0, 105)
  doAssert not h.hasRuneBuff(Concealment)
  doAssert h.hasRuneBuff(DoublePower) and h.hasRuneBuff(Haste)

echo "Checking pickups and stored releases coexist with existing buffs"
block:
  let w = fixture()
  let h = w.heroes[0]
  w.runePoint = h.position
  w.rune = DoublePower
  w.updateRiver()
  doAssert w.rune == NoRune and h.hasRuneBuff(DoublePower)
  h.inventory[0] = RiverFlask
  h.itemCounts[0] = 1
  w.rune = Renewal
  inc w.tick
  w.updateRiver()
  doAssert h.river.stored == Renewal and h.hasRuneBuff(DoublePower)
  doAssert w.applyUseItem(h.id, 0)
  doAssert h.river.stored == NoRune and h.hasRuneBuff(Renewal)
  doAssert h.hasRuneBuff(DoublePower)
block:
  let w = fixture()
  let h = w.heroes[0]
  w.releaseRune(h, Haste)
  h.river.stored = DoublePower
  h.river.storageTicks = 1
  w.advance(1)
  doAssert h.river.stored == NoRune and h.hasRuneBuff(Haste) and h.hasRuneBuff(DoublePower)

echo "Checking two 35%-damage echoes retain existing buffs"
block:
  let w = fixture()
  let h = w.heroes[0]
  w.releaseRune(h, Haste)
  let damage = h.heroAttackDamage
  w.releaseRune(h, Echoes)
  doAssert h.hasRuneBuff(Haste) and w.footmen.len == 2
  for echo in w.footmen:
    doAssert echo.echoDamage == max(1'i32, damage*35 div 100)
    doAssert echo.echoEnds == w.tick+ticks(75)

echo "Checking opening spawn, two-minute checks and non-repeating actual spawns"
block:
  let w = navigation.world
  for h in w.heroes:
    h.hp = 0
    h.state = Dying
  w.tick = 0
  w.updateRiver()
  doAssert w.rune == NoRune and w.lastRuneSpawned == NoRune
  w.tick = 1
  w.updateRiver()
  doAssert w.rune != NoRune and w.rune == w.lastRuneSpawned
  let opening = w.rune
  w.tick = ticks(120)
  w.updateRiver()
  doAssert w.rune == opening and w.lastRuneSpawned == opening # Uncollected rune persists.
  var seen: set[Rune]
  seen.incl opening
  for period in 2..40:
    let previous = w.lastRuneSpawned
    w.rune = NoRune
    w.tick = ticks(120*period)
    w.updateRiver()
    doAssert w.rune != NoRune and w.rune != previous
    seen.incl w.rune
  doAssert seen == {Haste, DoublePower, Renewal, Concealment, Echoes}
  w.rune = NoRune
  w.drafting = true
  w.preparationTicks = PreparationTicks
  w.draftTicks = ticks(90)
  w.tick = w.preparationTicks+w.draftTicks+1
  w.updateRiver()
  doAssert w.rune != NoRune # Drafted matches also get an opening rune.

block:
  let w = fixture()
  let g = Game(world: w)
  w.releaseRune(w.heroes[0], Haste)
  let saved = w.clone()
  let before = g.stateHash()
  w.lastRuneSpawned = Haste
  doAssert before != g.stateHash()
  w.restore(saved)
  doAssert before == g.stateHash()
  w.releaseRune(w.heroes[0], DoublePower)
  w.advance(10)
  let after = g.stateHash()
  w.restore(saved)
  w.releaseRune(w.heroes[0], DoublePower)
  w.advance(10)
  doAssert g.stateHash() == after

echo "Checking preparation suppresses spawns and death clears every active buff"
block:
  let w = navigation.world
  w.rune = NoRune
  let previous = w.lastRuneSpawned
  w.preparationTicks = PreparationTicks-1
  w.tick = w.preparationTicks+w.draftTicks+1
  w.updateRiver()
  doAssert w.rune == NoRune and w.lastRuneSpawned == previous
block:
  let g = newGame(generateMap(54), 100000, 10, false, ReplayData(), drafting = false)
  let w = g.world
  let h = w.heroes[0]
  for rune in [Haste, DoublePower, Renewal, Concealment]: w.releaseRune(h, rune)
  h.river.stored = DoublePower
  h.river.storageTicks = 100
  h.hp = 0
  w.heroTurnTicks = 100000
  g.tickWorld(nil)
  doAssert not h.hasRuneBuffs()
  doAssert h.river.stored == DoublePower and h.river.storageTicks == 100
