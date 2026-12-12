## Adapts shared game frames and Silky UI to the Metal renderer.

import
  std/tables,
  chroma, pixie, silky, vmath, windy, pkg/metal4,
  silky/drawers/metal4 as silkyMetal,
  common, meshes, ../../screenshots

when defined(metalProfile):
  export MetalFrameProfile, resetMetalProfile, readMetalProfile

const
  RendererBackend* = "metal"
  BackendBenchSamples* {.intdefine.} = 1

static:
  doAssert BackendBenchSamples in [1, 2, 4, 8],
    "backendBenchSamples must be 1, 2, 4, or 8"

when defined(backendThroughput) and not defined(backendBench):
  {.error: "backendThroughput requires a backendBench build".}

type
  TextureHandle* = MetalTexture
  FramebufferHandle* = RenderTarget
  FrameTarget* = RenderTarget
  ScreenshotTarget* = object
    framebuffer*: FramebufferHandle
    size*: IVec2

var
  renderWindow: Window
  atlasViews: Table[pointer, MetalTexture]

proc ensureFrame() =
  ## Starts one shared command buffer before the first rendering operation.
  if not metalRenderer.frameActive:
    beginFrame(renderWindow.size.x, renderWindow.size.y, color(0, 0, 0, 1))

proc initRenderer*(window: Window, samples = 1) =
  ## Creates the device, presentation surface, and shared frame owner.
  renderWindow = window
  initMetal(window)
  setFrameSamples(samples)

proc shutdownRenderer*() =
  ## Releases cached model and atlas views before destroying the device.
  clearModelResources()
  shutdownMetal()
  atlasViews.clear()
  renderWindow = nil

proc newGameUi*(window: Window, builder: AtlasBuilder): Silky =
  ## Shares the renderer's device with an externally submitted UI drawer.
  if builder == nil:
    raise newException(SilkyError, "Expected a UI atlas builder.")
  let drawer = silkyMetal.newDrawer(
    metalRenderer.ctx.device,
    builder.atlasImage,
    window.size,
    MTLPixelFormatRGBA8Unorm
  )
  newSilky(window, builder, drawer)

proc newGameUi*(window: Window, image: Image, atlas: SilkyAtlas): Silky =
  ## Accepts a game-built atlas without writing a temporary file.
  result = newGameUi(window, newAtlasBuilderFromAtlas(atlas, image))
  result.uiScale = 1

proc newGameUi*(window: Window, atlasPath: string): Silky =
  ## Keeps prebuilt atlas pixels available for explicit magnification.
  let data = readAtlas(atlasPath)
  result = newGameUi(window, data.image, data.atlas)
  result.autoScaleAtlas = false

proc presentRenderer*(window: Window) =
  ## Submits the shared scene and UI command buffer for presentation.
  if not metalRenderer.commandBuffer.isNil:
    endFrame(not captureActive() and not NativeBenchmarkBuild)

proc atlasTexture*(sk: Silky): TextureHandle =
  ## Borrows the current UI atlas for world-space text and labels.
  ensureFrame()
  if sk.drawer.needsAtlasPreparation():
    flushEncoder()
    sk.drawer.prepareAtlas(metalRenderer.commandBuffer)
  let
    key = cast[pointer](sk)
    handle = sk.drawer.atlasTexture()
  checkNil(handle, "Cannot borrow a closed Metal UI atlas")
  result = atlasViews.getOrDefault(key)
  if result != nil and uint(result.handle) == uint(handle):
    return
  let size = sk.atlasImageSize()
  if result == nil or result.handle.isNil:
    result = textureFromNative(
      handle,
      size.x,
      size.y,
      MTLPixelFormatRGBA8Unorm,
      ownsHandle = true,
      anisotropy = 1
    )
    handle.retain()
    atlasViews[key] = result
  else:
    # Keep one view per UI. Encoded commands retain the previous texture.
    handle.retain()
    result.handle.release()
    result.handle = handle
    result.width = size.x
    result.height = size.y

