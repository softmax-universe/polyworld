import
  std/strutils,
  ../[content, tooltips, sim]

echo "Hover cards describe only the selected rank."
for ability in Ability:
  for rank in 0'i32 .. ability.abilitySpec.slot.abilityMaxLevel:
    let
      card = abilityDetails(ability, rank)
      spec = ability.abilitySpec(rank)
    doAssert card.title == spec.name
    doAssert card.description.len > 0
    if rank == 0:
      doAssert card.subtitle.startsWith("Not learned")
    else:
      doAssert card.subtitle.startsWith("Rank " & $rank & " /")
    if spec.damage > 0:
      doAssert ("Enemy damage", $spec.damage) in card.rows
    if spec.heal > 0:
      if ability == GolemSeed: doAssert ("Regeneration","25 HP/s") in card.rows
      else: doAssert ("Healing", $spec.heal & " HP") in card.rows

echo "Hero levels and ability upgrades show the actual spell strength."
for ability in Ability:
  let maxRank = ability.abilitySpec.slot.abilityMaxLevel
  for heroLevel in [1, 10, HeroMaxLevel]:
    for rank in 0'i32 .. maxRank:
      let
        card = abilityDetails(ability, rank, heroLevel)
        spec = ability.abilitySpec(rank, heroLevel)
        firstLevel = ability.abilitySpec(rank)
      if spec.damage > 0:
        doAssert ("Enemy damage", $spec.damage) in card.rows
        if heroLevel > 1:
          doAssert spec.damage == firstLevel.damage
      if spec.heal > 0:
        if ability == GolemSeed: doAssert ("Regeneration","25 HP/s") in card.rows
        else: doAssert ("Healing", $spec.heal & " HP") in card.rows
        if heroLevel > 1:
          doAssert spec.heal == firstLevel.heal
      if spec.restore > 0:
        doAssert ("Mana restored", $spec.restore) in card.rows
        if heroLevel > 1:
          doAssert spec.restore == firstLevel.restore
      if not spec.passive:
        doAssert ("Mana cost", $firstLevel.manaCost) in card.rows
  let
    current = abilityDetails(ability, 1, 10)
    upgrade = abilityDetails(ability, 2, 10)
    spec = ability.abilitySpec(2, 10)
  doAssert upgrade.subtitle.startsWith("Rank 2 /")
  if spec.damage > 0:
    doAssert ("Enemy damage", $spec.damage) in upgrade.rows
    if ability.abilitySpec(1,10).damage != spec.damage:
      doAssert ("Enemy damage", $spec.damage) notin current.rows
    else:
      doAssert ("Enemy damage", $spec.damage) in current.rows
  if spec.heal > 0:
    if ability == GolemSeed:
      doAssert ("Regeneration","25 HP/s") in current.rows
      doAssert ("Regeneration","25 HP/s") in upgrade.rows
      doAssert current.rows != upgrade.rows # Duration and cost change, rate stays fixed.
    else:
      doAssert ("Healing", $spec.heal & " HP") in upgrade.rows
      doAssert ("Healing", $spec.heal & " HP") notin current.rows

echo "Frost binding upgrades duration and cost while damage per second stays fixed."
doAssert RimePrison.abilitySpec(1).damage==RimePrison.abilitySpec(4).damage
doAssert abilityDetails(RimePrison,1).rows != abilityDetails(RimePrison,4).rows
doAssert ("Hero duration","1.5s") in abilityDetails(RimePrison,1).rows
doAssert ("Hero duration","3s") in abilityDetails(RimePrison,4).rows

echo "Reference melee spell cards distinguish passive and timed effects."
doAssert "Passive" in abilityDetails(LionGuard, 4).subtitle
doAssert ("Attack damage splashed", "65%") in abilityDetails(LionGuard, 4).rows
doAssert ("Bonus armor", "16") in abilityDetails(InfernoAegis, 4).rows
doAssert ("Bonus base damage", "200%") in abilityDetails(BlazingBlade, 3).rows

echo "All inventory items explain their real effects."
for item in DewBalm .. Item.high:
  let card = itemDetails(item)
  doAssert card.title == item.itemSpec.name
  doAssert card.description.len > 0
  doAssert card.rows.len > 0
  let spec = item.itemSpec
  if spec.healthRegen > 0:
    doAssert ("Health regen", "+" & $spec.healthRegen & " HP/s") in card.rows
    doAssert "stacks with other equipment" in card.description
    doAssert "continues in combat" in card.description
  if spec.manaRegenPercent > 0:
    doAssert ("Mana regen", "+" & $spec.manaRegenPercent & "%") in card.rows
    doAssert "stacks with other equipment" in card.description
    doAssert "continues in combat" in card.description
doAssert "takes damage" in itemDetails(DewBalm).description
doAssert "all three attributes" in itemDetails(SunSprig).description
doAssert "Stuns and roots" in itemDetails(HearthMap).description
doAssert ("Stun", "2.01s") in abilityDetails(FirebrandSword, 4).rows
doAssert ("Healing", "360 HP") in abilityDetails(HealingBloom, 4).rows

doAssert ("Attack damage", "+46") in itemDetails(RiftCleaver).rows
doAssert ("Attack speed", "+55") in itemDetails(FrenzyWheel).rows
doAssert ("Mana pulse", "+135") in itemDetails(Tidewalkers).rows
doAssert ("Armor", "+10") in itemDetails(GlacierShell).rows
for item in ArtifactItems:
  doAssert itemDetails(item).subtitle == "Upgrade"

# Art-free timing/session regressions run with the ordinary GotA suite.
{.push warning[UnusedImport]: off.}
import test_tooltip_hover, test_tooltip_session, test_tooltip_routes
{.pop.}


block:
  let hero=Hero(level:25,hp:100,attributeLevel:3)
  let card=attributeDetails(hero)
  doAssert card.title=="Innate Potential"
  doAssert ("Next hero level","7") in card.rows
  doAssert ("Per rank","+38 HP, +26 mana, +2 primary attack damage") in card.rows
  hero.attributeLevel=10
  doAssert ("Next hero level","Maximum rank") in attributeDetails(hero).rows
