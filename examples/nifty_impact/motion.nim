## Author the action clips in the generator's +Z forward, Y up space.
## Keep locomotion in place. Match simulation owns translation and airtime.
import std/[math, strutils, tables], gltf, vmath

type
  Joint = object
    node, parent: Node
    bindPose: Mat4
    track: AnimationChannel
  Rig = Table[string, Joint]
  Action = enum
    Guard, Kick, Jab, Shove, Hook, Leap, Volley, Comet, Tumble, Rally, Burst

func axes(m: Mat4): Mat4 =
  result = mat4()
  for i in 0..2:
    let v = normalize(m[i].xyz)
    for j in 0..2: result[i, j] = v[j]

func rad(x: float32): float32 = x * PI.float32 / 180

proc aim(j: Joint, rotation: Mat4, time: float32) =
  let local = transpose(axes(j.parent.mat)) * rotation * axes(j.bindPose)
  var q = normalize(quat(local))
  if j.track.times.len > 0 and dot(j.track.valuesQuat[^1], q) < 0: q = -q
  j.track.times.add time
  j.track.valuesQuat.add q
  j.node.rot = q
  j.node.updateTransforms(j.parent.mat)

func ease(t, a, b: float32): float32 =
  let f = clamp((t-a)/(b-a), 0'f, 1'f)
  f*f*(3-2*f)

func pulse(t, a, b, c: float32): float32 = ease(t,a,b)*(1-ease(t,b,c))

