# Cogent Bot View, Screens and UI Control Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the player's cogent see everything one bot seat's policy observes, know which screen is showing, and press and set the controls of the single-player menus and the match menu.

**Architecture:** `bots.nim` gains one read-only `observe` proc built from the same code a decision uses. `cogentseats.nim` turns it into JSON for a watched seat. A new game-independent registry, `src/polyworld/uielements.nim`, records what the shared menu helpers draw and hands a queued press back to the helper as a click. `cogentchat.nim` registers the new sensors and actuators and moves them along in `pumpCogent`.

**Tech Stack:** Nim, silky (immediate-mode UI), windy, bassy (BASIC VM), the AIDE 2 Nim client `softmax_aide`.

**Spec:** `docs/designs/2026-12-10-cogent-bot-view-and-ui.md`

## Global Constraints

- No change to aide-sdk or to the AIDE 2 protocol.
- No threads, no `async`.
- Builds without `-d:cogent`, and other games using `src/polyworld/lobbies.nim` and `menus.nim`, behave as before: the registry is off unless `uiElementsOn` is set.
- Simulation and replay results are unchanged: `nim r games/light_vs_dark/tests/tests.nim` passes as before.
- A view never holds more than `buildSnapshot` gives the policy (fog applies).
- `bot_view` is at most 512 KiB; `min_interval_ms` 250 for `bot_view`, `ui`, `screen`.
- `cogentguide.md` stays at or under 32,768 bytes.
- Multiplayer screens, OS-dialog buttons, the Softmax entry and Exit are not in the registry.
- Sensor and actuator names: `watch_seat`, `bot_view`, `bot_map`, `screen`, `ui`, `ui_press`, `ui_set`. Events on `client_events`: `screen_changed`, `ui_action_applied`, `ui_action_missed`.

## Review Focus

1. `ui_press` queued, then the screen changes before the next frame: the press is dropped and `ui_action_missed` is emitted, never applied to a same-named control on the new screen later than one frame.
2. `watch_seat` on a seat, then the match ends and another starts: the new match has no watch and `bot_view` is `{"seat": null}`.
3. `ui_set` on a select with a value not in `options`, or on a number outside its range: `invalid`, nothing queued.
4. `bot_view` pulled during `historyPlayback`: `failed`; pushed value says `paused`.
5. A control under the open seat picker: listed as disabled, and `ui_press` on it is `forbidden`.

---

### Task 1: `observe` in `bots.nim`

**Files:** Modify `games/light_vs_dark/bots.nim` (`runDecision`, new procs). Test: `games/light_vs_dark/tests/test_cogent_bot_view.nim` (new; add to `tests/tests.nim`).

**Interfaces — Produces:**

```nim
type BotView* = object
  tick*: int32
  data*: seq[tuple[name: string, value: int32]]  ## Every OverlordDataSlot, by BASIC name, in slot order.
  entities*: seq[Observed]
  neighbors*: seq[int32]
  pings*: seq[MapPing]
  poisonClouds*: seq[ObservedPoisonCloud]
  projectiles*: seq[ObservedProjectile]
proc observe*(game: Game, player: int32): BotView
```

- [ ] Write tests: (a) a BASIC program copies `gold`, `wood`, `obsCount`, `homeX`, `enemyPlayer`, `enemyHomeX` to globals and `obsId/obsKind/obsX/obsY/obsHp` of the first 8 entries to arrays; after `play(game, 3)`, `observe(game, seat)` called before the next tick has `tick`, and after one more tick the program's globals for that tick equal the earlier view's `data` and first 8 `entities`. (b) No entity owned by the enemy appears in the view while `unitVisible`/`buildingVisible` is false for it at match start. (c) Running `observe` between ticks leaves a 200-tick match's final `world` hash equal to one run without it.
- [ ] Run, see them fail to compile.
- [ ] Extract the slot computation in `runDecision` into `proc decisionData(game: Game, player: int32): array[OverlordDataSlot, int32]` (called after `buildSnapshot`), and have `runDecision` set each slot from it in a loop. Implement `observe`: set `activeGame`, `buildSnapshot`, reset the three lazy flags, read all three lazy snapshots, copy, clear `activeGame`.
- [ ] Run the new test and `nim r games/light_vs_dark/tests/tests.nim`; both pass.
- [ ] Commit.

### Task 2: watched seat, view and map in `cogentseats.nim`

**Files:** Modify `games/light_vs_dark/cogentseats.nim`. Test: extend `test_cogent_bot_view.nim`.

**Interfaces — Consumes:** `observe`. **Produces:**

