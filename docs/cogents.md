# Cogents

A player's cogent is their own Softmax agent, running in its hosted workspace.
A native client built with `-d:cogent` connects to it over AIDE 2 and lets
the player talk to it in a panel beside the game. Light vs Dark is the first
game hooked up. There the cogent can also write policies that play on the
bot seats of a match, see what a bot seat's policy observes, see which
screen the player is on and use the menus' controls to set up and start a
single-player match, keep a to-do list and show a view in the panel, fetch
and show replays
([cogent-replays.md](cogent-replays.md)), and fetch league policies for the
player to fight ([cogent-opponents.md](cogent-opponents.md)).

AIDE 2 is the protocol between an app and a cogent. The app registers
**actuators** (what the cogent can do in it) and **sensors** (what the cogent
can read from it), and the two chat. The whole protocol is
[`PROTOCOL.md`](https://github.com/softmax-universe/aide-sdk/blob/main/PROTOCOL.md)
in aide-sdk.

A policy the cogent sends is stored with the bot policies the player picks
from when setting up a match. The player puts it on a bot seat. While it
runs there, the cogent steers it by sending it text to read or by replacing
its code without restarting it.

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
    progress bars, code, buttons, GIFs). The game registers an actuator named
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
  - A view can play GIFs, at most 4. A `gif` node names its file by `url`,
    an https address the game fetches with no credential, or holds it as
    base64 in `data`. A view is one frame of at most 1 MiB, so `data` is
    for a file up to about 700 KB, and the cogent sends such a view with
    its own `act`, since the view writer cannot copy a file. `cogentgifs.nim`
    decodes every frame up front with Pixie, so a file is at most 4 MiB,
    1024 pixels a side and 32 million pixels over all its frames. The panel
    plays it in a loop at its own size, or smaller to fit, and frees it
    when a view without it is shown. A GIF sent as `data` that cannot be
    read refuses the view as `invalid`. One sent by `url` is fetched after
    the answer, so the sensor `view_gifs` says how each GIF is doing, and
    the panel shows why one failed in its place.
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
- Commands: `/stop`, `/opponents` and `/download` for league policies, and
  `/help`.
- Each message carries a context: the screen, by the name the `screen`
  sensor gives it, and in a match or replay the
  tick, the players, the player's seat and, in a live match, the bot seats
  this client runs. It says
  what the player had in front of them when they sent it. What the cogent
  needs to follow, it reads from the sensors below.

In a live match, `/cogent` and a message in the match chat (Enter) sends the
same message and opens the panel. A `/cogent` line never reaches `sendChat`,
so it is in no bot mailbox, room message or replay, and no other player sees
it or the reply.

## What the game offers the cogent

The game registers these with the cogent when it connects (`register*` in
`cogentchat.nim`), each with a description and a schema, under a guide that
explains how to use them
([`cogentguide.md`](../games/light_vs_dark/cogentguide.md)).

