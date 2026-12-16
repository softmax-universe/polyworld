## Playing the game on a table, shared by every game mode: where the mouse
## is, the card being played and its targets, cards in flight, and the
## visual beats the game's effects play in. A mode says where things sit
## with a TableLayout; the rules stay in the core.
import std/[math, options, random, strformat]
import chroma, silky, vmath, windy
import core/sim, scene/table, scene/heroes, core/bots, core/replays,
  scene/cardrenderer, vfx/vfxrenderer, audios
import polyworld/soundassets

type
  TableLayout* = object
    ## Where one game mode puts each player's cards and hero, read live:
    ## the layout may follow the camera or the seat in front of it.
    handPoses*: proc(player, count: int): seq[CardPose]
    boardPoses*: proc(player, count: int): seq[CardPose]
    deckPose*: proc(player: int): CardPose
    discardPose*: proc(player: int): CardPose
    spellPose*: proc(player: int): CardPose
      ## Where a played spell floats while its effects play out.
    heroPosition*: proc(player: int): Vec3
      ## A hero's feet.
    handVisible*: proc(player: int): bool
      ## The hand is shown face up.
    drawVisible*: proc(player: int): bool
      ## The player's drawn cards fly face up. When unset, they do when
      ## their hand is shown face up.
    overBoard*: proc(point: Vec3): bool
      ## A point on the card plane is on the empty board, where a click
      ## answers "no target".
    heroLungePoint*: proc(fromPose: CardPose, hero: Vec3): Vec3
      ## Where a minion attacking the hero at `hero` lunges to. When unset,
      ## it lunges most of the way there, as it does at a minion.

  DyingMinion* = object
    ## A slain minion held where it died until the effects aimed at it end.
    ## It keeps its board slot, so neighbours don't shift until it leaves.
    target*: Choice
    card*: Card
    power*: int  ## Live power when it died.
    heroClass*: HeroClass
    boardIndex*: int  ## Live board index just before it was removed.
    atLunge*: bool  ## Slain while attacking: held at `lungePoint`.
    held*: bool  ## Its death's beat hasn't played yet: it stays put.
    bouncing*: bool
      ## Not slain: a bounced or stolen card holding its slot until its
      ## beat, when it flies to a hand or another board instead of the
      ## discard pile.
    home*: int  ## Whose discard pile a slain card goes to.
    lungePoint*: Vec3

  LevelUpBadge* = object
    ## A class card just raised this player: their class icon rises beside
    ## their hero for a moment.
    player*: int
    heroClass*: HeroClass
    startedAt*: float32

  FadingArrow* = object
    ## A target just chosen: its arrow stays where it was aimed and fades.
    start*, finish*: Vec3
    bornAt*: float32  ## Table time it was first drawn, or -1 until then.

  AttackLunge* = object
    ## One attacker of a chain, on its own clock: out to the target, then
    ## back to its slot.
    minion*: int
    ranged*: bool  ## It shoots: its lunge plays the bow.
    started*: bool
    elapsed*: float32  ## Since its lunge started.
    landed*: bool  ## Its hit is applied or, for a relayed attack, shown.
    beat*: int
      ## A relayed attack's last visual beat from this hit, released when
      ## it lands; -1 when the hit is applied as it lands.

  CastSpell* = object
    ## A played spell floating above its caster's board. It's already in the
    ## discard pile in the rules; it flies there once the table settles.
    card*: Card
    heroClass*: HeroClass
    owner*: int

  TablePlay* = object
    ## What the table shows on top of the game's state.
    audio*: TableAudio
    silentThroughBeat: int = -1
      ## Hidden or recovered beats remain silent after playback resumes.
    submitAction*: proc(action: ReplayAction): bool
      ## Queues a human action for a network match instead of changing its
      ## confirmed game state. Nil keeps local play immediate.
    recorder*: ReplayRecorder
      ## Captures completed local actions; network and replay tables leave it nil.
    pendingReplayAction: ReplayAction
      ## Keeps a permanent's original hand index until its targets are settled.
    pendingTargeting*: bool
    pendingCardIndex*: int
    pendingSourceId*: int
      ## The card in play whose rule is being aimed: a minion just played,
      ## a network permanent's predicted id, or a trigger's card.
    pendingPreview*: Option[GameState]
      ## A network permanent enters play in this private copy as soon as it
      ## is clicked, so the table shows it there while its targets are
      ## chosen and until the relay confirms the play. The confirmed game
      ## and its hand remain untouched.
    pendingCard*: Card
    pendingChoices*: seq[Choice]
    pendingPicks*: seq[Choice]  ## Targets chosen so far for pendingCard.
    pendingTrigger*: bool  ## Targeting answers a waiting trigger.
    chooseStart*: float32  ## When the offered options appeared.
    choosePicked*: Option[int]
      ## The option taken, while its animation plays. None until a player
      ## picks one: a table reset must never start out holding a branch.
    choosePickedAt*: float32
    tossPicking*: bool  ## The human is choosing cards to discard.
    tossPicks*: seq[int]  ## Hand positions picked so far.
    animations*: seq[CardAnimation]
    discardFlights*: seq[CardAnimation]  ## Never block input or bots.
    activeVfx*: seq[ActiveVfx]
    dyingMinions*: seq[DyingMinion]
    castSpell*: Option[CastSpell]  ## Held above the board until it settles.
    queuedEvents*: seq[VisualEvent]  ## Visual events waiting for their beat.
    hiddenSummons*: seq[int]
      ## Summoned minions per player whose beat hasn't played yet. They're
      ## the last cards on that board and take no room until they appear.
    lastBeatWasDraw*: bool
    lastDrawStart*: float32
    levelUps*: seq[LevelUpBadge]
      ## Class icons rising beside the heroes that just levelled up.
    fadingArrows*: seq[FadingArrow]
      ## Targets just chosen, by anyone: their arrows fade where they were.
    heroDeaths*: seq[float32]
      ## When each player's hero started dying, or -1 while alive.
    deathDiscard*: seq[float32]
      ## How long one card of a dead player's hand flies to the pile. Their
      ## cards leave one after another, so the whole hand always takes
      ## DeathDiscardSeconds. 0 for a player who isn't dying.
    selectedAttackers*: seq[int]
      ## The human's minions about to attack, in the order they were picked.
    attackChain*: seq[AttackLunge]
      ## The attackers at `attackTarget`, in order. Each leaves
      ## AttackOverlap before the one ahead of it is back in its slot.
    attackTarget*: Choice
    attackPoint*: Vec3
      ## Where the attackers lunge. Captured when the attack starts,
      ## because a slain defender leaves the board mid-animation.
    attackShown*: bool
      ## The game already holds the chain's hits (a relayed action), so the
      ## lunges only show them: each one's beats wait for it to land.
    attackBeatCap*: int  ## While hits are shown, later beats wait.
    attackResumes*: bool
      ## The human's chain: attackers a choice holds back attack later.
    resumeAttackers*: seq[int]
      ## Attackers a waiting choice held back. Once it's made they attack
      ## `resumeTarget`, unless it's gone by then.
    resumeTarget*: Choice
    stoppedAttackers*: seq[int]
      ## The human's attackers left out when their target died. Once the
      ## chain is done they are picked again, to attack a new target.
    statusMessage*: string
    visualRng*: Rand
      ## Visual seeds never advance the game's RNG.

proc drawFaceUp*(layout: TableLayout, player: int): bool =
  if layout.drawVisible.isNil: layout.handVisible(player)
  else: layout.drawVisible(player)

const
  LevelUpSeconds* = 1.4'f32  ## A class icon rising beside its hero.
  LevelUpIcon*: array[HeroClass, string] = [
    "hud/class-archer", "hud/class-warrior", "hud/class-mage"]
  LevelUpInk*: array[HeroClass, Vec4] = [
    vec4(0.56, 0.78, 0.57, 1), vec4(0.89, 0.50, 0.41, 1),
    vec4(0.61, 0.69, 0.92, 1)]  ## The HUD's class colours.
  ChooseAppearSeconds* = 0.3'f32  ## The offered cards rising into place.
  ChoosePickSeconds* = 0.32'f32  ## The chosen card taking the table.
  AttackLungeDuration* = 0.22'f32
  AttackReturnDuration* = 0.30'f32
  AttackOverlap* = 0.25'f32
    ## A chain's next attacker leaves this long before the one ahead of it
    ## is back in its slot.

proc aiming*(play: TablePlay): bool =
  ## The human is picking a target on the table for the pending card or
  ## trigger (not a branch on the choose screen).
  play.pendingTargeting and play.pendingChoices.len > 0 and
    play.pendingChoices[0].kind != OptionChoice

proc choosing*(play: TablePlay): bool =
  ## The pending card is offering branches to choose between, so the table
  ## shows them instead of asking for a target on the board.
  play.pendingTargeting and play.pendingChoices.len > 0 and
    play.pendingChoices[0].kind == OptionChoice

proc targetingGame*(play: TablePlay, game: GameState): GameState =
  ## The game as the table shows it: with a network permanent already in
  ## play while it is being played.
  if play.pendingPreview.isSome: play.pendingPreview.get
  else: game

proc aimingFromHand*(play: TablePlay, handIndex: int): bool =
  ## The hand card being aimed: a spell, which stays in hand until it
  ## resolves. A minion or trinket is aimed from play instead.
  play.pendingTargeting and play.pendingPreview.isNone and
    handIndex == play.pendingCardIndex

proc handOpen*(play: TablePlay): bool =
  ## A click on a card in hand plays it now: nothing is being aimed, or
  ## only a spell still in hand, which nothing has been paid for yet, so the
  ## clicked card is played instead. A card already entering play, or a
  ## trigger, takes its target first.
  not play.pendingTargeting or
    (not play.pendingTrigger and play.pendingCard.kind == Spell and
      play.pendingPreview.isNone)

proc stopTargeting*(play: var TablePlay) =
  play.pendingTargeting = false
  play.pendingReplayAction = ReplayAction()
  play.pendingCardIndex = -1
  play.pendingPreview = none(GameState)
  play.choosePicked = none(int)
  play.pendingPicks.setLen(0)
  play.pendingChoices.setLen(0)

proc dropUnconfirmedPreview*(play: var TablePlay, awaitingRelay: bool) =
  ## A network permanent stays shown in play until the relay applies its
  ## play. If the relay answers without applying it, it goes back to hand.
  if play.pendingPreview.isSome and not play.pendingTargeting and
      not awaitingRelay:
    play.pendingPreview = none(GameState)

proc initTablePlay*(visualSeed: int64): TablePlay =
  TablePlay(pendingCardIndex: -1, attackTarget: Canceled,
    resumeTarget: Canceled, visualRng: initRand(visualSeed))

proc initTablePlay*(): TablePlay =
  TablePlay(pendingCardIndex: -1, attackTarget: Canceled,
    resumeTarget: Canceled, visualRng: initRand())

proc attackActive*(play: TablePlay): bool =
  ## Attackers are lunging, or waiting for their turn in the chain.
  play.attackChain.len > 0

proc attackLanded*(play: TablePlay): bool =
  ## Every hit of the chain has landed, though attackers may still be on
  ## their way back to their slots.
  for lunge in play.attackChain:
    if not lunge.landed:
      return false
  true

proc recordAccepted*(play: var TablePlay, game: GameState,
    action: ReplayAction) =
  ## Records one completed local action and its resulting canonical state.
  if play.recorder == nil:
    return
  if play.recorder.data.hashes.len >= MaxReplayHashes or
    play.recorder.data.actions.len >= MaxReplayActions:
      raise newException(ReplayError, "The replay recording is full.")
  var recorded = action
  recorded.tick = play.recorder.data.hashes.len.uint32 + 1
  let hash = game.stateHash()
  play.recorder.record(recorded)
  play.recorder.recordHash(hash)

proc silenceAudioThrough*(play: var TablePlay, game: GameState) =
  ## Silences queued history without discarding its visual presentation.
  play.silentThroughBeat = max(play.silentThroughBeat, game.visualBeat)
  for event in play.queuedEvents:
    play.silentThroughBeat = max(play.silentThroughBeat, event.beat)
  play.audio.syncAudio(game)

proc setAudioEnabled*(play: var TablePlay, game: GameState, enabled: bool) =
  ## Sets presentation audibility and quietly consumes hidden notifications.
  play.audio.silent = not enabled
  if not enabled:
    play.silenceAudioThrough(game)

proc queuedDraw*(queued: openArray[VisualEvent], owner, index: int): bool =
  ## A card still on its way to the hand (drawn or bounced) whose beat
  ## hasn't played yet stays out of the hand.
  for event in queued:
    if event.target.owner == owner and
        ((event.kind == DrawVfx and event.boardIndex == index) or
          (event.kind == BounceVfx and event.handIndex == index)):
      return true

proc queuedTosses*(play: TablePlay, owner: int): int =
  ## Cards already discarded whose beat hasn't played: still shown in hand.
  for event in play.queuedEvents:
    if event.kind == TossVfx and event.target.owner == owner:
      inc result

proc queuedSummon*(queued: openArray[VisualEvent], minionId: int): bool =
  ## A summoned or stolen minion whose beat hasn't played yet stays off its
  ## new board.
  for event in queued:
    if event.kind in {SummonVfx, GainControlVfx} and
        event.target.kind == CreatureChoice and
        event.target.creatureId == minionId:
      return true

