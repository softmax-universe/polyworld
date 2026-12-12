## Exercise the actual layouts without requiring a graphics context.
import std/tables
import bumpy, silky, vmath
import polyworld/chrome
import ../homes, ../ui/[deckbuilder, deckpanel, decksscreen, navigation, uiscale]

proc inside(area: Rect, view: Vec2): bool =
  area.w > 0 and area.h > 0 and area.x >= 0 and area.y >= 0 and
    area.x + area.w <= view.x + 0.001 and area.y + area.h <= view.y + 0.001

let
  previousMode = uiScaleMode
  previousPercent = uiScalePercent
  previousReference = uiScaleReference
  atlas = SilkyAtlas()
  sk = Silky(atlas: atlas)
atlas.entries["home-wordmark"] = Entry(width: 1000, height: 630)
for percent in [0, 100, 200, 300, 400]:
  uiScaleMode = if percent == 0: AutoUiScale else: CustomUiScale
  uiScalePercent = max(25, percent)
  for density in [1'f32, 2'f32]:
    for points in [vec2(800, 600), vec2(600, 1000), vec2(1280, 900),
        vec2(1920, 1080), vec2(2560, 1440)]:
      let
        pixels = points * density
        canvas = if pixels.x < pixels.y * 1.1'f32: vec2(1200, 1500)
          else: vec2(2400, 1500)
        homeScale = min(cacUiScale(pixels, canvas, density),
          min(pixels.x / 800, pixels.y / 760))
        homeView = pixels / homeScale
        layout = sk.homeLayout(homeView, notice = true, retry = true)
        deckView = pixels / cacUiScale(pixels, canvas, density)
        actions = actionRects(deckView)
        deckBack = deckSelectionBackRect(deckView)
      for tile in layout.tiles:
        doAssert tile.inside(homeView)
        doAssert not tile.overlaps(layout.chip)
        for corner in layout.corner:
          doAssert not tile.overlaps(corner)
      for corner in layout.corner:
        doAssert corner.inside(homeView)
      doAssert layout.chip.inside(homeView)
      doAssert layout.retry.inside(homeView)
      # The old 200-unit plaque reservation includes empty layout space;
      # check the actual title bounds painted by the new header.
      doAssert plaqueTitleRect(deckView).inside(deckView)
      doAssert actions.back.inside(deckView)
      doAssert actions.save.inside(deckView)
      doAssert not actions.back.overlaps(actions.save)
      doAssert deckBack.inside(deckView)
      doAssert abs(deckBack.x - 60 * navigationLayout(deckView).unit) < 0.001
      # The combo popup must fit even when opened close to a window edge.
      for origin in [vec2(8), vec2(deckView.x - 350, deckView.y - 90)]:
        doAssert classComboMenuRect(rect(origin, vec2(330, 72)),
          deckView).inside(deckView)
uiScaleMode = previousMode
uiScalePercent = previousPercent
uiScaleReference = previousReference
echo "Home, deck header and action layouts fit small/portrait windows, 1x/2x density and UI zoom through 400%."
