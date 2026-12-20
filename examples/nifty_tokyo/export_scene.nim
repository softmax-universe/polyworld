## Nim JS adapter to the pinned Three.js procedural model and Canvas APIs.
## This is an offline asset conversion, with no browser or GPU required.
import std/jsffi

{.emit: """
import * as T from 'three'
import {createCanvas,loadImage} from '@napi-rs/canvas'
import {writeFileSync,readFileSync} from 'node:fs'
import {zstdDecompressSync} from 'node:zlib'
import {read as readKtx} from 'ktx-parse'
import {loadSurfaces,scuffMap} from './tokyo-platform/src/surface'
import {ageMaps} from './tokyo-platform/src/patina'
import {buildModel,futureModel} from './tokyo-platform/src/model'
import {obstacles} from './tokyo-platform/src/parts'
import {batchScene} from './tokyo-platform/src/batch'
import {pondPlants} from './tokyo-platform/src/pond'
import {riverGrass} from './tokyo-platform/src/rivergrass'
import {passingTrain} from './train'
import {print as ticketPrint,turbulence} from './eclipse'

globalThis.document={createElement:()=>createCanvas(1,1)}
T.ImageLoader.prototype.loadAsync=function(name){return loadImage(this.path+name)}
const source='./tmp/tokyo-platform/public/'
const output='./tmp/tokyo_art/'
const ids=new Map()
const textures=[]
const surfaces={}
const scenes=[]
""".}

proc save(path: cstring, data: JsObject) {.importjs:"writeFileSync(output + #,#)".}
proc view(data: JsObject): JsObject {.importjs:"(a=>Buffer.from(a.buffer,a.byteOffset,a.byteLength))(#)".}
proc floats(n: int): JsObject {.importjs:"new Float32Array(#)".}
proc indices(n: int): JsObject {.importjs:"new Uint32Array(#)".}
proc truth(x: JsObject): bool {.importjs:"Boolean(#)".}
proc jsLen(x: JsObject): int {.importjs:"#.length".}
proc valuesOf(x: JsObject): JsObject {.importjs:"#.array".}
var
  nextPage: int
  ids {.importjs:"ids".}, textures {.importjs:"textures".}, scenes {.importjs:"scenes".}: JsObject
proc newArray(): JsObject {.importjs:"new Array(@)".}
proc store(data: JsObject): int =
  ## All binary streams stay below the virtual pack's per-entry limit.
  const page = 16 * 1024 * 1024
  let bytes = view(data)
  var pos = 0
  result = nextPage
  while pos < bytes.jsLen:
    save(cstring("data" & $nextPage & ".bin"), bytes.subarray(pos, pos + page))
    pos += page
    inc nextPage

proc mapId(tex: JsObject): int =
  if not tex.truth: return -1
  if ids.has(tex).truth: return ids.get(tex).to(int)
  result = textures.jsLen
  discard ids.set(tex,result)
  var data: JsObject
  let desc = newJsObject()
  desc.repeat = tex.wrapS.to(int) == 1000
  if tex.name.truth:
    {.emit: """
    const k=readKtx(readFileSync(source+'textures/'+`tex`.name+'.ktx2'))
    `desc`.w=k.pixelWidth
    `desc`.h=k.pixelHeight
    `desc`.format=({141:'bc5',143:'bc6',146:'bc7'})[k.vkFormat]
    if(!`desc`.format)throw Error("Unsupported KTX "+k.vkFormat)
    `desc`.levels=k.levels.length
    `data`=Buffer.concat(k.levels.map(l=>zstdDecompressSync(l.levelData)))
    """.}
  else:
    let img = tex.image
    desc.w = img.width
    desc.h = img.height
    desc.levels = 1
    if tex.isDataTexture.truth:
      data = img.data
      desc.format = if data.jsLen == img.width.to(int)*img.height.to(int): cstring"r" else: cstring"rgba"
    else:
      data = img.getContext(cstring"2d").getImageData(0,0,img.width,img.height).data
      desc.format = if tex.colorSpace.truth: cstring"srgb" else: cstring"rgba"
      desc.flip = true
  desc.page = store(data)
  discard textures.push(desc)