| Name | Kind | What it is |
| --- | --- | --- |
| `submit_policy` | actuator | Takes a `name` and a `source`, or `edits` to the source stored under that name. Stores it as a bot policy the player can pick, puts the new version on every bot seat that runs the policy, and on `seat` when one is given. Answers `{name, version, seats}`. |
| `steer_policy` | actuator | Takes a `seat` and `text`, which the game puts in that bot seat's inbox, and answers `{seat, unread}`. |
| `policies` | sensor, pulled | The policies the cogent stored, each with its `name` and `version`. With a `name`, that policy and its `source`. |
| `match` | sensor, subscribed to or pulled | Whether a match is on, and in one its `tick`, `players`, the player's `seat` and name, and whether it is `networked`. |
| `policy_state` | sensor, pulled | Takes a `seat`. That bot seat's program's `globals` and `arrays` by name, on `tick`, with what its last decision used of its budget: what the program knows of the match. With `names`, only those. |
| `policy_prints` | sensor, subscribed to | Each line a bot seat's program writes with `PRINT`, with its `seat` and tick, as it is written. |
| `bot_seats` | sensor, subscribed to or pulled | The bot seats this client runs, each with its `seat`, `player`, `state` (`running`, `stopped`, `idle`), why it stopped, `unread`, and the `name` and `version` of the cogent's policy it runs, when it runs one. |
| `bot_seat_states` | sensor, subscribed to | The `globals` and `arrays` of every bot seat's program, as `policy_state` reads one. |
| `watch_seat` | actuator | Takes a `seat`, or `null`. Picks the bot seat whose view `bot_view` pushes. |
| `bot_view` | sensor, subscribed to or pulled | Everything the policy on one bot seat observes. Subscribed to, the watched seat's. Pulled with a `seat`, that seat's. See [The bot's view](#the-bots-view). |
| `bot_map` | sensor, pulled | Takes a `seat`. The map's `size` and its `passable`, `explored` and `visible` grids as that seat's policy can ask about them. |
| `screen` | sensor, subscribed to or pulled | The `screen` the player is on and the `previous` one. |
| `ui` | sensor, subscribed to or pulled | The controls on screen the cogent may use, each with its `id`, `kind`, `enabled` and value. See [The screen and its controls](#the-screen-and-its-controls). |
| `ui_press`, `ui_set` | actuators | Press a button, or set a field, by its `id`. |
| `todo_create`, `todo_update`, `todo_done`, `todo_remove` | actuators | Change the to-do list under the Plan tab. |
| `todos` | sensor, subscribed to or pulled | The to-do list. |
| `display_view` | actuator | Shows a view under the View tab. Its arguments are the view. |
| `view_gifs` | sensor, pulled | For each GIF of the view on show: its `source`, its `state` (`loading`, `ready`, `failed`), and `error` or its `width`, `height`, `frames` and `seconds`. |
| `replay_download`, `replay_upload`, `replay_open`, `replay_control`, `replay_camera`, `replay_close` | actuators | See [cogent-replays.md](cogent-replays.md). |
| `replay_library` | sensor, pulled | The replay library. |
| `playback` | sensor, subscribed to or pulled | What is on the player's screen. |
| `opponent_find`, `opponent_download` | actuators | See [cogent-opponents.md](cogent-opponents.md). |
| `opponents` | sensor, pulled | The league policies already downloaded. The cogent's own policies are not among them. |
| `league_entrants` | sensor, pulled | How the last `opponent_find` ended: the league's entrants. |
| `client_events` | sensor, subscribed to | Each thing that ends after an actuator answered: a download, a replay opening, a seek arriving, a control taking an action, the screen changing. |

A subscription to `match`, `bot_seats`, `bot_view`, `screen`, `ui` or `todos`
is pushed when the value changes, at most four times a second; `playback` and
`bot_seat_states` at most once a second. `policy_prints` pushes every line,
together and in order, at most four times a second. What only reads is a
sensor: a pull changes nothing in the game.

The cogent sees the match as a bot seat's policy does, with `bot_view` and
`bot_map`. `policy_state` and `policy_prints` show what the policy itself
made of it. The policy plays on while the cogent, which takes seconds a
turn, reads these and answers with text for the policy or a new version.
Reading needs nothing of a program, and works on one the game stopped.

## The bot's view

`bot_view` is everything the policy on one bot seat this client runs can
observe on a tick, fog included. `observe` in `bots.nim` builds it with the
code a decision uses: `buildSnapshot` for the entities, `decisionData` for
the host data (which `runDecision` reads too, so the two cannot differ), and
the readers for pings, poison clouds and projectiles. It reads the world and
changes nothing in it: `test_cogent_bot_view` plays a match with and without
it to the same state hash. `cogentseats.nim` turns it into JSON
(`seatView`, `watchedView`, `seatMap`).

- **Which seat.** An AIDE 2 subscription has no arguments, so the cogent
  picks the seat with the actuator `watch_seat` and then subscribes to
  `bot_view`. A pull takes `seat` itself and needs no watch. Only a bot seat
  this client runs can be watched or pulled, by the rule of `bot_seats`: a
  person's seat or another machine's bot is `forbidden`.
- **What it holds.** `seat` and `tick`; `data`, every host data value under
  its BASIC name; `fields` and `entities`, the snapshot as rows of numbers
  whose columns `fields` names once; `neighbors`; `pings`, `poison_clouds`
  and `projectiles`; `mailbox`, the unread messages, which are left for the
  policy; `research`, the seat's level in each research; `mana`, its own
  casters by unit id as `[mana, maximum]`; and `unit_limit`.
- **What the numbers mean.** The sensor's description ends with a legend of
  every kind and state, made from the game's enums when the game is built
  (`viewLegend`), so it cannot drift from them.
- **Size.** A view holds at most 512 KiB. Entities that do not fit are left
  off the end of the snapshot's order (own structures, own units, what is
  seen of others, mines, trees, corpses) and counted in `cut`.
- **When it is taken.** When it is read, not inside a decision: it is what
  the policy would observe if it decided now. `tickWorld` advances the tick
  and the vision before a decision, so a view read between frames can be one
  tick older than the next decision's.
- **Nothing to view.** With no seat watched, no match, or a replay, the
  pushed value is `{"seat": null}`. A new match starts with no seat watched,
  and a seat the roster takes from this machine is no longer watched. While
  the player looks back in a local match the pushed value is
  `{"seat": n, "paused": "history"}` and a pull is `failed`.
- **A map too large.** `bot_map` is refused as `failed` when its three
  grids would not fit 512 KiB: a map of more than 418 tiles a side.
- **The map.** `bot_map`, pulled with a `seat`, is what a policy asks tile
  by tile: one string of `size` * `size` characters, `1` or `0`, for each of
  `passable` (`tilePassable`), `explored` (`tileExplored`) and `visible`
  (`tileVisible`).

Where each thing a policy can read is:

| A policy reads | The cogent reads |
| --- | --- |
| Host data: `gold`, `wood`, `foodUsed`, `foodCap`, `selfPlayer`, `enemyPlayer`, `worldTick`, `obsCount`, `ownUnits`, `ownBuildings`, `homeX`, `homeY`, `enemyHomeX`, `enemyHomeY`, `mapSize`, `decisionPeriod`, `playerCount`, `neighborCount`, `tickRate` | `bot_view.data`, under the same names |
| `obsId`, `obsKind`, `obsOwner`, `obsSub`, `obsX`, `obsY`, `obsHp`, `obsMaxHp`, `obsState`, `obsResource`, `obsMineAssignment` | `bot_view.entities`, one column each |
| `obsIdle`, `obsUnderConstruction`, `obsFailed`, `obsDropOff`, `obsCarrying` and the other flag readers | The `flags` column, whose bits the legend names |
| `neighbor` | `bot_view.neighbors` |
| `mapPingCount`, `poisonCloudCount`, `projectileCount` and their readers | `bot_view.pings`, `poison_clouds`, `projectiles` |
| `mailboxCount`, `pullMailbox$`, `mailboxId` | `bot_view.mailbox`, without taking the messages |
| `researchLevel`, `mana`, `manaMax`, `unitLimit` | `bot_view.research`, `mana`, `unit_limit` |
| `tilePassable`, `tileVisible`, `tileExplored` | `bot_map` |
| Searches with arguments: `nearestEnemy`, `nearestMine`, `nearestTree`, `nearestDropOff`, `nearestOwnIdle`, `distance`, `obsIndexOf`, `towerSite`, `alliedCombatTarget`, `combatMicro` | Not carried: worked out from the entities and the map. |
| Checks of an order before it is given: `canPlace`, `canBuild`, `canQueueBuild`, `canCast`, `canResearch`, `canUpgradeTower`, `shouldSurrender`, and the costs and sizes (`spellManaCost`, `unitFirepower`, `buildWidth`, `buildDepth`, `buildFootprint`) | Not carried. They are rules of the game, the same for every seat, and are in the coworld's `docs/scripting.md`. |
| Its own queues: `buildQueueCount`, `queuedOrderCount`, `plannedBuildKind`, `orderFailed` | Not carried, except a failed order, which is a flag. The policy keeps what it queued in its globals, for `policy_state`. |

## The screen and its controls

The cogent cannot see the window. It is told which screen is on it, and
which controls that screen has, and it uses a control by name.

**The screen.** `cogentScreen` in `cogentchat.nim` is the one name for the
screen: the menu loop (`frontend.nim`) and the match loop (`graphics.nim`)
set it every frame, the `screen` sensor and each message's context read it,
and `followUi` turns a change into the event `screen_changed`, with `from`,
`to` and the `tag` of the cogent's action when one caused it. The names are
`CogentScreens`: `home`, `name_prompt`, `single_setup`, `multiplayer`,
`lobby`, `settings`, `replays`, `softmax`, `rejoining`, `match`,
`match_menu`, `match_over` and `replay`. A new screen needs a name there:
one for each state in which a different set of controls is drawn. The
`playback` sensor has a `screen` of its own (`replay`, `match`, `menu`,
`other`), which is older and unchanged.

**The controls.** The menus are immediate-mode: a button is a call that
draws it and says whether it was clicked, and nothing keeps a list. So
`src/polyworld/uielements.nim` is a registry the helpers that draw controls
also report to. It keeps the controls of the last whole frame, which is the
`ui` sensor, and at most one queued action. `ui_press` and `ui_set` check
the action against that list and queue it. When the helper that draws that
control next runs, a button answers as if clicked and a field takes the
value. So an action goes through the code a click goes through and can do
nothing a click could not. `rollUiElements`, which `pumpCogent` calls once a
frame, ends the frame.

- **Ids.** A control's id is its label as a slug (`Start Game` is
  `start_game`) unless the call gives one. A button whose label changes has
  a fixed id (`add_player`, `remove_slot`, `fill_slots`, `toggle_pause`,
  `leave_match`, `close_match_menu`, `map_generation`). The match menu's
  two confirmations have their own ids, `confirm_quit` and `cancel_quit`,
  `confirm_surrender` and `cancel_surrender`, because the cogent reads no
  question. A scope prefixes
  the ids drawn inside it: the seat dialog's are `seat_picker.bot` and
  `seat_picker.add_bot`, a team dialog's `team_picker.team_2`, a replay
  row's `replay_3.watch`. A seat card is `seat_<n>` and its team badge
  `seat_<n>_team`, counted from 1 as on screen. A second control with an id
  already drawn in the frame is not listed. The cogent's guide names the
  ids of the way from `home` to a match, so treat those as a contract.
