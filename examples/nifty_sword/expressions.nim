## Keep the facial expressions in the same clip as the skeletal motion.
## The shared GLB writer currently exports only the skeletal channels.
import std/json, flatty/binny, vmath, polyworld_anime/faces

const
  # Ember's resting mouth curves up. Press the corners flat as the eyes
  # open, then down slightly as she settles her gaze before the draw.
  Shapes = ["EYE_Close", "MTH_Angry"]
  Keys: array[25, tuple[time: float32, weights: array[Shapes.len, float32]]] = [
    (0.000'f, [1.00'f, 0.16]),
    (0.233'f, [1.00'f, 0.26]),
    (0.267'f, [0.95'f, 0.29]),
    (0.300'f, [0.70'f, 0.32]),
    (0.333'f, [0.38'f, 0.35]),
    (0.367'f, [0.11'f, 0.38]),
    (0.400'f, [0.00'f, 0.40]),
    (0.667'f, [0.00'f, 0.48]),
    (1.000'f, [0.00'f, 0.58]),
    (1.333'f, [0.00'f, 0.76]),
    (1.600'f, [0.00'f, 0.84]),
    (1.766'f, [0.00'f, 0.86]),
    (2.400'f, [0.00'f, 0.86]),
    (2.860'f, [0.13'f, 0.92]),
    (3.480'f, [0.17'f, 0.95]),
    (3.620'f, [0.24'f, 1.00]),
    (4.000'f, [0.15'f, 0.95]),
    (4.320'f, [0.02'f, 0.83]),
    (5.260'f, [0.12'f, 0.93]),
    (5.900'f, [0.23'f, 1.00]),
    (6.460'f, [0.08'f, 0.84]),
    (7.440'f, [0.26'f, 1.00]),
    (7.880'f, [0.03'f, 0.89]),
    (8.080'f, [0.25'f, 1.00]),
    (8.400'f, [0.11'f, 0.78])]

proc addExpressions*(path: string, face: FacePlayer) =
  let
    glb = readFile(path)
    jsonEnd = 20 + glb.readUint32(12).int
    doc = parseJson(glb[20 ..< jsonEnd])
    animation = doc["animations"][0]
  var binary = glb[jsonEnd + 8 .. ^1]

  proc accessor(values: openArray[float32], size = 1): int =
    let
      offset = binary.len
      view = doc["bufferViews"].len
      kind = if size == 1: "SCALAR" else: "VEC3"
    var lo, hi: seq[float32]
    lo = values[0 ..< size]
    hi = lo
    for i, value in values:
      binary.addFloat32(value)
      lo[i mod size] = min(lo[i mod size], value)
      hi[i mod size] = max(hi[i mod size], value)
    doc["bufferViews"].add %*{"buffer": 0, "byteOffset": offset,
      "byteLength": binary.len - offset}
    result = doc["accessors"].len
    doc["accessors"].add %*{"bufferView": view, "componentType": 5126,
      "type": kind, "count": values.len div size, "min": lo, "max": hi}

  var index = -1
  for i in 0 ..< doc["nodes"].len:
    if doc["nodes"][i]["name"].getStr == face.node.name: index = i
  doAssert index >= 0
  let mesh = doc["meshes"][doc["nodes"][index]["mesh"].getInt]
  var indices: array[Shapes.len, int]
  for j, name in Shapes:
    var index = -1
    for i, target in face.spec.targets:
      if target.shapeName == name.shapeName: index = i
    doAssert index >= 0, "Missing Anime face shape " & name
    indices[j] = index
  mesh["extras"] = %*{"targetNames": Shapes}
  mesh["weights"] = %Keys[0].weights
  for i, primitive in face.node.mesh.primitives:
    var targets = newJArray()
    for index in indices:
      let shape = primitive.morphTargets[index]
      var target = newJObject()
      for (attribute, deltas) in {"POSITION": shape.positionDeltas,
                                "NORMAL": shape.normalDeltas}.items:
        if deltas.len == 0: continue
        var flat: seq[float32]
        for v in deltas: flat.add [v.x, v.y, v.z]
        target[attribute] = %accessor(flat, 3)
      targets.add target
    mesh["primitives"][i]["targets"] = targets

  # glTF packs the full set of weights for each time into one scalar stream.
  var times, weights: seq[float32]
  for key in Keys:
    times.add key.time
    weights.add key.weights
  animation["channels"].add %*{"sampler": animation["samplers"].len,
    "target": {"node": index, "path": "weights"}}
  animation["samplers"].add %*{"input": accessor(times),
    "output": accessor(weights), "interpolation": "LINEAR"}
  doc["buffers"][0]["byteLength"] = %binary.len
  var
    encoded = $doc
    output = glb[0 ..< 12]
  while encoded.len mod 4 != 0: encoded.add ' '
  output.addUint32(encoded.len.uint32)
  output.add "JSON"
  output.add encoded
  output.addUint32(binary.len.uint32)
  output.add "BIN\0"
  output.add binary
  output.writeUint32(8, output.len.uint32)
  writeFile(path, output)
