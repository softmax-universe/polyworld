## Author the four-second take on the canonical Polyworld Anime rig.
## Positions and IK goals are in metres, angles in degrees, times in ms.
import std/[math, tables], gltf, vmath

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

proc reach(upper, lower, tip: Bone, offset, pole: Vec3, yaw: Mat4,
           ms: int): Mat4 =
  ## Two-link IK. The pole steers the elbow/knee as the torso turns.
  let
    u = lower.rest.pos - upper.rest.pos
    v = tip.rest.pos - lower.rest.pos
    a = length(u)
    b = length(v)
    d = clamp(length(offset), abs(a - b) + 0.001'f, a + b - 0.0005'f)
    along = normalize(offset)
    bend = normalize(pole - along * dot(along, pole))
    x = (d*d + a*a - b*b) / (2*d)
    joint = along*x + bend*sqrt(max(0'f, a*a - x*x))
    pivot = mat4(fromTwoVectors(u, joint))
    endRotation = mat4(fromTwoVectors(v, along*d - joint))
  upper.rotateTo(yaw * pivot * axes(upper.rest), ms)
  lower.rotateTo(yaw * endRotation * axes(lower.rest), ms)
  yaw * endRotation

proc pose(rig: Rig, rootTrack: AnimationChannel, ms: int) =
  # Hard cuts at 1.766 and 3.033 seconds. The angles stay unwrapped to
  # carry the momentum through the full airborne rotation.
  let
    hips = rig["C_Hips"]
    lift = curve(ms, [
      k(0, 0, 0, 0), k(1765, 0, 0, 0),
      k(1766, 0.03, -0.012, 0), k(2190, 0.04, -0.028, 0),
      k(2520, 0.02, -0.036, 0), k(2840, -0.02, -0.02, 0),
      k(3032, -0.025, -0.04, 0),
      k(3033, -0.13, 0.22, 0), k(3170, -0.035, 0.06, 0.03),
      k(3240, 0, 0.005, 0.04), k(3420, 0, 0.16, 0),
      k(3550, -0.068, 0.21, 0), k(3680, -0.17, 0.105, 0.05),
      k(3810, -0.20, 0.056, 0.08), k(4000, -0.17, 0.015, 0.1)])
    pelvis = curve(ms, [
      k(0, -3, 0, 0), k(1765, -3, 0, 0), k(1766, 12, 3, -7),
      k(2330, 8, 0, -4), k(2800, -8, -3, 5), k(3032, -5, 0, 4),
      k(3033, 38, 28, -9), k(3200, -6, 18, 0), k(3360, -94, 4, -12),
      k(3520, -142, -7, -8), k(3620, -195, -2, -4),
      k(3710, -267, 32, 7), k(3850, -287, 52, 4), k(4000, -295, 44, 2)])
    chest = curve(ms, [
      k(0, -4, 0, 0), k(1765, 4, -2, -1), k(1766, 22, 2, -13),
      k(2060, 18, 4, -12), k(2280, 6, 1, -7), k(2480, 4, -2, -5),
      k(2740, -15, -4, 6), k(3032, -9, 1, 5),
      k(3033, 43, 62, -12), k(3170, 7, 55, -9),
      k(3280, -53, 40, -12), k(3380, -111, 7, -8),
      k(3490, -145, -9, 8), k(3600, -176, 6, 16),
      k(3670, -244, 32, 19), k(3740, -297, 68, -11),
      k(3860, -292, 74, -11), k(4000, -281, 64, -6)])
    head = curve(ms, [
      k(0, -1, 6, 1), k(225, -1, 5, 1), k(520, 0, 0, 0),
      k(1130, 1, -2, -1), k(1765, -3, 0, -3),
      k(1766, 18, 12, -11), k(2060, 11, 12, -10), k(2340, 1, 4, -5),
      k(2500, -6, 0, 0), k(2750, -19, 5, 7), k(3032, -5, 3, 6),
      k(3033, 12, 42, -11), k(3190, -3, 39, 6),
      k(3300, -46, 22, 4), k(3440, -88, 2, 5),
      k(3530, -108, 9, 2), k(3630, -209, 17, -4),
      k(3710, -311, 28, -22), k(3830, -317, 37, -30),
      k(4000, -302, 28, -23)])

  hips.node.pos = inverse(hips.parent.mat) * (hips.rest.pos + lift)
  rootTrack.times.add ms.float32 / 1000
  rootTrack.valuesVec3.add hips.node.pos
  hips.orient(pelvis, ms)
  rig["C_Spine"].orient(mix(pelvis, chest, 0.42'f), ms)
  rig["C_Chest"].orient(mix(pelvis, chest, 0.78'f), ms)
  rig["C_UpperChest"].orient(chest, ms)
  rig["C_Neck"].orient(mix(chest, head, 0.45'f), ms)
  rig["C_Head"].orient(head, ms)

  # Ankle targets relative to the leg sockets, in the pelvis yaw frame.
  let
    right = curve(ms, [
      k(0, -0.04, -0.82, 0.02), k(1765, -0.04, -0.82, 0.02),
      k(1766, -0.135, -0.805, 0.03), k(2550, -0.146, -0.795, 0.06),
      k(3032, -0.115, -0.79, 0.04), k(3033, -0.045, -0.407, -0.08),
      k(3190, -0.025, -0.82, 0.03), k(3260, -0.035, -0.69, -0.10),
      k(3390, -0.10, -0.41, -0.33), k(3550, -0.06, -0.785, -0.22),
      k(3670, -0.18, -0.32, -0.61), k(3800, -0.21, 0.28, -0.39),
      k(4000, -0.15, 0.22, -0.36)])
    left = curve(ms, [
      k(0, 0.04, -0.82, -0.02), k(1765, 0.04, -0.82, -0.02),
      k(1766, 0.14, -0.81, -0.05), k(2550, 0.155, -0.795, -0.02),
      k(3032, 0.19, -0.795, -0.04), k(3033, 0.055, -0.45, -0.25),
      k(3210, 0.08, -0.35, -0.48), k(3310, 0.02, -0.56, -0.26),
      k(3390, 0.08, -0.76, 0.02), k(3520, 0.12, -0.41, 0.36),
      k(3620, 0.20, -0.41, 0.32), k(3720, 0.09, -0.79, 0.15),
      k(3880, 0.055, -0.78, 0.24), k(4000, 0.05, -0.80, 0.22)])
    toes = curve(ms, [
      k(3032, 0, 0, 0), k(3033, 62, 60, 0), k(3220, 12, 66, 0),
      k(3380, 61, 34, 0), k(3530, 30, 7, 0), k(3680, 88, 22, 0),
      k(3790, 148, 26, 0), k(4000, 139, 17, 0)])
  for i, side in ["R_", "L_"]:
    let
      foot = rig[side & "Foot"]
      sign = if i == 0: -1'f else: 1'f
    discard reach(rig[side & "UpperLeg"], rig[side & "LowerLeg"], foot,
      if i == 0: right else: left, vec3(sign*0.24, 0, 1), rotateY(rad(pelvis.x)), ms)
    foot.orient(vec3(pelvis.x + sign * 10, toes[i], sign * 3), ms)

  # The wrist travels from behind the shoulder to screen left. At the cut
  # draw it back for the lunge, then bring the blade through to camera.
  let
    swordArm = curve(ms, [
      k(0, -0.09, -0.448, 0.04), k(1765, -0.10, -0.447, 0.03),
      k(1766, -0.054, 0.175, -0.18), k(2030, -0.065, 0.20, -0.19),
      k(2140, -0.21, 0.285, -0.11), k(2240, -0.4, 0.197, 0.09),
      k(2340, -0.45, 0.195, 0.055), k(2480, -0.45, 0.164, 0.09),
      k(2660, -0.22, 0.075, 0.343), k(2820, -0.042, -0.07, 0.406),
      k(3032, 0.038, -0.261, 0.34),
      k(3033, -0.353, -0.053, -0.182), k(3180, -0.33, 0.179, -0.26),
      k(3330, -0.128, 0.09, -0.383), k(3500, -0.335, 0.024, -0.256),
      k(3610, -0.423, -0.012, -0.155), k(3690, -0.307, 0.19, 0.119),
      k(3760, -0.31, -0.075, -0.076), k(4000, -0.37, -0.041, -0.137)])
    freeArm = curve(ms, [
      k(0, 0.106, -0.445, 0.02), k(1765, 0.11, -0.444, 0.03),
      k(1766, 0.093, -0.445, -0.01), k(2350, 0.094, -0.443, 0.045),
      k(2850, 0.21, -0.4, 0.052), k(3032, 0.214, -0.397, 0.065),
      k(3033, 0.048, -0.146, 0.37), k(3200, 0.12, -0.166, 0.352),
      k(3340, 0.17, -0.32, 0.228), k(3500, 0.31, 0.045, 0.293),
      k(3610, 0.37, 0.146, 0.19), k(3700, 0.3, -0.18, 0.229),
      k(3790, 0.32, -0.154, -0.244), k(4000, 0.326, -0.1, -0.255)])
    pole = curve(ms, [
      k(1765, -0.2, -1, -0.85), k(1766, -1, 0.53, 0.7),
      k(2170, -1, 0.4, 0.55), k(2280, -0.2, -0.4, -1),
      k(2520, -0.6, -0.7, -1), k(2800, -0.35, -1, -0.5),
      k(3032, -0.46, -1, -0.6), k(3033, -0.32, 1, 0.2),
      k(3250, -0.57, 1, 0.14), k(3440, -0.2, 0.8, 0.22),
      k(3630, -0.56, 1, 0.32), k(4000, -0.08, 0.96, 0.6)])
    facing = rotateY(rad(chest.x))
    free = reach(rig["L_UpperArm"], rig["L_LowerArm"], rig["L_Hand"],
      freeArm, vec3(0.79, -0.25, -0.9), facing, ms)
    wrist = rig["R_Hand"]
    forearm = reach(rig["R_UpperArm"], rig["R_LowerArm"], wrist,
      swordArm, pole, facing, ms)
  rig["L_Hand"].rotateTo(free * axes(rig["L_Hand"].rest) * rotateX(0.5'f), ms)

  # Azimuth in the picture plane, elevation towards the lens, blade roll.
  let
    blade = curve(ms, [
      k(1765, -136, -18, 0), k(1766, -48, -6, 0),
      k(2040, -45, -8, 0), k(2160, -16, -29, -24),
      k(2210, 7, -56, -34), k(2250, 57, -74, -8),
      k(2310, 138, -29, 7), k(2380, 146, -5, 12),
      k(2475, 145, 2, 15), k(2580, 102, 27, 11),
      k(2700, 73, 53, 0), k(2850, 102, 36, 14), k(3032, 78, 16, 3),
      k(3033, 219, -10, -20), k(3210, 193, -27, 5),
      k(3330, 190, 27, 5), k(3410, 190, 80, 8),
      k(3540, 188, 50, 10), k(3630, 192, 45, 5),
      k(3710, 258, 58, -8), k(3770, 317, 12, -12),
      k(3890, 311, 5, -5), k(4000, 303, 16, -2)])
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

proc animate*(root, sword: Node) =
  let clip = AnimationClip(name: "Draw", duration: 4)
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
  rig["R_Thumb1"].node.rot = quat(rotateX(-0.84'f) * rotateY(0.05'f))
  rig["R_Thumb2"].node.rot = quat(rotateY(-0.92'f) * rotateZ(-0.34'f))
  rig["R_Thumb3"].node.rot = quat(rotateY(-0.54'f))
  let translation = AnimationChannel(target: rig["C_Hips"].node,
    path: AnimTranslation, interpolation: aiLinear)
  clip.channels.add translation
  for frame in 0 .. 240:
    let ms = frame * 1000 div 60
    if ms == 1766 or ms == 3033: rig.pose(translation, ms - 1)
    rig.pose(translation, ms)
  # Ease the wrist roll over neighbouring samples, without smearing a cut.
  for name in ["R_LowerArm", "R_Hand"]:
    let channel = rig[name].track
    for pass in 0 ..< 2:
      let q = channel.valuesQuat
      for i in 1 ..< q.high:
        if channel.times[i] - channel.times[i-1] > 0.01 and
            channel.times[i+1] - channel.times[i] > 0.01:
          channel.valuesQuat[i] = nlerp(q[i], nlerp(q[i-1], q[i+1], 0.5), 0.5)
  for bone in rig.values:
    if bone.track.times.len > 0:
      clip.channels.add bone.track
      bone.node.rot = bone.node.baseRot
      bone.node.pos = bone.node.basePos
  root.updateTransforms()
