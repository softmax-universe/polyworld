## Light vs Dark Silky HUD.

import polyworld/gameviews
when not defined(embedViewer):
  import cogentpanels
import
  std/[math, strformat, strutils, monotimes, unicode, tables],
  chroma, pixie, silky, vmath, windy,
  polyworld/[stats, metrics, actioncam, chrome, configs, gameuis, inputs, pathing, player, rtscameras,
    stackpanels, networks, rooms, roomclients, sounds, lobbies],
  assets, content, sim, game, controls, layouts, symbols, maps, factions, tooltips, multiplayer,
  replays,
  hudpresentation, researchpresentation, rendervisibility,
  shortcutsettings, shortcutpresentation, teamlooks, controlgroups,
  buildingprogress,
  mappings, pingpresentation, attackalerts, resultsactions, targetfeedback,
  trainingportraits,
  unitselection, attackorders
import humancommunication as communications
import std/json
when not defined(embedViewer):
  import cogentchat, cogentcontexts

const
  ResourceColors = [
    rgbx(232, 196, 86, 255),
    rgbx(196, 168, 120, 255),
    rgbx(160, 200, 160, 255)
  ]
  ## Icons draw at power-of-two sizes so the 128 and 256 px source art
  ## lands on exact mip levels and stays crisp.
  IconTiny = 16.0'f32
  IconLarge = 128.0'f32
  WellPad = 4.0'f32
  IconTint = rgbx(245, 230, 190, 255)
  ViewIcons = ["previous_frame", "next_frame"]
  ResourceIcons = ["gold", "wood", "food"]
  SelectionIcon = 48.0'f32
  GridBarH = 12.0'f32
  NeutralHealthColor = rgbx(180, 185, 192, 255)
  CostFill = rgbx(12, 14, 20, 200)

type
  HudBuildMenuUpdate* = enum
    KeepBuildMenu, OpenBuildMenu, CloseBuildMenu

  ProductionQueueTarget = object
    panel: GameUiPanel
    buildingId, ticket: int32
    research: bool

var
  commandHover: TooltipHover
  tooltipShortcuts = DefaultShortcuts
  hudControlGroups*: ControlGroups
  hudControlGroupRequest* = -1
  hudBuildMenuRequest*: HudBuildMenuUpdate
  trainingQueueWorld: World
  productionQueueTargets: seq[ProductionQueueTarget]
  trainingCards: seq[tuple[panel: GameUiPanel, kind: UnitKind]]
  researchCards: seq[tuple[panel: GameUiPanel, kind: ResearchKind]]
  commandCardProducers: seq[int32]
  productionScrollRows: float32
  productionScrollSelection: seq[int32]
  hudNetwork*: NetworkMatch
    ## Set for the lifetime of the current graphical network match.
  hudResultsNetwork*: NetworkMatch
    ## Retains the lobby context while watching a completed network recording.
  hudCanRematch*: bool

type
  SpectatorScoreEntry* = object
    player*: int32
    name*: string
    color*: ColorRGBX
    gold*, wood*, foodUsed*, foodCap*, kills*, deaths*: int

  HudChrome = object
    layout: GameUiLayout
    score: GameUiPanel
    resources: GameUiPanel
    minimap: GameUiPanel
    selection: GameUiPanel
    build: GameUiPanel

var
  buildingPortraitKeys: array[FactionFiles.len, array[BuildingKind, string]]

for player in 0 ..< FactionFiles.len:
  for kind in BuildingKind:
    if kind == GoldMineBuilding:
      buildingPortraitKeys[player][kind] = "lvd_b_mine"
    else:
      buildingPortraitKeys[player][kind] =
        "lvd_b" & $player & "_" & $kind.ord

proc towerUpgradeProducerVisible(world: World, player, producer: int32): bool =
  ## A stale tooltip cannot outlive the selected tower's upgrade choices.
  if world == nil: return false
  let building = world.productionSite(producer)
  building.id != NoEntity and building.owner == player and building.hp > 0 and
    building.kind == TowerBuilding and building.state != BuildingDying and
    building.towerUpgrade == NoTowerUpgrade

proc resetHudTooltips*() =
  ## Menus, pause/focus and match lifecycles explicitly retire the global dwell.
  commandHover.clearTooltip()

proc hudTooltipContains*(mouse: Vec2): bool =
  # Input polling can precede drawUi: reject dead/removed research producers
  # before letting a stale previous-frame panel capture world input.
  if commandHover.target.kind == ResearchCommandTooltip:
    let target = commandHover.target
    if run == nil or run.world == nil or
        target.research notin run.world.researchKinds(target.player, target.producer):
      resetHudTooltips()
  elif commandHover.target.kind == TowerUpgradeCommandTooltip:
    let target = commandHover.target
    if run == nil or not towerUpgradeProducerVisible(run.world,
        target.player, target.producer):
      resetHudTooltips()
  commandHover.tooltipContains(mouse)

proc buildingPortraitSlotKey*(slot: int32, kind: BuildingKind): string =
  ## Names one of the eight seat-indexed appearance slots packed into the atlas.
  buildingPortraitKeys[appearanceSlot(slot)][kind]

proc portraitSlot(player: int32): int32 =
  if player >= FactionFiles.len and run != nil and run.world != nil:
    run.world.diplomacy.settings.appearanceSlot(player).int32
  else:
    player

proc buildingPortraitKey*(player: int32, kind: BuildingKind): string =
  ## Selects the owner's faction portrait.
  buildingPortraitSlotKey(portraitSlot(player), kind)

proc towerUpgradeIcon(player: int32, kind: TowerUpgrade): string =
  ## Selects the armed tower portrait in the owning faction's colors.
  towerUpgradePortraitSlotKey(portraitSlot(player), kind)

proc structurePortraitKey(structure: Building): string =
  ## Displays the finished weapon on an upgraded tower's selection portrait.
  if structure.kind == TowerBuilding and structure.towerUpgrade != NoTowerUpgrade:
    towerUpgradeIcon(structure.owner, structure.towerUpgrade)
  else:
    buildingPortraitKey(max(structure.owner, 0), structure.kind)

proc drawPortrait(
    sk: Silky,
    well: GameUiPanel,
    key: string,
    iconSize: float32,
    color = rgbx(255, 255, 255, 255)
) =
  ## Draws a profile sprite at a fixed size centered in a well.
  sk.drawWellImage(well, key, color, iconSize = iconSize)

