## Prepare poster scenarios and export checked, offline-friendly playback data.
## The page and generated media belong under tmp/. See battle_clips.md.
import std/[json, os, sets, strutils, tables]
import ../../games/light_vs_dark/[content, versions]
import arena_bounds, upgrade_poster_rows

const
  Docs = "docs/lvd-balance"
  Rules = "tools/lvd/balance_rules.json"

proc supplements(): JsonNode =
  ## Keep these separate from the active manifest so its reports never change.
  result = %*{"cases": []}
  for spec in upgradePosterRows(Docs / "upgrade-matchups.json"):
    let
      id = spec["id"].getStr
      kind = spec["unit"].getStr
      level = spec["tier"].getInt
      count = spec["count"].getInt(spec.getOrDefault("examinedThrough").getInt)
      other = spec["opponentCount"].getInt(count + spec.getOrDefault("extraUnits").getInt)
    var key = ""
    for research in ResearchKind:
      if researchName(research) == spec["upgrade"].getStr: key = $research
    doAssert key.len > 0 and count > 0 and other > 0 and spec["researchWood"].getInt == 0
    let test = %*{
      "id": "study-" & id, "section": "Upgrade study", "rule": "upgrade-break-even",
      "poster": true, "goal": "winA", "upgrade_levels": [0],
      "a": {"kind": kind, "count": count, "levels": {}, "research_gold": spec["researchGold"]},
      "b": {"kind": kind, "count": other, "levels": {}}
    }
    test["a"]["levels"][key] = %level
    test["b"]["levels"][key] = %(level - 1)
    if spec.hasKey("speedBefore"):
      test["speedBefore"] = spec["speedBefore"]
      test["speedAfter"] = spec["speedAfter"]
    result["cases"].add test

func meets*(goal, outcome: string): bool =
  case goal
  of "winA": outcome == "A"
  of "holdA", "nonLossA": outcome != "B"
  else: raise newException(ValueError, "Unknown battle goal " & goal)

proc describeArmy(army: JsonNode, row: Table[string, string], side: string): JsonNode =
  result = copy(army)
  for key in ["gold", "wood"]:
    result[key] = %parseInt(row[key & "_" & side])
  result["cost"] = %parseFloat(row["cost_" & side])
  let levels = army.getOrDefault("levels")
  if levels != nil:
    for key, value in levels:
      if value.getInt > 0:
        result["research"] = %(researchName(parseEnum[ResearchKind](key)) & " " & $value.getInt)
  if army.hasKey("purchases") and army["purchases"].len > 1:
    result["research"] = %"Arrows 2 + armor 2"
  case army.getOrDefault("summon").getStr
  of "SpidersSpell":
    result["deployed"] = %parseInt(row[if side == "a": "spiders_summoned" else: "spiders_summoned_b"])
  of "RaiseDeadSpell": result["deployed"] = %parseInt(row["skeletons_" & side])
  of "DaemonSpell": result["deployed"] = %parseInt(row["daemons_summoned_" & side])
  else: discard

proc tiers*(): JsonNode =
  ## The three tier layouts, not the retired combined poster, define the scope.
  let manifest = parseFile(Rules)
  var rules: Table[string, JsonNode]
  for spec in manifest["cases"]:
    rules[spec["id"].getStr] = spec
  result = %*{"cases": []}
  for tier in parseFile(Docs / "poster-tiers-layout.json"):
    for cell in tier["cases"]:
      let spec = copy(rules[cell["id"].getStr])
      spec["tier"] = tier["tier"]
      result["cases"].add spec

proc openingVideos(root: string): JsonNode =
  let report = parseFile(root / "openings.json")
  result = %*{"scenario": report["scenario"], "goals": []}
  for goal in report["goals"]:
    let
      label = "build-" & goal["id"].getStr
      path = root / "site" / "media" / label
      movie = parseFile(path & ".json")
      run = goal["run"]
    doAssert getFileSize(path & ".mp4") > 0 and getFileSize(path & ".png") > 0
    doAssert run["completed"].getBool and run["finalStateHash"] == movie["state"]
    doAssert run["ticks"] == movie["frames"][^1][0] and movie["frames"][0][0].getInt == 0
    result["goals"].add %*{"id": label, "group": 5, "title": goal["title"],
      "targets": goal["targets"], "events": run["events"], "ticks": run["ticks"],
      "speed": movie["stride"], "fps": movie["fps"], "frames": movie["frames"],
      "halls": run["finalCounts"]["TownHallBuilding"], "completed": run["completed"]}

