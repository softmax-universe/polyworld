## Optional import from the BitWorld Heartleaf data directory. The game
## includes these lossless runtime assets and needs no BitWorld installation.
import std/[os, strutils]
import bitworld/[aseprite, pixelfonts, resources], pixie
import menu_art

const
  game = "examples/nifty_heartleaf/game"
  art = game / "art"

proc clearMatte(img: Image) =
  # Preserve black pixels inside the room. Only the exterior is transparent.
  let matte = img[0, 0]
  if matte.a == 0: return
  var pending = @[(0, 0)]
  while pending.len > 0:
    let (x, y) = pending.pop()
    if x < 0 or y < 0 or x >= img.width or y >= img.height or img[x, y] != matte:
      continue
    img[x, y] = rgbx(0, 0, 0, 0)
    pending.add((x - 1, y))
    pending.add((x + 1, y))
    pending.add((x, y - 1))
    pending.add((x, y + 1))

proc exportFont(path: string) =
  let font = readPixelFont(path)
  doAssert font.height == 6 and font.glyphs.len == 95
  # Two inks in 10-pixel cells. The last row stores the advance in alpha.
  let img = newImage(950, 13)
  for i, glyph in font.glyphs:
    doAssert glyph.width <= 10
    for y in 0 ..< glyph.height:
      for x in 0 ..< glyph.width:
        if glyph.glyphPixel(x, y):
          img[i * 10 + x, y] = rgbx(71, 39, 24, 255)
          img[i * 10 + x, y + 6] = rgbx(255, 244, 199, 255)
    img[i * 10, 12] = rgbx(0, 0, 0, uint8(glyph.width + 1))
  img.writeFile(art / "tiny5.png")

proc exportLayout(data: string) =
  var doors: array[9, ResourceRect]
  var gardens, stacks: seq[ResourceRect]
  for r in loadResourceRects(data / "map.resource"):
    if r.name.startsWith("house") and r.name[^1] in '1'..'9':
      doors[ord(r.name[^1]) - ord('1')] = r
    elif r.name == "garden": gardens.add r
    elif r.name == "smoke": stacks.add r
  var code = "# Imported from map.resource and home_map.resource by export_art.nim.\n" &
    "import vmath\nimport bumpy\n\nconst Plots = " & $gardens.len &
    "\nconst Stacks = " & $stacks.len & "\n\nvar doors: array[9, Rect]\n" &
    "var gardens: array[Plots, IVec2]\nvar chimneys: array[Stacks, IVec2]\n" &
    "var wayOut: Rect\n\nproc placeLandmarks() =\n"
  proc box(r: ResourceRect): string =
    "rect(" & $r.x & ", " & $r.y & ", " & $r.w & ", " & $r.h & ")\n"
  for r in loadResourceRects(data / "home_map.resource"):
    if r.name == "exit": code.add "  wayOut = " & r.box
  for i, r in doors:
    code.add "  doors[" & $i & "] = " & r.box
  for (name, collection) in [("gardens", gardens), ("chimneys", stacks)]:
    for i, r in collection:
      code.add "  " & name & "[" & $i & "] = ivec2(" & $(r.x + r.w div 2) &
        ", " & $(r.y + r.h div 2) & ")\n"
  writeFile(game / "landmarks.nifty", code)

if paramCount() != 1: quit "Pass the path to coworld-heartleaf/data"
let data = paramStr(1)
createDir(art)
for name in ["map", "home_map"]:
  let sheet = readAseprite(data / name & ".aseprite")
  for i, layer in sheet.layers:
    if layer.name notin ["bottom", "walkable", "overhang"]: continue
    let img = sheet.layerImage(i)
    if name == "home_map" and layer.name != "walkable": img.clearMatte()
    img.writeFile(art / name & "_" & layer.name & ".png")
for name in ["gnomes", "gnome_faces", "food", "chatbanner", "logo"]:
  readAsepriteImage(data / name & ".aseprite").writeFile(art / name & ".png")
exportFont(data / "tiny5.aseprite")
exportMenuArt(art)
exportLayout(data)
copyFile(data.parentDir / "LICENSE", art / "LICENSE")
