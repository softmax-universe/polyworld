## Several attackers at one target: the rules' chain, the action that
## carries it, the clicks that pick it, and the table's overlapping lunges.
import std/[math, unittest]
import vmath
import ../play, ../core/[replays, sim], ../scene/table,
  ../vfx/vfxrenderer, ../net/multiplayer

let
  wall = Card(name: "Wall", energyCost: 0, kind: Minion, rules: rules(),
    power: 0, toughness: 10)
  # Fires once when its owner's hero is attacked, and its owner must aim
  # it: the attack chain waits for that choice.
  echoTrap = Card(name: "Echo", energyCost: 0, kind: Trinket,
    rules: rules(on(attacked(You),
      damage(1, target({kind: {Hero}})),
      destroy(self()))))
  # Sends every attacking minion back to hand the first time its owner's
  # hero is attacked.
  sweep = Card(name: "Sweep", energyCost: 0, kind: Trinket,
    rules: rules(on(attacked(You),
      bounce(game.board.getCards({kind: {Minion}, owner: AllOpponents})),
      destroy(self()))))

proc poses(player, count: int): seq[CardPose] =
  for i in 0 ..< count:
    result.add CardPose(position: vec3(i.float32 * 2, 0, player.float32 * 4))

proc origin(player: int): CardPose = CardPose()

proc feet(player: int): Vec3 = vec3(0, 0, player.float32 * 6)

proc shown(player: int): bool = true

proc flatTable(): TableLayout =
  TableLayout(handPoses: poses, boardPoses: poses, deckPose: origin,
    discardPose: origin, spellPose: origin, heroPosition: feet,
    handVisible: shown)

proc attackTurn(seed = 21'i64): (GameState, int, int) =
  ## Three ready Bears (3/2) on the current player's board, ids 1 to 3, and
  ## nothing on the enemy's.
  var game = newGame(Warrior, Mage, seed)
  let
    me = game.currentPlayer
    enemy = 1 - me
  game.players[me].board = @[]
  for id in 1 .. 3:
    game.players[me].board.add MinionState(id: id, owner: me,
      card: baseCardNamed("Bear"), currentToughness: 2, canAttack: true)
  game.players[enemy].board = @[]
  game.nextMinionId = 10
  discard game.takeVisualEvents()
  (game, me, enemy)

proc attacked(game: GameState, id: int): bool =
  let location = game.minionLocation(id)
  location.found and
    game.players[location.player].board[location.index].hasAttacked

proc newTable(): TablePlay =
  result = initTablePlay(1)
  result.resetTable()

proc step(play: var TablePlay, game: var GameState, time: var float32,
    dt = 1'f32 / 240) =
  time += dt
  play.animations.advanceAnimations(dt)
  play.discardFlights.advanceAnimations(dt)
  play.activeVfx.advance(dt)
  discard play.advanceAttack(game, dt)
  play.presentVisualEvents(game, flatTable(), time)

proc runUntil(play: var TablePlay, game: var GameState, time: var float32,
    until: float32) =
  while time < until:
    play.step(game, time)

proc flashesOn(play: TablePlay, target: Choice): int =
  for effect in play.activeVfx:
    if effect.kind == DamageFlashVfx and effect.target == target:
      inc result

suite "the rules' attack chain":
  test "the attackers hit one after another, in order":
    var (game, me, enemy) = attackTurn()
    let life = game.players[enemy].life
    check game.multiAttack([1, 2, 3], heroChoice(enemy))
    check game.players[enemy].life == life - 9
    check game.attacked(1) and game.attacked(2) and game.attacked(3)

  test "once the target is gone, the rest drop and stay ready":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: baseCardNamed("Bear"), currentToughness: 2)]
    game.nextMinionId = 11
    check game.multiAttack([1, 2, 3], creatureChoice(enemy, 10))
    check not game.minionLocation(10).found
    check not game.attacked(2) and not game.attacked(3)
    check game.attackStep(2, heroChoice(enemy)) == AttackNow

  test "an attacker that has left the board by its turn is skipped":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: sweep)]
    game.nextMinionId = 11
    let life = game.players[enemy].life
    check game.multiAttack([1, 2, 3], heroChoice(enemy))
    # The first hit, then Sweep sends every Bear home: none is left.
    check game.players[enemy].life == life - 3
    check game.players[me].board.len == 0

  test "a choice an attack fires stops the chain; the rest stay ready":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: echoTrap)]
    game.nextMinionId = 11
    let life = game.players[enemy].life
    check game.multiAttack([1, 2, 3], heroChoice(enemy))
    check game.waitingChoice
    check game.players[enemy].life == life - 3
    check not game.attacked(2) and not game.attacked(3)
    check game.attackStep(2, heroChoice(enemy)) == AwaitChoice
    check game.resolvePendingTrigger(@[heroChoice(me)])
    check game.multiAttack([2, 3], heroChoice(enemy))
    check game.players[enemy].life == life - 9

  test "every attacker must be able to attack when the chain starts":
    var (game, me, enemy) = attackTurn()
    let life = game.players[enemy].life
    check not game.multiAttack([], heroChoice(enemy))
    check not game.multiAttack([1, 1], heroChoice(enemy))
    check not game.multiAttack([1, 99], heroChoice(enemy))
    check not game.multiAttack([1, 2], heroChoice(me))
    check game.players[enemy].life == life
    check not game.attacked(1)

