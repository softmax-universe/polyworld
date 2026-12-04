# Replays for the cogent

In a Light vs Dark client built with `-d:cogent`, the player's cogent can fetch
league replays from Softmax, list the replay library, have a replay from it
uploaded to its own storage, open a replay on the player's screen and drive
its playback and camera. This is how a cogent shows
the player the moment it is talking about. [cogents.md](cogents.md) covers the
connection, the chat panel and the cogent's policy.

The cogent is told all of this in its client guide,
[`games/light_vs_dark/cogentguide.md`](../games/light_vs_dark/cogentguide.md),
which the game sends once per connection. That file is the exact wording the
cogent reads, with every field of every action and event. This page is the
same contract for people, and how it is built. When you change an action or an
event, change the guide, this page and `test_cogent_replays.nim` together.

## How it works

It uses the two AIDE 1.0.0 requests that carry objects the two sides define
themselves:

- **`surface.act`**, cogent to client. `params.data` is one of the action
  objects below. The client answers at once with
  `{"data": {"ok": true, ...}}`, or `{"data": {"ok": false, "error": "..."}}`
  with the reason. An object whose `kind` it does not know is refused as
  `unsupported`.
- **`surface.event`**, client to cogent. `params.data` is one of the event
  objects below. The client sends one when something that takes time is done.

Both travel through a second session, not the conversation. A hosted
workspace gives no agent a tool for either one:

- The client opens a session of source `surface` in the coworld's scope as
  soon as the chat session is open (`cogents.nim`), and keeps it for the run.
- A `surface.act` is sent by a policy on the cogent's machine with
  `aide act`, to the connections that follow a surface session.
- A `surface.event` is given to the coworld's `on: surface.event` policy. The
  workspace refuses it when there is no such policy (`unsupported`) or no
  surface session (`not_found`). The client does not show these refusals.

So the cogent must set up its own policies before any of this works. Its
client guide tells it so, under "Actions and events: how they travel".

An answer means the client took the action, not that it finished. Opening a
replay, a download and a seek all end later, with an event. An action may
carry a `tag` (at most 80 characters); the events it causes carry the same
`tag`. Every event carries `playback`, the state `replay.status` returns.

## Actions

| `kind` | Fields | Answer | Events that follow |
| --- | --- | --- | --- |
| `replay.download` | `episodes` (list of `ereq_…` ids, at most 50), or `round` (a `round_…` id) with `limit` (default 20, at most 50); `force` | `queued`, `already_downloaded`, `listing_round` | `replay.round_listed`, `replay.downloaded` for each episode, `replay.downloads_finished` |
| `replay.upload` | `names` (list of library names, at most 10), or `name` | `queued`: for each, `name`, `sha256`, `bytes`, `kind`, `cogent`, `fetch` | `replay.uploaded` for each replay, `replay.uploads_finished` |
| `replay.list` | none | `replays` (at most 200, newest first), `total` | none |
| `replay.log` | `name`; `after` (lines to skip), `limit` (at most 500) | `lines` (JSON objects, oldest first), `total`, `after` when there is more | none |
| `replay.open` | `name` or `episode`; `tick`, `paused` | `opening` | `replay.opened`, then `replay.seek_finished` when `tick` was given; or `replay.open_failed` |
| `replay.control` | one or more of `playing`, `speed` (1, 2, 4, 16), `loop`, `tick` or `seconds`, `step_ticks` or `step_seconds` | | `replay.control_applied`; `replay.seek_finished` after a seek; `replay.ended` |
| `replay.camera` | one or more of `x` with `y` (tiles), `unit`, `zoom` (8 to 400), `automatic`, `view` (0, or a player from 1) | | `replay.camera_moved` |
| `replay.close` | none | | `replay.closed` |
| `replay.status` | none | `playback` | none |

A replay entry, in `replay.list` and `replay.downloaded`, has `name`,
`playable`, `ticks`, `bytes`, `modified`, `episode` for a downloaded one,
`policy_log` when the cogent's policy's log of the match is saved beside it
(see [cogents.md](cogents.md)), and `problem` when it cannot be played.

`playback` has `screen`: `replay`, `match` (a live match), `menu` (the home
menu) or `other`. With a replay on screen it also has `name`, `tick`,
`end_tick`, `tick_rate`, `playing`, `seeking`, `ended`, `speed`, `loop`,
`players`, `map_size`, and `camera` with `x`, `y`, `zoom`, `automatic` and
`view`.

