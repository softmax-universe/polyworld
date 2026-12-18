# Normal 6.78c leveling rules

The local map is authoritative. This change uses its `war3mapMisc.txt` level cap,
XP thresholds, attribute conversion constants and normal ability rank metadata.
It removes GotA's automatic five-percent-per-hero-level spell amplification.

## Two separate kinds of progression

A hero level grants one skill point and the hero's authored attribute growth.
It does not directly multiply every spell's damage, healing or mana restoration.
A learned spell rank selects that spell's own numbers. An ability that explicitly
uses attack damage, remaining mana, health or another changing quantity follows
its specific formula; that is not a general spell amplification rule.

The map's ordinary conversion constants are:

| Stat | Benefit per whole attribute point |
| --- | --- |
| Strength | 19 maximum HP and 0.03 HP/s regeneration |
| Agility | 0.14 armor and 1% increased attack speed |
| Intelligence | 13 maximum mana and 0.04 mana/s regeneration |
| Primary attribute | 1 normal attack damage |

`AgiMoveBonus=0`: ordinary levels and agility do not raise movement speed.
Attribute fractions accumulate, while the engine uses whole attribute points
for derived stats. An Intelligence hero gains normal attack damage from
Intelligence; Intelligence does not inherently amplify its spell damage.

For Frost Regent, level 1→2 accumulates strength 18→19.55, agility 15→17 and
intelligence 18→21.25. The resulting whole-stat changes are +19 HP, +39 mana,
+3 attack damage, +0.28 armor and +2 attack-speed percentage points. Winterburst
rank one still deals 125 primary damage at hero level 25; learning rank four
changes that damage to 350.

## XP and skill points

All heroes can reach level 25. The local `NeedHeroXP` table contains cumulative
thresholds, including 200 for level 2, 500 for level 3, 2000 for level 6, 3200 for
level 8 and 32400 for level 25. Preserve the authored 600-XP level-10→11 interval
and 2200-XP level-11→12 interval. They must not be smoothed or replaced by a
later patch's progression.

`progression.nim` contains the independently transcribed functional numbers.
`xpForNextLevel` converts consecutive cumulative thresholds into the interval
used by GotA's within-level XP bank. Rewards can cross multiple levels. At the
cap, excess XP is discarded and the bank is zero; gold still pays normally.
Capped heroes still participate in the existing nearby XP split, matching the
map's `MaxLevelHeroesDrainExp=1` setting. The HUD shows a full XP bar at the cap.

A hero begins with one available skill point and gains one per level. Unspent
points remain banked. Normal four-rank skills unlock at 1/3/5/7; normal three-rank
ultimates unlock at 6/11/16. Costs and effects remain ability-specific.

## Scope and unresolved reference data

The shared XP, cap, skill gates, movement rule and lack of generic spell
amplification now apply across the roster. Frost Regent, Stormbound Knight, Duskwarden, Rime Huntress, Ironbolt, Cinderweaver, Grove Sentinel, Veilbinder, Nightveil and Embermaw have traced
reference attributes and rolled normal attacks. Embermaw completes the ten original
reference attribute ports. Native engine interactions still have the limits
documented in each hero's port notes. Iron Guardian adds the eleventh traced
attribute set with its authored 2 HP/s base regeneration. Venom Archer adds the
twelfth: 20 + 1.9 strength, 21 + 2.5 agility (primary), 15 + 1.8 intelligence,
and 0.25 HP/s base regeneration. Stormcaller adds the thirteenth: 19 + 2.3
strength, 11 + 1.2 agility, 20 + 2.7 intelligence (primary), and 0.25 HP/s base regeneration.
Frost Warden adds the fourteenth: 16 + 1.7 strength, 16 + 1.6 agility,
21 + 2.9 intelligence (primary), and 0.25 HP/s base regeneration.
Hexcaster adds the fifteenth: 16 + 1.7 strength, 15 + 1.5 agility,
22 + 3 intelligence (primary), and 0.25 HP/s base regeneration.

Attribute Bonus is now ported as the shared **Innate Potential** training
option. Its ten ranks grant two points to all three attributes per rank,
using the hero's existing skill points. Source inheritance, gates, commands,
derived stats and validation are documented in the
[attribute training notes](gota-reborn-attribute-training.md). Four core spells
plus ten Potential ranks can spend all 25 points at the level cap.