proc mousePlanePoint*(
    window: Window,
    viewProjection: Mat4,
    planeY: float32
): tuple[hit: bool, point: Vec3] =
  let
    ray = mouseRay(window, viewProjection)
  if abs(ray.direction.y) < 1e-5'f32:
    return
  let distance = (planeY - ray.origin.y) / ray.direction.y
  if distance <= 0:
    return
  (true, ray.origin + ray.direction * distance)

proc mouseOverBoard*(
    window: Window,
    viewProjection: Mat4,
    layout: TableLayout
): bool =
  let hit = mousePlanePoint(window, viewProjection, CardPlaneY)
  hit.hit and layout.overBoard(hit.point)

proc choiceIsLegal*(
    choices: openArray[Choice],
    wanted: Choice
): bool =
  for choice in choices:
    if choice == wanted:
      return true

proc selectableTargetCount*(choices: openArray[Choice]): int =
  for choice in choices:
    if not choice.isNoTarget:
      inc result

proc handCardUnder*(
    ray: tuple[origin, direction: Vec3],
    poses: openArray[CardPose],
    lifts: openArray[float32] = []
): int =
  ## The card in hand under `ray`, as drawn: a card raised by `lifts`
  ## (see handLifts) covers its neighbours, so it is tested first, where it
  ## is drawn. Then every card at its place, the last one on top, so a card
  ## that rose stays hit where it was. Lifts for another hand size are
  ## stale and ignored.
  result = -1
  let raised = lifts.len == poses.len
  if raised:
    for i in countdown(poses.high, 0):
      if lifts[i] > 0:
        var pose = poses[i]
        pose.position.y += lifts[i]
        if rayCardOffset(ray, pose) >= 0:
          return i
  for i in countdown(poses.high, 0):
    if rayCardOffset(ray, poses[i]) >= 0:
      return i

proc hoveredCard*(
    window: Window,
    viewProjection: Mat4,
    game: GameState,
    layout: TableLayout,
    handOwner = -1,
    lifts: openArray[float32] = []
): int =
  ## The hovered card in `handOwner`'s hand (default: the current player),
  ## with its cards raised by `lifts`, as last drawn (see handCardUnder).
  let playerIndex = if handOwner >= 0: handOwner else: game.currentPlayer
  handCardUnder(mouseRay(window, viewProjection),
    layout.handPoses(playerIndex, game.players[playerIndex].hand.len), lifts)

