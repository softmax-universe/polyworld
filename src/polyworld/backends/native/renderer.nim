## Adapts shared game frames and Silky UI to the native renderer.

import std/tables
import chroma, pixie, silky, vmath, windy, shady
import silky/drawers/shader as uiShaders
when defined(useDirectX): import silky/drawers/dx12 as uiDrawer
else: import silky/drawers/vk14 as uiDrawer
import common, meshes, ../../screenshots

const RendererBackend* = when defined(useDirectX): "directx" else: "vulkan"

type
  TextureHandle* = GpuImage
  FramebufferHandle* = RenderTarget
  FrameTarget* = RenderTarget
  UiImage = object
    pixels: Image
    texture: GpuImage
  UiImageKey = tuple[ui: pointer, texture: uint32]
  ScreenshotTarget* = object
    framebuffer*: FramebufferHandle
    size*: IVec2

var
  atlasViews: Table[pointer, tuple[image: Image, entries: int, texture: GpuImage]]
  uiProgram: ShaderProgram
  uiImages: Table[UiImageKey, UiImage]
  uiAtlasNearest: Table[pointer, bool]
  nextUiTexture: uint32

proc initRenderer*(window: Window, samples = 1) =
  initNative(window)
  setFrameSamples(samples)

proc shutdownRenderer*() =
  clearModelResources()
  shutdownNative()
  atlasViews.clear()
  uiImages.clear()
  uiAtlasNearest.clear()
  nextUiTexture = 0
  uiProgram = nil

proc newGameUi*(window: Window, builder: AtlasBuilder): Silky =
  ## Collects Silky geometry while the game owns the device and atlas.
  newSilky(window, builder, uiDrawer.Drawer(), externalAtlas = true)

proc newGameUi*(window: Window, image: Image, atlas: SilkyAtlas): Silky =
  ## Accepts a game-built atlas without writing a temporary file.
  result = newGameUi(window, newAtlasBuilderFromAtlas(atlas, image))
  result.uiScale = 1

proc newGameUi*(window: Window, atlasPath: string): Silky =
  ## Keeps prebuilt atlas pixels available for explicit magnification.
  let data = readAtlas(atlasPath)
  result = newGameUi(window, data.image, data.atlas)
  result.autoScaleAtlas = false

proc allocateUiTexture*(sk: Silky, width, height: int,
    nearest = false): uint32 =
  ## Allocates independent image storage on the application's device.
  if width <= 0 or height <= 0:
    raise newException(SilkyError, "Image texture dimensions must be positive.")
  if nextUiTexture == high(uint32):
    raise newException(SilkyError, "Image texture handles are exhausted.")
  let pixels = newImage(width, height)
  let texture = newTexture(pixels, linear = not nearest)
  inc nextUiTexture
  result = nextUiTexture
  uiImages[(cast[pointer](sk), result)] = UiImage(pixels: pixels, texture: texture)

proc uploadUiTextureRows*(sk: Silky, texture: uint32, image: Image,
    firstRow, rowCount: int) =
  ## Retains untouched rows while uploading through the active device.
  let key = (cast[pointer](sk), texture)
  if key notin uiImages or image == nil:
    raise newException(SilkyError, "Cannot upload an unknown image texture.")
  let target = uiImages[key]
  if target.pixels.width != image.width or target.pixels.height != image.height or
      firstRow < 0 or rowCount < 0 or firstRow > image.height or
      rowCount > image.height - firstRow:
    raise newException(SilkyError, "Image texture upload bounds are invalid.")
  if rowCount > 0:
    let first = firstRow * image.width
    copyMem(target.pixels.data[first].addr, image.data[first].unsafeAddr,
      rowCount * image.width * sizeof(ColorRGBX))
    target.texture.updateTexture(target.pixels)

proc deleteUiTexture*(sk: Silky, texture: uint32) =
  ## Defers native resource retirement until pending draws have finished.
  let key = (cast[pointer](sk), texture)
  if key in uiImages:
    uiImages[key].texture.destroy()
    uiImages.del(key)

proc beginGameUi*(sk: Silky, window: Window, size: IVec2) =
  ## Updates CPU pixels before the renderer resolves the current atlas view.
  sk.refreshAtlas()
  sk.beginUiShared(window, size)

