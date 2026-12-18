# GotA Reborn hero port status

The approved roster has **15 playable hero choices and 60 core abilities**, with
five players per team. All approved core kits are implemented; current work is
closing specific parity gaps. This audit covers gameplay version 157 (baseline commit `fcbf1139`), replay
container 9. Gameplay now uses version 168, including shared Innate Potential
attribute training, skill-event clocks, curse cancellation, independent shell
lifetime and execution-triggered shell reactions; the base stats and skill
gates below are unchanged.

The following table is generated from the compiled GotA content, without items
or Attribute Bonus training. It is not a raw export of reference map objects.
Reference names are research labels only; the other names are player-facing.

| DotA reference | GotA hero | HP 1 / 25 | Mana 1 / 25 | Q · W · E · R |
| --- | --- | --- | --- | --- |
| Sven | Stormbound Knight | 587 / 1803 | 182 / 585 | Thunderbrand · Sweeping Edge · Rallying Cry · Titan's Might |
| Drow Ranger | Rime Huntress | 473 / 1328 | 195 / 624 | Rime Arrows · Hushfield · Sureflight Chorus · Solitary Aim |
| Lina | Cinderweaver | 492 / 1176 | 351 / 1339 | Emberwake · Flare Pillar · Kindled Tempo · Sunfire Lance |
| Omniknight | Grove Sentinel | 530 / 1727 | 221 / 780 | Renewing Burst · Runic Shelter · Withering Presence · Sanctuary Canopy |
| Phantom Assassin | Nightveil | 530 / 1366 | 169 / 481 | Numbing Shard · Umbral Step · Mist Shroud · Fatal Flourish |
| Abaddon | Duskwarden | 587 / 1803 | 273 / 897 | Grave Coil · Umbral Shell · Winterbrand · Reclaimed Time |
| Sniper | Ironbolt | 454 / 1214 | 195 / 1001 | Splinter Rain · Vital Bolt · Farwatch · Final Verdict |
| Lich | Frost Regent | 492 / 1195 | 234 / 1248 | Winterburst · Rime Mantle · Soul Tithe · Endless Winter |
| Dazzle | Veilbinder | 454 / 1290 | 351 / 1404 | Venom Thread · Last Ember · Mending Cascade · Twilight Loom |
| Ursa | Embermaw | 587 / 1898 | 208 / 676 | Faultbreaker · Ravager's Tempo · Rending Scars · Vital Furnace |
| Axe | Iron Guardian | 625 / 1765 | 234 / 728 | Iron Challenge · Searing Grudge · Reprisal Whirl · Severing Verdict |
| Viper | Venom Archer | 530 / 1385 | 195 / 754 | Caustic Bolts · Withering Venom · Barbed Scales · Virulent Sting |
| Zeus | Stormcaller | 511 / 1556 | 260 / 1092 | Circuit Surge · Skyfire Bolt · Stormfield · Tempest Reckoning |
| Crystal Maiden | Frost Warden | 454 / 1214 | 273 / 1170 | Glacial Bloom · Rime Prison · Winterwell · Shatterstorm |
| Lion | Hexcaster | 454 / 1214 | 286 / 1222 | Riftspikes · Critter Curse · Aether Leech · Soul Rupture |

Ordinary ranks require hero levels **1/3/5/7**, ultimate ranks **6/11/16**.
These are skill-point eligibility gates, not automatic spell training. Hero
levels improve attributes and ordinary attacks; there is no generic automatic
spell-damage multiplier. Individual spells retain their documented rank and
attribute interactions.

The [complete roster review](gota-reborn-roster-review.md) lists every hero's
attributes and every skill's rank-by-rank HUD values, costs, cooldowns and unlocks.
It is generated from compiled content and tooltips; it supplements the source
audit and per-hero traces rather than independently validating spell mechanics.

## Repeatable source check

From the repository root:

```sh
python3 games/gods_of_the_arena/tools/audit_hero_sources.py
```