- **Kinds.** `button`; `text`; `select`, with its `options`; `slider`, a
  number with `minimum`, `maximum` and `step`; `toggle`. A slider takes only
  a whole number of steps from where it stands, or either end of its range,
  which is what the player's clicks can reach.
- **Refusals.** `not_found` for an id that is not on screen, `forbidden`
  for a disabled control, `invalid` for a value the control does not take
  or the wrong actuator for its kind, `busy` while another action waits.
- **An action is queued, then applied.** The answer is `{id, queued}`. The
  event `ui_action_applied` follows when the control took it. If two frames
  pass without that control being drawn, the action is dropped and the
  event is `ui_action_missed`. Within those frames it goes to whatever
  control has that id, so ids that mean different things on different
  screens are to be avoided.
- **Dialogs.** A dialog such as the seat picker stops clicks on what is
  under it with one hit area over the screen, not by disabling each
  control. It calls `uiModal`, which lists everything drawn before it in
  the frame as disabled.
- **What is listed.** The home menu's Single Player, Replays and Settings;
  the single-player setup with its seat and team dialogs and match
  settings; the settings screen, except key rebinding; the name prompt; the
  replay browser's rows, Refresh and Back; and in a match that is not
  networked, `open_match_menu`, the match menu with its confirmations, and
  the buttons under the results.
