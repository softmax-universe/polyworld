## Author the four-second take on the canonical Polyworld Anime rig.
## Positions and IK goals are in metres, angles in degrees, times in ms.
import std/[math, tables], gltf, vmath

const
  CutStep* = 5
  GripTime = 1850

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

proc legs(rig: Rig, yaw: float32, ms: int) =
  if ms < 3033:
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
    return

  # Airborne, rotate each knee as a hinge. An ankle target crossing the
  # knee pole on the backswing would reverse the bend. Key thigh pitch,
  # knee flexion and ankle extension in one continuous plane per leg.
  let
    right = curve(ms, [
      k(3033, -56, 123, 19), k(3133, -32, 55, 18),
      k(3200, -16, 26, 16), k(3266, -53, 114, 19),
      k(3333, -52, 73, 24), k(3400, -37, 42, 50),
      k(3466, -25, 36, 48), k(3566, -30, 61, 31),
      k(3616, -31, 68, 31), k(3666, 62, 112, 38),
      k(3700, 86, 130, 44), k(3733, 97, 124, 51),
      k(3833, 99, 123, 52), k(4000, 88, 135, 50)])
    left = curve(ms, [
      k(3033, -28, 125, 16), k(3133, -3, 119, 19),
      k(3200, 9, 98, 21), k(3266, -35, 135, 16),
      k(3333, -38, 135, 17), k(3400, -56, 128, 29),
      k(3466, -85, 109, 2), k(3533, -97, 105, 6),
      k(3600, -108, 116, 10), k(3625, -103, 104, 23),
      k(3666, -14, 19, 25), k(3700, -29, 11, 22),
      k(3733, -39, 24, 20), k(3833, -43, 32, 18),
      k(3900, -51, 49, 21), k(4000, -46, 45, 21)])
    # World yaw of the two knees and the inward angle of the right toe.
    # Lead with the left knee, then fold the right heel behind the hip.
    direction = curve(ms, [
      k(3033, 32, 30, 0), k(3200, -18, 4, 0), k(3300, -72, -60, 0),
      k(3400, -110, -86, 0), k(3500, -123, -102, 0),
      k(3600, -137, -113, 0), k(3633, -180, -131, 0),
      k(3666, -268, -254, 0), k(3700, -302, -273, 9),
      k(3800, -315, -286, 17), k(4000, -312, -280, 16)])
  for i, side in ["R_", "L_"]:
    let
      angles = [right, left][i]
      plane = rotateY(rad(direction[i]))
      thigh = plane * rotateX(rad(angles.x))
      shin = thigh * rotateX(rad(angles.y))
      toeIn = if i == 0: direction.z else: 0'f
      boot = shin * rotateX(rad(angles.z)) * rotateY(rad(toeIn))
    for (name, rotation) in {"UpperLeg": thigh, "LowerLeg": shin, "Foot": boot}.items:
      let bone = rig[side & name]
      bone.rotateTo(rotation * axes(bone.rest), ms)

