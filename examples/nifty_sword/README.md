# Ember | First Light

Ember draws her katana, turns through a backhand cut and sinks into a low
lunge. She follows with a one-handed cartwheel, a high kick, a tucked
backflip and a diagonal cut. The silent 8.4-second clip plays on load and
holds the last pose. **F5** replays it and **Escape** exits.

## Run

Use the [standard Nifty player](../nifty_examples.md) with desktop OpenGL.
Once packed, the zip includes everything the player needs.

```sh
./tmp/polyworld_nifty tmp/nifty_sword/sword.zip
```

To work directly on the camera, playback or street shader, mount
the generated art directory and run the source version.

```sh
./tmp/polyworld_nifty examples/nifty_sword/game --art-pack tmp/nifty_sword/sword_art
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

- [motion.nim](motion.nim) blends the reach and draw into a full turn
  from a [Kimodo motion take](spin.txt). The [katana](katana.nim) rests
  against Ember's back until she grips it at 1.85 seconds. As she steps
  through the turn, the forearm guides the blade and her free arm opens
  for balance. After the lunge at 4 seconds, the animation blends the
  next four takes at the steps between moves. The left palm anchors
  the cartwheel and the right boot supports the kick. Two-bone inverse
  kinematics plants the boots as she settles into the final stance.
  [shadows.nim](shadows.nim) bakes the boot shadows into the same clip.
- [expressions.nim](expressions.nim) keys Ember's eyelids and mouth corners
  as her smile settles into a focused look. The skeleton and facial motion
  share one glTF clip.
- [trail.nim](trail.nim) samples the posed katana every five milliseconds
  during each stroke. One translucent strip collapses between cuts. The
  bright edge follows the tip and fades over the last 160 ms of its path.
  Repack after editing the motion, blade geometry or trail.
- [main.nifty](game/main.nifty) samples that clip, moves the camera, and
  draws the sparks and flash. [materials.nifty](game/materials.nifty)
  controls the background crop and defocus. The empty crossing is original
  artwork made with OpenAI image generation.
- The first four seconds follow the opening of the
  [reference clip](https://x.com/Machinedelusion/status/2134455492038598775).
  No frames, models or audio from the clip are packaged.

After packing, check the native source version and interpreted zip together.

```sh
nim c -r --nimcache:tmp/cache_test_sword -o:tmp/test_sword examples/nifty_sword/test_sword.nim
```

## Regenerate the motion (optional)

Packing and playback use the checked-in takes and require no neural network.
[generate_take.py](generate_take.py) uses the same PyTorch, Kimodo SOMA RP
v1.2 and Qwen adapter setup as [Impact Soccer](../nifty_impact/README.md#optional-motion-generation).
From the repository root with that environment active, run

```sh
python examples/nifty_sword/generate_take.py --batch spin --seeds 28 37
python examples/nifty_sword/generate_take.py --batch aerial --seeds 47 99
```

The script writes candidates under `tmp/nifty_sword/candidates`. These are
the takes selected from the CPU float32 runs.

| Move | Candidate | Packer input |
| --- | --- | --- |
| Opening turn | `spin28_0.txt` | [spin.txt](spin.txt) |
| Cartwheel | `aerial47_1.txt` | [wheel.txt](wheel.txt) |
| High kick | `aerial47_3.txt` | [kick.txt](kick.txt) |
| Backflip | `aerial99_0.txt` | [tuck.txt](tuck.txt) |
| Finishing cut | `spin37_1.txt` | [slash.txt](slash.txt) |

Keep each prompt batch intact to reproduce the noise. [take.nim](take.nim)
reads 72 frames at 30 Hz per take in Impact's 22-joint format. The packer
retimes each move and adjusts the sword arm, gaze and contacts for Ember's
proportions. Check the blade clearance and trail timing when replacing a take.
