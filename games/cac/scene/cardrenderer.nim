## Card surfaces: silky draws each face, from source images and fonts in the
## UI atlas (silkyfaces.nim), into a texture of its own the first time that
## face is needed. The table draws a card as one quad on its face's texture;
## the HUD shows the same texture. Card backs and badges come from the atlas.
##
## Faces stay sharp at every size: silky draws them one face pixel per UI
## unit whatever the HUD's scale, the table samples them anisotropically and
## from a mipmap level finer than trilinear filtering picks (`sharpTexel`),
## the HUD places them on whole pixels, and they keep out of the screen
## effects' FXAA, which smears small text (post.nim).

import std/[math, tables]
import bumpy, chroma, opengl, pixie, shady, silky, silky/drawers/ogl, vmath
import ../core/core, ../ui/[cardfaces, silkyfaces], post
export silkyfaces.FaceState, silkyfaces.addFaceAssets

type
  CardRenderer* = object
    program, vertexArray, vertexBuffer: GLuint
    vertices: seq[float32]
    batches: seq[Batch]

  Batch = object
    ## Consecutive vertices drawn from one texture.
    texture: GLuint
    size: Vec2  ## The texture's size, in texels.
    first, count: int
    materialHsv: Vec4  ## Hue shift, saturation/value multipliers, enabled.

  FaceTexture = object
    texture: GLuint
    lastFrame: int

  HudFace = object
    texture: GLuint
    origin, size, textureSize: Vec2
    tint: ColorRGBX
    clip: Rect  ## Silky's clip rect when it was queued, in UI units.
    fadeWidth: float32

  UiFadeLayer* = object
    ## A UI group rendered together so overlapping cards fade as one surface.
    texture, framebuffer: GLuint
    size: IVec2
    marks: array[2, int]
    faceMark: int
    vertices: array[2, seq[DrawerVertex]]

const
  CardBackKey* = "card/back"
  FloatsPerVertex = 9
  FaceTextureBudget = 64
    ## Face textures kept between frames (about 2.7 MB each with mipmaps).
    ## A frame that shows more keeps them all.

var
  cardViewProjection: Uniform[Mat4]
  cardAtlasSize: Uniform[Vec2]
  cardAtlasSampler: Uniform[Sampler2D]
  cardMaterialHsv: Uniform[Vec4]
  hudViewportSize: Uniform[Vec2]
  hudTint: Uniform[Vec4]
  hudSampler: Uniform[Sampler2D]
  hudTextureSize: Uniform[Vec2]
  hudFadeBounds: Uniform[Vec4]
  hudFadeWidth: Uniform[float32]

proc sharpTexel(source: Sampler2d, uv, size: Vec2): Vec4 =
  ## The texture of `size` texels at `uv`, averaged over the pixel's
  ## footprint from four taps a mipmap level finer than trilinear filtering
  ## would pick: as sharp as that finer level, without its shimmer. Shown at
  ## or above its size, it is a plain sample. (Shady makes the last
  ## expression of a longer proc a statement: hence `result =`.)
  let
    dx = dFdx(uv)
    dy = dFdy(uv)
    # Texels per pixel, along the footprint's longer side.
    footprint = max(length(dx * size), length(dy * size))
    # The taps spread over the footprint as it shrinks below the texture's
    # size, to a quarter pixel each way from half size down.
    spread = clamp(footprint - 1, 0, 1) * 0.25'f32
    sideways = dx * spread
    down = dy * spread
    gradientX = dx * 0.5'f32
    gradientY = dy * 0.5'f32
  result = (textureGrad(source, uv - sideways - down, gradientX, gradientY) +
    textureGrad(source, uv + sideways - down, gradientX, gradientY) +
    textureGrad(source, uv - sideways + down, gradientX, gradientY) +
    textureGrad(source, uv + sideways + down, gradientX, gradientY)) *
    0.25'f32

proc cardVertex(position: Vec3, uv: Vec2, tint: Vec4,
    gl_Position: var Vec4, fragmentUv: var Vec2, fragmentTint: var Vec4) =
  gl_Position = cardViewProjection * vec4(position, 1)
  fragmentUv = uv / cardAtlasSize
  fragmentTint = tint

