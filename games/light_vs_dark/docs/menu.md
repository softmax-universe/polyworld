# Light vs Dark menus and multiplayer

Run `nim c -r games/light_vs_dark/lvd.nim` from the Polyworld root to open the main menu. Explicit `--bot` or `--replay` arguments retain direct match/replay startup; headless builds retain the command-line runner.

The [shared command-line options](../../../docs/command-line.md) apply to LvD. Use
`--player N` for the one-based human slot and `--name Alice` for a display name.
For example, `--player 2 --bot games/light_vs_dark/players/base.bas --record out/match.replay`
starts a two-player match from the repository root and saves its replay.
Repeat `--bot PATH[:N]` (or its
`--bots` alias) to fill additional slots. Replay and bot paths are relative to
the directory from which the game was launched. `--replay PATH` plays a recording.

Native `--server URL` opens Multiplayer and connects; `--room CODE` also joins
that room. A bare `--record PATH` retains the destination for a match started
from the menu. Explicit playback speed, pause, and window-size choices also
survive local menu startup.

The browser's **Replays** menu shows recordings saved in the current browser
profile for this site. **Save replay** in Battle Setup automatically records
completed matches. The same command in the match menu saves the current
recording. Choose **Import replay** or drop a `.replay` file anywhere on the
**Replays** screen to add it to your library. The browser also accepts
gzip-compressed `.replay.gz` files. Use **Watch** to play a compatible recording
or **Download** to keep a copy outside the browser. The library holds up to
40 LvD recordings and 64 MiB of replay data. It removes the oldest recordings
first when it needs space.
Local matches run at 120% of the simulation clock in real time. New multiplayer
rooms use the relay's nearest whole rate, 29 ticks per real second. Pausing
affects the shared match. `--play` and `--speed` control local games and file
replays.
`--headless-tick-rate` and `--llm-mode` belong to headless builds; graphical
clients reject them instead of accepting settings they do not execute.

## Shared versus game-specific code

- `src/polyworld/homes.nim`: centered main menu layout, keyboard navigation, atlas packing, and backdrop drawing.
- `src/polyworld/lobbies.nim`: common lobby layout, buttons, panels, fonts, inputs, seat picker, and readiness indicators.
- `src/polyworld/menus.nim`: persisted display/sound/network preferences and configurable control-binding profiles.
- `src/polyworld/pointers.nim`: shared click-initiated cursor confinement for LvD and GotA.
- `src/polyworld/connections.nim`, `rooms.nim`, `roomclients.nim`: shared transport and room protocol.
- `games/light_vs_dark`: independent-player roster, map preview/settings, diplomacy, controls profile, match lifecycle, and game-owned packet/replay payloads.
- GotA retains its teams, draft, arena presets, map previews, and game commands in its own directory.

Menu art lives in the sibling art checkout at `polyworld_art/themes/lvd/menu/`. The background is a real LvD scene capture; the existing LvD logo is reused, with amethyst/gold variants of the original menu buttons.

## Setup

Battle Setup presents compact player cards stacked in two columns, with vertical scrolling for larger rosters and no Previous/Next paging. Add/remove players, choose human or local BASIC/ZIP policies, fill empty slots, and configure the map and diplomacy. A participant controls at most one human player but can own multiple private bot seats.

Entering solo setup or joining an open multiplayer lobby automatically seats you in the first available slot. You can change seats afterward.

Matches created through solo setup or the multiplayer lobby default to **No
limit**. They end through victory or surrender. The host can set a finite
**Time limit** with the minute controls, or reduce it to **No limit** again.
Direct AI and headless games retain their default 20-minute limit. Explicit
command-line duration choices also remain available in lobby setup.

Multiplayer connects to the **same universal relay as GotA**. Game identity filters room listings; game commands remain opaque to the server. Create a public/private room, assign seats, ready up, then start. Policies stay on their owners' machines.

The main menu and room browser display the gameplay version and network protocol. On Windows, the main menu also shows the build number. For example, `v152.2` is the second numbered Windows build of game version 152. Native and web clients can discover and join each other's rooms when the gameplay version and protocol match and they connect to the same relay. Public room listings refresh automatically.

Map settings, diplomacy, teams and the game name update automatically as the
host edits them. Controls remain usable while an update is being acknowledged;
newer edits are sent next without being overwritten by an older reply. Start Game
uses the acknowledged settings. Invalid values show an error, and rejected
updates restore the server's current settings. Private rooms remain private.

