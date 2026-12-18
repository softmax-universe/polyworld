# Desktop replay libraries

GotA, Light vs Dark, Cards and Casters, and Galcon use the same desktop replay
library components. Game setup defaults to **Save replay** enabled. The choice
belongs to the local player and is stored separately from multiplayer match settings.
The replay menu, import dialog, folder button, and save controls are excluded
from browser builds.

## Shared responsibilities

- `polyworld/replaylibraries.nim` owns user folders, bounded reads, version
  checks, newest-first listing, imports, and unique atomic file writes. Each
  game supplies a `ReplayLibrary` descriptor and its payload validator.
- `polyworld/replaymenus.nim` owns the replay list, selection, scrolling,
  disabled incompatible entries, and browser actions. Games handle launching
  and leaving their own playback sessions. Galcon supplies its space background,
  original fonts, flat widgets, and green highlights to the shared renderer.
- `polyworld/replaysettings.nim` owns the recording preference format and
  persistence. Game wrappers supply their existing configuration namespace.
- `polyworld/replaysaves.nim` owns save deduplication, completion attempts,
  outstanding save requests, and retrying retained recordings.

Games retain their own recording and playback logic, including deterministic
state checks and ordered chat actions. GotA and LvD display elapsed time; CaC
displays action counts because its replay advances by accepted game actions.
Galcon supplies an opaque-payload descriptor because its existing recording
format uses only the outer Polyworld version header. Its decoder still
validates the complete payload before a replay becomes playable.

## Save behavior

For matches launched through the desktop menus, automatic saving writes the
recording at completion and when leaving a partial match. Repeated saves of
the same recorded prefix reuse its file. Further actions or chat create a new
snapshot, and deleting a saved file allows it to be recreated.

Manual saving remains available when automatic saving is disabled. A failed
manual request is retried on exit. Failed exit saves remain in memory for the
menu's **Retry saving replay** button; a failed retry does not discard them.
Completion failures are not retried every frame. Pending recordings are not
durable across process termination. Watching a replay never records another
replay.

## Compatibility

Recordings live under the user's application data folder in
`Polyworld/<game name>/Replays`. Each game defines its versioned recording
format. Galcon accepts only its matching format and has no historical simulation
modes; older recordings require the corresponding archived game build.
Imports copy the source file. Old game
or replay versions remain visible but disabled, and selecting a playable
entry revalidates it before playback.

Shared behavior tests live in `tests/test_replaysettings.nim`,
`tests/test_replaysaves.nim`, `tests/test_replaylibraries.nim`, and
`tests/test_replay_browser.nim`.
Each game's tests retain coverage of its actual
recording, save/load, replay hashes, and native menu rendering.

## Offline match recordings

Polyworld owns the evidence of what happened in a game. A game adapter
validates its native replay, reconstructs the match with the matching game
version, and checks every recorded tick before exporting a recording. A
valid replay can end early when someone leaves. Keep its recorded extent
separate from the question of whether the game reached an outcome.

Export is an explicit local operation on a saved replay. It runs outside
simulation, controller, networking, and reconnect loops. Ordinary saves,
playback, and browser storage keep their existing formats and behavior. A
host pinned to another game version must verify its tapes with that version.

The recording binds an exact replay artifact to a match and producer, with
byte length and SHA-256 for integrity. Use the same match and producer IDs
when retrying an export. Separate matches can have identical replay bytes.
Use the tape order to distinguish actions at the same tick and keep silent
seats in the roster. A tape alone cannot establish a controller's identity,
the contents of a model request, or whether anyone read a message.

Treat the recording as private. A native replay can contain names, bot
file names, and direct chat. The projection omits these fields. The exporter
does not send recordings or carry service credentials. A separate authorized
importer is responsible for consent, participant bindings, and delivery to
Traces. Traces owns ingestion and storage. Dataset releases select evidence
from Traces under their own access rules.

The standalone exporter never starts an upload worker. Running a native or
browser game separately can [send a scrubbed copy by default](recordings.md),
including from a headless game or the host of a private room. Use
**Settings → Networking → Auto-upload replays** or set
`POLYWORLD_RECORDINGS=off` before launching a native game. Local replay
saving stays independent.

### Export and check a recording

Build the command-line tool from the repository root. This example uses a
four-second Light vs Dark game with two BASIC players.

```sh
export POLYWORLD_RECORDINGS=off
nim c -d:headless -o:tmp/lvd games/light_vs_dark/lvd.nim
nim c -d:headless -o:tmp/recording tools/recording.nim
match=$(uuidgen)
started=$(date +%s)000
tmp/lvd --bot games/light_vs_dark/players/base.bas:2 --seconds 4 --record "tmp/$match.replay"
tmp/recording export "tmp/$match.replay" "tmp/$match" \
  --match "$match" --started-at-ms "$started" --seats basic,basic
tmp/recording verify "tmp/$match"
```

Use a new opaque ID for each match. Supply its original Unix start time in
milliseconds and one controller kind per seat in native order. The allowed
kinds are `human`, `basic`, `agent`, `aide`, and `cogent`. These declarations
do not attest identity or permission. Start time anchors a simulation
clock. For Cards and Casters, each tick counts an action, so event times
stay at that anchor and sequence numbers preserve order.

The exporter supports current Light vs Dark, Gods of the Arena, and Cards
and Casters replays up to 25 MiB. It rejects zero-tick, incompatible, or
divergent tapes. It writes a new directory containing the original
`.replay`, `events.ndjson`, and `manifest.json`. A repeated export reuses
identical files and refuses conflicting contents. Verification replays the
native bytes and checks the reconstructed projection and manifest. This
checks consistency. It cannot authenticate the person who supplied a file.

The optional [Traces CLI](https://github.com/softmax-universe/trace-factory)
can independently check file integrity offline with
`tracesctl verify-recording "tmp/$match"`. Use Polyworld’s `recording verify`
for deterministic game playback.

`manifest.json` version 1 binds the native artifact and the version 2
Traces events to the same `rec_<match>`. A report of complete hash coverage
means every saved tick checked out. An unfinished game still has a
`truncated` outcome. Each `native_actions` event holds up to 1,024 rows
ordered by the original zero-based action index starting at `startIndex`.
Each row contains a tick, zero-based seat, and native numeric action kind.
Seat `-1` denotes a system notice. The recorded game and tape versions
identify the matching action definitions. Only the native artifact contains
the full payloads.

To support another game, add a game-owned `recordingexports.nim` adapter
and register the existing replay header identifier in `tools/recording.nim`.
The adapter must reject leftover actions, missing ticks, and state hash
mismatches before returning a `VerifiedReplay`. Shared projection, bounds,
file integrity, and publication live in `polyworld/recordings.nim`.
