import
  bassy, fixxy,
  trafficfixture, ../[bots, content, sim]

proc tilePos(t: Tile2): FixedVec2 =
  fixedVec2(fixed(t.x.int16, 0x8000'u16), fixed(t.y.int16, 0x8000'u16))

proc makeGame(): Game =
  let world = trafficFixture(0, "open").world
  result = newGame(world.map, world.maximumTicks)
  result.world = world

proc decide(game: Game, tick: int32) =
  game.world.tick = tick
  game.runBotDecisions()
  for brain in game.brains:
    if brain != nil:
      doAssert not brain.failed, brain.lastError

proc readInt(game: Game, name: string): int32 =
  int32(game.brains[0].runtime.getGlobalValue(name).asInt)

block poisonCloudQueriesAndFog:
  let game = makeGame()
  let world = game.world
  discard world.spawnUnit(0, SoldierUnit, tile2(20, 20))
  world.rebuildVision()
  doAssert world.visible(0, 22, 20)
  doAssert not world.visible(0, 65, 65)

  world.spellEffects.add SpellEffect(
    kind: PoisonCloudSpell,
    owner: 1,
    origin: tile2(22, 20),
    expiresTick: world.tick + 200,
    nextTick: world.tick + 12
  )
  world.spellEffects.add SpellEffect(
    kind: PoisonCloudSpell,
    owner: 1,
    origin: tile2(65, 65),
    expiresTick: world.tick + 200,
    nextTick: world.tick + 12
  )

  let script = """
    LET cnt = poisonCloudCount()
    LET cOwner = poisonCloudOwner(0)
    LET cX = poisonCloudX(0)
    LET cY = poisonCloudY(0)
    LET cRad = poisonCloudRadius(0)
    LET cLeft = poisonCloudTicksLeft(0)
    LET cNext = poisonCloudNextTick(0)
  """
  game.loadBots([script, ""])
  game.decide(0)
  doAssert game.readInt("cnt") == 1
  doAssert game.readInt("cowner") == 1
  doAssert game.readInt("cx") == 22
  doAssert game.readInt("cy") == 20
  doAssert game.readInt("crad") == 1
  doAssert game.readInt("cleft") == 200
  doAssert game.readInt("cnext") == 12

