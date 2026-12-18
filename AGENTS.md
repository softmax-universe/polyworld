# Repository workflow

For balance tuning, use one simulator build and replay only the affected
matchups. Skip game and unit test suites. For layout-only poster changes,
reuse the saved results and skip simulation.

For major code changes, run the relevant tests before committing. Diagnose
failures and fix the underlying code or outdated test expectations, then rerun
the affected tests. Commit each meaningful code change in a focused commit
once its relevant checks pass; do not accumulate unrelated changes. Push these
commits to the configured GitHub remote.

Use `windy/filesystem` for files managed by Polyworld games. Share replay
library code through `polyworld/replaystores`. User-selected imports and
exports can use ordinary file paths.

## GotA Reborn reference authority

For GotA Reborn, the downloaded `tmp/dota-6.78c/DotA v6.78c.w3x` is the
source of truth for reference numbers and mechanics. Identify the reference by
SHA-256 `ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
Trace its normal 5v5 script paths, object data, upgrades and mode modifiers.
Resolve inherited Warcraft engine defaults when needed; mark unresolved values
explicitly. Wikis, patch histories and other versions are supporting context,
and must never override the map or supply an unverified replacement value.
Distinguish observed map rules from proposed GotA design choices.

Keep the downloaded archive, extracted content and raw reference exports out of
git. Implement functional rules independently and preserve GotA's own seeded
map generator rather than importing the reference terrain or assets.

Use `docs/gota-reborn-hero-mappings.md` for the user-approved hero mappings.
Port one hero per gameplay commit and use distinct player-facing hero and
ability names; reference names belong only in research and implementation notes.

Ability art in `polyworld_art/abilities/` must be colorful fantasy artwork,
with distinct palettes, strong material contrast and luminous spell effects.
Use the existing colored ability icons as style guidance. Neutral white or
grayscale glyphs are for shared UI icons, not hero abilities.
