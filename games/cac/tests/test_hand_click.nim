## A click on a card in hand while another card's target is being chosen.
## The hand keeps looking playable then, so the click must either play the
## clicked card or say why it can't, never vanish.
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

suite "a click in hand while a spell is aimed":
  test "plays the clicked card instead: the spell isn't paid yet":
    var (play, game, me) = archerTurn(["Bolt", "Sniper"], 4)
    check not play.playHandCard(game, flatTable(), 0)
    check play.aimingFromHand(0)
    check play.playHandCard(game, flatTable(), 1)
    check not play.pendingTargeting
    check not play.aimingFromHand(0)
    check game.players[me].hand.names == @["Bolt"]
    check game.players[me].board.mapIt(it.card.name) == @["Sniper"]
    check game.players[me].energy == 2

  test "online, the clicked card is submitted and the spell's aim ends":
    var
      (play, game, me) = archerTurn(["Bolt", "Sniper"], 4)
      actions: seq[ReplayAction]
    play.submitAction = proc(action: ReplayAction): bool =
      actions.add action
      true
    let before = game.stateHash
    check not play.playHandCard(game, flatTable(), 0)
    check play.aimingFromHand(0)
    check play.playHandCard(game, flatTable(), 1)
    check not play.pendingTargeting
    check actions.len == 1
    check actions[0].kind == ActionPlayCard and actions[0].handIndex == 1
    check game.stateHash == before

  test "a card it can't afford says so and leaves the spell aimed":
    var (play, game, me) = archerTurn(["Bolt", "Sharpshooter"], 2)
    discard play.playHandCard(game, flatTable(), 0)
    discard play.audio.takeSounds()
    check not play.playHandCard(game, flatTable(), 1)
    check ErrorSound in play.audio.takeSounds()
    check play.aimingFromHand(0)
    check game.players[me].hand.names == @["Bolt", "Sharpshooter"]

suite "a click in hand while a card in play is aimed":
  test "the minion entering play takes its target first, and says so":
    var (play, game, me) = archerTurn(["Sharpshooter", "Sniper"], 6)
    check play.playHandCard(game, flatTable(), 0)
    check play.pendingTargeting
    discard play.audio.takeSounds()
    # Sniper is now the first card in hand.
    check not play.playHandCard(game, flatTable(), 0)
    check ErrorSound in play.audio.takeSounds()
    check "Sharpshooter" in play.statusMessage
    check play.pendingTargeting
    check game.players[me].hand.names == @["Sniper"]
    check game.players[me].board.mapIt(it.card.name) == @["Sharpshooter"]
    check game.players[me].energy == 3

  test "online, the minion shown entering play does too":
    var
      (play, game, me) = archerTurn(["Sharpshooter", "Sniper"], 6)
      actions: seq[ReplayAction]
    play.submitAction = proc(action: ReplayAction): bool =
      actions.add action
      true
    check play.playHandCard(game, flatTable(), 0)
    check play.pendingTargeting
    # The table plays from the game it shows: the minion already in play.
    var table = play.targetingGame(game)
    check table.players[me].hand.names == @["Sniper"]
    check not play.playHandCard(table, flatTable(), 0)
    check actions.len == 0
    check play.pendingTargeting
    check "Sharpshooter" in play.statusMessage

  test "a waiting trigger takes its target first":
    # Post copies a cheap Archer minion; the copy's shot waits for its owner.
    var (play, game, me) = archerTurn(["Post", "Sharpshooter", "Sniper"], 9)
    check play.playHandCard(game, flatTable(), 0)
    check play.playHandCard(game, flatTable(), 0)
    play.takePick(game, flatTable(), heroChoice(1 - me))
    check game.waitingTrigger
    play.startTriggerTargeting(game)
    discard play.audio.takeSounds()
    check not play.playHandCard(game, flatTable(), 0)
    check ErrorSound in play.audio.takeSounds()
    check game.players[me].hand.names == @["Sniper"]
    check play.pendingTargeting and play.pendingTrigger
    check game.waitingTrigger

  test "a card the rules turn down still gets an answer":
    # The copy's shot waits, but the table isn't aiming it (a bot's would).
    var (play, game, me) = archerTurn(["Post", "Sharpshooter", "Sniper"], 9)
    check play.playHandCard(game, flatTable(), 0)
    check play.playHandCard(game, flatTable(), 0)
    play.takePick(game, flatTable(), heroChoice(1 - me))
    check game.waitingTrigger and not play.pendingTargeting
    discard play.audio.takeSounds()
    check not play.playHandCard(game, flatTable(), 0)
    check ErrorSound in play.audio.takeSounds()
    check play.statusMessage == "Sniper can't be played now."
    check game.players[me].hand.names == @["Sniper"]

suite "the hand looks playable only when a click plays it":
  test "it does with nothing aimed, or a spell still in hand":
    var (play, game, me) = archerTurn(["Bolt", "Sniper"], 4)
    check play.handOpen
    discard play.playHandCard(game, flatTable(), 0)
    check play.pendingTargeting and play.handOpen

  test "it doesn't while a card in play waits for its target":
    var (play, game, me) = archerTurn(["Sharpshooter", "Sniper"], 6)
    discard play.playHandCard(game, flatTable(), 0)
    check play.pendingTargeting and not play.handOpen
    play.takePick(game, flatTable(), heroChoice(1 - me))
    check play.handOpen

  test "nor while one shown entering play online does":
    var (play, game, me) = archerTurn(["Sharpshooter", "Sniper"], 6)
    play.submitAction = proc(action: ReplayAction): bool = true
    discard play.playHandCard(game, flatTable(), 0)
    check play.pendingPreview.isSome and not play.handOpen
