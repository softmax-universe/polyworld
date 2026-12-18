# Player-credited hero-kill gold — gameplay 171

Follow-up: [gameplay 196](gota-reborn-hero-kill-xp.md) replaces the flat XP
award with nearby native-plus-script sharing. Unresolved-XP statements below
describe the original gold-only revision.

The largest directly traceable remaining core economy discrepancy was GotA's
flat 100 gold per hero kill. Normal player-credited hero kills now use the
6.78c map's level bounty, shutdown bonus, first-blood bonus and nearby assist
gold. Heroes, items, creep/tower rewards and match duration are unchanged.

## Direct source trace

The authority is the downloaded map identified in AGENTS.md; its SHA-256 was
rechecked before implementation. T31 initializes PUI to zero, reads the dead
player's consecutive-kill counter P, adds its shutdown table, then adds
`100 + 9 * victim level + 100`. It increments the hostile player killer's P
and clears the victim's P on the hostile path. The ordinary table is:

| Victim streak | Shutdown bonus |
| --- | --- |
| 0–2 | 0 |
| 3/4/5/6/7/8/9 | 75/150/225/300/375/450/525 |
| 10 or more | 600 |

Thus the direct bounty is **200 + 9 × victim level + shutdown bonus**.
TR1, called by the one-shot TP1 enemy-death trigger, supplies another **200**
for first blood on its player-killer branch. These grants update EB0 (reliable
income) and use PPI to credit gold. No modern comeback/net-worth formulas,
kill-stack ability mechanics or later-patch bounties are substituted.

T11 enumerates I61's living enemy heroes around the dying hero within
`1200 + 25` units. T01 counts eligible heroes other than the killer's owner
into F00; TI1 pays each of those other heroes the T21 amount. Recent damage is
not a requirement for this proximity gold, although the separate assist
scoreboard event still follows its existing damage-participation path.

| Nearby recipients other than killer | Gold for each recipient, victim level L |
| --- | --- |
| 1 | 125 + 12L |
| 2 | 40 + 10L |
| 3–5 | 6L |

Example: a level-one victim with no streak pays the killer 209 gold, or 409
with first blood. Two nearby allies each receive 50 gold. A level-ten victim
on a five-kill streak pays 515 gold before any first-blood bonus.

## Integration and limits

The implementation covers ordinary direct hero ownership, including released
projectiles and spells. It uses the existing lethal-hit/reward pipeline,
reliable-gold accounting, floating reward records, GoldMetric and linked replay
events. It snapshots the victim's level/streak before updating the two streaks.
Prevented deaths and relic revival do not award a kill. Denies and self/neutral
kills do not claim this player-kill first blood or award a shutdown bounty.
Enemy lane/tower deaths clear the victim's streak without inventing player
credit. The map's allied/neutral T41 paths preserve the existing streak.

Proximity gold uses GotA's existing same-layer check and pre-combat alive mask
when a collected combat batch is active. This preserves the simulator's
simultaneous-turn model rather than claiming native death-trigger ordering.
Ordinary direct calls check actual current life. The killer receives the
credited bounty even when remote; other recipients must be within range.

Unattributed team-unit kills, SN1/NY1's team/recent-damager redistribution,
owned summons/illusions/proxies, special hero death handling and native trigger
priority remain separate. The first-blood claim currently follows the supported
player-credited path; team-unit first-blood attribution is not newly ported.
Kill-streak announcements and a dedicated streak HUD are not added here.

**Hero-kill XP remains GotA's existing 150 for the killer.** T11 also authors
scripted nearby XP; it must be reconciled with native Warcraft hero-XP awards
before replacing or adding to that pool. This commit ports gold rather than
silently claiming complete kill-economy or whole-match parity.

New `killStreak` and `firstBloodClaimed` state clones/restores with the world
and participates in authoritative hashes. Gameplay 171 rejects older-rule
replays; the replay container stays version 9.

## Validation

New regressions cover levels 1/6/25, every shutdown band and cap, first blood
exactly once, repeated kills, one through five proximity recipients, exact
1225/1226 range boundaries, remote killers, dead/allied exclusions, prevented
deaths, a legal hero deny, lane-unit deaths, reliable balances, reward positions,
independent snapshots, hash sensitivity and deterministic reward replay.

The old event/reward fixtures expected flat 100-gold kills and one recipient;
they now expect the source-derived 409 first-blood grant and the nearby ally's
137 gold at level one. Their XP expectations remain unchanged.

Validation passed: hero-kill gold, reward events, typed events, replays,
buybacks, denies, base policies, controls, observations, host and content
(11 modules), plus the native GotA client build. The downloaded reference
archive and raw extracts remain ignored and untracked.

## Gameplay 174 follow-up

[Team-unit kill attribution and distribution](gota-reborn-team-kill-economy.md)
now covers ordinary lane-creep and tower finishers, recent attackers, team
shares and team-unit first blood. Native hero-kill XP and owned proxies remain
outside this follow-up.
