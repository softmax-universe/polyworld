## Crop the text-free generated control atlas into production textures.
## The review sheets are never loaded or packaged by the game.
import std/os
import pixie

let
  source = readImage(paramStr(1))
  # The production art lives in the polyworld_art checkout beside this repo.
  repo = currentSourcePath().parentDir.parentDir.parentDir.parentDir
  destination = getEnv("POLYWORLD_ART", repo.parentDir / "polyworld_art") /
    "cac/ui/amethyst-v2/settings"
createDir(destination)
for (name, x, y, w, h, width, height) in [
    ("tab-selected", 44, 120, 688, 144, 344, 72),
    ("tab-normal", 812, 120, 688, 144, 344, 72),
    ("slider-track", 48, 488, 680, 48, 340, 24),
    ("slider-fill", 812, 488, 680, 48, 340, 24),
    ("slider-thumb", 292, 748, 184, 184, 64, 64),
    ("radio-ring", 1054, 744, 196, 196, 64, 64)]:
  let image = source.subImage(x, y, w, h).resize(width, height)
  if name == "radio-ring":
    # The ring is independent of the selected dot, like the approved mockup.
    for iy in 0 ..< height:
      for ix in 0 ..< width:
        let dx = ix.float32 - 31.5'f32
        let dy = iy.float32 - 31.5'f32
        if dx * dx + dy * dy < 22 * 22:
          image[ix, iy] = rgbx(0, 0, 0, 0)
  image.writeFile(destination / (name & ".png"))
let dot = newImage(32, 32)
let circle = newPath()
circle.circle(16, 16, 12)
dot.fillPath(circle, color(0.98, 0.95, 0.87, 1))
dot.writeFile(destination / "radio-dot.png")
echo "Exported Settings tab, slider and radio textures"