block siegeStoneAndCannonShellQueriesAndFog:
  let game = makeGame()
  let world = game.world
  discard world.spawnUnit(0, SoldierUnit, tile2(20, 20))
  let targetUnit = world.spawnUnit(0, PeonUnit, tile2(21, 20))
  world.rebuildVision()
  doAssert world.visible(0, 21, 20)
  doAssert not world.visible(0, 65, 65)

  # 1. Visible enemy SiegeStone in flight.
  world.projectiles.add Projectile(
    kind: SiegeStone,
    owner: 1,
    sourceId: 100,
    targetId: 0,
    startTick: 0,
    launchTick: 0,
    impactTick: 20,
    origin: tilePos(tile2(26, 20)),
    destination: tilePos(tile2(21, 20))
  )
  # 2. Unlaunched enemy SiegeStone (impactTick == 0) must be hidden.
  world.projectiles.add Projectile(
    kind: SiegeStone,
    owner: 1,
    sourceId: 101,
    targetId: 0,
    startTick: 0,
    launchTick: 0,
    impactTick: 0,
    origin: tilePos(tile2(26, 20)),
    destination: tilePos(tile2(21, 20))
  )
  # 3. Enemy SiegeStone completely in fog must be hidden.
  world.projectiles.add Projectile(
    kind: SiegeStone,
    owner: 1,
    sourceId: 102,
    targetId: 0,
    startTick: 0,
    launchTick: 0,
    impactTick: 20,
    origin: tilePos(tile2(66, 66)),
    destination: tilePos(tile2(65, 65))
  )
  # 4. Visible enemy CannonShell in flight.
  world.projectiles.add Projectile(
    kind: CannonShell,
    owner: 1,
    sourceId: 103,
    targetId: targetUnit,
    startTick: 0,
    launchTick: 0,
    impactTick: 10,
    origin: tilePos(tile2(25, 20)),
    destination: tilePos(tile2(21, 20))
  )
  # 5. Ordinary arrow must not appear in splash projectile list.
  world.projectiles.add Projectile(
    kind: UnitArrow,
    owner: 1,
    sourceId: 104,
    targetId: targetUnit,
    startTick: 0,
    launchTick: 0,
    impactTick: 10,
    origin: tilePos(tile2(24, 20)),
    destination: tilePos(tile2(21, 20))
  )

  let script = """
    LET pCnt = projectileCount()
    LET p0Kind = projectileKind(0)
    LET p0Owner = projectileOwner(0)
    LET p0Tx = projectileTargetX(0)
    LET p0Ty = projectileTargetY(0)
    LET p0Left = projectileTicksLeft(0)
    LET p0Tid = projectileTargetId(0)
    LET p1Kind = projectileKind(1)
    LET p1Owner = projectileOwner(1)
    LET p1Tx = projectileTargetX(1)
    LET p1Ty = projectileTargetY(1)
    LET p1Left = projectileTicksLeft(1)
    LET p1Tid = projectileTargetId(1)
  """
  game.loadBots([script, ""])
  game.decide(4)
  doAssert game.readInt("pcnt") == 2
  doAssert game.readInt("p0kind") == SiegeStone.ord.int32
  doAssert game.readInt("p0owner") == 1
  doAssert game.readInt("p0tx") == 21
  doAssert game.readInt("p0ty") == 20
  doAssert game.readInt("p0left") == 16
  doAssert game.readInt("p0tid") == 0
  doAssert game.readInt("p1kind") == CannonShell.ord.int32
  doAssert game.readInt("p1owner") == 1
  doAssert game.readInt("p1tx") == 21
  doAssert game.readInt("p1ty") == 20
  doAssert game.readInt("p1left") == 6
  doAssert game.readInt("p1tid") == targetUnit

block darkVisionRefreshesSnapshotAtRelease:
  let game = makeGame()
  let world = game.world
  let clericId = world.spawnUnit(0, ClericUnit, tile2(20, 20))
  let cleric = world.units[world.unitIndex(clericId)]
  cleric.mana = 255
  world.players[0].researchLevels[DarkVisionResearch] = 1
  let hiddenEnemy = world.spawnUnit(1, SoldierUnit, tile2(60, 60))
  world.spellEffects.add SpellEffect(
    kind: PoisonCloudSpell,
    owner: 1,
    origin: tile2(60, 60),
    expiresTick: 240,
    nextTick: 12
  )
  world.rebuildVision()
  doAssert not world.visible(0, 60, 60)

  let script = """
    IF worldTick = 0 THEN
      LET beforeCount = obsCount
      LET beforeFound = obsIndexOf(""" & $hiddenEnemy & """)
      LET beforeClouds = poisonCloudCount()
      LET ok = castSpell(""" & $clericId & """, """ & $DarkVisionSpell.ord & """, 60, 60)
    ELSE
      LET afterCount = obsCount
      LET afterFound = obsIndexOf(""" & $hiddenEnemy & """)
      LET afterClouds = poisonCloudCount()
    END IF
  """
  game.loadBots([script, ""])
  game.decide(0)
  doAssert game.readInt("ok") == 0
  doAssert game.readInt("beforefound") == -1
  doAssert game.readInt("beforeclouds") == 0
  game.decide(BotCommandDelayTicks)
  doAssert game.readInt("afterfound") == -1
  doAssert game.readInt("afterclouds") == 0
  for _ in 0 ..< SpellWindupTicks:
    world.tickWorld(proc(w: World) = game.decide(w.tick))
  doAssert game.readInt("afterfound") >= 0
  doAssert game.readInt("aftercount") > game.readInt("beforecount")
  doAssert game.readInt("afterclouds") == 1
  world.tickWorld(proc(w: World) = game.decide(w.tick))
  doAssert game.readInt("afterfound") == -1
  doAssert game.readInt("afterclouds") == 0

echo "Bot hazard and Dark Vision snapshot tests passed"
