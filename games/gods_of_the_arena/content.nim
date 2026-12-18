## Deterministic Gods of the Arena hero classes and their integer tuning.
## Graphics attach models and portraits to these identities separately.

import polyworld/fxshapes
import timing, referenceunits, progression
export timing, referenceunits, progression

export fxshapes

const
  AttributeTrainingSlot* = 4
  AttributeTrainingMaxRank* = 10
  InventorySlots* = 6
  HeroMaxLevel* = ProgressionLevelCap
  LegacyHeroMaxLevel = 20
  MeleeCreepsPerBarracks* = 3
  CreepsPerBarracks* = MeleeCreepsPerBarracks + 1
  ## Normalized accelerating health growth avoids runtime floating point.
  CarryHealthGrowth: array[LegacyHeroMaxLevel, int32] = [
    0, 90, 273, 522, 827, 1181, 1581, 2024, 2506, 3025,
    3581, 4171, 4794, 5449, 6135, 6851, 7596, 8370, 9171, 10000
  ]
  DraftPickTicks* = ticks(10)
    ## Each human or bot gets ten simulation seconds to choose a hero.
  PreparationTicks* = ticks(30)
    ## Live opening after all picks, before the first creep wave spawns.

type
  CreepKind* = enum MeleeCreep, RangedCreep

  HeroClass* = enum
    VanguardKnight,
    Ranger,
    Arcanist,
    DruidWarden,
    DemonHunter,
    DeathKnight,
    Crossbowman,
    FrostRegent,
    Warlock,
    Berserker,
    IronGuardian,
    VenomArcher,
    Stormcaller,
    FrostWarden,
    Hexcaster
  HeroAttackStyle* = enum
    MeleeAttack,
    RangedAttack,
    MagicAttack
  HeroRole* = enum
    Frontline, Carry, Mage, Support, Fighter
  HeroAbilitySlot* = enum
    PrimaryAbility,
    SecondaryAbility,
    PassiveAbility,
    UltimateAbility
  Ability* = enum
    LionGuard, FirebrandSword, InfernoAegis, BlazingBlade,
    DragonSight, VerdantArrow, RicochetDisc, StormEagle,
    ManaCrystal, FrostLance, MeteorStrike, ArcaneMeteor,
    NatureTalisman, HealingBloom, KindredWisps, GolemSeed,
    ShadowCloak, VoidBlade, GaleSlash, ShadowComet,
    SanguineChalice, AfterlightSickle, WitheringIdol, DarkEclipse,
    FinalMeasure, SiegeScarab, LodestoneSurge, ClockworkCharge,
    FrostSigil, IceSpear, BoneMarionette, BoundVoid,
    AetherSiphon, MothHex, DreadTotem, VoidPortal,
    RageCrucible, MoltenFist, WingedBoot, VolcanicEruption,
    IronChallenge, SearingGrudge, ReprisalWhirl, SeveringVerdict,
    CausticBolts, WitheringVenom, BarbedScales, VirulentSting,
    CircuitSurge, SkyfireBolt, Stormfield, TempestReckoning,
    GlacialBloom, RimePrison, Winterwell, Shatterstorm,
    Riftspikes, CritterCurse, AetherLeech, SoulRupture
  AbilityKind* = enum
    Strike, Heal, Restore
  ControlEffect* = enum
    NoControl, StunControl, SilenceControl, RootControl
  ControlTimer* = object
    started*, ends*: int32
  CastKind* = enum
    SelfCast, MeleeCast, ProjectileCast, AreaCast
  HealthGrowth* = enum
    SteadyGrowth, DelayedGrowth
  PrimaryAttribute* = enum
    StrengthAttribute, AgilityAttribute, IntellectAttribute
  ReferenceAttributes* = object
    enabled*: bool
    primary*: PrimaryAttribute
    daySight*, nightSight*, projectileSpeed*, baseArmorHundredths*: int32
    baseHealthRegenHundredths*: int32 # Zero uses the existing 0.25 HP/s default.
    strength*, agility*, intelligence*: int32
      ## Hundredths, including growth: never round each level separately.
    strengthGrowth*, agilityGrowth*, intelligenceGrowth*: int32
    baseDamage*, damageSides*, damageDice*: int32
    baseAttackMilliseconds*, attackPointMilliseconds*, turnRateHundredths*: int32
  HeroSpec* = object
    name*: string
    reference*: ReferenceAttributes
    role*: string
    attackStyle*: HeroAttackStyle
    baseHitPoints*: int32
    hitPointsPerLevel*: int32
      ## Average HP gain, distributed according to the selected growth curve.
    healthGrowth*: HealthGrowth
    baseMana*: int32
    maxLevelMana*: int32
    baseDamage*: int32
    damagePerLevel*: int32
    baseMovePerTick*: int32
    movePerLevel*: int32
    attackRange*: int32
    attackTicks*: int32
    abilities*: array[HeroAbilitySlot, Ability]
  DamageKind* = enum LegacyDamage, PhysicalDamage, MagicDamage, PureDamage
  SpellTargetKind* = enum
    LegacySpellTarget, EnemyUnitSpellTarget, AlliedUnitSpellTarget,
    AlliedCreepSpellTarget, SelfSpellTarget, OtherUnitSpellTarget, PointSpellTarget, AnyUnitSpellTarget, AlliedHeroSpellTarget
  AbilitySpec* = object
    slot*: HeroAbilitySlot
    targetKind*: SpellTargetKind
    damageKind*: DamageKind
    name*: string
    icon*: string
    kind*: AbilityKind
    casting*: CastKind
    area*: FxArea
    effect*: FxShape
    fromCaster*: bool
    charges*: int32
    rechargeTicks*: int32
    castTicks*: int32
    effectDelayTicks*: int32 # Additional delay after successful release.
    projectileSpeed*: int32
    cooldownTicks*: int32
    manaCost*: int32
    range*: int32
    extraTargets*: int32
    procPercent*: int32
    rangeBonusUnits*: int32 # Reference units, combined before world-distance quantization.
    damage*: int32
    maxTotalDamage*: int32 # Zero is uncapped; nominal damage before mitigation.
    selfDamage*: int32
    attackBonus*: int32
    passive*, toggle*, autocast*: bool
    slowPercent*, agilityBonus*: int32
    bonusPercent*, armorBonus*, movePercent*, durationTicks*: int32
    damageRanks*: array[4, int32]
    heal*: int32
    restore*: int32
    control*: ControlEffect
    controlTicks*: int32
  Item* = enum
    NoItem,
    DewBalm,
    BudBand,
    Deepglass,
    SunSprig,
    Copperweave,
    GlacierShell,
    SparkGrip,
    GaleSpurs,
    Heartfruit,
    MoonwellUrn,
    TwinFangs,
    Inkwing,
    EmberSash,
    Leafstep,
    OrchardSeal,
    BriarCrown,
    Everflame,
    RiftCleaver,
    FrenzyWheel,
    PrismStriders,
    HearthMap,
    MistPhial,
    DawnVessel,
    Tidewalkers,
    StarCrucible, WatchWard, RevealWard, RiverFlask, VeilPearl
  ItemKind* = enum
    Consumable, Equipment
  RecoveryKind* = enum
    HealthRecovery, ManaRecovery
  ItemSpec* = object
    name*: string
    icon*: string
    kind*: ItemKind
    cost*: int32
    maxHp*: int32
    maxMana*: int32
    healthRegen*: int32
      ## Passive points restored per second by held equipment.
    damage*: int32
    strength*, agility*, intellect*, attackSpeed*, armor*, manaRegenPercent*: int32
    movePerTick*: int32
    heal*: int32
    restore*: int32
    channelTicks*, cooldownTicks*, recoveryTicks*: int32