proc pose(rig: Rig, translation: AnimationChannel, action: Action, u, time: float32) =
  # Torso twist leads contact. Hold the follow-through longer than the windup.
  let
    breath = sin(2 * PI.float32 * u)
    hit = pulse(u, 0, 0.29, 1)
    wind = pulse(u, 0, 0.16, 0.36)
    kick = pulse(u, 0.16, 0.46, 1)
    grab = pulse(u, 0, 0.25, 0.65)
    yank = pulse(u, 0.26, 0.57, 1)
    jump = pulse(u, 0, 0.46, 1)
    fall = ease(u, 0, 0.38) * (1-ease(u, 0.66, 1))
    rebound = pulse(u, 0.32, 0.44, 0.61)
    spin = ease(u, 0.1, 0.90)
  var
    h = -0.045'f
    tilt = 0'f
    lean = 12'f
    twist = -10'f
    roll = 0'f
  case action
  of Guard:
    h += 0.011 * breath
    twist += 4 * breath
  of Kick, Volley:
    twist += 45*kick - 24*wind
    lean += 23*wind - 31*kick
    roll = -13*kick
    if action == Volley: tilt = -41*jump
  of Jab, Shove:
    twist += (if action == Jab: 53'f else: 10'f)*hit
    lean += 21*hit
    h -= 0.035*hit
  of Hook:
    lean += 23*grab - 32*yank
    twist += 38*grab - 48*yank
  of Leap:
    lean += 18*jump
    twist += 36*jump
  of Comet:
    tilt = -360*spin
    lean += 30*wind + 14*jump
    h += 0.39*jump
  of Tumble:
    tilt = -88*fall
    h -= 0.78*fall - 0.088*rebound
    lean -= 11*fall
    roll = 14*fall
  of Burst:
    h += 0.48*wind-0.22*kick
    lean += 54*kick-23*wind
    twist = 0
  of Rally:
    h += 0.05*(1+breath)
    lean = -8
    twist = 11*breath

  let
    base = rotateX(rad(tilt))
    hips = rig["C_Hips"]
    upper = base * rotateY(rad(twist)) * rotateZ(rad(roll)) * rotateX(rad(lean))
    head = base * rotateY(rad(twist*0.26)) * rotateX(rad(lean*0.18 - 4))
  hips.node.pos = inverse(hips.parent.mat) * (hips.bindPose.pos + vec3(0,h,0))
  translation.times.add time
  translation.valuesVec3.add hips.node.pos
  hips.aim(base * rotateY(rad(twist*0.24)), time)
  rig["C_Spine"].aim(base * rotateY(rad(twist*0.5)) * rotateX(rad(lean*0.5)), time)
  rig["C_Chest"].aim(upper, time)
  rig["C_UpperChest"].aim(upper, time)
  rig["C_Neck"].aim(head, time)
  rig["C_Head"].aim(head, time)
  for i, side in ["R_", "L_"]:
    let s = if i == 0: -1'f else: 1'f
    var
      thigh = -17'f - 13*s
      bend = 37'f
      ankle = 0'f
      spread = 9'f
      arm = 14'f - s*9
      flare = 13'f
      elbow = 62'f
    case action
    of Kick, Volley, Comet:
      if i == 0:
        thigh += 29*wind - (if action == Kick: 79'f else: 122'f)*kick
        bend += 55*wind - 30*kick
        ankle += 48*wind + 10*kick
      elif action != Kick:
        thigh += 34*jump
        bend += 48*jump
        ankle += 62*jump
      flare += 54*kick + 21*wind
      arm += 44*s*kick
      elbow -= 40*kick
    of Jab, Shove:
      if i == 0 or action == Shove:
        arm -= 108*hit
        elbow -= 59*hit
        flare -= 10*hit
      else:
        elbow += 51*hit
      bend += 10*hit
      thigh -= 5*hit
    of Hook:
      arm += 50*yank - 100*grab
      flare += 22*yank
      elbow += 58*yank - 54*grab
    of Leap:
      thigh -= (if i == 0: 95'f else: -32'f)*jump
      bend += 60*jump
      ankle += 58*jump
      arm += s*72*jump
      flare += 21*jump
    of Tumble:
      arm += 19*fall
      flare += 48*fall
      thigh -= 17*fall + 39*rebound
      bend += 28*rebound - 21*fall
      elbow -= 30*fall
    of Burst:
      flare = 24 + 115*wind + 13*kick
      arm = -42*kick
      elbow = 22
      thigh -= 46*kick
      bend += 60*kick
    of Rally:
      flare = 140 + 12*breath
      arm = -9
      elbow = 24
      thigh += 11
      bend -= 23
    of Guard: discard
    let
      femur = base * rotateZ(rad(spread*s)) * rotateX(rad(thigh))
      shin = femur * rotateX(rad(bend))
      foot = base * rotateY(rad(s*9)) * rotateX(rad(ankle))
      # Start with a lateral T-pose. Bend in a sagittal plane, then
      # splay both arms outward for balance.
      plane = base * rotateY(rad(twist*0.56)) * rotateZ(rad(s*flare))
      lateral = rotateZ(rad(-90*s))
      biceps = plane * rotateX(rad(arm)) * lateral
      wrist = plane * rotateX(rad(arm-elbow)) * lateral
    rig[side & "UpperLeg"].aim(femur,time)
    rig[side & "LowerLeg"].aim(shin,time)
    rig[side & "Foot"].aim(foot,time)
    rig[side & "UpperArm"].aim(biceps,time)
    rig[side & "LowerArm"].aim(wrist,time)
    rig[side & "Hand"].aim(wrist,time)
    # Curl toward the palm for punches, then open during the shove.
    var curl = 0.38'f
    if action == Jab or action == Rally or action == Comet: curl = 1
    if action == Hook: curl = yank
    if action == Shove or action == Tumble: curl = 0.09
    for finger in ["Index", "Middle", "Ring", "Little"]:
      for k in 1..3:
        let joint = rig[side & finger & $k]
        let angle = s * curl * [68'f,79,58][k-1]
        joint.track.times.add time
        joint.track.valuesQuat.add quat(rotateZ(rad(angle)))

proc animate*(root: Node) =
  var rig: Rig
  for n in root.walkNodes:
    n.pos = n.basePos
    n.rot = n.baseRot
  root.activeClips.setLen(0)
  root.updateTransforms()
  for parent in root.walkNodes:
    for n in parent.nodes:
      if n.name.startsWith("J_Bip_"):
        rig[n.name[6..^1]] = Joint(node: n, parent: parent, bindPose: n.mat)
  var sprint: AnimationClip
  for clip in root.animations:
    if clip.name == "Sprint_Loop": sprint = clip
  doAssert sprint != nil
  root.animations = @[]
  for action in Action:
    const durations = [1600, 480, 320, 420, 480, 720, 500, 740, 860, 720, 660]
    let
      ms = durations[ord(action)]
      count = ms div 20
      clip = AnimationClip(name: $action, duration: ms.float32 / 1000)
      translation = AnimationChannel(target: rig["C_Hips"].node,
        path: AnimTranslation, interpolation: aiLinear)
    for j in rig.mvalues:
      j.track = AnimationChannel(target: j.node, path: AnimRotation, interpolation: aiLinear)
    for frame in 0..count:
      let t = frame.float32 / count.float32
      rig.pose(translation, action, t, t*clip.duration)
    clip.channels.add translation
    for j in rig.values:
      if j.track.times.len > 0: clip.channels.add j.track
      j.node.rot = j.node.baseRot
      j.node.pos = j.node.basePos
    root.updateTransforms()
    if action == Burst: root.animations.add sprint
    root.animations.add clip
