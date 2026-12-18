# Stormcaller: normal 6.78c lightning caster

The approved Zeus mapping becomes **Stormcaller**, class ID 12. Its original
ability names are **Circuit Surge**, **Skyfire Bolt**, **Stormfield** and
**Tempest Reckoning**. The initial port added the thirteenth draft choice and
brought the roster to 52 core abilities; matches retain ten seats. That port
used gameplay 105; the homing-stun follow-up used 109 and chain catch-up uses
123. Replay container
version remains 9. Existing class and ability IDs remain unchanged. The hero currently shares Polyworld's own Arcanist model/portrait.

## Authority and source traces

Every balance value comes from the ignored `tmp/dota-6.78c/DotA v6.78c.w3x`,
SHA-256 `ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The archive, raw extracts, reference artwork and terrain remain outside git.
This is an independent implementation of functional rules using our generator
and original art. It covers the ordinary kit, without Scepter or extended ranks.

The active hero is **Hmbr**, with abilities A020, A0N5, A0JC and A29G.
Older A01X/A07C tooltip rows do not define the active passive/ultimate.
`UnitBalance`, `UnitWeapons`, `UnitData`, `UnitAbilities` and CampaignUnitFunc
supply the hero data. Normal ability SLK records and binary overrides supply
the spell data; script functions M53–MV3 supply the active helper paths.

| Property | Reference value |
| --- | --- |
| Strength | 19 + 2.3 per level |
| Agility | 11 + 1.2 per level |
| Intelligence, primary | 20 + 2.7 per level |
| Base HP / HP regeneration | 150 / 0.25 per second, before strength |
| Base attack | 20 + 1d9, plus primary intelligence |
| Attack interval / attack point / backswing | 1.7 / 0.633 / 0.366 seconds |
| Cast point / backswing | 0.4 / 0.5 seconds |
| Attack range / projectile speed | 350 / 1100 Warcraft units per second |
| Movement / turn rate / collision | 295 units per second / 0.6 / 24 |
| Day / night sight | 1800 / 800 |
| Base authored armor | 1, plus shared hero offset and agility contribution |
| Level-one / level-25 HP | 511 / 1556 |
| Level-one / level-25 mana | 260 / 1092 |
| Level-one / level-25 average attack | 45 / 109 |
| Level-one armor | 1.54 |

Normal skills train at hero levels **1/3/5/7**, ultimate at **6/11/16**.
Primary intelligence increases ordinary attack damage. Spell damage follows
learned rank; leveling the hero does not automatically amplify spell damage.
The existing shared attack-speed, attribute flooring and movement rules apply.
Exact native turning and attack/cast backswing cancellation remain shared
engine limitations rather than newly reproduced Warcraft subsystems.

## Circuit Surge — A020 and A1FM

A020 is the hero-facing native chain order: range 700, mana 65/70/75/80,
cooldown 1.75 seconds. MZ3 creates a separate e02C helper for each cast,
adds A1FM at the learned rank, and orders it to chain the selected enemy.
The helper follows the caster on a 0.05-second timer while it exists; using
separate helpers permits overlapping chains after the hero's cooldown ends.

A1FM supplies **85/100/115/145 magical damage**, **5/7/9/15 total targets**,
and **500 jump radius**. Its damage-reduction field is absent/zero, so damage
does not diminish on jumps. No binary override replaces these normal values.
The adapter strikes the selected victim after a quarter second, then selects
the nearest eligible visible enemy at each quarter-second callback. It never
revisits a hit victim, excludes buildings and spell-immune units, and stops at
the rank's target limit or when no eligible neighbor exists. Equal-distance
targets use GotA's deterministic ordering. Each cast retains its own hit list.

Native timing and target-choice interpretation is supported by the
[Warcraft ability notes](https://github.com/Cokemonkey11/wc3-ability-doc/blob/main/sources/screwthetrees-wc3-editor-ability-insight-document/2023-11-14.md)
and [initial chain damage-delay tests](https://www.hiveworkshop.com/threads/non-projectile-unit-targeted-damaging-ability-with-no-side-effects.346689/).
These interpret inherited engine behavior; they supply no replacement numbers.
Exact historical native target eligibility, caster-following dummy sight,
spell-block/orb interactions, and event priority remain adapters.

## Skyfire Bolt — A0JC and A05S ranks 1–4

A0JC is the actual unit-targeted hero spell, with **700 range**, **75/95/115/135
mana** and **6-second cooldown**. It has no ground-targeting variant. Its blank
missile art still has speed **9999** and carries a **0.01-second stun**. The
adapter quantizes that stun to one simulation step at missile arrival.

MG3 creates an e000 helper at the target's location and orders A05S at the
learned rank. That helper supplies **100/175/275/350 magical damage**. Rank
four's 350 damage, one target and free helper cast are binary overrides of the
otherwise misleading SLK row. The native chain helper adds its quarter-second
initial damage delay. The stun and delayed damage are separate events; delayed
damage does not apply a second stun.

The e000 helper lasts **three seconds**, with **1000 day/night sight**, flight
height 1000 and ANtr true sight **900**. GotA creates a fixed flying reveal at
the cast target's release position for three seconds, independent of caster
death or subsequent victim movement.

The stun carrier now advances toward the target's current position on each
30ms step, using A0JC's **9999 speed / MissileHoming=1 / blank missile art**
from HumanAbilityFunc. It launches from the caster's actual release position,
and turns when its victim moves or teleports; it is not a launch-distance
arrival timer. Arrival applies the authored 0.01s stun, rounded to one step.
The magical A05S helper keeps its independent quarter-second damage clock.
A long teleport can therefore postpone the stun until after the damage, and
the effect remains alive until both components finish. Damage completion is
recorded separately, preventing repeated nukes while a late carrier travels.
Caster death does not cancel the released carrier. A dead target removes it;
immunity at arrival blocks the stun, independently of immunity at damage time.

The existing deterministic planar projectile adapter still quantizes travel to
30ms steps and does not reproduce native launch-height offsets, substep motion
or every immunity/invulnerability event priority. Those engine details remain
unverified; the source's actual homing flag and speed are now represented.

## Stormfield — A0N5 and M93/MA3/MD3/ME3

The active passive is a dummy evasion-derived ability without authored evasion.
On each successful Q, W or R spell-effect event, MA3 calculates
`current life × (0.03 + 0.02 × learned rank)`: **5/7/9/11% current life** as
magical damage. ME3 uses **1025 radius**, not an older tooltip's rounded radius.
MD3 includes living enemy nonstructures without a vision check; invisible/fog
units and creeps qualify in the source. Units carrying A04R are excluded.
GotA has no corresponding dummy/ward category to enumerate as combat actors.

Z41 registers before the other three active spell triggers, so the passive
fires at successful release before their delayed damage. Cancelled windups do
not spend mana or trigger it. The adapter preserves fractional current life,
applies normal magical resistance/immunity, and does not affect buildings.
It reads the passive rank at release. The source uses ATTACK_TYPE_NORMAL /
DAMAGE_TYPE_MAGIC, represented by GotA's existing magical damage model.

## Tempest Reckoning — A29G and A05S ranks 5–7

A29G costs **225/325/450 mana**, has **90-second cooldown**, and is self-cast.
M73 uses the learned rank plus four; A05S's binary overrides at ranks 5–7
supply **225/350/475 magical damage** and a single victim per helper. These
are not the obsolete A07C values or the upgraded A29H ranks 8–10.

M53 enumerates enemy hero handles across the playable area, excluding two
special proxy types, without requiring fog visibility or a living-unit filter.
M63 creates an e000 helper at each location. GotA snapshots the enemy hero
cohort and reveal centers at release; dead handles can reveal their location
but cannot receive damage. Creeps and buildings are not ultimate victims.
Each living victim receives its delayed strike even if the caster dies.
The caster may use the self-cast while immune; enemy spell immunity still
blocks the damage. Only the local 1025-radius passive accompanies the global
ultimate, not a passive pulse around every remote target.

The source's dummy chain cannot damage an invisible target until the native
true-sight visibility update. GotA currently has no actual invisibility/ward
system (Nightveil's minimap hiding is a different mechanic), so that interaction
is **not ported**. The 900-radius true-sight area is exposed as `stormTrueSight`
for the eventual invisibility adapter. Scepter upgrades, illusions/proxies,
spell-block items and native visibility-update ordering remain outside this kit.

## Determinism, vision and original art

All clocks use the existing 30ms tick. Repeated chain callbacks derive from the
release timestamp, avoiding accumulated rounding drift. Released effects,
cohorts and sight timers participate in state hashes and world snapshots.
Flying reveals bypass terrain in the team fog arrays and preserve exploration
memory. Their expiry invalidates the derived vision cache so stale revealed
cells cannot survive. Rebuilds while reveals are active reset that cache only
when source/terrain/actor changes already require a rebuild; unchanged frames
reuse the existing result. The short-lived reveals therefore add some rebuild
cost; there is no claim of identical Warcraft vision quantization.

Four original colorful 128×128 RGBA ability paintings, descriptions, generation
prompts, CC0 provenance and asset hashes are stored in `polyworld_art/abilities/`
(art commit `a5e1a30`).
The hero model and portrait remain shared project assets pending bespoke art.
Both reference BASIC policies handle its targeted Q/W and self-cast R, with
class-indexed bookkeeping expanded to thirteen choices.

`test_stormcaller.nim` covers source stats, draft selection, all rank gates,
constant rank damage across hero levels, passive health fractions/range/fog,
immunity, full-damage chain bounds and visibility, staggered stun/damage, global
cohorts, caster death, flying-reveal expiry/exploration, clone/hash restoration,
real cancelled windups, mana/cooldown/charge spending and immune self-casting.
Relevant roster, policy, combat, replay, network and native frontend checks
accompany the port.

Validation completed: 41 relevant test modules and the native GotA build pass.
Scoped new-art dimensions/color, contact-sheet review, manifest hashes, unchanged
catalog coverage and LFS checks pass.

Homing follow-up regressions reproduce the old premature stun against a moving
victim, then check moving-away/closer targets, direction changes, displaced
casters, ordinary creeps, long teleports, separate damage/stun completion,
source death, immunity at arrival, lethal damage before arrival, no repeated
damage and mid-flight snapshot/hash restoration. The existing colorful Skyfire
Bolt artwork is reused. Its ranks, costs, damage and unlock gates retain the
map's values.

Follow-up validation: 10 affected test modules and the native GotA build pass.
The moving-target regression fails on the old launch-distance timer and passes
with the separate homing carrier. Gameplay version 109 protects replay rules.

## Circuit Surge catch-up follow-up — gameplay 123

The earlier chain updater processed at most one due strike in an update. If
several quarter-second callbacks were already due, its next deadline could
still be in the past. The common cast-retention check could then discard the
chain while it still had unvisited targets. The updater now processes due
strikes until its next future deadline or a real termination condition.

The existing release-anchored quarter-second timing adapter is retained; this
change does not newly infer a timer from A1FM or claim a measured historical
native cadence. A1FM's map-authored **85/100/115/145** damage, **5/7/9/15** total
targets and **500** radius remain unchanged. Every hop still uses the nearest
eligible visible enemy, deterministic ties, full damage, no revisits and a
per-cast victim list. Caster death does not cancel an already released chain.

Catch-up uses GotA's published actor/visibility state for the due strikes. It
does not reconstruct where units were at past deadlines, nor native event
priority across simultaneous damage reactions. The original target-choice,
dummy-sight and native eligibility limitations above still apply. Resolved
chains retain their ordinary impact presentation lifetime rather than being
removed with pending damage.

The BASIC guide includes the current stats and scheduler behavior. Hero and
spell names, learned-rank gates, costs and existing original colorful icons
remain unchanged. The downloaded map, extracts, terrain and reference imagery
remain ignored and untracked.

Follow-up validation: the overdue-hop regression failed on the single-strike
updater and now passes for all four Q ranks. Checks cover the full authored
target limits, full hop damage, no revisits, independent overlapping casts,
caster death, visibility, same-step idempotence and snapshot/hash reproduction.
Stormcaller, content, base, spells, abilities, replays, host, controls, tooltips,
observations, attacks and Iron Guardian passed (12 modules total), plus the
native GotA build. Archive hash, A1FM's damage/target fields, Hmbr attributes,
original card assets and embedded guide synchronization were verified.


## Helper release-rank follow-up — gameplay 134

MZ3 reads A020 rank at spell effect when assigning A1FM to the chain helper.
MG3 likewise assigns A05S from the current A0JC rank. M73 maps the ordinary
A29G release rank to A05S ranks 5–7 for global strikes. These helpers retain
those assigned ranks; later training of the hero does not change them.
The old port froze the active ranks when the 0.4s windup began.

Circuit Surge, Skyfire Bolt and Tempest Reckoning now capture effect rank when
casting finishes, before helper setup. This fixes damage on all three and the
chain's 5/7/9/15-target limit. Training during windup strengthens that cast;
training after release cannot strengthen it or extend an existing chain.
Stormfield already reads its current passive rank at release and is unchanged.
The independent stun carrier, fixed reveals, quarter-second damage clocks,
chain selection and global hero cohort retain their existing adapters. Stats,
normal rank tables and unlocks are preserved, with existing colorful icons.

This establishes the scripts' helper-rank selection. Mana payment still uses
the shared cast-start specification; native cost selection when trained during
windup remains unverified. Native chain timing/ordering limitations described
above also remain. Gameplay version 134 excludes older-rule replays; the tape
container remains 9.

Regressions train Q/W into ranks 2/3/4 and R into 2/3 during windup, then train
again after release when possible. They verify no early damage, correct delayed
damage, full chain damage with the exact target cap in a crowded group, global
hero-only targeting and exact pending-cast restore/hash replay. The new release-
rank regression fails on the old snapshot and passes after this correction.

Release-rank validation passed: Stormcaller, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Duskwarden
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. No reference archive or extracted source is tracked.


## Repeatable object, helper, script and live-pulse audit

Run `python3 games/gods_of_the_arena/tools/audit_stormcaller_spells.py`.
The authoring tool verifies the archive SHA-256, compiles current GotA content
and isolated passive-release probes, and performs **168 checks across
15 normal ranks**. It compares A020/A0JC/A0N5/A29G costs, cooldowns, cast points,
rank gates and passive flags, Q/W ranges and W's carrier stun. Unsupported
normal-rank binary overrides on these carriers or A1FM fail for investigation.

A1FM supplies Q damage and total target count. The tool resolves exact-level
A05S Ocl1/Ocl2 overrides over explicit SLK cells for W's four helper ranks and
R's helper ranks 5–7, checking damage and single-target behavior. M73 supplies
the normal ultimate's rank offset. Upgraded helper ranks 8–10 are excluded.
Missing/ambiguous selected helper cells fail rather than falling back to a
later game's values. Other recognized A05S range/cost/cooldown overrides are
outside these selected numerical comparisons; this is not a generic resolver.

MA3 supplies the passive coefficient and ME3 its radius. A compiled Circuit
Surge release invokes Stormfield against an isolated enemy creep at each
passive rank, sampling four HP values and three fractional deficits. These
**48 live pulse samples** compare actual damage in 1/10000-HP units with the
source-derived current-life coefficient. The fixture advances only the release
path, so it excludes the delayed chain damage and unrelated regeneration.
The creep receives the existing unresisted magical-damage adapter; this does
not establish the full native damage-type matrix or a reference creep port.

The tool does not prove native chain timing/target selection, hop radius,
missile speed, visibility, immunity, full trigger ordering, upgraded paths or
bit-identical Warcraft floating-point arithmetic. Dedicated functional tests
and the limitations above remain necessary. It matches selected expressions,
not complete script execution, and does not authenticate every extracted
record against the archive or resolve arbitrary binary overrides.

Validation passed: 168 audit checks, the Stormcaller functional module and the
shared 482-check hero/stat/name/unlock audit. In-memory mutations exercised
29 mismatch rejections covering compiled fields, live samples, script values,
SLK/helper overrides, target counts, gates, missing spells and unsupported
overrides. A changed nominal rank-four SLK damage cell was correctly superseded
by its binary override; a changed upgraded rank-eight helper was excluded.
Reference files were not modified. No gameplay rules, original colorful icons
or replay versions changed. The map, extracts and generated audit artifacts
remain ignored and untracked.
