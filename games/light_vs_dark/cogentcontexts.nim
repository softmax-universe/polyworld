## What the Light vs Dark client tells the cogent with each message: where
## the player is and, in a match or a replay, what is on screen.

import
  std/[json, os],
  polyworld/configs,
  content, game, sim, cogentchat, cogentreplays

proc lvdCogentContext*(): JsonNode =
  ## Describes the screen, the live match or the replay being watched, and
  ## the bot seats this client runs in a match. It names no policy source
  ## and no credential.
  let
    inMatch = run != nil and run.world != nil
    match = %*{"in_match": inMatch}
  result = %*{
    "screen": (if not inMatch: "menu" elif run.replayMode: "replay"
      else: "match"),
    "light_vs_dark": match
  }
  if not inMatch:
    return
  let seat = int(options.playerSlot) - 1
  var players = newJArray()
  for index, player in run.config.players:
    players.add %player.displayName(index)
  match["tick"] = %run.world.tick
  match["tick_rate"] = %TickRate
  match["maximum_ticks"] = %run.maximumTicks
  match["over"] = %run.world.over
  match["map_seed"] = %run.mapSeed
  match["seat"] = %seat
  if seat in 0 ..< run.config.players.len:
    match["player"] = players[seat]
  match["players"] = players
  match["networked"] = %run.networked
  if run.replayMode:
    match["replay"] = currentPlayback()
    if options.replayPath.len > 0:
      match["replay"]["file"] = %options.replayPath.extractFilename()
  else:
    match["bot_seats"] = cogentBotSeats()
