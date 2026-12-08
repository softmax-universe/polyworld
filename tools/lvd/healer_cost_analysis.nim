## Archers + auto-heal versus extra archers, with marginal and unlock budgets.
## OUTPUT.csv [SEEDS=16], compile in current or isolated +1 arrow checkout.
import
  std/[os, strutils, strformat],
  polyworld/rngs,
  ../../games/light_vs_dark/tests/trafficfixture,
  cost_analysis

type
  Army = object
    archers, healers: int
    enemy: UnitKind
    enemyCount: int
  Result = object
    alive, archers, healers, hp: int

proc remaining(units: seq[Unit]): Result =
  for u in units:
    if u.hp > 0 and u.state != UnitDying:
      inc result.alive
      result.hp += u.hp
      if u.kind == ArcherUnit: inc result.archers
      if u.kind == ClericUnit: inc result.healers

proc runHealerSkirmish*(n, h, extra, tier, mana, seed, mirror: int, policy, trial: string,
    enemyKind = ArcherUnit, safeArena = false): string =
  let w = trafficFixture(0, "open").world
  if safeArena or "--safe-arena" in commandLineParams(): w.protectArenaHalls()
  let attacks = policy in ["attack", "attack-off"]
  w.rng = initRng(seed.int32)
  let mixedOwner = mirror.int32
  var armies = [Army(archers: n, healers: h), Army(archers: n + extra)]
  if trial == "opponent":
    # extra=-1: mixed army; extra>=0: archer-only comparator vs same opponent.
    if extra >= 0: armies[0] = Army(archers: n + extra)
    armies[1] = Army(enemy: enemyKind,
      enemyCount: (n * 500 + 700) div (unitOf(0, enemyKind).gold + unitOf(0, enemyKind).wood))
  for p in w.players.mitems:
    for r in [KeenflightArrows, TemperedEdges, RunedPlating, WindrunnerTraining]:
      p.researchLevels[r] = tier.int32
  w.players[mixedOwner].researchLevels[FleshBindResearch] = 1
  var troops: array[2, seq[Unit]]
  var medics: seq[Unit]
  for side in 0 .. 1:
    let owner = (side xor mirror).int32
    let army = armies[side]
    let count = army.archers + army.enemyCount
    for rank in 0 ..< count:
      let
        kind = if army.enemyCount > 0: army.enemy else: ArcherUnit
        lane = (rank mod 7 - min(6, count-1) div 2).int32
        depth = (rank div 7).int32
        x = if owner == 0: 28 - depth else: 52 + depth
        id = w.spawnUnit(owner, kind, tile2(x, 40 + lane))
        u = w.units[w.unitIndex(id)]
      u.body.facing = if owner == 0: FixedZero else: FixedPi
      u.selfPreservation = true
      troops[side].add u
    for rank in 0 ..< army.healers:
      let
        x = if owner == 0: 25'i32 else: 55'i32
        id = w.spawnUnit(owner, ClericUnit, tile2(x, 40 + rank.int32 - army.healers.int32 div 2))
        u = w.units[w.unitIndex(id)]
      u.mana = mana.int32
      u.autoHeal = policy notin ["off", "attack-off"]
      u.autoRaise = false
      u.holdFire = not attacks
      troops[side].add u
      medics.add u
  w.rebuildVision()
  for side in 0 .. 1:
    for u in troops[side]:
      if u.kind != ClericUnit or attacks:
        doAssert w.applyAttackMove(u.owner, u.id, if u.owner == 0: 58 else: 22, 40)
  proc decide(world: World) =
    costMicro(world)
    if world.tick mod 12 != 0 or attacks: return
    var sx, sy, count: int32
    for u in troops[0]:
      if u.kind == ArcherUnit and u.hp > 0 and u.state != UnitDying:
        sx += u.tile.x.int32
        sy += u.tile.y.int32
        inc count
    if count == 0: return
    for i, u in medics:
      if u.hp <= 0 or u.state == UnitDying: continue
      let
        x = clamp(sx div count + (if mixedOwner == 0: -3 else: 3), 12'i32, 67'i32)
        y = clamp(sy div count + i.int32 - medics.len.int32 div 2, 12'i32, 67'i32)
      if chebyshev(u.tile, tile2(x, y)) > 1 and world.terrainOpen(x, y):
        discard world.applyMove(u.owner, u.id, x, y)
  var healed, casts: int
  var ra = remaining(troops[0])
  var rb = remaining(troops[1])
  while not w.over and w.tick < 180 * TickRate and ra.alive > 0 and rb.alive > 0:
    var beforeMana, beforeRegen, beforeCasts, beforeHealed: seq[int32]
    for u in medics:
      beforeMana.add u.mana
      beforeRegen.add u.manaRegenTicks
      beforeCasts.add u.castSerial
      when compiles(u.healingDoneHp): beforeHealed.add u.healingDoneHp
    w.tickWorld(decide)
    for i, u in medics:
      let regen = int(beforeMana[i] < CasterMaxMana and
        beforeRegen[i] == CasterManaRegenTicks - 1 and u.manaRegenTicks == 0)
      var attackMana = 0
      for shot in w.projectiles:
        if shot.sourceId == u.id and shot.startTick == w.tick:
          attackMana += CasterAttackManaCost
      let healMana = beforeMana[i].int + regen - u.mana.int - attackMana
      doAssert healMana >= 0
      when compiles(u.healingDoneHp):
        healed += (u.healingDoneHp - beforeHealed[i]).int
      else:
        doAssert healMana mod FleshBindManaPerHp == 0
        healed += healMana div FleshBindManaPerHp
      casts += (u.castSerial - beforeCasts[i]).int
    ra = remaining(troops[0])
    rb = remaining(troops[1])
  doAssert not w.over or ra.alive == 0 or rb.alive == 0,
    &"Healer arena ended early: n={n} h={h} extra={extra} tech={tier} seed={seed} mirror={mirror}"
  let outcome = if ra.alive == 0 and rb.alive == 0: "draw" elif rb.alive == 0: "A" elif ra.alive == 0: "B" else: "timeout"
  let damage = w.unitStats(mixedOwner, ArcherUnit).piercingTenths
  &"{trial},{n},{h},{extra},{tier},{mana},{policy},{enemyKind},{seed},{mirror},{outcome},{w.tick.float / TickRate.float:.2f},{ra.archers},{ra.healers},{rb.alive},{ra.hp},{rb.hp},{healed},{casts},{damage}"

