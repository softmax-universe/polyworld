# Automatic match recordings

Light vs Dark, Gods of the Arena and Cards and Casters send gameplay
recordings to Softmax Traces by default. This includes local games, private
rooms, normal browser play, downloaded browser games, desktop builds,
headless runs without `--record` and `tools/agentplayer.nim`. Players need
no account, API key or separate uploader. Use a build that includes this
feature. Existing downloaded copies need their usual update.

## What gets shared

A recording contains every player's moves. It can reveal both teams'
strategies, including the map, seed, teams, deck contents, orders, message
timing and recipients. The client replaces names and chat text on a copy
before encoding. Bot code, controller observations, prompts, credentials and
account identifiers stay out of that copy. Local replay files retain their
original contents. The uploader never scans the replay library.

Anyone with Traces read access can download published recordings. The
`polyworld-native` application allowlist limits who can publish. Treat the
tapes as untrusted input. A modified client could include private or false
data. A matching replay establishes consistency with the game simulation.
It cannot establish who played the game.

In multiplayer, the original host controls recording for the whole match.
A guest's own preference only affects games they host or run locally.
Reconnects and seat changes keep this responsibility with the original
host. Closing or losing the host can leave only a partial recording.

## Player controls

- Turn off **Settings → Networking → Auto-upload replays** before starting
  a match to keep it local. The three games share this choice for the same
  native user profile or browser origin. Changing it also pauses pending
  sends. Re-enabling it allows earlier queued recordings to resume. A request
  already sent may finish. A previous upload cannot be recalled this way.
- For native games and batch jobs, set `POLYWORLD_RECORDINGS=off` before
  launch to disable capture and delivery in that process. This takes
  precedence over the saved setting.
- **Save replay** and `--record` control the player's own files independently.
  Watching a replay makes no new recording. Replay viewers, screenshots and
  dedicated graphics benchmarks skip delivery. Hosted `-d:coworld` runs
  use their own authenticated evidence path.

## Find a match

Filter Traces by `appId=polyworld-native`. The browser console or native
standard error reports `rec_<sha256>`. A **queued** ID means the game saved
the evidence locally. A matching receiver receipt means Traces committed it.
The hash covers the exact saved envelope, including a random per-match ID.
A lost receipt can be retried without duplicating events or artifacts. Two
different matches using the same seed get different IDs.

