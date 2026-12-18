# Team-unit hero-kill economy — gameplay 174

Follow-up: [gameplay 196](gota-reborn-hero-kill-xp.md) replaces the flat XP
award with nearby native-plus-script sharing. Unresolved-XP statements below
describe the original gold-only revision.

Kills finished by lane creeps or towers now distribute the hero bounty instead
of silently paying nobody. One recent hero attacker receives individual kill
credit; multiple recent attackers split the bounty; with no recent attacker,
the bounty is shared across the attacking team's seats. First blood and nearby
assist gold follow their separate paths.

## Authority and trace

Authority is the downloaded `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The archive hash was rechecked for this change. Raw extracts remain ignored.
References below name functions in its locally extracted readable script.

- `NC1` records damage-event time, source owner and target owner. `MWO` calls
  it from registered hero damage events. `EG0 = 15`; `NB1` searches backward
  through at most 201 entries and requires age **strictly less than 15 seconds**.
  Non-player damage events also occupy entries. `NW1` counts matching heroes'
  player seats, and `NX1` collects them in team-seat order. Neither uses distance
  nor whether the contributing hero is still alive.
- `T31` obtains that count before assigning the kill. A creep-team finisher with
  exactly one recent player attacker is reassigned to that player's hero before
  individual kill/streak handling. With more than one, the unit retains team
  ownership and `NY1` divides the bounty equally among those recent attackers,
  truncating each share. With zero, `SN1` divides it among active team seats.
- The bounty remains `200 + 9 × victim level + shutdown bonus`, already traced
  in the [player-kill economy port](gota-reborn-hero-kill-economy.md). The victim's
  streak is read before it is cleared; a reassigned individual killer advances
  their streak. Multiple/no-attacker cases award no individual kill.
- `TP1` only claims creep-team first blood if `NW1` is greater than zero. `TR1`
  calls `NY1` with a separate pool of 200 gold. That pool is truncated separately
  from the ordinary bounty. A solo reassigned attacker therefore receives it
  all; three attackers of a level-one victim each receive `209 div 3 + 200 div 3`
  = 135 gold. A no-participant team kill leaves first blood available.
- `T31` calls `T11` before single-attacker reassignment. Nearby assist-gold
  recipients exclude the original killer's owner, which is the creep-team
  owner here. Consequently the reassigned hero can receive both a nearby-gold
  grant and the kill bounty. The existing 1225-range/count table still applies.
- `ND1` uses `N91` for assist announcements. It consumes the newest matching
  damage entry for each recent assisting player other than the credited killer;
  it does not erase every older hit. GotA consumes those entries in its economic
  history as well, so later deaths do not automatically reuse one consumed hit.

## Integration

A bounded chronological history stores 201 hero-damage events, including
non-player hits. It is independent of the older ten-second scoreboard-assist
matrix, which clears when a hero dies. History participates in world snapshots
and authoritative hashes. Native damage-owner IDs are represented by hero IDs;
non-player source IDs still occupy history slots.

Actual finishing damage and death events retain the physical source. A solo
reassigned hero receives the scoreboard kill and advances their streak. Gold
uses reliable balances, GoldMetric, reward effects and linked GoldGained replay
events. Proximity and bounty grants remain distinguishable by event cause even
when their floating reward display is combined. Nonlethal team-unit hits do not
refresh a player's scoreboard damage timestamp through reassignment.

## Explicit adapters and limits

- GotA retains its simultaneous-combat model: eligible collected same-tick
  damage is recorded before deaths resolve, and all reward allocations happen
  after that batch. It evaluates first-blood eligibility from the contribution
  set before assist-entry consumption. Warcraft condition/action scheduling and
  competing native trigger priority have not been verified in a live runtime.
- Every instantiated GotA team hero represents an active seat, including bots
  and dead heroes. This adapts `L0I`/`L3I`'s Warcraft playing-human slot checks;
  connection state does not remove a deterministic simulation seat.
- Lane creeps and towers map to creep-team ownership. Neutral camps are excluded.
  Existing Echoes have no player-owner attribution and are deliberately excluded;
  owned summons, illusions and special proxy killers need their own owner model.
- Native hero-kill XP is still unresolved. This change adds no speculative XP
  for team-unit kills and retains the existing direct-player XP award. The
  native scripted T11 XP plus engine XP must be reconciled separately.
- The existing ten-second assist scoreboard policy is retained. This change
  uses the verified fifteen-second history for kill reassignment and gold; it
  does not claim a full port of native assist announcements or scorekeeping.

## Validation

The dedicated tests exercise both creep and tower finishers, level/shutdown
bounties, individual kill credit, two through five split recipients, separate
pool rounding, no-participant team sharing, preserved first blood, exact time
and history-size boundaries, remote/dead attackers, independent proximity gold,
consumed records, neutral/Echoes exclusions, hashes and snapshot replay. A live
simulation fixture checks collected same-tick contributions and deferred rewards.
All 13 relevant test modules passed: team-kill gold, player-kill gold, reward
events, typed events, replays, denies, gods, attacks, observations, host,
mechanics, boss progression and backdoor defense. The native client build also
passed. Replay gameplay version is 174; the container remains version 9.