proc cardFragment(fragmentUv: Vec2, fragmentTint: Vec4,
    outputColor: var Vec4) =
  let surface = sharpTexel(cardAtlasSampler, fragmentUv, cardAtlasSize)
  if surface.a < 0.01'f32:
    discardFragment()
  var pigment = surface.rgb
  if cardMaterialHsv.w > 0.5'f32:
    let
      high = max(pigment.r, max(pigment.g, pigment.b))
      low = min(pigment.r, min(pigment.g, pigment.b))
      delta = high - low
    var hue = 0'f32
    if delta > 0.00001'f32:
      if high == pigment.r:
        hue = (pigment.g - pigment.b) / delta
      elif high == pigment.g:
        hue = 2 + (pigment.b - pigment.r) / delta
      else:
        hue = 4 + (pigment.r - pigment.g) / delta
    hue = fract(hue / 6 + cardMaterialHsv.x)
    let
      saturation = clamp(delta / max(high, 0.00001'f32) *
        cardMaterialHsv.y, 0, 1)
      value = high * cardMaterialHsv.z
      wheel = abs(fract(vec3(hue) + vec3(0, 2'f32 / 3, 1'f32 / 3)) *
        6 - vec3(3))
    pigment = value * mix(vec3(1), clamp(wheel - vec3(1), vec3(0),
      vec3(1)), saturation)
  outputColor = vec4(mix(pigment * fragmentTint.rgb,
    vec3(1.0, 0.025, 0.045) * surface.a, fragmentTint.w * 0.88'f32), surface.a)

proc hudVertex(position: Vec2, uv: Vec2, gl_Position: var Vec4,
    fragmentUv: var Vec2, fragmentPosition: var Vec2) =
  ## A HUD face's corner, in framebuffer pixels from the top left.
  gl_Position = vec4(position.x / hudViewportSize.x * 2 - 1,
    1 - position.y / hudViewportSize.y * 2, 0, 1)
  fragmentUv = uv
  fragmentPosition = position

proc hudFragment(fragmentUv, fragmentPosition: Vec2, outputColor: var Vec4) =
  var coverage = 1'f32
  if hudFadeWidth > 0:
    let edge = min(min(fragmentPosition.x - hudFadeBounds.x,
      hudFadeBounds.z - fragmentPosition.x),
      min(fragmentPosition.y - hudFadeBounds.y,
        hudFadeBounds.w - fragmentPosition.y))
    coverage = smoothstep(0'f32, hudFadeWidth, edge)
  outputColor = sharpTexel(hudSampler, fragmentUv, hudTextureSize) *
    hudTint * coverage

proc compileStage(kind: GLenum, source: string): GLuint =
  result = glCreateShader(kind)
  let sources = allocCStringArray([source])
  defer: deallocCStringArray(sources)
  glShaderSource(result, 1, sources, nil)
  glCompileShader(result)
  var status: GLint
  glGetShaderiv(result, GL_COMPILE_STATUS, status.addr)
  if status == 0:
    var length: GLint
    glGetShaderiv(result, GL_INFO_LOG_LENGTH, length.addr)
    var log = newString(length)
    glGetShaderInfoLog(result, length, nil, log.cstring)
    raise newException(CatchableError, "Card shader failed: " & log)

proc linkProgram(vertexSource, fragmentSource: string): GLuint =
  let
    vertex = compileStage(GL_VERTEX_SHADER, vertexSource)
    fragment = compileStage(GL_FRAGMENT_SHADER, fragmentSource)
  result = glCreateProgram()
  glAttachShader(result, vertex)
  glAttachShader(result, fragment)
  glLinkProgram(result)
  glDeleteShader(vertex)
  glDeleteShader(fragment)
  var status: GLint
  glGetProgramiv(result, GL_LINK_STATUS, status.addr)
  if status == 0:
    var length: GLint
    glGetProgramiv(result, GL_INFO_LOG_LENGTH, length.addr)
    var log = newString(length)
    glGetProgramInfoLog(result, length, nil, log.cstring)
    raise newException(CatchableError, "Card shader link failed: " & log)

proc bindAttributes(program: GLuint,
    attributes: openArray[(string, int)]) =
  ## Float attributes, packed one after another in each vertex.
  var stride = 0
  for (_, count) in attributes:
    stride += count
  var offset = 0
  for (name, count) in attributes:
    let location = glGetAttribLocation(program, name.cstring)
    doAssert location >= 0
    glEnableVertexAttribArray(location.GLuint)
    glVertexAttribPointer(location.GLuint, count.GLint, cGL_FLOAT, GL_FALSE,
      (stride * sizeof(float32)).GLsizei,
      cast[pointer](offset * sizeof(float32)))
    offset += count

const ShaderTarget = when defined(emscripten): glsl3WebGL else: glsl4Desktop

proc initCardRenderer*(): CardRenderer =
  result.program = linkProgram(
    toShader(cardVertex, ShaderTarget, shaderVertex),
    toShader(cardFragment, ShaderTarget, shaderFragment))
  glGenVertexArrays(1, result.vertexArray.addr)
  glBindVertexArray(result.vertexArray)
  glGenBuffers(1, result.vertexBuffer.addr)
  glBindBuffer(GL_ARRAY_BUFFER, result.vertexBuffer)
  result.program.bindAttributes([("position", 3), ("uv", 2), ("tint", 4)])
  glBindVertexArray(0)

var
  faceTextures: Table[FaceState, FaceTexture]
  faceFramebuffer: GLuint
  frame = 0
  hudFaces: seq[HudFace]
  hudProgram, hudVertexArray, hudVertexBuffer: GLuint
  maxAnisotropy = -1'f32  ## The GPU's, once asked; 0 without the extension.

proc anisotropy(): float32 =
  ## How anisotropically faces are filtered: up to 16 samples along a
  ## card seen edge-on, such as one lying on the table, where trilinear
  ## filtering alone blurs it to the detail its shortest side keeps.
  if maxAnisotropy < 0:
    maxAnisotropy = 0
    glGetFloatv(GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT, maxAnisotropy.addr)
    # Without the extension the query fails and leaves 0.
    discard glGetError()
  min(maxAnisotropy, 16)

proc newFaceTexture(): GLuint =
  glGenTextures(1, result.addr)
  glBindTexture(GL_TEXTURE_2D, result)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, CardFaceWidth.GLsizei,
    CardFaceHeight.GLsizei, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
  if anisotropy() > 1:
    glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAX_ANISOTROPY_EXT,
      anisotropy())
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER,
    GL_LINEAR_MIPMAP_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
  glGenerateMipmap(GL_TEXTURE_2D)

proc renderFace(sk: Silky, state: FaceState, texture: GLuint) =
  ## Silky draws the face into `texture`, between the quads it has queued
  ## for the HUD, which are set aside meanwhile. Needs silky's UI frame.
  var
    framebuffer: GLint
    viewport: array[4, GLint]
    clearColor: array[4, GLfloat]
  glGetIntegerv(GL_FRAMEBUFFER_BINDING, framebuffer.addr)
  glGetIntegerv(GL_VIEWPORT, viewport[0].addr)
  glGetFloatv(GL_COLOR_CLEAR_VALUE, clearColor[0].addr)
  let blend = glIsEnabled(GL_BLEND)
  var queued: typeof(sk.drawer.layers)
  swap(queued, sk.drawer.layers)
  let
    layer = sk.drawer.currentLayer
    uiScale = sk.uiScale
  sk.drawer.currentLayer = 0
  # A face is drawn one texel per UI unit. Silky snaps glyphs to whole
  # pixels at its UI scale: at the HUD's, say 0.85, they would land between
  # the face's texel rows and blur.
  sk.uiScale = 1
  sk.pushRawClipRect(rect(0, 0, CardFaceWidth.float32,
    CardFaceHeight.float32))
  sk.paintFace(state, vec2(0, 0))
  sk.popClipRect()
  sk.uiScale = uiScale
  if faceFramebuffer == 0:
    glGenFramebuffers(1, faceFramebuffer.addr)
  glBindFramebuffer(GL_FRAMEBUFFER, faceFramebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
    texture, 0)
  glViewport(0, 0, CardFaceWidth.GLsizei, CardFaceHeight.GLsizei)
  glClearColor(0, 0, 0, 0)
  glClear(GL_COLOR_BUFFER_BIT)
  let vertices = sk.drawer.layers[0]
  if vertices.len > 0:
    sk.drawer.endFrame(sk.image, vec2(CardFaceWidth.float32,
      CardFaceHeight.float32), vertices[0].unsafeAddr, vertices.len)
  glBindTexture(GL_TEXTURE_2D, texture)
  glGenerateMipmap(GL_TEXTURE_2D)
  swap(queued, sk.drawer.layers)
  sk.drawer.currentLayer = layer
  glBindFramebuffer(GL_FRAMEBUFFER, framebuffer.GLuint)
  glViewport(viewport[0], viewport[1], viewport[2], viewport[3])
  glClearColor(clearColor[0], clearColor[1], clearColor[2], clearColor[3])
  if blend: glEnable(GL_BLEND) else: glDisable(GL_BLEND)

proc faceTexture(sk: Silky, state: FaceState): GLuint =
  ## The face's texture, drawn the first time it is needed. Past the budget,
  ## the texture least recently shown is drawn over.
  if state in faceTextures:
    faceTextures[state].lastFrame = frame
    return faceTextures[state].texture
  var
    oldest = frame
    stale: FaceState
    found = false
  if faceTextures.len >= FaceTextureBudget:
    for key, face in faceTextures:
      if face.lastFrame < oldest:
        oldest = face.lastFrame
        stale = key
        found = true
  if found:
    result = faceTextures[stale].texture
    faceTextures.del stale
  else:
    result = newFaceTexture()
  sk.renderFace(state, result)
  faceTextures[state] = FaceTexture(texture: result, lastFrame: frame)

proc clear*(renderer: var CardRenderer) =
  ## Starts a frame's cards.
  renderer.vertices.setLen(0)
  renderer.batches.setLen(0)
  inc frame

proc quadCount*(renderer: CardRenderer): int =
  ## Quads queued this frame, for the benchmark.
  renderer.vertices.len div (6 * FloatsPerVertex)

proc addQuad(renderer: var CardRenderer, corners: array[4, Vec3],
    uvs: array[4, Vec2], brightness, damageFlash: float32, tint: Vec3,
    texture: GLuint, size: Vec2, materialHsv = vec4(0, 1, 1, 0)) =
  let first = renderer.vertices.len div FloatsPerVertex
  if renderer.batches.len > 0 and renderer.batches[^1].texture == texture and
      renderer.batches[^1].materialHsv == materialHsv:
    renderer.batches[^1].count += 6
  else:
    renderer.batches.add Batch(texture: texture, size: size, first: first,
      count: 6, materialHsv: materialHsv)
  for i in [0, 1, 2, 0, 2, 3]:
    let p = corners[i]
    renderer.vertices.add [p.x, p.y, p.z, uvs[i].x, uvs[i].y,
      brightness * tint.x, brightness * tint.y, brightness * tint.z,
      damageFlash]

proc addSurface*(renderer: var CardRenderer, sk: Silky,
    corners: array[4, Vec3], imageKey: string, brightness = 1.0'f32,
    damageFlash = 0.0'f32, tint = vec3(1, 1, 1)) =
  ## One atlas image over these corners: top-left, bottom-left,
  ## bottom-right, top-right in card space. `tint` colours the image, for
  ## sprites that aren't card faces.
  let
    entry = sk.atlas.entries[imageKey]
    left = entry.x.float32 + 0.5'f32
    top = entry.y.float32 + 0.5'f32
    right = (entry.x + entry.width).float32 - 0.5'f32
    bottom = (entry.y + entry.height).float32 - 0.5'f32
    atlasSize = sk.atlasImageSize()
  renderer.addQuad(corners, [vec2(left, top), vec2(left, bottom),
    vec2(right, bottom), vec2(right, top)], brightness, damageFlash, tint,
    sk.atlasTextureId(), vec2(atlasSize.x.float32, atlasSize.y.float32))

proc imageTexture*(image: Image): GLuint =
  ## `image` as a texture of its own, with mipmaps: for pictures too big to
  ## share the UI atlas.
  glGenTextures(1, result.addr)
  glBindTexture(GL_TEXTURE_2D, result)
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, image.width.GLsizei,
    image.height.GLsizei, 0, GL_RGBA, GL_UNSIGNED_BYTE, image.data[0].addr)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER,
    GL_LINEAR_MIPMAP_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE.GLint)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
  glGenerateMipmap(GL_TEXTURE_2D)

proc addTextured*(renderer: var CardRenderer, corners: array[4, Vec3],
    texture: GLuint, size: Vec2, brightness = 1.0'f32,
    tint = vec3(1, 1, 1), materialHsv = vec4(0, 1, 1, 0)) =
  ## A whole texture of `size` texels (from `imageTexture`) over these
  ## corners, as `addSurface` draws an atlas image.
  renderer.addQuad(corners, [vec2(0.5, 0.5), vec2(0.5, size.y - 0.5),
    size - vec2(0.5), vec2(size.x - 0.5, 0.5)], brightness, 0, tint, texture,
    size, materialHsv)

proc addFace*(renderer: var CardRenderer, sk: Silky,
    corners: array[4, Vec3], state: FaceState, brightness = 1.0'f32,
    damageFlash = 0.0'f32) =
  ## A card face over these corners (as addSurface), on its own texture,
  ## half a texel in at its edges. Silky drew the face's top at the
  ## texture's last row.
  const
    left = 0.5'f32
    right = CardFaceWidth.float32 - 0.5'f32
    top = CardFaceHeight.float32 - 0.5'f32
    bottom = 0.5'f32
  renderer.addQuad(corners, [vec2(left, top), vec2(left, bottom),
    vec2(right, bottom), vec2(right, top)], brightness, damageFlash,
    vec3(1, 1, 1), sk.faceTexture(state),
    vec2(CardFaceWidth.float32, CardFaceHeight.float32))

proc draw*(renderer: var CardRenderer, sk: Silky, viewProjection: Mat4,
    depthTest = true) =
  ## Draws the frame's quads in the order they were added. Without
  ## `depthTest` each quad covers those before it: a painter's order, for
  ## quads that lie on one another, as the binder's cards on its pages.
  if renderer.vertices.len == 0: return
  glBindBuffer(GL_ARRAY_BUFFER, renderer.vertexBuffer)
  glBufferData(GL_ARRAY_BUFFER, renderer.vertices.len * sizeof(float32),
    renderer.vertices[0].addr, GL_DYNAMIC_DRAW)
  if depthTest:
    glEnable(GL_DEPTH_TEST)
  else:
    glDisable(GL_DEPTH_TEST)
  glDepthMask(GL_TRUE)
  glDisable(GL_CULL_FACE)
  glEnable(GL_BLEND)
  if drawingScene():
    # Into the screen effects' scene, cards clear its alpha as they cover
    # it, and FXAA leaves what they cover alone (post.nim).
    glBlendFuncSeparate(GL_ONE, GL_ONE_MINUS_SRC_ALPHA, GL_ZERO,
      GL_ONE_MINUS_SRC_ALPHA)
  else:
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
  glUseProgram(renderer.program)
  glActiveTexture(GL_TEXTURE0)
  cardViewProjection = viewProjection
  glUniformMatrix4fv(glGetUniformLocation(renderer.program, "cardViewProjection"),
    1, GL_FALSE, cast[ptr float32](cardViewProjection.addr))
  glUniform1i(glGetUniformLocation(renderer.program, "cardAtlasSampler"), 0)
  let sizeLocation = glGetUniformLocation(renderer.program, "cardAtlasSize")
  let materialLocation = glGetUniformLocation(renderer.program, "cardMaterialHsv")
  glBindVertexArray(renderer.vertexArray)
  for batch in renderer.batches:
    glBindTexture(GL_TEXTURE_2D, batch.texture)
    glUniform2f(sizeLocation, batch.size.x, batch.size.y)
    let adjustment = batch.materialHsv
    glUniform4f(materialLocation, adjustment.x, adjustment.y,
      adjustment.z, adjustment.w)
    glDrawArrays(GL_TRIANGLES, batch.first.GLint, batch.count.GLsizei)
  glBindVertexArray(0)

proc drawFace*(sk: Silky, state: FaceState, origin, size: Vec2,
    tint = rgbx(255, 255, 255, 255)) =
  ## A card face in the HUD: the face's texture, drawn over the HUD once
  ## silky has drawn it (`drawHudFaces`), and clipped like silky's own
  ## drawing to the clip rect pushed now.
  let clip = sk.clipRect
  hudFaces.add HudFace(texture: sk.faceTexture(state), origin: origin,
    size: size, textureSize: vec2(CardFaceWidth.float32, CardFaceHeight.float32),
    tint: tint, clip: clip)

proc drawFlatFace*(sk: Silky, card: Card, origin, size: Vec2,
    tint = rgbx(255, 255, 255, 255)) =
  ## A printed face, for the choose screen.
  sk.drawFace(FaceState(card: card, power: -1, toughness: -1), origin, size,
    tint)

proc drawHudFaces*(sk: Silky) =
  ## Draws the faces the HUD asked for this frame, over what silky drew.
  ## Call after `endUi`.
  if hudFaces.len == 0:
    return
  if hudProgram == 0:
    hudProgram = linkProgram(
      toShader(hudVertex, ShaderTarget, shaderVertex),
      toShader(hudFragment, ShaderTarget, shaderFragment))
    glGenVertexArrays(1, hudVertexArray.addr)
    glBindVertexArray(hudVertexArray)
    glGenBuffers(1, hudVertexBuffer.addr)
    glBindBuffer(GL_ARRAY_BUFFER, hudVertexBuffer)
    hudProgram.bindAttributes([("position", 2), ("uv", 2)])
    glBindVertexArray(0)
  let scale = sk.uiScale
  glViewport(0, 0, sk.framebufferSize.x, sk.framebufferSize.y)
  glDisable(GL_DEPTH_TEST)
  glEnable(GL_BLEND)
  glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
  glUseProgram(hudProgram)
  glUniform2f(glGetUniformLocation(hudProgram, "hudViewportSize"),
    sk.framebufferSize.x.float32, sk.framebufferSize.y.float32)
  glUniform1i(glGetUniformLocation(hudProgram, "hudSampler"), 0)
  let tintLocation = glGetUniformLocation(hudProgram, "hudTint")
  let sizeLocation = glGetUniformLocation(hudProgram, "hudTextureSize")
  let boundsLocation = glGetUniformLocation(hudProgram, "hudFadeBounds")
  let widthLocation = glGetUniformLocation(hudProgram, "hudFadeWidth")
  glActiveTexture(GL_TEXTURE0)
  glBindVertexArray(hudVertexArray)
  glBindBuffer(GL_ARRAY_BUFFER, hudVertexBuffer)
  glEnable(GL_SCISSOR_TEST)
  for face in hudFaces:
    let
      # On whole pixels: a face shown at its own size then maps texel for
      # pixel, instead of every pixel blending two texels.
      corner = face.origin * scale
      extent = face.size * scale
      a = vec2(round(corner.x), round(corner.y))
      b = a + vec2(round(extent.x), round(extent.y))
      # Silky drew the face's top at the texture's last row.
      vertices = [a.x, a.y, 0'f32, 1, a.x, b.y, 0, 0, b.x, b.y, 1, 0,
        a.x, a.y, 0, 1, b.x, b.y, 1, 0, b.x, a.y, 1, 1]
      # The clip rect in framebuffer pixels, whose rows count up from the
      # bottom.
      clipLeft = floor(face.clip.x * scale).GLint
      clipRight = ceil((face.clip.x + face.clip.w) * scale).GLint
      clipBottom = sk.framebufferSize.y -
        ceil((face.clip.y + face.clip.h) * scale).GLint
      clipTop = sk.framebufferSize.y - floor(face.clip.y * scale).GLint
    glScissor(clipLeft, clipBottom, max(0, clipRight - clipLeft),
      max(0, clipTop - clipBottom))
    glBufferData(GL_ARRAY_BUFFER, vertices.len * sizeof(float32),
      vertices[0].unsafeAddr, GL_STREAM_DRAW)
    glUniform4f(tintLocation, face.tint.r.float32 / 255,
      face.tint.g.float32 / 255, face.tint.b.float32 / 255,
      face.tint.a.float32 / 255)
    glUniform2f(sizeLocation, face.textureSize.x, face.textureSize.y)
    glUniform4f(boundsLocation, face.clip.x * scale, face.clip.y * scale,
      (face.clip.x + face.clip.w) * scale, (face.clip.y + face.clip.h) * scale)
    glUniform1f(widthLocation, face.fadeWidth * scale)
    glBindTexture(GL_TEXTURE_2D, face.texture)
    glDrawArrays(GL_TRIANGLES, 0, 6)
  glDisable(GL_SCISSOR_TEST)
  glBindVertexArray(0)
  glUseProgram(0)
  glDisable(GL_BLEND)
  hudFaces.setLen(0)

proc close*(layer: var UiFadeLayer) =
  if layer.texture != 0:
    glDeleteTextures(1, layer.texture.addr)
    glDeleteFramebuffers(1, layer.framebuffer.addr)
  layer = UiFadeLayer()

proc beginFadeLayer*(layer: var UiFadeLayer, sk: Silky) =
  for index in 0 ..< layer.marks.len:
    layer.marks[index] = sk.drawer.layers[index].len
  layer.faceMark = hudFaces.len

proc endFadeLayer*(layer: var UiFadeLayer, sk: Silky, bounds: Rect,
    fadeWidth: float32) =
  ## Capture just this group's queued UI and faces. Other queued content,
  ## input, and the enclosing frame keep their normal lifetime and order.
  let size = sk.framebufferSize
  if size.x <= 0 or size.y <= 0: return
  var
    readFramebuffer, drawFramebuffer: GLint
    viewport: array[4, GLint]
    clearColor: array[4, GLfloat]
  glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, readFramebuffer.addr)
  glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, drawFramebuffer.addr)
  glGetIntegerv(GL_VIEWPORT, viewport[0].addr)
  glGetFloatv(GL_COLOR_CLEAR_VALUE, clearColor[0].addr)
  defer:
    glBindFramebuffer(GL_READ_FRAMEBUFFER, readFramebuffer.GLuint)
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, drawFramebuffer.GLuint)
    glViewport(viewport[0], viewport[1], viewport[2], viewport[3])
    glClearColor(clearColor[0], clearColor[1], clearColor[2], clearColor[3])
  if layer.texture == 0:
    glGenTextures(1, layer.texture.addr)
    glGenFramebuffers(1, layer.framebuffer.addr)
    glBindTexture(GL_TEXTURE_2D, layer.texture)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR.GLint)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR.GLint)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE.GLint)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE.GLint)
  if layer.size != size:
    glBindTexture(GL_TEXTURE_2D, layer.texture)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8.GLint, size.x.GLsizei,
      size.y.GLsizei, 0, GL_RGBA, GL_UNSIGNED_BYTE, nil)
    layer.size = size
  glBindFramebuffer(GL_FRAMEBUFFER, layer.framebuffer)
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
    GL_TEXTURE_2D, layer.texture, 0)
  if glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE:
    raise newException(CatchableError, "Cannot create the UI fade layer")
  glDisable(GL_DEPTH_TEST)
  glDisable(GL_STENCIL_TEST)
  glDisable(GL_SCISSOR_TEST)
  glDisable(GL_CULL_FACE)
  glClearColor(0, 0, 0, 0)
  glClear(GL_COLOR_BUFFER_BIT)
  for index in 0 ..< layer.marks.len:
    let first = layer.marks[index]
    layer.vertices[index].setLen(sk.drawer.layers[index].len - first)
    for i in 0 ..< layer.vertices[index].len:
      var vertex = sk.drawer.layers[index][first + i]
      vertex.pos *= sk.uiScale
      vertex.clipPos *= sk.uiScale
      vertex.clipSize *= sk.uiScale
      layer.vertices[index][i] = vertex
    sk.drawer.layers[index].setLen(first)
  template drawLayer(index: int) =
    if layer.vertices[index].len > 0:
      sk.drawer.endFrame(sk.image, size.vec2,
        layer.vertices[index][0].addr, layer.vertices[index].len)
  drawLayer(NormalLayer)
  var outsideFaces: seq[HudFace]
  swap(outsideFaces, hudFaces)
  for i in layer.faceMark ..< outsideFaces.len:
    hudFaces.add outsideFaces[i]
  outsideFaces.setLen(layer.faceMark)
  sk.drawHudFaces()
  swap(outsideFaces, hudFaces)
  drawLayer(PopupsLayer)
  hudFaces.add HudFace(texture: layer.texture, origin: vec2(0),
    size: size.vec2 / sk.uiScale, textureSize: size.vec2,
    tint: rgbx(255, 255, 255, 255), clip: bounds,
    fadeWidth: min(fadeWidth, min(bounds.w, bounds.h) * 0.5'f32))

proc endUiWithFaces*(sk: Silky) =
  ## Ends silky's frame with the HUD faces between its layers: what was
  ## drawn on the normal layer goes under the faces, and what was drawn on
  ## the popups layer (`sk.pushLayer(PopupsLayer)`) over them, as a dialog
  ## or a button on a card must. Use in place of `endUi` and
  ## `drawHudFaces`.
  var popups: seq[DrawerVertex]
  swap(popups, sk.drawer.layers[PopupsLayer])
  sk.endUi()
  sk.drawHudFaces()
  if popups.len > 0:
    # As endUi does: quads are queued in UI units and drawn in pixels.
    let scale = sk.uiScale
    for vertex in popups.mitems:
      vertex.pos *= scale
      vertex.clipPos *= scale
      vertex.clipSize *= scale
    sk.drawer.endFrame(sk.image, sk.framebufferSize.vec2, popups[0].addr,
      popups.len)
