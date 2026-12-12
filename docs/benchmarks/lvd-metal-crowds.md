# LvD crowd rendering on Metal

This benchmark compares OpenGL and Metal on the same populated Light vs Dark
river test map. It measures completed offscreen rendering, including the game's
pose preparation, world passes and HUD. It excludes simulation work and display
pacing. The results apply to this scene and machine, rather than every match or
displayed frame rate.

The measured renderer baseline is merge commit `c40aaeb4`, with benchmark-only
commit `8b549bcb`; the optimized renderer is `a276c66b`. Main subsequently gained
independent character-sampling, bounds, and travel-track changes through
`738da757`, plus dependency updates. Those later changes are not included in
these timings. This report isolates the two Metal changes on the recorded base.

The [post-merge comparison](lvd-metal-merged.md) measures the combined renderer
after those main-branch changes, with the old Metal executable rerun as a control.

## Results

The retained changes reduced Metal's median frame time by 7.6–13.2% across the
three crowd sizes. OpenGL still has the lower median in this workload. With 600
units, optimized Metal is within 2.3% of OpenGL and their trial ranges overlap.

| Units | OpenGL (ms/frame) | Metal baseline (ms/frame) | Metal optimized (ms/frame) | Metal reduction |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 3.031 | 3.796 | 3.295 | 13.2% |
| 300 | 6.272 | 7.002 | 6.468 | 7.6% |
| 600 | 11.095 | 13.025 | 11.350 | 12.9% |

Each final table entry is the median of three trial means. A trial mean is total
measured wall time divided by completed frames, including the final GPU drain.
The report retains every trial and its range; individual submission intervals
are not substituted for completed-frame time.

| Units | OpenGL trial range (ms/frame) | Metal baseline trial range | Metal optimized trial range |
| ---: | ---: | ---: | ---: |
| 100 | 2.993–3.113 | 3.774–3.798 | 3.283–3.333 |
| 300 | 6.120–6.313 | 6.906–7.068 | 6.446–6.529 |
| 600 | 10.775–11.361 | 12.919–13.445 | 11.207–11.359 |

These ranges are the minimum and maximum of three trial means, not confidence
intervals. All 27 cases passed, with 48,600 measured frames completed. The
[final summary](2026-12-11-lvd-metal-crowds/final-summary.json),
[full frame records](2026-12-11-lvd-metal-crowds/final-frames.json.gz) and
[run manifest](2026-12-11-lvd-metal-crowds/final-manifest.json) preserve every
trial and its provenance. The observer recorded no active external compiler or
test process in its 62 samples during this final run. Other background activity
remained, so these are shared-machine measurements, not an idle-machine result.

The completed exploratory comparisons below all used 300 units. They are
separate runs with shorter windows.

| Experiment | Warmup / measured frames | Trials | OpenGL | Metal baseline | Metal candidate |
| --- | ---: | ---: | ---: | ---: | ---: |
| Initial baseline | 120 / 300 | 1 | 6.149 | 7.120 | — |
| Bulk matrix packing | 240 / 600 | 3 | 6.276 | 7.098 | 7.034 |
| Packing plus forest indexing | 120 / 300 | 1 | 6.231 | 7.144 | 6.493 |

Values are milliseconds per completed frame; the three-trial row uses the
median trial mean. The exploratory runs guided the investigation; the complete
matrix above establishes the reported comparison across crowd sizes. The
[pilot summaries](2026-12-11-lvd-metal-crowds/pilot-summary.json),
[raw pilot frames](2026-12-11-lvd-metal-crowds/pilot-frames.json.gz) and
[build/run manifests](2026-12-11-lvd-metal-crowds/pilot-manifests.json) preserve
all 6900 measured frames, fixture records and build provenance.

## Machine and workload

- Apple M4 Pro, 24 GiB memory, macOS 27.2.1 (26B131).
- 1280 × 800 physical pixels, 4x world antialiasing, single-sample capture/HUD
  target, hidden window, vsync and presentation pacing disabled.
- Fixed river-map camera, 971 tree placements, 453 water tiles, 14 buildings and
  populations of 100, 300 and 600 units. Every unit center is inside the camera.
- Mixed Soldiers, Archers, Mages, Clerics and Knights, distributed across both
  banks. Idle and attack poses advance through the production animation sampler.
