## Independent attack/defense arithmetic. Keep the first enum values stable.
type
  Weapon* = enum
    HeroWeapon, NormalWeapon, PierceWeapon, SiegeWeapon,
    MagicWeapon, ChaosWeapon, SpellsWeapon
  Defense* = enum
    HeroDefense, Unarmored, Fortified, LightArmor, MediumArmor,
    HeavyArmor, NormalArmor, DivineArmor
  CombatProfile* = object
    enabled*: bool
    weapon*: Weapon
    defense*: Defense
    armorHundredths*: int32

const
  ## Columns: hero, none, fort, small, medium, large, normal, divine.
  ## Normal/Pierce/Siege/Magic/Chaos are the downloaded map's Misc rows.
  ## Hero retains the inherited-engine adapter. Spells retains the existing
  ## 75% hero rule; missing native Spell-row inheritance remains unverified.
  AttackPercent*: array[Weapon, array[Defense, int32]] = [
    [100'i32,100,50,100,100,100,100,5],
    [75'i32,100,70,100,150,125,100,5],
    [50'i32,150,35,200,75,75,100,5],
    [75'i32,100,150,100,50,125,100,5],
    [75'i32,100,35,125,75,200,100,5],
    [100'i32,100,40,100,100,100,100,100],
    [75'i32,100,100,100,100,100,100,5]]

proc negativeArmorScale*(armorHundredths:int32):int64 =
  ## Native 2 - 0.94^(-armor), using integer exponentiation at 1e9 precision.
  const Scale=1000000000'i64
  var power=max(0'i32,-armorHundredths)
  var base=999381437'i64
  var remaining=Scale
  while power>0:
    if (power and 1)!=0:remaining=remaining*base div Scale
    base=base*base div Scale
    power=power shr 1
  2*Scale-remaining

proc mitigateArmor*(damage: int64, armorHundredths: int32): int64 =
  if armorHundredths >= 0:
    return damage * 10000 div (10000 + 6 * armorHundredths.int64)
  let scale = negativeArmorScale(armorHundredths)
  damage div 1000000000 * scale + damage mod 1000000000 * scale div 1000000000
