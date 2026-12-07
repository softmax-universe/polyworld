import
  vmath,
  polyworld/gameuis,
  ../layouts

for size in [vec2(1920, 1080), vec2(2560, 1440), vec2(1280, 800),
    vec2(1024, 768), vec2(800, 720)]:
  for transport in [0.0'f, 80.0'f]:
    let layout = initGameUiLayout(size, transport)
    doAssert layout.buildCommandPanel() ==
      layout.panel(GameUiRegion.BottomRight, PanelBuild)
    let commandPanel = layout.buildCommandPanel()
    for count in [0, 12, 13, 24]:
      let build = commandPanel.buildPanels(count, reserveFooter = true)
      for index, footer in build.footer:
        doAssert footer.origin.x >= commandPanel.origin.x
        doAssert footer.origin.x + footer.size.x <= commandPanel.origin.x + commandPanel.size.x
        doAssert footer.origin.y + footer.size.y <
          commandPanel.origin.y + commandPanel.size.y
        doAssert footer.origin.y == build.footer[0].origin.y
        if index > 0:
          doAssert footer.origin.x > build.footer[index - 1].origin.x
        for slot in build.slots:
          doAssert slot.origin.y + slot.size.y < footer.origin.y
      doAssert not build.footer.panelsOverlap()
    doAssert layout.controlGroupPanels(0).len == 0
    doAssert layout.controlGroupPanels(-1).len == 0
    for count in 1 .. MaxControlGroupButtons:
      let
        buttons = layout.controlGroupPanels(count)
        command = layout.buildCommandPanel(true)
        minimap = layout.panel(GameUiRegion.TopRight, PanelMinimap)
        diplomacy = layout.diplomacyButtonPanel()
      doAssert buttons.len == count
      doAssert command.inside(size)
      doAssert command.origin.x ==
        layout.buildCommandPanel().origin.x - ControlGroupColumnWidth
      doAssert abs(buttons[0].origin.y + buttons[0].size.y -
        (layout.gameAreaSize.y - layout.margin)) < 0.001
      for index, button in buttons:
        doAssert button.inside(size)
        doAssert button.size.x == ControlGroupButtonSize
        doAssert button.size.y >= 20
        doAssert not button.overlaps(command)
        doAssert not button.overlaps(minimap)
        doAssert not button.overlaps(diplomacy)
        doAssert not button.overlaps(layout.transportPanel())
        doAssert button.contains(button.origin + button.size / 2)
        if index > 0:
          doAssert button.origin.y < buttons[index - 1].origin.y
          doAssert not button.overlaps(buttons[index - 1])
      doAssert not buttons.panelsOverlap()
    doAssert layout.controlGroupPanels(11).len == MaxControlGroupButtons

let full = initGameUiLayout(vec2(1920, 1080)).controlGroupPanels(10)
for button in full:
  doAssert button.size == vec2(ControlGroupButtonSize)

echo "Control-group buttons stack upward and fit beside the command palette."
