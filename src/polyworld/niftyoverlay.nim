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
  for p in graphics.placements:
    let img = graphics.surfaces[p.index].image
    if overlay.textures[p.index] == 0:
      overlay.textures[p.index] = sk.allocateUiTexture(img.width, img.height)
      graphics.surfaces[p.index].dirty = true
    if graphics.surfaces[p.index].dirty:
      sk.uploadUiTextureRows(overlay.textures[p.index], img, 0, img.height)
      graphics.surfaces[p.index].dirty = false
    # Silky multiplies premultiplied RGBA, including the tint.
    let a = p.opacity
    sk.drawTexture(overlay.textures[p.index], vec2(p.x.float32, p.y.float32),
      vec2(p.w.float32, p.h.float32), vec2(img.width.float32, img.height.float32),
      rgbx(a, a, a, a))
