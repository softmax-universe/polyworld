# Teams and diplomacy

The main **Match Settings** panel has team setup directly below **Max ticks**.
**Diplomacy mode** starts unchecked. Battle Map starts with two fixed teams.
In other layouts, each player initially has a separate team.
Battle Setup groups slots under their team headings, including empty slots.
Each slot keeps its original number when it moves to a different team.

Change the **Teams** slider to split the roster into that many teams. Players
are shuffled into groups whose sizes differ by at most one. Right-click a
player card and choose **Change team** to move that player. Right-clicking the
team badge opens the team picker directly. Changing the slider redistributes
the entire roster again.

Fixed teammates share vision, cannot attack each other, and win together when
the opposing teams are eliminated. Team relationships cannot change during the
match. A one-team setup runs as a sandbox until its time limit.

Enable **Diplomacy mode** to start neutral and negotiate war, peace, and
alliances during play. Turning it off in setup restores the saved fixed-team
assignments. The command-line equivalent is `--diplomacy`.

In multiplayer, the host edits teams and changes take effect automatically.
Team numbers survive empty seats, replay recording, and replay loading.
Players retain separate armies and controls even when they share a team.

## Battle Map

Battle Map is the default for new battles. It is also available under
**Map generation → Layout**. **Add 2 players** adds one slot to each team and
grows the map by one lane. One team starts on the left and the other on the right.
Each horizontal lane has two Town Halls, a nearby mine at each home, four
expansion mines per player, and one contested mine in the middle. The two
closer expansion mines share a separate clearing. The forward mines and
contested mines open onto a wide field with scattered tree and boulder clumps.
Winding roads connect each Town Hall to the nearer expansions in its lane and
in adjacent lanes. From the nearer expansion, a wider road opens onto the
central field. Units can wade across the river. Buildings need dry ground
under their entire footprint. Large, immovable boulders occupy forest tiles
along road edges.

Use `--map-layout battle` for an even number of seats on the command line.
Without explicit team assignments, seats alternate between the two sides.

## Cogent policies

**Allow cogent policies**, under Advanced settings, starts unchecked. When the
room's owner checks it, each player's cogent may steer that player's units
with a policy during the match. Every player is told in the match chat when
a policy starts or stops steering a seat.
