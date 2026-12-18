## Presentation order only; hero IDs and draft rules retain their stable order.
import content

const
  DraftColumns* = 6
  DraftGroupCounts* = [4, 5, 6]
  DraftGroupNames* = [
    "STRENGTH / FRONTLINE",
    "AGILITY / PHYSICAL DAMAGE",
    "INTELLIGENCE / SPELLS & SUPPORT"
  ]
  DraftClasses* = [
    VanguardKnight, IronGuardian, DeathKnight, DruidWarden,
    Berserker, DemonHunter, Ranger, Crossbowman, VenomArcher,
    Arcanist, Stormcaller, Hexcaster, FrostRegent, FrostWarden, Warlock
  ]

static:
  doAssert DraftClasses.len == HeroClassCount
  var seen: set[HeroClass]
  var index = 0
  for group, count in DraftGroupCounts:
    doAssert count <= DraftColumns
    for card in 0 ..< count:
      let hero = DraftClasses[index]
      doAssert hero notin seen
      doAssert hero.heroSpec.reference.primary ==
        [StrengthAttribute, AgilityAttribute, IntellectAttribute][group]
      seen.incl hero
      inc index
  doAssert index == DraftClasses.len
