## Export generated terrain and semantic landmarks for map-scale comparisons.
## Output paths are user-selected exports; no game assets are required.
import std/[json, os, strutils]
import jsony
import ../games/gods_of_the_arena/generation/[configs, maps, tiles]
import ../games/gods_of_the_arena/maps as simulationMaps

proc main() =
  if paramCount() < 2:
    quit("Usage: gota_map_metrics OUTPUT.json SEED [PRESET.json]", 1)
  var config = defaultConfig()
  config.seed = parseInt(paramStr(2))
  if paramCount() >= 3:
    config = readFile(paramStr(3)).fromJson(MapConfig)
    config.seed = parseInt(paramStr(2))
  config.validate()
  let blueprint = generateMap(config)
  let grid = buildTiles(blueprint)
  let data = %*{
    "canvasSize": MapSize,
    "blueprint": parseJson(blueprint.toJson()),
    "grid": parseJson(grid.toJson()),
    "layout": parseJson(simulationMaps.generateMap(2026, config).layout.toJson())
  }
  createDir(paramStr(1).parentDir)
  writeFile(paramStr(1), $data)
  echo "Exported seed ", config.seed, " at ", grid.resolution, " x ", grid.resolution

main()