Display, sound, controls and networking preferences are saved as they change.
The Settings panel's Back button only navigates; there is no apply/save step.

Roster capacity is 64, subject to a combined map/roster budget. Validation uses the generator's actual seeded growth before allocating cells: at most 262,144 map cells and 8,388,608 player×map cells. Large configurations report a validation error rather than exhausting browser memory.

The Sound tab uses the same controls as GotA, with preferences saved separately for each game. It controls master, music, effects, and interface volume; Master 0 mutes all audio. CC0 effects cover selections, accepted orders, production, weapons, spells, hits, deaths, and match results. Combat follows current visibility and camera distance, and stays silent while seeking, fast-forwarding, paused, or unfocused.

Settings > Display > Edge scrolling also controls macOS cursor confinement.
Always confines the visible cursor on the first click inside the focused game
window, including menus. Fullscreen only uses the same rule in fullscreen;
Off releases it. Switching apps, resizing, or changing fullscreen releases the
cursor, and another click is required to confine it again. This shares GotA's
implementation, including restoring window drag and resize controls on release.

## Playing

Default matches are **FFA**. All other players start as enemies. Everyone plays
the same faction. Textures and colors distinguish players and have no effect on
gameplay. Idle military units automatically target visible enemies. Attack-move
targets enemies along the route, and explicit attacks chase visible targets
into range. Set `diplomacySettings.neutralStart: true` to start neutral and
negotiate peace or alliances.

Automatic attacks and attack-move prioritize military units, then Workers, then Towers, then other buildings. Units reconsider targets as they fight. Melee units can leave their position to engage a higher-priority enemy in sight. Ranged units prioritize enemies up to 25% beyond their firing range over buildings and move closer to fire. Hold Position limits automatic attacks to targets already in range.

When two enemies rank equally, a unit keeps its current target if possible. For new ties, units and Towers use the match seed and the enemies' relative positions. Changing player slots or training one enemy first gives it no priority.

An attack must reach contact or release before it counts. Stopping, moving
away or switching targets mid-swing cancels that attack. Repeating the same
direct attack order lets it finish. Once a projectile leaves, it keeps flying
and the attacker still has to recover before attacking again.

Archers and Riders start with **Fire on the Move** enabled. During a regular
Move, Archers briefly pause to shoot enemies already in range; Riders strike
nearby enemies without stopping or changing their route. Riders also keep
moving while pursuing and attacking visible troops. Attacks use the normal
weapon cooldown. Press **Q** to toggle it for selected ranged units and Riders;
Hold Fire suppresses automatic attacks.

Workers can fight or attack-move when ordered. Otherwise they flee when hurt, retaining carried
resources. Use military units to protect them while they harvest, build, or repair.

Normal human gameplay has no bottom time scrubber; playback controls remain for replays and spectator viewing. Use Esc for the match menu, pause controls, and Return to menu / Return to lobby—no persistent return button sits on the battlefield. Finished matches automatically display the winner/outcome headline above the Tab-style statistics and history charts.

During live play, Tab shows only the player roster, teams, colors, and your own
seat. Scores, resource totals, combat statistics, and history charts are visible
only to spectators, when watching a replay, or after the match ends. Losing or
surrendering your kingdom does not reveal statistics while others are playing.

The top-left scoreboard appears only while spectating or watching a replay.
It lists each player's gold, wood, food used and capacity, kills, and deaths in
seat order. Food uses the same format as the player HUD, such as `17 / 30`.
Click a player's row to see their view of the battlefield and minimap, including
shared vision from allies. The highlighted row shows whose view is active.
Click another row to switch players, or click the same row again for global view.
Scroll over the panel to reach rows that do not fit on screen. Player-controlled
games hide this panel entirely, including its mouse-input area.

Select workers, then right-click a tree's visible canopy or trunk to harvest wood. Tree picking uses the rendered tree rather than the empty ground behind its canopy. If another worker blocks the chopping position, workers seek a reachable alternative approach or another explored tree, retaining cargo and queued orders. Opposing workers deterministically yield sideways when there is safe passing space, then resume their original work. They never overlap to force through a one-cell corridor.

Workers switching resources keep their load while walking or waiting. They
discard gold when they start chopping and wood when they enter a mine.
To keep the resources, send the worker to deposit first, then Shift-click
the new resource.

Each complete axe swing gathers 5 wood in 1.5 seconds. Clicking the same tree
again leaves the swing alone. Stopping or switching trees loses the unfinished
swing and keeps the wood already gathered.

