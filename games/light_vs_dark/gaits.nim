## Presentation-only footfall phases, driven by ground distance rather than time.
import std/math

const MaximumGaitStep = 1.0'f
  ## Ordinary movement covers less than one tile per tick; recovery can teleport.

type Gait* = object
  phase, step: float32

proc advanceGait*(gait: var Gait, distance, stride: float32) =
  ## Commits the last step and retains the new one for position interpolation.
  gait.phase = (gait.phase + gait.step) mod 1.0'f
  gait.step =
    if distance > 0 and distance <= MaximumGaitStep and stride > 0:
      distance / stride
    else:
      0

proc gaitTime*(gait: Gait, duration, alpha: float32): float32 =
  ## Samples the same fraction of the step as the unit's rendered position.
  (gait.phase + gait.step * clamp(alpha, 0.0'f, 1.0'f)) * duration
