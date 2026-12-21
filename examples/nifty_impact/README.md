# Impact League

An offline, single-player, five-a-side brawler. You play Azure and attack the
right goal. Flare attacks left. Score five first or lead at the end of 90
seconds of play. A tie stands. The clock waits for the first movement or
action, stops for celebrations and resumes with the conceding side in possession.

## Play

Use the [desktop OpenGL Nifty player](../nifty_examples.md). From the Polyworld
root, after packing once, launch either the self-contained game or the editable
source with live reload.

```sh
./tmp/polyworld_nifty tmp/nifty_impact/impact.zip
./tmp/polyworld_nifty examples/nifty_impact/game --art-pack tmp/nifty_impact/art --auto-reload
```

Connect your controller before starting or press **F6** after connecting it.
Impact League uses the first controller Paddy finds. Keyboard controls stay
active. The hints at kickoff and on pause use Xbox button names when connected.

| Keyboard | Gamepad | Action |
| --- | --- | --- |
| WASD or arrows | Left stick or D-pad | Move. Tilt the stick partway to walk. |
| Shift | LT | Hold to sprint. |
| Movement direction | Right stick | Aim passes and melee strikes independently of movement. Aim up or down to place a shot. |
| J | RB | Pass. Control switches to the receiver as the ball leaves your foot. On defence, switch players. |
| K | RT or B | Shoot at the opposite goal or throw a jab off the ball. |
| L / I | X / LB | Shove opponents away or pull one in and steal possession. |
| Space | A | Jump a tackle. Shoot in the air for a volley. |
| U | Y | Spend a full bar on a spinning Comet shot or, without possession, a radial Burst. |
| P | Start | Pause or resume. After the final whistle, press Start for a rematch. |
| F5 / Esc | | Restart at any time or exit. |
| 1 / 2 | | Inspect Azure or Flare. Press the same key again to resume. |
| O | | Cycle ink outlines from regular (default) to bold to off. |
| C / H / V | | Toggle close tracking, hide the HUD, or compare the base render with the finished frame. |

Try pointing the right stick down and tapping **RB** at kickoff to pass to
Rei while running in another direction. The yellow arrow at your feet shows
the stick direction. Centre the right stick to aim passes with movement and
automatically face nearby opponents in a fight. From a standstill, an
unaimed pass favours a forward runner.

Try **S + J** at kickoff. Control switches to Rei as the ball leaves Sora's
foot. Run right with Shift, jump over the challenge and press U. Ordinary
shots knock opponents down and lose power. Keepers can catch them. Comet can
travel through multiple defenders. Completed passes, brawls and time restore
energy. Shots outside the goal bounce back into play.

## Build the pack and test

The Nim packer uses the female library from the adjacent
[Polyworld Anime](https://github.com/treeform/polyworld_anime) checkout.
Tested with revision `611b2d3`. Keep the Git LFS assets available locally.
Refresh the dependencies from `nimby.lock` and rebuild the desktop player
for [Paddy](../../docs/nifty-engine-design.md#controllers-import-paddy)
and the `sceneDepth` post-process sampler. On Linux the player links to
libudev and libevdev.

```sh
git -C ../polyworld_anime lfs pull --include="assets/female/**"
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
nim c -r --path:../polyworld_anime/src --nimcache:tmp/cache_impact_pack -o:tmp/pack_impact examples/nifty_impact/pack_impact.nim
nim c -r --nimcache:tmp/cache_test_impact -o:tmp/test_impact examples/nifty_impact/test_impact.nim
```

Run `./tmp/pack_impact --reuse` to refresh the lettering, stadium and zip
after script edits. Rebuild the packer and run without `--reuse` to change
the roster, kits or animations. Press **1** or **2** to inspect the new kits.
The [tests](test_impact.nim) check the exported waistband clearance and
skin weights for all ten players. They also exercise the
native source game, interpreted zip and isolated [contact scenarios](contacts.nifty).
Both modes replay synthetic Paddy snapshots through the same
[controls](game/controls.nifty) used during live play.

## Rendering and animation

- [pack_impact.nim](pack_impact.nim) fits ten looks to the female skeleton
  using body weight, muscle, hip width, hair, eye and skin settings. The
  scene sets individual heights. [printshop.nim](printshop.nim) draws shirt
  numbers, trim, sock bands, boots, stadium boards and the scoreboard with Pixie.
- [tailoring.nim](tailoring.nim) fits the jersey hem and the concealed elastic
  to the same hip joint. It blends the shirt into the original spine weights
  and the shorts into each thigh. The cuffs and leg bands are printed directly
  on the fabric. Only the collar keeps raised trim.
- [motion.nim](motion.nim) generates eleven action clips by converting
  absolute joint orientations to parent-local tracks. The generator's
  Quaternius sprint supplies locomotion. [league.nifty](game/league.nifty)
  owns the 20 ms simulation, including jump trajectories and impact timing.
- [stadium.nifty](game/stadium.nifty) keeps the same sideline heading as
  the camera follows the play. [materials.nifty](game/materials.nifty)
  draws grass, field markings, contact shadows, spectators, goal nets and
  a panelled ball. The finish pass samples the toon renderer's full-resolution
  HDR frame for colour bands, impact flashes and shot trails.
- The pitch, terraces and net write zero alpha in the opaque world pass.
  The ink shader uses this mask to trace the outside of each silhouette.
  Inside, it compares camera-space distances from `sceneDepth` to separate
  overlapping limbs and uses colour contrast to pick up smaller details.
  Press **O** to compare line weights without changing the grading or effects.
  **V** bypasses the entire treatment and remembers the selected weight.
- Generated GLBs, textures, the zip and the library's credits and license stay
  under `tmp/nifty_impact`. The packer uses the repository's IBM Plex Sans
  font for raster lettering. This example is silent.
