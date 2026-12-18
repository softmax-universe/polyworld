# BASIC bot roster coverage

The reference BASIC policy already learns and casts the active abilities of
all 15 heroes. The missing integration was in drafting: seven bundled policies
still bounded their candidate loops at ten, while reference policies favored
earlier roster entries whenever role scores tied.

Every bundled policy now considers HeroClassCount. Base and Puller add a small,
deterministic seed/player-dependent tie score; the larger role penalty still
keeps team role coverage first. Their first picks reach every hero across a
cycle of seeds. Existing strategy preferences in the other policies remain.
The tracked Base, Puller and Rusher hosted copies match their local sources.
No gameplay numbers or replay version change: replays store submitted actions.

## Verification

- `test_base` passes its full 15-hero skill-learning and suitable-target active
  spell checks on both teams, plus recovery, combat, VM budgets and preserving
  walk-to-cast orders. This includes the newer five heroes.
- `test_bot_roster` confirms all nine bundled policies can pick from the five
  newer classes when the original ten are reserved. It also checks complete
  seed-cycle coverage for Base/Puller, negative seeds and hosted-copy equality.
- A full headless match on seed 54 used the normal generated 128-tile map,
  30-second creep waves and unmodified unit/structure stats. The Red team was
  Iron Guardian, Venom Archer, Stormcaller, Frost Warden and Hexcaster, all
  running Base. Blue ran Rusher with Stormbound Knight, Rime Huntress, Cinderweaver,
  Grove Sentinel and Ironbolt. Red destroyed the enemy ancient after
  **1548 seconds (25:48)**. Its heroes finished at levels **16, 15, 15, 15, 14**.
  No BASIC VM failed. Rusher intentionally uses basic attacks rather than spells.

This is a playable smoke check, not a balance comparison or a win-rate claim.
The advanced policies' old tactical preferences have not been retuned for the
new kits. The default Base policy is the verified reference for ability use.

## Repeat the full match

From the project root:

```sh
nim c -d:release -d:headless --hints:off --nimcache:tmp/cache-bot-roster-match -o:tmp/bot-roster/verify games/gods_of_the_arena/tests/manual_bot_match.nim
tmp/bot-roster/verify 54
```

The runner fixes both rosters, bypasses drafting for this combat check, prints
progress and final hero levels, rejects VM errors, and requires a real ancient
destruction within 60 simulated minutes. Draft behavior is checked separately
by the roster regression suite. It does not weaken defenses or force a winner.