- **What is not, and why.** The multiplayer screens and a networked match's
  menu, because they act on other people's games (nothing of those screens
  is listed, the way back included). The player-name button and prompt are
  not listed there or while connected to a server, where a new name
  reconnects. The player's own controls in a match,
  because the cogent plays through its bot seat and the player's units are
  theirs: a match frame lists nothing but what `uiListed` marks. Anything
  that opens the system's file dialog or file manager, which stops the
  frame loop until the player answers. The Softmax screen and the chat
  panel, which are the player's side of the connection. Exit.
- **Other games.** The registry is off unless a game sets `uiElementsOn`,
  which Light vs Dark does in `-d:cogent` builds when an account is loaded.
  Off, every call in it does nothing, so the games that share `lobbies.nim`
  and `menus.nim` are unchanged.

To make a new control usable by the cogent:

- Drawn with `lobbyButton`, `menuButton`, `lobbyInput`, `menuInput`,
  `lobbySelect` (give it an `id`), `lobbyBotSelect` or `lobbyNumber`, it is
  listed already. Give a button an `id` when its label changes or repeats.
- Drawn with silky's own `button`, `checkBox`, `dropDown`, `radioButton` or
  `scrubber`, or by hand, call `uiButton`, `uiToggle`, `uiSelect` or
  `uiNumber` beside it, as `settingsPanel` does. Evaluate `uiButton` on
  every frame: not behind an `or` that a real click short-cuts.
