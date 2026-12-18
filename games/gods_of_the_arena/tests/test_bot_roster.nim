import std/[os,sets]
import polyworld/cli
import ../[bots,content,maps,replays,sim]

const Root=currentSourcePath().parentDir.parentDir.parentDir.parentDir
const Policies=["base","puller","rusher","black-kite","red-kite","cogas","jev","khors","lane_sustain"]
proc draftGame(name:string,seed=0'i32):Game =
  result=newGame(generateMap(54),ticks(30),10,false,ReplayData())
  result.replayData.config.seed=seed
  result.world.draftOrder= @[0]
  result.world.draftTurn=0
  result.loadBots([BotGroup(path:Root/"games/gods_of_the_arena/players"/(name&".bas"),count:10)])

proc choose(g:Game):HeroClass =
  g.runBotDecisions()
  doAssert not g.heroVms[0].failed,g.heroVms[0].lastError
  doAssert g.world.phase!=Drafting,"Policy failed to pick: " & g.heroVms[0].lastError
  g.world.heroes[0].class

echo "Checking every bundled policy can draft beyond the original ten heroes"
for name in Policies:
  let g=draftGame(name)
  # Reserve the original ten classes in the existing ten player records and
  # reopen the active picker. This isolates roster availability without adding
  # synthetic players beyond the public ten-seat observation capacity.
  for i,h in g.world.heroes:
    h.class=HeroClass(i)
    h.drafted=true
  let picked=g.choose()
  doAssert picked.ord>=IronGuardian.ord,name & " picked " & $picked

for name in ["base","puller","rusher"]:
  doAssert readFile(Root/"games/gods_of_the_arena/players"/(name&".bas"))==
    readFile(Root/"coworld/gota/players"/(name&".bas"))

echo "Checking seeded reference-policy drafts reach every hero"
for name in ["base","puller"]:
  var chosen:HashSet[HeroClass]
  for seed in 0'i32..<HeroClassCount.int32:
    let g=draftGame(name,seed)
    chosen.incl g.choose()
  doAssert chosen.len==HeroClassCount,name & " omits roster entries"
  for seed in [-1'i32,int32.low]:
    discard draftGame(name,seed).choose()

echo "Bot roster checks passed"
