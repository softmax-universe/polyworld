## The balance fixture retains its off-field town halls for victory bookkeeping.
## Playable tiles are inclusive and mirrored around the center of tile 40.
import fixxy

const
  ArenaCenter* = 40'i32
  ArenaWidth* = 29'i32
  ArenaHeight* = 19'i32
  ArenaMinX* = ArenaCenter - ArenaWidth div 2
  ArenaMaxX* = ArenaCenter + ArenaWidth div 2
  ArenaMinY* = ArenaCenter - ArenaHeight div 2
  ArenaMaxY* = ArenaCenter + ArenaHeight div 2
  FrontDepth* = 5'i32
  # Keep the initial formation independent of how far an army can retreat.
  FormationRanks* = 5

static:
  doAssert ArenaWidth mod 2 == 1 and ArenaHeight mod 2 == 1

proc clampToArena*(post: FixedVec2): FixedVec2 =
  clamp(post, fixedVec2(fixed(ArenaMinX) + FixedHalf, fixed(ArenaMinY) + FixedHalf),
    fixedVec2(fixed(ArenaMaxX) + FixedHalf, fixed(ArenaMaxY) + FixedHalf))

func homeX*(owner: int32, depth = FrontDepth): int32 =
  if owner == 0: ArenaCenter - depth else: ArenaCenter + depth

func attackX*(owner: int32): int32 =
  homeX(owner xor 1, ArenaWidth div 2 - 1)
