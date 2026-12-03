## A tap or click in hand lands on the card where it is drawn. A hovered or
## aimed card rises and covers its neighbour, and a tap after it (a finger
## leaves the last card raised) must take that card, not the one under it.
import std/unittest
import vmath
import ../play, ../core/sim, ../scene/table

const
  Slant = vec3(0, -1, -1)  ## A camera above and in front of the hand.
  Overlap = 0.5'f32  ## Inside both cards: A spans x <= 0.725, B x >= 0.175.

proc rayTo(point: Vec3): tuple[origin, direction: Vec3] =
  let direction = normalize(Slant)
  (point - direction * 10, direction)

proc twoCards(): seq[CardPose] =
  ## Card A, then card B overlapping its right side, flat on the table.
  @[CardPose(position: vec3(0, CardPlaneY, 0)),
    CardPose(position: vec3(0.9, CardPlaneY, 0))]

suite "a tap in hand takes the card as drawn":
  test "at rest, the later card lies on top":
    check handCardUnder(rayTo(vec3(Overlap, CardPlaneY, 0)), twoCards()) == 1

  test "a raised card covers its neighbour":
    let ray = rayTo(vec3(Overlap, CardPlaneY + HoverLift, 0))
    check handCardUnder(ray, twoCards()) == 1
    check handCardUnder(ray, twoCards(), [HoverLift, 0]) == 0

  test "a raised card is hit where it rose to":
    # Past its resting edge: that far, the ray misses both cards at rest.
    let ray = rayTo(vec3(-0.3, CardPlaneY + HoverLift, -0.95))
    check handCardUnder(ray, twoCards()) == -1
    check handCardUnder(ray, twoCards(), [HoverLift, 0]) == 0

  test "a raised card is still hit where it rose from":
    # Otherwise the edge it left would drop it, and it would rise again.
    let ray = rayTo(vec3(-0.3, CardPlaneY, 1.0))
    check handCardUnder(ray, twoCards(), [HoverLift, 0]) == 0

  test "lifts for another hand size are stale":
    let ray = rayTo(vec3(Overlap, CardPlaneY + HoverLift, 0))
    check handCardUnder(ray, twoCards(), [HoverLift]) == 1

proc archerHand(hand: openArray[string], energy: int):
    (TablePlay, GameState, int) =
  var game = newGame(Archer, Mage, 17)
  let me = game.currentPlayer
  game.players[me].hand = @[]
  for name in hand:
    game.players[me].hand.add baseCardNamed(name)
  game.players[me].energy = energy
  game.players[me].totalEnergy = energy
  var play = initTablePlay(1)
  play.resetTable()
  (play, game, me)

proc poses(player, count: int): seq[CardPose] =
  for _ in 0 ..< count:
    result.add CardPose()

proc origin(player: int): CardPose = CardPose()

proc feet(player: int): Vec3 = vec3(0, 0, 0)

proc shown(player: int): bool = true

proc flatTable(): TableLayout =
  TableLayout(handPoses: poses, boardPoses: poses, deckPose: origin,
    discardPose: origin, spellPose: origin, heroPosition: feet,
    handVisible: shown)

suite "the hand's lifts match how it is drawn":
  test "the hovered card rises, the others stay":
    let (play, game, me) = archerHand(["Bolt", "Sniper", "Bolt"], 4)
    check play.handLifts(game, me, 1) == @[0'f32, HoverLift, 0]
    check play.handLifts(game, me, -1) == @[0'f32, 0, 0]

  test "a spell being aimed stays raised":
    var (play, game, me) = archerHand(["Bolt", "Sniper"], 4)
    check not play.playHandCard(game, flatTable(), 0)
    check play.aimingFromHand(0)
    check play.handLifts(game, me, -1) == @[HoverLift, 0]

  test "a card picked to discard rises less":
    var (play, game, me) = archerHand(["Bolt", "Sniper", "Bolt"], 4)
    game.pendingToss = PendingToss(player: me, count: 1)
    play.tossPicking = true
    play.tossPicks = @[2]
    check play.handLifts(game, me, 0) == @[HoverLift, 0, TargetLift]
