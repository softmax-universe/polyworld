## Rebuild the seamless pseudo-3D noise texture used by Slipstream's dust.
import std/[os, random]
import pixie

const Side = 128

proc main() =
  var
    rng = initRand(91637)
    field: array[Side * Side, uint8]
  for i in 0..<field.len:
    field[i] = rng.rand(255).uint8
  func at(x, y: int): uint8 =
    field[(x mod Side) + Side * (y mod Side)]

  # Pack neighbouring Z slices into R and G. A one-texel border wraps the
  # lattice so linear filtering works even on clamp-to-edge textures.
  let tile = newImage(Side + 1, Side + 1)
  for y in 0..Side:
    for x in 0..Side:
      tile[x, y] = rgba(at(x, y), at(x + 37, y + 17), 0, 255)
  tile.writeFile(currentSourcePath().parentDir / "game" / "density.png")

main()
