# Softmax branch notes

This branch (`softmax`) is upstream `main` plus a Softmax sign-in, a chat
panel for the player's cogent, and replay actions for the cogent, in the
Light vs Dark desktop client. It is based on upstream `3dee4661` and changes
no simulation, network protocol or replay code, so it plays and replays the
same games as that commit. Last updated 2026-12-02.

Upstream already connects a player to their cogent (#140): the connection on
the Softmax SDK's Nim client, chat with `/cogent` in the match chat, and a
policy the cogent submits to play the player's seat. This branch keeps all of
that and builds on it. It does not carry a connection of its own any more:
the earlier version of this branch had its own WebSocket and AIDE code, which
upstream's SDK-based `cogents.nim` replaced.

## What the branch adds to upstream

- **Sign-in in the game.** A **Connect with Softmax** button and screen, with
  browser sign-in and a stored credential. Upstream needs `softmax login`
  first; that credential still works here.
- **A chat panel.** A side panel with the whole conversation, on the menu, in
  a match and in a replay, in place of five lines of the match chat feed.
  `/cogent` in the match chat still works and opens the panel.
- **Approvals, stop and activity.** The panel shows an approval the cogent
  waits for (`/approve`, `/deny`), can stop the cogent (`/stop`), and shows
  the tool the cogent is using.
- **Plan and views.** The panel's Plan tab shows the cogent's goals and
  tasks and what it is doing now. Its View tab shows a view the cogent
  writes from the client's own components, with buttons that send a message
  back.
- **Replay actions.** The cogent can download league replays, list the
  library, have a local replay uploaded to its own storage on Softmax, open a
  replay, and drive playback and the camera, and is told when each of these
  is done.
- **League opponents.** The cogent, or the player with `/opponents` and
  `/download`, can download policies entered in the league. The single-player
  setup offers them as bots.
- **A cogent for every account.** An account with no cogent is given one.
- **A conversation that lasts.** The chat is the same one after a restart.

The documentation is with upstream's:

- [docs/cogents.md](docs/cogents.md): build, sign-in, the panel, the policy,
  the files and the checks.
- [docs/cogent-replays.md](docs/cogent-replays.md): the replay actions and
  events.
- [docs/cogent-opponents.md](docs/cogent-opponents.md): downloading league
  policies and playing against them.
- `games/light_vs_dark/cogentguide.md`: what the cogent itself is told.

`docs/designs/connect-with-softmax-2026-11-30.html` is the design of the first
version of the sign-in and panel. Its panel, sign-in and layout sections still
describe the code. Its sections on the WebSocket client, the AIDE messages
and the connection state machine describe code this branch no longer has.

## Build

```sh
# Once: the SDK and a windy with WebSocket subprotocols, beside this checkout.
git clone https://github.com/softmax-universe/aide-sdk.git ../aide-sdk
git -C ../windy worktree add --detach ../windy-protocols 87232f3

WINDY_PATH=../windy-protocols/src \
  nim c -d:cogent -o:build/lvd games/light_vs_dark/lvd.nim && ./build/lvd
games/light_vs_dark/macos/build_app.sh     # unsigned "Light vs Dark.app"
```

`build_app.sh` uses `../windy-protocols` by itself when it is there. A build
without `-d:cogent` is upstream's game: no button, no panel, no SDK needed.

## Changes to upstream's own files

- `src/polyworld/cogents.nim`: `connectCogent` takes an `openId`; `act` and
  `report` for `surface.act` and `surface.event`; approvals, `stop` and
  `activity` from the session record and chat events; the first read of a
  session's history shows the player's earlier lines too.
- `games/light_vs_dark/cogentchat.nim`: holds the account and the panel's
  conversation instead of feeding lines to the match chat. The guide moved to
  `cogentguide.md`.
- `games/light_vs_dark/ui.nim`: `/cogent` messages go to the panel's
  conversation. The context moved to `cogentcontexts.nim` and grew.
- `games/light_vs_dark/homes.nim`: the extra button, in `-d:cogent` builds.
- `games/light_vs_dark/frontend.nim`, `graphics.nim`: the panel hooks
  (`updateCogentPanel` at frame start, `drawCogentPanel` before each `endUi`)
  and the replay hooks (`takeReplayRequest`, `serveCogentReplay`). The
  setup's bot list is a variable that `readOpponents` refills.
- Layout, projection and picking read `window.viewSize` where they read
  `window.size`, so the game never draws under the panel.
- `rtscameras.nim`: no edge pan while the pointer is over the panel.

## Known gaps

- **The replay and opponent actions have not been tried with a hosted
  cogent, a real league replay or softmax.com.** See "Limits" in
  docs/cogent-replays.md and docs/cogent-opponents.md.
- **Only Softmax team members can download other people's policies.**
- **The web build is not checked.** `-d:cogent` is refused for it, so the
  browser client has no panel.
- Fourteen upstream Light vs Dark tests fail on untouched `3dee4661` on this
  machine too, with the dependencies `nimby.lock` names: `test_crowd_flow`,
  `test_defeat_contacts`, `test_diplomacy`, `test_ffa_combat`,
  `test_fixed_teams`, `test_idle_combat_network`, `test_research`,
  `test_resourcepacks`, `test_siege`, `test_siege_network`, `test_sim`,
  `test_two_human_combat`, `test_wood_congestion` and `test_worker_passing`.
  `tests.nim` stops at the first, so run the cogent tests by name.