suite "the action that carries the chain":
  test "a lone attacker is still a plain Attack, for older clients":
    let single = attackAction(0, [1], heroChoice(1))
    check single.kind == ActionAttack
    check single.attacker == 1
    check single.indices.len == 0
    check single.attackers == @[1]
    let several = attackAction(0, [2, 1, 3], heroChoice(1))
    check several.kind == ActionMultiAttack
    check several.indices == @[2'i32, 1, 3]
    check several.attackers == @[2, 1, 3]
    check several.choices.toChoices == @[heroChoice(1)]

  test "the action applies the chain, and refuses a bad one":
    var (game, me, enemy) = attackTurn()
    let life = game.players[enemy].life
    check not game.applyAction(attackAction(me, [1, 1], heroChoice(enemy)))
    check game.applyAction(attackAction(me, [3, 1], heroChoice(enemy)))
    check game.players[enemy].life == life - 6
    check game.attacked(3) and game.attacked(1) and not game.attacked(2)

  test "the wire format carries it unchanged":
    let
      action = attackAction(1, [4, 2], creatureChoice(0, 7))
      decoded = decodeSubmission(encodeSubmission(
        ActionSubmission(revision: 5, action: action))).action
    check decoded.kind == ActionMultiAttack
    check decoded.playerId == 1
    check decoded.attackers == @[4, 2]
    check decoded.choices.toChoices == @[creatureChoice(0, 7)]

suite "picking the attackers":
  test "each click on a ready minion adds it; a second click drops it":
    var (game, me, enemy) = attackTurn()
    var play = newTable()
    let layout = flatTable()
    play.attackInput(game, layout, Canceled, creatureChoice(me, 2),
      false, true, false)
    play.attackInput(game, layout, Canceled, creatureChoice(me, 1),
      false, true, false)
    play.attackInput(game, layout, Canceled, creatureChoice(me, 3),
      false, true, false)
    check play.selectedAttackers == @[2, 1, 3]
    play.attackInput(game, layout, Canceled, creatureChoice(me, 1),
      false, true, false)
    check play.selectedAttackers == @[2, 3]

  test "clicks on what isn't a target are ignored":
    var (game, me, enemy) = attackTurn()
    game.players[me].board[0].hasAttacked = true
    var play = newTable()
    let layout = flatTable()
    play.selectedAttackers = @[2]
    # A minion that already attacked, and an enemy minion that isn't
    # attackable now (no legal target under the mouse).
    play.attackInput(game, layout, Canceled, creatureChoice(me, 1),
      false, true, false)
    play.attackInput(game, layout, Canceled, creatureChoice(enemy, 10),
      false, true, false)
    # Off the board, or over a hero that isn't a target.
    play.attackInput(game, layout, Canceled, Canceled, false, true, false)
    check play.selectedAttackers == @[2]
    check not play.attackActive

  test "the empty board, a right-click and Escape cancel them all":
    var (game, me, enemy) = attackTurn()
    var play = newTable()
    let layout = flatTable()
    play.selectedAttackers = @[1, 2]
    play.attackInput(game, layout, Canceled, Canceled, true, true, false)
    check play.selectedAttackers.len == 0
    play.selectedAttackers = @[1, 2]
    play.attackInput(game, layout, Canceled, Canceled, false, false, true)
    check play.selectedAttackers.len == 0

  test "a target sends them, in the order they were picked":
    var (game, me, enemy) = attackTurn()
    var play = newTable()
    play.selectedAttackers = @[3, 1]
    check play.attackChoices(game).len > 0
    play.attackInput(game, flatTable(), heroChoice(enemy), Canceled,
      false, true, false)
    check play.selectedAttackers.len == 0
    check play.attackActive
    check play.attackChain.len == 2
    check play.attackChain[0].minion == 3 and play.attackChain[0].started
    check play.attackChain[1].minion == 1 and not play.attackChain[1].started

  test "online, they are submitted as one action":
    var (game, me, enemy) = attackTurn()
    let life = game.players[enemy].life
    var
      play = newTable()
      sent: seq[ReplayAction]
    play.submitAction = proc(action: ReplayAction): bool =
      sent.add action
      true
    play.selectedAttackers = @[2, 3]
    play.attackInput(game, flatTable(), heroChoice(enemy), Canceled,
      false, true, false)
    check sent.len == 1
    check sent[0].kind == ActionMultiAttack
    check sent[0].attackers == @[2, 3]
    check play.selectedAttackers.len == 0
    # The relay applies it; the table waits for that.
    check not play.attackActive
    check game.players[enemy].life == life

suite "the table's chain":
  test "each attacker leaves AttackOverlap before the one ahead is back":
    var
      (game, me, enemy) = attackTurn()
      play = newTable()
      time = 0'f32
      secondLeft = -1'f32
      lifeAfterFirst, lifeBeforeSecond = -1
    let life = game.players[enemy].life
    play.startAttack(game, flatTable(), [1, 2], heroChoice(enemy))
    check play.attackChain[0].started and not play.attackChain[1].started
    while play.attackActive and time < 3:
      play.step(game, time)
      if secondLeft < 0 and play.attackChain.len == 2 and
          play.attackChain[1].started:
        secondLeft = time
        # Both cards are out of their slots at once.
        check play.lungingMinions() == @[1, 2]
      # The first hit lands at 0.22 s, the second at 0.49 s.
      if lifeAfterFirst < 0 and time >= 0.25'f32:
        lifeAfterFirst = game.players[enemy].life
      if lifeBeforeSecond < 0 and time >= 0.45'f32:
        lifeBeforeSecond = game.players[enemy].life
    let leaves =
      AttackLungeDuration + AttackReturnDuration - AttackOverlap
    check abs(secondLeft - leaves) < 0.01'f32
    check abs(time - (leaves + AttackLungeDuration +
      AttackReturnDuration)) < 0.01'f32
    check lifeAfterFirst == life - 3
    check lifeBeforeSecond == life - 3
    check game.players[enemy].life == life - 6

  test "the next hit flashes as it lands, over the flash ahead of it":
    var
      (game, me, enemy) = attackTurn()
      play = newTable()
      time = 0'f32
    play.startAttack(game, flatTable(), [1, 2], heroChoice(enemy))
    let secondLands =
      AttackLungeDuration + AttackReturnDuration - AttackOverlap +
        AttackLungeDuration
    play.runUntil(game, time, secondLands + 0.02'f32)
    check play.flashesOn(heroChoice(enemy)) == 2

  test "once the target is gone the rest stay home, still ready":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: baseCardNamed("Bear"), currentToughness: 2)]
    game.nextMinionId = 11
    var
      play = newTable()
      time = 0'f32
    play.startAttack(game, flatTable(), [1, 2, 3],
      creatureChoice(enemy, 10), resumable = true)
    play.runUntil(game, time, 2)
    check not play.attackActive
    check not game.minionLocation(10).found
    check not game.attacked(2) and not game.attacked(3)
    check play.resumeAttackers.len == 0

  test "the rest stay picked once the chain is done, for a new target":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: baseCardNamed("Bear"), currentToughness: 2)]
    game.nextMinionId = 11
    var
      play = newTable()
      time = 0'f32
    let life = game.players[enemy].life
    play.startAttack(game, flatTable(), [1, 2, 3],
      creatureChoice(enemy, 10), resumable = true)
    # The first hit kills the target; its attacker is still on its way
    # back, so nothing is picked yet.
    play.runUntil(game, time, AttackLungeDuration + 0.05'f32)
    check not game.minionLocation(10).found
    check play.attackActive
    check play.selectedAttackers.len == 0
    play.runUntil(game, time, 2)
    check not play.attackActive
    check play.selectedAttackers == @[2, 3]
    check play.statusMessage == TargetGoneHint
    check heroChoice(enemy) in play.attackChoices(game)
    play.attackInput(game, flatTable(), heroChoice(enemy), Canceled,
      false, true, false)
    check play.selectedAttackers.len == 0
    check play.attackActive
    play.runUntil(game, time, 4)
    check game.attacked(2) and game.attacked(3)
    check game.players[enemy].life == life - 6

  test "a bot's chain leaves nothing picked when its target dies":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: baseCardNamed("Bear"), currentToughness: 2)]
    game.nextMinionId = 11
    var
      play = newTable()
      time = 0'f32
    play.startAttack(game, flatTable(), [1, 2, 3],
      creatureChoice(enemy, 10))
    play.runUntil(game, time, 2)
    check not play.attackActive
    check play.selectedAttackers.len == 0

  test "a chain that wins the game leaves nothing picked":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].life = 3
    var
      play = newTable()
      time = 0'f32
    play.startAttack(game, flatTable(), [1, 2, 3], heroChoice(enemy),
      resumable = true)
    play.runUntil(game, time, 2)
    check game.gameOver
    check not play.attackActive
    check play.selectedAttackers.len == 0

  test "a choice holds the rest back; they attack once it's made":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: echoTrap)]
    game.nextMinionId = 11
    var
      play = newTable()
      time = 0'f32
    let life = game.players[enemy].life
    play.startAttack(game, flatTable(), [1, 2, 3], heroChoice(enemy),
      resumable = true)
    play.runUntil(game, time, 2)
    check not play.attackActive
    check game.waitingChoice
    check play.resumeAttackers == @[2, 3]
    # Nothing goes while the choice waits.
    play.attackInput(game, flatTable(), Canceled, Canceled, false, false,
      false)
    check not play.attackActive
    check game.resolvePendingTrigger(@[heroChoice(me)])
    play.attackInput(game, flatTable(), Canceled, Canceled, false, false,
      false)
    check play.attackActive
    check play.resumeAttackers.len == 0
    play.runUntil(game, time, 4)
    check game.attacked(2) and game.attacked(3)
    check game.players[enemy].life == life - 9

  test "a held chain whose target is gone by then is picked again":
    var (game, me, enemy) = attackTurn()
    var play = newTable()
    play.resumeAttackers = @[2, 3]
    play.resumeTarget = creatureChoice(enemy, 42)
    play.attackInput(game, flatTable(), Canceled, Canceled, false, false,
      false)
    check not play.attackActive
    check play.resumeAttackers.len == 0
    check not game.attacked(2)
    check play.selectedAttackers == @[2, 3]
    check play.statusMessage == TargetGoneHint

  test "a relayed chain shows each hit as its lunge lands":
    var (game, me, enemy) = attackTurn()
    let before = game.copyGameState()
    check game.multiAttack([1, 2], heroChoice(enemy))
    var
      play = newTable()
      time = 0'f32
    play.showAttack(before, flatTable(), [1, 2], heroChoice(enemy))
    check play.attackChain.len == 2
    check play.attackChain[0].beat < play.attackChain[1].beat
    play.presentVisualEvents(game, flatTable(), time)
    check play.activeVfx.len == 0
    play.runUntil(game, time, AttackLungeDuration + 0.01'f32)
    check play.flashesOn(heroChoice(enemy)) == 1
    check play.queuedEvents.len > 0
    play.runUntil(game, time, AttackLungeDuration + AttackReturnDuration -
      AttackOverlap + AttackLungeDuration + 0.01'f32)
    check play.flashesOn(heroChoice(enemy)) == 2
    play.runUntil(game, time, 3)
    check not play.attackActive
    check play.presentationIdle(game)

  test "a relayed chain a choice stopped holds the rest for its sender":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: echoTrap)]
    game.nextMinionId = 11
    let before = game.copyGameState()
    check game.multiAttack([1, 2, 3], heroChoice(enemy))
    var play = newTable()
    play.showAttack(before, flatTable(), [1, 2, 3], heroChoice(enemy),
      resumable = true)
    check play.attackChain.len == 1
    check play.resumeAttackers == @[2, 3]
    var watcher = newTable()
    watcher.showAttack(before, flatTable(), [1, 2, 3], heroChoice(enemy))
    check watcher.resumeAttackers.len == 0

  test "a relayed chain whose target died picks the rest for its sender":
    var (game, me, enemy) = attackTurn()
    game.players[enemy].board = @[MinionState(id: 10, owner: enemy,
      card: baseCardNamed("Bear"), currentToughness: 2)]
    game.nextMinionId = 11
    let before = game.copyGameState()
    check game.multiAttack([1, 2, 3], creatureChoice(enemy, 10))
    var
      play = newTable()
      watcher = newTable()
      time = 0'f32
      watcherTime = 0'f32
    play.showAttack(before, flatTable(), [1, 2, 3],
      creatureChoice(enemy, 10), resumable = true)
    watcher.showAttack(before, flatTable(), [1, 2, 3],
      creatureChoice(enemy, 10))
    check play.attackChain.len == 1
    check play.selectedAttackers.len == 0
    var shown = game.copyGameState()
    play.runUntil(game, time, 2)
    watcher.runUntil(shown, watcherTime, 2)
    check not play.attackActive
    check play.selectedAttackers == @[2, 3]
    check watcher.selectedAttackers.len == 0