Kill/creep XP bounties, deny sharing, item stats and damage-type interactions are
separate migrations and are not made equivalent by replacing the XP thresholds.
The shared leveling change used gameplay version 93. The subsequent
[Stormbound Knight port](gota-reborn-stormbound-knight.md) used 94, and
[Duskwarden](gota-reborn-duskwarden.md) used 95.
[Rime Huntress](gota-reborn-rime-huntress.md) used version 96;
[Ironbolt](gota-reborn-ironbolt.md) used version 97;
[Cinderweaver](gota-reborn-cinderweaver.md) used version 98;
[Grove Sentinel](gota-reborn-grove-sentinel.md) used version 99;
[Veilbinder](gota-reborn-veilbinder.md) used version 100;
[Nightveil](gota-reborn-nightveil.md) used version 101;
[Embermaw](gota-reborn-embermaw.md) used version 102;
[Iron Guardian](gota-reborn-iron-guardian.md) used version 103;
[Venom Archer](gota-reborn-venom-archer.md) used version 104;
[Stormcaller](gota-reborn-stormcaller.md) used version 105;
[Frost Warden](gota-reborn-frost-warden.md) used version 106;
[Hexcaster](gota-reborn-hexcaster.md) used version 107; its release-aim parity
follow-up used version 108;
[Stormcaller’s homing stun](gota-reborn-stormcaller.md) used version 109;
[Cinderweaver’s wave budget](gota-reborn-cinderweaver.md) used version 110;
[Duskwarden’s fractional threshold](gota-reborn-duskwarden.md) used version 111;
[Frost Warden’s endcast cleanup](gota-reborn-frost-warden.md) used version 112;
[Stormbound Knight’s scripted projectile](gota-reborn-stormbound-knight.md) used version 113;
[Veilbinder’s fractional patients](gota-reborn-veilbinder.md) used version 114;
[Frost Regent’s scripted orb](gota-reborn-frost-regent.md) used version 115;
[Ironbolt’s field staging](gota-reborn-ironbolt.md) used version 116;
[Rime Huntress’s event refresh](gota-reborn-rime-huntress.md) used version 117;
[Grove Sentinel’s exact healing](gota-reborn-grove-sentinel.md) used version 118;
[Embermaw’s global spell effects](gota-reborn-embermaw.md) used version 119;
[Iron Guardian’s curse scheduling](gota-reborn-iron-guardian.md) used version 120;
[Venom Archer’s poison scheduling](gota-reborn-venom-archer.md) used version 121;
[Duskwarden’s Coil boundary](gota-reborn-duskwarden.md) used version 122;
[Stormcaller’s chain catch-up](gota-reborn-stormcaller.md) used version 123;
[Veilbinder’s independent poison carrier](gota-reborn-veilbinder.md) used version 124;
[Hexcaster’s retained landing callback](gota-reborn-hexcaster.md) used version 125;
[Nightveil’s release-position launch](gota-reborn-nightveil.md) used version 126;
[Nightveil’s release-rank snapshot](gota-reborn-nightveil.md) used version 127;
[Hexcaster’s release-rank snapshot](gota-reborn-hexcaster.md) used version 128;
[Frost Warden’s release-rank snapshots](gota-reborn-frost-warden.md) used version 129;
[Stormbound Knight’s release-state snapshot](gota-reborn-stormbound-knight.md) used version 130;
[Iron Guardian’s release-rank snapshots](gota-reborn-iron-guardian.md) used version 131;
[Grove Sentinel’s release-rank heal](gota-reborn-grove-sentinel.md) used version 132;
[Duskwarden’s coil/shell release ranks](gota-reborn-duskwarden.md) used version 133;
[Stormcaller’s helper release ranks](gota-reborn-stormcaller.md) used version 134;
[Embermaw’s release-time attack budget](gota-reborn-embermaw.md) used version 135;
[Frost Regent’s real-life sacrifice conversion](gota-reborn-frost-regent.md) used version 136;
[Frost Regent’s orb release snapshot](gota-reborn-frost-regent.md) used version 137;
[Veilbinder’s healing/armor release ranks](gota-reborn-veilbinder.md) used version 138;
[Stormbound Knight’s timed buff ranks](gota-reborn-stormbound-knight.md) used version 139;
[Venom Archer’s manual bonus callbacks](gota-reborn-venom-archer.md) used version 140;
[Venom Archer’s posthumous retaliation](gota-reborn-venom-archer.md) used version 141;
[Rime Huntress’s persistent proximity helper](gota-reborn-rime-huntress.md) used version 142;
[Grove Sentinel’s creep regeneration cap](gota-reborn-grove-sentinel.md) used version 143;
[Venom Archer’s shared retaliation deadline](gota-reborn-venom-archer.md) used version 144;
[Veilbinder’s carrier release position](gota-reborn-veilbinder.md) used version 145;
[Ironbolt’s ultimate release position](gota-reborn-ironbolt.md) used version 146;
[Venom Archer’s ultimate release position](gota-reborn-venom-archer.md) used version 147;
[Cinderweaver’s wave release aim](gota-reborn-cinderweaver.md) used version 148;
[Embermaw’s potion spell-effect bridge](gota-reborn-embermaw.md) used version 149;
[Embermaw’s self-cast immunity eligibility](gota-reborn-embermaw.md) used version 150;
[Veilbinder’s independent armor helpers](gota-reborn-veilbinder.md) used version 151;
[Embermaw’s portal-start event bridge](gota-reborn-embermaw.md) used version 152;
[Duskwarden’s structure attack-start boon](gota-reborn-duskwarden.md) used version 153;
[Duskwarden’s independent support-rank ledger](gota-reborn-duskwarden.md) used version 154;
[Rime Huntress’s item spell-effect bridge](gota-reborn-rime-huntress.md) used version 155;
[Iron Guardian’s aura-clock lifecycle](gota-reborn-iron-guardian.md) used version 156;
[Nightveil’s blink-haste death listener](gota-reborn-nightveil.md) used version 157;
[Frost Warden’s capped self-regeneration credit](gota-reborn-frost-warden.md) used version 158;
[Duskwarden’s deferred Coil self-cost](gota-reborn-duskwarden.md) used version 159;
[Hexcaster’s scheduled contact/landing phase](gota-reborn-hexcaster.md) used version 160;
[shared Innate Potential training](gota-reborn-attribute-training.md) advances gameplay version to 161;
the container format remains 9.

Validation covers all 25 XP boundaries, actual kill rewards crossing every
level, maximum-level overflow, skill-point gains, stat refreshes, all ability
ranks remaining invariant across hero levels, and progression/replay integration.
For inherited XP-table interpretation, the contemporary
[World Editor XP guide](https://world-editor-tutorials.thehelper.net/tutorials/forum/68382/)
describes cumulative requirements. It supplies interpretation, not substitute
balance values; every implemented XP value comes from the local map.
