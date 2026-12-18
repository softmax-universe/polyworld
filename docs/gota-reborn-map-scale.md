# GotA Reborn map scale

The runtime and editor use the same procedural 128 × 128 terrain grid. One
Warcraft terrain tile corresponds to one GotA terrain tile; simulation positions
remain Q16.16 tile coordinates. The generator's 1000-unit design canvas is an
editor convention, so one terrain tile spans 1000 / 128 canvas units.

## Stable progression, seeded jungle

Ancients, keeps, lane curves and cliff platforms are stable across seeds for a
fixed preset. Tower placement reserves the maximum river-bank envelope, rather
than following each seed's shoreline. This keeps objective positions stable;
the regression test allows at most five terrain tiles of tower/guard movement
relative to seed 54 and requires ancients to remain fixed. Changing the preset's
size or shape controls intentionally changes this nominal layout.

Seed variation remains in camp placement, jungle trails, forest pockets, and
riverbanks. Forest pockets grow from existing open cells on the same elevation,
protect camp rims, and are rotated with the authoritative half of the map.
The river has independent bank profiles, broad end basins, and narrower winding
channels. Bank widths remain below the existing 0.62 × lakeWidth reservation.
All paired features retain 180-degree rotational symmetry.

Default lane width is about 5.9 tiles. The keep outline and lane tower stages
have been adjusted using scale comparisons, without importing reference terrain
or structure coordinates into the generator. GotA retains seven neutral camps
per side; this is not a measured DotA 6.78c camp count.

## Local comparison tools

Build once, then export each seed:

```sh
nim c --hints:off -o:tmp/gota_map_metrics tools/gota_map_metrics.nim
tmp/gota_map_metrics tmp/map-scale/after-54.json 54
```

`tools/moba_map_compare.py` needs numpy, scipy, matplotlib and pillow. It accepts
one or more `--generated` JSON exports, optional matching `--titles`, an
`--output` PNG path, and optional `--view passability`. An optional `--reference`
points to a locally extracted classic map directory containing W3E, WPM, DOO,
unit names and a normalized `scripts/war3map.readable.j` file. The tool reads
script literals as data and never executes reference scripts. Its JSON metrics
are written beside the output image.

Reference trees use estimated one-tile footprints; reference pathing has four
cells per terrain tile, while GotA has one. Light/open pixels do not establish
hero clearance or connections across cliffs. Reference camp markers have not
yet been decoded. Corridor and open-area metrics are proxies, not proof of
identical navigation or balance. Actual GotA connectivity is checked separately
by map, lane and seed-progression tests.

Downloaded maps, extracted reference content, generated exports and comparison
images stay under ignored `tmp/`. Warcraft map archives are also ignored by
extension. Only the independent generator, generic inspection tools, tests and
this documentation belong in git. Gameplay version 91 invalidates older map
geometry expectations; the replay container format is unchanged.