proc exportMesh(mesh: JsObject): JsObject =
  let
    geo = mesh.geometry
    a = geo.attributes
    m = mesh.material
    n = a.position.count.to(int)
    ni = geo.index.count.to(int)
    instances = if mesh.isInstancedMesh.truth: mesh.count.to(int) else: 1
    vertices = floats(n * 12)
    elements = indices(ni)
  for i in 0..<n:
    let j = i*12
    for k in 0..2:
      vertices[j+k] = a.position.getComponent(i,k)
      vertices[j+3+k] = a.normal.getComponent(i,k)
      vertices[j+8+k] = if a.color.truth: a.color.getComponent(i,k).to(float) else: 1.0
    if a.uv.truth:
      vertices[j+6] = a.uv.getX(i)
      vertices[j+7] = a.uv.getY(i)
    vertices[j+11] = if a.emissiveGain.truth: a.emissiveGain.getX(i).to(float) else: 1.0
  discard elements.set(geo.index.valuesOf)
  result = newJsObject()
  result.vertices = n
  result.elements = ni
  result.vbo = store(vertices)
  result.ibo = store(elements)
  result.instances = instances
  if mesh.isInstancedMesh.truth:
    # The tactile paving uses only translations.
    let offsets = floats(3*instances)
    for i in 0..<instances:
      for k in 0..2: offsets[i*3+k] = mesh.instanceMatrix.valuesOf[16*i+12+k]
    result.offsets = store(offsets)
  result.color = m.color.toArray()
  result.emission = m.emissive.clone().multiplyScalar(m.emissiveIntensity).toArray()
  result.emissionMap = m.emissiveMap.truth
  # The city windows have their own lighting and material atlases.
  if m.emissiveMap.truth and m.emissiveMap != m.map:
    result.lightMap = mapId(m.emissiveMap)
  if m.metalnessMap.truth and m.metalnessMap == m.roughnessMap:
    result.ormMap = mapId(m.metalnessMap)
  result.paintGlow = m.userData.paintEmissive.truth
  result.roughness = m.roughness
  result.metal = m.metalness
  result.opacity = m.opacity
  result.alpha = m.alphaTest
  result.blend = m.transparent
  result.twoSided = m.side.to(int) == 2
  result.bias = m.polygonOffsetUnits
  result.finish = m.userData.finish
  result.organic = m.userData.organic.truth
  result.sway = m.userData.sway.truth
  result.map = mapId(m.map)
  result.normal = mapId(m.normalMap)
  result.strength = m.normalScale.x
  if m.map.truth:
    result.packedRoughness = m.roughnessMap == m.map
    if m.aoMap == m.map: result.ao = m.aoMapIntensity

proc exportScene(group: JsObject) =
  let meshes = newArray()
  for i in 0..<group.children.jsLen:
    discard meshes.push(exportMesh(group.children[i]))
  discard scenes.push(meshes)
  echo "Exported ", meshes.jsLen, " mesh batches"

{.emit: """
const weather = await ageMaps(loadSurfaces(async name=>{
  const t=new T.Texture()
  t.wrapS=T.RepeatWrapping
  t.name=name
  surfaces[name]=`mapId`(t)
  return t
}))
for (const name of ['sunrise','summer']) {
  const t=new T.Texture()
  t.name=name
  t.wrapS=T.RepeatWrapping
  surfaces[name]=`mapId`(t)
}
for (const key of ['erosion','bank','waves']) surfaces[key]=`mapId`(weather[key])
surfaces.scuffs=`mapId`(scuffMap())
const raw=await buildModel()
`exportScene`(await batchScene(raw))
const ruins=await futureModel(raw)
pondPlants(ruins)
await riverGrass(ruins)
`exportScene`(ruins)
const train=new T.Group()
await passingTrain(train)
`exportScene`(train.children[0])
surfaces.ticket=`mapId`(ticketPrint())
surfaces.eddies=`mapId`(turbulence())
writeFileSync(output+'station.json',JSON.stringify({version:1,scenes,textures,surfaces,obstacles}))
""".}