proc hoveredHeroTarget*(
    window: Window,
    viewProjection: Mat4,
    game: GameState,
    layout: TableLayout,
    choices: openArray[Choice]
): Choice =
  ## The hit area follows the hero on screen: as wide as the target ring
  ## drawn at its feet, and at least as tall as the body it covers. A
  ## fixed pixel radius would miss at another resolution, camera or size.
  const HeroTargetRadius = 0.95'f32 ## Matches the ring drawn around a hero.
  result = Canceled
  var closestRatio = 1.0'f32
  for playerIndex in 0 ..< game.playerCount:
    let wanted = heroChoice(playerIndex)
    if not choices.choiceIsLegal(wanted):
      continue
    let
      feet = layout.heroPosition(playerIndex)
      center = screenPosition(window, feet + vec3(0, HeroHeight * 0.5'f32, 0),
        viewProjection)
      head = screenPosition(window, feet + vec3(0, HeroHeight, 0),
        viewProjection)
      side = screenPosition(window, feet + vec3(HeroTargetRadius, 0, 0),
        viewProjection)
      ground = screenPosition(window, feet, viewProjection)
      radius = max(abs(side.x - ground.x), abs(center.y - head.y))
      delta = center - window.mousePos.vec2
      ratio = (delta.x * delta.x + delta.y * delta.y) /
        max(radius * radius, 1.0'f32)
    if ratio <= closestRatio:
      closestRatio = ratio
      result = wanted

proc boardSlots*(
    play: TablePlay,
    owner,
    liveCount: int
): seq[int] =
  ## Presented board order: live indices 0 ..< liveCount, with each dying
  ## minion (as -1 - its index in `dying`) back where it stood. Re-inserting
  ## the newest first undoes the removals in reverse, so every slot lands
  ## exactly where it was. Summons still waiting for their beat are left
  ## out, so the cards already shown don't shift before they appear.
  let hidden =
    if owner < play.hiddenSummons.len: play.hiddenSummons[owner] else: 0
  for i in 0 ..< max(0, liveCount - hidden):
    result.add i
  for i in countdown(play.dyingMinions.high, 0):
    if play.dyingMinions[i].target.owner == owner:
      result.insert(-1 - i, min(play.dyingMinions[i].boardIndex, result.len))

proc liveBoardPose*(
    play: TablePlay,
    layout: TableLayout,
    owner,
    liveIndex,
    liveCount: int
): CardPose =
  ## A card left out of the layout (a summon whose beat hasn't played)
  ## gets the first slot; it isn't drawn until it appears. An empty
  ## layout still has one slot to hand out.
  let
    slots = play.boardSlots(owner, liveCount)
    poses = layout.boardPoses(owner, max(1, slots.len))
  poses[clamp(slots.find(liveIndex), 0, poses.high)]

proc attackLungePoint*(play: TablePlay, layout: TableLayout,
    fromPose: CardPose): Vec3 =
  ## Far end of the lunge: toward the hero, or just short of a defender
  ## so both cards stay visible.
  if play.attackTarget.kind == HeroChoice and
      not layout.heroLungePoint.isNil:
    layout.heroLungePoint(fromPose, play.attackPoint)
  else:
    fromPose.position + (play.attackPoint - fromPose.position) * 0.8'f32 +
      vec3(0, 0.3, 0)

proc lunging*(lunge: AttackLunge): bool =
  ## Out of its slot: on its way to the target, or back.
  lunge.started and
    lunge.elapsed < AttackLungeDuration + AttackReturnDuration

proc chainLunge*(play: TablePlay,
    minionId: int): tuple[found: bool, lunge: AttackLunge] =
  ## The minion's place in the attack chain, if it has one.
  for lunge in play.attackChain:
    if lunge.minion == minionId:
      return (true, lunge)

proc lungingMinions*(play: TablePlay): seq[int] =
  ## The attackers out of their slots now, drawn by their attack.
  for lunge in play.attackChain:
    if lunge.lunging:
      result.add lunge.minion

proc attackCardPose*(play: TablePlay, layout: TableLayout,
    fromPose: CardPose, lunge: AttackLunge): CardPose =
  ## Places an attacker on its lunge path for drawing and picking. One that
  ## hasn't left yet is still in its slot.
  if not lunge.started:
    return fromPose
  let
    forward = play.attackLungePoint(layout, fromPose)
    outward = lunge.elapsed < AttackLungeDuration
    raw =
      if outward: clamp(lunge.elapsed / AttackLungeDuration, 0.0'f, 1.0'f)
      else:
        clamp((lunge.elapsed - AttackLungeDuration) / AttackReturnDuration,
          0.0'f, 1.0'f)
    eased = raw * raw * (3.0'f - 2.0'f * raw)
  if outward:
    result.position = fromPose.position +
      (forward - fromPose.position) * eased
    result.position.y += sin(PI.float32 * raw) * 0.8'f
  else:
    result.position = forward + (fromPose.position - forward) * eased
    result.position.y += sin(PI.float32 * raw) * 0.4'f
  result.yaw = fromPose.yaw
  result.frameYaw = fromPose.frameYaw

proc dyingPose*(
    play: TablePlay,
    layout: TableLayout,
    index,
    liveCount: int
): CardPose =
  ## A slain attacker follows its lunge until it lands, then stays there.
  let
    dying = play.dyingMinions[index]
    owner = dying.target.owner
    slots = play.boardSlots(owner, liveCount)
    poses = layout.boardPoses(owner, max(1, slots.len))
  result = poses[clamp(slots.find(-1 - index), 0, poses.high)]
  if dying.atLunge:
    let chained = play.chainLunge(dying.target.creatureId)
    if chained.found and not chained.lunge.landed:
      result = play.attackCardPose(layout, result, chained.lunge)
    else:
      result.position = dying.lungePoint

proc hoveredCreatureTarget*(
    window: Window,
    viewProjection: Mat4,
    game: GameState,
    play: TablePlay,
    layout: TableLayout,
    choices: openArray[Choice]
): Choice =
  result = Canceled
  let hit = mousePlanePoint(window, viewProjection, CardPlaneY)
  if not hit.hit:
    return
  for playerIndex in 0 ..< game.playerCount:
    let player = game.players[playerIndex]
    for minionIndex in countdown(player.board.high, 0):
      let
        minion = player.board[minionIndex]
        wanted = creatureChoice(playerIndex, minion.id)
      if not choices.choiceIsLegal(wanted):
        continue
      if mouseHitsCard(
          window,
          viewProjection,
          play.liveBoardPose(layout, playerIndex, minionIndex, player.board.len)
      ):
        return wanted

proc hoveredWorldTarget*(
    window: Window,
    viewProjection: Mat4,
    game: GameState,
    play: TablePlay,
    layout: TableLayout,
    choices: openArray[Choice]
): Choice =
  result = hoveredCreatureTarget(
    window,
    viewProjection,
    game,
    play,
    layout,
    choices
  )
  if result.isCanceled:
    result = hoveredHeroTarget(window, viewProjection, game, layout, choices)

proc addDrawAnimation*(
    play: var TablePlay,
    game: GameState,
    layout: TableLayout,
    playerIndex: int,
    hidden = true,
    handIndex = -1,
    delay = 0.0'f32
) =
  ## Flies a card from the deck to `handIndex` (default: the last slot).
  ## `delay` holds it on the deck first, so cards drawn together follow
  ## one another.
  if game.players[playerIndex].hand.len == 0:
    return
  let
    destinationIndex =
      if handIndex in 0 ..< game.players[playerIndex].hand.len: handIndex
      else: game.players[playerIndex].hand.high
    sourcePose = stackTopPose(
      layout.deckPose(playerIndex),
      game.players[playerIndex].deck.len + 1
    )
    destinationPose = layout.handPoses(
      playerIndex,
      game.players[playerIndex].hand.len
    )[destinationIndex]
  var flight = newDrawAnimation(
    game.players[playerIndex].hand[destinationIndex],
    game.players[playerIndex].heroClass,
    sourcePose, destinationPose, playerIndex, destinationIndex, hidden)
  flight.elapsed = -delay
  play.animations.add flight

proc addOpeningHands*(play: var TablePlay, game: GameState,
    layout: TableLayout) =
  ## The deal that starts a game: every card in every hand flies from its
  ## own deck, a seat at a time around the table, each leaving before the
  ## one before it lands.
  play.audio.syncAudio(game)
  var
    dealt = 0
    widest = 0
    total = 0
  for player in game.players:
    widest = max(widest, player.hand.len)
    total += player.hand.len
  if total > 0:
    play.audio.queueSound(CardDrawSound)
  # A table of seven deals faster instead of taking half a minute.
  let stagger =
    if total > 1: min(DrawStagger, OpeningDealSeconds / (total - 1).float32)
    else: 0.0'f32
  for slot in 0 ..< widest:
    for playerIndex in 0 ..< game.playerCount:
      let player = game.players[playerIndex]
      if slot >= player.hand.len:
        continue
      # The deck stood this tall when this card left it.
      var flight = newDrawAnimation(
        player.hand[slot], player.heroClass,
        stackTopPose(layout.deckPose(playerIndex),
          player.deck.len + player.hand.len - slot),
        layout.handPoses(playerIndex, player.hand.len)[slot],
        playerIndex, slot, not layout.drawFaceUp(playerIndex))
      flight.elapsed = -stagger * dealt.float32
      play.animations.add flight
      inc dealt

proc holdCastSpell*(play: var TablePlay, layout: TableLayout, card: Card,
    heroClass: HeroClass, owner: int, sourcePose: CardPose) =
  ## A played spell flies from the hand to the spot it floats in, and waits
  ## there. Two spells never overlap, but if one somehow arrives while
  ## another floats, the older one leaves for the pile.
  play.audio.queueSound(CardPlaySound)
  if play.castSpell.isSome:
    let held = play.castSpell.get
    play.discardFlights.add newCardAnimation(held.card, held.heroClass,
      layout.spellPose(held.owner), stackTopPose(
        layout.discardPose(held.owner), 1),
      suppressDiscardOwner = held.owner)
  play.animations.add newCardAnimation(card, heroClass, sourcePose,
    layout.spellPose(owner), suppressCastSpell = true)
  play.castSpell = some(CastSpell(card: card,
    heroClass: heroClass, owner: owner))

proc animateTransition*(play: var TablePlay, layout: TableLayout,
    before, after: GameState, choices: seq[Choice] = @[],
    playedIndex = -1, placedId = 0) =
  ## The server and local bot use the same card movement as human input.
  ## `choices` select the branch to show. `playedIndex` identifies the hand
  ## card in a confirmed action; otherwise the local bot's choice is used.
  ## `placedId` is a minion the table already showed entering play, so it
  ## doesn't fly from the hand again.
  if after.turnNumber != before.turnNumber:
    # Draws animate from their DrawVfx events.
    return
  let owner = before.currentPlayer
  let oldPlayer = before.players[owner]
  let newPlayer = after.players[owner]
  if oldPlayer.hand.len > 0:
    var sourceIndex = playedIndex
    if sourceIndex notin 0 ..< oldPlayer.hand.len:
      # The built-in bot always chooses the first affordable card.
      sourceIndex = 0
      for i, card in oldPlayer.hand:
        if before.playCost(owner, card) <= oldPlayer.energy:
          sourceIndex = i
          break
    let source = layout.handPoses(owner, oldPlayer.hand.len)[sourceIndex]
    # Only the card that left the hand flies from it; minions its rules
    # summoned enter after it and appear on their own beat.
    for i, minion in newPlayer.board:
      if not before.minionLocation(minion.id).found:
        if minion.id == placedId:
          break
        play.audio.queueSound(CardPlaySound)
        play.animations.add newCardAnimation(minion.card, newPlayer.heroClass,
          source, layout.boardPoses(owner, i + 1)[i],
          suppressBoardId = minion.id)
        break
    if newPlayer.discardPile.len > oldPlayer.discardPile.len and
        newPlayer.hand.len < oldPlayer.hand.len:
      let played = newPlayer.discardPile[^1]
      if played.kind == Spell:
        play.holdCastSpell(layout,
          played.pickedFace(choices, before.boardCards()),
          newPlayer.heroClass, owner, source)
      else:
        play.audio.queueSound(CardPlaySound)
        play.animations.add newCardAnimation(played,
          newPlayer.heroClass, source,
          stackTopPose(layout.discardPose(owner), newPlayer.discardPile.len),
          suppressDiscardOwner = owner)

proc presentedCardPose*(play: TablePlay, game: GameState, layout: TableLayout,
    target: Choice, slot, count: int): CardPose =
  ## Where a targeted card is shown right now: its live slot, or the slot
  ## it's held in while its death or bounce waits for its beat. Only if
  ## it's neither does the slot it had when the event was recorded count.
  let location = game.minionLocation(target.creatureId)
  if location.found:
    return play.liveBoardPose(layout, location.player, location.index,
      game.players[location.player].board.len)
  for i, held in play.dyingMinions:
    if held.target == target:
      return play.dyingPose(layout, i,
        game.players[target.owner].board.len)
  layout.boardPoses(target.owner, max(1, count))[
    clamp(slot, 0, max(0, count - 1))]

proc countHiddenSummons*(play: var TablePlay, playerCount: int) =
  play.hiddenSummons = newSeq[int](playerCount)
  for event in play.queuedEvents:
    # A stolen minion joins the end of its new board, as a summon does.
    if event.kind in {SummonVfx, GainControlVfx}:
      inc play.hiddenSummons[event.target.owner]

proc presentationIdle*(play: TablePlay, game: GameState): bool =
  ## Nothing is animating and no visual beat is still waiting to play,
  ## including events the game produced that the UI hasn't taken yet.
  play.animations.len == 0 and play.activeVfx.len == 0 and
    play.queuedEvents.len == 0 and game.visualEvents.len == 0

proc spellDiscards*(play: TablePlay, owner: int): int =
  ## A played spell already in the discard pile but still shown on the board.
  if play.castSpell.isSome and play.castSpell.get.owner == owner: 1 else: 0

proc spellSettled*(play: TablePlay, game: GameState): bool =
  ## Every animation and effect is done and nothing waits on the player, so
  ## a floating spell can leave for the discard pile.
  play.presentationIdle(game) and play.dyingMinions.len == 0 and
    not play.pendingTargeting and not play.tossPicking and
    not game.waitingToss and not game.waitingTrigger

proc dyingDiscards*(play: TablePlay, owner: int): int =
  ## Slain cards already in the discard pile but still shown on the board.
  for dying in play.dyingMinions:
    if dying.home == owner and not dying.bouncing:
      inc result

proc resetTable*(play: var TablePlay) =
  ## A new game: nothing from the last one is still on its way.
  play = TablePlay(
    audio: TableAudio(silent: play.audio.silent),
    submitAction: play.submitAction,
    recorder: play.recorder,
    pendingCardIndex: -1,
    attackTarget: Canceled,
    resumeTarget: Canceled,
    visualRng: play.visualRng
  )

type
  InspectedCard* = object
    ## The card the inspector shows large, as the table shows it.
    found*: bool
    card*: Card
    power*, toughness*: int  ## A minion in play's live stats, else -1.
    rules*: seq[RuleLine]  ## A card in play's changed rules.
    extraCost*: int  ## A card in hand's surcharge.

proc show(result: var InspectedCard, minion: MinionState) =
  ## A card in play, with its live stats and rules.
  result.card = minion.card
  result.found = true
  result.rules = minion.ruleLines
  if minion.card.kind == Minion:
    result.power = minion.power
    result.toughness = minion.currentToughness
  else:
    result.power = -1
    result.toughness = -1

proc promptSource*(play: TablePlay, game: GameState): InspectedCard =
  ## The card asking the human for a choice: the card or trigger whose
  ## rule is being aimed (the branch taken, for one that offered a choice),
  ## or the card asking for discards. Not found when nothing asks.
  result.power = -1
  result.toughness = -1
  if play.aiming:
    result.card = play.pendingCard.pickedFace(play.pendingPicks,
      play.targetingGame(game).boardCards())
    result.found = true
    result.extraCost = game.extraCost(game.currentPlayer, play.pendingCard)
  elif play.tossPicking and game.waitingToss:
    let
      pending = game.pendingToss
      location =
        if pending.sourceId != 0: game.minionLocation(pending.sourceId)
        else: (found: false, player: -1, index: -1)
    if location.found:
      result.show(game.players[location.player].board[location.index])
    elif pending.sourcePlayer in 0 ..< game.playerCount:
      # A spell, or a card that has left play: as printed, from the pile.
      let pile = game.players[pending.sourcePlayer].discardPile
      for i in countdown(pile.high, 0):
        if pile[i].name == pending.source:
          result.card = pile[i]
          result.found = true
          break

proc inspectedCard*(
    window: Window,
    viewProjection: Mat4,
    game: GameState,
    play: TablePlay,
    layout: TableLayout,
    hoverIndex: int,
    handOwner = -1
): InspectedCard =
  ## The card to show large: the hovered hand card, the closest board card
  ## under the mouse with its live stats, or the visible top of a discard
  ## pile, as printed. With nothing hovered while a card asks for a choice,
  ## that card (`promptSource`). `handOwner` is whose hand `hoverIndex` is
  ## in (default: the current player).
  result.power = -1
  result.toughness = -1
  # One card: the closest under the mouse. Its stats come from it alone,
  # never left over from another card the mouse also touches.
  var
    nearest = high(float32)
    under = (found: false, owner: -1, index: -1)
  for owner in 0 ..< game.playerCount:
    for i, minion in game.players[owner].board:
      if play.animations.boardCardSuppressed(minion.id) or
          play.queuedEvents.queuedSummon(minion.id):
        continue
      let offset = mouseCardOffset(window, viewProjection,
        play.liveBoardPose(layout, owner, i, game.players[owner].board.len))
      if offset < 0 or offset >= nearest:
        continue
      nearest = offset
      under = (found: true, owner: owner, index: i)
  let
    owner = if handOwner >= 0: handOwner else: game.currentPlayer
    player = game.players[owner]
  # The spell being aimed from hand shows as the source does below: the
  # branch taken, for one that offered a choice.
  if hoverIndex >= 0 and hoverIndex < player.hand.len and
      not (play.aiming and play.aimingFromHand(hoverIndex)) and
      not play.animations.handCardSuppressed(owner, hoverIndex) and
      not play.queuedEvents.queuedDraw(owner, hoverIndex):
    result.card = player.hand[hoverIndex]
    result.found = true
    result.extraCost = game.extraCost(owner, result.card)
    return
  if under.found:
    result.show(game.players[under.owner].board[under.index])
    return
  # The visible top of a discard pile, matching how the pile is drawn:
  # cards still flying there or still dying on the board aren't shown.
  for owner in 0 ..< game.playerCount:
    let
      pile = game.players[owner].discardPile
      hiddenCards = play.queuedTosses(owner) +
        play.animations.discardCardsSuppressed(owner) +
        play.discardFlights.discardCardsSuppressed(owner) +
        play.dyingDiscards(owner) + play.spellDiscards(owner)
      shown = pile.len - hiddenCards
    if shown > 0 and mouseHitsCard(window, viewProjection,
        stackTopPose(layout.discardPose(owner), shown)):
      result.card = pile[shown - 1]
      result.found = true
      return
  result = play.promptSource(game)

proc addCardGlow*(renderer: var VfxRenderer, pose: CardPose,
    hovered, targetable, targeting: bool, time: float32) =
  if not hovered and not targetable: return
  let
    lift = (if hovered: HoverLift else: 0.0'f32) +
      (if targetable: TargetLift else: 0.0'f32)
    center = pose.position + vec3(0, lift, 0) +
      pose.cardNormal() * (CardHeight * 0.5'f32 + 0.01'f32)
    pulse = 0.88'f32 + 0.12'f32 * sin(time * 5)
  renderer.addCardHalo(center,
    pose.transformCardVector(vec3(1, 0, 0)),
    pose.transformCardVector(vec3(0, 0, 1)), vec2(CardWidth, CardDepth),
    (if targeting: TargetRed else: HoverGold),
    pulse * (if hovered: 0.2875'f32 else: 0.28'f32))

proc addReadyGlow*(renderer: var VfxRenderer, pose: CardPose,
    time: float32) =
  ## A slow green pulse around a unit that can still attack this turn.
  let
    center = pose.position +
      pose.cardNormal() * (CardHeight * 0.5'f32 + 0.01'f32)
    pulse = 0.5'f32 + 0.5'f32 * sin(time * 3.2'f32)
  renderer.addCardHalo(center,
    pose.transformCardVector(vec3(1, 0, 0)),
    pose.transformCardVector(vec3(0, 0, 1)), vec2(CardWidth, CardDepth),
    ReadyGreen, 0.2'f32 + 0.1'f32 * pulse)

proc readyToAttack*(play: TablePlay, game: GameState, viewer: int,
    minion: MinionState, viewerActs: bool): bool =
  ## Whether the table lights `minion` green: one of the viewer's units
  ## that a click would pick as an attacker now, on their turn. Not while a
  ## card or trigger is being aimed or cards are picked to discard, and not
  ## once it has a place in an attack chain (a relayed chain's attackers
  ## have hit already; a local chain's hit as their lunges land).
  viewerActs and viewer == game.currentPlayer and
    not play.pendingTargeting and not play.tossPicking and
    not play.chainLunge(minion.id).found and
    game.attackTargets(minion.id).len > 0

proc animateEntering(play: var TablePlay, layout: TableLayout,
    game: GameState, card: Card, heroClass: HeroClass, source: CardPose,
    minionId: int) =
  ## A minion or trinket played from hand flies to its own slot in `game`,
  ## counting only the cards up to it: minions its rules summon come after
  ## it and appear later.
  play.audio.queueSound(CardPlaySound)
  let
    playedIndex = game.minionLocation(minionId).index
    destinationPose = play.liveBoardPose(layout,
      game.currentPlayer, playedIndex, playedIndex + 1)
  play.animations.add newCardAnimation(card, heroClass, source,
    destinationPose, suppressBoardId = minionId)

proc refusePlay(play: var TablePlay, card: Card) =
  ## The rules turned the play down (a choice is waiting, say): the click
  ## still gets an answer.
  play.audio.queueSound(ErrorSound)
  play.statusMessage = &"{card.name} can't be played now."

proc playHandCard*(
    play: var TablePlay,
    game: var GameState,
    layout: TableLayout,
    handIndex: int
): bool =
  ## Plays the clicked hand card locally, or queues it for the relay once
  ## all targets are chosen. A minion or trinket enters play before its
  ## rules are aimed either way; over the network only the table's preview
  ## holds it until the relay applies the play. True when the play was
  ## accepted, so the hand stops hovering that card while its action is
  ## being resolved. Clicked while a spell is aimed, it is played instead of
  ## that spell; while a card in play or a trigger is aimed, it waits, and
  ## the player is told so: the hand never swallows a click unanswered.
  if play.pendingTargeting:
    if not play.handOpen:
      # Its rules are under way: they are answered first.
      play.audio.queueSound(ErrorSound)
      play.statusMessage =
        if play.pendingTrigger:
          &"{game.waitingTriggerName()} needs a target first."
        else:
          &"Choose a target for {play.pendingCard.name} first, " &
            "or click the empty board."
      return false
    if handIndex == play.pendingCardIndex:
      return false
  let
    actingPlayer = game.currentPlayer
    player = game.players[game.currentPlayer]
    card = player.hand[handIndex]
    sourcePose = layout.handPoses(game.currentPlayer, player.hand.len)[
      handIndex]
  if game.playCost(game.currentPlayer, card) > player.energy:
    play.audio.queueSound(ErrorSound)
    play.statusMessage =
      &"Not enough energy to play {card.name}."
    return false
  if play.pendingTargeting:
    # The aimed spell goes back to being a card in hand: nothing was paid.
    play.stopTargeting()
  if play.submitAction != nil:
    if card.needsChoice():
      play.pendingCard = card
      play.pendingCardIndex = handIndex
      play.pendingSourceId = 0
      play.pendingPreview = none(GameState)
      play.pendingPicks.setLen(0)
      if card.kind != Spell:
        var preview = game.copyGameState()
        play.pendingSourceId = preview.playMinion(handIndex)
        if play.pendingSourceId == 0:
          play.audio.queueSound(ErrorSound)
          play.pendingCardIndex = -1
          play.statusMessage = &"{card.name} cannot enter play."
          return false
        play.pendingChoices = preview.availableChoices(card)
        play.pendingPreview = some(preview)
      else:
        play.pendingChoices = game.availableChoices(handIndex)
      if card.kind != Spell and
          play.pendingChoices.selectableTargetCount() == 0:
        result = play.submitAction(ReplayAction(
          kind: ActionPlayCard, playerId: game.currentPlayer.int32,
          handIndex: handIndex.int32, choices: @[NoTarget].toReplay))
        play.pendingCardIndex = -1
        play.pendingPreview = none(GameState)
        play.pendingChoices.setLen(0)
        play.statusMessage =
          if result: &"{card.name} submitted."
          else: &"{card.name} could not be submitted."
        if not result:
          play.audio.queueSound(ErrorSound)
      elif play.pendingChoices.len == 0:
        play.audio.queueSound(ErrorSound)
        play.pendingCardIndex = -1
        play.pendingPreview = none(GameState)
        play.statusMessage = &"{card.name} has no valid targets."
      elif card.kind != Spell:
        # It is shown entering play now, as a local play does; it can then
        # aim at itself like any other card in play.
        play.animateEntering(layout, play.pendingPreview.get, card,
          player.heroClass, sourcePose, play.pendingSourceId)
        play.pendingTargeting = true
        play.selectedAttackers.setLen(0)
        result = true
        play.statusMessage =
          if play.choosing: &"{card.name}: choose one."
          else:
            &"{card.name} enters play. Click a highlighted minion or the empty board."
      else:
        play.audio.queueSound(SelectSound)
        play.pendingTargeting = true
        play.selectedAttackers.setLen(0)
        play.statusMessage =
          if play.choosing: &"{card.name}: choose one."
          else: &"Choose a highlighted target for {card.name}."
    else:
      result = play.submitAction(ReplayAction(
        kind: ActionPlayCard, playerId: game.currentPlayer.int32,
        handIndex: handIndex.int32, choices: @[NoTarget].toReplay))
      play.statusMessage =
        if result: &"{card.name} submitted."
        else: &"{card.name} could not be submitted."
      if not result:
        play.audio.queueSound(ErrorSound)
  elif card.needsChoice():
    if card.kind != Spell:
      let minionId = game.playMinion(handIndex)
      if minionId != 0:
        play.animateEntering(layout, game, card, player.heroClass,
          sourcePose, minionId)
        play.pendingCard = card
        play.pendingCardIndex = -1
        play.pendingReplayAction = ReplayAction(kind: ActionPlayCard,
          playerId: actingPlayer.int32, handIndex: handIndex.int32)
        play.pendingSourceId = minionId
        play.pendingPicks.setLen(0)
        play.pendingChoices = game.availableChoices(card)
        result = true
        if play.pendingChoices.selectableTargetCount() == 0:
          discard game.finishPlay(card, @[NoTarget], minionId)
          play.pendingChoices.setLen(0)
          play.statusMessage =
            &"{card.name} enters play without a target."
        else:
          play.pendingTargeting = true
          play.selectedAttackers.setLen(0)
          play.statusMessage =
            &"{card.name} enters play. Click a highlighted minion or the empty board."
      else:
        play.refusePlay(card)
    else:
      play.pendingCard = card
      play.pendingCardIndex = handIndex
      play.pendingReplayAction = ReplayAction(kind: ActionPlayCard,
        playerId: actingPlayer.int32, handIndex: handIndex.int32)
      play.pendingSourceId = 0
      play.pendingPicks.setLen(0)
      play.pendingChoices = game.availableChoices(handIndex)
      if play.pendingChoices.len == 0:
        play.audio.queueSound(ErrorSound)
        play.pendingCardIndex = -1
        play.pendingChoices.setLen(0)
        play.statusMessage =
          &"{card.name} has no valid targets."
      else:
        play.audio.queueSound(SelectSound)
        play.pendingTargeting = true
        play.selectedAttackers.setLen(0)
        play.statusMessage =
          if play.choosing: &"{card.name}: choose one."
          else: &"Click the highlighted avatar for {card.name}."
  else:
    case card.kind
    of Minion, Trinket:
      let minionId = game.playMinion(handIndex)
      if minionId != 0:
        discard game.finishPlay(card, @[NoTarget], minionId)
        play.animateEntering(layout, game, card, player.heroClass,
          sourcePose, minionId)
        play.statusMessage = &"{card.name} enters the board."
        result = true
      else:
        play.refusePlay(card)
    of Spell:
      if game.playCard(handIndex):
        play.holdCastSpell(layout, card, player.heroClass,
          game.currentPlayer, sourcePose)
        play.statusMessage = &"{card.name} resolves."
        result = true
      else:
        play.refusePlay(card)
  if result and play.submitAction == nil and not play.pendingTargeting:
    play.recordAccepted(game, ReplayAction(kind: ActionPlayCard,
      playerId: actingPlayer.int32, handIndex: handIndex.int32,
      choices: @[NoTarget].toReplay))

proc updateTossPicking*(
    play: var TablePlay,
    game: var GameState,
    hoverIndex: int,
    pick,
    clear: bool,
    overBoard = false
) =
  ## The discarding player clicks cards in hand; the last pick discards.
  ## A click on the board (`overBoard`, no hand card under the mouse), a
  ## right-click or Escape clears the picks.
  let pending = game.pendingToss
  if clear or (pick and hoverIndex < 0 and overBoard and
      play.tossPicks.len > 0):
    play.audio.queueSound(CancelSound)
    play.tossPicks.setLen(0)
    play.statusMessage = "Discard picks cleared."
  elif pick and hoverIndex >= 0:
    play.audio.queueSound(SelectSound)
    let at = play.tossPicks.find(hoverIndex)
    if at >= 0:
      play.tossPicks.delete(at)
    else:
      play.tossPicks.add hoverIndex
    if play.tossPicks.len == pending.count:
      let picks = play.tossPicks
      play.tossPicking = false
      play.tossPicks.setLen(0)
      if play.submitAction != nil:
        var indices: seq[int32]
        for index in picks:
          indices.add index.int32
        let submitted = play.submitAction(ReplayAction(
          kind: ActionToss, playerId: pending.player.int32,
          indices: indices))
        play.statusMessage =
          if submitted: &"{pending.source}: discard submitted."
          else: "Those discards could not be submitted."
      else:
        let accepted = game.resolvePendingToss(picks)
        if accepted:
          var indices: seq[int32]
          for index in picks:
            indices.add index.int32
          play.recordAccepted(game, ReplayAction(kind: ActionToss,
            playerId: pending.player.int32, indices: indices))
        play.statusMessage =
          if accepted: &"{pending.source}: discarded."
          else: "Those cards can't be discarded."

proc pendingRules(play: TablePlay, game: GameState): Rules =
  if play.pendingTrigger: game.waitingTriggerRules().rules
  else: play.pendingCard.rules

proc chooseOptions*(play: TablePlay, game: GameState): seq[Card] =
  ## One card per offered branch, each showing that branch alone.
  for option in play.pendingRules(game).options(play.pendingPicks,
      play.targetingGame(game).boardCards()):
    result.add play.pendingCard.optionCard(option)

type ArrowSource = tuple[found: bool, point: Vec3, inHand: bool]
  ## Where an arrow starts: a card in play or in a hand.

proc aimSource(play: TablePlay, game: GameState,
    layout: TableLayout): ArrowSource
proc addChoiceArrows(play: var TablePlay, game: GameState,
    layout: TableLayout, source: ArrowSource, choices: openArray[Choice])

proc takePick*(
    play: var TablePlay,
    game: var GameState,
    layout: TableLayout,
    selected: Choice
) =
  ## Records one answered choice. The card resolves once its last choice is
  ## in; a `choose` reveals the branch's own targets when its option lands.
  ## A target chosen leaves its arrow behind, fading.
  play.audio.queueSound(SelectSound)
  play.addChoiceArrows(game, layout, play.aimSource(game, layout), [selected])
  let card = play.pendingCard
  let picks = play.pendingPicks & selected
  let
    targeting = play.targetingGame(game)
    board = targeting.boardCards()
  if picks.len < play.pendingRules(game).targetCount(picks, board):
    # More to choose (Duel's second target, or a chosen branch's): offer it.
    play.pendingPicks = picks
    play.pendingChoices =
      if play.pendingTrigger:
        game.triggerChoices(play.pendingPicks)
      elif card.kind != Spell:
        targeting.availableChoices(card, play.pendingPicks)
      else:
        game.availableChoices(play.pendingCardIndex, play.pendingPicks)
    let prompt = play.pendingRules(game).targetPrompt(card, picks.len,
      play.pendingPicks, board)
    play.statusMessage =
      if play.choosing: &"{card.name}: {prompt.choose}"
      else:
        &"Choose target {play.pendingPicks.len + 1} of " &
          &"{play.pendingRules(game).targetCount(play.pendingPicks, board)} " &
          &"for {card.name}."
    return
  if play.submitAction != nil:
    let submitted = play.submitAction(ReplayAction(
      kind: (if play.pendingTrigger: ActionResolveTrigger else: ActionPlayCard),
      playerId: game.actingPlayer().int32,
      handIndex: play.pendingCardIndex.int32,
      choices: picks.toReplay))
    play.statusMessage =
      if submitted: &"{card.name}: choice submitted."
      else: &"{card.name}: choice could not be submitted."
    play.pendingTargeting = false
    play.pendingTrigger = false
    play.pendingCardIndex = -1
    # A permanent shown in play stays there until the relay applies it.
    if not submitted:
      play.pendingPreview = none(GameState)
    play.pendingPicks.setLen(0)
    play.pendingChoices.setLen(0)
    return
  var
    spellAnimation = false
    spellSourcePose: CardPose
    spellClass: HeroClass
  if card.kind == Spell and
      play.pendingCardIndex >= 0 and
      play.pendingCardIndex <
        game.players[game.currentPlayer].hand.len:
    spellAnimation = true
    spellClass =
      game.players[game.currentPlayer].heroClass
    spellSourcePose = layout.handPoses(
      game.currentPlayer,
      game.players[game.currentPlayer].hand.len
    )[play.pendingCardIndex]
  let
    triggerName = game.waitingTriggerName()
    actingPlayer = game.actingPlayer()
    resolved =
      if play.pendingTrigger:
        game.resolvePendingTrigger(picks)
      elif card.kind != Spell:
        game.finishPlay(card, picks, play.pendingSourceId)
      else:
        game.playCard(play.pendingCardIndex, picks)
  if resolved and spellAnimation:
    # A card that offered a choice floats as the branch that was taken.
    play.holdCastSpell(layout, card.pickedFace(picks, board), spellClass,
      game.currentPlayer, spellSourcePose)
  if resolved:
    var action =
      if play.pendingTrigger:
        ReplayAction(kind: ActionResolveTrigger, playerId: actingPlayer.int32)
      elif play.pendingReplayAction.kind == ActionPlayCard:
        play.pendingReplayAction
      else:
        ReplayAction(kind: ActionPlayCard, playerId: actingPlayer.int32,
          handIndex: play.pendingCardIndex.int32)
    action.choices = picks.toReplay
    play.recordAccepted(game, action)
    play.statusMessage =
      if play.pendingTrigger:
        &"{triggerName} resolves."
      elif card.kind != Spell:
        if selected.isNoTarget:
          &"{card.name}'s rule finishes without a target."
        else:
          &"{card.name}'s rule resolves."
      else:
        &"{card.name} resolves and is discarded."
  else:
    play.statusMessage = &"{card.name} could not resolve."
  play.pendingTargeting = false
  play.pendingReplayAction = ReplayAction()
  play.pendingTrigger = false
  play.pendingCardIndex = -1
  play.pendingPreview = none(GameState)
  play.pendingPicks.setLen(0)
  play.pendingChoices.setLen(0)

proc updateChoosing*(
    play: var TablePlay,
    game: var GameState,
    layout: TableLayout,
    hovered: int,
    pick,
    cancel: bool,
    time: float32
) =
  ## The choose screen: click one of the offered cards to take that branch,
  ## or cancel the card. A trigger can't be canceled, so canceling its
  ## choice declines it: no branch runs, and the rest of the trigger does.
  ## Picking plays the chosen card away first.
  if play.choosePicked.isSome:
    # The pick's animation is playing; take it once it finishes.
    if time - play.choosePickedAt >= ChoosePickSeconds:
      let option = play.choosePicked.get
      play.choosePicked = none(int)
      play.takePick(game, layout, optionChoice(option))
    return
  if cancel and play.pendingTrigger:
    let name = play.pendingCard.name
    play.takePick(game, layout, NoTarget)
    play.statusMessage = &"{name}: nothing chosen."
    return
  if cancel:
    play.audio.queueSound(CancelSound)
    if play.pendingCard.kind != Spell and play.submitAction == nil:
      if game.finishPlay(play.pendingCard, @[NoTarget], play.pendingSourceId):
        var action = play.pendingReplayAction
        action.choices = @[NoTarget].toReplay
        play.recordAccepted(game, action)
    play.statusMessage = &"{play.pendingCard.name} canceled."
    play.pendingTargeting = false
    play.pendingReplayAction = ReplayAction()
    play.pendingCardIndex = -1
    play.pendingPreview = none(GameState)
    play.pendingPicks.setLen(0)
    play.pendingChoices.setLen(0)
    return
  if pick and hovered >= 0 and hovered < play.pendingChoices.len:
    play.audio.queueSound(SelectSound)
    play.choosePicked = some(hovered)
    play.choosePickedAt = time

proc emptyBoardUnderMouse*(
    window: Window,
    viewProjection: Mat4,
    game: GameState,
    play: TablePlay,
    layout: TableLayout
): bool =
  ## The table with no minion or hero under the mouse.
  if not mouseOverBoard(window, viewProjection, layout):
    return false
  var everything: seq[Choice]
  for player in 0 ..< game.playerCount:
    everything.add heroChoice(player)
    for minion in game.players[player].board:
      everything.add creatureChoice(player, minion.id)
  hoveredWorldTarget(window, viewProjection, game, play, layout,
    everything).isCanceled

proc targetingInput*(
    play: var TablePlay,
    game: var GameState,
    layout: TableLayout,
    hovered: Choice,
    hoverIndex: int,
    overBoard,
    emptyBoard,
    pick,
    cancel: bool
) =
  ## Choosing the pending card's or trigger's targets, one per click. A
  ## click on the empty board, a right-click or Escape cancels a spell. A
  ## click on the board, a right-click or Escape ends a minion's rule or a
  ## trigger without a target. `hovered` is the legal target under the
  ## mouse, `hoverIndex` the hand card under it, `overBoard` the table under
  ## it and `emptyBoard` the table with no minion or hero under it.
  let
    card = play.pendingCard
    boardCancel = pick and hovered.isCanceled and hoverIndex < 0 and
      emptyBoard and card.kind == Spell and not play.pendingTrigger
  if cancel or boardCancel:
    play.audio.queueSound(CancelSound)
    if play.pendingTrigger:
      let name = game.waitingTriggerName()
      if play.submitAction != nil:
        let submitted = play.submitAction(ReplayAction(
          kind: ActionResolveTrigger, playerId: game.actingPlayer().int32,
          handIndex: play.pendingCardIndex.int32,
          choices: @[NoTarget].toReplay))
        play.statusMessage =
          if submitted: &"{name} submitted without a target."
          else: &"{name} could not be submitted."
      else:
        let
          actingPlayer = game.actingPlayer()
          resolved = game.resolvePendingTrigger(@[NoTarget])
        if resolved:
          play.recordAccepted(game, ReplayAction(kind: ActionResolveTrigger,
            playerId: actingPlayer.int32, choices: @[NoTarget].toReplay))
        play.statusMessage =
          if resolved: &"{name} finishes without a target."
          else: &"{name} could not resolve."
      play.pendingTrigger = false
    elif card.kind != Spell:
      if play.submitAction != nil:
        let submitted = play.submitAction(ReplayAction(
          kind: ActionPlayCard, playerId: game.currentPlayer.int32,
          handIndex: play.pendingCardIndex.int32,
          choices: @[NoTarget].toReplay))
        play.statusMessage =
          if submitted: &"{card.name} submitted without a target."
          else: &"{card.name} could not be submitted."
        if not submitted:
          play.pendingPreview = none(GameState)
      else:
        if game.finishPlay(card, @[NoTarget], play.pendingSourceId):
          var action = play.pendingReplayAction
          action.choices = @[NoTarget].toReplay
          play.recordAccepted(game, action)
        play.statusMessage =
          &"{card.name}'s rule finishes without a target."
    else:
      play.statusMessage = &"{card.name} canceled."
    play.pendingTargeting = false
    play.pendingReplayAction = ReplayAction()
    play.pendingCardIndex = -1
    play.pendingPicks.setLen(0)
    play.pendingChoices.setLen(0)
  elif pick:
    var selectedChoice = hovered
    if selectedChoice.isCanceled and
        card.kind != Spell and
        hoverIndex < 0 and
        overBoard and
        play.pendingChoices.choiceIsLegal(NoTarget):
      selectedChoice = NoTarget
    if not selectedChoice.isCanceled:
      play.takePick(game, layout, selectedChoice)

proc updateTargeting*(
    play: var TablePlay,
    game: var GameState,
    layout: TableLayout,
    window: Window,
    viewProjection: Mat4,
    hoverIndex: int,
    pick,
    cancel: bool
): Choice =
  ## `targetingInput` with what is under the mouse. Returns the hovered
  ## target, for highlighting.
  let shown = play.targetingGame(game)
  result = hoveredWorldTarget(window, viewProjection, shown, play, layout,
    play.pendingChoices)
  let
    overBoard = pick and result.isCanceled and hoverIndex < 0 and
      mouseOverBoard(window, viewProjection, layout)
    emptyBoard = overBoard and
      emptyBoardUnderMouse(window, viewProjection, shown, play, layout)
  play.targetingInput(game, layout, result, hoverIndex, overBoard,
    emptyBoard, pick, cancel)

proc attackPointFor*(play: TablePlay, game: GameState, layout: TableLayout,
    target: Choice): Vec3 =
  ## Where an attacker lunges: the defender's slot, or the hero's feet.
  if target.kind == CreatureChoice:
    let location = game.minionLocation(target.creatureId)
    if location.found:
      return play.liveBoardPose(layout, location.player, location.index,
        game.players[location.player].board.len).position
  layout.heroPosition(target.owner)

const AttackHint* =
  "Click more of your minions, or an enemy minion or hero to attack. " &
    "Right-click cancels."

proc newLunge(game: GameState, minionId: int): AttackLunge =
  result = AttackLunge(minion: minionId, beat: -1)
  let location = game.minionLocation(minionId)
  if location.found:
    result.ranged =
      game.players[location.player].board[location.index].hasKeyword(Ranged)

proc beginChain(play: var TablePlay, game: GameState, layout: TableLayout,
    target: Choice) =
  play.attackChain.setLen(0)
  play.selectedAttackers.setLen(0)
  play.attackTarget = target
  play.attackPoint = play.attackPointFor(game, layout, target)
  play.attackShown = false
  play.attackResumes = false
  play.stoppedAttackers.setLen(0)

proc holdAttackers(play: var TablePlay, attackers: openArray[int],
    target: Choice) =
  ## A choice stopped the human's chain: these attack once it's made.
  play.resumeAttackers = @attackers
  play.resumeTarget = target

const TargetGoneHint* = "The target is gone: click a new one for the rest."

proc canRetarget(game: GameState): bool =
  ## A chain stopped by its target's death, not by the end of the game or
  ## of its attacker's hero: the rest can still attack something else.
  not game.gameOver and not game.dead(game.currentPlayer)

proc pickStoppedAttackers(play: var TablePlay) =
  ## Once the chain is done, picks again the human's attackers its
  ## target's death left out, for a new target.
  if play.attackChain.len > 0 or play.stoppedAttackers.len == 0:
    return
  play.selectedAttackers = play.stoppedAttackers
  play.stoppedAttackers.setLen(0)
  play.statusMessage = TargetGoneHint

proc launchNext(play: var TablePlay, game: GameState) =
  ## Starts the chain's next attacker once its turn comes: when the one
  ## ahead of it has hit and is AttackOverlap from its slot. A hit the game
  ## still has to apply asks `attackStep` first, as `multiAttack` does.
  var next = 0
  while next < play.attackChain.len and play.attackChain[next].started:
    inc next
  if next >= play.attackChain.len:
    return
  if next > 0:
    let ahead = play.attackChain[next - 1]
    if not ahead.landed or ahead.elapsed <
        AttackLungeDuration + AttackReturnDuration - AttackOverlap:
      return
  if not play.attackShown:
    while next < play.attackChain.len:
      case game.attackStep(play.attackChain[next].minion, play.attackTarget)
      of AttackNow:
        break
      of SkipAttacker:
        play.attackChain.delete(next)
      of StopAttacks:
        if play.attackResumes and game.canRetarget:
          for lunge in play.attackChain[next .. ^1]:
            play.stoppedAttackers.add lunge.minion
        play.attackChain.setLen(next)
      of AwaitChoice:
        if play.attackResumes:
          var held: seq[int]
          for lunge in play.attackChain[next .. ^1]:
            held.add lunge.minion
          play.holdAttackers(held, play.attackTarget)
        play.attackChain.setLen(next)
    if next >= play.attackChain.len:
      return
  play.attackChain[next].started = true
  play.audio.queueSound(
    if play.attackChain[next].ranged: BowSound else: SwordSound)

proc startAttack*(play: var TablePlay, game: GameState, layout: TableLayout,
    attackers: openArray[int], target: Choice, resumable = false) =
  ## The attackers lunge at `target` one after another, each hitting as its
  ## lunge lands, as `multiAttack` would apply them. Attacks never end a
  ## turn. A `resumable` chain is the human's: attackers a choice holds
  ## back wait in `resumeAttackers`.
  play.beginChain(game, layout, target)
  play.attackResumes = resumable
  for minionId in attackers:
    play.attackChain.add game.newLunge(minionId)
  play.launchNext(game)
  play.pickStoppedAttackers()

proc showAttack*(play: var TablePlay, before: GameState, layout: TableLayout,
    attackers: openArray[int], target: Choice, resumable = false) =
  ## A relayed attack, whose hits the game already holds. The chain runs
  ## again on a copy of `before` to learn which attackers hit and the
  ## visual beats each one made: those wait for its lunge to land.
  play.beginChain(before, layout, target)
  play.attackShown = true
  play.attackBeatCap = before.visualBeat
  var game = before.copyGameState()
  for i, minionId in attackers:
    case game.attackStep(minionId, target)
    of AttackNow:
      var lunge = game.newLunge(minionId)
      discard game.attack(minionId, target)
      lunge.beat = game.visualBeat
      play.attackChain.add lunge
    of SkipAttacker:
      discard
    of StopAttacks:
      if resumable and game.canRetarget:
        play.stoppedAttackers = attackers[i .. ^1]
      break
    of AwaitChoice:
      if resumable:
        play.holdAttackers(attackers[i .. ^1], target)
      break
  play.launchNext(game)
  play.pickStoppedAttackers()

proc advanceAttack*(play: var TablePlay, game: var GameState,
    dt: float32): bool =
  ## Plays the chain's lunges, each on its own clock, and applies each hit
  ## as its lunge lands. True on the frame the last attacker is back in
  ## its slot.
  if play.attackChain.len == 0:
    return
  for lunge in play.attackChain.mitems:
    if lunge.started:
      lunge.elapsed += dt
  for lunge in play.attackChain.mitems:
    if lunge.started and not lunge.landed and
        lunge.elapsed >= AttackLungeDuration:
      lunge.landed = true
      if play.attackShown:
        play.attackBeatCap = max(play.attackBeatCap, lunge.beat)
      else:
        # Each hit is its own Attack in a local recording, as it lands:
        # a choice it raises is made before the next attacker goes.
        let player = game.currentPlayer
        if game.attack(lunge.minion, play.attackTarget):
          play.recordAccepted(game, ReplayAction(kind: ActionAttack,
            playerId: player.int32, attacker: lunge.minion.int32,
            choices: @[play.attackTarget].toReplay))
  var i = 0
  while i < play.attackChain.len:
    if play.attackChain[i].started and not play.attackChain[i].lunging:
      play.attackChain.delete(i)
    else:
      inc i
  play.launchNext(game)
  play.pickStoppedAttackers()
  play.attackChain.len == 0

proc beatReleased(play: TablePlay, beat: int): bool =
  ## A relayed attack's beats wait for the lunge whose hit made them.
  not play.attackShown or play.attackChain.len == 0 or
    beat <= play.attackBeatCap

proc attackChoices*(play: var TablePlay, game: GameState): seq[Choice] =
  ## What the selected attackers can all hit. Drops any that can no longer
  ## attack.
  if play.attackActive:
    return
  var kept: seq[int]
  for minionId in play.selectedAttackers:
    let targets = game.attackTargets(minionId)
    if targets.len == 0:
      continue  # It left the board or can no longer attack.
    if kept.len == 0:
      result = targets
    else:
      var shared: seq[Choice]
      for target in result:
        if target in targets:
          shared.add target
      result = shared
    kept.add minionId
  play.selectedAttackers = kept

proc sendAttack(play: var TablePlay, game: GameState, layout: TableLayout,
    attackers: seq[int], target: Choice): bool =
  ## The human's attackers go at `target`: through the relay in a network
  ## match, or straight onto the table.
  if play.submitAction != nil:
    result = play.submitAction(
      attackAction(game.currentPlayer, attackers, target))
    play.statusMessage =
      if result: "Attack submitted."
      else: "The attack could not be submitted."
    if result:
      play.selectedAttackers.setLen(0)
  else:
    play.startAttack(game, layout, attackers, target, resumable = true)
    play.statusMessage = "Attacking!"
    result = true

proc resumeAttack*(play: var TablePlay, game: GameState,
    layout: TableLayout): bool =
  ## Once the choice that stopped the human's chain is made, sends the
  ## attackers it held back at the same target. If it's gone by then, they
  ## are picked again for a new one. True while that takes the human's
  ## input.
  if play.resumeAttackers.len == 0 or play.attackActive:
    return false
  var
    ready: seq[int]
    gone = false
  for minionId in play.resumeAttackers:
    case game.attackStep(minionId, play.resumeTarget)
    of AttackNow: ready.add minionId
    of SkipAttacker: discard
    of AwaitChoice: return true
    of StopAttacks:
      gone = true
      break
  let
    target = play.resumeTarget
    held = play.resumeAttackers
  play.resumeAttackers.setLen(0)
  play.resumeTarget = Canceled
  if gone:
    if game.canRetarget:
      play.selectedAttackers = held
      play.statusMessage = TargetGoneHint
  elif ready.len > 0 and not play.sendAttack(game, layout, ready, target):
    # The relay is busy: try again next frame.
    play.holdAttackers(ready, target)
  true

proc attackInput*(
    play: var TablePlay,
    game: GameState,
    layout: TableLayout,
    clicked,
    hoveredBoard: Choice,
    emptyBoard,
    pick,
    cancel: bool
) =
  ## The human picks any of their minions, then clicks an enemy minion or
  ## hero: they attack it one after another, in the order they were picked.
  ## Clicking a picked minion again drops it. A click on the empty board,
  ## a right-click or Escape cancels; clicks on anything else do nothing.
  ## `clicked` is the target under the mouse the picked minions can all
  ## hit, `hoveredBoard` any minion under it, and `emptyBoard` the table
  ## with no card or hero under it.
  if play.resumeAttack(game, layout):
    return
  if pick:
    if not clicked.isCanceled:
      # A copy: starting the chain clears the selection it is read from.
      let attackers = play.selectedAttackers
      discard play.sendAttack(game, layout, attackers, clicked)
    elif hoveredBoard.kind == CreatureChoice:
      if hoveredBoard.owner != game.currentPlayer:
        return  # Not a target now: ignored.
      let
        minionId = hoveredBoard.creatureId
        picked = play.selectedAttackers.find(minionId)
      if picked >= 0:
        play.audio.queueSound(CancelSound)
        play.selectedAttackers.delete(picked)
        play.statusMessage =
          if play.selectedAttackers.len == 0: "Attack canceled."
          else: AttackHint
      elif game.attackTargets(minionId).len > 0:
        play.audio.queueSound(SelectSound)
        play.selectedAttackers.add minionId
        play.statusMessage = AttackHint
      else:
        play.audio.queueSound(ErrorSound)
        play.statusMessage = "That minion can't attack this turn."
    elif play.selectedAttackers.len > 0 and emptyBoard:
      play.audio.queueSound(CancelSound)
      play.selectedAttackers.setLen(0)
      play.statusMessage = "Attack canceled."
  elif play.selectedAttackers.len > 0 and cancel:
    play.audio.queueSound(CancelSound)
    play.selectedAttackers.setLen(0)
    play.statusMessage = "Attack canceled."

proc updateAttack*(
    play: var TablePlay,
    game: GameState,
    layout: TableLayout,
    window: Window,
    viewProjection: Mat4,
    hoveredBoard: Choice,
    pick,
    cancel: bool
) =
  ## `attackInput` with what is under the mouse.
  let
    attackable = play.attackChoices(game)
    clicked =
      if pick: hoveredWorldTarget(window, viewProjection, game, play,
        layout, attackable)
      else: Canceled
  var emptyBoard = false
  if pick and clicked.isCanceled and hoveredBoard.isCanceled and
      mouseOverBoard(window, viewProjection, layout):
    var heroes: seq[Choice]
    for player in 0 ..< game.playerCount:
      heroes.add heroChoice(player)
    emptyBoard = hoveredHeroTarget(window, viewProjection, game, layout,
      heroes).isCanceled
  play.attackInput(game, layout, clicked, hoveredBoard, emptyBoard, pick,
    cancel)

proc presentedHand*(play: TablePlay, game: GameState, owner: int): seq[Card] =
  ## The hand as shown: discarded cards stay in their slots until their
  ## beat sends them to the pile. Putting them back newest first undoes
  ## the discards in reverse, so every card returns to its own slot.
  result = game.players[owner].hand
  for i in countdown(play.queuedEvents.high, 0):
    let event = play.queuedEvents[i]
    if event.kind == TossVfx and event.target.owner == owner:
      result.insert(event.card, clamp(event.handIndex, 0, result.len))

proc deathClock*(play: TablePlay, game: GameState, player: int,
    time: float32): float32 =
  ## How long a hero has been dying, for its death animation; -1 while it
  ## is shown alive. A death whose beat never played (a restored game)
  ## shows its end.
  if not game.dead(player):
    return -1
  if player < play.heroDeaths.len and play.heroDeaths[player] >= 0:
    return time - play.heroDeaths[player]
  result = -1
  if game.dead(player):
    for event in play.queuedEvents:
      if event.kind == HeroDeathVfx and event.target.owner == player:
        return
    result = high(float32)

proc presentVisualEvents*(
    play: var TablePlay,
    game: var GameState,
    layout: TableLayout,
    time: float32
) =
  ## Visual events play beat by beat. A beat waits until the previous
  ## beats' animations and effects finish; a draw right after a draw
  ## only waits 0.25 s, so draws overlap. Until its beat plays, a slain
  ## card holds its place and a summoned or drawn card stays hidden.
  if play.audio.silent:
    play.silenceAudioThrough(game)
  for event in game.takeVisualEvents():
    if event.kind == DeathVfx:
      var dying = DyingMinion(target: event.target, card: event.card,
        power: event.power,
        heroClass: game.players[event.target.owner].heroClass,
        boardIndex: event.boardIndex, held: true,
        home: event.home.get(event.target.owner))
      if play.chainLunge(event.target.creatureId).found:
        # A slain attacker follows its lunge, then stays where it landed.
        dying.atLunge = true
        dying.lungePoint = play.attackLungePoint(layout,
          play.liveBoardPose(layout, event.target.owner, event.boardIndex,
            event.boardCount))
      play.dyingMinions.add dying
    elif event.kind == BounceVfx:
      # Keep the card in its slot until its beat sends it home.
      play.dyingMinions.add DyingMinion(target: event.target, card: event.card,
        heroClass: game.players[event.target.owner].heroClass,
        boardIndex: event.boardIndex, held: true, bouncing: true)
    elif event.kind == GainControlVfx:
      # Keep the card in its old slot until its beat moves it across.
      let left = creatureChoice(event.fromPlayer, event.target.creatureId)
      play.dyingMinions.add DyingMinion(target: left, card: event.card,
        heroClass: game.players[event.fromPlayer].heroClass,
        boardIndex: event.boardIndex, held: true, bouncing: true)
    play.queuedEvents.add event
  # Before any beat plays: VFX positions are fixed when they start, so
  # the layout must already leave out summons that haven't appeared.
  play.countHiddenSummons(game.playerCount)
  while play.queuedEvents.len > 0 and
      play.beatReleased(play.queuedEvents[0].beat):
    let beat = play.queuedEvents[0].beat
    var
      count = 0
      drawOnly = true
      hitOnly = true
    while count < play.queuedEvents.len and
        play.queuedEvents[count].beat == beat:
      if play.queuedEvents[count].kind != DrawVfx:
        drawOnly = false
      if play.queuedEvents[count].kind notin {DamageFlashVfx, DeathVfx}:
        hitOnly = false
      inc count
    # A slain card whose death already played is part of that beat's
    # animation until it has left the board for its discard pile.
    var slainLeaving = play.discardFlights.len > 0
    for dying in play.dyingMinions:
      if not dying.held:
        slainLeaving = true
    var onlyFlashes = play.animations.len == 0
    for effect in play.activeVfx:
      if effect.kind != DamageFlashVfx:
        onlyFlashes = false
    let ready =
      if drawOnly and play.lastBeatWasDraw:
        time - play.lastDrawStart >= 0.25'f32
      elif hitOnly and play.attackActive and onlyFlashes:
        # A chain's hit flashes as its lunge lands, over the hits ahead.
        true
      else:
        play.animations.len == 0 and play.activeVfx.len == 0 and
          not slainLeaving
    if not ready:
      break
    var drawsThisBeat = 0
    for event in play.queuedEvents[0 ..< count]:
      if event.beat > play.silentThroughBeat:
        play.audio.queueVisualSound(event.kind)
      case event.kind
      of DrawVfx:
        let owner = event.target.owner
        play.addDrawAnimation(game, layout, owner,
          hidden = not layout.drawFaceUp(owner),
          handIndex = event.boardIndex,
          delay = DrawStagger * drawsThisBeat.float32)
        inc drawsThisBeat
      of DeathVfx:
        for dying in play.dyingMinions.mitems:
          if dying.held and dying.target == event.target:
            dying.held = false
            break
      of SummonVfx:
        discard  # Leaving the queue is what reveals the minion.
      of LevelUpVfx:
        let heroClass = event.card.levelUpClass()
        if heroClass.isSome:
          play.levelUps.add LevelUpBadge(player: event.target.owner,
            heroClass: heroClass.get, startedAt: time)
      of HeroDeathVfx:
        let owner = event.target.owner
        while play.heroDeaths.len <= owner:
          play.heroDeaths.add -1
        play.heroDeaths[owner] = time
        # The hand this death discards is queued behind it, a card per
        # beat: share the sweep's two seconds between them.
        var cards = 0
        for queued in play.queuedEvents:
          if queued.kind == TossVfx and queued.target.owner == owner:
            inc cards
        while play.deathDiscard.len <= owner:
          play.deathDiscard.add 0
        play.deathDiscard[owner] =
          if cards > 0: DeathDiscardSeconds / cards.float32 else: 0.0'f32
      of TossVfx:
        let
          owner = event.target.owner
          dying =
            owner < play.deathDiscard.len and play.deathDiscard[owner] > 0
        play.animations.add newCardAnimation(event.card,
          game.players[owner].heroClass,
          layout.handPoses(owner, max(1, event.boardCount))[
            clamp(event.handIndex, 0, max(0, event.boardCount - 1))],
          stackTopPose(layout.discardPose(owner),
            game.players[owner].discardPile.len),
          suppressDiscardOwner = owner,
          duration =
            if dying: play.deathDiscard[owner] else: CardMoveDuration)
      of GainControlVfx:
        let
          left = creatureChoice(event.fromPlayer, event.target.creatureId)
          controller = event.target.owner
          board = game.players[controller].board
        var source = CardPose()
        for i in 0 ..< play.dyingMinions.len:
          if play.dyingMinions[i].bouncing and
              play.dyingMinions[i].target == left:
            source = play.dyingPose(layout, i,
              game.players[event.fromPlayer].board.len)
            play.dyingMinions.delete(i)
            break
        var slot = board.high
        for i, minion in board:
          if minion.id == event.target.creatureId:
            slot = i
        play.animations.add newCardAnimation(event.card,
          game.players[controller].heroClass, source,
          play.liveBoardPose(layout, controller, slot, board.len),
          arcHeight = 1.0'f32, suppressBoardId = event.target.creatureId,
          duration = 0.7'f32, trackingTarget = event.target)
      of BounceVfx:
        let
          owner = event.home.get(event.target.owner)
          source = play.presentedCardPose(game, layout, event.target,
            event.boardIndex, event.boardCount)
        for i in 0 ..< play.dyingMinions.len:
          if play.dyingMinions[i].bouncing and
              play.dyingMinions[i].target == event.target:
            play.dyingMinions.delete(i)
            break
        var flight = newCardAnimation(event.card,
          game.players[owner].heroClass, source,
          layout.handPoses(owner, max(1, game.players[owner].hand.len))[
            clamp(event.handIndex, 0,
              max(0, game.players[owner].hand.len - 1))],
          arcHeight = 1.15'f32, suppressHandOwner = owner,
          suppressHandIndex = event.handIndex, duration = 0.82'f32,
          trackingTarget = event.target,
          hidden = not layout.handVisible(owner))
        # Its bubble (same beat) forms first, then rides along.
        flight.elapsed = -0.2'f32
        play.animations.add flight
      else:
        let position =
          if event.target.kind == HeroChoice:
            layout.heroPosition(event.target.owner) + vec3(0, 1.25, 0)
          else:
            play.presentedCardPose(game, layout, event.target,
              event.boardIndex, event.boardCount).position +
              vec3(0, CardHeight, 0)
        play.activeVfx.add newVfx(event.kind, event.target, position,
          play.visualRng.rand(0x7fff_ffff))
    play.queuedEvents = play.queuedEvents[count .. ^1]
    play.lastBeatWasDraw = drawOnly
    if drawOnly:
      play.lastDrawStart = time
    play.countHiddenSummons(game.playerCount)
  for effect in play.activeVfx.mitems:
    if effect.kind == BubbleVfx:
      for animation in play.animations:
        if animation.trackingTarget == effect.target:
          effect.position = animation.animationPose().position +
            vec3(0, CardHeight, 0)
  for i in countdown(play.dyingMinions.high, 0):
    let dying = play.dyingMinions[i]
    var effectsPending = false
    for effect in play.activeVfx:
      if effect.target == dying.target:
        effectsPending = true
    if not effectsPending and not dying.held:
      let owner = dying.home
      play.discardFlights.add newCardAnimation(dying.card, dying.heroClass,
        play.dyingPose(layout, i,
          game.players[dying.target.owner].board.len),
        stackTopPose(layout.discardPose(owner),
          game.players[owner].discardPile.len),
        suppressDiscardOwner = owner)
      play.dyingMinions.delete(i)
  if play.castSpell.isSome and play.spellSettled(game):
    let held = play.castSpell.get
    play.discardFlights.add newCardAnimation(held.card, held.heroClass,
      layout.spellPose(held.owner),
      stackTopPose(layout.discardPose(held.owner),
        game.players[held.owner].discardPile.len),
      suppressDiscardOwner = held.owner)
    play.castSpell = none(CastSpell)

proc addLevelUps(faces: var CardRenderer, vfx: var VfxRenderer, sk: Silky,
    play: TablePlay, layout: TableLayout, eye: Vec3, time: float32) =
  ## A class icon and an arrow rise beside each hero that just levelled up.
  for badge in play.levelUps:
    let age = time - badge.startedAt
    if age < 0 or age >= LevelUpSeconds:
      continue
    let
      step = age / LevelUpSeconds
      fade = clamp((1 - step) * 2.5'f32, 0.0'f32, 1.0'f32)
      ink = LevelUpInk[badge.heroClass]
      centre = layout.heroPosition(badge.player) +
        vec3(0, HeroHeight + 0.55'f32 + step * 0.8'f32, 0)
      forward = normalize(eye - centre)
      right = normalize(cross(vec3(0, 1, 0), forward)) * 0.5'f32
      up = normalize(cross(forward, right)) * 0.5'f32
      corners = [centre - right + up, centre - right - up,
        centre + right - up, centre + right + up]
    # The class icon in its own colour, with an arrow rising beside it.
    faces.addSurface(sk, corners, LevelUpIcon[badge.heroClass], fade,
      tint = vec3(ink.x, ink.y, ink.z))
    vfx.addLevelUpArrow(centre + right * 1.9'f32 - up * 0.5'f32, eye,
      0.45'f32, fade, ink)

proc handCardRaised(play: TablePlay, game: GameState, viewer, index,
    hoverIndex: int): tuple[hovered, picked: bool] =
  ## How a card in the viewer's hand is drawn raised: hovered, or the spell
  ## being aimed, and picked to discard.
  (index == hoverIndex or play.aimingFromHand(index),
    play.tossPicking and viewer == game.pendingToss.player and
      index in play.tossPicks)

proc handLifts*(play: TablePlay, game: GameState, viewer,
    hoverIndex: int): seq[float32] =
  ## How far addTableCards raises each card in the viewer's hand. The next
  ## frame's hit test takes the cards where they are drawn (handCardUnder).
  for index in 0 ..< play.presentedHand(game, viewer).len:
    let raised = play.handCardRaised(game, viewer, index, hoverIndex)
    result.add (if raised.hovered: HoverLift else: 0'f32) +
      (if raised.picked: TargetLift else: 0'f32)

proc addTableCards*(
    solid: var SolidRenderer,
    faces: var CardRenderer,
    vfx: var VfxRenderer,
    sk: Silky,
    play: TablePlay,
    game: GameState,
    layout: TableLayout,
    time: float32,
    viewer: int,
    hoverIndex: int,
    hoveredBoard: Choice,
    viewerActs: bool,
    attackChoices: openArray[Choice] = [],
    selectedAttackers: openArray[int] = [],
    lungingMinions: openArray[int] = [],
    eye = vec3(0, 6, 8)
) =
  ## Every player's deck, discard pile and board, then the viewer's hand
  ## and the others', the cards in flight and the slain ones still shown.
  ## `viewerActs` lights the viewer's playable cards; `lungingMinions` are
  ## drawn by their attack instead of on the board.
  for playerIndex in 0 ..< game.playerCount:
    let
      player = game.players[playerIndex]
      hiddenDiscardCards =
        play.queuedTosses(playerIndex) +
        play.animations.discardCardsSuppressed(playerIndex) +
        play.discardFlights.discardCardsSuppressed(playerIndex) +
        play.dyingDiscards(playerIndex) +
        play.spellDiscards(playerIndex)
    solid.addCardStack(
      faces, sk,
      layout.deckPose(playerIndex),
      player.deck.len,
      player.heroClass,
    )
    solid.addCardStack(
      faces, sk,
      layout.discardPose(playerIndex),
      max(0, player.discardPile.len - hiddenDiscardCards),
      player.heroClass,
      hidden = false,
      card =
        if player.discardPile.len > hiddenDiscardCards:
          player.discardPile[player.discardPile.high - hiddenDiscardCards]
        else:
          Card()
    )
    for minionIndex in 0 ..< player.board.len:
      let
        pose = play.liveBoardPose(layout, playerIndex, minionIndex,
          player.board.len)
        minion = player.board[minionIndex]
        minionChoice = creatureChoice(
          playerIndex,
          minion.id
        )
        targetable =
          (play.pendingTargeting and
            play.pendingChoices.choiceIsLegal(minionChoice)) or
          attackChoices.choiceIsLegal(minionChoice)
        attackerSelected =
          playerIndex == game.currentPlayer and
          minion.id in selectedAttackers
      if play.animations.boardCardSuppressed(minion.id) or
          play.queuedEvents.queuedSummon(minion.id):
        continue
      if minion.id in lungingMinions:
        continue
      let
        hovered = hoveredBoard == minionChoice or attackerSelected
        readyGlow = not attackerSelected and
          play.readyToAttack(game, viewer, minion, viewerActs)
      solid.addCard(
        faces, sk,
        pose,
        player.heroClass,
        false,
        true,
        hovered,
        targetable or attackerSelected,
        card = minion.card,
        currentPower = minion.power,
        currentToughness = minion.currentToughness,
        damageFlash = play.activeVfx.flashStrength(minionChoice),
        ruleLines = minion.ruleLines,
        # Hidden from everyone but its owner, who sees it as it is.
        veiled = minion.hiddenTurns != 0 and playerIndex != viewer,
        ready = readyGlow
      )
      # Hover and target glows take its place.
      if readyGlow and not hovered and not targetable:
        vfx.addReadyGlow(pose, time)
      vfx.addCardGlow(pose,
          hovered,
          targetable or attackerSelected,
          play.pendingTargeting or attackerSelected,
          time)

  addLevelUps(faces, vfx, sk, play, layout, eye, time)

  let viewerHand = play.presentedHand(game, viewer)
  for i, pose in layout.handPoses(viewer, viewerHand.len):
    if play.animations.handCardSuppressed(viewer, i) or
        play.queuedEvents.queuedDraw(viewer, i):
      continue
    let
      card = viewerHand[i]
      tossingHere = play.tossPicking and viewer == game.pendingToss.player
      raised = play.handCardRaised(game, viewer, i, hoverIndex)
    solid.addCard(
      faces, sk,
      pose,
      game.players[viewer].heroClass,
      not layout.handVisible(viewer),
      # Lit when a click plays it: not while a card in play or a trigger
      # waits for its target.
      (viewerActs and play.handOpen and
        game.playCost(viewer, card) <= game.players[viewer].energy) or
        tossingHere,
      raised.hovered,
      targetable = raised.picked,
      card = card,
      # What this hero pays on top for a card of another class.
      extraCost = game.extraCost(viewer, card)
    )
    vfx.addCardGlow(pose, raised.hovered,
        raised.picked, play.pendingTargeting or tossingHere, time)

  for offset in 1 ..< game.playerCount:
    let
      other = (viewer + offset) mod game.playerCount
      hand = play.presentedHand(game, other)
    for i, pose in layout.handPoses(other, hand.len):
      if play.animations.handCardSuppressed(other, i) or
          play.queuedEvents.queuedDraw(other, i):
        continue
      solid.addCard(
        faces, sk,
        pose,
        game.players[other].heroClass,
        not layout.handVisible(other),
        false,
        false,
        card = hand[i]
      )

  if play.castSpell.isSome and not play.animations.castSpellSuppressed():
    # A played spell floats above the board until its effects finish.
    let held = play.castSpell.get
    solid.addCard(
      faces, sk,
      layout.spellPose(held.owner),
      held.heroClass,
      false, true, false,
      card = held.card
    )

  solid.addFlyingCards(faces, sk, play.animations & play.discardFlights)

  for i, dying in play.dyingMinions:
    solid.addCard(
      faces, sk,
      play.dyingPose(layout, i,
        game.players[dying.target.owner].board.len),
      dying.heroClass,
      false, true, false,
      card = dying.card,
      currentPower = dying.power,
      currentToughness = 0,
      damageFlash = play.activeVfx.flashStrength(dying.target)
    )

proc heroLook*(
    play: TablePlay,
    game: GameState,
    player: int,
    hoveredTarget: Choice,
    attackChoices: openArray[Choice] = [],
    attackHoverTarget = Canceled
): tuple[targetable, hovered: bool, tint: Color, sizeFactor: float32] =
  ## How a hero is shown: lit as a target, red when the target is hovered,
  ## dimmed while another is being chosen, and larger on its own turn.
  let
    heroTarget = heroChoice(player)
    spellTargetable =
      play.pendingTargeting and
      play.pendingChoices.choiceIsLegal(heroTarget)
    attackTargetable =
      attackChoices.choiceIsLegal(heroTarget) and not play.pendingTargeting
    targetable = spellTargetable or attackTargetable
    spellTargetHovered = spellTargetable and hoveredTarget == heroTarget
    attackTargetHovered = attackTargetable and
      attackHoverTarget == heroTarget
    targetHovered = spellTargetHovered or attackTargetHovered
    damageFlash = play.activeVfx.flashStrength(heroTarget)
  result.targetable = targetable
  result.hovered = targetHovered
  result.tint =
    if damageFlash > 0:
      color(1.0, 1.0, 1.0, 1)
    elif targetHovered:
      color(1.5, 0.52, 0.52, 1)
    elif targetable:
      color(1.18, 0.85, 0.85, 1)
    elif play.pendingTargeting:
      color(0.52, 0.52, 0.58, 1)
    elif player == game.currentPlayer:
      color(1.08, 1.08, 1.08, 1)
    else:
      color(0.72, 0.72, 0.78, 1)
  result.sizeFactor =
    if targetHovered:
      1.08'f32
    elif targetable:
      1.02'f32
    elif player == game.currentPlayer:
      1.0'f32
    else:
      0.92'f32

proc startTossPicking*(play: var TablePlay, game: GameState) =
  ## A discard waits for the human: pick cards in hand.
  let pending = game.pendingToss
  play.tossPicking = true
  play.tossPicks.setLen(0)
  play.selectedAttackers.setLen(0)
  play.statusMessage = &"{pending.source}: choose cards to discard."

proc startTriggerTargeting*(play: var TablePlay, game: GameState) =
  ## A trigger of the human's waits for its targets.
  let waiting = game.waitingTriggerRules()
  play.pendingTargeting = true
  play.pendingTrigger = true
  play.pendingCard = waiting.card
  play.pendingCardIndex = -1
  play.pendingPreview = none(GameState)
  play.pendingSourceId = game.pendingTriggers[0].sourceId
  play.pendingPicks.setLen(0)
  play.pendingChoices = game.triggerChoices()
  play.selectedAttackers.setLen(0)
  play.statusMessage = &"{game.waitingTriggerName()} needs a target."

proc playHelp*(play: TablePlay, human: bool): string =
  ## The standing hint for what the mouse does now.
  if play.attackActive:
    "Minions are attacking..."
  elif play.selectedAttackers.len > 0:
    AttackHint
  elif play.tossPicking:
    "Click cards in your hand to discard them."
  elif play.pendingTargeting and play.pendingTrigger:
    "Choose a highlighted target, or the empty board for none."
  elif play.pendingTargeting and play.pendingCard.kind != Spell:
    "Choose a highlighted target. Right-click for no target."
  elif play.pendingTargeting:
    "Choose a highlighted target, or the empty board to cancel."
  elif human:
    "Hover to inspect a card. Select a card to play."
  else:
    "Hover to inspect a card."

proc addAttackCard*(
    solid: var SolidRenderer,
    faces: var CardRenderer,
    vfx: var VfxRenderer,
    sk: Silky,
    play: TablePlay,
    game: GameState,
    layout: TableLayout,
    time: float32
) =
  ## The lunging attackers, each out toward the target and back to its
  ## slot on its own clock.
  for lunge in play.attackChain:
    if not lunge.lunging:
      continue
    let location = game.minionLocation(lunge.minion)
    if not location.found:
      continue  # Slain: drawn with the dying cards.
    let
      minion = game.players[location.player].board[location.index]
      fromPose = play.liveBoardPose(layout, location.player,
        location.index, game.players[location.player].board.len)
      pose = play.attackCardPose(layout, fromPose, lunge)
    solid.addCard(
      faces, sk,
      pose,
      game.players[location.player].heroClass,
      false, true, false,
      card = minion.card,
      currentPower = minion.power,
      currentToughness = minion.currentToughness,
      damageFlash = play.activeVfx.flashStrength(
        creatureChoice(location.player, minion.id)),
      ruleLines = minion.ruleLines
    )
    vfx.addCardGlow(pose, true, true, true, time)

const ArrowFadeSeconds* = 1.4'f32
  ## How long a chosen target's arrow takes to fade.

proc boardSource(play: TablePlay, game: GameState, layout: TableLayout,
    minionId: int): ArrowSource =
  ## A card in play, as an arrow's start.
  let location = game.minionLocation(minionId)
  if location.found:
    result = (true, play.liveBoardPose(layout, location.player,
      location.index, game.players[location.player].board.len).position,
      false)

proc handSource(game: GameState, layout: TableLayout,
    player, handIndex: int): ArrowSource =
  ## A card in a hand, as an arrow's start.
  let hand = game.players[player].hand
  if handIndex in 0 ..< hand.len:
    result = (true, layout.handPoses(player, hand.len)[handIndex].position,
      true)

proc aimSource(play: TablePlay, game: GameState,
    layout: TableLayout): ArrowSource =
  ## The card whose rule the human is aiming: in play (a network permanent
  ## is, in the table's preview), or a spell still in hand.
  if play.pendingCardIndex >= 0 and play.pendingPreview.isNone:
    handSource(game, layout, game.actingPlayer(), play.pendingCardIndex)
  else:
    play.boardSource(play.targetingGame(game), layout, play.pendingSourceId)

proc arrowEnds(play: TablePlay, game: GameState, layout: TableLayout,
    source: ArrowSource, target: Choice,
    aimPoint = vec3(0)): tuple[ok: bool, start, finish: Vec3] =
  ## Where an arrow from `source` to `target` runs: its head lands on the
  ## table just short of the card or hero, where it reads clearly. A target
  ## that is neither aims at `aimPoint` on the table instead.
  if not source.found:
    return
  var
    start = source.point + vec3(0, 0.3, 0)
    finish: Vec3
    standoff = 0'f32
  case target.kind
  of HeroChoice, CreatureChoice:
    if target.kind == CreatureChoice and
        not game.minionLocation(target.creatureId).found:
      return
    finish = play.attackPointFor(game, layout, target) +
      (if target.kind == HeroChoice: vec3(0, 0.25, 0) else: vec3(0, 0.3, 0))
    standoff = if target.kind == HeroChoice: 0.8'f32 else: 0.6'f32
  else:
    finish = aimPoint + vec3(0, 0.3, 0)
  let flat = vec3(finish.x - start.x, 0, finish.z - start.z)
  if length(flat) > 0.001'f32:
    # Short hops keep most of their length.
    finish -= normalize(flat) * min(standoff, length(flat) * 0.35'f32)
    # A card in hand faces the camera: leave from its edge, not its art.
    if source.inHand:
      start += normalize(flat) * 0.6'f32
  (true, start, finish)

proc addChoiceArrows(play: var TablePlay, game: GameState,
    layout: TableLayout, source: ArrowSource, choices: openArray[Choice]) =
  ## Leaves a fading arrow for each target chosen; picks of a branch, and
  ## no target, leave none.
  for choice in choices:
    if choice.kind in {HeroChoice, CreatureChoice}:
      let ends = play.arrowEnds(game, layout, source, choice)
      if ends.ok:
        play.fadingArrows.add FadingArrow(start: ends.start,
          finish: ends.finish, bornAt: -1)

proc addActionArrows*(play: var TablePlay, layout: TableLayout,
    before, after: GameState, action: ReplayAction) =
  ## The arrows of an action a bot or a replay just took: from the card it
  ## played (still in hand, or where a minion landed) or the trigger's card,
  ## to each target as it stood when chosen.
  let choices = action.choices.toChoices
  case action.kind
  of ActionPlayCard:
    let
      player = action.playerId.int
      hand = before.players[player].hand
    if action.handIndex notin 0 ..< hand.len:
      return
    if hand[action.handIndex].kind == Spell:
      play.addChoiceArrows(before, layout,
        handSource(before, layout, player, action.handIndex.int), choices)
    else:
      # It played into play with the id the game had next; aim from where
      # it landed, at targets as they stood.
      let landed = play.boardSource(after, layout, before.nextMinionId)
      play.addChoiceArrows(before, layout, landed, choices)
  of ActionResolveTrigger:
    if before.pendingTriggers.len > 0:
      play.addChoiceArrows(before, layout,
        play.boardSource(before, layout, before.pendingTriggers[0].sourceId),
        choices)
  else:
    discard

proc arrowScale(eye, start, finish: Vec3): float32 =
  ## Bigger from a farther camera, so the arrow reads the same on the ring.
  max(1'f32, length(eye - (start + finish) * 0.5'f32) / 16'f32)

proc addTargetingArrow*(vfx: var VfxRenderer, play: var TablePlay,
    game: GameState, layout: TableLayout, window: Window,
    viewProjection: Mat4, hovered: Choice, eye: Vec3, time: float32) =
  ## The arrows of chosen targets, fading where they were aimed; and while a
  ## card is aimed, a live arrow from it to the target under the mouse, or
  ## to the mouse on the table when there is none.
  var kept: seq[FadingArrow]
  for arrow in play.fadingArrows.mitems:
    if arrow.bornAt < 0:
      arrow.bornAt = time
    let left = 1 - (time - arrow.bornAt) / ArrowFadeSeconds
    if left <= 0:
      continue
    vfx.addTargetingArrow(arrow.start, arrow.finish, eye, time,
      left * left, arrowScale(eye, arrow.start, arrow.finish))
    kept.add arrow
  play.fadingArrows = kept
  if not play.aiming:
    return
  let legal = not hovered.isCanceled and
    play.pendingChoices.choiceIsLegal(hovered) and
    hovered.kind in {HeroChoice, CreatureChoice}
  var aim = vec3(0)
  if not legal:
    let mouse = mousePlanePoint(window, viewProjection, CardPlaneY)
    if not mouse.hit:
      return
    aim = mouse.point
  let ends = play.arrowEnds(game, layout, play.aimSource(game, layout),
    if legal: hovered else: Canceled, aim)
  if ends.ok:
    vfx.addTargetingArrow(ends.start, ends.finish, eye, time,
      if legal: 1.0'f32 else: 0.55'f32,
      arrowScale(eye, ends.start, ends.finish))

proc addAttackRing*(vfx: var VfxRenderer, play: TablePlay, eye: Vec3) =
  ## The ring under what the attackers are lunging at.
  if play.attackActive and not play.attackTarget.isCanceled:
    vfx.addTargetRing(
      play.attackPoint + vec3(0, 0.04, 0),
      eye, 0.95, 0.8'f32)

type
  BotClock* = object
    ## Paces bot decisions so the table can follow them.
    wait*: float32  ## Time left before the next bot decision.
    scriptFailed*: bool  ## A script failed without changing the game.

const BotThinkSeconds* = 1.2'f32

proc initBotClock*(): BotClock =
  BotClock(wait: BotThinkSeconds)

proc botTurnStatus(bots: openArray[BotVm], player: int, name: string): string =
  if player < bots.len and bots[player] != nil: name & " is thinking..."
  else: "Your turn. Select a card to play."

proc updateBots*(
    play: var TablePlay,
    game: var GameState,
    layout: TableLayout,
    bots: openArray[BotVm],
    clock: var BotClock,
    humanActs: proc(): bool,
    dt: float32,
    botName: proc(player: int): string = nil
): bool =
  ## Animates exactly the acting script's action, using human action rules.
  ## Humans choose their own discards and trigger targets. Attacks never
  ## end a turn. A failed script stops acting without selecting a fallback.
  ## True when a bot's action passed the turn: its End Turn, or the last
  ## choice its turn's end waited on.
  if game.gameOver:
    # The attack that ended the match still finishes its lunge, so the
    # result can show once the table settles.
    discard play.advanceAttack(game, dt)
    return false
  if play.presentationIdle(game) and not play.attackActive:
    if humanActs():
      if game.waitingToss:
        # The discard comes first. Triggers queued behind it wait, and most
        # resolve on their own once it's done: none of them asks yet.
        if not play.tossPicking:
          play.startTossPicking(game)
      elif game.waitingTrigger and not play.pendingTargeting:
        play.startTriggerTargeting(game)
    else:
      let player = game.actingPlayer()
      let vm = if player < bots.len: bots[player] else: nil
      if vm != nil and not vm.failed:
        clock.wait -= dt
        if clock.wait <= 0:
          let name = if botName.isNil: "Bot" else: botName(player)
          let before = game.copyGameState()
          clock.scriptFailed = false
          let
            previousChat = vm.onSendChat
            recorder = play.recorder
          if recorder != nil:
            vm.onSendChat = proc(sender, target: int,
                text: openArray[char]): int32 =
              ## Records local mailbox admission before the selected action.
              result = sendChat(sender, target, text)
              if result > 0:
                recorder.recordMailbox(recorder.data.hashes.len.uint32,
                  sender, target, text)
          var decision: BotDecision
          try:
            decision = vm.runDecision(game, apply = false)
          finally:
            vm.onSendChat = previousChat
          case decision
          of BotAttacked:
            play.startAttack(game, layout, vm.action.attackers,
              vm.action.choices[0].toChoice)
            play.statusMessage = name & " is attacking..."
          of BotPlayedCard, BotResolvedTrigger, BotTossed, BotEndedTurn:
            if game.applyAction(vm.action):
              play.recordAccepted(game, vm.action)
              play.addActionArrows(layout, before, game, vm.action)
              play.animateTransition(layout, before, game,
                vm.action.choices.toChoices)
              play.statusMessage = name & " is playing..."
              if game.turnNumber != before.turnNumber:
                play.statusMessage = bots.botTurnStatus(game.currentPlayer,
                  if botName.isNil: "Bot" else: botName(game.currentPlayer))
                result = true
          of BotFailed:
            stderr.writeLine name & " script error: " & vm.lastError
            vm.failed = true
            clock.scriptFailed = true
            play.statusMessage = name & " script error: " & vm.lastError
          clock.wait = BotThinkSeconds
  discard play.advanceAttack(game, dt)

proc rayCardDistance(ray: tuple[origin, direction: Vec3], pose: CardPose,
    hovered = false, targetable = false): float32 =
  ## Measures depth at the drawn card surface, or -1 outside its footprint.
  result = -1
  let
    normal = pose.cardNormal()
    denominator = dot(ray.direction, normal)
  if abs(denominator) < 1e-5'f:
    return
  var surface = pose.position + normal * (CardHeight * 0.5'f + 0.004'f)
  if hovered:
    surface.y += 0.16'f
  if targetable:
    surface.y += 0.08'f
  let
    distance = dot(surface - ray.origin, normal) / denominator
    local = pose.inverseCardVector(
      ray.origin + ray.direction * distance - surface
    )
  if distance > 0 and abs(local.x) <= CardWidth * 0.5'f and
      abs(local.z) <= CardDepth * 0.5'f:
    result = distance

proc hoveredPile*(
    ray: tuple[origin, direction: Vec3],
    game: GameState,
    play: TablePlay,
    layout: TableLayout,
    viewer = -1,
    hoverIndex = -1,
    hoveredBoard = Canceled,
    attackChoices: openArray[Choice] = []
): tuple[found: bool, player: int, discarded: bool, count: int, anchor: Vec3] =
  ## Picks the nearest pile only when no drawn card covers it along the ray.
  var nearest = high(float32)
  for player in 0 ..< game.playerCount:
    for discarded in [false, true]:
      let
        base =
          if discarded: layout.discardPose(player) else: layout.deckPose(player)
        count =
          if discarded:
            max(0, game.players[player].discardPile.len -
              play.queuedTosses(player) -
              play.animations.discardCardsSuppressed(player) -
              play.discardFlights.discardCardsSuppressed(player) -
              play.dyingDiscards(player) - play.spellDiscards(player))
          else: game.players[player].deck.len
      # An empty pile is still its pad: hover where the first card would be.
      let distance = rayCardDistance(ray, stackTopPose(base, max(1, count)))
      if distance > 0 and distance < nearest:
        nearest = distance
        result = (true, player, discarded, count,
          base.position + vec3(0, 0.28'f, 0))
  if not result.found:
    return

  template covered(pose: CardPose, hovered = false, targetable = false) =
    ## Suppresses only a pile behind the visible card, not one in front.
    let distance = rayCardDistance(ray, pose, hovered, targetable)
    if distance > 0 and distance < nearest - 0.0001'f:
      result.found = false
      return

  let
    viewed = if viewer < 0: game.currentPlayer else: viewer
  for owner in 0 ..< game.playerCount:
    let player = game.players[owner]
    for index, minion in player.board:
      let
        pose = play.liveBoardPose(layout, owner, index, player.board.len)
        choice = creatureChoice(owner, minion.id)
        selected = owner == game.currentPlayer and
          minion.id in play.selectedAttackers
        chained = play.chainLunge(minion.id)
      if chained.found and chained.lunge.lunging:
        covered(play.attackCardPose(layout, pose, chained.lunge))
      elif not play.animations.boardCardSuppressed(minion.id) and
          not play.queuedEvents.queuedSummon(minion.id):
        covered(
          pose,
          hoveredBoard == choice or selected,
          (play.pendingTargeting and play.pendingChoices.choiceIsLegal(choice)) or
            attackChoices.choiceIsLegal(choice) or selected
        )
    let hand = play.presentedHand(game, owner)
    for index, pose in layout.handPoses(owner, hand.len):
      if play.animations.handCardSuppressed(owner, index) or
          play.queuedEvents.queuedDraw(owner, index):
        continue
      let
        hovering = owner == viewed and (index == hoverIndex or
          play.aimingFromHand(index))
        targetable = owner == viewed and play.tossPicking and
          owner == game.pendingToss.player and index in play.tossPicks
      covered(pose, hovering, targetable)
  if play.castSpell.isSome and not play.animations.castSpellSuppressed():
    covered(layout.spellPose(play.castSpell.get.owner))
  for animations in [play.animations, play.discardFlights]:
    for animation in animations:
      var pose = animation.animationPose()
      if not animation.fromDeck and animation.elapsed < 0:
        pose.position.y -= 0.006'f
      covered(pose)
  for index, dying in play.dyingMinions:
    covered(play.dyingPose(layout, index,
      game.players[dying.target.owner].board.len))

proc hoveredPile*(
    window: Window,
    viewProjection: Mat4,
    game: GameState,
    play: TablePlay,
    layout: TableLayout,
    viewer = -1,
    hoverIndex = -1,
    hoveredBoard = Canceled,
    attackChoices: openArray[Choice] = []
): tuple[found: bool, player: int, discarded: bool, count: int, anchor: Vec3] =
  ## Finds an exposed pile under the pointer for its count tooltip.
  hoveredPile(window.mouseRay(viewProjection), game, play, layout,
    viewer, hoverIndex, hoveredBoard, attackChoices)
