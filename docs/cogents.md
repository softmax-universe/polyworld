# Cogents

A player's cogent is their own Softmax agent, running in its hosted workspace.
A native client built with `-d:cogent` connects to it over AIDE 2 and lets
the player talk to it in a panel beside the game. Light vs Dark is the first
game hooked up. There the cogent can also play for the player with a policy,
keep a to-do list and show a view in the panel, fetch and show replays
([cogent-replays.md](cogent-replays.md)), and fetch league policies for the
player to fight ([cogent-opponents.md](cogent-opponents.md)).

AIDE 2 is the protocol between an app and a cogent. The app registers
**actuators** (what the cogent can do in it) and **sensors** (what the cogent
can read from it), and the two chat. The whole protocol is
[`PROTOCOL.md`](https://github.com/softmax-universe/aide-sdk/blob/main/PROTOCOL.md)
in aide-sdk.

While a policy runs, the cogent steers it by sending it text to read or by
replacing its code without restarting it.

## Build and run

The connection uses the Softmax SDK's Nim client, `softmax_aide`, from the
`nim` directory of [aide-sdk](https://github.com/softmax-universe/aide-sdk).
It needs the AIDE 2 Nim client with `AideLink.processPending()` for
host-driven networking, and the wire format where every frame has an `id`
(SDK 0.6.0, aide-sdk `main` at `e65f9ce` or later). A build against a client
without `processPending()` stops with an error that says so. A build against
`6a58acf` to `e65f9ce^` compiles and connects, but it cannot tell the
relay's and the cogent's notifications from requests, so the cogent's
messages do not show. Pull aide-sdk and build again. On machines with a
`~/p` workspace, use `~/p/aide-sdk/nim/src`. Elsewhere, clone `aide-sdk`
beside this repository or set `SOFTMAX_AIDE_PATH` to its `nim/src`. Only
builds with `-d:cogent` need the SDK.

The SDK is only the AIDE protocol. Its socket and its requests are windy's,
the same ones `connections` uses, at the revision `nimby.lock` names. The
socket offers the `aide.2` subprotocol and sends no request header: the
credential is the socket's first frame.

```sh
nim r -d:cogent games/light_vs_dark/lvd.nim
games/light_vs_dark/macos/build_app.sh   # an unsigned "Light vs Dark.app"
```

The app is a launcher for this checkout, not a package to hand out.

## Signing in

The home menu of a `-d:cogent` build has a **Connect with Softmax** button
(it reads **Softmax** once signed in). Its screen signs in through the
browser, opens or closes the chat, and signs out.

The game uses the first credential it finds:

1. `SOFTMAX_TOKEN`, for development.
2. The one its own sign-in stored: `softmax.json` in the game's config folder
   (`~/Library/Application Support/Polyworld LvD/` on macOS), mode 0600. It
   is kept apart from `settings.json` so it is never in the ordinary settings.
3. The one `softmax login` saved in `~/.softmax/credentials.yaml` for the
   server in `SOFTMAX_API_URL` (default `https://softmax.com/api`).

So a player who has run `softmax login` is signed in already. **Sign out**
forgets the game's own credential and stops using the command's until the
player signs in again; it does not touch the command's file. `SOFTMAX_SITE`
overrides the website that hosts the sign-in page.

With a credential, the game asks Softmax for the account's workspace when it
starts (`GET /v2/hermes`). An account that has none is given one: the game
makes the account's default player a cogent (`POST /v2/cogents`) and starts
its workspace (`PUT /v2/cogents/<player>/hermes`), and the status line
says "Making your cogent" meanwhile. An account with no player is told so.
The connection then finds the workspace and wakes it if it is stopped. The
game hands the SDK its credential as a proc the SDK asks before every
connection, so a sign-in or a sign-out is picked up by the next one.

### Against a local relay

To run the game against a stand-in relay instead of Softmax, name the relay's
WebSocket address and a workspace id. Nothing is looked up, the account asks
Softmax nothing, and the relay decides which credentials it takes.

```sh
SOFTMAX_API_URL=ws://127.0.0.1:8787 SOFTMAX_WORKSPACE_ID=ws_local \
  SOFTMAX_TOKEN=any-credential nim r -d:cogent games/light_vs_dark/lvd.nim
```

The socket opens at `<address>/v2/workspaces/<workspace id>/aide/2/frontend`.

## The chat panel

`F9`, or the tab on the right edge, opens a side panel with the conversation.
It is there on the menu, in a match and while a replay plays.

- It has three tabs, and the message field is under all of them:
  - **Chat** is the conversation. It is one read-only document (silky's
    `richTextBox`), so the player can drag to select across messages, or
    double and triple click, and copy with Command+C or Control+C. A copy
    says who spoke each message. A reply of the cogent's is read as simple
    Markdown by `cogentmarkdown.nim`: headings, bold, inline code, fenced
    code, lists, quotes, rules and links. Pressing a link or a bare web
    address opens it in the browser; only `http` and `https` addresses are
    links. There is no italic font, and a table is shown as typed. The
    player's own messages and the game's notices are shown as written.
  - **Plan** is the cogent's to-do list for this game: what it is doing
    now, what is left, and what is finished. The game holds the list
    (`cogenttodos.nim`) and keeps it in its settings folder as
    `cogent_todos.json`. The cogent changes it with the actuators
    `todo_create`, `todo_update`, `todo_done` and `todo_remove`, and reads
    it with the sensor `todos`. A to-do has a number, a text, a state
    (`todo`, `doing`, `done` or `failed`) and an optional note, and the list
    holds at most 100. AIDE 2 carries no goals or tasks of the cogent's
    own, so this list is separate from the plan the cogent keeps in its
    workspace: the cogent's guide tells it to keep this one true.
  - **View** is a view the cogent shows: a document made of this client's
    own components (headings, text, lists, checklists, figures, tables,
    progress bars, code, buttons). The game registers an actuator named
    `display_view`, the name the cogent's view tool looks for. Its
    description is the guide to the components,
    [`cogentcomponents.md`](../games/light_vs_dark/cogentcomponents.md), and
    its arguments are the view. When the cogent asks for a view, the
    workspace has a small model write one from that guide and sends it as
    an ordinary `act`. `checkView` in `cogentviews.nim` refuses one that
    breaks the guide as `invalid`, with the reason, and the workspace has
    it written once more. A new view comes to the front. A button in a view
    sends its message to the cogent as the player's. Neither side keeps a
    view: the tab is empty again after the game restarts.
  - To add a component: draw it in `layOut` and `drawPage`
    (`cogentpanels.nim`), check it in `checkNode` (`cogentviews.nim`),
    describe it in `cogentcomponents.md`, and add it to
    `test_cogent_views.nim`.
- The message field takes several lines. Enter sends; Shift+Enter,
  Control+Enter and Command+Enter start a new line. The field grows with the
  text up to eight lines, then scrolls.
- The panel takes its own column: the window grows by 420 points when the
  display has room, otherwise the game view narrows. The game never draws
  under it.
- It has one size on every screen. Each screen picks its own UI scale, so the
  panel draws at its own (display density times the UI scale setting) and
  converts its quads to the pass's units.
- Input for the panel never reaches the screen beside it. `updateCogentPanel`
  hides it at frame start and `drawCogentPanel` gives it back. Never resize
  the window inside a draw: on macOS a resize draws a frame at once.
- A message typed while the connection is down is kept and sent when it is
  back. While the cogent works, the panel shows what the cogent says it is
  doing.
- The conversation is the one thread the cogent keeps for this game and
  this coworld. When the game connects, the panel first shows the thread's
  50 newest messages, the player's own among them, so it is the same
  conversation after a restart and on another computer. A message the
  player adds to the thread from somewhere else while the game runs is
  shown too. There is one thread: the game cannot start a fresh one or list
  earlier ones.
- Commands: `/policy on` and `/policy off`, `/stop`, `/opponents` and
  `/download` for league policies, and `/help`.
- Each message carries a context: the screen, and in a match or replay the
  tick, the players, the player's seat and how the policy is doing. It says
  what the player had in front of them when they sent it. What the cogent
  needs to follow, it reads from the sensors below.

In a live match, `/cogent` and a message in the match chat (Enter) sends the
same message and opens the panel, and `/cogent on` and `/cogent off` switch
the policy. A `/cogent` line never reaches `sendChat`, so it is in no bot
mailbox, room message or replay, and no other player sees it or the reply.

## What the game offers the cogent

The game registers these with the cogent when it connects (`register*` in
`cogentchat.nim`), each with a description and a schema, under a guide that
explains how to use them
([`cogentguide.md`](../games/light_vs_dark/cogentguide.md)).

| Name | Kind | What it is |
| --- | --- | --- |
| `submit_policy` | actuator | Takes a `name` and a `source`, or `edits` to the source held under that name, and answers `{name, version}`. |
| `steer_policy` | actuator | Takes `text`, which the game puts in the inbox of the policy that runs, and answers `{name, version, unread}`. |
| `policies` | sensor, pulled | The policies the game holds, each with its `version` and whether it is the `active` one. With a `name`, that policy and its `source`. |
| `match` | sensor, subscribed to or pulled | Whether a match is on, and in one its `tick`, `players`, the player's `seat` and name, whether it is `networked`, and whether a policy runs in it (`policies_allowed`). |
| `policy_status` | sensor, subscribed to or pulled | The `state` of the policy that runs (`none`, `held`, `running`, `off`, `stopped`), why it stopped, what it used of its budget, and its last `PRINT` lines. |
| `policy_state` | sensor, pulled | The loaded policy's `globals` and `arrays` by name, on `tick`: what the policy knows of the match. With `names`, only those. |
| `policy_prints` | sensor, subscribed to | Each line the policy writes with `PRINT`, with its tick, as it is written. |
| `todo_create`, `todo_update`, `todo_done`, `todo_remove` | actuators | Change the to-do list under the Plan tab. |
| `todos` | sensor, subscribed to or pulled | The to-do list. |
| `display_view` | actuator | Shows a view under the View tab. Its arguments are the view. |
| `replay_download`, `replay_upload`, `replay_open`, `replay_control`, `replay_camera`, `replay_close` | actuators | See [cogent-replays.md](cogent-replays.md). |
| `replay_library`, `replay_log` | sensors, pulled | The replay library, and a policy's log of a match. |
| `playback` | sensor, subscribed to or pulled | What is on the player's screen. |
| `opponent_find`, `opponent_download` | actuators | See [cogent-opponents.md](cogent-opponents.md). |
| `opponents` | sensor, pulled | The league policies already downloaded. |
| `league_entrants` | sensor, pulled | How the last `opponent_find` ended: the league's entrants. |
| `client_events` | sensor, subscribed to | Each thing that ends after an actuator answered: a download, a replay opening, a seek arriving. |

A subscription to `match`, `policy_status` or `todos` is pushed when the
value changes, at most four times a second; `playback` at most once a
second. `policy_prints` pushes every line, together and in order, at most
four times a second. What only reads is a sensor: a pull changes nothing in
the game.

The cogent does not see the map. The policy does, and `policy_state` and
`policy_prints` make it the cogent's eyes. The policy plays on while the
cogent, which takes seconds a turn, reads what it keeps in its globals and
what it prints, and answers with text for it or a new version. Reading needs
nothing of a policy, and works on one that is switched off or stopped.

## The cogent's policy

The cogent cannot move a unit with a message. It plays the way a cogent plays
any coworld: its builder writes a policy and submits it to the client with
the actuator `submit_policy`. For Light vs Dark a policy is one file of
BASIC, the same language and host functions as the game's bots.

- A new name creates a policy at version 1. A name the game holds replaces
  that policy, with the next version.
- `edits` in place of `source` patches the held source: a list of
  `{old, new}`, each replacing the one place `old` occurs. The result is a
  submission like any other.
- The game compiles a submitted policy and plays it for two seconds in a
  scratch match. One that does not compile is refused with the error
  `invalid`, and one the game stops in that trial with the error `failed`,
  each with the reason. What the game held stays in force.
  The trial matters because the compiler reads a call to a function the game
  does not have as an array, which fails only when it runs.
- The newest policy runs on the player's own seat, beside the player, on every
  simulation tick of a local match. Its orders go through the path every bot's
  do, so a replay records them and needs no source.
- In a networked match it runs only where the room allows it: **Allow cogent
  policies** under Advanced settings in the lobby, off by default and part of
  the room's setup (`cogentPolicies` in `LvdConfig`). The policy runs on its
  player's machine alone and its orders go to the relay as that player's
  clicks do, so no other client holds its source.
- Every player is told while a policy steers a seat. The seat's client records
  an `ActionPolicy` marker on the match's tape when the policy takes the seat
  and when it leaves it (`announcePolicy` in `mappings.nim`). The match chat
  shows it, the spectator scoreboard marks the name with `[cogent]`, and a
  replay keeps it. A room that does not allow policies records no marker.
- A new version of the policy that is running takes over in the same match
  with the globals and arrays of the same names as the old one left them.
  A policy under another name and a new match start clean, and a policy
  the game stopped hands nothing on.
- `steer_policy` puts text in the policy's inbox, which the policy reads
  with `pullMailbox$()`, so the cogent changes what a policy does without
  changing its code. What the text says is the cogent's to decide, in the
  policy it wrote: the game checks its size and no more. It arrives as a
  direct message from the policy's own seat, so `mailboxId() = mailboxSelf()`
  tells it from other players' chat. It is delivered once, and is not
  recorded or relayed as chat is.
- A policy that breaks its budget or errs is stopped by the game for the rest
  of the match. The panel says so, and `policy_status` says why, so a
  cogent subscribed to it learns without the player saying anything.
- Everything the policy says in a match is kept (`cogentpilot.nim`): every
  `PRINT` line and every record `ANNOTATE` accepts, with the tick. `ANNOTATE`
  has a destination here, with the hosted game's limits (1000 records or
  2 MiB a match), where other desktop hosts answer "disabled". The log holds
  at most 4 MiB a match.
- A replay holds orders only, and its format is unchanged, so the log is not
  in the replay file. It is saved beside each replay of the match that goes
  to the library, as `<replay name>.policy.jsonl`: one JSON object a line,
  each with `time` (the tick). A line with `print` is a `PRINT` line; a line
  with `kind`, `function` and `args` is an `ANNOTATE` record in the hosted
  game's schema; a line with `policy`, `version` and `seat` marks where a
  version started steering. The cogent reads it with the `replay_log` sensor
  ([cogent-replays.md](cogent-replays.md)). A replay written with `--record`
  gets no log.
- `/policy off` and `/policy on` in the panel, or `/cogent off` and
  `/cogent on` in the match chat, are the player's switch. The cogent has no
  actuator for it, and sees it as the state `off`. Off, the policy does not
  run and keeps what it knows; on, it goes on from there. Off and on starts
  a policy the game stopped again.
- The game keeps submitted policies, and the switch, in its settings folder as
  `cogent_policies.json`, so a policy is still in force after a restart.

The conversation is about the Light vs Dark coworld on Softmax, named by the
upload and league in `cogentchat.nim`. That is what lets the cogent study the
game and submit a policy. The game must be at least as new as that upload: a
policy written for a newer one may call functions an older game lacks.

## How it is put together

| File | Role |
| --- | --- |
| `src/polyworld/cogents.nim` | Game-independent. Opens the SDK's link with the credential the game brings, processes it every frame, and turns the chat and the connection's state into lines to show. A game registers its sensors and actuators on `link`. |
| `src/polyworld/softmaxaccounts.nim` | Game-independent. Browser sign-in, the stored credential, who is signed in, and making a cogent for an account without one. |
| `src/polyworld/gameviews.nim` | `viewInset` and `window.viewSize`: the part of the window the game draws in. |
| `games/light_vs_dark/cogentchat.nim` | The one account, cogent and conversation for Light vs Dark, every actuator and sensor it registers, the policies it holds, and procs that do nothing in builds without `-d:cogent`. |
| `games/light_vs_dark/cogentguide.md` | The client guide: what the cogent is told about this client. Compiled into the game. |
| `games/light_vs_dark/cogentpanels.nim` | The side panel and the Softmax screen. It draws what `cogentchat` holds. |
| `games/light_vs_dark/cogentcontexts.nim` | The context sent with each message. |
| `src/polyworld/policyhosts.nim` | For any BASIC game: `readGlobals` reports a runtime's globals and arrays by name, as JSON. |
| `games/light_vs_dark/cogentpilot.nim` | Checks a policy, runs it on the player's seat, puts text in its inbox and hands its state to the next version. It knows nothing of the cogent. |
| `games/light_vs_dark/cogentmarkdown.nim` | Reads a reply's Markdown into text with styled ranges. It draws nothing. |
| `games/light_vs_dark/cogentviews.nim` | What a view may hold (`checkView`) and the to-do list as a view (`planView`). It draws nothing. |
| `games/light_vs_dark/cogenttodos.nim` | The to-do list: what each change takes and refuses, and the list as it is kept. It knows nothing of the connection. |
| `games/light_vs_dark/cogentcomponents.md` | The guide to the components, as the cogent's view writer reads it. |
| `games/light_vs_dark/cogentreplays.nim` | The replay actuators, sensors and events. See [cogent-replays.md](cogent-replays.md). |
| `games/light_vs_dark/cogentopponents.nim` | League policies to play against. See [cogent-opponents.md](cogent-opponents.md). |
| `games/light_vs_dark/humancommunication.nim` | Takes `/cogent` drafts out of the chat path into `asides`. |
| `games/light_vs_dark/ui.nim` | Carries asides to the conversation. |
| `games/light_vs_dark/graphics.nim` | Calls `pumpCogent` every frame with the match on screen, which keeps the policy steering. |

New game-drawing code must read `window.viewSize` where it would read
`window.size`, or it will draw under the panel. `beginUi` still gets the full
window, so the panel draws in the same pass.

Nothing here uses threads or `async`. `pumpCogent` runs every frame, in menus
and in matches, and moves the sign-in, the connection and replay downloads
along. The menu and match loops drive network I/O for all connections
through Windy's `pollEvents()`; a loop with no window, such as the
integration test's, calls `pollHttp()` instead. The SDK's
`processPending()` then consumes what Windy queued.

Everything on the wire is the SDK's: the credential frame, the registration,
the chat's history and retries, answering the cogent's requests, the
subscriptions and reconnecting. A message typed while the connection is
down is sent when it is back, under the same id, so nothing arrives twice.

## Checks

```sh
nim r games/light_vs_dark/tests/test_cogent_chat.nim
nim r games/light_vs_dark/tests/test_cogent_pilot.nim
nim r games/light_vs_dark/tests/test_cogent_replays.nim
nim r games/light_vs_dark/tests/test_cogent_opponents.nim
nim r games/light_vs_dark/tests/test_cogent_todos.nim
nim r games/light_vs_dark/tests/test_cogent_views.nim
nim r games/light_vs_dark/tests/test_cogent_markdown.nim
nim r -d:cogent tests/test_softmaxaccounts.nim
nim r -d:cogent games/light_vs_dark/tests/test_cogent_panel_render.nim out.png screen.png
AIDE_SDK=../aide-sdk nim r -d:cogent tests/test_cogents.nim
```

The ones without `-d:cogent` are in the Light vs Dark suite and need no SDK. The `-d:cogent`
ones need the SDK, so they are run by hand.
`test_softmaxaccounts` uses no network. The render test draws the menu, the
panel and the Softmax screen in a hidden window. The last runs the game's
integration, in a short match without a window, against the AIDE 2 test peer
every SDK client is tested with (`tests/system/cogent-peer.mjs` in aide-sdk).
`tests/cogent_peer_script.mjs` plays the cogent: it checks the registration,
holds a conversation with a question, submits good and bad policies, steers and patches one while it runs, reads its globals and its prints, reads
and follows the sensors, changes the to-do list, shows a view, and uses the
replay and opponent actuators. It needs an aide-sdk checkout that has had
`npm ci` and Node 24, and no network.

[cogent-replays.md](cogent-replays.md) has an end-to-end check of the real
game, in its window, against a scripted workspace.

These run windowless: the client's own build, with no window opened. None
takes `-d:headless`. A headless build is the server's, for matches run in
bulk with no one beside them. It has no cogent, and `-d:cogent` with
`-d:headless` does not compile.

## Not done yet

- The browser client. It would go through the SDK's TypeScript client.
- Only the thread's 50 newest messages are read when the game connects.
- The player cannot start a fresh conversation, list earlier ones or answer
  an approval: AIDE 2 has one thread for an app and no approvals.
- If the player types a message before the game has connected, and the
  thread's past holds a message of theirs with the same text, the past one
  is taken for the typed one's copy and is not shown.
- No streaming of partial replies, and no images or real tables in chat.
  Text in the Plan and View tabs cannot be selected. Opening a link from
  the chat was not checked on screen: the render test checks that the link
  is there, not the click.
- A view has no charts or images, a button can only send a message, and a
  view is gone after a restart.
- A hosted cogent used the to-do actuators, showed a view and read the
  pulled sensors from a game with no window (2026-12-07). How its view and
  its to-dos look in the panel was checked only against the scripted
  workspace and in screenshots of the panel test.
- A cogent's agents cannot subscribe to a sensor: only a policy on its
  machine can. So `match`, `policy_status`, `todos`, `playback` and
  `client_events` are pushed only to a cogent that runs such a policy, and
  its agents pull instead.
- A cogent that used the AIDE 1 client has a policy and notes of its own
  for the old actions. They are not replaced by themselves when the game
  registers: the one cogent that had them still did after its first
  connection.
- The marker for a steering policy is the seat's own word. A changed client
  could play from a policy and not say so; the game cannot tell a policy's
  orders from a player's.
- A networked client that reconnects mid-match loads the policy again with
  empty globals: its state is not saved across a reconnect.
- Typed text in the panel is checked by hand only. The render test covers
  clicks, focus, selecting the conversation, Escape and window sizing; it
  cannot type.
- Windows needs a `libcurl.dll` beside the game for the sign-in and replay
  downloads, which use `curly`.