- For something the player does with a key or a right click, list a button
  with `uiButton` where the key is read, as `open_match_menu` is.
- Wrap what the cogent must not use in `uiHidden`.
- Add its screen to `CogentScreens` if it is a new one, and its id to the
  guide if the cogent needs it to find its way.

## The cogent's policies

The cogent cannot move a unit with a message. It plays the way a cogent plays
any coworld: its builder writes a policy and submits it to the client with
the actuator `submit_policy`. For Light vs Dark a policy is one file of
BASIC, the same language and host functions as the game's bots.

A policy does not run on the player's own seat. It is stored where the league
policies are downloaded, the player picks it for a bot seat when setting up a
match, single-player or multiplayer, and the cogent reaches it on that seat
(next section).

- **Where it is stored.** `storeCogentPolicy` in `cogentopponents.nim` writes
  it into the opponents folder (`Polyworld/Light vs Dark/Opponents` in the
  user's application data folder, [cogent-opponents.md](cogent-opponents.md))
  as two files, the source and a record of its name and version. The setup's
  bot list (`readOpponents` in `frontend.nim`) reads that folder in every
  desktop build, so a stored policy can be picked in a build without
  `-d:cogent` too. It is listed as `Cogent: <name> v<version>`.
- **One entry for each name.** A new name is stored at version 1. A name
  that is stored is replaced, with the next version: the version before is
  gone. The cogent reads what is stored with the sensor `policies`.
- **The file name is made from the name.** A name is 1 to 64 bytes of
  printable text: a room names a seat by it. Its file id is `cogent-` and
  the name's bytes in hex (`cogentId`), so every name is a file name inside the folder, two names
  never share a file, and a name always has the same file. A league policy
  version id may not start with `cogent-`, and a file whose id is not made
  from the name its record gives is not listed. The cogent's policies are
  marked `cogent` in `listOpponents` and left out of the `opponents` sensor.
- **`edits`** in place of `source` patches the stored source: a list of
  `{old, new}`, each replacing the one place `old` occurs (`patched`). The
  result is a submission like any other.
- **Nothing unplayable is stored.** The game compiles a submitted policy and
  plays it for two seconds in a scratch match (`compileProblem`,
  `trialProblem`). One that does not compile is refused with the error
  `invalid`, and one the game stops in that trial with the error `failed`,
  each with the reason. What was stored stays, and no seat changes. The trial
  matters because the compiler reads a call to a function the game does not
  have as an array, which fails only when it runs. A stored policy is not
  checked again when the game is updated.
- **A new version reaches the seats that run the policy.** `submit_policy`
  puts the stored version on every bot seat this client runs whose program
  is that policy, in the match on screen, and answers with those `seats`.
  With a `seat` it puts it on that bot seat as well, whatever the seat ran.
  With no match on, it is stored and `seats` is empty.
- **Every submission is stored**, one addressed to a seat too. So a name has
  one version counter and one source, `edits` always apply to what
  `policies` shows, and what plays on a seat is always a version the player
  can pick again.
- `cogent_policies.json`, where earlier builds kept policies for the
  player's own seat, is no longer read or written. The file is left alone.

## Bot seats

The cogent reaches the bot seats this client runs (`cogentseats.nim`): it
sees them, puts text in their inboxes and replaces their programs mid-match.
`steer_policy` and `policy_state` take a `seat`, and `submit_policy` may: a
player index, as `match` lists `players` and as a program reads `selfPlayer`.

- The seats this client runs are, in a local match, every seat with a bot
  program, and in a networked match every seat the applied roster has this
  participant running as a bot (`runsBot` in `multiplayer.nim`). Those are
  the programs compiled and run on this machine. Another participant's bot,
  a person's seat (the player's own included) and an empty seat are refused
  as `forbidden`, and nothing of them is read.
- `bot_seats` lists them. `policy_state` reads one program's globals and
  arrays, with what its last decision used of its budget, and
  `policy_prints` carries each line one prints, with its `seat`. They read
  the bots the player chose as well as the cogent's policies.
