## Single-process Polyworld Nifty Engine runtime & 3D renderer.
##
## Loads a sandboxed game `.zip` and mounted art-pack `.zip`s via `niftyvm`,
## uploads declared `.glb` character and prop assets from zip bytes into
## Polyworld's GPU renderer, and drives a 60+ FPS 3D window from the game's
## Nifty script.

import
  std/[atomics, options, json, math, monotimes, os, strformat, strutils, tables, times],
  chroma, gltf, pixie, silky, vmath, windy, paddy,
  characters, modelresources, niftypack, niftyvm, renderer,
  rtscameras, screenocclusions, screenshots, shadows, toon, viewers
import niftyterrain, pathing, quadterrain
import niftyeffects, particles, clickmarks
import niftyduplex
import niftyhud
when defined(windows):
  import niftysteampads
const DesktopGL = not (defined(useDirectX) or defined(useVulkan) or defined(useMetal4) or defined(emscripten))
when DesktopGL:
  import backends/opengl/[stationrenderer, oceanrenderer, niftymeshes]
from assets import NoTrees, NoRocks, TerrainAssets

from silky/widgets as silkyWidgets import nil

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
    interpreted*: bool
    width*: int32 = 1280
    height*: int32 = 720
    vsync*: bool = true
    screenshotPath*: string
    screenshotFrames*: int = 20
    benchmarkTicks*: int = 0
    pidFile*: string
    reloadSignalPath*: string
    statusFilePath*: string
    autoReload*: bool = true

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
    # Opaque texels, but leave depth clear for worlds larger than the dome.
    alphaMode: BlendAlphaMode,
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

