# Metal culling evidence

These files accompany [the report](../lvd-metal-culling.md).

- `final-manifests.json`: both original run manifests, including all 30 cases,
  exact commands, build fingerprints, binary hashes and dependency/art snapshots.
- `final-summaries.json`: original summaries plus independently recomputed frame
  time, geometry, draw counts and visible-unit comparisons.
- `final-frames.json.gz`: all 54,000 measured frames and 30 fixture records, with
  final per-case geometry counters and no cases omitted.
- `observers.json`: all 80 wide and 62 focused observer samples, limited to
  recognized compiler/build processes and benchmark CPU readings.
- `checks.json`: CPU and native semantic-check commands/results, plus Metal
  terrain, OpenGL terrain and Metal range runtime logs.
- `validation.json`: validation results, source revisions, metric definitions
  and archive hashes.

Accepted runs are `tmp/lvd-culling/wide-final/` and
`tmp/lvd-culling/focused-final/`. Both use 600 warmup frames and 1800 measured
frames per case, with three trials per label/population/view. Processes execute
sequentially; label and population order rotate between trials.

Control production source matches `73e5f0f6`; candidate production source matches
`88c7ff83`. Both binaries were built before those commits. The control's recorded
whole-tree fingerprint also includes an uncommitted terrain regression, so it
differs from the complete tree at its production revision. Original local paths
identify measured files; they are not required reproduction destinations.
