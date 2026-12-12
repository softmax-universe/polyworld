## Compare an isolated tower variant against a paired baseline cost-analysis CSV.
## BASELINE.csv CANDIDATE.csv; prints Markdown and verifies siege is unchanged.
import std/[os, parsecsv, strutils, strformat, tables]
type Summary = object
  games, wins, losses, timeouts: int
  hp, initialHp: int
const Opponents = ["Soldiers", "Archers", "Riders", "Catapults", "Mages", "Clerics"]
var rows = initTable[string, string]()
var seeds = initTable[string, bool]()
var seen = initTable[string, bool]()
var stats: array[2, Table[string, Summary]]
var matched, siegeChecked: int
proc key(budget, tier, army, tower: string): string =
  [budget, tier, army, tower].join("/")
for variant in 0 .. 1:
  var p: CsvParser
  p.open(paramStr(variant + 1))
  p.readHeaderRow()
  while p.readRow():
    let tower = p.rowEntry("b")
    if tower notin ["GuardTowers", "CannonTowers"]: continue
    if p.rowEntry("tech_a") != p.rowEntry("tech_b"): continue
    let army = p.rowEntry("a")
    let k = key(p.rowEntry("budget"), p.rowEntry("tech_a"), army, tower)
    let game = k & "/" & p.rowEntry("seed") & "/" & p.rowEntry("mirror")
    if variant == 0:
      doAssert game notin rows
      rows[game] = p.row.join(",")
    else:
      doAssert game in rows, "Candidate has no paired baseline"
      doAssert game notin seen
      seen[game] = true
      seeds[p.rowEntry("seed")] = true
      inc matched
      if army == "Catapults":
        doAssert rows[game] == p.row.join(","), "Catapult outcome, duration or damage changed"
        inc siegeChecked
    var s = stats[variant].getOrDefault(k)
    inc s.games
    case p.rowEntry("winner")
    of "B": inc s.wins
    of "A": inc s.losses
    of "timeout": inc s.timeouts
    s.hp += parseInt(p.rowEntry("hp_b"))
    s.initialHp += parseInt(p.rowEntry("count_b")) * (if tower == "GuardTowers": 260 else: 320)
    stats[variant][k] = s
  p.close()
echo &"{matched} paired battles; {seeds.len} seeds × two side assignments."
echo &"{siegeChecked} siege battles verified byte-identical to baseline."
echo "\nEach cell shows **baseline → candidate tower win rate**; T is the number of timeouts."
proc label(s: Summary): string =
  result = $(100.0 * s.wins.float / s.games.float + 0.5).int & "%"
  if s.timeouts > 0: result.add &" ({s.timeouts}T)"
for budget in ["4400", "8800"]:
  echo &"\n### Army purchase budget {budget}\n"
  echo "| Opponent | Guard T0 | Guard T1 | Guard T2 | Cannon T0 | Cannon T1 | Cannon T2 |\n|---|---:|---:|---:|---:|---:|---:|"
  for army in Opponents:
    var row = "| " & army & " |"
    for tower in ["GuardTowers", "CannonTowers"]:
      for tier in ["0", "1", "2"]:
        let k = key(budget, tier, army, tower)
        if k notin stats[1]: row.add " — |"
        else:
          doAssert stats[1][k].games == seeds.len * 2
          doAssert stats[0][k].games == seeds.len * 2
          row.add " " & label(stats[0][k]) & " → " & label(stats[1][k]) & " |"
    echo row
