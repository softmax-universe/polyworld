# Cogents

A player's cogent is their own Softmax agent, running in its hosted workspace.
A native client built with `-d:cogent` connects to it over
[AIDE](https://softmax.com/docs/aide) and lets the player talk to it beside a
match. Light vs Dark is the first game hooked up.

## Build and run

The connection uses the Softmax SDK's Nim client, `softmax_aide`, from the
`nim` directory of [aide-sdk](https://github.com/softmax-universe/aide-sdk).
Clone that repository beside this one, or point `SOFTMAX_AIDE_PATH` at its
`nim/src`. It is not in `nimby.lock`; builds without `-d:cogent` do not need it.

The SDK is only the AIDE protocol. Its socket and its requests are windy's,
the same ones `connections` uses. The socket offers the `aide.1.0.0`
subprotocol and sends no request header: the game says who it is in the
socket's first frame. Subprotocols need a windy with
[treeform/windy#221](https://github.com/treeform/windy/pull/221). Until
`nimby.lock` names one, point `WINDY_PATH` at the `src` of a checkout of it.

```sh
softmax login
nim r -d:cogent games/light_vs_dark/lvd.nim \
  --bot games/light_vs_dark/players/base.bas:2 --player 1
```

There is no sign-in in the game. The credential is the one `softmax login`
saved in `~/.softmax/credentials.yaml` for the server in `SOFTMAX_API_URL`
(default `https://softmax.com/api`); `SOFTMAX_TOKEN` overrides it. Without one,
the game says to run `softmax login` and connects to nothing. With one, the game
looks up the account's workspace when it starts and wakes it if it is stopped.

## In a match

Open the chat with Enter and type `/cogent` and a message. The cogent's reply
appears in the chat feed tagged `Cogent`, in the colour of local notices. A
question the cogent asks is shown the same way, and the next `/cogent` message
answers it.

This is a side channel. A `/cogent` line never reaches `sendChat`, so it is in
no bot mailbox, room message or replay, and no other player sees it or the
reply. It is available to a seated player in a live match, as chat is.

## The cogent's policy

The cogent cannot move a unit with a message. It plays the way a cogent plays
any coworld: its builder writes a policy and submits it to the client
(`policy_create`, then `policy_update`). For Light vs Dark a policy is one
file of BASIC, the same language and host functions as the game's bots.

- The game compiles a submitted policy and plays it for two seconds in a
  scratch match. One that does not compile, or that the game stops in that
  trial, is rejected with the reason, and what the game held stays in force.
  The trial matters because the compiler reads a call to a function the game
  does not have as an array, which fails only when it runs.
- The newest policy runs on the player's own seat, beside the player, on every
  simulation tick of a local match. Its orders go through the path every bot's
  do, so a replay records them and needs no source.
- A policy that breaks its budget or errs is stopped by the game for the rest
  of the match. The feed says so, and the next message to the cogent carries
  the error, since each message's context has the policy's state, its budget
  use and its last `PRINT` lines.
- `/cogent off` and `/cogent on` are the player's switch.
- The game keeps submitted policies, and the switch, in its settings folder as
  `cogent_policies.json`, so a policy is still in force after a restart.

The conversation is about the Light vs Dark coworld on Softmax, named by the
upload and league in `cogentchat.nim`. That is what lets the cogent study the
game and submit a policy. The game must be at least as new as that upload: a
policy written for a newer one may call functions an older game lacks.

## How it is put together

| File | Role |
| --- | --- |
| `src/polyworld/cogents.nim` | Game-independent. Opens the link, keeps one session, sends messages and shows replies. Pumped every frame, like `connections`. |
| `games/light_vs_dark/cogentchat.nim` | The one cogent for Light vs Dark, its guide to the cogent, and procs that do nothing in builds without `-d:cogent`. |
| `games/light_vs_dark/cogentpilot.nim` | Checks a policy and runs it on the player's seat. It knows nothing of the cogent. |
| `games/light_vs_dark/humancommunication.nim` | Takes `/cogent` drafts out of the chat path into `asides`. |
| `games/light_vs_dark/ui.nim` | Carries asides to the cogent and its lines into the feed, with the match context. |

The connection reconnects by itself. A message typed while it is down, or
whose answer was lost, is sent again under the same request id, which AIDE
answers with the first result, so nothing arrives twice.

## Checks

```sh
nim r games/light_vs_dark/tests/test_cogent_chat.nim
nim r games/light_vs_dark/tests/test_cogent_pilot.nim
AIDE_SDK=../aide-sdk nim r -d:cogent tests/test_cogents.nim
```

The first two are in the Light vs Dark suite. The third runs the connection
against the scripted relay the SDK's own tests use, which validates every
frame against the published AIDE contract; it needs an aide-sdk checkout that
has had `npm ci`, Node 24 and the network, so it is run by hand.

## Not done yet

- The browser client. A browser cannot send the credential on a WebSocket; it
  would go through the SDK's TypeScript client instead.
- A new conversation starts each time the game does. The session is kept
  across reconnects, not across restarts.
- Streaming, tool activity and approvals are not shown. Views and browser
  requests from the cogent are refused as unsupported.
- The policy runs in local matches only. A networked match keeps each seat's
  controller in step with the room's roster, where the player's seat is a
  human's.
- The cogent learns that its policy stopped only from the context of the
  player's next message.
- No menu shows the connection. Its state appears in the match's chat feed.
