# Shared shader binding evidence

These files accompany [the report](../lvd-metal-shared-bindings.md).

- `final-summary.json`: all six label/population groups and their three trials.
- `final-manifest.json`: original 18-case run, commands, build fingerprints,
  executable hashes, dependency and art provenance.
- `final-frames.json.gz`: all 32,400 measured frames and 18 fixture records,
  stored as compressed JSON with no cases omitted.
- `observer.json`: 80 five-second samples, showing no external recognized build
  process. Other application names and process IDs are not included.
- `checks.json`: supporting test results and exact semantic-check commands,
  including the initial DX12 tooling failure and successful packaged-shader retry.
- `validation.json`: recomputed statistics, fixture/frame/provenance checks and
  archive hashes.

Accepted run: `tmp/lvd-main-integration/shared-bindings-4x/`. The candidate is
the source committed as `df9f03a9`; the baseline has production source identical
to `0464e44b`. Both executables were built before their corresponding commits,
so the recorded source fingerprints identify their contents more precisely
than the manifests' pre-commit HEAD fields.

The measurement uses 600 warmup frames and 1800 measured frames per case,
three trials at each population, sequential execution and rotating order.
Original local paths identify measured files; they are not required destinations
when reproducing the comparison.
