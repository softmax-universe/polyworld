## A recording must reproduce the original trial, including spell preparation.
import std/strutils
import ../games/light_vs_dark/tests/trafficfixture
import ../tools/lvd/[balance_rules, battle_catalog]

proc checkTrial(label: string, mirror: int) =
  var last = -1
  let recorded = observeBattle(label, 1, mirror, proc(w: World) =
    doAssert w.tick == last + 1
    last = w.tick.int
  )
  doAssert recorded == observeBattle(label, 1, mirror, nil)
  doAssert last > SpellWindupTicks
  let seconds = parseFloat(recorded.split(',')[15])
  doAssert abs(seconds - last.float / TickRate.float) < 0.006

checkTrial("archers7-soldiers8-u0", 0)
checkTrial("daemon-skeleton-package-u0", 1)
doAssert meets("winA", "A", 1, 0, 10)
doAssert not meets("winA", "draw", 0, 0, 10)
doAssert meets("holdA", "draw", 0, 0, 10)
doAssert not meets("nonLossA", "B", 0, 1, 10)
doAssert meets("surviveA", "timeout", 1, 1, 180)
doAssert not meets("surviveA", "timeout", 1, 1, 179)
doAssert not meets("surviveA", "draw", 0, 0, 180)
