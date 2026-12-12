## Shared card caching, batching, and drawing over the active scene target.

import std/[math, tables]
import bumpy, chroma, pixie, shady, silky, vmath
import polyworld/backends/passes/common
from polyworld/renderer import atlasTexture, drawUiLayer, finishUi
import ../../../core/core, ../../../ui/[cardfaces, silkyfaces]
import ../shaders/cards
from post import drawingScene
export silkyfaces.FaceState, silkyfaces.addFaceAssets

type
  CardTexture* = GpuImage

  CardRenderer* = object
    program: ShaderProgram
    vertexBuffer: VertexBuffer
    vertices: seq[float32]
    batches: seq[Batch]

  Batch = object
    texture: CardTexture
    size: Vec2
    first, count: int
    materialHsv: Vec4

  FaceTexture = object
    texture: CardTexture
    lastFrame: int

  HudFace = object
    texture: CardTexture
    origin, size, textureSize: Vec2
    tint: ColorRGBX
    clip: Rect
    fadeWidth: float32

  UiFadeLayer* = object
    target: RenderTarget
    size: IVec2
    marks: array[2, int]
    faceMark: int

const
  CardBackKey* = "card/back"
  FloatsPerVertex = 9
  FaceTextureBudget = 64
  FaceTextureTop =
    when PassTopLeftOrigin: 0.5'f
    else: CardFaceHeight.float32 - 0.5'f
  FaceTextureBottom =
    when PassTopLeftOrigin: CardFaceHeight.float32 - 0.5'f
    else: 0.5'f

var
  faceTextures: Table[FaceState, FaceTexture]
  faceTargets: seq[RenderTarget]
  frame = 0
  hudFaces: seq[HudFace]
  hudProgram: ShaderProgram
  hudVertexBuffer: VertexBuffer

proc initCardRenderer*(): CardRenderer =
  ## Creates the shared card-surface pipeline.
  result.program = newProgram(
    nativeStage(cardVertex, shaderVertex),
    nativeStage(cardFragment, shaderFragment),
    VertexLayout(stride: FloatsPerVertex * sizeof(float32), attributes: @[
      VertexAttribute(name: "position", format: Float3, offset: 0),
      VertexAttribute(name: "uv", format: Float2, offset: 3 * sizeof(float32)),
      VertexAttribute(name: "tint", format: Float4, offset: 5 * sizeof(float32))
    ])
  )

proc newFaceTexture(): CardTexture =
  ## Allocates a reusable offscreen face target matching the UI drawer format.
  let target = newRenderTarget(CardFaceWidth, CardFaceHeight, depth = false,
    mipmapped = true)
  target.color.setTextureSampling(linearSampler(maxAnisotropy = 16))
  faceTargets.add target
  target.color

proc renderFace(sk: Silky, state: FaceState, texture: CardTexture) =
  ## Renders one face while preserving the HUD geometry queued by the caller.
  var target: RenderTarget
  for candidate in faceTargets:
    if candidate.color == texture:
      target = candidate
      break
  doAssert not target.isNil
  let uiScale = sk.uiScale
  sk.uiScale = 1
  defer: sk.uiScale = uiScale
  sk.isolatedDrawing(rect(0, 0, CardFaceWidth.float32,
      CardFaceHeight.float32)):
    sk.paintFace(state, vec2(0, 0))
    pushTarget(target)
    defer:
      popTarget()
    clear(color(0, 0, 0, 0), depth = false)
    let vertices = sk.drawer.layers[0]
    if vertices.len > 0:
      drawUiLayer(sk, vertices, vec2(CardFaceWidth.float32, CardFaceHeight.float32), 1)
    generateMipmaps(texture)

proc imageTexture*(image: Image): CardTexture =
  ## Uploads artwork too large for the UI atlas with a complete mip chain.
  newTexture(image, mipmaps = true)

include ../../cardgeometry

proc draw*(renderer: var CardRenderer, sk: Silky, viewProjection: Mat4,
    depthTest = true) =
  ## Draws premultiplied card faces and atlas sprites against scene depth.
  if renderer.vertices.len == 0:
    return
  preserveDrawState:
    if renderer.vertexBuffer.isNil:
      renderer.vertexBuffer = newBuffer(renderer.vertices)
    else:
      updateBuffer(renderer.vertexBuffer, renderer.vertices)
    renderer.program.setUniform("cardViewProjection", viewProjection)
    for batch in renderer.batches:
      renderer.program.setUniform("cardAtlasSize", batch.size)
      renderer.program.setUniform("cardMaterialHsv", batch.materialHsv)
      renderer.program.bindTexture("cardAtlasSampler", batch.texture)
      draw(renderer.program, renderer.vertexBuffer, batch.count,
        DrawState(depthTest: depthTest, depthWrite: depthTest, depthCompare: Less,
          blend: (if drawingScene(): PremultipliedAlphaEraseAlpha
            else: PremultipliedAlpha)),
        first = batch.first)

