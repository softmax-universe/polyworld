## Functional small-camp combat profiles traced to the archived 6.78c map.
## Raw reference extracts remain outside version control.
import combat

type
  NeutralKind* = enum
    LegacyNeutral, MistStalker, AshHound, ThicketSkirmisher, BurrowMarshal,
    FenSkulker, BurrowScavenger, BurrowDigger, ThicketKeeper, CliffScout, CliffTempest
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
    weapon: PierceWeapon, defense: MediumArmor, ranged: true)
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