- **A seat is known for the cogent's policy by its source.** A match is
  started with sources, not names: the setup hands `newLocalMatch` and
  `requestStart` the bytes of what the player picked. So `loadBot` keeps the
  source a program was compiled from (`OverlordVm.source`), and when
  `watchSeats` meets a program it did not put there, `recognise` looks that
  source up among the stored policies (`cogentPolicyOf`). The seat has that
  policy's `name` and `version` in `bot_seats` when the source is one of
  them to the byte and the seat is that policy's: the setup names a seat by
  the entry picked for it (`pickedFor`), in a local match and in a room, or
  the cogent put the policy there in this match and the session puts it
  back when the roster hands the seat back. A bot of the player's whose
  source happens to be the same, a copy of the base bot for one, is not
  the cogent's and a new version does not replace it.
- Seeing is by subscription as well as by pull. A subscription here is the
  SDK's: the cogent subscribes to a sensor and the game pushes `sense`
  frames, with no arguments. `bot_seats` is a state sensor pushed when the
  list changes (a seat stopped, got a new program, has unread text), so it
  leaves out what changes every tick. `bot_seat_states` is a state sensor
  of every seat's globals and arrays, pushed at most once a second. The
  seats share the 4096 values one `policy_state` reading holds, so it fits
  a frame, and each lists what it left out in `omitted`. The reading holds
  512 KiB at most: a seat whose state does not fit is `too_large` and
  empty, to be pulled with `policy_state`.
  `policy_prints` is an events sensor. One seat, or one name, is a pull of
  `policy_state`.
- `steer_policy` puts the text in `game.inboxes` of that seat on this
  machine, as a direct message from the seat itself, so
  `mailboxId() = mailboxSelf()` tells it from other players' chat. The
  program reads it with `pullMailbox$()`. What the text says is the cogent's
  to decide, in the policy it wrote: the game checks its size and no more.
  It is delivered once. It is not chat and is not recorded or relayed. A
  mailbox is not simulation state and is not hashed, and in a networked
  match no other machine runs code on the seat, so nothing goes out of step.
- `submit_policy` loads a new version on a seat with `loadBot` in a local
  match, and with `setBotSource` in a networked one, so the session holds
  the source for when the roster hands the seat back. The seat's orders go
  on through the path every bot's do. A refusal leaves the seat's program
  playing.
- A new version of the policy a seat runs takes over with the old one's
  globals and arrays. A policy put on a seat that ran another program
  starts clean, and so does a replacement of a program the game stopped.
  What carries is what the two versions share by name: an array the new
  version made shorter loses its tail, and a value the new version's type
  cannot hold is left out. If the carry itself fails, the submission is
  answered as `failed`: the new version is stored by then, and that seat
  plays on with the old one. No test reaches that: both versions run under
  the same limits.
- A program that breaks its budget or errs is stopped by the game for the
  rest of the match. `bot_seats` says so, with why, so a cogent subscribed
  to it learns without the player saying anything. A new version starts it
  again.
- While the player looks back in a local match the world is wound back and
  the programs are not, so `policy_state` is refused as `failed` and
  `bot_seat_states` is empty.
- What is put on a seat mid-match is that match's: the next match starts
  with the bots the player chose.
- A match records orders, not programs, so a replay of a match where a
  seat's program changed needs no source and is the same file as ever
  (`test_cogent_seats` replays one). In a networked match the orders reach
  every machine, this one included, through the relay.
