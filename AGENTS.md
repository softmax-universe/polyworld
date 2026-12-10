# Repository workflow

For balance tuning, use one simulator build and replay only the affected
matchups. Skip game and unit test suites. For layout-only poster changes,
reuse the saved results and skip simulation.

For major code changes, run the relevant tests before committing. Diagnose
failures and fix the underlying code or outdated test expectations, then rerun
the affected tests. Commit the work in focused commits and push them to the
configured GitHub remote.

Use `windy/filesystem` for files managed by Polyworld games. Share replay
library code through `polyworld/replaystores`. User-selected imports and
exports can use ordinary file paths.