The Traces [completed recording API](https://github.com/softmax-universe/trace-factory/blob/main/docs/recordings.md)
returns the episode, events and artifacts. An authorized operator can also
look up a recording through Nexus.

```sh
nexus tools call company-traces api.episodes.get \
  --input '{"appId":"polyworld-native","traceId":"rec_REPLACE_WITH_HASH"}' --format compact
```

| Evidence | How to read it |
| --- | --- |
| `episode_start` | Game and version, tape version, seed, mode, platform, runtime and human participation. The internal game ID for Cards and Casters is `awm`. |
| `environment.metadata` | `anonymous=true` and `provenance=unverified-client`. The service identity authenticates the publisher. A player cannot claim a Softmax identity. |
| `seat.initial` | Initial controller per match-local seat. Unknown remote bots are labeled `bot`. AIDE and external players are distinct. |
| `action.recorded` | Up to 129 samples with source ordinal, world tick, seat and game-specific action kind. Only start and end have measured wall times. |
| `controller.summary` | Direct controller observations, orders, retries, queued and rejected orders. |
| `recording.summary` and `episode_end` | Counts, state hash, ticks, duration and completion or termination. |
| `verification.json` | Independent replay result. Use `facts` for replayed values and `reported` for client claims. |
| `canonical_tape` | Complete scrubbed command stream. Tapes over 4 MiB use a manifest and ordered chunks. Verify chunk hashes and the logical SHA-256 before playback. |

Use world ticks for ordering. Fetch the tape and run the matching build's
`--replay` in an isolated process. Keep unverified matches separate from
ranked results. A resumed Light vs Dark host can replace a browser checkpoint
under its saved random ID. If a partial upload has already committed, use
`clientMatchId` to correlate it with the completed recording. That field
is a client claim, unsuitable for authorization or cross-user identity.

## Check replay quality

The receiver queues a check after it commits the original tape. The
[background verifier](../tools/recordings/verification.ts) runs the same
[adapters](../tools/recordings/replay.nim) as the offline exporter. It
appends `verification.json` to the same trace as a new revision. Dataset
receives the revision through the existing recording notice.

A `passed` result means the game consumed the tape, reproduced every tick
hash, and agreed with the reported final hash, tick count, seed and action
counts by seat. Filter for `facts.finished` before comparing winners. A
partial match can pass for the interval it captured. Replay cannot prove
who played, whether a match was a test, or whether it was competitive.
The provenance remains `unverified-client`.

| Other result | Meaning |
| --- | --- |
| `mismatch` | The replay ran but disagreed with the summary. |
| `failed` | The game rejected the tape or could not reproduce the recorded state. |
| `unsupported` | The receiver has a different game or replay version. |
| `limited` | The envelope exceeds the 8 MiB automatic replay budget. |
| `inconclusive` | The sandbox could not return a result. |

A missing result means verification is unknown. Check the queue and Worker
logs for a pending or exhausted job. Recordings from before rollout have
no automatic result. The full tape remains available for offline replay.

## Delivery and failure limits

Games take a detached snapshot when play finishes or exits normally after
at least one tick. The shared [session code](../src/polyworld/recordingsessions.nim)
uses the native replay encoder. No network response is required to start
or advance a match.

- **Native.** A background writer scrubs and encodes the snapshot in a
  bounded queue. Windy stores up to 64 files or 256 MiB per destination.
  Desktop clients drain on startup and after writes. Single-match command
  runners launch the same executable to drain the built-in queue after the
  game exits. One OS lease coordinates concurrent senders. The helper exits
  after a quiet second or 90 seconds overall. Environments that reap child
  processes can defer delivery to a later launch. At shutdown the game
  allows up to one second for writes and up to 200 ms for in-process delivery.
- **Browser.** Windy stores up to 32 files or 96 MiB in IndexedDB. A
  completed tape replaces the draft before delivery. Web Locks protect
  active drafts from other tabs. The game requests a checkpoint after
  30 seconds, then at most once a minute during ordinary play, and when
  hidden. Above 32,768 commands or 262,144 ticks it skips periodic copies
  during play. Hiding the tab can still trigger a save. A draft that costs
  over 16 ms pauses further drafts for that match. Storage failures leave
  later attempts enabled. A draft never triggers extra evictions to recover
  browser quota. A new tab gives a returning room host two minutes to
  reclaim its draft.
  Without Web Locks, only final recordings are queued. Without writable
  storage, one pending recording can retry in memory while the tab stays
  open. Browser shutdown never waits for the network.
- **Both.** Only a matching receipt removes a delivered file. Temporary
  errors back off with jitter. Rejected files are skipped for the rest of
  the run. Both stores evict oldest files first. A full queue, disabled
  storage, crashes, clearing site data or closing a tab before a write
  completes can lose evidence. These limits protect play when the network
  or service is unavailable.

## Operate the receiver

The public endpoint is `https://polyworld-recordings.softmax.com/next/recordings`.
Cloudflare serves [the Worker](../tools/recordings/server.ts) separately
from the game relay. The receiver accepts octet-stream POSTs containing
`<lowercase SHA-256> <byte length>`. A successful POST returns a 60-second,
single-use bearer ticket for that envelope. The PUT checks size, digest,
manifest and tape headers. The Worker publishes one event block and the
tape to Traces. It returns the envelope digest only after validating the
committed revision and artifact receipts and queueing verification.

The edge limits each client to 60 requests per minute. A Durable Object
limits the service to 120 grants and 256 MiB per minute and 16 GiB per UTC
day. An isolate handles up to six transfers, including one over 96 KiB.
Smaller envelopes enter the private queue directly. Larger envelopes
stream through R2 staging. The verifier deletes the temporary object
after it publishes the result. A one-day lifecycle rule on `uploads/`
cleans up interrupted transfers. The maximum tape size is 64 MiB, plus
64 KiB for its envelope header.

The queue runs one match at a time with up to three retries. Each match
gets a fresh WebAssembly instance with at most 64 MiB of linear memory.
The Worker CPU limit bounds each attempt. No game code receives storage,
network access or credentials.

Before publishing, the verifier saves its report under the queue message ID
in private staging. A delivery retry reuses the same bytes. If a sandbox
exits without returning, the next attempt saves an `inconclusive` fallback
before trying the simulation again. A completed report takes precedence.
After a second interruption the next delivery can still publish the fallback.
Checkpoint files share the one-day cleanup rule for `uploads/`.

Follow one trace ID from `recording.request` to `recording.verification.started`.
A `recording.verification.simulating` entry with no matching
`recording.verification` result for that attempt can indicate a sandbox exit.
Handled errors include the failed phase and any Traces request ID.
Group requests by game, version, platform and completion. Compare queue
wait time, backlog and attempts with the
[Traces recording health counters](https://github.com/softmax-universe/trace-factory/blob/main/docs/recordings.md#check-the-backlog).
Check Dataset for the same trace and revision. A client that never
connects is invisible to server metrics.

Worker logs also include `recording.error` and
`staging.cleanup_failed`. Look for the trace ID, phase, status, limit,
bytes, time and Traces request ID. A 429 indicates backpressure. A 422
indicates incompatible evidence. For a 503, check service identity,
staging and Traces availability before retrying. Keep request bodies,
headers and tickets out of logs.

Deploy the receiver when changing its code or supported game versions.
The [build script](../tools/recordings/build.sh) compiles the current
simulation and the previous LvD v163 simulation from its pinned Git commit.
Use a checkout containing that commit, the dependencies in `nimby.lock`
and Emscripten 6.0.9 on PATH. When rotating the previous version, update
the pinned commit and [dispatch](../tools/recordings/verification.ts)
together. Verify a real tape from each build. A lockfile change requires
checking the archived build’s dependencies before release.

Player builds need no extra step. The
[Wrangler configuration](../tools/recordings/wrangler.jsonc) binds the
private staging bucket, admission object and `softmax-polyworld-replays` queue. The
[delivery manifest](../tools/recordings/secrets.manifest.json) supplies the
private JWK through Nexus. Identity grants `polyworld-traces-producer`
only `traces:ingest` for Traces, restricted there to `polyworld-native`.
Check the configured Cloudflare account and binding before deploying.
Verify a synthetic match by downloading and replaying the published bytes.
If delivery breaks, roll the Worker back and leave the queue intact.

```sh
cd tools/recordings
bun install --frozen-lockfile --ignore-scripts
bun run check
nexus secrets check secrets.manifest.json
wrangler deploy --config wrangler.jsonc
```

For isolated development, use a local Traces service implementing
`PUT /v1/recordings/blocks`, artifact upload and `POST /v1/recordings`.
Configure `TRACES_DEV_PORT` and `TRACES_DEV_TOKEN` in an untracked
`.dev.vars` and run `bun run start` from `tools/recordings`. Keep private
service keys out of that file. The native override
`POLYWORLD_RECORDINGS_URL=http://127.0.0.1:8091/next/recordings` directs
a game to that Worker. Overrides have separate queues. Only loopback
development can use plain HTTP.

## Adding a game

Integrate `recordingsessions` at executable startup, match creation,
completion and exit. Supply the game's replay encoder, scrub any new private
fields, and register the game's ID in the receiver. Register its version,
format and replay function in the shared adapter table. Confirm the downloaded
copy replays with matching hashes and that replay playback makes no new
recording. Keep controller data, transport, permissions and storage in the
shared modules. Use the normal game build and release commands.
