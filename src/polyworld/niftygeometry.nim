## Setup-only geometry and texture builders. Shared resources belong to the
## same library as the material slots, including across shader-only reloads.
import nifty/scripting, pixie, pixie/fileformats/png
from pixie/internal import toStraightAlpha
from images import decodeTexturePng
import niftymaterials, nifty2d, niftygraph

const
  MaxGeometries = 1024
  MaxVertices = 262144
  MaxIndices = 1048576
  MaxTextures = 128
  MaxTextureSide = 2048
  MaxPixels = 4194304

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

proc installGeometry*(host: var Host, graph: SceneGraph, graphics: Graphics2D,
    setupLibrary: proc(): MaterialLibrary, charge: proc(work: int64),
    readAsset: proc(path: string): string) =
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
    lib.pixelCount += img.data.len
    lib.textures.len)

  host.addFunction("materialLoadTexture", 1, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    let bytes = readAsset(graph.literal(a[0]))
    let info = decodePngDimensions(bytes)
    lib.checkSize(info.width, info.height)
    charge(info.width * info.height)
    let img = decodeTexturePng(bytes)
    lib.textures.add img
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
  host.addFunction("materialHud", 2, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    lib.checkPass(a[1], false, hud = true)
    if a[0] != 0: lib.geometry(a[0]).seal()
    graph.hud.mesh = a[0].int
    graph.hud.material = a[1].int
    0)
  host.addFunction("materialMesh", 2, proc(a: openArray[int64]): int64 =
    let lib = setupLibrary()
    lib.checkPass(a[1], false)
    lib.geometry(a[0]).seal()
    graph.primitive(DrawCommand(kind: DrawBufferGeometryCmd, geometryId: a[0].int,
      meshMaterial: a[1].int)))
