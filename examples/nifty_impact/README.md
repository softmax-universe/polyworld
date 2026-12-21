# Impact League

An offline, single-player, five-a-side brawler. You play Azure and attack the
right goal. Flare attacks left. Score five first or lead at the end of 90
seconds of play. A tie stands. The clock waits for the first movement or
action, stops for celebrations and resumes with the conceding side in possession.

## Launch

Use the [desktop OpenGL Nifty player](../nifty_examples.md). From the Polyworld
root, after packing once, launch either the self-contained game or the editable
source with live reload.

```sh
./tmp/polyworld_nifty tmp/nifty_impact/impact.zip
./tmp/polyworld_nifty examples/nifty_impact/game --art-pack tmp/nifty_impact/art --auto-reload
```

Connect your controller before starting or press **F6** to rescan. Click the
game window if it is in the background. Impact League uses the first Paddy
slot and keeps keyboard controls active. On Windows, Nifty also reads the
Steam Controller Puck directly if Paddy finds no standard gamepad.

## Main menu

Use the mouse, WASD, arrows, left stick or D-pad. Select **Play** or
**Tutorial** with a click, Enter, Space, A or Start. On the Play row, click
the difficulty arrows or press left or right. The choice carries over to
rematches and stays selected when you return to the menu.

| Match difficulty | How Flare plays |
| --- | --- |
| Rookie | Slower pursuit, shorter challenges and more time before shots. No CPU ultimate. |
| Standard | The original five-a-side match. |
| Pro | Faster pursuit, more anticipation of runs and quicker passes and shots. |

To return to the menu, press **Esc** twice or **Start**, then **LB**.
At the final whistle, Esc or LB goes directly to the menu.

## Tutorial

Start with Sora, Rei and a ball. The strip at the bottom shows the current
task, both input options and the next skill. Move, aim, sprint, complete a
pass, shoot, jump and volley. Rin joins for switching defenders, punching,
pushing, pulling, stealing and Burst. Finish with a Comet shot into the open
goal, then experiment in untimed free play with instant energy refills.

A check mark means the action worked. Keep practising as long as you like.
Shots reset and Rin gets back up. A missed jab or a blocked input leaves
the drill open. Passing back and forth works just like a match.

| Action | Keyboard | Controller | Mouse |
| --- | --- | --- | --- |
| Advance after success | Enter | R3 | Click Next |
| Previous drill | Backspace | View / Select | Click the lesson number |
| Reset the current setup | Tab | Pause and hold Y | Click the instruction |
| Return from free play | Enter | R3 | Click Menu |

## Match controls

Press **Start / Menu** to see the controls and pause play. The guide uses
Xbox button names and stays visible even with the match HUD turned off.
Press **Start** or **B** to resume. In a squad view, **B** goes back and
**Start** returns straight to the match.

| Keyboard | Gamepad | Action |
| --- | --- | --- |
| WASD or arrows | Left stick or D-pad | Move. Tilt the stick partway to walk. |
| Shift | LT or hold L3 | Sprint. |
| Ctrl + direction | Right stick | Aim passes and melee strikes. Aim up or down to place a shot. With Ctrl held, movement keys aim in place. |
| J | RB | Pass. Control switches to the receiver as the ball leaves your foot. On defence, switch players. |
| K | RT or B | Shoot at the opposite goal or throw a jab off the ball. |
| L | X or R4 | Shove an opponent away. |
| I | LB or L5 | Pull an opponent in and steal possession. |
| Space | A or L4 | Jump a tackle. Shoot in the air for a volley. |
| U | Y or R5 | Spend a full bar on a spinning Comet shot or, without possession, a radial Burst. |
| P | Start | Pause or resume. At the final whistle, press Enter or Start for a rematch. |
| C | R3 | Toggle the close camera. |
| H | View / Select or trackpad click | Toggle the match HUD. |
| 1 / 2 | Pause, then D-pad left / right | Inspect Azure or Flare. |
| O | Pause, then D-pad up | Cycle ink outlines from regular (default) to bold to off. |
| V | Pause, then D-pad down | Compare the base render with the finished frame. |
| F5 | | Reload the game at the main menu. |
| | Pause, then hold Y for one second | Restart the match or current drill. Release Y early to cancel. |
| Choose Quit twice | Pause, then hold X for one second | Exit the desktop player. |

