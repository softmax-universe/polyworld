## Live selection presentation; never caches cargo or reads player stockpiles.
import attackorders, content, sim, symbols
import chroma, pixie, silky, vmath
import polyworld/[chrome, gameuis]

const HoldFireIcon* = "lvd_hold_fire"

proc hallDefeatWarning*(world: World, playerSlot: int32): string =
  ## The local seat alone sees the authoritative, tick-based grace period.
  if world == nil or playerSlot <= 0 or playerSlot > world.players.len: return
  let player = playerSlot - 1
  for b in world.buildings:
    if b.owner == player and b.kind == TownHallBuilding and b.hp > 0 and
        b.state != BuildingDying: return
  let ticks = world.hallDefeatTicksRemaining(player)
  if ticks > 0:
    result = "No Town Hall — defeat in " & $((ticks + TickRate - 1) div TickRate) & "s"

proc drawCommandBorder*(sk: Silky, slot: GameUiPanel, ready: bool) =
  ## Uses the action card border to signal when a command is available.
  let edge = if ready: rgbx(255, 219, 117, 255)
    else: rgbx(54, 60, 70, 255)
  let thickness = if ready: 2'f32 else: 1'f32
  sk.drawRect(slot.origin, vec2(slot.size.x, thickness), edge)
  sk.drawRect(slot.origin, vec2(thickness, slot.size.y), edge)
  sk.drawRect(slot.origin + vec2(0, slot.size.y - thickness),
    vec2(slot.size.x, thickness), edge)
  sk.drawRect(slot.origin + vec2(slot.size.x - thickness, 0),
    vec2(thickness, slot.size.y), edge)

proc drawBuildPortrait*(sk: Silky, slot: GameUiPanel, key: string, ready: bool,
    veilAlpha = 200'u8, iconSize = 64'f32) =
  ## Preserve the authored colors when available. Fade the entire unavailable
  ## well, not just the sprite: the dark atlas art otherwise disappears into
  ## equally bright chrome. Silky uses premultiplied GL_ONE blending, so the
  ## neutral veil's RGB must already be premultiplied (not RGB 255 + low alpha).
  sk.drawWellImage(slot, key,
    iconSize = min(iconSize, min(slot.size.x, slot.size.y)))
  if not ready:
    sk.drawRect(slot.origin, slot.size, rgbx(3, 4, 5, veilAlpha))
  sk.drawCommandBorder(slot, ready)

proc drawStancePortrait*(sk: Silky, slot: GameUiPanel, icon, status: string,
    stance: SelectedStance) =
  ## Gives the stance glyph and its readable status separate space on the card.
  sk.drawSlot(slot)
  sk.drawCommandBorder(slot, true)
  let
    iconSize = 36'f32
    iconOpacity = case stance
      of StanceOff: 64'u8
      of StanceMixed: 153'u8
      of StanceOn: 255'u8
    badgeSize = vec2(34, 16)
    badgeOrigin = slot.origin + vec2(slot.size.x - badgeSize.x - 2, 2)
    badgeColor = case stance
      of StanceOff: rgbx(192, 198, 208, 255)
      of StanceMixed: rgbx(229, 204, 150, 255)
      of StanceOn: rgbx(178, 220, 175, 255)
  sk.drawSprite(icon, slot.origin + vec2((slot.size.x - iconSize) / 2, 13),
    vec2(iconSize), rgba(255, 255, 255, iconOpacity).rgbx)
  sk.drawRect(badgeOrigin, badgeSize, badgeColor)
  sk.drawLabel(status, badgeOrigin, badgeSize, rgbx(0, 0, 0, 255), "Small",
    CenterAlign)

proc drawTrainingCount*(sk: Silky, slot: GameUiPanel, queueCount: int) =
  ## Keeps queued work prominent even when the purchase button is disabled.
  if queueCount <= 0: return
  let
    badgeSize = vec2(24, 18)
    origin = slot.origin + slot.size - badgeSize - vec2(2)
  sk.drawRect(origin, badgeSize, rgbx(255, 219, 117, 255))
  sk.drawLabel($queueCount, origin, badgeSize, rgbx(18, 20, 25, 255),
    if queueCount < 100: "Bold" else: "Small", CenterAlign)

