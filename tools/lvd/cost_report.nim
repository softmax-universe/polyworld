## Summarizes cost_analysis CSV into Markdown and a standalone heatmap report.
import std/[os, parsecsv, strutils, strformat, tables]

type Summary = object
  games, wins, draws, timeouts: int
  seconds: float
const Names = ["Soldiers", "Archers", "Riders", "Catapults", "Mages", "Clerics", "GuardTowers", "CannonTowers"]
var csv: CsvParser
csv.open(paramStr(1))
csv.readHeaderRow()
var stats = initTable[string, Summary]()
var total, timeouts: int
var seeds = initTable[string, bool]()
proc key(budget, ta, tb, a, b: string): string =
  [budget, ta, tb, a, b].join("/")
while csv.readRow():
  inc total
  seeds[csv.rowEntry("seed")] = true
  let winner = csv.rowEntry("winner")
  if winner == "timeout": inc timeouts
  for reverse in [false, true]:
    let
      a = csv.rowEntry(if reverse: "b" else: "a")
      b = csv.rowEntry(if reverse: "a" else: "b")
      ta = csv.rowEntry(if reverse: "tech_b" else: "tech_a")
      tb = csv.rowEntry(if reverse: "tech_a" else: "tech_b")
      k = key(csv.rowEntry("budget"), ta, tb, a, b)
    var s = stats.getOrDefault(k)
    inc s.games
    if winner == (if reverse: "B" else: "A"): inc s.wins
    if winner == "draw": inc s.draws
    if winner == "timeout": inc s.timeouts
    s.seconds += parseFloat(csv.rowEntry("seconds"))
    stats[k] = s
csv.close()
var md = &"# LvD equal-cost combat analysis\n\n{total} battles; {timeouts} timeouts. Engine baseline: `bf66855`.\n\n"
var html = """<!doctype html><meta charset="utf-8"><title>LvD cost analysis</title>
<style>body{font:16px system-ui;background:#101821;color:#e5edf7;max-width:1100px;margin:40px auto;padding:0 24px}table{border-collapse:collapse;width:100%;margin:20px 0 40px}td,th{padding:12px 8px;text-align:center;border:1px solid #344354}th:first-child{text-align:left}h1{font-size:32px}p{line-height:1.6;color:#bbc9d9}small{display:block;color:#bbc9d9;font-size:11px}a{color:#89bbff}</style>
<h1>Light vs Dark · cost analysis</h1>"""
html.add &"<p>{total} battles · {seeds.len} seeds × two side assignments · engine bf66855.<br>Cells show row win rate; hover for draws, timeouts, and mean duration. Empty cells were not tested.</p>"
let methodology = readFile(currentSourcePath().parentDir / "cost_method.md")
md.add methodology & "\n"
html.add "<details><summary>Costs, research and methodology</summary><pre style='white-space:pre-wrap;line-height:1.5'>" & methodology.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;") & "</pre></details>"
proc matrix(budget, ta, tb: string, names: openArray[string]) =
  let title = &"Army budget {budget} · row tech {ta} vs column tech {tb}"
  md.add "## " & title & "\n\n| Row wins | " & names.join(" | ") & " |\n|---|" & repeat("---|", names.len) & "\n"
  html.add "<h2>" & title & "</h2><table><tr><th>Row wins</th>"
  for name in names: html.add "<th>" & name & "</th>"
  html.add "</tr>"
  for a in names:
    md.add "| " & a & " |"
    html.add "<tr><th>" & a & "</th>"
    for b in names:
      let k = key(budget, ta, tb, a, b)
      if k notin stats:
        md.add " — |"
        html.add "<td>—</td>"
      else:
        let s = stats[k]
        doAssert s.games == seeds.len * 2
        let pct = 100.0 * s.wins.float / s.games.float
        let label = $(pct + 0.5).int & "%"
        md.add " " & label & (if s.timeouts > 0: " (" & $s.timeouts & "T)" else: "") & (if s.draws > 0: " (" & $s.draws & "D)" else: "") & " |"
        let hue = int(pct * 1.2)
        html.add &"<td style='background:hsl({hue} 40% 23%)' title='{s.games} battles; {s.draws} mutual eliminations; {s.timeouts} timeouts; mean {s.seconds / s.games.float:.1f}s'>{label}<small>{s.wins}/{s.games}</small></td>"
    md.add "\n"
    html.add "</tr>"
  md.add "\n"
  html.add "</table>"
for budget in ["4400", "8800"]:
  for tier in ["0", "1", "2"]: matrix(budget, tier, tier, Names)
matrix("8800", "2", "0", Names[0..3])
md.add "Win rate counts only complete elimination of the opposing test force. Mutual elimination and timeout are not wins. No tower-vs-tower matches were run.\n"
let stem = paramStr(2)
writeFile(stem & ".md", md)
writeFile(stem & ".html", html)
echo &"Summarized {total} battles ({timeouts} timeouts) to {stem}"
