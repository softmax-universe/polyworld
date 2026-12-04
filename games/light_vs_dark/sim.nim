## Light vs Dark simulation.
##
## Planar unit motion uses Q16.16 tile-space bodies. Combat ranges, harvest
## rings, and replay integers stay on tiles derived from `cell(body.pos)`.
## This module must not import anything that returns a float.

import
  bassy, fixxy,
  polyworld/[bodies, hashes, metrics, pathing, profiles, rngs, tapes,
    visions, mailboxes],
  content,
  maps,
  replays, diplomacies, localgrid, passiveresearch

export diplomacies

const
  QueueSlots* = 5
  MaxUnitOrders* = 32
    ## Pending orders, excluding the active command. Reject newest on overflow.
  TreeBlocker* = -1'i32
  NoTile* = Tile2(x: -1, y: -1)
  UnitBodyRadius = 0.22'fx
  MovingContactPadding = 0.12'fx
  IdleContactPadding = 0.04'fx
  ContactPasses = 2
  ContactPushPerPass = 0.04'fx
  BodyTurnRate = 0.35'fx
  CatapultTurnRate = 0.10'fx
  CatapultMovementAngle = 0.26'fx
  CatapultAimAngle = 0.03'fx
  PathArrive = 0.35'fx
  FallbackTiles = 3'i32
  RangedRetreatTicks = 3 * TickRate
  RangedRetreatBlockedTicks = TickRate div 4
  CombatSupportTiles = 7'i32
  RangedRevealTicks* = TickRate * 2
  RangedRevealRadius* = 2'i32
  CatapultWindupTicks* = (4 * TickRate + 4) div 5
    ## The Fire animation releases at 0.8 seconds, rounded up to a tick.
  TownHallDefeatGraceTicks* = 15'i32 * TickRate

type
  UnitOrder* = object
    kind*: uint8
    first*, second*, third*: int32
    offset*: FixedVec2

  UnitState* = enum
    UnitIdle, UnitMoving, UnitChasing, UnitAttacking,
    UnitToMine, UnitInMine, UnitToDropGold, UnitDepositGold,
    UnitToTree, UnitChopping, UnitToDropWood, UnitDepositWood,
    UnitToBuild, UnitBuilding, UnitDying, UnitToRepair, UnitRepairing,
    UnitInHall

  Unit* = ref object
    id*, owner*: int32
    kind*: UnitKind
    tile*: Tile2
      ## Derived from `body.pos`. Occupancy is a hint, not exclusive.
    fromTile*: Tile2
      ## Previous cell, for the renderer when a body snapshot is missing.
    body*: Body
    stepTicks*, stepTotal*: int32
      ## Kept for replay hashing. Movement no longer counts these down.
    facingX*, facingY*: int8
    hp*: int32
    state*: UnitState
    stateTicks*: int32
      ## Countdown shared by mining, chopping, building, and depositing.
    cooldown*: int32
    mana*, manaRegenTicks*, castSerial*: int32
      ## Caster mana or summoned lifetime, separate from movement orders.
    unholyArmorTicks*: int32
      ## Remaining invulnerability ticks from Unholy Armor.
    targetId*: int32
      ## Whatever the unit is currently walking to or swinging at.
    attackLastSeen*: FixedVec2
    hasAttackLastSeen*, pursuingLastSeen*: bool
      ## Direct unit attacks remember visible positions, never hidden movement.
    constructionSiteId*: int32
      ## Exact shell containing this builder; retained across interrupted orders
      ## until a legal exit is available. Never grants general walkability.
    sourceId*: int32
      ## The gold mine a peon is working, kept across the whole round trip so
      ## delivering a load does not lose track of where the load came from.
    targetTile*: Tile2
      ## Tree being chopped, when the resource is terrain rather than an
      ## entity. Also survives the round trip.
    harvestCenter*: Tile2
      ## Original woodcutting assignment, retained after its tree is gone.
    goal*: Tile2
    goalOffset*: FixedVec2
    hasGoal*: bool
    holdPosition*: bool
      ## Transient idle suppression during direct moves or after failed moves.
      ## Successful Move completion releases it; Stop cancels rather than holds.
    standGround*: bool
      ## Persistent Hold Position stance: attacks in range without chasing.
    holdFire*: bool
      ## Suppresses automatic attacks until explicitly toggled off.
    groundAttack*: bool
    groundAttackPoint*: FixedVec2
      ## An explicit sustained bombardment, independent of moving entities.
    attackMove*: bool
      ## True while walking a destination that should stop to fight.
    attackMoveGoal*: Tile2
    attackMoveOffset*: FixedVec2
      ## The destination to resume after a fight, or off-map when unset.
    attackMoveFallingBack*: bool
      ## A wounded melee unit is taking cover during its saved attack-move.
    rangedRetreatUntil, rangedRetreatReadyTick: int32
      ## A temporary move under melee pressure, followed by a chance to fire.
    workerFleeing: bool
      ## Distinguishes damage-driven retreat from an explicit worker move.
    autoAttacking*: bool
      ## Automatic engagement remains active until the return trip finishes.
    autoAttackOrigin*: FixedVec2
      ## Exact idle position to return to after an automatic engagement.
    path*: seq[Tile2]
      ## String-pulled waypoints in walk order.
    pathIndex*: int32
    pathGoal*: Tile2
    pathOffset: FixedVec2
    pathEndsAtOffset: bool
      ## The final approach has clearance to the exact sub-tile goal.
    blockedEndpoint*: Tile2
      ## Proven nearest legal endpoint for a still-solid exact order goal.
    blockedEndpointValid*: bool
    blockedEndpointRevision*: int32
    blockedTicks*, repathCooldown*: int32
    carryGold*, carryWood*: int32
    orderFailed*: bool
      ## Set when an order fails. Cleared by the next accepted unit order.
    orderQueue*: seq[UnitOrder]
      ## FIFO simulation state, not the transient human/network intent queue.
    animation*: AnimationSlot
    animationTicks*: int32
    deathTicks*: int32

  BuildingState* = enum
    BuildingUnderConstruction, BuildingComplete, BuildingDying

  RallyKind* = enum
    RallyMove, RallyGold, RallyWood

  Building* = object
    id*, owner*: int32
      ## Owner is -1 for a neutral gold mine.
    kind*: BuildingKind
    origin*: Tile2
    footprint*: Footprint
    hp*, maxHp*: int32
    state*: BuildingState
    buildTicks*, buildTotal*, builderId*: int32
    queue*: array[QueueSlots, uint8]
      ## `UnitKind.ord + 1`, or zero for an empty slot.
    queueTickets*: array[QueueSlots, int32]
      ## Stable identifiers for clicking a queued unit as other slots shift.
    queueLength*, trainTicks*: int32
    researchKind*: ResearchKind
    researchLevel*, researchTicks*, researchTotal*: int32
    towerUpgrade*, towerUpgradeTarget*: TowerUpgrade
    towerUpgradeTicks*, towerUpgradeTotal*: int32
    rally*: Tile2
    hasRally*: bool
    rallyKind*: RallyKind
    cooldown*: int32
    goldLeft*, minersInside*: int32
    deathTicks*: int32

  Player* = object
    researchLevels*: array[ResearchKind, int32]
    gold*, wood*, foodUsed*, foodCap*: int32
    goldGathered*, woodGathered*: int64
    unitsTrained*, unitsLost*: int32
    buildingsBuilt*, buildingsLost*: int32
    defeated*, surrendered*: bool
    hallLossDeadline*: int32
      ## Zero while a living Town Hall/site exists; otherwise exact defeat tick.

  PathRequest* = object
    unitId*: int32
    goal*: Tile2

  TileEdit* = object
    tick*: int32
    index*: int32

  RangedReveal* = object
    sourceId*, recipient*, expiresTick*: int32
    origin*: Tile2
    footprint*: Footprint

  SpellEffect* = object
    kind*: SpellKind
    owner*, expiresTick*, nextTick*: int32
    origin*: Tile2

  ProjectileKind* = enum
    UnitArrow, MagicShot, FireShot, SiegeStone, TowerArrow, CannonShell

  Projectile* = object
    kind*: ProjectileKind
    sourceId*, targetId*, owner*: int32
    startTick*, launchTick*, impactTick*: int32
      ## impactTick stays zero until the projectile leaves the weapon.
    origin*, destination*: FixedVec2
    facing*: Fixed
    impactTile: Tile2
    basic, piercing, splash: int32
    missed: bool
    automatic: bool
      ## Automatic stones recheck friendly safety before leaving the weapon.

  DamageEvent* = object
    owner*, attacker*: int32
    tile*: Tile2
    audience*: uint64
      ## The victim and vision-sharing allies at the instant of damage.

  World* = ref object
    stats*: CombatStats
    ## One match. A ref so `a = b` aliases and a second world is `clone()`.
    tick*: int32
    rng*: Rng
    over*: bool
    winner*: int32                        # HASH: include, -1 is undecided
    maximumTicks*: int32                  # HASH: include; zero means unlimited.
    instantTraining*: bool                # HASH: include when enabled
      ## Sandbox matches skip unit training time.
    players*: seq[Player]  # HASH: include
    diplomacy*: Diplomacy                 # HASH: include
    units*: seq[Unit]                     # HASH: include, id ascending; refs
    buildings*: seq[Building]             # HASH: include, id ascending
    nextUnitId*, nextBuildingId*: int32   # HASH: include
    lastTrainingTicket: int32             # HASH: include
    pathQueues*: seq[seq[PathRequest]]    # HASH: include, FIFO for each player
    terrainEdits*: seq[TileEdit]          # HASH: include
    rangedReveals*: seq[RangedReveal]     # HASH: include, insertion order
    projectiles*: seq[Projectile]       # HASH: include, queued order
    projectileImpacts*: seq[Projectile] # HASH: presentation events for this tick
    damageEvents*: seq[DamageEvent]       # HASH: presentation events for this tick
    spellEffects*: seq[SpellEffect]       # HASH: include, insertion order
    pathTerrainRevision*: int32          # HASH: include; partial-route validity
    exploredCount*: seq[int32]  # HASH: include
    map*: MapData                         # HASH: derived, fixed at generation
    blocker*: seq[int32]                  # HASH: derived from buildings/edits
    treeWood*: seq[int16]                 # HASH: represented by treeStockHash
    treeStockHash: uint64                 # HASH: include, changes from map
    occupancy*: seq[int32]                # HASH: derived from unit tiles
    unitSlot*: seq[int32]                 # HASH: derived index
    buildingSlot*: seq[int32]             # HASH: derived index
    visibleStamp*: seq[seq[uint32]]   # HASH: derived
    visionGeneration*: seq[uint32]    # HASH: derived
    explored*: seq[seq[uint8]]        # HASH: derived
    visionCaches: seq[VisionCache]       # HASH: derived, exact ray cache
    visionCachedVisible: seq[seq[uint8]] # HASH: derived
    visionOverlayTiles: seq[seq[int32]] # HASH: derived, temporary reveals
  OverlordVm* = ref object
    output*: PrintProc
    prepareDecision*: proc(tick: int32) {.closure.}
    pollRequests*: proc(): bool {.closure.}
    ## One compiled BASIC program for a player. Not simulation state.
    runtime*: Runtime
    ready*: bool
    failed*: bool
    lastError*: string
    decisions*: int
    lastWork*, lastInstructions*: int64
  ChatSubmission* = object
    player*, target*: int32
    text*: string
  Game* = ref object
    ## One match session. World is the hashable sim; everything else is
    ## tape and agents. The generated map lives on `world.map`.
    world*: World
    metrics*: MatchMetrics
    history*: MetricHistory
    recorder*: ReplayRecorder
    replayData*: ReplayData
    replayPlayer*: ReplayPlayer
    hashCheck*: ReplayHashCheck
    historyPlayback*: bool
    replayMode*: bool
    networked*: bool
    submissions*: seq[ReplayAction]
    chatSubmissions*: seq[ChatSubmission]
    networkActions*: seq[ReplayAction]
    mapPingActions*: seq[ReplayAction]
      ## Presentation-only fallback for matches without a replay recorder.
    brains*: seq[OverlordVm]
    inboxes*: seq[Mailbox]
    mapSeed*: int32
    maximumTicks*: int32

## Entity lookup
##
## Identifier ranges make the kind checkable before any array is touched, and
## the slot tables turn a valid identifier into an index in constant time.

proc isInsideBuilding*(state: UnitState): bool {.inline.} =
  ## Interior workers are absent from the outdoor simulation until released.
  state in {UnitInMine, UnitInHall}

proc isInsideBuilding*(unit: Unit): bool {.inline.} =
  ## Shares interior visibility, collision, and command rules with the UI.
  unit.state.isInsideBuilding

proc interiorBuildingId(unit: Unit): int32 =
  ## Resource assignments survive a hall visit; the current target is its hall.
  if unit.state == UnitInMine: unit.sourceId
  elif unit.state == UnitInHall: unit.targetId
  else: NoEntity

proc unitStats*(w: World, player: int32, kind: UnitKind): UnitStats =
  ## Dynamic stats apply equally to units born before and after completion.
  passiveUnitStats(player, kind, w.players[player].researchLevels)

