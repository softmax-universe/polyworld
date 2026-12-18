## Functional ordinary-camp combat profiles traced to the archived 6.78c map.
## Raw reference extracts remain outside version control.
import combat

type
  NeutralKind* = enum
    LegacyNeutral, MistStalker, AshHound, ThicketSkirmisher, BurrowMarshal,
    FenSkulker, BurrowScavenger, BurrowDigger, ThicketKeeper, CliffScout, CliffTempest,
    ClaySentinel, CragBruiser, CragMystic, BriarLeech, BriarTrickster, SlateWolf,
    SlateAlpha, HornRunner, HornColossus, BrambleMauler, BrambleCrusher, BriarOverseer,
    GaleBehemoth, GaleFledgling, RavineHunter, RavineBinder
  NeutralSpec* = object
    name*, reference*: string
    hp*, damageBase*, damageDice*, damageSides*: int32
    armorHundredths*, moveSpeed*, reach*, intervalMs*, pointMs*, missileSpeed*: int32
    launchHeight*, regenHundredths*, bountyBase*, bountyDice*, bountySides*: int32
    weapon*: Weapon
    defense*: Defense
    ranged*: bool

const NeutralSpecs*: array[NeutralKind, NeutralSpec] = [
  NeutralSpec(),
  NeutralSpec(name: "Mist Stalker", reference: "ngh1",
    hp: 500, damageBase: 29, damageDice: 1, damageSides: 6,
    armorHundredths: 100, moveSpeed: 320, reach: 400, intervalMs: 1000,
    pointMs: 300, missileSpeed: 900, launchHeight: 60, regenHundredths: 50, bountyBase: 29,
    bountyDice: 1, bountySides: 11,
    weapon: PierceWeapon, defense: MediumArmor, ranged: true),
  NeutralSpec(name: "Ash Hound", reference: "npfl",
    hp: 400, damageBase: 13, damageDice: 1, damageSides: 2,
    armorHundredths: 100, moveSpeed: 350, reach: 100, intervalMs: 1500,
    pointMs: 400, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 19,
    bountyDice: 1, bountySides: 4,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Thicket Skirmisher", reference: "nftb",
    hp: 500, damageBase: 27, damageDice: 1, damageSides: 10,
    armorHundredths: 100, moveSpeed: 270, reach: 500, intervalMs: 1600,
    pointMs: 300, missileSpeed: 1200, launchHeight: 60, regenHundredths: 50, bountyBase: 20,
    bountyDice: 2, bountySides: 3,
    weapon: PierceWeapon, defense: MediumArmor, ranged: true),
  NeutralSpec(name: "Burrow Marshal", reference: "nkol",
    hp: 400, damageBase: 23, damageDice: 1, damageSides: 4,
    armorHundredths: 0, moveSpeed: 330, reach: 100, intervalMs: 1350,
    pointMs: 380, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 20,
    bountyDice: 3, bountySides: 3,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Fen Skulker", reference: "ngns",
    hp: 370, damageBase: 27, damageDice: 1, damageSides: 9,
    armorHundredths: 100, moveSpeed: 270, reach: 500, intervalMs: 1600,
    pointMs: 400, missileSpeed: 1500, launchHeight: 40, regenHundredths: 50, bountyBase: 19,
    bountyDice: 2, bountySides: 5,
    weapon: PierceWeapon, defense: MediumArmor, ranged: true),
  NeutralSpec(name: "Burrow Scavenger", reference: "nkob",
    hp: 240, damageBase: 9, damageDice: 1, damageSides: 2,
    armorHundredths: 0, moveSpeed: 270, reach: 100, intervalMs: 1350,
    pointMs: 380, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 6,
    bountyDice: 1, bountySides: 3,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Burrow Digger", reference: "nkot",
    hp: 325, damageBase: 13, damageDice: 1, damageSides: 2,
    armorHundredths: 100, moveSpeed: 270, reach: 100, intervalMs: 1350,
    pointMs: 380, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 16,
    bountyDice: 1, bountySides: 3,
    weapon: NormalWeapon, defense: MediumArmor, ranged: false),
  NeutralSpec(name: "Thicket Keeper", reference: "nfsh",
    hp: 450, damageBase: 24, damageDice: 1, damageSides: 8,
    armorHundredths: 0, moveSpeed: 290, reach: 600, intervalMs: 1800,
    pointMs: 300, missileSpeed: 900, launchHeight: 60, regenHundredths: 50, bountyBase: 19,
    bountyDice: 2, bountySides: 3,
    weapon: PierceWeapon, defense: MediumArmor, ranged: true),
  NeutralSpec(name: "Cliff Scout", reference: "n0HW",
    hp: 400, damageBase: 27, damageDice: 1, damageSides: 10,
    armorHundredths: 100, moveSpeed: 280, reach: 300, intervalMs: 1600,
    pointMs: 300, missileSpeed: 1200, launchHeight: 60, regenHundredths: 50, bountyBase: 21,
    bountyDice: 3, bountySides: 2,
    weapon: PierceWeapon, defense: MediumArmor, ranged: true),
  NeutralSpec(name: "Cliff Tempest", reference: "n0HX",
    hp: 550, damageBase: 29, damageDice: 1, damageSides: 8,
    armorHundredths: 200, moveSpeed: 310, reach: 450, intervalMs: 1600,
    pointMs: 300, missileSpeed: 1200, launchHeight: 60, regenHundredths: 50, bountyBase: 31,
    bountyDice: 3, bountySides: 2,
    weapon: PierceWeapon, defense: MediumArmor, ranged: true),
  NeutralSpec(name: "Clay Sentinel", reference: "n026",
    hp: 800, damageBase: 28, damageDice: 1, damageSides: 5,
    armorHundredths: 400, moveSpeed: 270, reach: 100, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 220, regenHundredths: 50, bountyBase: 50,
    bountyDice: 4, bountySides: 3,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Crag Bruiser", reference: "nogm",
    hp: 850, damageBase: 23, damageDice: 1, damageSides: 4,
    armorHundredths: 100, moveSpeed: 270, reach: 100, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 17,
    bountyDice: 6, bountySides: 5,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Crag Mystic", reference: "nomg",
    hp: 600, damageBase: 23, damageDice: 1, damageSides: 4,
    armorHundredths: 0, moveSpeed: 270, reach: 100, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 40,
    bountyDice: 3, bountySides: 7,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Briar Leech", reference: "nstl",
    hp: 600, damageBase: 23, damageDice: 1, damageSides: 4,
    armorHundredths: 100, moveSpeed: 270, reach: 100, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 24,
    bountyDice: 3, bountySides: 3,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Briar Trickster", reference: "nsat",
    hp: 240, damageBase: 6, damageDice: 1, damageSides: 4,
    armorHundredths: 0, moveSpeed: 300, reach: 600, intervalMs: 1800,
    pointMs: 300, missileSpeed: 1500, launchHeight: 60, regenHundredths: 50, bountyBase: 14,
    bountyDice: 1, bountySides: 3,
    weapon: PierceWeapon, defense: HeavyArmor, ranged: true),
  NeutralSpec(name: "Slate Wolf", reference: "nwlg",
    hp: 500, damageBase: 20, damageDice: 1, damageSides: 4,
    armorHundredths: 100, moveSpeed: 350, reach: 90, intervalMs: 1450,
    pointMs: 330, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 20,
    bountyDice: 2, bountySides: 3,
    weapon: PierceWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Slate Alpha", reference: "n00S",
    hp: 600, damageBase: 29, damageDice: 1, damageSides: 4,
    armorHundredths: 300, moveSpeed: 350, reach: 90, intervalMs: 1350,
    pointMs: 330, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 35,
    bountyDice: 2, bountySides: 5,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Horn Runner", reference: "ncen",
    hp: 550, damageBase: 17, damageDice: 1, damageSides: 4,
    armorHundredths: 200, moveSpeed: 350, reach: 100, intervalMs: 1350,
    pointMs: 500, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 18,
    bountyDice: 2, bountySides: 3,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Horn Colossus", reference: "ncnk",
    hp: 1100, damageBase: 48, damageDice: 1, damageSides: 7,
    armorHundredths: 400, moveSpeed: 320, reach: 100, intervalMs: 1650,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 100, bountyBase: 60,
    bountyDice: 6, bountySides: 3,
    weapon: ChaosWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Bramble Mauler", reference: "nfpc",
    hp: 950, damageBase: 38, damageDice: 1, damageSides: 6,
    armorHundredths: 500, moveSpeed: 320, reach: 100, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 55,
    bountyDice: 5, bountySides: 3,
    weapon: ChaosWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Bramble Crusher", reference: "nfpu",
    hp: 1100, damageBase: 48, damageDice: 1, damageSides: 7,
    armorHundredths: 400, moveSpeed: 320, reach: 100, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 100, bountyBase: 70,
    bountyDice: 6, bountySides: 3,
    weapon: ChaosWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Briar Overseer", reference: "nsth",
    hp: 1100, damageBase: 48, damageDice: 1, damageSides: 7,
    armorHundredths: 0, moveSpeed: 290, reach: 100, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 100, bountyBase: 90,
    bountyDice: 7, bountySides: 3,
    weapon: ChaosWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Gale Behemoth", reference: "nowe",
    hp: 950, damageBase: 49, damageDice: 1, damageSides: 7,
    armorHundredths: 400, moveSpeed: 320, reach: 128, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 63,
    bountyDice: 4, bountySides: 6,
    weapon: ChaosWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Gale Fledgling", reference: "nowb",
    hp: 350, damageBase: 19, damageDice: 1, damageSides: 6,
    armorHundredths: 200, moveSpeed: 300, reach: 128, intervalMs: 1350,
    pointMs: 300, missileSpeed: 0, launchHeight: 60, regenHundredths: 50, bountyBase: 14,
    bountyDice: 1, bountySides: 6,
    weapon: NormalWeapon, defense: HeavyArmor, ranged: false),
  NeutralSpec(name: "Ravine Hunter", reference: "ndtr",
    hp: 500, damageBase: 23, damageDice: 1, damageSides: 4,
    armorHundredths: 0, moveSpeed: 270, reach: 500, intervalMs: 1350,
    pointMs: 300, missileSpeed: 1200, launchHeight: 60, regenHundredths: 50, bountyBase: 25,
    bountyDice: 1, bountySides: 8,
    weapon: PierceWeapon, defense: HeavyArmor, ranged: true),
  NeutralSpec(name: "Ravine Binder", reference: "ndtw",
    hp: 1100, damageBase: 48, damageDice: 1, damageSides: 6,
    armorHundredths: 100, moveSpeed: 320, reach: 500, intervalMs: 1350,
    pointMs: 300, missileSpeed: 1200, launchHeight: 60, regenHundredths: 50, bountyBase: 50,
    bountyDice: 4, bountySides: 3,
    weapon: PierceWeapon, defense: HeavyArmor, ranged: true)
]