proc drawHudFaces*(sk: Silky) =
  ## Composites queued cached faces over the UI in framebuffer pixel space.
  if hudFaces.len == 0:
    return
  preserveDrawState:
    if hudProgram.isNil:
      hudProgram = newProgram(
        nativeStage(hudVertex, shaderVertex),
        nativeStage(hudFragment, shaderFragment),
        VertexLayout(stride: 4 * sizeof(float32), attributes: @[
          VertexAttribute(name: "position", format: Float2, offset: 0),
          VertexAttribute(name: "uv", format: Float2,
            offset: 2 * sizeof(float32))
        ])
      )
    hudProgram.setUniform("hudViewportSize",
      vec2(sk.framebufferSize.x.float32, sk.framebufferSize.y.float32))
    for face in hudFaces:
      let
        corner = face.origin * sk.uiScale
        extent = face.size * sk.uiScale
        a = vec2(round(corner.x), round(corner.y))
        b = a + vec2(round(extent.x), round(extent.y))
        top = when PassTopLeftOrigin: 0.0'f else: 1.0'f
        bottom = 1.0'f - top
        vertices = [a.x, a.y, 0.0'f, top, a.x, b.y, 0, bottom,
          b.x, b.y, 1, bottom, a.x, a.y, 0, top, b.x, b.y, 1, bottom,
          b.x, a.y, 1, top]
      if hudVertexBuffer.isNil:
        hudVertexBuffer = newBuffer(vertices)
      else:
        updateBuffer(hudVertexBuffer, vertices)
      hudProgram.setUniform("hudTint", vec4(face.tint.r.float32 / 255,
        face.tint.g.float32 / 255, face.tint.b.float32 / 255,
        face.tint.a.float32 / 255))
      hudProgram.setUniform("hudTextureSize", face.textureSize)
      hudProgram.setUniform("hudFadeBounds", vec4(face.clip.x * sk.uiScale,
        face.clip.y * sk.uiScale, (face.clip.x + face.clip.w) * sk.uiScale,
        (face.clip.y + face.clip.h) * sk.uiScale))
      hudProgram.setUniform("hudClipBounds", vec4(floor(face.clip.x * sk.uiScale),
        floor(face.clip.y * sk.uiScale),
        ceil((face.clip.x + face.clip.w) * sk.uiScale),
        ceil((face.clip.y + face.clip.h) * sk.uiScale)))
      hudProgram.setUniform("hudFadeWidth", face.fadeWidth * sk.uiScale)
      hudProgram.bindTexture("hudSampler", face.texture)
      draw(hudProgram, hudVertexBuffer, 6, DrawState(blend: PremultipliedAlpha))
    hudFaces.setLen(0)

proc close*(layer: var UiFadeLayer) =
  if layer.target != nil:
    layer.target.destroy()
  layer = UiFadeLayer()

proc beginFadeLayer*(layer: var UiFadeLayer, sk: Silky) =
  for index in 0 ..< layer.marks.len:
    layer.marks[index] = sk.drawer.layers[index].len
  layer.faceMark = hudFaces.len

proc endFadeLayer*(layer: var UiFadeLayer, sk: Silky, bounds: Rect,
    fadeWidth: float32) =
  ## Composite the group's UI and cards first, then fade its single surface.
  let size = sk.framebufferSize
  if size.x <= 0 or size.y <= 0: return
  if layer.target == nil or layer.size != size:
    if layer.target != nil: layer.target.destroy()
    layer.target = newRenderTarget(size.x, size.y, depth = false)
    layer.size = size
  var vertices: typeof(sk.drawer.layers)
  for index in 0 ..< layer.marks.len:
    let first = layer.marks[index]
    vertices[index] = sk.drawer.layers[index][first ..< sk.drawer.layers[index].len]
    sk.drawer.layers[index].setLen(first)
  pushTarget(layer.target)
  defer: popTarget()
  clear(color(0, 0, 0, 0), depth = false)
  drawUiLayer(sk, vertices[NormalLayer], size.vec2, sk.uiScale)
  var outsideFaces: seq[HudFace]
  swap(outsideFaces, hudFaces)
  for i in layer.faceMark ..< outsideFaces.len:
    hudFaces.add outsideFaces[i]
  outsideFaces.setLen(layer.faceMark)
  sk.drawHudFaces()
  swap(outsideFaces, hudFaces)
  drawUiLayer(sk, vertices[PopupsLayer], size.vec2, sk.uiScale)
  hudFaces.add HudFace(texture: layer.target.color, origin: vec2(0),
    size: size.vec2 / sk.uiScale, textureSize: size.vec2,
    tint: rgbx(255, 255, 255, 255), clip: bounds,
    fadeWidth: min(fadeWidth, min(bounds.w, bounds.h) * 0.5'f32))

proc endUiWithFaces*(sk: Silky) =
  ## Keep cached card faces between normal UI and popup geometry.
  var popups: typeof(sk.drawer.layers[PopupsLayer])
  swap(popups, sk.drawer.layers[PopupsLayer])
  sk.finishUi()
  sk.drawHudFaces()
  drawUiLayer(sk, popups, sk.framebufferSize.vec2, sk.uiScale)
