## Shop presentation only: functional groups and stable actual-price order.
import std/algorithm
import content

type
  ShopGroup* = enum
    ShopSupplies, ShopAttributes, ShopEquipment, ShopArtifacts, ShopUtility
  ShopSortMode* = enum
    ShopSortName, ShopSortPrice, ShopSortType, ShopSortGrouped

const ShopGroupNames*: array[ShopGroup, string] =
  ["SUPPLIES", "ATTRIBUTES", "EQUIPMENT", "UPGRADES", "UTILITY"]

proc shopGroup*(item: Item): ShopGroup =
  if item in {WatchWard, RevealWard, RiverFlask, VeilPearl}: ShopUtility
  elif item.itemSpec.kind == Consumable: ShopSupplies
  elif item in {SunSprig, Leafstep, Inkwing, EmberSash}: ShopAttributes
  elif item in ArtifactItems: ShopArtifacts
  else: ShopEquipment

proc sortedShopItems*(mode: ShopSortMode = ShopSortGrouped): seq[Item] =
  ## Orders the full catalog consistently for layout and input hit targets.
  result = @ShopItems
  result.sort(proc(a, b: Item): int =
    case mode
    of ShopSortName: result = cmp(a.itemSpec.name, b.itemSpec.name)
    of ShopSortPrice: result = cmp(a.itemSpec.cost, b.itemSpec.cost)
    of ShopSortType: result = cmp(a.itemSpec.kind, b.itemSpec.kind)
    of ShopSortGrouped:
      result = cmp(a.shopGroup, b.shopGroup)
      if result == 0: result = cmp(a.itemSpec.cost, b.itemSpec.cost)
    if result == 0: result = cmp(a.itemSpec.name, b.itemSpec.name)
    if result == 0: result = cmp(a.ord, b.ord))
