# Healing buff: five archers plus one healer should beat seven archers

## Implemented settings

Flesh Bind now costs **0.5 mana per restored HP**, with a **0.5-second cooldown**.
The 25-HP per-cast cap is retained. Whole mana is charged by rounding the total
cast price upward: healing 1/2/3/25 HP costs 1/1/2/13 mana. Partial heals remain
valid when mana is limited, and no health beyond the target's maximum is created.

Previously the price was 3 mana per HP and the cooldown was one second. The
change increases nominal mana efficiency sixfold and maximum cast frequency
twofold. Starting mana remains 85, maximum mana 255, regeneration 1.2 mana/s,
unit price 700 gold, and healing range eight tiles. Flesh Bind research is still
required and costs 3,000 gold. Spell damage and other spell prices are unchanged.
The game content fingerprint includes the new cost scale, price and cooldown.

## Requested target

Fresh Necrolytes start with 85 mana, use normal attack-move, and have Auto Heal
on. With the current 4.5/6.5/8.5 archer damage curve, **five archers plus one
healer versus seven archers** gives:

| Equal tech | Mixed army wins | Losses | Draws | Win rate |
|---|---:|---:|---:|---:|
| 0 | 62/64 | 2 | 0 | 97% |
| 1 | 58/64 | 6 | 0 | 91% |
| 2 | 55/64 | 8 | 1 | 86% |

With the proposed 3.5/4.5/6.5 archer curve, the win rates are **97%, 97%, 91%**
(62/64, 62/64, 58/64). That arrow curve is tested separately; only the healing
buff is applied in the main checkout by this change.

Turning Auto Heal off produces **zero wins in all 64 fights at each tier**,
under both arrow curves. Casters still attack in that control. The advantage
therefore comes from healing, not increased caster damage or starting mana.

The new flat regression runs sixteen seeds and both side assignments per tier,
requiring at least 24/32 wins with healing and at most 8/32 when it is disabled.
The shipped-source results are **32/32, 29/32, 28/32** with healing, versus zero
with healing off. This acceptance check covers the requested fresh 5:1 ratio.

## Cost and scaling

One ratio group costs 5×500 + 700 = **3,200 combined resources**, compared with
7×500 = **3,500** for seven archers. One gold is valued as one wood. These are
unit purchase comparisons with healing research and the production building
already unlocked; they do not claim that buying the entire first-healer tech
package is cheaper than seven archers.

The same ratio was tested at larger sizes with a fresh 85-mana pool per caster:

| Army versus archer-only opponent | Current arrows, tech 0/1/2 wins | Proposed arrows, tech 0/1/2 wins |
|---|---|---|
| 5 archers + 1 healer vs 7 archers | 62/64, 58/64, 55/64 | 62/64, 62/64, 58/64 |
| 10 archers + 2 healers vs 14 archers | 64/64, 64/64, 63/64 | 64/64, 64/64, 64/64 |
| 20 archers + 4 healers vs 28 archers | 64/64, 64/64, 64/64 | 64/64, 64/64, 64/64 |

The buff makes this a strong support composition at scale as well as in the
requested small fight. It is not a survey of every enemy composition or spell
combination. Catapult splash and other burst damage can still kill a unit before
it is healed; no revival or invulnerability is added.

Held-back, Hold Fire support casters were also tested. At the small current-arrow
tech-2 case they win 43/64, compared with 55/64 for casters allowed to attack.
At the proposed curve's tech 2 they win 51/64 versus 58/64. Higher healing output
alone does not always compensate for withholding the caster's own attacks.

## Tuning rationale

The old healing price loses every fresh 5+1-versus-7 baseline trial under the
proposed arrow curve: 0/32 at each tier for both attack and support orders.
One mana per HP triples the old mana efficiency but still misses the target in
the pilots. Faster casts and a higher per-cast cap at that price do not solve
the limited total healing budget.

