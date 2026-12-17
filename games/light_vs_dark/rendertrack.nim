## Chunked 24 Hz render-track codec and clean World -> RenderFrame boundary.
##
## Produces self-contained, independently decodable 1-second (24-tick) chunks
## (`LVDTRACK`, schema v1) that native match recording, browser replay workers,
## and `graphics.nim` share without mutating or fabricating `World` state.

import
  std/[algorithm, bitops, math],
  fixxy,
  zippy,
  polyworld/metrics,
  content,
  maps,
  replays,
  sim,
  resourcepacks,
  woodcuttingpresentation,
  buildingprogress

const
  RenderTrackMagic* = "LVDTRACK"
  RenderTrackSchemaVersion* = 1'u16
  DefaultChunkTicks* = 24'u16
  NeverExploredTick* = 65535'u16
  RenderNeutralOwner* = 255'u8
  RenderTrackChunkCacheSlots* = 8
  MaxActivityBins* = 240
  MajorKillWindowTicks = 48'i32
  MajorKillThreshold = 4'i32
  MajorKillCooldownTicks = 120'i32

  # RenderUnit.flags bitmask.
  RufWoodAxe* = 1'u8 shl 0
  RufMoving* = 1'u8 shl 1
  RufAttacking* = 1'u8 shl 2
  RufHealing* = 1'u8 shl 3
  RufMounted* = 1'u8 shl 4
  RufDying* = 1'u8 shl 5
  RufChopping* = 1'u8 shl 6
  RufInsideBuilding* = 1'u8 shl 7

  # Unit delta changeMask bits.
  UcmPos = 1'u8 shl 0
  UcmFacing = 1'u8 shl 1
  UcmHp = 1'u8 shl 2
  UcmMana = 1'u8 shl 3
  UcmAnimSlot = 1'u8 shl 4
  UcmAnimPhase = 1'u8 shl 5
  UcmCarryPack = 1'u8 shl 6
  UcmFlags = 1'u8 shl 7

  # Building delta changeMask bits.
  BcmOwner = 1'u8 shl 0
  BcmHp = 1'u8 shl 1
  BcmState = 1'u8 shl 2
  BcmStage = 1'u8 shl 3
  BcmUpgrade = 1'u8 shl 4
  BcmProgress = 1'u8 shl 5

type
  RenderTrackError* = object of CatchableError

  RenderPlayer* = object
    gold*, wood*, foodUsed*, foodCap*: int32
    defeated*: bool
    team*: int32
    kills*, losses*, unitsTrained*, buildingsBuilt*: int32

  RenderUnit* = object
    id*: int32
    owner*: uint8
    kind*: uint8
    x*, z*: float32
    facing*: float32
    hp*, maxHp*: uint16
    mana*: uint8
    animSlot*: uint8
    animPhase*: uint8
    carryPack*: uint8
    flags*: uint8

  RenderBuilding* = object
    id*: int32
    owner*: uint8
    kind*: uint8
    ox*, oy*: uint16
    hp*, maxHp*: uint16
    state*: uint8
    stage*: uint8
    upgrade*: uint8
    progress*: uint8

  RenderProjectile* = object
    id*: int32
    owner*: uint8
    kind*: uint8
    x*, y*, z*: float32
    vx*, vy*, vz*: float32
    ageTicks*: uint16

  RenderEventKind* = enum
    RevArrowHit
    RevCatapultSplash
    RevDeath
    RevBuildingDestroy
    RevSpellCast

  RenderEvent* = object
    tick*: int32
    kind*: RenderEventKind
    x*, z*: float32
    owner*: uint8
    seed*: uint32

  ChoppedTreeEvent* = object
    tick*: int32
    tileIdx*: uint32

  RenderMarkerKind* = enum
    RmkMajorKill
    RmkBuildingDestroyed
    RmkVictory

  RenderMarker* = object
    tick*: int32
    kind*: RenderMarkerKind
    owner*: uint8
    x*, z*: float32
    detail*: uint8

  ChunkIndexEntry* = object
    startTick*: int32
    tickCount*: uint16
    byteOffset*: uint32
    compressedBytes*: uint32
    uncompressedBytes*: uint32

  RenderFrame* = object
    tick*: int32
    over*: bool
    winner*: int32
    players*: seq[RenderPlayer]
    units*: seq[RenderUnit]
    buildings*: seq[RenderBuilding]
    projectiles*: seq[RenderProjectile]
    choppedTreeCount*: int32
    events*: seq[RenderEvent]
    sightBits*: seq[seq[uint8]]

  CachedRenderChunk = object
    chunkIdx: int
    lastUse: uint64
    frames: seq[RenderFrame]

  RenderTrackStats* = object
    totalCompressedBytes*: int
    headerFixedBytes*: int
    metaCompressedBytes*: int
    metaUncompressedBytes*: int
    chunkIndexBytes*: int
    chunksCompressedBytes*: int
    chunksUncompressedBytes*: int
    rawEntityBytes*: int
    rawSightAnchorBytes*: int
    rawSightDeltaBytes*: int
    rawMetaExploredBytes*: int
    rawMetaOtherBytes*: int

  RenderTrack* = ref object
    schemaVersion*: uint16
    gameVersion*: uint16
    tapeSha256*: array[32, byte]
    mapSeed*: uint32
    mapSize*: uint16
    seatCount*: uint8
    tickRateHz*: uint8
    totalTicks*: int32
    chunkTicks*: uint16
    posScale*: uint16
    appearanceCatalog*: seq[tuple[owner: uint8, kind: uint8]]
    choppedTrees*: seq[ChoppedTreeEvent]
    seenChops: seq[seq[ChoppedTreeEvent]]
    firstExploredTick*: seq[seq[uint16]]
    activityBins*: seq[uint16]
    markers*: seq[RenderMarker]
    chunkOffsets*: seq[ChunkIndexEntry]
    payload: seq[byte]
    chunkCache: seq[CachedRenderChunk]
    cacheClock: uint64
    metaCompressedBytes*: int
    metaUncompressedBytes*: int

  RecordedUnit = object
    id: int32
    owner, kind: uint8
    qx, qz: uint16
    qf: uint8
    rawFacing: Fixed
    hp, maxHp: uint16
    mana, animSlot, animPhase, carryPack, flags: uint8

  RecordedFrame = object
    tick: int32
    over: bool
    winner: int32
    choppedTreeCount: int32
    players: seq[RenderPlayer]
    units: seq[RecordedUnit]
    buildings: seq[RenderBuilding]
    projectiles: seq[RenderProjectile]
    events: seq[RenderEvent]

  RenderTrackRecorder* = ref object
    tapeSha256: array[32, byte]
    mapSeed: uint32
    mapSize: uint16
    seatCount: uint8
    tickRateHz: uint8
    chunkTicks: uint16
    posScale: uint16
    totalTicks: int32
    appearanceSeen: array[16, array[UnitKind, bool]]
    appearanceCatalog: seq[tuple[owner: uint8, kind: uint8]]
    choppedTrees: seq[ChoppedTreeEvent]
    seenChops: seq[seq[ChoppedTreeEvent]]
    firstExploredTick: seq[seq[uint16]]
    prevExploredCount: seq[int32]
    prevExploredWords: seq[seq[uint64]]
    prevSightWords: seq[seq[uint64]]
    tickActivity: seq[uint32]
    markers: seq[RenderMarker]
    chunkOffsets: seq[ChunkIndexEntry]
    chunkPayload: seq[byte]
    chunkBuf: seq[byte]
    chunkStartTick: int32
    chunkFrameCount: int
    prevFrame: RecordedFrame
    curFrame: RecordedFrame
    prevDyingUnitIds: seq[int32]
    curDyingUnitIds: seq[int32]
    prevDyingBuildingIds: seq[int32]
    curDyingBuildingIds: seq[int32]
    uRemoved: seq[int]
    uUpdated: seq[tuple[idx: int, mask: uint8, curIdx: int]]
    uAdded: seq[int]
    bRemoved: seq[int]
    bUpdated: seq[tuple[idx: int, mask: uint8, curIdx: int]]
    bAdded: seq[int]
    dirtySightBuf: seq[tuple[byteIdx: int32, diff: uint8]]
    prevSpellCount: int
    recordedVictory: bool
    recentDeaths: seq[tuple[tick: int32, x: float32, z: float32, owner: uint8]]
    lastMajorKillTick: int32
    stats*: RenderTrackStats

# Low-level little-endian and varint binary helpers

proc choosePosScale*(mapSize: int): uint16 {.inline.} =
  if mapSize <= 255: 256'u16
  elif mapSize <= 511: 128'u16
  elif mapSize <= 1023: 64'u16
  else: 16'u16

proc quantizePos*(v: float32, posScale: uint16): uint16 {.inline.} =
  uint16(clamp(int(round(v * float32(posScale))), 0, int(uint16.high)))

proc dequantizePos*(q: uint16, posScale: uint16): float32 {.inline.} =
  float32(q) / float32(posScale)