```nim
const MaxViewBytes* = 512 * 1024
proc watchSeat*(seat: int)        ## -1 stops. Raises SeatError as `check` does.
proc watchedSeat*(): int          ## -1 when none.
proc seatView*(seat = -1, mostBytes = MaxViewBytes): JsonNode  ## Pull. -1 means the watched seat. Raises SeatError (failed in history playback; invalid when -1 and none watched).
proc watchedView*(): JsonNode     ## Push. Never raises: {"seat": null}, or {"seat": n, "paused": "history"}, or the view.
proc seatMap*(seat: int): JsonNode ## {"seat","tick","size","passable","explored","visible"}: each grid one string of '0'/'1', row by row.
proc viewLegend*(): string        ## Names for kind, sub (unit and building kinds), state ordinals, from the enums.
```

View JSON: `seat`, `tick`, `data` (object), `fields` (column names of `Observed`), `entities` (rows), `neighbors`, `pings`, `poison_clouds`, `projectiles` (arrays of objects), `mailbox` `{unread, messages: [{from, text}]}`, `cut` when entities were dropped from the end to fit `mostBytes`.

- [ ] Write tests: person's seat `forbidden`; no match `not_found`; `watchedView` is `{"seat": null}` before a watch and after `watchSeats` is given a new `Game`; `seatView(seat, mostBytes = 2000)` has `cut > 0` and `len($view) <= 2000`; a `tellSeat` message shows in `mailbox.messages` and is still pullable by the program; `seatMap` grids have `size*size` characters; a pull in `historyPlayback` is `failed`.
- [ ] Run, fail. Implement. `watchSeats` clears the watch when `match != game` or `not runs(watched)`.
- [ ] Run, pass. Commit.

### Task 3: the UI registry

**Files:** Create `src/polyworld/uielements.nim`. Test: `tests/test_uielements.nim`.

**Interfaces — Produces:**

```nim
type
  UiKind* = enum UiButton = "button", UiText = "text", UiSelect = "select", UiNumber = "slider", UiToggle = "toggle"
  UiElement* = object
    id*, label*, value*: string
    kind*: UiKind
    enabled*: bool
    options*: seq[string]
    minimum*, maximum*, step*: float
  UiOutcome* = object
    applied*: bool
    id*, tag*: string
  UiError* = object of CatchableError
    kind*: string  ## not_found, forbidden, invalid, busy
var uiElementsOn*: bool
proc rollUiElements*()                      ## Once a frame, outside drawing: publishes the frame's list, resolves the queued action.
template uiScope*(prefix: string, body)     ## Ids inside are prefix & "." & id.
template uiHidden*(body)                    ## Controls drawn inside are not recorded and take no action.
proc uiModal*()                             ## Marks everything recorded so far this frame disabled.
proc uiButton*(label: string, enabled = true, id = ""): bool
proc uiText*(id: string, value: var string, enabled = true, label = "")
proc uiSelect*(id: string, value: var string, options: openArray[string], enabled = true, label = "")
proc uiNumber*(id: string, value: var float, minimum, maximum, step: float, enabled = true, label = "")
proc uiToggle*(label: string, value: var bool, enabled = true, id = "")
proc uiElements*(): lent seq[UiElement]     ## The last published frame.
proc queueUiPress*(id, tag: string)         ## Raises UiError.
proc queueUiSet*(id: string, value: JsonNode, tag: string)
proc takeUiOutcomes*(): seq[UiOutcome]
proc uiSlug*(label: string): string         ## "Single Player" -> "single_player".
```

An id is `uiSlug(label)` unless given. An element with an empty id is not recorded. A queued action is applied by the first helper call with its id in the frame after it was queued; if a whole frame passes without one, it is an outcome with `applied: false`.

- [ ] Write tests for: slug; scope; duplicate id keeps the first; press applied next frame once only; missed when not drawn; `forbidden` for disabled and for elements before `uiModal`; `not_found`; `busy` with one queued; `invalid` for a select value outside options, a number out of range or off-type; each `ui_set` kind changes its `var`; `uiHidden`; nothing recorded and every helper returns false / leaves the `var` when `uiElementsOn` is false.
- [ ] Run, fail. Implement. Run, pass. Commit.

### Task 4: instrument the helpers and the LvD screens

**Files:** Modify `src/polyworld/lobbies.nim`, `src/polyworld/menus.nim`, `src/polyworld/replaymenus.nim`, `games/light_vs_dark/homes.nim`, `lobbies.nim`, `frontend.nim`, `graphics.nim`, `ui.nim`.

