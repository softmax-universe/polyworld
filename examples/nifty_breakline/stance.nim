## Bake two continuous poses for the board. Local +X points to the nose.
## Both stances use identical binding positions, including during a blend.
import std/[math, strutils, tables], gltf, vmath

type
  Bone = object
    node, parent: Node
    rest: Mat4
    channel: AnimationChannel
  Skeleton = Table[string, Bone]

func axes(m: Mat4): Mat4 =
  result = mat4()
  for i in 0..2:
    let v = normalize(m[i].xyz)
    for j in 0..2: result[i,j] = v[j]

func align(a,b: Vec3): Mat4 =
  let u = normalize(a)
  let v = normalize(b)
  mat4(normalize(vec4(cross(u,v),1+dot(u,v))))

proc pose(b: Bone, turn: Mat4, time: float32) =
  let rot = transpose(axes(b.parent.mat)) * turn * axes(b.rest)
  var q = normalize(quat(rot))
  if b.channel.times.len > 0 and dot(q,b.channel.valuesQuat[^1]) < 0: q = -q
  b.channel.times.add time
  b.channel.valuesQuat.add q
  b.node.rot = q
  b.node.updateTransforms(b.parent.mat)

proc plant(rig: Skeleton, side: string, sign, time, width: float32) =
  # Two-link inverse kinematics with the knee leading the toes.
  let
    thigh = rig[side & "UpperLeg"]
    shin = rig[side & "LowerLeg"]
    foot = rig[side & "Foot"]
    hip = thigh.node.mat.pos
    sole = rotateY(sign*0.35'f+0.17'f)
    ankle = vec3(sign*width,foot.rest.pos.y,-0.047'f)
    femur = shin.rest.pos-thigh.rest.pos
    tibia = foot.rest.pos-shin.rest.pos
    reach = length(ankle-hip)
    down = (ankle-hip)/reach
    along = (dot(femur,femur)-dot(tibia,tibia)+reach*reach)/(2*reach)
    ahead = (sole * vec4(0,0,1,0)).xyz
    knee = hip + along*down + normalize(ahead-down*dot(ahead,down)) *
      sqrt(max(0'f,dot(femur,femur)-along*along))
  doAssert reach < length(femur)+length(tibia)
  thigh.pose(align(sole*femur,knee-hip)*sole,time)
  shin.pose(align(sole*tibia,ankle-knee)*sole,time)
  foot.pose(sole,time)
  doAssert length(foot.node.mat.pos-ankle) < 0.0005'f

proc stance(rig: Skeleton, translation: AnimationChannel, time, tuck, width: float32) =
  let
    t = time * PI.float32
    edge = sin(t)
    pump = sin(2*t)
    hips = rig["C_Hips"]
    shift = vec3(0.036'f+edge*0.053'f,0.842'f-0.122'f*tuck+0.019'f*pump,-0.106'f-0.061'f*tuck)
    pitch = 0.185'f+0.181'f*tuck-0.034'f*pump
    turn = 0.398'f+0.158'f*edge
    lean = -0.113'f+0.097'f*edge
  hips.node.pos = inverse(hips.parent.mat)*shift
  translation.times.add time
  translation.valuesVec3.add hips.node.pos
  hips.pose(rotateY(0.122'f)*rotateX(0.077'f),time)
  for i,key in ["C_Spine","C_Chest","C_UpperChest"]:
    let f = (i+1).float32/3
    rig[key].pose(rotateZ(lean*f)*rotateY(0.12'f+(turn-0.12'f)*f)*rotateX(pitch*f),time)
  rig["C_Neck"].pose(rotateY(0.71'f-edge*0.08'f)*rotateX(0.085'f),time)
  rig["C_Head"].pose(rotateY(1.055'f-edge*0.27'f)*rotateX(0.03'f+0.04'f*pump)*
    rotateZ(0.11'f*edge),time)
  for s in ["L_","R_"]:
    let sign = if s == "L_": 1'f else: -1'f
    rig.plant(s,sign,time,width)
    let
      dy = -0.28'f*sign - 0.24'f + edge*0.24'f - 0.41'f*tuck*sign
      arm = rotateY(turn*0.59'f - sign*0.18'f) * rotateZ(dy)
      forearm = rotateY(-sign*(0.35'f+0.33'f*tuck))*arm
    rig[s & "UpperArm"].pose(arm,time)
    rig[s & "LowerArm"].pose(forearm,time)
    rig[s & "Hand"].pose(rotateZ(-0.16'f*sign)*forearm,time)

proc animateBoarder*(root: Node, water: bool) =
  root.resetToBase()
  root.updateTransforms()
  var rig: Skeleton
  for parent in root.walkNodes:
    for n in parent.nodes:
      if n.name.startsWith("J_Bip_"):
        rig[n.name[6..^1]] = Bone(node: n, parent: parent, rest: n.mat)
  let rest = root.animations
  root.animations = @[]
  for i,name in ["Carve","Tuck"]:
    let
      clip = AnimationClip(name: name, duration: 2)
      translation = AnimationChannel(target: rig["C_Hips"].node,
        path: AnimTranslation, interpolation: aiLinear)
    for b in rig.mvalues:
      b.channel = AnimationChannel(target: b.node, path: AnimRotation, interpolation: aiLinear)
    for frame in 0..48:
      rig.stance(translation,frame.float32/24,i.float32,if water: 0.353'f else: 0.31'f)
    clip.channels.add translation
    for b in rig.values:
      if b.channel.times.len > 0: clip.channels.add b.channel
    root.animations.add clip
  root.animations.add rest
  root.resetToBase()
  root.updateTransforms()
