# LvD rendering after the main-branch optimizations

This comparison measures the merged renderer at `0464e44b`, including the
animation-sample reuse, animated bounds, travel-track, and dependency changes
from main through `738da757`. It retains the same dense river scene as the
[earlier Metal investigation](lvd-metal-crowds.md). The earlier report and its
measurements remain unchanged.

## Results

The merged changes leave Metal frame time essentially unchanged in this
stationary scene: 0.2% lower at 100 units, 0.2% higher at 300, and 0.9% lower at
600. The 100- and 300-unit trial ranges overlap. At 600 units, the median fell
by 0.103 ms/frame.

| Units | Current OpenGL (ms/frame) | Pre-merge Metal (ms/frame) | Current Metal (ms/frame) | Metal change after merge |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 2.986 | 3.285 | 3.279 | 0.2% lower |
| 300 | 6.081 | 6.427 | 6.437 | 0.2% higher |
| 600 | 10.746 | 11.186 | 11.083 | 0.9% lower |

Each entry is the median of three trial means. Each mean is elapsed wall time
divided by completed frames, including the final GPU drain. Current Metal has
9.8%, 5.9% and 3.1% higher frame time than current OpenGL at the three populations.

| Units | Current OpenGL trial range | Pre-merge Metal trial range | Current Metal trial range |
| ---: | ---: | ---: | ---: |
| 100 | 2.981–2.994 | 3.275–3.290 | 3.276–3.288 |
| 300 | 6.076–6.141 | 6.400–6.503 | 6.434–6.443 |
| 600 | 10.676–10.750 | 11.162–11.201 | 11.080–11.099 |

Ranges are the minimum and maximum of three trial means in ms/frame, not
confidence intervals. All 27 cases passed, with 48,600 measured frames completed.
The [summary](2026-12-12-lvd-metal-merged/final-summary.json) retains every trial;
the [raw frame archive](2026-12-12-lvd-metal-merged/final-frames.json.gz) and
[run manifest](2026-12-12-lvd-metal-merged/final-manifest.json) preserve the
measurements and provenance.

The pre-merge Metal executable is rerun alongside the current binaries. It
already includes bulk matrix packing and indexed forest geometry. Its purpose
is to measure the additional effect of the main-branch merge without comparing
measurements collected at different times.

## Workload and protocol

- Apple M4 Pro, 24 GiB memory, macOS 27.2.1 (26B131).
- 1280 × 800 physical pixels, 4× world antialiasing and a single-sample HUD/capture
  target; hidden window, no vsync or presentation pacing.
- The same fixed camera, 971 tree placements, 453 river-water tiles, 14 buildings
  and 100, 300 or 600 mixed animated units. Every unit center is in the camera
  frustum; this does not guarantee every unit is unobscured.
- Production pose preparation, world rendering, detailed water, directional
  shadows, tree LOD 2 and HUD rendering are included.
- 600 warmup frames, then 1800 measured frames, repeated three times for each
  population and label. Processes run sequentially, with two seconds between
  launches and rotating backend/population order.
- Both native backends allow at most three outstanding logical frames. Every
  submitted measured frame must finish before the clock stops.
- All macOS invocations receive `-NSAppSleepDisabled YES` in the process-local
  argument domain. No persistent system preference is changed.

This is a stationary rendering fixture: simulation remains at tick zero, while
idle and attack animation phases advance deterministically. It exercises the
merged animation and bounds paths, but **does not measure footprint reuse**.
The moving `bench_river --march` scene would need its own matched comparison to
measure that optimization. AI, pathfinding and ordinary gameplay simulation
costs are also excluded.

Water ripples use the production wall clock, so full frames are not bitwise
deterministic. The AO metadata field records a configured preference; LvD has no
separate AO pass. Both Metal executables have matching `metalProfile`
instrumentation; OpenGL does not have those Metal-specific profiling counters.

## Provenance and validation

The frozen labels are:

| Label | Renderer source | Purpose |
| --- | --- | --- |
| `opengl-integrated` | `0464e44b` | Current OpenGL |
| `metal-integrated` | Source identical to `0464e44b`, built before the merge commit | Current Metal |
| `metal-indexed` | Source identical to `a276c66b`, built before its optimization commits | Pre-merge Metal |

Current OpenGL and Metal share source fingerprint
`1059647d3ab223b41bc31d8b52db51d37465ce00837e38fd06c4bc0099287e61`.
The old Metal fingerprint is
`514e628bdd83d5ae59b89f1ce888ae85eb0ff5d51161186ad50e2dcadcabf618`.
All three use the same fixture source, and `manual_test_map.nim` is unchanged.
Recorded binary hashes are checked before and after timing.

The merge intentionally changes the Silky and Shady dependency pins. These
measurements compare the complete merged code and dependencies; they do not
attribute the result to an individual upstream commit. Art remains at clean
revision `5ee13eef4c92f172694595a9fb9b9513ff3c51ad`. The older Metal build lacks
build-time art metadata, but its earlier accepted run records the same art
fingerprint. The current run records and checks runtime art again.

The runner checks matching fixture metadata, unchanged simulation hashes,
quality settings, viewport, completed frame counts, queue bounds and stable
source/dependency/art fingerprints. A separate observer records load and active
build/test processes during the run. This is a shared computer, so observation
of no competing build/test process is not proof that all background activity is
absent.

Source, dependencies and art remained unchanged throughout the run, and both
current binaries match the merged source fingerprint. The observer recorded no
active external compiler or test process in 59 samples. Its published record
omits other application names and all process IDs.

The [evidence bundle](2026-12-12-lvd-metal-merged/README.md) contains the summary,
original manifest, all measured frames and fixtures, sanitized observer, and
independent validation. Local process logs remain under
`tmp/lvd-main-integration/merged-4x/`; the original observer remains in
`tmp/lvd-main-integration/merged-4x-observer.json`.

## Reproduction

Use `tools/bench_lvd_render.py` from `0464e44b`, matching `.deps` to the selected
renderer revision when building each label. Build the two current labels from
`0464e44b`; build the old Metal label from `a276c66b`. Keep each frozen manifest
and executable intact across checkouts, then return to the current runner and
dependency state before timing.

```sh
python3 tools/bench_lvd_render.py run --out tmp/lvd-main-integration --labels opengl-integrated,metal-indexed,metal-integrated --units 100,300,600 --aa 4 --warmup 600 --frames 1800 --trials 3 --run-dir tmp/lvd-main-integration/merged-4x-reproduction
```

Finish all builds before timing and use a fresh run directory to preserve
earlier evidence. Captures, graphics tests and diagnostic traces run separately
from the timing matrix.
