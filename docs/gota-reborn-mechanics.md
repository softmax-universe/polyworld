# GotA Reborn mechanics

Gameplay version 169 integrates the mechanics with Reborn revision aa980d38.
The reference is the
normal 5v5 map identified by the SHA-256 in AGENTS.md, verified before this
work. The [original audit](gota-reborn-gameplay-baseline.md) describes an older
revision. This branch uses original GotA items, models and generated terrain.
The numbers below distinguish implementation choices from traced map rules.

## Playing the new mechanics

- Use **U** to spend a skill point on +2 to all attributes. The BASIC and replay
  equivalent is levelAbility(4). Ten ranks are available at odd levels from 1.
- Use **J** to fortify the team for five seconds. The team shares a five-minute
  cooldown. Use an explicit attack order to deny an exposed allied tower below
  10% HP. Bring lane creeps to break base defenses.
- The [shop guide](gota-reborn-items.md) lists all 29 items and their prices.
  Complete a recipe or pay for missing components. Use Prism Striders to
  switch attributes, Tidewalkers to restore team mana or Veil Pearl to
  gain five seconds of spell immunity.
- Buy away from the keep to request the shared courier. A nearby enemy can
  intercept it, delaying delivery by three minutes. A dead hero can shop at base.
- Activate Watch Ward or Reveal Ward to place one at your feet. Approach a
  revealed enemy ward to remove it. Wards also block neutral camp spawns.
- Pull neutral groups out of their spawn area before a minute boundary to
  stack them. Ordinary camps first appear 30 seconds after battle starts.
- Defeat the River Guardian for team gold. Walk onto its dropped relic for
  one revival at the death location after five seconds. The relic expires
  six minutes after the kill.
- Walk onto a river rune to use it or store it in a River Flask. Activate the
  flask to release a stored rune or drink a charge. Spawn and rune pickup refill
  three charges. A drink restores 135 HP and 70 mana over three seconds.
  Damage interrupts recovery. Stored runes release after two minutes of living time.

## Hero-kill gold follow-up

Gameplay 171 replaces flat player hero-kill gold with the map-derived level
bounty, shutdown bonus, first blood and nearby ally gold. See the
[hero-kill economy trace and limits](gota-reborn-hero-kill-economy.md). Hero-kill
XP now uses [nearby native-plus-script sharing in gameplay 196](gota-reborn-hero-kill-xp.md);
gameplay 174 adds the team-unit gold distribution below.

## Boss progression follow-up

Gameplay 172 adds the map-derived five-minute River Guardian health, attack
and self-armor progression, including elapsed scaling on respawn. See the
[boss progression trace and adapters](gota-reborn-boss-progression.md).

## Backdoor defense follow-up

Gameplay 173 adds sampled wave presence, 75% ordinary / 25% illusion damage
under backdoor protection, and 90 HP restoration pulses that preserve damage
from legitimate pushes. See the [backdoor trace and geometry adapters](gota-reborn-backdoor-defense.md).

## Team-unit hero-kill economy follow-up

Gameplay 174 adds recent-attacker attribution and bounty distribution for
lane-creep/tower hero kills, including separate first-blood pools and proximity
gold. See the [team-unit economy trace and adapters](gota-reborn-team-kill-economy.md).

## Combat classes and extended effects follow-up

Gameplay 175 adds all attack/defense categories. Gameplay 176 adds reusable
disarm, sleep, cyclone, hidden banishment, ethereal, physical/spell immunity,
fade/detection and terrain-aware forced movement, with classified dispels.
These are engine capabilities, not additional hero kits. See the
[implementation policies and verification limits](gota-reborn-combat-effects.md).

## Tower economy follow-up

Gameplay 177 adds tier-based global tower gold, reduced deny payouts and a
separate hero last-hit bounty. See the [source trace and wallet rules](gota-reborn-tower-economy.md).

## Barracks siege follow-up

Gameplay 178 adds source-derived melee/ranged barracks health, distinct armor,
ordinary regeneration and native-style bounty dice. See the
[barracks trace and timing adapter](gota-reborn-barracks-siege.md).

## River rune follow-up

Gameplay 179 adds independent rune buffs, corrected durations/restoration,
full-resource cleanup and non-repeating spawn history. See the
[rune source trace and illusion limits](gota-reborn-river-runes.md).

## Reference and adaptation notes

