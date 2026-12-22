# Image prompts

Suncroft's paintings came from two image models on 21 December 2026. Codex
(Astra) painted the sprites, building tiles and concept art. Google's agy CLI
painted the sky and ground tiles. No film frames were supplied to either model.
`paint.nim` turns the results into the PNGs in `game/`.

## Shared style

SHARED STYLE for every image: hand-painted anime feature-film background art, gouache on paper, visible confident brush strokes, simplified shapes, warm late-afternoon sun, luminous lime and golden greens, cool blue-violet shadows, rich but harmonious colour, no ink outlines, no text, no logos, no people, no recognisable film or brand designs. Everything is an original design.

SPRITE SHEETS: genuinely transparent background (real alpha, no checkerboard, no backdrop colour, no cast shadow on the ground). Lay sprites on the exact grid stated, all cells equal, each sprite centred, fully inside its own cell with a clear gap to its neighbours, seen straight from the side, lit softly from upper left.

TILES: flat orthographic top-down or straight-on material swatch filling the entire square, even lighting with no vignette and no cast light, no perspective, evenly distributed detail, seamlessly tileable on all four sides.

## Astra: concept art and interiors

1. `astra1/concept_exterior.png` (landscape 3:2) Key art. A crooked mossy timber and brick farmhouse with a big glass sunroom and hexagonal blue solar panels on its living roof, sitting on a small round grassy hill beside one huge spreading tree. Kitchen garden beds with little teal gourd-shaped walking picker robots, small seed-pod drones overhead, a wind of dirt path, terraced farms and yellow wheat below, tethered ring-shaped fabric wind turbines painted with orange and cream stripes in the sky, and a distant white and green garden city of terraced towers on the horizon under peach clouds.
2. `astra1/concept_interior.png` (landscape 3:2) Key art, inside that house: brick kitchen opening to a glass sunroom, rafters crowded with hanging dried flowers, herbs, garlic, peppers, trailing plants; long wooden table, copper pans, bowls of fruit; strange gentle technology: glass water pipes with glowing algae running along the wall, a hydroponic glass column with lettuces, a brass and glass seed library, a small floating lamp.
3. `astra1/hanging.png` (landscape 3:2, SPRITE SHEET, 6 columns by 2 rows) Things hanging from rafters; each hangs from a single point at top centre and points down. Row 1: lavender bundle; bunch of dried red roses upside down; braid of garlic; bundle of golden wheat; string of red chilli peppers; bunch of green herbs. Row 2: string of purple onions; violet wisteria blossoms; trailing fern in a small terracotta hanging pot; bunch of purple grapes with leaves; blue hydrangeas upside down; trailing string-of-hearts plant in a woven hanging basket.
4. `astra1/indoor.png` (landscape 3:2, SPRITE SHEET, 5 columns by 2 rows) Things that stand on a surface; each base sits at the bottom of its cell. Row 1: wide ceramic bowl of peaches, apples and bananas; wicker basket of tomatoes and leafy greens; pink glass vase with a wildflower bouquet; row of three glass jars with preserves; big leafy monstera in a terracotta pot. Row 2: tall fiddle-leaf plant in a woven basket; blue ceramic jug with sunflowers; crate of pumpkins and squash; small lemon tree in a painted pot; stack of old books with a small succulent on top.

## Astra: plants and city

1. `astra2/foliage.png` (square, SPRITE SHEET, 3 columns by 3 rows) Dense leaf masses for building trees from cards; ragged leafy silhouettes with small gaps at the edges only, no trunk. Row 1: round clump of broad oak leaves in sunlit mid green; round clump of the same leaves in deeper blue green; round clump of the same leaves in yellow green. Row 2: leafy hanging ivy curtain; round garden bush with small leaves; bush with small orange fruit. Row 3: vertical flame-shaped cypress tree, dark green, filling the cell height; rounded far-away tree, simple; climbing vine with pink blossoms.
2. `astra2/ground_plants.png` (landscape 3:2, SPRITE SHEET, 5 columns by 2 rows) Ground cover, each rooted at the bottom of its cell, seen from the side. Row 1: tuft of lush green meadow grass; tuft of taller grass with seed heads; patch of white and yellow daisies in grass; patch of red poppies in grass; patch of purple lupins. Row 2: clump of ripe golden wheat stalks; clump of blue cornflowers in grass; fern; clump of lavender; low clover with pink flowers.
3. `astra2/crops.png` (landscape 3:2, SPRITE SHEET, 5 columns by 2 rows) Vegetable garden plants, each rooted at the bottom of its cell, side view. Row 1: staked tomato plant with red fruit; big green cabbage; leafy carrots with orange tops showing in soil; corn plant with cobs; pumpkin vine with an orange pumpkin. Row 2: purple aubergine plant; red lettuce; trellis of runner beans; strawberry plant with fruit; tall sunflower.
4. `astra2/city_a.png` (landscape 3:2, SPRITE SHEET, 4 columns by 2 rows) Distant solarpunk city buildings, each standing on the bottom of its cell, seen straight on from far away with soft atmospheric haze, original architecture. Row 1: tall white tower with spiralling planted terraces; slender leaf-shaped glass tower; stepped ziggurat covered in gardens; pair of slim towers joined by garden bridges. Row 2: cluster of white shell domes; round terraced drum tower with trees; cluster of mid-rise pastel brick and white apartments with roof gardens; tall lattice mast with a glass orb conservatory at its top.

