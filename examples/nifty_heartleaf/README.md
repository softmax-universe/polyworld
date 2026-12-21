# Heartleaf

Explore the pixel village as Ivan, the gnome with the red cap. Meet eight
neighbors and earn a heart from each by sharing something you picked. The
game starts beside Yura. Talk to him, then walk northwest through the gap in
the fence. Pick the crop on the right before stepping up to Sasha's door.

## Play

Build the current [Nifty player](../nifty_examples.md) from the Polyworld
root. The game folder includes the art. Walking, harvesting and gifting work offline.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_heartleaf/game
```

Choose **Play** on the signpost. Use the left stick or D-pad and **A**
to select, or **B** to go back. You can also click a sign or use **W/S**
or the arrow keys and **Enter**. **How to play** and the village prompts
switch to the controls you use. **Quit** asks for confirmation and defaults
to **Stay**.

Press **Start** or **Esc** to pause. Press it again or choose **Resume**
to return to the same place with your food and friendships intact. Pausing
stops voice playback and discards unfinished recordings. Quitting ends the
visit. Progress lasts only while the game is running.

| Gamepad | Keyboard | Action |
| --- | --- | --- |
| Left stick or D-pad | WASD or arrows | Walk in eight directions. Tilt lightly to slow down. |
| Hold RT | Hold Shift | Run. |
| Hold Y | Hold V | Talk to the named gnome. Release to send. |
| A | E or Space | Pick a crop at a gold exclamation mark or use a door. |
| X | G | Give food to a nearby neighbor. Each neighbor gives one heart. |
| Start | Esc | Pause or resume. |
| B | Esc | Back out of a menu page. |

If you plug in a controller after launch, press **F6** to rescan with
Paddy. **F5** resets the game and returns to the title screen.

Each cottage opens onto the same furnished floor plan, as in the original.
Walk to the mat by the round door at the **top** of the room to go outside.
Sasha, Nikita and Egor are home. Look for the other five around the lanes,
gardens and well. The game keeps your harvest and friendships until restart.

## Talk to a gnome

Run the desktop player with an OpenAI API key in `OPENAI_API_KEY` or
`~/secrets/openai.key`. Keep it outside the game directory and zip.
On Windows, put `soft_oal.dll` beside the player as described in the
[examples guide](../nifty_examples.md).

Hold **Y** on the controller or **V** on the keyboard as soon as the village
appears. Ask Yura what to pack for a picnic, then release the button.
Your words and his answer appear below the village. Keep moving while
you speak. Another press interrupts the reply.
Outside, the nearest outdoor gnome answers. Inside, you can call the owner.
In Ivan's own cottage, the closest gnome to the doorstep answers.

The microphone records only while you hold the talk button. Release sends
the recording to OpenAI for transcription and a spoken answer. Disconnecting
the recording controller cancels the turn. A gift with **X** or **G** requests
a spoken reaction without recording. The game receives the caption text.
Both actions can incur API charges. Keep recordings between 100 ms and 30
seconds. Losing focus cancels an unfinished recording. The session closes
when you switch gnomes, switch windows, reload or leave it idle for 45 seconds.

[neighbors.nifty](game/neighbors.nifty) pairs each gnome with a voice
and a speaking style. Edit the brief, roles and gift reactions there.
`OPENAI_REALTIME_MODEL` overrides the Voice Lab model and
`OPENAI_REALTIME_VOICE` gives everyone one voice. The
[Nifty voice API](../../docs/nifty-engine-design.md#push-to-talk-import-voice)
also works in other scene packages.

## How the example works

- [main.nifty](game/main.nifty) runs the simulation and draws one Pixie
  canvas. The [pixel API](../../docs/nifty-engine-design.md#pixel-games)
  presents it centered at whole-number magnification without a 3D scene.
- [menu.nifty](game/menu.nifty) keeps a separate clock for the fireflies,
  smoke and gnomes so the village stays paused. The game's `handlesEscape`
  setting sends Esc to the script.
- [controls.nifty](game/controls.nifty) reads Paddy and keyboard input,
  filters stick drift and tracks which button prompts to show.
- [village.nifty](game/village.nifty) checks a foot pixel on each step
  against the current walk mask. The [landmarks](game/landmarks.nifty)
  come from the original resource rectangles.
- [sprites.nifty](game/sprites.nifty) scrolls the map, sorts gnomes by
  foot position, selects four-direction frames from a sprite sheet and
  draws the overhang last. The room uses the same pipeline with its own
  mask and furniture.
- [hud.nifty](game/hud.nifty) draws the recording meter and word-wrapped
  subtitles using Tiny5. Press **R** to reload edits to the gnomes.

Run the keyboard, simulated Paddy and voice tests from the same directory.

```sh
nim c -r --nimcache:tmp/cache_test_nifty_heartleaf -o:tmp/test_heartleaf tests/test_nifty_heartleaf.nim
nim c -r --nimcache:tmp/cache_nifty_voice -o:tmp/test_nifty_voice tests/test_nifty_voice.nim
```

The optional live test uses the configured key to synthesize the player
question and talk to Yura and Sasha without opening any audio devices.

```sh
nim c -r --nimcache:tmp/cache_manual_voice -o:tmp/manual_voice tests/manual_nifty_voice.nim
```

## Source and optional art import

The crest, maps, walk masks, gnomes, portraits, food, banner, Tiny5 glyphs, village
landmarks and resident names come from the original 2D
[BitWorld Heartleaf](https://github.com/softmax-universe/coworld-heartleaf/tree/36acfcaf30668f2723f5447ad36faefccd5abba5)
by treeform. The [MIT notice](game/art/LICENSE) travels with the game.
The single-player dialogue, patrols and food-sharing goal are local to
this example. The hosted players, league and dinner scoring are outside its scope.

To refresh the runtime art, check out that source and its pinned
[BitWorld dependency](https://github.com/softmax-universe/bitworld/tree/64af6ccf789954919a0a2fdd4e8912a7faece645)
in sibling directories. The exporter reads Aseprite layers and both resource
files. It replaces the runtime PNGs, license and `landmarks.nifty`.
The exporter also runs [menu_art.nim](menu_art.nim), which draws the
wooden signs and packs the title screen's lighting and lettering.

```sh
nim c -r --path:../bitworld/src --nimcache:tmp/cache_heartleaf_assets -o:tmp/export_heartleaf examples/nifty_heartleaf/export_art.nim ../coworld-heartleaf/data
```
