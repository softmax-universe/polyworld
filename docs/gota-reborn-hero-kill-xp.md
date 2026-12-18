# Hero-kill experience — gameplay 196

Hero kills no longer give a flat 150 XP exclusively to the killer. Nearby
eligible heroes now receive the inherited hero-victim award divided among
them, plus the map's scripted per-recipient supplement. Ordinary creep and
tower finishes use the same nearby selection; gold attribution remains
independent. No heroes, items or generated terrain are added.

## Map authority and inherited defaults

Reference: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The checksum was verified. Fresh `war3mapMisc.txt` and `scripts/war3map.j`
extracts match the earlier research byte for byte. The archive does not contain
`Units/MiscGame.txt` or its Custom_V1 variant, and map Misc does not override
GrantHeroXP or its A/B/C recurrence. Do not mistake inherited values for
explicit values authored by this map.

The inherited hero-victim XP table is **100, 120, 160, 220, 300** for levels
1–5, followed by **+100 per level**, giving 400 at six and 2300 at 25.
[Blizzard's hero basics](https://classic.battle.net/war3/basics/heroes.shtml)
documents the stock hero-victim awards through level ten.
The historical [stock gameplay-constant listing](https://www.hiveworkshop.com/threads/changing-gameplay-constants-for-roc-maps.149065/)
specifies GrantHeroXPFormulaA/B/C = 1/0/100 and the recurrence
`f(level) = A*f(level-1) + B*level + C`. These resolve engine inheritance;
they supply no replacement for an authored map override.

The map's actual Misc settings are:

| Field | Map value | Effect |
| --- | --- | --- |
| HeroExpRange | 1225 | Nearby XP radius |
| GlobalExperience | 0 | No fallback award to a remote killer |
| BuildingKillsGiveExp | 1 | Team tower finishes can generate nearby XP |
| MaxLevelHeroesDrainExp | 1 | Level-25 heroes count in the sharing divisor |
| MaxHeroLevel | 25 | Recipients cannot accumulate beyond the cap |

The normal player setup calls SetPlayerHandicapXP with 1. Separate mode setup
uses 1.5; this change implements normal 5v5, not that accelerated mode.

## Authored supplement

T31 invokes T11 for enemy kills other than neutral-hostile Player(12).
T11 enumerates within `1200+25` using I61, counts recipients through T01,
and TI1 calls AddHeroXP with the following amount **for each recipient**:

| Eligible nearby heroes | Script XP per hero, victim level L |
| --- | ---: |
| 1 | 120 + 20L |
| 2 | 90 + 15L |
| 3 | 30 + 7L |
| 4 | 20 + 5L |
| 5 | 15 + 4L |

This is added to, rather than divided as part of, the inherited award.
For example, a level-one victim gives 240 XP to one nearby hero, or 155 each
to two nearby heroes. A level-six victim gives 640 solo or 205 each to three.
The direct killer is included only when nearby and eligible. Recent damage
credit and first blood affect gold, not this recipient selection.

I61 requires a living enemy hero, excludes A04R, structures, and ordinary
ancient exceptions; T01/TI1 exclude special proxy IDs. GotA retains its existing hex-XP exclusion; that policy is not a recovered
identity between hex and the generic A04R exclusion marker. Exact native
hex eligibility, generic suppression markers, illusions/proxy recipients
and ownership exceptions remain integration limits.

## Integration and limits

The native portion uses equal integer shares, rounded down per recipient per
kill; there is no carried native-XP fraction or remainder lottery. The script
supplement is already integer-valued. Exact native rounding and event ordering
have not been compared against a live Warcraft runtime. No stock town-hall
single-hero bonus is introduced. These remain engine integration limits.

The existing same-navigation-layer filter and pre-combat alive mask preserve
GotA's deterministic simultaneous-turn model. The source map uses planar
native enumeration; cross-layer selection is an adapter. Max-level recipients
still reduce others' shares, but gain no XP themselves. Existing progression
clamping, level-up attributes, health/mana updates and skill points are reused.

XP shares are computed once before awards and folded into the existing
per-recipient gold/reward calls. A reassigned team-unit killer cannot receive
its XP twice. Floating rewards coalesce by recipient/victim, and positive XP
events link to the existing death event. Denies, neutral kills, prevented
deaths and pending relic revivals grant no opposing-team hero-kill XP.
A dead remote projectile owner can keep gold credit while living nearby allies
gain the XP. No last-hit XP bonus or global remote award is invented.

No persistent state is added. Existing XP/level/hash/snapshot fields carry the
result. Gameplay version is 196; replay container remains 9. The downloaded
archive and raw extracts remain ignored and untracked.

## Validation

The new suite checks inherited level 1–10/25 awards, all five recipient counts
at victim levels 1/6/25, exact range boundaries, remote/dead killers,
dead/allied/hex/layer exclusions, no-recipient behavior, capped recipients,
exact progression caps, creep/tower finishes, deny/neutral/prevention/revival
exclusions, reward presentation, positive typed events, storage permutations
and deterministic snapshot resimulation.

Existing event and reward fixtures now expect 155 each for two nearby heroes
at a level-one kill. The leveling fixture isolates one living allied recipient
and expects the 239 XP remainder after crossing a threshold from one XP short.
The simultaneous-death fixture also replaces its obsolete flat 100-gold
expectation with the existing deferred bounty/first-blood/death-cost rules.
Related economy, progression, combat, replay/host and boss checks plus the
native game build cover the shared reward path. Creep/neutral/structure XP
pools and their remaining documented adapters are separate work.