proc drawProductionProgress(sk: Silky, well: GameUiPanel,
    remaining, total: int32, color = rgbx(238, 216, 120, 255)) =
  ## Active production fills a top-edge bar using authoritative tick counts.
  let
    origin = well.origin + vec2(1)
    size = vec2(well.size.x - 2, 4)
    progress = if total > 0:
      clamp(1'f32 - remaining.float32 / total.float32, 0'f32, 1'f32)
      else: 0'f32
  sk.drawRect(origin, size, rgbx(42, 44, 49, 255))
  sk.drawRect(origin, vec2(size.x * progress, size.y), color)

proc commandPlayer(viewMode: int32): int32 =
  ## Returns the side whose build and train locks the HUD should show.
  if options.playerSlot > 0 and not run.replayMode:
    options.playerSlot - 1
  elif viewMode > 0:
    viewMode - 1
  else:
    LightPlayer

proc spectatorScoresVisible*(): bool =
  ## Only observers and file replays may display the battlefield scoreboard.
  if run == nil or run.world == nil:
    return false
  if run.replayMode:
    return true
  if options.playerSlot > 0:
    return false
  if hudNetwork != nil and hudNetwork.client != nil and
      hudNetwork.humanPlayerFor(hudNetwork.client.participant) >= 0:
    return false
  true

proc savedControlGroupSlots*(): seq[int] =
  ## Lists nonempty local groups in number-row order for the active player.
  if run == nil or options.playerSlot <= 0 or run.replayMode or
      run.historyPlayback:
    return
  for slot, members in hudControlGroups:
    if members.len > 0:
      result.add slot

proc placeChrome(layout: GameUiLayout): HudChrome =
  ## Places every textured HUD panel in one layout space.
  result.layout = layout
  if spectatorScoresVisible():
    result.score = layout.spectatorScoreLayout(run.world.players.len).panel
  result.resources = layout.resourcePanel()
  result.minimap = layout.panel(GameUiRegion.TopRight, PanelMinimap)
  result.selection = layout.panel(
    GameUiRegion.BottomLeft,
    PanelSelection
  )
  result.build = layout.buildCommandPanel(savedControlGroupSlots().len > 0)

proc playbackControlsVisible*(): bool =
  ## Match ownership, not recorded history, determines the viewer HUD.
  if run == nil: return false
  if hudNetwork != nil and hudNetwork.client != nil:
    return showPlaybackControls(run.replayMode, options.playerSlot,
      hudNetwork.client.participant, hudNetwork.client.snapshot.seats)
  showPlaybackControls(run.replayMode, options.playerSlot)

proc currentLayout*(window: Window): GameUiLayout =
  ## Returns the nine-region HUD layout in Silky layout space.
  initGameUiLayout(
    vec2(window.viewSize.x.float32, window.viewSize.y.float32) /
      gameUiScale(window),
    if playbackControlsVisible(): TransportHeight else: 0.0'f32
  )

var statsState: StatsState
var spectatorScoreScroll: float32
var buildingTabHeld*: bool
var resultsDismissed*: bool
var replayLoopCountdown*: float32

proc statsTabHeld*(window: Window): bool =
  window.tabHeld and not buildingTabHeld

proc resetResultsDismissed*() =
  resultsDismissed = false

proc resetMatchStats*() =
  ## Starts each match and replay with a fresh results overlay.
  statsState = StatsState()
  spectatorScoreScroll = 0
  productionScrollRows = 0
  productionScrollSelection.setLen(0)
  resultsDismissed = false
  replayLoopCountdown = 0

proc matchResultsVisible*(): bool =
  ## Read the displayed world, including tick-limited and relay-ended matches.
  if run == nil or run.world == nil: return false
  run.world.over or (run.maximumTicks > 0 and run.world.tick >= run.maximumTicks) or
    (hudNetwork != nil and hudNetwork.client != nil and
      hudNetwork.client.snapshot.phase in {rooms.Ended, rooms.Desynced})

proc syncResultsDismissed*() =
  ## Clears manual dismissal once playback leaves the ended state.
  if not matchResultsVisible():
    resultsDismissed = false

proc resultsDialogVisible*(): bool =
  ## True when the end-of-match/replay winning dialog should auto-open.
  matchResultsVisible() and not (run != nil and run.replayMode and resultsDismissed)

proc fullStatsVisible*(): bool =
  ## Live human seats see the roster; spectators, replays and results see stats.
  if run == nil or run.world == nil:
    return false
  matchResultsVisible() or spectatorScoresVisible()

var
  commState: HumanCommunication
  communicationHeld: set[Button]

proc resetHumanCommunication*() =
  commState.reset()
  communicationHeld = {}

proc humanCommunicationTyping*(): bool =
  commState.typing

proc cancelHumanCommunicationInput*() =
  ## Focus loss cancels capture but retains the authoritative conversation.
  discard commState.cancelCommunication()
  communicationHeld = {}
  commState.blockedFrame = true

proc humanCommunicationBlocksGameplay*(): bool =
  commState.blocksGameplay() or communicationHeld != {} or
    (when defined(embedViewer): false else: cogentPanelTyping())

proc finishHumanCommunicationFrame*() =
  ## Clear only AFTER all event-driven and polled gameplay input for this frame.
  commState.finishFrame()

proc humanCommunicationRelease*(button: Button) =
  communicationHeld.excl button

proc observeHumanCommunication*(session: NetworkMatch, packet: RoomMessage) =
  commState.observeHumanPacket(session, packet)

proc humanCommunicationRune*(rune: Rune): bool =
  commState.chatRune(rune)

proc humanCommunicationKey*(button: Button): bool =
  ## Call before shortcuts, pause, chrome and every other gameplay callback.
  if button in {MouseLeft, MouseRight, MouseMiddle}: return false
  if button in communicationHeld: return true # repeated Enter cannot double-send
  if (button == KeyEscape or (button == KeyX and not commState.typing)) and
      commState.cancelCommunication():
    result = true
  elif button == KeyEnter and run != nil and options.playerSlot > 0 and
      not run.replayMode and not run.historyPlayback:
    result = commState.chatEnter(run, options.playerSlot - 1)
  elif commState.typing:
    if button == KeyBackspace: commState.chatBackspace()
    result = true
  elif commState.diplomacyOpen or commState.blockedFrame or communicationHeld != {}:
    result = true
  if result: communicationHeld.incl button

proc currentMetrics(slot: int, complete: bool): MetricRow =
  ## Combines authoritative totals with live or original replay telemetry.
  result = run.metrics.read(slot, run.world.tick, complete)
  if run.historyPlayback:
    result = result.withTelemetry(
      run.history, slot, run.world.tick, complete
    )
  if run.replayMode:
    result = result.withTelemetry(
      run.replayData.metrics, slot, run.world.tick, complete
    )

proc isWinningSlot(slot: int): bool =
  ## True when `slot` is on the winning side of a completed match.
  if not run.world.over or run.world.winner < 0: return false
  if slot.int32 == run.world.winner: return true
  not run.world.diplomacy.settings.enabled and
    run.world.diplomacy.teamFor(slot.int32) ==
      run.world.diplomacy.teamFor(run.world.winner)

proc playerOutcome(slot: int): string =
  ## Labels each commander's outcome so victory and surrender are unambiguous.
  if run.world.players[slot].surrendered: return "SURRENDERED"
  if run.world.players[slot].defeated: return "DEFEATED"
  if not run.world.over: return ""
  if run.world.winner < 0: return "DRAW"
  if isWinningSlot(slot): return "WINNER"
  "DEFEATED"

proc currentStats*(
  teamColors: openArray[ColorRGBX] = []
): StatsTable =
  ## Supplies public identities and includes telemetry only for permitted views.
  let full = fullStatsVisible()
  if full:
    run.sampleMetrics()
  result = StatsTable(kind: RtsStats, tick: run.world.tick,
    complete: run.world.over, winner: int(run.world.winner))
  for slot in 0 ..< run.world.players.len:
    result.rows.add StatsRow(
      slot: slot,
      name: run.config.players[slot].displayName(slot),
      subtitle:
        if not run.world.diplomacy.settings.enabled:
          run.world.diplomacy.settings.teamLabel(slot.int32)
        else: "COMMANDER",
      outcome: (if full: playerOutcome(slot) else: ""),
      portrait: unitSymbolKey(PeonUnit),
      portraitTint:
        if slot < teamColors.len: teamColors[slot]
        else: rgbx(255, 255, 255, 255),
      team:
        if run.world.diplomacy.settings.enabled: slot
        else: run.world.diplomacy.teamFor(slot.int32).int,
      selected: not run.replayMode and options.playerSlot == slot + 1,
      fallen: full and run.world.players[slot].defeated,
      metrics: (if full: currentMetrics(slot, result.complete)
        else: default(MetricRow))
    )

proc winnerLabel(): string =
  ## Names shared victories by team while preserving independent player names.
  let winner = run.world.winner
  if not run.world.diplomacy.settings.enabled:
    let team = run.world.diplomacy.teamFor(winner)
    var members = 0
    for player in 0 ..< run.world.players.len:
      if run.world.diplomacy.teamFor(player.int32) == team:
        inc members
    if members > 1:
      return run.world.diplomacy.settings.teamLabel(winner)
  run.config.players[winner].displayName(winner.int)

proc matchResultHeadline*(): string =
  ## Only declare a victory/draw when the simulation actually resolved one.
  if run.world.over:
    if run.world.winner < 0: return "Draw"
    return winnerLabel() & " wins"
  if run.maximumTicks > 0 and run.world.tick >= run.maximumTicks:
    if run.replayMode: return "Replay ended"
    return "Time limit reached"
  "Match interrupted"

proc returnToMatchLobby*(network: NetworkMatch): bool =
  ## Back to the main menu locally; network return keeps both room and socket intact.
  ## Only the room owner may request a new lobby revision on the relay.
  if network == nil: return true
  let client = network.client
  if client.snapshot.phase notin {rooms.Ended, Desynced, Lobby}: return false
  if client.participant == client.snapshot.participant and
      client.snapshot.phase in {rooms.Ended, Desynced}:
    client.send(RoomMessage(kind: ReturnLobby))
    client.error = ""
  true

proc currentStatsOptions*(): StatsOptions =
  ## Restricts live human views before exposing scores or statistics controls.
  result.individualPlayers = true
  result.useHudScale = true
  result.suppressHeldTab = buildingTabHeld
  result.rosterOnly = not fullStatsVisible()
  if result.rosterOnly:
    return
  let
    limited = run.world.maximumTicks > 0
    remaining = max(0'i64,
      int64(run.world.maximumTicks) - int64(run.world.tick))
    seconds =
      if limited: (remaining + int64(TickRate) - 1) div int64(TickRate)
      else: max(0'i64, run.world.tick.int64) div TickRate
    minutes = seconds div 60
    remainder = seconds mod 60
  result.statusText = (if limited: "Time remaining: " else: "Elapsed: ") &
    (if minutes < 10: "0" else: "") & $minutes & ":" &
    (if remainder < 10: "0" else: "") & $remainder &
    (if limited: "" else: " (no time limit)")
  for slot in 0 ..< run.world.players.len:
    result.scores.add run.world.score(int32(slot))
  if matchResultsVisible():
    result.footerHeight = 64
    if run.world.over and run.world.winner >= 0:
      result.headline = winnerLabel()
      result.headlineSuffix = " wins"
    else:
      result.headline = matchResultHeadline()
    var surrenderedNames: seq[string]
    for slot in 0 ..< run.world.players.len:
      if run.world.players[slot].surrendered:
        surrenderedNames.add run.config.players[slot].displayName(slot)
    if surrenderedNames.len > 0:
      result.statusText = surrenderedNames.join(", ") & " surrendered  ·  " &
        result.statusText
    if run.replayMode and replayLoopCountdown > 0:
      result.statusText.add "  ·  Looping in " & $int(ceil(replayLoopCountdown)) & "s"

proc resultsLayout*(layout: GameUiLayout, table: StatsTable):
    tuple[viewport: GameUiLayout, headline: GameUiPanel, panel: GameUiPanel] =
  ## Match the shared card's reserved headline and readable scale exactly.
  result.viewport = layout
  let slots = statsLayout(layout, table,
    StatsOptions(headline: "Results", statusText: currentStatsOptions().statusText,
      individualPlayers: true, footerHeight: 64))
  result.headline = slots.headline
  result.panel = slots.panel

proc statsContains(window: Window, mouse: Vec2): bool =
  ## Tests the overlay before allowing input through to the existing HUD.
  if resultsDialogVisible(): return true
  if humanCommunicationBlocksGameplay(): return false
  if not statsState.visible(window.statsTabHeld):
    return false
  statsState.mouseOverStats(window, currentLayout(window),
    currentStats(), mouse, currentStatsOptions())

proc towerUpgradeBlockReason(world: World, player, producer: int32,
    kind: TowerUpgrade, deferred = false): string =
  ## Explain the exact selected building's state, including local reservations.
  let building = world.productionSite(producer)
  if building.id == NoEntity or building.owner != player:
    return "Select your Tower"
  if building.towerUpgradeTicks > 0:
    if building.towerUpgradeTarget == kind:
      return "Upgrade in progress"
    return "Other path in progress"
  if building.towerUpgradeTarget != NoTowerUpgrade:
    if building.towerUpgradeTarget == kind:
      return "Upgrade queued"
    return "Other path queued"
  if building.towerUpgrade != NoTowerUpgrade: return "Already upgraded"
  if deferred:
    if world.canRequestTowerUpgrade(player, producer, kind, deferred = true):
      return ""
    return "Upgrade queued"
  if building.state != BuildingComplete: return "Shift-click to queue"
  if building.researchTicks > 0 or building.queueLength > 0:
    return "Building busy"
  let stats = towerUpgradeStats(kind)
  for required in stats.requires:
    if not world.techMet(player, {required}):
      return "Requires " & tooltipBuildingName(required, player)
  result = world.purchaseResourceReason(player, stats.gold, stats.wood)
  if result.len == 0 and
      not world.canRequestTowerUpgrade(player, producer, kind, deferred = false):
    result = "Unavailable"

proc shortcutBlockReason(world: World, player: int32,
    selected: openArray[int32], action: ShortcutAction): string =
  ## Shares purchase costs and pending budgets between mouse and hotkeys.
  if action notin world.contextualActions(player, selected): return
  if action in TrainPeonShortcut .. TrainSummonShortcut:
    let stats = unitOf(player, UnitKind(action.ord - TrainPeonShortcut.ord))
    result = world.purchaseResourceReason(player, stats.gold, stats.wood)
  elif action.isResearchShortcut:
    let
      kind = action.shortcutResearch
      level = world.researchLevel(player, kind)
    if level < researchMaxLevel(kind):
      let stats = researchStats(kind, level + 1)
      result = world.purchaseResourceReason(player, stats.gold, stats.wood)
  elif action.isTowerUpgradeShortcut:
    let
      kind = action.shortcutTowerUpgrade
      producer = world.selectedTowerUpgradeProducer(player, selected, kind)
    result = world.towerUpgradeBlockReason(player, producer, kind)
  elif action.isSpellShortcut:
    let spell = action.shortcutSpell
    if world.researchLevel(player, spellResearch(spell)) == 0:
      return "Research " & spellName(spell) & " first"
    var cooldown = int32.high
    for id in selected:
      let index = world.unitIndex(id)
      if index < 0: continue
      let unit = world.units[index]
      if unit.owner == player and unit.kind == spellCaster(spell) and
          unit.hp > 0 and unit.state != UnitDying and not unit.state.isInsideBuilding and
          unit.mana >= spellMana(spell):
        cooldown = min(cooldown, world.spellCooldownLeft(unit, spell))
    if cooldown == int32.high:
      result = "Need " & $spellMana(spell) & " mana"
    elif cooldown > 0:
      result = "Ready in " & tooltipSeconds(cooldown)

proc performAudibleShortcut*(world: World, player: int32,
    selected: openArray[int32], action: ShortcutAction, deferred = false): bool =
  ## Gives mouse and keyboard production the same acceptance feedback.
  let
    trains = action in TrainPeonShortcut .. TrainSummonShortcut
    paysLater = (deferred and (action.isResearchShortcut or action.isTowerUpgradeShortcut)) or
      (trains and world.selectedTrainingIsDeferred(player, selected,
        UnitKind(action.ord - TrainPeonShortcut.ord), deferred))
    reason = if paysLater: ""
      else: world.shortcutBlockReason(player, selected, action)
  if reason.len > 0:
    world.setPurchaseFeedback(player, reason)
    playSound(ErrorSound)
    return false
  result = world.performShortcut(player, selected, action, deferred = deferred)
  if not result:
    playSound(ErrorSound)
  elif paysLater or action <= BuildBlacksmithShortcut or action == RepairShortcut or
      action in CatapultActions + StanceActions or
      action.isSpellShortcut:
    playSound(SelectSound)
  elif action == CancelSiteShortcut:
    playSound(CancelSound)
  else:
    playSound(PurchaseSound)

proc hudClicked(window: Window, sk: Silky, panel: GameUiPanel): bool =
  ## Keeps covered HUD controls from receiving an overlay click.
  result = not humanCommunicationBlocksGameplay() and
    not hudTooltipContains(sk.mousePos) and
    not window.statsContains(sk.mousePos) and chrome.clicked(window, sk, panel)

proc clearTrainingQueueTargets*() =
  trainingQueueWorld = nil
  productionQueueTargets.setLen(0)
  trainingCards.setLen(0)
  researchCards.setLen(0)
  commandCardProducers.setLen(0)

proc cancelTrainingAt*(window: Window, mouse: Vec2): bool =
  ## Uses the cards from the displayed frame, before the next sim tick can
  ## finish a job and move the visible slots.
  if run == nil or run.world != trainingQueueWorld or options.playerSlot <= 0 or
      run.replayMode or run.historyPlayback or matchResultsVisible() or
      humanCommunicationBlocksGameplay() or hudTooltipContains(mouse) or
      window.statsContains(mouse) or mouseOverDebugMenu(mouse):
    return false
  let player = options.playerSlot - 1
  for target in productionQueueTargets:
    if target.panel.contains(mouse):
      if target.research:
        queueCancelResearch(player, target.buildingId, target.ticket)
      else:
        queueCancelTraining(player, target.buildingId, target.ticket)
      playSound(CancelSound)
      return true
  for card in trainingCards:
    if card.panel.contains(mouse):
      if run.world.queueSelectedUntrain(player, commandCardProducers, card.kind):
        playSound(CancelSound)
      # The portrait owns the gesture even when its queue is empty.
      return true
  for card in researchCards:
    if card.panel.contains(mouse):
      if run.world.queueSelectedUnresearch(player, commandCardProducers, card.kind):
        playSound(CancelSound)
      return true

proc currentChrome(window: Window): HudChrome =
  ## Places every textured HUD panel for the current window.
  placeChrome(currentLayout(window))

proc mouseOverBuildCommands*(window: Window, mouse: Vec2): bool =
  ## Allows clicks on the submenu without dismissing it before HUD dispatch.
  currentChrome(window).build.contains(mouse)

proc communicationButtonPanel(window: Window): GameUiPanel =
  ## Shares the diplomacy button's drawing and world-input bounds.
  currentLayout(window).diplomacyButtonPanel()

proc diplomacyActionIcon(command: DiplomacyCommand): string =
  ## Gives each negotiation action a matching symbol from the shared art.
  case command
  of DeclareWar: "battle"
  of OfferPeace: "diplomacy"
  of OfferAlliance: "alliance"
  of AcceptOffer: "confirm"
  of DeclineOffer: "cancel"
  of WithdrawOffer, WithdrawWar: "arrow_left"
  of EndAlliance: "hostile"

proc exchangeWithCogent(window: Window) =
  ## Carries what was typed with `/cogent` in the match chat to the panel's
  ## conversation.
  when not defined(embedViewer):
    for aside in commState.asides:
      sayToCogent(aside, lvdCogentContext())
      window.setCogentPanelOpen(true)
  else:
    discard window
  commState.asides.setLen(0)

proc drawHumanCommunication(sk: Silky, window: Window,
    teamColors: openArray[ColorRGBX]) =
  ## Draws chat and negotiations with the same player colors as the world.
  if run == nil:
    return
  commState.syncChatFeed(run)
  window.exchangeWithCogent()
  if matchResultsVisible():
    return
  if run.replayMode or run.historyPlayback:
    discard commState.cancelCommunication()
  let
    layout = currentLayout(window)
    player =
      if run.replayMode or run.historyPlayback:
        -1'i32
      else:
        options.playerSlot - 1
    ink = rgbx(235, 231, 214, 255)
    muted = rgbx(175, 187, 201, 255)
  proc button(label: string, panel: GameUiPanel, enabled = true,
      icon = ""): bool =
    ## Keeps action symbols and their labels inside one clickable button.
    sk.hoverSound(panel, enabled and not statsState.visible(window.statsTabHeld))
    sk.drawRect(panel.origin, panel.size,
      if enabled: rgbx(48, 66, 85, 255) else: rgbx(27, 32, 42, 255))
    let labelInset = if icon.len > 0: 28'f32 else: 5'f32
    if icon.len > 0:
      sk.drawSprite(icon, panel.origin + vec2(6, 6), vec2(IconTiny),
        if enabled: IconTint else: rgbx(110, 115, 125, 160))
    sk.drawLabel(sk.fittedLabel(label, panel.size.x - labelInset - 5, "Small"),
      panel.origin + vec2(labelInset, 0),
      panel.size - vec2(labelInset + 5, 0),
      if enabled: ink else: muted, "Small", CenterAlign)
    # Communication owns keyboard input; typed select aliases cannot click it.
    result = enabled and not window.statsContains(sk.mousePos) and
      window.buttonPressed[MouseLeft] and panel.contains(sk.mousePos)
    if result:
      playSound(ClickSound)
  var pending = 0
  for other in 0'i32 ..< int32(run.world.players.len):
    if player < 0 or other == player: continue
    let relation = run.world.diplomacy.relation(player, other)
    if relation.offer != NoOffer and relation.sender == other: inc pending
  if not run.world.diplomacy.settings.enabled:
    commState.diplomacyOpen = false
  if player >= 0:
    let
      panel = communicationButtonPanel(window)
      enabled = run.world.diplomacy.settings.enabled
      covered = window.statsContains(sk.mousePos) or
        hudTooltipContains(sk.mousePos) or mouseOverDebugMenu(sk.mousePos)
      hovered = not covered and panel.contains(sk.mousePos)
    sk.hoverSound(panel, enabled and not covered)
    sk.drawWellImage(panel, "diplomacy",
      if enabled: IconTint else: rgbx(110, 115, 125, 160),
      selected = enabled and (hovered or commState.diplomacyOpen),
      iconSize = 32)
    if enabled and pending > 0:
      let badge = GameUiPanel(origin: panel.origin + vec2(24, 2),
        size: vec2(22, 20))
      sk.drawRect(badge.origin, badge.size, rgbx(232, 196, 86, 255))
      sk.drawLabel($pending, badge.origin, badge.size,
        rgbx(30, 25, 16, 255), "Small", CenterAlign)
    if hovered and not commState.diplomacyOpen:
      let
        hint = GameUiPanel(origin: panel.origin + vec2(-228, 6),
          size: vec2(220, 36))
        label =
          if not enabled:
            run.world.diplomacy.settings.teamLabel(player) & " / Fixed teams"
          elif pending > 0:
            "Diplomacy (" & $pending & " pending)"
          else:
            "Diplomacy"
      sk.drawPanel(hint)
      sk.drawLabel(label, hint.origin + vec2(8, 0), hint.size - vec2(16, 0),
        ink, "Small", CenterAlign)
    if enabled and hovered and window.buttonPressed[MouseLeft]:
      playSound(ClickSound)
      commState.diplomacyOpen = not commState.diplomacyOpen
      commState.typing = false
      commState.blockedFrame = true
  let feedWidth = min(440'f32, layout.size.x - 24)
  let feedOrigin = vec2(12, 238)
  let shown = min(5, commState.feed.len)
  let inputHeight = if commState.typing: 34 else: 0
  if shown > 0 or commState.typing:
    sk.drawRect(feedOrigin, vec2(feedWidth, float32(shown * 23 + inputHeight)),
      rgbx(12, 16, 23, 235))
  for row in 0 ..< shown:
    let line = commState.feed[commState.feed.len - shown + row]
    sk.drawLabel(sk.fittedLabel(line.name & ": " & line.text, feedWidth - 12, "Small"),
      feedOrigin + vec2(6, float32(row * 23)), vec2(feedWidth - 12, 23),
      (if line.localNotice: rgbx(235,196,95,255) else: ink), "Small")
  if commState.typing:
    let prompt = "> " & commState.draft & "|"
    sk.drawLabel(sk.fittedLabel(prompt, feedWidth - 12, "Small"),
      feedOrigin + vec2(6, float32(shown * 23)), vec2(feedWidth - 12, 30),
      muted, "Small")
  if player < 0 or not commState.diplomacyOpen: return
  let
    width = min(660'f32, layout.size.x - 24)
    rows = max(1, min(6, int((layout.size.y - 148) / 92)))
    height = 100'f32 + float32(rows * 92)
    origin = vec2((layout.size.x - width) / 2, max(12'f32, (layout.size.y - height) / 2))
    total = run.world.players.len - 1
    pages = max(1, (total + rows - 1) div rows)
  commState.diplomacyPage = clamp(commState.diplomacyPage, 0, pages - 1)
  sk.drawRect(origin - vec2(4), vec2(width + 8, height + 8), rgbx(100, 118, 140, 255))
  sk.drawRect(origin, vec2(width, height), rgbx(17, 23, 32, 255))
  sk.drawLabel("DIPLOMACY - peace first, then alliance", origin + vec2(12, 4),
    vec2(width - 100, 34), ink, "Small")
  if button("Close", GameUiPanel(origin: origin + vec2(width - 80, 6), size: vec2(68, 28))):
    discard commState.cancelCommunication()
  var index = 0
  for other in 0'i32 ..< int32(run.world.players.len):
    if other == player: continue
    let ordinal = index
    inc index
    if ordinal div rows != commState.diplomacyPage: continue
    let
      rowOrigin = origin + vec2(12, 44 + float32((ordinal mod rows) * 92))
      textOrigin = rowOrigin + vec2(64, 0)
      textWidth = width - 88
      tint = teamColors[other]
      relation = run.world.diplomacy.relation(player, other)
      choices = run.diplomacyChoices(player, other)
      relationName = case relation.state
        of Neutral: "Peace / neutral"
        of WarPending: "War declared - warning"
        of AtWar: "At war"
        of Allied: "Ally - shared vision"
        of AllianceEnding: "Alliance ending - vision retained"
    sk.drawRect(rowOrigin, vec2(56, 74), tint)
    sk.drawRect(rowOrigin + vec2(2), vec2(52, 56), rgbx(12, 16, 23, 255))
    sk.drawSprite(unitSymbolKey(PeonUnit), rowOrigin + vec2(4, 6),
      vec2(48), tint)
    var label = run.config.players[other].displayName(int(other)) & " - " & relationName
    if run.world.players[other].surrendered: label.add " (surrendered)"
    elif run.world.players[other].defeated: label.add " (defeated)"
    if relation.deadline > 0:
      label.add " (" & $max(0'i32, (relation.deadline - run.world.tick + TickRate - 1) div TickRate) & "s)"
    sk.drawLabel(sk.fittedLabel(label, textWidth, "Small"), textOrigin,
      vec2(textWidth, 22), ink, "Small")
    var offerText = ""
    if relation.offer != NoOffer:
      offerText = (if relation.sender == player: "Outgoing " else: "Incoming ") &
        (if relation.offer == PeaceOffer: "peace offer" else: "alliance offer") &
        " (" & $max(0'i32, (relation.offerDeadline - run.world.tick + TickRate - 1) div TickRate) & "s)"
    sk.drawLabel(sk.fittedLabel(offerText, textWidth, "Small"),
      textOrigin + vec2(0, 22), vec2(textWidth, 20), muted, "Small")
    var actions: seq[tuple[command: DiplomacyCommand, label: string]]
    if relation.offer != NoOffer:
      if relation.sender == player: actions.add (WithdrawOffer, "Withdraw offer")
      else:
        actions.add (AcceptOffer, "Accept")
        actions.add (DeclineOffer, "Decline")
    else:
      case relation.state
      of AtWar, WarPending: actions.add (OfferPeace, "Offer peace")
      of Neutral:
        actions.add (OfferAlliance, "Offer alliance")
        actions.add (DeclareWar, "Declare war")
      of Allied: actions.add (EndAlliance, "End alliance")
      of AllianceEnding: discard
    if relation.state == WarPending and relation.initiator == player:
      actions.add (WithdrawWar, "Withdraw war")
    let actionWidth = min(160'f32,
      (textWidth - 4 * max(0, actions.len - 1).float32) /
        max(1, actions.len).float32)
    for slot, action in actions:
      if button(action.label, GameUiPanel(
          origin: textOrigin + vec2(float32(slot) * (actionWidth + 4), 46),
          size: vec2(actionWidth, 28)), action.command in choices,
          action.command.diplomacyActionIcon()):
        if run.submitHumanDiplomacy(player, other, action.command, relation.offerId):
          commState.status = if run.networked: "Submitted - awaiting authoritative tick" else: "Diplomacy updated"
        else: commState.status = "Relation changed; try again."
        commState.blockedFrame = true
  let footer = origin + vec2(12, height - 40)
  if button("Previous", GameUiPanel(origin: footer, size: vec2(85, 28)), commState.diplomacyPage > 0):
    dec commState.diplomacyPage
  if button("Next", GameUiPanel(origin: footer + vec2(90, 0), size: vec2(65, 28)), commState.diplomacyPage < pages - 1):
    inc commState.diplomacyPage
  sk.drawLabel(sk.fittedLabel(commState.status, width - 190, "Small"),
    footer + vec2(168, 0), vec2(width - 190, 30), muted, "Small")

var embedChrome* = when defined(embedViewer): false else: true

proc mouseOverUi*(window: Window, mouse: Vec2): bool =
  ## Returns whether the pointer is over an anchored game UI panel.
  when defined(embedViewer):
    if not embedChrome:
      return false
  else:
    if window.cogentPanelContains(): return true
  if humanCommunicationBlocksGameplay() or hudTooltipContains(mouse) or
      (options.playerSlot > 0 and not run.replayMode and
        communicationButtonPanel(window).contains(mouse)) or
      window.statsContains(mouse) or mouseOverDebugMenu(mouse):
    return true
  let chrome = currentChrome(window)
  for panel in chrome.layout.controlGroupPanels(savedControlGroupSlots().len):
    if panel.contains(mouse):
      return true
  mouseOverPanels(
    mouse,
    chrome.layout,
    [
      chrome.score,
      chrome.resources,
      chrome.minimap,
      chrome.selection,
      chrome.build
    ]
  )

proc drawControlGroupButtons(sk: Silky, window: Window,
    selected: openArray[int32]): int =
  ## Draws saved group numbers and returns a clicked, selectable group.
  result = -1
  let
    slots = savedControlGroupSlots()
    panels = currentLayout(window).controlGroupPanels(slots.len)
    owner = options.playerSlot - 1
  for index, slot in slots:
    let
      panel = panels[index]
      members = hudControlGroups.recallControlGroup(slot, run.world, owner)
      enabled = members.len > 0
      hovered = panel.contains(sk.mousePos) and
        not humanCommunicationBlocksGameplay() and
        not hudTooltipContains(sk.mousePos) and
        not window.statsContains(sk.mousePos) and
        not mouseOverDebugMenu(sk.mousePos)
    var active = enabled and members.len == selected.len
    for id in members:
      if id notin selected:
        active = false
    sk.drawRect(panel.origin, panel.size,
      if active: rgbx(92, 70, 25, 240)
      elif hovered and enabled: rgbx(51, 55, 66, 240)
      else: rgbx(19, 22, 28, 235))
    sk.drawFrame(panel)
    sk.drawLabel(controlGroupLabel(slot), panel.origin, panel.size,
      if not enabled: rgbx(110, 115, 125, 180)
      elif active: rgbx(255, 220, 130, 255)
      else: rgbx(240, 240, 245, 255), "Bold", CenterAlign)
    sk.hoverSound(panel, enabled and hovered)
    if enabled and hovered and window.hudClicked(sk, panel):
      result = slot

proc clockHour*(): float32 =
  ## The accelerated spectator clock in hours, 0 ..< 24 with a fraction:
  ## the match starts at 8:00 and a day is five minutes long.
  clockHour(run.world.tick, TickRate)

proc currentHudTime(): tuple[day, hour, minute: int] =
  ## Converts simulation ticks into the accelerated spectator clock.
  hudClock(run.world.tick, TickRate)

proc buildingName(kind: BuildingKind, owner = -1'i32): string =
  ## Returns a spectator-facing name for one structure.
  case kind
  of TownHallBuilding: "Town Hall"
  of FarmBuilding: "Farm"
  of BarracksBuilding: "Barracks"
  of LumberMillBuilding: "Lumber Mill"
  of TowerBuilding: "Tower"
  of StablesBuilding: "Lizard Den"
  of ChurchBuilding: "Sanctum"
  of BlacksmithBuilding: "Blacksmith"
  of GoldMineBuilding: "Gold Mine"

proc unitName(kind: UnitKind): string =
  ## Uses the shared roster name for every player.
  UnitNames[kind]

proc isPicked(id: int32, selectedIds: openArray[int32]): bool =
  ## Returns whether one entity belongs to the HUD selection set.
  for candidate in selectedIds:
    if candidate == id:
      return true

proc shiftHeld(window: Window): bool =
  ## Returns whether either shift key is currently down.
  window.buttonDown[KeyLeftShift] or
    window.buttonDown[KeyRightShift]

proc dropSelected(
    selectedIds: var seq[int32],
    primaryId: var int32,
    id: int32
) =
  ## Removes one entity from a multi-unit selection.
  if selectedIds.len <= 1:
    return
  for i in 0 ..< selectedIds.len:
    if selectedIds[i] == id:
      selectedIds.delete(i)
      break
  if primaryId == id:
    primaryId = selectedIds[0]

proc drawSelectionBox*(
    sk: Silky,
    window: Window,
    press: Vec2,
    active: bool
) =
  ## Draws the live box-select rectangle in layout space.
  if not active:
    return
  let current = window.mousePos.vec2
  if (current - press).length < 10.0'f32:
    return
  let
    scale = max(sk.uiScale, 0.001'f32)
    origin = vec2(
      min(press.x, current.x),
      min(press.y, current.y)
    ) / scale
    size = vec2(
      abs(current.x - press.x),
      abs(current.y - press.y)
    ) / scale
    line = 2.0'f32
    edge = rgbx(255, 255, 255, 255)
  sk.drawRect(origin, size, rgba(255, 255, 255, 26).rgbx)
  sk.drawRect(origin, vec2(size.x, line), edge)
  sk.drawRect(
    origin + vec2(0, size.y - line),
    vec2(size.x, line),
    edge
  )
  sk.drawRect(origin, vec2(line, size.y), edge)
  sk.drawRect(
    origin + vec2(size.x - line, 0),
    vec2(line, size.y),
    edge
  )

proc shownUnit(unit: Unit, viewMode: int32): bool =
  ## Returns whether fog of war currently reveals this unit.
  run.world.renderUnitVisible(viewMode, unit)

proc shownBuilding(structure: Building, viewMode: int32): bool =
  ## Returns whether fog of war currently reveals this structure.
  run.world.renderBuildingVisible(viewMode, structure)

proc selectedBuilding(id, viewMode: int32): Building =
  ## A planned producer is only an inspectable site for its owner.
  if not id.isBuildingId: return
  let
    viewWorld = run.world.previewWorld()
    structure = viewWorld.productionSite(id)
  if structure.id == NoEntity: return
  if viewWorld.hasBuilding(id):
    if shownBuilding(structure, viewMode): return structure
  elif options.playerSlot > 0 and structure.owner == options.playerSlot - 1 and
      not run.replayMode and not run.historyPlayback:
    return structure

proc blueprintPaid(world: World, blueprint: Building): bool =
  let builderIndex = world.unitIndex(blueprint.builderId)
  if builderIndex < 0: return false
  for order in world.units[builderIndex].plannedBuilds():
    if order.buildId == blueprint.id: return order.buildPaid

proc minimapMap(panel: GameUiPanel): GameUiPanel =
  ## Returns the same stacked map rectangle used for rendering and input.
  panel.minimapPanels().map.fitMinimap(run.world.map.side, run.world.map.height)

proc minimapPoint(tile: Tile2, area: GameUiPanel): Vec2 =
  ## Converts one map tile into a point on the minimap.
  area.origin + vec2(
    float32(tile.x) / float32(run.world.map.side) * area.size.x,
    float32(tile.y.int32 - run.world.map.topRow) / float32(run.world.map.height) * area.size.y
  )

proc minimapCell(
    x, y, stride: int32, area: GameUiPanel
): (Vec2, Vec2) =
  ## Returns origin and size of one sampled terrain cell, spanning to the
  ## next sample so cells tessellate with no gap or overlap.
  let
    x1 = min(x + stride, run.world.map.side)
    y1 = min(y + stride, run.world.map.topRow + run.world.map.height)
    origin = minimapPoint(tile2(x, y), area)
    far = minimapPoint(tile2(x1, y1), area)
  (origin, far - origin)

proc updateMinimapCamera*(
    window: Window,
    mouse: Vec2,
    cameraTarget: var Vec3,
    minimapPanning: var bool,
    followSelection: var bool
) =
  ## Moves the free camera while the primary button drags on the minimap.
  when defined(embedViewer):
    if not embedChrome:
      minimapPanning = false
      return
  if window.statsContains(mouse) or hudTooltipContains(mouse):
    minimapPanning = false
    return
  let
    chrome = currentChrome(window)
    area = chrome.minimap.minimapMap()
  if window.mousePressed(MouseLeft) and area.contains(mouse):
    minimapPanning = true
    followSelection = false
  if not window.mouseDown(MouseLeft):
    minimapPanning = false
  if minimapPanning:
    let point = minimapWorldPoint(
      mouse,
      area.origin,
      area.size,
      (run.world.map.side.float32 / 2)
    )
    cameraTarget.x = point.x
    cameraTarget.z = point.y * run.world.map.height.float32 / run.world.map.side.float32
    cameraTarget.y = surfaceHeight(cameraTarget.x, cameraTarget.z)

proc drawMinimapCamera(
    sk: Silky,
    window: Window,
    area: GameUiPanel,
    cameraTarget: Vec3,
    cameraDistance: float32,
    cameraPitch: float32
) =
  ## Draws the fixed RTS camera's visible ground footprint.
  let aspect = window.viewSize.x.float32 / max(window.viewSize.y.float32, 1)
  sk.drawCameraFrame(
    minimapViewport(
      cameraTarget,
      cameraDistance,
      aspect,
      area.origin,
      area.size,
      (run.world.map.side.float32 / 2),
      pitch = cameraPitch,
      worldHalfHeight = run.world.map.height.float32 / 2
    )
  )

proc spectatorScoreRows*(teamColors: openArray[ColorRGBX] = []):
    seq[SpectatorScoreEntry] =
  ## Reads each seat's resources and combat totals from the displayed world.
  if not spectatorScoresVisible():
    return
  for player in 0 ..< run.world.players.len:
    let side = addr run.world.players[player]
    result.add SpectatorScoreEntry(player: player.int32,
      name: "P" & $(player + 1) & ": " &
        run.config.players[player].displayName(player),
      color: (if player < teamColors.len: teamColors[player]
        else: rgbx(226, 230, 239, 255)),
      gold: side.gold.int, wood: side.wood.int,
      foodUsed: side.foodUsed.int, foodCap: side.foodCap.int,
      kills: run.world.stats.values[player][KillsMetric].int,
      deaths: side.unitsLost.int)

proc writeSpectatorScore(buffer: var string, entry: SpectatorScoreEntry,
    column: SpectatorScoreColumn) =
  case column
  of ScoreGold: writeAmount(buffer, entry.gold)
  of ScoreWood: writeAmount(buffer, entry.wood)
  of ScoreFood: writeRatio(buffer, entry.foodUsed, entry.foodCap)
  of ScoreKills: writeInt(buffer, entry.kills)
  of ScoreDeaths: writeInt(buffer, entry.deaths)

proc scoreInputAllowed(window: Window, mouse: Vec2): bool =
  not humanCommunicationBlocksGameplay() and not window.statsContains(mouse) and
    not hudTooltipContains(mouse) and not mouseOverDebugMenu(mouse)

proc selectSpectatorScore*(window: Window, mouse: Vec2, viewMode: var int32) =
  ## Apply the press before pruning selection and drawing the world and minimap.
  if not embedChrome or not spectatorScoresVisible() or
      not window.scoreInputAllowed(mouse):
    return
  let
    slots = currentLayout(window).spectatorScoreLayout(run.world.players.len)
    view = slots.spectatorScoreViewAt(mouse, spectatorScoreScroll)
  if view != 0:
    viewMode = if viewMode == view: 0'i32 else: view
    playSound(ClickSound)

proc drawSpectatorScores*(sk: Silky, window: Window,
    teamColors: openArray[ColorRGBX] = [], viewMode = 0'i32) =
  ## Draws the complete spectator roster, scrolling when it exceeds HUD space.
  const Labels: array[SpectatorScoreColumn, string] =
    ["GOLD", "WOOD", "FOOD", "KILLS", "DEATHS"]
  if not spectatorScoresVisible():
    spectatorScoreScroll = 0
    return
  let
    rows = spectatorScoreRows(teamColors)
    slots = currentLayout(window).spectatorScoreLayout(rows.len)
  if slots.panel.size.x <= 0 or slots.panel.size.y <= 0:
    return
  spectatorScoreScroll = clamp(spectatorScoreScroll, 0, slots.maxScroll)
  var hoveredView = 0'i32
  if slots.panel.contains(sk.mousePos) and window.scoreInputAllowed(sk.mousePos):
    spectatorScoreScroll = clamp(spectatorScoreScroll -
      window.scrollDelta.y * SpectatorScoreRowHeight, 0, slots.maxScroll)
    hoveredView = slots.spectatorScoreViewAt(sk.mousePos, spectatorScoreScroll)
  discard sk.beginFrame(slots.panel)
  let
    heading = rgbx(166, 174, 190, 255)
    viewLabel = if viewMode == 0: "GLOBAL" else: "P" & $viewMode & " POV"
    header = slots.nameHeader
  if header.size.x >= sk.getTextSize("Small", "PLAYER   " & viewLabel).x:
    sk.drawLabel("PLAYER", header.origin, header.size, heading, "Small")
  sk.drawLabel(sk.fittedLabel(viewLabel, header.size.x, "Small"),
    header.origin, header.size,
    if viewMode == 0: heading else: IconTint, "Small", RightAlign)
  for column in SpectatorScoreColumn:
    let cell = slots.metricHeaders[column]
    sk.drawLabel(sk.fittedLabel(Labels[column], cell.size.x, "Small"),
      cell.origin, cell.size, heading, "Small", CenterAlign)
  sk.pushClipRect(rect(slots.body.origin, slots.body.size))
  for index, entry in rows:
    let row = slots.spectatorScoreRow(index, spectatorScoreScroll)
    if row.panel.origin.y + row.panel.size.y <= slots.body.origin.y or
        row.panel.origin.y >= slots.body.origin.y + slots.body.size.y:
      continue
    let
      active = viewMode == entry.player + 1
      hovered = hoveredView == entry.player + 1
    if active or hovered:
      let highlight = row.panel.inset(2)
      sk.drawRect(highlight.origin, highlight.size,
        if active: rgba(255, 201, 94, 46).rgbx else: rgba(255, 255, 255, 24).rgbx)
    if active:
      sk.drawRect(row.marker.origin, row.marker.size, IconTint)
    let marker = if active: row.marker.inset(2) else: row.marker
    sk.drawRect(marker.origin, marker.size, entry.color)
    sk.drawLabel(sk.fittedLabel(entry.name, row.name.size.x, "Small"),
      row.name.origin, row.name.size, entry.color, "Small")
    for column in SpectatorScoreColumn:
      let cell = row.metrics[column]
      writeSpectatorScore(hudScratch, entry, column)
      sk.drawLabel(sk.fittedLabel(hudScratch, cell.size.x, "Small"),
        cell.origin, cell.size, entry.color, "Small", CenterAlign)
  sk.popClipRect()
  if slots.maxScroll > 0 and slots.body.size.y > 0:
    let
      height = min(slots.body.size.y,
        max(16'f, slots.body.size.y * slots.body.size.y / slots.contentHeight))
      offset = spectatorScoreScroll / slots.maxScroll *
        (slots.body.size.y - height)
    sk.drawRect(slots.body.origin + vec2(slots.body.size.x - SpectatorScoreScrollbarWidth, offset),
      vec2(SpectatorScoreScrollbarWidth, height), heading)

proc drawSlotCosts(
    sk: Silky,
    slot: GameUiPanel,
    gold,
    wood: int32
) =
  ## Draws gold and lumber costs over one hovered command portrait.
  if not sk.hovered(slot):
    return
  let inner = slot.inset(WellPad)
  sk.drawRect(inner.origin, inner.size, CostFill)
  var costs = slot.stack(BottomToTop, vec2(7, 6))
  for i, value in [wood, gold]:
    let
      row = costs.takeRow(18, 3)
      resource = 1 - i
    sk.drawSprite(
      ResourceIcons[resource],
      row.origin + vec2(0, 1),
      vec2(IconTiny)
    )
    writeInt(hudScratch, value.int)
    sk.drawLabel(
      hudScratch,
      row.origin + vec2(16, 0),
      vec2(row.size.x - 16, row.size.y),
      ResourceColors[resource],
      "Small",
      RightAlign
    )

proc drawHudNotices*(sk: Silky, window: Window, commandHint: string) =
  ## Draws local feedback and command hints in one centered stack.
  let
    playerSlot = if run.replayMode or run.historyPlayback: 0'i32
      else: options.playerSlot
    width = currentLayout(window).size.x
    size = vec2(min(460'f, width - 24), 36)
    warning = run.world.hallDefeatWarning(playerSlot)
    feedback = if playerSlot > 0: run.world.purchaseFeedback(playerSlot - 1)
      else: ""
    replayWarning =
      if run.hashCheck.mismatches > 0:
        &"Replay diverged at tick {run.hashCheck.firstTick}" &
          &" ({run.hashCheck.mismatches} mismatches)"
      else: ""
  var at = vec2((width - size.x) / 2, 84)
  sk.pushLayer(PopupsLayer)
  for message in [replayWarning, warning, feedback, commandHint]:
    if message.len == 0: continue
    sk.drawRect(at, size, rgbx(25, 31, 43, 245))
    sk.drawRect(at, vec2(size.x, 1), rgbx(191, 160, 93, 255))
    sk.drawLabel(sk.fittedLabel(message, size.x - 20, "Hud"),
      at + vec2(10, 0), size - vec2(20, 0),
      rgbx(245, 229, 189, 255), "Hud", CenterAlign)
    at.y += size.y + 4
  sk.popLayer()

proc drawProductionItems(sk: Silky, building: Building, slots: openArray[GameUiPanel],
    teamColors: openArray[ColorRGBX], player: int32, canCommand: bool) =
  ## Waiting jobs show their icon and funding state before work starts.
  let
    viewWorld = run.world.previewWorld()
    planned = not viewWorld.hasBuilding(building.id)
  if slots.len == 0 or building.state == BuildingDying or
      (building.hp <= 0 and not planned): return
  let
    job = building.buildingProgress()
    firstTrainingSlot =
      ord(planned or job.work in {ResearchWork, TowerUpgradeWork, ConstructionWork})
  if firstTrainingSlot > 0:
    let
      well = slots[0]
      icon = case job.work
        of ResearchWork:
          let card = viewWorld.researchQueueCard(building.id)
          if card.icon in sk.atlas.entries: card.icon
          else: TemporaryResearchIcons[building.researchKind]
        of TowerUpgradeWork: towerUpgradeIcon(building.owner, building.towerUpgradeTarget)
        else: "build"
    sk.drawPortrait(well, icon, min(SelectionIcon, well.size.x - 4))
  let hasQueuedTowerUpgrade = building.towerUpgradeTarget != NoTowerUpgrade and
    building.towerUpgradeTicks == 0
  if hasQueuedTowerUpgrade and firstTrainingSlot < slots.len:
    let slot = slots[firstTrainingSlot]
    sk.drawPortrait(slot,
      towerUpgradeIcon(building.owner, building.towerUpgradeTarget),
      min(SelectionIcon, slot.size.x - 4))
    sk.drawRect(slot.origin + vec2(2), slot.size - vec2(4),
      rgbx(119, 189, 240, 56))
    sk.drawTrainingFunding(slot, TrainingWaiting, false)
  var training, research: int
  for i in firstTrainingSlot + ord(hasQueuedTowerUpgrade) ..< slots.len:
    let slot = slots[i]
    if building.researchComesFirst(training, research):
      let
        order = building.researchQueue[research]
        icon = researchIconKey(order.kind, 1)
        portrait = if icon in sk.atlas.entries: icon
          else: TemporaryResearchIcons[order.kind]
      sk.drawPortrait(slot, portrait, min(SelectionIcon, slot.size.x - 4))
      sk.drawRect(slot.origin + vec2(2), slot.size - vec2(4),
        rgbx(119, 189, 240, 56))
      sk.drawTrainingFunding(slot, TrainingWaiting, false)
      if canCommand and building.owner == player:
        productionQueueTargets.add ProductionQueueTarget(panel: slot,
          buildingId: building.id, ticket: order.ticket, research: true)
      inc research
      continue
    if training >= building.queueLength: break
    let
      kind = UnitKind(building.queue[training] - 1)
      icon = sk.trainingPortrait(building.owner, kind)
      funding = building.queueFunding[training]
    sk.drawTrainPortrait(slot, icon, teamColors[building.owner],
      funding != TrainingWaiting, 0, modelPortrait = icon != unitSymbolKey(kind))
    sk.drawTrainingFunding(slot, funding, building.repeatTraining)
    if training == 0 and job.work == TrainingWork and job.done == job.total and
        not viewWorld.hasTrainingFood(building.owner, kind):
      sk.drawTrainingFoodWait(slot)
    if canCommand and building.owner == player and building.queueTickets[training] > 0:
      productionQueueTargets.add ProductionQueueTarget(panel: slot,
        buildingId: building.id, ticket: building.queueTickets[training])
    inc training
  if not planned and job.work != NoBuildingWork:
    sk.drawProductionProgress(slots[0], job.total - job.done, job.total,
      building.progressBarColor(job.work))

proc selectedProductionBuildings(ids: openArray[int32], viewMode: int32): seq[Building] =
  ## A building group keeps all visible producers, including idle ones.
  if ids.len < 2: return
  for id in ids:
    if not id.isBuildingId: return @[]
    let building = selectedBuilding(id, viewMode)
    if building.id != NoEntity:
      result.add building

proc drawProductionQueues(sk: Silky, window: Window, panel: GameUiPanel,
    buildings: openArray[Building], selected: openArray[int32], primary: int32,
    teamColors: openArray[ColorRGBX],
    player: int32, canCommand: bool): int32 =
  let
    layout = productionQueueLayout(panel, buildings.len)
    heading = rgbx(201, 207, 217, 255)
  if layout.columns == 0: return NoEntity
  if layout.maxFirstRow == 0:
    productionScrollRows = 0
    productionScrollSelection.setLen(0)
  elif productionScrollSelection != selected:
    productionScrollRows = 0
    productionScrollSelection = @selected
  if panel.contains(sk.mousePos) and not humanCommunicationBlocksGameplay() and
      not window.statsContains(sk.mousePos) and not hudTooltipContains(sk.mousePos) and
      not mouseOverDebugMenu(sk.mousePos):
    productionScrollRows -= window.scrollDelta.y
  productionScrollRows = clamp(productionScrollRows, 0'f32,
    (layout.maxFirstRow div layout.columns).float32)
  let first = int(productionScrollRows) * layout.columns
  for col in 0 ..< layout.columns:
    let labels = if layout.columns == 1: ["Building", "Active", "Queued"]
      else: ["Bldg", "Now", "Next"]
    for i, label in labels:
      let well = layout.headers[col][i]
      sk.drawLabel(label, well.origin, well.size, heading, "Small")
  for i in first ..< min(first + layout.visibleRows, buildings.len):
    let
      building = buildings[i]
      row = layout.productionQueueRow(i, first)
    sk.drawWellImage(row.producer, structurePortraitKey(building),
      rgbx(255, 255, 255, 255), selected = building.id == primary,
      iconSize = row.producer.size.x - 4)
    if run.world.hasBuilding(building.id) and building.hp < building.maxHp:
      let tint = if building.owner >= 0: teamColors[building.owner] else: NeutralHealthColor
      sk.drawBar(row.producer.origin + vec2(2, row.producer.size.y - 1),
        vec2(row.producer.size.x - 4, 4), building.hp.float32, building.maxHp.float32, tint)
    sk.hoverSound(row.producer, not humanCommunicationBlocksGameplay() and
      not commandHover.tooltipContains(sk.mousePos) and not statsState.visible(window.statsTabHeld))
    sk.drawProductionItems(building, row.items, teamColors, player, canCommand)
    if window.hudClicked(sk, row.producer):
      result = building.id
  if layout.maxFirstRow > 0:
    let
      height = layout.body.size.y * layout.visibleRows.float32 / buildings.len.float32
      offset = first.float32 / layout.maxFirstRow.float32 * (layout.body.size.y - height)
    sk.drawRect(layout.body.origin + vec2(layout.body.size.x + 3, offset),
      vec2(3, height), heading)

proc inspectSelectionMember(window: Window, clickedId: int32, primaryId: var int32,
    selectedIds: var seq[int32], actionCam: var ActionCam) =
  if clickedId == NoEntity: return
  playSound(SelectSound)
  actionCam.takeManual()
  if shiftHeld(window):
    dropSelected(selectedIds, primaryId, clickedId)
  else:
    selectedIds = @[clickedId]
    primaryId = clickedId

proc drawSelectionPanel(sk: Silky, window: Window, selectionPanel: GameUiPanel,
    viewMode: int32, primaryId: var int32, selectedIds: var seq[int32],
    actionCam: var ActionCam, teamColors: openArray[ColorRGBX], player: int32,
    canCommand: bool, tooltipsBlocked: bool,
    hoveredTarget: var TooltipTarget, hoveredAnchor: var GameUiPanel,
    hoveredIcon: var string, hoveredDetails: var DetailTooltip) =
  if primaryId == NoEntity or
      (not run.world.hasUnit(primaryId) and
        run.world.productionSite(primaryId).id == NoEntity):
    primaryId = NoEntity
  let producers = selectedProductionBuildings(selectedIds, viewMode)
  if producers.len >= 2:
    let clicked = sk.drawProductionQueues(window, selectionPanel, producers,
      selectedIds, primaryId, teamColors, player, canCommand)
    window.inspectSelectionMember(clicked, primaryId, selectedIds, actionCam)
    return
  productionScrollRows = 0
  productionScrollSelection.setLen(0)
  # The first selection fills the main portrait; the rest fill the grid.
  var
    portraitKey = ""
    portraitHp = 0'i32
    portraitMax = 1'i32
    portraitId =
      if actionCam.enabled and actionCam.locked: actionCam.lockId
      else: primaryId
    portraitName = "NO SELECTION"
    portraitOwner = -1'i32
    portraitTint = rgbx(255, 255, 255, 255)
    portraitWorker: Unit
    portraitCleric: Unit
    portraitStructure: Building
  if portraitId.isUnitId and run.world.hasUnit(portraitId):
    if not run.world.selectedUnitVisible(viewMode,
        run.world.units[run.world.unitIndex(portraitId)]):
      portraitId = NoEntity
  elif portraitId.isBuildingId:
    portraitStructure = selectedBuilding(portraitId, viewMode)
    if portraitStructure.id == NoEntity:
      portraitId = NoEntity
  if portraitId == NoEntity:
    for id in selectedIds:
      if id.isUnitId and run.world.hasUnit(id) and
          run.world.selectedUnitVisible(viewMode,
            run.world.units[run.world.unitIndex(id)]):
        portraitId = id
        break
      portraitStructure = selectedBuilding(id, viewMode)
      if portraitStructure.id != NoEntity:
        portraitId = id
        break
  if portraitId.isUnitId and run.world.hasUnit(portraitId):
    let unit = run.world.units[run.world.unitIndex(portraitId)]
    portraitKey =
      if unit.kind in {KnightUnit, CatapultUnit}:
        sk.trainingPortrait(unit.owner, unit.kind)
      else:
        unitSymbolKey(unit.kind)
    if portraitKey == unitSymbolKey(unit.kind):
      portraitTint = teamColors[unit.owner]
    portraitHp = unit.hp
    portraitMax = unitOf(unit.owner, unit.kind).hp
    portraitName = unit.kind.unitName()
    portraitOwner = unit.owner
    if unit.kind == PeonUnit: portraitWorker = unit
    if unit.kind in {ClericUnit, MageUnit}: portraitCleric = unit
  elif portraitStructure.id != NoEntity:
    let structure = portraitStructure
    portraitKey = structurePortraitKey(structure)
    portraitHp = structure.hp
    portraitMax = max(structure.maxHp, 1)
    portraitName = structure.kind.buildingName(structure.owner)
    if structure.kind == TowerBuilding:
      portraitName = towerUpgradeName(structure.towerUpgrade)
    portraitOwner = structure.owner
  let players = run.config.players
  if portraitOwner >= 0 and portraitOwner < players.len:
    portraitName = players[portraitOwner].displayName(portraitOwner) &
      "'s " & portraitName
  let
    selection =
      if portraitCleric != nil: selectionPanel.selectionPanels(true)
      else: selectionPanel.selectionPanels(portraitWorker != nil)
    selectPortrait = selection.portrait
    selectBar = selection.hp
    selectName = selection.name
    plannedPortrait = portraitStructure.id != NoEntity and
      not run.world.hasBuilding(portraitId)
    healthColor =
      if portraitOwner >= 0 and portraitOwner < run.world.players.len:
        teamColors[portraitOwner]
      else:
        NeutralHealthColor
  sk.drawPortrait(selectPortrait, portraitKey, IconLarge, portraitTint)
  if plannedPortrait:
    sk.drawLabel("Planned", selectBar.origin, selectBar.size,
      rgbx(114, 179, 235, 255), "Small")
  else:
    sk.drawBar(selectBar.origin, selectBar.size,
      portraitHp.float32, portraitMax.float32, healthColor)
  sk.drawLabel(
    sk.fittedLabel(portraitName, selectName.size.x, "Small"),
    selectName.origin,
    selectName.size,
    rgbx(226, 230, 239, 255),
    "Small"
  )
  sk.drawWorkerCargo(selection.cargo, portraitWorker)
  sk.drawClericMana(selection.cargo, portraitCleric)
  if selectedIds.len <= 1 and portraitId.isUnitId and
      run.world.hasUnit(portraitId):
    let
      viewWorld = run.world.previewWorld()
      unit = viewWorld.units[viewWorld.unitIndex(portraitId)]
    var repairLabel = ""
    if unit.kind == PeonUnit:
      if unit.state == UnitRepairing:
        repairLabel = "Repairing"
      elif unit.state == UnitToRepair:
        repairLabel = "Going to repair"
      else:
        for order in unit.orderQueue:
          if order.kind == ActionRepair:
            repairLabel = "Repair queued"
            break
    let compactStats = portraitWorker != nil or portraitCleric != nil
    let linePitch = if compactStats: 21'f32 else: 24'f32
    var statsOrigin = selection.details.origin +
      (if compactStats: vec2(0, 56) else: vec2(0))
    if repairLabel.len > 0:
      let badgeTint =
        if unit.state in {UnitRepairing, UnitToRepair}: rgbx(255, 224, 130, 255)
        else: rgbx(119, 189, 240, 255)
      if RepairOrderIcon in sk.atlas.entries:
        sk.drawSprite(RepairOrderIcon, statsOrigin + vec2(0, 1), vec2(18), badgeTint)
        sk.drawLabel(repairLabel, statsOrigin + vec2(24, 0),
          vec2(selection.details.size.x - 24, linePitch), badgeTint, "Small")
      else:
        sk.drawLabel(repairLabel, statsOrigin,
          vec2(selection.details.size.x, linePitch), badgeTint, "Small")
      statsOrigin.y += linePitch
    let statLines = run.world.selectedResearchStats(unit.owner, unit.kind)
    for i, line in statLines:
      sk.drawLabel(line, statsOrigin + vec2(0, i.float32 * linePitch),
        vec2(selection.details.size.x, linePitch), rgbx(226, 230, 239, 255), "Small")
    let
      badges = run.world.selectedUnitUpgradeBadges(unit.owner, unit.kind)
      badgesOrigin = statsOrigin + vec2(0, float32(statLines.len) * linePitch + 4'f32)
      badgePanels = sk.drawUnitUpgradeBadges(badgesOrigin, selection.details.size.x, badges)
    if not tooltipsBlocked and not commandHover.tooltipContains(sk.mousePos):
      for i, panel in badgePanels:
        if panel.contains(sk.mousePos):
          hoveredTarget = TooltipTarget(kind: UnitUpgradeBadgeTooltip,
            research: badges[i].kind, producer: unit.id, player: unit.owner)
          hoveredAnchor = panel
          hoveredIcon = badges[i].icon
          hoveredDetails = unitUpgradeTooltip(badges[i], unit.owner)
          break
  var
    shown = 0
    clickedId = NoEntity
  for id in selectedIds:
    if shown >= selection.units.len: break
    if id == portraitId: continue
    let slot = selection.units[shown]
    var
      key: string
      modelPortrait = false
      planned = false
      owner, hp, maximum: int32
    if id.isUnitId and run.world.hasUnit(id):
      let unit = run.world.units[run.world.unitIndex(id)]
      if not run.world.selectedUnitVisible(viewMode, unit): continue
      key =
        if unit.kind in {KnightUnit, CatapultUnit}:
          sk.trainingPortrait(unit.owner, unit.kind)
        else:
          unitSymbolKey(unit.kind)
      modelPortrait = key != unitSymbolKey(unit.kind)
      owner = unit.owner
      hp = unit.hp
      maximum = unitOf(owner, unit.kind).hp
    elif id.isBuildingId:
      let structure = selectedBuilding(id, viewMode)
      if structure.id == NoEntity: continue
      key = structurePortraitKey(structure)
      modelPortrait = true
      planned = not run.world.hasBuilding(id)
      owner = structure.owner
      hp = structure.hp
      maximum = max(structure.maxHp, 1)
    else: continue
    let
      tint = if owner >= 0: teamColors[owner] else: NeutralHealthColor
      portraitTint =
        if modelPortrait: rgbx(255, 255, 255, 255)
        else: tint
      padding = min(WellPad, slot.size.x * 0.1'f32)
      iconSize = min(SelectionIcon, slot.size.x - padding * 2)
      hpHeight = min(GridBarH, slot.size.y * 0.3'f32)
    sk.drawPortrait(slot, key, iconSize, portraitTint)
    sk.hoverSound(slot, not humanCommunicationBlocksGameplay() and
      not commandHover.tooltipContains(sk.mousePos) and
      not statsState.visible(window.statsTabHeld))
    if not planned:
      sk.drawBar(slot.origin + vec2(padding, slot.size.y - hpHeight),
        vec2(iconSize, hpHeight), hp.float32, maximum.float32, tint)
    if window.hudClicked(sk, slot):
      clickedId = id
    inc shown
  window.inspectSelectionMember(clickedId, primaryId, selectedIds, actionCam)
  if shown == 0 and portraitStructure.id != NoEntity:
    let structure = portraitStructure
    if structure.kind == GoldMineBuilding:
      let
        details = selection.details
        observer = if options.playerSlot > 0 and not run.replayMode: player else: viewMode - 1
        inSight = observer < 0 or run.world.buildingVisible(observer, structure)
      sk.drawSprite("gold", details.origin + vec2(0, 4), vec2(IconTiny))
      sk.drawLabel(
        if inSight: "GOLD LEFT" else: "KNOWN GOLD",
        details.origin + vec2(IconTiny + 8, 0),
        vec2(details.size.x - IconTiny - 8, 24),
        rgbx(166, 174, 190, 255),
        "Small"
      )
      writeAmount(hudScratch, run.world.knownMineGold(observer, structure).int)
      sk.drawLabel(
        hudScratch,
        details.origin + vec2(0, 28),
        vec2(details.size.x, 28),
        ResourceColors[0],
        "Hud"
      )
    elif structure.kind == TowerBuilding:
      let details = selection.details
      var lines: seq[string]
      if structure.state == BuildingUnderConstruction:
        lines = @["Under construction", "Cannot attack"]
        if structure.towerUpgradeTarget != NoTowerUpgrade:
          lines.add "Queued: " & towerUpgradeName(structure.towerUpgradeTarget)
      elif structure.towerUpgradeTicks > 0:
        lines = @["Upgrading to", towerUpgradeName(structure.towerUpgradeTarget),
          "Cannot attack", "Cancel: no refund"]
        let progress = GameUiPanel(origin: details.origin + vec2(0, 140),
          size: vec2(details.size.x, 8))
        sk.drawProductionProgress(progress, structure.towerUpgradeTicks,
          structure.towerUpgradeTotal)
      elif structure.towerUpgradeTarget != NoTowerUpgrade:
        lines = @["Queued: " & towerUpgradeName(structure.towerUpgradeTarget),
          "Waiting for resources", "Cannot attack"]
      elif structure.towerUpgrade == NoTowerUpgrade:
        lines = @["Cannot attack", "Choose one upgrade:", "Guard: fast arrows",
          "Cannon: splash damage"]
      else:
        let stats = towerUpgradeStats(structure.towerUpgrade)
        let reach = if stats.minRangeTiles > 0:
          $stats.minRangeTiles & "-" & $stats.rangeTiles
          else: $stats.rangeTiles
        lines = @[
          "Damage: " & $((stats.damage + 1) div 2) & "-" & $stats.damage & " (0 armor)",
          "Basic: " & $stats.basic & " / Pierce: " & $stats.piercing,
          "Roll 50-100% after armor",
          "Every " & tooltipSeconds(stats.cooldownTicks) & " / Range: " & reach]
        if stats.splashDivisor > 0:
          lines.add "Splash: roll / " & $stats.splashDivisor &
            " (max " & $stats.splash & ")"
        else: lines.add "Single target"
      lines.insert(run.world.selectedBuildingResearchStats(structure), 0)
      for i, line in lines:
        sk.drawLabel(sk.fittedLabel(line, details.size.x, "Small"),
          details.origin + vec2(0, i.float32 * 26),
          vec2(details.size.x, 24), rgbx(226, 230, 239, 255), "Small")
    else:
      if not plannedPortrait:
        sk.drawLabel(run.world.selectedBuildingResearchStats(structure),
          selection.details.origin + vec2(0, selection.details.size.y - 24),
          vec2(selection.details.size.x, 24),
          rgbx(226, 230, 239, 255), "Small")
      sk.drawProductionItems(structure, selection.units, teamColors, player, canCommand)

proc drawUi*(
    sk: Silky,
    window: Window,
    transport: var player.Player,
    cameraTarget: Vec3,
    cameraDistance: float32,
    viewMode: var int32,
    primaryId: var int32,
    selectedIds: var seq[int32],
    followSelection: var bool,
    actionCam: var ActionCam,
    teamColors: openArray[ColorRGBX],
    networkStats: NetworkStats = nil,
    commandMenuArmed = false,
    pings: openArray[MapPing] = [],
    alerts: openArray[AttackAlert] = [],
    cameraPitch = RtsCameraPitch
) =
  ## Draws every Silky HUD panel for the current frame.
  hudControlGroupRequest = -1
  hudBuildMenuRequest = KeepBuildMenu
  clearTrainingQueueTargets()
  trainingQueueWorld = run.world
  let tooltipsBlocked = humanCommunicationBlocksGameplay() or
    resultsDialogVisible() or window.statsContains(sk.mousePos) or mouseOverDebugMenu(sk.mousePos)
  if tooltipsBlocked:
    resetHudTooltips()
  let
    player = commandPlayer(viewMode)
    canCommand = options.playerSlot > 0 and not run.replayMode and
      not run.historyPlayback and not run.world.players[player].surrendered
    commandGroup = run.world.buildingCommandGroup(
      if canCommand: player else: -1'i32, selectedIds, primaryId)
    commandIds = commandGroup.ids
    contextual = run.world.contextualActions(player, commandIds)
    construction = contextual * BuildMenuActions
    workerSelected = construction != {}
    workerBuildMenu = workerSelected and commandMenuArmed
    palette =
      if workerBuildMenu: construction
      elif workerSelected: contextual - construction
      else: contextual
    footerActions = palette * ((StanceActions - {AutoHealShortcut, AutoRaiseShortcut}) +
      {CancelSiteShortcut})
    showStop = canCommand and (contextual * StanceActions) != {}
    showAttackMove = canCommand and not workerBuildMenu and
      run.world.canArmAttackMove(player, selectedIds)
  var
    showClearRally = false
    ralliesToClear: seq[int32]
    repeatProducers: seq[int32]
    repeatingProducers = 0
    activeSiteBuilders: seq[int32]
    hasBuildingWorker = false
  if canCommand:
    for id in selectedIds:
      if id.isUnitId and run.world.hasUnit(id):
        let unit = run.world.units[run.world.unitIndex(id)]
        if unit.owner == player and unit.hp > 0 and unit.isConstructionLocked:
          hasBuildingWorker = true
          break
  if canCommand and not workerSelected:
    for id in commandIds:
      let b = run.world.productionSite(id)
      if b.id != NoEntity and b.owner == player and b.state == BuildingUnderConstruction and
          run.world.hasBuilding(id):
        let builderIndex = run.world.activeBuilderFor(b)
        if builderIndex >= 0:
          let builderId = run.world.units[builderIndex].id
          if builderId notin activeSiteBuilders:
            activeSiteBuilders.add builderId
      if run.world.canRepeatTraining(player, id):
        repeatProducers.add id
        if run.world.repeatTrainingEnabled(player, id):
          inc repeatingProducers
      let producer = run.world.previewWorld().rallyProducer(player, id)
      if producer.id == NoEntity: continue
      showClearRally = true
      if producer.hasRally:
        ralliesToClear.add id
  # Retire tooltips when their action leaves the selected catalog.
  if commandHover.target.kind != NoCommandTooltip:
    let target = commandHover.target
    let valid =
      if target.kind == UnitUpgradeBadgeTooltip:
        selectedIds.len <= 1 and run.world.hasUnit(target.producer) and
          run.world.selectedUnitVisible(viewMode,
            run.world.units[run.world.unitIndex(target.producer)])
      else:
        target.player == commandPlayer(viewMode) and
          (case target.kind
           of BuildingCommandTooltip: target.building.shortcutAction in palette
           of UnitCommandTooltip: target.unit.shortcutAction in palette
           of ResearchCommandTooltip:
             target.producer in commandIds and
               target.research in run.world.researchKinds(target.player, target.producer)
           of SpellCommandTooltip: spellShortcut(target.spell) in palette
           of TowerUpgradeCommandTooltip:
             towerUpgradeShortcut(target.towerUpgrade) in palette and
               target.producer in commandIds and
               towerUpgradeProducerVisible(run.world, target.player, target.producer)
           of CancelCommandTooltip: CancelSiteShortcut in palette
           of RepairCommandTooltip: RepairShortcut in palette
           of UnitFireModeTooltip: HoldFireShortcut in palette
           of HoldPositionCommandTooltip: HoldPositionShortcut in palette
           of FireOnMoveCommandTooltip: FireOnMoveShortcut in palette
           of SelfPreservationCommandTooltip: SelfPreservationShortcut in palette
           of AutoHealCommandTooltip: AutoHealShortcut in palette
           of AutoRaiseCommandTooltip: AutoRaiseShortcut in palette
           of StopCommandTooltip: showStop
           of CatapultGroundCommandTooltip: AttackGroundShortcut in palette
           of WorkerBuildCommandTooltip, WorkerGatherCommandTooltip:
             workerSelected and not workerBuildMenu
           of WorkerBackCommandTooltip: workerBuildMenu
           of ClearRallyCommandTooltip: showClearRally
           of AttackMoveCommandTooltip: showAttackMove
           of RepeatTrainingCommandTooltip: repeatProducers.len > 0
           of CancelBuildWorkerCommandTooltip: activeSiteBuilders.len > 0
           of UnitUpgradeBadgeTooltip, NoCommandTooltip: false)
    if not valid:
      # Changing to another catalog is allowed to inherit warmth, but an
      # orphaned popup cannot retain content or capture covered controls.
      commandHover.visible = false
      if target.kind == ResearchCommandTooltip and
          target.research notin run.world.researchKinds(target.player, target.producer):
        resetHudTooltips()
  let table = currentStats(teamColors)
  syncResultsDismissed()
  replayLoopCountdown = transport.loopHoldRemaining()
  statsState.syncDirector(actionCam, table,
    not humanCommunicationBlocksGameplay() and window.statsTabHeld)
  if run.replayMode and resultsDismissed:
    statsState.automatic = false
    statsState.automaticFinal = false
  else:
    statsState.automatic = statsState.automatic or resultsDialogVisible()
  let
    chrome = currentChrome(window)
    resourcePanel = sk.beginFrame(chrome.resources)
    minimapPanel = sk.beginFrame(chrome.minimap)
    selectionPanel = sk.beginFrame(chrome.selection)
    buildPanel = sk.beginFrame(chrome.build)
    light = run.world.previewWorld().players[commandPlayer(viewMode)]
    resources = resourcePanel.resourcePanels()
    minimap = minimapPanel.minimapPanels()
    gridCount = (palette - footerActions).card + ord(showAttackMove) +
      ord(showClearRally) + ord(repeatProducers.len > 0) +
      (if workerBuildMenu: 1 elif workerSelected: 3 else: 0)
    build = buildPanel.buildPanels(gridCount,
      reserveFooter = showStop or footerActions != {})

  if commandGroup.next != NoEntity:
    let building = run.world.productionSite(commandIds[0])
    sk.drawLabel(building.kind.buildingName(player) & " | Tab to switch",
      build.contents.origin + vec2(0, build.contents.size.y - 22),
      vec2(build.contents.size.x, 22), rgbx(226, 230, 239, 255), "Small")

  sk.drawSpectatorScores(window, teamColors, viewMode)

  let resourceRows = [
    ("GOLD", light.gold),
    ("WOOD", light.wood),
    ("FOOD", light.foodUsed)
  ]
  for i, row in resourceRows:
    let
      cell = resources[i]
    var contents = cell.stack(LeftToRight, vec2(5, 2))
    contents.gap(2)
    let
      icon = contents.take(vec2(16, 24), 9)
      caption = contents.take(vec2(33, 24))
      amount = contents.takeRest()
    sk.drawFaintFrame(cell)
    sk.drawSprite(
      ResourceIcons[i],
      icon.origin + vec2(0, 4),
      vec2(IconTiny)
    )
    sk.drawLabel(
      row[0],
      caption.origin + vec2(0, 3),
      vec2(caption.size.x, 20),
      rgbx(166, 174, 190, 255),
      "Small"
    )
    if i == 2:
      writeRatio(hudScratch, row[1].int, light.foodCap.int)
    else:
      writeAmount(hudScratch, row[1].int)
    sk.drawLabel(
      hudScratch,
      amount.origin,
      amount.size,
      ResourceColors[i],
      "Hud",
      RightAlign
    )

  let hudTime = currentHudTime()
  sk.drawSprite(
    if hudTime.hour < 6 or hudTime.hour >= 18: "night" else: "day",
    minimap.sun.origin + vec2(0, 2),
    minimap.sun.size
  )
  writeClock(hudScratch, hudTime.hour, hudTime.minute)
  sk.drawLabel(
    hudScratch,
    minimap.clock.origin + vec2(0, 6),
    vec2(80, 24),
    rgbx(247, 221, 143, 255),
    "Small"
  )
  let area = minimapPanel.minimapMap()
  const MapSampleStride = 2'i32
  let cell = area.size.x / float32(run.world.map.side)
  sk.drawFrame(area)
  let top = run.world.map.topRow
  for y in countup(top, top + run.world.map.height - 1, MapSampleStride):
    for x in countup(0'i32, run.world.map.side - 1, MapSampleStride):
      let index = run.world.map.tileIndex(x, y)
      var shade =
        if run.world.map.passable[index] == 0:
          if run.world.map.kinds[index] == uint8(RockTile): rgbx(99, 108, 104, 255)
          else: rgbx(42, 68, 112, 255)
        else:
          case run.world.map.kinds[index]
          of uint8(TreeTile):
            if run.world.knownTreeWood(viewMode - 1, index) > 0: rgbx(32, 62, 38, 255)
            else: rgbx(66, 96, 58, 255)
          of 1'u8: rgbx(146, 128, 88, 255)
          of uint8(MarshTile): rgbx(70, 126, 145, 255)
          else: rgbx(66, 96, 58, 255)
      if viewMode != 0:
        if not run.world.explored(viewMode - 1, x, y):
          shade = rgbx(9, 11, 15, 255)
        elif not run.world.visible(viewMode - 1, x, y):
          shade = rgbx(shade.r div 2, shade.g div 2, shade.b div 2, 255)
      let (pos, size) = minimapCell(x, y, MapSampleStride, area)
      sk.drawRect(pos, size, shade)
  for structure in run.world.buildings:
    if not shownBuilding(structure, viewMode):
      continue
    for y in structure.origin.y.int32 ..< structure.origin.y.int32 + structure.footprint.depth:
      for x in structure.origin.x.int32 ..< structure.origin.x.int32 + structure.footprint.width:
        let
          point = minimapPoint(tile2(x, y), area)
          tint =
            if structure.kind == GoldMineBuilding:
              rgbx(235, 188, 70, 255)
            else:
              teamColors[structure.owner]
        sk.drawRect(point, vec2(cell), tint)
  for unit in run.world.units:
    if unit.state == UnitDying or not shownUnit(unit, viewMode):
      continue
    let point = minimapPoint(unit.tile, area)
    if isPicked(unit.id, selectedIds):
      sk.drawRect(point - vec2(2), vec2(cell * 1.5 + 4), rgbx(238, 235, 205, 255))
    sk.drawRect(
      point,
      vec2(cell * 1.5, cell * 1.5),
      teamColors[unit.owner]
    )
  sk.drawMinimapCamera(window, area, cameraTarget, cameraDistance, cameraPitch)
  sk.pushClipRect(rect(area.origin, area.size))
  for ping in pings:
    let point = minimapPoint(tile2(ping.x, ping.y), area) + vec2(cell / 2)
    sk.drawMinimapPing(point, (run.world.tick - ping.tick).float32 / TickRate.float32,
      ping.kind)
  for alert in alerts:
    let point = minimapPoint(alert.tile, area) + vec2(cell / 2)
    sk.drawAttackAlertMarker(point,
      (run.world.tick - alert.tick).float32 / TickRate.float32)
  sk.popClipRect()
  let canSwitchView = spectatorScoresVisible()
  for i, button in minimap.views:
    sk.drawWellImage(
      button,
      ViewIcons[i],
      if canSwitchView: IconTint else: rgbx(110, 115, 125, 160),
      selected = canSwitchView and sk.hovered(button),
      iconSize = 32
    )
    if canSwitchView and window.hudClicked(sk, button):
      playSound(ClickSound)
      let count = int32(run.world.players.len)
      if i == 0:
        viewMode = if viewMode == 0: count else: viewMode - 1
      else:
        viewMode = (viewMode + 1) mod (count + 1)

  if tooltipShortcuts != currentShortcuts:
    resetHudTooltips()
    tooltipShortcuts = currentShortcuts
  var
    hoveredTarget = NoTooltipTarget
    hoveredAnchor: GameUiPanel
    hoveredIcon = ""
    hoveredDetails: DetailTooltip
    hoveredTint = rgbx(255, 255, 255, 255)
  sk.drawSelectionPanel(window, selectionPanel, viewMode, primaryId, selectedIds,
    actionCam, teamColors, player, canCommand, tooltipsBlocked,
    hoveredTarget, hoveredAnchor, hoveredIcon, hoveredDetails)
  hudControlGroupRequest = sk.drawControlGroupButtons(window, selectedIds)
  let hoverCommands = canCommand and not tooltipsBlocked and
    not commandHover.tooltipContains(sk.mousePos)
  let shiftQueue = window.actionDown(ShiftInput)

  const
    CaptionInset = 20'f32
    # Different transparent margins yield similarly sized marks between the badge and caption.
    StopIconSize = 32'f32
    CancelIconSize = 40'f32
  proc drawCommandCaption(slot: GameUiPanel, label: string, enabled: bool) =
    let caption = GameUiPanel(origin: slot.origin + vec2(2, slot.size.y - CaptionInset),
      size: vec2(slot.size.x - 4, 18))
    sk.drawRect(caption.origin, caption.size, CostFill)
    sk.drawLabel(sk.fittedLabel(label, caption.size.x, "Small"),
      caption.origin, caption.size,
      if enabled: rgbx(245, 247, 250, 255) else: rgbx(155, 165, 180, 255),
      "Small", CenterAlign)

  proc workerButton(slot: GameUiPanel, icon, label, title, description: string,
      target: TooltipTarget, key = ""): bool =
    ## Draws a named Worker command in the same grid as building production.
    sk.drawBuildPortrait(slot, icon, true)
    sk.hoverSound(slot, hoverCommands)
    drawCommandCaption(slot, label, true)
    if key.len > 0:
      sk.drawCommandKey(commandKeyPanel(slot, false), key)
    if sk.hovered(slot):
      hoveredAnchor = slot
      hoveredTarget = target
      hoveredIcon = icon
      hoveredDetails = DetailTooltip(title: title, subtitle: "Selected Workers",
        description: description, requirements: "An available Worker")
    canCommand and window.hudClicked(sk, slot)

  if showStop:
    let
      slot = build.footer[0]
      key = if workerBuildMenu: "" else: actionLabel(StopInput)
      hasKey = key.len > 0 and key != "-"
      keyPanel = commandKeyPanel(slot, false)
      caption = if hasBuildingWorker: "Cancel build" else: "Stop"
    sk.drawBuildPortrait(slot, StopOrderIcon, true, iconSize = StopIconSize)
    sk.hoverSound(slot, hoverCommands)
    drawCommandCaption(slot, caption, true)
    if hasKey:
      sk.drawCommandKey(keyPanel, key)
    if sk.hovered(slot):
      hoveredAnchor = slot
      hoveredTarget = TooltipTarget(kind: StopCommandTooltip, player: player)
      hoveredIcon = StopOrderIcon
      hoveredDetails =
        if hasBuildingWorker:
          DetailTooltip(title: "Cancel build", subtitle: "Building worker",
            description: "Pop the worker out of construction. The unfinished building stays standing so another worker can finish it, or you can destroy it for a full refund.")
        else:
          DetailTooltip(title: "Stop", subtitle: "Selected units",
            description: "Clear the current order and queued orders for selected units.")
      if hasKey:
        hoveredDetails.subtitle.add " / Shortcut: " & key
    if window.hudClicked(sk, slot) and
        run.world.queueSelectedStop(player, commandIds):
      hudBuildMenuRequest = CloseBuildMenu
      playSound(CancelSound)

  var paletteIndex = 0
  if workerBuildMenu:
    if workerButton(build.slots[palette.card], "arrow_left", "Back",
        "Worker commands", "Return to gathering and repair.",
        TooltipTarget(kind: WorkerBackCommandTooltip, player: player)):
      hudBuildMenuRequest = CloseBuildMenu
      playSound(SelectSound)
  elif workerSelected:
    if workerButton(build.slots[0], "build", "Build", "Build",
        "Open the construction menu and choose a building to place.",
        TooltipTarget(kind: WorkerBuildCommandTooltip, player: player),
        currentShortcuts[BuildMenuShortcut]):
      hudBuildMenuRequest = OpenBuildMenu
      playSound(SelectSound)
    for (slot, tree, icon, label, title, description) in [
        (1, true, "wood", "Wood", "Harvest Wood",
          "Send each selected Worker to chop the nearest standing tree."),
        (2, false, "gold", "Gold", "Harvest Gold",
          "Send each selected Worker to gather from the nearest usable gold mine.")]:
      if workerButton(build.slots[slot], icon, label, title, description,
          TooltipTarget(kind: WorkerGatherCommandTooltip, player: player,
            gatherWood: tree)):
        if run.world.queueNearestHarvest(player, selectedIds, tree,
            append = window.actionDown(ShiftInput)):
          pendingBuild = -1
          attackMoveArmed = false
          attackGroundArmed = false
          repairArmed = false
          castArmed = -1
          playSound(MoveOrderSound)
        else:
          run.world.setPurchaseFeedback(player,
            if tree: "No available wood target" else: "No available gold target")
          playSound(ErrorSound)
    paletteIndex = 3

  for action in palette:
    let slot = case action
      of CancelSiteShortcut: build.footer[0]
      of HoldFireShortcut: build.footer[1]
      of HoldPositionShortcut: build.footer[2]
      of FireOnMoveShortcut: build.footer[3]
      of SelfPreservationShortcut: build.footer[if FireOnMoveShortcut in palette: 4 else: 3]
      else:
        let slot = build.slots[paletteIndex]
        inc paletteIndex
        slot
    let hovered = sk.hovered(slot)
    var shortfall: PurchaseShortfall
    if action <= BuildBlacksmithShortcut:
      let
        kind = BuildingKind(action.ord)
        stats = BuildingTable[kind]
        enabled = run.world.canPlanBuild(player, kind)
      sk.drawBuildPortrait(slot, buildingPortraitKey(player, kind),
        enabled)
      sk.hoverSound(slot, hoverCommands and enabled)
      sk.drawSlotCosts(slot, stats.gold, stats.wood)
      if hovered:
        if not shiftQueue:
          shortfall = run.world.purchaseShortfall(player, stats.gold, stats.wood)
        hoveredTarget = buildingTooltipTarget(kind, player)
        hoveredIcon = buildingPortraitKey(player, kind)
        hoveredDetails = buildingDetails(kind, player)
        hoveredDetails.rows.add ("Click site", "Pay now")
        hoveredDetails.rows.add ("Shift-click / drag", "Pay when the Worker starts")
    elif action <= TrainSummonShortcut:
      let
        kind = UnitKind(action.ord - TrainPeonShortcut.ord)
        stats = unitOf(player, kind)
        enabled =
          run.world.selectedProducer(player, commandIds, kind,
            deferred = shiftQueue) != NoEntity
        icon = sk.trainingPortrait(player, kind)
      if canCommand:
        if trainingCards.len == 0:
          commandCardProducers = commandIds
        trainingCards.add (slot, kind)
      sk.drawTrainPortrait(slot, icon, teamColors[player], enabled, 0,
        modelPortrait = icon != unitSymbolKey(kind))
      sk.hoverSound(slot, hoverCommands and enabled)
      if hovered:
        let paysLater = run.world.selectedTrainingIsDeferred(player, commandIds,
          kind, deferred = shiftQueue)
        if not paysLater:
          shortfall = run.world.purchaseShortfall(player, stats.gold, stats.wood)
        sk.drawTrainCosts(slot, stats.gold, stats.wood)
        hoveredTarget = unitTooltipTarget(kind, player)
        hoveredIcon = icon
        if icon == unitSymbolKey(kind):
          hoveredTint = teamColors[player]
        hoveredDetails = unitDetails(kind, player)
        if paysLater and not shiftQueue:
          hoveredDetails.rows.add ("Click", "Queue unpaid")
          hoveredDetails.rows.add ("Training starts", "After construction")
        else:
          hoveredDetails.rows.add ("Click", "Pay now")
          hoveredDetails.rows.add ("Shift-click", "Pay when training starts")
        hoveredDetails.rows.add ("Right-click", "Remove one from queue")
    elif action.isSpellShortcut:
      const ManaHeaderHeight = 19'f32
      let
        spell = action.shortcutSpell
        portrait = sk.summonPortrait(player, spell)
        icon = if portrait.len > 0: portrait
          else: TemporaryResearchIcons[spellResearch(spell)]
        enabled = run.world.selectedSpellCaster(player, selectedIds, spell) !=
          NoEntity
      if portrait.len > 0:
        sk.drawTrainPortrait(slot, icon, teamColors[player], enabled, 0,
          modelPortrait = true, portraitTopPadding = ManaHeaderHeight)
        sk.drawCommandBorder(slot, enabled)
      else:
        sk.drawBuildPortrait(slot, icon, enabled)
      sk.hoverSound(slot, hoverCommands and enabled)
      sk.drawRect(slot.origin + vec2(2), vec2(slot.size.x - 4, ManaHeaderHeight),
        rgbx(12, 14, 20, 230))
      let
        cost = $spellMana(spell)
        textWidth = sk.getTextSize("Small", cost).x
        manaTint = rgbx(150, 188, 255, 255)
        iconSide = 16'f32
        gap = 2'f32
        left = slot.origin.x + (slot.size.x - iconSide - gap - textWidth) / 2
      sk.drawSprite("mana", vec2(left, slot.origin.y + 3), vec2(iconSide), manaTint)
      sk.drawLabel(cost, vec2(left + iconSide + gap, slot.origin.y + 2),
        vec2(textWidth, ManaHeaderHeight), manaTint, "Small")
      if hovered:
        hoveredTarget = spellTooltipTarget(spell, player)
        hoveredIcon = icon
        hoveredDetails = spellDetails(spell, player)
        let reason = run.world.shortcutBlockReason(player, commandIds, action)
        if reason.len > 0:
          hoveredDetails.rows.add ("Status", reason)
        elif not enabled:
          hoveredDetails.rows.add ("Status", "No eligible target or space")
    elif action.isTowerUpgradeShortcut:
      let
        kind = action.shortcutTowerUpgrade
        producer = run.world.selectedTowerUpgradeProducer(player, commandIds, kind,
          deferred = shiftQueue)
        site = run.world.previewWorld().productionSite(producer)
        reason = run.world.towerUpgradeBlockReason(player, producer, kind,
          deferred = shiftQueue)
        enabled = reason.len == 0
        icon = towerUpgradeIcon(player, kind)
        stats = towerUpgradeStats(kind)
      var remaining = 0'i32
      var total = stats.ticks
      let queuedHere = site.id != NoEntity and site.towerUpgradeTarget == kind and
        site.towerUpgradeTicks == 0
      if site.id != NoEntity and site.towerUpgradeTarget == kind and
          site.towerUpgradeTicks > 0:
        remaining = site.towerUpgradeTicks
        total = site.towerUpgradeTotal
      # Costs are in the tooltip so hovering leaves the portrait visible.
      sk.drawBuildPortrait(slot, icon, enabled or remaining > 0 or queuedHere,
        veilAlpha = 145)
      if remaining > 0:
        sk.drawProductionProgress(slot, remaining, total)
      elif queuedHere:
        sk.drawRect(slot.origin + vec2(2), slot.size - vec2(4),
          rgbx(119, 189, 240, 56))
        sk.drawTrainingFunding(slot, TrainingWaiting, false)
      sk.hoverSound(slot, hoverCommands and enabled)
      if hovered:
        if not shiftQueue and site.id != NoEntity and site.towerUpgradeTicks == 0 and
            site.towerUpgradeTarget == NoTowerUpgrade:
          shortfall = run.world.purchaseShortfall(player, stats.gold, stats.wood)
        hoveredTarget = towerUpgradeTooltipTarget(kind, player, producer)
        hoveredIcon = icon
        hoveredDetails = towerUpgradeDetails(kind, player)
        hoveredDetails.rows.add ("Status",
          if enabled: (if shiftQueue: "Queue upgrade" else: "Ready")
          else: reason)
        if remaining > 0:
          hoveredDetails.rows.add ("Remaining", tooltipSeconds(remaining))
    elif action in StanceActions:
      let
        (kind, tooltip, icon, label, caption, description) = case action
          of HoldPositionShortcut:
            (HoldPositionStance, HoldPositionCommandTooltip, "hold",
              "Hold position", "Hold pos.",
              "Attack enemies within range and hold this spot. Units with Dodge enabled return here after evading a catapult shot. Move and work orders still work.")
          of AutoRaiseShortcut:
            (AutoRaiseStance, AutoRaiseCommandTooltip, "skull",
              "Auto Raise", "Auto raise",
              "Automatically raise visible, ready corpses within six tiles after Raise Dead is researched. Costs 70 mana per corpse raised; no mana is spent on missing or blocked corpses. Does not move toward corpses or interrupt orders. Enabled for new Necrolytes. Auto Heal uses mana first when both toggles are on.")
          of AutoHealShortcut:
            (AutoHealStance, AutoHealCommandTooltip,
              TemporaryResearchIcons[FleshBindResearch],
              "Auto Heal", "Auto heal",
              "Automatically cast Flesh Bind on nearby injured friendly units, including allies and the caster. Uses mana and requires Flesh Bind research. Does not move toward patients or interrupt orders. Enabled for new Necrolytes.")
          of FireOnMoveShortcut:
            (FireOnMoveStance, FireOnMoveCommandTooltip, "bow",
              "Fire on the Move", "Move fire",
              "Attack enemies already in range during a Move order. Riders swing without stopping; ranged units briefly pause to shoot. Enabled for new Archers and Riders. Hold Fire suppresses these attacks.")
          of SelfPreservationShortcut:
            (SelfPreservationStance, SelfPreservationCommandTooltip, "defend",
              "Self Preservation", "Dodge",
              "Dodge visible friendly or enemy catapult shots, aiming 20% beyond the blast edge to allow for crowding. Units on Hold Position return to their spot after impact. Enabled by default.")
          else:
            (HoldFireStance, UnitFireModeTooltip, HoldFireIcon,
              "Hold fire", "Hold fire",
              "Stop automatic attacks. Explicit attack orders can still fire. This stance stays on until toggled off.")
        stance = run.world.selectedUnitStance(player, commandIds, kind)
        status = case stance
          of StanceOff: "Off"
          of StanceMixed: "Mixed"
          of StanceOn: "On"
      sk.drawStancePortrait(slot, icon, status, stance)
      sk.hoverSound(slot, hoverCommands)
      drawCommandCaption(slot, caption, true)
      if hovered:
        hoveredTarget = TooltipTarget(kind: tooltip, player: player)
        hoveredIcon = icon
        hoveredDetails = DetailTooltip(title: label,
          subtitle: if kind in {AutoHealStance, AutoRaiseStance}: "Selected Necrolytes"
            elif kind == FireOnMoveStance: "Selected ranged units and Riders"
            else: "Selected units",
          description: description,
          rows: @[("Current stance", status),
            ("Click", if stance == StanceOn: "Turn off" else: "Turn on")])
    elif action == AttackGroundShortcut:
      let icon = "attack"
      sk.drawBuildPortrait(slot, icon, true)
      sk.hoverSound(slot, hoverCommands)
      drawCommandCaption(slot, "Attack ground", true)
      if hovered:
        hoveredTarget = TooltipTarget(kind: CatapultGroundCommandTooltip,
          player: player)
        hoveredIcon = icon
        hoveredDetails = DetailTooltip(title: "Attack ground",
          subtitle: "Selected catapults",
          description:
            "Click an impact point to fire there, even while holding fire. Manual shots can damage friendly units. Shift-click queues the shot.",
          rows: @[("Firing range", $CatapultMinRangeTiles & "-" &
            $unitOf(player, CatapultUnit).rangeTiles & " tiles")])
    elif action == RepairShortcut:
      sk.drawBuildPortrait(slot, RepairOrderIcon, true)
      sk.hoverSound(slot, hoverCommands)
      if hovered:
        hoveredTarget = TooltipTarget(kind: RepairCommandTooltip, player: player)
        hoveredIcon = RepairOrderIcon
        hoveredDetails.title = "Repair building"
        hoveredDetails.subtitle = "Selected workers"
        hoveredDetails.description =
          "Choose one of your damaged completed buildings. Workers restore its health while spending gold and wood. You can also right-click the building."
        hoveredDetails.rows = @[
          ("Health restored", "Up to " & $WorkerRepairHp & " HP per payment"),
          ("Gold", $WorkerRepairGold & " per payment"),
          ("Wood", $WorkerRepairWood & " per payment")
        ]
        hoveredDetails.requirements =
          "An owned completed building with missing health. Repair stops when you cannot pay."
    elif action == CancelSiteShortcut:
      var hasUnfinishedBuilding = false
      for id in commandIds:
        let b = run.world.productionSite(id)
        if b.id != NoEntity and b.owner == player and b.state == BuildingUnderConstruction and
            run.world.hasBuilding(id):
          hasUnfinishedBuilding = true
          break
      sk.drawBuildPortrait(slot, "cancel", true, iconSize = CancelIconSize)
      sk.hoverSound(slot, hoverCommands)
      drawCommandCaption(slot,
        if hasUnfinishedBuilding: "Destroy" else: "Cancel", true)
      if hovered:
        hoveredTarget = TooltipTarget(kind: CancelCommandTooltip, player: player)
        hoveredIcon = "cancel"
        hoveredDetails.title =
          if hasUnfinishedBuilding: "Destroy building" else: "Cancel construction"
        hoveredDetails.subtitle = "Unfinished selected sites"
        hoveredDetails.description =
          if hasUnfinishedBuilding:
            "Destroy the selected unfinished building, release any worker inside, and refund 100% of its gold and wood."
          else:
            "Remove the selected building plans or unfinished buildings and refund any paid costs."
        var gold, wood: int32
        var sites, upgrades: int
        for id in commandIds:
          let b = run.world.productionSite(id)
          if b.id == NoEntity or b.owner != player or b.state == BuildingDying: continue
          if b.state == BuildingUnderConstruction:
            if run.world.hasBuilding(id) or run.world.blueprintPaid(b):
              let stats = BuildingTable[b.kind]
              gold += stats.gold
              wood += stats.wood
            inc sites
          elif b.towerUpgradeTicks > 0:
            inc upgrades
        if upgrades > 0:
          hoveredDetails.title = if sites > 0: "Cancel construction / upgrades"
            else: "Cancel Tower upgrade"
          hoveredDetails.subtitle = "Selected work in progress"
          hoveredDetails.description =
            "Stop selected Tower upgrades without a refund. Towers can choose a path again. Selected plans and unfinished buildings lose their site and return any paid costs."
        hoveredDetails.rows = @[("Gold refund", $gold), ("Wood refund", $wood)]
        if upgrades > 0:
          hoveredDetails.rows.add ("Upgrades canceled", $upgrades)
        hoveredDetails.requirements = "Owned building plans, unfinished buildings, or active Tower upgrades. Refunds are calculated when the command executes."
    elif action.isResearchShortcut:
      let kind = action.shortcutResearch
      let producer = run.world.selectedResearchProducer(player, commandIds, kind,
        deferred = shiftQueue)
      var card = run.world.researchCard(player, producer, kind, deferred = shiftQueue)
      if card.allowed and not run.world.canRequestResearch(player, producer, kind,
          deferred = shiftQueue):
        card.allowed = false
      let temporaryIcon = not sk.atlas.entries.hasKey(card.icon)
      if temporaryIcon: card.icon = TemporaryResearchIcons[kind]
      if not shiftQueue and (card.researchEnabled or (hovered and card.level < card.maxLevel and
          not card.active and not card.queued and
          not run.world.researchInProgress(player, kind))):
        shortfall = run.world.purchaseShortfall(player, card.gold, card.wood)
        if card.researchEnabled and shortfall != default(PurchaseShortfall):
          card.allowed = false
          card.reason = "Need resources"
      let site = run.world.previewWorld().productionSite(producer)
      var queuedHere = card.queued
      if not queuedHere and site.id != NoEntity:
        for order in site.researchQueue:
          if order.kind == kind:
            queuedHere = true
            break
      sk.drawBuildPortrait(slot, card.icon, card.researchEnabled or queuedHere,
        veilAlpha = 145)
      if queuedHere and not card.active:
        sk.drawRect(slot.origin + vec2(2), slot.size - vec2(4),
          rgbx(119, 189, 240, 56))
        sk.drawTrainingFunding(slot, TrainingWaiting, false)
      if canCommand:
        commandCardProducers = commandIds
        researchCards.add (slot, kind)
      sk.hoverSound(slot, hoverCommands and card.researchEnabled)
      if hovered:
        sk.drawTrainCosts(slot, card.gold, card.wood)
        hoveredTarget = TooltipTarget(kind: ResearchCommandTooltip,
          research: kind, producer: producer, player: player)
        hoveredIcon = card.icon
        hoveredDetails = researchDetails(kind, player, card, temporaryIcon)
    let
      keyAtBottom = action > BuildBlacksmithShortcut and
        action notin CatapultActions + StanceActions + footerActions and
        not action.isTowerUpgradeShortcut
      showCommandKey = action != CancelSiteShortcut or
        not currentShortcuts.queuedProductionUsesKey(palette, currentShortcuts[action])
    if showCommandKey:
      sk.drawCommandKey(commandKeyPanel(slot, keyAtBottom),
        currentShortcuts.commandKeyLabel(action, commandMenuArmed))
    if hovered:
      hoveredAnchor = slot
      hoveredDetails.showCostShortfalls(shortfall.gold, shortfall.wood)
      if showCommandKey:
        hoveredDetails.subtitle.add " / Shortcut: " & currentShortcuts[action]
      if action in BuildMenuActions:
        hoveredDetails.rows.add ("Build menu", currentShortcuts[BuildMenuShortcut])
    if canCommand and window.hudClicked(sk, slot):
      # The Worker menu stays open through placement and refused choices.
      discard performAudibleShortcut(run.world, player, commandIds, action,
        deferred = shiftQueue)
    if action in {TrainPeonShortcut .. TrainSummonShortcut}:
      let kind = UnitKind(action.ord - TrainPeonShortcut.ord)
      sk.drawTrainingCount(slot,
        run.world.selectedTrainingCount(player, commandIds, kind))

  if activeSiteBuilders.len > 0 and CancelSiteShortcut in palette:
    let slot = build.footer[1]
    sk.drawBuildPortrait(slot, StopOrderIcon, true, iconSize = StopIconSize)
    sk.hoverSound(slot, hoverCommands)
    drawCommandCaption(slot, "Cancel build", true)
    if sk.hovered(slot):
      hoveredAnchor = slot
      hoveredTarget = TooltipTarget(kind: CancelBuildWorkerCommandTooltip,
        player: player)
      hoveredIcon = StopOrderIcon
      hoveredDetails = DetailTooltip(title: "Cancel build",
        subtitle: "Worker inside construction",
        description: "Pop the worker out of this construction site without destroying the building.")
    if window.hudClicked(sk, slot):
      for builderId in activeSiteBuilders:
        queueCancel(player, builderId)
      playSound(CancelSound)

  if showAttackMove:
    let
      slot = build.slots[paletteIndex]
      key = actionLabel(AttackMoveInput)
      hasKey = key.len > 0 and key != "-"
      producerOnly = not run.world.hasSelectedMilitary(player, selectedIds)
      caption = if producerOnly: "Attack rally" else: "Attack"
    inc paletteIndex
    sk.drawBuildPortrait(slot, "attack", true)
    drawCommandCaption(slot, caption, true)
    if hasKey:
      sk.drawCommandKey(commandKeyPanel(slot, false), key)
    sk.hoverSound(slot, hoverCommands)
    if sk.hovered(slot):
      hoveredAnchor = slot
      hoveredTarget = TooltipTarget(kind: AttackMoveCommandTooltip,
        player: player)
      hoveredIcon = "attack"
      hoveredDetails =
        if producerOnly:
          DetailTooltip(title: "Attack-Move Rally",
            subtitle: "Selected production buildings",
            description: "Click ground, the minimap, or an enemy so newly trained units attack-move toward that destination.")
        else:
          DetailTooltip(title: "Attack",
            subtitle: "Selected units",
            description: "Click an enemy to attack it, or click ground or the minimap to attack-move there.")
      if hasKey:
        hoveredDetails.subtitle.add " / Shortcut: " & key
    if window.hudClicked(sk, slot):
      if run.world.armSelectedAttackMove(player, selectedIds):
        playSound(SelectSound)

  if showClearRally:
    let
      slot = build.slots[paletteIndex]
      enabled = ralliesToClear.len > 0
    inc paletteIndex
    sk.drawBuildPortrait(slot, "cancel", enabled, iconSize = CancelIconSize)
    drawCommandCaption(slot, "Clear rally", enabled)
    sk.hoverSound(slot, hoverCommands and enabled)
    if sk.hovered(slot):
      hoveredAnchor = slot
      hoveredTarget = TooltipTarget(kind: ClearRallyCommandTooltip,
        player: player)
      hoveredIcon = "cancel"
      hoveredDetails = DetailTooltip(title: "Clear Rally Point",
        subtitle: "Selected production buildings",
        description: "Remove the rally destination for newly trained units.")
    if enabled and window.hudClicked(sk, slot):
      for id in ralliesToClear:
        queueClearRally(player, id)
      playSound(CancelSound)

  if repeatProducers.len > 0:
    const icon = "loop"
    let
      slot = build.slots[paletteIndex]
      (stance, status) = if repeatingProducers == 0: (StanceOff, "Off")
        elif repeatingProducers == repeatProducers.len: (StanceOn, "On")
        else: (StanceMixed, "Mixed")
    sk.drawStancePortrait(slot, icon, status, stance)
    drawCommandCaption(slot, "Repeat", true)
    sk.hoverSound(slot, hoverCommands)
    if sk.hovered(slot):
      hoveredAnchor = slot
      hoveredTarget = TooltipTarget(kind: RepeatTrainingCommandTooltip, player: player)
      hoveredIcon = icon
      hoveredDetails = DetailTooltip(title: "Repeat training",
        subtitle: "Selected production buildings",
        description: "When a unit finishes training, add another unpaid copy to this building's queue.",
        rows: @[("Repeat", status)])
    if window.hudClicked(sk, slot):
      for id in repeatProducers:
        queueRepeatTraining(player, id, stance != StanceOn)
      playSound(SelectSound)

  if playbackControlsVisible():
    transport.drawTransport(
      sk,
      window,
      chrome.layout.transportPanel,
      actionCam,
      followSelection,
      addr statsState.toggled
    )


  sk.drawDebugMenu(window, network = networkStats)
  syncResultsDismissed()
  replayLoopCountdown = transport.loopHoldRemaining()
  statsState.syncDirector(actionCam, table,
    not humanCommunicationBlocksGameplay() and window.statsTabHeld)
  if run.replayMode and resultsDismissed:
    statsState.automatic = false
    statsState.automaticFinal = false
  else:
    statsState.automatic = statsState.automatic or resultsDialogVisible()
  if tooltipsBlocked or window.statsContains(sk.mousePos) or mouseOverDebugMenu(sk.mousePos):
    resetHudTooltips()
    hoveredTarget = NoTooltipTarget
  discard sk.drawCommandTooltip(commandHover, hoveredTarget, hoveredAnchor,
    chrome.layout.size, getMonoTime().ticks.float64 / 1_000_000_000.0,
    hoveredIcon, hoveredTint, hoveredDetails, avoid = chrome.build)
  sk.drawHumanCommunication(window, teamColors)

proc drawStatsOverlay*(
  sk: Silky,
  window: Window,
  teamColors: openArray[ColorRGBX]
) =
  ## Presents the permitted roster or statistics above the HUD.
  syncResultsDismissed()
  if humanCommunicationBlocksGameplay() and not resultsDialogVisible(): return
  if resultsDialogVisible(): statsState.automatic = true
  elif run != nil and run.replayMode and resultsDismissed:
    statsState.automatic = false
    statsState.automaticFinal = false
  let presentation = currentStatsOptions()
  sk.drawStatsOverlay(
    window,
    currentLayout(window),
    statsState,
    currentStats(teamColors),
    (if presentation.rosterOnly: default(MetricHistory) else: run.history),
    presentation,
    proc(panel: GameUiPanel) =
      ## Keeps match actions below the scores and outside their scroll area.
      if not matchResultsVisible(): return
      let
        network = hudResultsNetwork
        canReturn = network == nil or (network.client != nil and
          network.client.snapshot.phase in {rooms.Ended, rooms.Desynced, rooms.Lobby})
        canRematch = hudCanRematch and canReturn and (network == nil or
          network.client.snapshot.participant == network.client.participant)
        canReplay = if run.recorder != nil: run.recorder.data.hashes.len > 0
          else: run.replayPlayer.data.hashes.len > 0
        at = panel.origin + vec2(0, 12)
      if run.replayMode:
        if hudCanRematch:
          let width = (panel.size.x - 36) / 4
          if sk.lobbyButton("Return to lobby", at, width, enabled = canReturn):
            matchExitAction = ReturnToLobby
          if sk.lobbyButton("Rematch", at + vec2(width + 12, 0), width,
              enabled = canRematch):
            matchExitAction = Rematch
          if sk.lobbyButton("Replay again", at + vec2((width + 12) * 2, 0), width,
              enabled = canReplay):
            matchExitAction = ReplayAgain
          if sk.lobbyButton("Close", at + vec2((width + 12) * 3, 0), width):
            resultsDismissed = true
            statsState.toggled = false
            statsState.automatic = false
        else:
          let width = (panel.size.x - 24) / 3
          if sk.lobbyButton("Return to menu", at, width, enabled = canReturn):
            matchExitAction = ReturnToMenu
          if sk.lobbyButton("Replay again", at + vec2(width + 12, 0), width,
              enabled = canReplay):
            matchExitAction = ReplayAgain
          if sk.lobbyButton("Close", at + vec2((width + 12) * 2, 0), width):
            resultsDismissed = true
            statsState.toggled = false
            statsState.automatic = false
      else:
        let width = (panel.size.x - 24) / 3
        if sk.lobbyButton("Return to lobby", at, width, enabled = canReturn):
          matchExitAction = ReturnToLobby
        if sk.lobbyButton("Rematch", at + vec2(width + 12, 0), width,
            enabled = canRematch):
          matchExitAction = Rematch
        if sk.lobbyButton("Watch replay", at + vec2((width + 12) * 2, 0), width,
            enabled = canReplay):
          matchExitAction = WatchReplay
  )
