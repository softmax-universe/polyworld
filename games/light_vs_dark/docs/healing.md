# Orc spellcasting

Both player appearances use the WC1 Orc caster roster: Necrolytes and Warlocks.
There are six researched spells in the Orc faction: three per caster type.
Necrolytes cannot cast Warlock spells, and Warlocks cannot cast Necrolyte spells.
Basic attacks are separate from these six unlocks. There is no automatic healing.

The Church trains both caster types and researches every spell. Casters cost
700 gold (Necrolyte) or 900 gold (Warlock), with no wood. Their training
reference values are 800 and 900 frames: 16 and 18 LvD seconds using the shared
[Fast timing calibration](research.md#shared-fast-timing).

Both appearances use identical Orc caster stats: 40 HP, zero armor, six piercing
damage, range two, sight three, and walking speed approximately 1.049 tiles per
second, including LvD's 20% boost over the original WC1 Fast-setting baseline.
Necrolyte attacks have a 50-frame reference cooldown (1 second); Warlock attacks
use 60 frames (29 ticks,
approximately 1.208 seconds after rounding).

| Mana rule | Value |
|---|---:|
| Starting mana | 85 |
| Maximum mana | 255 |
| Regeneration | 1 per 40 reference frames / 20 LvD ticks (about 0.833s) |
| Basic attack | 5 mana |

Research is an independent, one-time unlock. Each spell can be researched without
buying the others. All research costs zero wood. Necrolyte spell research takes
1200 reference frames (24 LvD seconds); Warlock spell research takes 1400
(28 LvD seconds), all at the Church.

| Caster | Spell | Research gold | Cast mana | Target |
|---|---|---:|---:|---|
| Necrolyte | Raise Dead | 750 | 70 per skeleton, up to 3 | Nearby corpses |
| Necrolyte | Dark Vision | 1500 | 50 | Any map location |
| Necrolyte | Unholy Armor | 3000 | 125 | Visible living unit within 8 tiles |
| Warlock | Summon Spiders | 750 | 60 per spider, up to 4 | Near the caster |
| Warlock | Poison Cloud | 1500 | 50 | Location within 9 tiles |
| Warlock | Summon Daemon | 3000 | 255 | Near the caster |

Select a Church to research spells. Select a caster to use its spell
cards. Targeted spells arm a map/unit click; summoning and Raise Dead act around
the caster. Mana is spent only on successful casts or successful individual
summon placements. Invalid targets, missing research, insufficient mana and
blocked summon space do not charge mana. Spell commands use ActionCast in the
same human/script/network/replay path. Casts are immediate, not queued training.

Summons cannot be trained or purchased and consume no food. Their initial magic
is 255. Every 45 reference frames (22 simulation ticks), they lose one magic;
after magic runs out, each interval removes five HP. The existing Elemental role
now uses Daemon rules and is named Daemon. Skeletons and spiders have separate
unit kinds and procedural models.

Unholy Armor lasts 1000 reference frames (20 LvD seconds), preventing damage. It
reduces target HP to one when HP is at most 30, otherwise halves HP, rounding
down. Dark Vision permanently explores a five-by-five area and briefly makes it
visible; normal fog resumes afterward. Raise Dead consumes eligible corpses
within a six-tile radius, so a corpse cannot be raised twice. Selecting a
Necrolyte with Raise Dead researched shows an orb beside each visible corpse
that is ready to raise. Orbs glow twice as brightly inside casting range.

## Sources and timing limits

- [Original Blizzard manual, Orc Necrolyte and Warlock spellbooks](https://www.bestoldgames.net/download/games/warcraft/warcraft-manual.pdf#page=69).
- [Original attack range and damage tables](https://github.com/NSArtem/warcraft-i-decompile/blob/main/analysis/symbols/mod_104b0.toml).
- [WC1 caster cooldown, sight and movement values](https://warcraft.wiki.gg/wiki/Warcraft_1_units).
- [Orc spell research and mana](https://strategywiki.org/wiki/Warcraft%3A_Orcs_%26_Humans/Orc_units).
- [Original caster creation](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/mod_2ced0/unit_create_reference.c).
- [Original mana regeneration and summon decay](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/mod_2ced0/update_unit_timers_and_resources_reference.c).
- [Original Unholy Armor](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/spell/spell_unholy_armor_reference.c).

Literal seconds use the shared DOS Fast clock conversion, rounded up to whole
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
