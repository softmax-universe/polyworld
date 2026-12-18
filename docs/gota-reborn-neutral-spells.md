# Close-range neutral spellcasting — gameplay 189

Update: [gameplay 191](gota-reborn-neutral-waves.md) adds Briar Overseer
travelling wave attacks and its 600-mana resource pool.

Update: [gameplay 190](gota-reborn-neutral-healing.md) adds the small-camp
healer, its authored mana regeneration and a friendly mana aura.

Horn Colossus and Bramble Crusher now cast their normal-map area attacks,
with authored mana, windup, recovery, cooldown, damage and control. Players can
leave the marked area during the windup or interrupt the caster. This is the
first active neutral spell slice; it does not complete all neutral spell kits.

## Source audit

Authority: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The checksum was verified. Fresh archive extracts of the script, ability binary,
AbilityData, UnitAbilities, UnitBalance, UnitWeapons and Neutral/Human ability
strings were byte-compared with the existing research copies. Raw extracts and
the downloaded mod remain ignored and untracked.

Normal camp routines create `ncnk` in `XRO`, shared by medium and large pools,
and `nfpu` in large pool `XJO`, for neutral owner EO. Their UnitAbilities rows
contain `SCae,Awrs` and `A0WZ`, respectively. Both UnitBalance upgrade lists are
empty. The preceding passive port implements SCae separately. Fresh w3a bytes
match the audited binary parse: Awrs has no overrides; A0WZ modifications affect
level four only. Both flattened ability rows declare one level, and native
camp actors use level one.

| Rule | Ground Rupture (ncnk / Awrs, AOws) | Seismic Crash (nfpu / A0WZ, AHtc) |
|---|---:|---:|
| Initial / maximum mana | 200 / 200 | 300 / 300 |
| Mana cost | 100 | 100 |
| Cooldown | 20 seconds | 12 seconds |
| Cast point | 0.5 seconds | 0.5 seconds |
| Backswing | 0.51 seconds | 0.51 seconds |
| Radius | 250 reference units | 300 reference units |
| Magical damage | 25 | 150 |
| Hero stun | 2 seconds | none |
| Ordinary unit stun | 3 seconds | none |
| Movement slow | none | 25% for 3 seconds |
| Attack-speed slow | none | 25 percentage points for 3 seconds |

Mana comes from active `mana0`/`manaN`, not stale `realM=500`. Cast point and
backswing come from UnitWeapons `castpt`/`castbsw`, rather than attack windup.
No `regenMana` field is authored for these two rows. No unverified inherited
regeneration rate is introduced: this slice adds no mana regeneration. Other
neutral mana pools and mana-drain interoperability remain separate work.

## Combat and lifecycle

The spell pass runs after camp decisions and before unit planning, so copying
planned unit states cannot overwrite controls. Windup blocks the caster's
ordinary movement/attack planning; release applies an area hit at its current
position. Mana and cooldown commit on release, including an empty area after a
dodge. Recovery holds normal AI until the authored backswing ends. Death,
stun, silence, hex, forced movement, disabled effects and leaving the fighting
camp state cancel windup without spending mana. A root alone permits casting.

Targets are hostile ground heroes and lane actors, independent of either
navigation-side Team. The clap also requires organic targets and excludes
mechanical siege creeps; the stomp permits ground mechanical targets. Friendly neutral guards, wards, airborne/untargetable
units and spell-immune victims are excluded. An immune target cannot initiate
a cast, and immunity is checked again on release and queued damage resolution.
Damage uses the spell-defense matrix and the existing magical defenses,
including ethereal amplification and ordinary hero resistance. Stun has its
own hero/unit duration. The clap slow affects attack timing and movement,
expires normally, and participates in basic/strong dispels and existing
negative-buff removal. Hero life-state resets clear it.

Neutral spell damage has a separate `NeutralAbility` event cause and local
spell ID; it does not masquerade as a hero ability or trigger that ability's
control metadata. Spell release, mana expenditure and damage remain diagnostic
events. Casting, cooldown, resources, recovery, flashes and target slows are
included in canonical state hashes and snapshots. Gameplay version is 189;
replay container format remains 9.

The selection panel shows current/max mana and the renamed cast status.
Own amber/red rings show radius during windup and a short release flash. These
are GotA presentation aids, not imported reference effects or assets.

## Explicit AI and timing adapters

The map authors spell data but delegates ordinary neutral cast selection to
the Warcraft engine. The port starts when at least one visible eligible enemy
is inside the radius; this is a GotA policy, not a verified native target-count
threshold. Terrain visibility and concealment are checked at cast admission;
release can hit an unseen enemy inside the area. Current ground/navigation
and sampled visibility rules remain adapters. The exact native AI decision
phase, facing rules, interruption ordering and automatic backswing cancellation
are not claimed to match. Durations round up once to 30 ms simulation ticks.
Cooldowns start on release in this port.

Other active neutral abilities, complete mana restoration/drain interactions,
neutral XP and ancient camps remain unported.

## Validation

The dedicated suite checks 0.5-second admission/release, no early cost, mana
exhaustion and cooldown boundaries, damage mitigation, distinct hero/unit stun,
clap movement/attack slow and dispel, stun/silence/death interruption, immunity
at admission and during windup, radius admission and dodging, empty-area cost,
release/mana events and snapshot/hash repeatability. Existing camp, physical
profile, passive, combat, replay/host and hero suites cover shared paths, with
a native build covering selection and spell rendering.
