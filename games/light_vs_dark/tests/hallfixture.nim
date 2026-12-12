## Fixtures that repurpose opening halls still need real registered hall sites.
import ../[sim, content]
import constructionfixture

proc retainFixtureHalls*(w: World) =
  ## Restores a paused foundation for any hall repurposed by fixture setup.
  for owner in 0'i32 ..< w.players.len.int32:
    var hasHall = false
    for b in w.buildings:
      if b.owner == owner and b.kind == TownHallBuilding and b.state != BuildingDying:
        hasHall = true
    if hasHall: continue
    var placed = false
    for y in 1'i32 ..< w.map.side - 5:
      for x in 1'i32 ..< w.map.side - 5:
        if w.canPlace(owner, TownHallBuilding, x, y):
          discard w.addFixtureBuilding(owner, TownHallBuilding, x, y,
            state = BuildingUnderConstruction)
          placed = true
          break
      if placed: break
    doAssert placed
