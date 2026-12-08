## Reproducible equal-resource skirmishes against the authoritative LvD engine.
## nim c -r -d:headless --out:tmp/lvd_cost tools/lvd/cost_analysis.nim OUTPUT [SEEDS]
import
  std/[os, strutils, strformat],
  polyworld/rngs,
  ../../games/light_vs_dark/tests/[trafficfixture, constructionfixture]

type Force = enum
  Soldiers, Archers, Riders, Catapults, Mages, Clerics, GuardTowers, CannonTowers
const
  Kinds = [SoldierUnit, ArcherUnit, KnightUnit, CatapultUnit, MageUnit, ClericUnit]
  Limit = 180 * TickRate

proc price(f: Force): tuple[gold, wood: int32] =
  if f <= Clerics:
    let s = unitOf(0, Kinds[f.ord])
    (s.gold, s.wood)
  else:
    let s = BuildingTable[TowerBuilding]
    let u = towerUpgradeStats(if f == GuardTowers: GuardTowerUpgrade else: CannonTowerUpgrade)
    (s.gold + u.gold, s.wood + u.wood)

proc count(f: Force, budget: int): int =
  let p = f.price
  budget div (p.gold + p.wood)

proc remaining(w: World, ids: seq[int32]): tuple[n: int, hp: int] =
  for id in ids:
    if id.isUnitId:
      let i = w.unitIndex(id)
      if i >= 0 and w.units[i].hp > 0 and w.units[i].state != UnitDying:
        inc result.n
        result.hp += w.units[i].hp
    else:
      let i = w.buildingIndex(id)
      if i >= 0 and w.buildings[i].hp > 0:
        inc result.n
        result.hp += w.buildings[i].hp

proc protectArenaHalls*(w: World) =
  ## Keep the required economic victory objects outside an isolated skirmish.
  for b in w.buildings.mitems:
    if b.kind != TownHallBuilding: continue
    for blocker in w.blocker.mitems:
      if blocker == b.id: blocker = 0
    b.origin = tile2(if b.owner == 0: 0 else: w.map.side - 4, 0)
    w.map.hallOrigin[b.owner] = b.origin
    for y in 0 ..< b.footprint.depth:
      for x in 0 ..< b.footprint.width:
        w.blocker[w.map.tileIndex(b.origin.x.int32 + x, y)] = b.id
  for y in 0'i32 .. 11'i32:
    for x in 0'i32 ..< w.map.side:
      let i = w.map.tileIndex(x, y)
      if w.blocker[i] == 0: w.blocker[i] = TreeBlocker

proc archerMicro(w: World, kiteMelee: bool) =
  # Fire-on-move pauses for real shots, then resumes the retreat. No stat edits.
  if w.tick mod 12 != 0: return
  for u in w.units:
    if u.kind != ArcherUnit or u.hp <= 0 or u.state == UnitDying: continue
    var nearest: Unit
    var distance = int32.high
    for e in w.units:
      if e.owner == u.owner or e.hp <= 0 or e.state == UnitDying or
          not w.unitVisible(u.owner, e): continue
      let d = chebyshev(u.tile, e.tile)
      if d < distance:
        distance = d
        nearest = e
    if nearest != nil and nearest.kind == CatapultUnit:
      # Attack-move stops at bow range, which is also the catapult's firing
      # boundary. Keep walking through it; normal dodging takes priority.
      if length(u.body.pos - nearest.body.pos) > 2.5'fx:
        discard w.applyMove(u.owner, u.id, nearest.tile.x.int32, nearest.tile.y.int32)
      elif u.targetId != nearest.id or u.state notin {UnitChasing, UnitAttacking}:
        discard w.applyAttack(u.owner, u.id, nearest.id)
    elif kiteMelee and nearest != nil and distance <= 4 and
        w.unitStats(nearest.owner, nearest.kind).rangeTiles == 1:
      let dx = cmp(u.tile.x, nearest.tile.x).int32
      let dy = cmp(u.tile.y, nearest.tile.y).int32
      let x = clamp(u.tile.x.int32 + 3 * dx, 12'i32, 67'i32)
      let y = clamp(u.tile.y.int32 + 3 * dy, 12'i32, 67'i32)
      if w.tileFree(x, y): discard w.applyMove(u.owner, u.id, x, y)
    elif not u.attackMove:
      discard w.applyAttackMove(u.owner, u.id, if u.owner == 0: 58 else: 22, 40)