proc drawTrainPortrait*(sk: Silky, slot: GameUiPanel, key: string,
    tint: ColorRGBX, ready: bool, queueCount: int, modelPortrait = false,
    portraitTopPadding = 0'f32) =
  ## Frames full-color models with grass and preserves faction colors for symbols.
  sk.drawSlot(slot)
  let inner = slot.inset(2)
  let
    padding = vec2(0, portraitTopPadding)
    artSize = inner.size - padding
    side = min(artSize.x, artSize.y)
    iconSize = if modelPortrait: side else: min(64'f, side)
  if modelPortrait:
    sk.drawSprite(GrassPortraitKey, inner.origin, inner.size)
  else:
    sk.drawRect(inner.origin, inner.size, tint)
  sk.drawSprite(key, inner.origin + padding + (artSize - vec2(iconSize)) * 0.5'f32,
    vec2(iconSize), rgbx(255, 255, 255, 255))
  if not ready:
    sk.drawRect(inner.origin, inner.size,
      rgbx(3, 4, 5, if modelPortrait: 116 else: 170))
  sk.drawTrainingCount(slot, queueCount)

proc drawTrainingFunding*(sk: Silky, slot: GameUiPanel,
    funding: TrainingFunding, repeating: bool) =
  ## A blue stripe marks an unfunded slot, including a blocked front slot.
  if funding == TrainingWaiting:
    let waiting = rgbx(119, 189, 240, 255)
    sk.drawRect(slot.origin + vec2(2), vec2(slot.size.x - 4, 2), waiting)
    if slot.size.x >= 42:
      let
        size = vec2(slot.size.x - 4, 14)
        at = slot.origin + vec2(2, slot.size.y - size.y - 2)
      sk.drawRect(at, size, rgbx(13, 22, 35, 255))
      sk.drawLabel("Unpaid", at, size, waiting, "Small", CenterAlign)
  if repeating:
    let
      side = min(14'f32, slot.size.x * 0.45'f32)
      at = slot.origin + vec2(slot.size.x - side - 2, 4)
    sk.drawRect(at, vec2(side), rgbx(13, 22, 35, 255))
    let icon = if side == 14: "loop.14" else: "loop"
    sk.drawSprite(icon, at, vec2(side), rgbx(161, 225, 179, 255))

proc drawTrainingFoodWait*(sk: Silky, slot: GameUiPanel) =
  ## Marks a completed trainee that needs more food to spawn.
  let
    size = vec2(slot.size.x - 4, 14)
    at = slot.origin + vec2(2, slot.size.y - size.y - 2)
    warning = rgbx(247, 207, 145, 255)
  sk.drawRect(at, size, rgbx(48, 34, 23, 255))
  if slot.size.x < 34:
    let side = min(size.x, size.y)
    sk.drawSprite("food", at + (size - vec2(side)) * 0.5'f, vec2(side))
  else:
    const FullLabel = "Needs food"
    let label = if sk.getTextSize("Small", FullLabel).x <= size.x: FullLabel
      else: "Food"
    sk.drawLabel(label, at, size, warning, "Small", CenterAlign)

proc drawTrainCosts*(sk: Silky, slot: GameUiPanel, gold, wood: int32) =
  ## Unit costs occupy the upper two rows, leaving the lower-right count clear.
  ## Caller keeps the original full-slot hover test and tooltip anchor.
  let origin = slot.origin + vec2(4)
  sk.drawRect(origin, vec2(slot.size.x - 8, 40), rgbx(12, 14, 20, 240))
  for i, value in [gold, wood]:
    let row = origin + vec2(2, i.float32 * 19)
    sk.drawSprite(if i == 0: "gold" else: "wood", row + vec2(0, 2),
      vec2(16))
    sk.drawLabel($value, row + vec2(16, 0), vec2(slot.size.x - 28, 19),
      if i == 0: rgbx(232, 196, 86, 255) else: rgbx(196, 168, 120, 255),
      "Small", RightAlign)

proc trainingQueueCount*(world: World, player, producerId: int32,
    kind: UnitKind): int =
  ## Match the train action's primary producer, never aggregate other selections.
  ## Slot zero is the active unit; already spawned units are not in this queue.
  let index = world.buildingIndex(producerId)
  if index < 0: return 0
  let structure = world.buildings[index]
  if structure.owner != player or structure.owner < 0 or
      structure.state != BuildingComplete or structure.hp <= 0 or
      unitOf(player, kind).trainedAt != structure.kind:
    return 0
  for slot in 0 ..< min(structure.queueLength.int, structure.queue.len):
    if structure.queue[slot] == uint8(kind.ord + 1): inc result

proc cargoLabel*(unit: Unit): string =
  ## Only the portrait worker's actual carried resources, including empty.
  if unit == nil or unit.kind != PeonUnit: return ""
  if unit.carryGold > 0:
    result = "GOLD " & $unit.carryGold
  if unit.carryWood > 0:
    if result.len > 0: result.add " / "
    result.add "WOOD " & $unit.carryWood
  if result.len == 0: result = "CARGO: EMPTY"

proc manaLabel*(unit: Unit): string =
  ## Shows the selected caster's pool rather than a summed group resource.
  if unit == nil or unit.kind notin {ClericUnit, MageUnit} or unit.hp <= 0 or
      unit.state == UnitDying: return ""
  "MANA " & $unit.mana & "/" & $CasterMaxMana

proc drawClericMana*(sk: Silky, panel: GameUiPanel, cleric: Unit) =
  ## Draws the shared mana panel for either caster role.
  let label = cleric.manaLabel
  if label.len == 0: return
  sk.drawLabel("PORTRAIT CASTER", panel.origin, vec2(panel.size.x, 20),
    rgbx(166, 174, 190, 255), "Small")
  sk.drawValueBar(panel.origin + vec2(0, 23), vec2(panel.size.x, 23),
    cleric.mana.float32, CasterMaxMana.float32, rgbx(90, 140, 240, 255), label)

proc drawWorkerCargo*(sk: Silky, panel: GameUiPanel, worker: Unit) =
  ## This caption explicitly refers to the large portrait, not the group.
  let label = worker.cargoLabel
  if label.len == 0: return
  sk.drawLabel("PORTRAIT WORKER", panel.origin, vec2(panel.size.x, 20),
    rgbx(166, 174, 190, 255), "Small")
  sk.drawLabel(label, panel.origin + vec2(0, 23), vec2(panel.size.x, 26),
    if worker.carryGold > 0: rgbx(255, 220, 105, 255)
    elif worker.carryWood > 0: rgbx(230, 202, 151, 255)
    else: rgbx(185, 193, 204, 255), "Small")
