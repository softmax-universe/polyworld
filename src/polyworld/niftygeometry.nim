## Setup-only geometry and texture builders. Shared resources belong to the
## same library as the material slots, including across shader-only reloads.
import std/tables
import nifty/scripting, pixie, gltf, pixie/fileformats/png
from pixie/internal import toStraightAlpha
from images import decodeTexturePng
import niftymaterials, nifty2d, niftygraph

const
  MaxGeometries = 1024
  MaxVertices = 1048576
  MaxIndices = 4194304
  MaxTextures = 128
  MaxTextureSide = 2048
  MaxPixels = 33554432

proc geometry(lib: MaterialLibrary, id: int64): BufferGeometry =
  if id < 1 or id > lib.geometries.len:
    raise newException(ScriptError, "Invalid BufferGeometry handle")
  lib.geometries[id - 1]

proc writable(lib: MaterialLibrary, id: int64): BufferGeometry =
  result = lib.geometry(id)
  if result.sealed:
    raise newException(ScriptError, "BufferGeometry is sealed after its first mesh")

proc vertex(lib: MaterialLibrary, args: openArray[Value]): var MeshVertex =
  let geo = lib.writable(args[0].asInt)
  let i = args[1].asInt
  if i < 0 or i >= geo.vertices.len:
    raise newException(ScriptError, "BufferGeometry vertex out of range")
  geo.vertices[i]

proc seal(geo: BufferGeometry) =
  if geo.sealed: return
  for v in geo.vertices:
    if v.position.x.isNaN:
      raise newException(ScriptError, "Missing BufferGeometry vertex position")
  for i in geo.indices:
    if i == uint32.high:
      raise newException(ScriptError, "Missing BufferGeometry index")
  geo.sealed = true

proc checkSize(lib: MaterialLibrary, width, height: int) =
  if lib.textures.len >= MaxTextures or width notin 1..MaxTextureSide or
      height notin 1..MaxTextureSide or width * height > MaxPixels - lib.pixelCount:
    raise newException(ScriptError, "Texture storage limit reached")

proc bakedGeometry(root: Node, name: string): BufferGeometry =
  ## Copy every triangle primitive below a named node. Shaders receive
  ## TEXCOORD_1 as uv1, so a bake can carry light or motion weights.
  let node = root[name]
  if node == nil: raise newException(ScriptError, "Missing GLB mesh " & name)
  result = BufferGeometry()
  for child in node.walkNodes:
    if child.mesh == nil: continue
    for p in child.mesh.primitives:
      if p.mode != TrianglesMode: continue
      let base = result.vertices.len
      for i, point in p.points:
        result.vertices.add MeshVertex(position: point,
          normal: if i < p.normals.len: p.normals[i] else: vec3(0, 0, 1),
          uv: if i < p.uvs.len: p.uvs[i] else: vec2(0, 0),
          uv1: if i < p.uvs1.len: p.uvs1[i] else: vec2(0, 0))
      for i in p.indices16: result.indices.add (base + i.int).uint32
      for i in p.indices32: result.indices.add (base + i.int).uint32
      if p.indices16.len + p.indices32.len == 0:
        for i in 0 ..< p.points.len: result.indices.add (base + i).uint32

