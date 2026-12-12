## Shared Shady programs for world cards and cached HUD faces.

import shady, vmath

var
  cardViewProjection*: Uniform[Mat4]
  cardAtlasSize: Uniform[Vec2]
  cardAtlasSampler: Uniform[Sampler2D]
  cardMaterialHsv: Uniform[Vec4]
  hudViewportSize: Uniform[Vec2]
  hudTint: Uniform[Vec4]
  hudSampler: Uniform[Sampler2D]
  hudTextureSize: Uniform[Vec2]
  hudFadeBounds: Uniform[Vec4]
  hudFadeWidth: Uniform[float32]
  hudClipBounds: Uniform[Vec4]

template sharpTexel(source: Sampler2d, uv, size: Vec2, output: var Vec4) =
  ## The texture of `size` texels at `uv`, averaged over the pixel's
  ## footprint from four taps a mipmap level finer than trilinear filtering
  ## would pick: as sharp as that finer level, without its shimmer. Shown at
  ## or above its size, it is a plain sample. Expanding at each entry point
  ## keeps texture and sampler bindings together on Metal and Direct3D.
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
  output = (textureGrad(source, uv - sideways - down, gradientX, gradientY) +
    textureGrad(source, uv + sideways - down, gradientX, gradientY) +
    textureGrad(source, uv - sideways + down, gradientX, gradientY) +
    textureGrad(source, uv + sideways + down, gradientX, gradientY)) *
    0.25'f32

proc cardVertex*(position: Vec3, uv: Vec2, tint: Vec4,
    gl_Position: var Vec4, fragmentUv: var Vec2, fragmentTint: var Vec4) =
  gl_Position = cardViewProjection * vec4(position, 1)
  fragmentUv = uv / cardAtlasSize
  fragmentTint = tint

proc cardFragment*(fragmentUv: Vec2, fragmentTint: Vec4,
    outputColor: var Vec4) =
  var surface: Vec4
  sharpTexel(cardAtlasSampler, fragmentUv, cardAtlasSize, surface)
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

proc hudVertex*(position: Vec2, uv: Vec2, gl_Position: var Vec4,
    fragmentUv: var Vec2, fragmentPosition: var Vec2) =
  ## A HUD face's corner, in framebuffer pixels from the top left.
  gl_Position = vec4(position.x / hudViewportSize.x * 2 - 1,
    1 - position.y / hudViewportSize.y * 2, 0, 1)
  fragmentUv = uv
  fragmentPosition = position

proc hudFragment*(fragmentUv, fragmentPosition: Vec2, outputColor: var Vec4) =
  var surface: Vec4
  sharpTexel(hudSampler, fragmentUv, hudTextureSize, surface)
  if fragmentPosition.x < hudClipBounds.x or
      fragmentPosition.y < hudClipBounds.y or
      fragmentPosition.x >= hudClipBounds.z or
      fragmentPosition.y >= hudClipBounds.w:
    discardFragment()
  var coverage = 1'f32
  if hudFadeWidth > 0:
    let edge = min(min(fragmentPosition.x - hudFadeBounds.x,
      hudFadeBounds.z - fragmentPosition.x),
      min(fragmentPosition.y - hudFadeBounds.y,
        hudFadeBounds.w - fragmentPosition.y))
    coverage = smoothstep(0'f32, hudFadeWidth, edge)
  outputColor = surface * hudTint * coverage
