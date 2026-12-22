## Per-game typed material interfaces. Only Nifty declarations produce slots.
import std/[algorithm, math, strutils, tables]
import nifty/[glsltypes, loader, scripting]
from pixie import Image
from vmath import Vec2, Vec3

const
  MaterialPath* = "materials.nifty"
  InterfacePath* = "polyworld_materials.nifty"
  MaxMaterials = 4096
  MaxShaders = 64
  MaxFields = 64
  MatrixNames* = ["modelMatrix", "viewMatrix", "projectionMatrix",
    "modelViewMatrix", "modelViewProjectionMatrix"]

type
  MaterialDef* = object
    id*: int64
    name*: string
    post*, character*, hud*: bool
    fields*: seq[ShaderUniform]
  MaterialValue* = object
    integer*: int32
    numbers*: array[4, float32]
  MaterialInstance* = ref object
    definition*: int
    values*: seq[MaterialValue]
  MeshVertex* = object
    position*, normal*: Vec3
    uv*: Vec2
  BufferGeometry* = ref object
    vertices*: seq[MeshVertex]
    indices*: seq[uint32]
    sealed*: bool
  MaterialLibrary* = ref object
    geometries*: seq[BufferGeometry]
    textures*: seq[Image]
    vertexCount*, indexCount*, pixelCount*: int
    definitions*: seq[MaterialDef]
    instances*: seq[MaterialInstance]

proc definitions(stages: openArray[ShaderSource]): seq[MaterialDef] =
  # Only stages using the model renderer's transform opt into skinning.
  # Existing mesh materials may have unrelated names such as toonColor.
  var characters: seq[int64]
  for stage in stages:
    if stage.file == MaterialPath and stage.stage == shaderVertex:
      for u in stage.uniforms:
        if u.name == "toonModel": characters.add stage.id
  for stage in stages:
    if stage.file != MaterialPath: continue
    if result.len == 0 or result[^1].id != stage.id:
      if result.len >= MaxShaders: raise newException(ScriptError, "Too many material shaders")
      result.add MaterialDef(id: stage.id, name: stage.name, character: stage.id in characters)
    for u in stage.uniforms:
      # The character renderer owns these per-pose and per-primitive
      # uniforms. They must never become script-writable slots.
      if result[^1].character and u.name.startsWith("toon"):
        let expected = case u.name
          of "toonModel", "toonView", "toonProj", "toonJointMatrices": gMat4
          of "toonNormalMatrix": gMat3
          of "toonUseSkinning": gBool
          of "toonBaseColorTexture", "toonEmissiveTexture": gSampler2D
          of "toonBaseColorFactor": gVec4
          of "toonEmissiveFactor", "toonCameraPosition": gVec3
          of "toonAlphaCutoff": gFloat
          else: raise newException(ScriptError, "Unknown character uniform " & u.name)
        if u.kind != expected or u.arrayLen != (if u.name == "toonJointMatrices": 128 else: 0):
          raise newException(ScriptError, "Wrong character uniform type for " & u.name)
        continue
      if result[^1].character and (u.name in MatrixNames or u.name in ["sceneColor","sceneDepth","hudColor"]):
        raise newException(ScriptError, "Character materials use toonModel, toonView and toonProj")
      if u.name in MatrixNames:
        if u.kind != gMat4 or u.arrayLen != 0:
          raise newException(ScriptError, u.name & " must be Uniform[Mat4]")
        continue
      if u.name in ["sceneColor", "sceneDepth"]:
        if u.kind != gSampler2D or u.arrayLen != 0:
          raise newException(ScriptError, u.name & " must be Uniform[Sampler2D]")
        result[^1].post = true
        if result[^1].hud: raise newException(ScriptError, "Sample the scene or the HUD in one material, not both")
        continue
      if u.name == "hudColor":
        if u.kind != gSampler2D or u.arrayLen != 0:
          raise newException(ScriptError, "hudColor must be Uniform[Sampler2D]")
        result[^1].hud = true
        if result[^1].post: raise newException(ScriptError, "Sample the scene or the HUD in one material, not both")
        continue
      if u.name == "materialToken":
        raise newException(ScriptError, "Reserved ShaderMaterial handle field " & u.name)
      if u.kind notin {gInt, gBool, gFloat, gVec2, gVec3, gVec4, gSampler2D} or u.arrayLen != 0:
        raise newException(ScriptError, "Unsupported ShaderMaterial uniform " & stage.name & "." & u.name)
      if u notin result[^1].fields:
        if result[^1].fields.len >= MaxFields:
          raise newException(ScriptError, "Too many uniforms on " & stage.name)
        result[^1].fields.add u
  result.sort(proc(a,b: MaterialDef): int = cmp(a.name,b.name))
  for d in result.mitems:
    d.fields.sort(proc(a,b: ShaderUniform): int = cmp(a.name,b.name))
    var kinds: set[ShaderStage]
    for stage in stages:
      if stage.id == d.id: kinds.incl stage.stage
    if kinds != {shaderVertex, shaderFragment}:
      raise newException(ScriptError, d.name & " needs vertex and fragment stages")