proc installGeometry*(host: var Host, graph: SceneGraph, graphics: Graphics2D,
    setupLibrary: proc(): MaterialLibrary, charge: proc(work: int64),
    readAsset: proc(path: string): string,
    readScene: proc(path: string): Node) =
  host.addFunction("materialCharacter", 2, proc(a: openArray[int64]): int64 =
    setupLibrary().checkPass(a[1], false, character = true)
    graph.setCharacterMaterial(a[0], a[1])
    0)
  host.addFunction("materialImage", 1, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    let img = graphics.surfaceImage(a[0])
    lib.checkSize(img.width, img.height)
    charge(img.data.len)
    let snapshot = img.copy()
    snapshot.data.toStraightAlpha()
    lib.textures.add snapshot
    lib.tiled.add false
    lib.pixelCount += img.data.len
    lib.textures.len)

  host.addFunction("materialLoadTexture", 2, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    let bytes = readAsset(graph.literal(a[0]))
    let info = decodePngDimensions(bytes)
    lib.checkSize(info.width, info.height)
    # Decoding runs natively, unlike the per-pixel work of a script drawing.
    charge(info.width * info.height div 16)
    let img = decodeTexturePng(bytes)
    lib.textures.add img
    lib.tiled.add a[1] != 0
    lib.pixelCount += img.data.len
    lib.textures.len, workUnits = 1000)

  host.addFunction("materialGeometry", 2, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    let n = a[0]
    let count = a[1]
    if lib.geometries.len >= MaxGeometries or n < 3 or n > MaxVertices - lib.vertexCount or
        count < 0 or count > MaxIndices - lib.indexCount:
      raise newException(ScriptError, "BufferGeometry size outside limits")
    if count mod 3 != 0 or (count == 0 and n mod 3 != 0):
      raise newException(ScriptError, "Expected complete BufferGeometry triangles")
    charge(n + count)
    let geo = BufferGeometry(vertices: newSeq[MeshVertex](n.int),
      indices: newSeq[uint32](count.int))
    for v in geo.vertices.mitems:
      v.position.x = NaN.float32
      v.normal.z = 1
    for i in geo.indices.mitems: i = uint32.high
    lib.vertexCount += n.int
    lib.indexCount += count.int
    lib.geometries.add geo
    lib.geometries.len)

  host.addFunction("materialLoadGeometry", 2, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    let geo = readScene(graph.literal(a[0])).bakedGeometry(graph.literal(a[1]))
    if lib.geometries.len >= MaxGeometries or geo.vertices.len notin 3 .. MaxVertices - lib.vertexCount or
        geo.indices.len > MaxIndices - lib.indexCount or geo.indices.len mod 3 != 0:
      raise newException(ScriptError, "BufferGeometry size outside limits")
    charge((geo.vertices.len + geo.indices.len) div 16)
    geo.seal()
    lib.vertexCount += geo.vertices.len
    lib.indexCount += geo.indices.len
    lib.geometries.add geo
    lib.geometries.len, workUnits = 1000)

  const xyz = [IntValue, IntValue, FloatValue, FloatValue, FloatValue]
  host.addFunction("materialPosition", xyz, IntValue, proc(a: openArray[Value]): Value =
    setupLibrary().vertex(a).position = vec3(checkedFloat(a[2].asFloat),
      checkedFloat(a[3].asFloat), checkedFloat(a[4].asFloat))
    value(0))
  host.addFunction("materialNormal", xyz, IntValue, proc(a: openArray[Value]): Value =
    setupLibrary().vertex(a).normal = vec3(checkedFloat(a[2].asFloat),
      checkedFloat(a[3].asFloat), checkedFloat(a[4].asFloat))
    value(0))
  host.addFunction("materialUV", [IntValue, IntValue, FloatValue, FloatValue], IntValue,
    proc(a: openArray[Value]): Value =
      setupLibrary().vertex(a).uv = vec2(checkedFloat(a[2].asFloat), checkedFloat(a[3].asFloat))
      value(0))
  host.addFunction("materialIndex", 3, proc(a: openArray[int64]): int64 =
    let geo = setupLibrary().writable(a[0])
    if a[1] < 0 or a[1] >= geo.indices.len or a[2] < 0 or a[2] >= geo.vertices.len:
      raise newException(ScriptError, "BufferGeometry index out of range")
    geo.indices[a[1]] = a[2].uint32
    0)
  host.addFunction("materialMesh", 2, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    lib.checkPass(a[1], false)
    lib.geometry(a[0]).seal()
    graph.primitive(DrawCommand(kind: DrawBufferGeometryCmd, geometryId: a[0].int,
      meshMaterial: a[1].int)))
