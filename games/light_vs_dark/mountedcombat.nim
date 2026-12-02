import
  std/math,
  vmath,
  content

const
  CatapultReleaseTime* = 0.8'f
  KnightContactTime* = 8.0'f / 30.0'f
  MountedAttackEpsilon = 0.00001'f

type
  MountedAttack* = object
    unitId*, owner*, tick*: int32
    kind*: UnitKind
    origin*, release*, target*: Vec3
    facing*, attackDuration*, reloadDuration*, travelTime*: float32
    poseActive*, cancelled*, impactShown*, releaseLocked*: bool
  MountedCombat* = object
    attacks*: seq[MountedAttack]
  MountedSample* = object
    active*: bool
    clip*: string
    time*: float32

proc mountedAge*(attack: MountedAttack, tick: int32,
    alpha = 0.0'f): float32 =
  ## Uses the simulation clock, including replay speed and frame interpolation.
  (float32(tick - attack.tick) + alpha) / float32(TickRate)

proc mountedReleaseTime*(kind: UnitKind): float32 =
  ## Places a cosmetic hit at the authored contact or stone release frame.
  if kind == CatapultUnit: CatapultReleaseTime else: KnightContactTime

proc mountedSample*(attack: MountedAttack, age: float32): MountedSample =
  ## Plays each committed action once, including the catapult's recovery.
  if not attack.poseActive or attack.cancelled or age < 0:
    return
  if age < attack.attackDuration:
    return MountedSample(active: true,
      clip: (if attack.kind == CatapultUnit: "Fire" else: "Thrust"),
      time: max(age, 0))
  if attack.kind == CatapultUnit and
      age < attack.attackDuration + attack.reloadDuration:
    return MountedSample(active: true, clip: "Reload",
      time: age - attack.attackDuration)

proc mountedFacing*(attack: MountedAttack, age, movingFacing: float32,
    moving: bool): float32 =
  ## Holds aim through contact, then turns a travelling unit back to its route.
  if not moving:
    return attack.facing
  let
    phase = clamp((age - attack.kind.mountedReleaseTime) / 0.15'f,
      0.0'f, 1.0'f)
    turn = arctan2(sin(movingFacing - attack.facing),
      cos(movingFacing - attack.facing))
  attack.facing + turn * phase

proc findMountedAttack*(state: MountedCombat, unitId: int32): int =
  ## Finds one unit's latest committed cosmetic attack without owning world data.
  for index, attack in state.attacks:
    if attack.unitId == unitId:
      return index
  -1

proc recordMountedAttack*(state: var MountedCombat,
    unitId, owner, tick: int32, kind: UnitKind,
    origin, release, target: Vec3, facing, attackDuration,
    reloadDuration: float32) =
  ## Captures aim once; later retargeting or target death cannot redirect flight.
  doAssert kind in {KnightUnit, CatapultUnit}
  let index = state.findMountedAttack(unitId)
  if index >= 0 and state.attacks[index].tick == tick:
    return
  let attack = MountedAttack(unitId: unitId, owner: owner, tick: tick,
    kind: kind, origin: origin, release: release, target: target,
    facing: facing, attackDuration: attackDuration,
    reloadDuration: reloadDuration,
    travelTime: clamp(length(target - release) / 6, 0.35'f, 1.4'f),
    poseActive: true)
  if index >= 0:
    state.attacks[index] = attack
  else:
    state.attacks.add attack

proc followMountedSource*(attack: var MountedAttack,
    position: Vec3, age: float32) =
  ## Tracks displacement during wind-up, then freezes the actual release socket.
  if attack.kind != CatapultUnit or attack.releaseLocked or attack.cancelled:
    return
  attack.release += position - attack.origin
  attack.origin = position
  attack.travelTime = clamp(length(attack.target - attack.release) / 6,
    0.35'f, 1.4'f)
  if age + MountedAttackEpsilon >= CatapultReleaseTime:
    attack.releaseLocked = true

proc interruptMountedAttack*(attack: var MountedAttack, age: float32) =
  ## Death ends the pose; an already launched stone keeps flying.
  attack.poseActive = false
  if age + MountedAttackEpsilon < attack.kind.mountedReleaseTime:
    attack.cancelled = true

proc mountedImpactTime*(attack: MountedAttack): float32 =
  ## Keeps the impact of a stone at its captured endpoint after its flight.
  attack.kind.mountedReleaseTime +
    (if attack.kind == CatapultUnit: attack.travelTime else: 0)

proc takeMountedImpact*(attack: var MountedAttack, age: float32): bool =
  ## Emits exactly one hit per committed attack, even across large frame steps.
  if not attack.cancelled and not attack.impactShown and
      age + MountedAttackEpsilon >= attack.mountedImpactTime:
    attack.impactShown = true
    return true

proc mountedStoneVisible*(attack: MountedAttack, age: float32): bool =
  ## Replaces the hidden in-scoop mesh only during the target-directed flight.
  attack.kind == CatapultUnit and not attack.cancelled and
    age + MountedAttackEpsilon >= CatapultReleaseTime and
    age < attack.mountedImpactTime

proc mountedStonePosition*(attack: MountedAttack, age: float32): Vec3 =
  ## Arcs from the real scoop socket to the captured enemy or building position.
  let
    phase = clamp((age - CatapultReleaseTime) / attack.travelTime, 0.0'f, 1.0'f)
    span = length(attack.target - attack.release)
    lift = clamp(span * 0.22'f, 0.3'f, 2.2'f)
  mix(attack.release, attack.target, phase) +
    vec3(0, 4 * lift * phase * (1 - phase), 0)

proc expireMountedAttacks*(state: var MountedCombat, tick: int32) =
  ## Bounds retained presentation state after recovery and visible impact end.
  var index = state.attacks.high
  while index >= 0:
    let
      attack = state.attacks[index]
      finish = max(attack.attackDuration + attack.reloadDuration,
        attack.mountedImpactTime) + 0.25'f
    if attack.mountedAge(tick) > finish or tick < attack.tick:
      state.attacks.delete(index)
    dec index

proc clearMountedCombat*(state: var MountedCombat) =
  ## Drops stale cosmetic shots when the world or replay snapshot is replaced.
  state.attacks.setLen(0)