The selected portrait worker's cargo reads **WOOD n**, **GOLD n**, or **CARGO: EMPTY**. Available building portraits are full color with a bright gold edge; unavailable ones are strongly faded.

Left-click a unit's training portrait to pay for it and add it to the producer's paid queue. Shift-click the portrait or hold Shift with its training hotkey to add an unpaid order. An unpaid portrait has a blue marker and takes its gold and wood when training starts. Paid orders run before unpaid orders. Training can start at the food cap. A finished unit waits at the front of the queue for enough food to leave the building.

Select a production blueprint or unfinished foundation to queue trainees before it opens. Training clicks and hotkeys at an unfinished producer add unpaid orders. The queue carries over to the completed building and can start as soon as its first order receives funding.

With a blueprint or foundation selected, right-click to set its rally point. The rally carries through construction and applies to the first unit trained. Use **Clear rally** to remove it.

New units leave through the nearest free exit toward their rally point. Workers assigned to gather resources head out toward the mine or tree. Without a rally point, units appear on the edge nearest the map center and wait for orders. If every exit is blocked, the finished unit stays in the queue until a tile opens.

Your starting workers appear along the edge of the Town Hall closest to your home mine. Give them a harvest order to start mining.

Turn on **Repeat** at a producer or its blueprint to add a new unpaid order each time a unit from its unpaid queue leaves the building. Right-click a training portrait to remove one unit of that type. Paid orders are refunded. With several buildings selected, waiting units are removed first. The number on each portrait counts waiting units and units currently training.

Hold **Shift** when clicking research or pressing its hotkey to queue it on a blueprint, a foundation or a finished building. Research waits for construction, its turn in the building's queue, and enough gold and wood. The cost is paid when research starts. Right-click a queued research portrait to remove it.

In a network match, F11 opens shared debug tools. The Network tab includes traffic, RTT/jitter/tick graphs, lag/jitter simulation, and live tick-smoothing controls.

Hover over Build or Units buttons for half a second to see their purpose, costs, requirements, timings, and relevant stats. Tooltips stay inside the viewport.

- **Double-click or Ctrl+click** a unit or building to select all of yours of that type in the current view. Hold Shift to add them to your selection.
- **Bars over buildings:** a building at work shows a progress bar under its health: gold for construction and Tower upgrades, cyan while training a unit, violet while researching an upgrade. The selected building's HUD queue uses the same colours.
- **S:** stop selected units and cancel queued work at selected buildings.
- **Right-click:** dismiss a placement preview, leaving an open Build menu open. Otherwise, right-click to move, attack, harvest, or resume an owned unfinished building.
- **A, then left- or right-click:** attack-capable selected units target a clicked hostile unit or attack-move to a world/minimap ground destination. A selected Barracks uses A to train an Archer.
- **Right-drag a curve:** preview individual formation positions, then release to move units into formation. Small drags work as point clicks.
- Battlefield move clicks and formation slots use fractional positions. Nearby units can share a tile when their bodies have clearance. Building placement uses whole tiles.
- **Hold A with right-drag:** attack-move formation, shown in red instead of green.
- **Shift when issuing/releasing an order:** append it after the current order; ordinary replacement orders clear queued waypoints.
- **Escape:** cancel an armed command or formation drag before opening the match menu.

Placing a building marks its site with a ghost that units can walk through. A plain click pays for the green ghost immediately. Shift-click adds a blue, unpaid ghost to the Worker's orders, even if you have no gold or wood. The Worker carries out orders in sequence, including moves and harvests between buildings. An unpaid ghost is charged when its Worker reaches the site and construction can start.

Each Worker and each production building has its own queue. Funding takes turns among yours, so a Town Hall can train Workers while another Worker builds your base. Each queue keeps its own order. The rotation skips Workers who are traveling or building and producers occupied by another trainee. If the next ready order is short of gold or wood, other unpaid orders can use resources beyond what that order needs. For example, a Town Hall can use spare gold while a Worker waits for wood.

Once the site is paid for and the Worker is beside or inside its clear footprint, the foundation appears. The Worker provides sight throughout construction. The building starts providing its own sight when complete.

Even 1 HP of enemy damage to a foundation forces the Worker outside. Construction pauses for **2.5 seconds** after the last damaging hit. The Worker resumes automatically unless you give it another order. A replacement Worker has to wait out the same pause.

You can place or queue a ghost in fog. If you or an ally with shared vision spots an enemy unit or building overlapping the site, that ghost disappears and the Worker keeps its other orders. An enemy that passes through unseen leaves the plan in place.