const
  PrismBonus* = 8'i32
  TideCost* = 25'i32
  TideRestore* = 135'i32
  TideRadius* = referenceDistance(625)
  MaxItemStack* = 8
  PotionTargetRangeTiles* = 3
  SpawnRecoverySeconds* = 5
  PortalLandingRadius* = referenceDistance(525)
  PortalChannelTicks* = ticks(3)
  PortalCooldownTicks* = ticks(65)
  PortalManaCost* = 75'i32
  HeroClassCount* = HeroClass.high.ord + 1
  MatchPlayerCount* = 10
  HeroClassesPerTeam* = 5
  RedHeroClasses*: array[HeroClassesPerTeam, HeroClass] = [
    DeathKnight,
    Crossbowman,
    FrostRegent,
    Warlock,
    Berserker
  ]
  BlueHeroClasses*: array[HeroClassesPerTeam, HeroClass] = [
    VanguardKnight,
    Ranger,
    Arcanist,
    DruidWarden,
    DemonHunter
  ]
  HeroSpecs*: array[HeroClass, HeroSpec] = [
    HeroSpec(
      name: "Stormbound Knight",
      reference: ReferenceAttributes(
        enabled: true, primary: StrengthAttribute, daySight: 1800, nightSight: 800,
        strength: 2300, agility: 2100, intelligence: 1400,
        strengthGrowth: 270, agilityGrowth: 200, intelligenceGrowth: 130,
        baseDamage: 30, damageSides: 3,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 400,
        turnRateHundredths: 60
      ),
      role: "Cleave frontline",
      attackStyle: MeleeAttack,
      baseHitPoints: 587, hitPointsPerLevel: 51,
      baseMana: 182, maxLevelMana: 585,
      baseDamage: 55, damagePerLevel: 3,
      baseMovePerTick: referenceStep(295),
      attackRange: referenceDistance(128), attackTicks: millisecondsToTicks(1700),
      abilities: [FirebrandSword, LionGuard, InfernoAegis, BlazingBlade]
    ),
    HeroSpec(
      name: "Rime Huntress",
      reference: ReferenceAttributes(
        enabled: true, primary: AgilityAttribute, daySight: 1800, nightSight: 1700,
        projectileSpeed: 1250, strength: 1700, agility: 2600, intelligence: 1500,
        strengthGrowth: 190, agilityGrowth: 190, intelligenceGrowth: 140,
        baseDamage: 17, damageSides: 12, damageDice: 1, baseArmorHundredths: -200,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 700,
        turnRateHundredths: 60
      ),
      role: "Ranged agility carry",
      attackStyle: RangedAttack,
      baseHitPoints: 473, hitPointsPerLevel: 36,
      baseMana: 195, maxLevelMana: 624,
      baseDamage: 49, damagePerLevel: 2,
      baseMovePerTick: referenceStep(300),
      attackRange: referenceDistance(625), attackTicks: millisecondsToTicks(1700),
      abilities: [VerdantArrow, RicochetDisc, DragonSight, StormEagle]
    ),
    HeroSpec(
      name: "Cinderweaver",
      reference: ReferenceAttributes(
        enabled: true, primary: IntellectAttribute, daySight: 1800, nightSight: 800,
        projectileSpeed: 900, strength: 1800, agility: 1600, intelligence: 2700,
        strengthGrowth: 150, agilityGrowth: 150, intelligenceGrowth: 320,
        baseDamage: 11, damageSides: 10, damageDice: 2,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 750,
        turnRateHundredths: 50
      ),
      role: "Fire and lightning caster",
      attackStyle: MagicAttack,
      baseHitPoints: 492, hitPointsPerLevel: 28,
      baseMana: 351, maxLevelMana: 1339,
      baseDamage: 49, damagePerLevel: 3,
      baseMovePerTick: referenceStep(295),
      attackRange: referenceDistance(635), attackTicks: millisecondsToTicks(1700),
      abilities: [FrostLance, MeteorStrike, ManaCrystal, ArcaneMeteor]
    ),
    HeroSpec(
      name: "Grove Sentinel",
      reference: ReferenceAttributes(
        enabled: true, primary: StrengthAttribute, daySight: 1800, nightSight: 800,
        strength: 2000, agility: 1500, intelligence: 1700,
        strengthGrowth: 265, agilityGrowth: 175, intelligenceGrowth: 180,
        baseDamage: 29, damageSides: 6, damageDice: 2, baseArmorHundredths: 300,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 433,
        turnRateHundredths: 60
      ),
      role: "Melee protection support",
      attackStyle: MeleeAttack,
      baseHitPoints: 530, hitPointsPerLevel: 50,
      baseMana: 221, maxLevelMana: 780,
      baseDamage: 56, damagePerLevel: 3,
      baseMovePerTick: referenceStep(305),
      attackRange: referenceDistance(128), attackTicks: millisecondsToTicks(1700),
      abilities: [HealingBloom, KindredWisps, NatureTalisman, GolemSeed]
    ),
    HeroSpec(
      name: "Nightveil",
      reference: ReferenceAttributes(
        enabled: true, primary: AgilityAttribute, daySight: 1800, nightSight: 800,
        strength: 2000, agility: 2300, intelligence: 1300,
        strengthGrowth: 185, agilityGrowth: 315, intelligenceGrowth: 100,
        baseDamage: 22, damageSides: 3, damageDice: 1, baseArmorHundredths: 200,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 300,
        turnRateHundredths: 40
      ),
      role: "Evasive melee assassin",
      attackStyle: MeleeAttack,
      baseHitPoints: 530, hitPointsPerLevel: 35,
      baseMana: 169, maxLevelMana: 481,
      baseDamage: 47, damagePerLevel: 3,
      baseMovePerTick: referenceStep(310),
      attackRange: referenceDistance(128), attackTicks: millisecondsToTicks(1700),
      abilities: [VoidBlade,GaleSlash,ShadowCloak,ShadowComet]
    ),
    HeroSpec(
      name: "Duskwarden",
      reference: ReferenceAttributes(
        enabled: true, primary: StrengthAttribute, daySight: 1800, nightSight: 800,
        strength: 2300, agility: 1700, intelligence: 2100,
        strengthGrowth: 270, agilityGrowth: 150, intelligenceGrowth: 200,
        baseDamage: 30, damageSides: 6, damageDice: 2, baseArmorHundredths: 100,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 560,
        turnRateHundredths: 50
      ),
      role: "Shielding melee support",
      attackStyle: MeleeAttack,
      baseHitPoints: 587, hitPointsPerLevel: 51,
      baseMana: 273, maxLevelMana: 897,
      baseDamage: 60, damagePerLevel: 3,
      baseMovePerTick: referenceStep(310),
      attackRange: referenceDistance(128), attackTicks: millisecondsToTicks(1700),
      abilities: [AfterlightSickle, WitheringIdol, SanguineChalice, DarkEclipse]
    ),
    HeroSpec(
      name: "Ironbolt",
      reference: ReferenceAttributes(
        enabled: true, primary: AgilityAttribute, daySight: 1800, nightSight: 1000,
        projectileSpeed: 3000, strength: 1600, agility: 2100, intelligence: 1500,
        strengthGrowth: 170, agilityGrowth: 290, intelligenceGrowth: 260,
        baseDamage: 13, damageSides: 4, damageDice: 2,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 170,
        turnRateHundredths: 60
      ),
      role: "Long-range marksman",
      attackStyle: RangedAttack,
      baseHitPoints: 454, hitPointsPerLevel: 32,
      baseMana: 195, maxLevelMana: 1001,
      baseDamage: 39, damagePerLevel: 3,
      baseMovePerTick: referenceStep(290),
      attackRange: referenceDistance(550), attackTicks: millisecondsToTicks(1700),
      abilities: [SiegeScarab, LodestoneSurge, FinalMeasure, ClockworkCharge]
    ),
    HeroSpec(
      name: "Frost Regent",
      reference: ReferenceAttributes(
        enabled: true, primary: IntellectAttribute, daySight: 1800, nightSight: 800,
        projectileSpeed: 900, strength: 1800, agility: 1500, intelligence: 1800,
        strengthGrowth: 155, agilityGrowth: 200, intelligenceGrowth: 325,
        baseDamage: 23, damageSides: 10,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 460,
        turnRateHundredths: 50
      ),
      role: "Frost support",
      attackStyle: MagicAttack,
      baseHitPoints: 492, hitPointsPerLevel: 29,
      baseMana: 234, maxLevelMana: 1248,
      baseDamage: 46, damagePerLevel: 3,
      baseMovePerTick: referenceStep(315), movePerLevel: 0,
      attackRange: referenceDistance(550), attackTicks: millisecondsToTicks(1700),
      abilities: [IceSpear, FrostSigil, BoneMarionette, BoundVoid]
    ),
    HeroSpec(
      name: "Veilbinder",
      reference: ReferenceAttributes(
        enabled: true, primary: IntellectAttribute, daySight: 1800, nightSight: 800,
        projectileSpeed: 1200, strength: 1600, agility: 2100, intelligence: 2700,
        strengthGrowth: 185, agilityGrowth: 170, intelligenceGrowth: 340,
        baseDamage: 12, damageSides: 10, damageDice: 2,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 300,
        turnRateHundredths: 60
      ),
      role: "Ranged rescue healer",
      attackStyle: MagicAttack,
      baseHitPoints: 454, hitPointsPerLevel: 35,
      baseMana: 351, maxLevelMana: 1404,
      baseDamage: 50, damagePerLevel: 3,
      baseMovePerTick: referenceStep(305),
      attackRange: referenceDistance(500), attackTicks: millisecondsToTicks(1700),
      abilities: [MothHex,DreadTotem,AetherSiphon,VoidPortal]
    ),
    HeroSpec(
      name: "Embermaw",
      reference: ReferenceAttributes(
        enabled: true, primary: AgilityAttribute, daySight: 1800, nightSight: 800,
        strength: 2300, agility: 1800, intelligence: 1600,
        strengthGrowth: 290, agilityGrowth: 210, intelligenceGrowth: 150,
        baseDamage: 26, damageSides: 5, damageDice: 1, baseArmorHundredths: 400,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 300,
        turnRateHundredths: 50
      ),
      role: "Relentless melee carry", attackStyle: MeleeAttack,
      baseHitPoints: 587, hitPointsPerLevel: 55, baseMana: 208, maxLevelMana: 676,
      baseDamage: 47, damagePerLevel: 2, baseMovePerTick: referenceStep(310),
      attackRange: referenceDistance(128), attackTicks: millisecondsToTicks(1700),
      abilities: [MoltenFist,WingedBoot,RageCrucible,VolcanicEruption]
    ),
    HeroSpec(
      name: "Iron Guardian", role: "Reactive frontline initiator", attackStyle: MeleeAttack,
      reference: ReferenceAttributes(
        enabled: true, primary: StrengthAttribute, daySight: 1800, nightSight: 800,
        baseHealthRegenHundredths: 200,
        strength: 2500, agility: 2000, intelligence: 1800,
        strengthGrowth: 250, agilityGrowth: 220, intelligenceGrowth: 160,
        baseDamage: 23, damageDice: 1, damageSides: 5,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 500, turnRateHundredths: 60
      ),
      baseHitPoints: 625, hitPointsPerLevel: 47, baseMana: 234, maxLevelMana: 728,
      baseDamage: 51, damagePerLevel: 2, baseMovePerTick: referenceStep(290),
      attackRange: referenceDistance(128), attackTicks: millisecondsToTicks(1700),
      abilities: [IronChallenge,SearingGrudge,ReprisalWhirl,SeveringVerdict]
    ),
    HeroSpec(
      name: "Venom Archer", role: "Poison ranged carry", attackStyle: RangedAttack,
      reference: ReferenceAttributes(
        enabled: true, primary: AgilityAttribute, daySight: 1800, nightSight: 800,
        projectileSpeed: 1200, strength: 2000, agility: 2100, intelligence: 1500,
        strengthGrowth: 190, agilityGrowth: 250, intelligenceGrowth: 180,
        baseDamage: 22, damageDice: 1, damageSides: 3,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 330, turnRateHundredths: 40
      ),
      baseHitPoints: 530, hitPointsPerLevel: 36, baseMana: 195, maxLevelMana: 754,
      baseDamage: 45, damagePerLevel: 2, baseMovePerTick: referenceStep(285),
      attackRange: referenceDistance(575), attackTicks: millisecondsToTicks(1700),
      abilities: [CausticBolts,WitheringVenom,BarbedScales,VirulentSting]
    ),
    HeroSpec(
      name: "Stormcaller", role: "Lightning burst mage", attackStyle: RangedAttack,
      reference: ReferenceAttributes(
        enabled: true, primary: IntellectAttribute, daySight: 1800, nightSight: 800,
        projectileSpeed: 1100, baseArmorHundredths: 100,
        strength: 1900, agility: 1100, intelligence: 2000,
        strengthGrowth: 230, agilityGrowth: 120, intelligenceGrowth: 270,
        baseDamage: 20, damageDice: 1, damageSides: 9,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 633, turnRateHundredths: 60
      ),
      baseHitPoints: 511, hitPointsPerLevel: 44, baseMana: 260, maxLevelMana: 1092,
      baseDamage: 45, damagePerLevel: 3, baseMovePerTick: referenceStep(295),
      attackRange: referenceDistance(350), attackTicks: millisecondsToTicks(1700),
      abilities: [CircuitSurge,SkyfireBolt,Stormfield,TempestReckoning]
    ),
    HeroSpec(
      name: "Frost Warden", role: "Frost control support", attackStyle: RangedAttack,
      reference: ReferenceAttributes(
        enabled: true, primary: IntellectAttribute, daySight: 1800, nightSight: 800,
        projectileSpeed: 900, strength: 1600, agility: 1600, intelligence: 2100,
        strengthGrowth: 170, agilityGrowth: 160, intelligenceGrowth: 290,
        baseDamage: 15, damageDice: 2, damageSides: 4,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 550, turnRateHundredths: 50
      ),
      baseHitPoints: 454, hitPointsPerLevel: 32, baseMana: 273, maxLevelMana: 1170,
      baseDamage: 41, damagePerLevel: 3, baseMovePerTick: referenceStep(280),
      attackRange: referenceDistance(600), attackTicks: millisecondsToTicks(1700),
      abilities: [GlacialBloom,RimePrison,Winterwell,Shatterstorm]
    ),
    HeroSpec(
      name: "Hexcaster", role: "Transformation control mage", attackStyle: RangedAttack,
      reference: ReferenceAttributes(
        enabled: true, primary: IntellectAttribute, daySight: 1800, nightSight: 800,
        projectileSpeed: 900, strength: 1600, agility: 1500, intelligence: 2200,
        strengthGrowth: 170, agilityGrowth: 150, intelligenceGrowth: 300,
        baseDamage: 19, damageDice: 1, damageSides: 7,
        baseAttackMilliseconds: 1700, attackPointMilliseconds: 430, turnRateHundredths: 50
      ),
      baseHitPoints: 454, hitPointsPerLevel: 32, baseMana: 286, maxLevelMana: 1222,
      baseDamage: 45, damagePerLevel: 3, baseMovePerTick: referenceStep(290),
      attackRange: referenceDistance(600), attackTicks: millisecondsToTicks(1700),
      abilities: [Riftspikes,CritterCurse,AetherLeech,SoulRupture]
    )
  ]
  BaseAbilitySpecs*: array[Ability, AbilitySpec] = [
    LionGuard: AbilitySpec(
      slot: SecondaryAbility, passive: true,
      name: "Sweeping Edge", icon: "sweeping_edge",
      kind: Strike, damageKind: PureDamage, bonusPercent: 20,
      range: referenceDistance(300)
    ),
    FirebrandSword: AbilitySpec(
      slot: PrimaryAbility, targetKind: EnemyUnitSpellTarget,
      name: "Thunderbrand", icon: "thunderbrand",
      kind: Strike, damageKind: MagicDamage, casting: ProjectileCast,
      castTicks: millisecondsToTicks(300), projectileSpeed: referenceStep(1000),
      cooldownTicks: ticks(15), manaCost: 140,
      range: referenceDistance(600), damage: 100,
      control: StunControl, controlTicks: ticks(2)
    ),
    InfernoAegis: AbilitySpec(
      slot: PassiveAbility, targetKind: SelfSpellTarget,
      name: "Rallying Cry", icon: "rallying_cry",
      kind: Strike, casting: SelfCast, castTicks: millisecondsToTicks(300),
      cooldownTicks: ticks(36), manaCost: 25,
      range: referenceDistance(925), armorBonus: 4, movePercent: 12,
      durationTicks: ticks(7)
    ),
    BlazingBlade: AbilitySpec(
      slot: UltimateAbility, targetKind: SelfSpellTarget,
      name: "Titan's Might", icon: "titans_might",
      kind: Strike, casting: SelfCast, castTicks: millisecondsToTicks(300),
      cooldownTicks: ticks(80), manaCost: 100,
      bonusPercent: 100, durationTicks: ticks(25)
    ),
    DragonSight: AbilitySpec(
      slot: PassiveAbility, targetKind: SelfSpellTarget, toggle: true,
      name: "Sureflight Chorus", icon: "sureflight_chorus",
      kind: Strike, casting: SelfCast, bonusPercent: 16,
      range: referenceDistance(900)
    ),
    VerdantArrow: AbilitySpec(
      slot: PrimaryAbility, targetKind: EnemyUnitSpellTarget, autocast: true,
      name: "Rime Arrows", icon: "rime_arrows",
      kind: Strike, casting: ProjectileCast, manaCost: 12,
      projectileSpeed: referenceStep(1250), range: referenceDistance(625),
      slowPercent: 11, durationTicks: millisecondsToTicks(1500)
    ),
    RicochetDisc: AbilitySpec(
      slot: SecondaryAbility, targetKind: PointSpellTarget,
      name: "Hushfield", icon: "hushfield",
      kind: Strike, casting: AreaCast, castTicks: millisecondsToTicks(400),
      cooldownTicks: ticks(13), manaCost: 90, range: referenceDistance(900),
      control: SilenceControl, controlTicks: ticks(3), durationTicks: ticks(3)
    ),
    StormEagle: AbilitySpec(
      slot: UltimateAbility, passive: true,
      name: "Solitary Aim", icon: "solitary_aim",
      kind: Strike, casting: SelfCast, agilityBonus: 40,
      range: referenceDistance(400)
    ),
    ManaCrystal: AbilitySpec(
      slot: PassiveAbility, passive: true, targetKind: SelfSpellTarget,
      name: "Kindled Tempo", icon: "kindled_tempo", kind: Strike, casting: SelfCast,
      bonusPercent: 40, movePercent: 4, durationTicks: ticks(7)
    ),
    FrostLance: AbilitySpec(
      slot: PrimaryAbility, targetKind: PointSpellTarget, damageKind: MagicDamage,
      name: "Emberwake", icon: "emberwake", kind: Strike, casting: ProjectileCast,
      cooldownTicks: millisecondsToTicks(8500), manaCost: 90,
      castTicks: millisecondsToTicks(450), range: referenceDistance(800),
      projectileSpeed: referenceStep(1200), damage: 100, maxTotalDamage: 99999
    ),
    MeteorStrike: AbilitySpec(
      slot: SecondaryAbility, targetKind: PointSpellTarget, damageKind: MagicDamage,
      name: "Flare Pillar", icon: "flare_pillar", kind: Strike, casting: AreaCast,
      cooldownTicks: ticks(7), manaCost: 90, castTicks: millisecondsToTicks(450),
      effectDelayTicks: millisecondsToTicks(500),
      range: referenceDistance(600), damage: 90,
      control: StunControl, controlTicks: millisecondsToTicks(1600)
    ),
    ArcaneMeteor: AbilitySpec(
      slot: UltimateAbility, targetKind: EnemyUnitSpellTarget, damageKind: MagicDamage,
      name: "Sunfire Lance", icon: "sunfire_lance", kind: Strike, casting: MeleeCast,
      cooldownTicks: ticks(70), manaCost: 280, castTicks: millisecondsToTicks(450),
      effectDelayTicks: millisecondsToTicks(250),
      range: referenceDistance(600), damage: 450
    ),
    NatureTalisman: AbilitySpec(
      slot: PassiveAbility, passive: true, targetKind: SelfSpellTarget,
      name: "Withering Presence", icon: "withering_presence", kind: Strike,
      casting: SelfCast, slowPercent: 7, bonusPercent: 7,
      range: referenceDistance(315)
    ),
    HealingBloom: AbilitySpec(
      slot: PrimaryAbility, targetKind: AlliedUnitSpellTarget, damageKind: PureDamage,
      name: "Renewing Burst", icon: "renewing_burst", kind: Heal, casting: MeleeCast,
      castTicks: millisecondsToTicks(500), cooldownTicks: ticks(10), manaCost: 100,
      range: referenceDistance(700), heal: 90, damage: 90
    ),
    KindredWisps: AbilitySpec(
      slot: SecondaryAbility, targetKind: AnyUnitSpellTarget,
      name: "Runic Shelter", icon: "runic_shelter", kind: Strike, casting: MeleeCast,
      castTicks: millisecondsToTicks(500), cooldownTicks: ticks(14), manaCost: 50,
      range: referenceDistance(500), durationTicks: ticks(6)
    ),
    GolemSeed: AbilitySpec(
      slot: UltimateAbility, targetKind: SelfSpellTarget,
      name: "Sanctuary Canopy", icon: "sanctuary_canopy", kind: Strike, casting: SelfCast,
      castTicks: millisecondsToTicks(500), cooldownTicks: ticks(150), manaCost: 125,
      range: referenceDistance(600), armorBonus: 1000, heal: 25, durationTicks: ticks(5)
    ),
    ShadowCloak: AbilitySpec(
      slot: PassiveAbility, passive: true, targetKind: SelfSpellTarget,
      name: "Mist Shroud", icon: "mist_shroud", kind: Strike, casting: SelfCast,
      bonusPercent: 20, range: referenceDistance(1625)
    ),
    VoidBlade: AbilitySpec(
      slot: PrimaryAbility, targetKind: EnemyUnitSpellTarget, damageKind: PureDamage,
      name: "Numbing Shard", icon: "numbing_shard", kind: Strike, casting: ProjectileCast,
      castTicks: millisecondsToTicks(300), cooldownTicks: ticks(8), manaCost: 30,
      range: referenceDistance(1200), projectileSpeed: referenceStep(1200),
      damage: 50, slowPercent: 50, durationTicks: ticks(1)
    ),
    GaleSlash: AbilitySpec(
      slot: SecondaryAbility, targetKind: OtherUnitSpellTarget,
      name: "Umbral Step", icon: "umbral_step", kind: Strike, casting: MeleeCast,
      castTicks: millisecondsToTicks(300), cooldownTicks: ticks(14), manaCost: 50,
      range: referenceDistance(1000), bonusPercent: 100, durationTicks: ticks(3)
    ),
    ShadowComet: AbilitySpec(
      slot: UltimateAbility, passive: true, targetKind: SelfSpellTarget,
      name: "Fatal Flourish", icon: "fatal_flourish", kind: Strike, casting: SelfCast,
      bonusPercent: 250, procPercent: 15
    ),
    SanguineChalice: AbilitySpec(
      slot: PassiveAbility, passive: true,
      name: "Winterbrand", icon: "winterbrand",
      kind: Strike, damageKind: MagicDamage,
      bonusPercent: 10, movePercent: 15, durationTicks: millisecondsToTicks(4500)
    ),
    AfterlightSickle: AbilitySpec(
      slot: PrimaryAbility, targetKind: OtherUnitSpellTarget,
      name: "Grave Coil", icon: "grave_coil",
      kind: Strike, casting: MeleeCast, damageKind: MagicDamage,
      cooldownTicks: ticks(5), castTicks: millisecondsToTicks(452), manaCost: 75,
      range: referenceDistance(800), damage: 100, heal: 100, selfDamage: 50
    ),
    WitheringIdol: AbilitySpec(
      slot: SecondaryAbility, targetKind: AlliedUnitSpellTarget,
      name: "Umbral Shell", icon: "umbral_shell",
      kind: Strike, casting: MeleeCast, damageKind: MagicDamage,
      cooldownTicks: ticks(12), castTicks: millisecondsToTicks(452), manaCost: 100,
      range: referenceDistance(500), damage: 110, durationTicks: ticks(15)
    ),
    DarkEclipse: AbilitySpec(
      slot: UltimateAbility, targetKind: SelfSpellTarget,
      name: "Reclaimed Time", icon: "reclaimed_time",
      kind: Strike, casting: SelfCast,
      cooldownTicks: ticks(60), durationTicks: ticks(3)
    ),
    FinalMeasure: AbilitySpec(
      slot: PassiveAbility, passive: true, targetKind: SelfSpellTarget,
      name: "Farwatch", icon: "farwatch", kind: Strike, casting: SelfCast,
      range: referenceDistance(75), rangeBonusUnits: 75
    ),
    SiegeScarab: AbilitySpec(
      slot: PrimaryAbility, targetKind: PointSpellTarget, damageKind: MagicDamage,
      name: "Splinter Rain", icon: "splinter_rain", kind: Strike, casting: AreaCast,
      cooldownTicks: ticks(15), manaCost: 120, castTicks: millisecondsToTicks(300),
      range: referenceDistance(1800), damage: 12, slowPercent: 15,
      durationTicks: millisecondsToTicks(9400)
    ),
    LodestoneSurge: AbilitySpec(
      slot: SecondaryAbility, passive: true, targetKind: SelfSpellTarget,
      name: "Vital Bolt", icon: "vital_bolt", kind: Strike, casting: SelfCast,
      damage: 15, bonusPercent: 40,
      control: StunControl, controlTicks: millisecondsToTicks(250)
    ),
    ClockworkCharge: AbilitySpec(
      slot: UltimateAbility, targetKind: EnemyUnitSpellTarget, damageKind: MagicDamage,
      name: "Final Verdict", icon: "final_verdict", kind: Strike, casting: ProjectileCast,
      cooldownTicks: ticks(20), manaCost: 175, castTicks: millisecondsToTicks(2000),
      range: referenceDistance(2000), damage: 355, projectileSpeed: referenceStep(1000),
      control: StunControl, controlTicks: millisecondsToTicks(10)
    ),
    FrostSigil: AbilitySpec(
      slot: SecondaryAbility, name: "Rime Mantle", icon: "frost_sigil",
      kind: Restore, casting: MeleeCast, targetKind: AlliedUnitSpellTarget,
      castTicks: millisecondsToTicks(400), cooldownTicks: ticks(5), manaCost: 50,
      range: referenceDistance(800)
    ),
    IceSpear: AbilitySpec(
      slot: PrimaryAbility, name: "Winterburst", icon: "ice_spear",
      kind: Strike, casting: MeleeCast, targetKind: EnemyUnitSpellTarget,
      damageKind: MagicDamage,
      castTicks: millisecondsToTicks(400), cooldownTicks: ticks(8), manaCost: 125,
      range: referenceDistance(600), damage: 125
    ),
    BoneMarionette: AbilitySpec(
      slot: PassiveAbility, name: "Soul Tithe", icon: "bone_marionette",
      kind: Restore, casting: MeleeCast, targetKind: AlliedCreepSpellTarget,
      castTicks: millisecondsToTicks(400), cooldownTicks: ticks(35), manaCost: 25,
      range: referenceDistance(400)
    ),
    BoundVoid: AbilitySpec(
      slot: UltimateAbility, name: "Endless Winter", icon: "bound_void",
      kind: Strike, casting: MeleeCast, targetKind: EnemyUnitSpellTarget,
      damageKind: MagicDamage,
      castTicks: millisecondsToTicks(400), cooldownTicks: ticks(145), manaCost: 200,
      range: referenceDistance(750), damage: 280
    ),
    AetherSiphon: AbilitySpec(
      slot: PassiveAbility, targetKind: AlliedUnitSpellTarget, damageKind: PhysicalDamage,
      name: "Mending Cascade", icon: "mending_cascade", kind: Heal, casting: MeleeCast,
      castTicks: millisecondsToTicks(300), cooldownTicks: ticks(12), manaCost: 80,
      range: referenceDistance(900), damage: 80, heal: 80, extraTargets: 3
    ),
    MothHex: AbilitySpec(
      slot: PrimaryAbility, targetKind: EnemyUnitSpellTarget, damageKind: PhysicalDamage,
      name: "Venom Thread", icon: "venom_thread", kind: Strike, casting: ProjectileCast,
      castTicks: millisecondsToTicks(300), cooldownTicks: ticks(15), manaCost: 100,
      range: referenceDistance(600), projectileSpeed: referenceStep(1300), damage: 8,
      slowPercent: 33, durationTicks: ticks(8)
    ),
    DreadTotem: AbilitySpec(
      slot: SecondaryAbility, targetKind: AlliedHeroSpellTarget,
      name: "Last Ember", icon: "last_ember", kind: Strike, casting: MeleeCast,
      castTicks: millisecondsToTicks(300), cooldownTicks: ticks(60), manaCost: 140,
      range: referenceDistance(550), durationTicks: ticks(5)
    ),
    VoidPortal: AbilitySpec(
      slot: UltimateAbility, targetKind: PointSpellTarget,
      name: "Twilight Loom", icon: "twilight_loom", kind: Strike, casting: AreaCast,
      castTicks: millisecondsToTicks(300), cooldownTicks: ticks(40), manaCost: 100,
      range: referenceDistance(2000), armorBonus: 1, durationTicks: ticks(12)
    ),
    RageCrucible: AbilitySpec(
      slot: PassiveAbility, passive: true, targetKind: SelfSpellTarget,
      name: "Rending Scars", icon: "rending_scars", kind: Strike, casting: SelfCast,
      damageKind: PhysicalDamage, damage: 15, durationTicks: ticks(15)
    ),
    MoltenFist: AbilitySpec(
      slot: PrimaryAbility, targetKind: SelfSpellTarget,
      name: "Faultbreaker", icon: "faultbreaker", kind: Strike, casting: SelfCast,
      damageKind: MagicDamage, castTicks: millisecondsToTicks(300),
      cooldownTicks: ticks(6), manaCost: 75, range: referenceDistance(385),
      damage: 90, slowPercent: 25, durationTicks: ticks(4)
    ),
    WingedBoot: AbilitySpec(
      slot: SecondaryAbility, targetKind: SelfSpellTarget,
      name: "Ravager's Tempo", icon: "ravager_tempo", kind: Strike, casting: SelfCast,
      castTicks: millisecondsToTicks(300), cooldownTicks: ticks(10), manaCost: 45,
      bonusPercent: 400, extraTargets: 3, durationTicks: ticks(15)
    ),
    VolcanicEruption: AbilitySpec(
      slot: UltimateAbility, targetKind: SelfSpellTarget,
      name: "Vital Furnace", icon: "vital_furnace", kind: Strike, casting: SelfCast,
      cooldownTicks: ticks(25), bonusPercent: 5, durationTicks: ticks(15)
    ),
    IronChallenge: AbilitySpec(
      slot: PrimaryAbility, name: "Iron Challenge", icon: "iron_challenge",
      targetKind: SelfSpellTarget, kind: Strike, casting: SelfCast,
      castTicks: millisecondsToTicks(300), manaCost: 80, cooldownTicks: ticks(10),
      range: referenceDistance(300), armorBonus: 40, durationTicks: millisecondsToTicks(1500)
    ),
    SearingGrudge: AbilitySpec(
      slot: SecondaryAbility, name: "Searing Grudge", icon: "searing_grudge",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: MeleeCast,
      damageKind: MagicDamage, damage: 15, slowPercent: 8, movePercent: 8,
      castTicks: millisecondsToTicks(300), manaCost: 75, cooldownTicks: ticks(20),
      range: referenceDistance(900), durationTicks: ticks(10)
    ),
    ReprisalWhirl: AbilitySpec(
      slot: PassiveAbility, name: "Reprisal Whirl", icon: "reprisal_whirl", passive: true,
      targetKind: SelfSpellTarget, kind: Strike, casting: SelfCast,
      damageKind: PhysicalDamage, damage: 100, procPercent: 17,
      range: referenceDistance(300), cooldownTicks: millisecondsToTicks(550)
    ),
    SeveringVerdict: AbilitySpec(
      slot: UltimateAbility, name: "Severing Verdict", icon: "severing_verdict",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: MeleeCast,
      damageKind: MagicDamage, damage: 150, bonusPercent: 300,
      castTicks: millisecondsToTicks(300), effectDelayTicks: millisecondsToTicks(250),
      manaCost: 120, cooldownTicks: ticks(75), range: referenceDistance(150),
      movePercent: 25, durationTicks: ticks(6)
    ),
    CausticBolts: AbilitySpec(
      slot: PrimaryAbility, name: "Caustic Bolts", icon: "caustic_bolts", autocast: true,
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: ProjectileCast,
      damageKind: MagicDamage, damage: 10, attackBonus: 1, slowPercent: 10,
      manaCost: 20, cooldownTicks: ticks(4), range: referenceDistance(600),
      projectileSpeed: referenceStep(1200), durationTicks: ticks(2)
    ),
    WitheringVenom: AbilitySpec(
      slot: SecondaryAbility, name: "Withering Venom", icon: "withering_venom", passive: true,
      targetKind: SelfSpellTarget, kind: Strike, casting: SelfCast, damageKind: PhysicalDamage,
      damage: 2, bonusPercent: 40, durationTicks: millisecondsToTicks(350)
    ),
    BarbedScales: AbilitySpec(
      slot: PassiveAbility, name: "Barbed Scales", icon: "barbed_scales", passive: true,
      targetKind: SelfSpellTarget, kind: Strike, casting: SelfCast, damageKind: MagicDamage,
      damage: 10, slowPercent: 10, bonusPercent: 10, durationTicks: ticks(4)
    ),
    VirulentSting: AbilitySpec(
      slot: UltimateAbility, name: "Virulent Sting", icon: "virulent_sting",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: ProjectileCast,
      damageKind: MagicDamage, damage: 60, slowPercent: 40, castTicks: millisecondsToTicks(300),
      manaCost: 125, cooldownTicks: ticks(80), range: referenceDistance(500),
      projectileSpeed: referenceStep(1200), durationTicks: millisecondsToTicks(5100)
    ),
    CircuitSurge: AbilitySpec(
      slot: PrimaryAbility, name: "Circuit Surge", icon: "circuit_surge",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: MeleeCast,
      damageKind: MagicDamage, damage: 85, extraTargets: 4,
      castTicks: millisecondsToTicks(400), effectDelayTicks: millisecondsToTicks(250),
      manaCost: 65, cooldownTicks: millisecondsToTicks(1750), range: referenceDistance(700)
    ),
    SkyfireBolt: AbilitySpec(
      slot: SecondaryAbility, name: "Skyfire Bolt", icon: "skyfire_bolt",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: MeleeCast,
      damageKind: MagicDamage, damage: 100,
      castTicks: millisecondsToTicks(400), effectDelayTicks: millisecondsToTicks(250),
      manaCost: 75, cooldownTicks: ticks(6), range: referenceDistance(700),
      projectileSpeed: referenceStep(9999), controlTicks: millisecondsToTicks(10)
    ),
    Stormfield: AbilitySpec(
      slot: PassiveAbility, name: "Stormfield", icon: "stormfield", passive: true,
      targetKind: SelfSpellTarget, kind: Strike, casting: SelfCast,
      damageKind: MagicDamage, bonusPercent: 5, range: referenceDistance(1025)
    ),
    TempestReckoning: AbilitySpec(
      slot: UltimateAbility, name: "Tempest Reckoning", icon: "tempest_reckoning",
      targetKind: SelfSpellTarget, kind: Strike, casting: SelfCast,
      damageKind: MagicDamage, damage: 225,
      castTicks: millisecondsToTicks(400), effectDelayTicks: millisecondsToTicks(250),
      manaCost: 225, cooldownTicks: ticks(90)
    ),
    GlacialBloom: AbilitySpec(
      slot: PrimaryAbility, name: "Glacial Bloom", icon: "glacial_bloom",
      targetKind: PointSpellTarget, kind: Strike, casting: AreaCast,
      damageKind: MagicDamage, damage: 100, slowPercent: 30,
      castTicks: millisecondsToTicks(300), manaCost: 100, cooldownTicks: ticks(15),
      range: referenceDistance(700), durationTicks: millisecondsToTicks(3500)
    ),
    RimePrison: AbilitySpec(
      slot: SecondaryAbility, name: "Rime Prison", icon: "rime_prison",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: MeleeCast,
      damageKind: MagicDamage, damage: 70, castTicks: millisecondsToTicks(300),
      manaCost: 115, cooldownTicks: ticks(10), range: referenceDistance(500),
      durationTicks: millisecondsToTicks(1500)
    ),
    Winterwell: AbilitySpec(
      slot: PassiveAbility, name: "Winterwell", icon: "winterwell", passive: true,
      targetKind: SelfSpellTarget, kind: Strike, casting: SelfCast,
      bonusPercent: 100, range: referenceDistance(99999), durationTicks: ticks(2) # GotA aura-linger adapter.
    ),
    Shatterstorm: AbilitySpec(
      slot: UltimateAbility, name: "Shatterstorm", icon: "shatterstorm",
      targetKind: SelfSpellTarget, kind: Strike, casting: SelfCast,
      damageKind: MagicDamage, damage: 105, slowPercent: 30,
      castTicks: millisecondsToTicks(300), manaCost: 200, cooldownTicks: ticks(150),
      range: referenceDistance(710), durationTicks: ticks(7)
    ),
    Riftspikes: AbilitySpec(
      slot: PrimaryAbility, name: "Riftspikes", icon: "riftspikes",
      targetKind: PointSpellTarget, kind: Strike, casting: AreaCast,
      damageKind: MagicDamage, damage: 60, castTicks: millisecondsToTicks(300),
      manaCost: 100, cooldownTicks: ticks(12), range: referenceDistance(500),
      controlTicks: millisecondsToTicks(500), durationTicks: millisecondsToTicks(520)
    ),
    CritterCurse: AbilitySpec(
      slot: SecondaryAbility, name: "Critter Curse", icon: "critter_curse",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: MeleeCast,
      castTicks: millisecondsToTicks(300), manaCost: 125, cooldownTicks: ticks(15),
      range: referenceDistance(500), durationTicks: millisecondsToTicks(1750)
    ),
    AetherLeech: AbilitySpec(
      slot: PassiveAbility, name: "Aether Leech", icon: "aether_leech",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: MeleeCast,
      castTicks: millisecondsToTicks(300), manaCost: 10, cooldownTicks: ticks(20),
      range: referenceDistance(850), durationTicks: ticks(4), bonusPercent: 20
    ),
    SoulRupture: AbilitySpec(
      slot: UltimateAbility, name: "Soul Rupture", icon: "soul_rupture",
      targetKind: EnemyUnitSpellTarget, kind: Strike, casting: MeleeCast,
      damageKind: MagicDamage, damage: 600, castTicks: millisecondsToTicks(300),
      effectDelayTicks: millisecondsToTicks(250), manaCost: 200,
      cooldownTicks: ticks(160), range: referenceDistance(900)
    )
  ]
  ItemSpecs*: array[Item, ItemSpec] = [
    ItemSpec(),
    ItemSpec(name: "Dew Balm", icon: "dew_balm",
      kind: Consumable, cost: 100, heal: 400, recoveryTicks: ticks(10)),
    ItemSpec(name: "Bud Band", icon: "bud_band",
      kind: Equipment, cost: 350, healthRegen: 2),
    ItemSpec(name: "Deepglass", icon: "deepglass",
      kind: Equipment, cost: 875, manaRegenPercent: 100),
    ItemSpec(name: "Sun Sprig", icon: "sun_sprig",
      kind: Equipment, cost: 53, strength: 1, agility: 1, intellect: 1),
    ItemSpec(name: "Copperweave", icon: "copperweave",
      kind: Equipment, cost: 550, armor: 5),
    ItemSpec(name: "Glacier Shell", icon: "glacier_shell",
      kind: Equipment, cost: 1400, armor: 10),
    ItemSpec(name: "Spark Grip", icon: "spark_grip",
      kind: Equipment, cost: 500, attackSpeed: 15),
    ItemSpec(name: "Gale Spurs", icon: "gale_spurs",
      kind: Equipment, cost: 450, movePerTick: referenceStep(50)),
    ItemSpec(name: "Heartfruit", icon: "heartfruit",
      kind: Equipment, cost: 1100, maxHp: 250),
    ItemSpec(name: "Moonwell Urn", icon: "moonwell_urn",
      kind: Equipment, cost: 1000, maxMana: 250),
    ItemSpec(name: "Twin Fangs", icon: "twin_fangs",
      kind: Equipment, cost: 450, damage: 9),
    ItemSpec(name: "Inkwing", icon: "inkwing",
      kind: Equipment, cost: 450, intellect: 6),
    ItemSpec(name: "Ember Sash", icon: "ember_sash",
      kind: Equipment, cost: 450, strength: 6),
    ItemSpec(name: "Leafstep", icon: "leafstep",
      kind: Equipment, cost: 450, agility: 6),
    ItemSpec(name: "Orchard Seal", icon: "orchard_seal",
      kind: Equipment, cost: 875, healthRegen: 5),
    ItemSpec(name: "Briar Crown", icon: "briar_crown",
      kind: Equipment, cost: 950, armor: 5, healthRegen: 3),
    ItemSpec(name: "Everflame", icon: "everflame",
      kind: Equipment, cost: 1750, healthRegen: 5, manaRegenPercent: 125, damage: 10),
    ItemSpec(name: "Rift Cleaver", icon: "rift_cleaver",
      kind: Equipment, cost: 2400, damage: 46),
    ItemSpec(name: "Frenzy Wheel", icon: "frenzy_wheel",
      kind: Equipment, cost: 2100, attackSpeed: 55),
    ItemSpec(name: "Prism Striders", icon: "prism_striders",
      kind: Equipment, cost: 1400, movePerTick: referenceStep(55), attackSpeed: 30),
    ItemSpec(name: "Hearth Map", icon: "hearth_map",
      kind: Consumable, cost: 135, channelTicks: PortalChannelTicks, cooldownTicks: PortalCooldownTicks),
    ItemSpec(name: "Mist Phial", icon: "mist_phial",
      kind: Consumable, cost: 50, restore: 100, recoveryTicks: ticks(30)),
    ItemSpec(name: "Dawn Vessel", icon: "dawn_vessel",
      kind: Equipment, cost: 1200, maxHp: 200, maxMana: 150),
    ItemSpec(name: "Tidewalkers", icon: "tidewalkers",
      kind: Equipment, cost: 1450,
      movePerTick: referenceStep(60), maxMana: 250, cooldownTicks: ticks(55)),
    ItemSpec(name: "Star Crucible", icon: "star_crucible",
      kind: Equipment, cost: 3300,
      maxHp: 450,
      maxMana: 400, healthRegen: 4, manaRegenPercent: 100),
    ItemSpec(name: "Watch Ward", icon: "amethyst_wand", kind: Consumable, cost: 150),
    ItemSpec(name: "Reveal Ward", icon: "sapphire_ring", kind: Consumable, cost: 200),
    ItemSpec(name: "River Flask", icon: "mana_potion", kind: Equipment, cost: 600),
    ItemSpec(name: "Veil Pearl", icon: "abyssal_pearl",
      kind: Equipment, cost: 1000, damage: 28, cooldownTicks: ticks(80))
  ]

