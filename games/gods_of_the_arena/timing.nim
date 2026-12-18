## GotA Reborn uses an exact 30 ms simulation step.
const
  TickMilliseconds* = 30'i32
  TickRateNumerator* = 100'i32
  TickRateDenominator* = 3'i32
  TickRate* = 100.0 / 3.0

func ticks*(seconds: SomeInteger): int32 =
  ## Round a duration up to the first simulation boundary at or after it.
  int32((int64(seconds) * 1000 + TickMilliseconds - 1) div TickMilliseconds)

func millisecondsToTicks*(milliseconds: SomeInteger): int32 =
  int32((int64(milliseconds) + TickMilliseconds - 1) div TickMilliseconds)

func wholeSeconds*(count: SomeInteger): int32 =
  int32(int64(count) * TickMilliseconds div 1000)

func remainingSeconds*(count: SomeInteger): int32 =
  # A rounded-up deadline may be less than one tick past a whole second.
  int32((max(0'i64, int64(count)) * TickMilliseconds +
    1000 - TickMilliseconds) div 1000)

func legacyTicks*(count: SomeInteger): int32 =
  ## Convert the existing 24 Hz tuning to the new clock, rounding once.
  int32((int64(count) * 1000 + 24 * TickMilliseconds div 2) div
    (24 * TickMilliseconds))

func legacyStep*(distance: SomeInteger): int32 =
  ## Preserve distance per second from the existing 24 Hz tuning.
  int32((int64(distance) * 24 * TickMilliseconds + 500) div 1000)

func rateDelta*(perSecond, tick: int32): int32 =
  ## Accumulate fractional per-tick amounts without repeated rounding drift.
  let phase = int64(tick mod TickRateNumerator)
  int32(int64(perSecond) * (phase + 1) * TickRateDenominator div TickRateNumerator -
    int64(perSecond) * phase * TickRateDenominator div TickRateNumerator)
