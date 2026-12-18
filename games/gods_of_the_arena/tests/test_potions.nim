import
  std/[os, tempfiles],
  bassy,
  polyworld/[cli, pathing, tapes],
  ../[bots, content, controls, maps, replays, sim]

proc quietGame(team = RedTeam, size = defaultConfig().mapSize): Game =
  ## Creates a real map with one living hero and no nearby combat.
  var preset = defaultConfig()
  preset.mapSize = size
  result = newGame(
    generateMap(54, preset),
    100_000,
    10,
    false,
    ReplayData(),
    drafting = false
  )
  result.world.spawnTimerTicks = 100_000
  result.world.heroTurnTicks = 100_000
  for hero in result.world.heroes:
    hero.state = Dying
    hero.deathTicks = -100_000
    hero.hp = 0
  for building in result.world.buildings.mitems:
    building.hp = 0
  let hero = result.world.heroes[team.ord * 5]
  hero.state = Marching
  hero.hp = hero.maxHp
  hero.gold = 10_000
  result.tickWorld(nil)

proc step(game: Game, ticks: int) =
  ## Advances the normal tick pipeline with no bot decisions.
  for i in 0 ..< ticks:
    game.tickWorld(nil)

proc enter(hero: Hero, area: BaseArea) =
  ## Places a test hero on an open tile of the requested generated region.
  for z in 0 ..< mapTiles():
    for x in 0 ..< mapTiles():
      if baseArea(x, z) == area and isWalkable(GroundLayer, x, z):
        hero.place(WorldPoint(
          x: (x - mapTiles() div 2).int32 * WorldScale + WorldScale div 2,
          z: (z - mapTiles() div 2).int32 * WorldScale + WorldScale div 2
        ))
        hero.navLayer = GroundLayer
        return
  doAssert false, "No open floor in " & $area

echo "Testing purchases and spawn recovery use the exact own base floors"
for size in [defaultConfig().mapSize]:
  for team in Team:
    let
      game = quietGame(team, size)
      world = game.world
      hero = world.heroes[team.ord * 5]
      keep = if team == RedTeam: RedKeep else: BlueKeep
      spawn = if team == RedTeam: RedSpawn else: BlueSpawn
      enemySpawn = if team == RedTeam: BlueSpawn else: RedSpawn
    doAssert hero.inOwnSpawn and hero.canShop
    doAssert world.applyBuyItem(hero.id, DewBalm.ord.int32)
    doAssert world.applyBuyItem(hero.id, DewBalm.ord.int32)
    doAssert hero.itemCounts[0] == 2
    doAssert hero.gold == 10_000 - 2 * DewBalm.itemSpec.cost
    for area in [OutsideBase, enemySpawn]:
      hero.enter(area)
      let gold = hero.gold
      doAssert not hero.inOwnSpawn and not hero.canShop
      doAssert not world.applyBuyItem(hero.id, DewBalm.ord.int32)
      doAssert hero.lastActionError == ActionOutsideKeep
      doAssert hero.gold == gold and hero.itemCounts[0] == 2
      hero.hp = 1
      hero.mana = 0
      game.step(ticks(1))
      doAssert hero.hp in 1..2 and hero.mana in 0..1
    hero.enter(keep)
    doAssert hero.canShop and not hero.inOwnSpawn
    doAssert world.applyBuyItem(hero.id, MistPhial.ord.int32)
    hero.hp = 1
    game.step(ticks(1))
    doAssert hero.hp in 1..2
    hero.enter(spawn)
    hero.hp = 1
    hero.mana = 0
    game.step(ticks(1))
    doAssert abs(hero.hp - (1 + hero.maxHp * ticks(1) div ticks(SpawnRecoverySeconds))) <= 2
    doAssert hero.mana >= hero.maxMana div SpawnRecoverySeconds
    game.step(ticks(4))
    doAssert hero.hp == hero.maxHp and hero.mana == hero.maxMana
    hero.hp = 0
    doAssert not hero.canShop and not hero.inOwnSpawn
    game.step(1)
    doAssert hero.hp == 0 and hero.state == Dying

