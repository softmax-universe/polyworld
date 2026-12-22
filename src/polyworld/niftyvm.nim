## Sandboxed Polyworld Nifty VM host.
##
## Runs untrusted game logic from a `.zip` package inside a single process
## using Nifty's capability-based scripting API (`nifty/scripting`).
##
## - Zero OS filesystem, network, process, environment, or native FFI access.
## - Virtual module imports resolve strictly inside the game `.zip`.
## - Art assets resolve strictly inside the game `.zip` and mounted art packs.
## - Per-frame `main.nifty` uses scalar numeric/bool inputs and callbacks so
##   Nifty compiles it directly to in-memory ARM64/AMD64 machine code.

import
  std/[hashes, json, math, monotimes, strutils, tables, times],
  nifty/scripting, paddy/common, niftypads, niftyvoice,
  flatty/binny, gltf, nifty2d, niftygraph, niftypack, niftyterrain, niftyeffects, niftyreload
from windy/common import Button, KeyC, KeyQ, KeyE, MouseRight
from pixie/fileformats/svg import parseSvg, newImage
from vmath import mat4, Vec2, vec2, vec3, translate, rotateY, `*`, `-`, `/`, x, y, z, w
import stations, oceans, niftymaterials, niftygeometry, niftyprojection
export nifty2d, niftygraph, niftyvoice

const
  MilliScale* = 1000.0'f32
  MaxLoadedAssets* = 256
  MaxDrawCommandsPerFrame* = 4096
  HudNumberSlots* = 8
  MaxUiWindows* = 16
  MaxUiWidgets* = 128

type
  NiftyVmError* = object of CatchableError

  UiWidgetKind* = enum
    UiSliderWidget
    UiCheckboxWidget
    UiLabelWidget

  UiWindowRecord* = object
    id*: int
    title*: string
    x*, y*, w*, h*: float32
    visible*: bool

  UiWidgetRecord* = object
    id*: int
    windowId*: int
    kind*: UiWidgetKind
    label*: string
    minVal*, maxVal*, value*: int64
    checked*: bool

  AssetRecord* = object
    id*: int
    kind*: PackAssetKind
    packRef*: string
    scale*: float32
    contentHash: Hash
    file*: GltfFile
    clipCount*: int

  FrameInput* = object
    down*, pressed*: set[Button]
    gamepads*: seq[Gamepad]
    captured*, overUi*: bool
    frameIndex*: int64
    dtMilli*: int64
    timeMilli*: int64
    keyUp*: int64
    keyDown*: int64
    keyLeft*: int64
    keyRight*: int64
    keyJump*: int64
    keySprint*: int64
    mouseDeltaXMilli*: int64
    mouseDeltaYMilli*: int64
    mouseScrollMilli*: int64
    mouseLeft*: int64
    mouseRight*: int64

  FrameScene* = object
    skyR*, skyG*, skyB*: uint8
    postMaterial*, postDivisor*: int
    camera*: CameraState
    commands*: seq[DrawCommand]
    hudNumbers*: array[HudNumberSlots, int64]

  InputIds = object
    frameIndex: int
    dtMilli: int
    timeMilli: int
    keyUp: int
    keyDown: int
    keyLeft: int
    keyRight: int
    keyJump: int
    keySprint: int
    mouseDeltaXMilli: int
    mouseDeltaYMilli: int
    mouseScrollMilli: int
    mouseLeft: int
    mouseRight: int

  UiLogEntry* = object
    frame*: int64
    tag*: int64
    value*: int64

  ReloadResult* = object
    ok*: bool
    error*: string
    compileMillis*: float64
    preservedGlobals*: int
    assetsChanged*: bool
    backend*: ScriptBackend
    reloadCount*: int
    reusedRuntime*: bool
    stats*: ReloadStats

  BindingTarget = ref object
    instance: NiftyVm

  NiftyVm* = ref object
    station*: Station
    frameInput: FrameInput
    stationLayers: array[3, int64]
    walked: bool
    ocean*: Ocean
    oceanNode: int64
    flew: bool
    graphics*: Graphics2D
    voice*: VoiceChannel
    graph*: SceneGraph
    effects*: EffectQueue
    terrain*: ScriptTerrain
    target: BindingTarget
    inSetup: bool
    gamePath*: string
    artPackPaths*: seq[string]
    limits*: Limits
    bundle*: PackBundle
    compiler: GameCompiler
    assetStamp: string
    statusFilePath: string
    setupInputs: Table[string, seq[string]]
    finishSetup: bool
    lastReload*: ReloadResult
    assets*: seq[AssetRecord]
    uiWindows*: seq[UiWindowRecord]
    uiWidgets*: seq[UiWidgetRecord]
    recentLogs*: seq[UiLogEntry]
    mainProgram*: Program
    mainRuntime*: Runtime
    mainBackend*: ScriptBackend
    initBackend*: ScriptBackend
    hasInitScript*: bool
    inputIds: InputIds
    scalarGlobalNames: seq[string]
    scene*: FrameScene
    lastWorkUnits*: int64
    lastPeakMemory*: int64
    lastTickMicros*: float64
    compileMillis*: float64
    totalTicks*: int64
    reloadCount*: int
    lastReloadError*: string

proc nativeScriptBackend*(): ScriptBackend =
  ## Select a native backend without silently falling back to the interpreter.
  when defined(arm64):
    Arm64Script
  elif defined(amd64):
    Amd64Script
  else:
    raise newException(NiftyVmError, "Native Nifty gameplay requires AMD64 or ARM64. Use --interpreted on this CPU.")

proc backendLabel*(backend: ScriptBackend): string =
  case backend
  of AutoScript: "Auto"
  of InterpretScript: "Interpreter"
  of Arm64Script: "ARM64 (native)"
  of Amd64Script: "AMD64 (native)"

proc isNativeBackend*(backend: ScriptBackend): bool =
  backend in {Arm64Script, Amd64Script}

proc defaultVmLimits*(): Limits =
  result = defaultLimits()
  result.maxWork = 5_000_000
  result.maxMemoryBytes = 32 * 1024 * 1024
  result.maxOutputBytes = 64 * 1024
  result.maxCallDepth = 64

proc clampByte(v: int64): uint8 {.inline.} =
  if v <= 0: 0'u8
  elif v >= 255: 255'u8
  else: v.uint8

proc milliToFloat(v: int64): float32 {.inline.} =
  v.float32 / MilliScale

proc registerAsset*(vm: NiftyVm, kind: PackAssetKind, packRef: string,
    scale: float32): int =
  ## Validates that `packRef` exists inside the mounted zip archives and
  ## assigns it a bounded integer handle.
  if vm.assets.len >= MaxLoadedAssets:
    raise newException(NiftyVmError, "Exceeded maximum loaded assets (" & $MaxLoadedAssets & ").")
  # Verify asset exists and is readable within sandboxed zip bounds.
  discard vm.bundle.readAssetBytes(packRef, maxBytes = MaxAssetBytes)
  let id = vm.assets.len
  vm.assets.add(AssetRecord(
    id: id,
    kind: kind,
    packRef: packRef,
    scale: max(0.05'f32, min(scale, 100.0'f32)),
    clipCount: 0
  ))
  id