proc setUiAtlasMagnification*(sk: Silky, nearest: bool) =
  ## Keeps integer UI zoom crisp while preserving linear minification.
  sk.drawer.setAtlasMagnification(nearest)

proc drawUiLayer*(sk: Silky, vertices: openArray[DrawerVertex],
    size: Vec2, scale: float32) =
  ## Encodes a supplied UI layer into the active target without submitting it.
  if vertices.len == 0:
    return
  if size.x <= 0 or size.y <= 0 or scale <= 0:
    raise newException(PolyworldMetalError, "Invalid UI layer dimensions")
  # Partial UI submissions bypass Silky's normal end-of-frame upload.
  let update = sk.builder.takeGlyphUpdate()
  if update.success:
    sk.image = sk.builder.atlasImage
    sk.uploadAtlasRegion(update.x, update.y, update.width, update.height)
  ensureFrame()
  let
    target = metalRenderer.target.color
    factor = vec2(target.width.float32, target.height.float32) / size * scale
  var scaled: seq[DrawerVertex]
  var data = vertices[0].unsafeAddr
  if factor != vec2(1):
    scaled = @vertices
    for vertex in scaled.mitems:
      vertex.pos *= factor
      vertex.clipPos *= factor
      vertex.clipSize *= factor
    data = scaled[0].addr
  flushEncoder()
  sk.drawer.setExternalFrame(metalRenderer.commandBuffer, target.handle)
  sk.drawer.endFrame(sk.image, size, data, vertices.len)

proc setRenderViewport*(size: IVec2) =
  ## Sets the viewport for the current and subsequent render encoders.
  ensureFrame()
  common.setRenderViewport(size)

proc setMultisampling*(enabled: bool) =
  ## Ends multisampling before UI and subsequent composition passes.
  if not enabled:
    ensureFrame()
    discard resolveForUi()

proc bindFrameTarget*(target: FramebufferHandle = nil) =
  ## Selects an existing target, or the shared presentation surface.
  ensureFrame()
  setTarget(target)

proc clearFrame*(value: Color, depth = true, stencil = false) =
  ## Clears selected attachments in the shared command buffer.
  ensureFrame()
  common.clear(value, depth, stencil)

proc prepareUi*(sk: Silky) =
  ## Ends character stencil marking before the UI pass.
  ensureFrame()
  clearStencilState()
  discard resolveForUi()

proc finishUi*(sk: Silky) =
  ## Encodes UI over the resolved scene without presenting a separate frame.
  ensureFrame()
  discard resolveForUi()
  sk.drawer.setExternalFrame(metalRenderer.commandBuffer,
    metalRenderer.target.color.handle)
  sk.endUi()

proc beginStencil*(reference: int) =
  ## Marks fragments from the following character draws.
  ensureFrame()
  setStencil(true, reference)

proc endStencil*() =
  ## Ends character stencil marking.
  clearStencilState()

proc newFrameTarget*(width, height: int): FrameTarget =
  ## Allocates color and depth-stencil storage for an offscreen pass.
  newRenderTarget(width, height, stencil = true)

proc destroyFrameTarget*(target: var FrameTarget) =
  ## Releases one offscreen rendering surface.
  destroy(target)
  target = nil

proc pushFrameTarget*(target: FrameTarget) =
  ## Saves the current target and begins an offscreen pass.
  ensureFrame()
  pushTarget(target)

proc popFrameTarget*() =
  ## Returns to the previous rendering target.
  popTarget()

proc releaseScreenshotTarget*(target: var ScreenshotTarget) =
  ## Forgets the borrowed frame target owned by the renderer.
  target = ScreenshotTarget()

proc beginScreenshotFrame*(target: var ScreenshotTarget, window: Window,
    enabled = captureActive()): FramebufferHandle =
  ## Uses the same offscreen frame for visible and hidden Metal windows.
  ensureFrame()
  target.framebuffer = metalRenderer.frameTarget
  target.size = window.size
  setTarget(target.framebuffer)
  target.framebuffer