Stop the Worker to discard its plans. Dropping a paid plan before the foundation appears returns its full cost. Once there is a foundation, interrupting the Worker pauses construction. Right-click the unfinished building with another Worker to resume it. A Worker inside the footprint exits onto free perimeter ground when construction finishes or is interrupted.

Per-unit queues hold up to 32 pending orders. Queued harvest hands off after its next resource deposit. Invalid future targets are skipped. Multiplayer clients need matching network protocol versions. Recordings require a viewer that supports their gameplay version.

`?server=wss://HOST/ws` chooses the relay without skipping the main menu. A `room` query additionally opens multiplayer and joins the invitation. Browser pages served over HTTPS require `wss://`.

### Surrender and quit

**Surrender** gives your living units and standing buildings to the
highest-scoring active ally. Equal scores are resolved in seat order.
If you have no remaining ally, your forces join a single hostile team
with all other abandoned forces. They share vision and automatically
attack active players while leaving one another alone. Nobody can command
this team, and it does not count toward victory. A two-team game ends
when the last member of one team surrenders.

**Quit to Main Menu** asks you to confirm surrender and quit. Closing the
desktop game during a match also opens a confirmation. Choosing **Yes** sends
the surrender through the match and waits for it to take effect before leaving.
A connection interruption, browser refresh, or tab closure allows you to rejoin.

### Rejoin after a crash

Restart the game in the same desktop or browser profile. Open **Multiplayer**
and choose **Rejoin match** on the same relay. The game restores your seat and
replays the missed ticks before opening the battlefield. Your orders already
accepted by the relay are included in that history.

The match keeps running while others are connected. If everyone disconnects,
the relay keeps the match available for two minutes. **Leave room** releases your
seat. Rejoining requires a compatible client and relay. Bots hosted
by the crashed client lose their private BASIC VM state.

## Control groups

Press **Ctrl+1–9 or Ctrl+0** to save the current selection to that group.
This replaces its members. Saving an empty selection clears it. Units and
buildings can share a group. Command+Option and Ctrl+Alt also work.

Press **Shift+1–9 or Shift+0** to add the current selection to that group.
Its saved members stay first, and an empty group starts from the selection.

Saved group buttons stack upward beside the bottom-right command panel.
Click a group button or press its number to recall the surviving members.
Double-tap the number to center and zoom the camera on the group. A number
assigned to a building still works inside an open Worker Build menu. Groups
last for the current match. Workers inside mines
remain selected, keep their HUD portraits, and can be recalled with their group.
Their selection persists when they emerge.

## Camera locations

Press **Shift+F1–F8** to save the current camera position and zoom to that
key, then press the key alone to jump back to both. Locations last for the current match
and work for players and spectators. A function key bound under
**Settings → Controls** keeps its binding instead. The debug tools, performance
trace and shading toggle default to **F11**, **F10** and **F12** (**F9** toggles the Softmax panel); saved settings
still on the old F1, F2, F5 and F9 defaults move with them.

## Contextual action keys

Select a Worker and click **Build** or press **B** to open the construction
submenu. Click a building or press its construction key. A plain click
places the order and closes the submenu. Hold **Shift** and click successive
sites to queue the same building several times, even if you cannot yet
afford any of them. The Worker visits them in order. Right-click or
**Esc** drops the placement preview and returns to the submenu; **Back** or a
second **Esc** closes it.
For example, **B, B** places Barracks. Release B between the two presses.
The Worker panel's **Wood** and **Gold** buttons send each selected Worker to
the nearest resource from their own position. Hold **Shift** to queue the order.
With a building selected, press the command key directly to train, research,
or upgrade. **W** trains a Worker at a Town Hall, and **A** trains an Archer
at a Barracks. Clicking an action portrait also executes it directly.

Mixed selected producers show their combined actions; training chooses the
least-loaded eligible producer including pending commands. Unavailable relevant
actions remain faded with prerequisite and cost tooltips.

| Build after B | Key | Train | Key |
|---|---|---|---|
| Town Hall | Q | Worker | W |
| Farm | F | Soldier | H |
| Barracks | B | Archer | A |
| Lumber Mill | W | Warlock | E |
| Tower | T | Rider | X |
| Lizard Den | S | Bomber | Z |
| Sanctum | C | Necrolyte | C |
| Blacksmith | E | | |

Players may build multiple Town Halls. The worker's Town Hall action remains
visible when other Halls exist and is unavailable when resources are insufficient.
Every new Hall must stay outside the five-tile circular exclusion zone centered on each gold mine.