proc costMicro*(w: World) = archerMicro(w, true)

const
  CompactSpacing = 0.8'fx
  CompactRankWidth = 4
  ScreenRetreatRange = 2.9'fx

proc compactAnchor(owner: int32): FixedVec2 =
  fixedVec2((if owner == 0: 35'fx else: 46'fx), 40.5'fx)

proc compactSlot(owner: int32, anchor: FixedVec2,
    rank, count, rowsAhead: int): FixedVec2 =
  let
    row = rank div CompactRankWidth
    column = rank mod CompactRankWidth
    rowCount = min(CompactRankWidth, count - row * CompactRankWidth)
    behind = if owner == 0: -FixedOne else: FixedOne
  anchor + fixedVec2(behind * fixed((row + rowsAhead).int32) * CompactSpacing,
    (fixed(column.int32) - fixed((rowCount - 1).int32) * FixedHalf) * CompactSpacing)

proc compactRows(count: int): int =
  (count + CompactRankWidth - 1) div CompactRankWidth

proc spawnCompactArmy*(w: World, owner: int32, soldiers, archers: int,
    archersLead = false): seq[int32] =
  ## Starts in nearby ranks. A skirmishing Archer line can begin ahead of its reserve.
  let anchor = compactAnchor(owner)
  let rowsBeforeSoldiers = if archersLead: compactRows(archers) else: 0
  let rowsBeforeArchers = if archersLead: 0 else: compactRows(soldiers)
  for (kind, count, rowsAhead) in [(SoldierUnit, soldiers, rowsBeforeSoldiers),
      (ArcherUnit, archers, rowsBeforeArchers)]:
    for rank in 0 ..< count:
      let position = compactSlot(owner, anchor, rank, count, rowsAhead)
      let id = w.spawnUnit(owner, kind, tile2(whole(position.x), whole(position.y)))
      let u = w.units[w.unitIndex(id)]
      u.body.pos = position
      u.body.facing = if owner == 0: FixedZero else: FixedPi
      if kind == ArcherUnit or archersLead:
        doAssert w.applyHoldPosition(owner, id, true)
      result.add id

proc orderSkirmishRank(w: World, owner: int32, units: openArray[Unit],
    anchor: FixedVec2, rowsAhead = 0, attack = true) =
  for rank, unit in units:
    let destination = compactSlot(owner, anchor, rank, units.len, rowsAhead)
    let x = whole(destination.x)
    let y = whole(destination.y)
    let offset = destination - fixedVec2(fixed(x) + FixedHalf, fixed(y) + FixedHalf)
    if attack:
      discard w.applyAttackMove(owner, unit.id, x, y, offset)
    else:
      discard w.applyMove(owner, unit.id, x, y, offset)

proc rankCenter(units: openArray[Unit]): FixedVec2 =
  for unit in units:
    result += unit.body.pos
  result = result / fixed(units.len.int32)

proc rallyStragglers(w: World, owner: int32, units: openArray[Unit],
    attackWithSoldiers = false) =
  ## Give separated, idle units room to finish their orders before regrouping.
  if units.len < 2: return
  for unit in units:
    if unit.state != UnitIdle: continue
    var nearest: Unit
    var gap = Fixed.high
    for ally in units:
      if ally.id == unit.id: continue
      let distance = length(ally.body.pos - unit.body.pos)
      if distance < gap:
        nearest = ally
        gap = distance
    if gap > 1.6'fx:
      let rally = nearest.body.pos + normalize(unit.body.pos - nearest.body.pos) * CompactSpacing
      let x = whole(rally.x)
      let y = whole(rally.y)
      let offset = rally - fixedVec2(fixed(x) + FixedHalf, fixed(y) + FixedHalf)
      if attackWithSoldiers and unit.kind == SoldierUnit:
        discard w.applyAttackMove(owner, unit.id, x, y, offset)
      else:
        discard w.applyMove(owner, unit.id, x, y, offset)

proc nearestSkirmishThreat(w: World, owner: int32, units, enemies: openArray[Unit]):
    tuple[unit: Unit, distance: Fixed] =
  result.distance = Fixed.high
  for enemy in enemies:
    if w.unitVisible(owner, enemy):
      for unit in units:
        let distance = length(enemy.body.pos - unit.body.pos)
        if distance < result.distance:
          result = (enemy, distance)

proc resumeSkirmishAttacks(w: World, owner: int32, soldiers, enemies: openArray[Unit]) =
  ## An explicit attack keeps wounded Soldiers in the skirmish's front line.
  for soldier in soldiers:
    if not soldier.attackMoveFallingBack and soldier.state != UnitIdle: continue
    let (target, _) = w.nearestSkirmishThreat(owner, [soldier], enemies)
    if target != nil:
      discard w.applyAttack(owner, soldier.id, target.id)

proc continueSkirmishRetreat(w: World, owner: int32, bows: openArray[Unit],
    threat: Unit, retreatTick: var int32, retreatGoal: var FixedVec2) =
  ## Keep long retreat orders until the rank nears its destination or stalls.
  if retreatTick >= 0 and w.tick - retreatTick < TickRate: return
  let center = rankCenter(bows)
  var withdrawing = false
  for archer in bows:
    if archer.state == UnitMoving and not archer.attackMove:
      withdrawing = true
  if retreatTick >= 0 and withdrawing and length(center - retreatGoal) > 1'fx and
      w.tick - retreatTick < 4 * TickRate: return
  let away = normalize(center - threat.body.pos)
  let edge = fixed(w.map.side - 4)
  retreatGoal = clamp(center + away * 4'fx, fixedVec2(4'fx, 14'fx), fixedVec2(edge, edge))
  if length(retreatGoal - center) < 2'fx:
    let low = fixedVec2(retreatGoal.x, max(14'fx, center.y - 4'fx))
    let high = fixedVec2(retreatGoal.x, min(edge, center.y + 4'fx))
    retreatGoal = if length(low - threat.body.pos) > length(high - threat.body.pos): low
      else: high
  w.orderSkirmishRank(owner, bows, retreatGoal, attack = false)
  retreatTick = w.tick

proc supportSoldierScreen(w: World, owner: int32, bows, soldiers, enemies: openArray[Unit],
    threat: Unit, forward: Fixed, retreatTick: var int32, retreatGoal: FixedVec2,
    supportTick: var int32) =
  ## Shorten a withdrawal once the reserve has stopped the enemy advance.
  if supportTick >= 0 and w.tick - supportTick < TickRate: return
  let center = rankCenter(bows)
  var screened = false
  for soldier in soldiers:
    if (soldier.body.pos.x - center.x) * forward > FixedZero and
        length(soldier.body.pos - threat.body.pos) <= 1.5'fx:
      screened = true
      break
  if not screened: return

  let reach = rangedUnitRadius(unitOf(owner, ArcherUnit).rangeTiles)
  let post = fixedVec2(threat.body.pos.x - forward * (reach - 0.85'fx), center.y)
  var needsMove = false
  for rank, bow in bows:
    let slot = compactSlot(owner, post, rank, bows.len, 0)
    if length(slot - threat.body.pos) > reach: return
    for enemy in enemies:
      if w.unitVisible(owner, enemy) and length(slot - enemy.body.pos) <= ScreenRetreatRange:
        return
    let overshooting = retreatTick >= 0 and bow.state == UnitMoving and
      (post.x - retreatGoal.x) * forward > 0.75'fx
    let fallingOutOfRange = (post.x - center.x) * forward > 0.75'fx and
      length(bow.body.pos - threat.body.pos) > reach - 0.25'fx
    if overshooting or fallingOutOfRange: needsMove = true
  if needsMove:
    w.orderSkirmishRank(owner, bows, post, attack = false)
    supportTick = w.tick
    retreatTick = -1

proc mixedFormationMicro*(mixedOwner: int32, versusSoldiers: bool): proc(w: World) {.closure.} =
  ## Give each rank a sustained order and intervene only at tactical transitions.
  let opponent = mixedOwner xor 1
  let forward = if mixedOwner == 0: FixedOne else: -FixedOne
  let screenX = 40.5'fx - forward * 5'fx
  var searchX = [57.5'fx, 23.5'fx]
  var opened = false
  var retreatTick = [-1'i32, -1'i32]
  var retreatGoal: array[2, FixedVec2]
  var screenCommitted = false
  var supportTick = -1'i32
  result = proc(w: World) =
    if w.tick mod 6 != 0: return
    var troops: array[2, array[2, seq[Unit]]]
    for unit in w.units:
      if unit.hp > 0:
        troops[unit.owner][ord(unit.kind == ArcherUnit)].add unit
    let soldiers = troops[mixedOwner][0]
    let bows = troops[mixedOwner][1]
    if not opened:
      w.orderSkirmishRank(mixedOwner, soldiers, fixedVec2(screenX, 40.5'fx), attack = false)
      if versusSoldiers:
        w.orderSkirmishRank(mixedOwner, bows, fixedVec2(40.5'fx, 40.5'fx), attack = false)
      else:
        let destination = fixedVec2(searchX[mixedOwner], 40.5'fx)
        w.orderSkirmishRank(mixedOwner, bows, destination)
      let destination = fixedVec2(searchX[opponent], 40.5'fx)
      w.orderSkirmishRank(opponent, troops[opponent][0], destination)
      w.orderSkirmishRank(opponent, troops[opponent][1], destination)
      opened = true

    var commitScreen = false
    if versusSoldiers:
      let (threat, threatDistance) = w.nearestSkirmishThreat(mixedOwner, bows, troops[opponent][0])
      if not screenCommitted:
        if retreatTick[mixedOwner] < 0 and threatDistance <= 4.2'fx:
          retreatGoal[mixedOwner] = rankCenter(bows) - fixedVec2(forward * 4'fx, FixedZero)
          w.orderSkirmishRank(mixedOwner, bows, retreatGoal[mixedOwner], attack = false)
          retreatTick[mixedOwner] = w.tick
        let retreatAge = w.tick - retreatTick[mixedOwner]
        commitScreen = bows.len == 0 or (retreatTick[mixedOwner] >= 0 and retreatAge >= TickRate and
          (threatDistance <= 3.25'fx or retreatAge >= 2 * TickRate))
      elif threat != nil:
        if threatDistance <= (if soldiers.len == 0: 4.2'fx else: ScreenRetreatRange):
          w.continueSkirmishRetreat(mixedOwner, bows, threat, retreatTick[mixedOwner], retreatGoal[mixedOwner])
        elif soldiers.len > 0:
          w.supportSoldierScreen(mixedOwner, bows, soldiers, troops[opponent][0], threat,
            forward, retreatTick[mixedOwner], retreatGoal[mixedOwner], supportTick)
    else:
      if not screenCommitted:
        commitScreen = bows.len == 0
        for archer in bows:
          if archer.cooldown > 0:
            commitScreen = true
      let defendingBows = troops[opponent][1]
      let (threat, threatDistance) = w.nearestSkirmishThreat(opponent, defendingBows, soldiers)
      if threat != nil and threatDistance <= 4'fx:
        w.continueSkirmishRetreat(opponent, defendingBows, threat, retreatTick[opponent], retreatGoal[opponent])

    if commitScreen:
      for soldier in soldiers:
        discard w.applyHoldPosition(mixedOwner, soldier.id, false)
      let chargeX = if versusSoldiers: 40.5'fx + forward * 4'fx else: searchX[mixedOwner]
      w.orderSkirmishRank(mixedOwner, soldiers, fixedVec2(chargeX, 40.5'fx))
      screenCommitted = true

    if versusSoldiers:
      w.resumeSkirmishAttacks(opponent, troops[opponent][0], soldiers & bows)
      if screenCommitted:
        w.resumeSkirmishAttacks(mixedOwner, soldiers, troops[opponent][0])

    if w.tick mod TickRate != 0: return
    for owner in 0'i32 .. 1'i32:
      if owner == mixedOwner and not screenCommitted: continue
      let units = troops[owner][0] & troops[owner][1]
      if units.len == 0: continue
      var idle = true
      for unit in units:
        if unit.state != UnitIdle: idle = false
      if idle:
        if abs(rankCenter(units).x - searchX[owner]) < 3'fx:
          searchX[owner] = if searchX[owner] == 57.5'fx: 23.5'fx else: 57.5'fx
        let destination = fixedVec2(searchX[owner], 40.5'fx)
        w.orderSkirmishRank(owner, troops[owner][0], destination)
        w.orderSkirmishRank(owner, troops[owner][1], destination, compactRows(troops[owner][0].len))
      else:
        w.rallyStragglers(owner, units, attackWithSoldiers = versusSoldiers)

proc spawnCloseLine*(w: World, owner: int32, kind: UnitKind, count: int): seq[int32] =
  ## Front ranks start five tiles apart, with enough width for the Archer line.
  for rank in 0 ..< count:
    let depth = (rank div 7).int32
    let rankSize = min(7, count - depth.int * 7)
    let lane = fixed((rank mod 7).int32) - fixed((rankSize - 1).int32) * FixedHalf
    let x = if owner == 0: 38.5'fx - fixed(depth) * CompactSpacing
      else: 43.5'fx + fixed(depth) * CompactSpacing
    let pos = fixedVec2(x, 40.5'fx + lane * CompactSpacing)
    let id = w.spawnUnit(owner, kind, tile2(whole(pos.x), whole(pos.y)))
    let unit = w.units[w.unitIndex(id)]
    unit.body.pos = pos
    unit.body.facing = if owner == 0: FixedZero else: FixedPi
    unit.selfPreservation = true
    unit.autoRaise = false
    result.add id

proc pressArcherLine(w: World, owner: int32, soldiers, archers: openArray[Unit]) =
  let center = rankCenter(archers)
  var lead: Unit
  var leadDistance = Fixed.high
  for archer in archers:
    if not w.unitVisible(owner, archer): continue
    let distance = length(archer.body.pos - center)
    if distance < leadDistance:
      lead = archer
      leadDistance = distance
  if lead == nil: return
  for soldier in soldiers:
    let (closest, distance) = w.nearestSkirmishThreat(owner, [soldier], archers)
    let target = if distance <= 1'fx: closest else: lead
    var nearest: Unit
    var gap = Fixed.high
    for ally in soldiers:
      if ally.id == soldier.id: continue
      let separation = length(ally.body.pos - soldier.body.pos)
      if separation < gap:
        nearest = ally
        gap = separation
    let pursuit = target.body.pos - soldier.body.pos
    if nearest != nil and gap > 1.15'fx and distance > SoldierSwordReach:
      let toAlly = nearest.body.pos - soldier.body.pos
      if dot(normalize(toAlly), normalize(pursuit)) < -0.1'fx:
        # Rejoin the line when the chase would take this Soldier farther from it.
        let post = nearest.body.pos - normalize(toAlly) * 0.8'fx
        let x = whole(post.x)
        let y = whole(post.y)
        let offset = post - fixedVec2(fixed(x) + FixedHalf, fixed(y) + FixedHalf)
        discard w.applyMove(owner, soldier.id, x, y, offset)
        continue
    if soldier.targetId == target.id: continue
    # Direct attacks pursue and keep fighting even below the attack-move retreat threshold.
    discard w.applyAttack(owner, soldier.id, target.id)

proc archerLane(rank, count: int, centerY: int32): Fixed =
  fixed(centerY) + FixedHalf +
    (fixed(rank.int32) - fixed((count - 1).int32) * FixedHalf) * CompactSpacing

proc archerLineMicro*(owner: int32, closeDuel = false): proc(w: World) {.closure.} =
  ## Orders one Archer line in the open, east-west balance arena.
  const
    RetreatStep = 3'i32
    SideStep = 5'i32
  let forward = if owner == 0: 1'i32 else: -1'i32
  var
    advanceX = if owner == 0: 56'i32 else: 23'i32
    retreatX = -1'i32
    centerY = 40'i32
  result = proc(w: World) =
    if w.tick mod 12 != 0 and (not closeDuel or w.tick mod 6 != 0): return
    var
      archers: seq[Unit]
      enemies: seq[Unit]
      soldiers: seq[Unit]
      rearX = if owner == 0: int32.high else: int32.low
    for unit in w.units:
      if closeDuel and unit.owner != owner and unit.kind == SoldierUnit and unit.hp > 0:
        soldiers.add unit
      if unit.owner != owner or unit.kind != ArcherUnit or unit.hp <= 0: continue
      archers.add unit
      let x = unit.tile.x.int32
      rearX = if owner == 0: min(rearX, x) else: max(rearX, x)
    if archers.len == 0: return
    if closeDuel:
      w.pressArcherLine(owner xor 1, soldiers, archers)
    if w.tick mod 12 != 0: return

    let halfWidth = (archers.len.int32 - 1) div 2
    let lastLane = archers.len.int32 - 1 - halfWidth
    var reachedRetreat = retreatX >= 0
    for rank, archer in archers:
      if closeDuel:
        let post = fixedVec2(fixed(retreatX) + FixedHalf, archerLane(rank, archers.len, centerY))
        if length(archer.body.pos - post) > 0.2'fx: reachedRetreat = false
      elif archer.tile != tile2(retreatX, centerY + rank.int32 - halfWidth):
        reachedRetreat = false

    var nearestMelee = int32.high
    for enemy in w.units:
      if enemy.owner == owner or enemy.hp <= 0 or
          w.unitStats(enemy.owner, enemy.kind).rangeTiles != 1 or
          not w.unitVisible(owner, enemy): continue
      enemies.add enemy
      for archer in archers:
        nearestMelee = min(nearestMelee, chebyshev(archer.tile, enemy.tile))

    if nearestMelee <= 4 and (retreatX < 0 or reachedRetreat):
      retreatX = clamp(rearX - forward * RetreatStep, 3'i32, w.map.side - 4)
      if retreatX < 12 or retreatX >= w.map.side - 12:
        # Turn the retreat along open ground, keeping the same one-tile lanes.
        var bestY = centerY
        var bestClearance = -1'i32
        for offset in [-SideStep, SideStep]:
          let candidateY = clamp(centerY + offset, 12 + halfWidth, w.map.side - 4 - lastLane)
          if candidateY == centerY: continue
          var clearance = int32.high
          for enemy in enemies:
            let endLane = clamp(enemy.tile.y.int32, candidateY - halfWidth, candidateY + lastLane)
            let dx = enemy.tile.x.int32 - retreatX
            let dy = enemy.tile.y.int32 - endLane
            clearance = min(clearance, dx * dx + dy * dy)
          if clearance > bestClearance:
            bestY = candidateY
            bestClearance = clearance
        centerY = bestY
    elif nearestMelee > 5 and reachedRetreat:
      retreatX = -1
    if retreatX < 0 and enemies.len == 0:
      # Regroup in the central lanes and look for the other army after losing sight.
      centerY = 40
      var reachedSearchEnd = true
      for rank, archer in archers:
        if archer.tile != tile2(advanceX, centerY + rank.int32 - halfWidth):
          reachedSearchEnd = false
      if reachedSearchEnd:
        advanceX = if advanceX == 56: 23'i32 else: 56'i32
    let goalX = if retreatX >= 0: retreatX else: advanceX
    for rank, archer in archers:
      # Spawn order gives stable lanes. Close any gaps left by casualties.
      let y = centerY + rank.int32 - halfWidth
      if not archer.standGround:
        discard w.applyHoldPosition(owner, archer.id, true)
      if closeDuel:
        let lane = archerLane(rank, archers.len, centerY)
        let row = whole(lane)
        let post = fixedVec2(fixed(goalX) + FixedHalf, lane)
        if length(archer.body.pos - post) > 0.08'fx:
          discard w.applyMove(owner, archer.id, goalX, row,
            fixedVec2(FixedZero, lane - fixed(row) - FixedHalf))
      elif archer.tile != tile2(goalX, y):
        # A regular Move lets the bow fire in range without chasing a target.
        discard w.applyMove(owner, archer.id, goalX, y)

proc controlMicro(w: World) = archerMicro(w, false)

proc battle(a, b: Force, budget, ta, tb, seed, mirror: int,
    kiteMelee = true, safeArena = false): string =
  let w = trafficFixture(0, "open").world
  if safeArena: w.protectArenaHalls()
  w.rng = initRng(seed.int32)
  var ids: array[2, seq[int32]]
  let forces = [a, b]
  let tiers = [ta, tb]
  for side in 0 .. 1:
    let owner = (side xor mirror).int32
    for r in [KeenflightArrows, TemperedEdges, RunedPlating, WindrunnerTraining]:
      w.players[owner].researchLevels[r] = tiers[side].int32
    let f = forces[side]
    for rank in 0 ..< count(f, budget):
      let lane = (rank mod 7 - min(6, count(f, budget)-1) div 2).int32
      let depth = (rank div 7).int32
      if f <= Clerics:
        let x = if owner == 0: 28 - depth else: 52 + depth
        let id = w.spawnUnit(owner, Kinds[f.ord], tile2(x, 40 + lane))
        ids[side].add id
        let u = w.units[w.unitIndex(id)]
        u.body.facing = if owner == 0: FixedZero else: FixedPi
        u.selfPreservation = true
        u.autoHeal = false
        u.autoRaise = false
      else:
        let x = if owner == 0: 28 - depth * 3 else: 51 + depth * 3
        ids[side].add w.addFixtureBuilding(owner, TowerBuilding, x,
          40 - ((count(f, budget)-1) * 3 div 2).int32 + rank.int32 * 3, if f == GuardTowers: GuardTowerUpgrade else: CannonTowerUpgrade)
  doAssert w.atWar(0, 1)
  w.rebuildVision()
  for side in 0 .. 1:
    for id in ids[side]:
      if id.isUnitId:
        let owner = (side xor mirror).int32
        doAssert w.applyAttackMove(owner, id, if owner == 0: 58 else: 22, 40)
  var ra = w.remaining(ids[0])
  var rb = w.remaining(ids[1])
  while not w.over and w.tick < Limit and ra.n > 0 and rb.n > 0:
    w.tickWorld(if kiteMelee: costMicro else: controlMicro)
    ra = w.remaining(ids[0])
    rb = w.remaining(ids[1])
  doAssert not w.over or ra.n == 0 or rb.n == 0,
    &"Combat arena ended early: {a} vs {b}, budget {budget}, tiers {ta}/{tb}, seed {seed}, mirror {mirror}, tick {w.tick}"
  let winner = if ra.n == 0 and rb.n == 0: "draw" elif rb.n == 0: "A" elif ra.n == 0: "B" else: "timeout"
  &"{budget},{ta},{tb},{seed},{mirror},{a},{b},{count(a,budget)},{count(b,budget)},{winner},{w.tick.float / TickRate.float:.2f},{ra.n},{rb.n},{ra.hp},{rb.hp}"

when isMainModule:
  let output = paramStr(1)
  let seeds = if paramCount() >= 2: parseInt(paramStr(2)) else: 4
  let control = "--archers-no-kite" in commandLineParams()
  let archersOnly = control or "--archers-only" in commandLineParams()
  let towersOnly = "--towers-only" in commandLineParams()
  let ridersOnly = "--riders-only" in commandLineParams()
  let safeArena = "--safe-arena" in commandLineParams()
  createDir(output.parentDir)
  let file = open(output, fmWrite)
  file.writeLine "budget,tech_a,tech_b,seed,mirror,a,b,count_a,count_b,winner,seconds,left_a,left_b,hp_a,hp_b"
  file.flushFile()
  var matches = 0
  for budget in [4400, 8800]:
    for tier in 0 .. 2:
      for a in Force:
        for b in Force:
          if a >= b or (a >= GuardTowers and b >= GuardTowers): continue
          if archersOnly and a != Archers and b != Archers: continue
          if towersOnly and b < GuardTowers: continue
          if ridersOnly and a != Riders and b != Riders: continue
          for seed in 1 .. seeds:
            for mirror in 0 .. 1:
              file.writeLine battle(a, b, budget, tier, tier, seed, mirror, not control, safeArena)
              inc matches
      file.flushFile()
      echo &"budget {budget}, tech {tier}: {matches} matches"
  # Cross-tech holds army purchase spending fixed, excluding research costs.
  for a in Soldiers .. Catapults:
    for b in Soldiers .. Catapults:
      if towersOnly: continue
      if ridersOnly and a != Riders and b != Riders: continue
      if archersOnly and a != Archers and b != Archers: continue
      for seed in 1 .. seeds:
        for mirror in 0 .. 1:
          file.writeLine battle(a, b, 8800, 2, 0, seed, mirror, not control, safeArena)
          inc matches
  file.close()
  echo &"Wrote {matches} battles to {output}"