- What a program prints is pushed and not kept, and `ANNOTATE` in a program
  on a desktop client has no destination, as in every other desktop host
  ([coworld/integration.md](../coworld/integration.md)). Nothing is saved
  beside a replay. The game does not hand the cogent the source of a bot it
  did not write.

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
| `games/light_vs_dark/cogentchat.nim` | The one account, cogent and conversation for Light vs Dark, every actuator and sensor it registers, and procs that do nothing in builds without `-d:cogent`. |
| `games/light_vs_dark/cogentguide.md` | The client guide: what the cogent is told about this client. Compiled into the game. |
| `games/light_vs_dark/cogentpanels.nim` | The side panel and the Softmax screen. It draws what `cogentchat` holds. |
| `games/light_vs_dark/cogentcontexts.nim` | The context sent with each message. |
| `src/polyworld/policyhosts.nim` | For any BASIC game: `readGlobals` reports a runtime's globals and arrays by name, as JSON. |
| `src/polyworld/uielements.nim` | Game-independent. The registry of the controls a menu draws, and the one queued press or value. It knows nothing of the connection. |
| `games/light_vs_dark/bots.nim` | `observe`: what one player's policy observes, as plain data. |
| `games/light_vs_dark/cogentseats.nim` | The bot seats this client runs: which they are, which of the cogent's stored policies each runs, what their programs hold and print, what their policies observe (the watched seat, `seatView`, `seatMap`), text for their inboxes, and `placePolicy`, which stores a policy and puts it on the seats. It knows nothing of the connection. |
| `games/light_vs_dark/cogentmarkdown.nim` | Reads a reply's Markdown into text with styled ranges. It draws nothing. |
| `games/light_vs_dark/cogentviews.nim` | What a view may hold (`checkView`) and the to-do list as a view (`planView`). It draws nothing. |
| `games/light_vs_dark/cogenttodos.nim` | The to-do list: what each change takes and refuses, and the list as it is kept. It knows nothing of the connection. |
| `games/light_vs_dark/cogentgifs.nim` | The GIFs of the view on show: fetches or decodes each into frames and says which frame plays when. It draws nothing. |
| `games/light_vs_dark/cogentcomponents.md` | The guide to the components, as the cogent's view writer reads it. |
| `games/light_vs_dark/cogentreplays.nim` | The replay actuators, sensors and events. See [cogent-replays.md](cogent-replays.md). |
| `games/light_vs_dark/cogentopponents.nim` | The opponents folder: league policies to play against ([cogent-opponents.md](cogent-opponents.md)), and the cogent's own stored policies, with the check every policy passes before it is offered. |
| `games/light_vs_dark/frontend.nim` | `readOpponents` offers what is in the opponents folder for the bot seats of a match. |
| `games/light_vs_dark/humancommunication.nim` | Takes `/cogent` drafts out of the chat path into `asides`. |
| `games/light_vs_dark/ui.nim` | Carries asides to the conversation. |
| `games/light_vs_dark/graphics.nim` | Calls `pumpCogent` every frame with the match on screen, and its session when it is networked, which keeps the bot seats followed. |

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
nim r games/light_vs_dark/tests/test_cogent_seats.nim
nim r games/light_vs_dark/tests/test_cogent_bot_view.nim
nim r tests/test_uielements.nim
nim r games/light_vs_dark/tests/test_cogent_replays.nim
nim r games/light_vs_dark/tests/test_cogent_opponents.nim
nim r games/light_vs_dark/tests/test_cogent_todos.nim
nim r games/light_vs_dark/tests/test_cogent_views.nim
nim r games/light_vs_dark/tests/test_cogent_gifs.nim
nim r games/light_vs_dark/tests/test_cogent_markdown.nim
nim r -d:cogent tests/test_softmaxaccounts.nim
nim r -d:cogent games/light_vs_dark/tests/test_cogent_panel_render.nim out.png screen.png
AIDE_SDK=../aide-sdk nim r -d:cogent tests/test_cogents.nim
```

The ones without `-d:cogent` are in the Light vs Dark suite and need no
SDK. The `-d:cogent` ones need the SDK, so they are run by hand.
`test_softmaxaccounts` uses no network. The render test draws the menu, the
panel and the Softmax screen in a hidden window. The last runs the game's
integration, in a short match without a window, against the AIDE 2 test peer
every SDK client is tested with (`tests/system/cogent-peer.mjs` in aide-sdk).
`tests/cogent_peer_script.mjs` plays the cogent: it checks the registration,
holds a conversation with a question, submits good and bad policies and
reads back what is stored, lists the match's bot seat, follows it, views
what it observes and its map, tells it,
replaces its program and patches that while it runs, reads its globals and
its prints, finds a stored policy on the bot seat of a second match that
was started with it and patches it there, reads and follows the sensors,
changes the to-do list, shows a view, and uses the replay and opponent
actuators. It needs an aide-sdk checkout that has had
`npm ci` and Node 24, and no network.

[cogent-replays.md](cogent-replays.md) has an end-to-end check of the real
game, in its window, against a scripted workspace.

The screen and its controls are checked in the real game too, because the
menu loop is one proc that no test can draw a part of.
`games/light_vs_dark/tools/cogent_plays.mjs` plays the cogent: it stores a
policy, presses its way from the home menu through the setup to a running
single-player match with that policy on a bot seat, checks each change of
screen, that Exit and Multiplayer are not listed and that a control under
the seat dialog is refused, reads `bot_view` and `bot_map`, and leaves
through the match menu. It ends with `["script","done"]`.

```sh
node games/light_vs_dark/tools/cogent_plays.mjs ../aide-sdk \
  games/light_vs_dark/players/base.bas          # prints ["port", N] first
