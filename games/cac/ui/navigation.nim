## Screen navigation is measured once in framebuffer pixels, then converted
## to the current screen's units. Settings and replay screens use different
## canvases; they still put exactly the same controls at the same pixels.
import bumpy, pixie, silky, vmath, windy
import polyworld/[chrome, sounds]
import amethyst, uiscale

type NavigationLayout* = object
  back*, gear*: Rect
  unit*: float32
  right: float32

proc navigationLayout*(view: Vec2, unit = 1'f32): NavigationLayout =
  let unit = min(unit, min(view.x / 1000, view.y / 760))
  result.unit = unit
  result.back = rect(60 * unit, view.y - 118 * unit,
    240 * unit, 88 * unit)
  result.right = view.x - 60 * unit
  result.gear = rect(view.x - 106 * unit, 27 * unit, 72 * unit, 72 * unit)

proc snapped(point: Vec2): Vec2 =
  vec2(round(point.x), round(point.y))

proc navigationLayout*(pixels: Vec2, pageScale, density: float32): NavigationLayout =
  let
    canvas = if pixels.x < pixels.y * 1.1'f32: vec2(1200, 1500)
      else: vec2(2400, 1500)
    scale = min(cacUiScale(pixels, canvas, density),
      min(pixels.x / 1000, pixels.y / 760))
    physical = navigationLayout(pixels / scale)
  result.unit = scale / pageScale
  result.right = round(physical.right * scale) / pageScale
  result.back = rect(snapped(physical.back.xy * scale) / pageScale,
    snapped(physical.back.wh * scale) / pageScale)
  result.gear = rect(snapped(physical.gear.xy * scale) / pageScale,
    snapped(physical.gear.wh * scale) / pageScale)

proc navigationLayout*(sk: Silky, window: Window): NavigationLayout =
  let pixels = window.size.vec2
  if pixels.x <= 0 or pixels.y <= 0:
    return navigationLayout(sk.size)
  navigationLayout(pixels, sk.uiScale, window.uiDensity)

proc footerAction*(layout: NavigationLayout, width: float32): Rect =
  ## Forward actions stay on the right, opposite Back/Leave.
  rect(layout.right - width * layout.unit, layout.back.y,
    width * layout.unit, layout.back.h)

proc drawNavigationBack*(sk: Silky, window: Window, enabled = true,
    caption = "Back", focused = false, opacity = 1'f32): bool =
  let layout = sk.navigationLayout(window)
  sk.amethystButton(window, layout.back, caption, kind = AmethystSecondary,
    enabled = enabled, focused = focused, opacity = opacity,
    textScale = layout.unit, scale = AmethystArtScale * layout.unit)

proc drawSettingsGear*(sk: Silky, window: Window, enabled = true,
    focused = false): bool =
  let
    area = sk.navigationLayout(window).gear
    unit = area.w / 72
    hit = sk.interact(area, enabled)
    hot = hit in {Hovered, Released} or focused
    gold = rgbx(222, 190, 124, 255)
  if hot:
    for reach in 1 .. 5:
      let extra = reach.float32 * 2 * unit
      sk.drawSprite("deck-disc", area.xy - vec2(extra), area.wh + vec2(extra * 2),
        amethystTint(gold, (6 - reach).float32 * 0.018'f32))
  sk.drawSprite("deck-disc", area.xy, area.wh, amethystTint(gold, 0.6))
  sk.drawSprite("deck-disc", area.xy + vec2(2 * unit),
    area.wh - vec2(4 * unit), rgbx(10, 15, 22, 235))
  sk.drawSprite("home-settings", area.xy + area.wh * 0.24'f32,
    area.wh * 0.52'f32, rgbx(214, 205, 182, 255))
  result = enabled and (hit.isReleased(window) or (focused and
    (window.buttonReleased[KeyEnter] or window.buttonReleased[KeySpace])))
  if result: playSound(ClickSound)
