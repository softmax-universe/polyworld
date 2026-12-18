## Current-rank descriptions and themed hover cards for the GotA HUD.

import
  std/strutils,
  pixie, silky, vmath,
  polyworld/[chrome, gameuis],
  content, sim, tooltiphover

export tooltiphover

const
  TooltipGold = rgbx(247, 221, 143, 255)
  TooltipWhite = rgbx(236, 238, 244, 255)
  TooltipMuted = rgbx(166, 174, 190, 255)

type
  DetailTooltip* = object
    title*, icon*, subtitle*, description*: string
    rows*: seq[tuple[label, value: string]]

  TooltipTarget* = object
    ## Identity includes the owning hero, region and slot, not only content.
    id*, key*: string
    card*: DetailTooltip
    anchor*: GameUiPanel
  TooltipSession* = object
    hover*: TooltipHover
    current*: TooltipTarget
    panel*: GameUiPanel

var
  cachedAbility = -1
  cachedRank = -1'i32
  cachedHeroLevel = -1
  cachedItem = NoItem
  cachedCard: DetailTooltip

proc number(value: float): string =
  ## Formats small measurements without unnecessary trailing zeroes.
  result = formatFloat(value, ffDecimal, 2)
  while result.endsWith("0"):
    result.setLen(result.len - 1)
  if result.endsWith("."):
    result.setLen(result.len - 1)

proc seconds(ticks: int32): string =
  ## Converts simulation ticks to readable seconds.
  number(ticks.float / TickRate.float) & "s"

proc tiles(distance: int32): string =
  ## Converts fixed world distances to map tiles.
  number(distance.float / WorldScale.float) & " tiles"

proc attributeDetails*(hero:Hero):DetailTooltip =
  result.title="Innate Potential"
  result.subtitle="Permanent training • " & $hero.attributeLevel & "/10"
  result.description="Spend one skill point for +2 strength, agility and intelligence. Shares points with your four spells. Spell damage is not automatically amplified."
  result.rows= @[("Skill points",$hero.abilityPoints),
    ("Next hero level",if hero.attributeLevel>=AttributeTrainingMaxRank:"Maximum rank" else: $attributeRequiredLevel(hero.attributeLevel+1)),
    ("Per rank","+38 HP, +26 mana, +2 primary attack damage"),
    ("Also improves","Armor, attack speed and natural regeneration")]

