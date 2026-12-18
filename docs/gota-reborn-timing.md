# GotA Reborn simulation clock

GotA Reborn advances one authoritative simulation step every **30 milliseconds**:
100 ticks per 3 seconds, or 33⅓ Hz. This is an exact rational time base, not 33 Hz
or a decimal approximation. Other Polyworld games retain their 24 Hz defaults.

This targets the community-measured Warcraft III unit-update interval. It does
not establish equivalence with every Warcraft III subsystem or JASS timer;
scripted spells must still be checked against the 6.78c reference individually.

## Units and conversion

Positions remain Q16.16 tile coordinates for movement. Combat and replay world
coordinates retain the existing 60,000 units per tile. This change does not
alter the map scale or introduce any DotA code, descriptions, assets or data.

`games/gods_of_the_arena/timing.nim` owns conversions:

- `ticks(seconds)` and `millisecondsToTicks` round deadlines up to whole steps.
- `wholeSeconds` reports elapsed complete seconds.
- `remainingSeconds` formats countdowns allowing for the single rounded deadline
  step, so a configured 10-second countdown starts at 10 rather than 11.
- `legacyTicks` converts existing 24 Hz combat timing to the nearest 30 ms step.
- `legacyStep` scales existing movement/projectile distances by 24 × 0.03.
- `rateDelta` accumulates regeneration without discarding fractional increments.

Existing attack/cast/cooldown periods are therefore quantized within half a new
step; explicit durations use upward rounding within one step. Repeated periods
stored as integer ticks retain their quantized period (for example the default
20-second creep interval becomes 667 ticks = 20.01 seconds). This is not a claim
of frame-exact Warcraft III behavior. Later hero imports should specify their
source durations explicitly rather than reuse the legacy conversion helpers.

## Integration and compatibility

The local player, graphics, headless summary, CLI duration flags, clocks, scores,
telemetry, recording timestamps and multiplayer relay use the new time base.
BASIC exposes fractional `tickRate` and integer `tickMilliseconds = 30`;
structured policies receive the same fields in `match`. Bundled policies use
integer millisecond conversions for deadlines and integer division, avoiding
fixed-point overflow in legacy world-unit arithmetic.

Replays store numerator 100 and denominator 3 and use gameplay version 113 / tape
format 9. Old tapes require their archived client. Room protocol 6 carries an
explicit denominator, defaulting to 1 for other games. Clients and relay must
be rebuilt together; no hosted deployment is performed by this change.

## Verification

`tests/test_timing.nim` in the GotA test directory covers duration boundaries,
100,000-step regeneration, movement/attack conversion, CLI configuration,
rational room encoding, and telemetry rates. The generic relay test verifies
that no tick is issued at 29 ms and one is issued at 30 ms. Existing combat,
clock, BASIC host, networking, replay and recording tests cover integration.

Downloaded reference maps and all extracted third-party content belong only in
ignored `tmp/dota-6.78c/`. They must never be added to commits or pushed.
