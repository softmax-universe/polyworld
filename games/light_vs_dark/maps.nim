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
  RingHalfWidth = 10'i32
  RingBaseInset = 14'i32
  RingBaseRadius = 12'i32
  RingExpansionOutset = 7'i32
  RingExpansionRadius = 12'i32
  RingForestWidth = 7'i32
  RingMaxWave = 11'i32
  RingMargin = RingMaxWave + RingExpansionOutset + RingExpansionRadius +
    RingForestWidth + 2
  IslandHalfWidth = 8'i32
  IslandBaseInset = 10'i32
  IslandBaseRadius = 11'i32
  IslandExpansionOutset = 6'i32
  IslandExpansionRadius = 10'i32
  IslandForestWidth = 5'i32
  IslandMaxWave = 7'i32
  IslandMargin = IslandMaxWave + IslandExpansionOutset + IslandExpansionRadius +
    IslandForestWidth + 3
  IslandSeaLevel = -4'i16
  IslandSeabed = -18'i16
  ChokepointGateDepth = 5'i32
  ChokepointGateRadius = 7'i32
  ChokepointFieldInset = 8'i32
  ChokepointBaseRadius = 13'i32
  ChokepointExpansionRadius = 12'i32
  ChokepointForestWidth = 8'i32
  CompactChokepointRearMargin = 16'i32
  CompactChokepointMinRearX = 17'i32
  GoldRushRearDistance = 28'i32
  GoldRushRearMargin = 22'i32
  GoldRushBaseRadius = 13'i32
  GoldRushExpansionRadius = 12'i32
  GoldRushHubApron = 13'i32
  WaterGoldRushRearDistance = 12'i32
  WaterGoldRushRearMargin = 11'i32
  WaterGoldRushBaseRadius = 11'i32
  WaterGoldRushExpansionRadius = 9'i32
  WaterGoldRushHubApron = 10'i32
  WaterGoldRushWoodRadius = 17'i32
  MeadowHomeClearance = 11'i32
  MeadowExpansionClearance = 12'i32
  MeadowWoodRadius = 7'i32

type
  LvdError* = object of CatchableError
  MapLayout* = enum
    SpokeLayout, RandomLayout, NvnLayout = "NvN", RingLayout = "Ring",
    ChokepointLayout = "Chokepoint", IslandLayout = "Island",
    WoodlandChokepointLayout = "WoodlandChokepoint", GoldRushLayout = "GoldRush",
    MeadowLayout = "Meadow", CoastalIslandLayout = "CoastalIsland",
    CompactChokepointLayout = "CompactChokepoint", WaterGoldRushLayout = "WaterGoldRush",
    CompactMeadowLayout = "CompactMeadow"
  MapSettings* = object
    layout*: MapLayout = SpokeLayout
    size*: int32 = DefaultMapSize
      ## Baseline side length for two players, grown to preserve spacing.
    expansions*: int32 = 2
      ## Personal expansions per player for Spokes and Random.
    minDistance*: int32 = DefaultSpawnDistance
  NodeKind* = enum
    SpawnNode, ExpansionNode, CentralExpansionNode
  MapNode* = object
    kind*: NodeKind
    player*: int32
    centre*: Tile2
    parent*: int32
      ## Spawn node index for personal expansions, or -1 for other nodes.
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
  of RingLayout: "Ring"
  of ChokepointLayout: "Chokepoint (classic)"
  of WoodlandChokepointLayout: "Chokepoint (woodland)"
  of CompactChokepointLayout: "Chokepoint"
  of IslandLayout: "Island (classic)"
  of CoastalIslandLayout: "Island"
  of GoldRushLayout: "Gold Rush (classic)"
  of WaterGoldRushLayout: "Gold Rush"
  of MeadowLayout: "Meadow (classic)"
  of CompactMeadowLayout: "Meadow"

proc requiresEqualTeams*(layout: MapLayout): bool =
  layout in {NvnLayout, RingLayout, ChokepointLayout, IslandLayout,
    WoodlandChokepointLayout, GoldRushLayout, MeadowLayout, CoastalIslandLayout,
    CompactChokepointLayout, WaterGoldRushLayout, CompactMeadowLayout}

proc isIsland(layout: MapLayout): bool =
  layout in {IslandLayout, CoastalIslandLayout}

proc isWoodlandChokepoint(layout: MapLayout): bool =
  layout in {WoodlandChokepointLayout, CompactChokepointLayout}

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
  let
    mineLimit = LastMineId - FirstMineId + 1
    tooManyMines = case settings.layout
      of IslandLayout, WoodlandChokepointLayout, GoldRushLayout, CoastalIslandLayout,
          CompactChokepointLayout, WaterGoldRushLayout: players > mineLimit div 3
      of RingLayout, ChokepointLayout: players > mineLimit div 2
      of MeadowLayout, CompactMeadowLayout: players > (mineLimit - 1) div 2
      of SpokeLayout, RandomLayout, NvnLayout:
        int64(players) * (int64(settings.expansions) + 1) + 1 > mineLimit
  if settings.expansions < 0 or tooManyMines:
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
    for index, node in map.nodes:
      let mineOrigin = if map.mines.len == 0: node.mineOrigin else: map.mines[index].origin
      if footprintsNear(site, HallFootprint, mineOrigin, MineFootprint, gap):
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
          of NvnLayout, RingLayout, ChokepointLayout, IslandLayout,
              WoodlandChokepointLayout, GoldRushLayout, MeadowLayout, CoastalIslandLayout,
              CompactChokepointLayout, WaterGoldRushLayout, CompactMeadowLayout:
            raise newException(LvdError, settings.layout.layoutLabel & " has separate spawn placement.")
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

proc placeTeamSides(map: var MapData, players: int,
    teams: openArray[int32]): array[2, seq[int]] =
  ## Pairs opposite seats in roster order without changing their player IDs.
  let teamError = map.settings.layout.layoutLabel &
    " needs two teams with the same number of players."
  if players mod 2 != 0 or teams.len notin [0, players]:
    raise newException(LvdError, teamError)
  for player in 0 ..< players:
    let team = if teams.len == 0: int32(player mod 2) else: teams[player]
    map.teams.add team
    result[ord(team != map.teams[0])].add player
  if result[0].len != result[1].len:
    raise newException(LvdError, teamError)
  let opposingTeam = map.teams[result[1][0]]
  for player in result[1]:
    if map.teams[player] != opposingTeam:
      raise newException(LvdError, teamError)

proc placeNvnNodes(seed: int32, players: int, settings: MapSettings,
    teams: openArray[int32], plan: var NvnTerrainPlan): MapData =
  ## Uses one lane per opposing pair. Seats retain their simulation IDs.
  var map = MapData(seed: seed, settings: settings,
    hallOrigin: newSeq[Tile2](players))
  let sides = map.placeTeamSides(players, teams)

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

type RingPlan = object
  centre: Tile2
  radius, stepsPerInterval, broadWave, smallWave: int32
  intervals: int32
    ## Base-to-expansion intervals on the mirrored half arc.

