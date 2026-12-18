## Gods of the Arena must keep ten distinct deterministic hero identities.

import ../content

echo "Testing Q/W/E/R slots retain each hero's spell identity"
doAssert PrimaryAbility.ord == 0
doAssert SecondaryAbility.ord == 1
doAssert PassiveAbility.ord == 2
doAssert UltimateAbility.ord == 3
for class in HeroClass:
  let first = class.ord * 4
  let offsets = if class in {IronGuardian,VenomArcher,Stormcaller,FrostWarden,Hexcaster}: [0,1,2,3] elif class in {VanguardKnight, FrostRegent}: [1, 0, 2, 3] else: [1, 2, 0, 3]
  for slot, offset in offsets:
    doAssert class.heroAbility(HeroAbilitySlot(slot)).ord == first + offset

echo "Testing the GoTA roster contains every hero class once"
block:
  var seen: set[HeroClass]
  for class in RedHeroClasses:
    doAssert class notin seen, "red roster repeats " & $class
    seen.incl class
  for class in BlueHeroClasses:
    doAssert class notin seen, "blue roster repeats " & $class
    seen.incl class
  doAssert seen == {HeroClass.low .. Berserker}
  doAssert IronGuardian notin seen
  doAssert MatchPlayerCount==10
  doAssert HeroClassCount == 15

echo "Testing every hero class has viable and distinct tuning"
block:
  var
    tuning: seq[array[6, int32]]
    used: set[Ability]
  for class in HeroClass:
    let spec = class.heroSpec
    doAssert spec.name.len > 0
    doAssert spec.role.len > 0
    doAssert spec.baseHitPoints > 0
    doAssert spec.baseDamage > 0
    doAssert spec.baseMovePerTick > 0
    doAssert spec.attackRange > 0
    doAssert spec.attackTicks > 0
    let values = [
      spec.baseHitPoints,
      spec.baseMana,
      spec.baseDamage,
      spec.baseMovePerTick,
      spec.attackRange,
      spec.attackTicks
    ]
    doAssert values notin tuning, "two classes have identical tuning"
    tuning.add values
    for slot in HeroAbilitySlot:
      let ability = spec.abilities[slot]
      doAssert ability notin used, "ability is assigned twice"
      doAssert ability.abilitySpec.slot == slot,
        $ability & " metadata disagrees with its hero kit slot"
      used.incl ability
  doAssert used == {Ability.low .. Ability.high}

echo "Testing spell ranks clamp to the declared slot limit"
block:
  doAssert FirebrandSword.abilitySpec(4).damage == 325
  doAssert FirebrandSword.abilitySpec(int32.high) ==
    FirebrandSword.abilitySpec(4)
  doAssert BlazingBlade.abilitySpec(3).bonusPercent == 200
  doAssert BlazingBlade.abilitySpec(4) == BlazingBlade.abilitySpec(3)
  doAssert BlazingBlade.abilitySpec(int32.high) == BlazingBlade.abilitySpec(3)

echo "Testing every kit ability has a distinct usable spec"
block:
  var
    names: seq[string]
    icons: seq[string]
  for ability in Ability:
    let spec = ability.abilitySpec
    doAssert spec.name.len > 0
    doAssert spec.icon.len > 0
    doAssert spec.cooldownTicks > 0 or spec.passive or spec.toggle or spec.autocast
    doAssert spec.name notin names, "ability name is assigned twice"
    doAssert spec.icon notin icons, "ability icon is assigned twice"
    names.add spec.name
    icons.add spec.icon
    case spec.kind
    of Strike:
      doAssert spec.damage > 0 or spec.bonusPercent > 0 or spec.armorBonus > 0 or spec.durationTicks > 0 or spec.agilityBonus > 0 or spec.rangeBonusUnits > 0, $ability & " strike has no damage"
      doAssert spec.range > 0 or spec.casting == SelfCast, $ability & " strike has no range"
    of Heal:
      doAssert spec.heal > 0, $ability & " heal has no heal"
    of Restore:
      doAssert spec.restore > 0 or spec.targetKind in
        {AlliedUnitSpellTarget, AlliedCreepSpellTarget}, $ability & " restore has no effect"
  doAssert names.len == 60

echo "Testing class stat curves use only the selected class and level"
block:
  for class in HeroClass:
    doAssert heroMaxHp(class, 2) > heroMaxHp(class, 1)
    doAssert heroMaxMana(class, 2) >= heroMaxMana(class, 1)
    doAssert heroMaxMana(class, 1) == class.heroSpec.baseMana
    let manaAnchor = if class.heroSpec.reference.enabled: HeroMaxLevel else: 20
    doAssert heroMaxMana(class, manaAnchor) == class.heroSpec.maxLevelMana
    doAssert heroDamage(class, 2) > heroDamage(class, 1)
    doAssert heroMovePerTick(class, 25) == heroMovePerTick(class, 1)
    doAssert heroAttackRange(class) == class.heroSpec.attackRange
    doAssert heroAttackTicks(class) == class.heroSpec.attackTicks
    doAssert heroAbility(class, PrimaryAbility) ==
      class.heroSpec.abilities[PrimaryAbility]
    doAssert abilityIconKey(heroAbility(class, PassiveAbility)).len > 8

echo "Testing source-derived marksman growth and rank damage"
block:
  doAssert Crossbowman.heroMaxHp(1) == 454
  doAssert Crossbowman.heroMaxHp(25) == 1214
  doAssert SiegeScarab.abilitySpec(4).damage == 48
  doAssert LodestoneSurge.abilitySpec(4).damage == 90
  doAssert FinalMeasure.abilitySpec(4).range == referenceDistance(300)
  doAssert ClockworkCharge.abilitySpec(3).damage == 655

echo "Testing the shop catalog has distinct usable items"
block:
  var
    names: seq[string]
    icons: seq[string]
  doAssert ItemSpecs[NoItem].cost == 0
  for item in Item:
    if item == NoItem:
      continue
    let spec = item.itemSpec
    doAssert spec.name.len > 0
    doAssert spec.icon.len > 0
    doAssert spec.cost > 0
    doAssert spec.name notin names, "item name is assigned twice"
    doAssert item.itemIconKey notin icons, "item key is assigned twice"
    names.add spec.name
    icons.add item.itemIconKey
    case spec.kind
    of Consumable:
      doAssert spec.heal > 0 or spec.restore > 0 or
        spec.channelTicks > 0 or item in {WatchWard, RevealWard}
      doAssert spec.healthRegen == 0 and spec.manaRegenPercent == 0
    of Equipment:
      doAssert item == RiverFlask or spec.maxHp > 0 or spec.maxMana > 0 or
        spec.damage > 0 or spec.movePerTick > 0 or
        spec.healthRegen > 0 or spec.manaRegenPercent > 0 or
        spec.strength + spec.agility + spec.intellect + spec.attackSpeed + spec.armor > 0
    doAssert spec.healthRegen >= 0 and spec.manaRegenPercent >= 0
    doAssert itemIconKey(item).len > 5
  doAssert names.len == Item.high.ord
  doAssert ShopItems.len == Item.high.ord
  for item in Item:
    if item != NoItem:
      doAssert item in ShopItems
  doAssert itemFromId(0) == NoItem
  doAssert itemFromId(int32(SparkGrip.ord)) == SparkGrip

echo "test_content: all checks passed"