Research keys: **Q** Keenflight Arrows, **D** Tempered Edges,
**F** Runed Plating, **V** Windrunner Training. On an unarmed Tower,
**G** starts the Guard Tower upgrade and **B** starts the Cannon Tower upgrade.

Sanctum selections show both Necrolyte and Warlock training and all spell research.
Select a Necrolyte or Warlock for its three spell cards and mana bar. Click a
spell or press its key directly. Necrolytes use Raise Dead, Dark Vision,
and Flesh Bind; Warlocks use Spiders, Poison Cloud, and Daemon. Summons are created
with mana after research and are not trained at buildings.
Necrolytes start with **Auto Heal: On**. Once Flesh Bind is
researched, they spend mana to heal nearby wounded friendly units. **E** toggles
Auto Heal, and **K** selects a manual Flesh Bind target. The toggle shows On, Off
or Mixed and persists across orders. Turn it off to reserve mana;
manual Flesh Bind remains available. Healing never makes the caster chase a
patient or cancel its current orders. Each unit can receive one heal every
**0.5 seconds**, even when several Necrolytes are nearby.

Necrolytes also start with **Auto Raise: On**. After Raise Dead research, they raise
visible, mature corpses within six tiles, spending **70 mana per skeleton**.
Its separate **T** toggle can reserve mana without disabling manual **H** Raise Dead.
Automatic raising never chases corpses or cancels orders. When both toggles are on,
Auto Heal spends mana first and Auto Raise uses what remains.

Selected catapults show **Hold Fire / Fire at Will** (**F**) and **Attack Ground**
(**G**). Both keys can be rebound in settings.
Hold Fire suppresses automatic attacks while allowing explicit targets.
Attack Ground arms the next ground click; Shift queues it with other orders.
Catapults fire only at range 4–8. Automatic shots wait while owned or allied
units occupy the splash area; explicit targets override that precaution.
Stones already in flight can still hit friendly units entering the impact area.

**Self Preservation** starts on for units faster than a catapult. They dodge
visible friendly or enemy stones when they can clear the splash in time.
Dodging units aim 20% beyond the blast radius to leave room for other units to push past.
A unit on **Hold Position** returns to the spot it was holding after the danger
passes. Turn Self Preservation off to make it stay put through the shot.
Click the **Dodge** shield or press **P** to toggle it for the selected units.
Catapults keep their current orders through incoming fire.

Towers use WC2-style defenses. The base costs 550 gold / 200 wood, takes 15
seconds, has 200 HP and 20 base armor, and needs no technology building.
Select the base Tower to add a weapon with the Guard or Cannon upgrade.
Guard costs an additional 500 gold / 150 wood and takes 30 seconds. It has
286 HP and attacks every two seconds at range 6 with 4 basic / 12 piercing.
Cannon costs an additional 1000 gold / 300 wood and takes 40 seconds. It has
387 HP and attacks every five seconds at range 7 (minimum 2) with 50 basic
damage. Each shot rolls half to full damage after target armor. Cannon splash
deals one third of a separate damage roll against each adjacent hostile target.
Both upgrades retain 20 base armor, plus the usual shield research bonus.
Guard requires a Lumber Mill, and Cannon requires a Blacksmith. Each Tower can
take only one path. Completing Guard adds 86 maximum HP, and completing Cannon
adds 187. Both preserve existing damage. Cancelling an unfinished upgrade
forfeits its cost. Prices and weapon components follow WC2, and LvD rounds
construction and attack timings.

When no selected building uses the key, **G** selects and centers on the next
idle Worker, **R** arms Repair for selected Workers, and **A** arms attack-move.
**S** stops the selection or cancels queued work. **X** cancels an armed command or the selection's
current work. At a building that trains Riders, **X** buys a Rider and
**Shift+X** queues an unpaid Rider.
X also cancels selected owned unfinished sites and refunds their full paid gold
and wood. It never demolishes completed buildings.
Buildings gain health as construction progresses. Damage taken during
construction remains after the building finishes.
Workers have a weak melee attack. Right-click a damaged owned completed building to repair
it, or use the Repair card / R and select the target. Loaded workers deliver
resources first when right-clicking a compatible depot: Town Halls accept both
resources and Lumber Mills accept wood. Use explicit Repair to repair
while keeping cargo. Each repair step restores up to 8 HP for 1 gold and 1 wood.
**Escape** closes Build without issuing an order. Changing selection or
opening chat or a menu also closes it; a right-click order does not.
An invalid action key closes Build without triggering a global action, or
only drops the placement preview when one is showing.

