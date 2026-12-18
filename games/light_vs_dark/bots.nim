## Light vs Dark overlord scripting: the whole surface a BASIC program has
## on the simulation.
##
## One VM per player, not per unit. Every command carries an entity
## identifier and is refused unless the calling player owns that entity, so
## the captured `playerId` in the host closures is the entire authorisation
## boundary.
##
## Observations come from a snapshot taken once per decision rather than from
## live state. That keeps indices stable while a script issues commands that
## kill things, and it is where fog of war is applied.

import
  std/[algorithm, math, tables],
  bassy,
  polyworld/[policyhosts, llms, mailboxes, bodies, metrics, profiles],
  content, maps, passiveresearch,
  sim, replays, scriptlines, fortifications, tactics, mappings

when defined(coworld):
  import polyworld/coworld

const
  ObservedBuilding* = 1'i32
  ObservedUnit* = 2'i32
  ObservedMine* = 3'i32
  ObservedTree* = 4'i32
  ObservedCorpse* = 5'i32

  FlagIdle* = 1'i32
    ## The unit is taking no orders, or the structure is finished.
  FlagUnderConstruction* = 2'i32
  FlagOrderFailed* = 4'i32
    ## The unit's last order was abandoned. Own units only.
  FlagDropOff* = 8'i32
  FlagCarrying* = 16'i32
  FlagNeedsBuilder* = 32'i32
  FlagRaisableCorpse = 64'i32

  MaxObservedTrees* = 64
    ## A forested map has thousands of tree tiles. Reporting them all would
    ## swamp both the snapshot and the script's instruction budget, so only
    ## the closest few are listed and `nearestTree` covers the rest.

type
  Observed* = object
    id*: int32
      ## Entity identifier, or the flat tile index for a tree.
    kind*: int32
      ## 1 structure, 2 unit, 3 gold mine, 4 tree, 5 corpse.
    owner*: int32
      ## Zero-based player slot, or -1 for neutral resources.
    sub*: int32
      ## `UnitKind.ord` or `BuildingKind.ord`.
    x*, y*: int32
    hp*, maxHp*: int32
    state*: int32
    flags*: int32
    resource*: int32
      ## Last known mine gold, carried resources, tree wood or corpse ticks left.
    mineAssignment*: int32
      ## The worker's mine throughout its round trip. Own units only.
  OverlordDataSlot = enum
    DataSelfPlayer,
    DataEnemyPlayer,
    DataWorldTick,
    DataGold,
    DataWood,
    DataFoodUsed,
    DataFoodCap,
    DataObsCount,
    DataOwnUnits,
    DataOwnBuildings,
    DataHomeX,
    DataHomeY,
    DataMapSize,
    DataDecisionPeriod,
    DataPlayerCount,
    DataEnemyHomeX,
    DataEnemyHomeY,
    DataNeighborCount,
    DataTickRate
  SurrenderStrength = object
    canRecover, defended: bool
    fighters, fighterHp: int64
    gold, wood: int64
    producers: set[BuildingKind]
  ObservedPoisonCloud* = object
    owner*, x*, y*, radius*, ticksLeft*, nextTick*: int32
  ObservedProjectile* = object
    kind*, owner*, x*, y*, targetX*, targetY*, ticksLeft*, targetId*: int32
  TreeSnapshotEntry = object
    id, x, y: int32
  PlayerTreeCache = object
    valid: bool
    worldPtr: pointer
    restoreEpoch: uint64
    mapHash: uint64
    side: int32
    home: Tile2
    treeEditsLen: int
    lastTick: int32
    trees: seq[TreeSnapshotEntry]
  PlayerNeighborCache = object
    valid: bool
    worldPtr: pointer
    mapHash: uint64
    playerCount: int
    defeatedMask: uint64
    ranked: seq[int32]

const
  OverlordDataNames: array[OverlordDataSlot, string] = [
    "selfPlayer",
    "enemyPlayer",
    "worldTick",
    "gold",
    "wood",
    "foodUsed",
    "foodCap",
    "obsCount",
    "ownUnits",
    "ownBuildings",
    "homeX",
    "homeY",
    "mapSize",
    "decisionPeriod",
    "playerCount",
    "enemyHomeX",
    "enemyHomeY",
    "neighborCount",
    "tickRate"
  ]

const
  MaxDenseObsSlots = 65536

var
  activeGame: Game
  activePlayer: int32
  snapshot: seq[Observed]
  snapshotHome: Tile2
  enemyBuildingsBuf: seq[Observed]
  enemyUnitsBuf: seq[Observed]
  neutralMinesBuf: seq[Observed]
  corpsesBuf: seq[Observed]
  obsLookupGen: uint32
  obsUnitGen, obsBldgGen, obsMineGen: seq[uint32]
  obsUnitIdx, obsBldgIdx, obsMineIdx: seq[int32]
  obsOverflow: Table[int32, int32]
  neutralMineStart, neutralMineEnd: int
  playerTreeCaches: seq[PlayerTreeCache]
  playerNeighborCaches: seq[PlayerNeighborCache]
  pingSnapshot: seq[MapPing]
  pingSnapshotReady: bool
  poisonCloudSnapshot: seq[ObservedPoisonCloud]
  poisonCloudSnapshotReady: bool
  projectileSnapshot: seq[ObservedProjectile]
  projectileSnapshotReady: bool
  neighbors: seq[int32]
  ownUnitCount, ownBuildingCount: int32
  overlordDataIds: array[OverlordDataSlot, int32]

proc bindOverlordData(program: Program) =
  ## Resolves host data slots once so think ticks do not allocate names.
  for slot, name in OverlordDataNames:
    overlordDataIds[slot] = program.hostDataIndex(name)
    doAssert overlordDataIds[slot] >= 0, "missing host data " & name

template game(): World = activeGame.world

proc readPingSnapshot(player: int32): lent seq[MapPing] =
  ## Lazily captures the visible pings when a policy first inspects them.
  if not pingSnapshotReady:
    pingSnapshot = activeGame.activeMapPings(player)
    pingSnapshotReady = true
  pingSnapshot

