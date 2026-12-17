import content, maps, sim

const
  ApproachRadius = 24'i32
  CrossSectionLimit = 6'i32
  CardinalSteps = [(1'i32, 0'i32), (0'i32, 1'i32),
    (-1'i32, 0'i32), (0'i32, -1'i32)]

proc towerSite*(w: World, player, builderId: int32,
    focus: Tile2): int32 =
  ## Finds a reachable tower site guarding a narrow section of the approach.
  result = -1
  var home: Building
  var towers: seq[Tile2]
  for structure in w.buildings:
    if structure.owner != player or structure.state == BuildingDying:
      continue
    if structure.kind == TownHallBuilding and
        structure.state == BuildingComplete and home.id == NoEntity:
      home = structure
    elif structure.kind == TowerBuilding:
      towers.add structure.origin
  if home.id == NoEntity:
    return
  let
    homeX = home.origin.x.int32 + home.footprint.width div 2
    homeY = home.origin.y.int32 + home.footprint.depth div 2
    left = max(0'i32, homeX - ApproachRadius)
    top = max(0'i32, homeY - ApproachRadius)
    right = min(w.map.side - 1, homeX + ApproachRadius)
    bottom = min(w.map.side - 1, homeY + ApproachRadius)
    width = right - left + 1
  proc localIndex(x, y: int32): int32 =
    ## Indexes the bounded search area around the town.
    (y - top) * width + x - left

  var
    previous = newSeq[int32](width * (bottom - top + 1))
    queue: seq[Tile2]
  let origin = tile2(homeX, homeY)
  for y in home.origin.y.int32 - 1 .. home.origin.y.int32 + home.footprint.depth:
    for x in home.origin.x.int32 - 1 .. home.origin.x.int32 + home.footprint.width:
      if w.knownTileOpen(player, x, y):
        previous[localIndex(x, y)] = -1
        queue.add tile2(x, y)

  var
    head = 0
    endpoint = NoTile
    bestDistance = int64.high
  while head < queue.len:
    let
      tile = queue[head]
      x = tile.x.int32
      y = tile.y.int32
      dx = int64(x) - focus.x.int64
      dy = int64(y) - focus.y.int64
      distance = dx * dx + dy * dy
    inc head
    if distance < bestDistance:
      bestDistance = distance
      endpoint = tile
    for (stepX, stepY) in CardinalSteps:
      let
        nextX = x + stepX
        nextY = y + stepY
      if nextX < left or nextX > right or nextY < top or nextY > bottom:
        continue
      let slot = localIndex(nextX, nextY)
      if previous[slot] == 0 and w.knownTileOpen(player, nextX, nextY):
        previous[slot] = localIndex(x, y) + 1
        queue.add tile2(nextX, nextY)
  if endpoint == NoTile:
    return

  var route: seq[Tile2]
  var slot = localIndex(endpoint.x.int32, endpoint.y.int32)
  while slot >= 0:
    route.add tile2(left + slot mod width, top + slot div width)
    slot = previous[slot] - 1

  let
    footprint = BuildingTable[TowerBuilding].footprint
    guardRange = towerUpgradeStats(GuardTowerUpgrade).rangeTiles
  var bestScore = int32.high
  for index in 2 ..< route.len - 2:
    let
      gate = route[index]
      depth = chebyshev(origin, gate)
      before = route[index + 2]
      after = route[index - 2]
    if depth notin 7'i32 .. 20'i32:
      continue
    let
      alongX = abs(after.x.int32 - before.x.int32) >=
        abs(after.y.int32 - before.y.int32)
      crossX = int32(not alongX)
      crossY = int32(alongX)
    var crossWidth = 1'i32
    for sign in [-1'i32, 1'i32]:
      for distance in 1'i32 .. CrossSectionLimit:
        if not w.knownTileOpen(player, gate.x.int32 + sign * distance * crossX,
            gate.y.int32 + sign * distance * crossY):
          break
        inc crossWidth

    for y in max(top, gate.y.int32 - guardRange) ..
        min(bottom - footprint.depth + 1, gate.y.int32 + guardRange):
      for x in max(left, gate.x.int32 - guardRange) ..
          min(right - footprint.width + 1, gate.x.int32 + guardRange):
        let site = tile2(x, y)
        if previous[localIndex(x, y)] == 0 or chebyshev(origin, site) < 6:
          continue
        var spacing = 0'i32
        for tower in towers:
          let distance = chebyshev(tower, site)
          if distance < 4:
            spacing = -1
            break
          spacing += abs(distance - 6)
        if spacing < 0:
          continue
        # Keep the route and an adjacent lane free of the entire footprint.
        var crossesRoute = false
        for tile in route:
          if tile.x.int32 in x - 1 .. x + footprint.width and
              tile.y.int32 in y - 1 .. y + footprint.depth:
            crossesRoute = true
            break
        if crossesRoute:
          continue
        let
          score = crossWidth * 16 + abs(depth - 12) * 2 +
            abs(chebyshev(gate, site) - 3) + spacing * 2
          index = w.map.tileIndex(x, y)
        if (score < bestScore or (score == bestScore and index < result)) and
            w.canPlace(player, TowerBuilding, x, y, builderId, planning = true):
          bestScore = score
          result = index
