## Shared multiplayer header anchors: navigation changes, Settings does not.
import bumpy, pixie, silky, vmath, windy
import amethyst, frontendassets, navigation
export navigation

const MultiplayerSteps* = ["Find a room", "Lobby"]

proc multiplayerGearRect*(view: Vec2): Rect =
  navigationLayout(view).gear

proc drawMultiplayerGear*(sk: Silky, window: Window, view: Vec2,
    enabled = true): bool =
  sk.drawSettingsGear(window, enabled)

proc drawMultiplayerStatus*(sk: Silky, view: Vec2, connected: bool,
    connecting = false) =
  let area = rect(view.x - 550, if view.x < 1800: 158 else: 76, 350, 64)
  sk.drawPill(rect(area.x, area.y + 21, 22, 22),
    if connected: rgbx(83, 219, 109, 255)
    elif connecting: AmethystCopper else: AmethystMuted)
  sk.drawAmethystLabel(if connected: "Connected" elif connecting: "Connecting..." else: "Offline",
    rect(area.xy + vec2(40, 0), area.wh - vec2(40, 0)),
    font = "AmethystInput", align = LeftAlign)
