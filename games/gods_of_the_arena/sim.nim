## Gods of the Arena simulation: objects, vision, combat, and the tick.
##
## Planar unit motion uses Q16.16 tile-space bodies. Height, combat ranges,
## and replay integers stay on `WorldPoint`. This module must not import
## anything that returns a float. Graphics may sample `surfaceHeight` and
## must not write simulation state.
##
## BASIC decisions arrive through `onHeroTurn`. This module owns the
## VM type on `Game` but never runs a program.

import
  std/[algorithm, tables],
  bassy, fixxy,
  polyworld/[bodies, hashes, metrics, noises, pathing, profiles, rngs, tapes,
    visions, mailboxes],
  chats, combat, content, events, motions, progression, statuses, targets,
  maps, neutralprofiles, neutralspells,
  replays

export combat, events, statuses, neutralprofiles, neutralspells, HeroMaxLevel, progression

## Deterministic animation slots shared by every backend.

const
  runClip* = 0
  idleClip* = 1
  deathClip* = 2
  victoryClip* = 3
  attackClips* = [4, 5]
  heroRunClip* = 0
  heroIdleClip* = 1
  heroDeathClip* = 2
  heroAttackClips* = [3, 4]
  SpawnPortalAnchor = -1'i32
  MaxHeroOrders* = 32

var
  lanePathPoints*: array[3, seq[PathPoint]]
  lanePathTiles: array[3, seq[PathTile]]
  laneWorldLayers: array[3, seq[int32]]
  visionBlockers: seq[int16]
  visionSources: seq[VisionSource]
  visionSkipNow: seq[int32]
  navigationTiles, movementTiles: seq[PathTile]
  gotaWalkLayer: int
  gotaWalkDestLayer: int
  gotaWalkOrigin: FixedVec2

## Simulation

type
  Team* = enum RedTeam, BlueTeam
  MatchPhase* = enum Playing, Drafting
  FootmanState* = enum Marching, Fighting, Dying
  CampState* = enum RestingCamp, FightingCamp, ReturningCamp, EmptyCamp
  TowerTier* = enum OuterTower, InnerTower, GateTower
  BuildingKind* = enum TowerBuilding, BarracksBuilding
  WorldPoint* = object
    x*, y*, z*: int32
  ForcedMotion* = object
    started*, ends*: int32
    origin*, destination*: WorldPoint
    ignoreTerrain*: bool
  Heading* = object
    x*, z*: int32
  Rune* = enum
    NoRune, Haste, DoublePower, Renewal, Concealment, Echoes
  RiverState* = object
    stored*: Rune
    storageTicks*, charges*, drinkTicks*, renewalPollMs*: int32
    buffTicks*: array[Rune, int32]
  Courier* = object
    recipient*, ready*: int32
    cargo*: Item
    attribute*: PrimaryAttribute
    position*: WorldPoint
  Ward* = object
    id*: int32
    position*: WorldPoint
    team*: Team
    detecting*: bool
    expires*: int32
  Camp* = object
    boss*: bool
    center*: WorldPoint
    tier*, count*, appearance*: int
    state*: CampState
    targetId*, respawnTick*, lastSeenTick*: int32
    started*: bool
    poolVariant*: int32 = -1

  HeroVm* = ref object
    output*: PrintProc
    prepareDecision*: proc(tick: int32) {.closure.}
    pollRequests*: proc(): bool {.closure.}
    runtime*: Runtime
    structured*: bool
    legacyHeroData*: bool
    structureGlobals*: seq[GlobalView]
    structureFields*: seq[bool]
    structureArrays*: seq[ArrayView]
    limits*: Limits
    ready*: bool
    failed*: bool
    lastError*: string
    decisions*: int
    lastWork*, lastInstructions*: int64

  PathCacheKey = object
    startLayer, startX, startZ, finishLayer, finishX, finishZ: int
    tieOrder: PathTieOrder

  HexState* = object
    ticks*, ends*, airTicks*, drainEnds*: int32
    excessMana*: bool
  SpikeImpact* = object
    source*, target*, rank*, lands*: int32
    liftStarted*, liftSubtick*: int32 # Contact tick plus half-milliseconds within it.
  WinterStatus* = object
    novaTicks*, fieldTicks*, bindTicks*, auraRank*, auraTicks*: int32
    selfMilliseconds*, selfRemainder*, selfLearnTick*, channelEnds*: int32
    selfStarted*: bool
  WinterBind* = object
    source*, target*, started*, next*, ends*, pulses*, serial*: int32
  StormSight* = object
    team*: Team
    position*: WorldPoint
    ends*: int32
  VenomStatus* = object
    moveSlow*, attackSlow*, bonusTicks*, bonusDamage*, dispelSerial*, strikeTicks*: int32
  VenomPoison* = object
    source*, target*, rank*, started*, next*, ends*, pulses*, dispelSerial*: int32
    kind*: Ability
    awaitsRevival*: bool # Retaliation registered after the recipient was already dead.
    scalesHelper*, retaliationDone*: bool
  VenomBonusClear* = object
    source*, ends*: int32
  GuardianStatus* = object
    callTicks*, tauntTicks*, tauntSource*, spinTicks*, victoryTicks*: int32
    hungerTicks*, hungerMovePercent*, auraMilliseconds*, auraClockStarts*: int32
  GrudgeTimer* = object
    source*, target*, rank*, started*, next*, pulses*, limit*: int32
  AttackStart* = object
    source*, target*: int32
  EmberStatus* = object
    shockTicks*, shockPercent*, tempoTicks*, tempoStarts*, tempoLimit*: int32
    furnaceTicks*, furnaceMilliseconds*, furnaceDamage*: int32
    tempoSwing*: bool
  ScarStack* = object
    source*, target*, stacks*, ends*: int32
  NightStatus* = object
    slowTicks*, blinkTicks*, blinkTarget*, attackStarts*: int32
    critFailures*, evadeFailures*, blurMilliseconds*, blurSteps*: int32
    blurClockStarts*: int32 # First elapsed-time step after learning Mist Shroud.
    blurNear*, blurReady*: bool
  VeilStatus* = object
    graveTicks*, slowTicks*, slowPercent*, loomArmor*: int32
    loomPositive*, loomNegative*: int32
  GroveStatus* = object
    repelTicks*, guardTicks*, guardCaster*, regeneration*: int32
    auraRank*, auraTicks*: int32
  LoomRemoval* = object
    target*, ends*: int32
  CinderStatus* = object
    rank*, stacks*, ticks*: int32
  RangerStatus* = object
    arrowsAuto*, creepsDisabled*, auraInitialized*: bool
    manualArrowTarget*, slowRank*, slowTicks*: int32
    bonusAgility*, auraDamage*, auraOutput*, markMilliseconds*, auraMilliseconds*: int32
    splinterRank*, splinterTicks*: int32
    markClockStarts*, auraClockStarts*: int32 # First tick after skill learning.
  DuskStatus* = object
    shellRemaining*: int64 # Ten-thousandths of one HP, after damage mitigation.
    shellCaster*, shellRank*, shellTicks*: int32
    winterMarkRank*, winterMarkTicks*, winterMarkSource*, winterPoisonMilliseconds*: int32
    winterBoonRank*, winterBoonTicks*: int32
    reclaimTicks*, healingRemainder*: int32
  KnightStatus* = object
    rallyRank*, rallyTicks*, mightRank*, mightTicks*, mightDelayTicks*: int32
  FrostStatus* = object
    armorRank*, armorTicks*, slowTicks*: int32
  Footman* = object
    id*: int32
    boss*: bool
    ward*: bool
    neutral*: NeutralKind
    neutralAura*: NeutralAura
    neutralCast*: NeutralCast
    echoEnds*, echoDamage*, echoHp*: int32
    siege*: bool
    upgrades*: int32
    empowered*, mega*: bool
    kind*: CreepKind
    camp*: int
      ## Zero for lane creeps, otherwise the one-based camp index.
    campTier*, appearance*: int
    leader*: bool
    home*: WorldPoint
    team*: Team
      ## For neutrals this is only the mirrored navigation orientation.
    lane*: int
    position*: WorldPoint
    facing*: Heading
    velocity*: Heading
    body*: Body
    hp*: int32
    state*: FootmanState
    waypointIndex*: int
    movePath*: seq[PathTile]
    movePathIndex*: int
    moveGoal*: WorldPoint
    moveRevision*: int32
    nextPathTick*: int32
    stuckTicks*: int32
    targetId*: int32
    targetHeroId*: int32
    targetBuildingId*: int32
    attackingFort*: bool
    swingClip*: int
    swingTicks*: int32
    damageLanded*: bool
    animClip*: int
    animTicks*: int32
    deathTicks*: int32
    surfaceHint*: int32
    navLayer*: int32
    damageRemainder*: int32
    frost*: FrostStatus
    knight*: KnightStatus
    dusk*: DuskStatus
    ranger*: RangerStatus
    grove*: GroveStatus
    veil*: VeilStatus
    night*: NightStatus
    ember*: EmberStatus
    guardian*: GuardianStatus
    venom*: VenomStatus
    winter*: WinterStatus
    effects*: UnitEffects
    neutralClapTicks*, bossSlamTicks*: int32
    bossBlockUntil*: int32
    forcedMotion*: ForcedMotion
    combat*: CombatProfile
    hexState*: HexState
    controls*: array[ControlEffect, ControlTimer]

  HeroOrder* = object
    kind*: uint8
    first*, second*: int32
    offset*: FixedVec2

  Hero* = ref object
    id*: int32
    team*: Team
    slot*: int
    lane*: int
    class*: HeroClass
    drafted*: bool
    position*: WorldPoint
    spawnPosition*: WorldPoint
    facing*: Heading
    velocity*: Heading
    body*: Body
    hp*: int32
    maxHp*: int32
    mana*: int32
    maxMana*: int32
    level*: int
    xp*: int
    totalXp*: int
    creepXpRemainder*: int
      ## Carries fractional shared creep XP between deaths.
    gold*: int
    river*: RiverState
    relicUntil*: int32
    reviving*: bool
    buybackReady*: int32
    reliableGold*: int
    pearlCooldownEnds*: int32
    deaths*: int32
    killStreak*: int32 # Consecutive credited enemy-hero kills.
    state*: FootmanState
    waypointIndex*: int
    targetFootmanId*: int32
    targetHeroId*: int32
    targetBuildingId*: int32
    attackingFort*: bool
    swingClip*: int
    swingTicks*: int32
    damageLanded*: bool
    attacksLanded*: int32
    animClip*: int
    animTicks*: int32
    deathTicks*: int32
    surfaceHint*: int32
    navLayer*: int32
    attackObjectId*: int32
    attackMoving*: bool
    hasOrder*: bool
    activeOrder*: HeroOrder
    queuedOrders*: seq[HeroOrder]
    movePath*: seq[WorldPoint]
    movePathLayers*: seq[int32]
    movePathIndex*: int
    moveTileX*: int
    moveTileY*: int
    moveOffset*: FixedVec2
    hasMoveTarget*: bool
    moveRevision*: int32
    stuckTicks*: int32
    inventory*: array[InventorySlots, Item]
    itemCounts*: array[InventorySlots, int32]
    hasQueuedCast*: bool
    queuedCastSlot*: HeroAbilitySlot
    queuedCastTarget*: int32
    queuedCastPoint*: WorldPoint
    castPoseUntil*, castSerial*: int32
    abilityLevels*: array[HeroAbilitySlot, int32]
    attributeLevel*: int32
    cooldowns*: array[HeroAbilitySlot, int32]
    charges*: array[HeroAbilitySlot, int32]
    recharges*: array[HeroAbilitySlot, int32]
    spellsReady*: bool
    prismAttribute*: PrimaryAttribute
    tideCooldownEnds*: int32
    potionCooldownEnds*: array[RecoveryKind, int32]
    recoveryItems*: array[RecoveryKind, Item]
    recoverySources*: array[RecoveryKind, int32]
    recoveryStarted*, recoveryApplied*: array[RecoveryKind, int32]
    portalEnds*, portalCooldownEnds*, portalTowerId*: int32
    portalDestination*: WorldPoint
    lastTowerPortal*: int32
    lastTowerDestination*: WorldPoint
    damageRemainder*: int32
    frost*: FrostStatus
    knight*: KnightStatus
    dusk*: DuskStatus
    ranger*: RangerStatus
    grove*: GroveStatus
    veil*: VeilStatus
    night*: NightStatus
    ember*: EmberStatus
    guardian*: GuardianStatus
    venom*: VenomStatus
    winter*: WinterStatus
    effects*: UnitEffects
    neutralClapTicks*, bossSlamTicks*: int32
    forcedMotion*: ForcedMotion
    combat*: CombatProfile
    hexState*: HexState
    vitalFailures*: int32
    cinder*: CinderStatus
    controls*: array[ControlEffect, ControlTimer]
    lastActionError*: ActionError

  Fort* = object
    id*: int32
    team*: Team
    center*: WorldPoint
    hp*: int32
    backdoorOpen*: bool
    backdoorDamage*: int32

  Building* = object
    kind*: BuildingKind
    rangedHall*: bool
    guardsGod*: bool
    fountain*: bool
    spawn*: WorldPoint
    footprint*: seq[PathTile]
    occupied*: bool
    knownAlive*: array[Team, bool]
    id*: int32
    team*: Team
    lane*: int
    tier*: TowerTier
    position*: WorldPoint
    facing*: Heading
    hp*: int32
    maxHp*: int32
    backdoorOpen*: bool
    backdoorDamage*: int32
    targetId*: int32
    attackTicks*: int32

  WorldObject* = object
    id*: int32
    kind*: int32
    class*: int32
    team*: Team
    position*: WorldPoint
    hp*: int32
    maxHp*: int32
    alive*: bool
    level*, mana*, maxMana*: int32
    inventory*: array[InventorySlots, Item]
    itemCounts*: array[InventorySlots, int32]
    facing*, velocity*: Heading
    targetId*: int32
    controlTicks*: array[ControlEffect, int32]
    camp*: int
    leader*, returning*: bool

  NavTile* = object
    layer*: int
    x*: int
    z*: int

  SpellCast* = object
    ability*: Ability
    level*: int32
    heroLevel*: int
      ## Caster level at release; later level-ups cannot alter pending impacts.
    heroId*: int32
    targetId*: int32
    origin*: WorldPoint
    position*: WorldPoint
    direction*: Heading
    castAim*: WorldPoint # Original ground point, independent of a wave endpoint.
    started*: int32
    impact*: int32
    ends*: int32
    resolved*, released*: bool
    bouncesLeft*, bouncePauseSteps*, serial*: int32
    effectStarted*, effectStep*: int32
    carrierHit*: bool
    periodicDone*: bool # Scripted timer completion is independent of the carrier.
    waveDamageSpent*: int64 # Nominal wave damage in ten-thousandths of one HP.
    hitIds*: seq[int32] # Per-wave victims; pierces each eligible unit once.

  ItemUse* = object
    ## Presentation events regenerated by successful item commands each tick.
    item*: Item
    origin*, position*: WorldPoint

  AttackEffect* = object
    ## Captures a basic attack before death or retargeting clears its target.
    sourceId*: int32
    style*: HeroAttackStyle
    leaves*: bool
    origin*, position*: WorldPoint

  RewardEffect* = object
    ## Presents one recipient's actual reward at the defeated unit's position.
    heroId*, victimId*: int32
    position*: WorldPoint
    gold*, xp*: int

  DenyEffect* = object
    ## Records one hero's lethal basic hit against a denyable allied unit.
    heroId*, victimId*: int32
    position*: WorldPoint

  TowerShot* = object
    laneShot*: bool
    projectileStep*, damageFraction*: int32
    weaponOverride*: bool
    attackWeapon*: Weapon
    sourceId*, targetId*, damage*, rimeRank*, vitalStun*, causticRank*: int32
    team*: Team
    previous*, position*: WorldPoint
    started*, impact*: int32

  HitKind = enum UnitHit, StructureHit, GodHit
  HitKey = tuple[kind, class, x, y, z, spawnX, spawnY, spawnZ: int32]
  CombatHit = object
    kind: HitKind
    target, source, damage, fraction: int32
    cause: EventCause
    detail: int32
    priority: uint32
    sourceKey: HitKey
    rimeRank, vitalStun, causticRank: int32
    cannotMiss: bool
    weaponOverride: bool
    attackWeapon: Weapon
  HeroDamageTrace = object
    tick, source, target: int32
  DeathReward = object
    target, source: int32
  NeutralWave* = object
    source*, started*, travelled*, remaining*: int32
    spell*: NeutralSpell
    origin*, previous*, position*: WorldPoint
    direction*: Heading
    hitIds*: seq[int32]

  CollisionUnit = object
    body: Body
    index: int
    layer: int32
    team: Team
    hero, fixed: bool

  World* = ref object
    when defined(gotaTestRoom):
      testTowerRespawnTick: int32
    when defined(replayEvents):
      events*: seq[GameEvent]
      eventTick: int32
    heroSpawns*: array[2, WorldPoint]
    casts*: seq[SpellCast]
    neutralWaves*: seq[NeutralWave]
    scars*: seq[ScarStack]
    grudges*: seq[GrudgeTimer]
    guardianStarts*: seq[AttackStart]
    venomPoisons*: seq[VenomPoison]
    venomBonusClears*: seq[VenomBonusClear]
    spikeImpacts*: seq[SpikeImpact]
    winterBinds*: seq[WinterBind]
    stormSights*: seq[StormSight]
    loomRemovals*: seq[LoomRemoval]
    winterAttackRanks*: Table[int32,int32]
    stormVisionActive: bool
    itemUses*: seq[ItemUse]
    attackEffects*: seq[AttackEffect]
    rewardEffects*: seq[RewardEffect]
    denyEffects*: seq[DenyEffect]
    towerShots*: seq[TowerShot]
    stats*: CombatStats
    ## One match. A ref so `a = b` aliases and a second world is `clone()`.
    footmen*: seq[Footman]
    camps*: seq[Camp]
    heroes*: seq[Hero]
    forts*: array[2, Fort]
    buildings*: seq[Building]
    occupancy*: seq[seq[int16]]
    navigationRevision*: int32
    pathCache: Table[PathCacheKey, seq[PathTile]]
    pathCacheRevision: int32
    spawnIntervalTicks*: int32
    waveNumber*: int32
    spawnTimerTicks*: int32
    gameOver*: bool
    draw*: bool
    winner*: Team
    collectingHits, resolvingHits: bool
    hits: seq[CombatHit]
    rewards: seq[DeathReward]
    rewardAlive: seq[bool]
    heroDamageTrace: seq[HeroDamageTrace]
    rng*: Rng
    matchSeed*: int32
    nextFootmanId*: int32
    tick*: int32
    phase*: MatchPhase
    draftMode*: DraftMode
    drafting*: bool
      ## Preserves the initial setup when capturing a replay after drafting.
    draftOrder*: seq[int]
    draftTurn*: int
    draftTicks*: int32
    draftTurnTicks*: int32
    preparationTicks*: int32
      ## Elapsed live opening ticks after the final pick; capped at 30 seconds.
    heroTurnTicks*: int32
    heroTurnStart*: int
    teamHeroKills*: array[2, int]
    firstBloodClaimed*: bool
    teamHeroDeaths*: array[2, int]
    rune*, lastRuneSpawned*: Rune
    runePoint*: WorldPoint
    relicDrop*: WorldPoint
    relicExpires*: int32
    glyphReady*, fortifiedUntil*: array[Team, int32]
    couriers*: array[Team, Courier]
    wards*: seq[Ward]
    teamVisible*: array[2, seq[uint8]]
    teamExplored*: array[2, seq[uint8]]
    visionCache: array[2, ref VisionCache]
    visionSkipKeys: seq[int32]
    scriptObjects: array[Team, seq[WorldObject]]
    scriptObjectCount: array[Team, int]
    scriptObjectsHeroId: array[Team, int32]
    scriptObjectsTick: array[Team, int32]
    observationsFrozen: bool
    observedObjects: seq[WorldObject]
    observedSpells: array[Team, seq[SpellCast]]
  GameSubmission* = object
    action*: ReplayAction
    mailbox*: bool
    humanChat*: bool
    text*: string
  Game* = ref object
    ## One match session. World is the hashable sim; everything else is
    ## tape, map, and agents.
    world*: World
    metrics*: MatchMetrics
    history*: MetricHistory
    map*: MapData
    recorder*: ReplayRecorder
    replayData*: ReplayData
    replayPlayer*: ReplayPlayer
    chatView*: ReplayChatView
    countedReplayActions, replayCommands: int
    hashCheck*: ReplayHashCheck
    historyPlayback*: bool
    replayMode*: bool
    recordingError*: string
    networked*: bool
    submissions*: seq[GameSubmission]
    networkActions*: seq[ReplayAction]
    actionResults*: seq[tuple[action: ReplayAction, accepted: bool]]
    heroVms*: seq[HeroVm]
    structuredBots*: bool
    structureCounts*: array[Team, array[8, int32]]
    inboxes*: seq[Mailbox]
    nextFootmen: seq[Footman]
    nextHeroes: seq[Hero]
    collisionUnits: seq[CollisionUnit]
    collisionOrder: seq[int]
    collisionOffsets: seq[FixedVec2]
    targetSpace: TargetSpace

var
  navigationWorld: World
  gotaWalkTeam: Team

const
  WorldScale* = ReferenceWorldUnitsPerTile
  FirstTowerId = 10'i32
  FirstBarracksId = 40'i32
  FirstFountainId* = 60'i32
  FountainHp* = 50000'i32
  FountainRange* = referenceDistance(800)
  FountainInterval* = millisecondsToTicks(150)
  WaypointRadius* = 6 * WorldScale
  WaypointSpacing = 10 * WorldScale
  PathPointRadius = WorldScale div 3
  ChasePathTicks = legacyTicks(6)
  FailedPathTicks = ticks(1)
  TowerHitPoints*: array[TowerTier, int32] = [1300'i32, 1600, 1600]
  TowerDamages*: array[TowerTier, int32] = [100'i32, 120, 122]
  BarracksHitPoints* = 1500'i32
  TowerAttackRanges*: array[TowerTier, int32] = [
    referenceDistance(700), referenceDistance(700), referenceDistance(700)]
  TowerAttackTicks* = ticks(1)
  TowerShotStep* = 18 * WorldScale * TickMilliseconds div 1000
  TowerImpactTicks* = millisecondsToTicks(500)
  TowerSiegeRange* = 105_000'i32

proc config*(game: Game): lent GotaConfig =
  ## Borrows the match configuration owned by the live or loaded replay.
  if game.recorder != nil:
    return game.recorder.data.config
  game.replayData.config

proc worldPoint*(point: PathPoint): WorldPoint =
  ## Converts one exact 1/32-tile path point into integer world units.
  const PathUnit = WorldScale div PathUnitsPerTile
  WorldPoint(
    x: point.x * PathUnit,
    y: point.y * PathUnit,
    z: point.z * PathUnit
  )

proc heading*(x, z: int32): Heading =
  ## Creates an integer heading from a non-normalized planar direction.
  Heading(x: x, z: z)

proc `-`(first, second: WorldPoint): WorldPoint =
  ## Subtracts two authoritative world positions.
  WorldPoint(
    x: first.x - second.x,
    y: first.y - second.y,
    z: first.z - second.z
  )

proc `+`(first, second: WorldPoint): WorldPoint =
  ## Adds two authoritative world offsets.
  WorldPoint(
    x: first.x + second.x,
    y: first.y + second.y,
    z: first.z + second.z
  )

proc distanceSquared(first, second: WorldPoint): int64 =
  ## Returns squared planar distance without floating-point arithmetic.
  let
    x = int64(first.x) - int64(second.x)
    z = int64(first.z) - int64(second.z)
  x * x + z * z

proc within*(first, second: WorldPoint, distance: int32): bool =
  ## Tests a planar range using squared authoritative integer units.
  distanceSquared(first, second) <= int64(distance) * int64(distance)

proc scaledPlanar(direction: WorldPoint, distance: int32): WorldPoint =
  ## Scales an integer direction to an exact signed planar distance.
  let length = integerSqrt(
    int64(direction.x) * int64(direction.x) +
    int64(direction.z) * int64(direction.z)
  )
  if length == 0:
    return
  WorldPoint(
    x: int32(roundDivision(int64(direction.x) * distance, length)),
    z: int32(roundDivision(int64(direction.z) * distance, length))
  )

proc targetBefore(position: WorldPoint, id: int32,
    previous: WorldPoint, previousId: int32, team: Team): bool =
  ## Breaks equal-distance target ties by team-relative position and identity.
  if previousId == 0:
    return true
  let direction = if team == RedTeam: 1'i32 else: -1'i32
  (direction * position.z, direction * position.x, position.y, id) <
    (direction * previous.z, direction * previous.x, previous.y, previousId)

proc floorWorldTile(value: int32): int =
  ## Floors a signed fixed-point coordinate to its whole world tile.
  if value >= 0:
    int(value div WorldScale)
  else:
    -int(((-int64(value)) + int64(WorldScale) - 1) div
      int64(WorldScale))

proc floorWorldTile(value: int32, team: Team): int =
  ## Resolves exact cell-edge ties in the unit's rotated coordinate frame.
  floorWorldTile(value) - int(team == BlueTeam and value mod WorldScale == 0)

proc fixedSurfaceHeight(position: WorldPoint, team = RedTeam): int32
proc fixedSurfaceHeightNear*(
    position: WorldPoint,
    referenceY: int32,
    team = RedTeam
): int32

proc initTowers(world: World, map: MapData) =
  ## Creates towers at the courts selected by this map's layout.
  for lane in 0 .. 2:
    for team in Team:
      for tier in TowerTier:
        let
          hitPoints = TowerHitPoints[tier]
          site = map.layout.towers[lane][team.ord][tier.ord]
          facing = heading(
            site.facing.x - site.position.x,
            site.facing.z - site.position.z
          )
        var position = worldPoint(site.position)
        position.y = fixedSurfaceHeight(position, team)
        world.buildings.add Building(
          id: FirstTowerId + world.buildings.len.int32,
          team: team,
          lane: lane,
          tier: tier,
          position: position,
          facing: facing,
          hp: hitPoints,
          maxHp: hitPoints
        )

const
  FootmanHp* = 550'i32
  FootmanDamage* = 19'i32
  FootmanMovePerTick* = int32(325 * WorldScale.int64 * TickMilliseconds div 128000)
  FootmanBodyRadius = 0.22'fx
  HeroBodyRadius = 0.28'fx
  BodyTurnRate = 0.252'fx
  HeroTurnRate = 0.792'fx
    ## A full 180-degree movement turn finishes at the original angular speed with a 30 ms step.
  FootmanSightRadius* = 5 * WorldScale
  HeroSightRadius* = 12 * WorldScale
  FootmanTowerSightRadius = 7 * WorldScale
  FootmanMeleeRange* = referenceDistance(100)
  FootmanRangedRange* = referenceDistance(500)
  CreepXpRange* = referenceDistance(1225)
  CreepNearbyXp* = 62
  CreepLastHitPercent = 15
  CreepXpScale = 6000
    ## Keeps percentage splits exact for teams of up to five heroes.
  FortRange = 255_000'i32
  FortSightRange* = referenceDistance(1800)
  HeroMeleeIdleRange* = 150_000'i32
    ## Standing melee heroes auto-attack enemies this close.
  HeroMeleeAttackMoveRange* = 480_000'i32
    ## Attack-move melee chase radius, much larger than idle aggro.
  HeroLanes = [0, 0, 1, 2, 2]
  TowerXpReward = 200
  GodXpReward* = 1000
  DecisionTicks = 1'i32
    ## Ticks between hero VM decisions. One decision per simulation tick.
  FortObjectKind = 1'i32
  HeroObjectKind = 2'i32
  FootmanObjectKind = 3'i32
  TowerObjectKind = 4'i32
  BarracksObjectKind = 5'i32
  NeutralObjectKind* = 6'i32
  FountainObjectKind* = 7'i32
  WardObjectKind* = 8'i32
  WardHp* = 200'i32
  WardDetectionRange* = referenceDistance(800)
  NeutralAggroTiles* = 2'i32
  NeutralLeash* = referenceDistance(600) # war3mapMisc MaxGuardDistance
  BossLeash* = 12 * WorldScale # Existing scripted boss-region adapter.
  CampRespawnRadius* = 3 * WorldScale
  CampRespawnTicks* = ticks(60)
  NeutralHealth* = [100'i32, 180, 300]
  NeutralDamage* = [8'i32, 14, 20]
  NeutralXp* = [20, 35, 50]
  NeutralGold* = [10, 20, 30]
  RedFortId = 1'i32
  BlueFortId = 2'i32
  FirstHeroId* = 100'i32
  FirstFootmanId = 1000'i32
  UnitCap* = 120 * CreepsPerBarracks
    ## Maximum lane-creep population, including lingering corpses.
  CorpseLingerTicks = legacyTicks(60)
  FootmanDeathTicks* = legacyTicks(24)
  HeroDeathTicks* = legacyTicks(24)
  FortHp* = 4250'i32

proc faction*(unit: Footman): int32 =
  ## Returns a playable team or the independent neutral faction, two.
  if unit.camp > 0:
    2
  else:
    unit.team.ord.int32

proc faction*(value: WorldObject): int32 =
  ## Keeps neutral observations separate from their navigation orientation.
  if value.kind == NeutralObjectKind:
    2
  else:
    value.team.ord.int32

proc runeDurationTicks*(rune: Rune): int32 =
  ## AIsp/AIrr/AIsl/AIv1/A0GR active map object durations.
  ticks([0, 30, 45, 30, 45, 75][rune.ord])

proc hasRuneBuff*(hero: Hero, rune: Rune): bool =
  rune != NoRune and hero.river.buffTicks[rune] > 0

proc hasRuneBuffs*(hero: Hero): bool =
  for rune in Rune:
    if hero.hasRuneBuff(rune): return true

proc bossUpgradeLevel*(battleTicks: int32): int32 =
  ## RO1/R00F: one research level every five battle minutes, ten levels.
  int32(clamp(battleTicks.int64 * TickMilliseconds div 300000, 0'i64, 10'i64))

proc bossArmorHundredths*(unit: Footman): int32 =
  ## n00L base armor plus A142's self-only half-point steps (levels 1–10).
  300 + 50 * (1 + min(9'i32, max(0'i32, unit.upgrades)))

proc creatureSpell*(unit: Footman): NeutralSpell =
  if unit.boss: ArenaTremor else: unit.neutral.neutralSpell

proc neutralSlowPercent*[T: Hero | Footman](unit: T): int32 =
  # Keep the established additive movement/attack modifier model.
  (if unit.neutralClapTicks > 0: SeismicCrash.spellSpec.slowPercent else: 0'i32) +
    (if unit.bossSlamTicks > 0: ArenaTremor.spellSpec.slowPercent else: 0'i32)

proc unitMaxHp*(unit: Footman): int32 =
  if unit.ward: return WardHp
  if unit.neutral != LegacyNeutral: return unit.neutral.neutralSpec.hp
  ## Returns a lane creep's health or the camp tier and leader health.
  if unit.camp == 0:
    if unit.echoEnds > 0: return unit.echoHp
    if unit.siege: return 550
    let levels = if unit.mega: 30'i32 else: unit.upgrades
    if unit.empowered:
      return if unit.kind == MeleeCreep: 700 + levels * 19 else: 475 + levels * 18
    return (if unit.kind == MeleeCreep: FootmanHp else: 300) + levels * 10
  if unit.boss: return 7500 + 500 * unit.upgrades
  NeutralHealth[unit.campTier - 1] * (if unit.leader: 2 else: 1)

proc unitDamage*(unit: Footman): int32 =
  if unit.ward: return 0
  if unit.neutral != LegacyNeutral:
    let spec = unit.neutral.neutralSpec
    return spec.damageBase + spec.damageDice
  ## Returns the melee damage for a lane creep or neutral camp member.
  if unit.camp == 0:
    if unit.echoEnds > 0: return unit.echoDamage
    if unit.siege: return 35
    let levels = if unit.mega: 30'i32 else: unit.upgrades
    if unit.empowered:
      return if unit.kind == MeleeCreep: 36 + levels * 2 else: 41 + levels * 3
    return if unit.kind == MeleeCreep: FootmanDamage + levels else: 21 + levels * 2
  if unit.boss: return 65 + 10 * unit.upgrades
  NeutralDamage[unit.campTier - 1] * (if unit.leader: 3 else: 2) div 2

proc neutralStrikeDamage*(world: World, unit: Footman): int64 =
  ## Fixed hundredths of a hundredth; retain aura fractions through projectiles.
  var base = unit.unitDamage
  if unit.neutral != LegacyNeutral:
    let spec = unit.neutral.neutralSpec
    for die in 0..<spec.damageDice: base += world.rng.below(spec.damageSides)
  result = int64(base) * (100 + unit.neutralAura.damagePercent) * 100 +
    int64(unit.ranger.auraDamage) * 10000
  # ACct authors 20% and 2x. Independent rolls are an explicit RNG adapter;
  # the native engine's PRD coefficient and initialization remain unresolved.
  if unit.neutral.nativeCritical and world.rng.below(100) < 20: result *= 2

proc updateNeutralAuras*(world: World) =
  ## Rebuild source-owned neutral friendship buffs. Equal auras do not stack.
  for unit in world.footmen.mitems:
    let armorUntil = unit.neutralAura.armorUntil
    unit.neutralAura = NeutralAura()
    if armorUntil > world.tick:
      unit.neutralAura.armorUntil = armorUntil
      unit.neutralAura.armorHundredths = 300
  for source in world.footmen:
    if source.hp <= 0 or source.state == Dying: continue
    let aura = source.neutral.nativeAura
    if aura == NeutralAura(): continue
    for target in world.footmen.mitems:
      if target.hp <= 0 or target.state == Dying or target.camp == 0 or
          not within(source.position, target.position, referenceDistance(900)): continue
      # All current ordinary camp actors are owned by the neutral faction.
      # Navigation-side Team is not ownership and must not split the aura.
      target.neutralAura.damagePercent = max(target.neutralAura.damagePercent, aura.damagePercent)
      target.neutralAura.attackSpeed = max(target.neutralAura.attackSpeed, aura.attackSpeed)
      target.neutralAura.manaRegenHundredths = max(target.neutralAura.manaRegenHundredths, aura.manaRegenHundredths)
      if not target.boss: # ACua excludes ancient units; n00L is ancient.
        target.neutralAura.regenHundredths = max(target.neutralAura.regenHundredths, aura.regenHundredths)
      if aura.armorHundredths > 0:
        target.neutralAura.armorHundredths = aura.armorHundredths
        target.neutralAura.armorUntil = world.tick + millisecondsToTicks(4000)

proc returning*(world: World, unit: Footman): bool =
  ## Reports guard movement, independently of damage/target eligibility.
  unit.camp > 0 and world.camps[unit.camp - 1].state == ReturningCamp

proc protectedReturn(world: World, unit: Footman): bool =
  ## Preserve the separate scripted-boss adapter; ordinary guards stay vulnerable.
  unit.boss and world.returning(unit)

proc spellExcluded(world: World, unit: Footman): bool =
  unit.ward or world.protectedReturn(unit)

proc guardRange*(camp: Camp): int32 =
  if camp.boss: BossLeash else: NeutralLeash

proc guardHomeRadius(unit: Footman): int32 =
  # Arrival tolerates the actor footprint around the generated home cell.
  # Keep the separate boss-region adapter unchanged.
  WorldScale div 2 + (if unit.boss: 0'i32 else: tilesToWorld(unit.body.radius, WorldScale))

proc detects*(world: World, team: Team, point: WorldPoint): bool

proc hostile*(world: World, unit: Footman, team: Team,
    engageResting = false): bool =
  ## Allows deliberate camp attacks but keeps resting camps out of idle scans.
  if unit.hp <= 0 or unit.state == Dying or unit.effects.untargetable(world.tick):
    return false
  if unit.effects.invisible(world.tick) and not world.detects(team, unit.position): return false
  if unit.camp == 0:
    return unit.team != team
  let state = world.camps[unit.camp - 1].state
  state == FightingCamp or (state == ReturningCamp and not unit.boss) or
    (engageResting and state == RestingCamp)

proc startingForts(map: MapData): array[2, Fort] =
  ## Places both gods at the selected layout's fort centers.
  for team in Team:
    result[team.ord] = Fort(
      id: (if team == RedTeam: RedFortId else: BlueFortId),
      team: team,
      hp: FortHp,
      center: worldPoint(map.layout.forts[team.ord])
    )

proc cloneHeroes(heroes: seq[Hero]): seq[Hero] =
  ## Copies each hero so two worlds never share a path seq.
  result.setLen(heroes.len)
  for i, hero in heroes:
    result[i] = Hero()
    result[i][] = hero[]

proc copyWinterRanks(ranks:Table[int32,int32]):Table[int32,int32] =
  result=initTable[int32,int32]()
  for target,rank in ranks:result[target]=rank

proc clone*(w: World): World =
  ## Deep copy. Heroes are refs and must be cloned one by one.
  result = World()
  result[] = w[]
  # Disposable ray masks must not multiply across replay checkpoints.
  result.visionCache = default(array[2, ref VisionCache])
  result.stats = w.stats.clone()
  result.heroes = cloneHeroes(w.heroes)
  result.winterAttackRanks=copyWinterRanks(w.winterAttackRanks)
  result.rewardEffects = @[]
  result.denyEffects = @[]
  when defined(replayEvents):
    result.events = @[]

proc restore*(w: World, snapshot: World) =
  ## Overwrites in place, keeping the caller's ref identity.
  w[] = snapshot[]
  w.visionCache = default(array[2, ref VisionCache])
  w.stats = snapshot.stats.clone()
  w.heroes = cloneHeroes(snapshot.heroes)
  w.winterAttackRanks=copyWinterRanks(snapshot.winterAttackRanks)
  w.rewardEffects = @[]
  w.denyEffects = @[]
  when defined(replayEvents):
    w.events = @[]
    w.eventTick = w.tick
  navigationWorld = w

proc buildSightTerrain(): tuple[
    terrainHeights,
    blockerHeights: seq[int16]
] =
  ## Builds one integer occlusion grid from terrain and forest tiles.
  let cellCount = mapTiles() * mapTiles()
  result.terrainHeights = newSeq[int16](cellCount)
  result.blockerHeights = newSeq[int16](cellCount)
  for value in result.terrainHeights.mitems:
    value = int16.low
  for layer in layers:
    if layer.water:
      continue
    for z in 0 ..< layer.depth:
      for x in 0 ..< layer.width:
        let
          tile = layer.tiles[z * layer.width + x]
          mapX = layer.originX + x - mapOrigin()
          mapZ = layer.originZ + z - mapOrigin()
        if not tile.exists or mapX < 0 or mapX >= mapTiles() or
            mapZ < 0 or mapZ >= mapTiles():
          continue
        let
          index = mapZ * mapTiles() + mapX
          mean = int16(
            (int32(tile.tops[0]) + int32(tile.tops[1]) +
              int32(tile.tops[2]) + int32(tile.tops[3])) div 4
          )
        result.terrainHeights[index] = max(
          result.terrainHeights[index],
          mean
        )
  let ground = layers[GroundLayer]
  for z in 0 ..< ground.depth:
    for x in 0 ..< ground.width:
      let index = z * ground.width + x
      if ground.tiles[index].kind == TreeTile or
        ground.tiles[index].kind == ArenaRockKind:
          result.blockerHeights[
            z * ground.width + x
          ] = 24
  for value in result.terrainHeights.mitems:
    if value == int16.low:
      value = 0

var sightTerrain: tuple[terrainHeights, blockerHeights: seq[int16]]

proc sightBounds(position: WorldPoint): array[4, int32] =
  ## Includes both cells at exact borders so half turns preserve coverage.
  let
    x = int32(floorWorldTile(position.x) + mapTiles() div 2)
    z = int32(floorWorldTile(position.z) + mapTiles() div 2)
  [x - int32(position.x mod WorldScale == 0),
    z - int32(position.z mod WorldScale == 0), x, z]

iterator sightTiles(position: WorldPoint): tuple[x, z: int32] =
  ## Yields each in-bounds visibility cell touched by one world position.
  let bounds = sightBounds(position)
  for z in max(0'i32, bounds[1]) .. min(mapTiles().int32 - 1, bounds[3]):
    for x in max(0'i32, bounds[0]) .. min(mapTiles().int32 - 1, bounds[2]):
      yield (x, z)

proc addVisionSource(position: WorldPoint, radius: int32, eyeHeight: int16) =
  ## Adds each cell touched by an observer, including exact tile boundaries.
  for tile in sightTiles(position):
    visionSources.add VisionSource(
      x: tile.x, z: tile.z, radius: radius, eyeHeight: eyeHeight
    )

proc addVisionBlocker(position: WorldPoint, height: int16) =
  ## Raises the occluder height in each cell touched by a structure's center.
  for tile in sightTiles(position):
    let index = tile.z * mapTiles() + tile.x
    visionBlockers[index] = max(visionBlockers[index], height)

proc battleTick*(world: World): int32 {.raises: [].}

proc isNight*(world: World): bool =
  (max(0'i32, world.battleTick()) div ticks(360)) mod 2 == 1

proc heroSightRange*(world: World, hero: Hero): int32 =
  let r = hero.class.heroSpec.reference
  if not r.enabled: return HeroSightRadius
  referenceDistance(if world.isNight: r.nightSight else: r.daySight)

proc buildingSightRange*(world: World, building: Building): int32 =
  if building.fountain: return referenceDistance(1300)
  if building.kind == BarracksBuilding:
    return referenceDistance(if world.isNight: 600 else: 900)
  referenceDistance(if world.isNight: 800 else: 1900)

proc addExactVisionSource(position: WorldPoint, range: int32, eyeHeight: int16) =
  ## Preserve authored ranges instead of rounding structures to whole tiles.
  for tile in sightTiles(position):
    visionSources.add VisionSource(x: tile.x, z: tile.z,
      radius: (range + WorldScale - 1) div WorldScale + 1,
      eyeHeight: eyeHeight, units: WorldScale, range: range,
      offsetX: position.x - (tile.x - mapTiles().int32 div 2) * WorldScale - WorldScale div 2,
      offsetZ: position.z - (tile.z - mapTiles().int32 div 2) * WorldScale - WorldScale div 2)

proc fillVisionKeys(world: World, dest: var seq[int32]) =
  ## Records living observers and the towers or forts that occlude them.
  dest.setLen(0)
  dest.add int32(world.heroes.len)
  for i in 0 ..< world.heroes.len:
    let hero = world.heroes[i]
    dest.add hero.id
    dest.add int32(hero.team.ord)
    dest.add int32(hero.state != Dying and hero.hp > 0 and
      not hero.effects.active(BanishEffect, world.tick))
    dest.add world.heroSightRange(hero)
    dest.add sightBounds(hero.position)
  dest.add int32(world.footmen.len)
  for footmanSlot in 0 ..< world.footmen.len:
    let footman {.cursor.} = world.footmen[footmanSlot]
    if footman.camp > 0 or footman.ward:
      continue
    dest.add footman.id
    dest.add int32(footman.team.ord)
    dest.add int32(footman.state != Dying and footman.hp > 0 and
      not footman.effects.active(BanishEffect, world.tick))
    dest.add sightBounds(footman.position)
  dest.add int32(world.buildings.len)
  for towerSlot in 0 ..< world.buildings.len:
    let tower {.cursor.} = world.buildings[towerSlot]
    dest.add tower.id
    dest.add int32(tower.team.ord)
    dest.add int32(tower.hp > 0)
    dest.add int32(tower.fountain)
    dest.add world.buildingSightRange(tower)
    dest.add sightBounds(tower.position)
  dest.add int32(world.forts.len)
  for fort in world.forts:
    dest.add fort.id
    dest.add int32(fort.team.ord)
    dest.add int32(fort.hp > 0)
    dest.add sightBounds(fort.center)

proc heroIndex*(world: World, id: int32): int
proc footmanIndex(world: World, id: int32): int

proc stormTrueSight*(world:World,team:Team,position:WorldPoint):bool =
  ## Stormcaller true sight reveals wards and concealed heroes.
  for sight in world.stormSights:
    if sight.team==team and world.tick<sight.ends and
        within(sight.position,position,referenceDistance(900)):return true

proc wardAlive*(world: World, ward: Ward): bool =
  if ward.expires <= world.tick: return false
  if ward.id == 0: return true
  let index = world.footmanIndex(ward.id)
  index >= 0 and world.footmen[index].hp > 0 and world.footmen[index].state != Dying

proc detects*(world: World, team: Team, point: WorldPoint): bool =
  if world.stormTrueSight(team, point): return true
  for building in world.buildings:
    if building.kind == TowerBuilding and building.team == team and building.hp > 0 and
        within(point, building.position, referenceDistance(900)): return true
  for fort in world.forts:
    if fort.team == team and fort.hp > 0 and
        within(point, fort.center, referenceDistance(900)): return true
  for ward in world.wards:
    if ward.team == team and ward.detecting and world.wardAlive(ward) and
        within(point, ward.position, WardDetectionRange): return true

proc updateWards(world: World) =
  for i in countdown(world.wards.high, 0):
    let ward = world.wards[i]
    if not world.wardAlive(ward):
      let index = if ward.id != 0: world.footmanIndex(ward.id) else: -1
      if index >= 0:
        world.footmen[index].hp = 0 # Expiry is not a combat kill/reward.
        world.footmen[index].state = Dying
        world.footmen[index].deathTicks = FootmanDeathTicks + CorpseLingerTicks
      world.wards.delete(i)


iterator spellVision(world: World, team: Team): tuple[position:WorldPoint, range:int32] =
  for ward in world.wards:
    if ward.team == team and world.wardAlive(ward):
      yield (ward.position, referenceDistance(if ward.detecting: 70 else: 1600))
  for spell in world.casts:
    let caster = world.heroIndex(spell.heroId)
    if caster < 0 or world.heroes[caster].team != team: continue
    if spell.ability == SiegeScarab and spell.released and world.tick < spell.ends:
      yield (spell.position,referenceDistance(360))
    elif spell.ability==VoidPortal and spell.released and
        world.tick < spell.effectStarted+ticks(5):
      yield (spell.position,referenceDistance(800))
    elif spell.ability == ClockworkCharge and not spell.released and not spell.resolved and
        world.tick < spell.started + ticks(4):
      let hero = world.heroes[caster]
      if hero.hp <= 0 or hero.state == Dying or hero.castSerial != spell.serial or
          hero.controls[StunControl].ends > world.tick or
          hero.controls[SilenceControl].ends > world.tick: continue
      let target = world.heroIndex(spell.targetId)
      if target >= 0 and world.heroes[target].hp > 0:
        yield (world.heroes[target].position,world.heroSightRange(world.heroes[target]))
      else:
        let creep = world.footmanIndex(spell.targetId)
        if creep >= 0 and world.footmen[creep].hp > 0:
          yield (world.footmen[creep].position,FootmanSightRadius)

proc rebuildVision*(world: World) {.measure.} =
  ## Rebuilds both teams' limited, terrain-occluded visibility maps.
  world.fillVisionKeys(visionSkipNow)
  var stormActive=false
  for sight in world.stormSights:
    if world.tick<sight.ends:
      stormActive=true
      visionSkipNow.add sight.team.ord.int32
      visionSkipNow.add sight.position.x
      visionSkipNow.add sight.position.z
  visionSkipNow.add -2'i32
  visionSkipNow.add stormActive.int32
  for team in Team:
    for source in world.spellVision(team):
      visionSkipNow.add team.ord.int32
      visionSkipNow.add source.position.x
      visionSkipNow.add source.position.z
      visionSkipNow.add source.range
  if world.visionCache[0] != nil and world.visionCache[1] != nil and
    sameVisionKeys(visionSkipNow, world.visionSkipKeys):
      return
  # Flying sight bypasses terrain. Reset the derived cache only when a rebuild
  # is needed while a reveal is active or has just expired, so stale overlay
  # cells cannot survive the expiry transition.
  if stormActive or world.stormVisionActive:
    world.visionCache=default(array[2,ref VisionCache])
  world.stormVisionActive=stormActive
  visionBlockers.setLen(sightTerrain.blockerHeights.len)
  if visionBlockers.len > 0:
    copyMem(visionBlockers[0].addr, sightTerrain.blockerHeights[0].addr,
      visionBlockers.len * sizeof(int16))
  for towerSlot in 0 ..< world.buildings.len:
    let tower {.cursor.} = world.buildings[towerSlot]
    if tower.hp > 0:
      addVisionBlocker(tower.position, 28)
  for fort in world.forts:
    if fort.hp > 0:
      addVisionBlocker(fort.center, 32)
  for team in Team:
    if world.visionCache[team.ord] == nil:
      world.visionCache[team.ord] = new(VisionCache)
      world.visionCache[team.ord][] = initVisionCache([
        VisionProfile(radius: FootmanSightRadius div WorldScale, eyeHeight: 12),
        VisionProfile(radius: HeroSightRadius div WorldScale, eyeHeight: 14)
      ])
    visionSources.setLen(0)
    for i in 0 ..< world.heroes.len:
      let hero = world.heroes[i]
      if hero.team == team and hero.state != Dying and hero.hp > 0 and
          not hero.effects.active(BanishEffect, world.tick):
        if hero.class.heroSpec.reference.enabled:
          let range = world.heroSightRange(hero)
          for tile in sightTiles(hero.position):
            visionSources.add VisionSource(x: tile.x, z: tile.z,
              radius: (range + WorldScale - 1) div WorldScale + 1,
              eyeHeight: 14, units: WorldScale, range: range,
              offsetX: hero.position.x -
                (tile.x - mapTiles().int32 div 2) * WorldScale - WorldScale div 2,
              offsetZ: hero.position.z -
                (tile.z - mapTiles().int32 div 2) * WorldScale - WorldScale div 2)
        else:
          addVisionSource(hero.position, HeroSightRadius div WorldScale, 14)
    for source in world.spellVision(team):
      for tile in sightTiles(source.position):
        visionSources.add VisionSource(x:tile.x,z:tile.z,
          radius:(source.range + WorldScale - 1) div WorldScale + 1,
          eyeHeight:14,units:WorldScale,range:source.range,
          offsetX:source.position.x - (tile.x - mapTiles().int32 div 2) * WorldScale - WorldScale div 2,
          offsetZ:source.position.z - (tile.z - mapTiles().int32 div 2) * WorldScale - WorldScale div 2)
    for footmanSlot in 0 ..< world.footmen.len:
      let footman {.cursor.} = world.footmen[footmanSlot]
      if footman.camp == 0 and not footman.ward and footman.team == team and
        footman.state != Dying and footman.hp > 0 and
        not footman.effects.active(BanishEffect, world.tick):
        addVisionSource(footman.position, FootmanSightRadius div WorldScale, 12)
    for towerSlot in 0 ..< world.buildings.len:
      let tower {.cursor.} = world.buildings[towerSlot]
      if tower.team == team and tower.hp > 0:
        addExactVisionSource(tower.position, world.buildingSightRange(tower), 24)
    for fort in world.forts:
      if fort.team == team and fort.hp > 0:
        addExactVisionSource(fort.center, FortSightRange, 28)
    revealVisionCached(
      world.visionCache[team.ord][],
      world.teamVisible[team.ord],
      mapTiles().int32,
      mapTiles().int32,
      sightTerrain.terrainHeights,
      visionBlockers,
      visionSources
    )
    for i in world.visionCache[team.ord].changedCells:
      if world.teamVisible[team.ord][i] != 0:
        world.teamExplored[team.ord][i] = 255
  for sight in world.stormSights:
    if world.tick>=sight.ends:continue
    let radius=referenceDistance(1000)
    let reach=(radius+WorldScale-1) div WorldScale+1
    let cx=floorWorldTile(sight.position.x)+mapTiles() div 2
    let cz=floorWorldTile(sight.position.z)+mapTiles() div 2
    for z in max(0,cz-reach) .. min(mapTiles()-1,cz+reach):
      for x in max(0,cx-reach) .. min(mapTiles()-1,cx+reach):
        let dx=max(0'i64,abs(int64((x-mapTiles() div 2)*WorldScale+WorldScale div 2)-sight.position.x)-WorldScale div 2)
        let dz=max(0'i64,abs(int64((z-mapTiles() div 2)*WorldScale+WorldScale div 2)-sight.position.z)-WorldScale div 2)
        if dx*dx+dz*dz<=int64(radius)*radius:
          let cell=z*mapTiles()+x
          world.teamVisible[sight.team.ord][cell]=255
          world.teamExplored[sight.team.ord][cell]=255
  copyVisionKeys(world.visionSkipKeys, visionSkipNow)

proc visible*(world: World, team: Team, position: WorldPoint): bool =
  ## Returns whether a position is currently visible to one team.
  ## Same cells as sightTiles, unrolled because this runs per unit pair.
  let tiles = mapTiles()
  if world.teamVisible[team.ord].len != tiles * tiles:
    return false
  let
    x = floorWorldTile(position.x) + tiles div 2
    z = floorWorldTile(position.z) + tiles div 2
    firstX = max(0, x - int(position.x mod WorldScale == 0))
    firstZ = max(0, z - int(position.z mod WorldScale == 0))
    lastX = min(tiles - 1, x)
    lastZ = min(tiles - 1, z)
  for tileZ in firstZ .. lastZ:
    let row = tileZ * tiles
    for tileX in firstX .. lastX:
      if world.teamVisible[team.ord][row + tileX] != 0:
        return true

proc enemyFort(team: Team): int =
  ## Returns the opposing fort index for a team.
  if team == RedTeam: 1 else: 0

proc footmanIndex(world: World, id: int32): int =
  ## Returns the footman slot for one id, or -1.
  if id == 0:
    return -1
  for i in 0 ..< world.footmen.len:
    let footman {.cursor.} = world.footmen[i]
    if footman.id == id:
      return i
  -1

proc heroIndex*(world: World, id: int32): int =
  ## Returns the hero slot for one id, or -1.
  if id == 0:
    return -1
  for i in 0 ..< world.heroes.len:
    if world.heroes[i].id == id:
      return i
  -1

proc buildingIndex*(world: World, id: int32): int =
  ## Returns the tower slot for one id, or -1.
  if id == 0:
    return -1
  for i in 0 ..< world.buildings.len:
    let tower {.cursor.} = world.buildings[i]
    if tower.id == id:
      return i
  -1

proc recordHeroDamage(world: World, source, target: int32) =
  if world.heroIndex(target) < 0: return
  # NB1 scans at most 201 recent hero-damage events, including non-player hits.
  if world.heroDamageTrace.len == 201: world.heroDamageTrace.delete(0)
  world.heroDamageTrace.add HeroDamageTrace(tick: world.tick, source: source, target: target)

proc teamFinisher(world: World, source: int32, team: var Team): bool =
  let creep = world.footmanIndex(source)
  if creep >= 0 and world.footmen[creep].camp == 0 and
      world.footmen[creep].echoEnds == 0:
    team = world.footmen[creep].team
    return true
  let building = world.buildingIndex(source)
  if building >= 0:
    team = world.buildings[building].team
    return true

proc recentHeroDamagers(world: World, target: int32, team: Team): seq[int] =
  # Fixed seat order matches NW1/NX1's player loop; life and range do not filter.
  for i, hero in world.heroes:
    if hero.team != team: continue
    for j in countdown(world.heroDamageTrace.high, 0):
      let hit = world.heroDamageTrace[j]
      if (world.tick.int64 - hit.tick) * TickMilliseconds >= 15000: break
      if hit.source == hero.id and hit.target == target:
        result.add i
        break

proc consumeAssistTrace(world: World, target: int32, team: Team, killer: int) =
  # ND1/N91 consumes the newest matching assist record, not the entire history.
  for i in world.recentHeroDamagers(target, team):
    if i == killer: continue
    for j in countdown(world.heroDamageTrace.high, 0):
      if world.heroDamageTrace[j].source == world.heroes[i].id and
          world.heroDamageTrace[j].target == target:
        world.heroDamageTrace[j].source = 0
        break

proc creditedHero(world: World, source, target: int32): int =
  result = world.heroIndex(source)
  if result >= 0: return
  var team: Team
  if world.teamFinisher(source, team):
    let recent = world.recentHeroDamagers(target, team)
    if recent.len == 1: result = recent[0]

proc effectTicks*(world: World, id: int32, effect: UnitEffect): int32 =
  let h = world.heroIndex(id)
  if h >= 0: return max(0'i32, world.heroes[h].effects[effect].ends - world.tick)
  let c = world.footmanIndex(id)
  if c >= 0: return max(0'i32, world.footmen[c].effects[effect].ends - world.tick)

proc untargetable*(world: World, id: int32): bool =
  let h = world.heroIndex(id)
  if h >= 0: return world.heroes[h].effects.untargetable(world.tick)
  let c = world.footmanIndex(id)
  c >= 0 and world.footmen[c].effects.untargetable(world.tick)

when defined(replayEvents):
  proc eventEntity(world: World, id: int32): EventEntity =
    ## Retains entity identity even after removal from the world.
    result = EventEntity(id: id, team: -1, class: -1, player: -1)
    var position: WorldPoint
    let hero = world.heroIndex(id)
    if hero >= 0:
      let value = world.heroes[hero]
      result.kind = HeroObjectKind
      result.team = value.team.ord.int32
      result.class = value.class.ord.int32
      result.player = hero.int32
      position = value.position
    else:
      let creep = world.footmanIndex(id)
      let building = world.buildingIndex(id)
      if creep >= 0:
        let value {.cursor.} = world.footmen[creep]
        result.kind = if value.ward: WardObjectKind elif value.camp > 0: NeutralObjectKind else: FootmanObjectKind
        result.class = if value.camp > 0: value.campTier.int32 else: value.kind.ord.int32
        result.team = value.faction
        position = value.position
      elif building >= 0:
        let value {.cursor.} = world.buildings[building]
        result.kind =
          if value.fountain: FountainObjectKind
          elif value.kind == TowerBuilding: TowerObjectKind
          else: BarracksObjectKind
        result.team = value.team.ord.int32
        position = value.position
      else:
        for value in world.forts:
          if id != 0 and value.id == id:
            result.kind = FortObjectKind
            result.team = value.team.ord.int32
            position = value.center
    result.x = position.x
    result.y = position.y
    result.z = position.z

  proc emit(world: World, event: GameEvent) =
    ## Appends one value record to the current tick's reusable buffer.
    var value = event
    value.tick = world.eventTick
    world.events.add value

  proc deathEvent(world: World, id: int32): int32 =
    ## Finds the lethal event that precedes this tick's kill reward.
    for i in countdown(world.events.high, 0):
      if world.events[i].kind == Death and world.events[i].target.id == id:
        return i.int32
    -1

  proc damageEvent(
      world: World,
      source, target, requested, before, after: int32,
      cause: EventCause,
      detail: int32
  ) =
    ## Records effective damage, the lethal hit, and existing assist credit.
    if requested <= 0 or after == before:
      return
    let
      actor = world.eventEntity(source)
      victim = world.eventEntity(target)
      hit = world.events.len.int32
    world.emit GameEvent(
      kind: Damage, actor: actor, target: victim, cause: cause,
      detail: detail, requested: requested,
      amount: max(before, 0) - max(after, 0),
      before: before, after: after, related: -1
    )
    if before > 0 and after <= 0:
      let death = world.events.len.int32
      world.emit GameEvent(
        kind: Death, actor: actor, target: victim, cause: cause,
        detail: detail, related: hit
      )
      if victim.kind == HeroObjectKind and world.stats != nil:
        let count = world.stats.values.len
        for slot in 0 ..< count:
          let lastHit = world.stats.hits[victim.player.int * count + slot]
          if slot != world.creditedHero(source, target) and lastHit >= 0 and
            int64(world.tick - lastHit) * TickRateDenominator <=
              int64(TickRateNumerator) * 10 and
            world.stats.teams[slot] != victim.team:
              world.emit GameEvent(
                kind: Assist, actor: world.eventEntity(world.heroes[slot].id),
                target: victim, cause: KillReward, related: death, amount: 1
              )
      if victim.kind in [TowerObjectKind, BarracksObjectKind, FountainObjectKind, WardObjectKind]:
        world.emit GameEvent(
          kind: EntityRemoved, actor: actor, target: victim,
          cause: cause, related: death
        )

  proc valueEvent(
      world: World,
      kind: EventKind,
      source, target: int32,
      cause: EventCause,
      detail: int32,
      before, after, requested: int64,
      related = -1'i32
  ) =
    ## Records a resource mutation without formatting or heap payloads.
    if before != after:
      world.emit GameEvent(
        kind: kind, actor: world.eventEntity(source),
        target: world.eventEntity(target), cause: cause, detail: detail,
        before: before, after: after, amount: after - before,
        requested: requested, related: related
      )

  proc lifecycleEvent(
      world: World,
      kind: EventKind,
      source, target: int32,
      cause: EventCause
  ) =
    ## Captures the identity of one initialized, spawned, or removed entity.
    world.emit GameEvent(
      kind: kind, actor: world.eventEntity(source),
      target: world.eventEntity(target), cause: cause, related: -1
    )

proc interruptPortal(world: World, hero: Hero)

proc gainCreepRewards(world: World, creep: Footman, source: int32)
  ## Awards nearby XP and the killing hero's bonus once per creep death.

proc rewardDeath(world: World, target, source: int32)
  ## Defers kill rewards until all damage for this tick has landed.

proc hitKey(world: World, id: int32): HitKey =
  ## Identifies an actor by role and team-relative geometry for equal hit ties.
  var
    position, spawn: WorldPoint
    team: Team
  let hero = world.heroIndex(id)
  if hero >= 0:
    let actor = world.heroes[hero]
    result.kind = HeroObjectKind
    result.class = actor.class.ord.int32
    position = actor.position
    spawn = actor.spawnPosition
    team = actor.team
  else:
    let creep = world.footmanIndex(id)
    if creep >= 0:
      let actor {.cursor.} = world.footmen[creep]
      result.kind = if actor.ward: WardObjectKind elif actor.camp > 0: NeutralObjectKind else: FootmanObjectKind
      result.class = if actor.camp > 0: actor.campTier.int32 else: actor.kind.ord.int32
      position = actor.position
      spawn = position
      team = actor.team
    else:
      let building = world.buildingIndex(id)
      if building >= 0:
        let actor {.cursor.} = world.buildings[building]
        result.kind = if actor.fountain: FountainObjectKind else: TowerObjectKind
        result.class = actor.kind.ord.int32 * 3 + actor.tier.ord.int32
        position = actor.position
        spawn = position
        team = actor.team
      else:
        for actor in world.forts:
          if actor.id == id:
            result.kind = FortObjectKind
            position = actor.center
            spawn = position
            team = actor.team
            break
  let direction = if team == RedTeam: 1'i32 else: -1'i32
  result.x = direction * position.x
  result.y = position.y
  result.z = direction * position.z
  result.spawnX = direction * spawn.x
  result.spawnY = spawn.y
  result.spawnZ = direction * spawn.z

proc applyKnightCleave*(world:World,hero:Hero,damage,targetId:int32,
    targetPosition:WorldPoint)

proc hitTarget(
    world: World, kind: HitKind, target, damage, source: int32,
    cause = BasicAttack, detail = 0'i32, fraction = 0'i32, rimeRank = 0'i32, vitalStun = 0'i32,
    cannotMiss = false, evasionChecked = false, causticRank = 0'i32,
    weaponOverride = false, attackWeapon = HeroWeapon
)
  ## Collects a hit during the tick or resolves an isolated command directly.

proc applyVenomPoison*(world:World,kind:Ability,source,target,rank:int32)
proc venomRetaliate(world:World,victim,source:int32)

proc abilityToggled*(hero: Hero, slot: HeroAbilitySlot): bool =
  if hero.class==VenomArcher and slot==PrimaryAbility and hero.abilityLevels[slot]>0:
    return hero.ranger.arrowsAuto
  if hero.class != Ranger or hero.abilityLevels[slot] <= 0: return false
  if slot == PrimaryAbility: hero.ranger.arrowsAuto
  elif slot == PassiveAbility: not hero.ranger.creepsDisabled
  else: false

proc trainedAttributes*(hero:Hero):int32 =
  hero.attributeLevel*2

type EquipmentBonus = object
  maxHp, maxMana, damage, movePerTick, healthRegen, manaRegenPercent: int32
  strength, agility, intellect, attackSpeed, armor: int32

proc heroItemBonus(hero: Hero): EquipmentBonus =
  ## Each equipment slot contributes once. Only the fastest boots apply.
  for item in hero.inventory:
    if item == NoItem: continue
    let spec = ItemSpecs[item]
    result.maxHp += spec.maxHp
    result.maxMana += spec.maxMana
    result.damage += spec.damage
    result.movePerTick = max(result.movePerTick, spec.movePerTick)
    result.healthRegen += spec.healthRegen
    result.manaRegenPercent += spec.manaRegenPercent
    result.attackSpeed += spec.attackSpeed
    result.armor += spec.armor
    result.strength += spec.strength
    result.agility += spec.agility
    result.intellect += spec.intellect
    if item == PrismStriders:
      case hero.prismAttribute
      of StrengthAttribute: result.strength += PrismBonus
      of IntellectAttribute: result.intellect += PrismBonus
      of AgilityAttribute: result.agility += PrismBonus

proc rangerAgility*(hero: Hero): int32 =
  hero.class.heroAgility(hero.level) +
    (hero.ranger.bonusAgility + hero.heroItemBonus.agility + hero.trainedAttributes) * 100

proc clearVenomTarget(world:World,id:int32,keepPosthumous=false) =
  var write=0
  for poison in world.venomPoisons:
    if poison.target!=id or (keepPosthumous and poison.kind==BarbedScales and poison.awaitsRevival):
      world.venomPoisons[write]=poison
      inc write
  world.venomPoisons.setLen(write)

proc clearRangerLifeState(hero: Hero) =
  ## Toggles, the permanent proximity helper and timer phases survive death.
  hero.ranger.manualArrowTarget = 0
  hero.ranger.slowTicks = 0
  hero.ranger.splinterTicks = 0
  hero.ranger.auraDamage = 0
  hero.ranger.auraOutput = 0

proc rebuildRangerAuraRecipients*(world: World) =
  for hero in world.heroes: hero.ranger.auraDamage = 0
  for creep in world.footmen.mitems: creep.ranger.auraDamage = 0
  for source in world.heroes:
    if source.class != Ranger or source.hp <= 0 or source.state == Dying or
        source.abilityLevels[PassiveAbility] <= 0: continue
    let damage = source.ranger.auraOutput
    for hero in world.heroes:
      if hero.team == source.team and hero.hp > 0 and hero.state != Dying and
          hero.class.heroSpec.attackStyle != MeleeAttack:
        hero.ranger.auraDamage = max(hero.ranger.auraDamage,damage)
    if not source.ranger.creepsDisabled:
      for creep in world.footmen.mitems:
        if creep.faction == source.team.ord.int32 and creep.hp > 0 and
            creep.state != Dying and creep.kind == RangedCreep and
            within(source.position,creep.position,referenceDistance(900)):
          creep.ranger.auraDamage = max(creep.ranger.auraDamage,damage)

proc refreshRangerAuraValue(hero: Hero) =
  # JI5 recalculates on its timer and on the caster's spell-effect events.
  if hero.class != Ranger: return
  let rank = hero.abilityLevels[PassiveAbility]
  if rank <= 0:
    hero.ranger.auraOutput = 0
    return
  hero.ranger.auraInitialized = true
  let agility = hero.rangerAgility div 100
  let percent = DragonSight.abilitySpec(rank).bonusPercent
  hero.ranger.auraOutput = if hero.hp > 0 and hero.state != Dying:
    clamp((agility * percent + 100) div 200,1'i32,46'i32) * 2 else: 0'i32

proc refreshRangerSpellEffect(world: World, hero: Hero) =
  # J25 subscribes JI5 to this caster's spell effects, including supported items.
  if hero.class != Ranger: return
  hero.refreshRangerAuraValue()
  world.rebuildRangerAuraRecipients()

proc updateRangerMechanics*(world: World) =
  ## Scripted 0.1s checks precede planning; receiver state is then published once.
  for hero in world.heroes:
    if hero.class != Ranger: continue
    let alive = hero.hp > 0 and hero.state != Dying
    let ultimate = hero.abilityLevels[UltimateAbility]
    if ultimate > 0:
      if world.tick >= hero.ranger.markClockStarts:
        hero.ranger.markMilliseconds += TickMilliseconds
      if hero.ranger.markMilliseconds >= 100:
        hero.ranger.markMilliseconds -= 100
        # YQ5 samples the neighborhood even while its caster is dead.
        var clear = true
        for other in world.heroes:
          if other.team != hero.team and other.hp > 0 and other.state != Dying and
              within(hero.position,other.position,referenceDistance(400)):
            clear = false
        hero.ranger.bonusAgility = if clear: StormEagle.abilitySpec(ultimate).agilityBonus else: 0'i32
    else: hero.ranger.bonusAgility = 0
    let aura = hero.abilityLevels[PassiveAbility]
    if aura > 0:
      if not hero.ranger.auraInitialized:
        hero.ranger.auraInitialized = true
        hero.ranger.auraOutput = if alive: 2'i32 else: 0'i32
      if world.tick >= hero.ranger.auraClockStarts:
        hero.ranger.auraMilliseconds += TickMilliseconds
      if hero.ranger.auraMilliseconds >= 100:
        hero.ranger.auraMilliseconds -= 100
        hero.refreshRangerAuraValue()
    else: hero.ranger.auraOutput = 0
    if not alive:
      hero.ranger.auraOutput = 0
  world.rebuildRangerAuraRecipients()

proc spellBlocked*(world: World, id: int32, ability: Ability): bool

proc applyRimeSlow(world: World, targetId, rank: int32) =
  if rank <= 0 or world.spellBlocked(targetId,VerdantArrow): return
  let hero = world.heroIndex(targetId)
  let creep = world.footmanIndex(targetId)
  if hero >= 0 and world.heroes[hero].hp > 0 and world.heroes[hero].state != Dying:
    world.heroes[hero].ranger.slowRank = rank
    world.heroes[hero].ranger.slowTicks = millisecondsToTicks(1500)
  elif creep >= 0 and world.footmen[creep].hp > 0 and world.footmen[creep].state != Dying and
      not world.spellExcluded(world.footmen[creep]):
    world.footmen[creep].ranger.slowRank = rank
    world.footmen[creep].ranger.slowTicks = ticks(7)

proc rangerMovePenalty(status: RangerStatus): int32 =
  result = if status.slowTicks > 0:
    VerdantArrow.abilitySpec(status.slowRank).slowPercent else: 0
  if status.splinterTicks > 0:
    result += SiegeScarab.abilitySpec(status.splinterRank).slowPercent

proc heroAttackRange*(hero: Hero): int32 =
  result = hero.class.heroAttackRange
  if hero.class==VenomArcher and hero.ranger.manualArrowTarget!=0:
    result=referenceDistance(600)
  if hero.class == Crossbowman:
    result = referenceDistance(550 + FinalMeasure.abilitySpec(hero.abilityLevels[PassiveAbility]).rangeBonusUnits)

proc rollVitalBolt*(world: World, hero: Hero): bool =
  ## Source AHbh chance is 40%. Linear PRD is deterministic in replays.
  ## The original engine's exact coefficient/initialization remains unverified.
  if hero.class != Crossbowman or hero.abilityLevels[SecondaryAbility] <= 0:
    return false
  inc hero.vitalFailures
  result = world.rng.below(1000000) < min(1000000'i32, 201547 * hero.vitalFailures)
  if result: hero.vitalFailures = 0

proc unitMaxMana*(world: World, id: int32): int32 =
  ## Resource capacity is independent of unit category or navigation-side team.
  let h = world.heroIndex(id)
  if h >= 0: return world.heroes[h].maxMana
  let c = world.footmanIndex(id)
  if c >= 0 and not world.footmen[c].ward:
    return world.footmen[c].creatureSpell.spellSpec.mana

proc unitMana*(world: World, id: int32): int32 =
  let h = world.heroIndex(id)
  if h >= 0: return world.heroes[h].mana
  let c = world.footmanIndex(id)
  if c >= 0: return world.footmen[c].neutralCast.mana

proc spellImmune*(world: World, id: int32): bool =
  let hero=world.heroIndex(id)
  if hero >= 0: return world.heroes[hero].grove.repelTicks > 0 or
    world.heroes[hero].effects.active(SpellImmunityEffect, world.tick)
  let creep=world.footmanIndex(id)
  creep >= 0 and (world.footmen[creep].neutral.nativeSpellImmune or
    world.footmen[creep].grove.repelTicks > 0 or
    world.footmen[creep].effects.active(SpellImmunityEffect, world.tick))

proc immunityAllows*(ability: Ability): bool =
  ## Universal auras, physical cleave/bash and self buffs remain applicable.
  ability in {VirulentSting,IronChallenge,ReprisalWhirl,SeveringVerdict,NatureTalisman,GolemSeed,LionGuard,LodestoneSurge,
    DarkEclipse,BlazingBlade,InfernoAegis,DreadTotem,VoidPortal}

proc selfCastThroughImmunity(ability:Ability):bool =
  ## Carrier eligibility is separate from enemy damage/control immunity.
  ability in {TempestReckoning,Shatterstorm,MoltenFist,WingedBoot,VolcanicEruption}

proc spellBlocked*(world: World, id: int32, ability: Ability): bool =
  let creep = world.footmanIndex(id)
  if creep >= 0 and world.footmen[creep].ward: return true
  world.spellImmune(id) and not ability.immunityAllows

proc groveSlow(status:GroveStatus):int32 =
  if status.auraTicks > 0: NatureTalisman.abilitySpec(status.auraRank).slowPercent
  else: 0

proc updateGroveAura*(world:World) =
  ## Deterministic adapter for native aura polling/lingering; phase is tick-derived.
  if world.tick > 1 and world.tick * TickMilliseconds div 2000 ==
      (world.tick - 1) * TickMilliseconds div 2000: return
  template receive(unit:untyped,faction:int32) =
    if unit.hp > 0 and unit.state != Dying:
      var rank=0'i32
      for provider in world.heroes:
        if provider.class==DruidWarden and provider.hp > 0 and provider.state != Dying and
            provider.team.ord.int32 != faction and
            within(provider.position,unit.position,referenceDistance(315)):
          rank=max(rank,provider.abilityLevels[PassiveAbility])
      if rank > 0:
        unit.grove.auraRank=rank
        unit.grove.auraTicks=ticks(4)
  for hero in world.heroes: receive(hero,hero.team.ord.int32)
  for creep in world.footmen.mitems:
    if not world.spellExcluded(creep): receive(creep,creep.faction)

proc heroChannelTicks*(world:World,hero:Hero):int32 =
  result=max(0'i32,hero.portalEnds-world.tick)
  if hero.winter.channelEnds==hero.castPoseUntil:
    result=max(result,hero.winter.channelEnds-world.tick)
  if hero.hexState.drainEnds==hero.castPoseUntil:
    result=max(result,hero.hexState.drainEnds-world.tick)

proc heroCastTicks*(world: World, hero: Hero): int32 =
  ## The due release is processed after bot decisions and unit planning.
  ## Keep that boundary tick busy until release or cancellation is resolved.
  result = max(0'i32,hero.castPoseUntil - world.tick)
  if result > 0 or hero.castPoseUntil <= 0: return
  for spell in world.casts:
    if spell.heroId == hero.id and spell.serial == hero.castSerial and
        not spell.released and not spell.resolved and
        spell.ability.abilitySpec.targetKind != LegacySpellTarget:
      return 1

proc healHero(world: World, target: Hero, amount, source: int32,
    cause: EventCause, detail: int32)
proc burstShell*(world: World, targetId: int32)

proc dispelDuskDebuffs[T: Hero | Footman](target: var T) =
  target.neutralClapTicks = 0
  target.bossSlamTicks = 0
  ## The map removes negative engine buffs and its custom disable abilities.
  target.hexState.ticks=0
  target.hexState.ends=0
  target.winter.novaTicks=0
  target.winter.fieldTicks=0
  target.winter.bindTicks=0
  inc target.venom.dispelSerial
  target.controls = default(typeof(target.controls))
  for effect in UnitEffect:
    if not target.effects[effect].positive and target.effects[effect].removal != Unremovable:
      target.effects[effect] = EffectTimer()
  target.frost.slowTicks = 0
  target.dusk.winterMarkTicks = 0
  target.ranger.slowTicks = 0
  target.ranger.splinterTicks = 0
  target.veil.slowTicks = 0
  target.night.slowTicks=0
  target.ember.shockTicks=0

proc applyEffect*(world: World, target: int32, effect: UnitEffect, duration: int32,
    source = 0'i32, ability = -1'i32, removal = BasicRemovable,
    positive = false, protectedTicks = 0'i32, bypassImmunity = false,
    fadeTicks = 0'i32): bool =
  if duration <= 0 or world.untargetable(target): return false
  if not positive and not bypassImmunity and world.spellImmune(target): return false
  template receive(unit: untyped) =
    if unit.hp <= 0 or unit.state == Dying: return false
    if world.tick + duration <= unit.effects[effect].ends: return false
    let before = unit.effects[effect].ends
    unit.effects[effect] = EffectTimer(started: world.tick, ends: world.tick + duration,
      source: source, ability: ability, removal: removal, positive: positive,
      protectedUntil: world.tick + clamp(protectedTicks, 0'i32, duration),
      fadesAt: world.tick + clamp(fadeTicks, 0'i32, duration))
    if unit.effects.disarmed(world.tick): unit.swingTicks = -1
    when defined(replayEvents):
      world.emit GameEvent(kind: EffectApplied, actor: world.eventEntity(source),
        target: world.eventEntity(target), cause: AbilityEffect, detail: effect.ord.int32,
        requested: duration, amount: duration, before: before,
        after: world.tick + duration, related: -1)
    return true
  let h = world.heroIndex(target)
  if h >= 0:
    let hero = world.heroes[h]
    if hero.hp <= 0 or hero.state == Dying or
        world.tick + duration <= hero.effects[effect].ends: return false
    if effect in {SleepEffect, CycloneEffect, BanishEffect}:
      hero.castSerial = hero.castSerial +% 1
      hero.castPoseUntil = 0
      hero.hasQueuedCast = false
      world.interruptPortal(hero)
    receive(hero)
  let c = world.footmanIndex(target)
  if c >= 0 and not world.spellExcluded(world.footmen[c]): receive(world.footmen[c])

proc dispelEffects*(world: World, target: int32, strength: DispelStrength,
    positive = true, negative = true): int =
  template clear(unit: untyped) =
    result = unit.effects.dispel(world.tick, strength, positive, negative)
    if negative:
      # Ordinary roots/silences are removable; a stun needs a strong dispel.
      for control in [RootControl, SilenceControl, StunControl]:
        if control == StunControl and strength != StrongDispel: continue
        if unit.controls[control].ends > world.tick:
          unit.controls[control] = ControlTimer()
          inc result
      if strength == StrongDispel:
        if unit.hexState.ticks > 0: inc result
        unit.hexState.ticks = 0; unit.hexState.ends = 0
      for remaining in [unit.neutralClapTicks, unit.bossSlamTicks, unit.winter.novaTicks, unit.winter.fieldTicks, unit.winter.bindTicks,
          unit.frost.slowTicks, unit.dusk.winterMarkTicks, unit.ranger.slowTicks,
          unit.ranger.splinterTicks, unit.veil.slowTicks, unit.night.slowTicks, unit.ember.shockTicks]:
        if remaining > 0: inc result
      # Use the existing source-traced negative-buff removal list, preserving
      # strong-only controls on a basic dispel and unremovable custom effects.
      let controls = unit.controls
      let hexState = unit.hexState
      let effects = unit.effects
      unit.dispelDuskDebuffs()
      unit.controls = controls
      unit.hexState = hexState
      unit.effects = effects
    if positive:
      for remaining in [unit.frost.armorTicks, unit.knight.rallyTicks,
          unit.dusk.winterBoonTicks, unit.grove.guardTicks]:
        if remaining > 0: inc result
      if unit.dusk.shellCaster != 0: inc result
      if unit.dusk.shellCaster != 0: world.burstShell(unit.id)
      unit.frost.armorTicks = 0
      unit.knight.rallyTicks = 0
      unit.dusk.winterBoonTicks = 0
      unit.grove.guardTicks = 0
      unit.grove.regeneration = 0
  let h = world.heroIndex(target)
  if h >= 0:
    var hero = world.heroes[h]
    clear(hero)
    if positive: hero.cinder = CinderStatus()
  else:
    let c = world.footmanIndex(target)
    if c >= 0: clear(world.footmen[c])
  when defined(replayEvents):
    if result > 0:
      world.emit GameEvent(kind: EffectsDispelled, actor: world.eventEntity(target),
        target: world.eventEntity(target), cause: AbilityEffect,
        detail: strength.ord.int32, amount: result, related: -1)

proc activateReclaim*(world: World, hero: Hero, automatic = true): bool =
  if hero.class != DeathKnight or hero.abilityLevels[UltimateAbility] <= 0 or
      hero.hp <= 0 or hero.state == Dying or hero.dusk.reclaimTicks > 0:
    return false
  let spec = DarkEclipse.abilitySpec(hero.abilityLevels[UltimateAbility])
  if automatic:
    if hero.cooldowns[UltimateAbility] > 0: return false
    hero.charges[UltimateAbility] = 0
    hero.cooldowns[UltimateAbility] = spec.cooldownTicks
    hero.recharges[UltimateAbility] = spec.rechargeTicks
    hero.effects[InvisibilityEffect] = EffectTimer()
    hero.river.buffTicks[Concealment] = 0
    hero.castSerial = hero.castSerial +% 1
    hero.castPoseUntil = 0
    hero.hasQueuedCast = false
    when defined(replayEvents):
      world.emit GameEvent(kind: SpellReleased, actor: world.eventEntity(hero.id),
        target: world.eventEntity(hero.id), cause: AbilityEffect,
        detail: DarkEclipse.ord.int32, slot: UltimateAbility.ord.int32, related: -1)
  var recipient = hero
  recipient.dispelDuskDebuffs()
  hero.dusk.reclaimTicks = spec.durationTicks
  hero.dusk.healingRemainder = 0
  true

const
  # Linear PRD coefficients derived from nominal chance by survival expectation.
  # Native historical Warcraft coefficient/initial-state parity is unverified.
  NightCritCoefficient = 32221'i32
  NightEvasionCoefficients = [55704'i32,84744'i32,118949'i32,201547'i32]

proc rollNightCrit*(world:World,hero:Hero):bool =
  if hero.class!=DemonHunter or hero.abilityLevels[UltimateAbility]<=0:return false
  inc hero.night.critFailures
  result=world.rng.below(1000000)<min(1000000'i32,NightCritCoefficient*hero.night.critFailures)
  if result:hero.night.critFailures=0

proc rollNightEvade*(world:World,hero:Hero):bool =
  let rank=hero.abilityLevels[PassiveAbility]
  if hero.class!=DemonHunter or rank<=0 or hero.hexState.ticks>0:return false
  inc hero.night.evadeFailures
  let c=NightEvasionCoefficients[clamp(rank-1,0'i32,3'i32)]
  result=world.rng.below(1000000)<min(1000000'i32,c*hero.night.evadeFailures)
  if result:hero.night.evadeFailures=0

proc nightAttackSpeed(hero:Hero):int32 =
  if hero.night.blinkTicks>0:10000 else:0

proc clearVeilBuffs(status:var VeilStatus) =
  # A0NW/A0NU are permanent AIde abilities, not removable buff effects.
  status=VeilStatus(loomPositive:status.loomPositive,loomNegative:status.loomNegative,
    loomArmor:status.loomPositive+status.loomNegative)

proc clearLoomArmor(status:var VeilStatus) =
  status.loomPositive=0
  status.loomNegative=0
  status.loomArmor=0

proc clearNightLife(hero:Hero) =
  hero.night.slowTicks=0
  hero.night.blinkTicks=0
  hero.night.blinkTarget=0
  hero.night.attackStarts=0
  # The learned Blur timer and its state survive death in the source script.

proc clearGrudgesFor(world:World,unitId:int32) =
  # N23 ends every curse when its victim dies or kills another unit.
  var kept=0
  for timer in world.grudges:
    if timer.target==unitId:
      let h=world.heroIndex(unitId)
      let c=world.footmanIndex(unitId)
      if h>=0:world.heroes[h].guardian.hungerTicks=0
      elif c>=0:world.footmen[c].guardian.hungerTicks=0
    else:
      world.grudges[kept]=timer
      inc kept
  world.grudges.setLen(kept)

proc endUmbralStepOnDeath(world: World, deadId: int32) =
  # VY4 registers VX4 on both unit deaths; revival cannot undo that event.
  for hero in world.heroes:
    if hero.class==DemonHunter and
        (hero.id==deadId or hero.night.blinkTarget==deadId):
      hero.night.blinkTicks=0

proc updateNightMechanics*(world:World) =
  for hero in world.heroes:
    if hero.class!=DemonHunter:continue
    if hero.night.blinkTicks>0:
      let target=world.heroIndex(hero.night.blinkTarget)
      let creep=world.footmanIndex(hero.night.blinkTarget)
      if (target>=0 and world.heroes[target].hp<=0) or
          (creep>=0 and world.footmen[creep].hp<=0) or (target<0 and creep<0):
        hero.night.blinkTicks=0
    if hero.abilityLevels[PassiveAbility]<=0:continue
    if world.tick >= hero.night.blurClockStarts:
      hero.night.blurMilliseconds+=TickMilliseconds
    while hero.night.blurMilliseconds>=100:
      hero.night.blurMilliseconds-=100
      inc hero.night.blurSteps
      if hero.hp<=0 or hero.state==Dying:continue
      var near=false
      for enemy in world.heroes:
        if enemy.team!=hero.team and enemy.hp>0 and enemy.state!=Dying and
            within(hero.position,enemy.position,referenceDistance(1625)):
          near=true
          break
      if near:
        if not hero.night.blurNear and hero.night.blurSteps>15:
          hero.night.blurNear=true
          hero.night.blurSteps=0
        if hero.night.blurNear:hero.night.blurSteps=0
      else:
        if hero.night.blurNear and hero.night.blurSteps>15:
          hero.night.blurNear=false
          hero.night.blurSteps=0
        if not hero.night.blurNear:hero.night.blurSteps=0
      hero.night.blurReady=true

proc hiddenOnMinimap*(hero:Hero):bool =
  hero.class==DemonHunter and hero.abilityLevels[PassiveAbility]>0 and
    hero.night.blurReady and not hero.night.blurNear

proc refreshFurnaceDamage(hero:Hero) =
  let percent=VolcanicEruption.abilitySpec(hero.abilityLevels[UltimateAbility]).bonusPercent
  let life=max(0'i64,int64(hero.hp)*10000-hero.damageRemainder)
  # B61 writes only nine low binary damage bits (NN[0] through NN[8]).
  hero.ember.furnaceDamage=int32(life*percent div 1000000) and 511

proc refreshEmberSpellEffects(world:World) =
  # JG3 registers JE3 for global spell effects, not just the caster's spells.
  for hero in world.heroes:
    if hero.ember.furnaceTicks>0:hero.refreshFurnaceDamage()

proc updateEmberMechanics*(world:World) =
  var write=0
  for scar in world.scars:
    let h=world.heroIndex(scar.target)
    let c=world.footmanIndex(scar.target)
    if world.tick>=scar.ends or
        (h>=0 and world.heroes[h].hp<=0) or
        (c>=0 and world.footmen[c].hp<=0) or (h<0 and c<0):continue
    world.scars[write]=scar
    inc write
  world.scars.setLen(write)
  for hero in world.heroes:
    if hero.ember.furnaceTicks<=0:
      hero.ember.furnaceDamage=0
      continue
    hero.ember.furnaceMilliseconds+=TickMilliseconds
    while hero.ember.furnaceMilliseconds>=250:
      hero.ember.furnaceMilliseconds-=250
      hero.refreshFurnaceDamage()

proc scarDamage*(world:World,source,target:int32):int32 =
  ## Incinerate adapter: add one stack only to a landed unit attack.
  let caster=world.heroIndex(source)
  if caster<0:return
  let hero=world.heroes[caster]
  if hero.class!=Berserker or hero.abilityLevels[PassiveAbility]<=0:return
  let h=world.heroIndex(target)
  let c=world.footmanIndex(target)
  if (h>=0 and (world.heroes[h].team==hero.team or world.heroes[h].hp<=0)) or
      (c>=0 and (world.footmen[c].faction==hero.team.ord.int32 or
        world.footmen[c].hp<=0 or world.spellExcluded(world.footmen[c]))) or
      (h<0 and c<0):return
  let spec=RageCrucible.abilitySpec(hero.abilityLevels[PassiveAbility])
  var index= -1
  for i,scar in world.scars:
    if scar.source==source and scar.target==target:index=i;break
  if index<0:
    index=world.scars.len
    world.scars.add ScarStack(source:source,target:target)
  var scar=world.scars[index]
  if scar.ends<=world.tick:scar.stacks=0
  inc scar.stacks
  scar.ends=world.tick+spec.durationTicks
  world.scars[index]=scar
  int32(min(int64(int32.high),int64(scar.stacks)*spec.damage))

proc emberAttackSpeed(hero:Hero):int32 =
  if hero.ember.tempoTicks>0 or (hero.ember.tempoSwing and hero.swingTicks>=0):40000 else:0

proc defenseClass*(unit: Footman): Defense =
  if unit.combat.enabled: return unit.combat.defense
  if unit.echoEnds > 0: return HeroDefense
  if unit.siege: return Fortified
  if unit.camp > 0: return HeavyArmor
  Unarmored

proc defenseClass*(hero: Hero): Defense =
  if hero.combat.enabled: hero.combat.defense else: HeroDefense

proc weapon(world: World, source: int32): Weapon =
  let building = world.buildingIndex(source)
  if building >= 0: return (if world.buildings[building].fountain: ChaosWeapon else: SiegeWeapon)
  let i = world.footmanIndex(source)
  if i < 0:
    let hero = world.heroIndex(source)
    if hero >= 0 and world.heroes[hero].combat.enabled: return world.heroes[hero].combat.weapon
    return HeroWeapon
  if world.footmen[i].combat.enabled: return world.footmen[i].combat.weapon
  if world.footmen[i].boss: return ChaosWeapon
  if world.footmen[i].siege: return SiegeWeapon
  if world.footmen[i].kind == RangedCreep: PierceWeapon else: NormalWeapon

proc structureDamage*(world: World, amount, source, armor: int32,
    cause: EventCause): int32 =
  let percent = if cause == BasicAttack: AttackPercent[world.weapon(source)][Fortified]
                else: 100'i32
  int32(int64(amount) * percent div (100 + armor * 6))

proc applyDamage[T: Hero | Footman](
    world: World,
    target: var T,
    amount, source: int32,
    cause = BasicAttack,
    detail = 0'i32, fraction = 0'i32,
    weaponOverride = false, attackWeapon = HeroWeapon
) =
  ## Applies a unit hit and records its actual health change.
  when T is Footman:
    if target.ward and cause in {AbilityEffect, NeutralAbility}: return
  when T is Footman or defined(replayEvents):
    let before = target.hp
  if target.effects.untargetable(world.tick) or
      target.effects[SleepEffect].protectedUntil > world.tick: return
  let hitWeapon = if weaponOverride: attackWeapon else: world.weapon(source)
  var scaledDamage = int64(amount) * 10000 + fraction
  let physical = cause == BasicAttack or (cause == AbilityEffect and
    detail in 0'i32 .. Ability.high.ord.int32 and
    BaseAbilitySpecs[Ability(detail)].damageKind == PhysicalDamage)
  let magicalAttack = cause == BasicAttack and hitWeapon in {MagicWeapon, SpellsWeapon}
  if physical and (target.effects.active(PhysicalImmunityEffect, world.tick) or
      (target.effects.active(EtherealEffect, world.tick) and not magicalAttack)): return
  if cause == BasicAttack and magicalAttack and world.spellImmune(target.id): return
  if physical:
    var armor = 0'i32
    when T is Hero:
      let gear = target.heroItemBonus
      armor = target.class.heroArmorHundredths(target.level) +
        (target.ranger.bonusAgility + target.trainedAttributes + gear.agility) * 14 + gear.armor * 100
    when T is Footman:
      if target.boss: armor = target.bossArmorHundredths
      if target.camp == 0:
        armor = (if target.kind == MeleeCreep: 200'i32 else: 0'i32)
        if target.empowered: armor += 100
    if target.combat.enabled: armor = target.combat.armorHundredths
    if cause == BasicAttack:
      scaledDamage = scaledDamage * AttackPercent[hitWeapon][target.defenseClass] div 100
    if target.frost.armorTicks > 0:
      armor += (1 + 2 * target.frost.armorRank) * 100
      let attacker = world.heroIndex(source)
      let creep = world.footmanIndex(source)
      if attacker >= 0 and world.heroes[attacker].class.heroSpec.attackStyle == MeleeAttack:
        world.heroes[attacker].frost.slowTicks = ticks(2)
      elif creep >= 0 and world.footmen[creep].kind == MeleeCreep:
        world.footmen[creep].frost.slowTicks = ticks(3)
    if target.knight.rallyTicks > 0:
      armor += target.knight.rallyRank * 400
    when T is Footman: armor += target.neutralAura.armorHundredths
    armor += target.veil.loomArmor
    if target.guardian.callTicks>0:armor+=4000
    if target.grove.guardTicks > 0: armor += 100000
    scaledDamage = mitigateArmor(scaledDamage, armor)
  if cause == NeutralAbility or (cause == AbilityEffect and detail in 0'i32 .. Ability.high.ord.int32 and
      BaseAbilitySpecs[Ability(detail)].damageKind == MagicDamage and
      not (Ability(detail) == AfterlightSickle and source == target.id)):
    scaledDamage = scaledDamage * AttackPercent[SpellsWeapon][target.defenseClass] div 100
    if target.effects.active(EtherealEffect, world.tick): scaledDamage = scaledDamage * 140 div 100
    when T is Footman:
      # n00L carries A0PW (AIsr): DataB1 removes 75% of spell damage.
      if target.boss: scaledDamage = scaledDamage * 25 div 100
    when T is Hero:
      if target.class==VenomArcher and target.abilityLevels[PassiveAbility]>0:
        scaledDamage=scaledDamage*(100-BarbedScales.abilitySpec(target.abilityLevels[PassiveAbility]).bonusPercent) div 100
  when T is Hero:
    if target.class==VenomArcher and scaledDamage>0 and cause!=Execution:
      world.venomRetaliate(target.id,source)
  if cause == AbilityEffect and detail == SanguineChalice.ord.int32:
    # Native poison does not finish a victim; retain its tiny authored damage.
    scaledDamage = min(scaledDamage, max(0'i64,
      int64(target.hp - 2) * 10000 - target.damageRemainder))
  when T is Hero:
    if target.dusk.reclaimTicks > 0:
      # The active map trigger offsets the hit twice: damage becomes healing.
      let healing = scaledDamage + target.dusk.healingRemainder
      target.dusk.healingRemainder = int32(healing mod 10000)
      world.healHero(target, int32(healing div 10000), target.id,
        AbilityEffect, DarkEclipse.ord.int32)
      return
    if int64(target.hp) * 10000 - target.damageRemainder < 400 * 10000:
      # EVENT_UNIT_DAMAGED sees fractional pre-hit life; this hit still lands.
      discard world.activateReclaim(target)
  if target.dusk.shellCaster != 0 and target.dusk.reclaimTicks == 0:
    let absorbed = min(scaledDamage, target.dusk.shellRemaining)
    target.dusk.shellRemaining -= absorbed
    scaledDamage -= absorbed
    # Strict comparison in the map: exact exhaustion waits for the next hit.
    if scaledDamage > 0:
      world.burstShell(target.id)
  if target.veil.graveTicks > 0:
    scaledDamage=min(scaledDamage,max(0'i64,
      int64(target.hp-1)*10000-target.damageRemainder))
  if scaledDamage > 0 and target.effects.active(SleepEffect, world.tick):
    target.effects[SleepEffect] = EffectTimer()
  scaledDamage += target.damageRemainder
  let dealt = int32(scaledDamage div 10000)
  target.damageRemainder = int32(scaledDamage mod 10000)
  target.hp -= dealt
  if target.hp<=0:
    world.endUmbralStepOnDeath(target.id)
    world.clearGrudgesFor(target.id)
  if target.veil.graveTicks>0 and target.hp==1:target.damageRemainder=0
  when T is Hero:
    if amount > 0 or fraction > 0:
      target.river.drinkTicks = 0
      target.river.buffTicks[Renewal] = 0
      target.river.renewalPollMs = 0
      for kind in RecoveryKind:
        let item = target.recoveryItems[kind]
        if item != NoItem:
          target.recoveryItems[kind] = NoItem
          target.recoverySources[kind] = 0
          target.recoveryStarted[kind] = 0
          target.recoveryApplied[kind] = 0
          when defined(replayEvents):
            world.emit GameEvent(
              kind: RecoveryInterrupted, actor: world.eventEntity(source),
              target: world.eventEntity(target.id), cause: ItemEffect,
              detail: item.ord.int32, related: -1
            )
    if target.hp <= 0:
      world.interruptPortal(target)
  when defined(replayEvents):
    world.damageEvent(source, target.id, dealt, before, target.hp, cause, detail)
  when T is Footman:
    if before > 0 and target.hp <= 0:
      world.rewardDeath(target.id, source)

proc tickDuskStatus*[T: Hero | Footman](world: World, target: var T) =
  if target.dusk.winterMarkTicks > 0:
    target.dusk.winterPoisonMilliseconds += TickMilliseconds
    if target.dusk.winterPoisonMilliseconds >= 1000:
      target.dusk.winterPoisonMilliseconds -= 1000
      if target.hp > 0 and target.state != Dying:
        world.hitTarget(UnitHit, target.id, 0, target.dusk.winterMarkSource,
          AbilityEffect, SanguineChalice.ord.int32, 100)
    dec target.dusk.winterMarkTicks
  target.dusk.winterBoonTicks = max(0'i32, target.dusk.winterBoonTicks - 1)
  target.dusk.reclaimTicks = max(0'i32, target.dusk.reclaimTicks - 1)
  if target.dusk.shellTicks > 0:
    dec target.dusk.shellTicks
    if target.dusk.shellTicks == 0: world.burstShell(target.id)

proc healHero(
    world: World,
    target: Hero,
    amount, source: int32,
    cause: EventCause,
    detail: int32
) =
  ## Restores health up to the hero's maximum and records the effective heal.
  when defined(replayEvents):
    let before = target.hp
  let healed = int64(target.hp) + amount
  target.hp = int32(min(int64(target.maxHp), healed))
  # HP is the ceiling of real life: equality can still leave a deficit.
  if healed > target.maxHp: target.damageRemainder = 0
  when defined(replayEvents):
    world.valueEvent(Healing, source, target.id, cause, detail,
      before, target.hp, amount)

proc restoreMana(
    world: World,
    target: Hero,
    amount, source: int32,
    cause: EventCause,
    detail: int32
) =
  ## Restores mana up to the hero's maximum and records the resource change.
  when defined(replayEvents):
    let before = target.mana
  target.mana = max(target.mana,min(target.maxMana, target.mana + amount))
  if target.class==FrostWarden and target.mana>=target.maxMana:
    # TD2 writes directly into the mana pool; capped restoration cannot bank
    # our integer adapter's fractional self-regeneration credit for later.
    target.winter.selfRemainder=0
  when defined(replayEvents):
    world.valueEvent(ManaChanged, source, target.id, cause, detail,
      before, target.mana, amount)

proc finishAction(
    world: World,
    heroId: int32,
    action: uint8,
    slot, first, second: int32,
    error: ActionError,
    offset = FixedVec2Zero
): bool =
  ## Updates only the submitting hero's diagnostic and records failed commands.
  let index = world.heroIndex(heroId)
  if index >= 0:
    world.heroes[index].lastActionError = error
  when defined(replayEvents):
    if error != NoActionError:
      world.emit GameEvent(
        kind: ActionRejected, actor: world.eventEntity(heroId),
        target: world.eventEntity(0), cause: Command, related: -1,
        action: action, slot: slot, first: first, second: second, error: error,
        offsetX: int32(offset.x), offsetY: int32(offset.y)
      )
  error == NoActionError

proc buildingById*(world: World, id: int32): Building =
  ## Reads one tower by its script-visible object ID.
  let index = buildingIndex(world, id)
  if index >= 0:
    result = world.buildings[index]

proc laneCleared(world: World, team: Team): bool =
  ## Returns whether attackers have destroyed every tower in any one lane.
  for lane in 0 .. 2:
    var standing = false
    for towerSlot in 0 ..< world.buildings.len:
      let tower {.cursor.} = world.buildings[towerSlot]
      if tower.kind == TowerBuilding and not tower.guardsGod and
          tower.team == team and tower.lane == lane and tower.hp > 0:
        standing = true
        break
    if not standing:
      return true
  false

proc buildingExposed*(world: World, tower: Building): bool =
  ## Exposes lane structures in order and god guards after any lane falls.
  if tower.id == 0 or tower.hp <= 0:
    return false
  if tower.fountain: return true
  if tower.guardsGod:
    return world.laneCleared(tower.team)
  for otherSlot in 0 ..< world.buildings.len:
    let other {.cursor.} = world.buildings[otherSlot]
    if other.kind == TowerBuilding and not other.guardsGod and
        other.team == tower.team and
        other.lane == tower.lane and other.hp > 0 and
        (tower.kind == BarracksBuilding or other.tier.ord < tower.tier.ord):
      return false
  true

proc nextEnemyBuilding(
    world: World, team: Team, lane: int, position: WorldPoint
): Building =
  ## Finds lane towers, then barracks, then the nearest exposed god guard.
  let enemy = if team == RedTeam: BlueTeam else: RedTeam
  for tier in TowerTier:
    for towerSlot in 0 ..< world.buildings.len:
      let tower {.cursor.} = world.buildings[towerSlot]
      if tower.kind == TowerBuilding and not tower.guardsGod and
          tower.team == enemy and
          tower.lane == lane and tower.tier == tier and tower.hp > 0:
        return tower

  var nearest = int64.high
  for buildingSlot in 0 ..< world.buildings.len:
    let building {.cursor.} = world.buildings[buildingSlot]
    if building.kind == BarracksBuilding and building.team == enemy and
        building.lane == lane and building.hp > 0:
      let distance = distanceSquared(position, building.position)
      if distance < nearest or (distance == nearest and
        targetBefore(building.position, building.id,
          result.position, result.id, team)):
          nearest = distance
          result = building
  if result.id != 0:
    return
  for buildingSlot in 0 ..< world.buildings.len:
    let building {.cursor.} = world.buildings[buildingSlot]
    if building.guardsGod and building.team == enemy and
        world.buildingExposed(building):
      let distance = distanceSquared(position, building.position)
      if distance < nearest or (distance == nearest and
        targetBefore(building.position, building.id,
          result.position, result.id, team)):
          nearest = distance
          result = building

proc fortExposed*(world: World, team: Team): bool =
  ## Keeps a god invulnerable until both of its own guard towers are dead.
  for towerSlot in 0 ..< world.buildings.len:
    let tower {.cursor.} = world.buildings[towerSlot]
    if tower.guardsGod and tower.team == team and tower.hp > 0:
      return false
  true

proc backdoorProtected*(world: World, team: Team, point: WorldPoint): bool =
  for creep in world.footmen:
    if creep.team != team and creep.camp == 0 and not creep.ward and creep.hp > 0 and creep.echoEnds == 0 and
        within(creep.position, point, referenceDistance(900)):
      return false
  true

proc backdoorHit(world: World, team: Team, open: bool,
    permanent: var int32, amount, source, maxHp: int32): int32 =
  let hero = world.heroIndex(source)
  let creep = world.footmanIndex(source)
  let building = world.buildingIndex(source)
  let allied = (hero >= 0 and world.heroes[hero].team == team) or
    (creep >= 0 and world.footmen[creep].team == team) or
    (building >= 0 and world.buildings[building].team == team)
  if open or allied:
    # Damage during a push (and allied denies) is never restored by backdoor.
    permanent = int32(min(maxHp.int64, permanent.int64 + amount))
    return amount
  let illusion = creep >= 0 and world.footmen[creep].echoEnds > 0
  if illusion: amount div 4 else: int32(amount.int64 * 3 div 4)

proc updateBackdoor*(world: World) =
  let elapsed = world.battleTick.int64 * TickMilliseconds
  if elapsed <= 0: return
  if elapsed mod 5000 < TickMilliseconds:
    # The original uses authored rectangles: one region per second-tier tower
    # and shared base regions. Use generated-site proximity for this terrain.
    var baseOpen: array[Team, bool]
    for fort in world.forts:
      if not world.backdoorProtected(fort.team, fort.center):
        baseOpen[fort.team] = true
    for building in world.buildings:
      if (building.kind == BarracksBuilding or building.tier == GateTower) and
          not world.backdoorProtected(building.team, building.position):
        baseOpen[building.team] = true
    for fort in world.forts.mitems: fort.backdoorOpen = baseOpen[fort.team]
    for building in world.buildings.mitems:
      building.backdoorOpen = if building.kind == BarracksBuilding or
          building.tier == GateTower: baseOpen[building.team]
        else: not world.backdoorProtected(building.team, building.position)
  if elapsed mod 1000 < TickMilliseconds:
    template restore(hp, maxHp, permanent, open, id: untyped) =
      # L3O has a strict comparison, rather than clamping the final pulse.
      if hp > 0 and not open and hp.int64 + 90 < maxHp.int64 - permanent:
        let before = hp
        hp += 90
        when defined(replayEvents):
          world.valueEvent(Healing, id, id, Regeneration, 0, before, hp, 90)
    for fort in world.forts.mitems:
      restore(fort.hp, FortHp, fort.backdoorDamage, fort.backdoorOpen, fort.id)
    for building in world.buildings.mitems:
      if building.kind == BarracksBuilding or building.tier != OuterTower:
        restore(building.hp, building.maxHp, building.backdoorDamage,
          building.backdoorOpen, building.id)

proc applyFortify*(world: World, id: int32): bool =
  let i = world.heroIndex(id)
  if i < 0 or world.phase == Drafting or world.gameOver: return false
  let team = world.heroes[i].team
  if world.glyphReady[team] > world.tick:
    return world.finishAction(id, ActionFortify, 0, 0, 0, ActionCooldown)
  world.glyphReady[team] = world.tick + ticks(300)
  world.fortifiedUntil[team] = world.tick + ticks(5)
  world.finishAction(id, ActionFortify, 0, 0, 0, NoActionError)

proc damageFort(
    world: World, index: int, damage, source: int32,
    cause = BasicAttack, detail = 0'i32
) =
  ## Applies damage only after the god's two guards have been destroyed.
  if damage > 0 and world.fortExposed(world.forts[index].team):
    when defined(replayEvents):
      let before = world.forts[index].hp
    let team = world.forts[index].team
    if world.fortifiedUntil[team] > world.tick: return
    var damage = world.structureDamage(damage, source, 15, cause)
    damage = world.backdoorHit(team, world.forts[index].backdoorOpen,
      world.forts[index].backdoorDamage, damage, source, FortHp)
    world.forts[index].hp = max(0'i32, world.forts[index].hp - damage)
    when defined(replayEvents):
      world.damageEvent(source, world.forts[index].id, damage,
        before, world.forts[index].hp, cause, detail)

proc recordHeroKill(world: World, team: Team, victimTeam: Team) =
  ## Records one hero kill and the opposing hero's death.
  inc world.teamHeroKills[team.ord]
  inc world.teamHeroDeaths[victimTeam.ord]

proc refreshHeroStats*(
    hero: Hero,
    world: World = nil,
    cause = Initialization,
    detail = 0'i32
) =
  ## Rebuilds maximums and records live level or equipment adjustments.
  when defined(replayEvents):
    let
      beforeHp = hero.hp
      beforeMana = hero.mana
  let
    previousMaxHp = hero.maxHp
    previousMaxMana = hero.maxMana
    bonus = hero.heroItemBonus()
  hero.maxHp = heroMaxHp(hero.class, hero.level) + bonus.maxHp + (bonus.strength + hero.trainedAttributes) * 19
  hero.maxMana = heroMaxMana(hero.class, hero.level) + bonus.maxMana + (bonus.intellect + hero.trainedAttributes) * 13
  if cause == ItemEffect and detail == PrismStriders.ord and hero.hp > 0:
    # Switching preserves the share remaining, so toggling cannot refill resources.
    hero.hp = max(1'i32, hero.hp * hero.maxHp div max(1'i32, previousMaxHp))
    hero.mana = hero.mana * hero.maxMana div max(1'i32, previousMaxMana)
  elif previousMaxHp == 0 or (hero.hp > 0 and hero.state != Dying):
    hero.hp = max(1'i32, hero.hp + hero.maxHp - previousMaxHp)
    if hero.state != Dying and hero.hp > 0:
      hero.mana = max(0'i32, hero.mana + hero.maxMana - previousMaxMana)
  if hero.hp > hero.maxHp:
    hero.hp = hero.maxHp
  let manaCap=hero.maxMana*(if hero.hexState.excessMana:2 else:1)
  if hero.mana > manaCap:
    hero.mana = manaCap
  when defined(replayEvents):
    if world != nil:
      world.valueEvent(ManaChanged, hero.id, hero.id, cause, detail,
        beforeMana, hero.mana, 0)
      world.valueEvent(HealthAdjusted, hero.id, hero.id, cause, detail,
        beforeHp, hero.hp, 0)

proc knightAttackDamage(hero: Hero, base: int32): int32 =
  ## Percent damage affects base/attribute damage, not flat equipment damage.
  let
    gear = hero.heroItemBonus
    attribute = case hero.class.heroSpec.reference.primary
      of StrengthAttribute: gear.strength
      of AgilityAttribute: gear.agility
      of IntellectAttribute: gear.intellect
    primary = base + attribute + hero.ranger.bonusAgility + hero.trainedAttributes
  var damage = primary
  if hero.hasRuneBuff(DoublePower): damage *= 2
  if hero.knight.mightTicks > 0 and hero.knight.mightDelayTicks == 0:
    damage += primary * [100'i32, 150, 200][clamp(hero.knight.mightRank - 1, 0'i32, 2'i32)] div 100
  damage + gear.damage + hero.ranger.auraDamage + hero.ember.furnaceDamage + hero.venom.bonusDamage

proc heroAttackDamage*(hero: Hero): int32 =
  ## Returns basic-attack damage including current buffs and held equipment.
  hero.knightAttackDamage(heroDamage(hero.class, hero.level))

proc abilityPoints*(hero: Hero): int32 =
  ## Returns banked points, including the first point granted at hero level one.
  result = int32(clamp(hero.level, 0, hero.class.heroLevelCap))
  for rank in hero.abilityLevels:
    result -= rank
  result = max(0'i32, result-hero.attributeLevel)

proc attributeLevelError*(hero:Hero):ActionError =
  if hero.hp<=0 or hero.state==Dying:return ActionNotAlive
  if hero.attributeLevel>=AttributeTrainingMaxRank:return ActionAbilityMaxLevel
  if hero.abilityPoints==0:return ActionNoAbilityPoints
  if hero.level<attributeRequiredLevel(hero.attributeLevel+1):return ActionHeroLevelRequired
  NoActionError

proc abilityLevelError*(hero: Hero, slot: HeroAbilitySlot): ActionError =
  ## Checks an upgrade without spending points or changing action feedback.
  if hero.hp <= 0 or hero.state == Dying:
    return ActionNotAlive
  let rank = hero.abilityLevels[slot]
  if rank >= slot.abilityMaxLevel:
    return ActionAbilityMaxLevel
  if hero.abilityPoints == 0:
    return ActionNoAbilityPoints
  if hero.level < heroAbility(hero.class, slot).abilityRequiredLevel(rank + 1):
    return ActionHeroLevelRequired
  NoActionError

proc applyLevelAbility*(world: World, heroId, slotId: int32): bool =
  ## Spends one point to unlock or upgrade a slot after validating all gates.
  if world.phase == Drafting:
    return world.finishAction(
      heroId, ActionLevelAbility, slotId, 0, 0, ActionDrafting
    )
  let index = world.heroIndex(heroId)
  var error = NoActionError
  if index < 0:
    error = ActionNotAlive
  elif slotId==AttributeTrainingSlot:
    let hero=world.heroes[index]
    error=hero.attributeLevelError()
    if error==NoActionError:
      inc hero.attributeLevel
      hero.refreshHeroStats(world,Command,AttributeTrainingSlot)
  elif slotId < 0 or slotId > HeroAbilitySlot.high.ord:
    error = ActionInvalidSlot
  else:
    let
      hero = world.heroes[index]
      slot = HeroAbilitySlot(slotId)
    error = hero.abilityLevelError(slot)
    if error == NoActionError:
      inc hero.abilityLevels[slot]
      if hero.abilityLevels[slot] == 1:
        hero.charges[slot] = heroAbility(hero.class, slot).abilitySpec.charges
        if hero.class == Ranger:
          # J35/J25 and J05/YU5 start separate timers at first learning.
          if slot == PassiveAbility:
            hero.ranger.auraMilliseconds = 0
            hero.ranger.auraClockStarts = world.tick + 1
          elif slot == UltimateAbility:
            hero.ranger.markMilliseconds = 0
            hero.ranger.markClockStarts = world.tick + 1
        if hero.class == DemonHunter and slot == PassiveAbility:
          # VS4/VN4 create the detector on the first skill-learning event.
          hero.night.blurMilliseconds = 0
          hero.night.blurSteps = 0
          hero.night.blurNear = false
          hero.night.blurReady = false
          hero.night.blurClockStarts = world.tick + 1
        if hero.class == IronGuardian and slot == SecondaryAbility:
          # N83/N73 create the movement-helper timer at first learning.
          hero.guardian.auraMilliseconds = 0
          hero.guardian.auraClockStarts = world.tick + 1
        if hero.class == FrostWarden and slot == PassiveAbility:
          # TF2/TE2 start the quarter-second timer on the first skill event.
          hero.winter.selfStarted = true
          hero.winter.selfMilliseconds = 0
          hero.winter.selfLearnTick = world.tick
      when defined(replayEvents):
        world.valueEvent(
          AbilityLeveled, hero.id, hero.id, Command,
          heroAbility(hero.class, slot).ord.int32,
          hero.abilityLevels[slot] - 1, hero.abilityLevels[slot], 1
        )
  world.finishAction(heroId, ActionLevelAbility, slotId, 0, 0, error)

proc duskAttackSpeed(status: DuskStatus): int32 =
  (if status.winterBoonTicks > 0: status.winterBoonRank * 1000 else: 0'i32) -
    (if status.winterMarkTicks > 0: status.winterMarkRank * 500 else: 0'i32)

proc duskMovePercent(status: DuskStatus): int32 =
  (if status.winterBoonTicks > 0: 15'i32 else: 0'i32) -
    (if status.winterMarkTicks > 0: status.winterMarkRank * 5 else: 0'i32)

proc kindle*(hero: Hero) =
  ## Source chooses a new Bloodlust helper from current rank and old buff ID.
  let rank = hero.abilityLevels[PassiveAbility]
  if hero.class != Arcanist or rank <= 0: return
  if hero.cinder.ticks <= 0 or hero.cinder.rank != rank:
    hero.cinder.stacks = 0
  hero.cinder.rank = rank
  hero.cinder.stacks = min(3'i32, hero.cinder.stacks + 1)
  hero.cinder.ticks = ticks(7)

proc cinderAttackSpeed(hero: Hero): int32 =
  if hero.cinder.ticks > 0:
    ManaCrystal.abilitySpec(hero.cinder.rank).bonusPercent * hero.cinder.stacks * 100
  else: 0

proc cinderMovePercent(hero: Hero): int32 =
  if hero.cinder.ticks > 0:
    ManaCrystal.abilitySpec(hero.cinder.rank).movePercent * hero.cinder.stacks
  else: 0

proc attackSpeedFactor(hero: Hero): int32 =
  ## Share the same speed modifier between impact and the full swing.
  let gear = hero.heroItemBonus
  var speed = 10000 + (gear.agility + gear.attackSpeed + hero.trainedAttributes) * 100 +
    hero.dusk.duskAttackSpeed - hero.neutralSlowPercent*100 - (hero.grove.groveSlow + hero.venom.attackSlow) * 100
  if hero.frost.slowTicks > 0 or hero.winter.novaTicks > 0 or hero.winter.fieldTicks > 0:
    speed -= 2000
  if hero.class.heroSpec.reference.enabled:
    speed += hero.class.heroAgility(hero.level) + hero.ranger.bonusAgility * 100 +
      hero.cinderAttackSpeed + hero.nightAttackSpeed + hero.emberAttackSpeed
  clamp(speed, 2000'i32, 50000'i32)

proc heroAttackTicks*(world: World, hero: Hero): int32 =
  ## Returns the hero class's current basic-attack cadence.
  let speed = hero.attackSpeedFactor
  if hero.class.heroSpec.reference.enabled:
    let milliseconds = hero.class.heroSpec.reference.baseAttackMilliseconds
    return millisecondsToTicks((int64(milliseconds) * 10000 + speed - 1) div speed)
  (heroAttackTicks(hero.class) * 10000 + speed - 1) div speed

proc heroHitTicks*(world: World, hero: Hero): int32 =
  ## Returns the basic-attack impact tick shared with its visual animation.
  if hero.class.heroSpec.reference.enabled:
    let speed = hero.attackSpeedFactor
    return millisecondsToTicks((int64(hero.class.heroSpec.reference.attackPointMilliseconds) *
      10000 + speed - 1) div speed)
  world.heroAttackTicks(hero) * 45 div 100

proc heroAttackCooldown*(world: World, hero: Hero): int32 =
  ## Returns ticks until the next basic hit, assuming uninterrupted range.
  if hero.hp <= 0 or hero.state == Dying:
    return 0
  let
    duration = world.heroAttackTicks(hero)
    windup = world.heroHitTicks(hero)
  if hero.swingTicks < 0:
    return windup
  if not hero.damageLanded:
    return max(0, windup - hero.swingTicks)
  max(0, duration - hero.swingTicks) + windup

proc heroMoveSpeed*(hero: Hero): int32 =
  ## Returns movement distance including held equipment.
  if hero.hasRuneBuff(Haste) and hero.hexState.ticks == 0: return referenceStep(522)
  result = (if hero.hexState.ticks>0:referenceStep(100) else:heroMovePerTick(hero.class, hero.level)) + hero.heroItemBonus().movePerTick
  let speedPercent = 100'i32 - hero.neutralSlowPercent - hero.ranger.rangerMovePenalty + hero.dusk.duskMovePercent + hero.cinderMovePercent - hero.grove.groveSlow - hero.venom.moveSlow -
    (if hero.veil.slowTicks > 0: hero.veil.slowPercent else:0) -
    (if hero.night.slowTicks>0:50 else:0) -
    (if hero.ember.shockTicks>0:hero.ember.shockPercent else:0) +
    hero.guardian.hungerMovePercent - (if hero.guardian.hungerTicks>0:8 else:0) +
    (if hero.guardian.victoryTicks>0:25 else:0) + (if hero.knight.rallyTicks > 0: 12 else: 0) -
    (if hero.frost.slowTicks>0 or hero.winter.novaTicks>0 or hero.winter.fieldTicks>0:30 else:0)
  result = result * speedPercent div 100
  if hero.class.heroSpec.reference.enabled:
    result = clamp(result,referenceStep(100),referenceStep(522))
  else: result = max(1'i32,result)

proc addRewardEffect(
    world: World, heroId, victimId: int32,
    position: WorldPoint, xp, gold: int
) =
  ## Combines split XP and gold grants into one per-victim presentation record.
  if xp <= 0 and gold <= 0:
    return
  for effect in world.rewardEffects.mitems:
    if effect.heroId == heroId and effect.victimId == victimId:
      effect.xp += xp
      effect.gold += gold
      return
  world.rewardEffects.add RewardEffect(
    heroId: heroId, victimId: victimId, position: position, xp: xp, gold: gold
  )

proc heroKillBounty*(level: int, victimStreak: int32): int =
  ## T31's ordinary player bounty, including the victim's shutdown bonus.
  200 + 9 * level + 75 * min(8, max(0, victimStreak.int - 2))

proc heroAssistGold*(level, recipients: int): int =
  ## T11/TI1 pays this amount to each nearby hero other than the killer.
  case recipients
  of 1: 125 + 12 * level
  of 2: 40 + 10 * level
  of 3 .. 5: 6 * level
  else: 0

proc nativeHeroKillXp*(level:int):int =
  ## Inherited TFT defaults: the map does not override GrantHeroXP/A/B/C.
  const Opening = [100,120,160,220,300]
  let rank=clamp(level,1,HeroMaxLevel)
  if rank<=Opening.len:Opening[rank-1] else:300+(rank-5)*100

proc heroNearbyKillXp*(level,recipients:int):int =
  ## Native shared award plus T11/TI1's per-recipient scripted supplement.
  if recipients<=0:return 0
  result=nativeHeroKillXp(level) div recipients
  let supplement=case recipients
    of 1:20*level+120
    of 2:15*level+90
    of 3:7*level+30
    of 4:5*level+20
    of 5:4*level+15
    else:0
  result+=supplement

proc gainRewards(
    world: World, hero: Hero, xp, gold: int, victim: int32,
    position: WorldPoint,
    cause = KillReward
) =
  ## Grants rewards and links them to their lethal event.
  let grantedXp = if hero.level in 1 ..< HeroMaxLevel and (hero.hexState.ticks==0 or cause==GodDestroyed):
    min(max(0, xp), max(0, xpToReachLevel(HeroMaxLevel) -
      xpToReachLevel(hero.level) - hero.xp))
  else: 0
  world.addRewardEffect(hero.id, victim, position, grantedXp, gold)
  when defined(replayEvents):
    let related = world.deathEvent(victim)
    world.valueEvent(XpGained, victim, hero.id, cause, 0,
      hero.totalXp, hero.totalXp + grantedXp, grantedXp, related)
    world.valueEvent(GoldGained, victim, hero.id, cause, 0,
      hero.gold, hero.gold + gold, gold, related)
  hero.xp += grantedXp
  hero.totalXp += grantedXp
  hero.gold += gold
  while hero.level < hero.class.heroLevelCap and
      hero.xp >= xpForNextLevel(hero.level):
    hero.xp -= xpForNextLevel(hero.level)
    when defined(replayEvents):
      let beforeLevel = hero.level
    inc hero.level
    when defined(replayEvents):
      world.valueEvent(LevelChanged, hero.id, hero.id, LevelUp, 0,
        beforeLevel, hero.level, 1)
    hero.refreshHeroStats(world, LevelUp)

  if hero.level == HeroMaxLevel:
    hero.xp = 0
    hero.creepXpRemainder = 0

proc heroKillXpShares(world:World,dead:Hero,team:Team):seq[int] =
  ## I61/T01 select nearby living enemies; max-level heroes still drain shares.
  ## Retain GotA's same-layer and simultaneous-combat alive-mask adapters.
  var nearby:seq[int]
  for i,hero in world.heroes:
    let alive=if world.rewardAlive.len==world.heroes.len:world.rewardAlive[i]
      else:hero.hp>0 and hero.state!=Dying
    if hero.team==team and alive and hero.hexState.ticks==0 and
        hero.navLayer==dead.navLayer and
        within(hero.position,dead.position,referenceDistance(1225)):
      nearby.add i
  let xp=heroNearbyKillXp(dead.level,nearby.len)
  result=newSeq[int](world.heroes.len)
  for i in nearby:result[i]=xp

proc gainCreepRewards(world: World, creep: Footman, source: int32) =
  if creep.ward: return # Do not invent a lane-creep bounty or XP for a ward.
  ## Split lane XP evenly. Only neutral kills retain a last-hit share.
  var
    nearby: seq[int]
    lastHit = false
    killerTeam = -1'i32
  let killerHero = world.heroIndex(source)
  if killerHero >= 0:
    killerTeam = world.heroes[killerHero].team.ord.int32
  else:
    let killerCreep = world.footmanIndex(source)
    if killerCreep >= 0:
      killerTeam = world.footmen[killerCreep].faction
    else:
      let killerBuilding = world.buildingIndex(source)
      if killerBuilding >= 0:
        killerTeam = world.buildings[killerBuilding].team.ord.int32
  let
    xpReward = if creep.camp > 0:
      NeutralXp[creep.campTier - 1] * (if creep.leader: 2 else: 1)
      elif creep.siege: 88
      elif creep.kind == RangedCreep: 41
      else: CreepNearbyXp
    goldReward = if creep.neutral != LegacyNeutral:
      block:
        let spec = creep.neutral.neutralSpec
        var gold = spec.bountyBase.int
        for die in 0..<spec.bountyDice: gold += 1 + world.rng.below(spec.bountySides).int
        gold
      elif creep.camp > 0:
        NeutralGold[creep.campTier - 1] * (if creep.leader: 2 else: 1)
      elif creep.siege: 66 + world.rng.below(15).int
      else: (if creep.kind == MeleeCreep: 38 else: 43) + world.rng.below(11).int
  for i, hero in world.heroes:
    let alive =
      if world.rewardAlive.len == world.heroes.len:
        world.rewardAlive[i]
      else:
        hero.hp > 0 and hero.state != Dying
    let eligible = if creep.camp > 0: hero.team.ord.int32 == killerTeam
      else: hero.team != creep.team
    if eligible and alive and hero.hexState.ticks==0 and
      hero.navLayer == creep.navLayer and
      within(hero.position, creep.position, CreepXpRange):
        nearby.add(i)
        if hero.id == source:
          lastHit = true
  if nearby.len > 0:
    let
      pool = xpReward * CreepXpScale
      bonus =
        if lastHit and creep.camp > 0:
          pool * CreepLastHitPercent div 100
        else:
          0
      share = (pool - bonus) div nearby.len
    for i in nearby:
      let hero = world.heroes[i]
      if creep.camp == 0 and killerTeam == creep.team.ord:
        let denied = if hero.class.heroSpec.attackStyle == MeleeAttack: 36 else: 18
        world.gainRewards(hero, denied div nearby.len, 0, creep.id, creep.position, NearbyKill)
        continue
      hero.creepXpRemainder += share
      var cause = NearbyKill
      if hero.id == source:
        hero.creepXpRemainder += bonus
        cause = KillReward
      let xp = hero.creepXpRemainder div CreepXpScale
      hero.creepXpRemainder = hero.creepXpRemainder mod CreepXpScale
      world.gainRewards(hero, xp, 0, creep.id, creep.position, cause)
  let killer = world.heroIndex(source)
  if killer >= 0 and (creep.camp > 0 or world.heroes[killer].team != creep.team):
    world.gainRewards(
      world.heroes[killer], 0, goldReward, creep.id, creep.position
    )
    world.stats.add(killer, GoldMetric, goldReward)

proc layerFixedHeight(
    layerIndex: int,
    position: WorldPoint,
    height: var int32,
    team = RedTeam
): bool =
  ## Samples one packed tile surface using only fixed-point arithmetic.
  let
    layer = layers[layerIndex]
    worldTileX = floorWorldTile(position.x, team) + GridTiles div 2
    worldTileZ = floorWorldTile(position.z, team) + GridTiles div 2
    tileX = worldTileX - layer.originX
    tileZ = worldTileZ - layer.originZ
  if tileX < 0 or tileX >= layer.width or
      tileZ < 0 or tileZ >= layer.depth:
    return false
  let tile = layer.tiles[tileZ * layer.width + tileX]
  if not tile.exists:
    return false
  let
    floorX = int64(floorWorldTile(position.x, team)) * int64(WorldScale)
    floorZ = int64(floorWorldTile(position.z, team)) * int64(WorldScale)
    offsetX = int64(position.x) - floorX
    offsetZ = int64(position.z) - floorZ
    inverseX = int64(WorldScale) - offsetX
    inverseZ = int64(WorldScale) - offsetZ
    north = int64(tile.tops[0]) * inverseX +
      int64(tile.tops[1]) * offsetX
    south = int64(tile.tops[2]) * inverseX +
      int64(tile.tops[3]) * offsetX
    numerator = north * inverseZ + south * offsetZ
    denominator = int64(WorldScale) * 8
  height = int32(roundDivision(numerator, denominator))
  true

proc fixedSurfaceHeight(position: WorldPoint, team: Team): int32 =
  ## Returns the highest packed solid surface at an integer world position.
  var found = false
  for layerIndex, layer in layers:
    if layer.water:
      continue
    var height: int32
    if layerFixedHeight(layerIndex, position, height, team) and
        (not found or height > result):
      result = height
      found = true

proc fixedSurfaceHeightNear*(
    position: WorldPoint,
    referenceY: int32,
    team: Team
): int32 =
  ## Returns the packed solid surface nearest an integer reference height.
  var
    found = false
    bestDistance = int64.high
  for layerIndex, layer in layers:
    if layer.water:
      continue
    var height: int32
    if layerFixedHeight(layerIndex, position, height, team):
      let distance = abs(int64(height) - int64(referenceY))
      if not found or distance < bestDistance or
          (distance == bestDistance and height > result):
        result = height
        bestDistance = distance
        found = true

proc canStand(x, z: int32, team: Team): bool =
  ## Keeps units out of forests, blocked fort tiles, and the map rim.
  const Margin = 18_000'i32
  let halfGridUnits = mapTiles().int32 div 2 * WorldScale
  if x < -halfGridUnits + Margin or x > halfGridUnits - Margin or
      z < -halfGridUnits + Margin or z > halfGridUnits - Margin:
    return false
  let
    tileX = floorWorldTile(x, team) + GridTiles div 2 -
      layers[GroundLayer].originX
    tileZ = floorWorldTile(z, team) + GridTiles div 2 -
      layers[GroundLayer].originZ
  isWalkable(GroundLayer, tileX, tileZ)

proc navTileAt(position: WorldPoint, value: var NavTile,
  team = RedTeam): bool

proc walkWorldCell(pos: FixedVec2): tuple[x, z: int] =
  ## Converts a tile-space body into a world tile index.
  (
    floorWorldTile(tilesToWorld(pos.x, WorldScale), gotaWalkTeam) +
      GridTiles div 2,
    floorWorldTile(tilesToWorld(pos.y, WorldScale), gotaWalkTeam) +
      GridTiles div 2
  )

proc inWalkMargin(pos: FixedVec2): bool =
  ## Keeps units off the map rim.
  const Margin = 18_000'i32
  let halfGridUnits = mapTiles().int32 div 2 * WorldScale
  let
    x = tilesToWorld(pos.x, WorldScale)
    z = tilesToWorld(pos.y, WorldScale)
  x >= -halfGridUnits + Margin and x <= halfGridUnits - Margin and
    z >= -halfGridUnits + Margin and z <= halfGridUnits - Margin

proc navigationOpen*(layer, x, z: int): bool

proc navigationLineClear(
    a, b: WorldPoint, firstLayer, lastLayer: int32, team = RedTeam
): bool =
  ## Checks exact positions against the same tile edges and building occupancy.
  const Origin = int64(GridTiles div 2) * WorldScale
  let
    first = layers[firstLayer]
    last = layers[lastLayer]
  lineClear(
    PathTile(
      layer: firstLayer,
      x: int32(floorWorldTile(a.x, team) + GridTiles div 2 - first.originX),
      z: int32(floorWorldTile(a.z, team) + GridTiles div 2 - first.originZ)
    ),
    PathTile(
      layer: lastLayer,
      x: int32(floorWorldTile(b.x, team) + GridTiles div 2 - last.originX),
      z: int32(floorWorldTile(b.z, team) + GridTiles div 2 - last.originZ)
    ),
    (int64(a.x) + Origin, int64(a.z) + Origin),
    (int64(b.x) + Origin, int64(b.z) + Origin),
    WorldScale,
    navigationOpen
  )

proc tilesWalkable(pos: FixedVec2): bool =
  ## Applies the same tile rule to walking, sliding, and unit separation.
  if not inWalkMargin(pos):
    return false
  let
    (x, z) = walkWorldCell(pos)
    destLayer = worldPreferLayer(gotaWalkLayer, gotaWalkDestLayer, x, z)
  navigationLineClear(
    WorldPoint(x: tilesToWorld(gotaWalkOrigin.x, WorldScale),
      z: tilesToWorld(gotaWalkOrigin.y, WorldScale)),
    WorldPoint(x: tilesToWorld(pos.x, WorldScale),
      z: tilesToWorld(pos.y, WorldScale)),
    gotaWalkLayer.int32,
    destLayer.int32,
    gotaWalkTeam
  )

proc bindNavLayer(position: WorldPoint, team = RedTeam): int32 =
  ## Picks the packed layer under a spawn or teleport.
  var tile: NavTile
  if navTileAt(position, tile, team):
    int32(tile.layer)
  else:
    int32(GroundLayer)

proc navigationOpen*(layer, x, z: int): bool =
  ## Combines static terrain with the active world's living buildings.
  if not isWalkable(layer, x, z):
    return false
  navigationWorld == nil or navigationWorld.occupancy.len == 0 or
    navigationWorld.occupancy[layer][z * layers[layer].width + x] == 0

proc buildingFootprint(building: Building): seq[PathTile] =
  ## Rasterizes shared, fixed-point foundation sizes onto the occupied layer.
  const TowerRadii = [63_000'i32, 75_000'i32, 99_000'i32]
  if building.fountain: return @[]

  let
    layer = int(bindNavLayer(building.position, building.team))
    floor = layers[layer]
    forward = scaledPlanar(WorldPoint(
      x: building.facing.x, z: building.facing.z), WorldScale)
    halfX = 39_000'i64
    halfZ = 50_400'i64
    halfTile = int64(WorldScale div 2)
  for z in floorWorldTile(building.position.z) - 3 ..
      floorWorldTile(building.position.z) + 3:
    for x in floorWorldTile(building.position.x) - 3 ..
        floorWorldTile(building.position.x) + 3:
      let
        localX = x + GridTiles div 2 - floor.originX
        localZ = z + GridTiles div 2 - floor.originZ
      if localX < 0 or localZ < 0 or localX >= floor.width or localZ >= floor.depth:
        continue
      let
        dx = int64(x) * WorldScale + halfTile - building.position.x
        dz = int64(z) * WorldScale + halfTile - building.position.z
      var touches: bool
      if building.kind == TowerBuilding:
        let radius = int64(TowerRadii[building.tier.ord])
        touches = dx * dx + dz * dz <= radius * radius
      else:
        let
          fx = int64(forward.x)
          fz = int64(forward.z)
          projectedTile = halfTile * (abs(fx) + abs(fz))
        touches =
          abs(dx) * WorldScale < halfX * abs(fz) + halfZ * abs(fx) +
            halfTile * WorldScale and
          abs(dz) * WorldScale < halfX * abs(fx) + halfZ * abs(fz) +
            halfTile * WorldScale and
          abs(dx * fz - dz * fx) < halfX * WorldScale + projectedTile and
          abs(dx * fx + dz * fz) < halfZ * WorldScale + projectedTile
      if touches:
        result.add PathTile(layer: layer.int32, x: localX.int32, z: localZ.int32)

proc bindNavigation*(world: World) =
  ## Points pathing at one world, e.g. after another match ran mid-tick.
  navigationWorld = world

proc syncBuildings*(world: World) =
  ## Publishes building survival and releases destroyed footprints and targets.
  navigationWorld = world
  for building in world.buildings.mitems:
    let alive = building.hp > 0
    building.knownAlive = [alive, alive]
    if alive == building.occupied:
      continue
    for tile in building.footprint:
      world.occupancy[tile.layer][int(tile.z) * layers[tile.layer].width +
        int(tile.x)] += (if alive: 1'i16 else: -1'i16)
    building.occupied = alive
    inc world.navigationRevision
    if not alive:
      building.targetId = 0
      for hero in world.heroes:
        if hero.attackObjectId == building.id:
          hero.attackObjectId = 0
          hero.hasMoveTarget = false
          hero.movePath.setLen(0)
        if hero.targetBuildingId == building.id:
          hero.targetBuildingId = 0
      for footman in world.footmen.mitems:
        if footman.targetBuildingId == building.id:
          footman.targetBuildingId = 0

proc initOccupancy(world: World) =
  ## Initializes independent occupancy and known building state for one match.
  navigationWorld = nil
  world.occupancy.setLen(layers.len)
  for i, layer in layers:
    world.occupancy[i] = newSeq[int16](layer.width * layer.depth)
  for building in world.buildings.mitems:
    building.footprint = buildingFootprint(building)
  world.syncBuildings()

proc knownWalkable*(world: World, team: Team, layer, x, z: int): bool =
  ## Reports static terrain and the public surviving building footprints.
  if not isWalkable(layer, x, z):
    return false
  for buildingSlot in 0 ..< world.buildings.len:
    let building {.cursor.} = world.buildings[buildingSlot]
    if not building.knownAlive[team]:
      continue
    for tile in building.footprint:
      if tile.layer == layer and tile.x == x and tile.z == z:
        return false
  true

proc buildingAim*(building: Building, fromPoint: WorldPoint): WorldPoint =
  ## Finds the nearest point on occupied tiles for siege range and approach.
  result = building.position
  var best = int64.high
  for tile in building.footprint:
    let
      center = worldPoint(pathPoint(int(tile.layer), int(tile.x), int(tile.z)))
      point = WorldPoint(
        x: clamp(fromPoint.x, center.x - WorldScale div 2,
          center.x + WorldScale div 2),
        y: center.y,
        z: clamp(fromPoint.z, center.z - WorldScale div 2,
          center.z + WorldScale div 2))
      distance = distanceSquared(fromPoint, point)
    if distance < best or (distance == best and
      targetBefore(point, building.id, result, building.id, building.team)):
        best = distance
        result = point

proc buildingArmor*(building: Building): int32 =
  if building.fountain: return 0
  if building.kind == BarracksBuilding:
    return if building.rangedHall: 5'i32 else: 15'i32
  if building.guardsGod: 30'i32
  elif building.tier == GateTower: 25'i32
  else: 20'i32

proc updateBarracksRegeneration*(world: World) =
  ## UnitBalance's always-active 2.5 HP/s, with whole-HP phase accumulation.
  let elapsed = world.battleTick.int64 * TickMilliseconds
  if elapsed <= 0: return
  let amount = int32(elapsed * 5 div 2000 - max(0'i64, elapsed - TickMilliseconds) * 5 div 2000)
  if amount <= 0: return
  for building in world.buildings.mitems:
    if building.kind == BarracksBuilding and building.hp > 0 and building.hp < building.maxHp:
      let before = building.hp
      building.hp = min(building.maxHp, building.hp + amount)
      when defined(replayEvents):
        world.valueEvent(Healing, building.id, building.id, Regeneration, 0,
          before, building.hp, amount)

proc damageBuilding(
    world: World, index: int, damage, source: int32,
    cause = BasicAttack, detail = 0'i32
) =
  ## Applies building damage and releases occupied tiles on the killing hit.
  when defined(replayEvents):
    let before {.cursor.} = world.buildings[index].hp
  let
    tower = world.buildings[index]
    armor = tower.buildingArmor
    base = world.structureDamage(damage, source, armor, cause)
  if not tower.fountain and world.fortifiedUntil[tower.team] > world.tick: return
  let damage = if tower.kind == BarracksBuilding or tower.tier != OuterTower:
      world.backdoorHit(tower.team, tower.backdoorOpen,
        world.buildings[index].backdoorDamage, base, source, tower.maxHp)
    else: base
  world.buildings[index].hp -= damage
  when defined(replayEvents):
    world.damageEvent(source, world.buildings[index].id, damage,
      before, world.buildings[index].hp, cause, detail)
  if world.buildings[index].hp <= 0:
    world.syncBuildings()

proc settleOnLayer(position: var WorldPoint, layer: int32, team: Team) =
  ## Writes this layer's packed height onto a world point.
  var height: int32
  if layerFixedHeight(int(layer), position, height, team):
    position.y = height

proc finishMove(navLayer: var int32, pos: FixedVec2) =
  ## Keeps the unit on its layer until the current cell leaves it.
  let (x, z) = walkWorldCell(pos)
  navLayer = int32(worldPreferLayer(
    int(navLayer), gotaWalkDestLayer, x, z
  ))

proc toPlanar(point: WorldPoint): FixedVec2 =
  ## Reads the xz plane of a world point in tile-space.
  fixedVec2(
    worldToTiles(point.x, WorldScale),
    worldToTiles(point.z, WorldScale)
  )

proc bindBody(position: WorldPoint, facing: Heading, radius: Fixed): Body =
  ## Builds a body from an integer spawn pose.
  result.pos = toPlanar(position)
  result.radius = radius
  if facing.x != 0 or facing.z != 0:
    result.facing = motions.angle(fixedVec2(
      worldToTiles(facing.x, WorldScale),
      worldToTiles(facing.z, WorldScale)
    ))

proc applyBody(position: var WorldPoint, facing: var Heading, body: Body) =
  ## Writes the body plane back onto the integer pose used by combat.
  position.x = tilesToWorld(body.pos.x, WorldScale)
  position.z = tilesToWorld(body.pos.y, WorldScale)
  let dir = motions.direction(body.facing)
  facing = heading(
    tilesToWorld(dir.x, WorldScale),
    tilesToWorld(dir.y, WorldScale)
  )

proc applyBody(footman: var Footman) =
  ## Syncs one footman's integer pose from its body.
  applyBody(footman.position, footman.facing, footman.body)

proc applyBody(hero: Hero) =
  ## Syncs one hero's integer pose from its body.
  applyBody(hero.position, hero.facing, hero.body)

proc place*(footman: var Footman, at: WorldPoint) =
  ## Teleports a footman and keeps its body on the same plane.
  footman.position = at
  footman.velocity = Heading()
  footman.body.pos = toPlanar(at)
  footman.navLayer = bindNavLayer(at, footman.team)

proc place*(hero: Hero, at: WorldPoint) =
  ## Teleports a hero and keeps its body on the same plane.
  hero.position = at
  hero.velocity = Heading()
  hero.body.pos = toPlanar(at)
  hero.navLayer = bindNavLayer(at, hero.team)

proc applyForcedMovement*(world: World, target: int32, destination: WorldPoint,
    duration: int32, source = 0'i32, ignoreTerrain = false,
    bypassImmunity = false): bool =
  if duration <= 0 or world.untargetable(target) or
      (world.spellImmune(target) and not bypassImmunity): return false
  let limit = mapTiles().int32 div 2 * WorldScale - WorldScale
  if abs(destination.x.int64) > limit or abs(destination.z.int64) > limit: return false
  template receive(unit: untyped) =
    if unit.hp <= 0 or unit.state == Dying: return false
    unit.forcedMotion = ForcedMotion(started: world.tick, ends: world.tick + duration,
      origin: unit.position, destination: destination, ignoreTerrain: ignoreTerrain)
    unit.swingTicks = -1
    unit.movePath.setLen(0)
    unit.movePathIndex = 0
    unit.moveRevision = -1
    when defined(replayEvents):
      world.emit GameEvent(kind: ForcedMovementStarted, actor: world.eventEntity(source),
        target: world.eventEntity(target), cause: AbilityEffect,
        amount: duration, related: -1)
    return true
  let h = world.heroIndex(target)
  if h >= 0:
    let hero = world.heroes[h]
    if hero.hp <= 0 or hero.state == Dying: return false
    hero.castSerial = hero.castSerial +% 1
    hero.castPoseUntil = 0
    hero.hasQueuedCast = false
    world.interruptPortal(hero)
    receive(hero)
  let c = world.footmanIndex(target)
  if c >= 0 and not world.spellExcluded(world.footmen[c]): receive(world.footmen[c])

proc updateExtendedEffects*(world: World) =
  navigationWorld = world
  template advance(unit: untyped) =
    if unit.hp <= 0 or unit.state == Dying:
      unit.effects = default(UnitEffects)
      unit.forcedMotion = ForcedMotion()
    else:
      for effect in UnitEffect:
        if unit.effects[effect].ends > 0 and unit.effects[effect].ends <= world.tick:
          unit.effects[effect] = EffectTimer()
          when defined(replayEvents):
            world.emit GameEvent(kind: EffectExpired, actor: world.eventEntity(unit.id),
              target: world.eventEntity(unit.id), cause: AbilityEffect,
              detail: effect.ord.int32, related: -1)
      let motion = unit.forcedMotion
      if motion.ends > motion.started:
        if unit.effects.untargetable(world.tick):
          unit.forcedMotion = ForcedMotion()
        else:
          let elapsed = clamp(world.tick - motion.started, 0'i32, motion.ends - motion.started)
          let total = max(1'i32, motion.ends - motion.started)
          let destination = WorldPoint(
            x: motion.origin.x + int32((motion.destination.x.int64 - motion.origin.x) * elapsed div total),
            y: motion.origin.y,
            z: motion.origin.z + int32((motion.destination.z.int64 - motion.origin.z) * elapsed div total))
          let old = unit.position
          let distance = max(abs(destination.x.int64 - old.x), abs(destination.z.int64 - old.z))
          let steps = max(1'i64, (distance + WorldScale div 4 - 1) div (WorldScale div 4))
          var point = old
          var currentLayer = unit.navLayer
          var blocked = false
          for step in 1'i64 .. steps:
            let sample = WorldPoint(x: old.x + int32((destination.x.int64 - old.x) * step div steps),
              y: old.y, z: old.z + int32((destination.z.int64 - old.z) * step div steps))
            var tile: NavTile
            if not navTileAt(sample, tile, unit.team) or
                (not motion.ignoreTerrain and not navigationLineClear(point, sample, currentLayer, tile.layer.int32, unit.team)):
              blocked = true
              break
            point = sample
            currentLayer = tile.layer.int32
            point.y = worldPoint(pathPoint(tile.layer, tile.x, tile.z)).y
          unit.place(point)
          if blocked or world.tick >= motion.ends:
            unit.forcedMotion = ForcedMotion()
            when defined(replayEvents):
              world.emit GameEvent(kind: ForcedMovementEnded, actor: world.eventEntity(unit.id),
                target: world.eventEntity(unit.id), cause: AbilityEffect, related: -1)
  for hero in world.heroes: advance(hero)
  for creep in world.footmen.mitems: advance(creep)

proc snapFacing(body: var Body, facing: var Heading, offset: WorldPoint) =
  ## Turns toward a world-space offset the short way.
  if offset.x == 0 and offset.z == 0:
    return
  turnToward(
    body.facing,
    motions.angle(toPlanar(offset)),
    FixedPi
  )
  let dir = motions.direction(body.facing)
  facing = heading(
    tilesToWorld(dir.x, WorldScale),
    tilesToWorld(dir.y, WorldScale)
  )

proc unitMovePerTick*(unit: Footman): int32 =
  if unit.ward: return 0
  ## Authored ground movement, before slows, buffs and the common speed limits.
  if unit.hexState.ticks > 0: referenceStep(100)
  elif unit.neutral != LegacyNeutral: referenceStep(unit.neutral.neutralSpec.moveSpeed)
  elif unit.boss: referenceStep(270) # n00L UnitBalance.spd
  else: FootmanMovePerTick

proc tryMove(
    footman: var Footman,
    direction: WorldPoint,
    destLayer = -1'i32
) {.measure.} =
  ## Turns toward the offset, then walks along facing with wall-slide.
  gotaWalkLayer = int(footman.navLayer)
  gotaWalkTeam = footman.team
  gotaWalkOrigin = footman.body.pos
  gotaWalkDestLayer =
    if destLayer < 0: gotaWalkLayer else: int(destLayer)
  motions.steer(
    footman.body,
    toPlanar(direction),
    worldToTiles(clamp(footman.unitMovePerTick *
      (100'i32 - footman.neutralSlowPercent - footman.ranger.rangerMovePenalty - footman.grove.groveSlow - footman.venom.moveSlow -
        (if footman.veil.slowTicks > 0: footman.veil.slowPercent else:0) -
        (if footman.night.slowTicks>0:50 else:0) -
        (if footman.ember.shockTicks>0:footman.ember.shockPercent else:0) -
        (if footman.guardian.hungerTicks>0:8 else:0) + footman.dusk.duskMovePercent + (if footman.knight.rallyTicks > 0: 12 else: 0) -
       (if footman.frost.slowTicks>0 or footman.winter.novaTicks>0 or footman.winter.fieldTicks>0:30 else:0)) div 100,
       referenceStep(100),referenceStep(522)), WorldScale),
    BodyTurnRate,
    tilesWalkable
  )
  applyBody(footman)
  finishMove(footman.navLayer, footman.body.pos)
  settleOnLayer(footman.position, footman.navLayer, footman.team)
  footman.surfaceHint = footman.position.y

proc tryMove(hero: Hero, direction: WorldPoint,
    destLayer = -1'i32) {.measure.} =
  ## Turns and walks a hero at its level-scaled tile-space speed.
  gotaWalkLayer = int(hero.navLayer)
  gotaWalkTeam = hero.team
  gotaWalkOrigin = hero.body.pos
  gotaWalkDestLayer =
    if destLayer < 0: gotaWalkLayer else: int(destLayer)
  motions.steer(
    hero.body,
    toPlanar(direction),
    worldToTiles(hero.heroMoveSpeed, WorldScale),
    (if hero.class.heroSpec.reference.enabled:
      worldToTiles(hero.class.heroSpec.reference.turnRateHundredths, 100) else: HeroTurnRate),
    tilesWalkable
  )
  applyBody(hero)
  finishMove(hero.navLayer, hero.body.pos)
  settleOnLayer(hero.position, hero.navLayer, hero.team)
  hero.surfaceHint = hero.position.y

var laneWorldPaths: array[3, seq[WorldPoint]]

proc waypointAt(footman: Footman, index: int): WorldPoint =
  ## Reads one lane waypoint in the team's march order.
  if footman.team == RedTeam:
    laneWorldPaths[footman.lane][index]
  else:
    laneWorldPaths[footman.lane][
      laneWorldPaths[footman.lane].len - 1 - index
    ]

proc currentWaypoint(footman: Footman): WorldPoint =
  ## Red walks the lane forward, blue walks it backward.
  footman.waypointAt(footman.waypointIndex)

proc currentWaypointLayer(footman: Footman): int32 =
  ## Layer of the waypoint this footman is walking toward.
  let route = laneWorldLayers[footman.lane]
  if route.len == 0:
    return footman.navLayer
  let index =
    if footman.team == RedTeam:
      footman.waypointIndex
    else:
      route.len - 1 - footman.waypointIndex
  if index < 0 or index >= route.len:
    footman.navLayer
  else:
    route[index]

proc advanceWaypoints*(footman: var Footman) =
  ## Clears reached lane goals even while pursuing an enemy.
  let route = laneWorldPaths[footman.lane]
  while footman.waypointIndex < route.len and
      within(footman.position, footman.currentWaypoint, WaypointRadius):
    inc footman.waypointIndex

proc creepWaypointCount*(footman: Footman): int =
  ## Counts lane goals without building their ordered positions.
  laneWorldPaths[footman.lane].len

proc creepWaypoints*(footman: Footman, points: var seq[WorldPoint]) =
  ## Reuses the viewer's buffer for goals in this creep's marching order.
  points.setLen(laneWorldPaths[footman.lane].len)
  for i in 0 ..< points.len:
    points[i] = footman.waypointAt(i)

proc creepWaypoints*(footman: Footman): seq[WorldPoint] =
  ## Returns the lane goals in this creep's marching order for the viewer.
  footman.creepWaypoints(result)

proc liveHeroSetup(total: int): seq[ReplayHero] =
  ## Assigns the ten live bot slots evenly across both teams.
  let redCount = (total + 1) div 2
  for i in 0 ..< total:
    let
      team =
        if i < redCount: RedTeam
        else: BlueTeam
      slot =
        if team == RedTeam: i
        else: i - redCount
      lane = HeroLanes[slot mod HeroLanes.len]
    result.add ReplayHero(
      id: FirstHeroId + int32(i),
      team: uint8(team.ord),
      slot: uint8(slot),
      lane: uint8(lane),
      class: uint8(heroClassForTeam(team.ord, slot).ord)
    )

proc spawnHeroes(world: World, setup: openArray[ReplayHero]) =
  ## Creates the persistent heroes described by a live or replay setup.
  const SlotOffsets = [
    -48_000'i32,
    48_000'i32,
    0'i32,
    -48_000'i32,
    48_000'i32
  ]
  for heroSetup in setup:
    let
      team = Team(heroSetup.team)
      slot = int(heroSetup.slot)
      lane = int(heroSetup.lane)
      class = HeroClass(heroSetup.class)
      path = lanePathPoints[lane]
      start = world.heroSpawns[team.ord]
      inner =
        if team == RedTeam:
          worldPoint(path[min(3, path.len - 1)])
        else:
          worldPoint(path[max(path.len - 4, 0)])
      direction = inner - start
      side = WorldPoint(x: -direction.z, z: direction.x)
      group = slot div HeroLanes.len
    var fixedPosition = start +
      scaledPlanar(side, SlotOffsets[slot mod SlotOffsets.len]) +
      scaledPlanar(direction, int32(group * 75_000))
    if not canStand(fixedPosition.x, fixedPosition.z, team):
      fixedPosition = start
    fixedPosition.y = fixedSurfaceHeight(fixedPosition, team)
    let
      maxHp = heroMaxHp(class, 1)
      maxMana = heroMaxMana(class, 1)
    world.heroes.add Hero(
      id: heroSetup.id,
      team: team,
      slot: slot,
      lane: lane,
      class: class,
      position: fixedPosition,
      spawnPosition: fixedPosition,
      facing: heading(direction.x, direction.z),
      body: bindBody(
        fixedPosition,
        heading(direction.x, direction.z),
        (if class.heroSpec.reference.enabled: 0.1875'fx else: HeroBodyRadius)
      ),
      hp: maxHp,
      maxHp: maxHp,
      mana: maxMana,
      maxMana: maxMana,
      level: 1,
      gold: 603,
      state: Marching,
      swingTicks: -1,
      animClip: heroRunClip,
      surfaceHint: fixedPosition.y,
      navLayer: bindNavLayer(fixedPosition, team)
    )

proc seededHeroTurnStart(world: World): int =
  ## Chooses the first VM from the order stream.
  int(world.rng.below(int32(world.heroes.len)))

proc currentSetup*(game: Game, maximumTicks: uint32): Setup =
  ## Captures the deterministic arena setup without any bot implementation.
  result = Setup(
    mapSeed: game.map.seed,
    mapHash: game.map.hash,
    tickRate: uint16(TickRateNumerator),
    tickRateDenominator: uint16(TickRateDenominator),
    gridTiles: uint16(game.map.resolution),
    spawnIntervalTicks: uint32(game.world.spawnIntervalTicks),
    maximumTicks: maximumTicks,
    drafting: game.world.drafting,
    draftMode: game.world.draftMode
  )
  for hero in game.world.heroes:
    result.heroes.add ReplayHero(
      id: hero.id,
      team: uint8(hero.team.ord),
      slot: uint8(hero.slot),
      lane: uint8(hero.lane),
      class: uint8(
        if game.world.drafting:
          heroClassForTeam(hero.team.ord, hero.slot).ord
        else:
          hero.class.ord
      )
    )

proc validateReplayWorld(game: Game) =
  ## Confirms that the replay setup matches this game simulation build.
  let
    actual = game.replayData.header.setup
    expected = currentSetup(game, actual.maximumTicks)
  if actual != expected:
    raise newException(
      ReplayError,
      "the replay setup does not match this Gods of the Arena build"
    )

proc nearestNavTile(
    mapX, mapY: int, referenceY: int32, value: var NavTile,
    excluded: seq[PathTile] = @[], reverseSearch = false
): bool

proc spawnWave(world: World) {.measure.} =
  ## Both sides keep spawning. Each enemy hall upgrades its own creep type.
  inc world.waveNumber
  let
    seconds = wholeSeconds(max(0'i32, world.battleTick))
    melee = 3 + int(seconds >= 999) + int(seconds >= 1999) + int(seconds >= 2999)
    regular = melee + 1 + int(seconds >= 2699)
    waveSize = regular + int(world.waveNumber mod 7 == 0)
  var
    lost: array[Team, array[3, array[bool, bool]]]
    fallen: array[Team, int]
    count = 6 * waveSize
  for hall in world.buildings:
    if hall.kind == BarracksBuilding and hall.hp <= 0:
      lost[hall.team][hall.lane][hall.rangedHall] = true
      inc fallen[hall.team]
  for unitSlot in 0 ..< world.footmen.len:
    let unit {.cursor.} = world.footmen[unitSlot]
    if unit.camp == 0 and not unit.ward:
      inc count
  if count > UnitCap:
    return
  var occupied: seq[PathTile]
  for footmanSlot in 0 ..< world.footmen.len:
    let footman {.cursor.} = world.footmen[footmanSlot]
    if footman.hp <= 0:
      continue
    var tile: NavTile
    if navTileAt(footman.position, tile, footman.team):
      occupied.add PathTile(
        layer: tile.layer.int32, x: tile.x.int32, z: tile.z.int32)
  for buildingSlot in 0 ..< world.buildings.len:
    let building {.cursor.} = world.buildings[buildingSlot]
    if building.kind != BarracksBuilding or building.rangedHall:
      continue
    for unit in 0 ..< waveSize:
      let start = building.spawn + scaledPlanar(
        WorldPoint(x: building.facing.z, z: -building.facing.x),
        int32(unit - waveSize div 2) * WorldScale
      )
      var tile: NavTile
      if not nearestNavTile(
        floorWorldTile(start.x, building.team) + mapTiles() div 2,
        floorWorldTile(start.z, building.team) + mapTiles() div 2,
        start.y, tile, occupied,
        reverseSearch = building.team == RedTeam
      ):
        continue
      occupied.add PathTile(
        layer: tile.layer.int32, x: tile.x.int32, z: tile.z.int32)
      let placed = worldPoint(pathPoint(tile.layer, tile.x, tile.z))
      var footman = Footman(
        id: world.nextFootmanId,
        siege: unit == regular, upgrades: min(30'i32, seconds div 450),
        kind: (if unit < melee: MeleeCreep else: RangedCreep),
        team: building.team, lane: building.lane,
        position: placed, facing: building.facing,
        body: bindBody(placed, building.facing, FootmanBodyRadius),
        hp: FootmanHp, state: Marching, animClip: runClip,
        animTicks: world.rng.below(ticks(1)),
        surfaceHint: placed.y, navLayer: tile.layer.int32)
      let enemy = Team(1 - building.team.ord)
      footman.empowered = lost[enemy][building.lane][footman.kind == RangedCreep]
      footman.mega = fallen[enemy] == 6
      footman.hp = footman.unitMaxHp
      inc world.nextFootmanId
      footman.advanceWaypoints()
      world.footmen.add footman
      when defined(replayEvents):
        world.lifecycleEvent(EntitySpawned, building.id, footman.id, Wave)

proc mapCoordinate*(value: int32): int32 =
  ## Converts one world coordinate to a clamped script map coordinate.
  int32(clamp(
    floorWorldTile(value) + mapTiles() div 2,
    0,
    mapTiles() - 1
  ))

proc mapCoordinate*(value: int32, observer: Team): int32 =
  ## Chooses mirrored cells at shared tile edges for opposite observers.
  int32(clamp(floorWorldTile(value, observer) + mapTiles() div 2,
    0, mapTiles() - 1))

proc heroBaseArea(hero: Hero): BaseArea =
  ## Reads the room beneath a hero without extending it beyond the map.
  if hero.navLayer != GroundLayer:
    return OutsideBase
  baseArea(
    floorWorldTile(hero.position.x, hero.team) + mapTiles() div 2,
    floorWorldTile(hero.position.z, hero.team) + mapTiles() div 2
  )

proc inOwnSpawn*(hero: Hero): bool =
  ## Checks whether a living hero is inside its team's spawn room.
  hero.hp > 0 and hero.state != Dying and hero.heroBaseArea ==
    (if hero.team == RedTeam: RedSpawn else: BlueSpawn)

proc canShop*(hero: Hero): bool =
  ## Dead heroes shop remotely; living heroes need their own keep or spawn.
  if hero.state == Dying:
    return true
  if hero.hp <= 0:
    return false
  let area = hero.heroBaseArea
  if hero.team == RedTeam:
    area in {RedKeep, RedSpawn}
  else:
    area in {BlueKeep, BlueSpawn}

proc heldItemCooldown(hero: Hero, item: Item, tick: int32): int32 =
  ## Reads the resource-family cooldown shared by all stacks of a potion.
  let spec = item.itemSpec
  if item == VeilPearl:
    max(0'i32, hero.pearlCooldownEnds - tick)
  elif item == Tidewalkers:
    max(0'i32, hero.tideCooldownEnds - tick)
  elif item == HearthMap:
    max(0'i32, hero.portalCooldownEnds - tick)
  elif spec.heal > 0:
    max(0'i32, hero.potionCooldownEnds[HealthRecovery] - tick)
  elif spec.restore > 0:
    max(0'i32, hero.potionCooldownEnds[ManaRecovery] - tick)
  else:
    0

proc itemCooldown*(hero: Hero, slot: int, tick: int32): int32 =
  ## Reads the remaining cooldown for an inventory slot, or zero if invalid.
  if slot >= 0 and slot < InventorySlots:
    hero.heldItemCooldown(hero.inventory[slot], tick)
  else:
    0

proc itemCooldowns*(hero: Hero, tick: int32): array[InventorySlots, int32] =
  ## Captures all inventory cooldowns for the HUD.
  for slot in 0 ..< InventorySlots:
    result[slot] = hero.itemCooldown(slot, tick)

proc rawWorldObjectCount(world: World): int =
  ## Returns the total number of stable script-addressable objects.
  world.forts.len + world.buildings.len + world.heroes.len + world.footmen.len

proc rawWorldObjectAt(world: World, index: int, value: var WorldObject): bool =
  ## Reads one object from the complete stable world enumeration.
  if index < 0:
    return false
  if index < world.forts.len:
    let fort = world.forts[index]
    value = WorldObject(
      id: fort.id,
      kind: FortObjectKind,
      class: -1,
      team: fort.team,
      position: fort.center,
      hp: fort.hp,
      maxHp: FortHp,
      alive: fort.hp > 0 and fortExposed(world, fort.team)
    )
    return true
  let buildingIndex = index - world.forts.len
  if buildingIndex < world.buildings.len:
    let tower {.cursor.} = world.buildings[buildingIndex]
    value = WorldObject(
      id: tower.id,
      kind: (if tower.fountain: FountainObjectKind
        elif tower.kind == TowerBuilding: TowerObjectKind
        else: BarracksObjectKind),
      class: -1,
      team: tower.team,
      position: tower.position,
      hp: tower.hp,
      maxHp: tower.maxHp,
      alive: buildingExposed(world, tower),
      facing: tower.facing,
      targetId: (if tower.hp > 0: tower.targetId else: 0)
    )
    return true
  let heroIndex = buildingIndex - world.buildings.len
  if heroIndex < world.heroes.len:
    let hero = world.heroes[heroIndex]
    value = WorldObject(
      id: hero.id,
      kind: HeroObjectKind,
      class: int32(hero.class.ord),
      team: hero.team,
      position: hero.position,
      hp: hero.hp,
      maxHp: hero.maxHp,
      alive: hero.state != Dying and hero.hp > 0,
      level: int32(hero.level),
      mana: hero.mana,
      maxMana: hero.maxMana,
      inventory: hero.inventory,
      itemCounts: hero.itemCounts,
      facing: hero.facing,
      velocity: hero.velocity,
      targetId:
        if hero.hp > 0 and hero.state != Dying: hero.attackObjectId
        else: 0
    )
    if value.alive:
      for effect in ControlEffect:
        value.controlTicks[effect] =
          max(if effect==StunControl:hero.hexState.airTicks else:0'i32,hero.controls[effect].ends-world.tick)
    return true
  let footmanIndex = heroIndex - world.heroes.len
  if footmanIndex < world.footmen.len:
    let footman {.cursor.} = world.footmen[footmanIndex]
    value = WorldObject(
      id: footman.id,
      kind: (if footman.ward: WardObjectKind elif footman.camp > 0: NeutralObjectKind else: FootmanObjectKind),
      class: (if footman.camp > 0: footman.campTier.int32 else: footman.kind.ord.int32),
      camp: footman.camp, leader: footman.leader,
      returning: world.returning(footman),
      team: footman.team,
      position: footman.position,
      hp: footman.hp,
      maxHp: footman.unitMaxHp,
      mana: (if footman.ward:0 else:footman.neutralCast.mana),
      maxMana: (if footman.ward:0 else:footman.creatureSpell.spellSpec.mana),
      alive: footman.state != Dying and footman.hp > 0,
      facing: footman.facing,
      velocity: footman.velocity,
      targetId:
        if footman.hp <= 0 or footman.state == Dying: 0
        elif footman.targetId != 0: footman.targetId
        elif footman.targetHeroId != 0: footman.targetHeroId
        elif footman.targetBuildingId != 0: footman.targetBuildingId
        elif footman.attackingFort: world.forts[enemyFort(footman.team)].id
        else: 0
    )
    if value.alive:
      for effect in ControlEffect:
        value.controlTicks[effect] =
          max(if effect==StunControl:footman.hexState.airTicks else:0'i32,footman.controls[effect].ends-world.tick)
    return true
  false

proc spellObservationKey(world: World, spell: SpellCast, team: Team):
    tuple[impact: int32, allied: bool, z, x: int32, ability: int,
      caster, target, started, ends, level: int32, heroLevel: int] =
  ## Orders warnings by urgency and team-relative geometry, independent of scans.
  let
    caster = world.heroIndex(spell.heroId)
    allied = caster >= 0 and world.heroes[caster].team == team
    direction = if team == RedTeam: 1'i32 else: -1'i32
  (spell.impact, allied, direction * spell.position.z,
    direction * spell.position.x, spell.ability.ord, spell.heroId,
    spell.targetId, spell.started, spell.ends, spell.level, spell.heroLevel)

proc freezeObservations*(world: World): bool =
  ## Captures one common observation frame and reports ownership to the caller.
  if world.observationsFrozen:
    return false
  world.observedObjects.setLen(rawWorldObjectCount(world))
  for i in 0 ..< world.observedObjects.len:
    discard rawWorldObjectAt(world, i, world.observedObjects[i])
  for team in Team:
    world.observedSpells[team] = world.casts
    world.observedSpells[team].sort(proc(first, second: SpellCast): int =
      ## Keeps the bounded warning scan identical in corresponding situations.
      cmp(world.spellObservationKey(first, team),
        world.spellObservationKey(second, team))
    )
  world.scriptObjectsTick = [-1'i32, -1]
  world.observationsFrozen = true
  true

proc thawObservations*(world: World) =
  ## Releases the temporary frame after every actor has made its decision.
  world.observationsFrozen = false
  world.observedObjects.setLen(0)
  for spells in world.observedSpells.mitems:
    spells.setLen(0)
  world.scriptObjectsTick = [-1'i32, -1]

iterator observedCasts*(world: World, team: Team): SpellCast =
  ## Reads the common decision frame, or live casts outside that phase.
  if world.observationsFrozen:
    for spell in world.observedSpells[team]:
      yield spell
  else:
    for spell in world.casts:
      yield spell

proc revealed*(world: World, team: Team, hero: Hero): bool =
  if hero.effects.untargetable(world.tick): return false
  let invisible = hero.effects.active(InvisibilityEffect, world.tick) and
    hero.effects[InvisibilityEffect].fadesAt <= world.tick
  hero.team == team or (world.visible(team, hero.position) and
    ((not hero.hasRuneBuff(Concealment) and not invisible) or world.detects(team, hero.position)))

proc objectVisibleTo(world: World, team: Team, value: WorldObject): bool =
  ## Returns whether one object is visible to a querying hero's team.
  if world.untargetable(value.id): return false
  let creep = world.footmanIndex(value.id)
  if creep >= 0 and value.faction != team.ord.int32 and
      world.footmen[creep].effects.invisible(world.tick) and
      not world.detects(team, value.position): return false
  if value.kind == HeroObjectKind:
    let index = world.heroIndex(value.id)
    if index >= 0: return world.revealed(team, world.heroes[index])
  value.faction == team.ord.int32 or visible(world, team, value.position)

proc scriptObjectKey(value: WorldObject, observer: Team):
    tuple[group, enemy: int, z, x, id: int32] =
  ## Keeps bounded scans stable under rotation and changes to storage order.
  let
    group =
      case value.kind
      of FortObjectKind: 0
      of TowerObjectKind, BarracksObjectKind, FountainObjectKind: 1
      of HeroObjectKind: 2
      else: 3
    direction = if observer == RedTeam: 1'i32 else: -1'i32
  (group, int(value.faction != observer.ord.int32), direction * value.position.z,
    direction * value.position.x, value.id)

proc ensureScriptObjects(world: World, heroId: int32): Team =
  ## Rebuilds the visible object list once per team decision frame.
  ## Every hero of a team sees the same list while observations are
  ## frozen, so one sort serves the whole team.
  let observer = heroIndex(world, heroId)
  if observer < 0:
    return
  let team = world.heroes[observer].team
  result = team
  if world.scriptObjectsTick[team] == world.tick and
      (world.observationsFrozen or world.scriptObjectsHeroId[team] == heroId):
    return
  world.scriptObjectCount[team] = 0
  var value: WorldObject
  let count =
    if world.observationsFrozen: world.observedObjects.len
    else: rawWorldObjectCount(world)
  for i in 0 ..< count:
    if world.observationsFrozen:
      value = world.observedObjects[i]
    elif not rawWorldObjectAt(world, i, value):
      continue
    if not objectVisibleTo(world, team, value) or
        (value.kind in [TowerObjectKind, BarracksObjectKind, FountainObjectKind, WardObjectKind] and value.hp <= 0):
      continue
    if world.scriptObjectCount[team] == world.scriptObjects[team].len:
      world.scriptObjects[team].add value
    else:
      world.scriptObjects[team][world.scriptObjectCount[team]] = value
    inc world.scriptObjectCount[team]
  world.scriptObjects[team].setLen(world.scriptObjectCount[team])
  world.scriptObjects[team].sort(proc(first, second: WorldObject): int =
    ## Orders observed identities in the querying team's coordinate frame.
    cmp(first.scriptObjectKey(team), second.scriptObjectKey(team))
  )
  world.scriptObjectsHeroId[team] = heroId
  world.scriptObjectsTick[team] = world.tick

proc worldObjectCount*(world: World, heroId: int32): int =
  ## Returns the number of objects visible to one hero script.
  if world.heroIndex(heroId) < 0:
    return 0
  let team = world.ensureScriptObjects(heroId)
  world.scriptObjectCount[team]

proc worldObjectAt*(
    world: World,
    heroId: int32,
    index: int,
    value: var WorldObject
): bool =
  ## Reads one object from a hero's stable visibility-filtered enumeration.
  if world.heroIndex(heroId) < 0:
    return false
  let team = world.ensureScriptObjects(heroId)
  if index < 0 or index >= world.scriptObjectCount[team]:
    return false
  value = world.scriptObjects[team][index]
  true

iterator scriptObjects*(world: World, heroId: int32): lent WorldObject =
  ## Borrows the existing visibility-filtered frame without copying objects.
  if world.heroIndex(heroId) >= 0:
    let team = world.ensureScriptObjects(heroId)
    for value in world.scriptObjects[team]:
      yield value

proc scriptObject*(
    world: World,
    heroId: int32,
    index: int,
    team: var Team
): ptr WorldObject =
  ## Returns one object of a hero's visibility-filtered enumeration where
  ## it sits, along with the hero's team, or nil. Nothing is copied, and
  ## the object stays put until the next decision frame rebuilds the
  ## enumeration, so read what is needed from it straight away.
  if world.heroIndex(heroId) < 0:
    return nil
  team = world.ensureScriptObjects(heroId)
  if index < 0 or index >= world.scriptObjectCount[team]:
    return nil
  world.scriptObjects[team][index].addr

proc worldObjectById*(
    world: World,
    heroId,
    id: int32,
    value: var WorldObject
): bool =
  ## Finds an identity in the decision frame, or live state outside decisions.
  let observer = world.heroIndex(heroId)
  if observer < 0:
    return false
  let
    team = world.heroes[observer].team
    count =
      if world.observationsFrozen: world.observedObjects.len
      else: rawWorldObjectCount(world)
  for i in 0 ..< count:
    var candidate: WorldObject
    if world.observationsFrozen:
      candidate = world.observedObjects[i]
    elif not rawWorldObjectAt(world, i, candidate):
      continue
    if candidate.id == id and world.objectVisibleTo(team, candidate):
      value = candidate
      return true
  false

proc heroById*(world: World, id: int32): Hero =
  ## Reads one hero by its script-visible object ID.
  let index = heroIndex(world, id)
  if index >= 0:
    result = world.heroes[index]
  else:
    result = Hero()

proc footmanById*(world: World, id: int32): Footman =
  ## Reads one footman by its script-visible object ID.
  let index = footmanIndex(world, id)
  if index >= 0:
    result = world.footmen[index]

proc navTileAt(position: WorldPoint, value: var NavTile, team: Team): bool =
  ## Finds the walkable layer tile closest to a world-space position.
  let
    worldX = floorWorldTile(position.x, team) + GridTiles div 2
    worldZ = floorWorldTile(position.z, team) + GridTiles div 2
  var bestHeight = int64.high
  for layerIndex, layer in layers:
    if layer.water:
      continue
    let
      x = worldX - layer.originX
      z = worldZ - layer.originZ
    if not isWalkable(layerIndex, x, z):
      continue
    let height = abs(
      int64(worldPoint(pathPoint(layerIndex, x, z)).y) -
      int64(position.y)
    )
    if not result or height < bestHeight:
      value = NavTile(layer: layerIndex, x: x, z: z)
      bestHeight = height
      result = true

proc nearestNavTile(
    mapX,
    mapY: int,
    referenceY: int32,
    value: var NavTile,
    excluded: seq[PathTile],
    reverseSearch: bool
): bool =
  ## Finds the closest open cell, breaking ties in the team's orientation.
  let direction = if reverseSearch: -1 else: 1
  var bestScore = int64.high
  for dz in -8 .. 8:
    for dx in -8 .. 8:
      let
        worldX = mapX + dx * direction
        worldZ = mapY + dz * direction
      if worldX < 0 or worldX >= mapTiles() or
          worldZ < 0 or worldZ >= mapTiles():
        continue
      for layerIndex, layer in layers:
        if layer.water:
          continue
        let
          x = worldX + mapOrigin() - layer.originX
          z = worldZ + mapOrigin() - layer.originZ
        if not navigationOpen(layerIndex, x, z):
          continue
        if PathTile(layer: layerIndex.int32, x: x.int32, z: z.int32) in excluded:
          continue
        let
          centerY = worldPoint(pathPoint(layerIndex, x, z)).y
          planar = int64(dx * dx + dz * dz)
          score = planar * int64(WorldScale) * 100 +
            abs(int64(centerY) - int64(referenceY))
        if score < bestScore:
          value = NavTile(layer: layerIndex, x: x, z: z)
          bestScore = score
          result = true

proc fillMovementPath(tiles: seq[PathTile], start: WorldPoint,
    path: var seq[PathTile]) {.measure.} =
  ## Fills farthest clear shortcuts, retaining the destination buffer.
  const Origin = int64(GridTiles div 2) * WorldScale
  fillSmoothPath(
    tiles,
    (int64(start.x) + Origin, int64(start.z) + Origin),
    WorldScale,
    path,
    navigationOpen
  )

proc navigationPath(world: World, query: PathQuery,
    tiles: var seq[PathTile]) {.measure.} =
  ## Searches Pathy terrain, reusing routes until occupancy changes.
  const MaxCachedPaths = 4096
  if world.pathCacheRevision != world.navigationRevision or
      world.pathCache.len >= MaxCachedPaths:
    world.pathCache.clear()
    world.pathCacheRevision = world.navigationRevision
  let key = PathCacheKey(
    startLayer: query.startLayer, startX: query.startX, startZ: query.startZ,
    finishLayer: query.finishLayer, finishX: query.finishX,
    finishZ: query.finishZ, tieOrder: query.tieOrder)
  when not defined(gotaNoPathCache):
    world.pathCache.withValue(key, cached):
      tiles = cached[]
      return
  var terrainQuery = query
  terrainQuery.acceleration = LandmarkSearch
  discard fillTilePath(terrainQuery, tiles)
  world.pathCache[key] = tiles

proc followCreepPath(world: World, footman: var Footman,
    goal: WorldPoint) {.measure.} =
  ## Follows a cached route and throttles changed chase goals and failed searches.
  if footman.controls[RootControl].ends > world.tick:
    return
  let
    changed = floorWorldTile(goal.x, footman.team) !=
      floorWorldTile(footman.moveGoal.x, footman.team) or
      floorWorldTile(goal.z, footman.team) !=
      floorWorldTile(footman.moveGoal.z, footman.team) or
      goal.y != footman.moveGoal.y
    invalid = footman.moveRevision != world.navigationRevision
    finished = footman.movePathIndex >= footman.movePath.len
  if invalid or ((changed or finished) and world.tick >= footman.nextPathTick):
    footman.moveGoal = goal
    footman.moveRevision = world.navigationRevision
    footman.movePathIndex = 0
    footman.movePath.setLen(0)
    footman.nextPathTick = world.tick + FailedPathTicks
    var first, last: NavTile
    if navTileAt(footman.position, first, footman.team) and nearestNavTile(
      int(mapCoordinate(goal.x, footman.team)),
      int(mapCoordinate(goal.z, footman.team)), goal.y, last,
      reverseSearch = footman.team == RedTeam
    ):
      world.navigationPath(PathQuery(
        startLayer: first.layer, startX: first.x, startZ: first.z,
        finishLayer: last.layer, finishX: last.x, finishZ: last.z,
        tieOrder: (if footman.team == RedTeam: ReverseTies else: ForwardTies),
        walkable: navigationOpen), navigationTiles)
      fillMovementPath(
        navigationTiles,
        footman.position,
        footman.movePath
      )
      # The first tile is the search origin, not a movement destination.
      if footman.movePath.len > 1:
        footman.movePathIndex = 1
      if footman.movePath.len > 0:
        footman.nextPathTick = world.tick + ChasePathTicks
  while footman.movePathIndex < footman.movePath.len:
    let
      tile = footman.movePath[footman.movePathIndex]
      point = worldPoint(pathPoint(int(tile.layer), int(tile.x), int(tile.z)))
    if not navigationOpen(int(tile.layer), int(tile.x), int(tile.z)):
      footman.moveRevision = -1
      return
    var reached = within(footman.position, point, PathPointRadius)
    if reached and footman.movePathIndex < footman.movePath.high:
      let
        next = footman.movePath[footman.movePathIndex + 1]
        nextPoint = worldPoint(pathPoint(int(next.layer), int(next.x), int(next.z)))
      reached = navigationLineClear(
        footman.position, nextPoint, footman.navLayer, next.layer, footman.team)
    if reached:
      inc footman.movePathIndex
    else:
      let before = footman.position
      footman.tryMove(point - footman.position, tile.layer)
      if within(before, footman.position, 100):
        inc footman.stuckTicks
        if footman.stuckTicks >= ticks(1):
          footman.moveRevision = -1
          footman.stuckTicks = 0
      else:
        footman.stuckTicks = 0
      return

proc setHeroDestination(
    hero: Hero,
    mapX,
    mapY: int,
    referenceY: int32,
    offset = FixedVec2Zero
): bool {.measure.} =
  ## Computes and stores a server-side path for one hero destination.
  let
    targetX = clamp(mapX, 0, mapTiles() - 1)
    targetY = clamp(mapY, 0, mapTiles() - 1)
  if hero.moveRevision == navigationWorld.navigationRevision and
      hero.hasMoveTarget and hero.moveTileX == targetX and
      hero.moveTileY == targetY and hero.moveOffset == offset and
      hero.movePathIndex < hero.movePath.len:
    return true
  var
    startTile: NavTile
    finishTile: NavTile
  if not navTileAt(hero.position, startTile, hero.team) or
      not nearestNavTile(targetX, targetY, referenceY, finishTile,
        reverseSearch = hero.team == RedTeam):
    return false
  navigationWorld.navigationPath(PathQuery(
    startLayer: startTile.layer,
    startX: startTile.x,
    startZ: startTile.z,
    finishLayer: finishTile.layer,
    finishX: finishTile.x,
    finishZ: finishTile.z,
    tieOrder: (if hero.team == RedTeam: ReverseTies else: ForwardTies),
    walkable: navigationOpen
  ), navigationTiles)
  if navigationTiles.len == 0:
    return false
  fillMovementPath(
    navigationTiles,
    hero.position,
    movementTiles
  )
  if movementTiles.len == 0:
    return false
  hero.movePath.setLen(movementTiles.len)
  hero.movePathLayers.setLen(movementTiles.len)
  for i, tile in movementTiles:
    hero.movePath[i] = worldPoint(pathPoint(
      int(tile.layer),
      int(tile.x),
      int(tile.z)
    ))
    hero.movePathLayers[i] = tile.layer
  if offset != FixedVec2Zero:
    let center = hero.movePath[^1]
    if mapCoordinate(center.x) == targetX and mapCoordinate(center.z) == targetY:
      var target = center
      target.x += tilesToWorld(offset.x, WorldScale)
      target.z += tilesToWorld(offset.y, WorldScale)
      target.y = fixedSurfaceHeightNear(target, referenceY, hero.team)
      let layer = hero.movePathLayers[^1]
      if not navigationLineClear(center, target, layer, layer, hero.team):
        return false
      hero.movePath.add target
      hero.movePathLayers.add layer
  hero.moveOffset = offset
  hero.moveRevision = navigationWorld.navigationRevision
  # Replanning must not send the hero back to its starting tile's center.
  hero.movePathIndex = if movementTiles.len > 1: 1 else: 0
  hero.moveTileX = targetX
  hero.moveTileY = targetY
  hero.hasMoveTarget = true
  true

proc stopHeroPath(hero: Hero) =
  ## Drops the finished chase so a hero can acquire nearby creeps again.
  hero.hasMoveTarget = false
  hero.movePath.setLen(0)
  hero.movePathLayers.setLen(0)
  hero.movePathIndex = 0

proc clearHeroOrders(hero: Hero) =
  ## Cancels the explicit order and its bounded sequence of follow-up commands.
  hero.hasOrder = false
  hero.ranger.manualArrowTarget = 0
  hero.queuedOrders.setLen(0)

proc followHeroPath(hero: Hero): bool =
  ## Advances a hero along its current server-generated path.
  if hero.controls[RootControl].ends > navigationWorld.tick:
    return false
  if hero.hasMoveTarget and hero.moveRevision != navigationWorld.navigationRevision:
    if not hero.setHeroDestination(
        hero.moveTileX, hero.moveTileY, hero.position.y, hero.moveOffset):
      hero.stopHeroPath()
      return false
  while hero.movePathIndex < hero.movePath.len:
    let waypoint = hero.movePath[hero.movePathIndex]
    let offset = WorldPoint(
      x: waypoint.x - hero.position.x,
      z: waypoint.z - hero.position.z
    )
    let radius =
      if hero.movePathIndex == hero.movePath.high and
          hero.moveOffset != FixedVec2Zero:
        100'i32
      else:
        PathPointRadius
    var reached = within(hero.position, waypoint, radius)
    if reached and hero.movePathIndex < hero.movePath.high:
      let
        next = hero.movePathIndex + 1
        layer =
          if next < hero.movePathLayers.len: hero.movePathLayers[next]
          else: hero.navLayer
      reached = navigationLineClear(
        hero.position, hero.movePath[next], hero.navLayer, layer, hero.team)
    if not reached:
      let destLayer =
        if hero.movePathIndex < hero.movePathLayers.len:
          hero.movePathLayers[hero.movePathIndex]
        else:
          hero.navLayer
      let before = hero.position
      hero.tryMove(offset, destLayer)
      if within(before, hero.position, 100):
        inc hero.stuckTicks
        if hero.stuckTicks >= ticks(1):
          hero.moveRevision = -1
          hero.stuckTicks = 0
      else:
        hero.stuckTicks = 0
      return true
    inc hero.movePathIndex
  hero.hasMoveTarget = false
  false

proc portalDuration*(hero: Hero): int32 =
  ## Tower starts are stored one-based so a cast on tick zero is valid.
  if hero.portalTowerId > 0 and hero.lastTowerPortal > 0:
    hero.portalEnds - (hero.lastTowerPortal - 1)
  else:
    PortalChannelTicks

proc interruptPortal(world: World, hero: Hero) =
  ## Interrupting a channel preserves the cooldown set at cast start.
  if hero.portalEnds == 0:
    return
  hero.portalEnds = 0
  when defined(replayEvents):
    world.lifecycleEvent(PortalInterrupted, hero.id, hero.portalTowerId,
      ItemEffect)
  hero.portalTowerId = 0

proc applyControl*(
    world: World,
    targetId: int32,
    effect: ControlEffect,
    duration: int32,
    source = 0'i32,
    ability = -1'i32,
    cause = AbilityEffect
) =
  ## Applies control to living units, keeping the later expiration on refresh.
  if world.untargetable(targetId): return
  if effect == NoControl or duration <= 0:
    return
  template affect(unit: untyped) =
    ## Applies the same timer and event rules to either unit representation.
    if unit.hp <= 0 or unit.state == Dying: return
    if cause == AbilityEffect and ability in 0'i32 .. Ability.high.ord.int32 and
        world.spellBlocked(unit.id,Ability(ability)): return
    let before = unit.controls[effect].ends
    if world.tick + duration <= before:
      return
    unit.controls[effect] = ControlTimer(
      started: world.tick, ends: world.tick + duration)
    if effect == StunControl:
      unit.swingTicks = -1
    when defined(replayEvents):
      let kind = case effect
        of StunControl: Stunned
        of SilenceControl: Silenced
        of RootControl: Rooted
        of NoControl: Stunned
      world.emit GameEvent(
        kind: kind, actor: world.eventEntity(source),
        target: world.eventEntity(targetId), cause: cause,
        detail: ability, requested: duration, amount: duration,
        before: before, after: unit.controls[effect].ends, related: -1
      )
  let hero = world.heroById(targetId)
  if hero.id != 0:
    affect(hero)
    if effect in {StunControl, RootControl}:
      world.interruptPortal(hero)
    return
  let creep = world.footmanIndex(targetId)
  if creep >= 0 and not world.spellExcluded(world.footmen[creep]):
    affect(world.footmen[creep])

proc heroActionError(world: World, hero: Hero, movement = false): ActionError =
  ## Rejects commands that a channel or active control effect prevents.
  if hero.hp <= 0 or hero.state == Dying:
    return ActionNotAlive
  if hero.effects.disabled(world.tick) or hero.forcedMotion.ends > world.tick: return ActionStunned
  if hero.hexState.airTicks>0:return ActionStunned
  if hero.hexState.ticks>0 and not movement:return ActionSilenced
  if hero.guardian.tauntTicks>0:return ActionTaunted
  if hero.portalEnds > 0:
    return ActionChanneling
  if hero.controls[StunControl].ends > world.tick:
    return ActionStunned
  if movement and hero.controls[RootControl].ends > world.tick:
    return ActionRooted

proc portalHome*(hero: Hero): WorldPoint =
  ## Returns the home scroll destination, with a tower-side test-room spot.
  when defined(gotaTestRoom):
    WorldPoint(x: 9 * WorldScale, z: -8 * WorldScale)
  else:
    hero.spawnPosition

proc portalLanding*(
  world: World,
  team: Team,
  aim: WorldPoint,
  destination: var WorldPoint,
  towerId: var int32,
  anchorId = 0'i32
): bool =
  ## Allows own spawn landings or visible open ground near allied towers.
  navigationWorld = world
  let
    homeArea = if team == RedTeam: RedSpawn else: BlueSpawn
    aimX = mapCoordinate(aim.x).int
    aimZ = mapCoordinate(aim.z).int
    homeLanding =
      when defined(gotaTestRoom):
        within(aim, portalHome(Hero()), WorldScale)
      else:
        baseArea(aimX, aimZ) == homeArea
  if homeLanding and anchorId in [0'i32, SpawnPortalAnchor]:
    if navigationOpen(GroundLayer, aimX, aimZ) and
      inWalkMargin(toPlanar(aim)):
        destination = aim
        discard layerFixedHeight(GroundLayer, destination, destination.y, team)
        towerId = SpawnPortalAnchor
        return true
    return false
  if anchorId == SpawnPortalAnchor:
    return false
  let orientation = if team == RedTeam: -1'i64 else: 1'i64
  var best = (int64.high, int64.high, int64.high,
    int64.high, int64.high, int64.high)
  for towerSlot in 0 ..< world.buildings.len:
    let tower {.cursor.} = world.buildings[towerSlot]
    if tower.kind != TowerBuilding or tower.team != team or tower.hp <= 0 or
      (anchorId != 0 and tower.id != anchorId):
        continue
    let
      range = PortalLandingRadius
      radius = int((range + WorldScale - 1) div WorldScale)
      centerX = floorWorldTile(tower.position.x, team) + GridTiles div 2
      centerZ = floorWorldTile(tower.position.z, team) + GridTiles div 2
    for layerIndex, layer in layers:
      if layer.water:
        continue
      for z in max(0, centerZ - layer.originZ - radius) ..
        min(layer.depth - 1, centerZ - layer.originZ + radius):
          for x in max(0, centerX - layer.originX - radius) ..
            min(layer.width - 1, centerX - layer.originX + radius):
              if not navigationOpen(layerIndex, x, z):
                continue
              var point = worldPoint(pathPoint(layerIndex, x, z))
              if floorWorldTile(point.x, team) == floorWorldTile(aim.x, team) and
                floorWorldTile(point.z, team) == floorWorldTile(aim.z, team):
                  point.x = aim.x
                  point.z = aim.z
                  discard layerFixedHeight(layerIndex, point, point.y, team)
              if not within(point, tower.position, range) or
                not world.visible(team, point) or not inWalkMargin(toPlanar(point)):
                  continue
              let rank = (
                distanceSquared(point, aim),
                int64(point.z) * orientation,
                int64(point.x) * orientation,
                int64(point.y),
                int64(tower.position.z) * orientation,
                int64(tower.position.x) * orientation
              )
              if rank < best:
                destination = point
                towerId = tower.id
                best = rank
                result = true

proc applyWalkTo*(world: World, heroId, mapX, mapY: int32,
    offset = FixedVec2Zero
): bool =
  ## Applies one hero walk command using server-side pathfinding.
  if world.phase == Drafting:
    return world.finishAction(
      heroId, ActionWalkTo, 0, mapX, mapY, ActionDrafting, offset
    )
  if not offset.validTileOffset:
    return false
  navigationWorld = world
  let index = heroIndex(world, heroId)
  if index < 0 or world.heroes[index].state == Dying:
    return world.finishAction(
      heroId,
      ActionWalkTo,
      0,
      mapX,
      mapY,
      ActionNotAlive,
      offset
    )
  let error = world.heroActionError(world.heroes[index], movement = true)
  if error != NoActionError:
    return world.finishAction(heroId, ActionWalkTo, 0, mapX, mapY, error, offset)
  world.heroes[index].attackObjectId = 0
  world.heroes[index].attackMoving = false
  world.heroes[index].targetFootmanId = 0
  world.heroes[index].targetHeroId = 0
  world.heroes[index].targetBuildingId = 0
  world.heroes[index].attackingFort = false
  let accepted = setHeroDestination(
    world.heroes[index],
    int(mapX),
    int(mapY),
    world.heroes[index].position.y,
    offset
  )
  if accepted:
    world.heroes[index].ranger.manualArrowTarget = 0
    world.heroes[index].hasQueuedCast = false
    world.heroes[index].castPoseUntil = 0
    world.heroes[index].queuedOrders.setLen(0)
    world.heroes[index].hasOrder = true
    world.heroes[index].activeOrder = HeroOrder(
      kind: ActionWalkTo, first: mapX, second: mapY, offset: offset)
  world.finishAction(
    heroId,
    ActionWalkTo,
    0,
    mapX,
    mapY,
    (if accepted: NoActionError else: ActionNoRoute),
    offset
  )

proc applyAttackMove*(world: World, heroId, mapX, mapY: int32,
    offset = FixedVec2Zero
): bool =
  ## Walks toward a map tile and attacks enemies found along the way.
  if world.phase == Drafting:
    return world.finishAction(
      heroId, ActionAttackMove, 0, mapX, mapY, ActionDrafting, offset
    )
  if not offset.validTileOffset:
    return false
  navigationWorld = world
  let index = heroIndex(world, heroId)
  if index < 0 or world.heroes[index].state == Dying:
    return world.finishAction(
      heroId,
      ActionAttackMove,
      0,
      mapX,
      mapY,
      ActionNotAlive,
      offset
    )
  let error = world.heroActionError(world.heroes[index], movement = true)
  if error != NoActionError:
    return world.finishAction(
      heroId, ActionAttackMove, 0, mapX, mapY, error, offset
    )
  world.heroes[index].attackObjectId = 0
  world.heroes[index].attackMoving = true
  world.heroes[index].targetFootmanId = 0
  world.heroes[index].targetHeroId = 0
  world.heroes[index].targetBuildingId = 0
  world.heroes[index].attackingFort = false
  let accepted = setHeroDestination(
    world.heroes[index],
    int(mapX),
    int(mapY),
    world.heroes[index].position.y,
    offset
  )
  if accepted:
    world.heroes[index].ranger.manualArrowTarget = 0
    world.heroes[index].hasQueuedCast = false
    world.heroes[index].castPoseUntil = 0
    world.heroes[index].queuedOrders.setLen(0)
    world.heroes[index].hasOrder = true
    world.heroes[index].activeOrder = HeroOrder(
      kind: ActionAttackMove, first: mapX, second: mapY, offset: offset)
  world.finishAction(
    heroId,
    ActionAttackMove,
    0,
    mapX,
    mapY,
    (if accepted: NoActionError else: ActionNoRoute),
    offset
  )

proc canDeny*(world: World, hero: Hero, targetId: int32): bool =
  ## Allows exposed tower denies below 10%, lane-creep denies below half HP and afflicted hero denies below 25%.
  if hero == nil or targetId == 0:
    return false
  let ally=world.heroIndex(targetId)
  if ally>=0:
    let unit=world.heroes[ally]
    return unit.id!=hero.id and unit.team==hero.team and unit.hp>0 and
      unit.state!=Dying and unit.venom.strikeTicks>0 and
      (int64(unit.hp)*10000-unit.damageRemainder)*4<int64(unit.maxHp)*10000
  let building = world.buildingIndex(targetId)
  if building >= 0:
    let tower = world.buildings[building]
    return tower.team == hero.team and tower.kind == TowerBuilding and
      tower.hp > 0 and tower.hp.int64 * 10 < tower.maxHp and world.buildingExposed(tower)
  let index = world.footmanIndex(targetId)
  if index < 0:
    return false
  let creep {.cursor.} = world.footmen[index]
  creep.camp == 0 and creep.team == hero.team and
    creep.hp > 0 and creep.state != Dying and
    creep.hp.int64 * 2 < creep.unitMaxHp.int64

proc isEnemyTarget(world: World, hero: Hero, targetId: int32): bool =
  ## Returns whether `targetId` is a living enemy the hero can chase.
  if targetId == 0:
    return false
  let footman = footmanIndex(world, targetId)
  if footman >= 0:
    let other {.cursor.} = world.footmen[footman]
    return world.hostile(other, hero.team, engageResting = true)
  let otherHero = heroIndex(world, targetId)
  if otherHero >= 0:
    let other = world.heroes[otherHero]
    return other.team != hero.team and other.hp > 0 and other.state != Dying
  let tower = buildingIndex(world, targetId)
  if tower >= 0:
    let other {.cursor.} = world.buildings[tower]
    return other.team != hero.team and other.hp > 0
  for fort in world.forts:
    if fort.id == targetId:
      return fort.team != hero.team and fort.hp > 0
  false

proc isAttackTarget*(world: World, hero: Hero, targetId: int32): bool =
  ## Accepts hostile targets or a deliberately selected, eligible deny.
  if world.untargetable(targetId): return false
  world.isEnemyTarget(hero, targetId) or world.canDeny(hero, targetId)

proc applyAttackTarget*(world: World, heroId, targetId: int32): bool =
  ## Applies one hero attack command after validating its target.
  if world.phase == Drafting:
    return world.finishAction(
      heroId, ActionAttackTarget, 0, targetId, 0, ActionDrafting
    )
  navigationWorld = world
  let index = heroIndex(world, heroId)
  if index < 0 or world.heroes[index].state == Dying:
    return world.finishAction(
      heroId,
      ActionAttackTarget,
      0,
      targetId,
      0,
      ActionNotAlive
    )
  let error = world.heroActionError(world.heroes[index])
  if error != NoActionError:
    return world.finishAction(heroId, ActionAttackTarget, 0, targetId, 0, error)
  if targetId == 0:
    world.heroes[index].ranger.manualArrowTarget = 0
    world.heroes[index].queuedOrders.setLen(0)
    world.heroes[index].hasOrder = false
    world.heroes[index].hasQueuedCast = false
    world.heroes[index].castPoseUntil = 0
    world.heroes[index].attackObjectId = 0
    world.heroes[index].attackMoving = false
    return world.finishAction(
      heroId,
      ActionAttackTarget,
      0,
      targetId,
      0,
      NoActionError
    )
  if not world.isAttackTarget(world.heroes[index], targetId):
    return world.finishAction(
      heroId,
      ActionAttackTarget,
      0,
      targetId,
      0,
      ActionTargetUnavailable
    )
  world.heroes[index].ranger.manualArrowTarget = 0
  world.heroes[index].hasQueuedCast = false
  world.heroes[index].castPoseUntil = 0
  world.heroes[index].attackMoving = false
  if world.heroes[index].attackObjectId != targetId:
    world.heroes[index].hasMoveTarget = false
  world.heroes[index].attackObjectId = targetId
  world.heroes[index].queuedOrders.setLen(0)
  world.heroes[index].hasOrder = true
  world.heroes[index].activeOrder = HeroOrder(
    kind: ActionAttackTarget, first: targetId)
  world.finishAction(heroId, ActionAttackTarget, 0, targetId, 0, NoActionError)

proc executeHeroOrder(world: World, hero: Hero, order: HeroOrder): bool =
  ## Starts a queued order on the next-tick hero without recording another input.
  hero.lastActionError = world.heroActionError(
    hero, movement = order.kind != ActionAttackTarget)
  if hero.lastActionError != NoActionError:
    return false
  hero.ranger.manualArrowTarget = 0
  if order.kind == ActionAttackTarget:
    if not world.isAttackTarget(hero, order.first):
      hero.lastActionError = ActionTargetUnavailable
      return false
    hero.stopHeroPath()
    hero.attackObjectId = order.first
    hero.attackMoving = false
  else:
    if not hero.setHeroDestination(order.first.int, order.second.int,
        hero.position.y, order.offset):
      hero.lastActionError = ActionNoRoute
      return false
    hero.attackObjectId = 0
    hero.attackMoving = order.kind == ActionAttackMove
  hero.targetFootmanId = 0
  hero.targetHeroId = 0
  hero.targetBuildingId = 0
  hero.attackingFort = false
  hero.hasQueuedCast = false
  hero.castPoseUntil = 0
  hero.hasOrder = true
  hero.activeOrder = order
  true

proc appendHeroOrder(world: World, heroId: int32, kind: uint8,
    order: HeroOrder): bool =
  ## Appends an explicit order, or starts it immediately when no order is active.
  let hero = world.heroById(heroId)
  var error = NoActionError
  if world.phase == Drafting:
    error = ActionDrafting
  elif world.gameOver:
    error = ActionMatchEnded
  elif hero.id == 0 or hero.hp <= 0 or hero.state == Dying:
    error = ActionNotAlive
  elif not order.offset.validTileOffset:
    error = ActionInvalidPoint
  elif order.kind == ActionAttackTarget and
      not world.isAttackTarget(hero, order.first):
    error = ActionTargetUnavailable
  elif order.kind != ActionAttackTarget and
      (order.first < 0 or order.first >= mapTiles().int32 or
      order.second < 0 or order.second >= mapTiles().int32):
    error = ActionInvalidPoint
  if error != NoActionError:
    return world.finishAction(heroId, kind, 0, order.first, order.second,
      error, order.offset)
  if hero.queuedOrders.len >= MaxHeroOrders:
    return false
  if not hero.hasOrder and hero.queuedOrders.len == 0 and
      not hero.hasQueuedCast and hero.castPoseUntil <= world.tick and
      hero.portalEnds == 0 and
      hero.controls[StunControl].ends <= world.tick and
      hero.controls[RootControl].ends <= world.tick:
    navigationWorld = world
    discard world.executeHeroOrder(hero, order)
    return world.finishAction(heroId, kind, 0, order.first, order.second,
      hero.lastActionError, order.offset)
  hero.queuedOrders.add order
  world.finishAction(heroId, kind, 0, order.first, order.second,
    NoActionError, order.offset)

proc applyQueuedWalkTo*(world: World, heroId, mapX, mapY: int32,
    offset = FixedVec2Zero): bool =
  ## Appends movement after the hero's current and previously queued orders.
  world.appendHeroOrder(heroId, ActionQueueWalkTo, HeroOrder(
    kind: ActionWalkTo, first: mapX, second: mapY, offset: offset))

proc applyQueuedAttackMove*(world: World, heroId, mapX, mapY: int32,
    offset = FixedVec2Zero): bool =
  ## Appends an attack-move destination without interrupting the current order.
  world.appendHeroOrder(heroId, ActionQueueAttackMove, HeroOrder(
    kind: ActionAttackMove, first: mapX, second: mapY, offset: offset))

proc applyQueuedAttackTarget*(world: World, heroId, targetId: int32): bool =
  ## Appends one explicit enemy attack or eligible allied creep deny.
  world.appendHeroOrder(heroId, ActionQueueAttackTarget, HeroOrder(
    kind: ActionAttackTarget, first: targetId))

proc advanceHeroOrders(world: World, hero: Hero) =
  ## Skips expired targets and starts the next order after the current one ends.
  if hero.hasOrder or hero.hasQueuedCast or world.heroCastTicks(hero) > 0 or
      hero.portalEnds > 0 or hero.controls[RootControl].ends > world.tick:
    return
  while hero.queuedOrders.len > 0:
    let order = hero.queuedOrders[0]
    hero.queuedOrders.delete(0)
    if world.executeHeroOrder(hero, order):
      return

type PurchasePlan = object
  product: Item
  cost: int32
  slot: int
  spent: set[0 .. InventorySlots - 1]
  attribute: PrimaryAttribute

proc purchasePlan(hero: Hero, item: Item): PurchasePlan =
  ## A final component auto-combines even with six occupied slots. Buying
  ## an upgrade directly spends only the price of missing components.
  result = PurchasePlan(product: item, cost: item.itemSpec.cost,
    slot: hero.inventory.find(NoItem))
  if item.itemSpec.kind == Consumable:
    let stack = hero.inventory.find(item)
    if stack >= 0: result.slot = stack
    return
  # The immunity item retains direct checkout with credit for held parts.
  if item == VeilPearl:
    for part in [Copperweave, Inkwing]:
      let slot = hero.inventory.find(part)
      if slot >= 0:
        result.spent.incl slot
        result.cost -= part.itemSpec.cost
        result.slot = slot
    return
  for recipe in Recipes:
    let direct = item == recipe.product
    if not direct and item notin recipe.parts: continue
    if recipe.product == PrismStriders and PrismStriders in hero.inventory:
      continue
    var plan = PurchasePlan(product: recipe.product, slot: -1,
      cost: recipe.product.itemSpec.cost)
    for part in recipe.parts:
      if part == NoItem or part == item: continue
      let slot = hero.inventory.find(part)
      if slot < 0: continue
      plan.spent.incl slot
      plan.cost -= part.itemSpec.cost
      if plan.slot < 0: plan.slot = slot
    if plan.slot < 0: continue
    if recipe.product == PrismStriders:
      plan.attribute = case recipe.parts[1]
        of Leafstep: AgilityAttribute
        of Inkwing: IntellectAttribute
        else: StrengthAttribute
      if direct and recipe.parts[1] notin hero.inventory:
        plan.attribute = StrengthAttribute
    if direct:
      if plan.cost < result.cost: result = plan
    elif plan.cost == result.cost:
      return plan

proc purchasePrice*(hero: Hero, item: Item): int32 =
  hero.purchasePlan(item).cost

proc purchaseError(world: World, heroId, itemId: int32): ActionError =
  ## Returns the first failing purchase check without allocating a string.
  if world.phase == Drafting:
    return ActionDrafting
  let index = heroIndex(world, heroId)
  if index < 0:
    return ActionNotAlive
  if world.gameOver:
    return ActionMatchEnded
  let item = itemFromId(itemId)
  if item == NoItem:
    return ActionUnknownItem
  let buyer = world.heroes[index]
  let courier = world.couriers[buyer.team]
  if courier.cargo != NoItem and (courier.recipient == heroId or not buyer.canShop):
    return ActionCourierBusy
  if buyer.hp <= 0 and buyer.state != Dying: return ActionNotAlive
  let
    hero = world.heroes[index]
    plan = hero.purchasePlan(item)
  if hero.gold < plan.cost: return ActionInsufficientGold
  if item in {PrismStriders, RiverFlask, VeilPearl} and item in hero.inventory: return ActionAlreadyEquipped
  if plan.slot < 0: return ActionInventoryFull
  if item.itemSpec.kind == Consumable and hero.itemCounts[plan.slot] >= MaxItemStack:
    return ActionStackFull
  NoActionError

proc purchaseReason*(world: World, heroId, itemId: int32): string =
  ## Formats the same purchase validator for the shop UI.
  world.purchaseError(heroId, itemId).actionErrorMessage()

proc respawnTicks*(hero: Hero): int32 =
  ## Time dead includes the death animation.
  if hero.state != Dying: return 0
  let duration = if hero.reviving: ticks(5) else: ticks(4 * max(1, hero.level))
  int32(clamp(duration.int64 - hero.deathTicks, 0'i64, int32.high.int64))

proc buybackPrice*(world: World, heroId: int32): int32 =
  ## Returns this dead hero's gold price, or zero when buyback is unavailable.
  if world.phase == Drafting:
    return 0
  let index = world.heroIndex(heroId)
  if index < 0 or world.heroes[index].state != Dying or world.gameOver:
    return 0
  let hero = world.heroes[index]
  if hero.reviving or hero.buybackReady > world.tick: return 0
  let minutes = max(0'i32, world.battleTick) div ticks(60)
  let nominal = 100 + 3 * hero.level * hero.level div 2 + 15 * minutes
  min(3000, (nominal div 50 + 1) * 50).int32

proc buybackError(world: World, heroId: int32): ActionError =
  ## Validates a buyback without changing the hero or spending gold.
  if world.phase == Drafting:
    return ActionDrafting
  let index = world.heroIndex(heroId)
  if index < 0:
    return ActionTargetUnavailable
  if world.gameOver:
    return ActionMatchEnded
  if world.heroes[index].state != Dying:
    return ActionNotDead
  if world.heroes[index].reviving or world.heroes[index].buybackReady > world.tick: return ActionCooldown
  if world.heroes[index].gold < world.buybackPrice(heroId):
    return ActionInsufficientGold
  NoActionError

proc buybackReason*(world: World, heroId: int32): string =
  ## Formats the shared buyback validator for the HUD.
  world.buybackError(heroId).actionErrorMessage()

proc receiveItem(world: World, hero: Hero, item: Item, slot: int, attribute: PrimaryAttribute) =
  hero.inventory[slot] = item
  inc hero.itemCounts[slot]
  if item == PrismStriders: hero.prismAttribute = attribute
  if item == RiverFlask: hero.river.charges = 3
  when defined(replayEvents):
    world.valueEvent(ItemPurchased, hero.id, hero.id, EquipmentChange,
      item.ord.int32, hero.itemCounts[slot] - 1, hero.itemCounts[slot], 1)

proc applyBuyItem*(world: World, heroId, itemId: int32): bool =
  ## Spends gold to put one validated shop item into a hero inventory.
  let error = world.purchaseError(heroId, itemId)
  if error != NoActionError:
    return world.finishAction(heroId, ActionBuyItem, 0, itemId, 0, error)
  let
    hero = world.heroes[world.heroIndex(heroId)]
    item = itemFromId(itemId)
    plan = hero.purchasePlan(item)
  for part in plan.spent:
    when defined(replayEvents):
      world.valueEvent(ItemConsumed, heroId, heroId, EquipmentChange,
        hero.inventory[part].ord.int32, hero.itemCounts[part], 0, -1)
    hero.inventory[part] = NoItem
    hero.itemCounts[part] = 0
  if hero.canShop:
    world.receiveItem(hero, plan.product, plan.slot, plan.attribute)
  else:
    world.couriers[hero.team] = Courier(recipient: hero.id, cargo: plan.product,
      attribute: plan.attribute, position: hero.spawnPosition)
  when defined(replayEvents):
    let beforeGold = hero.gold
  hero.gold -= plan.cost
  hero.reliableGold = min(hero.reliableGold, hero.gold)
  when defined(replayEvents):
    world.valueEvent(GoldSpent, heroId, heroId, EquipmentChange, itemId,
      beforeGold, hero.gold, -plan.cost)
  hero.refreshHeroStats(world, EquipmentChange, itemId)
  world.finishAction(heroId, ActionBuyItem, 0, itemId, 0, NoActionError)

proc updateCouriers(world: World) =
  for team, courier in world.couriers.mpairs:
    if courier.cargo == NoItem or courier.ready > world.tick: continue
    let buyer = world.heroById(courier.recipient)
    if buyer.id == 0: continue
    for enemy in world.heroes:
      if enemy.team != team and enemy.hp > 0 and
          within(enemy.position, courier.position, WorldScale):
        courier.position = buyer.spawnPosition
        courier.ready = world.tick + ticks(180)
        break
    if courier.ready > world.tick: continue
    let destination = if buyer.hp > 0: buyer.position else: buyer.spawnPosition
    if not within(courier.position, destination, WorldScale):
      courier.position = courier.position + scaledPlanar(destination - courier.position, referenceStep(350))
      continue
    var slot = buyer.inventory.find(NoItem)
    if courier.cargo.itemSpec.kind == Consumable:
      let stack = buyer.inventory.find(courier.cargo)
      if stack >= 0: slot = stack
    if slot < 0: continue
    world.receiveItem(buyer, courier.cargo, slot, courier.attribute)
    buyer.refreshHeroStats(world, EquipmentChange, courier.cargo.ord.int32)
    courier = Courier()

proc sellError(world: World, heroId, slot: int32): ActionError =
  ## All gates precede any inventory, stat or gold mutation.
  if world.phase == Drafting: return ActionDrafting
  if world.gameOver: return ActionMatchEnded
  let index = world.heroIndex(heroId)
  if index < 0: return ActionTargetUnavailable
  if slot < 0 or slot >= InventorySlots: return ActionInvalidSlot
  let hero = world.heroes[index]
  if not hero.canShop: return ActionOutsideKeep
  if hero.inventory[slot] == NoItem or hero.itemCounts[slot] <= 0:
    return ActionEmptySlot
  NoActionError

proc sellReason*(world: World, heroId, slot: int32): string =
  ## Formats the authoritative whole-stack sale validator.
  world.sellError(heroId, slot).actionErrorMessage()

proc sellPrice*(world: World, heroId, slot: int32): int32 =
  ## Entire stack refunds floor(cost * count / 2); never a per-unit round-up.
  if world.sellError(heroId, slot) != NoActionError: return 0
  let hero = world.heroes[world.heroIndex(heroId)]
  int32(int64(hero.inventory[slot].itemSpec.cost) * hero.itemCounts[slot] div 2)

proc applySellItem*(world: World, heroId, slot: int32): bool =
  ## Removes one complete stack and refunds half its declared purchase cost.
  let error = world.sellError(heroId, slot)
  if error != NoActionError:
    return world.finishAction(heroId, ActionSellItem, slot, 0, 0, error)
  let
    hero = world.heroes[world.heroIndex(heroId)]
    item = hero.inventory[slot]
    refund = world.sellPrice(heroId, slot)
  if item == RiverFlask: hero.river.stored = NoRune
  hero.inventory[slot] = NoItem
  hero.itemCounts[slot] = 0
  if item == PrismStriders: hero.prismAttribute = StrengthAttribute
  # Keep resource-family cooldowns, active recovery and portal channels intact.
  hero.gold = int32(min(int64(int32.high), int64(hero.gold) + refund))
  hero.refreshHeroStats(world, EquipmentChange, item.ord.int32)
  world.finishAction(heroId, ActionSellItem, slot, 0, 0, NoActionError)

proc swapItemsError(world: World, heroId, fromSlot, toSlot: int32): ActionError =
  if world.phase == Drafting: return ActionDrafting
  if world.gameOver: return ActionMatchEnded
  let index = world.heroIndex(heroId)
  if index < 0: return ActionTargetUnavailable
  if fromSlot < 0 or fromSlot >= InventorySlots or
    toSlot < 0 or toSlot >= InventorySlots: return ActionInvalidSlot
  if fromSlot != toSlot and world.heroes[index].inventory[fromSlot] == NoItem:
    return ActionEmptySlot
  NoActionError

proc swapItemsReason*(world: World, heroId, fromSlot, toSlot: int32): string =
  ## Reordering is legal alive or dead anywhere; only the inventory is changed.
  world.swapItemsError(heroId, fromSlot, toSlot).actionErrorMessage()

proc applySwapItems*(world: World, heroId, fromSlot, toSlot: int32): bool =
  let error = world.swapItemsError(heroId, fromSlot, toSlot)
  if error == NoActionError and fromSlot != toSlot:
    let hero = world.heroes[world.heroIndex(heroId)]
    swap(hero.inventory[fromSlot], hero.inventory[toSlot])
    swap(hero.itemCounts[fromSlot], hero.itemCounts[toSlot])
    # Cooldowns are resource-family state, not slot state: do not reset them.
  world.finishAction(heroId, ActionSwapItems, fromSlot, toSlot, 0, error)

proc footmanAttackTicks*(clip: int): int32 =
  ## Returns the deterministic footman attack duration in ticks.
  discard clip
  legacyTicks(32)

proc footmanAttackRange*(kind: CreepKind): int32 =
  ## Returns the reach of a creep's sword or staff attack.
  case kind
  of MeleeCreep:
    FootmanMeleeRange
  of RangedCreep:
    FootmanRangedRange

proc footmanAttackSpeed(unit: Footman): int32 =
  max(2000'i32, 10000 + unit.neutralAura.attackSpeed + unit.dusk.duskAttackSpeed -
    unit.neutralSlowPercent*100 - unit.grove.groveSlow * 100 - unit.venom.attackSlow * 100 -
    (if unit.frost.slowTicks>0 or unit.winter.novaTicks>0 or unit.winter.fieldTicks>0:2000'i32 else:0'i32))

proc footmanAttackRange*(unit: Footman): int32 =
  if unit.neutral != LegacyNeutral: referenceDistance(unit.neutral.neutralSpec.reach)
  elif unit.boss: referenceDistance(200) # n00L ground attack, not its air weapon.
  elif unit.camp != 0: FootmanMeleeRange
  else: unit.kind.footmanAttackRange

proc scaledUnitAttackTicks(unit: Footman, milliseconds: int32): int32 =
  # Round once after applying attack speed to the authored duration.
  let speed = unit.footmanAttackSpeed
  max(1'i32, (milliseconds * 10000 + TickMilliseconds * speed - 1) div (TickMilliseconds * speed))

proc footmanAttackTicks*(unit: Footman): int32 =
  if unit.neutral != LegacyNeutral: return unit.scaledUnitAttackTicks(unit.neutral.neutralSpec.intervalMs)
  if unit.boss: return unit.scaledUnitAttackTicks(1000)
  let base = if unit.siege: millisecondsToTicks(2700)
             elif unit.camp == 0: ticks(1)
             else: footmanAttackTicks(unit.swingClip)
  let speed = unit.footmanAttackSpeed
  (base * 10000 + speed - 1) div speed

proc footmanHitTicks*(unit: Footman): int32 =
  if unit.neutral != LegacyNeutral: return unit.scaledUnitAttackTicks(unit.neutral.neutralSpec.pointMs)
  if unit.boss:
    return unit.scaledUnitAttackTicks(300)
  let point: int32 = if unit.camp != 0: 450 elif unit.kind == MeleeCreep: 467
              elif unit.team == BlueTeam: 500 else: 530
  (unit.footmanAttackTicks * point + 999) div 1000

proc footmanHitTicks*(clip: int): int32 =
  ## Returns the impact tick shared by creep combat and its visual swing.
  footmanAttackTicks(clip) * 45 div 100

proc winterAttackRank(world: World, attackerId, targetId: int32): int32 =
  let attackerHero=world.heroIndex(attackerId)
  let attackerCreep=world.footmanIndex(attackerId)
  let victimHero=world.heroIndex(targetId)
  let victimCreep=world.footmanIndex(targetId)
  if (attackerHero<0 and attackerCreep<0) or targetId==0:return
  let faction=if attackerHero>=0:world.heroes[attackerHero].team.ord.int32
    else:world.footmen[attackerCreep].faction
  var rank=0'i32
  if attackerHero>=0 and world.heroes[attackerHero].class==DeathKnight:
    rank=world.heroes[attackerHero].abilityLevels[PassiveAbility]
  var targetFaction = -1'i32
  var marked=false
  if victimHero>=0:
    let victim=world.heroes[victimHero]
    if victim.hp<=0 or victim.state==Dying:return
    targetFaction=victim.team.ord.int32
    marked=victim.dusk.winterMarkTicks>0
  elif victimCreep>=0:
    let victim {.cursor.}=world.footmen[victimCreep]
    if victim.hp<=0 or victim.state==Dying:return
    targetFaction=victim.faction
    marked=victim.dusk.winterMarkTicks>0
  else:
    let building=world.buildingIndex(targetId)
    if building>=0:
      if world.buildings[building].hp<=0:return
      targetFaction=world.buildings[building].team.ord.int32
    else:
      for fort in world.forts:
        if fort.id==targetId and fort.hp>0:targetFaction=fort.team.ord.int32
  if targetFaction<0:return
  # NO3 writes slot 203 on attack start, before its enemy check. Keep this
  # ledger outside actor buffers so publication cannot discard that event.
  if rank>0:world.winterAttackRanks[targetId]=rank
  elif marked:rank=world.winterAttackRanks.getOrDefault(targetId)
  if targetFaction==faction:return
  rank

proc winterBoon(status: var DuskStatus, rank: int32) =
  if rank > 0:
    status.winterBoonRank = rank
    status.winterBoonTicks = millisecondsToTicks(4500)

proc winterAttackBoon*(world: World, attackerId, targetId: int32) =
  let rank = world.winterAttackRank(attackerId,targetId)
  let hero = world.heroIndex(attackerId)
  let creep = world.footmanIndex(attackerId)
  if hero >= 0: world.heroes[hero].dusk.winterBoon(rank)
  elif creep >= 0: world.footmen[creep].dusk.winterBoon(rank)

proc venomBandBonus*(world:World,hero:Hero,target:int32):int32 =
  if hero.class!=VenomArcher or hero.abilityLevels[SecondaryAbility]<=0:return
  for i in 0 ..< world.rawWorldObjectCount:
    var obj:WorldObject
    if world.rawWorldObjectAt(i,obj) and obj.id==target:
      if obj.faction==hero.team.ord.int32 or not obj.alive or obj.maxHp<=0:return
      let h=world.heroIndex(target)
      let c=world.footmanIndex(target)
      let fraction=if h>=0:world.heroes[h].damageRemainder elif c>=0:world.footmen[c].damageRemainder else:0'i32
      let life=int64(obj.hp)*10000-fraction
      var multiplier=1'i64
      for boundary in [80'i64,60,40,20]:
        if life*100<=int64(obj.maxHp)*10000*boundary:multiplier*=2
      let denominator=if h>=0:2'i64 else:4'i64
      return int32(5*hero.abilityLevels[SecondaryAbility].int64*multiplier div denominator)

proc startSwing(world: World, footman: var Footman) =
  footman.effects[InvisibilityEffect] = EffectTimer()
  ## Begins a randomly selected attack animation and damage cycle.
  footman.dusk.winterBoon(world.winterAttackRank(footman.id,
    if footman.targetHeroId != 0: footman.targetHeroId else: footman.targetId))
  world.guardianStarts.add AttackStart(source:footman.id,target:footman.targetHeroId)
  footman.swingClip = attackClips[world.rng.below(2)]
  footman.swingTicks = 0
  footman.damageLanded = false

proc startSwing(world: World, hero: Hero) =
  ## Begins a randomly selected hero melee animation and damage cycle.
  if hero.class==VenomArcher and hero.abilityLevels[SecondaryAbility]>0 and
      (hero.venom.bonusTicks==0 or hero.ranger.manualArrowTarget==hero.attackObjectId):
    # S94's explicit poison cast bypasses the ordinary attack-start lock.
    hero.venom.bonusDamage=world.venomBandBonus(hero,hero.attackObjectId)
    hero.venom.bonusTicks=millisecondsToTicks(350)
    world.venomBonusClears.add VenomBonusClear(source:hero.id,
      ends:world.tick+millisecondsToTicks(350))
  world.guardianStarts.add AttackStart(source:hero.id,target:hero.attackObjectId)
  hero.dusk.winterBoon(world.winterAttackRank(hero.id, hero.attackObjectId))
  if hero.night.blinkTicks>0:
    inc hero.night.attackStarts
    if hero.attackObjectId!=hero.night.blinkTarget or hero.night.attackStarts>=4:
      hero.night.blinkTicks=0
  hero.ember.tempoSwing=hero.ember.tempoTicks>0
  if hero.ember.tempoTicks>0:
    inc hero.ember.tempoStarts
    let limit=hero.ember.tempoLimit
    if hero.ember.tempoStarts>=limit:hero.ember.tempoTicks=0
  hero.swingClip = heroAttackClips[world.rng.below(2)]
  hero.swingTicks = 0
  hero.damageLanded = false

proc updateTower*(world: World, tower: var Building,
    targets = TargetSpace()) =
  ## Reloads independently of acquisition and fires a homing shot when ready.
  if tower.kind == BarracksBuilding or tower.hp <= 0:
    tower.targetId = 0
    tower.attackTicks = 0
    return
  let interval = if tower.fountain: FountainInterval
    elif tower.tier == OuterTower: TowerAttackTicks else: millisecondsToTicks(950)
  tower.attackTicks = min(interval, tower.attackTicks + 1)
  let attackRange = if tower.fountain: FountainRange else: TowerAttackRanges[tower.tier]
  var
    targetFootman = footmanIndex(world, tower.targetId)
    targetHero = heroIndex(world, tower.targetId)
  if targetFootman >= 0:
    let footman {.cursor.} = world.footmen[targetFootman]
    if not world.hostile(footman, tower.team, engageResting = tower.fountain) or
        footman.state == Dying or footman.hp <= 0 or
        not within(tower.position, footman.position, attackRange) or
        not visible(world, tower.team, footman.position):
      targetFootman = -1
  if targetHero >= 0:
    let hero = world.heroes[targetHero]
    if hero.team == tower.team or hero.state == Dying or
        hero.hp <= 0 or
        not within(tower.position, hero.position, attackRange) or
        not world.revealed(tower.team, hero):
      targetHero = -1
  if targetFootman < 0 and targetHero < 0:
    var
      bestSquared = int64(attackRange) * attackRange
      bestId = 0'i32
      bestPosition: WorldPoint
    for i in targets.nearby(
      tower.position.x,
      tower.position.z,
      attackRange,
      world.footmen.len
    ):
      let footman {.cursor.} = world.footmen[i]
      if not world.hostile(footman, tower.team, engageResting = tower.fountain) or footman.state == Dying or
          footman.hp <= 0 or
          not visible(world, tower.team, footman.position):
        continue
      let distance = distanceSquared(tower.position, footman.position)
      if (tower.fountain and bestId == 0 and distance == bestSquared) or distance < bestSquared or
          (distance == bestSquared and targetBefore(footman.position,
            footman.id, bestPosition, bestId, tower.team)):
          bestSquared = distance
          bestId = footman.id
          bestPosition = footman.position
          targetFootman = i
    if targetFootman < 0:
      bestSquared = int64(attackRange) * attackRange
      bestId = 0
      for i in 0 ..< world.heroes.len:
        let hero = world.heroes[i]
        if hero.team == tower.team or hero.state == Dying or hero.hp <= 0:
          continue
        if not world.revealed(tower.team, hero):
          continue
        let distance = distanceSquared(tower.position, hero.position)
        if (tower.fountain and bestId == 0 and distance == bestSquared) or distance < bestSquared or
            (distance == bestSquared and targetBefore(hero.position,
              hero.id, bestPosition, bestId, tower.team)):
            bestSquared = distance
            bestId = hero.id
            bestPosition = hero.position
            targetHero = i
  let targetId =
    if targetFootman >= 0: world.footmen[targetFootman].id
    elif targetHero >= 0: world.heroes[targetHero].id
    else: 0'i32
  tower.targetId = targetId
  if targetId == 0 or tower.attackTicks < interval:
    return
  tower.attackTicks = 0
  var origin = tower.position
  origin.y += (if tower.fountain: referenceDistance(60) else: 2 * WorldScale)
  world.towerShots.add TowerShot(
    sourceId: tower.id, targetId: targetId, team: tower.team,
    damage: (if tower.fountain: 190 + world.rng.below(10)
      else: TowerDamages[tower.tier] + world.rng.below(if tower.tier == GateTower: 61 else: 21)),
    previous: origin, position: origin,
    started: world.tick
  )

proc advanceTowerShots*(world: World) =
  ## Tracks the original living target, ignoring range and vision after firing.
  var write = 0
  for original in world.towerShots:
    var shot = original
    if shot.impact > 0:
      if world.tick - shot.impact >= TowerImpactTicks:
        continue
    elif shot.started < world.tick:
      var target: WorldPoint
      var hitKind = UnitHit
      let
        sourceBuilding = world.buildingIndex(shot.sourceId)
        sourceHero = world.heroIndex(shot.sourceId)
        step = if shot.projectileStep > 0: shot.projectileStep
        elif sourceHero >= 0 and world.heroes[sourceHero].class.heroSpec.reference.enabled:
          referenceStep(world.heroes[sourceHero].class.heroSpec.reference.projectileSpeed)
        elif sourceBuilding >= 0 and world.buildings[sourceBuilding].fountain: referenceStep(1500)
        elif shot.laneShot: referenceStep(900)
        else: TowerShotStep
        hero = world.heroIndex(shot.targetId)
        creep = world.footmanIndex(shot.targetId)
      if hero >= 0:
        if world.heroes[hero].hp <= 0 or world.heroes[hero].state == Dying:
          continue
        target = world.heroes[hero].position
      elif creep >= 0:
        if world.footmen[creep].hp <= 0 or world.footmen[creep].state == Dying:
          continue
        target = world.footmen[creep].position
      else:
        let building = world.buildingIndex(shot.targetId)
        if building >= 0:
          if not world.buildingExposed(world.buildings[building]): continue
          target = world.buildings[building].position
          hitKind = StructureHit
        else:
          var found = false
          for fort in world.forts:
            if fort.id == shot.targetId and fort.hp > 0 and world.fortExposed(fort.team):
              target = fort.center
              hitKind = GodHit
              found = true
          if not found: continue
      target.y += WorldScale
      shot.previous = shot.position
      if within(shot.position, target, step):
        shot.position = target
        shot.impact = world.tick
        world.hitTarget(hitKind,shot.targetId,shot.damage,shot.sourceId,
          rimeRank=shot.rimeRank,vitalStun=shot.vitalStun,cannotMiss=shot.vitalStun>0,causticRank=shot.causticRank,
          fraction=shot.damageFraction,weaponOverride=shot.weaponOverride,attackWeapon=shot.attackWeapon)
      else:
        let
          offset = target - shot.position
          distance = integerSqrt(distanceSquared(shot.position, target))
        shot.position.x += int32(int64(offset.x) * step div distance)
        shot.position.y += int32(int64(offset.y) * step div distance)
        shot.position.z += int32(int64(offset.z) * step div distance)
    world.towerShots[write] = shot
    inc write
  world.towerShots.setLen(write)

proc spellTarget*(world: World, id: int32, value: var WorldObject): bool
  ## Resolves one live unit or structure for spells and camp leashes.

proc initCamps(world: World, map: MapData) =
  ## Assigns three low, two medium, and two high pairs from the map seed.
  var
    pairs: seq[tuple[distance: int64, index: int]]
    rng = initRng(map.preset.seed.int32)
  world.camps.setLen(map.layout.camps.len)
  for i, point in map.layout.camps:
    world.camps[i].center = worldPoint(point)
    if i mod 2 == 0:
      let center = world.camps[i].center
      pairs.add (min(distanceSquared(center, world.forts[0].center),
        distanceSquared(center, world.forts[1].center)), i)
  pairs.sort()
  for rank, pair in pairs:
    let
      tier = if rank < 3: 1 elif rank < 5: 2 else: 3
      count = tier + rng.below(if tier == 3: 3 else: 2)
      appearance = (tier - 1) * 2 + rng.below(2)
    for index in pair.index .. min(pair.index + 1, world.camps.high):
      world.camps[index].tier = tier
      world.camps[index].count = count
      world.camps[index].appearance = appearance
      world.camps[index].poolVariant = 0
      world.camps[index].count = campMembers(tier, 0).len

  # A separate neutral objective on walkable ground off the middle lane.
  var pit: NavTile
  if nearestNavTile(mapTiles() div 2 + 9, mapTiles() div 2 + 9, 0, pit, @[], false):
    world.camps.add Camp(boss: true, tier: 3, count: 1, appearance: 5,
      center: worldPoint(pathPoint(pit.layer, pit.x, pit.z)))

proc updateBossProgression*(world: World) =
  ## Uses elapsed battle time so catch-up does not lose research callbacks.
  let level = bossUpgradeLevel(world.battleTick)
  for unit in world.footmen.mitems:
    if unit.boss and unit.hp > 0 and level > unit.upgrades:
      let previous = unit.unitMaxHp
      unit.upgrades = level
      # Match the existing live-upgrade adapter: preserve absolute missing HP.
      unit.hp += unit.unitMaxHp - previous

proc spawnCamp(world: World, index: int, targets: TargetSpace) =
  ## Places a mirrored group on open camp tiles with fresh lifetime IDs.
  var camp = world.camps[index]
  if camp.poolVariant >= 0:
    # Use a paired seed/minute roll, preserving generated-map symmetry.
    var poolRng = initRng(int32((world.matchSeed.int64 + (index div 2).int64 * 104729 +
      (max(0'i32, world.battleTick) div ticks(60)).int64 * 7919) mod int32.high))
    camp.poolVariant = poolRng.below(camp.tier.campPoolSize)
    camp.count = campMembers(camp.tier, camp.poolVariant).len
  let
    team =
      if camp.center.x < 0 or (camp.center.x == 0 and camp.center.z < 0):
        BlueTeam
      else:
        RedTeam
    direction = if team == BlueTeam: 1'i32 else: -1'i32
    offsets = [(0'i32, 0'i32), (1'i32, 0'i32), (-1'i32, 0'i32),
      (0'i32, 1'i32), (0'i32, -1'i32), (1'i32, 1'i32), (-1'i32, -1'i32)]
  var
    occupied: seq[PathTile]
    group: seq[Footman]
  for unitSlot in 0 ..< world.footmen.len:
    let unit {.cursor.} = world.footmen[unitSlot]
    if unit.hp > 0:
      var tile: NavTile
      if navTileAt(unit.position, tile, unit.team):
        occupied.add PathTile(layer: tile.layer.int32,
          x: tile.x.int32, z: tile.z.int32)
  for slot in 0 ..< camp.count:
    let desired = camp.center + WorldPoint(
      x: offsets[slot][0] * WorldScale * direction,
      z: offsets[slot][1] * WorldScale * direction)
    var tile: NavTile
    if not nearestNavTile(
      floorWorldTile(desired.x, team) + mapTiles() div 2,
      floorWorldTile(desired.z, team) + mapTiles() div 2,
      camp.center.y, tile, occupied, reverseSearch = team == RedTeam
    ):
      return
    let point = worldPoint(pathPoint(tile.layer, tile.x, tile.z))
    if not within(point, camp.center, 3 * WorldScale):
      return
    occupied.add PathTile(layer: tile.layer.int32,
      x: tile.x.int32, z: tile.z.int32)
    let species = if camp.poolVariant >= 0: campMembers(camp.tier, camp.poolVariant)[slot] else: LegacyNeutral
    let leader = slot == 0 and (camp.boss or camp.count > 1)
    var unit = Footman(
      id: world.nextFootmanId + slot.int32,
      boss: camp.boss, upgrades: (if camp.boss: bossUpgradeLevel(world.battleTick) else: 0),
      camp: index + 1, campTier: camp.tier, appearance: camp.appearance,
      leader: leader, team: team, neutral: species,
      kind: (if species.neutralSpec.ranged: RangedCreep else: MeleeCreep),
      position: point, home: point, navLayer: tile.layer.int32,
      surfaceHint: point.y, state: Marching, animClip: idleClip,
      swingTicks: -1, moveRevision: -1,
      facing: heading(0, direction * WorldScale),
      body: bindBody(point, heading(0, direction * WorldScale),
        if leader: 0.3'fx else: FootmanBodyRadius))
    if species != LegacyNeutral:
      let spec = species.neutralSpec
      unit.combat = CombatProfile(enabled: true, weapon: spec.weapon,
        defense: spec.defense, armorHundredths: spec.armorHundredths)
      unit.body.radius = worldToTiles(referenceDistance(24), WorldScale)
    unit.hp = unit.unitMaxHp
    unit.neutralCast.mana = unit.creatureSpell.spellSpec.mana
    unit.damageRemainder = 0
    group.add unit
  world.nextFootmanId += camp.count.int32
  let first = world.footmen.len
  world.footmen.add group
  for i in first ..< world.footmen.len:
    let unit {.cursor.} = world.footmen[i]
    targets.insert(i, unit.position.x, unit.position.z)
  world.camps[index].poolVariant = camp.poolVariant
  world.camps[index].count = camp.count
  world.camps[index].started = true
  world.camps[index].state = RestingCamp
  world.camps[index].targetId = 0
  world.camps[index].respawnTick = 0
  when defined(replayEvents):
    for unit in group:
      world.lifecycleEvent(EntitySpawned, 0, unit.id,
        if camp.started: Respawn else: Initialization)

proc campCanSee(unit: Footman, point: WorldPoint, radius: int32): bool =
  ## Tests the mob's own terrain-occluded sight without granting team vision.
  # Exact world range is checked before allowing for rounded tile centers.
  within(unit.position, point, radius * WorldScale) and lineVisible(
    mapTiles().int32, mapTiles().int32,
    sightTerrain.terrainHeights, visionBlockers,
    mapCoordinate(unit.position.x, unit.team),
    mapCoordinate(unit.position.z, unit.team),
    mapCoordinate(point.x, unit.team), mapCoordinate(point.z, unit.team),
    radius + 2, 12
  )

proc returnCamp(world: World, index: int) =
  ## Clears combat before walking home; only the boss adapter clears controls.
  world.camps[index].state = ReturningCamp
  world.camps[index].targetId = 0
  if not world.camps[index].boss:
    # Reuse the camp's original home slots without forcing guards to cross
    # through one another in narrow generated corridors. Strict improvement
    # and stable lifetime-ID order make the reassignment deterministic.
    var members: seq[int]
    for i, unit in world.footmen:
      if unit.camp == index + 1 and unit.hp > 0: members.add i
    members.sort(proc(a, b: int): int = cmp(world.footmen[a].id, world.footmen[b].id))
    for pass in 0..<members.len:
      var changed = false
      for a in 0..<members.len:
        for b in a+1..<members.len:
          let i = members[a]
          let j = members[b]
          let before = distanceSquared(world.footmen[i].position, world.footmen[i].home) +
            distanceSquared(world.footmen[j].position, world.footmen[j].home)
          let after = distanceSquared(world.footmen[i].position, world.footmen[j].home) +
            distanceSquared(world.footmen[j].position, world.footmen[i].home)
          if after < before:
            swap(world.footmen[i].home, world.footmen[j].home)
            changed = true
      if not changed: break
  for unit in world.footmen.mitems:
    if unit.camp == index + 1 and unit.hp > 0:
      unit.targetId = 0
      unit.targetHeroId = 0
      unit.swingTicks = -1
      unit.damageLanded = false
      if world.camps[index].boss: unit.controls = default(typeof(unit.controls))
      unit.moveRevision = -1
  when defined(replayEvents):
    world.emit GameEvent(kind: CampReturning, detail: index.int32,
      cause: CampReset, related: -1)

proc provokeCamp(world: World, index: int,
    targets: TargetSpace) {.measure.} =
  ## Starts group combat when a visible hero or lane creep gets too close.
  let camp = world.camps[index]
  var
    targetId, memberId: int32
    targetPoint, memberPoint: WorldPoint
    best = int64.high
  template consider(candidateId: int32, point: WorldPoint) =
    ## Finds the closest visible intruder to any living camp member.
    if not camp.boss or within(point, camp.center, camp.guardRange):
      for unitSlot in targets.nearby(
        point.x,
        point.z,
        NeutralAggroTiles * WorldScale,
        world.footmen.len
      ):
        let unit {.cursor.} = world.footmen[unitSlot]
        if unit.camp != index + 1 or unit.hp <= 0 or unit.state == Dying:
          continue
        let distance = distanceSquared(unit.position, point)
        if distance > best or
          not unit.campCanSee(point, NeutralAggroTiles):
            continue
        if distance < best or
          targetBefore(point, candidateId, targetPoint, targetId, unit.team) or
          (candidateId == targetId and targetBefore(unit.position, unit.id,
            memberPoint, memberId, unit.team)):
              best = distance
              targetId = candidateId
              targetPoint = point
              memberId = unit.id
              memberPoint = unit.position
  for hero in world.heroes:
    if hero.hp > 0 and hero.state != Dying:
      consider(hero.id, hero.position)
  for unitSlot in targets.nearby(
    camp.center.x,
    camp.center.z,
    camp.guardRange,
    world.footmen.len
  ):
    let unit {.cursor.} = world.footmen[unitSlot]
    if unit.camp == 0 and not unit.ward and unit.hp > 0 and unit.state != Dying:
      consider(unit.id, unit.position)
  if targetId != 0:
    world.camps[index].state = FightingCamp
    world.camps[index].targetId = targetId
    world.camps[index].lastSeenTick = world.tick
    when defined(replayEvents):
      world.emit GameEvent(kind: CampEngaged,
        actor: world.eventEntity(targetId),
        target: world.eventEntity(memberId), detail: index.int32,
        cause: Proximity, related: -1)

proc blockedCamp(world: World, point: WorldPoint): bool =
  for hero in world.heroes:
    if hero.hp > 0 and within(hero.position, point, CampRespawnRadius): return true
  for unit in world.footmen:
    if unit.hp > 0 and within(unit.position, point, CampRespawnRadius): return true
  for ward in world.wards:
    if world.wardAlive(ward) and within(ward.position, point, CampRespawnRadius): return true

proc updateCamps(world: World, targets: TargetSpace) {.measure.} =
  ## Handles group guard returns, arrival and full-camp respawn deadlines.
  var activity = newSeq[tuple[alive: int, away, outside: bool]](
    world.camps.len)
  for unitSlot in 0 ..< world.footmen.len:
    let unit {.cursor.} = world.footmen[unitSlot]
    if unit.camp == 0 or unit.hp <= 0:
      continue
    let index = unit.camp - 1
    inc activity[index].alive
    activity[index].away = activity[index].away or
      not within(unit.position, unit.home, unit.guardHomeRadius)
    activity[index].outside = activity[index].outside or
      not within(unit.position, (if unit.boss: world.camps[index].center else: unit.home),
        world.camps[index].guardRange)
  for index in 0 ..< world.camps.len:
    let camp = world.camps[index]
    let
      alive = activity[index].alive
      home = not activity[index].away
      outside = activity[index].outside
    if not camp.boss:
      let clock = world.battleTick
      if clock >= ticks(30) and (clock == ticks(30) or clock mod CampRespawnTicks == 0) and
          world.tick >= camp.respawnTick:
        if not world.blockedCamp(camp.center):
          world.spawnCamp(index, targets)
          if alive > 0:
            world.camps[index].state = camp.state
            world.camps[index].targetId = camp.targetId
        world.camps[index].respawnTick = world.tick + CampRespawnTicks - clock mod CampRespawnTicks
        continue
      if alive == 0:
        world.camps[index].state = EmptyCamp
        world.camps[index].targetId = 0
        continue
    elif not camp.started:
      world.spawnCamp(index, targets)
      continue
    if alive == 0:
      if camp.state != EmptyCamp:
        world.camps[index].state = EmptyCamp
        world.camps[index].targetId = 0
        world.camps[index].respawnTick = world.tick + ticks(600)
      elif world.tick >= camp.respawnTick:
        world.spawnCamp(index, targets)
    elif camp.state == ReturningCamp and home:
      for unit in world.footmen.mitems:
        if unit.camp == index + 1 and unit.hp > 0:
          if camp.boss:
            when defined(replayEvents):
              world.valueEvent(Healing, unit.id, unit.id, CampReset, 0,
                unit.hp, unit.unitMaxHp, unit.unitMaxHp - unit.hp)
            unit.hp = unit.unitMaxHp
            unit.damageRemainder = 0
          unit.movePath.setLen(0)
          unit.state = Marching
          unit.animClip = idleClip
      world.camps[index].state = RestingCamp
    elif camp.state == FightingCamp:
      var target: WorldObject
      if outside or not world.spellTarget(camp.targetId, target) or
        not target.alive or target.faction == 2 or
        (camp.boss and not within(target.position, camp.center, camp.guardRange)):
          world.returnCamp(index)
      else:
        var seen = false
        for unitSlot in 0 ..< world.footmen.len:
          let unit {.cursor.} = world.footmen[unitSlot]
          if unit.camp == index + 1 and unit.hp > 0 and
            unit.campCanSee(target.position, 12):
              seen = true
              break
        if seen:
          world.camps[index].lastSeenTick = world.tick
        elif world.tick - camp.lastSeenTick >= ticks(3):
          world.returnCamp(index)
    elif camp.state == RestingCamp:
      world.provokeCamp(index, targets)

proc neutralHealEligible(world: World, caster, target: Footman, spec: NeutralSpellSpec): bool =
  ## Current ordinary camp actors share neutral ownership. Bosses are ancient.
  target.camp > 0 and not target.boss and not target.ward and not target.siege and
    target.hp > 0 and target.state != Dying and not world.untargetable(target.id) and
    not world.spellImmune(target.id) and
    (target.hp < target.unitMaxHp or target.damageRemainder > 0) and
    within(caster.position,target.position,referenceDistance(spec.radius))

proc updateNeutralSpells*(world: World) =
  ## Native numbers; visible-enemy, target-count and greatest-injury choices are AI adapters.
  # Heal releases can invalidate another healer's patient. Stable lifetime-ID
  # order prevents unit-storage permutations from deciding who spends mana.
  var casters: seq[int]
  for i,unit in world.footmen:
    if unit.creatureSpell != NoNeutralSpell: casters.add i
  casters.sort(proc(a,b:int):int = cmp(world.footmen[a].id,world.footmen[b].id))
  for i in casters:
    let caster = world.footmen[i]
    let spell = caster.creatureSpell
    if spell == NoNeutralSpell or caster.camp <= 0 or caster.camp > world.camps.len: continue
    let spec = spell.spellSpec
    let campState = world.camps[caster.camp-1].state
    let campBusy = if spec.restoreHp > 0: campState notin {RestingCamp,FightingCamp}
                   else: campState != FightingCamp
    let busy = caster.hp <= 0 or caster.state == Dying or campBusy or
      caster.controls[StunControl].ends > world.tick or
      caster.controls[SilenceControl].ends > world.tick or
      caster.effects.disabled(world.tick) or caster.hexState.ticks > 0 or
      caster.forcedMotion.ends > world.tick
    if busy:
      world.footmen[i].neutralCast.release = 0
      world.footmen[i].neutralCast.recoverUntil = 0
      world.footmen[i].neutralCast.targetId = 0
      continue
    if caster.neutralCast.release > 0 and world.tick >= caster.neutralCast.release:
      world.footmen[i].neutralCast.release = 0
      if caster.neutralCast.mana < spec.cost: continue
      var patient = -1
      if spec.restoreHp > 0:
        patient = world.footmanIndex(caster.neutralCast.targetId)
        if patient < 0 or not world.neutralHealEligible(caster,world.footmen[patient],spec): continue
      world.footmen[i].neutralCast.mana -= spec.cost
      world.footmen[i].neutralCast.nextCast = world.tick + millisecondsToTicks(spec.cooldownMs)
      world.footmen[i].neutralCast.flashUntil = world.tick + millisecondsToTicks(300)
      world.footmen[i].neutralCast.recoverUntil = world.tick + millisecondsToTicks(spec.castBackswingMs)
      when defined(replayEvents):
        if spec.cost > 0:
          world.valueEvent(ManaChanged,caster.id,caster.id,NeutralAbility,spell.ord.int32,
            caster.neutralCast.mana,world.footmen[i].neutralCast.mana,-spec.cost)
        world.emit GameEvent(kind:SpellReleased,actor:world.eventEntity(caster.id),
          cause:NeutralAbility,detail:spell.ord.int32,related: -1)
      if patient >= 0:
        let before = world.footmen[patient].hp
        let healed = int64(before) + spec.restoreHp
        let maximum = world.footmen[patient].unitMaxHp
        world.footmen[patient].hp = int32(min(int64(maximum),healed))
        if healed > maximum: world.footmen[patient].damageRemainder = 0
        when defined(replayEvents):
          world.valueEvent(Healing,caster.id,world.footmen[patient].id,NeutralAbility,spell.ord.int32,
            before,world.footmen[patient].hp,spec.restoreHp)
        continue
      if spec.waveDistance > 0:
        var delta = WorldPoint(x:caster.neutralCast.aimX-caster.position.x,
          z:caster.neutralCast.aimZ-caster.position.z)
        if delta.x == 0 and delta.z == 0:
          delta = WorldPoint(x:caster.facing.x,z:caster.facing.z)
        if delta.x == 0 and delta.z == 0: delta.z = WorldScale
        let direction = scaledPlanar(delta,WorldScale)
        world.neutralWaves.add NeutralWave(source:caster.id,spell:spell,started:world.tick,
          origin:caster.position,previous:caster.position,position:caster.position,
          direction:heading(direction.x,direction.z),remaining:spec.maxDamage)
        continue
      template impact(target:untyped,heroTarget:static bool) =
        let organic = when heroTarget: true else: not target.siege
        if (spell != SeismicCrash or organic) and target.hp > 0 and target.state != Dying and target.hexState.airTicks == 0 and
            not world.untargetable(target.id) and not world.spellImmune(target.id) and
            within(caster.position,target.position,referenceDistance(spec.radius)):
          world.hitTarget(UnitHit,target.id,spec.damage,caster.id,NeutralAbility,spell.ord.int32)
          if spell == ArenaTremor:
            let duration = when heroTarget: spec.heroSlowMs else: spec.unitSlowMs
            target.bossSlamTicks = max(target.bossSlamTicks,millisecondsToTicks(duration))
          elif spec.slowMs > 0:
            target.neutralClapTicks = max(target.neutralClapTicks,millisecondsToTicks(spec.slowMs))
          let stun = when heroTarget: spec.heroStunMs else: spec.unitStunMs
          if stun > 0: world.applyControl(target.id,StunControl,millisecondsToTicks(stun),caster.id)
      for hero in world.heroes: impact(hero,true)
      for target in world.footmen.mitems:
        if target.camp == 0 and not target.ward: impact(target,false)
      continue
    if caster.neutralCast.release > 0 or world.tick < caster.neutralCast.recoverUntil or
        world.tick < caster.neutralCast.nextCast or
        caster.neutralCast.mana < spec.cost: continue
    if spec.restoreHp > 0:
      var patient = -1
      var mostMissing = 0'i64
      for targetIndex,target in world.footmen:
        if not world.neutralHealEligible(caster,target,spec) or
            not caster.campCanSee(target.position,(spec.radius+127) div 128): continue
        let missing = int64(target.unitMaxHp-target.hp)*10000+target.damageRemainder
        if missing > mostMissing or (missing == mostMissing and
            patient >= 0 and target.id < world.footmen[patient].id):
          patient = targetIndex
          mostMissing = missing
      if patient >= 0:
        world.footmen[i].neutralCast.started = world.tick
        world.footmen[i].neutralCast.release = world.tick + millisecondsToTicks(spec.castPointMs)
        world.footmen[i].neutralCast.targetId = world.footmen[patient].id
        world.footmen[i].swingTicks = -1
      continue
    var nearby = false
    var eligibleCount = 0
    var aim: WorldPoint
    var aimId = 0'i32
    var closest = int64.high
    let castRange = if spec.castRange > 0: spec.castRange else: spec.radius
    template consider(target:untyped,heroTarget:static bool) =
      let organic = when heroTarget: true else: not target.siege
      if (spell != SeismicCrash or organic) and target.hp > 0 and target.state != Dying and target.hexState.airTicks == 0 and
          not world.untargetable(target.id) and not world.spellImmune(target.id) and
          within(caster.position,target.position,referenceDistance(castRange)) and
          caster.campCanSee(target.position,(castRange+127) div 128):
        nearby = true
        inc eligibleCount
        let distance = distanceSquared(caster.position,target.position)
        if distance < closest or (distance == closest and (aimId == 0 or target.id < aimId)):
          closest = distance
          aim = target.position
          aimId = target.id
    for hero in world.heroes:
      if not hero.effects.invisible(world.tick) and not hero.hasRuneBuff(Concealment): consider(hero,true)
    for target in world.footmen:
      if target.camp == 0 and not target.ward and not target.effects.invisible(world.tick): consider(target,false)
    if nearby and eligibleCount >= max(1'i32,spec.minimumTargets):
      if spec.waveDistance > 0 and aim.x == caster.position.x and aim.z == caster.position.z:
        var direction = WorldPoint(x:caster.facing.x,z:caster.facing.z)
        if direction.x == 0 and direction.z == 0: direction.z = WorldScale
        aim = caster.position + scaledPlanar(direction,WorldScale)
      world.footmen[i].neutralCast.aimX = aim.x
      world.footmen[i].neutralCast.aimZ = aim.z
      world.footmen[i].neutralCast.started = world.tick
      world.footmen[i].neutralCast.release = world.tick + millisecondsToTicks(spec.castPointMs)
      world.footmen[i].swingTicks = -1

proc waveRadius*(wave: NeutralWave, distance: int32): int32 =
  let spec = wave.spell.spellSpec
  referenceDistance(spec.radius) + int32(int64(referenceDistance(spec.finalRadius-spec.radius)) *
    distance div referenceDistance(spec.waveDistance))

proc waveContact*(wave: NeutralWave, first, last: int32, point: WorldPoint): bool =
  ## Swept planar center test: do not skip thin targets between tick samples.
  let a = wave.origin + scaledPlanar(WorldPoint(x:wave.direction.x,z:wave.direction.z),first)
  let b = wave.origin + scaledPlanar(WorldPoint(x:wave.direction.x,z:wave.direction.z),last)
  let dx = int64(b.x)-a.x
  let dz = int64(b.z)-a.z
  let lengthSquared = dx*dx+dz*dz
  let projection = if lengthSquared > 0:
      clamp((int64(point.x)-a.x)*dx+(int64(point.z)-a.z)*dz,0'i64,lengthSquared)
    else: 0'i64
  var closest = a
  var distance = first
  if lengthSquared > 0:
    closest.x += int32(dx*projection div lengthSquared)
    closest.z += int32(dz*projection div lengthSquared)
    distance += int32(int64(last-first)*projection div lengthSquared)
  within(closest,point,wave.waveRadius(distance))

proc advanceNeutralWaves*(world: World) =
  var write = 0
  for old in world.neutralWaves:
    var wave = old
    let spec = wave.spell.spellSpec
    if world.tick <= wave.started:
      world.neutralWaves[write] = wave
      inc write
      continue
    let first = wave.travelled
    let last = min(referenceDistance(spec.waveDistance),first+referenceStep(spec.waveSpeed))
    wave.previous = wave.position
    wave.position = wave.origin + scaledPlanar(WorldPoint(x:wave.direction.x,z:wave.direction.z),last)
    var contacts: seq[tuple[id:int32,along:int64]]
    template consider(target:untyped) =
      if target.hp > 0 and target.state != Dying and target.hexState.airTicks == 0 and
          target.id notin wave.hitIds and not world.untargetable(target.id) and
          not world.spellImmune(target.id) and wave.waveContact(first,last,target.position):
        contacts.add (target.id,(int64(target.position.x)-wave.origin.x)*wave.direction.x +
          (int64(target.position.z)-wave.origin.z)*wave.direction.z)
    for hero in world.heroes: consider(hero)
    for target in world.footmen:
      if target.camp == 0 and not target.ward: consider(target)
    contacts.sort(proc(a,b:tuple[id:int32,along:int64]):int =
      if a.along != b.along: cmp(a.along,b.along) else: cmp(a.id,b.id))
    for contact in contacts:
      if wave.remaining <= 0: break
      let damage = min(spec.damage,wave.remaining)
      wave.remaining -= damage
      wave.hitIds.add contact.id
      world.hitTarget(UnitHit,contact.id,damage,wave.source,NeutralAbility,wave.spell.ord.int32)
    wave.travelled = last
    if last < referenceDistance(spec.waveDistance) and wave.remaining > 0:
      world.neutralWaves[write] = wave
      inc write
  world.neutralWaves.setLen(write)

proc updateNeutral(world: World, unit: var Footman,
    targets: TargetSpace) {.measure.} =
  ## Runs camp melee combat or the ordinary cached path back home.
  let camp = world.camps[unit.camp - 1]
  unit.targetId = 0
  unit.targetHeroId = 0
  unit.animClip = idleClip
  inc unit.animTicks
  if camp.state == ReturningCamp:
    unit.state = Marching
    if not within(unit.position, unit.home, unit.guardHomeRadius):
      unit.animClip = runClip
      world.followCreepPath(unit, unit.home)
    return
  if unit.winter.bindTicks>0:
    unit.swingTicks= -1
    return
  if camp.state != FightingCamp:
    unit.state = Marching
    unit.swingTicks = -1
    return
  var
    targetId = 0'i32
    point: WorldPoint
    best = int64.high
  template consider(id: int32, at: WorldPoint) =
    ## Chooses the nearest visible hero or lane creep while defending a camp.
    let radius = if id == camp.targetId: 12'i32 else: 5'i32
    if (not camp.boss or within(at, camp.center, camp.guardRange)) and unit.campCanSee(at, radius):
      let distance = distanceSquared(unit.position, at)
      if distance < best or (distance == best and
        targetBefore(at, id, point, targetId, unit.team)):
          targetId = id
          point = at
          best = distance
  for hero in world.heroes:
    if hero.hp > 0 and hero.state != Dying:
      consider(hero.id, hero.position)
  for otherSlot in targets.nearby(
    unit.position.x,
    unit.position.z,
    12 * WorldScale,
    world.footmen.len
  ):
    let other {.cursor.} = world.footmen[otherSlot]
    if other.camp == 0 and not other.ward and other.hp > 0 and other.state != Dying:
      consider(other.id, other.position)
  if unit.guardian.tauntTicks>0:
    let forced=world.heroIndex(unit.guardian.tauntSource)
    if forced>=0 and world.heroes[forced].hp>0:
      targetId=unit.guardian.tauntSource
      point=world.heroes[forced].position
    else:return
  if targetId == 0:
    return
  unit.state = Fighting
  if world.heroIndex(targetId) >= 0:
    unit.targetHeroId = targetId
  else:
    unit.targetId = targetId
  if not within(unit.position, point, unit.footmanAttackRange):
    unit.swingTicks = -1
    unit.animClip = runClip
    world.followCreepPath(unit, point)
    return
  snapFacing(unit.body, unit.facing, point - unit.position)
  if unit.swingTicks < 0:
    world.startSwing(unit)
  inc unit.swingTicks
  if not unit.damageLanded and unit.swingTicks >= unit.footmanHitTicks:
    unit.damageLanded = true
    if world.attackEffects.len < 512:
      world.attackEffects.add AttackEffect(
        sourceId: unit.id,
        style: (if unit.kind == RangedCreep: MagicAttack else: MeleeAttack),
        origin: unit.position,
        position: point
      )
    let scaledDamage = world.neutralStrikeDamage(unit)
    let damage = int32(scaledDamage div 10000)
    let fraction = int32(scaledDamage mod 10000)
    if unit.neutral != LegacyNeutral and unit.neutral.neutralSpec.ranged:
      var origin = unit.position
      origin.y += referenceDistance(unit.neutral.neutralSpec.launchHeight)
      world.towerShots.add TowerShot(sourceId: unit.id, targetId: targetId, team: unit.team,
        damage: damage, damageFraction: fraction, position: origin, previous: origin,
        projectileStep: referenceStep(unit.neutral.neutralSpec.missileSpeed),
        weaponOverride: true, attackWeapon: unit.neutral.neutralSpec.weapon, started: world.tick)
    else:
      world.hitTarget(UnitHit, targetId, damage, unit.id, fraction=fraction)
  if unit.swingTicks >= unit.footmanAttackTicks:
    world.startSwing(unit)
  unit.animClip = unit.swingClip
  unit.animTicks = max(unit.swingTicks, 0)

proc updateFootman(world: World, footman: var Footman,
    targets: TargetSpace) =
  ## Advances one footman's movement, target selection, combat, and animation.
  footman.knight.rallyTicks = max(0'i32, footman.knight.rallyTicks - 1)
  footman.frost.armorTicks = max(0'i32, footman.frost.armorTicks - 1)
  footman.frost.slowTicks = max(0'i32, footman.frost.slowTicks - 1)
  footman.velocity = Heading()
  if footman.state == Dying:
    inc footman.deathTicks
    footman.animClip = deathClip
    footman.animTicks = min(footman.deathTicks, FootmanDeathTicks)
    return

  if footman.hp <= 0:
    footman.state = Dying
    footman.controls = default(typeof(footman.controls))
    footman.deathTicks = 0
    return

  if footman.neutralCast.release > world.tick or footman.neutralCast.recoverUntil > world.tick:
    footman.swingTicks = -1
    footman.animClip = footman.swingClip
    footman.animTicks = world.tick - footman.neutralCast.started
    return
  if footman.effects.disabled(world.tick) or footman.forcedMotion.ends > world.tick:
    footman.swingTicks = -1
    footman.animClip = idleClip
    return

  if footman.ward:
    footman.animClip = idleClip
    footman.swingTicks = -1
    return
  if footman.camp == 0:
    footman.advanceWaypoints()
  if (footman.hexState.ticks>0 and footman.hexState.airTicks==0 and footman.controls[StunControl].ends<=world.tick) or
      footman.effects.disarmed(world.tick):
    footman.swingTicks= -1
    footman.targetId=0
    footman.targetHeroId=0
    footman.animClip=runClip
    let destination=if footman.camp>0:footman.home else:footman.waypointAt(footman.waypointIndex)
    world.followCreepPath(footman,destination)
    return
  if footman.effects.disabled(world.tick) or footman.forcedMotion.ends > world.tick or
      footman.controls[StunControl].ends > world.tick or footman.winter.bindTicks>0 or footman.hexState.airTicks>0:
    footman.animClip = idleClip
    inc footman.animTicks
    return
  let start = footman.position
  defer:
    footman.velocity = heading(
      footman.position.x - start.x,
      footman.position.z - start.z
    )

  if footman.camp > 0:
    world.updateNeutral(footman, targets)
    return

  # Acquire: keep a live target while it stays in extended range, otherwise
  # take the nearest visible enemy; with none, batter the fort when close.
  var
    targetFootman = footmanIndex(world, footman.targetId)
    targetHero = heroIndex(world, footman.targetHeroId)
    targetBuilding = buildingIndex(world, footman.targetBuildingId)
  if targetFootman >= 0:
    let other {.cursor.} = world.footmen[targetFootman]
    if not world.hostile(other, footman.team) or
        not visible(world, footman.team, other.position) or
        not within(
          footman.position,
          other.position,
          FootmanSightRadius * 8 div 5
        ):
      targetFootman = -1
  if targetHero >= 0:
    let hero = world.heroes[targetHero]
    if hero.state == Dying or hero.hp <= 0 or
        not world.revealed(footman.team, hero) or
        not within(
          footman.position,
          hero.position,
          FootmanSightRadius * 8 div 5
        ):
      targetHero = -1
  if targetBuilding >= 0:
    let tower {.cursor.} = world.buildings[targetBuilding]
    if not buildingExposed(world, tower) or
        not visible(world, footman.team, tower.position) or
        not within(
          footman.position,
          tower.position,
          FootmanTowerSightRadius * 8 div 5
        ):
      targetBuilding = -1
  if footman.guardian.tauntTicks>0:
    targetFootman= -1
    targetBuilding= -1
    targetHero=world.heroIndex(footman.guardian.tauntSource)
    if targetHero<0 or world.heroes[targetHero].hp<=0:return
  if targetFootman < 0 and targetHero < 0 and targetBuilding < 0:
    var
      bestSquared = int64(FootmanSightRadius) * FootmanSightRadius
      bestId = 0'i32
      bestPosition: WorldPoint
    for i in targets.nearby(
      footman.position.x,
      footman.position.z,
      FootmanSightRadius,
      world.footmen.len
    ):
      let other {.cursor.} = world.footmen[i]
      if not world.hostile(other, footman.team):
        continue
      let distance = distanceSquared(footman.position, other.position)
      if (distance < bestSquared or (distance == bestSquared and bestId != 0 and
        targetBefore(other.position, other.id,
          bestPosition, bestId, footman.team))) and
        visible(world, footman.team, other.position):
          bestSquared = distance
          bestId = other.id
          bestPosition = other.position
          targetFootman = i
    for i in 0 ..< world.heroes.len:
      let hero = world.heroes[i]
      if hero.team == footman.team or hero.state == Dying or hero.hp <= 0:
        continue
      let distance = distanceSquared(footman.position, hero.position)
      if (distance < bestSquared or (distance == bestSquared and
        targetFootman < 0 and bestId != 0 and targetBefore(hero.position,
          hero.id, bestPosition, bestId, footman.team))) and
        world.revealed(footman.team, hero):
          bestSquared = distance
          bestId = hero.id
          bestPosition = hero.position
          targetFootman = -1
          targetHero = i
  if targetFootman < 0 and targetHero < 0 and targetBuilding < 0:
    let tower = nextEnemyBuilding(world, footman.team, footman.lane, footman.position)
    if tower.id != 0 and within(
        footman.position,
        tower.position,
        FootmanTowerSightRadius
    ) and visible(world, footman.team, tower.position):
      targetBuilding = buildingIndex(world, tower.id)
  footman.targetId =
    if targetFootman >= 0: world.footmen[targetFootman].id else: 0
  footman.targetHeroId =
    if targetHero >= 0: world.heroes[targetHero].id else: 0
  footman.targetBuildingId =
    if targetBuilding >= 0: world.buildings[targetBuilding].id else: 0
  let fortIndex = enemyFort(footman.team)
  footman.attackingFort = targetFootman < 0 and targetHero < 0 and
    targetBuilding < 0 and
    world.forts[fortIndex].id != 0 and world.forts[fortIndex].hp > 0 and
    fortExposed(world, world.forts[fortIndex].team) and
    visible(world, footman.team, world.forts[fortIndex].center) and
    within(footman.position, world.forts[fortIndex].center, FortRange)

  if targetFootman >= 0 or targetHero >= 0 or
      targetBuilding >= 0 or footman.attackingFort:
    footman.state = Fighting
    let targetPosition =
      if targetFootman >= 0: world.footmen[targetFootman].position
      elif targetHero >= 0: world.heroes[targetHero].position
      elif targetBuilding >= 0:
        buildingAim(world.buildings[targetBuilding], footman.position)
      else: world.forts[fortIndex].center
    footman.surfaceHint = targetPosition.y
    let
      offset = targetPosition - footman.position
      # Fort walls sit well inside FortRange: close enough already counts
      # as being at arm's length of the enemy god's walls.
      inRange =
        if targetFootman >= 0 or targetHero >= 0:
          within(
            footman.position,
            targetPosition,
            (if footman.siege: referenceDistance(690) else: footman.kind.footmanAttackRange)
          )
        elif targetBuilding >= 0:
          within(
            footman.position,
            targetPosition,
            max(TowerSiegeRange, (if footman.siege: referenceDistance(690) else: footman.kind.footmanAttackRange))
          )
        else: true
    if not inRange:
      footman.swingTicks = -1
      footman.animClip = runClip
      inc footman.animTicks
      world.followCreepPath(footman, targetPosition)
    else:
      snapFacing(footman.body, footman.facing, offset)
      if footman.swingTicks < 0:
        startSwing(world, footman)
      let duration = footman.footmanAttackTicks
      inc footman.swingTicks
      if not footman.damageLanded and
          footman.swingTicks >= footman.footmanHitTicks:
        footman.damageLanded = true
        if world.attackEffects.len < 512:
          world.attackEffects.add AttackEffect(
            sourceId: footman.id,
            style:
              if footman.kind == RangedCreep: MagicAttack
              else: MeleeAttack,
            origin: footman.position,
            position: targetPosition
          )
        let roll = world.rng.below(if footman.siege: 12 elif footman.kind == RangedCreep: 6 elif footman.empowered: 9 else: 5)
        let
          id = if targetFootman >= 0: world.footmen[targetFootman].id
               elif targetHero >= 0: world.heroes[targetHero].id
               elif targetBuilding >= 0: world.buildings[targetBuilding].id
               else: world.forts[fortIndex].id
          damage = footman.unitDamage + roll + footman.ranger.auraDamage
        if footman.kind == RangedCreep:
          world.towerShots.add TowerShot(sourceId: footman.id, targetId: id,
            damage: damage, team: footman.team, started: world.tick,
            position: footman.position, previous: footman.position, laneShot: true)
        else:
          let kind = if targetFootman >= 0 or targetHero >= 0: UnitHit
                     elif targetBuilding >= 0: StructureHit else: GodHit
          world.hitTarget(kind, id, damage, footman.id)
      if footman.swingTicks >= duration:
        startSwing(world, footman)
      footman.animClip = footman.swingClip
      footman.animTicks = max(footman.swingTicks, 0)
    return

  footman.state = Marching
  footman.swingTicks = -1
  footman.animClip = runClip
  inc footman.animTicks
  var goal = world.forts[enemyFort(footman.team)].center
  if footman.waypointIndex < laneWorldPaths[footman.lane].len:
    goal = footman.currentWaypoint
  else:
    let objective = world.nextEnemyBuilding(
      footman.team, footman.lane, footman.position
    )
    if objective.id != 0:
      goal = buildingAim(objective, footman.position)
  world.followCreepPath(footman, goal)

proc clearDuskLifeState(hero: Hero) =
  # ML3's independent damage/15s timer has no death listener. Keep its shell
  # while removing native temporary combat buffs from the old life.
  let shell = hero.dusk
  hero.dusk = DuskStatus(shellCaster:shell.shellCaster,
    shellRank:shell.shellRank, shellRemaining:shell.shellRemaining,
    shellTicks:shell.shellTicks)

proc clearGuardianLifeState(hero: Hero) =
  # N73's repeating aura trigger survives death and revival. Clear temporary
  # combat buffs without restarting that independent 0.1-second clock.
  hero.guardian=GuardianStatus(auraMilliseconds:hero.guardian.auraMilliseconds,
    auraClockStarts:hero.guardian.auraClockStarts)

proc respawn(world: World, hero: Hero) =
  ## Restores a fallen hero and records the new life's resource adjustments.
  when defined(replayEvents):
    let
      beforeHp = hero.hp
      beforeMana = hero.mana
  hero.place(hero.spawnPosition)
  hero.applyBody()
  hero.hp = hero.maxHp
  hero.mana = hero.maxMana
  if hero.class==FrostWarden:hero.winter.selfRemainder=0
  hero.state = Marching
  hero.waypointIndex = 0
  hero.targetFootmanId = 0
  hero.targetHeroId = 0
  hero.targetBuildingId = 0
  hero.attackingFort = false
  hero.attackObjectId = 0
  hero.attackMoving = false
  hero.hasMoveTarget = false
  hero.clearHeroOrders()
  hero.movePath.setLen(0)
  hero.movePathIndex = 0
  hero.swingTicks = -1
  hero.animClip = heroRunClip
  hero.animTicks = 0
  hero.deathTicks = 0
  hero.hasQueuedCast = false
  hero.castPoseUntil = 0
  hero.surfaceHint = hero.spawnPosition.y
  hero.portalEnds = 0
  hero.portalTowerId = 0
  hero.damageRemainder = 0
  hero.frost = FrostStatus()
  hero.knight = KnightStatus()
  hero.clearDuskLifeState()
  hero.clearRangerLifeState()
  hero.cinder = CinderStatus()
  hero.grove = GroveStatus()
  hero.neutralClapTicks = 0
  hero.bossSlamTicks = 0
  hero.veil.clearVeilBuffs()
  hero.clearNightLife()
  hero.ember=EmberStatus()
  hero.clearGuardianLifeState()
  hero.effects = default(UnitEffects)
  hero.forcedMotion = ForcedMotion()
  hero.hexState=HexState()
  hero.venom=VenomStatus()
  world.clearVenomTarget(hero.id,keepPosthumous=true)
  hero.controls = default(typeof(hero.controls))
  hero.recoveryItems = default(typeof(hero.recoveryItems))
  hero.recoverySources = default(typeof(hero.recoverySources))
  hero.recoveryStarted = default(typeof(hero.recoveryStarted))
  hero.recoveryApplied = default(typeof(hero.recoveryApplied))
  hero.navLayer = bindNavLayer(hero.spawnPosition, hero.team)
  if not hero.class.heroSpec.reference.enabled:
    for slot in HeroAbilitySlot:
      hero.cooldowns[slot] = 0
    hero.spellsReady = false
  when defined(replayEvents):
    world.valueEvent(ManaChanged, hero.id, hero.id, Respawn, 0,
      beforeMana, hero.mana, 0)
    world.valueEvent(HealthAdjusted, hero.id, hero.id, Respawn, 0,
      beforeHp, hero.hp, 0)
    world.lifecycleEvent(EntityRespawned, 0, hero.id, Respawn)

proc initHeroCharges(hero: Hero) =
  ## Starts a new life with every learned ability fully charged.
  for slot in HeroAbilitySlot:
    hero.charges[slot] = heroAbility(hero.class, slot).abilitySpec(
      hero.abilityLevels[slot]
    ).charges
    hero.recharges[slot] = 0
  hero.spellsReady = true

proc applyBuyback*(world: World, heroId: int32): bool =
  ## Spends a fallen hero's gold and immediately restores them at spawn.
  let error = world.buybackError(heroId)
  if error != NoActionError:
    return world.finishAction(heroId, ActionBuyback, 0, 0, 0, error)
  let
    hero = world.heroes[world.heroIndex(heroId)]
    price = world.buybackPrice(heroId)
  when defined(replayEvents):
    let beforeGold = hero.gold
  hero.buybackReady = world.tick + ticks(360)
  hero.gold -= price
  hero.reliableGold = max(0, hero.reliableGold - price)
  when defined(replayEvents):
    world.valueEvent(
      GoldSpent,
      heroId,
      heroId,
      Buyback,
      0,
      beforeGold,
      hero.gold,
      -price
    )
  world.respawn(hero)
  if not hero.class.heroSpec.reference.enabled:
    hero.initHeroCharges()
  world.finishAction(heroId, ActionBuyback, 0, 0, 0, NoActionError)

proc battleTick*(world: World): int32 {.raises: [].} =
  ## Excludes drafting and the live opening from the battle duration budget.
  world.tick - world.draftTicks - world.preparationTicks

proc preparationTicksLeft*(world: World): int32 {.raises: [].} =
  ## Public countdown API; draft picks and non-draft fixtures report zero.
  if world.drafting and world.phase == Playing:
    result = max(PreparationTicks - world.preparationTicks, 0)

proc visibleReplayChat*(game: Game, viewerTeam = -1): seq[HumanChatMessage] =
  ## Reads the recorded transcript at the current live or replay playhead.
  if game.recorder != nil:
    game.chatView.chatAt(game.recorder.data, uint32(game.world.tick), viewerTeam)
  else:
    game.chatView.chatAt(game.replayData, uint32(game.world.tick), viewerTeam)

proc finished*(game: Game): bool =
  ## Ends a battle on victory or after its full configured battle duration.
  game.world.gameOver or (game.world.phase == Playing and
    game.config.maxTicks > 0 and game.world.battleTick() >= game.config.maxTicks)

proc outcome*(world: World): string =
  ## Distinguishes a victorious side, simultaneous god deaths, and a timeout.
  if world.draw:
    "draw"
  elif world.gameOver:
    $world.winner
  else:
    "time_limit"

proc durationTicks*(game: Game): int32 =
  ## Includes draft/preparation; zero means an unlimited live transport.
  if game.replayMode:
    return game.replayData.hashes.len.int32
  if game.config.maxTicks == 0: return 0
  let world = game.world
  result = game.config.maxTicks + world.draftTicks
  if world.drafting:
    result += PreparationTicks
  if world.phase == Drafting:
    result += (world.draftOrder.len - world.draftTurn).int32 *
      DraftPickTicks - world.draftTurnTicks

proc draftTicksLeft*(world: World): int32 =
  ## Returns the active pick's remaining time, or zero during battle.
  if world.phase == Drafting:
    return max(DraftPickTicks - world.draftTurnTicks, 0)

proc draftHeroId*(world: World): int32 =
  ## Returns the player currently picking, or zero after drafting.
  if world.phase == Drafting and world.draftTurn < world.draftOrder.len:
    return world.heroes[world.draftOrder[world.draftTurn]].id

proc draftedClass*(world: World, heroId: int32): int32 =
  ## Reads a public pick by player ID, or minus one before their pick.
  let index = world.heroIndex(heroId)
  if index < 0 or not world.heroes[index].drafted:
    return -1
  world.heroes[index].class.ord.int32

proc heroAvailable*(world: World, classId: int32, heroId = 0'i32): bool =
  ## Checks the picker's legal pool, defaulting to the active draft player.
  if classId < 0 or classId > HeroClass.high.ord:
    return false
  let index = world.heroIndex(
    if heroId == 0: world.draftHeroId() else: heroId
  )
  if world.draftMode == TeamDraft and index < 0:
    return false
  for hero in world.heroes:
    if not hero.drafted or hero.class.ord != classId:
      continue
    case world.draftMode
    of UniqueDraft:
      return false
    of TeamDraft:
      if hero.team == world.heroes[index].team:
        return false
    of OpenDraft:
      discard
  true

proc initDraft(world: World) =
  ## Alternates teams, preserving each team's original spawn order.
  world.drafting = true
  world.phase = Drafting
  var
    team = Team(world.rng.below(2))
    next: array[Team, int]
  while world.draftOrder.len < world.heroes.len:
    while next[team] < world.heroes.len:
      let index = next[team]
      inc next[team]
      if world.heroes[index].team == team:
        world.draftOrder.add(index)
        break
    team = Team(1 - team.ord)
  for hero in world.heroes:
    hero.drafted = false
    hero.animClip = heroIdleClip
  if world.draftOrder.len == 0:
    world.phase = Playing

proc applyDraft*(
    world: World, heroId, classId: int32, cause = Command
): bool =
  ## Locks a legal hero for the active player and advances the draft.
  let error =
    if world.phase != Drafting: ActionNotDrafting
    elif world.draftHeroId() != heroId: ActionNotDraftTurn
    elif classId < 0 or classId > HeroClass.high.ord: ActionUnknownHero
    elif not world.heroAvailable(classId, heroId): ActionHeroTaken
    else: NoActionError
  if error != NoActionError:
    return world.finishAction(heroId, ActionDraft, 0, classId, 0, error)
  let hero = world.heroes[world.heroIndex(heroId)]
  hero.class = HeroClass(classId)
  hero.body.radius = if hero.class.heroSpec.reference.enabled: 0.1875'fx else: HeroBodyRadius
  hero.drafted = true
  hero.maxHp = heroMaxHp(hero.class, hero.level)
  hero.hp = hero.maxHp
  hero.maxMana = heroMaxMana(hero.class, hero.level)
  hero.mana = hero.maxMana
  hero.initHeroCharges()
  world.scriptObjectsTick = [-1'i32, -1]
  inc world.draftTurn
  world.draftTurnTicks = 0
  if world.draftTurn == world.draftOrder.len:
    world.phase = Playing
    world.heroTurnTicks = 0
  when defined(replayEvents):
    world.emit GameEvent(
      kind: HeroDrafted, cause: cause, actor: world.eventEntity(heroId),
      target: world.eventEntity(heroId), detail: classId, related: -1
    )
  world.finishAction(heroId, ActionDraft, 0, classId, 0, NoActionError)

proc tickGroveStatus*[T:Hero | Footman](world:World,unit:var T) =
  unit.venom.bonusTicks=max(0'i32,unit.venom.bonusTicks-1)
  if unit.venom.bonusTicks==0:unit.venom.bonusDamage=0
  unit.guardian.callTicks=max(0'i32,unit.guardian.callTicks-1)
  unit.guardian.tauntTicks=max(0'i32,unit.guardian.tauntTicks-1)
  unit.guardian.spinTicks=max(0'i32,unit.guardian.spinTicks-1)
  unit.guardian.victoryTicks=max(0'i32,unit.guardian.victoryTicks-1)
  unit.guardian.hungerTicks=max(0'i32,unit.guardian.hungerTicks-1)
  unit.ember.shockTicks=max(0'i32,unit.ember.shockTicks-1)
  unit.ember.tempoTicks=max(0'i32,unit.ember.tempoTicks-1)
  unit.ember.furnaceTicks=max(0'i32,unit.ember.furnaceTicks-1)
  if unit.ember.furnaceTicks==0:unit.ember.furnaceDamage=0
  unit.night.slowTicks=max(0'i32,unit.night.slowTicks-1)
  unit.night.blinkTicks=max(0'i32,unit.night.blinkTicks-1)
  unit.veil.graveTicks=max(0'i32,unit.veil.graveTicks-1)
  unit.veil.slowTicks=max(0'i32,unit.veil.slowTicks-1)
  unit.grove.repelTicks=max(0'i32,unit.grove.repelTicks-1)
  unit.grove.auraTicks=max(0'i32,unit.grove.auraTicks-1)
  if unit.grove.guardTicks > 0:
    if unit.hp > 0 and unit.state != Dying:
      unit.grove.regeneration += 25 * TickMilliseconds
      let amount=unit.grove.regeneration div 1000
      unit.grove.regeneration=unit.grove.regeneration mod 1000
      if amount > 0:
        when T is Hero:
          world.healHero(unit,amount,unit.grove.guardCaster,AbilityEffect,GolemSeed.ord.int32)
        else:
          if int64(unit.hp)+amount>unit.unitMaxHp:unit.damageRemainder=0
          unit.hp=min(unit.unitMaxHp,unit.hp+amount)
    dec unit.grove.guardTicks

proc tickHeroCooldowns(world: World, hero: Hero) =
  ## Advances spell cooldowns and restores spent charges one at a time.
  var wardRecipient = hero
  world.tickGroveStatus(wardRecipient)
  hero.cinder.ticks = max(0'i32,hero.cinder.ticks - 1)
  hero.ranger.splinterTicks = max(0'i32,hero.ranger.splinterTicks - 1)
  hero.ranger.slowTicks = max(0'i32,hero.ranger.slowTicks - 1)
  var recipient = hero
  world.tickDuskStatus(recipient)
  hero.knight.rallyTicks = max(0'i32, hero.knight.rallyTicks - 1)
  hero.knight.mightTicks = max(0'i32, hero.knight.mightTicks - 1)
  let mightPending=hero.knight.mightDelayTicks>0
  hero.knight.mightDelayTicks = max(0'i32, hero.knight.mightDelayTicks - 1)
  if mightPending and hero.knight.mightDelayTicks==0 and hero.knight.mightTicks>0:
    # HY3 reads learned ultimate rank on the delayed activation callback.
    hero.knight.mightRank=hero.abilityLevels[UltimateAbility]
  hero.frost.armorTicks = max(0'i32, hero.frost.armorTicks - 1)
  hero.frost.slowTicks = max(0'i32, hero.frost.slowTicks - 1)
  if not hero.spellsReady:
    hero.initHeroCharges()
  for slot in HeroAbilitySlot:
    if hero.cooldowns[slot] > 0:
      dec hero.cooldowns[slot]
    if hero.recharges[slot] > 0:
      dec hero.recharges[slot]
      if hero.recharges[slot] == 0:
        let spec = heroAbility(hero.class, slot).abilitySpec(
          hero.abilityLevels[slot]
        )
        hero.charges[slot] = min(hero.charges[slot] + 1, spec.charges)
        if hero.charges[slot] < spec.charges:
          hero.recharges[slot] = spec.rechargeTicks

proc fractionalRegen(perHundredths, tick: int32, percent = 100'i32): int32 =
  # Apply the multiplier before rounding. Regeneration items can yield
  # fractional hundredths per second even with integer attributes.
  let
    now = int64(tick) * TickMilliseconds
    rate = int64(perHundredths) * percent
  int32(rate * now div 10_000_000 -
    rate * (now - TickMilliseconds) div 10_000_000)

proc regenHeroMana(world: World, hero: Hero, tick: int32) =
  ## Restores a small amount of mana on a stable cadence.
  let
    r = hero.class.heroSpec.reference
    gear = hero.heroItemBonus
    base = if r.enabled:
        1 + referenceAttribute(r.intelligence, r.intelligenceGrowth, hero.level) div 100 * 4
      else: 400'i32
    passive = if hero.class == IronGuardian and hero.abilityLevels[PassiveAbility] > 0: 1'i32 else: 0'i32
    aura = if hero.winter.auraRank > 0: Winterwell.abilitySpec(hero.winter.auraRank).bonusPercent else: 0'i32
    rate = base + (gear.intellect + hero.trainedAttributes) * 4 + passive
    amount = fractionalRegen(rate, tick, 100 + gear.manaRegenPercent) +
      fractionalRegen(aura, tick)
  if amount > 0: world.restoreMana(hero, amount, hero.id, Regeneration, 0)

proc recoverPotion(world: World, hero: Hero, kind: RecoveryKind) =
  ## Applies each earned point once, including when replacing an expiring dose.
  let item = hero.recoveryItems[kind]
  if item == NoItem:
    return
  let
    source = hero.recoverySources[kind]
    spec = item.itemSpec
    elapsed = clamp(world.tick - hero.recoveryStarted[kind],
      0'i32, spec.recoveryTicks)
    total = if kind == HealthRecovery: spec.heal else: spec.restore
    earned = total * elapsed div spec.recoveryTicks
    amount = earned - hero.recoveryApplied[kind]
  hero.recoveryApplied[kind] = earned
  if amount > 0:
    if kind == HealthRecovery:
      world.healHero(hero, amount, source, ItemEffect, item.ord.int32)
    else:
      world.restoreMana(hero, amount, source, ItemEffect, item.ord.int32)
  if elapsed == spec.recoveryTicks:
    hero.recoveryItems[kind] = NoItem
    hero.recoverySources[kind] = 0
    hero.recoveryStarted[kind] = 0
    hero.recoveryApplied[kind] = 0
    when defined(replayEvents):
      world.emit GameEvent(
        kind: RecoveryCompleted, actor: world.eventEntity(source),
        target: world.eventEntity(hero.id), cause: ItemEffect,
        detail: item.ord.int32, related: -1
      )

proc recoverHero(world: World, hero: Hero) =
  ## Applies equipment, potion, and own-spawn recovery to a living hero.
  let
    bonus = hero.heroItemBonus()
    r = hero.class.heroSpec.reference
    base = if r.enabled:
        max(25'i32, r.baseHealthRegenHundredths) + referenceAttribute(r.strength, r.strengthGrowth, hero.level) div 100 * 3
      else: 0'i32
    amount = fractionalRegen(base + (bonus.strength + hero.trainedAttributes) * 3 + bonus.healthRegen * 100,
      world.tick)
  if amount > 0: world.healHero(hero, amount, hero.id, Regeneration, 0)
  for kind in RecoveryKind:
    world.recoverPotion(hero, kind)
  if hero.inOwnSpawn:
    const Duration = ticks(SpawnRecoverySeconds)
    let
      phase = world.tick mod Duration
      health = hero.maxHp * (phase + 1) div Duration -
        hero.maxHp * phase div Duration
      mana = hero.maxMana * (phase + 1) div Duration -
        hero.maxMana * phase div Duration
    world.healHero(hero, health, hero.id, Regeneration, 0)
    world.restoreMana(hero, mana, hero.id, Regeneration, 0)

proc towerTeamGold*(tower: Building, denied = false): int =
  ## LQI: every opposing player receives the amount for this tower's tier.
  if tower.kind != TowerBuilding or tower.fountain: return 0
  let tier = if tower.guardsGod: 3 else: tower.tier.ord
  if denied: [100, 120, 140, 160][tier]
  else: [264, 312, 358, 405][tier]

proc rewardDeath(world: World, target, source: int32) =
  ## Pays one victim's rewards after simultaneous damage has finished.
  world.clearGrudgesFor(source)
  if world.resolvingHits:
    world.rewards.add DeathReward(target: target, source: source)
    return
  let creep = world.footmanIndex(target)
  if creep >= 0:
    if world.footmen[creep].echoEnds > 0: return
    if world.footmen[creep].boss:
      world.relicDrop = world.footmen[creep].position
      world.relicExpires = world.tick + ticks(360)
      let slayer = world.heroIndex(source)
      if slayer >= 0:
        for i, ally in world.heroes:
          if ally.team == world.heroes[slayer].team:
            ally.gold += 200
            ally.reliableGold += 200
            world.stats.add(i, GoldMetric, 200)
    world.gainCreepRewards(world.footmen[creep], source)
    return
  let victim = world.heroIndex(target)
  let directKiller = world.heroIndex(source)
  if victim < 0:
    let building = world.buildingIndex(target)
    if building < 0: return
    let tower = world.buildings[building]
    if tower.fountain: return # No invented tower reward for a fountain.
    let sourceCreep = world.footmanIndex(source)
    let sourceBuilding = world.buildingIndex(source)
    let denied = (directKiller >= 0 and world.heroes[directKiller].team == tower.team) or
      (sourceCreep >= 0 and world.footmen[sourceCreep].camp == 0 and
        world.footmen[sourceCreep].team == tower.team) or
      (sourceBuilding >= 0 and world.buildings[sourceBuilding].team == tower.team)
    if tower.kind == TowerBuilding:
      let teamGold = tower.towerTeamGold(denied)
      for i, hero in world.heroes:
        if hero.team != tower.team:
          hero.reliableGold += teamGold
          world.gainRewards(hero, 0, teamGold, target, tower.position, TeamObjective)
          world.stats.add(i, GoldMetric, teamGold)
    if directKiller >= 0 and not denied:
      # Native structure bounties are separate from LRI's reliable team gold.
      let base = if tower.kind == TowerBuilding: 98 else: 350
      let sides = if tower.kind == TowerBuilding: 51'i32 else: 10'i32
      let gold = base + world.rng.below(sides).int + 1 + world.rng.below(sides).int + 1
      world.gainRewards(world.heroes[directKiller], TowerXpReward, gold, target, tower.position)
      world.stats.add(directKiller, GoldMetric, gold)
    return
  let dead = world.heroes[victim]
  var team: Team
  let teamKill = directKiller < 0 and world.teamFinisher(source, team) and team != dead.team
  if not teamKill and (directKiller < 0 or world.heroes[directKiller].team == dead.team): return
  if not teamKill: team = world.heroes[directKiller].team
  let recent = if teamKill: world.recentHeroDamagers(target, team) else: newSeq[int]()
  let killer = if teamKill:
      (if recent.len == 1: recent[0] else: -1)
    else: directKiller
  let bounty = heroKillBounty(dead.level, dead.killStreak)
  let firstBlood = not world.firstBloodClaimed and (not teamKill or recent.len > 0)
  if firstBlood: world.firstBloodClaimed = true
  dead.killStreak = 0
  if killer >= 0: inc world.heroes[killer].killStreak
  var killXp=world.heroKillXpShares(dead,team)
  # T11 executes before a team-unit kill is reassigned to one recent attacker.
  var assistants: seq[int]
  for i, ally in world.heroes:
    let alive = if world.rewardAlive.len == world.heroes.len:
        world.rewardAlive[i]
      else: ally.hp > 0 and ally.state != Dying
    if i != directKiller and ally.team == team and alive and
        ally.navLayer == dead.navLayer and
        within(ally.position, dead.position, referenceDistance(1225)):
      assistants.add i
  let assist = heroAssistGold(dead.level, assistants.len)
  for i in assistants:
    world.heroes[i].reliableGold += assist
    world.gainRewards(world.heroes[i], killXp[i], assist, target, dead.position, NearbyKill)
    killXp[i]=0
    world.stats.add(i, GoldMetric, assist)
  if killer >= 0:
    let gold = bounty + (if firstBlood: 200 else: 0)
    world.heroes[killer].reliableGold += gold
    world.gainRewards(world.heroes[killer], killXp[killer], gold, target, dead.position)
    world.stats.add(killer, GoldMetric, gold)
  else:
    let recipients = if recent.len > 1: recent else:
      block:
        var seats: seq[int]
        for i, hero in world.heroes:
          if hero.team == team: seats.add i
        seats
    if recipients.len > 0:
      # NY1 truncates the bounty and first-blood pools separately.
      let gold = bounty div recipients.len + (if firstBlood: 200 div recipients.len else: 0)
      for i in recipients:
        world.heroes[i].reliableGold += gold
        world.gainRewards(world.heroes[i], killXp[i], gold, target, dead.position)
        world.stats.add(i, GoldMetric, gold)

  world.consumeAssistTrace(target, team, killer)

proc winterImpact[T: Hero | Footman](world: World, target: var T, source: int32,
    cause: EventCause) =
  if cause != BasicAttack: return
  let attacker = world.heroIndex(source)
  if attacker < 0: return
  let hero = world.heroes[attacker]
  if hero.class != DeathKnight or hero.abilityLevels[PassiveAbility] <= 0: return
  when T is Hero:
    if target.team == hero.team: return
  else:
    if target.faction == hero.team.ord.int32: return
  if target.dusk.winterMarkTicks == 0 or target.dusk.winterMarkSource != source:
    target.dusk.winterPoisonMilliseconds = 0
  target.dusk.winterMarkRank = hero.abilityLevels[PassiveAbility]
  target.dusk.winterMarkTicks = millisecondsToTicks(2500)
  target.dusk.winterMarkSource = source

proc applyBossBash[T: Hero | Footman](world: World, target: var T, source: int32,
    cause: EventCause) =
  ## A14B is a passive attack rider, admitted only after the evasion check.
  if cause != BasicAttack or target.hp <= 0 or target.state == Dying or
      target.hexState.airTicks > 0 or target.effects.untargetable(world.tick) or
      target.effects[SleepEffect].protectedUntil > world.tick or
      target.effects.active(PhysicalImmunityEffect,world.tick) or
      target.effects.active(EtherealEffect,world.tick): return
  when T is Footman:
    if target.ward or target.camp > 0: return
  let attacker = world.footmanIndex(source)
  if attacker < 0 or not world.footmen[attacker].boss: return
  let spec = TitanImpact.spellSpec
  # Independent rolls follow the existing neutral critical adapter. Native PRD
  # coefficients and initialization have not been recovered from the map.
  if world.rng.below(100) >= spec.chancePercent: return
  when defined(replayEvents):
    world.emit GameEvent(kind:SpellReleased,actor:world.eventEntity(source),
      target:world.eventEntity(target.id),cause:NeutralAbility,
      detail:TitanImpact.ord.int32,related: -1)
  # Native melee bash can stun through spell immunity; the magical bonus cannot.
  if not world.spellImmune(target.id):
    world.applyDamage(target,spec.damage,source,NeutralAbility,TitanImpact.ord.int32)
  let duration = when T is Hero: spec.heroStunMs else: spec.unitStunMs
  world.applyControl(target.id,StunControl,millisecondsToTicks(duration),source,
    ability=TitanImpact.ord.int32,cause=NeutralAbility)

proc hitTarget(
    world: World, kind: HitKind, target, damage, source: int32,
    cause = BasicAttack, detail = 0'i32, fraction = 0'i32, rimeRank = 0'i32, vitalStun = 0'i32,
    cannotMiss = false, evasionChecked = false, causticRank = 0'i32,
    weaponOverride = false, attackWeapon = HeroWeapon
) =
  ## Collects damage without removing another unit's turn in this tick.
  if damage <= 0 and fraction <= 0:
    return
  if world.untargetable(target): return
  if cause == NeutralAbility and world.spellImmune(target): return
  if world.collectingHits:
    let
      sourceKey = world.hitKey(source)
      targetKey = world.hitKey(target)
    var priority = HashySeed
    priority.addHashy(world.matchSeed)
    priority.addHashy(world.tick)
    for value in targetKey.fields:
      priority.addHashy(value)
    for value in sourceKey.fields:
      priority.addHashy(value)
    # Corresponding fights use equal inputs even with different actor IDs.
    priority = (priority xor (priority shr 16)) * 0x85ebca6b'u32
    priority = (priority xor (priority shr 13)) * 0xc2b2ae35'u32
    priority = priority xor (priority shr 16)
    world.hits.add CombatHit(kind: kind, target: target, source: source,
      damage: damage, fraction: fraction, cause: cause, detail: detail, priority: priority,
      sourceKey: sourceKey,rimeRank:rimeRank,vitalStun:vitalStun,cannotMiss:cannotMiss,causticRank:causticRank,
      weaponOverride:weaponOverride,attackWeapon:attackWeapon)
    return
  if kind == UnitHit and cause == AbilityEffect and detail in 0'i32 .. Ability.high.ord.int32 and
      not (detail == AfterlightSickle.ord.int32 and source == target) and
      world.spellBlocked(target,Ability(detail)) and
      BaseAbilitySpecs[Ability(detail)].damageKind != PhysicalDamage: return
  if kind==UnitHit and cause==Execution:
    let victim=world.heroIndex(target)
    let creep=world.footmanIndex(target)
    # NY3's huge damage enters ML3's scripted shell reaction. Its conversion
    # guard still suppresses that reaction while Reclaimed Time is active.
    if (victim>=0 and world.heroes[victim].dusk.reclaimTicks==0) or
        (creep>=0 and world.footmen[creep].dusk.reclaimTicks==0):
      world.burstShell(target)
    template cleanse(unit:untyped) =
      unit.veil.clearVeilBuffs()
      unit.dusk=DuskStatus()
      unit.grove=GroveStatus()
      unit.frost=FrostStatus()
      unit.knight=KnightStatus()
      unit.controls=default(typeof(unit.controls))
    if victim>=0:cleanse(world.heroes[victim])
    elif creep>=0:cleanse(world.footmen[creep])
  if kind==UnitHit and cause==BasicAttack:
    let victim=world.heroIndex(target)
    if not evasionChecked and not cannotMiss and victim>=0 and
        world.rollNightEvade(world.heroes[victim]):return
    let attacker=world.heroIndex(source)
    let creep=world.footmanIndex(target)
    if attacker>=0 and world.heroes[attacker].class==VanguardKnight:
      if victim>=0 and world.heroes[victim].hp>0:
        world.applyKnightCleave(world.heroes[attacker],damage,target,world.heroes[victim].position)
      elif creep>=0 and world.footmen[creep].hp>0:
        world.applyKnightCleave(world.heroes[attacker],damage,target,world.footmen[creep].position)
    world.applyRimeSlow(target,rimeRank)
    if causticRank>0:world.applyVenomPoison(CausticBolts,source,target,causticRank)
    if vitalStun>0:
      world.applyControl(target,StunControl,vitalStun,source,LodestoneSurge.ord.int32)
  # Coil can damage a one-HP ally; keep friendly deaths on the deny path.
  let coilDeny = cause==AbilityEffect and detail==AfterlightSickle.ord.int32 and source!=target
  case kind
  of UnitHit:
    let creep = world.footmanIndex(target)
    if creep >= 0:
      if world.footmen[creep].hp > 0 and not world.protectedReturn(world.footmen[creep]):
        let
          attacker = world.heroIndex(source)
          deny = attacker >= 0 and world.footmen[creep].camp == 0 and
            world.footmen[creep].team == world.heroes[attacker].team
        if deny and not coilDeny and (cause != BasicAttack or
            not world.canDeny(world.heroes[attacker], target)):
          return
        let camp {.cursor.} = world.footmen[creep].camp
        if camp > 0:
          var engage = true
          if world.camps[camp - 1].state == ReturningCamp and not world.footmen[creep].boss:
            var aggressor: WorldObject
            let unit {.cursor.} = world.footmen[creep]
            engage = within(unit.position, unit.home, NeutralLeash) and
              world.spellTarget(source, aggressor) and aggressor.alive and
              within(aggressor.position, unit.home, NeutralLeash)
          if engage:
            if world.camps[camp - 1].state != FightingCamp:
              when defined(replayEvents):
                world.emit GameEvent(kind: CampEngaged,
                  actor: world.eventEntity(source),
                  target: world.eventEntity(target),
                  detail: (camp - 1).int32, cause: cause, related: -1)
            world.camps[camp - 1].state = FightingCamp
            world.camps[camp - 1].targetId = source
            world.camps[camp - 1].lastSeenTick = world.tick
        world.winterImpact(world.footmen[creep], source, cause)
        let bonus=if cause==BasicAttack:world.scarDamage(source,target) else:0
        world.applyDamage(world.footmen[creep], damage+bonus, source, cause, detail, fraction, weaponOverride, attackWeapon)
        world.applyBossBash(world.footmen[creep],source,cause)
        if world.footmen[creep].hp<=0:world.clearGrudgesFor(source)
        if deny and world.footmen[creep].hp <= 0:
          world.denyEffects.add DenyEffect(
            heroId: source,
            victimId: target,
            position: world.footmen[creep].position
          )
        if cause == AbilityEffect:
          let spec = BaseAbilitySpecs[Ability(detail)]
          world.applyControl(target, spec.control, spec.controlTicks,
            source, detail)
      return
    let victim = world.heroIndex(target)
    if victim < 0 or world.heroes[victim].hp <= 0:
      return
    let killer = if source == target: -1 else: world.heroIndex(source)
    let deny=killer>=0 and (cause==BasicAttack or coilDeny) and world.heroes[killer].team==world.heroes[victim].team
    if deny and cause==BasicAttack and not world.canDeny(world.heroes[killer],target):return
    if not world.resolvingHits: world.recordHeroDamage(source, target)
    var recipient = world.heroes[victim]
    world.winterImpact(recipient, source, cause)
    let bonus=if cause==BasicAttack:world.scarDamage(source,target) else:0
    world.applyDamage(world.heroes[victim], damage+bonus, source, cause, detail, fraction, weaponOverride, attackWeapon)
    world.applyBossBash(world.heroes[victim],source,cause)
    if cause == AbilityEffect:
      let spec = BaseAbilitySpecs[Ability(detail)]
      world.applyControl(target, spec.control, spec.controlTicks, source, detail)
    let killed = world.heroes[victim].hp <= 0 and recipient.relicUntil <= world.tick
    let credit = if deny: -1 elif killed: world.creditedHero(source, target) else: killer
    world.stats.hitHero(credit, victim, world.tick, TickRateNumerator, killed, TickRateDenominator)
    if killed:
      world.clearGrudgesFor(source)
      # Every accepted hit is hostile, including tower and creep hits.
      let victimTeam = world.heroes[victim].team
      let sourceCreep = world.footmanIndex(source)
      if deny or source == target or (sourceCreep >= 0 and world.footmen[sourceCreep].camp > 0):
        inc world.teamHeroDeaths[victimTeam.ord]
      else:
        world.recordHeroKill(Team(1 - victimTeam.ord), victimTeam)
        var finisherTeam: Team
        if killer < 0 and not world.teamFinisher(source, finisherTeam):
          world.heroes[victim].killStreak = 0
      if deny:
        world.denyEffects.add DenyEffect(heroId:source,victimId:target,position:world.heroes[victim].position)
      elif killer >= 0 or (sourceCreep >= 0 and world.footmen[sourceCreep].camp == 0) or
          world.buildingIndex(source) >= 0:
        world.rewardDeath(target, source)
  of StructureHit:
    let building = world.buildingIndex(target)
    if building >= 0 and world.buildings[building].hp > 0:
      let i = world.heroIndex(source)
      let deny = i >= 0 and world.heroes[i].team == world.buildings[building].team
      if deny and (cause != BasicAttack or not world.canDeny(world.heroes[i], target)): return
      world.damageBuilding(building, damage, source, cause, detail)
      if deny and world.buildings[building].hp <= 0:
        world.denyEffects.add DenyEffect(heroId: source, victimId: target,
          position: world.buildings[building].position)
        world.rewardDeath(target, source)
      elif world.buildings[building].hp <= 0:
        world.rewardDeath(target, source)
  of GodHit:
    for i, fort in world.forts:
      if fort.id == target and fort.hp > 0:
        world.damageFort(i, damage, source, cause, detail)
        break

proc applyKnightCleave*(world: World, hero: Hero, damage, targetId: int32,
    targetPosition: WorldPoint) =
  ## Native ANca circle: radius ahead of the attacker, toward the primary victim.
  if hero.class != VanguardKnight or hero.abilityLevels[SecondaryAbility] <= 0:
    return
  let spec = LionGuard.abilitySpec(hero.abilityLevels[SecondaryAbility])
  let center = hero.position + scaledPlanar(targetPosition - hero.position, spec.range)
  let splash = int64(damage) * spec.bonusPercent * 100
  template cleave(victimId: int32, position: WorldPoint, radius: int32,
      enemy, alive: bool) =
    if victimId != targetId and enemy and alive and within(center, position, spec.range + radius):
      world.hitTarget(UnitHit, victimId, int32(splash div 10000), hero.id, AbilityEffect,
        LionGuard.ord.int32, int32(splash mod 10000))
  for other in world.heroes:
    cleave(other.id, other.position, referenceDistance(24), other.team != hero.team,
      other.hp > 0 and other.state != Dying)
  for other in world.footmen:
    cleave(other.id, other.position, tilesToWorld(other.body.radius, WorldScale),
      other.faction != hero.team.ord.int32,
      other.hp > 0 and other.state != Dying and not world.spellExcluded(other))

proc applyHeroHit(
    world: World,
    hero: Hero,
    damageIn: int32,
    targetFootman, targetHero, targetBuilding, fortIndex: int,
    cause = BasicAttack, detail = 0'i32
) =
  ## Submits one hero impact through the shared combat phase.
  var damage=damageIn
  var fraction=0'i32
  if cause==BasicAttack and (targetHero>=0 or targetFootman>=0) and
      ((targetHero>=0 and world.heroes[targetHero].team!=hero.team) or
       (targetFootman>=0 and world.footmen[targetFootman].faction!=hero.team.ord.int32)) and
      world.rollNightCrit(hero):
    let scaled=int64(damage)*ShadowComet.abilitySpec(hero.abilityLevels[UltimateAbility]).bonusPercent
    damage=int32(scaled div 100)
    fraction=int32(scaled mod 100)*100
  if cause == BasicAttack and world.attackEffects.len < 512 and
    (targetFootman >= 0 or targetHero >= 0 or targetBuilding >= 0 or
      fortIndex >= 0):
      let position =
        if targetFootman >= 0: world.footmen[targetFootman].position
        elif targetHero >= 0: world.heroes[targetHero].position
        elif targetBuilding >= 0: world.buildings[targetBuilding].position
        else: world.forts[fortIndex].center
      world.attackEffects.add AttackEffect(
        sourceId: hero.id,
        style: hero.class.heroSpec.attackStyle,
        leaves: hero.class == DruidWarden,
        origin: hero.position,
        position: position
      )
  if cause == BasicAttack and hero.class.heroSpec.reference.enabled and
    hero.class.heroAttackCasting == ProjectileCast:
    let target =
      if targetFootman >= 0: world.footmen[targetFootman].id
      elif targetHero >= 0: world.heroes[targetHero].id
      elif targetBuilding >= 0: world.buildings[targetBuilding].id
      elif fortIndex >= 0: world.forts[fortIndex].id
      else: 0'i32
    if target != 0:
      var rime = 0'i32
      if hero.class == Ranger and hero.abilityLevels[PrimaryAbility] > 0 and
          (hero.ranger.arrowsAuto or hero.ranger.manualArrowTarget == target) and
          hero.mana >= 12 and hero.controls[SilenceControl].ends <= world.tick and
          ((targetHero >= 0 and world.heroes[targetHero].team != hero.team) or
           (targetFootman >= 0 and world.footmen[targetFootman].faction != hero.team.ord.int32)):
        rime = hero.abilityLevels[PrimaryAbility]
        when defined(replayEvents):
          let beforeMana = hero.mana
          world.emit GameEvent(kind: SpellReleased, actor: world.eventEntity(hero.id),
            target: world.eventEntity(target),cause:AbilityEffect,
            detail:VerdantArrow.ord.int32,slot:PrimaryAbility.ord.int32,related: -1)
        hero.mana -= 12
        when defined(replayEvents):
          world.valueEvent(ManaChanged,hero.id,hero.id,AbilityEffect,
            VerdantArrow.ord.int32,beforeMana,hero.mana,-12)
      if hero.class == Ranger: hero.ranger.manualArrowTarget = 0
      var caustic=0'i32
      if hero.class==VenomArcher and hero.abilityLevels[PrimaryAbility]>0 and
          (hero.ranger.arrowsAuto or hero.ranger.manualArrowTarget==target) and
          hero.mana>=20 and hero.cooldowns[PrimaryAbility]==0 and
          hero.controls[SilenceControl].ends<=world.tick and
          not world.spellBlocked(target,CausticBolts) and
          ((targetHero>=0 and world.heroes[targetHero].team!=hero.team) or
           (targetFootman>=0 and world.footmen[targetFootman].faction!=hero.team.ord.int32)):
        caustic=hero.abilityLevels[PrimaryAbility]
        hero.mana-=20
        hero.cooldowns[PrimaryAbility]=CausticBolts.abilitySpec(caustic).cooldownTicks
        when defined(replayEvents):
          world.valueEvent(ManaChanged,hero.id,hero.id,AbilityEffect,CausticBolts.ord.int32,
            hero.mana+20,hero.mana,-20)
          world.emit GameEvent(kind:SpellReleased,actor:world.eventEntity(hero.id),
            target:world.eventEntity(target),cause:AbilityEffect,detail:CausticBolts.ord.int32,
            slot:PrimaryAbility.ord.int32,related: -1)
      if hero.class==VenomArcher:hero.ranger.manualArrowTarget=0
      var bonus, stun: int32
      if ((targetHero >= 0 and world.heroes[targetHero].team != hero.team) or
          (targetFootman >= 0 and world.footmen[targetFootman].faction != hero.team.ord.int32)) and
          world.rollVitalBolt(hero):
        bonus = LodestoneSurge.abilitySpec(hero.abilityLevels[SecondaryAbility]).damage
        stun = millisecondsToTicks(250)
      world.towerShots.add TowerShot(sourceId: hero.id, targetId: target,
        team: hero.team, damage: damage + bonus + (if caustic>0:CausticBolts.abilitySpec(caustic).attackBonus else:0), rimeRank:rime, vitalStun:stun, causticRank:caustic, previous: hero.position,
        position: hero.position, started: world.tick)
    return
  if targetFootman >= 0:
    world.hitTarget(UnitHit, world.footmen[targetFootman].id,
      damage, hero.id, cause, detail, fraction)
  elif targetHero >= 0:
    world.hitTarget(UnitHit, world.heroes[targetHero].id,
      damage, hero.id, cause, detail, fraction)
  elif targetBuilding >= 0:
    world.hitTarget(StructureHit, world.buildings[targetBuilding].id,
      damage, hero.id, cause, detail, fraction)
  elif fortIndex >= 0:
    world.hitTarget(GodHit, world.forts[fortIndex].id,
      damage, hero.id, cause, detail, fraction)

proc die(world: World, hero: Hero) =
  ## Starts a hero's death once after every attack has been collected.
  world.interruptPortal(hero)
  hero.state = Dying
  world.endUmbralStepOnDeath(hero.id)
  world.clearGrudgesFor(hero.id)
  hero.hasQueuedCast = false
  hero.castPoseUntil = 0
  hero.damageRemainder = 0
  hero.frost = FrostStatus()
  hero.knight = KnightStatus()
  hero.clearDuskLifeState()
  hero.clearRangerLifeState()
  hero.cinder = CinderStatus()
  hero.grove = GroveStatus()
  hero.neutralClapTicks = 0
  hero.bossSlamTicks = 0
  hero.veil.clearVeilBuffs()
  hero.clearNightLife()
  hero.ember=EmberStatus()
  hero.clearGuardianLifeState()
  hero.effects = default(UnitEffects)
  hero.forcedMotion = ForcedMotion()
  hero.hexState=HexState()
  hero.venom=VenomStatus()
  world.clearVenomTarget(hero.id)
  hero.controls = default(typeof(hero.controls))
  hero.river.buffTicks = default(array[Rune, int32])
  hero.river.renewalPollMs = 0
  hero.river.drinkTicks = 0
  hero.reviving = hero.relicUntil > world.tick
  hero.relicUntil = 0
  if not hero.reviving:
    hero.gold -= min(max(0, hero.gold - hero.reliableGold), 30 * hero.level.int)
    inc hero.deaths
  hero.deathTicks = 0
  hero.targetFootmanId = 0
  hero.targetHeroId = 0
  hero.targetBuildingId = 0
  hero.attackingFort = false
  hero.attackObjectId = 0
  hero.attackMoving = false
  hero.hasMoveTarget = false
  hero.clearHeroOrders()

func deferredCoilCost(hit: CombatHit): bool =
  # MY3 applies the patient effect; MX3 applies this self hit on a zero timer.
  hit.kind==UnitHit and hit.cause==AbilityEffect and
    hit.detail==AfterlightSickle.ord.int32 and hit.source==hit.target

proc resolveCombat(world: World) =
  ## Resolves hits, then deaths, then rewards without cancelling collected hits.
  world.collectingHits = false
  world.resolvingHits = true
  world.rewardAlive.setLen(world.heroes.len)
  for i, hero in world.heroes:
    world.rewardAlive[i] = hero.hp > 0 and hero.state != Dying
  # Same-tick credit uses a tick-varying priority, never container order.
  world.hits.sort(proc(first, second: CombatHit): int =
    ## Resolve ordinary impacts before Coil’s deferred self cost, retaining
    ## the existing reproducible tie ordering within each phase.
    cmp((first.deferredCoilCost, first.target, first.priority, first.sourceKey, first.source,
      first.cause, first.detail, first.damage, first.fraction,first.rimeRank,first.vitalStun,first.cannotMiss,first.causticRank),
      (second.deferredCoilCost, second.target, second.priority, second.sourceKey, second.source,
      second.cause, second.detail, second.damage, second.fraction,second.rimeRank,second.vitalStun,second.cannotMiss,second.causticRank))
  )
  var retained=0
  for read in 0 ..< world.hits.len:
    let hit=world.hits[read]
    let victim=world.heroIndex(hit.target)
    if hit.kind==UnitHit and hit.cause==BasicAttack and not hit.cannotMiss and victim>=0 and
        world.heroes[victim].hp>0 and world.rollNightEvade(world.heroes[victim]):continue
    world.hits[retained]=hit
    inc retained
  world.hits.setLen(retained)
  # Capture all same-tick contributors before resolving deaths.
  for hit in world.hits:
    if hit.kind == UnitHit: world.recordHeroDamage(hit.source, hit.target)
  # All same-tick contributors count for assists, even after a lethal hit.
  for hit in world.hits:
    let
      victim = world.heroIndex(hit.target)
      killer = world.heroIndex(hit.source)
    if victim >= 0 and killer >= 0 and world.heroes[victim].team!=world.heroes[killer].team:
      world.stats.hitHero(killer, victim, world.tick, TickRateNumerator, false, TickRateDenominator)
  for hit in world.hits:
    world.hitTarget(hit.kind, hit.target, hit.damage, hit.source,
      hit.cause, hit.detail, hit.fraction,hit.rimeRank,hit.vitalStun,hit.cannotMiss,true,hit.causticRank,hit.weaponOverride,hit.attackWeapon)
  world.hits.setLen(0)
  world.resolvingHits = false
  for creep in world.footmen.mitems:
    if creep.hp <= 0 and creep.state != Dying:
      creep.state = Dying
      creep.controls = default(typeof(creep.controls))
      creep.deathTicks = 0
  for hero in world.heroes:
    if hero.hp <= 0 and hero.state != Dying:
      world.die(hero)
    elif hero.attackObjectId != 0 and
      not world.isAttackTarget(hero, hero.attackObjectId):
        hero.attackObjectId = 0
        hero.targetFootmanId = 0
        hero.targetHeroId = 0
        hero.targetBuildingId = 0
        hero.attackingFort = false
        if not hero.attackMoving:
          hero.stopHeroPath()
  for reward in world.rewards:
    world.rewardDeath(reward.target, reward.source)
  world.rewards.setLen(0)
  world.rewardAlive.setLen(0)

proc consumeItem(world: World, hero: Hero, slot: int) =
  ## Removes one charge and records consumption before an empty stack is lost.
  when defined(replayEvents):
    let
      item = hero.inventory[slot]
      before = hero.itemCounts[slot]
  dec hero.itemCounts[slot]
  if hero.itemCounts[slot] <= 0:
    hero.inventory[slot] = NoItem
    hero.itemCounts[slot] = 0
  when defined(replayEvents):
    world.valueEvent(ItemConsumed, hero.id, hero.id, ItemEffect,
      item.ord.int32, before, hero.itemCounts[slot], -1)

proc canHitTarget(
    world: World,
    hero: Hero,
    targetFootman, targetHero, targetBuilding, fortIndex: int,
    range: int32
): bool =
  ## Requires a living, visible, exposed enemy within the strike's range.
  if hero.effects.disarmed(world.tick): return false
  var position: WorldPoint
  if targetFootman >= 0:
    let target {.cursor.} = world.footmen[targetFootman]
    if not world.hostile(target, hero.team, engageResting = true):
      return false
    position = target.position
  elif targetHero >= 0:
    let target = world.heroes[targetHero]
    if target.team == hero.team or target.hp <= 0 or target.state == Dying or
        target.effects.untargetable(world.tick):
      return false
    position = target.position
  elif targetBuilding >= 0:
    let target {.cursor.} = world.buildings[targetBuilding]
    if target.team == hero.team or not world.buildingExposed(target):
      return false
    position = target.position
  elif fortIndex >= 0:
    let target = world.forts[fortIndex]
    if target.team == hero.team or target.hp <= 0 or
      not world.fortExposed(target.team):
        return false
    position = target.center
  else:
    return false
  let aim =
    if targetBuilding >= 0: buildingAim(world.buildings[targetBuilding], hero.position)
    else: position
  within(hero.position, aim, range) and world.visible(hero.team, position)

proc releaseRune*(world: World, hero: Hero, rune: Rune) =
  if rune == NoRune or hero.hp <= 0 or hero.state == Dying: return
  if rune == Echoes:
    for direction in [-1, 1]:
      var mob = Footman(team: hero.team, lane: hero.lane, id: world.nextFootmanId,
        echoEnds: world.tick + Echoes.runeDurationTicks, echoHp: max(1'i32, hero.maxHp div 3),
        echoDamage: max(1'i32, hero.heroAttackDamage * 35 div 100), swingTicks: -1)
      inc world.nextFootmanId
      mob.hp = mob.echoHp
      mob.place(hero.position)
      mob.facing = heading(direction.int32, 0)
      mob.advanceWaypoints()
      world.footmen.add mob
    return
  hero.river.buffTicks[rune] = rune.runeDurationTicks
  if rune == Renewal: hero.river.renewalPollMs = 0

proc updateRiver*(world: World) =
  let clock = world.battleTick
  if world.phase != Playing or world.preparationTicksLeft > 0 or clock <= 0: return
  if clock == 1 or clock mod ticks(120) == 0:
    if world.rune == NoRune:
      var riverRng = initRng(world.matchSeed, 0x52554e45'u64 + uint64(clock div ticks(120)))
      let side = if riverRng.below(2) == 0: -1 else: 1
      var tile: NavTile
      if nearestNavTile(mapTiles() div 2 + side * 15, mapTiles() div 2 + side * 15,
          0, tile, @[], false):
        world.runePoint = worldPoint(pathPoint(tile.layer, tile.x, tile.z))
        # P21 rejects the previously spawned type. Skipping that enum slot
        # samples the same four eligible choices without rejection draws.
        var choice = 1 + riverRng.below(if world.lastRuneSpawned == NoRune: 5 else: 4)
        if world.lastRuneSpawned != NoRune and choice >= world.lastRuneSpawned.ord: inc choice
        world.rune = Rune(choice)
        world.lastRuneSpawned = world.rune
  for hero in world.heroes:
    if hero.hp <= 0: continue
    if hero.hasRuneBuff(Renewal):
      let elapsed = Renewal.runeDurationTicks - hero.river.buffTicks[Renewal]
      template dose(total: int32): int32 =
        (elapsed + 1) * total div Renewal.runeDurationTicks -
          elapsed * total div Renewal.runeDurationTicks
      world.healHero(hero, dose(3000), hero.id, Regeneration, 0)
      world.restoreMana(hero, dose(2000), hero.id, Regeneration, 0)
      hero.river.renewalPollMs += TickMilliseconds
      if hero.river.renewalPollMs >= 100:
        hero.river.renewalPollMs = hero.river.renewalPollMs mod 100
        # IYO checks actual full life and mana every 0.1 seconds.
        if hero.hp == hero.maxHp and hero.damageRemainder == 0 and hero.mana == hero.maxMana:
          hero.river.buffTicks[Renewal] = 0
          hero.river.renewalPollMs = 0
    for rune in Rune:
      if hero.river.buffTicks[rune] > 0: dec hero.river.buffTicks[rune]
    if hero.river.drinkTicks > 0:
      let t = ticks(3) - hero.river.drinkTicks
      template dose(n: int32): int32 = (t + 1) * n div ticks(3) - t * n div ticks(3)
      world.healHero(hero, dose(135), hero.id, Regeneration, 0)
      world.restoreMana(hero, dose(70), hero.id, Regeneration, 0)
      dec hero.river.drinkTicks
    if hero.river.stored != NoRune:
      dec hero.river.storageTicks
      if hero.river.storageTicks <= 0:
        world.releaseRune(hero, hero.river.stored)
        hero.river.stored = NoRune
    if RiverFlask in hero.inventory and hero.inOwnSpawn: hero.river.charges = 3
    if world.rune != NoRune and within(hero.position, world.runePoint, WorldScale):
      if RiverFlask in hero.inventory and hero.river.stored == NoRune:
        hero.river.stored = world.rune
        hero.river.storageTicks = ticks(120)
        hero.river.charges = 3
      else: world.releaseRune(hero, world.rune)
      world.rune = NoRune

proc applyTargetHit*(world: World, source, amount: int32): bool =
  ## Resolve a fixed hit against the current attack target, including protection,
  ## vision and reach. The combat phase still decides simultaneous kill credit.
  let hero = world.heroById(source)
  if hero.id == 0 or hero.hp <= 0 or hero.state == Dying: return false
  let
    id = hero.attackObjectId
    creep = world.footmanIndex(id)
    target = world.heroIndex(id)
    building = world.buildingIndex(id)
  var fort = -1
  for i, god in world.forts:
    if god.id == id: fort = i
  if id == 0 or not world.canHitTarget(hero, creep, target, building, fort,
      hero.heroAttackRange): return false
  world.applyHeroHit(hero, amount, creep, target, building, fort, ItemEffect)
  true

proc applyUseItem*(
    world: World,
    heroId, slotId: int32,
    targetId = 0'i32
): bool =
  ## Applies recovery to a friendly hero or activates held equipment.
  if world.phase == Drafting:
    return world.finishAction(
      heroId, ActionUseItem, slotId, slotId, targetId, ActionDrafting
    )
  let
    index = heroIndex(world, heroId)
    slot = int(slotId)
  if index < 0 or world.heroes[index].state == Dying:
    return world.finishAction(
      heroId,
      ActionUseItem,
      slotId,
      slotId,
      targetId,
      ActionNotAlive
    )
  let error = world.heroActionError(world.heroes[index])
  if error != NoActionError:
    return world.finishAction(
      heroId,
      ActionUseItem,
      slotId,
      slotId,
      targetId,
      error
    )
  if slot < 0 or slot >= InventorySlots:
    return world.finishAction(
      heroId,
      ActionUseItem,
      slotId,
      slotId,
      targetId,
      ActionInvalidSlot
    )
  let item = world.heroes[index].inventory[slot]
  if item == NoItem:
    return world.finishAction(
      heroId,
      ActionUseItem,
      slotId,
      slotId,
      targetId,
      ActionEmptySlot
    )
  let spec = item.itemSpec
  if item == HearthMap:
    return world.finishAction(
      heroId, ActionUseItem, slotId, slotId, targetId, ActionInvalidPoint
    )
  if item == RiverFlask:
    let user = world.heroes[index]
    if user.river.stored != NoRune:
      world.releaseRune(user, user.river.stored)
      user.river.stored = NoRune
    elif user.river.charges > 0 and user.river.drinkTicks == 0:
      dec user.river.charges
      user.river.drinkTicks = ticks(3)
    else:
      return world.finishAction(heroId, ActionUseItem, slotId, slotId, targetId, ActionNoCharges)
    return world.finishAction(heroId, ActionUseItem, slotId, slotId, targetId, NoActionError)
  if item in {WatchWard, RevealWard}:
    let user = world.heroes[index]
    let expires = world.tick + ticks(if item == WatchWard: 360 else: 180)
    world.nextFootmanId = max(FirstFootmanId, world.nextFootmanId)
    var actor = Footman(id: world.nextFootmanId, team: user.team, ward: true,
      hp: WardHp, state: Marching, swingTicks: -1,
      combat: CombatProfile(enabled: true, defense: MediumArmor))
    actor.place(user.position)
    actor.body.radius = worldToTiles(referenceDistance(16), WorldScale)
    actor.effects[InvisibilityEffect] = EffectTimer(started: world.tick,
      ends: expires, removal: Unremovable, positive: true)
    inc world.nextFootmanId
    world.footmen.add actor
    when defined(replayEvents):
      world.lifecycleEvent(EntitySpawned, user.id, actor.id, ItemEffect)
    world.wards.add Ward(id: actor.id, position: user.position, team: user.team,
      detecting: item == RevealWard, expires: expires)
    world.consumeItem(user, slot)
    return world.finishAction(heroId, ActionUseItem, slotId, slotId, targetId, NoActionError)
  if not item.hasItemAction:
    return world.finishAction(
      heroId,
      ActionUseItem,
      slotId,
      slotId,
      targetId,
      ActionNotConsumable
    )
  let hero = world.heroes[index]
  if hero.heldItemCooldown(item, world.tick) > 0:
    return world.finishAction(
      heroId, ActionUseItem, slotId, slotId, targetId, ActionCooldown
    )
  var recipient = hero
  if targetId != 0 and (spec.heal > 0 or spec.restore > 0):
    recipient = world.heroById(targetId)
    if recipient.id == 0 or recipient.hp <= 0 or recipient.state == Dying or
      recipient.team != hero.team or
      (recipient.id != hero.id and
        not world.visible(hero.team, recipient.position)):
        return world.finishAction(
          heroId, ActionUseItem, slotId, slotId, targetId, ActionTargetUnavailable
        )
    if not within(hero.position, recipient.position,
      PotionTargetRangeTiles * WorldScale):
        return world.finishAction(
          heroId, ActionUseItem, slotId, slotId, targetId, ActionOutOfRange
        )
  elif targetId != 0 and targetId != heroId:
    return world.finishAction(
      heroId, ActionUseItem, slotId, slotId, targetId, ActionTargetUnavailable
    )
  if item == VeilPearl:
    hero.pearlCooldownEnds = world.tick + spec.cooldownTicks
    hero.grove.repelTicks = max(hero.grove.repelTicks, ticks(5))
  elif item == PrismStriders:
    hero.prismAttribute = case hero.prismAttribute
      of StrengthAttribute: IntellectAttribute
      of IntellectAttribute: AgilityAttribute
      of AgilityAttribute: StrengthAttribute
    hero.refreshHeroStats(world, ItemEffect, item.ord.int32)
  elif item == Tidewalkers:
    if hero.mana < TideCost:
      return world.finishAction(heroId, ActionUseItem, slotId, slotId, targetId,
        ActionInsufficientMana)
    hero.mana -= TideCost
    when defined(replayEvents):
      world.valueEvent(ManaChanged, heroId, heroId, ItemEffect, item.ord.int32,
        hero.mana + TideCost, hero.mana, -TideCost)
    hero.tideCooldownEnds = world.tick + spec.cooldownTicks
    for ally in world.heroes:
      if ally.team == hero.team and ally.hp > 0 and ally.state != Dying and
          within(hero.position, ally.position, TideRadius):
        world.restoreMana(ally, TideRestore, heroId, ItemEffect, item.ord.int32)
  elif spec.heal > 0 and recipient.hp >= recipient.maxHp:
    return world.finishAction(heroId, ActionUseItem, slotId, slotId, targetId,
      ActionFullHealth)
  elif spec.restore > 0 and recipient.mana >= recipient.maxMana:
    return world.finishAction(heroId, ActionUseItem, slotId, slotId, targetId,
      ActionFullMana)
  world.refreshEmberSpellEffects()
  world.refreshRangerSpellEffect(hero)
  if spec.heal > 0 or spec.restore > 0:
    let kind = if spec.heal > 0: HealthRecovery else: ManaRecovery
    world.recoverPotion(recipient, kind)
    hero.potionCooldownEnds[kind] = world.tick + spec.cooldownTicks
    if spec.recoveryTicks > 0:
      recipient.recoveryItems[kind] = item
      recipient.recoverySources[kind] = heroId
      recipient.recoveryStarted[kind] = world.tick
      recipient.recoveryApplied[kind] = 0
      when defined(replayEvents):
        world.emit GameEvent(
          kind: RecoveryStarted, actor: world.eventEntity(heroId),
          target: world.eventEntity(recipient.id), cause: ItemEffect,
          detail: item.ord.int32, related: -1
        )
  if world.itemUses.len < 512:
    world.itemUses.add ItemUse(
      item: item, origin: hero.position, position: recipient.position
    )
  if spec.kind == Consumable: world.consumeItem(hero, slot)
  world.finishAction(heroId, ActionUseItem, slotId, slotId, targetId, NoActionError)

proc applyUseItemAt*(
    world: World,
    heroId, slotId, mapX, mapY: int32,
    offset = FixedVec2Zero
): bool =
  ## Spends a scroll and channels toward an open allied tower landing.
  if world.phase == Drafting:
    return world.finishAction(
      heroId, ActionUseItemAt, slotId, mapX, mapY, ActionDrafting, offset
    )
  let hero = world.heroById(heroId)
  var error = world.heroActionError(hero, movement = true)
  if hero.id == 0:
    error = ActionNotAlive
  if error == NoActionError:
    if slotId < 0 or slotId >= InventorySlots:
      error = ActionInvalidSlot
    elif hero.inventory[slotId] == NoItem:
      error = ActionEmptySlot
    elif hero.inventory[slotId] != HearthMap:
      error = ActionNotConsumable
    elif hero.portalCooldownEnds > world.tick:
      error = ActionCooldown
    elif hero.mana < PortalManaCost:
      error = ActionInsufficientMana
    elif mapX < 0 or mapX >= mapTiles() or mapY < 0 or
      mapY >= mapTiles() or not offset.validTileOffset:
        error = ActionInvalidPoint
  var
    destination: WorldPoint
    towerId: int32
  if error == NoActionError:
    let aim = WorldPoint(
      x: (mapX - mapTiles().int32 div 2) * WorldScale + WorldScale div 2 +
        tilesToWorld(offset.x, WorldScale),
      z: (mapY - mapTiles().int32 div 2) * WorldScale + WorldScale div 2 +
        tilesToWorld(offset.y, WorldScale)
    )
    if not world.portalLanding(hero.team, aim, destination, towerId):
      error = ActionTargetUnavailable
  if error != NoActionError:
    return world.finishAction(
      heroId, ActionUseItemAt, slotId, mapX, mapY, error, offset
    )
  # E1O/E2O begin teleport channels on the same global spell-effect event
  # observed by JG3. Bridge a validated scroll start once, before channeling.
  world.refreshEmberSpellEffects()
  world.refreshRangerSpellEffect(hero)
  hero.mana -= PortalManaCost
  when defined(replayEvents):
    world.valueEvent(ManaChanged, heroId, heroId, ItemEffect, HearthMap.ord.int32,
      hero.mana + PortalManaCost, hero.mana, -PortalManaCost)
  world.consumeItem(hero, slotId.int)
  hero.clearHeroOrders()
  hero.hasQueuedCast = false
  hero.castPoseUntil = 0
  hero.stopHeroPath()
  hero.attackObjectId = 0
  hero.attackMoving = false
  hero.targetFootmanId = 0
  hero.targetHeroId = 0
  hero.targetBuildingId = 0
  hero.attackingFort = false
  hero.swingTicks = -1
  hero.state = Marching
  hero.animClip = heroIdleClip
  hero.animTicks = 0
  var nearby = 0
  if towerId != SpawnPortalAnchor:
    for ally in world.heroes:
      if ally.team == hero.team and ally.lastTowerPortal > 0 and
          world.tick + 1 - ally.lastTowerPortal < ticks(25) and
          distanceSquared(ally.lastTowerDestination, destination) <
            int64(referenceDistance(1100)) * referenceDistance(1100):
        inc nearby
    hero.lastTowerPortal = world.tick + 1
    hero.lastTowerDestination = destination
  let duration = if nearby == 0: PortalChannelTicks else: ticks(4 + nearby)
  hero.portalEnds = world.tick + duration
  hero.portalCooldownEnds = world.tick + PortalCooldownTicks
  hero.portalDestination = destination
  hero.portalTowerId = towerId
  when defined(replayEvents):
    world.lifecycleEvent(PortalStarted, hero.id, towerId, ItemEffect)
  world.finishAction(
    heroId, ActionUseItemAt, slotId, mapX, mapY, NoActionError, offset
  )

proc spellTarget*(world: World, id: int32, value: var WorldObject): bool =
  ## Resolves an existing object without depending on the script query cache.
  if world.untargetable(id): return false
  let hero = heroIndex(world, id)
  if hero >= 0:
    let target = world.heroes[hero]
    value = WorldObject(id: id, kind: HeroObjectKind, team: target.team, position: target.position,
      hp: target.hp, mana: target.mana, maxMana: target.maxMana, alive: target.hp > 0 and target.state != Dying)
    return true
  let footman = footmanIndex(world, id)
  if footman >= 0:
    let target {.cursor.} = world.footmen[footman]
    value = WorldObject(id: id,
      kind: (if target.ward: WardObjectKind elif target.camp > 0: NeutralObjectKind else: FootmanObjectKind),
      team: target.team, position: target.position, hp: target.hp, mana: (if target.ward:0 else:target.neutralCast.mana),
      maxMana: (if target.ward:0 else:target.creatureSpell.spellSpec.mana),
      alive: target.hp > 0 and target.state != Dying and
        not world.protectedReturn(target))
    return true
  let tower = buildingIndex(world, id)
  if tower >= 0:
    let target {.cursor.} = world.buildings[tower]
    value = WorldObject(id: id, team: target.team, position: target.position,
      hp: target.hp, alive: world.buildingExposed(target))
    return true
  for fort in world.forts:
    if fort.id == id:
      value = WorldObject(id: id, team: fort.team, position: fort.center,
        hp: fort.hp, alive: fort.hp > 0 and world.fortExposed(fort.team))
      return true
  false

proc hitSpellTarget(world: World, spell: SpellCast, id: int32) =
  ## Applies one effect, checking living targets and structure protection again.
  let
    caster = heroIndex(world, spell.heroId)
    spec = spell.ability.abilitySpec(spell.level, spell.heroLevel)
  var target: WorldObject
  if caster < 0 or not world.spellTarget(id, target) or not target.alive or
      world.spellBlocked(id,spell.ability):
    return
  let hero = world.heroes[caster]
  if target.faction != hero.team.ord.int32:
    if spec.damage <= 0:
      return
    var fortIndex = -1
    for i, fort in world.forts:
      if fort.id == id:
        fortIndex = i
    world.applyHeroHit(
      hero, spec.damage, world.footmanIndex(id), world.heroIndex(id),
      world.buildingIndex(id), fortIndex, AbilityEffect, spell.ability.ord.int32
    )
  else:
    let index = world.heroIndex(id)
    if index >= 0:
      let ally = world.heroes[index]
      world.healHero(ally, spec.heal, hero.id, AbilityEffect,
        spell.ability.ord.int32)
      world.restoreMana(ally, spec.restore, hero.id, AbilityEffect,
        spell.ability.ord.int32)

proc spellContains*(spell: SpellCast, area: FxArea, point: WorldPoint): bool =
  ## Transforms a target into the spell's fixed local frame before hit testing.
  let
    offset = point - spell.position
    x = int32((int64(offset.x) * spell.direction.z -
      int64(offset.z) * spell.direction.x) div WorldScale)
    z = int32((int64(offset.x) * spell.direction.x +
      int64(offset.z) * spell.direction.z) div WorldScale)
  area.contains(x, z, offset.y)

proc frostSlow(world: World, id, duration: int32) =
  if world.spellImmune(id): return
  let hero = world.heroIndex(id)
  let creep = world.footmanIndex(id)
  if hero >= 0:
    world.heroes[hero].frost.slowTicks = max(world.heroes[hero].frost.slowTicks, duration)
  elif creep >= 0:
    world.footmen[creep].frost.slowTicks = max(world.footmen[creep].frost.slowTicks, duration)

proc resolveFrostSpell(world: World, spell: var SpellCast): bool =
  ## Independently implements the four normal, unupgraded reference spells.
  if spell.ability notin {IceSpear, FrostSigil, BoneMarionette}:
    return false
  result = true
  let caster = world.heroIndex(spell.heroId)
  var target: WorldObject
  if caster < 0 or not world.spellTarget(spell.targetId, target) or not target.alive:
    return
  let hero = world.heroes[caster]
  let spec = spell.ability.abilitySpec(spell.level, spell.heroLevel)
  let ally = target.faction == hero.team.ord.int32
  if not spec.canTarget(ally): return
  case spell.ability
  of IceSpear:
    # Primary-target damage is additional to the splash, not a replacement.
    let splash = [75'i32, 100, 125, 150][clamp(spell.level - 1, 0'i32, 3'i32)]
    template blast(victimId: int32, point: WorldPoint, enemy: bool, alive: bool) =
      if enemy and alive and within(target.position, point, referenceDistance(200)):
        world.hitTarget(UnitHit, victimId, splash +
          (if victimId == spell.targetId: spec.damage - splash else: 0'i32),
          hero.id, AbilityEffect, spell.ability.ord.int32)
        world.frostSlow(victimId, ticks(4))
    for other in world.heroes:
      blast(other.id, other.position, other.team != hero.team,
        other.hp > 0 and other.state != Dying)
    for i in 0 ..< world.footmen.len:
      let other = world.footmen[i]
      blast(other.id, other.position, other.faction != hero.team.ord.int32,
        other.hp > 0 and other.state != Dying and not world.spellExcluded(other))
  of FrostSigil:
    let index = world.heroIndex(spell.targetId)
    let creep = world.footmanIndex(spell.targetId)
    let buff = FrostStatus(armorRank: spell.level, armorTicks: ticks(40))
    if index >= 0:
      world.heroes[index].frost.armorRank = buff.armorRank
      world.heroes[index].frost.armorTicks = buff.armorTicks
    elif creep >= 0:
      world.footmen[creep].frost.armorRank = buff.armorRank
      world.footmen[creep].frost.armorTicks = buff.armorTicks
  of BoneMarionette:
    # KUO only performs its scripted sacrifice above one real HP.
    if int64(hero.hp) * 10000 - hero.damageRemainder <= 10000: return
    let creep = world.footmanIndex(spell.targetId)
    if creep < 0 or world.footmen[creep].camp != 0 or world.footmen[creep].ward: return
    let life=max(0'i64,int64(world.footmen[creep].hp)*10000-world.footmen[creep].damageRemainder)
    let mana=int32(life*15*spell.level div 1000000)
    # A sacrifice grants no gold or kill XP. It does not use the deny hit path.
    world.footmen[creep].hp = 0
    world.endUmbralStepOnDeath(spell.targetId)
    world.clearGrudgesFor(spell.targetId)
    world.footmen[creep].state = Dying
    world.footmen[creep].deathTicks = 0
    when defined(replayEvents):
      world.lifecycleEvent(Death, hero.id, spell.targetId, AbilityEffect)
    world.restoreMana(hero, mana, hero.id, AbilityEffect, spell.ability.ord.int32)
  else: discard

proc advanceWinterChain(world: World, spell: var SpellCast) =
  ## EN4's 20ms timer: move 13.5 units only when farther than 20, then retry.
  spell.ends = world.tick + ticks(1)
  let callbacks = max(0'i32, world.tick - spell.effectStarted) * TickMilliseconds div 20
  while spell.effectStep < callbacks:
    inc spell.effectStep
    if spell.bouncePauseSteps > 0:
      dec spell.bouncePauseSteps
      continue
    let caster = world.heroIndex(spell.heroId)
    var target: WorldObject
    if caster < 0 or not world.spellTarget(spell.targetId, target):
      spell.resolved = true
      return
    if not within(spell.position, target.position, referenceDistance(20)):
      spell.position = spell.position + scaledPlanar(target.position - spell.position,
        referenceDistance(27) div 2)
      continue
    # Native impact uses the target point without snapping the flying orb there.
    let hero = world.heroes[caster]
    if target.alive:
      world.hitSpellTarget(spell, target.id)
      world.frostSlow(target.id, ticks(4))
    if spell.bouncesLeft <= 0:
      spell.resolved = true
      spell.ends = world.tick + 12
      return
    var candidates: seq[int32]
    template consider(candidateId: int32) =
      if candidateId != spell.targetId:
        var candidate: WorldObject
        if world.spellTarget(candidateId, candidate) and candidate.alive and
            candidate.faction != hero.team.ord.int32 and
            world.visible(hero.team, candidate.position) and
            within(target.position, candidate.position, referenceDistance(600)):
              candidates.add(candidateId)
    for other in world.heroes: consider(other.id)
    for other in world.footmen: consider(other.id)
    if candidates.len == 0:
      spell.resolved = true
      spell.ends = world.tick + 12
      return
    spell.targetId = candidates[world.rng.below(candidates.len.int32)]
    dec spell.bouncesLeft
    spell.bouncePauseSteps = 10

proc burstShell*(world: World, targetId: int32) =
  ## Consume the shell before emitting any damage, including replacement bursts.
  let victim = world.heroIndex(targetId)
  let creep = world.footmanIndex(targetId)
  var status: DuskStatus
  var point: WorldPoint
  if victim >= 0:
    status = world.heroes[victim].dusk
    point = world.heroes[victim].position
    world.heroes[victim].dusk.shellCaster = 0
    world.heroes[victim].dusk.shellRemaining = 0
    world.heroes[victim].dusk.shellTicks = 0
  elif creep >= 0:
    status = world.footmen[creep].dusk
    point = world.footmen[creep].position
    world.footmen[creep].dusk.shellCaster = 0
    world.footmen[creep].dusk.shellRemaining = 0
    world.footmen[creep].dusk.shellTicks = 0
  if status.shellCaster == 0: return
  let caster = world.heroIndex(status.shellCaster)
  if caster < 0: return
  let team = world.heroes[caster].team
  let damage = WitheringIdol.abilitySpec(status.shellRank).damage
  template blast(victimId: int32, position: WorldPoint, enemy, alive: bool) =
    if enemy and alive and within(point, position, referenceDistance(700)) and
        world.visible(team, position):
      world.hitTarget(UnitHit, victimId, damage, status.shellCaster,
        AbilityEffect, WitheringIdol.ord.int32)
  for other in world.heroes:
    blast(other.id, other.position, other.team != team, other.hp > 0 and other.state != Dying)
  for other in world.footmen:
    blast(other.id, other.position, other.faction != team.ord.int32,
      other.hp > 0 and other.state != Dying and not world.spellExcluded(other))

proc resolveDuskSpell(world: World, spell: var SpellCast): bool =
  if spell.ability notin {AfterlightSickle, WitheringIdol, DarkEclipse}: return false
  result = true
  let index = world.heroIndex(spell.heroId)
  if index < 0: return
  let hero = world.heroes[index]
  if spell.ability == DarkEclipse:
    discard world.activateReclaim(hero, automatic = false)
    return
  var target: WorldObject
  if not world.spellTarget(spell.targetId, target) or not target.alive: return
  let spec = spell.ability.abilitySpec(spell.level)
  let victim = world.heroIndex(spell.targetId)
  let creep = world.footmanIndex(spell.targetId)
  if victim < 0 and creep < 0: return
  let ally = target.faction == hero.team.ord.int32
  if spell.ability == AfterlightSickle:
    if spell.targetId == hero.id: return
    let life=if victim>=0:int64(world.heroes[victim].hp)*10000-world.heroes[victim].damageRemainder
      else:int64(world.footmen[creep].hp)*10000-world.footmen[creep].damageRemainder
    # MY3 heals only an ally above one real HP; all other patients take damage.
    if ally and life>10000:
      if victim >= 0:
        world.healHero(world.heroes[victim], spec.heal, hero.id,
          AbilityEffect, AfterlightSickle.ord.int32)
      else:
        if int64(world.footmen[creep].hp)+spec.heal>world.footmen[creep].unitMaxHp:
          world.footmen[creep].damageRemainder=0
        world.footmen[creep].hp = min(world.footmen[creep].unitMaxHp,
          world.footmen[creep].hp + spec.heal)
    else:
      world.hitTarget(UnitHit, spell.targetId, spec.damage, hero.id,
        AbilityEffect, AfterlightSickle.ord.int32)
    # Self cost is a separate, armor/resistance-ignoring hit and can deny the caster.
    world.hitTarget(UnitHit, hero.id, spec.selfDamage, hero.id,
      AbilityEffect, AfterlightSickle.ord.int32)
  elif ally:
    world.burstShell(spell.targetId)
    template shield(unit: untyped) =
      unit.dispelDuskDebuffs()
      unit.dusk.shellCaster = hero.id
      unit.dusk.shellRank = spell.level
      unit.dusk.shellRemaining = int64(spec.damage) * 10000
      unit.dusk.shellTicks = spec.durationTicks
    if victim >= 0:
      var recipient = world.heroes[victim]
      shield(recipient)
    else: shield(world.footmen[creep])

proc resolveKnightSpell(world: World, spell: var SpellCast): bool =
  if spell.ability notin {FirebrandSword, InfernoAegis, BlazingBlade}: return false
  result = true
  let index = world.heroIndex(spell.heroId)
  if index < 0: return
  let hero = world.heroes[index]
  case spell.ability
  of FirebrandSword:
    var target: WorldObject
    if not world.spellTarget(spell.targetId, target): return
    let spec = spell.ability.abilitySpec(spell.level)
    template blast(victimId: int32, point: WorldPoint, enemy, alive: bool) =
      if enemy and alive and within(target.position, point, referenceDistance(280)):
        world.hitTarget(UnitHit, victimId, spec.damage, hero.id, AbilityEffect, FirebrandSword.ord.int32)
    for other in world.heroes:
      blast(other.id, other.position, other.team != hero.team, other.hp > 0 and other.state != Dying)
    for other in world.footmen:
      blast(other.id, other.position, other.faction != hero.team.ord.int32,
        other.hp > 0 and other.state != Dying and not world.spellExcluded(other))
  of InfernoAegis:
    template rally(unit: untyped) =
      if unit.hp > 0 and unit.state != Dying and
          within(hero.position, unit.position, referenceDistance(925)):
        unit.knight.rallyRank = spell.level
        unit.knight.rallyTicks = ticks(7)
    for other in world.heroes:
      if other.team == hero.team: rally(other)
    for other in world.footmen.mitems:
      if other.faction == hero.team.ord.int32: rally(other)
  of BlazingBlade:
    hero.knight.mightRank = spell.level
    hero.knight.mightTicks = ticks(25)
    hero.knight.mightDelayTicks = millisecondsToTicks(310)
  else: discard

proc advanceThunderbrand(world: World, spell: var SpellCast) =
  # HN3 moves 1000 * 0.035 units, then checks arrival against that same step.
  # It retains the selected unit handle without testing whether it is alive.
  var target: WorldObject
  if not world.spellTarget(spell.targetId, target):
    spell.resolved = true
    return
  spell.ends = world.tick + ticks(1)
  let callbacks = max(0'i32, world.tick - spell.effectStarted) * TickMilliseconds div 35
  let step = referenceDistance(35)
  while spell.effectStep < callbacks:
    inc spell.effectStep
    spell.position = spell.position + scaledPlanar(target.position - spell.position, step)
    if within(spell.position, target.position, step):
      discard world.resolveKnightSpell(spell)
      spell.resolved = true
      spell.impact = world.tick
      spell.ends = world.tick + 12
      break

proc advanceFinalVerdict(world: World, spell: var SpellCast) =
  ## Homing projectile; the blast follows its victim instead of a frozen aim point.
  var target: WorldObject
  if not world.spellTarget(spell.targetId, target) or not target.alive:
    spell.resolved = true
    return
  spell.ends = world.tick + ticks(1)
  let step = referenceStep(1000)
  if within(spell.position, target.position, step):
    spell.position = target.position
    world.hitSpellTarget(spell,spell.targetId)
    spell.resolved = true
    spell.impact = world.tick
    spell.ends = world.tick + 12
  else:
    spell.position = spell.position + scaledPlanar(target.position - spell.position, step)

proc resolveHushfield(world: World, spell: SpellCast) =
  let caster = world.heroIndex(spell.heroId)
  if caster < 0: return
  let team = world.heroes[caster].team
  let spec = RicochetDisc.abilitySpec(spell.level)
  template hush(victimId:int32,point:WorldPoint,enemy,alive:bool) =
    if enemy and alive and within(spell.position,point,referenceDistance(300)):
      world.applyControl(victimId,SilenceControl,spec.controlTicks,
        spell.heroId,RicochetDisc.ord.int32)
  for hero in world.heroes:
    hush(hero.id,hero.position,hero.team != team,hero.hp > 0 and hero.state != Dying)
  for creep in world.footmen:
    hush(creep.id,creep.position,creep.faction != team.ord.int32,
      creep.hp > 0 and creep.state != Dying and not world.spellExcluded(creep))

proc advanceSplinterRain(world: World, spell: var SpellCast) =
  let caster = world.heroIndex(spell.heroId)
  if caster < 0:
    spell.resolved = true
    return
  let elapsed = max(0'i32,world.tick-spell.effectStarted)*TickMilliseconds
  if elapsed < 400: return
  if spell.effectStep == 0:
    # H23's first callback samples ten decorative shell destinations.
    # Preserve its distance-then-angle RNG ordering in fixed subunits.
    for i in 0 ..< 10:
      discard world.rng.below(450001) # 0..450 reference units, in thousandths.
      discard world.rng.below(360001) # 0..360 degrees, in thousandths.
    spell.effectStep = 1
  if elapsed < 800: return
  if spell.bouncesLeft == 0:
    spell.level = world.heroes[caster].abilityLevels[PrimaryAbility]
  while spell.bouncesLeft < 9 and elapsed >= 800+spell.bouncesLeft*1000:
    let spec = SiegeScarab.abilitySpec(spell.level)
    let team = world.heroes[caster].team
    template pulse(unit: untyped, enemy: bool) =
      if enemy and unit.hp > 0 and unit.state != Dying and not world.spellBlocked(unit.id,SiegeScarab) and
          within(spell.position,unit.position,referenceDistance(425)):
        world.hitTarget(UnitHit,unit.id,spec.damage,spell.heroId,AbilityEffect,SiegeScarab.ord.int32)
        unit.ranger.splinterRank = spell.level
        unit.ranger.splinterTicks = ticks(2)
    for hero in world.heroes:
      pulse(hero, hero.team != team)
    for creep in world.footmen.mitems:
      if not world.spellExcluded(creep): pulse(creep, creep.faction != team.ord.int32)
    for building in world.buildings:
      if building.team != team and building.hp > 0 and world.buildingExposed(building) and
          within(spell.position,building.position,referenceDistance(425)):
        world.hitTarget(StructureHit,building.id,spec.damage div 3,spell.heroId,AbilityEffect,SiegeScarab.ord.int32)
    for fort in world.forts:
      if fort.team != team and fort.hp > 0 and world.fortExposed(fort.team) and
          within(spell.position,fort.center,referenceDistance(425)):
        world.hitTarget(GodHit,fort.id,spec.damage div 3,spell.heroId,AbilityEffect,SiegeScarab.ord.int32)
    inc spell.bouncesLeft
    if spell.bouncesLeft == 9: spell.resolved = true

proc advanceNumbingShard(world:World,spell:var SpellCast) =
  var target:WorldObject
  if not world.spellTarget(spell.targetId,target) or not target.alive:
    spell.resolved=true
    return
  spell.ends=world.tick+ticks(1)
  if world.tick<=spell.effectStarted:return
  let step=referenceStep(1200)
  spell.position=spell.position+scaledPlanar(target.position-spell.position,step)
  if within(spell.position,target.position,step):
    spell.position=target.position
    if not world.spellBlocked(target.id,VoidBlade):
      let spec=VoidBlade.abilitySpec(spell.level)
      let hero=world.heroIndex(target.id)
      let creep=world.footmanIndex(target.id)
      world.hitTarget(UnitHit,target.id,if hero>=0:spec.damage div 2 else:spec.damage,
        spell.heroId,AbilityEffect,VoidBlade.ord.int32)
      if hero>=0:world.heroes[hero].night.slowTicks=spec.durationTicks
      elif creep>=0:world.footmen[creep].night.slowTicks=spec.durationTicks
    spell.resolved=true
    spell.impact=world.tick
    spell.ends=world.tick+12

proc resolveUmbralStep(world:World,spell:SpellCast) =
  let caster=world.heroIndex(spell.heroId)
  var target:WorldObject
  if caster<0 or not world.spellTarget(spell.targetId,target) or not target.alive:return
  let hero=world.heroes[caster]
  hero.stopHeroPath()
  hero.clearHeroOrders()
  hero.place(target.position)
  hero.swingTicks= -1
  hero.attackObjectId=0
  if target.faction!=hero.team.ord.int32:
    hero.night.blinkTicks=ticks(3)
    hero.night.blinkTarget=target.id
    hero.night.attackStarts=0
    hero.attackObjectId=target.id

proc venomSlow(world:World,id,percent:int32) =
  if world.spellBlocked(id,MothHex):return
  let hero=world.heroIndex(id)
  let creep=world.footmanIndex(id)
  if hero>=0 and world.heroes[hero].hp>0 and world.heroes[hero].state!=Dying:
    world.heroes[hero].veil.slowTicks=ticks(1)
    world.heroes[hero].veil.slowPercent=percent
  elif creep>=0 and world.footmen[creep].hp>0 and world.footmen[creep].state!=Dying:
    world.footmen[creep].veil.slowTicks=ticks(1)
    world.footmen[creep].veil.slowPercent=percent

proc advanceVenomThread(world:World,spell:var SpellCast) =
  let caster=world.heroIndex(spell.heroId)
  var target:WorldObject
  if caster<0 or not world.spellTarget(spell.targetId,target):
    spell.resolved=true
    return
  spell.ends=world.tick+ticks(1)
  if not target.alive:spell.carrierHit=true
  if not spell.carrierHit:
    let step=referenceStep(1300)
    if within(spell.position,target.position,step):
      spell.position=target.position
      spell.carrierHit=true
      spell.impact=world.tick
      world.applyControl(target.id,StunControl,millisecondsToTicks(10),spell.heroId,MothHex.ord.int32)
    else:spell.position=spell.position+scaledPlanar(target.position-spell.position,step)
  let elapsed=(world.tick-spell.effectStarted)*TickMilliseconds
  while not spell.periodicDone and elapsed >= (spell.effectStep+1)*1000:
    inc spell.effectStep
    # The source re-reads rank on each periodic callback.
    let rank=world.heroes[caster].abilityLevels[PrimaryAbility]
    if rank<=0:
      spell.periodicDone=true
      break
    if rank>=2 and spell.effectStep==1:world.venomSlow(target.id,66)
    if rank>=3 and spell.effectStep==2:
      world.applyControl(target.id,StunControl,ticks(1),spell.heroId,MothHex.ord.int32)
    let delay=if rank==1:0 elif rank==2:1 else:2
    if spell.effectStep>delay:
      world.hitTarget(UnitHit,target.id,8*rank,spell.heroId,AbilityEffect,MothHex.ord.int32)
    if spell.effectStep==8+delay:
      spell.periodicDone=true
      break
  if spell.periodicDone and spell.carrierHit:
    spell.resolved=true
    spell.ends=world.tick+12

proc advanceTwilightLoom(world:World,spell:var SpellCast) =
  let caster=world.heroIndex(spell.heroId)
  if caster<0:
    spell.resolved=true
    return
  let team=world.heroes[caster].team
  let seconds=6+6*spell.level
  if spell.effectStep==0:
    for hero in world.heroes:
      if hero.hp>0 and hero.state!=Dying and
          within(spell.position,hero.position,referenceDistance(600)):
        spell.hitIds.add hero.id
        # NG4's initial TQI adds the appropriate helper without resetting an
        # already present ability's level. Opposite signs are separate AIde IDs.
        if hero.team==team:
          if hero.veil.loomPositive==0:hero.veil.loomPositive=100
        elif hero.veil.loomNegative==0:hero.veil.loomNegative= -100
        hero.veil.loomArmor=hero.veil.loomPositive+hero.veil.loomNegative
    spell.effectStep=1
  let elapsed=(world.tick-spell.effectStarted)*TickMilliseconds
  if elapsed>=seconds*1000:
    for id in spell.hitIds:
      let index=world.heroIndex(id)
      if index>=0:
        let hero=world.heroes[index]
        let removal=spell.effectStarted+ticks(seconds)+millisecondsToTicks(5100)
        # NF4 removes both helpers immediately on living heroes. For a corpse,
        # RUI/RQI remove them 5.1s later, even if the hero revives meanwhile.
        if (hero.hp>0 and hero.state!=Dying) or world.tick>=removal:
          hero.veil.clearLoomArmor()
        else:world.loomRemovals.add LoomRemoval(target:id,ends:removal)
    spell.resolved=true
    spell.ends=world.tick+12
    return
  let step=1+elapsed div 1000
  if step!=spell.effectStep:
    spell.effectStep=step
    for id in spell.hitIds:
      let index=world.heroIndex(id)
      if index>=0 and world.heroes[index].hp>0 and world.heroes[index].state!=Dying:
        let hero=world.heroes[index]
        # Later NG4 callbacks set levels only; an absent helper stays absent
        # after another cast's cleanup until a new spell adds it again.
        if hero.team==team:
          if hero.veil.loomPositive!=0:hero.veil.loomPositive=min(40'i32,step)*100
        elif hero.veil.loomNegative!=0:hero.veil.loomNegative= -min(40'i32,step)*100
        hero.veil.loomArmor=hero.veil.loomPositive+hero.veil.loomNegative
  spell.ends=world.tick+ticks(1)

proc resolveVeilSpell(world:World,spell:SpellCast):bool =
  if spell.ability notin {DreadTotem,AetherSiphon}:return false
  result=true
  let caster=world.heroIndex(spell.heroId)
  var target:WorldObject
  if caster<0 or not world.spellTarget(spell.targetId,target) or not target.alive:return
  let hero=world.heroes[caster]
  if target.faction!=hero.team.ord.int32 or world.spellBlocked(target.id,spell.ability):return
  let spec=spell.ability.abilitySpec(spell.level)
  if spell.ability==DreadTotem:
    let recipient=world.heroIndex(target.id)
    if recipient>=0:world.heroes[recipient].veil.graveTicks=ticks(5)
    return
  var visited:seq[int32]
  proc healAndBurst(id:int32) =
    var patient:WorldObject
    if not world.spellTarget(id,patient) or not patient.alive:return
    let unit=world.heroIndex(id)
    let creep=world.footmanIndex(id)
    if unit>=0:world.healHero(world.heroes[unit],spec.heal,hero.id,AbilityEffect,AetherSiphon.ord.int32)
    elif creep>=0:
      # Native life addition caps at maximum life, including its fraction.
      if int64(world.footmen[creep].hp)+spec.heal>world.footmen[creep].unitMaxHp:
        world.footmen[creep].damageRemainder=0
      world.footmen[creep].hp=min(world.footmen[creep].unitMaxHp,world.footmen[creep].hp+spec.heal)
    visited.add id
    template burst(enemy:untyped,hostile:bool) =
      if hostile and enemy.hp>0 and enemy.state!=Dying and
          within(patient.position,enemy.position,referenceDistance(210)):
        world.hitTarget(UnitHit,enemy.id,spec.damage,hero.id,AbilityEffect,AetherSiphon.ord.int32)
    for enemy in world.heroes:burst(enemy,enemy.team!=hero.team)
    for enemy in world.footmen:
      if not world.spellExcluded(enemy):burst(enemy,enemy.faction!=hero.team.ord.int32)
  proc nextPatient(point:WorldPoint):int32 =
    var candidates:seq[int32]
    for unit in world.heroes:
      if unit.team==hero.team and unit.hp>0 and unit.state!=Dying and unit.id notin visited and
          world.visible(hero.team,unit.position) and within(point,unit.position,referenceDistance(500)):
        candidates.add unit.id
    for unit in world.footmen:
      if unit.faction==hero.team.ord.int32 and unit.hp>0 and unit.state!=Dying and unit.id notin visited and
          not world.spellExcluded(unit) and world.visible(hero.team,unit.position) and
          within(point,unit.position,referenceDistance(500)):candidates.add unit.id
    candidates.sort()
    var selectedLife:int64
    for id in candidates:
      var unit:WorldObject
      discard world.spellTarget(id,unit)
      let index=world.heroIndex(id)
      let remainder=if index>=0:world.heroes[index].damageRemainder
        else:world.footmen[world.footmanIndex(id)].damageRemainder
      let life=int64(unit.hp)*10000-remainder
      if result==0:
        result=id
        selectedLife=life
      let maxHp=if index>=0:world.heroes[index].maxHp
        else:world.footmen[world.footmanIndex(id)].unitMaxHp
      if life<int64(maxHp)*10000:
        let selectedHero=world.heroIndex(result)>=0
        if (index>=0 and not selectedHero) or
            (index>=0 and selectedHero and life<selectedLife) or
            (not selectedHero and life<selectedLife):
          result=id
          selectedLife=life
  healAndBurst(hero.id)
  var previous=hero.position
  var selected=if target.id!=hero.id:target.id else:nextPatient(previous)
  for hop in 0 ..< spec.extraTargets:
    if selected==0:break
    var patient:WorldObject
    if not world.spellTarget(selected,patient):break
    previous=patient.position
    healAndBurst(selected)
    selected=nextPatient(previous)

proc resolveGroveSpell(world:World,spell:SpellCast):bool =
  if spell.ability notin {HealingBloom,KindredWisps,GolemSeed}: return false
  result=true
  let caster=world.heroIndex(spell.heroId)
  if caster < 0: return
  let hero=world.heroes[caster]
  let spec=spell.ability.abilitySpec(spell.level)
  if spell.ability==GolemSeed:
    template protect(unit:untyped,ally:bool) =
      if ally and unit.hp > 0 and unit.state != Dying and
          within(hero.position,unit.position,referenceDistance(600)):
        unit.grove.guardTicks=spec.durationTicks
        unit.grove.guardCaster=hero.id
        unit.grove.regeneration=0
    for ally in world.heroes: protect(ally,ally.team==hero.team)
    for creep in world.footmen.mitems:
      if not world.spellExcluded(creep): protect(creep,creep.faction==hero.team.ord.int32)
    return
  var target:WorldObject
  if not world.spellTarget(spell.targetId,target) or not target.alive or
      world.spellBlocked(spell.targetId,spell.ability): return
  let victim=world.heroIndex(spell.targetId)
  let creep=world.footmanIndex(spell.targetId)
  if victim < 0 and creep < 0: return
  if spell.ability==HealingBloom:
    if target.faction != hero.team.ord.int32: return
    if victim >= 0:
      if world.heroes[victim].hp > 1:
        world.healHero(world.heroes[victim],spec.heal,hero.id,AbilityEffect,HealingBloom.ord.int32)
    elif world.footmen[creep].hp > 1:
      if int64(world.footmen[creep].hp)+spec.heal>world.footmen[creep].unitMaxHp:
        world.footmen[creep].damageRemainder=0
      world.footmen[creep].hp=min(world.footmen[creep].unitMaxHp,world.footmen[creep].hp+spec.heal)
    template burst(unit:untyped,enemy:bool) =
      if enemy and unit.hp > 0 and unit.state != Dying and
          within(target.position,unit.position,referenceDistance(250)):
        world.hitTarget(UnitHit,unit.id,spec.damage,hero.id,AbilityEffect,HealingBloom.ord.int32)
    for enemy in world.heroes: burst(enemy,enemy.team!=hero.team)
    for enemy in world.footmen:
      if not world.spellExcluded(enemy): burst(enemy,enemy.faction!=hero.team.ord.int32)
  else:
    # AMS removes ordinary positive and negative buffs as immunity is applied.
    world.burstShell(spell.targetId)
    template shelter(unit:untyped) =
      unit.dispelDuskDebuffs()
      unit.frost.armorTicks=0
      unit.knight.rallyTicks=0
      unit.dusk.winterBoonTicks=0
      unit.grove.guardTicks=0
      unit.grove.regeneration=0
      when typeof(unit) is Hero:
        unit.cinder=CinderStatus()
        unit.ember.tempoTicks=0
        unit.ember.tempoSwing=false
        unit.ember.furnaceTicks=0
        unit.ember.furnaceDamage=0
      unit.grove.repelTicks=spec.durationTicks
    if victim >= 0:
      var recipient=world.heroes[victim]
      shelter(recipient)
    else: shelter(world.footmen[creep])

proc resolveEmberSpell(world:World,spell:SpellCast):bool =
  if spell.ability notin {MoltenFist,WingedBoot,VolcanicEruption}:return false
  result=true
  let caster=world.heroIndex(spell.heroId)
  if caster<0:return
  let hero=world.heroes[caster]
  let spec=spell.ability.abilitySpec(spell.level)
  case spell.ability
  of MoltenFist:
    template shock(unit:untyped,enemy:bool) =
      if enemy and unit.hp>0 and unit.state!=Dying and
          within(hero.position,unit.position,spec.range) and
          not world.spellBlocked(unit.id,MoltenFist):
        world.hitTarget(UnitHit,unit.id,spec.damage,hero.id,AbilityEffect,MoltenFist.ord.int32)
        unit.ember.shockTicks=spec.durationTicks
        unit.ember.shockPercent=spec.slowPercent
    for unit in world.heroes:shock(unit,unit.team!=hero.team)
    for unit in world.footmen.mitems:
      if not world.spellExcluded(unit):shock(unit,unit.faction!=hero.team.ord.int32)
  of WingedBoot:
    hero.ember.tempoTicks=spec.durationTicks
    hero.ember.tempoStarts=0
    hero.ember.tempoLimit=spec.extraTargets
  of VolcanicEruption:
    hero.ember.furnaceTicks=spec.durationTicks
    hero.ember.furnaceMilliseconds=0
    hero.ember.furnaceDamage=0
  else:discard

proc updateGuardianMechanics*(world:World) =
  var write=0
  var pending:seq[tuple[source,target,damage:int32]]
  for read in 0 ..< world.grudges.len:
    var timer=world.grudges[read]
    let h=world.heroIndex(timer.target)
    let c=world.footmanIndex(timer.target)
    if (h>=0 and world.heroes[h].hp<=0) or (c>=0 and world.footmen[c].hp<=0) or (h<0 and c<0):continue
    while timer.pulses<timer.limit and world.tick>=timer.next:
      let spec=SearingGrudge.abilitySpec(timer.rank)
      inc timer.pulses
      if timer.pulses==timer.limit:
        # N23 removes the shared slow helper before its last damage callback.
        if h>=0:world.heroes[h].guardian.hungerTicks=0
        else:world.footmen[c].guardian.hungerTicks=0
      pending.add (timer.source,timer.target,spec.damage)
      timer.next=timer.started+millisecondsToTicks(1000*(timer.pulses+1))
    if timer.pulses<timer.limit:
      world.grudges[write]=timer
      inc write
  world.grudges.setLen(write)
  # Kill callbacks can remove other curses; finish compaction before damage.
  for hit in pending:
    world.hitTarget(UnitHit,hit.target,hit.damage,hit.source,AbilityEffect,SearingGrudge.ord.int32)
  for hero in world.heroes:
    if hero.guardian.tauntTicks>0:
      hero.clearHeroOrders()
      hero.stopHeroPath()
      hero.attackObjectId=hero.guardian.tauntSource
    if hero.class!=IronGuardian or hero.abilityLevels[SecondaryAbility]<=0:continue
    if world.tick >= hero.guardian.auraClockStarts:
      hero.guardian.auraMilliseconds+=TickMilliseconds
    if hero.guardian.auraMilliseconds<100:continue
    hero.guardian.auraMilliseconds-=100
    var count=0
    for enemy in world.heroes:
      if enemy.team!=hero.team and enemy.hp>0 and enemy.guardian.hungerTicks>0 and
          within(WorldPoint(),enemy.position,referenceDistance(9999)):inc count
    for enemy in world.footmen:
      if enemy.faction!=hero.team.ord.int32 and enemy.hp>0 and enemy.guardian.hungerTicks>0 and
          within(WorldPoint(),enemy.position,referenceDistance(9999)):inc count
    hero.guardian.hungerMovePercent=int32(min(count,6)*8)

proc guardianAttackStart*(world:World,source,target:int32) =
  let victim=world.heroIndex(target)
  if victim<0:return
  let hero=world.heroes[victim]
  if hero.class!=IronGuardian or hero.hp<=0 or hero.state==Dying or
      hero.abilityLevels[PassiveAbility]<=0:return
  let attacker=world.heroIndex(source)
  let creep=world.footmanIndex(source)
  if (attacker<0 and creep<0) or
      (attacker>=0 and world.heroes[attacker].team==hero.team) or
      (creep>=0 and world.footmen[creep].faction==hero.team.ord.int32):return
  # The map explicitly rolls GetRandomReal before checking its cooldown flag.
  let procRoll=world.rng.below(1000000)<170000
  if not procRoll or hero.guardian.spinTicks>0:return
  let spec=ReprisalWhirl.abilitySpec(hero.abilityLevels[PassiveAbility])
  hero.guardian.spinTicks=spec.cooldownTicks
  if world.casts.len<512:
    world.casts.add SpellCast(ability:ReprisalWhirl,level:hero.abilityLevels[PassiveAbility],
      heroLevel:hero.level,heroId:hero.id,origin:hero.position,position:hero.position,
      started:world.tick,impact:world.tick,ends:world.tick+millisecondsToTicks(600),
      released:true,resolved:true)
  template spin(unit:untyped,enemy:bool) =
    if enemy and unit.hp>0 and unit.state!=Dying and within(hero.position,unit.position,spec.range):
      world.hitTarget(UnitHit,unit.id,spec.damage,hero.id,AbilityEffect,ReprisalWhirl.ord.int32)
  for unit in world.heroes:spin(unit,unit.team!=hero.team)
  for unit in world.footmen:
    if not world.spellExcluded(unit):spin(unit,unit.faction!=hero.team.ord.int32)

proc resolveGuardianSpell(world:World,spell:SpellCast):bool =
  if spell.ability notin {IronChallenge,SearingGrudge}:return false
  result=true
  let caster=world.heroIndex(spell.heroId)
  if caster<0:return
  let hero=world.heroes[caster]
  let spec=spell.ability.abilitySpec(spell.level)
  if spell.ability==IronChallenge:
    hero.guardian.callTicks=spec.durationTicks
    template taunt(unit:untyped,enemy:bool) =
      if enemy and unit.hp>0 and unit.state!=Dying and within(hero.position,unit.position,spec.range):
        unit.guardian.tauntTicks=spec.durationTicks
        unit.guardian.tauntSource=hero.id
    for unit in world.heroes:
      taunt(unit,unit.team!=hero.team)
      if unit.guardian.tauntTicks>0:world.interruptPortal(unit)
    for unit in world.footmen.mitems:
      if not world.spellExcluded(unit):
        taunt(unit,unit.faction!=hero.team.ord.int32)
        if unit.guardian.tauntTicks>0 and unit.camp>0:
          world.camps[unit.camp-1].state=FightingCamp
          world.camps[unit.camp-1].targetId=hero.id
          world.camps[unit.camp-1].lastSeenTick=world.tick
  else:
    for i in countdown(world.grudges.high,0):
      if world.grudges[i].source==hero.id and world.grudges[i].target==spell.targetId:world.grudges.delete(i)
    world.grudges.add GrudgeTimer(source:hero.id,target:spell.targetId,rank:spell.level,
      started:world.tick,next:world.tick+ticks(1),limit:10+3*(spell.level-1))
    let h=world.heroIndex(spell.targetId)
    let c=world.footmanIndex(spell.targetId)
    if h>=0:world.heroes[h].guardian.hungerTicks=spec.durationTicks
    elif c>=0:world.footmen[c].guardian.hungerTicks=spec.durationTicks

proc advanceSeveringVerdict(world:World,spell:var SpellCast) =
  let caster=world.heroIndex(spell.heroId)
  var target:WorldObject
  if caster<0 or not world.spellTarget(spell.targetId,target) or not target.alive:
    spell.resolved=true
    return
  let hero=world.heroes[caster]
  let spec=SeveringVerdict.abilitySpec(spell.level)
  if spell.effectStep==0:
    let h=world.heroIndex(target.id)
    let c=world.footmanIndex(target.id)
    let life=if h>=0:int64(world.heroes[h].hp)*10000-world.heroes[h].damageRemainder
      else:int64(world.footmen[c].hp)*10000-world.footmen[c].damageRemainder
    if life<=int64(spec.bonusPercent)*10000:
      # Native 100M killing blow is adapted as a lethal, mitigation-free impact.
      world.hitTarget(UnitHit,target.id,target.hp+1,hero.id,Execution,SeveringVerdict.ord.int32)
      for ally in world.heroes:
        if ally.team==hero.team and ally.hp>0 and within(hero.position,ally.position,referenceDistance(625)):
          ally.guardian.victoryTicks=ticks(6)
      spell.resolved=true
      spell.impact=world.tick
    else:
      spell.effectStep=1
      spell.impact=world.tick+spec.effectDelayTicks
    return
  if world.tick>=spell.impact:
    if not world.spellImmune(target.id):
      world.hitTarget(UnitHit,target.id,spec.damage,hero.id,AbilityEffect,SeveringVerdict.ord.int32)
    spell.resolved=true

proc resolveHexSpell(world:World,spell:var SpellCast):bool
proc resolveWinterSpell(world:World,spell:var SpellCast):bool

proc resolveSpell(world: World, spell: var SpellCast) =
  ## Resolves one area or single-target impact exactly once.
  spell.resolved = true
  if spell.ability==GaleSlash:
    world.resolveUmbralStep(spell)
    return
  if world.resolveHexSpell(spell):return
  if world.resolveWinterSpell(spell):return
  if world.resolveGuardianSpell(spell):return
  if world.resolveEmberSpell(spell):return
  if world.resolveVeilSpell(spell):return
  if world.resolveGroveSpell(spell): return
  if spell.ability == MeteorStrike:
    let caster = world.heroIndex(spell.heroId)
    if caster < 0: return
    let team = world.heroes[caster].team
    template flare(unit: untyped, enemy: bool) =
      if enemy and unit.hp > 0 and unit.state != Dying and
          within(spell.position,unit.position,referenceDistance(225)):
        world.hitSpellTarget(spell,unit.id)
    for hero in world.heroes: flare(hero,hero.team != team)
    for creep in world.footmen:
      if not world.spellExcluded(creep): flare(creep,creep.faction != team.ord.int32)
    return
  if spell.ability == RicochetDisc:
    world.resolveHushfield(spell)
    return
  if world.resolveFrostSpell(spell): return
  if world.resolveKnightSpell(spell): return
  if world.resolveDuskSpell(spell): return
  let spec = spell.ability.abilitySpec(spell.level, spell.heroLevel)
  if spec.casting == SelfCast:
    world.hitSpellTarget(spell, spell.heroId)
    return
  if spec.casting != AreaCast and spell.targetId != 0:
    world.hitSpellTarget(spell, spell.targetId)
    return
  var
    footprint = spec.area
    frame = spell
    nearest = int64.high
    nearestId = 0'i32
    nearestPosition: WorldPoint
  if spec.casting != AreaCast:
    footprint = FxArea(
      shape: CapsuleFootprint, width: 30_000, height: 120_000,
      length: max(30_000'i32, int32(integerSqrt(
        distanceSquared(spell.origin, spell.position))))
    )
    frame.position = spell.origin
  template affect(id: int32, position: WorldPoint) =
    if frame.spellContains(footprint, position):
      if spec.casting == AreaCast:
        world.hitSpellTarget(spell, id)
      else:
        var target: WorldObject
        let caster = world.heroIndex(spell.heroId)
        if caster >= 0 and world.spellTarget(id, target) and target.alive and
          target.faction != world.heroes[caster].team.ord.int32:
            let distance = distanceSquared(spell.origin, position)
            if distance < nearest or (distance == nearest and
              targetBefore(position, id, nearestPosition, nearestId,
                world.heroes[caster].team)):
                nearest = distance
                nearestId = id
                nearestPosition = position
  for hero in world.heroes:
    affect(hero.id, hero.position)
  if spec.damage > 0:
    for footmanSlot in 0 ..< world.footmen.len:
      let footman {.cursor.} = world.footmen[footmanSlot]
      affect(footman.id, footman.position)
    for towerSlot in 0 ..< world.buildings.len:
      let tower {.cursor.} = world.buildings[towerSlot]
      affect(tower.id, tower.position)
    for fort in world.forts:
      affect(fort.id, fort.center)
  if nearestId != 0:
    world.hitSpellTarget(spell, nearestId)

proc advanceEmberwake(world: World, spell: var SpellCast) =
  let spec = FrostLance.abilitySpec(spell.level)
  let elapsed = max(0'i32,world.tick - spell.started - spec.castTicks)
  let caster = world.heroIndex(spell.heroId)
  if caster < 0:
    spell.resolved = true
    return
  let team = world.heroes[caster].team
  let length = referenceDistance(800)
  let firstDistance = min(length,max(0'i32,elapsed - 1) * spec.projectileSpeed)
  let lastDistance = min(length,elapsed * spec.projectileSpeed)
  let heading = WorldPoint(x:spell.direction.x,z:spell.direction.z)
  # Native AOsh starts the wave one initial radius ahead of its caster.
  let first = spell.origin + scaledPlanar(heading,referenceDistance(275) + firstDistance)
  let last = spell.origin + scaledPlanar(heading,referenceDistance(275) + lastDistance)
  let firstRadius = referenceDistance(275) - int32(int64(referenceDistance(125)) * firstDistance div length)
  let lastRadius = referenceDistance(275) - int32(int64(referenceDistance(125)) * lastDistance div length)
  proc swept(point:WorldPoint, unitRadius:int32):bool =
    let dx = int64(last.x - first.x)
    let dz = int64(last.z - first.z)
    let dr = int64(lastRadius - firstRadius)
    let denominator = dx*dx + dz*dz - dr*dr
    var center = first
    var radius = int64(firstRadius + unitRadius)
    if denominator > 0:
      let numerator = clamp(int64(point.x-first.x)*dx + int64(point.z-first.z)*dz + int64(firstRadius + unitRadius)*dr,0'i64,denominator)
      center.x += int32(dx*numerator div denominator)
      center.z += int32(dz*numerator div denominator)
      radius += dr*numerator div denominator
    let x=int64(point.x-center.x)
    let z=int64(point.z-center.z)
    x*x+z*z <= radius*radius
  let remaining=if spec.maxTotalDamage>0:
    max(0'i64,int64(spec.maxTotalDamage)*10000-spell.waveDamageSpent)
    else:int64.high
  var victims:seq[int32]
  template collect(unit: untyped, enemy: bool) =
    let radius = if unit.body.radius > 0'fx: tilesToWorld(unit.body.radius,WorldScale)
      else: referenceDistance(when typeof(unit) is Hero: 24 else: 16)
    if enemy and unit.hp > 0 and unit.state != Dying and unit.id notin spell.hitIds and not world.spellBlocked(unit.id,FrostLance) and swept(unit.position,radius):
      victims.add unit.id
  if remaining>0:
    for hero in world.heroes: collect(hero,hero.team != team)
    for creep in world.footmen:
      if not world.spellExcluded(creep): collect(creep,creep.faction != team.ord.int32)
  if victims.len>0:
    # AOsh shares a frame's remaining nominal budget across its new victims.
    # Spend before mitigation; shields/resistance do not refund wave capacity.
    let budget=min(remaining,int64(spec.damage)*10000*victims.len.int64)
    let share=budget div victims.len.int64
    let extra=int(budget mod victims.len.int64)
    victims.sort() # Stable one-ten-thousandth remainder allocation by actor ID.
    spell.waveDamageSpent+=budget
    for i,id in victims:
      spell.hitIds.add id
      let amount=share+(if i<extra:1'i64 else:0'i64)
      world.hitTarget(UnitHit,id,int32(amount div 10000),spell.heroId,
        AbilityEffect,FrostLance.ord.int32,fraction=int32(amount mod 10000))
  if lastDistance >= length:
    spell.resolved = true
    spell.ends = world.tick + 12

proc advanceGroundShot(world: World, spell: var SpellCast) =
  ## Sweeps one tick of projectile travel and stops at the first enemy.
  let
    spec = spell.ability.abilitySpec(spell.level, spell.heroLevel)
    start = spell.started + spec.castTicks
    duration = max(1'i32, spell.impact - start)
    elapsed = clamp(world.tick - start, 0'i32, duration)
    previous = max(0'i32, elapsed - 1)
    caster = world.heroIndex(spell.heroId)
    origin = spell.origin
    destination = spell.position
  if elapsed == 0 or caster < 0:
    return
  proc travel(ticks: int32): WorldPoint =
    ## Interpolates one authoritative projectile position with integers.
    result.x = origin.x + int32(
      int64(destination.x - origin.x) * ticks div duration
    )
    result.y = origin.y + int32(
      int64(destination.y - origin.y) * ticks div duration
    )
    result.z = origin.z + int32(
      int64(destination.z - origin.z) * ticks div duration
    )
  let
    first = travel(previous)
    last = travel(elapsed)
    distance = int32(integerSqrt(distanceSquared(first, last)))
    radius = 15_000'i32
    footprint = FxArea(
      shape: CapsuleFootprint,
      width: radius * 2,
      length: distance + radius * 2,
      height: 120_000
    )
  var
    frame = spell
    nearest = int64.high
    nearestId = 0'i32
    nearestPosition: WorldPoint
  frame.position = first - scaledPlanar(
    WorldPoint(x: spell.direction.x, z: spell.direction.z), radius
  )
  template consider(id: int32, position: WorldPoint) =
    if frame.spellContains(footprint, position):
      var target: WorldObject
      if world.spellTarget(id, target) and target.alive and
        target.faction != world.heroes[caster].team.ord.int32:
          let distance = distanceSquared(first, position)
          if distance < nearest or (distance == nearest and
            targetBefore(position, id, nearestPosition, nearestId,
              world.heroes[caster].team)):
              nearest = distance
              nearestId = id
              nearestPosition = position
  for hero in world.heroes:
    consider(hero.id, hero.position)
  for footmanSlot in 0 ..< world.footmen.len:
    let footman {.cursor.} = world.footmen[footmanSlot]
    consider(footman.id, footman.position)
  for towerSlot in 0 ..< world.buildings.len:
    let tower {.cursor.} = world.buildings[towerSlot]
    consider(tower.id, tower.position)
  for fort in world.forts:
    consider(fort.id, fort.center)
  if nearestId != 0:
    world.hitSpellTarget(spell, nearestId)
    spell.resolved = true
    spell.position = last
    spell.impact = world.tick
    spell.ends = world.tick + 12
  elif world.tick >= spell.impact:
    spell.resolved = true

proc applyCritterCurse*(world:World,target,source,rank:int32) =
  if rank<=0 or world.spellBlocked(target,CritterCurse):return
  let duration=CritterCurse.abilitySpec(rank).durationTicks
  template curse(unit:untyped) =
    if unit.hp>0 and unit.state!=Dying:
      unit.hexState.ends=max(unit.hexState.ends,world.tick+duration)
      unit.hexState.ticks=unit.hexState.ends-world.tick
      unit.swingTicks= -1
      world.applyControl(target,SilenceControl,unit.hexState.ticks,source,CritterCurse.ord.int32)
  let h=world.heroIndex(target)
  let c=world.footmanIndex(target)
  if h>=0:
    let hero=world.heroes[h]
    curse(hero)
    hero.castPoseUntil=0
    hero.hasQueuedCast=false
    hero.attackObjectId=0
    world.interruptPortal(hero)
  elif c>=0:curse(world.footmen[c])

proc landRiftspikes(world:World,impact:SpikeImpact) =
  let spec=Riftspikes.abilitySpec(impact.rank)
  world.hitTarget(UnitHit,impact.target,spec.damage,impact.source,AbilityEffect,Riftspikes.ord.int32)
  world.applyControl(impact.target,StunControl,spec.controlTicks,impact.source,Riftspikes.ord.int32)

proc updateHexMechanics*(world:World) =
  template state(unit:untyped) =
    unit.hexState.airTicks=0
    if unit.hp<=0 or world.spellImmune(unit.id) or world.tick>=unit.hexState.ends:
      if unit.controls[SilenceControl].ends==unit.hexState.ends:
        unit.controls[SilenceControl]=ControlTimer()
      unit.hexState.ticks=0;unit.hexState.ends=0
    else:unit.hexState.ticks=unit.hexState.ends-world.tick
  for hero in world.heroes:
    state(hero)
    if hero.hexState.excessMana:
      let channel=hero.hexState.drainEnds==hero.castPoseUntil and hero.hexState.drainEnds>world.tick
      if not channel and hero.mana>hero.maxMana:
        hero.mana-=min(hero.mana-hero.maxMana,fractionalRegen(300,world.tick))
      if hero.mana<=hero.maxMana:hero.hexState.excessMana=false
  for creep in world.footmen.mitems:state(creep)
  var write=0
  var landings:seq[SpikeImpact]
  for impact in world.spikeImpacts:
    let h=world.heroIndex(impact.target)
    let c=world.footmanIndex(impact.target)
    if h<0 and c<0:continue
    if world.tick>=impact.lands:
      landings.add impact
      continue
    # IK1/IY1 retain the unit handle until landing, including through death.
    # Keep the callback, but do not publish airborne action locks on a corpse.
    if h>=0:
      if world.heroes[h].hp>0 and world.heroes[h].state!=Dying:
        world.heroes[h].hexState.airTicks=max(world.heroes[h].hexState.airTicks,impact.lands-world.tick)
    elif world.footmen[c].hp>0 and world.footmen[c].state!=Dying:
      world.footmen[c].hexState.airTicks=max(world.footmen[c].hexState.airTicks,impact.lands-world.tick)
    world.spikeImpacts[write]=impact
    inc write
  world.spikeImpacts.setLen(write)
  for impact in landings:world.landRiftspikes(impact)

proc riftspikeLift*(world:World,id:int32):int32 =
  ## Presentation offset only: IY1 sets 375-(callback-13)^2 reference units.
  ## Derive the phase from retained landings so seeks need no extra state.
  if world.spikeImpacts.len==0:return
  for impact in world.spikeImpacts:
    if impact.target==id and world.tick<impact.lands:
      let elapsedHalfMs=(world.tick-impact.liftStarted)*TickMilliseconds*2-impact.liftSubtick
      let callback=max(0'i32,elapsedHalfMs) div 40
      if callback>0 and callback<26:
        let offset=callback-13
        result=referenceDistance(375-offset*offset)
      else:result=0
      # Later registered flights own the visual pose when lifts overlap.
  if result==0:return
  let h=world.heroIndex(id)
  if h>=0:
    if world.heroes[h].hp<=0 or world.heroes[h].state==Dying:result=0
  else:
    let c=world.footmanIndex(id)
    if c<0 or world.footmen[c].hp<=0 or world.footmen[c].state==Dying:result=0

proc resolveHexSpell(world:World,spell:var SpellCast):bool =
  if spell.ability!=CritterCurse:return false
  world.applyCritterCurse(spell.targetId,spell.heroId,spell.level)
  true

proc advanceRiftspikes(world:World,spell:var SpellCast) =
  let caster=world.heroIndex(spell.heroId)
  if caster<0:
    spell.resolved=true
    return
  let team=world.heroes[caster].team
  while spell.effectStep<7 and (world.tick-spell.effectStarted)*TickMilliseconds*2 >= (spell.effectStep+1)*125:
    inc spell.effectStep
    let point=spell.origin+scaledPlanar(WorldPoint(x:spell.direction.x,z:spell.direction.z),referenceDistance(100*spell.effectStep))
    spell.position=point
    template spike(unit:untyped,enemy:bool) =
      if enemy and unit.hp>0 and unit.state!=Dying and unit.id notin spell.hitIds and
          not world.spellBlocked(unit.id,Riftspikes) and within(point,unit.position,referenceDistance(150)):
        spell.hitIds.add unit.id
        # O11 contact is step * 62.5ms; IK1's flight ends 520ms later.
        # Keep half-millisecond phase instead of rounding both intervals.
        const HalfMsPerTick=TickMilliseconds*2
        let contact=spell.effectStep*125
        let impact=SpikeImpact(source:spell.heroId,target:unit.id,rank:spell.level,
          liftStarted:spell.effectStarted+contact div HalfMsPerTick,
          liftSubtick:contact mod HalfMsPerTick,
          lands:spell.effectStarted+(contact+1040+HalfMsPerTick-1) div HalfMsPerTick)
        if impact.lands<=world.tick:
          world.landRiftspikes(impact)
        else:
          world.spikeImpacts.add impact
          unit.hexState.airTicks=impact.lands-world.tick
          world.applyControl(unit.id,StunControl,unit.hexState.airTicks,spell.heroId,Riftspikes.ord.int32)
        when typeof(unit) is Hero:
          unit.castPoseUntil=0
          unit.hasQueuedCast=false
    for hero in world.heroes:spike(hero,hero.team!=team)
    for creep in world.footmen.mitems:spike(creep,creep.faction!=team.ord.int32)
  if spell.effectStep==7:
    spell.resolved=true
    spell.ends=world.tick+12
  else:spell.ends=world.tick+ticks(1)

proc advanceAetherLeech(world:World,spell:var SpellCast) =
  let i=world.heroIndex(spell.heroId)
  let victim=world.heroIndex(spell.targetId)
  let creep=world.footmanIndex(spell.targetId)
  if i<0:
    spell.resolved=true
    return
  let hero=world.heroes[i]
  let deadline=spell.effectStarted+ticks(4)
  template finish() =
    spell.resolved=true
    spell.ends=world.tick+12
    if hero.hexState.drainEnds==deadline:hero.hexState.drainEnds=0
    if hero.castPoseUntil==deadline:hero.castPoseUntil=0
  if (victim<0 and creep<0) or world.unitMaxMana(spell.targetId)<=0 or
      (creep>=0 and world.footmen[creep].siege) or
      hero.hp<=0 or hero.state==Dying or hero.castSerial!=spell.serial or
      hero.castPoseUntil!=deadline or hero.controls[StunControl].ends>world.tick or
      hero.hexState.airTicks>0 or hero.hexState.ticks>0 or
      hero.controls[SilenceControl].ends>world.tick or hero.hexState.airTicks>0 or hero.hexState.ticks>0 or hero.guardian.tauntTicks>0:
    finish()
    return
  template transfer(target:untyped,resource:untyped) =
    if target.hp<=0 or target.state==Dying or world.spellBlocked(target.id,AetherLeech) or
        not within(hero.position,target.position,referenceDistance(1200)):
      finish()
      return
    while spell.effectStep<16 and world.tick>=spell.effectStarted+millisecondsToTicks(250*(spell.effectStep+1)):
      inc spell.effectStep
      let amount=min(AetherLeech.abilitySpec(spell.level).bonusPercent div 4,
        min(max(0'i32,resource),max(0'i32,hero.maxMana*2-hero.mana)))
      let old=resource
      let before=hero.mana
      resource-=amount
      hero.mana+=amount
      if hero.mana>hero.maxMana:hero.hexState.excessMana=true
      when defined(replayEvents):
        world.valueEvent(ManaChanged,hero.id,target.id,AbilityEffect,AetherLeech.ord.int32,old,resource,-amount)
        world.valueEvent(ManaChanged,hero.id,hero.id,AbilityEffect,AetherLeech.ord.int32,before,hero.mana,amount)
  if victim>=0:
    let target=world.heroes[victim]
    transfer(target,target.mana)
  else:
    transfer(world.footmen[creep],world.footmen[creep].neutralCast.mana)
  if world.tick>=deadline:finish()
  else:spell.ends=deadline+12

proc updateWinterMechanics*(world:World) =
  var best:array[Team,int32]
  for hero in world.heroes:
    if hero.class==FrostWarden and hero.hp>0 and hero.state!=Dying:
      best[hero.team]=max(best[hero.team],hero.abilityLevels[PassiveAbility])
  for hero in world.heroes:
    hero.winter.novaTicks=max(0'i32,hero.winter.novaTicks-1)
    hero.winter.fieldTicks=max(0'i32,hero.winter.fieldTicks-1)
    hero.winter.bindTicks=0
    if world.spellImmune(hero.id):
      hero.winter.novaTicks=0;hero.winter.fieldTicks=0
    hero.winter.auraTicks=max(0'i32,hero.winter.auraTicks-1)
    if hero.winter.auraTicks==0:hero.winter.auraRank=0
    if hero.hp>0 and best[hero.team]>=hero.winter.auraRank and best[hero.team]>0:
      hero.winter.auraRank=best[hero.team]
      hero.winter.auraTicks=ticks(2)
    if hero.hp<=0:
      hero.winter.novaTicks=0;hero.winter.fieldTicks=0
      hero.winter.auraRank=0;hero.winter.auraTicks=0
    if hero.class==FrostWarden:
      let rank=hero.abilityLevels[PassiveAbility]
      if rank>0 and not hero.winter.selfStarted:
        # Preconfigured fixtures/authoring worlds have no skill-learning event.
        hero.winter.selfStarted=true
        hero.winter.selfLearnTick=world.tick-1
      if hero.winter.selfStarted:
        # An update in the learning command's tick has no elapsed time.
        if world.tick != hero.winter.selfLearnTick:
          hero.winter.selfMilliseconds+=TickMilliseconds
        while hero.winter.selfMilliseconds>=250:
          hero.winter.selfMilliseconds-=250
          if hero.hp>0 and hero.state!=Dying and rank>0:
            if hero.mana>=hero.maxMana:
              hero.winter.selfRemainder=0
            else:
              hero.winter.selfRemainder+=(rank+1)*1250
              let mana=hero.winter.selfRemainder div 10000
              hero.winter.selfRemainder=hero.winter.selfRemainder mod 10000
              if mana>0:world.restoreMana(hero,mana,hero.id,AbilityEffect,Winterwell.ord.int32)
  for creep in world.footmen.mitems:
    creep.winter.novaTicks=max(0'i32,creep.winter.novaTicks-1)
    creep.winter.fieldTicks=max(0'i32,creep.winter.fieldTicks-1)
    creep.winter.bindTicks=0
    if world.spellImmune(creep.id):
      creep.winter.novaTicks=0;creep.winter.fieldTicks=0
  var write=0
  var hits:seq[tuple[source,target:int32]]
  for original in world.winterBinds:
    var binding=original
    let h=world.heroIndex(binding.target)
    let c=world.footmanIndex(binding.target)
    if h<0 and c<0:continue
    if world.spellBlocked(binding.target,RimePrison):
      if h>=0 and world.heroes[h].controls[RootControl].ends==binding.ends:
        world.heroes[h].controls[RootControl]=ControlTimer()
      elif c>=0 and world.footmen[c].controls[RootControl].ends==binding.ends:
        world.footmen[c].controls[RootControl]=ControlTimer()
      continue
    let life=if h>=0:world.heroes[h].hp else:world.footmen[c].hp
    let serial=if h>=0:world.heroes[h].venom.dispelSerial else:world.footmen[c].venom.dispelSerial
    if life<=0 or serial!=binding.serial:continue
    while world.tick>=binding.next and binding.next<binding.ends:
      hits.add (binding.source,binding.target)
      inc binding.pulses
      binding.next=binding.started+millisecondsToTicks(1000*(binding.pulses+1))
    if world.tick>=binding.ends:continue
    if h>=0:world.heroes[h].winter.bindTicks=binding.ends-world.tick
    else:world.footmen[c].winter.bindTicks=binding.ends-world.tick
    world.winterBinds[write]=binding
    inc write
  world.winterBinds.setLen(write)
  for hit in hits:world.hitTarget(UnitHit,hit.target,70,hit.source,AbilityEffect,RimePrison.ord.int32)

proc resolveWinterSpell(world:World,spell:var SpellCast):bool =
  if spell.ability notin {GlacialBloom,RimePrison}:return false
  result=true
  let caster=world.heroIndex(spell.heroId)
  if caster<0:return
  let team=world.heroes[caster].team
  let spec=spell.ability.abilitySpec(spell.level)
  if spell.ability==GlacialBloom:
    template nova(unit:untyped,enemy:bool) =
      if enemy and unit.hp>0 and unit.state!=Dying and
          within(spell.position,unit.position,referenceDistance(400)) and not world.spellBlocked(unit.id,GlacialBloom):
        unit.winter.novaTicks=max(unit.winter.novaTicks,spec.durationTicks)
        world.hitTarget(UnitHit,unit.id,spec.damage,spell.heroId,AbilityEffect,GlacialBloom.ord.int32)
    for hero in world.heroes:nova(hero,hero.team!=team)
    for creep in world.footmen.mitems:nova(creep,creep.faction!=team.ord.int32)
  else:
    let h=world.heroIndex(spell.targetId)
    let c=world.footmanIndex(spell.targetId)
    if (h<0 and c<0) or world.spellBlocked(spell.targetId,RimePrison):return
    let duration=if h>=0:spec.durationTicks else:ticks(10)
    let serial=if h>=0:world.heroes[h].venom.dispelSerial else:world.footmen[c].venom.dispelSerial
    for i in countdown(world.winterBinds.high,0):
      if world.winterBinds[i].target==spell.targetId:world.winterBinds.delete(i)
    world.winterBinds.add WinterBind(source:spell.heroId,target:spell.targetId,started:world.tick,
      next:world.tick+millisecondsToTicks(1000),ends:world.tick+duration,serial:serial)
    if h>=0:world.heroes[h].winter.bindTicks=duration
    else:world.footmen[c].winter.bindTicks=duration
    world.applyControl(spell.targetId,RootControl,duration,spell.heroId,RimePrison.ord.int32)
    world.hitTarget(UnitHit,spell.targetId,70,spell.heroId,AbilityEffect,RimePrison.ord.int32)

proc winterExplosionPoint*(world:World,center:WorldPoint,step:int32):WorldPoint =
  # Source first timer evaluation is quadrant 2, then 3, 4, 1.
  let milliDegrees=(step mod 4)*90000+world.rng.below(90000)
  let angle=Fixed(int32(int64(milliDegrees)*int32(FixedPi) div 180000))
  let dir=motions.direction(angle)
  let radius=int64(140000+world.rng.below(570001))*WorldScale div 128000
  result=center
  result.x+=int32(int64(int32(dir.x))*radius div 65536)
  result.z+=int32(int64(int32(dir.y))*radius div 65536)

proc refreshShatterstormSlow(world:World,hero:Hero) =
  # T72 applies the nearby slow before both its timer and endcast branches.
  template refresh(unit:untyped,enemy:bool) =
    if enemy and unit.hp>0 and unit.state!=Dying and
        not world.spellBlocked(unit.id,Shatterstorm) and
        within(hero.position,unit.position,referenceDistance(710)):
      unit.winter.fieldTicks=ticks(1)
  for enemy in world.heroes:refresh(enemy,enemy.team!=hero.team)
  for creep in world.footmen.mitems:refresh(creep,creep.faction!=hero.team.ord.int32)

proc advanceShatterstorm(world:World,spell:var SpellCast) =
  let i=world.heroIndex(spell.heroId)
  if i<0:
    spell.resolved=true
    return
  let hero=world.heroes[i]
  let deadline=spell.effectStarted+ticks(7)
  template finish() =
    world.refreshShatterstormSlow(hero)
    # Endcast runs the random-selection preamble but creates no explosion.
    discard world.winterExplosionPoint(hero.position,spell.effectStep+1)
    spell.resolved=true
    spell.ends=world.tick+12
    if hero.winter.channelEnds==deadline:hero.winter.channelEnds=0
    if hero.castPoseUntil==deadline:hero.castPoseUntil=0
  if hero.hp<=0 or hero.state==Dying or hero.castSerial!=spell.serial or
      hero.castPoseUntil!=deadline or hero.controls[StunControl].ends>world.tick or
      hero.controls[SilenceControl].ends>world.tick or hero.guardian.tauntTicks>0:
    finish()
    return
  while spell.effectStep<70 and world.tick>=spell.effectStarted+millisecondsToTicks((spell.effectStep+1)*100):
    inc spell.effectStep
    world.refreshShatterstormSlow(hero)
    let point=world.winterExplosionPoint(hero.position,spell.effectStep)
    spell.position=point
    template strike(unit:untyped,enemy:bool) =
      if enemy and unit.hp>0 and unit.state!=Dying and not world.spellBlocked(unit.id,Shatterstorm):
        if within(point,unit.position,referenceDistance(255)):
          world.hitTarget(UnitHit,unit.id,spell.ability.abilitySpec(spell.level).damage,
            hero.id,AbilityEffect,Shatterstorm.ord.int32)
    for enemy in world.heroes:strike(enemy,enemy.team!=hero.team)
    for creep in world.footmen.mitems:strike(creep,creep.faction!=hero.team.ord.int32)
  if world.tick>=deadline:finish()
  else:spell.ends=deadline+12

proc releaseStormPulse(world:World,spell:SpellCast) =
  if spell.ability notin {CircuitSurge,SkyfireBolt,TempestReckoning}:return
  let index=world.heroIndex(spell.heroId)
  if index<0:return
  let caster=world.heroes[index]
  let rank=caster.abilityLevels[PassiveAbility]
  if rank>0:
    let spec=Stormfield.abilitySpec(rank)
    template pulse(unit:untyped,enemy:bool) =
      if enemy and unit.hp>0 and unit.state!=Dying and
          within(caster.position,unit.position,spec.range):
        let life=int64(unit.hp)*10000-unit.damageRemainder
        let damage=life*spec.bonusPercent div 100
        world.hitTarget(UnitHit,unit.id,int32(damage div 10000),caster.id,
          AbilityEffect,Stormfield.ord.int32,fraction=int32(damage mod 10000))
    for hero in world.heroes:pulse(hero,hero.team!=caster.team)
    for creep in world.footmen:pulse(creep,creep.faction!=caster.team.ord.int32)

proc releaseStormSpell*(world:World,spell:var SpellCast) =
  if spell.ability notin {CircuitSurge,SkyfireBolt,TempestReckoning}:return
  let index=world.heroIndex(spell.heroId)
  if index<0:return
  let caster=world.heroes[index]
  world.releaseStormPulse(spell)
  spell.effectStarted=world.tick
  spell.impact=world.tick+millisecondsToTicks(250)
  spell.ends=spell.impact+12
  if spell.ability==CircuitSurge:
    spell.bouncesLeft=spell.ability.abilitySpec(spell.level).extraTargets
  elif spell.ability==SkyfireBolt:
    var target:WorldObject
    if world.spellTarget(spell.targetId,target):
      world.stormSights.add StormSight(team:caster.team,position:target.position,ends:world.tick+ticks(3))
      # A0JC's blank-art AHtb missile is separate from the A05S nuke.
      # Keep its current hidden position in origin; the reveal stays fixed.
      spell.origin=caster.position
  else:
    for hero in world.heroes:
      if hero.team!=caster.team:
        # M53 enumerates enemy hero handles without a living-unit filter.
        spell.hitIds.add hero.id
        world.stormSights.add StormSight(team:caster.team,position:hero.position,ends:world.tick+ticks(3))

proc advanceStormSpell(world:World,spell:var SpellCast) =
  let index=world.heroIndex(spell.heroId)
  if index<0:
    spell.resolved=true
    return
  let team=world.heroes[index].team
  let spec=spell.ability.abilitySpec(spell.level)
  if spell.ability==SkyfireBolt:
    var target:WorldObject
    if not world.spellTarget(spell.targetId,target) or not target.alive:
      spell.resolved=true
      spell.ends=world.tick+12
      return
    if not spell.carrierHit and world.tick>spell.effectStarted:
      if within(spell.origin,target.position,spec.projectileSpeed):
        spell.origin=target.position
        spell.carrierHit=true
        world.applyControl(target.id,StunControl,spec.controlTicks,spell.heroId,SkyfireBolt.ord.int32)
      else:
        spell.origin=spell.origin+scaledPlanar(target.position-spell.origin,spec.projectileSpeed)
    # A long teleport can postpone the stun beyond the independent nuke.
    # Record damage completion separately so retaining the carrier cannot
    # deal the nuke again on later simulation steps.
    if spell.effectStep==0 and world.tick>=spell.impact:
      spell.effectStep=1
      world.hitTarget(UnitHit,target.id,spec.damage,spell.heroId,AbilityEffect,SkyfireBolt.ord.int32)
    if spell.carrierHit and spell.effectStep==1:
      spell.resolved=true
      spell.ends=world.tick+12
    else:spell.ends=world.tick+ticks(1)
    return
  if world.tick<spell.impact:return
  if spell.ability==TempestReckoning:
    for id in spell.hitIds:
      let h=world.heroIndex(id)
      if h>=0 and world.heroes[h].hp>0:
        world.hitTarget(UnitHit,id,spec.damage,spell.heroId,AbilityEffect,TempestReckoning.ord.int32)
    spell.resolved=true
    spell.ends=world.tick+12
    return
  while world.tick>=spell.impact:
    if spell.effectStep>0:
      var nearest=int64.high
      var next=0'i32
      var point:WorldPoint
      template candidate(unit:untyped,enemy:bool) =
        if enemy and unit.hp>0 and unit.state!=Dying and unit.id notin spell.hitIds and
            not world.spellBlocked(unit.id,CircuitSurge) and world.visible(team,unit.position) and
            within(spell.position,unit.position,referenceDistance(500)):
          let d=distanceSquared(spell.position,unit.position)
          if d<nearest or (d==nearest and targetBefore(unit.position,unit.id,point,next,team)):
            nearest=d;next=unit.id;point=unit.position
      for hero in world.heroes:candidate(hero,hero.team!=team)
      for creep in world.footmen:candidate(creep,creep.faction!=team.ord.int32)
      if next==0:
        spell.resolved=true
        spell.ends=world.tick+12
        return
      spell.targetId=next
    var target:WorldObject
    if not world.spellTarget(spell.targetId,target) or not target.alive or world.spellBlocked(target.id,CircuitSurge):
      spell.resolved=true
      return
    spell.origin=spell.position
    spell.position=target.position
    spell.hitIds.add target.id
    world.hitTarget(UnitHit,target.id,spec.damage,spell.heroId,AbilityEffect,CircuitSurge.ord.int32)
    inc spell.effectStep
    if spell.effectStep>spec.extraTargets:
      spell.resolved=true
      spell.ends=world.tick+12
      return
    else:
      spell.impact=spell.effectStarted+millisecondsToTicks(250*(spell.effectStep+1))
      spell.ends=spell.impact+12

proc absorbBossSpell(world: World, spell: SpellCast, spec: AbilitySpec): bool =
  ## ANss's cooldown is authored. Eligibility and release-time interception are
  ## explicit adapters for native-engine behavior, not map-script rules.
  if spec.passive or spec.autocast or
      spec.targetKind notin {EnemyUnitSpellTarget,OtherUnitSpellTarget,AnyUnitSpellTarget}:
    return false
  let index = world.footmanIndex(spell.targetId)
  if index < 0 or not world.footmen[index].boss or
      world.footmen[index].hp <= 0 or world.footmen[index].state == Dying or
      world.footmen[index].bossBlockUntil > world.tick: return false
  let source = world.heroIndex(spell.heroId)
  if source < 0 or world.footmen[index].faction == world.heroes[source].team.ord.int32:
    return false
  let before = world.footmen[index].bossBlockUntil
  world.footmen[index].bossBlockUntil = world.tick +
    millisecondsToTicks(RuneCarapace.spellSpec.cooldownMs)
  when defined(replayEvents):
    world.emit GameEvent(kind:SpellAbsorbed,actor:world.eventEntity(spell.heroId),
      target:world.eventEntity(spell.targetId),cause:AbilityEffect,
      detail:spell.ability.ord.int32,amount:1,before:before,
      after:world.footmen[index].bossBlockUntil,related: -1)
  true

proc releaseWindup(world: World, spell: var SpellCast): bool =
  let index = world.heroIndex(spell.heroId)
  let spec = spell.ability.abilitySpec(spell.level, spell.heroLevel)
  if index < 0:
    spell.resolved = true
    return false
  let hero = world.heroes[index]
  # Movement, stop, recasting, stun, silence and death can interrupt the cast.
  if hero.hp <= 0 or hero.state == Dying or
    hero.castSerial != spell.serial or hero.hexState.airTicks>0 or hero.hexState.ticks>0 or
    hero.castPoseUntil != spell.started + spec.castTicks or
    hero.controls[StunControl].ends > world.tick or
    hero.controls[SilenceControl].ends > world.tick or hero.guardian.tauntTicks>0:
      spell.resolved = true
      if hero.castSerial == spell.serial: hero.castPoseUntil = 0
      return false
  if world.tick < spell.started + spec.castTicks: return false
  if spec.targetKind == PointSpellTarget:
    if spell.ability==Riftspikes and spell.targetId!=0:
      # A0X5 accepts unit orders as well as points. EP4 reads the selected
      # unit's current location at spell effect, before fixing the wave ray.
      var target:WorldObject
      if not world.spellTarget(spell.targetId,target) or not target.alive or
          not world.visible(hero.team,target.position):
        spell.resolved=true
        hero.castPoseUntil=0
        return false
      spell.position=target.position
    if hero.mana < spec.manaCost:
      spell.resolved = true
      hero.castPoseUntil = 0
      return false
  else:
    var target: WorldObject
    if not world.spellTarget(spell.targetId,target) or not target.alive or
        not world.objectVisibleTo(hero.team, target) or hero.mana < spec.manaCost or
        (not spell.ability.selfCastThroughImmunity and world.spellBlocked(spell.targetId,spell.ability)):
      spell.resolved = true
      hero.castPoseUntil = 0
      return false
  let slot = spec.slot
  when defined(replayEvents):
    let beforeMana = hero.mana
    world.emit GameEvent(kind: SpellReleased,
      actor: world.eventEntity(hero.id), target: world.eventEntity(spell.targetId),
      cause: AbilityEffect, detail: spell.ability.ord.int32,
      slot: slot.ord.int32, related: -1)
  hero.mana -= spec.manaCost
  dec hero.charges[slot]
  hero.cooldowns[slot] = spec.cooldownTicks
  hero.recharges[slot] = spec.rechargeTicks
  hero.castPoseUntil = 0
  spell.released = true
  spell.effectStarted=world.tick
  world.refreshEmberSpellEffects()
  if hero.class == Ranger:
    hero.refreshRangerAuraValue()
    world.rebuildRangerAuraRecipients()
  if world.absorbBossSpell(spell,spec):
    world.releaseStormPulse(spell)
    # Spend resources and preserve caster-side cast reactions, but suppress
    # projectiles, on-release debuffs, channels and secondary target effects.
    if spell.ability in {FrostLance,MeteorStrike,ArcaneMeteor}: hero.kindle()
    when defined(replayEvents):
      world.valueEvent(ManaChanged,hero.id,hero.id,AbilityEffect,
        spell.ability.ord.int32,beforeMana,hero.mana,-spec.manaCost)
    spell.resolved = true
    spell.ends = world.tick
    return false
  if spell.ability==InfernoAegis:
    # HW3 chooses the rank-specific rally helper at spell effect.
    spell.level=hero.abilityLevels[PassiveAbility]
  if spell.ability in {AetherSiphon,VoidPortal}:
    # N44/NV4 snapshot learned rank at spell effect for healing/cohort duration.
    spell.level=hero.abilityLevels[slot]
  if spell.ability==BoundVoid:
    # ET4 saves the learned rank and creates the orb at the release location.
    spell.level=hero.abilityLevels[UltimateAbility]
    spell.origin=hero.position
    spell.position=hero.position
  if spell.ability==BoneMarionette:
    # KUO reads the learned sacrifice rank at spell effect.
    spell.level=hero.abilityLevels[PassiveAbility]
  if spell.ability==WingedBoot:
    # JC3 stores the learned rank at spell effect for JB3's attack budget.
    spell.level=hero.abilityLevels[SecondaryAbility]
  if spell.ability in {CircuitSurge,SkyfireBolt,TempestReckoning}:
    # MZ3/MG3/M73 assign helper rank at spell effect, before chain limits.
    spell.level=hero.abilityLevels[slot]
  world.releaseStormSpell(spell)
  if spell.ability in {AfterlightSickle,WitheringIdol}:
    # MY3/MN3 compute coil amounts and shield capacity at spell effect.
    spell.level=hero.abilityLevels[slot]
  if spell.ability==HealingBloom:
    # EK3 computes healing and pure burst from learned rank at spell effect.
    spell.level=hero.abilityLevels[PrimaryAbility]
  if spell.ability in {IronChallenge,SearingGrudge,SeveringVerdict}:
    # NF3/N33/NY3 read learned rank at spell effect, not at order start.
    spell.level=hero.abilityLevels[slot]
  if spell.ability==FirebrandSword:
    # HS3 reads rank and creates its hammer at the caster on spell effect.
    spell.level=hero.abilityLevels[PrimaryAbility]
    spell.origin=hero.position
    spell.position=hero.position
  if spell.ability==Riftspikes:
    # EP4 snapshots the learned rank at spell effect for wave and landings.
    spell.level=hero.abilityLevels[PrimaryAbility]
    spell.origin=hero.position
    let offset=scaledPlanar(spell.position-spell.origin,WorldScale)
    # EP4's atan2(0,0) ray uses the positive x axis for a coincident aim.
    spell.direction=if offset.x==0 and offset.z==0:heading(WorldScale,0)
      else:heading(offset.x,offset.z)
    spell.targetId=0 # The released wave never homes on its direction target.
  if spell.ability==AetherLeech:
    hero.hexState.drainEnds=world.tick+ticks(4)
    hero.castPoseUntil=hero.hexState.drainEnds
    spell.ends=hero.hexState.drainEnds+12
  if spell.ability==GlacialBloom:
    # TB2 gives the nova helper the rank learned at spell effect.
    spell.level=hero.abilityLevels[PrimaryAbility]
  if spell.ability==Shatterstorm:
    # T92 stores the release rank for all subsequent channel explosions.
    spell.level=hero.abilityLevels[UltimateAbility]
    hero.winter.channelEnds=world.tick+ticks(7)
    hero.castPoseUntil=hero.winter.channelEnds
    spell.ends=hero.winter.channelEnds+12
  if spell.ability==VoidBlade:
    # VV4 saves the live learned rank and calls R9I at spell effect.
    spell.level=hero.abilityLevels[PrimaryAbility]
    spell.origin=hero.position
    spell.position=hero.position
  if spell.ability==VirulentSting:
    # A080's AEsh carrier launches at release; poison starts at its impact.
    spell.origin=hero.position
    spell.position=hero.position
  if spell.ability==ClockworkCharge:
    # A04P inherits AHtb's homing missile; launch after the completed aim.
    spell.origin=hero.position
    spell.position=hero.position
  if spell.ability==MothHex:
    # A0NQ's native homing carrier launches when the cast releases. NE4's
    # independent poison clock still starts at this same spell-effect event.
    spell.origin=hero.position
    spell.position=hero.position
    world.venomSlow(spell.targetId,33)
  if spell.ability in {FrostLance, MeteorStrike, ArcaneMeteor}: hero.kindle()
  if spell.ability == FrostLance:
    spell.origin = hero.position
    let ray=scaledPlanar(spell.castAim-spell.origin,WorldScale)
    if ray.x!=0 or ray.z!=0:spell.direction=heading(ray.x,ray.z)
    spell.position = hero.position + scaledPlanar(
      WorldPoint(x:spell.direction.x,z:spell.direction.z),referenceDistance(1075))
  when defined(replayEvents):
    world.valueEvent(ManaChanged, hero.id, hero.id, AbilityEffect,
      spell.ability.ord.int32, beforeMana, hero.mana, -spec.manaCost)
  if spell.ability == BoundVoid:
    world.applyControl(spell.targetId, StunControl, millisecondsToTicks(10),
      hero.id, spell.ability.ord.int32)
  true

proc applyVenomPoison*(world:World,kind:Ability,source,target,rank:int32) =
  let h=world.heroIndex(target)
  let c=world.footmanIndex(target)
  if rank<=0 or (h<0 and c<0):return
  if kind!=VirulentSting and world.spellImmune(target):return
  let spec=kind.abilitySpec(rank)
  if kind==VirulentSting:
    if h>=0:world.heroes[h].venom.strikeTicks=spec.durationTicks
    else:world.footmen[c].venom.strikeTicks=spec.durationTicks
  let serial=if h>=0:world.heroes[h].venom.dispelSerial else:world.footmen[c].venom.dispelSerial
  if kind==BarbedScales:
    # SB4 refreshes only while the shared target deadline is strictly future.
    # At/after that boundary it creates another timer, even before SA4 cleanup.
    var refresh=false
    for old in world.venomPoisons:
      if old.target==target and old.kind==BarbedScales and not old.retaliationDone and old.ends>world.tick:
        refresh=true
    for old in world.venomPoisons.mitems:
      if old.target==target and old.kind==BarbedScales:
        old.ends=world.tick+spec.durationTicks
    if refresh:return
  for i in 0 ..< world.venomPoisons.len:
    var old=world.venomPoisons[i]
    if kind!=BarbedScales and old.target==target and old.kind==kind and old.ends>=world.tick:
      old.ends=world.tick+spec.durationTicks
      old.source=source
      old.rank=rank
      old.dispelSerial=serial
      world.venomPoisons[i]=old
      return
  world.venomPoisons.add VenomPoison(source:source,target:target,rank:rank,kind:kind,
    started:world.tick,next:world.tick+millisecondsToTicks(1000),
    ends:world.tick+spec.durationTicks,dispelSerial:serial,
    scalesHelper:kind==BarbedScales,
    awaitsRevival:kind==BarbedScales and
      (if h>=0:world.heroes[h].hp<=0 or world.heroes[h].state==Dying
       else:world.footmen[c].hp<=0 or world.footmen[c].state==Dying))

proc venomRetaliate(world:World,victim,source:int32) =
  let index=world.heroIndex(victim)
  if index<0 or world.heroes[index].abilityLevels[PassiveAbility]<=0:return
  let h=world.heroIndex(source)
  let c=world.footmanIndex(source)
  if (h<0 and c<0) or world.spellImmune(source):return
  let team=world.heroes[index].team
  # SC4 excludes allies/structures/immunity, but does not require a living source.
  if (h>=0 and world.heroes[h].team==team) or
      (c>=0 and world.footmen[c].faction==team.ord.int32):return
  world.applyVenomPoison(BarbedScales,victim,source,world.heroes[index].abilityLevels[PassiveAbility])

proc updateVenomMechanics*(world:World) =
  # Every S84 calculation owns an S74 callback; an older callback can clear
  # a newer bonus. Do not replace these independent timers with one deadline.
  var clearWrite=0
  for timer in world.venomBonusClears:
    if world.tick>=timer.ends:
      let source=world.heroIndex(timer.source)
      if source>=0:
        world.heroes[source].venom.bonusDamage=0
        world.heroes[source].venom.bonusTicks=0
    else:
      world.venomBonusClears[clearWrite]=timer
      inc clearWrite
  world.venomBonusClears.setLen(clearWrite)
  for hero in world.heroes:
    hero.venom.moveSlow=0;hero.venom.attackSlow=0;hero.venom.strikeTicks=0
  for creep in world.footmen.mitems:
    creep.venom.moveSlow=0;creep.venom.attackSlow=0;creep.venom.strikeTicks=0
  var write=0
  var pending:seq[tuple[source,target,damage:int32,kind:Ability]]
  # SA4 timers have independent pulse phases but share one target deadline.
  # Process overdue callbacks in deadline order so one cleanup clears the
  # shared deadline/helpers before a later timer callback evaluates them.
  while true:
    var due = -1
    for i,poison in world.venomPoisons:
      if poison.kind==BarbedScales and not poison.retaliationDone and poison.next<=world.tick and
          (due<0 or poison.next<world.venomPoisons[due].next):due=i
    if due<0:break
    let poison=world.venomPoisons[due]
    let h=world.heroIndex(poison.target)
    let c=world.footmanIndex(poison.target)
    let alive=(h>=0 and world.heroes[h].hp>0 and world.heroes[h].state!=Dying) or
      (c>=0 and world.footmen[c].hp>0 and world.footmen[c].state!=Dying)
    if (h<0 and c<0) or (not alive and not poison.awaitsRevival) or
        poison.next>poison.ends or world.spellImmune(poison.target):
      world.venomPoisons[due].retaliationDone=true
      for other in world.venomPoisons.mitems:
        if other.kind==BarbedScales and other.target==poison.target:
          other.ends=0
          other.scalesHelper=false
    else:
      if alive:
        pending.add (poison.source,poison.target,poison.kind.abilitySpec(poison.rank).damage,poison.kind)
      inc world.venomPoisons[due].pulses
      world.venomPoisons[due].next=poison.started+millisecondsToTicks(1000*(poison.pulses+2))
  for read in 0 ..< world.venomPoisons.len:
    var poison=world.venomPoisons[read]
    let h=world.heroIndex(poison.target)
    let c=world.footmanIndex(poison.target)
    if h<0 and c<0:continue
    let alive=if h>=0:world.heroes[h].hp>0 and world.heroes[h].state!=Dying
      else:world.footmen[c].hp>0 and world.footmen[c].state!=Dying
    if not alive and not poison.awaitsRevival:continue
    if alive:poison.awaitsRevival=false
    # SA4 registers for future deaths. A timer created on a corpse keeps its
    # original pulse phase, but does not apply a movement status to the corpse.
    let serial=if h>=0:world.heroes[h].venom.dispelSerial else:world.footmen[c].venom.dispelSerial
    if poison.kind==CausticBolts and (serial!=poison.dispelSerial or world.spellImmune(poison.target)):continue
    let spec=poison.kind.abilitySpec(poison.rank)
    if poison.retaliationDone:continue
    while poison.kind!=BarbedScales and world.tick>=poison.next and poison.next<=poison.ends:
      if not world.spellImmune(poison.target):pending.add (poison.source,poison.target,spec.damage,poison.kind)
      inc poison.pulses
      poison.next=poison.started+millisecondsToTicks(1000*(poison.pulses+1))
    if poison.kind!=BarbedScales and world.tick>=poison.ends:continue
    var slow=if poison.kind==BarbedScales:0'i32 else:spec.slowPercent
    if poison.kind==VirulentSting:
      let elapsed=(world.tick-poison.started)*TickMilliseconds div 1000
      slow=spec.slowPercent*max(0'i32,5-elapsed) div 5
    template status(unit:untyped) =
      unit.venom.moveSlow+=slow
      unit.venom.attackSlow+=slow
      if poison.kind==VirulentSting:unit.venom.strikeTicks=max(0'i32,poison.ends-world.tick)
    if alive:
      if h>=0:status(world.heroes[h])
      elif c>=0:status(world.footmen[c])
    world.venomPoisons[write]=poison
    inc write
  world.venomPoisons.setLen(write)
  for i,poison in world.venomPoisons:
    if poison.kind!=BarbedScales or not poison.scalesHelper:continue
    var first=true
    var slow=0'i32
    for j,other in world.venomPoisons:
      if other.kind==BarbedScales and other.scalesHelper and other.target==poison.target:
        if j<i:first=false
        slow=max(slow,other.kind.abilitySpec(other.rank).slowPercent)
    if not first:continue
    let h=world.heroIndex(poison.target)
    let c=world.footmanIndex(poison.target)
    if h>=0 and world.heroes[h].hp>0 and world.heroes[h].state!=Dying:
      world.heroes[h].venom.moveSlow+=slow
      world.heroes[h].venom.attackSlow+=slow
    elif c>=0 and world.footmen[c].hp>0 and world.footmen[c].state!=Dying:
      world.footmen[c].venom.moveSlow+=slow
      world.footmen[c].venom.attackSlow+=slow
  for hit in pending:
    world.hitTarget(UnitHit,hit.target,hit.damage,hit.source,AbilityEffect,hit.kind.ord.int32)

proc advanceVirulentSting(world:World,spell:var SpellCast) =
  var target:WorldObject
  if not world.spellTarget(spell.targetId,target) or not target.alive:
    spell.resolved=true
    return
  spell.ends=world.tick+ticks(1)
  if world.tick<=spell.effectStarted:return
  let step=referenceStep(1200)
  if within(spell.position,target.position,step):
    spell.position=target.position
    world.applyVenomPoison(VirulentSting,spell.heroId,target.id,spell.level)
    spell.resolved=true
    spell.impact=world.tick
    spell.ends=world.tick+12
  else:spell.position=spell.position+scaledPlanar(target.position-spell.position,step)

proc advanceSpells*(world: World) =
  ## Resolves due effects and bounds the retained impact presentation state.
  var removalWrite=0
  for removal in world.loomRemovals:
    if world.tick>=removal.ends:
      let index=world.heroIndex(removal.target)
      if index>=0:world.heroes[index].veil.clearLoomArmor()
    else:
      world.loomRemovals[removalWrite]=removal
      inc removalWrite
  world.loomRemovals.setLen(removalWrite)
  var write = 0
  for read in 0 ..< world.casts.len:
    var spell = world.casts[read]
    if not spell.resolved:
      if spell.ability.abilitySpec.targetKind != LegacySpellTarget and not spell.released:
        if not world.releaseWindup(spell):
          if not spell.resolved:
            world.casts[write] = spell
            inc write
          continue
      if spell.ability==Riftspikes:
        world.advanceRiftspikes(spell)
      elif spell.ability==AetherLeech:
        world.advanceAetherLeech(spell)
      elif spell.ability==Shatterstorm:
        world.advanceShatterstorm(spell)
      elif spell.ability in {CircuitSurge,SkyfireBolt,TempestReckoning}:
        world.advanceStormSpell(spell)
      elif spell.ability==VirulentSting:
        world.advanceVirulentSting(spell)
      elif spell.ability==SeveringVerdict:
        world.advanceSeveringVerdict(spell)
      elif spell.ability==VoidBlade:
        world.advanceNumbingShard(spell)
      elif spell.ability==MothHex:
        world.advanceVenomThread(spell)
      elif spell.ability==VoidPortal:
        world.advanceTwilightLoom(spell)
      elif spell.ability == FrostLance:
        world.advanceEmberwake(spell)
      elif spell.ability == SiegeScarab:
        world.advanceSplinterRain(spell)
      elif spell.ability == FirebrandSword:
        world.advanceThunderbrand(spell)
      elif spell.ability == ClockworkCharge:
        world.advanceFinalVerdict(spell)
      elif spell.ability == BoundVoid:
        world.advanceWinterChain(spell)
      elif spell.ability.abilitySpec.casting == ProjectileCast and
        spell.targetId == 0:
          world.advanceGroundShot(spell)
      elif world.tick >= spell.impact:
        world.resolveSpell(spell)
    if world.tick < spell.ends:
      world.casts[write] = spell
      inc write
  world.casts.setLen(write)

proc aimAbility*(
  world: World,
  hero: Hero,
  slot: HeroAbilitySlot,
  targetId: int32,
  aim: WorldPoint,
  spell: var SpellCast
): ActionError =
  ## Resolves the same targeting geometry for the cursor preview and casting.
  let
    ability = heroAbility(hero.class, slot)
    spec = ability.abilitySpec(hero.abilityLevels[slot], hero.level)
  if spec.passive: return ActionNoCharges
  var
    point = aim
    selected = targetId
    outOfRange = false
  if spec.targetKind == SelfSpellTarget:
    selected = hero.id
  if spec.targetKind == OtherUnitSpellTarget and selected == hero.id:
    return ActionTargetUnavailable
  if spec.targetKind notin {LegacySpellTarget,PointSpellTarget}:
    var target: WorldObject
    if selected == 0 or not world.spellTarget(selected, target) or not target.alive:
      return ActionTargetUnavailable
    let ally = target.faction == hero.team.ord.int32
    if not ability.selfCastThroughImmunity and world.spellBlocked(selected,ability): return ActionTargetUnavailable
    if not spec.canTarget(ally): return ActionTargetUnavailable
    let creep = world.footmanIndex(selected)
    let unit = world.heroIndex(selected)
    if unit < 0 and creep < 0: return ActionTargetUnavailable
    if ability==AetherLeech and (world.unitMaxMana(selected)<=0 or
        (creep>=0 and world.footmen[creep].siege)):return ActionTargetUnavailable
    if spec.targetKind == AlliedHeroSpellTarget and unit < 0:
      return ActionTargetUnavailable
    if spec.targetKind == AlliedCreepSpellTarget and
      (creep < 0 or world.footmen[creep].camp != 0):
        return ActionTargetUnavailable
  if spec.casting == SelfCast:
    point = hero.position
    selected = hero.id
    if spec.kind == Heal and hero.hp >= hero.maxHp:
      return ActionFullHealth
    if spec.kind == Restore and hero.mana >= hero.maxMana:
      return ActionFullMana
  else:
    if selected != 0:
      var target: WorldObject
      if not world.spellTarget(selected, target) or not target.alive or
        not world.objectVisibleTo(hero.team, target):
          return ActionTargetUnavailable
      if ability!=Riftspikes and not spec.canTarget(target.faction == hero.team.ord.int32):
        return ActionTargetUnavailable
      point = target.position
    outOfRange = not within(hero.position, point, spec.range)
    if spec.targetKind != PointSpellTarget and not outOfRange and not world.visible(hero.team, point):
      return ActionTargetUnavailable
  var direction = scaledPlanar(point - hero.position, WorldScale)
  if direction.x == 0 and direction.z == 0:
    direction = scaledPlanar(
      WorldPoint(x: hero.facing.x, z: hero.facing.z), WorldScale
    )
  if direction.x == 0 and direction.z == 0:
    direction.z = WorldScale
  spell = SpellCast(
    ability: ability, level: hero.abilityLevels[slot], heroLevel: hero.level,
    heroId: hero.id, targetId: selected,
    origin: hero.position, position: point,
    direction: heading(direction.x, direction.z),
    started: world.tick, impact: world.tick + spec.castTicks + spec.effectDelayTicks
  )
  if spec.casting == AreaCast:
    # Preserve Riftspikes' unit-order identity only through its windup.
    spell.targetId = if ability==Riftspikes:selected else:0
    if spec.fromCaster:
      spell.position = hero.position
    elif selected != 0 and spec.area.innerRadius > 0:
      spell.position = point - scaledPlanar(
        direction, (spec.area.innerRadius + spec.area.radius) div 2
      )
  if ability == FrostLance:
    spell.targetId = 0
    spell.castAim = point
    spell.position = hero.position + scaledPlanar(direction,referenceDistance(1075))
    point = spell.position
  if spec.casting == ProjectileCast:
    let travelDistance = if ability == FrostLance: referenceDistance(800).int64
      else: integerSqrt(distanceSquared(spell.origin,point)).int64
    spell.impact += max(1'i32,int32((travelDistance + spec.projectileSpeed - 1) div
      max(spec.projectileSpeed,1)))
  if ability == BoundVoid:
    spell.bouncesLeft = 10
  if ability in {BoundVoid, FirebrandSword, ClockworkCharge,MothHex,VoidBlade,VirulentSting}:
    spell.position = hero.position
  spell.ends = spell.impact + 12
  if ability == SiegeScarab:
    spell.ends = spell.started + spec.castTicks + millisecondsToTicks(9400)
  if outOfRange: ActionOutOfRange else: NoActionError

proc castAbility(
    world: World,
    hero: Hero,
    slot: HeroAbilitySlot,
    targetId: int32,
    aim: WorldPoint
): ActionError =
  ## Releases an object or ground spell after atomically checking its costs.
  let error = world.heroActionError(hero)
  if error != NoActionError:
    return error
  if hero.controls[SilenceControl].ends > world.tick:
    return ActionSilenced
  if hero.abilityLevels[slot] == 0:
    return ActionAbilityLocked
  if world.casts.len >= 512:
    return ActionSpellLimit
  if not hero.spellsReady:
    hero.initHeroCharges()
  let
    ability = heroAbility(hero.class, slot)
    spec = ability.abilitySpec(hero.abilityLevels[slot], hero.level)
  if spec.toggle or (spec.autocast and targetId == hero.id):
    if spec.toggle:
      hero.ranger.creepsDisabled = not hero.ranger.creepsDisabled
      hero.refreshRangerAuraValue()
      world.refreshEmberSpellEffects()
    else: hero.ranger.arrowsAuto = not hero.ranger.arrowsAuto
    when defined(replayEvents):
      world.emit GameEvent(kind:SpellReleased,actor:world.eventEntity(hero.id),
        target:world.eventEntity(hero.id),cause:AbilityEffect,
        detail:ability.ord.int32,slot:slot.ord.int32,related: -1)
    world.rebuildRangerAuraRecipients()
    return NoActionError
  if spec.autocast:
    if hero.mana < spec.manaCost: return ActionInsufficientMana
    if hero.class==VenomArcher:
      if hero.cooldowns[slot]>0:return ActionCooldown
      if world.spellBlocked(targetId,CausticBolts):return ActionTargetUnavailable
    let victim = world.heroIndex(targetId)
    let creep = world.footmanIndex(targetId)
    if victim >= 0 and not world.revealed(hero.team, world.heroes[victim]): return ActionTargetUnavailable
    if (victim < 0 and creep < 0) or not world.isEnemyTarget(hero,targetId):
      return ActionTargetUnavailable
    if not world.applyAttackTarget(hero.id,targetId): return hero.lastActionError
    hero.ranger.manualArrowTarget = targetId
    return NoActionError
  if spec.passive: return ActionNoCharges
  if hero.cooldowns[slot] > 0:
    return ActionCooldown
  if hero.charges[slot] <= 0:
    return ActionNoCharges
  if hero.mana < spec.manaCost and not defined(gotaTestRoom):
    return ActionInsufficientMana
  var spell: SpellCast
  let aimError = world.aimAbility(hero, slot, targetId, aim, spell)
  if aimError != NoActionError:
    return aimError
  when defined(gotaTestRoom):
    # Supply only missing cast mana so mana potions remain testable.
    hero.mana = max(hero.mana, spec.manaCost)
  if spec.targetKind == LegacySpellTarget:
    when defined(replayEvents):
      world.emit GameEvent(
        kind: SpellReleased, actor: world.eventEntity(hero.id),
        target: world.eventEntity(
          if spec.casting == SelfCast: hero.id else: targetId
        ), cause: AbilityEffect,
        detail: ability.ord.int32, slot: slot.ord.int32, related: -1
      )
      let beforeMana = hero.mana
    hero.mana -= spec.manaCost
    when defined(replayEvents):
      world.valueEvent(ManaChanged, hero.id, hero.id, AbilityEffect,
        ability.ord.int32, beforeMana, hero.mana, -spec.manaCost)
    dec hero.charges[slot]
    hero.cooldowns[slot] = spec.cooldownTicks
    if hero.recharges[slot] == 0:
      hero.recharges[slot] = spec.rechargeTicks
  hero.hasQueuedCast = false
  hero.stopHeroPath()
  hero.attackObjectId = 0
  hero.attackMoving = false
  hero.swingTicks = -1
  hero.castPoseUntil = world.tick + (if spec.targetKind == LegacySpellTarget:
    millisecondsToTicks(500) else: spec.castTicks)
  spell.released = spec.targetKind == LegacySpellTarget
  if not spell.released:
    hero.effects[InvisibilityEffect] = EffectTimer()
    hero.river.buffTicks[Concealment] = 0
    hero.castSerial = hero.castSerial +% 1
    spell.serial = hero.castSerial
  snapFacing(hero.body, hero.facing,
    WorldPoint(x: spell.direction.x, z: spell.direction.z))
  if spell.impact <= world.tick and not world.collectingHits:
    if not spell.released and not world.releaseWindup(spell):
      return ActionTargetUnavailable
    world.resolveSpell(spell)
  world.casts.add spell
  NoActionError

proc pathToCast(world: World, hero: Hero, point: WorldPoint): bool =
  ## Reuses normal navigation while the cast checks range before every step.
  navigationWorld = world
  let
    x = mapCoordinate(point.x)
    z = mapCoordinate(point.z)
    centerX = (x - mapTiles().int32 div 2) * WorldScale + WorldScale div 2
    centerZ = (z - mapTiles().int32 div 2) * WorldScale + WorldScale div 2
    offset = fixedVec2(
      worldToTiles(point.x - centerX, WorldScale),
      worldToTiles(point.z - centerZ, WorldScale)
    )
  hero.setHeroDestination(x.int, z.int, point.y, offset)

proc requestCast(
    world: World, hero: Hero, slot: HeroAbilitySlot,
    targetId: int32, aim: WorldPoint
): ActionError =
  ## Casts immediately or retains one valid spell order while approaching.
  result = world.castAbility(hero, slot, targetId, aim)
  let special = heroAbility(hero.class,slot).abilitySpec
  if special.toggle or special.autocast: return
  if result != ActionOutOfRange:
    if result == NoActionError:
      hero.clearHeroOrders()
    return
  let movementError = world.heroActionError(hero, movement = true)
  if movementError != NoActionError:
    return movementError
  var point = aim
  if targetId != 0:
    var target: WorldObject
    if not world.spellTarget(targetId, target):
      return ActionTargetUnavailable
    point = target.position
  if not world.pathToCast(hero, point):
    return ActionNoRoute
  hero.clearHeroOrders()
  hero.hasQueuedCast = true
  hero.queuedCastSlot = slot
  hero.queuedCastTarget = targetId
  hero.queuedCastPoint = point
  hero.castPoseUntil = 0
  hero.attackObjectId = 0
  hero.attackMoving = false
  hero.swingTicks = -1
  result = NoActionError

proc advanceQueuedCast(world: World, hero: Hero): bool =
  ## Stops at cast range, tracking visible targets without spending early.
  if not hero.hasQueuedCast:
    return false
  var point = hero.queuedCastPoint
  if hero.queuedCastTarget != 0:
    var target: WorldObject
    if world.spellTarget(hero.queuedCastTarget, target):
      point = target.position
  let error = world.castAbility(
    hero, hero.queuedCastSlot, hero.queuedCastTarget, point
  )
  if error == NoActionError:
    hero.lastActionError = NoActionError
    return true
  if error == ActionOutOfRange:
    if hero.controls[RootControl].ends > world.tick:
      hero.animClip = heroIdleClip
      return true
    if world.pathToCast(hero, point) and hero.followHeroPath():
      hero.state = Marching
      hero.animClip = heroRunClip
      inc hero.animTicks
      return true
  hero.hasQueuedCast = false
  hero.stopHeroPath()
  hero.lastActionError =
    if error == ActionOutOfRange: ActionNoRoute else: error
  false

proc applyCastTarget*(world: World, heroId, slotId, targetId: int32): bool =
  ## Records the first failure of an explicit object-targeted spell.
  if world.phase == Drafting:
    return world.finishAction(
      heroId, ActionCastTarget, slotId, targetId, 0, ActionDrafting
    )
  let index = world.heroIndex(heroId)
  if index < 0:
    return world.finishAction(
      heroId,
      ActionCastTarget,
      slotId,
      targetId,
      0,
      ActionNotAlive
    )
  if slotId < 0 or slotId > HeroAbilitySlot.high.ord:
    return world.finishAction(
      heroId,
      ActionCastTarget,
      slotId,
      targetId,
      0,
      ActionInvalidSlot
    )
  let hero = world.heroes[index]
  world.finishAction(
    heroId,
    ActionCastTarget,
    slotId,
    targetId,
    0,
    world.requestCast(hero, HeroAbilitySlot(slotId), targetId, hero.position)
  )

proc applyCastPoint*(
    world: World,
    heroId, slotId, mapX, mapY: int32,
    offset = FixedVec2Zero
): bool =
  ## Records explicit ground casts while preserving the raw input arguments.
  if world.phase == Drafting:
    return world.finishAction(
      heroId, ActionCastPoint, slotId, mapX, mapY, ActionDrafting, offset
    )
  let index = world.heroIndex(heroId)
  if index < 0:
    return world.finishAction(
      heroId,
      ActionCastPoint,
      slotId,
      mapX,
      mapY,
      ActionNotAlive,
      offset
    )
  if slotId < 0 or slotId > HeroAbilitySlot.high.ord:
    return world.finishAction(
      heroId,
      ActionCastPoint,
      slotId,
      mapX,
      mapY,
      ActionInvalidSlot,
      offset
    )
  if mapX < 0 or mapX >= mapTiles() or mapY < 0 or mapY >= mapTiles() or
      not offset.validTileOffset:
    return world.finishAction(
      heroId,
      ActionCastPoint,
      slotId,
      mapX,
      mapY,
      ActionInvalidPoint,
      offset
    )
  let hero = world.heroes[index]
  var point = WorldPoint(
    x: (mapX - mapTiles().int32 div 2) * WorldScale + WorldScale div 2,
    z: (mapY - mapTiles().int32 div 2) * WorldScale + WorldScale div 2
  )
  point.x += tilesToWorld(offset.x, WorldScale)
  point.z += tilesToWorld(offset.y, WorldScale)
  point.y = fixedSurfaceHeightNear(point, hero.position.y, hero.team)
  world.finishAction(
    heroId,
    ActionCastPoint,
    slotId,
    mapX,
    mapY,
    world.requestCast(hero, HeroAbilitySlot(slotId), 0, point),
    offset
  )

proc applyStop*(world: World, heroId: int32): bool =
  ## Cancels a living hero's orders without moving it toward a tile center.
  if world.phase == Drafting:
    return world.finishAction(heroId, ActionStop, 0, 0, 0, ActionDrafting)
  let hero = world.heroById(heroId)
  if hero.id == 0 or hero.hp <= 0 or hero.state == Dying:
    return world.finishAction(heroId, ActionStop, 0, 0, 0, ActionNotAlive)
  hero.stopHeroPath()
  hero.clearHeroOrders()
  hero.hasQueuedCast = false
  hero.castPoseUntil = 0
  hero.attackObjectId = 0
  hero.attackMoving = false
  hero.targetFootmanId = 0
  hero.targetHeroId = 0
  hero.targetBuildingId = 0
  hero.attackingFort = false
  hero.swingTicks = -1
  hero.state = Marching
  hero.animClip = heroIdleClip
  hero.animTicks = 0
  world.interruptPortal(hero)
  world.finishAction(heroId, ActionStop, 0, 0, 0, NoActionError)

proc applyReplayAction*(world: World, action: ReplayAction): bool {.discardable.} =
  ## Applies one recorded bot command without requiring its private VM.
  case action.kind
  of ActionFortify:
    world.applyFortify(action.heroId)
  of ActionStop:
    applyStop(world, action.heroId)
  of ActionWalkTo:
    applyWalkTo(world, action.heroId, action.first, action.second, action.offset)
  of ActionQueueWalkTo:
    applyQueuedWalkTo(
      world, action.heroId, action.first, action.second, action.offset)
  of ActionQueueAttackMove:
    applyQueuedAttackMove(
      world, action.heroId, action.first, action.second, action.offset)
  of ActionQueueAttackTarget:
    applyQueuedAttackTarget(world, action.heroId, action.first)
  of ActionAttackMove:
    applyAttackMove(
      world, action.heroId, action.first, action.second, action.offset
    )
  of ActionAttackTarget:
    applyAttackTarget(world, action.heroId, action.first)
  of ActionBuyItem:
    applyBuyItem(world, action.heroId, action.first)
  of ActionSellItem:
    applySellItem(world, action.heroId, action.slot)
  of ActionSwapItems:
    applySwapItems(world, action.heroId, action.slot, action.first)
  of ActionBuyback:
    applyBuyback(world, action.heroId)
  of ActionUseItem:
    applyUseItem(world, action.heroId, action.first, action.second)
  of ActionUseItemAt:
    applyUseItemAt(world, action.heroId, action.slot,
      action.first, action.second, action.offset)
  of ActionCastTarget:
    applyCastTarget(world, action.heroId,
      action.slot, action.first)
  of ActionCastPoint:
    applyCastPoint(world, action.heroId,
      action.slot, action.first, action.second, action.offset)
  of ActionLevelAbility:
    applyLevelAbility(world, action.heroId, action.slot)
  of ActionDraft:
    applyDraft(world, action.heroId, action.first)
  else:
    raise newException(ReplayError, "replay action kind is invalid")

proc deliverPolicyChat*(
    game: Game, sender, target: int, text: openArray[char]
): int32 =
  ## Routes a recorded mailbox command without running a policy or recording it.
  if sender notin 0 ..< game.world.heroes.len or
    target < -2 or target >= game.world.heroes.len or
    text.len == 0 or text.len > MaxChatBytes:
      return 0
  if game.inboxes.len == 0:
    for hero in game.world.heroes:
      game.inboxes.add newMailbox()
  let id = receivedChatId(sender, target)
  for recipient in 0 ..< game.inboxes.len:
    case target
    of -2:
      discard
    of -1:
      if game.world.heroes[recipient].team != game.world.heroes[sender].team:
        continue
    else:
      if recipient != target:
        continue
    if game.inboxes[recipient].push(id, text):
      inc result

proc applyReplayCommand*(game: Game, action: ReplayAction): bool =
  ## Consumes one ordered command while counting only accepted gameplay actions.
  case action.kind
  of ActionHumanChat, ActionSystemNotice:
    discard
  of ActionPolicyChat:
    # Private mailbox reads are not replayed; their resulting actions are.
    if not game.historyPlayback:
      discard game.deliverPolicyChat(
        game.world.heroIndex(action.heroId), int(action.first), action.text)
  else:
    result = game.world.applyReplayAction(action)
    if result:
      game.metrics.command(game.world.heroIndex(action.heroId), game.world.tick)

proc replayCommandCount*(game: Game): int =
  ## Counts consumed gameplay commands without counting chat or notice entries.
  if game.replayPlayer == nil:
    return 0
  let stop = game.replayPlayer.actionIndex
  if game.countedReplayActions > stop:
    game.countedReplayActions = 0
    game.replayCommands = 0
  while game.countedReplayActions < stop:
    if game.replayPlayer.data.actions[game.countedReplayActions].isGameplayAction:
      inc game.replayCommands
    inc game.countedReplayActions
  game.replayCommands

proc submitAction*(game: Game, action: ReplayAction): bool =
  ## Queues multiplayer intents or executes and records offline commands.
  if game.networked:
    if game.submissions.len >= 1024:
      return false
    game.submissions.add GameSubmission(action: action)
    return true
  game.recorder.record(action)
  result = game.world.applyReplayAction(action)
  if result:
    game.metrics.command(game.world.heroIndex(action.heroId), game.world.tick)

proc applyNetworkActions(game: Game) =
  ## Applies the same validated, ordered tick commands on every client.
  for action in game.networkActions:
    game.recorder.record(action)
    let accepted = game.applyReplayCommand(action)
    if action.isGameplayAction:
      game.actionResults.add (action, accepted)
  game.networkActions.setLen(0)

proc nearestEnemy(
    world: World, hero: Hero, radius: int32
): int32 =
  ## Returns the closest visible, attackable enemy within the radius.
  var
    bestSquared = int64(radius) * int64(radius)
    bestPosition: WorldPoint
  for footmanSlot in 0 ..< world.footmen.len:
    let footman {.cursor.} = world.footmen[footmanSlot]
    if not world.hostile(footman, hero.team, engageResting = hero.attackMoving) or
        footman.state == Dying or
        footman.hp <= 0:
      continue
    let squared = distanceSquared(hero.position, footman.position)
    if (squared < bestSquared or (squared == bestSquared and
      targetBefore(footman.position, footman.id,
        bestPosition, result, hero.team))) and
      visible(world, hero.team, footman.position):
        bestSquared = squared
        bestPosition = footman.position
        result = footman.id
  for other in world.heroes:
    if other.id == hero.id or
        other.team == hero.team or
        other.state == Dying or
        other.hp <= 0:
      continue
    let squared = distanceSquared(hero.position, other.position)
    if (squared < bestSquared or (squared == bestSquared and
      targetBefore(other.position, other.id, bestPosition, result, hero.team))) and
      world.revealed(hero.team, other):
        bestSquared = squared
        bestPosition = other.position
        result = other.id
  for towerSlot in 0 ..< world.buildings.len:
    let tower {.cursor.} = world.buildings[towerSlot]
    if tower.team == hero.team or
        tower.hp <= 0 or
        not buildingExposed(world, tower):
      continue
    let squared = distanceSquared(hero.position, tower.position)
    if (squared < bestSquared or (squared == bestSquared and
      targetBefore(tower.position, tower.id, bestPosition, result, hero.team))) and
      visible(world, hero.team, tower.position):
        bestSquared = squared
        bestPosition = tower.position
        result = tower.id
  for fort in world.forts:
    if fort.team == hero.team or
        fort.hp <= 0 or
        not fortExposed(world, fort.team):
      continue
    let squared = distanceSquared(hero.position, fort.center)
    if (squared < bestSquared or (squared == bestSquared and
      targetBefore(fort.center, fort.id, bestPosition, result, hero.team))) and
      visible(world, hero.team, fort.center):
        bestSquared = squared
        bestPosition = fort.center
        result = fort.id

proc acquireRadius(world: World, hero: Hero): int32 =
  ## Returns the search radius for idle or attack-move acquisition.
  if hero.attackMoving:
    if hero.class.heroSpec.attackStyle == MeleeAttack:
      return HeroMeleeAttackMoveRange
    return heroAttackRange(hero)
  if not hero.hasMoveTarget:
    if hero.class.heroAttackCasting == MeleeCast:
      return HeroMeleeIdleRange
    return heroAttackRange(hero)
  0

proc updateHero(world: World, hero: Hero) =
  ## Applies scripted navigation, combat, rewards, death, and respawn.
  hero.velocity = Heading()
  if hero.state == Dying:
    hero.hasQueuedCast = false
    hero.castPoseUntil = 0
    inc hero.deathTicks
    hero.animClip = heroDeathClip
    hero.animTicks = min(hero.deathTicks, HeroDeathTicks)
    if hero.respawnTicks() == 0:
      let point = hero.position
      world.respawn(hero)
      if hero.reviving:
        hero.reviving = false
        hero.place(point)
    return

  if hero.hp <= 0:
    world.die(hero)
    return

  world.recoverHero(hero)
  if hero.portalEnds > 0:
    hero.animClip = heroIdleClip
    inc hero.animTicks
    world.regenHeroMana(hero, world.tick)
    if hero.controls[StunControl].ends > world.tick or
      hero.controls[RootControl].ends > world.tick:
        world.interruptPortal(hero)
    elif world.tick >= hero.portalEnds:
      var
        destination: WorldPoint
        towerId: int32
      if world.portalLanding(hero.team, hero.portalDestination,
          destination, towerId, hero.portalTowerId):
        hero.place(destination)
        hero.portalEnds = 0
        hero.portalTowerId = 0
        when defined(replayEvents):
          world.lifecycleEvent(PortalCompleted, hero.id, hero.id, ItemEffect)
      else:
        world.interruptPortal(hero)
    return
  if hero.effects.disabled(world.tick) or hero.forcedMotion.ends > world.tick or
      hero.controls[StunControl].ends > world.tick or hero.hexState.airTicks>0:
    hero.animClip = heroIdleClip
    inc hero.animTicks
    world.regenHeroMana(hero, world.tick)
    return

  if hero.guardian.tauntTicks>0:
    let caller=world.heroIndex(hero.guardian.tauntSource)
    if caller<0 or world.heroes[caller].hp<=0:
      hero.animClip=heroIdleClip
      inc hero.animTicks
      world.regenHeroMana(hero,world.tick)
      return

  let start = hero.position
  defer:
    hero.velocity = heading(
      hero.position.x - start.x,
      hero.position.z - start.z
    )

  if world.advanceQueuedCast(hero) or world.heroCastTicks(hero) > 0:
    if not hero.hasQueuedCast:
      hero.state = Marching
      hero.animClip = heroIdleClip
      inc hero.animTicks
    world.regenHeroMana(hero, world.tick)
    return

  if hero.hexState.ticks>0:
    hero.swingTicks= -1
    hero.animClip=heroIdleClip
    if hero.hasMoveTarget and hero.followHeroPath():hero.animClip=heroRunClip
    world.regenHeroMana(hero,world.tick)
    return
  if hero.winter.bindTicks>0:
    hero.swingTicks= -1
    hero.animClip=heroIdleClip
    world.regenHeroMana(hero,world.tick)
    return

  if hero.effects.disarmed(world.tick):
    hero.swingTicks = -1
    let moving = hero.followHeroPath()
    hero.animClip = if moving: heroRunClip else: heroIdleClip
    world.regenHeroMana(hero, world.tick)
    return

  if hero.hasOrder and hero.activeOrder.kind == ActionAttackTarget:
    var target: WorldObject
    if not world.isAttackTarget(hero, hero.activeOrder.first) or
        not world.spellTarget(hero.activeOrder.first, target) or
        not visible(world, hero.team, target.position):
      hero.hasOrder = false
      hero.attackObjectId = 0
      hero.stopHeroPath()
  elif hero.hasOrder and not hero.hasMoveTarget and hero.attackObjectId == 0:
    hero.hasOrder = false
  world.advanceHeroOrders(hero)

  hero.targetFootmanId = 0
  hero.targetHeroId = 0
  hero.targetBuildingId = 0
  hero.attackingFort = false
  var
    targetFootman = -1
    targetHero = -1
    targetBuilding = -1
    fortIndex = -1
  if hero.attackObjectId != 0:
    targetFootman = footmanIndex(world, hero.attackObjectId)
    if targetFootman >= 0:
      let footman {.cursor.} = world.footmen[targetFootman]
      if not world.isAttackTarget(hero, footman.id) or
          not visible(world, hero.team, footman.position):
        targetFootman = -1
    if targetFootman < 0:
      targetHero = heroIndex(world, hero.attackObjectId)
      if targetHero >= 0:
        let other = world.heroes[targetHero]
        if (other.team == hero.team and not world.canDeny(hero,other.id)) or other.state == Dying or
            other.hp <= 0 or not world.revealed(hero.team, other):
          targetHero = -1
    if targetFootman < 0 and targetHero < 0:
      targetBuilding = buildingIndex(world, hero.attackObjectId)
      if targetBuilding >= 0:
        let tower {.cursor.} = world.buildings[targetBuilding]
        if (tower.team == hero.team and not world.canDeny(hero, tower.id)) or not buildingExposed(world, tower) or
            not visible(world, hero.team, tower.position):
          targetBuilding = -1
    if targetFootman < 0 and targetHero < 0 and targetBuilding < 0:
      for i, fort in world.forts:
        if fort.id == hero.attackObjectId and fort.team != hero.team and
            fort.hp > 0 and fortExposed(world, fort.team):
          if not visible(world, hero.team, fort.center):
            continue
          fortIndex = i
          hero.attackingFort = true
          break
    if targetFootman < 0 and targetHero < 0 and targetBuilding < 0 and
        not hero.attackingFort:
      hero.attackObjectId = 0
      if not hero.attackMoving:
        hero.stopHeroPath()
  if hero.hasOrder and hero.activeOrder.kind == ActionAttackMove and
      hero.attackObjectId == 0:
    let order = hero.activeOrder
    if not hero.setHeroDestination(order.first.int, order.second.int,
        hero.position.y, order.offset):
      hero.stopHeroPath()
      hero.hasOrder = false
      hero.attackMoving = false
  if hero.attackObjectId == 0:
    let radius = world.acquireRadius(hero)
    if radius > 0:
      hero.attackObjectId = world.nearestEnemy(hero, radius)
      if hero.attackObjectId != 0:
        targetFootman = footmanIndex(world, hero.attackObjectId)
        if targetFootman >= 0:
          let footman {.cursor.} = world.footmen[targetFootman]
          if not world.hostile(footman, hero.team, engageResting = true):
            targetFootman = -1
        if targetFootman < 0:
          targetHero = heroIndex(world, hero.attackObjectId)
          if targetHero >= 0:
            let other = world.heroes[targetHero]
            if (other.team == hero.team and not world.canDeny(hero,other.id)) or other.state == Dying or
                other.hp <= 0:
              targetHero = -1
        if targetFootman < 0 and targetHero < 0:
          targetBuilding = buildingIndex(world, hero.attackObjectId)
          if targetBuilding >= 0:
            let tower {.cursor.} = world.buildings[targetBuilding]
            if tower.team == hero.team or not buildingExposed(world, tower):
              targetBuilding = -1
        if targetFootman < 0 and targetHero < 0 and targetBuilding < 0:
          for i, fort in world.forts:
            if fort.id == hero.attackObjectId:
              fortIndex = i
              hero.attackingFort = true
              break
  hero.targetFootmanId =
    if targetFootman >= 0: world.footmen[targetFootman].id else: 0
  hero.targetHeroId =
    if targetHero >= 0: world.heroes[targetHero].id else: 0
  hero.targetBuildingId =
    if targetBuilding >= 0: world.buildings[targetBuilding].id else: 0

  world.regenHeroMana(hero, world.tick)

  if not world.isAttackTarget(hero, hero.attackObjectId):
    if hero.attackObjectId != 0 and not hero.attackMoving:
      hero.stopHeroPath()
    targetFootman = -1
    targetHero = -1
    targetBuilding = -1
    fortIndex = -1
    hero.attackObjectId = 0
    hero.targetFootmanId = 0
    hero.targetHeroId = 0
    hero.targetBuildingId = 0
    hero.attackingFort = false

  if targetFootman >= 0 or targetHero >= 0 or
      targetBuilding >= 0 or hero.attackingFort:
    hero.state = Fighting
    let targetPosition =
      if targetFootman >= 0: world.footmen[targetFootman].position
      elif targetHero >= 0: world.heroes[targetHero].position
      elif targetBuilding >= 0:
        buildingAim(world.buildings[targetBuilding], hero.position)
      else: world.forts[fortIndex].center
    hero.surfaceHint = targetPosition.y
    let
      offset = targetPosition - hero.position
      inRange =
        if targetFootman >= 0 or targetHero >= 0:
          within(
            hero.position,
            targetPosition,
            heroAttackRange(hero)
          )
        elif targetBuilding >= 0:
          within(
            hero.position,
            targetPosition,
            max(heroAttackRange(hero), TowerSiegeRange)
          )
        else:
          within(hero.position, targetPosition, FortRange)
    if not inRange:
      hero.swingTicks = -1
      hero.animClip = heroRunClip
      inc hero.animTicks
      let
        targetX = int(mapCoordinate(targetPosition.x, hero.team))
        targetY = int(mapCoordinate(targetPosition.z, hero.team))
      if hero.setHeroDestination(
        targetX,
        targetY,
        targetPosition.y
      ):
        discard hero.followHeroPath()
      else:
        hero.stopHeroPath()
        if hero.hasOrder and hero.activeOrder.kind == ActionAttackTarget:
          hero.hasOrder = false
          hero.attackObjectId = 0
          world.advanceHeroOrders(hero)
    else:
      snapFacing(hero.body, hero.facing, offset)
      if hero.swingTicks < 0:
        startSwing(world, hero)
      let duration = world.heroAttackTicks(hero)
      inc hero.swingTicks
      if not hero.damageLanded and
          hero.swingTicks >= world.heroHitTicks(hero):
        hero.damageLanded = true
        hero.effects[InvisibilityEffect] = EffectTimer()
        hero.river.buffTicks[Concealment] = 0
        var damage = hero.heroAttackDamage
        if hero.class.heroSpec.reference.enabled:
          let r = hero.class.heroSpec.reference
          var rolled = r.baseDamage + hero.class.heroPrimaryAttribute(hero.level)
          for die in 0 ..< max(1'i32, r.damageDice):
            rolled += world.rng.below(r.damageSides) + 1
          damage = hero.knightAttackDamage(rolled)
        if damage > 0:
          inc hero.attacksLanded
        applyHeroHit(
          world,
          hero,
          damage,
          targetFootman,
          targetHero,
          targetBuilding,
          fortIndex
        )
      if hero.swingTicks >= duration:
        startSwing(world, hero)
      hero.animClip = hero.swingClip
      hero.animTicks = max(hero.swingTicks, 0)
    return

  let moving = hero.followHeroPath()
  if not moving and not hero.hasMoveTarget:
    hero.hasOrder = false
    hero.attackMoving = false
    world.advanceHeroOrders(hero)
  hero.state = Marching
  hero.swingTicks = -1
  hero.animClip = if moving: heroRunClip else: heroIdleClip
  inc hero.animTicks

proc immobile(world: World, hero: Hero): bool =
  ## Keeps channeling or controlled heroes in place during separation.
  hero.effects.disabled(world.tick) or hero.forcedMotion.ends > world.tick or
    hero.portalEnds > 0 or hero.hexState.airTicks>0 or hero.controls[StunControl].ends > world.tick or
    hero.controls[RootControl].ends > world.tick

proc separateUnits(game: Game) =
  ## Accumulates collision corrections before moving any participant.
  let world = game.world
  var maximumRadius = FixedZero
  game.collisionUnits.setLen(0)
  for i in 0 ..< world.footmen.len:
    let footman {.cursor.} = world.footmen[i]
    if footman.state != Dying:
      game.collisionUnits.add CollisionUnit(body: footman.body, index: i,
        layer: footman.navLayer, team: footman.team,
        fixed: footman.ward or footman.effects.disabled(world.tick) or footman.forcedMotion.ends > world.tick or
          footman.hexState.airTicks>0 or footman.controls[StunControl].ends > world.tick or
          footman.controls[RootControl].ends > world.tick)
      maximumRadius = max(maximumRadius, footman.body.radius)
  for i, hero in world.heroes:
    if hero.state != Dying:
      game.collisionUnits.add CollisionUnit(body: hero.body, index: i,
        layer: hero.navLayer, team: hero.team,
        hero: true, fixed: world.immobile(hero))
      maximumRadius = max(maximumRadius, hero.body.radius)
  let count = game.collisionUnits.len
  game.collisionOrder.setLen(count)
  game.collisionOffsets.setLen(count)
  for i in 0 ..< count:
    game.collisionOrder[i] = i
  for iteration in 0 ..< 4:
    for offset in game.collisionOffsets.mitems:
      offset = FixedVec2Zero
    game.collisionOrder.sort(proc(first, second: int): int =
      ## Restricts pair checks to bodies close enough along the X axis.
      cmp(game.collisionUnits[first].body.pos.x,
        game.collisionUnits[second].body.pos.x)
    )
    var overlap = false
    for first in 0 ..< count:
      let
        i = game.collisionOrder[first]
        a = game.collisionUnits[i]
      for second in first + 1 ..< count:
        let
          j = game.collisionOrder[second]
          b = game.collisionUnits[j]
        if b.body.pos.x - a.body.pos.x > a.body.radius + maximumRadius:
          break
        if a.layer != b.layer or (a.fixed and b.fixed) or
          not needsSeparation(a.body, b.body):
            continue
        let
          firstPoint = WorldPoint(x: tilesToWorld(a.body.pos.x, WorldScale),
            z: tilesToWorld(a.body.pos.y, WorldScale))
          secondPoint = WorldPoint(x: tilesToWorld(b.body.pos.x, WorldScale),
            z: tilesToWorld(b.body.pos.y, WorldScale))
        if not inWalkMargin(a.body.pos) or not inWalkMargin(b.body.pos) or
          not navigationLineClear(firstPoint, secondPoint,
            a.layer, b.layer, a.team) or
          not navigationLineClear(secondPoint, firstPoint,
            b.layer, a.layer, b.team):
              continue
        let push = motions.separation(a.body, b.body, a.fixed, b.fixed)
        if not a.fixed:
          game.collisionOffsets[i] -= push
        if not b.fixed:
          game.collisionOffsets[j] += push
        overlap = true
    if not overlap:
      break
    for i, unit in game.collisionUnits.mpairs:
      if unit.fixed or game.collisionOffsets[i] == FixedVec2Zero:
        continue
      gotaWalkLayer = unit.layer.int
      gotaWalkDestLayer = unit.layer.int
      gotaWalkTeam = unit.team
      gotaWalkOrigin = unit.body.pos
      let
        previous = unit.body.pos
        limit = max(unit.body.radius, FootmanBodyRadius)
      unit.body.pos += motions.step(game.collisionOffsets[i], limit)
      clampWalkable(unit.body.pos, previous, tilesWalkable)
  for unit in game.collisionUnits:
    if unit.hero:
      world.heroes[unit.index].body = unit.body
    else:
      world.footmen[unit.index].body = unit.body

proc addHashy(hash: var uint32, value: WorldPoint) =
  ## Mixes one authoritative integer world position.
  hash.addHashy(value.x)
  hash.addHashy(value.y)
  hash.addHashy(value.z)

proc addHashy(hash: var uint32, value: Heading) =
  ## Mixes one authoritative integer heading.
  hash.addHashy(value.x)
  hash.addHashy(value.z)

proc stateHash*(game: Game): uint64 =
  ## Hashes replay-authoritative state after actions for one tick are applied.
  let world = game.world
  var hash = HashySeed
  hash.addHashy(game.map.hash)
  hash.addHashy(world.tick)
  when defined(gotaTestRoom):
    hash.addHashy(world.testTowerRespawnTick)
  hash.addHashy(world.phase.ord)
  hash.addHashy(world.draftMode)
  hash.addHashy(world.drafting)
  hash.addHashy(world.draftTurn)
  hash.addHashy(world.draftTicks)
  hash.addHashy(world.draftTurnTicks)
  hash.addHashy(world.preparationTicks)
  hash.addHashy(world.draftOrder.len)
  for index in world.draftOrder:
    hash.addHashy(index)
  for team in Team:
    hash.addHashy(world.glyphReady[team])
    hash.addHashy(world.fortifiedUntil[team])
  for courier in world.couriers: hash.addHashy(courier)
  for ward in world.wards: hash.addHashy(ward)
  hash.addHashy(world.relicExpires)
  hash.addHashy(world.runePoint)
  hash.addHashy(world.rune.ord)
  hash.addHashy(world.lastRuneSpawned.ord)
  hash.addHashy(world.relicDrop)
  hash.addHashy(world.waveNumber)
  hash.addHashy(world.spawnTimerTicks)
  hash.addHashy(world.heroTurnTicks)
  hash.addHashy(world.heroTurnStart)
  hash.addHashy(world.rng)
  hash.addHashy(world.matchSeed)
  var winterTargets:seq[int32]
  for target in world.winterAttackRanks.keys:winterTargets.add target
  winterTargets.sort()
  hash.addHashy(winterTargets.len)
  for target in winterTargets:
    hash.addHashy(target)
    hash.addHashy(world.winterAttackRanks[target])
  hash.addHashy(world.loomRemovals.len)
  for removal in world.loomRemovals:hash.addHashy(removal)
  hash.addHashy(world.spikeImpacts.len)
  for impact in world.spikeImpacts:hash.addHashy(impact)
  hash.addHashy(world.winterBinds.len)
  for binding in world.winterBinds:hash.addHashy(binding)
  hash.addHashy(world.stormSights.len)
  for sight in world.stormSights:hash.addHashy(sight)
  hash.addHashy(world.venomPoisons.len)
  for poison in world.venomPoisons:hash.addHashy(poison)
  hash.addHashy(world.venomBonusClears.len)
  for timer in world.venomBonusClears:hash.addHashy(timer)
  hash.addHashy(world.grudges.len)
  for timer in world.grudges:hash.addHashy(timer)
  hash.addHashy(world.scars.len)
  for scar in world.scars:hash.addHashy(scar)
  hash.addHashy(world.nextFootmanId)
  hash.addHashy(world.gameOver)
  hash.addHashy(world.draw)
  hash.addHashy(world.winner.ord)
  hash.addHashy(world.firstBloodClaimed)
  hash.addHashy(world.heroDamageTrace.len)
  for hit in world.heroDamageTrace:
    hash.addHashy(hit.tick)
    hash.addHashy(hit.source)
    hash.addHashy(hit.target)
  for value in world.teamHeroKills:
    hash.addHashy(value)
  for value in world.teamHeroDeaths:
    hash.addHashy(value)
  hash.addHashy(world.forts.len)
  for fort in world.forts:
    hash.addHashy(fort.id)
    hash.addHashy(fort.team.ord)
    hash.addHashy(fort.center)
    hash.addHashy(fort.hp)
    hash.addHashy(fort.backdoorOpen)
    hash.addHashy(fort.backdoorDamage)
  hash.addHashy(world.navigationRevision)
  hash.addHashy(world.buildings.len)
  for towerSlot in 0 ..< world.buildings.len:
    let tower {.cursor.} = world.buildings[towerSlot]
    hash.addHashy(tower.kind.ord)
    hash.addHashy(tower.guardsGod)
    hash.addHashy(tower.fountain)
    hash.addHashy(tower.knownAlive)
    hash.addHashy(tower.id)
    hash.addHashy(tower.team.ord)
    hash.addHashy(tower.lane)
    hash.addHashy(tower.rangedHall)
    hash.addHashy(tower.tier.ord)
    hash.addHashy(tower.position)
    hash.addHashy(tower.facing)
    hash.addHashy(tower.hp)
    hash.addHashy(tower.maxHp)
    hash.addHashy(tower.backdoorOpen)
    hash.addHashy(tower.backdoorDamage)
    hash.addHashy(tower.targetId)
    hash.addHashy(tower.attackTicks)
  hash.addHashy(world.heroes.len)
  for i in 0 ..< world.heroes.len:
    let hero = world.heroes[i]
    hash.addHashy(hero.id)
    hash.addHashy(hero.team.ord)
    hash.addHashy(hero.slot)
    hash.addHashy(hero.lane)
    hash.addHashy(hero.class.ord)
    hash.addHashy(hero.drafted)
    hash.addHashy(hero.position)
    hash.addHashy(hero.spawnPosition)
    hash.addHashy(hero.facing)
    hash.addHashy(hero.velocity)
    hash.addHashy(hero.body)
    hash.addHashy(hero.hp)
    hash.addHashy(hero.maxHp)
    hash.addHashy(hero.damageRemainder)
    hash.addHashy(hero.frost)
    hash.addHashy(hero.knight)
    hash.addHashy(hero.dusk)
    hash.addHashy(hero.ranger)
    hash.addHashy(hero.vitalFailures)
    hash.addHashy(hero.cinder)
    hash.addHashy(hero.grove)
    hash.addHashy(hero.neutralClapTicks)
    hash.addHashy(hero.bossSlamTicks)
    hash.addHashy(hero.veil)
    hash.addHashy(hero.night)
    hash.addHashy(hero.ember)
    hash.addHashy(hero.guardian)
    hash.addHashy(hero.effects)
    hash.addHashy(hero.forcedMotion)
    hash.addHashy(hero.combat)
    hash.addHashy(hero.hexState)
    hash.addHashy(hero.winter)
    hash.addHashy(hero.venom)
    hash.addHashy(hero.mana)
    hash.addHashy(hero.maxMana)
    hash.addHashy(hero.level)
    hash.addHashy(hero.xp)
    hash.addHashy(hero.totalXp)
    hash.addHashy(hero.creepXpRemainder)
    hash.addHashy(hero.gold)
    hash.addHashy(hero.reviving)
    hash.addHashy(hero.river)
    hash.addHashy(hero.relicUntil)
    hash.addHashy(hero.buybackReady)
    hash.addHashy(hero.reliableGold)
    hash.addHashy(hero.pearlCooldownEnds)
    hash.addHashy(hero.deaths)
    hash.addHashy(hero.killStreak)
    hash.addHashy(hero.state.ord)
    hash.addHashy(hero.waypointIndex)
    hash.addHashy(hero.targetFootmanId)
    hash.addHashy(hero.targetHeroId)
    hash.addHashy(hero.targetBuildingId)
    hash.addHashy(hero.attackingFort)
    hash.addHashy(hero.swingClip)
    hash.addHashy(hero.swingTicks)
    hash.addHashy(hero.damageLanded)
    hash.addHashy(hero.attacksLanded)
    hash.addHashy(hero.animClip)
    hash.addHashy(hero.animTicks)
    hash.addHashy(hero.deathTicks)
    hash.addHashy(hero.surfaceHint)
    hash.addHashy(hero.navLayer)
    hash.addHashy(hero.attackObjectId)
    hash.addHashy(hero.attackMoving)
    hash.addHashy(hero.hasOrder)
    if hero.hasOrder:
      hash.addHashy(hero.activeOrder.kind)
      hash.addHashy(hero.activeOrder.first)
      hash.addHashy(hero.activeOrder.second)
      hash.addHashy(int32(hero.activeOrder.offset.x))
      hash.addHashy(int32(hero.activeOrder.offset.y))
    hash.addHashy(hero.queuedOrders.len)
    for order in hero.queuedOrders:
      hash.addHashy(order.kind)
      hash.addHashy(order.first)
      hash.addHashy(order.second)
      hash.addHashy(int32(order.offset.x))
      hash.addHashy(int32(order.offset.y))
    hash.addHashy(hero.movePath.len)
    for waypoint in hero.movePath:
      hash.addHashy(waypoint)
    hash.addHashy(hero.movePathIndex)
    hash.addHashy(hero.moveRevision)
    hash.addHashy(hero.stuckTicks)
    hash.addHashy(hero.moveTileX)
    hash.addHashy(hero.moveTileY)
    hash.addHashy(int32(hero.moveOffset.x))
    hash.addHashy(int32(hero.moveOffset.y))
    hash.addHashy(hero.hasMoveTarget)
    for slot in 0 ..< InventorySlots:
      hash.addHashy(hero.inventory[slot].ord)
      hash.addHashy(hero.itemCounts[slot])
    for slot in HeroAbilitySlot:
      hash.addHashy(hero.cooldowns[slot])
      hash.addHashy(hero.charges[slot])
      hash.addHashy(hero.recharges[slot])
    hash.addHashy(hero.hasQueuedCast)
    hash.addHashy(hero.queuedCastSlot.ord)
    hash.addHashy(hero.queuedCastTarget)
    hash.addHashy(hero.queuedCastPoint)
    hash.addHashy(hero.castSerial)
    hash.addHashy(hero.castPoseUntil)
    hash.addHashy(hero.spellsReady)
    hash.addHashy(hero.attributeLevel)
    for rank in hero.abilityLevels:
      hash.addHashy(rank)
    hash.addHashy(hero.lastActionError.ord)
    for kind in RecoveryKind:
      hash.addHashy(hero.potionCooldownEnds[kind])
      hash.addHashy(hero.recoveryItems[kind].ord)
      hash.addHashy(hero.recoverySources[kind])
      hash.addHashy(hero.recoveryStarted[kind])
      hash.addHashy(hero.recoveryApplied[kind])
    hash.addHashy(hero.lastTowerPortal)
    hash.addHashy(hero.lastTowerDestination.x)
    hash.addHashy(hero.lastTowerDestination.z)
    hash.addHashy(hero.portalEnds)
    hash.addHashy(hero.portalCooldownEnds)
    hash.addHashy(hero.tideCooldownEnds)
    hash.addHashy(hero.prismAttribute.ord)
    hash.addHashy(hero.portalTowerId)
    hash.addHashy(hero.portalDestination)
    for timer in hero.controls:
      hash.addHashy(timer.started)
      hash.addHashy(timer.ends)
  hash.addHashy(world.camps.len)
  for camp in world.camps:
    hash.addHashy(camp.center)
    hash.addHashy(camp.tier)
    hash.addHashy(camp.count)
    hash.addHashy(camp.poolVariant)
    hash.addHashy(camp.appearance)
    hash.addHashy(camp.state.ord)
    hash.addHashy(camp.targetId)
    hash.addHashy(camp.respawnTick)
    hash.addHashy(camp.lastSeenTick)
    hash.addHashy(camp.boss)
    hash.addHashy(camp.started)
  hash.addHashy(world.footmen.len)
  for footmanSlot in 0 ..< world.footmen.len:
    let footman {.cursor.} = world.footmen[footmanSlot]
    hash.addHashy(footman.empowered)
    hash.addHashy(footman.boss)
    hash.addHashy(footman.ward)
    hash.addHashy(footman.neutral.ord)
    hash.addHashy(footman.neutralAura)
    hash.addHashy(footman.neutralCast)
    hash.addHashy(footman.neutralClapTicks)
    hash.addHashy(footman.bossSlamTicks)
    hash.addHashy(footman.bossBlockUntil)
    hash.addHashy(footman.echoEnds)
    hash.addHashy(footman.echoDamage)
    hash.addHashy(footman.echoHp)
    hash.addHashy(footman.siege)
    hash.addHashy(footman.upgrades)
    hash.addHashy(footman.mega)
    hash.addHashy(footman.id)
    hash.addHashy(footman.kind.ord)
    hash.addHashy(footman.camp)
    hash.addHashy(footman.campTier)
    hash.addHashy(footman.appearance)
    hash.addHashy(footman.leader)
    hash.addHashy(footman.home)
    hash.addHashy(footman.team.ord)
    hash.addHashy(footman.lane)
    hash.addHashy(footman.position)
    hash.addHashy(footman.facing)
    hash.addHashy(footman.velocity)
    hash.addHashy(footman.body)
    hash.addHashy(footman.damageRemainder)
    hash.addHashy(footman.frost)
    hash.addHashy(footman.knight)
    hash.addHashy(footman.dusk)
    hash.addHashy(footman.ranger)
    hash.addHashy(footman.grove)
    hash.addHashy(footman.veil)
    hash.addHashy(footman.night)
    hash.addHashy(footman.ember)
    hash.addHashy(footman.guardian)
    hash.addHashy(footman.effects)
    hash.addHashy(footman.forcedMotion)
    hash.addHashy(footman.combat)
    hash.addHashy(footman.hexState)
    hash.addHashy(footman.winter)
    hash.addHashy(footman.venom)
    hash.addHashy(footman.hp)
    hash.addHashy(footman.state.ord)
    hash.addHashy(footman.waypointIndex)
    hash.addHashy(footman.movePath)
    hash.addHashy(footman.movePathIndex)
    hash.addHashy(footman.moveGoal)
    hash.addHashy(footman.moveRevision)
    hash.addHashy(footman.nextPathTick)
    hash.addHashy(footman.stuckTicks)
    hash.addHashy(footman.targetId)
    hash.addHashy(footman.targetHeroId)
    hash.addHashy(footman.targetBuildingId)
    hash.addHashy(footman.attackingFort)
    hash.addHashy(footman.swingClip)
    hash.addHashy(footman.swingTicks)
    hash.addHashy(footman.damageLanded)
    hash.addHashy(footman.animClip)
    hash.addHashy(footman.animTicks)
    hash.addHashy(footman.deathTicks)
    hash.addHashy(footman.surfaceHint)
    hash.addHashy(footman.navLayer)
    for timer in footman.controls:
      hash.addHashy(timer.started)
      hash.addHashy(timer.ends)
  hash.addHashy(world.casts.len)
  for spell in world.casts:
    hash.addHashy(spell.ability.ord)
    hash.addHashy(spell.level)
    hash.addHashy(spell.heroLevel)
    hash.addHashy(spell.heroId)
    hash.addHashy(spell.targetId)
    hash.addHashy(spell.origin)
    hash.addHashy(spell.position)
    hash.addHashy(spell.direction)
    hash.addHashy(spell.castAim)
    hash.addHashy(spell.started)
    hash.addHashy(spell.impact)
    hash.addHashy(spell.ends)
    hash.addHashy(spell.resolved)
    hash.addHashy(spell.serial)
    hash.addHashy(spell.released)
    hash.addHashy(spell.bouncesLeft)
    hash.addHashy(spell.bouncePauseSteps)
    hash.addHashy(spell.effectStarted)
    hash.addHashy(spell.effectStep)
    hash.addHashy(spell.waveDamageSpent)
    hash.addHashy(spell.carrierHit)
    hash.addHashy(spell.periodicDone)
    hash.addHashy(spell.hitIds.len)
    for id in spell.hitIds: hash.addHashy(id)
  hash.addHashy(world.towerShots.len)
  for shot in world.towerShots:
    hash.addHashy(shot.sourceId)
    hash.addHashy(shot.targetId)
    hash.addHashy(shot.laneShot)
    hash.addHashy(shot.projectileStep)
    hash.addHashy(shot.damageFraction)
    hash.addHashy(shot.weaponOverride)
    hash.addHashy(shot.attackWeapon.ord)
    hash.addHashy(shot.damage)
    hash.addHashy(shot.rimeRank)
    hash.addHashy(shot.causticRank)
    hash.addHashy(shot.vitalStun)
    hash.addHashy(shot.team.ord)
    hash.addHashy(shot.previous)
    hash.addHashy(shot.position)
    hash.addHashy(shot.started)
    hash.addHashy(shot.impact)
  hash.addHashy(world.neutralWaves.len)
  for wave in world.neutralWaves: hash.addHashy(wave)

  hash.addHashy(world.stats)
  uint64(hash)

proc settleSurface(position: var WorldPoint, surfaceHint: int32) =
  ## Quantizes terrain geometry back into authoritative integer height.
  position.y = fixedSurfaceHeightNear(position, surfaceHint)

proc checkReplayHash(game: Game, hash: uint64) =
  ## Reports each divergent replay tick once while allowing playback to run.
  if not game.historyPlayback or game.world.tick <= 0:
    return
  let hashes =
    if game.recorder != nil: game.recorder.data.hashes
    else: game.replayPlayer.data.hashes
  hashes.checkReplayHash(uint32(game.world.tick), hash, game.hashCheck)

proc finishTick(game: Game) =
  ## Records or validates the authoritative hash for either match phase.
  let world = game.world
  if game.historyPlayback:
    checkReplayHash(game, stateHash(game))
  elif game.recorder != nil and game.recordingError.len == 0 and
      game.recorder.data.hashes.len < world.tick:
    try:
      game.recorder.recordHash(stateHash(game))
    except ReplayError as error:
      game.recordingError = error.msg

proc tickWorld*(game: Game, onHeroTurn: proc() {.closure.}) {.measure.} =
  ## Advances exactly one authoritative integer simulation tick.
  let world = game.world
  world.itemUses.setLen(0)
  world.attackEffects.setLen(0)
  world.rewardEffects.setLen(0)
  world.denyEffects.setLen(0)
  when defined(replayEvents):
    world.events.setLen(0)
    world.eventTick = world.tick + 1
  world.syncBuildings()
  if game.finished():
    return
  if game.historyPlayback and world.tick == 0:
    if game.recorder != nil:
      game.replayPlayer.data = game.recorder.data
    var action: ReplayAction
    while game.replayPlayer.takeActionAt(0, action):
      discard game.applyReplayCommand(action)

  if game.replayMode and
      world.tick >= game.replayData.hashes.len:
    return

  if world.phase == Drafting:
    inc world.tick
    inc world.draftTicks
    inc world.draftTurnTicks
    dec world.heroTurnTicks
    let decide = world.heroTurnTicks <= 0
    if decide:
      world.heroTurnTicks = millisecondsToTicks(500)
    if game.historyPlayback:
      if game.recorder != nil:
        game.replayPlayer.data = game.recorder.data
      var action: ReplayAction
      while game.replayPlayer.takeActionAt(uint32(world.tick), action):
        discard game.applyReplayCommand(action)
    elif game.networked:
      game.applyNetworkActions()
    elif decide and onHeroTurn != nil:
      onHeroTurn()
    if world.phase == Drafting and world.draftTicksLeft() == 0:
      var available: seq[HeroClass]
      for class in HeroClass:
        if world.heroAvailable(class.ord.int32):
          available.add(class)
      let class = available[world.rng.below(available.len.int32)]
      discard world.applyDraft(world.draftHeroId(), class.ord.int32, TimeLimit)
    game.finishTick()
    return

  when not defined(gotaTestRoom):
    let preparing = world.preparationTicksLeft() > 0
    if preparing:
      inc world.preparationTicks
    if not preparing or world.preparationTicksLeft() == 0:
      if not preparing:
        dec world.spawnTimerTicks
      if world.spawnTimerTicks <= 0:
        if preparing:
          world.spawnTimerTicks = world.spawnIntervalTicks
        else:
          world.spawnTimerTicks += world.spawnIntervalTicks
        profileBlock "spawnWave":
          spawnWave(world)

  world.tick = world.tick +% 1
  if world.relicExpires > world.tick:
    for hero in world.heroes:
      if hero.hp > 0 and within(hero.position, world.relicDrop, WorldScale):
        hero.relicUntil = world.relicExpires
        world.relicExpires = 0
        break
  world.updateExtendedEffects()
  if world.preparationTicksLeft == 0: world.updateRiver()
  world.updateCouriers()
  world.updateWards()
  let elapsedMs = world.battleTick.int64 * TickMilliseconds
  world.updateBossProgression()
  world.updateBackdoor()
  world.updateBarracksRegeneration()
  if elapsedMs > 0 and elapsedMs mod 1000 < TickMilliseconds:
    for fort in world.forts.mitems:
      if fort.hp > 0: fort.hp = min(FortHp, fort.hp + 3)
  if elapsedMs > 0 and elapsedMs mod 800 < TickMilliseconds:
    for i, hero in world.heroes:
      inc hero.gold
      world.stats.add(i, GoldMetric, 1)
  world.updateNeutralAuras()
  world.collectingHits = true
  for footman in world.footmen.mitems:
    if footman.echoEnds > 0 and world.tick >= footman.echoEnds: footman.hp = 0
    if (footman.neutral != LegacyNeutral or footman.neutralAura.regenHundredths > 0) and footman.hp > 0:
      let amount = fractionalRegen(footman.neutral.neutralSpec.regenHundredths +
        footman.neutralAura.regenHundredths, world.battleTick)
      footman.hp = min(footman.unitMaxHp, footman.hp + amount)
    let manaSpec = footman.creatureSpell.spellSpec
    if manaSpec.mana > 0 and footman.hp > 0:
      let before = footman.neutralCast.mana
      let restored = fractionalRegen(manaSpec.manaRegenHundredths +
        footman.neutralAura.manaRegenHundredths,world.battleTick)
      footman.neutralCast.mana = min(manaSpec.mana,before+restored)
      when defined(replayEvents):
        if footman.neutralCast.mana != before:
          world.valueEvent(ManaChanged,footman.id,footman.id,Regeneration,0,
            before,footman.neutralCast.mana,restored)
    if footman.boss and footman.hp > 0 and elapsedMs mod 1000 < TickMilliseconds:
      footman.hp = min(footman.unitMaxHp, footman.hp + 20)
    if footman.camp == 0 and not footman.ward and footman.hp > 0 and not footman.siege:
      if elapsedMs > 0 and elapsedMs mod 450000 < TickMilliseconds:
        let before = footman.unitMaxHp
        footman.upgrades = min(30'i32, int32(elapsedMs div 450000))
        footman.hp += footman.unitMaxHp - before
      let period = if footman.kind == MeleeCreep: 2000 else: 500
      if (world.battleTick mod period) * TickMilliseconds mod period < TickMilliseconds:
        if footman.hp < footman.unitMaxHp: inc footman.hp
    footman.neutralClapTicks = max(0'i32, footman.neutralClapTicks-1)
    footman.bossSlamTicks = max(0'i32, footman.bossSlamTicks-1)
    world.tickGroveStatus(footman)
    footman.ranger.splinterTicks = max(0'i32,footman.ranger.splinterTicks - 1)
    footman.ranger.slowTicks = max(0'i32,footman.ranger.slowTicks - 1)
    world.tickDuskStatus(footman)
  for hero in world.heroes:
    hero.neutralClapTicks = max(0'i32, hero.neutralClapTicks-1)
    hero.bossSlamTicks = max(0'i32, hero.bossSlamTicks-1)
    if (hero.hp > 0 and hero.state != Dying) or hero.class.heroSpec.reference.enabled:
      world.tickHeroCooldowns(hero)
  world.updateRangerMechanics()
  world.updateGroveAura()
  world.updateNightMechanics()
  world.updateEmberMechanics()
  world.updateGuardianMechanics()
  world.updateVenomMechanics()
  world.updateWinterMechanics()
  world.updateHexMechanics()
  var stormWrite=0
  for sight in world.stormSights:
    if world.tick<sight.ends:
      world.stormSights[stormWrite]=sight
      inc stormWrite
  world.stormSights.setLen(stormWrite)
  world.guardianStarts.setLen(0)
  profileBlock "vision":
    rebuildVision(world)
  block:
    discard world.freezeObservations()
    defer:
      world.thawObservations()
    if game.historyPlayback:
      if game.recorder != nil:
        game.replayPlayer.data = game.recorder.data
      var action: ReplayAction
      while game.replayPlayer.takeActionAt(uint32(world.tick), action):
        discard game.applyReplayCommand(action)
    if game.networked:
      game.applyNetworkActions()
    dec world.heroTurnTicks
    if world.heroTurnTicks <= 0:
      world.heroTurnTicks += DecisionTicks
      if game.historyPlayback or game.networked:
        world.heroTurnStart = (world.heroTurnStart + 1) mod world.heroes.len
      else:
        profileBlock "decisions":
          if onHeroTurn != nil:
            onHeroTurn()

  profileBlock "indexTargets":
    game.targetSpace.reset(20 * WorldScale)
    for i in 0 ..< world.footmen.len:
      let footman {.cursor.} = world.footmen[i]
      game.targetSpace.insert(i, footman.position.x, footman.position.z)

  if world.preparationTicksLeft() == 0:
    world.updateCamps(game.targetSpace)
    world.updateNeutralSpells()

  # Plan every unit against the same actor state, then publish together.
  game.nextFootmen.setLen(world.footmen.len)
  for i in 0 ..< world.footmen.len:
    let footman {.cursor.} = world.footmen[i]
    game.nextFootmen[i] = footman
  game.nextHeroes.setLen(world.heroes.len)
  for i, hero in world.heroes:
    if game.nextHeroes[i] == nil:
      game.nextHeroes[i] = Hero()
    game.nextHeroes[i][] = hero[]
  profileBlock "footmen":
    for offset in 0 ..< world.footmen.len:
      let index = (world.tick.int + offset) mod world.footmen.len
      updateFootman(world, game.nextFootmen[index], game.targetSpace)
  profileBlock "towers":
    for offset in 0 ..< world.buildings.len:
      let index = (world.tick.int + offset) mod world.buildings.len
      updateTower(world, world.buildings[index], game.targetSpace)
  profileBlock "heroes":
    for offset in 0 ..< world.heroes.len:
      let index = (world.tick.int + offset) mod world.heroes.len
      updateHero(world, game.nextHeroes[index])

  swap(world.footmen, game.nextFootmen)
  for i, hero in game.nextHeroes:
    world.heroes[i][] = hero[]

  world.advanceSpells()
  for started in world.guardianStarts:world.guardianAttackStart(started.source,started.target)
  world.guardianStarts.setLen(0)
  world.advanceTowerShots()
  world.advanceNeutralWaves()
  world.resolveCombat()
  world.updateWards()
  # Movement changed the indexed positions before the second camp update.
  profileBlock "indexTargets":
    game.targetSpace.reset(20 * WorldScale)
    for i in 0 ..< world.footmen.len:
      let footman {.cursor.} = world.footmen[i]
      game.targetSpace.insert(i, footman.position.x, footman.position.z)
  if world.preparationTicksLeft() == 0:
    world.updateCamps(game.targetSpace)

  var write = 0
  for read in 0 ..< world.footmen.len:
    if world.footmen[read].state != Dying or
        world.footmen[read].deathTicks < FootmanDeathTicks + CorpseLingerTicks:
      if write != read:
        world.footmen[write] = world.footmen[read]
      inc write
    else:
      world.winterAttackRanks.del(world.footmen[read].id)
      when defined(replayEvents):
        world.lifecycleEvent(EntityRemoved, 0, world.footmen[read].id,
          CorpseExpired)
  world.footmen.setLen(write)

  profileBlock "separate":
    game.separateUnits()

  profileBlock "applyBody":
    for footman in world.footmen.mitems:
      if footman.ward: continue # Placed wards retain their exact static anchor.
      let before = footman.position
      applyBody(footman)
      if footman.state != Dying:
        footman.velocity.x += footman.position.x - before.x
        footman.velocity.z += footman.position.z - before.z
      settleOnLayer(footman.position, footman.navLayer, footman.team)
    for hero in world.heroes:
      let before = hero.position
      applyBody(hero)
      if hero.state != Dying:
        hero.velocity.x += hero.position.x - before.x
        hero.velocity.z += hero.position.z - before.z
      settleOnLayer(hero.position, hero.navLayer, hero.team)

  let
    redDead = world.forts[RedTeam.ord].hp <= 0
    blueDead = world.forts[BlueTeam.ord].hp <= 0
  if not defined(gotaTestRoom) and (redDead or blueDead):
    world.gameOver = true
    world.draw = redDead and blueDead
    world.winner = if redDead: BlueTeam else: RedTeam
    for footman in world.footmen.mitems:
      if footman.state == Dying:
        continue
      footman.animClip =
        if footman.ward: idleClip
        elif footman.camp == 0 and not world.draw and footman.team == world.winner:
          victoryClip
        else:
          idleClip
      footman.animTicks = 0
    for hero in world.heroes:
      let enemyGod = world.forts[1 - hero.team.ord]
      if enemyGod.hp <= 0:
        world.gainRewards(
          hero, GodXpReward, 0, enemyGod.id, enemyGod.center, GodDestroyed
        )
      if hero.state == Dying:
        continue
      hero.animClip =
        if world.draw or hero.team == world.winner:
          heroIdleClip
        else:
          heroDeathClip
      hero.animTicks = 0

  when defined(replayEvents):
    if world.gameOver:
      world.emit GameEvent(
        kind: MatchEnded, cause: GodDestroyed,
        amount: (if world.draw: -1 else: world.winner.ord),
        actor: world.eventEntity(0), target: world.eventEntity(0), related: -1
      )
    elif game.config.maxTicks > 0 and world.battleTick() == game.config.maxTicks:
      world.emit GameEvent(
        kind: MatchEnded, cause: TimeLimit, amount: -1,
        actor: world.eventEntity(0), target: world.eventEntity(0), related: -1
      )

  game.finishTick()

proc initLanePaths(map: MapData) =
  ## Samples symmetric lane goals without baking live buildings into roads.
  proc gate(lane: int, team: Team): ArenaStop =
    ## Places a lane endpoint between its two barracks at the fort exit.
    var midpoint: WorldPoint
    var count = 0
    for site in map.layout.barracks:
      if site.lane == lane and site.team == team.ord:
        midpoint = midpoint + worldPoint(site.position)
        inc count
    doAssert count == 2
    (
      GroundLayer,
      int(mapCoordinate(midpoint.x div count.int32)),
      int(mapCoordinate(midpoint.z div count.int32))
    )

  proc nearestStop(route: seq[ArenaStop], stop: ArenaStop): int =
    ## Finds the generated road sample nearest a fort exit during map setup.
    var best = int.high
    for i, candidate in route:
      let distance = (candidate.x - stop.x) * (candidate.x - stop.x) +
        (candidate.z - stop.z) * (candidate.z - stop.z)
      if distance < best:
        best = distance
        result = i

  for lane in [0, 1]:
    let
      source = map.layout.lanes[lane]
      first = gate(lane, RedTeam)
      last = gate(lane, BlueTeam)
      firstIndex = source.nearestStop(first)
      lastIndex = source.nearestStop(last)
    doAssert firstIndex < lastIndex
    var route = @[first]
    for i in firstIndex + 1 ..< lastIndex:
      route.add source[i]
    route.add last
    if lane == 1:
      route.setLen(route.len div 2 + route.len mod 2)
    lanePathPoints[lane].setLen(0)
    lanePathTiles[lane].setLen(0)
    if route.len == 0:
      continue
    var distance = 0'i64
    for i, stop in route:
      let point = pathPoint(stop.layer, stop.x, stop.z)
      if i > 0:
        let previous = route[i - 1]
        distance += integerSqrt(distanceSquared(
          worldPoint(point),
          worldPoint(pathPoint(previous.layer, previous.x, previous.z))
        ))
      let crossing = i > 0 and stop.layer != route[i - 1].layer
      var bend = false
      if i > 0 and i < route.high:
        let
          back = route[max(0, i - 5)]
          ahead = route[min(route.high, i + 5)]
          dx = int64(stop.x - back.x)
          dz = int64(stop.z - back.z)
          ex = int64(ahead.x - stop.x)
          ez = int64(ahead.z - stop.z)
        bend = distance >= WaypointSpacing div 2 and
          abs(dx * ez - dz * ex) > abs(dx * ex + dz * ez)
      if i == 0 or i == route.high or crossing or bend or
          distance >= WaypointSpacing:
        lanePathPoints[lane].add point
        lanePathTiles[lane].add PathTile(
          layer: stop.layer.int32, x: stop.x.int32, z: stop.z.int32)
        distance = 0

  proc mirrored(tile: PathTile): PathTile =
    ## Rotates a goal by 180 degrees on the same symmetric arena layer.
    PathTile(layer: tile.layer,
      x: int32(layers[tile.layer].width - 1) - tile.x,
      z: int32(layers[tile.layer].depth - 1) - tile.z)
  lanePathTiles[2].setLen(0)
  for i in countdown(lanePathTiles[0].high, 0):
    lanePathTiles[2].add mirrored(lanePathTiles[0][i])
  let middle = lanePathTiles[1]
  for i in countdown(middle.high, 0):
    let tile = mirrored(middle[i])
    if lanePathTiles[1][^1] != tile:
      lanePathTiles[1].add tile
  for lane in 0 .. 2:
    lanePathPoints[lane].setLen(0)
    for tile in lanePathTiles[lane]:
      lanePathPoints[lane].add pathPoint(int(tile.layer), int(tile.x), int(tile.z))

proc sampleMetrics*(game: Game, force = false) =
  ## Samples deterministic world counters and independent VM telemetry.
  if game.metrics == nil or game.world.stats == nil:
    return
  for slot, values in game.world.stats.values:
    for kind in MetricKind:
      game.metrics.set(slot, kind, values[kind])
    game.metrics.set(slot, LevelMetric, game.world.heroes[slot].level)
  game.history.capture(game.metrics, game.world.tick, force)

proc newGame*(
    map: MapData,
    spawnInterval: int32,
    botCount: int,
    replayMode: bool,
    replayData: ReplayData,
    drafting = true,
    draftMode = UniqueDraft,
    activeSeats: seq[int] = @[]
): Game =
  ## Builds one match session: world, lane paths, towers, and heroes.
  result = Game(
    world: World(
      draftMode:
        if replayMode: replayData.header.setup.draftMode else: draftMode,
      forts: startingForts(map),
      nextFootmanId: FirstFootmanId,
      winner: RedTeam,
      scriptObjects: [newSeqOfCap[WorldObject](256),
        newSeqOfCap[WorldObject](256)],
      scriptObjectsTick: [-1'i32, -1]
    ),
    map: map,
    replayMode: replayMode,
    replayData: replayData
  )
  let world = result.world
  world.spawnIntervalTicks = spawnInterval
  world.rng = initRng(map.seed)
  world.matchSeed = map.seed
  initTowers(world, map)
  initLanePaths(map)
  for team in Team:
    var point = worldPoint(map.layout.spawns[team.ord])
    point.y = fixedSurfaceHeight(point, team)
    world.heroSpawns[team.ord] = point

  var hallSeen: array[Team, array[3, bool]]
  for i, site in map.layout.barracks:
    var
      position = worldPoint(site.position)
      spawn = worldPoint(site.spawn)
    position.y = fixedSurfaceHeight(position, Team(site.team))
    spawn.y = fixedSurfaceHeight(spawn, Team(site.team))
    world.buildings.add Building(
      kind: BarracksBuilding, rangedHall: hallSeen[Team(site.team)][site.lane],
      id: FirstBarracksId + int32(i),
      team: Team(site.team), lane: site.lane,
      position: position, spawn: spawn,
      facing: heading(site.facing.x - site.position.x,
        site.facing.z - site.position.z),
      hp: BarracksHitPoints, maxHp: BarracksHitPoints
    )
    hallSeen[Team(site.team)][site.lane] = true
  for team in Team:
    for i, site in map.layout.guards[team.ord]:
      var position = worldPoint(site.position)
      position.y = fixedSurfaceHeight(position, team)
      world.buildings.add Building(
        id: FirstTowerId + 18 + int32(team.ord * 2 + i),
        kind: TowerBuilding,
        guardsGod: true,
        team: team,
        lane: -1,
        tier: GateTower,
        position: position,
        facing: heading(
          site.facing.x - site.position.x,
          site.facing.z - site.position.z
        ),
        hp: TowerHitPoints[GateTower],
        maxHp: TowerHitPoints[GateTower]
      )
  for team in Team:
    world.buildings.add Building(kind: TowerBuilding, fountain: true,
      id: FirstFountainId + team.ord.int32, team: team, lane: -1,
      position: world.heroSpawns[team.ord], hp: FountainHp, maxHp: FountainHp,
      facing: heading(0, if team == RedTeam: WorldScale else: -WorldScale))
  world.initOccupancy()
  world.initCamps(map)
  sightTerrain = buildSightTerrain()
  let visionCells = mapTiles() * mapTiles()
  for team in Team:
    world.teamVisible[team.ord] = newSeq[uint8](visionCells)
    world.teamExplored[team.ord] = newSeq[uint8](visionCells)
  for lane in 0 .. 2:
    laneWorldPaths[lane].setLen(0)
    laneWorldLayers[lane].setLen(0)
    for tile in lanePathTiles[lane]:
      laneWorldPaths[lane].add worldPoint(pathPoint(
        int(tile.layer),
        int(tile.x),
        int(tile.z)
      ))
      laneWorldLayers[lane].add tile.layer
  for fort in world.forts.mitems:
    fort.center.y = fixedSurfaceHeight(fort.center, fort.team)
  let heroSetup =
    if replayMode:
      replayData.header.setup.heroes
    else:
      block:
        let all = liveHeroSetup(botCount)
        var selected: seq[ReplayHero]
        for i, hero in all:
          if activeSeats.len == 0 or i in activeSeats:
            selected.add hero
        selected
  spawnHeroes(world, heroSetup)
  for hero in world.heroes:
    hero.drafted = true
    hero.initHeroCharges()
  world.stats = newCombatStats(world.heroes.len)
  result.metrics = newMetrics(world.heroes.len, TickRateNumerator, TickRateDenominator)
  for slot, hero in world.heroes:
    world.stats.teams[slot] = hero.team.ord
  doAssert world.heroes.len == heroSetup.len, "every configured hero must spawn"
  rebuildVision(world)
  world.heroTurnStart = seededHeroTurnStart(world)
  if (if replayMode: replayData.header.setup.drafting else: drafting):
    world.initDraft()
  if replayMode:
    validateReplayWorld(result)
  result.sampleMetrics(true)
  when defined(replayEvents):
    for fort in world.forts:
      world.lifecycleEvent(EntitySpawned, 0, fort.id, Initialization)
    for buildingSlot in 0 ..< world.buildings.len:
      let building {.cursor.} = world.buildings[buildingSlot]
      world.lifecycleEvent(EntitySpawned, 0, building.id, Initialization)
    for hero in world.heroes:
      world.lifecycleEvent(EntitySpawned, 0, hero.id, Initialization)

when defined(gotaTestRoom):
  const
    TestItems = [DewBalm, MistPhial, PrismStriders, HearthMap,
      Tidewalkers, StarCrucible]
    TestItemCount = 99'i32
    TestWaveTicks = ticks(15)

  proc spawnTestWave(world: World) =
    ## Sends three creeps per side along the room's upper lane.
    if world.footmen.len + 6 > UnitCap:
      return
    for team in Team:
      let direction = if team == RedTeam: 1'i32 else: -1'i32
      for slot in 0 ..< 3:
        let
          point = WorldPoint(
            x: -direction * 8 * WorldScale,
            z: (-10 + slot.int32) * WorldScale
          )
          facing = heading(direction * WorldScale, 0)
        var unit = Footman(
          id: world.nextFootmanId, team: team, lane: 0,
          kind: MeleeCreep, position: point, facing: facing,
          body: bindBody(point, facing, FootmanBodyRadius),
          hp: FootmanHp, state: Marching, animClip: runClip,
          swingTicks: -1, moveRevision: -1,
          navLayer: bindNavLayer(point, team)
        )
        inc world.nextFootmanId
        unit.advanceWaypoints()
        world.footmen.add unit

  proc resetTestCombat(game: Game) =
    ## Restores opposing towers, a shared lane, and two neutral camps.
    let world = game.world
    world.buildings.setLen(0)
    world.testTowerRespawnTick = 0
    for team in Team:
      let direction = if team == RedTeam: 1'i32 else: -1'i32
      world.buildings.add Building(
        id: FirstTowerId + team.ord.int32,
        team: team, kind: TowerBuilding, tier: OuterTower, lane: 0,
        position: WorldPoint(
          x: -direction * 11 * WorldScale, z: -10 * WorldScale
        ),
        facing: heading(direction * WorldScale, 0),
        hp: TowerHitPoints[OuterTower], maxHp: TowerHitPoints[OuterTower]
      )
    world.initOccupancy()
    for lane in 0 .. 2:
      lanePathPoints[lane].setLen(0)
      lanePathTiles[lane].setLen(0)
      laneWorldPaths[lane].setLen(0)
      laneWorldLayers[lane].setLen(0)
      for x in [6, 14, 22]:
        let point = pathPoint(GroundLayer, x, 5)
        lanePathPoints[lane].add point
        laneWorldPaths[lane].add worldPoint(point)
        laneWorldLayers[lane].add GroundLayer.int32
    world.camps = @[
      Camp(center: WorldPoint(x: -9 * WorldScale, z: 9 * WorldScale),
        tier: 3, count: 7, appearance: 4),
      Camp(center: WorldPoint(x: 9 * WorldScale, z: 9 * WorldScale),
        tier: 1, count: 1, appearance: 0)
    ]
    game.targetSpace.reset(20 * WorldScale)
    for index in 0 ..< world.camps.len:
      world.spawnCamp(index, game.targetSpace)
    world.spawnTestWave()
    world.spawnTimerTicks = TestWaveTicks

  proc woundTestHero*(game: Game) =
    ## Leaves enough missing health to exercise healing spells and items.
    let hero = game.world.heroes[0]
    hero.hp = max(1, hero.maxHp div 4)

  proc resetTestHero*(game: Game, class: HeroClass) =
    ## Restores the room's hero without rebuilding terrain or graphics assets.
    let world = game.world
    let hero = Hero(
      id: FirstHeroId, team: RedTeam, class: class, drafted: true,
      level: HeroMaxLevel, gold: 100_000,
      spawnPosition: WorldPoint(),
      facing: heading(0, -WorldScale)
    )
    hero.body = bindBody(hero.spawnPosition, hero.facing, HeroBodyRadius)
    hero.inventory = TestItems
    hero.refreshHeroStats()
    for slot in HeroAbilitySlot:
      hero.abilityLevels[slot] = abilityMaxLevel(slot)
    world.respawn(hero)
    hero.initHeroCharges()
    hero.animClip = heroIdleClip
    for slot in 0 ..< InventorySlots:
      hero.itemCounts[slot] = if TestItems[slot].itemSpec.kind == Consumable: TestItemCount else: 1
    world.heroes = @[hero]
    world.casts.setLen(0)
    world.itemUses.setLen(0)
    world.attackEffects.setLen(0)
    world.towerShots.setLen(0)
    world.footmen.setLen(0)
    game.resetTestCombat()
    world.stats = newCombatStats(1)
    world.scriptObjectsTick = [-1'i32, -1]
    game.metrics = newMetrics(1, TickRateNumerator, TickRateDenominator)
    game.history = default(MetricHistory)
    game.actionResults.setLen(0)
    world.rebuildVision()

  proc prepareTestTick*(game: Game) =
    ## Keeps input responsive and restores a fallen test hero immediately.
    game.world.heroTurnTicks = 0
    let hero = game.world.heroes[0]
    if hero.state == Dying:
      game.resetTestHero(hero.class)
    dec game.world.spawnTimerTicks
    if game.world.spawnTimerTicks <= 0:
      game.world.spawnTimerTicks += TestWaveTicks
      game.world.spawnTestWave()

  proc finishTestTick*(game: Game) =
    ## Restores the enemy tower and caps cooldowns without restocking items.
    let
      world = game.world
      hero = world.heroes[0]
    for tower in world.buildings.mitems:
      if tower.team == hero.team or tower.hp > 0:
        continue
      if world.testTowerRespawnTick == 0:
        world.testTowerRespawnTick = world.tick + ticks(5)
      elif world.tick >= world.testTowerRespawnTick:
        tower.hp = tower.maxHp
        tower.targetId = 0
        tower.attackTicks = 0
        world.testTowerRespawnTick = 0
    world.syncBuildings()
    for slot in HeroAbilitySlot:
      hero.cooldowns[slot] = min(hero.cooldowns[slot], ticks(1))
      hero.recharges[slot] = min(hero.recharges[slot], ticks(1))
    for kind in RecoveryKind:
      hero.potionCooldownEnds[kind] = min(
        hero.potionCooldownEnds[kind], game.world.tick + ticks(1)
      )
    hero.tideCooldownEnds = min(hero.tideCooldownEnds, game.world.tick + ticks(1))
    hero.portalCooldownEnds = min(
      hero.portalCooldownEnds, game.world.tick + ticks(1)
    )

  proc newTestGame*(class = VanguardKnight): Game =
    ## Creates a combat room with towers and mobs but no bots or replay tape.
    result = Game(
      map: generateTestRoom(),
      world: World(
        phase: Playing, rng: initRng(42), matchSeed: 42,
        nextFootmanId: FirstFootmanId,
        scriptObjectsTick: [-1'i32, -1]
      )
    )
    result.replayData.config.maxTicks = int32.high - ticks(1)
    result.replayData.config.players = @[PlayerConfig(name: "Test hero")]
    result.world.initOccupancy()
    sightTerrain = buildSightTerrain()
    for team in Team:
      result.world.teamVisible[team.ord] = newSeq[uint8](mapTiles() * mapTiles())
      result.world.teamExplored[team.ord] = newSeq[uint8](mapTiles() * mapTiles())
    result.resetTestHero(class)

proc scores*(world: World): seq[int] =
  ## Awards every hero on the victorious team one win.
  result.setLen(world.heroes.len)
  if world.gameOver and not world.draw:
    for slot, hero in world.heroes:
      if hero.team == world.winner:
        result[slot] = 1

proc totalXp*(world: World): seq[int] =
  ## Returns lifetime hero XP in platform seat order.
  for hero in world.heroes:
    result.add hero.totalXp
