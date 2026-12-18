import ../ui/transitions
## The duel: two players across Tower Arena. A client of the core that
## presents its match with the shared app, table and HUD.
import std/[math, options, os, random, strformat, times]
when defined(takeScreenshot):
  import std/strutils
when not defined(emscripten) or defined(takeScreenshot):
  import ../core/replays
import pixie, silky, vmath, windy
import ../core/sim, ../core/sessions, ../core/bots, ../core/eventtext
import ../app, ../bench, ../ui/hud, ../scene/table, ../play,
  ../scene/cardrenderer, ../vfx/vfxrenderer, ../scene/post,
  ../scene/courtyard, ../scene/towerarena,
  ../ui/tuning, ../ui/matchmenu, ../ui/controls, ../replayer, ../audios
import polyworld/[renderer, characters, chrome, menus, player, sounds, viewers]
when defined(emscripten):
  import ../net/web
else:
  import polyworld/displays
when PostPanelControls:
  import ../ui/postpanel

type
  AppPhase = enum
    ChooseClasses
    PlayGame

when defined(cacLayoutTuning):
  # Build with -d:cacLayoutTuning to tune the layout live: Z/X pick what to
  # move, WASD/QE move it, T/G pitch it, F/H yaw it, Enter prints it.
  var
    duelCamera = DefaultTowerArenaView.camera
    duelPlayerHand = DefaultTowerArenaView.nearHand
    duelOpponentHand = DefaultTowerArenaView.farHand
    duelSpell = DefaultTowerArenaView.spell
    tuner = LayoutTuner()
  proc duelTuningTargets(): seq[TuningTarget] =
    @[tuningTarget("player's hand", duelPlayerHand),
      tuningTarget("opponent's hand", duelOpponentHand),
      tuningTarget("camera", duelCamera),
      tuningTarget("played spell", duelSpell)]
else:
  const
    duelCamera = DefaultTowerArenaView.camera
    duelPlayerHand = DefaultTowerArenaView.nearHand
    duelOpponentHand = DefaultTowerArenaView.farHand
    duelSpell = DefaultTowerArenaView.spell

proc duelView(): TowerArenaView =
  ## Shares the current tuning with every pose on the two-player table.
  TowerArenaView(camera: duelCamera, nearHand: duelPlayerHand,
    farHand: duelOpponentHand, spell: duelSpell,
    handRoll: DefaultTowerArenaView.handRoll)

proc drawCardReadingView(
    sk: Silky,
    window: Window,
    game: GameState,
    viewProjection: Mat4,
    play: TablePlay,
    layout: TableLayout,
    hoverIndex: int,
    hidden: bool,
    handOwner = -1
): bool =
  ## The large preview of the hovered card: in hand, on the board, or on
  ## top of a discard pile.
  if hidden:
    return
  var inspected = inspectedCard(window, viewProjection, game, play, layout,
    hoverIndex, handOwner)
  when defined(takeScreenshot):
    let player = game.players[
      if handOwner >= 0: handOwner else: game.currentPlayer]
    if getEnv("CAC_DEMO_CARD_HOVER") == "1" and player.hand.len > 0:
      inspected = InspectedCard(found: true, card: player.hand[0],
        power: -1, toughness: -1,
        extraCost: game.extraCost(if handOwner >= 0: handOwner
          else: game.currentPlayer, player.hand[0]))
  if not inspected.found:
    return
  sk.drawCardReading(window, inspected)

