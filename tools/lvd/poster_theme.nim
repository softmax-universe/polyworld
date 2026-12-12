import std/[math, os]
import chroma, pixie, vmath

const Art = "../polyworld_art"

let
  posterBackground* = parseHtmlColor("#101011")
  posterText* = parseHtmlColor("#f1ece1")
  posterMuted* = parseHtmlColor("#bfbac0")
  posterGold* = parseHtmlColor("#e8c17c")
  posterGreen* = parseHtmlColor("#90dbab")
  posterRed* = parseHtmlColor("#ff8e98")
  winFill* = parseHtmlColor("#193d31")
  lossFill* = parseHtmlColor("#532831")
  partialFill* = parseHtmlColor("#493a25")

var frame, window, header, win, loss, partial, logo: Image

proc tintHeader(source: Image, tint: Color): Image =
  ## Keeps the Silky header's shading and transparency in result colors.
  result = newImage(source.width, source.height)
  let fill = tint.rgba
  let middle = source.data[source.height div 2 * source.width + source.width div 2].r.float
  for i, pixel in source.data:
    let shade = pixel.r.float / middle
    result.data[i] = rgbx(
      uint8(min(pixel.a.float, round(fill.r.float * shade))),
      uint8(min(pixel.a.float, round(fill.g.float * shade))),
      uint8(min(pixel.a.float, round(fill.b.float * shade))), pixel.a)

proc loadPosterTheme*() =
  ## Loads the same panels and logo used by the game UI.
  let theme = Art / "themes" / "main"
  frame = readImage(theme / "frame.9patch.png")
  window = readImage(theme / "window.9patch.png")
  header = readImage(theme / "header.9patch.png")
  win = header.tintHeader(winFill)
  loss = header.tintHeader(lossFill)
  partial = header.tintHeader(partialFill)
  logo = readImage(Art / "themes" / "lvd" / "lvd_logo.png")

proc drawPatch(image, patch: Image, x, y, width, height, slice: int) =
  ## Stretches the Silky panel while preserving its corner slices.
  let
    edge = slice * 2
    xs = [0, slice, patch.width - slice, patch.width]
    ys = [0, slice, patch.height - slice, patch.height]
    dx = [x, x + edge, x + width - edge, x + width]
    dy = [y, y + edge, y + height - edge, y + height]
  for row in 0 .. 2:
    for col in 0 .. 2:
      let piece = patch.subImage(xs[col], ys[row], xs[col + 1] - xs[col], ys[row + 1] - ys[row])
      let scaled = piece.resize(dx[col + 1] - dx[col], dy[row + 1] - dy[row])
      image.draw(scaled, translate(vec2(dx[col].float32, dy[row].float32)))

proc posterFrame*(image: Image, x, y, width, height: int) =
  ## Draws the inset frame used for game cards.
  image.drawPatch(frame, x, y, width, height, 5)

proc posterWindow*(image: Image, x, y, width, height: int) =
  ## Draws a main Silky panel.
  image.drawPatch(window, x, y, width, height, 7)

proc posterHeader*(image: Image, x, y, width, height: int) =
  ## Draws a Silky header with no separate rule.
  image.drawPatch(header, x, y, width, height, 4)

proc posterResult*(image: Image, x, y, width, height: int, passed: bool,
    isPartial = false) =
  ## Draws an outcome using the Silky header shape.
  let patch = if passed: win elif isPartial: partial else: loss
  image.drawPatch(patch, x, y, width, height, 4)

proc posterLogo*(image: Image, x, y, height: int) =
  ## Draws the game's logo at its original aspect ratio.
  let width = int(round(height.float * logo.width.float / logo.height.float))
  image.draw(logo.resize(width, height), translate(vec2(x.float32, y.float32)))

proc matchPosterMatte*(art: Image, target: ColorRGBX) =
  ## Matches the known flat backdrop on the saved army render to its card.
  let matte = art.data[0]
  if matte.a != 255: return
  for pixel in art.data.mitems:
    if pixel == matte: pixel = target
