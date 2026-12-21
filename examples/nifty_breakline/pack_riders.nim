## Build Breakline's three riders on the canonical Polyworld Anime rig.
import std/[os,sequtils,strutils], opengl
import polyworld_anime/[libraries, wardrobes, captures, renders]
import atelier, stance, snowgear, sandgear, swimgear

const
  Review = "tmp/livetest/breakline/rider"
  Output = "examples/nifty_breakline/game"

proc dye(hex: string): Pigment =
  let c = parseHex(hex).rgba
  Pigment(enabled: true, rgb: [c.r.int, c.g.int, c.b.int])

proc base(name: string): Node =
  let lib = openLibrary(DefaultLibrary)
  doAssert lib.profile.rigId == "vroid-female-v1-83f548d1df87964d"
  lib.applyOutfit(BasePreset)
  for item in lib.wardrobe():
    if item.slot == HairSlot and item.name == "Sample G": lib.equip(item)
  lib.colors.state[HairColor] = dye("422633")
  lib.colors.state[SkinColor] = dye("F5B892")
  lib.colors.state[EyeColor] = dye("12878A")
  lib.applyParts()
  lib.chooseBody(BodyParams(bodyWeight: 0.12, muscle: 0.70, hipWidth: 0.10))
  lib.face.reset()
  lib.face.update(0)
  result = lib.model.root
  for n in result.walkNodes:
    n.nodes.keepItIf(it.mesh == nil or it.visible)
  result.resetToBase()
  result.activeClips.setLen(0)
  result.animations.keepItIf(it.name == "Idle_Loop")
  result.updateTransforms()
  for n in result.walkNodes:
    if n.mesh == nil: continue
    n.visible = true
    n.baseVisible = true
    if n.name == "Hair_sample_g" and name in ["sand","snow"]:
      n.mesh.primitives.keepItIf(it.material.name != "Accents")
    for p in n.mesh.primitives:
      let m = p.material
      m.normal = nil
      m.hasNormalTexture = false
      m.normalPlaceholder = true
      m.unlit = n.name == "Face"
      let cap = if n.name == "Body" and name != "snow": 2048 else: 1024
      while m.baseColor.width > cap:
        m.baseColor = m.baseColor.minifyBy2()

proc compact(p: Primitive, jointCount: int) =
  ## Source parts share vertex buffers across material slots. Export only the
  ## vertices referenced by this part, after the clothing masks are applied.
  var
    remap = newSeq[int](p.points.len)
    used: seq[int]
    indices: seq[uint16]
  proc emit(i: int) =
    if remap[i] == 0:
      doAssert used.len < 65535
      used.add i
      remap[i] = used.len
      let pos = p.points[i]
      let norm = p.normals[i]
      doAssert length(pos) < 100
      doAssert abs(length(norm) - 1) < 0.01, p.material.name & " normal " & $norm
      let w = p.jointWeights[i]
      doAssert abs(w.x+w.y+w.z+w.w-1) < 0.002
      for id in p.jointIds[i]: doAssert id.int < jointCount
    indices.add uint16(remap[i]-1)
  for i in p.indices16: emit(i.int)
  for i in p.indices32: emit(i.int)
  doAssert indices.len mod 3 == 0
  p.indices16 = indices
  p.indices32.setLen(0)
  template shrink(data: untyped) =
    if data.len > 0:
      data = used.mapIt(data[it])
  shrink(p.points)
  shrink(p.normals)
  shrink(p.uvs)
  shrink(p.colors)
  shrink(p.jointIds)
  shrink(p.jointWeights)
  p.morphTargets.setLen(0)

proc review(path, name: string) =
  var capture = newCapture(ivec2(980,1120))
  defer: capture.close()
  let
    root = readGltfFile(path).root
    toon = newAnimeToon()
  root.useToonMaterials()
  toon.transform = mat4()
  for view in ["front","side","back","angle","idle","ride","chase","tuck","rear"]:
    root.resetToBase()
    let clip = case view
      of "idle","rear": "Idle_Loop"
      of "tuck": "Tuck"
      of "ride","chase": "Carve"
      else: ""
    if clip.len > 0:
      let i = root.animations.findIt(it.name == clip)
      if i < 0: continue
      root.animations[i].applyClipAt(0.5)
    root.updateTransforms()
    let
      size = capture.size
      angle = case view
        of "side": 1.57'f
        of "angle": 0.68'f
        of "back","rear": PI.float32
        of "chase": 2.64'f
        of "ride","tuck": -0.38'f
        else: 0'f
      target = vec3(0,0.88,0)
      eye = target + vec3(sin(angle)*3,0.018,cos(angle)*3)
      h = 0.94'f
      w = h*size.x.float32/size.y.float32
    toon.view = lookAt(eye,target,vec3(0,1,0))
    toon.proj = ortho(-w,w,-h,h,0.01'f,100'f)
    toon.cameraPosition = eye
    capture.beginFrame()
    glEnable(GL_MULTISAMPLE)
    glDepthMask(GL_TRUE)
    glClearColor(0.84,0.90,0.93,1)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
    toon.draw(root)
    let pixels = capture.readImage()
    pixels.writeFile(Review / (name & "-" & view & ".png"))

proc build(name: string) =
  let root = base(name)
  if name == "snow":
    dressSnow(root)
  else:
    dressSwim(root, name == "sand")
    if name == "sand": dressSand(root)
  for node in root.walkNodes:
    if node.mesh != nil:
      node.mesh.primitives.keepItIf(it.indices16.len + it.indices32.len > 0)
      for p in node.mesh.primitives: p.compact(node.skin.joints.len)
  for node in root.walkNodes:
    node.nodes.keepItIf(it.mesh == nil or it.mesh.primitives.len > 0)
  root.animateBoarder(name == "water")
  let path = Output / (name & ".glb")
  root.writeGLB(path)
  echo path, " ", getFileSize(path) div 1024, " KiB"
  if "--no-render" notin commandLineParams(): review(path,name)

proc main() =
  createDir(Review)
  for name in ["water", "snow", "sand"]:
    build(name)

when isMainModule: main()
