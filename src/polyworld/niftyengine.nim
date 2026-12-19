## Single-process Polyworld Nifty Engine runtime & 3D renderer.
##
## Loads a sandboxed game `.zip` and mounted art-pack `.zip`s via `niftyvm`,
## uploads declared `.glb` character and prop assets from zip bytes into
## Polyworld's GPU renderer, and drives a 60+ FPS 3D window from the game's
## Nifty script.

import
  std/[atomics, json, math, monotimes, os, strformat, strutils, tables, times],
  chroma, gltf, pixie, silky, vmath, windy,
  characters, common, modelresources, niftypack, niftyvm, renderer,
  screenocclusions, screenshots, shadows, toon, viewers

when defined(posix):
  import std/posix

var
  gSigReloadPreserve: Atomic[bool]
  gSigReloadReset: Atomic[bool]

when defined(posix):
  proc handleSigUsr1(sig: cint) {.noconv.} =
    gSigReloadPreserve.store(true)

  proc handleSigUsr2(sig: cint) {.noconv.} =
    gSigReloadReset.store(true)

  proc installReloadSignals() =
    gSigReloadPreserve.store(false)
    gSigReloadReset.store(false)
    var sa1, sa2: Sigaction
    sa1.sa_handler = handleSigUsr1
    discard sigemptyset(sa1.sa_mask)
    sa1.sa_flags = SA_RESTART
    discard sigaction(SIGUSR1, sa1, nil)

    sa2.sa_handler = handleSigUsr2
    discard sigemptyset(sa2.sa_mask)
    sa2.sa_flags = SA_RESTART
    discard sigaction(SIGUSR2, sa2, nil)
else:
  proc installReloadSignals() =
    gSigReloadPreserve.store(false)
    gSigReloadReset.store(false)

type
  EngineOptions* = object
    gameZipPath*: string
    artPackPaths*: seq[string]
    requireNative*: bool
    width*: int32 = 1280
    height*: int32 = 720
    vsync*: bool = true
    screenshotPath*: string
    screenshotFrames*: int = 20
    benchmarkTicks*: int = 0
    pidFile*: string
    reloadSignalPath*: string
    statusFilePath*: string
    autoReload*: bool

  GpuAsset = object
    kind: PackAssetKind
    character: CharacterModel
    model: Node
    scale: float32

