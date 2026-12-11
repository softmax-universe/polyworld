## Production subset of the v2 delivery. Geometry comes from the layout
## manifests in ui/amethyst; the artwork lives in polyworld_art under
## cac/ui/amethyst-v2. Reference sheets and previews are not kept.
import std/[json, os]
import ../paths

type AmethystSkin* = object
  id*, frame*, face*: string
  width*, height*: int
  caps*, body*: array[4, int]
  fixedCenter*: array[2, int] ## Optional native center strip, between quiet rails.

type AmethystFrameTile* = object
  file*: string
  source*: array[4, int]
  slice*, padding*: int

const AmethystIcons* = ["class-archer", "class-warrior", "class-mage",
  "trash", "check-selected", "marker-menu", "warning", "chevron-up",
  "chevron-down"]

const AmethystMatchClassIcons* = ["class-archer", "class-warrior", "class-mage"]
const AmethystMatchClassScale* = 8
const AmethystSettingsAssets* = ["tab-selected", "tab-normal", "slider-track",
  "slider-fill", "slider-thumb", "radio-ring", "radio-dot"]

const AmethystSkins* = block:
  let manifest = parseJson(staticRead("amethyst/manifest.json"))
  const Wanted = ["title", "button-secondary-compact", "button-primary-prominent",
    "button-primary-normal",
    "button-primary-hover", "button-primary-pressed", "button-primary-disabled",
    "button-primary-focus", "button-icon-normal",
    "button-destructive-normal", "panel", "combo-open",
    "dropdown", "menu-row-selected", "menu-row-hover"]
  var skins: array[Wanted.len, AmethystSkin]
  for i, id in Wanted:
    for item in manifest["frames"]:
      if item["id"].getStr == id:
        skins[i] = AmethystSkin(id: id, frame: item["frame"].getStr,
          face: item["face"].getStr, width: item["width"].getInt,
          height: item["height"].getInt)
        for axis in 0 .. 3:
          skins[i].caps[axis] = item["nine_slice_insets"][axis].getInt
          skins[i].body[axis] = item["body_rect"][axis].getInt
  skins

const AmethystTurnSeal* = block:
  let item = parseJson(staticRead("amethyst/turn-seal.json"))
  var skin = AmethystSkin(id: item["id"].getStr,
    frame: item["frame"].getStr, face: item["face"].getStr,
    width: item["width"].getInt, height: item["height"].getInt)
  for axis in 0 .. 3:
    skin.caps[axis] = item["nine_slice_insets"][axis].getInt
    skin.body[axis] = item["body_rect"][axis].getInt
  skin

const AmethystHintPanel* = block:
  let item = parseJson(staticRead("amethyst/hint-panel.json"))
  var skin = AmethystSkin(id: item["id"].getStr,
    frame: item["frame"].getStr, face: item["face"].getStr,
    width: item["width"].getInt, height: item["height"].getInt)
  for axis in 0 .. 3:
    skin.caps[axis] = item["nine_slice_insets"][axis].getInt
    skin.body[axis] = item["body_rect"][axis].getInt
  skin

const AmethystHintScale* = parseJson(staticRead(
  "amethyst/hint-panel.json"))["raster_scale"].getFloat.float32

const AmethystPlayerPanel* = block:
  let item = parseJson(staticRead("amethyst/player-panel.json"))
  var skin = AmethystSkin(id: item["id"].getStr,
    frame: item["frame"].getStr, face: item["face"].getStr,
    width: item["width"].getInt, height: item["height"].getInt)
  for axis in 0 .. 3:
    skin.caps[axis] = item["nine_slice_insets"][axis].getInt
    skin.body[axis] = item["body_rect"][axis].getInt
  skin

const AmethystPlayerScale* = parseJson(staticRead(
  "amethyst/player-panel.json"))["raster_scale"].getFloat.float32