proc buildingArmor*(w: World, building: Building): int32 =
  ## Adds completed shields to the base armor of a living owned structure.
  if w == nil or building.owner < 0 or building.owner >= w.players.len or
      building.hp <= 0 or building.state == BuildingDying:
    return 0
  result = ResearchArmorPerTier * clamp(
    w.players[building.owner].researchLevels[RunedPlating],
    0'i32, BuildingArmorLevels)
  if building.kind == TowerBuilding:
    result += towerUpgradeStats(building.towerUpgrade).armor

proc unitMoveSpeed*(w: World, player: int32, kind: UnitKind,
    carrying = false): Fixed =
  ## Applies research and the worker's cargo movement penalty.
  passiveMoveSpeed(player, kind, w.players[player].researchLevels, carrying)

proc config*(game: Game): GameConfig =
  ## Reads the match configuration owned by the live or loaded replay.
  if game.recorder != nil:
    game.recorder.data.config
  else:
    game.replayData.config

proc unitIndex*(w: World, id: int32): int32 =
  ## Returns the index of a living unit, or -1.
  if not id.isUnitId:
    return -1
  let slot = id - FirstUnitId
  if slot < 0 or slot >= w.unitSlot.len:
    return -1
  w.unitSlot[slot]

proc buildingKey(w: World, id: int32): int32 =
  ## Packs neutral and owned identifier ranges into one dense lookup.
  if id.isMineId:
    let slot = id - FirstMineId
    if slot < w.map.mines.len: slot else: -1
  else:
    int32(w.map.mines.len) + id - FirstBuildingId

proc buildingIndex*(w: World, id: int32): int32 =
  ## Returns the index of a standing structure, or -1.
  if not id.isBuildingId:
    return -1
  let slot = w.buildingKey(id)
  if slot < 0 or slot >= w.buildingSlot.len:
    return -1
  w.buildingSlot[slot]

proc hasUnit*(w: World, id: int32): bool =
  w.unitIndex(id) >= 0

proc hasBuilding*(w: World, id: int32): bool =
  w.buildingIndex(id) >= 0

proc unitOwner*(w: World, id: int32): int32 =
  ## Returns the owning player of a living unit, or -1.
  let index = w.unitIndex(id)
  if index < 0: -1 else: w.units[index].owner

proc buildingOwner*(w: World, id: int32): int32 =
  ## Returns the owning player of a standing structure, or -1 when neutral.
  let index = w.buildingIndex(id)
  if index < 0: -1 else: w.buildings[index].owner

proc atWar*(w: World, first, second: int32): bool =
  ## Applies the same bilateral hostility rule to every combat path.
  w.diplomacy.atWar(first, second)

proc entityHostile(w: World, player, id: int32): bool =
  ## Checks the target owner's current relationship before combat.
  let owner =
    if id.isUnitId: w.unitOwner(id)
    else: w.buildingOwner(id)
  w.atWar(player, owner)

## Tiles

proc terrainOpen*(w: World, x, y: int32): bool =
  ## Returns whether terrain alone permits standing on a tile.
  w.map.inGrid(x, y) and w.map.passable[w.map.tileIndex(x, y)] == 1

proc tileOpen*(w: World, x, y: int32): bool =
  ## Returns whether a tile is free of terrain blocks, trees, and structures.
  w.terrainOpen(x, y) and w.blocker[w.map.tileIndex(x, y)] == 0

proc tileOpen*(w: World, tile: Tile2): bool =
  w.tileOpen(int32(tile.x), int32(tile.y))

proc tileFree*(w: World, x, y: int32): bool =
  ## Returns whether a tile is open and unoccupied by any unit.
  w.tileOpen(x, y) and w.occupancy[w.map.tileIndex(x, y)] == 0

proc goalClaimed(w: World, tile: Tile2, ignoreId: int32): bool =
  ## Returns whether another living unit is already walking to this tile.
  for unit in w.units:
    if unit.id == ignoreId or unit.state == UnitDying:
      continue
    if unit.hasGoal and unit.goal == tile:
      return true
  false

proc covers*(origin: Tile2, size: Footprint, x, y: int32): bool =
  ## Returns whether a rectangular footprint contains a tile.
  x >= int32(origin.x) and x < int32(origin.x) + size.width and
    y >= int32(origin.y) and y < int32(origin.y) + size.depth

proc adjacentToFootprint*(origin: Tile2, size: Footprint, x, y: int32): bool =
  ## Returns whether a tile touches a footprint's outer ring.
  x >= int32(origin.x) - 1 and x < int32(origin.x) + size.width + 1 and
    y >= int32(origin.y) - 1 and y < int32(origin.y) + size.depth + 1 and
    not covers(origin, size, x, y)

proc constructionInRange*(structure: Building, unit: Unit): bool =
  ## Construction can be worked from its perimeter or by its inside builder.
  covers(structure.origin, structure.footprint, unit.tile.x.int32,
    unit.tile.y.int32) or adjacentToFootprint(structure.origin,
    structure.footprint, unit.tile.x.int32, unit.tile.y.int32)

iterator footprintPerimeter(origin: Tile2, size: Footprint): Tile2 =
  ## The whole one-cell ring, all four sides and corners, row-major. Shared
  ## by trained-unit spawning and mine release; art facing is irrelevant.
  for y in int32(origin.y) - 1 .. int32(origin.y) + size.depth:
    for x in int32(origin.x) - 1 .. int32(origin.x) + size.width:
      if not covers(origin, size, x, y): yield tile2(x,y)

proc freeTileAround*(w: World, origin: Tile2, size: Footprint): Tile2 =
  ## Returns the first free tile in the ring around a footprint, scanning
  ## row-major so the choice is reproducible. Off-map when the ring is full.
  for tile in footprintPerimeter(origin, size):
    if w.tileFree(tile.x, tile.y): return tile
  NoTile

proc tileDistanceSquared(first, second: Tile2): int64 =
  ## Ranks tile locations by physical distance without floating point.
  let
    dx = int64(first.x) - int64(second.x)
    dy = int64(first.y) - int64(second.y)
  dx * dx + dy * dy

proc approachTile*(
    w: World, origin: Tile2, size: Footprint, fromTile: Tile2,
    ignoreId: int32
): Tile2 =
  ## Returns a ring tile around a footprint. Prefers empty unclaimed
  ## ground, then empty claimed ground, then any open tile, so peons
  ## do not all queue on the same mine square. Closest to `fromTile`
  ## wins; squared distance breaks grid ties before row-major order.
  var
    bestFree, bestClaimed, bestOpen = NoTile
    bestFreeDist, bestClaimedDist, bestOpenDist = (int32.high, int64.high)
  for y in int32(origin.y) - 1 .. int32(origin.y) + size.depth:
    for x in int32(origin.x) - 1 .. int32(origin.x) + size.width:
      if covers(origin, size, x, y) or not w.tileOpen(x, y):
        continue
      let
        tile = tile2(x, y)
        dist =
          if w.map.inGrid(fromTile):
            (chebyshev(fromTile, tile), tileDistanceSquared(fromTile, tile))
          else:
            (0'i32, 0'i64)
      if w.tileFree(x, y):
        if w.goalClaimed(tile, ignoreId):
          if dist < bestClaimedDist:
            bestClaimedDist = dist
            bestClaimed = tile
        elif dist < bestFreeDist:
          bestFreeDist = dist
          bestFree = tile
      elif dist < bestOpenDist:
        bestOpenDist = dist
        bestOpen = tile
  if w.map.inGrid(bestFree):
    bestFree
  elif w.map.inGrid(bestClaimed):
    bestClaimed
  else:
    bestOpen

## Vision

var
  visionBlockers: seq[int16]
  visionBlockerIds: seq[int32]
  visionSkipWorld: pointer
  visionSkipKeys: seq[int32]
  visionSkipNow: seq[int32]
  visionSources: seq[VisionSource]
  visionOccupiedMines: seq[int32]

proc fillVisionKeys(w: World, dest: var seq[int32]) =
  ## Records sources, building footprints, and terrain edits.
  dest.setLen(0)
  for pair in w.diplomacy.pairs:
    dest.add int32(pair.state in {Allied, AllianceEnding})
  dest.add int32(w.terrainEdits.len)
  dest.add int32(w.rangedReveals.len)
  for reveal in w.rangedReveals:
    dest.add reveal.recipient
    dest.add int32(reveal.origin.x)
    dest.add int32(reveal.origin.y)
    dest.add reveal.footprint.width
    dest.add reveal.footprint.depth
    dest.add int32(w.tick < reveal.expiresTick)
  dest.add int32(w.spellEffects.len)
  for effect in w.spellEffects:
    if effect.kind != DarkVisionSpell:
      continue
    dest.add effect.owner
    dest.add effect.origin.x.int32
    dest.add effect.origin.y.int32
    dest.add int32(w.tick < effect.expiresTick)
  dest.add int32(w.units.len)
  for i in 0 ..< w.units.len:
    let unit = w.units[i]
    dest.add unit.id
    dest.add unit.owner
    dest.add int32(unit.kind.ord)
    dest.add int32(unit.state.ord)
    dest.add int32(unit.tile.x)
    dest.add int32(unit.tile.y)
    if unit.state == UnitInMine:
      dest.add unit.sourceId
  dest.add int32(w.buildings.len)
  for structure in w.buildings:
    dest.add structure.id
    dest.add structure.owner
    dest.add int32(structure.kind.ord)
    dest.add int32(structure.state.ord)
    dest.add int32(structure.origin.x)
    dest.add int32(structure.origin.y)
    dest.add structure.footprint.width
    dest.add structure.footprint.depth

proc rebuildVision*(w: World) {.measure.} =
  ## Recomputes range- and occluder-limited visibility for every player.
  ##
  ## Exact cached ray footprints, with full source enumeration each update.
  ## The shared coverage cache removes absent sources and invalidates on
  ## terrain/blocker changes; stamps/exploration retain the original contract.
  w.fillVisionKeys(visionSkipNow)
  if visionSkipWorld == cast[pointer](w) and
      sameVisionKeys(visionSkipNow, visionSkipKeys):
    return
  let cells = w.blocker.len
  if visionBlockerIds.len != cells or (cells > 0 and not equalMem(
      visionBlockerIds[0].unsafeAddr, w.blocker[0].unsafeAddr,
      cells * sizeof(int32))):
    # Recode whole blockers only when a structure or tree actually changes.
    visionBlockerIds = w.blocker
    visionBlockers.setLen(cells)
    for index, blocker in w.blocker:
      visionBlockers[index] =
        if blocker == TreeBlocker: 24'i16
        elif blocker != NoEntity: 28'i16
        else: 0'i16
  # Derived cache is never shared between alternating peer worlds. The
  # existing ray kernel still computes every newly exposed source footprint.
  if w.visionCaches.len != w.players.len:
    w.visionCaches.setLen(0)
    w.visionCachedVisible.setLen(0)
    w.visionOverlayTiles.setLen(w.players.len)
    for player in 0 ..< w.players.len:
      # Sparse masks retain only active sources. Dense per-tile profiles would
      # multiply map area by every sight radius and player on large maps.
      w.visionCaches.add initVisionCache([])
      w.visionCachedVisible.add newSeq[uint8](w.map.passable.len)
  for player in 0'i32 ..< int32(w.players.len):
    visionSources.setLen(0)
    visionOccupiedMines.setLen(0)
    for unit in w.units:
      if (unit.owner != player and
          not w.diplomacy.sharesVision(player, unit.owner)) or
          unit.state in {UnitDying, UnitInHall}:
        continue
      if unit.state == UnitInMine:
        let mine = w.buildingIndex(unit.sourceId)
        if mine < 0 or w.buildings[mine].kind != GoldMineBuilding or
            w.buildings[mine].state != BuildingComplete:
          continue
        visionOccupiedMines.add mine
      # The hidden worker stays on its entrance tile, preserving its normal LOS.
      visionSources.add VisionSource(x: unit.tile.x, z: unit.tile.y,
        radius: unitOf(unit.owner, unit.kind).sightTiles, eyeHeight: 14)
    for structure in w.buildings:
      if (structure.owner != player and
          not w.diplomacy.sharesVision(player, structure.owner)) or
          structure.state == BuildingDying:
        continue
      let radius = BuildingTable[structure.kind].sightTiles
      for y in int32(structure.origin.y) ..<
          int32(structure.origin.y) + structure.footprint.depth:
        for x in int32(structure.origin.x) ..<
            int32(structure.origin.x) + structure.footprint.width:
          visionSources.add VisionSource(x: x, z: y, radius: radius, eyeHeight: 24)
    revealVisionCached(w.visionCaches[player], w.visionCachedVisible[player],
      w.map.side, w.map.side, w.map.heights, visionBlockers, visionSources)
    if w.visionGeneration[player] == 0:
      w.visionGeneration[player] = 1
    let stamp = w.visionGeneration[player]
    for index in w.visionOverlayTiles[player]:
      if w.visionCachedVisible[player][index] == 0:
        w.visibleStamp[player][index] = 0
    w.visionOverlayTiles[player].setLen(0)
    template revealTile(index: int32) =
      w.visibleStamp[player][index] = stamp
      if w.explored[player][index] == 0:
        w.explored[player][index] = 1
        inc w.exploredCount[player]
    template revealOverlayTile(tileIndex: int32) =
      let index = tileIndex
      if w.visibleStamp[player][index] != stamp:
        w.visionOverlayTiles[player].add index
        revealTile(index)
    for index in w.visionCaches[player].changedCells:
      if w.visionCachedVisible[player][index] != 0:
        revealTile(index)
      else:
        w.visibleStamp[player][index] = 0
    # Light the full mine without expanding sight into the surrounding terrain.
    for mine in visionOccupiedMines:
      let structure = w.buildings[mine]
      for y in structure.origin.y.int32 ..<
          structure.origin.y.int32 + structure.footprint.depth:
        for x in structure.origin.x.int32 ..<
            structure.origin.x.int32 + structure.footprint.width:
          revealOverlayTile(w.map.tileIndex(x, y))
    # A muzzle flash reveals a small local patch even behind an occluder.
    # Paint after cached LOS, never into its retained coverage counts.
    for reveal in w.rangedReveals:
      if w.tick >= reveal.expiresTick or (reveal.recipient != player and
          not w.diplomacy.sharesVision(player, reveal.recipient)):
        continue
      for y in max(0'i32, reveal.origin.y.int32 - RangedRevealRadius) ..<
          min(w.map.side, reveal.origin.y.int32 + reveal.footprint.depth + RangedRevealRadius):
        for x in max(0'i32, reveal.origin.x.int32 - RangedRevealRadius) ..<
            min(w.map.side, reveal.origin.x.int32 + reveal.footprint.width + RangedRevealRadius):
          revealOverlayTile(w.map.tileIndex(x, y))
    for effect in w.spellEffects:
      if effect.kind != DarkVisionSpell or w.tick >= effect.expiresTick or
          (effect.owner != player and
            not w.diplomacy.sharesVision(player, effect.owner)):
        continue
      for y in max(0'i32, effect.origin.y.int32 - DarkVisionRadius) ..
          min(w.map.side - 1, effect.origin.y.int32 + DarkVisionRadius):
        for x in max(0'i32, effect.origin.x.int32 - DarkVisionRadius) ..
            min(w.map.side - 1, effect.origin.x.int32 + DarkVisionRadius):
          revealOverlayTile(w.map.tileIndex(x, y))
  copyVisionKeys(visionSkipKeys, visionSkipNow)
  visionSkipWorld = cast[pointer](w)

proc revealRangedShot(w: World, sourceId, target: int32, origin: Tile2,
    footprint: Footprint) =
  let recipient = if target.isUnitId: w.unitOwner(target)
                  else: w.buildingOwner(target)
  if recipient < 0: return
  let reveal = RangedReveal(sourceId: sourceId, recipient: recipient,
    origin: origin, footprint: footprint, expiresTick: w.tick + RangedRevealTicks)
  for existing in w.rangedReveals.mitems:
    if existing.sourceId == sourceId and existing.recipient == recipient:
      existing = reveal
      w.rebuildVision()
      return
  w.rangedReveals.add reveal
  w.rebuildVision()

proc visible*(w: World, player, x, y: int32): bool =
  ## Returns whether a player can currently see a tile.
  player >= 0 and player < w.players.len and w.map.inGrid(x, y) and
    w.visibleStamp[player][w.map.tileIndex(x, y)] == w.visionGeneration[player]

proc visible*(w: World, player: int32, tile: Tile2): bool =
  w.visible(player, int32(tile.x), int32(tile.y))

proc explored*(w: World, player, x, y: int32): bool =
  ## Returns whether a player has ever seen a tile.
  player >= 0 and player < w.players.len and
    w.map.inGrid(x, y) and w.explored[player][w.map.tileIndex(x, y)] == 1

proc unitVisible*(w: World, player: int32, unit: Unit): bool =
  ## Returns whether a player may observe a unit this tick.
  if unit.isInsideBuilding:
    return false
  if unit.owner == player:
    return true
  if unit.state == UnitDying:
    return false
  w.visible(player, unit.tile)

proc unitVisible*(w: World, player: int32, index: int): bool =
  ## Returns whether a player may observe the unit at `index`.
  if index < 0 or index >= w.units.len:
    return false
  let unit = w.units[index]
  if unit.isInsideBuilding:
    return false
  if unit.owner == player:
    return true
  if unit.state == UnitDying:
    return false
  w.visible(player, unit.tile)

proc buildingVisible*(w: World, player: int32, structure: Building): bool =
  ## Returns whether a player may observe a structure. Any visible footprint
  ## tile is enough, so a wide structure is never half hidden.
  if structure.owner == player:
    return true
  for y in int32(structure.origin.y) ..<
      int32(structure.origin.y) + structure.footprint.depth:
    for x in int32(structure.origin.x) ..<
        int32(structure.origin.x) + structure.footprint.width:
      if w.visible(player, x, y):
        return true
  false

proc entityVisible(w: World, player, id: int32): bool =
  ## Returns whether one enemy entity can be targeted by a player this tick.
  if id.isUnitId:
    let index = w.unitIndex(id)
    index >= 0 and w.unitVisible(player, index)
  elif id.isBuildingId:
    let index = w.buildingIndex(id)
    index >= 0 and w.buildingVisible(player, w.buildings[index])
  else:
    false

## Pathfinding
##
## Terrain walkability is a callback into `tileOpen`. Occupied tiles stay
## walkable so a packed ford is never a wall, but they pay
## `OccupiedTilePenalty` so harvest traffic prefers empty ground. Friendly
## idle bodies are compressible circles, not terrain walls.

var
  pathSearches*, pathExpansions*: int
    ## Diagnostics only. Never hashed, never read by the simulation; they
    ## exist so a slow match can be explained rather than guessed at.
  pathWorld: World
  walkWorld: World
  pathIgnoreId: int32
  pathTiles: seq[PathTile]
  trafficGrid: LocalGrid
  softPush: seq[FixedVec2]
  trafficDirections, trafficSteering: seq[FixedVec2]
  movementStarts: seq[FixedVec2]

proc rebuildTrafficGrid(w: World) =
  trafficGrid.reset(w.map.side, w.units.len)
  # Reverse insertion makes each bucket ascend by stable unit ID.
  for i in countdown(w.units.len - 1, 0):
    if w.units[i].state notin {UnitDying, UnitInMine, UnitInHall}:
      trafficGrid.insert(int32(i), w.units[i].body.pos, w.units[i].owner)

proc lvdPathWalkable(layer, x, z: int): bool {.nimcall.} =
  ## Routes around static obstacles; local bodies never reserve whole tiles.
  layer == 0 and pathWorld.tileOpen(int32(x), int32(z))

proc lvdPathEnterCost(layer, x, z: int): int32 {.nimcall.} =
  ## Extra cost for standing on another unit's tile.
  if layer != 0 or not pathWorld.map.inGrid(int32(x), int32(z)):
    return 0
  let holder = pathWorld.occupancy[pathWorld.map.tileIndex(int32(x), int32(z))]
  if holder == 0 or holder == pathIgnoreId:
    0
  else:
    OccupiedTilePenalty

proc octileDistance*(ax, ay, bx, by: int32): int32 =
  ## Returns the eight-neighbour distance between tiles in path cost units.
  let
    dx = abs(ax - bx)
    dy = abs(ay - by)
  DiagonalCost * min(dx, dy) + OrthogonalCost * (max(dx, dy) - min(dx, dy))

proc miningRouteCost*(w: World, depot, mine: Building): int32 =
  ## Estimates walking distance between the nearest open sides of two sites.
  var
    start, finish = NoTile
    best = int32.high
  for first in footprintPerimeter(depot.origin, depot.footprint):
    if not w.tileOpen(first):
      continue
    for second in footprintPerimeter(mine.origin, mine.footprint):
      if not w.tileOpen(second):
        continue
      let distance = octileDistance(first.x, first.y, second.x, second.y)
      if distance < best:
        best = distance
        start = first
        finish = second
  if start == NoTile:
    return -1
  if start == finish:
    return 0
  installImmutableLayers(w.map.terrain)
  pathWorld = w
  let route = findTilePath(PathQuery(
    startLayer: 0,
    startX: int(start.x),
    startZ: int(start.y),
    finishLayer: 0,
    finishX: int(finish.x),
    finishZ: int(finish.y),
    neighbors: EightNeighbors,
    walkable: lvdPathWalkable,
    maxExpansions: MaxPathExpansions,
    orthogonalCost: OrthogonalCost,
    diagonalCost: DiagonalCost
  ))
  if not route.complete:
    return -1
  for index in 1 ..< route.tiles.len:
    let
      first = route.tiles[index - 1]
      second = route.tiles[index]
    result += octileDistance(first.x.int32, first.z.int32,
      second.x.int32, second.z.int32)

proc tileDistance*(first, second: Tile2): int32 =
  ## Returns the king-move distance in whole tiles.
  chebyshev(first, second)

proc diagonalAllowed(w: World, x, y, dx, dy: int32): bool =
  ## A diagonal step is legal only when both orthogonal neighbours are open,
  ## so units never squeeze through the corner between two structures.
  dx == 0 or dy == 0 or (w.tileOpen(x + dx, y) and w.tileOpen(x, y + dy))

proc footprintLineClear(
    start, finish: FixedVec2, radius: Fixed, walkable: PathWalkable
): bool =
  ## Traces the same radius-offset footprint used by physical movement.
  ## Exact grid crossings keep long shortcuts from grazing building corners.
  let
    originX = int64(layers[0].originX) * FixedScale
    originZ = int64(layers[0].originZ) * FixedScale
  for dx in [-radius, radius]:
    for dy in [-radius, radius]:
      let
        first = start + fixedVec2(dx, dy)
        last = finish + fixedVec2(dx, dy)
        a = cell(first)
        b = cell(last)
      if not lineClear(
        PathTile(layer: 0, x: a.x, z: a.z),
        PathTile(layer: 0, x: b.x, z: b.z),
        (int64(int32(first.x)) + originX, int64(int32(first.y)) + originZ),
        (int64(int32(last.x)) + originX, int64(int32(last.y)) + originZ),
        FixedScale,
        walkable
      ):
        return false
  true

proc lvdSmoothPath(tiles: seq[PathTile], radius: Fixed): seq[PathTile] =
  ## String-pulls only shortcuts with room for the entire unit footprint.
  if tiles.len <= 2:
    return tiles
  result.add tiles[0]
  var anchor = 0
  while anchor < tiles.len - 1:
    var reach = anchor + 1
    for candidate in countdown(tiles.len - 1, anchor + 2):
      let
        first = fixedVec2(
          fixed(tiles[anchor].x) + FixedHalf,
          fixed(tiles[anchor].z) + FixedHalf
        )
        last = fixedVec2(
          fixed(tiles[candidate].x) + FixedHalf,
          fixed(tiles[candidate].z) + FixedHalf
        )
      if footprintLineClear(first, last, radius, lvdPathWalkable):
        reach = candidate
        break
    result.add tiles[reach]
    anchor = reach

proc findPath(
    w: World, start, goal: Tile2, ignoreId: int32, path: var seq[Tile2],
    preview = false
): bool {.measure.} =
  ## Asks the library for a route and stores string-pulled waypoints in
  ## walk order. Returns whether the goal was reached; on failure `path`
  ## holds the best partial route, still worth walking. Occupied tiles
  ## cost extra so searches go around other units when a short detour
  ## exists.
  path.setLen(0)
  if not w.map.inGrid(start) or not w.map.inGrid(goal):
    return false
  if start == goal:
    return true
  if not preview: inc pathSearches
  installImmutableLayers(w.map.terrain)
  pathWorld = w
  pathIgnoreId = ignoreId
  var query = PathQuery(
    startLayer: 0,
    startX: int(start.x),
    startZ: int(start.y),
    finishLayer: 0,
    finishX: int(goal.x),
    finishZ: int(goal.y),
    neighbors: EightNeighbors,
    maxExpansions: MaxPathExpansions,
    orthogonalCost: OrthogonalCost,
    diagonalCost: DiagonalCost,
    partial: true
  )
  let found =
    if w.map.terrain.len == 1 and w.map.terrain[0].width == w.map.side and
        w.map.terrain[0].depth == w.map.side:
      fillFlatTilePath(query, w.map.passable, w.blocker, w.occupancy,
        ignoreId, (if preview: 0'i32 else: OccupiedTilePenalty), pathTiles)
    else:
      query.walkable = lvdPathWalkable
      if not preview: query.enterCost = lvdPathEnterCost
      fillTilePath(query, pathTiles)
  if not preview: pathExpansions += found.expansions
  let radius = if preview: UnitBodyRadius else: w.units[w.unitIndex(ignoreId)].body.radius
  let pulled = lvdSmoothPath(pathTiles, radius)
  path.setLen(pulled.len)
  for i, tile in pulled:
    path[i] = tile2(tile.x, tile.z)
  found.complete

## Order bookkeeping

proc clearPath(unit: Unit) =
  unit.path.setLen(0)
  unit.pathIndex = 0
  unit.pathGoal = NoTile
  unit.pathOffset = FixedVec2Zero
  unit.pathEndsAtOffset = false

proc stopCombatMovement(unit: Unit) =
  ## Stops combat travel while retaining its target, stance and queued orders.
  unit.hasGoal = false
  unit.blockedEndpointValid = false
  unit.blockedTicks = 0
  unit.repathCooldown = 0
  unit.rangedRetreatUntil = 0
  unit.clearPath()
  if unit.animation == RunAnimation:
    unit.animation = IdleAnimation

proc holdAttackMoveFallback(unit: Unit) =
  ## Stops retreat movement while preserving the original order and queue.
  unit.hasGoal = false
  unit.blockedEndpointValid = false
  unit.animation = IdleAnimation
  unit.clearPath()

proc clearOrder(unit: Unit, failed: bool, keepPath = false) =
  ## Drops whatever the unit was doing and returns it to idle.
  unit.state = UnitIdle
  unit.hasGoal = false
  unit.blockedEndpointValid = false
  unit.goalOffset = FixedVec2Zero
  unit.holdPosition = false
  unit.groundAttack = false
  unit.groundAttackPoint = FixedVec2Zero
  unit.attackMove = false
  unit.attackMoveGoal = NoTile
  unit.attackMoveOffset = FixedVec2Zero
  unit.attackMoveFallingBack = false
  unit.rangedRetreatUntil = 0
  unit.autoAttacking = false
  unit.workerFleeing = false
  unit.autoAttackOrigin = FixedVec2Zero
  unit.targetId = NoEntity
  unit.attackLastSeen = FixedVec2Zero
  unit.hasAttackLastSeen = false
  unit.pursuingLastSeen = false
  unit.sourceId = NoEntity
  unit.targetTile = NoTile
  unit.harvestCenter = NoTile
  unit.blockedTicks = 0
  unit.animation = IdleAnimation
  if not keepPath:
    unit.clearPath()
  if failed:
    unit.orderFailed = true

proc requestPath(w: World, index: int32) =
  ## Keeps each unit's latest goal at its existing place in its owner's queue.
  let unit = w.units[index]
  if unit.repathCooldown > 0 or not unit.hasGoal:
    return
  for request in w.pathQueues[unit.owner].mitems:
    if request.unitId == unit.id:
      request.goal = unit.goal
      return
  w.pathQueues[unit.owner].add PathRequest(unitId: unit.id, goal: unit.goal)

proc legalGoalOffset*(
    w: World, unit: Unit, goal: Tile2, offset: FixedVec2
): FixedVec2 =
  ## Keeps precise clicks when possible, fitting wall-adjacent goals to the body.
  if not w.tileOpen(goal):
    return offset
  let
    limit = max(FixedZero, FixedHalf - unit.body.radius - Fixed(1))
    inset = fixedVec2(
      clamp(offset.x, -limit, limit), clamp(offset.y, -limit, limit)
    )
    center = fixedVec2(
      fixed(goal.x.int32) + FixedHalf, fixed(goal.y.int32) + FixedHalf
    )
  var best = int64.high
  result = inset
  for x in [offset.x, inset.x]:
    for y in [offset.y, inset.y]:
      let candidate = fixedVec2(x, y)
      var open = true
      for dx in [-unit.body.radius, unit.body.radius]:
        for dy in [-unit.body.radius, unit.body.radius]:
          let corner = cell(center + candidate + fixedVec2(dx, dy))
          if not w.tileOpen(corner.x, corner.z):
            open = false
      let distance = lengthSquared(candidate - offset)
      if open and distance < best:
        best = distance
        result = candidate

proc setGoal(w: World, index: int32, goal: Tile2,
    offset = FixedVec2Zero, search = true, keepPath = false) =
  ## Points a unit at a destination and queues a search if its route is unknown.
  w.units[index].goal = goal
  w.units[index].blockedEndpointValid = false
  w.units[index].goalOffset = w.legalGoalOffset(w.units[index], goal, offset)
  w.units[index].hasGoal = true
  w.units[index].blockedTicks = 0
  w.units[index].repathCooldown = 0
  if not keepPath:
    w.units[index].clearPath()
  if search:
    w.requestPath(index)

proc recoverTreeApproach(w: World, index: int32): bool =
  ## Flood only reachable ground, bounded like an ordinary path search. A
  ## geometric nearest ring tile can be on the wrong side of a wall/crowd.
  ## Occupants are walls here, including moving traffic; retry later if needed.
  let unit = w.units[index]
  var
    frontier = @[unit.tile]
    seen = newSeq[bool](w.map.passable.len)
    head = 0
    fallbackTree, fallbackGoal = NoTile
    bestDistance = int64.high
  seen[w.map.tileIndex(unit.tile)] = true
  while head < frontier.len and head < MaxPathExpansions:
    let tile = frontier[head]
    inc head
    if not w.goalClaimed(tile, unit.id):
      if tileDistance(tile, unit.targetTile) == 1 and
          w.treeWood[w.map.tileIndex(unit.targetTile)] > 0:
        w.setGoal(index, tile)
        return true
      # A blocked route may change the current tree, never the grove center.
      # Only known reachable trees qualify as congestion fallbacks.
      for dy in -1'i32 .. 1'i32:
        for dx in -1'i32 .. 1'i32:
          let
            x = int32(tile.x) + dx
            y = int32(tile.y) + dy
          if not w.explored(unit.owner, x, y) or
              w.treeWood[w.map.tileIndex(x, y)] <= 0:
            continue
          let
            candidate = tile2(x, y)
            distance = tileDistanceSquared(unit.harvestCenter, candidate)
          if distance < bestDistance or (distance == bestDistance and
              w.map.tileIndex(candidate) < w.map.tileIndex(fallbackTree)):
            bestDistance = distance
            fallbackTree = candidate
            fallbackGoal = tile
    for dy in -1'i32 .. 1'i32:
      for dx in -1'i32 .. 1'i32:
        if dx == 0 and dy == 0: continue
        let
          x = int32(tile.x) + dx
          y = int32(tile.y) + dy
        if not w.tileFree(x, y) or not w.diagonalAllowed(
            int32(tile.x), int32(tile.y), dx, dy):
          continue
        if dx != 0 and dy != 0 and
            (not w.tileFree(int32(tile.x) + dx, int32(tile.y)) or
             not w.tileFree(int32(tile.x), int32(tile.y) + dy)):
          continue
        let next = w.map.tileIndex(x, y)
        if not seen[next]:
          seen[next] = true
          frontier.add tile2(x, y)
  if fallbackTree != NoTile:
    unit.targetTile = fallbackTree
    w.setGoal(index, fallbackGoal)
    return true
  false

proc footprintGoal(w: World, index: int32, origin: Tile2,
    size: Footprint): bool =
  ## Points a unit at the ring around a footprint. Returns false, and drops
  ## the order, when nothing around it can be stood on.
  let approach = w.approachTile(
    origin, size, w.units[index].tile, w.units[index].id
  )
  if not w.map.inGrid(approach):
    w.units[index].clearOrder(true)
    return false
  w.setGoal(index, approach)
  true

## Resource queries

proc acceptsDeposit(w: World, unit: Unit, depotId: int32,
    wantWood: bool): bool =
  ## Revalidates a live owned depot and the specific cargo being delivered.
  let index = w.buildingIndex(depotId)
  if index < 0: return false
  let depot = w.buildings[index]
  if depot.owner != unit.owner or depot.hp <= 0 or
      depot.state != BuildingComplete:
    return false
  let stats = BuildingTable[depot.kind]
  if wantWood: unit.carryWood > 0 and stats.dropOffWood
  else: unit.carryGold > 0 and stats.dropOffGold

proc canDeposit*(w: World, player, unitId, depotId: int32): bool =
  ## Checks whether an owned peon can deliver any cargo to this exact depot.
  if w == nil or player < 0 or player >= w.players.len: return false
  let index = w.unitIndex(unitId)
  if index < 0: return false
  let unit = w.units[index]
  if unit.owner != player or unit.kind != PeonUnit or unit.hp <= 0 or
      unit.state in {UnitDying, UnitInMine, UnitInHall}:
    return false
  w.acceptsDeposit(unit, depotId, true) or
    w.acceptsDeposit(unit, depotId, false)

proc nearestDropOff*(w: World, player: int32, origin: Tile2,
    wantWood: bool): int32 =
  ## Returns the closest completed structure that accepts a resource.
  ## Halls accept both resources; mills also accept wood.
  result = NoEntity
  var best = int32.high
  for structure in w.buildings:
    if structure.owner != player or structure.hp <= 0 or
        structure.state != BuildingComplete:
      continue
    let stats = BuildingTable[structure.kind]
    if (wantWood and not stats.dropOffWood) or
        (not wantWood and not stats.dropOffGold):
      continue
    let distance = tileDistance(origin, structure.origin)
    if distance < best or (distance == best and structure.id < result):
      best = distance
      result = structure.id

proc nearestTree*(w: World, origin: Tile2): int32 =
  ## Finds the closest standing tree by distance, breaking ties by tile index.
  result = -1
  if not w.map.inGrid(origin): return
  var bestDistance = int64.high
  template consider(x, y: int32) =
    ## Examines one perimeter tile without revisiting the ring interior.
    if w.map.inGrid(x, y):
      let candidate = w.map.tileIndex(x, y)
      if w.treeWood[candidate] > 0:
        let distance = tileDistanceSquared(origin, tile2(x, y))
        if distance < bestDistance or (distance == bestDistance and
            candidate < result):
          bestDistance = distance
          result = candidate
  for radius in 0'i32 ..< w.map.side:
    let
      left = int32(origin.x) - radius
      right = int32(origin.x) + radius
      top = int32(origin.y) - radius
      bottom = int32(origin.y) + radius
    for y in max(0'i32, top) .. min(w.map.side - 1, bottom):
      if y == top or y == bottom:
        for x in max(0'i32, left) .. min(w.map.side - 1, right):
          consider(x, y)
      else:
        consider(left, y)
        consider(right, y)
    if result >= 0 and int64(radius + 1) * int64(radius + 1) > bestDistance:
      return

## Terrain edits

proc removeTree(w: World, index: int32) =
  ## Fells one tree: the tile opens immediately and the edit is logged so a
  ## checkpoint restore and the renderer can both replay it.
  w.treeWood[index] = 0
  if w.blocker[index] == TreeBlocker:
    w.blocker[index] = 0
    inc w.pathTerrainRevision
  w.terrainEdits.add TileEdit(tick: w.tick, index: index)

proc occupyFootprint(w: World, origin: Tile2, size: Footprint, id: int32) =
  ## Claims every tile of a footprint for a structure.
  inc w.pathTerrainRevision
  for y in int32(origin.y) ..< int32(origin.y) + size.depth:
    for x in int32(origin.x) ..< int32(origin.x) + size.width:
      if w.map.inGrid(x, y):
        w.blocker[w.map.tileIndex(x, y)] = id

proc releaseFootprint(w: World, origin: Tile2, size: Footprint) =
  ## Releases every tile of a footprint.
  inc w.pathTerrainRevision
  for y in int32(origin.y) ..< int32(origin.y) + size.depth:
    for x in int32(origin.x) ..< int32(origin.x) + size.width:
      if w.map.inGrid(x, y):
        w.blocker[w.map.tileIndex(x, y)] = 0

proc tileCenter(tile: Tile2): FixedVec2 =
  ## Returns the tile-space centre of one cell.
  fixedVec2(
    fixed(int32(tile.x)) + 0.5'fx,
    fixed(int32(tile.y)) + 0.5'fx
  )

proc previewPath*(w: World, start, goal: Tile2): seq[Tile2] =
  ## Uses the normal terrain and smoothing rules without predicting future traffic.
  if start == goal: return
  if w.tileOpen(start) and w.tileOpen(goal):
    installImmutableLayers(w.map.terrain)
    pathWorld = w
    if footprintLineClear(tileCenter(start), tileCenter(goal),
        UnitBodyRadius, lvdPathWalkable):
      return @[start, goal]
  discard w.findPath(start, goal, NoEntity, result, preview = true)

proc returnFromAutoAttack(w: World, index: int32): bool =
  ## Ends automatic combat with ordinary movement back to the saved position.
  let unit = w.units[index]
  if not unit.autoAttacking or unit.state notin {UnitChasing, UnitAttacking}:
    return false
  let
    origin = unit.autoAttackOrigin
    destination = tile2(whole(origin.x), whole(origin.y))
  unit.clearOrder(false)
  if not unit.standGround and length(unit.body.pos - origin) > 0.001'fx:
    unit.autoAttacking = true
    unit.autoAttackOrigin = origin
    unit.state = UnitMoving
    w.setGoal(index, destination, origin - tileCenter(destination))
  true

proc bindBody(tile: Tile2, facingX, facingY: int8): Body =
  ## Builds a body standing on the centre of a tile.
  result.pos = tileCenter(tile)
  result.radius = UnitBodyRadius
  if facingX != 0 or facingY != 0:
    result.facing = angle(fixedVec2(fixed(int32(facingX)), fixed(int32(facingY))))

proc applyBody(unit: Unit) =
  ## Writes the body plane back onto the integer tile and facing.
  let
    (x, z) = cell(unit.body.pos)
    dir = direction(unit.body.facing)
  unit.fromTile = unit.tile
  unit.tile = tile2(x, z)
  unit.facingX = int8(cmp(int32(dir.x), 0))
  unit.facingY = int8(cmp(int32(dir.y), 0))

proc place*(w: World, unit: Unit, at: Tile2) =
  ## Teleports a unit and keeps its body on the same cell.
  if not unit.isInsideBuilding and unit.state != UnitDying and
      w.map.inGrid(unit.tile):
    let old = w.map.tileIndex(unit.tile)
    if w.occupancy[old] == unit.id:
      w.occupancy[old] = 0
  unit.tile = at
  unit.fromTile = at
  if unit.body.radius == FixedZero:
    unit.body.radius = UnitBodyRadius
  unit.body.pos = tileCenter(at)
  if w.map.inGrid(at) and not unit.isInsideBuilding and unit.state != UnitDying:
    w.occupancy[w.map.tileIndex(at)] = unit.id

proc overlapsFootprint(unit: Unit, structure: Building): bool =
  ## Includes the body radius when testing a structure's solid rectangle.
  let
    lowX = fixed(structure.origin.x.int32)
    lowY = fixed(structure.origin.y.int32)
    highX = lowX + fixed(structure.footprint.width)
    highY = lowY + fixed(structure.footprint.depth)
  unit.body.pos.x + unit.body.radius >= lowX and
    unit.body.pos.x - unit.body.radius < highX and
    unit.body.pos.y + unit.body.radius >= lowY and
    unit.body.pos.y - unit.body.radius < highY

proc bodyGroundOpen(w: World, unit: Unit, point: FixedVec2,
    allowed: openArray[int32] = [],
    allowedTiles: openArray[Tile2] = []): bool =
  ## Allows only named initial overlaps during a corrective sweep.
  let
    left = whole(point.x - unit.body.radius)
    right = whole(point.x + unit.body.radius)
    top = whole(point.y - unit.body.radius)
    bottom = whole(point.y + unit.body.radius)
  if allowed.len == 0 and allowedTiles.len == 0:
    let side = w.map.side
    if left < 0 or top < 0 or right >= side or bottom >= side: return false
    for y in top .. bottom:
      let row = y * side
      for x in left .. right:
        let index = row + x
        if w.map.passable[index] != 1'u8 or w.blocker[index] != NoEntity:
          return false
  else:
    for y in top .. bottom:
      for x in left .. right:
        if tile2(x, y) in allowedTiles: continue
        if not w.terrainOpen(x, y): return false
        let blocker = w.blocker[w.map.tileIndex(x, y)]
        if blocker != NoEntity and blocker notin allowed: return false
  true

proc bodyLandingFree(w: World, unit: Unit, point: FixedVec2): bool =
  ## Prefers empty escape ground without treating another body as a wall.
  for other in w.units:
    if other.id == unit.id or other.hp <= 0 or
        other.state in {UnitDying, UnitInMine, UnitInHall}: continue
    let clearance = int64(int32(unit.body.radius + other.body.radius))
    if lengthSquared(point - other.body.pos) < clearance * clearance:
      return false
  true

proc overlappingBuildings(w: World, unit: Unit): seq[int32] =
  ## Looks up only cells touched by the body instead of scanning all buildings.
  for y in whole(unit.body.pos.y - unit.body.radius) ..
      whole(unit.body.pos.y + unit.body.radius):
    for x in whole(unit.body.pos.x - unit.body.radius) ..
        whole(unit.body.pos.x + unit.body.radius):
      if not w.map.inGrid(x, y): continue
      let
        id = w.blocker[w.map.tileIndex(x, y)]
        index = w.buildingIndex(id)
      if index >= 0 and w.buildings[index].state != BuildingDying and
          id notin result:
        result.add id

proc workingConstructionOccupant(w: World, unit: Unit): bool =
  ## Only the active assigned builder may deliberately remain inside a site.
  let index = w.buildingIndex(unit.constructionSiteId)
  index >= 0 and w.buildings[index].state == BuildingUnderConstruction and
    w.buildings[index].builderId == unit.id and unit.hp > 0 and
    unit.owner == w.buildings[index].owner and unit.kind == PeonUnit and
    unit.state == UnitBuilding and unit.targetId == unit.constructionSiteId and
    covers(w.buildings[index].origin, w.buildings[index].footprint,
      unit.tile.x.int32, unit.tile.y.int32)

proc releaseConstructionOccupant(w: World, unit: Unit,
    siteId = NoEntity): bool =
  ## Leaves the shell on legal ground; soft bodies may yield after release.
  let index = w.buildingIndex(
    if siteId != NoEntity: siteId else: unit.constructionSiteId)
  if index < 0 or unit.state in {UnitDying, UnitInMine, UnitInHall}:
    unit.constructionSiteId = NoEntity
    return true
  let site = w.buildings[index]
  if site.state == BuildingDying or not unit.overlapsFootprint(site):
    unit.constructionSiteId = NoEntity
    return true
  var destination = NoTile
  for y in site.origin.y.int32 - 1 .. site.origin.y.int32 + site.footprint.depth:
    for x in site.origin.x.int32 - 1 .. site.origin.x.int32 + site.footprint.width:
      if not adjacentToFootprint(site.origin, site.footprint, x, y): continue
      let at = tile2(x, y)
      if not w.bodyGroundOpen(unit, tileCenter(at)): continue
      if destination == NoTile: destination = at
      if w.bodyLandingFree(unit, tileCenter(at)):
        w.place(unit, at)
        unit.constructionSiteId = NoEntity
        unit.clearPath()
        return true
  if destination != NoTile:
    w.place(unit, destination)
    unit.constructionSiteId = NoEntity
    unit.clearPath()
    return true
  false

proc recoverySegmentOpen(w: World, unit: Unit, finish: FixedVec2,
    overlaps: openArray[int32], tiles: openArray[Tile2]): bool =
  ## Escapes initial obstacles while keeping unrelated static geometry solid.
  if not w.bodyGroundOpen(unit, finish): return false
  let
    start = unit.body.pos
    steps = max(1, whole(length(finish - start) * 16) + 1)
  for step in 1 .. steps:
    let point = start + (finish - start) * (fixed(step) / fixed(steps))
    if not w.bodyGroundOpen(unit, point, overlaps, tiles): return false
  true

proc recoverObstacleOverlaps(w: World) =
  ## Restores legal body clearance before a blocked start can lose its order.
  var moved = false
  for i, unit in w.units:
    if unit.hp <= 0 or unit.state in {UnitDying, UnitInMine, UnitInHall} or
        w.workingConstructionOccupant(unit): continue
    if w.bodyGroundOpen(unit, unit.body.pos): continue
    let overlaps = w.overlappingBuildings(unit)
    var tiles: seq[Tile2]
    for y in whole(unit.body.pos.y - unit.body.radius) ..
        whole(unit.body.pos.y + unit.body.radius):
      for x in whole(unit.body.pos.x - unit.body.radius) ..
          whole(unit.body.pos.x + unit.body.radius):
        if not w.terrainOpen(x, y) or
          (w.blocker[w.map.tileIndex(x, y)] != 0 and
            w.blocker[w.map.tileIndex(x, y)] notin overlaps):
              tiles.add tile2(x, y)
    let before = unit.body.pos
    if unit.constructionSiteId != NoEntity:
      if not w.releaseConstructionOccupant(unit): continue
    if unit.body.pos == before:
      var
        best = int64.high
        destination = before
        foundFree = false
      proc consider(point: FixedVec2) =
        ## Keeps the closest valid candidate with deterministic tie order.
        let distance = lengthSquared(point - before)
        if not w.recoverySegmentOpen(unit, point, overlaps, tiles): return
        let free = w.bodyLandingFree(unit, point)
        if (free and not foundFree) or
          (free == foundFree and distance < best):
            best = distance
            destination = point
            foundFree = free
      proc considerFootprint(origin: Tile2, footprint: Footprint) =
        ## Tests direct edge exits and nearby corners of one initial obstacle.
        let
          left = fixed(origin.x.int32) - unit.body.radius - Fixed(1)
          top = fixed(origin.y.int32) - unit.body.radius - Fixed(1)
          right = fixed(origin.x.int32 + footprint.width) +
            unit.body.radius + Fixed(1)
          bottom = fixed(origin.y.int32 + footprint.depth) +
            unit.body.radius + Fixed(1)
        consider(fixedVec2(left, before.y))
        consider(fixedVec2(right, before.y))
        consider(fixedVec2(before.x, top))
        consider(fixedVec2(before.x, bottom))
        for tile in footprintPerimeter(origin, footprint):
          if not w.tileOpen(tile): continue
          let inset = unit.body.radius + Fixed(1)
          consider(fixedVec2(
            clamp(before.x, fixed(tile.x.int32) + inset,
              fixed(tile.x.int32 + 1) - inset),
            clamp(before.y, fixed(tile.y.int32) + inset,
              fixed(tile.y.int32 + 1) - inset)))
      for id in overlaps:
        let site = w.buildings[w.buildingIndex(id)]
        considerFootprint(site.origin, site.footprint)
      for tile in tiles:
        considerFootprint(tile, (width: 1'i32, depth: 1'i32))
      if best == int64.high: continue
      unit.body.pos = destination
      unit.applyBody()
    if unit.body.pos == before: continue
    moved = true
    unit.clearPath()
    unit.blockedEndpointValid = false
    unit.blockedTicks = 0
    unit.repathCooldown = 0
    if unit.hasGoal: w.requestPath(i.int32)
  if moved:
    for cell in w.occupancy.mitems: cell = 0
    for unit in w.units:
      if unit.state in {UnitDying, UnitInMine, UnitInHall} or not w.map.inGrid(unit.tile):
        continue
      let cell = w.map.tileIndex(unit.tile)
      if w.occupancy[cell] == 0: w.occupancy[cell] = unit.id

## Spawning

proc registerUnit(w: World, unit: Unit) =
  ## Appends a unit, keeping `units` ascending by identifier.
  let slot = unit.id - FirstUnitId
  while w.unitSlot.len <= slot:
    w.unitSlot.add(-1)
  w.unitSlot[slot] = int32(w.units.len)
  w.units.add unit
  w.occupancy[w.map.tileIndex(unit.tile)] = unit.id

proc spawnUnit*(w: World, owner: int32, kind: UnitKind,
    tile: Tile2): int32 =
  ## Creates one unit on a free tile and returns its identifier.
  ##
  ## Food is deliberately not charged here. Training reserves it when the
  ## order is queued, so a full queue cannot overshoot the cap, and the
  ## opening peons are charged by the setup code.
  result = w.nextUnitId
  inc w.nextUnitId
  w.registerUnit Unit(
    id: result,
    owner: owner,
    kind: kind,
    tile: tile,
    fromTile: tile,
    facingY: 1,
    hp: unitOf(owner, kind).hp,
    mana: (if isCaster(kind): CasterStartingMana
      elif isSummon(kind): CasterMaxMana else: 0),
    state: UnitIdle,
    targetId: NoEntity,
    sourceId: NoEntity,
    targetTile: NoTile,
    harvestCenter: NoTile,
    goal: tile,
    attackMoveGoal: NoTile,
    pathGoal: NoTile,
    animation: IdleAnimation,
    body: bindBody(tile, 0, 1)
  )

proc registerBuilding(w: World, structure: Building) =
  ## Appends a structure, keeping `buildings` ascending by identifier.
  let slot = w.buildingKey(structure.id)
  while w.buildingSlot.len <= slot:
    w.buildingSlot.add(-1)
  w.buildingSlot[slot] = int32(w.buildings.len)
  w.buildings.add structure
  w.occupyFootprint(structure.origin, structure.footprint, structure.id)

proc recomputeFoodCap(w: World, player: int32) =
  ## Recounts supply from completed structures.
  var cap = 0'i32
  for structure in w.buildings:
    if structure.owner == player and structure.state == BuildingComplete:
      cap += BuildingTable[structure.kind].foodProvided
  w.players[player].foodCap = min(cap, FoodCapMax)

## Combat

proc entityAlive*(w: World, id: int32): bool =
  ## Returns whether a target identifier still names something attackable.
  if id.isUnitId:
    let index = w.unitIndex(id)
    return index >= 0 and w.units[index].state != UnitDying and
      not w.units[index].isInsideBuilding
  if id.isBuildingId:
    let index = w.buildingIndex(id)
    return index >= 0 and w.buildings[index].state != BuildingDying
  false

proc entityTile*(w: World, id: int32): Tile2 =
  ## Returns a target's reference tile for range and pathing.
  if id.isUnitId:
    let index = w.unitIndex(id)
    if index >= 0:
      return w.units[index].tile
  elif id.isBuildingId:
    let index = w.buildingIndex(id)
    if index >= 0:
      return w.buildings[index].origin
  NoTile

proc footprintDistance(w: World, tile: Tile2, structure: Building): int32 =
  ## Returns the king-move gap to the nearest tile of a footprint, so a wide
  ## structure is no harder to reach than a narrow one.
  result = int32.high
  for y in int32(structure.origin.y) ..<
      int32(structure.origin.y) + structure.footprint.depth:
    for x in int32(structure.origin.x) ..<
        int32(structure.origin.x) + structure.footprint.width:
      result = min(result, tileDistance(tile, tile2(x, y)))

proc rangeToTarget(w: World, unit: Unit, id: int32): int32 =
  ## Returns the king-move gap between a unit and its target.
  if id.isUnitId:
    let index = w.unitIndex(id)
    if index < 0:
      return int32.high
    return tileDistance(unit.tile, w.units[index].tile)
  let index = w.buildingIndex(id)
  if index < 0:
    return int32.high
  w.footprintDistance(unit.tile, w.buildings[index])

proc killUnit(w: World, index: int32) =
  ## Starts a unit's death: it stops blocking immediately and lingers only
  ## as a corpse for the renderer.
  if w.units[index].state == UnitDying:
    return
  let
    owner = w.units[index].owner
    kind = w.units[index].kind
  if w.units[index].state == UnitInMine:
    let mine = w.buildingIndex(w.units[index].sourceId)
    if mine >= 0 and w.buildings[mine].minersInside > 0:
      dec w.buildings[mine].minersInside
  elif not w.units[index].isInsideBuilding:
    let tile = w.map.tileIndex(w.units[index].tile)
    if w.occupancy[tile] == w.units[index].id:
      w.occupancy[tile] = 0
  w.units[index].orderQueue.setLen(0)
  w.units[index].state = UnitDying
  w.units[index].rangedRetreatUntil = 0
  w.units[index].hasGoal = false
  w.units[index].clearPath()
  w.units[index].deathTicks =
    if w.units[index].kind == CatapultUnit or isSummon(w.units[index].kind):
      DeathTicks
    else:
      CorpseTicks
  w.units[index].animation = DeathAnimation
  w.units[index].animationTicks = 0
  w.players[owner].foodUsed -= unitOf(owner, kind).food
  inc w.players[owner].unitsLost

proc clearResearch(building: var Building) =
  building.researchKind = ResearchKind.low
  building.researchLevel = 0
  building.researchTicks = 0
  building.researchTotal = 0

proc clearTowerUpgrade(building: var Building) =
  ## Clears pending work without removing a completed weapon upgrade.
  building.towerUpgradeTarget = NoTowerUpgrade
  building.towerUpgradeTicks = 0
  building.towerUpgradeTotal = 0

proc refreshHallDeadline(w: World, player: int32) =
  ## Called at hall mutations, so a loss/build/cancel uses the exact current tick.
  if player < 0 or player >= w.players.len or w.players[player].defeated: return
  for structure in w.buildings:
    if structure.owner == player and structure.kind == TownHallBuilding and
        structure.hp > 0 and structure.state != BuildingDying:
      w.players[player].hallLossDeadline = 0
      return
  if w.players[player].hallLossDeadline == 0:
    w.players[player].hallLossDeadline = w.tick + TownHallDefeatGraceTicks

proc hallDefeatTicksRemaining*(w: World, player: int32): int32 =
  ## Read-only warning value; pauses freeze because only simulation ticks count.
  if player < 0 or player >= w.players.len or w.players[player].defeated or
      w.players[player].hallLossDeadline == 0: return 0
  max(0'i32, w.players[player].hallLossDeadline - w.tick)

proc razeBuilding(w: World, index: int32) =
  ## Starts a structure's collapse and returns everything it was holding.
  let owner = w.buildings[index].owner
  w.buildings[index].state = BuildingDying
  w.buildings[index].deathTicks = RubbleTicks
  w.buildings[index].clearResearch()
  w.buildings[index].clearTowerUpgrade()
  inc w.players[owner].buildingsLost
  ## Give back the food a training queue had reserved.
  for slot in 0 ..< w.buildings[index].queueLength:
    let kind = UnitKind(w.buildings[index].queue[slot] - 1)
    w.players[owner].foodUsed -= unitOf(owner, kind).food
  w.buildings[index].queueLength = 0
  w.buildings[index].queue = default(array[QueueSlots, uint8])
  w.buildings[index].queueTickets = default(array[QueueSlots, int32])
  w.buildings[index].trainTicks = 0
  let builder = w.buildings[index].builderId
  if builder != NoEntity:
    let builderIndex = w.unitIndex(builder)
    if builderIndex >= 0 and w.units[builderIndex].state == UnitBuilding and
        w.units[builderIndex].targetId == w.buildings[index].id:
      w.units[builderIndex].clearOrder(true)
  w.buildings[index].builderId = NoEntity
  w.releaseFootprint(w.buildings[index].origin, w.buildings[index].footprint)
  ## Interior workers retry safe release on their next tick. Keep the rubble
  ## metadata until every blocked occupant has left, even after its timer ends.
  for unit in w.units:
    if unit.interiorBuildingId == w.buildings[index].id:
      unit.stateTicks = 0
  w.recomputeFoodCap(owner)
  if w.buildings[index].kind == TownHallBuilding:
    w.refreshHallDeadline(owner)

proc fleeWorker(w: World, index, attacker: int32, origin: Tile2) =
  ## Interrupts a threatened worker's job while preserving its carried goods.
  let unit = w.units[index]
  if unit.kind != PeonUnit or unit.standGround or
      unit.state in {UnitDying, UnitInMine, UnitInHall}:
    return
  if unit.attackMove or unit.state in {UnitAttacking, UnitChasing}:
    return # Explicit combat orders take priority over the worker's retreat.
  var source = origin
  if not w.map.inGrid(source):
    var nearest = int32.high
    for other in w.units:
      if other.owner != attacker or other.hp <= 0 or
          other.state in {UnitDying, UnitInMine, UnitInHall}:
        continue
      let distance = tileDistance(unit.tile, other.tile)
      if distance < nearest:
        nearest = distance
        source = other.tile
    for structure in w.buildings:
      if structure.owner != attacker or structure.hp <= 0 or
          structure.state == BuildingDying:
        continue
      let distance = w.footprintDistance(unit.tile, structure)
      if distance < nearest:
        nearest = distance
        source = structure.origin
  if not w.map.inGrid(source):
    return
  var
    destination = NoTile
    bestDistance = tileDistanceSquared(unit.tile, source)
  for dy in -4'i32 .. 4'i32:
    for dx in -4'i32 .. 4'i32:
      let candidate = tile2(unit.tile.x.int32 + dx, unit.tile.y.int32 + dy)
      if not w.tileOpen(candidate) or
          not w.bodyGroundOpen(unit, tileCenter(candidate)):
        continue
      let distance = tileDistanceSquared(candidate, source)
      if distance > bestDistance:
        bestDistance = distance
        destination = candidate
  unit.orderQueue.setLen(0)
  unit.clearOrder(false)
  if destination != NoTile:
    unit.holdPosition = true
    unit.workerFleeing = true
    unit.state = UnitMoving
    w.setGoal(index, destination)

proc recordDamageEvent(w: World, owner, attacker: int32, tile: Tile2) =
  ## Captures combat victims for their current allies without exposing attackers.
  if owner < 0 or owner >= 64 or owner >= w.players.len or
      attacker < 0 or attacker >= w.players.len:
    return
  var audience = 1'u64 shl owner
  for recipient in 0 ..< min(w.players.len, 64):
    if recipient != owner and
        w.diplomacy.sharesVision(owner, recipient.int32):
      audience = audience or (1'u64 shl recipient)
  w.damageEvents.add DamageEvent(
    owner: owner, attacker: attacker, tile: tile, audience: audience
  )

proc damageEntity*(w: World, id, amount: int32, attacker = -1'i32,
    origin = NoTile, friendlyFire = false) =
  ## Applies damage and starts a death when something runs out of health.
  if attacker >= 0 and not friendlyFire and not w.entityHostile(attacker, id):
    return
  if id.isUnitId:
    let index = w.unitIndex(id)
    if index < 0 or w.units[index].state == UnitDying or
        w.units[index].isInsideBuilding:
      return
    if amount > 0 and w.units[index].unholyArmorTicks > 0:
      return
    if amount > 0 and w.units[index].hp > 0:
      w.recordDamageEvent(w.units[index].owner, attacker, w.units[index].tile)
    w.units[index].hp -= amount
    if w.units[index].hp <= 0:
      w.units[index].hp = 0
      if attacker >= 0 and w.atWar(attacker, w.units[index].owner):
        w.stats.add(int(attacker), KillsMetric)
      w.killUnit(index)
    elif amount > 0 and attacker >= 0:
      w.fleeWorker(index, attacker, origin)
    return
  let index = w.buildingIndex(id)
  if index < 0 or w.buildings[index].owner < 0 or
      w.buildings[index].state == BuildingDying:
    return
  if amount > 0 and w.buildings[index].hp > 0:
    let structure = w.buildings[index]
    w.recordDamageEvent(
      structure.owner,
      attacker,
      tile2(
        structure.origin.x.int32 + (structure.footprint.width - 1) div 2,
        structure.origin.y.int32 + (structure.footprint.depth - 1) div 2
      )
    )
  w.buildings[index].hp -= amount
  if w.buildings[index].hp <= 0:
    w.buildings[index].hp = 0
    if attacker >= 0 and w.atWar(attacker, w.buildings[index].owner):
      w.stats.add(int(attacker), StructuresMetric)
    w.razeBuilding(index)

proc targetDistanceSquared(fromPoint, targetPoint: FixedVec2): int64 =
  ## Compares subtile distances without rounding or floating point.
  let
    dx = int64(fromPoint.x) - int64(targetPoint.x)
    dy = int64(fromPoint.y) - int64(targetPoint.y)
  dx * dx + dy * dy

proc footprintDistanceSquared(point: FixedVec2, structure: Building): int64 =
  let
    lower = fixedVec2(fixed(structure.origin.x.int32), fixed(structure.origin.y.int32))
    upper = lower + fixedVec2(fixed(structure.footprint.width), fixed(structure.footprint.depth))
  targetDistanceSquared(point, clamp(point, lower, upper))

proc rangedUnitRadius*(rangeTiles: int32): Fixed =
  ## Preserve the straight-line extent of the old range measured from a tile.
  fixed(rangeTiles) + 0.5'fx

proc squaredRadius(radius: Fixed): int64 {.inline.} =
  int64(radius) * int64(radius)

proc projectileTarget(w: World, target: int32): FixedVec2 =
  ## Uses unit centers and building centers as exact projectile aim points.
  if target.isUnitId:
    return w.units[w.unitIndex(target)].body.pos
  let building = w.buildings[w.buildingIndex(target)]
  fixedVec2(fixed(building.origin.x.int32) + fixed(building.footprint.width) * 0.5'fx,
    fixed(building.origin.y.int32) + fixed(building.footprint.depth) * 0.5'fx)

proc outsideCatapultMinimum(unit: Unit, point: FixedVec2): bool =
  ## The firing dead zone uses the actual landing point, including subtiles.
  unit.kind != CatapultUnit or targetDistanceSquared(unit.body.pos, point) >=
    squaredRadius(fixed(CatapultMinRangeTiles))

proc friendlyInStoneSplash(w: World, owner: int32, point: FixedVec2): bool =
  ## Matches the impact's tile neighborhood for all exposed friendly units.
  let impact = tile2(whole(point.x), whole(point.y))
  for other in w.units:
    if other.hp > 0 and other.state != UnitDying and
        not other.isInsideBuilding and
        (other.owner == owner or w.diplomacy.sharesVision(owner, other.owner)) and
        tileDistance(other.tile, impact) <= CatapultSplashRadiusTiles:
      return true

proc targetInAttackRange*(unit, target: Unit, rangeTiles: int32): bool =
  ## Ranged attacks measure center-to-center reach. Melee uses adjacent tiles.
  if not unit.outsideCatapultMinimum(target.body.pos): return false
  if rangeTiles <= 1:
    tileDistance(unit.tile, target.tile) <= rangeTiles
  else:
    targetDistanceSquared(unit.body.pos, target.body.pos) <=
      squaredRadius(rangedUnitRadius(rangeTiles))

proc targetInAttackRange(w: World, unit: Unit, id, rangeTiles: int32): bool =
  if id.isUnitId:
    let index = w.unitIndex(id)
    return index >= 0 and unit.targetInAttackRange(w.units[index], rangeTiles)
  let index = w.buildingIndex(id)
  if index < 0: return false
  if not unit.outsideCatapultMinimum(w.projectileTarget(id)): return false
  if rangeTiles <= 1:
    w.footprintDistance(unit.tile, w.buildings[index]) <= rangeTiles
  else:
    footprintDistanceSquared(unit.body.pos, w.buildings[index]) <=
      squaredRadius(rangedUnitRadius(rangeTiles))

proc acquireTarget(w: World, unit: Unit, defend = false): int32 =
  ## Attack-move focuses in-range units by HP before using pursuit priorities.
  result = NoEntity
  if unit.holdFire: return
  let
    stats = unitOf(unit.owner, unit.kind)
    sight = stats.sightTiles
    home = tile2(whole(unit.autoAttackOrigin.x), whole(unit.autoAttackOrigin.y))
  var best = (1, int32.high, int64.high, int32.high)
  for other in w.units:
    if other.hp <= 0 or not w.atWar(unit.owner, other.owner) or other.state == UnitDying or
        other.isInsideBuilding:
      continue
    let distance = tileDistance(unit.tile, other.tile)
    if distance > sight or not w.visible(unit.owner, other.tile):
      continue
    if unit.standGround and
        not unit.targetInAttackRange(other, stats.rangeTiles):
      continue
    if unit.autoAttacking and tileDistance(home, other.tile) > sight:
      continue
    if unit.kind == CatapultUnit and
        (not unit.outsideCatapultMinimum(other.body.pos) or
          w.friendlyInStoneSplash(unit.owner, other.body.pos)):
      continue
    let
      threat = defend and other.targetId == unit.id and
        other.state in {UnitChasing, UnitAttacking}
      inRange = unit.attackMove and unit.targetInAttackRange(other, stats.rangeTiles)
      priority =
        if inRange: other.hp
        elif unit.attackMove: int32(other.kind == PeonUnit)
        else: int32(not threat)
      proximity = if unit.attackMove:
        targetDistanceSquared(unit.body.pos, other.body.pos)
        else: distance.int64
      rank = (ord(not inRange), priority, proximity, other.id)
    if rank < best:
      best = rank
      result = other.id
  if (unit.attackMove and best[0] == 0) or
      (defend and not unit.attackMove and best[1] == 0):
    return
  for structure in w.buildings:
    if not w.atWar(unit.owner, structure.owner) or
      structure.state == BuildingDying:
        continue
    let distance = w.footprintDistance(unit.tile, structure)
    if distance > sight or not w.buildingVisible(unit.owner, structure):
      continue
    if unit.standGround and
        not w.targetInAttackRange(unit, structure.id, stats.rangeTiles):
      continue
    if unit.autoAttacking and w.footprintDistance(home, structure) > sight:
      continue
    if unit.kind == CatapultUnit:
      let aim = w.projectileTarget(structure.id)
      if not unit.outsideCatapultMinimum(aim) or
          w.friendlyInStoneSplash(unit.owner, aim):
        continue
    let priority: int32 =
      if not unit.attackMove: 1
      elif structure.kind == TowerBuilding: 0
      else: 2
    let proximity =
      if unit.attackMove:
        footprintDistanceSquared(unit.body.pos, structure)
      else:
        distance.int64
    let rank = (1, priority, proximity, structure.id)
    if rank < best:
      best = rank
      result = structure.id

## Movement
##
## The body is the planar authority. Tiles and occupancy are derived after
## each steer so harvest, combat, and vision keep their integer queries.

proc lvdTerrainWalkable(layer, x, z: int): bool {.nimcall.} =
  ## Checks static movement obstacles without turning crowds into walls.
  layer == 0 and walkWorld.tileOpen(int32(x), int32(z))

proc routeSegmentOpen(w: World, start, finish: FixedVec2, radius: Fixed): bool =
  ## Validates a shortcut against the same footprint used for movement.
  installImmutableLayers(w.map.terrain)
  walkWorld = w
  footprintLineClear(start, finish, radius, lvdTerrainWalkable)

proc routeSegmentOpen(w: World, unit: Unit, finish: FixedVec2): bool =
  w.routeSegmentOpen(unit.body.pos, finish, unit.body.radius)

proc moveSpeed(w: World, unit: Unit): Fixed =
  ## Never round the research bonus to whole step ticks.
  w.unitMoveSpeed(unit.owner, unit.kind,
    unit.carryGold > 0 or unit.carryWood > 0)

proc waypointPosition(unit: Unit, tile: Tile2): FixedVec2 =
  ## Returns the exact order destination when this is the active goal tile.
  result = tileCenter(tile)
  if unit.hasGoal and tile == unit.goal:
    result += unit.goalOffset

proc routeWaypoint*(unit: Unit, index: int): FixedVec2 =
  ## Returns the position the unit is actually steering toward on this route.
  result = tileCenter(unit.path[index])
  if unit.pathEndsAtOffset and index == unit.path.high:
    result += unit.pathOffset

proc startRoute(w: World, unit: Unit) =
  ## Fit the route to the body's position before following any grid waypoints.
  unit.pathIndex = 0
  unit.pathOffset = unit.goalOffset
  unit.pathEndsAtOffset = false
  let last = unit.path.high
  if last < 1:
    return
  let start = tileCenter(unit.path[0])
  if unit.path[last] == unit.goal and unit.goalOffset != FixedVec2Zero:
    let goal = unit.waypointPosition(unit.goal)
    if w.routeSegmentOpen(unit, goal):
      unit.pathIndex = last.int32
      unit.pathEndsAtOffset = true
      return
    let approach = tileCenter(unit.path[last - 1])
    if approach != unit.body.pos:
      unit.pathEndsAtOffset =
        w.routeSegmentOpen(approach, goal, unit.body.radius)

  # The grid search already checked centre-to-centre paths. Retest only
  # when the body is off-centre, and retain the first corner if needed.
  if unit.body.pos != start:
    for index in countdown(last, 1):
      if w.routeSegmentOpen(unit, unit.routeWaypoint(index)):
        unit.pathIndex = index.int32
        return

proc arrivedAt(unit: Unit, tile: Tile2): bool =
  ## Keeps fractional destinations precise while allowing broad path turns.
  let radius =
    if unit.hasGoal and tile == unit.goal:
      if unit.goalOffset != FixedVec2Zero or
          (unit.autoAttacking and unit.state == UnitMoving): 0.001'fx
      else: 0.1'fx
    else:
      PathArrive
  length(unit.waypointPosition(tile) - unit.body.pos) <= radius

proc canAdvanceWaypoint(w: World, unit: Unit): bool =
  ## Turns early when the next segment clears the whole body.
  let index = unit.pathIndex.int
  if index == unit.path.high and unit.pathEndsAtOffset:
    return (unit.pathGoal != unit.goal or unit.pathOffset != unit.goalOffset) and
      length(unit.routeWaypoint(index) - unit.body.pos) <= 0.001'fx
  if length(unit.routeWaypoint(index) - unit.body.pos) > PathArrive:
    return false
  index == unit.path.high or
    w.routeSegmentOpen(unit, unit.routeWaypoint(index + 1))

proc bodySegmentOpen(w: World, unit: Unit, finish: FixedVec2,
    checkBodies = true): bool

proc steerUnit(w: World, index: int32, toward: FixedVec2) =
  ## Walks continuously while facing catches up to the local travel direction.
  let
    unit = w.units[index]
    before = unit.body.pos
    distance = length(toward)
    speed = w.moveSpeed(unit)
  var direction = normalize(toward)
  # Resolve exact arrivals directly. Local traffic must not orbit a waypoint
  # or pull a unit away from its own final formation slot.
  if distance > 0.75'fx and index < trafficSteering.len.int32:
    direction = normalize(direction + trafficSteering[index])
  if direction != FixedVec2Zero:
    let heading = angle(direction)
    if unit.kind == CatapultUnit:
      turnToward(unit.body.facing, heading, CatapultTurnRate)
      if abs(shortestTurn(unit.body.facing, heading)) > CatapultMovementAngle:
        unit.applyBody()
        unit.animation = IdleAnimation
        return
    else:
      turnToward(unit.body.facing, heading, BodyTurnRate)
  let delta =
    if distance <= speed: toward
    else: direction * speed
  let after = before + delta
  if w.bodySegmentOpen(unit, after):
    unit.body.pos = after
  else:
    # Slide the swept footprint, then try the unmodified route direction.
    # A crowd suggestion may never trap a unit beside otherwise clear terrain.
    let
      onlyX = fixedVec2(after.x, before.y)
      onlyY = fixedVec2(before.x, after.y)
      direct = before + desiredStep(
        FixedVec2Zero, toward, speed, FixedZero
      )
    if onlyX != before and w.bodySegmentOpen(unit, onlyX):
      unit.body.pos = onlyX
    elif onlyY != before and w.bodySegmentOpen(unit, onlyY):
      unit.body.pos = onlyY
    elif direct != before and w.bodySegmentOpen(unit, direct):
      unit.body.pos = direct
    if unit.body.pos == before:
      var
        blocker = -1
        nearest = int64.high
      for otherIndex in trafficGrid.neighbors(before):
        let peer = w.units[otherIndex]
        if peer.owner == unit.owner or peer.id == unit.id or
          peer.state in {UnitDying, UnitInMine, UnitInHall}:
            continue
        let
          separation = lengthSquared(before - peer.body.pos)
          reach = int64(int32(unit.body.radius + peer.body.radius + speed))
        if separation < reach * reach and separation < nearest:
          blocker = otherIndex
          nearest = separation
      if blocker >= 0:
        # Walk around a touching foreign circle instead of retrying the same
        # blocked axes forever. Every candidate retains the normal swept test.
        var outward = normalize(before - w.units[blocker].body.pos)
        if outward == FixedVec2Zero:
          outward = normalize(toward) * -FixedOne
        var tangent = fixedVec2(-outward.y, outward.x)
        if dot(tangent, toward) < FixedZero:
          tangent *= -FixedOne
        for turn in [tangent, tangent * -FixedOne]:
          for margin in [0.125'fx, FixedZero]:
            let candidate = before + normalize(turn + outward * margin) * speed
            if candidate != before and w.bodySegmentOpen(unit, candidate):
              unit.body.pos = candidate
              if unit.kind != CatapultUnit:
                turnToward(unit.body.facing, angle(candidate - before), BodyTurnRate)
              break
          if unit.body.pos != before:
            break
  unit.applyBody()
  if unit.body.pos == before:
    unit.animation = IdleAnimation
    inc unit.blockedTicks
    if unit.blockedTicks >= AbandonAfterTicks:
      if unit.attackMoveFallingBack:
        unit.holdAttackMoveFallback()
      elif not w.returnFromAutoAttack(index):
        unit.clearOrder(true)
  else:
    unit.blockedTicks = 0
    unit.animation = RunAnimation

proc movementDirection(unit: Unit): FixedVec2 =
  if not unit.hasGoal: return FixedVec2Zero
  let target =
    if unit.tile != unit.goal and unit.pathIndex < int32(unit.path.len):
      unit.routeWaypoint(unit.pathIndex.int)
    else:
      unit.waypointPosition(unit.goal)
  normalize(target - unit.body.pos)

proc bodySegmentOpen(w: World, unit: Unit, finish: FixedVec2,
    checkBodies: bool): bool =
  ## Short swept corridor, including the body radius and diagonal corners.
  ## Sampling is finer than a body radius; no tile-sized jumps are permitted.
  let start = unit.body.pos
  let steps = max(1, whole(length(finish - start) * 16) + 1)
  var previous = cell(start)
  for step in 1 .. steps:
    let pos = start + (finish - start) * (fixed(step) / fixed(steps))
    let at = cell(pos)
    if at.x != previous.x and at.z != previous.z and
        (not w.tileOpen(at.x, previous.z) or not w.tileOpen(previous.x, at.z)):
      return false
    previous = at
    let
      low = cell(pos - fixedVec2(unit.body.radius, unit.body.radius))
      high = cell(pos + fixedVec2(unit.body.radius, unit.body.radius))
    if not w.tileOpen(low.x, low.z) or
        (high.x != low.x and not w.tileOpen(high.x, low.z)) or
        (high.z != low.z and not w.tileOpen(low.x, high.z)) or
        (high.x != low.x and high.z != low.z and not w.tileOpen(high.x, high.z)):
      return false
    if not checkBodies or trafficGrid.onlyOwner(unit.owner): continue
    if trafficGrid.crowdedForeign(pos, unit.body.radius * 2, unit.owner) and
      not trafficGrid.crowdedForeign(start, unit.body.radius * 2, unit.owner):
        return false
    for otherIndex in trafficGrid.neighbors(pos):
      let other = w.units[otherIndex]
      if other.owner != unit.owner and other.id != unit.id and
          other.state notin {UnitDying, UnitInMine, UnitInHall} and
          lengthSquared(other.body.pos - pos) <
            int64(int32(other.body.radius + unit.body.radius)) *
            int64(int32(other.body.radius + unit.body.radius)):
        # Existing overlaps may open monotonically, regardless of ownership.
        # A new contact still blocks forward travel through another body.
        let
          original = lengthSquared(other.body.pos - start)
          clearance = int64(int32(other.body.radius + unit.body.radius))
        if original >= clearance * clearance or
          lengthSquared(other.body.pos - pos) <= original:
            return false
  true

proc prepareTraffic(w: World) =
  ## Samples local flow before anyone moves, with bounded deterministic work.
  trafficDirections.setLen(w.units.len)
  trafficSteering.setLen(w.units.len)
  for i, unit in w.units:
    trafficDirections[i] = FixedVec2Zero
    trafficSteering[i] = FixedVec2Zero
    if unit.hasGoal and not unit.arrivedAt(unit.goal) and
        (unit.tile == unit.goal or unit.rangedRetreatUntil != 0 or
          unit.pathIndex < unit.path.len.int32) and
        unit.state notin {UnitDying, UnitInMine, UnitInHall, UnitBuilding} and
        not (unit.blockedEndpointValid and
          unit.arrivedAt(unit.blockedEndpoint)):
      trafficDirections[i] = unit.movementDirection()
  for i, unit in w.units:
    let forward = trafficDirections[i]
    if forward == FixedVec2Zero:
      continue
    let lateral = fixedVec2(-forward.y, forward.x)
    var
      avoidance = FixedZero
      alignment = FixedZero
      aligned = 0'i32
    for j in trafficGrid.neighbors(unit.body.pos):
      if j == i:
        continue
      let peer = w.units[j]
      let
        offset = peer.body.pos - unit.body.pos
        squared = lengthSquared(offset)
      # Length rounds down, so retain exactly the same one-tile neighborhood.
      if squared == 0 or
          squared >= int64(FixedScale + 1) * int64(FixedScale + 1):
        continue
      let
        distance = length(offset)
        peerDirection = trafficDirections[j]
        agreement = dot(forward, peerDirection)
        ahead = dot(offset, forward)
      if peer.owner == unit.owner and peerDirection != FixedVec2Zero and
        agreement > 0.5'fx:
          # Alignment is a small lateral bias among compatible moving neighbors.
          # It never attracts a unit toward somebody else's destination.
          alignment += dot(peerDirection, lateral)
          inc aligned
      if ahead <= FixedZero:
        continue
      let across = dot(offset, lateral)
      if peerDirection != FixedVec2Zero and agreement < -0.25'fx:
        # Both sides keep right while retaining forward motion. No actor waits
        # for one peer to complete a reserved tile-sized sidestep.
        avoidance -= (1'fx - distance) * 0.6'fx
      elif abs(across) < 0.44'fx and distance < 0.65'fx:
        let side = if across > FixedZero: -FixedOne else: FixedOne
        avoidance += side * (0.65'fx - distance) * 0.3'fx
    if aligned > 0:
      alignment = alignment / fixed(aligned) * 0.15'fx
    trafficSteering[i] = lateral * clamp(
      avoidance + alignment, -0.45'fx, 0.45'fx
    )

proc retainedBlockedEndpoint(w: World, unit: Unit): bool =
  ## This is order state, not occupancy: friendly pressure may move the body
  ## without invalidating the terrain proof. All real static edits invalidate.
  if unit.blockedEndpointValid and
      (unit.blockedEndpointRevision != w.pathTerrainRevision or
       w.tileOpen(unit.goal) or not w.tileOpen(unit.blockedEndpoint)):
    unit.blockedEndpointValid = false
    unit.clearPath()
    unit.repathCooldown = 0
  unit.blockedEndpointValid

proc nearestLegalEndpoint(w: World, goal, endpoint: Tile2): bool =
  ## Cache only a proven nearest legal tile, never an arbitrary budget prefix.
  ## Any closer octile candidate lies within this finite square. Equal-distance
  ## alternatives do not invalidate a route already proven reachable by A*.
  let best = octileDistance(goal.x, goal.y, endpoint.x, endpoint.y)
  let radius = best div OrthogonalCost
  # This optional proof must not turn an early budget prefix into a large
  # second search. Unknown remains unknown and uses the existing retry policy.
  if int64(radius*2+1) * int64(radius*2+1) > MaxPathExpansions:
    return false
  for y in max(0'i32, goal.y.int32-radius) .. min(w.map.side-1, goal.y.int32+radius):
    for x in max(0'i32, goal.x.int32-radius) .. min(w.map.side-1, goal.x.int32+radius):
      if octileDistance(goal.x, goal.y, x, y) < best and w.tileOpen(x,y):
        return false
  true

proc crowdedArrival(w: World, unit: Unit, target: FixedVec2): bool =
  ## Lets a move settle near a claimed destination without losing free precision.
  if unit.state != UnitMoving or length(target - unit.body.pos) > 0.6'fx or
    not w.bodyGroundOpen(unit, unit.body.pos) or
    not w.routeSegmentOpen(unit, target):
      return false
  for otherIndex in trafficGrid.neighbors(target):
    let peer = w.units[otherIndex]
    if peer.id == unit.id or peer.state in {UnitDying, UnitInMine, UnitInHall}:
      continue
    # Friendly bodies yield, so reach the destination area before settling.
    # Foreign bodies retain their solid core and need a wider arrival margin.
    if peer.owner == unit.owner and length(target - unit.body.pos) > 0.3'fx:
      continue
    if peer.hasGoal and peer.state notin {UnitAttacking, UnitChopping,
      UnitBuilding, UnitDepositGold, UnitDepositWood} and
      length(peer.waypointPosition(peer.goal) - target) > 0.1'fx:
        continue
    let clearance = int64(int32(unit.body.radius + peer.body.radius))
    if lengthSquared(peer.body.pos - target) < clearance * clearance:
      return true

proc advanceMovement(w: World, index: int32) =
  ## Uses paths for distant travel and continuous steering near clear goals.
  if not w.units[index].hasGoal:
    return
  if w.units[index].animation == RunAnimation:
    w.units[index].animation = IdleAnimation
  let retained = w.retainedBlockedEndpoint(w.units[index])
  if retained and w.units[index].arrivedAt(w.units[index].blockedEndpoint):
    w.units[index].animation = IdleAnimation
    return
  if w.units[index].arrivedAt(w.units[index].goal):
    ## Stay on the order. Clearing the goal here left harvest and build
    ## peons idle-not-idle after a shove off the ring.
    return
  let
    unit = w.units[index]
    target = unit.waypointPosition(unit.goal)
    toward = target - unit.body.pos
  if w.crowdedArrival(unit, target):
    if unit.attackMoveFallingBack:
      unit.holdAttackMoveFallback()
    else:
      unit.clearOrder(false)
    return
  if length(toward) <= 1.5'fx and w.routeSegmentOpen(unit, target):
    w.steerUnit(index, toward)
    return
  if w.units[index].path.len == 0:
    w.requestPath(index)
    return
  while w.units[index].pathIndex < int32(w.units[index].path.len):
    if w.canAdvanceWaypoint(w.units[index]):
      inc w.units[index].pathIndex
      continue
    let
      unit = w.units[index]
      toward = unit.routeWaypoint(unit.pathIndex.int) - unit.body.pos
      direct = unit.body.pos + desiredStep(
        FixedVec2Zero, toward, w.moveSpeed(unit), FixedZero
      )
    if not w.bodySegmentOpen(unit, direct, checkBodies = false):
      # Pressure can move a body off a previously clear pulled segment. Route
      # from its new position before wall sliding and crowd pressure cancel.
      unit.clearPath()
      w.requestPath(index)
      unit.repathCooldown = RepathCooldownTicks
      return
    w.steerUnit(index, toward)
    if w.units[index].blockedTicks >= RepathAfterTicks:
      w.units[index].blockedTicks = 0
      w.units[index].clearPath()
      w.requestPath(index)
      w.units[index].repathCooldown = RepathCooldownTicks
    return
  w.units[index].clearPath()
  w.requestPath(index)
  w.units[index].repathCooldown =
    if w.tileOpen(w.units[index].goal.x, w.units[index].goal.y):
      ShortPathCooldownTicks
    else:
      # An unchanged terrain/building goal cannot become reachable through
      # local yielding. Retain intent/partial progress, but retry every half
      # obstruction interval instead of exhausting A* every seven ticks.
      RepathCooldownTicks div 2

proc solvePath(w: World, index: int32) =
  ## Replaces the route from the unit's current tile.
  let retained = w.retainedBlockedEndpoint(w.units[index])
  let routeGoal = if retained: w.units[index].blockedEndpoint else: w.units[index].goal
  let complete = w.findPath(
    w.units[index].tile,
    routeGoal,
    w.units[index].id,
    w.units[index].path
  )
  w.units[index].pathGoal = w.units[index].goal
  if not retained and not complete and w.units[index].path.len > 0 and
      not w.tileOpen(w.units[index].goal):
    let endpoint = w.units[index].path[^1]
    if w.nearestLegalEndpoint(w.units[index].goal, endpoint):
      w.units[index].blockedEndpoint = endpoint
      w.units[index].blockedEndpointValid = true
      w.units[index].blockedEndpointRevision = w.pathTerrainRevision
  let unit = w.units[index]
  w.startRoute(unit)
  while unit.pathIndex < unit.path.len.int32 and w.canAdvanceWaypoint(unit):
    inc unit.pathIndex
  if not complete:
    if w.units[index].state == UnitToTree and w.recoverTreeApproach(index):
      return
    if w.units[index].path.len == 0:
      ## Genuinely nowhere to go. An empty path with `complete` set just
      ## means the unit is already standing on its goal, which is success.
      let hold = w.units[index].holdPosition
      if w.units[index].attackMoveFallingBack:
        w.units[index].holdAttackMoveFallback()
      elif not w.returnFromAutoAttack(index):
        w.units[index].clearOrder(true)
        w.units[index].holdPosition = hold
    else:
      w.units[index].repathCooldown =
        if w.tileOpen(w.units[index].goal.x, w.units[index].goal.y):
          ShortPathCooldownTicks
        else:
          max(w.units[index].repathCooldown, ShortPathCooldownTicks)

proc servePathQueues(w: World) {.measure.} =
  ## Gives each player a FIFO search budget and prunes discarded orders.
  for player in 0 ..< w.pathQueues.len:
    var
      remaining = w.pathQueues[player].len
      slot = 0
      served = 0
    # Recovery can enqueue a fresh request. It gets its turn next tick.
    while remaining > 0:
      dec remaining
      let
        request = w.pathQueues[player][slot]
        index = w.unitIndex(request.unitId)
      if index < 0 or not w.units[index].hasGoal or
          w.units[index].rangedRetreatUntil != 0 or
          w.units[index].goal != request.goal:
        w.pathQueues[player].delete(slot)
        continue
      let unit = w.units[index]
      # A unit can wait inside a construction shell without blocking its queue.
      if served >= PathBudgetPerPlayerTick or
          (unit.constructionSiteId != NoEntity and
            not w.releaseConstructionOccupant(unit)) or
          not w.bodyGroundOpen(unit, unit.body.pos):
        inc slot
        continue
      w.pathQueues[player].delete(slot)
      inc served
      w.solvePath(index)

## Harvesting

proc beginMineTrip(w: World, index, mineId: int32) =
  ## Sends a peon to a gold mine, or fails the order when it cannot be used.
  let mine = w.buildingIndex(mineId)
  if mine < 0 or w.buildings[mine].goldLeft <= 0:
    w.units[index].clearOrder(true)
    return
  if not w.footprintGoal(index, w.buildings[mine].origin,
      w.buildings[mine].footprint):
    return
  w.units[index].state = UnitToMine
  w.units[index].targetId = mineId
  w.units[index].sourceId = mineId
  w.units[index].targetTile = NoTile
  w.units[index].harvestCenter = NoTile

proc beginTreeTrip(w: World, index, treeIndex: int32) =
  ## Sends a peon to a standing tree.
  if treeIndex < 0 or treeIndex >= w.treeWood.len or
    w.treeWood[treeIndex] <= 0:
      w.units[index].clearOrder(true)
      return
  ## A tree fills its own tile, so the goal is the ring around it.
  let tile = tile2(treeIndex mod w.map.side, treeIndex div w.map.side)
  w.units[index].state = UnitToTree
  w.units[index].targetId = NoEntity
  w.units[index].sourceId = NoEntity
  w.units[index].targetTile = tile
  let approach = w.approachTile(tile, (1'i32, 1'i32),
    w.units[index].tile, w.units[index].id)
  if w.map.inGrid(approach):
    w.setGoal(index, approach)
  elif not w.recoverTreeApproach(index):
    w.units[index].clearOrder(true)

proc beginDropOff(w: World, index: int32, wantWood: bool,
    depotId = NoEntity) =
  ## Delivers to a chosen or nearest depot, preserving the harvest assignment.
  let
    owner = w.units[index].owner
    keepTile = w.units[index].targetTile
    keepSource = w.units[index].sourceId
    target = if depotId != NoEntity: depotId
      else: w.nearestDropOff(owner, w.units[index].tile, wantWood)
  if not w.acceptsDeposit(w.units[index], target, wantWood):
    w.units[index].clearOrder(true)
    return
  let structure = w.buildingIndex(target)
  if not w.footprintGoal(index, w.buildings[structure].origin,
      w.buildings[structure].footprint):
    return
  w.units[index].state = if wantWood: UnitToDropWood else: UnitToDropGold
  w.units[index].targetId = target
  w.units[index].targetTile = keepTile
  w.units[index].sourceId = keepSource

proc resumeTreeWork(w: World, index: int32) =
  ## Returns to the current tree or expands around the original assignment.
  let tile = w.units[index].targetTile
  if w.map.inGrid(tile) and w.treeWood[w.map.tileIndex(tile)] > 0:
    w.beginTreeTrip(index, w.map.tileIndex(tile))
    return
  let next = w.nearestTree(w.units[index].harvestCenter)
  if next >= 0:
    w.beginTreeTrip(index, next)
    return
  if w.units[index].carryWood > 0:
    w.beginDropOff(index, true)
  else:
    w.units[index].clearOrder(true)

proc followRally(w: World, index: int32, building: Building) =
  ## Sends new peons to their resource assignment, or follows a ground rally.
  if w.units[index].kind == PeonUnit:
    case building.rallyKind
    of RallyGold:
      let
        mineId = w.blocker[w.map.tileIndex(building.rally)]
        mine = w.buildingIndex(mineId)
      if mine >= 0 and w.buildings[mine].kind == GoldMineBuilding and
          w.buildings[mine].state == BuildingComplete and
          w.buildings[mine].hp > 0 and w.buildings[mine].goldLeft > 0:
        w.beginMineTrip(index, mineId)
        return
    of RallyWood:
      let tree = w.nearestTree(building.rally)
      if tree >= 0:
        w.units[index].harvestCenter = building.rally
        w.beginTreeTrip(index, tree)
        return
    of RallyMove:
      discard
  w.setGoal(index, building.rally)
  if w.units[index].hasGoal:
    w.units[index].state = UnitMoving

proc interiorExitTile(w: World, unit: Unit, structure: Building,
    toward: Tile2): Tile2 =
  ## Chooses the closest safe exit toward the next destination, preferring
  ## empty slots before soft-friendly slots. Both passes check body clearance.
  ## A destroyed structure also releases onto its now-open former footprint.
  let before = unit.body.pos
  var candidates: seq[Tile2]
  if structure.state == BuildingDying:
    for y in structure.origin.y.int32 ..<
        structure.origin.y.int32 + structure.footprint.depth:
      for x in structure.origin.x.int32 ..<
          structure.origin.x.int32 + structure.footprint.width:
        candidates.add tile2(x, y)
  for tile in footprintPerimeter(structure.origin, structure.footprint):
    candidates.add tile
  result = NoTile
  for occupiedPass in [false, true]:
    var bestDistance = int64.high
    for tile in candidates:
      if not w.tileOpen(tile) or w.tileFree(tile.x,tile.y) == occupiedPass:
        continue
      let distance = tileDistanceSquared(tile, toward)
      if distance >= bestDistance:
        continue
      let point = tileCenter(tile)
      unit.body.pos = point
      let allowed = w.bodySegmentOpen(unit, point)
      unit.body.pos = before
      if allowed:
        result = tile
        bestDistance = distance
    if result != NoTile:
      return

proc handleInMine(w: World, index: int32) =
  ## Finishes mining before releasing the load reserved at entry.
  if w.units[index].stateTicks > 0:
    dec w.units[index].stateTicks
    if w.units[index].stateTicks > 0:
      return
  let mine = w.buildingIndex(w.units[index].sourceId)
  if mine < 0:
    return
  let
    unit = w.units[index]
    depotId = w.nearestDropOff(unit.owner, unit.tile, false)
    depot = w.buildingIndex(depotId)
  var toward = unit.tile
  if depot >= 0:
    let approach = w.approachTile(w.buildings[depot].origin,
      w.buildings[depot].footprint, unit.tile, unit.id)
    if w.map.inGrid(approach):
      toward = approach
  let exit = w.interiorExitTile(unit, w.buildings[mine], toward)
  if not w.map.inGrid(exit):
    return  # the ring is full; try again next tick
  if w.buildings[mine].minersInside > 0:
    dec w.buildings[mine].minersInside
  unit.state = UnitIdle
  w.place(unit, exit)
  unit.stepTicks = 0
  w.beginDropOff(index, false, depotId)
  w.rebuildVision()

func treeStockKey(index, wood: int32): uint64 =
  ## Mixes tile and stock into an order-independent map checksum.
  var key = Rng(state: uint64(index) shl 16 or uint64(wood))
  key.next()

proc handleChopping(w: World, index: int32) =
  ## Transfers wood on each hit and keeps partial loads across trees.
  let
    unit = w.units[index]
    treeIndex = w.map.tileIndex(unit.targetTile)
    wood = int32(w.treeWood[treeIndex])
  if wood <= 0:
    w.resumeTreeWork(index)
    return
  dec unit.stateTicks
  unit.animation = AttackAnimation
  let elapsed = ChopTicks - unit.stateTicks
  if elapsed < FirstChopHitTicks or
      (elapsed - FirstChopHitTicks) mod ChopSwingTicks != 0:
    return
  let
    gathered = min(WoodPerChop, min(WoodPerTrip - unit.carryWood, wood))
    remaining = wood - gathered
  unit.carryWood += gathered
  w.treeStockHash = w.treeStockHash xor treeStockKey(treeIndex, wood) xor
    treeStockKey(treeIndex, remaining)
  w.treeWood[treeIndex] = int16(remaining)
  if remaining == 0:
    w.removeTree(treeIndex)
  if unit.carryWood == WoodPerTrip:
    w.beginDropOff(index, true)
  elif remaining == 0:
    w.resumeTreeWork(index)

template trace(w: World, message: string) =
  ## Opt-in narration of one unit's economy decisions. Compile with
  ## `-d:lvdTrace` when a peon is doing something inexplicable.
  when defined(lvdTrace):
    echo "t", w.tick, " ", message

proc resumeHarvest(w: World, index: int32) =
  ## Sends an unloaded peon back to whichever resource it is assigned to.
  ## A mine assignment wins over a tree, and the two are mutually exclusive
  ## because each `begin*Trip` clears the other.
  if w.units[index].sourceId != NoEntity:
    w.beginMineTrip(index, w.units[index].sourceId)
    return
  w.resumeTreeWork(index)

proc handleDeposit(w: World, index: int32) =
  ## Credits cargo on entry, then hides the worker for the delivery interval.
  let
    unit = w.units[index]
    wantWood = unit.state in {UnitToDropWood, UnitDepositWood}
  if not w.acceptsDeposit(unit, unit.targetId, wantWood):
    w.beginDropOff(index, wantWood)
    return
  let depot = w.buildings[w.buildingIndex(unit.targetId)]
  if not adjacentToFootprint(depot.origin, depot.footprint,
      int32(unit.tile.x), int32(unit.tile.y)):
    w.beginDropOff(index, wantWood, depot.id)
    return
  let
    owner = unit.owner
    stats = BuildingTable[depot.kind]
  w.trace("unit " & $w.units[index].id & " deposits " &
    $w.units[index].carryGold & " gold and " & $w.units[index].carryWood &
    " wood")
  if stats.dropOffGold:
    w.players[owner].gold += w.units[index].carryGold
    w.players[owner].goldGathered += w.units[index].carryGold
    w.units[index].carryGold = 0
  if stats.dropOffWood:
    w.players[owner].wood += w.units[index].carryWood
    w.players[owner].woodGathered += w.units[index].carryWood
    w.units[index].carryWood = 0
  let entrance = w.map.tileIndex(unit.tile)
  if w.occupancy[entrance] == unit.id:
    w.occupancy[entrance] = NoEntity
  unit.state = UnitInHall
  unit.stateTicks = DepositTicks
  unit.hasGoal = false
  unit.animation = IdleAnimation
  unit.clearPath()
  w.rebuildVision()

proc handleInHall(w: World, index: int32) =
  ## Leaves only when the visit has finished and a safe exit is available.
  let unit = w.units[index]
  let depotIndex = w.buildingIndex(unit.targetId)
  if depotIndex < 0:
    return
  let depot = w.buildings[depotIndex]
  if depot.owner != unit.owner or depot.hp <= 0 or
      depot.state != BuildingComplete:
    unit.stateTicks = 0
  if unit.stateTicks > 0:
    dec unit.stateTicks
    if unit.stateTicks > 0:
      return
  var toward = unit.tile
  if unit.orderQueue.len > 0:
    let next = unit.orderQueue[0]
    if next.kind in {ActionMove, ActionAttackMove}:
      toward = tile2(next.first, next.second)
    elif next.kind == ActionBuild:
      toward = tile2(next.second, next.third)
  elif unit.sourceId != NoEntity:
    let source = w.buildingIndex(unit.sourceId)
    if source >= 0: toward = w.buildings[source].origin
  elif w.map.inGrid(unit.targetTile):
    toward = unit.targetTile
  let exit = w.interiorExitTile(unit, depot, toward)
  if not w.map.inGrid(exit):
    return
  unit.state = UnitIdle
  w.place(unit, exit)
  unit.stepTicks = 0
  if unit.carryGold > 0 or unit.carryWood > 0:
    let remainingWood = unit.carryWood > 0
    let target = if w.acceptsDeposit(unit, depot.id, remainingWood): depot.id
      else: NoEntity
    w.beginDropOff(index, remainingWood, target)
  elif unit.orderQueue.len > 0:
    # Finish a harvest cycle at its deposit, never strand a miner or lose cargo.
    w.units[index].clearOrder(false)
  elif unit.sourceId != NoEntity or w.map.inGrid(unit.targetTile):
    w.resumeHarvest(index)
  else:
    unit.clearOrder(false)
  w.rebuildVision()

proc handleMineArrival(w: World, index: int32) =
  ## Puts a peon inside a mine when there is room, or leaves it queuing.
  if w.units[index].carryGold > 0 or w.units[index].carryWood > 0:
    ## Never walk a full load back into the ground.
    w.beginDropOff(index, w.units[index].carryWood > 0)
    return
  let mine = w.buildingIndex(w.units[index].sourceId)
  if mine < 0 or w.buildings[mine].goldLeft <= 0:
    w.units[index].clearOrder(true)
    return
  if w.buildings[mine].minersInside >= MinersPerMine:
    return
  let
    entrance = w.map.tileIndex(w.units[index].tile)
    carried = min(GoldPerTrip, w.buildings[mine].goldLeft)
  if w.occupancy[entrance] == w.units[index].id:
    w.occupancy[entrance] = NoEntity
  w.buildings[mine].goldLeft -= carried
  w.units[index].carryGold = carried
  inc w.buildings[mine].minersInside
  w.units[index].state = UnitInMine
  w.units[index].stateTicks = MineTicks
  w.units[index].hasGoal = false
  w.units[index].clearPath()
  w.rebuildVision()

## Units

proc tryAcquire(w: World, index: int32, defend = false,
    immediate = false): bool =
  ## Starts a chase if a visible enemy is in sight. Returns whether one was.
  ## Routine scans are staggered; a defeated target allows an immediate scan.
  if w.units[index].kind == PeonUnit and not w.units[index].attackMove and
      not w.units[index].standGround:
    return false
  if w.units[index].holdFire:
    return false
  if not immediate and (w.tick + w.units[index].id) mod AcquireStagger != 0:
    return false
  let target = w.acquireTarget(w.units[index], defend)
  if target == NoEntity or target == w.units[index].targetId:
    return false
  w.units[index].hasGoal = false
  w.units[index].blockedEndpointValid = false
  w.units[index].blockedTicks = 0
  w.units[index].repathCooldown = 0
  w.units[index].clearPath()
  w.units[index].targetId = target
  w.units[index].attackLastSeen = FixedVec2Zero
  w.units[index].hasAttackLastSeen = false
  w.units[index].pursuingLastSeen = false
  w.units[index].state = UnitChasing
  true

proc autoAcquire(w: World, index: int32) =
  ## Idle units defend themselves; workers do so only when holding position.
  if (w.units[index].kind == PeonUnit and not w.units[index].standGround) or
      w.units[index].holdPosition:
    return
  if w.tryAcquire(index, defend = true):
    w.units[index].autoAttacking = true
    w.units[index].autoAttackOrigin = w.units[index].body.pos

proc finishCombat(w: World, index: int32, failed: bool) =
  ## Returns an idle defender home or resumes its explicit attack-move order.
  if w.returnFromAutoAttack(index): return
  let
    dest = w.units[index].attackMoveGoal
    radius =
      if w.units[index].attackMoveOffset != FixedVec2Zero:
        0.001'fx
      else:
        PathArrive
  if w.units[index].attackMove and w.map.inGrid(dest) and
      length(tileCenter(dest) + w.units[index].attackMoveOffset -
        w.units[index].body.pos) > radius:
    w.units[index].targetId = NoEntity
    w.units[index].state = UnitMoving
    w.units[index].blockedTicks = 0
    w.setGoal(index, dest, w.units[index].attackMoveOffset)
    return
  w.units[index].clearOrder(failed)

proc entityArmor(w: World, id: int32): int32 =
  ## Returns live unit armor or structure base armor plus completed shields.
  if id.isUnitId:
    let index = w.unitIndex(id)
    if index >= 0:
      let unit = w.units[index]
      return w.unitStats(unit.owner, unit.kind).armor
  elif id.isBuildingId:
    let index = w.buildingIndex(id)
    if index >= 0:
      return w.buildingArmor(w.buildings[index])
  0

proc towerAttackDamage(w: World, stats: TowerUpgradeStats, target: int32): int32 =
  ## WC2 tower damage rolls from ceil(half) through full after basic armor.
  ## A fully absorbed hit stays zero and does not advance the random stream.
  let maximum = max(0'i32, stats.basic - w.entityArmor(target)) + stats.piercing
  if maximum > 0:
    result = w.rng.between((maximum + 1) div 2, maximum)

proc applyTowerSplash(w: World, origin: Tile2, stats: TowerUpgradeStats,
    skipId, attacker: int32) =
  ## Adjacent hostile victims each roll against their own armor, then divide.
  ## The one-tile area is LvD's rule; the divisor follows the WC2 recreation.
  if stats.splashDivisor <= 0:
    return
  var hits: seq[int32]
  for unit in w.units:
    if unit.id == skipId or unit.hp <= 0 or
        unit.state in {UnitDying, UnitInMine, UnitInHall} or
        not w.atWar(attacker, unit.owner):
      continue
    if tileDistance(unit.tile, origin) == 1:
      hits.add unit.id
  for structure in w.buildings:
    if structure.id == skipId or structure.hp <= 0 or
        structure.state == BuildingDying or
        not w.atWar(attacker, structure.owner):
      continue
    if w.footprintDistance(origin, structure) == 1:
      hits.add structure.id
  for id in hits:
    let damage = w.towerAttackDamage(stats, id) div stats.splashDivisor
    w.damageEntity(id, damage, attacker, origin)

proc applyStoneImpact(w: World, shot: Projectile, sourceTile: Tile2) =
  ## The stone hits what occupies its landing point. Everything nearby takes
  ## the usual piercing splash, even if the original target escaped.
  var hits: seq[tuple[id: int32, direct: bool]]
  for unit in w.units:
    if unit.state == UnitDying or unit.isInsideBuilding or
        unit.hp <= 0 or
        tileDistance(unit.tile, shot.impactTile) > CatapultSplashRadiusTiles:
      continue
    hits.add (unit.id, targetDistanceSquared(unit.body.pos, shot.destination) <=
      squaredRadius(unit.body.radius))
  for structure in w.buildings:
    if structure.state == BuildingDying or not w.atWar(shot.owner, structure.owner):
      continue
    let distance = w.footprintDistance(shot.impactTile, structure)
    if distance <= CatapultSplashRadiusTiles:
      hits.add (structure.id, distance == 0)
  for (id, direct) in hits:
    if shot.targetId == NoEntity and w.entityHostile(shot.owner, id):
      w.revealRangedShot(shot.sourceId, id, sourceTile, (1'i32, 1'i32))
    if direct:
      let damage = shot.piercing + max(0'i32, shot.basic - w.entityArmor(id))
      w.damageEntity(id, damage, shot.owner, sourceTile,
        friendlyFire = id.isUnitId)
    else:
      w.damageEntity(id, shot.splash, shot.owner, shot.impactTile,
        friendlyFire = id.isUnitId)

proc catapultSplashTile*(shot: Projectile): Tile2 =
  ## Returns the damage tile for a resolved catapult impact.
  if shot.kind == SiegeStone and shot.impactTick > 0 and not shot.missed:
    shot.impactTile
  else:
    NoTile

proc launchProjectile(w: World, shot: var Projectile) =
  ## Flight uses planar tile distance at release and integer tick deadlines.
  let (speed, minTicks, maxTicks) =
    case shot.kind
    of UnitArrow: (17'i32, 2'i32, 11'i32)
    of MagicShot: (12'i32, 3'i32, 12'i32)
    of FireShot, TowerArrow, CannonShell: (13'i32, 4'i32, 13'i32)
    of SiegeStone: (6'i32, 9'i32, 34'i32)
  let
    distance = int64(length(shot.destination - shot.origin))
    rate = int64(fixed(speed))
  shot.impactTick = w.tick +
    clamp(int32((distance * TickRate + rate - 1) div rate), minTicks, maxTicks)
  if shot.kind == SiegeStone:
    shot.impactTile = tile2(whole(shot.destination.x), whole(shot.destination.y))
  if shot.sourceId.isBuildingId:
    let tower = w.buildings[w.buildingIndex(shot.sourceId)]
    w.revealRangedShot(shot.sourceId, shot.targetId, tower.origin, tower.footprint)
  elif shot.kind != FireShot:
    w.revealRangedShot(shot.sourceId, shot.targetId,
      w.entityTile(shot.sourceId), (1'i32, 1'i32))

proc advanceProjectiles(w: World) =
  ## Resolve impacts in shot order after movement. Stones lock their landing
  ## point at launch. Other shots track until their victim dies or takes cover.
  w.projectileImpacts.setLen(0)
  var kept = 0
  for pending in w.projectiles:
    var shot = pending
    if shot.launchTick > w.tick:
      w.projectiles[kept] = shot
      inc kept
      continue
    let launching = shot.impactTick == 0
    if launching:
      if not w.entityAlive(shot.sourceId):
        continue
      shot.origin = w.projectileTarget(shot.sourceId)
    if launching or shot.kind != SiegeStone:
      let targetAlive = w.entityAlive(shot.targetId)
      if targetAlive and (shot.kind != SiegeStone or
          w.entityVisible(shot.owner, shot.targetId)):
        shot.destination = w.projectileTarget(shot.targetId)
        shot.impactTile = w.entityTile(shot.targetId)
      if launching:
        if shot.kind == SiegeStone:
          let source = w.units[w.unitIndex(shot.sourceId)]
          if not source.outsideCatapultMinimum(shot.destination) or
              (shot.automatic and (source.holdFire or
                w.friendlyInStoneSplash(shot.owner, shot.destination))):
            source.cooldown = 0
            source.animation = IdleAnimation
            continue
        w.launchProjectile(shot)
        if shot.kind == SiegeStone and shot.targetId == NoEntity:
          let source = w.units[w.unitIndex(shot.sourceId)]
          if source.groundAttack and source.groundAttackPoint == shot.destination and
              source.orderQueue.len > 0:
            source.clearOrder(false)
      if not targetAlive and shot.kind != SiegeStone:
        shot.targetId = NoEntity
    if shot.impactTick > w.tick:
      w.projectiles[kept] = shot
      inc kept
      continue

    w.projectileImpacts.add shot
    if shot.missed:
      continue
    let
      sourceTile = tile2(whole(shot.origin.x), whole(shot.origin.y))
      target = shot.targetId
    case shot.kind
    of TowerArrow, CannonShell:
      let towerKind =
        if shot.kind == TowerArrow: GuardTowerUpgrade else: CannonTowerUpgrade
      let stats = towerUpgradeStats(towerKind)
      if w.entityAlive(target) and w.entityHostile(shot.owner, target):
        w.damageEntity(target, w.towerAttackDamage(stats, target), shot.owner,
          sourceTile)
      w.applyTowerSplash(shot.impactTile, stats, target, shot.owner)
    of SiegeStone:
      w.applyStoneImpact(shot, sourceTile)
    else:
      if w.entityAlive(target):
        let damage = shot.piercing + max(0'i32, shot.basic - w.entityArmor(target))
        w.damageEntity(target, damage, shot.owner, sourceTile)
  w.projectiles.setLen(kept)

proc retreatTile(w: World, unit: Unit, threat: FixedVec2, radius: int32,
    awayOnly = false): Tile2 =
  ## Picks clear ground behind the unit that increases separation.
  let
    separation = targetDistanceSquared(unit.body.pos, threat)
    away = unit.body.pos - threat
    rear = unit.body.pos + normalize(away) * fixed(radius)
  result = NoTile
  var best = int64.high
  for dy in -radius .. radius:
    for dx in -radius .. radius:
      let
        tile = tile2(unit.tile.x.int32 + dx, unit.tile.y.int32 + dy)
        center = tileCenter(tile)
        distance = targetDistanceSquared(center, rear)
      if distance >= best or targetDistanceSquared(center, threat) <= separation or
          (awayOnly and dot(center - unit.body.pos, away) < FixedZero) or
          not w.tileFree(tile.x.int32, tile.y.int32) or
          w.goalClaimed(tile, unit.id) or not w.routeSegmentOpen(unit, center):
        continue
      result = tile
      best = distance

proc startRangedRetreat(w: World, target: int32, attacker: Unit) =
  let index = w.unitIndex(target)
  if index < 0:
    return
  let
    unit = w.units[index]
    reach = unitOf(unit.owner, unit.kind).rangeTiles
  if reach <= 1 or unit.hp <= 0 or unit.holdPosition or unit.standGround or
      unit.rangedRetreatUntil != 0 or w.tick < unit.rangedRetreatReadyTick:
    return
  if unit.state notin {UnitIdle, UnitAttacking, UnitChasing} and
      (unit.state != UnitMoving or not unit.attackMove):
    return
  if unit.state == UnitIdle and unit.orderQueue.len > 0:
    return
  let
    threat =
      if attacker.body.pos != unit.body.pos: attacker.body.pos
      else: unit.body.pos - direction(attacker.body.facing) * FixedHalf
    destination = w.retreatTile(unit, threat, min(2'i32, reach - 1), awayOnly = true)
  if destination == NoTile:
    return

  if unit.state == UnitIdle:
    unit.autoAttacking = true
    unit.autoAttackOrigin = unit.body.pos
  if unit.targetId == NoEntity:
    unit.targetId = attacker.id
  unit.state = UnitChasing
  unit.animation = IdleAnimation
  unit.rangedRetreatUntil = w.tick + RangedRetreatTicks
  w.setGoal(index, destination, search = false)

proc advanceRangedRetreat(w: World, index: int32): bool =
  let unit = w.units[index]
  if unit.rangedRetreatUntil == 0:
    return false
  if w.tick < unit.rangedRetreatUntil and
      unit.blockedTicks < RangedRetreatBlockedTicks and
      not unit.arrivedAt(unit.goal):
    w.steerUnit(index, unit.waypointPosition(unit.goal) - unit.body.pos)
    return true
  unit.rangedRetreatUntil = 0
  unit.rangedRetreatReadyTick = w.tick + unit.cooldown + 1
  unit.hasGoal = false
  unit.blockedTicks = 0
  unit.animation = IdleAnimation
  unit.clearPath()

proc strikeTarget(w: World, index: int32, target: int32,
    point = FixedVec2Zero) =
  ## Starts one attack, optionally aimed at an explicit ground point.
  let
    unit = w.units[index]
    stats = w.unitStats(unit.owner, unit.kind)
    missed = stats.missPercent > 0 and w.rng.chance(stats.missPercent)
  if unit.kind in {ArcherUnit, MageUnit, ClericUnit, SummonUnit, CatapultUnit}:
    let kind =
      case unit.kind
      of ArcherUnit: UnitArrow
      of MageUnit, ClericUnit: MagicShot
      of SummonUnit: FireShot
      else: SiegeStone
    var shot = Projectile(kind: kind, owner: unit.owner, sourceId: unit.id,
      targetId: target, startTick: w.tick, launchTick: w.tick,
      origin: unit.body.pos,
      destination: (if target == NoEntity: point else: w.projectileTarget(target)),
      facing: unit.body.facing,
      impactTile: w.entityTile(target), basic: stats.basic,
      piercing: stats.piercing, splash: stats.splash, missed: missed,
      automatic: unit.autoAttacking or unit.attackMove)
    if kind == SiegeStone:
      shot.launchTick += CatapultWindupTicks
    else:
      w.launchProjectile(shot)
    w.projectiles.add shot
  else:
    if not missed:
      w.damageEntity(target, attackDamage(stats, w.entityArmor(target)),
        unit.owner, unit.tile)
    if target.isUnitId:
      w.startRangedRetreat(target, unit)

proc needsAttackMoveFallback(unit: Unit, stats: UnitStats): bool =
  ## Wounded melee units may retreat unless ordered to hold their ground.
  unit.attackMove and not unit.standGround and
    stats.rangeTiles == 1 and unit.hp * 5 < stats.hp

proc hasCombatSupport(w: World, unit: Unit): bool =
  ## Require a nearby ally fighting a nearby enemy and able to hold the line.
  for ally in w.units:
    if ally.id == unit.id or ally.state notin {UnitAttacking, UnitChasing} or
        tileDistance(unit.tile, ally.tile) > CombatSupportTiles or
        (ally.owner != unit.owner and
          not w.diplomacy.sharesVision(unit.owner, ally.owner)):
      continue
    if w.entityAlive(ally.targetId) and w.entityHostile(unit.owner, ally.targetId) and
        w.entityVisible(unit.owner, ally.targetId) and
        w.rangeToTarget(unit, ally.targetId) <= CombatSupportTiles and
        (not ally.standGround or w.targetInAttackRange(ally, ally.targetId,
          unitOf(ally.owner, ally.kind).rangeTiles)) and
        not ally.needsAttackMoveFallback(unitOf(ally.owner, ally.kind)):
      return true

proc startAttackMoveFallback(w: World, index, target: int32): bool =
  let
    unit = w.units[index]
    dest = w.retreatTile(unit, tileCenter(w.entityTile(target)), FallbackTiles)
  if dest == NoTile: return false
  unit.attackMoveFallingBack = true
  unit.targetId = NoEntity
  unit.state = UnitMoving
  unit.animation = IdleAnimation
  w.setGoal(index, dest)
  true

proc handleGroundAttack(w: World, index: int32) =
  ## Bombards the exact ordered point; a nearby aim never pulls the siege closer.
  let
    unit = w.units[index]
    aim = unit.groundAttackPoint
    stats = unitOf(unit.owner, unit.kind)
  if not unit.outsideCatapultMinimum(aim):
    unit.state = UnitAttacking
    unit.hasGoal = false
    unit.clearPath()
    unit.animation = IdleAnimation
    return
  if targetDistanceSquared(unit.body.pos, aim) >
      squaredRadius(rangedUnitRadius(stats.rangeTiles)):
    if unit.standGround:
      unit.stopCombatMovement()
      unit.state = UnitChasing
      unit.animation = IdleAnimation
      return
    let destination = tile2(whole(aim.x), whole(aim.y))
    unit.state = UnitChasing
    if not unit.hasGoal:
      w.setGoal(index, destination, aim - tileCenter(destination))
    return
  unit.state = UnitAttacking
  unit.hasGoal = false
  unit.clearPath()
  let heading = angle(aim - unit.body.pos)
  turnToward(unit.body.facing, heading, CatapultTurnRate)
  unit.applyBody()
  if abs(shortestTurn(unit.body.facing, heading)) > CatapultAimAngle or
      unit.cooldown > 0:
    unit.animation = IdleAnimation
    return
  unit.cooldown = stats.cooldownTicks
  unit.animation = AttackAnimation
  unit.animationTicks = 0
  w.strikeTarget(index, NoEntity, aim)

proc pursueLastSeen(w: World, index: int32): bool =
  ## Searches a direct unit target's last sighting until seen again or reached.
  let unit = w.units[index]
  if not unit.hasAttackLastSeen:
    return false
  let target = w.unitIndex(unit.targetId)
  if target >= 0 and not w.atWar(unit.owner, w.units[target].owner):
    w.finishCombat(index, false)
    return true
  if w.entityVisible(unit.owner, unit.targetId):
    unit.attackLastSeen = w.units[target].body.pos
    if unit.pursuingLastSeen:
      unit.pursuingLastSeen = false
      unit.hasGoal = false
      unit.blockedEndpointValid = false
      unit.blockedTicks = 0
      unit.repathCooldown = 0
      unit.clearPath()
    return false
  if target >= 0 and w.units[target].state == UnitDying and
      w.visible(unit.owner, w.units[target].tile):
    # A witnessed death completes combat; a death hidden by fog does not.
    return false
  if unit.standGround:
    unit.stopCombatMovement()
    unit.state = UnitChasing
    unit.pursuingLastSeen = true
    unit.animation = IdleAnimation
    return true
  let
    destination = tile2(whole(unit.attackLastSeen.x),
      whole(unit.attackLastSeen.y))
    offset = w.legalGoalOffset(unit, destination,
      unit.attackLastSeen - tileCenter(destination))
  if not unit.pursuingLastSeen or not unit.hasGoal or
      unit.goal != destination or unit.goalOffset != offset:
    w.setGoal(index, destination, offset)
  unit.pursuingLastSeen = true
  unit.state = UnitChasing
  if unit.arrivedAt(unit.goal) or
      (w.retainedBlockedEndpoint(unit) and
        unit.arrivedAt(unit.blockedEndpoint)):
    w.finishCombat(index, false)
  true

proc handleCombat(w: World, index: int32, rescanAttackMove = true) =
  ## Chases a target until it is in range, then swings on cooldown.
  let
    unit = w.units[index]
    stats = unitOf(unit.owner, unit.kind)
  if unit.groundAttack:
    w.handleGroundAttack(index)
    return
  if unit.holdFire and (unit.autoAttacking or unit.attackMove):
    w.finishCombat(index, false)
    return
  if w.pursueLastSeen(index):
    return
  var target = unit.targetId
  if unit.attackMove and rescanAttackMove:
    let valid = w.entityAlive(target) and w.entityHostile(unit.owner, target) and
      w.entityVisible(unit.owner, target)
    let readyToStrike = valid and unit.cooldown <= 0 and
      (not isCaster(unit.kind) or unit.mana >= CasterAttackManaCost) and
      w.targetInAttackRange(unit, target, stats.rangeTiles)
    if w.tryAcquire(index, immediate = not valid or readyToStrike):
      target = unit.targetId
    elif not valid:
      w.finishCombat(index, false)
      return
  elif not unit.attackMove and not w.entityAlive(target):
    if unit.orderQueue.len == 0 and
        w.tryAcquire(index, defend = unit.autoAttacking, immediate = true):
      target = unit.targetId
      if not unit.autoAttacking:
        unit.autoAttacking = true
        unit.autoAttackOrigin = unit.body.pos
    else:
      w.finishCombat(index, false)
      return
  if not unit.attackMove and
      (not w.entityHostile(unit.owner, target) or
        not w.entityVisible(unit.owner, target)):
    w.finishCombat(index, false)
    return
  if w.units[index].autoAttacking:
    let
      origin = w.units[index].autoAttackOrigin
      home = tile2(whole(origin.x), whole(origin.y))
      distanceFromHome =
        if target.isBuildingId:
          w.footprintDistance(home, w.buildings[w.buildingIndex(target)])
        else:
          tileDistance(home, w.entityTile(target))
    if distanceFromHome > stats.sightTiles:
      w.finishCombat(index, false)
      return
  if unit.kind == CatapultUnit:
    let aim = w.projectileTarget(target)
    if not unit.outsideCatapultMinimum(aim):
      unit.state = UnitAttacking
      unit.hasGoal = false
      unit.clearPath()
      unit.animation = IdleAnimation
      return
    if (unit.autoAttacking or unit.attackMove) and
        w.friendlyInStoneSplash(unit.owner, aim):
      w.finishCombat(index, false)
      return
  if w.targetInAttackRange(unit, target, stats.rangeTiles):
    if unit.needsAttackMoveFallback(stats) and w.hasCombatSupport(unit) and
        w.startAttackMoveFallback(index, target):
      return
    w.units[index].state = UnitAttacking
    w.units[index].hasGoal = false
    w.units[index].clearPath()
    let aim =
      if unit.kind == CatapultUnit: w.projectileTarget(target)
      else: tileCenter(w.entityTile(target))
    let toward = aim - unit.body.pos
    if toward != FixedVec2Zero:
      let
        heading = angle(toward)
        rate = if unit.kind == CatapultUnit: CatapultTurnRate else: FixedPi
      turnToward(unit.body.facing, heading, rate)
      unit.applyBody()
      if unit.kind == CatapultUnit and
          abs(shortestTurn(unit.body.facing, heading)) > CatapultAimAngle:
        unit.animation = IdleAnimation
        return
    if w.units[index].cooldown <= 0:
      if isCaster(unit.kind):
        if unit.mana < CasterAttackManaCost:
          unit.animation = IdleAnimation
          return
        unit.mana -= CasterAttackManaCost
      w.units[index].cooldown = stats.cooldownTicks
      w.units[index].animation =
        if (w.units[index].id + w.tick) mod 2 == 0: AttackAnimation
        else: AttackAlternateAnimation
      w.units[index].animationTicks = 0
      w.strikeTarget(index, target)
    return
  w.units[index].state = UnitChasing
  if unit.standGround:
    unit.stopCombatMovement()
    unit.animation = IdleAnimation
    if unit.autoAttacking or unit.attackMove:
      w.finishCombat(index, false)
    return
  if w.units[index].repathCooldown > 0:
    return
  let targetTile = w.entityTile(target)
  if not w.units[index].hasGoal or
      not w.map.inGrid(w.units[index].pathGoal) or
      tileDistance(targetTile, w.units[index].pathGoal) > 4:
    if target.isBuildingId:
      let
        structure = w.buildingIndex(target)
        approach = w.approachTile(w.buildings[structure].origin,
          w.buildings[structure].footprint, w.units[index].tile,
          w.units[index].id)
      if not w.map.inGrid(approach):
        w.finishCombat(index, true)
        return
      w.setGoal(index, approach)
      w.units[index].state = UnitChasing
      w.units[index].targetId = target
    else:
      w.setGoal(index, targetTile)
      w.units[index].repathCooldown = RepathCooldownTicks

proc startNextOrder(w: World, index: int32)

proc advanceMagic(w: World, unit: Unit) =
  ## Regenerates caster mana and exhausts summoned magic without healing.
  if unit.hp <= 0 or unit.state == UnitDying:
    return
  if unit.unholyArmorTicks > 0:
    dec unit.unholyArmorTicks
  if isCaster(unit.kind):
    if unit.mana < CasterMaxMana:
      inc unit.manaRegenTicks
      if unit.manaRegenTicks >= CasterManaRegenTicks:
        unit.mana = min(CasterMaxMana, unit.mana + 1)
        unit.manaRegenTicks = 0
    else:
      unit.manaRegenTicks = 0
  elif isSummon(unit.kind):
    inc unit.manaRegenTicks
    if unit.manaRegenTicks >= SummonDecayTicks:
      unit.manaRegenTicks = 0
      if unit.mana > 0:
        dec unit.mana
      else:
        unit.hp = max(0'i32, unit.hp - SummonDecayDamage)
        if unit.hp == 0:
          w.killUnit(w.unitIndex(unit.id))

proc repairTarget(w: World, unit: Unit, buildingId: int32): int32 =
  ## Finds a living completed structure this worker owns and can maintain.
  result = w.buildingIndex(buildingId)
  if result < 0:
    return
  let structure = w.buildings[result]
  if unit.kind != PeonUnit or unit.hp <= 0 or
      structure.owner != unit.owner or structure.hp <= 0 or
      structure.kind == GoldMineBuilding or
      structure.state != BuildingComplete:
    result = -1

proc handleRepair(w: World, index: int32) =
  ## Repairs in paid steps, stopping when complete or resources run out.
  let
    unit = w.units[index]
    target = w.repairTarget(unit, unit.targetId)
  if target < 0:
    unit.clearOrder(true)
    return
  let
    structure = w.buildings[target]
    maximum = structure.maxHp
  if structure.hp >= maximum:
    unit.clearOrder(false)
    return
  if not adjacentToFootprint(structure.origin, structure.footprint,
      unit.tile.x.int32, unit.tile.y.int32):
    if unit.state != UnitToRepair or not unit.hasGoal:
      if w.footprintGoal(index, structure.origin, structure.footprint):
        unit.state = UnitToRepair
        unit.targetId = structure.id
    return
  if unit.state == UnitToRepair:
    unit.state = UnitRepairing
    unit.stateTicks = WorkerRepairTicks
    unit.hasGoal = false
    unit.clearPath()
    unit.animation = AttackAnimation
    unit.animationTicks = 0
    let toward = tileCenter(structure.origin) - unit.body.pos
    if toward != FixedVec2Zero:
      turnToward(unit.body.facing, angle(toward), FixedPi)
      unit.applyBody()
    return
  if unit.stateTicks > 0:
    dec unit.stateTicks
    if unit.stateTicks > 0:
      return
  if w.players[unit.owner].gold < WorkerRepairGold or
      w.players[unit.owner].wood < WorkerRepairWood:
    unit.clearOrder(true)
    return
  w.players[unit.owner].gold -= WorkerRepairGold
  w.players[unit.owner].wood -= WorkerRepairWood
  w.buildings[target].hp = min(maximum, structure.hp + WorkerRepairHp)
  if w.buildings[target].hp >= maximum:
    unit.clearOrder(false)
  else:
    unit.stateTicks = WorkerRepairTicks
    unit.animation = AttackAnimation
    unit.animationTicks = 0

proc advanceUnit(w: World, index: int32) =
  ## Runs one unit for one tick.
  let unit = w.units[index]
  w.advanceMagic(unit)
  if unit.constructionSiteId != NoEntity:
    if not w.workingConstructionOccupant(unit) and
        not w.releaseConstructionOccupant(unit): return
  if unit.state notin {UnitDying, UnitInMine, UnitInHall} and
      not w.workingConstructionOccupant(unit) and
      not w.bodyGroundOpen(unit, unit.body.pos):
    return
  if w.units[index].state == UnitDying:
    inc w.units[index].animationTicks
    dec w.units[index].deathTicks
    return

  if unit.hasAttackLastSeen and w.entityVisible(unit.owner, unit.targetId):
    # Keep sightings current even during a weapon windup or ranged retreat.
    unit.attackLastSeen = w.units[w.unitIndex(unit.targetId)].body.pos
  inc w.units[index].animationTicks
  if unit.cooldown > 0:
    dec unit.cooldown
    # The stone leaves at the end of the tick. Keep the chassis aimed until
    # then, even if a new order arrives during the Fire animation.
    if unit.kind == CatapultUnit and
        unit.cooldown >= unitOf(unit.owner, unit.kind).cooldownTicks -
          CatapultWindupTicks:
      return
  if w.advanceRangedRetreat(index):
    return
  if w.units[index].state == UnitIdle:
    w.startNextOrder(index)
  if w.units[index].repathCooldown > 0:
    dec w.units[index].repathCooldown

  let tile = w.units[index].tile
  case w.units[index].state
  of UnitDying:
    return
  of UnitInMine:
    w.handleInMine(index)
    return
  of UnitInHall:
    w.handleInHall(index)
    return
  of UnitChopping:
    w.handleChopping(index)
    return
  of UnitBuilding:
    let site = w.buildingIndex(w.units[index].targetId)
    if site < 0 or w.buildings[site].state != BuildingUnderConstruction:
      w.units[index].clearOrder(site < 0)
    else:
      w.units[index].animation = AttackAnimation
    return
  of UnitRepairing:
    w.handleRepair(index)
    return
  of UnitDepositGold, UnitDepositWood:
    w.handleDeposit(index)
    return
  of UnitIdle:
    w.units[index].animation = IdleAnimation
    w.autoAcquire(index)
    if w.units[index].state == UnitIdle:
      return
  of UnitAttacking, UnitChasing:
    w.handleCombat(index)
  of UnitMoving:
    if unit.attackMoveFallingBack:
      if (w.tick + unit.id) mod AcquireStagger == 0 and
          (not unit.needsAttackMoveFallback(unitOf(unit.owner, unit.kind)) or
            not w.hasCombatSupport(unit)):
        unit.attackMoveFallingBack = false
        w.finishCombat(index, false)
      elif unit.hasGoal and (unit.arrivedAt(unit.goal) or
          (w.retainedBlockedEndpoint(unit) and unit.arrivedAt(unit.blockedEndpoint))):
        unit.holdAttackMoveFallback()
    elif w.units[index].attackMove and w.tryAcquire(index):
      w.handleCombat(index, rescanAttackMove = false)
    elif w.units[index].arrivedAt(w.units[index].goal):
      # A completed Move is idle, not a permanent Hold. Queued successors
      # start before idle acquisition on the next tick.
      w.units[index].clearOrder(false)
      return
  of UnitToMine:
    let mine = w.buildingIndex(w.units[index].sourceId)
    if mine < 0:
      w.units[index].clearOrder(true)
      return
    if adjacentToFootprint(
      w.buildings[mine].origin,
      w.buildings[mine].footprint,
      int32(tile.x),
      int32(tile.y)
    ):
      w.handleMineArrival(index)
      return
  of UnitToTree:
    let treeIndex = w.map.tileIndex(w.units[index].targetTile)
    if w.treeWood[treeIndex] <= 0:
      w.resumeTreeWork(index)
      return
    if tileDistance(tile, w.units[index].targetTile) <= 1:
      w.units[index].state = UnitChopping
      w.units[index].stateTicks = ChopTicks
      w.units[index].animation = AttackAnimation
      w.units[index].hasGoal = false
      w.units[index].clearPath()
      return
  of UnitToDropGold, UnitToDropWood:
    let wantWood = w.units[index].state == UnitToDropWood
    let structure = w.buildingIndex(w.units[index].targetId)
    if not w.acceptsDeposit(w.units[index], w.units[index].targetId, wantWood):
      ## The depot went down mid-trip; look for another one.
      w.beginDropOff(index, wantWood)
      return
    if adjacentToFootprint(w.buildings[structure].origin,
        w.buildings[structure].footprint, int32(tile.x), int32(tile.y)):
      w.handleDeposit(index)
      return
  of UnitToBuild:
    let site = w.buildingIndex(w.units[index].targetId)
    if site < 0 or w.buildings[site].state != BuildingUnderConstruction:
      w.units[index].clearOrder(true)
      return
    if adjacentToFootprint(
      w.buildings[site].origin,
      w.buildings[site].footprint,
      int32(tile.x),
      int32(tile.y)
    ):
      w.buildings[site].builderId = w.units[index].id
      w.units[index].state = UnitBuilding
      w.units[index].hasGoal = false
      w.units[index].clearPath()
      return
  of UnitToRepair:
    w.handleRepair(index)
    if unit.state != UnitToRepair:
      return

  w.advanceMovement(index)

## Structures

proc unitCount*(w: World, player: int32): int32 =
  ## Counts a player's living units.
  for unit in w.units:
    if unit.owner == player and unit.state != UnitDying:
      inc result

proc activeBuilderFor*(w: World, structure: Building): int32 =
  ## A remembered identifier alone does not own a site: the live assignment does.
  let index = w.unitIndex(structure.builderId)
  if index < 0: return -1
  let unit = w.units[index]
  if unit.hp <= 0 or unit.owner != structure.owner or unit.kind != PeonUnit or
      unit.targetId != structure.id or unit.state notin {UnitToBuild, UnitBuilding}:
    return -1
  index

proc towerAttackCircle*(tower: Building): tuple[center: FixedVec2, radius: Fixed] =
  ## Measure from the tower's center, preserving straight-line reach past its walls.
  let half = fixedVec2(fixed(tower.footprint.width), fixed(tower.footprint.depth)) / fixed(2)
  (fixedVec2(fixed(tower.origin.x.int32), fixed(tower.origin.y.int32)) + half,
    fixed(towerUpgradeStats(tower.towerUpgrade).rangeTiles) + half.x)

proc towerTarget*(w: World, tower: Building): int32 =
  ## Shares visible hostile target selection with projectile presentation.
  ## Callers check construction, upgrade progress, cooldown, and scan cadence.
  result = NoEntity
  if tower.kind != TowerBuilding or tower.towerUpgrade == NoTowerUpgrade:
    return
  let
    (center, radius) = towerAttackCircle(tower)
    minimumSquared = squaredRadius(fixed(towerUpgradeStats(tower.towerUpgrade).minRangeTiles))
    maximumSquared = squaredRadius(radius)
  var best = int64.high
  for other in w.units:
    if other.hp <= 0 or not w.atWar(tower.owner, other.owner) or
        not w.unitVisible(tower.owner, other):
      continue
    let distance = targetDistanceSquared(center, other.body.pos)
    if distance < minimumSquared or distance > maximumSquared:
      continue
    if distance < best or (distance == best and other.id < result):
      best = distance
      result = other.id
  for other in w.buildings:
    if other.hp <= 0 or other.state == BuildingDying or
        not w.atWar(tower.owner, other.owner) or
        not w.buildingVisible(tower.owner, other):
      continue
    let distance = footprintDistanceSquared(center, other)
    if distance < minimumSquared or distance > maximumSquared:
      continue
    if distance < best or (distance == best and other.id < result):
      best = distance
      result = other.id

proc constructionHp(building: Building, remaining: int32): int32 =
  ## Returns the health an undamaged site has earned at this stage.
  let
    total = max(1'i32, building.buildTotal)
    built = total - clamp(remaining, 0'i32, total)
  max(1'i32, int32(int64(building.maxHp) * int64(built) div int64(total)))

proc removeTrainingSlot(w: World, index, slot: int32) =
  let building = addr w.buildings[index]
  for next in slot ..< building.queueLength - 1:
    building.queue[next] = building.queue[next + 1]
    building.queueTickets[next] = building.queueTickets[next + 1]
  dec building.queueLength
  building.queue[building.queueLength] = 0
  building.queueTickets[building.queueLength] = 0
  if slot == 0:
    building.trainTicks =
      if building.queueLength > 0 and not w.instantTraining:
        unitOf(building.owner, UnitKind(building.queue[0] - 1)).trainTicks
      else:
        0

proc advanceBuilding(w: World, index: int32) =
  ## Runs construction, research, training, and a tower's installed weapon.
  if w.buildings[index].state == BuildingDying:
    dec w.buildings[index].deathTicks
    return
  if w.buildings[index].owner < 0:
    return

  if w.buildings[index].state == BuildingUnderConstruction:
    let builderIndex = w.activeBuilderFor(w.buildings[index])
    if builderIndex < 0:
      w.buildings[index].builderId = NoEntity
      return  # paused until another peon adopts the site
    if w.units[builderIndex].state != UnitBuilding or
        not constructionInRange(w.buildings[index], w.units[builderIndex]):
      return
    if w.buildings[index].buildTicks <= 1 and
        not w.releaseConstructionOccupant(w.units[builderIndex],
          w.buildings[index].id): return
    let
      building = w.buildings[index]
      remaining = max(0'i32, building.buildTicks - 1)
      earned = building.constructionHp(remaining) -
        building.constructionHp(building.buildTicks)
    w.buildings[index].buildTicks = remaining
    w.buildings[index].hp += earned
    if w.buildings[index].buildTicks <= 0:
      w.buildings[index].state = BuildingComplete
      w.buildings[index].builderId = NoEntity
      inc w.players[w.buildings[index].owner].buildingsBuilt
      w.units[builderIndex].clearOrder(false)
      w.recomputeFoodCap(w.buildings[index].owner)
    return

  if w.buildings[index].towerUpgradeTicks > 0:
    dec w.buildings[index].towerUpgradeTicks
    if w.buildings[index].towerUpgradeTicks > 0:
      return
    w.buildings[index].towerUpgrade = w.buildings[index].towerUpgradeTarget
    let maximum = towerUpgradeStats(w.buildings[index].towerUpgrade).hp
    w.buildings[index].hp += maximum - w.buildings[index].maxHp
    w.buildings[index].maxHp = maximum
    w.buildings[index].clearTowerUpgrade()

  if w.buildings[index].researchTicks > 0:
    dec w.buildings[index].researchTicks
    if w.buildings[index].researchTicks == 0:
      let building = w.buildings[index]
      w.players[building.owner].researchLevels[building.researchKind] =
        building.researchLevel
      w.buildings[index].clearResearch()

  if w.buildings[index].queueLength > 0:
    if w.buildings[index].trainTicks > 0:
      dec w.buildings[index].trainTicks
    if w.buildings[index].trainTicks <= 0:
      let
        kind = UnitKind(w.buildings[index].queue[0] - 1)
        spawn = w.freeTileAround(w.buildings[index].origin,
          w.buildings[index].footprint)
      if w.map.inGrid(spawn) and
          w.unitCount(w.buildings[index].owner) < UnitsPerPlayer:
        let
          owner = w.buildings[index].owner
          id = w.spawnUnit(owner, kind, spawn)
        inc w.players[owner].unitsTrained
        w.removeTrainingSlot(index, 0)
        if w.buildings[index].hasRally:
          w.followRally(w.unitIndex(id), w.buildings[index])

  let tower = w.buildings[index]
  if tower.kind != TowerBuilding or tower.towerUpgrade == NoTowerUpgrade:
    return
  let stats = towerUpgradeStats(tower.towerUpgrade)
  if w.buildings[index].cooldown > 0:
    dec w.buildings[index].cooldown
  if w.buildings[index].cooldown > 0 or
      (w.tick + tower.id) mod TowerStagger != 0:
    return
  ## Stagger scans while idle; all weapon cooldowns are whole stagger periods.
  let target = w.towerTarget(tower)
  if target != NoEntity:
    w.buildings[index].cooldown = stats.cooldownTicks
    let kind =
      if tower.towerUpgrade == GuardTowerUpgrade: TowerArrow else: CannonShell
    var shot = Projectile(kind: kind, owner: tower.owner, sourceId: tower.id,
      targetId: target, startTick: w.tick, launchTick: w.tick,
      origin: w.projectileTarget(tower.id), destination: w.projectileTarget(target),
      impactTile: w.entityTile(target))
    w.launchProjectile(shot)
    w.projectiles.add shot

## Tech and placement

proc techMet*(w: World, player: int32, requires: set[BuildingKind]): bool =
  ## Returns whether a player has a completed structure of every kind named.
  for required in requires:
    var found = false
    for structure in w.buildings:
      if structure.owner == player and structure.kind == required and
          structure.state == BuildingComplete:
        found = true
        break
    if not found:
      return false
  true

proc canUpgradeTower*(w: World, player, buildingId, upgradeValue: int32): bool =
  ## Allows one permanent weapon choice on an idle, completed, owned tower.
  if w == nil or player < 0 or player >= w.players.len or w.over or
      w.players[player].defeated or
      upgradeValue notin 1'i32 .. TowerUpgrade.high.ord.int32:
    return false
  let index = w.buildingIndex(buildingId)
  if index < 0: return false
  let building = w.buildings[index]
  if building.owner != player or building.hp <= 0 or
      building.state != BuildingComplete or building.kind != TowerBuilding or
      building.towerUpgrade != NoTowerUpgrade or
      building.towerUpgradeTarget != NoTowerUpgrade or
      building.towerUpgradeTicks > 0 or building.researchTicks > 0 or
      building.queueLength > 0:
    return false
  let stats = towerUpgradeStats(TowerUpgrade(upgradeValue))
  w.players[player].gold >= stats.gold and w.players[player].wood >= stats.wood and
    w.techMet(player, stats.requires)

proc applyUpgradeTower*(w: World, player, buildingId, upgradeValue: int32): bool =
  ## Pays once and starts work; cancellation follows the research no-refund rule.
  if not w.canUpgradeTower(player, buildingId, upgradeValue): return false
  let
    index = w.buildingIndex(buildingId)
    upgrade = TowerUpgrade(upgradeValue)
    stats = towerUpgradeStats(upgrade)
  w.players[player].gold -= stats.gold
  w.players[player].wood -= stats.wood
  w.buildings[index].towerUpgradeTarget = upgrade
  w.buildings[index].towerUpgradeTicks = stats.ticks
  w.buildings[index].towerUpgradeTotal = stats.ticks
  w.buildings[index].cooldown = 0
  true

proc researchLevel*(w: World, player: int32, kind: ResearchKind): int32 =
  if player >= 0 and player < w.players.len:
    result = w.players[player].researchLevels[kind]

proc researchInProgress*(w: World, player: int32, kind: ResearchKind): bool =
  for building in w.buildings:
    if building.owner == player and building.state == BuildingComplete and
        building.hp > 0 and building.researchTicks > 0 and
        building.researchKind == kind: return true

proc canResearch*(w: World, player, buildingId: int32,
    kind: ResearchKind): bool =
  if player < 0 or player >= w.players.len or w.over or
      w.players[player].defeated: return false
  let index = w.buildingIndex(buildingId)
  if index < 0: return false
  let building = w.buildings[index]
  if building.owner != player or building.hp <= 0 or
      building.state != BuildingComplete or
      building.kind != researchBuilding(kind) or building.researchTicks > 0 or
      building.queueLength > 0 or building.towerUpgradeTicks > 0: return false
  let level = w.researchLevel(player, kind)
  if level >= researchMaxLevel(kind) or w.researchInProgress(player, kind):
    return false
  let cost = researchStats(kind, level + 1)
  w.players[player].gold >= cost.gold and w.players[player].wood >= cost.wood and
    w.techMet(player, BuildingTable[building.kind].requires)

proc applyResearch*(w: World, player, buildingId, kindValue: int32): bool =
  if kindValue notin 0'i32 .. ResearchKind.high.ord.int32: return false
  let kind = ResearchKind(kindValue)
  if not w.canResearch(player, buildingId, kind): return false
  let index = w.buildingIndex(buildingId)
  let level = w.researchLevel(player, kind) + 1
  let cost = researchStats(kind, level)
  w.players[player].gold -= cost.gold
  w.players[player].wood -= cost.wood
  w.buildings[index].researchKind = kind
  w.buildings[index].researchLevel = level
  w.buildings[index].researchTicks = cost.ticks
  w.buildings[index].researchTotal = cost.ticks
  true

proc canFoundTownHall*(w: World, player: int32): bool =
  ## Allows active players to found additional halls or replace destroyed ones.
  if w == nil or player < 0 or player >= w.players.len or
      w.players[player].defeated:
    return false
  true

proc mineClearance(w: World, kind: BuildingKind, x, y: int32): bool =
  ## Keeps every new Hall tile outside each mine's circular exclusion zone.
  if kind != TownHallBuilding: return true
  if not w.map.inGrid(x, y): return false
  let size = BuildingTable[kind].footprint
  for mine in w.buildings:
    if mine.kind != GoldMineBuilding or mine.hp <= 0 or
        mine.state == BuildingDying:
      continue
    for dy in 0'i32 ..< size.depth:
      for dx in 0'i32 ..< size.width:
        if inMineExclusion(x + dx, y + dy, mine.origin, mine.footprint):
          return false
  true

proc canPlace*(w: World, kind: BuildingKind, x, y: int32): bool =
  ## Checks terrain, occupancy, and town hall clearance from gold mines.
  if not w.mineClearance(kind, x, y): return false
  let size = BuildingTable[kind].footprint
  for tileY in y ..< y + size.depth:
    for tileX in x ..< x + size.width:
      if not w.tileFree(tileX, tileY):
        return false
  true

proc canPlace*(w: World, player: int32, kind: BuildingKind, x, y: int32,
    builderId = NoEntity): bool =
  ## Preview and authoritative placement share this narrow occupancy exception.
  ## Omitting the builder retains strict placement; never ignore another unit.
  if kind == TownHallBuilding and not w.canFoundTownHall(player):
    return false
  if builderId == NoEntity: return w.canPlace(kind, x, y)
  if not w.mineClearance(kind, x, y): return false
  let index = w.unitIndex(builderId)
  if index < 0: return false
  let builder = w.units[index]
  if builder.owner != player or builder.kind != PeonUnit or builder.hp <= 0 or
      builder.state in {UnitDying, UnitInMine, UnitInHall}: return false
  let size = BuildingTable[kind].footprint
  for tileY in y ..< y + size.depth:
    for tileX in x ..< x + size.width:
      if not w.tileOpen(tileX, tileY): return false
      let occupant = w.occupancy[w.map.tileIndex(tileX, tileY)]
      if occupant != NoEntity and occupant != builderId: return false
  # Occupancy stores only one ID per tile; overlapping bodies must not hide a
  # second blocker behind the assigned builder's entry.
  for unit in w.units:
    if unit.id != builderId and unit.state notin {UnitDying, UnitInMine, UnitInHall} and
        covers(tile2(x, y), size, unit.tile.x.int32, unit.tile.y.int32):
      return false
  true

proc canBuild*(w: World, player: int32, kind: BuildingKind): bool =
  ## Returns whether a player could afford and is teched for a structure.
  if kind > BuildableHigh:
    return false
  if kind == TownHallBuilding and not w.canFoundTownHall(player):
    return false
  let stats = BuildingTable[kind]
  w.players[player].gold >= stats.gold and
    w.players[player].wood >= stats.wood and
    w.techMet(player, stats.requires)

proc canTrain*(w: World, buildingId: int32, kind: UnitKind): bool =
  ## Returns whether a structure could start training a unit right now.
  if isSummon(kind):
    return false
  let index = w.buildingIndex(buildingId)
  if index < 0:
    return false
  let structure = w.buildings[index]
  if structure.owner < 0 or structure.state != BuildingComplete or
      structure.researchTicks > 0 or structure.towerUpgradeTicks > 0:
    return false
  let stats = unitOf(structure.owner, kind)
  if stats.trainedAt != structure.kind:
    return false
  if structure.queueLength >= QueueSlots:
    return false
  let player = w.players[structure.owner]
  player.gold >= stats.gold and player.wood >= stats.wood and
    player.foodUsed + stats.food <= player.foodCap and
    w.techMet(structure.owner, stats.requires) and
    w.unitCount(structure.owner) < UnitsPerPlayer

## Orders
##
## Each of these is the single validator for one command kind. Recording
## lives on `Game` so a replay tape is not part of world state.

proc ownedUnit(w: World, player, unitId: int32): int32 =
  ## Returns the index of a unit the player may command, or -1.
  if player < 0 or player >= w.players.len or w.players[player].surrendered:
    return -1
  let index = w.unitIndex(unitId)
  if index < 0 or w.units[index].owner != player or
      w.units[index].state == UnitDying:
    return -1
  index

proc ownedBuilding(w: World, player, buildingId: int32): int32 =
  ## Returns the index of a structure the player may command, or -1.
  if player < 0 or player >= w.players.len or w.players[player].surrendered:
    return -1
  let index = w.buildingIndex(buildingId)
  if index < 0 or w.buildings[index].owner != player or
      w.buildings[index].state == BuildingDying:
    return -1
  index

proc canQueueBuild*(w: World, player, peonId, kindValue, x, y: int32): bool =
  ## Validates an unpaid building plan without reserving terrain or resources.
  if w == nil or player < 0 or player >= w.players.len:
    return false
  let index = w.ownedUnit(player, peonId)
  if index < 0 or w.units[index].kind != PeonUnit or w.units[index].hp <= 0 or
      w.units[index].orderQueue.len >= MaxUnitOrders or
      kindValue < 0 or kindValue > BuildableHigh.ord.int32:
    return false
  let
    kind = BuildingKind(kindValue)
    size = BuildingTable[kind].footprint
    builder = if w.units[index].isInsideBuilding: NoEntity else: peonId
  if not w.map.inGrid(x, y) or
      not w.map.inGrid(x + size.width - 1, y + size.depth - 1) or
      not w.techMet(player, BuildingTable[kind].requires) or
      not w.mineClearance(kind, x, y):
    return false
  var resumesSite = false
  for structure in w.buildings:
    if structure.owner == player and structure.kind == kind and
        structure.origin == tile2(x, y) and
        structure.state == BuildingUnderConstruction and
        (w.activeBuilderFor(structure) < 0 or structure.builderId == peonId):
      resumesSite = true
      break
  if not resumesSite and not w.canPlace(player, kind, x, y, builder):
    return false
  for unit in w.units:
    if unit.kind != PeonUnit or unit.hp <= 0 or unit.state == UnitDying or
        (unit.owner != player and not w.diplomacy.sharesVision(player, unit.owner)):
      continue
    for order in unit.orderQueue:
      if order.kind != ActionBuild or order.first < 0 or
          order.first > BuildableHigh.ord.int32 or
          not w.map.inGrid(order.second, order.third):
        continue
      let planned = BuildingTable[BuildingKind(order.first)].footprint
      if x < order.second + planned.width and order.second < x + size.width and
          y < order.third + planned.depth and order.third < y + size.depth:
        return false
  true

proc hasRouteToFollow(unit: Unit): bool =
  ## Allows an ordinary move to keep steering until its replacement is ready.
  unit.state == UnitMoving and unit.hasGoal and
    not unit.attackMoveFallingBack and not unit.workerFleeing and
    unit.rangedRetreatUntil == 0 and unit.pathIndex < unit.path.len.int32

proc applyMove*(w: World, player, unitId, x, y: int32,
    offset = FixedVec2Zero, append = false): bool =
  ## Walks a unit to a tile.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or not w.map.inGrid(x, y) or not w.terrainOpen(x, y) or
      not offset.validTileOffset:
    return false
  if append and (w.units[index].state != UnitIdle or
      w.units[index].orderQueue.len > 0):
    if w.units[index].orderQueue.len >= MaxUnitOrders: return false
    w.units[index].orderQueue.add UnitOrder(kind: ActionMove,
      first: x, second: y, offset: offset)
    return true
  if w.units[index].isInsideBuilding:
    return false
  let
    unit = w.units[index]
    goal = tile2(x, y)
  unit.orderQueue.setLen(0)
  if unit.state == UnitMoving and unit.hasGoal and unit.holdPosition and
      not unit.attackMove and not unit.workerFleeing and unit.goal == goal and
      unit.goalOffset == w.legalGoalOffset(unit, goal, offset):
    return true
  let keepPath = unit.hasRouteToFollow()
  unit.orderFailed = false
  unit.clearOrder(false, keepPath)
  unit.holdPosition = true
  unit.state = UnitMoving
  w.setGoal(index, goal, offset, keepPath = keepPath)
  true

proc applyAttackMove*(w: World, player, unitId, x, y: int32,
    offset = FixedVec2Zero, append = false): bool =
  ## Walks a unit to a tile, prioritizing military units and towers along the way.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or
      not w.map.inGrid(x, y) or not w.terrainOpen(x, y) or
      not offset.validTileOffset:
    return false
  if append and (w.units[index].state != UnitIdle or
      w.units[index].orderQueue.len > 0):
    if w.units[index].orderQueue.len >= MaxUnitOrders: return false
    w.units[index].orderQueue.add UnitOrder(kind: ActionAttackMove,
      first: x, second: y, offset: offset)
    return true
  if w.units[index].isInsideBuilding:
    return false
  let
    unit = w.units[index]
    dest = tile2(x, y)
  unit.orderQueue.setLen(0)
  if unit.attackMove and unit.attackMoveGoal == dest and
      unit.attackMoveOffset == offset:
    return true
  let keepPath = unit.hasRouteToFollow()
  unit.orderFailed = false
  unit.clearOrder(false, keepPath)
  unit.attackMove = true
  unit.attackMoveGoal = dest
  unit.attackMoveOffset = offset
  unit.state = UnitMoving
  w.setGoal(index, dest, offset, keepPath = keepPath)
  true

proc applyAttack*(w: World, player, unitId, targetId: int32,
    append = false): bool =
  ## Sends a unit after an enemy.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or
      (not append and w.units[index].isInsideBuilding):
    return false
  if not w.entityAlive(targetId):
    return false
  if not w.entityVisible(player, targetId):
    return false
  let owner =
    if targetId.isUnitId: w.unitOwner(targetId)
    else: w.buildingOwner(targetId)
  if not w.atWar(player, owner):
    return false
  if append and (w.units[index].state != UnitIdle or
      w.units[index].orderQueue.len > 0):
    if w.units[index].orderQueue.len >= MaxUnitOrders: return false
    w.units[index].orderQueue.add UnitOrder(kind: ActionAttack, first: targetId)
    return true
  w.units[index].orderQueue.setLen(0)
  w.units[index].orderFailed = false
  w.units[index].clearOrder(false)
  w.units[index].state = UnitChasing
  w.units[index].targetId = targetId
  if targetId.isUnitId:
    w.units[index].hasAttackLastSeen = true
    w.units[index].attackLastSeen = w.units[w.unitIndex(targetId)].body.pos
  true

proc applyAttackGround*(w: World, player, unitId, x, y: int32,
    append = false, offset = FixedVec2Zero): bool =
  ## Orders an owned catapult to bombard a point until stopped or superseded.
  if w == nil or player < 0 or player >= w.players.len or
      w.players[player].defeated or not w.map.inGrid(x, y) or
      not offset.validTileOffset:
    return false
  let index = w.ownedUnit(player, unitId)
  if index < 0 or w.units[index].kind != CatapultUnit or
      w.units[index].hp <= 0 or w.units[index].isInsideBuilding:
    return false
  let unit = w.units[index]
  if append and (unit.state != UnitIdle or unit.orderQueue.len > 0):
    if unit.orderQueue.len >= MaxUnitOrders: return false
    unit.orderQueue.add UnitOrder(kind: ActionAttackGround,
      first: x, second: y, offset: offset)
    return true
  unit.orderQueue.setLen(0)
  unit.orderFailed = false
  unit.clearOrder(false)
  unit.groundAttack = true
  unit.groundAttackPoint = tileCenter(tile2(x, y)) + offset
  unit.state = UnitChasing
  true

proc applyHoldFire*(w: World, player, unitId: int32, enabled: bool): bool =
  ## Sets a persistent automatic-fire policy without blocking explicit shots.
  if w == nil or player < 0 or player >= w.players.len or
      w.players[player].defeated:
    return false
  let index = w.ownedUnit(player, unitId)
  if index < 0 or w.units[index].hp <= 0 or
      w.units[index].isInsideBuilding:
    return false
  let unit = w.units[index]
  unit.holdFire = enabled
  if enabled:
    var kept = 0
    for shot in w.projectiles:
      if shot.sourceId == unitId and shot.kind == SiegeStone and
          shot.automatic and shot.impactTick == 0:
        unit.cooldown = 0
        unit.animation = IdleAnimation
        continue
      w.projectiles[kept] = shot
      inc kept
    w.projectiles.setLen(kept)
    if unit.autoAttacking or
        (unit.attackMove and unit.state in {UnitChasing, UnitAttacking}):
      unit.rangedRetreatUntil = 0
      w.finishCombat(index, false)
  true

proc applyHoldPosition*(w: World, player, unitId: int32, enabled: bool): bool =
  ## Toggles combat movement without discarding explicit travel or work orders.
  if w == nil or player < 0 or player >= w.players.len or
      w.players[player].defeated:
    return false
  let index = w.ownedUnit(player, unitId)
  if index < 0 or w.units[index].hp <= 0 or
      w.units[index].isInsideBuilding:
    return false
  let unit = w.units[index]
  unit.standGround = enabled
  if unit.state == UnitIdle:
    unit.holdPosition = false
  if enabled:
    if unit.workerFleeing or
        (unit.autoAttacking and unit.state == UnitMoving):
      unit.clearOrder(false)
    elif unit.attackMoveFallingBack:
      unit.stopCombatMovement()
      unit.attackMoveFallingBack = false
      w.finishCombat(index, false)
    elif unit.state in {UnitChasing, UnitAttacking}:
      unit.stopCombatMovement()
  true

proc applyHarvest*(w: World, player, unitId, target, isTree: int32,
    append = false): bool =
  ## Puts a peon on a gold mine or a tree.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or w.units[index].kind != PeonUnit or
      (not append and w.units[index].isInsideBuilding) or
      isTree notin 0'i32 .. 1'i32:
    return false
  ## Mine assignments deliver existing cargo first. Tree assignments discard
  ## carried gold when they start so the worker can switch directly to wood.
  let carrying = w.units[index].carryGold > 0 or w.units[index].carryWood > 0
  w.trace("harvest order to unit " & $unitId & " in state " &
    $w.units[index].state & " carrying " & $carrying & " target " & $target)

  ## Validate the resource completely before anything is written, so a
  ## refusal is genuinely a no-op and needs no replay entry.
  if isTree == 0:
    let mine = w.buildingIndex(target)
    if mine < 0 or w.buildings[mine].kind != GoldMineBuilding or
        w.buildings[mine].goldLeft <= 0:
      return false
  else:
    if target < 0 or target >= w.treeWood.len or w.treeWood[target] <= 0:
      return false

  if append and (w.units[index].state != UnitIdle or
      w.units[index].orderQueue.len > 0):
    if w.units[index].orderQueue.len >= MaxUnitOrders: return false
    w.units[index].orderQueue.add UnitOrder(kind: ActionHarvest,
      first: target, second: isTree)
    return true
  w.units[index].orderQueue.setLen(0)
  w.units[index].orderFailed = false
  if isTree == 0:
    if carrying:
      w.units[index].sourceId = target
      w.units[index].targetTile = NoTile
      w.units[index].harvestCenter = NoTile
      w.beginDropOff(index, w.units[index].carryWood > 0)
    else:
      w.units[index].clearOrder(false)
      w.beginMineTrip(index, target)
  else:
    let center = tile2(target mod w.map.side, target div w.map.side)
    w.units[index].carryGold = 0
    if w.units[index].carryWood >= WoodPerTrip:
      w.units[index].sourceId = NoEntity
      w.units[index].targetTile = center
      w.units[index].harvestCenter = center
      w.beginDropOff(index, true)
    else:
      w.units[index].clearOrder(false)
      w.units[index].harvestCenter = center
      w.beginTreeTrip(index, target)
  ## The unit may still fail to reach it, which shows up as `orderFailed`
  ## rather than as a refusal, because the command itself was accepted.
  true

proc applyDeposit*(w: World, player, unitId, depotId: int32,
    append = false): bool =
  ## Sends a loaded peon to a chosen depot without changing its resource job.
  if not w.canDeposit(player, unitId, depotId): return false
  let
    index = w.unitIndex(unitId)
    unit = w.units[index]
  if append and (unit.state != UnitIdle or unit.orderQueue.len > 0):
    if unit.orderQueue.len >= MaxUnitOrders: return false
    unit.orderQueue.add UnitOrder(kind: ActionDeposit, first: depotId)
    return true
  let
    source = unit.sourceId
    tree = unit.targetTile
    center = unit.harvestCenter
    wantWood = w.acceptsDeposit(unit, depotId, true)
  unit.orderQueue.setLen(0)
  unit.orderFailed = false
  unit.clearOrder(false)
  unit.sourceId = source
  unit.targetTile = tree
  unit.harvestCenter = center
  w.beginDropOff(index, wantWood, depotId)
  true

proc canRepair*(w: World, player, unitId, buildingId: int32): bool =
  ## Checks an immediate worker repair order without changing simulation state.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or w.units[index].isInsideBuilding:
    return false
  let target = w.repairTarget(w.units[index], buildingId)
  target >= 0 and w.buildings[target].hp < w.buildings[target].maxHp

proc applyRepair*(w: World, player, unitId, buildingId: int32,
    append = false): bool =
  ## Sends a worker to repair its completed building, retaining carried goods.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or
      (not append and w.units[index].isInsideBuilding):
    return false
  let
    unit = w.units[index]
    target = w.repairTarget(unit, buildingId)
  if target < 0 or w.buildings[target].hp >= w.buildings[target].maxHp:
    return false
  if append and (unit.state != UnitIdle or unit.orderQueue.len > 0):
    if unit.orderQueue.len >= MaxUnitOrders:
      return false
    unit.orderQueue.add UnitOrder(kind: ActionRepair, first: buildingId)
    return true
  unit.orderQueue.setLen(0)
  unit.orderFailed = false
  unit.clearOrder(false)
  if w.footprintGoal(index, w.buildings[target].origin,
      w.buildings[target].footprint):
    unit.state = UnitToRepair
    unit.targetId = buildingId
  true

proc isRaisableRemains*(corpse: Unit): bool =
  ## Organic remains that can become eligible for Raise Dead.
  corpse.state == UnitDying and corpse.deathTicks > 0 and
    corpse.kind != CatapultUnit and not corpse.kind.isSummon

proc corpseReadyToRaise*(w: World, corpse: Unit): bool =
  ## Requires mature remains with room for the skeleton to spawn.
  corpse.isRaisableRemains and
    corpse.deathTicks <= CorpseTicks - CorpseDelayTicks and
    w.tileFree(corpse.tile.x, corpse.tile.y)

proc inRaiseDeadRange*(caster, corpse: Unit): bool =
  let radius = spellStats(RaiseDeadSpell).rangeTiles
  tileDistanceSquared(caster.tile, corpse.tile) <= radius * radius

proc corpseForSpell(w: World, caster: Unit, corpse: Unit): bool =
  caster.inRaiseDeadRange(corpse) and w.corpseReadyToRaise(corpse)

proc canCast*(w: World, player, casterId, spellValue: int32,
    first = 0'i32, second = 0'i32): bool =
  ## Validates a spell and its target without consuming mana or corpses.
  if w == nil or player < 0 or player >= w.players.len or w.over or
      w.players[player].defeated or
      spellValue notin SpellKind.low.ord.int32 .. SpellKind.high.ord.int32:
    return false
  let index = w.ownedUnit(player, casterId)
  if index < 0:
    return false
  let
    caster = w.units[index]
    spell = SpellKind(spellValue)
    stats = spellStats(spell)
  if caster.hp <= 0 or caster.isInsideBuilding or
      caster.kind != spellCaster(spell) or
      caster.mana < spellMana(spell) or
      w.researchLevel(player, spellResearch(spell)) == 0:
    return false
  case spell
  of DarkVisionSpell:
    w.map.inGrid(first, second)
  of PoisonCloudSpell:
    w.map.inGrid(first, second) and
      tileDistance(caster.tile, tile2(first, second)) <= stats.rangeTiles and
      w.explored[player][w.map.tileIndex(first, second)] != 0
  of UnholyArmorSpell:
    if second != 0:
      return false
    let target = w.unitIndex(first)
    if target < 0:
      return false
    let patient = w.units[target]
    patient.hp > 0 and patient.state notin {UnitDying, UnitInMine, UnitInHall} and
      w.unitVisible(player, target) and
      tileDistance(caster.tile, patient.tile) <= stats.rangeTiles
  of RaiseDeadSpell:
    if first != 0 or second != 0 or w.unitCount(player) >= UnitsPerPlayer:
      return false
    for corpse in w.units:
      if w.corpseForSpell(caster, corpse):
        return true
    false
  of SpidersSpell, DaemonSpell:
    first == 0 and second == 0 and w.unitCount(player) < UnitsPerPlayer and
      w.freeTileAround(caster.tile, (1'i32, 1'i32)) != NoTile

proc applyCast*(w: World, player, casterId, spellValue: int32,
    first = 0'i32, second = 0'i32): bool =
  ## Applies an immediate researched spell, charging only successful effects.
  if not w.canCast(player, casterId, spellValue, first, second):
    return false
  let
    caster = w.units[w.unitIndex(casterId)]
    spell = SpellKind(spellValue)
    cost = spellMana(spell)
  case spell
  of DarkVisionSpell:
    w.spellEffects.add SpellEffect(kind: spell, owner: player,
      origin: tile2(first, second), expiresTick: w.tick + 1)
    caster.mana -= cost
    w.rebuildVision()
    result = true
  of PoisonCloudSpell:
    w.spellEffects.add SpellEffect(kind: spell, owner: player,
      origin: tile2(first, second),
      expiresTick: w.tick + PoisonCloudDurationTicks,
      nextTick: w.tick + PoisonCloudIntervalTicks)
    caster.mana -= cost
    result = true
  of UnholyArmorSpell:
    let target = w.units[w.unitIndex(first)]
    target.hp = if target.hp <= 30: 1'i32 else: target.hp div 2
    target.unholyArmorTicks = UnholyArmorTicks
    caster.mana -= cost
    result = true
  of RaiseDeadSpell:
    let count = w.units.len
    for i in 0 ..< count:
      if caster.mana < cost or w.unitCount(player) >= UnitsPerPlayer:
        break
      let corpse = w.units[i]
      if not w.corpseForSpell(caster, corpse):
        continue
      discard w.spawnUnit(player, SkeletonUnit, corpse.tile)
      corpse.deathTicks = 0
      caster.mana -= cost
      result = true
  of SpidersSpell, DaemonSpell:
    let kind = if spell == SpidersSpell: SpiderUnit else: SummonUnit
    for i in 0 ..< 4:
      if caster.mana < cost or w.unitCount(player) >= UnitsPerPlayer:
        break
      let at = w.freeTileAround(caster.tile, (1'i32, 1'i32))
      if at == NoTile:
        break
      discard w.spawnUnit(player, kind, at)
      caster.mana -= cost
      result = true
  if result:
    inc caster.castSerial
    caster.orderQueue.setLen(0)
    caster.clearOrder(false)
    caster.animation = AttackAnimation
    caster.animationTicks = 0

proc applyBuild*(w: World, player, peonId, kindValue, x, y: int32,
    append = false): bool

proc queuedBuildWaits(w: World, unit: Unit, order: UnitOrder): bool =
  ## Retains a valid front plan while resources or another unit delay its start.
  if unit.kind != PeonUnit or unit.hp <= 0 or order.first < 0 or
      order.first > BuildableHigh.ord.int32:
    return false
  let
    kind = BuildingKind(order.first)
    stats = BuildingTable[kind]
    x = order.second
    y = order.third
  if kind == TownHallBuilding and not w.canFoundTownHall(unit.owner):
    return false
  if not w.map.inGrid(x, y) or
      not w.map.inGrid(x + stats.footprint.width - 1,
        y + stats.footprint.depth - 1) or
      not w.techMet(unit.owner, stats.requires) or
      not w.mineClearance(kind, x, y):
    return false
  for structure in w.buildings:
    if structure.owner == unit.owner and structure.kind == kind and
        structure.origin == tile2(x, y) and
        structure.state == BuildingUnderConstruction and
        (w.activeBuilderFor(structure) < 0 or structure.builderId == unit.id):
      return false
  for row in y ..< y + stats.footprint.depth:
    for column in x ..< x + stats.footprint.width:
      if not w.tileOpen(column, row): return false
  not w.canPlace(unit.owner, kind, x, y, unit.id) or
    w.players[unit.owner].gold < stats.gold or
    w.players[unit.owner].wood < stats.wood

proc startNextOrder(w: World, index: int32) =
  ## Revalidates orders, waiting for build resources and skipping stale plans.
  let unit = w.units[index]
  while unit.state == UnitIdle and unit.orderQueue.len > 0:
    let order = unit.orderQueue[0]
    if order.kind == ActionBuild and w.queuedBuildWaits(unit, order):
      return
    var remaining = unit.orderQueue
    remaining.delete(0)
    unit.orderQueue = @[]
    case order.kind
    of ActionMove:
      if w.tileOpen(order.first, order.second):
        discard w.applyMove(unit.owner, unit.id, order.first, order.second,
          order.offset)
    of ActionAttackMove:
      if w.tileOpen(order.first, order.second):
        discard w.applyAttackMove(unit.owner, unit.id, order.first, order.second,
          order.offset)
    of ActionAttack:
      discard w.applyAttack(unit.owner, unit.id, order.first)
    of ActionAttackGround:
      discard w.applyAttackGround(unit.owner, unit.id, order.first, order.second,
        offset = order.offset)
    of ActionHarvest:
      discard w.applyHarvest(unit.owner, unit.id, order.first, order.second)
    of ActionDeposit:
      discard w.applyDeposit(unit.owner, unit.id, order.first)
    of ActionRepair:
      discard w.applyRepair(unit.owner, unit.id, order.first)
    of ActionBuild:
      discard w.applyBuild(unit.owner, unit.id, order.first,
        order.second, order.third)
    else: discard
    unit.orderQueue = remaining

proc applyBuild*(w: World, player, peonId, kindValue, x, y: int32,
    append: bool): bool =
  ## Appends an unpaid plan or places a site and sends a peon to raise it.
  if append:
    if not w.canQueueBuild(player, peonId, kindValue, x, y): return false
    w.units[w.unitIndex(peonId)].orderQueue.add UnitOrder(kind: ActionBuild,
      first: kindValue, second: x, third: y)
    return true
  let index = w.ownedUnit(player, peonId)
  if index < 0 or w.units[index].kind != PeonUnit or w.units[index].hp <= 0 or
      w.units[index].isInsideBuilding:
    return false
  if kindValue < 0 or kindValue > int32(BuildableHigh.ord):
    return false
  let
    kind = BuildingKind(kindValue)
    stats = BuildingTable[kind]
    origin = tile2(x, y)
  if not w.map.inGrid(x, y) or not w.map.inGrid(x + stats.footprint.width - 1,
      y + stats.footprint.depth - 1):
    return false
  if not w.techMet(player, stats.requires) or
      not w.mineClearance(kind, x, y):
    return false

  ## An existing site of the same kind and place is adopted rather than paid
  ## for twice, which is how a replacement builder resumes stalled work.
  var siteId = NoEntity
  for structure in w.buildings:
    if structure.owner == player and structure.kind == kind and
        structure.origin == origin and
        structure.state == BuildingUnderConstruction and
        (w.activeBuilderFor(structure) < 0 or structure.builderId == peonId):
      siteId = structure.id
      break

  if siteId == NoEntity:
    if not w.canPlace(player, kind, x, y, peonId):
      return false
    if w.players[player].gold < stats.gold or
        w.players[player].wood < stats.wood:
      return false
    w.players[player].gold -= stats.gold
    w.players[player].wood -= stats.wood
    siteId = w.nextBuildingId
    inc w.nextBuildingId
    w.registerBuilding Building(
      id: siteId,
      owner: player,
      kind: kind,
      origin: origin,
      footprint: stats.footprint,
      hp: 1,
      maxHp: stats.hp,
      state: BuildingUnderConstruction,
      buildTicks: stats.buildTicks,
      buildTotal: stats.buildTicks,
      builderId: NoEntity,
      rally: NoTile
    )

  if kind == TownHallBuilding: w.refreshHallDeadline(player)
  let site = w.buildingIndex(siteId)
  w.units[index].orderQueue.setLen(0)
  w.units[index].orderFailed = false
  w.units[index].clearOrder(false)
  if covers(origin, stats.footprint, w.units[index].tile.x.int32,
      w.units[index].tile.y.int32):
    w.units[index].state = UnitBuilding
    w.units[index].targetId = siteId
    w.units[index].constructionSiteId = siteId
    w.buildings[site].builderId = peonId
  elif w.footprintGoal(
    index,
    w.buildings[site].origin,
    w.buildings[site].footprint
  ):
    w.units[index].state = UnitToBuild
    w.units[index].targetId = siteId
    w.buildings[site].builderId = peonId
  else:
    ## Nothing can reach the site. It stays as a paused shell, so the
    ## resources are recoverable with a cancel and another peon can adopt it.
    w.units[index].orderFailed = true
  true

proc applyTrain*(w: World, player, buildingId, kindValue: int32): bool =
  ## Queues one unit at a structure.
  let index = w.ownedBuilding(player, buildingId)
  if index < 0 or kindValue < 0 or kindValue > int32(UnitKind.high.ord):
    return false
  let kind = UnitKind(kindValue)
  if not w.canTrain(buildingId, kind):
    return false
  let stats = unitOf(player, kind)
  w.players[player].gold -= stats.gold
  w.players[player].wood -= stats.wood
  w.players[player].foodUsed += stats.food
  if w.buildings[index].queueLength == 0:
    w.buildings[index].trainTicks = if w.instantTraining: 0'i32 else: stats.trainTicks
  let slot = w.buildings[index].queueLength
  inc w.lastTrainingTicket
  w.buildings[index].queue[slot] = uint8(kindValue + 1)
  w.buildings[index].queueTickets[slot] = w.lastTrainingTicket
  inc w.buildings[index].queueLength
  true

proc applySetRally*(w: World, player, buildingId, x, y: int32): bool =
  ## Assigns newly trained units a destination or a peon's harvesting area.
  let index = w.ownedBuilding(player, buildingId)
  if index < 0 or not w.map.inGrid(x, y) or not w.terrainOpen(x, y):
    return false
  w.buildings[index].rally = tile2(x, y)
  w.buildings[index].hasRally = true
  w.buildings[index].rallyKind = RallyMove
  let tileIndex = w.map.tileIndex(x, y)
  if w.treeWood[tileIndex] > 0:
    w.buildings[index].rallyKind = RallyWood
  else:
    let mine = w.buildingIndex(w.blocker[tileIndex])
    if mine >= 0 and w.buildings[mine].kind == GoldMineBuilding and
        w.buildings[mine].state == BuildingComplete and
        w.buildings[mine].hp > 0 and w.buildings[mine].goldLeft > 0:
      w.buildings[index].rallyKind = RallyGold
  true

proc applyClearRally*(w: World, player, buildingId: int32): bool =
  ## Clears the assignment for future spawns.
  let index = w.ownedBuilding(player, buildingId)
  if index < 0 or not w.buildings[index].hasRally:
    return false
  w.buildings[index].hasRally = false
  w.buildings[index].rally = NoTile
  w.buildings[index].rallyKind = RallyMove
  true

proc cancelTrainingSlot(w: World, player, index, slot: int32) =
  let stats = unitOf(player, UnitKind(w.buildings[index].queue[slot] - 1))
  w.players[player].gold += stats.gold
  w.players[player].wood += stats.wood
  w.players[player].foodUsed -= stats.food
  w.removeTrainingSlot(index, slot)

proc applyCancelTraining*(w: World, player, buildingId, ticket: int32): bool =
  ## Cancels only the entry that was clicked, even if it has moved up the queue.
  let index = w.ownedBuilding(player, buildingId)
  if index < 0 or ticket <= 0:
    return false
  for slot in 0 ..< w.buildings[index].queueLength:
    if w.buildings[index].queueTickets[slot] == ticket:
      w.cancelTrainingSlot(player, index, slot)
      return true

proc applyCancel*(w: World, player, entityId: int32): bool =
  ## Stops a unit or building job; only queued units and build sites refund.
  if entityId.isUnitId:
    let index = w.ownedUnit(player, entityId)
    if index < 0 or w.units[index].isInsideBuilding:
      return false
    w.units[index].orderQueue.setLen(0)
    w.units[index].orderFailed = false
    w.units[index].clearOrder(false)
    return true

  let index = w.ownedBuilding(player, entityId)
  if index < 0:
    return false
  if w.buildings[index].state == BuildingUnderConstruction:
    # Sites pay the fixed content cost once on creation; adopting one never
    # pays again. Cancellation returns that full cost regardless of progress.
    let stats = BuildingTable[w.buildings[index].kind]
    w.players[player].gold += stats.gold
    w.players[player].wood += stats.wood
    let builderIndex = w.activeBuilderFor(w.buildings[index])
    if builderIndex >= 0 and w.units[builderIndex].targetId == w.buildings[index].id:
      w.units[builderIndex].clearOrder(true)
    w.releaseFootprint(w.buildings[index].origin, w.buildings[index].footprint)
    w.buildings[index].state = BuildingDying
    w.buildings[index].deathTicks = 0
    w.buildings[index].builderId = NoEntity
    # The footprint is now open: retire all interior associations immediately,
    # without cancelling a former builder's replacement order or FIFO.
    for unit in w.units:
      if unit.constructionSiteId == entityId:
        unit.constructionSiteId = NoEntity
    if w.buildings[index].kind == TownHallBuilding:
      w.refreshHallDeadline(player)
    return true

  if w.buildings[index].towerUpgradeTicks > 0:
    w.buildings[index].clearTowerUpgrade()
    return true

  if w.buildings[index].researchTicks > 0:
    w.buildings[index].clearResearch()
    return true

  if w.buildings[index].queueLength <= 0:
    return false
  w.cancelTrainingSlot(player, index, w.buildings[index].queueLength - 1)
  true

proc applyDiplomacy*(
  w: World, player, other: int32, command: DiplomacyCommand, offerId = 0'i32
): bool =
  ## Applies diplomacy only for living players and refreshes shared vision.
  if player < 0 or player >= w.players.len or other < 0 or
    other >= w.players.len or w.players[player].defeated or
    w.players[other].defeated:
      return false
  let shared = w.diplomacy.sharesVision(player, other)
  result = w.diplomacy.apply(player, other, w.tick, command, offerId)
  if result and shared != w.diplomacy.sharesVision(player, other):
    w.rebuildVision()

proc applySurrender*(w: World, player: int32): bool =
  ## Eliminates one player and its forces; victory resolves after all commands.
  if w == nil or w.over or player < 0 or player >= w.players.len or
      w.players[player].defeated:
    return false
  w.players[player].surrendered = true
  w.players[player].defeated = true
  w.players[player].hallLossDeadline = 0
  w.diplomacy.eliminate(player)
  for index, unit in w.units:
    if unit.owner == player and unit.state != UnitDying:
      unit.hp = 0
      w.killUnit(index.int32)
  for index in 0 ..< w.buildings.len:
    if w.buildings[index].owner == player and
        w.buildings[index].state != BuildingDying:
      w.buildings[index].hp = 0
      w.razeBuilding(index.int32)
  for index in countdown(w.projectiles.high, 0):
    if w.projectiles[index].owner == player:
      w.projectiles.delete(index)
  for index in countdown(w.spellEffects.high, 0):
    if w.spellEffects[index].owner == player:
      w.spellEffects.delete(index)
  w.rebuildVision()
  true

proc applyReplayAction*(w: World, action: ReplayAction): bool {.discardable.} =
  ## Re-executes one recorded command through the same validators.
  let player = int32(action.playerId)
  if player < 0 or player >= w.players.len:
    return false
  case action.kind
  of ActionChat, ActionPing:
    false
  of ActionSurrender:
    if action.entityId != NoEntity or action.first != 0 or
        action.second != 0 or action.third != 0 or action.append or
        action.offset != FixedVec2Zero:
      return false
    w.applySurrender(player)
  of ActionCast:
    if action.append or action.offset != FixedVec2Zero:
      return false
    w.applyCast(player, action.entityId, action.first,
      action.second, action.third)
  of ActionResearch:
    if action.append or action.offset != FixedVec2Zero or
        action.second != 0 or action.third != 0: return false
    w.applyResearch(player, action.entityId, action.first)
  of ActionUpgradeTower:
    if action.append or action.offset != FixedVec2Zero or
        action.second != 0 or action.third != 0: return false
    w.applyUpgradeTower(player, action.entityId, action.first)
  of ActionDiplomacy:
    if action.second notin 0'i32 .. int32(DiplomacyCommand.high.ord):
      return false
    w.applyDiplomacy(
      player, action.first, DiplomacyCommand(action.second), action.third
    )
  of ActionMove:
    w.applyMove(player, action.entityId, action.first, action.second, action.offset, action.append)
  of ActionAttackMove:
    w.applyAttackMove(
      player, action.entityId, action.first, action.second, action.offset, action.append
    )
  of ActionAttack:
    w.applyAttack(player, action.entityId, action.first, action.append)
  of ActionAttackGround:
    if action.third != 0: return false
    w.applyAttackGround(player, action.entityId, action.first, action.second,
      append = action.append, offset = action.offset)
  of ActionHoldFire:
    if action.first notin 0'i32 .. 1'i32 or action.second != 0 or
        action.third != 0 or action.append or action.offset != FixedVec2Zero:
      return false
    w.applyHoldFire(player, action.entityId, action.first == 1)
  of ActionHoldPosition:
    if action.first notin 0'i32 .. 1'i32 or action.second != 0 or
        action.third != 0 or action.append or action.offset != FixedVec2Zero:
      return false
    w.applyHoldPosition(player, action.entityId, action.first == 1)
  of ActionHarvest:
    w.applyHarvest(player, action.entityId, action.first,
      action.second, action.append)
  of ActionDeposit:
    if action.offset != FixedVec2Zero or action.second != 0 or
        action.third != 0:
      return false
    w.applyDeposit(player, action.entityId, action.first, action.append)
  of ActionRepair:
    if action.offset != FixedVec2Zero or action.second != 0 or
        action.third != 0:
      return false
    w.applyRepair(player, action.entityId, action.first, action.append)
  of ActionBuild:
    w.applyBuild(player, action.entityId, action.first,
      action.second, action.third, action.append)
  of ActionTrain:
    w.applyTrain(player, action.entityId, action.first)
  of ActionSetRally:
    w.applySetRally(player, action.entityId, action.first,
      action.second)
  of ActionClearRally:
    w.applyClearRally(player, action.entityId)
  of ActionCancel:
    w.applyCancel(player, action.entityId)
  of ActionCancelTraining:
    if action.append or action.second != 0 or action.third != 0 or
        action.offset != FixedVec2Zero:
      return false
    w.applyCancelTraining(player, action.entityId, action.first)
  else:
    raise newException(ReplayError, "replay action kind is invalid")

proc record(game: Game, kind: uint8, player, entityId: int32,
    first = 0'i32, second = 0'i32, third = 0'i32,
    offset = FixedVec2Zero, append = false) =
  ## Writes one accepted command. Skips when the tape is already past this tick.
  if game.recorder == nil or game.recorder.data.hashes.len >= game.world.tick:
    return
  game.recorder.recordAction(uint32(game.world.tick), player, kind, entityId,
    first, second, third, offset, append)

proc queueNetworkAction(game: Game, kind: uint8, player, entityId: int32,
    first = 0'i32, second = 0'i32, third = 0'i32,
    offset = FixedVec2Zero, append = false): bool =
  ## Queue acceptance is not gameplay success; only relay ticks change state.
  if player < 0 or player >= game.world.players.len or
    not offset.validTileOffset:
      return false
  if kind notin {ActionDiplomacy, ActionSurrender}:
    if entityId.isUnitId:
      let index = game.world.unitIndex(entityId)
      if index < 0 or game.world.units[index].owner != player: return false
    elif game.world.buildingOwner(entityId) != player:
      return false
  var action = ReplayAction(kind: kind, playerId: player,
    entityId: entityId, first: first, second: second, third: third, offset: offset,
    append: append,
    tick: uint32((game.world.tick div DecisionTicks + 1) * DecisionTicks))
  if game.recorder == nil: return false
  try:
    action.validateAction(game.recorder.data.header.setup)
  except ReplayError:
    return false
  if game.submissions.len >= 4096: return false
  game.submissions.add action
  true

proc applySurrender*(game: Game, player: int32): bool =
  ## Records or submits a concession through the authoritative command path.
  if game.world.over or player < 0 or player >= game.world.players.len or
      game.world.players[player].defeated:
    return false
  if game.networked:
    return game.queueNetworkAction(ActionSurrender, player, NoEntity)
  result = game.world.applySurrender(player)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionSurrender, player, NoEntity)

proc applyDiplomacy*(
  game: Game, player, other: int32, command: DiplomacyCommand,
  offerId = 0'i32
): bool =
  ## Records an accepted diplomacy command through the normal action tape.
  if game.networked:
    return game.queueNetworkAction(ActionDiplomacy, player, NoEntity, other,
      int32(command.ord), offerId)
  result = game.world.applyDiplomacy(player, other, command, offerId)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionDiplomacy, player, NoEntity, other, command.ord.int32,
      offerId)

proc applyMove*(
    game: Game, player, unitId, x, y: int32, offset = FixedVec2Zero,
    append = false
): bool =
  ## Walks a unit to a tile and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionMove, player, unitId, x, y, offset = offset, append = append)
  result = game.world.applyMove(player, unitId, x, y, offset, append)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionMove, player, unitId, x, y, offset = offset, append = append)

proc applyAttackMove*(
    game: Game, player, unitId, x, y: int32, offset = FixedVec2Zero,
    append = false
): bool =
  ## Attack-moves a unit and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionAttackMove, player, unitId, x, y, offset = offset, append = append)
  result = game.world.applyAttackMove(player, unitId, x, y, offset, append)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionAttackMove, player, unitId, x, y, offset = offset, append = append)

proc applyAttack*(
    game: Game, player, unitId, targetId: int32, append = false
): bool =
  ## Sends a unit after an enemy and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionAttack, player, unitId, targetId, append = append)
  result = game.world.applyAttack(player, unitId, targetId, append)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionAttack, player, unitId, targetId, append = append)

proc applyAttackGround*(game: Game, player, unitId, x, y: int32,
    append = false, offset = FixedVec2Zero): bool =
  ## Submits or records explicit catapult ground bombardment.
  if game.networked:
    return game.queueNetworkAction(ActionAttackGround, player, unitId, x, y,
      offset = offset, append = append)
  result = game.world.applyAttackGround(player, unitId, x, y,
    append = append, offset = offset)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionAttackGround, player, unitId, x, y,
      offset = offset, append = append)

proc applyHoldFire*(game: Game, player, unitId: int32, enabled: bool): bool =
  ## Submits or records a unit's persistent automatic-fire policy.
  if game.networked:
    return game.queueNetworkAction(ActionHoldFire, player, unitId, int32(enabled))
  result = game.world.applyHoldFire(player, unitId, enabled)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionHoldFire, player, unitId, int32(enabled))

proc applyHoldPosition*(game: Game, player, unitId: int32, enabled: bool): bool =
  ## Submits or records a unit's persistent combat movement policy.
  if game.networked:
    return game.queueNetworkAction(ActionHoldPosition, player, unitId,
      int32(enabled))
  result = game.world.applyHoldPosition(player, unitId, enabled)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionHoldPosition, player, unitId, int32(enabled))

proc applyHarvest*(
    game: Game, player, unitId, target, isTree: int32, append = false
): bool =
  ## Puts a peon on a gold mine or a tree and records the command.
  if game.networked:
    return game.queueNetworkAction(ActionHarvest, player, unitId, target, isTree, append = append)
  result = game.world.applyHarvest(player, unitId, target, isTree, append)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionHarvest, player, unitId, target, isTree, append = append)

proc applyDeposit*(
    game: Game, player, unitId, depotId: int32, append = false
): bool =
  ## Records or submits a return-cargo order through the authoritative path.
  if game.networked:
    return game.queueNetworkAction(ActionDeposit, player, unitId, depotId,
      append = append)
  result = game.world.applyDeposit(player, unitId, depotId, append)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionDeposit, player, unitId, depotId, append = append)

proc applyRepair*(
    game: Game, player, unitId, buildingId: int32, append = false
): bool =
  ## Records or submits repair through the authoritative command path.
  if game.networked:
    return game.queueNetworkAction(ActionRepair, player, unitId, buildingId,
      append = append)
  result = game.world.applyRepair(player, unitId, buildingId, append)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionRepair, player, unitId, buildingId, append = append)

proc applyCast*(game: Game, player, casterId, spellValue: int32,
    first = 0'i32, second = 0'i32): bool =
  ## Records or submits one spell through the shared authoritative validator.
  if game.networked:
    return game.queueNetworkAction(ActionCast, player, casterId, spellValue,
      first, second)
  result = game.world.applyCast(player, casterId, spellValue, first, second)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionCast, player, casterId, spellValue, first, second)

proc applyBuild*(
    game: Game, player, peonId, kindValue, x, y: int32, append = false
): bool =
  ## Starts a building and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionBuild, player, peonId, kindValue, x, y,
      append = append)
  result = game.world.applyBuild(player, peonId, kindValue, x, y, append)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionBuild, player, peonId, kindValue, x, y, append = append)

proc applyTrain*(
    game: Game, player, buildingId, kindValue: int32
): bool =
  ## Queues one unit and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionTrain, player, buildingId, kindValue)
  result = game.world.applyTrain(player, buildingId, kindValue)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionTrain, player, buildingId, kindValue)

proc applyResearch*(game: Game, player, buildingId, kindValue: int32): bool =
  ## Record only accepted local actions; online commands wait for relay ticks.
  if game.networked:
    return game.queueNetworkAction(ActionResearch, player, buildingId, kindValue)
  result = game.world.applyResearch(player, buildingId, kindValue)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionResearch, player, buildingId, kindValue)

proc applyUpgradeTower*(game: Game, player, buildingId, upgradeValue: int32): bool =
  ## Records accepted upgrades locally; online upgrades wait for relay ticks.
  if game.networked:
    return game.queueNetworkAction(ActionUpgradeTower, player, buildingId,
      upgradeValue)
  result = game.world.applyUpgradeTower(player, buildingId, upgradeValue)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionUpgradeTower, player, buildingId, upgradeValue)

proc applySetRally*(
    game: Game, player, buildingId, x, y: int32
): bool =
  ## Sets a rally point and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionSetRally, player, buildingId, x, y)
  result = game.world.applySetRally(player, buildingId, x, y)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionSetRally, player, buildingId, x, y)

proc applyClearRally*(game: Game, player, buildingId: int32): bool =
  ## Routes the clear through the same ordered stream as setting a rally.
  if game.networked:
    return game.queueNetworkAction(ActionClearRally, player, buildingId)
  result = game.world.applyClearRally(player, buildingId)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionClearRally, player, buildingId)

proc applyCancel*(
    game: Game, player, entityId: int32
): bool =
  ## Cancels an order and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionCancel, player, entityId)
  result = game.world.applyCancel(player, entityId)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionCancel, player, entityId)

proc applyCancelTraining*(game: Game, player, buildingId, ticket: int32): bool =
  if game.networked:
    return game.queueNetworkAction(ActionCancelTraining, player, buildingId, ticket)
  result = game.world.applyCancelTraining(player, buildingId, ticket)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionCancelTraining, player, buildingId, ticket)

## Canonical state hash
##
## Everything that can influence a later tick is mixed in, in exactly this
## order. Anything derivable is left out and named in the `World` comments,
## so adding a field and forgetting it here is a one-file review.

proc mixTile(hash: var uint32, tile: Tile2) {.inline.} =
  ## Mixes one tile by its two integer axes.
  hash.addHashy(tile.x)
  hash.addHashy(tile.y)

proc hashWorld(w: World): uint64 =
  ## Hashes all authoritative state that can affect later simulation ticks.
  var hash = HashySeed
  hash.addHashy(w.map.hash)
  hash.addHashy(int32(w.players.len))
  hash.addHashy(w.maximumTicks)
  if w.instantTraining:
    hash.addHashy(w.instantTraining)
  hash.addHashy(w.tick)
  hash.addHashy(w.rng)
  hash.addHashy(w.over)
  hash.addHashy(w.winner)
  hash.addHashy(w.diplomacy)
  hash.addHashy(w.nextUnitId)
  hash.addHashy(w.nextBuildingId)
  hash.addHashy(w.lastTrainingTicket)
  hash.addHashy(w.rangedReveals.len)
  for reveal in w.rangedReveals:
    hash.addHashy(reveal.sourceId)
    hash.addHashy(reveal.recipient)
    hash.addHashy(reveal.expiresTick)
    hash.mixTile(reveal.origin)
    hash.addHashy(reveal.footprint.width)
    hash.addHashy(reveal.footprint.depth)
  hash.addHashy(w.projectiles.len)
  for shot in w.projectiles:
    hash.addHashy(shot.kind.ord.int32)
    hash.addHashy(shot.sourceId)
    hash.addHashy(shot.targetId)
    hash.addHashy(shot.owner)
    hash.addHashy(shot.startTick)
    hash.addHashy(shot.launchTick)
    hash.addHashy(shot.impactTick)
    hash.addHashy(int32(shot.origin.x))
    hash.addHashy(int32(shot.origin.y))
    hash.addHashy(int32(shot.destination.x))
    hash.addHashy(int32(shot.destination.y))
    hash.addHashy(int32(shot.facing))
    hash.mixTile(shot.impactTile)
    hash.addHashy(shot.basic)
    hash.addHashy(shot.piercing)
    hash.addHashy(shot.splash)
    hash.addHashy(shot.missed)
    hash.addHashy(shot.automatic)
  hash.addHashy(w.spellEffects.len)
  for effect in w.spellEffects:
    hash.addHashy(effect.kind.ord.int32)
    hash.addHashy(effect.owner)
    hash.addHashy(effect.expiresTick)
    hash.addHashy(effect.nextTick)
    hash.mixTile(effect.origin)
  for player in 0 ..< w.players.len:
    let side = w.players[player]
    for level in side.researchLevels:
      hash.addHashy(level)
    hash.addHashy(side.gold)
    hash.addHashy(side.wood)
    hash.addHashy(side.foodUsed)
    hash.addHashy(side.foodCap)
    hash.addHashy(side.goldGathered)
    hash.addHashy(side.woodGathered)
    hash.addHashy(side.unitsTrained)
    hash.addHashy(side.unitsLost)
    hash.addHashy(side.buildingsBuilt)
    hash.addHashy(side.buildingsLost)
    hash.addHashy(side.defeated)
    hash.addHashy(side.surrendered)
    hash.addHashy(side.hallLossDeadline)
    hash.addHashy(w.exploredCount[player])
  hash.addHashy(w.buildings.len)
  for structure in w.buildings:
    hash.addHashy(structure.id)
    hash.addHashy(structure.owner)
    hash.addHashy(int32(structure.kind.ord))
    hash.mixTile(structure.origin)
    hash.addHashy(structure.footprint.width)
    hash.addHashy(structure.footprint.depth)
    hash.addHashy(structure.hp)
    hash.addHashy(structure.maxHp)
    hash.addHashy(int32(structure.state.ord))
    hash.addHashy(structure.buildTicks)
    hash.addHashy(structure.buildTotal)
    hash.addHashy(structure.builderId)
    for slot in structure.queue:
      hash.addHashy(slot)
    hash.addHashy(structure.queueLength)
    for slot in 0 ..< structure.queueLength:
      hash.addHashy(structure.queueTickets[slot])
    hash.addHashy(structure.trainTicks)
    hash.addHashy(structure.researchKind.ord.int32)
    hash.addHashy(structure.researchLevel)
    hash.addHashy(structure.researchTicks)
    hash.addHashy(structure.researchTotal)
    hash.addHashy(structure.towerUpgrade.ord.int32)
    hash.addHashy(structure.towerUpgradeTarget.ord.int32)
    hash.addHashy(structure.towerUpgradeTicks)
    hash.addHashy(structure.towerUpgradeTotal)
    hash.mixTile(structure.rally)
    hash.addHashy(structure.hasRally)
    hash.addHashy(structure.rallyKind.ord.int32)
    hash.addHashy(structure.cooldown)
    hash.addHashy(structure.goldLeft)
    hash.addHashy(structure.minersInside)
    hash.addHashy(structure.deathTicks)
  hash.addHashy(w.units.len)
  for unit in w.units:
    hash.addHashy(unit.id)
    hash.addHashy(unit.owner)
    hash.addHashy(int32(unit.kind.ord))
    hash.mixTile(unit.tile)
    hash.mixTile(unit.fromTile)
    hash.addHashy(unit.stepTicks)
    hash.addHashy(unit.stepTotal)
    hash.addHashy(unit.facingX)
    hash.addHashy(unit.facingY)
    hash.addHashy(unit.hp)
    hash.addHashy(int32(unit.state.ord))
    hash.addHashy(unit.stateTicks)
    hash.addHashy(unit.cooldown)
    hash.addHashy(unit.mana)
    hash.addHashy(unit.manaRegenTicks)
    hash.addHashy(unit.castSerial)
    hash.addHashy(unit.unholyArmorTicks)
    hash.addHashy(unit.targetId)
    hash.addHashy(int32(unit.attackLastSeen.x))
    hash.addHashy(int32(unit.attackLastSeen.y))
    hash.addHashy(unit.hasAttackLastSeen)
    hash.addHashy(unit.pursuingLastSeen)
    hash.addHashy(unit.constructionSiteId)
    hash.addHashy(unit.sourceId)
    hash.mixTile(unit.targetTile)
    hash.mixTile(unit.harvestCenter)
    hash.addHashy(int32(unit.body.pos.x))
    hash.addHashy(int32(unit.body.pos.y))
    hash.addHashy(int32(unit.body.facing))
    hash.mixTile(unit.goal)
    hash.addHashy(int32(unit.goalOffset.x))
    hash.addHashy(int32(unit.goalOffset.y))
    hash.addHashy(unit.hasGoal)
    hash.addHashy(unit.holdPosition)
    hash.addHashy(unit.standGround)
    hash.addHashy(unit.holdFire)
    hash.addHashy(unit.groundAttack)
    hash.addHashy(int32(unit.groundAttackPoint.x))
    hash.addHashy(int32(unit.groundAttackPoint.y))
    hash.addHashy(unit.attackMove)
    hash.mixTile(unit.attackMoveGoal)
    hash.addHashy(int32(unit.attackMoveOffset.x))
    hash.addHashy(int32(unit.attackMoveOffset.y))
    hash.addHashy(unit.attackMoveFallingBack)
    hash.addHashy(unit.rangedRetreatUntil)
    hash.addHashy(unit.rangedRetreatReadyTick)
    hash.addHashy(unit.workerFleeing)
    hash.addHashy(unit.autoAttacking)
    hash.addHashy(int32(unit.autoAttackOrigin.x))
    hash.addHashy(int32(unit.autoAttackOrigin.y))
    hash.addHashy(unit.orderQueue.len)
    for order in unit.orderQueue:
      hash.addHashy(order.kind)
      hash.addHashy(order.first)
      hash.addHashy(order.second)
      hash.addHashy(order.third)
      hash.addHashy(int32(order.offset.x))
      hash.addHashy(int32(order.offset.y))
    hash.addHashy(unit.path.len)
    hash.addHashy(unit.pathIndex)
    for step in unit.path:
      hash.mixTile(step)
    hash.mixTile(unit.pathGoal)
    hash.addHashy(int32(unit.pathOffset.x))
    hash.addHashy(int32(unit.pathOffset.y))
    hash.addHashy(unit.pathEndsAtOffset)
    hash.mixTile(unit.blockedEndpoint)
    hash.addHashy(unit.blockedEndpointValid)
    hash.addHashy(unit.blockedEndpointRevision)
    hash.addHashy(unit.blockedTicks)
    hash.addHashy(unit.repathCooldown)
    hash.addHashy(unit.carryGold)
    hash.addHashy(unit.carryWood)
    hash.addHashy(unit.orderFailed)
    hash.addHashy(int32(unit.animation.ord))
    hash.addHashy(unit.animationTicks)
    hash.addHashy(unit.deathTicks)
  hash.addHashy(w.terrainEdits.len)
  hash.addHashy(w.treeStockHash)
  hash.addHashy(w.pathTerrainRevision)
  for edit in w.terrainEdits:
    hash.addHashy(edit.tick)
    hash.addHashy(edit.index)
  hash.addHashy(w.pathQueues.len)
  for queue in w.pathQueues:
    hash.addHashy(queue.len)
    for request in queue:
      hash.addHashy(request.unitId)
      hash.mixTile(request.goal)
  hash.addHashy(w.stats)
  uint64(hash)

proc stateHash*(game: Game): uint64 =
  ## Hashes all authoritative state that can affect later simulation ticks.
  hashWorld(game.world)

## Victory

proc buildingCount*(w: World, player: int32): int32 =
  ## Counts a player's standing structures.
  for structure in w.buildings:
    if structure.owner == player and structure.state != BuildingDying:
      inc result

proc peonCount*(w: World, player: int32): int32 =
  ## Counts a player's living peons.
  for unit in w.units:
    if unit.owner == player and unit.kind == PeonUnit and
        unit.state != UnitDying:
      inc result

proc score*(w: World, player: int32): int64 =
  ## Ranks a player when a match reaches its tick limit. Standing structures
  ## dominate, then army, then everything ever gathered.
  int64(w.buildingCount(player)) * 1000 +
    int64(w.unitCount(player)) * 100 +
    (w.players[player].goldGathered + w.players[player].woodGathered) div 100

proc checkVictory(w: World) =
  ## A living completed or unfinished Town Hall prevents elimination. Resolve
  ## every expiry before choosing a winner, including simultaneous loss/draw.
  for player in 0'i32 ..< int32(w.players.len):
    if w.players[player].defeated:
      continue
    w.refreshHallDeadline(player)
    if w.players[player].hallLossDeadline > 0 and
        w.tick >= w.players[player].hallLossDeadline:
      w.players[player].defeated = true
      w.diplomacy.eliminate(player)
  if w.over:
    return
  var
    survivors = 0
    survivor = -1'i32
    survivingTeam = -1'i32
    multipleTeams = false
    competitiveMatch = w.diplomacy.settings.enabled and w.players.len > 1
  for player, side in w.players:
    if w.diplomacy.teamFor(player.int32) != w.diplomacy.teamFor(0):
      competitiveMatch = true
    if not side.defeated:
      inc survivors
      if survivor < 0:
        survivor = int32(player)
      let team = w.diplomacy.teamFor(int32(player))
      if survivingTeam < 0:
        survivingTeam = team
      elif survivingTeam != team:
        multipleTeams = true
  let oneSide =
    if w.diplomacy.settings.enabled: survivors == 1
    else: survivors > 0 and not multipleTeams
  if survivors == 0 or (oneSide and competitiveMatch):
    w.over = true
    w.winner = survivor
    return
  if w.maximumTicks > 0 and w.tick >= w.maximumTicks:
    w.over = true
    # Scores remain rankings, not victory. A solo sandbox still ends at its cap.
    w.winner = if oneSide: survivor else: -1

## The tick
##
## Phase order is fixed and is the reason a replay resynchronises: vision is
## rebuilt before decisions so no overlord ever sees stale ground, commands
## land next, then movement, then structures, then removal and the hash.

proc removeDead(w: World) =
  ## Drops corpses and rubble once their timers expire, preserving order.
  var liveUnits = false
  for unit in w.units:
    if unit.state == UnitDying and unit.deathTicks <= 0:
      liveUnits = true
      break
  if liveUnits:
    var write = 0
    for read in 0 ..< w.units.len:
      if w.units[read].state == UnitDying and
          w.units[read].deathTicks <= 0:
        continue
      if write != read:
        w.units[write] = w.units[read]
      inc write
    w.units.setLen(write)
    for slot in 0 ..< w.unitSlot.len:
      w.unitSlot[slot] = -1
    for index, unit in w.units:
      w.unitSlot[unit.id - FirstUnitId] = int32(index)

  var deadBuildings = false
  for structure in w.buildings:
    if structure.state == BuildingDying and structure.deathTicks <= 0:
      deadBuildings = true
      break
  if deadBuildings:
    var kept: seq[Building]
    for structure in w.buildings:
      if structure.state == BuildingDying and structure.deathTicks <= 0:
        var occupied = false
        for unit in w.units:
          if unit.interiorBuildingId == structure.id:
            occupied = true
            break
        if not occupied:
          continue
      kept.add structure
    w.buildings = kept
    for slot in 0 ..< w.buildingSlot.len:
      w.buildingSlot[slot] = -1
    for index, structure in w.buildings:
      w.buildingSlot[w.buildingKey(structure.id)] = int32(index)

proc advanceSpellEffects(w: World): bool =
  ## Expires vision flashes and applies persistent poison at fixed intervals.
  for i in countdown(w.spellEffects.high, 0):
    let effect = w.spellEffects[i]
    if w.tick > effect.expiresTick or
        (w.tick == effect.expiresTick and effect.kind != PoisonCloudSpell):
      if w.spellEffects[i].kind == DarkVisionSpell:
        result = true
      w.spellEffects.delete(i)
  for i in 0 ..< w.spellEffects.len:
    let effect = w.spellEffects[i]
    if effect.kind != PoisonCloudSpell or w.tick < effect.nextTick:
      continue
    w.spellEffects[i].nextTick += PoisonCloudIntervalTicks
    var targets: seq[int32]
    for unit in w.units:
      if unit.hp > 0 and unit.state notin {UnitDying, UnitInMine, UnitInHall} and
          tileDistance(unit.tile, effect.origin) <= PoisonCloudRadius:
        targets.add unit.id
    for building in w.buildings:
      if building.owner >= 0 and building.hp > 0 and
          building.state != BuildingDying and
          w.footprintDistance(effect.origin, building) <= PoisonCloudRadius:
        targets.add building.id
    for target in targets:
      w.damageEntity(target, PoisonCloudDamage, effect.owner, effect.origin,
        friendlyFire = true)
  for i in countdown(w.spellEffects.high, 0):
    if w.tick >= w.spellEffects[i].expiresTick:
      w.spellEffects.delete(i)

proc tickWorld*(w: World, decide: proc(w: World) {.closure.}) {.measure.} =
  ## Advances the simulation by exactly one tick.
  if w.over:
    return
  inc w.tick
  w.damageEvents.setLen(0)
  w.diplomacy.advance(w.tick)
  var expiredReveal = w.advanceSpellEffects()
  for i in countdown(w.rangedReveals.high, 0):
    if w.tick >= w.rangedReveals[i].expiresTick:
      w.rangedReveals.delete(i)
      expiredReveal = true
  if expiredReveal or w.rangedReveals.len > 0 or w.tick mod VisionTicks == 0:
    profileBlock "vision":
      w.rebuildVision()
  if w.tick mod DecisionTicks == 0 and decide != nil:
    profileBlock "decisions":
      decide(w)

  profileBlock "obstacleClearance":
    w.recoverObstacleOverlaps()

  profileBlock "searchPath":
    w.servePathQueues()
  profileBlock "units":
    w.rebuildTrafficGrid()
    w.prepareTraffic()
    movementStarts.setLen(w.units.len)
    for i, unit in w.units:
      movementStarts[i] = unit.body.pos
    for index in 0 ..< w.units.len:
      w.advanceUnit(int32(index))
  profileBlock "separate":
    walkWorld = w
    # Two bounded passes transmit pressure through a clump without a large
    # correction in one frame or changing clearance against static terrain.
    for contactPass in 0 ..< ContactPasses:
      w.rebuildTrafficGrid()
      softPush.setLen(w.units.len)
      for push in softPush.mitems: push = FixedVec2Zero
      for i in 0 ..< w.units.len:
        let unit = w.units[i]
        if unit.state in {UnitDying, UnitInMine, UnitInHall, UnitBuilding} or
            unit.constructionSiteId != NoEntity:
          continue
        # Directed, bounded gather from a frozen grid. Even an omitted high ID
        # receives pressure from the retained prefix; no all-pairs dense fallback.
        for j in trafficGrid.neighbors(unit.body.pos):
          if j == i: continue
          let peer = w.units[j]
          if peer.state in {UnitDying, UnitInMine, UnitInHall}:
            continue
          let
            offset = unit.body.pos - peer.body.pos
            friendly = unit.owner == peer.owner
            core = unit.body.radius + peer.body.radius
            need = core +
              (if not friendly: FixedZero
                elif unit.hasGoal and peer.hasGoal: MovingContactPadding
                elif unit.hasGoal or peer.hasGoal: IdleContactPadding
                else: FixedZero)
          if lengthSquared(offset) >= int64(int32(need))*int64(int32(need)):
            continue
          let dist = length(offset)
          var normal: FixedVec2
          if dist > FixedZero:
            normal = normalize(offset)
          else:
            # Stable anti-symmetric tie break, including coincident omitted IDs.
            const directions = [(1,0), (1,1), (0,1), (-1,1),
              (-1,0), (-1,-1), (0,-1), (1,-1)]
            let axis = directions[int((int64(min(unit.id,peer.id))*3+
              int64(max(unit.id,peer.id))*5) mod 8)]
            normal = normalize(fixedVec2(fixed(axis[0].int32),fixed(axis[1].int32)))
            if i > j: normal = normal * -FixedOne
          var share = 0.5'fx
          if peer.state == UnitBuilding: share = FixedOne
          elif friendly and not unit.hasGoal and peer.hasGoal:
            # Give the idle circle a lateral component rather than endlessly
            # bulldozing it along the mover's exact center line.
            let forward = peer.movementDirection()
            let side = fixedVec2(-forward.y, forward.x)
            let sign = if dot(normal, side) < FixedZero: -FixedOne else: FixedOne
            normal = normalize(normal + side*sign)
          # Moving bodies start yielding before their visible shoulders meet.
          # The outer shell compresses gently; real overlap receives full force.
          let pressure = max(FixedZero, core - dist) +
            max(FixedZero, need - max(core, dist)) * 0.25'fx
          softPush[i] += normal * (pressure * share)
      for i, unit in w.units:
        var push = softPush[i]
        if lengthSquared(push) >
          int64(int32(ContactPushPerPass)) * int64(int32(ContactPushPerPass)):
            push = normalize(push) * ContactPushPerPass
        if push != FixedVec2Zero:
          let next = unit.body.pos+push
          if w.bodySegmentOpen(unit, next, checkBodies = false):
            unit.body.pos = next
          else:
            let
              onlyX = fixedVec2(next.x, unit.body.pos.y)
              onlyY = fixedVec2(unit.body.pos.x, next.y)
            if onlyX != unit.body.pos and
              w.bodySegmentOpen(unit, onlyX, checkBodies = false):
                unit.body.pos = onlyX
            elif onlyY != unit.body.pos and
              w.bodySegmentOpen(unit, onlyY, checkBodies = false):
                unit.body.pos = onlyY
    for i in 0 ..< w.occupancy.len:
      w.occupancy[i] = 0
    for i, unit in w.units:
      if unit.state == UnitDying or unit.isInsideBuilding:
        continue
      if unit.animation == RunAnimation and
        lengthSquared(unit.body.pos - movementStarts[i]) <=
          int64(int32(0.005'fx)) * int64(int32(0.005'fx)):
            unit.animation = IdleAnimation
      unit.applyBody()
      if w.map.inGrid(unit.tile):
        let index = w.map.tileIndex(unit.tile)
        if w.occupancy[index] == 0:
          w.occupancy[index] = unit.id
  profileBlock "buildings":
    for index in 0 ..< w.buildings.len:
      w.advanceBuilding(int32(index))
  w.advanceProjectiles()
  profileBlock "cleanup":
    w.removeDead()
    w.checkVictory()

## Setup

proc cloneUnits(units: seq[Unit]): seq[Unit] =
  ## Copies each unit so two worlds never share a path seq.
  result.setLen(units.len)
  for i, unit in units:
    result[i] = Unit()
    result[i][] = unit[]

proc clone*(world: World): World =
  ## Deep copy. Units are refs and must be cloned one by one.
  result = World()
  result[] = world[]
  result.stats = world.stats.clone()
  result.units = cloneUnits(world.units)

proc restore*(world: World, snapshot: World) =
  ## Overwrites in place, keeping the caller's ref identity.
  world[] = snapshot[]
  world.stats = snapshot.stats.clone()
  world.units = cloneUnits(snapshot.units)

proc newWorld*(
  map: MapData, maximumTicks: int32, settings = DiplomacySettings()
): World =
  ## Builds the opening position for one match.
  var diplomacy = settings
  if map.settings.layout == NvnLayout:
    if settings.enabled or (settings.teams.len > 0 and settings.teams != map.teams):
      raise newException(LvdError, "Battle Map requires the same two fixed teams used to generate it.")
    diplomacy.teams = map.teams
  visionSkipWorld = nil
  installImmutableLayers(map.terrain)
  result = World(
    players: newSeq[Player](map.hallOrigin.len),
    pathQueues: newSeq[seq[PathRequest]](map.hallOrigin.len),
    diplomacy: initDiplomacy(map.hallOrigin.len, diplomacy),
    exploredCount: newSeq[int32](map.hallOrigin.len),
    visibleStamp: newSeq[seq[uint32]](map.hallOrigin.len),
    visionGeneration: newSeq[uint32](map.hallOrigin.len),
    explored: newSeq[seq[uint8]](map.hallOrigin.len),
    tick: 0,
    winner: -1,
    stats: newCombatStats(map.hallOrigin.len),
    maximumTicks: maximumTicks,
    map: map,
    blocker: newSeq[int32](map.passable.len),
    treeWood: map.treeWood,
    occupancy: newSeq[int32](map.passable.len),
    nextUnitId: FirstUnitId,
    nextBuildingId: FirstBuildingId
  )
  result.rng = initRng(map.seed)
  for player in 0 ..< map.hallOrigin.len:
    result.visibleStamp[player] = newSeq[uint32](map.passable.len)
    result.explored[player] = newSeq[uint8](map.passable.len)
    result.visionGeneration[player] = 0
  for index in 0 ..< map.passable.len:
    if result.treeWood[index] > 0:
      result.blocker[index] = TreeBlocker

  for mine in map.mines:
    result.registerBuilding Building(
      id: mine.id,
      owner: -1,
      kind: GoldMineBuilding,
      origin: mine.origin,
      footprint: BuildingTable[GoldMineBuilding].footprint,
      hp: BuildingTable[GoldMineBuilding].hp,
      maxHp: BuildingTable[GoldMineBuilding].hp,
      state: BuildingComplete,
      builderId: NoEntity,
      rally: NoTile,
      goldLeft: mine.gold
    )

  for player in 0'i32 ..< int32(map.hallOrigin.len):
    let stats = BuildingTable[TownHallBuilding]
    result.registerBuilding Building(
      id: result.nextBuildingId,
      owner: player,
      kind: TownHallBuilding,
      origin: map.hallOrigin[player],
      footprint: stats.footprint,
      hp: stats.hp,
      maxHp: stats.hp,
      state: BuildingComplete,
      builderId: NoEntity,
      rally: NoTile
    )
    inc result.nextBuildingId
    result.players[player].gold = StartingGold
    result.players[player].wood = StartingWood

  for player in 0'i32 ..< int32(map.hallOrigin.len):
    for _ in 0 ..< StartingPeons:
      let spawn = result.freeTileAround(
        map.hallOrigin[player], BuildingTable[TownHallBuilding].footprint
      )
      if not map.inGrid(spawn):
        raise newException(LvdError, "No room for the opening workers.")
      discard result.spawnUnit(player, PeonUnit, spawn)
      result.players[player].foodUsed += unitOf(player, PeonUnit).food
    result.recomputeFoodCap(player)

  result.rebuildVision()

proc sampleMetrics*(game: Game, force = false) =
  ## Samples deterministic world counters and independent VM telemetry.
  if game.metrics == nil or game.world.stats == nil:
    return
  for slot, values in game.world.stats.values:
    for kind in MetricKind:
      game.metrics.set(slot, kind, values[kind])
    game.metrics.set(slot, GoldMetric, game.world.players[slot].goldGathered)
    game.metrics.set(slot, LossesMetric, game.world.players[slot].unitsLost)
    var army = 0'i64
    for unit in game.world.units:
      if unit.owner == slot and unit.kind != PeonUnit and
        unit.state != UnitDying and unit.hp > 0:
          army += unitOf(unit.owner, unit.kind).gold
    game.metrics.set(slot, ArmyMetric, army)
  game.history.capture(game.metrics, game.world.tick, force)

proc newGame*(
  map: MapData, maximumTicks: int32, settings = DiplomacySettings()
): Game =
  ## Builds one match session around a fresh world.
  result = Game(
    brains: newSeq[OverlordVm](map.hallOrigin.len),
    inboxes: newSeq[Mailbox](map.hallOrigin.len),
    metrics: newMetrics(map.hallOrigin.len, TickRate),
    world: newWorld(map, maximumTicks, settings),
    mapSeed: map.seed,
    maximumTicks: maximumTicks
  )
  result.sampleMetrics(true)

proc scores*(world: World): seq[int] =
  ## Awards every fixed teammate, including those eliminated before victory.
  result.setLen(world.players.len)
  if world.winner >= 0:
    if world.diplomacy.settings.enabled:
      result[world.winner] = 1
    else:
      let winningTeam = world.diplomacy.teamFor(world.winner)
      for player in 0 ..< world.players.len:
        if world.diplomacy.teamFor(player.int32) == winningTeam:
          result[player] = 1
