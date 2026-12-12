import content, sim

proc woodAxeVisible*(unit: Unit): bool =
  ## Retain the tool throughout a wood assignment, including its delivery.
  unit != nil and unit.kind == PeonUnit and unit.hp > 0 and
    unit.state in {UnitToTree, UnitChopping, UnitToDropWood, UnitDepositWood}
proc woodAnimationClip*(unit: Unit, fallback: string): string =
  ## Overrides chopping only; construction and repairs use the work clip.
  if unit.woodAxeVisible and unit.state == UnitChopping: "Sword_Attack"
  else: fallback
proc woodAnimationTime*(unit: Unit, fallback, alpha: float32,
    clipDuration = ChopSwingTicks.float32 / TickRate.float32): float32 =
  ## Lines up the axe's downstroke with the hit that gathers wood.
  if unit.woodAxeVisible and unit.state == UnitChopping:
    const impactTime = 10'f / TickRate.float32
    let elapsed = clamp(ChopTicks - unit.stateTicks, 0, ChopTicks).float32 +
      clamp(alpha, 0'f, 1'f)
    if elapsed < FirstChopHitTicks.float32:
      impactTime * elapsed / FirstChopHitTicks.float32
    else:
      impactTime + (elapsed - FirstChopHitTicks.float32) * clipDuration /
        ChopSwingTicks.float32
  else:
    fallback
