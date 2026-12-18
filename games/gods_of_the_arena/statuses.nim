## Timed effect policy. Duration and magnitude belong to the calling ability.
type
  UnitEffect* = enum
    DisarmEffect, SleepEffect, CycloneEffect, BanishEffect, EtherealEffect,
    PhysicalImmunityEffect, SpellImmunityEffect, InvisibilityEffect
  RemovalRule* = enum BasicRemovable, StrongRemovable, Unremovable
  DispelStrength* = enum BasicDispel, StrongDispel
  EffectTimer* = object
    started*, ends*, source*, ability*, protectedUntil*, fadesAt*: int32
    removal*: RemovalRule
    positive*: bool
  UnitEffects* = array[UnitEffect, EffectTimer]

proc active*(effects: UnitEffects, effect: UnitEffect, tick: int32): bool =
  effects[effect].ends > tick

proc disabled*(effects: UnitEffects, tick: int32): bool =
  effects.active(SleepEffect, tick) or effects.active(CycloneEffect, tick) or
    effects.active(BanishEffect, tick)

proc untargetable*(effects: UnitEffects, tick: int32): bool =
  effects.active(CycloneEffect, tick) or effects.active(BanishEffect, tick)

proc disarmed*(effects: UnitEffects, tick: int32): bool =
  effects.disabled(tick) or effects.active(DisarmEffect, tick) or
    effects.active(EtherealEffect, tick)

proc dispel*(effects: var UnitEffects, tick: int32, strength: DispelStrength,
    positive = true, negative = true): int =
  for effect in UnitEffect:
    let timer = effects[effect]
    if timer.ends <= tick or (timer.positive and not positive) or
        (not timer.positive and not negative) or timer.removal == Unremovable or
        (timer.removal == StrongRemovable and strength != StrongDispel): continue
    effects[effect] = EffectTimer()
    inc result

proc invisible*(effects: UnitEffects, tick: int32): bool =
  effects.active(InvisibilityEffect, tick) and effects[InvisibilityEffect].fadesAt <= tick