const SmallCampMembers*: array[6, seq[NeutralKind]] = [
  @[MistStalker, AshHound, AshHound], # XUO
  @[ThicketSkirmisher, ThicketSkirmisher, BurrowMarshal], # XQO
  @[FenSkulker, FenSkulker, FenSkulker], # XPO
  @[BurrowMarshal, BurrowScavenger, BurrowScavenger, BurrowScavenger, BurrowDigger], # XSO
  @[ThicketSkirmisher, ThicketSkirmisher, ThicketKeeper], # XTO
  @[CliffScout, CliffTempest, CliffScout] # XGO
]

proc neutralSpec*(kind: NeutralKind): NeutralSpec = NeutralSpecs[kind]

const MediumCampMembers*: array[5, seq[NeutralKind]] = [
  @[ClaySentinel, ClaySentinel], # XNO
  @[CragBruiser, CragBruiser, CragMystic], # XYO
  @[BriarLeech, BriarLeech, BriarTrickster, BriarTrickster], # XLO
  @[SlateWolf, SlateWolf, SlateAlpha], # XMO
  @[HornRunner, HornColossus] # XRO
]

const LargeCampMembers*: array[5, seq[NeutralKind]] = [
  @[BrambleMauler, BrambleCrusher], # XJO
  @[BriarOverseer, BriarLeech, BriarTrickster], # XKO
  @[GaleBehemoth, GaleFledgling, GaleFledgling], # Y0O
  @[RavineHunter, RavineHunter, RavineBinder], # YIO
  @[HornRunner, HornColossus] # XRO
]

