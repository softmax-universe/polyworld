## The shared GLB writer exports skeleton channels, but skips morph targets
## and weights. Append just the native Blink shape needed for this shot.
import std/json, flatty/binny, vmath, polyworld_anime/faces

proc addBlink*(path: string, face: FacePlayer) =
  let
    blink = face.spec.presets[face.presetIndex("Blink")].binds
    glb = readFile(path)
    jsonEnd = 20 + glb.readUint32(12).int
    doc = parseJson(glb[20 ..< jsonEnd])
    animation = doc["animations"][0]
  doAssert blink.len == 1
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
  mesh["extras"] = %*{"targetNames": ["Blink"]}
  mesh["weights"] = %*[1.0]
  for i, primitive in face.node.mesh.primitives:
    let shape = primitive.morphTargets[blink[0].index]
    var target = newJObject()
    for (attribute, deltas) in {"POSITION": shape.positionDeltas,
                              "NORMAL": shape.normalDeltas}.items:
      if deltas.len == 0: continue
      var flat: seq[float32]
      for v in deltas: flat.add [v.x, v.y, v.z]
      target[attribute] = %accessor(flat, 3)
    mesh["primitives"][i]["targets"] = %*[target]

  let
    times = accessor([0'f, 0.22, 0.25, 0.29, 0.34, 0.38, 4])
    weights = accessor([1'f, 1, 0.88, 0.44, 0.08, 0, 0])
  animation["channels"].add %*{"sampler": animation["samplers"].len,
    "target": {"node": index, "path": "weights"}}
  animation["samplers"].add %*{"input": times, "output": weights, "interpolation": "LINEAR"}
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
