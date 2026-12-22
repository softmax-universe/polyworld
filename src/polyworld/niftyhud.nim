## Silky overlays use the drawable's pixel size. Keep the original sources
## so beginGameUi can replace the raster when a window moves or resizes.
import std/math, chroma, silky, vmath, niftygraph, niftyhudmaps, viewers

proc hudSources*(design: HudDesign): AtlasSources =
  result = newHudSources(newHudArt())
  result.addDefaultFonts()
  for image in design.vectors:
    result.addSvg(image.name, image.svg, image.size)

proc bindHud*(sk: Silky, graph: SceneGraph) =
  graph.overlayImage = proc(name: string, x, y: int) =
    sk.drawImage(name, vec2(x.float32, y.float32))
  graph.overlayLabel = proc(font, label: string, x, y: int, r, g, b: uint8) =
    discard sk.drawText(font, label, vec2(x.float32, y.float32), rgbx(r, g, b, 255))
  graph.overlayText = proc(font, label: string, x, y: int) =
    discard sk.drawText(font, label, vec2(x.float32, y.float32), rgbx(247, 247, 247, 255))
  graph.overlayRect = proc(x, y, w, h, shade: int) =
    sk.drawRect(vec2(x.float32, y.float32), vec2(w.float32, h.float32),
      rgbx(shade.uint8, shade.uint8, shade.uint8, 255))

proc updateHudZoom*(zoom: var float32, window: Window) =
  ## Relative to the largest layout which fits, so controls stay reachable.
  if window.buttonDown[KeyLeftControl] or window.buttonDown[KeyRightControl] or
      window.buttonDown[KeyLeftSuper] or window.buttonDown[KeyRightSuper]:
    if window.buttonPressed[KeyMinus] or window.buttonPressed[NumpadSubtract]:
      zoom = max(0.5'f, zoom - 0.125'f)
    elif window.buttonPressed[KeyEqual] or window.buttonPressed[NumpadAdd]:
      zoom = min(1'f, zoom + 0.125'f)
    elif window.buttonPressed[Key0]:
      zoom = 1

proc beginHud*(sk: Silky, window: Window, size: IVec2, graph: SceneGraph, zoom: float32,
               map: HudMap = nil) =
  if graph != nil:
    sk.uiScale = graph.hud.fitScale(size, zoom)
  sk.beginGameUi(window, size)
  if map != nil:
    # Nothing is under a pointer that has left a curved or partial screen.
    let mapped = map.toHud(sk.mousePos, sk.size)
    sk.mousePos = if mapped.hit: mapped.position else: vec2(-1)
  if graph != nil:
    graph.pointerX = floor(sk.mousePos.x).int
    graph.pointerY = floor(sk.mousePos.y).int