proc readGlbFromBytes*(bytes: string, tag: string): GltfFile =
  ## Packages contain self-contained binary glTF. Keep decoding inside the mount.
  if bytes.len < 20 or bytes[0 ..< 4] != "glTF" or bytes.readUint32(4) != 2 or
      bytes.readUint32(8).int64 != bytes.len:
    raise newException(NiftyPackError, "Invalid binary glTF header: " & tag)
  var document: JsonNode
  var buffers: seq[string]
  var offset = 12
  while offset < bytes.len:
    if bytes.len - offset < 8:
      raise newException(NiftyPackError, "Incomplete GLB chunk: " & tag)
    let length = bytes.readUint32(offset).int64
    let kind = bytes.readUint32(offset + 4)
    offset += 8
    if length > bytes.len - offset:
      raise newException(NiftyPackError, "Invalid GLB chunk length: " & tag)
    let next = offset + length.int
    case kind
    of 0x4e4f534a'u32: document = parseJson(bytes[offset ..< next])
    of 0x004e4942'u32: buffers.add(bytes[offset ..< next])
    else: discard
    offset = next
  if document == nil or document.kind != JObject:
    raise newException(NiftyPackError, "Missing glTF document: " & tag)
  for collection in ["buffers", "images"]:
    if document.hasKey(collection):
      for item in document[collection]:
        if item.kind != JObject: raise newException(NiftyPackError, "Invalid glTF resource")
        if item.hasKey("uri"):
          let uri = item["uri"].getStr()
          let inlineData = if collection == "buffers":
              uri.startsWith("data:application/")
            else:
              uri.startsWith("data:image/png;") or uri.startsWith("data:image/jpeg;") or
                uri.startsWith("data:image/webp;") or uri.startsWith("data:image/ktx2;")
          if not inlineData or ";base64," notin uri:
            raise newException(NiftyPackError, "GLB resources must be embedded: " & tag)
  GltfFile(path: tag, root: loadModelJson(document, "", buffers))

proc registerVirtualModules(host: var Host, bundle: PackBundle, excludeEntry, excludeInit: string) =
  for path, source in bundle.scripts:
    if path == excludeEntry or (excludeInit.len > 0 and path == excludeInit):
      continue
    host.addModule(path, source)

proc runInitScript(vm: NiftyVm, limits: Limits, interpreted: bool) =
  let initPath = vm.bundle.manifest.initScript
  if initPath.len == 0 or initPath notin vm.bundle.scripts:
    return
  vm.hasInitScript = true
  var host = initHost(allowImports = true, allowExterns = false)
  host.registerVirtualModules(vm.bundle, vm.bundle.manifest.entry, initPath)
  host.addFunction(
    "loadCharacter",
    [StringValue, IntValue],
    IntValue,
    proc(args: openArray[Value]): Value =
      let
        packRef = args[0].asString()
        heightMilli = args[1].asInt()
        scale = if heightMilli > 0: milliToFloat(heightMilli) else: 1.8'f32
      value(vm.registerAsset(CharacterAsset, packRef, scale)),
    workUnits = 200
  )
  host.addFunction(
    "loadModel",
    [StringValue, IntValue],
    IntValue,
    proc(args: openArray[Value]): Value =
      let
        packRef = args[0].asString()
        scaleMilli = args[1].asInt()
        scale = if scaleMilli > 0: milliToFloat(scaleMilli) else: 1.0'f32
      value(vm.registerAsset(ModelAsset, packRef, scale)),
    workUnits = 200
  )
  host.addQuery(
    "assetCount",
    0,
    proc(args: openArray[int64]): int64 =
      vm.assets.len.int64,
    workUnits = 1
  )
  host.addFunction(
    "uiWindow",
    [StringValue, IntValue, IntValue, IntValue, IntValue],
    IntValue,
    proc(args: openArray[Value]): Value =
      if vm.uiWindows.len >= MaxUiWindows:
        raise newException(NiftyVmError, "Exceeded maximum UI windows (" & $MaxUiWindows & ").")
      let id = vm.uiWindows.len
      vm.uiWindows.add(UiWindowRecord(
        id: id,
        title: args[0].asString(),
        x: float32(clamp(args[1].asInt(), 0'i64, 4000'i64)),
        y: float32(clamp(args[2].asInt(), 0'i64, 4000'i64)),
        w: float32(clamp(args[3].asInt(), 120'i64, 1600'i64)),
        h: float32(clamp(args[4].asInt(), 80'i64, 1600'i64)),
        visible: true
      ))
      value(id),
    workUnits = 20
  )
  host.addFunction(
    "uiSlider",
    [IntValue, StringValue, IntValue, IntValue, IntValue],
    IntValue,
    proc(args: openArray[Value]): Value =
      if vm.uiWidgets.len >= MaxUiWidgets:
        raise newException(NiftyVmError, "Exceeded maximum UI widgets (" & $MaxUiWidgets & ").")
      let
        winId = int(args[0].asInt())
        lo = args[2].asInt()
        hi = max(lo + 1, args[3].asInt())
        initVal = clamp(args[4].asInt(), lo, hi)
      if winId < 0 or winId >= vm.uiWindows.len:
        raise newException(NiftyVmError, "Invalid UI window id: " & $winId)
      let id = vm.uiWidgets.len
      vm.uiWidgets.add(UiWidgetRecord(
        id: id,
        windowId: winId,
        kind: UiSliderWidget,
        label: args[1].asString(),
        minVal: lo,
        maxVal: hi,
        value: initVal
      ))
      value(id),
    workUnits = 20
  )
  host.addFunction(
    "uiCheckbox",
    [IntValue, StringValue, IntValue],
    IntValue,
    proc(args: openArray[Value]): Value =
      if vm.uiWidgets.len >= MaxUiWidgets:
        raise newException(NiftyVmError, "Exceeded maximum UI widgets (" & $MaxUiWidgets & ").")
      let winId = int(args[0].asInt())
      if winId < 0 or winId >= vm.uiWindows.len:
        raise newException(NiftyVmError, "Invalid UI window id: " & $winId)
      let id = vm.uiWidgets.len
      vm.uiWidgets.add(UiWidgetRecord(
        id: id,
        windowId: winId,
        kind: UiCheckboxWidget,
        label: args[1].asString(),
        checked: args[2].asInt() != 0
      ))
      value(id),
    workUnits = 20
  )
  host.addFunction(
    "uiLabel",
    [IntValue, StringValue],
    IntValue,
    proc(args: openArray[Value]): Value =
      if vm.uiWidgets.len >= MaxUiWidgets:
        raise newException(NiftyVmError, "Exceeded maximum UI widgets (" & $MaxUiWidgets & ").")
      let winId = int(args[0].asInt())
      if winId < 0 or winId >= vm.uiWindows.len:
        raise newException(NiftyVmError, "Invalid UI window id: " & $winId)
      let id = vm.uiWidgets.len
      vm.uiWidgets.add(UiWidgetRecord(
        id: id,
        windowId: winId,
        kind: UiLabelWidget,
        label: args[1].asString()
      ))
      value(id),
    workUnits = 20
  )

  let program = compile(
    vm.bundle.scripts[initPath],
    host,
    limits = limits,
    backend = if interpreted: InterpretScript else: AutoScript
  )
  vm.initBackend = program.backend()
  let runtime = initRuntime(program)
  discard runtime.run()