proc pose(rig: Rig, rootTrack: AnimationChannel, ms: int) =
  # Cut to the lunge at 3.033 seconds. The angles stay unwrapped to
  # carry the momentum through the full airborne rotation.
  let
    hips = rig["C_Hips"]
    lift = curve(ms, [
      k(0, 0, 0, 0), k(1410, 0, 0, 0),
      k(1880, 0.03, -0.012, 0), k(2190, 0.04, -0.028, 0),
      k(2520, 0.02, -0.036, 0), k(2840, -0.02, -0.02, 0),
      k(3032, -0.025, -0.04, 0),
      k(3033, -0.13, 0.22, 0), k(3170, -0.035, 0.06, 0.03),
      k(3240, 0, 0.005, 0.04), k(3420, 0, 0.005, 0),
      k(3550, -0.040, 0.044, 0), k(3680, -0.14, 0.095, 0.05),
      k(3810, -0.20, 0.056, 0.08), k(4000, -0.17, 0.015, 0.1)])
    pelvis = curve(ms, [
      k(0, -3, 0, 0), k(1420, -3, 0, 0), k(1860, 12, 3, -7),
      k(2330, 8, 0, -4), k(2800, -8, -3, 5), k(3032, -5, 0, 4),
      k(3033, 38, 28, -9), k(3200, -6, 18, 0), k(3360, -94, 4, -12),
      k(3520, -132, -7, -8), k(3620, -157, -2, -4), k(3666, -259, 25, 3),
      k(3710, -278, 42, 7), k(3850, -287, 55, 4), k(4000, -295, 50, 2)])
    chest = curve(ms, [
      k(0, -4, 0, 0), k(1420, 4, -2, -1), k(1850, 22, 2, -13),
      k(2060, 18, 4, -12), k(2280, 6, 1, -7), k(2480, 4, -2, -5),
      k(2740, -15, -4, 6), k(3032, -9, 1, 5),
      k(3033, 43, 62, -12), k(3170, 7, 55, -9),
      k(3280, -53, 40, -12), k(3380, -111, 7, -8),
      k(3490, -145, -9, 8), k(3580, -177, 4, 15),
      k(3620, -214, 15, 18), k(3666, -267, 38, 13),
      k(3720, -295, 69, -3), k(3800, -303, 81, -13),
      k(3880, -297, 82, -12), k(4000, -285, 76, -6)])
    head = curve(ms, [
      k(0, -1, 6, 1), k(225, -1, 5, 1), k(520, 0, 0, 0),
      k(1130, 1, -2, -1), k(1500, -3, 0, -3),
      k(1880, 18, 12, -11), k(2060, 11, 12, -10), k(2340, 1, 4, -5),
      k(2500, -6, 0, 0), k(2750, -19, 5, 7), k(3032, -5, 3, 6),
      k(3033, 12, 42, -11), k(3190, -3, 39, 6),
      k(3300, -46, 22, 4), k(3440, -88, 2, 5),
      k(3530, -119, 9, 2), k(3600, -205, 17, -4),
      k(3666, -307, 34, -13), k(3720, -338, 41, -24),
      k(3830, -317, 45, -31), k(4000, -308, 38, -26)])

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

  # The wrist travels from behind the shoulder to screen left. At the cut
  # draw it back for the lunge, then bring the blade through to camera.
  let
    swordArm = curve(ms, [
      k(0, -0.09, -0.448, 0.04), k(1410, -0.10, -0.447, 0.03),
      k(1530, -0.18, -0.30, 0.19), k(1620, -0.244, 0.024, 0.24),
      k(1710, -0.18, 0.214, 0.055), k(1800, -0.083, 0.195, -0.14),
      k(GripTime, -0.054, 0.175, -0.18), k(1930, -0.054, 0.175, -0.18),
      k(2030, -0.10, 0.221, -0.185), k(2130, -0.225, 0.28, -0.112),
      k(2240, -0.37, 0.225, 0.019), k(2350, -0.415, 0.18, 0.055),
      k(2480, -0.45, 0.164, 0.09),
      k(2660, -0.22, 0.075, 0.343), k(2820, -0.042, -0.07, 0.406),
      k(3032, 0.038, -0.261, 0.34),
      k(3033, -0.353, -0.053, -0.182), k(3180, -0.33, 0.179, -0.26),
      k(3330, -0.128, 0.09, -0.383), k(3500, -0.335, 0.024, -0.256),
      # Wind up with the turn, then drive forward through the cut. Keep the
      # hand moving past the hit and let the elbow absorb the recovery.
      k(3580, -0.39, 0.061, -0.20), k(3620, -0.31, 0.16, -0.21),
      k(3670, -0.234, 0.244, -0.247), k(3720, -0.285, 0.176, -0.175),
      k(3780, -0.338, 0.124, 0.067), k(3850, -0.365, 0.011, 0.131),
      k(3910, -0.376, -0.026, 0.08), k(4000, -0.37, 0.057, 0.04)])
    freeArm = curve(ms, [
      k(0, 0.106, -0.445, 0.02), k(1460, 0.11, -0.444, 0.03),
      k(1880, 0.093, -0.445, -0.01), k(2350, 0.094, -0.443, 0.045),
      k(2850, 0.21, -0.4, 0.052), k(3032, 0.214, -0.397, 0.065),
      k(3033, 0.048, -0.146, 0.37), k(3200, 0.12, -0.166, 0.352),
      k(3340, 0.17, -0.32, 0.228), k(3500, 0.31, 0.045, 0.293),
      k(3600, 0.37, 0.146, 0.19), k(3720, 0.3, -0.18, 0.24),
      k(3830, 0.32, -0.154, -0.244), k(3910, 0.27, -0.084, -0.34),
      k(4000, 0.326, -0.1, -0.255)])
    pole = curve(ms, [
      k(1410, -0.2, -1, -0.85), k(1570, -1, -0.6, -0.35),
      k(1690, -1, 0.04, 0.54), k(1850, -1, 0.53, 0.7),
      k(1980, -1, 0.46, 0.69), k(2080, -0.95, -0.37, 0.5),
      k(2190, -0.55, -0.98, 0.08), k(2340, -0.2, -0.4, -1),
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

  # The open hand follows the forearm until it takes the hilt.
  if ms < GripTime: return

  # Azimuth in the picture plane, elevation towards the lens, blade roll.
  let
    blade = curve(ms, [
      k(GripTime, -48, -6, 0), k(1930, -48, -6, 0),
      k(2030, -43, -10, 0), k(2130, -23, -30, -12),
      k(2190, 2, -54, -16), k(2235, 52, -71, -8),
      k(2280, 117, -50, 4), k(2340, 142, -15, 9), k(2400, 146, -4, 12),
      k(2475, 145, 2, 15), k(2580, 102, 27, 11),
      k(2700, 73, 53, 0), k(2850, 102, 36, 14), k(3032, 78, 16, 3),
      k(3033, 219, -10, -20), k(3210, 193, -27, 5),
      k(3330, 190, 27, 5), k(3410, 190, 80, 8),
      k(3540, 188, 54, 10), k(3620, 164, 40, 5),
      k(3666, 172, 19, -3), k(3710, 203, 28, -8),
      k(3760, 261, 49, -12), k(3820, 314, 36, -9),
      k(3870, 334, 11, -4), k(3910, 331, 6, -2),
      k(4000, 308, 16, -2)])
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
  # Sample the draw and the finishing cut more finely than the held poses.
  for frame in 0 ..< 84:
    rig.pose(translation, frame * 1000 div 60)
  for ms in countup(1400, 2499, CutStep):
    rig.pose(translation, ms)
  for frame in 150 ..< 210:
    let ms = frame * 1000 div 60
    if ms == 3033: rig.pose(translation, ms - 1)
    rig.pose(translation, ms)
  for ms in countup(3500, 4000, CutStep):
    rig.pose(translation, ms)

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
  # Ease the wrist roll over neighbouring samples, without smearing a cut.
  for name in ["R_LowerArm", "R_Hand"]:
    let channel = rig[name].track
    for pass in 0 ..< 2:
      let q = channel.valuesQuat
      for i in 1 ..< q.high:
        if channel.times[i] - channel.times[i-1] > 0.002 and
            channel.times[i+1] - channel.times[i] > 0.002:
          channel.valuesQuat[i] = nlerp(q[i], nlerp(q[i-1], q[i+1], 0.5), 0.5)
  for bone in rig.values:
    if bone.track.times.len > 0:
      clip.channels.add bone.track
      bone.node.rot = bone.node.baseRot
      bone.node.pos = bone.node.basePos
  root.attachAtGrip(sword, rig["C_UpperChest"].node, hand.node, translation.times)
