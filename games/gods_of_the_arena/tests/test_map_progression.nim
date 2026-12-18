## Different map seeds retain the same objective progression and connectivity.
import std/[math, sets]
import polyworld/pathing
import ../maps

proc distance(a, b: PathPoint): float64 =
  let dx = float64(a.x - b.x) / PathUnitsPerTile.float64
  let dz = float64(a.z - b.z) / PathUnitsPerTile.float64
  sqrt(dx * dx + dz * dz)

proc cell(p: PathPoint): tuple[x, z: int] =
  let half = mapTiles().int32 div 2 * PathUnitsPerTile
  (int((p.x + half) div PathUnitsPerTile),
   int((p.z + half) div PathUnitsPerTile))

let nominal = generateMap(54).layout
var seen: HashSet[uint64]
var firstHash: uint64
for seed in [54, 7, 1988, 2026, 31415]:
  var preset = defaultConfig()
  preset.seed = seed
  let map = generateMap(54, preset)
  if seed == 54: firstHash = map.hash
  doAssert map.resolution == 128
  doAssert map.hash notin seen, "Map seeds must change actual terrain"
  seen.incl(map.hash)
  doAssert map.layout.camps.len == 14
  doAssert map.layout.barracks.len == 12
  for lane in 0 .. 2:
    doAssert map.layout.lanes[lane].len > 2
    for team in 0 .. 1:
      let fort = map.layout.forts[team]
      doAssert distance(fort, nominal.forts[team]) == 0,
        "Ancients must stay fixed across seeds"
      for tier in 0 .. 2:
        doAssert distance(map.layout.towers[lane][team][tier].position,
          nominal.towers[lane][team][tier].position) <= 5.0,
          "Seed variation must keep towers within five tiles of their anchor"
      for guard in 0 .. 1:
        doAssert distance(map.layout.guards[team][guard].position,
          nominal.guards[team][guard].position) <= 5.0
      for tier in 0 .. 1:
        let a = map.layout.towers[lane][team][tier].position
        let b = map.layout.towers[lane][team][tier + 1].position
        doAssert distance(a, fort) > distance(b, fort), "Towers must progress toward the base"
        # Allow seeded cliffs to shift a stage within ~20% of the reference
        # maximum (~43 tiles), while rejecting collapsed or oversized stages.
        doAssert distance(a, b) in 8.0 .. 52.0, "Tower stage spacing: seed=" & $seed & " lane=" & $lane & " team=" & $team & " tier=" & $tier & " gap=" & $distance(a, b)
        let ac = cell(a)
        let bc = cell(b)
        doAssert findTilePath(0, ac.x, ac.z, 0, bc.x, bc.z).len > 0,
          "Consecutive tower stages must be connected"
      let guard = map.layout.guards[team][0].position
      doAssert distance(guard, fort) in 3.0 .. 10.0
  let entry = map.layout.lanes[0][0]
  for camp in map.layout.camps:
    let c = cell(camp)
    doAssert findTilePath(0, entry.x, entry.z, 0, c.x, c.z).len > 0,
      "Every neutral camp must remain reachable from the lanes"
  echo "PASS seeded lane / tower / camp progression: ", seed
# Regenerating a seed after other seeds must recover identical terrain.
doAssert generateMap(54).hash == firstHash