const
  # Priority follows the normal shop recipe scan.
  Recipes* = [
    (product: PrismStriders, parts: [GaleSpurs, Leafstep, SparkGrip]),
    (product: PrismStriders, parts: [GaleSpurs, EmberSash, SparkGrip]),
    (product: PrismStriders, parts: [GaleSpurs, Inkwing, SparkGrip]),
    (product: Everflame, parts: [OrchardSeal, Deepglass, NoItem]),
    (product: StarCrucible, parts: [DawnVessel, MoonwellUrn, Heartfruit]),
    (product: Tidewalkers, parts: [GaleSpurs, MoonwellUrn, NoItem])
  ]
  ArtifactItems* = [PrismStriders, Tidewalkers, Everflame, StarCrucible]
  ShopItems* = block:
    var catalog: array[Item.high.ord, Item]
    for item in DewBalm .. Item.high:
      catalog[item.ord - 1] = item
    catalog

proc heroClassForTeam*(team, slot: int): HeroClass =
  ## Assigns one of five stable class identities to a team's local slot.
  if team == 0:
    RedHeroClasses[slot mod HeroClassesPerTeam]
  else:
    BlueHeroClasses[slot mod HeroClassesPerTeam]

proc heroSpec*(class: HeroClass): HeroSpec =
  ## Returns the immutable integer tuning for one hero class.
  HeroSpecs[class]

