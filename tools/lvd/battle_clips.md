# Recording Light vs Dark balance trials

Run from the Polyworld root with the game assets available. The recorder
needs OpenGL and FFmpeg with libx264 on PATH. These commands use PowerShell.

```powershell
$out = "tmp/lvd-balance-site"
nim c -d:headless --nimcache:"$out/c-sim" -o:"$out/sim.exe" tools/lvd/balance_rules.nim
nim c --nimcache:"$out/c-cat" -o:"$out/catalog.exe" tools/lvd/battle_catalog.nim
nim c --nimcache:"$out/c-clip" -o:"$out/clips.exe" tools/lvd/battle_clips.nim

& "$out/catalog.exe" prepare $out
& "$out/sim.exe" concrete "$out/battles.csv" 8 --jobs=8
& "$out/sim.exe" concrete "$out/supplement.csv" 8 --jobs=8 "--concrete-manifest=$out/supplement.json"
& "$out/clips.exe" "$out/battles.csv" "$out/site/media"
& "$out/clips.exe" "$out/supplement.csv" "$out/site/media" "--concrete-manifest=$out/supplement.json"
& "$out/catalog.exe" export $out
```

The first CSV covers the concrete balance rules. The supplement restores the
archived 15 archers vs 13 riders cell and exercises the army sizes from
the upgrade study under the current rules. It does not search for new
break-even counts or change the active balance suite.

The renderer follows seed 1 with the original starting sides. It observes
the same simulator used to write the CSV and checks the entire result row
and the last frame's survivors and HP. Append labels such as
`archers7-soldiers8-u0` to the clips command to refresh specific recordings
from an existing CSV. Keep the supplement flag for supplemental labels.

Export checks poster coverage, the full set of mirrored trials and the
recorded results. It refreshes the data and media for a local viewer under
`site/`. Keep that viewer and generated artifacts in ignored storage.

* `battles.csv` contains all trials with the simulator's column names.
* `battles.js` exposes the catalog as `window.BATTLES` for offline playback.
  Each trial contains seed, mirror, outcome, seconds, survivors A and B,
  and whether the trial met its goal.
* `media/<label>.mp4` and `.png` are the clip and its preview. The corresponding
  JSON stores the recorded CSV row, frame rate, ticks per frame and samples.
  Each sample contains tick, survivors A and B, then HP A and B. For longer
  fights the last frame can cover fewer ticks than the other frames.
