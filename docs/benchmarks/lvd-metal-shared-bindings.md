# Shared shader bindings for Metal, DX12 and Vulkan

Commit `df9f03a9` shares program-level uniform and texture binding metadata
between Metal and the native DX12/Vulkan implementation. Metal now resolves a
uniform name once for both stages and reads resolved texture references during
draws, removing the texture-name lookup from that loop. Stage-specific slots,
samplers, mutable resource references and missing-texture errors are preserved.

This centralizes duplicated logic in a 33-line helper; production source is
24 lines larger overall. It does not change visibility/culling, uniform byte
layouts, GPU memory handling or render-pass structure.

## Timing

Overall Metal frame time is essentially unchanged. The largest median reduction
is 0.55%, or 0.036 ms/frame, at 300 units. This supports keeping the shared
implementation for consistency and lower lookup overhead, without claiming a
substantial rendering speedup.

| Units | Before (ms/frame) | Shared bindings (ms/frame) | Reduction |
| ---: | ---: | ---: | ---: |
| 100 | 3.282 | 3.281 | 0.02% |
| 300 | 6.456 | 6.420 | 0.55% |
| 600 | 11.152 | 11.133 | 0.17% |

Values are medians of three trial means, measured as elapsed time divided by
completed frames, including the final GPU drain.

| Units | Before trial range (ms/frame) | Shared bindings trial range (ms/frame) |
| ---: | ---: | ---: |
| 100 | 3.2761–3.2957 | 3.2813–3.2914 |
| 300 | 6.4519–6.4683 | 6.4186–6.4304 |
| 600 | 11.1385–11.2009 | 11.0860–11.1377 |

These ranges are observed minima/maxima, not confidence intervals. The
100-unit ranges overlap; at 600 units their separation is only 0.0008 ms,
and the third trial pair is almost identical. Three trials do not establish
that these small differences will persist across runs.

## Workload and validation

The protocol matches the [post-merge comparison](lvd-metal-merged.md): Apple
M4 Pro with 24 GiB memory, 1280 × 800 pixels, 4× world AA, 971 trees, 453 river
tiles, 14 buildings and 100/300/600 animated units. Simulation remains paused.
Each process runs 600 warmup frames and 1800 measured frames, with sequential
execution and rotating label/population order. Both Metal builds have matching
profiling instrumentation and process-local App Nap suppression.

All 18 cases and 32,400 measured frames passed. Fixtures match between labels;
simulation hashes, quality settings, completed-frame counts, queue bounds,
binary hashes, source snapshots, dependencies and art checks passed. No external
build process was recorded in 80 five-second observer samples. This observation
does not prove that arbitrary test programs or other background activity were
absent.

The unit suite, uniform/layout and upload tests passed. Six Metal rendering
regressions passed with API validation, including shared names at different
stage slots, texture rebinding, sampler changes, pass transitions and queued
frames. LvD also passed OpenGL, DX12 and Vulkan semantic checks. Windows checks
used packaged shaders to avoid host-specific shader-tool paths; Windows GPU
runtime testing was not part of this comparison.

## Provenance and reproduction

The frozen `metal-integrated` baseline has production source identical to
`0464e44b`, with fingerprint
`1059647d3ab223b41bc31d8b52db51d37465ce00837e38fd06c4bc0099287e61`.
Its manifest records an earlier HEAD because it was built before the merge
commit. `metal-shared-bindings-final` was built before committing `df9f03a9`,
with fingerprint
`7da3832cb36793f3fc68fbfb24ec014e355da4f7877a6f1808ea763a438db361`.
Both labels have identical dependency and art snapshots.

After building these revisions with `tools/bench_lvd_render.py build` under
the matching labels, run:

```sh
python3 tools/bench_lvd_render.py run --out tmp/lvd-main-integration --labels metal-integrated,metal-shared-bindings-final --units 100,300,600 --aa 4 --warmup 600 --frames 1800 --trials 3 --run-dir tmp/lvd-main-integration/shared-bindings-reproduction
```

The [evidence bundle](2026-12-12-lvd-metal-shared-bindings/README.md) includes
every trial, all raw frames, provenance, observer data and validation results.