- Tree LOD 2, directional shadows, detailed water and automatic UI scaling. On
  this Retina display, content scale is 2 and the measured game UI scale is 0.5.
- Simulation remains at tick zero. Unit animation phases advance from the frame
  index at a fixed 60 Hz render step. The final simulation state hash must match
  the initial hash after restoring those explicit animation phases.

Water ripples follow the production wall clock. The simulation, placement and
unit animation sequence are fixed, but complete frames are not bitwise
deterministic. The `ambientOcclusion` fixture field records a configured
preference; LvD does not render a separate screen-space AO pass.

This is a renderer workload, not a moving battle or a pathfinding benchmark.
It uses LvD's normal fixed light direction and does not exercise terrain changes
from harvesting or building.

## Measurement protocol

The final comparison used 600 warmup frames, then 1800 measured frames, repeated
three times per backend and population. All binaries were built before timing.
The runner launches one process at a time and rotates backend and population
order between trials. OpenGL and Metal each allow at most three outstanding
logical frames. Warmup is drained before the clock starts; all measured frames
must complete before the clock stops.

The machine was allowed to settle for 30 seconds before the final matrix, with
two seconds between processes. On macOS each benchmark process receives
`-NSAppSleepDisabled YES`, for both OpenGL and Metal. This changes no persistent
system setting. An observer samples system load and active external build/test
processes every ten seconds; its sanitized record accompanies the results.

The primary measurement is:

```text
milliseconds per completed frame = elapsedMs / completedFrames
```

`workMs` ends at submission and is not completed-frame latency. `cpuMs` includes
frame-begin queue backpressure. Metal GPU timestamps sum command-buffer spans,
which can overlap; their sum is neither GPU utilization nor an additional cost
to add to the wall-clock result. Both baseline and optimized Metal builds enable
the same `metalProfile` instrumentation. OpenGL has no equivalent Metal profiling
overhead, so its comparison includes that instrumentation difference; Metal
before/after comparisons keep the instrumentation matched.

The runner checks frame counts and queue bounds, full fixture metadata, state
hashes, viewport, quality settings and visible unit counts. It fingerprints each
executable and its build's source and dependencies, while allowing deliberately
different source revisions for baseline and candidate labels. It rejects source
or dependency changes during measurement and preserves failed attempts.

Current runs also record the exact native art checkout revision and worktree
fingerprint before and after timing. The art used here is
`5ee13eef4c92f172694595a9fb9b9513ff3c51ad`. Historical build manifests without art
provenance are identified explicitly. Recognized lighting, shadow, camera and
capture environment overrides are removed so inherited tuning cannot silently
change the workload.

Two earlier long-running attempts were excluded. `final-4x/` was interrupted
after concurrent external compilation, a graphics test and simulator activity
appeared. `final-4x-quiet/` showed intermittent long stalls despite no observed
external compiler or test activity. Their raw samples remain local, and neither
attempt contributes to the tables or conclusions. The cause of the second
attempt's stalls was not established; the process-local App Nap argument is a
control in the final protocol, not evidence that App Nap caused those stalls.
The accepted matrix is `final-4x-noappnap/`.

## What the investigation found

The first CPU optimization bulk-copies contiguous `Mat4` values and joint
palettes into Metal's compatible `float4x4` uniform layout. The fast path checks
the scalar, column and array strides, preserving the general packing path for
padded layouts. The isolated palette-copy benchmark became roughly 35 times
faster. That did **not** become a comparable frame-time improvement: the
three-trial 300-unit check changed Metal from 7.098 to 7.034 ms per completed
frame, less than one percent. These shorter exploratory runs are separate from
the final matrix.

A Metal System Trace then showed that geometry processing dominated. For the
target process's 900 measured frames, summed active spans averaged approximately
5.31 ms in the vertex channel, 2.27 ms in the fragment channel and 0.073 ms in the
compute/blit channel. Render Commands 2 and 3 account for most vertex work;
their shadow/main-world roles are inferred from production encoder order because
the trace has no descriptive pass labels. These spans overlap and are not a
breakdown that sums to frame time.

Shader Timeline was disabled and no hardware counter set was captured. The
trace supports prioritizing geometry processing but cannot distinguish vertex
arithmetic from vertex-fetch bandwidth, quantify attachment bandwidth, or
separate trees from units inside a pass.