The tool checks the downloaded archive's SHA-256 against `AGENTS.md`, compiles
current hero content, and compares it with the existing ignored extracts under
`tmp/dota-6.78c/extracted/`. It keeps generated source and binaries under `tmp/`.
It requires Nim and the project dependencies; it never downloads or changes the
reference. The downloaded archive and extracts must remain untracked.

The current run passes **482 checks**: roster size, reference-enabled flags,
primary attributes, starting attributes and growth, day/night sight, movement,
attack range/damage dice/base attack time/attack point, turn rate, base HP
regeneration, derived level-one/25 HP and mana, all 60 skill gate arrays,
distinct hero names and ability names. HP/mana derivation uses whole attributes
and `StrHitPointBonus=19` / `IntManaBonus=13` from the map's Misc data.

This check compares the extracted SLK values and supported derived stat rules.
It does not re-extract or authenticate every extracted file against the archive,
resolve arbitrary binary object overrides, or automatically prove spell damage,
cost, cooldown, targeting or native engine behavior. Per-hero notes linked from
[the mappings](gota-reborn-hero-mappings.md) retain the effective object/script
traces and functional validation for those mechanics. A passing stat audit must
not be used to replace those source investigations or tests.

Validation includes successful compilation/audit and deliberate negative checks:
a wrong archive hash, altered agility growth and obsolete 6/12/18 ultimate gates
are rejected. No gameplay rules changed in this audit, so it needs no replay
version bump or native renderer rebuild.

