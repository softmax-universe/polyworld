## CaC's replay bar uses the same material as its other panels and controls.
import bumpy, pixie, silky, vmath
import polyworld/[chrome, gameuis, player]
import amethyst

proc replayTransportStyle*(): TransportStyle =
  result.glyphColor = AmethystIvory
  result.activeColor = AmethystEdge
  result.dimColor = AmethystMuted
  result.textColor = AmethystMuted
  result.font = "AmethystHelper"
  result.background = proc(sk: Silky, panel: GameUiPanel) =
    sk.drawAmethystHintPanel(rect(panel.origin, panel.size))
  result.control = proc(sk: Silky, panel: GameUiPanel, active: bool) =
    let area = rect(panel.origin + vec2(4), panel.size - vec2(8))
    sk.drawAmethystIconPlate(area, hovered = panel.contains(sk.mousePos),
      focused = active)
  result.timeline = proc(sk: Silky, panel: GameUiPanel,
      value, maximum: float32, recorded: bool) =
    let
      height = if recorded: 4'f32 else: 8'f32
      at = panel.origin + vec2(0, (panel.size.y - height) * 0.5'f32)
      size = vec2(panel.size.x, height)
      fraction = clamp(value / max(maximum, 1), 0, 1)
    if size.x <= 0:
      return
    sk.draw9Patch("amethyst/settings/slider-track", 3, 6, 3, 6, at, size)
    if fraction > 0:
      sk.draw9Patch("amethyst/settings/slider-fill", 3, 6, 3, 6,
        at, vec2(max(3'f32, size.x * fraction), height))
    if not recorded:
      sk.drawSprite("amethyst/settings/replay-thumb",
        at + vec2(size.x * fraction - 10, height * 0.5'f32 - 10), vec2(20))
