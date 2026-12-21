## Bake selected Kimodo takes into the Polyworld Anime rig. Input contains
## model-space rotations relative to a +Z facing T pose, Y up. Keep gameplay
## clocks independent of the 30 Hz source and export at the simulation rate.
import std/[math, os, strutils, tables], gltf, vmath

const
  Bones = ["C_Hips","C_Spine","C_Chest","C_UpperChest","C_Neck","C_Head",
    "L_Shoulder","L_UpperArm","L_LowerArm","L_Hand",
    "R_Shoulder","R_UpperArm","R_LowerArm","R_Hand",
    "L_UpperLeg","L_LowerLeg","L_Foot","L_ToeBase",
    "R_UpperLeg","R_LowerLeg","R_Foot","R_ToeBase"]

type
  Joint = object
    node, parent: Node
    bindPose: Mat4
    track: AnimationChannel
  Rig = Table[string, Joint]
  Action = enum
    Guard, Kick, Jab, Shove, Hook, Leap, Volley, Comet, Tumble, Rally,
    Sprint_Loop, Burst, Walk
  Pose = object
    root: Vec3
    rotation: array[Bones.len, Quat]
  Take = object
    first: int
    poses: seq[Pose]

const
  Duration = [1600,480,320,420,480,720,500,740,860,1200,1000,660,1000]
  Sources = ["Guard51","Shot86","Jab47","Thrust34","Hook51","Jump86",
    "Pass86","Pass86","Fall55","Rally51","Drive86","Burst55","Pace127"]

proc loadTake(name: string): Take =
  let path = currentSourcePath().parentDir / "moves" / (name & ".txt")
  for line in lines(path):
    let s = line.splitWhitespace
    doAssert s.len == 4+Bones.len*4, path
    if result.poses.len == 0: result.first = parseInt(s[0])
    doAssert parseInt(s[0]) == result.first+result.poses.len
    var pose: Pose
    for i in 0..2: pose.root[i] = parseInt(s[i+1]).float32 / 1000
    for i, q in pose.rotation.mpairs:
      for k in 0..3: q[k] = parseInt(s[4+i*4+k]).float32 / 10000
      doAssert abs(length(q)-1) < 0.001
      q = normalize(q)
    result.poses.add pose

func blend(a,b: Pose, w: float32): Pose =
  result.root = mix(a.root,b.root,w)
  for i,q in result.rotation.mpairs:
    q = slerp(a.rotation[i],b.rotation[i],w)

