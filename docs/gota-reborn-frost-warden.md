# Frost Warden: normal 6.78c frost support

The approved Crystal Maiden mapping becomes **Frost Warden**, class ID 13,
with **Glacial Bloom**, **Rime Prison**, **Winterwell** and **Shatterstorm**.
The original port brought the roster to 14 choices / 56 abilities; all fifteen
approved heroes are now core-ported, with ten match seats. Existing enum IDs
stay unchanged. The original port used gameplay 106; endcast cleanup uses 112.
The replay container remains version 9.
The hero currently shares Polyworld's own Arcanist model and portrait.

## Authority and source traces

All authored balance values come from the ignored `tmp/dota-6.78c/DotA v6.78c.w3x`,
SHA-256 `ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The archive, extracted scripts/tables and reference terrain/art remain outside
git. Functional rules are independently implemented over our generated maps.
Normal ranks are covered; Scepter and extended ranks are excluded.

The active hero **Hjai** has A1E9, A04C, AHab and A03R. UnitBalance,
UnitWeapons, UnitData, UnitAbilities and CampaignUnitFunc supply its stats.
A01D is the nova helper; A10T is the ordinary ultimate's slow helper.
T52/T62/T72/T92, TB2 and TD2/TE2/TF2 implement the scripted parts.

| Property | Reference value |
| --- | --- |
| Strength | 16 + 1.7 per level |
| Agility | 16 + 1.6 per level |
| Intelligence, primary | 21 + 2.9 per level |
| Base HP / regeneration | 150 / 0.25 HP/s, before strength |
| Base attack | 15 + 2d4, plus intelligence; level-one 38–44 |
| Attack interval / point | 1.7 / 0.55 seconds |
| Cast point / backswing | 0.3 / 2.4 seconds |
| Attack range / projectile speed | 600 / 900 Warcraft units per second |
| Movement / turn rate / collision | 280 units per second / 0.5 / 24 |
| Day / night sight | 1800 / 800 |
| Level-one / level-25 HP | 454 / 1214 |
| Level-one / level-25 mana | 273 / 1170 |
| Level-one / level-25 average attack | 41 / 110 |
| Level-one armor | 1.24, from agility and shared hero offset |

All ordinary skills train at hero levels **1/3/5/7**; ultimate at **6/11/16**.
Hero levels grant attributes and primary-attribute attack damage. Spell damage
follows skill rank, without automatic hero-level amplification. Shared engine
limits on exact turning, animation backswing and order cancellation remain.

## Glacial Bloom — Crystal Nova, A1E9 / A01D

The active ground-targeted order has **700 range**, **400 area**, mana
**100/120/140/160** and **15s cooldown**. TB2 creates a dummy at the selected
point, gives it A01D at the learned rank and orders it to nova itself.
The helper's area damage is **100/150/200/250 magical damage**, with
**3.5/4/4.5/5s** frost duration. It does not add a primary-target bonus to the
enemies around the dummy. Neither active nor helper has binary overrides.

The map's `FrostMoveSpeedDecrease=0.3` and `FrostAttackSpeedDecrease=0.2`
supply **30% movement / 20% attack slow**. The implementation uses a shared
frost category with the existing Frost Regent slow and the ordinary channel
slow, rather than adding identical frost penalties together. It supports casts
into fog, excludes allies/buildings, and blocks damage/slows on immune units.
Exact native buff priority with every other slow remains a shared adapter.

## Rime Prison — Frostbite, A04C / AEer

The active native Entangling Roots row supplies **70 magical damage per second**,
**500 range**, **10s cooldown**, mana **115/125/140/150**, hero duration
**1.5/2/2.5/3s** and ordinary nonhero duration **10s**. No binary override replaces
those values. The target cannot move or perform ordinary attacks, but can cast
in-range spells. Disarm is separate from silence; no silence flag is applied.
Both hero and creep attack planning respect that disarm.

The native periodic-damage clock is adapted as an initial 70-damage pulse and
one-second pulses strictly before expiry: 140/140/210/210 raw hero damage and
700 against an ordinary creep. The later 0.5-second/50-damage implementation is
not used. The legacy interval interpretation is supported by the
[6.82 change report](https://howdoiplay.com/warding/682.pdf); the map supplies
DPS and durations. Exact native timer/expiry ordering is not established by
that report and remains an engine adapter.

Recasting replaces the victim's previous binding. Supported dispels and magic
immunity remove it; its released damage persists if the caster dies. The
existing shared RootControl interrupts portal scrolls. Native entangle/ensnare
buff incompatibilities, ancient immunity, spell resistance of level-six-plus
creeps, invisibility and special unit categories are not fully modeled. GotA's
current creep actors lack those reference levels/categories; the ten-second
rule applies to its ordinary creep actors rather than inventing camp levels.

## Winterwell — Brilliance Aura, AHab and TD2/TE2/TF2

AHab supplies a flat **1/1.5/2/2.5 mana per second** and **99999 radius**,
including allies and self. It is a flat bonus, not a percentage multiplier.
GotA applies the strongest living allied provider's rank globally to heroes.
Its current creeps have no mana pool; mana-bearing reference summons/creeps
are not introduced by this port. Multiple providers do not stack their aura.

The extra self regeneration is scripted. On first learning AHab, TE2 starts a
**0.25s repeating timer**. TD2 re-reads rank and, while the hero lives, adds
`(0.5 + 0.5 × rank) × 0.25` mana. This exactly doubles the normal-rank aura on
her own hero: **2/3/4/5 mana per second** total, before ordinary regeneration.
The timer phase survives death; dead callbacks do not restore mana. A weaker
caster can receive a stronger allied aura while retaining her own extra pulse.
Fractional pulse credit is preserved below capacity in the deterministic integer
mana model. Credit that would overflow a full pool is discarded, not banked
for later spending. Reaching full mana through restoration or revival also
clears that credit without restarting the quarter-second phase.

Native aura refresh/linger is not supplied as an authored field in this row.
The port uses an explicit **GotA adapter: immediate acquisition and two-second
linger** after a provider disappears, retaining the strongest lingering rank
before falling back to a weaker source. It is not claimed to reproduce the
native 2–4 second refresh-dependent behavior; see the
[legacy aura discussion](https://www.hiveworkshop.com/threads/remove-aura-now.252394/).
The fixed linger is an implementation choice, not a number extracted from AHab.
The first scripted callback now starts on the successful first-rank learning
command; see the gameplay 162 follow-up below.

## Shatterstorm — Freezing Field, A03R and T52/T62/T72/T92

Normal A03R is a **seven-second channel**, costing **200/400/600 mana** with
**150/120/90s cooldown**. T92 snapshots rank and starts a **0.10s timer**.
T72 visits rotating quadrants: its first evaluation chooses **90–180 degrees**,
then 180–270, 270–360 and 0–90. Each callback samples angle uniformly within
that quadrant and distance uniformly from **140 to 710**, not uniformly by area.
The explosion center follows the caster's actual position at each callback.

T52 deals **105/170/250 magical damage** to eligible enemies within **230+25 =
255 radius** of each explosion. This is per explosion, not total damage or
DPS. T72 also refreshes a slow on enemies within **710** of the caster. The
ordinary helper A10T rank one supplies **30% movement / 20% attack slow** with
**one-second duration**. A2S6 and the fourth 310-damage explosion row are upgraded
paths and are not used. Script filters exclude structures, A04R dummy actors
and most ancient units; the unsupported category exceptions remain noted above.

The adapter emits 70 scheduled explosions, rounding callbacks from the original
release timestamp to 30ms steps without accumulated period drift. At the exact
seven-second boundary, native endcast-versus-timer priority could yield a
different final callback; this adapter deliberately resolves the scheduled
seventieth callback before natural completion. Native endcast also runs the slow
and random-selection preamble without creating an explosion. The follow-up
now reproduces that cleanup on interruption and natural completion. Polyworld's
deterministic RNG and fixed-point angle table do not match Warcraft's random sequence or float math.

The channel holds the hero in its casting state. Movement/attack/stop orders,
recasting, stun, silence, taunt and death end it. Root alone does not silence the
hero or automatically end this adapter's channel. Costs are spent once at
successful release and are not refunded on interruption. Self-casting is allowed
while immune, while enemy immunity still blocks damage and slow. Both BASIC
interfaces expose the remaining channel through their existing channel field;
the reference policies therefore wait rather than issuing a fresh combat order.
Native item-specific noninterrupting cast rules and exact endcast event ordering
remain shared engine limits. One-second slow lingers after interruption.

## Original art and validation

Four original colorful 128×128 RGBA paintings, descriptions, generation prompts,
CC0 provenance and manifest hashes are in `polyworld_art/abilities/`
(art commit `fad2f38`).
The hero model and portrait remain shared project assets pending bespoke art.

`test_frost_warden.nim` checks stats, draft selection, rank gates, nova boundaries,
fog and frost-category stacking, hero/creep bindings, damage clocks, dispels and
immunity, global aura rank/linger, source death and fractional self pulses,
rotating quadrants and radius limits, deterministic replay state, all 70
explosions, interruption and immunity, real cast costs and stop orders.
Live simulation tests prove that a bound hero can cast while basic attacks are
blocked, and compare actual allied/self mana gains against otherwise identical
control games. Replay/hash state includes bindings, pulse phases and channel
state. Relevant roster, bot, combat, replay, network and native frontend checks
accompany the port.

Validation completed: 42 relevant test modules and the native GotA build pass.
The tooltip test now permits constant damage across ranks when upgrades change
duration/cost, with explicit Rime Prison coverage. Scoped art color/dimensions,
visual review, manifest hashes, unchanged catalog coverage and LFS checks pass.

## Endcast cleanup follow-up — gameplay 112

The authoritative T72 callback enumerates nearby eligible enemies and orders
the slow helper first, then samples an angle and distance. Only afterward does
it check `EVENT_UNIT_SPELL_ENDCAST`. The endcast branch destroys its trigger;
it does not call T52's explosion-damage path. GotA now preserves that ordering:
ordinary callbacks refresh the slow before explosion damage, and ending the
channel refreshes it once more and consumes one final two-draw position sample
without creating damage or another explosion visual.

The cleanup applies even when interrupted before the first 0.1s timer callback,
including orders, stun, silence, taunt and caster death. It uses the caster's
current position, filters living enemy nonstructure actors and respects the
existing immunity adapter. The one-second slow then expires normally. Resolved
casts do not repeat cleanup. Seventy scheduled explosions plus natural cleanup
consume 71 position samples; the explosion counter remains 70.

The source's native endcast-versus-final-timer ordering is still not measured.
GotA keeps its documented choice of resolving the seventieth scheduled explosion
before natural cleanup. Interruption detection remains quantized to the next
30ms simulation step. Random sampling uses GotA's deterministic generator and
is not claimed to match Warcraft's RNG sequence. No new balance values, hero
identities or artwork are introduced by this follow-up.

Follow-up validation: the endcast regression failed before the implementation
and passes afterward. Checks cover six interruption paths, excluded allies,
dead/out-of-range/immune victims, no extra damage at the sampled location,
normal completion, slow expiry, exactly one cleanup sample, and snapshot/hash
reproduction. Frost Warden plus content, spells, abilities, replays, host,
controls, tooltips, observations and Hexcaster passed (10 modules total), as
did the native GotA build. The authoritative archive hash, T72 branch order,
existing original card images and embedded guide synchronization were verified.


## Nova/channel release-rank follow-up — gameplay 129

TB2 runs at spell effect and reads the caster's A1E9 rank before assigning it
to the A01D nova helper. T92 likewise reads the ordinary A03R rank and saves it
on the channel trigger; T72/T52 use that saved rank for later explosions.
The old adapter froze both effect ranks when the windup began.

Glacial Bloom now captures the learned rank when it releases, supplying the
correct 100/150/200/250 damage and 3.5/4/4.5/5s slow duration after a legal
mid-windup upgrade. Shatterstorm captures rank when channeling starts and keeps
105/170/250 explosion damage fixed even if trained again during channeling.
The ordinary seven-second channel, interrupt rules, random sampling, slow
refresh and existing timing adapters are unchanged. Stats, normal rank tables
and unlocks are retained, with existing colorful original icons.

This ports the script's effect-rank selection. Mana payment and cooldown still
use the shared cast-start specification. The historical native carriers' cost
and cooldown selection when trained mid-windup have not been runtime-verified;
this change does not claim parity for those separate engine details. Gameplay
version 129 excludes older-rule replays; the tape container remains 9.

Regressions train Glacial Bloom into ranks 2/3/4 during windup and check damage
and slow duration on hero and creep victims. Shatterstorm tests train into ranks
2/3 before release, train again during channeling when possible, and place a
victim at two predicted explosion centers to verify fixed damage. Both paths
reproduce exact hashes after pending-cast restore. The nova regression fails
on the old snapshot and passes with this change.

Release-rank validation passed: Frost Warden, content, base, spells, abilities,
replays, host, controls, tooltips, observations, attacks and Hexcaster
(12 modules), plus the native GotA build. Archive SHA-256 and embedded guide
synchronization were verified. Existing colorful icons are reused. The reference
archive and extracted source remain ignored and untracked.


## Self-regeneration at mana capacity — gameplay 158

TD2 re-reads AHab rank and writes `current mana + (0.5 + 0.5 × rank) × 0.25`
directly into the living caster's mana pool. TE2 supplies the independent
0.25-second timer. The map does not maintain a second bank of fractional mana
that can accumulate after the pool fills.

GotA's integer-mana adapter uses `selfRemainder` for sub-point pulse credit.
Previously it continued accumulating that credit while capped, and kept it
when a potion or revival filled the pool. Spending mana afterward could then
release credit earned while no more mana could be accepted.

The adapter now discards credit on a living callback at/above normal capacity,
and when a pulse or supported restoration reaches capacity. Buyback and normal
respawn fill the pool and clear the same credit. Below-cap restoration retains
it, and dead callbacks retain existing below-cap credit without earning more.
The independent quarter-second phase survives all these transitions.

This corrects the accounting around GotA's existing capped-restoration model;
it is not a new claim of historical 1.26 floating-point mana/event-order parity.
Existing excess mana is preserved by the restoration adapter, without adding
Winterwell credit above normal capacity. The separate siphon/excess-mana adapter
and ordinary global-aura regeneration remain unchanged. Source formula, aura
values, learned-rank gates, stats, names and colorful original icons are retained.
Gameplay version 158 excludes old-rule replays; tape container remains 9.

The new cap regression fails before the fix. Tests cover all four ranks,
repeated full-pool callbacks, spending after saturation, partial credit below
capacity, crossing the cap, existing excess pools, full versus partial potion
restoration, dead callbacks, buyback, actual automatic respawn, preserved phases
and exact snapshot/hash reproduction.

Capacity validation passed: Frost Warden, potions, Hexcaster, buybacks, content,
base, spells, abilities, replays, host, controls, tooltips, observations and
progression (14 modules), plus the native GotA build. Archive SHA-256, TD2/TE2
formula/timer and embedded guide synchronization were verified. The archive
and raw extracted reference files remain ignored and untracked.


## Winterwell skill-event clock — gameplay 162

TF2 listens to EVENT_PLAYER_HERO_SKILL, checks AHab and learned rank one,
and calls TE2 immediately. TE2 registers a repeating 0.25-second timer.
TD2 reads the current learned rank on every callback and grants living casters
`(0.5 + 0.5 × rank) × 0.25` mana. Upgrading beyond rank one does not create or
restart that timer. These are direct observations of the authoritative map's
normal script path, not numbers borrowed from another version.

GotA now initializes Winterwell's extra self-mana clock on the successful
first-rank learning command. The same tick's status update contributes no
elapsed time, so the first callback occurs 250ms after learning, rounded up to
the 270ms simulation boundary. Later callbacks retain accumulated phase instead
of rounding every interval. Higher-rank learning does not reset the clock;
dead callbacks advance its phase without awarding mana, and revival resumes
on that phase. Snapshots and replay hashes include the saved learning tick.
Preconfigured authoring/test worlds, which bypass skill commands, retain their
existing first-observation initialization adapter.

This closes the learning-event offset only. The existing strongest-aura
acquisition/linger adapter, fractional mana-credit model and 30ms timing remain;
exact historical engine callback priority is not claimed. Hero stats, spell
rank values, skill gates (1/3/5/7 and 6/11/16), distinct names and original colorful
icons remain unchanged. Gameplay version 162 rejects older-rule replays; the
tape container remains 9.

The regression fails with the old missing learning-event initialization.
It covers learning at tick zero and later ticks, no callback in the learning
step or at 240ms, the first callback at 270ms, an upgrade immediately before
that callback using the new rank without resetting phase, death/revival and
exact snapshot/hash reproduction.

Validation passed: Frost Warden, attribute training, leveling, replays, base
policies, BASIC host, controls, observations, structures, progression and content
(11 test modules), plus the native client build. The source audit passed all
482 checks for the 15 heroes / 60 abilities and authenticated the archive hash.
The archive and raw reference extracts remain ignored and untracked.


## Repeatable object, helper, script, binding and mana audit

Run `python3 games/gods_of_the_arena/tools/audit_frost_warden_spells.py`.
The authoring tool verifies the archive SHA-256, compiles current GotA content,
real binding casts and isolated mana updates, and performs **170 checks across
15 normal ranks**. It compares A1E9/A04C/AHab/A03R costs, cooldowns, cast points,
rank gates and passive flags; Q/W ranges; A01D nova damage, radius and duration;
root damage and hero duration; global aura magnitude/radius; and normal channel
duration. Unsupported normal-rank binary overrides on those carriers and helpers
fail for investigation. A10T uses only its one authored level; higher columns
and the unused fourth channel rank are excluded.

T52 supplies normal explosion damage and T72 the slow-refresh radius. A10T
supplies the channel's movement slow. TD2/TE2 supply the extra self-mana formula
and repeating interval. The channel carrier's 0.98 art field is not substituted
for its seven-second duration, nor its order range for its 710 slow radius.

Real Rime Prison casts at every rank verify stored binding lifetimes for heroes
and ordinary creeps against HeroDur and Dur respectively. Creep fixtures use
synthetic 1000 HP to survive the initial hit; that is not a balance change.
Isolated Winterwell updates record whole mana and fractional credit at 240,
270, 510 and 3000ms at every rank: **16 live mana samples**. They exclude ordinary
regeneration and test the preconfigured-fixture clock adapter. Actual learning-
event phase, death, cap and revival behavior retain their dedicated functional
tests rather than being newly proved by this probe.

This audit does not establish the inherited root damage cadence, native frost
stacking, aura acquisition/linger, channel random distribution, explosion radius,
endcast priority or complete target eligibility. It matches selected script
expressions, not complete script execution. It also does not authenticate every
extracted record against the archive or resolve arbitrary binary overrides.
Existing adapters and limits described above remain unchanged.

Validation passed: 170 checks, the Frost Warden functional module and the shared
482-check hero/stat/name/unlock audit. In-memory mutations exercised 31 mismatch
rejections covering compiled fields, real bindings, mana samples, script values,
helper records, gates, missing spells and unsupported overrides. A changed unused
fourth-rank channel field was excluded. Reference files were not modified.
No gameplay rules, original colorful icons or replay versions changed; the map,
extracts and generated audit artifacts remain ignored and untracked.
