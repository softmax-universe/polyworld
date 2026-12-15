import content, sim

proc releasedAttack*(unit: Unit, tick, plannedTick: int32): bool =
  ## A cancelled swing clears recovery. Retargeting can also start a fresh
  ## windup on the same tick, which must not produce the original strike.
  plannedTick > 0 and tick == plannedTick and unit.attackReleaseTick == 0 and
    unit.cooldown > 0

proc attackClipTime*(kind: UnitKind, elapsed, duration: float32,
    casting = false): float32 =
  ## Sample one swing per simulation attack, aligning the authored contact
  ## pose to the release tick regardless of render rate or replay speed.
  let
    windupTicks = if casting: SpellWindupTicks else: kind.attackWindupTicks
    windup = windupTicks.float32 / TickRate.float32
  if kind in {ArcherUnit, MageUnit, ClericUnit, SummonUnit}:
    # The shooting clips start at full extension. Reverse the initial recoil
    # to aim, then play the recoil once after the projectile leaves.
    let recoil = if kind == ArcherUnit: 1'f / 30 else: 4'f / 30
    if elapsed < windup:
      return min(recoil, duration) * (1 - elapsed / windup)
    return min(elapsed - windup, duration)
  let contact =
    case kind
    of PeonUnit: min(24'f / 30, duration) # Interact
    of SoldierUnit: min(13'f / 30, duration) # Sword_Attack
    of SkeletonUnit: duration / 3
    of SpiderUnit: duration * 2 / 3
    else: return elapsed # Mounted clips are sampled separately.
  if elapsed < windup:
    return contact * elapsed / windup
  let recovery = (unitOf(0, kind).cooldownTicks - windupTicks).float32 /
    TickRate.float32
  contact + (duration - contact) * min(1'f, (elapsed - windup) / recovery)
