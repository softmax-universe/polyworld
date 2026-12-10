import
  std/[algorithm, math],
  polyworld/pathing,
  ../[content, maps, sim]

proc checkMap(map: MapData, players: int, expansions: int32) =
  ## Checks connected roads and starts, balanced resources, and dimensions.
  map.validateMap()
  doAssert map.hallOrigin.len == players
  doAssert map.nodes.len == players * (expansions + 1) + 1
  doAssert map.mines.len == map.nodes.len
  doAssert map.passable.len == map.side * map.side
  doAssert map.heights.len == map.passable.len
  doAssert layers[0].width == map.side
  doAssert layers[0].originX == GridTiles div 2 - map.side div 2
  var
    spawns = newSeq[int](players)
    nearby = newSeq[int](players)
  for node in map.nodes:
    doAssert map.inGrid(node.centre)
    case node.kind
    of SpawnNode:
      inc spawns[node.player]
      doAssert node.parent == -1
      for other in map.nodes:
        if other.kind != SpawnNode or node.player == other.player:
          continue
        let
          dx = int64(node.centre.x) - int64(other.centre.x)
          dy = int64(node.centre.y) - int64(other.centre.y)
          minimum = int64(map.settings.minDistance)
        doAssert dx * dx + dy * dy >= minimum * minimum
    of ExpansionNode:
      inc nearby[node.player]
      let parent = map.nodes[node.parent]
      doAssert parent.kind == SpawnNode
      doAssert parent.player == node.player
      doAssert chebyshev(parent.centre, node.centre) <=
        max(26'i32, expansions * 3) + 1
    of CentralExpansionNode:
      doAssert node == map.nodes[^1]
      doAssert node.player == -1 and node.parent == -1
      doAssert chebyshev(node.centre, tile2(map.side div 2, map.side div 2)) <= 20
      for spawn in map.nodes:
        if spawn.kind == SpawnNode:
          let
            dx = int64(node.centre.x) - int64(spawn.centre.x)
            dy = int64(node.centre.y) - int64(spawn.centre.y)
          doAssert dx * dx + dy * dy >= 14 * 14
  for player in 0 ..< players:
    doAssert spawns[player] == 1
    doAssert nearby[player] == expansions
  for i, mine in map.mines:
    doAssert mine.id == FirstMineId + int32(i)
    doAssert mine.id.isMineId
    let gold = case map.nodes[i].kind
      of SpawnNode: MainMineGold
      of ExpansionNode: ExpansionMineGold
      of CentralExpansionNode: 12_000
    doAssert mine.gold == gold
  let hub = tile2(map.side div 2, map.side div 2)
  var
    reached = newSeq[bool](map.passable.len)
    frontier = @[hub]
  reached[map.tileIndex(hub)] = true
  while frontier.len > 0:
    let tile = frontier.pop()
    for i in [0, 2, 4, 6]:
      let
        (dx, dy) = StepOffsets[i]
        x = int32(tile.x) + dx
        y = int32(tile.y) + dy
      if not map.inGrid(x, y):
        continue
      let index = map.tileIndex(x, y)
      if not reached[index] and map.kinds[index] == uint8(RoadTile):
        reached[index] = true
        frontier.add tile2(x, y)
  for y in 0 ..< map.side:
    for x in 0 ..< map.side:
      doAssert map.passable[map.tileIndex(x, y)] == uint8(isWalkable(0, x, y))
      if map.kinds[map.tileIndex(x, y)] == uint8(RoadTile):
        doAssert reached[map.tileIndex(x, y)], "Road has a disconnected gap."

echo "Testing node layouts across seeds, rosters, and expansion counts"
for layout in [SpokeLayout, RandomLayout]:
  for players in [1, 2, 3, 5, 9, 16]:
    for expansions in [0'i32, 2'i32, 5'i32]:
      for seed in [1'i32, 42'i32, DefaultSeed]:
        let
          settings = MapSettings(layout: layout, expansions: expansions)
          map = generateMap(seed, players, settings)
          repeated = generateMap(seed, players, settings)
        map.checkMap(players, expansions)
        doAssert map.hash == repeated.hash
        doAssert map.nodes == repeated.nodes
        doAssert map.hallOrigin == repeated.hallOrigin
        doAssert map.centralHallOrigin == repeated.centralHallOrigin
        doAssert map.passable == repeated.passable
        doAssert map.kinds == repeated.kinds
        doAssert map.heights == repeated.heights
        doAssert map.treeWood == repeated.treeWood
        doAssert map.mines == repeated.mines

echo "Testing seeded variation in spokes and expansion angles"
for layout in [SpokeLayout, RandomLayout]:
  var
    previousSpawns, previousExpansions: seq[Tile2]
    unevenLengths, unevenAngles, unevenExpansions: bool
  for seed in 1'i32 .. 8'i32:
    let map = generateMap(seed, 4, MapSettings(layout: layout))
    map.checkMap(4, 2)
    var
      spawns, expansions: seq[Tile2]
      shortest = high(int64)
      longest = 0'i64
    for i, node in map.nodes:
      if node.kind == SpawnNode:
        let
          dx = int64(node.centre.x) - map.side div 2
          dy = int64(node.centre.y) - map.side div 2
          squared = dx * dx + dy * dy
        shortest = min(shortest, squared)
        longest = max(longest, squared)
        spawns.add tile2(int32(dx), int32(dy))
      elif node.kind == ExpansionNode:
        let parent = map.nodes[node.parent].centre
        expansions.add tile2(
          int32(node.centre.x) - int32(parent.x),
          int32(node.centre.y) - int32(parent.y)
        )
        if map.nodes[i - 1].kind == ExpansionNode:
          let
            first = expansions[^2]
            second = expansions[^1]
            cross = int64(first.x) * int64(second.y) -
              int64(first.y) * int64(second.x)
          unevenExpansions = unevenExpansions or abs(cross) > 100
    unevenLengths = unevenLengths or longest * 100 > shortest * 110
    let dot = int64(spawns[0].x) * int64(spawns[1].x) +
      int64(spawns[0].y) * int64(spawns[1].y)
    unevenAngles = unevenAngles or abs(dot) * 10 > longest
    if seed > 1:
      doAssert spawns != previousSpawns
      doAssert expansions != previousExpansions
    previousSpawns = spawns
    previousExpansions = expansions
  if layout == SpokeLayout:
    doAssert unevenLengths, "Spokes should vary in length."
    doAssert unevenAngles, "Spokes should vary in angle."
  doAssert unevenExpansions, "Expansions should not stay opposite each other."

echo "Testing map size and spacing settings"
for layout in [SpokeLayout, RandomLayout]:
  let
    small = generateMap(42, 2, MapSettings(layout: layout))
    largerRoster = generateMap(42, 8, MapSettings(layout: layout))
    largerSize = generateMap(42, 2, MapSettings(layout: layout, size: 320))
    distant = generateMap(42, 5,
      MapSettings(layout: layout, size: 32, minDistance: 180))
  doAssert largerRoster.side > small.side
  doAssert largerSize.side > small.side
  distant.checkMap(5, 2)

echo "Testing central Town Hall placement through the game rules"
for layout in [SpokeLayout, RandomLayout]:
  for players in [1, 2]:
    let
      settings = MapSettings(layout: layout, size: 32, expansions: 0)
      map = generateMap(42, players, settings)
      world = newWorld(map, TickRate * 60)
      mine = world.buildings[world.buildingIndex(map.mines[^1].id)]
      site = map.centralHallOrigin
    map.checkMap(players, 0)
    doAssert generatedMapSide(42, players, settings) == map.side
    doAssert mine.owner == -1 and mine.goldLeft == 12_000
    doAssert world.canPlace(0, TownHallBuilding, site.x.int32, site.y.int32)

block compactEdges:
  let map = generateMap(DefaultSeed, 8)
  map.checkMap(8, 2)
  doAssert map.side <= 200, "Eight players should fit a compact map."
  var edgeStart = false
  for node in map.nodes:
    if node.kind != SpawnNode:
      continue
    let border = min(
      min(int32(node.centre.x), int32(node.centre.y)),
      min(map.side - 1 - int32(node.centre.x),
        map.side - 1 - int32(node.centre.y))
    )
    edgeStart = edgeStart or border <= 20
  doAssert edgeStart, "Expansions should not force every base away from edges."

block manyMines:
  let map = generateMap(73, 40, MapSettings(layout: RandomLayout))
  map.checkMap(40, 2)
  doAssert map.mines.len > 90
  doAssert map.side > 255

block manyExpansions:
  let map = generateMap(19, 3, MapSettings(expansions: 12))
  map.checkMap(3, 12)

block nvnForestLanes:
  let settings = MapSettings(layout: NvnLayout)
  let teams = [0'i32, 1, 1, 0, 0, 1]
  for seed in [1'i32, 42, DefaultSeed, -117]:
    let map = generateMap(seed, teams.len, settings, teams)
    map.validateMap()
    doAssert map.side == 180 and map.height == 138 and map.mines.len == 33
    doAssert map.terrain.len == 2 and map.terrain[1].water
    let
      water = map.terrain[1]
      riverStart = water.originX - map.terrain[0].originX
      top = map.topRow
      bottom = top + map.height - 1
    doAssert water.width < map.side div 2 and water.depth == map.height
    var
      banks = newSeq[tuple[west, east: int32]](map.height)
      westernmost = map.side
      easternmost = 0'i32
    for y in top .. bottom:
      var west = map.side
      var east = 0'i32
      for column in 0 ..< water.width:
        if not water.tiles[(y - top) * water.width + column].exists: continue
        let
          x = int32(riverStart + column)
          tile = map.tileIndex(x, y)
        west = min(west, x)
        east = max(east, x)
        doAssert map.treeWood[tile] == 0
        doAssert map.kinds[tile] == uint8(MarshTile)
        doAssert y in [top, bottom] or map.passable[tile] == 1
      doAssert east - west >= 4
      if y > top:
        let previous = banks[y - top - 1]
        doAssert max(previous.west, west) <= min(previous.east, east)
      banks[y - top] = (west, east)
      westernmost = min(westernmost, west + east)
      easternmost = max(easternmost, west + east)
    doAssert easternmost - westernmost >= 8
    for y in [top + 7, bottom - 7]:
      let bank = banks[y - top]
      for x in bank.west - 4 .. bank.east + 4:
        doAssert map.treeWood[map.tileIndex(x, y)] == 0
      for center in [map.side div 2 - 34, map.side div 2 + 34]:
        var wooded = 0
        for row in y - 2 .. y + 2:
          for x in center - 6 .. center + 6:
            if map.treeWood[map.tileIndex(x, row)] > 0: inc wooded
        doAssert wooded >= 12
    for mine in map.mines:
      let footprint = BuildingTable[GoldMineBuilding].footprint
      for y in mine.origin.y.int32 ..< mine.origin.y.int32 + footprint.depth:
        for x in mine.origin.x.int32 ..< mine.origin.x.int32 + footprint.width:
          doAssert map.kinds[map.tileIndex(x, y)] != uint8(MarshTile)
    let hall = BuildingTable[TownHallBuilding].footprint
    for y in map.centralHallOrigin.y.int32 ..< map.centralHallOrigin.y.int32 + hall.depth:
      for x in map.centralHallOrigin.x.int32 ..< map.centralHallOrigin.x.int32 + hall.width:
        doAssert map.kinds[map.tileIndex(x, y)] != uint8(MarshTile)
    if seed == DefaultSeed:
      doAssert map.boulders.len in 390 .. 450
    doAssert map.hash == generateMap(seed, teams.len, settings, teams).hash
    var contested, trees, paths: int
    for i, node in map.nodes:
      if node.kind == CentralExpansionNode:
        inc contested
        doAssert abs(node.centre.x.int32 - map.side div 2) <= 5
      elif node.kind == SpawnNode:
        let left = teams[node.player] == 0
        let hall = map.hallOrigin[node.player]
        doAssert (hall.x.int32 < map.side div 2) == left
        doAssert (map.mines[i].origin.x > hall.x) == left
        var mineX, mineY: int32
        for offset in 1 .. 4:
          let mine = map.nodes[i + offset]
          doAssert mine.player == node.player
          doAssert mine.parent == int32(i)
          mineX += mine.centre.x.int32
          mineY += mine.centre.y.int32
        # The midpoint of the two mine pairs is in the approach to the field.
        let x = mineX div 4
        let y = mineY div 4
        var openRun, widest: int
        for row in y - 10 .. y + 10:
          let tile = map.tileIndex(x, row)
          if map.passable[tile] != 0 and map.treeWood[tile] == 0:
            inc openRun
            widest = max(widest, openRun)
          else:
            openRun = 0
        doAssert widest >= 8, "The road from the expansion to the field is too narrow."
    for y in 0'i32 ..< map.side:
      for x in 0'i32 ..< map.side:
        let cell = map.tileIndex(x, y)
        doAssert (map.passable[cell] != 0) == isWalkable(0, x, y)
        if not map.inGrid(x, y): doAssert map.passable[cell] == 0
        if map.treeWood[cell] > 0: inc trees
        if map.kinds[cell] == uint8(RoadTile): inc paths
    doAssert contested == 3 and paths > 0
    doAssert trees > map.side * map.height div 3
    var frontTrees, frontRocks, frontOpen: int
    for y in map.topRow + 13 .. map.topRow + map.height - 13:
      for x in map.side div 2 - 20 .. map.side div 2 + 20:
        let cell = map.tileIndex(x, y)
        if map.treeWood[cell] > 0: inc frontTrees
        elif map.kinds[cell] == uint8(RockTile): inc frontRocks
        else: inc frontOpen
    doAssert frontTrees > 0 and frontRocks > 0
    doAssert frontOpen > 5 * (frontTrees + frontRocks)
    for row in [map.topRow + 46, map.topRow + 92]:
      for baseEdge in [12'i32, map.side - 54]:
        var crossRoadTiles = 0
        for x in baseEdge ..< baseEdge + 42:
          if map.kinds[map.tileIndex(x, row)] == uint8(RoadTile):
            inc crossRoadTiles
        doAssert crossRoadTiles >= 5
    let world = newWorld(map, TickRate * 60)
    var roadsideRocks = 0
    for anchor in map.boulders:
      let
        x = anchor mod map.side
        y = anchor div map.side
      for dy in 0 ..< BoulderSide:
        for dx in 0 ..< BoulderSide:
          doAssert not world.terrainOpen(x + dx, y + dy)
      var besideRoad = false
      for dy in -1'i32 .. BoulderSide:
        for dx in -1'i32 .. BoulderSide:
          if map.kinds[map.tileIndex(x + dx, y + dy)] == uint8(RoadTile):
            besideRoad = true
      if besideRoad: inc roadsideRocks
    doAssert roadsideRocks > 0 and roadsideRocks < map.boulders.len
    doAssert world.diplomacy.teamFor(0) == world.diplomacy.teamFor(3)
    doAssert world.diplomacy.teamFor(0) != world.diplomacy.teamFor(1)
    doAssert world.canPlace(0, TownHallBuilding, map.centralHallOrigin.x.int32,
      map.centralHallOrigin.y.int32)
    if seed == DefaultSeed:
      block riversideFarm:
        const Farm = BuildingTable[FarmBuilding]
        let
          row = 9'i32
          y = top + row
          west = min(banks[row].west, banks[row + 1].west)
          waterX = max(banks[row].west, banks[row + 1].west)
          dryX = west - Farm.footprint.width
          worker = world.units[0]
          gold = world.players[0].gold
          wood = world.players[0].wood
          buildings = world.buildings.len
        doAssert not world.visible(0, waterX, y)
        # One site starts on dry land and overlaps the river, the other is all water.
        for x in [west - 1, waterX]:
          doAssert not world.canPlace(FarmBuilding, x, y)
          for append in [false, true]:
            doAssert not world.applyBuild(0, worker.id, FarmBuilding.ord, x, y, append)
        doAssert not worker.hasBuildPlan and worker.orderQueue.len == 0
        doAssert world.buildings.len == buildings
        doAssert world.players[0].gold == gold and world.players[0].wood == wood

        world.place(worker, tile2(banks[row].east + 1, y))
        doAssert world.canPlace(FarmBuilding, dryX, y)
        doAssert world.applyBuild(0, worker.id, FarmBuilding.ord, dryX, y)
        var crossedWater = false
        for tick in 0 ..< 20 * TickRate:
          world.tickWorld(nil)
          if map.kinds[map.tileIndex(worker.tile)] == uint8(MarshTile):
            crossedWater = true
          if world.buildings.len > buildings: break
        doAssert crossedWater and world.buildings.len == buildings + 1
        let site = world.buildings[^1]
        doAssert site.origin == tile2(dryX, y) and site.builderId == worker.id
        doAssert world.players[0].gold == gold - Farm.gold
        doAssert world.players[0].wood == wood - Farm.wood
      for y in [top + 7, top + 46, top + 92, bottom - 7]:
        let
          bank = banks[y - top]
          id = world.spawnUnit(0, PeonUnit, tile2(bank.west - 1, y))
          unit = world.units[world.unitIndex(id)]
        doAssert world.applyHoldFire(0, id, true)
        doAssert world.applyMove(0, id, bank.east + 1, y)
        var waded = false
        for tick in 0 ..< 12 * TickRate:
          world.tickWorld(nil)
          waded = waded or map.kinds[map.tileIndex(unit.tile)] == uint8(MarshTile)
          if unit.state == UnitIdle: break
        doAssert waded and unit.tile == tile2(bank.east + 1, y)
  for players in [2, 4, 8, 16]:
    let map = generateMap(DefaultSeed, players, settings)
    doAssert map.mines.len == 11 * (players div 2)
  for invalid in [[0'i32, 0, 0, 0], [0'i32, 0, 1, 2], [0'i32, 0, 0, 1]]:
    var rejected = false
    try: discard generateMap(DefaultSeed, invalid.len, settings, invalid)
    except LvdError: rejected = true
    doAssert rejected

echo "Testing mirrored Ring starts, shared expansions, and both routes"
block ringLayout:
  let settings = MapSettings(layout: RingLayout)
  let teams = [7'i32, 3, 3, 7, 7, 3]
  let hallFootprint = BuildingTable[TownHallBuilding].footprint
  var previousSide: int32
  for players in [2, teams.len, 16]:
    let
      map = generateMap(DefaultSeed, players, settings,
        if players == teams.len: @teams else: @[])
      middle = map.side div 2
    map.validateMap()
    doAssert map.side > previousSide and map.height == map.side
    doAssert map.side == generatedMapSide(DefaultSeed, players, settings)
    previousSide = map.side
    doAssert map.nodes.len == 2 * players and map.mines.len == map.nodes.len
    doAssert map.teams.len == players
    for player in 0 ..< players:
      doAssert map.teams[player] ==
        (if players == teams.len: teams[player] else: int32(player mod 2))
    doAssert map.passable[map.tileIndex(middle, middle)] == 0
    doAssert map.passable[map.tileIndex(middle, 0)] == 0
    for y in 0 ..< map.side:
      for x in 0 ..< map.side:
        let
          i = map.tileIndex(x, y)
          j = map.tileIndex(y, x)
        doAssert map.passable[i] == map.passable[j]
        doAssert map.kinds[i] == map.kinds[j]
        doAssert map.heights[i] == map.heights[j]
        doAssert map.treeWood[i] == map.treeWood[j]
        doAssert (map.passable[i] != 0) == isWalkable(0, x, y)

    var
      slots: seq[tuple[angle: float64, kind: NodeKind]]
      starts = newSeq[int](players)
      diagonalMines = 0
    let centre = float64(map.side - 1) / 2
    for i, node in map.nodes:
      let origin = map.mines[i].origin
      let mirror = tile2(node.centre.y.int32, node.centre.x.int32)
      slots.add (arctan2(float64(node.centre.y) - centre,
        float64(node.centre.x) - centre), node.kind)
      case node.kind
      of SpawnNode:
        inc starts[node.player]
        doAssert node.parent == -1 and node.centre != mirror
        doAssert map.mines[i].gold == MainMineGold
        let hall = map.hallOrigin[node.player]
        doAssert hall == tile2(node.centre.x.int32 - hallFootprint.width div 2,
          node.centre.y.int32 - hallFootprint.depth div 2)
      of CentralExpansionNode:
        doAssert node.player == -1 and node.parent == -1
        doAssert map.mines[i].gold == ExpansionMineGold
        if node.centre == mirror: inc diagonalMines
      of ExpansionNode:
        doAssert false, "Ring expansions should be shared."
      var matched = false
      for j, other in map.nodes:
        if other.kind != node.kind or other.centre != mirror: continue
        if node.kind == SpawnNode:
          doAssert map.teams[node.player] != map.teams[other.player]
        doAssert map.mines[j].origin == tile2(origin.y.int32, origin.x.int32)
        doAssert map.mines[j].gold == map.mines[i].gold
        matched = true
        break
      doAssert matched, "Ring node lacks a diagonal mirror."
    for count in starts: doAssert count == 1
    doAssert diagonalMines == 2
    slots.sort(proc(a, b: typeof(slots[0])): int = cmp(a.angle, b.angle))
    for i, slot in slots:
      doAssert slot.kind != slots[(i + 1) mod slots.len].kind,
        "Every neighbor pair around the ring needs one expansion."
    if players == 2:
      # Either side of the ring must still connect the bases if the other is cut.
      let first = map.nodes[0].centre
      let second = map.nodes[1].centre
      for half in [-1'i32, 1'i32]:
        var
          reached = newSeq[bool](map.passable.len)
          frontier = @[first]
        reached[map.tileIndex(first)] = true
        while frontier.len > 0 and not reached[map.tileIndex(second)]:
          let current = frontier.pop()
          for direction in [0, 2, 4, 6]:
            let
              (dx, dy) = StepOffsets[direction]
              x = current.x.int32 + dx
              y = current.y.int32 + dy
            if not map.inGrid(x, y) or (x == y and (x - middle) * half >= 0):
              continue
            let index = map.tileIndex(x, y)
            if not reached[index] and map.passable[index] != 0 and map.treeWood[index] == 0:
              reached[index] = true
              frontier.add tile2(x, y)
        doAssert reached[map.tileIndex(second)]

  let
    map = generateMap(-117, teams.len, settings, teams)
    repeated = generateMap(-117, teams.len, settings, teams)
    world = newWorld(map, TickRate * 60)
    site = map.centralHallOrigin
  doAssert map.hash == repeated.hash and map.mines == repeated.mines
  doAssert map.nodes == repeated.nodes and map.hallOrigin == repeated.hallOrigin
  doAssert map.kinds != generateMap(42, teams.len, settings, teams).kinds
  doAssert world.canPlace(0, TownHallBuilding, site.x.int32, site.y.int32)
  for player, team in teams:
    doAssert world.diplomacy.teamFor(player.int32) == team

  let duel = generateMap(low(int32), 2, settings)
  let opening = newWorld(duel, TickRate * 60)
  for player in 0 ..< duel.hallOrigin.len:
    let
      hall = duel.hallOrigin[player]
      mine = opening.buildings[opening.buildingIndex(duel.mines[player].id)]
    doAssert opening.buildingVisible(player.int32, mine)
    for dy in 0 ..< hallFootprint.depth:
      for dx in 0 ..< hallFootprint.width:
        doAssert not inMineExclusion(hall.x.int32 + dx, hall.y.int32 + dy,
          mine.origin, mine.footprint)

  let
    distant = MapSettings(layout: RingLayout, size: 32, minDistance: 180)
    spaced = generateMap(42, 4, distant)
  spaced.validateMap()
  doAssert spaced.side == generatedMapSide(42, 4, distant)
  for invalid in [@[0'i32, 1, 0], @[0'i32, 0, 0, 1], @[0'i32, 0, 1, 2]]:
    var rejected = false
    try: discard generateMap(DefaultSeed, invalid.len, settings, invalid)
    except LvdError: rejected = true
    doAssert rejected
  var oversizedRejected = false
  try: discard generatedMapSide(DefaultSeed, 206_000, settings)
  except LvdError: oversizedRejected = true
  doAssert oversizedRejected

echo "Testing Island sizing, mirrored coastlines, and two-mine expansions"
block islandLayout:
  let
    settings = MapSettings(layout: IslandLayout)
    teams = [7'i32, 3, 3, 7, 7, 3, 7, 3]
  var previousSide: int32
  for players in [2, 4, teams.len, 20]:
    let
      map = generateMap(DefaultSeed, players, settings,
        if players == teams.len: @teams else: @[])
      middle = map.side div 2
      centre = float64(map.side - 1) / 2
      world = newWorld(map, TickRate * 60)
    map.validateMap()
    doAssert map.side > previousSide and map.height == map.side
    doAssert map.side == generatedMapSide(DefaultSeed, players, settings)
    previousSide = map.side
    if players in [4, 8]:
      let ringSide = generatedMapSide(DefaultSeed, players, MapSettings(layout: RingLayout))
      doAssert map.side * 100 in ringSide * 77 .. ringSide * 83
    doAssert map.hallOrigin.len == players and map.teams.len == players
    doAssert map.nodes.len == players * 3 and map.mines.len == map.nodes.len
    doAssert map.terrain.len == 2 and map.terrain[1].water
    let
      ground = map.terrain[0]
      water = map.terrain[1]
    var
      landRocks = 0
      centralWood = 0
    for y in 0 ..< map.side:
      for x in 0 ..< map.side:
        let
          index = map.tileIndex(x, y)
          mirrored = map.tileIndex(y, x)
        doAssert map.passable[index] == map.passable[mirrored]
        doAssert map.kinds[index] == map.kinds[mirrored]
        doAssert map.heights[index] == map.heights[mirrored]
        doAssert map.treeWood[index] == map.treeWood[mirrored]
        doAssert (map.passable[index] != 0) == isWalkable(0, x, y)
        if map.kinds[index] == uint8(MarshTile):
          let
            waterX = x.int + ground.originX - water.originX
            waterY = y.int + ground.originZ - water.originZ
          doAssert map.passable[index] == 0 and map.treeWood[index] == 0
          doAssert not map.buildableTerrain(index)
          doAssert waterX in 0 ..< water.width and waterY in 0 ..< water.depth
          doAssert water.tiles[waterY * water.width + waterX].exists
          doAssert not isWalkable(1, waterX, waterY)
        elif map.kinds[index] == uint8(RockTile):
          inc landRocks
        if abs(x - middle) <= 3 and abs(y - middle) <= 3 and map.treeWood[index] > 0:
          inc centralWood
    doAssert map.kinds[map.tileIndex(0, 0)] == uint8(MarshTile)
    doAssert map.kinds[map.tileIndex(map.side - 1, map.side - 1)] == uint8(MarshTile)
    doAssert centralWood >= 25 and landRocks > 0

    var
      slots: seq[tuple[angle: float64, kind: NodeKind]]
      starts = newSeq[int](players)
      expansionSites: seq[Tile2]
      deposits: seq[seq[MineSpot]]
    for i, node in map.nodes:
      let
        mine = map.mines[i]
        mirrored = tile2(node.centre.y.int32, node.centre.x.int32)
        targetOrigin = tile2(mine.origin.y.int32, mine.origin.x.int32)
        angle = arctan2(float64(node.centre.y) - centre, float64(node.centre.x) - centre)
      doAssert mine.id == FirstMineId + i.int32
      case node.kind
      of SpawnNode:
        doAssert node.player in 0 ..< players
        inc starts[node.player]
        slots.add (angle, node.kind)
        doAssert mine.gold == MainMineGold
        doAssert map.teams[node.player] ==
          (if players == teams.len: teams[node.player] else: int32(node.player mod 2))
        doAssert world.buildingVisible(node.player, world.buildings[world.buildingIndex(mine.id)])
      of CentralExpansionNode:
        doAssert node.player == -1
        let site = expansionSites.find(node.centre)
        if site < 0:
          slots.add (angle, node.kind)
          expansionSites.add node.centre
          deposits.add @[mine]
        else:
          deposits[site].add mine
      of ExpansionNode:
        doAssert false, "Island expansion mines must be shared."
      var mirrorFound = false
      for j, other in map.nodes:
        if other.kind == node.kind and other.centre == mirrored and
            map.mines[j].origin == targetOrigin and map.mines[j].gold == mine.gold:
          if node.kind == SpawnNode:
            doAssert map.teams[node.player] != map.teams[other.player]
          mirrorFound = true
          break
      doAssert mirrorFound
    for count in starts:
      doAssert count == 1
    doAssert expansionSites.len == players
    slots.sort(proc(a, b: typeof(slots[0])): int = cmp(a.angle, b.angle))
    for i, slot in slots:
      doAssert slot.kind != slots[(i + 1) mod slots.len].kind
    for i, site in expansionSites:
      let mines = deposits[i]
      doAssert mines.len == 2 and mines[0].origin != mines[1].origin
      doAssert mines[0].gold == ExpansionMineGold and mines[1].gold == ExpansionMineGold
      var hallFits = false
      for y in site.y.int32 - 11 .. site.y.int32 + 11:
        for x in site.x.int32 - 11 .. site.x.int32 + 11:
          if world.canPlace(TownHallBuilding, x, y):
            hallFits = true
            break
        if hallFits: break
      doAssert hallFits, "Island expansion has no usable Town Hall site."

  let
    first = generateMap(-117, teams.len, settings, teams)
    repeated = generateMap(-117, teams.len, settings, teams)
  doAssert first.hash == repeated.hash and first.mines == repeated.mines
  doAssert first.nodes == repeated.nodes and first.kinds == repeated.kinds

echo "Testing Island's open shore and preserved interior forest"
block coastalIsland:
  let settings = MapSettings(layout: CoastalIslandLayout)
  for players in [2, 4, 8, 20]:
    let
      classic = generateMap(DefaultSeed, players, MapSettings(layout: IslandLayout))
      map = generateMap(DefaultSeed, players, settings)
      middle = map.side div 2
    doAssert map.side == classic.side
    doAssert map.side == generatedMapSide(DefaultSeed, players, settings)
    doAssert map.nodes == classic.nodes and map.mines == classic.mines
    doAssert map.hallOrigin == classic.hallOrigin and map.teams == classic.teams
    doAssert map.centralHallOrigin == classic.centralHallOrigin
    doAssert map.heights == classic.heights

    # The old road and its clearings separate the inside trees from the coast.
    var
      interior = newSeq[bool](map.passable.len)
      frontier = @[tile2(middle, middle)]
    interior[map.tileIndex(middle, middle)] = true
    while frontier.len > 0:
      let current = frontier.pop()
      for direction in [0, 2, 4, 6]:
        let
          (dx, dy) = StepOffsets[direction]
          x = current.x.int32 + dx
          y = current.y.int32 + dy
        if not map.inGrid(x, y): continue
        let index = map.tileIndex(x, y)
        if interior[index] or classic.kinds[index] notin [uint8(TreeTile), uint8(RockTile)]:
          continue
        interior[index] = true
        frontier.add tile2(x, y)

    var
      coastalGrass = 0
      coastalRocks = 0
      interiorTrees = 0
    for y in 0 ..< map.side:
      for x in 0 ..< map.side:
        let
          index = map.tileIndex(x, y)
          mirrored = map.tileIndex(y, x)
          kind = map.kinds[index]
          oldKind = classic.kinds[index]
        doAssert kind == map.kinds[mirrored]
        doAssert map.treeWood[index] == map.treeWood[mirrored]
        doAssert map.passable[index] == map.passable[mirrored]
        doAssert (map.passable[index] != 0) == isWalkable(0, x, y)
        doAssert map.terrain[1].tiles[index].exists == classic.terrain[1].tiles[index].exists
        if interior[index] or oldKind notin [uint8(TreeTile), uint8(RockTile)]:
          doAssert kind == oldKind and map.treeWood[index] == classic.treeWood[index]
          if interior[index] and map.treeWood[index] > 0: inc interiorTrees
        else:
          doAssert map.treeWood[index] == 0
          doAssert kind in [uint8(GrassTile), uint8(RockTile)]
          doAssert (map.passable[index] != 0) == (kind == uint8(GrassTile))
          if kind == uint8(GrassTile): inc coastalGrass
          else: inc coastalRocks
    doAssert interiorTrees > 0 and coastalRocks > 0 and coastalGrass > 3 * coastalRocks

echo "Testing Chokepoint team halves, opening economies, and the single approach"
block chokepointLayout:
  let
    settings = MapSettings(layout: ChokepointLayout)
    teams = [7'i32, 3, 3, 7, 7, 3]
    hall = BuildingTable[TownHallBuilding].footprint
    mineFootprint = BuildingTable[GoldMineBuilding].footprint
  var previousSide: int32
  for players in [2, 4, teams.len, 20]:
    let
      map = generateMap(DefaultSeed, players, settings,
        if players == teams.len: @teams else: @[])
      middle = map.side div 2
    doAssert map.side > previousSide
    doAssert map.side == generatedMapSide(DefaultSeed, players, settings)
    previousSide = map.side
    doAssert map.hallOrigin.len == players and map.teams.len == players
    doAssert map.centralHallOrigin == tile2(-1, -1)
    doAssert map.nodes.len == players * 2 and map.mines.len == map.nodes.len
    for player, team in map.teams:
      doAssert team == (if players == teams.len: teams[player] else: int32(player mod 2))
      doAssert (map.hallOrigin[player].x.int32 < middle) == (team == map.teams[0])
    for y in map.topRow ..< map.topRow + map.height:
      for x in 0 ..< middle:
        let
          index = map.tileIndex(x, y)
          mirrored = map.tileIndex(map.side - 1 - x, y)
        doAssert map.passable[index] == map.passable[mirrored]
        doAssert map.kinds[index] == map.kinds[mirrored]
        doAssert map.heights[index] == map.heights[mirrored]
        doAssert map.treeWood[index] == map.treeWood[mirrored]
        doAssert (map.passable[index] != 0) == isWalkable(0, x, y)

  let
    map = generateMap(-117, teams.len, settings, teams)
    repeated = generateMap(-117, teams.len, settings, teams)
    world = newWorld(map, TickRate * 60)
  doAssert map.hash == repeated.hash and map.nodes == repeated.nodes
  doAssert map.hallOrigin == repeated.hallOrigin and map.mines == repeated.mines
  var
    startingMines = newSeq[MineSpot](teams.len)
    expansionMines = newSeq[MineSpot](teams.len)
  for i, node in map.nodes:
    let mine = map.mines[i]
    doAssert mine.id == FirstMineId + i.int32
    doAssert node.player in 0 ..< teams.len
    case node.kind
    of SpawnNode:
      doAssert startingMines[node.player].id == NoEntity
      doAssert node.parent == -1 and mine.gold == MainMineGold
      startingMines[node.player] = mine
    of ExpansionNode:
      doAssert expansionMines[node.player].id == NoEntity
      doAssert node.parent in 0 ..< map.nodes.len and mine.gold == ExpansionMineGold
      let parent = map.nodes[node.parent]
      doAssert parent.kind == SpawnNode and parent.player == node.player
      expansionMines[node.player] = mine
    of CentralExpansionNode:
      doAssert false, "The field must have no contested mine."
  for player, team in teams:
    doAssert startingMines[player].id.isMineId and expansionMines[player].id.isMineId
    doAssert world.diplomacy.teamFor(player.int32) == team
    let
      origin = map.hallOrigin[player]
      counterpart = tile2(map.side - hall.width - origin.x.int32, origin.y.int32)
      opponent = map.hallOrigin.find(counterpart)
      mainMine = world.buildings[world.buildingIndex(startingMines[player].id)]
    doAssert opponent >= 0 and teams[opponent] != team
    doAssert world.buildingVisible(player.int32, mainMine)
    for dy in 0 ..< hall.depth:
      for dx in 0 ..< hall.width:
        doAssert not inMineExclusion(origin.x.int32 + dx, origin.y.int32 + dy,
          mainMine.origin, mainMine.footprint)
    for mines in [startingMines, expansionMines]:
      let site = mines[player].origin
      doAssert mines[opponent].origin == tile2(
        map.side - mineFootprint.width - site.x.int32, site.y.int32)

  let
    middle = map.side div 2
    field = tile2(middle, map.topRow + map.height div 2)
    fieldTop = map.topRow + map.height div 3
    fieldBottom = map.topRow + map.height * 2 div 3
  for y in fieldTop ..< fieldBottom:
    for x in middle - 12 .. middle + 11:
      let index = map.tileIndex(x, y)
      doAssert map.passable[index] == 1 and map.treeWood[index] == 0
      doAssert map.kinds[index] == uint8(GrassTile)
      doAssert world.canPlace(FarmBuilding, x, y)

  var front = -1'i32
  for player, origin in map.hallOrigin:
    if teams[player] == teams[0]:
      front = max(front, origin.x.int32)
  doAssert front == map.hallOrigin[0].x.int32
  var
    gate = -1'i32
    gateRows: seq[int32]
  for x in front ..< middle:
    var rows: seq[int32]
    for y in map.topRow ..< map.topRow + map.height:
      if map.passable[map.tileIndex(x, y)] == 1:
        rows.add y
    if rows.len > 0 and (gateRows.len == 0 or rows.len < gateRows.len):
      gate = x
      gateRows = rows
  doAssert gate >= front and gate - front < (middle - front) div 2
  doAssert gateRows.len < (fieldBottom - fieldTop)
  doAssert gateRows[^1] - gateRows[0] + 1 == gateRows.len

  # Cut only the opening adjacent to the frontline hall. Use underlying
  # terrain walkability so even harvesting all wood cannot create a bypass.
  var
    reached = newSeq[bool](map.passable.len)
    frontier = @[field]
  reached[map.tileIndex(field)] = true
  while frontier.len > 0:
    let current = frontier.pop()
    for direction in [0, 2, 4, 6]:
      let
        (dx, dy) = StepOffsets[direction]
        x = current.x.int32 + dx
        y = current.y.int32 + dy
      if not map.inGrid(x, y) or (x == gate and y in gateRows): continue
      let index = map.tileIndex(x, y)
      if reached[index] or map.passable[index] == 0: continue
      reached[index] = true
      frontier.add tile2(x, y)
  var protected = 0
  for player, origin in map.hallOrigin:
    if teams[player] != teams[0]:
      doAssert reached[map.tileIndex(origin)]
    elif origin.x.int32 != front:
      doAssert origin.x.int32 + hall.width < gate
      doAssert not reached[map.tileIndex(origin)]
      inc protected
  doAssert protected == teams.len div 2 - 1

  let
    distant = MapSettings(layout: ChokepointLayout, size: 32, minDistance: 98)
    spaced = generateMap(42, teams.len, distant, teams)
  doAssert spaced.side == generatedMapSide(42, teams.len, distant)
  for invalid in [@[0'i32, 1, 0], @[0'i32, 0, 0, 1], @[0'i32, 0, 1, 2]]:
    var rejected = false
    try: discard generateMap(DefaultSeed, invalid.len, settings, invalid)
    except LvdError: rejected = true
    doAssert rejected

echo "Testing Chokepoint's woodland edges and contested field mines"
block woodlandChokepoint:
  let
    settings = MapSettings(layout: WoodlandChokepointLayout)
    roster = @[7'i32, 3, 3, 7, 7, 3]
    players = roster.len
    map = generateMap(DefaultSeed, players, settings, roster)
    world = newWorld(map, TickRate * 60)
    mineFootprint = BuildingTable[GoldMineBuilding].footprint
    middle = map.side div 2
    gateY = map.topRow + map.height div 2
  doAssert generateMap(DefaultSeed, players, settings, roster).hash == map.hash
  doAssert generatedMapSide(DefaultSeed, 2, settings) < map.side
  doAssert generatedMapSide(DefaultSeed, 20, settings) > map.side
  doAssert map.nodes.len == players * 3 and map.mines.len == map.nodes.len

  proc clearTile(x, y: int32): bool =
    let index = map.tileIndex(x, y)
    map.passable[index] != 0 and map.treeWood[index] == 0

  var fieldWidths: seq[int32]
  for y in map.topRow + 1 ..< map.topRow + map.height - 1:
    for x in middle - 8 .. middle + 7:
      doAssert map.kinds[map.tileIndex(x, y)] == uint8(GrassTile)
      doAssert clearTile(x, y)
    if abs(y - gateY) > 15:
      var left = middle
      while left > 0 and clearTile(left - 1, y): dec left
      let treeline = map.tileIndex(left - 1, y)
      doAssert map.kinds[treeline] == uint8(TreeTile) and map.treeWood[treeline] > 0
      doAssert map.passable[treeline] != 0, "The woods can be cleared for passage."
      fieldWidths.add middle - left
    for x in 1'i32 ..< middle:
      let
        index = map.tileIndex(x, y)
        mirror = map.tileIndex(map.side - 1 - x, y)
      doAssert map.kinds[index] != uint8(RockTile)
      doAssert map.kinds[index] == map.kinds[mirror]
      doAssert map.treeWood[index] == map.treeWood[mirror]
      doAssert map.passable[index] == map.passable[mirror]
  doAssert fieldWidths.max - fieldWidths.min >= 3

  var contested: seq[MineSpot]
  for i, node in map.nodes:
    if node.kind != CentralExpansionNode: continue
    let mine = map.mines[i]
    doAssert node.player == -1 and mine.gold == 12_000
    doAssert clearTile(node.centre.x, node.centre.y)
    doAssert world.buildings[world.buildingIndex(mine.id)].owner == -1
    contested.add mine
  doAssert contested.len == players
  for mine in contested:
    let reflected = tile2(map.side - mineFootprint.width - mine.origin.x.int32,
      mine.origin.y.int32)
    var paired = false
    for other in contested:
      paired = paired or other.origin == reflected
    doAssert paired
    var hallFits = false
    for y in mine.origin.y.int32 - 9 .. mine.origin.y.int32 + 9:
      for x in mine.origin.x.int32 - 9 .. mine.origin.x.int32 + 9:
        if world.canPlace(TownHallBuilding, x, y):
          hallFits = true
          break
      if hallFits: break
    doAssert hallFits, "A contested mine must have room for an expansion hall."
  doAssert world.canPlace(TownHallBuilding, map.centralHallOrigin.x.int32,
    map.centralHallOrigin.y.int32)

  let frontX = map.hallOrigin[0].x.int32
  var
    gateX = -1'i32
    gateRows: seq[int32]
  for x in frontX ..< middle:
    var openRows: seq[int32]
    for y in map.topRow ..< map.topRow + map.height:
      if clearTile(x, y): openRows.add y
    if gateY in openRows and (gateRows.len == 0 or openRows.len < gateRows.len):
      gateX = x
      gateRows = openRows
  doAssert gateX - frontX in 0'i32 .. 10'i32
  doAssert gateRows.len * 3 < map.height
  doAssert gateRows[^1] - gateRows[0] + 1 == gateRows.len

  var
    reached = newSeq[bool](map.passable.len)
    frontier = @[tile2(middle, gateY)]
  reached[map.tileIndex(frontier[0])] = true
  while frontier.len > 0:
    let current = frontier.pop()
    for direction in [0, 2, 4, 6]:
      let
        (dx, dy) = StepOffsets[direction]
        x = current.x.int32 + dx
        y = current.y.int32 + dy
      if not map.inGrid(x, y) or x == gateX or not clearTile(x, y): continue
      let index = map.tileIndex(x, y)
      if reached[index]: continue
      reached[index] = true
      frontier.add tile2(x, y)
  for player, origin in map.hallOrigin:
    if roster[player] != roster[0]:
      doAssert reached[map.tileIndex(origin)]
    elif origin.x.int32 != frontX:
      doAssert origin.x.int32 < gateX and not reached[map.tileIndex(origin)]

echo "Testing compact Chokepoint dimensions, gates, and expansion sites"
block compactChokepoint:
  let
    legacy = MapSettings(layout: WoodlandChokepointLayout)
    settings = MapSettings(layout: CompactChokepointLayout)
    mineSize = BuildingTable[GoldMineBuilding].footprint

  proc fieldWidth(map: MapData): int32 =
    ## At the gate row, the grass field ends at the road through each entrance.
    let
      middle = map.side div 2
      row = map.topRow + map.height div 2
    var left = middle
    while left > 0 and map.kinds[map.tileIndex(left - 1, row)] == uint8(GrassTile):
      dec left
    2 * (middle - left)

  for players in [2, 4, 6, 8, 10, 12, 20]:
    let
      oldMap = generateMap(DefaultSeed, players, legacy)
      map = generateMap(DefaultSeed, players, settings)
      width = map.fieldWidth()
      leftGate = (map.side - width) div 2 - 1
      gateY = map.topRow + map.height div 2
    doAssert abs(5 * map.side - 4 * oldMap.side) <= 20
    doAssert abs(5 * map.height - 4 * oldMap.height) <= 20
    doAssert abs(2 * width - oldMap.fieldWidth()) <= 2
    doAssert map.side == generatedMapSide(DefaultSeed, players, settings)
    doAssert map.hallOrigin.len == players and map.mines.len == oldMap.mines.len

    var gateRows: seq[int32]
    for y in map.topRow + 1 ..< map.topRow + map.height - 1:
      let
        gate = map.tileIndex(leftGate, y)
        mirror = map.tileIndex(map.side - 1 - leftGate, y)
      doAssert map.passable[gate] == map.passable[mirror]
      doAssert map.treeWood[gate] == map.treeWood[mirror]
      if map.passable[gate] != 0 and map.treeWood[gate] == 0:
        gateRows.add y
    doAssert gateY in gateRows and gateRows.len < map.height div 2
    doAssert gateRows[^1] - gateRows[0] + 1 == gateRows.len

    for i, mine in map.mines:
      doAssert mine.gold == oldMap.mines[i].gold
      let mirror = tile2(map.side - mineSize.width - mine.origin.x.int32, mine.origin.y.int32)
      var foundMirror = false
      for other in map.mines:
        foundMirror = foundMirror or (other.origin == mirror and other.gold == mine.gold)
      doAssert foundMirror

    if players in [2, 6, 12]:
      let world = newWorld(map, TickRate * 60)
      for i, node in map.nodes:
        let mine = map.mines[i]
        if node.kind == SpawnNode:
          doAssert world.buildingVisible(node.player, world.buildings[world.buildingIndex(mine.id)])
          continue
        var hallFits = false
        for y in mine.origin.y.int32 - 9 .. mine.origin.y.int32 + 9:
          for x in mine.origin.x.int32 - 9 .. mine.origin.x.int32 + 9:
            if world.canPlace(TownHallBuilding, x, y):
              hallFits = true
              break
          if hallFits: break
        doAssert hallFits, "Each compact expansion needs room for a Town Hall."

  let distant = MapSettings(layout: CompactChokepointLayout, minDistance: 98)
  for players in [2, 6, 12]:
    let map = generateMap(42, players, distant)
    doAssert map.side == generatedMapSide(42, players, distant)

echo "Testing radial Gold Rush starts, rear expansions, and contested gold"
block goldRush:
  let
    settings = MapSettings(layout: GoldRushLayout)
    roster = @[7'i32, 7, 3, 3, 7, 3]
    map = generateMap(DefaultSeed, roster.len, settings, roster)
    opening = newWorld(map, TickRate * 60)
    centre = map.side div 2
  doAssert map.teams == roster
  doAssert map.nodes.len == 3 * roster.len and map.mines.len == map.nodes.len
  doAssert map.side == generatedMapSide(DefaultSeed, roster.len, settings)
  doAssert map.side > generatedMapSide(DefaultSeed, 4, settings)
  doAssert map.side < generatedMapSide(DefaultSeed, 16, settings)
  let repeated = generateMap(DefaultSeed, roster.len, settings, roster)
  doAssert map.hash == repeated.hash and map.mines == repeated.mines

  var
    bearings: seq[tuple[angle: float64, player: int32]]
    rearExpansions = newSeq[int](roster.len)
    neutralRadii: seq[float64]
    closestStart = Inf
  for i, node in map.nodes:
    let
      mine = map.mines[i]
      x = node.centre.x.int32 - centre
      y = node.centre.y.int32 - centre
      radius = sqrt(float64(x * x + y * y))
    case node.kind
    of SpawnNode:
      closestStart = min(closestStart, radius)
      bearings.add (arctan2(float64(y), float64(x)), node.player)
      doAssert node.parent == -1 and mine.gold == MainMineGold
      let building = opening.buildings[opening.buildingIndex(mine.id)]
      doAssert opening.buildingVisible(node.player, building)
    of ExpansionNode:
      inc rearExpansions[node.player]
      doAssert node.parent in 0 ..< map.nodes.len
      let
        start = map.nodes[node.parent]
        sx = start.centre.x.int32 - centre
        sy = start.centre.y.int32 - centre
      doAssert start.kind == SpawnNode and start.player == node.player
      doAssert x * sx + y * sy > sx * sx + sy * sy
      doAssert abs(x * sy - y * sx) <= abs(x) + abs(y) + abs(sx) + abs(sy)
    of CentralExpansionNode:
      doAssert node.player == -1 and node.parent == -1
      doAssert opening.buildings[opening.buildingIndex(mine.id)].owner == -1
      neutralRadii.add radius
    if node.kind != SpawnNode:
      doAssert mine.gold == ExpansionMineGold
      var hallFits = false
      for hallY in mine.origin.y.int32 - 9 .. mine.origin.y.int32 + 9:
        for hallX in mine.origin.x.int32 - 9 .. mine.origin.x.int32 + 9:
          if opening.canPlace(TownHallBuilding, hallX, hallY):
            hallFits = true
            break
        if hallFits: break
      doAssert hallFits, "Each expansion should have room for a Town Hall."
  doAssert bearings.len == roster.len and neutralRadii.len == roster.len
  for count in rearExpansions: doAssert count == 1
  doAssert neutralRadii.max < closestStart
  let hub = map.tileIndex(centre, centre)
  doAssert map.passable[hub] == 1 and map.treeWood[hub] == 0
  bearings.sort(proc(a, b: typeof(bearings[0])): int = cmp(a.angle, b.angle))
  for i, first in bearings:
    let second = bearings[(i + 1) mod bearings.len]
    doAssert roster[first.player] != roster[second.player]
    let sweep = second.angle - first.angle + (if i == bearings.high: 2 * PI else: 0)
    doAssert abs(sweep - 2 * PI / float64(roster.len)) < 0.06

  let
    cross = generateMap(DefaultSeed, 4, settings)
    middle = cross.side div 2
  var cardinal: seq[int32]
  for node in cross.nodes:
    if node.kind != SpawnNode: continue
    let
      x = node.centre.x.int32 - middle
      y = node.centre.y.int32 - middle
    doAssert (x == 0) xor (y == 0)
    let direction = if x != 0: sgn(x).int32 else: 2 * sgn(y).int32
    doAssert direction notin cardinal
    cardinal.add direction
  doAssert cardinal.len == 4

echo "Testing compact Gold Rush, coastal starts, and impassable water"
block waterGoldRush:
  let
    legacy = MapSettings(layout: GoldRushLayout)
    settings = MapSettings(layout: WaterGoldRushLayout)
  for players in [4, 8]:
    let
      oldMap = generateMap(DefaultSeed, players, legacy)
      map = generateMap(DefaultSeed, players, settings)
      world = newWorld(map, TickRate * 60)
      hub = map.side div 2
    doAssert map.side * 100 in oldMap.side * 68 .. oldMap.side * 72
    doAssert map.side == generatedMapSide(DefaultSeed, players, settings)
    doAssert map.hallOrigin.len == players and map.teams == oldMap.teams
    doAssert map.nodes.len == oldMap.nodes.len and map.mines.len == oldMap.mines.len
    doAssert map.terrain.len == 2 and not map.terrain[0].water and map.terrain[1].water
    let
      ground = map.terrain[0]
      water = map.terrain[1]
    var interiorWater = 0
    for y in 0 ..< map.side:
      for x in 0 ..< map.side:
        let
          index = map.tileIndex(x, y)
          waterX = x.int + ground.originX - water.originX
          waterY = y.int + ground.originZ - water.originZ
          wet = map.kinds[index] == uint8(MarshTile)
        doAssert (map.passable[index] != 0) == isWalkable(0, x, y)
        doAssert waterX in 0 ..< water.width and waterY in 0 ..< water.depth
        doAssert water.tiles[waterY * water.width + waterX].exists == wet
        if not wet: continue
        doAssert not isWalkable(1, waterX, waterY)
        doAssert map.passable[index] == 0 and map.treeWood[index] == 0
        doAssert not map.buildableTerrain(index)
        if abs(x - hub) < map.side div 3 and abs(y - hub) < map.side div 3:
          inc interiorWater
    doAssert interiorWater > 0 and map.kinds[map.tileIndex(0, 0)] == uint8(MarshTile)
    doAssert map.buildableTerrain(map.tileIndex(hub, hub))
    for i, node in map.nodes:
      let mine = map.mines[i]
      doAssert node.kind == oldMap.nodes[i].kind and node.player == oldMap.nodes[i].player
      doAssert mine.gold == oldMap.mines[i].gold
      if node.kind == SpawnNode:
        let
          hall = map.hallOrigin[node.player]
          building = world.buildings[world.buildingIndex(mine.id)]
        doAssert world.buildingVisible(node.player, building)
        var wood = 0
        for y in hall.y.int32 - 22 .. hall.y.int32 + 22:
          for x in hall.x.int32 - 22 .. hall.x.int32 + 22:
            if map.inGrid(x, y) and map.treeWood[map.tileIndex(x, y)] > 0:
              inc wood
        doAssert wood >= 40
        continue
      if node.kind == ExpansionNode:
        let
          home = map.nodes[node.parent]
          homeX = home.centre.x.int32 - hub
          homeY = home.centre.y.int32 - hub
          rearX = node.centre.x.int32 - hub
          rearY = node.centre.y.int32 - hub
        doAssert home.kind == SpawnNode and home.player == node.player
        doAssert rearX * homeX + rearY * homeY > homeX * homeX + homeY * homeY
      block legalHall:
        for y in mine.origin.y.int32 - 9 .. mine.origin.y.int32 + 9:
          for x in mine.origin.x.int32 - 9 .. mine.origin.x.int32 + 9:
            if world.canPlace(TownHallBuilding, x, y): break legalHall
        doAssert false, "Each compact Gold Rush expansion needs room for a Town Hall."

  let
    distant = MapSettings(layout: WaterGoldRushLayout, minDistance: 98)
    map = generateMap(42, 6, distant)
  doAssert map.side == generatedMapSide(42, 6, distant)

proc checkMeadowLayout(layout: MapLayout) =
  let
    settings = MapSettings(layout: layout)
    roster = @[7'i32, 7, 3, 3, 7, 3]
    map = generateMap(DefaultSeed, roster.len, settings, roster)
    repeated = generateMap(DefaultSeed, roster.len, settings, roster)
    varied = generateMap(47, roster.len, settings, roster)
    world = newWorld(map, TickRate * 60)
  doAssert map.teams == roster
  doAssert map.hash == repeated.hash and map.nodes == repeated.nodes
  doAssert map.mines == repeated.mines
  doAssert map.nodes != varied.nodes and map.treeWood != varied.treeWood
  doAssert map.side == generatedMapSide(DefaultSeed, roster.len, settings)
  doAssert map.side > generatedMapSide(DefaultSeed, 2, settings)
  doAssert map.side < generatedMapSide(DefaultSeed, 16, settings)
  doAssert map.mines.len == 2 * roster.len + 1 and map.mines.len == map.nodes.len

  var
    grass, clumps: int
    seen = newSeq[bool](map.passable.len)
  for y in 0'i32 ..< map.side:
    for x in 0'i32 ..< map.side:
      let
        index = map.tileIndex(x, y)
        reflected = map.tileIndex(y, x)
      doAssert map.passable[index] == map.passable[reflected]
      doAssert map.kinds[index] == map.kinds[reflected]
      doAssert map.treeWood[index] == map.treeWood[reflected]
      doAssert map.heights[index] == map.heights[reflected]
      if map.kinds[index] == uint8(GrassTile) and map.passable[index] != 0: inc grass
      if map.treeWood[index] == 0 or seen[index]: continue
      inc clumps
      seen[index] = true
      var frontier = @[tile2(x, y)]
      while frontier.len > 0:
        let current = frontier.pop()
        for direction in [0, 2, 4, 6]:
          let
            (dx, dy) = StepOffsets[direction]
            neighbour = tile2(current.x.int32 + dx, current.y.int32 + dy)
          if not map.inGrid(neighbour): continue
          let next = map.tileIndex(neighbour)
          if not seen[next] and map.treeWood[next] > 0:
            seen[next] = true
            frontier.add neighbour
  doAssert grass * 3 > map.passable.len * 2
  doAssert clumps >= roster.len

  var expansions = newSeq[int](roster.len)
  for index, node in map.nodes:
    let
      mine = map.mines[index]
      reflectedCentre = tile2(node.centre.y.int32, node.centre.x.int32)
      reflectedMine = tile2(mine.origin.y.int32, mine.origin.x.int32)
      building = world.buildings[world.buildingIndex(mine.id)]
    if node.kind == CentralExpansionNode:
      doAssert node == map.nodes[^1] and node.player == -1
      doAssert node.centre == reflectedCentre and mine.origin == reflectedMine
      doAssert building.owner == -1
    else:
      var mirrored = false
      for otherIndex, other in map.nodes:
        if other.kind == node.kind and other.centre == reflectedCentre and
            map.mines[otherIndex].origin == reflectedMine:
          doAssert roster[node.player] != roster[other.player]
          doAssert mine.gold == map.mines[otherIndex].gold
          mirrored = true
          break
      doAssert mirrored
    case node.kind
    of SpawnNode:
      let aboveDiagonal = node.centre.x.int32 > node.centre.y.int32
      let firstSpawn = map.nodes[0].centre
      doAssert aboveDiagonal == ((firstSpawn.x.int32 > firstSpawn.y.int32) ==
        (roster[node.player] == roster[0]))
      doAssert mine.gold == MainMineGold and world.buildingVisible(node.player, building)
    of ExpansionNode:
      inc expansions[node.player]
      let parent = map.nodes[node.parent]
      doAssert parent.kind == SpawnNode and parent.player == node.player
      doAssert mine.gold == ExpansionMineGold
    of CentralExpansionNode: discard
    if node.kind != SpawnNode:
      var hallFits = false
      for hallY in mine.origin.y.int32 - 9 .. mine.origin.y.int32 + 9:
        for hallX in mine.origin.x.int32 - 9 .. mine.origin.x.int32 + 9:
          if world.canPlace(TownHallBuilding, hallX, hallY):
            hallFits = true
            break
        if hallFits: break
      doAssert hallFits, "Every Meadow expansion should support a Town Hall."
  for count in expansions: doAssert count == 1

echo "Testing Meadow's mirrored starts, open ground, and scattered groves"
for layout in [MeadowLayout, CompactMeadowLayout]:
  checkMeadowLayout(layout)

echo "Testing the smaller Meadow dimensions"
block compactMeadowSize:
  let
    legacy = MapSettings(layout: MeadowLayout)
    compact = MapSettings(layout: CompactMeadowLayout)
  for players in [2, 6, 12]:
    let
      oldSide = generatedMapSide(DefaultSeed, players, legacy)
      newSide = generatedMapSide(DefaultSeed, players, compact)
      map = generateMap(DefaultSeed, players, compact)
    doAssert map.side == newSide and newSide mod 2 == 0
    doAssert newSide * 100 in oldSide * 68 .. oldSide * 72

  let
    distant = MapSettings(layout: CompactMeadowLayout, size: 128, minDistance: 90)
    map = generateMap(42, 6, distant)
  doAssert map.side == generatedMapSide(42, 6, distant)
  doAssert map.side >= distant.size

echo "Testing invalid settings and damaged maps"
for settings in [MapSettings(size: 0), MapSettings(expansions: -1),
  MapSettings(minDistance: 0), MapSettings(size: MaximumMapSide + 1)]:
    var caught = false
    try:
      discard generateMap(1, 2, settings)
    except LvdError:
      caught = true
    doAssert caught
block noPlayers:
  var caught = false
  try:
    discard generateMap(1, 0)
  except LvdError:
    caught = true
  doAssert caught
block blockedHall:
  var map = generateMap(DefaultSeed, 3)
  map.passable[map.tileIndex(map.hallOrigin[2])] = 0
  var caught = false
  try:
    map.validateMap()
  except LvdError:
    caught = true
  doAssert caught

echo "LvD node maps passed"
