## Presentation only: read live bindings, never cache or change input semantics.
import content, shortcuts
import chroma, pixie, silky, vmath
import polyworld/[chrome, gameuis]

proc shortcutAction*(kind: BuildingKind): ShortcutAction =
  ## Maps a buildable structure to its contextual command.
  doAssert kind <= BuildableHigh
  ShortcutAction(BuildTownHallShortcut.ord + kind.ord)

proc shortcutAction*(kind: UnitKind): ShortcutAction =
  ## Maps a trainable unit to its contextual command.
  ShortcutAction(TrainPeonShortcut.ord + kind.ord)

proc commandKeyLabel*(bindings: ShortcutBindings, action: ShortcutAction,
    armed = false): string =
  ## Shows the command's own binding independently of its menu opener.
  if bindings[action].len == 1: bindings[action] else: "?"

proc shortcutRouteLabel*(bindings: ShortcutBindings,
    action: ShortcutAction): string =
  ## Includes the opener only for commands that require the Build menu.
  if bindings[action].len != 1: return "Unbound"
  if action in BuildMenuActions:
    bindings[BuildMenuShortcut] & " " & bindings[action]
  else:
    bindings[action]

proc commandKeyPanel*(slot: GameUiPanel, training: bool): GameUiPanel =
  ## Build costs are at the bottom; training costs at the top and queue at right.
  const Side = 18.0'f
  GameUiPanel(
    origin: slot.origin + vec2(2, if training: slot.size.y - Side - 2 else: 2),
    size: vec2(Side))

proc drawCommandKey*(sk: Silky, panel: GameUiPanel, label: string) =
  ## Centers single keys in a square and gives named bindings room to fit.
  var
    size = panel.size
    caption = label
  let font = if label.len == 1: "Hud" else: "Small"
  if label.len > 1:
    size.x = clamp(sk.getTextSize(font, label).x + 4, size.x, size.x * 2)
    caption = sk.fittedLabel(label, size.x - 2, font)
  sk.drawRect(panel.origin, size, rgbx(18, 20, 25, 255))
  sk.drawLabel(caption, panel.origin, size, rgbx(245, 247, 250, 255),
    font, CenterAlign)
