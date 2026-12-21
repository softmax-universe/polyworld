## Per-game Pixie surfaces and the scalar native Nifty bindings for 2D work.
import std/math
import nifty/scripting, pixie, pixie/blends, pixie/fileformats/png

const
  VmathModule = staticRead("nifty_vmath.nifty")
  BumpyModule = staticRead("nifty_bumpy.nifty")
  PixieModule = staticRead("nifty_pixie.nifty")
  MaxImages = 64
  MaxImageSide = 1024
  MaxPixels = 4 * 1024 * 1024
  MaxPlacements = 256

type
  ScriptSurface* = object
    image*: Image
    dirty*: bool

  Graphics2D* = ref object
    surfaces*: seq[ScriptSurface]
    placements*: seq[tuple[index, x, y, w, h: int, opacity: uint8]]
    pixelFrame*: tuple[token, zoom: int]
    viewport*: IVec2
    pixels: int

proc index(g: Graphics2D, token: int64): int =
  if token <= 0 or token > g.surfaces.len:
    raise newException(ValueError, "Unknown Pixie image")
  token.int - 1

proc surfaceImage*(g: Graphics2D, token: int64): Image =
  g.surfaces[g.index(token)].image

proc point(a: openArray[int64], i: int): Vec2 =
  vec2(a[i].float32, a[i + 1].float32)

proc rectangle(a: openArray[int64], i: int): Rect =
  rect(a[i].float32, a[i + 1].float32, a[i + 2].float32, a[i + 3].float32)

proc disk(a: openArray[int64], i: int): Circle =
  circle(point(a, i), a[i + 2].float32)

proc color(n: int64): ColorRGBA =
  rgba(uint8((n shr 24) and 255), uint8((n shr 16) and 255),
    uint8((n shr 8) and 255), uint8(n and 255))

proc checkPath(a: openArray[int64], lastCoord: int) =
  for i in 1 .. lastCoord:
    if a[i] < -16384 or a[i] > 16384:
      raise newException(ValueError, "Pixie path coordinate outside +/-16384")

