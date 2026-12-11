import ../ui/transitions
## Local and network matches share Tower Arena or the multiplayer ring.
import std/math
import ../core/sim, ../core/bots, ../core/eventtext, ../core/replays, ../scene/ring
export ring

const
  HandSpread = 5.0'f32
    ## How wide a hand may fan: it stays between the deck and discard pads.
  BoardSpread = 6.0'f32
    ## How wide a board row may spread across its balcony.
  BoardSpacing = 1.65'f32
    ## The widest gap between neighbouring cards on a board row.

type
  MultiplayerMatch* = object
    game*: GameState
    initialSeats*: seq[Seat]
    seed*: int64
    when not defined(emscripten):
      setupMessages*: seq[ReplayAction]
    humanSeat*: int  ## -1 when every seat is a bot and we spectate.
    bots*: seq[BotVm]  ## One per seat; nil for the human's.

template seats*(match: MultiplayerMatch): untyped =
  ## One PlayerState per seat, in seat order.
  match.game.players

proc current*(match: MultiplayerMatch): int =
  match.game.currentPlayer

proc turnNumber*(match: MultiplayerMatch): int =
  match.game.turnNumber

proc newMultiplayerMatch*(seats: openArray[Seat], humanSeat: int,
    seed: int64, botSources: openArray[string] = [],
    botsChoose = false, output: PrintProc = nil): MultiplayerMatch =
  ## The seats dealt by the core. The last seat standing wins. Every seat
  ## but the human's runs a bot script, taken from `botSources` in turn
  ## (repeating); with none, those seats don't act. With `botsChoose`, each
  ## bot's own setup picks its class and deck instead of its seat's.
  result.humanSeat = humanSeat
  var sources = newSeq[string](seats.len)
  if botSources.len > 0:
    var next = 0
    for seat in 0 ..< seats.len:
      if seat != humanSeat:
        sources[seat] = botSources[next mod botSources.len]
        inc next
  result.bots = loadBots(sources)
  for bot in result.bots:
    if bot != nil:
      bot.output = output
  var selected = @seats
  when not defined(emscripten):
    var setupMessages: seq[ReplayAction]
  if botsChoose:
    for seat in 0 ..< selected.len:
      if seat != humanSeat and result.bots[seat] != nil:
        when not defined(emscripten):
          let
            bot = result.bots[seat]
            previous = bot.onSendChat
          bot.onSendChat = proc(sender, target: int,
              text: openArray[char]): int32 =
            ## Retains setup admissions until the selected decks are recorded.
            result = sendChat(sender, target, text)
            if result > 0:
              var message = ""
              for character in text:
                message.add character
              setupMessages.add ReplayAction(kind: ActionMailbox,
                playerId: sender.int32, target: target.int32, text: message)
          defer:
            bot.onSendChat = previous
        selected[seat] = result.bots[seat].setupSeat(selected.len, seed)
        for problem in result.bots[seat].deckProblems:
          stderr.writeLine "Player ", seat + 1, " has an illegal deck: ",
            problem
  for bot in result.bots:
    bot.ensureSeed(seed)
  result.initialSeats = selected
  result.seed = seed
  when not defined(emscripten):
    result.setupMessages = setupMessages
  result.game = newGame(selected, seed, recordEvents = true)

proc newMultiplayerMatch*(classes: openArray[HeroClass], humanSeat: int,
    seed: int64, botSources: openArray[string] = []): MultiplayerMatch =
  ## Every seat with its class's precon.
  var seats: seq[Seat]
  for heroClass in classes:
    seats.add precon(heroClass)
  newMultiplayerMatch(seats, humanSeat, seed, botSources)

proc humanTurn*(match: MultiplayerMatch): bool =
  ## The living human's turn: the dead can't act.
  match.humanSeat in 0 ..< match.game.playerCount and
    match.current == match.humanSeat and not match.game.gameOver and
    not match.game.dead(match.humanSeat)

proc humanActs*(match: MultiplayerMatch): bool =
  ## The human must act now: on their turn, or answering their own discard
  ## or trigger.
  match.humanSeat in 0 ..< match.game.playerCount and
    match.game.actingPlayer() == match.humanSeat and
    not match.game.gameOver and not match.game.dead(match.humanSeat)

proc viewedSeat*(match: MultiplayerMatch): int =
  ## The balcony in front of the camera: the human's, or whoever's turn it
  ## is when we spectate.
  if match.humanSeat >= 0: match.humanSeat else: match.current

proc turnLabel*(match: MultiplayerMatch,
    names: openArray[string] = []): string =
  ## Whose turn it is, in the duel's words.
  if match.game.gameOver: "MATCH COMPLETE"
  elif match.current in 0 ..< names.len:
    match.game.playerName(match.current, names) & "'s turn"
  elif match.humanTurn: "YOUR TURN"
  else: "PLAYER " & $(match.current + 1) & "'S TURN"

proc turnStatus*(match: MultiplayerMatch,
    names: openArray[string] = []): string =
  ## Describes the current turn or winner with the public seat name.
  if match.game.gameOver:
    if match.game.winner == match.humanSeat: "You are the last one standing."
    else: match.game.playerName(match.game.winner, names) &
      " is the last one standing."
  elif match.humanSeat in 0 ..< match.game.playerCount and
      match.game.dead(match.humanSeat):
    "You are dead. Watching the match..."
  elif match.humanSeat < 0: "Watching bot match..."
  elif match.humanTurn: "Your turn. Select a card to play."
  else: match.game.playerName(match.current, names) & " is thinking..."

proc endTurn*(match: var MultiplayerMatch): bool =
  ## The core's turn change: the turn's end-of-turn triggers fire, then the
  ## next seat gains energy, draws, and its start-of-turn triggers fire.
  ## False when the turn can't end yet, or its end waits on a choice.
  let before = match.game.turnNumber
  match.game.finishTurn()
  match.game.turnNumber != before

proc skipDeadTurn*(match: var MultiplayerMatch): bool =
  ## Ends the turn of a player who died during it. True when it passed.
  if match.game.gameOver or not match.game.dead(match.current):
    return false
  match.endTurn()