const ResultManifest = staticRead("amethyst/result-panel.json")
const AmethystResultPanel* = block:
  let item = parseJson(ResultManifest)
  var skin = AmethystSkin(id: item["id"].getStr,
    frame: item["frame"].getStr, face: item["face"].getStr,
    width: item["width"].getInt, height: item["height"].getInt)
  for axis in 0 .. 3:
    skin.caps[axis] = item["nine_slice_insets"][axis].getInt
    skin.body[axis] = item["body_rect"][axis].getInt
  for axis in 0 .. 1:
    skin.fixedCenter[axis] = item["fixed_center_strip"][axis].getInt
  skin
const AmethystResultScale* = parseJson(ResultManifest)["raster_scale"].getFloat.float32
const AmethystResultGlyph* = block:
  let item = parseJson(ResultManifest)
  var area: array[4, int]
  for axis in 0 .. 3:
    area[axis] = item["glyph_rect"][axis].getInt
  area
const AmethystResultCrest* = block:
  let item = parseJson(ResultManifest)
  var area: array[4, int]
  for axis in 0 .. 3:
    area[axis] = item["crest_rect"][axis].getInt
  area
const AmethystResultDivider* = parseJson(ResultManifest)["divider"].getStr
const AmethystResultFaceSize* = [parseJson(ResultManifest)["face_width"].getInt,
  parseJson(ResultManifest)["face_height"].getInt]
const AmethystResultDividerSize* = [parseJson(ResultManifest)["divider_width"].getInt,
  parseJson(ResultManifest)["divider_height"].getInt]
const ResultFrameTileCount = parseJson(ResultManifest)["frame_tiles"].len
const AmethystResultFrameTiles* = block:
  let items = parseJson(ResultManifest)["frame_tiles"]
  var tiles: array[ResultFrameTileCount, AmethystFrameTile]
  for i in 0 ..< tiles.len:
    tiles[i].file = items[i]["file"].getStr
    tiles[i].slice = items[i]["slice"].getInt
    tiles[i].padding = items[i]["padding"].getInt
    for axis in 0 .. 3:
      tiles[i].source[axis] = items[i]["source_rect"][axis].getInt
  tiles
const ResultDividerTileCount = parseJson(ResultManifest)["divider_tiles"].len
const AmethystResultDividerTiles* = block:
  let items = parseJson(ResultManifest)["divider_tiles"]
  var tiles: array[ResultDividerTileCount, AmethystFrameTile]
  for i in 0 ..< tiles.len:
    tiles[i].file = items[i]["file"].getStr
    tiles[i].padding = items[i]["padding"].getInt
    for axis in 0 .. 3:
      tiles[i].source[axis] = items[i]["source_rect"][axis].getInt
  tiles

proc amethystFiles*(): seq[string] =
  ## Only production frontend artwork; no concept sheets or preview files.
  for skin in AmethystSkins:
    result.add skin.frame
    if skin.id != "button-primary-focus":
      result.add skin.face
  for name in AmethystSettingsAssets:
    result.add "settings/" & name & ".png"
  for icon in AmethystIcons:
    result.add "icons/1x/" & icon & ".png"
  for icon in AmethystMatchClassIcons:
    result.add "icons/hd/" & icon & ".png"
  result.add AmethystTurnSeal.frame
  result.add AmethystTurnSeal.face
  result.add AmethystHintPanel.frame
  result.add AmethystHintPanel.face
  result.add AmethystPlayerPanel.frame
  result.add AmethystPlayerPanel.face
  for tile in AmethystResultFrameTiles:
    if tile.file.len > 0:
      result.add tile.file
  result.add AmethystResultPanel.face
  for tile in AmethystResultDividerTiles:
    result.add tile.file
  result.add "fonts/Gelasio-Bold.ttf"
  result.add "fonts/Gelasio-OFL.txt"

proc amethystRoot*(): string =
  ## The production amethyst artwork, in the shared Polyworld data folder.
  when defined(emscripten):
    "/polyworld_art/cac/ui/amethyst-v2"
  else:
    let bundled = getAppDir() / "assets/menu/amethyst-v2"
    if fileExists(bundled / "fonts/Gelasio-Bold.ttf"): bundled
    else: artworkRoot() / "ui/amethyst-v2"