proc materialLibrary*(stages: openArray[ShaderSource]): MaterialLibrary =
  let defs = definitions(stages)
  if defs.len > 0: result = MaterialLibrary(definitions: defs)

proc sameLayout*(a, b: MaterialLibrary): bool =
  a == b or (a != nil and b != nil and a.definitions == b.definitions)

const MaterialPrelude = staticRead("nifty_materials.nifty")

proc addMaterialBindings*(scripts: var OrderedTable[string, string], limits: Limits,
    previousSource = "", previousApi = "") =
  ## Only inspect a dedicated, self-contained shader module from this pack.
  ## The generated module goes through the same checks as other game scripts.
  if MaterialPath notin scripts: return
  if InterfacePath in scripts:
    raise newException(ScriptError, "Reserved game module " & InterfacePath)
  var requested = false
  for text in scripts.values:
    if "polyworld_materials" in text: requested = true
  if not requested: return
  let source = scripts[MaterialPath]
  if previousApi.len != 0 and previousSource == source:
    scripts[InterfacePath] = previousApi
    return
  discard validateScriptSource(source, limits, MaterialPath)
  let stages = compileShaders(source, MaterialPath,
    resolver = proc(parent, request: string, bare: bool): ImportSource =
      raise newException(ScriptError, "Use shaderlib inside " & MaterialPath))
  var api = MaterialPrelude
  for d in definitions(stages):
    let
      prefix = d.name.capitalizeAscii
      uniforms = prefix & "Uniforms"
      typ = "ShaderMaterial[" & uniforms & "]"
      shader = "materials." & d.name & ".id"
    api.add "\nobject " & uniforms & " =\n  materialToken: int\n"
    api.add "proc new" & prefix & "Material(): " & typ & " =\n" &
      "  return " & typ & "(" & uniforms & "(materialNew(" & shader & ")))\n"
    for i, u in d.fields:
      let args = "(u.materialToken, " & shader & ", " & $i & ", "
      var valueType, call: string
      case u.kind
      of gSampler2D:
        valueType = "Texture"
        call = "materialTexture" & args & "v.token)"
      of gBool:
        valueType = "bool"
        call = "materialBool" & args & "v)"
      of gInt:
        valueType = "int"
        call = "materialInt" & args & "v)"
      of gFloat:
        valueType = "float64"
        call = "materialFloat" & args & "v)"
      of gVec2, gVec3, gVec4:
        valueType = "UniformVec" & $u.kind.width
        call = "materialVec" & $u.kind.width & args & "v.x, v.y"
        if u.kind.width >= 3: call.add ", v.z"
        if u.kind.width >= 4: call.add ", v.w"
        call.add ")"
      else: raiseAssert "unvalidated material field"
      api.add "proc set" & u.name.capitalizeAscii & "(u: " & uniforms & ", v: " &
        valueType & ") =\n  discard " & call & "\n"
  scripts[InterfacePath] = api