- [ ] `lobbyButton` gains `id = ""` and ORs `uiButton(text, enabled, id)` into its result. `menuButton` likewise. `lobbyInput`/`menuInput` call `uiText(id, value)`. `lobbySelect` and `lobbyBotSelect` call `uiSelect` (id parameter added; `lobbySelect` converts through `$`). `lobbyNumber` calls `uiNumber(uiSlug(label), ...)` and draws its two buttons inside `uiHidden`. `soundButton`, `checkBox`, `dropDown` and `percentageSlider` uses in `menus.nim` settings and LvD `lobbies.nim` get the matching registry call beside them.
- [ ] `seatPicker` calls `uiModal()` first and draws inside `uiScope("seat_picker")`; "Choose local .bas / .zip..." is inside `uiHidden`. LvD `seatButton` passes `id = "seat_" & $(index+1)`. `drawTeamPicker` calls `uiModal()` and uses `uiScope("team_picker")`.
- [ ] `drawLvdHome`: each entry ORs `uiButton(homeLabel, id = uiSlug(HomeLabels[index]))`, except `LvdPlayMultiplayer`, `LvdOpenSoftmax`, `LvdExitGame`.
- [ ] `frontend.nim`: the `MultiplayerMenu` branch, the online (`LobbyMenu`) path and the rejoin screen draw inside `uiHidden`, except their Back/Cancel. Replay browser: "Import replay" and the folder button inside `uiHidden`; each row's Watch in `uiScope("replay_" & $index)`.
- [ ] `graphics.nim`: where the match-menu shortcut is read (near line 5172), also `uiButton("Open match menu", id = "open_match_menu")` when hidden. Escape-only closes get `uiButton("Back", id = "back")` ORed in.
- [ ] Verify: `nim c` the game with and without `-d:cogent`; `nim r games/light_vs_dark/tests/tests.nim`; other games that import the helpers still compile (`nim check` their main files). Commit.

### Task 5: screens

**Files:** Modify `games/light_vs_dark/cogentchat.nim` (owns `cogentScreen*`), `cogentpanels.nim`, `cogentcontexts.nim`, `frontend.nim`, `graphics.nim`.

- [ ] `cogentScreen` is set every frame to one of: `home`, `name_prompt`, `single_setup`, `multiplayer`, `lobby`, `settings`, `replays`, `softmax`, `rejoining`, `match`, `match_menu`, `match_over`, `replay`. `lvdCogentContext` and `messageContext` read it instead of working out their own.
- [ ] Update `test_cogent_chat`/context tests for the new names. Run. Commit.

### Task 6: registration, pump, guide

**Files:** Modify `games/light_vs_dark/cogentchat.nim`, `cogentguide.md`, `tests/cogent_peer_script.mjs`, `tests/test_cogents.nim`, `games/light_vs_dark/tests/test_cogent_chat.nim`.

- [ ] Register in `registerPlay`: actuator `watch_seat {seat: integer|null}` → `{seat}`; sensor `bot_view` (`aideState(PushMs, watchedView)`, pull `{seat?}`; description ends with `viewLegend()`); sensor `bot_map` (pull `{seat}`). New `registerUi`: sensor `screen` (state + pull, `{screen, previous}`), sensor `ui` (state + pull, `{screen, elements}`), actuators `ui_press {id, tag?}` and `ui_set {id, value, tag?}` answering `{id, queued: true}`. `SeatError` and `UiError` kinds map to AIDE errors as the existing handlers map `SeatError`.
- [ ] `pumpCogent`: set `uiElementsOn = true` once; call `rollUiElements()`; emit `ui_action_applied` / `ui_action_missed` for `takeUiOutcomes()`; on a `cogentScreen` change emit `screen_changed {from, to, tag?}` (tag of the action applied in the last frame) and call `screenSensor.changed()`; call `viewSensor.changed()` and `uiSensor.changed()`.
- [ ] Guide: replace the "cannot pick a seat / cannot start a match" sentences; add two short sections. Add a test that `cogentguide.md` is ≤ 32,768 bytes.
- [ ] Peer script: assert the seven names are registered; `watch_seat` on the match's bot seat then pull `bot_view` has `entities.length > 0` and `data.gold >= 0`; `ui_press {id: "nope"}` is `not_found`.
- [ ] Run `test_cogent_chat`, and `AIDE_SDK=../aide-sdk nim r -d:cogent tests/test_cogents.nim`. Commit.

### Task 7: the flow test and docs

**Files:** Create `games/light_vs_dark/tests/test_cogent_ui.nim` (`-d:cogent`, hidden window). Modify `docs/cogents.md`, `docs/testing.md` if it lists tests.

- [ ] Flow test in the style of `test_cogent_panel_render`: draw the home menu frames; press `single_player`; assert screen `single_setup`; press a seat card, set `seat_picker.bot`, press `seat_picker.add_bot`; assert pinned ids present (`single_player`, `start_game`, `back`, `seat_1`, `seat_picker.add_bot`); a control under the open picker is `forbidden`; pressing `start_game` sets the launch flag. Covers Review Focus 1 and 5.
- [ ] `docs/cogents.md`: table rows, a "The bot's view" section with the query table (every host query: where it is, or why left out), a "The UI" section with how to instrument a control, checks, "Not done yet".
- [ ] Run everything in the Checks list of `docs/cogents.md`. Commit.