| System | Implemented behavior and limits |
| --- | --- |
| Waves and barracks | One 3 melee + 1 ranged opening wave per lane and team, default interval 30 seconds. Paired halls correspond to melee then ranged in layout order. Enemy hall loss empowers new units of that type. All six losses cap both upgrades. The map's R00C and R00D tables give empowered ranged +18 HP/+3 damage and melee +19 HP/+2 damage per level, capped at 30. |
| Damage | All eight defense classes and seven attack categories are supported. Five full rows come from map Misc data; inherited Hero/Spells rows retain documented adapters. Siege creeps use fortified defense, the boss uses Heavy/Chaos, and all ordinary camps use 26 source-based physical creature profiles across small, medium and large pools; six source passive abilities add immunity, criticals and friendly damage/speed/armor/regeneration auras. See [combat classes](gota-reborn-combat-effects.md). |
| Economy | 603 starting gold and 1 every 800 ms. Hero-kill and tower team rewards feed the reliable balance; the native-style tower last-hit bonus is unreliable. Shopping spends unreliable gold first, buyback spends reliable first. Death costs up to 30 per level from unreliable funds. Player hero-kill bounties, shutdowns, first blood and nearby gold follow the traced normal map paths. Lane/tower finishes credit one recent attacker, split among multiple recent attackers, or share across the team. Tower destruction grants 264/312/358/405 to each opposing player by tier, or 100/120/140/160 on a deny; a hero last hit also rolls 98 + 2d51. Barracks use a separate unreliable 350 + 2d10 last-hit bounty with no tower team grant. |
| Items | Recipes, prices and active effects are a limited GotA catalog. There is no full reference shop tree. |
| Towers and ancient | The map's etol and unpl balance records both give 4250 HP, 15 armor and 3 HP/s. Towers use the audited roll ranges and attack intervals rounded up to simulation ticks. Both barracks have 1500 HP and 2.5 HP/s ordinary regeneration; melee armor is 15 and ranged armor is 5. |
| Death and buyback | Four seconds per level, six-minute buyback cooldown and next-50 price buckets from the audit. Special hero and item exceptions remain separate. |
| Vision | Timed vision and detection wards use GotA prices and radii. Detection covers concealment and wards. Removal uses proximity instead of a targetable ward health bar. |
| Boss | n00L supplies 7500 HP, 20 HP/s, 3 base armor and 65 base damage. R00F adds 500 HP and 10 base damage every five minutes, capped at ten research levels; A142 adds 0.5–5 self armor. Respawns inherit elapsed growth. The boss also casts a [source-based area slam](gota-reborn-boss-slam.md) with 70 magic damage and 50% movement/attack slowing, plus [Titan Impact](gota-reborn-boss-bash.md): 15% chance for 50 magical bonus damage and a 1.65-second stun on a surviving attack victim. [Rune Carapace](gota-reborn-boss-spell-block.md) absorbs one eligible hostile unit-targeted cast every 15 seconds, with explicit release-phase and eligibility adapters. The camp retains generated placement, normal neutral targeting and a ten-minute respawn. Automatic relic pickup, boss abilities and later drops do not reproduce the full encounter. |
| Jungle | The map registers the opening 30-second event and recurring minute event near script line 25990. GotA uses circular three-tile spawn checks and shared group leashes. Ordinary camps select among six small, five medium and five large source pools with individual combat stats and bounty dice; paired seed/minute rolls preserve generated-map symmetry. Horn Colossus and Bramble Crusher also cast source-based area stun/slow spells with mana and cooldowns. Briar Overseer launches a [travelling ground wave](gota-reborn-neutral-waves.md). Thicket Keeper has a targeted heal and friendly mana regeneration; see [neutral healing](gota-reborn-neutral-healing.md). Supported neutral pools can be [siphoned and queried by policies](gota-reborn-unit-mana.md). See [small camps](gota-reborn-small-camps.md), [medium/large camps](gota-reborn-large-camps.md) and [neutral spells](gota-reborn-neutral-spells.md). |
| Siege and growth | Siege on every seventh wave. Normal upgrades every 450 seconds. The script count timers use battle seconds 999, 1999, 2699 and 2999. Effects on existing units and the exact first affected wave are interpretations. Siege uses enlarged ranged art and one weapon. Choose a longer match to see late growth beyond the default 20 minutes. |
| XP and denies | Hero kills use the [inherited victim-level pool plus T11 supplement](gota-reborn-hero-kill-xp.md), shared among eligible heroes within 1225; level-capped heroes still drain shares. Remote killers receive no fallback XP. The map's RD1 and RE1 routines near line 13045 divide 36 melee or 18 ranged XP by nearby recipients at range 1225. Ordinary 62/41/88 XP and siege bounty are provisional pending engine verification. Neutral rewards retain GotA's last-hit bonus. |
| Delivery | One flying delivery at a time per team with automatic routing and proximity interception. There is no separately controlled courier, stash or secret shop. |
| Runes | Opening spawn and 120-second checks suppress consecutive repeated types and preserve uncollected runes. Different buffs coexist with map-derived lifetimes; Renewal restores 3000 HP / 2000 mana over 30 seconds and ends when both fill. Generated sites and full illusion behavior remain adapters. Echoes creates two 75-second fighters with 35% sampled damage using lane AI. |
| Defenses | h07C and h07E specify five seconds and five minutes. GotA blocks damage during fortification. Defended non-outer structures sample wave presence every five seconds, take 75% ordinary / 25% illusion damage under protection, and restore 90 HP each second below a permanent push-damage ceiling. Generated 900-unit regions adapt the reference rectangles; base structures share one flag. |
| Attributes | Aamk declares ten ranks and +2/+4/+6 in its initial data. The level-six value of 12 follows the fourth SLK column and the surrounding override series. Odd-level gates are an assumption pending native engine confirmation. |

The tests exercise GotA's deterministic simulation. No live Warcraft runtime
comparison or rendered multiplayer playthrough has been performed.