proc abilityDetails*(ability: Ability, rank: int32,
    heroLevel = 1): DetailTooltip =
  ## Describes the current rank and hero level using simulation definitions.
  let spec = ability.abilitySpec(rank, heroLevel)
  result.title = spec.name
  result.icon = ability.abilityIconKey
  result.subtitle =
    if rank == 0: "Not learned"
    else: "Rank " & $rank & " / " & $spec.slot.abilityMaxLevel
  let rankLabel = result.subtitle
  case spec.casting
  of SelfCast:
    result.subtitle.add " / Self cast"
    result.description = "Applies to your hero."
  of MeleeCast:
    result.subtitle.add " / Melee"
    result.description = "Hits the selected enemy in melee range."
  of ProjectileCast:
    result.subtitle.add " / Projectile"
    result.description = "Follows the selected target. A ground shot hits " &
      "the first enemy in its path."
  of AreaCast:
    result.subtitle.add " / Area cast"
    result.description =
      if spec.fromCaster:
        "Starts at your position, facing your aim. Affects targets in the " &
          "area at impact."
      else:
        "Locks onto the aimed map position. Affects targets in the area " &
          "at impact."
  case ability
  of Riftspikes:
    result.subtitle=rankLabel & " / Ground direction / Airborne wave"
    result.description="Sends spikes 700 reference units in a fixed direction, sampling 150-radius circles every 100 units. Each enemy is lifted for 0.52s, takes magical damage on landing, then is stunned. Unit orders follow the direction target until release; ground orders keep their chosen point. The released wave keeps its direction. Damage and landing stun use the rank learned at release; later upgrades do not change them. A victim revived before landing still takes the pending hit. May be cast into fog."
    result.rows.add ("Landing stun",seconds(spec.controlTicks))
  of CritterCurse:
    result.subtitle=rankLabel & " / Selected enemy / Transformation"
    result.description="Disables attacks, spells, items and evasion while replacing base movement speed with 100 reference units per second. Armor, magic resistance and supported auras remain. Can be dispelled."
    result.rows.add ("Duration",seconds(spec.durationTicks))
  of AetherLeech:
    result.subtitle=rankLabel & " / Selected enemy / Four-second channel"
    result.description="Drains mana in quarter-second pulses. The tether ends beyond 1200 reference units or when interrupted. Can hold excess siphoned mana temporarily; excess decays after channeling."
    result.rows.add ("Mana drained per second",$spec.bonusPercent)
  of SoulRupture:
    result.subtitle=rankLabel & " / Selected enemy / Magical burst"
    result.description="Deals a large magical burst after a quarter-second effect delay. Spell immunity blocks it. This kit does not gain permanent damage from kills."
  of GlacialBloom:
    result.subtitle=rankLabel & " / Ground area / Frost burst"
    result.description="Blasts enemies within 400 reference units for magical damage, slowing movement by 30% and attacks by 20%. Damage and slow duration use the rank learned when casting finishes. May be cast into fog."
    result.rows.add ("Slow duration",seconds(spec.durationTicks))
  of RimePrison:
    result.subtitle=rankLabel & " / Selected enemy / Root and disarm"
    result.description="Prevents movement and ordinary attacks while dealing 70 magical damage per second. The victim can still cast spells. Regular creeps are bound for ten seconds."
    result.rows.add ("Hero duration",seconds(spec.durationTicks))
  of Winterwell:
    result.subtitle=rankLabel & " / Passive / Global mana support"
    result.description="Allied heroes gain flat mana regeneration across the arena. You gain a second equal amount in quarter-second pulses. Multiple auras use the strongest rank."
    result.rows.add ("Allied mana per second",$(spec.bonusPercent div 100) & (if spec.bonusPercent mod 100>0:".5" else:""))
  of Shatterstorm:
    result.subtitle=rankLabel & " / Self cast / Seven-second channel"
    result.description="Channels repeated random icy explosions around you. Each explosion damages enemies within 255 reference units using the rank learned when channeling starts; later upgrades do not change it. Enemies within 710 are slowed by 30% movement and 20% attack speed. Moving, stopping, recasting, stun, silence or death ends the channel. Ending it refreshes the nearby slow once without another explosion."
    result.rows.add ("Damage per explosion",$spec.damage)
  of CircuitSurge:
    result.subtitle=rankLabel & " / Selected enemy / Chained lightning"
    result.description="Strikes the selected enemy, then jumps to nearby visible enemies within 500 reference units. Each enemy is hit once for full magical damage. Each jump takes a quarter second. Damage and target limit capture the learned rank when casting finishes."
    result.rows.add ("Maximum targets",$(spec.extraTargets+1))
  of SkyfireBolt:
    result.subtitle=rankLabel & " / Selected enemy / Brief stun"
    result.description="Calls down delayed magical lightning with a tiny stun carried by a fast homing strike. The strike follows moving targets; the damage lands on its separate quarter-second clock. Reveals a fixed 1000-reference-unit area around the target for three seconds. Damage captures the learned rank when casting finishes. Cannot target the ground."
  of Stormfield:
    result.subtitle=rankLabel & " / Passive / Current-health damage"
    result.description="Each successful spell release shocks living enemy units within 1025 reference units, including those in fog. Deals a percentage of current life as magical damage. Buildings are excluded."
    result.rows.add ("Current health damage",$spec.bonusPercent & "%")
  of TempestReckoning:
    result.subtitle=rankLabel & " / Self cast / Global enemy heroes"
    result.description="Strikes all living enemy heroes across the arena, revealing a fixed area around each for three seconds. Damage captures the learned rank when casting finishes. Does not damage creeps or buildings. Magical damage is blocked by spell immunity."
  of CausticBolts:
    result.subtitle=rankLabel & " / Attack modifier / Autocast"
    result.description="Adds one physical damage to an ordinary attack and poisons its target for two seconds, slowing movement and attacks. Mana is paid when fired. Right-click toggles autocast; a manual shot can reach 600 reference units. Poison does not stack with itself and can finish its victim. Repeated hits refresh it without delaying the next pulse."
    result.rows.add ("Poison damage per second",$spec.damage)
    result.rows.add ("Movement and attack slow",$spec.slowPercent & "%")
    result.rows.add ("Orb cooldown",seconds(spec.cooldownTicks))
  of WitheringVenom:
    result.subtitle=rankLabel & " / Passive / Missing-health bands"
    result.description="Adds physical attack damage based on the target's health at attack start. Damage doubles at 80%, 60%, 40% and 20% remaining health. Non-heroes, including buildings, receive half the bonus. Each bonus is floored to whole damage and held briefly. Manually ordered Caustic Bolts recalculate it during the ordinary attack lock. An earlier bonus expiry can clear a newer bonus."
    result.rows.add ("Maximum hero bonus",$spec.bonusPercent)
  of BarbedScales:
    result.subtitle=rankLabel & " / Passive / Damage retaliation"
    result.description="Enemy units that damage you become poisoned and slowed in movement and attack speed. Released damage can poison an already-dead attacker; an early revival receives the remaining pulses. Towers do not trigger it; spell-immune attackers are excluded. Also grants extra magic resistance, multiplying with ordinary hero resistance."
    result.rows.add ("Extra magic resistance",$spec.bonusPercent & "%")
    result.rows.add ("Retaliation damage per second",$spec.damage)
  of VirulentSting:
    result.subtitle=rankLabel & " / Selected enemy / Homing poison"
    result.description="A homing sting applies a five-pulse magical poison. Its movement and attack slow fades each second. Slow affects spell-immune units while the damage is blocked. Afflicted allied heroes below 25% health can be denied."
    result.rows.add ("Damage per second",$spec.damage)
    result.rows.add ("Initial movement and attack slow",$spec.slowPercent & "%")
  of IronChallenge:
    result.subtitle=rankLabel & " / Self cast / Forced attacks"
    result.description="Forces enemy units within 300 reference units to attack you and grants 40 armor. Affects spell-immune enemies. Leaving the radius does not end the forced attack. Duration uses the rank learned when casting finishes."
    result.rows.add ("Duration",seconds(spec.durationTicks))
    result.rows.add ("Bonus armor","40")
  of SearingGrudge:
    result.subtitle=rankLabel & " / Selected enemy / Killing curse"
    result.description="Deals magical damage once per second and slows movement by 8%. The curse ends when its victim kills any unit, including a deny. You gain 8% movement speed per affected enemy, up to six enemies. The final pulse still deals damage when the slow ends. Damage and duration capture the rank learned at release; later upgrades do not change that curse."
    result.rows.add ("Damage per second",$spec.damage)
    result.rows.add ("Duration",seconds(spec.durationTicks))
  of ReprisalWhirl:
    result.subtitle=rankLabel & " / Passive / Reactive physical spin"
    result.description="When an enemy unit starts an attack against you, a uniform 17% roll can damage enemies within 300 reference units. Triggers on attack starts rather than damage, including attacks that later miss. Towers do not trigger it."
    result.rows.add ("Internal cooldown",seconds(spec.cooldownTicks))
  of SeveringVerdict:
    result.subtitle=rankLabel & " / Selected enemy / Execution"
    result.description="Executes a unit at or below the health threshold, bypassing spell immunity and ordinary death prevention. Otherwise deals delayed magical damage. A threshold execution grants nearby allied heroes 25% movement speed for six seconds. Uses the rank learned when casting finishes. Does not reset its cooldown."
    result.rows.add ("Execution threshold",$spec.bonusPercent & " HP")
  of MoltenFist:
    result.subtitle = rankLabel & " / Self cast / Ground shock"
    result.description = "Damages enemy units around you and slows movement for four seconds. Does not slow attacks, stun or damage buildings. Spell immunity blocks damage and slow."
    result.rows.add ("Movement slow",$spec.slowPercent & "%")
    result.rows.add ("Radius",tiles(spec.range))
  of WingedBoot:
    result.subtitle = rankLabel & " / Self cast / Attack speed"
    result.description = "Grants 400 attack speed for up to fifteen seconds. Counts attack starts, including cancelled or missed attacks. The attack-start budget captures the rank learned when casting finishes; later training does not add charges. Recasting refreshes the effect. Total speed is capped at five times base speed."
    result.rows.add ("Attack-start limit",$spec.extraTargets)
  of RageCrucible:
    result.subtitle = rankLabel & " / Passive / Stacking physical attacks"
    result.description = "Every landed attack against an enemy unit deepens its scars, adding another stack of physical damage. Each victim has a separate counter; another hit refreshes the fifteen-second expiry. Does not affect buildings, allied denies or spells."
    result.rows.add ("Damage per stack",$spec.damage)
  of VolcanicEruption:
    result.subtitle = rankLabel & " / Self cast / Health-based attack damage"
    result.description = "For fifteen seconds, adds flat attack damage based on current health, polled every quarter second. While active, hero spell releases also update the bonus. Losing health lowers the bonus; healing raises it. This grants no damage reduction."
    result.rows.add ("Current-health fraction",$spec.bonusPercent & "%")
  of VoidBlade:
    result.subtitle = rankLabel & " / Selected enemy / Pure projectile"
    result.description = "Hurls a homing shard from your position when casting finishes. Its damage and slow use the rank learned at launch, with full damage to creeps and half damage to heroes. It slows movement by 50%. It does not perform an attack, trigger critical hits or pierce spell immunity."
    result.rows.add ("Damage to heroes",$ (spec.damage div 2))
    result.rows.add ("Slow duration",seconds(spec.durationTicks))
  of GaleSlash:
    result.subtitle = rankLabel & " / Other unit / Blink"
    result.description = "Teleports to an allied or enemy unit. Jumping to an enemy orders an attack and grants 100 attack speed for up to three seconds. Attacking another target, the fourth attack start, or either unit dying removes the boost. Allied jumps grant no boost."
  of ShadowCloak:
    result.subtitle = rankLabel & " / Passive / Evasion and concealment"
    result.description = "Can evade ordinary physical attacks. Hides your enemy minimap marker when no enemy hero is within 1625 reference units, with a 1.6-second transition delay. This does not prevent targeting or spell damage."
    result.rows.add ("Nominal evasion",$spec.bonusPercent & "%")
  of ShadowComet:
    result.subtitle = rankLabel & " / Passive / Critical attacks"
    result.description = "Basic attacks against enemy units have a progressive 15% nominal chance to multiply total physical attack damage. Does not affect spells, buildings or allied denies."
    result.rows.add ("Nominal critical chance",$spec.procPercent & "%")
    result.rows.add ("Critical multiplier",number(spec.bonusPercent.float/100) & "x")
  of MothHex:
    result.subtitle = rankLabel & " / Selected enemy / Delayed physical poison"
    result.description = "Starts with a 33% movement slow. Higher ranks add a 66% slow after one second; ranks three and four stun after two. Eight physical poison pulses follow. The visible bolt briefly interrupts on arrival, even if the poison has already ended."
    result.rows.add ("Physical damage per pulse",$spec.damage)
    result.rows.add ("Poison pulses","8")
  of DreadTotem:
    result.subtitle = rankLabel & " / Allied hero / Damage rescue"
    result.description = "For five seconds, incoming damage cannot lower the selected hero below one health. Can target yourself and spell-immune allied heroes. It does not heal."
    result.rows.add ("Duration",seconds(spec.durationTicks))
  of AetherSiphon:
    result.subtitle = rankLabel & " / Allied unit / Healing chain"
    result.description = "Always heals you, then the selected ally and a chain of visible nearby allies. Every healed unit damages enemies within 210 reference units, using physical damage. Clustered allies can damage the same enemy repeatedly. Healing, damage and patient count use the rank learned when casting finishes. Later patients prioritize injured heroes and compare current health, including fractions."
    result.rows.add ("Other allies",$spec.extraTargets)
    result.rows.add ("Bounce distance",tiles(referenceDistance(500)))
    result.rows.add ("Damage radius",tiles(referenceDistance(210)))
  of VoidPortal:
    result.subtitle = rankLabel & " / Ground area / Fixed hero cohort"
    result.description = "Marks heroes in a 600-reference-unit radius at release. Allies gain armor and enemies lose armor, starting at one and changing by one each second. Duration uses the rank learned when casting finishes; later training does not extend it. Leaving the area does not remove it; later entrants are not marked. Reveals the area for five seconds."
    result.rows.add ("Duration",seconds(spec.durationTicks))
  of HealingBloom:
    result.subtitle = rankLabel & " / Selected ally / Pure burst"
    result.description = "Heals only the selected ally and deals the same amount of pure damage to enemies within 250 reference units of that ally. Healing and damage use the rank learned when casting finishes. Full-health allies can still trigger the burst. The patient must have more than one health to receive healing. Cannot target spell-immune units."
  of KindredWisps:
    result.subtitle = rankLabel & " / Selected unit / Spell immunity"
    result.description = "Grants temporary spell immunity and removes ordinary positive and negative buffs. Can target allies, enemies or yourself. Apply Sanctuary Canopy afterward if you need both protections."
    result.rows.add ("Duration",seconds(spec.durationTicks))
  of NatureTalisman:
    result.subtitle = rankLabel & " / Passive / Nearby enemies"
    result.description = "Slows nearby enemies' movement and attacks, including unseen or spell-immune units. The aura briefly lingers after leaving range."
    result.rows.add ("Movement and attack slow",$spec.slowPercent & "%")
    result.rows.add ("Radius",tiles(spec.range))
  of GolemSeed:
    result.subtitle = rankLabel & " / Self cast / Nearby allied units"
    result.description = "Grants nearby allied units 1000 armor and 25 health per second, up to their maximum health. Physical attacks still deal small amounts of damage; pure and magical damage remain dangerous."
    result.rows.add ("Bonus armor","1000")
    result.rows.add ("Regeneration","25 HP/s")
    result.rows.add ("Duration",seconds(spec.durationTicks))
  of FrostLance:
    result.subtitle = rankLabel & " / Piercing fire wave"
    result.description = "Launches a travelling wave that damages each enemy unit once. It starts ahead of you, continues through enemies, narrows as it travels, and does not damage buildings. Aiming nearby still sends it its full distance."
    result.rows.add ("Maximum total damage", $spec.maxTotalDamage)
    result.rows.add ("Wave travel", tiles(referenceDistance(800)))
    result.rows.add ("Starting offset", tiles(referenceDistance(275)))
    result.rows.add ("Starting radius", tiles(referenceDistance(275)))
    result.rows.add ("Ending radius", tiles(referenceDistance(150)))
  of MeteorStrike:
    result.subtitle = rankLabel & " / Delayed ground stun"
    result.description = "Marks a fixed area, then damages and stuns enemies there half a second after release. Moving out avoids the eruption. It can be aimed into fog and does not affect buildings."
  of ManaCrystal:
    result.subtitle = rankLabel & " / Passive / Up to three stacks"
    result.description = "Successfully casting one of your combat abilities adds attack and movement speed, up to three stacks. Each cast refreshes all stacks for seven seconds. Hits, basic attacks and items do not trigger it."
    result.rows.add ("Attack speed per stack", "+" & $spec.bonusPercent & "%")
    result.rows.add ("Movement per stack", "+" & $spec.movePercent & "%")
    result.rows.add ("Duration", seconds(spec.durationTicks))
  of ArcaneMeteor:
    result.subtitle = rankLabel & " / Selected enemy / Magical burst"
    result.description = "Strikes one enemy with concentrated lightning a quarter-second after release. It does not bounce, stun or damage structures."
  of SiegeScarab:
    result.subtitle = rankLabel & " / Ground bombardment"
    result.description = "Starting 0.8 seconds after release, damages enemies nine times, once per second. Slows movement for two seconds on each pulse. Buildings take one third damage. Reveals the selected area."
    result.rows.add ("Movement slow", $spec.slowPercent & "%")
    result.rows.add ("Pulses", "9")
  of LodestoneSurge:
    result.subtitle = rankLabel & " / Passive / Physical attacks"
    result.description = "Basic attacks can deal bonus physical damage and briefly stun enemy units. The bonus and stun arrive with the bolt. Uses progressive proc chances."
    result.rows.add ("Nominal chance", "40%")
  of FinalMeasure:
    result.subtitle = rankLabel & " / Passive / Attack range"
    result.description = "Permanently extends basic attack range. Does not amplify spells."
    result.rows.add ("Extra range", tiles(spec.range))
  of ClockworkCharge:
    result.subtitle = rankLabel & " / Selected enemy / Aimed shot"
    result.description = "A long, interruptible aim releases a homing bolt with magical damage and a brief stun. Reveals the target's surroundings while aiming. Moving before release cancels without spending mana."
  of VerdantArrow:
    result.subtitle = rankLabel & " / Attack modifier / Autocast"
    result.description = "Fires an ordinary physical attack with a movement slow. Mana is spent when the arrow is fired, not when ordered. Left-click or Q selects a target; right-click the button toggles autocast."
    result.rows.add ("Movement slow", $spec.slowPercent & "%")
    result.rows.add ("Hero duration", seconds(millisecondsToTicks(1500)))
    result.rows.add ("Creep duration", seconds(ticks(7)))
  of RicochetDisc:
    result.subtitle = rankLabel & " / Ground-targeted silence"
    result.description = "Silences enemies in the selected area without dealing damage. It can be cast into fog; affected enemies cannot use abilities."
  of DragonSight:
    result.subtitle = rankLabel & " / Hero aura / Creep support toggle"
    result.description = "Grants flat damage to allied ranged heroes across the map, based on your agility and rounded to a two-damage step. Toggle to include or exclude nearby ranged creeps; the hero aura remains active. Recalculates when Hushfield releases or creep support is toggled."
    result.rows.add ("Agility converted", $spec.bonusPercent & "%")
    result.rows.add ("Creep radius", tiles(referenceDistance(900)))
  of StormEagle:
    result.subtitle = rankLabel & " / Passive / Enemy proximity"
    result.description = "Grants agility while no enemy hero is within range. Unseen enemy heroes also suppress the bonus. Checks occur every tenth of a second, including while dead. Buyback preserves the last sampled agility bonus."
    result.rows.add ("Bonus agility", $spec.agilityBonus)
    result.rows.add ("Enemy radius", tiles(referenceDistance(400)))
  of AfterlightSickle:
    result.subtitle = rankLabel & " / Selected ally or enemy; not yourself"
    result.description = "Heals an ally above one health; otherwise damages the selected unit, including an ally at one health or less. Then damages you. All amounts use the rank learned when casting finishes. The health cost ignores armor and resistance, can be shielded, and can kill you."
    result.rows.add ("Self damage", $spec.selfDamage)
  of WitheringIdol:
    result.subtitle = rankLabel & " / Selected ally"
    result.description = "Dispels negative effects and absorbs incoming damage for fifteen seconds. Bursts for its full capacity on overflow, expiry or replacement, damaging nearby visible enemies. Capacity captures the learned rank when casting finishes; later training does not change that shell."
    result.rows.add ("Damage absorbed", $spec.damage)
    result.rows.add ("Burst radius", tiles(referenceDistance(700)))
  of SanguineChalice:
    result.subtitle = rankLabel & " / Passive / Basic attacks"
    result.description = "Your attacks slow the victim's movement and attacks for 2.5 seconds. Attacking a marked enemy grants you or your allies movement and attack speed for 4.5 seconds."
    result.rows.add ("Victim slow", $(5 * max(0'i32, rank)) & "%")
    result.rows.add ("Bonus attack speed", $spec.bonusPercent & "%")
    result.rows.add ("Bonus movement", $spec.movePercent & "%")
  of DarkEclipse:
    result.subtitle = rankLabel & " / Self cast / Automatic below 400 HP on a hit"
    result.description = "Dispels negative effects and converts subsequent damage into healing. Automatic activation checks current health, including fractions, before the hit; that activation hit still lands."
    result.rows.add ("Duration", seconds(spec.durationTicks))
    result.rows.add ("Automatic threshold", "Below 400 HP")
  of FirebrandSword:
    result.subtitle = rankLabel & " / Selected enemy"
    result.description = "Throws a homing hammer from your position when casting finishes, using the rank learned then. Later movement or upgrades do not change that hammer. On impact it damages and stuns enemies around its target. Keeps following a target that dies, so nearby survivors can still be hit. Does not hit structures."
    result.rows.add ("Blast radius", tiles(referenceDistance(280)))
  of LionGuard:
    result.subtitle = rankLabel & " / Passive / On basic melee hits"
    result.description = "Basic attacks splash other enemies in a circle ahead of you. Cleave ignores armor and excludes the primary victim and structures."
    result.rows.add ("Attack damage splashed", $spec.bonusPercent & "%")
    result.rows.add ("Cleave radius", tiles(spec.range))
  of InfernoAegis:
    result.subtitle = rankLabel & " / Self cast / Nearby allied units"
    result.description = "Grants nearby allies armor and movement speed for seven seconds. Includes you and allied creeps. Armor uses the rank learned when casting finishes."
    result.rows.add ("Bonus armor", $spec.armorBonus)
    result.rows.add ("Movement speed", "+" & $spec.movePercent & "%")
    result.rows.add ("Ally radius", tiles(spec.range))
  of BlazingBlade:
    result.subtitle = rankLabel & " / Self cast / Damage enhancement"
    result.description = "Greatly increases base and primary-attribute attack damage for twenty-five seconds, after a brief activation delay. Bonus strength captures the learned rank when that delay ends; later training does not change the active bonus. Flat item damage is added afterward."
    result.rows.add ("Bonus base damage", $spec.bonusPercent & "%")
    result.rows.add ("Activation delay", seconds(millisecondsToTicks(310)))
  of IceSpear:
    result.subtitle = rankLabel & " / Selected enemy"
    result.description = "Damages the selected enemy and nearby enemies, slowing their movement and attacks for four seconds."
  of FrostSigil:
    result.subtitle = rankLabel & " / Selected ally"
    result.description = "Adds armor for forty seconds. Melee attackers are chilled when they strike the protected unit."
    result.rows.add ("Bonus armor", $([3, 5, 7, 9][clamp(rank - 1, 0'i32, 3'i32)]))
  of BoneMarionette:
    result.subtitle = rankLabel & " / Allied lane creep"
    result.description = "Consumes an allied lane creep to recover mana from its actual remaining health, including fractional damage. Uses the rank learned when casting finishes. Grants no kill gold or experience. The caster must have more than one health; otherwise the mana cost is spent without sacrificing the creep."
    result.rows.add ("Health converted", $(15 * max(1'i32, rank)) & "%")
  of BoundVoid:
    result.subtitle = rankLabel & " / Selected enemy"
    result.description = "Launches a slowing orb that damages an enemy, then bounces to another nearby visible enemy. Launch position and damage rank capture the caster’s state when casting finishes; later movement or training cannot change that orb. It briefly pauses between bounces and can revisit earlier targets."
    result.rows.add ("Additional bounces", "10")
  else: discard
  if spec.damage > 0:
    result.rows.add ("Enemy damage", $spec.damage)
  if spec.heal > 0 and ability != GolemSeed:
    result.rows.add ("Healing", $spec.heal & " HP")
    if spec.casting != SelfCast:
      result.description.add " Heals allied heroes."
  if spec.restore > 0:
    result.rows.add ("Mana restored", $spec.restore)
  if rank == 0:
    result.description.add (if spec.passive: " Learn this ability to activate its passive effect." else: " Learn this ability before casting it.")
    result.rows.add ("First rank unlocks", "Hero level " &
      $ability.abilityRequiredLevel(1))
  if spec.passive: return
  if spec.autocast or spec.toggle:
    result.rows.add ("Mana cost",$spec.manaCost)
    if spec.autocast:
      result.rows.add ("Attack range",tiles(spec.range))
      result.description.add " Uses ordinary attack windup and cadence."
    else:
      result.rows.add ("Hero support","Always active")
      result.rows.add ("Creep support","Toggle on or off")
    return
  var
    cooldown = spec.cooldownTicks
    recharge = spec.rechargeTicks
  when defined(gotaTestRoom):
    cooldown = min(cooldown, ticks(1))
    recharge = min(recharge, ticks(1))
  result.rows.add ("Mana cost", $spec.manaCost)
  result.rows.add ("Max charges", $spec.charges)
  result.rows.add ("Cast cooldown", seconds(cooldown))
  result.rows.add ("Charge recharge", seconds(recharge))
  result.rows.add ("Impact delay",
    if spec.castTicks == 0: "Instant" else: seconds(spec.castTicks + spec.effectDelayTicks))
  if spec.range > 0:
    result.rows.add ("Cast range", tiles(spec.range))
  if spec.casting == AreaCast:
    case spec.area.shape
    of CircleFootprint:
      result.rows.add ("Circle radius", tiles(spec.area.radius))
    of RingFootprint:
      result.rows.add ("Outer radius", tiles(spec.area.radius))
      result.rows.add ("Inner radius", tiles(spec.area.innerRadius))
    of SectorFootprint:
      result.rows.add ("Cone radius", tiles(spec.area.radius))
      result.rows.add ("Cone angle", $spec.area.angle & " degrees")
    of LineFootprint, CapsuleFootprint, CrossFootprint:
      result.rows.add ("Area width", tiles(spec.area.width))
      result.rows.add ("Area length", tiles(spec.area.length))
  if spec.controlTicks > 0:
    case spec.control
    of StunControl:
      result.rows.add ("Stun", seconds(spec.controlTicks))
      result.description.add " Stuns enemies: no movement or actions."
    of RootControl:
      result.rows.add ("Root", seconds(spec.controlTicks))
      result.description.add " Roots enemies: movement is disabled."
    of SilenceControl:
      result.rows.add ("Silence", seconds(spec.controlTicks))
      result.description.add " Silences enemies: abilities are disabled."
    of NoControl:
      discard
  if spec.casting == ProjectileCast:
    result.description.add " Projectile travel adds to the impact delay."

proc itemDetails*(item: Item): DetailTooltip =
  ## Explains consumable targeting, recovery, and passive equipment bonuses.
  let spec = item.itemSpec
  result.title = spec.name
  result.icon = item.itemIconKey
  result.subtitle = if spec.kind == Consumable: "Consumable" else: "Equipment"
  result.rows.add ("Shop price", $spec.cost & " gold")
  if spec.kind == Equipment:
    result.description = "Passive in any inventory slot."
    if item in ArtifactItems:
      result.subtitle = "Upgrade"
      result.description = "Combines automatically. Buy directly to pay the difference."
    case item
    of RiverFlask:
      result.description = "Stores a river rune for two minutes. Use to release it or drink a charge for 135 health and 70 mana over 3 seconds. Refills at spawn."
    of VeilPearl:
      result.description = "Use for 5 seconds of spell immunity. Buy directly for credit on Copperweave and Inkwing."
    of PrismStriders:
      result.description = "Use to cycle STR, INT and AGI. Combine Gale Spurs, Spark Grip and an attribute item worth 450 gold. Direct purchase defaults to STR."
      result.rows.add ("Selected stat", "+" & $PrismBonus)
    of Tidewalkers:
      result.description = "Use to restore mana to yourself and nearby allies. Combines Gale Spurs and Moonwell Urn."
      result.rows.add ("Mana cost", $TideCost)
      result.rows.add ("Mana pulse", "+" & $TideRestore)
      result.rows.add ("Radius", "4.88 tiles")
    of StarCrucible:
      result.description = "Combines Dawn Vessel, Moonwell Urn and Heartfruit."
    of Everflame:
      result.description = "Combines Orchard Seal and Deepglass."
    of SunSprig:
      result.description = "Boosts all three attributes. Carry multiple sprigs for a larger bonus."
    else: discard
    if spec.movePerTick > 0:
      result.description.add " Only the fastest boots count."
    if spec.strength > 0: result.rows.add ("Strength", "+" & $spec.strength)
    if spec.agility > 0: result.rows.add ("Agility", "+" & $spec.agility)
    if spec.intellect > 0: result.rows.add ("Intellect", "+" & $spec.intellect)
    if spec.armor > 0: result.rows.add ("Armor", "+" & $spec.armor)
    if spec.attackSpeed > 0: result.rows.add ("Attack speed", "+" & $spec.attackSpeed)
  elif item == WatchWard:
    result.description = "Place at your feet to grant team vision for 6 minutes."
  elif item == RevealWard:
    result.description = "Place at your feet to reveal hidden wards for 3 minutes. Approach a revealed ward to remove it."
  elif item == HearthMap:
    result.description = "Double-tap to return home or aim near an allied tower. Nearby allied tower casts extend the channel. Stuns and roots interrupt it."
    result.rows.add ("Mana cost", $PortalManaCost)
    result.rows.add ("Base channel", seconds(spec.channelTicks))
    result.rows.add ("Landing radius", "4.10 tiles")
  else:
    result.description = "Use on yourself or an allied hero. Double-click " &
      "its icon or double-tap its hotkey to use it on yourself."
    result.rows.add ("Target range", $PotionTargetRangeTiles & " tiles")
  if spec.heal > 0:
    result.rows.add ("Health restored", $spec.heal & " HP")
  if spec.restore > 0:
    result.rows.add ("Mana restored", $spec.restore)
  if spec.recoveryTicks > 0:
    result.rows.add ("Recovery duration", seconds(spec.recoveryTicks))
    result.description.add " Recovery stops when the recipient takes damage."
  elif spec.heal > 0 or spec.restore > 0:
    result.rows.add ("Recovery", "Instant")
  if spec.cooldownTicks > 0:
    let cooldown =
      when defined(gotaTestRoom): min(spec.cooldownTicks, ticks(1))
      else: spec.cooldownTicks
    result.rows.add ("Cooldown", seconds(cooldown))
    if spec.heal > 0 or spec.restore > 0:
      result.description.add " Shares cooldown with the same recovery type."
  if spec.maxHp > 0:
    result.rows.add ("Max health", "+" & $spec.maxHp & " HP")
  if spec.maxMana > 0:
    result.rows.add ("Max mana", "+" & $spec.maxMana)
  if spec.healthRegen > 0:
    result.rows.add ("Health regen", "+" & $spec.healthRegen & " HP/s")
  if spec.manaRegenPercent > 0:
    result.rows.add ("Mana regen", "+" & $spec.manaRegenPercent & "%")
  if spec.healthRegen > 0 or spec.manaRegenPercent > 0:
    result.description.add " Regeneration stacks with other equipment and continues in combat."
  if spec.damage > 0:
    result.rows.add ("Attack damage", "+" & $spec.damage)
  if spec.movePerTick > 0:
    result.rows.add ("Move speed", "+" &
      number(spec.movePerTick.float * TickRate.float / WorldScale.float) &
      " tiles/s")
  if spec.kind == Consumable:
    result.description.add " Consumes one from the stack."

proc tooltipPanel*(card: DetailTooltip, anchor: GameUiPanel,
    size: Vec2): GameUiPanel =
  ## One geometry contract for drawing, hover retention and input blocking.
  let
    width = min(380.0'f, size.x - 16)
    rowCount = (card.rows.len + 1) div 2
    rowHeight = min(44.0'f, max(28.0'f,
      (size.y - 276) / max(rowCount, 1).float32))
    height = 252.0'f + rowCount.float32 * rowHeight
  GameUiPanel(origin: vec2(
    clamp(anchor.origin.x + anchor.size.x / 2 - width / 2,
      8.0'f, max(8.0'f, size.x - width - 8)),
    clamp(anchor.origin.y - height - 10, 8.0'f,
      max(8.0'f, size.y - height - 8))), size: vec2(width, height))

proc clearTooltip*(session: var TooltipSession) =
  session = TooltipSession()

proc tooltipContains*(session: TooltipSession, mouse: Vec2): bool =
  session.hover.visible and session.panel.contains(mouse)

proc updateTooltip*(session: var TooltipSession,
    targets: openArray[TooltipTarget], mouse: Vec2, size: Vec2, now: float64) =
  ## Update from ALL live anchors, including unhovered ones, once per HUD frame.
  # Expiry must precede panel hit testing, or a stale panel can suppress the
  # first frame on the next cold anchor and leave its collision map behind.
  if session.hover.expire(now):
    session.clearTooltip()
  var live = false
  for target in targets:
    if target.id == session.current.id:
      session.current = target
      live = true
      break
  if not live:
    session.clearTooltip()
  if live:
    session.panel = tooltipPanel(session.current.card, session.current.anchor, size)
  var candidate: TooltipTarget
  if not session.tooltipContains(mouse):
    for target in targets:
      if target.anchor.contains(mouse):
        candidate = target
        break
  if candidate.id.len > 0:
    session.current = candidate
    session.panel = tooltipPanel(candidate.card, candidate.anchor, size)
  discard session.hover.update(candidate.id, session.current.anchor,
    session.panel, mouse, now)
  if session.hover.target.len == 0:
    session.clearTooltip()

proc drawDetails(sk: Silky, card: DetailTooltip, anchor: GameUiPanel,
    size: Vec2, key: string) =
  ## Presentation only: visibility belongs to the target-stable session.
  let
    panel = tooltipPanel(card, anchor, size)
    width = panel.size.x
    height = panel.size.y
    at = panel.origin
    rowCount = (card.rows.len + 1) div 2
    rowHeight = min(44.0'f, max(28.0'f,
      (size.y - 276) / max(rowCount, 1).float32))
    body = at + vec2(16)
    textWidth = width - 32
  sk.pushLayer(PopupsLayer)
  sk.pushClipRect(rect(vec2(0), size))
  sk.draw9Patch("tooltip.9patch", sk.theme.tooltipPatch, at, vec2(width, height))
  let icon = GameUiPanel(origin: body, size: vec2(64))
  sk.drawWellImage(icon, card.icon, iconSize = 64)
  if key.len > 0:
    sk.drawKeyPip(icon, key)
  discard sk.drawText(
    "Bold", card.title, body + vec2(78, 2), TooltipWhite,
    maxWidth = textWidth - 78, maxHeight = 44, wordWrap = true
  )
  sk.drawLabel(card.subtitle, body + vec2(0, 72), vec2(textWidth, 22),
    TooltipGold, "Small")
  let statsTop = body + vec2(0, 104)
  for i, row in card.rows:
    let column = statsTop + vec2(
      (i mod 2).float32 * (textWidth / 2),
      (i div 2).float32 * rowHeight
    )
    sk.drawLabel(row.label, column, vec2(textWidth / 2, 14),
      TooltipMuted, "Small")
    sk.drawLabel(row.value, column + vec2(0, 15),
      vec2(textWidth / 2, rowHeight - 15), TooltipWhite, "Small")
  let description = statsTop + vec2(0, rowCount.float32 * rowHeight + 8)
  sk.drawRect(description, vec2(textWidth, 1), rgbx(96, 90, 68, 255))
  discard sk.drawText(
    "Small", card.description, description + vec2(0, 10), TooltipWhite,
    maxWidth = textWidth, maxHeight = 112, wordWrap = true
  )
  sk.popClipRect()
  sk.popLayer()

proc drawTooltip*(sk: Silky, session: TooltipSession, size: Vec2) =
  if session.hover.visible:
    if session.tooltipContains(sk.mousePos):
      sk.mouseConsumed = true
    sk.drawDetails(session.current.card, session.current.anchor, size,
      session.current.key)

proc drawAbilityTooltip*(sk: Silky, ability: Ability, rank: int32,
    anchor: GameUiPanel, size: Vec2, key: string, heroLevel = 1) =
  ## Refreshes the hovered card when its ability, rank or hero level changes.
  if cachedAbility != ability.ord or cachedRank != rank or
      cachedHeroLevel != heroLevel:
    cachedCard = abilityDetails(ability, rank, heroLevel)
    cachedAbility = ability.ord
    cachedRank = rank
    cachedHeroLevel = heroLevel
    cachedItem = NoItem
  sk.drawDetails(cachedCard, anchor, size, key)

proc drawItemTooltip*(sk: Silky, item: Item, anchor: GameUiPanel,
    size: Vec2, key: string) =
  ## Reuses the hovered item's card until a different item is inspected.
  if cachedItem != item:
    cachedCard = itemDetails(item)
    cachedItem = item
    cachedAbility = -1
  sk.drawDetails(cachedCard, anchor, size, key)
