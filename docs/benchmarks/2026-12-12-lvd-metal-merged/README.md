# Merged LvD rendering evidence

These files accompany [the post-merge report](../lvd-metal-merged.md).

- `final-summary.json`: all 27 completed cases summarized as trial means and ranges.
- `final-manifest.json`: original run order, exact process commands, build/source/dependency fingerprints, executable hashes and runtime art provenance.
- `final-frames.json.gz`: all 48,600 measured frames and corresponding fixture records, with no cases omitted. Decompress as JSON.
- `observer.json`: all 59 timestamp/load observations, active build/test samples and benchmark CPU readings. Other application names and all process IDs are omitted.
- `validation.json`: independent checks of completed frames, matching fixtures, source/dependency/art stability, executable hashes, queue bounds and archived-file hashes.

The accepted run is `tmp/lvd-main-integration/merged-4x/`: 600 warmup frames,
1800 measured frames, three trials each at 100/300/600 units and three labels.
Current OpenGL and Metal match merged source `0464e44b`; the pre-merge Metal
control matches `a276c66b`. Some frozen builds were produced before their source
changes were committed, so the source fingerprints establish their exact source
identity rather than the recorded pre-commit HEAD alone.

All 27 cases passed. No active external compiler or test process was observed
in the 59 samples; this is still a shared-machine measurement. The stationary
fixture does not measure the newly merged footprint-reuse optimization.

Original local paths inside manifests identify the measured files and are not
required destinations when reproducing the comparison. The full local observer
and process logs remain outside this published bundle.