proc heroRole*(class: HeroClass): HeroRole {.raises: [].} =
  ## Groups heroes into the five complementary draft roles.
  case class
  of VanguardKnight, DeathKnight, IronGuardian: Frontline
  of Ranger, Crossbowman, VenomArcher: Carry
  of Arcanist, FrostRegent, Stormcaller, Hexcaster: Mage
  of DruidWarden, Warlock, FrostWarden: Support
  of DemonHunter, Berserker: Fighter

proc abilitySpec*(ability: Ability): AbilitySpec =
  ## Returns casting, charge, effect and shape tuning for one ability.
  result = BaseAbilitySpecs[ability]
  if ability in {Riftspikes,CritterCurse,AetherLeech,SoulRupture}:
    result.charges=1
    result.rechargeTicks=result.cooldownTicks
    result.area=FxArea(shape:CircleFootprint,radius:referenceDistance(150),height:120000)
    result.effect=SphereShape
    return
  if ability in {GlacialBloom,RimePrison,Winterwell,Shatterstorm}:
    result.charges=if result.passive:0 else:1
    result.rechargeTicks=result.cooldownTicks
    result.area=FxArea(shape:CircleFootprint,radius:referenceDistance(if ability==GlacialBloom:400 else:255),height:120000)
    result.effect=SphereShape
    return
  if ability in {CircuitSurge,SkyfireBolt,Stormfield,TempestReckoning}:
    result.charges=if result.passive:0 else:1
    result.rechargeTicks=result.cooldownTicks
    result.area=FxArea(shape:CircleFootprint,radius:referenceDistance(500),height:120000)
    result.effect=SphereShape
    return
  if ability in {CausticBolts,WitheringVenom,BarbedScales,VirulentSting}:
    result.charges=if result.passive:0 else:1
    result.rechargeTicks=result.cooldownTicks
    result.area=FxArea(shape:CircleFootprint,radius:referenceDistance(128),height:120000)
    result.effect=SphereShape
    return
  if ability in {IronChallenge,SearingGrudge,ReprisalWhirl,SeveringVerdict}:
    result.charges=if result.passive:0 else:1
    result.rechargeTicks=result.cooldownTicks
    result.area=FxArea(shape:CircleFootprint,radius:result.range,height:120000)
    result.effect=AoeCircleShape
    return
  if ability in {RageCrucible,MoltenFist,WingedBoot,VolcanicEruption}:
    result.charges=if result.passive:0 else:1
    result.rechargeTicks=result.cooldownTicks
    result.area=FxArea(shape:CircleFootprint,radius:result.range,height:120000)
    result.effect=AoeCircleShape
    return
  if ability in {ShadowCloak,VoidBlade,GaleSlash,ShadowComet}:
    result.charges = if result.passive:0 else:1
    result.rechargeTicks=result.cooldownTicks
    result.area=FxArea(shape:CircleFootprint,radius:referenceDistance(128),height:120000)
    result.effect=SphereShape
    return
  if ability in {AetherSiphon,MothHex,DreadTotem,VoidPortal}:
    result.charges = 1
    result.rechargeTicks = result.cooldownTicks
    result.area = FxArea(shape:CircleFootprint,
      radius:referenceDistance(if ability==VoidPortal:600 else:210),height:120000)
    result.effect = AoeCircleShape
    return
  if ability in {NatureTalisman, HealingBloom, KindredWisps, GolemSeed}:
    result.charges = if result.passive: 0 else: 1
    result.rechargeTicks = result.cooldownTicks
    result.area = FxArea(shape: CircleFootprint,
      radius: referenceDistance(if ability == HealingBloom: 250 else: 600),height:120000)
    result.effect = AoeCircleShape
    return
  if ability in {ManaCrystal, FrostLance, MeteorStrike, ArcaneMeteor}:
    result.charges = if result.passive: 0 else: 1
    result.rechargeTicks = result.cooldownTicks
    result.area = FxArea(shape: CircleFootprint, radius: referenceDistance(225), height: 120000)
    result.effect = AoeCircleShape
    return
  if ability in {SiegeScarab, LodestoneSurge, FinalMeasure, ClockworkCharge}:
    result.charges = if result.passive: 0 else: 1
    result.rechargeTicks = result.cooldownTicks
    result.area = FxArea(shape: CircleFootprint, radius: referenceDistance(425), height: 120000)
    result.effect = AoeCircleShape
    return
  if ability in {DragonSight, VerdantArrow, RicochetDisc, StormEagle}:
    result.charges = if result.passive: 0 else: 1
    result.rechargeTicks = result.cooldownTicks
    result.area = FxArea(shape: CircleFootprint, radius: referenceDistance(300), height: 120000)
    result.effect = AoeCircleShape
    return
  if ability in {SanguineChalice, AfterlightSickle, WitheringIdol, DarkEclipse}:
    result.charges = if result.passive: 0 else: 1
    result.rechargeTicks = result.cooldownTicks
    let radius = if ability == WitheringIdol: 700'i32 elif ability == AfterlightSickle: 40'i32 else: 128'i32
    result.area = FxArea(shape: CircleFootprint, radius: referenceDistance(radius), height: 120000)
    result.effect = if ability == AfterlightSickle: SphereShape else: AoeCircleShape
    return
  if ability in {LionGuard, FirebrandSword, InfernoAegis, BlazingBlade}:
    result.charges = if result.passive: 0 else: 1
    result.rechargeTicks = result.cooldownTicks
    result.area = FxArea(shape: CircleFootprint,
      radius: referenceDistance(if ability == FirebrandSword: 280 else: 925), height: 120000)
    result.effect = AoeCircleShape
    return
  if ability in {IceSpear, FrostSigil, BoneMarionette, BoundVoid}:
    result.charges = 1
    result.rechargeTicks = result.cooldownTicks
    result.area = FxArea(shape: CircleFootprint, radius: referenceDistance(200), height: 120000)
    result.effect = AoeCircleShape
    return
  result.charges = 1
  result.rechargeTicks = result.cooldownTicks
  result.area = FxArea(
    shape: CircleFootprint, radius: 90_000, width: 60_000,
    length: result.range, height: 120_000, angle: 90
  )
  result.effect = AoeCircleShape
  if result.kind != Strike:
    result.casting = SelfCast
  elif result.range <= 110_000:
    result.casting = MeleeCast
  else:
    result.casting = ProjectileCast
    result.projectileSpeed = legacyStep(45_000)
  case ability
  of FirebrandSword, VerdantArrow, FrostLance, VoidBlade,
    AfterlightSickle, SiegeScarab, IceSpear, MothHex, MoltenFist:
      result.charges = 3
      result.cooldownTicks = ticks(2)
      result.rechargeTicks = ticks(12)
  else:
    discard
  case ability
  of FirebrandSword, AfterlightSickle:
    result.casting = MeleeCast
    result.projectileSpeed = legacyStep(0)
  of MothHex, DreadTotem:
    result.casting = ProjectileCast
    result.projectileSpeed = legacyStep(45_000)
    if ability == DreadTotem:
      result.castTicks = legacyTicks(18)
  of BlazingBlade, GaleSlash:
    result.casting = AreaCast
    result.fromCaster = true
    result.effect = if ability == GaleSlash: AoeConeShape else: ArcShape
    result.area.shape = SectorFootprint
    result.area.radius = result.range
    result.area.angle = 120
    result.castTicks = legacyTicks(6)
  of StormEagle, ClockworkCharge:
    result.casting = AreaCast
    result.fromCaster = true
    result.effect =
      if ability == StormEagle: AoeLineShape else: AoeCapsuleShape
    result.area.shape =
      if ability == StormEagle: LineFootprint else: CapsuleFootprint
    result.area.width = 90_000
    result.castTicks = legacyTicks(24)
  of LodestoneSurge, WingedBoot:
    result.casting = AreaCast
    result.fromCaster = true
    result.effect = AoeConeShape
    result.area.shape = SectorFootprint
    result.area.radius = result.range
    result.castTicks = legacyTicks(12)
  of InfernoAegis, DarkEclipse:
    result.casting = AreaCast
    result.fromCaster = true
    result.effect = RingShape
    result.area.shape = RingFootprint
    result.area.radius = 140_000
    result.area.innerRadius = 40_000
    if ability == InfernoAegis:
      result.effect = AoeCircleShape
      result.area.shape = CircleFootprint
      result.area.innerRadius = 0
    result.castTicks = legacyTicks(12)
  of MeteorStrike, ArcaneMeteor, VolcanicEruption:
    result.casting = AreaCast
    result.area.radius = if ability == ArcaneMeteor: 180_000 else: 120_000
    result.castTicks =
      case ability
      of ArcaneMeteor: legacyTicks(36)
      of MeteorStrike: legacyTicks(24)
      else: legacyTicks(24)
  of HealingBloom, KindredWisps:
    result.casting = AreaCast
    result.range = 360_000
    result.area.radius = if ability == HealingBloom: 120_000 else: 150_000
    result.effect =
      if ability == HealingBloom:
        AoeCircleShape
      else:
        SphereShape
    result.castTicks = legacyTicks(12)
  of RicochetDisc, GolemSeed, WitheringIdol, BoneMarionette,
    BoundVoid, VoidPortal:
      result.casting = AreaCast
      result.area.radius = 120_000
      result.castTicks = legacyTicks(24)
      case ability
      of RicochetDisc:
        result.effect = DiscShape
      of GolemSeed:
        result.effect = CylinderShape
      of WitheringIdol:
        result.effect = AoeCircleShape
      of BoneMarionette:
        result.effect = HemisphereShape
      of BoundVoid:
        result.effect = TorusShape
        result.area.shape = RingFootprint
        result.area.innerRadius = 40_000
      of VoidPortal:
        result.effect = HelixShape
        result.area.shape = RingFootprint
        result.area.innerRadius = 40_000
      else:
        discard
  else:
    discard
  if ability == MoltenFist:
    result.manaCost = 0
  if result.casting == AreaCast:
    result.projectileSpeed = legacyStep(0)
    if result.range == 0:
      result.range = if result.fromCaster: result.area.radius else: 240_000

