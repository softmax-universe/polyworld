## Bake the cut into the same glTF animation as the sword. Each column
## of this strip follows the blade a little later than the previous one.
import std/math, gltf, pixie, vmath
import katana, motion

const
  Start = 3430
  Finish = 3810
  Segments = 32
  Rows = 10
  Frames = (Finish - Start) div CutStep

proc streak(): Image =
  # Distance behind the live edge runs across the texture. The bright
  # filament rides at the tip, with a softer wash towards the guard.
  result = newImage(256, 128)
  for x in 0 ..< result.width:
    let
      age = x.float32 / (result.width - 1).float32
      fade = 1 - age
      width = 0.009'f + 0.036'f * fade * (1 - exp(-age * 32))
    for y in 0 ..< result.height:
      let
        v = y.float32 / (result.height - 1).float32
        d = v - 0.8'f
        core = exp(-pow(d / width, 2'f))
        glow = exp(-abs(d) * 14) * (1 - exp(-age * 40))
        veil = exp(-pow((d + 0.15'f) * 4, 2'f))
        glint = exp(-pow((d + 0.108'f - 0.05'f * age) * 115, 2'f))
        alpha = min(1'f, (core * 2 + glow * 0.74 +
          veil * 0.42 + glint * 0.66) * fade * (1 - age*age))
      result[x, y] = color(1, 0.40 + 0.22*glow + 0.38*core,
        0.04 + 0.13*glow + 0.79*core, alpha).rgbx

proc addTrail*(root, sword: Node) =
  let clip = root.animations[0]
  var path: array[Frames + 1, array[2, Vec3]]
  for i in 0 .. Frames:
    # Sample after IK, wrist smoothing and grip offsets have been applied.
    clip.applyClipAt((Start + i * CutStep).float32 / 1000)
    root.updateTransforms()
    let
      local = inverse(root.mat) * sword.mat
      inner = local * bladeCenter(0.26)
      tip = local * bladeCenter(1)
    path[i] = [inner, inner + (tip - inner) / 0.8]
  for channel in clip.channels:
    channel.target.rot = channel.target.baseRot
    channel.target.pos = channel.target.basePos

  let
    skin = Skin(name: "Blade history")
    mesh = Primitive(mode: TrianglesMode, material: Material(name: "Afterglow",
      unlit: true, doubleSided: true, alphaMode: BlendAlphaMode,
      baseColor: streak(), baseColorFactor: color(1, 1, 1, 1)))
    ribbon = Node(name: "Sword trail", visible: true, scale: vec3(1),
      rot: quat(0, 0, 0, 1), skin: skin,
      mesh: Mesh(name: "Sword trail", primitives: @[mesh]))
  for i in 0 .. Segments:
    let u = i.float32 / Segments.float32
    for j in 0 .. 1:
      let
        index = skin.joints.len.uint16
        rest = vec3(u, j.float32, 0)
        joint = Node(name: "Trail " & $index, visible: true, scale: vec3(1),
          rot: quat(0, 0, 0, 1), pos: vec3(0, 1, 0))
        # The player fits the camera to the first posed mesh bounds.
        # Park all vertices together inside the torso before the stroke.
        track = AnimationChannel(target: joint, path: AnimTranslation,
          interpolation: aiLinear, times: @[(Start - CutStep).float32 / 1000],
          valuesVec3: @[joint.pos])
      for frame in 0 .. Frames:
        # Close the strip onto the live edge as the wrist comes to rest.
        let
          remaining = clamp((Frames - frame).float32 / 21, 0'f, 1'f)
          delay = u * min(frame, Segments).float32 * remaining * remaining * (3 - 2 * remaining)
          sample = max(0'f, frame.float32 - delay)
          a = sample.int
        track.times.add (Start + frame * CutStep).float32 / 1000
        track.valuesVec3.add mix(path[a][j], path[min(a + 1, Frames)][j],
          sample - a.float32)
      clip.channels.add track
      ribbon.nodes.add joint
      skin.joints.add joint
      skin.inverseBindMatrices.add translate(-rest)
    # Subdivide the strip across the blade to keep the thin highlight
    # smooth even where adjacent samples turn sharply towards the camera.
    for row in 0 .. Rows:
      let
        v = row.float32 / Rows.float32
        joint = (2 * i).uint16
        n = mesh.points.len.uint16
      mesh.points.add vec3(u, v, 0)
      mesh.normals.add vec3(0, 0, 1)
      mesh.uvs.add vec2(u, v)
      mesh.jointIds.add [joint, joint+1, 0, 0]
      mesh.jointWeights.add vec4(1-v, v, 0, 0)
      if row > 0 and i > 0:
        let a = n - (Rows + 1).uint16
        mesh.indices16.add [a-1, a, n-1, n-1, a, n]
  root.nodes.add ribbon
  root.updateTransforms()