proc readFrameImage*(width, height: int): Image =
  ## Completes pending rendering and reads the current target's pixels.
  ensureFrame()
  result = captureImage()
  if result.width != width or result.height != height:
    raise newException(ScreenshotError,
      "Capture dimensions do not match the active rendering target")

proc finishGpu*() =
  ## Completes submitted rendering while preserving the active target.
  waitForGpu()

proc readFramePixel*(): array[4, uint8] =
  ## Completes rendering and reads one pixel from the active RGBA8 target.
  ensureFrame()
  let target = metalRenderer.target
  if target.color.pixelFormat != MTLPixelFormatRGBA8Unorm:
    raise newException(PolyworldMetalError, "Pixel readback requires RGBA8")
  waitForGpu()
  target.color.handle.getBytes(
    result[0].addr,
    4,
    MTLRegion(origin: MTLOrigin(), size: MTLSize(width: 1, height: 1, depth: 1)),
    0
  )

when defined(backendThroughput):
  from ../../measurements import BenchmarkGpuStats
  export BenchmarkGpuStats

  var
    benchmarkFrames: seq[MTLCommandBuffer]
    benchmarkStats: BenchmarkGpuStats

  proc retireBenchmarkFrames() =
    ## Counts completion of logical frame markers rather than upload commands.
    while benchmarkFrames.len > 0:
      let commands = benchmarkFrames[0]
      case commands.status()
      of MTLCommandBufferStatusCompleted:
        commands.release()
        benchmarkFrames.delete(0)
        inc benchmarkStats.completedFrames
      of MTLCommandBufferStatusError:
        raise newException(PolyworldMetalError,
          "Throughput benchmark frame failed on the GPU")
      else:
        break

  proc readBenchmarkGpuStats*(): BenchmarkGpuStats =
    ## Reports logical frame retirement without waiting for unfinished work.
    pollGpu()
    retireBenchmarkFrames()
    result = benchmarkStats
    result.capacity = MaxFramesInFlight

  proc resetBenchmarkGpuStats*() =
    ## Starts a measured window after the previous frame markers are drained.
    retireBenchmarkFrames()
    if benchmarkFrames.len != 0:
      raise newException(PolyworldMetalError,
        "Drain warmup frames before resetting throughput statistics")
    benchmarkStats = BenchmarkGpuStats()

  proc beginBenchmarkGpuFrame*() =
    ## Bounds unfinished logical frames before the next CPU simulation update.
    pollGpu()
    retireBenchmarkFrames()
    if benchmarkFrames.len >= MaxFramesInFlight:
      when defined(metalProfile):
        profileBackpressureWait()
      benchmarkFrames[0].waitUntilCompleted()
      pollGpu()
      retireBenchmarkFrames()
    if benchmarkFrames.len >= MaxFramesInFlight:
      raise newException(PolyworldMetalError,
        "Throughput frame queue did not retire completed work")

  proc submitBenchmarkGpuFrame*() =
    ## Submits one completed offscreen frame without a synchronous readback.
    if not metalRenderer.frameActive or metalRenderer.commandBuffer.isNil:
      raise newException(PolyworldMetalError,
        "Throughput benchmark did not render an active frame")
    if metalRenderer.frameTarget.samples != BackendBenchSamples:
      raise newException(PolyworldMetalError,
        "Metal benchmark target sample count differs from the request")
    let commands = metalRenderer.commandBuffer
    commands.retain()
    try:
      endFrame(false)
    except:
      commands.release()
      raise
    retireBenchmarkFrames()
    benchmarkFrames.add(commands)
    inc benchmarkStats.submittedFrames
    benchmarkStats.maxOutstanding = max(benchmarkStats.maxOutstanding,
      benchmarkFrames.len)
    retireBenchmarkFrames()

  proc drainBenchmarkGpuFrames*(): BenchmarkGpuStats =
    ## Completes every submitted frame marker without opening another frame.
    drainGpu()
    retireBenchmarkFrames()
    if benchmarkFrames.len != 0:
      raise newException(PolyworldMetalError,
        "Throughput drain left unfinished logical frames")
    result = benchmarkStats
    result.capacity = MaxFramesInFlight