proc readPoisonCloudSnapshot(player: int32): lent seq[ObservedPoisonCloud] =
  ## Lazily captures visible active Poison Clouds (3x3 area, hurts friend & foe).
  if not poisonCloudSnapshotReady:
    poisonCloudSnapshot.setLen(0)
    let w = activeGame.world
    for effect in w.spellEffects:
      if effect.kind != PoisonCloudSpell or effect.expiresTick <= w.tick:
        continue
      var visibleCloud = false
      for dy in -PoisonCloudRadius .. PoisonCloudRadius:
        for dx in -PoisonCloudRadius .. PoisonCloudRadius:
          let
            tx = effect.origin.x.int32 + dx
            ty = effect.origin.y.int32 + dy
          if w.map.inGrid(tx, ty) and w.visible(player, tx, ty):
            visibleCloud = true
            break
        if visibleCloud:
          break
      if not visibleCloud:
        continue
      poisonCloudSnapshot.add ObservedPoisonCloud(
        owner: effect.owner,
        x: effect.origin.x.int32,
        y: effect.origin.y.int32,
        radius: PoisonCloudRadius,
        ticksLeft: effect.expiresTick - w.tick,
        nextTick: max(0'i32, effect.nextTick - w.tick)
      )
    poisonCloudSnapshotReady = true
  poisonCloudSnapshot

proc readProjectileSnapshot(player: int32): lent seq[ObservedProjectile] =
  ## Lazily captures visible in-flight splash projectiles (Catapult/Bomber
  ## SiegeStone and Cannon Tower CannonShell).
  if not projectileSnapshotReady:
    projectileSnapshot.setLen(0)
    let w = activeGame.world
    for shot in w.projectiles:
      if shot.kind notin {SiegeStone, CannonShell}:
        continue
      if shot.impactTick <= shot.launchTick or w.tick < shot.launchTick or
          w.tick >= shot.impactTick:
        continue
      let
        duration = max(1'i32, shot.impactTick - shot.launchTick)
        progress = clamp(
          float32(w.tick - shot.launchTick) / float32(duration),
          0.0'f32, 1.0'f32
        )
        curX = shot.origin.x.toFloat32 +
          (shot.destination.x.toFloat32 - shot.origin.x.toFloat32) * progress
        curY = shot.origin.y.toFloat32 +
          (shot.destination.y.toFloat32 - shot.origin.y.toFloat32) * progress
        cx = clamp(floor(curX).int32, 0'i32, w.map.side - 1)
        cy = clamp(floor(curY).int32, 0'i32, w.map.side - 1)
        tx = clamp(floor(shot.destination.x.toFloat32).int32, 0'i32, w.map.side - 1)
        ty = clamp(floor(shot.destination.y.toFloat32).int32, 0'i32, w.map.side - 1)
      if shot.owner != player and
          not w.visible(player, cx, cy) and
          not w.visible(player, tx, ty):
        continue
      projectileSnapshot.add ObservedProjectile(
        kind: shot.kind.ord.int32,
        owner: shot.owner,
        x: cx,
        y: cy,
        targetX: tx,
        targetY: ty,
        ticksLeft: shot.impactTick - w.tick,
        targetId: shot.targetId
      )
    projectileSnapshotReady = true
  projectileSnapshot

## Snapshot

proc unitFlags(unit: Unit, own: bool): int32 {.inline.} =
  ## Packs idle, failed-order, and carrying bits for one snapshot unit.
  if unit.state == UnitIdle and unit.spellReleaseTick == 0 and
      (not own or (not unit.hasGoal and unit.orderQueue.len == 0)):
    result = result or FlagIdle
  if own and unit.orderFailed:
    result = result or FlagOrderFailed
  if unit.carryGold > 0 or unit.carryWood > 0:
    result = result or FlagCarrying

proc buildingFlags(structure: ptr Building): int32 {.inline.} =
  if structure.state == BuildingComplete:
    result = result or FlagIdle
  if structure.state == BuildingUnderConstruction:
    result = result or FlagUnderConstruction
  let stats = addr BuildingTable[structure.kind]
  if stats.dropOffGold or stats.dropOffWood:
    result = result or FlagDropOff

proc observeUnitDirect(unit: Unit, own: bool): Observed {.inline.} =
  ## Copies one unit into the decision snapshot without cloning its path.
  Observed(
    id: unit.id,
    kind: ObservedUnit,
    owner: unit.owner,
    sub: int32(unit.kind.ord),
    x: int32(unit.tile.x),
    y: int32(unit.tile.y),
    hp: unit.hp,
    maxHp: unitOf(unit.owner, unit.kind).hp,
    state: int32(unit.state.ord),
    flags: unitFlags(unit, own),
    resource: unit.carryGold + unit.carryWood,
    mineAssignment: if own: unit.sourceId else: NoEntity
  )

proc observeBuilding(structure: ptr Building, knownGold = 0'i32): Observed {.inline.} =
  Observed(
    id: structure.id,
    kind: if structure.owner < 0: ObservedMine else: ObservedBuilding,
    owner: structure.owner,
    sub: int32(structure.kind.ord),
    x: int32(structure.origin.x),
    y: int32(structure.origin.y),
    hp: structure.hp,
    maxHp: structure.maxHp,
    state: int32(structure.state.ord),
    flags: buildingFlags(structure),
    resource: knownGold
  )

proc resetObsLookup() {.inline.} =
  inc obsLookupGen
  if obsLookupGen == 0'u32:
    if obsUnitGen.len > 0:
      zeroMem(obsUnitGen[0].addr, obsUnitGen.len * sizeof(uint32))
    if obsBldgGen.len > 0:
      zeroMem(obsBldgGen[0].addr, obsBldgGen.len * sizeof(uint32))
    if obsMineGen.len > 0:
      zeroMem(obsMineGen[0].addr, obsMineGen.len * sizeof(uint32))
    obsLookupGen = 1'u32
  if obsOverflow.len > 0:
    obsOverflow.clear()

proc recordObsIndex(id, snapIdx: int32) {.inline.} =
  ## Preserves first-match lookup semantics for non-tree snapshot entries.
  let gen = obsLookupGen
  if id >= FirstUnitId:
    let slot = int(id - FirstUnitId)
    if slot < MaxDenseObsSlots:
      if slot >= obsUnitGen.len:
        let newLen = min(max(slot + 1, max(256, obsUnitGen.len * 2)), MaxDenseObsSlots)
        obsUnitGen.setLen(newLen)
        obsUnitIdx.setLen(newLen)
      if obsUnitGen[slot] != gen:
        obsUnitGen[slot] = gen
        obsUnitIdx[slot] = snapIdx
      return
  elif id >= FirstBuildingId:
    let slot = int(id - FirstBuildingId)
    if slot < MaxDenseObsSlots:
      if slot >= obsBldgGen.len:
        let newLen = min(max(slot + 1, max(128, obsBldgGen.len * 2)), MaxDenseObsSlots)
        obsBldgGen.setLen(newLen)
        obsBldgIdx.setLen(newLen)
      if obsBldgGen[slot] != gen:
        obsBldgGen[slot] = gen
        obsBldgIdx[slot] = snapIdx
      return
  elif id >= FirstMineId:
    let slot = int(id - FirstMineId)
    if slot < MaxDenseObsSlots:
      if slot >= obsMineGen.len:
        let newLen = min(max(slot + 1, max(64, obsMineGen.len * 2)), MaxDenseObsSlots)
        obsMineGen.setLen(newLen)
        obsMineIdx.setLen(newLen)
      if obsMineGen[slot] != gen:
        obsMineGen[slot] = gen
        obsMineIdx[slot] = snapIdx
      return
  if id notin obsOverflow:
    obsOverflow[id] = snapIdx

proc lookupObsIndex(id: int32): int32 {.inline.} =
  let gen = obsLookupGen
  if id >= FirstUnitId:
    let slot = int(id - FirstUnitId)
    if slot < obsUnitGen.len and obsUnitGen[slot] == gen:
      return obsUnitIdx[slot]
    if obsOverflow.len == 0:
      return -1'i32
  elif id >= FirstBuildingId:
    let slot = int(id - FirstBuildingId)
    if slot < obsBldgGen.len and obsBldgGen[slot] == gen:
      return obsBldgIdx[slot]
    if obsOverflow.len == 0:
      return -1'i32
  elif id >= FirstMineId:
    let slot = int(id - FirstMineId)
    if slot < obsMineGen.len and obsMineGen[slot] == gen:
      return obsMineIdx[slot]
    if obsOverflow.len == 0:
      return -1'i32
  if obsOverflow.len > 0:
    return obsOverflow.getOrDefault(id, -1'i32)
  -1'i32

proc appendObservedBuf(buf: seq[Observed]) {.inline.} =
  if buf.len == 0:
    return
  let
    base = snapshot.len
    count = buf.len
  snapshot.setLen(base + count)
  copyMem(snapshot[base].addr, buf[0].unsafeAddr, count * sizeof(Observed))
  for k in 0 ..< count:
    recordObsIndex(buf[k].id, int32(base + k))

proc rankedNeighbors*(w: World, player: int32): seq[int32] =
  ## Sorts living opponents by starting-base distance, then player ID.
  let origin = w.map.hallOrigin[player]
  for other, side in w.players:
    if other != player and not side.defeated:
      result.add int32(other)
  proc distance(other: int32): int64 =
    ## Uses squared distance without BASIC decimal coercion or hidden intel.
    let
      tile = w.map.hallOrigin[other]
      dx = int64(tile.x) - int64(origin.x)
      dy = int64(tile.y) - int64(origin.y)
    dx * dx + dy * dy
  result.sort(proc(first, second: int32): int =
    ## Makes equal-distance neighbors deterministic.
    result = cmp(distance(first), distance(second))
    if result == 0:
      result = cmp(first, second)
  )

proc buildSnapshot(w: World, player: int32) =
  ## Rebuilds this decision's view of the world in a canonical order: own
  ## structures, own units, then whatever of the enemy's is visible, then
  ## neutral mines, the nearest trees, and visible organic remains.
  snapshot.setLen(0)
  resetObsLookup()
  ownBuildingCount = 0
  ownUnitCount = 0

  let
    nPlayers = w.players.len
    pIdx = int(player)
    side = w.map.side
    minY = w.map.topRow
    maxY = minY + w.map.height
    visStamp = if pIdx < w.visibleStamp.len: addr w.visibleStamp[pIdx] else: nil
    visGen = if pIdx < w.visionGeneration.len: w.visionGeneration[pIdx] else: 0'u32
  var defeatedMask = 0'u64
  for i in 0 ..< nPlayers:
    if w.players[i].defeated:
      defeatedMask = defeatedMask or (1'u64 shl i)

  if playerNeighborCaches.len <= pIdx:
    playerNeighborCaches.setLen(pIdx + 1)
  let nCache = addr playerNeighborCaches[pIdx]
  if not (nCache.valid and nCache.worldPtr == cast[pointer](w) and
      nCache.mapHash == w.map.hash and nCache.playerCount == nPlayers and
      nCache.defeatedMask == defeatedMask):
    nCache.ranked = w.rankedNeighbors(player)
    nCache.worldPtr = cast[pointer](w)
    nCache.mapHash = w.map.hash
    nCache.playerCount = nPlayers
    nCache.defeatedMask = defeatedMask
    nCache.valid = true
  neighbors.setLen(nCache.ranked.len)
  for i in 0 ..< nCache.ranked.len:
    neighbors[i] = nCache.ranked[i]

  enemyBuildingsBuf.setLen(0)
  neutralMinesBuf.setLen(0)
  var
    home = tile2(side div 2, side div 2)
    foundHome = false

  for i in 0 ..< w.buildings.len:
    let structure = addr w.buildings[i]
    if structure.owner == player:
      if not foundHome and structure.kind == TownHallBuilding:
        home = structure.origin
        foundHome = true
      if structure.state != BuildingDying:
        var entry = observeBuilding(structure)
        if structure.state == BuildingUnderConstruction and
            w.activeBuilderFor(structure[]) < 0:
          entry.flags = entry.flags or FlagNeedsBuilder
        recordObsIndex(entry.id, int32(snapshot.len))
        snapshot.add entry
        inc ownBuildingCount
    elif structure.owner < 0:
      neutralMinesBuf.add observeBuilding(structure, w.knownMineGold(player, structure[]))
    elif structure.state != BuildingDying and visStamp != nil:
      var vis = false
      let
        ox = int32(structure.origin.x)
        oy = int32(structure.origin.y)
        x1 = ox + structure.footprint.width
        y1 = oy + structure.footprint.depth
      block checkVis:
        for y in oy ..< y1:
          if y < minY or y >= maxY:
            continue
          let row = y * side
          for x in ox ..< x1:
            if x >= 0 and x < side and visStamp[][row + x] == visGen:
              vis = true
              break checkVis
      if vis:
        enemyBuildingsBuf.add observeBuilding(structure)
  snapshotHome = home

  enemyUnitsBuf.setLen(0)
  corpsesBuf.setLen(0)
  for i in 0 ..< w.units.len:
    let unit {.cursor.} = w.units[i]
    if unit.owner == player:
      if unit.state != UnitDying:
        recordObsIndex(unit.id, int32(snapshot.len))
        snapshot.add observeUnitDirect(unit, true)
        inc ownUnitCount
    elif unit.state != UnitDying and not unit.isInsideBuilding and visStamp != nil:
      let
        ux = int32(unit.tile.x)
        uy = int32(unit.tile.y)
      if ux >= 0 and ux < side and uy >= minY and uy < maxY and
          visStamp[][uy * side + ux] == visGen:
        enemyUnitsBuf.add observeUnitDirect(unit, false)
    if unit.isRaisableRemains and visStamp != nil:
      let
        ux = int32(unit.tile.x)
        uy = int32(unit.tile.y)
      if ux >= 0 and ux < side and uy >= minY and uy < maxY and
          visStamp[][uy * side + ux] == visGen:
        corpsesBuf.add Observed(
          id: unit.id, kind: ObservedCorpse, owner: unit.owner,
          sub: unit.kind.ord.int32, x: ux, y: uy,
          maxHp: unitOf(unit.owner, unit.kind).hp,
          state: UnitDying.ord.int32, resource: unit.deathTicks,
          flags: if w.corpseReadyToRaise(unit): FlagRaisableCorpse else: 0
        )

  appendObservedBuf(enemyBuildingsBuf)
  appendObservedBuf(enemyUnitsBuf)
  neutralMineStart = snapshot.len
  appendObservedBuf(neutralMinesBuf)
  neutralMineEnd = snapshot.len

  ## Nearest trees to the player's home, capped. Ties break on tile index so
  ## two identical worlds always list the same ones.
  if playerTreeCaches.len <= pIdx:
    playerTreeCaches.setLen(pIdx + 1)
  let
    tCache = addr playerTreeCaches[pIdx]
    treeEditsLen = w.knownTreeEdits(player).len
  var usedTreeCache = false
  if tCache.valid and tCache.worldPtr == cast[pointer](w) and
      tCache.restoreEpoch == w.restoreEpoch and
      tCache.mapHash == w.map.hash and tCache.side == side and
      tCache.home == home and tCache.treeEditsLen == treeEditsLen and
      w.tick >= tCache.lastTick:
    let snapStart = snapshot.len
    var allAlive = true
    for entry in tCache.trees:
      let wood = w.knownTreeWood(player, entry.id)
      if wood <= 0:
        allAlive = false
        break
      snapshot.add Observed(id: entry.id, kind: ObservedTree, owner: -1,
        x: entry.x, y: entry.y, resource: wood)
    if allAlive:
      tCache.lastTick = w.tick
      usedTreeCache = true
    else:
      snapshot.setLen(snapStart)

  if not usedTreeCache:
    tCache.trees.setLen(0)
    var treeCount = 0
    block trees:
      for radius in 0'i32 ..< side:
        let
          left = home.x.int32 - radius
          right = home.x.int32 + radius
          top = home.y.int32 - radius
          bottom = home.y.int32 + radius
        for y in max(0'i32, top) .. min(side - 1, bottom):
          let row = y * side
          template observeTree(column: int32) =
            let
              index = row + column
              wood = w.knownTreeWood(player, index)
            if wood > 0:
              tCache.trees.add TreeSnapshotEntry(id: index, x: column, y: y)
              snapshot.add Observed(id: index, kind: ObservedTree, owner: -1,
                x: column, y: y, resource: wood)
              inc treeCount
              if treeCount == MaxObservedTrees:
                break trees
          if y == top or y == bottom:
            for x in max(0'i32, left) .. min(side - 1, right):
              observeTree(x)
          else:
            if left in 0'i32 ..< side: observeTree(left)
            if right in 0'i32 ..< side: observeTree(right)
    tCache.valid = true
    tCache.worldPtr = cast[pointer](w)
    tCache.restoreEpoch = w.restoreEpoch
    tCache.mapHash = w.map.hash
    tCache.side = side
    tCache.home = home
    tCache.treeEditsLen = treeEditsLen
    tCache.lastTick = w.tick

  appendObservedBuf(corpsesBuf)

proc playerSnapshot*(world: World, player: int32): lent seq[Observed] =
  ## Borrow the same fog-filtered view as a BASIC decision until the next snapshot.
  buildSnapshot(world, player)
  snapshot

## Host surface

proc overlordLimits*(): Limits =
  ## Budgets one decision.
  ##
  ## Sized so both players fit inside one simulation tick with room to spare,
  ## keeping headless runs far above real time. The ceiling is
  ## deliberately reachable: a naive scan of every unit against every other
  ## unit will exceed it and fail the script, which is the pressure that
  ## pushes authors onto `nearestEnemy` and friends.
  result = defaultLimits()
  result.maxStrings = 2048
  result.maxStringLength = 64 * 1024
  result.maxStringBytes = 512 * 1024
  result.maxSourceBytes = 512 * 1024
  result.maxCodeInstructions = 200_000
  result.maxArrays = 128
  result.maxArrayElements = 131_072
  result.maxGlobals = 2_048
  result.maxHostData = 64
  result.maxHostFunctions = 256
  result.maxRoutines = 256
  result.maxParameters = 16
  result.maxRegisters = 512
  result.maxSyntaxDepth = 32
  result.maxCallDepth = 24
  result.maxMemoryBytes = 16 * 1024 * 1024
  result.maxInstructions = 300_000
  result.maxWorkUnits = 400_000
  result.maxPrintBytes = 8 * 1024
  result.maxPrintEvents = 512

proc observedAt(index: int32): Observed =
  ## Reads one snapshot entry, or a zeroed entry when out of range.
  if index < 0 or index >= snapshot.len:
    return Observed(owner: -1)
  snapshot[index]

proc scriptUnit(w: World, player, id: int32): int32 =
  ## Limits live order and cargo readers to this player's living units.
  let index = w.unitIndex(id)
  if index < 0: return -1
  let unit = w.units[index]
  if unit.owner != player or unit.hp <= 0 or unit.state == UnitDying: return -1
  index

proc scriptProduction(w: World, player, id: int32): Building =
  ## Limits live production and rally readers to owned buildings and plans.
  let building = w.productionSite(id)
  if building.id != NoEntity and building.owner == player and building.hp > 0 and
      building.state != BuildingDying:
    result = building

proc miningAssignments(game: Game, player: int32): CountTable[int32] =
  ## Counts owned workers throughout their round trip, including relay orders.
  for slot in ownBuildingCount ..< ownBuildingCount + ownUnitCount:
    let index = game.world.unitIndex(snapshot[slot].id)
    if index >= 0:
      let unit = game.world.units[index]
      if unit.hp > 0 and unit.sourceId.isMineId:
        result.inc unit.sourceId
  for action in game.submissions:
    if action.playerId == player and action.kind == ActionHarvest and
        action.second == 0 and not action.append:
      result.inc action.first

proc miningCapacity*(w: World, player, routeCost: int32): int32 =
  ## Estimates the workers needed to occupy every mining slot continuously.
  if routeCost < 0:
    return 0
  let distance = int64(routeCost) * FixedScale
  var cycle = int64(MineTicks + DepositTicks)
  for carrying in [false, true]:
    let speed = int64(int32(w.unitMoveSpeed(player, PeonUnit, carrying)))
    let costPerTick = speed * OrthogonalCost
    cycle += (distance + costPerTick - 1) div costPerTick
  int32((cycle * MinersPerMine + MineTicks - 1) div MineTicks)

proc alliedCombatTarget(w: World, player: int32, origin: Tile2): int32 =
  ## Finds a visible enemy to engage in support of another allied player.
  var
    target = NoEntity
    bestPriority = 0
    bestDistance = int32.high
  proc consider(id: int32, tile: Tile2, priority: int) =
    ## Chooses the most urgent fight, then the closest visible threat.
    let distance = chebyshev(origin, tile)
    if priority > bestPriority or (priority == bestPriority and
        (distance < bestDistance or (distance == bestDistance and id < target))):
      bestPriority = priority
      bestDistance = distance
      target = id
  for entry in snapshot:
    if entry.kind != ObservedUnit or entry.owner == player or
        UnitState(entry.state) notin {UnitChasing, UnitAttacking}:
      continue
    let isAlly = w.diplomacy.relation(player, entry.owner).state == Allied
    if not isAlly and not w.atWar(player, entry.owner):
      continue
    let attacker = w.units[w.unitIndex(entry.id)]
    let victim = attacker.targetId
    var owner = -1'i32
    if victim.isUnitId:
      let index = w.unitIndex(victim)
      if w.unitVisible(player, index):
        owner = w.units[index].owner
    elif victim.isBuildingId:
      let index = w.buildingIndex(victim)
      if index >= 0 and w.buildings[index].state != BuildingDying and
          w.buildingVisible(player, w.buildings[index]):
        owner = w.buildings[index].owner
    if not w.atWar(entry.owner, owner):
      continue
    if isAlly and w.atWar(player, owner):
      consider(victim, w.entityTile(victim), 1)
    elif not isAlly and w.diplomacy.relation(player, owner).state == Allied:
      let priority = if attacker.state == UnitAttacking: 3 else: 2
      consider(entry.id, attacker.tile, priority)
  for reveal in w.rangedReveals:
    if w.diplomacy.relation(player, reveal.recipient).state != Allied:
      continue
    let index = w.buildingIndex(reveal.sourceId)
    if index >= 0:
      let tower = w.buildings[index]
      if tower.state == BuildingComplete and w.atWar(player, tower.owner) and
          w.buildingVisible(player, tower):
        consider(tower.id, tower.origin, 3)
  target

proc deliverChat*(
  game: Game, sender, target: int, text: openArray[char], tick = -1'i32
): int32 =
  ## Records authoritative chat and routes broadcasts and direct messages.
  if sender notin 0 ..< game.inboxes.len or
    target < -2 or target == -1 or target >= game.inboxes.len or
    text.len == 0 or text.len > MaxChatBytes:
      return 0
  let id = receivedChatId(sender, target)
  for recipient in 0 ..< game.inboxes.len:
    if (target == -2 or recipient == target) and
      game.inboxes[recipient].count < MaxMailboxMessages:
        inc result
  if game.recorder != nil and (result > 0 or game.networked):
    var copy = newString(text.len)
    for i, ch in text:
      copy[i] = ch
    game.recorder.record(ReplayAction(
      kind: ActionChat,
      tick: uint32(if tick < 0: game.world.tick else: tick),
      playerId: int32(sender),
      target: int32(target),
      text: copy
    ))
  for recipient in 0 ..< game.inboxes.len:
    if target == -2 or recipient == target:
      discard game.inboxes[recipient].push(id, text)

proc sendChat*(game: Game, sender, target: int, text: openArray[char]): int32 =
  ## Networked mailboxes receive only authoritative relay deliveries.
  if game.replayMode or game.historyPlayback or
    (game.recorder != nil and (game.recorder.chatCount >= MaxReplayChats or
      game.recorder.data.actions.len >= MaxReplayActions)):
      return 0
  if not game.networked:
    return game.deliverChat(sender, target, text)
  if sender notin 0 ..< game.inboxes.len or target < -2 or target == -1 or
    target >= game.inboxes.len or text.len > MaxChatBytes or
    game.chatSubmissions.len >= 4096:
      return 0
  var copy = newString(text.len)
  for i, ch in text: copy[i] = ch
  game.chatSubmissions.add ChatSubmission(player: int32(sender),
    target: int32(target), text: copy)
  1

proc shouldSurrender*(w: World, player: int32): bool =
  ## Recognizes irreversible losses using own/allied assets and visible foes.
  if player notin 0 ..< w.players.len or w.over or
    w.players[player].defeated:
      return false
  var
    friendly = newSeq[bool](w.players.len)
    strength = newSeq[SurrenderStrength](w.players.len)
    hasEnemy = false
    visibleFighters, visibleHp: int64
  for other, side in w.players:
    if side.defeated:
      continue
    friendly[other] = other.int32 == player or
      w.diplomacy.sharesVision(player, other.int32)
    if friendly[other]:
      strength[other].gold = side.gold
      strength[other].wood = side.wood
    elif w.atWar(player, other.int32):
      hasEnemy = true
  if not hasEnemy:
    return false

  for unit in w.units:
    if unit.state == UnitDying or unit.hp <= 0:
      continue
    if friendly[unit.owner]:
      if unit.kind == PeonUnit:
        # A worker inside a mine or hall still provides a recovery path.
        strength[unit.owner].canRecover = true
      else:
        inc strength[unit.owner].fighters
        strength[unit.owner].fighterHp += unit.hp
    elif unit.kind != PeonUnit and not unit.kind.isSummon and
      w.atWar(player, unit.owner) and w.unitVisible(player, unit):
        # Visible health needs no hidden research or enemy economy queries.
        inc visibleFighters
        visibleHp += unit.hp

  for structure in w.buildings:
    if structure.owner < 0 or not friendly[structure.owner] or
      structure.state == BuildingDying or structure.hp <= 0:
        continue
    let owner = structure.owner
    if structure.state == BuildingUnderConstruction:
      # Cancelling a stranded construction site refunds its full cost.
      strength[owner].gold += BuildingTable[structure.kind].gold
      strength[owner].wood += BuildingTable[structure.kind].wood
    else:
      strength[owner].producers.incl structure.kind
      if structure.queueLength > 0:
        strength[owner].canRecover = true
      if structure.kind == TowerBuilding and
        (structure.towerUpgrade != NoTowerUpgrade or
        structure.towerUpgradeTicks > 0):
          strength[owner].defended = true

  for other in 0 ..< strength.len:
    if not friendly[other]:
      continue
    # Temporary research, food blocks, or missing tech cannot prove defeat.
    # Treat any funded surviving producer as a possible recovery path.
    for kind in UnitKind:
      if kind.isSummon:
        continue
      let stats = unitOf(other.int32, kind)
      if stats.trainedAt in strength[other].producers and
        strength[other].gold >= stats.gold and
        strength[other].wood >= stats.wood:
          strength[other].canRecover = true
    let guard = towerUpgradeStats(GuardTowerUpgrade)
    if TowerBuilding in strength[other].producers and
      strength[other].gold >= guard.gold and
      strength[other].wood >= guard.wood:
        strength[other].canRecover = true
    if other.int32 != player and (strength[other].canRecover or
      strength[other].defended or strength[other].fighters > 0):
        return false

  let own = strength[player]
  if own.canRecover or own.defended:
    return false
  if own.fighters == 0:
    return true
  # A tiny stranded remnant only concedes to an overwhelming visible army.
  own.fighters <= 2 and visibleFighters >= 8 and
    visibleHp >= own.fighterHp * 8

proc buildOverlordHost*(playerId: int32, llm: LlmClient = nil,
    policySlot = -1): Host =
  ## Builds the complete world-query and command interface for one player.
  ##
  ## The same builder makes both the compile-time schema and each player's
  ## live instance, because `initRuntime` validates every binding's arity and
  ## work cost against what the program was compiled with. Any drift between
  ## the two would fail at startup with an opaque binding error.
  ##
  ## Work costs are roughly proportional to what each call makes the host do,
  ## then rounded to something memorable. Commands that queue a path search
  ## cost far more than their own cycles, so a script's budget prices its
  ## demand on the simulation rather than only its own arithmetic.
  result = initPolicyHost(policySlot)
  let services = if llm == nil: newLlmClient(0, LlmConfig()) else: llm
  services.addFunctions(result)
  result.bindLineCommands(playerId, proc(): Game = activeGame)
  let sendChatProc: NumericHostProc = proc(args: openArray[Value]): Value =
    ## Sends script text through the game's routing rules (fire-and-forget).
    let player = int(playerId)
    let target = int32(args[0].asInt)
    activeGame.brains[player].runtime.withString(args[1], text):
      if activeGame.networked:
        discard activeGame.sendChat(player, int(target), text)
      elif activeGame.delayedBotActions.len < 4096:
        var copy = newString(text.len)
        for i, ch in text: copy[i] = ch
        activeGame.delayedBotActions.add ReplayAction(
          tick: uint32(activeGame.world.tick + max(0'i32, activeGame.botCommandDelayTicks)),
          playerId: playerId,
          kind: ActionChat,
          target: target,
          text: copy
        )
    0'i32
  let pullMailboxProc: NumericHostProc = proc(args: openArray[Value]): Value =
    ## Copies the oldest message into BASIC and consumes it on success.
    let player = int(playerId)
    activeGame.brains[player].runtime.pullMailboxString(activeGame.inboxes[player])
  let mailboxIdProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Returns the channel or DM sender of the last pulled message.
    activeGame.inboxes[int(playerId)].lastId
  let mailboxCountProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Counts this player's unread messages.
    int32(activeGame.inboxes[int(playerId)].count)
  let mailboxSelfProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Returns this player's zero-based mailbox address.
    int32(int(playerId))
  let mailboxPlayersProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Returns the number of player mailboxes in this game.
    int32(activeGame.inboxes.len)
  discard result.addFunction("sendChat", 2, sendChatProc, 256)
  discard result.addFunction("pullMailbox$", 0, pullMailboxProc, 256)
  discard result.addFunction("mailboxId", 0, mailboxIdProc, 4)
  discard result.addFunction("mailboxCount", 0, mailboxCountProc, 4)
  discard result.addFunction("mailboxSelf", 0, mailboxSelfProc, 4)
  discard result.addFunction("mailboxPlayers", 0, mailboxPlayersProc, 4)

  let sendMapPingProc: HostProc = proc(args: openArray[int32]): int32 =
    if activeGame.networked:
      discard activeGame.sendMapPing(playerId, args[0], args[1])
    else:
      activeGame.queueBotAction(ActionPing, playerId, NeutralPing.ord.int32,
        args[0], args[1])
    0'i32
  discard result.addFunction("sendMapPing", 2, sendMapPingProc, 60)

  let sendTypedMapPingProc: HostProc = proc(args: openArray[int32]): int32 =
    if args[2] notin 0'i32 .. int32(high(MapPingKind)): return 0
    if activeGame.networked:
      discard activeGame.sendMapPing(playerId, args[0], args[1], MapPingKind(args[2]))
    else:
      activeGame.queueBotAction(ActionPing, playerId, args[2], args[0], args[1])
    0'i32
  discard result.addFunction("sendTypedMapPing", 3, sendTypedMapPingProc, 60)

  let mapPingCountProc: HostProc = proc(args: openArray[int32]): int32 =
    int32(readPingSnapshot(playerId).len)
  discard result.addQuery("mapPingCount", 0, mapPingCountProc, 8)

  template pingReader(name: string, field: untyped) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let pings = readPingSnapshot(playerId)
      if args[0] < 0 or args[0] >= pings.len: return -1
      int32(pings[args[0]].field)
    discard result.addQuery(name, 1, callback, 8)
  pingReader("mapPingPlayer", player)
  pingReader("mapPingX", x)
  pingReader("mapPingY", y)
  pingReader("mapPingTick", tick)
  pingReader("mapPingKind", kind)

  let poisonCloudCountProc: HostProc = proc(args: openArray[int32]): int32 =
    int32(readPoisonCloudSnapshot(playerId).len)
  discard result.addQuery("poisonCloudCount", 0, poisonCloudCountProc, 8)

  template cloudReader(name: string, field: untyped) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let clouds = readPoisonCloudSnapshot(playerId)
      if args[0] < 0 or args[0] >= clouds.len: return -1
      int32(clouds[args[0]].field)
    discard result.addQuery(name, 1, callback, 8)
  cloudReader("poisonCloudOwner", owner)
  cloudReader("poisonCloudX", x)
  cloudReader("poisonCloudY", y)
  cloudReader("poisonCloudRadius", radius)
  cloudReader("poisonCloudTicksLeft", ticksLeft)
  cloudReader("poisonCloudNextTick", nextTick)

  let projectileCountProc: HostProc = proc(args: openArray[int32]): int32 =
    int32(readProjectileSnapshot(playerId).len)
  discard result.addQuery("projectileCount", 0, projectileCountProc, 8)

  template projectileReader(name: string, field: untyped) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let shots = readProjectileSnapshot(playerId)
      if args[0] < 0 or args[0] >= shots.len: return -1
      int32(shots[args[0]].field)
    discard result.addQuery(name, 1, callback, 8)
  projectileReader("projectileKind", kind)
  projectileReader("projectileOwner", owner)
  projectileReader("projectileX", x)
  projectileReader("projectileY", y)
  projectileReader("projectileTargetX", targetX)
  projectileReader("projectileTargetY", targetY)
  projectileReader("projectileTicksLeft", ticksLeft)
  projectileReader("projectileTargetId", targetId)

  for name in OverlordDataNames:
    discard result.addData(name)

  let shouldSurrenderProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Reads the conservative policy without issuing any command.
    int32(game.shouldSurrender(playerId))
  discard result.addQuery("shouldSurrender", 0, shouldSurrenderProc, 4000)
  let surrenderProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Concedes only the calling player's side through the delayed command queue.
    activeGame.queueBotAction(ActionSurrender, playerId, NoEntity)
    0'i32
  discard result.addFunction("surrender", 0, surrenderProc, 60)

  let neighborProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Reads this decision's nearest-to-farthest living opponent list.
    if args[0] >= 0 and args[0] < neighbors.len:
      neighbors[args[0]]
    else:
      -1
  discard result.addQuery("neighbor", 1, neighborProc, 3)

  template relationReader(name: string, value: untyped) =
    ## Binds a cheap reader of one authoritative relationship record.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      ## Reads the current relationship without consuming an offer.
      let pair {.inject.} = game.diplomacy.relation(playerId, args[0])
      value
    discard result.addQuery(name, 1, callback, 3)
  relationReader("relation", int32(pair.state.ord))
  relationReader("relationTicks", max(0'i32, pair.deadline - game.tick))
  relationReader("relationInitiator", pair.initiator)
  relationReader("sharesVision", int32(pair.state in {Allied, AllianceEnding}))
  relationReader("offerKind", int32(pair.offer.ord))
  relationReader("offerSender", pair.sender)
  relationReader("offerId", pair.offerId)
  relationReader("offerTicks", max(0'i32, pair.offerDeadline - game.tick))

  template diplomacyCommand(name: string, command: DiplomacyCommand,
      withOffer: static bool = false) =
    ## Submits one explicit diplomacy intent (fire-and-forget, delayed).
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let id = when withOffer: args[1] else: 0'i32
      activeGame.queueBotAction(ActionDiplomacy, playerId, NoEntity,
        args[0], int32(command.ord), id)
      0'i32
    discard result.addFunction(name, (if withOffer: 2 else: 1), callback, 40)
  diplomacyCommand("declareWar", DeclareWar)
  diplomacyCommand("withdrawWar", WithdrawWar)
  diplomacyCommand("offerPeace", OfferPeace)
  diplomacyCommand("offerAlliance", OfferAlliance)
  diplomacyCommand("acceptOffer", AcceptOffer, true)
  diplomacyCommand("declineOffer", DeclineOffer, true)
  diplomacyCommand("withdrawOffer", WithdrawOffer, true)
  diplomacyCommand("endAlliance", EndAlliance)

  ## Read-only queries let native BASIC inspect the snapshot directly.
  var sampleObs {.used.}: Observed
  let sampleOrigin {.used.} = cast[int](sampleObs.addr)
  template reader(readerName: string, field: untyped, defVal: int32 = 0'i32) =
    let callback: HostProc = proc(arguments: openArray[int32]): int32 =
      observedAt(arguments[0]).field
    when compiles(result.addRecordFieldQuery(
        readerName, 0'i32, int32(sizeof(Observed)), 0'i32, callback,
        flagMask = 0'i32, defaultValue = defVal, workUnits = 3)):
      let fOff = int32(cast[int](sampleObs.field.addr) - sampleOrigin)
      discard result.addRecordFieldQuery(
        readerName, 0'i32, int32(sizeof(Observed)), fOff, callback,
        flagMask = 0'i32, defaultValue = defVal, workUnits = 3
      )
    else:
      discard result.addQuery(readerName, 1, callback, 3)

  reader("obsId", id)
  reader("obsKind", kind)
  reader("obsOwner", owner, -1'i32)
  reader("obsSub", sub)
  reader("obsX", x)
  reader("obsY", y)
  reader("obsHp", hp)
  reader("obsMaxHp", maxHp)
  reader("obsState", state)
  reader("obsMineAssignment", mineAssignment)
  reader("obsResource", resource)

  ## Exposes each observed condition as an integer 1 or 0.
  let flagsOff {.used.} = int32(cast[int](sampleObs.flags.addr) - sampleOrigin)
  template flagReader(readerName: string, bit: int32) =
    let callback: HostProc = proc(arguments: openArray[int32]): int32 =
      int32((observedAt(arguments[0]).flags and bit) != 0)
    when compiles(result.addRecordFieldQuery(
        readerName, 0'i32, int32(sizeof(Observed)), flagsOff, callback,
        flagMask = bit, defaultValue = 0'i32, workUnits = 3)):
      discard result.addRecordFieldQuery(
        readerName, 0'i32, int32(sizeof(Observed)), flagsOff, callback,
        flagMask = bit, defaultValue = 0'i32, workUnits = 3
      )
    else:
      discard result.addQuery(readerName, 1, callback, 3)

  flagReader("obsIdle", FlagIdle)
  flagReader("obsUnderConstruction", FlagUnderConstruction)
  flagReader("obsFailed", FlagOrderFailed)
  flagReader("obsDropOff", FlagDropOff)
  flagReader("obsCarrying", FlagCarrying)
  flagReader("obsNeedsBuilder", FlagNeedsBuilder)
  flagReader("obsRaisable", FlagRaisableCorpse)

  let obsIndexOfProc: HostProc = proc(arguments: openArray[int32]): int32 =
    lookupObsIndex(arguments[0])
  discard result.addQuery("obsIndexOf", 1, obsIndexOfProc, 4)

  ## Derived queries. The host absorbs the scanning so a script does not have
  ## to spend its instruction budget on nested loops.
  let distanceProc: HostProc = proc(arguments: openArray[int32]): int32 =
    max(abs(arguments[0] - arguments[2]), abs(arguments[1] - arguments[3]))
  when compiles(result.addChebyshevDistanceQuery("distance", distanceProc, 2)):
    discard result.addChebyshevDistanceQuery("distance", distanceProc, 2)
  else:
    discard result.addQuery("distance", 4, distanceProc, 2)

  let nearestEnemyProc: HostProc = proc(
      arguments: openArray[int32]): int32 =
    let index = game.unitIndex(arguments[0])
    if index < 0:
      return NoEntity
    let unit = game.units[index]
    if unit.owner != playerId:
      return NoEntity
    let origin = unit.tile
    var best = int32.high
    for entry in snapshot:
      if not game.atWar(playerId, entry.owner):
        continue
      let distance = max(abs(entry.x - int32(origin.x)),
        abs(entry.y - int32(origin.y)))
      if distance < best or (distance == best and entry.id < result):
        best = distance
        result = entry.id
  discard result.addFunction("nearestEnemy", 1, nearestEnemyProc, 120)

  let combatMicroProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Issues a local combat order for a single owned troop when useful.
    activeGame.combatMicro(playerId, args[0])
  discard result.addFunction("combatMicro", 1, combatMicroProc, 400)

  let alliedCombatProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Reports a visible hostile combat target for allied reinforcements.
    if not game.map.inGrid(args[0], args[1]):
      return NoEntity
    game.alliedCombatTarget(playerId, tile2(args[0], args[1]))
  discard result.addFunction("alliedCombatTarget", 2, alliedCombatProc, 180)

  let towerSiteProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Scores tower positions through the existing terrain and build rules.
    let index = game.scriptUnit(playerId, args[0])
    if index < 0 or game.units[index].kind != PeonUnit or
        not game.map.inGrid(args[1], args[2]):
      return -1
    game.towerSite(playerId, args[0], tile2(args[1], args[2]))
  discard result.addFunction("towerSite", 3, towerSiteProc, 16000)

  let nearestOwnIdleProc: HostProc = proc(
      arguments: openArray[int32]): int32 =
    var best = int32.high
    for slot in ownBuildingCount ..< ownBuildingCount + ownUnitCount:
      let entry = addr snapshot[slot]
      if (entry.flags and FlagIdle) == 0:
        continue
      if arguments[0] >= 0 and entry.sub != arguments[0]:
        continue
      let distance = max(abs(entry.x - arguments[1]),
        abs(entry.y - arguments[2]))
      if distance < best or (distance == best and entry.id < result):
        best = distance
        result = entry.id
  discard result.addFunction("nearestOwnIdle", 3, nearestOwnIdleProc, 120)

  let nearestMineProc: HostProc = proc(arguments: openArray[int32]): int32 =
    var best = int32.high
    for slot in neutralMineStart ..< neutralMineEnd:
      let entry = addr snapshot[slot]
      if entry.resource <= 0:
        continue
      let distance = max(abs(entry.x - arguments[0]),
        abs(entry.y - arguments[1]))
      if distance < best or (distance == best and entry.id < result):
        best = distance
        result = entry.id
  discard result.addFunction("nearestMine", 2, nearestMineProc, 40)

  let nearestUnassignedMineProc: HostProc = proc(
      args: openArray[int32]): int32 =
    ## Finds the closest mine believed to have gold with no worker assigned by this player.
    let w = game()
    if not w.map.inGrid(args[0], args[1]) or args[2] < 0:
      return NoEntity
    let assigned = activeGame.miningAssignments(playerId)
    var best = int32.high
    for slot in neutralMineStart ..< neutralMineEnd:
      let entry = addr snapshot[slot]
      if entry.resource <= 0 or entry.hp <= 0 or assigned[entry.id] > 0:
        continue
      let distance = max(abs(entry.x - args[0]), abs(entry.y - args[1]))
      if distance <= args[2] and
          (distance < best or (distance == best and entry.id < result)):
        best = distance
        result = entry.id
  discard result.addFunction("nearestUnassignedMine", 3,
    nearestUnassignedMineProc, 160)

  var
    routeWorld: World
    routeRevision = -1'i32
    routeTreeEditsLen = -1
    routeMemory, routeRestore: uint64
    mineRoutes: Table[(int32, int32), int32]
  let nearestUnsaturatedMineProc: HostProc = proc(
      args: openArray[int32]): int32 =
    ## Fills close gold routes before assigning anyone to a longer trip.
    let w = game()
    if args[0] < 0:
      return NoEntity
    let treeEditsLen = w.knownTreeEdits(playerId).len
    if routeWorld != w or routeRevision != w.pathTerrainRevision or
        routeTreeEditsLen != treeEditsLen or
        routeMemory != w.buildingMemoryRevision(playerId) or routeRestore != w.restoreEpoch:
      routeWorld = w
      routeRevision = w.pathTerrainRevision
      routeTreeEditsLen = treeEditsLen
      routeMemory = w.buildingMemoryRevision(playerId)
      routeRestore = w.restoreEpoch
      mineRoutes.clear()
    let assigned = activeGame.miningAssignments(playerId)
    var best = int32.high
    for slot in neutralMineStart ..< neutralMineEnd:
      let entry = addr snapshot[slot]
      if entry.resource <= 0 or entry.hp <= 0:
        continue
      let
        mineIdx = w.buildingIndex(entry.id)
        mine = addr w.buildings[mineIdx]
        depotId = w.nearestDropOff(playerId, mine.origin, false)
        depotIndex = w.buildingIndex(depotId)
      if depotIndex < 0:
        continue
      let depot = addr w.buildings[depotIndex]
      # Allow for walking from the facing sides rather than the origins.
      if int64(chebyshev(depot.origin, mine.origin)) > int64(args[0]) +
          max(depot.footprint.width, depot.footprint.depth) +
          max(mine.footprint.width, mine.footprint.depth):
        continue
      let key = (depotId, mine.id)
      if key notin mineRoutes:
        mineRoutes[key] = w.miningRouteCost(depot[], mine[], playerId)
      let route = mineRoutes[key]
      if route < 0 or int64(route) > int64(args[0]) * OrthogonalCost or
          route > best or (route == best and entry.id >= result):
        continue
      let loads = (entry.resource - 1) div GoldPerTrip + 1
      if assigned[mine.id] < min(loads, w.miningCapacity(playerId, route)):
        best = route
        result = entry.id
  discard result.addFunction("nearestUnsaturatedMine", 1,
    nearestUnsaturatedMineProc, 8000)

  let nearestTreeProc: HostProc = proc(arguments: openArray[int32]): int32 =
    ## Uses the same distance ranking and stable ties as human woodcutters.
    if not game.map.inGrid(arguments[0], arguments[1]): return -1
    game.nearestTree(tile2(arguments[0], arguments[1]), playerId)
  discard result.addFunction("nearestTree", 2, nearestTreeProc, 160)

  let nearestDropOffProc: HostProc = proc(
      arguments: openArray[int32]): int32 =
    game.nearestDropOff(playerId, tile2(arguments[0], arguments[1]),
      arguments[2] != 0)
  discard result.addFunction("nearestDropOff", 3, nearestDropOffProc, 40)

  let tilePassableProc: HostProc = proc(arguments: openArray[int32]): int32 =
    int32(game.knownTileOpen(playerId, arguments[0], arguments[1]))
  discard result.addQuery("tilePassable", 2, tilePassableProc, 3)

  let tileBuildingProc: HostProc = proc(args: openArray[int32]): int32 =
    ## A remembered ID need not refer to a currently visible or living target.
    let w = game()
    if not w.map.inGrid(args[0], args[1]): return NoEntity
    let id = w.knownBlocker(playerId, w.map.tileIndex(args[0], args[1]))
    if id.isBuildingId: id else: NoEntity
  discard result.addQuery("tileBuilding", 2, tileBuildingProc, 3)

  let tileVisibleProc: HostProc = proc(arguments: openArray[int32]): int32 =
    int32(game.visible(playerId, arguments[0], arguments[1]))
  discard result.addQuery("tileVisible", 2, tileVisibleProc, 3)

  let tileExploredProc: HostProc = proc(arguments: openArray[int32]): int32 =
    int32(game.explored(playerId, arguments[0], arguments[1]))
  discard result.addQuery("tileExplored", 2, tileExploredProc, 3)

  let canPlaceProc: HostProc = proc(arguments: openArray[int32]): int32 =
    if arguments[0] < 0 or arguments[0] > int32(BuildableHigh.ord):
      return 0
    let size = BuildingTable[BuildingKind(arguments[0])].footprint
    if not game.map.inGrid(arguments[1], arguments[2]) or
        not game.map.inGrid(arguments[1] + size.width - 1,
          arguments[2] + size.depth - 1):
      return 0
    int32(game.canPlace(playerId, BuildingKind(arguments[0]), arguments[1],
      arguments[2], planning = true))
  discard result.addFunction("canPlace", 3, canPlaceProc, 20)

  let canPlaceForProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Includes the selected builder's own occupancy exception.
    if args[1] notin 0'i32 .. BuildableHigh.ord.int32: return 0
    let size = BuildingTable[BuildingKind(args[1])].footprint
    if args[2] < 0 or args[3] < 0 or args[2] > game.map.side - size.width or
        args[3] > game.map.side - size.depth or
        game.scriptUnit(playerId, args[0]) < 0:
      return 0
    int32(game.canPlace(playerId, BuildingKind(args[1]), args[2], args[3], args[0],
      planning = true))
  discard result.addFunction("canPlaceFor", 4, canPlaceForProc, 20)

  let canQueueBuildProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Checks the same queue and placement rules as Shift.
    int32(game.canQueueBuild(playerId, args[0], args[1], args[2], args[3]))
  discard result.addFunction("canQueueBuild", 4, canQueueBuildProc, 40)

  let plannedBuildKindProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Exposes an active plan until its worker lays the foundation.
    let index = game.scriptUnit(playerId, args[0])
    if index < 0 or not game.units[index].hasBuildPlan: return -1
    game.units[index].pendingBuildKind.ord.int32
  discard result.addFunction("plannedBuildKind", 1, plannedBuildKindProc, 4)

  let buildQueueCountProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Lists the owned worker's live ghost and queued construction plans.
    let index = game.scriptUnit(playerId, args[0])
    if index < 0: return 0
    for _ in game.units[index].plannedBuilds:
      inc result
  discard result.addFunction("buildQueueCount", 1, buildQueueCountProc, 16)

  template buildQueueReader(name: string, absent: int32, value: untyped) =
    ## Reads one build plan in FIFO order, including the active ghost.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let index = game.scriptUnit(playerId, args[0])
      if index < 0 or args[1] < 0: return absent
      var slot = args[1]
      for order {.inject.} in game.units[index].plannedBuilds:
        if slot == 0: return value
        dec slot
      absent
    discard result.addFunction(name, 2, callback, 16)
  buildQueueReader("buildQueueKind", -1, order.first)
  buildQueueReader("buildQueueX", -1, order.second)
  buildQueueReader("buildQueueY", -1, order.third)
  buildQueueReader("buildQueuePaid", 0, int32(order.buildPaid))
  buildQueueReader("buildQueueTicket", 0, order.buildTicket)
  buildQueueReader("buildQueueProducer", NoEntity, order.buildId)

  let queuedOrderCountProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Counts pending unit orders, excluding the active one.
    let index = game.scriptUnit(playerId, args[0])
    if index < 0: 0 else: game.units[index].orderQueue.len.int32
  discard result.addFunction("queuedOrderCount", 1, queuedOrderCountProc, 4)

  template queuedReader(name: string, absent: int32, value: untyped) =
    ## Exposes one own pending order field without leaking enemy plans.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let index = game.scriptUnit(playerId, args[0])
      if index < 0 or args[1] < 0 or args[1] >= game.units[index].orderQueue.len:
        return absent
      let order {.inject.} = game.units[index].orderQueue[args[1]]
      value
    discard result.addFunction(name, 2, callback, 4)
  queuedReader("queuedOrderKind", 0, order.kind.int32)
  queuedReader("queuedOrderFirst", -1, order.first)
  queuedReader("queuedOrderSecond", -1, order.second)
  queuedReader("queuedOrderThird", -1, order.third)

  template queuedPointReader(name: string, horizontal: static bool) =
    ## Returns the original decimal destination in script tile coordinates.
    let callback: NumericHostProc = proc(args: openArray[Value]): Value =
      let index = game.scriptUnit(playerId, args[0].asInt)
      let slot = args[1].asInt
      if index < 0 or slot < 0 or slot >= game.units[index].orderQueue.len:
        return -1'i32
      let order = game.units[index].orderQueue[slot]
      case order.kind
      of ActionMove, ActionAttackMove, ActionAttackGround:
        when horizontal: fixed(order.first) + order.offset.x
        else: fixed(order.second) + order.offset.y
      of ActionBuild:
        when horizontal: fixed(order.second)
        else: fixed(order.third)
      else: fixed(-1)
    discard result.addFunction(name, 2, callback, 4)
  queuedPointReader("queuedOrderX", true)
  queuedPointReader("queuedOrderY", false)

  template cargoReader(name: string, field: untyped) =
    ## Separates own gold and wood cargo for deliberate drop-off commands.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let index = game.scriptUnit(playerId, args[0])
      if index < 0: 0 else: game.units[index].field
    discard result.addFunction(name, 1, callback, 4)
  cargoReader("carriedGold", carryGold)
  cargoReader("carriedWood", carryWood)

  template stanceReader(name: string, field: untyped) =
    ## Reads the owned unit's persistent stance, including earlier commands.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let index = game.scriptUnit(playerId, args[0])
      if index < 0: 0 else: int32(game.units[index].field)
    discard result.addFunction(name, 1, callback, 4)
  stanceReader("unitHoldFire", holdFire)
  stanceReader("unitHoldPosition", standGround)
  stanceReader("unitSelfPreservation", selfPreservation)
  stanceReader("unitFireOnMove", fireOnMove)
  stanceReader("unitAutoHeal", autoHeal)
  stanceReader("unitAutoRaise", autoRaise)

  template productionReader(name: string, absent: int32, value: untyped) =
    ## Reads current own production and rally state, including earlier commands.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let building {.inject.} = game.scriptProduction(playerId, args[0])
      if building.id == NoEntity: return absent
      value
    discard result.addFunction(name, 1, callback, 4)
  productionReader("trainingCount", 0, building.queueLength)
  productionReader("trainingTicks", 0, building.trainTicks)
  productionReader("trainingRepeat", 0, int32(building.repeatTraining))
  productionReader("rallyKind", -1,
    (if building.hasRally: building.rallyKind.ord.int32 else: -1'i32))
  productionReader("rallyX", -1,
    (if building.hasRally: building.rally.x.int32 else: -1'i32))
  productionReader("rallyY", -1,
    (if building.hasRally: building.rally.y.int32 else: -1'i32))
  productionReader("researchKind", -1,
    (if building.researchTicks > 0: building.researchKind.ord.int32 else: -1'i32))
  productionReader("researchTicks", 0, building.researchTicks)
  productionReader("queuedResearchCount", 0, building.researchQueue.len.int32)
  productionReader("towerUpgrade", 0, building.towerUpgrade.ord.int32)
  productionReader("towerUpgradeTarget", 0,
    building.towerUpgradeTarget.ord.int32)
  productionReader("towerUpgradeTicks", 0, building.towerUpgradeTicks)
  productionReader("towerUpgradeDeferred", 0,
    int32(building.towerUpgradeTarget != NoTowerUpgrade and
      building.towerUpgradeTicks == 0))

  template trainingSlotReader(name: string, absent: int32, value: untyped) =
    ## Reads a production slot, with slot zero being the unit in training.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let
        building {.inject.} = game.scriptProduction(playerId, args[0])
        slot {.inject.} = args[1]
      if building.id == NoEntity or slot < 0 or slot >= building.queueLength:
        return absent
      value
    discard result.addFunction(name, 2, callback, 4)
  trainingSlotReader("trainingKind", -1, building.queue[slot].int32 - 1)
  trainingSlotReader("trainingTicket", 0, building.queueTickets[slot])
  trainingSlotReader("trainingPaid", 0,
    int32(building.queueFunding[slot] != TrainingWaiting))
  trainingSlotReader("trainingDeferred", 0,
    int32(building.queueFunding[slot] != TrainingFunded))

  template queuedResearchReader(name: string, absent: int32, value: untyped) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      let
        building = game.scriptProduction(playerId, args[0])
        slot = args[1]
      if building.id == NoEntity or slot < 0 or slot >= building.researchQueue.len:
        return absent
      let order {.inject.} = building.researchQueue[slot]
      value
    discard result.addFunction(name, 2, callback, 4)
  queuedResearchReader("queuedResearchKind", -1, order.kind.ord.int32)
  queuedResearchReader("queuedResearchTicket", 0, order.ticket)

  template researchCheck(name: string, deferredOrder: static bool) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      if args[1] notin 0'i32 .. ResearchKind.high.ord.int32: return 0
      int32(game.canResearch(playerId, args[0], ResearchKind(args[1]),
        deferred = deferredOrder))
    discard result.addFunction(name, 2, callback, 8)
  researchCheck("canResearch", false)
  researchCheck("canQueueResearch", true)
  template towerUpgradeCheck(name: string, deferredOrder: static bool) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      int32(game.canUpgradeTower(playerId, args[0], args[1],
        deferred = deferredOrder))
    discard result.addFunction(name, 2, callback, 8)
  towerUpgradeCheck("canUpgradeTower", false)
  towerUpgradeCheck("canQueueUpgradeTower", true)
  let researchLevelProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Returns this player's completed research tier.
    if args[0] notin 0'i32 .. ResearchKind.high.ord.int32: return 0
    game.researchLevel(playerId, ResearchKind(args[0]))
  discard result.addFunction("researchLevel", 1, researchLevelProc, 4)

  proc visibleResearchLevel(obs: Observed, kindOrd: int32,
      allowBuilding: bool): int32 =
    ## Reads a visible entity's applicable upgrade tier without leaking fogged state.
    if kindOrd notin 0'i32 .. ResearchKind.high.ord.int32: return 0
    if obs.owner < 0 or obs.owner >= game.players.len: return 0
    let kind = ResearchKind(kindOrd)
    if obs.kind == ObservedUnit:
      if obs.sub notin 0'i32 .. UnitKind.high.ord.int32: return 0
      if not unitUpgradeApplies(UnitKind(obs.sub), kind): return 0
      return game.researchLevel(obs.owner, kind)
    if allowBuilding and obs.kind == ObservedBuilding and kind == RunedPlating:
      return min(BuildingArmorLevels, game.researchLevel(obs.owner, RunedPlating))
    0'i32

  let obsResearchLevelProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Returns the upgrade tier visible on an observed unit or building.
    visibleResearchLevel(observedAt(args[0]), args[1], allowBuilding = true)
  discard result.addQuery("obsResearchLevel", 2, obsResearchLevelProc, 4)

  let unitResearchLevelProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Returns the upgrade tier visible on a unit by entity ID.
    let index = lookupObsIndex(args[0])
    if index < 0: return 0
    visibleResearchLevel(observedAt(index), args[1], allowBuilding = false)
  discard result.addQuery("unitResearchLevel", 2, unitResearchLevelProc, 4)

  let manaProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Reads only an owned unit's current caster or summoned magic.
    let index = game.scriptUnit(playerId, args[0])
    if index < 0: 0 else: game.units[index].mana
  discard result.addFunction("mana", 1, manaProc, 4)
  let manaMaxProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Returns the owned unit's magic capacity, or zero for ordinary troops.
    let index = game.scriptUnit(playerId, args[0])
    if index < 0: 0 else: maxMana(game.units[index].kind)
  discard result.addFunction("manaMax", 1, manaMaxProc, 4)
  let canCastProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Uses the same research, mana, target and placement checks as casting.
    int32(game.canCast(playerId, args[0], args[1], args[2], args[3]))
  discard result.addFunction("canCast", 4, canCastProc, 40)
  let spellManaProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Returns the mana price per cast or successfully created summon.
    if args[0] notin 0'i32 .. SpellKind.high.ord.int32: return 0
    spellMana(SpellKind(args[0]))
  discard result.addFunction("spellManaCost", 1, spellManaProc, 2)

  ## Static tables, exposed as calls rather than documented constants, so a
  ## balance change is one edit to `content` and old scripts keep working.
  template unitStat(statName: string, field: untyped) =
    let callback: HostProc = proc(arguments: openArray[int32]): int32 =
      if arguments[0] < 0 or arguments[0] > int32(UnitKind.high.ord): 0
      else: unitOf(playerId, UnitKind(arguments[0])).field
    discard result.addQuery(statName, 1, callback, 2)

  template buildingStat(statName: string, field: untyped) =
    let callback: HostProc = proc(arguments: openArray[int32]): int32 =
      if arguments[0] < 0 or arguments[0] > int32(BuildingKind.high.ord): 0
      else: BuildingTable[BuildingKind(arguments[0])].field
    discard result.addQuery(statName, 1, callback, 2)

  unitStat("unitCostGold", gold)
  unitStat("unitCostWood", wood)
  unitStat("unitFood", food)
  unitStat("unitTrainTicks", trainTicks)
  unitStat("unitRange", rangeTiles)
  unitStat("unitHp", hp)
  let unitFirepowerProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Measures base single-target damage per tick in hundredths of a soldier.
    if args[0] notin PeonUnit.ord.int32 .. UnitKind.high.ord.int32:
      return 0
    let
      stats = unitOf(playerId, UnitKind(args[0]))
      soldier = unitOf(playerId, SoldierUnit)
      damage = attackDamageTenths(stats, 0) * (100 - stats.missPercent)
      soldierDamage = attackDamageTenths(soldier, 0) * (100 - soldier.missPercent)
    (100 * damage * soldier.cooldownTicks) div
      (max(1'i32, stats.cooldownTicks) * soldierDamage)
  discard result.addFunction("unitFirepower", 1, unitFirepowerProc, 4)
  let unitLimitProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Exposes the roster cap so a full army can launch at maximum strength.
    UnitsPerPlayer
  discard result.addFunction("unitLimit", 0, unitLimitProc, 1)
  buildingStat("buildCostGold", gold)
  buildingStat("buildCostWood", wood)
  buildingStat("buildTicks", buildTicks)
  template towerUpgradeStat(name: string, field: untyped) =
    ## Exposes upgrade balance without hardcoding prices into scripts.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      if args[0] notin GuardTowerUpgrade.ord.int32 ..
          CannonTowerUpgrade.ord.int32:
        return 0
      towerUpgradeStats(TowerUpgrade(args[0])).field
    discard result.addFunction(name, 1, callback, 2)
  towerUpgradeStat("towerUpgradeGold", gold)
  towerUpgradeStat("towerUpgradeWood", wood)
  towerUpgradeStat("towerUpgradeTime", ticks)
  let buildWidthProc: HostProc = proc(arguments: openArray[int32]): int32 =
    if arguments[0] < 0 or arguments[0] > int32(BuildingKind.high.ord):
      return 0
    BuildingTable[BuildingKind(arguments[0])].footprint.width
  discard result.addFunction("buildWidth", 1, buildWidthProc, 2)
  let buildDepthProc: HostProc = proc(arguments: openArray[int32]): int32 =
    if arguments[0] < 0 or arguments[0] > int32(BuildingKind.high.ord):
      return 0
    BuildingTable[BuildingKind(arguments[0])].footprint.depth
  discard result.addFunction("buildDepth", 1, buildDepthProc, 2)
  let buildFootprintProc: HostProc = proc(arguments: openArray[int32]): int32 =
    if arguments[0] < 0 or arguments[0] > int32(BuildingKind.high.ord):
      return 0
    let size = BuildingTable[BuildingKind(arguments[0])].footprint
    max(size.width, size.depth)
  discard result.addFunction("buildFootprint", 1, buildFootprintProc, 2)
  buildingStat("buildFood", foodProvided)

  let canBuildProc: HostProc = proc(arguments: openArray[int32]): int32 =
    if arguments[0] < 0 or arguments[0] > int32(BuildableHigh.ord):
      return 0
    int32(game.canBuild(playerId, BuildingKind(arguments[0])))
  discard result.addFunction("canBuild", 1, canBuildProc, 8)

  template trainingValidator(name: string, deferredOrder: static bool) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      if args[1] notin 0'i32 .. UnitKind.high.ord.int32 or
          game.scriptProduction(playerId, args[0]).id == NoEntity:
        return 0
      int32(game.canTrain(args[0], UnitKind(args[1]), deferred = deferredOrder))
    discard result.addFunction(name, 2, callback, 8)
  trainingValidator("canTrain", false)
  trainingValidator("canQueueTrain", true)

  ## Commands. All commands are fire-and-forget (always returning 0) and enter
  ## the uniform delay buffer locally (or the relay in multiplayer) so bots
  ## observe world state on later ticks rather than branching on return values.
  template pointCommand(name: string, attack, appendOrder: static bool) =
    ## Preserves decimal destinations for immediate and queued movement.
    let callback: NumericHostProc = proc(args: openArray[Value]): Value =
      let (x, y, offset) = splitTilePoint(fixedVec2(
        args[1].asFixed, args[2].asFixed))
      let kind = when attack: ActionAttackMove else: ActionMove
      activeGame.queueBotAction(kind, playerId, args[0].asInt, x, y,
        offset = offset, append = appendOrder)
      0'i32
    discard result.addFunction(name, 3, callback, 400)
  pointCommand("moveUnit", false, false)
  pointCommand("queueMove", false, true)
  pointCommand("attackMove", true, false)
  pointCommand("queueAttackMove", true, true)

  template groundAttackCommand(name: string, appendOrder: static bool) =
    ## Sends a catapult to fire at an exact point through normal authority.
    let callback: NumericHostProc = proc(args: openArray[Value]): Value =
      let (x, y, offset) = splitTilePoint(fixedVec2(
        args[1].asFixed, args[2].asFixed))
      activeGame.queueBotAction(ActionAttackGround, playerId, args[0].asInt,
        x, y, offset = offset, append = appendOrder)
      0'i32
    discard result.addFunction(name, 3, callback, 400)
  groundAttackCommand("attackGround", false)
  groundAttackCommand("queueAttackGround", true)

  template stanceCommand(name: string, actionKind: static uint8) =
    ## Uses the same command and replay recording as the human stance button.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      if args[1] notin 0'i32 .. 1'i32: return 0
      activeGame.queueBotAction(actionKind, playerId, args[0], args[1])
      0'i32
    discard result.addFunction(name, 2, callback, 12)
  stanceCommand("setHoldFire", ActionHoldFire)
  stanceCommand("setHoldPosition", ActionHoldPosition)
  stanceCommand("setSelfPreservation", ActionSelfPreservation)
  stanceCommand("setFireOnMove", ActionFireOnMove)
  stanceCommand("setAutoHeal", ActionAutoHeal)
  stanceCommand("setAutoRaise", ActionAutoRaise)

  template attackCommand(name: string, appendOrder: static bool) =
    ## Uses the ordinary ownership, visibility, and hostility validation.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionAttack, playerId, args[0], args[1],
        append = appendOrder)
      0'i32
    discard result.addFunction(name, 2, callback, 120)
  attackCommand("attackUnit", false)
  attackCommand("queueAttack", true)

  template harvestCommand(name: string, appendOrder: static bool) =
    ## Assigns a mine or tree now or after the worker's current orders.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionHarvest, playerId, args[0], args[1],
        args[2], append = appendOrder)
      0'i32
    discard result.addFunction(name, 3, callback, 60)
  harvestCommand("harvest", false)
  harvestCommand("queueHarvest", true)

  template repairCommand(name: string, appendOrder: static bool) =
    ## Repairs a completed owned building now or after the worker's orders.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionRepair, playerId, args[0], args[1],
        append = appendOrder)
      0'i32
    discard result.addFunction(name, 2, callback, 60)
  repairCommand("repair", false)
  repairCommand("queueRepair", true)

  let castSpellProc: HostProc = proc(args: openArray[int32]): int32 =
    ## Enqueues a spell through the delayed authoritative gameplay path.
    activeGame.queueBotAction(ActionCast, playerId, args[0], args[1],
      args[2], args[3])
    0'i32
  discard result.addFunction("castSpell", 4, castSpellProc, 120)

  template buildCommand(name: string, appendOrder: static bool) =
    ## Issues a direct or ghost-queued construction order to the same worker.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionBuild, playerId, args[0], args[1],
        args[2], args[3], append = appendOrder)
      0'i32
    discard result.addFunction(name, 4, callback, 300)
  buildCommand("build", false)
  buildCommand("queueBuild", true)

  let cancelQueuedBuildProc: HostProc = proc(args: openArray[int32]): int32 =
    activeGame.queueBotAction(ActionCancelQueuedBuild, playerId, args[0], args[1])
    0'i32
  discard result.addFunction("cancelQueuedBuild", 2, cancelQueuedBuildProc, 40)

  template depositCommand(name: string, appendOrder: static bool) =
    ## Delivers either resource through the shared Town Hall rules.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionDeposit, playerId, args[0], args[1],
        append = appendOrder)
      0'i32
    discard result.addFunction(name, 2, callback, 60)
  depositCommand("deposit", false)
  depositCommand("queueDeposit", true)

  template researchCommand(name: string, deferredOrder: static bool) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionResearch, playerId, args[0], args[1],
        append = deferredOrder)
      0'i32
    discard result.addFunction(name, 2, callback, 60)
  researchCommand("research", false)
  researchCommand("queueResearch", true)
  let cancelResearchProc: HostProc = proc(args: openArray[int32]): int32 =
    activeGame.queueBotAction(ActionCancelResearch, playerId, args[0], args[1])
    0'i32
  discard result.addFunction("cancelResearch", 2, cancelResearchProc, 40)
  template towerUpgradeCommand(name: string, deferredOrder: static bool) =
    ## Starts or ghost-queues the chosen tower path through the recorded command.
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionUpgradeTower, playerId, args[0], args[1],
        append = deferredOrder)
      0'i32
    discard result.addFunction(name, 2, callback, 60)
  towerUpgradeCommand("upgradeTower", false)
  towerUpgradeCommand("queueUpgradeTower", true)

  template trainCommand(name: string, deferredOrder: static bool) =
    let callback: HostProc = proc(args: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionTrain, playerId, args[0], args[1],
        append = deferredOrder)
      0'i32
    discard result.addFunction(name, 2, callback, 60)
  trainCommand("train", false)
  trainCommand("queueTrain", true)

  let setTrainingRepeatProc: HostProc = proc(args: openArray[int32]): int32 =
    if args[1] notin 0'i32 .. 1'i32: return 0
    activeGame.queueBotAction(ActionRepeatTraining, playerId, args[0], args[1])
    0'i32
  discard result.addFunction("setTrainingRepeat", 2, setTrainingRepeatProc, 40)

  let cancelTrainingProc: HostProc = proc(args: openArray[int32]): int32 =
    ## The ticket follows the trainee if earlier entries are removed.
    activeGame.queueBotAction(ActionCancelTraining, playerId, args[0], args[1])
    0'i32
  discard result.addFunction("cancelTraining", 2, cancelTrainingProc, 40)

  template rallyCommand(name: string, attackOrder: static bool) =
    let callback: HostProc = proc(arguments: openArray[int32]): int32 =
      activeGame.queueBotAction(ActionSetRally, playerId, arguments[0],
        arguments[1], arguments[2], append = attackOrder)
      0'i32
    discard result.addFunction(name, 3, callback, 20)
  rallyCommand("setRally", false)
  rallyCommand("setAttackRally", true)

  let clearRallyProc: HostProc = proc(arguments: openArray[int32]): int32 =
    activeGame.queueBotAction(ActionClearRally, playerId, arguments[0])
    0'i32
  discard result.addFunction("clearRally", 1, clearRallyProc, 20)

  let cancelProc: HostProc = proc(arguments: openArray[int32]): int32 =
    activeGame.queueBotAction(ActionCancel, playerId, arguments[0])
    0'i32
  discard result.addFunction("cancel", 1, cancelProc, 40)

  let orderFailedProc: HostProc = proc(arguments: openArray[int32]): int32 =
    ## Reads the failure flag without changing the recorded world state.
    let index = game.unitIndex(arguments[0])
    if index < 0:
      return 0
    let unit = game.units[index]
    if unit.owner != playerId:
      return 0
    int32(unit.orderFailed)
  discard result.addFunction("orderFailed", 1, orderFailedProc, 4)

## Lifecycle

proc loadBot*(game: Game, player: int, source: string) =
  ## Replaces one local controller without changing simulation or inbox state.
  doAssert player in 0 ..< game.world.players.len
  game.brains[player] = nil
  when not defined(coworld):
    if source.len == 0: return
  let
    limits = overlordLimits()
    schema = buildOverlordHost(0)
    llm = newLlmClient(player)
    program =
      when defined(coworld): compilePlayer(source, schema, limits, player)
      else: compile(source, schema, limits)
  game.brains[player] = OverlordVm(
    runtime: initRuntime(program,
      buildOverlordHost(player.int32, llm, player), limits),
    source: source,
    ready: true,
    prepareDecision: llm.decisionCallback(),
    pollRequests: llm.requestPoller()
  )
  llm.bindRuntime(game.brains[player].runtime)
  bindOverlordData(program)
  when defined(coworld):
    game.brains[player].output = playerPrinter(player)

proc loadBots*(game: Game, sources: openArray[string]) =
  ## Creates independent local runtimes after initializing game mailboxes.
  doAssert sources.len == game.world.players.len
  for inbox in game.inboxes.mitems: inbox = newMailbox()
  for player, source in sources: game.loadBot(player, source)

proc runDecision(game: Game, player: int32) =
  ## Runs one player's script for one decision.
  if game.brains[player] == nil or
      not game.brains[player].ready or
      game.brains[player].failed:
    return
  if game.world.players[player].defeated:
    return
  buildSnapshot(game.world, player)
  pingSnapshotReady = false
  poisonCloudSnapshotReady = false
  projectileSnapshotReady = false
  activePlayer = player

  let home = snapshotHome

  try:
    game.brains[player].runtime.restart()
    if game.brains[player].prepareDecision != nil:
      game.brains[player].prepareDecision(game.world.tick)
    let
      economy = addr game.world.players[player]
      ids = overlordDataIds
    game.brains[player].runtime.setData(ids[DataSelfPlayer], player)
    var
      enemy = -1'i32
      nearest = int32.high
    for other, side in game.world.players:
      if not game.world.atWar(player, int32(other)) or side.defeated:
        continue
      let distance = chebyshev(home, game.world.map.hallOrigin[other])
      if distance < nearest:
        nearest = distance
        enemy = int32(other)
    let enemyHome =
      if enemy >= 0: game.world.map.hallOrigin[enemy]
      else: home
    game.brains[player].runtime.setData(ids[DataEnemyPlayer], enemy)
    game.brains[player].runtime.setData(
      ids[DataPlayerCount], int32(game.world.players.len)
    )
    game.brains[player].runtime.setData(ids[DataEnemyHomeX], int32(enemyHome.x))
    game.brains[player].runtime.setData(ids[DataEnemyHomeY], int32(enemyHome.y))
    game.brains[player].runtime.setData(ids[DataWorldTick], game.world.tick)
    game.brains[player].runtime.setData(
      ids[DataNeighborCount],
      neighbors.len.int32
    )
    game.brains[player].runtime.setData(ids[DataTickRate], TickRate)
    game.brains[player].runtime.setData(ids[DataGold], economy.gold)
    game.brains[player].runtime.setData(ids[DataWood], economy.wood)
    game.brains[player].runtime.setData(ids[DataFoodUsed], economy.foodUsed)
    game.brains[player].runtime.setData(ids[DataFoodCap], economy.foodCap)
    when compiles(game.brains[player].runtime.setQueryTable(
        0'i32, nil, 0'i32, 0'i32)):
      game.brains[player].runtime.setQueryTable(
        0'i32,
        (if snapshot.len > 0: snapshot[0].addr else: nil),
        int32(snapshot.len),
        int32(sizeof(Observed))
      )
    game.brains[player].runtime.setData(ids[DataObsCount], int32(snapshot.len))
    game.brains[player].runtime.setData(ids[DataOwnUnits], ownUnitCount)
    game.brains[player].runtime.setData(
      ids[DataOwnBuildings],
      ownBuildingCount
    )
    game.brains[player].runtime.setData(ids[DataHomeX], int32(home.x))
    game.brains[player].runtime.setData(ids[DataHomeY], int32(home.y))
    game.brains[player].runtime.setData(ids[DataMapSize], game.world.map.side)
    game.brains[player].runtime.setData(
      ids[DataDecisionPeriod],
      DecisionTicks
    )
    discard game.brains[player].runtime.run(game.brains[player].output)
    inc game.brains[player].decisions
  except BasicError as error:
    game.brains[player].failed = true
    game.brains[player].lastError = error.msg
    when defined(coworld):
      playerError(int(player), error.msg)
    else:
      echo "player ", player, " BASIC error: ", error.msg
  game.brains[player].lastWork = game.brains[player].runtime.workUsed
  game.brains[player].lastInstructions =
    game.brains[player].runtime.instructionsUsed
  game.metrics.decision(
    int(player), game.world.tick, game.brains[player].lastInstructions,
    overlordLimits().maxInstructions
  )

proc flushDelayedBotActions*(game: Game) =
  ## Applies local bot commands whose uniform delay has elapsed before scripts run.
  if game.networked or game.delayedBotActions.len == 0:
    return
  let now = uint32(game.world.tick)
  var kept = 0
  for i in 0 ..< game.delayedBotActions.len:
    let action = game.delayedBotActions[i]
    if action.tick > now:
      game.delayedBotActions[kept] = action
      inc kept
      continue
    if action.kind == ActionChat:
      discard game.deliverChat(int(action.playerId), int(action.target),
        action.text, game.world.tick)
    elif action.kind == ActionPing:
      discard game.deliverMapPing(action.playerId, action.first,
        action.second, game.world.tick, action.pingKind())
    else:
      game.applyDelayedBotAction(action)
  game.delayedBotActions.setLen(kept)

proc runBotDecisions*(game: Game) {.measure.} =
  ## Runs every player's script for this decision tick.
  ##
  ## Delayed local commands due on this tick land first so scripts observe the
  ## updated world, matching how networked ticks apply relay packets before
  ## decisions. The starting player rotates, so no player permanently acts first.
  game.flushDelayedBotActions()
  activeGame = game
  let
    count = int32(game.world.players.len)
    first = (game.world.tick div DecisionTicks) mod count
  for offset in 0'i32 ..< count:
    game.runDecision((first + offset) mod count)
  activeGame = nil
