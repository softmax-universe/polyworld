## How big CaC's own screens draw: the match HUD, hero selection, Decks and
## the deck builder, and Home. Each is laid out on a fixed canvas of UI
## units; this turns the shared UI size setting into framebuffer pixels per
## unit, the same on a standard display, a Retina one and a browser.
import vmath, windy
import polyworld/chrome

proc cacUiScale*(size, canvas: Vec2, density = 1.0'f32): float32 =
  ## Framebuffer pixels per UI unit for a window `size` pixels big on a
  ## display with `density` pixels per point. Auto fits `canvas` into the
  ## window's points, never bigger than the canvas's height in 1080 points
  ## (100%), so windows as many points big show as many units whatever
  ## their density; a custom size is a percentage of that 100%.
  let
    points = size / max(density, 0.01'f32)
    fit = min(points.x / canvas.x, points.y / canvas.y)
  selectedUiScale(max(0.01'f32, fit), 1080'f32 / canvas.y, density)

proc cacUiScale*(window: Window, canvas: Vec2): float32 =
  ## The scale for `canvas` in `window`, at its display's density.
  cacUiScale(window.size.vec2, canvas, window.uiDensity)
