import
  std/math,
  vmath,
  content, sim

const
  CatapultReleaseTime* = 0.8'f
  KnightContactTime* = 8.0'f / 30.0'f
  MountedAttackEpsilon = 0.00001'f

type
  MountedAttack* = object
    unitId*, owner*, tick*: int32
    kind*: UnitKind
    target*: Vec3
    facing*, attackDuration*, reloadDuration*: float32
    poseActive*, cancelled*, impactShown*: bool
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
  ## Simulation time to release, independent of the authored clip duration.
  kind.attackWindupTicks.float32 / TickRate.float32

proc mountedSample*(attack: MountedAttack, age: float32): MountedSample =
  ## Plays each committed action once, including the catapult's recovery.
  if not attack.poseActive or attack.cancelled or age < 0:
    return
  if age < attack.attackDuration:
    let
      knight = attack.kind == KnightUnit
      contact = if knight: KnightContactTime else: CatapultReleaseTime
      release = attack.kind.mountedReleaseTime
      clipTime =
        if age < release:
          age * contact / release
        else:
          contact + (age - release) * (attack.attackDuration - contact) /
            max(MountedAttackEpsilon, attack.attackDuration - release)
    return MountedSample(active: true,
      clip: (if knight: "Thrust" else: "Fire"), time: clipTime)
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
    target: Vec3, facing, attackDuration,
    reloadDuration: float32) =
  ## Captures the pose and facing for one animation per attack.
  doAssert kind in {KnightUnit, CatapultUnit}
  let index = state.findMountedAttack(unitId)
  if index >= 0 and state.attacks[index].tick == tick:
    return
  let attack = MountedAttack(unitId: unitId, owner: owner, tick: tick,
    kind: kind, target: target,
    facing: facing, attackDuration: attackDuration,
    reloadDuration: reloadDuration,
    poseActive: true)
  if index >= 0:
    state.attacks[index] = attack
  else:
    state.attacks.add attack

proc interruptMountedAttack*(attack: var MountedAttack, age: float32) =
  ## Ends the pose and suppresses a knight's contact effect before contact.
  attack.poseActive = false
  if age + MountedAttackEpsilon < attack.kind.mountedReleaseTime:
    attack.cancelled = true

proc syncMountedAttack*(attack: var MountedAttack, unit: Unit, tick: int32) =
  ## A new order or an invalid target can cancel a living unit's attack
  ## even on the release tick, before this frame draws its contact effects.
  if unit == nil or unit.hp <= 0:
    attack.interruptMountedAttack(attack.mountedAge(tick))
  if unit != nil and tick <= attack.tick + attack.kind.attackWindupTicks and
      ((attack.kind == KnightUnit and unit.mountedAttackTick != attack.tick) or
       (attack.kind == CatapultUnit and unit.cooldown == 0)):
    attack.cancelled = true
    attack.poseActive = false

proc takeMountedImpact*(attack: var MountedAttack, age: float32): bool =
  ## Catapult impacts come from the world, alongside their damage.
  if attack.kind == KnightUnit and not attack.cancelled and
      not attack.impactShown and age + MountedAttackEpsilon >= attack.kind.mountedReleaseTime:
    attack.impactShown = true
    return true

proc expireMountedAttacks*(state: var MountedCombat, tick: int32) =
  ## Bounds retained presentation state after recovery and visible impact end.
  var index = state.attacks.high
  while index >= 0:
    let
      attack = state.attacks[index]
      finish = attack.attackDuration + attack.reloadDuration + 0.25'f
    if attack.mountedAge(tick) > finish or tick < attack.tick:
      state.attacks.delete(index)
    dec index

proc clearMountedCombat*(state: var MountedCombat) =
  ## Drops stale cosmetic shots when the world or replay snapshot is replaced.
  state.attacks.setLen(0)
