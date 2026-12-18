# Stormbound Knight: normal 6.78c melee kit

The existing Vanguard Knight identity is now displayed as **Stormbound Knight**.
Its reference is the user-approved Sven mapping. Hero enum ordinal 0 and ability
IDs remain stable; Q/W/E/R now contain Thunderbrand, Sweeping Edge, Rallying Cry,
and Titan's Might. Existing original character assets remain in use.

## Source and derived stats

The local map and SHA-256 recorded in `AGENTS.md` are authoritative. Source
records are `H001` and its transformed `H0CQ`, with matching attributes,
weapons and movement. `UnitBalance`, `UnitWeapons`, `UnitData`, `UnitAbilities`,
ability SLK data, binary ability overrides, normal-mode scripts and the shared
map constants were inspected. No extracted source or reference art is tracked.

| Property | Source-derived implementation |
| --- | --- |
| Primary attribute | Strength |
| Strength | 23 + 2.7 per level |
| Agility | 21 + 2.0 per level |
| Intelligence | 14 + 1.3 per level |
| Level-one HP / mana | 587 / 182 |
| Level-25 HP / mana, without training or items | 1803 / 585 |
| Level-one attack damage | 30 + 1d3 + 23 = 54–56 |
| Level-one armor | 1.94 from the shared map attribute rule |
| Movement | 295 Warcraft units/second, without automatic level growth |
| Melee range / collision | 128 / 24 Warcraft units |
| Base attack time / attack point | 1.7 / 0.4 seconds, modified by agility |
| Cast point / turn rate scalar | 0.3 seconds / 0.6 |
| Day / night vision | 1800 / 800 Warcraft units |
| Base HP / mana regeneration | 0.25 / 0.01 per second, plus shared attribute regeneration |

Terrain remains one tile per 128 Warcraft units. Simulation coordinates retain
Q16.16 tiles and the existing world-coordinate adapter. Shared level cap is 25;
normal skills learn ranks at 1/3/5/7, ultimate at 6/11/16. Players spend points;
these are eligibility gates, not automatic learned ranks. Ordinary hero levels
do not amplify spell damage. Full shared XP details and the unresolved
Attribute Bonus training migration are in [the leveling notes](gota-reborn-leveling.md).

## Four independently implemented abilities

| Slot and new name | Traced records | Normal ranks |
| --- | --- | --- |
| Q: Thunderbrand | A190; projectile and impact script paths | 100/175/250/325 magical area damage; 140 mana; 15-second cooldown; 600 cast range; 1000 projectile speed; 280 blast radius; 2-second stun |
| W: Sweeping Edge | A01K, native ANca | Passive 20/35/50/65% attack damage splash; 300 cleave radius; no mana, charges or activation command |
| E: Rallying Cry | A2IS and its scripted hidden ability bundles | 4/8/12/16 armor and 12% movement for seven seconds; 925 ally radius; 25 mana; 36/30/24/18-second cooldown |
| R: Titan's Might | A1WH, H0CQ, A0WO and A0WM/A0WE/A0WN | +100/150/200% base/primary-attribute attack damage; 25-second duration; bonus activates after the scripted 0.31-second delay; 100/150/200 mana; 80-second cooldown |

Thunderbrand homes to its selected unit. All eligible enemies in the impact
radius receive the same damage and stun; allies and structures are excluded.
The script's 280 radius takes precedence over the channel ability's 255 UI
area field. Cast interruption before the release point spends no mana and
starts no cooldown. Replacing an order, stopping, silence, stun and death all
use the shared interruptible cast path.

Cleave is a circle positioned one radius ahead of the attacker toward the
primary victim, with collision reach included. It excludes the primary victim,
allies and structures as secondary victims, and ignores secondary armor.
Native engine shape and armor behavior are inheritance, rather than values
stored by the map: supporting descriptions are [this Warcraft engine probe](https://saschb2b.github.io/open-work-work/docs/games/warcraft-3/attack-damage/)
and the [Warcraft ability notes](https://liquipedia.net/warcraft/Cleaving_Attack).
These sources explain the native operation; map A01K supplies the percentages,
radius and target filters. A new actual melee-combat regression verifies the
passive triggers from a basic hit without a spell command.

Rally affects the caster and nearby living allied heroes and creeps. Armor
combines with defensive frost armor. Its percentage movement bonus combines
additively with the existing frost movement penalty. Titan's Might multiplies
the rolled base attack and whole primary attribute; flat item damage is added
afterward. Timed effects expire, clear on hero death/respawn, clone separately
and contribute to replay hashes. Cooldowns continue while the hero is dead.

## UI, bots, icons and verification

The passive is marked automatic in the HUD and cannot be armed or cast. Hover
cards explain the four mechanics, ranks and unlocks. The base bot skips the
passive, targets Thunderbrand at an enemy, and uses its two self buffs during
combat. The hosted base policy mirror is updated with the same source.

The four runtime ability icons are full-color 128x128 fantasy paintings,
published in `polyworld_art` commit `8e45952`, with CC0 provenance, descriptions,
hashes and Git LFS pointers. They replace the initial neutral glyphs from
`ec9483b`. Individual built-in imagegen prompts and color finishing are recorded
in `abilities/reborn_color_provenance.md`. No reference game's art was used.

Validation includes the dedicated Stormbound Knight tests, content, spells,
controls, progression, shared leveling, base bot, Frost Regent, drafts,
tooltips and replay tests, plus a native client build. Replay-event builds also
exercise the event path; an invalid old sacrifice event identifier was corrected
to the existing Death event. Gameplay replay version is 94; tape format stays 9.

The current color paintings pass ability-art dimension, substantive-color and
matching-description checks. The complete square paintings were visually
reviewed at icon size; transparent-glyph padding is not applied. All nine new asset records and four staged LFS pointers were
verified, and `git lfs fsck` passed. The broader art checkout checks still have
pre-existing inventory discrepancies, oversized ignored temporary GLBs, and a
missing Pillow dependency for CharGen validation. The inventory discrepancy was
compared against HEAD and is unchanged by the new assets.

## Remaining engine parity limits

This ports the normal kit within GotA's current unit and item model, rather
than claiming a bit-exact Warcraft runtime. Durations/projectile travel use
GotA's 30ms clock (a two-second stun lasts 67 ticks). The subsequent [Duskwarden damage integration](gota-reborn-duskwarden.md)
preserves fractional cleave damage at 1/10000 HP precision.
The turn-rate scalar uses GotA steering. Native transformation visual timing,
dispels, spell block, illusions, spell immunity and special Warcraft target
categories are not fully modeled. Attribute Bonus training and reference item
stats remain separate migrations. The other eight unported heroes retain
GotA's temporary stat tables; this commit does not invent their reference data.