proc chordPerRadius(players: int, layout: MapLayout): int64 =
  ## Fixed-point distance between adjacent seats on a circle of radius one.
  let
    seats = players + players mod 2
    angle = Fixed(int32(FixedPi) div int32(seats))
  result = 2 * int64(int32(sin(angle)))
  if result <= 0:
    raise newException(LvdError,
      layout.layoutLabel & " roster and spacing require a map wider than 4096 tiles.")

proc radiusForChord(spacing: int32, chord: int64): int64 =
  (int64(spacing) * int64(int32(fixed(1))) + chord - 1) div chord

proc ringSide(players: int, settings: MapSettings): int32 =
  ## Sets the minimum radius from the chord between adjacent spawn centres.
  let chord = chordPerRadius(players, settings.layout)
  let
    ringMinimum = 2 * (radiusForChord(max(56'i32, settings.minDistance + 4), chord) +
      RingBaseInset + RingMaxWave + RingMargin)
    minimum = if settings.layout.isIsland:
      # Aim for 80% of the old side, rounded to an even tile count.
      let
        compact = 2 * ((2 * ringMinimum + 2) div 5)
        spaced = 2 * (radiusForChord(settings.minDistance + 2, chord) +
          IslandBaseInset + IslandMaxWave + IslandMargin)
      max(compact, spaced)
    else: ringMinimum
    side = max(int64(settings.size + settings.size mod 2), minimum)
  if side > MaximumMapSide:
    raise newException(LvdError,
      settings.layout.layoutLabel & " roster and spacing require a map wider than 4096 tiles.")
  int32(side)

proc transpose(tile: Tile2): Tile2 {.inline.} =
  tile2(tile.y.int32, tile.x.int32)

proc ringSite(plan: RingPlan, step: int32, inset = 0'i32): Tile2 =
  ## Samples the half from northwest to southeast through the northeast.
  ## Cosines have zero slope on both ends, where the reflected halves meet.
  let
    lastStep = plan.intervals * plan.stepsPerInterval
    sweep = int32(roundDivision(int64(int32(FixedPi)) * step, lastStep))
    wave = fixed(plan.broadWave) * cos(Fixed(2 * sweep)) +
      fixed(plan.smallWave) * cos(Fixed(5 * sweep))
    radius = plan.radius + toInt(round(wave)) - inset
    angle = Fixed(sweep - 3 * int32(FixedPi) div 4)
    point = ringPoint(plan.centre, radius, angle)
  if step == 0 or step == lastStep: tile2(point.x.int32, point.x.int32)
  else: point

proc ringMainMine(home, road: Tile2): Tile2 =
  ## Points the mine toward the road. Eight-way offsets keep the whole Hall
  ## outside mining exclusion and the mine inside sight for both reflections.
  let
    dx = road.x.int32 - home.x.int32
    dy = road.y.int32 - home.y.int32
    xDirection = if dx < 0: -1'i32 else: 1'i32
    yDirection = if dy < 0: -1'i32 else: 1'i32
  if abs(dx) * 2 < abs(dy):
    tile2(home.x.int32, home.y.int32 + 8 * yDirection)
  elif abs(dy) * 2 < abs(dx):
    tile2(home.x.int32 + 8 * xDirection, home.y.int32)
  else:
    tile2(home.x.int32 + 6 * xDirection, home.y.int32 + 6 * yDirection)

proc centredMine(centre: Tile2, index, gold: int32): MineSpot =
  MineSpot(id: FirstMineId + index, origin: tile2(
    centre.x.int32 - MineFootprint.width div 2,
    centre.y.int32 - MineFootprint.depth div 2), gold: gold)

proc islandMinePair(centre, hub: Tile2): array[2, Tile2] =
  ## Places both deposits across a clearing, tangent to the main loop.
  let
    dx = centre.x.int32 - hub.x.int32
    dy = centre.y.int32 - hub.y.int32
    (offsetX, offsetY) =
      if abs(dx) * 2 < abs(dy): (4'i32, 0'i32)
      elif abs(dy) * 2 < abs(dx): (0'i32, 4'i32)
      elif (dx < 0) == (dy < 0): (3'i32, -3'i32)
      else: (3'i32, 3'i32)
    x = centre.x.int32
    y = centre.y.int32
  [tile2(x - offsetX, y - offsetY), tile2(x + offsetX, y + offsetY)]

proc placeRingNodes(seed: int32, players: int, settings: MapSettings,
    teams: openArray[int32], plan: var RingPlan): MapData =
  let
    island = settings.layout.isIsland
    side = ringSide(players, settings)
    baseInset = if island: IslandBaseInset else: RingBaseInset
    expansionOutset = if island: IslandExpansionOutset else: RingExpansionOutset
  var map = MapData(seed: seed, side: side, settings: settings,
    hallOrigin: newSeq[Tile2](players), nodes: newSeq[MapNode](players),
    mines: newSeq[MineSpot](players))
  let sides = map.placeTeamSides(players, teams)
  let
    middle = map.side div 2
    radius = middle - (if island: IslandMargin else: RingMargin)
  var rng = initRng(seed, 0x5741565952494E47'u64)
  plan = RingPlan(centre: tile2(middle, middle), radius: radius,
    intervals: int32(players), stepsPerInterval: 2 * (1 + 2 * radius div int32(players)),
    broadWave: (if island: rng.between(3, 5) else: rng.between(5, 7)) * (2 * rng.below(2) - 1),
    smallWave: (if island: rng.between(1, 2) else: rng.between(2, 4)) * (2 * rng.below(2) - 1))

  for pair in 0 ..< sides[0].len:
    let
      step = int32(2 * pair + 1) * plan.stepsPerInterval
      home = plan.ringSite(step, baseInset)
      mine = ringMainMine(home, plan.ringSite(step))
    for flank in 0 .. 1:
      let
        player = sides[flank][pair]
        centre = if flank == 0: home else: home.transpose()
        mainMine = if flank == 0: mine else: mine.transpose()
      map.hallOrigin[player] = tile2(centre.x.int32 - HallFootprint.width div 2,
        centre.y.int32 - HallFootprint.depth div 2)
      map.nodes[player] = MapNode(kind: SpawnNode, player: int32(player),
        centre: centre, parent: -1)
      map.mines[player] = centredMine(mainMine, int32(player), MainMineGold)

  proc addExpansionMine(centre, mine: Tile2) =
    map.mines.add centredMine(mine, int32(map.nodes.len), ExpansionMineGold)
    map.nodes.add MapNode(kind: CentralExpansionNode, player: -1,
      centre: centre, parent: -1)

  let hub = plan.centre
  for gap in 0 .. sides[0].len:
    let
      centre = plan.ringSite(int32(2 * gap) * plan.stepsPerInterval, -expansionOutset)
      mirror = gap > 0 and gap < sides[0].len
    if island:
      let mines = islandMinePair(centre, hub)
      for mine in mines:
        addExpansionMine(centre, mine)
      if mirror:
        for mine in mines:
          addExpansionMine(centre.transpose(), mine.transpose())
    else:
      addExpansionMine(centre, centre)
      if mirror:
        let mirrored = centre.transpose()
        addExpansionMine(mirrored, mirrored)
  if island:
    let northwest = map.nodes[players].centre
    map.centralHallOrigin = tile2(northwest.x.int32 + 5, northwest.y.int32 + 5)
  else:
    let northwest = map.mines[players].origin
    map.centralHallOrigin = tile2(
      northwest.x.int32 + MineFootprint.width + GeneratedMineGap, northwest.y.int32)
  map

proc paintRingDisk(map: MapData, tiles: var seq[bool], centre: Tile2, radius: int32) =
  ## Writes each disk and its reflection across x = y inside the ring margin.
  for dy in -radius .. radius:
    for dx in -radius .. radius:
      if dx * dx + dy * dy <= radius * radius:
        let
          x = centre.x.int32 + dx
          y = centre.y.int32 + dy
        tiles[map.tileIndex(x, y)] = true
        tiles[map.tileIndex(y, x)] = true

proc carveRing(map: MapData, plan: RingPlan, clear, paths, groves: var seq[bool]) =
  ## Sweeps a continuous corridor, with pocket bases inside and expansions outside.
  let
    island = map.settings.layout.isIsland
    halfWidth = if island: IslandHalfWidth else: RingHalfWidth
    forestWidth = if island: IslandForestWidth else: RingForestWidth
    baseRadius = if island: IslandBaseRadius else: RingBaseRadius
    expansionRadius = if island: IslandExpansionRadius else: RingExpansionRadius
  for step in 0 .. plan.intervals * plan.stepsPerInterval:
    let centre = plan.ringSite(step)
    map.paintRingDisk(clear, centre, halfWidth)
    map.paintRingDisk(paths, centre, 3)
    map.paintRingDisk(groves, centre, halfWidth + forestWidth)
  for node in map.nodes:
    if node.centre.y > node.centre.x:
      continue
    let radius = if node.kind == SpawnNode: baseRadius else: expansionRadius
    map.paintRingDisk(clear, node.centre, radius)
    map.paintRingDisk(groves, node.centre, radius + forestWidth)

proc fillIslandInterior(map: MapData, centre: Tile2, tiles: var seq[bool]) =
  ## Fills the interior up to the painted ring.
  var frontier = @[centre]
  tiles[map.tileIndex(centre)] = true
  while frontier.len > 0:
    let tile = frontier.pop()
    for i in [0, 2, 4, 6]:
      let
        (dx, dy) = StepOffsets[i]
        neighbour = tile2(tile.x.int32 + dx, tile.y.int32 + dy)
      if not map.inGrid(neighbour):
        continue
      let index = map.tileIndex(neighbour)
      if not tiles[index]:
        tiles[index] = true
        frontier.add neighbour

proc carveIslandOcean(map: MapData, land: openArray[bool], corners: var seq[int16]): QuadLayer =
  ## Keeps the surface below dry shore corners and above the outer seabed.
  const Surface = [IslandSeaLevel, IslandSeaLevel, IslandSeaLevel, IslandSeaLevel]
  let
    side = map.side
    origin = GridTiles div 2 - side div 2
  result = QuadLayer(water: true, originX: origin, originZ: origin,
    width: side, depth: side, tiles: newSeq[Tile](side * side))
  for y in 0 .. side:
    for x in 0 .. side:
      var dry = false
      for row in max(0'i32, y - 1) .. min(side - 1, y):
        for col in max(0'i32, x - 1) .. min(side - 1, x):
          dry = dry or land[map.tileIndex(col, row)]
      if not dry:
        corners[y * (side + 1) + x] = IslandSeabed
  for index, dry in land:
    if not dry:
      result.tiles[index] = Tile(flags: TileExists, tops: Surface, bottoms: Surface)

type
  ChokepointPlan = object
    fieldLeft, gateRow, gateDepth: int32
    paths: seq[tuple[first, second: Tile2]]
  ChokepointDimensions = object
    side, height, flankDepth, pitch, gateDepth, rearStagger, middleGapExtra: int32

proc compactChokepointDimensions(settings: MapSettings, teamSize, oldSide, oldHeight,
    oldFieldWidth, oldPitch: int64): ChokepointDimensions =
  ## Halves the field and fits the rear bases into shorter staggered rows.
  proc smallerEven(tiles: int64): int64 = 2 * ((2 * tiles + 2) div 5)
  let
    minDistance = int64(settings.minDistance)
    rearCount = teamSize - 1
    fieldWidth = 2 * ((oldFieldWidth + 2) div 4)
    gateDepth = max(int64(ChokepointGateDepth), (minDistance - fieldWidth + 2) div 2)
    pitch = smallerEven(oldPitch)
    middlePitch = max(pitch, minDistance + minDistance mod 2)
    middleGapExtra = if rearCount > 0 and rearCount mod 2 == 0: middlePitch - pitch else: 0
    staggerSquared = max(0'i64, minDistance * minDistance - pitch * pitch)
  var stagger = int64(integerSqrt(staggerSquared))
  if stagger * stagger < staggerSquared: inc stagger
  let
    height = max(smallerEven(oldHeight), 2 * CompactChokepointRearMargin +
      max(0'i64, rearCount - 1) * pitch + middleGapExtra)
    minFlank = gateDepth + (if rearCount == 0: 30'i64
      else: CompactChokepointMinRearX + max(45'i64, max(minDistance, 2 * stagger)))
    width = max(max(int64(settings.size), smallerEven(oldSide)),
      max(height + 4, 2 * minFlank + fieldWidth))
    side = width + width mod 2
  if side > MaximumMapSide:
    raise newException(LvdError, "Chokepoint roster and spacing require a map wider than 4096 tiles.")
  ChokepointDimensions(side: int32(side), height: int32(height),
    flankDepth: int32((side - fieldWidth) div 2), pitch: int32(pitch),
    gateDepth: int32(gateDepth), rearStagger: int32(stagger), middleGapExtra: int32(middleGapExtra))

proc chokepointDimensions(players: int, settings: MapSettings): ChokepointDimensions =
  ## The field grows with the teams. The rear rows can also grow vertically
  ## to preserve starting separation when the teams have many players.
  let
    teamSize = (int64(players) + 1) div 2
    minDistance = int64(settings.minDistance)
    spacing = max(48'i64, minDistance + 4)
    pitch = spacing + spacing mod 2
    height = max(82 + (teamSize - 1) * 8, 48 + max(0'i64, teamSize - 2) * pitch)
    flankDepth = if teamSize == 1: 51'i64 else: max(72'i64, minDistance + 30)
    fieldWidth = max(64 + (teamSize - 1) * 10, minDistance + 10)
    side = max(int64(settings.size), max(height + 4, 2 * flankDepth + fieldWidth))
    evenSide = side + side mod 2
  if settings.layout == CompactChokepointLayout:
    return compactChokepointDimensions(settings, teamSize, evenSide, height,
      evenSide - 2 * flankDepth, pitch)
  if evenSide > MaximumMapSide:
    raise newException(LvdError,
      "Chokepoint roster and spacing require a map wider than 4096 tiles.")
  ChokepointDimensions(side: int32(evenSide), height: int32(height),
    flankDepth: int32(flankDepth), pitch: int32(pitch), gateDepth: ChokepointGateDepth)

proc placeChokepointNodes(seed: int32, players: int, settings: MapSettings,
    teams: openArray[int32], plan: var ChokepointPlan): MapData =
  let
    dims = chokepointDimensions(players, settings)
    compact = settings.layout == CompactChokepointLayout
  var map = MapData(seed: seed, side: dims.side, playableHeight: dims.height,
    settings: settings, hallOrigin: newSeq[Tile2](players),
    nodes: newSeq[MapNode](2 * players), mines: newSeq[MineSpot](2 * players),
    centralHallOrigin: tile2(-1, -1))
  let sides = map.placeTeamSides(players, teams)
  plan.fieldLeft = dims.flankDepth
  plan.gateRow = map.topRow + map.height div 2
  plan.gateDepth = dims.gateDepth
  let
    front = tile2(plan.fieldLeft - plan.gateDepth, plan.gateRow)
    rearX = if compact:
      min(24'i32, front.x.int32 - max(45'i32, max(settings.minDistance, 2 * dims.rearStagger)))
    else: plan.fieldLeft - max(50'i32, settings.minDistance + 6)
    rearCount = int32(sides[0].len - 1)
  var
    rng = initRng(seed, 0x43484F4B45504F49'u64)
    previousRear: Tile2
  let frontExpansion = tile2(front.x.int32 - 17,
    plan.gateRow + 18 * (2 * rng.below(2) - 1))

  proc mirror(tile: Tile2): Tile2 =
    tile2(map.side - 1 - tile.x.int32, tile.y.int32)

  for rank in 0 .. rearCount:
    var home = front
    if rank > 0:
      let
        lane = rank - 1
        offset = (2 * lane - (rearCount - 1)) * dims.pitch div 2
        gap = if offset < 0: -dims.middleGapExtra div 2 else: dims.middleGapExtra div 2
        fromMiddle = max((rearCount - 1) div 2 - lane, lane - rearCount div 2)
      home = tile2(rearX + (fromMiddle mod 2) * dims.rearStagger,
        plan.gateRow + offset + gap)
    let
      expansion = if rank == 0: frontExpansion
        else: tile2(home.x.int32 + 20, home.y.int32)
      mine = tile2(home.x.int32 - 8, home.y.int32)
      hallX = home.x.int32 - HallFootprint.width div 2
      hallY = home.y.int32 - HallFootprint.depth div 2
    plan.paths.add (home, expansion)
    if rank > 0:
      plan.paths.add (expansion, front)
      if rank > 1:
        plan.paths.add (previousRear, home)
      previousRear = home
    for flank in 0 .. 1:
      let
        player = int32(sides[flank][rank])
        expansionIndex = players.int32 + player
        homeCentre = if flank == 0: home else: mirror(home)
        expansionCentre = if flank == 0: expansion else: mirror(expansion)
        mainMine = if flank == 0: mine else: mirror(mine)
      map.hallOrigin[player] = tile2(
        if flank == 0: hallX else: map.side - hallX - HallFootprint.width, hallY)
      map.nodes[player] = MapNode(kind: SpawnNode, player: player,
        centre: homeCentre, parent: -1)
      map.nodes[expansionIndex] = MapNode(kind: ExpansionNode, player: player,
        centre: expansionCentre, parent: player)
      map.mines[player] = centredMine(mainMine, player, MainMineGold)
      map.mines[expansionIndex] = centredMine(expansionCentre, expansionIndex, ExpansionMineGold)

  if settings.layout.isWoodlandChokepoint:
    let
      teamSize = int32(sides[0].len)
      halfField = map.side div 2 - plan.fieldLeft
      minOffset = if compact: 8'i32 else: 11'i32
      maxOffset = if compact: min(24'i32, halfField - 7) else: min(24'i32, halfField - 18)
    for pair in 0 ..< teamSize:
      let
        row = map.topRow + (2 * pair + 1) * map.height div (2 * teamSize)
        left = tile2(map.side div 2 - rng.between(minOffset, maxOffset),
          row + rng.between(-3, 3))
      for centre in [left, left.mirror()]:
        map.mines.add centredMine(centre, int32(map.nodes.len), CentralMineGold)
        map.nodes.add MapNode(kind: CentralExpansionNode, player: -1,
          centre: centre, parent: -1)
    let firstMine = map.mines[2 * players].origin
    map.centralHallOrigin = if compact:
      tile2(firstMine.x.int32, firstMine.y.int32 + MineFootprint.depth + GeneratedMineGap)
    else:
      tile2(firstMine.x.int32 + MineFootprint.width + GeneratedMineGap, firstMine.y.int32)
  map

proc paintChokepointDisk(map: MapData, tiles: var seq[bool], centre: Tile2,
    radius, bank: int32) =
  ## Clips the rear clearings and forest at the rock wall, then mirrors them.
  let
    cx = centre.x.int32
    cy = centre.y.int32
  for y in max(map.topRow + 1, cy - radius) .. min(map.topRow + map.height - 2, cy + radius):
    for x in max(1'i32, cx - radius) .. min(bank, cx + radius):
      let
        dx = x - cx
        dy = y - cy
      if dx * dx + dy * dy <= radius * radius:
        tiles[map.tileIndex(x, y)] = true
        tiles[map.tileIndex(map.side - 1 - x, y)] = true

proc carveChokepoint(map: MapData, plan: ChokepointPlan,
    clear, paths, groves: var seq[bool]) =
  let
    woodland = map.settings.layout.isWoodlandChokepoint
    compact = map.settings.layout == CompactChokepointLayout
    gateLeft = plan.fieldLeft - plan.gateDepth
    bank = gateLeft - 1
    inset = if woodland: 0'i32 else: ChokepointFieldInset
    fieldTop = map.topRow + inset
    fieldBottom = map.topRow + map.height - inset - 1
  if woodland:
    for index in map.topRow * map.side ..< (map.topRow + map.height) * map.side:
      groves[index] = true
  for y in fieldTop .. fieldBottom:
    var left = plan.fieldLeft
    if woodland:
      # Keep a clear entrance to the field while the treeline varies elsewhere.
      let
        bend = valueNoise(map.seed, 0x43484F4B45464945'u64, 0, y.int, 13)
        rough = valueNoise(map.seed, 0x4252555348454447'u64, 0, y.int, 4)
        shift = max(0'i32, 5 + (5 * bend + 2 * rough) div MapBlendScale)
        taper = clamp(abs(y - plan.gateRow) - ChokepointGateRadius, 0'i32, 10'i32)
      left += shift * taper div (if compact: 20 else: 10)
    for x in left .. map.side - 1 - left:
      clear[map.tileIndex(x, y)] = true
  for y in plan.gateRow - ChokepointGateRadius .. plan.gateRow + ChokepointGateRadius:
    for x in gateLeft ..< plan.fieldLeft:
      let
        left = map.tileIndex(x, y)
        right = map.tileIndex(map.side - 1 - x, y)
      clear[left] = true
      clear[right] = true
      if abs(y - plan.gateRow) <= 3:
        paths[left] = true
        paths[right] = true
  for node in map.nodes:
    if node.centre.x >= map.side div 2 or node.kind == CentralExpansionNode:
      continue
    let radius = if node.kind == SpawnNode: ChokepointBaseRadius else: ChokepointExpansionRadius
    map.paintChokepointDisk(clear, node.centre, radius, bank)
    if not woodland:
      map.paintChokepointDisk(groves, node.centre, radius + ChokepointForestWidth, bank)
  for (first, second) in plan.paths:
    let
      steps = chebyshev(first, second)
      dx = second.x.int64 - first.x.int64
      dy = second.y.int64 - first.y.int64
    for step in 0 .. steps:
      let centre = tile2(
        first.x.int32 + int32(roundDivision(dx * step, steps)),
        first.y.int32 + int32(roundDivision(dy * step, steps)))
      map.paintChokepointDisk(clear, centre, 6, bank)
      map.paintChokepointDisk(paths, centre, 3, bank)
      if not woodland:
        map.paintChokepointDisk(groves, centre, 11, bank)

proc goldRushHeading(seats, spoke, quarterStep: int): Fixed =
  Fixed(int32(int64(int32(FixedTau)) * (4 * spoke + quarterStep) div (4 * seats)) -
    int32(FixedPi) div 2)

proc goldRushPhase(seats: int): int =
  ## Turns the larger rosters away from the axes to make use of the corners.
  if seats <= 4: 0
  elif seats mod 4 == 0: 2
  else: 1

proc waterGoldRushDimensions(players: int, settings: MapSettings, oldSide, chord: int64):
    tuple[side, mineRadius, spawnRadius: int32] =
  let
    seats = players + players mod 2
    fixedUnit = int64(int32(fixed(1)))
    projection = abs(int64(int32(sin(goldRushHeading(seats, 0, goldRushPhase(seats))))))
    mineRadius = max(10'i64, radiusForChord(18, chord))
    minSpawnRadius = max(radiusForChord(max(32'i32, settings.minDistance + 2), chord),
      mineRadius + WaterGoldRushHubApron + WaterGoldRushBaseRadius + 5)
    minRearExtent = roundDivision((minSpawnRadius + WaterGoldRushRearDistance) * projection,
      fixedUnit)
    # Round the 70% target to an even side, then allow room for spawn spacing.
    target = 2 * ((7 * oldSide + 10) div 20)
    side = max(max(int64(settings.size + settings.size mod 2), target),
      2 * (minRearExtent + WaterGoldRushRearMargin))
  if side > MaximumMapSide:
    raise newException(LvdError, "Gold Rush roster and spacing require a map wider than 4096 tiles.")
  let
    rearExtent = side div 2 - WaterGoldRushRearMargin
    rearRadius = (rearExtent * fixedUnit + fixedUnit div 2 - 1) div projection
  (int32(side), int32(mineRadius), int32(rearRadius - WaterGoldRushRearDistance))

proc goldRushDimensions(players: int, settings: MapSettings):
    tuple[side, mineRadius, spawnRadius: int32] =
  ## Gives both the crowded hub and the outer towns enough room to grow.
  let
    chord = chordPerRadius(players, settings.layout)
    mineRadius = max(12'i64, radiusForChord(20, chord))
    spawnRadius = max(radiusForChord(max(34'i32, settings.minDistance + 3), chord),
      mineRadius + GoldRushHubApron + GoldRushBaseRadius + 8)
    diameter = 2 * (spawnRadius + GoldRushRearDistance + GoldRushRearMargin)
    side = max(int64(settings.size + settings.size mod 2), diameter)
  if settings.layout == WaterGoldRushLayout:
    return waterGoldRushDimensions(players, settings, side, chord)
  if side > MaximumMapSide:
    raise newException(LvdError, "Gold Rush roster and spacing require a map wider than 4096 tiles.")
  (int32(side), int32(mineRadius), int32(side div 2 - GoldRushRearDistance - GoldRushRearMargin))

proc placeGoldRushNodes(seed: int32, players: int, settings: MapSettings,
    teams: openArray[int32], hubRadius: var int32): MapData =
  let
    dims = goldRushDimensions(players, settings)
    flooded = settings.layout == WaterGoldRushLayout
  var map = MapData(seed: seed, side: dims.side, settings: settings,
    hallOrigin: newSeq[Tile2](players), nodes: newSeq[MapNode](3 * players),
    mines: newSeq[MineSpot](3 * players))
  let
    sides = map.placeTeamSides(players, teams)
    hub = tile2(map.side div 2, map.side div 2)
    rearRadius = dims.spawnRadius + (if flooded: WaterGoldRushRearDistance else: GoldRushRearDistance)
    phase = if flooded: goldRushPhase(players) else: 0
  hubRadius = dims.mineRadius + (if flooded: WaterGoldRushHubApron else: GoldRushHubApron)

  for spoke in 0 ..< players:
    let
      # Opposing teams alternate around the hub, independent of seat order.
      player = int32(sides[spoke mod 2][spoke div 2])
      rearIndex = players.int32 + player
      sharedIndex = int32(2 * players + spoke)
      heading = goldRushHeading(players, spoke, phase)
      home = ringPoint(hub, dims.spawnRadius, heading)
      rear = ringPoint(hub, rearRadius, heading)
      mainMine = ringMainMine(home, if flooded: hub else: rear)
      shared = ringPoint(hub, dims.mineRadius, goldRushHeading(players, spoke, phase + 2))
    map.hallOrigin[player] = tile2(home.x.int32 - HallFootprint.width div 2,
      home.y.int32 - HallFootprint.depth div 2)
    map.nodes[player] = MapNode(kind: SpawnNode, player: player,
      centre: home, parent: -1)
    map.nodes[rearIndex] = MapNode(kind: ExpansionNode, player: player,
      centre: rear, parent: player)
    map.nodes[sharedIndex] = MapNode(kind: CentralExpansionNode, player: -1,
      centre: shared, parent: -1)
    map.mines[player] = centredMine(mainMine, player, MainMineGold)
    map.mines[rearIndex] = centredMine(rear, rearIndex, ExpansionMineGold)
    map.mines[sharedIndex] = centredMine(shared, sharedIndex, ExpansionMineGold)
  map.centralHallOrigin = map.centralHallSite(map.mines[^1].origin)
  map

type
  MeadowZone = tuple[centre: Tile2, radius: int32]
  MeadowGrove = tuple[centre: Tile2, radiusX, radiusY: int32]

proc meadowPairFits(zones: openArray[MeadowZone], side: int32,
    centre: Tile2, radius: int32): bool =
  ## Keeps both reflected clearances within bounds and separated by grass.
  let
    x = centre.x.int32
    y = centre.y.int32
    mirrorGap = int64(2 * radius + 2)
  if y >= x or y - radius < 2 or x + radius >= side - 2 or
      distanceSquared(centre, centre.transpose()) < mirrorGap * mirrorGap:
    return false
  for zone in zones:
    let gap = int64(radius + zone.radius + 2)
    if distanceSquared(centre, zone.centre) < gap * gap:
      return false
  true

proc reserveMeadowPair(zones: var seq[MeadowZone], centre: Tile2, radius: int32) =
  zones.add (centre, radius)
  zones.add (centre.transpose(), radius)

proc meadowNeighbour(zones: openArray[MeadowZone], rng: var Rng, home: Tile2,
    side, radius, near, far: int32): Tile2 =
  for attempt in 0 ..< 32:
    let
      angle = Fixed(rng.below(int32(FixedTau)))
      centre = ringPoint(home, rng.between(near, far), angle)
    if zones.meadowPairFits(side, centre, radius):
      return centre
  tile2(-1, -1)

proc placeMeadowNodes(seed: int32, players: int, settings: MapSettings,
    teams: openArray[int32], groves: var seq[MeadowGrove]): MapData =
  let
    compact = settings.layout == CompactMeadowLayout
    attemptsPerSide = if compact: 48 else: 1
    margin = if compact: 14'i32 else: 18'i32
    expansionClearance = if compact: 9'i32 else: MeadowExpansionClearance
    expansionNear = if compact: 23'i32 else: 26'i32
    expansionFar = if compact: 30'i32 else: 33'i32
    groveMin = if compact: 4'i32 else: 6'i32
    groveMax = if compact: 9'i32 else: 12'i32
    baseline = int64(max(settings.size, max(112'i32, 2 * settings.minDistance + 24)))
    area = baseline * baseline * max(players, 2) div 2
    spacing = int64(settings.minDistance) * settings.minDistance
  var side = int32(integerSqrt(area))
  if side.int64 * side < area: inc side
  side += side mod 2
  if compact:
    side = 2 * ((7 * side + 10) div 20)
    if settings.size != DefaultMapSize:
      side = max(side, settings.size + settings.size mod 2)
  var
    rng = initRng(seed, 0x4D4541444F574D50'u64)
    map = MapData(seed: seed, settings: settings)
  let teamsBySide = map.placeTeamSides(players, teams)
  for attemptAtSize in 1 .. 16 * attemptsPerSide:
    if side > MaximumMapSide:
      raise newException(LvdError, "Meadow roster and spacing require a map wider than 4096 tiles.")
    map.side = side
    map.hallOrigin.setLen(players)
    map.nodes.setLen(2 * players)
    map.mines.setLen(2 * players)
    groves.setLen(0)
    let
      diagonal = side div 2 + rng.between(-side div 10, side div 10)
      shared = tile2(diagonal, diagonal)
    var
      zones: seq[MeadowZone] = @[(shared, MeadowExpansionClearance)]
      starts: seq[Tile2]
    for pair in 0 ..< teamsBySide[0].len:
      for attempt in 0 ..< 160:
        let home = tile2(rng.between(margin, side - margin - 1), rng.between(margin, side - margin - 1))
        if not zones.meadowPairFits(side, home, MeadowHomeClearance) or
            distanceSquared(home, home.transpose()) < spacing:
          continue
        var separated = true
        for other in starts:
          if distanceSquared(home, other) < spacing:
            separated = false
            break
        if not separated: continue

        let savedZones = zones.len
        zones.reserveMeadowPair(home, MeadowHomeClearance)
        let wood = zones.meadowNeighbour(rng, home, side, MeadowWoodRadius, 20, 20)
        if wood.x < 0:
          zones.setLen(savedZones)
          continue
        zones.reserveMeadowPair(wood, MeadowWoodRadius)
        let expansion = zones.meadowNeighbour(rng, home, side, expansionClearance,
          expansionNear, expansionFar)
        if expansion.x < 0:
          zones.setLen(savedZones)
          continue
        zones.reserveMeadowPair(expansion, expansionClearance)
        groves.add (wood, MeadowWoodRadius, MeadowWoodRadius)
        starts.add home
        starts.add home.transpose()

        let mine = ringMainMine(home, expansion)
        for flank in 0 .. 1:
          let
            player = int32(teamsBySide[flank][pair])
            expansionIndex = players.int32 + player
            centre = if flank == 0: home else: home.transpose()
            mainMine = if flank == 0: mine else: mine.transpose()
            expansionCentre = if flank == 0: expansion else: expansion.transpose()
          map.hallOrigin[player] = tile2(centre.x.int32 - HallFootprint.width div 2,
            centre.y.int32 - HallFootprint.depth div 2)
          map.nodes[player] = MapNode(kind: SpawnNode, player: player,
            centre: centre, parent: -1)
          map.nodes[expansionIndex] = MapNode(kind: ExpansionNode, player: player,
            centre: expansionCentre, parent: player)
          map.mines[player] = centredMine(mainMine, player, MainMineGold)
          map.mines[expansionIndex] = centredMine(expansionCentre, expansionIndex, ExpansionMineGold)
        break
      if starts.len != 2 * (pair + 1): break
    if starts.len == players:
      map.nodes.add MapNode(kind: CentralExpansionNode, player: -1, centre: shared, parent: -1)
      map.mines.add centredMine(shared, 2 * players.int32, CentralMineGold)
      map.centralHallOrigin = map.centralHallSite(map.mines[^1].origin)
      if map.centralHallOrigin.x >= 0:
        for group in 0 ..< max(3, 1 + 2 * players div 3):
          for attempt in 0 ..< 48:
            let
              radiusX = rng.between(groveMin, groveMax)
              radiusY = rng.between(groveMin, groveMax)
              radius = max(radiusX, radiusY)
              centre = tile2(rng.between(radius + 2, side - radius - 3),
                rng.between(radius + 2, side - radius - 3))
            if not zones.meadowPairFits(side, centre, radius): continue
            zones.reserveMeadowPair(centre, radius)
            groves.add (centre, radiusX, radiusY)
            break
        return map
    if attemptAtSize mod attemptsPerSide == 0:
      # Try new placements at the target size before giving the roster more room.
      side += (if compact: max(2'i32, side div 20) else: max(12'i32, side div 10))
      side += side mod 2
  raise newException(LvdError, "Could not place mirrored Meadow starts.")

proc paintMeadowGroves(map: MapData, groves: openArray[MeadowGrove], tiles: var seq[bool]) =
  ## Varies the tips of each row while keeping the grove free of enclosed gaps.
  for (centre, radiusX, radiusY) in groves:
    let
      cx = centre.x.int32
      heightSquared = radiusY * radiusY
    for dy in -radiusY .. radiusY:
      let
        y = centre.y.int32 + dy
        halfWidth = int32(integerSqrt(int64(radiusX * radiusX *
          (heightSquared - dy * dy) div heightSquared)))
        leftNoise = valueNoise(map.seed, 0x4D4541444F575452'u64,
          (cx - halfWidth).int, y.int, 3)
        rightNoise = valueNoise(map.seed, 0x4D4541444F575452'u64,
          (cx + halfWidth).int, y.int, 3)
        left = min(cx, cx - halfWidth + int32(leftNoise < -MapBlendScale div 4))
        right = max(cx, cx + halfWidth - int32(rightNoise < -MapBlendScale div 4))
      for x in left .. right:
        tiles[map.tileIndex(x, y)] = true
        tiles[map.tileIndex(y, x)] = true

proc generatedMapSide*(seed: int32, players: int, settings: MapSettings): int32 =
  ## Runs the exact seeded placement/growth pass without allocating cell grids.
  ## Keep sizing shared with generateMap, including expansion placement retries.
  case settings.layout
  of NvnLayout:
    settings.validate(players)
    nvnDimensions(players, settings).side
  of RingLayout, IslandLayout, CoastalIslandLayout:
    settings.validate(players)
    ringSide(players, settings)
  of ChokepointLayout, WoodlandChokepointLayout, CompactChokepointLayout:
    settings.validate(players)
    chokepointDimensions(players, settings).side
  of GoldRushLayout, WaterGoldRushLayout:
    settings.validate(players)
    goldRushDimensions(players, settings).side
  of MeadowLayout, CompactMeadowLayout:
    settings.validate(players)
    var groves: seq[MeadowGrove]
    # The lobby can hold an odd draft roster until an opposing slot is added.
    placeMeadowNodes(seed, players + players mod 2, settings, [], groves).side
  of SpokeLayout, RandomLayout:
    placeNodes(seed, players, settings).side

proc mapProblem*(map: MapData): string =
  ## Checks footprints, opening space, resources, and connected approaches.
  if map.side < 1 or map.side > MaximumMapSide or map.hallOrigin.len == 0:
    return "Invalid map dimensions or roster."
  let cells = int(map.side * map.side)
  if map.passable.len != cells or map.kinds.len != cells or
    map.heights.len != cells or map.treeWood.len != cells:
      return "Map grids do not match its dimensions."
  let
    layout = map.settings.layout
    hasCentralExpansion = layout != ChokepointLayout
    expectedMines = case layout
      of NvnLayout: map.hallOrigin.len div 2 * 11
      of RingLayout, ChokepointLayout: map.hallOrigin.len * 2
      of MeadowLayout, CompactMeadowLayout: map.hallOrigin.len * 2 + 1
      of IslandLayout, WoodlandChokepointLayout, GoldRushLayout, CoastalIslandLayout,
          CompactChokepointLayout, WaterGoldRushLayout: map.hallOrigin.len * 3
      of SpokeLayout, RandomLayout: map.hallOrigin.len * (map.settings.expansions + 1) + 1
  if map.nodes.len == 0 or map.nodes.len != expectedMines or map.mines.len != expectedMines or
      (hasCentralExpansion and map.nodes[^1].kind != CentralExpansionNode):
    case layout
    of NvnLayout:
      return "Each Battle Map lane must have ten personal mines and one contested mine."
    of RingLayout:
      return "Ring must have one main mine per player and one expansion per gap."
    of ChokepointLayout:
      return "Chokepoint must have one main mine and one expansion per player."
    of WoodlandChokepointLayout, CompactChokepointLayout:
      return "Chokepoint must have one main, one personal and one contested mine per player."
    of IslandLayout, CoastalIslandLayout:
      return "Island must have one main mine per player and two mines per expansion."
    of GoldRushLayout, WaterGoldRushLayout:
      return "Gold Rush must have one main, one rear and one contested mine per player."
    of MeadowLayout, CompactMeadowLayout:
      return "Meadow must have one main and one personal mine per player plus a contested mine."
    of SpokeLayout, RandomLayout:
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
  if layout.requiresEqualTeams:
    for y in map.topRow ..< map.topRow + map.height:
      for x in 0 ..< map.side:
        if open(x, y) and not reached[map.tileIndex(x, y)]:
          return &"A {layout.layoutLabel} clearing is disconnected from the path network."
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
    if hasCentralExpansion and footprintsNear(map.centralHallOrigin, HallFootprint,
        mine.origin, MineFootprint, GeneratedMineGap):
      return "Central expansion hall site is too close to a gold mine."
  if hasCentralExpansion:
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

proc scatterIslandBoulders(map: var MapData, ground: var QuadLayer) =
  ## Seeds rocks inside existing forest and reflects whole footprints.
  var rng = initRng(map.seed, 0x49534C414E44524F'u64)
  for y in 1'i32 ..< map.side - BoulderSide:
    for x in y ..< map.side - BoulderSide:
      if x - y == 1 or rng.below(28) != 0:
        continue
      let index = map.tileIndex(x, y)
      if map.treeWood[index] == 0 or map.treeWood[index + 1] == 0 or
          map.treeWood[index + map.side] == 0 or map.treeWood[index + map.side + 1] == 0:
        continue
      map.placeBoulder(ground, index)
      if x != y:
        map.placeBoulder(ground, map.tileIndex(y, x))

proc scatterCoastalBoulders(map: var MapData, ground: var QuadLayer,
    land, interior: openArray[bool]) =
  ## Keeps shoreline rocks clear of the road and leaves room to walk around them.
  var rng = initRng(map.seed, 0x434F415354524F43'u64)
  for y in 2'i32 ..< map.side - BoulderSide - 1:
    for x in y ..< map.side - BoulderSide - 1:
      let anchor = map.tileIndex(x, y)
      if x - y == 1 or not land[anchor] or interior[anchor] or rng.below(24) != 0:
        continue
      var
        fits = true
        nearWater = false
      for row in y - 2 .. y + BoulderSide + 1:
        for col in x - 2 .. x + BoulderSide + 1:
          let index = map.tileIndex(col, row)
          nearWater = nearWater or not land[index]
          if row in y - 1 .. y + BoulderSide and col in x - 1 .. x + BoulderSide:
            fits = fits and map.passable[index] == 1 and map.treeWood[index] == 0
            if row in y ..< y + BoulderSide and col in x ..< x + BoulderSide:
              fits = fits and not interior[index]
      if not fits or not nearWater:
        continue
      map.placeBoulder(ground, anchor)
      if x != y:
        map.placeBoulder(ground, map.tileIndex(y, x))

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
  let
    nvn = settings.layout == NvnLayout
    waterGoldRush = settings.layout == WaterGoldRushLayout
    goldRush = waterGoldRush or settings.layout == GoldRushLayout
    meadow = settings.layout in {MeadowLayout, CompactMeadowLayout}
    forestOutsideClearings = nvn or goldRush
    island = settings.layout.isIsland
    coastalIsland = settings.layout == CoastalIslandLayout
    ring = island or settings.layout == RingLayout
    woodlandChoke = settings.layout.isWoodlandChokepoint
    choke = woodlandChoke or settings.layout == ChokepointLayout
    solidBorders = ring or choke or waterGoldRush
  var
    plan: NvnTerrainPlan
    ringPlan: RingPlan
    chokePlan: ChokepointPlan
    goldRushHubRadius: int32
    meadowGroves: seq[MeadowGrove]
  if settings.layout.requiresEqualTeams: settings.validate(players)
  var map = case settings.layout
    of NvnLayout: placeNvnNodes(seed, players, settings, teams, plan)
    of RingLayout, IslandLayout, CoastalIslandLayout:
      placeRingNodes(seed, players, settings, teams, ringPlan)
    of ChokepointLayout, WoodlandChokepointLayout, CompactChokepointLayout:
      placeChokepointNodes(seed, players, settings, teams, chokePlan)
    of GoldRushLayout, WaterGoldRushLayout:
      placeGoldRushNodes(seed, players, settings, teams, goldRushHubRadius)
    of MeadowLayout, CompactMeadowLayout:
      placeMeadowNodes(seed, players, settings, teams, meadowGroves)
    of SpokeLayout, RandomLayout: placeNodes(seed, players, settings)
  let
    side = map.side
    cells = int(side * side)
    top = map.topRow
    bottom = top + map.height - 1
  var
    clear = newSeq[bool](cells)
    paths = if forestOutsideClearings or solidBorders: newSeq[bool](cells) else: @[]
    roadRng = initRng(seed, 0xC6BC279692B5CC83'u64)
  proc clearing(tiles: var seq[bool], centre: Tile2, radius: int32) =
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
            elif goldRush:
              let dx = x - centre.x.int32
              if dx * dx + dy * dy > radius * radius:
                continue
            tiles[map.tileIndex(x, y)] = true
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
          if forestOutsideClearings and not clear[index]: paths[index] = true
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
  var groves, waterLand: seq[bool]
  if nvn:
    for zone in plan.clearings:
      clearing(clear, zone.centre, zone.radius)
    clearFront()
    for path in plan.paths:
      connect(path.first, path.second, path.width)
  elif ring:
    groves = newSeq[bool](cells)
    carveRing(map, ringPlan, clear, paths, groves)
    if island:
      map.fillIslandInterior(ringPlan.centre, groves)
    if coastalIsland:
      # Preserve the shoreline outline. The cleared road separates the
      # interior woods from the grass on the seaward side.
      waterLand = move(groves)
      groves = clear
      map.fillIslandInterior(ringPlan.centre, groves)
  elif choke:
    groves = newSeq[bool](cells)
    carveChokepoint(map, chokePlan, clear, paths, groves)
  elif goldRush:
    let
      hub = tile2(side div 2, side div 2)
      baseRadius = if waterGoldRush: WaterGoldRushBaseRadius else: GoldRushBaseRadius
      expansionRadius = if waterGoldRush: WaterGoldRushExpansionRadius else: GoldRushExpansionRadius
    if waterGoldRush:
      groves = newSeq[bool](cells)
    clearing(clear, hub, goldRushHubRadius)
    for node in map.nodes:
      case node.kind
      of SpawnNode:
        clearing(clear, node.centre, baseRadius)
        if waterGoldRush:
          clearing(groves, node.centre, WaterGoldRushWoodRadius)
      of ExpansionNode: clearing(clear, node.centre, expansionRadius)
      of CentralExpansionNode: discard
    for node in map.nodes:
      case node.kind
      of SpawnNode: connect(node.centre, hub, if waterGoldRush: 7 else: 9)
      of ExpansionNode:
        connect(node.centre, map.nodes[node.parent].centre, if waterGoldRush: 5 else: 7)
      of CentralExpansionNode: discard
    if waterGoldRush:
      waterLand = newSeq[bool](cells)
      for index in 0 ..< cells:
        waterLand[index] = clear[index] or groves[index]
  elif meadow:
    groves = newSeq[bool](cells)
    map.paintMeadowGroves(meadowGroves, groves)
  else:
    let centre = tile2(side div 2, side div 2)
    # Leave a forest rim on the smallest maps after clearing the new site.
    clearing(clear, centre, min(14'i32, side div 2 - 4))
    for node in map.nodes:
      clearing(clear, node.centre, if node.kind == SpawnNode: 11 else: 5)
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
    clearing(clear, expansionCentre, max(HallFootprint.width, HallFootprint.depth) div 2 + 2)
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
      let
        noiseX = if nvn or choke: min(x, side - x) elif ring or meadow: min(x, y) else: x
        noiseY = if ring or meadow: max(x, y) else: y
      corners[y * (side + 1) + x] = int16(
        valueNoise(seed, 0xA0761D6478BD642F'u64, noiseX.int, noiseY.int, 16) *
          4 div MapBlendScale
      )
  let water = if nvn: carveBattleRiver(map, plan, corners, clear)
    elif coastalIsland or waterGoldRush: carveIslandOcean(map, waterLand, corners)
    elif island: carveIslandOcean(map, groves, corners)
    else: nil
  var ground = QuadLayer(
    originX: GridTiles div 2 - int(side) div 2,
    originZ: GridTiles div 2 - int(side) div 2,
    width: side, depth: side, tiles: newSeq[Tile](cells)
  )
  map.passable = newSeq[uint8](cells)
  map.kinds = newSeq[uint8](cells)
  map.heights = newSeq[int16](cells)
  map.treeWood = newSeq[int16](cells)
  let waterStart = if water == nil: 0 else: water.originX - ground.originX
  for y in top .. bottom:
    for x in 0 ..< side:
      let
        index = map.tileIndex(x, y)
        corner = y * (side + 1) + x
        tops = [corners[corner], corners[corner + 1],
          corners[corner + side + 1], corners[corner + side + 2]]
        edge = x == 0 or y == top or x == side - 1 or y == bottom
        solid = edge or (solidBorders and
          (if coastalIsland: not waterLand[index] else: not clear[index] and not groves[index]))
      ground.tiles[index] = Tile(
        flags: TileExists or TileConnectedEast or TileConnectedSouth,
        kind: GrassTile,
        tops: tops
      )
      ground.tiles[index].impassable = solid
      map.passable[index] = uint8(not solid)
      map.heights[index] = int16(
        (int32(tops[0]) + tops[1] + tops[2] + tops[3]) div 4
      )
      let wooded = (forestOutsideClearings and not waterGoldRush) or groves[index] or (not solidBorders and not meadow and valueNoise(
        seed, 0xD1B54A32D192ED03'u64, int(x), int(y), 7
      ) > 160)
      if clear[index]:
        if (not forestOutsideClearings and not solidBorders) or paths[index]:
          ground.tiles[index].kind = RoadTile
      elif wooded and (woodlandChoke or not edge):
        map.treeWood[index] = WoodPerTree
        ground.tiles[index].kind = TreeTile
      elif solid and solidBorders:
        ground.tiles[index].kind = RockTile
      if water != nil and x in waterStart ..< waterStart + water.width and
          water.tiles[(y - top) * water.width + x - waterStart].exists:
        ground.tiles[index].kind = MarshTile
      map.kinds[index] = uint8(ground.tiles[index].kind)
  if not solidBorders and not goldRush and not meadow:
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
  elif island:
    map.scatterIslandBoulders(ground)
    if coastalIsland:
      map.scatterCoastalBoulders(ground, waterLand, groves)
  map.terrain = @[ground]
  if water != nil:
    map.terrain.add water
  installImmutableLayers(map.terrain)
  var hash = HashySeed
  hash.addHashy(seed)
  hash.addHashy(side)
  if nvn or choke: hash.addHashy(map.height)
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