echo "Testing potion stacks and both recovery durations"
for item in [DewBalm, MistPhial]:
  let
    game = quietGame()
    world = game.world
    hero = world.heroes[0]
    spec = item.itemSpec
    kind = if spec.heal > 0: HealthRecovery else: ManaRecovery
  for i in 0..1: doAssert world.applyBuyItem(hero.id, item.ord.int32)
  hero.enter(OutsideBase)
  doAssert not world.applyUseItem(hero.id, 0)
  doAssert hero.itemCounts[0] == 2
  hero.maxHp = 1000
  hero.maxMana = 1000
  hero.hp = 1
  hero.mana = 0
  doAssert world.applyUseItem(hero.id, 0)
  doAssert hero.itemCounts[0] == 1
  doAssert hero.itemCooldown(0, world.tick) == 0
  doAssert hero.recoveryItems[kind] == item
  game.step(spec.recoveryTicks - 1)
  doAssert hero.recoveryItems[kind] == item
  game.step(1)
  doAssert hero.recoveryItems[kind] == NoItem
  doAssert world.applyUseItem(hero.id, 0)
  doAssert hero.inventory[0] == NoItem and hero.itemCounts[0] == 0

echo "Testing damage cancels both recovery effects and allows fresh recovery"
block:
  let
    game = quietGame()
    world = game.world
    hero = world.heroes[0]
  hero.inventory[0] = DewBalm
  hero.inventory[1] = MistPhial
  hero.itemCounts[0] = 2
  hero.itemCounts[1] = 2
  hero.enter(OutsideBase)
  hero.hp = 100
  hero.mana = 0
  doAssert world.applyUseItem(hero.id, 0)
  doAssert world.applyUseItem(hero.id, 1)
  game.step(ticks(1))
  doAssert hero.hp == 140
  let saved = world.clone()
  let savedHash = game.stateHash()
  hero.recoveryItems[HealthRecovery] = NoItem
  doAssert game.stateHash() != savedHash
  world.restore(saved)
  doAssert game.stateHash() == savedHash
  let target = world.heroes[0]
  let attacker = world.heroes[5]
  attacker.state = Marching
  attacker.hp = attacker.maxHp
  attacker.place(target.position)
  attacker.attackObjectId = target.id
  for cell in world.teamVisible[attacker.team.ord].mitems:
    cell = 255
  doAssert world.applyTargetHit(attacker.id, 35)
  doAssert target.recoveryItems == default(typeof(target.recoveryItems))
  doAssert target.itemCooldown(0, world.tick) == 0
  when defined(replayEvents):
    var interruptions = 0
    for event in world.events:
      if event.kind == RecoveryInterrupted:
        inc interruptions
    doAssert interruptions == 2
  attacker.state = Dying
  attacker.deathTicks = -100_000
  let hp = target.hp
  game.step(ticks(1))
  doAssert target.hp in hp..hp+1

echo "Testing targeted potions validate allies and spend the owner's stack"
for item in [DewBalm, MistPhial]:
  let
    game = quietGame()
    world = game.world
    hero = world.heroes[0]
    ally = world.heroes[1]
    spec = item.itemSpec
    kind = if spec.heal > 0: HealthRecovery else: ManaRecovery
  hero.enter(OutsideBase)
  hero.inventory[0] = item
  hero.itemCounts[0] = 4
  ally.place(hero.position)
  ally.maxHp = 1000
  ally.maxMana = 1000
  ally.hp = 100
  ally.mana = 0
  doAssert not world.applyUseItem(hero.id, 0, ally.id)
  ally.state = Marching
  for cell in world.teamVisible[hero.team.ord].mitems:
    cell = 0
  doAssert not world.applyUseItem(hero.id, 0, ally.id)
  for cell in world.teamVisible[hero.team.ord].mitems:
    cell = 255
  ally.team = BlueTeam
  doAssert not world.applyUseItem(hero.id, 0, ally.id)
  ally.team = hero.team
  ally.position.x += PotionTargetRangeTiles * WorldScale + 1
  doAssert not world.applyUseItem(hero.id, 0, ally.id)
  doAssert hero.lastActionError == ActionOutOfRange
  doAssert hero.itemCounts[0] == 4
  dec ally.position.x
  let
    saved = world.clone()
    action = ReplayAction(
      kind: ActionUseItem, heroId: hero.id, first: 0, second: ally.id
    )
  doAssert world.applyReplayAction(action)
  let expected = game.stateHash()
  doAssert hero.itemCounts[0] == 3
  doAssert hero.itemCooldown(0, world.tick) == 0
  doAssert ally.potionCooldownEnds[kind] == 0
  doAssert ally.recoverySources[kind] == hero.id
  when defined(replayEvents):
    var found = false
  for i in 1 .. ticks(1):
    game.step(1)
    when defined(replayEvents):
      for event in world.events:
        if event.kind in {Healing, ManaChanged} and event.cause == ItemEffect:
          doAssert event.actor.id == hero.id and event.target.id == ally.id
          found = true
  doAssert ally.hp == 100 + spec.heal div 10
  doAssert ally.mana == spec.restore div 30
  when defined(replayEvents): doAssert found
  world.restore(saved)
  doAssert world.applyReplayAction(action)
  doAssert game.stateHash() == expected

