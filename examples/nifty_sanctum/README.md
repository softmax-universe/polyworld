# Cinderwake Sanctum

A quiet courtyard under rain. Firelight spills from two braziers onto the
steps, and a cold light shines through the grille and up from the well.
The scene opens directly into the view with no HUD or player character.

## Run

From the Polyworld root with the dependencies in `nimby.lock` and desktop OpenGL,
build the standard Nifty runner and launch the game directory.

```sh
nim c --nimcache:tmp/cache_polyworld_nifty -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_sanctum/game --auto-reload
```

On Windows the executable is `tmp\polyworld_nifty.exe`. All assets are included.

| Input | Action |
| --- | --- |
| 1 | Reset to the wide view |
| 2 | Look down on the wet stone and steps |
| 3 | Move closer to the well |
| Arrow keys | Orbit and tilt around the current focus |
| Hold middle mouse and drag | Pan across the courtyard |
| Mouse wheel | Zoom at the cursor, including during a drag |
| Space | Pause or resume the weather and light while inspecting the scene |
| Escape | Exit |

## How it works

[main.nifty](game/main.nifty) builds the scene once. The arch mouldings,
well coping and tapered branch sections share indexed meshes from
[masonry.nifty](game/masonry.nifty). The seed fixes the tree, rubble and leaf
placements across runs. Each frame updates the camera and the time and eye
uniforms on a shared set of materials.

[materials.nifty](game/materials.nifty) uses world coordinates for the paving
joints, puddles and ripple rings. It samples turbulent flame density along the
view ray up to the visible surface, so the basket can obscure the fire.
Reflections approximate the openings, bars and light sources analytically.

The paving uses a [visibility texture](game/shadows.png). Red holds the moon
shadow, green and blue hold the two fire shadows, and alpha holds contact
occlusion. The lights change intensity live. The shadows assume stationary
scenery and light positions. After moving a caster, regenerate the texture
with the [Nim baker](bake_shadows.nim) and restart the scene.

```sh
nim c -r --nimcache:tmp/cache_sanctum -o:tmp/bake_shadows examples/nifty_sanctum/bake_shadows.nim
```

## Check

```sh
nim c -r --nimcache:tmp/cache_test_nifty_sanctum -o:tmp/test_nifty_sanctum tests/test_nifty_sanctum.nim
./tmp/polyworld_nifty examples/nifty_sanctum/game --windowSize 1600x1000 --frames 101 --screenshot tmp/livetest/sanctum.png
```

The lighting study was inspired by [Dream Loop](https://github.com/achimala/dream-loop)
and its [Drowned Cathedral demo](https://dream-loop-demo.anshu.dev/).
The geometry, shader code and lighting texture are original to this example.
