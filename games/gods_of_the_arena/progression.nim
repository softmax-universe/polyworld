## Independently implemented normal 6.78c progression, from local map constants.
const
  ProgressionLevelCap* = 25
  # Cumulative XP to reach levels 1..25. Keep authored irregularities intact.
  HeroXpThresholds*: array[ProgressionLevelCap, int] = [
    0, 200, 500, 900, 1400, 2000, 2600, 3200, 4400, 5400, 6000,
    8200, 9000, 10400, 11900, 13500, 15200, 17000, 18900, 20900,
    23000, 25200, 27500, 29900, 32400
  ]

func xpToReachLevel*(level: int): int =
  HeroXpThresholds[clamp(level, 1, ProgressionLevelCap) - 1]

func xpForNextLevel*(level: int): int =
  ## XP still required from the start of the current level; zero at the cap.
  if level < 1 or level >= ProgressionLevelCap: return 0
  HeroXpThresholds[level] - HeroXpThresholds[level - 1]