proc install2d*(g: Graphics2D, host: var Host, charge: proc(work: int64),
    readPng: proc(path: int64): string) =
  host.addModule("vmath", VmathModule)
  host.addModule("bumpy", BumpyModule)
  host.addModule("pixie", PixieModule)

  host.addQuery("vectorLength", 2, proc(a: openArray[int64]): int64 =
    const limit = 4294967294'i64
    round(dvec2(clamp(a[0], -limit, limit).float64,
                clamp(a[1], -limit, limit).float64).length).int64)
  host.addQuery("rectContains", 6, proc(a: openArray[int64]): int64 =
    overlaps(rectangle(a, 0), point(a, 4)).int64)
  host.addQuery("circleContains", 5, proc(a: openArray[int64]): int64 =
    overlaps(disk(a, 0), point(a, 3)).int64)
  host.addQuery("rectsOverlap", 8, proc(a: openArray[int64]): int64 =
    overlaps(rectangle(a, 0), rectangle(a, 4)).int64)
  host.addQuery("circlesOverlap", 6, proc(a: openArray[int64]): int64 =
    overlaps(disk(a, 0), disk(a, 3)).int64)
  host.addQuery("circleOverlapsRect", 7, proc(a: openArray[int64]): int64 =
    overlaps(disk(a, 0), rectangle(a, 3)).int64)

  proc reserve(w, h: int64) =
    if w < 1 or h < 1 or w > MaxImageSide or h > MaxImageSide:
      raise newException(ValueError, "Pixie image sides must be 1..1024")
    let pixels = int(w * h)
    if g.surfaces.len >= MaxImages or pixels > MaxPixels - g.pixels:
      raise newException(ValueError, "Pixie image storage limit reached")
    charge(pixels.int64)
    g.pixels += pixels

  host.addFunction("pixieNew", 2, proc(a: openArray[int64]): int64 =
    reserve(a[0], a[1])
    g.surfaces.add ScriptSurface(image: newImage(a[0].int, a[1].int), dirty: true)
    g.surfaces.len.int64)

  host.addFunction("pixieLoad", 1, proc(a: openArray[int64]): int64 =
    let bytes = readPng(a[0])
    let info = decodePngDimensions(bytes)
    reserve(info.width, info.height)
    g.surfaces.add ScriptSurface(image: decodePng(bytes).convertToImage(), dirty: true)
    g.surfaces.len.int64, workUnits = 1000)

  proc writable(token: int64): Image =
    let i = g.index(token)
    result = g.surfaces[i].image
    charge(int64(result.width * result.height))
    g.surfaces[i].dirty = true

  host.addFunction("pixieFill", 2, proc(a: openArray[int64]): int64 =
    writable(a[0]).fill(color(a[1]))
    0)
  host.addFunction("pixieRect", 6, proc(a: openArray[int64]): int64 =
    checkPath(a, 4)
    let path = newPath()
    path.rect(rectangle(a, 1))
    writable(a[0]).fillPath(path, color(a[5]))
    0)
  host.addFunction("pixieCircle", 5, proc(a: openArray[int64]): int64 =
    checkPath(a, 3)
    if a[3] < 0: raise newException(ValueError, "Negative Pixie circle radius")
    let path = newPath()
    path.circle(disk(a, 1))
    writable(a[0]).fillPath(path, color(a[4]))
    0)
  host.addFunction("pixieLine", 7, proc(a: openArray[int64]): int64 =
    checkPath(a, 5)
    if a[5] <= 0 or a[5] > MaxImageSide:
      raise newException(ValueError, "Pixie stroke width must be 1..1024")
    let path = newPath()
    path.moveTo(point(a, 1))
    path.lineTo(point(a, 3))
    writable(a[0]).strokePath(path, color(a[6]), strokeWidth = a[5].float32)
    0)
  host.addFunction("pixieBlit", 4, proc(a: openArray[int64]): int64 =
    let src = g.surfaces[g.index(a[1])].image
    let dst = writable(a[0])
    if a[2] > -src.width and a[2] < dst.width and
        a[3] > -src.height and a[3] < dst.height:
      dst.draw(if src == dst: src.copy() else: src, translate(point(a, 2)))
    0)
  host.addFunction("pixieBlitRegion", 8, proc(a: openArray[int64]): int64 =
    let
      dst = g.index(a[0])
      target = g.surfaces[dst].image
      src = g.surfaceImage(a[1])
      (x, y, w, h) = (a[2], a[3], a[4], a[5])
    if w < 1 or h < 1 or x < 0 or y < 0 or
        x > src.width - w or y > src.height - h:
      raise newException(ValueError, "Pixie source rectangle outside image")
    if a[6] > -w and a[6] < target.width and a[7] > -h and a[7] < target.height:
      # Sprite sheets and pixel fonts can issue many small draws. Only an
      # overlapping self-blit needs a temporary image.
      charge(w * h)
      if target == src:
        target.draw(src.subImage(x.int, y.int, w.int, h.int), translate(point(a, 6)))
      else:
        let (dx, dy) = (a[6].int, a[7].int)
        for row in max(0, -dy) ..< min(h.int, target.height - dy):
          for col in max(0, -dx) ..< min(w.int, target.width - dx):
            target[dx + col, dy + row] = blendNormal(target[dx + col, dy + row],
              src[x.int + col, y.int + row])
      g.surfaces[dst].dirty = true
    0)
  host.addQuery("pixiePixel", 3, proc(a: openArray[int64]): int64 =
    let img = g.surfaces[g.index(a[0])].image
    if a[1] < 0 or a[1] >= img.width or a[2] < 0 or a[2] >= img.height:
      raise newException(ValueError, "Pixie pixel outside image")
    let c = img[a[1].int, a[2].int].rgba
    (c.r.int64 shl 24) or (c.g.int64 shl 16) or (c.b.int64 shl 8) or c.a.int64)
  proc present(i: int, x, y, w, h, opacity: int64) =
    if w <= 0 or h <= 0 or opacity <= 0: return
    if w > 32768 or h > 32768:
      raise newException(ValueError, "Pixie placement exceeds 32768")
    if g.viewport.x > 0 and g.viewport.y > 0 and
        x > -w and x < g.viewport.x and y > -h and y < g.viewport.y:
      if g.placements.len >= MaxPlacements:
        raise newException(ValueError, "Pixie overlay limit reached")
      g.placements.add((i, x.int, y.int, w.int, h.int, min(255, opacity).uint8))

  host.addFunction("pixiePresent", 3, proc(a: openArray[int64]): int64 =
    let i = g.index(a[0])
    let img = g.surfaces[i].image
    present(i, a[1], a[2], img.width, img.height, 255)
    0)
  host.addFunction("pixiePresentScaled", 6, proc(a: openArray[int64]): int64 =
    present(g.index(a[0]), a[1], a[2], a[3], a[4], a[5])
    0)
  host.addQuery("overlayWidth", 0, proc(a: openArray[int64]): int64 = g.viewport.x)
  host.addQuery("overlayHeight", 0, proc(a: openArray[int64]): int64 = g.viewport.y)
  host.addFunction("pixieFrame", 2, proc(a: openArray[int64]): int64 =
    discard g.index(a[0])
    if a[1] notin 1'i64 .. 32:
      raise newException(ValueError, "Pixel zoom must be 1..32")
    g.pixelFrame = (a[0].int, a[1].int)
    0)
