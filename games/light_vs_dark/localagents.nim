## Local agents send from outside the tick loop. Apply only on a live decision.
import polyworld/[agentseats, recordingsessions]
import agentplay, controls, sim
when defined(agentServer):
  import std/[os, strutils]
  import polyworld/agentserver
  var server: PlayerServer

var
  activeGame: Game
  localAide, localExternal: AgentSeat
  aidePlayer, externalPlayer: int
  pending: seq[PlayerCommand]
  playing: bool

proc localPlayer*(game: Game, player: int, external: bool): AgentSeat =
  if activeGame != nil and activeGame != game:
    raise newException(ValueError, "Another game is active")
  if player notin 0..<game.brains.len or game.brains[player] != nil or game.networked:
    raise newException(ValueError, "Direct control requires a dedicated local player")
  if (if external: localExternal else: localAide) != nil:
    raise newException(ValueError, "This controller already has a player")
  if external:
    when defined(agentServer):
      server = openPlayerServer(parseInt(getEnv("POLYWORLD_AGENT_PORT", "9811")))
    else:
      raise newException(ValueError, "Build with -d:agentServer to use external players")
  activeGame = game
  proc queue(command: PlayerCommand): bool =
    if pending.len >= 64: return false
    pending.add command
    true
  let
    seat = directPlayer(game, player, queue)
    canAct = seat.available
  seat.available = proc(): bool = playing and game == activeGame and canAct()
  if external:
    localExternal = seat
    externalPlayer = player
  else:
    localAide = seat
    aidePlayer = player
  seat

proc markLocalAgents*(session: var Recording, game: Game) =
  if activeGame != game: return
  if localExternal != nil:
    session.markDirect(externalPlayer, false, localExternal.activity, game.brains.len)
  if localAide != nil:
    session.markDirect(aidePlayer, true, localAide.activity, game.brains.len)

proc pumpLocalPlayers*(game: Game, live: bool) =
  if activeGame == nil: return
  playing = live and activeGame == game and not game.historyPlayback and not game.replayMode
  if not playing:
    pending.setLen(0)
    localAide.revoke()
    localExternal.revoke()
  when defined(agentServer):
    server.pump(localExternal)

proc applyLocalOrders*(game: Game) =
  if game != activeGame: return
  for command in pending:
    discard game.applyCommand(command)
  pending.setLen(0)

proc closePlayers*() =
  playing = false
  activeGame = nil
  pending.setLen(0)
  localAide.revoke()
  localExternal.revoke()
  localAide = nil
  localExternal = nil
  when defined(agentServer):
    server.close()
    server = nil
