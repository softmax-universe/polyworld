## Verify the unit loop uses authoritative inputs, without replacing tooltips.
import std/[os, strutils, unittest]

suite "LvD training command integration":
  test "faction and queue count come from the current player and selected producer union":
    let source = readFile(currentSourcePath().parentDir / "../ui.nim")
    let start = source.find("    elif action <= TrainSummonShortcut:")
    let finish = source.find("  else:", start)
    let units = source[start ..< finish]
    check units.contains("sk.drawTrainPortrait(")
    check units.contains("teamColors[player]")
    check source.contains("run.world.selectedTrainingCount(player, commandIds, kind)")
    check source.contains("discard performAudibleShortcut(run.world, player, commandIds, action,\n        deferred = shiftQueue)")
    check source.contains("result = world.performShortcut(player, selected, action, deferredTraining)")
    check units.contains("unitTooltipTarget(kind, player)")
    check units.contains("sk.drawTrainCosts(")
