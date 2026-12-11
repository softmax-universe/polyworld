# Cogent bot view, screen events and UI control for Light vs Dark

Status: approved by James 2026-12-10 and implemented. Written against polyworld `4c65f17a` and aide-sdk
`d93dabf`. [docs/cogents.md](../cogents.md) describes what was built and is
the reference from here on. Where the build differs from this design:

- The multiplayer and lobby screens list no control at all, the way back
  included.
- A match frame lists nothing except `open_match_menu`, the match menu and
  the results buttons, and those only when the match is not networked.
- A queued action has the rest of the frame it was queued in and one whole
  frame to be applied, not exactly one frame.
- A slider takes only a whole number of steps from its current value.
- The flow from the home menu to a match is checked by a script against the
  real game (`games/light_vs_dark/tools/cogent_plays.mjs`), not by a test
  with a hidden window: the menu loop is one proc and cannot be drawn in
  part.
- The view also carries `research`, `mana` and `unit_limit`.

## Intent

The player's cogent should be able to play Light vs Dark by itself. Today it
can write a policy and steer it, but it cannot see the match except through
what the policy chooses to keep in globals, and it cannot set up or start a
match: the player must do that for it.

This design gives the cogent three things:

1. **The bot's view.** Everything a policy on one bot seat can observe, in
   full detail, as a sensor.
2. **Screen changes.** A sensor that names the screen the client is on, and
   an event each time it changes.
3. **The UI.** A sensor that lists the buttons and other controls on screen,
   and actuators that press and set them.

With these the cogent can go from the home menu to a running match with its
policy on a bot seat, watch what that seat sees, and leave the match.

## Goals

- The cogent names one bot seat and receives that seat's full observation,
  by subscription or by pull.
- Only a bot seat this client runs can be viewed, by the rule `bot_seats`
  and `policy_state` already use.
- The cogent can tell which screen is showing and is told when it changes.
- The cogent can list the controls on the menu screens and the match menu,
  press buttons, and set text fields, selects and sliders.
- A press goes through the same code path as the player's click, so the
  cogent can do exactly what the player could do on that screen and no more.
- Builds without `-d:cogent`, and other games that share the menu code, see
  no change in behaviour.

## Non-goals

