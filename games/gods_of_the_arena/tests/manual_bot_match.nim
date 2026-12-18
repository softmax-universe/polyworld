import std/[os,strutils]
import polyworld/cli
import ../[bots,content,maps,replays,sim]
let seed=if paramCount()>0:parseInt(paramStr(1)).int32 else:54'i32
let g=newGame(generateMap(seed),ticks(30),10,false,ReplayData(),drafting=false)
let roster=[IronGuardian,VenomArcher,Stormcaller,FrostWarden,Hexcaster,
  VanguardKnight,Ranger,Arcanist,DruidWarden,Crossbowman]
for i,h in g.world.heroes:
  h.class=roster[i]
  h.refreshHeroStats()
  h.hp=h.maxHp;h.mana=h.maxMana
  echo i," ",h.class," hp=",h.hp
let root=getCurrentDir()/"games/gods_of_the_arena/players"
g.loadBots([BotGroup(path:root/"base.bas",count:5),BotGroup(path:root/"rusher.bas",count:5)])
while not g.world.gameOver and g.world.battleTick<ticks(3600):
  g.tickWorld(proc()=g.runBotDecisions())
  if g.world.tick mod ticks(300)==0:
    echo "time=",g.world.tick*30 div 1000," forts=",g.world.forts[0].hp,"/",g.world.forts[1].hp
  for vm in g.heroVms:
    if vm!=nil and vm.failed:quit(vm.lastError,1)
echo "RESULT finished=",g.world.gameOver," ",g.world.outcome()," seconds=",g.world.battleTick*30 div 1000
for i,h in g.world.heroes:echo i," ",h.class," level=",h.level," xp=",h.totalXp," deaths=",h.deaths

doAssert g.world.gameOver and not g.world.draw,"Bots did not finish within 60 minutes"
doAssert g.world.forts[0].hp<=0 or g.world.forts[1].hp<=0