proc buildMainHost(target: BindingTarget): Host =
  template vm: NiftyVm = target.instance
  result = initHost(allowImports = true, allowExterns = false)

  vm.graphics.install2d(result, proc(work: int64) = vm.mainRuntime.chargeWork(work),
    proc(path: int64): string =
      if not vm.inSetup or vm.graph == nil:
        raise newException(NiftyVmError, "Load images during scene setup")
      vm.bundle.readAssetBytes(vm.graph.literal(path)))
  result.installPaddy(proc(): lent seq[Gamepad] = vm.frameInput.gamepads)
  if vm.graph != nil:
    let graph = vm.graph
    graph.installGraph(result, proc(work: int64) = vm.mainRuntime.chargeWork(work))
    result.addFunction("silkyFit", 5, proc(a: openArray[int64]): int64 =
      if not vm.inSetup: raise newException(NiftyVmError, "Fit the HUD during setup")
      for n in a:
        if n notin 1'i64..16000: raise newException(NiftyVmError, "Invalid HUD layout")
      graph.hud.normal = vec2(a[0].float32, a[1].float32)
      graph.hud.narrow = vec2(a[2].float32, a[3].float32)
      graph.hud.aspectMilli = a[4].int
      0)
    result.addFunction("silkyLoadSvg", 3, proc(a: openArray[int64]): int64 =
      if not vm.inSetup: raise newException(NiftyVmError, "Load HUD images during setup")
      if graph.hud.vectors.len >= 32 or a[1] notin 1'i64..1024 or a[2] notin 1'i64..1024:
        raise newException(NiftyVmError, "Invalid HUD image dimensions or count")
      let
        path = graph.literal(a[0])
        svg = vm.bundle.readAssetBytes(path, maxBytes = 64*1024)
      vm.mainRuntime.chargeWork(a[1]*a[2] + svg.len)
      # Check paths and paint resources while the reload can still roll back.
      # Only the vector source survives setup, never a scaled bitmap.
      discard newImage(parseSvg(svg, a[1].int, a[2].int))
      graph.hud.vectors.add HudVector(name: "nifty.svg." & $graph.hud.vectors.len,
        svg: svg, size: vec2(a[1].float32, a[2].float32))
      graph.hud.vectors.len, workUnits = 1000)
    result.installVoice(vm.voice, graph)
    result.installMaterials(proc(): MaterialLibrary = vm.bundle.shaders.materials)
    proc setupLibrary(): MaterialLibrary =
      if not vm.inSetup or vm.bundle.shaders.materials == nil:
        raise newException(NiftyVmError, "Build material resources during scene setup")
      vm.bundle.shaders.materials
    var bakedScenes: Table[string, Node]
    result.installGeometry(graph, vm.graphics, setupLibrary,
      proc(work: int64) = vm.mainRuntime.chargeWork(work),
      proc(path: string): string = vm.bundle.readAssetBytes(path),
      proc(path: string): Node =
        # Several meshes usually come from one file. Parse it once per setup.
        if path notin bakedScenes:
          bakedScenes[path] = readGlbFromBytes(vm.bundle.readAssetBytes(path), path).root
        bakedScenes[path])
    result.addFunction("materialNew", 1, proc(a: openArray[int64]): int64 =
      if not vm.inSetup: raise newException(NiftyVmError, "Create ShaderMaterial during setup")
      vm.bundle.shaders.materials.create(a[0]), workUnits = 100)
    result.addFunction("materialBox", 4, proc(a: openArray[int64]): int64 =
      vm.bundle.shaders.materials.checkPass(a[3], false)
      graph.primitive(DrawCommand(kind: DrawBoxCmd, boxMaterial: a[3].int,
        boxSx: milliToFloat(a[0]), boxSy: milliToFloat(a[1]), boxSz: milliToFloat(a[2]))))
    result.addFunction("materialPost", 2, proc(a: openArray[int64]): int64 =
      vm.bundle.shaders.materials.checkPass(a[0], true)
      if a[1] notin 1'i64..8:
        raise newException(NiftyVmError, "Post-process divisor must be in 1..8")
      vm.scene.postMaterial = a[0].int
      vm.scene.postDivisor = a[1].int
      0)
    vm.effects.installEffects(result)
    vm.terrain.installTerrain(result, proc(): bool = vm.inSetup,
      proc(work: int64) = vm.mainRuntime.chargeWork(work))
    result.installProjection(graph, vm.terrain, vm.graphics,
      proc(): MaterialLibrary =
        if not vm.inSetup: raise newException(NiftyVmError, "Project terrain during setup")
        vm.bundle.shaders.materials,
      proc(work: int64) = vm.mainRuntime.chargeWork(work))
    result.addFunction("sceneTerrain", 0, proc(a: openArray[int64]): int64 =
      if not vm.terrain.ready: raise newException(NiftyVmError, "Bake terrain before creating its scene node")
      if vm.terrain.cellsPerMeter != 1:
        raise newException(NiftyVmError, "Subdivided navigation uses the original scene meshes for display")
      graph.primitive(DrawCommand(kind: DrawTerrainCmd)))
    result.addData("setupFrame", false)
    # A level may need a second metered pass over the finished geometry.
    # The normal frame limit still applies to each pass, including reloads.
    result.addFunction("requestSetupPass", 0, proc(a: openArray[int64]): int64 =
      if not vm.inSetup or vm.finishSetup:
        raise newException(NiftyVmError, "Only one extra setup pass is available")
      vm.finishSetup = true
      0)
    const StationModule = staticRead("nifty_station.nifty")
    result.addModule("polyworld_station", StationModule)
    result.addFunction("sceneLoadStation", 1, proc(a: openArray[int64]): int64 =
      if not vm.inSetup or vm.station != nil:
        raise newException(NiftyVmError, "Load one station during setup")
      vm.station = loadStation(vm.bundle, graph.literal(a[0]))
      0, workUnits = 1000)
    result.addFunction("sceneStationLayer", 1, proc(a: openArray[int64]): int64 =
      if not vm.inSetup or vm.station == nil or a[0] notin 0'i64..2 or
          vm.stationLayers[a[0]] != 0:
        raise newException(NiftyVmError, "Invalid or duplicate station layer")
      result = graph.batchGroup(a[0].int, vm.station.model.scenes[a[0]].len)
      vm.stationLayers[a[0]] = result, workUnits = 512)
    result.addFunction("sceneStationRendering",
      [BoolValue, BoolValue, BoolValue, BoolValue, BoolValue, BoolValue, IntValue, IntValue],
      IntValue, proc(a: openArray[Value]): Value =
        let view = a[6].asInt
        if vm.station == nil or vm.stationLayers[0] == 0 or a[7].asInt != vm.stationLayers[0] or
            view notin 0'i64..high(StationView).ord.int64:
          raise newException(NiftyVmError, "Invalid station or render view")
        vm.station.rendering = StationRendering(effects: a[0].asBool, shadows: a[1].asBool,
          ao: a[2].asBool, normalMaps: a[3].asBool, taa: a[4].asBool, water: a[5].asBool,
          view: StationView(view))
        value(0))
    result.addQuery("sceneTrainPosition", 0, proc(a: openArray[int64]): int64 =
      if vm.station == nil: raise newException(NiftyVmError, "Load a station first")
      let z = ((vm.station.transit.railSeconds + 7) mod 58'f32) * 14.85'f32 - 180
      round(z * 1000).int64)
    result.addFunction("sceneFirstPerson", 4, proc(a: openArray[int64]): int64 =
      if not vm.inSetup or vm.station == nil:
        raise newException(NiftyVmError, "Place the player after loading the station")
      vm.station.spawn(milliToFloat(a[0]), milliToFloat(a[1]),
        milliToFloat(a[2]), milliToFloat(a[3]))
      0, workUnits = 500)
    proc updateStation(a: openArray[int64], walking: bool): int64 =
      if vm.inSetup or vm.station == nil or vm.walked or a[1] notin 0'i64..2:
        raise newException(NiftyVmError, "Update once per frame with a valid station mode")
      vm.walked = true
      let
        s = vm.station
        i = vm.frameInput
        dt = milliToFloat(clamp(i.dtMilli, 0, 100))
      s.seconds = milliToFloat(i.timeMilli)
      s.mode = StationMode(a[1])
      if walking:
        var
          movement = vec2((i.keyRight - i.keyLeft).float32, (i.keyUp - i.keyDown).float32)
          mouse = vec2(milliToFloat(i.mouseDeltaXMilli), milliToFloat(i.mouseDeltaYMilli))
          turn: Vec2
          run = i.keySprint != 0
          low = KeyC in i.down
        if a.len == 8:
          if i.keyLeft == 0 and i.keyRight == 0 and i.keyUp == 0 and i.keyDown == 0:
            movement = vec2(milliToFloat(clamp(a[2], -1000, 1000)), milliToFloat(clamp(a[3], -1000, 1000)))
          turn = vec2(milliToFloat(clamp(a[4], -6000, 6000)), milliToFloat(clamp(a[5], -6000, 6000)))
          # Steam can deliver the same right-stick motion as a mouse delta.
          if turn != vec2(0): mouse = vec2(0)
          run = run or a[6] != 0
          low = low or a[7] != 0
        s.advance(dt, movement, mouse, run, low, turn)
      else:
        s.idle(dt)
      let (eye, at, up) = s.lens()
      let size = vm.graphics.viewport
      let aspect = if size.y > 0: size.x.float32 / size.y.float32 else: 16'f32/9
      graph.poseCamera(a[0], eye, at - eye, up, stationFov(aspect))
      0
    result.addFunction("sceneWalkStation", 2, proc(a: openArray[int64]): int64 =
      updateStation(a, true), workUnits = 2000)
    result.addFunction("sceneWalkStationAnalog", 8, proc(a: openArray[int64]): int64 =
      updateStation(a, true), workUnits = 2000)
    result.addFunction("sceneIdleStation", 2, proc(a: openArray[int64]): int64 =
      updateStation(a, false), workUnits = 2000)
    const OceanModule = staticRead("nifty_ocean.nifty")
    result.addModule("polyworld_ocean", OceanModule)
    template sea(id: int64): Ocean =
      if vm.ocean == nil or id != vm.oceanNode:
        raise newException(NiftyVmError, "Invalid ocean node")
      vm.ocean
    result.addFunction("sceneOcean", 2, proc(a: openArray[int64]): int64 =
      if not vm.inSetup or vm.ocean != nil:
        raise newException(NiftyVmError, "Load one ocean during setup")
      vm.ocean = newOcean(graph.literal(a[0]), graph.literal(a[1]))
      vm.oceanNode = graph.primitive(DrawCommand(kind: DrawOceanCmd))
      vm.oceanNode)
    result.addFunction("sceneOceanView", 8, proc(a: openArray[int64]): int64 =
      let o = sea(a[7])
      template coord(i: int): float32 = milliToFloat(clamp(a[i], -100000000'i64, 100000000'i64))
      o.aim(vec3(coord(0), coord(1), coord(2)), vec3(coord(3), coord(4), coord(5)), a[6].float32)
      0)
    result.addFunction("sceneOceanSun", 1, proc(a: openArray[int64]): int64 =
      let o = sea(a[0])
      o.eye = vec3(0,6,0)
      o.yaw = degToRad(o.sun.x)-PI.float32
      o.pitch = min(0.30'f32,degToRad(o.sun.y))
      o.fov = 60
      0)
    result.addFunction("sceneOceanWind", 5, proc(a: openArray[int64]): int64 =
      let o = sea(a[4])
      o.wind.x = clamp(a[0],0,300).float32/10
      o.wind.y = clamp(a[1],0,360).float32
      o.wind.z = clamp(a[2],0,200).float32/100
      o.wind.w = clamp(a[3],0,100).float32/100
      0)
    result.addFunction("sceneOceanFoam", 5, proc(a: openArray[int64]): int64 =
      let o = sea(a[4])
      o.foam.x = clamp(a[0],-50,150).float32/100
      o.foam.y = clamp(a[1],20,800).float32/100
      o.foam.z = clamp(a[2],5,140).float32/10
      o.foam.w = clamp(a[3],0,400).float32/100
      0)
    result.addFunction("sceneOceanSurface", 6, proc(a: openArray[int64]): int64 =
      let o = sea(a[5])
      o.bubbles = vec3(clamp(a[0],20,140).float32,clamp(a[1],0,40).float32,
        clamp(a[2],0,80).float32)/100'f32
      o.detail = clamp(a[3],0,50).float32/100
      o.scatter = clamp(a[4],0,300).float32/100
      0)
    result.addFunction("sceneOceanLighting", 6, proc(a: openArray[int64]): int64 =
      let o = sea(a[5])
      o.golden = a[0] != 0
      o.palette = clamp(a[1],0,1).float32
      o.sun = vec3(clamp(a[2],0,3600).float32/10,clamp(a[3],0,900).float32/10,
        clamp(a[4],0,800).float32/100)
      0)
    result.addFunction("sceneOceanFly", 4, proc(a: openArray[int64]): int64 =
      let o = sea(a[2])
      if vm.inSetup or vm.flew: raise newException(NiftyVmError, "Fly once per frame")
      vm.flew = true
      let i = vm.frameInput
      let movement = vec3((i.keyRight-i.keyLeft).float32,
        ((KeyE in i.down).int-(KeyQ in i.down).int).float32,(i.keyUp-i.keyDown).float32)
      let mouse = if i.captured and MouseRight in i.down:
                    vec2(milliToFloat(i.mouseDeltaXMilli),milliToFloat(i.mouseDeltaYMilli))
                  else: vec2(0)
      o.chop = clamp(a[0],0,300).float32/100
      o.fly(milliToFloat(clamp(i.dtMilli,0,100)), clamp(a[1],0,300).float32/100,
        movement, mouse, if i.overUi: 0'f32 else: milliToFloat(i.mouseScrollMilli), i.keySprint != 0)
      graph.poseCamera(a[3], o.eye, o.forward, vec3(0, 1, 0), o.fov)
      0, workUnits = 1000)
    result.addFunction("sceneLoadModel", 2, proc(a: openArray[int64]): int64 =
      if not vm.inSetup: raise newException(NiftyVmError, "Load models during setup")
      let path = graph.literal(a[0])
      let size = clamp(milliToFloat(a[1]), 0.05'f32, 100'f32)
      var id = -1
      for rec in vm.assets:
        if rec.packRef == path and rec.scale == size and rec.file != nil: id = rec.id
      if id < 0:
        if vm.assets.len >= MaxLoadedAssets: raise newException(NiftyVmError, "Asset limit reached")
        let bytes = vm.bundle.readAssetBytes(path)
        let file = readGlbFromBytes(bytes, path)
        id = vm.assets.len
        vm.assets.add AssetRecord(id: id, kind: if file.root.animations.len > 0: CharacterAsset else: ModelAsset,
          packRef: path, scale: size, file: file, contentHash: hash(bytes), clipCount: file.root.animations.len)
      if vm.assets[id].kind == CharacterAsset:
        graph.primitive(DrawCommand(kind: DrawCharacterCmd, charAssetId: id))
      else:
        graph.primitive(DrawCommand(kind: DrawModelCmd, modelAssetId: id, modelScale: 1)), workUnits = 1000)
    result.addQuery("sceneClip", 2, proc(a: openArray[int64]): int64 =
      let id = graph.assetId(a[0])
      if id < 0: return 0
      let name = graph.literal(a[1])
      for index, animation in vm.assets[id].file.root.animations:
        if animation.name == name: return index
      raise newException(NiftyVmError, "Missing animation clip: " & name))
    result.addFunction("sceneDraw", 1, proc(a: openArray[int64]): int64 =
      graph.submit(a[0], vm.scene.commands)
      0, workUnits = MaxSceneNodes)
    result.addFunction("sceneUseCamera", 1, proc(a: openArray[int64]): int64 =
      vm.scene.camera = graph.cameraState(a[0])
      0, workUnits = MaxSceneNodes)
    result.addFunction("sceneRender", 2, proc(a: openArray[int64]): int64 =
      graph.checkScene(a[0])
      vm.scene.camera = graph.cameraState(a[1])
      graph.submit(a[0], vm.scene.commands)
      0, workUnits = 2 * MaxSceneNodes)

  # Per-frame scalar inputs (updated via cached inputId for zero overhead).
  result.addData("frameIndex", 0'i64)
  result.addData("dtMilli", 16'i64)
  result.addData("timeMilli", 0'i64)
  result.addData("keyUp", 0'i64)
  result.addData("keyDown", 0'i64)
  result.addData("keyLeft", 0'i64)
  result.addData("keyRight", 0'i64)
  result.addData("keyJump", 0'i64)
  result.addData("keySprint", 0'i64)
  result.addData("mouseDeltaXMilli", 0'i64)
  result.addData("mouseDeltaYMilli", 0'i64)
  result.addData("mouseScrollMilli", 0'i64)
  result.addData("mouseLeft", 0'i64)
  result.addData("mouseRight", 0'i64)

  # Pure fixed-point math queries (1000 = 1.0 radian / 1.0 unit).
  result.addQuery("sinMilli", 1, proc(args: openArray[int64]): int64 =
    int64(round(sin(args[0].float64 / 1000.0) * 1000.0)), workUnits = 2)
  result.addQuery("cosMilli", 1, proc(args: openArray[int64]): int64 =
    int64(round(cos(args[0].float64 / 1000.0) * 1000.0)), workUnits = 2)
  result.addQuery("atan2Milli", 2, proc(args: openArray[int64]): int64 =
    int64(round(arctan2(args[0].float64, args[1].float64) * 1000.0)), workUnits = 2)
  result.addQuery("sqrtMilli", 1, proc(args: openArray[int64]): int64 =
    if args[0] <= 0: 0'i64
    else: int64(round(sqrt(args[0].float64 / 1000.0) * 1000.0)), workUnits = 2)

  # Asset queries.
  result.addQuery("assetCount", 0, proc(args: openArray[int64]): int64 =
    vm.assets.len.int64, workUnits = 1)
  result.addQuery("characterClipCount", 1, proc(args: openArray[int64]): int64 =
    let id = args[0].int
    if id >= 0 and id < vm.assets.len and vm.assets[id].kind == CharacterAsset:
      vm.assets[id].clipCount.int64
    else:
      0'i64, workUnits = 1)

  # Scene and graphics commands (all integer arguments -> native ARM64/AMD64 eligible!).
  result.addFunction("clearScene", 3, proc(args: openArray[int64]): int64 =
    vm.scene.skyR = clampByte(args[0])
    vm.scene.skyG = clampByte(args[1])
    vm.scene.skyB = clampByte(args[2])
    vm.scene.commands.setLen(0)
    0'i64, workUnits = 2)

  result.addFunction("setCamera", 6, proc(args: openArray[int64]): int64 =
    vm.scene.camera = CameraState(
      eyeX: milliToFloat(args[0]),
      eyeY: milliToFloat(args[1]),
      eyeZ: milliToFloat(args[2]),
      targetX: milliToFloat(args[3]),
      targetY: milliToFloat(args[4]),
      targetZ: milliToFloat(args[5]),
      configured: true
    )
    0'i64, workUnits = 2)

  result.addFunction("drawGround", 8, proc(args: openArray[int64]): int64 =
    if vm.scene.commands.len >= MaxDrawCommandsPerFrame:
      return 0'i64
    vm.scene.commands.add(DrawCommand(
      kind: DrawGroundCmd, matrixWorld: mat4(),
      halfSize: max(1.0'f32, min(milliToFloat(args[0]), 200.0'f32)),
      tileSize: max(0.5'f32, min(milliToFloat(args[1]), 50.0'f32)),
      r1: clampByte(args[2]),
      g1: clampByte(args[3]),
      b1: clampByte(args[4]),
      r2: clampByte(args[5]),
      g2: clampByte(args[6]),
      b2: clampByte(args[7])
    ))
    1'i64, workUnits = 10)

  result.addFunction("drawBox", 9, proc(args: openArray[int64]): int64 =
    if vm.scene.commands.len >= MaxDrawCommandsPerFrame:
      return 0'i64
    vm.scene.commands.add(DrawCommand(
      kind: DrawBoxCmd,
      matrixWorld: translate(vec3(milliToFloat(args[0]), milliToFloat(args[1]), milliToFloat(args[2]))),
      boxX: milliToFloat(args[0]),
      boxY: milliToFloat(args[1]),
      boxZ: milliToFloat(args[2]),
      boxSx: max(0.05'f32, min(milliToFloat(args[3]), 200.0'f32)),
      boxSy: max(0.05'f32, min(milliToFloat(args[4]), 200.0'f32)),
      boxSz: max(0.05'f32, min(milliToFloat(args[5]), 200.0'f32)),
      boxR: clampByte(args[6]),
      boxG: clampByte(args[7]),
      boxB: clampByte(args[8])
    ))
    1'i64, workUnits = 8)

  result.addFunction("drawCharacter", 7, proc(args: openArray[int64]): int64 =
    if vm.scene.commands.len >= MaxDrawCommandsPerFrame:
      return 0'i64
    let id = args[0].int
    if id < 0 or id >= vm.assets.len or vm.assets[id].kind != CharacterAsset:
      return 0'i64
    vm.scene.commands.add(DrawCommand(
      kind: DrawCharacterCmd,
      matrixWorld: translate(vec3(milliToFloat(args[1]), milliToFloat(args[2]), milliToFloat(args[3]))) *
        rotateY(milliToFloat(args[4])),
      charAssetId: id,
      charX: milliToFloat(args[1]),
      charY: milliToFloat(args[2]),
      charZ: milliToFloat(args[3]),
      charYaw: milliToFloat(args[4]),
      charClip: max(0, args[5].int),
      charAnimTime: max(0.0'f32, milliToFloat(args[6]))
    ))
    1'i64, workUnits = 20)

  result.addFunction("drawModel", 6, proc(args: openArray[int64]): int64 =
    if vm.scene.commands.len >= MaxDrawCommandsPerFrame:
      return 0'i64
    let id = args[0].int
    if id < 0 or id >= vm.assets.len or vm.assets[id].kind != ModelAsset:
      return 0'i64
    vm.scene.commands.add(DrawCommand(
      kind: DrawModelCmd,
      matrixWorld: translate(vec3(milliToFloat(args[1]), milliToFloat(args[2]), milliToFloat(args[3]))) *
        rotateY(milliToFloat(args[4])),
      modelAssetId: id,
      modelX: milliToFloat(args[1]),
      modelY: milliToFloat(args[2]),
      modelZ: milliToFloat(args[3]),
      modelYaw: milliToFloat(args[4]),
      modelScale: max(0.05'f32, min(milliToFloat(args[5]), 100.0'f32))
    ))
    1'i64, workUnits = 15)

  result.addFunction("setHudNumber", 2, proc(args: openArray[int64]): int64 =
    let slot = args[0].int
    if slot >= 0 and slot < HudNumberSlots:
      vm.scene.hudNumbers[slot] = args[1]
      return 1'i64
    0'i64, workUnits = 1)

  # Silky UI scalar bridge (compatible with native ARM64/AMD64 JIT).
  result.addQuery("uiGetSlider", 1, proc(args: openArray[int64]): int64 =
    let id = args[0].int
    if id >= 0 and id < vm.uiWidgets.len and vm.uiWidgets[id].kind == UiSliderWidget:
      return vm.uiWidgets[id].value
    0'i64, workUnits = 2)

  result.addFunction("uiSetSlider", 2, proc(args: openArray[int64]): int64 =
    let id = args[0].int
    if id >= 0 and id < vm.uiWidgets.len and vm.uiWidgets[id].kind == UiSliderWidget:
      vm.uiWidgets[id].value = clamp(args[1], vm.uiWidgets[id].minVal, vm.uiWidgets[id].maxVal)
      return vm.uiWidgets[id].value
    0'i64, workUnits = 2)

  result.addQuery("uiGetCheckbox", 1, proc(args: openArray[int64]): int64 =
    let id = args[0].int
    if id >= 0 and id < vm.uiWidgets.len and vm.uiWidgets[id].kind == UiCheckboxWidget:
      return if vm.uiWidgets[id].checked: 1'i64 else: 0'i64
    0'i64, workUnits = 2)

  result.addFunction("uiSetLabelValue", 2, proc(args: openArray[int64]): int64 =
    let id = args[0].int
    if id >= 0 and id < vm.uiWidgets.len and vm.uiWidgets[id].kind == UiLabelWidget:
      vm.uiWidgets[id].value = args[1]
      return 1'i64
    0'i64, workUnits = 2)

  result.addFunction("uiSetWindowVisible", 2, proc(args: openArray[int64]): int64 =
    let id = args[0].int
    if id >= 0 and id < vm.uiWindows.len:
      vm.uiWindows[id].visible = args[1] != 0
      return 1'i64
    0'i64, workUnits = 2)

  # Native-JIT-compatible logging callback (writes to stdout and ring buffer for reload.status.json).
  result.addFunction("logInt", 2, proc(args: openArray[int64]): int64 =
    let entry = UiLogEntry(frame: vm.totalTicks, tag: args[0], value: args[1])
    if vm.recentLogs.len >= 64:
      vm.recentLogs.delete(0)
    vm.recentLogs.add(entry)
    echo "[nifty-log] frame=", entry.frame, " tag=", entry.tag, " value=", entry.value
    1'i64, workUnits = 10)

proc extractTopLevelVarNames(source: string): seq[string] =
  ## Collects top-level `var name: ...` identifiers for state preservation across hot reloads.
  for rawLine in source.splitLines():
    if rawLine.len == 0 or rawLine[0] in {' ', '\t', '#'}:
      continue
    if rawLine.startsWith("var "):
      let rest = rawLine[4 .. ^1].strip()
      var name = ""
      for ch in rest:
        if ch in {'a'..'z', 'A'..'Z', '0'..'9', '_'}:
          name.add(ch)
        else:
          break
      if name.len > 0 and name notin result:
        result.add(name)

proc prepareScripts(bundle: PackBundle, limits: Limits, previous: PackBundle = nil): SceneGraph =
  if bundle.manifest.sceneApi:
    result = SceneGraph()
    for path, source in bundle.scripts.mpairs:
      if path != bundle.manifest.initScript:
        source = result.compileTextConstants(source)
    if previous != nil and MaterialPath in previous.scripts and InterfacePath in previous.scripts:
      bundle.scripts.addMaterialBindings(limits,
        previous.scripts[MaterialPath], previous.scripts[InterfacePath])
    else:
      bundle.scripts.addMaterialBindings(limits)

proc gameShaders(bundle: PackBundle, program: Program): GameShaders =
  result = GameShaders(stages: program.shaders)
  if InterfacePath in bundle.scripts:
    result.materials = materialLibrary(program.shaders)

proc loadGame(gameZipPath: string, artPackPaths: openArray[string], limits: Limits,
    interpreted: bool, bundle: PackBundle, graph: SceneGraph, compiler: GameCompiler,
    assetStamp: string): NiftyVm =
  let backend = if interpreted: InterpretScript else: nativeScriptBackend()
  result = NiftyVm(
    graphics: Graphics2D(),
    voice: VoiceChannel(),
    gamePath: gameZipPath,
    artPackPaths: @artPackPaths,
    limits: limits,
    bundle: bundle, compiler: compiler, assetStamp: assetStamp, graph: graph,
    scene: FrameScene(skyR: 118, skyG: 178, skyB: 232)
  )
  try:
    # Pre-register any assets declared in game.json.
    for decl in result.bundle.manifest.assets:
      discard result.registerAsset(decl.kind, decl.path, decl.scale)

    # Run optional startup script (may load assets by virtual path from zips).
    result.runInitScript(limits, interpreted)

    if result.graph != nil:
      result.effects = EffectQueue()
      result.terrain = ScriptTerrain()
    result.target = BindingTarget(instance: result)
    let mainHost = result.target.buildMainHost()
    let entrySource = result.bundle.scripts[result.bundle.manifest.entry]
    result.scalarGlobalNames = extractTopLevelVarNames(entrySource)
    if result.compiler == nil:
      result.compiler = newGameCompiler(bundle, mainHost, limits, backend)
    result.mainProgram = result.compiler.program
    bundle.shaders = bundle.gameShaders(result.mainProgram)
    result.mainBackend = result.mainProgram.backend()
    result.mainRuntime = if compiler == nil: initRuntime(result.mainProgram)
                         else: initRuntime(result.mainProgram, mainHost)
    if result.graph != nil:
      result.setupInputs = bundle.setupInputs()
      result.inSetup = true
      result.mainRuntime.setData("setupFrame", true)
      discard result.mainRuntime.run()
      if result.finishSetup:
        result.mainRuntime.restart()
        discard result.mainRuntime.run()
      bundle.shaders.materials.checkTextures()
      if result.graph.panelActive: raise newException(NiftyVmError, "Missing endPanel in setup")
      result.mainRuntime.restart()
      result.mainRuntime.setData("setupFrame", false)
      result.inSetup = false
    result.inputIds = InputIds(
      frameIndex: result.mainProgram.inputId("frameIndex"),
      dtMilli: result.mainProgram.inputId("dtMilli"),
      timeMilli: result.mainProgram.inputId("timeMilli"),
      keyUp: result.mainProgram.inputId("keyUp"),
      keyDown: result.mainProgram.inputId("keyDown"),
      keyLeft: result.mainProgram.inputId("keyLeft"),
      keyRight: result.mainProgram.inputId("keyRight"),
      keyJump: result.mainProgram.inputId("keyJump"),
      keySprint: result.mainProgram.inputId("keySprint"),
      mouseDeltaXMilli: result.mainProgram.inputId("mouseDeltaXMilli"),
      mouseDeltaYMilli: result.mainProgram.inputId("mouseDeltaYMilli"),
      mouseScrollMilli: result.mainProgram.inputId("mouseScrollMilli"),
      mouseLeft: result.mainProgram.inputId("mouseLeft"),
      mouseRight: result.mainProgram.inputId("mouseRight")
    )
  except CatchableError:
    if result.target != nil: result.target.instance = nil
    raise

proc initNiftyVm*(gameZipPath: string, artPackPaths: openArray[string] = [],
    limits = defaultVmLimits(), interpreted = false, statusFilePath = ""): NiftyVm =
  let t0 = getMonoTime()
  let bundle = openPackBundle(gameZipPath, artPackPaths)
  try:
    result = loadGame(gameZipPath, artPackPaths, limits, interpreted, bundle,
      bundle.prepareScripts(limits), nil, bundle.gameZip.assetFingerprint(artPackPaths, statusFilePath))
    result.statusFilePath = statusFilePath
    result.compileMillis = float64(inNanoseconds(getMonoTime() - t0)) / 1_000_000.0
  except CatchableError:
    bundle.close()
    raise

proc assetsEqual(a, b: seq[AssetRecord]): bool =
  if a.len != b.len:
    return false
  for i in 0 ..< a.len:
    if a[i].kind != b[i].kind or a[i].packRef != b[i].packRef or a[i].contentHash != b[i].contentHash or
        abs(a[i].scale - b[i].scale) > 0.0001'f32:
      return false
  true

proc reload*(vm: NiftyVm, preserveState = true,
    linkShaders: proc(shaders: GameShaders) {.closure.} = nil): ReloadResult =
  ## Live edits use the existing compiler, runtime and scene. Re-run setup in
  ## isolation for a reset, resource edits or changes to persistent layout.
  let t0 = getMonoTime()
  var
    next: PackBundle
    advanced = false
    stats: ReloadStats
  defer:
    result.compileMillis = float64(inNanoseconds(getMonoTime() - t0)) / 1_000_000.0
    result.stats = stats
    vm.lastReload = result
    if result.ok: vm.compileMillis = result.compileMillis
  try:
    next = openPackBundle(vm.gamePath)
    let graph = next.prepareScripts(vm.limits, vm.bundle)
    let stamp = next.gameZip.assetFingerprint(vm.artPackPaths, vm.statusFilePath)
    var compiler: GameCompiler
    if vm.compiler != nil and sameProject(vm.bundle, next):
      compiler = vm.compiler
      stats = compiler.refresh(vm.bundle, next)
      advanced = true
      next.shaders = vm.bundle.shaders
      if compiler.program.shaders != vm.mainProgram.shaders:
        next.shaders = next.gameShaders(compiler.program)
      let canKeep = preserveState and
        next.shaders.materials.sameLayout(vm.bundle.shaders.materials) and
        (not stats.fullRecompile or vm.bundle.onlyShaderEdits(next)) and
        stamp == vm.assetStamp and
        (not vm.hasInitScript or sameInitSources(vm.bundle, next)) and
        (graph == nil or (graph.sameTextConstants(vm.graph) and
          (stats.recompiledDefs == 0 or next.setupInputs() == vm.setupInputs)))
      if canKeep and vm.mainRuntime.canPreserveGlobals(compiler.program):
        next.shaders.materials = vm.bundle.shaders.materials
        if linkShaders != nil and next.shaders != vm.bundle.shaders:
          linkShaders(next.shaders)
        discard compiler.sync(vm.mainRuntime)
        vm.mainProgram = compiler.program
        next.artPacks = move(vm.bundle.artPacks)
        vm.bundle.close()
        vm.bundle = next
        vm.lastReloadError = ""
        inc vm.reloadCount
        return ReloadResult(ok: true, reusedRuntime: true, backend: vm.mainBackend,
          reloadCount: vm.reloadCount, preservedGlobals: vm.scalarGlobalNames.len)
    else:
      stats.fullRecompile = true
    next.mountArtPacks(vm.artPackPaths)
    let candidate = loadGame(vm.gamePath, vm.artPackPaths, vm.limits,
      vm.mainBackend == InterpretScript, next, graph, compiler, stamp)
    var preserved = 0
    if preserveState:
      for name in candidate.scalarGlobalNames:
        if name in vm.scalarGlobalNames:
          try:
            let oldVal = vm.mainRuntime.getGlobal(name)
            candidate.mainRuntime.setGlobal(name, oldVal)
            inc preserved
          except CatchableError:
            discard

    let changed = stamp != vm.assetStamp or not assetsEqual(vm.assets, candidate.assets)
    # Preserve clip counts for unchanged character assets until GPU reloads.
    if not changed:
      for i in 0 ..< candidate.assets.len:
        candidate.assets[i].clipCount = vm.assets[i].clipCount

    # Preserve live Silky UI slider/checkbox values and window visibility across reloads.
    if preserveState:
      for nw in candidate.uiWindows.mitems:
        for ow in vm.uiWindows:
          if ow.title == nw.title:
            nw.visible = ow.visible
            break
      for nw in candidate.uiWidgets.mitems:
        let winTitle =
          if nw.windowId >= 0 and nw.windowId < candidate.uiWindows.len:
            candidate.uiWindows[nw.windowId].title
          else: ""
        for ow in vm.uiWidgets:
          let oldTitle =
            if ow.windowId >= 0 and ow.windowId < vm.uiWindows.len:
              vm.uiWindows[ow.windowId].title
            else: ""
          if oldTitle == winTitle and ow.label == nw.label and ow.kind == nw.kind:
            if nw.kind == UiSliderWidget:
              nw.value = clamp(ow.value, nw.minVal, nw.maxVal)
            elif nw.kind == UiCheckboxWidget:
              nw.checked = ow.checked
            break

    if linkShaders != nil and (candidate.bundle.shaders.materials != nil or
        (candidate.mainProgram.shaders != vm.mainProgram.shaders and
          ((vm.station != nil and candidate.station != nil) or
           (vm.ocean != nil and candidate.ocean != nil)))):
      linkShaders(candidate.bundle.shaders)
    let oldBundle = vm.bundle
    vm.target.instance = nil
    vm.target = candidate.target
    vm.target.instance = vm
    vm.graph = candidate.graph
    vm.effects = candidate.effects
    vm.terrain = candidate.terrain
    if preserveState and vm.station != nil and candidate.station != nil and
        candidate.station.prefix == vm.station.prefix:
      candidate.station.resumeWalk(vm.station)
    vm.station = candidate.station
    vm.stationLayers = candidate.stationLayers
    if preserveState and vm.ocean != nil and candidate.ocean != nil:
      let skies = candidate.ocean.skies
      candidate.ocean[] = vm.ocean[]
      candidate.ocean.skies = skies
    vm.ocean = candidate.ocean
    vm.oceanNode = candidate.oceanNode
    vm.graphics = candidate.graphics
    vm.voice = candidate.voice
    vm.bundle = candidate.bundle
    vm.compiler = candidate.compiler
    vm.setupInputs = candidate.setupInputs
    vm.assetStamp = candidate.assetStamp
    vm.assets = candidate.assets
    vm.uiWindows = candidate.uiWindows
    vm.uiWidgets = candidate.uiWidgets
    vm.scene = candidate.scene
    vm.mainProgram = candidate.mainProgram
    vm.mainRuntime = candidate.mainRuntime
    vm.mainBackend = candidate.mainBackend
    vm.initBackend = candidate.initBackend
    vm.hasInitScript = candidate.hasInitScript
    vm.inputIds = candidate.inputIds
    vm.scalarGlobalNames = candidate.scalarGlobalNames
    vm.totalTicks = 0
    inc vm.reloadCount
    vm.lastReloadError = ""
    oldBundle.close()

    result = ReloadResult(
      ok: true,
      preservedGlobals: preserved,
      assetsChanged: changed,
      backend: vm.mainBackend,
      reloadCount: vm.reloadCount
    )
  except CatchableError as e:
    if next != nil: next.close()
    # Setup can fail after compilation. Restore the compiler's source snapshot
    # as well as keeping the old scene, so the next edit can still use the cache.
    if advanced:
      try:
        discard vm.compiler.refresh(next, vm.bundle)
      except CatchableError:
        vm.compiler = nil
    vm.lastReloadError = e.msg
    result = ReloadResult(
      ok: false,
      error: e.msg,
      backend: vm.mainBackend,
      reloadCount: vm.reloadCount
    )

proc step*(vm: NiftyVm, input: FrameInput) =
  ## Runs one frame of the game's Nifty script with fresh input and budgets.
  vm.walked = false
  vm.frameInput = input
  if vm.ocean != nil:
    vm.flew = false
    vm.ocean.dt = 0
  vm.scene.commands.setLen(0)
  vm.scene.postMaterial = 0
  vm.scene.postDivisor = 0
  vm.graphics.placements.setLen(0)
  vm.graphics.pixelFrame = (0, 0)
  if vm.graph != nil:
    if vm.totalTicks > 0: vm.effects.requests.setLen(0)
    vm.graph.overUi = input.overUi
    vm.graph.captured = input.captured
    vm.graph.captureRequest = KeepCapture
    vm.graph.buttons = input.down
    vm.graph.pressed = input.pressed
    vm.graph.uiCalls = 0
  vm.mainRuntime.setData(vm.inputIds.frameIndex, input.frameIndex)
  vm.mainRuntime.setData(vm.inputIds.dtMilli, input.dtMilli)
  vm.mainRuntime.setData(vm.inputIds.timeMilli, input.timeMilli)
  vm.mainRuntime.setData(vm.inputIds.keyUp, input.keyUp)
  vm.mainRuntime.setData(vm.inputIds.keyDown, input.keyDown)
  vm.mainRuntime.setData(vm.inputIds.keyLeft, input.keyLeft)
  vm.mainRuntime.setData(vm.inputIds.keyRight, input.keyRight)
  vm.mainRuntime.setData(vm.inputIds.keyJump, input.keyJump)
  vm.mainRuntime.setData(vm.inputIds.keySprint, input.keySprint)
  vm.mainRuntime.setData(vm.inputIds.mouseDeltaXMilli, input.mouseDeltaXMilli)
  vm.mainRuntime.setData(vm.inputIds.mouseDeltaYMilli, input.mouseDeltaYMilli)
  vm.mainRuntime.setData(vm.inputIds.mouseScrollMilli, input.mouseScrollMilli)
  vm.mainRuntime.setData(vm.inputIds.mouseLeft, input.mouseLeft)
  vm.mainRuntime.setData(vm.inputIds.mouseRight, input.mouseRight)

  let t0 = getMonoTime()
  if vm.totalTicks > 0:
    vm.mainRuntime.restart()
  let stats = vm.mainRuntime.run()
  if vm.graph != nil and vm.graph.panelActive:
    raise newException(NiftyVmError, "Missing endPanel")
  vm.lastTickMicros = float64(inNanoseconds(getMonoTime() - t0)) / 1_000.0
  vm.lastWorkUnits = stats.work
  vm.lastPeakMemory = stats.peakMemoryBytes
  inc vm.totalTicks

proc close*(vm: NiftyVm) =
  if vm != nil and vm.bundle != nil:
    if vm.target != nil: vm.target.instance = nil
    vm.bundle.close()