echo "Testing item clicks and hotkeys share double-tap self-casting"
for item in [DewBalm, MistPhial]:
  let
    game = quietGame()
    hero = game.world.heroes[0]
  hero.inventory[0] = item
  hero.itemCounts[0] = 4
  game.networked = true
  clearPlayerCommands()
  activatePlayerItem(game.world, hero.id, 0, 10.0)
  game.flushPlayerCommands()
  doAssert armedItem == 0 and game.submissions.len == 0
  activatePlayerItem(game.world, hero.id, 0, 10.2)
  game.flushPlayerCommands()
  doAssert armedItem == -1 and game.submissions.len == 1
  doAssert game.submissions[0].action.second == hero.id
  doAssert hero.itemCounts[0] == 4
  game.submissions.setLen(0)
  activatePlayerItem(game.world, hero.id, 0, 12.0)
  activatePlayerItem(game.world, hero.id, 0, 13.0)
  game.flushPlayerCommands()
  doAssert armedItem == 0 and game.submissions.len == 0
  queueUseItem(hero.id, 0, game.world.heroes[1].id)
  game.flushPlayerCommands()
  doAssert game.submissions[0].action.second == game.world.heroes[1].id
  let recorder = initReplayRecorder(game.currentSetup(1), game.map.preset)
  recorder.recordUseItem(0, hero.id, 0, game.world.heroes[1].id)
  let decoded = decodeReplay(recorder.data.encodeReplay())
  doAssert decoded.actions[0].second == game.world.heroes[1].id
  clearPlayerCommands()
  game.submissions.setLen(0)
  hero.inventory[5] = item
  hero.itemCounts[5] = 4
  activatePlayerItem(game.world, hero.id, 5, 15.0)
  activatePlayerItem(game.world, hero.id, 5, 15.5, doubleClick = true)
  game.flushPlayerCommands()
  doAssert game.submissions.len == 1
  doAssert game.submissions[0].action.first == 5
  doAssert game.submissions[0].action.second == hero.id
  clearPlayerCommands()

echo "Testing BASIC inventory queries and exact replay regeneration"
block:
  let
    directory = createTempDir("gota-potions-", "")
    path = directory / "potions.bas"
    game = newGame(
      generateMap(54),
      100_000,
      10,
      false,
      ReplayData(),
      drafting = false
    )
  defer:
    removeDir(directory)
  writeFile(path, """
shop = canShop()
spawn = inOwnSpawn()
if started = 0 then
  learned = levelAbility(0)
  bought = buyItem(22)
  boughtAgain = buyItem(22)
  started = 1
end if
if selfMana < selfMaxMana then
  useItem(0)
end if
count = itemCount(0)
remaining = itemCooldown(0)
invalid = itemCooldown(-1) + itemCooldown(99)
castPoint(0, selfX, selfY)
""")
  game.loadBots([BotGroup(path: path, count: 10)])
  game.recorder = initReplayRecorder(game.currentSetup(300), game.map.preset)
  for tick in 1 .. 300:
    game.tickWorld(proc() = game.runBotDecisions())
  var consumed = false
  for vm in game.heroVms:
    doAssert not vm.failed, vm.lastError
    doAssert vm.runtime.getGlobal("learned") == 1
    doAssert vm.runtime.getGlobal("bought") == 1
    doAssert vm.runtime.getGlobal("boughtAgain") == 1
    doAssert vm.runtime.getGlobal("shop") == 1
    doAssert vm.runtime.getGlobal("spawn") == 1
    doAssert vm.runtime.getGlobal("invalid") == 0
    if vm.runtime.getGlobal("count") < 2:
      consumed = true
  doAssert consumed
  let
    data = decodeReplay(game.recorder.data.encodeReplay())
    playback = newGame(generateMap(54), 100_000, 0, true, data)
  playback.historyPlayback = true
  playback.replayPlayer = initReplayPlayer(data)
  var snapshot: World
  for tick in 1 .. 300:
    playback.tickWorld(nil)
    if tick == 50:
      snapshot = playback.world.clone()
  doAssert playback.hashCheck.mismatches == 0
  doAssert playback.stateHash() == game.stateHash()
  playback.world.restore(snapshot)
  playback.replayPlayer.syncCursor(uint32(snapshot.tick))
  for tick in 51 .. 300:
    playback.tickWorld(nil)
  doAssert playback.hashCheck.mismatches == 0
  doAssert playback.stateHash() == game.stateHash()

echo "test_potions: all checks passed"