proc makeSkyGradientImage(): Image =
  ## Builds a smooth vertical bluish sky gradient tuned so the 3rd-person
  ## horizon-to-upper-sky view shows a rich clear blue fading to bright horizon mist.
  const Height = 256
  result = newImage(1, Height)
  let
    zenith = vec3(58'f32, 126'f32, 214'f32)
    upperSky = vec3(104'f32, 170'f32, 236'f32)
    lowSky = vec3(166'f32, 208'f32, 244'f32)
    horizon = vec3(214'f32, 234'f32, 250'f32)
    nadir = vec3(196'f32, 214'f32, 232'f32)
  for y in 0 ..< Height:
    let t = y.float32 / float32(Height - 1)
    let c =
      if t < 0.30'f32:
        mix(zenith, upperSky, t / 0.30'f32)
      elif t < 0.44'f32:
        mix(upperSky, lowSky, (t - 0.30'f32) / 0.14'f32)
      elif t < 0.52'f32:
        mix(lowSky, horizon, (t - 0.44'f32) / 0.08'f32)
      else:
        mix(horizon, nadir, (t - 0.52'f32) / 0.48'f32)
    result.data[y] = rgbx(c.x.uint8, c.y.uint8, c.z.uint8, 255'u8)

proc makeSkyDome(): Node =
  ## Builds an inward-facing UV sphere for a smooth 3D bluish sky gradient.
  const
    Stacks = 24
    Slices = 32
    Radius = 160.0'f32
  var
    points: seq[Vec3]
    normals: seq[Vec3]
    uvs: seq[Vec2]
    indices: seq[uint16]
  for i in 0 .. Stacks:
    let
      v = i.float32 / Stacks.float32
      phi = v * PI.float32
      sinPhi = sin(phi)
      cosPhi = cos(phi)
    for j in 0 .. Slices:
      let
        u = j.float32 / Slices.float32
        theta = u * 2.0'f32 * PI.float32
        dir = vec3(sinPhi * cos(theta), cosPhi, sinPhi * sin(theta))
      points.add(dir * Radius)
      normals.add(-dir)
      uvs.add(vec2(u, v))
  let ring = Slices + 1
  for i in 0 ..< Stacks:
    for j in 0 ..< Slices:
      let
        a = uint16(i * ring + j)
        b = uint16((i + 1) * ring + j)
        c = uint16((i + 1) * ring + j + 1)
        d = uint16(i * ring + j + 1)
      # Inward-facing winding
      indices.add([a, c, b, a, d, c])
  let sampler = TextureSampler(
    magFilter: LinearMagFilter,
    minFilter: LinearMinFilter,
    wrapS: RepeatWrap,
    wrapT: ClampToEdgeWrap
  )
  let mat = Material(
    name: "sky_dome_mat",
    baseColor: makeSkyGradientImage(),
    baseColorSampler: sampler,
    baseColorFactor: color(1, 1, 1, 1),
    roughnessFactor: 1.0'f32,
    metallicFactor: 0.0'f32,
    doubleSided: true
  )
  let prim = Primitive(
    points: points,
    normals: normals,
    uvs: uvs,
    indices16: indices,
    material: mat,
    mode: TrianglesMode
  )
  result = Node(
    name: "sky_dome",
    visible: true,
    scale: vec3(1, 1, 1),
    rot: quat(0, 0, 0, 1),
    mat: mat4(),
    mesh: Mesh(name: "sky_dome_mesh", primitives: @[prim])
  )

proc makeStudioGridImage(): Image =
  ## Builds a crisp 256x256 tileable neutral grey studio grid texture.
  const Size = 256
  result = newImage(Size, Size)
  let
    fill = rgbx(216, 216, 218, 255)
    majorLine = rgbx(166, 166, 170, 255)
    minorLine = rgbx(206, 206, 208, 255)
  for y in 0 ..< Size:
    for x in 0 ..< Size:
      let onMajor = x < 2 or x >= Size - 2 or y < 2 or y >= Size - 2
      let onMinor = (x >= Size div 2 - 1 and x <= Size div 2) or
                    (y >= Size div 2 - 1 and y <= Size div 2)
      let px =
        if onMajor: majorLine
        elif onMinor: minorLine
        else: fill
      result.data[y * Size + x] = px

proc makeGridGround(): Node =
  ## Single world-space quad at y = 0 with a crisp repeating studio grid texture.
  const Tiles = 32.0'f32
  let
    points = @[
      vec3(-0.5'f32, 0.0'f32, -0.5'f32),
      vec3(-0.5'f32, 0.0'f32,  0.5'f32),
      vec3( 0.5'f32, 0.0'f32,  0.5'f32),
      vec3( 0.5'f32, 0.0'f32, -0.5'f32)
    ]
    normals = @[
      vec3(0, 1, 0), vec3(0, 1, 0), vec3(0, 1, 0), vec3(0, 1, 0)
    ]
    uvs = @[
      vec2(0, 0), vec2(0, Tiles), vec2(Tiles, Tiles), vec2(Tiles, 0)
    ]
    indices = @[0'u16, 1'u16, 2'u16, 0'u16, 2'u16, 3'u16]
    mat = Material(
      name: "studio_grid_mat",
      baseColor: makeStudioGridImage(),
      baseColorSampler: defaultTextureSampler(),
      baseColorFactor: color(1, 1, 1, 1),
      roughnessFactor: 0.92'f32,
      metallicFactor: 0.0'f32
    )
    prim = Primitive(
      points: points,
      normals: normals,
      uvs: uvs,
      indices16: indices,
      material: mat,
      mode: TrianglesMode
    )
  result = Node(
    name: "studio_grid_ground",
    visible: true,
    scale: vec3(1, 1, 1),
    rot: quat(0, 0, 0, 1),
    mat: mat4(),
    mesh: Mesh(name: "studio_grid_mesh", primitives: @[prim])
  )

proc makeUnitCube(): Node =
  ## Builds a lightly beveled 1x1x1 studio cube centered at origin so edges catch soft light.
  var
    points: seq[Vec3]
    normals: seq[Vec3]
    uvs: seq[Vec2]
    indices: seq[uint16]

  proc addQuad(n, a, b, c, d: Vec3) =
    let base = points.len.uint16
    points.add([a, b, c, d])
    normals.add([n, n, n, n])
    uvs.add([vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)])
    indices.add([base, base + 1, base + 2, base, base + 2, base + 3])

  proc addTri(n, a, b, c: Vec3) =
    let base = points.len.uint16
    points.add([a, b, c])
    normals.add([n, n, n])
    uvs.add([vec2(0, 0), vec2(1, 0), vec2(0.5, 1)])
    indices.add([base, base + 1, base + 2])

  const
    h = 0.5'f32
    b = 0.035'f32
    m = h - b

  # 6 inset main faces
  addQuad(vec3(0, 1, 0), vec3(-m, h, -m), vec3(-m, h, m), vec3(m, h, m), vec3(m, h, -m))
  addQuad(vec3(0, -1, 0), vec3(-m, -h, m), vec3(-m, -h, -m), vec3(m, -h, -m), vec3(m, -h, m))
  addQuad(vec3(0, 0, 1), vec3(-m, -m, h), vec3(m, -m, h), vec3(m, m, h), vec3(-m, m, h))
  addQuad(vec3(0, 0, -1), vec3(m, -m, -h), vec3(-m, -m, -h), vec3(-m, m, -h), vec3(m, m, -h))
  addQuad(vec3(1, 0, 0), vec3(h, -m, m), vec3(h, -m, -m), vec3(h, m, -m), vec3(h, m, m))
  addQuad(vec3(-1, 0, 0), vec3(-h, -m, -m), vec3(-h, -m, m), vec3(-h, m, m), vec3(-h, m, -m))

  # 4 top edge chamfers
  addQuad(normalize(vec3(0, 1, 1)), vec3(-m, h, m), vec3(-m, m, h), vec3(m, m, h), vec3(m, h, m))
  addQuad(normalize(vec3(0, 1, -1)), vec3(m, h, -m), vec3(m, m, -h), vec3(-m, m, -h), vec3(-m, h, -m))
  addQuad(normalize(vec3(1, 1, 0)), vec3(m, h, m), vec3(h, m, m), vec3(h, m, -m), vec3(m, h, -m))
  addQuad(normalize(vec3(-1, 1, 0)), vec3(-m, h, -m), vec3(-h, m, -m), vec3(-h, m, m), vec3(-m, h, m))

  # 4 bottom edge chamfers
  addQuad(normalize(vec3(0, -1, 1)), vec3(-m, -m, h), vec3(-m, -h, m), vec3(m, -h, m), vec3(m, -m, h))
  addQuad(normalize(vec3(0, -1, -1)), vec3(m, -m, -h), vec3(m, -h, -m), vec3(-m, -h, -m), vec3(-m, -m, -h))
  addQuad(normalize(vec3(1, -1, 0)), vec3(h, -m, m), vec3(m, -h, m), vec3(m, -h, -m), vec3(h, -m, -m))
  addQuad(normalize(vec3(-1, -1, 0)), vec3(-h, -m, -m), vec3(-m, -h, -m), vec3(-m, -h, m), vec3(-h, -m, m))

  # 4 vertical edge chamfers
  addQuad(normalize(vec3(1, 0, 1)), vec3(m, -m, h), vec3(h, -m, m), vec3(h, m, m), vec3(m, m, h))
  addQuad(normalize(vec3(-1, 0, 1)), vec3(-h, -m, m), vec3(-m, -m, h), vec3(-m, m, h), vec3(-h, m, m))
  addQuad(normalize(vec3(1, 0, -1)), vec3(h, -m, -m), vec3(m, -m, -h), vec3(m, m, -h), vec3(h, m, -m))
  addQuad(normalize(vec3(-1, 0, -1)), vec3(-m, -m, -h), vec3(-h, -m, -m), vec3(-h, m, -m), vec3(-m, m, -h))

  # 8 corner bevel triangles
  addTri(normalize(vec3(1, 1, 1)), vec3(m, h, m), vec3(m, m, h), vec3(h, m, m))
  addTri(normalize(vec3(-1, 1, 1)), vec3(-m, h, m), vec3(-h, m, m), vec3(-m, m, h))
  addTri(normalize(vec3(1, 1, -1)), vec3(m, h, -m), vec3(h, m, -m), vec3(m, m, -h))
  addTri(normalize(vec3(-1, 1, -1)), vec3(-m, h, -m), vec3(-m, m, -h), vec3(-h, m, -m))
  addTri(normalize(vec3(1, -1, 1)), vec3(m, -h, m), vec3(h, -m, m), vec3(m, -m, h))
  addTri(normalize(vec3(-1, -1, 1)), vec3(-m, -h, m), vec3(-m, -m, h), vec3(-h, -m, m))
  addTri(normalize(vec3(1, -1, -1)), vec3(m, -h, -m), vec3(m, -m, -h), vec3(h, -m, -m))
  addTri(normalize(vec3(-1, -1, -1)), vec3(-m, -h, -m), vec3(-h, -m, -m), vec3(-m, -m, -h))

  let mat = Material(
    name: "unit_cube_mat",
    baseColorFactor: color(1, 1, 1, 1),
    roughnessFactor: 0.88'f32,
    metallicFactor: 0.0'f32
  )
  let prim = Primitive(
    points: points,
    normals: normals,
    uvs: uvs,
    indices16: indices,
    material: mat,
    mode: TrianglesMode
  )
  result = Node(
    name: "unit_cube",
    visible: true,
    scale: vec3(1, 1, 1),
    rot: quat(0, 0, 0, 1),
    mat: mat4(),
    mesh: Mesh(name: "unit_cube_mesh", primitives: @[prim])
  )

proc readGlbFromBytes(bytes: string, tag: string): GltfFile =
  ## Validates GLB header and loads via gltf reader using an ephemeral temp file.
  if bytes.len < 12 or bytes[0] != 'g' or bytes[1] != 'l' or bytes[2] != 'T' or bytes[3] != 'F':
    raise newException(NiftyPackError, "Asset is not a valid binary glTF (.glb): " & tag)
  let cacheDir = TmpRoot / "nifty_glb_cache"
  createDir(cacheDir)
  let tempPath = cacheDir / ("asset_" & $getMonoTime().ticks & ".glb")
  writeFile(tempPath, bytes)
  defer:
    if fileExists(tempPath):
      try:
        removeFile(tempPath)
      except CatchableError:
        discard
  result = readGltfBinaryFile(tempPath)

proc loadGpuAssets(vm: NiftyVm): seq[GpuAsset] =
  result = newSeq[GpuAsset](vm.assets.len)
  for i in 0 ..< vm.assets.len:
    let rec = vm.assets[i]
    let bytes = vm.bundle.readAssetBytes(rec.packRef)
    let gltfFile = readGlbFromBytes(bytes, rec.packRef)
    case rec.kind
    of CharacterAsset:
      let model = loadCharacterModel(gltfFile, rec.scale)
      if model.clips.len > 0:
        model.fitCharacterHeight(rec.scale, 0)
      vm.assets[i].clipCount = model.clips.len
      result[i] = GpuAsset(
        kind: CharacterAsset,
        character: model,
        scale: rec.scale
      )
    of ModelAsset:
      result[i] = GpuAsset(
        kind: ModelAsset,
        model: gltfFile.root,
        scale: rec.scale
      )

proc releaseGpuAssets(assets: var seq[GpuAsset]) =
  for item in assets.mitems:
    case item.kind
    of CharacterAsset:
      if item.character != nil and item.character.file != nil:
        item.character.file.root.clearModelGpu()
    of ModelAsset:
      if item.model != nil:
        item.model.clearModelGpu()

proc runBenchmark*(options: EngineOptions) =
  ## Headless native-speed benchmark: measures pure Nifty game-logic throughput.
  let vm = initNiftyVm(
    options.gameZipPath,
    options.artPackPaths,
    requireNative = options.requireNative
  )
  defer:
    vm.close()

  let ticks = max(1, options.benchmarkTicks)
  echo &"Polyworld Nifty VM Benchmark"
  echo &"  Game:     {vm.bundle.manifest.title} ({options.gameZipPath})"
  echo &"  Backend:  {backendLabel(vm.mainBackend)}"
  echo &"  Compile:  {vm.compileMillis:.2f} ms"
  echo &"  Assets:   {vm.assets.len}"

  let t0 = getMonoTime()
  for i in 0 ..< ticks:
    let input = niftyvm.FrameInput(
      frameIndex: i.int64,
      dtMilli: 16,
      timeMilli: i.int64 * 16,
      keyUp: if (i mod 120) < 90: 1 else: 0,
      keyRight: if (i mod 240) < 60: 1 else: 0,
      keyJump: if (i mod 180) == 10: 1 else: 0,
      mouseDeltaXMilli: if (i mod 60) < 30: 2500 else: -2500
    )
    vm.step(input)
  let elapsedNs = inNanoseconds(getMonoTime() - t0)
  let totalMs = elapsedNs.float64 / 1_000_000.0
  let usPerTick = (elapsedNs.float64 / ticks.float64) / 1_000.0
  let ticksPerSec = ticks.float64 / (elapsedNs.float64 / 1_000_000_000.0)
  echo &"  Ticks:    {ticks} in {totalMs:.2f} ms ({usPerTick:.2f} us/tick, {ticksPerSec:.0f} ticks/sec)"
  echo &"  Last VM:  {vm.lastWorkUnits} work units, {vm.lastPeakMemory} peak bytes, {vm.scene.commands.len} draw cmds"

proc writeStatusJson(path: string, vm: NiftyVm, ok: bool, errorMsg: string,
    preservedGlobals: int, pid: int) =
  if path.len == 0:
    return
  let parent = path.parentDir
  if parent.len > 0:
    createDir(parent)
  var widgetsJson = newJArray()
  for w in vm.uiWidgets:
    let winTitle =
      if w.windowId >= 0 and w.windowId < vm.uiWindows.len:
        vm.uiWindows[w.windowId].title
      else: ""
    widgetsJson.add(%*{
      "id": w.id,
      "window": winTitle,
      "label": w.label,
      "kind": $w.kind,
      "value": w.value,
      "checked": w.checked
    })
  var hudJson = newJArray()
  for n in vm.scene.hudNumbers:
    hudJson.add(%n)
  var logsJson = newJArray()
  for entry in vm.recentLogs:
    logsJson.add(%*{
      "frame": entry.frame,
      "tag": entry.tag,
      "value": entry.value
    })
  let payload = %*{
    "ok": ok,
    "pid": pid,
    "game": vm.bundle.manifest.title,
    "backend": backendLabel(vm.mainBackend),
    "compileMillis": vm.compileMillis,
    "reloadCount": vm.reloadCount,
    "preservedGlobals": preservedGlobals,
    "uiWidgets": widgetsJson,
    "hudNumbers": hudJson,
    "recentLogs": logsJson,
    "error": errorMsg,
    "timestampUnix": getTime().toUnix()
  }
  let tmpPath = path & ".tmp"
  writeFile(tmpPath, payload.pretty() & "\n")
  moveFile(tmpPath, path)

proc consumeSignalFile(path: string): tuple[triggered: bool, statusOnly: bool, preserveState: bool] =
  ## Checks if an external AI/tool created the reload signal file, reads its
  ## optional mode ("status", "reset", or default "reload"), and removes it.
  if path.len == 0 or not fileExists(path):
    return (false, false, true)
  var content = ""
  try:
    content = readFile(path).strip().toLowerAscii()
  except CatchableError:
    discard
  try:
    removeFile(path)
  except CatchableError:
    discard
  if content == "status":
    return (true, true, true)
  (true, false, content != "reset")

proc runEngine*(options: EngineOptions) =
  ## Runs the single-process Polyworld Nifty engine with a live 3D window.
  if options.benchmarkTicks > 0:
    runBenchmark(options)
    return

  let pid = getCurrentProcessId()
  installReloadSignals()
  if options.pidFile.len > 0:
    let parent = options.pidFile.parentDir
    if parent.len > 0: createDir(parent)
    writeFile(options.pidFile, $pid & "\n")
  defer:
    if options.pidFile.len > 0 and fileExists(options.pidFile):
      try:
        removeFile(options.pidFile)
      except CatchableError:
        discard

  let vm = initNiftyVm(
    options.gameZipPath,
    options.artPackPaths,
    requireNative = options.requireNative
  )
  defer:
    vm.close()

  echo &"Polyworld Nifty Engine (pid {pid})"
  echo &"  Game:     {vm.bundle.manifest.title}"
  echo &"  Backend:  {backendLabel(vm.mainBackend)}"
  echo &"  Compile:  {vm.compileMillis:.2f} ms"
  echo &"  Packs:    {vm.bundle.listMountedPacks().join(\", \")}"
  when defined(posix):
    echo &"  Reload:   kill -USR1 {pid} (preserve state) | kill -USR2 {pid} (reset) | R / F5"
  if options.reloadSignalPath.len > 0:
    echo &"  Signal:   touch {options.reloadSignalPath}"
  if options.statusFilePath.len > 0:
    echo &"  Status:   {options.statusFilePath}"
  writeStatusJson(options.statusFilePath, vm, ok = true, errorMsg = "",
    preservedGlobals = 0, pid = pid)

  let wantScreenshot = options.screenshotPath.len > 0
  if wantScreenshot:
    configureCapture(ScreenshotOptions(
      path: options.screenshotPath,
      frames: max(1, options.screenshotFrames)
    ))

  let title = &"{vm.bundle.manifest.title} — Nifty [{backendLabel(vm.mainBackend)}]"
  let window = newGameWindow(
    title,
    ivec2(options.width, options.height),
    options.vsync
  )
  defer:
    window.releaseMouse()
    window.close()

  initSunShadows(lightRadius = 28.0'f32, lightDistance = 55.0'f32)
  sunAzimuth = 32.0'f32
  sunElevation = 66.0'f32
  sunShadowStrength = 0.42'f32
  sunShadowBias = 0.0008'f32
  sunShadowSoftness = 3.2'f32
  updateSunMatrix()
  defer:
    closeSunShadows()

  var occlusionSettings = defaultScreenOcclusionSettings()
  occlusionSettings.radius = 1.05'f32
  occlusionSettings.intensity = 1.35'f32
  occlusionSettings.bias = 0.015'f32
  occlusionSettings.tint = vec3(0.42'f32, 0.44'f32, 0.48'f32)
  occlusionSettings.bodyOcclusion = 0.45'f32
  var occlusion = initScreenOcclusion(
    screenOcclusionSettings("POLYWORLD_NIFTY_SSAO", occlusionSettings)
  )
  defer:
    occlusion.closeScreenOcclusion()

  let scene = newCharacterScene(window)
  scene.useToonShading()
  scene.toon.setRamp(rampImage(0.05'f32, 0.95'f32))
  scene.toon.perPixelLighting = true
  scene.toon.highlightColor = color(1.0, 1.0, 1.0, 1.0)
  scene.toon.shadowColor = color(0.74, 0.76, 0.80, 1.0)
  scene.toon.rimColor = color(1.0, 1.0, 1.0, 0.08)
  defer:
    scene.context.destroy()

  var unitCube = makeUnitCube()
  var gridGround = makeGridGround()
  var skyDome = makeSkyDome()
  defer:
    unitCube.clearModelGpu()
    gridGround.clearModelGpu()
    skyDome.clearModelGpu()

  var gpuAssets = loadGpuAssets(vm)
  defer:
    releaseGpuAssets(gpuAssets)

  var captureTarget: ScreenshotTarget
  defer:
    captureTarget.releaseScreenshotTarget()

  var uiSources = newHudSources(newHudArt())
  uiSources.addDefaultFonts()
  let sk = newHudUi(window, uiSources)

  proc pointerOverUi(vm: NiftyVm, sk: Silky, window: Window): bool =
    if vm.uiWindows.len == 0: return false
    if sk.mouseConsumed: return true
    let
      scale = max(1.0'f32, window.contentScale) * max(0.25'f32, sk.uiScale)
      mx = window.mousePos.x.float32 / scale
      my = window.mousePos.y.float32 / scale
    for w in vm.uiWindows:
      if not w.visible: continue
      var pos = vec2(w.x, w.y)
      var sz = vec2(w.w, w.h)
      if w.title in subWindowStates and subWindowStates[w.title] != nil:
        let st = subWindowStates[w.title]
        if not st.visible: continue
        pos = st.pos
        sz = st.size
      if mx >= pos.x and mx <= pos.x + sz.x and my >= pos.y and my <= pos.y + sz.y:
        return true
    false

  var
    frameIndex: int64 = 0
    elapsedMilli: int64 = 0
    lastTime = getMonoTime()
    renderedFrames = 0
    lastTitleUpdate = getMonoTime()
    lastAutoCheck = getMonoTime()
    lastFingerprint = sourceFingerprint(options.gameZipPath, options.artPackPaths)
    lastArtFingerprint = sourceFingerprint("", options.artPackPaths)
    smoothMicros = 0.0
    discardFirstCapturedDelta = false
    captureWarmupFrames = 0

  proc performReload(preserveState: bool, reason: string) =
    let res = vm.reload(preserveState = preserveState)
    let newArtFp = sourceFingerprint("", options.artPackPaths)
    let artChanged = res.assetsChanged or (newArtFp != lastArtFingerprint)
    lastFingerprint = sourceFingerprint(options.gameZipPath, options.artPackPaths)
    if res.ok:
      if artChanged:
        lastArtFingerprint = newArtFp
        var nextGpu = loadGpuAssets(vm)
        releaseGpuAssets(gpuAssets)
        gpuAssets = nextGpu
      echo &"[hot-reload #{res.reloadCount}] OK ({reason}) in {res.compileMillis:.2f} ms | {backendLabel(res.backend)} | preserved {res.preservedGlobals} globals"
      writeStatusJson(options.statusFilePath, vm, ok = true, errorMsg = "",
        preservedGlobals = res.preservedGlobals, pid = pid)
    else:
      stderr.writeLine(&"[hot-reload] FAILED ({reason}): {res.error} (keeping previous version)")
      writeStatusJson(options.statusFilePath, vm, ok = false, errorMsg = res.error,
        preservedGlobals = 0, pid = pid)

  while not window.closeRequested:
    pollEvents()
    if window.buttonPressed[KeyEscape]:
      window.closeRequested = true
      break

    let now = getMonoTime()
    # Check explicit reload signals (POSIX SIGUSR1/SIGUSR2, signal file, R/F5, or optional --auto-reload).
    if not wantScreenshot:
      if gSigReloadReset.exchange(false):
        performReload(preserveState = false, reason = "SIGUSR2")
      elif gSigReloadPreserve.exchange(false):
        performReload(preserveState = true, reason = "SIGUSR1")
      elif window.buttonPressed[KeyF5]:
        performReload(preserveState = false, reason = "F5")
      elif window.buttonPressed[KeyR]:
        performReload(preserveState = true, reason = "R")
      else:
        let sig = consumeSignalFile(options.reloadSignalPath)
        if sig.triggered:
          if sig.statusOnly:
            writeStatusJson(options.statusFilePath, vm, ok = true, errorMsg = "",
              preservedGlobals = 0, pid = pid)
          else:
            performReload(preserveState = sig.preserveState, reason = "signal-file")
        elif options.autoReload and inMilliseconds(now - lastAutoCheck) >= 200:
          lastAutoCheck = now
          let fp = sourceFingerprint(options.gameZipPath, options.artPackPaths)
          if fp != lastFingerprint:
            performReload(preserveState = true, reason = "auto")

    let rawDtMilli = int64(inNanoseconds(now - lastTime) div 1_000_000)
    lastTime = now
    let dtMilli =
      if wantScreenshot: 16'i64
      else: max(1'i64, min(rawDtMilli, 100'i64))
    elapsedMilli += dtMilli

    let dragLook = window.buttonDown[MouseLeft] or window.buttonDown[MouseRight]
    let overUi = pointerOverUi(vm, sk, window)
    if not wantScreenshot:
      if dragLook and not window.mouseCaptured and not overUi:
        window.captureMouse()
        # macOS warpCursorToCenter() can deliver its synthetic delta on the
        # first mouse-move/drag event (even frames later). Drop that first
        # non-zero delta so clicking anywhere on screen never jerks the camera.
        discardFirstCapturedDelta = true
        captureWarmupFrames = 2
      elif not dragLook and window.mouseCaptured:
        window.releaseMouse()
        discardFirstCapturedDelta = false
        captureWarmupFrames = 0

    var mouseDelta = vec2(0, 0)
    if window.mouseCaptured:
      let scale = max(1.0'f32, window.contentScale)
      let rawDelta = window.mouseDelta.vec2 / scale
      if captureWarmupFrames > 0:
        dec captureWarmupFrames
        if rawDelta.x != 0.0'f32 or rawDelta.y != 0.0'f32:
          discardFirstCapturedDelta = false
      elif discardFirstCapturedDelta:
        if rawDelta.x != 0.0'f32 or rawDelta.y != 0.0'f32:
          discardFirstCapturedDelta = false
      else:
        # Clamp extreme OS spikes while preserving smooth fast turns.
        mouseDelta = vec2(
          clamp(rawDelta.x, -120.0'f32, 120.0'f32),
          clamp(rawDelta.y, -120.0'f32, 120.0'f32)
        )
    let scrollDelta = window.scrollDelta.vec2

    let input = niftyvm.FrameInput(
      frameIndex: frameIndex,
      dtMilli: dtMilli,
      timeMilli: elapsedMilli,
      keyUp: int64(window.buttonDown[KeyUp] or window.buttonDown[KeyW]),
      keyDown: int64(window.buttonDown[KeyDown] or window.buttonDown[KeyS]),
      keyLeft: int64(window.buttonDown[KeyLeft] or window.buttonDown[KeyA]),
      keyRight: int64(window.buttonDown[KeyRight] or window.buttonDown[KeyD]),
      keyJump: int64(window.buttonDown[KeySpace]),
      keySprint: int64(window.buttonDown[KeyLeftShift] or window.buttonDown[KeyRightShift]),
      mouseDeltaXMilli: int64(round(mouseDelta.x * 1000.0'f32)),
      mouseDeltaYMilli: int64(round(mouseDelta.y * 1000.0'f32)),
      mouseScrollMilli: int64(round(scrollDelta.y * 1000.0'f32)),
      mouseLeft: int64(window.buttonDown[MouseLeft]),
      mouseRight: int64(window.buttonDown[MouseRight])
    )
    inc frameIndex

    vm.step(input)
    smoothMicros =
      if smoothMicros == 0.0: vm.lastTickMicros
      else: smoothMicros * 0.92 + vm.lastTickMicros * 0.08

    if not wantScreenshot and inMilliseconds(now - lastTitleUpdate) >= 350:
      lastTitleUpdate = now
      let reloadBadge =
        if vm.lastReloadError.len > 0: " | RELOAD ERR"
        elif vm.reloadCount > 0: &" | rev {vm.reloadCount}"
        else: ""
      window.title = &"{vm.bundle.manifest.title} | Nifty {backendLabel(vm.mainBackend)} | script {smoothMicros:.1f} us{reloadBadge} | coins {vm.scene.hudNumbers[0]}"

    let
      winSize = window.size
      aspect = max(0.1'f32, winSize.x.float32 / max(1, winSize.y).float32)
      cam = vm.scene.camera
      eye =
        if cam.configured: vec3(cam.eyeX, cam.eyeY, cam.eyeZ)
        else: vec3(0, 5, -9)
      target =
        if cam.configured: vec3(cam.targetX, cam.targetY, cam.targetZ)
        else: vec3(0, 1.2, 0)
      view = lookAt(eye, target, vec3(0, 1, 0))
      projection = perspective(55.0'f32, aspect, 0.1'f32, 250.0'f32)

    discard captureTarget.beginScreenshotFrame(window)
    if sunShadowsActive():
      sunDepthPasses(window.size):
        for cmd in vm.scene.commands:
          case cmd.kind
          of DrawBoxCmd:
            scene.toon.transform =
              translate(vec3(cmd.boxX, cmd.boxY, cmd.boxZ)) *
              scale(vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz))
            scene.toon.drawSunDepth(unitCube)
          of DrawModelCmd:
            if cmd.modelAssetId >= 0 and cmd.modelAssetId < gpuAssets.len and
                gpuAssets[cmd.modelAssetId].kind == ModelAsset:
              let item = gpuAssets[cmd.modelAssetId]
              let totalScale = item.scale * cmd.modelScale
              scene.toon.transform =
                translate(vec3(cmd.modelX, cmd.modelY, cmd.modelZ)) *
                rotateY(cmd.modelYaw) *
                scale(vec3(totalScale, totalScale, totalScale))
              scene.toon.drawSunDepth(item.model)
          else:
            discard
        scene.sunDepthPass = true
        for cmd in vm.scene.commands:
          if cmd.kind == DrawCharacterCmd:
            if cmd.charAssetId >= 0 and cmd.charAssetId < gpuAssets.len and
                gpuAssets[cmd.charAssetId].kind == CharacterAsset:
              let model = gpuAssets[cmd.charAssetId].character
              let clipIdx =
                if model.clips.len > 0: cmd.charClip mod model.clips.len
                else: 0
              scene.drawCharacter(
                model,
                vec3(cmd.charX, cmd.charY, cmd.charZ),
                cmd.charYaw,
                clipIdx,
                cmd.charAnimTime
              )
        scene.sunDepthPass = false

    setRenderViewport(window.size)
    scene.beginCharacters(window, view, projection, eye)
    clearFrame(color(
      vm.scene.skyR.float32 / 255.0'f32,
      vm.scene.skyG.float32 / 255.0'f32,
      vm.scene.skyB.float32 / 255.0'f32,
      1.0'f32
    ))

    # Pass 0: Unlit bluish sky gradient dome centered on the camera.
    let savedLighting = scene.toon.lighting
    scene.toon.lighting = UnlitLighting
    scene.toon.tint = color(1, 1, 1, 1)
    scene.toon.transform = translate(eye)
    scene.toon.draw(skyDome)
    scene.toon.lighting = savedLighting

    # Pass 1: Static level scenery (ground, boxes, static models).
    for cmd in vm.scene.commands:
      case cmd.kind
      of DrawGroundCmd:
        let size = cmd.halfSize * 2.0'f32
        scene.toon.tint = color(
          cmd.r1.float32 / 255.0'f32,
          cmd.g1.float32 / 255.0'f32,
          cmd.b1.float32 / 255.0'f32,
          1.0'f32
        )
        scene.toon.transform = scale(vec3(size, 1.0'f32, size))
        scene.toon.draw(gridGround)
      of DrawBoxCmd:
        scene.toon.tint = color(
          cmd.boxR.float32 / 255.0'f32,
          cmd.boxG.float32 / 255.0'f32,
          cmd.boxB.float32 / 255.0'f32,
          1.0'f32
        )
        scene.toon.transform =
          translate(vec3(cmd.boxX, cmd.boxY, cmd.boxZ)) *
          scale(vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz))
        scene.toon.draw(unitCube)
      of DrawModelCmd:
        if cmd.modelAssetId >= 0 and cmd.modelAssetId < gpuAssets.len and
            gpuAssets[cmd.modelAssetId].kind == ModelAsset:
          let item = gpuAssets[cmd.modelAssetId]
          let totalScale = item.scale * cmd.modelScale
          scene.toon.tint = color(1, 1, 1, 1)
          scene.toon.transform =
            translate(vec3(cmd.modelX, cmd.modelY, cmd.modelZ)) *
            rotateY(cmd.modelYaw) *
            scale(vec3(totalScale, totalScale, totalScale))
          scene.toon.draw(item.model)
      of DrawCharacterCmd:
        discard

    # Capture scenery depth so characters cast contact AO while keeping their colors.
    occlusion.captureGround(window.size, captureTarget.framebuffer)

    # Pass 2: Animated characters.
    for cmd in vm.scene.commands:
      if cmd.kind == DrawCharacterCmd:
        if cmd.charAssetId >= 0 and cmd.charAssetId < gpuAssets.len and
            gpuAssets[cmd.charAssetId].kind == CharacterAsset:
          let model = gpuAssets[cmd.charAssetId].character
          let clipIdx =
            if model.clips.len > 0: cmd.charClip mod model.clips.len
            else: 0
          scene.drawCharacter(
            model,
            vec3(cmd.charX, cmd.charY, cmd.charZ),
            cmd.charYaw,
            clipIdx,
            cmd.charAnimTime
          )

    scene.finishCharacters()
    occlusion.applyScreenOcclusion(window.size, projection, captureTarget.framebuffer)

    # Pass 3: Script-registered Silky UI windows (sliders, checkboxes, labels).
    if vm.uiWindows.len > 0:
      sk.beginGameUi(window, window.size)
      sk.beginDsl()
      try:
        for wi in 0 ..< vm.uiWindows.len:
          if not vm.uiWindows[wi].visible: continue
          let winTitle = vm.uiWindows[wi].title
          let winPos = vec2(vm.uiWindows[wi].x, vm.uiWindows[wi].y)
          let winSize = vec2(vm.uiWindows[wi].w, vm.uiWindows[wi].h)
          subWindow(winTitle, vm.uiWindows[wi].visible, winPos, winSize):
            for widgetIdx in 0 ..< vm.uiWidgets.len:
              if vm.uiWidgets[widgetIdx].windowId != wi: continue
              let wKind = vm.uiWidgets[widgetIdx].kind
              let wLabel = vm.uiWidgets[widgetIdx].label
              let wKey = "nifty_ui_" & $wi & "_" & $widgetIdx
              case wKind
              of UiSliderWidget:
                text(wKey & "_lbl"):
                  characters wLabel & ": " & $vm.uiWidgets[widgetIdx].value
                var vInt = int(vm.uiWidgets[widgetIdx].value)
                scrubber(
                  wKey,
                  vInt,
                  int(vm.uiWidgets[widgetIdx].minVal),
                  int(vm.uiWidgets[widgetIdx].maxVal),
                  $vInt
                )
                vm.uiWidgets[widgetIdx].value = int64(vInt)
              of UiCheckboxWidget:
                checkBox(wLabel, vm.uiWidgets[widgetIdx].checked)
              of UiLabelWidget:
                text(wKey & "_val"):
                  characters wLabel & ": " & $vm.uiWidgets[widgetIdx].value
      finally:
        sk.endDsl()
      sk.finishUi()

    inc renderedFrames
    if wantScreenshot and captureFrame(window, renderedFrames):
      break
    window.presentFrame()
    waitForDisplay()
