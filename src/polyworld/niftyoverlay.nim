## Retain Pixie surfaces on the GPU across frames of a Nifty game.
import chroma, silky, vmath
import nifty2d, renderer

type ImageOverlay* = object
  textures: seq[uint32]

proc release*(overlay: var ImageOverlay, sk: Silky) =
  for texture in overlay.textures:
    if texture != 0: sk.deleteUiTexture(texture)
  overlay.textures.setLen(0)

proc draw*(overlay: var ImageOverlay, sk: Silky, graphics: Graphics2D) =
  overlay.textures.setLen(graphics.surfaces.len)
  proc surface(textures: var seq[uint32], i, x, y, w, h: int, a: uint8, nearest: bool) =
    let img = graphics.surfaces[i].image
    if textures[i] == 0:
      textures[i] = sk.allocateUiTexture(img.width, img.height, nearest)
      graphics.surfaces[i].dirty = true
    if graphics.surfaces[i].dirty:
      sk.uploadUiTextureRows(textures[i], img, 0, img.height)
      graphics.surfaces[i].dirty = false
    # Silky multiplies premultiplied RGBA, including the tint.
    sk.drawTexture(textures[i], vec2(x.float32, y.float32),
      vec2(w.float32, h.float32), vec2(img.width.float32, img.height.float32),
      rgbx(a, a, a, a))

  let (token, zoom) = graphics.pixelFrame
  if token != 0:
    let img = graphics.surfaceImage(token)
    let (w, h) = (img.width * zoom, img.height * zoom)
    surface(overlay.textures, token - 1, (graphics.viewport.x - w) div 2, (graphics.viewport.y - h) div 2,
      w, h, 255, true)
  for p in graphics.placements:
    let img = graphics.surfaces[p.index].image
    surface(overlay.textures, p.index, p.x, p.y, p.w, p.h, p.opacity,
      p.w == img.width and p.h == img.height)