Edit keys under **Settings → Controls → Action Keys**. Each edit captures one
key and saves automatically. **Build** is a separate binding, defaulting to B.
The individual command bindings show only their own key. Town Hall shows Q,
for example, and a Worker places it with **B, Q**. Build can be rebound.
The standalone X cancel key remains fixed.
Worker and producer palettes may reuse keys. Commands for a selected building
take priority over global actions bound to the same key.
Idle Worker and Repair shortcuts are standalone and must remain clear of global controls.
Saved default layouts migrate to these keys; valid custom action keys are kept
with any reassignment explained in Settings. **Reset action keys**
restores defaults. Held keys never repeat commands, and chat/menu input suppresses
gameplay.

Pointer travel below 10 screen pixels is a click; 10 or more is box selection,
independent of HUD scale.

Tap **Backtick** (`` ` ``) with the cursor over the battlefield or minimap to
ping that location for you and your allies. **Alt + left-click** (Option on Mac)
also sends a plain ping. Each tap sends a ping, including rapid taps.

Hold **Backtick** to open the ping wheel. Drag toward **Attack**, **Defend**,
**Warning**, **Fall Back**, **Heart**, or **Broken Heart** and release the key.
The icon appears above the battlefield flare and on the minimap at the original
cursor location. Release in the center or press **Esc** to cancel. The minimap
ring starts large and shrinks into the marker. Pings last four seconds, are saved
in replays, and leave fog and unit orders as they were.

When your units or buildings, or those of an ally, take combat damage, a red
ring automatically pulses on your minimap for four seconds. Nearby hits share
a six-second cooldown; separate battles can alert independently. These local
alerts mark the victim's location without revealing the attacker or changing
orders. Spectator and replay views do not receive automatic attack alerts.

Losing the last Town Hall starts a 15-second simulation-tick defeat grace period,
shown locally as **No Town Hall — defeat in Ns**. Founding a replacement
construction site cancels the warning and deadline. Spectators do not see
another player's countdown.

Daemons retain the grand laurel crown and their owner's color. Skeletons
and spiders use their own procedural summoned forms.

## Browser build

```sh
PATH=/opt/homebrew/bin:$PATH EM_PYTHON=/opt/homebrew/bin/python3 \
  nim c -d:emscripten games/light_vs_dark/lvd.nim
python3 -m http.server 9914 --bind 127.0.0.1 \
  --directory games/light_vs_dark/emscripten
```

Open `http://127.0.0.1:9914/lvd.html?server=ws%3A%2F%2F127.0.0.1%3A9911%2Fws` when the existing relay listens on 9911. Do not run concurrent builds targeting the same `emscripten` directory. Native parallel builds should use separate `--nimcache` paths.

## Regression checks

```sh
nim r games/light_vs_dark/tests/tests.nim
nim r games/light_vs_dark/tests/test_menu_ui.nim
nim r games/light_vs_dark/tests/test_graphics_lifecycle.nim
nim r games/light_vs_dark/tests/test_startup_camera.nim
nim r games/light_vs_dark/tests/test_menu_assets.nim
nim r games/light_vs_dark/tests/test_roster_cards.nim
nim r games/light_vs_dark/tests/test_gameplay_transport.nim
nim r games/light_vs_dark/tests/test_tooltips.nim
nim r games/light_vs_dark/tests/test_tree_orders.nim
nim r games/light_vs_dark/tests/test_order_queue.nim
nim r games/light_vs_dark/tests/test_order_queue_network.nim
nim r -d:headless games/light_vs_dark/tests/test_builder_placement_network.nim
nim r games/light_vs_dark/tests/test_ffa_combat.nim
nim r games/light_vs_dark/tests/test_two_human_combat.nim
# Optional real-socket check against the existing relay; creates a private QA room:
nim r -d:liveHumanCombat games/light_vs_dark/tests/test_two_human_combat.nim
nim r tests/test_attack_orders.nim
nim r tests/test_line_moves.nim
nim r -d:headless tests/test_worker_build.nim
nim r tests/test_shared_homes.nim
nim r tests/test_shared_lobbies.nim
nim r tests/test_control_profiles.nim
python3 tests/test_web_game_packaging.py
```

Graphics/menu-asset checks need the normal dependencies and art checkout. Browser acceptance should exercise main menu → setup → local match → exit, settings, relay connection, room creation/join, readiness, and authoritative tick advancement.
