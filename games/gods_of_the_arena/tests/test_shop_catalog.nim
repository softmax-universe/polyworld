## Functional catalogue is price ordered within each visible group.
import ../[shops, content]
var previousGroup = -1
var previousCost = -1'i32
let catalog = sortedShopItems(ShopSortGrouped)
doAssert catalog.len == ShopItems.len
for item in catalog:
  let group = item.shopGroup.ord
  doAssert group >= previousGroup
  if group != previousGroup: previousCost = -1
  doAssert item.itemSpec.cost >= previousCost
  previousGroup = group
  previousCost = item.itemSpec.cost
doAssert DewBalm.shopGroup == ShopSupplies
doAssert MistPhial.shopGroup == ShopSupplies
doAssert EmberSash.shopGroup == ShopAttributes
doAssert Leafstep.shopGroup == ShopAttributes
doAssert Copperweave.shopGroup == ShopEquipment
doAssert HearthMap.shopGroup == ShopSupplies
for item in ArtifactItems:
  doAssert item.shopGroup == ShopArtifacts
  doAssert item in catalog
doAssert catalog[0] == MistPhial
echo "PASS functional groups / ascending actual prices"
