## Compare paired archer balance runs from cost_analysis.
## nim r tools/lvd/compare_archer_costs.nim BASELINE.csv CANDIDATE.csv
import std/[os, parsecsv, strutils, strformat, tables]

type Summary = object
  games, wins, draws, timeouts: int
  seconds: float
const Opponents = ["Soldiers", "Riders", "Catapults", "Mages", "Clerics", "GuardTowers", "CannonTowers"]

proc gameKey(p: var CsvParser): string =
  for field in ["budget", "tech_a", "tech_b", "seed", "mirror", "a", "b"]:
    result.add p.rowEntry(field) & "/"

proc summaryKey(budget, ownTech, enemyTech, enemy: string): string =
  [budget, ownTech, enemyTech, enemy].join("/")

var rows = initTable[string, string]()
var seen = initTable[string, bool]()
var seeds = initTable[string, bool]()
var summaries: array[2, Table[string, Summary]]
var matched, identicalBaseTech: int
var changedBaseTech, unchangedRequiredTier: int
let allowBaseChange = "--allow-base-change" in commandLineParams()
var baselineLabel = "+2"
var candidateLabel = "+1"
var requiredSameTier = ""
for argument in commandLineParams():
  if argument.startsWith("--baseline-label="):
    baselineLabel = argument.split('=', 1)[1]
  elif argument.startsWith("--candidate-label="):
    candidateLabel = argument.split('=', 1)[1]
  elif argument.startsWith("--require-same-tier="):
    requiredSameTier = argument.split('=', 1)[1]
for variant in 0 .. 1:
  var p: CsvParser
  p.open(paramStr(variant + 1))
  p.readHeaderRow()
  while p.readRow():
    let a = p.rowEntry("a")
    let b = p.rowEntry("b")
    if a != "Archers" and b != "Archers": continue
    let k = p.gameKey()
    let row = p.row.join(",")
    if variant == 0:
      doAssert k notin rows, "Duplicate baseline battle"
      rows[k] = row
    else:
      doAssert k in rows, "Candidate battle has no paired baseline"
      doAssert k notin seen, "Duplicate candidate battle"
      seen[k] = true
      inc matched
      seeds[p.rowEntry("seed")] = true
      if p.rowEntry("tech_a") == "0" and p.rowEntry("tech_b") == "0":
        if not allowBaseChange:
          doAssert rows[k] == row, "Base-tech result changed despite no arrow upgrades"
        if rows[k] == row: inc identicalBaseTech
        else: inc changedBaseTech
      if requiredSameTier.len > 0 and p.rowEntry("tech_a") == requiredSameTier and
          p.rowEntry("tech_b") == requiredSameTier:
        doAssert rows[k] == row, "Required unchanged tier has different battle results"
        inc unchangedRequiredTier
    let
      isA = a == "Archers"
      ownTech = p.rowEntry(if isA: "tech_a" else: "tech_b")
      enemyTech = p.rowEntry(if isA: "tech_b" else: "tech_a")
      enemy = if isA: b else: a
      sk = summaryKey(p.rowEntry("budget"), ownTech, enemyTech, enemy)
    var s = summaries[variant].getOrDefault(sk)
    inc s.games
    if p.rowEntry("winner") == (if isA: "A" else: "B"): inc s.wins
    if p.rowEntry("winner") == "draw": inc s.draws
    if p.rowEntry("winner") == "timeout": inc s.timeouts
    s.seconds += parseFloat(p.rowEntry("seconds"))
    summaries[variant][sk] = s
  p.close()
doAssert matched == rows.len, "Candidate is missing baseline archer battles"
echo &"{matched} paired battles; {identicalBaseTech} base-tech outcomes exactly unchanged."
if allowBaseChange: echo &"{changedBaseTech} base-tech records changed."
if requiredSameTier.len > 0: echo &"{unchangedRequiredTier} tier-{requiredSameTier} records verified byte-identical."
if requiredSameTier.len > 0: doAssert unchangedRequiredTier > 0
echo &"\nEach cell shows baseline {baselineLabel} → candidate {candidateLabel} archer win rate. T = timeout count. D = mutual elimination count."

proc label(s: Summary): string =
  result = $(100.0 * s.wins.float / s.games.float + 0.5).int & "%"
  if s.timeouts > 0: result.add &" ({s.timeouts}T)"
  if s.draws > 0: result.add &" ({s.draws}D)"

proc cell(k: string): string =
  for variant in 0 .. 1:
    let s = summaries[variant][k]
    doAssert s.games == seeds.len * 2
    if variant > 0: result.add " → "
    result.add label(s)

for budget in ["4400", "8800"]:
  echo &"\n### {budget} army budget, equal tech\n"
  echo "| Opponent | Tech 0 | Tech 1 | Tech 2 |\n|---|---:|---:|---:|"
  for enemy in Opponents:
    var row = "| " & enemy & " |"
    for tier in ["0", "1", "2"]:
      row.add " " & cell(summaryKey(budget, tier, tier, enemy)) & " |"
    echo row

echo "\n### 8,800 army budget, cross-tech\n"
echo "| Opponent | Archer tech 2 vs enemy tech 0 | Archer tech 0 vs enemy tech 2 |\n|---|---:|---:|"
for enemy in ["Soldiers", "Riders", "Catapults"]:
  echo "| " & enemy & " | " & cell(summaryKey("8800", "2", "0", enemy)) & " | " & cell(summaryKey("8800", "0", "2", enemy)) & " |"
