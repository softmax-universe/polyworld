## Author the sword routine on the canonical Polyworld Anime rig.
## Positions and IK goals are in metres, angles in degrees, times in ms.
import std/[math, tables], gltf, vmath
import take

const
  DurationMs* = 8400
  CutStep* = 5
  GripTime = 1850
  BlendStart = 2230
  BlendEnd = 2700

type
  Key = tuple[ms: int, value: Vec3]
  Bone = object
    node, parent: Node
    rest: Mat4
    track: AnimationChannel
  Rig = Table[string, Bone]

func k(ms: int, x, y, z: float32): Key = (ms, vec3(x, y, z))

func curve(ms: int, keys: openArray[Key]): Vec3 =
  ## Cubic Hermite with limited slopes. Holds and reversals come to rest.
  if ms <= keys[0].ms: return keys[0].value
  for i in 1 ..< keys.len:
    if ms > keys[i].ms: continue
    let
      a = keys[i-1]
      b = keys[i]
      dt = (b.ms - a.ms).float32
      t = (ms - a.ms).float32 / dt
    for j in 0 .. 2:
      func slope(a, b: Key): float32 =
        (b.value[j] - a.value[j]) / (b.ms - a.ms).float32
      func tangent(u, v: float32): float32 =
        if u*v > 0: 2*u*v / (u+v) else: 0
      let
        v = slope(a, b)
        left = if i > 1: tangent(slope(keys[i-2], a), v) else: 0'f
        right = if i < keys.high: tangent(v, slope(b, keys[i+1])) else: 0'f
      result[j] = mix(a.value[j], b.value[j], t*t*(3-2*t)) +
        dt*t*(1-t)*((1-t)*left - t*right)
    return
  keys[^1].value

func rad(deg: float32): float32 = deg * PI.float32 / 180
func turn(a: Vec3): Mat4 =
  rotateY(rad(a.x)) * rotateZ(rad(a.z)) * rotateX(rad(a.y))

func axes(m: Mat4): Mat4 =
  ## Strip translation and AnimeRoot's uniform scale.
  result = mat4()
  for i in 0 .. 2:
    let column = normalize(m[i].xyz)
    for j in 0 .. 2: result[i, j] = column[j]

proc rotateTo(bone: Bone, rotation: Mat4, ms: int) =
  ## Convert an absolute orientation into the animated parent's local frame.
  var q = normalize(quat(transpose(axes(bone.parent.mat)) * rotation))
  let track = bone.track
  if track.valuesQuat.len > 0 and dot(q, track.valuesQuat[^1]) < 0: q = -q
  track.times.add ms.float32 / 1000
  track.valuesQuat.add q
  bone.node.rot = q
  bone.node.updateTransforms(bone.parent.mat)

proc orient(bone: Bone, angles: Vec3, ms: int) =
  bone.rotateTo(turn(angles) * axes(bone.rest), ms)

