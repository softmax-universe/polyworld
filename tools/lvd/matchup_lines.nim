## Formation orders for the staged open-field matchups.
import std/algorithm
import ../../games/light_vs_dark/tests/trafficfixture

const
  LineSpacing = 0.8'fx
  RankDepth = 1.25'fx
  RankKinds = [SoldierUnit, ArcherUnit, KnightUnit, ClericUnit]

type
  MatchupRoster* = array[UnitKind, int]
  MatchupRanks = array[UnitKind, seq[Unit]]
  MatchupOrders* = proc(w: World) {.closure.}

proc center(units: openArray[Unit]): FixedVec2 =
  for unit in units: result += unit.body.pos
  result = result / fixed(units.len.int32)

proc lateral(forward: FixedVec2): FixedVec2 =
  fixedVec2(-forward.y, forward.x)

proc frontKind(roster: MatchupRoster): UnitKind =
  if roster[ArcherUnit] > 0 and roster[ClericUnit] == 0: ArcherUnit
  elif roster[SoldierUnit] > 0: SoldierUnit
  elif roster[KnightUnit] > 0: KnightUnit
  else: ClericUnit

proc spawnMatchupLines*(w: World, owner: int32, roster, opponent: MatchupRoster): seq[int32] =
  let front = roster.frontKind
  let opposingFront = opponent.frontKind
  let gap = if ArcherUnit in {front, opposingFront}: 4.95'fx
    elif roster[ArcherUnit] + opponent[ArcherUnit] > 0: 3.65'fx
    else: 2.6'fx
  let forward = if owner == 0: FixedOne else: -FixedOne
  let x = 40.5'fx - forward * (gap * FixedHalf)
  for kind in RankKinds:
    let depth = if kind == front: FixedZero
      elif kind == ClericUnit and roster[SoldierUnit] > 0 and roster[ArcherUnit] > 0:
        2 * RankDepth
      else: RankDepth
    for slot in 0 ..< roster[kind]:
      let y = 40.5'fx + (fixed(slot.int32) - fixed((roster[kind] - 1).int32) * FixedHalf) * LineSpacing
      let position = fixedVec2(x - forward * depth, y)
      let id = w.spawnUnit(owner, kind, tile2(whole(position.x), whole(position.y)))
      let unit = w.units[w.unitIndex(id)]
      unit.body.pos = position
      unit.body.facing = if owner == 0: FixedZero else: FixedPi
      unit.autoRaise = false
      unit.selfPreservation = true
      if kind != SoldierUnit:
        discard w.applyHoldPosition(owner, id, true)
      if kind == ClericUnit:
        discard w.applyFireOnMove(owner, id, true)
      result.add id

proc moveInRank(w: World, unit: Unit, destination: FixedVec2) =
  let edge = fixed(w.map.side - 3)
  let post = clamp(destination, fixedVec2(3'fx, 12'fx), fixedVec2(edge, edge))
  if length(post - unit.body.pos) < 0.22'fx: return
  if unit.state == UnitMoving and unit.hasGoal:
    let goal = fixedVec2(fixed(unit.goal.x.int32) + FixedHalf,
      fixed(unit.goal.y.int32) + FixedHalf) + unit.goalOffset
    if length(post - goal) < 0.45'fx: return
  let x = whole(post.x)
  let y = whole(post.y)
  let offset = post - fixedVec2(fixed(x) + FixedHalf, fixed(y) + FixedHalf)
  discard w.applyMove(unit.owner, unit.id, x, y, offset)