proc campPoolSize*(tier: int): int32 =
  case tier
  of 1: SmallCampMembers.len.int32
  of 2: MediumCampMembers.len.int32
  of 3: LargeCampMembers.len.int32
  else: 0

proc campMembers*(tier: int, variant: int32): seq[NeutralKind] =
  case tier
  of 1: SmallCampMembers[variant]
  of 2: MediumCampMembers[variant]
  of 3: LargeCampMembers[variant]
  else: @[]

# Source ability rows: ACmi, ACct, A0G1, SCae, ACua, A193 and A2AF rank one.
type NeutralAura* = object
  damagePercent*, attackSpeed*, armorHundredths*, regenHundredths*, manaRegenHundredths*: int32
  armorUntil*: int32

proc nativeSpellImmune*(kind: NeutralKind): bool = kind == ClaySentinel
proc nativeCritical*(kind: NeutralKind): bool = kind in {SlateWolf, SlateAlpha}

proc nativeAura*(kind: NeutralKind): NeutralAura =
  case kind
  of SlateAlpha: NeutralAura(damagePercent: 30)
  of HornColossus: NeutralAura(attackSpeed: 1500)
  of BriarOverseer: NeutralAura(regenHundredths: 400)
  of GaleBehemoth: NeutralAura(armorHundredths: 300)
  of ThicketKeeper: NeutralAura(manaRegenHundredths: 200)
  else: NeutralAura()
