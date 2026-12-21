# Ember | First Light

A four-second, silent sword flourish. Ember opens her eyes, draws the blade
over her shoulder, turns in the air and holds the last pose. Playback begins
on the first frame. **F5** replays the shot and **Escape** exits.

## Run

Use the [standard Nifty player](../nifty_examples.md) with desktop OpenGL.
Once packed, the zip includes everything the player needs.

```sh
./tmp/polyworld_nifty tmp/nifty_sword/sword.zip
```

To work directly on the camera, playback or street shader, mount
the generated art directory and run the source version.

```sh
./tmp/polyworld_nifty examples/nifty_sword/game --art-pack tmp/nifty_sword/sword_art --auto-reload
```

## Pack locally

The packer needs the sibling `../polyworld_anime` checkout with the Ember
preset and its female library downloaded through Git LFS. This is a separate
project from `polyworld_art`. The example was built with revision
`611b2d3` of Polyworld Anime. Run from the Polyworld root.

```sh
git -C ../polyworld_anime lfs pull --include="assets/female/**"
nim c -r --path:../polyworld_anime/src --nimcache:tmp/cache_pack_sword -o:tmp/pack_sword examples/nifty_sword/pack_sword.nim
```

[pack_sword.nim](pack_sword.nim) selects Ember with the generator's
`openLibrary` and `applyOutfit`, retains the visible meshes and includes the
library credits and license. It also writes the standalone sword in grip space
to `tmp/nifty_sword/katana.glb`. The character and game packages stay under
`tmp/` so the example can be rebuilt without checking in character assets.

## How it works

- [motion.nim](motion.nim) animates the reach and draw in one shot.
  The [katana](katana.nim) rests against Ember’s back until her fingers
  close around the hilt at 1.85 seconds. The camera cuts to the lunge at
  3.033 seconds. Two-bone inverse kinematics places the elbows and planted
  feet. During the spin each knee bends around a single hinge, letting
  the trailing heel fold up behind the hip.
- [expressions.nim](expressions.nim) keys Ember's eyelids and mouth corners
  as her smile settles into a focused look. The skeleton and facial motion
  share one four-second glTF clip.
- [trail.nim](trail.nim) samples the posed katana every five milliseconds
  during the cut. It bakes a translucent strip into the same clip. The
  bright edge follows the tip and fades over the last 160 ms of its path.
  Repack after editing the motion, blade geometry or trail.
- [main.nifty](game/main.nifty) samples that clip, moves the camera, and
  draws the sparks and flash. [materials.nifty](game/materials.nifty)
  controls the background crop and defocus. The empty crossing is original
  artwork made with OpenAI image generation.
- The timing and framing follow the opening of the
  [reference clip](https://x.com/Machinedelusion/status/2134455492038598775).
  No frames, models or audio from the clip are packaged.

After packing, check the native source version and interpreted zip together.

```sh
nim c -r --nimcache:tmp/cache_test_sword -o:tmp/test_sword examples/nifty_sword/test_sword.nim
```