proc moveRank(w: World, rank: var seq[Unit], foes: openArray[Unit],
    post, forward: FixedVec2, swing = false, wrap = false) =
  let across = lateral(forward)
  let anchor = center(rank)
  let travel = post - anchor
  let heading = normalize(travel)
  var trailing = FixedZero
  for unit in rank:
    trailing = min(trailing, dot(unit.body.pos - anchor, heading))
  # Keep a moving front within reach of its slower members. Curved ranks
  # can extend forward on the flanks to surround the last few enemies.
  let advance = if wrap: post
    else: anchor + heading * min(length(travel), max(0.35'fx, 2.1'fx + trailing))
  rank.sort(proc(a, b: Unit): int =
    result = cmp(dot(a.body.pos, across), dot(b.body.pos, across))
    if result == 0: result = cmp(a.id, b.id))
  let middle = fixed((rank.len - 1).int32) * FixedHalf
  let radius = max(0.75'fx, middle * LineSpacing * 0.72'fx)
  for index, unit in rank:
    var target: Unit
    var reach = 1.5'fx
    if swing:
      for foe in foes:
        let delta = foe.body.pos - unit.body.pos
        let distance = length(delta)
        if distance < reach and abs(dot(delta, across)) < 0.9'fx and
            (distance <= SoldierSwordReach or abs(dot(foe.body.pos - anchor, forward)) < 2'fx):
          target = foe
          reach = distance
    if target != nil:
      if unit.targetId != target.id or unit.state notin {UnitAttacking, UnitChasing}:
        discard w.applyAttack(unit.owner, unit.id, target.id)
      continue
    let lane = (fixed(index.int32) - middle) * LineSpacing
    let destination =
      if wrap:
        let arc = direction(lane / radius)
        advance + forward * (radius * (FixedOne - arc.x)) + across * (radius * arc.y)
      else:
        advance + across * lane
    w.moveInRank(unit, destination)

proc matchupLineOrders*(): MatchupOrders =
  var
    headings = [fixedVec2(FixedOne, FixedZero), fixedVec2(-FixedOne, FixedZero)]
    screen: array[2, bool]
  result = proc(w: World) =
    if w.tick mod 6 != 0: return
    var ranks: array[2, MatchupRanks]
    for unit in w.units:
      if unit.kind in RankKinds and unit.hp > 0:
        ranks[unit.owner][unit.kind].add unit
    for owner in 0'i32 .. 1'i32:
      let opponent = owner xor 1
      var own, foes: seq[Unit]
      for kind in RankKinds:
        own.add ranks[owner][kind]
        for unit in ranks[opponent][kind]:
          if w.unitVisible(owner, unit): foes.add unit
      if own.len == 0 or foes.len == 0: continue
      let
        bows = ranks[owner][ArcherUnit]
        soldiers = ranks[owner][SoldierUnit]
        healers = ranks[owner][ClericUnit]
        enemy = center(foes)
        fromCenter = enemy - center(own)
      if length(fromCenter) > 1.6'fx:
        headings[owner] = normalize(headings[owner] * 0.75'fx + normalize(fromCenter) * 0.25'fx)
      let forward = headings[owner]
      var melee: seq[Unit]
      var enemyBows = false
      for foe in foes:
        if foe.kind in {SoldierUnit, KnightUnit}: melee.add foe
        if foe.kind == ArcherUnit: enemyBows = true
      if soldiers.len > 0 and not screen[owner]:
        # Bows open the fight. Against melee they retreat through the reserve;
        # against bows the reserve advances past them as soon as they fire.
        screen[owner] = bows.len == 0 or healers.len > 0
        for bow in bows:
          if melee.len == 0 and bow.cooldown > 0: screen[owner] = true
          for threat in melee:
            if length(bow.body.pos - threat.body.pos) <= 3.25'fx:
              screen[owner] = true
      for kind in RankKinds:
        if ranks[owner][kind].len == 0: continue
        let anchor = center(ranks[owner][kind])
        let wrap = kind in {SoldierUnit, KnightUnit} and foes.len <= 5 and
          ranks[owner][kind].len >= max(foes.len + 2, foes.len * 2) and
          length(enemy - anchor) < 3.5'fx
        let post = case kind
          of SoldierUnit:
            if not screen[owner] and bows.len > 0: center(bows) - 1.5'fx * forward
            else: enemy - (if wrap: 0.9'fx else: 0.58'fx) * forward
          of ArcherUnit:
            let backed = soldiers.len > 0 and screen[owner] and
              dot(center(soldiers) - anchor, forward) > 0.5'fx
            # With opposing Archers covering the advance, hold the firing
            # line until the melee threat is close enough to force a retreat.
            let contested = soldiers.len == 0 and melee.len > 0 and enemyBows
            let distance = if backed or melee.len == 0: 3.55'fx
              elif contested: 3.5'fx
              else: 4'fx
            let gap = length(enemy - anchor)
            if contested and gap >= 2.4'fx and gap <= 4.15'fx: anchor
            else: enemy - distance * forward
          of KnightUnit:
            enemy + (if wrap: -0.65'fx else: 1.8'fx) * forward
          of ClericUnit:
            if soldiers.len > 0: center(soldiers) - 2.5'fx * forward
            elif bows.len > 0: center(bows) - 1.25'fx * forward
            else: enemy - 2.35'fx * forward
          else: anchor
        var goal = post
        # At the edge, slide the whole bow rank sideways along open ground.
        if kind == ArcherUnit and melee.len > 0 and length(enemy - anchor) < 3.0'fx:
          let edge = fixed(w.map.side - 3)
          if post.x < 4'fx or post.x > edge - 1'fx or post.y < 13'fx or post.y > edge - 1'fx:
            let side = if anchor.y > enemy.y: FixedOne else: -FixedOne
            goal = anchor + fixedVec2(FixedZero, side * 3'fx)
        w.moveRank(ranks[owner][kind], foes, goal, forward,
          swing = kind == SoldierUnit and screen[owner], wrap = wrap)