proc runDuel*(app: App) =
  ## Presents a duel using public replay names when they are available.
  bindApp(app)
  when not defined(emscripten) and not defined(backendBench):
    app.useReplayRecording()
  app.setBattlefield(2)
  let names = if app.replay != nil: app.replay.playerNames()
    else: app.playerNames
  var
    phase = ChooseClasses
    game: GameState
    menu = MatchMenu(paused: app.replay == nil and
      sessionOptions.common.pauseOnStart)
    # Captures can replay a cast from its visual seed.
    play =
      when defined(backendBench):
        initTablePlay(42)
      else:
        if captureActive():
          when defined(takeScreenshot):
            initTablePlay(parseBiggestInt(getEnv("CAC_VFX_SEED", "20260909")))
          else:
            initTablePlay(20260909)
        else:
          initTablePlay()
    animationTime = 0.0'f32
    hudTime = 0.0'f
    lastFrameTime = epochTime()
    botClock = initBotClock()
    botClassWait = 1.5'f32
  var
    botVms: seq[BotVm]
    terminalLog: LogReader  ## Where the terminal's printout of events is.
    seedRng = initRand()
    uiCapturesMouse = false  ## The pointer is over a tuning window.
    battleInputEnabled = true
    chooseCanceled = false  ## The choose screen's button, clicked last frame.
  when not defined(emscripten):
    var setupMessages: seq[ReplayAction]

  template gamePressed(button: Button): bool =
    ## A press the board should react to (not one meant for a window).
    battleInputEnabled and window.battlePressed(button) and not uiCapturesMouse and
      not menu.visible and not menu.battlePaused

  proc gameSeed(): int64 =
    ## --seed replays one deal; otherwise every game gets a fresh one.
    if sessionOptions.seedGiven or captureActive():
      return sessionOptions.seed
    result = seedRng.rand(high(int32)).int64
    echo "CaC seed ", result, " (replay with --seed ", result, ")"

  proc cameraPlayer(): int =
    if sessionOptions.human or phase == ChooseClasses: 0
    else: game.currentPlayer

  var handFit = 1'f32
    ## How wide the camera's hand fans (see fitHand).
  proc fittedView(): TowerArenaView =
    result = duelView()
    result.handFit = handFit

  var duelLayout = towerTable(fittedView, cameraPlayer)

  proc humanTurn(): bool =
    sessionOptions.human and botVms[game.currentPlayer] == nil

  proc humanActs(): bool =
    ## The human must act now: on their turn, or answering their trigger.
    sessionOptions.human and botVms[game.actingPlayer()] == nil

  block:
    var sources: array[PlayerCount, string]
    if sessionOptions.botPaths.len > 0:
      if sessionOptions.human:
        for i in 0 ..< min(sessionOptions.botPaths.len, PlayerCount - 1):
          sources[i + 1] = readFile(sessionOptions.botPaths[i])
      elif sessionOptions.botPaths.len == 1:
        let src = readFile(sessionOptions.botPaths[0])
        sources[0] = src
        sources[1] = src
      else:
        for i in 0 ..< min(sessionOptions.botPaths.len, PlayerCount):
          sources[i] = readFile(sessionOptions.botPaths[i])
    else:
      # The reference bots: two of them face off, or one at random faces
      # the human.
      let defaults = defaultBotSources(appDir)
      if defaults.len > 0:
        if not sessionOptions.human:
          sources = [defaults[0], defaults[1 mod defaults.len]]
        else:
          sources[1] = defaults[seedRng.rand(defaults.high)]
    botVms = loadBots(sources)
    for bot in botVms:
      if bot != nil:
        bot.output = sessionOptions.launchBotPrinter()

  proc botSeat(player: int, seed: int64): Seat =
    ## A bot's own class and deck; an illegal deck is reported and seats
    ## it with none.
    when not defined(emscripten):
      let previous = botVms[player].onSendChat
      botVms[player].onSendChat = proc(sender, target: int,
          text: openArray[char]): int32 =
        ## Retains admitted setup messages until the exact decks are known.
        result = sendChat(sender, target, text)
        if result > 0:
          var message = ""
          for character in text:
            message.add character
          setupMessages.add ReplayAction(kind: ActionMailbox,
            playerId: sender.int32, target: target.int32, text: message)
      defer:
        botVms[player].onSendChat = previous
    result = botVms[player].setupSeat(PlayerCount, seed)
    for problem in botVms[player].deckProblems:
      stderr.writeLine "Player ", player + 1, " has an illegal deck: ", problem

  proc startDuel(seats: openArray[Seat], seed: int64) =
    ## Deals the exact setup that the local replay will reproduce.
    game = newGame(seats, seed, recordEvents = true)
    when not defined(emscripten) and not defined(backendBench):
      play.recorder = app.beginReplayRecording(seats, seed, setupMessages,
        human = if sessionOptions.human: 0 else: -1)
      setupMessages.setLen(0)
    play.resetTable()
    phase = PlayGame
    play.addOpeningHands(game, duelLayout)
    botClock.wait = 1.2'f32

  proc humanStatus(): string =
    if game.currentPlayer == 0: "Your turn. Select a card to play."
    else: "Your opponent is thinking..."

  if app.humanSeat.isSome:
    # The human brought a deck: no class to choose.
    let seed = gameSeed()
    startDuel([app.humanSeat.get, botSeat(1, seed)], seed)
    play.statusMessage = humanStatus()
  elif sessionOptions.human:
    phase = ChooseClasses
    play.statusMessage = "Choose your class."
  else:
    phase = ChooseClasses
    play.statusMessage = "Bots are choosing classes..."

  var
    screenshotFrame = 0
    handLifts: seq[float32]
      ## The camera hand as last drawn, for the next frame's hit test.
  if getEnv("CAC_AUTOSTART") == "1":
    startDuel([precon(Archer), precon(Mage)], 20260904)
    play.statusMessage =
      &"Player {game.currentPlayer + 1} begins."
  if app.replay != nil:
    # A recorded match: its classes and deal, played back on the table.
    game = app.replay.newReplayGame()
    phase = PlayGame
    play.addOpeningHands(game, duelLayout)
    play.statusMessage =
      app.replay.playerName(game.currentPlayer) & " begins."
    app.replay.transport.playing = not sessionOptions.common.pauseOnStart
    app.replay.transport.setPlaybackSpeed(max(sessionOptions.common.speed, 1))
  when defined(takeScreenshot):
    if getEnv("CAC_DEMO_BOARD") == "1":
      play.animations.setLen(0)
      let creatureTargetDemo =
        getEnv("CAC_DEMO_CREATURE_TARGET") == "1"
      game.currentPlayer = 0
      if creatureTargetDemo:
        game.players[0].heroClass = Mage
        game.players[1].heroClass = Warrior
      game.players[0].energy = 1
      game.players[0].totalEnergy = 1
      game.players[0].hand = @[
        if creatureTargetDemo:
          Mage.classCard()
        else:
          Archer.classCard()
      ]
      game.players[0].board = @[
        MinionState(
          id: 1,
          owner: 0,
          card: Mage.classCard(),
          currentToughness: 1
        )
      ]
      game.players[1].board = @[
        MinionState(
          id: 2,
          owner: 1,
          card: Warrior.classCard(),
          currentToughness: 2
        )
      ]
      game.nextMinionId = 3
      # CAC_DEMO_ENEMY_BOARD: that many enemy cards, alternating Snipers
      # (which die to 1 damage) and Bears.
      let enemyCards = parseInt(getEnv("CAC_DEMO_ENEMY_BOARD", "0"))
      if enemyCards > 0:
        game.players[1].board.setLen(0)
        for i in 0 ..< enemyCards:
          let card =
            if i mod 2 == 0: baseCard("sniper-2") else: Warrior.classCard()
          game.players[1].board.add MinionState(id: 10 + i, owner: 1,
            card: card, currentToughness: card.toughness)
        game.nextMinionId = 10 + enemyCards
      play.statusMessage =
        if creatureTargetDemo:
          "Demo board: Bouncer can target any minion, including itself."
        else:
          "Demo board: Bolt can target either hero."
      if getEnv("CAC_DEMO_TARGET") == "1":
        play.pendingCard = game.players[0].hand[0]
        play.pendingTargeting = true
        if creatureTargetDemo:
          let
            sourcePose = duelLayout.handPoses(0, 1)[0]
            minionId = game.playMinion(0)
            destinationPose =
              duelLayout.boardPoses(0, game.players[0].board.len)[^1]
          play.animations.add newCardAnimation(
            play.pendingCard,
            game.players[0].heroClass,
            sourcePose,
            destinationPose,
            suppressBoardId = minionId
          )
          play.pendingCardIndex = -1
          play.pendingSourceId = minionId
          play.pendingChoices = game.availableChoices(play.pendingCard)
        else:
          play.pendingCardIndex = 0
          play.pendingChoices = game.availableChoices(0)
      elif getEnv("CAC_DEMO_DISCARD_ANIMATION") == "1":
        let
          card = game.players[0].hand[0]
          sourcePose = duelLayout.handPoses(0, 1)[0]
        if game.playCard(0, heroChoice(1)):
          play.animations.add newCardAnimation(
            card,
            game.players[0].heroClass,
            sourcePose,
            stackTopPose(
              duelLayout.discardPose(0),
              game.players[0].discardPile.len
            ),
            suppressDiscardOwner = 0
          )
          play.statusMessage = "Demo animation: Bolt moves to discard."
      elif getEnv("CAC_DEMO_BOUNCE_ANIMATION") == "1":
        if game.runMinionRules(
            Mage.classCard(),
            creatureChoice(1, 2)
        ):
          play.statusMessage = "Demo animation: Bear returns to hand."

      if getEnv("CAC_DEMO_CARD_SET") == "1":
        play.animations.setLen(0)
        game.players[0].hand = @[
          Archer.classCard(), Warrior.classCard(), Mage.classCard()
        ]
        game.players[0].energy = 3
        game.players[0].totalEnergy = 3
        play.statusMessage = "Hover a card to inspect its artwork and rules."
      if getEnv("CAC_DEMO_PLAYER_TWO") == "1":
        play.animations.setLen(0)
        game.currentPlayer = 1
      if getEnv("CAC_DEMO_SWORDS") == "1":
        # One Bear already buffed, one damaged: Swords raises both.
        play.animations.setLen(0)
        game.players[0].heroClass = Warrior
        game.players[0].board = @[
          MinionState(id: 1, owner: 0, card: Warrior.classCard(),
            currentToughness: 2, bonusPower: 1),
          MinionState(id: 3, owner: 0, card: Warrior.classCard(),
            currentToughness: 1)
        ]
        game.nextMinionId = 4
        # CAC_DEMO_SPELL picks another board-wide spell, e.g. shields-1.
        game.players[0].hand =
          @[baseCard(getEnv("CAC_DEMO_SPELL", "swords-2"))]
        game.players[0].energy = 5
        game.players[0].totalEnergy = 5
        let spell = game.players[0].hand[0]
        if game.playCard(0):
          play.statusMessage = &"Demo: {spell.name} resolves."
      if getEnv("CAC_DEMO_DUEL") == "1":
        # A Bear duels a sturdy Sniper that loses Ranged and survives.
        play.animations.setLen(0)
        game.players[0].heroClass = Warrior
        game.players[1].heroClass = Archer
        game.players[0].board = @[MinionState(id: 1, owner: 0,
          card: Warrior.classCard(), currentToughness: 2)]
        game.players[1].board = @[MinionState(id: 2, owner: 1,
          card: baseCard("sniper-2"), currentToughness: 5)]
        game.nextMinionId = 3
        game.players[0].hand = @[baseCard("duel-2")]
        game.players[0].energy = 2
        game.players[0].totalEnergy = 2
        if game.playCard(0, @[creatureChoice(0, 1), creatureChoice(1, 2)]):
          play.statusMessage = "Demo: Duel."
      if getEnv("CAC_DEMO_TACTICIAN") == "1":
        # Tactician enters and weakens the enemy Bear.
        play.animations.setLen(0)
        game.players[0].heroClass = Warrior
        game.players[0].hand = @[baseCard("tactician-2")]
        game.players[0].energy = 2
        game.players[0].totalEnergy = 2
        if game.playCard(0, creatureChoice(1, 2)):
          play.statusMessage = "Demo: Tactician."
      if getEnv("CAC_DEMO_OOZIFICATION") == "1":
        # Oozification destroys the enemy Bear (toughness 2): its owner
        # gets two Oozes.
        # CAC_DEMO_OOZE_TARGET picks which enemy card (see
        # CAC_DEMO_ENEMY_BOARD).
        play.animations.setLen(0)
        let targetIndex = parseInt(getEnv("CAC_DEMO_OOZE_TARGET", "0"))
        game.players[0].hand = @[baseCard("oozification-4")]
        game.players[0].energy = 4
        game.players[0].totalEnergy = 4
        let targetId = game.players[1].board[targetIndex].id
        if game.playCard(0, creatureChoice(1, targetId)):
          play.statusMessage = "Demo: Oozification."
      if getEnv("CAC_DEMO_BOT_BOLT") == "1":
        # The opponent bolts the player's hero the way a bot's action lands:
        # its arrow stays behind and fades.
        play.animations.setLen(0)
        game.currentPlayer = 1
        game.players[1].heroClass = Archer
        game.players[1].hand = @[baseCardNamed("Bolt")]
        game.players[1].energy = 1
        let
          before = game.copyGameState()
          action = ReplayAction(playerId: 1, kind: ActionPlayCard,
            handIndex: 0, choices: @[heroChoice(0)].toReplay)
        if game.applyAction(action):
          play.addActionArrows(duelLayout, before, game, action)
          play.animateTransition(duelLayout, before, game,
            action.choices.toChoices)
      if getEnv("CAC_DEMO_CONTROL") == "1":
        # Control takes the enemy card CAC_DEMO_OOZE_TARGET picks: it flies
        # from its slot to the end of the player's board.
        play.animations.setLen(0)
        let targetIndex = parseInt(getEnv("CAC_DEMO_OOZE_TARGET", "0"))
        game.players[0].heroClass = Mage
        game.players[0].hand = @[baseCardNamed("Control")]
        game.players[0].energy = 5
        game.players[0].totalEnergy = 5
        let targetId = game.players[1].board[targetIndex].id
        if game.playCard(0, @[creatureChoice(1, targetId)]):
          play.statusMessage = "Demo: Control."
      if getEnv("CAC_DEMO_PLAN") == "1":
        # Plan enters the board as a trinket and draws a card.
        play.animations.setLen(0)
        game.players[0].heroClass = Mage
        game.players[0].hand = @[baseCard("plan-3")]
        game.players[0].energy = 3
        game.players[0].totalEnergy = 3
        if game.playCard(0):
          play.statusMessage = "Demo: Plan."
      if getEnv("CAC_DEMO_PILLAGE") == "1":
        # Pillage destroys a trinket, then offers its two branches: the
        # choice comes after a target, so the screen opens on the way.
        play.animations.setLen(0)
        game.currentPlayer = 0
        game.players[0].heroClass = Warrior
        game.players[0].hand = @[baseCard("pillage-4")]
        game.players[0].energy = 4
        game.players[0].totalEnergy = 4
        game.players[0].board = @[MinionState(id: 5, owner: 0,
          card: baseCard("bear-2"), currentToughness: 2)]
        game.players[1].heroClass = Mage
        game.players[1].board = @[MinionState(id: 6, owner: 1,
          card: baseCard("plan-3"), enteredTurn: game.turnNumber)]
        game.nextMinionId = 7
        discard play.playHandCard(game, duelLayout, 0)
        if play.pendingTargeting:
          play.takePick(game, duelLayout, creatureChoice(1, 6))
      if getEnv("CAC_DEMO_HIDDEN") == "1":
        # Player 2's Spirit and Ambusher are hidden: player 1 sees them in
        # shadow and can't attack them.
        play.animations.setLen(0)
        game.currentPlayer = 0
        game.players[0].board = @[MinionState(id: 5, owner: 0,
          card: baseCard("bear-2"), currentToughness: 2, canAttack: true)]
        game.players[1].heroClass = Mage
        game.players[1].board = @[
          MinionState(id: 6, owner: 1, card: baseCard("spirit-3"),
            currentToughness: 3, hiddenTurns: Always),
          MinionState(id: 7, owner: 1, card: baseCard("bear-2"),
            currentToughness: 2)]
        game.nextMinionId = 8
        play.selectedAttackers = @[5]
        play.statusMessage = "Demo: hidden minions."
      if getEnv("CAC_DEMO_MULTICLASS") == "1":
        # A Mage holding Archer cards: the purple +X shows what the
        # off-class surcharge is, and an Archer class card in play has
        # already taken one off it.
        play.animations.setLen(0)
        game.currentPlayer = 0
        game.players[0].heroClass = Mage
        game.players[0].hand = @[baseCard("bolt-1"), baseCard("bouncer-1"),
          baseCard("sharpshooter-3"), baseCard("archer-0")]
        game.players[0].energy = 10
        game.players[0].totalEnergy = 10
        game.players[0].board = @[MinionState(id: 5, owner: 0,
          card: baseCard("archer-0"), enteredTurn: game.turnNumber)]
        game.nextMinionId = 6
        play.statusMessage = "Demo: off-class costs."
      if getEnv("CAC_DEMO_LEVELUP") == "1":
        # Playing a class card: its icon rises beside the hero.
        play.animations.setLen(0)
        game.currentPlayer = 0
        game.players[0].heroClass = Mage
        game.players[0].hand = @[baseCard("archer-0")]
        game.players[0].energy = 2
        game.players[0].totalEnergy = 2
        if game.playCard(0):
          play.statusMessage = "Demo: level up."
      if getEnv("CAC_DEMO_RELOAD") == "1":
        # Reload repeats a Sharpshooter: once it is picked, the table asks
        # for the repeated shot's own target.
        play.animations.setLen(0)
        game.currentPlayer = 0
        game.players[0].heroClass = Archer
        game.players[0].hand = @[baseCard("reload-2")]
        game.players[0].energy = 2
        game.players[0].totalEnergy = 2
        game.players[0].board = @[MinionState(id: 5, owner: 0,
          card: baseCard("sharpshooter-3"), currentToughness: 1)]
        game.players[1].board = @[MinionState(id: 6, owner: 1,
          card: baseCard("bear-2"), currentToughness: 2)]
        game.nextMinionId = 7
        discard play.playHandCard(game, duelLayout, 0)
        if play.pendingTargeting:
          play.takePick(game, duelLayout, creatureChoice(0, 5))
      if getEnv("CAC_DEMO_EXPLODE") == "1":
        # Explode blows up your own Sharpshooter and throws its power at
        # the enemy Bear.
        play.animations.setLen(0)
        game.currentPlayer = 0
        game.players[0].heroClass = Archer
        game.players[0].hand = @[baseCard("explode-3")]
        game.players[0].energy = 3
        game.players[0].totalEnergy = 3
        game.players[0].board = @[MinionState(id: 5, owner: 0,
          card: baseCard("sharpshooter-3"), currentToughness: 1)]
        game.players[1].board = @[MinionState(id: 6, owner: 1,
          card: baseCard("bear-2"), currentToughness: 2)]
        game.nextMinionId = 7
        if game.playCard(0, @[creatureChoice(0, 5), creatureChoice(1, 6)]):
          play.statusMessage = "Demo: Explode."
      if getEnv("CAC_DEMO_OVERCHARGE") == "1":
        # Overcharge offers its two branches; the enemy Bear waits for the
        # one that is picked.
        play.animations.setLen(0)
        game.players[0].heroClass = Archer
        game.currentPlayer = 0
        game.players[0].hand = @[baseCard("overcharge-3")]
        game.players[0].energy = 3
        game.players[0].totalEnergy = 3
        game.players[1].board = @[MinionState(id: 2, owner: 1,
          card: baseCard("bear-2"), currentToughness: 2)]
        game.nextMinionId = 3
        discard play.playHandCard(game, duelLayout, 0)
      if getEnv("CAC_DEMO_STUDY") == "1":
        # Study draws two, then player 1 chooses a card to discard.
        play.animations.setLen(0)
        game.players[0].heroClass = Mage
        game.players[0].hand = @[baseCard("study-2"), baseCard("bouncer-1"),
          baseCard("plan-3")]
        game.players[0].energy = 2
        game.players[0].totalEnergy = 2
        if game.playCard(0):
          play.statusMessage = "Demo: Study."
      if getEnv("CAC_DEMO_BUBBLE") == "1":
        # Player 2's Bear attacks player 1's hero, guarded by two Bubbles.
        play.animations.setLen(0)
        game.players[0].heroClass = Mage
        for id in [5, 6]:
          game.players[0].board.add MinionState(id: id, owner: 0,
            card: baseCard("bubble-0"), enteredTurn: game.turnNumber)
        game.nextMinionId = 7
        game.players[1].board = @[MinionState(id: 2, owner: 1,
          card: Warrior.classCard(), currentToughness: 2, canAttack: true)]
        game.players[1].hand.setLen(0)
        game.currentPlayer = 1
        play.statusMessage = "Demo: Bubble."
      if getEnv("CAC_DEMO_PRIMORDIAL") == "1":
        # Summon Primordial returns every card the enemy hero controls,
        # Plan included, to their hand, then summons a Primordial.
        play.animations.setLen(0)
        game.players[0].heroClass = Mage
        game.players[0].board.add MinionState(id: 5, owner: 0,
          card: baseCard("plan-3"), enteredTurn: game.turnNumber)
        game.nextMinionId = max(game.nextMinionId, 6)
        game.players[0].hand = @[baseCard("summon-primordial-8")]
        game.players[0].energy = 10
        game.players[0].totalEnergy = 10
        if game.playCard(0, heroChoice(1)):
          play.statusMessage = "Demo: Primordial."
      if getEnv("CAC_DEMO_SHARPSHOOTER_TARGET").len > 0:
        # Sharpshooter enters and shoots that enemy card.
        play.animations.setLen(0)
        let index = parseInt(getEnv("CAC_DEMO_SHARPSHOOTER_TARGET"))
        game.players[0].hand = @[baseCard("sharpshooter-3")]
        game.players[0].energy = 3
        game.players[0].totalEnergy = 3
        if game.playCard(0,
            creatureChoice(1, game.players[1].board[index].id)):
          play.statusMessage = "Demo: Sharpshooter."
      if getEnv("CAC_DEMO_PLAN_TRIGGER") == "1":
        # Plan fires at the start of player 1's next turn: the turn draw,
        # Plan's draw 0.25 s later, then Plan is destroyed.
        play.animations.setLen(0)
        game.players[0].heroClass = Mage
        game.players[0].board.add MinionState(id: 3, owner: 0,
          card: baseCard("plan-3"), enteredTurn: game.turnNumber)
        game.nextMinionId = 4
        game.finishTurn()
        discard game.takeVisualEvents()
        game.finishTurn()
        play.statusMessage = "Demo: Plan's trigger."
      if getEnv("CAC_DEMO_TRIGGER_TARGET") == "1":
        # A trinket's trigger waits for player 1 to pick its target.
        play.animations.setLen(0)
        let snare = Card(name: "Snare", energyCost: 0, kind: Trinket,
          class: some(Mage),
          rules: rules(on(nextTurn(You), damage(1, target({kind: {Minion}})))))
        game.players[0].board.add MinionState(id: 3, owner: 0, card: snare,
          enteredTurn: game.turnNumber - 2)
        game.nextMinionId = 4
        game.pendingTriggers = @[PendingTrigger(owner: 0, sourceId: 3,
          trigger: 0)]

  when defined(cacLayoutTuning):
    tuner.announce(duelTuningTargets())

  window.onButtonPress = proc(button: Button) =
    ## Keep the shared UI size shortcuts available during a battle.
    discard window.scaleKey(button, app.preferences, sk.uiScale, AppName)
  var benchmarkFinished = false
  window.onFrame = proc() =
    when not defined(takeScreenshot):
      if app.screenFade.drawActive(window.size, epochTime()):
        window.presentFrame(framePaceHz)
        return
    when defined(frameBench): beginBenchFrame(window)
    let benchmarkGameplay = phase == PlayGame
    if benchmarkGameplay:
      beginBenchmarkFrame("cac", window.size)
    app.beginCaptureFrame()
    when not defined(emscripten):
      window.updateWindowSettings()
    updateSounds()
    benchBeginFrame()
    var dt = frameDelta(lastFrameTime)
    hudTime += dt
    let menuWasVisible = menu.visible
    menu.handleEscape(app, play.pendingTargeting or
      play.selectedAttackers.len > 0)
    battleInputEnabled = not menuWasVisible and not menu.visible
    if app.atLaunchTickLimit():
      menu.paused = true
      battleInputEnabled = false
      play.statusMessage = "Tick limit reached."
    let audible = window.focused and
      not captureActive() and not menu.visible and not menu.battlePaused and
      (app.replay == nil or (app.replay.transport.playing and
        app.replay.timeScale == 1 and app.replay.transport.targetTick < 0 and
        app.replay.transport.restoreTick < 0))
    if not audible and not play.audio.silent:
      stopSounds()
    play.setAudioEnabled(game, audible)
    if not menuWasVisible and menu.visible:
      playSound(ClickSound)
    if menu.battlePaused:
      dt = 0
    if app.replay != nil:
      dt *= app.replay.timeScale
    else:
      dt *= max(sessionOptions.common.speed, 1).float32
    when defined(cacLayoutTuning):
      # Provisional controls for dialing in the camera and the hands.
      tuner.tune(window, dt, duelTuningTargets())
      if window.buttonPressed[KeyEnter]:
        echo &"""
  DefaultTowerArenaView = TowerArenaView(
    camera: {duelCamera.literal()},
    nearHand: {duelPlayerHand.literal()},
    farHand: {duelOpponentHand.literal()},
    spell: {duelSpell.literal()},
    handRoll: {DefaultTowerArenaView.handRoll})"""
    animationTime += dt
    play.animations.advanceAnimations(dt)
    play.discardFlights.advanceAnimations(dt)
    play.activeVfx.advance(dt)
    if phase == ChooseClasses and not sessionOptions.human:
      botClassWait -= dt
      if botClassWait <= 0:
        let seed = gameSeed()
        startDuel([botSeat(0, seed), botSeat(1, seed)], seed)
        play.statusMessage = "Watching bot match..."

    sk.uiScale = if phase == ChooseClasses: classSelectionScale()
      else: hudScale(window)
    sk.mousePos = window.mousePos.vec2 / sk.uiScale
    when PostPanelControls:
      uiCapturesMouse = mouseOverPostPanel(sk.mousePos)

    if phase == PlayGame:
      if app.replay != nil:
        discard app.replay.update(play, game, duelLayout, dt)
      elif not menu.battlePaused:
        discard play.updateBots(game, duelLayout, botVms, botClock, humanActs,
          dt)
        if app.atLaunchTickLimit():
          menu.paused = true
          battleInputEnabled = false
          play.statusMessage = "Tick limit reached."
        for event in terminalLog.readNew(game):
          echo event.describe()

    let
      aspect = window.size.x.float32 / max(window.size.y.float32, 1)
      currentSide =
        if phase == PlayGame:
          cameraPlayer().towerSide()
        else:
          1.0'f32
      cameraEye =
        if phase == ChooseClasses:
          classChoiceEye(aspect)
        else:
          duelCamera.seatEye(currentSide)
      cameraTarget =
        if phase == ChooseClasses:
          classChoiceTarget
        else:
          duelCamera.seatTarget(currentSide)
      view = lookAt(cameraEye, cameraTarget, vec3(0, 1, 0))
      projection = perspective(42.0'f32, aspect, CameraNear, CameraFar)
      viewProjection = projection * view
      classHover = if battleInputEnabled and phase == ChooseClasses and
          sessionOptions.human and not uiCapturesMouse:
        classSelectionHover(viewProjection)
        else: none(HeroClass)

    if phase == PlayGame:
      # The camera's hand fans only as wide as fits on screen, clear of
      # END TURN: on a narrow screen, its cards overlap more.
      let
        viewer = cameraPlayer()
        count = play.presentedHand(game, viewer).len
      handFit = fitHand(viewProjection, HandMargin, endTurnCorner(window),
        proc(fit: float32): seq[CardPose] =
          var view = duelView()
          view.handFit = fit
          view.handPoses(viewer, count, viewer),
        leftButton = menuCorner(window))

    var
      hoverIndex = -1
      chooseHover = -1
      hoveredTarget = Canceled
      hoveredBoard = Canceled
    if phase == PlayGame and battleInputEnabled:
      # The choose screen covers the table: nothing under it is hovered.
      if play.choosing:
        discard
      else:
        # The hand facing the camera can be read on any turn; the
        # discarding hand while cards are picked to discard.
        let owner = if play.tossPicking: game.pendingToss.player
          else: cameraPlayer()
        hoverIndex = hoveredCard(window, viewProjection, game, duelLayout,
          handOwner = owner,
          lifts = if owner == cameraPlayer(): handLifts else: @[])
      if hoverIndex < 0 and not play.choosing:
        var boardChoices: seq[Choice]
        for owner in 0 ..< PlayerCount:
          for minion in game.players[owner].board:
            if not play.animations.boardCardSuppressed(minion.id) and
                not play.queuedEvents.queuedSummon(minion.id):
              boardChoices.add creatureChoice(owner, minion.id)
        hoveredBoard = hoveredCreatureTarget(window, viewProjection,
          game, play, duelLayout, boardChoices)
      if play.tossPicking and humanActs() and play.presentationIdle(game) and
          not game.gameOver:
        let pick = gamePressed(MouseLeft)
        play.updateTossPicking(game, hoverIndex, pick,
          clear = gamePressed(KeyEscape) or gamePressed(MouseRight),
          overBoard = pick and not overHudButton(window, sk.mousePos) and
            mouseOverBoard(window, viewProjection, duelLayout))
      elif humanTurn() and play.presentationIdle(game) and
          not play.pendingTargeting and not play.attackActive and not game.gameOver:
        if hoverIndex >= 0 and
            gamePressed(MouseLeft) and
            not overHudButton(window, sk.mousePos):
          if play.playHandCard(game, duelLayout, hoverIndex):
            hoverIndex = -1
        else:
          play.updateAttack(game, duelLayout, window, viewProjection,
            hoveredBoard,
            pick = gamePressed(MouseLeft) and
              not overHudButton(window, sk.mousePos),
            cancel = gamePressed(MouseRight) or
              gamePressed(KeyEscape))
      elif humanActs() and play.choosing and play.presentationIdle(game) and
          not game.gameOver:
        hoverIndex = -1
        chooseHover = hoveredChooseOption(sk, window,
          play.chooseOptions(game).len)
        if play.chooseStart <= 0:
          play.chooseStart = animationTime
        let clicked = gamePressed(MouseLeft)
        play.updateChoosing(game, duelLayout, chooseHover,
          pick = clicked and chooseHover >= 0,
          # Only the button cancels: a click off the offered cards does
          # nothing. A right-click or Escape still do.
          cancel = (chooseCanceled and not menu.visible) or
            gamePressed(MouseRight) or gamePressed(KeyEscape),
          time = animationTime)
        if not play.choosing:
          play.chooseStart = 0
      elif humanActs() and play.pendingTargeting and play.presentationIdle(game) and
          not game.gameOver:
        let pick = gamePressed(MouseLeft) and
          not overHudButton(window, sk.mousePos)
        if pick and hoverIndex >= 0 and not play.aimingFromHand(hoverIndex):
          # Another card in hand: played instead of an aimed spell, or
          # told to wait for the card in play being aimed.
          if play.playHandCard(game, duelLayout, hoverIndex):
            hoverIndex = -1
        else:
          hoveredTarget = play.updateTargeting(game, duelLayout, window,
            viewProjection, hoverIndex, pick,
            cancel = gamePressed(KeyEscape) or gamePressed(MouseRight))

    when defined(takeScreenshot):
      if getEnv("CAC_CAPTURE_NO_HOVER") == "1":
        hoverIndex = -1
        hoveredBoard = Canceled
        hoveredTarget = Canceled
      if getEnv("CAC_DEMO_CHOOSE_HOVER").len > 0 and play.choosing:
        chooseHover = parseInt(getEnv("CAC_DEMO_CHOOSE_HOVER"))
      if getEnv("CAC_DEMO_CHOOSE_PICK").len > 0 and play.choosing:
        # Take that option and let its animation run without a human.
        if play.choosePicked.isNone:
          play.choosePicked = some(parseInt(getEnv("CAC_DEMO_CHOOSE_PICK")))
          play.choosePickedAt = animationTime
        else:
          play.updateChoosing(game, duelLayout, -1, pick = false,
            cancel = false, time = animationTime)
      if getEnv("CAC_DEMO_HALO") == "1":
        # CAC_DEMO_HALO_INDEX hovers that legal choice instead of the first.
        let haloIndex = parseInt(getEnv("CAC_DEMO_HALO_INDEX", "-1"))
        if play.pendingTargeting and
            haloIndex in 0 ..< play.pendingChoices.len:
          hoveredTarget = play.pendingChoices[haloIndex]
          if hoveredTarget.kind == CreatureChoice:
            hoveredBoard = hoveredTarget
        elif play.pendingTargeting:
          for choice in play.pendingChoices:
            if choice.kind == CreatureChoice:
              hoveredBoard = choice
              hoveredTarget = choice
              break
            elif choice.kind == HeroChoice:
              hoveredTarget = choice
              break
        else:
          hoverIndex = 0

    var attackHoverTarget = Canceled
    let attackChoices = play.attackChoices(game)
    if battleInputEnabled and humanTurn() and attackChoices.len > 0 and
        not play.pendingTargeting and play.presentationIdle(game):
      attackHoverTarget = hoveredWorldTarget(window, viewProjection, game, play,
        duelLayout, attackChoices)

    if phase == PlayGame:
      play.presentVisualEvents(game, duelLayout, animationTime)

    benchStart(CardsBuild)
    # Silky's frame starts here: it draws card faces into their textures as
    # the cards are built.
    let frameScreen = "Battle/" & menu.screenKey
    menu.beginFrame(app)
    solid.clear()
    cardSurfaces.clear()
    vfx.clear()
    if phase == PlayGame:
      handLifts = play.handLifts(game, cameraPlayer(), hoverIndex)
      addTableCards(solid, cardSurfaces, vfx, sk, play, game, duelLayout,
        animationTime, cameraPlayer(), hoverIndex, hoveredBoard,
        humanTurn(), attackChoices, play.selectedAttackers,
        play.lungingMinions(), cameraEye)
      addAttackCard(solid, cardSurfaces, vfx, sk, play, game, duelLayout,
        animationTime)
    benchStop(CardsBuild)

    if battleInputEnabled and window.buttonPressed[KeyF8]:
      post.settings.enabled = not post.settings.enabled
    when PostLayerControls:
      for layer in PostLayer:
        if battleInputEnabled and window.buttonPressed[PostLayerKeys[layer]]:
          post.layer = layer
          post.settings.enabled = true
    post.beginScene(window.size, CameraNear, CameraFar)
    clearFrame(color(0.035, 0.045, 0.065, 1), stencil = true)
    let environmentTime =
      when defined(takeScreenshot):
        parseFloat(getEnv("CAC_SCENE_TIME", $animationTime)).float32
      else: animationTime
    if phase == PlayGame:
      courtyard.draw(viewProjection, cameraEye, environmentTime, currentSide)
      courtyard.drawSky(viewProjection, cameraEye, environmentTime)
    else:
      selectionStage.draw(viewProjection, cameraEye, environmentTime, 1)
      selectionStage.drawSky(viewProjection, cameraEye, environmentTime,
        brightness = 0.22)
    solid.draw(viewProjection)
    benchStart(CardsDraw)
    cardSurfaces.draw(sk, viewProjection)
    benchStop(CardsDraw)

    beginCharacters(scene, window, view, projection, cameraEye)
    scene.lightLikeCourtyard(currentSide)
    beginStencil(0)
    if phase == ChooseClasses:
      drawClassHeroes(classHover, animationTime, cameraEye)
    else:
      for playerIndex in 0 ..< PlayerCount:
        let
          player = game.players[playerIndex]
          look = play.heroLook(game, playerIndex, hoveredTarget,
            attackChoices, attackHoverTarget)
        beginStencil(playerIndex + 1)
        if look.targetable:
          vfx.addTargetRing(
            duelLayout.heroPosition(playerIndex) + vec3(0, 0.04, 0),
            cameraEye, 0.95, if look.hovered: 1.1'f32 else: 0.28'f32)
        let pose = heroClip(playerIndex, player.heroClass,
          play.deathClock(game, playerIndex, animationTime), animationTime)
        drawCharacter(
          scene,
          models[playerIndex][player.heroClass],
          duelLayout.heroPosition(playerIndex),
          if playerIndex == 0: PI.float32 else: 0,
          pose.clip,
          pose.time,
          tint = look.tint,
          sizeFactor = look.sizeFactor
        )
    finishCharacters(scene)
    endStencil()
    if post.beginMaterialNormals():
      if phase == PlayGame:
        courtyard.draw(viewProjection, cameraEye, environmentTime, currentSide,
          normalsOnly = true, normalView = view)
      else:
        selectionStage.draw(viewProjection, cameraEye, environmentTime, 1,
          normalsOnly = true, normalView = view)
      post.endMaterialNormals()
    post.applyOcclusion(projection)
    if phase == PlayGame:
      for playerIndex in 0 ..< PlayerCount:
        vfx.drawCharacterFlash(playerIndex + 1,
          play.activeVfx.flashStrength(heroChoice(playerIndex)))
      vfx.addAttackRing(play, cameraEye)
      vfx.addTargetingArrow(play, game, duelLayout, window, viewProjection,
        hoveredTarget, cameraEye, hudTime)
      vfx.addEffects(play.activeVfx, cameraEye)
      vfx.draw(viewProjection)
    elif classHover.isSome:
      vfx.draw(viewProjection)
    post.present(window.size, app.captureFramebuffer)

    prepareUi(sk)
    benchStart(Ui)
    sk.mousePos = window.mousePos.vec2 / sk.uiScale
    when PostLayerControls:
      if post.settings.enabled and post.layer != FinalLayer:
        sk.drawLabel(
          &"Layer {(post.layer.ord + 1) mod 10}: {post.layer}" &
            (if post.layerAvailable(): "" else: " (effect off)") &
            ". Press 1 for the final image.",
          vec2(32, hudSize(window).y - 110), vec2(1200, 42),
          HudIvory, "Small")

    chooseCanceled = false
    if not menu.visible:
      if phase == ChooseClasses:
        let picked = classSelection(viewProjection, sessionOptions.human,
          battleInputEnabled and not uiCapturesMouse and not menu.battlePaused)
        if picked.isSome:
          let seed = gameSeed()
          startDuel([precon(picked.get), botSeat(1, seed)], seed)
          play.statusMessage = humanStatus()
      else:
        drawMatchPlayerPanel(sk, window, game, 0, sessionOptions.human,
          hudTime, names)
        drawMatchPlayerPanel(sk, window, game, 1, sessionOptions.human,
          hudTime, names)
        drawMatchTurnHeader(sk, window, game, sessionOptions.human, names)
        let inspectingCard = drawCardReadingView(
          sk,
          window,
          game,
          viewProjection,
          play,
          duelLayout,
          hoverIndex,
          play.choosing or not battleInputEnabled or previewHidden(),
          handOwner =
            if play.tossPicking: game.pendingToss.player else: cameraPlayer()
        )
        if battleInputEnabled and not play.choosing and not uiCapturesMouse and
            not previewHidden():
          sk.drawPileTooltip(window, hoveredPile(window, viewProjection, game,
            play, duelLayout, viewer = cameraPlayer(), hoverIndex = hoverIndex,
            hoveredBoard = hoveredBoard, attackChoices = attackChoices),
            viewProjection, avoid = cardReadingRect(window),
            avoiding = inspectingCard)
        if app.replay == nil:
          if sk.drawMatchMenuButton(window, inputEnabled = not menu.visible):
            menu.open(app)
          let
            canFinish = humanTurn() and battleInputEnabled and not menu.battlePaused and
              not game.waitingChoice and
              not play.pendingTargeting and not play.attackActive and not game.gameOver and
              play.presentationIdle(game)
            # Once it is over, the button leaves: as the menu's last one does.
            canLeave = game.gameOver and not menu.visible and
              play.presentationIdle(game)
          if drawMatchEndTurnButton(sk, window,
              (if game.gameOver: "Main menu"
               elif not humanTurn(): "Opponent"
               else: "End turn"),
              enabled = humanTurn() or game.gameOver,
              inputEnabled = canFinish or canLeave):
            play.audio.queueSound(ClickSound)
            if canLeave:
              menu.leave(app)
            else:
              play.selectedAttackers.setLen(0)
              when not defined(emscripten):
                let player = game.currentPlayer
              game.finishTurn()
              when not defined(emscripten):
                play.recordAccepted(game, ReplayAction(
                  kind: ActionEndTurn, playerId: player.int32))
              botClock.wait = 1.2'f32
              play.statusMessage = "Your opponent is thinking..."
              play.pendingTargeting = false
              play.pendingCardIndex = -1
              play.pendingChoices.setLen(0)

        if play.choosing:
          chooseCanceled = drawChooseScreen(sk, window, play.pendingCard,
            play.chooseOptions(game), chooseHover, play.choosePicked,
            appear = animationTime - play.chooseStart,
            sincePick = animationTime - play.choosePickedAt)
        else:
          chooseCanceled = false
        sk.drawMatchContext(window, play, game)

        if not play.attackActive:
          sk.drawMatchResult(window, play, game,
            if sessionOptions.human: 0 else: -1, names = names)

    when defined(emscripten):
      let role =
        if app.replay != nil: "Replay"
        elif sessionOptions.human: "Human player"
        else: "Bot match"
      var summary = role & ". " & play.statusMessage
      if phase == PlayGame:
        summary.add &" Turn {game.turnNumber}. " &
          (if names.len > 0:
            "Active " & game.playerName(game.currentPlayer, names)
          else:
            "Active player " & $(game.currentPlayer + 1)) & "."
        for owner, player in game.players:
          summary.add " " & game.playerName(owner, names) &
            &" {player.heroClass.className()}: life {player.life}, " &
            &"energy {player.energy}/{player.totalEnergy}, " &
            &"hand {player.hand.len}, board {player.board.len}, " &
            &"deck {player.deck.len}, discard {player.discardPile.len}."
        if humanTurn() and not play.pendingTargeting and
            play.presentationIdle(game):
          summary.add " Ready for your action."
      publishStatus(summary.cstring)

    if not menu.visible and app.replay != nil and phase == PlayGame:
      app.replay.drawTransport(sk, window)
    when PostPanelControls:
      if not menu.visible:
        drawPostPanel(sk, window, post, courtyard)
    benchQuads(cardSurfaces.quadCount, sk.instanceCount div 6)
    if phase == PlayGame:
      play.audio.updateAudio(game,
        if sessionOptions.human and app.replay == nil: 0 else: -1,
        play.presentationIdle(game) and not play.attackActive)
      for cue in play.audio.takeSounds():
        playSound(cue)
    when not defined(emscripten) and not defined(backendBench):
      if phase == PlayGame:
        app.updateReplaySaving(game.gameOver or app.atLaunchTickLimit())
    menu.draw(app)
    sk.finishUi()
    sk.drawHudFaces()
    when not defined(takeScreenshot):
      app.screenFade.present(window.size, frameScreen, epochTime())
    benchStop(Ui)
    benchEndFrame("duel")
    if benchmarkGameplay and endBenchmarkFrame(game.turnNumber):
      benchmarkFinished = true
      when not defined(emscripten):
        window.closeRequested = true
      return
    var screenshotComplete = false
    when defined(takeScreenshot):
      if existsEnv("CAC_CAPTURE_SEQUENCE"):
        inc screenshotFrame
        if screenshotFrame mod 2 == 0:
          let
            outputDir = getEnv("CAC_CAPTURE_SEQUENCE")
            frameImage = readFrameImage(window.size.x, window.size.y)
          createDir(outputDir)
          frameImage.writeFile(outputDir / &"frame-{screenshotFrame div 2:04}.png")
        if screenshotFrame >= max(2, parseInt(getEnv("CAC_CAPTURE_FRAME", "120"))):
          quit(0)
      else:
        screenshotComplete = captureFrame(
          window,
          screenshotFrame,
          (if existsEnv("CAC_CAPTURE_FRAME"): max(1, parseInt(getEnv("CAC_CAPTURE_FRAME")))
            elif getEnv("CAC_CAPTURE_SETTLED") == "1": 80 else: 20),
          appDir / "cac_shot.png"
        )
    else:
      screenshotComplete = captureFrame(
        window, screenshotFrame, 30, appDir / "cac_shot.png")
    if screenshotComplete:
      when not defined(emscripten):
        window.closeRequested = true
      return
    window.presentFrame(framePaceHz)
    if app.replay != nil:
      app.replay.reportFrame()

  try:
    while not window.closeRequested and not app.returnToMenu and
      not benchmarkFinished:
        pollEvents()
        waitForDisplay()
  finally:
    stopSounds()
    window.onFrame = nil
    window.onButtonPress = nil
    duelLayout = TableLayout()
    when not defined(emscripten):
      app.finishReplayRecording()
