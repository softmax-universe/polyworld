import
  std/strformat,
  fixxy,
  polyworld/[hashes, noises, pathing, rngs],
  content

const
  MaximumMapSide* = 4096'i32
  BoulderSide* = 2'i32
  StepOffsets* = [
    (0'i32, -1'i32), (1'i32, -1'i32), (1'i32, 0'i32), (1'i32, 1'i32),
    (0'i32, 1'i32), (-1'i32, 1'i32), (-1'i32, 0'i32), (-1'i32, -1'i32)
  ]
  HallFootprint = BuildingTable[TownHallBuilding].footprint
  MineFootprint = BuildingTable[GoldMineBuilding].footprint
  CentralMineGold = 12_000'i32
  CentralMineRadius = 20'i32
  BattleRiverSurface = -2'i16
  BattleRoadWidth = 5'i32
  FieldApproachWidth = 8'i32

type
  LvdError* = object of CatchableError
  MapLayout* = enum
    SpokeLayout, RandomLayout, NvnLayout = "NvN"
  MapSettings* = object
    layout*: MapLayout = SpokeLayout
    size*: int32 = DefaultMapSize
      ## Baseline side length for two players, grown to preserve spacing.
    expansions*: int32 = 2
    minDistance*: int32 = DefaultSpawnDistance
  NodeKind* = enum
    SpawnNode, ExpansionNode, CentralExpansionNode
  MapNode* = object
    kind*: NodeKind
    player*: int32
    centre*: Tile2
    parent*: int32
      ## Spawn node index for personal expansions, or -1 for central roads.
  MineSpot* = object
    id*: int32
    origin*: Tile2
    gold*: int32
  MapData* = object
    seed*, side*: int32
    playableHeight: int32
      ## A rectangular battlefield can use the existing square grid stride.
    settings*: MapSettings
    teams*: seq[int32]
    nodes*: seq[MapNode]
    terrain*: seq[QuadLayer]
      ## Terrain geometry used by pathing and the renderer.
    passable*, kinds*: seq[uint8]
    heights*, treeWood*: seq[int16]
    forestRocks*: seq[int32]
    boulders*: seq[int32]
      ## Northwest tile of each solid BoulderSide-square footprint.
    mines*: seq[MineSpot]
    hallOrigin*: seq[Tile2]
    centralHallOrigin*: Tile2
    hash*: uint64

proc layoutLabel*(layout: MapLayout): string =
  ## Keeps the lobby name independent of serialized layout identifiers.
  case layout
  of SpokeLayout: "Spokes"
  of RandomLayout: "Random"
  of NvnLayout: "Battle Map"

proc height*(map: MapData): int32 {.inline.} =
  if map.playableHeight > 0: map.playableHeight else: map.side

proc topRow*(map: MapData): int32 {.inline.} =
  (map.side - map.height) div 2

proc validate*(settings: MapSettings, players: int) =
  ## Rejects invalid settings before sizing or allocating terrain.
  if players < 1:
    raise newException(LvdError, "A match needs at least one player.")
  if settings.size < 32 or settings.size > MaximumMapSide:
    raise newException(LvdError, "Map size must be between 32 and 4096.")
  if settings.expansions < 0 or
    int64(players) * (int64(settings.expansions) + 1) + 1 >
      LastMineId - FirstMineId + 1:
      raise newException(LvdError, "Invalid expansion count for this roster.")
  if settings.minDistance < 1 or settings.minDistance > MaximumMapSide:
    raise newException(LvdError, "Minimum spawn distance must be 1 .. 4096.")

proc inGrid*(map: MapData, x, y: int32): bool {.inline.} =
  ## Checks coordinates against this map's actual dimensions.
  if x < 0 or x >= map.side or y < 0 or y >= map.side:
    return false
  if map.playableHeight == 0:
    return true
  let top = map.topRow
  y >= top and y < top + map.playableHeight

proc inGrid*(map: MapData, tile: Tile2): bool =
  ## Checks a tile against this map's actual dimensions.
  map.inGrid(int32(tile.x), int32(tile.y))

proc tileIndex*(map: MapData, x, y: int32): int32 =
  ## Returns a row-major index using this map's stride.
  y * map.side + x

proc tileIndex*(map: MapData, tile: Tile2): int32 =
  ## Returns a row-major index for a tile on this map.
  map.tileIndex(int32(tile.x), int32(tile.y))

proc buildableTerrain*(map: MapData, index: int32): bool {.inline.} =
  ## A shallow river is walkable, but a foundation needs dry ground.
  map.passable[index] == 1 and map.kinds[index] != uint8(MarshTile)

proc distanceSquared(first, second: Tile2): int64 =
  ## Measures separation without floating point or square roots.
  let
    dx = int64(first.x) - int64(second.x)
    dy = int64(first.y) - int64(second.y)
  dx * dx + dy * dy

proc ringPoint(centre: Tile2, radius: int32, angle: Fixed): Tile2 =
  ## Places one point on a deterministic fixed-point ring.
  let offset = direction(angle) * fixed(radius)
  tile2(int32(centre.x) + toInt(round(offset.x)),
    int32(centre.y) + toInt(round(offset.y)))

proc mineOrigin(node: MapNode): Tile2 =
  ## Keeps node placement and mine footprints in the same tile coordinates.
  tile2(int32(node.centre.x) + (if node.kind == SpawnNode: 7 else: -1),
    int32(node.centre.y) - 1)

