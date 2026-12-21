# Poseidon

Fly across an animated ocean in Polyworld. This native Nifty example ports
[owenyuwono/poseidon](https://github.com/owenyuwono/poseidon/tree/671053b812fcbffe8ecc4668eaa6ab7ffeb63287).
The game directory includes both sky panoramas. No downloads or browser
are needed to run it.

## Run

Use a desktop GPU and driver supporting OpenGL 4.3 compute shaders, with
four-sample RGBA16F render targets. Run from the Polyworld worktree root
with the usual Nim dependencies. On Windows, place the OpenAL DLL beside
the player if needed (`Copy-Item ..\openal\deps\win64\soft_oal.dll tmp\`).

```sh
nim c --nimcache:tmp/cache_engine -o:tmp/polyworld_nifty tools/polyworld_nifty.nim
./tmp/polyworld_nifty examples/nifty_poseidon/game --windowSize 1600x900
```

Poseidon starts in Golden Hour. Press **5** to face the sun and its
reflections, **T** to switch to midday, or **P** to try tropical water.

| Control | Action |
| --- | --- |
| Hold right mouse | Look around |
| WASD or arrows | Fly along the view and strafe |
| Q / E | Descend / ascend |
| Shift / wheel | Fly four times faster / adjust speed |
| 1 / 2 / 3 | Starting view / deck / aerial |
| 4 / 5 | Look up from four metres below sea level / face the sun |
| T / P | Switch sky / switch sea palette |
| + / − | Increase / decrease choppiness |
| Space | Pause the waves while keeping camera control |
| H | Show or hide the Silky settings panel |
| R / F5 | Reload the script preserving the view and settings / reset |
| Escape | Exit |

The low viewpoints stay at a fixed height. A crest can cover the deck
camera and a passing trough can expose the dive camera. Hold Q to dive
deeper. Live edits preserve the wave clock and foam history.

## How it works

[main.nifty](game/main.nifty) selects the panoramas, sets camera presets,
handles the controls and binds 18 live settings to Silky. The
[ocean module](../../src/polyworld/nifty_ocean.nifty) creates a retained
ocean node and passes bounded values to [Polyworld](../../src/polyworld/oceans.nim).
Flight controls pose a PerspectiveCamera. The script submits the scene and
camera with `render`. The OpenGL pass uses the camera and the ocean node's
world transform from that submission. Hiding or detaching the node excludes
the ocean. The ocean owns the world target while visible. The game can draw
UI and image overlays afterward.

The [OpenGL renderer](../../src/polyworld/backends/opengl/oceanrenderer.nim)
generates a 620 × 1280 radial grid and seeded Gaussian and surface noise.
Three 256 × 256 JONSWAP spectra cover 1024, 144 and 24 metre patches.
The game imports [game/shaders.nifty](game/shaders.nifty). Its
`oceanSpectrum` compute program rebuilds the initial spectrum when wind
settings change. The `oceanWaves` program runs the following transform.
Each frame, two compute dispatches perform the row and column Stockham
inverse FFTs in shared memory. Four complex fields per cascade carry the
displacement and its derivatives. Whitecaps come from the smallest
eigenvalue of the horizontal displacement Jacobian. Foam history drifts,
spreads and decays between simulation steps.

The `oceanWater` shader
combines dielectric Fresnel, wave scattering, glints, foam and underwater
refraction. The two sky rigs change the panorama, direct and ambient light,
haze and highlight response together. Four HDR samples per pixel are
resolved by `oceanResolve` before Khronos PBR Neutral tone mapping and sRGB output.

## Verify

These commands drive the real Nifty script. The graphics test uses a
hidden GL window and writes five frames under `tmp/livetest`. It also tests
live shader replacement and recovery from a missing pass in a temporary
game copy. The optional
20-second recording needs FFmpeg with libtheora.

```sh
nim c -r --nimcache:tmp/cache_ocean -o:tmp/test_nifty_ocean tests/test_nifty_ocean.nim
nim c -r --nimcache:tmp/cache_ocean -o:tmp/test_nifty_ocean_gl tests/test_nifty_ocean_gl.nim
nim c -r --nimcache:tmp/cache_ocean -o:tmp/record_poseidon tests/record_poseidon.nim
```

To compare the native frames with the pinned source, use Chrome with
WebGPU and Node.js. Clone once, then run the capture and comparison after
the GL test.

```sh
git clone https://github.com/owenyuwono/poseidon tmp/poseidon
git -C tmp/poseidon checkout 671053b812fcbffe8ecc4668eaa6ab7ffeb63287
npm ci --prefix tmp/poseidon --ignore-scripts --no-audit --no-fund
nim js -d:nodejs -o:tmp/poseidon/reference.mjs tests/capture_poseidon.nim
node tmp/poseidon/reference.mjs
nim c -r --nimcache:tmp/cache_compare -o:tmp/compare_poseidon tests/compare_poseidon.nim
```

Open `tmp/livetest/comparison.html` and drag across each view.
Both renderers use the original camera presets at 1600 × 900, advancing in
40 ms steps. The dive uses 4 seconds and the surface shots use 8 seconds.
The report measures absolute RGB differences without registration or
resizing. The difference images amplify the error by three.

## Credits

Poseidon © 2026 owenyuwono, [MIT license](LICENSE). The original credits
[gasgiant/FFT-Ocean](https://github.com/gasgiant/FFT-Ocean), Tessendorf,
Horvath, and the Jerlov water measurements tabulated by Solonenko and Mobley.
The midday sky is from Poseidon. The golden hour panorama is
[Skybox 131](https://freestylized.com/skybox/sky_131/) by FreeStylized,
distributed under its custom CC0 license.
