## Light vs Dark simulation.
##
## Planar unit motion uses Q16.16 tile-space bodies. Combat ranges, harvest
## rings, and replay integers stay on tiles derived from `cell(body.pos)`.
## This module must not import anything that returns a float.

import
  std/[algorithm, bitops, tables],
  fixxy,
  polyworld/[bodies, hashes, metrics, pathing, profiles, rngs, tapes,
    visions, mailboxes],
  content,
  maps,
  replays, diplomacies, localgrid, passiveresearch

when not defined(embedViewer):
  import bassy

from polyworld/rooms import MaxSeats

export diplomacies
export content.attackWindupTicks, content.CatapultWindupTicks

const
  QueueSlots* = 5
  MaxUnitOrders* = 128
    ## Pending orders, excluding the active command. Reject newest on overflow.
  TreeBlocker* = -1'i32
  NoTile* = Tile2(x: -1, y: -1)
  UnitBodyRadius = 0.22'fx
  MovingContactPadding = 0.12'fx
  IdleContactPadding = 0.04'fx
  ContactPasses = 2
  ContactPushPerPass = 0.04'fx
  BodyTurnRate = 0.35'fx
  KnightSlowTurnRate = 0.18'fx
  KnightFastTurnRate = 0.05625'fx
  KnightAcceleration = 0.002109375'fx
  KnightBraking = 0.00309375'fx
  KnightCrawlSpeed = 0.025'fx
  KnightHandlingSpeed = passiveMoveSpeed(0, KnightUnit,
    default(array[ResearchKind, int32]))
  KnightFastestSpeed = block:
    var levels: array[ResearchKind, int32]
    levels[WindrunnerTraining] = CavalryResearchLevels
    passiveMoveSpeed(0, KnightUnit, levels)
  CatapultTurnRate = 0.10'fx
  CatapultMovementAngle = 0.26'fx
  CatapultAimAngle = 0.03'fx
  BotCommandDelayTicks* = 3'i32
  MaxBotCommandDelayTicks* = TickRate
  PathArrive = 0.35'fx
  FixedHalf = 0.5'fx
  FixedQuarter = 0.25'fx
  FixedEighth = 0.125'fx
  FixedThreeQuarters = 0.75'fx
  FixedFiveQuarters = 1.25'fx
  FixedThreeHalves = 1.5'fx
  FixedFineArrive = 0.001'fx
  FixedIdleRunEpsilon = 0.005'fx
  FixedGoalArrive = 0.1'fx
  FixedKnightClose = 0.16'fx
  FixedKnightAlign = 0.3'fx
  FixedAvoidOpposite = -0.25'fx
  FixedAvoidOppositeGain = 0.6'fx
  FixedAvoidAcross = 0.44'fx
  FixedAvoidNear = 0.65'fx
  FixedAvoidNearGain = 0.3'fx
  FixedAlignGain = 0.15'fx
  FixedSteerClamp = 0.45'fx
  FixedCrowdedMax = 0.6'fx
  FixedScreenMinLead = -3'fx
  FixedScreenWidth = 2'fx
  FixedScreenThreat = 1.9'fx
  FixedSettleRadius = 3.5'fx
  FixedSettleProgress = 0.01'fx
  FixedSettleTouchMargin = 0.25'fx
  FixedSettleFriendMargin = 0.05'fx
  BodyStepFractions: array[1 .. 8, array[1 .. 8, Fixed]] = [
    [FixedOne, FixedZero, FixedZero, FixedZero, FixedZero, FixedZero, FixedZero, FixedZero],
    [fixed(1) / fixed(2), FixedOne, FixedZero, FixedZero, FixedZero, FixedZero, FixedZero, FixedZero],
    [fixed(1) / fixed(3), fixed(2) / fixed(3), FixedOne, FixedZero, FixedZero, FixedZero, FixedZero, FixedZero],
    [fixed(1) / fixed(4), fixed(2) / fixed(4), fixed(3) / fixed(4), FixedOne, FixedZero, FixedZero, FixedZero, FixedZero],
    [fixed(1) / fixed(5), fixed(2) / fixed(5), fixed(3) / fixed(5), fixed(4) / fixed(5), FixedOne, FixedZero, FixedZero, FixedZero],
    [fixed(1) / fixed(6), fixed(2) / fixed(6), fixed(3) / fixed(6), fixed(4) / fixed(6), fixed(5) / fixed(6), FixedOne, FixedZero, FixedZero],
    [fixed(1) / fixed(7), fixed(2) / fixed(7), fixed(3) / fixed(7), fixed(4) / fixed(7), fixed(5) / fixed(7), fixed(6) / fixed(7), FixedOne, FixedZero],
    [fixed(1) / fixed(8), fixed(2) / fixed(8), fixed(3) / fixed(8), fixed(4) / fixed(8), fixed(5) / fixed(8), fixed(6) / fixed(8), fixed(7) / fixed(8), FixedOne]
  ]
  FallbackTiles = 3'i32
  RangedRetreatTicks = 3 * TickRate
  RangedRetreatBlockedTicks = TickRate div 4
  CombatSupportTiles = 7'i32
  RangedRevealTicks* = TickRate * 2
  RangedRevealRadius* = 2'i32
  TownHallDefeatGraceTicks* = 15'i32 * TickRate

type
  UnitOrder* = object
    kind*: uint8
    buildPaid*: bool
      ## Set in the active plan's readout when a direct placement is prepaid.
    buildTicket*: int32
      ## A construction plan keeps its ticket when promoted to the active ghost.
    buildId*: int32
      ## Reserved producer ID shared by a blueprint and its future foundation.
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
    knightVelocity: FixedVec2
      ## Last mounted travel step, carried between movement orders.
    soldierSlowUntil: int32
      ## Hostile Soldier contact restricts mounted travel and attacks.
    stepTicks*, stepTotal*: int32
      ## Kept for replay hashing. Movement no longer counts these down.
    facingX*, facingY*: int8
    hp*: int32
    state*: UnitState
    stateTicks*: int32
      ## Countdown shared by mining, chopping, building, and depositing.
      ## Also records the arrival tick for workers queued outside a mine.
    cooldown*: int32
    attackReleaseTick*, windupTarget: int32
      ## A pending swing or shot can have its own target while following a Move.
    acquirePhase: uint8
      ## Fixed at spawn so moving across a tile cannot skip a target sweep.
    mountedAttackTick*, mountedAttackTarget*: int32
      ## Last rider swing, retained independently of movement/combat orders.
    mana*, manaRegenTicks*, castSerial*: int32
      ## Caster mana or summoned lifetime, separate from movement orders.
    healingDoneHp*: int32
      ## Actual HP restored by this caster, including self-healing.
    autoHeal*: bool
      ## Necrolytes automatically heal nearby allies unless toggled off.
    autoRaise*: bool
      ## Necrolytes automatically raise visible nearby corpses unless toggled off.
    healCooldown*, healEffectTicks*: int32
      ## Shared manual/automatic heal cooldown and brief patient feedback.
    healTargetReadyTick*: int32
      ## Earliest tick this unit can receive another heal from any caster.
    poisonCloudReadyTick*: int32
      ## Earliest tick this Warlock may cast another cloud, regardless of orders.
    spellReleaseTick*: int32
      ## Zero between manual casts. Mana and effects commit on release.
    pendingSpell*: SpellKind
    spellTarget*: Tile2
    targetId*: int32
      ## Whatever the unit is currently walking to or swinging at.
    attackLastSeen*: FixedVec2
    hasAttackLastSeen*, pursuingLastSeen*: bool
      ## Direct unit attacks remember visible positions, never hidden movement.
    pendingBuildKind*: BuildingKind
      ## Active build at targetTile while UnitToBuild has no foundation.
    buildPlanPaid*: bool
      ## Both resources have been spent on the active ghost.
    buildPlanTicket, buildPlanId: int32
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
    laneWaypoint*: Tile2
      ## Midpoint lane node separating outbound and returning gold miners.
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
    selfPreservation*: bool
      ## Allows the unit to dodge incoming catapult stones.
    fireOnMove*: bool
      ## Allows attacks during Move: riders keep riding, ranged units pause.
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
    dodgeUntil, dodgeMoveUntil: int32
      ## Evade through dodgeMoveUntil, then stay clear through the impact tick.
    dodgeDirection: FixedVec2
    hasDodgePost: bool
    dodgePost: FixedVec2
      ## Exact held position before the first stone in an overlapping volley.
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
      ## Reachable perimeter tile for a still-solid exact order goal.
    blockedEndpointValid*: bool
    blockedEndpointRevision*: int32
    blockedApproachPaused: bool
      ## The bounded search could not reach the perimeter. Retain the order.
    blockedApproachMask: uint64
      ## Open perimeter tiles at the time the blocked search was paused.
    blockedApproachRetryTick: int32
      ## Allows another bounded attempt after a potentially distant map edit.
    blockedTicks*, repathCooldown*: int32
    carryGold*, carryWood*: int32
    orderFailed*: bool
      ## Set when an order fails. Cleared by the next accepted unit order.
    orderQueue*: seq[UnitOrder]
      ## FIFO simulation state, not the transient human/network intent queue.
    animation*: AnimationSlot
    animationTicks*: int32
    deathTicks*: int32
    visionFpIdPlusOne: int32
      ## Derived cached footprint entry id + 1 (`0` = uncached). Never hashed.

  BuildingState* = enum
    BuildingUnderConstruction, BuildingComplete, BuildingDying

  TrainingFunding* = enum
    TrainingFunded, TrainingWaiting, TrainingDeferredFunded

  RallyKind* = enum
    RallyMove, RallyGold, RallyWood, RallyAttackMove

  ResearchOrder* = object
    kind*: ResearchKind
    ticket*: int32

  Building* = object
    id*, owner*: int32
      ## Owner is -1 for a neutral gold mine.
    kind*: BuildingKind
    origin*: Tile2
    footprint*: Footprint
    hp*, maxHp*: int32
    state*: BuildingState
    buildTicks*, buildTotal*, builderId*: int32
    constructionResumeTick*: int32
      ## Earliest tick any worker can resume after enemy damage to this site.
    queue*: array[QueueSlots, uint8]
      ## `UnitKind.ord + 1`, or zero for an empty slot.
    queueTickets*: array[QueueSlots, int32]
      ## Stable identifiers for clicking a queued unit as other slots shift.
    queueFunding*: array[QueueSlots, TrainingFunding]
    repeatTraining*: bool
    queueLength*, trainTicks*: int32
    researchQueue*: seq[ResearchOrder]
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

  DeferredSource = object
    entityId, waiting: int32

  BuildingSite = tuple[origin: Tile2, size: Footprint]
  BuildingMemory = object
    ## Last sightings only. No live health, production or combat state.
    sites: OrderedTable[int32, BuildingSite]
    byTile: Table[int32, int32] # Sparse footprint index, derived from sites.
    revision: uint64           # Invalidates the player's cached route estimates.

  Player* = object
    researchLevels*: array[ResearchKind, int32]
    gold*, wood*, foodUsed*, foodCap*: int32
    lastMineGold: seq[int32]
      ## Starting balance until scouted, then the last balance seen by this seat.
    goldGathered*, woodGathered*: int64
    unitsTrained*, unitsLost*: int32
    buildingsBuilt*, buildingsLost*: int32
    defeated*, surrendered*: bool
    hallLossDeadline*: int32
      ## Zero while a living Town Hall/site exists; otherwise exact defeat tick.
    lastTrainingTicket, lastBuildTicket: int32
      ## Own-only sequences do not expose another player's queued orders.
    deferredSources: seq[DeferredSource]
      ## Workers and producers in funding order, with one turn per source.

  PathRequest* = object
    unitId*: int32
    goal*: Tile2

  TileEdit* = object
    tick*: int32
    index*: int32

  TreeMemory = object
    ## Only hidden changes need storage. The first unseen chop freezes the
    ## previous stock until this seat has sight of the tree again.
    unseen: Table[int32, int16]
    discoveries: seq[int32] # Derived from newly visible cells in this vision pass.
    edits: seq[TileEdit]
    revision: int32
    stockHash: uint64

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
    basicTenths, piercingTenths, splash: int32
    missed: bool
    automatic: bool
      ## Automatic stones recheck friendly safety before leaving the weapon.

  DamageEvent* = object
    owner*, attacker*: int32
    tile*: Tile2
    audience*: uint64
      ## The victim and vision-sharing allies at the instant of damage.

  CombatHit = object
    target, amount, attacker: int32
    origin: Tile2
    meleeSource: int32
    slowRider: bool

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
    buildingMemory: seq[BuildingMemory]    # HASH: include sites per player
    ghostProducers: OrderedTable[int32, Building]
      ## Commandable blueprint state separate from physical buildings.
    nextUnitId*, nextBuildingId*: int32   # HASH: include
    pathQueues*: seq[seq[PathRequest]]    # HASH: include, FIFO for each player
    terrainEdits*: seq[TileEdit]          # HASH: include
    rangedReveals*: seq[RangedReveal]     # HASH: include, insertion order
    projectiles*: seq[Projectile]       # HASH: include, queued order
    projectileImpacts*: seq[Projectile] # HASH: presentation events for this tick
    damageEvents*: seq[DamageEvent]       # HASH: presentation events for this tick
    collectingHits: bool                 # HASH: false between ticks
    hits: seq[CombatHit]                 # HASH: empty between ticks
    spellEffects*: seq[SpellEffect]       # HASH: include, insertion order
    nextSpellReleaseTick: int32          # HASH: derived from casting units
    pathTerrainRevision*: int32          # HASH: include; partial-route validity
    exploredCount*: seq[int32]  # HASH: include
    map*: MapData                         # HASH: derived, fixed at generation
    blocker*: seq[int32]                  # HASH: derived from buildings/edits
    treeWood*: seq[int16]                 # HASH: represented by treeStockHash
    treeStockHash: uint64                 # HASH: include, changes from map
    changedTrees: Table[int32, int16]     # HASH: derived, external edit detection
    treeRevision: int32                   # HASH: derived, global cache invalidation
    treeMemory: seq[TreeMemory]           # HASH: include stock per seat
    occupancy*: seq[int32]                # HASH: derived from unit tiles
    unitSlot*: seq[int32]                 # HASH: derived index
    buildingSlot*: seq[int32]             # HASH: derived index
    visibleStamp*: seq[seq[uint32]]   # HASH: derived
    visionGeneration*: seq[uint32]    # HASH: derived
    explored*: seq[seq[uint8]]        # HASH: derived
    sightWords*: seq[seq[uint64]]     # HASH: derived, packed current sight bits
    exploredWords*: seq[seq[uint64]]  # HASH: derived, packed explored bits
    visionBlockers: seq[int16]        # HASH: derived, occluder heights
    visionDirtyBlockers: seq[Tile2]   # HASH: derived, pending blocker edits
    visionBlockerEpoch: uint64        # HASH: derived
    visionTerrainEpoch: uint64        # HASH: derived
    visionSyncedTerrainEpoch: uint64  # HASH: derived
    visionField: VisionFootprintPool  # HASH: derived, shared ray-footprint pool
    visionCounts: seq[seq[uint16]]    # HASH: derived, per-seat LOS overlap counts
    visionOverlayTiles: seq[seq[int32]] # HASH: derived, temporary reveals
    visionBuildingSources: seq[tuple[fpId: int32, owner: int32]] # HASH: derived
    visionBuildingActiveIds: seq[int32] # HASH: derived, active building footprints
    visionBuildingRecipientMask: array[MaxSeats, uint64] # HASH: derived
    visionBuildingSig: uint64         # HASH: derived
    visionBuildingCount: int          # HASH: derived
    visionBuildingBlockerEpoch: uint64 # HASH: derived
    visionBuildingValid: bool         # HASH: derived
    treeRecoveryFrontier: seq[Tile2]  # HASH: derived, reused BFS frontier
    treeRecoverySeen: seq[uint32]     # HASH: derived, generation-stamped visited
    treeRecoveryClaimed: seq[uint32]  # HASH: derived, generation-stamped claimed goals
    treeRecoveryGen: uint32           # HASH: derived
    restoreEpoch*: uint64             # HASH: derived, bumped on every restore()
  ChatSubmission* = object
    player*, target*: int32
    text*: string

when not defined(embedViewer):
  type
    OverlordVm* = ref object
      output*: PrintProc
      prepareDecision*: proc(tick: int32) {.closure.}
      pollRequests*: proc(): bool {.closure.}
      ## One compiled BASIC program for a player. Not simulation state.
      runtime*: Runtime
      source*: string # What it was compiled from.
      ready*: bool
      failed*: bool
      lastError*: string
      decisions*: int
      lastWork*, lastInstructions*: int64

type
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
    delayedBotActions*: seq[ReplayAction]
    botCommandDelayTicks*: int32 = BotCommandDelayTicks
    chatSubmissions*: seq[ChatSubmission]
    networkActions*: seq[ReplayAction]
    mapPingActions*: seq[ReplayAction]
      ## Presentation-only fallback for matches without a replay recorder.
    when not defined(embedViewer):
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

proc isConstructionLocked*(unit: Unit): bool {.inline.} =
  ## An interrupted worker waiting outside can receive new orders.
  unit.state == UnitBuilding

proc hasBuildPlan*(unit: Unit): bool =
  ## A worker travels to or waits at this site before a foundation exists.
  unit.state == UnitToBuild and unit.targetId == NoEntity

iterator plannedBuilds*(unit: Unit): UnitOrder =
  ## Lists the active ghost followed by construction plans in FIFO order.
  if unit.hasBuildPlan:
    yield UnitOrder(kind: ActionBuild, first: unit.pendingBuildKind.ord.int32,
      second: unit.targetTile.x.int32, third: unit.targetTile.y.int32,
      buildPaid: unit.buildPlanPaid, buildTicket: unit.buildPlanTicket,
      buildId: unit.buildPlanId)
  for order in unit.orderQueue:
    if order.kind == ActionBuild and order.first in 0'i32 .. BuildableHigh.ord.int32:
      yield order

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

proc unitIndex*(w: World, id: int32): int32 {.inline.} =
  ## Returns the index of a living unit, or -1.
  if not id.isUnitId:
    return -1
  let slot = id - FirstUnitId
  if slot < 0 or slot >= w.unitSlot.len:
    return -1
  w.unitSlot[slot]

proc buildingKey(w: World, id: int32): int32 {.inline.} =
  ## Packs neutral and owned identifier ranges into one dense lookup.
  if id.isMineId:
    let slot = id - FirstMineId
    if slot < w.map.mines.len: slot else: -1
  else:
    int32(w.map.mines.len) + id - FirstBuildingId

proc buildingIndex*(w: World, id: int32): int32 {.inline.} =
  ## Returns the index of a standing structure, or -1.
  if not id.isBuildingId:
    return -1
  let slot = w.buildingKey(id)
  if slot < 0 or slot >= w.buildingSlot.len:
    return -1
  w.buildingSlot[slot]

proc ghostProducer*(w: World, id: int32): Building =
  ## Returns a producer blueprint only. It has no physical presence.
  if w != nil:
    result = w.ghostProducers.getOrDefault(id)

proc productionSlot(w: World, id: int32): ptr Building =
  if w == nil: return nil
  let index = w.buildingIndex(id)
  if index >= 0: return addr w.buildings[index]
  if id in w.ghostProducers:
    return addr w.ghostProducers[id]

proc productionSite*(w: World, id: int32): Building =
  ## Reads the producer's state before or after its foundation is laid.
  let site = w.productionSlot(id)
  if site != nil: result = site[]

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

type TickActor = tuple[rank: uint64, index: int32]

proc fairRank(w: World, x, y: int32, salt: uint64 = 0,
    periodic = true): uint64 {.inline.} =
  ## Break ties from geometry and the match seed without consuming combat
  ## rolls. Keep a stable key for staggered work, rotate contested draws.
  let
    point = (cast[uint32](x).uint64 shl 32) or cast[uint32](y).uint64
    epoch = if periodic: w.tick.uint64 * 0x9E3779B97F4A7C15'u64 else: 0'u64
  var draw = initRng(w.map.seed, point xor salt xor epoch)
  draw.next()

proc turnOrder(w: World): seq[TickActor] =
  ## Break residual ties (combat rolls, overlapping actions, crowded grid
  ## buckets) without privileging the first slot or modifying entity storage.
  ## Reuse this order for every phase that needs a unit ordering this tick.
  result = newSeq[TickActor](w.units.len)
  for i, unit in w.units:
    let p = unit.body.pos
    result[i] = (w.fairRank(int32(p.x), int32(p.y)), int32(i))
  result.sort(proc(a, b: TickActor): int =
    result = cmp(a.rank, b.rank)
    # Perfectly overlapping centers still rotate priority in a crowded cell.
    if result == 0:
      result = cmp(w.fairRank(w.units[a.index].id, 0),
        w.fairRank(w.units[b.index].id, 0)))

proc atWar*(w: World, first, second: int32): bool {.inline.} =
  ## Applies the same bilateral hostility rule to every combat path.
  w.diplomacy.atWar(first, second)

proc entityHostile(w: World, player, id: int32): bool =
  ## Checks the target owner's current relationship before combat.
  let owner =
    if id.isUnitId: w.unitOwner(id)
    else: w.buildingOwner(id)
  w.atWar(player, owner)

## Tiles

proc terrainOpen*(w: World, x, y: int32): bool {.inline.} =
  ## Returns whether terrain alone permits standing on a tile.
  w.map.inGrid(x, y) and w.map.passable[w.map.tileIndex(x, y)] == 1

proc tileOpen*(w: World, x, y: int32): bool {.inline.} =
  ## Returns whether a tile is free of terrain blocks, trees, and structures.
  w.terrainOpen(x, y) and w.blocker[w.map.tileIndex(x, y)] == 0

proc tileOpen*(w: World, tile: Tile2): bool {.inline.} =
  w.tileOpen(int32(tile.x), int32(tile.y))

proc tileFree*(w: World, x, y: int32): bool {.inline.} =
  ## Returns whether a tile is open and unoccupied by any unit.
  w.tileOpen(x, y) and w.occupancy[w.map.tileIndex(x, y)] == 0

proc unitVisible*(w: World, player: int32, unit: Unit): bool {.inline.}