proc heroAbility*(class: HeroClass, slot: HeroAbilitySlot): Ability =
  ## Returns the ability bound to one class slot.
  class.heroSpec.abilities[slot]

proc canTarget*(spec: AbilitySpec, allied: bool): bool {.raises: [].} =
  ## Returns whether a spell can affect an ally or an enemy.
  if spec.targetKind in {OtherUnitSpellTarget,AnyUnitSpellTarget}: return true
  if spec.targetKind != LegacySpellTarget:
    return allied == (spec.targetKind in {AlliedUnitSpellTarget, AlliedCreepSpellTarget, SelfSpellTarget, AlliedHeroSpellTarget})
  if allied:
    spec.heal > 0 or spec.restore > 0
  else:
    spec.damage > 0

proc abilityMaxLevel*(slot: HeroAbilitySlot): int32 =
  ## Returns the number of learnable ranks for an ability slot.
  if slot == UltimateAbility: 3 else: 4

proc attributeRequiredLevel*(rank:int32):int32 =
  if rank<1 or rank>AttributeTrainingMaxRank:0 else:rank*2-1

proc abilityRequiredLevel*(slot: HeroAbilitySlot, rank: int32): int32 =
  ## Returns the hero level needed to learn a rank, or zero for invalid ranks.
  if rank < 1 or rank > slot.abilityMaxLevel:
    return 0
  if slot == UltimateAbility: 6 + (rank - 1) * 5 else: rank * 2 - 1