## Events

| `kind` | When | Extra fields |
| --- | --- | --- |
| `replay.round_listed` | Softmax answered with a round's episodes | `round`, `ok`, `episodes` or `error` |
| `replay.downloaded` | One episode's download ended | `episode`, `ok`, `replay` or `error` |
| `replay.downloads_finished` | Nothing is left to fetch | `downloaded`, `failed` |
| `replay.uploaded` | One replay reached the cogent's storage, or failed | `name`, `ok`, `artifact` or `error` |
| `replay.uploads_finished` | Nothing is left to send | `uploaded`, `failed` |
| `replay.opened` | A replay is on screen | |
| `replay.open_failed` | The client could not open the replay | `name`, `error` |
| `replay.control_applied` | The frame after a `replay.control` | |
| `replay.seek_finished` | A seek arrived | |
| `replay.ended` | Playback reached the last tick | |
| `replay.camera_moved` | The frame after a `replay.camera` | `error` when `unit` is not alive |
| `replay.closed` | The replay left the screen | `name` |

`replay.opened`, `replay.closed`, `replay.seek_finished` and `replay.ended`
are also sent, without a `tag`, when the player does these things with the
game's own controls. Pausing, changing speed and moving the camera by hand
send nothing: `replay.status` reads them.

## Rules the client keeps

- **A live match is never interrupted.** `replay.open` works from the home
  menu or from another replay, which it replaces. In a live match, a lobby or
  another menu screen it is refused with the reason.
- **Only the replay on screen is driven.** `replay.control`, `replay.camera`
  and `replay.close` are refused when no replay is showing.
- **Only playable replays open.** A replay recorded by another version of the
  game downloads and is listed, with `playable: false` and the version it
  needs in `problem`. See "Limits".
- **A replay loops.** At its end it starts again, as it does for the player.
  `"loop": false` makes it stop at the end.
- **Events are for the connection that is up.** An event that happens while
  the cogent is not connected is dropped, not kept for later.

## Downloads

A downloaded replay is `Softmax-<episode id>.replay` in the player's replay
library (`Polyworld/Light vs Dark/Replays` in the user's application data
folder), beside the player's own recordings. The replay menu shows it like
any other.

The client asks the Softmax API with the player's credential:

- `GET /v2/episode-requests/{id}/artifacts/replay` returns the stored file.
- `GET /v2/rounds/{id}/episode-requests?limit=100` lists a round's episodes;
  the client takes the first `limit` that have a `replay_url`.

At most two downloads run at once. What Softmax stores may be gzip or zlib
under a plain `.replay` name, so the client decides by the first bytes, not
the name. The cogent finds episode and round ids with its own Softmax tools:
the client has no action that searches for them.

## Uploads

`replay.upload` gives the cogent a replay from the player's library, such as
a match the player just played. AIDE has no way to send a file, so the client
puts the replay in the cogent's artifact storage on Softmax and tells the
cogent its id.

- The id is the SHA-256 of the file. The client reads and hashes the file
  when the action arrives, so the answer already carries the id and the
  address to fetch it from (`fetch`). The cogent can therefore find the
  replay even if no event reaches it.
- A replay of up to 262,144 bytes goes in one request:
  `POST /v2/cogents/<cogent>/artifacts` with `sha256`, `kind` (`replay`),
  `size_bytes` and `content_base64`. A larger one is declared without the
  content, sent with `PUT` to the storage link Softmax answers with (and the
  headers it names), then confirmed with
  `POST /v2/cogents/<cogent>/artifacts/<sha256>/finish`.
- The cogent reads it with `GET /v2/cogents/<cogent>/artifacts/<sha256>` and
  its own Softmax credential. The answer has `content_base64` or `url`.
- The cogent's id is the `player_id` of the account's workspace, which the
  client learns at sign-in. Until then the action is refused.
- Only the account that owns the cogent may add to its storage.
- Two uploads run at once. An action names at most 10 replays, each at most
  32 MiB. The file is sent as it is on disk, not compressed.
- An action is taken whole or refused whole: one unknown name refuses it.

## Where the code is

