## OUTPUT from healer_cost_analysis --ratio-target or --target-only.
import std/[os, parsecsv, strutils, strformat, tables]
type Summary = object
  games, wins, losses, timeouts, draws, hp: int
var p: CsvParser
p.open(paramStr(1))
p.readHeaderRow()
var stats = initTable[string, Summary]()
var seen = initTable[string, bool]()
var damage = initTable[int, int]()
var total = 0
proc key(n, mana, policy, tier: string): string = [n, mana, policy, tier].join("/")
while p.readRow():
  let n = parseInt(p.rowEntry("n"))
  doAssert p.rowEntry("trial") == "duel" and p.rowEntry("enemy") == "ArcherUnit"
  doAssert parseInt(p.rowEntry("healers")) * 5 == n
  doAssert parseInt(p.rowEntry("extra")) * 5 == 2 * n
  let tier = parseInt(p.rowEntry("tech"))
  let d = parseInt(p.rowEntry("archer_damage_tenths"))
  if tier in damage: doAssert damage[tier] == d
  damage[tier] = d
  let k = key(p.rowEntry("n"), p.rowEntry("mana"), p.rowEntry("policy"), p.rowEntry("tech"))
  let game = k & "/" & p.rowEntry("seed") & "/" & p.rowEntry("mirror")
  doAssert game notin seen
  seen[game] = true
  var s = stats.getOrDefault(k)
  inc total
  inc s.games
  case p.rowEntry("outcome")
  of "A": inc s.wins
  of "B": inc s.losses
  of "timeout": inc s.timeouts
  of "draw": inc s.draws
  else: doAssert false
  let restored = parseInt(p.rowEntry("healed"))
  if p.rowEntry("policy") == "attack-off": doAssert restored == 0
  s.hp += restored
  stats[k] = s
p.close()
echo &"{total} ratio-target battles. Arrow damage in tenths: {damage.getOrDefault(0)}/{damage.getOrDefault(1)}/{damage.getOrDefault(2)}."
echo "\nCells are mixed-army wins / losses / timeouts / draws. The opponent has seven archers for every five archers + healer."
echo "\n| Archers + healers | Opponent archers | Starting mana | Caster orders | Tech 0 | Tech 1 | Tech 2 | Mean HP restored at tech 2 |\n|---|---:|---:|---|---:|---:|---:|---:|"
var sampleCount = 0
for n in ["5", "10", "20"]:
  for mana in ["85", "255"]:
    for policy in ["attack", "support", "attack-off"]:
      if key(n, mana, policy, "0") notin stats: continue
      var row = &"| {n} + {parseInt(n) div 5} | {parseInt(n) * 7 div 5} | {mana} | {policy} |"
      for tier in ["0", "1", "2"]:
        let s = stats[key(n, mana, policy, tier)]
        if sampleCount == 0: sampleCount = s.games
        doAssert s.games == sampleCount
        row.add &" {s.wins}/{s.losses}/{s.timeouts}/{s.draws} |"
      let s = stats[key(n, mana, policy, "2")]
      row.add &" {s.hp.float / s.games.float:.1f} |"
      echo row
echo &"\n{sampleCount} trials per cell; research and production prerequisites are sunk costs."
