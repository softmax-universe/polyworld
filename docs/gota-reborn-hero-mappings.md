# GotA Reborn hero mappings

These are the user-approved reference identities for the 6.78c port. Use the
local map identified in `AGENTS.md` for numbers and mechanics. The reference
names below identify research targets; player-facing hero and ability names
must be original and must not exactly reuse DotA names.

The compiled roster, renamed spells, level-one/25 pools and repeatable source
checks are in the [hero port status](gota-reborn-hero-status.md).

Port one hero per gameplay commit, with relevant validation before committing
and pushing. Preserve existing hero enum ordinals where possible.

| Existing GotA identity | Reference | Port status | Important mechanics |
| --- | --- | --- | --- |
| Stormbound Knight (formerly Vanguard Knight) | Sven | Core kit ported | Stun, cleave, team armor/movement buff, damage ultimate |
| Duskwarden (formerly Death Knight) | Abaddon | Core kit ported | Ally healing, shield absorption and explosion, dispels, damage converted to healing |
| Rime Huntress (formerly Ranger) | Drow Ranger | Core kit ported | Slowing arrows, silence, ranged-team synergy, proximity-dependent ultimate |
| Ironbolt (formerly Crossbowman) | Sniper | Core kit ported; native RNG parity unverified | Long attacks, persistent ground damage, cast-time finishing shot |
| Cinderweaver (formerly Arcanist) | Lina | Core kit ported; native edge parity unverified | Line damage, delayed area stun, targeted nuke, temporary attack/movement bonuses |
| Frost Regent (formerly Lich) | Lich | Core kit ported | Burst, defensive armor, creep sacrifice, bouncing ultimate |
| Grove Sentinel (formerly Druid Warden) | Omniknight | Core kit ported; native aura timing adapter | Melee attacks, healing, spell immunity, physical protection |
| Veilbinder (formerly Warlock) | Dazzle | Core kit ported; native ordering adapter | Healing, damage over time, death prevention, armor manipulation |
| Nightveil (formerly Demon Hunter) | Phantom Assassin | Core kit ported; native chance/visibility adapter | Dagger, blink strike, evasion, critical hits |
| Embermaw (formerly Berserker) | Ursa | Core kit ported; native orb/timing adapter | Repeated attacks stack damage on each victim, health-based old ultimate |

Warlock was also a DotA hero name; its player-facing identity is now Veilbinder. Frost Regent already has distinct ability names; its completed
core mechanics and remaining limitations are documented in
[the Frost Regent port notes](gota-reborn-frost-regent.md).

## Expansion after the existing ten

| Proposed GotA identity | Reference | Important mechanics |
| --- | --- | --- |
| Iron Guardian — core kit ported | Axe | Forced attacks, reactive spins, execution threshold |
| Venom Archer — core kit ported | Viper | Poison effects, missing-health damage |
| Stormcaller — core kit ported | Zeus | Chain lightning, global damage and visibility |
| Frost Warden — core kit ported | Crystal Maiden | Mana support, root, area slowing, interruptible stationary ultimate |
| Hexcaster — core kit ported | Lion | Line stun, hex, interruptible mana drain, targeted burst |

Popularity is a secondary roster consideration; these choices primarily match
GotA identities and keep implementation manageable. This table does not claim
historical pick-rate rankings. All five expansion core kits are implemented, bringing the approved roster to
15 heroes / 60 core abilities. Native-engine limitations remain documented per hero.

Stormbound Knight source traces, validation and remaining engine limits are in
[its port notes](gota-reborn-stormbound-knight.md).

Duskwarden source traces, validation and remaining engine limits are in
[its port notes](gota-reborn-duskwarden.md).

Rime Huntress source traces, controls and remaining engine limits are in
[its port notes](gota-reborn-rime-huntress.md).

Ironbolt details and remaining native-engine differences: [port notes](gota-reborn-ironbolt.md).

Cinderweaver details and remaining engine differences: [port notes](gota-reborn-cinderweaver.md).

Grove Sentinel details, immunity model and native aura limits: [port notes](gota-reborn-grove-sentinel.md).

Veilbinder details, source scripts and native ordering limits: [port notes](gota-reborn-veilbinder.md).

Nightveil details, source traces and native chance/visibility limits: [port notes](gota-reborn-nightveil.md).

Embermaw details, source traces and native orb/timing limits: [port notes](gota-reborn-embermaw.md).

Iron Guardian details, source traces and native order/engine limits: [port notes](gota-reborn-iron-guardian.md).

Venom Archer details, source traces and native poison limits: [port notes](gota-reborn-venom-archer.md).

Stormcaller details, source traces and native vision limits: [port notes](gota-reborn-stormcaller.md).

Frost Warden details, source traces and native channel/aura limits: [port notes](gota-reborn-frost-warden.md).

Hexcaster details, source traces and native transformation/drain limits: [port notes](gota-reborn-hexcaster.md).
