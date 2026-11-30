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
    check source.contains("run.world.selectedTrainingCount(player, selectedIds, kind)")
    check source.contains("discard performAudibleShortcut(run.world, options.playerSlot - 1,")
    check source.contains("result = world.performShortcut(player, selected, action)")
    check units.contains("unitTooltipTarget(kind, player)")
    check units.contains("sk.drawTrainCosts(")