Metal previously uploaded expanded textured terrain/forest triangles despite
having an indexed-draw path. The retained geometry change gives Metal the shared
indexed representation. It shares only vertices whose complete packed attributes
are bit-identical, preserves triangle order and material seams, and bounds the
deduplication table to local blocks. It changes neither mesh detail nor texture
quality. The same indices are used by visible geometry and shadow draws.

The retained changes are `3ca8cb83` (matrix packing) and `a276c66b` (Metal forest
indexing), on top of benchmark-only revision `8b549bcb`. The final Nim source
fingerprint matches the frozen `metal-indexed` build manifest.

Static terrain-shadow caching was also investigated. The candidate kept a depth
map for stationary terrain casters, keyed by geometry revision, cutout-texture
revision, light transform and target dimensions. Units and buildings still drew
fresh into the restored live shadow map. The comparison found no useful improvement:
at 100 units, indexing alone was 3.339 ms versus 3.383 ms with caching; at 300
units, both were approximately 6.595 ms. Review also found a missing invalidation
when the last colored-prop or legacy-tree batch becomes empty. The cache
candidate was reverted. The final optimized renderer contains matrix packing
and exact forest indexing, with no terrain-shadow cache.

## Correctness and evidence

Performance comparisons keep visual settings fixed. The Polyworld unit suite
and focused renderer tests passed. Focused pixel regressions
cover separate character instances and skin palettes, uniform byte layout,
immutable uploads across queued frames, textured terrain, alpha cutouts and AA
composition. Metal GPU tests ran with API validation enabled. The
[validation record](2026-12-11-lvd-metal-crowds/validation.json) links the nine
retained-code test logs and records the benchmark consistency checks.
Screenshot comparisons inspect the same scene; exact full-image equality is not
expected because water uses wall-clock animation.

![Final indexed Metal renderer with 300 units and flanking forests](2026-12-11-lvd-metal-crowds/metal-indexed-300.png)

Local raw evidence is retained under `tmp/lvd-metal-crowds/`:

- `builds/<label>/build.json`: compile commands, source/dependency fingerprints
  and executable hashes.
- Each run directory's `run.json`, `raw/`, `logs/` and `summary.json`: every
  process, frame sample, fixture record and trial result.
- `matrix-packing/`: isolated packing timings and regression artifacts.
- `cache-comparison/summary.json`: the rejected shadow-cache experiment.
- `profile-v3/gpu-analysis.md` and `gpu-analysis.json`: target-process trace
  selection and GPU interval totals; exported trace tables remain alongside.
- `captures-v2/`: the corrected automatic-UI scene preflight.
- `tests/`: focused renderer validation logs and executables.

The [evidence bundle](2026-12-11-lvd-metal-crowds/README.md) includes final and
pilot frame records, build/run manifests, the sanitized observer, test logs,
trace analysis and the final scene capture. Larger traces and the two excluded
long-running attempts remain local artifacts. No samples from those attempts
are used in the tables or conclusions.

## Reproduction

Build OpenGL and baseline Metal from the benchmark-only revision `8b549bcb`, then
build the optimized label from revision `a276c66b`. Keep the output directory
across checkouts. A label names an artifact;
it does not select a source revision automatically.
Use runner revision `e50e3369` for the final timing command,
including its environment cleanup and process-local App Nap setting.

```sh
# At the benchmark-only source revision:
python3 tools/bench_lvd_render.py build --out tmp/lvd-render-reproduction --label opengl --backend opengl
python3 tools/bench_lvd_render.py build --out tmp/lvd-render-reproduction --label metal-baseline --backend metal

# At the final optimized source revision:
python3 tools/bench_lvd_render.py build --out tmp/lvd-render-reproduction --label metal-indexed --backend metal

# Return to e50e3369; finish all builds and let the machine settle:
python3 tools/bench_lvd_render.py run --out tmp/lvd-render-reproduction --labels opengl,metal-baseline,metal-indexed --units 100,300,600 --aa 4 --warmup 600 --frames 1800 --trials 3 --run-dir tmp/lvd-render-reproduction/final-matrix
```

The runner requires the project's `.deps` checkouts and the configured native
art checkout. Use fresh build labels and run directories to preserve earlier
evidence. Captures and diagnostic traces should run separately from timed trials.