proc quantizeFacing*(rad: float32): uint8 {.inline.} =
  const TwoPi = 2.0'f32 * PI.float32
  var norm = rad mod TwoPi
  if norm < 0.0'f32:
    norm += TwoPi
  uint8(int(round(norm * 256.0'f32 / TwoPi)) and 0xFF)

proc dequantizeFacing*(q: uint8): float32 {.inline.} =
  const Step = 2.0'f32 * PI.float32 / 256.0'f32
  float32(q) * Step

proc writeU8(buf: var seq[byte], v: uint8) {.inline.} =
  buf.add v

proc writeU16(buf: var seq[byte], v: uint16) {.inline.} =
  buf.add byte(v and 0xFF'u16)
  buf.add byte((v shr 8) and 0xFF'u16)

proc writeU32(buf: var seq[byte], v: uint32) {.inline.} =
  buf.add byte(v and 0xFF'u32)
  buf.add byte((v shr 8) and 0xFF'u32)
  buf.add byte((v shr 16) and 0xFF'u32)
  buf.add byte((v shr 24) and 0xFF'u32)

proc writeI32(buf: var seq[byte], v: int32) {.inline.} =
  writeU32(buf, cast[uint32](v))

proc writeF32(buf: var seq[byte], v: float32) {.inline.} =
  writeU32(buf, cast[uint32](v))

proc writeVarUint(buf: var seq[byte], val: uint64) {.inline.} =
  var v = val
  while v >= 0x80'u64:
    buf.add byte((v and 0x7F'u64) or 0x80'u64)
    v = v shr 7
  buf.add byte(v)

proc writeVarInt(buf: var seq[byte], val: int64) {.inline.} =
  let zz = cast[uint64]((val shl 1) xor (val shr 63))
  writeVarUint(buf, zz)

type ByteReader = object
  data: ptr UncheckedArray[byte]
  len: int
  pos: int

proc initReader(bytes: openArray[byte]): ByteReader {.inline.} =
  if bytes.len > 0:
    ByteReader(data: cast[ptr UncheckedArray[byte]](bytes[0].unsafeAddr), len: bytes.len, pos: 0)
  else:
    ByteReader(data: nil, len: 0, pos: 0)

proc initReader(s: string): ByteReader {.inline.} =
  if s.len > 0:
    ByteReader(data: cast[ptr UncheckedArray[byte]](s[0].unsafeAddr), len: s.len, pos: 0)
  else:
    ByteReader(data: nil, len: 0, pos: 0)

proc ensureBytes(r: ByteReader, n: int) {.inline.} =
  if n < 0 or r.pos + n > r.len:
    raise newException(RenderTrackError, "Unexpected end of render track stream")

proc readU8(r: var ByteReader): uint8 {.inline.} =
  r.ensureBytes(1)
  result = r.data[r.pos]
  inc r.pos

proc readU16(r: var ByteReader): uint16 {.inline.} =
  r.ensureBytes(2)
  result = uint16(r.data[r.pos]) or (uint16(r.data[r.pos + 1]) shl 8)
  r.pos += 2

proc readU32(r: var ByteReader): uint32 {.inline.} =
  r.ensureBytes(4)
  result = uint32(r.data[r.pos]) or
    (uint32(r.data[r.pos + 1]) shl 8) or
    (uint32(r.data[r.pos + 2]) shl 16) or
    (uint32(r.data[r.pos + 3]) shl 24)
  r.pos += 4

proc readI32(r: var ByteReader): int32 {.inline.} =
  cast[int32](r.readU32())

proc readF32(r: var ByteReader): float32 {.inline.} =
  cast[float32](r.readU32())

proc readVarUint(r: var ByteReader): uint64 {.inline.} =
  var shift = 0
  while true:
    if r.pos >= r.len or shift >= 64:
      raise newException(RenderTrackError, "Malformed varuint in render track")
    let b = r.data[r.pos]
    inc r.pos
    result = result or (uint64(b and 0x7F'u8) shl shift)
    if (b and 0x80'u8) == 0:
      return
    shift += 7

proc readVarInt(r: var ByteReader): int64 {.inline.} =
  let zz = r.readVarUint()
  cast[int64]((zz shr 1) xor (0'u64 - (zz and 1'u64)))

# Visibility and exploration query helpers

proc sightByteCount*(mapSize: int): int {.inline.} =
  (mapSize * mapSize + 7) div 8

proc isTileVisible*(frame: RenderFrame, seat, tileIdx: int): bool {.inline.} =
  if seat < 0 or seat >= frame.sightBits.len or tileIdx < 0:
    return false
  let byteIdx = tileIdx shr 3
  if byteIdx >= frame.sightBits[seat].len:
    return false
  (frame.sightBits[seat][byteIdx] and (1'u8 shl (tileIdx and 7))) != 0

proc isTileExplored*(track: RenderTrack, seat, tileIdx: int, tick: int32): bool {.inline.} =
  if track == nil or seat < 0 or seat >= track.firstExploredTick.len:
    return false
  if tileIdx < 0 or tileIdx >= track.firstExploredTick[seat].len:
    return false
  let first = track.firstExploredTick[seat][tileIdx]
  first != NeverExploredTick and int32(first) <= tick

# World -> RenderFrame capture

proc buildingStageByte(b: Building): uint8 {.inline.} =
  if b.buildTotal > 0 and b.buildTicks <= b.buildTotal div 2: 1'u8 else: 0'u8

proc buildingProgressByte(b: Building): uint8 {.inline.} =
  let job = b.buildingProgress()
  if job.work != NoBuildingWork and job.total > 0:
    uint8(clamp(job.done * 255 div job.total, 0, 255))
  else:
    0'u8

proc unitAnimPhaseByte(u: Unit): uint8 {.inline.} =
  if u.animation in {DeathAnimation, VictoryAnimation}:
    uint8(clamp(u.animationTicks, 0, 255))
  else:
    uint8(max(0'i32, u.animationTicks) mod 240)

proc predictedAnimPhase(prevSlot, prevPhase, curSlot, curFlags: uint8): uint8 {.inline.} =
  if curSlot == prevSlot and
      (curFlags and RufDying) == 0 and
      curSlot != uint8(DeathAnimation.ord) and
      curSlot != uint8(VictoryAnimation.ord):
    uint8((int(prevPhase) + 1) mod 240)
  else:
    prevPhase

proc projectileHeightAndVelY(
    kind: ProjectileKind,
    phase, durationTicks: float32
): tuple[y, vy: float32] {.inline.} =
  let arcPeak =
    if kind == SiegeStone: 4.0'f32
    elif kind in {UnitArrow, TowerArrow}: 1.1'f32
    else: 0.35'f32
  let baseY = 0.85'f32
  result.y = baseY + 4.0'f32 * arcPeak * phase * (1.0'f32 - phase)
  if durationTicks > 0.0'f32:
    result.vy = 4.0'f32 * arcPeak * (1.0'f32 - 2.0'f32 * phase) / durationTicks
  else:
    result.vy = 0.0'f32

proc captureRenderFrame*(
    world: World,
    posScale: uint16 = 0,
    events: openArray[RenderEvent] = []
): RenderFrame =
  ## Captures one self-contained RenderFrame snapshot from `world` without mutating it.
  let
    side = int(world.map.side)
    tiles = side * side
    seatCount = world.players.len
    sightBytes = sightByteCount(side)
    scale = if posScale > 0: posScale else: choosePosScale(side)

  result.tick = world.tick
  result.over = world.over
  result.winner = world.winner
  result.choppedTreeCount = int32(world.terrainEdits.len)

  result.players.setLen(seatCount)
  for seat in 0 ..< seatCount:
    let p = world.players[seat]
    let kills =
      if world.stats != nil and seat < world.stats.values.len:
        int32(world.stats.values[seat][KillsMetric])
      else:
        0'i32
    result.players[seat] = RenderPlayer(
      gold: p.gold,
      wood: p.wood,
      foodUsed: p.foodUsed,
      foodCap: p.foodCap,
      defeated: p.defeated,
      team: world.diplomacy.teamFor(int32(seat)),
      kills: kills,
      losses: p.unitsLost,
      unitsTrained: p.unitsTrained,
      buildingsBuilt: p.buildingsBuilt
    )

  result.units.setLen(world.units.len)
  for i, u in world.units:
    let
      dir = direction(u.body.facing)
      rawFacing = arctan2(toFloat32(dir.x), toFloat32(dir.y))
      qx = quantizePos(toFloat32(u.body.pos.x), scale)
      qz = quantizePos(toFloat32(u.body.pos.y), scale)
      qf = quantizeFacing(rawFacing)
    var flags = 0'u8
    if u.woodAxeVisible: flags = flags or RufWoodAxe
    if u.state in {UnitMoving, UnitChasing, UnitToMine, UnitToDropGold,
        UnitToTree, UnitToDropWood, UnitToBuild, UnitToRepair}:
      flags = flags or RufMoving
    if u.state == UnitAttacking: flags = flags or RufAttacking
    if u.healEffectTicks > 0: flags = flags or RufHealing
    if u.kind in {KnightUnit, CatapultUnit}: flags = flags or RufMounted
    if u.state == UnitDying: flags = flags or RufDying
    if u.state == UnitChopping: flags = flags or RufChopping
    if u.state.isInsideBuilding: flags = flags or RufInsideBuilding

    result.units[i] = RenderUnit(
      id: u.id,
      owner: uint8(clamp(u.owner, 0, 254)),
      kind: uint8(u.kind.ord),
      x: dequantizePos(qx, scale),
      z: dequantizePos(qz, scale),
      facing: dequantizeFacing(qf),
      hp: uint16(clamp(u.hp, 0, int32(uint16.high))),
      maxHp: uint16(clamp(unitOf(u.owner, u.kind).hp, 1, int32(uint16.high))),
      mana: uint8(clamp(u.mana, 0, 255)),
      animSlot: uint8(u.animation.ord),
      animPhase: unitAnimPhaseByte(u),
      carryPack: uint8(carriedPack(u.kind, u.hp, u.carryGold, u.carryWood).ord),
      flags: flags
    )

  result.buildings.setLen(world.buildings.len)
  for i in 0 ..< world.buildings.len:
    let b = addr world.buildings[i]
    result.buildings[i] = RenderBuilding(
      id: b.id,
      owner: if b.owner < 0: RenderNeutralOwner else: uint8(clamp(b.owner, 0, 254)),
      kind: uint8(b.kind.ord),
      ox: uint16(max(0'i32, int32(b.origin.x))),
      oy: uint16(max(0'i32, int32(b.origin.y))),
      hp: uint16(clamp(b.hp, 0, int32(uint16.high))),
      maxHp: uint16(clamp(b.maxHp, 1, int32(uint16.high))),
      state: uint8(b.state.ord),
      stage: buildingStageByte(b[]),
      upgrade: uint8(b.towerUpgrade.ord),
      progress: buildingProgressByte(b[])
    )

  for shot in world.projectiles:
    if shot.impactTick <= shot.launchTick:
      continue
    let
      ox = toFloat32(shot.origin.x)
      oz = toFloat32(shot.origin.y)
      dx = toFloat32(shot.destination.x)
      dz = toFloat32(shot.destination.y)
      dur = float32(shot.impactTick - shot.launchTick)
      elapsed = clamp(float32(world.tick - shot.launchTick), 0.0'f32, dur)
      phase = elapsed / dur
      (py, pvy) = projectileHeightAndVelY(shot.kind, phase, dur)
    result.projectiles.add RenderProjectile(
      id: shot.sourceId xor (shot.startTick shl 12),
      owner: if shot.owner < 0: RenderNeutralOwner else: uint8(clamp(shot.owner, 0, 254)),
      kind: uint8(shot.kind.ord),
      x: ox + (dx - ox) * phase,
      y: py,
      z: oz + (dz - oz) * phase,
      vx: (dx - ox) / dur,
      vy: pvy,
      vz: (dz - oz) / dur,
      ageTicks: uint16(clamp(world.tick - shot.launchTick, 0, int32(uint16.high)))
    )

  if events.len > 0:
    result.events = @events

  result.sightBits.setLen(seatCount)
  let wordCount = (tiles + 63) shr 6
  for seat in 0 ..< seatCount:
    result.sightBits[seat] = newSeq[uint8](sightBytes)
    if seat < world.sightWords.len and world.sightWords[seat].len >= wordCount and
        sightBytes > 0:
      when cpuEndian == littleEndian:
        copyMem(result.sightBits[seat][0].addr,
          world.sightWords[seat][0].unsafeAddr, sightBytes)
      else:
        for b in 0 ..< sightBytes:
          result.sightBits[seat][b] = uint8(
            (world.sightWords[seat][b shr 3] shr ((b and 7) * 8)) and 0xFF'u64
          )
    elif seat < world.visibleStamp.len and seat < world.visionGeneration.len and
        world.visibleStamp[seat].len >= tiles:
      let gen = world.visionGeneration[seat]
      var byteIdx = 0
      var tile = 0
      while tile + 8 <= tiles:
        var mask = 0'u8
        if world.visibleStamp[seat][tile] == gen: mask = mask or 1'u8
        if world.visibleStamp[seat][tile + 1] == gen: mask = mask or 2'u8
        if world.visibleStamp[seat][tile + 2] == gen: mask = mask or 4'u8
        if world.visibleStamp[seat][tile + 3] == gen: mask = mask or 8'u8
        if world.visibleStamp[seat][tile + 4] == gen: mask = mask or 16'u8
        if world.visibleStamp[seat][tile + 5] == gen: mask = mask or 32'u8
        if world.visibleStamp[seat][tile + 6] == gen: mask = mask or 64'u8
        if world.visibleStamp[seat][tile + 7] == gen: mask = mask or 128'u8
        result.sightBits[seat][byteIdx] = mask
        inc byteIdx
        tile += 8
      if tile < tiles:
        var mask = 0'u8
        var bit = 0
        while tile < tiles:
          if world.visibleStamp[seat][tile] == gen:
            mask = mask or (1'u8 shl bit)
          inc tile
          inc bit
        result.sightBits[seat][byteIdx] = mask

# Chunk serialization (anchor frame + compact per-tick deltas)

proc writePlayer(buf: var seq[byte], p: RenderPlayer) =
  writeVarInt(buf, p.gold)
  writeVarInt(buf, p.wood)
  writeVarInt(buf, p.foodUsed)
  writeVarInt(buf, p.foodCap)
  writeU8(buf, if p.defeated: 1'u8 else: 0'u8)
  writeVarInt(buf, p.team)
  writeVarInt(buf, p.kills)
  writeVarInt(buf, p.losses)
  writeVarInt(buf, p.unitsTrained)
  writeVarInt(buf, p.buildingsBuilt)

proc readPlayer(r: var ByteReader): RenderPlayer =
  result.gold = int32(r.readVarInt())
  result.wood = int32(r.readVarInt())
  result.foodUsed = int32(r.readVarInt())
  result.foodCap = int32(r.readVarInt())
  result.defeated = r.readU8() != 0
  result.team = int32(r.readVarInt())
  result.kills = int32(r.readVarInt())
  result.losses = int32(r.readVarInt())
  result.unitsTrained = int32(r.readVarInt())
  result.buildingsBuilt = int32(r.readVarInt())

proc writeUnitFull(buf: var seq[byte], u: RenderUnit, prevId: var int32, posScale: uint16) =
  writeVarInt(buf, int64(u.id) - int64(prevId))
  prevId = u.id
  writeU8(buf, u.owner)
  writeU8(buf, u.kind)
  writeU16(buf, quantizePos(u.x, posScale))
  writeU16(buf, quantizePos(u.z, posScale))
  writeU8(buf, quantizeFacing(u.facing))
  writeVarUint(buf, u.hp)
  writeVarUint(buf, u.maxHp)
  writeU8(buf, u.mana)
  writeU8(buf, u.animSlot)
  writeU8(buf, u.animPhase)
  writeU8(buf, u.carryPack)
  writeU8(buf, u.flags)

proc readUnitFull(r: var ByteReader, prevId: var int32, posScale: uint16): RenderUnit =
  prevId = int32(int64(prevId) + r.readVarInt())
  result.id = prevId
  result.owner = r.readU8()
  result.kind = r.readU8()
  result.x = dequantizePos(r.readU16(), posScale)
  result.z = dequantizePos(r.readU16(), posScale)
  result.facing = dequantizeFacing(r.readU8())
  result.hp = uint16(r.readVarUint())
  result.maxHp = uint16(r.readVarUint())
  result.mana = r.readU8()
  result.animSlot = r.readU8()
  result.animPhase = r.readU8()
  result.carryPack = r.readU8()
  result.flags = r.readU8()

proc writeBuildingFull(buf: var seq[byte], b: RenderBuilding, prevId: var int32) =
  writeVarInt(buf, int64(b.id) - int64(prevId))
  prevId = b.id
  writeU8(buf, b.owner)
  writeU8(buf, b.kind)
  writeU16(buf, b.ox)
  writeU16(buf, b.oy)
  writeVarUint(buf, b.hp)
  writeVarUint(buf, b.maxHp)
  writeU8(buf, b.state)
  writeU8(buf, b.stage)
  writeU8(buf, b.upgrade)
  writeU8(buf, b.progress)

proc readBuildingFull(r: var ByteReader, prevId: var int32): RenderBuilding =
  prevId = int32(int64(prevId) + r.readVarInt())
  result.id = prevId
  result.owner = r.readU8()
  result.kind = r.readU8()
  result.ox = r.readU16()
  result.oy = r.readU16()
  result.hp = uint16(r.readVarUint())
  result.maxHp = uint16(r.readVarUint())
  result.state = r.readU8()
  result.stage = r.readU8()
  result.upgrade = r.readU8()
  result.progress = r.readU8()

proc writeProjectilesAndEvents(
    buf: var seq[byte],
    projectiles: openArray[RenderProjectile],
    events: openArray[RenderEvent],
    posScale: uint16
) =
  writeVarUint(buf, uint64(projectiles.len))
  for p in projectiles:
    writeI32(buf, p.id)
    writeU8(buf, p.owner)
    writeU8(buf, p.kind)
    writeF32(buf, p.x)
    writeF32(buf, p.y)
    writeF32(buf, p.z)
    writeF32(buf, p.vx)
    writeF32(buf, p.vy)
    writeF32(buf, p.vz)
    writeU16(buf, p.ageTicks)

  writeVarUint(buf, uint64(events.len))
  for ev in events:
    writeU8(buf, uint8(ev.kind.ord))
    writeU8(buf, ev.owner)
    writeU16(buf, quantizePos(ev.x, posScale))
    writeU16(buf, quantizePos(ev.z, posScale))
    writeU32(buf, ev.seed)

proc readProjectilesAndEvents(
    r: var ByteReader,
    tick: int32,
    posScale: uint16,
    projectiles: var seq[RenderProjectile],
    events: var seq[RenderEvent]
) =
  let pCount = int(r.readVarUint())
  projectiles.setLen(pCount)
  for i in 0 ..< pCount:
    projectiles[i] = RenderProjectile(
      id: r.readI32(),
      owner: r.readU8(),
      kind: r.readU8(),
      x: r.readF32(),
      y: r.readF32(),
      z: r.readF32(),
      vx: r.readF32(),
      vy: r.readF32(),
      vz: r.readF32(),
      ageTicks: r.readU16()
    )

  let eCount = int(r.readVarUint())
  events.setLen(eCount)
  for i in 0 ..< eCount:
    let kOrd = r.readU8()
    if int(kOrd) > RenderEventKind.high.ord:
      raise newException(RenderTrackError, "Invalid RenderEventKind ordinal")
    events[i] = RenderEvent(
      tick: tick,
      kind: RenderEventKind(kOrd),
      owner: r.readU8(),
      x: dequantizePos(r.readU16(), posScale),
      z: dequantizePos(r.readU16(), posScale),
      seed: r.readU32()
    )

proc encodeAnchorFrame(
    buf: var seq[byte],
    frame: RenderFrame,
    posScale: uint16,
    stats: var RenderTrackStats
) =
  let entityStart = buf.len
  writeI32(buf, frame.tick)
  writeU8(buf, if frame.over: 1'u8 else: 0'u8)
  writeVarInt(buf, frame.winner)
  writeVarUint(buf, uint64(max(0'i32, frame.choppedTreeCount)))

  for p in frame.players:
    writePlayer(buf, p)

  writeVarUint(buf, uint64(frame.units.len))
  var prevUnitId = 0'i32
  for u in frame.units:
    writeUnitFull(buf, u, prevUnitId, posScale)

  writeVarUint(buf, uint64(frame.buildings.len))
  var prevBuildingId = 0'i32
  for b in frame.buildings:
    writeBuildingFull(buf, b, prevBuildingId)

  writeProjectilesAndEvents(buf, frame.projectiles, frame.events, posScale)
  stats.rawEntityBytes += buf.len - entityStart

  let sightStart = buf.len
  for seat in 0 ..< frame.sightBits.len:
    let n = frame.sightBits[seat].len
    if n > 0:
      let dstStart = buf.len
      buf.setLen(dstStart + n)
      copyMem(buf[dstStart].addr, frame.sightBits[seat][0].unsafeAddr, n)
  stats.rawSightAnchorBytes += buf.len - sightStart

proc decodeAnchorFrame(
    r: var ByteReader,
    seatCount, sightBytes: int,
    posScale: uint16
): RenderFrame =
  result.tick = r.readI32()
  result.over = r.readU8() != 0
  result.winner = int32(r.readVarInt())
  result.choppedTreeCount = int32(r.readVarUint())

  result.players.setLen(seatCount)
  for seat in 0 ..< seatCount:
    result.players[seat] = r.readPlayer()

  let uCount = int(r.readVarUint())
  result.units.setLen(uCount)
  var prevUnitId = 0'i32
  for i in 0 ..< uCount:
    result.units[i] = r.readUnitFull(prevUnitId, posScale)

  let bCount = int(r.readVarUint())
  result.buildings.setLen(bCount)
  var prevBuildingId = 0'i32
  for i in 0 ..< bCount:
    result.buildings[i] = r.readBuildingFull(prevBuildingId)

  readProjectilesAndEvents(r, result.tick, posScale, result.projectiles, result.events)

  result.sightBits.setLen(seatCount)
  for seat in 0 ..< seatCount:
    result.sightBits[seat] = newSeq[uint8](sightBytes)
    if sightBytes > 0:
      r.ensureBytes(sightBytes)
      copyMem(result.sightBits[seat][0].addr, r.data[r.pos].unsafeAddr, sightBytes)
      r.pos += sightBytes

proc encodeDeltaFrame(
    buf: var seq[byte],
    prev, cur: RenderFrame,
    posScale: uint16,
    stats: var RenderTrackStats
) =
  let entityStart = buf.len
  var headerFlags = 0'u8
  if cur.over != prev.over or cur.winner != prev.winner:
    headerFlags = headerFlags or 1'u8
  if cur.choppedTreeCount != prev.choppedTreeCount:
    headerFlags = headerFlags or 2'u8
  if cur.tick != prev.tick + 1:
    headerFlags = headerFlags or 4'u8
  writeU8(buf, headerFlags)
  if (headerFlags and 1'u8) != 0:
    writeU8(buf, if cur.over: 1'u8 else: 0'u8)
    writeVarInt(buf, cur.winner)
  if (headerFlags and 2'u8) != 0:
    writeVarInt(buf, int64(cur.choppedTreeCount) - int64(prev.choppedTreeCount))
  if (headerFlags and 4'u8) != 0:
    writeVarInt(buf, int64(cur.tick) - int64(prev.tick))

  # Players delta: bitmask of changed seats + field deltas.
  var changedPlayers = 0'u64
  for s in 0 ..< cur.players.len:
    if cur.players[s] != prev.players[s]:
      changedPlayers = changedPlayers or (1'u64 shl s)
  writeVarUint(buf, changedPlayers)
  for s in 0 ..< cur.players.len:
    if (changedPlayers and (1'u64 shl s)) != 0:
      let
        a = prev.players[s]
        b = cur.players[s]
      writeVarInt(buf, int64(b.gold) - int64(a.gold))
      writeVarInt(buf, int64(b.wood) - int64(a.wood))
      writeVarInt(buf, int64(b.foodUsed) - int64(a.foodUsed))
      writeVarInt(buf, int64(b.foodCap) - int64(a.foodCap))
      writeU8(buf, if b.defeated: 1'u8 else: 0'u8)
      writeVarInt(buf, int64(b.team) - int64(a.team))
      writeVarInt(buf, int64(b.kills) - int64(a.kills))
      writeVarInt(buf, int64(b.losses) - int64(a.losses))
      writeVarInt(buf, int64(b.unitsTrained) - int64(a.unitsTrained))
      writeVarInt(buf, int64(b.buildingsBuilt) - int64(a.buildingsBuilt))

  # Units O(N) merge walk (units are sorted by id ascending).
  var
    removedIdx: seq[int]
    updated: seq[tuple[idx: int, mask: uint8, curIdx: int]]
    added: seq[int]
    pi = 0
    ci = 0
  while pi < prev.units.len and ci < cur.units.len:
    let
      pu = prev.units[pi]
      cu = cur.units[ci]
    if pu.id < cu.id:
      removedIdx.add pi
      inc pi
    elif cu.id < pu.id:
      added.add ci
      inc ci
    else:
      var mask = 0'u8
      let
        pqx = quantizePos(pu.x, posScale)
        pqz = quantizePos(pu.z, posScale)
        cqx = quantizePos(cu.x, posScale)
        cqz = quantizePos(cu.z, posScale)
      if cqx != pqx or cqz != pqz: mask = mask or UcmPos
      if quantizeFacing(cu.facing) != quantizeFacing(pu.facing): mask = mask or UcmFacing
      if cu.hp != pu.hp or cu.maxHp != pu.maxHp: mask = mask or UcmHp
      if cu.mana != pu.mana: mask = mask or UcmMana
      if cu.animSlot != pu.animSlot: mask = mask or UcmAnimSlot
      let predPhase = predictedAnimPhase(pu.animSlot, pu.animPhase, cu.animSlot, cu.flags)
      if cu.animPhase != predPhase: mask = mask or UcmAnimPhase
      if cu.carryPack != pu.carryPack: mask = mask or UcmCarryPack
      if cu.flags != pu.flags: mask = mask or UcmFlags
      if mask != 0:
        updated.add (pi, mask, ci)
      inc pi
      inc ci
  while pi < prev.units.len:
    removedIdx.add pi
    inc pi
  while ci < cur.units.len:
    added.add ci
    inc ci

  writeVarUint(buf, uint64(removedIdx.len))
  var lastIdx = 0
  for idx in removedIdx:
    writeVarUint(buf, uint64(idx - lastIdx))
    lastIdx = idx

  writeVarUint(buf, uint64(updated.len))
  lastIdx = 0
  for item in updated:
    writeVarUint(buf, uint64(item.idx - lastIdx))
    lastIdx = item.idx
    writeU8(buf, item.mask)
    let
      pu = prev.units[item.idx]
      cu = cur.units[item.curIdx]
    if (item.mask and UcmPos) != 0:
      writeVarInt(buf, int64(quantizePos(cu.x, posScale)) - int64(quantizePos(pu.x, posScale)))
      writeVarInt(buf, int64(quantizePos(cu.z, posScale)) - int64(quantizePos(pu.z, posScale)))
    if (item.mask and UcmFacing) != 0:
      writeU8(buf, quantizeFacing(cu.facing))
    if (item.mask and UcmHp) != 0:
      writeVarInt(buf, int64(cu.hp) - int64(pu.hp))
      writeVarInt(buf, int64(cu.maxHp) - int64(pu.maxHp))
    if (item.mask and UcmMana) != 0:
      writeU8(buf, cu.mana)
    if (item.mask and UcmAnimSlot) != 0:
      writeU8(buf, cu.animSlot)
    if (item.mask and UcmAnimPhase) != 0:
      writeU8(buf, cu.animPhase)
    if (item.mask and UcmCarryPack) != 0:
      writeU8(buf, cu.carryPack)
    if (item.mask and UcmFlags) != 0:
      writeU8(buf, cu.flags)

  writeVarUint(buf, uint64(added.len))
  var prevAddedId = 0'i32
  for ci2 in added:
    writeUnitFull(buf, cur.units[ci2], prevAddedId, posScale)

  # Buildings O(N) merge walk (sorted by id ascending).
  var
    bRemoved: seq[int]
    bUpdated: seq[tuple[idx: int, mask: uint8, curIdx: int]]
    bAdded: seq[int]
  pi = 0
  ci = 0
  while pi < prev.buildings.len and ci < cur.buildings.len:
    let
      pb = prev.buildings[pi]
      cb = cur.buildings[ci]
    if pb.id < cb.id:
      bRemoved.add pi
      inc pi
    elif cb.id < pb.id:
      bAdded.add ci
      inc ci
    else:
      var mask = 0'u8
      if cb.owner != pb.owner: mask = mask or BcmOwner
      if cb.hp != pb.hp or cb.maxHp != pb.maxHp: mask = mask or BcmHp
      if cb.state != pb.state: mask = mask or BcmState
      if cb.stage != pb.stage: mask = mask or BcmStage
      if cb.upgrade != pb.upgrade: mask = mask or BcmUpgrade
      if cb.progress != pb.progress: mask = mask or BcmProgress
      if mask != 0:
        bUpdated.add (pi, mask, ci)
      inc pi
      inc ci
  while pi < prev.buildings.len:
    bRemoved.add pi
    inc pi
  while ci < cur.buildings.len:
    bAdded.add ci
    inc ci

  writeVarUint(buf, uint64(bRemoved.len))
  lastIdx = 0
  for idx in bRemoved:
    writeVarUint(buf, uint64(idx - lastIdx))
    lastIdx = idx

  writeVarUint(buf, uint64(bUpdated.len))
  lastIdx = 0
  for item in bUpdated:
    writeVarUint(buf, uint64(item.idx - lastIdx))
    lastIdx = item.idx
    writeU8(buf, item.mask)
    let
      pb = prev.buildings[item.idx]
      cb = cur.buildings[item.curIdx]
    if (item.mask and BcmOwner) != 0: writeU8(buf, cb.owner)
    if (item.mask and BcmHp) != 0:
      writeVarInt(buf, int64(cb.hp) - int64(pb.hp))
      writeVarInt(buf, int64(cb.maxHp) - int64(pb.maxHp))
    if (item.mask and BcmState) != 0: writeU8(buf, cb.state)
    if (item.mask and BcmStage) != 0: writeU8(buf, cb.stage)
    if (item.mask and BcmUpgrade) != 0: writeU8(buf, cb.upgrade)
    if (item.mask and BcmProgress) != 0: writeU8(buf, cb.progress)

  writeVarUint(buf, uint64(bAdded.len))
  var prevAddedBId = 0'i32
  for ci2 in bAdded:
    writeBuildingFull(buf, cur.buildings[ci2], prevAddedBId)

  writeProjectilesAndEvents(buf, cur.projectiles, cur.events, posScale)
  stats.rawEntityBytes += buf.len - entityStart

  # Sparse byte-XOR sight delta per seat.
  let sightStart = buf.len
  for seat in 0 ..< cur.sightBits.len:
    let
      ps = prev.sightBits[seat]
      cs = cur.sightBits[seat]
      n = cs.len
    var changed = 0
    for b in 0 ..< n:
      if cs[b] != ps[b]:
        inc changed
    writeVarUint(buf, uint64(changed))
    if changed > 0:
      var lastB = 0
      for b in 0 ..< n:
        let diff = cs[b] xor ps[b]
        if diff != 0:
          writeVarUint(buf, uint64(b - lastB))
          writeU8(buf, diff)
          lastB = b
  stats.rawSightDeltaBytes += buf.len - sightStart

proc decodeDeltaFrame(
    r: var ByteReader,
    prev: RenderFrame,
    posScale: uint16
): RenderFrame =
  result.tick = prev.tick + 1
  result.over = prev.over
  result.winner = prev.winner
  result.choppedTreeCount = prev.choppedTreeCount

  let headerFlags = r.readU8()
  if (headerFlags and 1'u8) != 0:
    result.over = r.readU8() != 0
    result.winner = int32(r.readVarInt())
  if (headerFlags and 2'u8) != 0:
    result.choppedTreeCount = int32(int64(prev.choppedTreeCount) + r.readVarInt())
  if (headerFlags and 4'u8) != 0:
    result.tick = int32(int64(prev.tick) + r.readVarInt())

  result.players = prev.players
  let changedPlayers = r.readVarUint()
  if changedPlayers != 0:
    for s in 0 ..< result.players.len:
      if (changedPlayers and (1'u64 shl s)) != 0:
        var p = result.players[s]
        p.gold = int32(int64(p.gold) + r.readVarInt())
        p.wood = int32(int64(p.wood) + r.readVarInt())
        p.foodUsed = int32(int64(p.foodUsed) + r.readVarInt())
        p.foodCap = int32(int64(p.foodCap) + r.readVarInt())
        p.defeated = r.readU8() != 0
        p.team = int32(int64(p.team) + r.readVarInt())
        p.kills = int32(int64(p.kills) + r.readVarInt())
        p.losses = int32(int64(p.losses) + r.readVarInt())
        p.unitsTrained = int32(int64(p.unitsTrained) + r.readVarInt())
        p.buildingsBuilt = int32(int64(p.buildingsBuilt) + r.readVarInt())
        result.players[s] = p

  # Units reconstruction: copy survivors with predicted animPhase, apply updates, merge additions.
  let removedCount = int(r.readVarUint())
  var removedFlags = newSeq[bool](prev.units.len)
  var lastIdx = 0
  for _ in 0 ..< removedCount:
    let idx = lastIdx + int(r.readVarUint())
    if idx < 0 or idx >= prev.units.len:
      raise newException(RenderTrackError, "Unit remove index out of bounds")
    removedFlags[idx] = true
    lastIdx = idx

  var workingUnits = prev.units
  for i in 0 ..< workingUnits.len:
    if not removedFlags[i]:
      let u = workingUnits[i]
      workingUnits[i].animPhase = predictedAnimPhase(u.animSlot, u.animPhase, u.animSlot, u.flags)

  let updatedCount = int(r.readVarUint())
  lastIdx = 0
  for _ in 0 ..< updatedCount:
    let idx = lastIdx + int(r.readVarUint())
    if idx < 0 or idx >= workingUnits.len:
      raise newException(RenderTrackError, "Unit update index out of bounds")
    lastIdx = idx
    let mask = r.readU8()
    let prevU = prev.units[idx]
    var u = workingUnits[idx]
    if (mask and UcmPos) != 0:
      let
        nqx = uint16(clamp(int64(quantizePos(prevU.x, posScale)) + r.readVarInt(), 0, int64(uint16.high)))
        nqz = uint16(clamp(int64(quantizePos(prevU.z, posScale)) + r.readVarInt(), 0, int64(uint16.high)))
      u.x = dequantizePos(nqx, posScale)
      u.z = dequantizePos(nqz, posScale)
    if (mask and UcmFacing) != 0:
      u.facing = dequantizeFacing(r.readU8())
    if (mask and UcmHp) != 0:
      u.hp = uint16(clamp(int64(prevU.hp) + r.readVarInt(), 0, int64(uint16.high)))
      u.maxHp = uint16(clamp(int64(prevU.maxHp) + r.readVarInt(), 1, int64(uint16.high)))
    if (mask and UcmMana) != 0:
      u.mana = r.readU8()
    if (mask and UcmAnimSlot) != 0:
      u.animSlot = r.readU8()
    if (mask and UcmAnimPhase) != 0:
      u.animPhase = r.readU8()
    if (mask and UcmCarryPack) != 0:
      u.carryPack = r.readU8()
    if (mask and UcmFlags) != 0:
      u.flags = r.readU8()
    if (mask and UcmAnimPhase) == 0 and
        ((mask and UcmAnimSlot) != 0 or (mask and UcmFlags) != 0):
      u.animPhase = predictedAnimPhase(prevU.animSlot, prevU.animPhase, u.animSlot, u.flags)
    workingUnits[idx] = u

  let addedCount = int(r.readVarUint())
  var addedUnits = newSeq[RenderUnit](addedCount)
  var prevAddedId = 0'i32
  for i in 0 ..< addedCount:
    addedUnits[i] = r.readUnitFull(prevAddedId, posScale)

  let finalUnitCount = prev.units.len - removedCount + addedCount
  result.units = newSeqOfCap[RenderUnit](finalUnitCount)
  var wi = 0
  var ai = 0
  while wi < workingUnits.len and ai < addedUnits.len:
    if removedFlags[wi]:
      inc wi
    elif workingUnits[wi].id < addedUnits[ai].id:
      result.units.add workingUnits[wi]
      inc wi
    else:
      result.units.add addedUnits[ai]
      inc ai
  while wi < workingUnits.len:
    if not removedFlags[wi]:
      result.units.add workingUnits[wi]
    inc wi
  while ai < addedUnits.len:
    result.units.add addedUnits[ai]
    inc ai

  # Buildings reconstruction.
  let bRemovedCount = int(r.readVarUint())
  var bRemovedFlags = newSeq[bool](prev.buildings.len)
  lastIdx = 0
  for _ in 0 ..< bRemovedCount:
    let idx = lastIdx + int(r.readVarUint())
    if idx < 0 or idx >= prev.buildings.len:
      raise newException(RenderTrackError, "Building remove index out of bounds")
    bRemovedFlags[idx] = true
    lastIdx = idx

  var workingBuildings = prev.buildings
  let bUpdatedCount = int(r.readVarUint())
  lastIdx = 0
  for _ in 0 ..< bUpdatedCount:
    let idx = lastIdx + int(r.readVarUint())
    if idx < 0 or idx >= workingBuildings.len:
      raise newException(RenderTrackError, "Building update index out of bounds")
    lastIdx = idx
    let mask = r.readU8()
    let prevB = prev.buildings[idx]
    var b = workingBuildings[idx]
    if (mask and BcmOwner) != 0: b.owner = r.readU8()
    if (mask and BcmHp) != 0:
      b.hp = uint16(clamp(int64(prevB.hp) + r.readVarInt(), 0, int64(uint16.high)))
      b.maxHp = uint16(clamp(int64(prevB.maxHp) + r.readVarInt(), 1, int64(uint16.high)))
    if (mask and BcmState) != 0: b.state = r.readU8()
    if (mask and BcmStage) != 0: b.stage = r.readU8()
    if (mask and BcmUpgrade) != 0: b.upgrade = r.readU8()
    if (mask and BcmProgress) != 0: b.progress = r.readU8()
    workingBuildings[idx] = b

  let bAddedCount = int(r.readVarUint())
  var addedBuildings = newSeq[RenderBuilding](bAddedCount)
  var prevAddedBId = 0'i32
  for i in 0 ..< bAddedCount:
    addedBuildings[i] = r.readBuildingFull(prevAddedBId)

  let finalBCount = prev.buildings.len - bRemovedCount + bAddedCount
  result.buildings = newSeqOfCap[RenderBuilding](finalBCount)
  wi = 0
  ai = 0
  while wi < workingBuildings.len and ai < addedBuildings.len:
    if bRemovedFlags[wi]:
      inc wi
    elif workingBuildings[wi].id < addedBuildings[ai].id:
      result.buildings.add workingBuildings[wi]
      inc wi
    else:
      result.buildings.add addedBuildings[ai]
      inc ai
  while wi < workingBuildings.len:
    if not bRemovedFlags[wi]:
      result.buildings.add workingBuildings[wi]
    inc wi
  while ai < addedBuildings.len:
    result.buildings.add addedBuildings[ai]
    inc ai

  readProjectilesAndEvents(r, result.tick, posScale, result.projectiles, result.events)

  # Sight bits reconstruction via sparse XOR byte deltas.
  result.sightBits.setLen(prev.sightBits.len)
  for seat in 0 ..< prev.sightBits.len:
    let n = prev.sightBits[seat].len
    result.sightBits[seat] = newSeq[uint8](n)
    if n > 0:
      copyMem(result.sightBits[seat][0].addr, prev.sightBits[seat][0].unsafeAddr, n)
    let changed = int(r.readVarUint())
    var lastB = 0
    for _ in 0 ..< changed:
      let b = lastB + int(r.readVarUint())
      let diff = r.readU8()
      if b < 0 or b >= n:
        raise newException(RenderTrackError, "Sight delta index out of bounds")
      result.sightBits[seat][b] = result.sightBits[seat][b] xor diff
      lastB = b

# Recorder API

proc flushChunk(rec: RenderTrackRecorder) =
  if rec.chunkFrameCount == 0:
    return
  let
    uncompressedLen = rec.chunkBuf.len
    compressed =
      if uncompressedLen > 0:
        compress(rec.chunkBuf[0].unsafeAddr, uncompressedLen, DefaultCompression, dfZlib)
      else:
        ""
    byteOffset = uint32(rec.chunkPayload.len)
  rec.chunkOffsets.add ChunkIndexEntry(
    startTick: rec.chunkStartTick,
    tickCount: uint16(rec.chunkFrameCount),
    byteOffset: byteOffset,
    compressedBytes: uint32(compressed.len),
    uncompressedBytes: uint32(uncompressedLen)
  )
  if compressed.len > 0:
    let dst = rec.chunkPayload.len
    rec.chunkPayload.setLen(dst + compressed.len)
    copyMem(rec.chunkPayload[dst].addr, compressed[0].unsafeAddr, compressed.len)
  rec.stats.chunksUncompressedBytes += uncompressedLen
  rec.stats.chunksCompressedBytes += compressed.len
  rec.chunkBuf.setLen(0)
  rec.chunkFrameCount = 0

proc initRenderTrackRecorder*(
    world: World,
    tapeSha256: array[32, byte] = default(array[32, byte]),
    chunkTicks: uint16 = DefaultChunkTicks
): RenderTrackRecorder =
  ## Creates a recorder bound to `world`'s map, seats, and tape SHA-256.
  if world == nil or world.map.side <= 0:
    raise newException(RenderTrackError, "Cannot record render track without a valid map")
  let
    side = int(world.map.side)
    tiles = side * side
    wordCount = (tiles + 63) shr 6
    seats = world.players.len
  result = RenderTrackRecorder(
    tapeSha256: tapeSha256,
    mapSeed: cast[uint32](world.map.seed),
    mapSize: uint16(side),
    seatCount: uint8(seats),
    tickRateHz: uint8(TickRate),
    chunkTicks: max(1'u16, chunkTicks),
    posScale: choosePosScale(side),
    seenChops: newSeq[seq[ChoppedTreeEvent]](seats),
    firstExploredTick: newSeq[seq[uint16]](seats),
    prevExploredCount: newSeq[int32](seats),
    prevExploredWords: newSeq[seq[uint64]](seats),
    prevSightWords: newSeq[seq[uint64]](seats),
    lastMajorKillTick: -MajorKillCooldownTicks
  )
  for seat in 0 ..< seats:
    result.prevExploredCount[seat] = -1'i32
    result.firstExploredTick[seat] = newSeq[uint16](tiles)
    result.prevExploredWords[seat] = newSeq[uint64](wordCount)
    result.prevSightWords[seat] = newSeq[uint64](wordCount)
    for t in 0 ..< tiles:
      result.firstExploredTick[seat][t] = NeverExploredTick

proc writeRecordedUnitFull(buf: var seq[byte], u: RecordedUnit, prevId: var int32) {.inline.} =
  writeVarInt(buf, int64(u.id) - int64(prevId))
  prevId = u.id
  writeU8(buf, u.owner)
  writeU8(buf, u.kind)
  writeU16(buf, u.qx)
  writeU16(buf, u.qz)
  writeU8(buf, u.qf)
  writeVarUint(buf, u.hp)
  writeVarUint(buf, u.maxHp)
  writeU8(buf, u.mana)
  writeU8(buf, u.animSlot)
  writeU8(buf, u.animPhase)
  writeU8(buf, u.carryPack)
  writeU8(buf, u.flags)

proc fillSightWordsFallback(dest: var seq[uint64], world: World, seat, tiles: int) =
  let wordCount = (tiles + 63) shr 6
  dest.setLen(wordCount)
  if wordCount > 0:
    zeroMem(dest[0].addr, wordCount * sizeof(uint64))
  if seat < world.visibleStamp.len and seat < world.visionGeneration.len and
      world.visibleStamp[seat].len >= tiles:
    let gen = world.visionGeneration[seat]
    for tile in 0 ..< tiles:
      if world.visibleStamp[seat][tile] == gen:
        dest[tile shr 6] = dest[tile shr 6] or (1'u64 shl (tile and 63))

proc captureRecordedFrame(
    rec: RenderTrackRecorder,
    world: World,
    dest: var RecordedFrame,
    prevUnits: openArray[RecordedUnit]
) =
  let
    seatCount = world.players.len
    scale = rec.posScale

  dest.tick = world.tick
  dest.over = world.over
  dest.winner = world.winner
  dest.choppedTreeCount = int32(world.terrainEdits.len)

  dest.players.setLen(seatCount)
  for seat in 0 ..< seatCount:
    let p = world.players[seat]
    let kills =
      if world.stats != nil and seat < world.stats.values.len:
        int32(world.stats.values[seat][KillsMetric])
      else:
        0'i32
    dest.players[seat] = RenderPlayer(
      gold: p.gold,
      wood: p.wood,
      foodUsed: p.foodUsed,
      foodCap: p.foodCap,
      defeated: p.defeated,
      team: world.diplomacy.teamFor(int32(seat)),
      kills: kills,
      losses: p.unitsLost,
      unitsTrained: p.unitsTrained,
      buildingsBuilt: p.buildingsBuilt
    )

  dest.units.setLen(world.units.len)
  var prevIdx = 0
  for i, u in world.units:
    while prevIdx < prevUnits.len and prevUnits[prevIdx].id < u.id:
      inc prevIdx
    let
      qx = quantizePos(toFloat32(u.body.pos.x), scale)
      qz = quantizePos(toFloat32(u.body.pos.y), scale)
      qf =
        if prevIdx < prevUnits.len and prevUnits[prevIdx].id == u.id and
            prevUnits[prevIdx].rawFacing == u.body.facing:
          prevUnits[prevIdx].qf
        else:
          let dir = direction(u.body.facing)
          quantizeFacing(arctan2(toFloat32(dir.x), toFloat32(dir.y)))
    var flags = 0'u8
    if u.woodAxeVisible: flags = flags or RufWoodAxe
    if u.state in {UnitMoving, UnitChasing, UnitToMine, UnitToDropGold,
        UnitToTree, UnitToDropWood, UnitToBuild, UnitToRepair}:
      flags = flags or RufMoving
    if u.state == UnitAttacking: flags = flags or RufAttacking
    if u.healEffectTicks > 0: flags = flags or RufHealing
    if u.kind in {KnightUnit, CatapultUnit}: flags = flags or RufMounted
    if u.state == UnitDying: flags = flags or RufDying
    if u.state == UnitChopping: flags = flags or RufChopping
    if u.state.isInsideBuilding: flags = flags or RufInsideBuilding

    dest.units[i] = RecordedUnit(
      id: u.id,
      owner: uint8(clamp(u.owner, 0, 254)),
      kind: uint8(u.kind.ord),
      qx: qx,
      qz: qz,
      qf: qf,
      rawFacing: u.body.facing,
      hp: uint16(clamp(u.hp, 0, int32(uint16.high))),
      maxHp: uint16(clamp(unitOf(u.owner, u.kind).hp, 1, int32(uint16.high))),
      mana: uint8(clamp(u.mana, 0, 255)),
      animSlot: uint8(u.animation.ord),
      animPhase: unitAnimPhaseByte(u),
      carryPack: uint8(carriedPack(u.kind, u.hp, u.carryGold, u.carryWood).ord),
      flags: flags
    )

  dest.buildings.setLen(world.buildings.len)
  for i in 0 ..< world.buildings.len:
    let b = addr world.buildings[i]
    dest.buildings[i] = RenderBuilding(
      id: b.id,
      owner: if b.owner < 0: RenderNeutralOwner else: uint8(clamp(b.owner, 0, 254)),
      kind: uint8(b.kind.ord),
      ox: uint16(max(0'i32, int32(b.origin.x))),
      oy: uint16(max(0'i32, int32(b.origin.y))),
      hp: uint16(clamp(b.hp, 0, int32(uint16.high))),
      maxHp: uint16(clamp(b.maxHp, 1, int32(uint16.high))),
      state: uint8(b.state.ord),
      stage: buildingStageByte(b[]),
      upgrade: uint8(b.towerUpgrade.ord),
      progress: buildingProgressByte(b[])
    )

  dest.projectiles.setLen(0)
  for shot in world.projectiles:
    if shot.impactTick <= shot.launchTick:
      continue
    let
      ox = toFloat32(shot.origin.x)
      oz = toFloat32(shot.origin.y)
      dx = toFloat32(shot.destination.x)
      dz = toFloat32(shot.destination.y)
      dur = float32(shot.impactTick - shot.launchTick)
      elapsed = clamp(float32(world.tick - shot.launchTick), 0.0'f32, dur)
      phase = elapsed / dur
      (py, pvy) = projectileHeightAndVelY(shot.kind, phase, dur)
    dest.projectiles.add RenderProjectile(
      id: shot.sourceId xor (shot.startTick shl 12),
      owner: if shot.owner < 0: RenderNeutralOwner else: uint8(clamp(shot.owner, 0, 254)),
      kind: uint8(shot.kind.ord),
      x: ox + (dx - ox) * phase,
      y: py,
      z: oz + (dz - oz) * phase,
      vx: (dx - ox) / dur,
      vy: pvy,
      vz: (dz - oz) / dur,
      ageTicks: uint16(clamp(world.tick - shot.launchTick, 0, int32(uint16.high)))
    )

proc encodeRecordedAnchorFrame(
    rec: RenderTrackRecorder,
    world: World,
    frame: RecordedFrame
) =
  let
    entityStart = rec.chunkBuf.len
    side = int(rec.mapSize)
    tiles = side * side
    wordCount = (tiles + 63) shr 6
    sightBytes = sightByteCount(side)
    seats = int(rec.seatCount)

  writeI32(rec.chunkBuf, frame.tick)
  writeU8(rec.chunkBuf, if frame.over: 1'u8 else: 0'u8)
  writeVarInt(rec.chunkBuf, frame.winner)
  writeVarUint(rec.chunkBuf, uint64(max(0'i32, frame.choppedTreeCount)))

  for p in frame.players:
    writePlayer(rec.chunkBuf, p)

  writeVarUint(rec.chunkBuf, uint64(frame.units.len))
  var prevUnitId = 0'i32
  for u in frame.units:
    writeRecordedUnitFull(rec.chunkBuf, u, prevUnitId)

  writeVarUint(rec.chunkBuf, uint64(frame.buildings.len))
  var prevBuildingId = 0'i32
  for b in frame.buildings:
    writeBuildingFull(rec.chunkBuf, b, prevBuildingId)

  writeProjectilesAndEvents(rec.chunkBuf, frame.projectiles, frame.events, rec.posScale)
  rec.stats.rawEntityBytes += rec.chunkBuf.len - entityStart

  let sightStart = rec.chunkBuf.len
  for seat in 0 ..< seats:
    if seat < world.sightWords.len and world.sightWords[seat].len >= wordCount:
      if wordCount > 0:
        copyMem(rec.prevSightWords[seat][0].addr,
          world.sightWords[seat][0].unsafeAddr, wordCount * sizeof(uint64))
    else:
      fillSightWordsFallback(rec.prevSightWords[seat], world, seat, tiles)
    if sightBytes > 0:
      let dstStart = rec.chunkBuf.len
      rec.chunkBuf.setLen(dstStart + sightBytes)
      when cpuEndian == littleEndian:
        copyMem(rec.chunkBuf[dstStart].addr,
          rec.prevSightWords[seat][0].unsafeAddr, sightBytes)
      else:
        for b in 0 ..< sightBytes:
          rec.chunkBuf[dstStart + b] = byte(
            (rec.prevSightWords[seat][b shr 3] shr ((b and 7) * 8)) and 0xFF'u64
          )
  rec.stats.rawSightAnchorBytes += rec.chunkBuf.len - sightStart

proc encodeRecordedDeltaFrame(
    rec: RenderTrackRecorder,
    world: World,
    prev, cur: RecordedFrame
) =
  let
    entityStart = rec.chunkBuf.len
    side = int(rec.mapSize)
    tiles = side * side
    wordCount = (tiles + 63) shr 6
    sightBytes = sightByteCount(side)
    seats = int(rec.seatCount)

  var headerFlags = 0'u8
  if cur.over != prev.over or cur.winner != prev.winner:
    headerFlags = headerFlags or 1'u8
  if cur.choppedTreeCount != prev.choppedTreeCount:
    headerFlags = headerFlags or 2'u8
  if cur.tick != prev.tick + 1:
    headerFlags = headerFlags or 4'u8
  writeU8(rec.chunkBuf, headerFlags)
  if (headerFlags and 1'u8) != 0:
    writeU8(rec.chunkBuf, if cur.over: 1'u8 else: 0'u8)
    writeVarInt(rec.chunkBuf, cur.winner)
  if (headerFlags and 2'u8) != 0:
    writeVarInt(rec.chunkBuf, int64(cur.choppedTreeCount) - int64(prev.choppedTreeCount))
  if (headerFlags and 4'u8) != 0:
    writeVarInt(rec.chunkBuf, int64(cur.tick) - int64(prev.tick))

  var changedPlayers = 0'u64
  for s in 0 ..< cur.players.len:
    if cur.players[s] != prev.players[s]:
      changedPlayers = changedPlayers or (1'u64 shl s)
  writeVarUint(rec.chunkBuf, changedPlayers)
  for s in 0 ..< cur.players.len:
    if (changedPlayers and (1'u64 shl s)) != 0:
      let
        a = prev.players[s]
        b = cur.players[s]
      writeVarInt(rec.chunkBuf, int64(b.gold) - int64(a.gold))
      writeVarInt(rec.chunkBuf, int64(b.wood) - int64(a.wood))
      writeVarInt(rec.chunkBuf, int64(b.foodUsed) - int64(a.foodUsed))
      writeVarInt(rec.chunkBuf, int64(b.foodCap) - int64(a.foodCap))
      writeU8(rec.chunkBuf, if b.defeated: 1'u8 else: 0'u8)
      writeVarInt(rec.chunkBuf, int64(b.team) - int64(a.team))
      writeVarInt(rec.chunkBuf, int64(b.kills) - int64(a.kills))
      writeVarInt(rec.chunkBuf, int64(b.losses) - int64(a.losses))
      writeVarInt(rec.chunkBuf, int64(b.unitsTrained) - int64(a.unitsTrained))
      writeVarInt(rec.chunkBuf, int64(b.buildingsBuilt) - int64(a.buildingsBuilt))

  rec.uRemoved.setLen(0)
  rec.uUpdated.setLen(0)
  rec.uAdded.setLen(0)
  var
    pi = 0
    ci = 0
  while pi < prev.units.len and ci < cur.units.len:
    let
      pu = prev.units[pi]
      cu = cur.units[ci]
    if pu.id < cu.id:
      rec.uRemoved.add pi
      inc pi
    elif cu.id < pu.id:
      rec.uAdded.add ci
      inc ci
    else:
      var mask = 0'u8
      if cu.qx != pu.qx or cu.qz != pu.qz: mask = mask or UcmPos
      if cu.qf != pu.qf: mask = mask or UcmFacing
      if cu.hp != pu.hp or cu.maxHp != pu.maxHp: mask = mask or UcmHp
      if cu.mana != pu.mana: mask = mask or UcmMana
      if cu.animSlot != pu.animSlot: mask = mask or UcmAnimSlot
      let predPhase = predictedAnimPhase(pu.animSlot, pu.animPhase, cu.animSlot, cu.flags)
      if cu.animPhase != predPhase: mask = mask or UcmAnimPhase
      if cu.carryPack != pu.carryPack: mask = mask or UcmCarryPack
      if cu.flags != pu.flags: mask = mask or UcmFlags
      if mask != 0:
        rec.uUpdated.add (pi, mask, ci)
      inc pi
      inc ci
  while pi < prev.units.len:
    rec.uRemoved.add pi
    inc pi
  while ci < cur.units.len:
    rec.uAdded.add ci
    inc ci

  writeVarUint(rec.chunkBuf, uint64(rec.uRemoved.len))
  var lastIdx = 0
  for idx in rec.uRemoved:
    writeVarUint(rec.chunkBuf, uint64(idx - lastIdx))
    lastIdx = idx

  writeVarUint(rec.chunkBuf, uint64(rec.uUpdated.len))
  lastIdx = 0
  for item in rec.uUpdated:
    writeVarUint(rec.chunkBuf, uint64(item.idx - lastIdx))
    lastIdx = item.idx
    writeU8(rec.chunkBuf, item.mask)
    let
      pu = prev.units[item.idx]
      cu = cur.units[item.curIdx]
    if (item.mask and UcmPos) != 0:
      writeVarInt(rec.chunkBuf, int64(cu.qx) - int64(pu.qx))
      writeVarInt(rec.chunkBuf, int64(cu.qz) - int64(pu.qz))
    if (item.mask and UcmFacing) != 0:
      writeU8(rec.chunkBuf, cu.qf)
    if (item.mask and UcmHp) != 0:
      writeVarInt(rec.chunkBuf, int64(cu.hp) - int64(pu.hp))
      writeVarInt(rec.chunkBuf, int64(cu.maxHp) - int64(pu.maxHp))
    if (item.mask and UcmMana) != 0:
      writeU8(rec.chunkBuf, cu.mana)
    if (item.mask and UcmAnimSlot) != 0:
      writeU8(rec.chunkBuf, cu.animSlot)
    if (item.mask and UcmAnimPhase) != 0:
      writeU8(rec.chunkBuf, cu.animPhase)
    if (item.mask and UcmCarryPack) != 0:
      writeU8(rec.chunkBuf, cu.carryPack)
    if (item.mask and UcmFlags) != 0:
      writeU8(rec.chunkBuf, cu.flags)

  writeVarUint(rec.chunkBuf, uint64(rec.uAdded.len))
  var prevAddedId = 0'i32
  for ci2 in rec.uAdded:
    writeRecordedUnitFull(rec.chunkBuf, cur.units[ci2], prevAddedId)

  rec.bRemoved.setLen(0)
  rec.bUpdated.setLen(0)
  rec.bAdded.setLen(0)
  pi = 0
  ci = 0
  while pi < prev.buildings.len and ci < cur.buildings.len:
    let
      pb = prev.buildings[pi]
      cb = cur.buildings[ci]
    if pb.id < cb.id:
      rec.bRemoved.add pi
      inc pi
    elif cb.id < pb.id:
      rec.bAdded.add ci
      inc ci
    else:
      var mask = 0'u8
      if cb.owner != pb.owner: mask = mask or BcmOwner
      if cb.hp != pb.hp or cb.maxHp != pb.maxHp: mask = mask or BcmHp
      if cb.state != pb.state: mask = mask or BcmState
      if cb.stage != pb.stage: mask = mask or BcmStage
      if cb.upgrade != pb.upgrade: mask = mask or BcmUpgrade
      if cb.progress != pb.progress: mask = mask or BcmProgress
      if mask != 0:
        rec.bUpdated.add (pi, mask, ci)
      inc pi
      inc ci
  while pi < prev.buildings.len:
    rec.bRemoved.add pi
    inc pi
  while ci < cur.buildings.len:
    rec.bAdded.add ci
    inc ci

  writeVarUint(rec.chunkBuf, uint64(rec.bRemoved.len))
  lastIdx = 0
  for idx in rec.bRemoved:
    writeVarUint(rec.chunkBuf, uint64(idx - lastIdx))
    lastIdx = idx

  writeVarUint(rec.chunkBuf, uint64(rec.bUpdated.len))
  lastIdx = 0
  for item in rec.bUpdated:
    writeVarUint(rec.chunkBuf, uint64(item.idx - lastIdx))
    lastIdx = item.idx
    writeU8(rec.chunkBuf, item.mask)
    let
      pb = prev.buildings[item.idx]
      cb = cur.buildings[item.curIdx]
    if (item.mask and BcmOwner) != 0: writeU8(rec.chunkBuf, cb.owner)
    if (item.mask and BcmHp) != 0:
      writeVarInt(rec.chunkBuf, int64(cb.hp) - int64(pb.hp))
      writeVarInt(rec.chunkBuf, int64(cb.maxHp) - int64(pb.maxHp))
    if (item.mask and BcmState) != 0: writeU8(rec.chunkBuf, cb.state)
    if (item.mask and BcmStage) != 0: writeU8(rec.chunkBuf, cb.stage)
    if (item.mask and BcmUpgrade) != 0: writeU8(rec.chunkBuf, cb.upgrade)
    if (item.mask and BcmProgress) != 0: writeU8(rec.chunkBuf, cb.progress)

  writeVarUint(rec.chunkBuf, uint64(rec.bAdded.len))
  var prevAddedBId = 0'i32
  for ci2 in rec.bAdded:
    writeBuildingFull(rec.chunkBuf, cur.buildings[ci2], prevAddedBId)

  writeProjectilesAndEvents(rec.chunkBuf, cur.projectiles, cur.events, rec.posScale)
  rec.stats.rawEntityBytes += rec.chunkBuf.len - entityStart

  let sightStart = rec.chunkBuf.len
  var fallbackWords: seq[uint64]
  for seat in 0 ..< seats:
    rec.dirtySightBuf.setLen(0)
    let usePacked = seat < world.sightWords.len and world.sightWords[seat].len >= wordCount
    if not usePacked:
      fillSightWordsFallback(fallbackWords, world, seat, tiles)
    for w in 0 ..< wordCount:
      let
        curW = if usePacked: world.sightWords[seat][w] else: fallbackWords[w]
        prevW = rec.prevSightWords[seat][w]
        diff64 = curW xor prevW
      if diff64 != 0'u64:
        rec.prevSightWords[seat][w] = curW
        let
          baseByte = w shl 3
          endByte = min(baseByte + 8, sightBytes)
        var d = diff64
        for b in baseByte ..< endByte:
          let diffByte = uint8(d and 0xFF'u64)
          if diffByte != 0'u8:
            rec.dirtySightBuf.add (int32(b), diffByte)
          d = d shr 8
    writeVarUint(rec.chunkBuf, uint64(rec.dirtySightBuf.len))
    var lastB = 0'i32
    for item in rec.dirtySightBuf:
      writeVarUint(rec.chunkBuf, uint64(item.byteIdx - lastB))
      writeU8(rec.chunkBuf, item.diff)
      lastB = item.byteIdx
  rec.stats.rawSightDeltaBytes += rec.chunkBuf.len - sightStart

proc recordTick*(rec: RenderTrackRecorder, world: World) =
  ## Captures the current simulation tick into the active chunk and metadata.
  let
    side = int(rec.mapSize)
    tiles = side * side
    wordCount = (tiles + 63) shr 6
    seats = int(rec.seatCount)
    tickU16 = uint16(clamp(world.tick, 0, int32(NeverExploredTick - 1)))

  # 1. Update monotonic firstExploredTick table only for seats whose exploredCount grew.
  for seat in 0 ..< seats:
    let curExplored =
      if seat < world.exploredCount.len: world.exploredCount[seat]
      else: -1'i32
    if curExplored == rec.prevExploredCount[seat] and curExplored >= 0:
      continue
    rec.prevExploredCount[seat] = curExplored
    if seat < world.exploredWords.len and world.exploredWords[seat].len >= wordCount:
      for w in 0 ..< wordCount:
        let curW = world.exploredWords[seat][w]
        var diff = curW and (not rec.prevExploredWords[seat][w])
        if diff != 0'u64:
          rec.prevExploredWords[seat][w] = curW
          let baseTile = w shl 6
          while diff != 0'u64:
            let
              bit = countTrailingZeroBits(diff)
              t = baseTile + bit
            if t < tiles and rec.firstExploredTick[seat][t] == NeverExploredTick:
              rec.firstExploredTick[seat][t] = tickU16
            diff = diff and (diff - 1'u64)
    elif seat < world.explored.len and world.explored[seat].len >= tiles:
      for t in 0 ..< tiles:
        if world.explored[seat][t] != 0 and
            rec.firstExploredTick[seat][t] == NeverExploredTick:
          rec.firstExploredTick[seat][t] = tickU16

  # 2. A seat may discover several older cuts together, in a different order
  # from the real removals. Keep the tick each one was actually observed.
  for seat in -1 ..< seats:
    let
      edits {.cursor.} = world.knownTreeEdits(seat.int32)
      events = if seat < 0: addr rec.choppedTrees else: addr rec.seenChops[seat]
    while events[].len < edits.len:
      let edit = edits[events[].len]
      events[].add ChoppedTreeEvent(tick: edit.tick, tileIdx: uint32(edit.index))

  # 3. Record appearance catalog + detect tick events and timeline markers.
  rec.curFrame.events.setLen(0)
  var activity = uint32(world.damageEvents.len)

  for shot in world.projectileImpacts:
    let
      evKind = if shot.kind == SiegeStone: RevCatapultSplash else: RevArrowHit
      ownerByte = if shot.owner < 0: RenderNeutralOwner else: uint8(clamp(shot.owner, 0, 254))
    rec.curFrame.events.add RenderEvent(
      tick: world.tick,
      kind: evKind,
      x: toFloat32(shot.destination.x),
      z: toFloat32(shot.destination.y),
      owner: ownerByte,
      seed: cast[uint32](shot.sourceId) xor (cast[uint32](shot.impactTick) * 2654435761'u32)
    )
    activity += (if evKind == RevCatapultSplash: 4'u32 else: 1'u32)

  rec.curDyingUnitIds.setLen(0)
  var prevDyingCursor = 0
  for i in 0 ..< world.units.len:
    let u {.cursor.} = world.units[i]
    if u.owner >= 0 and u.owner < rec.appearanceSeen.len:
      if not rec.appearanceSeen[u.owner][u.kind]:
        rec.appearanceSeen[u.owner][u.kind] = true
        rec.appearanceCatalog.add (uint8(u.owner), uint8(u.kind.ord))
    if u.state == UnitDying:
      rec.curDyingUnitIds.add u.id
      while prevDyingCursor < rec.prevDyingUnitIds.len and
          rec.prevDyingUnitIds[prevDyingCursor] < u.id:
        inc prevDyingCursor
      let alreadyDying =
        prevDyingCursor < rec.prevDyingUnitIds.len and
        rec.prevDyingUnitIds[prevDyingCursor] == u.id
      if not alreadyDying:
        let
          ux = toFloat32(u.body.pos.x)
          uz = toFloat32(u.body.pos.y)
          ownerByte = uint8(clamp(u.owner, 0, 254))
        rec.curFrame.events.add RenderEvent(
          tick: world.tick,
          kind: RevDeath,
          x: ux,
          z: uz,
          owner: ownerByte,
          seed: cast[uint32](u.id) xor cast[uint32](world.tick)
        )
        rec.recentDeaths.add (world.tick, ux, uz, ownerByte)
        activity += 5'u32
  swap(rec.prevDyingUnitIds, rec.curDyingUnitIds)

  # Prune rolling death window and emit major-battle markers.
  var keptDeaths = 0
  for i in 0 ..< rec.recentDeaths.len:
    if world.tick - rec.recentDeaths[i].tick <= MajorKillWindowTicks:
      if keptDeaths != i:
        rec.recentDeaths[keptDeaths] = rec.recentDeaths[i]
      inc keptDeaths
  rec.recentDeaths.setLen(keptDeaths)
  if rec.recentDeaths.len >= MajorKillThreshold and
      world.tick - rec.lastMajorKillTick >= MajorKillCooldownTicks:
    var sumX, sumZ = 0.0'f32
    for d in rec.recentDeaths:
      sumX += d.x
      sumZ += d.z
    let inv = 1.0'f32 / float32(rec.recentDeaths.len)
    rec.markers.add RenderMarker(
      tick: world.tick,
      kind: RmkMajorKill,
      owner: rec.recentDeaths[^1].owner,
      x: sumX * inv,
      z: sumZ * inv,
      detail: uint8(min(rec.recentDeaths.len, 255))
    )
    rec.lastMajorKillTick = world.tick

  rec.curDyingBuildingIds.setLen(0)
  prevDyingCursor = 0
  for i in 0 ..< world.buildings.len:
    let b = addr world.buildings[i]
    if b.state == BuildingDying:
      rec.curDyingBuildingIds.add b.id
      while prevDyingCursor < rec.prevDyingBuildingIds.len and
          rec.prevDyingBuildingIds[prevDyingCursor] < b.id:
        inc prevDyingCursor
      let alreadyDying =
        prevDyingCursor < rec.prevDyingBuildingIds.len and
        rec.prevDyingBuildingIds[prevDyingCursor] == b.id
      if not alreadyDying:
        let
          bx = float32(b.origin.x) + float32(b.footprint.width) * 0.5'f32
          bz = float32(b.origin.y) + float32(b.footprint.depth) * 0.5'f32
          ownerByte = if b.owner < 0: RenderNeutralOwner else: uint8(clamp(b.owner, 0, 254))
        rec.curFrame.events.add RenderEvent(
          tick: world.tick,
          kind: RevBuildingDestroy,
          x: bx,
          z: bz,
          owner: ownerByte,
          seed: cast[uint32](b.id) xor cast[uint32](world.tick)
        )
        if b.kind != GoldMineBuilding:
          rec.markers.add RenderMarker(
            tick: world.tick,
            kind: RmkBuildingDestroyed,
            owner: ownerByte,
            x: bx,
            z: bz,
            detail: uint8(b.kind.ord)
          )
        activity += 12'u32
  swap(rec.prevDyingBuildingIds, rec.curDyingBuildingIds)

  if world.spellEffects.len > rec.prevSpellCount:
    for i in rec.prevSpellCount ..< world.spellEffects.len:
      let eff = world.spellEffects[i]
      rec.curFrame.events.add RenderEvent(
        tick: world.tick,
        kind: RevSpellCast,
        x: float32(eff.origin.x) + 0.5'f32,
        z: float32(eff.origin.y) + 0.5'f32,
        owner: uint8(clamp(eff.owner, 0, 254)),
        seed: cast[uint32](eff.kind.ord) xor (cast[uint32](world.tick) * 2654435761'u32)
      )
      activity += 3'u32
  rec.prevSpellCount = world.spellEffects.len

  if world.over and not rec.recordedVictory:
    rec.recordedVictory = true
    let winOwner =
      if world.winner >= 0 and world.winner < int32(rec.seatCount): uint8(world.winner)
      else: RenderNeutralOwner
    rec.markers.add RenderMarker(
      tick: world.tick,
      kind: RmkVictory,
      owner: winOwner,
      x: float32(side) * 0.5'f32,
      z: float32(side) * 0.5'f32,
      detail: winOwner
    )

  rec.tickActivity.add activity

  # 4. Capture frame into reusable buffer and append to active chunk.
  rec.captureRecordedFrame(world, rec.curFrame, rec.prevFrame.units)
  if rec.chunkFrameCount == 0:
    rec.chunkStartTick = rec.curFrame.tick
    rec.encodeRecordedAnchorFrame(world, rec.curFrame)
  else:
    rec.encodeRecordedDeltaFrame(world, rec.prevFrame, rec.curFrame)
  swap(rec.prevFrame, rec.curFrame)
  inc rec.chunkFrameCount
  inc rec.totalTicks

  if rec.chunkFrameCount >= int(rec.chunkTicks):
    rec.flushChunk()

proc buildActivityBins(tickActivity: openArray[uint32]): seq[uint16] =
  if tickActivity.len == 0:
    return @[]
  let binCount = min(MaxActivityBins, tickActivity.len)
  result.setLen(binCount)
  for i, val in tickActivity:
    let
      bin = (i * binCount) div tickActivity.len
      summed = uint64(result[bin]) + uint64(val)
    result[bin] = uint16(min(summed, uint64(uint16.high)))

proc writeTreeEvents(buf: var seq[byte], events: openArray[ChoppedTreeEvent]) =
  writeVarUint(buf, uint64(events.len))
  var prevTick = 0'i32
  for event in events:
    writeVarInt(buf, int64(event.tick) - int64(prevTick))
    prevTick = event.tick
    writeVarUint(buf, uint64(event.tileIdx))

proc readTreeEvents(r: var ByteReader): seq[ChoppedTreeEvent] =
  let count = r.readVarUint()
  if count > uint64((r.len - r.pos) div 2):
    raise newException(RenderTrackError, "Invalid tree edit count")
  result.setLen(int(count))
  var prevTick = 0'i32
  for event in result.mitems:
    prevTick = int32(int64(prevTick) + r.readVarInt())
    event = ChoppedTreeEvent(tick: prevTick, tileIdx: uint32(r.readVarUint()))

proc finishRenderTrack*(rec: RenderTrackRecorder): seq[byte] =
  ## Finalizes any open chunk and serializes the complete `LVDTRACK` binary stream.
  rec.flushChunk()

  # Serialize compressed metadata block.
  var metaRaw: seq[byte]
  let metaOtherStart = metaRaw.len

  # Appearance catalog (sorted for deterministic output).
  var catalog = rec.appearanceCatalog
  catalog.sort()
  writeVarUint(metaRaw, uint64(catalog.len))
  for entry in catalog:
    writeU8(metaRaw, entry.owner)
    writeU8(metaRaw, entry.kind)

  # Chopped trees.
  writeTreeEvents(metaRaw, rec.choppedTrees)

  # Activity bins.
  let bins = buildActivityBins(rec.tickActivity)
  writeVarUint(metaRaw, uint64(bins.len))
  for b in bins:
    writeU16(metaRaw, b)

  # Timeline markers.
  writeVarUint(metaRaw, uint64(rec.markers.len))
  for m in rec.markers:
    writeVarUint(metaRaw, uint64(max(0'i32, m.tick)))
    writeU8(metaRaw, uint8(m.kind.ord))
    writeU8(metaRaw, m.owner)
    writeU16(metaRaw, quantizePos(m.x, rec.posScale))
    writeU16(metaRaw, quantizePos(m.z, rec.posScale))
    writeU8(metaRaw, m.detail)
  rec.stats.rawMetaOtherBytes = metaRaw.len - metaOtherStart

  # Exact monotonic firstExploredTick[seat][tile] (little-endian uint16).
  let exploredStart = metaRaw.len
  for seat in 0 ..< int(rec.seatCount):
    for t in rec.firstExploredTick[seat]:
      writeU16(metaRaw, t)
  rec.stats.rawMetaExploredBytes = metaRaw.len - exploredStart

  # Optional metadata tail. Existing v1 readers stop after firstExploredTick.
  if rec.choppedTrees.len > 0:
    let seenStart = metaRaw.len
    for events in rec.seenChops:
      writeTreeEvents(metaRaw, events)
    rec.stats.rawMetaOtherBytes += metaRaw.len - seenStart

  let metaCompressed =
    if metaRaw.len > 0:
      compress(metaRaw[0].unsafeAddr, metaRaw.len, DefaultCompression, dfZlib)
    else:
      ""
  rec.stats.metaUncompressedBytes = metaRaw.len
  rec.stats.metaCompressedBytes = metaCompressed.len

  # Assemble final container: fixed header + compressed metadata + chunk index + chunk payloads.
  let
    fixedHeaderSize = 8 + 2 + 2 + 32 + 4 + 2 + 1 + 1 + 4 + 2 + 2 + 4 + 4
    indexSize = rec.chunkOffsets.len * 18
  rec.stats.headerFixedBytes = fixedHeaderSize
  rec.stats.chunkIndexBytes = indexSize
  result = newSeqOfCap[byte](fixedHeaderSize + metaCompressed.len + indexSize + rec.chunkPayload.len)

  for ch in RenderTrackMagic:
    result.add byte(ch)
  writeU16(result, RenderTrackSchemaVersion)
  writeU16(result, ReplayGameVersion)
  for b in rec.tapeSha256:
    result.add b
  writeU32(result, rec.mapSeed)
  writeU16(result, rec.mapSize)
  writeU8(result, rec.seatCount)
  writeU8(result, rec.tickRateHz)
  writeI32(result, rec.totalTicks)
  writeU16(result, rec.chunkTicks)
  writeU16(result, rec.posScale)
  writeU32(result, uint32(metaCompressed.len))
  writeU32(result, uint32(rec.chunkOffsets.len))

  if metaCompressed.len > 0:
    let dst = result.len
    result.setLen(dst + metaCompressed.len)
    copyMem(result[dst].addr, metaCompressed[0].unsafeAddr, metaCompressed.len)

  for entry in rec.chunkOffsets:
    writeI32(result, entry.startTick)
    writeU16(result, entry.tickCount)
    writeU32(result, entry.byteOffset)
    writeU32(result, entry.compressedBytes)
    writeU32(result, entry.uncompressedBytes)

  if rec.chunkPayload.len > 0:
    let dst = result.len
    result.setLen(dst + rec.chunkPayload.len)
    copyMem(result[dst].addr, rec.chunkPayload[0].unsafeAddr, rec.chunkPayload.len)

  rec.stats.totalCompressedBytes = result.len

# Reader / Decoder API

proc openRenderTrack*(bytes: openArray[byte]): RenderTrack =
  ## Parses the `LVDTRACK` header, metadata, and chunk index without decoding chunks.
  var r = initReader(bytes)
  r.ensureBytes(8)
  for i in 0 ..< RenderTrackMagic.len:
    if char(r.readU8()) != RenderTrackMagic[i]:
      raise newException(RenderTrackError, "Invalid render track magic header")

  let
    schemaVersion = r.readU16()
    gameVersion = r.readU16()
  if schemaVersion != RenderTrackSchemaVersion:
    raise newException(RenderTrackError,
      "Unsupported render track schema version: " & $schemaVersion)
  if gameVersion != ReplayGameVersion:
    raise newException(RenderTrackError,
      "Render track game version mismatch: got " & $gameVersion &
      ", expected " & $ReplayGameVersion)

  result = RenderTrack(
    schemaVersion: schemaVersion,
    gameVersion: gameVersion
  )
  r.ensureBytes(32)
  for i in 0 ..< 32:
    result.tapeSha256[i] = r.readU8()
  result.mapSeed = r.readU32()
  result.mapSize = r.readU16()
  result.seatCount = r.readU8()
  result.tickRateHz = r.readU8()
  result.totalTicks = r.readI32()
  result.chunkTicks = r.readU16()
  result.posScale = r.readU16()
  if result.mapSize == 0 or result.chunkTicks == 0 or result.posScale == 0:
    raise newException(RenderTrackError, "Invalid render track geometry parameters")

  let
    metaCompressedBytes = int(r.readU32())
    chunkCount = int(r.readU32())
  result.metaCompressedBytes = metaCompressedBytes
  r.ensureBytes(metaCompressedBytes)
  let metaRawStr =
    if metaCompressedBytes > 0:
      try:
        uncompress(r.data[r.pos].unsafeAddr, metaCompressedBytes, dfZlib)
      except ZippyError as err:
        raise newException(RenderTrackError, "Failed to decompress metadata: " & err.msg)
    else:
      ""
  r.pos += metaCompressedBytes
  result.metaUncompressedBytes = metaRawStr.len

  # Parse metadata block.
  var mr = initReader(metaRawStr)
  let catCount = int(mr.readVarUint())
  result.appearanceCatalog.setLen(catCount)
  for i in 0 ..< catCount:
    result.appearanceCatalog[i] = (mr.readU8(), mr.readU8())

  result.choppedTrees = mr.readTreeEvents()

  let binCount = int(mr.readVarUint())
  result.activityBins.setLen(binCount)
  for i in 0 ..< binCount:
    result.activityBins[i] = mr.readU16()

  let markerCount = int(mr.readVarUint())
  result.markers.setLen(markerCount)
  for i in 0 ..< markerCount:
    let
      tick = int32(mr.readVarUint())
      kindOrd = mr.readU8()
    if int(kindOrd) > RenderMarkerKind.high.ord:
      raise newException(RenderTrackError, "Invalid RenderMarkerKind ordinal")
    result.markers[i] = RenderMarker(
      tick: tick,
      kind: RenderMarkerKind(kindOrd),
      owner: mr.readU8(),
      x: dequantizePos(mr.readU16(), result.posScale),
      z: dequantizePos(mr.readU16(), result.posScale),
      detail: mr.readU8()
    )

  let tiles = int(result.mapSize) * int(result.mapSize)
  result.firstExploredTick.setLen(int(result.seatCount))
  for seat in 0 ..< int(result.seatCount):
    result.firstExploredTick[seat] = newSeq[uint16](tiles)
    for t in 0 ..< tiles:
      result.firstExploredTick[seat][t] = mr.readU16()
  if mr.pos < mr.len:
    result.seenChops.setLen(int(result.seatCount))
    for events in result.seenChops.mitems:
      events = mr.readTreeEvents()

  # Parse chunk index table.
  result.chunkOffsets.setLen(chunkCount)
  for i in 0 ..< chunkCount:
    result.chunkOffsets[i] = ChunkIndexEntry(
      startTick: r.readI32(),
      tickCount: r.readU16(),
      byteOffset: r.readU32(),
      compressedBytes: r.readU32(),
      uncompressedBytes: r.readU32()
    )

  # Retain chunk payload bytes for on-demand chunk decoding.
  let payloadLen = r.len - r.pos
  if payloadLen > 0:
    result.payload = newSeq[byte](payloadLen)
    copyMem(result.payload[0].addr, r.data[r.pos].unsafeAddr, payloadLen)
  for entry in result.chunkOffsets:
    if int64(entry.byteOffset) + int64(entry.compressedBytes) > int64(result.payload.len):
      raise newException(RenderTrackError, "Chunk offset exceeds payload bounds")

proc clearChunkCache*(track: RenderTrack) =
  ## Drops cached decoded chunks (useful for memory pressure or cold-decode benchmarks).
  if track != nil:
    track.chunkCache.setLen(0)

proc decodeChunkFrames(track: RenderTrack, chunkIdx: int): seq[RenderFrame] =
  let
    entry = track.chunkOffsets[chunkIdx]
    seatCount = int(track.seatCount)
    sightBytes = sightByteCount(int(track.mapSize))
  if entry.tickCount == 0:
    return @[]
  let rawStr =
    if entry.compressedBytes > 0:
      try:
        uncompress(
          track.payload[int(entry.byteOffset)].unsafeAddr,
          int(entry.compressedBytes),
          dfZlib
        )
      except ZippyError as err:
        raise newException(RenderTrackError, "Failed to decompress chunk: " & err.msg)
    else:
      ""
  var r = initReader(rawStr)
  result.setLen(int(entry.tickCount))
  result[0] = decodeAnchorFrame(r, seatCount, sightBytes, track.posScale)
  for i in 1 ..< int(entry.tickCount):
    result[i] = decodeDeltaFrame(r, result[i - 1], track.posScale)

proc reconstructSeenChops(track: RenderTrack) =
  ## Legacy v1 metadata has only the global removal timeline. Recover each
  ## seat's first sighting once, on first POV use, without displacing cached
  ## playback chunks or treating already explored terrain as visible.
  track.seenChops.setLen(int(track.seatCount))
  if track.choppedTrees.len == 0: return
  var
    pending = newSeq[seq[uint32]](int(track.seatCount))
    applied = 0
  for chunk, entry in track.chunkOffsets:
    if entry.startTick + entry.tickCount.int32 <= track.choppedTrees[0].tick:
      continue
    for frame in track.decodeChunkFrames(chunk):
      while applied < frame.choppedTreeCount and applied < track.choppedTrees.len:
        for tiles in pending.mitems:
          tiles.add track.choppedTrees[applied].tileIdx
        inc applied
      for seat, tiles in pending.mpairs:
        var remaining = 0
        for tile in tiles:
          if frame.isTileVisible(seat, tile.int):
            track.seenChops[seat].add ChoppedTreeEvent(tick: frame.tick, tileIdx: tile)
          else:
            tiles[remaining] = tile
            inc remaining
        tiles.setLen(remaining)

proc knownChoppedTrees*(track: RenderTrack, seat: int32): lent seq[ChoppedTreeEvent] =
  ## A timeline per POV. Only the global viewer gets actual removal times.
  let empty {.global.}: seq[ChoppedTreeEvent] = @[]
  if seat < 0: return track.choppedTrees
  if seat >= track.seatCount.int32: return empty
  if track.seenChops.len == 0:
    track.reconstructSeenChops()
  track.seenChops[seat]

proc knownChoppedCount*(track: RenderTrack, seat, tick: int32): int32 =
  ## The prefix known at this tick, including all simultaneous discoveries.
  let events {.cursor.} = track.knownChoppedTrees(seat)
  var lo = 0
  var hi = events.len
  while lo < hi:
    let mid = (lo + hi) div 2
    if events[mid].tick <= tick: lo = mid + 1
    else: hi = mid
  lo.int32

proc findChunkIndex(track: RenderTrack, tick: int32): int =
  let n = track.chunkOffsets.len
  if n == 0:
    return -1
  let firstStart = track.chunkOffsets[0].startTick
  if tick <= firstStart:
    return 0
  let guess = int((tick - firstStart) div int32(track.chunkTicks))
  if guess >= 0 and guess < n:
    let e = track.chunkOffsets[guess]
    if tick >= e.startTick and tick < e.startTick + int32(e.tickCount):
      return guess
  # Binary search fallback if chunk lengths vary or tick is past end.
  var lo = 0
  var hi = n - 1
  while lo < hi:
    let mid = (lo + hi + 1) div 2
    if track.chunkOffsets[mid].startTick <= tick:
      lo = mid
    else:
      hi = mid - 1
  lo

proc decodeRenderFrame*(track: RenderTrack, tick: int32): RenderFrame =
  ## Decodes the exact RenderFrame at `tick` using a bounded chunk LRU cache.
  if track == nil or track.chunkOffsets.len == 0:
    raise newException(RenderTrackError, "Render track has no recorded chunks")
  let chunkIdx = track.findChunkIndex(tick)
  inc track.cacheClock

  var cacheSlot = -1
  for i in 0 ..< track.chunkCache.len:
    if track.chunkCache[i].chunkIdx == chunkIdx:
      cacheSlot = i
      break

  if cacheSlot < 0:
    let frames = decodeChunkFrames(track, chunkIdx)
    if track.chunkCache.len < RenderTrackChunkCacheSlots:
      track.chunkCache.add CachedRenderChunk(
        chunkIdx: chunkIdx,
        lastUse: track.cacheClock,
        frames: frames
      )
      cacheSlot = track.chunkCache.high
    else:
      var oldest = 0
      for i in 1 ..< track.chunkCache.len:
        if track.chunkCache[i].lastUse < track.chunkCache[oldest].lastUse:
          oldest = i
      track.chunkCache[oldest] = CachedRenderChunk(
        chunkIdx: chunkIdx,
        lastUse: track.cacheClock,
        frames: frames
      )
      cacheSlot = oldest
  else:
    track.chunkCache[cacheSlot].lastUse = track.cacheClock

  let
    frames = track.chunkCache[cacheSlot].frames
    startTick = track.chunkOffsets[chunkIdx].startTick
    offset = clamp(int(tick - startTick), 0, frames.high)
  frames[offset]