when not defined(headless):
  import std/[options, os, random, times]
  when defined(takeScreenshot):
    import std/strutils
  when defined(emscripten) or defined(takeScreenshot):
    import std/strformat
  import opengl, silky, vmath, windy
  import ../app, ../bench, ../ui/hud, ../scene/table, ../play,
    ../scene/cardrenderer,
    ../vfx/vfxrenderer, ../scene/post, ../scene/courtyard, ../scene/towerarena,
    ../scene/heroes, ../ui/tuning, ../ui/matchmenu, ../ui/controls, ../audios,
    ../net/multiplayer as networkplay
  import polyworld/[characters, chrome, connections, menus, player,
    roomclients, sounds, viewers]
  import polyworld/rooms except Seat
  import ../replayer
  when defined(emscripten):
    import ../net/web
  else:
    import polyworld/displays
  when PostPanelControls:
    import ../ui/postpanel

  proc place(balcony: PlayerBalcony, local: CardPose): CardPose =
    ## A pose on a balcony, given in its local frame.
    result = local
    result.position = balcony.toWorld(local.position)
    result.frameYaw = balcony.yaw

  proc deckPose(balcony: PlayerBalcony): CardPose =
    balcony.place(CardPose(position: balcony.deckZone +
      vec3(0, CardHeight * 0.5'f32, 0)))

  proc discardPose(balcony: PlayerBalcony): CardPose =
    balcony.place(CardPose(position: balcony.discardZone +
      vec3(0, CardHeight * 0.5'f32, 0)))

  proc boardPoses(balcony: PlayerBalcony, count: int): seq[CardPose] =
    ## A row across the balcony's board zone, facing its owner.
    if count <= 0:
      return
    let
      spacing =
        if count == 1: 0.0'f32
        else: min(BoardSpacing, BoardSpread / (count - 1).float32)
      start = -spacing * (count - 1).float32 * 0.5'f32
      # A crowded row overlaps: each card lies a little over the one before.
      lift = if spacing < CardWidth: RowOverlapLift else: 0'f32
    for i in 0 ..< count:
      result.add balcony.place(CardPose(position: balcony.boardZone +
        vec3(start + spacing * i.float32,
          CardHeight * 0.5'f32 + lift * i.float32, 0)))

  proc handPoses(layout: MultiplayerLayout, view: MultiplayerView,
      viewedSeat, seat, count: int): seq[CardPose] =
    ## The viewed balcony is turned to P1's place, so its near hand faces
    ## the camera from there. The others keep their tuned place, flipped
    ## over so the table sees only their backs.
    let
      balcony = layout.balconies[seat]
      camera = layout.balconies[0].toLocal(view.camera.eye)
      near = seat == viewedSeat
      hand = if near: view.nearHand else: view.farHand
      pitch =
        if near: arctan2(camera.z - hand.distance, camera.y - hand.height) +
          hand.pitch
        else: MultiplayerHandPitch + hand.pitch
    for fanned in fanPoses(count, vec3(hand.lateral, hand.height,
        hand.distance), pitch, 1, hand.yaw, view.handRoll,
        HandSpread * (if near: view.handFit else: 1)):
      var pose = fanned
      if not near:
        # Same place, other side up, so the table sees only backs. Written
        # as a half turn flat on the table plus the tilt, not as a roll, so
        # a card flying in from the deck turns around without flipping over.
        pose.pitch = fanned.pitch - PI.float32
        pose.yaw = -fanned.yaw - PI.float32
      result.add balcony.place(pose)

  proc seatTable*(layout: MultiplayerLayout, view: MultiplayerView,
      viewedSeat, humanSeat: int, hideHands = false): TableLayout =
    ## Where the shared table puts every seat's cards and hero: on its own
    ## balcony, in the ring's frame, each card facing its owner. Draw and
    ## hit-test it through stageRotation, like the balconies. Only the
    ## viewed hand is face up, and only the human's draws fly face up.
    TableLayout(
      handPoses: proc(player, count: int): seq[CardPose] =
        handPoses(layout, view, viewedSeat, player, count),
      boardPoses: proc(player, count: int): seq[CardPose] =
        layout.balconies[player].boardPoses(count),
      deckPose: proc(player: int): CardPose =
        layout.balconies[player].deckPose,
      discardPose: proc(player: int): CardPose =
        layout.balconies[player].discardPose,
      spellPose: proc(player: int): CardPose =
        ## Floating over the balcony, just past its board row.
        layout.balconies[player].place(CardPose(
          position: layout.balconies[player].boardZone +
            vec3(0, 1.6'f32, -0.9'f32))),
      heroPosition: proc(player: int): Vec3 =
        layout.balconies[player].toWorld(layout.balconies[player].heroZone),
      handVisible: proc(player: int): bool =
        not hideHands and player == viewedSeat,
      drawVisible: proc(player: int): bool =
        player == humanSeat,
      overBoard: proc(point: Vec3): bool =
        length(vec2(point.x, point.z)) <= layout.outerRadius)

  proc runMultiplayer*(app: App) =
    ## Presents two players in Tower Arena and larger matches on the ring.
    ## Each human faces their own seat; spectators follow the active seat.
    bindApp(app)
    if app.network != nil:
      app.validateNetworkLaunch()
    when not defined(emscripten):
      app.useReplayRecording()
    let
      online = app.network != nil
      playerCount =
        if online: app.network.game.playerCount
        elif app.configuredSeats.len > 0: app.configuredSeats.len
        else: sessionOptions.playerCount
      towerArena = playerCount == 2
      layout = buildMultiplayerLayout(playerCount)
      names = if app.replay != nil: app.replay.playerNames()
        elif online: app.network.playerNames
        else: app.playerNames
    app.setBattlefield(playerCount)
    var
      previewTime = 0.0'f32
      hudTime = 0.0'f
      previewLastFrame = epochTime()
      terminalLog: LogReader  ## Where the terminal's printout of events is.
      seatRng =
        if sessionOptions.seedGiven or captureActive():
          initRand(sessionOptions.seed)
        else: initRand()
      match: MultiplayerMatch
      menu = MatchMenu(paused: not online and app.replay == nil and
        sessionOptions.common.pauseOnStart)
      play = initTablePlay()
      networkTable: TableLayout
      networkBlocked = false
      networkNotice = false  ## The status shows a network notice.
      choosingClasses = true
      botClassWait = 1.5'f32
      orbit = initSeatOrbit(layout.balconies[0].yaw)
      openingDraw = false  ## Every seat's opening hand should fly in.
      botClock = initBotClock()
      botSources: seq[string]
        ## The bot scripts for the seats that aren't the human's, taken in
        ## turn: the --bot scripts, else the reference bot.
      uiCapturesMouse = false  ## The pointer is over a tuning window.
      battleInputEnabled = true
      chooseCanceled = false  ## The choose screen's button, clicked last frame.
    when defined(takeScreenshot):
      var playDemoDone = false
    template gamePressed(button: Button): bool =
      ## A press the table should react to (not one meant for a window).
      battleInputEnabled and window.battlePressed(button) and not uiCapturesMouse and
        not menu.visible and not menu.battlePaused and not networkBlocked
    proc startMatch(human: Option[Seat]) =
      ## The human's seat, if they play, and every bot's own pick.
      var seats = newSeq[Seat](layout.playerCount)
      for seat in seats.mitems:
        seat = precon(Archer)
      if human.isSome:
        seats[max(sessionOptions.common.playerSlot.int - 1, 0)] = human.get
      choosingClasses = false
      match = newMultiplayerMatch(seats,
        humanSeat = if human.isSome:
          max(sessionOptions.common.playerSlot.int - 1, 0) else: -1,
        seed = if sessionOptions.seedGiven: sessionOptions.seed
          else: seatRng.rand(high(int32)).int64,
        botSources = botSources, botsChoose = true,
        output = sessionOptions.launchBotPrinter())
      when not defined(emscripten):
        play.recorder = app.beginReplayRecording(
          match.initialSeats, match.seed, match.setupMessages)
      botClock = initBotClock()
      orbit = initSeatOrbit(layout.balconies[match.viewedSeat].yaw)
      play.resetTable()
      play.animations.setLen(0)
      play.statusMessage = match.turnStatus(names)
      # As in the duel, every seat's hand is dealt card by card.
      openingDraw = true
    proc turnPassed() =
      orbit.aimAt(layout.balconies[match.viewedSeat].yaw)
      play.statusMessage = match.turnStatus(names)
    for path in sessionOptions.botPaths:
      botSources.add readFile(path)
    if botSources.len == 0:
      botSources = defaultBotSources(appDir)
    if online:
      for bot in app.network.bots:
        if bot != nil:
          bot.output = sessionOptions.launchBotPrinter()
      when not defined(emscripten):
        app.useReplayRecording(app.network.recorder)
      app.network.automaticBots = false
      choosingClasses = false
      match = MultiplayerMatch(game: app.network.game,
        humanSeat: app.network.humanSeat)
      orbit = initSeatOrbit(layout.balconies[match.viewedSeat].yaw)
      play.statusMessage = match.turnStatus(names)
      play.submitAction = proc(action: ReplayAction): bool =
        ## Send an intent without applying it to the local game.
        app.network.submitAction(action)
      app.network.onAction = proc(before, after: GameState,
          action: ReplayAction) =
        ## Animate only actions accepted in the relay's confirmed order.
        match.game = after
        # The human's own minion or trinket already showed entering play.
        let placedId =
          if play.pendingPreview.isSome and
              action.playerId.int == match.humanSeat:
            play.pendingSourceId
          else: 0
        play.stopTargeting()
        play.tossPicking = false
        play.selectedAttackers.setLen(0)
        if app.network.client.catchingUp:
          play.silenceAudioThrough(after)
        else:
          if action.kind in [ActionAttack, ActionMultiAttack] and
              action.choices.len > 0:
            # Only the attacker's own client sends the ones a choice held.
            play.showAttack(before, networkTable, action.attackers,
              action.choices[0].toChoice,
              resumable = action.playerId.int == match.humanSeat)
          elif action.kind == ActionPlayCard:
            play.animateTransition(networkTable, before, after,
              action.choices.toChoices, action.handIndex.int, placedId)
          play.addActionArrows(networkTable, before, after, action)
        turnPassed()
      openingDraw = true
    elif app.configuredSeats.len > 0:
      choosingClasses = false
      let seed = if sessionOptions.seedGiven: sessionOptions.seed
        else: seatRng.rand(high(int32)).int64
      match = MultiplayerMatch(
        game: newGame(app.configuredSeats, seed, recordEvents = true),
        initialSeats: app.configuredSeats,
        seed: seed,
        humanSeat: app.configuredHumanSeat,
        bots: loadBots(app.configuredBotSources))
      when not defined(emscripten):
        play.recorder = app.beginReplayRecording(match.initialSeats, seed)
      for bot in match.bots:
        if bot != nil:
          bot.output = sessionOptions.launchBotPrinter()
        bot.ensureSeed(seed)
      orbit = initSeatOrbit(layout.balconies[match.viewedSeat].yaw)
      play.statusMessage = match.turnStatus(names)
      openingDraw = true
    elif app.humanSeat.isSome:
      # The human brought a deck: no class to choose.
      startMatch(app.humanSeat)
    elif getEnv("CAC_AUTOSTART") == "1":
      # As the duel's autostart, the human plays the Archer precon.
      startMatch(if sessionOptions.human: some(precon(Archer))
        else: none(Seat))
    if app.replay != nil:
      # A recorded match: its classes and deal, played back on the ring.
      choosingClasses = false
      match = MultiplayerMatch(game: app.replay.newReplayGame(),
        humanSeat: -1)
      orbit = initSeatOrbit(layout.balconies[match.viewedSeat].yaw)
      play.resetTable()
      play.statusMessage =
        app.replay.playerName(match.current) & " begins."
      app.replay.transport.playing = not sessionOptions.common.pauseOnStart
      app.replay.transport.setPlaybackSpeed(max(sessionOptions.common.speed, 1))
      openingDraw = true
    var
      previewScreenshotFrame = 0
      handLifts: seq[float32]
        ## The viewed hand as last drawn, for the next frame's hit test.
      handFit = 1'f32
        ## How wide the viewed hand fans (see fitHand), fitted to the last
        ## frame's camera.
    when defined(cacLayoutTuning):
      # The duel's layout keys: the viewed seat's hand is the player's one
      # and every other balcony's is an opponent's. Enter prints a row.
      var
        tuner = LayoutTuner()
        towerView = DefaultTowerArenaView
        previewView = layout.multiplayerView(
          window.size.x.float32 / max(window.size.y.float32, 1))
      if towerArena:
        tuner.announce([tuningTarget("player's hand", towerView.nearHand),
          tuningTarget("opponent's hand", towerView.farHand),
          tuningTarget("camera", towerView.camera)])
      else:
        tuner.announce([tuningTarget("player's hand", previewView.nearHand),
          tuningTarget("opponent's hand", previewView.farHand),
          tuningTarget("camera", previewView.camera)])
    else:
      var towerView = DefaultTowerArenaView
    window.onButtonPress = proc(button: Button) =
      ## Keep the shared UI size shortcuts available during a battle.
      discard window.scaleKey(button, app.preferences, sk.uiScale, AppName)
    window.onFrame = proc() =
      when not defined(takeScreenshot):
        if app.screenFade.drawActive(window.size, epochTime()):
          window.presentFrame(framePaceHz)
          return
      app.beginCaptureFrame()
      when not defined(emscripten):
        window.updateWindowSettings()
      updateSounds()
      benchBeginFrame()
      var previewDt = frameDelta(previewLastFrame)
      hudTime += previewDt
      let menuWasVisible = menu.visible
      menu.handleEscape(app, play.pendingTargeting or
        play.selectedAttackers.len > 0)
      battleInputEnabled = not menuWasVisible and not menu.visible
      if app.atLaunchTickLimit():
        menu.paused = true
        battleInputEnabled = false
        play.statusMessage = "Tick limit reached."
      let audible = window.focused and not captureActive() and
        not menu.visible and not menu.battlePaused and
        (app.replay == nil or (app.replay.transport.playing and
          app.replay.timeScale == 1 and app.replay.transport.targetTick < 0 and
          app.replay.transport.restoreTick < 0))
      let networkAudible = audible and
        (not online or (app.network.client.connected and
          app.network.client.welcomed and not app.network.client.catchingUp and
          not app.network.client.snapshot.flag))
      if not networkAudible and not play.audio.silent:
        stopSounds()
      play.setAudioEnabled(match.game, networkAudible)
      if not menuWasVisible and menu.visible:
        playSound(ClickSound)
      if menu.battlePaused and not online:
        previewDt = 0
      if app.replay != nil:
        previewDt *= app.replay.timeScale
      elif not online:
        previewDt *= max(sessionOptions.common.speed, 1).float32
      previewTime += previewDt
      play.animations.advanceAnimations(previewDt)
      play.discardFlights.advanceAnimations(previewDt)
      play.activeVfx.advance(previewDt)
      let aspect = window.size.x.float32 / max(window.size.y.float32, 1)
      when defined(cacLayoutTuning):
        if towerArena:
          tuner.tune(window, previewDt,
            [tuningTarget("player's hand", towerView.nearHand),
             tuningTarget("opponent's hand", towerView.farHand),
             tuningTarget("camera", towerView.camera)])
        else:
          tuner.tune(window, previewDt,
            [tuningTarget("player's hand", previewView.nearHand),
             tuningTarget("opponent's hand", previewView.farHand),
             tuningTarget("camera", previewView.camera)])
        if not towerArena and window.buttonPressed[KeyEnter]:
          echo previewView.tunedRow(layout.playerCount)
      else:
        var previewView = layout.multiplayerView(aspect)
      towerView.handFit = handFit
      previewView.handFit = handFit
      if choosingClasses:
        if not sessionOptions.human:
          botClassWait -= previewDt
          if botClassWait <= 0:
            startMatch(none(Seat))
      sk.uiScale = if choosingClasses: classSelectionScale()
        else: hudScale(window)
      sk.mousePos = window.mousePos.vec2 / max(sk.uiScale, 0.01'f32)
      when PostPanelControls:
        uiCapturesMouse = mouseOverPostPanel(sk.mousePos)
      var table: TableLayout
      if towerArena:
        table = towerTable(proc(): TowerArenaView = towerView,
          proc(): int = match.viewedSeat)
        table.handVisible = proc(player: int): bool =
          (not online or match.humanSeat >= 0) and player == match.viewedSeat
        table.drawVisible = proc(player: int): bool =
          player == match.humanSeat
      else:
        table = seatTable(layout, previewView, match.viewedSeat,
          match.humanSeat, hideHands = online and match.humanSeat < 0)
      networkTable = table
      if online:
        app.connection.pump()
        if app.network.returnedToLobby:
          app.returnToMenu = true
        var packet: RoomMessage
        try:
          while app.network.canApplyTick(
              play.presentationIdle(match.game) and not play.attackActive) and
              app.connection.takeTick(packet, CacNetworkTickRate):
            app.network.applyPacket(packet)
          if not openingDraw and play.presentationIdle(match.game) and
              not play.attackActive:
            app.network.pumpBots()
        except RoomsError as error:
          app.network.abort(error.msg)
          app.network.client.error = error.msg
        let seatChanged = match.humanSeat != app.network.humanSeat
        if seatChanged:
          match.humanSeat = app.network.humanSeat
          play.stopTargeting()
          play.tossPicking = false
          play.selectedAttackers.setLen(0)
          play.stoppedAttackers.setLen(0)
        # A minion or trinket being played shows in play from the click:
        # while it is aimed, and until the relay applies the play.
        play.dropUnconfirmedPreview(app.network.pendingAction)
        match.game = play.targetingGame(app.network.game)
        if seatChanged:
          orbit.aimAt(layout.balconies[match.viewedSeat].yaw)
          if not towerArena:
            table = seatTable(layout, previewView, match.viewedSeat,
              match.humanSeat, hideHands = match.humanSeat < 0)
            networkTable = table
        let client = app.network.client
        networkBlocked = app.network.pendingAction or app.network.finished or
          not client.connected or not client.welcomed or
          client.catchingUp or client.snapshot.flag or
          client.error.len > 0 or client.snapshot.phase != Playing
        if not play.attackActive and play.presentationIdle(match.game) and
            not networkBlocked and match.humanActs:
          if match.game.pendingToss.count > 0 and not play.tossPicking:
            play.startTossPicking(match.game)
          elif match.game.pendingTriggers.len > 0 and not play.pendingTargeting:
            play.startTriggerTargeting(match.game)
        discard play.advanceAttack(match.game, previewDt)
        orbit.advance(previewDt)
        let notice =
          if client.error.len > 0:
            client.error & " (" & menuShortcut() & " opens the menu.)"
          elif not client.connected or not client.welcomed:
            app.connection.status()
          elif client.catchingUp:
            "Catching up with the match..."
          elif client.snapshot.flag:
            client.snapshot.detail
          elif app.network.finished and not match.game.gameOver:
            "Action limit reached. " & menuShortcut() & " opens the menu."
          elif client.snapshot.phase in {Ended, Desynced}:
            client.snapshot.detail & " (" & menuShortcut() & " opens the menu.)"
          elif app.network.pendingAction:
            "Waiting for the server to confirm your action..."
          elif match.humanSeat < 0:
            "Watching multiplayer match..."
          else: ""
        # The table's own answers to clicks ("Not enough energy...", what to
        # aim at) stay up until the next action or notice, as offline.
        if notice.len > 0:
          play.statusMessage = notice
          networkNotice = true
        elif networkNotice:
          play.statusMessage = match.turnStatus(names)
          networkNotice = false
      elif not choosingClasses and app.replay != nil:
        # The recording plays every seat; the ring turns to whoever acts.
        let viewed = match.viewedSeat
        if app.replay.update(play, match.game, table, previewDt) or
            match.viewedSeat != viewed:
          orbit.aimAt(layout.balconies[match.viewedSeat].yaw)
        orbit.advance(previewDt)
      elif not choosingClasses and not menu.battlePaused:
        # The bots play their seats, the same way they play the duel.
        if play.updateBots(match.game, table, match.bots, botClock,
            proc(): bool = match.humanActs, previewDt,
            proc(player: int): string = match.game.playerName(player, names)):
          # The status shows whose turn it is now, unless a script just
          # failed: its error line stays up.
          let message = play.statusMessage
          turnPassed()
          if botClock.scriptFailed:
            play.statusMessage = message
        if app.atLaunchTickLimit():
          menu.paused = true
          battleInputEnabled = false
          play.statusMessage = "Tick limit reached."
        if not menu.battlePaused and play.presentationIdle(match.game) and
            not play.attackActive and
            not match.game.gameOver and not match.game.waitingChoice and
            match.game.dead(match.current):
          when not defined(emscripten):
            let player = match.current
          let passed = match.skipDeadTurn()
          when not defined(emscripten):
            play.recordAccepted(match.game, ReplayAction(
              kind: ActionEndTurn, playerId: player.int32))
          if passed:
            turnPassed()
        for event in terminalLog.readNew(match.game):
          echo event.describe(names)
        orbit.advance(previewDt)
      if not choosingClasses and openingDraw:
        play.addOpeningHands(match.game, table)
        openingDraw = false
      when defined(takeScreenshot):
        # CAC_DEMO_MP_PLAY=target|bolt|sharpshooter|select|attack|fight: on
        # the human's turn, a Bear enters the board, then the named card is
        # played the way a click plays it (target: Bolt waits for a hero),
        # or a ready Bear is selected to attack (attack: seat 3's hero;
        # fight: seat 4's Footsoldier).
        let demo = getEnv("CAC_DEMO_MP_PLAY")
        if demo.len > 0 and not choosingClasses and not playDemoDone and
            match.humanSeat >= 0:
          playDemoDone = true
          template game: untyped = match.game
          while not match.humanTurn:
            discard match.endTurn()
          discard game.takeVisualEvents()
          play.animations.setLen(0)
          game.players[0].energy = 10
          game.players[0].totalEnergy = 10
          game.players[0].hand = @[baseCardNamed("Bear"),
            baseCardNamed("Bolt"), baseCardNamed("Sharpshooter")]
          game.players[2].board = @[MinionState(id: game.nextMinionId,
            owner: 2, card: baseCardNamed("Sniper"), currentToughness: 1)]
          inc game.nextMinionId
          discard play.playHandCard(game, table, 0)
          case demo
          of "target":
            discard play.playHandCard(game, table, 0)
          of "bolt":
            play.pendingCard = game.players[0].hand[0]
            play.pendingCardIndex = 0
            play.pendingChoices = game.availableChoices(0)
            play.pendingTargeting = true
            play.animations.setLen(0)
            discard game.playCard(0, heroChoice(2))
            play.stopTargeting()
          of "sharpshooter":
            discard play.playHandCard(game, table, 1)
          of "choose", "chosen":
            # Overcharge offers its branches on the ring; "chosen" plays
            # one, so every seat sees the branch that was taken.
            play.animations.setLen(0)
            game.players[0].hand = @[baseCardNamed("Overcharge")]
            discard play.playHandCard(game, table, 0)
            if demo == "chosen" and play.choosing:
              play.takePick(game, table, optionChoice(1))
              play.takePick(game, table,
                creatureChoice(2, game.players[2].board[0].id))
          of "death", "win":
            # Bolts at players at 2 life: one death, or every opponent.
            play.animations.setLen(0)
            let victims = if demo == "death": @[2] else: @[1, 2, 3]
            for seat in victims:
              game.players[seat].life = 2
              game.players[0].hand.add baseCardNamed("Bolt")
              discard game.playCard(game.players[0].hand.high,
                heroChoice(seat))
          of "select", "attack", "fight":
            # A second Bear, ready since last turn, and a Footsoldier on
            # the balcony to the right.
            let ready = game.nextMinionId
            game.players[0].board.add MinionState(id: ready, owner: 0,
              card: baseCardNamed("Bear"), currentToughness: 2,
              canAttack: true)
            let footsoldier = ready + 1
            game.players[3].board.add MinionState(id: footsoldier,
              owner: 3, card: baseCardNamed("Footsoldier"),
              currentToughness: 2)
            game.nextMinionId = ready + 2
            play.animations.setLen(0)
            play.selectedAttackers = @[ready]
            if demo == "attack":
              play.startAttack(game, table, @[ready], heroChoice(2))
            elif demo == "fight":
              play.startAttack(game, table, @[ready],
                creatureChoice(3, footsoldier))
          else: discard
      let
        cameraSide = if towerArena and not choosingClasses:
          towerSide(match.viewedSeat) else: 1.0'f
        camera = if towerArena: towerView.camera else: previewView.camera
        eye =
          if choosingClasses: classChoiceEye(aspect)
          elif towerArena: camera.seatEye(cameraSide)
          else: camera.eye
        target =
          if choosingClasses: classChoiceTarget
          elif towerArena: camera.seatTarget(cameraSide)
          else: camera.lookPoint
        view = lookAt(eye, target, vec3(0, 1, 0))
        farPlane = max(CameraFar, length(eye) * 3)
        projection = perspective(42.0'f32, aspect, CameraNear, farPlane)
        vp = projection * view
        classHover = if battleInputEnabled and choosingClasses and
            sessionOptions.human and not uiCapturesMouse:
          classSelectionHover(vp)
          else: none(HeroClass)
        # The balconies, their cards and heroes render through the stage
        # turn; the center island and the sky stay put.
        stageYaw = if choosingClasses or towerArena: 0'f else: orbit.yaw
        stage = stageRotation(stageYaw)
        stageView = view * stage
        stageVp = projection * stageView
        stageEye = (stage.inverse * vec4(eye.x, eye.y, eye.z, 1)).xyz
        environmentTime =
          when defined(takeScreenshot):
            parseFloat(getEnv("CAC_SCENE_TIME", $previewTime)).float32
          else: previewTime
      if not choosingClasses and match.viewedSeat >= 0:
        # The viewed hand fans only as wide as fits on screen, clear of
        # END TURN: on a narrow screen, its cards overlap more.
        let
          viewed = match.viewedSeat
          count = play.presentedHand(match.game, viewed).len
        handFit = fitHand(stageVp, HandMargin, endTurnCorner(window),
          proc(fit: float32): seq[CardPose] =
            if towerArena:
              var view = towerView
              view.handFit = fit
              view.handPoses(viewed, count, viewed)
            else:
              var view = previewView
              view.handFit = fit
              handPoses(layout, view, viewed, viewed, count),
          leftButton = menuCorner(window))
      var
        hoverIndex = -1
        chooseHover = -1
        hoveredTarget = Canceled
        hoveredBoard = Canceled
      if not choosingClasses and battleInputEnabled:
        template game: untyped = match.game
        # Answering what the end of your turn asked for ends it.
        let turnBefore = game.turnNumber
        # The choose screen covers the table: nothing under it is hovered.
        if play.choosing:
          discard
        elif play.tossPicking:
          let owner = game.pendingToss.player
          hoverIndex = hoveredCard(window, stageVp, game, table,
            handOwner = owner,
            lifts = if owner == match.viewedSeat: handLifts else: @[])
        elif not online or match.humanSeat >= 0:
          # Only the local human can inspect their hand during online play.
          hoverIndex = hoveredCard(window, stageVp, game, table,
            handOwner = match.viewedSeat, lifts = handLifts)
        if hoverIndex < 0 and not play.choosing:
          var boardChoices: seq[Choice]
          for owner in 0 ..< game.playerCount:
            for minion in game.players[owner].board:
              if not play.animations.boardCardSuppressed(minion.id) and
                  not play.queuedEvents.queuedSummon(minion.id):
                boardChoices.add creatureChoice(owner, minion.id)
          hoveredBoard = hoveredCreatureTarget(window, stageVp, game, play,
            table, boardChoices)
        let pick = gamePressed(MouseLeft) and
          not (match.humanSeat >= 0 and
            finishRect(window).contains(sk.mousePos)) and
          not menuButtonRect(window).contains(sk.mousePos)
        let cancel = gamePressed(KeyEscape) or gamePressed(MouseRight)
        if play.tossPicking and match.humanActs and
            play.presentationIdle(game) and not game.gameOver:
          play.updateTossPicking(game, hoverIndex,
            pick = gamePressed(MouseLeft), clear = cancel,
            overBoard = pick and mouseOverBoard(window, stageVp, table))
        elif match.humanTurn and play.presentationIdle(game) and
            not play.pendingTargeting and not play.attackActive and
            not game.gameOver:
          if hoverIndex >= 0 and pick:
            if play.playHandCard(game, table, hoverIndex):
              hoverIndex = -1
          else:
            # Pick one of your minions, then any opponent's minion or hero.
            play.updateAttack(game, table, window, stageVp, hoveredBoard,
              pick, cancel)
        elif match.humanActs and play.choosing and
            play.presentationIdle(game) and not game.gameOver:
          hoverIndex = -1
          chooseHover = hoveredChooseOption(sk, window,
            play.chooseOptions(game).len)
          if play.chooseStart <= 0:
            play.chooseStart = previewTime
          play.updateChoosing(game, table, chooseHover,
            pick = pick and chooseHover >= 0,
            # Only the button cancels: a click off the offered cards does
            # nothing. A right-click or Escape still do.
            cancel = (chooseCanceled and not menu.visible) or cancel,
            time = previewTime)
          if not play.choosing:
            play.chooseStart = 0
        elif match.humanActs and play.pendingTargeting and
            play.presentationIdle(game) and not game.gameOver:
          if pick and hoverIndex >= 0 and not play.aimingFromHand(hoverIndex):
            # Another card in hand: played instead of an aimed spell, or
            # told to wait for the card in play being aimed.
            if play.playHandCard(game, table, hoverIndex):
              hoverIndex = -1
          else:
            hoveredTarget = play.updateTargeting(game, table, window,
              stageVp, hoverIndex, pick, cancel)
        if game.turnNumber != turnBefore:
          turnPassed()
        when defined(takeScreenshot):
          if getEnv("CAC_CAPTURE_NO_HOVER") == "1":
            hoverIndex = -1
            hoveredBoard = Canceled
            hoveredTarget = Canceled
          elif getEnv("CAC_DEMO_CARD_HOVER") == "1" and
              match.current == match.viewedSeat and
              game.players[match.viewedSeat].hand.len > 0:
            hoverIndex = 0
      if not choosingClasses:
        let stillAudible = audible and
          (not online or (app.network.client.connected and
            app.network.client.welcomed and
            not app.network.client.catchingUp and
            not app.network.client.snapshot.flag))
        if not stillAudible and not play.audio.silent:
          stopSounds()
        play.setAudioEnabled(match.game, stillAudible)
        play.presentVisualEvents(match.game, table, previewTime)
        if online:
          # Presentation events are consumed once, outside the state hash.
          if play.pendingPreview.isNone:
            app.network.game.visualEvents = match.game.visualEvents
      var attackHoverTarget = Canceled
      let attackChoices =
        if choosingClasses: newSeq[Choice]()
        else: play.attackChoices(match.game)
      if battleInputEnabled and match.humanTurn and attackChoices.len > 0 and
          not play.pendingTargeting and play.presentationIdle(match.game):
        attackHoverTarget = hoveredWorldTarget(window, stageVp, match.game,
          play, table, attackChoices)
      let inspected =
        if not battleInputEnabled or choosingClasses or play.choosing or
            previewHidden():
          InspectedCard(power: -1, toughness: -1)
        else: inspectedCard(window, stageVp, match.game, play, table,
          hoverIndex,
          if play.tossPicking: match.game.pendingToss.player
          else: match.viewedSeat)
      if battleInputEnabled and window.buttonPressed[KeyF8]:
        post.settings.enabled = not post.settings.enabled
      when PostLayerControls:
        for layer in PostLayer:
          if battleInputEnabled and window.buttonPressed[PostLayerKeys[layer]]:
            post.layer = layer
            post.settings.enabled = true
      post.beginScene(window.size, CameraNear, farPlane)
      glClearColor(0.035, 0.045, 0.065, 1)
      glStencilMask(0xff)
      glClearStencil(0)
      glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT or GL_STENCIL_BUFFER_BIT)
      # Silky's frame starts here: it draws card faces into their textures as
      # the cards are built.
      let frameScreen = "Battle/" & menu.screenKey
      menu.beginFrame(app)
      solid.clear()
      cardSurfaces.clear()
      vfx.clear()
      if choosingClasses:
        selectionStage.draw(vp, eye, environmentTime, 1)
        selectionStage.drawSky(vp, eye, environmentTime, brightness = 0.22)
      else:
        courtyard.draw(vp, eye, environmentTime, cameraSide, stageYaw = stageYaw)
        courtyard.drawSky(vp, eye, environmentTime)
        benchStart(CardsBuild)
        handLifts = play.handLifts(match.game, match.viewedSeat, hoverIndex)
        addTableCards(solid, cardSurfaces, vfx, sk, play, match.game, table,
          previewTime, match.viewedSeat, hoverIndex, hoveredBoard,
          match.humanTurn, attackChoices, play.selectedAttackers,
          play.lungingMinions(), eye)
        addAttackCard(solid, cardSurfaces, vfx, sk, play, match.game, table,
          previewTime)
        benchStop(CardsBuild)
        solid.draw(stageVp)
        benchStart(CardsDraw)
        cardSurfaces.draw(sk, stageVp)
        benchStop(CardsDraw)
      beginCharacters(scene, window, stageView, projection, stageEye)
      scene.lightLikeCourtyard(cameraSide)
      if choosingClasses:
        drawClassHeroes(classHover, previewTime, eye)
      else:
        glEnable(GL_STENCIL_TEST)
        glStencilOp(GL_KEEP, GL_KEEP, GL_REPLACE)
        for balcony in layout.balconies:
          let
            seat = balcony.playerIndex
            heroClass = match.seats[seat].heroClass
            model = seat mod HeroSeats
            look = play.heroLook(match.game, seat, hoveredTarget,
              attackChoices, attackHoverTarget)
          glStencilFunc(GL_ALWAYS, (seat + 1).GLint, 0xff)
          if look.targetable:
            vfx.addTargetRing(table.heroPosition(seat) + vec3(0, 0.04, 0),
              stageEye, 0.95, if look.hovered: 1.1'f32 else: 0.28'f32)
          let pose = heroClip(model, heroClass,
            play.deathClock(match.game, seat, previewTime), environmentTime)
          drawCharacter(scene, models[model][heroClass],
            table.heroPosition(seat), PI.float32 - balcony.yaw,
            pose.clip, pose.time,
            tint = look.tint, sizeFactor = look.sizeFactor)
      finishCharacters(scene)
      glDisable(GL_STENCIL_TEST)
      if post.beginMaterialNormals():
        if choosingClasses:
          selectionStage.draw(vp, eye, environmentTime, 1,
            normalsOnly = true, normalView = view)
        else:
          courtyard.draw(vp, eye, environmentTime, cameraSide,
            normalsOnly = true, normalView = view, stageYaw = stageYaw)
        post.endMaterialNormals()
      post.applyOcclusion(projection)
      let panelsBottom =
        if match.humanSeat >= 0: finishRect(window).origin.y - 18
        elif app.replay != nil: hudSize(window).y - ReplayBarHeight - 18
        else: hudSize(window).y - 18
      let readingRect = if towerArena: cardReadingRect(window)
        else: cardReadingColumnRect(window, panelsBottom)
      if not choosingClasses:
        for seat in 0 ..< match.seats.len:
          vfx.drawCharacterFlash(seat + 1,
            play.activeVfx.flashStrength(heroChoice(seat)))
        vfx.addAttackRing(play, stageEye)
        vfx.addTargetingArrow(play, match.game, table, window, stageVp,
          hoveredTarget, stageEye, hudTime)
        vfx.addEffects(play.activeVfx, stageEye)
        vfx.draw(stageVp)
        if not towerArena and not menu.visible and not inspected.found:
          # The current player's panel glows like a hovered card. The
          # panels and their glow hide while the inspector is open.
          vfx.clear()
          vfx.addHudHalo(window, matchPlayerPanelColumnRect(window,
            match.seats.len, match.current, panelsBottom), hudTime)
          vfx.draw(hudHaloProjection(window.size.vec2), depthTest = false)
      elif classHover.isSome:
        vfx.draw(vp)
      post.present(window.size, app.captureFramebuffer)

      glDisable(GL_DEPTH_TEST)
      glDisable(GL_CULL_FACE)
      glDisable(GL_BLEND)
      when not defined(emscripten):
        glDisable(GL_MULTISAMPLE)
      glActiveTexture(GL_TEXTURE0)
      glBindTexture(GL_TEXTURE_2D, sk.atlasTextureId())
      benchStart(Ui)
      chooseCanceled = false
      if not menu.visible:
        if choosingClasses:
          let picked = classSelection(vp, sessionOptions.human,
            battleInputEnabled and not uiCapturesMouse and not menu.battlePaused)
          if picked.isSome:
            startMatch(some(precon(picked.get)))
        else:
          if towerArena:
            for seat in 0 .. 1:
              sk.drawMatchPlayerPanel(window, match.game, seat,
                match.humanSeat >= 0, hudTime, names)
          elif not inspected.found:
            sk.drawMatchPlayerPanelColumn(window, match.seats, match.current,
              match.humanSeat, panelsBottom, hudTime, names)
          if inspected.found:
            discard sk.drawCardReading(
              readingRect, inspected.card,
              inspected.power, inspected.toughness, inspected.rules,
              inspected.extraCost, hintStyle = AmethystCardHints, hintViewport = hudSize(window))
          let
            columnX = matchPlayerPanelColumnX(window)
            centerX = if towerArena: hudSize(window).x * 0.5'f
              else: columnX * 0.5'f
            statusWidth = if towerArena:
              hudSize(window).x - (MatchPlayerPanelWidth + 52) * 2
              else: columnX - 104
          sk.drawMatchTurnHeader(
            centerX,
            min(920'f, statusWidth),
            match.turnNumber,
            match.turnLabel(names),
            match.humanTurn
          )
          chooseCanceled =
            if play.choosing:
              drawChooseScreen(sk, window, play.pendingCard,
                play.chooseOptions(match.game), chooseHover, play.choosePicked,
                appear = previewTime - play.chooseStart,
                sincePick = previewTime - play.choosePickedAt)
            else:
              false
          sk.drawMatchContext(centerX, min(920'f32, statusWidth), play, match.game)
          if battleInputEnabled and not play.choosing and not uiCapturesMouse and
              not previewHidden():
            sk.drawPileTooltip(window, hoveredPile(window, stageVp, match.game,
              play, table, viewer = match.viewedSeat, hoverIndex = hoverIndex,
              hoveredBoard = hoveredBoard, attackChoices = attackChoices),
              stageVp, avoid = readingRect,
              avoiding = inspected.found)
          if not play.attackActive:
            sk.drawMatchResult(window, play, match.game, match.humanSeat,
              centerX, names)
          if app.replay == nil:
            if sk.drawMatchMenuButton(window, inputEnabled = not menu.visible):
              menu.open(app)
        if not choosingClasses and match.humanSeat >= 0:
          let
            yourTurn = match.humanTurn
            canFinish = yourTurn and battleInputEnabled and not menu.battlePaused and
              not networkBlocked and not match.game.waitingChoice and
              not play.pendingTargeting and not play.attackActive and
              not match.game.gameOver and play.presentationIdle(match.game) and
              not openingDraw
            # Once it is over, the button leaves: as the menu's last one does.
            canLeave = match.game.gameOver and not menu.visible and
              play.presentationIdle(match.game)
          if drawMatchEndTurnButton(sk, window,
              (if match.game.gameOver:
                 (if online: "Leave match" else: "Main menu")
               elif yourTurn: "End turn" else: "Waiting"),
              enabled = yourTurn or match.game.gameOver,
              inputEnabled = canFinish or canLeave):
            play.audio.queueSound(ClickSound)
            if canLeave:
              menu.leave(app)
            else:
              play.stopTargeting()
              play.selectedAttackers.setLen(0)
              if online:
                discard app.network.submitAction(ReplayAction(
                  kind: ActionEndTurn, playerId: match.humanSeat.int32))
              else:
                when not defined(emscripten):
                  let player = match.current
                let passed = match.endTurn()
                when not defined(emscripten):
                  play.recordAccepted(match.game, ReplayAction(
                    kind: ActionEndTurn, playerId: player.int32))
                if passed:
                  turnPassed()
      when defined(emscripten):
        # The same summary as the duel's, one line per seat.
        var summary = &"Multiplayer match: {layout.playerCount} players. " &
          (if towerArena: "Tower Arena. " else: "Ring Arena. ") &
          (if app.replay != nil: "Replay. "
           elif (if choosingClasses: sessionOptions.human
                 else: match.humanSeat >= 0): "Human player. "
           else: "Bot match. ") &
          (if choosingClasses:
            (if sessionOptions.human: "Choose your class."
             else: "Bots are choosing classes...")
           else: play.statusMessage)
        if not choosingClasses:
          template game: untyped = match.game
          summary.add &" Turn {match.turnNumber}. " &
            (if names.len > 0:
              "Active " & game.playerName(match.current, names)
            else:
              "Active player " & $(match.current + 1)) & "."
          for seat, player in game.players:
            summary.add " " & game.playerName(seat, names) &
              " " & player.heroClass.className() &
              (if game.dead(seat): ": dead." else:
                &": life {player.life}, energy {player.energy}/{player.totalEnergy}, hand {player.hand.len}, board {player.board.len}, deck {player.deck.len}, discard {player.discardPile.len}.")
          if match.humanTurn and not networkBlocked and
              not play.pendingTargeting and not play.attackActive and
              play.presentationIdle(game):
            summary.add " Ready for your action."
        publishStatus(summary.cstring)
      if not menu.visible and app.replay != nil and not choosingClasses:
        app.replay.drawTransport(sk, window)
      when PostPanelControls:
        if not menu.visible:
          drawPostPanel(sk, window, post, courtyard)
      benchQuads(cardSurfaces.quadCount, sk.instanceCount div 6)
      if not choosingClasses:
        play.audio.updateAudio(match.game, match.humanSeat,
          play.presentationIdle(match.game) and not play.attackActive)
        for cue in play.audio.takeSounds():
          playSound(cue)
      when not defined(emscripten):
        if not choosingClasses:
          app.updateReplaySaving(match.game.gameOver or app.atLaunchTickLimit() or
            (online and app.network.finished))
      menu.draw(app)
      sk.endUi()
      sk.drawHudFaces()
      when not defined(takeScreenshot):
        app.screenFade.present(window.size, frameScreen, epochTime())
      benchStop(Ui)
      benchEndFrame("multiplayer " & $layout.playerCount)
      if captureFrame(window, previewScreenshotFrame,
        (when defined(takeScreenshot):
          max(1, parseInt(getEnv("CAC_CAPTURE_FRAME", "20")))
        else: 30), appDir / ("cac_multiplayer_" & $layout.playerCount & ".png")):
          when not defined(emscripten):
            window.closeRequested = true
          return
      window.presentFrame(framePaceHz)
      if app.replay != nil:
        app.replay.reportFrame()
    try:
      while not window.closeRequested and not app.returnToMenu:
        pollEvents()
        waitForDisplay()
    finally:
      stopSounds()
      window.onFrame = nil
      window.onButtonPress = nil
      play.submitAction = nil
      if online:
        app.network.onAction = nil
      networkTable = TableLayout()
      when not defined(emscripten):
        app.finishReplayRecording()