Two HP per mana makes the healer useful with its ordinary starting pool. The
one-second version already works well under the proposed arrows, but only wins
3/8 in the pilot's highest current-arrow tier. Reducing the cooldown to 0.5
seconds raises that pilot to 7/8. Raising the cap from 25 to 40 adds no useful
improvement in that pilot, so the cap is retained at 25. The stronger 0.3-mana/HP
pilot is unnecessary for the requested target and is not applied.

Mana is still finite. A caster cannot sustain 50 HP/s indefinitely: regeneration
supports at most 2.4 HP/s before attack spending and per-cast rounding. The
short-term benefit comes from its stored mana, while preserving living units'
damage output. Fully charged 255-mana scenarios are documented below, but are
not used to establish the fresh-healer target.

## Correctness and verification

Pricing uses integer tenths of a mana point and rounds only the completed cast
charge. Affordability uses the inverse integer calculation. The caster records
actual restored HP for balance diagnostics; this field participates in clone
and deterministic state hashing. UI tooltips show the fractional price and
rounding rule, and active game guides describe the new cooldown and pricing.
`spellManaCost(FleshBind)` now reports the minimum whole-mana charge, one mana;
its special fractional pricing is documented in the scripting guide.

Passed checks:

- The new 5+1-versus-7 seeded acceptance regression, including heal-off controls.
- Manual and automatic healing, partial affordability, per-cast rounding,
  overheal limits, target ownership/range, orders, clone/restore and hashes.
- Auto Raise priority with a mana pool that can fund raising alone but cannot
  fund both the heal and a skeleton.
- Real binary network relay peers and serialized replay determinism. The network
  test pauses healing earlier so its manual/resumed phases still have wounded
  patients under the shorter cooldown.
- Mana regeneration/cap/death tests, and `nim check` on content, simulation and
  the benchmark/report tools.

Native UI checking is limited by pre-existing shared graphics dependency errors.
The same Pixie/Silky/Windy errors reproduce on a clean `c22fe68` checkout; disabling
SIMD bypasses the initial NEON failure but not the remaining baseline errors.
The shared dependencies were not modified. The changed tooltip strings have
been updated, but a full native UI check/build is not validated in this checkout.

## Study and reproduction

The study completed **10,992 benchmark runs**, plus the shipped-source regression
and engine tests. This includes the 192-run old-heal baseline, nine 48-run pilot
profiles, a 3,456-run slower-cooldown candidate study, and two 3,456-run final
studies (current and proposed arrows). Pilots overlap seeds used by full studies;
all full table cells below have 32 seeds × two side assignments, or 64 trials.

The isolated tuning checkout is `tmp/lvd-healing-balance/`, based on `c22fe68`.
Raw CSVs and reports remain under ignored `tmp/lvd-analysis/`. The game simulation
uses its real mana, cooldown, attack, projectile, miss and target-selection rules.
Other spell research/Auto Raise is disabled for the comparison. The protected
arena prevents unrelated Town Hall victory from ending a skirmish. Match time is
capped at 180 seconds; no timeout is counted as a win.

Reproduce the current game settings:

```sh
nim c -d:headless --nimcache:tmp/healer-ratio-cache --out:tmp/healer-ratio tools/lvd/healer_cost_analysis.nim
tmp/healer-ratio tmp/lvd-analysis/heal-current-ratio.csv 32 --ratio-target --safe-arena
nim r tools/lvd/healer_ratio_report.nim tmp/lvd-analysis/heal-current-ratio.csv
nim r -d:headless tests/test_lvd_healer_ratio.nim
```

Use an isolated archer-curve checkout for the proposed-arrow comparison. The
report reads the actual arrow damage per tier rather than assuming linear
research increments. Historical healer studies retain their old pricing and
are snapshots, not the current balance baseline.

## Full final results: current arrow rules

3456 ratio-target battles. Arrow damage in tenths: 45/65/85.

Cells are mixed-army wins / losses / timeouts / draws. The opponent has seven archers for every five archers + healer.