## Astra: building tiles

All of these are square TILES.
1. `astra3/roof.png` Weathered brown and grey wooden roof shingles in straight horizontal rows, patches of moss and tiny ferns.
2. `astra3/brick.png` Warm terracotta and rose brick wall with pale mortar, horizontal courses, about 10 bricks across.
3. `astra3/floor.png` Honey-coloured wide wooden floor planks running vertically, worn and warm.
4. `astra3/wood.png` Dark reddish-brown timber beam grain running vertically, painted simply.
5. `astra3/plaster.png` Creamy lime plaster wall with soft brush variation.
6. `astra3/solar.png` Deep ultramarine hexagonal solar cells, about 5 hexagons across, thin pale blue seams, painted sky glints.
7. `astra3/rug.png` (NOT tileable: one complete rectangular folk rug seen from directly above, filling the entire canvas edge to edge, rust red with indigo, cream and ochre geometric bands, original pattern.)

## Astra: feast

1. `astra4/greens.png` (landscape 3:2, SPRITE SHEET, 5 columns by 2 rows) Leafy food for a garden feast table, each resting on the bottom of its cell. Row 1: loose head of frilly green lettuce; bunch of rainbow chard with pink stems; bunch of carrots with feathery tops lying on their side; bouquet of basil and parsley; bunch of celery and leeks standing up. Row 2: heap of blueberries with leaves; heap of raspberries and strawberries with leaves; bunch of green grapes with leaves; small sprig of olive leaves; layered berry cream cake.
2. `astra4/swatches.png` (square) A 4 by 4 grid of equal square painted material swatches with no gaps or borders between them, each cell completely filled edge to edge with flat even brushwork of one material. Row 1: orange pumpkin skin; glossy red tomato skin; golden crusty bread; pale cream ceramic glaze. Row 2: teal ceramic glaze; warm copper metal; melon orange flesh; lemon yellow. Row 3: leaf green; deep aubergine purple; peach skin blush; dark chocolate cake. Row 4: brushed grey metal; coral red enamel; indigo blue cloth; white linen cloth.
3. `astra4/planks.png` (square TILE) Sun-bleached rustic outdoor table planks running vertically, honey brown with knots.
4. `astra4/runner.png` (square TILE) Mustard yellow linen table cloth with a simple original block-printed leaf pattern in olive green, seen from directly above.

## Google: sky and ground

1. `google/sky.png` (widest landscape available, 21:9 if possible, highest resolution) Sky only, no land at all: towering soft cumulus clouds in cream, peach and pale lilac against clear turquoise blue, glowing warm cream yellow along the bottom edge. The sky at the very bottom is plain haze. Left and right edges should match so it wraps.
The rest are square TILES.
2. `google/grass.png` Lush sunlit meadow grass seen from directly above, short dabs of lime, mid green and a little blue green, low contrast.
3. `google/path.png` Pale warm packed dirt footpath with small pebbles, seen from directly above, low contrast.
4. `google/soil.png` Rich dark brown tilled garden soil, from directly above.
5. `google/stone.png` Dry-stacked grey and honey fieldstone wall with moss in the joints, straight on.
6. `google/bark.png` Old oak bark, vertical ridges, warm brown with violet shadows and a few moss dabs.
7. `google/wheat.png` Ripe golden yellow wheat field seen from directly above, soft rows running vertically.
