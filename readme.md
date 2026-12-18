# Polyworld

Polyworld is a low-poly 3D game engine written in Nim for AI research. It
provides deterministic simulation, procedural maps, pathfinding, rendering,
and shared UI, with native and browser clients.

## Games

Games built on the engine include:

- **[Gods of the Arena (GotA)](https://softmax-universe.github.io/polyworld-buff/GOTA/)**:
  `MOBA`: Two teams of five heroes fight through lanes and jungle camps to destroy
  the enemy fort. Heroes gain levels, buy equipment, and use abilities.
- **[Light vs Dark](https://softmax-universe.github.io/polyworld-buff/LvD/)**:
  `RTS`: Two opposing commanders gather resources, build armies, and battle for
  control of the map.
- **[Call to Adventure](https://softmax-universe.github.io/polyworld-buff/CTA/)**:
  `ARPG`: Four heroes explore a dungeon, fight monsters, and collect treasure.
  Surviving heroes compete to return with the most gold.
- **[Monster](games/monster/notes.md)**: Teach Moss through typed or spoken
  instructions in a native village simulation.

## AI research

[Live players](docs/agent-players.md) can join Light vs Dark, Gods of the Arena
and Cards and Casters through a local socket, MCP or AIDE 2.

AI agents control players through BASIC scripts using each game's observations
and commands. Headless matches run without graphics for fast evaluation.
Seeded maps, saved configurations, and action replays make runs reproducible.
Native and browser replay viewers let you inspect decisions, pause playback,
and compare strategies.

Game integrations start hosts with [`initPolicyHost`](src/polyworld/policyhosts.nim),
then register game observations and actions. Schema hosts omit the seat; runtime
hosts pass their policy slot. This keeps [optional annotations](coworld/integration.md#policy-annotations)
and future shared policy capabilities consistent across native and browser games.

Light vs Dark, Gods of the Arena and Cards and Casters automatically
[send recordings to Softmax Traces](docs/recordings.md) without a login.
This includes browser, desktop, private room and headless matches. Uploads
contain every player's moves and omit names and chat text. Only the original
host sends a multiplayer recording. Turn off **Settings → Networking →
Auto-upload replays** or set `POLYWORLD_RECORDINGS=off` before launching
a native game to keep it local.

## Run locally

Use Nim 2.2.10 or newer. On machines with a `~/p` workspace, keep the
dependency checkouts listed in `nimby.lock` directly under `~/p`. Builds from
worktrees use the same checkouts. A missing checkout produces an error with
its expected path.

On machines without a `~/p` workspace, install the pinned revisions into a
checkout-specific cache from the repository root:

```sh
POLYWORLD_DEPS="$PWD/tmp/coworld/deps" nim r coworld/tools/sync_dependencies.nim
```

Subsequent Nim builds use this cache automatically. After a lockfile change,
run `nim r coworld/tools/sync_dependencies.nim` again. An explicit
`POLYWORLD_DEPS` selects a different location. Without a local cache or
override, builds use sibling dependency checkouts.

Clone the art library beside this repository:

```sh
git lfs install
git clone --depth 1 git@github.com:Metta-AI/polyworld_art.git ../polyworld_art
git -C ../polyworld_art lfs pull
```

This downloads the current art checkout with shallow Git history. LFS fetches
the files for that checkout, rather than every historical version. Omit
`--depth 1` if you want the full commit history for contributing to the art.

The `polyworld_art` repository contains mostly CC0 AI-generated artwork, along
with openly licensed third-party assets and their notices.
See its README and per-file license inventory for reuse and contribution terms.
Git LFS is required for models, images, fonts and editable art sources.
Heartleaf and Cards and Casters assets are not part of this migration.

From the repository root, launch a game with its bundled baseline agents:

```sh
nim r games/gods_of_the_arena/gota.nim --bot games/gods_of_the_arena/players/base.bas:10
nim r games/light_vs_dark/lvd.nim --bot games/light_vs_dark/players/base.bas:2
nim r games/call_to_adventure/cta.nim --bot games/call_to_adventure/players/base.bas:4
```

Use `-d:headless` to run without a window, `--record PATH` to save a match,
and `--replay PATH` to watch it. Build a browser client with `-d:emscripten`.

On Windows, select DirectX 12 with `-d:useDirectX` or Vulkan 1.4 with
`-d:useVulkan`. On macOS, select Metal with `-d:useMetal4`. See the
[rendering backend guide](docs/backends.md) for build tools and GPU tests.

### Light vs Dark Windows builds

Run **Release Light vs Dark (Windows)** in GitHub Actions. It reads
`ReplayGameVersion` from `games/light_vs_dark/versions.nim` and increments the
highest numbered release tag for that game version. For example, `lvd-v152`
is followed by `lvd-v152.1` and `lvd-v152.2`. Version 153 starts at `153.1`.
Each release gets a separate ZIP. The build number appears in the window
title, main menu and Windows file properties. Replays and multiplayer still
use the gameplay version.

Local Windows builds of `games/light_vs_dark/lvd.nim` use the tags available
in the checkout and a per-version counter under `tmp/lvd-windows/`. A local
compile reserves its number before linking and does not create a Git tag.
Clearing the counter resets local numbering to the highest available tag.
Install MinGW's `windres` to include Windows file properties in local builds.

### Tests

Game-specific tests live in `games/<game>/tests/`; shared engine and
cross-game tests live in `tests/`. Run commands from the repository root:

```sh
nim r tests/tests.nim
nim r games/gods_of_the_arena/tests/tests.nim
```

The root suite includes the game tests. CI also runs `tests/all.nim` for
recording determinism and the focused integration checks.
