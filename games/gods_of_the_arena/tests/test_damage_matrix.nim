import polyworld/metrics
import ../[combat, sim]

proc fixture(weapon: Weapon, defense: Defense, armor = 0'i32): World =
  World(tick: 1, stats: newCombatStats(0), footmen: @[
    Footman(id: 1000, team: RedTeam, hp: 100000,
      combat: CombatProfile(enabled: true, weapon: weapon)),
    Footman(id: 1001, team: BlueTeam, hp: 100000,
      combat: CombatProfile(enabled: true, defense: defense, armorHundredths: armor))])

proc strike(w: World, amount = 10000'i32) =
  w.towerShots.add TowerShot(sourceId: 1000, targetId: 1001, team: RedTeam,
    damage: amount, started: w.tick - 1, position: w.footmen[1].position)
  w.advanceTowerShots()

echo "Checking every attack/defense pairing through actual attacks"
for weapon in Weapon:
  for defense in Defense:
    let w = fixture(weapon, defense)
    w.strike()
    doAssert w.footmen[1].hp == 100000 - AttackPercent[weapon][defense] * 100

echo "Checking source-authored columns and armor-independent class selection"
doAssert AttackPercent[NormalWeapon][MediumArmor] == 150
doAssert AttackPercent[NormalWeapon][HeavyArmor] == 125
doAssert AttackPercent[PierceWeapon][LightArmor] == 200
doAssert AttackPercent[MagicWeapon][HeavyArmor] == 200
doAssert AttackPercent[ChaosWeapon][Fortified] == 40
doAssert AttackPercent[ChaosWeapon][DivineArmor] == 100
for weapon in [NormalWeapon, PierceWeapon, SiegeWeapon, MagicWeapon]:
  doAssert AttackPercent[weapon][DivineArmor] == 5
for armor in [-500'i32, 0, 500]:
  let w = fixture(NormalWeapon, MediumArmor, armor)
  w.strike()
  let expected = mitigateArmor(15000'i64 * 10000, armor)
  doAssert w.footmen[1].hp == 100000 - int32(expected div 10000)
  doAssert w.footmen[1].damageRemainder == int32(expected mod 10000)

echo "Checking default lane, siege, echo, neutral and boss classifications"
doAssert Footman().defenseClass == Unarmored
doAssert Footman(siege: true).defenseClass == Fortified
doAssert Footman(echoEnds: 10).defenseClass == HeroDefense
doAssert Footman(camp: 1).defenseClass == HeavyArmor
doAssert Footman(camp: 1, boss: true).defenseClass == HeavyArmor
doAssert Hero().defenseClass == HeroDefense
block:
  let w = fixture(NormalWeapon, HeavyArmor)
  let g = Game(world: w)
  let saved = w.clone()
  let before = g.stateHash()
  w.footmen[1].combat.defense = DivineArmor
  doAssert before != g.stateHash()
  w.restore(saved)
  doAssert before == g.stateHash()
