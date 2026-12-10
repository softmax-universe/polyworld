## Allied map pings travel through the ordered replay tape, outside the world.
import content, maps, replays, sim
export MapPingKind

const MapPingTicks* = TickRate * 4

type MapPing* = object
  player*, x*, y*, tick*: int32
  kind*: MapPingKind

proc canPing(game: Game, player, x, y, tick: int32): bool =
  ## Rejects spectators, finished games, invalid points, and excess pings.
  if game == nil or game.world == nil or game.replayMode or
    game.historyPlayback or game.world.over or tick < 0 or
    (game.maximumTicks > 0 and tick > game.maximumTicks) or
    player < 0 or player >= 64 or
    player >= game.world.players.len or game.world.players[player].defeated or
    not game.world.map.inGrid(x, y):
      return false
  if game.recorder != nil:
    game.recorder.pingCount < MaxReplayPings and
      game.recorder.data.actions.len < MaxReplayActions
  else:
    game.mapPingActions.len < MaxReplayPings

proc deliverMapPing*(game: Game, player, x, y: int32, tick = -1'i32,
    kind = NeutralPing): bool =
  ## Records a ping with the allies present when its ordered command applies.
  if game == nil or game.world == nil:
    return false
  let acceptedTick = if tick < 0: game.world.tick else: tick
  if not game.canPing(player, x, y, acceptedTick):
    return false
  var audience = 1'u64 shl player
  for recipient in 0 ..< game.world.players.len:
    if recipient != int(player) and
      game.world.diplomacy.sharesVision(player, int32(recipient)):
        audience = audience or (1'u64 shl recipient)
  let action = ReplayAction(
    kind: ActionPing,
    tick: uint32(acceptedTick),
    playerId: player,
    entityId: int32(kind),
    first: x,
    second: y,
    third: cast[int32](uint32(audience and 0xffffffff'u64)),
    target: cast[int32](uint32(audience shr 32))
  )
  if game.recorder != nil:
    game.recorder.record(action)
  else:
    game.mapPingActions.add action
  true

proc sendMapPing*(game: Game, player, x, y: int32, kind = NeutralPing): bool =
  ## Sends an allied ping without selecting units or changing their orders.
  if game == nil or game.world == nil or
    not game.canPing(player, x, y, game.world.tick):
      return false
  if not game.networked:
    return game.deliverMapPing(player, x, y, kind = kind)
  if game.recorder == nil or game.submissions.len >= 4096:
    return false
  game.submissions.add ReplayAction(
    kind: ActionPing,
    playerId: player,
    entityId: int32(kind),
    first: x,
    second: y
  )
  true

proc visiblePings(actions: openArray[ReplayAction], viewer,
    tick: int32): seq[MapPing] =
  ## Reads a short time window, restoring the same pings after replay seeks.
  var
    first = 0
    last = actions.len
  while first < last:
    let middle = first + (last - first) div 2
    if int64(actions[middle].tick) <= int64(tick):
      first = middle + 1
    else:
      last = middle
  let after = first
  while first > 0 and
    int64(actions[first - 1].tick) > int64(tick) - MapPingTicks:
      dec first
  for index in first ..< after:
    let action = actions[index]
    if action.kind == ActionPing and
      (viewer == -1 or
        (action.pingAudience() and (1'u64 shl viewer)) != 0):
          result.add MapPing(player: action.playerId, x: action.first,
            y: action.second, tick: int32(action.tick), kind: action.pingKind())

proc activeMapPings*(game: Game, viewer: int32): seq[MapPing] =
  ## Returns only pings addressed to this viewer; spectators see every ping.
  if game == nil or game.world == nil or viewer < -1 or viewer >= 64 or
    viewer >= game.world.players.len:
      return
  if game.recorder != nil:
    result = visiblePings(game.recorder.data.actions, viewer, game.world.tick)
  elif game.replayMode or game.historyPlayback:
    result = visiblePings(game.replayData.actions, viewer, game.world.tick)
  else:
    result = visiblePings(game.mapPingActions, viewer, game.world.tick)

proc announcePolicy*(game: Game, player: int32, steering: bool): bool =
  ## Tells every player that a cogent policy started or stopped steering
  ## `player`'s seat. Like a ping it is on the tape and outside the world.
  ## Returns false when it could not be sent, to try again.
  if game == nil or game.world == nil or game.recorder == nil or
    game.replayMode or game.historyPlayback or
    player < 0 or player >= game.world.players.len or
    game.recorder.data.actions.len >= MaxReplayActions:
      return false
  var action = ReplayAction(kind: ActionPolicy, playerId: player,
    entityId: NoEntity, first: int32(steering),
    tick: uint32(max(0'i32, game.world.tick)))
  if game.networked:
    if game.submissions.len >= 4096:
      return false
    game.submissions.add action
  else:
    game.recorder.record(action)
  true

proc policySteers*(game: Game, player: int32): bool =
  ## True when `player` has said a cogent policy steers the seat, as of the
  ## displayed tick: live, in history and in a replay alike.
  if game == nil or game.world == nil or player < 0:
    return false
  let tick = uint32(max(0'i32, game.world.tick))
  if game.recorder != nil:
    game.recorder.data.actions.policySteers(player, tick)
  elif game.replayMode or game.historyPlayback:
    game.replayData.actions.policySteers(player, tick)
  else:
    false
