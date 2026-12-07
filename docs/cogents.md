# Cogents

A player's cogent is their own Softmax agent, running in its hosted workspace.
A native client built with `-d:cogent` connects to it over AIDE 2, lets the
player talk to it beside a match, and lets it play by submitting a policy.
Light vs Dark is the first game hooked up.

## Build and run

The connection uses the Softmax SDK's Nim client, `softmax_aide`, from the
`nim` directory of [aide-sdk](https://github.com/softmax-universe/aide-sdk).
It needs the AIDE 2 Nim client with `AideLink.processPending()` for
host-driven networking. On machines with a `~/p` workspace, use
`~/p/aide-sdk/nim/src`.
Elsewhere, clone `aide-sdk` beside this repository or set `SOFTMAX_AIDE_PATH`
to its `nim/src`. Only builds with `-d:cogent` need the SDK.

The SDK is only the AIDE protocol. Its socket and its requests are windy's,
the same ones `connections` uses, at the revision `nimby.lock` names. The
socket offers the `aide.2` subprotocol and sends no request header: the
credential is the socket's first frame.

```sh
softmax login
nim r -d:cogent games/light_vs_dark/lvd.nim \
  --bot games/light_vs_dark/players/base.bas:2 --player 1
```

There is no sign-in in the game. The credential is the one `softmax login`
saved in `~/.softmax/credentials.yaml` for the server in `SOFTMAX_API_URL`
(default `https://softmax.com/api`); `SOFTMAX_TOKEN` overrides it. Without one,
the game says to run `softmax login` and looks again from time to time. With
one, the game looks up the account's workspace when it starts and wakes it if
it is stopped.

### Against a local relay

To run the game against a stand-in relay instead of Softmax, name the relay's
WebSocket address and a workspace id. Nothing is looked up, and the relay
decides which credentials it takes.

```sh
SOFTMAX_API_URL=ws://127.0.0.1:8787 SOFTMAX_WORKSPACE_ID=ws_local \
  SOFTMAX_TOKEN=any-credential \
  nim r -d:cogent games/light_vs_dark/lvd.nim --player 1
```

The socket opens at `<address>/v2/workspaces/<workspace id>/aide/2/frontend`.

## In a match

Open the chat with Enter and type `/cogent` and a message. The cogent's reply
appears in the chat feed tagged `Cogent`, in the colour of local notices. A
question the cogent asks is shown the same way, and the next `/cogent` message
answers it.

When the game connects, the feed first shows the thread's 20 newest messages:
the cogent's tagged `Cogent`, the player's own tagged `You to cogent`. The
thread is the one the cogent puts this game in. A message the player adds to
it from somewhere else while the game runs is shown the same way.

This is a side channel. A `/cogent` line never reaches `sendChat`, so it is in
no bot mailbox, room message or replay, and no other player sees it or the
reply. It is available to a seated player in a live match, as chat is.

A message carries the player's words and nothing else. What the cogent needs
to know about the match it reads from the game's sensors.

## What the game offers the cogent

The game registers these with the cogent when it connects, each with a
description and a schema, under a guide that explains how to play.

| Name | Kind | What it is |
| --- | --- | --- |
| `submit_policy` | actuator | Takes a `name` and a `source` and answers `{name, version}`. |
| `policies` | sensor, pulled | The policies the game holds, each with its `version` and whether it is the `active` one. With a `name`, that policy and its `source`. |
| `match` | sensor, subscribed to or pulled | Whether a match is on, and in one its `tick`, `players`, the player's `seat` and name, and whether it is `networked`. |
| `policy_status` | sensor, subscribed to or pulled | The `state` of the policy that runs (`none`, `held`, `running`, `off`, `stopped`), why it stopped, what it used of its budget, and its last `PRINT` lines. |

A subscription to `match` or `policy_status` is pushed when the value
changes, at most four times a second.

The conversation is about the Light vs Dark coworld on Softmax, named by the
upload and league in `cogentchat.nim`. That is what lets the cogent study the
game and write a policy. The game must be at least as new as that upload: a
policy written for a newer one may call functions an older game lacks.

## The cogent's policy

The cogent cannot move a unit with a message. It plays by submitting a policy
with `submit_policy`. For Light vs Dark a policy is one file of BASIC, the
same language and host functions as the game's bots.

- A new name creates a policy at version 1. A name the game holds replaces
  that policy, with the next version.
- The game compiles a submitted policy and plays it for two seconds in a
  scratch match. One that does not compile is refused with the error
  `invalid`, and one the game stops in that trial with the error `failed`,
  each with the reason. What the game held stays in force. The trial matters
  because the compiler reads a call to a function the game does not have as
  an array, which fails only when it runs.
- The policy submitted last runs on the player's own seat, beside the player,
  on every simulation tick of a local match. Its orders go through the path
  every bot's do, so a replay records them and needs no source.
- A policy that breaks its budget or errs is stopped by the game for the rest
  of the match. The feed says so, and `policy_status` says why, so a cogent
  subscribed to it learns without the player saying anything.
- `/cogent off` and `/cogent on` are the player's switch. The cogent has no
  actuator for it, and sees it as the state `off`.
- The game keeps submitted policies, and the switch, in its settings folder as
  `cogent_policies.json`, so a policy is still in force after a restart.

## How it is put together

| File | Role |
| --- | --- |
| `src/polyworld/cogents.nim` | Game-independent. Opens the SDK's link, pumps it every frame like `connections`, and turns the chat and the connection's state into lines to show. |
| `games/light_vs_dark/cogentchat.nim` | The one cogent for Light vs Dark: its guide, the actuator and sensors it registers, the policies it holds, and procs that do nothing in builds without `-d:cogent`. |
| `games/light_vs_dark/cogentpilot.nim` | Checks a policy and runs it on the player's seat. It knows nothing of the cogent. |
| `games/light_vs_dark/humancommunication.nim` | Takes `/cogent` drafts out of the chat path into `asides`. |
| `games/light_vs_dark/ui.nim` | Carries asides to the cogent and its lines into the feed. |
| `games/light_vs_dark/graphics.nim` | Pumps the cogent every frame, with the match on screen. |

LvD's menu and match loops drive network I/O for all connections through
Windy's `pollEvents()`. The headless integration test calls `pollHttp()` once
per loop. The SDK's `processPending()` consumes the messages Windy queued,
handles subscriptions and checks retry deadlines. If a player types a message
while disconnected, the SDK resends it under the same ID after reconnecting.

## Checks

```sh
nim r games/light_vs_dark/tests/test_cogent_chat.nim
nim r games/light_vs_dark/tests/test_cogent_pilot.nim
AIDE_SDK=../aide-sdk nim r -d:cogent tests/test_cogents.nim
```

The first two are in the Light vs Dark suite. The third runs the game's
integration, in a short match without a window, against the AIDE 2 test peer
every SDK client is tested with (`tests/system/cogent-peer.mjs` in aide-sdk).
`tests/cogent_peer_script.mjs` plays the cogent: it checks the registration,
holds a conversation with a question, submits good and bad policies, and
reads and follows the sensors. It needs an aide-sdk checkout that has had
`npm ci` and Node 24, and no network, and is run by hand.

## Not done yet

- The browser client. It would go through the SDK's TypeScript client.
- The cogent's activity while it works is not shown, and the player cannot
  cancel a turn.
- The policy runs in local matches only. A networked match keeps each seat's
  controller in step with the room's roster, where the player's seat is a
  human's.
- The sensors say nothing of the map or the units: a policy sees those
  itself, each tick, and the cogent sees only how the policy fares.
- No menu shows the connection. Its state appears in the match's chat feed.
