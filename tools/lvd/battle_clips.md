# Recording Light vs Dark balance trials

Run from the Polyworld root with the game assets available. The recorder
needs OpenGL and FFmpeg with libx264 on PATH. These commands use PowerShell.

```powershell
$out = "tmp/lvd-balance-site"
nim c -d:headless --nimcache:"$out/c-sim" -o:"$out/sim.exe" tools/lvd/balance_rules.nim
nim c -d:headless --nimcache:"$out/c-open" -o:"$out/measure.exe" tools/lvd/opening_catalog.nim
nim c --nimcache:"$out/c-cat" -o:"$out/catalog.exe" tools/lvd/battle_catalog.nim
nim c --nimcache:"$out/c-clip" -o:"$out/clips.exe" tools/lvd/battle_clips.nim

& "$out/catalog.exe" prepare $out
& "$out/sim.exe" concrete "$out/battles.csv" 8 --jobs=8 "--concrete-manifest=$out/tiers.json"
& "$out/sim.exe" concrete "$out/supplement.csv" 8 --jobs=8 "--concrete-manifest=$out/supplement.json"
& "$out/measure.exe" "$out/openings.json"
& "$out/clips.exe" "$out/openings.json" "$out/site/media" --openings
& "$out/clips.exe" "$out/battles.csv" "$out/site/media" "--concrete-manifest=$out/tiers.json"
& "$out/clips.exe" "$out/supplement.csv" "$out/site/media" "--concrete-manifest=$out/supplement.json"
& "$out/catalog.exe" export $out
nim c -r --nimcache:"$out/c-armies" -o:"$out/render-armies.exe" tools/lvd/render_armies.nim "$out/portraits" --counter-chart
nim c -r --nimcache:"$out/c-page" -o:"$out/page.exe" tools/lvd/atlas/build.nim $out
```

The viewer reuses saved battle trials and the counter chart uses portraits from
the game renderer. For viewer-only edits, reuse the existing export and portraits
and run just the last command. Open `site/index.html#counters` or run
`node tools/lvd/atlas/check.cjs tmp/lvd-balance-site/site` with Playwright Core
and Chrome available. The chart groups direct tier tests by the units that
fight, with separate recordings for each budget. Mixed formations and upgrades
do not establish counters. The Results layer uses the tier threshold on wins,
while Goals follows the test's objective of elimination or tower defense.

Battle trials use a field 29 tiles wide and 19 tiles high, centered on tile
(40, 40). The extra five tiles on each side give armies room to retreat
without moving their starting formations. The dark margin and gold line
in recordings mark the actual movement boundary. Archers can fire while
retreating until they reach the edge. Summoners leave the board
after casting. After six seconds without a change in army HP, idle fighters
sweep back across the middle to regain contact. Only tower defenses can pass
with a draw or a timeout. Build orders retain their original map.

The tier layouts and the upgrade break-even poster define the battle list.
The first CSV covers the three tiers. The second uses the upgrade poster’s
army sizes under current rules. Export filters out other rows present in
older CSVs. This does not rerun the search for break-even counts.

The opening runner uses the best saved plan for each economy from
`docs/lvd-balance/build-orders.json`. It remeasures those candidates and
selects the fastest completed run for each goal, preferring one Hall on ties.
The recorder verifies the selected run’s final state hash and event log.
Its frame samples store tick, gold, wood, food used and food capacity.
The timeline retains exact game ticks even when a clip skips between them.

For battles the renderer follows seed 1 with the original starting sides. It observes
the same simulator used to write the CSV and checks the entire result row
and the last frame's survivors and HP. Append labels such as
`archers7-soldiers8-u0` to the clips command to refresh specific recordings
from an existing CSV. Keep the supplement flag for supplemental labels.

Export checks poster coverage, the full set of mirrored trials and the
recorded results. It refreshes the data and media for a local viewer under
`site/`. Keep that viewer and generated artifacts in ignored storage.

* `battles.csv` contains all displayed battle trials with the simulator's column names.
* `battles.js` exposes the catalog as `window.BATTLES` for offline playback.
  Each trial contains seed, mirror, outcome, seconds, survivors A and B,
  and whether the trial met its goal.
* `media/<label>.mp4` and `.png` are the clip and its preview. The corresponding
  JSON stores the recorded CSV row, frame rate, ticks per frame and samples.
  Each battle sample contains tick, survivors A and B, then HP A and B. For longer
  fights the last frame can cover fewer ticks than the other frames.