when isMainModule:
  let output = paramStr(1)
  let seeds = if paramCount() >= 2: parseInt(paramStr(2)) else: 16
  let offOnly = "--heal-off-only" in commandLineParams()
  createDir(output.parentDir)
  let f = open(output, fmWrite)
  f.writeLine "trial,n,healers,extra,tech,mana,policy,enemy,seed,mirror,outcome,seconds,left_archers,left_healers,left_enemy,hp_a,hp_b,healed,casts,archer_damage_tenths"
  var matches = 0
  if "--ratio-target" in commandLineParams() or "--target-only" in commandLineParams():
    let scales = if "--target-only" in commandLineParams(): @[1] else: @[1, 2, 4]
    let manas = if "--target-only" in commandLineParams(): @[85] else: @[85, 255]
    let policies = if "--target-only" in commandLineParams(): @["attack", "support"]
      else: @["attack", "support", "attack-off"]
    for scale in scales:
      for tier in 0 .. 2:
        for mana in manas:
          for policy in policies:
            for seed in 1 .. seeds:
              for mirror in 0 .. 1:
                f.writeLine runHealerSkirmish(5 * scale, scale, 2 * scale, tier, mana, seed, mirror, policy, "duel")
                inc matches
        f.flushFile()
        echo &"5:1 scale {scale}, tech {tier}: {matches} battles"
    f.close()
    echo &"Wrote {matches} ratio-target battles to {output}"
    quit(0)
  if "--attack-heal-off-only" in commandLineParams():
    for mana in [85, 255]:
      for scenario in [(1, 2), (5, 7)]:
        for seed in 1 .. seeds:
          for mirror in 0 .. 1:
            f.writeLine runHealerSkirmish(16, scenario[0], scenario[1], 2, mana, seed, mirror, "attack-off", "duel")
            inc matches
    f.close()
    echo &"Wrote {matches} attacking heal-off control battles to {output}"
    quit(0)
  if offOnly:
    for n in [8, 16]:
      for tier in 0 .. 2:
        for mana in [85, 255]:
          for seed in 1 .. seeds:
            for mirror in 0 .. 1:
              f.writeLine runHealerSkirmish(n, 1, 2, tier, mana, seed, mirror, "off", "duel")
              inc matches
    f.close()
    echo &"Wrote {matches} heal-off control battles to {output}"
    quit(0)
  for n in [8, 16]:
    for tier in 0 .. 2:
      for mana in [85, 255]:
        for policy in ["support", "attack"]:
          # Single healer: +1/+2 bracket marginal cost; +10 retains the original
          # expensive-unlock control, not the current 750-gold healing price.
          # Five healers vs seven archers gives exactly equal marginal spending.
          for scenario in [(1, 1), (1, 2), (1, 10), (5, 7)]:
            for seed in 1 .. seeds:
              for mirror in 0 .. 1:
                f.writeLine runHealerSkirmish(n, scenario[0], scenario[1], tier, mana, seed, mirror, policy, "duel")
                inc matches
      f.flushFile()
      echo &"n={n} tech={tier}: {matches} matches"
  # A short common-opponent control at tech 2 and n=16.
  for enemy in [SoldierUnit, KnightUnit, CatapultUnit]:
    for mana in [85, 255]:
      for policy in ["support", "attack"]:
        for seed in 1 .. min(8, seeds):
          for mirror in 0 .. 1:
            f.writeLine runHealerSkirmish(16, 1, -1, 2, mana, seed, mirror, policy, "opponent", enemy)
            inc matches
      for extra in [1, 2]:
        for seed in 1 .. min(8, seeds):
          for mirror in 0 .. 1:
            f.writeLine runHealerSkirmish(16, 0, extra, 2, mana, seed, mirror, "pure", "opponent", enemy)
            inc matches
  f.close()
  echo &"Wrote {matches} battles to {output}"
