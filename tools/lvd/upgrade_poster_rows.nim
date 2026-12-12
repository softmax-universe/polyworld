import std/json
import fixxy
import ../../games/light_vs_dark/[content, passiveresearch]

proc riderSpeed(tier: int32): float =
  ## Returns Rider movement in tiles per game second.
  var levels: array[ResearchKind, int32]
  levels[WindrunnerTraining] = tier
  passiveMoveSpeed(LightPlayer, KnightUnit, levels).toFloat32.float * TickRate.float

proc upgradePosterRows*(source: string): JsonNode =
  ## Combines saved combat results with the equal-size Rider Speed comparison.
  result = parseFile(source)["rows"]
  let rider = unitOf(LightPlayer, KnightUnit)
  for tier in 1'i32 .. researchMaxLevel(WindrunnerTraining):
    let research = researchStats(WindrunnerTraining, tier)
    result.add %*{
      "id": "rider-speed-" & $tier,
      "unit": "Riders",
      "tier": tier,
      "count": 5,
      "opponentCount": 5,
      "unitGold": rider.gold,
      "unitWood": rider.wood,
      "upgrade": researchName(WindrunnerTraining),
      "researchGold": research.gold,
      "researchWood": research.wood,
      "speedBefore": riderSpeed(tier - 1),
      "speedAfter": riderSpeed(tier),
    }
