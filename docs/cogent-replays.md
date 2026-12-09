# Replays for the cogent

In a Light vs Dark client built with `-d:cogent`, the player's cogent can fetch
league replays from Softmax, list the replay library, have a replay from it
uploaded to its own storage, open a replay on the player's screen and drive
its playback and camera. This is how a cogent shows
the player the moment it is talking about. [cogents.md](cogents.md) covers the
connection, the chat panel and the cogent's policy.

The cogent is told all of this in its client guide,
[`games/light_vs_dark/cogentguide.md`](../games/light_vs_dark/cogentguide.md),
which the game sends with its registration. That file is the exact wording
the cogent reads, with every field of every actuator, sensor and event. This
page is the same contract for people, and how it is built. When you change
one, change the guide, its registration in `cogentchat.nim`, this page and
`test_cogent_replays.nim` together.

## How it works

The game registers each thing below with the cogent over AIDE 2
([cogents.md](cogents.md)), with a description and a schema:

- An **actuator** changes something: the cogent uses it with `act`, and the
  client answers at once with its result, or with an error and the reason.
  The error's kind is `invalid` for arguments the client cannot use,
  `not_found` for a name it does not have, `forbidden` when the player's
  screen does not allow it, and `failed` or `busy` otherwise.
- A **sensor** only reads: the cogent reads it with `pull`.
- **Events** arrive on one sensor, `client_events`, which the cogent
  subscribes to. The client adds an event when something that takes time is
  done, and pushes what has gathered at most four times a second.

The cogent's agents have tools for `act` and `pull`, so they can use every
actuator and read every sensor with nothing set up in the workspace first.
Only a policy on the cogent's machine can subscribe (`aide subscribe`), so
events reach a cogent only if it runs one that follows `client_events`. A
hosted cogent's agent said so in the first live run. So every event's news
can also be read with a pull: `playback`, `replay_library`, `opponents` and
`league_entrants`.

A result means the client took the action, not that it finished. Opening a
replay, a download and a seek all end later, with an event. An actuator's
arguments may carry a `tag` (at most 80 characters); the events it causes
carry the same `tag`. Every event carries `playback`, what the sensor
`playback` gives.

## Actuators

| Name | Arguments | Result | Events that follow |
| --- | --- | --- | --- |
| `replay_download` | `episodes` (list of `ereq_…` ids, at most 50), or `round` (a `round_…` id) with `limit` (default 20, at most 50); `force` | `queued`, `already_downloaded`, `listing_round` | `replay_round_listed`, `replay_downloaded` for each episode, `replay_downloads_finished` |
| `replay_upload` | `names` (list of library names, at most 10), or `name` | `queued`: for each, `name`, `sha256`, `bytes`, `kind`, `cogent`, `fetch` | `replay_uploaded` for each replay, `replay_uploads_finished` |
| `replay_open` | `name` or `episode`; `tick`, `paused` | `opening` | `replay_opened`, then `replay_seek_finished` when `tick` was given; or `replay_open_failed` |
| `replay_control` | one or more of `playing`, `speed` (1, 2, 4, 16), `loop`, `tick` or `seconds`, `step_ticks` or `step_seconds` | | `replay_control_applied`; `replay_seek_finished` after a seek; `replay_ended` |
| `replay_camera` | one or more of `x` with `y` (tiles), `unit`, `zoom` (8 to 400), `automatic`, `view` (0, or a player from 1) | | `replay_camera_moved` |
| `replay_close` | none | | `replay_closed` |

## Sensors

| Name | How it is read | Arguments | Value |
| --- | --- | --- | --- |
| `replay_library` | pulled | none | `replays` (at most 200, newest first), `total` |
| `replay_log` | pulled | `name`; `after` (lines to skip), `limit` (at most 500) | `lines` (JSON objects, oldest first), `total`, `after` when there is more |
| `playback` | pulled, or subscribed to (pushed at most once a second) | none | what is on screen, below |
| `client_events` | subscribed to | | the events below, and the opponent ones |

A replay entry, in `replay_library` and `replay_downloaded`, has `name`,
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
| `replay_round_listed` | Softmax answered with a round's episodes | `round`, `ok`, `episodes` or `error` |
| `replay_downloaded` | One episode's download ended | `episode`, `ok`, `replay` or `error` |
| `replay_downloads_finished` | Nothing is left to fetch | `downloaded`, `failed` |
| `replay_uploaded` | One replay reached the cogent's storage, or failed | `name`, `ok`, `artifact` or `error` |
| `replay_uploads_finished` | Nothing is left to send | `uploaded`, `failed` |
| `replay_opened` | A replay is on screen | |
| `replay_open_failed` | The client could not open the replay | `name`, `error` |
| `replay_control_applied` | The frame after a `replay_control` | |
| `replay_seek_finished` | A seek arrived | |
| `replay_ended` | Playback reached the last tick | |
| `replay_camera_moved` | The frame after a `replay_camera` | `error` when `unit` is not alive |
| `replay_closed` | The replay left the screen | `name` |

`replay_opened`, `replay_closed`, `replay_seek_finished` and `replay_ended`
are also sent, without a `tag`, when the player does these things with the
game's own controls. Pausing, changing speed and moving the camera by hand
send nothing: `playback` reads them.

## Rules the client keeps

- **A live match is never interrupted.** `replay_open` works from the home
  menu or from another replay, which it replaces. In a live match, a lobby or
  another menu screen it is refused with the reason.
- **Only the replay on screen is driven.** `replay_control`, `replay_camera`
  and `replay_close` are refused when no replay is showing.
