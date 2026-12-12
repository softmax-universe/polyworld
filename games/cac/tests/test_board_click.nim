## A left-click on the board does what a right-click does, so the table
## plays with one click type (an iPad has no right button): it clears the
## discard picks, cancels an aimed spell and ends a minion's or trigger's
## rule without a target.
import std/[options, sequtils, strutils, unittest]
import vmath
import polyworld/soundassets
import ../play, ../audios, ../core/[replays, sim],
  ../scene/table

proc poses(player, count: int): seq[CardPose] =
  for _ in 0 ..< count:
    result.add CardPose()

proc origin(player: int): CardPose = CardPose()

proc feet(player: int): Vec3 = vec3(0, 0, 0)

proc shown(player: int): bool = true

proc flatTable(): TableLayout =
  ## Every card at the origin: input here needs a table, not a real one.
  TableLayout(handPoses: poses, boardPoses: poses, deckPose: origin,
    discardPose: origin, spellPose: origin, heroPosition: feet,
    handVisible: shown)

proc archerTurn(hand: openArray[string], energy: int,
    seed = 17'i64): (TablePlay, GameState, int) =
  ## The Archer's turn with this hand and energy, nothing in play.
  var game = newGame(Archer, Mage, seed)
  let me = game.currentPlayer
  game.players[me].hand = @[]
  for name in hand:
    game.players[me].hand.add baseCardNamed(name)
  game.players[me].energy = energy
  game.players[me].totalEnergy = energy
  var play = initTablePlay(1)
  play.resetTable()
  (play, game, me)

proc names(cards: seq[Card]): seq[string] = cards.mapIt(it.name)

proc clickBoard(play: var TablePlay, game: var GameState, empty = true,
    hoverIndex = -1) =
  ## A left-click on the table with no legal target under it: on the empty
  ## board, or on a minion or hero that isn't a target.
  play.targetingInput(game, flatTable(), Canceled, hoverIndex,
    overBoard = true, emptyBoard = empty, pick = true, cancel = false)

suite "a click on the empty board cancels an aimed spell":
  test "the spell goes back to being a card in hand":
    var (play, game, me) = archerTurn(["Bolt"], 4)
    check not play.playHandCard(game, flatTable(), 0)
    check play.aimingFromHand(0)
    discard play.audio.takeSounds()
    play.clickBoard(game)
    check not play.pendingTargeting
    check CancelSound in play.audio.takeSounds()
    check play.statusMessage == "Bolt canceled."
    check game.players[me].hand.names == @["Bolt"]
    check game.players[me].energy == 4

  test "a minion or hero that isn't a target leaves it aimed":
    var (play, game, me) = archerTurn(["Bolt"], 4)
    discard play.playHandCard(game, flatTable(), 0)
    play.clickBoard(game, empty = false)
    check play.aimingFromHand(0)

  test "a click on the aimed card itself leaves it aimed":
    var (play, game, me) = archerTurn(["Bolt"], 4)
    discard play.playHandCard(game, flatTable(), 0)
    play.clickBoard(game, hoverIndex = 0)
    check play.aimingFromHand(0)

suite "a click on the board still answers a rule with no target":
  test "a minion entering play finishes its rule":
    var (play, game, me) = archerTurn(["Sharpshooter"], 6)
    check play.playHandCard(game, flatTable(), 0)
    check play.pendingTargeting
    play.clickBoard(game, empty = false)
    check not play.pendingTargeting
    check game.players[me].board.mapIt(it.card.name) == @["Sharpshooter"]

  test "a waiting trigger takes no target":
    # Post copies a cheap Archer minion; the copy's shot waits for its owner.
    var (play, game, me) = archerTurn(["Post", "Sharpshooter"], 9)
    check play.playHandCard(game, flatTable(), 0)
    check play.playHandCard(game, flatTable(), 0)
    play.takePick(game, flatTable(), heroChoice(1 - me))
    check game.waitingTrigger
    play.startTriggerTargeting(game)
    play.clickBoard(game)
    check not game.waitingTrigger
    check not play.pendingTargeting

suite "a right-click ends a trigger without a target, as a minion's rule":
  proc waitingShot(): (TablePlay, GameState, int) =
    ## Post's Sharpshooter copy: its shot waits for its owner to aim it.
    var (play, game, me) = archerTurn(["Post", "Sharpshooter"], 9)
    check play.playHandCard(game, flatTable(), 0)
    check play.playHandCard(game, flatTable(), 0)
    play.takePick(game, flatTable(), heroChoice(1 - me))
    check game.waitingTrigger
    play.startTriggerTargeting(game)
    discard play.audio.takeSounds()
    (play, game, me)

  proc rightClick(play: var TablePlay, game: var GameState) =
    play.targetingInput(game, flatTable(), Canceled, -1, overBoard = false,
      emptyBoard = false, pick = false, cancel = true)

  test "the trigger resolves with no target":
    var (play, game, me) = waitingShot()
    let life = game.players[1 - me].life
    play.rightClick(game)
    check not game.waitingTrigger
    check not play.pendingTargeting and not play.pendingTrigger
    check CancelSound in play.audio.takeSounds()
    check play.statusMessage.endsWith("finishes without a target.")
    check game.players[1 - me].life == life

  test "online, it's submitted with no target":
    var
      (play, game, me) = waitingShot()
      actions: seq[ReplayAction]
    play.submitAction = proc(action: ReplayAction): bool =
      actions.add action
      true
    play.rightClick(game)
    check actions.len == 1
    check actions[0].kind == ActionResolveTrigger
    check actions[0].playerId == me.int32
    check not play.pendingTargeting and not play.pendingTrigger

suite "a click on the board clears the discard picks":
  let heap = Card(name: "Heap", kind: Trinket, class: some(Mage),
    rules: rules(on(eachTurn(You), toss(2))))

  proc discarding(): (TablePlay, GameState, int) =
    ## The human's turn has begun with Heap asking for two discards.
    var game = newGame(Mage, Warrior, 11)
    let me = game.currentPlayer
    game.players[me].board.add MinionState(id: 1, owner: me, card: heap,
      enteredTurn: game.turnNumber)
    game.nextMinionId = 2
    game.finishTurn()
    game.finishTurn()
    var play = initTablePlay(1)
    play.resetTable()
    play.startTossPicking(game)
    (play, game, me)

  test "the picks are cleared and the discard still waits":
    var (play, game, me) = discarding()
    check play.tossPicking
    let hand = game.players[me].hand.len
    play.updateTossPicking(game, 0, pick = true, clear = false)
    check play.tossPicks == @[0]
    play.updateTossPicking(game, -1, pick = true, clear = false,
      overBoard = true)
    check play.tossPicks.len == 0
    check play.tossPicking
    check play.statusMessage == "Discard picks cleared."
    check game.players[me].hand.len == hand

  test "with nothing picked, it does nothing":
    var (play, game, me) = discarding()
    let status = play.statusMessage
    discard play.audio.takeSounds()
    play.updateTossPicking(game, -1, pick = true, clear = false,
      overBoard = true)
    check play.statusMessage == status
    check play.audio.takeSounds().len == 0

  test "off the board, it does nothing":
    var (play, game, me) = discarding()
    play.updateTossPicking(game, 0, pick = true, clear = false)
    play.updateTossPicking(game, -1, pick = true, clear = false)
    check play.tossPicks == @[0]
