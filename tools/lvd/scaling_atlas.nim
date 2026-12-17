## Single-source headless Light vs Dark mechanics & scaling probe runner.
## Compile:
##   nim c -d:release -d:headless --out:tmp/lvd-scaling-atlas tools/lvd/scaling_atlas.nim
## Run:
##   tmp/lvd-scaling-atlas static OUTPUT.json
##   tmp/lvd-scaling-atlas economy OUTPUT.json [--fast]
##   tmp/lvd-scaling-atlas spells OUTPUT.json
##   tmp/lvd-scaling-atlas repair OUTPUT.json [--fast]
##   tmp/lvd-scaling-atlas combat OUTPUT.json [--fast]
##   tmp/lvd-scaling-atlas all OUTPUT.json [--fast]
import
  std/[json, os, strutils],
  mechanics/[combat, economy, repair, rules, spells]

proc protocolDescriptor(suite: string, fast: bool): JsonNode =
  %*{
    "suite": suite,
    "fast": fast,
    "gold_warmup_ticks": GoldWarmupTicks,
    "gold_measurement_ticks": GoldMeasureTicks,
    "wood_depletion_ticks": WoodDepletionTicks,
    "repair_horizon_ticks": RepairHorizonTicks,
    "battle_horizon_ticks": BattleHorizonTicks,
    "summon_lifetime_ticks": 420 * 24
  }

when isMainModule:
  var positional: seq[string]
  var fast = false
  for arg in commandLineParams():
    if arg == "--fast":
      fast = true
    elif not arg.startsWith("--"):
      positional.add arg

  if positional.len < 2:
    quit("Usage: scaling_atlas <static|economy|spells|repair|combat|all> <OUTPUT.json> [--fast]", 1)

  let suite = positional[0]
  let outputPath = positional[1]
  if suite notin ["static", "economy", "spells", "repair", "combat", "all"]:
    quit("Unknown suite: " & suite, 1)

  var payload = exportRulesAndDerived()
  payload["protocol"] = protocolDescriptor(suite, fast)

  var measurements = %*{
    "gold": newJArray(),
    "wood": newJArray(),
    "spells": newJArray(),
    "tower_holds": newJArray(),
    "battles": newJArray()
  }

  if suite in ["economy", "all"]:
    measurements["gold"] = runGoldScaling(fast = fast)
    measurements["wood"] = runWoodScaling(fast = fast)
  if suite in ["spells", "all"]:
    measurements["spells"] = runSpellAndRuleProbes()
  if suite in ["repair", "all"]:
    measurements["tower_holds"] = runTowerRepairProbes(fast = fast)
  if suite in ["combat", "all"]:
    measurements["battles"] = runLanchesterAndScalingSweeps(fast = fast)

  payload["measurements"] = measurements
  createDir(outputPath.absolutePath().parentDir)
  writeFile(outputPath, $payload & "\n")
