## BASE_GENERAL.csv BASE_ARCHERS.csv CANDIDATE.csv; baseline arrow data overrides.
import std/[os, parsecsv, strutils, strformat, tables]
type
  Record = object
    budget, ta, tb, a, b, winner: string
    countA, countB, leftA, leftB: int
  Summary = object
    games, wins, timeouts, draws: int
    positiveTrades, netResources: int
proc readRecords(path: string): Table[string, Record] =
  var p: CsvParser
  p.open(path)
  p.readHeaderRow()
  while p.readRow():
    let a = p.rowEntry("a")
    let b = p.rowEntry("b")
    if a != "Riders" and b != "Riders": continue
    var k: string
    for field in ["budget", "tech_a", "tech_b", "seed", "mirror", "a", "b"]:
      k.add p.rowEntry(field) & "/"
    doAssert k notin result
    result[k] = Record(budget: p.rowEntry("budget"), ta: p.rowEntry("tech_a"),
      tb: p.rowEntry("tech_b"), a: a, b: b, winner: p.rowEntry("winner"),
      countA: parseInt(p.rowEntry("count_a")), countB: parseInt(p.rowEntry("count_b")),
      leftA: parseInt(p.rowEntry("left_a")), leftB: parseInt(p.rowEntry("left_b")))
  p.close()
var base = readRecords(paramStr(1))
for k, r in readRecords(paramStr(2)): base[k] = r
let candidate = readRecords(paramStr(3))
var stats: array[2, Table[string, Summary]]
proc key(budget, own, other, enemy: string): string =
  [budget, own, other, enemy].join("/")
proc price(enemy: string): int =
  case enemy
  of "Soldiers": 400
  of "Archers": 500
  of "Riders": 850
  of "Catapults": 1100
  of "Mages": 900
  of "Clerics": 700
  of "GuardTowers": 1400
  of "CannonTowers": 2050
  else: 0
for game, changed in candidate:
  doAssert game in base
  for variant in 0 .. 1:
    let r = if variant == 0: base[game] else: changed
    let ownA = r.a == "Riders"
    let k = key(r.budget, if ownA: r.ta else: r.tb,
      if ownA: r.tb else: r.ta, if ownA: r.b else: r.a)
    var s = stats[variant].getOrDefault(k)
    inc s.games
    if r.winner == (if ownA: "A" else: "B"): inc s.wins
    if r.winner == "timeout": inc s.timeouts
    if r.winner == "draw": inc s.draws
    let delta = if ownA:
      (r.countB - r.leftB) * price(r.b) - (r.countA - r.leftA) * 850
    else:
      (r.countA - r.leftA) * price(r.a) - (r.countB - r.leftB) * 850
    s.netResources += delta
    if delta > 0: inc s.positiveTrades
    stats[variant][k] = s
proc label(s: Summary): string =
  result = $(100.0 * s.wins.float / s.games.float + 0.5).int & "%"
  if s.timeouts > 0: result.add &" ({s.timeouts}T)"
  if s.draws > 0: result.add &" ({s.draws}D)"
proc cell(k: string): string =
  if k notin stats[1]: return "—"
  doAssert stats[0][k].games == stats[1][k].games
  label(stats[0][k]) & " → " & label(stats[1][k])
var samplesPerGroup = 0
for _, s in stats[1]:
  if samplesPerGroup == 0: samplesPerGroup = s.games
  doAssert s.games == samplesPerGroup, "Incomplete or inconsistent matchup samples"
echo &"{candidate.len} paired rider battles. Cells show baseline → candidate rider win rate; T/D counts are timeouts/mutual eliminations."
echo &"{samplesPerGroup} trials per populated cell."
for budget in ["4400", "8800"]:
  echo &"\n### Equal tech, army purchase budget {budget}\n"
  echo "| Opponent | Tech 0 | Tech 1 | Tech 2 |\n|---|---:|---:|---:|"
  for enemy in ["Soldiers", "Archers", "Catapults", "Mages", "Clerics", "GuardTowers", "CannonTowers"]:
    var row = "| " & enemy & " |"
    for tier in ["0", "1", "2"]: row.add " " & cell(key(budget, tier, tier, enemy)) & " |"
    echo row
echo "\n### Cross-tech, army purchase budget 8800\n"
echo "| Opponent | Rider tech 2 vs enemy tech 0 | Rider tech 0 vs enemy tech 2 |\n|---|---:|---:|"
for enemy in ["Soldiers", "Archers", "Catapults"]:
  echo "| " & enemy & " | " & cell(key("8800", "2", "0", enemy)) & " | " & cell(key("8800", "0", "2", enemy)) & " |"
echo "\n### Archer trade value, including timeouts\n"
echo "Net = destroyed archer purchase cost minus lost rider purchase cost; surviving HP and research are excluded."
echo "\n| Budget | Tech | Candidate wins / trials | Timeouts | Positive trades / trials | Mean net resources, baseline → candidate |\n|---:|---:|---:|---:|---:|---:|"
for budget in ["4400", "8800"]:
  for tier in ["0", "1", "2"]:
    let k = key(budget, tier, tier, "Archers")
    if k notin stats[1]: continue
    let a = stats[0][k]
    let b = stats[1][k]
    let oldMean = formatFloat(a.netResources.float / a.games.float, ffDecimal, 0)
    let newMean = formatFloat(b.netResources.float / b.games.float, ffDecimal, 0)
    echo &"| {budget} | {tier} | {b.wins}/{b.games} | {b.timeouts} | {b.positiveTrades}/{b.games} | {oldMean} → {newMean} |"
