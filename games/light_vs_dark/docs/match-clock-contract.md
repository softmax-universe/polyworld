# LvD match clock and local warning

LvD owns its match duration in the game configuration. The relay distributes
that opaque configuration and checks hashes; it does not parse a duration,
track a countdown, or emit announcements.

AI runs keep the default twenty-minute limit. Player-created lobby games
default to no time limit, represented by `world.maximumTicks = 0`. The lobby
can also select a finite limit. Victory and surrender still end unlimited games.

Every client derives the three-minute warning from its applied simulation tick
and `world.maximumTicks`. Limited matches longer than three minutes produce one
gold
`Match: 3 minutes remain` line when the displayed clock reaches
`world.maximumTicks - 180 * TickRate`. Unlimited matches have no warning.
Players and spectators use the same path,
including offline games. A lagging client displays the warning only after its
own simulation reaches the threshold. Paused frames and reconnection do not
repeat it.

The warning is presentation state. It does not enter command packets, bot
mailboxes, gameplay hashes, or saved replay chat records. Replay and local
history viewers derive it from the same duration and displayed tick. Rewinding
before the threshold removes it; moving forward restores it in chronological
order with recorded chat. The bounded feed can age it out normally without
reintroducing it on every frame. A new game resets the warning.

Full Tab statistics are available to spectators, in replays, and after the
match ends. Live human players see only the roster.

Full statistics show `Time remaining: MM:SS` for limited matches, ceiling-rounded
from nonnegative `world.maximumTicks - world.tick`. Unlimited matches show
`Elapsed: MM:SS (no time limit)`, rounded down from elapsed simulation ticks.
Both clocks and the warning follow simulation time, independently of network
delivery time and wall-clock playback speed.

A saved replay ends at its recorded hash count. Its `game.maximumTicks` is that
playback length, while `world.maximumTicks` retains the original game limit.
Unlimited recordings therefore keep an elapsed clock and no warning, even
though their playback has a finite endpoint.

Unlimited local matches retain at most 128 world snapshots for seeking. Older
snapshots become less frequent while recent ones remain ten seconds apart.
The command recording remains intact, so older history can still be replayed
from the nearest retained snapshot.

Verification:

- `test_match_clock.nim` checks independent client clocks, deduplication,
  replay ordering and seeks, new-game reset, short matches, early completion,
  transcript immutability and feed capacity without a relay.
- `test_match_clock_ui.nim` checks countdown and elapsed boundaries and layout.
- `test_match_clock_render.nim` renders both production clocks at three
  viewport sizes and the local spectator warning feed.
