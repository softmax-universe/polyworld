## CaC presentation over the shared replay library controller and file actions.
import
  bumpy, pixie, silky, vmath, windy,
  polyworld/[chrome, homes, sounds],
  polyworld/replaymenus as sharedReplayMenus,
  core/replays, replaylibraries, ui/[amethyst, navigation]

export sharedReplayMenus except drawReplayBrowser, replayBrowserLayout,
  drawReplaySaveRetry

proc replayBrowserLayout*(view: Vec2): ReplayBrowserLayout =
  let
    width = min(1240'f32, view.x - 64)
    left = (view.x - width) * 0.5'f32
    bottom = view.y - 32
  result.panel = rect(left, 164, width, bottom - 300)
  result.rows = rect(left + 24, 218, width - 48, result.panel.h - 78)
  result.back = navigationLayout(view).back
  result.importButton = rect(left, 92, 236, 48)
  result.folderButton = rect(left + 260, 92, 300, 48)
  result.refresh = rect(left + width - 174, 92, 174, 48)

proc replayButton(sk: Silky, window: Window, area: Rect, caption: string,
    enabled = true): bool =
  sk.amethystButton(window, area, caption, kind = AmethystSecondary,
    enabled = enabled, textScale = 0.6, scale = 0.8)

proc replayLabel(sk: Silky, value: string, area: Rect,
    color = AmethystMuted) =
  sk.drawAmethystLabel(value, area, font = "AmethystHelper",
    textScale = 0.72, color = color, align = LeftAlign)

proc drawReplaySaveRetry*(sk: Silky, window: Window, pending: bool): bool =
  let view = window.size.vec2 / sk.uiScale
  pending and sk.replayButton(window,
    rect(view.x - 320, view.y - 76, 288, 44), "Retry saving replay")

proc drawReplayBrowser*(
  sk: Silky, window: Window, ui: var ReplayBrowserUi,
  entries: openArray[ReplayEntry], folder: string, message = ""
): ReplayBrowserResult =
  ## File operations remain in updateReplayBrowser, outside event rendering.
  sk.uiScale = min(window.menuUiScale(vec2(940, 720)),
    min(window.size.x.float32 / 940, window.size.y.float32 / 720))
  sk.beginPixelUi(window)
  sk.drawHomeBackground(window)
  let
    view = window.size.vec2 / sk.uiScale
    layout = replayBrowserLayout(view)
    rowWidth = layout.rows.w - 16
  sk.drawAmethystLabel("Replays", rect(layout.panel.x, 22, layout.panel.w, 46),
    font = "AmethystTitle", textScale = 0.72, align = LeftAlign)
  if sk.replayButton(window, layout.importButton, "Import replay"):
    result.action = ImportReplayFile
  if sk.replayButton(window, layout.folderButton, folderButtonLabel()):
    result.action = OpenReplayFolder
  if sk.replayButton(window, layout.refresh, "Refresh"):
    result.action = RefreshReplays
  if sk.drawNavigationBack(window) or
      window.buttonPressed[KeyEscape]:
    result.action = BackFromReplays
  sk.drawAmethystHintPanel(layout.panel)
  sk.replayLabel($entries.len & (if entries.len == 1: " replay" else: " replays") &
    "  |  Current game version " & $ReplayGameVersion,
    rect(layout.panel.xy + vec2(24, 12), vec2(layout.panel.w - 48, 28)))
  if ui.scroll == nil:
    ui.scroll = FrameState()
  var selected = -1
  for index, entry in entries:
    if entry.playable and entry.path == ui.selectedPath:
      selected = index
      break
  if selected < 0:
    ui.selectedPath = ""
  let direction =
    if window.buttonPressed[KeyDown]: 1
    elif window.buttonPressed[KeyUp]: -1
    else: 0
  if direction != 0:
    let next = ui.chooseReplay(entries, direction)
    if next >= 0:
      selected = next
      let top = next.float32 * ReplayRowHeight
      ui.scroll.scrollPos.y = clamp(ui.scroll.scrollPos.y,
        top + ReplayRowHeight - layout.rows.h, top)
      playSound(SelectSound)
  sk.frameScrollbars(window, ui.scroll, layout.rows,
    vec2(layout.rows.w, entries.len.float32 * ReplayRowHeight), vec2(1))
  sk.pushClipRect(rect(layout.rows.xy, vec2(rowWidth, layout.rows.h)))
  for index, entry in entries:
    let
      at = layout.rows.xy + vec2(0,
        index.float32 * ReplayRowHeight - ui.scroll.scrollPos.y)
      size = vec2(rowWidth, ReplayRowHeight - 8)
      labelWidth = rowWidth - 188
      area = rect(at, vec2(labelWidth + 20, size.y))
    if at.y + size.y <= layout.rows.y or at.y >= layout.rows.y + layout.rows.h:
      continue
    let hit = sk.interact(area, entry.playable)
    if hit.isReleased(window):
      ui.selectedPath = entry.path
      selected = index
    if index == selected or hit in {Hovered, Pressed, Held, Released}:
      sk.drawRect(at, size, amethystTint(AmethystEdge,
        if index == selected: 0.14'f32 else: 0.07'f32))
    if index == selected:
      sk.drawRect(at + vec2(0, 8), vec2(3, size.y - 16), AmethystEdge)
    sk.drawRect(at + vec2(0, size.y), vec2(rowWidth, 1),
      amethystTint(AmethystEdge, 0.2))
    sk.drawAmethystLabel(entry.name, rect(at + vec2(16, 4), vec2(labelWidth, 28)),
      font = "AmethystAction", textScale = 0.56,
      color = if entry.playable: AmethystIvory else: AmethystMuted,
      align = LeftAlign)
    sk.replayLabel(entry.replayDetails(1, ReplayActionCount),
      rect(at + vec2(16, 34), vec2(labelWidth, 24)))
    sk.replayLabel(if entry.playable: "Ready to watch" else: entry.problem,
      rect(at + vec2(16, 62), vec2(labelWidth, 24)),
      if entry.playable: AmethystEdge else: AmethystCopper)
    if sk.replayButton(window, rect(at + vec2(rowWidth - 144, 26), vec2(128, 48)),
        "Watch", entry.playable):
      result = ReplayBrowserResult(action: PlayReplay, path: entry.path)
  if entries.len == 0:
    sk.drawAmethystLabel("No saved replays yet.",
      rect(layout.rows.xy + vec2(20, 38), vec2(rowWidth - 40, 40)),
      textScale = 0.65, align = LeftAlign)
    sk.replayLabel("Save a replay from the Battle Menu, or import a replay file.",
      rect(layout.rows.xy + vec2(20, 88), vec2(rowWidth - 40, 32)))
  sk.popClipRect()
  if selected >= 0 and window.buttonPressed[KeyEnter]:
    result = ReplayBrowserResult(action: PlayReplay, path: entries[selected].path)
  let
    navigation = sk.navigationLayout(window)
    messageLeft = max(layout.panel.x,
      navigation.back.x + navigation.back.w + 24 * navigation.unit)
  sk.replayLabel(if message.len > 0: message else: folder,
    rect(messageLeft, navigation.back.y,
      max(1'f32, layout.panel.x + layout.panel.w - messageLeft),
      navigation.back.h),
    if message.len > 0: AmethystIvory else: AmethystMuted)

proc drawReplayBrowser*(
  sk: Silky, window: Window, browser: var ReplayBrowserState
): ReplayBrowserResult =
  sk.drawReplayBrowser(window, browser.ui, browser.entries, browser.folder,
    browser.message)
