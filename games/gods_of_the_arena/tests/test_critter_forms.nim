import gltf, vmath
import polyworld/[characters,metrics]
import ../[critterforms,sim]

let file=critterFile()
var triangles=0
for node in file.root.walkNodes:
  if node.mesh==nil:continue
  for primitive in node.mesh.primitives:
    doAssert primitive.points.len==primitive.normals.len
    doAssert primitive.points.len==primitive.uvs.len
    for i in countup(0,primitive.points.len-1,3):
      let center=(primitive.points[i]+primitive.points[i+1]+primitive.points[i+2])/3
      # The flat normal faces away from this lobe's center.
      var average=vec3(0)
      for point in primitive.points:average+=point
      average/=primitive.points.len.float32
      doAssert dot(primitive.normals[i],center-average)>0
    triangles+=primitive.indices32.len div 3
doAssert triangles>500 and triangles<2000
let model=loadCharacterModel(file,CritterHeight)
doAssert pickCharacter(model,vec3(0,0.4,3),vec3(0,0,-1),vec3(0),0,-1,0)>0
let hero=Hero(hp:100,hexState:HexState(ticks:10))
doAssert hero.critterActive
hero.hp=0
doAssert not hero.critterActive
hero.hp=100;hero.state=Dying
doAssert not hero.critterActive
hero.state=Marching;hero.hexState.ticks=0
doAssert not hero.critterActive
let creep=Footman(hp:100,hexState:HexState(ticks:10))
doAssert creep.critterActive
echo "Critter geometry, winding, picking and lifecycle checks passed"

for rank in 1'i32 .. 4:
  let w=World(tick:10,stats:newCombatStats(1),heroes: @[
    Hero(id:100,hp:100,maxHp:100)],footmen: @[
    Footman(id:1000,hp:100)])
  for id in [100'i32,1000]:w.applyCritterCurse(id,105,rank)
  doAssert w.heroes[0].critterActive and w.footmen[0].critterActive
  let snapshot=w.clone()
  let hash=Game(world:w).stateHash()
  discard critterFile() # Presentation must not consume gameplay RNG/state.
  doAssert Game(world:w).stateHash()==hash
  w.tick=w.heroes[0].hexState.ends
  w.updateHexMechanics()
  doAssert not w.heroes[0].critterActive and not w.footmen[0].critterActive
  w.restore(snapshot)
  doAssert Game(world:w).stateHash()==hash
  w.heroes[0].grove.repelTicks=1
  w.footmen[0].grove.repelTicks=1
  w.updateHexMechanics()
  doAssert not w.heroes[0].critterActive and not w.footmen[0].critterActive

echo "Critter curse expiry, immunity, restore and unchanged hashes passed"
