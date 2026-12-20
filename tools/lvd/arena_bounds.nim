## The balance fixture retains its off-field town halls for victory bookkeeping.
## Playable tiles are inclusive and mirrored around the center of tile 40.
const
  ArenaCenter* = 40'i32
  ArenaRadius* = 9'i32
  ArenaSide* = 2 * ArenaRadius + 1
  ArenaLow* = ArenaCenter - ArenaRadius
  ArenaHigh* = ArenaCenter + ArenaRadius
  FrontDepth* = 5'i32

func homeX*(owner: int32, depth = FrontDepth): int32 =
  if owner == 0: ArenaCenter - depth else: ArenaCenter + depth

func attackX*(owner: int32): int32 =
  homeX(owner xor 1, ArenaRadius - 1)