nim c -d:cogent -o:build/lvd games/light_vs_dark/lvd.nim
mkdir -p /tmp/lvd-home
HOME=/tmp/lvd-home SOFTMAX_TOKEN=test SOFTMAX_WORKSPACE_ID=ws_test \
  SOFTMAX_API_URL=ws://127.0.0.1:N WINDY_FILE_STORE_DIR=/tmp/lvd-home/files \
  ./build/lvd --mute
```

These run windowless: the client's own build, with no window opened. None
takes `-d:headless`. A headless build is the server's, for matches run in
bulk with no one beside them. It has no cogent, and `-d:cogent` with
`-d:headless` does not compile.

## Not done yet

- The cogent cannot use the multiplayer screens or the menu of a networked
  match: it sets up single-player matches by itself, and in multiplayer the
  player sets up the room. If the player is on one of those screens the
  cogent has no control to leave it with.
- No test draws the menus with the registry on: the ids on the way from the
  home menu to a match are checked only by `cogent_plays.mjs`, by hand. The
  settings screen, the team dialog, the replay browser's rows and the
  results buttons were not pressed by it.
- A hosted cogent has not used `bot_view`, `screen` or `ui`. They were
  checked against the SDK's test peer.
- `bot_view` carries no answer to a policy's searches and order checks (see
  the table in "The bot's view").
- `ui` lists only the replay browser's rows that are in view: a row
  scrolled out is not drawn. `replay_open` opens any replay by name.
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
- A view has no charts and no images but GIFs, a button can only send a
  message, and a view is gone after a restart.
- GIFs play under the View tab only. A reply in the chat cannot hold one.
  A GIF is decoded on the frame it arrives, which can hold the game for a
  moment for a large one. Its address is fetched as the cogent gave it,
  from the player's machine, with no check of where it leads beyond https.
  A hosted cogent showed a GIF by address, and read `view_gifs`, in a game
  with no window. A GIF sent as `data` was tried with the test peer only,
  and a GIF from a hosted cogent was not looked at in the panel.
- A hosted cogent used the to-do actuators, showed a view and read the
  pulled sensors from a game with no window (2026-12-07). How its view and
  its to-dos look in the panel was checked only against the scripted
  workspace and in screenshots of the panel test.
- A cogent's agents cannot subscribe to a sensor: only a policy on its
  machine can. So `match`, `policy_prints`, `bot_seats`, `bot_seat_states`,
  `bot_view`, `screen`, `ui`, `todos`, `playback` and `client_events` are
  pushed only to a cogent that runs such a policy, and its agents pull
  instead. `policy_prints`, `bot_seat_states` and `client_events` have no
  pull, so the outcome of a `ui_press` reaches an agent by pulling `ui` and
  `screen` again.
- A cogent that used the AIDE 1 client has a policy and notes of its own
  for the old actions. They are not replaced by themselves when the game
  registers: the one cogent that had them still did after its first
  connection.
- The setup's bot list was not checked on screen with a cogent's policy in
  it. `test_cogent_opponents` checks that a stored policy is in
  `listOpponents`, which the list is built from, under its name.
- A seat is known for a stored policy only while its source is the stored
  one. If the cogent replaces a policy after the player picked it in the
  setup and before the match starts, the seat starts with the version that
  was picked (the setup holds the bytes it read) and has no name. The
  cogent then gives `seat` to put the stored version on it, which starts
  clean.
- A stored policy cannot be removed by the cogent or from the game. Delete
  its two files from the opponents folder.
- The bot seats of a networked match are checked in `test_cogent_seats`,
  which runs two sessions against the relay in one process, and the
  cogent's side of them against the test peer in a local match. A match
  between two machines, and a hosted cogent using them, were not checked.
- Nothing limits which bot seat the cogent may replace. In a local match
  that includes the bots the player is playing against, a downloaded league
  policy among them.
- Lines a seat's program prints before the first frame that follows it are
  not caught.
- Typed text in the panel is checked by hand only. The render test covers
  clicks, focus, selecting the conversation, Escape and window sizing; it
  cannot type.
- Windows needs a `libcurl.dll` beside the game for the sign-in and replay
  downloads, which use `curly`.