proc instance*(lib: MaterialLibrary, token: int64): MaterialInstance =
  if lib == nil or token < 1 or token > lib.instances.len:
    raise newException(ScriptError, "Invalid ShaderMaterial handle")
  lib.instances[token.int-1]

proc checkPass*(lib: MaterialLibrary, token: int64, post: bool, character = false, hud = false) =
  let m = lib.instance(token)
  if lib.definitions[m.definition].character != character:
    raise newException(ScriptError, "Character materials require a skinned model")
  if lib.definitions[m.definition].hud != hud:
    raise newException(ScriptError, "Declare hudColor only on a material passed to renderHud")
  if lib.definitions[m.definition].post != post:
    raise newException(ScriptError, "Declare sceneColor or sceneDepth only on a post-process material")

proc create*(lib: MaterialLibrary, shader: int64): int64 =
  if lib != nil:
    if lib.instances.len >= MaxMaterials: raise newException(ScriptError, "Material limit reached")
    for i, d in lib.definitions:
      if d.id == shader:
        lib.instances.add MaterialInstance(definition: i, values: newSeq[MaterialValue](d.fields.len))
        return lib.instances.len
  raise newException(ScriptError, "Unknown material shader")

proc write(lib: MaterialLibrary, token, shader, slot: int64, kind: GType, v: MaterialValue) =
  let item = lib.instance(token)
  let d = addr lib.definitions[item.definition]
  if shader != d.id or slot < 0 or slot >= d.fields.len or d.fields[slot].kind != kind:
    raise newException(ScriptError, "Invalid ShaderMaterial uniform or type")
  item.values[slot] = v

proc checkTextures*(lib: MaterialLibrary) =
  ## Reject a broken setup before a reload can replace the live scene.
  if lib == nil: return
  for m in lib.instances:
    let d = addr lib.definitions[m.definition]
    for i, field in d.fields:
      if field.kind == gSampler2D and m.values[i].integer == 0:
        raise newException(ScriptError, "Missing texture for " & d.name & "." & field.name)

proc checkedFloat*(x: float64): float32 =
  if classify(x) in {fcInf, fcNegInf, fcNan} or abs(x) > 3.4028234663852886e38:
    raise newException(ScriptError, "Material value outside finite float32")
  x.float32

proc addSetter(host: var Host, library: proc(): MaterialLibrary, kind: GType) =
  var params = @[IntValue, IntValue, IntValue]
  let suffix = case kind
    of gInt: "Int"
    of gBool: "Bool"
    of gFloat: "Float"
    else: "Vec" & $kind.width
  for i in 0 ..< kind.width:
    params.add(if kind == gInt: IntValue elif kind == gBool: BoolValue else: FloatValue)
  host.addFunction("material" & suffix, params, IntValue,
    proc(a: openArray[Value]): Value =
      var v: MaterialValue
      case kind
      of gInt:
        let n = a[3].asInt
        if n < int32.low or n > int32.high: raise newException(ScriptError, "Uniform outside int32")
        v.integer = n.int32
      of gBool: v.integer = a[3].asBool.int32
      else:
        for i in 0 ..< kind.width:
          v.numbers[i] = checkedFloat(a[3+i].asFloat)
      library().write(a[0].asInt, a[1].asInt, a[2].asInt, kind, v)
      value(0))

proc installMaterials*(host: var Host, library: proc(): MaterialLibrary) =
  host.addFunction("materialTexture", 4, proc(a: openArray[int64]): int64 =
    let lib = library()
    if lib == nil or a[3] < 1 or a[3] > lib.textures.len:
      raise newException(ScriptError, "Invalid Texture handle")
    lib.write(a[0], a[1], a[2], gSampler2D, MaterialValue(integer: a[3].int32))
    0)
  for kind in [gInt, gBool, gFloat, gVec2, gVec3, gVec4]:
    host.addSetter(library, kind)
