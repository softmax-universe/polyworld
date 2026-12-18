# Spellcasting and healing

Every player can train Necrolytes and Warlocks at the Sanctum.
There are six researched spells, three per caster type. Flesh Bind replaces
the original Unholy Armor with healing. Necrolytes cannot cast Warlock spells,
and Warlocks cannot cast Necrolyte spells. Basic attacks are separate from these
six unlocks. Necrolytes automatically heal nearby wounded friendly units after
Flesh Bind is researched and raise visible nearby corpses after Raise Dead is
researched. Their Auto Heal and Auto Raise toggles both start enabled.

The Sanctum trains both caster types and researches every spell. Casters cost
700 gold (Necrolyte) or 1,500 gold (Warlock), with no wood. Their training
reference values are 800 and 900 frames: 16 and 18 LvD seconds using the shared
[Fast timing calibration](research.md#shared-fast-timing).

Necrolytes and Warlocks each have 40 HP, zero armor, six piercing
damage, range two, sight six, and the Soldier's walking speed of about 1.255
tiles per game second.
Necrolyte attacks have a 50-frame reference cooldown (1 second); Warlock attacks
use 60 frames (29 ticks,
approximately 1.208 seconds after rounding).

On Attack Move, Necrolytes follow behind nearby Soldiers on the same advance.
They fire at targets within range and back away if an enemy closes in. Auto Heal
keeps working during the advance. Hold Fire suppresses the bolts, and Hold
Position suppresses the automatic step back.

| Mana rule | Value |
|---|---:|
| Starting mana | 85 |
| Maximum mana | 255 |
| Necrolyte regeneration | 1 per 20 LvD ticks (about 0.83s) |
| Warlock regeneration | 1 per 40 LvD ticks (about 1.67s) |
| Basic attack | 5 mana |

Research is an independent, one-time unlock. Each spell can be researched without
buying the others. All research costs zero wood. Necrolyte spell research takes
24 seconds. Summon Spiders and Poison Cloud take 28 seconds, and Summon Daemon
takes 56 seconds. The Sanctum handles all spell research.

| Caster | Spell | Research gold | Cast mana | Target |
|---|---|---:|---:|---|
| Necrolyte | Raise Dead | 750 | 70 per skeleton, up to 3 | Nearby corpses |
| Necrolyte | Dark Vision | 1500 | 50 | Any map location |
| Necrolyte | Flesh Bind | 750 | 0.3 per HP restored, rounded up, up to 8 | Wounded friendly unit within 8 tiles |
| Warlock | Summon Spiders | 6,000 | 60 per spider, up to 4 | Near the caster |
| Warlock | Poison Cloud | 1500 | 50 | Location within 9 tiles |
| Warlock | Summon Daemon | 8,000 | 255 | Near the caster |

Select a Sanctum to research spells. Select a caster to use its spell
cards. Targeted spells require a map or unit click. Summoning and Raise Dead
act around the caster. Human players, scripts, multiplayer matches and replays
all use the same `ActionCast` command.

Dark Vision, Poison Cloud, manual Raise Dead, Summon Spiders and Summon Daemon
take **8 ticks (one third of a game second)** to cast. Moving or stopping the
caster before the spell completes cancels it. A new attempt takes the full
8 ticks. The game checks the target, mana and available space again at
completion. Only successful effects and individual summons cost mana.
Flesh Bind and automatic Raise Dead preserve movement, combat and queued orders.

Each Warlock has a **4-second cooldown (96 ticks)** after releasing Poison
Cloud. The Warlock can cast its other spells during this time. With several
Warlocks selected, the next cloud uses an available caster. A cancelled or
failed cast leaves the cooldown untouched.

Summons cannot be trained or purchased and consume no food. Their initial magic
is 255. Every 45 reference frames (22 simulation ticks), they lose one magic;
after magic runs out, each interval removes five HP. The existing Elemental role
now uses Daemon rules and is named Daemon. Skeletons and Spiders have separate
unit kinds and procedural models.

| Summon | HP | Armor | Basic / piercing damage | Attack range / sight (tiles) |
|---|---:|---:|---:|---:|
| Spider | 50 | 0 | 3 / 7 | 1 / 5 |
| Skeleton | 65 | 5 | 4 / 9 | 1 / 5 |
| Daemon | 660 | 4 | 100 / 0 | 2 / 8 |

## Flesh Bind and Auto Heal

Flesh Bind restores up to **25 HP** for **0.3 mana per HP actually restored**,
rounding the total mana charge up for each cast. One mana can restore three HP.
Restoring 25 HP costs 8 mana. It can spend the available mana on a smaller heal
and never overheals or charges for health it cannot restore.

Each Necrolyte waits **7 ticks (about 0.29 seconds)** between casts. A unit can
receive only one heal every **12 ticks (0.5 seconds)**, even from different
Necrolytes. Both limits apply to manual and automatic healing. Auto Heal skips
recently healed units and looks for another wounded target. A healed unit can
still take damage.

Eligible patients are the caster, owned units and allied units within eight tiles.
Targets must be alive, visible, wounded and outside buildings or mines. Summons
and catapults can be healed; buildings, neutral units and enemies cannot. Healing
summons restores health without extending their magic lifetime.

Every newly created Necrolyte has **Auto Heal: On**. Research Flesh Bind at a
Sanctum to unlock both manual and automatic healing. The Auto Heal button
can be toggled before research, persists across orders and shows On, Off or
Mixed for a selection. Disabling it leaves manual Flesh Bind available.

Automatic healing chooses the eligible unit with the lowest fraction of remaining
health. When patients are equally hurt, the match seed and their positions
relative to the caster break the tie. The caster heals only within its current
range and never follows a patient. Both healing modes retain movement and
queued orders, and Auto Heal works while holding position or holding fire. Invalid
casts and ticks with no eligible patient consume no mana. The toggle uses the
same authoritative command, multiplayer and replay path as other unit stances.

## Raise Dead and Auto Raise

Every newly created Necrolyte has **Auto Raise: On**. Research Raise Dead at a
Sanctum to enable it. The toggle can be changed before research, persists
across orders and shows On, Off or Mixed for a selection. Turning it off leaves
manual Raise Dead available with **H**; **T** toggles Auto Raise.

Raise Dead costs **70 mana for each skeleton successfully raised**: one costs 70,
two cost 140 and three cost 210. A newly trained Necrolyte's 85 mana can raise one;
a full 255-mana pool can raise three. There is no extra charge per activation, and
invalid corpses, blocked locations or a full unit cap consume no mana. Raised
skeletons consume no food. Both automatic and manual casting use these rules.

Eligible corpses must be mature, unconsumed, currently visible and within a
six-tile circular radius of the caster, with space for the skeleton on the corpse's
tile. Remains of ordinary units from any player can be raised. Dead summons and
catapults cannot. Current vision is required even for the caster's own dead units.
A corpse is consumed once, so multiple Necrolytes cannot raise it twice.

Auto Raise uses corpses in its current range and never chases them or replaces
current movement, combat or queued orders. Dead casters and casters inside mines
or buildings cannot raise units. When both automatic spells are enabled, Auto Heal
uses mana first, then Auto Raise uses the remainder.

Selecting a Necrolyte with Raise Dead researched shows an orb beside each visible
corpse that is ready to raise. Orbs glow twice as brightly inside casting range.
Dark Vision permanently explores a five-by-five area and briefly makes it
visible; normal fog resumes afterward.

## Sources and timing limits

- [Original Blizzard manual, Orc Necrolyte and Warlock spellbooks](https://www.bestoldgames.net/download/games/warcraft/warcraft-manual.pdf#page=69).
- [Original attack range and damage tables](https://github.com/NSArtem/warcraft-i-decompile/blob/main/analysis/symbols/mod_104b0.toml).
- [WC1 caster cooldown, sight and movement values](https://warcraft.wiki.gg/wiki/Warcraft_1_units).
- [Orc spell research and mana](https://strategywiki.org/wiki/Warcraft%3A_Orcs_%26_Humans/Orc_units).
- [Original caster creation](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/mod_2ced0/unit_create_reference.c).
- [Original mana regeneration and summon decay](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/mod_2ced0/update_unit_timers_and_resources_reference.c).

WC1-derived timings use the shared DOS Fast clock conversion, rounded up to whole
simulation ticks. Exact original animation scheduling remains unverified.
At normal live speed, a corpse becomes raisable about three seconds after
death and remains raisable for another 25 seconds. The
[Warcraft I Insider's Guide](https://www.blizzardarchive.com/pub/Misc/INSIDE.PDF#page=22)
reports those timings for its normal-speed setup. Replay playback can run at
a different speed.
The exact Dark Vision mask is unavailable, so LvD reveals the full five-by-five
square. Poison Cloud's 50-mana cost and nine-tile range are verified; its stationary
three-by-three area, one damage every quarter-second and ten-second duration are
LvD approximations, not verified original WC1 effect constants.
The cloud damages friendly and enemy units and buildings inside its area.
