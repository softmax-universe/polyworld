# River rune lifecycle — gameplay 179

Different rune buffs now coexist, expire independently and appear together in
the inventory HUD. Double Power lasts 45 seconds. Renewal restores exactly
3000 HP and 2000 mana over its full 30-second lifetime, with full-resource
cleanup. Actual successive spawns cannot repeat the same type.

## Direct source trace

Reference: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The hash was rechecked, and fresh `AbilityData.slk`, `ItemData.slk`,
`war3map.w3a` and `scripts/war3map.j` extracts match the research copies.
The five active ability IDs below have no binary ability modifications.
Raw archives, data exports, models and art remain ignored and untracked.

| GotA rune | Source item | Active ability | Authored duration | Relevant data |
| --- | --- | --- | ---: | --- |
| Haste | I006 | AIsp | 30 s | DataA1 = 1 |
| Double Power | I00K | AIrr / Aroa | 45 s | DataA1 = 1; separate B01P buff |
| Renewal | I008 | AIsl / AIrg | 30 s | DataA1 = 3000 HP; DataB1 = 2000 mana; B01S |
| Concealment | I00J | AIv1 / AIvi | 45 s | Separate B01Q buff |
| Echoes | I007 | A0GR / AIil | 75 s | 0.35 outgoing multiplier; 3 incoming multiplier |

AIsp uses its own B01R buff. These distinct native buff identities are not a
single mutually exclusive rune state. The pickup script `ILO` around line
16034 does not clear other rune effects; its concealment refresh removes only
that effect's old native buff pair. GotA therefore replaces the old single
`active` field with per-rune timers. Existing base/attribute-only doubling and
maximum-speed behavior remain in use; arbitrary flat item damage is not
newly doubled.

`IYO`/`IJO` around lines 15995–16025 register a repeating 0.1-second check. If
Renewal's native buff is gone, or both actual life and mana equal their maxima,
the remaining helper buffs are removed. GotA polls on the first available
30 ms frame at/after each 100 ms boundary, accounts for fractional health when
checking fullness, and preserves the existing damage-interruption path.
It stops only when both resources are full, not when just one reaches its cap.
The old rounded 67 mana/s behavior could restore 2010 mana and the old expiry
ordering omitted the final healing tick. Both now use the authored lifetime
totals, without inventing a new regen rate.

`IKO`, called for I007, creates the helper with A0GR and issues the illusion
order twice. GotA's existing two temporary fighters now use 35% instead of
one third of their owner's sampled attack damage and retain the authored
75-second lifetime. This is a correction within the existing prototype, not a
complete port of native hero illusions.

## Spawn rules

`P21` around line 13323 draws one of five types, rejects the previous successful
spawn's type, then saves the selected type in Y80. `P31` chooses one of two
sites; on the normal OL=false path, it only spawns if neither site's rectangle
contains a live recognized rune. The opening evaluation and repeating
120-second timer are registered around line 25986. Picking up a rune does not
reset Y80.

GotA keeps its own generated sites and seeded RNG. `lastRuneSpawned` persists
across pickups and blocked checks, participates in snapshots/hashes, and changes
only after successful placement. Selection samples the four eligible types
directly rather than replaying Warcraft rejection draws. An uncollected rune
remains and suppresses another spawn. The first positive battle tick spawns the
opening rune after draft/preparation; checks also run every 120 battle seconds.
Non-battle phases and the preparation boundary at battle time zero do not spawn.
The optional OL=true two-rune mode is outside the normal 5v5 port.

## Integration and limits

- Releasing a second buff does not erase the first. Refreshing a rune resets
  only its own duration. Damage stops Renewal; modeled attack/cast paths break
  Concealment; neither operation erases unrelated buffs. Death clears all active
  rune timers. Stored-flask behavior retains its prior living-time countdown.
- The HUD lists active effects and their own remaining times alongside a stored
  rune. No new player-facing hero, item or ability is added and no new art is
  needed.
- Native casting, buff-dispel eligibility, invisibility fade timing, immunity
  interactions and exact timer/attack event priority have not been compared in
  a live Warcraft runtime. Existing Haste speed/Hex handling and individual
  damage interruption policies remain explicit engine adapters.
- Echoes still uses generic lane-AI fighters with the existing HP/3 abstraction.
  Hero models, player orders, copied attributes/armor, ongoing item/passive
  interactions and full native illusion behavior remain separate work. Its
  sampled attack damage includes GotA's existing owner-damage abstraction.
- Pickup radius, generated site geometry and deterministic RNG are GotA choices.
  River Flask prices, charges and its separate drinking mechanics are not
  rebalanced here.

## Validation

Dedicated tests cover all authored lifetimes, simultaneous buffs, refreshes,
independent expiry, exact final healing/mana ticks, full-resource polling,
partial resource recovery, selective interruption, ordinary/stored pickups,
Echoes count/damage/lifetime, persistent no-repeat spawn history, uncollected
runes, drafted openings, preparation exclusion, death cleanup and deterministic
snapshot replay. Replay gameplay advances to 179; the container stays version 9.

Validation passed: river runes, mechanics, controls, events, replays,
observations, host, preparation, drafts, match timing, extended effects,
attacks, Rime Huntress, Stormbound Knight, Nightveil and Hexcaster (16 modules),
plus the native client build. No rendered multiplayer or live Warcraft
comparison was performed.
