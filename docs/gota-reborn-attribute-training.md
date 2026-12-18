# Innate Potential: shared reference attribute training

The approved fifteen core kits now share a fifth **training option**, Innate
Potential. It is not a fifth castable spell and does not change the four Q/W/E/R
slots. This closes a shared progression gap rather than adding another hero.

## Authority and inherited values

The ignored `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`,
remains the authority. Aamk is in all fifteen selected unit hero-ability lists.
Its normal row declares ten ranks and required hero level one. Iagi/Iint/Istr
binary overrides give ranks 4/5/7/8/9/10 totals 8/10/14/16/18/20. The non-overridden
sixth rank uses the SLK's trailing value 12. The resulting normal totals are
2/4/6/8/10/12/14/16/18/20 in each attribute. Higher binary rows 11–15 do not
increase the normal ten-rank limit. CI4 independently subtracts `Aamk rank × 2`
from each total attribute when separating trained stats from equipment.

The row has no explicit level-skip override, so it uses the same inherited
Warcraft two-level default as ordinary skills. Gates are **1/3/5/7/9/11/13/15/17/19**.
The fallback and generic eligibility formula are supported by
[the native progression reconstruction](https://corepunch.github.io/open-realm/games/warcraft-3/hero-abilities/)
and [the stock MiscGame constant](https://forum.3ice.hu/viewtopic.php?t=979).
These explain inheritance; neither replaces the downloaded map's authored stats.

## Effect and controls

Each rank spends one of the hero's existing skill points and adds **2 strength,
2 agility and 2 intelligence**. With this map's attribute constants that means:

- 38 maximum HP and 26 maximum mana;
- 2 primary-attribute attack damage, including base-damage amplification;
- 0.28 armor and two percentage points of attack speed;
- 0.06 HP/s and 0.08 mana/s natural regeneration.

Strength/mana changes reuse GotA's existing live maximum-pool adjustment adapter;
this does not establish additional historical current-pool ratio/event parity.
Hero-level attribute growth is unchanged. Rime Huntress's aura sees trained
agility on its ordinary sample, and health-based effects see the updated HP.
There is no generic spell-damage amplification from training intelligence.
Learned ranks persist through death, buyback and normal respawn.

The HUD's **Potential** button spends a point; its hover card explains effects,
next required hero level and shared points. `levelAbility(4)` submits the same
training through the existing action/replay/network path. Live scalar queries
`abilityLevel(4)`, `abilityMaxLevel(4)`, `abilityRequiredLevel(4)` and
`canLevelAbility(4)` report rank, ten, next gate (zero at cap), and eligibility.
Spell-effect queries for slot 4 return zero. Structured `abilities(0..3)` remain
the four spells; casting slot 4 remains invalid.

The base and puller policies prioritize legal R/Q/W/E upgrades, then train
Potential when no core upgrade is legal. They do not spend points automatically
outside their explicit training decisions. Both hosted source copies match.
All four core kits together cost fifteen points; ten Potential ranks consume
the remaining ten at level 25. Players may choose another allocation or bank
points. No art is needed for this shared text-based training control; all sixty
colored spell paintings remain unchanged.

## Determinism and validation

Training is hashed, cloned and restored with the hero. The existing
ActionLevelAbility wire format carries training slot 4; no cast-slot arrays or
new network command types are introduced. Gameplay version **161** excludes
older-rule replays; tape container remains 9. No hosted deployment is performed.

Focused tests cover all fifteen heroes, every rank, caps/gates/point competition,
actual armor mitigation, base-damage amplification, real regeneration, unchanged
spell damage, death/buyback/respawn, snapshot hashes, live BASIC queries and
recorded commands. Existing policy tests now include the shared training rank;
invalid query probes use slot 5, while passive input fixtures test rejection
rather than assuming every core skill is active.

Validation completed: all nineteen affected test modules passed, including
attribute training, progression, leveling, base policies, structured observations,
controls, human controls, BASIC host, replays, observation snapshots, shop backend,
potions, Rime Huntress, Stormbound Knight, Duskwarden, Hexcaster, attacks, content
and tooltips. The native client compiled and rendered the gameplay HUD. Policy
mirrors and the embedded hosted guide match. The original archive remains ignored
and no map archive or raw map script is tracked.

The rendered launch also exposed an existing atlas fragmentation failure.
Separate commit `01d0e0fa` packs large menu images before portraits and icons,
allowing the same 4096 atlas to load. A full-size preview verifies the training
control; the existing fixed HUD still overflows narrower logical viewports.
