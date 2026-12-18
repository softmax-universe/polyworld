# Tower objective economy — gameplay 177

Tower destruction now grants map-derived team gold, reduced team gold on a
deny, and a separate rolled hero last-hit bounty. Previously GotA paid only
75 gold to a directly credited enemy hero and nothing to their teammates.
This is a match-progression feature; no hero, item, map layout or tower combat
stat is changed.

## Authoritative source

Reference: local `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The archive hash was verified. Fresh `scripts/war3map.j` and
`Units/UnitBalance.slk` extracts were compared byte-for-byte with the research
copies. The archive and raw exports remain ignored and untracked.

`LQI`, around line 3250 of the readable script, chooses the following amount
and calls `LRI` for each of the five opposing player seats. It does not divide
the amount among players or impose life, distance or damage-participation tests.

| Tower | Enemy destruction: each opposing player | Allied deny: each opposing player |
| --- | ---: | ---: |
| Outer / tier 1 | 264 | 100 |
| Inner / tier 2 | 312 | 120 |
| Base / tier 3 | 358 | 140 |
| Ancient guard / tier 4 | 405 | 160 |

The death handlers `S0O` and `S3O`, around lines 26690–26955, call `LQI` with
1, 2, 3 or 4 for the corresponding native structures. Either tier-four guard
gets a payout independently. An allied killing owner selects the reduced deny
amount; the receiving side is still the side opposing the destroyed tower.

`LRI` explicitly increments the reliable-gold ledger `EB0` and the player's
wallet. UnitBalance records `e00R/e011/e00S/e019` and
`u00M/u00D/u00N/u00T` all author `bountyplus=98`, `bountydice=2`,
`bountysides=51`: **98 + d51 + d51**, yielding 100–200 gold. This is a two-dice
distribution, not a uniform roll over the whole range. Normal initialization
near line 7840 enables `PLAYER_STATE_GIVES_BOUNTY` for the team owners.

The tower handlers do not add that native last-hit bonus to `EB0`; their
explicit ledger writes are the team grants. GotA therefore keeps the team
award reliable and the native-style last-hit bonus unreliable. This follows
the observed map ledger rather than substituting a later game's gold rules.

For an outer tower killed by a hero, that hero gets 264 plus the 100–200 roll;
each of their other four teammates gets 264. A creep/tower finisher pays all
five players 264 without inventing a player owner for its native bounty.
A deny pays all five opponents 100 and pays the denier no kill reward.

## Integration and limits

- Rewards use the existing deferred-death pipeline and are paid once, even
  with multiple same-tick impacts. Dead and remote team heroes still receive
  the global grant. Generated base guards map to tier four via `guardsGod`.
- GoldMetric, reliable balances and floating reward records update alongside
  wallets. Team grants use a new `TeamObjective` replay cause; the separate
  native-style bounty uses `KillReward`. Both link to the tower's death event.
- The existing seeded GotA RNG rolls two independent 1..51 dice. Historical
  Warcraft RNG sequences and native-versus-script event priority are not
  reproduced. Checkpoint replay preserves the simulator's chosen ordering.
- All instantiated GotA seats represent players, including bots; slot disconnect
  accounting is not ported. Owned summons and illusions need an owner model
  before attributing their native bounty to a particular player.
- Neutral kills also pay the opposing team, matching the non-allied LQI path.
  Neutral navigation orientation is not mistaken for ownership.
- The old 200 structure XP for a direct enemy hero remains provisional. Native
  building XP and barracks/other structure bounties are separate audits; this
  change does not label their existing GotA values as verified reference data.

## Validation

The new tests exercise every tier and guard role on both teams, exact seeded
bounty rolls across 201 seeds, reliable/unreliable allocation, all legal tower
denies, dead/remote recipients, hero/creep/tower/neutral finishers, unchanged
barracks handling, repeated impacts, linked reward events and real deferred
combat with checkpoint resimulation. Existing event fixtures now expect team
recipients and a rolled last-hit reward instead of the flat 75 gold. The replay
container remains version 9; gameplay version advances to 177.

Validation passed: tower economy, typed events, reward events, replays, denies,
lanes, gods, attacks, mechanics, backdoor defense, player-kill gold, team-kill
gold, observations and host (14 modules), plus the native GotA client build.
No live Warcraft runtime comparison was performed.

## Gameplay 178 follow-up

[Barracks siege rules](gota-reborn-barracks-siege.md) now replace the old
barracks health, armor, regeneration and bounty. Native structure XP remains
separate from these objective-economy ports.
