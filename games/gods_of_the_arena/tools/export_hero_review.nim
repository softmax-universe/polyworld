## Authoring export: compiled roster and HUD cards, without reference assets.
## Run from the project root; redirect stdout to docs/gota-reborn-roster-review.md.
import std/[strutils, tables]
import ../[content, replays, tooltips]

const References = ["Sven", "Drow Ranger", "Lina", "Omniknight",
  "Phantom Assassin", "Abaddon", "Sniper", "Lich", "Dazzle", "Ursa",
  "Axe", "Viper", "Zeus", "Crystal Maiden", "Lion"]
const Keys = ["Q", "W", "E", "R"]

proc cell(value: string): string =
  value.replace("|", "\\|").replace("\n", " ")

proc hundredths(value: int32): string =
  result = (if value < 0: "-" else: "") & $(abs(value) div 100)
  if value mod 100 != 0:
    result.add "." & align($(abs(value) mod 100), 2, '0')
    while result.endsWith("0"): result.setLen(result.len - 1)

proc row(label, value: string) =
  echo "| ", label.cell, " | ", value.cell, " |"

echo "# GotA Reborn roster review"
echo "\nGenerated from compiled gameplay version ", ReplayGameVersion,
  " and the HUD tooltip definitions. Reference names are research labels."
echo "\nThe approved roster has 15 heroes and 60 core abilities. This is a review",
  " snapshot of implemented values, not a new independent source verification. ",
  "The [source audit](gota-reborn-hero-status.md) checks stats, names and unlocks; ",
  "[per-hero notes](gota-reborn-hero-mappings.md) trace mechanics and limitations."
echo "\nNo items or Innate Potential training are included in hero stats. Skill ",
  "ranks cost points; level gates do not train them automatically. Spell cards ",
  "use hero level one. HUD measurements are rounded; exact simulation tick ",
  "and coordinate fields are included separately. One tick is 30ms."
echo "\nRegenerate from the project root:"
echo "\n```sh\nnim c -r --hints:off -d:headless -o:tmp/gota-roster-review ",
  "games/gods_of_the_arena/tools/export_hero_review.nim ",
  "> docs/gota-reborn-roster-review.md\n```"

doAssert HeroClassCount == References.len
for hero in HeroClass:
  let s = hero.heroSpec
  let r = s.reference
  echo "\n## ", References[hero.ord], " → ", s.name
  echo "\n| Hero stat | Implemented value |\n| --- | --- |"
  row("Primary attribute", ($r.primary).replace("Attribute", ""))
  row("Strength / growth", hundredths(r.strength) & " / " & hundredths(r.strengthGrowth))
  row("Agility / growth", hundredths(r.agility) & " / " & hundredths(r.agilityGrowth))
  row("Intelligence / growth", hundredths(r.intelligence) & " / " & hundredths(r.intelligenceGrowth))
  row("HP, levels 1 / 25", $hero.heroMaxHp(1) & " / " & $hero.heroMaxHp(25))
  row("Mana, levels 1 / 25", $hero.heroMaxMana(1) & " / " & $hero.heroMaxMana(25))
  row("Average attack, levels 1 / 25", $hero.heroDamage(1) & " / " & $hero.heroDamage(25))
  row("Armor, level 1", hundredths(hero.heroArmorHundredths(1)))
  row("Attack before primary attribute", $r.baseDamage & " + " & $r.damageDice & "d" & $r.damageSides)
  row("Base HP regeneration / second", hundredths(if r.baseHealthRegenHundredths > 0: r.baseHealthRegenHundredths else: 25))
  row("Turn rate", hundredths(r.turnRateHundredths))
  row("Basic projectile speed (reference units/s)", $r.projectileSpeed)
  let speedDenominator = int64(ReferenceWorldUnitsPerTile) * TickMilliseconds
  let speed = (int64(hero.heroMovePerTick(1)) * 1000 * WarcraftUnitsPerTile + speedDenominator div 2) div speedDenominator
  row("Movement (rounded reference units/s)", $speed)
  row("Base range (rounded reference units)", $((int64(s.attackRange) * WarcraftUnitsPerTile + ReferenceWorldUnitsPerTile div 2) div ReferenceWorldUnitsPerTile))
  row("Movement per tick (simulation units)", $hero.heroMovePerTick(1))
  row("Base attack range (simulation units)", $s.attackRange)
  row("Base attack interval / attack point (ms)", $r.baseAttackMilliseconds & " / " & $r.attackPointMilliseconds)
  row("Day / night sight (reference units)", $r.daySight & " / " & $r.nightSight)
  for slot in HeroAbilitySlot:
    let ability = hero.heroAbility(slot)
    let maximum = slot.abilityMaxLevel
    let first = ability.abilityDetails(1)
    echo "\n### ", Keys[slot.ord], " — ", first.title
    echo "\n", first.description
    var labels: seq[string]
    var ranks: seq[OrderedTable[string, string]]
    for rank in 1'i32 .. maximum:
      let spec = ability.abilitySpec(rank)
      var values = initOrderedTable[string, string]()
      values["Required hero level"] = $ability.abilityRequiredLevel(rank)
      values["Mana cost"] = $spec.manaCost
      values["Cooldown (ticks)"] = $spec.cooldownTicks
      values["Cast windup (ticks)"] = $spec.castTicks
      values["Range (simulation units)"] = $spec.range
      if spec.durationTicks > 0: values["Duration (ticks)"] = $spec.durationTicks
      for entry in ability.abilityDetails(rank).rows:
        values[entry.label] = entry.value
      for label in values.keys:
        if label notin labels: labels.add label
      ranks.add values
    stdout.write "\n| Setting |"
    for rank in 1 .. maximum: stdout.write " Rank " & $rank & " |"
    echo "\n| --- |", repeat(" --- |", maximum)
    for label in labels:
      stdout.write "| " & label.cell & " |"
      for values in ranks: stdout.write " " & values.getOrDefault(label, "—").cell & " |"
      echo ""
