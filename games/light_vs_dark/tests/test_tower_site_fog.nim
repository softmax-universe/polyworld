## Tower recommendations must use the same remembered terrain as tilePassable.
import trafficfixture, ../fortifications

block towerSiteFollowsLastSighting:
  let
    w = trafficFixture(0, "miners").world
    home = tile2(19, 40)
    builder = w.spawnUnit(0, PeonUnit, home)
    worker = w.units[w.unitIndex(builder)]
    focus = tile2(65, 40)
  w.rebuildVision()
  let first = w.towerSite(0, builder, focus)
  doAssert first >= 0
  let
    site = tile2(first mod w.map.side, first div w.map.side)
    nextToSite = tile2(site.x.int32 - 1, site.y.int32)
    enemy = w.spawnUnit(1, PeonUnit, site)
  w.rebuildVision()
  doAssert not w.visible(0, site)
  doAssert w.towerSite(0, builder, focus) == first

  w.place(w.units[w.unitIndex(enemy)], tile2(65, 65))
  let
    farm = w.nextBuildingId
    stats = BuildingTable[FarmBuilding]
  inc w.nextBuildingId
  w.registerBuilding(Building(id: farm, owner: 1, kind: FarmBuilding,
    origin: site, footprint: stats.footprint, state: BuildingComplete,
    hp: stats.hp, maxHp: stats.hp))
  w.rebuildVision()
  doAssert not w.buildingVisible(0, w.buildings[w.buildingIndex(farm)])
  doAssert w.towerSite(0, builder, focus) == first

  w.place(worker, nextToSite)
  w.rebuildVision()
  doAssert w.visible(0, site)
  w.place(worker, home)
  w.rebuildVision()
  doAssert not w.visible(0, site)
  let alternate = w.towerSite(0, builder, focus)
  doAssert alternate != first

  w.damageEntity(farm, stats.hp)
  w.rebuildVision()
  doAssert w.tileOpen(site)
  doAssert w.towerSite(0, builder, focus) == alternate
  w.place(worker, nextToSite)
  w.rebuildVision()
  doAssert w.towerSite(0, builder, focus) == first

echo "Tower sites respect unseen and remembered obstacles"
