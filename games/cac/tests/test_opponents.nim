## Bot roster limits, class/profile independence and responsive layout.
import bumpy, vmath
import polyworld/chrome
import ../core/core
import ../ui/[opponents, singleplayer, uiscale]

proc inside(area: Rect, view: Vec2): bool =
  area.w > 0 and area.h > 0 and area.x >= 0 and area.y >= 0 and
    area.x + area.w <= view.x + 0.01 and area.y + area.h <= view.y + 0.01

const Profiles = ["Archer bot", "Warrior bot", "Mage bot", "Mixed bot"]
var state = initOpponents(Profiles)
doAssert not state.canStart
for index in 0 ..< MaxOpponents:
  doAssert state.addOpponent(HeroClass(index mod 3))
  doAssert state.lineup[index].profile == index mod 3
  doAssert state.lineup[index].heroClass == HeroClass(index mod 3)
doAssert not state.addOpponent(Mage), "The seventh opponent must not be added"
doAssert state.canStart and state.lineup.len == 6
state.lineup[1].profile = 3
doAssert state.lineup[1].heroClass == Warrior,
  "Changing AI profile must not silently replace the chosen class"
doAssert state.removeOpponent(0)
doAssert state.lineup[0].heroClass == Warrior and state.lineup[0].profile == 3
while state.lineup.len > 0: doAssert state.removeOpponent(0)
doAssert not state.canStart
doAssert not state.removeOpponent(0)
var unavailable = initOpponents([])
doAssert not unavailable.addOpponent(Archer)
doAssert not unavailable.canStart
# Custom profiles are retained when loading an existing lineup.
var custom = initOpponents(["Custom policy"])
doAssert custom.addOpponent(Mage) and custom.lineup[0].profile == 0

for zoom in [0, 100, 200, 400]:
  uiScaleMode = if zoom == 0: AutoUiScale else: CustomUiScale
  uiScalePercent = max(25, zoom)
  for density in [1'f32, 2]:
    for points in [vec2(800, 600), vec2(600, 1000), vec2(1280, 720),
        vec2(1920, 1080), vec2(2560, 1440)]:
      let
        pixels = points * density
        canvas = if pixels.x < pixels.y * 1.1'f32: vec2(1200, 1500)
          else: vec2(2400, 1500)
        minimum = singlePlayerCanvas(pixels)
        scale = min(cacUiScale(pixels, canvas, density),
          min(pixels.x / minimum.x, pixels.y / minimum.y))
        view = pixels / scale
        layout = opponentsLayout(view)
      for area in [layout.summary, layout.catalogHeading, layout.carousel,
          layout.previous, layout.next, layout.add, layout.lineupHeading,
          layout.lineup, layout.back, layout.start]:
        doAssert area.inside(view), $area & " outside " & $view
      if view.x >= 1800:
        doAssert layout.carousel.x + layout.carousel.w < layout.lineup.x
      else:
        doAssert layout.add.y + layout.add.h < layout.lineupHeading.y

echo "Opponent capacity, launch guards, class/profile choices and responsive layouts passed"
