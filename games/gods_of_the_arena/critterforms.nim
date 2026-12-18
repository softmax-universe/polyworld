## Original procedural Critter Curse presentation. No reference meshes/textures.
## Generated artwork is dedicated to the public domain under CC0-1.0.
import std/math
import chroma, gltf, pixie, vmath
import sim

const CritterHeight* = 0.85'f32

proc critterActive*[T: Hero | Footman](unit: T): bool =
  unit.hp>0 and unit.state!=Dying and unit.hexState.ticks>0

proc critterFile*(): GltfFile =
  ## A compact, faceted spell-penguin. +Z is forward; feet rest on Y=0.
  let root=Node(name:"Polyworld spell penguin",visible:true,baseVisible:true,
    scale:vec3(1),baseScale:vec3(1),rot:quat(),baseRot:quat())
  let white=newImage(1,1)
  white.fill(rgbx(255,255,255,255))
  proc lobe(name:string,center,radius:Vec3,tint:Color) =
    let primitive=Primitive(mode:TrianglesMode,material:Material(name:name,
      baseColor:white,baseColorFactor:tint,roughnessFactor:1,
      alphaMode:OpaqueAlphaMode))
    proc point(lat,lon:int):Vec3 =
      let a=PI.float32*lat.float32/6
      let b=2*PI.float32*lon.float32/10
      center+vec3(sin(a)*cos(b)*radius.x,cos(a)*radius.y,sin(a)*sin(b)*radius.z)
    proc triangle(a,b,c:Vec3) =
      let crossProduct=cross(b-a,c-a)
      if length(crossProduct)<0.000001'f32:return
      let normal=normalize(crossProduct)
      for p in [a,b,c]:
        primitive.indices32.add primitive.points.len.uint32
        primitive.points.add p
        primitive.normals.add normal
        primitive.uvs.add vec2(0.5)
    for lat in 0 ..< 6:
      for lon in 0 ..< 10:
        let a=point(lat,lon)
        let b=point(lat+1,lon)
        let c=point(lat+1,lon+1)
        let d=point(lat,lon+1)
        # Outward winding for the latitude/longitude ordering above.
        triangle(a,d,c)
        triangle(a,c,b)
    root.nodes.add Node(name:name,visible:true,baseVisible:true,
      scale:vec3(1),baseScale:vec3(1),rot:quat(),baseRot:quat(),
      mesh:Mesh(name:name,primitives: @[primitive]))
  let plum=color(0.34,0.13,0.65,1)
  let violet=color(0.58,0.27,0.85,1)
  let cream=color(0.61,0.95,0.91,1)
  let amber=color(1,0.61,0.12,1)
  lobe("Body",vec3(0,0.48,0),vec3(0.32,0.42,0.26),plum)
  lobe("Head",vec3(0,0.89,0.04),vec3(0.25,0.23,0.23),violet)
  lobe("Breast",vec3(0,0.48,0.22),vec3(0.23,0.32,0.075),cream)
  for side in [-1'f32,1'f32]:
    lobe("Flipper",vec3(side*0.35,0.49,0),vec3(0.09,0.26,0.11),plum)
    lobe("Foot",vec3(side*0.15,0.055,0.10),vec3(0.12,0.055,0.18),amber)
    lobe("Eye white",vec3(side*0.10,0.96,0.235),vec3(0.065,0.075,0.035),color(1,1,1,1))
    lobe("Pupil",vec3(side*0.10,0.96,0.265),vec3(0.029,0.043,0.018),color(0.035,0.025,0.08,1))
  lobe("Beak",vec3(0,0.84,0.29),vec3(0.13,0.07,0.16),amber)
  result=GltfFile(root:root)