| Archers + healers | Opponent archers | Starting mana | Caster orders | Tech 0 | Tech 1 | Tech 2 | Mean HP restored at tech 2 |
|---|---:|---:|---|---:|---:|---:|---:|
| 5 + 1 | 7 | 85 | attack | 62/2/0/0 | 58/6/0/0 | 55/8/0/1 | 196.6 |
| 5 + 1 | 7 | 85 | support | 64/0/0/0 | 51/13/0/0 | 43/21/0/0 | 236.4 |
| 5 + 1 | 7 | 85 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 5 + 1 | 7 | 255 | attack | 64/0/0/0 | 59/5/0/0 | 63/1/0/0 | 313.7 |
| 5 + 1 | 7 | 255 | support | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 455.9 |
| 5 + 1 | 7 | 255 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 10 + 2 | 14 | 85 | attack | 64/0/0/0 | 64/0/0/0 | 63/1/0/0 | 395.4 |
| 10 + 2 | 14 | 85 | support | 64/0/0/0 | 63/1/0/0 | 60/4/0/0 | 462.6 |
| 10 + 2 | 14 | 85 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 10 + 2 | 14 | 255 | attack | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 645.6 |
| 10 + 2 | 14 | 255 | support | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 821.6 |
| 10 + 2 | 14 | 255 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 20 + 4 | 28 | 85 | attack | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 787.6 |
| 20 + 4 | 28 | 85 | support | 64/0/0/0 | 64/0/0/0 | 61/3/0/0 | 959.5 |
| 20 + 4 | 28 | 85 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 20 + 4 | 28 | 255 | attack | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 1429.0 |
| 20 + 4 | 28 | 255 | support | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 1619.0 |
| 20 + 4 | 28 | 255 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |

64 trials per cell; research and production prerequisites are sunk costs.

## Full final results: proposed arrow curve

3456 ratio-target battles. Arrow damage in tenths: 35/45/65.

Cells are mixed-army wins / losses / timeouts / draws. The opponent has seven archers for every five archers + healer.

| Archers + healers | Opponent archers | Starting mana | Caster orders | Tech 0 | Tech 1 | Tech 2 | Mean HP restored at tech 2 |
|---|---:|---:|---|---:|---:|---:|---:|
| 5 + 1 | 7 | 85 | attack | 62/2/0/0 | 62/2/0/0 | 58/6/0/0 | 196.0 |
| 5 + 1 | 7 | 85 | support | 63/1/0/0 | 64/0/0/0 | 51/13/0/0 | 246.9 |
| 5 + 1 | 7 | 85 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 5 + 1 | 7 | 255 | attack | 64/0/0/0 | 64/0/0/0 | 59/5/0/0 | 325.5 |
| 5 + 1 | 7 | 255 | support | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 450.1 |
| 5 + 1 | 7 | 255 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 10 + 2 | 14 | 85 | attack | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 385.9 |
| 10 + 2 | 14 | 85 | support | 64/0/0/0 | 64/0/0/0 | 63/1/0/0 | 478.7 |
| 10 + 2 | 14 | 85 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 10 + 2 | 14 | 255 | attack | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 703.2 |
| 10 + 2 | 14 | 255 | support | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 798.0 |
| 10 + 2 | 14 | 255 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 20 + 4 | 28 | 85 | attack | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 782.6 |
| 20 + 4 | 28 | 85 | support | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 999.5 |
| 20 + 4 | 28 | 85 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |
| 20 + 4 | 28 | 255 | attack | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 1443.0 |
| 20 + 4 | 28 | 255 | support | 64/0/0/0 | 64/0/0/0 | 64/0/0/0 | 1568.5 |
| 20 + 4 | 28 | 255 | attack-off | 0/64/0/0 | 0/64/0/0 | 0/64/0/0 | 0.0 |

64 trials per cell; research and production prerequisites are sunk costs.