| File | Role |
| --- | --- |
| `games/light_vs_dark/cogentreplays.nim` | Answers each action, runs downloads and uploads, and holds the requests and the playback state between the connection and the frame loops. It imports neither loop. |
| `games/light_vs_dark/cogentguide.md` | The client guide, with the replay section the cogent reads. |
| `games/light_vs_dark/cogentchat.nim` | Hands `surface.act` objects to `actOnReplays` and sends queued events with `Cogent.report`. |
| `src/polyworld/cogents.nim` | Game-independent: `act` takes a `surface.act`, `report` sends a `surface.event`. |
| `games/light_vs_dark/frontend.nim` | The menu loop: opens a requested replay (`takeReplayRequest`) with the replay browser's own launch code. |
| `games/light_vs_dark/graphics.nim` | The match loop: `serveCogentReplay` applies commands to the transport and the camera, then reports playback. |

The frame loops report what they show with `reportPlayback` every frame.
`cogentreplays` turns the changes into events, so an event is sent whether the
cogent or the player caused it.

## Checks

```sh
nim r games/light_vs_dark/tests/test_cogent_replays.nim           # in the LvD suite
nim r -d:cogent games/light_vs_dark/tests/test_cogent_replays.nim # adds the download checks
nim r -d:cogent tests/test_cogent_surface.nim                     # surface.act in the connection
```

These use no window and no network. To drive the real game end to end
without a Softmax account, run the scripted workspace and point the game at
it, with a home folder of its own so it touches no real credential or library:

```sh
# A replay this build can play:
nim c -d:headless -d:release -o:/tmp/lvd_headless games/light_vs_dark/lvd.nim
/tmp/lvd_headless --bot games/light_vs_dark/players/base.bas:2 --seconds 90 \
  --record /tmp/demo.replay

# In `aide-sdk`, `npm ci` once. Then:
node games/light_vs_dark/tools/fake_cogent_workspace.mjs /tmp/demo.replay \
  "$(cd ../aide-sdk && pwd)/node_modules/ws" \
  games/light_vs_dark/players/base.bas  # the ws path must be absolute
                                        # prints ["port", N] first

mkdir -p /tmp/lvd-home
HOME=/tmp/lvd-home SOFTMAX_TOKEN=test SOFTMAX_API_URL=http://127.0.0.1:N/api \
  ./build/lvd --mute                    # a -d:cogent build
```

The account the script serves has no cogent, so the game first makes one,
and its session has an earlier conversation, which the game reads back. The
script then downloads two replays, opens one, seeks, moves the camera,
rewinds, opens the second, runs it to the end and closes it, uploads every
replay in the library and reads each back from the cogent's storage, and
lists the league and downloads two policies. It prints every request, answer and event
and ends with `["script","done"]`. A second run needs a fresh home
folder, because a replay already in the library is not downloaded again.

## Limits

- **Not checked against a hosted cogent.** The client's side follows the
  AIDE 1.0.0 contract and is checked against the scripted workspace above,
  which keeps the hosted workspace's rule that actions and events need a
  surface session. How the workspace routes them was read from its source
  (aide-harness at `f2739b16`, the revision the platform pins). No cogent has
  yet built the policies and sent an action to this client.
- **Not checked against a real league replay.** A replay plays only in a game
  of the version that recorded it (`ReplayGameVersion` and
  `ReplayFormatVersion` in `replays.nim`). If the league's game server is an
  older or newer build than the client, its replays download but do not play.
- **Uploads have not been tried against softmax.com.** The artifact routes
  were read from the platform's code and checked against the scripted
  workspace, which keeps the same rules (inline up to 262,144 bytes, a
  checksum header on the storage link, a size and hash check on finish).
- **The cogent has no reader for an uploaded replay.** The workspace has no
  tool that parses a Light vs Dark replay, and none that fetches an artifact:
  the cogent has to call the address itself and work on the bytes with its
  own code.
- **An event may not reach the cogent.** It is lost when the cogent has no
  `on: surface.event` policy. So an answer carries everything the cogent
  needs, and an event only confirms.
- **No search.** The client lists a round's episodes but cannot look up a
  league's rounds or a player's matches.
- **The cogent cannot see the match.** It gets ticks, the camera and names,
  not units or scores. It knows what happened in a replay from its own tools.
