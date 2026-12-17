import
  polyworld/rooms,
  content, maps

type
  RelationState* = enum
    Neutral, WarPending, AtWar, Allied, AllianceEnding
  OfferKind* = enum
    NoOffer, PeaceOffer, AllianceOffer
  DiplomacyCommand* = enum
    DeclareWar, WithdrawWar, OfferPeace, OfferAlliance,
    AcceptOffer, DeclineOffer, WithdrawOffer, EndAlliance
  DiplomacySettings* = object
    enabled*: bool = false
      ## Fixed teams are the default; negotiation must be explicitly enabled.
    teams*: seq[int32]
      ## Empty assignments give each player their own zero-based team.
    neutralStart*: bool = false
      ## Starts negotiated matches at peace instead of immediate war.
    warGraceSeconds*: int32 = 10
    offerSeconds*: int32 = 60
  Relation* = object
    state*: RelationState
    initiator*, deadline*: int32
    offer*: OfferKind
    sender*, offerId*, offerDeadline*: int32
    offerAfter*, warAfter*: array[2, int32]
  Diplomacy* = object
    settings*: DiplomacySettings
    players*, nextOfferId*: int32
    pairs*: seq[Relation]
    hostileTeamMask: uint64 # Uncontrolled seats, separate from the original scoring teams.

proc validate*(settings: DiplomacySettings) =
  ## Rejects invalid timings and team identifiers before match creation.
  if settings.warGraceSeconds notin 1'i32 .. 3600'i32 or
    settings.offerSeconds notin 1'i32 .. 3600'i32:
      raise newException(LvdError, "Diplomacy delays must be 1 .. 3600 seconds.")
  if settings.teams.len > MaxSeats:
    raise newException(LvdError, "Team assignments exceed roster capacity.")
  for team in settings.teams:
    if team < 0 or team >= MaxSeats:
      raise newException(LvdError, "Team numbers exceed roster capacity.")

proc validate*(settings: DiplomacySettings, players: int) =
  ## Requires explicit team assignments to cover the complete match roster.
  settings.validate()
  if settings.teams.len notin [0, players]:
    raise newException(LvdError, "Team assignments must match the player roster.")

proc teamFor*(settings: DiplomacySettings, player: int32): int32 =
  ## Resolves fixed team identity, with independent players as the default.
  if player >= 0 and player < settings.teams.len:
    settings.teams[player]
  else:
    player

proc teamFor*(diplomacy: Diplomacy, player: int32): int32 =
  ## Returns the configured team independently of temporary relationships.
  diplomacy.settings.teamFor(player)

proc initDiplomacy*(players: int, settings = DiplomacySettings()): Diplomacy =
  ## Initializes immutable teams or negotiated bilateral relationships.
  settings.validate(players)
  let count = int64(players) * int64(players - 1) div 2
  if players notin 1 .. MaxSeats or count > int64(high(int)):
    raise newException(LvdError, "Invalid diplomacy roster size.")
  result = Diplomacy(
    settings: settings,
    players: int32(players),
    nextOfferId: 1,
    pairs: newSeq[Relation](int(count))
  )
  if result.settings.teams.len == 0:
    result.settings.teams = newSeq[int32](players)
    for player in 0 ..< players:
      result.settings.teams[player] = player.int32
  var index = 0
  for first in 0'i32 ..< players.int32:
    for second in first + 1 ..< players.int32:
      if not settings.enabled:
        result.pairs[index].state =
          if settings.teamFor(first) == settings.teamFor(second): Allied
          else: AtWar
      elif not settings.neutralStart:
        result.pairs[index].state = AtWar
      inc index

proc pairIndex*(diplomacy: Diplomacy, first, second: int32): int =
  ## Finds the unique pair record, or -1 for self and invalid players.
  if first < 0 or second < 0 or first == second or
    first >= diplomacy.players or second >= diplomacy.players:
      return -1
  let
    low = min(first, second)
    high = max(first, second)
  int(int64(low) * (int64(diplomacy.players) * 2 - low - 1) div 2 +
    high - low - 1)

proc relation*(diplomacy: Diplomacy, first, second: int32): Relation =
  ## Returns pair state, with neutral fallthrough for invalid pairs.
  let index = diplomacy.pairIndex(first, second)
  if index >= 0:
    diplomacy.pairs[index]
  else:
    Relation()

proc atWar*(diplomacy: Diplomacy, first, second: int32): bool =
  ## Only completed war declarations permit combat.
  diplomacy.relation(first, second).state == AtWar

proc sharesVision*(diplomacy: Diplomacy, first, second: int32): bool =
  ## Alliance withdrawal keeps vision until its deadline.
  diplomacy.relation(first, second).state in {Allied, AllianceEnding}

