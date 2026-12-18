## Single-process Polyworld Nifty Engine runtime & 3D renderer.
##
## Loads a sandboxed game `.zip` and mounted art-pack `.zip`s via `niftyvm`,
## uploads declared `.glb` character and prop assets from zip bytes into
## Polyworld's GPU renderer, and drives a 60+ FPS 3D window from the game's
## Nifty script.

import
  std/[math, monotimes, os, strformat, strutils, tables, times],
  chroma, gltf, pixie, vmath, windy,
  characters, common, modelresources, niftypack, niftyvm, renderer,
  screenshots, shadows, toon, viewers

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

  GpuAsset = object
    kind: PackAssetKind
    character: CharacterModel
    model: Node
    scale: float32

proc makeUnitCube(): Node =
  ## Builds a 1x1x1 cube centered at origin with outward normals for toon shading.
  var
    points: seq[Vec3]
    normals: seq[Vec3]
    uvs: seq[Vec2]
    indices: seq[uint16]

  proc addFace(n, a, b, c, d: Vec3) =
    let base = points.len.uint16
    points.add([a, b, c, d])
    normals.add([n, n, n, n])
    uvs.add([vec2(0, 0), vec2(1, 0), vec2(1, 1), vec2(0, 1)])
    indices.add([base, base + 1, base + 2, base, base + 2, base + 3])

  let h = 0.5'f32
  # +Y top
  addFace(vec3(0, 1, 0), vec3(-h, h, -h), vec3(-h, h, h), vec3(h, h, h), vec3(h, h, -h))
  # -Y bottom
  addFace(vec3(0, -1, 0), vec3(-h, -h, h), vec3(-h, -h, -h), vec3(h, -h, -h), vec3(h, -h, h))
  # +Z front
  addFace(vec3(0, 0, 1), vec3(-h, -h, h), vec3(h, -h, h), vec3(h, h, h), vec3(-h, h, h))
  # -Z back
  addFace(vec3(0, 0, -1), vec3(h, -h, -h), vec3(-h, -h, -h), vec3(-h, h, -h), vec3(h, h, -h))
  # +X right
  addFace(vec3(1, 0, 0), vec3(h, -h, h), vec3(h, -h, -h), vec3(h, h, -h), vec3(h, h, h))
  # -X left
  addFace(vec3(-1, 0, 0), vec3(-h, -h, -h), vec3(-h, -h, h), vec3(-h, h, h), vec3(-h, h, -h))

  let mat = Material(
    name: "unit_cube_mat",
    baseColorFactor: color(1, 1, 1, 1),
    roughnessFactor: 0.9'f32,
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
    let input = FrameInput(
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

proc runEngine*(options: EngineOptions) =
  ## Runs the single-process Polyworld Nifty engine with a live 3D window.
  if options.benchmarkTicks > 0:
    runBenchmark(options)
    return

  let vm = initNiftyVm(
    options.gameZipPath,
    options.artPackPaths,
    requireNative = options.requireNative
  )
  defer:
    vm.close()

  echo &"Polyworld Nifty Engine"
  echo &"  Game:     {vm.bundle.manifest.title}"
  echo &"  Backend:  {backendLabel(vm.mainBackend)}"
  echo &"  Compile:  {vm.compileMillis:.2f} ms"
  echo &"  Packs:    {vm.bundle.listMountedPacks().join(\", \")}"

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
    window.close()

  initUnshadowedShadows()
  defer:
    closeUnshadowedShadows()

  let scene = newCharacterScene(window)
  scene.useToonShading()
  scene.toon.highlightColor = color(1.0, 0.99, 0.95, 1.0)
  scene.toon.shadowColor = color(0.62, 0.69, 0.80, 1.0)
  defer:
    scene.context.destroy()

  var unitCube = makeUnitCube()
  defer:
    unitCube.clearModelGpu()

  var gpuAssets = loadGpuAssets(vm)
  defer:
    releaseGpuAssets(gpuAssets)

  var captureTarget: ScreenshotTarget
  defer:
    captureTarget.releaseScreenshotTarget()

  var
    frameIndex: int64 = 0
    elapsedMilli: int64 = 0
    lastTime = getMonoTime()
    renderedFrames = 0
    lastTitleUpdate = getMonoTime()
    smoothMicros = 0.0

  while not window.closeRequested:
    pollEvents()
    if window.buttonPressed[KeyEscape]:
      window.closeRequested = true
      break

    let now = getMonoTime()
    let rawDtMilli = int64(inNanoseconds(now - lastTime) div 1_000_000)
    lastTime = now
    let dtMilli =
      if wantScreenshot: 16'i64
      else: max(1'i64, min(rawDtMilli, 100'i64))
    elapsedMilli += dtMilli

    let mouseDelta = window.mouseDelta.vec2
    let scrollDelta = window.scrollDelta.vec2

    let input = FrameInput(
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
      window.title = &"{vm.bundle.manifest.title} | Nifty {backendLabel(vm.mainBackend)} | script {smoothMicros:.1f} us | coins {vm.scene.hudNumbers[0]}"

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

    scene.beginCharacters(window, view, projection, eye)
    discard captureTarget.beginScreenshotFrame(window)
    clearFrame(color(
      vm.scene.skyR.float32 / 255.0'f32,
      vm.scene.skyG.float32 / 255.0'f32,
      vm.scene.skyB.float32 / 255.0'f32,
      1.0'f32
    ))

    # Draw ground, boxes, static models, and animated characters from the script.
    for cmd in vm.scene.commands:
      case cmd.kind
      of DrawGroundCmd:
        let tilesPerSide = max(1, min(32, int(round((cmd.halfSize * 2.0'f32) / cmd.tileSize))))
        let step = (cmd.halfSize * 2.0'f32) / tilesPerSide.float32
        let start = -cmd.halfSize + step * 0.5'f32
        for ix in 0 ..< tilesPerSide:
          for iz in 0 ..< tilesPerSide:
            let even = ((ix + iz) and 1) == 0
            scene.toon.tint =
              if even:
                color(cmd.r1.float32 / 255.0'f32, cmd.g1.float32 / 255.0'f32, cmd.b1.float32 / 255.0'f32, 1.0'f32)
              else:
                color(cmd.r2.float32 / 255.0'f32, cmd.g2.float32 / 255.0'f32, cmd.b2.float32 / 255.0'f32, 1.0'f32)
            scene.toon.transform =
              translate(vec3(start + ix.float32 * step, -0.1'f32, start + iz.float32 * step)) *
              scale(vec3(step, 0.2'f32, step))
            scene.toon.draw(unitCube)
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
    inc renderedFrames
    if wantScreenshot and captureFrame(window, renderedFrames):
      break
    window.presentFrame()
    waitForDisplay()