func at(take: Take, frame: float32): Pose =
  let f = clamp(frame-take.first.float32,0'f,take.poses.high.float32)
  let k = int(f)
  blend(take.poses[k],take.poses[min(take.poses.high,k+1)],f-k.float32)

func ease(t,a,b: float32): float32 =
  let f = clamp((t-a)/(b-a),0'f,1'f)
  f*f*(3-2*f)

func remap(t: float32, keys: openArray[tuple[ms,frame:float32]]): float32 =
  for i in 1..keys.high:
    let (a,x) = keys[i-1]
    let (b,y) = keys[i]
    if t <= b: return x+(y-x)*(t-a)/(b-a)
  keys[^1].frame

func cycle(take: Take, start, period, overlap, u: float32): Pose =
  # Blend two stretches of running footage at matching foot phases.
  let f = period*u
  result = take.at(start+f)
  if f > period-overlap:
    result = blend(result,take.at(start+f-period),ease(f,period-overlap,period))

func turn(q: Quat, m: Mat4): Quat = normalize(quat(m*mat4(q)))
func rad(x: float32): float32 = x*PI.float32/180

func sample(action: Action, src, rise: Take, ms: float32): Pose =
  let u = ms/Duration[action.ord].float32
  # Align planted foot, fist extension and slam with league.nifty's ticks.
  case action
  of Guard:
    result = src.cycle(6,48,6,u)
    let sway = sin(2*PI.float32*u)
    for i in 1..13:
      let yaw = if i in [4,5]: -7*sway else: 4*sway
      result.rotation[i] = turn(result.rotation[i],rotateY(rad(yaw)))
  of Sprint_Loop:
    result = src.cycle(13,18,3,u)
    for i in 1..3:
      result.rotation[i] = turn(result.rotation[i],rotateX(rad(6)))
  of Walk: result = src.cycle(22,32,4,u)
  of Kick:
    result = src.at(remap(ms,[(0'f,28'f),(86'f,37'f),(160'f,42.5'f),
      (225'f,48'f),(280'f,51'f),(400'f,43'f),(480'f,42'f)]))
    let swing = ease(ms,12,180)*(1-ease(ms,252,480))
    # Widen the balancing arms for a clear side-on silhouette.
    for i in [7,8,9,11,12,13]:
      let sign = if i<10: 1'f else: -1'f
      result.rotation[i] = turn(result.rotation[i], rotateZ(rad(sign*30*swing)))
  of Jab:
    result = src.at(remap(ms,[(0'f,18'f),(48'f,24'f),(100'f,28'f),
      (146'f,30'f),(320'f,39'f)]))
  of Shove:
    result = src.at(remap(ms,[(0'f,5'f),(40'f,11'f),(100'f,20'f),
      (185'f,25'f),(355'f,12'f),(420'f,5'f)]))
    let drive = ease(ms,32,108)*(1-ease(ms,180,390))
    for i in 1..3:
      result.rotation[i] = turn(result.rotation[i],rotateX(rad(15*drive)))
    for i in 7..13:
      result.rotation[i] = turn(result.rotation[i],rotateX(rad(-12*drive)))
  of Hook:
    result = src.at(remap(ms,[(0'f,12'f),(100'f,24'f),(192'f,43'f),
      (336'f,54'f),(480'f,60'f)]))
  of Leap:
    result = src.at(remap(ms,[(0'f,14'f),(112'f,23'f),(360'f,30'f),
      (570'f,36'f),(720'f,39'f)]))
  of Volley, Comet:
    let strike = if action == Volley: 160'f else: 320'f
    let contact = if action == Volley: 22'f else: 26'f
    result = src.at(remap(ms,[(0'f,13'f),(strike,contact),(strike+108,29'f),
      (Duration[action.ord].float32,50'f)]))
    if action == Comet:
      # One full turn into the strike. Keep the shot pointed downfield.
      let spin = rotateY(rad(360*ease(ms,0,strike)))
      for q in result.rotation.mitems: q = turn(q,spin)
  of Tumble:
    let down = src.at(remap(ms,[(0'f,4'f),(278'f,33'f),(460'f,54'f)]))
    let up = rise.at(remap(ms,[(0'f,10'f),(460'f,10'f),(658'f,40'f),(860'f,64'f)]))
    result = blend(down,up,ease(ms,355,485))
  of Rally: result = src.cycle(10,50,5,u)
  of Burst:
    result = src.at(remap(ms,[(0'f,9'f),(128'f,17'f),(280'f,42'f),
      (366'f,46'f),(660'f,58'f)]))

func axes(m: Mat4): Mat4 =
  result = mat4()
  for i in 0..2:
    let v = normalize(m[i].xyz)
    for j in 0..2: result[i, j] = v[j]

proc aim(j: Joint, rotation: Mat4, time: float32) =
  let local = transpose(axes(j.parent.mat)) * rotation * axes(j.bindPose)
  var q = normalize(quat(local))
  if j.track.times.len > 0 and dot(j.track.valuesQuat[^1], q) < 0: q = -q
  j.track.times.add time
  j.track.valuesQuat.add q
  j.node.rot = q
  j.node.updateTransforms(j.parent.mat)

proc bake(rig: Rig, translation: AnimationChannel, action: Action,
          pose, first: Pose, ms, settle: float32) =
  let
    time = ms/1000
    u = ms/Duration[action.ord].float32
    hips = rig["C_Hips"]
  hips.node.pos = hips.node.basePos
  for i,name in Bones:
    rig[name].aim(mat4(pose.rotation[i]),time)

  # Estimate heel and toe contacts in the target rig after retargeting.
  # Align the lower sole to the turf while preserving airborne intervals.
  var low = 10'f
  for foot in [16,20]:
    let
      ankle = rig[Bones[foot]].node.mat.pos
      rot = mat4(pose.rotation[foot])
    low = min(low, (ankle+rot*vec3(0,-0.108,-0.040)).y)
    low = min(low, (ankle+rot*vec3(0,-0.105,0.148)).y)
  var shift = vec3(0,-low,0)
  case action
  of Sprint_Loop, Walk:
    # The match drives horizontal travel. Keep the hips' vertical bounce.
    shift.y = max(shift.y,pose.root.y*0.94-0.938)
  of Kick:
    # Pivot around the supporting boot as the striking foot swings past.
    let plant = rig["L_Foot"].node.mat.pos
    shift.x = (0.105-plant.x)*(1-settle)
    shift.z = (0.012-plant.z)*(1-settle)
  of Leap, Volley, Comet:
    # The simulated parabola supplies airtime. Preserve knee tuck relative
    # to the hips without adding the model's jump height a second time.
    let air = ease(u,0,0.19)*(1-ease(u,0.79,1))
    shift.y = mix(shift.y,-0.035'f,air)
  of Tumble:
    low = min(low,hips.node.mat.pos.y-0.115)
    for j in ["C_Head","C_UpperChest","L_Hand","R_Hand"]:
      let radius = if j[2..^1] == "Hand": 0.032'f else: 0.14'f
      low = min(low,rig[j].node.mat.pos.y-radius)
    shift.y = -low
  of Rally:
    shift.y = max(shift.y,pose.root.y*0.94-0.943)
  else:
    let travel = (pose.root-first.root)*0.92*(1-settle)
    shift.x = clamp(travel.x,-0.15'f,0.15'f)
    shift.z = clamp(travel.z,-0.19'f,0.19'f)
    if action == Shove:
      shift.z += 0.16*ease(ms,36,100)*(1-ease(ms,192,390))
  translation.times.add time
  translation.valuesVec3.add inverse(hips.parent.mat)*(hips.bindPose.pos+shift)

  var curl = 0.37'f
  if action in {Jab,Rally,Comet,Burst}: curl = 0.96
  if action == Hook: curl = ease(ms,67,126)
  if action in {Shove,Tumble}: curl = 0.10
  for side in ["R_", "L_"]:
    let sign = if side == "R_": -1'f else: 1'f
    # Fold the thumb across the curled index and middle fingers.
    for k in 1..3:
      let thumb = rig[side & "Thumb" & $k]
      let fold = rotateY(rad(sign*curl*[20'f,49,52][k-1]))
      let oppose = if k == 1: rotateZ(rad(sign*34*curl)) else: mat4()
      thumb.track.times.add time
      thumb.track.valuesQuat.add quat(oppose*fold)
    for finger in ["Index","Middle","Ring","Little"]:
      for k in 1..3:
        let joint = rig[side & finger & $k]
        let angle = sign*curl*[68'f,79,58][k-1]
        joint.track.times.add time
        joint.track.valuesQuat.add quat(rotateZ(rad(angle)))

proc animate*(root: Node) =
  var rig: Rig
  root.resetToBase()
  root.activeClips.setLen(0)
  root.updateTransforms()
  for parent in root.walkNodes:
    for n in parent.nodes:
      if n.name.startsWith("J_Bip_"):
        rig[n.name[6..^1]] = Joint(node:n, parent:parent, bindPose:n.mat)
  root.animations.setLen(0)
  # Keep the defender's bent knees. Open the elbows on the smaller anime
  # frame and relax one arm further using the pre-kick stance.
  var guardTake = loadTake(Sources[Guard.ord])
  let ready = loadTake("Bounce34")
  let relaxed = loadTake(Sources[Kick.ord]).at(33)
  for i,p in guardTake.poses.mpairs:
    for j in 6..13:
      let sign = if j < 10: 1'f else: -1'f
      let open = rotateY(rad(sign*25))*rotateZ(rad(sign*17))*rotateX(rad(-14))
      let arm = turn(ready.poses[i].rotation[j],open)
      let loosen = if j < 10: 0.44'f else: 0.68'f
      p.rotation[j] = slerp(arm,relaxed.rotation[j],loosen)
  let rise = loadTake("Stand127")
  let rest = sample(Guard,guardTake,rise,0)
  for action in Action:
    let
      src = if action == Guard: guardTake else: loadTake(Sources[action.ord])
      first = sample(action,src,rise,0)
      ms = Duration[action.ord]
      clip = AnimationClip(name: $action, duration: ms.float32/1000)
      translation = AnimationChannel(target: rig["C_Hips"].node,
        path: AnimTranslation, interpolation: aiLinear)
    for j in rig.mvalues:
      j.track = AnimationChannel(target: j.node, path: AnimRotation, interpolation: aiLinear)
    for t in countup(0,ms,20):
      var pose = sample(action,src,rise,t.float32)
      var settle = 0'f
      if action in {Kick,Jab,Shove,Hook,Leap,Volley,Comet,Tumble,Burst}:
        settle = ease(t.float32,ms.float32-min(145'f,ms.float32*0.34),ms.float32)
        pose = blend(pose,rest,settle)
      rig.bake(translation,action,pose,first,t.float32,settle)
    clip.channels.add translation
    for j in rig.values:
      if j.track.times.len > 0: clip.channels.add j.track
    root.resetToBase()
    root.updateTransforms()
    root.animations.add clip
