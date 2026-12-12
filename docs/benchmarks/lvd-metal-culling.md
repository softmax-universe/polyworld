# Shared scenery culling on Metal

Metal now uses the same per-placement culling as DX12/Vulkan for baked textured
trees and props. Commit `73e5f0f6` adds Metal draw ranges, submitted-geometry
counters and explicit benchmark camera modes; `88c7ff83` enables the shared
culling path. Adjacent visible index ranges merge within each material pass,
with state and uniforms bound once. Camera and shadow passes use their own
frustums, preserving off-camera shadow casters.

The port reduces submitted geometry in the focused view, but its effect on
frame time is small: **0.78% lower at 300 units and 0.31% lower at 600**. The
wide camera retains all the same geometry; its median changes are within 0.4%.
The change improves backend parity while leaving total rendering throughput
largely unchanged.

## Frame time

| View | Units | Before (ms/frame) | Culled (ms/frame) | Frame-time change |
| --- | ---: | ---: | ---: | ---: |
| Wide | 100 | 3.292 | 3.295 | +0.09% |
| Wide | 300 | 6.425 | 6.449 | +0.37% |
| Wide | 600 | 11.126 | 11.115 | −0.10% |
| Focused | 300 | 6.220 | 6.171 | −0.78% |
| Focused | 600 | 10.829 | 10.795 | −0.31% |

Negative change means lower frame time. Each value is the median of three trial
means, computed as elapsed time divided by completed frames, including the final
GPU drain. All wide trial ranges overlap, as do the focused 600-unit ranges.
Focused 300-unit ranges are 6.198–6.244 ms before and 6.163–6.187 ms after.
These are observed ranges, not confidence intervals. The wide 100-unit candidate
includes a 3.562 ms trial; it remains in the summary and raw archive.

## Submitted work

The wide view submits identical geometry and draw counts before and after.
The focused view removes exactly **239,940 vertex/index entries per frame**,
while adding **63 draw commands** to skip the gaps between surviving placements.

| Focused population | Entries/frame before | Entries/frame after | Reduction | Draws/frame before → after |
| ---: | ---: | ---: | ---: | ---: |
| 300 | 24,157,060.375 | 23,917,120.375 | 0.99% | 677.651 → 740.651 |
| 600 | 46,957,772.500 | 46,717,832.500 | 0.51% | 1,235.016 → 1,298.016 |

These counters cover engine draw commands and include instance counts and all
render passes. They count submitted vertex/index entries, not unique GPU vertex
shader invocations. Silky's internal draws are outside these counters. Fractional
values are averages across completed frames; aggregate work counts match across
all three trials for each label/population/view.

## Workload and checks

The Apple M4 Pro run uses 1280 × 800 pixels, 4× world AA, 971 trees, 453 river
tiles, 14 buildings and 100/300/600 animated units. Simulation remains paused.
The wide camera retains distance 62 and center `(0, 0, -2)`; the focused camera
uses distance 34 and center `(-10, 0, -2)`. Every unit center is inside the wide
camera. The focused camera includes **246 of 300** and **492 of 600** unit
centers; this does not guarantee that trees or the HUD leave them unobscured.

Each process runs 600 warmup frames followed by 1800 measured frames, with
sequential execution and rotating label/population order. Both builds use the
same range support, geometry counters, profiling and process-local App Nap
suppression. Fixture version 4 adds camera metadata while retaining map version
3, so map generation and scenery seeds are unchanged.

All **30 cases and 54,000 measured frames** passed. Fixtures, frozen state,
frame completion, queue bounds, executable hashes and source/dependency/art
snapshots passed independent verification. No recognized external build process
was recorded in 142 five-second observer samples. That does not establish that
all other background CPU/GPU activity was absent.

The unit suite, profile tests and LvD OpenGL/DX12/Vulkan semantic checks passed.
Metal draw-range regressions passed with API validation, including both index
widths, nonindexed draws and instancing. Terrain rendering passed under Metal
API validation and OpenGL, with native semantic checks for DX12/Vulkan. The
focused terrain fixture submits 30 rather than 42 indices while preserving
exact color/shadow pixels; it covers material splits, stretched bounds,
visibility masks, rebuilt groups and an off-camera caster's visible shadow.
Windows GPU runtime testing was not part of this comparison.

## Provenance and reproduction

The `metal-unculled` control has production source matching `73e5f0f6`; the
`metal-culled` candidate matches `88c7ff83`. Both were built at HEAD `820644dd`
with uncommitted changes. The control's complete source fingerprint also
includes the then-uncommitted terrain regression, so its production revision
and whole-tree fingerprint are distinct. The recorded fingerprints are:

- Control: `2731454ab93b656d1b50ec892baf790df45d20a0c5f6a16b56ef5136356965c1`
- Candidate: `3bbb4563ca644156f26e80a57c83236285ee8c92fe4d5ccf96e93e1d6aadf2ee`

Both labels have identical dependency, art and benchmark-fixture snapshots.
After building the two revisions under their matching labels with
`tools/bench_lvd_render.py build`, use fresh output directories:

```sh
python3 tools/bench_lvd_render.py run --out tmp/lvd-culling --labels metal-unculled,metal-culled --camera wide --units 100,300,600 --aa 4 --warmup 600 --frames 1800 --trials 3 --run-dir tmp/lvd-culling/wide-reproduction
python3 tools/bench_lvd_render.py run --out tmp/lvd-culling --labels metal-unculled,metal-culled --camera focused --units 300,600 --aa 4 --warmup 600 --frames 1800 --trials 3 --run-dir tmp/lvd-culling/focused-reproduction
```

The [evidence bundle](2026-12-12-lvd-metal-culling/README.md) retains every trial,
all raw frames, geometry counters, provenance, observer data and checks.