proc clearOffer(pair: var Relation) =
  ## Removes an offer without changing its resend cooldowns.
  pair.offer = NoOffer
  pair.sender = 0
  pair.offerId = 0
  pair.offerDeadline = 0

proc setState(pair: var Relation, state: RelationState) =
  ## Completes a transition and discards obsolete deadlines and offers.
  pair.state = state
  pair.initiator = 0
  pair.deadline = 0
  pair.clearOffer()

proc advance*(diplomacy: var Diplomacy, tick: int32) =
  ## Resolves deadlines before decisions and combat at this tick.
  for pair in diplomacy.pairs.mitems:
    if pair.offer != NoOffer and tick >= pair.offerDeadline:
      pair.clearOffer()
    if pair.deadline > 0 and tick >= pair.deadline:
      case pair.state
      of WarPending:
        # A peace offer remains valid when the war warning finishes.
        pair.state = AtWar
        pair.deadline = 0
        pair.initiator = 0
      of AllianceEnding:
        pair.setState(Neutral)
      else:
        discard

proc onHostileTeam*(diplomacy: Diplomacy, player: int32): bool {.inline.} =
  ## Only surrender without a living ally leaves forces on the hostile team.
  player >= 0 and player < diplomacy.players and
    (diplomacy.hostileTeamMask and (1'u64 shl player)) != 0

proc eliminate*(diplomacy: var Diplomacy, player: int32, abandoned = false) =
  ## Abandoned forces share sight and defend one another against all players.
  if player < 0 or player >= diplomacy.players or diplomacy.onHostileTeam(player): return
  if abandoned:
    diplomacy.hostileTeamMask = diplomacy.hostileTeamMask or (1'u64 shl player)
  for other in 0'i32 ..< diplomacy.players:
    let index = diplomacy.pairIndex(player, other)
    if index >= 0:
      let state =
        if abandoned and diplomacy.onHostileTeam(other): Allied
        elif abandoned or diplomacy.pairs[index].state == AtWar: AtWar
        else: Neutral
      diplomacy.pairs[index] = Relation(state: state)

proc apply*(
  diplomacy: var Diplomacy,
  player, other, tick: int32,
  command: DiplomacyCommand,
  offerId = 0'i32
): bool =
  ## Validates one explicit command without changing rejected state.
  if not diplomacy.settings.enabled or diplomacy.onHostileTeam(player) or
      diplomacy.onHostileTeam(other):
    return false
  let index = diplomacy.pairIndex(player, other)
  if index < 0:
    return false
  let
    side = int(player > other)
    grace = diplomacy.settings.warGraceSeconds * TickRate
    duration = diplomacy.settings.offerSeconds * TickRate
  var pair = diplomacy.pairs[index]
  case command
  of DeclareWar:
    if pair.state != Neutral or tick < pair.warAfter[side]:
      return false
    pair.setState(WarPending)
    pair.initiator = player
    pair.deadline = tick + grace
  of WithdrawWar:
    if pair.state != WarPending or pair.initiator != player:
      return false
    pair.setState(Neutral)
    pair.warAfter[side] = tick + grace
  of EndAlliance:
    if pair.state != Allied:
      return false
    pair.setState(AllianceEnding)
    pair.initiator = player
    pair.deadline = tick + grace * 2
  of OfferPeace, OfferAlliance:
    let kind = if command == OfferPeace: PeaceOffer else: AllianceOffer
    if (kind == PeaceOffer and pair.state notin {AtWar, WarPending}) or
      (kind == AllianceOffer and pair.state != Neutral):
        return false
    if pair.offer == kind and pair.sender == other:
      pair.setState(if kind == PeaceOffer: Neutral else: Allied)
    else:
      if pair.offer != NoOffer or tick < pair.offerAfter[side] or
        diplomacy.nextOfferId == high(int32):
          return false
      pair.offer = kind
      pair.sender = player
      pair.offerId = diplomacy.nextOfferId
      pair.offerDeadline = tick + duration
      pair.offerAfter[side] = pair.offerDeadline + grace
      inc diplomacy.nextOfferId
  of AcceptOffer, DeclineOffer, WithdrawOffer:
    if pair.offer == NoOffer or pair.offerId != offerId or
      tick >= pair.offerDeadline:
        return false
    if command == WithdrawOffer:
      if pair.sender != player:
        return false
    elif pair.sender == player:
      return false
    let senderSide = int(pair.sender == max(player, other))
    pair.offerAfter[senderSide] = tick + grace
    if command == AcceptOffer:
      pair.setState(if pair.offer == PeaceOffer: Neutral else: Allied)
    else:
      pair.clearOffer()
  diplomacy.pairs[index] = pair
  true
