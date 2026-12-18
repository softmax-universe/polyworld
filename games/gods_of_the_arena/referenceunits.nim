## Convert independently verified reference distances to GotA's existing world.
import timing
const
  WarcraftUnitsPerTile* = 128'i32
  ReferenceWorldUnitsPerTile* = 60000'i32

func referenceDistance*(units: SomeInteger): int32 =
  int32(int64(units) * ReferenceWorldUnitsPerTile div WarcraftUnitsPerTile)

func referenceStep*(unitsPerSecond: SomeInteger): int32 =
  const denominator = int64(WarcraftUnitsPerTile) * 1000
  int32((int64(unitsPerSecond) * ReferenceWorldUnitsPerTile * TickMilliseconds +
    denominator div 2) div denominator)
