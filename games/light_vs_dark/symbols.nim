import
  chroma, pixie, silky, vmath,
  assets, content

const
  SymbolSize = 256
  SymbolInset = 2
  SymbolKeys: array[UnitKind, string] = [
    "lvd_pickaxe", "lvd_sword", "lvd_bow", "lvd_staff",
    "lvd_helmet", "lvd_bomb", "lvd_healing", "lvd_flame",
    "lvd_skeleton", "lvd_spider"
  ]

proc unitSymbolKey*(kind: UnitKind): string =
  ## Returns the shared grayscale badge for one role, independent of team.
  SymbolKeys[kind]

proc unitRoleKey*(kind: UnitKind): string =
  ## Names the plain symbol used at training-footer sizes.
  SymbolKeys[kind] & "_role"

proc addUnitRoleIcon*(builder: AtlasBuilder, kind: UnitKind, badge: Image) =
  ## Keeps the bright glyph and drops the cloth behind it for small cards.
  const Margin = 14
  let icon = badge.subImage(Margin, Margin,
    badge.width - 2 * Margin, badge.height - 2 * Margin)
  for pixel in icon.data.mitems:
    let alpha = clamp((pixel.r.int - 152) * 255 div 58, 0, 255).uint8
    pixel = rgbx(alpha, alpha, alpha, alpha)
  if not builder.addImage(unitRoleKey(kind), icon.resize(32, 32)):
    raise newException(ValueError, "The UI atlas is too small for unit role icons.")

proc towerUpgradePortraitSlotKey*(slot: int32, kind: TowerUpgrade): string =
  ## Names a tower upgrade portrait for one appearance slot.
  "lvd_tower_upgrade_" & $slot & "_" & $kind.ord

proc addTowerUpgradePortraits*(builder: AtlasBuilder, slot: int32,
    tower: Image, bow: Image) =
  ## Uses the same faction tower render as Build Tower, with a weapon badge.
  const Side = 128
  let
    rim = newPath()
    face = newPath()
    wheel = newPath()
    hub = newPath()
    cannon = color(1, 0.86, 0.58)
  rim.ellipse(100, 29, 23, 23)
  face.ellipse(100, 29, 21, 21)
  wheel.ellipse(96, 39, 7, 7)
  hub.ellipse(96, 39, 3, 3)
  for kind in GuardTowerUpgrade .. CannonTowerUpgrade:
    let portrait = tower.resize(Side, Side)
    if kind == GuardTowerUpgrade:
      portrait.fillPath(rim, color(0.38, 0.91, 0.79))
      portrait.fillPath(face, color(0.06, 0.37, 0.35))
      portrait.draw(bow, translate(vec2(82, 11)))
    else:
      let shadow = color(0.44, 0.16, 0.10)
      portrait.fillPath(rim, color(1, 0.55, 0.35))
      portrait.fillPath(face, shadow)
      portrait.fillPath("M 83 30 L 109 20 L 109 17 L 113 16 L 118 28 " &
        "L 113 30 L 111 27 L 88 37 Z", cannon)
      portrait.fillPath(wheel, cannon)
      portrait.fillPath(hub, shadow)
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
