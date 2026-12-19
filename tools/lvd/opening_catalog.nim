## Remeasure the poster's shortlisted openings and retain the fastest completed
## run for each goal. Prefer a single Town Hall on tied times, like the poster.
import std/[algorithm, json, strutils]

proc openingPlans*(report: JsonNode): JsonNode =
  result = %*{"scenario": report["scenario"], "goals": []}
  for goal in report["goals"]:
    let entry = %*{"id": goal["id"], "title": goal["title"],
      "targets": goal["targets"], "candidates": []}
    for economy in ["oneHall", "twoHalls"]:
      let route = goal{"bestByEconomy", economy, "plan"}
      if route != nil: entry["candidates"].add route
    doAssert entry["candidates"].len > 0
    result["goals"].add entry

proc fastestOpenings*(plans, measured: JsonNode): JsonNode =
  var winners: seq[JsonNode]
  for i in 0 ..< measured["goals"].len:
    let
      goal = measured["goals"][i]
      spec = plans["goals"][i]
      id = goal["id"].getStr
    doAssert id.len > 0 and id.allCharsInSet({'a'..'z', '0'..'9', '-'})
    doAssert goal["id"] == spec["id"]
    var best = -1
    for j in 0 ..< goal["runs"].len:
      let run = goal["runs"][j]
      if run["completed"].getBool and (best < 0 or
          run["ticks"].getInt < goal["runs"][best]["ticks"].getInt):
        best = j
    if best < 0: raise newException(ValueError, "No completed opening for " & id)
    let
      run = goal["runs"][best]
      plan = spec["candidates"][best]
    doAssert run["planId"] == plan["planId"]
    winners.add %*{"id": id, "title": spec["title"], "targets": spec["targets"],
      "candidates": [plan], "run": run}
  winners.sort(proc(a, b: JsonNode): int = cmp(a["run"]["ticks"].getInt, b["run"]["ticks"].getInt))
  result = %*{"scenario": measured["scenario"], "goals": winners}

when isMainModule:
  import std/os, build_order_sim
  if paramCount() != 1: quit("opening_catalog OUTPUT.json", 1)
  let
    plans = openingPlans(parseFile("docs/lvd-balance/build-orders.json"))
    measured = measureBuildOrders(plans)
    winners = fastestOpenings(plans, measured)
  for g in winners["goals"]:
    echo g["title"].getStr, "  ", g["run"]["planId"].getStr, "  ", g["run"]["seconds"], "s"
  writeFile(paramStr(1), $winners)
