## Spectator scores fit the HUD and retain access to every roster slot.
import
  vmath,
  polyworld/gameuis,
  ../layouts

proc encloses(outer, inner: GameUiPanel): bool =
  ## Allows only floating-point roundoff at shared panel boundaries.
  const Epsilon = 0.001'f
  inner.origin.x >= outer.origin.x - Epsilon and
    inner.origin.y >= outer.origin.y - Epsilon and
    inner.origin.x + inner.size.x <=
      outer.origin.x + outer.size.x + Epsilon and
    inner.origin.y + inner.size.y <=
      outer.origin.y + outer.size.y + Epsilon

for size in [vec2(640, 480), vec2(1280, 720), vec2(1600, 1000),
    vec2(1920, 1080)]:
  for scale in [0.5'f, 0.75'f, 1.0'f]:
    let
      layout = initGameUiLayout(size / scale, 80)
      resources = layout.resourcePanel()
      minimap = layout.panel(GameUiRegion.TopRight, PanelMinimap)
      selection = layout.panel(GameUiRegion.BottomLeft, PanelSelection)
    for count in [0, -1]:
      let empty = layout.spectatorScoreLayout(count)
      doAssert empty.panel.size == vec2(0)
      doAssert empty.contentHeight == 0 and empty.maxScroll == 0
    for count in [2, 4, 8, 16, 64]:
      let scores = layout.spectatorScoreLayout(count)
      doAssert scores.panel.inside(layout.gameAreaSize)
      doAssert scores.body.size.y >= SpectatorScoreRowHeight,
        "Supported viewport must retain at least one complete score row"
      doAssert not scores.panel.overlaps(resources)
      doAssert not scores.panel.overlaps(minimap)
      doAssert not scores.panel.overlaps(selection)
      doAssert not scores.panel.overlaps(layout.transportPanel())
      doAssert scores.panel.encloses(scores.header)
      doAssert scores.panel.encloses(scores.body)
      doAssert not scores.header.overlaps(scores.body)
      doAssert scores.header.encloses(scores.nameHeader)
      doAssert scores.metricHeaders.len == 5
      doAssert scores.contentHeight == count.float32 * SpectatorScoreRowHeight
      doAssert abs(scores.maxScroll -
        max(0'f, scores.contentHeight - scores.body.size.y)) < 0.001
      for column in SpectatorScoreColumn:
        let cell = scores.metricHeaders[column]
        doAssert scores.header.encloses(cell)
        doAssert not cell.overlaps(scores.nameHeader)
        if column > low(SpectatorScoreColumn):
          doAssert not cell.overlaps(scores.metricHeaders[pred(column)])
      for index in 0 ..< count:
        let
          scroll = min(index.float32 * SpectatorScoreRowHeight,
            scores.maxScroll)
          row = scores.spectatorScoreRow(index, scroll)
        doAssert scores.body.encloses(row.panel),
          "Every roster slot must be reachable as a complete visible row"
        doAssert row.panel.encloses(row.name)
        doAssert row.panel.encloses(row.marker)
        doAssert scores.spectatorScoreViewAt(row.name.origin +
          row.name.size / 2, scroll) == index + 1
        doAssert not row.name.overlaps(row.marker)
        doAssert row.metrics.len == 5
        for column in SpectatorScoreColumn:
          let cell = row.metrics[column]
          doAssert row.panel.encloses(cell)
          doAssert scores.spectatorScoreViewAt(cell.origin +
            cell.size / 2, scroll) == index + 1
          doAssert not cell.overlaps(row.name)
          doAssert not cell.overlaps(row.marker)
          doAssert abs(cell.origin.x -
            scores.metricHeaders[column].origin.x) < 0.001
          if column > low(SpectatorScoreColumn):
            doAssert not cell.overlaps(row.metrics[pred(column)])
      let
        first = scores.spectatorScoreRow(0)
        last = scores.spectatorScoreRow(count - 1, scores.maxScroll)
      doAssert abs(first.panel.origin.y - scores.body.origin.y) < 0.001
      if scores.maxScroll > 0:
        doAssert abs(last.panel.origin.y + last.panel.size.y -
          scores.body.origin.y - scores.body.size.y) < 0.001

let roomy = initGameUiLayout(vec2(1600, 1000), 80)
for count in [2, 4, 8, 16]:
  let scores = roomy.spectatorScoreLayout(count)
  doAssert scores.maxScroll == 0,
    "Ordinary rosters must show every player when vertical room is available"
  doAssert scores.body.encloses(scores.spectatorScoreRow(count - 1).panel)
let full = roomy.spectatorScoreLayout(64)
doAssert full.maxScroll > 0
doAssert full.body.encloses(full.spectatorScoreRow(63, full.maxScroll).panel)
doAssert full.spectatorScoreViewAt(full.header.origin + vec2(2), full.maxScroll) == 0
doAssert full.spectatorScoreViewAt(full.body.origin + vec2(2, full.body.size.y)) == 0
doAssert full.spectatorScoreViewAt(full.body.origin + vec2(full.body.size.x - 1, 2)) == 0
doAssert full.spectatorScoreViewAt(full.body.origin + vec2(2, 0),
  SpectatorScoreRowHeight - 1) == 1
doAssert full.spectatorScoreViewAt(full.body.origin + vec2(2, 1),
  SpectatorScoreRowHeight - 1) == 2
echo "Spectator scores fit the HUD and expose all 64 slots through scrolling"
