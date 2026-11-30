## Allied map pings travel through the ordered replay tape, outside the world.
import content, replays, sim

const
  MapPingTicks* = TickRate * 4
  MapPingCooldownTicks = TickRate

type MapPing* = object
  player*, x*, y*, tick*: int32

proc recentPing(actions: openArray[ReplayAction], player, tick: int32): bool =
  ## Limits one sender using accepted records, identically on every client.
  var index = actions.len
  while index > 0:
    dec index
    let action = actions[index]
    if int64(action.tick) <= int64(tick) - MapPingCooldownTicks:
      break
    if action.kind == ActionPing and action.playerId == player:
      return true

proc canPing(game: Game, player, x, y, tick: int32): bool =
  ## Rejects spectators, finished games, invalid points, and excess pings.
  if game == nil or game.world == nil or game.replayMode or
    game.historyPlayback or game.world.over or tick < 0 or
    tick > game.maximumTicks or player < 0 or player >= 64 or
    player >= game.world.players.len or game.world.players[player].defeated or
    x < 0 or y < 0 or x >= game.world.map.side or y >= game.world.map.side:
      return false
  if game.recorder != nil:
    if game.recorder.pingCount >= MaxReplayPings or
      game.recorder.data.actions.len >= MaxReplayActions or
      game.recorder.data.actions.recentPing(player, tick):
        return false
  elif game.mapPingActions.len >= MaxReplayPings or
    game.mapPingActions.recentPing(player, tick):
      return false
  true

proc deliverMapPing*(game: Game, player, x, y: int32, tick = -1'i32): bool =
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

proc sendMapPing*(game: Game, player, x, y: int32): bool =
  ## Sends an allied ping without selecting units or changing their orders.
  if game == nil or game.world == nil or
    not game.canPing(player, x, y, game.world.tick):
      return false
  if not game.networked:
    return game.deliverMapPing(player, x, y)
  if game.recorder == nil or game.submissions.len >= 4096:
    return false
  for action in game.submissions:
    if action.kind == ActionPing and action.playerId == player:
      return false
  game.submissions.add ReplayAction(
    kind: ActionPing,
    playerId: player,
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
            y: action.second, tick: int32(action.tick))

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