proc loadGpuAssets(vm: NiftyVm): seq[GpuAsset] =
  result = newSeq[GpuAsset](vm.assets.len)
  for i in 0 ..< vm.assets.len:
    let rec = vm.assets[i]
    let gltfFile = if rec.file != nil: rec.file else: readGlbFromBytes(vm.bundle.readAssetBytes(rec.packRef), rec.packRef)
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
  ## Measure Nifty game-logic throughput without rendering.
  let vm = initNiftyVm(options.gameZipPath, options.artPackPaths, interpreted = options.interpreted)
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
    var buttons: set[Button]
    if (i mod 120) < 90: buttons.incl(KeyUp)
    if (i mod 240) < 60: buttons.incl(KeyRight)
    let input = niftyvm.FrameInput(
      down: buttons, pressed: if (i mod 180) == 10: {KeySpace} else: {},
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
    "compileMillis": if ok: vm.compileMillis else: vm.lastReload.compileMillis,
    "reloadCount": vm.reloadCount,
    "preservedGlobals": preservedGlobals,
    "reusedRuntime": vm.lastReload.reusedRuntime,
    "fullRecompile": vm.lastReload.stats.fullRecompile,
    "changedFiles": vm.lastReload.stats.changedFiles,
    "recompiledDefs": vm.lastReload.stats.recompiledDefs,
    "nativeCacheHits": vm.lastReload.stats.nativeCacheHits,
    "nativeCacheMisses": vm.lastReload.stats.nativeCacheMisses,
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

  let wantScreenshot = options.screenshotPath.len > 0
  let watchSources = options.autoReload and not wantScreenshot
  proc fingerprint(): string =
    if watchSources:
      # A status report in a mounted directory must not trigger another reload.
      result = sourceFingerprint(options.gameZipPath, options.artPackPaths, options.statusFilePath)

  # Snapshot before loading so edits saved during compilation are seen next poll.
  var lastFingerprint = fingerprint()
  let vm = initNiftyVm(options.gameZipPath, options.artPackPaths,
    interpreted = options.interpreted, statusFilePath = options.statusFilePath)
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

  let duplex = if not wantScreenshot: newDuplexPlayer() else: nil
  defer: duplex.close()
  if wantScreenshot:
    configureCapture(ScreenshotOptions(
      path: options.screenshotPath,
      frames: max(1, options.screenshotFrames)
    ))

  let title = &"{vm.bundle.manifest.title} — Nifty [{backendLabel(vm.mainBackend)}]"
  let window = newGameWindow(
    title,
    ivec2(options.width, options.height),
    options.vsync,
    openglVersion = when defined(emscripten): OpenGL3Dot3
                    elif DesktopGL: (if vm.ocean != nil: OpenGL4Dot3 else: OpenGL4Dot1)
                    else: OpenGL4Dot1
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
  var
    particleSystem: ParticleSystem
    particleReady = false
    orderMarks: array[bool, ClickMarkSystem]
    marksReady: array[bool, bool]
  defer:
    if particleReady: particleSystem.closeParticles()
    for attack in [false, true]:
      if marksReady[attack]: orderMarks[attack].closeClickMarks()

  proc clearEffects() =
    particleSystem.clearParticles()
    for marks in orderMarks.mitems: marks.clearClickMarks()

  proc renderEffects(dt: float32, view, projection: Mat4) =
    if vm.effects == nil: return
    particleSystem.advanceParticles(dt)
    for marks in orderMarks.mitems: marks.advanceClickMarks(dt)
    for event in vm.effects.requests:
      if event.op in {BurstOp, SpanOp, FlightOp} and not particleReady:
        particleSystem = initParticleSystem()
        particleReady = true
      case event.op
      of BurstOp: particleSystem.emitParticleBurst(event.kind, event.origin)
      of SpanOp: particleSystem.emitParticleSpan(event.kind, event.origin, event.target)
      of FlightOp: particleSystem.emitParticleFlight(event.kind, event.origin, event.target, event.duration)
      of MarkOp:
        if not marksReady[event.attack]:
          orderMarks[event.attack] = initClickMarks(orderMarkSettings(event.attack))
          marksReady[event.attack] = true
        orderMarks[event.attack].emitClickMark(event.origin)
      of ClearOp: clearEffects()
    let vp = projection * view
    particleSystem.drawParticles(vp,
      vec3(view[0,0], view[1,0], view[2,0]), vec3(view[0,1], view[1,1], view[2,1]),
      -vec3(view[0,2], view[1,2], view[2,2]))
    for attack in [false, true]:
      if marksReady[attack]: orderMarks[attack].drawClickMarks(vp)
  var gridGround = makeGridGround()
  var bakedTerrain: ScriptTerrain
  var terrainInitializedHere = false
  proc tint(rgb: int): Vec3 =
    vec3((rgb shr 16).float32, ((rgb shr 8) and 255).float32, (rgb and 255).float32) / 255'f32
  proc prepareTerrain() =
    if bakedTerrain == vm.terrain: return
    vm.terrain.activate()
    if not terrainInitializedHere:
      let grid = newImage(64, 64)
      grid.fill(rgbx(255,255,255,255))
      for i in 0..<64:
        grid[i,0] = rgbx(207,207,207,255)
        grid[0,i] = rgbx(207,207,207,255)
      initTerrain(treeStyle=NoTrees, rockStyle=NoRocks,
        settings=TerrainAssets(size:64), materialImages=[grid])
      terrainInitializedHere = true
    let palette = vm.terrain.palette
    setEnvironmentPalette(color(1,1,1,1), color(0.64,0.64,0.64,1), scene.toon.lightDirection)
    setTileMaterial(GrassTile.int,0,0,tint(palette[0]),tint(palette[2]),0)
    setTileMaterial(StoneTile.int,0,0,tint(palette[1]),tint(palette[2]),1)
    terrainTextureScale = 1
    bakeTerrain(rebuildWalkability=false)
    bakedTerrain = vm.terrain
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

  proc design(): HudDesign =
    if vm.graph != nil: result = vm.graph.hud
  var
    hud = design()
    hudZoom = 1'f32
  let sk = newHudUi(window, hud.hudSources(), hud.fitScale(window.size))
  var imageTextures: seq[uint32]

  proc releaseImageTextures() =
    for texture in imageTextures:
      if texture != 0: sk.deleteUiTexture(texture)
    imageTextures.setLen(0)
  defer: releaseImageTextures()

  proc drawImageOverlay() =
    let graphics = vm.graphics
    imageTextures.setLen(graphics.surfaces.len)
    proc drawSurface(i, x, y, zoom: int) =
      let img = graphics.surfaces[i].image
      if imageTextures[i] == 0:
        imageTextures[i] = sk.allocateUiTexture(img.width, img.height, nearest = true)
      if graphics.surfaces[i].dirty:
        sk.uploadUiTextureRows(imageTextures[i], img, 0, img.height)
        graphics.surfaces[i].dirty = false
      let size = vec2(img.width.float32, img.height.float32)
      sk.drawTexture(imageTextures[i], vec2(x.float32, y.float32), size * zoom.float32, size)
    let (token, zoom) = graphics.pixelFrame
    if token != 0:
      let img = graphics.surfaceImage(token)
      drawSurface(token - 1, (graphics.viewport.x - img.width * zoom) div 2,
        (graphics.viewport.y - img.height * zoom) div 2, zoom)
    for p in graphics.placements:
      drawSurface(p.index, p.x, p.y, 1)

  proc bindSceneUi() =
    if vm.graph == nil: return
    vm.graph.projectPoint = proc(x, y, z: int64): ProjectedPoint =
      let camera = cameraMatrices(vm.scene.camera, window.size)
      let clip = camera.projection * (camera.view * vec4(x.float32 / 1000,
        y.float32 / 1000, z.float32 / 1000, 1))
      if clip.w > 0 and abs(clip.x) <= clip.w and abs(clip.y) <= clip.w and abs(clip.z) <= clip.w:
        result = (true, round((1 + clip.x / clip.w) * sk.size.x / 2).int64,
          round((1 - clip.y / clip.w) * sk.size.y / 2).int64)
    vm.graph.pickGround = proc(): GroundHit =
      let camera = cameraMatrices(vm.scene.camera, window.size)
      let (origin, ray) = mouseRay(window.mousePos.vec2, window.size.vec2, camera.projection * camera.view)
      if vm.terrain.ready:
        let hit = vm.terrain.pickTerrain(origin, ray)
        if hit.hit: return (true, round(hit.position.x*1000).int64, round(hit.position.z*1000).int64)
        # Continue the camera drag on the reference plane beyond the map edge.
      if abs(ray.y) < 0.0001: return
      let t = -origin.y / ray.y
      if not (t >= 0 and t <= 1): return
      let hit = origin + ray * t
      let x = round(hit.x.float64 * 1000)
      let z = round(hit.z.float64 * 1000)
      if x >= low(int64).float64 and x < high(int64).float64 and
          z >= low(int64).float64 and z < high(int64).float64:
        result = (true, x.int64, z.int64)
    sk.bindHud(vm.graph)
    var panel: SubWindowState
    var body: tuple[state: FrameState, originPos: Vec2]
    var widgetKeys: Table[(string, string), string]
    vm.graph.panel = proc(title: string, x, y, w, h: int): int =
      var shown = true
      panel = sk.subWindowStart(window, title, shown, some(vec2(x.float32, y.float32)),
        some(vec2(clamp(w, 120, 1600).float32, clamp(h, 80, 1600).float32)))
      vm.uiWindows.add UiWindowRecord(id: vm.uiWindows.len, title: title, visible: shown,
        x: panel.pos.x, y: panel.pos.y, w: panel.size.x, h: panel.size.y)
      if not panel.minimized:
        body = sk.frameStart(title, panel.bodyPos, panel.bodySize)
      if not shown: -1 elif panel.minimized: 0 else: 1
    vm.graph.control = proc(kind: PanelControl, label: string, current: bool): bool =
      if panel == nil or panel.minimized: return current
      result = current
      case kind
      of PanelSeparator:
        let width = max(1'f32, sk.size.x - 2 * sk.theme.padding.float32)
        sk.drawRect(sk.at + vec2(0, 2), vec2(width, 1), rgbx(73, 70, 62, 255))
        # A divider follows the frame width and never needs horizontal scrolling.
        sk.advance(vec2(0, 5))
        return
      of PanelCheckBox: silkyWidgets.checkBox(label, result)
      of PanelRadio: silkyWidgets.radioButton(label, result, true)
      of PanelButton:
        silkyWidgets.button(label):
          result = true
        return
      vm.uiWidgets.add UiWidgetRecord(id: vm.uiWidgets.len, windowId: vm.uiWindows.high,
        kind: UiCheckboxWidget, label: label, checked: result)
    vm.graph.scrub = proc(label: string, current, lo, hi: int): int =
      if panel == nil or panel.minimized: return current
      let win = vm.uiWindows.high
      let key = (vm.uiWindows[win].title, label)
      if key notin widgetKeys: widgetKeys[key] = key[0] & "\x1f" & label
      result = current
      silkyWidgets.text(label)
      silkyWidgets.scrubber(widgetKeys[key], result, lo, hi, $current)
      vm.uiWidgets.add UiWidgetRecord(id: vm.uiWidgets.len, windowId: win,
        kind: UiSliderWidget, label: label, minVal: lo, maxVal: hi, value: result)
    vm.graph.showNumber = proc(label: string, number: int64) =
      if panel == nil or panel.minimized: return
      silkyWidgets.text(label & ": " & $number)
      vm.uiWidgets.add UiWidgetRecord(id: vm.uiWidgets.len, windowId: vm.uiWindows.high,
        kind: UiLabelWidget, label: label, value: number)
    vm.graph.endPanel = proc() =
      if panel != nil:
        if not panel.minimized: sk.frameEnd(window, body.state, body.originPos)
        sk.subWindowEnd(window, panel)
        panel = nil

  bindSceneUi()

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
        if st.minimized: sz.y = (sk.theme.headerHeight + sk.theme.border * 2).float32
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
    statusPending = true
    lastPreserved = 0
    smoothMicros = 0.0
    discardFirstCapturedDelta = false
    captureWarmupFrames = 0

  proc setMouseCapture(captured: bool) =
    if captured == window.mouseCaptured: return
    if captured:
      window.captureMouse()
      # Drop the cursor warp some platforms deliver after entering relative mode.
      discardFirstCapturedDelta = true
      captureWarmupFrames = 2
    else:
      window.releaseMouse()
      discardFirstCapturedDelta = false
      captureWarmupFrames = 0

  when DesktopGL:
    var stationRenderer: StationRenderer
    var oceanRenderer: OceanRenderer
    var materials: MaterialRenderer
    defer:
      materials.close()
      stationRenderer.close()
      oceanRenderer.close()
    materials.linkMaterials(vm.bundle.shaders)

  proc performReload(preserveState: bool, reason: string, onlyIfChanged = false) =
    let current = fingerprint()
    if onlyIfChanged and current == lastFingerprint:
      return
    lastFingerprint = current
    duplex.close()
    vm.voice.resetVoice()
    proc tryShaders(shaders: GameShaders) =
      when DesktopGL:
        if shaders.materials != nil: materials.linkMaterials(shaders)
        elif stationRenderer.active: stationRenderer.linkShaders(shaders)
        elif oceanRenderer.active: oceanRenderer.linkShaders(shaders)
    let res = vm.reload(preserveState = preserveState, linkShaders = tryShaders)
    lastPreserved = res.preservedGlobals
    statusPending = true
    if res.ok:
      if not res.reusedRuntime:
        clearEffects()
        releaseImageTextures()
        if hud != design():
          hud = design()
          sk.setAtlas(hud.hudSources().build(hud.fitScale(window.size, hudZoom)))
        bindSceneUi()
      if res.assetsChanged:
        var nextGpu = loadGpuAssets(vm)
        releaseGpuAssets(gpuAssets)
        gpuAssets = nextGpu
      let mode = if res.reusedRuntime: "live" else: "rebuilt"
      echo &"[hot-reload #{res.reloadCount}] OK ({reason}) in {res.compileMillis:.2f} ms | " &
        &"{backendLabel(res.backend)} | {mode} | definitions rebuilt {res.stats.recompiledDefs} | " &
        &"native cache {res.stats.nativeCacheHits} hits, {res.stats.nativeCacheMisses} misses"
    else:
      stderr.writeLine(&"[hot-reload] FAILED ({reason}): {res.error} (keeping previous version)")

  proc drawWorld(dtMilli: int64) =
    if vm.graphics.pixelFrame.token != 0:
      discard captureTarget.beginScreenshotFrame(window)
      setRenderViewport(window.size)
      clearFrame(color(0, 0, 0, 1))
      return
    let pass = vm.scene.commands.worldPass
    let post = vm.scene.postMaterial
    if post != 0 and (not DesktopGL or pass != StandardPass):
      raise newException(NiftyVmError, "Post-processing requires a standard desktop OpenGL scene")
    when DesktopGL:
      # Release stale material resources even when a reload switches world passes.
      materials.linkMaterials(vm.bundle.shaders)
      if vm.station == nil: stationRenderer.close()
      if vm.ocean == nil: oceanRenderer.close()
    case pass
    of StationPass:
      when DesktopGL:
        let output = captureTarget.beginScreenshotFrame(window)
        stationRenderer.drawStation(vm.station, vm.bundle, vm.scene.camera,
          vm.scene.commands, window.size, output)
        return
      else:
        raise newException(NiftyVmError, "Station scenes require desktop OpenGL")
    of OceanPass:
      when DesktopGL:
        let output = captureTarget.beginScreenshotFrame(window)
        oceanRenderer.drawOcean(vm.ocean, vm.bundle, vm.scene.camera,
          vm.scene.commands[0], window.size, output)
        return
      else:
        raise newException(NiftyVmError, "Ocean rendering requires desktop OpenGL 4.3")
    of StandardPass: discard
    let (eye, view, projection) = cameraMatrices(vm.scene.camera, window.size)
    var drawLayers = false
    for cmd in vm.scene.commands:
      if cmd.kind == DrawTerrainCmd:
        prepareTerrain()
        drawLayers = true
        break

    discard captureTarget.beginScreenshotFrame(window)
    if sunShadowsActive():
      sunDepthPasses(window.size):
        if drawLayers: drawTerrainSunDepth()
        for cmd in vm.scene.commands:
          case cmd.kind
          of DrawBoxCmd:
            scene.toon.transform =
              cmd.matrixWorld *
              scale(vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz))
            scene.toon.drawSunDepth(unitCube)
          of DrawModelCmd:
            if cmd.modelAssetId >= 0 and cmd.modelAssetId < gpuAssets.len and
                gpuAssets[cmd.modelAssetId].kind == ModelAsset:
              let item = gpuAssets[cmd.modelAssetId]
              let totalScale = item.scale * cmd.modelScale
              scene.toon.transform =
                cmd.matrixWorld *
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
                cmd.matrixWorld,
                clipIdx,
                cmd.charAnimTime,
                cmd.charFromClip, cmd.charFromTime, cmd.charFromWeight
              )
        scene.sunDepthPass = false

    setRenderViewport(window.size)
    scene.beginCharacters(window, view, projection, eye)
    var worldSize = window.size
    when DesktopGL:
      if post != 0:
        let divisor = vm.scene.postDivisor.int32
        worldSize = ivec2(max(1'i32, worldSize.x div divisor), max(1'i32, worldSize.y div divisor))
        materials.beginPost(worldSize)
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
    if not drawLayers: scene.toon.draw(skyDome)
    scene.toon.lighting = savedLighting

    # Pass 1: Static level scenery (ground, boxes, static models).
    for cmd in vm.scene.commands:
      case cmd.kind
      of DrawTerrainCmd:
        drawTerrain(projection * view, drawProps=false)
      of DrawGroundCmd:
        let size = cmd.halfSize * 2.0'f32
        scene.toon.tint = color(
          cmd.r1.float32 / 255.0'f32,
          cmd.g1.float32 / 255.0'f32,
          cmd.b1.float32 / 255.0'f32,
          1.0'f32
        )
        scene.toon.transform = cmd.matrixWorld * scale(vec3(size, 1.0'f32, size))
        scene.toon.draw(gridGround)
      of DrawBoxCmd, DrawBufferGeometryCmd:
        if cmd.kind == DrawBufferGeometryCmd or cmd.boxMaterial != 0:
          when DesktopGL:
            if cmd.kind == DrawBoxCmd and not materials.hasBox:
              let prim = unitCube.mesh.primitives[0]
              materials.uploadBox(prim.points, prim.normals, prim.uvs, prim.indices16)
            materials.drawMaterial(cmd, view, projection)
            continue
          else:
            raise newException(NiftyVmError, "ShaderMaterial requires desktop OpenGL")
        scene.toon.tint = color(
          cmd.boxR.float32 / 255.0'f32,
          cmd.boxG.float32 / 255.0'f32,
          cmd.boxB.float32 / 255.0'f32,
          1.0'f32
        )
        scene.toon.transform =
          cmd.matrixWorld *
          scale(vec3(cmd.boxSx, cmd.boxSy, cmd.boxSz))
        scene.toon.draw(unitCube)
      of DrawModelCmd:
        if cmd.modelAssetId >= 0 and cmd.modelAssetId < gpuAssets.len and
            gpuAssets[cmd.modelAssetId].kind == ModelAsset:
          let item = gpuAssets[cmd.modelAssetId]
          let totalScale = item.scale * cmd.modelScale
          scene.toon.tint = color(1, 1, 1, 1)
          scene.toon.transform =
            cmd.matrixWorld *
            scale(vec3(totalScale, totalScale, totalScale))
          scene.toon.draw(item.model)
      of DrawCharacterCmd, DrawBatchCmd, DrawOceanCmd:
        discard

    # Capture scenery depth so characters cast contact AO while keeping their colors.
    if post != 0: occlusion.captureGround(worldSize)
    else: occlusion.captureGround(worldSize, captureTarget.framebuffer)

    # Pass 2: Animated characters.
    for cmd in vm.scene.commands:
      if cmd.kind == DrawCharacterCmd:
        if cmd.charAssetId >= 0 and cmd.charAssetId < gpuAssets.len and
            gpuAssets[cmd.charAssetId].kind == CharacterAsset:
          let model = gpuAssets[cmd.charAssetId].character
          let clipIdx =
            if model.clips.len > 0: cmd.charClip mod model.clips.len
            else: 0
          when DesktopGL:
            var saved = if cmd.charMaterial != 0: materials.characterProgram(cmd.charMaterial) else: nil
            if cmd.charMaterial != 0: scene.toon.swapSurfaceProgram(saved)
          defer:
            when DesktopGL:
              if cmd.charMaterial != 0: scene.toon.swapSurfaceProgram(saved)
          scene.drawCharacter(
            model,
            cmd.matrixWorld,
            clipIdx,
            cmd.charAnimTime,
            cmd.charFromClip, cmd.charFromTime, cmd.charFromWeight
          )

    scene.finishCharacters()
    if drawLayers:
      for span in waterLayerRanges:
        if span.len > 0:
          drawSolidWater(projection * view, tint(vm.terrain.palette[3]), 1, 0, span.a, span.len, false)
    if post != 0: occlusion.applyScreenOcclusion(worldSize, projection)
    else: occlusion.applyScreenOcclusion(worldSize, projection, captureTarget.framebuffer)
    renderEffects(dtMilli.float32 / 1000'f, view, projection)
    when DesktopGL:
      if post != 0: materials.finishPost(post, view, projection)

  # Discovery can block on device enumeration. Never scan on a frame timer.
  var padsReady = false
  when defined(windows):
    var steamPads: SteamPads
  proc discoverPads() =
    try:
      discoverGamepads()
      padsReady = true
    except PaddyError as e:
      stderr.writeLine("Gamepad discovery failed: ", e.msg)
    when defined(windows):
      steamPads.discover()
  if not wantScreenshot: discoverPads()
  defer:
    if padsReady: closeGamepads()
    when defined(windows): steamPads.close()

  while not window.closeRequested:
    pollEvents()
    if window.mouseCaptured and (not window.focused or
        (vm.station != nil and window.buttonPressed[KeyEscape])):
      setMouseCapture(false)
    elif window.buttonPressed[KeyEscape] and not vm.bundle.manifest.handlesEscape:
      window.closeRequested = true
      break

    let now = getMonoTime()
    # Explicit reloads and resets take priority over automatic checks.
    if not wantScreenshot:
      if window.buttonPressed[KeyF6]: discoverPads()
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
            statusPending = true
          else:
            performReload(preserveState = sig.preserveState, reason = "signal-file")
        elif watchSources and inMilliseconds(now - lastAutoCheck) >= 200:
          lastAutoCheck = now
          performReload(preserveState = true, reason = "auto", onlyIfChanged = true)

    let rawDtMilli = int64(inNanoseconds(now - lastTime) div 1_000_000)
    lastTime = now
    let dtMilli =
      if wantScreenshot: 16'i64
      else: max(1'i64, min(rawDtMilli, 100'i64))
    elapsedMilli += dtMilli

    let dragLook = window.buttonDown[MouseLeft] or window.buttonDown[MouseRight]
    let overUi = pointerOverUi(vm, sk, window)
    if vm.graph == nil and not wantScreenshot:
      if dragLook and not overUi: setMouseCapture(true)
      elif not dragLook: setMouseCapture(false)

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

    # Consume edges even in the background, but only deliver them in focus.
    var pads: seq[Gamepad]
    if padsReady:
      try:
        pads = pollGamepads()
      except PaddyError as e:
        stderr.writeLine("Gamepad polling failed: ", e.msg)
        closeGamepads()
        padsReady = false
    when defined(windows):
      if not wantScreenshot: steamPads.pollFallback(pads)
    let input = niftyvm.FrameInput(
      gamepads: if window.focused: move(pads) else: @[],
      down: set[Button](window.buttonDown), pressed: set[Button](window.buttonPressed),
      overUi: overUi, captured: window.mouseCaptured,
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

    if vm.graph != nil:
      vm.uiWindows.setLen(0)
      vm.uiWidgets.setLen(0)
    if hud.normal.x > 0: hudZoom.updateHudZoom(window)
    sk.beginHud(window, window.size, vm.graph, hudZoom)
    vm.graphics.viewport = sk.size.ivec2
    let recording = vm.voice.phase == VoiceRecording
    let talkHeld = vm.voice.voiceKeys(input.down, input.pressed,
      window.focused and not wantScreenshot, input.gamepads)
    vm.step(input)
    duplex.pump(vm.voice, window.focused, talkHeld)
    if vm.graph != nil and not wantScreenshot:
      if vm.graph.closeRequested: window.closeRequested = true
      case vm.graph.captureRequest
      of StartCapture: setMouseCapture(true)
      of EndCapture: setMouseCapture(false)
      of KeepCapture: discard
    smoothMicros =
      if smoothMicros == 0.0: vm.lastTickMicros
      else: smoothMicros * 0.92 + vm.lastTickMicros * 0.08

    if not wantScreenshot and (recording != (vm.voice.phase == VoiceRecording) or
        inMilliseconds(now - lastTitleUpdate) >= 350):
      lastTitleUpdate = now
      let reloadBadge =
        if vm.lastReloadError.len > 0: " | RELOAD ERR"
        elif vm.reloadCount > 0: &" | rev {vm.reloadCount}"
        else: ""
      let mic = if vm.voice.phase == VoiceRecording: "[Recording] " else: ""
      window.title = &"{mic}{vm.bundle.manifest.title} | Nifty {backendLabel(vm.mainBackend)} | script {smoothMicros:.1f} us{reloadBadge}"

    drawWorld(dtMilli)

    # Pass 3: Script-registered Silky UI windows (sliders, checkboxes, labels).
    if vm.graph == nil and vm.uiWindows.len > 0:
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
    drawImageOverlay()
    sk.finishUi()

    if statusPending:
      writeStatusJson(options.statusFilePath, vm, ok = vm.lastReloadError.len == 0,
        errorMsg = vm.lastReloadError, preservedGlobals = lastPreserved, pid = pid)
      statusPending = false
    inc renderedFrames
    if wantScreenshot and captureFrame(window, renderedFrames):
      break
    window.presentFrame()
    waitForDisplay()