- Commanding the player's units. The cogent stays off the command card,
  selection panel, production panel and control groups. It plays through its
  bot seat (PR #151).
- Viewing a seat that this client does not run: a person's seat, or another
  machine's bot in a networked match.
- Synthetic mouse or keyboard input, and screenshots.
- A change to the AIDE 2 protocol or to aide-sdk.
- The browser client.
- The multiplayer screens (server, room list, lobby, participant menu). The
  cogent sets up single-player matches by itself. In multiplayer the player
  sets up the room and the cogent plays on the bot seat it is given, as
  today. James decided this for the first version: those actions affect
  other people, and they can be added later without changing the rest.

## Anti-goals

- The cogent seeing more than the policy could: no fog bypass. The view is
  built by the same code that builds a policy's snapshot.
- A press that does something the player's click could not, such as pressing
  a disabled button or a control that is not on screen.
- Anything that changes simulation state or replay contents by being
  observed.

## Constraints

- **AIDE 2 `subscribe` has no arguments.** It takes a sensor name and an
  interval. One subscription per sensor per connection.
- **The cogent's agents cannot subscribe.** Only a policy running in the
  cogent's workspace can (`docs/cogents.md`, "Not done yet"). Agents `pull`
  and `act`. So every sensor here must also work as a pull.
- **Frame limit.** One frame is at most 1 MiB. `bot_seat_states` already
  holds itself to 512 KiB.
- **Guide limit.** `hello.guide` is at most 32 KiB and
  `cogentguide.md` is 27,320 bytes now, of 32,768. 5,448 bytes are left. Detail must go in
  the sensor and actuator descriptions (the registration may be 256 KiB),
  and the guide text must stay short or older text must be trimmed.
- **The UI is immediate-mode.** A button is a call such as
  `sk.lobbyButton("Connect", at, width)` that returns true when clicked.
  There are no widget objects and no ids.
- **The menu helpers are shared.** `src/polyworld/lobbies.nim` and
  `src/polyworld/menus.nim` are used by other games.
- **No threads or `async`.** Everything runs from `pumpCogent`, once a frame.
- **Decisions run every tick.** `DecisionTicks` is 1, so a policy observes
  24 times a second. The sensor cannot and need not match that.

## Approaches

### Choosing the bot seat

| | Approach | Trade-off |
| --- | --- | --- |
| A | One `bot_view` sensor, and a `watch_seat` actuator that picks the seat. A pull takes `seat` directly. | No protocol change. Picking a seat is a separate step from subscribing. **Chosen.** |
| B | One sensor per seat (`bot_view_1`, ...), registered when a match starts. | Stays in the protocol, but the registration is re-sent every match and sensor names come and go. |
| C | Add arguments to `subscribe` in AIDE 2. | Cleanest to use. Changes the protocol, four SDK clients and the cogent side for one game's sensor. |

James chose A.

### Exposing the UI

| | Approach | Trade-off |
| --- | --- | --- |
| A | The widget helpers record what they draw, and report a queued press as a click. | Semantic and independent of layout and scale. Repeated widgets need stable ids, and custom widgets are instrumented one by one. **Chosen.** |
| B | Synthetic mouse and keyboard at coordinates. | Reaches everything. The cogent cannot see pixels, so it would still need A's list, and it breaks with layout and fights the real cursor. |
| C | Purpose-built actuators such as `start_match`. | Smallest and most reliable for one flow. Not UI navigation, and each new flow needs a new actuator. |

James chose A.

### Screen changes

One sensible way: a state sensor and an event on the existing
`client_events`. No alternatives were weighed.

## Design

### Part 1: the bot's view

**Names.**

- Actuator `watch_seat`: `{"seat": 2}` picks the seat `bot_view` pushes.
  `{"seat": null}` stops. It answers `{"seat": 2}`. The seat is checked as
  `policy_state` checks one: `not_found` with no match or no such seat,
  `forbidden` for a seat this client runs no bot on.
- Sensor `bot_view`: subscribed to, it pushes the watched seat's view.
  Pulled with `{"seat": 2}`, it gives that seat's view at once, whatever is
  watched. Pulled with no `seat`, it gives the watched seat's.

**What a view holds.** Everything the policy's host gives it to read:

| Field | Source in `bots.nim` |
| --- | --- |
| `seat`, `tick` | the seat and `world.tick` |
| `data` | every `OverlordDataSlot` by its BASIC name: `gold`, `wood`, `foodUsed`, `foodCap`, `homeX`, `enemyPlayer` and the rest |
| `fields`, `entities` | the snapshot from `buildSnapshot`: every `Observed` entry with every field. `fields` names the columns once and each entity is a row of numbers, to keep the frame small |
| `neighbors` | `rankedNeighbors` |
| `pings` | `readPingSnapshot` |
| `poison_clouds` | `readPoisonCloudSnapshot` |
| `projectiles` | `readProjectileSnapshot` |
| `mailbox` | the unread count, and the waiting messages with their sender ids, read without consuming them (`Mailbox` exports `ids`, `messages`, `first` and `count`) |

The view is the snapshot as the policy's next decision would see it, built
on demand by the same procs. It is not a copy taken inside the decision.
*(My call: it needs no hook inside `runDecision`, costs nothing when nobody
reads, and is as current as a reading can be. With decisions every tick the
two differ by at most one tick.)*

**Per-query values.** A policy also asks the host questions with arguments:
`tilePassable`, `tileVisible`, `tileExplored`, `canPlace`, `researchLevel`,
`mana`, `unitFirepower` and others (88 host bindings in all). The rule for
the builder:

- A query whose answer is a fixed table for the match or the seat goes in
  the view or in `bot_map` (below): research levels by kind, mana and mana
  cap by caster, the tower site, unit limits.
- A per-tile query goes in a second, pull-only sensor `bot_map`, taking
  `{"seat": 2}`: the map size and one grid each for passable, explored and
  visible, packed (one character or bit per tile). It is pull-only because
  it is large and changes slowly.
- A query that is a search with arguments (`nearestEnemy`, `canPlace` at a
  tile, `distance`) is left out: the cogent can work it out from the
  entities and the grids.
- The doc table in `docs/cogents.md` lists every query with where it is in
  the view or why it is left out, so "everything the policy sees" can be
  checked.

**Kinds as names.** `sub`, `state` and `kind` are ordinals. The description
of `bot_view` lists the names for each ordinal, generated from the enums at
compile time so it cannot drift. *(My call. The alternative is a string in
every row, which costs bytes on every push.)*

**Rate and size.** `min_interval_ms` is 250, as `match` and `bot_seats`.
The view is held to 512 KiB. If it does not fit, entities are cut from the
end of the snapshot order (own structures, own units, visible enemies,
mines, trees, corpses) and `cut` gives how many were left out.

**When there is nothing to view.**

- No seat is watched, no match is on, or it is a replay: the pushed value is
  `{"seat": null}`.
- The watched seat stops being one this client runs (the room's roster took
  it, or the match ended): the watch is dropped and the value becomes
  `{"seat": null}`. A new match does not inherit the watch.
- The player is looking back in a local match: the pushed value is
  `{"seat": 2, "paused": "history"}` and a pull is refused as `failed`, as
  `policy_state` does.
- A defeated seat or one with no program can still be viewed if this client
  runs it: the view is of the world, not of the program.

**Where the code goes.**

- `bots.nim`: one exported proc that builds a view for a player and returns
  it as plain data. Most `data` slots are worked out inline in `runDecision`
  today (`enemyPlayer`, the homes and the rest). That code is extracted into
  one proc that both `runDecision` and the view call, so the two cannot
  drift. *(My call. It is a pure extraction in the simulation's decision
  path, so the replay and simulation tests must pass unchanged after it.)* It sets and clears `activeGame` around the lazy readers
  as `runBotDecisions` does. It must not be called during
  `runBotDecisions`; `pumpCogent` runs between ticks, so it is not.
- `cogentseats.nim`: the watched seat, the seat check, and the view as
  JSON. It already owns "which seats this client runs".
- `cogentchat.nim`, `registerPlay`: the actuator and the two sensors.

### Part 2: screens

- One proc is the source of truth for the screen's name. It replaces the
  `cogentScreen` string (`cogentpanels.nim`), which today only tells `menu`
  from `lobby`, and the screen in the chat context
  (`cogentcontexts.nim`) reads it too.
- Names: `home`, `name_prompt`, `single_setup`, `multiplayer`, `lobby`,
  `settings`, `replays`, `softmax`, `rejoining`, `match`, `match_menu`,
  `match_over`, `replay`. The builder adds any screen the code turns out to
  have that is not here; the rule is one name for each state in which a
  different set of controls is drawn.
- Sensor `screen`: state, subscribed to or pulled. Value
  `{"screen": "single_setup", "previous": "home"}`.
- Event `screen_changed` on `client_events`: `{"kind": "screen_changed",
  "from": "home", "to": "single_setup"}`, with the `tag` of the `ui_press`
  that caused it when one did.
- The chat context's `screen` value changes from `menu`, `lobby`, `match`,
  `replay` to these names. *(My call: one vocabulary. It is a visible change
  to what the cogent reads in a message's context.)*

### Part 3: the UI

**The registry.** A new game-independent module,
`src/polyworld/uielements.nim`:

- It holds the list of elements drawn this frame, the list from the last
  complete frame, and at most one queued action.
- An element is `{id, kind, label, enabled, value, options}`. `kind` is
  `button`, `text`, `select`, `slider` or `toggle`. `options` is a select's
  choices; a slider gives `min`, `max` and `step` instead.
- A helper tells the registry what it is drawing and gets back whether the
  queued action is for it. A button then returns true, as for a click. A
  text field, select or slider takes the queued value into its `var`.
- Game code can also register an element by hand, with no helper, for a
  control the player reaches only by a key or a right-click. The match menu
  opens only from a shortcut (`graphics.nim`), and several screens close only with Escape. Each gets a
  hand-registered element (`open_match_menu`, `back`) whose press the game
  code reads where it reads the key. *(My call. It keeps approach A and
  needs no synthetic keys.)*
- It is off unless the game turns it on. LvD turns it on in `-d:cogent`
  builds. Off, the helper's call does nothing, so other games and plain
  builds are unchanged.

**Ids.**

- An id is the label as a slug (`connect`, `single_player`) unless the call
  site gives one.
- A scope prefixes the ids drawn inside it, so a seat row is
  `seat_3.bot`, `seat_3.team`, without changing each call in the row.
- Repeated or changing labels need an explicit id or a scope: seat rows,
  the participant menu, the replay list, a button whose label flips
  (`Connect` / `Reconnect`).
- Two elements with one id in a frame is a bug. A debug build asserts; a
  release build keeps the first and drops the rest.
- Ids are part of the client's contract with the cogent once shipped. The
  tests pin the ids of the flow "home to a running single-player match".

**What is instrumented.** A shared helper records every control it draws
unless the call site opts out. A call site opts out when the control:

- opens an operating-system dialog, which blocks the frame loop and
  `pumpCogent` with it: "Choose local .bas / .zip..." and "Import replay";
- leads to a screen that is not instrumented: the home menu's Softmax and
  Multiplayer entries;
- is on a multiplayer screen (see Non-goals);
- exits the game.

A modal such as the seat picker blocks the controls under it with a
full-screen hit area, not with `enabled` flags. The registry marks elements
drawn under an open modal as disabled, so a press cannot do what a click
could not.

| Where | Controls |
| --- | --- |
| `homes.nim` | the home menu's entries, except Exit |
| `src/polyworld/lobbies.nim` | `lobbyButton` (76 call sites reach it), `playerButton`, `lobbyInput`, `lobbySelect`, `lobbyBotSelect`, `lobbyNumber`, `seatButton`, `seatPicker` |
| `src/polyworld/menus.nim` | `menuButton`, `menuInput`, `soundButton`, `percentageSlider`, and the settings panel's controls |
| `games/light_vs_dark/lobbies.nim`, `frontend.nim` | the single-player setup: the team picker and the raw silky `button` and `dropDown` calls it uses |
| the replay browser | its list and buttons |
| the match menu and the end-of-match screen | resume, surrender, quit, return to lobby |

Not instrumented: the command card, selection and production panels,
control groups, the debug menu, the cogent's own panel, the key-binding
editor, and the Softmax sign-in screen. *(My calls. The first group is the
non-goal above. The sign-in screen holds Sign out, which would cut the
cogent off; the cogent has no use for it.)*

**Names.**

- Sensor `ui`: state, subscribed to or pulled. Value
  `{"screen": "...", "elements": [...]}`, the last complete frame's list in
  draw order. `min_interval_ms` 250.
- Actuator `ui_press`: `{"id": "start", "tag": "..."}`.
- Actuator `ui_set`: `{"id": "seat_picker.bot", "value": "Cogent: rush v4"}`.
  Putting a bot on a seat is four actions, as it is four clicks: the seat
  card, then in the seat picker the bot select, then "Add bot".
  A text field takes any string up to the field's limit, a select one of its
  `options`, a slider a number in its range, a toggle a boolean.

**How an action runs.**

1. The actuator checks the id against the last complete frame. Not there:
   `not_found`, and the message lists the screen's name. Disabled:
   `forbidden`. Wrong kind or value: `invalid`. One action is already
   queued: `busy`.
2. Otherwise it queues the action and answers `{"id": "...", "queued":
   true}`.
3. On the next frame the helper that draws that id applies it. The registry
   then emits `ui_action_applied` on `client_events`, with the id and tag.
4. If the frame ends and no helper drew that id (the screen changed in
   between), the action is dropped and the registry emits
   `ui_action_missed`. Nothing is ever applied more than one frame late.

So the answer means "queued", and the event or the next `ui` and `screen`
readings say what happened. This is the pattern the replay actuators use.

**What the cogent can now do, and what it may not.**

- It can start a single-player match, pick bots and its own policy for
  seats, change match settings, change the game's settings, open the replay
  browser, and surrender or quit a match.
- It cannot use the multiplayer screens: their controls opt out of the
  registry, so `ui` on `multiplayer` and `lobby` lists only the way back.
  The home menu's Multiplayer entry opts out too.
- It cannot exit the game: the home menu's Exit is not instrumented.
- The player sees every effect, because it is their own UI changing. A
  press plays the click sound as a real one does.

### Guide and docs

- `cogentguide.md`: replace "you cannot pick a seat in the setup and you
  cannot start a match" with a short section on `screen`, `ui`, `ui_press`
  and `ui_set`, and add a short section on `watch_seat` and `bot_view`. Stay
  under 32 KiB; move detail into the descriptions, and trim older text if
  needed. A test asserts the guide's size.
- `docs/cogents.md`: the table of what the game offers, a section on the
  view with the query table, a section on the UI registry and how to
  instrument a new control, and "Not done yet".

### Tests

All windowless, in the style of the existing cogent tests.

- `test_cogent_bot_view.nim` (no SDK): in a short local match, the view of a
  bot seat equals what a BASIC program on that seat reads through the
  observation functions on the same tick; an enemy outside vision is absent;
  a person's seat is `forbidden`; the watch is dropped when the match ends;
  an oversized snapshot is cut and says so.
- `tests/test_uielements.nim` (no SDK): ids, scopes, a duplicate id, a
  queued press applied on the next frame, a missed action, each kind of
  `ui_set`, and that nothing is recorded when the registry is off.
- `test_cogent_ui.nim` (`-d:cogent`, hidden window, by hand like
  `test_cogent_panel_render`): from the home menu, press through to a
  running single-player match with a stored cogent policy on a bot seat,
  using only `ui`, `ui_press` and `ui_set`, and check each `screen_changed`.
  Then open the match menu and quit.
- `tests/cogent_peer_script.mjs` and `tests/test_cogents.nim`: the new names
  are in the registration; `watch_seat` and `bot_view` work against the
  match that test already runs; `ui_press` of an unknown id is `not_found`.

## Left to the builder

- The exact field names inside `data`, `pings`, `poison_clouds` and
  `projectiles`, following the BASIC names where there is one.
- The packing of the `bot_map` grids.
- Which host queries become table fields, by the rule above.
- The ids themselves, by the rules above.
- The full list of screen names.
- Whether the registry's hook in each shared helper is an extra optional
  `id` parameter, a scope, or both.
- How to force the 512 KiB cut in a test: trees are capped at 64, so a real
  match will not reach it.

## Risks

- **Id stability.** A relabelled button changes its id and breaks what the
  cogent learned. The pinned-flow test catches the main path only.
- **Coverage drift.** A new menu control drawn with a raw silky call is
  invisible to the cogent. The doc section on instrumenting a control is the
  only guard.
- **Shared code.** The helpers in `src/polyworld` are used by other games.
  The registry being off by default is what keeps them unchanged; the
  registry's own test checks that.
- **Guide budget.** 5,448 bytes may not hold both new sections without trimming.
