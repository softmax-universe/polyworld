## Soft contact shadows follow the retargeted boots on the street plane.
import gltf, pixie, std/math, vmath
import motion

proc addShadows*(root: Node) =
  let
    clip = root.animations[0]
    shade = newImage(128, 128)
  for y in 0 ..< shade.height:
    for x in 0 ..< shade.width:
      let
        p = vec2(x.float32 - 63.5, y.float32 - 63.5) / 64
        r = dot(p, p)
        alpha = 0.52*exp(-r*11) + 0.34*exp(-r*4)
      shade[x, y] = color(0.062, 0.035, 0.12, alpha).rgbx
  let mesh = Mesh(name: "Contact shadow", primitives: @[Primitive(
    mode: TrianglesMode, material: Material(name: "Shadow", unlit: true,
      doubleSided: true, alphaMode: BlendAlphaMode, baseColor: shade,
      baseColorFactor: color(1, 1, 1, 1)),
    points: @[vec3(-1,0,-1), vec3(1,0,-1), vec3(1,0,1), vec3(-1,0,1)],
    normals: @[vec3(0,1,0), vec3(0,1,0), vec3(0,1,0), vec3(0,1,0)],
    uvs: @[vec2(0,0), vec2(1,0), vec2(1,1), vec2(0,1)],
    indices16: @[0'u16,2,1,0,3,2])])
  for side in ["R_", "L_"]:
    var ankle, toe: Node
    for n in root.walkNodes:
      if n.name == "J_Bip_" & side & "Foot": ankle = n
      if n.name == "J_Bip_" & side & "ToeBase": toe = n
    let
      shadow = Node(name: side & "Shadow", mesh: mesh, visible: true,
        scale: vec3(1), rot: quat(0, 0, 0, 1))
      pos = AnimationChannel(target: shadow, path: AnimTranslation, interpolation: aiLinear)
      size = AnimationChannel(target: shadow, path: AnimScale, interpolation: aiLinear)
    for ms in countup(2600, DurationMs, 10):
      let time = ms.float32 / 1000
      clip.applyClipAt(time)
      root.updateTransforms()
      let
        foot = mix(ankle.mat.pos, toe.mat.pos, 0.42'f)
        ground = inverse(root.mat) * vec3(foot.x, 0.004, foot.z)
        contact = clamp(1.25'f - 4*foot.y, 0.24'f, 1'f)
      pos.times.add time
      pos.valuesVec3.add ground
      size.times.add time
      size.valuesVec3.add vec3(0.49*contact, 1, 0.44*contact)
    shadow.pos = pos.valuesVec3[0]
    shadow.scale = size.valuesVec3[0]
    shadow.basePos = shadow.pos
    shadow.baseRot = shadow.rot
    shadow.baseScale = shadow.scale
    root.nodes.add shadow
    clip.channels.add pos
    clip.channels.add size
  for channel in clip.channels:
    channel.target.rot = channel.target.baseRot
    channel.target.pos = channel.target.basePos
    if channel.path == AnimScale: channel.target.scale = channel.target.baseScale
  root.updateTransforms()