proc goalClaimed(w: World, tile: Tile2, ignoreId: int32, observer = -1'i32): bool =
  ## Workers can coordinate on a distant tile without seeing hidden rivals' orders.
  for unit in w.units:
    if unit.id == ignoreId or unit.state == UnitDying:
      continue
    if unit.hasGoal and unit.goal == tile and
        (observer < 0 or w.unitVisible(observer, unit)):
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

proc knownTileOpen*(w: World, player, x, y: int32): bool {.inline.}
proc visible*(w: World, player, x, y: int32): bool {.inline.}

proc approachTile*(
    w: World, origin: Tile2, size: Footprint, fromTile: Tile2,
    ignoreId: int32, observer = -1'i32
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
      if covers(origin, size, x, y) or not w.knownTileOpen(observer, x, y):
        continue
      let
        tile = tile2(x, y)
        dist =
          if w.map.inGrid(fromTile):
            (chebyshev(fromTile, tile), tileDistanceSquared(fromTile, tile))
          else:
            (0'i32, 0'i64)
      # A preview in fog knows the terrain but cannot inspect live traffic.
      let inSight = observer < 0 or w.visible(observer, x, y)
      if not inSight or w.occupancy[w.map.tileIndex(x, y)] == NoEntity:
        if w.goalClaimed(tile, ignoreId, observer):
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
  visionOccupiedMines: seq[tuple[mine: int32, mask: uint64]]

proc blockerHeightFor(blocker: int32): int16 {.inline.} =
  if blocker == TreeBlocker: 24'i16
  elif blocker != NoEntity: 28'i16
  else: 0'i16

proc setVisionBlocker(w: World, index, x, y, blocker: int32) {.inline.} =
  w.blocker[index] = blocker
  if index < w.visionBlockers.len:
    let h = blockerHeightFor(blocker)
    if w.visionBlockers[index] != h:
      w.visionBlockers[index] = h
      inc w.visionBlockerEpoch
      w.visionDirtyBlockers.add tile2(x, y)

func treeStockKey(index, wood: int32): uint64 =
  ## Mixes tile and stock into an order-independent map checksum.
  var key = Rng(state: uint64(index) shl 16 or uint64(wood))
  key.next()

proc knownTreeWood*(w: World, player, index: int32): int32 {.inline.} =
  ## The initial forest is public. Only witnessed chops change a player's map.
  if index < 0 or index >= w.treeWood.len or player >= w.treeMemory.len: return 0
  if player < 0 or w.treeMemory[player].unseen.len == 0:
    return w.treeWood[index]
  w.treeMemory[player].unseen.getOrDefault(index, w.treeWood[index])

proc knownTreeRevision*(w: World, player: int32): int32 =
  ## Changes on every observed difference, including partial loads.
  if player < 0: return w.treeRevision
  if player >= w.treeMemory.len: return 0
  w.treeMemory[player].revision

let emptyTreeEdits: seq[TileEdit] = @[]

proc knownTreeEdits*(w: World, player: int32): lent seq[TileEdit] =
  ## A player learns about a clearing on the discovery tick. Observers see
  ## the actual felling time on the global timeline.
  if player < 0: return w.terrainEdits
  if player >= w.treeMemory.len: return emptyTreeEdits
  w.treeMemory[player].edits

proc revealTree(w: World, memory: var TreeMemory, index: int32) =
  var previous: int16
  if not memory.unseen.pop(index, previous): return
  let current = w.treeWood[index]
  if previous == current: return
  memory.stockHash = memory.stockHash xor treeStockKey(index, previous) xor
    treeStockKey(index, current)
  inc memory.revision
  if current == 0:
    memory.edits.add TileEdit(tick: w.tick, index: index)

proc recordTreeChange(w: World, index, previous: int32, deferSight = false) =
  let current = w.treeWood[index]
  inc w.treeRevision
  w.changedTrees[index] = current
  for player, memory in w.treeMemory.mpairs:
    if index notin memory.unseen:
      memory.unseen[index] = previous.int16
    if deferSight:
      memory.discoveries.add index
    elif w.visibleStamp[player][index] == w.visionGeneration[player]:
      w.revealTree(memory, index)

proc checkTreeSight(w: World, player: int, index: int32) {.inline.} =
  ## The vision system already visits every newly visible cell. Reuse that
  ## transition instead of scanning all previously felled trees each tick.
  if player < w.treeMemory.len:
    let memory = addr w.treeMemory[player]
    if memory.unseen.len > 0 and index in memory.unseen:
      memory.discoveries.add index

proc rememberVisibleTrees(w: World) =
  ## Resolve simultaneous sightings in tile order, independent of the order
  ## in which shared vision sources or temporary reveals were painted.
  for player, memory in w.treeMemory.mpairs:
    if memory.discoveries.len == 0: continue
    memory.discoveries.sort()
    for index in memory.discoveries:
      if w.visibleStamp[player][index] == w.visionGeneration[player]:
        w.revealTree(memory, index)
    memory.discoveries.setLen(0)

proc syncExternalVisionBlockers(w: World) =
  ## Reconciles direct external writes to `w.blocker` (used by tests) with
  ## `w.visionBlockers` without scanning during ordinary simulation ticks.
  let
    cells = w.blocker.len
    side = w.map.side
  if side <= 0 or cells == 0:
    return
  if w.visionBlockers.len != cells:
    w.visionBlockers.setLen(cells)
    for i in 0 ..< cells:
      w.visionBlockers[i] = blockerHeightFor(w.blocker[i])
    inc w.visionBlockerEpoch
    inc w.visionTerrainEpoch
    return
  for i in 0 ..< cells:
    # Direct terrain edits bypass resolveChops. Reconcile them only on an
    # explicit rebuild, using the new sight after all edits have been applied.
    if w.treeWood[i] != w.map.treeWood[i] or w.changedTrees.len != 0:
      let previous = w.changedTrees.getOrDefault(i.int32, w.map.treeWood[i])
      if previous != w.treeWood[i]:
        if previous > w.treeWood[i]:
          w.recordTreeChange(i.int32, previous, deferSight = true)
        else:
          w.changedTrees[i.int32] = w.treeWood[i]
    let h = blockerHeightFor(w.blocker[i])
    if w.visionBlockers[i] != h:
      w.visionBlockers[i] = h
      inc w.visionBlockerEpoch
      w.visionDirtyBlockers.add tile2(int32(i) mod side, int32(i) div side)

proc rebuildExploredWords(w: World) =
  let
    cells = w.map.passable.len
    wordCount = (cells + 63) shr 6
    nPlayers = w.players.len
  w.exploredWords.setLen(nPlayers)
  for p in 0 ..< nPlayers:
    w.exploredWords[p].setLen(wordCount)
    if wordCount > 0:
      zeroMem(w.exploredWords[p][0].addr, wordCount * sizeof(uint64))
    if p < w.explored.len and w.explored[p].len >= cells:
      for i in 0 ..< cells:
        if w.explored[p][i] != 0'u8:
          w.exploredWords[p][i shr 6] =
            w.exploredWords[p][i shr 6] or (1'u64 shl (i and 63))

proc applyFootprintAdd(w: World, cells: openArray[int32], seatMask: uint64) =
  var m = seatMask
  while m != 0'u64:
    let
      player = countTrailingZeroBits(m)
      stamp = w.visionGeneration[player]
    m = m and (m - 1'u64)
    let
      counts = addr w.visionCounts[player]
      visStamp = addr w.visibleStamp[player]
      sightW = addr w.sightWords[player]
      expBytes = addr w.explored[player]
      expW = addr w.exploredWords[player]
    var newlyExplored = 0'i32
    for i in 0 ..< cells.len:
      let idx = cells[i]
      assert counts[][idx] < uint16.high
      let nextCount = counts[][idx] + 1'u16
      counts[][idx] = nextCount
      if nextCount == 1'u16:
        visStamp[][idx] = stamp
        w.checkTreeSight(player, idx)
        let
          wordIdx = idx shr 6
          bitMask = 1'u64 shl (idx and 63)
        sightW[][wordIdx] = sightW[][wordIdx] or bitMask
        if expBytes[][idx] == 0'u8:
          expBytes[][idx] = 1'u8
          expW[][wordIdx] = expW[][wordIdx] or bitMask
          inc newlyExplored
    if newlyExplored != 0:
      w.exploredCount[player] += newlyExplored

proc applyFootprintRemove(w: World, cells: openArray[int32], seatMask: uint64) =
  var m = seatMask
  while m != 0'u64:
    let player = countTrailingZeroBits(m)
    m = m and (m - 1'u64)
    let
      counts = addr w.visionCounts[player]
      visStamp = addr w.visibleStamp[player]
      sightW = addr w.sightWords[player]
    for i in 0 ..< cells.len:
      let idx = cells[i]
      assert counts[][idx] > 0'u16
      let nextCount = counts[][idx] - 1'u16
      counts[][idx] = nextCount
      if nextCount == 0'u16:
        visStamp[][idx] = 0'u32
        let
          wordIdx = idx shr 6
          bitMask = 1'u64 shl (idx and 63)
        sightW[][wordIdx] = sightW[][wordIdx] and (not bitMask)

proc paintOverlayRect(w: World, seatMask: uint64, x0, y0, x1, y1: int32) =
  if seatMask == 0'u64 or x0 > x1 or y0 > y1:
    return
  let
    side = w.map.side
    rectCells = int((x1 - x0 + 1) * (y1 - y0 + 1))
  var m = seatMask
  while m != 0'u64:
    let
      player = countTrailingZeroBits(m)
      stamp = w.visionGeneration[player]
    m = m and (m - 1'u64)
    let
      visStamp = addr w.visibleStamp[player]
      sightW = addr w.sightWords[player]
      expBytes = addr w.explored[player]
      expW = addr w.exploredWords[player]
      overlays = addr w.visionOverlayTiles[player]
    var
      newlyExplored = 0'i32
      n = overlays[].len
    overlays[].setLen(n + rectCells)
    for y in y0 .. y1:
      let row = y * side
      for x in x0 .. x1:
        let idx = row + x
        if visStamp[][idx] != stamp:
          overlays[][n] = idx
          inc n
          visStamp[][idx] = stamp
          w.checkTreeSight(player, idx)
          let
            wordIdx = idx shr 6
            bitMask = 1'u64 shl (idx and 63)
          sightW[][wordIdx] = sightW[][wordIdx] or bitMask
          if expBytes[][idx] == 0'u8:
            expBytes[][idx] = 1'u8
            expW[][wordIdx] = expW[][wordIdx] or bitMask
            inc newlyExplored
    overlays[].setLen(n)
    if newlyExplored != 0:
      w.exploredCount[player] += newlyExplored

proc rememberVisibleMines(w: World)
proc rememberVisibleBuildings(w: World)

proc rebuildVisionInternal(w: World, recordSightings = true) {.measure.} =
  ## Recomputes range- and occluder-limited visibility for every player using
  ## shared ray footprints, localized blocker invalidation, and incremental
  ## per-seat coverage diffs.
  let
    side = w.map.side
    cells = w.map.passable.len
    nPlayers = w.players.len
  if side <= 0 or cells == 0 or nPlayers == 0:
    return
  assert nPlayers <= 64
  let wordCount = (cells + 63) shr 6

  var needFullReset =
    w.visionCounts.len != nPlayers or
    w.sightWords.len != nPlayers or
    w.exploredWords.len != nPlayers or
    w.visionOverlayTiles.len != nPlayers or
    w.visionBlockers.len != cells or
    w.visionField.width != side or
    w.visionField.height != side or
    w.visionSyncedTerrainEpoch != w.visionTerrainEpoch or
    w.visionDirtyBlockers.len > 64

  if needFullReset:
    if w.visionBlockers.len != cells:
      w.visionBlockers.setLen(cells)
      for i in 0 ..< cells:
        w.visionBlockers[i] = blockerHeightFor(w.blocker[i])
    let needExploredRebuild = w.exploredWords.len != nPlayers
    w.visionCounts.setLen(nPlayers)
    w.sightWords.setLen(nPlayers)
    w.visionOverlayTiles.setLen(nPlayers)
    if w.visibleStamp.len != nPlayers:
      w.visibleStamp.setLen(nPlayers)
    if w.visionGeneration.len != nPlayers:
      w.visionGeneration.setLen(nPlayers)
    for p in 0 ..< nPlayers:
      if w.visionGeneration[p] == 0'u32:
        w.visionGeneration[p] = 1'u32
      if w.visibleStamp[p].len != cells:
        w.visibleStamp[p] = newSeq[uint32](cells)
      else:
        zeroMem(w.visibleStamp[p][0].addr, cells * sizeof(uint32))
      if w.visionCounts[p].len != cells:
        w.visionCounts[p] = newSeq[uint16](cells)
      else:
        zeroMem(w.visionCounts[p][0].addr, cells * sizeof(uint16))
      if w.sightWords[p].len != wordCount:
        w.sightWords[p] = newSeq[uint64](wordCount)
      else:
        zeroMem(w.sightWords[p][0].addr, wordCount * sizeof(uint64))
      w.visionOverlayTiles[p].setLen(0)
    if needExploredRebuild or (nPlayers > 0 and w.exploredWords[0].len != wordCount):
      w.rebuildExploredWords()
    w.visionField.resetFootprintPool(side, side)
    w.visionBuildingActiveIds.setLen(0)
    w.visionDirtyBlockers.setLen(0)
    w.visionSyncedTerrainEpoch = w.visionTerrainEpoch
    w.visionBuildingValid = false
  else:
    for p in 0 ..< nPlayers:
      if w.visionGeneration[p] == 0'u32:
        w.visionGeneration[p] = 1'u32
      let overlays = addr w.visionOverlayTiles[p]
      if overlays[].len > 0:
        let
          counts = addr w.visionCounts[p]
          visStamp = addr w.visibleStamp[p]
          sightW = addr w.sightWords[p]
        for idx in overlays[]:
          if counts[][idx] == 0'u16:
            visStamp[][idx] = 0'u32
            sightW[][idx shr 6] =
              sightW[][idx shr 6] and (not (1'u64 shl (idx and 63)))
        overlays[].setLen(0)

    if w.visionDirtyBlockers.len > 0:
      var
        minX = side
        maxX = -1'i32
        minZ = side
        maxZ = -1'i32
      for b in w.visionDirtyBlockers:
        let
          bx = int32(b.x)
          bz = int32(b.y)
        if bx < minX: minX = bx
        if bx > maxX: maxX = bx
        if bz < minZ: minZ = bz
        if bz > maxZ: maxZ = bz
      var hadActiveInvalidation = false
      for id in 0 ..< w.visionField.entries.len:
        if not w.visionField.entries[id].inUse or
            not w.visionField.entries[id].valid:
          continue
        let
          ex = w.visionField.entries[id].x
          ez = w.visionField.entries[id].z
          er = w.visionField.entries[id].radius
        if ex + er < minX or ex - er > maxX or ez + er < minZ or ez - er > maxZ:
          continue
        var affected = false
        for b in w.visionDirtyBlockers:
          if abs(ex - int32(b.x)) <= er and abs(ez - int32(b.y)) <= er:
            affected = true
            break
        if affected:
          let seats = w.visionField.entries[id].activeSeats
          if seats != 0'u64:
            w.applyFootprintRemove(w.visionField.entries[id].cells, seats)
            w.visionField.entries[id].activeSeats = 0'u64
            hadActiveInvalidation = true
          w.visionField.entries[id].valid = false
      if hadActiveInvalidation:
        var writeIdx = 0
        for i in 0 ..< w.visionField.activeIds.len:
          let id = w.visionField.activeIds[i]
          if w.visionField.entries[id].activeSeats != 0'u64:
            w.visionField.activeIds[writeIdx] = id
            inc writeIdx
        w.visionField.activeIds.setLen(writeIdx)
        writeIdx = 0
        for i in 0 ..< w.visionBuildingActiveIds.len:
          let id = w.visionBuildingActiveIds[i]
          if w.visionField.entries[id].activeSeats != 0'u64:
            w.visionBuildingActiveIds[writeIdx] = id
            inc writeIdx
        w.visionBuildingActiveIds.setLen(writeIdx)
      w.visionDirtyBlockers.setLen(0)
      w.visionBuildingValid = false

    w.visionField.reclaimInactiveFootprints()

  var recipientMask: array[MaxSeats, uint64]
  for owner in 0 ..< nPlayers:
    var mask = 1'u64 shl owner
    for p in 0 ..< nPlayers:
      if p != owner and w.diplomacy.sharesVision(int32(p), int32(owner)):
        mask = mask or (1'u64 shl p)
    recipientMask[owner] = mask

  let serial = w.visionField.beginFootprintPass()
  visionOccupiedMines.setLen(0)

  template markFootprintId(id: int32, passSerial: uint32, mask: uint64) =
    if w.visionField.entries[id].touchSerial != passSerial:
      w.visionField.entries[id].touchSerial = passSerial
      w.visionField.entries[id].nextSeats = mask
      w.visionField.pushTouched(id)
    else:
      w.visionField.entries[id].nextSeats =
        w.visionField.entries[id].nextSeats or mask

  # Unit footprints use eyeHeight 14; building footprints use eyeHeight 24,
  # so their entry IDs in visionField are strictly disjoint.
  for ui in 0 ..< w.units.len:
    let unit {.cursor.} = w.units[ui]
    if unit.owner < 0 or unit.owner >= nPlayers or
        unit.state in {UnitDying, UnitInHall}:
      continue
    let mask = recipientMask[unit.owner]
    if unit.state == UnitInMine:
      let mine = w.buildingIndex(unit.sourceId)
      if mine < 0 or w.buildings[mine].kind != GoldMineBuilding or
          w.buildings[mine].state != BuildingComplete:
        continue
      visionOccupiedMines.add (mine, mask)
    let
      sx = int32(unit.tile.x)
      sz = int32(unit.tile.y)
      radius = unitOf(unit.owner, unit.kind).sightTiles
    if radius > 0 and sx >= 0 and sx < side and sz >= 0 and sz < side:
      let key = packVisionKey(sx, sz, radius, 14'i16)
      var id = unit.visionFpIdPlusOne - 1'i32
      if id < 0 or id >= w.visionField.entries.len or
          w.visionField.entries[id].key != key or
          not w.visionField.entries[id].inUse or
          not w.visionField.entries[id].valid:
        id = w.visionField.getOrComputeFootprint(
          sx, sz, radius, 14'i16, w.map.heights, w.visionBlockers
        )
        unit.visionFpIdPlusOne = id + 1'i32
      markFootprintId(id, serial, mask)

  for ti in 0 ..< w.visionField.touchedCount:
    let
      id = w.visionField.touchedIds[ti]
      oldSeats = w.visionField.entries[id].activeSeats
      newSeats = w.visionField.entries[id].nextSeats
    if oldSeats != newSeats:
      let
        added = newSeats and (not oldSeats)
        removed = oldSeats and (not newSeats)
      if added != 0'u64:
        w.applyFootprintAdd(w.visionField.entries[id].cells, added)
      if removed != 0'u64:
        w.applyFootprintRemove(w.visionField.entries[id].cells, removed)
      w.visionField.entries[id].activeSeats = newSeats
      if oldSeats == 0'u64 and newSeats != 0'u64:
        w.visionField.activeIds.add id

  var writeIdx = 0
  for i in 0 ..< w.visionField.activeIds.len:
    let id = w.visionField.activeIds[i]
    if w.visionField.entries[id].touchSerial != serial:
      let removed = w.visionField.entries[id].activeSeats
      if removed != 0'u64:
        w.applyFootprintRemove(w.visionField.entries[id].cells, removed)
        w.visionField.entries[id].activeSeats = 0'u64
    if w.visionField.entries[id].activeSeats != 0'u64:
      w.visionField.activeIds[writeIdx] = id
      inc writeIdx
  w.visionField.activeIds.setLen(writeIdx)

  var bSig = uint64(w.buildings.len) * 0x9e3779b97f4a7c15'u64
  for bi in 0 ..< w.buildings.len:
    let structure = addr w.buildings[bi]
    if structure.state == BuildingComplete and structure.owner >= 0 and
        structure.owner < nPlayers:
      bSig = (bSig * 1099511628211'u64) xor
        (uint64(uint32(structure.id)) or
         (uint64(uint32(structure.owner)) shl 32)) xor
        (uint64(uint16(structure.origin.x)) shl 16) xor
        (uint64(uint16(structure.origin.y)) shl 48) xor
        (uint64(structure.kind.ord) shl 8)

  let
    buildingsMatch = w.visionBuildingValid and
      w.visionBuildingCount == w.buildings.len and
      w.visionBuildingSig == bSig and
      w.visionBuildingBlockerEpoch == w.visionBlockerEpoch
    recipientsMatch = w.visionBuildingRecipientMask == recipientMask
  if not (buildingsMatch and recipientsMatch):
    let bSerial = w.visionField.beginFootprintPass()
    if buildingsMatch:
      for bs in w.visionBuildingSources:
        markFootprintId(bs.fpId, bSerial, recipientMask[bs.owner])
    else:
      w.visionBuildingSources.setLen(0)
      for bi in 0 ..< w.buildings.len:
        let structure = addr w.buildings[bi]
        if structure.owner < 0 or structure.owner >= nPlayers or
            structure.state != BuildingComplete:
          continue
        let radius = BuildingTable[structure.kind].sightTiles
        if radius <= 0:
          continue
        let mask = recipientMask[structure.owner]
        for y in int32(structure.origin.y) ..<
            int32(structure.origin.y) + structure.footprint.depth:
          if y < 0 or y >= side:
            continue
          for x in int32(structure.origin.x) ..<
              int32(structure.origin.x) + structure.footprint.width:
            if x >= 0 and x < side:
              let id = w.visionField.getOrComputeFootprint(
                x, y, radius, 24'i16, w.map.heights, w.visionBlockers
              )
              w.visionBuildingSources.add (id, structure.owner)
              markFootprintId(id, bSerial, mask)
      w.visionBuildingValid = true
      w.visionBuildingCount = w.buildings.len
      w.visionBuildingSig = bSig
      w.visionBuildingBlockerEpoch = w.visionBlockerEpoch
    w.visionBuildingRecipientMask = recipientMask
    for ti in 0 ..< w.visionField.touchedCount:
      let
        id = w.visionField.touchedIds[ti]
        oldSeats = w.visionField.entries[id].activeSeats
        newSeats = w.visionField.entries[id].nextSeats
      if oldSeats != newSeats:
        let
          added = newSeats and (not oldSeats)
          removed = oldSeats and (not newSeats)
        if added != 0'u64:
          w.applyFootprintAdd(w.visionField.entries[id].cells, added)
        if removed != 0'u64:
          w.applyFootprintRemove(w.visionField.entries[id].cells, removed)
        w.visionField.entries[id].activeSeats = newSeats
        if oldSeats == 0'u64 and newSeats != 0'u64:
          w.visionBuildingActiveIds.add id
    var bWriteIdx = 0
    for i in 0 ..< w.visionBuildingActiveIds.len:
      let id = w.visionBuildingActiveIds[i]
      if w.visionField.entries[id].touchSerial != bSerial:
        let removed = w.visionField.entries[id].activeSeats
        if removed != 0'u64:
          w.applyFootprintRemove(w.visionField.entries[id].cells, removed)
          w.visionField.entries[id].activeSeats = 0'u64
      if w.visionField.entries[id].activeSeats != 0'u64:
        w.visionBuildingActiveIds[bWriteIdx] = id
        inc bWriteIdx
    w.visionBuildingActiveIds.setLen(bWriteIdx)

  for entry in visionOccupiedMines:
    let structure = addr w.buildings[entry.mine]
    w.paintOverlayRect(
      entry.mask,
      int32(structure.origin.x),
      int32(structure.origin.y),
      int32(structure.origin.x) + structure.footprint.width - 1,
      int32(structure.origin.y) + structure.footprint.depth - 1
    )

  for reveal in w.rangedReveals:
    if w.tick >= reveal.expiresTick or reveal.recipient < 0 or
        reveal.recipient >= nPlayers:
      continue
    w.paintOverlayRect(
      recipientMask[reveal.recipient],
      max(0'i32, int32(reveal.origin.x) - RangedRevealRadius),
      max(0'i32, int32(reveal.origin.y) - RangedRevealRadius),
      min(side, int32(reveal.origin.x) + reveal.footprint.width + RangedRevealRadius) - 1,
      min(side, int32(reveal.origin.y) + reveal.footprint.depth + RangedRevealRadius) - 1
    )

  for effect in w.spellEffects:
    if effect.kind != DarkVisionSpell or w.tick >= effect.expiresTick or
        effect.owner < 0 or effect.owner >= nPlayers:
      continue
    w.paintOverlayRect(
      recipientMask[effect.owner],
      max(0'i32, int32(effect.origin.x) - DarkVisionRadius),
      max(0'i32, int32(effect.origin.y) - DarkVisionRadius),
      min(side - 1, int32(effect.origin.x) + DarkVisionRadius),
      min(side - 1, int32(effect.origin.y) + DarkVisionRadius)
    )
  if recordSightings:
    w.rememberVisibleTrees()
    w.rememberVisibleMines()
    w.rememberVisibleBuildings()

proc rebuildVision*(w: World) {.measure.} =
  ## Recomputes visibility, reconciling any direct external edits to `w.blocker`.
  w.syncExternalVisionBlockers()
  w.rebuildVisionInternal()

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
      w.rebuildVisionInternal()
      return
  w.rangedReveals.add reveal
  w.rebuildVisionInternal()

proc visible*(w: World, player, x, y: int32): bool {.inline.} =
  ## Returns whether a player can currently see a tile.
  player >= 0 and player < w.players.len and w.map.inGrid(x, y) and
    w.visibleStamp[player][w.map.tileIndex(x, y)] == w.visionGeneration[player]

proc visible*(w: World, player: int32, tile: Tile2): bool {.inline.} =
  w.visible(player, int32(tile.x), int32(tile.y))

proc explored*(w: World, player, x, y: int32): bool {.inline.} =
  ## Returns whether a player has ever seen a tile.
  player >= 0 and player < w.players.len and
    w.map.inGrid(x, y) and w.explored[player][w.map.tileIndex(x, y)] == 1

proc unitVisible*(w: World, player: int32, unit: Unit): bool {.inline.} =
  ## Returns whether a player may observe a unit this tick.
  if unit.isInsideBuilding:
    return false
  if unit.owner == player:
    return true
  if unit.state == UnitDying:
    return false
  w.visible(player, unit.tile)

proc unitVisible*(w: World, player: int32, index: int): bool {.inline.} =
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

proc footprintVisible(w: World, player: int32, origin: Tile2, size: Footprint): bool {.inline.} =
  for y in origin.y.int32 ..< origin.y.int32 + size.depth:
    for x in origin.x.int32 ..< origin.x.int32 + size.width:
      if w.visible(player, x, y):
        return true

proc buildingVisible*(w: World, player: int32, structure: Building): bool {.inline.} =
  ## One visible cell reveals the whole structure.
  structure.owner == player or w.footprintVisible(player, structure.origin, structure.footprint)

iterator siteTiles(w: World, site: BuildingSite): int32 =
  for y in site.origin.y.int32 ..< site.origin.y.int32 + site.size.depth:
    for x in site.origin.x.int32 ..< site.origin.x.int32 + site.size.width:
      yield w.map.tileIndex(x, y)

proc forgetSite(w: World, memory: var BuildingMemory, id: int32) =
  for index in w.siteTiles(memory.sites[id]):
    memory.byTile.del(index)
  memory.sites.del(id)
  inc memory.revision

proc rememberBuilding(w: World, structure: Building) =
  if structure.owner < 0 or structure.state == BuildingDying: return
  for player, memory in w.buildingMemory.mpairs:
    if player == structure.owner or w.visionGeneration[player] == 0 or
        structure.id in memory.sites or
        not w.buildingVisible(player.int32, structure):
      continue
    let site: BuildingSite = (structure.origin, structure.footprint)
    for index in w.siteTiles(site):
      # A revealed footprint also confirms the trees underneath are gone.
      if w.treeMemory[player].unseen.len > 0:
        w.revealTree(w.treeMemory[player], index)
      # Even a partial sighting of a replacement rules out any overlapping ghost.
      let old = memory.byTile.getOrDefault(index)
      if old != NoEntity: w.forgetSite(memory, old)
      memory.byTile[index] = structure.id
    memory.sites[structure.id] = site
    inc memory.revision

proc rememberVisibleBuildings(w: World) =
  ## Reconcile the old footprint, even after the live building has been removed.
  ## Sight of any part of the site is enough to confirm that it is gone.
  var forgotten: seq[int32]
  for player, memory in w.buildingMemory.mpairs:
    forgotten.setLen(0)
    for id, site in memory.sites:
      if w.blocker[w.map.tileIndex(site.origin)] != id and
          w.footprintVisible(player.int32, site.origin, site.size):
        forgotten.add id
    for id in forgotten: w.forgetSite(memory, id)
  for structure in w.buildings:
    w.rememberBuilding(structure)

proc buildingMemoryRevision*(w: World, player: int32): uint64 =
  w.buildingMemory[player].revision

proc rememberVisibleMines(w: World) =
  ## Record sightings after shared vision and temporary reveals, even on
  ## ticks when no policy runs. Never update memory from a script query.
  for slot in 0 ..< w.map.mines.len:
    let index = w.buildingIndex(FirstMineId + int32(slot))
    if index < 0: continue
    let mine = addr w.buildings[index]
    for player, seat in w.players.mpairs:
      if seat.lastMineGold[slot] != mine.goldLeft and
          w.buildingVisible(int32(player), mine[]):
        seat.lastMineGold[slot] = mine.goldLeft

proc knownMineGold*(w: World, player: int32, mine: Building): int32 =
  ## Mine locations are public. Only global spectators and players with
  ## current sight can see the actual remaining stock.
  if mine.kind != GoldMineBuilding or player >= w.players.len:
    return 0
  if player < 0 or w.buildingVisible(player, mine):
    return mine.goldLeft
  let slot = mine.id - FirstMineId
  if slot >= 0 and slot < w.players[player].lastMineGold.len:
    return w.players[player].lastMineGold[slot]

proc buildingExplored*(w: World, player: int32, structure: Building): bool {.inline.} =
  ## Returns whether the player has explored (or currently sees) any tile of `structure`.
  if structure.owner == player:
    return true
  for y in int32(structure.origin.y) ..<
      int32(structure.origin.y) + structure.footprint.depth:
    for x in int32(structure.origin.x) ..<
        int32(structure.origin.x) + structure.footprint.width:
      if w.visible(player, x, y) or w.explored(player, x, y):
        return true
  false

proc rivalOccupant(w: World, player, owner: int32): bool =
  ## Other players without shared vision can have occupants hidden in fog.
  owner >= 0 and owner != player and not w.diplomacy.sharesVision(player, owner)

proc knownBlocker*(w: World, observer, tileIndex: int32): int32 =
  ## A hidden rival structure and an empty tile both fall back to the same
  ## memory. Looking up either must never reveal construction or demolition.
  let blocker = w.blocker[tileIndex]
  if observer < 0 or blocker == TreeBlocker or blocker.isMineId:
    return blocker
  if blocker != NoEntity:
    let index = w.buildingIndex(blocker)
    if index < 0 or not w.rivalOccupant(observer, w.buildings[index].owner) or
        w.buildingVisible(observer, w.buildings[index]):
      return blocker
  if w.treeMemory[observer].unseen.len > 0 and tileIndex in w.treeMemory[observer].unseen:
    return TreeBlocker
  w.buildingMemory[observer].byTile.getOrDefault(tileIndex)

proc knownTileOpen*(w: World, player, x, y: int32): bool {.inline.} =
  ## Use remembered trees and buildings. Units never block this query.
  w.terrainOpen(x, y) and w.knownBlocker(player, w.map.tileIndex(x, y)) == NoEntity

proc knownTileOpen*(w: World, player: int32, tile: Tile2): bool {.inline.} =
  w.knownTileOpen(player, tile.x, tile.y)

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

type MovementPlan = object
  ## Derived scratch for one tick only. Never part of a replay or world clone.
  start, step, goal: FixedVec2
  passing: bool

var
  pathSearches*, pathExpansions*: int
    ## Diagnostics only. Never hashed, never read by the simulation; they
    ## exist so a slow match can be explained rather than guessed at.
  pathWorld: World
  walkWorld: World
  pathIgnoreId: int32
  pathBuildObserver: int32
  pathApproachOrigin: Tile2
  pathApproachFootprint: Footprint
  pathTiles: seq[PathTile]
  trafficGrid: LocalGrid
  softPush: seq[FixedVec2]
  trafficDirections, trafficSteering: seq[FixedVec2]
  movementPlans: seq[MovementPlan]
  spottedTileGen: seq[uint32]
  spottedTileOwners: seq[uint64]
  spottedGen: uint32
  # Complete (uncapped) spatial chunk index for acquireTarget during advanceUnit.
  targetGridActive: bool
  targetGridSide: int32
  targetBucketsPerSide: int32
  targetMaxBuildingSpan: int32
  targetUnitHead: seq[int32]
  targetUnitPrev: seq[int32]
  targetUnitNext: seq[int32]
  targetUnitBucket: seq[int32]
  targetThreats: seq[int32]
  targetBldgHead: seq[int32]
  targetBldgNext: seq[int32]

const TargetBucketShift = 3'i32

proc targetBucketFor(tile: Tile2, side, bucketsPerSide: int32): int32 {.inline.} =
  let
    x = int32(tile.x)
    y = int32(tile.y)
  if x < 0 or y < 0 or x >= side or y >= side:
    return -1'i32
  (y shr TargetBucketShift) * bucketsPerSide + (x shr TargetBucketShift)

proc buildTargetGrid(w: World) =
  let
    side = w.map.side
    bucketsPerSide = (side + (1'i32 shl TargetBucketShift) - 1) shr TargetBucketShift
    numBuckets = int(bucketsPerSide * bucketsPerSide)
  targetGridSide = side
  targetBucketsPerSide = bucketsPerSide
  targetMaxBuildingSpan = 0'i32
  targetUnitHead.setLen(numBuckets)
  targetBldgHead.setLen(numBuckets)
  for i in 0 ..< numBuckets:
    targetUnitHead[i] = -1'i32
    targetBldgHead[i] = -1'i32
  let nUnits = w.units.len
  targetUnitPrev.setLen(nUnits)
  targetUnitNext.setLen(nUnits)
  targetUnitBucket.setLen(nUnits)
  targetThreats.setLen(nUnits)
  for i in 0 ..< nUnits:
    let u {.cursor.} = w.units[i]
    # Defensive priority must see the same intentions before anyone retargets.
    targetThreats[i] = if u.state in {UnitChasing, UnitAttacking}: u.targetId else: NoEntity
    if u.hp <= 0 or u.state == UnitDying or u.isInsideBuilding:
      targetUnitBucket[i] = -1'i32
      targetUnitPrev[i] = -1'i32
      targetUnitNext[i] = -1'i32
      continue
    let b = targetBucketFor(u.tile, side, bucketsPerSide)
    targetUnitBucket[i] = b
    targetUnitPrev[i] = -1'i32
    if b >= 0:
      let oldHead = targetUnitHead[b]
      targetUnitNext[i] = oldHead
      if oldHead >= 0:
        targetUnitPrev[oldHead] = int32(i)
      targetUnitHead[b] = int32(i)
    else:
      targetUnitNext[i] = -1'i32
  let nBldgs = w.buildings.len
  targetBldgNext.setLen(nBldgs)
  for bi in 0 ..< nBldgs:
    let st = addr w.buildings[bi]
    if st.owner < 0 or st.hp <= 0 or st.state == BuildingDying:
      targetBldgNext[bi] = -1'i32
      continue
    let span = max(st.footprint.width - 1, st.footprint.depth - 1)
    if span > targetMaxBuildingSpan:
      targetMaxBuildingSpan = span
    let b = targetBucketFor(st.origin, side, bucketsPerSide)
    if b >= 0:
      targetBldgNext[bi] = targetBldgHead[b]
      targetBldgHead[b] = int32(bi)
    else:
      targetBldgNext[bi] = -1'i32
  targetGridActive = true

proc updateTargetUnitBucket(w: World, index: int32) {.inline.} =
  if not targetGridActive or index < 0 or index >= targetUnitBucket.len.int32:
    return
  let
    u {.cursor.} = w.units[index]
    newB =
      if u.hp > 0 and u.state != UnitDying and not u.isInsideBuilding:
        targetBucketFor(u.tile, targetGridSide, targetBucketsPerSide)
      else:
        -1'i32
    oldB = targetUnitBucket[index]
  if newB == oldB:
    return
  if oldB >= 0:
    let
      prev = targetUnitPrev[index]
      next = targetUnitNext[index]
    if prev >= 0:
      targetUnitNext[prev] = next
    else:
      targetUnitHead[oldB] = next
    if next >= 0:
      targetUnitPrev[next] = prev
  targetUnitBucket[index] = newB
  targetUnitPrev[index] = -1'i32
  if newB >= 0:
    let oldHead = targetUnitHead[newB]
    targetUnitNext[index] = oldHead
    if oldHead >= 0:
      targetUnitPrev[oldHead] = index
    targetUnitHead[newB] = index
  else:
    targetUnitNext[index] = -1'i32

proc lengthAtMost(v: FixedVec2, radius: Fixed): bool {.inline.} =
  ## Exact equivalent of `length(v) <= radius` without integer square root.
  let raw = int64(int32(radius))
  if raw < 0:
    return false
  let limit = raw + 1
  lengthSquared(v) < limit * limit

proc rebuildTrafficGrid(w: World, order: openArray[TickActor]) =
  trafficGrid.reset(w.map.side, w.units.len)
  # Insert at the head in reverse so overfull buckets sample the same fair
  # ordering in every pass this tick.
  for offset in countdown(order.high, 0):
    let i = order[offset].index
    if w.units[i].state notin {UnitDying, UnitInMine, UnitInHall}:
      trafficGrid.insert(i, w.units[i].body.pos, w.units[i].owner)

proc lvdPathWalkable(layer, x, z: int): bool {.nimcall.} =
  ## Routes around static obstacles; local bodies never reserve whole tiles.
  layer == 0 and pathWorld.tileOpen(int32(x), int32(z))

proc inPathApproach(x, z: int32): bool =
  covers(pathApproachOrigin, pathApproachFootprint, x, z)

proc lvdApproachWalkable(layer, x, z: int): bool {.nimcall.} =
  ## Allow the search to terminate inside this footprint. The returned route
  ## ends at the last real tile before it reaches the footprint.
  layer == 0 and (inPathApproach(x.int32, z.int32) or
    lvdPathWalkable(layer, x, z))

proc lvdApproachClearance(first, last: PathTile): bool {.nimcall.} =
  ## A route may enter the target footprint but may never use it as a shortcut.
  let entering = inPathApproach(last.x, last.z)
  if inPathApproach(first.x, first.z): return entering
  if entering or first.x == last.x or first.z == last.z: return true
  pathWorld.tileOpen(first.x, last.z) and pathWorld.tileOpen(last.x, first.z)

proc lvdPathEnterCost(layer, x, z: int): int32 {.nimcall.} =
  ## Extra cost for standing on another unit's tile.
  if layer != 0 or not pathWorld.map.inGrid(int32(x), int32(z)):
    return 0
  let holder = pathWorld.occupancy[pathWorld.map.tileIndex(int32(x), int32(z))]
  if holder == 0 or holder == pathIgnoreId:
    0
  else:
    OccupiedTilePenalty

proc lvdBuildPathWalkable(layer, x, z: int): bool {.nimcall.} =
  ## Do not let an unseen building turn an otherwise reachable plan into a
  ## path failure. Physical movement still checks every step against the map.
  layer == 0 and pathWorld.knownTileOpen(pathBuildObserver, x.int32, z.int32)

proc lvdBuildPathEnterCost(layer, x, z: int): int32 {.nimcall.} =
  let cost = lvdPathEnterCost(layer, x, z)
  if cost == 0 or pathWorld.visible(pathBuildObserver, x.int32, z.int32): return cost
  let holder = pathWorld.occupancy[pathWorld.map.tileIndex(x.int32, z.int32)]
  if not pathWorld.rivalOccupant(pathBuildObserver, pathWorld.unitOwner(holder)): cost else: 0

proc octileDistance*(ax, ay, bx, by: int32): int32 =
  ## Returns the eight-neighbour distance between tiles in path cost units.
  let
    dx = abs(ax - bx)
    dy = abs(ay - by)
  DiagonalCost * min(dx, dy) + OrthogonalCost * (max(dx, dy) - min(dx, dy))

proc miningRouteCost*(w: World, depot, mine: Building, observer = -1'i32): int32 =
  ## Estimates walking distance between the nearest open sides of two sites.
  var
    start, finish = NoTile
    best = int32.high
  for first in footprintPerimeter(depot.origin, depot.footprint):
    if not w.knownTileOpen(observer, first):
      continue
    for second in footprintPerimeter(mine.origin, mine.footprint):
      if not w.knownTileOpen(observer, second):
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
  pathBuildObserver = observer
  let route =
    if observer < 0 and flatTerrainReady(w.map.side, w.map.side):
      let found = fillFlatTilePath(PathQuery(
        startLayer: 0,
        startX: int(start.x),
        startZ: int(start.y),
        finishLayer: 0,
        finishX: int(finish.x),
        finishZ: int(finish.y),
        neighbors: EightNeighbors,
        maxExpansions: MaxPathExpansions,
        orthogonalCost: OrthogonalCost,
        diagonalCost: DiagonalCost
      ), w.map.passable, w.blocker, w.occupancy, NoEntity, 0'i32, pathTiles)
      if not found.complete:
        return -1
      for index in 1 ..< pathTiles.len:
        let
          first = pathTiles[index - 1]
          second = pathTiles[index]
        result += octileDistance(first.x.int32, first.z.int32,
          second.x.int32, second.z.int32)
      return result
    else:
      findTilePath(PathQuery(
        startLayer: 0,
        startX: int(start.x),
        startZ: int(start.y),
        finishLayer: 0,
        finishX: int(finish.x),
        finishZ: int(finish.y),
        neighbors: EightNeighbors,
        walkable: if observer < 0: lvdPathWalkable else: lvdBuildPathWalkable,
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

proc lvdSmoothPath(tiles: seq[PathTile], radius: Fixed,
    walkable: PathWalkable): seq[PathTile] =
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
      if footprintLineClear(first, last, radius, walkable):
        reach = candidate
        break
    result.add tiles[reach]
    anchor = reach

proc findPath(
    w: World, start, goal: Tile2, ignoreId: int32, path: var seq[Tile2],
    preview = false, buildObserver = -1'i32, checkOnly = false,
    approachOrigin = NoTile, approachFootprint = (width: 0'i32, depth: 0'i32)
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
  pathBuildObserver = buildObserver
  let approaching = approachFootprint.width > 0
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
    if buildObserver >= 0:
      query.walkable = lvdBuildPathWalkable
      if not preview: query.enterCost = lvdBuildPathEnterCost
      fillTilePath(query, pathTiles)
    elif approaching:
      pathApproachOrigin = approachOrigin
      pathApproachFootprint = approachFootprint
      if flatTerrainReady(w.map.side, w.map.side):
        fillFlatApproachTilePath(
          query, w.map.passable, w.blocker, w.occupancy,
          ignoreId, (if preview: 0'i32 else: OccupiedTilePenalty),
          approachOrigin.x.int, approachOrigin.y.int,
          approachOrigin.x.int + approachFootprint.width.int,
          approachOrigin.y.int + approachFootprint.depth.int,
          pathTiles
        )
      else:
        query.walkable = lvdApproachWalkable
        if not preview: query.enterCost = lvdPathEnterCost
        query.clearance = lvdApproachClearance
        fillTilePath(query, pathTiles)
    elif flatTerrainReady(w.map.side, w.map.side):
      fillFlatTilePath(query, w.map.passable, w.blocker, w.occupancy,
        ignoreId, (if preview: 0'i32 else: OccupiedTilePenalty), pathTiles)
    else:
      query.walkable = lvdPathWalkable
      if not preview: query.enterCost = lvdPathEnterCost
      fillTilePath(query, pathTiles)
  if not preview: pathExpansions += found.expansions
  if checkOnly: return found.complete
  if approaching:
    # The virtual footprint is useful to terminate the search. The body must
    # stop on the real perimeter tile where it entered the footprint.
    while pathTiles.len > 0 and inPathApproach(pathTiles[^1].x, pathTiles[^1].z):
      pathTiles.setLen(pathTiles.len - 1)
  let radius = if preview: UnitBodyRadius else: w.units[w.unitIndex(ignoreId)].body.radius
  let pulled = lvdSmoothPath(pathTiles, radius,
    if buildObserver >= 0: lvdBuildPathWalkable else: lvdPathWalkable)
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
  unit.knightVelocity = FixedVec2Zero
  unit.hasGoal = false
  unit.blockedEndpointValid = false
  unit.blockedApproachPaused = false
  unit.blockedTicks = 0
  unit.repathCooldown = 0
  unit.rangedRetreatUntil = 0
  unit.clearPath()
  if unit.animation == RunAnimation:
    unit.animation = IdleAnimation

proc holdAttackMoveFallback(unit: Unit) =
  ## Stops retreat movement while preserving the original order and queue.
  unit.knightVelocity = FixedVec2Zero
  unit.hasGoal = false
  unit.blockedEndpointValid = false
  unit.blockedApproachPaused = false
  unit.animation = IdleAnimation
  unit.clearPath()

proc refundBuildCost(w: World, owner: int32, kind: BuildingKind) =
  let stats = BuildingTable[kind]
  w.players[owner].gold += stats.gold
  w.players[owner].wood += stats.wood

proc deferredSourceIndex(side: Player, entityId: int32): int =
  for index, source in side.deferredSources:
    if source.entityId == entityId: return index
  -1

proc deferPurchase(w: World, player, entityId: int32) =
  let
    side = addr w.players[player]
    index = side[].deferredSourceIndex(entityId)
  if index < 0:
    side.deferredSources.add DeferredSource(entityId: entityId, waiting: 1)
  else:
    inc side.deferredSources[index].waiting

proc retireDeferredPurchase(w: World, player, entityId: int32) =
  let
    side = addr w.players[player]
    index = side[].deferredSourceIndex(entityId)
  if index >= 0:
    dec side.deferredSources[index].waiting
    if side.deferredSources[index].waiting == 0:
      side.deferredSources.delete(index)

proc discardProductionQueue(w: World, building: var Building) =
  ## Destroyed sites retire their unpaid funding requests.
  for slot in 0 ..< building.queueLength:
    if building.queueFunding[slot] == TrainingWaiting:
      w.retireDeferredPurchase(building.owner, building.id)
  for _ in building.researchQueue:
    w.retireDeferredPurchase(building.owner, building.id)
  if building.towerUpgradeTarget != NoTowerUpgrade and
      building.towerUpgradeTicks == 0:
    w.retireDeferredPurchase(building.owner, building.id)
    building.towerUpgradeTarget = NoTowerUpgrade
    building.towerUpgradeTotal = 0
  building.researchQueue.setLen(0)
  building.queueLength = 0
  building.queue = default(typeof(building.queue))
  building.queueTickets = default(typeof(building.queueTickets))
  building.queueFunding = default(typeof(building.queueFunding))
  building.repeatTraining = false
  building.trainTicks = 0

proc discardGhostProducer(w: World, id: int32) =
  if id != NoEntity and id in w.ghostProducers:
    w.discardProductionQueue(w.ghostProducers[id])
    w.ghostProducers.del(id)

proc refundBuildPlan(w: World, unit: Unit) =
  ## Returns the cost of an abandoned ghost before a foundation takes ownership.
  if unit.buildPlanPaid:
    w.refundBuildCost(unit.owner, unit.pendingBuildKind)
    unit.buildPlanPaid = false
  elif unit.buildPlanTicket > 0:
    w.retireDeferredPurchase(unit.owner, unit.id)
  w.discardGhostProducer(unit.buildPlanId)
  unit.buildPlanTicket = 0
  unit.buildPlanId = NoEntity

proc removeQueuedBuild(w: World, unit: Unit, slot: int) =
  ## Retires an unpaid build behind other worker orders.
  if unit.orderQueue[slot].buildTicket > 0:
    w.retireDeferredPurchase(unit.owner, unit.id)
  w.discardGhostProducer(unit.orderQueue[slot].buildId)
  unit.orderQueue.delete(slot)

proc discardQueuedOrders(w: World, unit: Unit) =
  ## Removing worker orders also releases their source's requests for funds.
  for order in unit.orderQueue:
    if order.kind == ActionBuild:
      if order.buildTicket > 0: w.retireDeferredPurchase(unit.owner, unit.id)
      w.discardGhostProducer(order.buildId)
  unit.orderQueue.setLen(0)

proc cancelCatapultWindup(w: World, unit: Unit, automaticOnly = false) =
  ## During windup the stone is only a plan. Once released it owns its flight.
  if unit.kind != CatapultUnit or unit.cooldown <= 0: return
  for i, shot in w.projectiles:
    if shot.sourceId == unit.id and shot.kind == SiegeStone and
        shot.impactTick == 0 and (not automaticOnly or shot.automatic):
      w.projectiles.delete(i)
      unit.cooldown = 0
      unit.animation = IdleAnimation
      return

proc cancelSpellWindup(unit: Unit) {.inline.} =
  ## Interruptions discard the pending spell without spending its mana.
  if unit.spellReleaseTick == 0: return
  unit.spellReleaseTick = 0
  unit.pendingSpell = default(SpellKind)
  unit.spellTarget = default(Tile2)

proc cancelAttackWindup(unit: Unit) =
  ## Only unfinished attacks can be discarded. Recovery survives new orders.
  if unit.attackReleaseTick == 0: return
  unit.attackReleaseTick = 0
  unit.windupTarget = NoEntity
  unit.cooldown = 0
  if unit.kind == KnightUnit:
    unit.mountedAttackTick = -1
    unit.mountedAttackTarget = NoEntity
  if unit.animation in {AttackAnimation, AttackAlternateAnimation}:
    unit.animation = IdleAnimation

proc clearOrder(w: World, unit: Unit, failed: bool, keepPath = false,
    keepMomentum = false) =
  ## Drops whatever the unit was doing and returns it to idle.
  unit.cancelAttackWindup()
  unit.cancelSpellWindup()
  w.cancelCatapultWindup(unit)
  w.refundBuildPlan(unit)
  if not keepMomentum:
    unit.knightVelocity = FixedVec2Zero
  unit.state = UnitIdle
  unit.hasGoal = false
  unit.blockedEndpointValid = false
  unit.blockedApproachPaused = false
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
  unit.laneWaypoint = NoTile
  unit.blockedTicks = 0
  unit.animation = IdleAnimation
  if not keepPath:
    unit.clearPath()
  if failed:
    unit.orderFailed = true

proc requestPath(w: World, index: int32) =
  ## Keeps each unit's latest goal at its existing place in its owner's queue.
  let unit = w.units[index]
  if unit.repathCooldown > 0 or not unit.hasGoal or unit.blockedApproachPaused:
    return
  for request in w.pathQueues[unit.owner].mitems:
    if request.unitId == unit.id:
      request.goal = unit.goal
      return
  w.pathQueues[unit.owner].add PathRequest(unitId: unit.id, goal: unit.goal)

proc legalGoalOffset*(
    w: World, unit: Unit, goal: Tile2, offset: FixedVec2, observer = -1'i32
): FixedVec2 =
  ## Keeps precise clicks when possible, fitting wall-adjacent goals to the body.
  if not w.knownTileOpen(observer, goal):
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
          if not w.knownTileOpen(observer, corner.x, corner.z):
            open = false
      let distance = lengthSquared(candidate - offset)
      if open and distance < best:
        best = distance
        result = candidate

proc retargetRoute(w: World, unit: Unit): bool

proc setGoal(w: World, index: int32, goal: Tile2,
    offset = FixedVec2Zero, search = true, keepPath = false) =
  ## Points a unit at a destination and queues a search if its route is unknown.
  let
    unit = w.units[index]
    retargeting = keepPath and unit.goal == goal
  unit.goal = goal
  unit.blockedEndpointValid = false
  unit.blockedApproachPaused = false
  unit.goalOffset = w.legalGoalOffset(unit, goal, offset)
  unit.hasGoal = true
  unit.blockedTicks = 0
  unit.repathCooldown = 0
  if not keepPath:
    unit.clearPath()
  if search and retargeting and w.retargetRoute(unit):
    # The reused route supersedes any replacement that is still queued.
    for slot, request in w.pathQueues[unit.owner]:
      if request.unitId == unit.id:
        w.pathQueues[unit.owner].delete(slot)
        break
  elif search:
    w.requestPath(index)

proc recoverTreeApproach(w: World, index: int32): bool =
  ## Flood only reachable ground, bounded like an ordinary path search. A
  ## geometric nearest ring tile can be on the wrong side of a wall/crowd.
  ## Occupants are walls here, including moving traffic; retry later if needed.
  let
    unit {.cursor.} = w.units[index]
    side = w.map.side
    minY = w.map.topRow
    maxY = minY + w.map.height
    cells = w.map.passable.len
  if w.treeRecoverySeen.len != cells:
    w.treeRecoverySeen = newSeq[uint32](cells)
    w.treeRecoveryClaimed = newSeq[uint32](cells)
    w.treeRecoveryGen = 0'u32
  inc w.treeRecoveryGen
  if w.treeRecoveryGen == 0'u32:
    if cells > 0:
      zeroMem(w.treeRecoverySeen[0].addr, cells * sizeof(uint32))
      zeroMem(w.treeRecoveryClaimed[0].addr, cells * sizeof(uint32))
    w.treeRecoveryGen = 1'u32
  let
    gen = w.treeRecoveryGen
    passable = addr w.map.passable
    blocker = addr w.blocker
    occ = addr w.occupancy
    seen = addr w.treeRecoverySeen
    claimed = addr w.treeRecoveryClaimed
    hasExplored = unit.owner >= 0 and unit.owner < w.players.len
    explored = if hasExplored: addr w.explored[unit.owner] else: nil
  for i in 0 ..< w.units.len:
    let other {.cursor.} = w.units[i]
    if other.id == unit.id or other.state == UnitDying:
      continue
    if other.hasGoal and w.map.inGrid(other.goal):
      claimed[][int32(other.goal.y) * side + int32(other.goal.x)] = gen
  if w.treeRecoveryFrontier.len < MaxPathExpansions:
    w.treeRecoveryFrontier.setLen(MaxPathExpansions)
  w.treeRecoveryFrontier[0] = unit.tile
  var
    head = 0
    tail = 1
    fallbackTree, fallbackGoal = NoTile
    fallbackTreeIndex = -1'i32
    bestDistance = int64.high
  let
    targetTreeAlive = w.map.inGrid(unit.targetTile) and
      w.knownTreeWood(unit.owner, w.map.tileIndex(unit.targetTile)) > 0
  seen[][int32(unit.tile.y) * side + int32(unit.tile.x)] = gen
  template tileFreeIdx(idx: int32): bool =
    passable[][idx] == 1'u8 and blocker[][idx] == 0'i32 and occ[][idx] == 0'i32
  template pushNeighbor(nx, ny, nIdx: int32) =
    if seen[][nIdx] != gen:
      seen[][nIdx] = gen
      if tail >= w.treeRecoveryFrontier.len:
        w.treeRecoveryFrontier.setLen(w.treeRecoveryFrontier.len * 2)
      w.treeRecoveryFrontier[tail] = tile2(nx, ny)
      inc tail
  while head < tail and head < MaxPathExpansions:
    let
      tile = w.treeRecoveryFrontier[head]
      tx = int32(tile.x)
      ty = int32(tile.y)
      tileIdx = ty * side + tx
    inc head
    if claimed[][tileIdx] != gen:
      if targetTreeAlive and tileDistance(tile, unit.targetTile) == 1:
        w.setGoal(index, tile)
        return true
      # A blocked route may change the current tree, never the grove center.
      # Only known reachable trees qualify as congestion fallbacks.
      if hasExplored:
        let
          y0 = max(minY, ty - 1)
          y1 = min(maxY - 1, ty + 1)
          x0 = max(0'i32, tx - 1)
          x1 = min(side - 1, tx + 1)
        for y in y0 .. y1:
          let row = y * side
          for x in x0 .. x1:
            let candIdx = row + x
            if explored[][candIdx] != 1'u8 or w.knownTreeWood(unit.owner, candIdx) <= 0:
              continue
            let
              candidate = tile2(x, y)
              distance = tileDistanceSquared(unit.harvestCenter, candidate)
            if distance < bestDistance or (distance == bestDistance and
                candIdx < fallbackTreeIndex):
              bestDistance = distance
              fallbackTree = candidate
              fallbackTreeIndex = candIdx
              fallbackGoal = tile
    let
      hasN = ty > minY
      hasS = ty < maxY - 1
      hasW = tx > 0
      hasE = tx < side - 1
      freeN = hasN and tileFreeIdx(tileIdx - side)
      freeS = hasS and tileFreeIdx(tileIdx + side)
      freeW = hasW and tileFreeIdx(tileIdx - 1)
      freeE = hasE and tileFreeIdx(tileIdx + 1)
    # Exact push order matches nested `dy in -1..1`, `dx in -1..1`.
    if freeN:
      let northIdx = tileIdx - side
      if freeW and tileFreeIdx(northIdx - 1):
        pushNeighbor(tx - 1, ty - 1, northIdx - 1)
      pushNeighbor(tx, ty - 1, northIdx)
      if freeE and tileFreeIdx(northIdx + 1):
        pushNeighbor(tx + 1, ty - 1, northIdx + 1)
    if freeW:
      pushNeighbor(tx - 1, ty, tileIdx - 1)
    if freeE:
      pushNeighbor(tx + 1, ty, tileIdx + 1)
    if freeS:
      let southIdx = tileIdx + side
      if freeW and tileFreeIdx(southIdx - 1):
        pushNeighbor(tx - 1, ty + 1, southIdx - 1)
      pushNeighbor(tx, ty + 1, southIdx)
      if freeE and tileFreeIdx(southIdx + 1):
        pushNeighbor(tx + 1, ty + 1, southIdx + 1)
  if fallbackTree != NoTile:
    unit.targetTile = fallbackTree
    w.setGoal(index, fallbackGoal)
    return true
  false

proc footprintGoal(w: World, index: int32, origin: Tile2,
    size: Footprint, fromTile = NoTile): bool =
  ## Points a unit at the ring around a footprint. Returns false, and drops
  ## the order, when nothing around it can be stood on.
  let refTile = if w.map.inGrid(fromTile): fromTile else: w.units[index].tile
  let approach = w.approachTile(
    origin, size, refTile, w.units[index].id
  )
  if not w.map.inGrid(approach):
    w.clearOrder(w.units[index], true)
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
  ## A stable spatial tie-break keeps a round trip on the same route.
  result = NoEntity
  var best = int32.high
  var bestRank = uint64.high
  for bi in 0 ..< w.buildings.len:
    let structure = addr w.buildings[bi]
    if structure.owner != player or structure.hp <= 0 or
        structure.state != BuildingComplete:
      continue
    let stats = addr BuildingTable[structure.kind]
    if (wantWood and not stats.dropOffWood) or
        (not wantWood and not stats.dropOffGold):
      continue
    let distance = tileDistance(origin, structure.origin)
    if distance > best: continue
    let rank = w.fairRank(structure.origin.x, structure.origin.y, periodic = false)
    if distance < best or rank < bestRank:
      best = distance
      bestRank = rank
      result = structure.id

proc nearestTree*(w: World, origin: Tile2, player = -1'i32): int32 =
  ## Finds the closest known tree by distance, breaking ties by tile index.
  result = -1
  if not w.map.inGrid(origin): return
  var bestDistance = int64.high
  template consider(x, y: int32) =
    ## Examines one perimeter tile without revisiting the ring interior.
    if w.map.inGrid(x, y):
      let candidate = w.map.tileIndex(x, y)
      if w.knownTreeWood(player, candidate) > 0:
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
    w.setVisionBlocker(index, index mod w.map.side, index div w.map.side, 0)
    inc w.pathTerrainRevision
  w.terrainEdits.add TileEdit(tick: w.tick, index: index)

proc occupyFootprint(w: World, origin: Tile2, size: Footprint, id: int32) =
  ## Claims every tile of a footprint for a structure.
  inc w.pathTerrainRevision
  for y in int32(origin.y) ..< int32(origin.y) + size.depth:
    for x in int32(origin.x) ..< int32(origin.x) + size.width:
      if w.map.inGrid(x, y):
        w.setVisionBlocker(w.map.tileIndex(x, y), x, y, id)

proc releaseFootprint(w: World, origin: Tile2, size: Footprint) =
  ## Releases every tile of a footprint.
  let id = w.blocker[w.map.tileIndex(origin)]
  for player, memory in w.buildingMemory.mpairs:
    if id in memory.sites and w.footprintVisible(player.int32, origin, size):
      w.forgetSite(memory, id)
  inc w.pathTerrainRevision
  for y in int32(origin.y) ..< int32(origin.y) + size.depth:
    for x in int32(origin.x) ..< int32(origin.x) + size.width:
      if w.map.inGrid(x, y):
        w.setVisionBlocker(w.map.tileIndex(x, y), x, y, 0)

proc tileCenter(tile: Tile2): FixedVec2 {.inline.} =
  ## Returns the tile-space centre of one cell.
  fixedVec2(
    fixed(int32(tile.x)) + FixedHalf,
    fixed(int32(tile.y)) + FixedHalf
  )

proc previewPath*(w: World, start, goal: Tile2, observer = -1'i32): seq[Tile2] =
  ## Uses the normal terrain and smoothing rules without predicting future traffic.
  if start == goal: return
  if w.knownTileOpen(observer, start) and w.knownTileOpen(observer, goal):
    installImmutableLayers(w.map.terrain)
    pathWorld = w
    pathBuildObserver = observer
    if footprintLineClear(tileCenter(start), tileCenter(goal),
        UnitBodyRadius, lvdBuildPathWalkable):
      return @[start, goal]
  discard w.findPath(start, goal, NoEntity, result, preview = true,
    buildObserver = observer)

proc returnFromAutoAttack(w: World, index: int32): bool =
  ## Ends automatic combat with ordinary movement back to the saved position.
  let unit = w.units[index]
  if not unit.autoAttacking or unit.state notin {UnitChasing, UnitAttacking}:
    return false
  let
    origin = unit.autoAttackOrigin
    destination = tile2(whole(origin.x), whole(origin.y))
  w.clearOrder(unit, false)
  if not unit.standGround and length(unit.body.pos - origin) > FixedFineArrive:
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
  unit.knightVelocity = FixedVec2Zero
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

proc activeBuilderFor*(w: World, structure: Building): int32 =
  ## A remembered identifier alone does not own a site: the live assignment does.
  let index = w.unitIndex(structure.builderId)
  if index < 0: return -1
  let unit = w.units[index]
  if unit.hp <= 0 or unit.owner != structure.owner or unit.kind != PeonUnit or
      unit.targetId != structure.id or unit.state notin {UnitToBuild, UnitBuilding}:
    return -1
  index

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

proc recordOccupant(w: World, unit: Unit): int32 {.inline, discardable.} =
  ## Multiple soft bodies may share a tile. Use its closest body as the
  ## occupancy hint. Return a displaced body for a possible change of
  ## occupant after deaths and resource admissions.
  let
    index = w.map.tileIndex(unit.tile)
    id = w.occupancy[index]
  if id != NoEntity:
    let
      peer = w.units[w.unitIndex(id)]
      center = tileCenter(unit.tile)
      distance = lengthSquared(unit.body.pos - center)
      other = lengthSquared(peer.body.pos - center)
    if distance > other: return unit.id
    if distance == other:
      if unit.body.pos == peer.body.pos:
        if w.fairRank(unit.id, index) >= w.fairRank(peer.id, index): return unit.id
      elif w.fairRank(unit.body.pos.x.int32, unit.body.pos.y.int32) >=
          w.fairRank(peer.body.pos.x.int32, peer.body.pos.y.int32):
        return unit.id
  w.occupancy[index] = unit.id
  id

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
    unit.knightVelocity = FixedVec2Zero
    unit.blockedEndpointValid = false
    unit.blockedApproachPaused = false
    unit.blockedTicks = 0
    unit.repathCooldown = 0
    if unit.hasGoal: w.requestPath(i.int32)
  if moved:
    for cell in w.occupancy.mitems: cell = 0
    for unit in w.units:
      if unit.state in {UnitDying, UnitInMine, UnitInHall} or not w.map.inGrid(unit.tile):
        continue
      w.recordOccupant(unit)

## Spawning

proc scanRank(w: World, x2, y2: int32, atBirth: bool): uint64 =
  ## Stagger scans by mirrored position instead of entity creation order.
  ## Battle Map opponents rotate about their lane's middle row.
  let dx = abs(x2 - w.map.side)
  var dy = abs(y2 - w.map.side)
  if w.map.settings.layout == NvnLayout:
    let pitch = w.map.height div max(1'i32, w.players.len.int32 div 2)
    dy = abs((y2 - 2 * w.map.topRow) mod (2 * pitch) - 2 * (pitch div 2) - 1)
  w.fairRank(dx, dy, periodic = atBirth)

proc registerUnit(w: World, unit: Unit) =
  ## Appends a unit, keeping `units` ascending by identifier.
  let slot = unit.id - FirstUnitId
  while w.unitSlot.len <= slot:
    w.unitSlot.add(-1)
  w.unitSlot[slot] = int32(w.units.len)
  w.units.add unit
  w.occupancy[w.map.tileIndex(unit.tile)] = unit.id

proc defaultStances(unit: Unit) =
  ## Newly spawned and abandoned forces both defend themselves automatically.
  unit.holdFire = false
  unit.standGround = false
  unit.autoHeal = unit.kind == ClericUnit
  unit.autoRaise = unit.kind == ClericUnit
  unit.fireOnMove = unit.kind in {ArcherUnit, KnightUnit}
  unit.selfPreservation = unit.kind.canDodgeCatapultShots

proc spawnUnit*(w: World, owner: int32, kind: UnitKind,
    tile: Tile2): int32 =
  ## Creates one unit on a free tile and returns its identifier.
  ##
  ## Training and match setup charge food when they put units on the map.
  result = w.nextUnitId
  inc w.nextUnitId
  let unit = Unit(
    id: result,
    owner: owner,
    kind: kind,
    acquirePhase: uint8(w.scanRank(2 * tile.x.int32 + 1, 2 * tile.y.int32 + 1,
      atBirth = true) mod AcquireStagger.uint64),
    tile: tile,
    fromTile: tile,
    facingY: 1,
    hp: unitOf(owner, kind).hp,
    mana: (if isCaster(kind): CasterStartingMana
      elif isSummon(kind): CasterMaxMana else: 0),
    state: UnitIdle,
    mountedAttackTick: -1,
    mountedAttackTarget: NoEntity,
    targetId: NoEntity,
    sourceId: NoEntity,
    targetTile: NoTile,
    harvestCenter: NoTile,
    laneWaypoint: NoTile,
    goal: tile,
    attackMoveGoal: NoTile,
    pathGoal: NoTile,
    animation: IdleAnimation,
    body: bindBody(tile, 0, 1)
  )
  unit.defaultStances()
  w.registerUnit(unit)

proc registerBuilding*(w: World, structure: Building) =
  ## Inserts a foundation in ID order even if an earlier blueprint starts late.
  let slot = w.buildingKey(structure.id)
  while w.buildingSlot.len <= slot:
    w.buildingSlot.add(-1)
  var index = w.buildings.len
  while index > 0 and w.buildings[index - 1].id > structure.id:
    dec index
  if index == w.buildings.len:
    w.buildingSlot[slot] = index.int32
    w.buildings.add structure
  else:
    w.buildings.insert(structure, index)
    for shifted in index ..< w.buildings.len:
      w.buildingSlot[w.buildingKey(w.buildings[shifted].id)] = shifted.int32
  w.occupyFootprint(structure.origin, structure.footprint, structure.id)
  w.rememberBuilding(structure)

proc recomputeFoodCap(w: World, player: int32) =
  ## Recounts supply from completed structures.
  var cap = 0'i32
  for bi in 0 ..< w.buildings.len:
    let structure = addr w.buildings[bi]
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
  w.refundBuildPlan(w.units[index])
  w.discardQueuedOrders(w.units[index])
  w.units[index].cancelAttackWindup()
  w.units[index].cancelSpellWindup()
  w.cancelCatapultWindup(w.units[index])
  w.units[index].state = UnitDying
  w.units[index].knightVelocity = FixedVec2Zero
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
  for bi in 0 ..< w.buildings.len:
    let structure = addr w.buildings[bi]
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
  ## Starts a structure's collapse and clears its production.
  let owner = w.buildings[index].owner
  w.buildings[index].state = BuildingDying
  w.buildings[index].deathTicks = RubbleTicks
  w.buildings[index].clearResearch()
  w.buildings[index].clearTowerUpgrade()
  inc w.players[owner].buildingsLost
  w.discardProductionQueue(w.buildings[index])
  let builder = w.buildings[index].builderId
  if builder != NoEntity:
    let builderIndex = w.unitIndex(builder)
    if builderIndex >= 0 and w.units[builderIndex].state == UnitBuilding and
        w.units[builderIndex].targetId == w.buildings[index].id:
      w.clearOrder(w.units[builderIndex], true)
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
  w.discardQueuedOrders(unit)
  w.clearOrder(unit, false)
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

proc beginCombatPhase(w: World) =
  ## No hit, including early spell damage, can deny another actor its turn.
  w.hits.setLen(0)
  w.collectingHits = true

proc resolveCombatPhase(w: World)

proc recordHit(w: World, id, amount, attacker: int32, origin: Tile2,
    friendlyFire = false, meleeSource = NoEntity, slowRider = false) =
  ## Check eligibility at impact. A worker entering a mine later in the tick
  ## keeps the hit it already took outside.
  # Even a stone already in flight must spare a new hostile teammate.
  if attacker >= 0 and (not friendlyFire or w.diplomacy.onHostileTeam(attacker)) and
      not w.entityHostile(attacker, id):
    return
  if id.isUnitId:
    let index = w.unitIndex(id)
    if index < 0 or w.units[index].state == UnitDying or
        w.units[index].isInsideBuilding:
      return
    if amount > 0 and w.units[index].hp > 0:
      w.recordDamageEvent(w.units[index].owner, attacker, w.units[index].tile)
  else:
    let index = w.buildingIndex(id)
    if index < 0 or w.buildings[index].owner < 0 or
        w.buildings[index].state == BuildingDying:
      return
    if amount > 0 and w.buildings[index].hp > 0:
      let structure = w.buildings[index]
      w.recordDamageEvent(structure.owner, attacker, tile2(
        structure.origin.x.int32 + (structure.footprint.width - 1) div 2,
        structure.origin.y.int32 + (structure.footprint.depth - 1) div 2))
  w.hits.add CombatHit(target: id, amount: amount, attacker: attacker,
    origin: origin, meleeSource: meleeSource, slowRider: slowRider)
  if not w.collectingHits: w.resolveCombatPhase()

proc damageEntity*(w: World, id, amount: int32, attacker = -1'i32,
    origin = NoTile, friendlyFire = false) =
  ## Scripted changes between ticks take effect immediately.
  w.recordHit(id, amount, attacker, origin, friendlyFire)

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

proc rangedUnitRadius*(rangeTiles: int32): Fixed {.inline.} =
  ## Preserve the straight-line extent of the old range measured from a tile.
  fixed(rangeTiles) + FixedHalf

proc squaredRadius(radius: Fixed): int64 {.inline.} =
  int64(radius) * int64(radius)

proc catapultSplashContains*(center, position: FixedVec2): bool {.inline.} =
  ## A unit's center must be on or inside the locked blast circle to take damage.
  targetDistanceSquared(center, position) <= squaredRadius(CatapultSplashRadius)

proc crossesDodgeBuffer(start, finish, center: FixedVec2): bool =
  ## Check whether resuming the order would give up the dodge clearance.
  let
    leg = finish - start
    direction = normalize(leg)
    along = dot(center - start, direction)
    closest = if along <= FixedZero: start
      elif along >= length(leg): finish
      else: start + direction * along
  targetDistanceSquared(center, closest) <= squaredRadius(CatapultDodgeRadius)

proc projectileTarget(w: World, target: int32): FixedVec2 =
  ## Uses unit centers and building centers as exact projectile aim points.
  if target.isUnitId:
    return w.units[w.unitIndex(target)].body.pos
  let building = w.buildings[w.buildingIndex(target)]
  fixedVec2(fixed(building.origin.x.int32) + fixed(building.footprint.width) * FixedHalf,
    fixed(building.origin.y.int32) + fixed(building.footprint.depth) * FixedHalf)

proc outsideCatapultMinimum(unit: Unit, point: FixedVec2): bool =
  ## The firing dead zone uses the actual landing point, including subtiles.
  unit.kind != CatapultUnit or targetDistanceSquared(unit.body.pos, point) >=
    squaredRadius(fixed(CatapultMinRangeTiles))

proc friendlyInStoneSplash(w: World, owner: int32, point: FixedVec2): bool =
  ## Check exposed friendlies against the same circle used at impact.
  for other in w.units:
    if other.hp > 0 and other.state != UnitDying and
        not other.isInsideBuilding and
        (other.owner == owner or w.diplomacy.sharesVision(owner, other.owner)) and
        catapultSplashContains(point, other.body.pos):
      return true

proc targetInAttackRange*(unit, target: Unit, rangeTiles: int32): bool =
  ## Soldiers and ranged units use physical reach. Other melee uses adjacent tiles.
  if not unit.outsideCatapultMinimum(target.body.pos): return false
  if unit.kind == SoldierUnit:
    targetDistanceSquared(unit.body.pos, target.body.pos) <= squaredRadius(SoldierSwordReach)
  elif rangeTiles <= 1:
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

type TargetPriority = enum
  MilitaryTarget, WorkerTarget, TowerTarget, OtherBuildingTarget

proc targetPriority(kind: UnitKind): TargetPriority =
  if kind == PeonUnit: WorkerTarget else: MilitaryTarget

proc targetPriority(kind: BuildingKind): TargetPriority =
  if kind == TowerBuilding: TowerTarget else: OtherBuildingTarget

proc winsTargetTie(w: World, origin: FixedVec2, candidate, incumbent: int32,
    current = NoEntity): bool =
  ## Keep an equally good lock. For new ties, rotate both offsets with the
  ## shooter so mirrored encounters make the same relative choice. Never
  ## advance the combat RNG, including in read-only tower previews.
  if incumbent == NoEntity or candidate == current: return true
  if incumbent == current: return false
  let
    center = fixed(w.map.side) * FixedHalf
    reverse = origin.x > center or (origin.x == center and origin.y > center)
    a = w.projectileTarget(candidate) - origin
    b = w.projectileTarget(incumbent) - origin
  if a == b:
    # Bodies can overlap exactly. Even here do not prefer the oldest ID.
    return w.fairRank(candidate, 0, periodic = false) <
      w.fairRank(incumbent, 0, periodic = false)
  let
    first = if reverse: -a else: a
    second = if reverse: -b else: b
  w.fairRank(int32(first.x), int32(first.y), periodic = false) <
    w.fairRank(int32(second.x), int32(second.y), periodic = false)

proc acquireTarget(w: World, unit: Unit, defend = false,
    inRangeOnly = false): int32 =
  ## Rank eligible targets by class, then favor shots in reach within each class.
  result = NoEntity
  if unit.holdFire: return
  let
    stats = unitOf(unit.owner, unit.kind)
    sight = stats.sightTiles
    home = tile2(whole(unit.autoAttackOrigin.x), whole(unit.autoAttackOrigin.y))
    requireRange = unit.standGround or inRangeOnly or unit.kind == ClericUnit
    # Ranged units leave a building to close a short gap to a unit. Beyond
    # that distance the visible unit is still a fallback if no building qualifies.
    pursuitSquared = if stats.rangeTiles > 1:
      squaredRadius(rangedUnitRadius(stats.rangeTiles) * FixedFiveQuarters)
      else: int64.high
  var warMask = 0'u64
  for p in 0'i32 ..< int32(w.players.len):
    if w.atWar(unit.owner, p):
      warMask = warMask or (1'u64 shl p)
  if warMask == 0'u64:
    return
  let useGrid = targetGridActive and targetGridSide == w.map.side and
    targetUnitBucket.len == w.units.len and targetBldgNext.len == w.buildings.len
  var bestUnit = (true, TargetPriority.high, true, int32.high, int64.high)
  template considerUnit(other: Unit, slot: int) =
    if other.owner >= 0 and (warMask and (1'u64 shl other.owner)) != 0'u64 and
        other.hp > 0 and other.state != UnitDying and not other.isInsideBuilding:
      let distance = tileDistance(unit.tile, other.tile)
      if distance <= sight and w.visible(unit.owner, other.tile) and
          (not unit.autoAttacking or tileDistance(home, other.tile) <= sight) and
          (unit.kind != CatapultUnit or
            (unit.outsideCatapultMinimum(other.body.pos) and
              not w.friendlyInStoneSplash(unit.owner, other.body.pos))):
        let
          bodyDistance = targetDistanceSquared(unit.body.pos, other.body.pos)
          inRange = unit.targetInAttackRange(other, stats.rangeTiles)
        if not requireRange or inRange:
          let
            threat = defend and (if useGrid:
              targetThreats[slot] == unit.id
            else:
              other.targetId == unit.id and other.state in {UnitChasing, UnitAttacking})
            focus = if unit.attackMove and inRange: other.hp else: int32(not threat)
            proximity = if unit.attackMove: bodyDistance else: distance.int64
            rank = (bodyDistance > pursuitSquared, other.kind.targetPriority,
              not inRange, focus, proximity)
          if rank < bestUnit or (rank == bestUnit and
              w.winsTargetTie(unit.body.pos, other.id, result, unit.targetId)):
            bestUnit = rank
            result = other.id

  if useGrid:
    let
      ux = int32(unit.tile.x)
      uy = int32(unit.tile.y)
      bx0 = max(0'i32, (ux - sight) shr TargetBucketShift)
      bx1 = min(targetBucketsPerSide - 1, (ux + sight) shr TargetBucketShift)
      by0 = max(0'i32, (uy - sight) shr TargetBucketShift)
      by1 = min(targetBucketsPerSide - 1, (uy + sight) shr TargetBucketShift)
    for by in by0 .. by1:
      let row = by * targetBucketsPerSide
      for bx in bx0 .. bx1:
        var idx = targetUnitHead[row + bx]
        while idx >= 0:
          let other {.cursor.} = w.units[idx]
          considerUnit(other, idx.int)
          idx = targetUnitNext[idx]
  else:
    for oi in 0 ..< w.units.len:
      let other {.cursor.} = w.units[oi]
      considerUnit(other, oi)
  if not bestUnit[0]: return
  var bestBuilding = (TargetPriority.high, int64.high)
  template considerBuilding(structure: ptr Building) =
    if structure.owner >= 0 and (warMask and (1'u64 shl structure.owner)) != 0'u64 and
        structure.hp > 0 and structure.state != BuildingDying:
      let distance = w.footprintDistance(unit.tile, structure[])
      if distance <= sight and w.buildingVisible(unit.owner, structure[]) and
          (not requireRange or
            w.targetInAttackRange(unit, structure.id, stats.rangeTiles)) and
          (not unit.autoAttacking or w.footprintDistance(home, structure[]) <= sight):
        var catapultOk = true
        if unit.kind == CatapultUnit:
          let aim = w.projectileTarget(structure.id)
          if not unit.outsideCatapultMinimum(aim) or
              w.friendlyInStoneSplash(unit.owner, aim):
            catapultOk = false
        if catapultOk:
          let proximity =
            if unit.attackMove:
              footprintDistanceSquared(unit.body.pos, structure[])
            else:
              distance.int64
          let rank = (structure.kind.targetPriority, proximity)
          if rank < bestBuilding or (rank == bestBuilding and
              w.winsTargetTie(unit.body.pos, structure.id, result, unit.targetId)):
            bestBuilding = rank
            result = structure.id

  if useGrid:
    let
      ux = int32(unit.tile.x)
      uy = int32(unit.tile.y)
      bx0 = max(0'i32, (ux - sight - targetMaxBuildingSpan) shr TargetBucketShift)
      bx1 = min(targetBucketsPerSide - 1, (ux + sight) shr TargetBucketShift)
      by0 = max(0'i32, (uy - sight - targetMaxBuildingSpan) shr TargetBucketShift)
      by1 = min(targetBucketsPerSide - 1, (uy + sight) shr TargetBucketShift)
    for by in by0 .. by1:
      let row = by * targetBucketsPerSide
      for bx in bx0 .. bx1:
        var bi = targetBldgHead[row + bx]
        while bi >= 0:
          let structure = addr w.buildings[bi]
          considerBuilding(structure)
          bi = targetBldgNext[bi]
  else:
    for bi in 0 ..< w.buildings.len:
      let structure = addr w.buildings[bi]
      considerBuilding(structure)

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
  if unit.hasBuildPlan:
    # Waypoint shortcuts use builder sight too. Physical steps still test the
    # true obstacles in bodySegmentOpen, including anything newly discovered.
    installImmutableLayers(w.map.terrain)
    pathWorld = w
    pathBuildObserver = unit.owner
    return footprintLineClear(unit.body.pos, finish, unit.body.radius, lvdBuildPathWalkable)
  w.routeSegmentOpen(unit.body.pos, finish, unit.body.radius)

proc slowedBySoldier(w: World, unit: Unit): bool {.inline.} =
  unit.kind == KnightUnit and w.tick < unit.soldierSlowUntil

proc moveSpeed(w: World, unit: Unit): Fixed =
  ## Keep research and the contact slow in fixed-point tile speed.
  let speed = w.unitMoveSpeed(unit.owner, unit.kind,
    unit.carryGold > 0 or unit.carryWood > 0)
  if w.slowedBySoldier(unit):
    speed * SoldierContactRiderSpeedPercent / 100'i32
  else:
    speed

proc applySoldierContactSlow(w: World, rider: Unit) =
  ## Solid enemies stop just short of overlap. Allow one mounted step of
  ## clearance so physical contact can slow a Rider even without intersection.
  if not trafficGrid.onlyOwner(rider.owner):
    for index in trafficGrid.neighbors(rider.body.pos):
      let soldier = w.units[index]
      if soldier.kind != SoldierUnit or soldier.hp <= 0 or
          soldier.state == UnitDying or soldier.isInsideBuilding or
          not w.atWar(rider.owner, soldier.owner):
        continue
      let contact = rider.body.radius + soldier.body.radius + KnightFastestSpeed
      if targetDistanceSquared(rider.body.pos, soldier.body.pos) <= squaredRadius(contact):
        rider.soldierSlowUntil = w.tick + SoldierContactSlowTicks
        break
  if w.slowedBySoldier(rider):
    let
      limit = w.moveSpeed(rider)
      speed = length(rider.knightVelocity)
    if speed > limit:
      rider.knightVelocity *= limit / speed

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

proc retargetRoute(w: World, unit: Unit): bool =
  ## Reuses a complete tile route by replacing only its exact final point.
  let last = unit.path.high
  if last < 1 or unit.pathGoal != unit.goal or unit.path[last] != unit.goal or
      unit.pathIndex > last.int32 or not w.tileOpen(unit.goal):
    return false
  let approach =
    if unit.pathIndex == last.int32: unit.body.pos
    else: tileCenter(unit.path[last - 1])
  if not w.routeSegmentOpen(approach, unit.waypointPosition(unit.goal), unit.body.radius):
    return false
  unit.pathOffset = unit.goalOffset
  unit.pathEndsAtOffset = unit.goalOffset != FixedVec2Zero
  true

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

proc arrivedAt(unit: Unit, tile: Tile2): bool {.inline.} =
  ## Keeps fractional destinations precise while allowing broad path turns.
  let radius =
    if unit.hasGoal and tile == unit.goal:
      if unit.goalOffset != FixedVec2Zero or
          (unit.autoAttacking and unit.state == UnitMoving): FixedFineArrive
      else: FixedGoalArrive
    else:
      PathArrive
  lengthAtMost(unit.waypointPosition(tile) - unit.body.pos, radius)

proc movementArrived(unit: Unit, tile: Tile2): bool {.inline.} =
  ## A fast Knight crossing its destination still has to brake and settle.
  unit.arrivedAt(tile) and (unit.kind != KnightUnit or
    lengthAtMost(unit.knightVelocity, KnightCrawlSpeed))

proc canAdvanceWaypoint(w: World, unit: Unit): bool =
  ## Turns early when the next segment clears the whole body.
  let index = unit.pathIndex.int
  if index == unit.path.high and unit.pathEndsAtOffset:
    return (unit.pathGoal != unit.goal or unit.pathOffset != unit.goalOffset) and
      lengthAtMost(unit.routeWaypoint(index) - unit.body.pos, FixedFineArrive)
  if not lengthAtMost(unit.routeWaypoint(index) - unit.body.pos, PathArrive):
    return false
  index == unit.path.high or
    w.routeSegmentOpen(unit, unit.routeWaypoint(index + 1))

proc bodySegmentOpen(w: World, unit: Unit, finish: FixedVec2,
    checkBodies = true): bool

proc acceptKnightStep(unit: Unit, before: FixedVec2) =
  ## A collision can change the step. Face and retain the motion that happened.
  unit.knightVelocity = unit.body.pos - before
  if unit.knightVelocity != FixedVec2Zero:
    unit.body.facing = angle(unit.knightVelocity)

proc coastKnight(w: World, unit: Unit): bool {.discardable.} =
  ## Brakes on the current heading until stopped or blocked by the world.
  if unit.knightVelocity == FixedVec2Zero: return false
  let
    before = unit.body.pos
    speed = length(unit.knightVelocity)
  if speed > KnightBraking:
    let next = before + (unit.knightVelocity / speed) * (speed - KnightBraking)
    if w.bodySegmentOpen(unit, next):
      unit.body.pos = next
  unit.acceptKnightStep(before)
  unit.applyBody()
  result = unit.knightVelocity != FixedVec2Zero
  unit.animation = if result: RunAnimation else: IdleAnimation

proc knightTurnSpeed(alignment: Fixed): Fixed =
  ## Allows full speed on straight runs and uses the same corner limit at every tier.
  const NearStraight = 0.9'fx
  let straight = max(FixedZero, (alignment - NearStraight) / (FixedOne - NearStraight))
  KnightHandlingSpeed * alignment +
    (KnightFastestSpeed - KnightHandlingSpeed) * straight

proc knightStep(facing: var Fixed, velocity, toward, desiredDirection: FixedVec2,
    distance, topSpeed, exitSpeed: Fixed): FixedVec2 =
  ## Rotates carried velocity and brakes ahead of turns and destinations.
  let
    targetHeading = angle(desiredDirection)
    currentSpeed = length(velocity)
    pace = min(FixedOne, currentSpeed / KnightHandlingSpeed)
    turnRate = KnightSlowTurnRate -
      (KnightSlowTurnRate - KnightFastTurnRate) * pace
  var heading = facing
  let turn = abs(shortestTurn(heading, targetHeading))
  turnToward(heading, targetHeading, turnRate)
  let
    error = abs(shortestTurn(heading, targetHeading))
    cornerSpeed = knightTurnSpeed(max(FixedZero, FixedOne - turn / FixedThreeHalves))
    brakingDistance = if exitSpeed > FixedZero: max(FixedZero, distance - PathArrive)
      else: distance
    approachSpeed = sqrt(exitSpeed * exitSpeed + 2 * KnightBraking * brakingDistance)
    desiredSpeed = max(KnightCrawlSpeed, min(topSpeed, min(cornerSpeed, approachSpeed)))
    speed = currentSpeed + clamp(desiredSpeed - currentSpeed,
      -KnightBraking, KnightAcceleration)
  if distance <= FixedKnightClose and currentSpeed <= KnightCrawlSpeed and error > FixedKnightAlign:
    # At a crawl, line up a very close waypoint without circling it.
    facing = heading
    return FixedVec2Zero
  if distance <= speed and speed <= KnightCrawlSpeed and error <= FixedKnightAlign:
    return toward
  let forward = if error == FixedZero: desiredDirection
    else: direction(heading)
  forward * speed

proc steerUnit(w: World, index: int32, toward: FixedVec2,
    nextSegment = FixedVec2Zero) =
  ## Advances along the intended route using the unit's steering rules.
  let
    unit {.cursor.} = w.units[index]
    before = unit.body.pos
    distance = length(toward)
    topSpeed = w.moveSpeed(unit)
    mounted = unit.kind == KnightUnit
  var
    direction = if distance == FixedZero: FixedVec2Zero else: toward / distance
    speed = topSpeed
    delta: FixedVec2
  # Resolve exact arrivals directly. Local traffic must not orbit a waypoint
  # or pull a unit away from its own final formation slot.
  if distance > FixedThreeQuarters and index < trafficSteering.len.int32:
    direction = normalize(direction + trafficSteering[index])
  if mounted:
    if toward == FixedVec2Zero:
      w.coastKnight(unit)
      return
    let exitSpeed = if nextSegment == FixedVec2Zero: FixedZero else:
      let alignment = clamp(dot(normalize(toward), normalize(nextSegment)),
        FixedZero, FixedOne)
      max(KnightCrawlSpeed, min(topSpeed, knightTurnSpeed(alignment)))
    delta = knightStep(unit.body.facing, unit.knightVelocity, toward, direction,
      distance, topSpeed, exitSpeed)
    speed = length(delta)
    if delta == FixedVec2Zero:
      unit.knightVelocity = FixedVec2Zero
      unit.applyBody()
      unit.animation = IdleAnimation
      return
  else:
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
    delta = if distance <= speed: toward else: direction * speed
  var after = before + delta
  if w.bodySegmentOpen(unit, after):
    unit.body.pos = after
  else:
    # Slide the swept footprint, then try the unmodified route direction.
    # A crowd suggestion may never trap a unit beside otherwise clear terrain.
    if mounted:
      speed = min(speed, KnightCrawlSpeed)
      after = before + desiredStep(FixedVec2Zero, delta, speed, FixedZero)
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
      for otherIndex in trafficGrid.foreignNeighbors(before, unit.owner):
        let peer {.cursor.} = w.units[otherIndex]
        if peer.owner == unit.owner or peer.id == unit.id or
          peer.state in {UnitDying, UnitInMine, UnitInHall}:
            continue
        let
          separation = lengthSquared(before - peer.body.pos)
          reach = int64(int32(unit.body.radius + peer.body.radius + speed))
        if separation < reach * reach and
            (separation < nearest or (separation == nearest and
             cross(toward, peer.body.pos - before) >
             cross(toward, w.units[blocker].body.pos - before))):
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
          for margin in [FixedEighth, FixedZero]:
            let candidate = before + normalize(turn + outward * margin) * speed
            if candidate != before and w.bodySegmentOpen(unit, candidate):
              unit.body.pos = candidate
              if unit.kind notin {CatapultUnit, KnightUnit}:
                turnToward(unit.body.facing, angle(candidate - before), BodyTurnRate)
              break
          if unit.body.pos != before:
            break
  if mounted:
    unit.acceptKnightStep(before)
  unit.applyBody()
  if unit.body.pos == before:
    unit.animation = IdleAnimation
    inc unit.blockedTicks
    if unit.blockedTicks >= AbandonAfterTicks:
      if unit.hasDodgePost:
        # Keep the post while traffic blocks the return. A new order can release it.
        unit.blockedTicks = 0
      elif unit.hasBuildPlan:
        # A physical obstruction can force a fresh route, but cannot reveal
        # hidden occupants by cancelling an otherwise reachable ghost.
        unit.clearPath()
        unit.blockedTicks = 0
        unit.repathCooldown = RepathCooldownTicks
      elif unit.attackMoveFallingBack:
        unit.holdAttackMoveFallback()
      elif not w.returnFromAutoAttack(index):
        w.clearOrder(unit, true)
  else:
    if unit.state != UnitMoving or not unit.hasGoal or
        unit.laneWaypoint != NoTile or
        not lengthAtMost(unit.waypointPosition(unit.goal) - unit.body.pos, FixedSettleRadius):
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

proc bodySegmentOpenFrom(w: World, unit: Unit, start, finish: FixedVec2,
    checkBodies: bool): bool =
  ## Short swept corridor, including the body radius and diagonal corners.
  ## Sampling is finer than a body radius; no tile-sized jumps are permitted.
  let
    delta = finish - start
    deltaSq = lengthSquared(delta)
    steps =
      if deltaSq < 4096'i64 * 4096'i64: 1'i32
      elif deltaSq < 8192'i64 * 8192'i64: 2'i32
      elif deltaSq < 12288'i64 * 12288'i64: 3'i32
      elif deltaSq < 16384'i64 * 16384'i64: 4'i32
      else: max(1'i32, whole(length(delta) * 16) + 1'i32)
    radius = unit.body.radius
    radVec = fixedVec2(radius, radius)
    checkForeign = checkBodies and not trafficGrid.onlyOwner(unit.owner)
    checkCrowd = checkForeign and trafficGrid.hasOverflow
    startCrowded =
      if checkCrowd: trafficGrid.crowdedForeign(start, radius * 2, unit.owner)
      else: false
  var
    previous = cell(start)
    prevLowX = int32.low
    prevLowZ = int32.low
    prevHighX = int32.low
    prevHighZ = int32.low
    checkedForeignX = int32.low
    checkedForeignZ = int32.low
    cellMayHaveForeign = true
  for step in 1 .. steps:
    let frac =
      if steps <= 8: BodyStepFractions[steps][step]
      else: fixed(step) / fixed(steps)
    let pos = start + delta * frac
    let at = cell(pos)
    if at.x != previous.x and at.z != previous.z and
        (not w.tileOpen(at.x, previous.z) or not w.tileOpen(previous.x, at.z)):
      return false
    previous = at
    let
      low = cell(pos - radVec)
      high = cell(pos + radVec)
    if low.x != prevLowX or low.z != prevLowZ or
        high.x != prevHighX or high.z != prevHighZ:
      if not w.tileOpen(low.x, low.z) or
          (high.x != low.x and not w.tileOpen(high.x, low.z)) or
          (high.z != low.z and not w.tileOpen(low.x, high.z)) or
          (high.x != low.x and high.z != low.z and not w.tileOpen(high.x, high.z)):
        return false
      prevLowX = low.x
      prevLowZ = low.z
      prevHighX = high.x
      prevHighZ = high.z
    if not checkForeign:
      continue
    if checkCrowd and not startCrowded and
        trafficGrid.crowdedForeign(pos, radius * 2, unit.owner):
      return false
    let sameCell = at.x == checkedForeignX and at.z == checkedForeignZ
    if sameCell and not cellMayHaveForeign:
      continue
    var sawForeign = false
    for otherIndex in trafficGrid.foreignNeighbors(pos, unit.owner):
      sawForeign = true
      let other {.cursor.} = w.units[otherIndex]
      if other.owner != unit.owner and other.id != unit.id and
          other.state notin {UnitDying, UnitInMine, UnitInHall}:
        let
          clearance = int64(int32(other.body.radius + radius))
          clearanceSq = clearance * clearance
          distSq = lengthSquared(other.body.pos - pos)
        if distSq < clearanceSq:
          # Existing overlaps may open monotonically, regardless of ownership.
          # A new contact still blocks forward travel through another body.
          let original = lengthSquared(other.body.pos - start)
          if original >= clearanceSq or distSq <= original:
            return false
    if not sameCell:
      checkedForeignX = at.x
      checkedForeignZ = at.z
      cellMayHaveForeign = sawForeign
  true

proc bodySegmentOpen(w: World, unit: Unit, finish: FixedVec2,
    checkBodies: bool): bool =
  w.bodySegmentOpenFrom(unit, unit.body.pos, finish, checkBodies)

proc prepareTraffic(w: World) =
  ## Samples local flow before anyone moves, with bounded deterministic work.
  trafficDirections.setLen(w.units.len)
  trafficSteering.setLen(w.units.len)
  for i in 0 ..< w.units.len:
    let unit {.cursor.} = w.units[i]
    trafficDirections[i] = FixedVec2Zero
    trafficSteering[i] = FixedVec2Zero
    if unit.hasGoal and not unit.arrivedAt(unit.goal) and
        (unit.tile == unit.goal or unit.rangedRetreatUntil != 0 or
          unit.pathIndex < unit.path.len.int32) and
        unit.state notin {UnitDying, UnitInMine, UnitInHall, UnitBuilding} and
        not (unit.blockedEndpointValid and
          unit.arrivedAt(unit.blockedEndpoint)):
      trafficDirections[i] = unit.movementDirection()
  for i in 0 ..< w.units.len:
    let unit {.cursor.} = w.units[i]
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
      let peer {.cursor.} = w.units[j]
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
        agreement > FixedHalf:
          # Alignment is a small lateral bias among compatible moving neighbors.
          # It never attracts a unit toward somebody else's destination.
          alignment += dot(peerDirection, lateral)
          inc aligned
      if ahead <= FixedZero:
        continue
      let across = dot(offset, lateral)
      if peerDirection != FixedVec2Zero and agreement < FixedAvoidOpposite:
        # Both sides keep right while retaining forward motion. No actor waits
        # for one peer to complete a reserved tile-sized sidestep.
        avoidance -= (FixedOne - distance) * FixedAvoidOppositeGain
      elif abs(across) < FixedAvoidAcross and distance < FixedAvoidNear:
        let side = if across > FixedZero: -FixedOne else: FixedOne
        avoidance += side * (FixedAvoidNear - distance) * FixedAvoidNearGain
    if aligned > 0:
      alignment = alignment / fixed(aligned) * FixedAlignGain
    trafficSteering[i] = lateral * clamp(
      avoidance + alignment, -FixedSteerClamp, FixedSteerClamp
    )

proc blockedApproach(w: World, goal: Tile2):
    tuple[origin: Tile2, size: Footprint, openTiles: uint64] =
  ## Only the destination's obstruction is virtualized. A completely sealed
  ## perimeter or an impassable terrain tile needs no graph search.
  result = (goal, (width: 1'i32, depth: 1'i32), 0'u64)
  if not w.terrainOpen(goal.x, goal.y): return
  let index = w.buildingIndex(w.blocker[w.map.tileIndex(goal)])
  if index >= 0:
    result.origin = w.buildings[index].origin
    result.size = w.buildings[index].footprint
  for tile in footprintPerimeter(result.origin, result.size):
    result.openTiles = (result.openTiles shl 1) or uint64(w.tileOpen(tile))

proc retainedBlockedEndpoint(w: World, unit: Unit): bool =
  ## A completed perimeter route is still useful after unrelated terrain
  ## edits. The order can wake when its exact tile opens or its approach changes.
  if unit.blockedApproachPaused:
    let topologyChanged = unit.blockedEndpointRevision != w.pathTerrainRevision
    if w.tileOpen(unit.goal) or (topologyChanged and (
        (unit.blockedApproachMask != 0 and w.tick >= unit.blockedApproachRetryTick) or
        w.blockedApproach(unit.goal).openTiles != unit.blockedApproachMask)):
      unit.blockedApproachPaused = false
      unit.clearPath()
      unit.repathCooldown = 0
    elif unit.blockedApproachMask == 0:
      # With no perimeter to reach, only a local opening can make progress.
      unit.blockedEndpointRevision = w.pathTerrainRevision
  if unit.blockedEndpointValid and
      ((unit.state != UnitMoving and
        unit.blockedEndpointRevision != w.pathTerrainRevision) or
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

proc beginMovement(w: World) =
  ## A peer completing an order this tick must still look like a passing
  ## unit to everyone else evaluating the same start-of-tick positions.
  movementPlans.setLen(w.units.len)
  for i, unit in w.units:
    movementPlans[i] = MovementPlan(start: unit.body.pos)
    if unit.hasGoal and unit.state notin {UnitAttacking, UnitChopping,
        UnitBuilding, UnitDepositGold, UnitDepositWood}:
      movementPlans[i].passing = true
      movementPlans[i].goal = unit.waypointPosition(unit.goal)

template stageMovement(w: World, index: int32, advance: untyped) =
  ## Let steering, braking and dodging evaluate their own proposed step,
  ## but keep its position and tile private until every unit has decided.
  block:
    let
      mover = w.units[index]
      startTile = mover.tile
      placement = mover.isInsideBuilding or mover.constructionSiteId != NoEntity
    advance
    if placement:
      # Placement on leaving a structure reserves a distinct exit tile.
      movementPlans[index].start = mover.body.pos
    elif mover.body.pos != movementPlans[index].start:
      movementPlans[index].step = mover.body.pos - movementPlans[index].start
      mover.body.pos = movementPlans[index].start
      mover.tile = startTile

proc commitMovement(w: World, revision: int32) =
  ## The swept tests already clear stationary bodies. Two opposed moving
  ## circles can both fit separately but together consume more than the gap.
  ## Share that gap in proportion to their approach speeds. Every correction
  ## reads only the frozen proposals, including in a multi-way collision.
  if revision != w.pathTerrainRevision:
    # A paid foundation can become solid while neighbors are still planning.
    # Reject blocked steps before using them to calculate shared clearance.
    for i, plan in movementPlans:
      if plan.step != FixedVec2Zero and not w.bodySegmentOpen(w.units[i],
          plan.start + plan.step, checkBodies = false):
        movementPlans[i].step = FixedVec2Zero
        w.units[i].knightVelocity = FixedVec2Zero
  for i, unit in w.units:
    let plan = movementPlans[i]
    if plan.step == FixedVec2Zero or unit.state == UnitDying or unit.isInsideBuilding:
      continue
    var fraction = FixedOne
    if not trafficGrid.onlyOwner(unit.owner):
      for j in trafficGrid.foreignNeighbors(plan.start + plan.step, unit.owner):
        let
          peer = w.units[j]
          other = movementPlans[j]
        if peer.owner == unit.owner or other.step == FixedVec2Zero or
            peer.state == UnitDying or peer.isInsideBuilding: continue
        let
          offset = other.start - plan.start
          radius = unit.body.radius + peer.body.radius
          relative = plan.step - other.step
        if lengthSquared(offset - relative) >= squaredRadius(radius): continue
        let
          distance = length(offset)
          closing = dot(relative, offset)
        # Existing overlaps are handled by the pressure passes below.
        if distance <= radius or closing <= FixedZero: continue
        let gap = max(FixedZero, distance - radius - FixedEpsilon)
        fraction = min(fraction, (distance * gap) / closing)
    unit.body.pos = plan.start + plan.step * fraction
    if fraction < FixedOne and unit.kind == KnightUnit:
      unit.acceptKnightStep(plan.start)
    unit.tile = tile2(whole(unit.body.pos.x), whole(unit.body.pos.y))

proc crowdedArrival(w: World, unit: Unit, target: FixedVec2): bool =
  ## Lets a move settle near a claimed destination without losing free precision.
  if unit.state != UnitMoving or length(target - unit.body.pos) > FixedCrowdedMax or
    not w.bodyGroundOpen(unit, unit.body.pos) or
    not w.routeSegmentOpen(unit, target):
      return false
  for otherIndex in trafficGrid.neighbors(target):
    let peer = w.units[otherIndex]
    if peer.id == unit.id or peer.state in {UnitDying, UnitInMine, UnitInHall}:
      continue
    # Friendly bodies yield, so reach the destination area before settling.
    # Foreign bodies retain their solid core and need a wider arrival margin.
    if peer.owner == unit.owner and length(target - unit.body.pos) > FixedKnightAlign:
      continue
    let other = movementPlans[otherIndex]
    if other.passing and length(other.goal - target) > FixedGoalArrive:
      continue
    let clearance = int64(int32(unit.body.radius + peer.body.radius))
    if lengthSquared(peer.body.pos - target) < clearance * clearance:
      return true

proc advanceMovement(w: World, index: int32) =
  ## Uses paths for distant travel and continuous steering near clear goals.
  let unit = w.units[index]
  if not unit.hasGoal:
    unit.knightVelocity = FixedVec2Zero
    return
  if unit.animation == RunAnimation:
    unit.animation = IdleAnimation
  let retained = w.retainedBlockedEndpoint(unit)
  if retained and unit.movementArrived(unit.blockedEndpoint):
    unit.animation = IdleAnimation
    unit.knightVelocity = FixedVec2Zero
    return
  if unit.movementArrived(unit.goal):
    ## Stay on the order. Clearing the goal here left harvest and build
    ## peons idle-not-idle after a shove off the ring.
    unit.knightVelocity = FixedVec2Zero
    return
  if unit.laneWaypoint != NoTile:
    if unit.state notin {UnitToMine, UnitToDropGold} or
        not w.tileOpen(unit.laneWaypoint) or
        length(tileCenter(unit.laneWaypoint) - unit.body.pos) <= FixedThreeQuarters or
        lengthSquared(tileCenter(unit.goal) - unit.body.pos) <=
          lengthSquared(tileCenter(unit.goal) - tileCenter(unit.laneWaypoint)):
      unit.laneWaypoint = NoTile
      unit.clearPath()
  let
    routeGoal =
      if unit.laneWaypoint != NoTile: unit.laneWaypoint
      elif retained and unit.state == UnitMoving: unit.blockedEndpoint
      else: unit.goal
    target =
      if unit.laneWaypoint != NoTile: tileCenter(unit.laneWaypoint)
      else: unit.waypointPosition(routeGoal)
    toward = target - unit.body.pos
  if unit.laneWaypoint == NoTile and w.crowdedArrival(unit, target):
    if retained:
      unit.knightVelocity = FixedVec2Zero
    elif unit.attackMoveFallingBack:
      unit.holdAttackMoveFallback()
    else:
      w.clearOrder(unit, false)
    return
  if length(toward) <= FixedThreeHalves and w.routeSegmentOpen(unit, target):
    w.steerUnit(index, toward)
    return
  if unit.path.len == 0:
    if unit.blockedApproachPaused:
      unit.knightVelocity = FixedVec2Zero
      return
    w.requestPath(index)
    w.coastKnight(unit)
    return
  while unit.pathIndex < int32(unit.path.len):
    if w.canAdvanceWaypoint(unit):
      inc unit.pathIndex
      continue
    let
      waypoint = unit.routeWaypoint(unit.pathIndex.int)
      toward = waypoint - unit.body.pos
      direct = unit.body.pos + desiredStep(
        FixedVec2Zero, toward, w.moveSpeed(unit), FixedZero
      )
    if not w.bodySegmentOpen(unit, direct, checkBodies = false):
      # Pressure can move a body off a previously clear pulled segment. Route
      # from its new position before wall sliding and crowd pressure cancel.
      unit.clearPath()
      w.requestPath(index)
      unit.repathCooldown = RepathCooldownTicks
      w.coastKnight(unit)
      return
    let nextSegment = if unit.kind == KnightUnit and unit.pathIndex < unit.path.high:
      unit.routeWaypoint(unit.pathIndex.int + 1) - waypoint
    else: FixedVec2Zero
    w.steerUnit(index, toward, nextSegment)
    if unit.blockedTicks >= RepathAfterTicks:
      unit.blockedTicks = 0
      unit.clearPath()
      w.requestPath(index)
      unit.repathCooldown = RepathCooldownTicks
    return
  if unit.blockedApproachPaused:
    unit.knightVelocity = FixedVec2Zero
    return
  unit.clearPath()
  w.requestPath(index)
  w.coastKnight(unit)
  unit.repathCooldown =
    if unit.hasBuildPlan or w.tileOpen(unit.goal):
      ShortPathCooldownTicks
    else:
      # An unchanged terrain/building goal cannot become reachable through
      # local yielding. Retain intent/partial progress, but retry every half
      # obstruction interval instead of exhausting A* every seven ticks.
      RepathCooldownTicks div 2

proc solveBlockedApproach(w: World, unit: Unit, retained: bool) =
  ## Find one reachable perimeter endpoint. A failed bounded search can still
  ## make partial progress without repeatedly solving the same blocked order.
  let approach = w.blockedApproach(unit.goal)
  var reached = false
  if retained and w.routeSegmentOpen(unit, tileCenter(unit.blockedEndpoint)):
    unit.path = @[unit.tile, unit.blockedEndpoint]
    reached = true
  elif approach.openTiles != 0:
    reached = w.findPath(unit.tile, unit.goal, unit.id, unit.path,
      approachOrigin = approach.origin, approachFootprint = approach.size)
  else:
    unit.path.setLen(0)
  unit.blockedEndpointValid = reached and unit.path.len > 0
  if unit.blockedEndpointValid:
    unit.blockedEndpoint = unit.path[^1]
  unit.blockedApproachPaused = not unit.blockedEndpointValid
  unit.blockedApproachMask = approach.openTiles
  unit.blockedApproachRetryTick = w.tick + 4 * RepathCooldownTicks
  unit.blockedEndpointRevision = w.pathTerrainRevision
  unit.pathGoal = unit.goal
  w.startRoute(unit)
  while unit.pathIndex < int32(unit.path.len) and w.canAdvanceWaypoint(unit):
    inc unit.pathIndex

proc beginDropOff(w: World, index: int32, wantWood: bool, depotId = NoEntity)

proc solvePath(w: World, index: int32) =
  ## Replaces the route from the unit's current tile.
  let unit = w.units[index]
  let retained = w.retainedBlockedEndpoint(unit)
  if unit.state == UnitMoving and not w.tileOpen(unit.goal):
    if not unit.blockedApproachPaused:
      w.solveBlockedApproach(unit, retained)
    return
  let routeGoal =
    if unit.laneWaypoint != NoTile and unit.state in {UnitToMine, UnitToDropGold}:
      unit.laneWaypoint
    elif retained: unit.blockedEndpoint
    else: unit.goal
  let complete = w.findPath(
    unit.tile, routeGoal, unit.id, unit.path,
    buildObserver = (if unit.hasBuildPlan: unit.owner else: -1'i32)
  )
  unit.pathGoal = unit.goal
  if not unit.hasBuildPlan and not retained and not complete and
      unit.path.len > 0 and not w.tileOpen(unit.goal):
    let endpoint = unit.path[^1]
    if w.nearestLegalEndpoint(unit.goal, endpoint):
      unit.blockedEndpoint = endpoint
      unit.blockedEndpointValid = true
      unit.blockedEndpointRevision = w.pathTerrainRevision
  w.startRoute(unit)
  while unit.pathIndex < unit.path.len.int32 and w.canAdvanceWaypoint(unit):
    inc unit.pathIndex
  if not complete:
    if unit.state == UnitToTree and w.recoverTreeApproach(index):
      return
    if unit.path.len == 0 or
        ((unit.hasBuildPlan or unit.state == UnitToTree) and
          unit.path[^1] == unit.tile):
      ## Genuinely nowhere to go, including a builder or woodcutter whose best
      ## partial route ends where it is already standing. An empty path with
      ## `complete` set just means the unit is already standing on its goal, which is success.
      if unit.state == UnitToTree and unit.carryWood > 0:
        w.beginDropOff(index, true)
      else:
        let hold = unit.holdPosition
        if unit.attackMoveFallingBack:
          unit.holdAttackMoveFallback()
        elif not w.returnFromAutoAttack(index):
          w.clearOrder(unit, true)
          unit.holdPosition = hold
    else:
      unit.repathCooldown =
        if unit.state == UnitToTree:
          RepathCooldownTicks
        elif unit.hasBuildPlan or w.tileOpen(unit.goal):
          ShortPathCooldownTicks
        else:
          max(unit.repathCooldown, ShortPathCooldownTicks)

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

proc footprintCenter(origin: Tile2, size: Footprint): FixedVec2 =
  fixedVec2(
    fixed(origin.x.int32) + fixed(size.width) * FixedHalf,
    fixed(origin.y.int32) + fixed(size.depth) * FixedHalf
  )

proc buildingCenterFixed(structure: Building): FixedVec2 =
  footprintCenter(structure.origin, structure.footprint)

proc playableCenter(map: MapData): FixedVec2 =
  fixedVec2(fixed(map.side) * FixedHalf,
    fixed(map.topRow) + fixed(map.height) * FixedHalf)

proc goldLaneNode*(w: World, hall, mine: Building, toMine: bool): Tile2 =
  ## Computes an offset midpoint tile between a Town Hall and Gold Mine:
  ## right side when heading to the mine, left side when returning with gold.
  result = NoTile
  const GoldLaneOffset = 1.5'fx
  proc laneCell(position, outward: Fixed): int32 =
    ## At a tile boundary choose the outside cell in either direction.
    ## Flooring both 1.5-tile offsets puts mirrored miners on different lanes.
    result = whole(position)
    if outward < FixedZero and position == fixed(result): dec result
  let
    hallCenter = buildingCenterFixed(hall)
    mineCenter = buildingCenterFixed(mine)
    delta = mineCenter - hallCenter
    dist = length(delta)
  if dist < fixed(4):
    return NoTile
  let
    perp = if toMine: fixedVec2(-delta.y, delta.x)
      else: fixedVec2(delta.y, -delta.x)
    mid = (hallCenter + mineCenter) * FixedHalf
    lanePos = mid + fixedVec2(
      (perp.x * GoldLaneOffset) / dist,
      (perp.y * GoldLaneOffset) / dist
    )
    baseX = laneCell(lanePos.x, perp.x)
    baseY = laneCell(lanePos.y, perp.y)
  if w.map.inGrid(baseX, baseY) and w.tileOpen(baseX, baseY):
    return tile2(baseX, baseY)
  var bestDist = int64.high
  for dy in -1'i32 .. 1'i32:
    for dx in -1'i32 .. 1'i32:
      if dx == 0 and dy == 0:
        continue
      let
        nx = baseX + dx
        ny = baseY + dy
      if not w.map.inGrid(nx, ny) or not w.tileOpen(nx, ny):
        continue
      let candidate = tileCenter(tile2(nx, ny))
      if dot(candidate - mid, perp) <= FixedZero:
        continue
      let d = lengthSquared(candidate - lanePos)
      if d < bestDist:
        bestDist = d
        result = tile2(nx, ny)

proc assignGoldLane(w: World, index: int32, lane: Tile2) =
  ## Routes through `lane` only while the worker is still on the far side of it.
  let unit = w.units[index]
  if lane != NoTile and w.tileOpen(lane) and
      length(tileCenter(lane) - unit.body.pos) > FixedThreeQuarters and
      lengthSquared(tileCenter(unit.goal) - unit.body.pos) >
        lengthSquared(tileCenter(unit.goal) - tileCenter(lane)):
    unit.laneWaypoint = lane
    unit.clearPath()
  else:
    unit.laneWaypoint = NoTile

proc beginMineTrip(w: World, index, mineId: int32) =
  ## Sends a peon to a gold mine, or fails the order when it cannot be used.
  let mine = w.buildingIndex(mineId)
  if mine < 0 or w.knownMineGold(w.units[index].owner, w.buildings[mine]) <= 0:
    w.clearOrder(w.units[index], true)
    return
  var lane = NoTile
  let depotId = w.nearestDropOff(w.units[index].owner, w.buildings[mine].origin, false)
  let depot = w.buildingIndex(depotId)
  if depot >= 0:
    lane = w.goldLaneNode(w.buildings[depot], w.buildings[mine], toMine = true)
  if not w.footprintGoal(index, w.buildings[mine].origin,
      w.buildings[mine].footprint, fromTile = lane):
    return
  w.units[index].state = UnitToMine
  w.units[index].stateTicks = 0
  w.units[index].targetId = mineId
  w.units[index].sourceId = mineId
  w.units[index].targetTile = NoTile
  w.units[index].harvestCenter = NoTile
  w.assignGoldLane(index, lane)

proc treeHasChopper(w: World, treeTile: Tile2, excludeUnitId: int32,
    approachOwner = -1'i32): bool =
  ## Spread workers owned by one player as soon as they are sent. An
  ## opponent's pending order cannot reserve a tree before that peon arrives.
  for other in w.units:
    if other.id == excludeUnitId or other.kind != PeonUnit or
        other.hp <= 0 or other.state == UnitDying:
      continue
    if other.targetTile != treeTile:
      continue
    if approachOwner >= 0 and not w.unitVisible(approachOwner, other):
      continue
    if other.state == UnitChopping or
        (other.owner == approachOwner and other.state == UnitToTree):
      return true
  false

proc hasOpenAdjacentTile(w: World, treeTile: Tile2, owner: int32): bool =
  ## Avoids picking interior or building-hemmed trees with no open chopping ring.
  for dy in -1'i32 .. 1'i32:
    for dx in -1'i32 .. 1'i32:
      if dx == 0 and dy == 0:
        continue
      let
        nx = treeTile.x.int32 + dx
        ny = treeTile.y.int32 + dy
      if w.knownTileOpen(owner, nx, ny):
        return true
  false

proc nearestUncontestedTree(w: World, origin: Tile2, excludeUnitId, owner: int32,
    maxRadius = 3'i32): int32 =
  ## Finds the closest reachable standing tree near `origin` not already
  ## claimed by another worker, breaking ties by tile index.
  result = -1
  if not w.map.inGrid(origin):
    return
  var bestDistance = int64.high
  let limit = min(maxRadius, w.map.side - 1)
  template consider(x, y: int32) =
    if w.map.inGrid(x, y):
      let candidate = w.map.tileIndex(x, y)
      if w.knownTreeWood(owner, candidate) > 0:
        let
          tile = tile2(x, y)
          distance = tileDistanceSquared(origin, tile)
        if (distance < bestDistance or
            (distance == bestDistance and candidate < result)) and
            w.hasOpenAdjacentTile(tile, owner) and
            not w.treeHasChopper(tile, excludeUnitId, owner):
          bestDistance = distance
          result = candidate
  for radius in 1'i32 .. limit:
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

proc chooseTree(w: World, treeIndex, workerId, owner: int32): int32 =
  ## Spread workers onto nearby trees when their first choice is claimed.
  let tile = tile2(treeIndex mod w.map.side, treeIndex div w.map.side)
  if w.treeHasChopper(tile, workerId, owner):
    let alt = w.nearestUncontestedTree(tile, workerId, owner)
    if alt >= 0: return alt
  treeIndex

proc beginTreeTrip(w: World, index, treeIndex: int32, assigned = false) =
  ## A newly trained worker has already chosen a tree before spawning.
  if w.knownTreeWood(w.units[index].owner, treeIndex) <= 0:
    w.clearOrder(w.units[index], true)
    return
  ## A tree fills its own tile, so the goal is the ring around it.
  let
    chosenIndex = if assigned: treeIndex else:
      w.chooseTree(treeIndex, w.units[index].id, w.units[index].owner)
    tile = tile2(chosenIndex mod w.map.side, chosenIndex div w.map.side)
  w.units[index].state = UnitToTree
  w.units[index].targetId = NoEntity
  w.units[index].sourceId = NoEntity
  w.units[index].targetTile = tile
  let approach = w.approachTile(tile, (1'i32, 1'i32),
    w.units[index].tile, w.units[index].id, observer = w.units[index].owner)
  if w.map.inGrid(approach):
    w.setGoal(index, approach)
  elif not w.recoverTreeApproach(index):
    w.clearOrder(w.units[index], true)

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
    w.clearOrder(w.units[index], true)
    return
  let structure = w.buildingIndex(target)
  var lane = NoTile
  if not wantWood and keepSource != NoEntity:
    let mine = w.buildingIndex(keepSource)
    if mine >= 0:
      lane = w.goldLaneNode(w.buildings[structure], w.buildings[mine],
        toMine = false)
  if not w.footprintGoal(index, w.buildings[structure].origin,
      w.buildings[structure].footprint, fromTile = lane):
    return
  w.units[index].state = if wantWood: UnitToDropWood else: UnitToDropGold
  w.units[index].targetId = target
  w.units[index].targetTile = keepTile
  w.units[index].sourceId = keepSource
  if not wantWood:
    w.assignGoldLane(index, lane)
  else:
    w.units[index].laneWaypoint = NoTile

proc resumeTreeWork(w: World, index: int32) =
  ## Returns to the current tree or expands around the original assignment.
  let tile = w.units[index].targetTile
  let owner = w.units[index].owner
  if w.map.inGrid(tile) and w.knownTreeWood(owner, w.map.tileIndex(tile)) > 0:
    w.beginTreeTrip(index, w.map.tileIndex(tile))
    return
  let next = w.nearestTree(w.units[index].harvestCenter, owner)
  if next >= 0:
    w.beginTreeTrip(index, next)
    return
  if w.units[index].carryWood > 0:
    w.beginDropOff(index, true)
  else:
    w.clearOrder(w.units[index], true)

iterator clockwisePerimeter(origin: Tile2, size: Footprint): Tile2 =
  ## Walk adjacent tiles so we can identify exits connected around a producer.
  let
    left = origin.x.int32 - 1
    right = origin.x.int32 + size.width
    top = origin.y.int32 - 1
    bottom = origin.y.int32 + size.depth
  for x in left ..< right: yield tile2(x, top)
  for y in top ..< bottom: yield tile2(right, y)
  for x in countdown(right, left + 1): yield tile2(x, bottom)
  for y in countdown(bottom, top + 1): yield tile2(left, y)

type
  RallyPreview* = object
    ## Read-only HUD queries share the trail search budget and terrain revision.
    searchesLeft*: int
    reachable*: Table[tuple[start, goal: Tile2], bool]
    trees: Table[Tile2, int32]
  TrainingExit* = object
    spawn*: Tile2
    mine*, tree*: int32

proc spawnToward(w: World, origin: Tile2, size: Footprint,
    toward: FixedVec2, preview: ptr RallyPreview = nil): Tile2 =
  ## Pick the closest free exit. Equal distances favor the right of travel,
  ## so opposite headings produce opposite choices even on even-width halls.
  type Exit = tuple[rank: tuple[distance: int64, side: Fixed], tile: Tile2]
  let
    center = footprintCenter(origin, size)
    heading = toward - center
  var
    exits: seq[Exit]
    first, best: Exit
    split = false
  best.tile = NoTile
  for tile in clockwisePerimeter(origin, size):
    if not w.tileOpen(tile):
      if not split:
        first = best
        split = true
      elif best.tile != NoTile:
        exits.add best
      best.tile = NoTile
    elif w.occupancy[w.map.tileIndex(tile)] == NoEntity:
      let
        point = tileCenter(tile)
        rank = (lengthSquared(toward - point), -cross(heading, point - center))
      if best.tile == NoTile or rank < best.rank:
        best = (rank, tile)
  # The last and first stretches join across the northwest corner.
  if split and first.tile != NoTile and (best.tile == NoTile or first.rank < best.rank):
    best = first
  if exits.len == 0: return best.tile
  if best.tile != NoTile: exits.add best
  if exits.len == 1: return exits[0].tile

  # Only hard obstacles splitting the ring can make one exit reachable and
  # another a pocket. Check one candidate per stretch, ignoring moving bodies.
  exits.sort(proc(a, b: Exit): int = cmp(a.rank, b.rank))
  let goal = tile2(whole(toward.x), whole(toward.y))
  var
    route: seq[Tile2]
    approachOrigin = NoTile
    approachSize: Footprint
  if not w.tileOpen(goal):
    let approach = w.blockedApproach(goal)
    if approach.openTiles == 0: return exits[0].tile
    approachOrigin = approach.origin
    approachSize = approach.size
  for candidate in exits:
    let key = (candidate.tile, goal)
    if preview != nil:
      if preview.reachable.hasKey(key):
        if preview.reachable[key]: return candidate.tile
        continue
      if preview.searchesLeft == 0: return NoTile
      dec preview.searchesLeft
    let reachable = w.findPath(candidate.tile, goal, NoEntity, route,
      preview = true, checkOnly = true, approachOrigin = approachOrigin,
      approachFootprint = approachSize)
    if preview != nil: preview.reachable[key] = reachable
    if reachable: return candidate.tile
  # An unreachable or very distant rally must not stall a finished trainee.
  exits[0].tile

proc trainingExit*(w: World, building: Building,
    preview: ptr RallyPreview = nil): TrainingExit =
  ## Resolve the resource once for both exit selection and the initial order.
  result.tree = -1
  var point = if building.hasRally: tileCenter(building.rally) else: w.map.playableCenter()
  if building.hasRally and building.kind == unitOf(building.owner, PeonUnit).trainedAt:
    case building.rallyKind
    of RallyGold:
      let mine = w.buildingIndex(w.blocker[w.map.tileIndex(building.rally)])
      if mine >= 0 and w.buildings[mine].kind == GoldMineBuilding and
          w.buildings[mine].state == BuildingComplete and
          w.buildings[mine].hp > 0 and w.knownMineGold(building.owner, w.buildings[mine]) > 0:
        result.mine = w.buildings[mine].id
        point = buildingCenterFixed(w.buildings[mine])
    of RallyWood:
      # Avoid a map-wide tree search every tick while completely surrounded.
      if w.freeTileAround(building.origin, building.footprint) == NoTile:
        result.spawn = NoTile
        return
      if preview != nil and preview.trees.hasKey(building.rally):
        result.tree = preview.trees[building.rally]
      else:
        result.tree = w.nearestTree(building.rally, building.owner)
        if preview != nil: preview.trees[building.rally] = result.tree
      if result.tree >= 0:
        result.tree = w.chooseTree(result.tree, NoEntity, building.owner)
        point = tileCenter(tile2(result.tree mod w.map.side, result.tree div w.map.side))
    of RallyMove, RallyAttackMove:
      discard
  result.spawn = w.spawnToward(building.origin, building.footprint, point, preview)

proc followRally(w: World, index: int32, building: Building,
    destination: TrainingExit) =
  ## Sends new peons to their resource assignment, or follows a ground rally.
  if w.units[index].kind == PeonUnit:
    if destination.mine != NoEntity:
      w.beginMineTrip(index, destination.mine)
      return
    if destination.tree >= 0:
      w.units[index].harvestCenter = building.rally
      w.beginTreeTrip(index, destination.tree, assigned = true)
      return
  w.setGoal(index, building.rally)
  if w.units[index].hasGoal:
    w.units[index].state = UnitMoving
    if building.rallyKind == RallyAttackMove:
      w.units[index].attackMove = true
      w.units[index].attackMoveGoal = building.rally
      w.units[index].attackMoveOffset = FixedVec2Zero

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
    let lane = w.goldLaneNode(w.buildings[depot], w.buildings[mine], toMine = false)
    if lane != NoTile:
      toward = lane
    else:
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
  # An abandoned miner can deliver its reserved load, but has no standing order.
  if w.players[unit.owner].surrendered: unit.sourceId = NoEntity
  w.beginDropOff(index, false, depotId)
  w.rebuildVisionInternal()

type
  ResourceAction = enum ChopHit, MineEntry, HallEntry, TreeEntry
  ResourceClaim = tuple
    action: ResourceAction
    site, arrival: int32
    rank, overlapRank: uint64
    index: int32
  ResourceClaims = seq[ResourceClaim]

proc claimResource(w: World, claims: var ResourceClaims, index: int32) =
  ## Record intent only. Resolve ties after all workers and combatants act.
  ## IDs break exact body overlaps through a draw, never by ascending ID.
  let unit = w.units[index]
  var claim: ResourceClaim
  claim.index = index
  case unit.state
  of UnitToMine:
    if unit.stateTicks == 0: unit.stateTicks = w.tick
    claim.action = MineEntry
    claim.site = unit.sourceId
    claim.arrival = unit.stateTicks
  of UnitToDropGold, UnitToDropWood, UnitDepositGold, UnitDepositWood:
    claim.action = HallEntry
    claim.site = unit.targetId
  of UnitChopping, UnitToTree:
    claim.action = if unit.state == UnitChopping: ChopHit else: TreeEntry
    claim.site = w.map.tileIndex(unit.targetTile)
  else:
    return
  claim.rank = w.fairRank(unit.body.pos.x.int32, unit.body.pos.y.int32)
  claim.overlapRank = w.fairRank(unit.id, 0)
  claims.add claim

proc handleChopping(w: World, index: int32, claims: var ResourceClaims) =
  ## Only downstrokes compete for wood. A missing tree needs a new order.
  let
    unit = w.units[index]
    treeIndex = w.map.tileIndex(unit.targetTile)
  if w.treeWood[treeIndex] <= 0:
    w.claimResource(claims, index)
    return
  dec unit.stateTicks
  unit.animation = AttackAnimation
  if (ChopTicks - unit.stateTicks) mod ChopSwingTicks == 0:
    w.claimResource(claims, index)

proc resolveChops(w: World, hits: openArray[ResourceClaim]) =
  ## Split the last wood evenly, including partially loaded workers. The
  ## seeded order decides only indivisible remainders. Fell the tree once.
  let
    treeIndex = hits[0].site
    wood = int32(w.treeWood[treeIndex])
  var remaining = wood
  for _ in 0 ..< WoodPerChop:
    if remaining == 0: break
    for hit in hits:
      let unit = w.units[hit.index]
      if unit.carryWood < WoodPerTrip:
        inc unit.carryWood
        dec remaining
        if remaining == 0: break
  if remaining != wood:
    w.treeStockHash = w.treeStockHash xor treeStockKey(treeIndex, wood) xor
      treeStockKey(treeIndex, remaining)
    w.treeWood[treeIndex] = int16(remaining)
    w.recordTreeChange(treeIndex, wood)
    if remaining == 0: w.removeTree(treeIndex)
  for hit in hits:
    let unit = w.units[hit.index]
    if unit.carryWood == WoodPerTrip:
      w.beginDropOff(hit.index, true)
    elif remaining == 0:
      w.resumeTreeWork(hit.index)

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
  w.rebuildVisionInternal()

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
    if source >= 0:
      let lane = w.goldLaneNode(depot, w.buildings[source], toMine = true)
      toward = if lane != NoTile: lane else: w.buildings[source].origin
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
    w.clearOrder(w.units[index], false)
  elif unit.sourceId != NoEntity or w.map.inGrid(unit.targetTile):
    w.resumeHarvest(index)
  else:
    w.clearOrder(unit, false)
  w.rebuildVisionInternal()

proc handleMineArrival(w: World, index: int32) =
  ## Puts a peon inside a mine when there is room, or leaves it queuing.
  if w.units[index].carryGold > 0:
    w.beginDropOff(index, false)
    return
  let mine = w.buildingIndex(w.units[index].sourceId)
  if mine < 0 or w.buildings[mine].goldLeft <= 0 or
      w.buildings[mine].state != BuildingComplete or w.buildings[mine].hp <= 0:
    w.clearOrder(w.units[index], true)
    return
  let tile = w.units[index].tile
  if not adjacentToFootprint(w.buildings[mine].origin,
      w.buildings[mine].footprint, tile.x, tile.y):
    w.units[index].stateTicks = 0
    return
  if w.buildings[mine].minersInside >= MinersPerMine:
    return
  let
    entrance = w.map.tileIndex(w.units[index].tile)
    carried = min(GoldPerTrip, w.buildings[mine].goldLeft)
  if w.occupancy[entrance] == w.units[index].id:
    w.occupancy[entrance] = NoEntity
  w.buildings[mine].goldLeft -= carried
  # Keep wood through travel and the mine queue. Only admission discards it.
  w.units[index].carryWood = 0
  w.units[index].carryGold = carried
  inc w.buildings[mine].minersInside
  w.units[index].state = UnitInMine
  w.units[index].stateTicks = MineTicks
  w.units[index].hasGoal = false
  w.units[index].clearPath()
  w.rebuildVisionInternal()

proc handleTreeArrival(w: World, index: int32) =
  ## Earlier arrivals hold their trees. A simultaneous arrival that loses
  ## the draw can use nearby free wood or share an isolated tree.
  let unit = w.units[index]
  if w.treeWood[w.map.tileIndex(unit.targetTile)] <= 0:
    w.resumeTreeWork(index)
    return
  if tileDistance(unit.tile, unit.targetTile) > 1: return
  if w.treeHasChopper(unit.targetTile, unit.id):
    let alt = w.nearestUncontestedTree(unit.targetTile, unit.id, unit.owner)
    if alt >= 0:
      let
        altTile = tile2(alt mod w.map.side, alt div w.map.side)
        approach = w.approachTile(altTile, (1'i32, 1'i32), unit.tile, unit.id)
      if w.map.inGrid(approach):
        unit.targetTile = altTile
        w.setGoal(index, approach)
        return
  # Walking to a tree or being redirected to another tree keeps carried gold.
  unit.carryGold = 0
  unit.state = UnitChopping
  unit.stateTicks = ChopTicks
  unit.animation = AttackAnimation
  unit.hasGoal = false
  unit.clearPath()

proc resolveResourceClaims(w: World, claims: var ResourceClaims) =
  ## Claims from casualties and interrupted orders expire before settlement.
  ## Sorting groups each site and gives queued miners priority over newcomers.
  if claims.len == 0: return
  claims.sort()
  var count = 0
  for claim in claims:
    let unit = w.units[claim.index]
    if unit.hp <= 0: continue
    if claim.action == ChopHit:
      if unit.state != UnitChopping or w.map.tileIndex(unit.targetTile) != claim.site:
        continue
      if tileDistance(unit.tile, unit.targetTile) > 1:
        w.resumeTreeWork(claim.index)
        continue
    claims[count] = claim
    inc count
  var first = 0
  while first < count:
    let
      claim = claims[first]
      unit = w.units[claim.index]
    case claim.action
    of ChopHit:
      var past = first + 1
      while past < count and claims[past].action == ChopHit and
          claims[past].site == claim.site: inc past
      w.resolveChops(claims.toOpenArray(first, past - 1))
      first = past
    of MineEntry:
      if unit.state == UnitToMine and unit.sourceId == claim.site:
        w.handleMineArrival(claim.index)
      inc first
    of HallEntry:
      if unit.state in {UnitToDropGold, UnitToDropWood, UnitDepositGold, UnitDepositWood} and
          unit.targetId == claim.site:
        w.handleDeposit(claim.index)
      inc first
    of TreeEntry:
      if unit.state == UnitToTree and w.map.tileIndex(unit.targetTile) == claim.site:
        w.handleTreeArrival(claim.index)
      inc first

## Units

proc scanDue(w: World, unit: Unit): bool {.inline.} =
  w.tick == 1 or w.tick mod AcquireStagger == unit.acquirePhase.int32

proc inHostileContact(w: World, unit: Unit): bool =
  ## Let both sides react immediately when unengaged units meet in melee.
  ## Only check the adjacent traffic cells between ordinary sight sweeps.
  if unit.targetId != NoEntity or trafficGrid.onlyOwner(unit.owner): return false
  for i in trafficGrid.foreignNeighbors(unit.body.pos, unit.owner):
    let other {.cursor.} = w.units[i]
    if other.hp > 0 and w.atWar(unit.owner, other.owner) and
        not other.isInsideBuilding and w.unitVisible(unit.owner, other):
      return true

proc tryAcquire(w: World, index: int32, defend = false,
    immediate = false): bool =
  ## Starts a chase if a visible enemy is in sight. Returns whether one was.
  ## Routine scans are staggered; a defeated target allows an immediate scan.
  if w.units[index].kind == PeonUnit and not w.units[index].attackMove and
      not w.units[index].standGround:
    return false
  if w.units[index].holdFire:
    return false
  if not immediate and not w.scanDue(w.units[index]) and
      not w.inHostileContact(w.units[index]):
    return false
  let target = w.acquireTarget(w.units[index], defend)
  if target == NoEntity or target == w.units[index].targetId:
    return false
  w.units[index].hasGoal = false
  w.units[index].blockedEndpointValid = false
  w.units[index].blockedApproachPaused = false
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
        FixedFineArrive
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
  w.clearOrder(w.units[index], failed)

proc entityArmorTenths(w: World, id: int32): int32 =
  ## Returns live unit armor or structure base armor plus completed shields.
  if id.isUnitId:
    let index = w.unitIndex(id)
    if index >= 0:
      let unit = w.units[index]
      return w.unitStats(unit.owner, unit.kind).armorTenths
  elif id.isBuildingId:
    let index = w.buildingIndex(id)
    if index >= 0:
      return w.buildingArmor(w.buildings[index]) * CombatStatScale
  0

proc roundCombatDamage(w: World, damageTenths: int32): int32 =
  ## Keep HP integral while preserving the average of fractional hits.
  ## Integral hits leave the random stream untouched.
  result = damageTenths div CombatStatScale
  let fraction = damageTenths mod CombatStatScale
  if fraction > 0 and w.rng.below(CombatStatScale) < fraction:
    inc result

proc towerAttackDamage(w: World, stats: TowerUpgradeStats, target: int32): int32 =
  ## WC2 tower damage rolls from ceil(half) through full after basic armor.
  ## A fully absorbed hit stays zero and does not advance the random stream.
  let maximum = w.roundCombatDamage(mitigatedDamageTenths(
    stats.basic * CombatStatScale, stats.piercing * CombatStatScale,
    w.entityArmorTenths(target)))
  if maximum > 0:
    result = w.rng.between((maximum + 1) div 2, maximum)

proc projectileDamage(w: World, shot: Projectile, target: int32): int32 =
  w.roundCombatDamage(mitigatedDamageTenths(shot.basicTenths,
    shot.piercingTenths, w.entityArmorTenths(target)))

proc comparePosition(a, b: FixedVec2): int {.inline.} =
  ## Assign simultaneous random rolls in spatial order, independent of
  ## insertion order. Damage still takes effect together after all rolls.
  cmp((a.x, a.y), (b.x, b.y))

proc compareVictims(w: World, a, b: int32): int =
  result = comparePosition(w.projectileTarget(a), w.projectileTarget(b))
  if result == 0:
    result = cmp(w.fairRank(a, 0), w.fairRank(b, 0))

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
  hits.sort(proc(a, b: int32): int = w.compareVictims(a, b))
  for id in hits:
    let damage = w.towerAttackDamage(stats, id) div stats.splashDivisor
    w.damageEntity(id, damage, attacker, origin)

proc applyStoneImpact(w: World, shot: Projectile, sourceTile: Tile2) =
  ## The stone hits what occupies its landing point. Everything nearby takes
  ## the usual piercing splash, even if the original target escaped.
  type Victim = tuple[id: int32, direct: bool]
  var hits: seq[Victim]
  for unit in w.units:
    if unit.state == UnitDying or unit.isInsideBuilding or
        unit.hp <= 0 or
        not catapultSplashContains(shot.destination, unit.body.pos):
      continue
    hits.add (unit.id, targetDistanceSquared(unit.body.pos, shot.destination) <=
      squaredRadius(unit.body.radius))
  for structure in w.buildings:
    if structure.state == BuildingDying or not w.atWar(shot.owner, structure.owner):
      continue
    let distance = footprintDistanceSquared(shot.destination, structure)
    if distance <= squaredRadius(CatapultSplashRadius):
      hits.add (structure.id, distance == 0)
  hits.sort(proc(a, b: Victim): int = w.compareVictims(a.id, b.id))
  for (id, direct) in hits:
    if shot.targetId == NoEntity and w.entityHostile(shot.owner, id):
      w.revealRangedShot(shot.sourceId, id, sourceTile, (1'i32, 1'i32))
    if direct:
      w.damageEntity(id, w.projectileDamage(shot, id), shot.owner, sourceTile,
        friendlyFire = id.isUnitId)
    else:
      w.damageEntity(id, shot.splash, shot.owner, shot.impactTile,
        friendlyFire = id.isUnitId)

proc catapultSplashTile*(shot: Projectile): Tile2 =
  ## Returns the tile containing a launched stone's locked impact point.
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
  ## Collect impacts after movement. Stones lock their landing
  ## point at launch. Other shots track until their victim dies or takes cover.
  w.projectileImpacts.setLen(0)
  var completedGroundAttacks: seq[Unit]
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
            completedGroundAttacks.add source
      if not targetAlive and shot.kind != SiegeStone:
        shot.targetId = NoEntity
    if shot.impactTick > w.tick:
      w.projectiles[kept] = shot
      inc kept
      continue

    w.projectileImpacts.add shot
  w.projectiles.setLen(kept)
  # Publish releases before clearing orders so a queued move cannot cancel
  # the stone that just left the catapult.
  for source in completedGroundAttacks:
    w.clearOrder(source, false)
  if w.projectileImpacts.len > 1:
    w.projectileImpacts.sort(proc(a, b: Projectile): int =
      result = comparePosition(a.origin, b.origin)
      if result == 0: result = comparePosition(a.destination, b.destination)
      if result == 0: result = cmp(a.kind, b.kind))
  for shot in w.projectileImpacts:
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
        w.damageEntity(target, w.projectileDamage(shot, target), shot.owner, sourceTile)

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
  unit.cancelAttackWindup()
  unit.cancelSpellWindup()
  w.cancelCatapultWindup(unit)

  if unit.state == UnitIdle:
    unit.autoAttacking = true
    unit.autoAttackOrigin = unit.body.pos
  if unit.targetId == NoEntity:
    unit.targetId = attacker.id
  unit.state = UnitChasing
  unit.animation = IdleAnimation
  unit.rangedRetreatUntil = w.tick + RangedRetreatTicks
  w.setGoal(index, destination, search = false)

proc combineHits(w: World, hits: openArray[CombatHit]): CombatHit =
  ## Hits are grouped by attacker. Credit the hostile player who dealt the
  ## most damage, breaking ties by home position, seed and tick. Friendly
  ## splash and natural decay can hurt the victim but never earn a kill.
  if hits.len == 1: return hits[0]
  result = CombatHit(target: hits[0].target, attacker: -1, origin: NoTile)
  let tile = w.entityTile(result.target)
  let salt = w.fairRank(tile.x, tile.y)
  var
    bestCredit = (false, 0'i64, 0'u64)
    bestMelee = (-1'i32, 0'u64)
    i = 0
    total = 0'i64
  while i < hits.len:
    let attacker = hits[i].attacker
    var
      contribution = 0'i64
      bestSource = (-1'i32, 0'u64)
      origin = NoTile
    while i < hits.len and hits[i].attacker == attacker:
      let
        hit = hits[i]
        rank = (hit.amount, w.fairRank(hit.origin.x, hit.origin.y, salt))
      contribution += hit.amount
      if rank > bestSource:
        bestSource = rank
        origin = hit.origin
      if hit.meleeSource != NoEntity and rank > bestMelee:
        bestMelee = rank
        result.meleeSource = hit.meleeSource
      result.slowRider = result.slowRider or hit.slowRider
      inc i
    total += contribution
    if attacker >= 0 and attacker < w.players.len and contribution > 0:
      let
        home = w.map.hallOrigin[attacker]
        credit = (w.entityHostile(attacker, result.target), contribution,
          w.fairRank(home.x, home.y, salt))
      if credit > bestCredit:
        bestCredit = credit
        result.attacker = attacker
        result.origin = origin
  result.amount = int32(clamp(total, int32.low.int64, int32.high.int64))

proc interruptConstruction(w: World, site: var Building) =
  ## Keep the paid site and the worker's orders. A replacement must wait too.
  site.constructionResumeTick = w.tick + ConstructionInterruptTicks
  let index = w.activeBuilderFor(site)
  if index < 0 or w.units[index].state != UnitBuilding: return
  let worker = w.units[index]
  worker.state = UnitToBuild
  worker.animation = IdleAnimation
  # If the perimeter is sealed, normal occupant recovery retries each tick.
  discard w.releaseConstructionOccupant(worker, site.id)

proc resolveCombatPhase(w: World) =
  ## Commit all HP changes before processing casualties. Only survivors
  ## react to hits, once per target, after every death has freed its space.
  w.collectingHits = false
  if w.hits.len == 0: return
  if w.hits.len > 1:
    w.hits.sort(proc(a, b: CombatHit): int =
      # Units precede structures so a dying builder cannot be reassigned.
      result = cmp(b.target, a.target)
      if result == 0: result = cmp(a.attacker, b.attacker))
  var first, kept: int
  while first < w.hits.len:
    let id = w.hits[first].target
    var finish = first + 1
    while finish < w.hits.len and w.hits[finish].target == id: inc finish
    let hit = w.combineHits(w.hits.toOpenArray(first, finish - 1))
    first = finish
    # A surrender or a cancelled foundation can remove an earlier target.
    if id.isUnitId:
      let i = w.unitIndex(id)
      if i < 0 or w.units[i].state == UnitDying: continue
      w.units[i].hp = max(0'i32, w.units[i].hp - hit.amount)
    else:
      let i = w.buildingIndex(id)
      if i < 0 or w.buildings[i].state == BuildingDying: continue
      w.buildings[i].hp = max(0'i32, w.buildings[i].hp - hit.amount)
    w.hits[kept] = hit
    inc kept
  w.hits.setLen(kept)
  for hit in w.hits:
    if hit.target.isUnitId:
      let i = w.unitIndex(hit.target)
      if w.units[i].hp > 0: continue
      if hit.attacker >= 0 and w.atWar(hit.attacker, w.units[i].owner):
        w.stats.add(int(hit.attacker), KillsMetric)
      w.killUnit(i)
    else:
      let i = w.buildingIndex(hit.target)
      if w.buildings[i].hp > 0: continue
      if hit.attacker >= 0 and w.atWar(hit.attacker, w.buildings[i].owner):
        w.stats.add(int(hit.attacker), StructuresMetric)
      w.razeBuilding(i)
  # Two survivors can request the same retreat tile. Neither unit ID nor
  # the aggregation order above should determine who gets it.
  if w.hits.len > 1:
    proc reactionRank(hit: CombatHit): uint64 =
      if not hit.target.isUnitId: return 0
      let position = w.units[w.unitIndex(hit.target)].body.pos
      w.fairRank(position.x.int32, position.y.int32)
    w.hits.sort(proc(a, b: CombatHit): int = cmp(reactionRank(a), reactionRank(b)))
  for hit in w.hits:
    if not hit.target.isUnitId:
      let site = addr w.buildings[w.buildingIndex(hit.target)]
      if site.state == BuildingUnderConstruction and hit.amount > 0 and
          hit.attacker >= 0 and w.atWar(hit.attacker, site.owner):
        w.interruptConstruction(site[])
      continue
    let i = w.unitIndex(hit.target)
    if w.units[i].hp <= 0: continue
    if hit.amount > 0 and hit.attacker >= 0:
      w.fleeWorker(i, hit.attacker, hit.origin)
    if hit.slowRider and w.units[i].kind == KnightUnit:
      w.units[i].soldierSlowUntil = w.tick + SoldierContactSlowTicks
    if hit.meleeSource != NoEntity:
      let source = w.unitIndex(hit.meleeSource)
      if source >= 0 and w.units[source].hp > 0:
        w.startRangedRetreat(hit.target, w.units[source])
  w.hits.setLen(0)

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
    point = FixedVec2Zero, opportunistic = false) =
  ## Starts one attack, optionally aimed at an explicit ground point.
  let
    unit = w.units[index]
    stats = w.unitStats(unit.owner, unit.kind)
    missed = stats.missPercent > 0 and w.rng.chance(stats.missPercent)
  if unit.kind.isRanged:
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
      impactTile: w.entityTile(target), basicTenths: stats.basicTenths,
      piercingTenths: stats.piercingTenths, splash: stats.splash, missed: missed,
      automatic: opportunistic or unit.autoAttacking or unit.attackMove)
    if kind == SiegeStone:
      shot.launchTick += CatapultWindupTicks
    else:
      w.launchProjectile(shot)
    w.projectiles.add shot
  elif not missed or target.isUnitId:
    # An attempted melee strike still triggers a ranged retreat on a miss.
    let damage = if missed: 0'i32
      else: w.roundCombatDamage(attackDamageTenths(stats, w.entityArmorTenths(target)))
    w.recordHit(target, damage, unit.owner, unit.tile, meleeSource = unit.id,
      slowRider = not missed and unit.kind == SoldierUnit)

proc aimTarget(w: World, unit: Unit, target: int32): bool =
  ## Faces the selected target, allowing siege engines time to line up a shot.
  let
    siege = unit.kind == CatapultUnit
    aim = if siege or (unit.kind == SoldierUnit and target.isUnitId): w.projectileTarget(target)
      else: tileCenter(w.entityTile(target))
    toward = aim - unit.body.pos
  if toward == FixedVec2Zero:
    return true
  let heading = angle(toward)
  turnToward(unit.body.facing, heading, if siege: CatapultTurnRate else: FixedPi)
  unit.applyBody()
  not siege or abs(shortestTurn(unit.body.facing, heading)) <= CatapultAimAngle

proc hasAttackMana(unit: Unit): bool =
  ## Ordinary magic projectiles spend mana just like directed attacks.
  not unit.kind.isCaster or unit.mana >= CasterAttackManaCost

proc beginTargetAttack(w: World, index, target, cooldown: int32,
    opportunistic = false) =
  ## Starts an aimed attack after its weapon and mana checks pass.
  let unit = w.units[index]
  unit.cooldown = cooldown
  if unit.kind == KnightUnit:
    unit.mountedAttackTick = w.tick
    unit.mountedAttackTarget = target
  unit.animation = if (unit.id + w.tick) mod 2 == 0: AttackAnimation
    else: AttackAlternateAnimation
  unit.animationTicks = 0
  if unit.kind == CatapultUnit:
    # Siege already tracks the aimed stone until its release.
    w.strikeTarget(index, target, opportunistic = opportunistic)
  else:
    unit.windupTarget = target
    unit.attackReleaseTick = w.tick + attackWindupTicks(unit.kind)

const SoldierWindupCompleteReach = SoldierSwordReach + 0.35'fx
  ## Small follow-through allowance so a melee swing started at contact lands
  ## against a moving target instead of cancelling on the final windup tick.

proc targetInWindupFinishRange(w: World, unit: Unit, id, rangeTiles: int32): bool =
  if unit.kind == SoldierUnit and id.isUnitId:
    let index = w.unitIndex(id)
    return index >= 0 and
      targetDistanceSquared(unit.body.pos, w.units[index].body.pos) <=
        squaredRadius(SoldierWindupCompleteReach)
  w.targetInAttackRange(unit, id, rangeTiles)

proc advanceAttackWindup(w: World, index: int32): bool =
  ## Keep the selected target through contact. Retargeting starts a new swing.
  let
    unit = w.units[index]
    target = unit.windupTarget
  if not w.entityAlive(target) or not w.entityHostile(unit.owner, target) or
      not w.entityVisible(unit.owner, target) or not unit.hasAttackMana or
      not w.targetInWindupFinishRange(unit, target, unitOf(unit.owner, unit.kind).rangeTiles):
    unit.cancelAttackWindup()
    return false
  if w.tick >= unit.attackReleaseTick:
    unit.attackReleaseTick = 0
    unit.windupTarget = NoEntity
    if unit.kind.isCaster:
      unit.mana -= CasterAttackManaCost
    w.strikeTarget(index, target, opportunistic = unit.state == UnitMoving)
  true

proc predictedTargetPosition(w: World, unit, target: Unit): FixedVec2 =
  ## Projects a moving target's position through this attacker's windup.
  let targetMoving = target.hasGoal and
    (target.state notin {UnitAttacking, UnitChopping, UnitBuilding,
      UnitRepairing, UnitDepositGold, UnitDepositWood, UnitInMine,
      UnitInHall, UnitDying} or
      (target.kind == KnightUnit and target.fireOnMove and
        target.state == UnitAttacking))
  if not targetMoving:
    return target.body.pos
  let hasWaypoints = target.path.len > 0 and target.pathIndex < target.path.len
  let nextPoint =
    if hasWaypoints:
      target.waypointPosition(target.path[target.pathIndex])
    else:
      tileCenter(target.goal) + target.goalOffset
  let delta = nextPoint - target.body.pos
  if delta == FixedVec2Zero:
    return target.body.pos
  let
    targetSpeed = w.unitMoveSpeed(target.owner, target.kind,
      carrying = target.carryGold > 0 or target.carryWood > 0)
    windupDist = targetSpeed * fixed(attackWindupTicks(unit.kind) + 1)
    travel =
      if hasWaypoints and target.pathIndex < target.path.high:
        windupDist
      else:
        min(windupDist, length(delta))
  target.body.pos + normalize(delta) * travel

proc targetInWindupRange(w: World, unit: Unit, id, rangeTiles: int32): bool =
  ## Ensures any pursuing attacker or caster closes far enough for its windup
  ## to finish before stopping against a moving target.
  if not w.targetInAttackRange(unit, id, rangeTiles):
    return false
  if unit.kind == CatapultUnit or unit.standGround or
      (unit.kind == ClericUnit and unit.autoAttacking) or
      (unit.kind == KnightUnit and unit.fireOnMove) or
      not id.isUnitId:
    return true
  let targetIndex = w.unitIndex(id)
  if targetIndex < 0:
    return false
  let
    target = w.units[targetIndex]
    predicted = w.predictedTargetPosition(unit, target)
  if predicted == target.body.pos:
    return true
  if unit.kind == SoldierUnit:
    targetDistanceSquared(unit.body.pos, predicted) <=
      squaredRadius(SoldierWindupCompleteReach) or
      targetDistanceSquared(unit.body.pos, target.body.pos) <= squaredRadius(0.55'fx)
  elif rangeTiles <= 1:
    let predictedTile = tile2(whole(predicted.x), whole(predicted.y))
    tileDistance(unit.tile, predictedTile) <= rangeTiles or
      targetDistanceSquared(unit.body.pos, target.body.pos) <= squaredRadius(0.55'fx)
  else:
    targetDistanceSquared(unit.body.pos, predicted) <=
      squaredRadius(rangedUnitRadius(rangeTiles))

proc tryFireOnMove(w: World, index: int32, support = false): bool =
  ## Attacks during Move without replacing its route or queue. Only shots pause.
  let unit = w.units[index]
  if unit.holdFire or unit.autoAttacking or not unit.hasGoal or
      (not support and (not unit.fireOnMove or unit.attackMove)):
    return false
  if unit.cooldown > 0 or not unit.hasAttackMana:
    return false
  let target = w.acquireTarget(unit, inRangeOnly = true)
  if target == NoEntity:
    return false
  if unit.kind.isRanged and unit.kind != CatapultUnit and
      not w.targetInWindupRange(unit, target, unitOf(unit.owner, unit.kind).rangeTiles):
    return false
  if unit.kind == KnightUnit:
    w.beginTargetAttack(index, target, unitOf(unit.owner, unit.kind).cooldownTicks,
      opportunistic = true)
    return false # Keep travelling on this very tick, without snapping the horse's aim.
  if not w.aimTarget(unit, target):
    unit.animation = IdleAnimation
    return true
  w.beginTargetAttack(index, target, unitOf(unit.owner, unit.kind).cooldownTicks,
    opportunistic = true)
  true

proc advanceNecrolyteSupport(w: World, index: int32): bool =
  ## Attack-move keeps a Necrolyte behind Soldiers on the same advance.
  ## In-range bolts use the normal weapon without switching into pursuit.
  let
    unit = w.units[index]
    forward = normalize(unit.waypointPosition(unit.attackMoveGoal) - unit.body.pos)
    across = fixedVec2(-forward.y, forward.x)
    shotRange = rangedUnitRadius(unitOf(unit.owner, ClericUnit).rangeTiles)
    screenGap = FixedFiveQuarters
  var
    screenLead = FixedScreenMinLead
    threatRank = (true, squaredRadius(shotRange))
    threat: Unit
  for otherIndex in trafficGrid.neighbors(unit.body.pos, radius = 4):
    let other = w.units[otherIndex]
    if other.hp <= 0 or other.isInsideBuilding: continue
    let delta = other.body.pos - unit.body.pos
    if other.owner == unit.owner:
      if other.kind == SoldierUnit and other.attackMove and
          tileDistance(unit.attackMoveGoal, other.attackMoveGoal) <= 4 and
          abs(dot(delta, across)) <= FixedScreenWidth:
        screenLead = max(screenLead, dot(delta, forward))
    elif w.atWar(unit.owner, other.owner):
      let adjacentMelee = tileDistance(unit.tile, other.tile) <= 1 and
        unitOf(other.owner, other.kind).rangeTiles == 1
      let rank = (not adjacentMelee, lengthSquared(delta))
      if (rank < threatRank or (rank == threatRank and threat != nil and
          w.winsTargetTie(unit.body.pos, other.id, threat.id))) and
          w.unitVisible(unit.owner, other):
        threat = other
        threatRank = rank
  if threat != nil and not unit.standGround and
      (not threatRank[0] or threatRank[1] < squaredRadius(FixedScreenThreat)):
    w.steerUnit(index, normalize(unit.body.pos - threat.body.pos) * FixedHalf)
    return true
  if w.tryFireOnMove(index, support = true): return true
  if threat != nil or (screenLead > FixedScreenMinLead and screenLead <= screenGap):
    unit.animation = IdleAnimation
    return true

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
      unit.blockedApproachPaused = false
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

proc handleCombat(w: World, index: int32, rescan = true) =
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
  if rescan and (unit.attackMove or unit.autoAttacking):
    let valid = w.entityAlive(target) and w.entityHostile(unit.owner, target) and
      w.entityVisible(unit.owner, target)
    if not valid and not unit.attackMove and unit.orderQueue.len > 0:
      w.finishCombat(index, false)
      return
    let readyToStrike = valid and unit.cooldown <= 0 and unit.hasAttackMana and
      w.targetInAttackRange(unit, target, stats.rangeTiles)
    if w.tryAcquire(index, defend = unit.autoAttacking,
        immediate = not valid or readyToStrike):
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
  if w.targetInWindupRange(unit, target, stats.rangeTiles):
    if unit.needsAttackMoveFallback(stats) and w.hasCombatSupport(unit) and
        w.startAttackMoveFallback(index, target):
      return
    w.units[index].state = UnitAttacking
    let riding = unit.kind == KnightUnit and unit.fireOnMove and
      not unit.standGround and target.isUnitId
    if not riding:
      w.units[index].hasGoal = false
      w.units[index].clearPath()
      if not w.aimTarget(unit, target):
        unit.animation = IdleAnimation
        return
    if unit.cooldown <= 0:
      if not unit.hasAttackMana:
        unit.animation = IdleAnimation
        return
      w.beginTargetAttack(index, target, stats.cooldownTicks)
    return
  w.units[index].state = UnitChasing
  if unit.standGround or (unit.kind == ClericUnit and unit.autoAttacking):
    unit.stopCombatMovement()
    unit.animation = IdleAnimation
    if unit.autoAttacking or unit.attackMove:
      w.finishCombat(index, false)
    return
  if target.isBuildingId and not unit.hasGoal and unit.repathCooldown <= 0:
    let structure = w.buildings[w.buildingIndex(target)]
    let approach = w.approachTile(structure.origin, structure.footprint, unit.tile, unit.id)
    if not w.map.inGrid(approach):
      w.finishCombat(index, true)
      return
    w.setGoal(index, approach)

proc startNextOrder(w: World, index: int32)

proc spellCooldownLeft*(w: World, caster: Unit, spell: SpellKind): int32 =
  ## Remaining simulation ticks for casting and command-card availability.
  case spell
  of PoisonCloudSpell:
    max(0'i32, max(caster.poisonCloudReadyTick, caster.spellReleaseTick) - w.tick)
  of FleshBindSpell: caster.healCooldown
  else: max(0'i32, caster.spellReleaseTick - w.tick)

proc readyToHeal(w: World, caster: Unit): bool =
  ## Manual and automatic healing share research, mana and cooldown rules.
  not w.over and caster.kind == ClericUnit and caster.hp > 0 and
    caster.state != UnitDying and not caster.isInsideBuilding and
    (not w.players[caster.owner].defeated or w.players[caster.owner].surrendered) and
    w.players[caster.owner].researchLevels[FleshBindResearch] > 0 and
    w.spellCooldownLeft(caster, FleshBindSpell) <= 0 and
    caster.mana >= fleshBindManaCost(1)

proc canHealPatient(w: World, caster, patient: Unit): bool =
  ## Recheck the patient for every caster, even within one Auto Heal pass.
  w.tick >= patient.healTargetReadyTick and
    patient.hp > 0 and patient.state != UnitDying and
    not patient.isInsideBuilding and
    (patient.owner == caster.owner or
      w.diplomacy.sharesVision(caster.owner, patient.owner)) and
    patient.hp < w.unitStats(patient.owner, patient.kind).hp and
    w.unitVisible(caster.owner, patient) and
    tileDistance(caster.tile, patient.tile) <= spellStats(FleshBindSpell).rangeTiles

proc healPatient(w: World, caster, patient: Unit) =
  ## Pays only for restored health; healing never replaces movement or orders.
  let restored = min(FleshBindMaxHeal,
    min(w.unitStats(patient.owner, patient.kind).hp - patient.hp,
      fleshBindAffordableHp(caster.mana)))
  patient.hp += restored
  caster.mana -= fleshBindManaCost(restored)
  caster.healingDoneHp += restored
  caster.healCooldown = FleshBindCooldownTicks
  patient.healTargetReadyTick = w.tick + FleshBindTargetCooldownTicks
  patient.healEffectTicks = FleshBindEffectTicks
  inc caster.castSerial

proc autoHealNearby(w: World, caster: Unit, patients: openArray[Unit]) =
  ## Prefer the lowest health fraction, then use the same fair target draw.
  if not caster.autoHeal or not w.readyToHeal(caster): return
  var patient: Unit
  for other in patients:
    if not w.canHealPatient(caster, other): continue
    if patient == nil:
      patient = other
    else:
      let
        otherRatio = int64(other.hp) * w.unitStats(patient.owner, patient.kind).hp
        patientRatio = int64(patient.hp) * w.unitStats(other.owner, other.kind).hp
      if otherRatio < patientRatio or
          (otherRatio == patientRatio and
            w.winsTargetTie(caster.body.pos, other.id, patient.id)):
        patient = other
  if patient != nil:
    w.healPatient(caster, patient)

proc advanceMagic(w: World, unit: Unit) =
  ## Advances mana, summon decay and healing timers.
  if unit.hp <= 0 or unit.state == UnitDying:
    return
  if unit.healCooldown > 0:
    dec unit.healCooldown
  if unit.healEffectTicks > 0:
    dec unit.healEffectTicks
  if isCaster(unit.kind):
    if unit.mana < CasterMaxMana:
      inc unit.manaRegenTicks
      if unit.manaRegenTicks >= casterManaRegenInterval(unit.kind):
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
        w.damageEntity(unit.id, SummonDecayDamage)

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
    w.clearOrder(unit, true)
    return
  let
    structure = w.buildings[target]
    maximum = structure.maxHp
  if structure.hp >= maximum:
    w.clearOrder(unit, false)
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
    w.clearOrder(unit, true)
    return
  w.players[unit.owner].gold -= WorkerRepairGold
  w.players[unit.owner].wood -= WorkerRepairWood
  w.buildings[target].hp = min(maximum, structure.hp + WorkerRepairHp)
  if w.buildings[target].hp >= maximum:
    w.clearOrder(unit, false)
  else:
    unit.stateTicks = WorkerRepairTicks
    unit.animation = AttackAnimation
    unit.animationTicks = 0

proc tryAutoRepair(w: World, index: int32): bool =
  ## Idle workers automatically repair nearby damaged friendly buildings when affordable.
  let unit = w.units[index]
  if unit.kind != PeonUnit or unit.hp <= 0 or unit.state != UnitIdle or
      unit.holdPosition or unit.standGround or
      unit.orderQueue.len > 0:
    return false
  if not w.scanDue(unit):
    return false
  if w.players[unit.owner].gold < WorkerRepairGold or
      w.players[unit.owner].wood < WorkerRepairWood:
    return false
  let sight = unitOf(unit.owner, unit.kind).sightTiles
  var
    bestIndex = -1'i32
    bestDistance = int32.high
    bestId = int32.high
  for i, structure in w.buildings:
    if structure.owner != unit.owner or structure.hp <= 0 or
        structure.hp >= structure.maxHp or
        structure.kind == GoldMineBuilding or
        structure.state != BuildingComplete:
      continue
    let distance = w.footprintDistance(unit.tile, structure)
    if distance > sight:
      continue
    if distance < bestDistance or
        (distance == bestDistance and w.winsTargetTie(unit.body.pos, structure.id, bestId)):
      bestIndex = int32(i)
      bestDistance = distance
      bestId = structure.id
  if bestIndex < 0:
    return false
  let structure = w.buildings[bestIndex]
  if adjacentToFootprint(structure.origin, structure.footprint,
      unit.tile.x.int32, unit.tile.y.int32):
    unit.state = UnitToRepair
    unit.targetId = structure.id
    w.handleRepair(index)
    return true
  if w.footprintGoal(index, structure.origin, structure.footprint):
    unit.state = UnitToRepair
    unit.targetId = structure.id
    return true
  false

proc updateBuildPlan(w: World, index: int32)

type StoneWarning = object
  center: FixedVec2
  impact: int32

proc stoneWarnings(w: World): seq[seq[StoneWarning]] =
  ## Only an airborne stone has a locked landing point.
  for shot in w.projectiles:
    if shot.catapultSplashTile == NoTile or shot.impactTick < w.tick: continue
    let phase = fixed(w.tick - shot.launchTick) / fixed(shot.impactTick - shot.launchTick)
    let position = cell(shot.origin + (shot.destination - shot.origin) * phase)
    if result.len == 0: result.setLen(w.players.len)
    for player in 0'i32 ..< w.players.len.int32:
      if shot.owner == player or w.visible(player, position.x, position.z):
        result[player].add StoneWarning(center: shot.destination, impact: shot.impactTick)

proc courseStaysClear(unit: Unit, warnings: openArray[StoneWarning]): bool =
  ## Release a normal Move early when its next leg stays on the safe side.
  if unit.state != UnitMoving or unit.attackMove or not unit.hasGoal: return false
  let
    start = unit.body.pos
    next = if unit.tile != unit.goal and unit.pathIndex < unit.path.len.int32:
        unit.routeWaypoint(unit.pathIndex)
      else: unit.waypointPosition(unit.goal)
  var knowsImpact = false
  for shot in warnings:
    if shot.impact == unit.dodgeUntil: knowsImpact = true
    if crossesDodgeBuffer(start, next, shot.center): return false
  knowsImpact

proc dodgeStep(kind: UnitKind, facing: var Fixed, velocity, heading: FixedVec2,
    speed: Fixed): FixedVec2 =
  ## Forecast and execution use the same straight-run acceleration and turning rules.
  if kind == KnightUnit:
    result = knightStep(facing, velocity, heading * fixed(4), heading, fixed(4), speed, speed)
    if result != FixedVec2Zero: facing = angle(result)
  else:
    turnToward(facing, angle(heading), BodyTurnRate)
    result = heading * speed

type DodgePlan = object
  steps: int32
  clearanceSq: int64

proc planEscape(w: World, unit: Unit, heading: FixedVec2, speed: Fixed,
    warnings: openArray[StoneWarning], limit: int32): DodgePlan =
  ## Stop at the requested buffer, or at the safest reachable point outside the blast.
  let
    preferred = squaredRadius(CatapultDodgeRadius)
    damage = squaredRadius(CatapultSplashRadius)
  var
    pos = unit.body.pos
    facing = unit.body.facing
    velocity = unit.knightVelocity
    clearanceAtImpacts = preferred
  for step in 1'i32 .. limit:
    let delta = dodgeStep(unit.kind, facing, velocity, heading, speed)
    let next = pos + delta
    if next != pos and not w.bodySegmentOpenFrom(unit, pos, next, true): break
    pos = next
    velocity = delta
    let tick = w.tick + step - 1
    var clearance = clearanceAtImpacts
    for warning in warnings:
      if warning.impact < tick: continue
      let distance = targetDistanceSquared(warning.center, pos)
      clearance = min(clearance, distance)
      if warning.impact == tick:
        # A route must also survive every earlier stone while still moving.
        clearanceAtImpacts = min(clearanceAtImpacts, distance)
    if clearanceAtImpacts <= damage: break
    if clearance > damage and clearance > result.clearanceSq:
      result = DodgePlan(steps: step, clearanceSq: clearance)
      if clearance == preferred: break

proc advanceStoneDodge(w: World, index: int32, shots: openArray[StoneWarning]): bool =
  let unit = w.units[index]
  if not unit.selfPreservation or not unit.kind.canDodgeCatapultShots or unit.isInsideBuilding or
      unit.constructionSiteId != NoEntity: return false
  let
    dodging = unit.dodgeUntil >= w.tick
    preferred = squaredRadius(CatapultDodgeRadius)
    damage = squaredRadius(CatapultSplashRadius)
    trigger = if dodging: preferred else: damage
  var
    threatened = false
    until = w.tick
  for shot in shots:
    if targetDistanceSquared(shot.center, unit.body.pos) <= trigger:
      threatened = true
      until = max(until, shot.impact)
  if not threatened and not dodging: return false
  if not threatened and not unit.hasDodgePost and unit.courseStaysClear(shots): return false
  let speed = w.moveSpeed(unit)
  if threatened:
    var nearby: seq[StoneWarning]
    var standingClearance = preferred
    for shot in shots:
      # Positions outside the maximum travel envelope cannot affect this escape.
      let travel = speed * fixed(shot.impact - w.tick + 1)
      let distance = targetDistanceSquared(unit.body.pos, shot.center)
      if distance <= squaredRadius(CatapultDodgeRadius + travel):
        nearby.add shot
        until = max(until, shot.impact)
        standingClearance = min(standingClearance, distance)
    # Staying put is a valid fallback once the unit has cleared the actual blast.
    var
      best = DodgePlan(clearanceSq: standingClearance)
      direction = FixedVec2Zero
    template consider(candidate: FixedVec2) =
      let heading = candidate
      if heading != FixedVec2Zero:
        let limit = if best.clearanceSq == preferred: best.steps - 1 else: until - w.tick + 1
        let plan = w.planEscape(unit, heading, speed, nearby, limit)
        if plan.clearanceSq > best.clearanceSq or
            (plan.clearanceSq == preferred and plan.steps < best.steps):
          best = plan
          direction = heading
    if dodging: consider(unit.dodgeDirection)
    if best.clearanceSq < preferred:
      # Keep following the active order when it gets the full buffer in time.
      consider(unit.movementDirection())
    if best.clearanceSq < preferred:
      if unit.kind == KnightUnit: consider(normalize(unit.knightVelocity))
      for shot in nearby:
        consider(normalize(unit.body.pos - shot.center))
      for offset in StepOffsets:
        consider(normalize(fixedVec2(fixed(offset[0]), fixed(offset[1]))))
    if best.clearanceSq <= damage: return false
    if unit.standGround and not dodging and not unit.hasDodgePost:
      unit.hasDodgePost = true
      unit.dodgePost = unit.body.pos
    unit.dodgeDirection = direction
    unit.dodgeMoveUntil = w.tick + best.steps - 1
    unit.dodgeUntil = max(unit.dodgeUntil, until)
  if w.tick <= unit.dodgeMoveUntil:
    let delta = dodgeStep(unit.kind, unit.body.facing, unit.knightVelocity,
      unit.dodgeDirection, speed)
    let before = unit.body.pos
    if delta != FixedVec2Zero and w.bodySegmentOpen(unit, before + delta):
      unit.body.pos += delta
    if unit.kind == KnightUnit: unit.acceptKnightStep(before)
    unit.applyBody()
    unit.animation = if before != unit.body.pos: RunAnimation else: IdleAnimation
  elif unit.kind == KnightUnit:
    w.coastKnight(unit)
  else:
    unit.animation = IdleAnimation
  true

proc resumeAfterDodge(w: World, index: int32) =
  let unit = w.units[index]
  # A safe Move can resume early. Keep watching through impact so a shove
  # back inside the buffer triggers another step to safety.
  if w.tick > unit.dodgeUntil or not unit.selfPreservation:
    unit.dodgeUntil = 0
  if unit.dodgeMoveUntil == 0: return
  unit.dodgeMoveUntil = 0
  unit.dodgeDirection = FixedVec2Zero
  if unit.state == UnitChopping:
    # A dodge interrupts the swing even if the worker stays beside the tree.
    if tileDistance(unit.tile, unit.targetTile) > 1:
      w.beginTreeTrip(index, w.map.tileIndex(unit.targetTile))
    else:
      unit.stateTicks = ChopTicks
  elif unit.state == UnitBuilding:
    let site = w.buildingIndex(unit.targetId)
    if site >= 0 and not constructionInRange(w.buildings[site], unit):
      unit.state = UnitToBuild
      discard w.footprintGoal(index, w.buildings[site].origin, w.buildings[site].footprint)
  elif unit.hasGoal and (unit.pathIndex >= unit.path.len.int32 or
      not w.routeSegmentOpen(unit, unit.routeWaypoint(unit.pathIndex))):
    # Resume the saved order from the actual position after stepping aside.
    unit.clearPath()
    unit.blockedEndpointValid = false
    unit.blockedApproachPaused = false
    unit.repathCooldown = 0

proc returnToDodgePost(w: World, index: int32, shots: openArray[StoneWarning]): bool =
  let unit = w.units[index]
  if not unit.hasDodgePost: return false
  if unit.body.pos == unit.dodgePost:
    unit.hasDodgePost = false
    unit.knightVelocity = FixedVec2Zero
    return false
  if not w.bodyGroundOpen(unit, unit.dodgePost):
    # A new foundation may have permanently taken the spot.
    unit.hasDodgePost = false
    return false
  if unit.selfPreservation:
    for shot in shots:
      if not catapultSplashContains(shot.center, unit.body.pos) and
          crossesDodgeBuffer(unit.body.pos, unit.dodgePost, shot.center):
        unit.animation = IdleAnimation
        return true
  w.steerUnit(index, unit.dodgePost - unit.body.pos)
  true

proc advanceUnitPursuit(w: World, index: int32): bool =
  ## Steer to the visible target's body. Keep path searches for terrain detours.
  let unit = w.units[index]
  let riding = unit.kind == KnightUnit and unit.fireOnMove
  if unit.standGround or unit.pursuingLastSeen or not unit.targetId.isUnitId or
      (unit.state != UnitChasing and not (riding and unit.state == UnitAttacking)) or
      not w.entityVisible(unit.owner, unit.targetId):
    return false
  let target = w.units[w.unitIndex(unit.targetId)]
  if not riding and w.targetInWindupRange(unit, target.id,
      unitOf(unit.owner, unit.kind).rangeTiles):
    return false

  let point = target.body.pos
  let goal = target.tile
  let offset = point - tileCenter(goal)
  if w.routeSegmentOpen(unit, point):
    unit.goal = goal
    unit.goalOffset = offset
    unit.hasGoal = true
    unit.blockedEndpointValid = false
    unit.blockedApproachPaused = false
    unit.repathCooldown = 0
    unit.clearPath()
    let toward = point - unit.body.pos
    w.steerUnit(index, toward, nextSegment = (if riding: toward else: FixedVec2Zero))
    return true

  if not unit.hasGoal or unit.goal != goal:
    # Keep the remainder of a usable detour while the path queue updates it.
    w.setGoal(index, goal, offset, keepPath = true)
  else:
    let legalOffset = w.legalGoalOffset(unit, goal, offset)
    if unit.goalOffset != legalOffset:
      unit.goalOffset = legalOffset
      discard w.retargetRoute(unit)

proc advanceSpellWindup(w: World, unit: Unit): bool {.inline.} =
  ## Stay committed until release unless an order or forced movement interrupts.
  if unit.spellReleaseTick == 0: return false
  unit.animation = AttackAnimation
  unit.animationTicks = SpellWindupTicks - (unit.spellReleaseTick - w.tick)
  true

proc approachConstruction(w: World, index: int32, site: Building) =
  ## New orders and arriving builders observe the same site cooldown.
  let worker = w.units[index]
  if not site.constructionInRange(worker):
    if not worker.hasGoal:
      discard w.footprintGoal(index, site.origin, site.footprint)
    return
  worker.hasGoal = false
  worker.clearPath()
  if w.tick < site.constructionResumeTick:
    worker.animation = IdleAnimation
    return
  worker.state = UnitBuilding
  if covers(site.origin, site.footprint, worker.tile.x.int32, worker.tile.y.int32):
    worker.constructionSiteId = site.id

proc advanceUnit(w: World, index: int32, warnings: openArray[StoneWarning],
    claims: var ResourceClaims) =
  ## Runs one unit for one tick.
  let unit = w.units[index]
  w.advanceMagic(unit)
  if unit.constructionSiteId != NoEntity:
    if not w.workingConstructionOccupant(unit) and
        not w.releaseConstructionOccupant(unit): return
  if unit.state notin {UnitDying, UnitInMine, UnitInHall} and
      not w.workingConstructionOccupant(unit) and
      not w.bodyGroundOpen(unit, unit.body.pos):
    unit.knightVelocity = FixedVec2Zero
    return
  if w.units[index].state == UnitDying:
    inc w.units[index].animationTicks
    dec w.units[index].deathTicks
    return

  if unit.kind == KnightUnit:
    w.applySoldierContactSlow(unit)
  if unit.hasAttackLastSeen and w.entityVisible(unit.owner, unit.targetId):
    # Keep sightings current even during a weapon windup or ranged retreat.
    unit.attackLastSeen = w.units[w.unitIndex(unit.targetId)].body.pos
  inc w.units[index].animationTicks
  if unit.cooldown > 0:
    # Recover every other tick during contact, then resume the same cooldown.
    if not w.slowedBySoldier(unit) or w.tick mod 2 == 0:
      dec unit.cooldown
    # An uninterrupted shot holds the chassis still through its release tick.
    if unit.kind == CatapultUnit and
        unit.cooldown >= unitOf(unit.owner, unit.kind).cooldownTicks -
          CatapultWindupTicks:
      return
  if (warnings.len > 0 or unit.dodgeUntil >= w.tick) and w.advanceStoneDodge(index, warnings):
    unit.cancelAttackWindup()
    unit.cancelSpellWindup()
    return
  if w.returnToDodgePost(index, warnings):
    return
  if unit.dodgeUntil != 0:
    w.resumeAfterDodge(index)
  if w.advanceRangedRetreat(index):
    return
  if w.advanceSpellWindup(unit):
    return
  if unit.attackReleaseTick != 0 and w.advanceAttackWindup(index):
    if unit.kind == KnightUnit and unit.fireOnMove:
      if not w.advanceUnitPursuit(index):
        w.advanceMovement(index)
    return
  if w.units[index].state == UnitIdle:
    w.startNextOrder(index)
  if w.units[index].repathCooldown > 0:
    dec w.units[index].repathCooldown

  let tile = w.units[index].tile
  case w.units[index].state
  of UnitDying:
    return
  of UnitInMine, UnitInHall:
    # Stay inside for the whole attack and movement phase.
    return
  of UnitChopping:
    w.handleChopping(index, claims)
    return
  of UnitBuilding:
    let site = w.buildingIndex(w.units[index].targetId)
    if site < 0 or w.buildings[site].state != BuildingUnderConstruction:
      w.clearOrder(w.units[index], site < 0)
    else:
      w.units[index].animation = AttackAnimation
    return
  of UnitRepairing:
    w.handleRepair(index)
    return
  of UnitDepositGold, UnitDepositWood:
    w.claimResource(claims, index)
    return
  of UnitIdle:
    if w.coastKnight(unit):
      return
    w.units[index].animation = IdleAnimation
    if w.tryAutoRepair(index):
      return
    w.autoAcquire(index)
    if w.units[index].state == UnitIdle:
      return
  of UnitAttacking, UnitChasing:
    w.handleCombat(index)
  of UnitMoving:
    if unit.attackMoveFallingBack:
      if w.scanDue(unit) and
          (not unit.needsAttackMoveFallback(unitOf(unit.owner, unit.kind)) or
            not w.hasCombatSupport(unit)):
        unit.attackMoveFallingBack = false
        w.finishCombat(index, false)
      elif unit.hasGoal and (unit.arrivedAt(unit.goal) or
          (w.retainedBlockedEndpoint(unit) and unit.arrivedAt(unit.blockedEndpoint))):
        unit.holdAttackMoveFallback()
    elif unit.kind == ClericUnit and unit.attackMove:
      if unit.movementArrived(unit.goal):
        w.clearOrder(unit, false)
        return
    elif unit.attackMove and w.tryAcquire(index):
      w.handleCombat(index, rescan = false)
    elif unit.movementArrived(unit.goal):
      # A completed Move is idle, not a permanent Hold. Queued successors
      # start before idle acquisition on the next tick.
      w.clearOrder(w.units[index], false)
      return
    elif w.tryFireOnMove(index):
      return
  of UnitToMine:
    let mine = w.buildingIndex(w.units[index].sourceId)
    if mine < 0:
      w.clearOrder(w.units[index], true)
      return
    if adjacentToFootprint(
      w.buildings[mine].origin,
      w.buildings[mine].footprint,
      int32(tile.x),
      int32(tile.y)
    ):
      w.claimResource(claims, index)
      return
    unit.stateTicks = 0
  of UnitToTree:
    let treeIndex = w.map.tileIndex(w.units[index].targetTile)
    if w.knownTreeWood(unit.owner, treeIndex) <= 0 or tileDistance(tile, unit.targetTile) <= 1:
      w.claimResource(claims, index)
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
      w.claimResource(claims, index)
      return
  of UnitToBuild:
    if unit.hasBuildPlan:
      w.updateBuildPlan(index)
    else:
      let site = w.buildingIndex(unit.targetId)
      if site < 0 or w.buildings[site].state != BuildingUnderConstruction or
          w.buildings[site].builderId != unit.id:
        w.clearOrder(unit, true)
      else:
        w.approachConstruction(index, w.buildings[site])
    if unit.state != UnitToBuild or not unit.hasGoal:
      return
  of UnitToRepair:
    w.handleRepair(index)
    if unit.state != UnitToRepair:
      return

  let before = unit.body.pos
  let velocity = unit.knightVelocity
  let pursuing = w.advanceUnitPursuit(index)
  let supporting = unit.kind == ClericUnit and unit.attackMove and unit.state == UnitMoving and
    w.advanceNecrolyteSupport(index)
  if not pursuing and not supporting:
    w.advanceMovement(index)
  if warnings.len > 0 and unit.selfPreservation and unit.kind.canDodgeCatapultShots and unit.body.pos != before:
    # A unit already clear can let a landing stone pass before crossing the edge.
    # Mounted units must have room to brake with their existing velocity.
    for shot in warnings:
      if shot.impact != w.tick or not catapultSplashContains(shot.center, unit.body.pos) or
          catapultSplashContains(shot.center, before): continue
      var stopAt = before
      if unit.kind == KnightUnit:
        stopAt += normalize(velocity) * max(FixedZero, length(velocity) - KnightBraking)
        if not w.bodySegmentOpenFrom(unit, before, stopAt, true): stopAt = before
        if catapultSplashContains(shot.center, stopAt): continue
      unit.body.pos = stopAt
      if unit.kind == KnightUnit: unit.acceptKnightStep(before)
      unit.applyBody()
      unit.fromTile = tile
      unit.animation = if stopAt == before: IdleAnimation else: RunAnimation
      break

## Structures

proc unitCount*(w: World, player: int32): int32 =
  ## Counts a player's living units.
  for unit in w.units:
    if unit.owner == player and unit.state != UnitDying:
      inc result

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
  var best = (TargetPriority.high, int64.high)
  for other in w.units:
    if other.hp <= 0 or not w.atWar(tower.owner, other.owner) or
        not w.unitVisible(tower.owner, other):
      continue
    let distance = targetDistanceSquared(center, other.body.pos)
    if distance < minimumSquared or distance > maximumSquared:
      continue
    let rank = (other.kind.targetPriority, distance)
    if rank < best or (rank == best and w.winsTargetTie(center, other.id, result)):
      best = rank
      result = other.id
  if result != NoEntity: return
  for other in w.buildings:
    if other.hp <= 0 or other.state == BuildingDying or
        not w.atWar(tower.owner, other.owner) or
        not w.buildingVisible(tower.owner, other):
      continue
    let distance = footprintDistanceSquared(center, other)
    if distance < minimumSquared or distance > maximumSquared:
      continue
    let rank = (other.kind.targetPriority, distance)
    if rank < best or (rank == best and w.winsTargetTie(center, other.id, result)):
      best = rank
      result = other.id

proc constructionHp(building: Building, remaining: int32): int32 =
  ## Returns the health an undamaged site has earned at this stage.
  let
    total = max(1'i32, building.buildTotal)
    built = total - clamp(remaining, 0'i32, total)
  max(1'i32, int32(int64(building.maxHp) * int64(built) div int64(total)))

proc canFundTraining(w: World, owner: int32, stats: UnitStats): bool =
  let side = addr w.players[owner]
  side.gold >= stats.gold and side.wood >= stats.wood

proc hasTrainingFood*(w: World, player: int32, kind: UnitKind): bool =
  ## Food is needed when a finished trainee leaves its producer.
  if w == nil or player < 0 or player >= w.players.len: return false
  let side = addr w.players[player]
  side.foodUsed + unitOf(player, kind).food <= side.foodCap

proc payTrainingCost(w: World, owner: int32, stats: UnitStats) =
  w.players[owner].gold -= stats.gold
  w.players[owner].wood -= stats.wood

proc resetTrainingClock(building: var Building, instant: bool) =
  building.trainTicks =
    if building.queueLength > 0 and building.queueFunding[0] != TrainingWaiting and
        not instant:
      unitOf(building.owner, UnitKind(building.queue[0] - 1)).trainTicks
    else:
      0

proc queuedProductionCount*(building: Building): int32 =
  building.queueLength + building.researchQueue.len.int32

proc researchComesFirst*(building: Building,
    trainingIndex = 0, researchIndex = 0): bool =
  ## Funded trainees lead, then unpaid research and trainees follow ticket order.
  researchIndex < building.researchQueue.len and
    (trainingIndex >= building.queueLength or
      (building.queueFunding[trainingIndex] == TrainingWaiting and
        building.researchQueue[researchIndex].ticket < building.queueTickets[trainingIndex]))

proc queueTraining(w: World, building: var Building, kind: UnitKind,
    funding: TrainingFunding) =
  let owner = building.owner
  var slot = building.queueLength
  if funding == TrainingFunded:
    # Paid work can run while unpaid entries wait for funding.
    while slot > 0 and building.queueFunding[slot - 1] == TrainingWaiting:
      building.queue[slot] = building.queue[slot - 1]
      building.queueTickets[slot] = building.queueTickets[slot - 1]
      building.queueFunding[slot] = building.queueFunding[slot - 1]
      dec slot
  inc w.players[owner].lastTrainingTicket
  let ticket = w.players[owner].lastTrainingTicket
  building.queue[slot] = uint8(kind.ord + 1)
  building.queueTickets[slot] = ticket
  building.queueFunding[slot] = funding
  inc building.queueLength
  if funding == TrainingWaiting:
    w.deferPurchase(owner, building.id)
  if slot == 0:
    building.resetTrainingClock(w.instantTraining)

proc removeTrainingSlot(w: World, building: var Building, slot: int32) =
  for next in slot ..< building.queueLength - 1:
    building.queue[next] = building.queue[next + 1]
    building.queueTickets[next] = building.queueTickets[next + 1]
    building.queueFunding[next] = building.queueFunding[next + 1]
  dec building.queueLength
  building.queue[building.queueLength] = 0
  building.queueTickets[building.queueLength] = 0
  building.queueFunding[building.queueLength] = TrainingFunded
  if slot == 0:
    building.resetTrainingClock(w.instantTraining)

proc fundDeferredTraining(w: World, index: int32, stats: UnitStats) =
  let building = addr w.buildings[index]
  w.payTrainingCost(building.owner, stats)
  building.queueFunding[0] = TrainingDeferredFunded
  building[].resetTrainingClock(w.instantTraining)

proc canTrain*(w: World, buildingId: int32, kind: UnitKind, deferred = false): bool

proc advanceTraining(w: World, building: var Building) =
  ## Finish the work on schedule and hold the completed trainee until it can spawn.
  if building.queueLength == 0 or building.queueFunding[0] == TrainingWaiting:
    return
  if building.trainTicks > 0:
    dec building.trainTicks
  if building.trainTicks > 0: return
  let
    owner = building.owner
    kind = UnitKind(building.queue[0] - 1)
  if not w.hasTrainingFood(owner, kind) or w.unitCount(owner) >= UnitsPerPlayer:
    return
  let destination = w.trainingExit(building)
  if not w.map.inGrid(destination.spawn): return
  let
    repeat = building.repeatTraining
    id = w.spawnUnit(owner, kind, destination.spawn)
  w.players[owner].foodUsed += unitOf(owner, kind).food
  inc w.players[owner].unitsTrained
  w.removeTrainingSlot(building, 0)
  if repeat and w.canTrain(building.id, kind, deferred = true):
    w.queueTraining(building, kind, TrainingWaiting)
  if building.hasRally:
    w.followRally(w.unitIndex(id), building, destination)

proc advanceBuilding(w: World, index: int32): bool =
  ## Runs construction, research, training, and a tower's installed weapon.
  ## Reports when a building finishes construction and begins providing sight.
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
      w.clearOrder(w.units[builderIndex], false)
      w.recomputeFoodCap(w.buildings[index].owner)
      let worker = w.units[builderIndex]
      if worker.orderQueue.len > 0 and worker.orderQueue[0].kind == ActionBuild:
        w.startNextOrder(builderIndex)
      return true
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

  w.advanceTraining(w.buildings[index])

  let tower = w.buildings[index]
  if tower.kind != TowerBuilding or tower.towerUpgrade == NoTowerUpgrade:
    return
  let stats = towerUpgradeStats(tower.towerUpgrade)
  if w.buildings[index].cooldown > 0:
    dec w.buildings[index].cooldown
  if w.buildings[index].cooldown > 0 or w.tick mod TowerStagger !=
      int32(w.scanRank(2 * tower.origin.x.int32 + tower.footprint.width,
        2 * tower.origin.y.int32 + tower.footprint.depth,
        atBirth = false) mod TowerStagger.uint64):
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
    for bi in 0 ..< w.buildings.len:
      let structure = addr w.buildings[bi]
      if structure.owner == player and structure.kind == required and
          structure.state == BuildingComplete:
        found = true
        break
    if not found:
      return false
  true

proc ownedProducer(w: World, player, buildingId: int32): ptr Building

proc canUpgradeTower*(w: World, player, buildingId, upgradeValue: int32,
    deferred = false): bool =
  ## Allows one permanent weapon choice on an owned base tower, or queues it
  ## unpaid via deferred funding (including while under construction).
  if w == nil or player < 0 or player >= w.players.len or w.over or
      w.players[player].defeated or
      upgradeValue notin 1'i32 .. TowerUpgrade.high.ord.int32:
    return false
  let building = w.ownedProducer(player, buildingId)
  if building == nil or building.kind != TowerBuilding or
      building.towerUpgrade != NoTowerUpgrade or
      building.towerUpgradeTarget != NoTowerUpgrade or
      building.towerUpgradeTicks > 0:
    return false
  if deferred:
    return true
  if building.state != BuildingComplete or building.researchTicks > 0 or
      building.queueLength > 0:
    return false
  let stats = towerUpgradeStats(TowerUpgrade(upgradeValue))
  w.players[player].gold >= stats.gold and w.players[player].wood >= stats.wood and
    w.techMet(player, stats.requires)

proc applyUpgradeTower*(w: World, player, buildingId, upgradeValue: int32,
    deferred = false): bool =
  ## Pays once and starts work, or queues unpaid funding when deferred.
  if not w.canUpgradeTower(player, buildingId, upgradeValue, deferred): return false
  let
    building = w.ownedProducer(player, buildingId)
    upgrade = TowerUpgrade(upgradeValue)
  if deferred:
    building.towerUpgradeTarget = upgrade
    building.towerUpgradeTicks = 0
    building.towerUpgradeTotal = 0
    w.deferPurchase(player, buildingId)
    return true
  let stats = towerUpgradeStats(upgrade)
  w.players[player].gold -= stats.gold
  w.players[player].wood -= stats.wood
  building.towerUpgradeTarget = upgrade
  building.towerUpgradeTicks = stats.ticks
  building.towerUpgradeTotal = stats.ticks
  building.cooldown = 0
  true

proc researchLevel*(w: World, player: int32, kind: ResearchKind): int32 =
  if player >= 0 and player < w.players.len:
    result = w.players[player].researchLevels[kind]

proc researchInProgress*(w: World, player: int32, kind: ResearchKind): bool =
  for bi in 0 ..< w.buildings.len:
    let building = addr w.buildings[bi]
    if building.owner == player and building.state == BuildingComplete and
        building.hp > 0 and building.researchTicks > 0 and
        building.researchKind == kind: return true

proc nextResearchLevel*(w: World, player: int32, kind: ResearchKind,
    deferred = false): int32 =
  ## Reserves only the available number of ranks. A waiting job resolves its
  ## actual rank when it starts, including after cancelling an earlier job.
  if w == nil or player < 0 or player >= w.players.len:
    return 0
  let
    current = w.researchLevel(player, kind)
    maximum = researchMaxLevel(kind)
  if current >= maximum:
    return 0
  var planned = current
  for bi in 0 ..< w.buildings.len:
    let building = addr w.buildings[bi]
    if building.owner != player or building.kind != researchBuilding(kind) or
        building.state == BuildingDying:
      continue
    if building.researchTicks > 0 and building.researchKind == kind:
      inc planned
    for order in building.researchQueue:
      if order.kind == kind:
        inc planned
  for building in w.ghostProducers.values:
    if building.owner != player or building.kind != researchBuilding(kind):
      continue
    for order in building.researchQueue:
      if order.kind == kind:
        inc planned
  if planned < maximum:
    result = (if deferred: planned else: current) + 1

proc canResearch*(w: World, player, buildingId: int32,
    kind: ResearchKind, deferred = false): bool =
  let building = w.ownedProducer(player, buildingId)
  if building == nil or w.over or w.players[player].defeated or
      building.kind != researchBuilding(kind):
    return false
  let level = w.nextResearchLevel(player, kind, deferred)
  if level == 0:
    return false
  if deferred:
    return building[].queuedProductionCount() < QueueSlots
  if building.state != BuildingComplete or building.researchTicks > 0 or
      building.queueLength > 0 or building.towerUpgradeTicks > 0 or
      w.researchInProgress(player, kind):
    return false
  let cost = researchStats(kind, level)
  w.players[player].gold >= cost.gold and w.players[player].wood >= cost.wood and
    w.techMet(player, BuildingTable[building.kind].requires)

proc startResearch(w: World, building: var Building, kind: ResearchKind) =
  let player = building.owner
  let level = w.researchLevel(player, kind) + 1
  let cost = researchStats(kind, level)
  w.players[player].gold -= cost.gold
  w.players[player].wood -= cost.wood
  building.researchKind = kind
  building.researchLevel = level
  building.researchTicks = cost.ticks
  building.researchTotal = cost.ticks

proc applyResearch*(w: World, player, buildingId, kindValue: int32,
    deferred = false): bool =
  if kindValue notin 0'i32 .. ResearchKind.high.ord.int32: return false
  let kind = ResearchKind(kindValue)
  if not w.canResearch(player, buildingId, kind, deferred): return false
  let building = w.ownedProducer(player, buildingId)
  if deferred:
    inc w.players[player].lastTrainingTicket
    building.researchQueue.add ResearchOrder(
      kind: kind, ticket: w.players[player].lastTrainingTicket)
    w.deferPurchase(player, buildingId)
  else:
    w.startResearch(building[], kind)
  true

proc applyCancelResearch*(w: World, player, buildingId, ticket: int32): bool =
  ## Cancels an exact waiting research order without touching active research.
  let building = w.ownedProducer(player, buildingId)
  if building == nil or ticket <= 0: return false
  for i, order in building.researchQueue:
    if order.ticket == ticket:
      building.researchQueue.delete(i)
      w.retireDeferredPurchase(player, buildingId)
      return true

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
  for bi in 0 ..< w.buildings.len:
    let mine = addr w.buildings[bi]
    if mine.kind != GoldMineBuilding or mine.hp <= 0 or
        mine.state == BuildingDying:
      continue
    for dy in 0'i32 ..< size.depth:
      for dx in 0'i32 ..< size.width:
        if inMineExclusion(x + dx, y + dy, mine.origin, mine.footprint):
          return false
  true

proc buildTileOpen(w: World, x, y, observer: int32): bool =
  if not w.map.inGrid(x, y): return false
  let index = w.map.tileIndex(x, y)
  w.map.buildableTerrain(index) and w.knownBlocker(observer, index) == NoEntity

proc canPlace*(w: World, kind: BuildingKind, x, y: int32): bool =
  ## Checks terrain, occupancy, and town hall clearance from gold mines.
  if not w.mineClearance(kind, x, y): return false
  let size = BuildingTable[kind].footprint
  for tileY in y ..< y + size.depth:
    for tileX in x ..< x + size.width:
      if not w.buildTileOpen(tileX, tileY, -1) or
          w.occupancy[w.map.tileIndex(tileX, tileY)] != NoEntity:
        return false
  true

proc openBuildGround(w: World, origin: Tile2, kind: BuildingKind,
    observer = -1'i32): bool =
  if not w.mineClearance(kind, origin.x.int32, origin.y.int32): return false
  let size = BuildingTable[kind].footprint
  for y in origin.y.int32 ..< origin.y.int32 + size.depth:
    for x in origin.x.int32 ..< origin.x.int32 + size.width:
      if not w.buildTileOpen(x, y, observer): return false
  true

proc canStepAsideForBuild*(unit: Unit, player, builderId: int32): bool {.inline.} =
  ## Own movable units yield space for friendly building foundations.
  unit.id != builderId and unit.owner == player and unit.hp > 0 and
    unit.state notin {UnitDying, UnitInMine, UnitInHall, UnitBuilding}

proc canPlace*(w: World, player: int32, kind: BuildingKind, x, y: int32,
    builderId = NoEntity, planning = false): bool =
  ## Planning uses the player's current sight. A paid foundation needs clear ground.
  if kind == TownHallBuilding and not w.canFoundTownHall(player):
    return false
  if builderId == NoEntity and not planning: return w.canPlace(kind, x, y)
  if builderId != NoEntity:
    let index = w.unitIndex(builderId)
    if index < 0: return false
    let builder {.cursor.} = w.units[index]
    if builder.owner != player or builder.kind != PeonUnit or builder.hp <= 0 or
        builder.state in {UnitDying, UnitInMine, UnitInHall}: return false
  let size = BuildingTable[kind].footprint
  if not w.map.inGrid(x, y) or not w.map.inGrid(x + size.width - 1, y + size.depth - 1):
    return false
  let origin = tile2(x, y)
  if not w.openBuildGround(origin, kind, if planning: player else: -1): return false
  for tileY in y ..< y + size.depth:
    for tileX in x ..< x + size.width:
      let occupant = w.occupancy[w.map.tileIndex(tileX, tileY)]
      if occupant == NoEntity or occupant == builderId: continue
      if planning:
        let occIdx = w.unitIndex(occupant)
        if occIdx >= 0 and canStepAsideForBuild(w.units[occIdx], player, builderId):
          continue
      if not planning or not w.rivalOccupant(player, w.unitOwner(occupant)) or
          w.visible(player, tileX, tileY): return false
  # Occupancy stores only one ID per tile; overlapping bodies must not hide a
  # second blocker behind the assigned builder's entry.
  for ui in 0 ..< w.units.len:
    let unit {.cursor.} = w.units[ui]
    if unit.id != builderId and unit.state notin {UnitDying, UnitInMine, UnitInHall} and
        covers(origin, size, unit.tile.x.int32, unit.tile.y.int32):
      if planning and canStepAsideForBuild(unit, player, builderId):
        continue
      if not planning or not w.rivalOccupant(player, unit.owner) or w.unitVisible(player, unit):
        return false
  true

proc canPlanBuild*(w: World, player: int32, kind: BuildingKind): bool =
  ## The technology and player requirements to order construction.
  w != nil and player >= 0 and player < w.players.len and
    kind <= BuildableHigh and
    (kind != TownHallBuilding or w.canFoundTownHall(player)) and
    w.techMet(player, BuildingTable[kind].requires)

proc canBuild*(w: World, player: int32, kind: BuildingKind): bool =
  ## Reports whether the structure could be paid for now (also exposed to BASIC).
  w.canPlanBuild(player, kind) and
    w.players[player].gold >= BuildingTable[kind].gold and
    w.players[player].wood >= BuildingTable[kind].wood

proc canTrain*(w: World, buildingId: int32, kind: UnitKind, deferred = false): bool =
  ## Unfinished producers can stage an unpaid queue before opening.
  if w == nil or isSummon(kind):
    return false
  let structure = w.productionSlot(buildingId)
  if structure == nil or structure.owner < 0 or structure.hp <= 0 or
      structure.state == BuildingDying or structure[].queuedProductionCount() >= QueueSlots:
    return false
  let stats = unitOf(structure.owner, kind)
  var requirements = stats.requires
  if deferred and structure.state == BuildingUnderConstruction:
    requirements.excl structure.kind
  if stats.trainedAt != structure.kind or not w.techMet(structure.owner, requirements):
    return false
  deferred or (structure.state == BuildingComplete and structure.researchTicks <= 0 and
    structure.towerUpgradeTicks <= 0 and w.canFundTraining(structure.owner, stats))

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

proc ownedProducer(w: World, player, buildingId: int32): ptr Building =
  if w == nil or player < 0 or player >= w.players.len or
      w.players[player].surrendered:
    return nil
  let site = w.productionSlot(buildingId)
  if site != nil and site.owner == player and site.hp > 0 and site.state != BuildingDying:
    return site

proc canProduceUnits(player: int32, producer: BuildingKind): bool =
  for kind in UnitKind:
    if not isSummon(kind) and unitOf(player, kind).trainedAt == producer:
      return true

proc rallyProducer*(w: World, player, buildingId: int32): Building =
  ## Finds a selectable production site at any stage of construction.
  let site = w.ownedProducer(player, buildingId)
  if site != nil and canProduceUnits(player, site.kind):
    result = site[]

proc mineWorkerCount*(w: World, mineId, owner: int32): int32 =
  ## Counts living workers actively mining a gold deposit for `owner` (or all if < 0).
  if w == nil or mineId == NoEntity:
    return 0
  let mineIndex = w.buildingIndex(mineId)
  if mineIndex < 0:
    return 0
  let mine = w.buildings[mineIndex]
  if mine.kind != GoldMineBuilding or mine.hp <= 0 or
      mine.state == BuildingDying or w.knownMineGold(owner, mine) <= 0:
    return 0
  for unit in w.units:
    if unit.hp <= 0 or unit.state == UnitDying or unit.kind != PeonUnit:
      continue
    if owner >= 0 and unit.owner != owner:
      continue
    if unit.sourceId == mineId and unit.state in {
        UnitToMine, UnitInMine, UnitToDropGold, UnitDepositGold, UnitInHall}:
      inc result

proc canRepeatTraining*(w: World, player, buildingId: int32): bool =
  ## Repeat can be set as soon as the build order exists.
  let structure = w.ownedProducer(player, buildingId)
  structure != nil and not w.over and not w.players[player].defeated and
    canProduceUnits(player, structure.kind)

proc resumableSite(w: World, worker: Unit, kind: BuildingKind, origin: Tile2): int32 =
  ## Look up the foundation through its actual occupied origin tile.
  let index = w.buildingIndex(w.blocker[w.map.tileIndex(origin)])
  if index >= 0:
    let site = w.buildings[index]
    if site.owner == worker.owner and site.kind == kind and site.origin == origin and
        site.state == BuildingUnderConstruction and
        (site.builderId == worker.id or w.activeBuilderFor(site) < 0):
      return index
  -1

proc canPlanBuildAt*(w: World, player, peonId, kindValue, x, y: int32,
    append = false): bool =
  ## Checks the proposed footprint and friendly plans independently of funds.
  if w == nil: return false
  let index = w.ownedUnit(player, peonId)
  if index < 0 or kindValue notin 0'i32 .. BuildableHigh.ord.int32:
    return false
  let
    worker = w.units[index]
    kind = BuildingKind(kindValue)
    size = BuildingTable[kind].footprint
  if worker.kind != PeonUnit or worker.hp <= 0 or
      (append and worker.orderQueue.len >= MaxUnitOrders) or
      (not append and (worker.isInsideBuilding or worker.isConstructionLocked)) or
      not w.map.inGrid(x, y) or not w.map.inGrid(x + size.width - 1, y + size.depth - 1) or
      not w.canPlanBuild(player, kind) or not w.mineClearance(kind, x, y):
    return false
  let builder =
    if worker.isInsideBuilding or worker.isConstructionLocked: NoEntity
    else: peonId
  if w.resumableSite(worker, kind, tile2(x, y)) < 0 and
      not w.canPlace(player, kind, x, y, builder, planning = true):
    return false
  for unit in w.units:
    if unit.kind != PeonUnit or unit.hp <= 0 or unit.state == UnitDying or
        (not append and unit.id == peonId) or
        (unit.owner != player and not w.diplomacy.sharesVision(player, unit.owner)):
      continue
    for order in unit.plannedBuilds:
      if not w.map.inGrid(order.second, order.third): continue
      let planned = BuildingTable[BuildingKind(order.first)].footprint
      if x < order.second + planned.width and order.second < x + size.width and
          y < order.third + planned.depth and order.third < y + size.depth:
        return false
  true

proc canQueueBuild*(w: World, player, peonId, kindValue, x, y: int32): bool =
  w.canPlanBuildAt(player, peonId, kindValue, x, y, append = true)

proc canOrderBuild*(w: World, player, peonId, kindValue, x, y: int32,
    append = false): bool =
  ## A plain placement can spend any resources returned by the work it replaces.
  if not w.canPlanBuildAt(player, peonId, kindValue, x, y, append): return false
  let
    worker = w.units[w.unitIndex(peonId)]
    kind = BuildingKind(kindValue)
    side = addr w.players[player]
    cost = BuildingTable[kind]
  if append or w.resumableSite(worker, kind, tile2(x, y)) >= 0 or
      (side.gold >= cost.gold and side.wood >= cost.wood):
    return true
  if not worker.hasBuildPlan or not worker.buildPlanPaid: return false
  let refundable = BuildingTable[worker.pendingBuildKind]
  side.gold.int64 + refundable.gold >= cost.gold and
    side.wood.int64 + refundable.wood >= cost.wood

proc clearSpottedBuildPlans(w: World) =
  ## A scout can expose a conflict even while the builder works on another order.
  var indexedUnits = false
  var gen = 0'u32
  let
    cells = w.map.passable.len
    side = w.map.side
    minY = w.map.topRow
    maxY = minY + w.map.height

  proc spotted(player: int32, kind: BuildingKind, origin: Tile2): bool =
    let size = BuildingTable[kind].footprint
    for y in origin.y.int32 ..< origin.y.int32 + size.depth:
      if y < minY or y >= maxY:
        continue
      let row = y * side
      for x in origin.x.int32 ..< origin.x.int32 + size.width:
        if x < 0 or x >= side:
          continue
        let tileIdx = row + x
        let index = w.buildingIndex(w.blocker[tileIdx])
        if index >= 0:
          let building = addr w.buildings[index]
          if w.rivalOccupant(player, building.owner) and w.buildingVisible(player, building[]):
            return true
        if not w.visible(player, x, y):
          continue
        if not indexedUnits:
          # Multiple units can share a tile. Index their owners once for all plans.
          if spottedTileGen.len < cells:
            spottedTileGen.setLen(cells)
            spottedTileOwners.setLen(cells)
          inc spottedGen
          if spottedGen == 0'u32:
            if spottedTileGen.len > 0:
              zeroMem(spottedTileGen[0].addr, spottedTileGen.len * sizeof(uint32))
            spottedGen = 1'u32
          gen = spottedGen
          for ui in 0 ..< w.units.len:
            let unit {.cursor.} = w.units[ui]
            if unit.hp > 0 and unit.state != UnitDying and not unit.isInsideBuilding and
                w.map.inGrid(unit.tile):
              let uIdx = int32(unit.tile.y) * side + int32(unit.tile.x)
              if spottedTileGen[uIdx] != gen:
                spottedTileGen[uIdx] = gen
                spottedTileOwners[uIdx] = 1'u64 shl unit.owner
              else:
                spottedTileOwners[uIdx] = spottedTileOwners[uIdx] or (1'u64 shl unit.owner)
          indexedUnits = true
        if spottedTileGen[tileIdx] == gen:
          var mask = spottedTileOwners[tileIdx]
          while mask != 0'u64:
            let owner = int32(countTrailingZeroBits(mask))
            mask = mask and (mask - 1'u64)
            if w.rivalOccupant(player, owner):
              return true
    false

  for wi in 0 ..< w.units.len:
    let worker {.cursor.} = w.units[wi]
    if worker.kind != PeonUnit or worker.state == UnitDying: continue
    if worker.hasBuildPlan and spotted(worker.owner, worker.pendingBuildKind, worker.targetTile):
      w.clearOrder(worker, true)
    for i in countdown(worker.orderQueue.high, 0):
      let order = worker.orderQueue[i]
      if order.kind == ActionBuild and order.first in 0'i32 .. BuildableHigh.ord.int32 and
          spotted(worker.owner, BuildingKind(order.first), tile2(order.second, order.third)):
        w.removeQueuedBuild(worker, i)

proc hasRouteToFollow(unit: Unit): bool =
  ## Allows an ordinary move to keep steering until its replacement is ready.
  unit.state == UnitMoving and unit.hasGoal and
    not unit.attackMoveFallingBack and not unit.workerFleeing and
    unit.rangedRetreatUntil == 0 and unit.pathIndex < unit.path.len.int32

proc busyForQueuedOrder(unit: Unit): bool =
  unit.state != UnitIdle or unit.spellReleaseTick != 0 or
    unit.orderQueue.len > 0 or unit.hasDodgePost or unit.dodgeUntil != 0

proc replaceUnitOrders(w: World, unit: Unit) =
  ## A new direct order supersedes both queued work and a pending return to post.
  w.discardQueuedOrders(unit)
  unit.hasDodgePost = false

proc applyMove*(w: World, player, unitId, x, y: int32,
    offset = FixedVec2Zero, append = false): bool =
  ## Walks a unit to a tile.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or not w.map.inGrid(x, y) or not w.terrainOpen(x, y) or
      not offset.validTileOffset:
    return false
  if append and w.units[index].busyForQueuedOrder():
    if w.units[index].orderQueue.len >= MaxUnitOrders: return false
    w.units[index].orderQueue.add UnitOrder(kind: ActionMove,
      first: x, second: y, offset: offset)
    return true
  if w.units[index].isInsideBuilding or w.units[index].isConstructionLocked:
    return false
  let
    unit = w.units[index]
    goal = tile2(x, y)
  w.replaceUnitOrders(unit)
  if unit.state == UnitMoving and unit.hasGoal and unit.holdPosition and
      not unit.attackMove and not unit.workerFleeing and unit.goal == goal and
      unit.goalOffset == w.legalGoalOffset(unit, goal, offset):
    return true
  let keepPath = unit.hasRouteToFollow()
  unit.orderFailed = false
  w.clearOrder(unit, false, keepPath, keepMomentum = true)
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
  if append and w.units[index].busyForQueuedOrder():
    if w.units[index].orderQueue.len >= MaxUnitOrders: return false
    w.units[index].orderQueue.add UnitOrder(kind: ActionAttackMove,
      first: x, second: y, offset: offset)
    return true
  if w.units[index].isInsideBuilding or w.units[index].isConstructionLocked:
    return false
  let
    unit = w.units[index]
    dest = tile2(x, y)
  w.replaceUnitOrders(unit)
  if unit.attackMove and unit.attackMoveGoal == dest and
      unit.attackMoveOffset == offset:
    return true
  let keepPath = unit.hasRouteToFollow()
  unit.orderFailed = false
  w.clearOrder(unit, false, keepPath, keepMomentum = true)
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
      (not append and (w.units[index].isInsideBuilding or
        w.units[index].isConstructionLocked)):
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
  if append and w.units[index].busyForQueuedOrder():
    if w.units[index].orderQueue.len >= MaxUnitOrders: return false
    w.units[index].orderQueue.add UnitOrder(kind: ActionAttack, first: targetId)
    return true
  w.replaceUnitOrders(w.units[index])
  if w.units[index].state in {UnitChasing, UnitAttacking} and
      w.units[index].targetId == targetId and not w.units[index].autoAttacking and
      not w.units[index].attackMove:
    return true
  w.units[index].orderFailed = false
  w.clearOrder(w.units[index], false, keepMomentum = true)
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
  if append and unit.busyForQueuedOrder():
    if unit.orderQueue.len >= MaxUnitOrders: return false
    unit.orderQueue.add UnitOrder(kind: ActionAttackGround,
      first: x, second: y, offset: offset)
    return true
  w.replaceUnitOrders(unit)
  unit.orderFailed = false
  let aim = tileCenter(tile2(x, y)) + offset
  if unit.groundAttack and unit.groundAttackPoint == aim:
    return true
  w.clearOrder(unit, false)
  unit.groundAttack = true
  unit.groundAttackPoint = aim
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
    if unit.state == UnitMoving or unit.autoAttacking or unit.attackMove:
      unit.cancelAttackWindup()
    w.cancelCatapultWindup(unit, automaticOnly = true)
    if unit.autoAttacking or
        (unit.attackMove and unit.state in {UnitChasing, UnitAttacking}):
      unit.rangedRetreatUntil = 0
      w.finishCombat(index, false)
  true

proc applyAutoHeal*(w: World, player, unitId: int32, enabled: bool): bool =
  ## Sets the persistent healing policy without changing the current order.
  if w == nil or w.over or player < 0 or player >= w.players.len or
      w.players[player].defeated:
    return false
  let index = w.ownedUnit(player, unitId)
  if index < 0: return false
  let unit = w.units[index]
  if unit.kind != ClericUnit or unit.hp <= 0 or unit.state == UnitDying or
      unit.isInsideBuilding:
    return false
  unit.autoHeal = enabled
  true

proc applySelfPreservation*(w: World, player, unitId: int32, enabled: bool): bool =
  ## Sets the unit's dodge policy without replacing its orders.
  if w == nil or w.over or player < 0 or player >= w.players.len or
      w.players[player].defeated: return false
  let index = w.ownedUnit(player, unitId)
  if index < 0: return false
  let unit = w.units[index]
  if not unit.kind.canDodgeCatapultShots or unit.hp <= 0 or unit.isInsideBuilding:
    return false
  unit.selfPreservation = enabled
  true

proc applyAutoRaise*(w: World, player, unitId: int32, enabled: bool): bool =
  ## Changes only the persistent automatic-resurrection policy.
  if w == nil or w.over or player < 0 or player >= w.players.len or
      w.players[player].defeated:
    return false
  let index = w.ownedUnit(player, unitId)
  if index < 0: return false
  let unit = w.units[index]
  if unit.kind != ClericUnit or unit.hp <= 0 or unit.state == UnitDying or
      unit.isInsideBuilding:
    return false
  unit.autoRaise = enabled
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
  if not enabled: unit.hasDodgePost = false
  if unit.state == UnitIdle:
    unit.holdPosition = false
  if enabled:
    if unit.workerFleeing or
        (unit.autoAttacking and unit.state == UnitMoving):
      w.clearOrder(unit, false)
    elif unit.attackMoveFallingBack:
      unit.stopCombatMovement()
      unit.attackMoveFallingBack = false
      w.finishCombat(index, false)
    elif unit.state in {UnitChasing, UnitAttacking}:
      unit.stopCombatMovement()
  true

proc applyFireOnMove*(w: World, player, unitId: int32, enabled: bool): bool =
  ## Toggles attacks on the move for a living eligible unit owned by the player.
  if w == nil or player < 0 or player >= w.players.len or
      w.players[player].defeated:
    return false
  let index = w.ownedUnit(player, unitId)
  if index < 0:
    return false
  let unit = w.units[index]
  if not unit.kind.canAttackOnMove or unit.hp <= 0 or unit.isInsideBuilding:
    return false
  unit.fireOnMove = enabled
  if not enabled:
    if unit.state == UnitMoving and not unit.attackMove:
      unit.cancelAttackWindup()
      w.cancelCatapultWindup(unit, automaticOnly = true)
  true

proc applyHarvest*(w: World, player, unitId, target, isTree: int32,
    append = false): bool =
  ## Puts a peon on a gold mine or a tree.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or w.units[index].kind != PeonUnit or
      (not append and (w.units[index].isInsideBuilding or
        w.units[index].isConstructionLocked)) or
      isTree notin 0'i32 .. 1'i32:
    return false
  w.trace("harvest order to unit " & $unitId & " in state " &
    $w.units[index].state & " carrying " & $w.units[index].carryGold &
    " gold and " & $w.units[index].carryWood & " wood, target " & $target)

  ## Validate the resource completely before anything is written, so a
  ## refusal is genuinely a no-op and needs no replay entry.
  if isTree == 0:
    let mine = w.buildingIndex(target)
    if mine < 0 or w.buildings[mine].kind != GoldMineBuilding or
        w.knownMineGold(player, w.buildings[mine]) <= 0:
      return false
  else:
    if w.knownTreeWood(player, target) <= 0:
      return false

  if append and w.units[index].busyForQueuedOrder():
    if w.units[index].orderQueue.len >= MaxUnitOrders: return false
    w.units[index].orderQueue.add UnitOrder(kind: ActionHarvest,
      first: target, second: isTree)
    return true
  w.replaceUnitOrders(w.units[index])
  w.units[index].orderFailed = false
  if isTree == 1 and w.units[index].state == UnitChopping and
      w.map.tileIndex(w.units[index].targetTile) == target:
    # A repeated click leaves the current swing in progress.
    return true
  # Deliver same-resource loads as usual. Switching resources goes directly
  # to the new job, keeping the old load until the worker actually starts.
  w.clearOrder(w.units[index], false)
  if isTree == 0:
    if w.units[index].carryGold > 0:
      w.units[index].sourceId = target
      w.beginDropOff(index, false)
    else:
      w.beginMineTrip(index, target)
  else:
    let center = tile2(target mod w.map.side, target div w.map.side)
    w.units[index].harvestCenter = center
    if w.units[index].carryWood >= WoodPerTrip:
      w.units[index].targetTile = center
      w.beginDropOff(index, true)
    else:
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
  if append and unit.busyForQueuedOrder():
    if unit.orderQueue.len >= MaxUnitOrders: return false
    unit.orderQueue.add UnitOrder(kind: ActionDeposit, first: depotId)
    return true
  if unit.isConstructionLocked:
    return false
  let
    source = unit.sourceId
    tree = unit.targetTile
    center = unit.harvestCenter
    wantWood = w.acceptsDeposit(unit, depotId, true)
  w.replaceUnitOrders(unit)
  unit.orderFailed = false
  w.clearOrder(unit, false)
  unit.sourceId = source
  unit.targetTile = tree
  unit.harvestCenter = center
  w.beginDropOff(index, wantWood, depotId)
  true

proc canRepair*(w: World, player, unitId, buildingId: int32): bool =
  ## Checks an immediate worker repair order without changing simulation state.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or w.units[index].isInsideBuilding or
      w.units[index].isConstructionLocked:
    return false
  let target = w.repairTarget(w.units[index], buildingId)
  target >= 0 and w.buildings[target].hp < w.buildings[target].maxHp

proc applyRepair*(w: World, player, unitId, buildingId: int32,
    append = false): bool =
  ## Sends a worker to repair its completed building, retaining carried goods.
  let index = w.ownedUnit(player, unitId)
  if index < 0 or
      (not append and (w.units[index].isInsideBuilding or
        w.units[index].isConstructionLocked)):
    return false
  let
    unit = w.units[index]
    target = w.repairTarget(unit, buildingId)
  if target < 0 or w.buildings[target].hp >= w.buildings[target].maxHp:
    return false
  if append and unit.busyForQueuedOrder():
    if unit.orderQueue.len >= MaxUnitOrders:
      return false
    unit.orderQueue.add UnitOrder(kind: ActionRepair, first: buildingId)
    return true
  w.replaceUnitOrders(unit)
  unit.orderFailed = false
  w.clearOrder(unit, false)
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
  caster.inRaiseDeadRange(corpse) and w.corpseReadyToRaise(corpse) and
    w.visible(caster.owner, corpse.tile)

proc readyToRaise(w: World, caster: Unit): bool =
  not w.over and caster.kind == ClericUnit and caster.hp > 0 and
    (caster.spellReleaseTick == 0 or caster.pendingSpell != RaiseDeadSpell) and
    caster.state != UnitDying and not caster.isInsideBuilding and
    (not w.players[caster.owner].defeated or w.players[caster.owner].surrendered) and
    w.researchLevel(caster.owner, RaiseDeadResearch) > 0 and
    caster.mana >= RaiseDeadManaPerCorpse

proc raisableCorpses(w: World): seq[Unit] =
  ## Snapshot before spawning; new skeletons must not invalidate iteration.
  for corpse in w.units:
    if w.corpseReadyToRaise(corpse):
      result.add corpse

proc raiseCorpses(w: World, caster: Unit, corpses: openArray[Unit],
    room: var int32): bool =
  ## Manual and automatic casts pay the same cost per successful skeleton.
  ## A negative room value defers counting until an eligible corpse is found.
  for corpse in corpses:
    if caster.mana < RaiseDeadManaPerCorpse or room == 0: break
    if not w.corpseForSpell(caster, corpse): continue
    if room < 0:
      room = max(0'i32, UnitsPerPlayer - w.unitCount(caster.owner))
      if room == 0: break
    discard w.spawnUnit(caster.owner, SkeletonUnit, corpse.tile)
    corpse.deathTicks = 0
    caster.mana -= RaiseDeadManaPerCorpse
    dec room
    result = true

proc autoRaiseCorpses(w: World, order: openArray[TickActor]) =
  ## Use the same seeded order when multiple casters can claim a corpse.
  var casters: seq[Unit]
  for actor in order:
    let caster {.cursor.} = w.units[actor.index]
    if caster.autoRaise and w.readyToRaise(caster):
      casters.add caster
  if casters.len == 0: return
  var corpses: seq[Unit]
  for actor in order:
    let corpse {.cursor.} = w.units[actor.index]
    if w.corpseReadyToRaise(corpse): corpses.add corpse
  if corpses.len == 0: return
  var room = newSeq[int32](w.players.len)
  for available in room.mitems: available = -1
  for caster in casters:
    if w.raiseCorpses(caster, corpses, room[caster.owner]):
      inc caster.castSerial
      # Automatic casts leave travel, combat, animation and queued orders intact.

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
      w.spellCooldownLeft(caster, spell) > 0 or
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
  of FleshBindSpell:
    if second != 0:
      return false
    let target = w.unitIndex(first)
    if target < 0:
      return false
    w.readyToHeal(caster) and w.canHealPatient(caster, w.units[target])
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
  ## Flesh Bind shares automatic healing. Other spells require a full windup.
  if not w.canCast(player, casterId, spellValue, first, second):
    return false
  let
    caster = w.units[w.unitIndex(casterId)]
    spell = SpellKind(spellValue)
  if spell == FleshBindSpell:
    w.healPatient(caster, w.units[w.unitIndex(first)])
    return true
  w.replaceUnitOrders(caster)
  w.clearOrder(caster, false)
  caster.spellReleaseTick = w.tick + SpellWindupTicks
  caster.pendingSpell = spell
  caster.spellTarget = tile2(first, second)
  caster.animation = AttackAnimation
  caster.animationTicks = 0
  if w.nextSpellReleaseTick == 0:
    w.nextSpellReleaseTick = caster.spellReleaseTick
  true

proc releaseSpell(w: World, caster: Unit) =
  ## Recheck the target, available space and mana before committing any effect.
  let
    player = caster.owner
    spell = caster.pendingSpell
    target = caster.spellTarget
    cost = spellMana(spell)
  caster.cancelSpellWindup()
  caster.animation = IdleAnimation
  caster.animationTicks = 0
  if not w.canCast(player, caster.id, spell.ord.int32, target.x, target.y):
    return
  case spell
  of DarkVisionSpell:
    w.spellEffects.add SpellEffect(kind: spell, owner: player,
      origin: target, expiresTick: w.tick + 1)
    caster.mana -= cost
    w.rebuildVisionInternal()
  of PoisonCloudSpell:
    w.spellEffects.add SpellEffect(kind: spell, owner: player,
      origin: target,
      expiresTick: w.tick + PoisonCloudDurationTicks,
      nextTick: w.tick + PoisonCloudIntervalTicks)
    caster.mana -= cost
    caster.poisonCloudReadyTick = w.tick + PoisonCloudCooldownTicks
  of FleshBindSpell:
    return
  of RaiseDeadSpell:
    var room = -1'i32
    if not w.raiseCorpses(caster, w.raisableCorpses(), room): return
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
  inc caster.castSerial

proc releaseSpells(w: World) =
  ## Resolve competing summons in seeded order before decisions and movement.
  ## Cancelling the earliest cast can leave one harmless scheduled check.
  if w.nextSpellReleaseTick == 0 or w.nextSpellReleaseTick > w.tick: return
  w.nextSpellReleaseTick = 0
  for actor in w.turnOrder():
    let caster = w.units[actor.index]
    let due = caster.spellReleaseTick
    if due == 0: continue
    if due <= w.tick:
      w.releaseSpell(caster)
    elif w.nextSpellReleaseTick == 0 or due < w.nextSpellReleaseTick:
      w.nextSpellReleaseTick = due

proc spendBuildCost(w: World, owner: int32, kind: BuildingKind) =
  let cost = BuildingTable[kind]
  w.players[owner].gold -= cost.gold
  w.players[owner].wood -= cost.wood

proc arrivedAtBuildPlan(unit: Unit): bool =
  let
    origin = unit.targetTile
    size = BuildingTable[unit.pendingBuildKind].footprint
    x = unit.tile.x.int32
    y = unit.tile.y.int32
  covers(origin, size, x, y) or adjacentToFootprint(origin, size, x, y)

proc newBuildSite(w: World, unit: Unit, kind: BuildingKind, origin: Tile2): Building =
  let stats = BuildingTable[kind]
  result = Building(id: w.nextBuildingId, owner: unit.owner, kind: kind,
    origin: origin, footprint: stats.footprint, hp: 1, maxHp: stats.hp,
    state: BuildingUnderConstruction, buildTicks: stats.buildTicks,
    buildTotal: stats.buildTicks, builderId: unit.id, rally: NoTile)
  inc w.nextBuildingId

proc reserveGhostProducer(w: World, worker: Unit, kind: BuildingKind, origin: Tile2): int32 =
  var produces = canProduceUnits(worker.owner, kind) or kind == TowerBuilding
  for research in ResearchKind:
    if researchBuilding(research) == kind:
      produces = true
      break
  if not produces: return NoEntity
  let site = w.newBuildSite(worker, kind, origin)
  w.ghostProducers[site.id] = site
  site.id

proc layFoundation(w: World, unit: Unit) =
  ## Transfers a producer's ID, rally and unpaid jobs into the foundation.
  var site = w.ghostProducer(unit.buildPlanId)
  if site.id == NoEntity:
    site = w.newBuildSite(unit, unit.pendingBuildKind, unit.targetTile)
  else:
    w.ghostProducers.del(site.id)
  unit.buildPlanPaid = false
  unit.buildPlanTicket = 0
  unit.buildPlanId = NoEntity
  unit.hasGoal = false
  unit.clearPath()
  unit.animation = IdleAnimation
  w.registerBuilding(site)
  unit.state = UnitBuilding
  unit.targetId = site.id
  unit.targetTile = NoTile
  if covers(site.origin, site.footprint, unit.tile.x.int32, unit.tile.y.int32):
    unit.constructionSiteId = site.id
  if site.kind == TownHallBuilding:
    w.refreshHallDeadline(unit.owner)

proc stepAsideTileForBuild(w: World, origin: Tile2, size: Footprint,
    fromTile: Tile2): Tile2 =
  ## Finds the nearest open tile outside `(origin, size)` for a yielding unit.
  var bestFree = NoTile
  var bestFreeDist = high(int64)
  var bestOpen = NoTile
  var bestOpenDist = high(int64)
  for ring in 1'i32 .. 3'i32:
    let
      minX = max(0'i32, origin.x.int32 - ring)
      maxX = min(w.map.side - 1, origin.x.int32 + size.width - 1 + ring)
      minY = max(w.map.topRow, origin.y.int32 - ring)
      maxY = min(w.map.topRow + w.map.height - 1, origin.y.int32 + size.depth - 1 + ring)
    for y in minY .. maxY:
      for x in minX .. maxX:
        if x != minX and x != maxX and y != minY and y != maxY:
          continue
        if covers(origin, size, x, y) or not w.tileOpen(x, y):
          continue
        let
          candidate = tile2(x, y)
          dist = tileDistanceSquared(fromTile, candidate)
        if w.tileFree(x, y) and dist < bestFreeDist:
          bestFreeDist = dist
          bestFree = candidate
        elif dist < bestOpenDist:
          bestOpenDist = dist
          bestOpen = candidate
    if bestFree != NoTile:
      return bestFree
  bestOpen

proc clearFriendlyUnitsFromBuildSite(w: World, player, builderId: int32,
    origin: Tile2, size: Footprint) =
  ## Nudges own movable units off a planned foundation so construction proceeds.
  for ui in 0 ..< w.units.len:
    let other = w.units[ui]
    if not canStepAsideForBuild(other, player, builderId):
      continue
    if not covers(origin, size, other.tile.x.int32, other.tile.y.int32):
      continue
    if other.state == UnitMoving and other.hasGoal and
        not covers(origin, size, other.goal.x.int32, other.goal.y.int32):
      continue
    let dest = w.stepAsideTileForBuild(origin, size, other.tile)
    if dest == NoTile:
      continue
    other.state = UnitMoving
    other.holdPosition = false
    other.attackMove = false
    other.autoAttacking = false
    other.targetId = NoEntity
    w.setGoal(int32(ui), dest)

proc updateBuildPlan(w: World, index: int32) =
  ## Walks to a ghost and leaves unpaid work for the funding scheduler.
  let
    unit = w.units[index]
    origin = unit.targetTile
    kind = unit.pendingBuildKind
    size = BuildingTable[kind].footprint
  if not unit.arrivedAtBuildPlan():
    # The traversable ghost lets pathfinding approach from any open side.
    if not unit.hasGoal: w.setGoal(index, origin)
    return
  unit.hasGoal = false
  unit.clearPath()
  unit.animation = IdleAnimation
  if not w.canPlanBuild(unit.owner, kind) or not w.openBuildGround(origin, kind, unit.owner):
    w.clearOrder(unit, true)
  elif unit.buildPlanPaid:
    if w.canPlace(unit.owner, kind, origin.x.int32, origin.y.int32, unit.id):
      w.layFoundation(unit)
    else:
      w.clearFriendlyUnitsFromBuildSite(unit.owner, unit.id, origin, size)
  else:
    w.clearFriendlyUnitsFromBuildSite(unit.owner, unit.id, origin, size)

proc fundDeferredPurchases(w: World) =
  ## Give each player one turn among sources whose next job is ready to start.
  for player in 0'i32 ..< w.players.len.int32:
    let side = addr w.players[player]
    if side.defeated: continue
    var
      gold = side.gold
      wood = side.wood
    for turn, source in side.deferredSources:
      let
        isWorker = source.entityId.isUnitId
        index = if isWorker: w.unitIndex(source.entityId)
          else: w.buildingIndex(source.entityId)
      if index < 0: continue
      var
        cost: tuple[gold, wood: int32]
        training: UnitStats
        research: bool
        towerUpgrade: bool
      if isWorker:
        let
          unit = w.units[index]
          origin = unit.targetTile
          kind = unit.pendingBuildKind
        if not unit.hasBuildPlan or unit.buildPlanPaid or unit.dodgeUntil != 0 or
            unit.constructionSiteId != NoEntity or not unit.arrivedAtBuildPlan() or
            not w.bodyGroundOpen(unit, unit.body.pos) or not w.canPlanBuild(player, kind) or
            not w.canPlace(player, kind, origin.x.int32, origin.y.int32, unit.id):
          continue
        cost = (BuildingTable[kind].gold, BuildingTable[kind].wood)
      else:
        let building = addr w.buildings[index]
        if building.state != BuildingComplete or building.hp <= 0 or
            building.researchTicks > 0 or building.towerUpgradeTicks > 0:
          continue
        towerUpgrade = building.towerUpgradeTarget != NoTowerUpgrade
        if towerUpgrade:
          if building.queueLength > 0 or building.towerUpgrade != NoTowerUpgrade:
            continue
          let stats = towerUpgradeStats(building.towerUpgradeTarget)
          if not w.techMet(player, stats.requires):
            continue
          cost = (stats.gold, stats.wood)
        else:
          research = building[].researchComesFirst()
          if research:
            let kind = building.researchQueue[0].kind
            if w.researchInProgress(player, kind) or
                not w.techMet(player, BuildingTable[building.kind].requires):
              continue
            let stats = researchStats(kind, w.researchLevel(player, kind) + 1)
            cost = (stats.gold, stats.wood)
          else:
            if building.queueLength == 0 or building.queueFunding[0] != TrainingWaiting:
              continue
            training = unitOf(player, UnitKind(building.queue[0] - 1))
            cost = (training.gold, training.wood)
      if gold < cost.gold or wood < cost.wood:
        # Protect this ready job's share while letting later jobs spend surplus.
        gold = max(0'i32, gold - cost.gold)
        wood = max(0'i32, wood - cost.wood)
        continue
      if isWorker:
        let unit = w.units[index]
        w.spendBuildCost(player, unit.pendingBuildKind)
        w.layFoundation(unit)
      elif towerUpgrade:
        let
          building = addr w.buildings[index]
          stats = towerUpgradeStats(building.towerUpgradeTarget)
        w.players[player].gold -= stats.gold
        w.players[player].wood -= stats.wood
        building.towerUpgradeTicks = stats.ticks
        building.towerUpgradeTotal = stats.ticks
        building.cooldown = 0
      elif research:
        let building = addr w.buildings[index]
        w.startResearch(building[], building.researchQueue[0].kind)
        building.researchQueue.delete(0)
      else:
        w.fundDeferredTraining(index, training)
      let remaining = DeferredSource(entityId: source.entityId, waiting: source.waiting - 1)
      side.deferredSources.delete(turn)
      if remaining.waiting > 0:
        side.deferredSources.add remaining
      break

proc beginBuildOrder(w: World, index: int32, kind: BuildingKind, origin: Tile2,
    ticket, buildId: int32, deferred: bool) =
  ## Direct orders pay before travel and queued orders remain unpaid on promotion.
  let
    worker = w.units[index]
    site = w.resumableSite(worker, kind, origin)
  w.clearOrder(worker, false)
  worker.orderFailed = false
  let valid = w.canPlanBuild(worker.owner, kind) and
    (site >= 0 or w.openBuildGround(origin, kind, worker.owner))
  if deferred and (not valid or site >= 0):
    w.retireDeferredPurchase(worker.owner, worker.id)
  if not valid or site >= 0:
    w.discardGhostProducer(buildId)
  if not valid:
    worker.orderFailed = true
    return
  worker.state = UnitToBuild
  if site < 0:
    if not deferred:
      w.spendBuildCost(worker.owner, kind)
    worker.pendingBuildKind = kind
    worker.buildPlanPaid = not deferred
    worker.buildPlanTicket = ticket
    worker.buildPlanId = if buildId != NoEntity: buildId
      else: w.reserveGhostProducer(worker, kind, origin)
    worker.targetTile = origin
    w.updateBuildPlan(index)
  else:
    worker.targetId = w.buildings[site].id
    w.buildings[site].builderId = worker.id
    w.approachConstruction(index, w.buildings[site])

proc startNextOrder(w: World, index: int32) =
  ## Revalidates queued work and skips orders whose targets no longer exist.
  let unit = w.units[index]
  while unit.state == UnitIdle and unit.orderQueue.len > 0:
    let order = unit.orderQueue[0]
    var remaining = unit.orderQueue
    remaining.delete(0)
    unit.orderQueue = @[]
    case order.kind
    of ActionMove:
      if w.knownTileOpen(unit.owner, order.first, order.second):
        discard w.applyMove(unit.owner, unit.id, order.first, order.second,
          order.offset)
    of ActionAttackMove:
      if w.knownTileOpen(unit.owner, order.first, order.second):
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
      if order.first in 0'i32 .. BuildableHigh.ord.int32 and
          w.map.inGrid(order.second, order.third):
        w.beginBuildOrder(index, BuildingKind(order.first), tile2(order.second, order.third),
          order.buildTicket, order.buildId, deferred = true)
      else:
        if order.buildTicket > 0: w.retireDeferredPurchase(unit.owner, unit.id)
        w.discardGhostProducer(order.buildId)
    else: discard
    unit.orderQueue = remaining

proc applyBuild*(w: World, player, peonId, kindValue, x, y: int32,
    append = false): bool =
  ## A direct placement prepays its ghost; Shift joins the worker's unpaid queue.
  if not w.canOrderBuild(player, peonId, kindValue, x, y, append):
    return false
  let
    index = w.unitIndex(peonId)
    worker = w.units[index]
    kind = BuildingKind(kindValue)
    origin = tile2(x, y)
  if not append:
    w.replaceUnitOrders(worker)
    if worker.hasBuildPlan and worker.pendingBuildKind == kind and worker.targetTile == origin:
      if not worker.buildPlanPaid:
        w.spendBuildCost(player, kind)
        w.retireDeferredPurchase(player, worker.id)
        worker.buildPlanPaid = true
        w.updateBuildPlan(index)
      return true
  inc w.players[player].lastBuildTicket
  let ticket = w.players[player].lastBuildTicket
  if append:
    w.deferPurchase(player, worker.id)
  if append and worker.busyForQueuedOrder():
    let buildId = if w.resumableSite(worker, kind, origin) < 0:
      w.reserveGhostProducer(worker, kind, origin)
    else:
      NoEntity
    worker.orderQueue.add UnitOrder(kind: ActionBuild, first: kindValue,
      second: x, third: y, buildTicket: ticket, buildId: buildId)
  else:
    w.beginBuildOrder(index, kind, origin, ticket, NoEntity, deferred = append)
    if worker.hasBuildPlan:
      w.clearFriendlyUnitsFromBuildSite(player, worker.id, origin,
        BuildingTable[kind].footprint)
  true

proc applyCancelQueuedBuild*(w: World, player, workerId, ticket: int32): bool =
  ## A ticket identifies the same ghost as a queued entry or an active plan.
  let index = w.ownedUnit(player, workerId)
  if index < 0 or ticket <= 0: return false
  let worker = w.units[index]
  if worker.kind != PeonUnit or worker.hp <= 0: return false
  if worker.hasBuildPlan and worker.buildPlanTicket == ticket:
    w.clearOrder(worker, false)
    return true
  for slot, order in worker.orderQueue:
    if order.kind == ActionBuild and order.buildTicket == ticket:
      w.removeQueuedBuild(worker, slot)
      return true

proc applyTrain*(w: World, player, buildingId, kindValue: int32,
    deferred = false): bool =
  ## Prepay a direct trainee or add one to this producer's unpaid queue.
  let building = w.ownedProducer(player, buildingId)
  if building == nil or kindValue < 0 or kindValue > int32(UnitKind.high.ord):
    return false
  let kind = UnitKind(kindValue)
  if not w.canTrain(buildingId, kind, deferred):
    return false
  if not deferred:
    w.payTrainingCost(player, unitOf(player, kind))
  w.queueTraining(building[], kind, if deferred: TrainingWaiting else: TrainingFunded)
  true

proc applyRepeatTraining*(w: World, player, buildingId: int32, enabled: bool): bool =
  ## Only deferred trainees are added back after completion.
  if not w.canRepeatTraining(player, buildingId): return false
  w.productionSlot(buildingId).repeatTraining = enabled
  true

proc applySetRally*(w: World, player, buildingId, x, y: int32,
    attackMove = false): bool =
  ## Assigns newly trained units a destination or a peon's harvesting area.
  let site = w.ownedProducer(player, buildingId)
  if site == nil or not w.map.inGrid(x, y) or not w.terrainOpen(x, y):
    return false
  site.rally = tile2(x, y)
  site.hasRally = true
  if attackMove:
    site.rallyKind = RallyAttackMove
    return true
  site.rallyKind = RallyMove
  let tileIndex = w.map.tileIndex(x, y)
  if w.knownTreeWood(player, tileIndex) > 0:
    site.rallyKind = RallyWood
  else:
    let mine = w.buildingIndex(w.blocker[tileIndex])
    if mine >= 0 and w.buildings[mine].kind == GoldMineBuilding and
        w.buildings[mine].state == BuildingComplete and
        w.buildings[mine].hp > 0 and w.knownMineGold(player, w.buildings[mine]) > 0:
      site.rallyKind = RallyGold
  true

proc applyClearRally*(w: World, player, buildingId: int32): bool =
  ## Clears the assignment for future spawns.
  let site = w.ownedProducer(player, buildingId)
  if site == nil or not site.hasRally:
    return false
  site.hasRally = false
  site.rally = NoTile
  site.rallyKind = RallyMove
  true

proc cancelTrainingSlot(w: World, building: var Building, slot: int32) =
  let player = building.owner
  if building.queueFunding[slot] == TrainingWaiting:
    w.retireDeferredPurchase(player, building.id)
  else:
    let stats = unitOf(player, UnitKind(building.queue[slot] - 1))
    w.players[player].gold += stats.gold
    w.players[player].wood += stats.wood
  w.removeTrainingSlot(building, slot)

proc applyCancelTraining*(w: World, player, buildingId, ticket: int32): bool =
  ## Cancels only the entry that was clicked, even if it has moved up the queue.
  let building = w.ownedProducer(player, buildingId)
  if building == nil or ticket <= 0:
    return false
  for slot in 0 ..< building.queueLength:
    if building.queueTickets[slot] == ticket:
      w.cancelTrainingSlot(building[], slot)
      return true

proc applyCancel*(w: World, player, entityId: int32): bool =
  ## Stops a unit or building job and refunds its paid, cancellable work.
  if entityId.isUnitId:
    let index = w.ownedUnit(player, entityId)
    if index < 0 or w.units[index].isInsideBuilding:
      return false
    w.replaceUnitOrders(w.units[index])
    w.units[index].orderFailed = false
    w.clearOrder(w.units[index], false, keepMomentum = true)
    return true

  let index = w.ownedBuilding(player, entityId)
  if index < 0:
    let ghost = w.ghostProducer(entityId)
    if ghost.id == NoEntity or ghost.owner != player: return false
    let worker = w.unitIndex(ghost.builderId)
    if worker < 0: return false
    for plan in w.units[worker].plannedBuilds:
      if plan.buildId == entityId:
        return w.applyCancelQueuedBuild(player, ghost.builderId, plan.buildTicket)
    return false
  if w.buildings[index].state == BuildingUnderConstruction:
    # The foundation owns the payment, even if another worker adopts it.
    # Cancellation returns the full cost regardless of progress.
    w.refundBuildCost(player, w.buildings[index].kind)
    let builderIndex = w.activeBuilderFor(w.buildings[index])
    if builderIndex >= 0 and w.units[builderIndex].targetId == w.buildings[index].id:
      w.clearOrder(w.units[builderIndex], true)
    w.releaseFootprint(w.buildings[index].origin, w.buildings[index].footprint)
    w.buildings[index].state = BuildingDying
    w.buildings[index].deathTicks = 0
    w.buildings[index].builderId = NoEntity
    w.discardProductionQueue(w.buildings[index])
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

  if w.buildings[index].towerUpgradeTarget != NoTowerUpgrade:
    w.retireDeferredPurchase(player, entityId)
    w.buildings[index].clearTowerUpgrade()
    return true

  if w.buildings[index].researchTicks > 0:
    w.buildings[index].clearResearch()
    return true

  let building = addr w.buildings[index]
  if building[].queuedProductionCount() <= 0:
    return false
  var latest = 0'i32
  for slot in 1'i32 ..< building.queueLength:
    if building.queueTickets[slot] > building.queueTickets[latest]:
      latest = slot
  if building.researchQueue.len > 0 and (building.queueLength == 0 or
      building.researchQueue[^1].ticket > building.queueTickets[latest]):
    return w.applyCancelResearch(player, entityId, building.researchQueue[^1].ticket)
  w.cancelTrainingSlot(building[], latest)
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
    w.rebuildVisionInternal()

proc score*(w: World, player: int32): int64

proc surrenderRecipient(w: World, player: int32): int32 =
  ## Keep the kingdom together. Only active allies qualify, in score then seat order.
  result = -1
  var best = -1'i64
  for other, side in w.players:
    if other == player.int or side.defeated or
        w.diplomacy.relation(player, other.int32).state != Allied:
      continue
    let rank = w.score(other.int32)
    if rank > best:
      best = rank
      result = other.int32

proc settleSurrenderedForces(w: World, player, recipient: int32) =
  ## Clear orders even without an heir. In that case the defeated seat retains
  ## the units' research, food accounting and colors, but has no command rights.
  for unit in w.units:
    if unit.owner != player or unit.state == UnitDying:
      continue
    let
      state = unit.state
      source = unit.sourceId
      target = unit.targetId
    w.replaceUnitOrders(unit)
    w.clearOrder(unit, false)
    # Interior handlers own the occupancy and mining reservation on exit.
    if state == UnitInMine:
      unit.state = state
      unit.sourceId = source
    elif state == UnitInHall:
      unit.state = state
      unit.targetId = target
    unit.stateTicks = 0
    unit.dodgeUntil = 0
    unit.dodgeMoveUntil = 0
    unit.hasDodgePost = false
    unit.repathCooldown = 0
    unit.orderFailed = false
    if recipient >= 0:
      unit.owner = recipient
      w.players[recipient].foodUsed += unitOf(recipient, unit.kind).food
    else:
      unit.defaultStances()
  for structure in w.buildings.mitems:
    if structure.owner != player or structure.state == BuildingDying:
      continue
    w.discardProductionQueue(structure)
    structure.clearResearch()
    structure.clearTowerUpgrade()
    structure.builderId = NoEntity
    structure.hasRally = false
    if recipient >= 0:
      structure.owner = recipient
  if recipient >= 0:
    w.players[player].foodUsed = 0
    w.recomputeFoodCap(recipient)
    w.refreshHallDeadline(recipient)

proc applySurrender*(w: World, player: int32): bool =
  ## Resolve victory at the end of the tick, including simultaneous concessions.
  if w == nil or w.over or player < 0 or player >= w.players.len or
      w.players[player].defeated:
    return false
  let recipient = w.surrenderRecipient(player)
  w.players[player].surrendered = true
  w.players[player].defeated = true
  w.players[player].hallLossDeadline = 0
  w.diplomacy.eliminate(player, abandoned = recipient < 0)
  w.settleSurrenderedForces(player, recipient)
  w.players[player].deferredSources.setLen(0)
  w.pathQueues[player].setLen(0)
  w.recomputeFoodCap(player)
  for index in countdown(w.projectiles.high, 0):
    if w.projectiles[index].owner == player:
      w.projectiles.delete(index)
  for index in countdown(w.spellEffects.high, 0):
    if w.spellEffects[index].owner == player:
      w.spellEffects.delete(index)
  w.rebuildVisionInternal()
  true

proc applyReplayAction*(w: World, action: ReplayAction): bool {.discardable.} =
  ## Re-executes one recorded command through the same validators.
  let player = int32(action.playerId)
  if player < 0 or player >= w.players.len or w.players[player].surrendered:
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
    if action.offset != FixedVec2Zero or
        action.second != 0 or action.third != 0: return false
    w.applyResearch(player, action.entityId, action.first, deferred = action.append)
  of ActionCancelResearch:
    if action.append or action.offset != FixedVec2Zero or
        action.second != 0 or action.third != 0: return false
    w.applyCancelResearch(player, action.entityId, action.first)
  of ActionUpgradeTower:
    if action.offset != FixedVec2Zero or
        action.second != 0 or action.third != 0: return false
    w.applyUpgradeTower(player, action.entityId, action.first,
      deferred = action.append)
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
  of ActionHoldFire, ActionHoldPosition, ActionFireOnMove, ActionAutoHeal,
      ActionAutoRaise, ActionSelfPreservation:
    if action.first notin 0'i32 .. 1'i32 or action.second != 0 or
        action.third != 0 or action.append or action.offset != FixedVec2Zero:
      return false
    let enabled = action.first == 1
    case action.kind
    of ActionHoldFire: w.applyHoldFire(player, action.entityId, enabled)
    of ActionHoldPosition: w.applyHoldPosition(player, action.entityId, enabled)
    of ActionAutoHeal: w.applyAutoHeal(player, action.entityId, enabled)
    of ActionAutoRaise: w.applyAutoRaise(player, action.entityId, enabled)
    of ActionSelfPreservation: w.applySelfPreservation(player, action.entityId, enabled)
    else: w.applyFireOnMove(player, action.entityId, enabled)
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
    if action.offset != FixedVec2Zero or action.second != 0 or action.third != 0:
      return false
    w.applyTrain(player, action.entityId, action.first, deferred = action.append)
  of ActionRepeatTraining:
    if action.first notin 0'i32 .. 1'i32 or action.second != 0 or
        action.third != 0 or action.append or action.offset != FixedVec2Zero:
      return false
    w.applyRepeatTraining(player, action.entityId, action.first == 1)
  of ActionSetRally:
    w.applySetRally(player, action.entityId, action.first,
      action.second, attackMove = action.append)
  of ActionClearRally:
    w.applyClearRally(player, action.entityId)
  of ActionCancel:
    w.applyCancel(player, action.entityId)
  of ActionCancelTraining:
    if action.append or action.second != 0 or action.third != 0 or
        action.offset != FixedVec2Zero:
      return false
    w.applyCancelTraining(player, action.entityId, action.first)
  of ActionCancelQueuedBuild:
    if action.append or action.second != 0 or action.third != 0 or
        action.offset != FixedVec2Zero:
      return false
    w.applyCancelQueuedBuild(player, action.entityId, action.first)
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
    game.world.players[player].surrendered or not offset.validTileOffset:
      return false
  if kind notin {ActionDiplomacy, ActionSurrender}:
    if entityId.isUnitId:
      let index = game.world.unitIndex(entityId)
      if index < 0 or game.world.units[index].owner != player: return false
    elif kind in {ActionTrain, ActionRepeatTraining, ActionCancelTraining, ActionCancel,
        ActionSetRally, ActionClearRally, ActionResearch, ActionCancelResearch}:
      if game.world.ownedProducer(player, entityId) == nil: return false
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
  if kind == ActionSurrender:
    # A full local action queue must still allow one concession per player.
    for pending in game.submissions:
      if pending.kind == ActionSurrender and pending.playerId == player:
        return true
  elif game.submissions.len >= 4096:
    return false
  game.submissions.add action
  true

proc queueBotAction*(game: Game, kind: uint8, player, entityId: int32,
    first = 0'i32, second = 0'i32, third = 0'i32,
    offset = FixedVec2Zero, append = false) =
  ## Enqueues a fire-and-forget bot command for delayed execution.
  if game.networked:
    discard game.queueNetworkAction(kind, player, entityId,
      first, second, third, offset, append)
    return
  if player < 0 or player >= game.world.players.len or
      not offset.validTileOffset or game.delayedBotActions.len >= 4096:
    return
  let delay = max(0'i32, game.botCommandDelayTicks)
  game.delayedBotActions.add ReplayAction(
    tick: uint32(game.world.tick + delay),
    playerId: player,
    kind: kind,
    entityId: entityId,
    first: first,
    second: second,
    third: third,
    offset: offset,
    append: append
  )

proc applyDelayedBotAction*(game: Game, action: ReplayAction) =
  ## Applies a delayed local bot action and records it on acceptance.
  if game.world.applyReplayAction(action):
    game.metrics.command(int(action.playerId), game.world.tick)
    game.record(action.kind, action.playerId, action.entityId,
      action.first, action.second, action.third, action.offset, action.append)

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

proc applyAutoHeal*(game: Game, player, unitId: int32, enabled: bool): bool =
  ## Submits or records a Necrolyte's persistent automatic-healing policy.
  if game.networked:
    return game.queueNetworkAction(ActionAutoHeal, player, unitId, int32(enabled))
  result = game.world.applyAutoHeal(player, unitId, enabled)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionAutoHeal, player, unitId, int32(enabled))

proc applyAutoRaise*(game: Game, player, unitId: int32, enabled: bool): bool =
  ## Submits or records a Necrolyte's automatic-resurrection policy.
  if game.networked:
    return game.queueNetworkAction(ActionAutoRaise, player, unitId, int32(enabled))
  result = game.world.applyAutoRaise(player, unitId, enabled)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionAutoRaise, player, unitId, int32(enabled))

proc applySelfPreservation*(game: Game, player, unitId: int32, enabled: bool): bool =
  if game.networked:
    return game.queueNetworkAction(ActionSelfPreservation, player, unitId, int32(enabled))
  result = game.world.applySelfPreservation(player, unitId, enabled)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionSelfPreservation, player, unitId, int32(enabled))

proc applyHoldPosition*(game: Game, player, unitId: int32, enabled: bool): bool =
  ## Submits or records a unit's persistent combat movement policy.
  if game.networked:
    return game.queueNetworkAction(ActionHoldPosition, player, unitId,
      int32(enabled))
  result = game.world.applyHoldPosition(player, unitId, enabled)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionHoldPosition, player, unitId, int32(enabled))

proc applyFireOnMove*(game: Game, player, unitId: int32, enabled: bool): bool =
  ## Submits or records the unit's persistent movement-fire stance.
  if game.networked:
    return game.queueNetworkAction(ActionFireOnMove, player, unitId,
      int32(enabled))
  result = game.world.applyFireOnMove(player, unitId, enabled)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionFireOnMove, player, unitId, int32(enabled))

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
    game: Game, player, buildingId, kindValue: int32, deferred = false
): bool =
  ## Queues one unit and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionTrain, player, buildingId, kindValue,
      append = deferred)
  result = game.world.applyTrain(player, buildingId, kindValue, deferred)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionTrain, player, buildingId, kindValue, append = deferred)

proc applyRepeatTraining*(game: Game, player, buildingId: int32, enabled: bool): bool =
  if game.networked:
    return game.queueNetworkAction(ActionRepeatTraining, player, buildingId, int32(enabled))
  result = game.world.applyRepeatTraining(player, buildingId, enabled)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionRepeatTraining, player, buildingId, int32(enabled))

proc applyResearch*(game: Game, player, buildingId, kindValue: int32,
    deferred = false): bool =
  ## Record only accepted local actions; online commands wait for relay ticks.
  if game.networked:
    return game.queueNetworkAction(ActionResearch, player, buildingId, kindValue,
      append = deferred)
  result = game.world.applyResearch(player, buildingId, kindValue, deferred)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionResearch, player, buildingId, kindValue, append = deferred)

proc applyCancelResearch*(game: Game, player, buildingId, ticket: int32): bool =
  if game.networked:
    return game.queueNetworkAction(ActionCancelResearch, player, buildingId, ticket)
  result = game.world.applyCancelResearch(player, buildingId, ticket)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionCancelResearch, player, buildingId, ticket)

proc applyUpgradeTower*(game: Game, player, buildingId, upgradeValue: int32,
    deferred = false): bool =
  ## Records accepted upgrades locally; online upgrades wait for relay ticks.
  if game.networked:
    return game.queueNetworkAction(ActionUpgradeTower, player, buildingId,
      upgradeValue, append = deferred)
  result = game.world.applyUpgradeTower(player, buildingId, upgradeValue,
    deferred = deferred)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionUpgradeTower, player, buildingId, upgradeValue,
      append = deferred)

proc applySetRally*(
    game: Game, player, buildingId, x, y: int32, attackMove = false
): bool =
  ## Sets a rally point and records the command when accepted.
  if game.networked:
    return game.queueNetworkAction(ActionSetRally, player, buildingId, x, y,
      append = attackMove)
  result = game.world.applySetRally(player, buildingId, x, y,
    attackMove = attackMove)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionSetRally, player, buildingId, x, y,
      append = attackMove)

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

proc applyCancelQueuedBuild*(game: Game, player, workerId, ticket: int32): bool =
  if game.networked:
    return game.queueNetworkAction(ActionCancelQueuedBuild, player, workerId, ticket)
  result = game.world.applyCancelQueuedBuild(player, workerId, ticket)
  if result:
    game.metrics.command(int(player), game.world.tick)
    game.record(ActionCancelQueuedBuild, player, workerId, ticket)

## Canonical state hash
##
## Everything that can influence a later tick is mixed in, in exactly this
## order. Anything derivable is left out and named in the `World` comments,
## so adding a field and forgetting it here is a one-file review.

proc hashWord[T: SomeInteger|bool|enum](x: T): uint32 {.inline.} =
  cast[uint32](x)

proc mix2(h: var uint32, a, b: uint32) {.inline.} =
  ## Exact algebraic grouping of two `h = 33*h + x (mod 2^32)` steps.
  {.push overflowChecks: off.}
  h = h * 1089'u32 + (a * 33'u32 + b)
  {.pop.}

proc mix4(h: var uint32, a, b, c, d: uint32) {.inline.} =
  ## Exact 4-way ILP grouping of four `h = 33*h + x (mod 2^32)` steps.
  {.push overflowChecks: off.}
  h = h * 1185921'u32 + ((a * 35937'u32 + b * 1089'u32) + (c * 33'u32 + d))
  {.pop.}

proc mixTile(hash: var uint32, tile: Tile2) {.inline.} =
  ## Mixes one tile by its two integer axes.
  mix2(hash, hashWord(tile.x), hashWord(tile.y))

proc mixTraining(hash: var uint32, structure: Building) {.inline.} =
  for slot in structure.queue:
    hash.addHashy(slot)
  hash.addHashy(structure.queueLength)
  for slot in 0 ..< structure.queueLength:
    hash.addHashy(structure.queueTickets[slot])
    hash.addHashy(structure.queueFunding[slot].ord.int32)
  hash.addHashy(structure.repeatTraining)
  hash.addHashy(structure.trainTicks)

proc mixResearchQueue(hash: var uint32, structure: Building) {.inline.} =
  hash.addHashy(structure.researchQueue.len)
  for order in structure.researchQueue:
    hash.addHashy(order.kind.ord.int32)
    hash.addHashy(order.ticket)

proc mixRally(hash: var uint32, structure: Building) {.inline.} =
  hash.mixTile(structure.rally)
  hash.addHashy(structure.hasRally)
  hash.addHashy(structure.rallyKind.ord.int32)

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
    hash.addHashy(shot.basicTenths)
    hash.addHashy(shot.piercingTenths)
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
    let side = addr w.players[player]
    for level in side.researchLevels:
      hash.addHashy(level)
    for amount in side.lastMineGold:
      hash.addHashy(amount)
    for id, site in w.buildingMemory[player].sites:
      hash.addHashy(id)
      hash.mixTile(site.origin)
      hash.addHashy(site.size.width)
      hash.addHashy(site.size.depth)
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
    hash.addHashy(side.lastTrainingTicket)
    hash.addHashy(side.lastBuildTicket)
    hash.addHashy(side.deferredSources.len)
    for source in side.deferredSources:
      hash.addHashy(source.entityId)
      hash.addHashy(source.waiting)
    hash.addHashy(w.exploredCount[player])
  hash.addHashy(w.ghostProducers.len)
  for site in w.ghostProducers.values:
    hash.addHashy(site.id)
    hash.addHashy(site.owner)
    hash.addHashy(site.kind.ord.int32)
    hash.mixTile(site.origin)
    hash.addHashy(site.builderId)
    hash.mixTraining(site)
    hash.mixResearchQueue(site)
    hash.mixRally(site)
  hash.addHashy(w.buildings.len)
  for bi in 0 ..< w.buildings.len:
    let structure = addr w.buildings[bi]
    mix4(hash, hashWord(structure.id), hashWord(structure.owner),
      hashWord(int32(structure.kind.ord)), hashWord(structure.origin.x))
    mix4(hash, hashWord(structure.origin.y), hashWord(structure.footprint.width),
      hashWord(structure.footprint.depth), hashWord(structure.hp))
    mix4(hash, hashWord(structure.maxHp), hashWord(int32(structure.state.ord)),
      hashWord(structure.buildTicks), hashWord(structure.buildTotal))
    hash.addHashy(structure.builderId)
    hash.addHashy(structure.constructionResumeTick)
    hash.mixTraining(structure[])
    hash.mixResearchQueue(structure[])
    mix4(hash, hashWord(structure.researchKind.ord.int32),
      hashWord(structure.researchLevel), hashWord(structure.researchTicks),
      hashWord(structure.researchTotal))
    mix4(hash, hashWord(structure.towerUpgrade.ord.int32),
      hashWord(structure.towerUpgradeTarget.ord.int32),
      hashWord(structure.towerUpgradeTicks), hashWord(structure.towerUpgradeTotal))
    hash.mixRally(structure[])
    mix4(hash, hashWord(structure.cooldown), hashWord(structure.goldLeft),
      hashWord(structure.minersInside), hashWord(structure.deathTicks))
  hash.addHashy(w.units.len)
  for ui in 0 ..< w.units.len:
    let unit {.cursor.} = w.units[ui]
    mix4(hash, hashWord(unit.id), hashWord(unit.owner),
      hashWord(int32(unit.kind.ord)), hashWord(unit.tile.x))
    mix4(hash, hashWord(unit.tile.y), hashWord(unit.fromTile.x),
      hashWord(unit.fromTile.y), hashWord(unit.stepTicks))
    mix4(hash, hashWord(unit.stepTotal), hashWord(unit.facingX),
      hashWord(unit.facingY), hashWord(unit.hp))
    mix4(hash, hashWord(int32(unit.state.ord)), hashWord(unit.stateTicks),
      hashWord(unit.cooldown), hashWord(unit.mountedAttackTick))
    hash.addHashy(unit.acquirePhase)
    mix4(hash, hashWord(unit.mountedAttackTarget), hashWord(unit.mana),
      hashWord(unit.manaRegenTicks), hashWord(unit.castSerial))
    mix4(hash, hashWord(unit.healingDoneHp), hashWord(unit.autoHeal),
      hashWord(unit.autoRaise), hashWord(unit.healCooldown))
    hash.addHashy(unit.healTargetReadyTick)
    if unit.kind == MageUnit:
      hash.addHashy(unit.poisonCloudReadyTick)
    if unit.spellReleaseTick != 0:
      mix4(hash, hashWord(unit.spellReleaseTick), hashWord(unit.pendingSpell),
        hashWord(unit.spellTarget.x), hashWord(unit.spellTarget.y))
    mix4(hash, hashWord(unit.healEffectTicks), hashWord(unit.targetId),
      hashWord(int32(unit.attackLastSeen.x)), hashWord(int32(unit.attackLastSeen.y)))
    mix2(hash, hashWord(unit.hasAttackLastSeen), hashWord(unit.pursuingLastSeen))
    if unit.hasBuildPlan:
      mix4(hash, hashWord(unit.pendingBuildKind.ord.int32),
        hashWord(unit.buildPlanPaid), hashWord(unit.buildPlanTicket),
        hashWord(unit.buildPlanId))
    mix4(hash, hashWord(unit.constructionSiteId), hashWord(unit.sourceId),
      hashWord(unit.targetTile.x), hashWord(unit.targetTile.y))
    mix4(hash, hashWord(unit.harvestCenter.x), hashWord(unit.harvestCenter.y),
      hashWord(unit.laneWaypoint.x), hashWord(unit.laneWaypoint.y))
    mix2(hash, hashWord(int32(unit.body.pos.x)), hashWord(int32(unit.body.pos.y)))
    hash.addHashy(int32(unit.body.facing))
    if unit.kind == KnightUnit:
      mix2(hash, hashWord(int32(unit.knightVelocity.x)),
        hashWord(int32(unit.knightVelocity.y)))
      hash.addHashy(unit.soldierSlowUntil)
    mix4(hash, hashWord(unit.goal.x), hashWord(unit.goal.y),
      hashWord(int32(unit.goalOffset.x)), hashWord(int32(unit.goalOffset.y)))
    mix4(hash, hashWord(unit.hasGoal), hashWord(unit.holdPosition),
      hashWord(unit.standGround), hashWord(unit.holdFire))
    hash.addHashy(unit.selfPreservation)
    if unit.kind.canAttackOnMove:
      hash.addHashy(unit.fireOnMove)
    mix2(hash, hashWord(unit.attackReleaseTick), hashWord(unit.windupTarget))
    mix4(hash, hashWord(unit.groundAttack), hashWord(int32(unit.groundAttackPoint.x)),
      hashWord(int32(unit.groundAttackPoint.y)), hashWord(unit.attackMove))
    mix4(hash, hashWord(unit.attackMoveGoal.x), hashWord(unit.attackMoveGoal.y),
      hashWord(int32(unit.attackMoveOffset.x)), hashWord(int32(unit.attackMoveOffset.y)))
    mix4(hash, hashWord(unit.attackMoveFallingBack), hashWord(unit.rangedRetreatUntil),
      hashWord(unit.rangedRetreatReadyTick), hashWord(unit.dodgeUntil))
    if unit.dodgeUntil != 0:
      mix2(hash, hashWord(unit.dodgeMoveUntil), hashWord(int32(unit.dodgeDirection.x)))
      hash.addHashy(int32(unit.dodgeDirection.y))
    hash.addHashy(unit.hasDodgePost)
    if unit.hasDodgePost:
      mix2(hash, hashWord(int32(unit.dodgePost.x)), hashWord(int32(unit.dodgePost.y)))
    mix4(hash, hashWord(unit.workerFleeing), hashWord(unit.autoAttacking),
      hashWord(int32(unit.autoAttackOrigin.x)), hashWord(int32(unit.autoAttackOrigin.y)))
    hash.addHashy(unit.orderQueue.len)
    for order in unit.orderQueue:
      hash.addHashy(order.kind)
      if order.kind == ActionBuild:
        mix2(hash, hashWord(order.buildTicket), hashWord(order.buildId))
      mix4(hash, hashWord(order.first), hashWord(order.second),
        hashWord(order.third), hashWord(int32(order.offset.x)))
      hash.addHashy(int32(order.offset.y))
    hash.addHashy(unit.path.len)
    hash.addHashy(unit.pathIndex)
    for step in unit.path:
      hash.mixTile(step)
    mix4(hash, hashWord(unit.pathGoal.x), hashWord(unit.pathGoal.y),
      hashWord(int32(unit.pathOffset.x)), hashWord(int32(unit.pathOffset.y)))
    mix4(hash, hashWord(unit.pathEndsAtOffset), hashWord(unit.blockedEndpoint.x),
      hashWord(unit.blockedEndpoint.y), hashWord(unit.blockedEndpointValid))
    mix2(hash, hashWord(unit.blockedEndpointRevision),
      hashWord(unit.blockedApproachPaused))
    if unit.blockedApproachPaused:
      hash.addHashy(unit.blockedApproachMask)
      hash.addHashy(unit.blockedApproachRetryTick)
    mix4(hash, hashWord(unit.blockedTicks), hashWord(unit.repathCooldown),
      hashWord(unit.carryGold), hashWord(unit.carryWood))
    mix4(hash, hashWord(unit.orderFailed), hashWord(int32(unit.animation.ord)),
      hashWord(unit.animationTicks), hashWord(unit.deathTicks))
  hash.addHashy(w.terrainEdits.len)
  hash.addHashy(w.treeStockHash)
  for memory in w.treeMemory:
    hash.addHashy(memory.stockHash)
  hash.addHashy(w.pathTerrainRevision)
  for edit in w.terrainEdits:
    mix2(hash, hashWord(edit.tick), hashWord(edit.index))
  hash.addHashy(w.pathQueues.len)
  for qi in 0 ..< w.pathQueues.len:
    let queue = addr w.pathQueues[qi]
    hash.addHashy(queue[].len)
    for request in queue[]:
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
  for i in 0 ..< w.buildings.len:
    let structure = addr w.buildings[i]
    if structure.owner == player and structure.state != BuildingDying:
      inc result

proc peonCount*(w: World, player: int32): int32 =
  ## Counts a player's living peons.
  for i in 0 ..< w.units.len:
    let unit {.cursor.} = w.units[i]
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
## Plan actions from the same movement snapshot, commit and separate bodies,
## collect structure and projectile hits, then settle damage and deaths.
## Only surviving workers compete for this tick's available resources.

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
  for bi in 0 ..< w.buildings.len:
    let structure = addr w.buildings[bi]
    if structure.state == BuildingDying and structure.deathTicks <= 0:
      deadBuildings = true
      break
  if deadBuildings:
    var kept: seq[Building]
    for bi in 0 ..< w.buildings.len:
      let structure = addr w.buildings[bi]
      if structure.state == BuildingDying and structure.deathTicks <= 0:
        var occupied = false
        for ui in 0 ..< w.units.len:
          if w.units[ui].interiorBuildingId == structure.id:
            occupied = true
            break
        if not occupied:
          continue
      kept.add move(w.buildings[bi])
    w.buildings = move(kept)
    for slot in 0 ..< w.buildingSlot.len:
      w.buildingSlot[slot] = -1
    for index in 0 ..< w.buildings.len:
      w.buildingSlot[w.buildingKey(w.buildings[index].id)] = int32(index)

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
  w.beginCombatPhase()
  var expiredReveal = w.advanceSpellEffects()
  for i in countdown(w.rangedReveals.high, 0):
    if w.tick >= w.rangedReveals[i].expiresTick:
      w.rangedReveals.delete(i)
      expiredReveal = true
  if expiredReveal or w.rangedReveals.len > 0 or w.tick mod VisionTicks == 0:
    profileBlock "vision":
      w.rebuildVisionInternal()
  w.releaseSpells()
  w.clearSpottedBuildPlans()
  if w.tick mod DecisionTicks == 0 and decide != nil:
    profileBlock "decisions":
      decide(w)

  profileBlock "obstacleClearance":
    w.recoverObstacleOverlaps()

  profileBlock "searchPath":
    w.servePathQueues()
  let order = w.turnOrder()
  var
    claims: ResourceClaims
    inside: seq[int32]
    shared: seq[int32]
  profileBlock "units":
    w.rebuildTrafficGrid(order)
    w.prepareTraffic()
    w.beginMovement()
    let
      revision = w.pathTerrainRevision
      warnings = w.stoneWarnings()
    w.buildTargetGrid()
    try:
      for actor in order:
        let index = actor.index
        w.stageMovement(index):
          if warnings.len > 0:
            w.advanceUnit(index, warnings[w.units[index].owner], claims)
          else:
            w.advanceUnit(index, [], claims)
        w.updateTargetUnitBucket(index)
    finally:
      targetGridActive = false
    w.commitMovement(revision)
    var healers, patients: seq[Unit]
    for actor in order:
      let unit {.cursor.} = w.units[actor.index]
      if unit.isInsideBuilding:
        inside.add actor.index
      if unit.autoHeal and w.readyToHeal(unit):
        healers.add unit
    if healers.len > 0:
      # Gather once: healthy armies must not cost a world scan per Necrolyte.
      for i in 0 ..< w.units.len:
        let unit {.cursor.} = w.units[i]
        if unit.hp > 0 and unit.state != UnitDying and
            not unit.isInsideBuilding and
            unit.hp < w.unitStats(unit.owner, unit.kind).hp:
          patients.add unit
      for healer in healers:
        w.autoHealNearby(healer, patients)
  profileBlock "separate":
    walkWorld = w
    # Two bounded passes transmit pressure through a clump without a large
    # correction in one frame or changing clearance against static terrain.
    for contactPass in 0 ..< ContactPasses:
      w.rebuildTrafficGrid(order)
      softPush.setLen(w.units.len)
      if softPush.len > 0:
        zeroMem(softPush[0].addr, softPush.len * sizeof(FixedVec2))
      for i in 0 ..< w.units.len:
        let unit {.cursor.} = w.units[i]
        if unit.state in {UnitDying, UnitInMine, UnitInHall, UnitBuilding} or
            unit.constructionSiteId != NoEntity:
          continue
        # Directed, bounded gather from a frozen grid. Even an omitted body
        # receives pressure from the retained prefix; no all-pairs dense fallback.
        for j in trafficGrid.neighbors(unit.body.pos):
          if j == i: continue
          let peer {.cursor.} = w.units[j]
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
            normal = offset / dist
          else:
            # Recover the contact axis from the incoming positions or goals.
            # Only indistinguishable bodies need a seeded pair tie-break.
            normal = movementPlans[i].start - movementPlans[j].start
            if normal == FixedVec2Zero:
              normal = trafficDirections[i] - trafficDirections[j]
            if normal == FixedVec2Zero:
              const directions = [(1,0), (1,1), (0,1), (-1,1),
                (-1,0), (-1,-1), (0,-1), (1,-1)]
              let
                draw = w.fairRank(min(unit.id, peer.id), max(unit.id, peer.id))
                axis = directions[int(draw mod 8)]
              normal = fixedVec2(fixed(axis[0].int32), fixed(axis[1].int32))
              if unit.id > peer.id: normal = normal * -FixedOne
            normal = normalize(normal)
          var share = FixedHalf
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
            max(FixedZero, need - max(core, dist)) * FixedQuarter
          softPush[i] += normal * (pressure * share)
      for i in 0 ..< w.units.len:
        var push = softPush[i]
        if push != FixedVec2Zero:
          let unit {.cursor.} = w.units[i]
          if lengthSquared(push) >
            int64(int32(ContactPushPerPass)) * int64(int32(ContactPushPerPass)):
              push = normalize(push) * ContactPushPerPass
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
    if w.occupancy.len > 0:
      zeroMem(w.occupancy[0].addr, w.occupancy.len * sizeof(int32))
    for i in 0 ..< w.units.len:
      let unit {.cursor.} = w.units[i]
      if unit.state == UnitDying or unit.isInsideBuilding:
        continue
      if unit.animation == RunAnimation and
        lengthSquared(unit.body.pos - movementPlans[i].start) <=
          int64(int32(FixedIdleRunEpsilon)) * int64(int32(FixedIdleRunEpsilon)):
            unit.animation = IdleAnimation
      if unit.state == UnitMoving and unit.hasGoal and unit.laneWaypoint == NoTile and
          not unit.attackMoveFallingBack and not unit.autoAttacking:
        let target = unit.waypointPosition(unit.goal)
        if lengthAtMost(target - unit.body.pos, FixedSettleRadius):
          let
            distBefore = length(target - movementPlans[i].start)
            distAfter = length(target - unit.body.pos)
          if distAfter + FixedSettleProgress < distBefore:
            unit.blockedTicks = 0
          else:
            var crowdedByFriend = false
            let maxFriendDist = distAfter + FixedSettleFriendMargin
            for j in trafficGrid.neighbors(unit.body.pos):
              if j == i: continue
              let peer {.cursor.} = w.units[j]
              # Neighbors headed to a different formation slot can pass
              # through this approach without claiming the destination.
              if peer.owner != unit.owner or peer.goal != unit.goal or
                  peer.state in {UnitDying, UnitInMine, UnitInHall}:
                continue
              let touch = unit.body.radius + peer.body.radius + FixedSettleTouchMargin
              if lengthSquared(unit.body.pos - peer.body.pos) <=
                  int64(int32(touch)) * int64(int32(touch)) and
                  lengthAtMost(target - peer.body.pos, maxFriendDist):
                crowdedByFriend = true
                break
            if crowdedByFriend:
              if unit.body.pos != movementPlans[i].start:
                inc unit.blockedTicks
              if unit.blockedTicks >= 12:
                w.clearOrder(unit, false)
            elif unit.body.pos != movementPlans[i].start:
              unit.blockedTicks = 0
      unit.applyBody()
      if w.map.inGrid(unit.tile):
        let displaced = w.recordOccupant(unit)
        if displaced != NoEntity: shared.add displaced
  profileBlock "autoRaise":
    # After movement/contact bookkeeping so newly raised units join next tick.
    # Automatic healing has already had first use of each caster's mana.
    w.autoRaiseCorpses(order)
  profileBlock "deferredFunding":
    w.fundDeferredPurchases()
  profileBlock "buildings":
    var constructionCompleted = false
    for index in 0 ..< w.buildings.len:
      if w.advanceBuilding(int32(index)):
        constructionCompleted = true
    if constructionCompleted:
      w.rebuildVisionInternal()
  w.advanceProjectiles()
  # Release finished workers together before allocating newly available space.
  # No attacker sees a worker emerge halfway through its own targeting phase.
  for index in inside:
    if w.units[index].state == UnitInMine: w.handleInMine(index)
    elif w.units[index].state == UnitInHall: w.handleInHall(index)
  profileBlock "combat":
    w.resolveCombatPhase()
  profileBlock "resources":
    w.resolveResourceClaims(claims)
  profileBlock "cleanup":
    # A miner or casualty may have vacated a tile that is still occupied.
    for id in shared:
      let unit {.cursor.} = w.units[w.unitIndex(id)]
      if unit.state != UnitDying and not unit.isInsideBuilding:
        w.recordOccupant(unit)
    # Movement, newly finished buildings, and projectile reveals can expose a site this tick.
    w.clearSpottedBuildPlans()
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
  let nextRestoreEpoch = max(world.restoreEpoch, snapshot.restoreEpoch) + 1'u64
  world[] = snapshot[]
  world.restoreEpoch = nextRestoreEpoch
  world.stats = snapshot.stats.clone()
  world.units = cloneUnits(snapshot.units)

proc hasStrippedVisionCaches*(world: World): bool =
  ## Reports whether purely derived vision caches were omitted from a snapshot.
  world.visibleStamp.len == 0 and
    world.sightWords.len == 0 and
    world.visionCounts.len == 0 and
    world.visionOverlayTiles.len == 0 and
    world.visionField.entries.len == 0

proc cloneWorldWithoutMap*(world: World): World =
  ## Clones mutable world state without duplicating immutable MapData or
  ## purely derived vision caches (reconstructed on restore via rebuildVision).
  var
    savedMap = move(world.map)
    savedVisibleStamp = move(world.visibleStamp)
    savedSightWords = move(world.sightWords)
    savedExploredWords = move(world.exploredWords)
    savedVisionBlockers = move(world.visionBlockers)
    savedVisionDirtyBlockers = move(world.visionDirtyBlockers)
    savedVisionField = move(world.visionField)
    savedVisionCounts = move(world.visionCounts)
    savedVisionOverlayTiles = move(world.visionOverlayTiles)
    savedVisionBuildingSources = move(world.visionBuildingSources)
    savedVisionBuildingActiveIds = move(world.visionBuildingActiveIds)
    savedVisionBuildingValid = world.visionBuildingValid
    savedRecoveryFrontier = move(world.treeRecoveryFrontier)
    savedRecoverySeen = move(world.treeRecoverySeen)
    savedRecoveryClaimed = move(world.treeRecoveryClaimed)
  world.visionBuildingValid = false
  result = world.clone()
  world.map = move(savedMap)
  world.visibleStamp = move(savedVisibleStamp)
  world.sightWords = move(savedSightWords)
  world.exploredWords = move(savedExploredWords)
  world.visionBlockers = move(savedVisionBlockers)
  world.visionDirtyBlockers = move(savedVisionDirtyBlockers)
  world.visionField = move(savedVisionField)
  world.visionCounts = move(savedVisionCounts)
  world.visionOverlayTiles = move(savedVisionOverlayTiles)
  world.visionBuildingSources = move(savedVisionBuildingSources)
  world.visionBuildingActiveIds = move(savedVisionBuildingActiveIds)
  world.visionBuildingValid = savedVisionBuildingValid
  world.treeRecoveryFrontier = move(savedRecoveryFrontier)
  world.treeRecoverySeen = move(savedRecoverySeen)
  world.treeRecoveryClaimed = move(savedRecoveryClaimed)

proc restoreWorldKeepingMap*(world: World, snapshot: World) =
  ## Restores mutable world state while retaining the world's immutable MapData,
  ## rebuilding stripped derived vision caches cleanly via rebuildVision().
  if world == snapshot:
    return
  var
    savedMap = move(world.map)
    savedVisibleStamp = move(world.visibleStamp)
    savedSightWords = move(world.sightWords)
    savedVisionCounts = move(world.visionCounts)
    savedVisionBlockers = move(world.visionBlockers)
    savedExploredWords = move(world.exploredWords)
  world.restore(snapshot)
  world.map = move(savedMap)
  if world.map.side > 0 and world.players.len > 0 and
      world.visibleStamp.len != world.players.len:
    let
      cells = world.map.passable.len
      wordCount = (cells + 63) shr 6
    if savedVisibleStamp.len == world.players.len:
      world.visibleStamp = move(savedVisibleStamp)
      for player in 0 ..< world.players.len:
        if world.visibleStamp[player].len != cells:
          world.visibleStamp[player] = newSeq[uint32](cells)
        elif cells > 0:
          zeroMem(world.visibleStamp[player][0].addr, cells * sizeof(uint32))
    else:
      world.visibleStamp = newSeq[seq[uint32]](world.players.len)
      for player in 0 ..< world.players.len:
        world.visibleStamp[player] = newSeq[uint32](cells)
    if savedSightWords.len == world.players.len:
      world.sightWords = move(savedSightWords)
      for player in 0 ..< world.players.len:
        if world.sightWords[player].len != wordCount:
          world.sightWords[player] = newSeq[uint64](wordCount)
        elif wordCount > 0:
          zeroMem(world.sightWords[player][0].addr, wordCount * sizeof(uint64))
    else:
      world.sightWords = newSeq[seq[uint64]](world.players.len)
      for player in 0 ..< world.players.len:
        world.sightWords[player] = newSeq[uint64](wordCount)
    if savedVisionCounts.len == world.players.len:
      world.visionCounts = move(savedVisionCounts)
      for player in 0 ..< world.players.len:
        if world.visionCounts[player].len != cells:
          world.visionCounts[player] = newSeq[uint16](cells)
        elif cells > 0:
          zeroMem(world.visionCounts[player][0].addr, cells * sizeof(uint16))
    else:
      world.visionCounts = newSeq[seq[uint16]](world.players.len)
      for player in 0 ..< world.players.len:
        world.visionCounts[player] = newSeq[uint16](cells)
    if savedVisionBlockers.len == cells:
      world.visionBlockers = move(savedVisionBlockers)
    else:
      world.visionBlockers = newSeq[int16](cells)
    for i in 0 ..< cells:
      world.visionBlockers[i] = blockerHeightFor(world.blocker[i])
    world.exploredWords = move(savedExploredWords)
    world.rebuildExploredWords()
    if world.visionGeneration.len != world.players.len:
      world.visionGeneration = newSeq[uint32](world.players.len)
    for player in 0 ..< world.players.len:
      world.visionGeneration[player] = 1'u32
    world.visionField.resetFootprintPool(world.map.side, world.map.side)
    world.visionOverlayTiles.setLen(0)
    world.visionBuildingSources.setLen(0)
    world.visionBuildingActiveIds.setLen(0)
    world.visionBuildingValid = false
    world.visionDirtyBlockers.setLen(0)
    inc world.visionTerrainEpoch
    # Restoring derived sight after movement is not a new simulation sighting.
    world.rebuildVisionInternal(recordSightings = false)

proc openingDestination(map: MapData, player: int32): FixedVec2 =
  ## A spawn node and its home mine share an index. Expansion mines can
  ## appear between players' homes. Maps without nodes use the closest mine.
  let hall = footprintCenter(map.hallOrigin[player], BuildingTable[TownHallBuilding].footprint)
  result = map.playableCenter()
  var best = int64.high
  for i, mine in map.mines:
    let point = footprintCenter(mine.origin, BuildingTable[GoldMineBuilding].footprint)
    if i < map.nodes.len and map.nodes[i].kind == SpawnNode and
        map.nodes[i].player == player:
      return point
    let distance = lengthSquared(point - hall)
    if distance < best:
      result = point
      best = distance

proc newWorld*(
  map: MapData, maximumTicks: int32, settings = DiplomacySettings()
): World =
  ## Builds the opening position for one match.
  var diplomacy = settings
  let layout = map.settings.layout
  if layout.requiresEqualTeams:
    if settings.enabled or (settings.teams.len > 0 and settings.teams != map.teams):
      raise newException(LvdError,
        layout.layoutLabel() & " requires the same two fixed teams used to generate it.")
    diplomacy.teams = map.teams
  installImmutableLayers(map.terrain)
  let wordCount = (map.passable.len + 63) shr 6
  result = World(
    players: newSeq[Player](map.hallOrigin.len),
    buildingMemory: newSeq[BuildingMemory](map.hallOrigin.len),
    treeMemory: newSeq[TreeMemory](map.hallOrigin.len),
    pathQueues: newSeq[seq[PathRequest]](map.hallOrigin.len),
    diplomacy: initDiplomacy(map.hallOrigin.len, diplomacy),
    exploredCount: newSeq[int32](map.hallOrigin.len),
    visibleStamp: newSeq[seq[uint32]](map.hallOrigin.len),
    visionGeneration: newSeq[uint32](map.hallOrigin.len),
    explored: newSeq[seq[uint8]](map.hallOrigin.len),
    sightWords: newSeq[seq[uint64]](map.hallOrigin.len),
    exploredWords: newSeq[seq[uint64]](map.hallOrigin.len),
    visionBlockers: newSeq[int16](map.passable.len),
    visionCounts: newSeq[seq[uint16]](map.hallOrigin.len),
    visionOverlayTiles: newSeq[seq[int32]](map.hallOrigin.len),
    visionTerrainEpoch: 1'u64,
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
    result.players[player].lastMineGold = newSeq[int32](map.mines.len)
    for mine in map.mines:
      result.players[player].lastMineGold[mine.id - FirstMineId] = mine.gold
    result.visibleStamp[player] = newSeq[uint32](map.passable.len)
    result.explored[player] = newSeq[uint8](map.passable.len)
    result.sightWords[player] = newSeq[uint64](wordCount)
    result.exploredWords[player] = newSeq[uint64](wordCount)
    result.visionCounts[player] = newSeq[uint16](map.passable.len)
    result.visionGeneration[player] = 0
  for index in 0 ..< map.passable.len:
    if result.treeWood[index] > 0:
      result.blocker[index] = TreeBlocker
      result.visionBlockers[index] = 24'i16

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
    let toward = map.openingDestination(player)
    for _ in 0 ..< StartingPeons:
      let spawn = result.spawnToward(map.hallOrigin[player],
        BuildingTable[TownHallBuilding].footprint, toward)
      if not map.inGrid(spawn):
        raise newException(LvdError, "No room for the opening workers.")
      discard result.spawnUnit(player, PeonUnit, spawn)
      result.players[player].foodUsed += unitOf(player, PeonUnit).food
    result.recomputeFoodCap(player)

  result.rebuildVisionInternal()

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
    var units = 0'i64
    for unit in game.world.units:
      if unit.owner == slot and unit.state != UnitDying and unit.hp > 0:
        inc units
        if unit.kind != PeonUnit:
          army += unitOf(unit.owner, unit.kind).gold
    game.metrics.set(slot, ArmyMetric, army)
    game.metrics.setRtsStats(
      slot,
      game.world.players[slot].woodGathered,
      game.world.players[slot].foodUsed,
      game.world.players[slot].foodCap,
      units
    )
  game.history.capture(game.metrics, game.world.tick, force)

proc newGame*(
  map: MapData, maximumTicks: int32, settings = DiplomacySettings(),
  botCommandDelayTicks = BotCommandDelayTicks
): Game =
  ## Builds one match session around a fresh world.
  result = Game(
    inboxes: newSeq[Mailbox](map.hallOrigin.len),
    metrics: newMetrics(map.hallOrigin.len, TickRate),
    world: newWorld(map, maximumTicks, settings),
    botCommandDelayTicks: max(0'i32, botCommandDelayTicks),
    mapSeed: map.seed,
    maximumTicks: maximumTicks
  )
  when not defined(embedViewer):
    result.brains = newSeq[OverlordVm](map.hallOrigin.len)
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
