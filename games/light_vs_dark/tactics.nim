import content, replays, sim

const
  FocusWindow = 4'i32
  RetreatRadius = 2'i32
  ScreenRadius = 4'i32

proc combatMicro*(game: Game, player, id: int32): int32 =
  ## Uses brief retreats and opportunistic target switches in local combat.
  let
    world = game.world
    slot = world.unitIndex(id)
  if slot < 0:
    return 0
  let unit = world.units[slot]
  if unit.owner != player or unit.kind == PeonUnit or unit.hp <= 0 or
      unit.state == UnitDying or unit.isInsideBuilding or
      (unit.state == UnitMoving and not unit.attackMove):
    return 0
  let stats = world.unitStats(player, unit.kind)
  var
    enemies, allies: seq[Unit]
    threat: Unit
    threatDistance = int32.high
  for other in world.units:
    if other.id == id or other.hp <= 0 or other.state == UnitDying or
        other.isInsideBuilding:
      continue
    let distance = chebyshev(unit.tile, other.tile)
    if world.atWar(player, other.owner):
      if distance > max(4'i32, stats.rangeTiles + int32(stats.rangeTiles > 1)) or
          not world.unitVisible(player, other):
        continue
      enemies.add other
      if other.targetId == id and
          other.state in {UnitChasing, UnitAttacking} and
          distance < threatDistance:
        threat = other
        threatDistance = distance
    elif distance <= ScreenRadius and other.kind != PeonUnit and
        (other.owner == player or
          world.diplomacy.relation(player, other.owner).state == Allied):
      allies.add other

  var retreat = NoTile
  if threat != nil and unit.hp * 5 <= stats.hp * 2 and
      (unit.cooldown >= FocusWindow or unit.hp * CombatStatScale <= attackDamageTenths(
        world.unitStats(threat.owner, threat.kind), stats.armorTenths)):
    let
      enemyX = threat.tile.x.int32
      enemyY = threat.tile.y.int32
      x = unit.tile.x.int32
      y = unit.tile.y.int32
    var best = (0'i32, 0'i32, 0'i32)
    for nextY in y - RetreatRadius .. y + RetreatRadius:
      for nextX in x - RetreatRadius .. x + RetreatRadius:
        let
          destination = tile2(nextX, nextY)
          gap = chebyshev(destination, threat.tile)
        if gap <= threatDistance or not world.tileFree(nextX, nextY):
          continue
        var screened = false
        for ally in allies:
          if ally.hp <= unit.hp + stats.hp div 5 or
              chebyshev(destination, ally.tile) > RetreatRadius or
              chebyshev(threat.tile, ally.tile) >= gap:
            continue
          let
            dx = nextX - enemyX
            dy = nextY - enemyY
            ax = ally.tile.x.int32 - enemyX
            ay = ally.tile.y.int32 - enemyY
          if ax * dx + ay * dy > 0 and abs(ax * dy - ay * dx) <= gap:
            screened = true
            break
        if not screened:
          continue
        var clearance = gap
        for enemy in enemies:
          clearance = min(clearance, chebyshev(enemy.tile, destination))
        let rank = (clearance, gap, -chebyshev(unit.tile, destination))
        if rank > best:
          best = rank
          retreat = destination

  # Retain the parent march when a local order temporarily replaces it.
  var objective = NoTile
  var offset = FixedVec2Zero
  if unit.attackMove:
    objective = unit.attackMoveGoal
    offset = unit.attackMoveOffset
  elif unit.orderQueue.len == 1 and unit.orderQueue[0].kind == ActionAttackMove:
    let order = unit.orderQueue[0]
    objective = tile2(order.first, order.second)
    offset = order.offset

  var issued = false
  if retreat != NoTile:
    game.queueBotAction(ActionMove, player, id, retreat.x.int32, retreat.y.int32)
    issued = true
  elif unit.cooldown <= FocusWindow:
    var
      target: Unit
      best = (int.high, int32.high, int32.high)
    for enemy in enemies:
      if not unit.targetInAttackRange(enemy, stats.rangeTiles):
        continue
      let rank = (ord(enemy.kind == PeonUnit), enemy.hp, enemy.id)
      if rank < best:
        target = enemy
        best = rank
    if target != nil and target.id != unit.targetId:
      game.queueBotAction(ActionAttack, player, id, target.id)
      issued = true

  if issued and objective != NoTile:
    game.queueBotAction(ActionAttackMove, player, id, objective.x.int32,
      objective.y.int32, offset = offset, append = true)
  0'i32
