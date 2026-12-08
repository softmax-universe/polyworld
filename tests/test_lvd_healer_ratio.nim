## Fresh auto-healing support should beat spending its price on extra archers.
import
  std/strutils,
  ../tools/lvd/healer_cost_analysis

for tier in 0 .. 2:
  var healingWins, disabledWins: int
  for seed in 1 .. 16:
    for mirror in 0 .. 1:
      for enabled in [true, false]:
        let row = runHealerSkirmish(5, 1, 2, tier, 85, seed, mirror,
          if enabled: "attack" else: "attack-off", "duel", safeArena = true).split(',')
        if row[10] == "A":
          if enabled: inc healingWins
          else: inc disabledWins
        if not enabled: doAssert row[17] == "0"
  doAssert healingWins >= 24, "Five archers plus a fresh healer must beat seven archers in at least 75% of seeded fights"
  doAssert disabledWins <= 8, "The healing advantage must disappear when auto-healing is disabled"
  echo "tech ", tier, ": auto-heal ", healingWins, "/32; heal off ", disabledWins, "/32"
echo "Fresh 5-archer/1-healer support target passed at all three technology tiers"