proc abilityRequiredLevel*(ability: Ability, rank: int32): int32 =
  ability.abilitySpec.slot.abilityRequiredLevel(rank)

proc abilitySpec*(ability: Ability, rank: int32, heroLevel = 1): AbilitySpec =
  ## Selects the learned rank; ordinary effects do not scale with hero level.
  result = ability.abilitySpec
  if ability in {Riftspikes,CritterCurse,AetherLeech,SoulRupture}:
    let r=clamp(rank,1'i32,result.slot.abilityMaxLevel)-1
    case ability
    of Riftspikes:
      result.damage=[60'i32,130,200,260][r]
      result.manaCost=[100'i32,120,145,170][r]
      result.controlTicks=millisecondsToTicks(500+500*r)
    of CritterCurse:
      result.manaCost=125+25*r
      result.durationTicks=millisecondsToTicks(1750+750*r)
    of AetherLeech:
      result.bonusPercent=[20'i32,40,60,120][r] # Mana per second, not a percentage.
      result.cooldownTicks=ticks(20-5*r)
    of SoulRupture:
      result.damage=600+125*r
      result.manaCost=[200'i32,420,650][r]
      result.cooldownTicks=ticks(160-60*r)
    else:discard
    result.rechargeTicks=result.cooldownTicks
    if rank<=0:
      result.charges=0
      result.damage=0
      result.bonusPercent=0
    return
  if ability in {GlacialBloom,RimePrison,Winterwell,Shatterstorm}:
    let r=clamp(rank,1'i32,result.slot.abilityMaxLevel)-1
    case ability
    of GlacialBloom:
      result.damage=100+50*r
      result.manaCost=100+20*r
      result.durationTicks=millisecondsToTicks(3500+500*r)
    of RimePrison:
      result.manaCost=[115'i32,125,140,150][r]
      result.durationTicks=millisecondsToTicks(1500+500*r)
    of Winterwell:result.bonusPercent=100+50*r # Hundredths of mana per second.
    of Shatterstorm:
      result.damage=[105'i32,170,250][r]
      result.manaCost=200+200*r
      result.cooldownTicks=ticks(150-30*r)
    else:discard
    result.rechargeTicks=result.cooldownTicks
    if rank<=0:
      result.charges=0
      result.damage=0
      result.bonusPercent=0
    return
  if ability in {CircuitSurge,SkyfireBolt,Stormfield,TempestReckoning}:
    let r=clamp(rank,1'i32,result.slot.abilityMaxLevel)-1
    case ability
    of CircuitSurge:
      result.damage=[85'i32,100,115,145][r]
      result.extraTargets=[4'i32,6,8,14][r]
      result.manaCost=65+5*r
    of SkyfireBolt:
      result.damage=[100'i32,175,275,350][r]
      result.manaCost=75+20*r
    of Stormfield:result.bonusPercent=5+2*r
    of TempestReckoning:
      result.damage=225+125*r
      result.manaCost=[225'i32,325,450][r]
    else:discard
    if rank<=0:
      result.charges=0
      result.damage=0
      result.bonusPercent=0
    return
  if ability in {CausticBolts,WitheringVenom,BarbedScales,VirulentSting}:
    let r=clamp(rank,1'i32,result.slot.abilityMaxLevel)-1
    case ability
    of CausticBolts:
      result.damage=10+6*r
      result.slowPercent=10+10*r
      result.cooldownTicks=ticks([4'i32,3,0,0][r])
    of WitheringVenom:
      result.damage=(5*(r+1)) div 2
      result.bonusPercent=40*(r+1)
    of BarbedScales:
      result.damage=10+5*r
      result.slowPercent=10+5*r
      result.bonusPercent=10+5*r
    of VirulentSting:
      result.damage=[60'i32,100,145][r]
      result.slowPercent=[40'i32,60,80][r]
      result.manaCost=[125'i32,175,250][r]
      result.cooldownTicks=ticks([80'i32,50,30][r])
    else:discard
    result.rechargeTicks=result.cooldownTicks
    if rank<=0:
      result.charges=0
      result.damage=0
      result.bonusPercent=0
      result.slowPercent=0
    return
  if ability in {IronChallenge,SearingGrudge,ReprisalWhirl,SeveringVerdict}:
    let r=clamp(rank,1'i32,result.slot.abilityMaxLevel)-1
    case ability
    of IronChallenge:
      result.manaCost=80+10*r
      result.durationTicks=millisecondsToTicks(1500+500*r)
    of SearingGrudge:
      result.damage=15+6*r
      result.manaCost=75+10*r
      result.cooldownTicks=ticks(20-5*r)
      result.durationTicks=ticks(10+3*r)
    of ReprisalWhirl:
      result.damage=100+35*r
      result.cooldownTicks=millisecondsToTicks(550-50*r)
    of SeveringVerdict:
      result.damage=[150'i32,250,300][r]
      result.bonusPercent=[300'i32,450,625][r] # HP threshold, not a multiplier.
      result.manaCost=120+40*r
      result.cooldownTicks=ticks(75-10*r)
    else:discard
    result.rechargeTicks=result.cooldownTicks
    if rank<=0:
      result.charges=0
      result.damage=0
      result.bonusPercent=0
    return
  if ability in {RageCrucible,MoltenFist,WingedBoot,VolcanicEruption}:
    let r=clamp(rank,1'i32,result.slot.abilityMaxLevel)-1
    case ability
    of RageCrucible:result.damage=15+5*r
    of MoltenFist:
      result.damage=90+50*r
      result.slowPercent=25+10*r
    of WingedBoot:
      result.manaCost=45+10*r
      result.extraTargets=3+r
    of VolcanicEruption:result.bonusPercent=5+r
    else:discard
    result.rechargeTicks=result.cooldownTicks
    if rank<=0:
      result.charges=0
      result.damage=0
      result.bonusPercent=0
      result.slowPercent=0
      result.extraTargets=0
    return
  if ability in {ShadowCloak,VoidBlade,GaleSlash,ShadowComet}:
    let r=clamp(rank,1'i32,result.slot.abilityMaxLevel)-1
    case ability
    of ShadowCloak:result.bonusPercent=[20'i32,25,30,40][r]
    of VoidBlade:
      result.damage=50*(r+1)
      result.manaCost=30-5*r
      result.durationTicks=ticks(r+1)
    of GaleSlash:result.cooldownTicks=ticks(14-3*r)
    of ShadowComet:result.bonusPercent=250+100*r
    else:discard
    result.rechargeTicks=result.cooldownTicks
    if rank<=0:
      result.charges=0
      result.damage=0
      result.bonusPercent=0
    return
  if ability in {AetherSiphon,MothHex,DreadTotem,VoidPortal}:
    let r=clamp(rank,1'i32,result.slot.abilityMaxLevel)-1
    case ability
    of AetherSiphon:
      result.damage=80+20*r
      result.heal=result.damage
      result.extraTargets=3+r
      result.cooldownTicks=ticks(12-2*r)
      result.manaCost=80+10*r
    of MothHex:
      result.damage=8*(r+1)
      result.cooldownTicks=ticks([15'i32,13,11,7][r])
      result.manaCost=100+15*r
      result.durationTicks=ticks(if r==0:8 elif r==1:9 else:10)
    of DreadTotem:
      result.cooldownTicks=ticks(60-15*r)
      result.manaCost=140-10*r
      result.range=referenceDistance(550+150*r)
    of VoidPortal: result.durationTicks=ticks(12+6*r)
    else:discard
    result.rechargeTicks=result.cooldownTicks
    if rank<=0:
      result.charges=0
      result.heal=0
      result.damage=0
      result.bonusPercent=0
    return
  if ability in {NatureTalisman, HealingBloom, KindredWisps, GolemSeed}:
    let r = clamp(rank,1'i32,result.slot.abilityMaxLevel) - 1
    case ability
    of NatureTalisman:
      result.slowPercent = 7 * (r + 1)
      result.bonusPercent = result.slowPercent
    of HealingBloom:
      result.heal = 90 * (r + 1)
      result.damage = result.heal
      result.manaCost = 100 + 20 * r
    of KindredWisps: result.durationTicks = ticks(6 + 2 * r)
    of GolemSeed:
      result.durationTicks = ticks(5 + r)
      result.manaCost = [125'i32,175,250][r]
    else: discard
    if rank <= 0:
      result.charges = 0
      result.heal = 0
      result.damage = 0
      result.slowPercent = 0
      result.bonusPercent = 0
    return
  if ability in {ManaCrystal, FrostLance, MeteorStrike, ArcaneMeteor}:
    let r = clamp(rank, 1'i32, result.slot.abilityMaxLevel) - 1
    case ability
    of ManaCrystal:
      result.bonusPercent = 40 + 15 * r
      result.movePercent = 4 + r
    of FrostLance:
      result.damage = [100'i32, 170, 230, 280][r]
      result.manaCost = [90'i32, 105, 125, 140][r]
    of MeteorStrike:
      result.damage = [90'i32, 150, 210, 280][r]
      result.manaCost = [90'i32, 100, 110, 125][r]
    of ArcaneMeteor:
      result.damage = [450'i32, 675, 950][r]
      result.manaCost = [280'i32, 420, 680][r]
      result.cooldownTicks = ticks(70 - 10 * r)
    else: discard
    result.rechargeTicks = result.cooldownTicks
    if rank <= 0:
      result.charges = 0
      result.damage = 0
      result.bonusPercent = 0
      result.movePercent = 0
    return
  if ability in {SiegeScarab, LodestoneSurge, FinalMeasure, ClockworkCharge}:
    let r = clamp(rank, 1'i32, result.slot.abilityMaxLevel) - 1
    case ability
    of SiegeScarab:
      result.damage = 12 * (r + 1)
      result.slowPercent = 15 + 5 * r
    of LodestoneSurge: result.damage = 15 + 25 * r
    of FinalMeasure:
      result.range = referenceDistance(75 * (r + 1))
      result.rangeBonusUnits = 75 * (r + 1)
    of ClockworkCharge:
      result.damage = 355 + 150 * r
      result.manaCost = 175 + 100 * r
      result.cooldownTicks = ticks(20 - 5 * r)
      result.castTicks = millisecondsToTicks([2000'i32, 1950, 1800][r])
      result.range = referenceDistance(2000 + 500 * r)
    else: discard
    result.rechargeTicks = result.cooldownTicks
    if rank <= 0:
      result.charges = 0
      result.damage = 0
      result.bonusPercent = 0
      result.slowPercent = 0
      if ability == FinalMeasure:
        result.range = 0
        result.rangeBonusUnits = 0
    return
  if ability in {DragonSight, VerdantArrow, RicochetDisc, StormEagle}:
    let r = clamp(rank, 1'i32, result.slot.abilityMaxLevel) - 1
    case ability
    of DragonSight: result.bonusPercent = 16 + r * 4
    of VerdantArrow: result.slowPercent = [11'i32, 24, 37, 60][r]
    of RicochetDisc:
      result.controlTicks = ticks(3 + r)
      result.durationTicks = result.controlTicks
    of StormEagle: result.agilityBonus = 40 + r * 20
    else: discard
    if rank <= 0:
      result.charges = 0
      result.slowPercent = 0
      result.controlTicks = 0
      result.bonusPercent = 0
      result.agilityBonus = 0
    return
  if ability in {SanguineChalice, AfterlightSickle, WitheringIdol, DarkEclipse}:
    let r = clamp(rank, 1'i32, result.slot.abilityMaxLevel) - 1
    case ability
    of SanguineChalice: result.bonusPercent = (r + 1) * 10
    of AfterlightSickle:
      result.damage = 100 + r * 50
      result.heal = result.damage
      result.selfDamage = 50 + r * 25
    of WitheringIdol:
      result.damage = 110 + r * 30
      result.manaCost = 100 + r * 5
      result.cooldownTicks = ticks(12 - r * 2)
    of DarkEclipse:
      result.durationTicks = ticks(3 + r)
      result.cooldownTicks = ticks(60 - r * 10)
    else: discard
    result.rechargeTicks = result.cooldownTicks
    if rank <= 0:
      result.damage = 0
      result.heal = 0
      result.selfDamage = 0
      result.bonusPercent = 0
      result.charges = 0
    return
  if ability in {LionGuard, FirebrandSword, InfernoAegis, BlazingBlade}:
    let r = clamp(rank, 1'i32, result.slot.abilityMaxLevel) - 1
    case ability
    of LionGuard: result.bonusPercent = [20'i32, 35, 50, 65][r]
    of FirebrandSword: result.damage = [100'i32, 175, 250, 325][r]
    of InfernoAegis:
      result.armorBonus = [4'i32, 8, 12, 16][r]
      result.cooldownTicks = ticks([36'i32, 30, 24, 18][r])
    of BlazingBlade:
      result.bonusPercent = [100'i32, 150, 200][r]
      result.manaCost = [100'i32, 150, 200][r]
    else: discard
    result.rechargeTicks = result.cooldownTicks
    if rank <= 0:
      result.damage = 0
      result.bonusPercent = 0
      result.charges = 0
      result.controlTicks = 0
    return
  if ability in {IceSpear, FrostSigil, BoneMarionette, BoundVoid}:
    let r = clamp(rank, 1'i32, result.slot.abilityMaxLevel) - 1
    case ability
    of IceSpear:
      result.damage = [125'i32, 200, 275, 350][r]
      result.manaCost = [125'i32, 150, 170, 190][r]
    of BoneMarionette:
      result.cooldownTicks = ticks([35'i32, 30, 25, 20][r])
    of BoundVoid:
      result.damage = [280'i32, 370, 460][r]
      result.manaCost = [200'i32, 325, 500][r]
      result.cooldownTicks = ticks([145'i32, 115, 60][r])
    else: discard
    result.rechargeTicks = result.cooldownTicks
    if rank <= 0:
      result.damage = 0
      result.charges = 0
    return
  let
    level = clamp(rank, 0'i32, result.slot.abilityMaxLevel)
    scale = if level == 0: 0'i32 else: level + 1
  if result.damageRanks[0] > 0:
    result.damage =
      if level == 0:
        0
      else:
        result.damageRanks[level - 1]
  else:
    result.damage = result.damage * scale div 2
  result.heal = result.heal * scale div 2
  result.restore = result.restore * scale div 2
  # Normal spell output depends on learned rank. Hero level supplies skill
  # points and attributes, not a blanket spell/heal/mana amplification factor.
  discard heroLevel
  if level == 0:
    result.charges = 0
    result.controlTicks = legacyTicks(0)

const AbilityIconKeys = block:
  var keys: array[Ability, string]
  for ability in Ability:
    keys[ability] = "ability_" & ability.abilitySpec.icon
  keys

proc abilityIconKey*(ability: Ability): string =
  ## Returns the atlas name without constructing it during drawing.
  AbilityIconKeys[ability]

proc itemSpec*(item: Item): ItemSpec =
  ## Returns the immutable shop tuning for one item.
  ItemSpecs[item]

proc hasItemAction*(item: Item): bool =
  item != NoItem and (item.itemSpec.kind == Consumable or
    item in {PrismStriders, Tidewalkers, RiverFlask, VeilPearl})

proc attributeLabel*(attribute: PrimaryAttribute): string =
  case attribute
  of StrengthAttribute: "STR"
  of IntellectAttribute: "INT"
  of AgilityAttribute: "AGI"

proc itemFromId*(id: int32): Item =
  ## Maps a BASIC item id onto the shop catalog.
  if id <= 0 or id > int32(Item.high.ord):
    NoItem
  else:
    Item(id)

const ItemIconKeys = block:
  var keys: array[Item, string]
  for item in Item:
    if item != NoItem:
      keys[item] = "item_" & $item
  keys

proc itemIconKey*(item: Item): string =
  ## Returns the atlas name without constructing it during drawing.
  ItemIconKeys[item]

proc heroLevelCap*(class: HeroClass): int =
  discard class
  HeroMaxLevel

proc referenceAttribute*(base, growth: int32, level: int): int32 =
  base + growth * int32(clamp(level, 1, HeroMaxLevel) - 1)

proc heroAgility*(class: HeroClass, level: int): int32 =
  let r = class.heroSpec.reference
  referenceAttribute(r.agility, r.agilityGrowth, level) div 100 * 100

proc heroPrimaryAttribute*(class: HeroClass, level: int): int32 =
  let r = class.heroSpec.reference
  case r.primary
  of StrengthAttribute: referenceAttribute(r.strength, r.strengthGrowth, level) div 100
  of AgilityAttribute: referenceAttribute(r.agility, r.agilityGrowth, level) div 100
  of IntellectAttribute: referenceAttribute(r.intelligence, r.intelligenceGrowth, level) div 100

proc heroArmorHundredths*(class: HeroClass, level: int): int32 =
  if class.heroSpec.reference.enabled:
    class.heroSpec.reference.baseArmorHundredths - 100 + class.heroAgility(level) * 14 div 100
  else: 0

proc heroMaxHp*(class: HeroClass, level: int): int32 =
  ## Returns class hit points using its declared deterministic growth curve.
  let
    spec = class.heroSpec
    level = clamp(level, 1, class.heroLevelCap)
  if spec.reference.enabled:
    return 150 + referenceAttribute(spec.reference.strength,
      spec.reference.strengthGrowth, level) div 100 * 19
  case spec.healthGrowth
  of SteadyGrowth:
    spec.baseHitPoints + int32(level - 1) * spec.hitPointsPerLevel
  of DelayedGrowth:
    let anchorLevel = min(level, LegacyHeroMaxLevel)
    spec.baseHitPoints + int32(LegacyHeroMaxLevel - 1) *
      spec.hitPointsPerLevel * CarryHealthGrowth[anchorLevel - 1] div 10_000 +
      int32(max(0, level - LegacyHeroMaxLevel)) * spec.hitPointsPerLevel

proc heroMaxMana*(class: HeroClass, level: int): int32 =
  ## Interpolates maximum mana between the first and final hero levels.
  let spec = class.heroSpec
  if spec.reference.enabled:
    return referenceAttribute(spec.reference.intelligence,
      spec.reference.intelligenceGrowth, level) div 100 * 13
  spec.baseMana + int32(clamp(level, 1, HeroMaxLevel) - 1) *
    (spec.maxLevelMana - spec.baseMana) div int32(LegacyHeroMaxLevel - 1)

proc heroDamage*(class: HeroClass, level: int): int32 =
  ## Returns class basic-attack damage at one level.
  let spec = class.heroSpec
  if spec.reference.enabled:
    return spec.reference.baseDamage + max(1'i32, spec.reference.damageDice) * (spec.reference.damageSides + 1) div 2 +
      class.heroPrimaryAttribute(level)
  spec.baseDamage + int32(clamp(level, 1, HeroMaxLevel) - 1) * spec.damagePerLevel

proc heroMovePerTick*(class: HeroClass, level: int): int32 =
  ## The map has AgiMoveBonus=0: ordinary levels do not raise movement speed.
  discard level
  class.heroSpec.baseMovePerTick

proc heroAttackCasting*(class: HeroClass): CastKind =
  ## Classifies basic attacks as melee or ranged, including magic bolts.
  if class.heroSpec.attackStyle == MeleeAttack:
    MeleeCast
  else:
    ProjectileCast

proc heroAttackRange*(class: HeroClass): int32 =
  ## Returns class basic-attack range in integer world units.
  class.heroSpec.attackRange

proc heroAttackTicks*(class: HeroClass): int32 =
  ## Returns the class basic-attack period in simulation ticks.
  class.heroSpec.attackTicks