proc footprintsNear(a: Tile2, first: Footprint, b: Tile2, second: Footprint,
    gap: int32): bool =
  ## Tests overlap after allowing the requested number of clear tiles.
  int32(a.x) < int32(b.x) + second.width + gap and
    int32(a.x) + first.width + gap > int32(b.x) and
    int32(a.y) < int32(b.y) + second.depth + gap and
    int32(a.y) + first.depth + gap > int32(b.y)

proc centralHallSite(map: MapData, mine: Tile2): Tile2 =
  ## Finds an open footprint at the legal mining distance, preferring the hub side.
  result = tile2(-1, -1)
  let
    hub = tile2(map.side div 2, map.side div 2)
    gap = GeneratedMineGap
    offsets = [(0'i32, -HallFootprint.depth - gap), (MineFootprint.width + gap, 0'i32),
      (0'i32, MineFootprint.depth + gap), (-HallFootprint.width - gap, 0'i32)]
  var bestDistance = high(int64)
  for (dx, dy) in offsets:
    let
      x = int32(mine.x) + dx
      y = int32(mine.y) + dy
      site = tile2(x, y)
      distance = distanceSquared(site, hub)
    if x < 2 or y < 2 or x + HallFootprint.width > map.side - 2 or
        y + HallFootprint.depth > map.side - 2 or distance >= bestDistance:
      continue
    var fits = true
    for hall in map.hallOrigin:
      if footprintsNear(site, HallFootprint, hall, HallFootprint, 2):
        fits = false
        break
    if not fits: continue
    for node in map.nodes:
      if footprintsNear(site, HallFootprint, node.mineOrigin, MineFootprint, gap):
        fits = false
        break
    if fits:
      result = site
      bestDistance = distance

