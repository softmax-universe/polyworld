## The portrait mana readout follows either live Orc-rule caster.
import ../[content, maps, sim, hudpresentation]

let w = newWorld(generateMap(DefaultSeed), TickRate * 120)
for kind in [ClericUnit, MageUnit]:
  let
    id = w.spawnUnit(0, kind, tile2(40, 40))
    caster = w.units[w.unitIndex(id)]
  doAssert caster.manaLabel == "MANA 85/255"
  caster.mana = 3
  doAssert caster.manaLabel == "MANA 3/255"
  caster.state = UnitDying
  doAssert caster.manaLabel == ""
doAssert w.units[0].manaLabel == ""
doAssert manaLabel(nil) == ""

echo "Both caster kinds show live individual mana in the HUD"
