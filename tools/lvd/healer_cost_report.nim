## Summarize healer_cost_analysis CSV [and heal-off control CSV] as Markdown.
import std/[os, parsecsv, strutils, strformat, tables]
type Summary = object
  games, wins, losses, timeouts, draws, healed: int
var stats = initTable[string, Summary]()
var seen = initTable[string, bool]()
var total, damagePerTier = 0
proc key(trial, n, h, extra, tier, mana, policy, enemy: string): string =
  [trial, n, h, extra, tier, mana, policy, enemy].join("/")
for path in commandLineParams():
  var p: CsvParser
  p.open(path)
  p.readHeaderRow()
  while p.readRow():
    let k = key(p.rowEntry("trial"), p.rowEntry("n"), p.rowEntry("healers"),
      p.rowEntry("extra"), p.rowEntry("tech"), p.rowEntry("mana"),
      p.rowEntry("policy"), p.rowEntry("enemy"))
    let game = k & "/" & p.rowEntry("seed") & "/" & p.rowEntry("mirror")
    doAssert game notin seen
    seen[game] = true
    let tier = parseInt(p.rowEntry("tech"))
    if tier > 0:
      let bonus = (parseInt(p.rowEntry("archer_damage_tenths")) - 45) div tier
      if damagePerTier != 0: doAssert damagePerTier == bonus
      damagePerTier = bonus
    var s = stats.getOrDefault(k)
    inc total
    inc s.games
    case p.rowEntry("outcome")
    of "A": inc s.wins
    of "B": inc s.losses
    of "timeout": inc s.timeouts
    of "draw": inc s.draws
    else: doAssert false
    let hp = parseInt(p.rowEntry("healed"))
    if p.rowEntry("policy") in ["off", "attack-off", "pure"]: doAssert hp == 0
    s.healed += hp
    stats[k] = s
  p.close()
echo &"{total} battles; archer upgrade bonus {damagePerTier} tenths per tier."
echo "\nCells show **wins/losses/timeouts** for side A. Draws are separate if present. Mean healed HP includes healing to the caster."
proc cell(k: string, expected: int): string =
  let s = stats[k]
  doAssert s.games == expected
  result = &"{s.wins}/{s.losses}/{s.timeouts}"
  if s.draws > 0: result.add &" (+{s.draws} draws)"
proc healed(k: string): string =
  let s = stats[k]
  &"{s.healed.float / s.games.float:.1f}"
for policy in ["support", "attack"]:
  for mana in ["85", "255"]:
    echo &"\n### Direct duels: {policy}, {mana} starting mana\n"
    echo "| Base archers n | Healers | Extra archers bought instead | Tech 0 W/L/T | Tech 1 W/L/T | Tech 2 W/L/T | Mean healed HP at tech 2 |\n|---:|---:|---:|---:|---:|---:|---:|"
    for n in ["8", "16"]:
      for scenario in [("1", "1"), ("1", "2"), ("5", "7"), ("1", "10")]:
        var row = &"| {n} | {scenario[0]} | {scenario[1]} |"
        for tier in ["0", "1", "2"]:
          row.add " " & cell(key("duel", n, scenario[0], scenario[1], tier, mana, policy, "ArcherUnit"), 32) & " |"
        row.add " " & healed(key("duel", n, scenario[0], scenario[1], "2", mana, policy, "ArcherUnit")) & " |"
        echo row
if paramCount() > 1:
  echo "\n### Isolate healing: one support healer vs n+2 archers\n"
  echo "| n | Mana | Tech | Auto-heal on W/L/T | Auto-heal off W/L/T |\n|---:|---:|---:|---:|---:|"
  for n in ["8", "16"]:
    for mana in ["85", "255"]:
      for tier in ["0", "1", "2"]:
        echo "| " & [n, mana, tier,
          cell(key("duel", n, "1", "2", tier, mana, "support", "ArcherUnit"), 32),
          cell(key("duel", n, "1", "2", tier, mana, "off", "ArcherUnit"), 32)].join(" | ") & " |"
if paramCount() > 2:
  echo "\n### Isolate healing while attacking: tech 2, n=16\n"
  echo "| Healers | Extra archers instead | Mana | Auto-heal on W/L/T | Auto-heal off W/L/T |\n|---:|---:|---:|---:|---:|"
  for scenario in [("1", "2"), ("5", "7")]:
    for mana in ["85", "255"]:
      echo "| " & [scenario[0], scenario[1], mana,
        cell(key("duel", "16", scenario[0], scenario[1], "2", mana, "attack", "ArcherUnit"), 32),
        cell(key("duel", "16", scenario[0], scenario[1], "2", mana, "attack-off", "ArcherUnit"), 32)].join(" | ") & " |"
echo "\n### Common opponents: tech 2, n=16\n"
echo "| Opponent | Starting mana | 16 archers + support healer | 16 archers + attacking healer | 17 archers | 18 archers | Mean HP healed, support |\n|---|---:|---:|---:|---:|---:|---:|"
for enemy in ["SoldierUnit", "KnightUnit", "CatapultUnit"]:
  for mana in ["85", "255"]:
    var row = &"| {enemy} | {mana} |"
    for policy in ["support", "attack"]:
      row.add " " & cell(key("opponent", "16", "1", "-1", "2", mana, policy, enemy), 16) & " |"
    for extra in ["1", "2"]:
      row.add " " & cell(key("opponent", "16", "0", extra, "2", mana, "pure", enemy), 16) & " |"
    row.add " " & healed(key("opponent", "16", "1", "-1", "2", mana, "support", enemy)) & " |"
    echo row
