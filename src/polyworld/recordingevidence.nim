## Game evidence never includes private controller views, player names or chat text.
import std/[json, strutils, sysrand]
import crunchy/common
import tapes
when defined(emscripten):
  import std/monotimes

const
  Platform =
    when defined(emscripten): "browser"
    elif defined(windows): "windows"
    elif defined(macosx): "macos"
    elif defined(linux): "linux"
    else: "other"
  DefaultRuntime* =
    when defined(emscripten): "browser"
    elif defined(headless): "headless"
    else: "desktop"

type
  DirectActivity* = ref object
    observations*, orders*, retries*, queued*: int
  Recording* = object
    started*: int64
    generation*: int
    mode*, runtime*, nonce*: string
    when defined(emscripten):
      checkpointAt*: MonoTime
      checkpointTicks*: int
    else:
      permissionRevision*: string
    controllers*: seq[string]
    human*: int
    direct*: seq[tuple[seat: int, activity: DirectActivity]]

proc recordingNonce*(): string =
  var bytes: array[16, byte]
  if urandom(bytes): result = bytes.toHex

proc localRoster*(count, human: int): seq[string] =
  for i in 0..<count:
    result.add(if i == human: "human" else: "basic")

proc actionSeat[T, A](data: T, action: A): int =
  when compiles(action.playerId):
    return action.playerId.int
  else:
    for i, hero in data.header.setup.heroes:
      if hero.id == action.heroId: return i
    return -1

proc encodeEvidence*[T](session: Recording, source: sink T, ended: int64, completed: bool,
    encode: proc(data: T): string {.nimcall, gcsafe.}): string =
  var
    data = move source
    seats = session.controllers
  let players =
    when compiles(data.header.setup.heroes): data.header.setup.heroes.len
    else: data.config.players.len
  if seats.len == 0: seats = localRoster(players, session.human)
  if seats.len != players: raise newException(ValueError, "Mismatched recording roster")
  var activity = newJArray()
  for (index, stats) in session.direct:
    activity.add %*[index, stats.observations, stats.orders, stats.retries, stats.queued]
  data.config.players = unnamedPlayers(data.config.players.len)
  let
    count = data.actions.len
    stride = max(1, (count + 127) div 128)
  var
    counts = newSeq[int](seats.len)
    samples = newJArray()
  for i, action in data.actions.mpairs:
    if action.text.len > 0: action.text = "[redacted]"
    let seat = data.actionSeat(action)
    if seat in 0..<seats.len:
      inc counts[seat]
      if i mod stride == 0 or i == count - 1:
        samples.add %*[i, action.tick, seat, action.kind]
  let
    bytes = encode(data)
    header = replayFileHeader(bytes)
    meta = %*{
      "v": 1, "nonce": session.nonce, "game": header.game,
      "runtime": session.runtime, "platform": Platform,
      "version": header.gameVersion, "format": data.header.formatVersion,
      "started": session.started, "ended": ended, "completed": completed,
      "mode": session.mode, "activity": activity, "seats": seats, "counts": counts,
      "seed": data.config.seed, "ticks": data.hashes.len,
      "finalHash": data.hashes[^1].toHex, "actions": count, "samples": samples}
  $meta & "\n" & bytes
