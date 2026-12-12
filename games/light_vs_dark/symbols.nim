import
  chroma, pixie, silky,
  assets, content, factions

const
  StopOrderIcon* = "lvd_stop_order"
  RepairOrderIcon* = "lvd_repair_order"
  SymbolSize = 256
  SymbolInset = 2
  SymbolKeys: array[UnitKind, string] = [
    "lvd_pickaxe", "lvd_sword", "lvd_bow", "lvd_staff",
    "lvd_helmet", "lvd_bomb", "lvd_healing", "lvd_flame",
    "lvd_skeleton", "lvd_spider"
  ]

proc addOrderIcons*(builder: AtlasBuilder) =
  ## Rasterize the order symbols once at the same resolution as the HUD art.
  let
    stop = newImage(128, 128)
    octagon = parsePath("M 44 16 H 84 L 112 44 V 84 L 84 112 H 44 L 16 84 V 44 Z")
    rim = parsePath("M 46 21 H 82 L 107 46 V 82 L 82 107 H 46 L 21 82 V 46 Z")
    hammer = newImage(128, 128)
    handle = parsePath(
      "M 69 40 L 82 50 Q 58 79 42 104 Q 38 111 32 107 " &
      "L 25 102 Q 21 99 25 92 Q 47 66 69 40 Z")
    head = parsePath(
      "M 54 10 Q 56 8 59 10 L 65 15 L 63 20 L 68 23 " &
      "Q 78 18 86 24 L 103 37 Q 120 52 107 78 " &
      "Q 107 58 89 50 L 81 54 L 66 43 L 64 34 " &
      "L 58 30 L 53 33 L 44 26 Q 42 24 44 21 Z")
    edge = color(0.23, 0.26, 0.29)
  stop.fillPath(octagon, color(0.97, 0.98, 0.99))
  stop.strokePath(rim, color(0.70, 0.74, 0.77), strokeWidth = 2.5)
  hammer.strokePath(handle, edge, strokeWidth = 3, lineJoin = RoundJoin)
  hammer.fillPath(handle, color(0.86, 0.89, 0.91))
  hammer.fillPath(parsePath(
    "M 70 46 L 75 49 L 34 103 L 28 98 Z"), color(0.99, 0.99, 1))
  hammer.strokePath(head, edge, strokeWidth = 3, lineJoin = RoundJoin)
  hammer.fillPath(head, color(0.97, 0.98, 0.99))
  hammer.fillPath(parsePath(
    "M 66 37 L 82 48 L 89 45 Q 103 50 109 62 " &
    "L 107 76 Q 106 58 89 50 L 81 54 L 66 43 Z"), color(0.74, 0.78, 0.81))
  # Point the handle away from Repair's bottom-left shortcut badge.
  hammer.flipHorizontal()
  if not builder.addImage(StopOrderIcon, stop) or
      not builder.addImage(RepairOrderIcon, hammer):
    raise newException(ValueError, "The UI atlas is too small for the order icons.")

proc unitSymbolKey*(kind: UnitKind): string =
  ## Returns the shared grayscale badge for one role, independent of team.
  SymbolKeys[kind]

proc towerUpgradePortraitSlotKey*(slot: int32, kind: TowerUpgrade): string =
  ## Names a tower upgrade portrait for one appearance slot.
  "lvd_tower_upgrade_" & $slot & "_" & $kind.ord

const GrassPortraitKey* = "lvd_portrait_grass"

proc newGrassPortraitField*(): Image =
  ## One softly lit patch of grass shared by model portraits across the HUD.
  result = newImage(256, 256)
  let grass = newPaint(RadialGradientPaint)
  grass.gradientHandlePositions = @[vec2(128, 114), vec2(298, 114), vec2(128, 284)]
  grass.gradientStops = @[
    ColorStop(position: 0, color: rgb(128, 155, 86).color),
    ColorStop(position: 1, color: rgb(72, 97, 53).color)]
  result.fill(grass)

proc readGrassBuildingPortrait*(path: string, grass: Image): Image =
  ## gen_lvd_buildings bakes this flat clear color into each opaque PNG.
  result = readImage(path)
  let field =
    if grass.width == result.width and grass.height == result.height: grass
    else: grass.resize(result.width, result.height)
  for i, pixel in result.data.mpairs:
    if pixel == rgbx(26, 31, 41, 255):
      pixel = field.data[i]

proc addTowerUpgradePortraits*(builder: AtlasBuilder, slot: int32,
    faction: Faction, grass = newGrassPortraitField()) =
  ## Packs the actual stone archer and cannon renders for this faction.
  for kind in GuardTowerUpgrade .. CannonTowerUpgrade:
    let portrait = readGrassBuildingPortrait(
      towerUpgradePortraitPath(faction, kind), grass).resize(128, 128)
    if not builder.addImage(towerUpgradePortraitSlotKey(slot, kind), portrait):
      raise newException(ValueError, "The UI atlas is too small for tower upgrades.")

proc loadUnitSymbols*(): array[UnitKind, Image] =
  ## Slices the generated sheet into eight neutral cloth badges for tinting.
  let sheet = readImage(UnitSymbolsPath)
  if sheet.width != sheet.height or sheet.width < 384:
    raise newException(PixieError, "LvD symbols need a square 3 by 3 sheet.")
  for kind in UnitKind:
    let
      source =
        case kind
        of SkeletonUnit: SoldierUnit
        of SpiderUnit: ArcherUnit
        else: kind
      column = source.ord mod 3
      row = source.ord div 3
      left = column * sheet.width div 3 + SymbolInset
      top = row * sheet.height div 3 + SymbolInset
      right = (column + 1) * sheet.width div 3 - SymbolInset
      bottom = (row + 1) * sheet.height div 3 - SymbolInset
      badge = sheet.subImage(left, top, right - left, bottom - top)
    result[kind] = badge.resize(SymbolSize, SymbolSize)
    for pixel in result[kind].data.mitems:
      let gray = ((pixel.r.int + pixel.g.int + pixel.b.int) div 3).uint8
      pixel = rgbx(gray, gray, gray, pixel.a)