func solveLimb(u, v, offset, pole: Vec3): tuple[upper, lower: Vec3] =
  let
    a = length(u)
    b = length(v)
    d = clamp(length(offset), abs(a - b) + 0.001'f, a + b - 0.0005'f)
    along = normalize(offset)
    bend = normalize(pole - along * dot(along, pole))
    x = (d*d + a*a - b*b) / (2*d)
  result.upper = along*x + bend*sqrt(max(0'f, a*a - x*x))
  result.lower = along*d - result.upper

proc reach(upper, lower, tip: Bone, offset, pole: Vec3, yaw: Mat4,
           ms: int): Mat4 =
  ## Two-link IK. The pole steers the elbow/knee as the torso turns.
  let
    u = lower.rest.pos - upper.rest.pos
    v = tip.rest.pos - lower.rest.pos
    joint = solveLimb(u, v, offset, pole)
    pivot = mat4(fromTwoVectors(u, joint.upper))
    endRotation = mat4(fromTwoVectors(v, joint.lower))
  upper.rotateTo(yaw * pivot * axes(upper.rest), ms)
  lower.rotateTo(yaw * endRotation * axes(lower.rest), ms)
  yaw * endRotation

proc legs(rig: Rig, yaw: float32, ms: int) =
  # Keep the feet set through the draw.
  let
    right = curve(ms, [
      k(0, -0.04, -0.82, 0.02), k(1410, -0.04, -0.82, 0.02),
      k(1880, -0.135, -0.805, 0.03), k(2550, -0.146, -0.795, 0.06),
      k(3032, -0.115, -0.79, 0.04)])
    left = curve(ms, [
      k(0, 0.04, -0.82, -0.02), k(1410, 0.04, -0.82, -0.02),
      k(1880, 0.14, -0.81, -0.05), k(2550, 0.155, -0.795, -0.02),
      k(3032, 0.19, -0.795, -0.04)])
  for i, side in ["R_", "L_"]:
    let
      foot = rig[side & "Foot"]
      sign = if i == 0: -1'f else: 1'f
    discard reach(rig[side & "UpperLeg"], rig[side & "LowerLeg"], foot,
      [right, left][i], vec3(sign * 0.24, 0, 1), rotateY(rad(yaw)), ms)
    foot.orient(vec3(yaw + sign * 10, 0, sign * 3), ms)

proc draw(rig: Rig, rootTrack: AnimationChannel, ms: int) =
  let
    hips = rig["C_Hips"]
    lift = curve(ms, [
      k(0, 0, 0, 0), k(1410, 0, 0, 0),
      k(1880, 0.03, -0.012, 0), k(2190, 0.04, -0.028, 0),
      k(2520, 0.02, -0.036, 0), k(2840, -0.02, -0.02, 0),
      k(3032, -0.025, -0.04, 0)])
    pelvis = curve(ms, [
      k(0, -3, 0, 0), k(1420, -3, 0, 0), k(1860, 12, 3, -7),
      k(2330, 8, 0, -4), k(2800, -8, -3, 5), k(3032, -5, 0, 4)])
    chest = curve(ms, [
      k(0, -4, 0, 0), k(1420, 4, -2, -1), k(1850, 22, 2, -13),
      k(2060, 18, 4, -12), k(2280, 6, 1, -7), k(2480, 4, -2, -5),
      k(2740, -15, -4, 6), k(3032, -9, 1, 5)])
    head = curve(ms, [
      k(0, -1, 6, 1), k(225, -1, 5, 1), k(520, 0, 0, 0),
      k(1130, 1, -2, -1), k(1500, -3, 0, -3),
      k(1880, 18, 12, -11), k(2060, 11, 12, -10), k(2340, 1, 4, -5),
      k(2500, -6, 0, 0), k(2750, -19, 5, 7), k(3032, -5, 3, 6)])

  # During the crossfade, start each IK solve from the draw's shoulders.
  for name in ["L_Shoulder", "R_Shoulder"]:
    rig[name].node.rot = rig[name].node.baseRot
  hips.node.pos = inverse(hips.parent.mat) * (hips.rest.pos + lift)
  rootTrack.times.add ms.float32 / 1000
  rootTrack.valuesVec3.add hips.node.pos
  hips.orient(pelvis, ms)
  rig["C_Spine"].orient(mix(pelvis, chest, 0.42'f), ms)
  rig["C_Chest"].orient(mix(pelvis, chest, 0.78'f), ms)
  rig["C_UpperChest"].orient(chest, ms)
  rig["C_Neck"].orient(mix(chest, head, 0.45'f), ms)
  rig["C_Head"].orient(head, ms)

  rig.legs(pelvis.x, ms)

  # Reach over the shoulder, then extend the sword to screen left.
  let
    swordArm = curve(ms, [
      k(0, -0.09, -0.448, 0.04), k(1410, -0.10, -0.447, 0.03),
      k(1530, -0.18, -0.30, 0.19), k(1620, -0.244, 0.024, 0.24),
      k(1710, -0.18, 0.214, 0.055), k(1800, -0.083, 0.195, -0.14),
      k(GripTime, -0.054, 0.175, -0.18), k(1930, -0.054, 0.175, -0.18),
      k(2030, -0.10, 0.221, -0.185), k(2130, -0.225, 0.28, -0.112),
      k(2240, -0.37, 0.225, 0.019), k(2350, -0.415, 0.18, 0.055),
      k(2480, -0.45, 0.164, 0.09),
      k(2660, -0.415, -0.10, 0.13), k(2820, -0.042, -0.07, 0.406),
      k(3032, 0.038, -0.261, 0.34)])
    freeArm = curve(ms, [
      k(0, 0.106, -0.445, 0.02), k(1460, 0.11, -0.444, 0.03),
      k(1880, 0.093, -0.445, -0.01), k(2350, 0.094, -0.443, 0.045),
      k(2850, 0.21, -0.4, 0.052), k(3032, 0.214, -0.397, 0.065)])
    pole = curve(ms, [
      k(1410, -0.2, -1, -0.85), k(1570, -1, -0.6, -0.35),
      k(1690, -1, 0.04, 0.54), k(1850, -1, 0.53, 0.7),
      k(1980, -1, 0.46, 0.69), k(2080, -0.95, -0.37, 0.5),
      k(2190, -0.55, -0.98, 0.08), k(2340, -0.2, -0.4, -1),
      k(2520, -0.6, -0.7, -1), k(2800, -0.35, -1, -0.5),
      k(3032, -0.46, -1, -0.6)])
    facing = rotateY(rad(chest.x))
    free = reach(rig["L_UpperArm"], rig["L_LowerArm"], rig["L_Hand"],
      freeArm, vec3(0.79, -0.25, -0.9), facing, ms)
    wrist = rig["R_Hand"]
    forearm = reach(rig["R_UpperArm"], rig["R_LowerArm"], wrist,
      swordArm, pole, facing, ms)
  rig["L_Hand"].rotateTo(free * axes(rig["L_Hand"].rest) * rotateX(0.5'f), ms)

  # The open hand follows the forearm until it takes the hilt.
  if ms < GripTime: return

  # Azimuth in the picture plane, elevation towards the lens, blade roll.
  let
    blade = curve(ms, [
      k(GripTime, -48, -6, 0), k(1930, -48, -6, 0),
      k(2030, -43, -10, 0), k(2130, -23, -30, -12),
      k(2190, 2, -54, -16), k(2235, 52, -71, -8),
      k(2280, 117, -50, 4), k(2340, 142, -15, 9), k(2400, 146, -4, 12),
      k(2475, 145, 2, 15), k(2580, 166, 16, 11),
      k(2700, 175, 36, 0), k(2850, 102, 36, 14), k(3032, 78, 16, 3)])
    grip = rotateZ(rad(blade.x)) * rotateY(-rad(blade.y)) * rotateX(rad(blade.z))
    axis = grip * vec3(1, 0, 0)
    arm = forearm * vec3(-1, 0, 0)
    # Keep the fist closed about the hilt throughout the wrist roll.
    knuckles = normalize(arm - axis * dot(arm, axis) + grip * vec3(0, 0, 0.15))
    palm = normalize(cross(knuckles, axis))
  var hand = mat4()
  for i, column in [normalize(cross(axis, palm)), palm, -axis]:
    for j in 0 .. 2: hand[i, j] = column[j]
  wrist.rotateTo(hand, ms)

func ease(ms, start, finish: int): float32 =
  let u = clamp((ms-start).float32 / (finish-start).float32, 0'f, 1'f)
  u*u*(3-2*u)

proc plant(rig: Rig, side: string, goal, pole: Vec3, weight: float32) =
  # Redirect the retargeted thigh and shin to the planted ankle, preserving
  # the twist of the generated limbs and the original boot orientation.
  if weight == 0: return
  let
    thigh = rig[side & "UpperLeg"]
    shin = rig[side & "LowerLeg"]
    ankle = rig[side & "Foot"]
    u = shin.node.mat.pos - thigh.node.mat.pos
    v = ankle.node.mat.pos - shin.node.mat.pos
    target = mix(ankle.node.mat.pos, goal, weight) - thigh.node.mat.pos
    axis = normalize(u + v)
    bend = normalize(mix(normalize(u - axis * dot(axis, u)), normalize(pole), weight))
    knee = solveLimb(u, v, target, bend)
    rotations = [mat4(fromTwoVectors(u, knee.upper)) * axes(thigh.node.mat),
      mat4(fromTwoVectors(v, knee.lower)) * axes(shin.node.mat), axes(ankle.node.mat)]
  for i, bone in [thigh, shin, ankle]:
    let local = transpose(axes(bone.parent.mat)) * rotations[i]
    var q = normalize(quat(local))
    if dot(q, bone.track.valuesQuat[^2]) < 0: q = -q
    bone.track.valuesQuat[^1] = q
    bone.node.rot = q
    bone.node.updateTransforms(bone.parent.mat)

proc spin(rig: Rig, translation: AnimationChannel, take: Take, ms: int) =
  # Retarget the full turn. Pass frame 38 with the back to camera, then
  # accelerate through the sword stroke and let the lead leg take the weight.
  const forearm = Bones.find("R_LowerArm")
  let
    time = ms.float32 / 1000
    frame = curve(ms, [
      k(BlendStart, 0, 0, 0), k(2550, 11, 0, 0), k(2850, 21, 0, 0),
      k(3090, 29, 0, 0), k(3340, 38, 0, 0), k(3500, 43, 0, 0),
      k(3650, 51, 0, 0), k(3810, 58, 0, 0), k(4000, 67, 0, 0)]).x
    pose = take.sample(frame)
    pivot = rotateY(rad(-8))
    blend = ease(ms, BlendStart, 2630)
    gripBlend = ease(ms, 2400, BlendEnd)
    follow = ease(ms, 3530, 3770)
    high = ease(ms, 2990, 3390) * (1 - ease(ms, 3490, 3630))
    low = ease(ms, 3530, 3680)
    # The model moves an empty hand. Keep the blade on the thumb side
    # of the animated forearm, rolling the cutting edge into the stroke.
    arm = rotateY(rad(-22*follow)) * rotateZ(rad(-22*high - 6*follow))
    roll = -18 - 29*high + 52*low
    hold = rotateX(rad(roll)) * rotateY(rad(-56 - 5*low)) * rotateZ(rad(46*follow))
    lean = rotateZ(rad(20*follow)) * rotateX(rad(10*follow))
    focus = 30*blend - 25*ease(ms, 2900, 3140) + 29*ease(ms, 3300, 3580)
    hips = rig["C_Hips"]
    travel = pivot * (pose.root - take[0].root)
    drive = ease(ms, 3440, 3720)
    sink = ease(ms, 3420, 3790)
    shift = vec3(0.27 + travel.x*0.90 - drive*0.29,
      pose.root.y*0.90 - 0.92 - sink*0.16, travel.z*0.88 + drive*0.045)
    pos = inverse(hips.parent.mat) * (hips.rest.pos + shift)
  if ms <= BlendEnd:
    translation.valuesVec3[^1] = mix(translation.valuesVec3[^1], pos, blend)
  else:
    translation.times.add time
    translation.valuesVec3.add pos
  hips.node.pos = pos

  # Solve in parent order at full weight. Blend only the exported local
  # rotations so each child is measured relative to its generated parent.
  for i, name in Bones:
    let
      bone = rig[name]
      channel = bone.track
      orientation = pivot * mat4(pose.rotation[i])
      world = case name
        of "R_Hand": arm * pivot * mat4(pose.rotation[forearm]) * hold
        of "R_UpperArm", "R_LowerArm": arm * orientation
        of "C_Head": rotateY(rad(focus)) * rotateX(rad(-10*blend)) * orientation
        of "C_Neck": rotateY(rad(focus*0.5)) * orientation
        of "C_Chest", "C_UpperChest", "R_Shoulder", "L_Shoulder": lean * orientation
        of "L_UpperArm", "L_LowerArm", "L_Hand":
          # Keep the open counterbalance from just before the free arm folds in.
          let
            holdArm = mat4(slerp(pose.rotation[i], take[50].rotation[i], follow))
            back = if name == "L_UpperArm": -37'f else: 36'f
          rotateZ(rad(-17*follow)) * rotateY(rad(back*follow)) * pivot * holdArm
        else: orientation
      weight = if name[0] == 'R' and i <= forearm+1: gripBlend else: blend
    var before = bone.node.baseRot
    if channel.times.len > 0 and channel.times[^1] == time:
      before = channel.valuesQuat.pop()
      discard channel.times.pop()
    bone.rotateTo(world * axes(bone.rest), ms)
    if weight < 1:
      var q = slerp(before, channel.valuesQuat[^1], weight)
      if channel.times.len > 1 and dot(q, channel.valuesQuat[^2]) < 0: q = -q
      channel.valuesQuat[^1] = q

  rig.plant("L_", vec3(-0.09, 0.11, 0.08), vec3(0.35, 0, 1), ease(ms, 3490, 3630))
  rig.plant("R_", vec3(-1.00, 0.11, 0.46), vec3(-0.75, 0, 0.72), ease(ms, 3490, 3650))

type Moves = object
  wheel, kick, tuck, slash: Take

func oriented(take: Take, frame, yaw: float32, origin: Vec3): Pose =
  let turn = rotateY(rad(yaw))
  result = take.sample(frame)
  result.root = origin + (turn * result.root) * 0.90
  for q in result.rotation.mitems:
    q = normalize(quat(turn * mat4(q)))

func crossfade(a, b: Pose, weight: float32): Pose =
  result.root = mix(a.root, b.root, weight)
  for i, q in result.rotation.mpairs:
    q = slerp(a.rotation[i], b.rotation[i], weight)
  # The forearm turns past a half revolution between takes. Blend elbow
  # and wrist bends in parent space to keep both on a continuous arc.
  for i in Bones.find("L_LowerArm") .. Bones.find("L_Hand"):
    let
      fromLocal = transpose(mat4(a.rotation[i-1])) * mat4(a.rotation[i])
      toLocal = transpose(mat4(b.rotation[i-1])) * mat4(b.rotation[i])
      local = slerp(normalize(quat(fromLocal)), normalize(quat(toLocal)), weight)
    result.rotation[i] = normalize(quat(mat4(result.rotation[i-1]) * mat4(local)))

func stunt(moves: Moves, start: Pose, ms: int): Pose =
  # Blend only around the steps between tricks. Each inversion plays
  # straight through so the shoulders, hips and legs rotate together.
  if ms < 5490:
    let f = curve(ms, [
      k(4000, 10, 0, 0), k(4330, 15, 0, 0), k(4510, 21, 0, 0),
      k(4760, 30, 0, 0), k(4940, 36, 0, 0), k(5090, 42, 0, 0),
      k(5320, 51, 0, 0), k(5490, 56, 0, 0)]).x
    result = moves.wheel.oriented(f, 78, vec3(-1.15, 0.045, 0.04))
    if ms < 4350:
      result = crossfade(start, result, ease(ms, 4000, 4350))
  if ms > 5280 and ms < 6400:
    let
      f = curve(ms, [
        k(5280, 20, 0, 0), k(5560, 23, 0, 0), k(5780, 31, 0, 0),
        k(5920, 36, 0, 0), k(6060, 41, 0, 0), k(6240, 47, 0, 0),
        k(6400, 50, 0, 0)]).x
      kick = moves.kick.oriented(f, 52, vec3(0.91, 0.044, 0.22))
    result = if ms >= 5490: kick else: crossfade(result, kick, ease(ms, 5280, 5490))
  if ms > 6100 and ms < 7790:
    let f = curve(ms, [
      k(6100, 8, 0, 0), k(6440, 17, 0, 0), k(6650, 24, 0, 0),
      k(6770, 28, 0, 0), k(6920, 32, 0, 0), k(7160, 37, 0, 0),
      k(7330, 42, 0, 0), k(7510, 49, 0, 0), k(7790, 59, 0, 0)]).x
    var tuck = moves.tuck.oriented(f, 61, vec3(2.28, 0.03, 0.82))
    let air = ease(ms, 6640, 6970) * (1 - ease(ms, 7080, 7350))
    tuck.root.y += 0.24*air
    result = if ms >= 6400: tuck else: crossfade(result, tuck, ease(ms, 6100, 6400))
  if ms > 7480:
    let f = curve(ms, [
      k(7480, 17, 0, 0), k(7790, 26, 0, 0), k(7910, 32, 0, 0),
      k(8060, 40, 0, 0), k(8240, 46, 0, 0), k(8400, 48, 0, 0)]).x
    var slash = moves.slash.oriented(f, -14, vec3(1.34, 0.04, 0.19))
    slash.root.y -= ease(ms, 7920, 8280)*0.105
    let focus = rotateY(rad(-18*ease(ms, 7960, 8290))) * rotateX(rad(-10))
    const head = Bones.find("C_Head")
    slash.rotation[head] = normalize(quat(focus * mat4(slash.rotation[head])))
    result = if ms >= 7790: slash else: crossfade(result, slash, ease(ms, 7480, 7790))

  # Keep the katana clear of the support hand and the tucked knees.
  # The sword arm moves in the turning chest's frame. The grip rolls
  # around the forearm to lead the cut, with the blade on the thumb side.
  let
    chest = mat4(result.rotation[Bones.find("C_UpperChest")])
    swing = curve(ms, [
      k(4000, 5, 20, 28), k(4310, -24, 26, 22),
      k(4650, -20, 18, 43), k(4840, 9, 19, 44),
      k(5000, 65, 40, 42), k(5150, 68, 43, 48),
      k(5520, 22, 43, 44), k(5830, -19, 24, -8),
      k(6090, 18, 45, 14), k(6420, -27, 18, 20),
      k(6710, 4, 17, -12), k(7030, -13, 24, 5),
      k(7460, 0, 30, 28), k(7760, 8, 42, -4),
      k(7930, 0, 32, -27), k(8110, 52, 30, 18), k(8400, 67, 24, 12)])
    grip = curve(ms, [
      k(4000, -52, -20, 28), k(4320, -45, 16, 4),
      k(4760, -54, 8, 12), k(4950, -42, -46, 6), k(5150, -58, 25, 9),
      k(5540, -22, -64, 0), k(5880, -58, -17, 18),
      k(6290, -34, -43, 0), k(6790, -66, 13, 12),
      k(7110, -43, -35, -15), k(7460, -61, -18, 0),
      k(7830, -23, -75, 0), k(8000, -45, -58, 5),
      k(8150, -60, 24, 18), k(8400, -58, 24, 13)])
    upper = chest * rotateY(rad(swing.x)) * rotateZ(rad(swing.z))
    lower = chest * rotateY(rad(swing.x+swing.y)) * rotateZ(rad(swing.z-8))
    hand = lower * rotateX(rad(grip.y)) * rotateY(rad(grip.x)) * rotateZ(rad(grip.z))
    weight = ease(ms, 4000, 4310)
  for i, rotation in [upper, lower, hand]:
    let index = Bones.find("R_UpperArm") + i
    result.rotation[index] = slerp(start.rotation[index], normalize(quat(rotation)), weight)

proc acrobatics(rig: Rig, translation: AnimationChannel) =
  let
    moves = Moves(wheel: loadTake("wheel"), kick: loadTake("kick"),
      tuck: loadTake("tuck"), slash: loadTake("slash"))
    hips = rig["C_Hips"]
  var start = Pose(root: hips.node.mat.pos)
  for i, name in Bones:
    start.rotation[i] = normalize(quat(axes(rig[name].node.mat) * transpose(axes(rig[name].rest))))
  for ms in countup(4000 + CutStep, DurationMs, CutStep):
    let pose = moves.stunt(start, ms)
    hips.node.pos = inverse(hips.parent.mat) * pose.root
    translation.times.add ms.float32 / 1000
    translation.valuesVec3.add hips.node.pos
    for i, name in Bones:
      let bone = rig[name]
      bone.rotateTo(mat4(pose.rotation[i]) * axes(bone.rest), ms)

    # Match the street contacts after scaling from SOMA to Ember.
    # Rise through the opening foot change and the landing after the tuck.
    var delta = vec3(0, 0.054*ease(ms, 4000, 4180)*(1 - ease(ms, 4180, 4320)) +
      0.034*ease(ms, 6080, 6270)*(1 - ease(ms, 6380, 6520)) +
      0.039*ease(ms, 7420, 7620)*(1 - ease(ms, 7780, 7920)), 0)
    if ms in 4600 .. 5010:
      let grip = ease(ms, 4600, 4740) * (1 - ease(ms, 4900, 5010))
      delta = (vec3(0.51, 0.052, 0.43) - rig["L_Hand"].node.mat.pos) * grip
    if ms in 5380 .. 6230:
      let stand = ease(ms, 5380, 5590) * (1 - ease(ms, 6070, 6230))
      delta += (vec3(2.02, 0.11, 0.51) - rig["R_Foot"].node.mat.pos) * stand
    hips.node.pos = inverse(hips.parent.mat) * (pose.root + delta)
    translation.valuesVec3[^1] = hips.node.pos
    hips.node.updateTransforms(hips.parent.mat)
    if ms in 5270 .. 5540:
      # Fold the free leg instead of sliding the toe across the pavement.
      let
        step = ease(ms, 5270, 5390) * (1 - ease(ms, 5390, 5540))
        goal = rig["L_Foot"].node.mat.pos + vec3(0, 0.25, 0)
      rig.plant("L_", goal, vec3(1, 0, 0), step*0.75)
    let settle = ease(ms, 7710, 7980)
    rig.plant("L_", vec3(1.65, 0.11, 0.25), vec3(0.74, 0, 0.85), settle)
    rig.plant("R_", vec3(0.75, 0.11, 0.33), vec3(-0.5, 0, 0.8), settle)

proc attachAtGrip(root, sword, chest, hand: Node, times: seq[float32]) =
  # The katana is a child of the hand. Before contact, cancel the motion
  # of the reaching arm so it rests against the back. Derive the socket
  # from the final, smoothed pose to make both spaces coincide at contact.
  let
    clip = root.animations[0]
    position = AnimationChannel(target: sword, path: AnimTranslation, interpolation: aiLinear)
    rotation = AnimationChannel(target: sword, path: AnimRotation, interpolation: aiLinear)
  clip.applyClipAt(GripTime.float32 / 1000)
  root.updateTransforms()
  let socket = inverse(chest.mat) * sword.mat
  for time in times:
    if time > GripTime.float32 / 1000: break
    clip.applyClipAt(time)
    root.updateTransforms()
    let local = inverse(hand.mat) * chest.mat * socket
    var q = normalize(quat(axes(local)))
    if rotation.valuesQuat.len > 0 and dot(q, rotation.valuesQuat[^1]) < 0: q = -q
    position.times.add time
    position.valuesVec3.add local.pos
    rotation.times.add time
    rotation.valuesQuat.add q
  clip.channels.add position
  clip.channels.add rotation
  sword.basePos = position.valuesVec3[0]
  sword.baseRot = rotation.valuesQuat[0]
  for channel in clip.channels:
    channel.target.pos = channel.target.basePos
    channel.target.rot = channel.target.baseRot
  root.updateTransforms()

proc animate*(root, sword: Node) =
  let clip = AnimationClip(name: "Draw", duration: DurationMs.float32 / 1000)
  root.animations = @[clip]
  var rig: Rig
  for parent in root.walkNodes:
    for n in parent.nodes:
      const prefix = "J_Bip_"
      if n.name.len > prefix.len and n.name[0 ..< prefix.len] == prefix:
        rig[n.name[prefix.len .. ^1]] = Bone(node: n, parent: parent, rest: n.mat,
          track: AnimationChannel(target: n, path: AnimRotation, interpolation: aiLinear))
  # The hilt runs through the closed palm, blade on the thumb side.
  sword.pos = vec3(0.058, -0.022, -0.004)
  sword.rot = quat(rotateX(-PI.float32/2))
  rig["R_Hand"].node.nodes.add sword
  for side in ["R_", "L_"]:
    for finger in ["Index", "Middle", "Ring", "Little"]:
      for i in 1 .. 3:
        let
          n = rig[side & finger & $i].node
          bend = if side == "R_": [-68'f, -79, -58][i-1] else: 11'f
        n.rot = quat(rotateZ(rad(bend)))
        if side == "R_":
          n.baseRot = quat(rotateZ(rad(-10)))
          clip.channels.add AnimationChannel(target: n, path: AnimRotation,
            interpolation: aiLinear, times: @[1.79'f, GripTime.float32 / 1000, 1.90'f],
            valuesQuat: @[n.baseRot, quat(rotateZ(rad(bend*0.62))), n.rot])
  rig["R_Thumb1"].node.rot = quat(rotateX(-0.84'f) * rotateY(0.05'f))
  rig["R_Thumb2"].node.rot = quat(rotateY(-0.92'f) * rotateZ(-0.34'f))
  rig["R_Thumb3"].node.rot = quat(rotateY(-0.54'f))
  let translation = AnimationChannel(target: rig["C_Hips"].node,
    path: AnimTranslation, interpolation: aiLinear)
  clip.channels.add translation
  let take = loadTake()
  for frame in 0 ..< 84:
    rig.draw(translation, frame * 1000 div 60)
  for ms in countup(1400, 4000, CutStep):
    if ms <= BlendEnd: rig.draw(translation, ms)
    if ms >= BlendStart: rig.spin(translation, take, ms)

  rig.acrobatics(translation)

  # Turn the palm towards the handle in forearm space. Solving the grip
  # before contact would flip the wrist as the arm passes the blade axis.
  let
    hand = rig["R_Hand"]
    grip = hand.track.valuesQuat[0]
    open = hand.node.baseRot
  for (time, amount) in [(1.805'f, 0.96'f), (1.72'f, 0.70'f),
                         (1.59'f, 0.18'f), (1.50'f, 0'f)]:
    hand.track.times.insert(time, 0)
    hand.track.valuesQuat.insert(nlerp(open, grip, amount), 0)
  # Ease the wrist roll over neighbouring samples.
  for name in ["R_LowerArm", "R_Hand"]:
    let channel = rig[name].track
    for pass in 0 ..< 2:
      let q = channel.valuesQuat
      for i in 1 ..< q.high:
        channel.valuesQuat[i] = nlerp(q[i], nlerp(q[i-1], q[i+1], 0.5), 0.5)
  for bone in rig.values:
    if bone.track.times.len > 0:
      clip.channels.add bone.track
      bone.node.rot = bone.node.baseRot
      bone.node.pos = bone.node.basePos
  root.attachAtGrip(sword, rig["C_UpperChest"].node, hand.node, translation.times)