L3 and R3 are stick clicks. L4, L5, R4 and R5 are optional rear grips.
Their shortcuts let you keep both thumbs on the sticks. The Steam and
quick-access buttons stay available to the system.

In a match, try pointing the right stick down and tapping **RB** at kickoff to pass to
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
for [Paddy](../../docs/nifty-engine-design.md#controllers-import-paddy),
`sampleBlend` and the `sceneDepth` post-process sampler. On Linux the player links to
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
[controls](game/controls.nifty) used during live play. They exercise the
[menu](game/menu.nifty), compare Flare's opening run at all three levels,
and complete the [tutorial](game/tutorial.nifty) on keyboard and controller.

## Rendering and animation

- [pack_impact.nim](pack_impact.nim) fits ten looks to the female skeleton
  using body weight, muscle, hip width, hair, eye and skin settings. The
  scene sets individual heights. [printshop.nim](printshop.nim) draws shirt
  numbers, trim, sock bands, boots, stadium boards and the scoreboard with Pixie.
- [tailoring.nim](tailoring.nim) fits the jersey hem and the concealed elastic
  to the same hip joint. It blends the shirt into the original spine weights
  and the shorts into each thigh. The cuffs and leg bands are printed directly
  on the fabric. Only the collar keeps raised trim.
- [motion.nim](motion.nim) retargets the [selected motion takes](moves/)
  to the anime skeleton and bakes 13 clips into each GLB. The match drives
  travel and airtime. Foot speed follows distance travelled, and the
  [scene](game/stadium.nifty) blends outgoing and incoming poses with
  `node.sampleBlend`. The kick reaches the ball on simulation tick 8,
  punches connect on tick 5 and Comet releases on tick 16.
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

## Tuning motion

Run the packer without `--reuse` after changing poses or retiming contacts.
The checked-in takes let the packer run offline with Nim. For fast inspection
use **C** and **H** to watch the active player up close with the HUD hidden.

Each row of a take contains a 30 Hz source frame index, hip position in
millimetres, then 22 global XYZW quaternions scaled by 10,000 in the
`Bones` order of [motion.nim](motion.nim). The source faces +Z with Y up.
The packer aligns the support foot, removes forward travel, blends loop seams
and converts rotations to joint-local tracks at 20 ms intervals. The
`remap` points pair match milliseconds with source frames.

### Optional motion generation

The takes were generated with [Kimodo](https://github.com/nv-tlabs/kimodo/tree/e1c219c99b4b94ba48be1fb6a1cbc64ecee4c954)
using [SOMA RP v1.2](https://huggingface.co/nvidia/Kimodo-SOMA-RP-v1.2)
and the [Qwen encoder adapter](https://github.com/ubaada/kimodo-qwen-adapter/tree/9d78389a1478e1e622adf80adf9448e449cb5973).
[generate_takes.py](generate_takes.py) records the prompts, batches, random
seeds and frame selections. Only this optional step needs PyTorch.

Use a Python 3.11 environment with Kimodo and the adapter on `PYTHONPATH`.
The original run used CPU float32, PyTorch 2.8, Transformers 5.1, PEFT 0.18
and SciPy. From the repository root, generate a batch of candidates with

```sh
python examples/nifty_impact/generate_takes.py --batch 86
```

The number at the end of a take name identifies its batch. Omit `--batch`
for all six batches. The script writes to `tmp/nifty_impact/candidates`.
Review the timing and limb contacts before copying a new take to `moves/`.
Different devices and library versions can change the generated movement.
