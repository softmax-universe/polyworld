## Compare arrow research with spending its gold on more unupgraded archers.
## OUTPUT.csv [SEEDS=16]; prints Markdown, all other research remains zero.
import
  std/[os, strutils, strformat],
  polyworld/rngs,
  ../../games/light_vs_dark/tests/trafficfixture,
  cost_analysis

type Outcome = object
  winner: string
  ticks, leftA, leftB: int
  damageA, damageB: int32
proc duel(n, extra, ownTier, enemyTier, seed, mirror: int): Outcome =
  let w = trafficFixture(0, "open").world
  w.rng = initRng(seed.int32)
  var troops: array[2, seq[Unit]]
  for side in 0 .. 1:
    let owner = (side xor mirror).int32
    let count = n + (if side == 1: extra else: 0)
    w.players[owner].researchLevels[KeenflightArrows] = (if side == 0: ownTier else: enemyTier).int32
    for rank in 0 ..< count:
      let lane = (rank mod 7 - min(6, count-1) div 2).int32
      let depth = (rank div 7).int32
      let x = if owner == 0: 28 - depth else: 52 + depth
      let id = w.spawnUnit(owner, ArcherUnit, tile2(x, 40 + lane))
      let u = w.units[w.unitIndex(id)]
      u.body.facing = if owner == 0: FixedZero else: FixedPi
      troops[side].add u
  result.damageA = w.unitStats(mirror.int32, ArcherUnit).piercingTenths
  result.damageB = w.unitStats((1 xor mirror).int32, ArcherUnit).piercingTenths
  w.rebuildVision()
  for side in 0 .. 1:
    for u in troops[side]:
      doAssert w.applyAttackMove(u.owner, u.id, if u.owner == 0: 58 else: 22, 40)
  while not w.over and w.tick < 180 * TickRate:
    w.tickWorld(costMicro)
    result.leftA = 0
    result.leftB = 0
    for u in troops[0]:
      if u.hp > 0: inc result.leftA
    for u in troops[1]:
      if u.hp > 0: inc result.leftB
    if result.leftA == 0 or result.leftB == 0: break
  result.ticks = w.tick.int
  doAssert not w.over or result.leftA == 0 or result.leftB == 0,
    "Economic victory ended an archer research-value duel before force elimination"
  result.winner = if result.leftA == 0 and result.leftB == 0: "draw"
    elif result.leftB == 0: "A" elif result.leftA == 0: "B" else: "timeout"

let output = paramStr(1)
let seeds = if paramCount() >= 2: parseInt(paramStr(2)) else: 16
createDir(output.parentDir)
let f = open(output, fmWrite)
f.writeLine "n,extra,own_tier,enemy_tier,seed,mirror,winner,seconds,left_a,left_b,damage_a,damage_b"
echo "| Base archers | Arrow tiers, researched vs opponent | Extra archers instead | New research cost | Upgraded army wins / losses / timeouts / draws |\n|---:|---|---:|---:|---:|"
var total = 0
for n in [8, 16, 32]:
  for scenario in [(1, 0, 1, 750), (1, 0, 2, 750), (2, 1, 3, 1500), (2, 0, 4, 2250), (2, 0, 5, 2250)]:
    var wins, losses, timeouts, draws: int
    for seed in 1 .. seeds:
      for mirror in 0 .. 1:
        let r = duel(n, scenario[2], scenario[0], scenario[1], seed, mirror)
        f.writeLine &"{n},{scenario[2]},{scenario[0]},{scenario[1]},{seed},{mirror},{r.winner},{r.ticks.float / TickRate.float:.2f},{r.leftA},{r.leftB},{r.damageA},{r.damageB}"
        inc total
        case r.winner
        of "A": inc wins
        of "B": inc losses
        of "timeout": inc timeouts
        else: inc draws
    echo &"| {n} | {scenario[0]} vs {scenario[1]} | {scenario[2]} | {scenario[3]} | {wins}/{losses}/{timeouts}/{draws} |"
    f.flushFile()
f.close()
echo &"\n{total} battles, {seeds * 2} trials per cell. Research advantage is arrows only."