proc catalog*(root: string): JsonNode =
  let
    manifest = parseFile(Rules)
    extra = supplements()
    seeds = manifest["seeds"].getInt
  doAssert manifest["mirrored_sides"].getBool and manifest["duration_seconds"].getInt == 180
  var
    rows: Table[string, seq[string]]
    header: seq[string]
    specs: OrderedTable[string, JsonNode]
    seen: HashSet[string]
  for file in ["battles.csv", "supplement.csv"]:
    for line in lines(root / file):
      let cells = line.split(',')
      if cells[0] == "rule":
        if header.len > 0: doAssert header == cells
        header = cells
      else:
        doAssert cells.len == header.len
        rows.mgetOrPut(cells[1], @[]).add line
  for rules in [tiers(), extra]:
    for spec in rules["cases"]:
      let key = spec["id"].getStr
      doAssert key notin specs
      specs[key] = spec
  result = %*{"version": ReplayGameVersion, "tickRate": TickRate, "seeds": seeds,
    "arenaWidth": ArenaWidth, "arenaHeight": ArenaHeight,
    "target": manifest["pass_rate"], "cases": []}
  for key, spec in specs:
    let goal = spec["goal"].getStr
    for level in spec["upgrade_levels"]:
      let label = key & "-u" & $level.getInt
      doAssert label notin seen and rows[label].len == seeds * 2
      seen.incl label
      let
        path = root / "site" / "media" / label
        movie = parseFile(path & ".json")
      doAssert getFileSize(path & ".mp4") > 0 and getFileSize(path & ".png") > 0
      doAssert movie{"arenaWidth"}.getInt == ArenaWidth and
        movie{"arenaHeight"}.getInt == ArenaHeight, "Wrong arena for " & label
      var
        trials = newJArray()
        pairs: HashSet[(int, int)]
        item = %*{"id": label, "group": spec.getOrDefault("tier").getInt(4), "section": spec["section"],
          "goal": goal, "formation": spec.getOrDefault("formation").getStr,
          "speed": movie["stride"], "fps": movie["fps"], "frames": movie["frames"]}
      if spec.hasKey("speedBefore"):
        item["speedBefore"] = spec["speedBefore"]
        item["speedAfter"] = spec["speedAfter"]
      for line in rows[label]:
        let cells = line.split(',')
        var data: Table[string, string]
        for i, name in header: data[name] = cells[i]
        let
          seed = parseInt(data["seed"])
          mirror = parseInt(data["mirror"])
          outcome = data["outcome"]
          duration = parseFloat(data["seconds"])
          a = parseInt(data["left_a"])
          b = parseInt(data["left_b"])
        doAssert seed in 1..seeds and mirror in 0..1 and (seed, mirror) notin pairs
        pairs.incl (seed, mirror)
        doAssert outcome in ["A", "B", "draw", "timeout"]
        trials.add %*[seed, mirror, outcome, duration, a, b, meets(goal, outcome)]
        if seed == 1 and mirror == 0:
          doAssert line == movie["row"].getStr, "Stale movie for " & label
          item["a"] = describeArmy(spec["a"], data, "a")
          item["b"] = describeArmy(spec["b"], data, "b")
          item["healed"] = %parseInt(data["healed"])
      item["trials"] = trials
      result["cases"].add item
  result["openings"] = openingVideos(root)

when isMainModule:
  if paramCount() != 2: quit("battle_catalog prepare|export OUTPUT_ROOT", 1)
  let root = paramStr(2)
  case paramStr(1)
  of "prepare":
    createDir(root)
    writeFile(root / "tiers.json", pretty(tiers()))
    writeFile(root / "supplement.json", pretty(supplements()))
  of "export":
    let data = catalog(root)
    writeFile(root / "site" / "battles.js", "window.BATTLES=" & $data & ";\n")
    var visible: HashSet[string]
    for item in data["cases"]: visible.incl item["id"].getStr
    let combined = open(root / "site" / "battles.csv", fmWrite)
    try:
      for file in ["battles.csv", "supplement.csv"]:
        for line in lines(root / file):
          if file == "supplement.csv" and line.startsWith("rule,"): continue
          if line.startsWith("rule,") or line.split(',')[1] in visible:
            combined.writeLine(line)
    finally:
      combined.close()
    echo data["cases"].len, " battles and ", data["openings"]["goals"].len, " openings verified"
  else: quit("Expected prepare or export", 1)
