# Cogents

A player's cogent is their own Softmax agent, running in its hosted workspace.
A native client built with `-d:cogent` connects to it over
[AIDE](https://softmax.com/docs/aide) and lets the player talk to it in a panel
beside the game. Light vs Dark is the first game hooked up. There the cogent
can also play for the player with a policy, fetch and show replays
([cogent-replays.md](cogent-replays.md)), and fetch league policies for the
player to fight ([cogent-opponents.md](cogent-opponents.md)).

## Build and run

The connection uses the Softmax SDK's Nim client, `softmax_aide`, from the
`nim` directory of [aide-sdk](https://github.com/softmax-universe/aide-sdk).
On machines with a `~/p` workspace, use `~/p/aide-sdk/nim/src`. Elsewhere,
clone `aide-sdk` beside this repository or set `SOFTMAX_AIDE_PATH` to its
`nim/src`. Only builds with `-d:cogent` need the SDK.

The SDK is only the AIDE protocol. Its socket and its requests are windy's,
the same ones `connections` uses. The socket offers the `aide.1.0.0`
subprotocol and sends no request header: the game says who it is in the
socket's first frame. Subprotocols use the Windy support added in
[treeform/windy#221](https://github.com/treeform/windy/pull/221).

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
The connection then finds the workspace and wakes it if it is stopped.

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
  - **Plan** is what the cogent is working on: what it is doing now, then
    each goal it pursues with its tasks, what a task waits for and how it
    went. These are the contract's `goals` and `tasks`, the same records
    the Softmax website shows, read with `state.list` and kept current from
    `state.changed`. The workspace fills them from the cogent's own plan.
    The read is unfiltered, because the workspace files a goal under the
    id of its game and a scope names an upload, so a read filtered by the
    client's scope selects nothing. `Cogent.plan` then keeps the game whose
    plan this conversation worked on. Until the conversation has touched a
    plan, the tab is empty.
  - **View** is a view the cogent shows: a document made of this client's
    own components (headings, text, lists, checklists, figures, tables,
    progress bars, code, buttons). The client registers the guide to them,
    [`cogentcomponents.md`](../games/light_vs_dark/cogentcomponents.md), as
    a `component_catalog` surface event. When the cogent calls
    `display_view`, the workspace has a small model write the view from
    that guide and sends it as a `surface.act` of kind `display_view`.
    `checkView` in `cogentviews.nim` refuses one that breaks the guide, with
    the reason, and the workspace has it written once more. A new view comes
    to the front. A button in a view sends its message to the cogent as the
    player's. The conversation's view is read back when it opens.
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
  back. While the cogent works, the panel shows the tool it is using.
- The conversation is the same one after the game restarts. The game keeps
  the id it opened the session with in `softmax.json` and opens with it
  again, then reads back the newest page of the session's history, the
  player's own lines included. `/new`, signing out and signing in start
  a fresh one.
- The "Chats" button in the panel's header lists the player's conversations
  about this game, newest first, each with when it began and the player's
  first message, under a "New chat" button. The list is the workspace's
  (`state.list` of `sessions` in the game's scope), so it also has the
  conversations started on another computer. The surface sessions and the
  ones the cogent delegated work in are left out, and at most 20 are
  listed. Pressing one goes back to it: the game keeps that session's id
  as `session` in `softmax.json` and uses it as it is, with no
  `session.open`, then reads its history back. AIDE gives a session's live
  notifications to the connection that last sent in it.
- Commands: `/policy on` and `/policy off`, `/stop`, `/approve` and `/deny`
  for an approval the cogent waits for, `/new` for a fresh conversation,
  `/opponents` and `/download` for league policies, and `/help`.
- Each message carries a context: the screen, and in a match or replay the
  tick, the players, the player's seat and how the policy is doing.

In a live match, `/cogent` and a message in the match chat (Enter) sends the
same message and opens the panel, and `/cogent on` and `/cogent off` switch
the policy. A `/cogent` line never reaches `sendChat`, so it is in no bot
mailbox, room message or replay, and no other player sees it or the reply.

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
- Everything the policy says in a match is kept (`cogentpilot.nim`): every
  `PRINT` line and every record `ANNOTATE` accepts, with the tick. `ANNOTATE`
  has a destination here, with the hosted game's limits (1000 records or
  2 MiB a match), where other desktop hosts answer "disabled". The log holds
  at most 4 MiB a match.
- A replay holds orders only, and its format is upstream's, so the log is not
  in the replay file. It is saved beside each replay of the match that goes
  to the library, as `<replay name>.policy.jsonl`: one JSON object a line,
  each with `time` (the tick). A line with `print` is a `PRINT` line; a line
  with `kind`, `function` and `args` is an `ANNOTATE` record in the hosted
  game's schema; a line with `policy`, `version` and `seat` marks where a
  version started steering. The cogent reads it with the `replay.log` action
  ([cogent-replays.md](cogent-replays.md)). A replay written with `--record`
  gets no log.
- `/policy off` and `/policy on` in the panel, or `/cogent off` and
  `/cogent on` in the match chat, are the player's switch.
- The game keeps submitted policies, and the switch, in its settings folder as
  `cogent_policies.json`, so a policy is still in force after a restart.

The conversation is about the Light vs Dark coworld on Softmax, named by the
upload and league in `cogentchat.nim`. That is what lets the cogent study the
game and submit a policy. The game must be at least as new as that upload: a
policy written for a newer one may call functions an older game lacks.

## How it is put together

| File | Role |
| --- | --- |
| `src/polyworld/cogents.nim` | Game-independent. Opens the link, keeps the chat session and a second session of source `surface` (the one a hosted workspace sends actions to), sends messages and shows replies, takes policies and `surface.act` objects, and tracks approvals. Pumped every frame, like `connections`. |
| `src/polyworld/softmaxaccounts.nim` | Game-independent. Browser sign-in, the stored credential and conversation id, who is signed in, and making a cogent for an account without one. |
| `src/polyworld/gameviews.nim` | `viewInset` and `window.viewSize`: the part of the window the game draws in. |
| `games/light_vs_dark/cogentchat.nim` | The one account, cogent and conversation for Light vs Dark, and procs that do nothing in builds without `-d:cogent`. |
| `games/light_vs_dark/cogentguide.md` | The client guide: what the cogent is told about this client. Compiled into the game. |
| `games/light_vs_dark/cogentpanels.nim` | The side panel and the Softmax screen. It draws what `cogentchat` holds. |
| `games/light_vs_dark/cogentcontexts.nim` | The context sent with each message. |
| `games/light_vs_dark/cogentpilot.nim` | Checks a policy and runs it on the player's seat. It knows nothing of the cogent. |
| `games/light_vs_dark/cogentmarkdown.nim` | Reads a reply's Markdown into text with styled ranges. It draws nothing. |
| `games/light_vs_dark/cogentviews.nim` | What a view may hold (`checkView`) and the plan as a view (`planView`). It draws nothing. |
| `games/light_vs_dark/cogentcomponents.md` | The guide to the components, as the cogent's view writer reads it. |
| `games/light_vs_dark/cogentreplays.nim` | The replay actions and events. See [cogent-replays.md](cogent-replays.md). |
| `games/light_vs_dark/cogentopponents.nim` | League policies to play against. See [cogent-opponents.md](cogent-opponents.md). |
| `games/light_vs_dark/humancommunication.nim` | Takes `/cogent` drafts out of the chat path into `asides`. |
| `games/light_vs_dark/ui.nim` | Carries asides to the conversation and keeps the policy steering. |

New game-drawing code must read `window.viewSize` where it would read
`window.size`, or it will draw under the panel. `beginUi` still gets the full
window, so the panel draws in the same pass.

Nothing here uses threads or `async`. `pumpCogent` runs every frame, in menus
and in matches, and moves the sign-in, the connection and replay downloads
along.

The connection reconnects by itself. A message typed while it is down, or
whose answer was lost, is sent again under the same request id, which AIDE
answers with the first result, so nothing arrives twice.

## Checks

```sh
nim r games/light_vs_dark/tests/test_cogent_chat.nim
nim r games/light_vs_dark/tests/test_cogent_pilot.nim
nim r games/light_vs_dark/tests/test_cogent_replays.nim
nim r games/light_vs_dark/tests/test_cogent_opponents.nim
nim r games/light_vs_dark/tests/test_cogent_views.nim
nim r games/light_vs_dark/tests/test_cogent_markdown.nim
nim r -d:cogent tests/test_cogent_surface.nim
nim r -d:cogent tests/test_softmaxaccounts.nim
nim r -d:cogent games/light_vs_dark/tests/test_cogent_panel_render.nim out.png screen.png
AIDE_SDK=../aide-sdk nim r -d:cogent tests/test_cogents.nim
```

The ones without `-d:cogent` are in the Light vs Dark suite and need no SDK. The `-d:cogent`
ones need the SDK, so they are run by hand.
`test_cogent_surface` and `test_softmaxaccounts` use no network. The render
test draws the menu, the panel and the Softmax screen in a hidden window. The
last runs the connection against the scripted relay the SDK's own tests use,
which validates every frame against the published AIDE contract; it needs an
aide-sdk checkout that has had `npm ci`, Node 24 and the network.

[cogent-replays.md](cogent-replays.md) has an end-to-end check of the real
game against a scripted workspace.

## Not done yet

- The browser client. A browser cannot send the credential on a WebSocket; it
  would go through the SDK's TypeScript client instead.
- Only the newest 50 records of an earlier conversation are read back, and
  how they look in the panel was not checked on screen.
- No streaming of partial replies, and no images or real tables in chat.
  Text in the Plan and View tabs cannot be selected. Opening a link from
  the chat was not checked on screen: the render test checks that the link
  is there, not the click.
  Browser requests from the cogent are refused as unsupported.
- The Plan and View tabs were checked against the scripted workspace and in
  screenshots of the panel test, not yet with a hosted cogent. Only the first
  100 goals and 100 tasks are read. A view has no charts or images, and a
  button can only send a message.
- The policy runs in local matches only. A networked match keeps each seat's
  controller in step with the room's roster, where the player's seat is a
  human's.
- The cogent learns that its policy stopped only from the context of the
  player's next message.
- Typed text in the panel is checked by hand only. The render test covers
  clicks, focus, selecting the conversation, Escape and window sizing; it
  cannot type.
- Windows needs a `libcurl.dll` beside the game for the sign-in and replay
  downloads, which use `curly`.