proc presentRenderer*(window: Window) =
  endFrame(not captureActive() and not NativeBenchmarkBuild)

proc atlasTexture*(sk: Silky): TextureHandle =
  ## Refreshes the host texture when this frame introduces new glyphs.
  let changed = sk.builder.takeGlyphUpdate().success
  if changed:
    sk.image = sk.builder.atlasImage
  let view = atlasViews.getOrDefault(cast[pointer](sk))
  if view.image != sk.image or view.entries != sk.atlas.entries.len or view.texture == nil:
    view.texture.destroy()
    let texture = newTexture(sk.image)
    texture.setTextureSampling(SamplerState(minLinear: true,
      magLinear: not uiAtlasNearest.getOrDefault(cast[pointer](sk)),
      maxAnisotropy: 1))
    atlasViews[cast[pointer](sk)] = (sk.image, sk.atlas.entries.len, texture)
  elif changed:
    view.texture.updateTexture(sk.image)
  atlasViews[cast[pointer](sk)].texture

proc setUiAtlasMagnification*(sk: Silky, nearest: bool) =
  ## Keeps integer UI zoom crisp while preserving linear minification.
  uiAtlasNearest[cast[pointer](sk)] = nearest
  sk.atlasTexture().setTextureSampling(SamplerState(
    minLinear: true, magLinear: not nearest, maxAnisotropy: 1))

proc drawUiLayer*(sk: Silky, vertices: openArray[DrawerVertex], size: Vec2, scale: float32) =
  if vertices.len == 0: return
  if uiProgram == nil:
    uiProgram = newProgram(nativeStage(uiShaders.silkyVert, shaderVertex), nativeStage(uiShaders.silkyFrag, shaderFragment),
      VertexLayout(stride: sizeof(DrawerVertex), attributes: @[
        VertexAttribute(name: "pos", format: Float2, offset: offsetOf(DrawerVertex, pos)),
        VertexAttribute(name: "uv", format: Float2, offset: offsetOf(DrawerVertex, uv)),
        VertexAttribute(name: "color", format: Unorm8x4, offset: offsetOf(DrawerVertex, color)),
        VertexAttribute(name: "clipPos", format: Float2, offset: offsetOf(DrawerVertex, clipPos)),
        VertexAttribute(name: "clipSize", format: Float2, offset: offsetOf(DrawerVertex, clipSize)),
        VertexAttribute(name: "maskUv", format: Float2, offset: offsetOf(DrawerVertex, maskUv))]))
  uiProgram.setUniform("viewportSize", size / scale)
  var first = 0
  while first < vertices.len:
    let imageId = vertices[first].texture
    var last = first + 1
    while last < vertices.len and vertices[last].texture == imageId:
      inc last
    var texture: GpuImage
    if imageId == 0:
      texture = sk.atlasTexture()
    else:
      let key = (cast[pointer](sk), imageId)
      if key notin uiImages:
        first = last
        continue
      texture = uiImages[key].texture
    uiProgram.setUniform("atlasSize", vec2(texture.width.float32,
      texture.height.float32))
    uiProgram.bindTexture("atlasSampler", texture)
    drawStream(uiProgram, vertices.toOpenArray(first, last - 1), last - first,
      DrawState(blend: PremultipliedAlpha))
    first = last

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
  for layer in sk.drawer.layers:
    sk.drawUiLayer(layer, sk.framebufferSize.vec2, sk.uiScale)
  sk.endUiShared()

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
  ## Uses the same offscreen frame for visible and hidden windows.
  ensureFrame()
  target.framebuffer = gpuRenderer.frameTarget
  target.size = window.size
  setTarget(target.framebuffer)
  target.framebuffer

proc readFrameImage*(width, height: int): Image =
  ## Completes pending rendering and reads the current target's pixels.
  ensureFrame()
  result = captureTargetImage()
  if result.width != width or result.height != height:
    raise newException(ScreenshotError,
      "Capture dimensions do not match the active rendering target")

proc finishGpu*() =
  ## Completes submitted rendering while preserving the active target.
  waitForGpu()
