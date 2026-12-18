# Playing a live seat

Light vs Dark, Gods of the Arena and Cards and Casters can seat an external
controller alongside people and BASIC bots. Run one native player process per
direct agent. It owns a normal bot seat, simulates the game locally and sends
orders through the same room protocol as the desktop client. The relay never
runs external code.

The host uploads [a match recording](recordings.md) by default, including
private local play. Set `POLYWORLD_RECORDINGS=off` on the host to disable
capture and delivery.

## Try Light vs Dark

Follow [Run locally](../readme.md#run-locally) to install the pinned Nim
dependencies. From the repository root, run the following in a shell.

```sh
nim c -d:release -o:./agentplayer tools/agentplayer.nim
export POLYWORLD_AGENT_TOKEN="$(openssl rand -hex 32)"
./agentplayer --game:lvd --seat:1 --bot:2=games/light_vs_dark/players/base.bas \
  --name:Scout --replay:practice.replay &
```

Without a room flag this runs a private in-process relay. The game advances in
real time. In the same shell, send a worker to mine gold.

```sh
uv run --with websockets python - <<'PY'
from tools.player import Player
p = Player()
try:
    snapshot = p.observe()
    view = snapshot["view"]
    worker = next(e for e in view["entities"]
                  if e["owner"] == view["player"] and e["kind"] == "PeonUnit")
    mine = next(e for e in view["entities"] if e["kind"] == "mine")
    print(p.act(snapshot, {"kind": "harvest", "actor": worker["id"], "target": mine["id"]}))
finally:
    p.close()
PY
```

A controller can disconnect while the game runs. Reconnect to observe again.
A completed game writes the requested replay. Use `--limit:N` for a short
match measured in ticks, or accepted game actions for Cards and Casters.

## Join a teammate

Create a multiplayer room in the game and leave a seat empty. Before the host
starts, run the player with the same game version and server. Replace the code
and choose a free one-based seat.

```sh
./agentplayer --game:lvd --join:ABC123 --seat:2 --name:Scout
```

The host sees Scout in the lobby and starts as usual. To host instead, use
`--host --players:3 --seat:1` and share the printed room code. The host starts
automatically once the requested seats are occupied and ready. A host can fill
slots with repeated `--bot:SEAT=FILE` arguments. To use your own relay, give
each participant the same `--server:ws://127.0.0.1:9911/ws`. The default is
the regular Polyworld multiplayer service. Use a separate local port and token
per process on the same computer.

| Game | Flag | Example practice opponent |
| --- | --- | --- |
| Light vs Dark | `--game:lvd` | `--bot:2=games/light_vs_dark/players/base.bas` |
| Gods of the Arena | `--game:gota` | `--bot:6=games/gods_of_the_arena/players/base.bas` |
| Cards and Casters | `--game:cac` | `--bot:2=games/cac/players/mage.bas` |

Gods of the Arena uses slots 1–5 for red and 6–10 for blue. Cards and Casters
uses the slot's preconstructed deck. Each process plays one match. Keep it
running across connection loss. After an exit, start a new instance in the
next lobby. No room token is written to disk.

## Choose a controller

- **Terra or another MCP client.** Use `uv` as the stdio command with arguments
  `run --with "mcp>=1.13,<2" /absolute/path/to/tools/player.py --mcp`.
  Pass the token through the client's private environment. The tools are
  `describe`, `observe` and `act`. Supply the returned `binding`, `at`, `nextId`
  and an `order` to `act`. The client can run independently of AIDE.
- **Any process.** Run `uv run tools/player.py` and write one JSON request per
  line to stdin. It writes one reply per line to stdout. Use `--port:9820` on
  the game process and `--port 9820` on the Python client to change ports.
- **AIDE 2.** Follow [the SDK setup](cogents.md#build-and-run), compile the
  player with `-d:cogent`, sign in with `softmax login` and pass `--aide`.
  This uses the SDK connection in place of the local socket. Ask the connected
  agent to pull `player_view` and send `player_order`. These use the wire fields
  below. Registering the tools does not start a model turn by itself.
- **Inside Light vs Dark.** Build `nim r -d:cogent -d:agentServer games/light_vs_dark/lvd.nim`.
  In a local lobby choose **AIDE player** while connected or **External player**
  with the token set. Either flag can be used alone. Pick a separate seat for
  each controller. Existing AIDE chat, policy submission, replacement and
  steering still work on BASIC seats. The agent socket opens at match start
  and closes on exit. `POLYWORLD_AGENT_PORT` changes its port.

## Wire format

Connect to `ws://127.0.0.1:9811/player` with an HTTP
`Authorization: Bearer <POLYWORLD_AGENT_TOKEN>` header and no browser Origin.
Use a fresh random token of at least 24 characters. Keep the listener private.
Only one controller should use a port. A new authenticated connection replaces
the previous connection. Send a single text frame per request, up to 8 KiB.
Read the reply before sending the next request. Observe at most 20 times a
second.

```json
{"op":"describe"}
{"op":"observe"}
{"op":"act","binding":"<from observe>","at":120,"id":1,"order":{"kind":"move","actor":1000000001,"x":45,"y":33}}
```

`describe` returns the game identifier, mode, commands and maximum observation
age. `observe` returns `view`, `binding`, `at` and `nextId`. Use the IDs in the
view. Lobby slot numbers can differ from packed player indices. `at` counts
game ticks for continuous games and actions for Cards and Casters.

- In **Light vs Dark** use an owned `actor` and a visible `target` or tile
  `x` and `y`. Set `append` to queue orders. A `type` is the zero-based index
  in the corresponding list under `actions.actorType`. Building also needs
  coordinates. Flesh Bind takes a target, point spells take coordinates and
  self spells need neither. Use `enabled` for toggles. `say` takes `text` and
  an optional player index `to`. `ping` takes coordinates.
- In **Gods of the Arena** when `pick` equals `hero`, send `draft` with a
  `class` from `classes`. Use tile coordinates for movement, object IDs for
  `target`, an ability `slot` for leveling and casting, and an `item` ID for
  purchases. Use an inventory `slot` for `sell`, `use`, `usePoint` or `swap`
  (with `other` for the destination). Set `append` for queued movement or attacks.
- In **Cards and Casters** act when `canAct` is true. Use `play` with a hand
  `index`, `attack` with an `actor`, `resolve` for a pending trigger, `discard`
  with hand `indices` or `endTurn`. Copy selected target objects from the view
  into the `choices` array. When the first choice has a `next` list, select
  the second target from that list. The native game validates the full action.

### Recovery

A reply with `queued` consumes the ID, even if the value is false. A true
value confirms submission only. Observe again to see the effect. If a reply
is lost, reconnect and retry **the exact same request**. The last receipt
stays available for that binding. Never change the order under a used ID.

During room recovery the native client retains the simulation and its pending
submissions. It resumes through the ordinary relay history and acknowledgments.
A paused game, lost room connection, changed roster or lost seat invalidates
the binding. Wait through `waiting`, `unavailable` and `rate_limited`. On
`stale_binding`, `stale_observation` or `out_of_sequence`, observe and decide
again. Never replay an old order against a new binding. A controller outage
does not pause play or clear orders already given.

## Adding a game

Keep authority in the game. Its `agentplay.nim` builds a room setup, attaches
the normal network match, maps the original lobby slot to its stable player,
and supplies a restricted view and an order decoder. Bind the seat to the
room with `bindRoom`. Use the game's normal validation, tick application and
replay writer. Register the identity and adapter in `tools/agentplayer.nim`.
The WebSocket, MCP and AIDE transports do not need to know the game rules.