- **Only playable replays open.** A replay recorded by another version of the
  game downloads and is listed, with `playable: false` and the version it
  needs in `problem`. See "Limits".
- **A replay loops.** At its end it starts again, as it does for the player.
  `"loop": false` makes it stop at the end.
- **Events are for a cogent that follows them.** An event that happens while
  the cogent is not subscribed to `client_events` is dropped, not kept for
  later. Between pushes the client holds at most 256 events and counts the
  ones it let go in `dropped`.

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
the client has nothing that searches for them.

## Uploads

`replay_upload` gives the cogent a replay from the player's library, such as
a match the player just played. AIDE has no way to send a file, so the client
puts the replay in the cogent's artifact storage on Softmax and tells the
cogent its id.

- The id is the SHA-256 of the file. The client reads and hashes the file
  when the action arrives, so the result already carries the id and the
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
  client learns at sign-in. Until then the action is refused as `busy`.
- Only the account that owns the cogent may add to its storage.
- Two uploads run at once. An action names at most 10 replays, each at most
  32 MiB. The file is sent as it is on disk, not compressed.
- An action is taken whole or refused whole: one unknown name refuses it.

## Where the code is

| File | Role |
| --- | --- |
| `games/light_vs_dark/cogentreplays.nim` | Answers each action, runs downloads and uploads, and holds the requests and the playback state between the connection and the frame loops. It imports neither loop. |
| `games/light_vs_dark/cogentguide.md` | The client guide, with the replay section the cogent reads. |
| `games/light_vs_dark/cogentchat.nim` | Registers each actuator and sensor (`registerReplays`), hands their arguments to `actOnReplays`, and adds queued events to `client_events`. |
| `src/polyworld/cogents.nim` | Game-independent: the SDK's link, where a game registers. |
| `games/light_vs_dark/frontend.nim` | The menu loop: opens a requested replay (`takeReplayRequest`) with the replay browser's own launch code. |
| `games/light_vs_dark/graphics.nim` | The match loop: `serveCogentReplay` applies commands to the transport and the camera, then reports playback. |

The frame loops report what they show with `reportPlayback` every frame.
`cogentreplays` turns the changes into events, so an event is sent whether the
cogent or the player caused it.

`cogentreplays` knows nothing of AIDE, so it also builds without
`-d:cogent`. It answers an action with `{"ok": true, ...}`, or with
`{"ok": false, "error": "...", "refused": "<kind>"}`; `cogentchat` turns the
second into an AIDE error of that kind.

## Checks

```sh
nim r games/light_vs_dark/tests/test_cogent_replays.nim           # in the LvD suite
nim r -d:cogent games/light_vs_dark/tests/test_cogent_replays.nim # adds the download checks
AIDE_SDK=../aide-sdk nim r -d:cogent tests/test_cogents.nim       # the registration, over AIDE 2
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
  ../aide-sdk games/light_vs_dark/players/base.bas  # prints ["port", N] first

mkdir -p /tmp/lvd-home
HOME=/tmp/lvd-home SOFTMAX_TOKEN=test SOFTMAX_API_URL=http://127.0.0.1:N/api \
  ./build/lvd --mute                    # a -d:cogent build
```

Start the game within a minute of the script, which waits that long for it.
The script serves Softmax's routes itself and plays the cogent with the SDK's
AIDE 2 test peer. The account it serves has no cogent, so the game first
makes one, and its thread has an earlier conversation, which the game shows.
The script then downloads two replays, opens one, seeks, moves the camera,
rewinds, opens the second, runs it to the end and closes it, uploads every
replay in the library and reads each back from the cogent's storage, shows a
view, changes the to-do list, and lists the league and downloads two
policies. It prints every result and event and ends with `["script","done"]`.
A second run needs a fresh home folder, because a replay already in the
library is not downloaded again.

## Limits

- **The actuators are not checked against a hosted cogent over AIDE 2.**
  A hosted cogent pulled `replay_library` and `playback` from a game with
  no window (2026-12-07). The actuators and the events are checked against
  the SDK's test peer and the scripted workspace above. A hosted cogent
  used these actions over AIDE 1, through policies of its own that ran
  `aide act` and kept events in a file. AIDE 2 needs no policy to act, and
  that cogent's old ones were still in place after its first connection.
- **A league replay plays only in the game version that recorded it**
  (`ReplayGameVersion` and `ReplayFormatVersion` in `replays.nim`). If the
  league's game server is an older or newer build than the client, its
  replays download but do not play. On 2026-12-07 a library of 30 replays
  from game versions 78 to 107 held none that version 128 could play.
- **Downloads and uploads worked against softmax.com with the AIDE 1
  client** (2026-12-03 and 12-04: 4 league replays downloaded, 2 of them
  opened, 24 replays uploaded). The code that asks Softmax did not change
  in the move to AIDE 2, but it has not been run against softmax.com since.
- **The cogent has no reader for an uploaded replay.** The workspace has no
  tool that parses a Light vs Dark replay, and none that fetches an artifact:
  the cogent has to call the address itself and work on the bytes with its
  own code.
- **An event may not reach the cogent.** It is lost when the cogent is not
  subscribed to `client_events`. So a result carries everything the cogent
  needs, and an event only confirms.
- **No search.** The client lists a round's episodes but cannot look up a
  league's rounds or a player's matches.
- **The cogent cannot see the match.** It gets ticks, the camera and names,
  not units or scores. It knows what happened in a replay from its own tools.