A separate [Frost Regent spell-object audit](gota-reborn-frost-regent.md#repeatable-spell-object-audit)
adds 92 checks of normal-rank costs, cooldowns, ranges, cast points, gates and
selected damage fields against extracted ability/helper records. It does not
broaden the general 482-check audit's scope or establish native runtime parity.

The [Cinderweaver spell/helper audit](gota-reborn-cinderweaver.md#repeatable-spell-and-passive-helper-audit)
adds 143 checks of normal active spell fields, unlocks, delayed-stun fields,
wave damage cap and twelve stack-buff helpers. Like the Frost Regent tool,
it supplements functional tests rather than claiming native runtime parity.

The [Ironbolt object/upgrade/script audit](gota-reborn-ironbolt.md#repeatable-object-upgrade-and-selected-script-audit)
adds 108 checks of normal active spell fields, nominal bash values, range upgrade,
selected field constants, missile speed and gates. Its strict expression matching
covers the researched paths; it does not establish full script/native parity.

The [Nightveil object/helper/script audit](gota-reborn-nightveil.md#repeatable-object-helper-and-selected-script-audit)
adds 112 checks of normal active spell fields, slows, haste, nominal evasion and
critical values, selected projectile/detection constants and gates. Native chance
handling and complete script execution remain outside that audit's scope.

The [Stormbound Knight spell/helper audit](gota-reborn-stormbound-knight.md#repeatable-spell-helper-book-and-selected-script-audit)
adds 132 checks of normal costs, gates, cleave, hammer fields, helper-book
bonuses/lifetimes and the pending ultimate activation delay. The common blank
armor helper's native default remains explicitly outside its numerical proof.

The [Rime Huntress effective-aura audit](gota-reborn-rime-huntress.md#repeatable-object-effective-aura-and-live-rounding-audit)
adds 838 checks of normal spell fields, gates and both 46-level aura tables,
including 368 live boundary samples. It resolves selected binary overrides;
native acquisition, out-of-table behavior and float parity remain outside scope.

The [Grove Sentinel object/script/cast-outcome audit](gota-reborn-grove-sentinel.md#repeatable-object-script-and-cast-outcome-audit)
adds 131 checks of normal spell fields, gates, signed aura values and selected
real healing, immunity-duration, armor and regeneration outcomes. It uses the
existing armor and whole-HP regeneration adapters; full native runtime parity
and extraction provenance remain outside scope.

The [Duskwarden object/helper/script/release audit](gota-reborn-duskwarden.md#repeatable-object-helper-script-and-release-audit)
adds 143 checks of normal spell fields, gates, helper bonuses and selected live
Coil, Shell and ultimate outcomes. Native poison timing, full event/damage rules
and extraction provenance remain outside this audit's scope.

The [Veilbinder object/script/live-armor audit](gota-reborn-veilbinder.md#repeatable-object-script-and-live-armor-audit)
adds 331 checks of normal spell fields, gates, selected script values, both
forty-level signed armor tables and live normal ultimate progression/expiry.
Native callback timing, full script behavior and extraction provenance remain
outside scope.

The [Embermaw object/helper/script/live-value audit](gota-reborn-embermaw.md#repeatable-object-helper-script-and-live-value-audit)
adds 220 checks of normal spell fields, gates, attack-start budget, initial
scar bonuses and nine damage helpers, including 54 live fractional-health
ultimate samples. Native Incinerate, full event/timer parity and extraction
provenance remain outside scope.

The [Iron Guardian object/script/cast-boundary audit](gota-reborn-iron-guardian.md#repeatable-object-script-and-cast-boundary-audit)
adds 172 checks of normal spell fields, gates, armor/slow helpers, taunt and
curse records, spin values and 18 live execution boundaries. Native RNG,
full event/timing parity and extraction provenance remain outside scope.

The [Venom Archer object/script/live-health-band audit](gota-reborn-venom-archer.md#repeatable-object-script-and-live-health-band-audit)
adds 292 checks of normal spell fields, gates, retaliation/resistance helpers
and 160 live hero/creep health-band samples. Native poison/orb/event parity
and extraction provenance remain outside scope.

The [Stormcaller object/helper/script/live-pulse audit](gota-reborn-stormcaller.md#repeatable-object-helper-script-and-live-pulse-audit)
adds 168 checks of normal spell fields, gates, effective helper damage/target
counts, carrier stun and 48 live fractional-health passive samples. Native
chain timing/selection and extraction provenance remain outside scope.

The [Frost Warden object/helper/script/binding/mana audit](gota-reborn-frost-warden.md#repeatable-object-helper-script-binding-and-mana-audit)
adds 170 checks of normal spell fields, gates, nova/channel values, real
hero/creep binding lifetimes and 16 live mana samples. Native root timing,
channel RNG/endcast priority and extraction provenance remain outside scope.

The [Hexcaster object/script/live-transfer audit](gota-reborn-hexcaster.md#repeatable-object-script-and-live-transfer-audit)
adds 179 checks of normal spell fields, gates, spike damage/stun/nominal flight,
selected effective landing-helper rows, hex duration and first/full-channel mana transfers. Native transformation,
siphon behavior, wave/landing phase and extraction provenance remain outside scope.

All fifteen approved core ports now have a repeatable per-hero spell audit in
`games/gods_of_the_arena/tools/`, alongside the shared stat/name/unlock audit.
Each audit covers its documented subset; this is not complete native-runtime
or whole-match balance parity.

## Art and remaining work

All 15 heroes have distinct Chargen outfits and portraits. All 60 abilities
have original icons. The five expansion heroes use the modular outfits from
`polyworld_art` commit `453aa10`. The art revision in `coworld/assets.json`
also includes 29 transparent inventory icons from `4fc24d0`. The same
presets and portraits feed the native client and browser asset pack.
See `characters/chargen/source/gota/reborn_outfits/README.md` in the art
repository for the clothing slots and build instructions.

Hexcaster's Critter Curse now renders living
transformed heroes and creeps with an original procedural spell-penguin. Its
combat rules remain unchanged. One static species is a presentation adapter;
native species selection and animated critter movement remain work. See the
[Hexcaster notes](gota-reborn-hexcaster.md). No reference transformation artwork
has been imported.

The core-kit count does not establish exact Warcraft runtime or whole-match
parity. Shared [Innate Potential training](gota-reborn-attribute-training.md) is now implemented.
Remaining systems include reference
items/upgrades, full unit categories and summons, native chance/event ordering,
aura acquisition/linger, fractional mana behavior, and the complete damage-type
versus armor-type matrix. Each hero's notes identify its specific adapters and
unresolved behavior. The existing seeded GotA map generator remains in use.
