# LvD Metal System Trace analysis

Target: bench-render PID 84221 on M4 Pro. Trace is diagnostic, not an uninstrumented performance trial.

Exports: gpu-intervals.xml, encoders.xml, application-intervals.xml, shaders-counters.xml. Resolved XML ID references and retained only process 84221 in the adjacent *-target-rows.json files.

The capture contains 1040 command buffers, matching the renderer report. Select the last 900 in first CPU encoder-creation order, excluding 20 startup buffers and 120 warmup frames. Every selected buffer has GPU intervals. The standard report completes exactly 900 frames and drains the bounded queue.

| Encoder | GPU channel | Mean summed active span per completed frame (ms) |
| --- | --- | ---: |
| Blit Command 1 | Compute | 0.0042 |
| Blit Command 4 | Compute | 0.0511 |
| Blit Command 6 | Compute | 0.0176 |
| Render Command 0 | Fragment | 0.0006 |
| Render Command 0 | Vertex | 0.0065 |
| Render Command 2 | Fragment | 0.5469 |
| Render Command 2 | Vertex | 1.8198 |
| Render Command 3 | Fragment | 1.3972 |
| Render Command 3 | Vertex | 3.4211 |
| Render Command 5 | Fragment | 0.1244 |
| Render Command 5 | Vertex | 0.0192 |
| Render Command 7 | Fragment | 0.0179 |
| Render Command 7 | Vertex | 0.0386 |
| driver-generated | Fragment | 0.1795 |

Render Command 2 and Render Command 3 account for almost all vertex work. Their likely roles are shadow geometry and main-world geometry, inferred from the production encoder order; the capture contains no descriptive pass labels, so it cannot independently identify trees versus characters inside them.

Vertex-channel work is dominant (approximately 5.31 ms/frame), compared with fragment-channel work (2.27 ms/frame) and compute/blit-channel work (0.073 ms/frame). Vertex-channel time includes geometry processing and associated memory/tiling costs, not isolated shader arithmetic. Summed spans may overlap and must not be interpreted as GPU utilization or added to CPU time.

The trace was recorded with Shader Timeline Disabled and Counter Set null. Shader names are listed, but there are no sampled shader timeline/counter data. Consequently this capture cannot establish vertex-ALU versus vertex-fetch bandwidth, nor quantify attachment bandwidth. The two driver-generated fragment intervals per frame are unlabelled; do not assign them to a particular pass without further evidence.

This supports prioritizing geometry reduction/indexing experiments. It does not by itself prove whether forest meshes or unit meshes dominate. Separate quiet scaling experiments or labelled per-pass captures are needed for that attribution.

Raw totals, representative ordered intervals, and selection provenance are in gpu-analysis.json.
