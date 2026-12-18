import
  pixie, silky, vmath, windy,
  polyworld/[inputs, chrome, configs, gameuis, sounds],
  assets, content, controls, draftcatalog, game, layouts, presets, sim

const
  Gold = rgbx(248, 199, 85, 255)
  Muted = rgbx(163, 175, 192, 255)
  White = rgbx(241, 244, 250, 255)
  CardFill = rgbx(24, 36, 49, 255)
  CardHover = rgbx(35, 49, 64, 255)
  GroupColors = [rgbx(237, 157, 118, 255), rgbx(136, 213, 162, 255),
    rgbx(162, 185, 252, 255)]

type DraftCardState = enum
  PickedCard, WaitingCard, ReadyCard, SelectedCard

var selectedClass = -1'i32

proc playerName(index: int): string =
  ## Uses the match roster's display name for every draft participant.
  run.config.players[index].displayName(index)

proc teamColor(team: Team): ColorRGBX =
  ## Shares the arena's warm red and cool blue team accents.
  if team == RedTeam: rgbx(231, 104, 95, 255)
  else: rgbx(110, 174, 247, 255)

proc drawDraft*(sk: Silky, window: Window, size: Vec2, playing: bool) =
  ## Presents portrait choices and locks in the active human player's hero.
  let
    pointerBlocked = mouseOverDebugMenu(sk.mousePos)
    scale = draftScale(size)
    draftSize = size / scale
    mousePos = sk.mousePos
    mouseDelta = sk.mouseDelta
    clipRect = sk.clipRect
    layer = sk.drawer.currentLayer
    firstVertex = sk.vertexMark()
  sk.mousePos /= scale
  sk.mouseDelta /= scale
  sk.pushRawClipRect(rect(clipRect.xy / scale, clipRect.wh / scale))
  defer:
    sk.mousePos = mousePos
    sk.mouseDelta = mouseDelta
    sk.popClipRect()
    # Scale the picker, its text, and its clips together before drawing the HUD.
    for i in firstVertex ..< sk.drawer.layers[layer].len:
      sk.drawer.layers[layer][i].pos *= scale
      sk.drawer.layers[layer][i].clipPos *= scale
      sk.drawer.layers[layer][i].clipSize *= scale
  let
    world = run.world
    layout = draftPanels(draftSize)
    activeId = world.draftHeroId()
    activeIndex = world.heroIndex(activeId)
    active = world.heroes[activeIndex]
    playerIndex = options.playerSlot.int - 1
    ownTurn = playerIndex == activeIndex and not run.replayMode and
      not run.historyPlayback
    canPick = ownTurn and playing
    accent = teamColor(active.team)
    secondsLeft = remainingSeconds(world.draftTicksLeft())
    name = sk.fittedLabel(playerName(activeIndex), 280, "Bold")
    status =
      (if not playing: "Draft paused"
       elif canPick: "Select a hero, then lock in"
       else: name & " is picking") & "  /  " &
      (if active.team == RedTeam: "Red team" else: "Blue team") &
      "  /  Pick " & $(world.draftTurn + 1) & " of " & $world.heroes.len &
      "  /  " & $secondsLeft & "s left"
  sk.drawRect(vec2(0), draftSize, rgbx(12, 21, 30, 255))
  sk.drawLabel(
    if canPick: "YOUR TURN - CHOOSE YOUR HERO"
    else: world.draftMode.draftName() & " / Hero selection",
    layout.title.origin,
    layout.title.size,
    if canPick: Gold else: Muted,
    "H1",
    CenterAlign
  )
  sk.drawLabel(status, layout.status.origin, layout.status.size,
    if canPick: Gold else: accent, "Bold", CenterAlign)
  sk.drawSprite(
    WhiteTileKey,
    layout.deadline.origin,
    layout.deadline.size,
    CardHover,
    radius = 4
  )
  sk.drawSprite(
    WhiteTileKey,
    layout.deadline.origin,
    vec2(layout.deadline.size.x * world.draftTicksLeft().float32 /
      DraftPickTicks.float32, layout.deadline.size.y),
    if canPick or secondsLeft <= 3: Gold else: accent,
    radius = 4
  )
  if not ownTurn or
    (selectedClass >= 0 and not world.heroAvailable(selectedClass)):
      selectedClass = -1
  for group, heading in layout.groups:
    sk.drawLabel(DraftGroupNames[group], heading.origin, heading.size,
      GroupColors[group], "Small")
  for i, class in DraftClasses:
    let
      card = layout.heroes[i]
      available = world.heroAvailable(class.ord.int32)
      hovered = not pointerBlocked and sk.hovered(card)
      state =
        if not available: PickedCard
        elif not canPick: WaitingCard
        elif class.ord == selectedClass: SelectedCard
        else: ReadyCard
      fill =
        case state
        of PickedCard: rgbx(25, 30, 36, 255)
        of WaitingCard: rgbx(22, 29, 37, 255)
        of SelectedCard: rgbx(65, 57, 35, 255)
        of ReadyCard:
          if hovered: rgbx(54, 52, 39, 255)
          else: rgbx(34, 41, 47, 255)
      portraitTint =
        case state
        of PickedCard: rgbx(125, 125, 125, 255)
        of WaitingCard: rgbx(150, 158, 170, 255)
        of ReadyCard, SelectedCard: White
      portraitSize = min(card.size.x - 8, card.size.y - 32)
      portraitOrigin = card.origin + vec2(
        (card.size.x - portraitSize) / 2, card.size.y - 32 - portraitSize
      )
      nameFont = if class.heroSpec.name.len > 16: "Small" else: "Bold"
      label = GameUiPanel(
        origin: card.origin + vec2(4, card.size.y - 32),
        size: vec2(card.size.x - 8, 28)
      )
    sk.hoverSound(card, canPick and available and not pointerBlocked)
    if state in {ReadyCard, SelectedCard}:
      let border = if state == SelectedCard: 4.0'f else: 2.0'f
      sk.drawSprite(WhiteTileKey, card.origin - vec2(border),
        card.size + vec2(border * 2),
        if state == SelectedCard or hovered: Gold
        else: rgbx(196, 157, 70, 255), radius = 6 + border)
    sk.drawSprite(WhiteTileKey, card.origin, card.size, fill, radius = 6)
    sk.drawSprite(
      if available: HeroPortraitKeys[class] else: class.draftedPortraitKey(),
      portraitOrigin,
      vec2(portraitSize),
      portraitTint
    )
    sk.drawLabel(sk.fittedLabel(class.heroSpec.name, label.size.x, nameFont),
      label.origin, label.size,
      if state in {ReadyCard, SelectedCard}: White else: Muted,
      nameFont, CenterAlign)
    if state == SelectedCard:
      let badge = GameUiPanel(
        origin: card.origin + vec2(6), size: vec2(card.size.x - 12, 24)
      )
      sk.drawSprite(WhiteTileKey, badge.origin, badge.size, Gold, radius = 4)
      sk.drawLabel("SELECTED", badge.origin, badge.size,
        rgbx(22, 24, 28, 255), "Small", CenterAlign)
    if not available:
      for index, hero in world.heroes:
        if hero.drafted and hero.class == class and
          (world.draftMode == UniqueDraft or hero.team == active.team):
            let
              badge = GameUiPanel(
                origin: card.origin + vec2(6), size: vec2(card.size.x - 12, 24)
              )
              pickedBy =
                (if hero.team == RedTeam: "Red " else: "Blue ") &
                $(hero.slot + 1) & ": " & playerName(index)
            sk.drawSprite(WhiteTileKey, badge.origin, badge.size,
              rgbx(12, 18, 25, 230), radius = 4)
            sk.drawLabel(sk.fittedLabel(pickedBy, badge.size.x - 8, "Small"),
              badge.origin, badge.size, Muted, "Small", CenterAlign)
            break
    if canPick and available and hovered and window.mousePressed(MouseLeft):
      if selectedClass != class.ord.int32:
        playSound(SelectSound)
      selectedClass = class.ord.int32
  let
    enabled = canPick and selectedClass >= 0
    title =
      if not playing: "Draft paused"
      elif selectedClass >= 0: HeroClass(selectedClass).heroSpec.name
      elif canPick: "Select a hero"
      else: name & " is picking"
    detail =
      if selectedClass >= 0: HeroClass(selectedClass).heroSpec.role
      elif not ownTurn: "Available heroes light up when it is your turn."
      else: "A random available hero is picked when time runs out."
    button = layout.confirm
  sk.hoverSound(button, enabled and not pointerBlocked)
  sk.drawLabel(title, layout.selection.origin, layout.selection.size,
    White, "Bold")
  sk.drawLabel(detail, layout.role.origin, layout.role.size, Muted, "Small")
  sk.drawSprite(
    WhiteTileKey,
    button.origin,
    button.size,
    if enabled: Gold else: CardFill,
    radius = 6
  )
  sk.drawLabel(if not playing: "DRAFT PAUSED"
    elif canPick: "LOCK IN HERO" else: "WAITING FOR PICK",
    button.origin, button.size,
    if enabled: rgbx(22, 24, 28, 255) else: Muted, "Bold", CenterAlign)
  if enabled and not pointerBlocked and sk.hovered(button) and
    window.mousePressed(MouseLeft):
      queueDraft(activeId, selectedClass)
      playSound(ReadySound)
      selectedClass = -1