proc placeNodes(seed: int32, players: int, settings: MapSettings): MapData =
  ## Places spawn clusters with bounded random retries and automatic growth.
  settings.validate(players)
  let
    expansionRadius = max(18'i32, settings.expansions * 3)
    margin = 12'i32
    spacing = max(settings.minDistance, margin * 2 + 2)
    scaledArea = int64(settings.size) * settings.size * max(players, 2) div 2
  var side = int32(integerSqrt(scaledArea))
  if int64(side) * side < scaledArea:
    inc side
  side = max(side, margin * 2 + 1)
  if side > MaximumMapSide:
    raise newException(LvdError, "Roster requires more than 4096 tiles.")
  if settings.layout == SpokeLayout and players > 1:
    let
      angle = Fixed(int32(int64(int32(FixedPi)) div players))
      sine = int64(int32(sin(angle)))
      radius = (int64(spacing + 2) * 65536 + sine * 2 - 1) div
        (sine * 2)
    side = max(side, int32(radius * 2 + margin * 2 + 2))
  side += side mod 2
  var rng = initRng(seed, 0x9E3779B97F4A7C15'u64)
  for attempt in 0 ..< 16:
    if side > MaximumMapSide:
      raise newException(LvdError,
        "Roster and spacing require a map larger than 4096 tiles.")
    var spawns: seq[Tile2]
    let
      centre = tile2(side div 2, side div 2)
      radius = side div 2 - margin
      rotation = rng.below(int32(FixedTau))
      spokeJitter = int32(FixedTau) div int32(players) div 6
    for player in 0 ..< players:
      for trial in 0 ..< 512:
        let candidate =
          case settings.layout
          of SpokeLayout:
            if players == 1:
              centre
            else:
              let angle = rotation +
                int32(int64(int32(FixedTau)) * player div players) +
                rng.between(-spokeJitter, spokeJitter)
              ringPoint(
                centre,
                rng.between(radius * 4 div 5, radius),
                Fixed(angle)
              )
          of RandomLayout:
            tile2(
              rng.between(margin, side - margin - 1),
              rng.between(margin, side - margin - 1)
            )
          of NvnLayout:
            raise newException(LvdError, "Battle Map has separate spawn placement.")
        var separated = true
        for other in spawns:
          if distanceSquared(candidate, other) < int64(spacing) * spacing:
            separated = false
            break
        if separated:
          spawns.add candidate
          break
      if spawns.len != player + 1:
        break
    if spawns.len == players:
      result = MapData(seed: seed, side: side, settings: settings)
      proc expansionFits(candidate: Tile2, nodes: seq[MapNode]): bool =
        ## Keeps mines inside the map and clear of every starting structure.
        let
          x = int32(candidate.x)
          y = int32(candidate.y)
          origin = tile2(x - 1, y - 1)
        if x < 6 or y < 6 or x >= side - 6 or y >= side - 6:
          return false
        for spawn in spawns:
          if distanceSquared(candidate, spawn) < 14 * 14:
            return false
          if footprintsNear(origin, MineFootprint,
            tile2(
              int32(spawn.x) - HallFootprint.width div 2,
              int32(spawn.y) - HallFootprint.depth div 2
            ),
            HallFootprint, 2
          ) or footprintsNear(origin, MineFootprint,
            tile2(int32(spawn.x) + 7, int32(spawn.y) - 1),
            MineFootprint, 2
          ):
            return false
        for node in nodes:
          if node.kind == ExpansionNode and footprintsNear(
            origin, MineFootprint, node.mineOrigin, MineFootprint, 2):
            return false
        true
      var placed = true
      for player, centre in spawns:
        let parent = int32(result.nodes.len)
        result.nodes.add MapNode(
          kind: SpawnNode, player: int32(player), centre: centre, parent: -1
        )
        result.hallOrigin.add tile2(
          int32(centre.x) - HallFootprint.width div 2,
          int32(centre.y) - HallFootprint.depth div 2
        )
        for i in 0 ..< settings.expansions:
          placed = false
          for trial in 0 ..< 512:
            let candidate = ringPoint(
              centre,
              rng.between(14, expansionRadius),
              Fixed(rng.below(int32(FixedTau)))
            )
            if expansionFits(candidate, result.nodes):
              result.nodes.add MapNode(
                kind: ExpansionNode,
                player: int32(player),
                centre: candidate,
                parent: parent
              )
              placed = true
              break
          if not placed:
            break
        if not placed:
          break
      if placed:
        # Keep the central mine separate from starting clusters and append it
        # after personal mines so their identifiers stay in the original order.
        for radius in 0'i32 .. CentralMineRadius:
          for dy in -radius .. radius:
            for dx in -radius .. radius:
              if max(abs(dx), abs(dy)) != radius: continue
              let candidate = tile2(int32(centre.x) + dx, int32(centre.y) + dy)
              if not expansionFits(candidate, result.nodes): continue
              let node = MapNode(kind: CentralExpansionNode, player: -1,
                centre: candidate, parent: -1)
              let site = result.centralHallSite(node.mineOrigin)
              if site.x < 0: continue
              result.centralHallOrigin = site
              result.nodes.add node
              return
    side += max(16'i32, side div 4)
    side += side mod 2
  raise newException(LvdError, "Could not place separated spawn zones.")

proc nvnDimensions(players: int, settings: MapSettings): tuple[side, height: int32] =
  ## Leaves room for mine clusters, forest bands, and paths between lanes.
  let
    pitch = max(46'i64, int64(settings.minDistance) + 1)
    height = pitch * ((int64(players) + 1) div 2)
    side = max(max(180'i64, int64(settings.size)),
      max(height + 24, int64(settings.minDistance) + 46))
    evenSide = side + side mod 2
    evenHeight = height + height mod 2
  if evenSide > MaximumMapSide:
    raise newException(LvdError, "Battle Map lanes and spacing require a map wider than 4096 tiles.")
  (int32(evenSide), int32(evenHeight))

type NvnTerrainPlan = object
  clearings: seq[tuple[centre: Tile2, radius: int32]]
  paths: seq[tuple[first, second: Tile2, width: int32]]
  fronts: seq[tuple[row, left, right: int32]]

proc placeNvnNodes(seed: int32, players: int, settings: MapSettings,
    teams: openArray[int32], plan: var NvnTerrainPlan): MapData =
  ## Uses one lane per opposing pair. Seats retain their simulation IDs.
  let teamError = "Battle Map needs two teams with the same number of players."
  if players mod 2 != 0 or teams.len notin [0, players]:
    raise newException(LvdError, teamError)
  var sides: array[2, seq[int]]
  var map = MapData(seed: seed, settings: settings,
    hallOrigin: newSeq[Tile2](players))
  for player in 0 ..< players:
    let team = if teams.len == 0: int32(player mod 2) else: teams[player]
    map.teams.add team
    sides[ord(team != map.teams[0])].add player
  if sides[0].len != sides[1].len:
    raise newException(LvdError, teamError)
  let opposingTeam = map.teams[sides[1][0]]
  for player in sides[1]:
    if map.teams[player] != opposingTeam:
      raise newException(LvdError, teamError)

  (map.side, map.playableHeight) = nvnDimensions(players, settings)
  let
    side = map.side
    middle = side div 2
    lanePitch = map.height div int32(sides[0].len)
    homeJitter = min(5'i32, (lanePitch - settings.minDistance) div 2)
  var
    rng = initRng(seed, 0x713AC3E5744B80FF'u64)
    previous: array[2, tuple[home, outer: Tile2]]

  proc addMine(kind: NodeKind, player: int32, centre, origin: Tile2, parent: int32) =
    map.nodes.add MapNode(kind: kind, player: player, centre: centre, parent: parent)
    map.mines.add MineSpot(id: FirstMineId + int32(map.mines.len), origin: origin,
      gold: case kind
        of SpawnNode: MainMineGold
        of ExpansionNode: ExpansionMineGold
        of CentralExpansionNode: CentralMineGold)

  for lane in 0 ..< sides[0].len:
    let
      row = map.topRow + lanePitch * int32(lane) + lanePitch div 2
      home = 17 + rng.between(-3, 4)
      outer = 43 + (side - 180) div 9 + rng.between(-4, 5)
      natural = max(outer + 22, 66 + (side - 180) div 3 + rng.between(-4, 5))
      shared = tile2(middle + rng.between(-5, 5), row + rng.between(-7, 7))
      left = [tile2(home, row + rng.between(-homeJitter, homeJitter)),
        tile2(outer, row + rng.between(-8, 8)), tile2(natural, row + rng.between(-9, 9))]
      mineTilt = rng.between(-3, 3)
    plan.fronts.add (row, natural - 7, side - 1 - natural + 7)
    for flank in 0 .. 1:
      var zones = left
      if flank == 1:
        for zone in zones.mitems:
          zone = tile2(side - 1 - zone.x.int32, 2 * row - zone.y.int32)
      let
        player = sides[flank][lane]
        homeCentre = zones[0]
        hallX = home - HallFootprint.width div 2
        mainMineX = home + HallFootprint.width div 2 + GeneratedMineGap
        parent = int32(map.nodes.len)
      map.hallOrigin[player] = tile2(
        if flank == 0: hallX else: side - hallX - HallFootprint.width,
        homeCentre.y.int32 - HallFootprint.depth div 2)
      addMine(SpawnNode, int32(player), homeCentre,
        tile2(if flank == 0: mainMineX else: side - mainMineX - MineFootprint.width,
          homeCentre.y.int32 - 1), -1)
      for zone in [zones[1], zones[2]]:
        for direction in [-1'i32, 1'i32]:
          let centre = tile2(zone.x.int32 + direction * mineTilt,
            zone.y.int32 + direction * 6)
          addMine(ExpansionNode, int32(player), centre,
            tile2(centre.x.int32 - 1, centre.y.int32 - 1), parent)
      plan.clearings.add (homeCentre, 13'i32)
      plan.clearings.add (zones[1], 10'i32)
      plan.clearings.add (zones[2], 11'i32)
      plan.paths.add (zones[0], zones[1], BattleRoadWidth)
      plan.paths.add (zones[1], zones[2], FieldApproachWidth)
      if lane > 0:
        plan.paths.add (previous[flank].home, zones[1], BattleRoadWidth)
        plan.paths.add (previous[flank].outer, zones[0], BattleRoadWidth)
      previous[flank] = (zones[0], zones[1])
    addMine(CentralExpansionNode, -1, shared,
      tile2(shared.x.int32 - 1, shared.y.int32 - 1), -1)
    plan.clearings.add (shared, 13'i32)
    if lane == sides[0].len div 2:
      map.centralHallOrigin = tile2(shared.x.int32 - HallFootprint.width div 2,
        shared.y.int32 - 1 + MineFootprint.depth + GeneratedMineGap)
  map

proc generatedMapSide*(seed: int32, players: int, settings: MapSettings): int32 =
  ## Runs the exact seeded placement/growth pass without allocating cell grids.
  ## Keep sizing shared with generateMap, including expansion placement retries.
  if settings.layout == NvnLayout:
    settings.validate(players)
    return nvnDimensions(players, settings).side
  placeNodes(seed, players, settings).side

proc mapProblem*(map: MapData): string =
  ## Checks footprints, opening space, resources, and connected approaches.
  if map.side < 1 or map.side > MaximumMapSide or map.hallOrigin.len == 0:
    return "Invalid map dimensions or roster."
  let cells = int(map.side * map.side)
  if map.passable.len != cells or map.kinds.len != cells or
    map.heights.len != cells or map.treeWood.len != cells:
      return "Map grids do not match its dimensions."
  let nvn = map.settings.layout == NvnLayout
  let expectedMines = if nvn: map.hallOrigin.len div 2 * 11
    else: map.hallOrigin.len * (map.settings.expansions + 1) + 1
  if map.nodes.len == 0 or map.nodes.len != expectedMines or map.mines.len != expectedMines or
      map.nodes[^1].kind != CentralExpansionNode:
    if nvn:
      return "Each Battle Map lane must have ten personal mines and one contested mine."
    return "Map must have one main mine and N expansions per player plus a central mine."
  var occupied = newSeq[bool](cells)
  proc reserve(origin: Tile2, size: Footprint): bool =
    ## Checks and reserves an open, nonoverlapping structure footprint.
    for y in int32(origin.y) ..< int32(origin.y) + size.depth:
      for x in int32(origin.x) ..< int32(origin.x) + size.width:
        if not map.inGrid(x, y):
          return false
        let index = map.tileIndex(x, y)
        if occupied[index] or map.passable[index] == 0 or
          map.treeWood[index] > 0:
            return false
        occupied[index] = true
    true
  for hall in map.hallOrigin:
    if not reserve(hall, HallFootprint):
      return "Town hall overlaps blocked terrain or another structure."
  for i, mine in map.mines:
    if mine.id != FirstMineId + int32(i) or mine.gold <= 0 or
      not reserve(mine.origin, MineFootprint):
        return "Invalid or obstructed gold mine."
  proc open(x, y: int32): bool =
    ## Includes terrain, forests, and starting structures in connectivity.
    if not map.inGrid(x, y):
      return false
    let index = map.tileIndex(x, y)
    map.passable[index] == 1 and map.treeWood[index] == 0 and
      not occupied[index]
  proc approach(origin: Tile2, size: Footprint): Tile2 =
    ## Finds a free tile touching a structure.
    for y in int32(origin.y) - 1 .. int32(origin.y) + size.depth:
      for x in int32(origin.x) - 1 .. int32(origin.x) + size.width:
        if open(x, y):
          return tile2(x, y)
    tile2(-1, -1)
  let start = approach(map.hallOrigin[0], HallFootprint)
  if not map.inGrid(start):
    return "Starting town is blocked."
  var
    reached = newSeq[bool](cells)
    frontier = @[start]
  reached[map.tileIndex(start)] = true
  while frontier.len > 0:
    let tile = frontier.pop()
    for (dx, dy) in [(1'i32, 0'i32), (-1'i32, 0'i32),
      (0'i32, 1'i32), (0'i32, -1'i32)]:
        let
          x = int32(tile.x) + dx
          y = int32(tile.y) + dy
        if open(x, y) and not reached[map.tileIndex(x, y)]:
          reached[map.tileIndex(x, y)] = true
          frontier.add tile2(x, y)
  if nvn:
    for y in map.topRow ..< map.topRow + map.height:
      for x in 0 ..< map.side:
        if open(x, y) and not reached[map.tileIndex(x, y)]:
          return "A Battle Map clearing is disconnected from the path network."
  for player, hall in map.hallOrigin:
    let tile = approach(hall, HallFootprint)
    if not map.inGrid(tile) or not reached[map.tileIndex(tile)]:
      return &"Player {player} cannot reach the other towns."
    var
      free = 0
      wood = 0
    for y in int32(hall.y) - 22 .. int32(hall.y) + 22:
      for x in int32(hall.x) - 22 .. int32(hall.x) + 22:
        if not map.inGrid(x, y):
          continue
        if map.treeWood[map.tileIndex(x, y)] > 0:
          inc wood
        if x >= int32(hall.x) - 2 and
          x < int32(hall.x) + HallFootprint.width + 2 and
          y >= int32(hall.y) - 2 and
          y < int32(hall.y) + HallFootprint.depth + 2 and open(x, y):
            inc free
    if free < StartingPeons or wood < 40:
      return &"Player {player} lacks opening space or nearby wood."
  for mine in map.mines:
    let tile = approach(mine.origin, MineFootprint)
    if not map.inGrid(tile) or not reached[map.tileIndex(tile)]:
      return "Expansion mine is unreachable."
    if footprintsNear(map.centralHallOrigin, HallFootprint, mine.origin,
        MineFootprint, GeneratedMineGap):
      return "Central expansion hall site is too close to a gold mine."
  for y in int32(map.centralHallOrigin.y) ..< int32(map.centralHallOrigin.y) + HallFootprint.depth:
    for x in int32(map.centralHallOrigin.x) ..< int32(map.centralHallOrigin.x) + HallFootprint.width:
      if not open(x, y) or not reached[map.tileIndex(x, y)]:
        return "Central expansion hall site is blocked or unreachable."
  var spawns: seq[Tile2]
  for node in map.nodes:
    if node.kind == SpawnNode:
      for other in spawns:
        if distanceSquared(node.centre, other) <
          int64(map.settings.minDistance) * map.settings.minDistance:
            return "Spawn zones violate the minimum distance."
      spawns.add node.centre

proc validateMap*(map: MapData) =
  ## Reports an invalid map even when assertions are disabled.
  let problem = map.mapProblem()
  if problem.len > 0:
    raise newException(LvdError, &"Seed {map.seed}: {problem}")

proc placeBoulder(map: var MapData, ground: var QuadLayer, anchor: int32) =
  ## Marks every tile beneath a single immovable RockGen model.
  map.boulders.add anchor
  for dy in 0'i32 ..< BoulderSide:
    for dx in 0'i32 ..< BoulderSide:
      let index = anchor + dy * map.side + dx
      map.treeWood[index] = 0
      map.passable[index] = 0
      map.kinds[index] = uint8(RockTile)
      ground.tiles[index].kind = RockTile
      ground.tiles[index].impassable = true

proc scatterBoulders(map: var MapData, ground: var QuadLayer, roads: openArray[bool]) =
  ## Replaces existing brush with solid rocks, favoring forest along roads.
  var rng = initRng(map.seed, 0x424F554C44455253'u64)
  for y in map.topRow + 1 ..< map.topRow + map.height - BoulderSide:
    for x in 1'i32 ..< map.side - BoulderSide:
      let anchor = map.tileIndex(x, y)
      let footprint = [anchor, anchor + 1, anchor + map.side, anchor + map.side + 1]
      if map.treeWood[footprint[0]] == 0 or map.treeWood[footprint[1]] == 0 or
          map.treeWood[footprint[2]] == 0 or map.treeWood[footprint[3]] == 0:
        continue
      var besideRoad, besideRock: bool
      for row in y - 1 .. y + BoulderSide:
        for col in x - 1 .. x + BoulderSide:
          let index = map.tileIndex(col, row)
          besideRoad = besideRoad or roads[index]
          besideRock = besideRock or map.kinds[index] == uint8(RockTile)
      if besideRock or rng.below(if besideRoad: 4 else: 19) != 0:
        continue
      map.placeBoulder(ground, anchor)

proc frontClumpFits(map: MapData, origin: Tile2, size: Footprint): bool =
  ## Keeps clumps apart and leaves a clear route around each footprint.
  const WalkGap = 3'i32
  for y in origin.y.int32 - WalkGap ..< origin.y.int32 + size.depth + WalkGap:
    for x in origin.x.int32 - WalkGap ..< origin.x.int32 + size.width + WalkGap:
      if not map.inGrid(x, y): return false
      let index = map.tileIndex(x, y)
      if map.kinds[index] != uint8(GrassTile) or map.passable[index] == 0:
        return false
  for mine in map.mines:
    if footprintsNear(origin, size, mine.origin, MineFootprint, GeneratedMineGap):
      return false
  not footprintsNear(origin, size, map.centralHallOrigin, HallFootprint, WalkGap)

proc scatterFrontClumps(map: var MapData, ground: var QuadLayer, plan: NvnTerrainPlan) =
  ## Adds small, separate obstacles across the otherwise open forward field.
  var
    rng = initRng(map.seed, 0x46524F4E54434C55'u64)
    left = plan.fronts[0].left
    right = plan.fronts[0].right
  for front in plan.fronts:
    left = min(left, front.left)
    right = max(right, front.right)
  let
    firstRow = plan.fronts[0].row - 11
    lastRow = plan.fronts[^1].row + 11
    firstKind = rng.below(2)
    initialGroups = 3 * plan.fronts.len
    treeGroups = (initialGroups + 1 - firstKind.int) div 2
    # Keep the original tree clumps and add four more batches of rock clumps.
    extraRockGroups = 4 * (initialGroups - treeGroups)
  const RockSpan = 2 * BoulderSide
  for group in 0 ..< initialGroups + extraRockGroups:
    let trees = group < initialGroups and (group.int32 + firstKind) mod 2 == 0
    for attempt in 0 ..< 80:
      let
        x = rng.between(left + 6, right - 6)
        y = rng.between(firstRow, lastRow)
      if trees:
        let
          radiusX = rng.between(2, 3)
          radiusY = rng.between(2, 4)
          drift = rng.between(-1, 1)
          reach = radiusX + abs(drift) * (radiusY div 2)
          origin = tile2(x - reach, y - radiusY)
        if not map.frontClumpFits(origin, (2 * reach + 1, 2 * radiusY + 1)):
          continue
        for dy in -radiusY .. radiusY:
          let
            halfWidth = radiusX - abs(dy) * radiusX div radiusY
            middle = x + drift * dy div 2
          for col in middle - halfWidth .. middle + halfWidth:
            let index = map.tileIndex(col, y + dy)
            map.treeWood[index] = WoodPerTree
            map.kinds[index] = uint8(TreeTile)
            ground.tiles[index].kind = TreeTile
      else:
        let origin = tile2(x - BoulderSide, y - BoulderSide)
        if not map.frontClumpFits(origin, (RockSpan, RockSpan)):
          continue
        # Three boulders make a compact cluster with a different open corner.
        let missing = rng.below(4)
        for corner in 0'i32 ..< 4:
          if corner != missing:
            let anchor = map.tileIndex(origin.x.int32 + (corner mod 2) * BoulderSide,
              origin.y.int32 + (corner div 2) * BoulderSide)
            map.placeBoulder(ground, anchor)
      break

proc carveBattleRiver(map: MapData, plan: NvnTerrainPlan,
    corners: var seq[int16], clear: var seq[bool]): QuadLayer =
  ## Cuts a walkable channel and leaves the contested expansion sites dry.
  const
    Scale = MapBlendScale
    BendLength = 12'i32
    MaxBankClearing = 8'i32
    Surface = [BattleRiverSurface, BattleRiverSurface,
      BattleRiverSurface, BattleRiverSurface]
  let
    middle = map.side div 2
    top = map.topRow
    bottom = top + map.height - 1
    stride = map.side + 1
  var rows = newSeq[tuple[center, halfWidth: int32]](map.height + 1)
  for i, row in rows.mpairs:
    let y = top + int32(i)
    row.center = middle * Scale +
      4 * valueNoise(map.seed, 0x5451D0024E14A12B'u64, 0, y.int, 26)
    row.halfWidth = 4 * Scale +
      valueNoise(map.seed, 0x0B2E6E3235D59583'u64, 0, y.int, 18)

  proc makeRoom(origin: Tile2, footprint: Footprint, bendRight: bool) =
    ## Blends the bend into the approach and leaves the whole apron above water.
    let
      north = origin.y.int32 - 2
      south = origin.y.int32 + footprint.depth + 2
    for y in max(top, north - BendLength) .. min(bottom + 1, south + BendLength):
      let
        distance = abs(y - clamp(y, north, south))
        weight = smoothstep((BendLength - distance) * Scale div BendLength)
        halfWidth = rows[y - top].halfWidth
        target = if bendRight:
          (origin.x.int32 + footprint.width + 4) * Scale + halfWidth
        else:
          (origin.x.int32 - 4) * Scale - halfWidth
      var center = addr rows[y - top].center
      let limit = blendHeight(center[], target, weight)
      center[] = if bendRight: max(center[], limit) else: min(center[], limit)

  for i, node in map.nodes:
    if node.kind != CentralExpansionNode: continue
    let bendRight = node.centre.x.int32 <= middle
    makeRoom(map.mines[i].origin, MineFootprint, bendRight)
    if map.centralHallOrigin.y.int32 ==
        map.mines[i].origin.y.int32 + MineFootprint.depth + GeneratedMineGap:
      makeRoom(map.centralHallOrigin, HallFootprint, bendRight)

  var
    firstX = map.side
    lastX = 0'i32
  for row in rows:
    firstX = min(firstX, (row.center - row.halfWidth) div Scale - MaxBankClearing)
    lastX = max(lastX, (row.center + row.halfWidth) div Scale + MaxBankClearing)
  let width = lastX - firstX + 1
  result = QuadLayer(water: true, originX: GridTiles div 2 - middle + firstX,
    originZ: GridTiles div 2 - middle + top, width: width, depth: map.height,
    tiles: newSeq[Tile](width * map.height))

  for y in top .. bottom + 1:
    let row = rows[y - top]
    for x in firstX .. lastX + 1:
      let
        index = y * stride + x
        shoreDistance = abs(x * Scale - row.center) - row.halfWidth
      if shoreDistance <= 0:
        corners[index] = BattleRiverSurface + int16(max(-2'i64,
          roundDivision(shoreDistance, Scale div 2)))
      elif shoreDistance < Scale:
        corners[index] = int16(blendHeight(BattleRiverSurface, 0, shoreDistance))
      elif shoreDistance < 3 * Scale:
        corners[index] = int16(blendHeight(0, corners[index],
          smoothstep((shoreDistance - Scale) div 2)))

  for y in top .. bottom:
    let
      row = rows[y - top]
      next = rows[y - top + 1]
      beyondField = max(plan.fronts[0].row - 11 - y, y - plan.fronts[^1].row - 11)
      bankClearing = 2 + clamp(beyondField, 0'i32, MaxBankClearing - 2)
    for x in firstX .. lastX:
      let
        corner = y * stride + x
        north = min(abs(x * Scale - row.center),
          abs((x + 1) * Scale - row.center)) - row.halfWidth
        south = min(abs(x * Scale - next.center),
          abs((x + 1) * Scale - next.center)) - next.halfWidth
        shoreDistance = min(north, south)
      if shoreDistance <= bankClearing * Scale and y != top and y != bottom:
        clear[map.tileIndex(x, y)] = true
      if shoreDistance < 0 and min([corners[corner], corners[corner + 1],
          corners[corner + stride], corners[corner + stride + 1]]) < BattleRiverSurface:
        result.tiles[(y - top) * width + x - firstX] = Tile(flags: TileExists,
          tops: Surface, bottoms: Surface)

proc generateMap*(
  seed: int32, players = DefaultPlayerCount, settings = MapSettings(),
  teams: openArray[int32] = []
): MapData =
  ## Builds terrain around a connected graph of spawn and expansion nodes.
  let nvn = settings.layout == NvnLayout
  var plan: NvnTerrainPlan
  if nvn: settings.validate(players)
  var map = if nvn: placeNvnNodes(seed, players, settings, teams, plan)
    else: placeNodes(seed, players, settings)
  let
    side = map.side
    cells = int(side * side)
    top = map.topRow
    bottom = top + map.height - 1
  var
    clear = newSeq[bool](cells)
    paths = if nvn: newSeq[bool](cells) else: @[]
    roadRng = initRng(seed, 0xC6BC279692B5CC83'u64)
  proc clearing(centre: Tile2, radius: int32) =
    ## Opens a zone around a node. NvN clearings have irregular forest edges.
    for y in max(top + 1, int32(centre.y) - radius) ..
      min(bottom - 1, int32(centre.y) + radius):
        let
          dy = abs(y - int32(centre.y))
          # Every row reaches the clearing's spine, including the rough edges.
          variation = if nvn:
            abs(valueNoise(seed, 0x85E6D15C1F042BB9'u64,
              int(min(centre.x.int32, side - 1 - centre.x.int32)), int(y), 5)) div
              (MapBlendScale div 2)
            else: 0
        for x in max(1'i32, int32(centre.x) - radius) ..
          min(side - 2, int32(centre.x) + radius):
            if nvn:
              let dx = abs(x - int32(centre.x))
              if max(dx, dy) + min(dx, dy) div 2 > radius + variation:
                continue
            clear[map.tileIndex(x, y)] = true
  proc connect(first, second: Tile2, width = 7'i32) =
    ## Carves a gently winding road that meets both nodes without a kink.
    if first == second:
      return
    let
      dx = int32(second.x) - int32(first.x)
      dy = int32(second.y) - int32(first.y)
      # Mirror the extra half-tile of an even-width road across opposing flanks.
      lower = if dx < 0: width div 2 else: (width - 1) div 2
      upper = width - 1 - lower
      steps = chebyshev(first, second)
      length = int32(integerSqrt(distanceSquared(first, second)))
      amplitude = if nvn: clamp(length div 5, 4'i32, 9'i32)
        else: clamp(length div 8, 3'i32, 8'i32)
      wavelength = if nvn: roadRng.between(22, 40) else: roadRng.between(32, 56)
      stream = roadRng.next()
      taper = max(1'i32, min(16'i32, steps div 2))
      divisor = int64(length) * MapBlendScale * MapBlendScale
    for i in 0 .. steps:
      let
        envelope = smoothstep(min(i, steps - i) * MapBlendScale div taper)
        bend = int64(valueNoise(seed, stream, int(i), 0, int(wavelength))) *
          amplitude * envelope
        x = int32(first.x) + int32(roundDivision(int64(dx) * i, steps)) -
          int32(roundDivision(int64(dy) * bend, divisor))
        y = int32(first.y) + int32(roundDivision(int64(dy) * i, steps)) +
          int32(roundDivision(int64(dx) * bend, divisor))
      for roadY in max(top + 1, y - lower) .. min(bottom - 1, y + upper):
        for roadX in max(1'i32, x - lower) .. min(side - 2, x + upper):
          let index = map.tileIndex(roadX, roadY)
          if nvn and not clear[index]: paths[index] = true
          clear[index] = true
  proc clearFront() =
    ## Opens one continuous field through the forward expansion clearings.
    let
      firstRow = plan.fronts[0].row
      lastRow = plan.fronts[^1].row
    var section = 0
    for y in max(top + 1, firstRow - 13) .. min(bottom - 1, lastRow + 13):
      while section < plan.fronts.high and y > plan.fronts[section + 1].row:
        inc section
      let
        first = plan.fronts[section]
        next = plan.fronts[min(section + 1, plan.fronts.high)]
        span = max(1'i32, next.row - first.row)
        progress = clamp(y - first.row, 0'i32, span)
        overhang = abs(y - clamp(y, firstRow, lastRow))
        taper = overhang * overhang div 9
        curve = valueNoise(seed, 0x589965CC75374CC3'u64, 0, y.int, 12) * 4 div MapBlendScale
        left = first.left + int32(roundDivision(int64(next.left - first.left) * progress, span))
        right = first.right + int32(roundDivision(int64(next.right - first.right) * progress, span))
      for x in left + taper + curve .. right - taper + curve:
        clear[map.tileIndex(x, y)] = true
  var groves: seq[bool]
  if nvn:
    for zone in plan.clearings:
      clearing(zone.centre, zone.radius)
    clearFront()
    for path in plan.paths:
      connect(path.first, path.second, path.width)
  else:
    let centre = tile2(side div 2, side div 2)
    # Leave a forest rim on the smallest maps after clearing the new site.
    clearing(centre, min(14'i32, side div 2 - 4))
    for node in map.nodes:
      clearing(node.centre, if node.kind == SpawnNode: 11 else: 5)
      connect(node.centre,
        if node.parent < 0: centre else: map.nodes[node.parent].centre)
      map.mines.add MineSpot(
        id: FirstMineId + int32(map.mines.len),
        origin: node.mineOrigin,
        gold: case node.kind
          of SpawnNode: MainMineGold
          of ExpansionNode: ExpansionMineGold
          of CentralExpansionNode: CentralMineGold
      )
    let expansionCentre = tile2(
      int32(map.centralHallOrigin.x) + HallFootprint.width div 2,
      int32(map.centralHallOrigin.y) + HallFootprint.depth div 2
    )
    connect(expansionCentre, map.nodes[^1].centre)
    clearing(expansionCentre, max(HallFootprint.width, HallFootprint.depth) div 2 + 2)
    groves = newSeq[bool](cells)
    for node in map.nodes:
      if node.kind != SpawnNode:
        continue
      for y in max(1'i32, int32(node.centre.y) - 19) ..
        min(side - 2, int32(node.centre.y) + 19):
          for x in max(1'i32, int32(node.centre.x) - 19) ..
            min(side - 2, int32(node.centre.x) + 19):
              if chebyshev(tile2(x, y), node.centre) >= 14:
                groves[map.tileIndex(x, y)] = true
  var corners = newSeq[int16](int((side + 1) * (side + 1)))
  for y in 0 .. side:
    for x in 0 .. side:
      corners[y * (side + 1) + x] = int16(
        valueNoise(seed, 0xA0761D6478BD642F'u64,
          int(if nvn: min(x, side - x) else: x), int(y), 16) *
          4 div MapBlendScale
      )
  let water = if nvn: carveBattleRiver(map, plan, corners, clear) else: nil
  var ground = QuadLayer(
    originX: GridTiles div 2 - int(side) div 2,
    originZ: GridTiles div 2 - int(side) div 2,
    width: side, depth: side, tiles: newSeq[Tile](cells)
  )
  map.passable = newSeq[uint8](cells)
  map.kinds = newSeq[uint8](cells)
  map.heights = newSeq[int16](cells)
  map.treeWood = newSeq[int16](cells)
  let riverStart = if water == nil: 0 else: water.originX - ground.originX
  for y in top .. bottom:
    for x in 0 ..< side:
      let
        index = map.tileIndex(x, y)
        corner = y * (side + 1) + x
        tops = [corners[corner], corners[corner + 1],
          corners[corner + side + 1], corners[corner + side + 2]]
        edge = x == 0 or y == top or x == side - 1 or y == bottom
      ground.tiles[index] = Tile(
        flags: TileExists or TileConnectedEast or TileConnectedSouth,
        kind: GrassTile,
        tops: tops
      )
      ground.tiles[index].impassable = edge
      map.passable[index] = uint8(not edge)
      map.heights[index] = int16(
        (int32(tops[0]) + tops[1] + tops[2] + tops[3]) div 4
      )
      let wooded = nvn or groves[index] or valueNoise(
        seed, 0xD1B54A32D192ED03'u64, int(x), int(y), 7
      ) > 160
      if clear[index]:
        if not nvn or paths[index]: ground.tiles[index].kind = RoadTile
      elif wooded and not edge:
        map.treeWood[index] = WoodPerTree
        ground.tiles[index].kind = TreeTile
      if water != nil and x in riverStart ..< riverStart + water.width and
          water.tiles[(y - top) * water.width + x - riverStart].exists:
        ground.tiles[index].kind = MarshTile
      map.kinds[index] = uint8(ground.tiles[index].kind)
  var forestTiles = 0
  for index in 0 ..< cells:
    if map.treeWood[index] > 0:
      inc forestTiles
      if not nvn and forestTiles mod 10 == 0:
        map.treeWood[index] = 0
        map.passable[index] = 0
        map.forestRocks.add int32(index)
        ground.tiles[index].kind = RockTile
        ground.tiles[index].impassable = true
    elif not clear[index] and map.passable[index] == 1:
      ground.tiles[index].kind = RockTile
    map.kinds[index] = uint8(ground.tiles[index].kind)
  if nvn:
    map.scatterBoulders(ground, paths)
    map.scatterFrontClumps(ground, plan)
  map.terrain = @[ground]
  if water != nil:
    map.terrain.add water
  installImmutableLayers(map.terrain)
  var hash = HashySeed
  hash.addHashy(seed)
  hash.addHashy(side)
  if nvn: hash.addHashy(map.height)
  hash.addHashy(settings.layout.ord)
  hash.addHashy(settings.size)
  hash.addHashy(settings.expansions)
  hash.addHashy(settings.minDistance)
  hash.addHashy(map.centralHallOrigin.x)
  hash.addHashy(map.centralHallOrigin.y)
  for node in map.nodes:
    hash.addHashy(node.kind.ord)
    hash.addHashy(node.player)
    hash.addHashy(node.centre.x)
    hash.addHashy(node.centre.y)
  for i in 0 ..< cells:
    hash.addHashy(map.passable[i])
    hash.addHashy(map.kinds[i])
    hash.addHashy(map.heights[i])
    hash.addHashy(map.treeWood[i])
  for mine in map.mines:
    hash.addHashy(mine.id)
    hash.addHashy(mine.origin.x)
    hash.addHashy(mine.origin.y)
    hash.addHashy(mine.gold)
  if water != nil:
    hash.addHashy(water.originX)
    hash.addHashy(water.width)
    for tile in water.tiles:
      hash.addHashy(tile.exists)
  map.hash = uint64(hash)
  map.validateMap()
  map
