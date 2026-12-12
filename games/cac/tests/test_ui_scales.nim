import
  vmath,
  polyworld/chrome,
  ../ui/[heroselect, uiscale]

echo "Testing CaC screen and hero selection automatic and manual scales"
block:
  let
    savedMode = uiScaleMode
    savedPercent = uiScalePercent
    savedReference = uiScaleReference
  defer:
    uiScaleMode = savedMode
    uiScalePercent = savedPercent
    uiScaleReference = savedReference
  let canvas = vec2(2400, 1500)
  uiScaleMode = AutoUiScale
  # A window as many points big shows as many UI units at any density:
  # a Retina display draws them with twice the pixels.
  for density in [1.0'f, 2.0'f, 3.0'f]:
    for points in [vec2(1920, 1080), vec2(3840, 2160), vec2(1080, 1920)]:
      doAssert abs(heroSelectScale(points * density, density) / density -
        0.72'f) < 0.001
    for points in [vec2(960, 600), vec2(1600, 1000), vec2(2560, 1440)]:
      let
        standard = cacUiScale(points, canvas)
        dense = cacUiScale(points * density, canvas, density)
      doAssert abs(dense - standard * density) < 0.001
  doAssert heroSelectScale(vec2(960, 600)) < 0.72'f
  # A small window fits the canvas; a large one stops at 100%.
  doAssert abs(cacUiScale(vec2(3200, 2000), canvas, 2) - 4'f / 3) < 0.001
  doAssert abs(cacUiScale(vec2(5120, 2880), canvas, 2) - 1.44'f) < 0.001
  doAssert abs(cacUiScale(vec2(1920, 1080), canvas) - 0.72'f) < 0.001
  uiScaleMode = CustomUiScale
  uiScalePercent = 200
  for size in [vec2(960, 600), vec2(3840, 2160), vec2(2160, 3840)]:
    doAssert abs(heroSelectScale(size) - 1.44'f) < 0.001
    doAssert abs(heroSelectScale(size, 2) - 2.88'f) < 0.001
    doAssert abs(cacUiScale(size, canvas, 2) - 2.88'f) < 0.001

echo "CaC screen and hero selection scale tests passed"
