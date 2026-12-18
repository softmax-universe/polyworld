# Ordinary neutral guards and pulling — gameplay 182

Ordinary camps used a twelve-tile leash, immunity to attacks/spells/controls on
return, and an instant full-health reset on arrival. Retreat now stays part of
combat: ordinary guards remain vulnerable and interruptible, keep their injuries
at home, and use the reference map's much shorter hard guard radius. The boss
keeps its separate existing region-return adapter.

## Reference and inherited engine behavior

The archive matches the SHA-256 in AGENTS.md. Freshly extracted war3mapMisc.txt
and scripts/war3map.j matched the existing extracts byte for byte. The map sets:

| Field | Authored value | Integration |
| --- | --- | --- |
| GuardDistance | 600 Warcraft units | Soft guard boundary equals the hard boundary |
| MaxGuardDistance | 600 Warcraft units | Ordinary member's maximum displacement from its creation/home anchor |
| GuardReturnTime | 3 seconds | Does not extend the hard guard boundary |

600 units converts to 4.6875 terrain tiles at 128 units per tile. The old twelve
was a GotA tile count, not an authored Warcraft distance. The fixed-point
conversion and exact inclusive boundary are tested.

[Blizzard's creep behavior guide](https://classic.battle.net/war3/neutral/creepbasics.shtml)
describes collective camp engagement, rejoining combat when a member is hit,
and eventual retreat despite continued attacks. The inherited guard constants'
meaning is also documented in the [archived MiscGame comments](https://www.hiveworkshop.com/threads/changing-gameplay-constants-for-roc-maps.149065/):
MaxGuardDistance forces retreat independently of attacks. These explain the
engine contract; the numerical overrides above come only from this map.
Neither the old blanket return immunity nor the full heal is retained as a
normal neutral guard rule. The boss's R01/region return behavior is a separate
scripted encounter and is not inferred from ordinary guard constants.

## Gameplay and integration

A member crossing its own 600-unit home boundary sends its camp home. A target
standing outside that circle does not by itself force an inside guard to reset:
the guard may pursue until it crosses its own boundary. Attacks during retreat
still land outside the boundary, but do not cancel that forced return. Inside
the guard area, a hit can re-engage the group. The returning movement state is
still exposed to policies through objectReturning; it no longer means immunity.

All former return-immunity checks now distinguish ordinary guards from the
boss: targeted hits, target validation, area spells, damage passives, healing,
controls and dispels use the same policy. Existing explicit spell/category
immunity exceptions still apply. Return initiation preserves ordinary controls;
stuns and roots can delay movement home. Home arrival preserves HP and the
fractional damage remainder, and emits no full-reset healing event. Returning
creeps can die and pay their existing camp rewards normally.

The generated navigation adapter considers arrival within half a tile plus the
actor's collision radius. The previous half-tile-only threshold could leave a
crowded actor permanently returning just outside that threshold. Both movement
and arrival detection use the same tolerance. The boss tolerance is unchanged.

## Explicit adapters and limits

GotA still shares engagement/return state across each seeded camp. A return hit
is allowed to re-engage when both victim and aggressor are within the victim's
home guard radius; this is the guard-area admission adapter, not a claim about
measured Warcraft event ordering at a boundary. Native individual guard timers,
acquisition/vision profiles and exact camp-assistance ordering are not newly
reproduced. The existing three-second lost-visibility timeout is retained as an
adapter; it is not identified with the native no-hit GuardReturnTime timer.

At gameplay 182, ordinary neutral species, regeneration, abilities and bounties
remained generic-tier adapters. [Gameplay 186](gota-reborn-small-camps.md) adds
ten small-camp physical profiles, native regeneration and bounty dice. [Gameplay 187](gota-reborn-large-camps.md) adds medium/large physical profiles
and lets returning ordinary guards exchange their original formation slots
to avoid corridor jams. Creature spell kits remain separate work. The guard change
removed the invented full reset.
Boss leash/immunity/full-reset policy remains pending its own region audit.
Seed generation, camp spawn blocking, stacking deadlines and placement remain.
No new persistent fields are needed. Gameplay 182 rejects older-rule replays;
container version 9 is unchanged. Reference files remain ignored and untracked.

## Validation

The new regressions cover ordinary/boss separation, the exact radius and both
sides of return-hit boundaries, hostile/targeted eligibility, attacks, actual
spell impacts, controls, death during retreat, home arrival with fractional
injury, absence of reset healing, and snapshot/hash repeatability. Existing camp
regressions now expect vulnerable returns, preserved controls and preserved
health, and cover real outward travel, return navigation and policy queries.
All 27 relevant modules pass: the new guard suite, camps, boss combat and
progression, extended effects, attacks, events, reward events, replays,
observations, host/policy queries, mechanics, and all fifteen hero spell suites.
The native client also builds.
