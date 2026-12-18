# Native match recordings

Native Light vs Dark, Gods of the Arena, Cards and Casters and
`tools/agentplayer.nim` queue a match for Softmax Traces by default. This
includes local play without a Softmax login, headless matches without
`--record` and private rooms. The original room host sends one recording
for the room. Joining, watching, reconnecting or taking over a seat does
not make a second client responsible for it.

The uploaded game can reveal both teams' strategies. Anyone with Traces
read, export or admin access can read these episodes and download the
tapes. The `polyworld-native` app allowlist restricts writes only.
The client replaces player names and message text on a detached copy.
The copy retains the map, seed, teams, decks, orders, message timing
and routing, and state hashes. It excludes bot programs, controller
observations, prompts, credentials and account identifiers. Local replay files
keep their original contents. The upload worker never walks the replay library.

## Player controls

- `POLYWORLD_RECORDINGS=off` disables new captures and sending queued
  matches for this process. Existing pending files remain on disk. For a
  private network match, set this on the host before launching the game.
- `POLYWORLD_RECORDINGS_URL` selects the receiver. The default is
  `https://polyworld.gg/next/recordings`. HTTP is allowed only on
  `127.0.0.1` for development. Queues are separate per URL, so changing the
  destination cannot drain an old queue into a test service.
- Local replay preferences and `--record` control your own saves independently.
  Watching a replay creates no new episode. The browser, screenshot and
  graphics benchmark paths do not start the uploader. Hosted `-d:coworld`
  servers keep their own authenticated results and evidence path.

## What arrives in Traces

Look up the `pw-…` ID printed on successful delivery, or filter episodes by
app `polyworld-native` and game. Each match has its own random nonce. The
SHA-256 of the saved envelope determines its trace ID. Retrying the same
bytes reuses event IDs and artifact keys, even after a lost reply. Two
matches with identical seeds and commands remain distinct.

The initial event records game and tape versions, mode, seat count, seed,
and whether the match included people. Each seat has a match-local actor.
The host labels remote bot seats generically because the room protocol does
not advertise the controller behind them. Locally attached direct players
report observation, order, retry, queue and rejection counts. AIDE or an
external player never asserts a Softmax Cogent identity.

The timeline samples at most 129 actions, including their original ordinal,
world tick, seat and game-specific numeric action kind. Use world ticks for
ordering. Only the match start and end have wall-clock measurements. The
summary records total actions, per-seat counts and the final state hash.
The canonical tape contains the full command stream. Use the matching
game version with `--replay` to verify it. Tapes over 25 MiB use the
Traces chunk manifest and 16 MiB pieces.

Client evidence is marked `unverified-client`. The receiver checks the
manifest and replay headers. It cannot attest to player identity, scores,
redaction by modified clients or replay validity. Keep this source separate
from official results and verify untrusted tapes in an isolated process.

## Failure and performance boundaries

The match hands off one snapshot at completion, or the recorded prefix
on a normal early exit after at least one tick. A background writer scrubs
and encodes the tape and saves it with Windy. A separate worker retries
delivery at startup and after writes with exponential backoff and jitter.
Neither network I/O nor trace serialization runs in the tick loop.

There is room for two waiting snapshots. The pending store holds up to 64
files or 256 MiB per receiver, evicting the oldest first. A full handoff
queue, disk failure, crash before persistence or eviction can lose evidence.
A game exits after at most one second of waiting for persistence and an
additional 200 ms of network grace. Slow requests can finish on a later
launch. The worker skips corrupted, oversized or rejected recordings for the
rest of the session and retains them in the bounded store. Only a matching
receipt removes a delivered file.

## Run with local Traces

Use the current `tracesctl` from trace-factory with support for compressed
ingest. Start the service, the receiver and a game in separate shells from
the Polyworld checkout.

```sh
tracesctl dev --bind 127.0.0.1:8788 --token local
```

```sh
cd tools/recordings
bun install --frozen-lockfile --ignore-scripts
bun run check
TRACES_DEV_PORT=8788 bun run start
```

```sh
export POLYWORLD_RECORDINGS_URL=http://127.0.0.1:8091/next/recordings
nim r -d:headless games/light_vs_dark/lvd.nim --bot games/light_vs_dark/players/base.bas:2 --ticks 128
curl -H 'Authorization: Bearer local' 'http://127.0.0.1:8788/v1/episodes?appId=polyworld-native'
```

The dev receiver binds to loopback and uses the local service only. To
exercise recovery, stop the receiver, finish another match, and start the
receiver and a new game. Both episodes should appear.

## Operate the receiver

1. Register a dedicated Identity service client for
   `https://traces.softmax.com` with `traces:ingest`. Restrict that client
   to `polyworld-native` in Traces' `TRACES_CLIENT_APP_ALLOWLIST_JSON`.
   Confirm who can read these recordings before enabling the public route.
2. Supply `TRACES_SERVICE_CLIENT_ID`, `TRACES_SERVICE_KEY_ID` and
   `TRACES_SERVICE_PRIVATE_JWK` to the receiver environment through the
   server's secret manager. Leave `TRACES_DEV_PORT` unset. Keep these
   credentials off the relay and out of client builds.
3. Run `docker compose -f tools/gameserver/compose.yaml --profile recordings up --build -d recordings`.
   The service listens on host loopback port 8091. The existing room relay
   runs independently.
4. Define the rate limit zone and include
   [the recording location](../tools/recordings/nginx.conf) in the TLS
   proxy for `polyworld.gg`. Apply the limit to the actual client address.
   Route both requests to the same receiver instance. Avoid logging
   authorization headers or request bodies.
5. Confirm a synthetic match appears with a downloadable tape and terminal
   event before distributing native builds. Removing the route pauses
   delivery. Games keep the same bounded queue.

The client first posts the digest and size. The receiver grants a one-use
ticket for those bytes for 60 seconds. A PUT consumes the ticket. Requests
are anonymous and a ticket proves only possession of the grant. The
receiver admits at most 120 tickets and 256 MiB per minute and handles
four transfers concurrently. It acknowledges only after Traces accepts
the events, tape and terminal event. A proxy error, service outage or
receiver restart leaves the client able to retry using a fresh ticket.
