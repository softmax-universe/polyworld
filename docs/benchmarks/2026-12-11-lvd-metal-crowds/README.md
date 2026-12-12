# LvD Metal crowd rendering evidence

These files accompany [the benchmark report](../lvd-metal-crowds.md).

- `hardware.json`: machine and baseline revision.
- `final-summary.json`: completed 27-case matrix, every trial mean and each population/backend range.
- `final-manifest.json`: exact run order, process commands, build/source/dependency fingerprints, executable hashes and unchanged runtime art provenance.
- `final-frames.json.gz`: all 48,600 measured final frames, matching fixtures and process logs. Decompress as JSON.
- `observer.json`: all 62 timestamp/load observations, external build/test activity and benchmark CPU samples. No external builds/tests were observed; other background activity remained. Other application names and process IDs are omitted.
- `validation.json` and `tests/`: benchmark integrity checks and nine retained-code validation logs, including the Polyworld unit suite and focused Metal/OpenGL renderer regressions.
- `gpu-analysis.json` and `.md`: target-process Metal System Trace selection and interval totals; overlapping spans are not a wall-time decomposition.
- `pilot-summary.json`: three exploratory 300-unit comparisons and every trial mean.
- `pilot-manifests.json`: original build commands, dependency/source fingerprints, executable hashes and run manifests.
- `pilot-frames.json.gz`: all 6900 measured pilot frames and matching fixture metadata. Decompress as JSON.
- `interrupted-run.json`: why the first full matrix was rejected; none of its samples support performance conclusions.
- `excluded-attempts.json`: both discarded long-running attempts, whose raw data remain local.
- `metal-indexed-300.png` and `.fixture.json`: final renderer correctness capture, separate from timing.

Source revisions: benchmark-only `8b549bcb`; bulk matrix packing `3ca8cb83`; exact forest indexing `a276c66b`; final runner `e50e3369`. The final indexed source fingerprint matches its frozen build manifest. The optimization keeps the original geometry and visual quality. Terrain-shadow caching was investigated and reverted.

The accepted final matrix is `tmp/lvd-metal-crowds/final-4x-noappnap/`: 600 warmup frames, 1800 measured frames, three trials at each of 100/300/600 units and three backend labels. All 27 cases passed. Pilot measurements and excluded attempts are separate from the final comparison. Original local artifact paths inside manifests are provenance, not required destinations for reproduction. Large Xcode traces remain local under `tmp/lvd-metal-crowds/profile-v3/`.
