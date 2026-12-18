## A recording owns no game state. The game hands off one detached snapshot
## of the same accepted commands it would use for local replay.
import std/times
import recordingevidence, recordinguploads, roomclients, rooms

export recordingevidence, startRecordings, finishRecordings

proc nowMs(): int64 = (epochTime() * 1000).int64

proc beginRecording*(human = -1, client: RoomClient = nil,
    local = false): Recording =
  if not recordingUploadsEnabled(): return
  if client != nil:
    # The initial owner is immutable through reassignment and reconnect.
    let setup = client.initialSnapshot
    if not client.began or client.participant == 0 or client.participant != setup.participant:
      return
    for seat in setup.seats:
      if seat.owner == 0: continue
      result.controllers.add(
        if seat.kind == HumanSeat: "human"
        elif seat.owner == client.participant: "basic"
        else: "bot")
  result.mode = if client == nil or local: "local" else: "relay"
  result.human = human
  result.started = nowMs()

proc markDirect*(session: var Recording, index: int, aide: bool,
    activity: DirectActivity, players = 0) =
  if session.started == 0: return
  if session.controllers.len == 0:
    session.controllers = localRoster(players, session.human)
  if index notin 0..<session.controllers.len: return
  session.direct.add (index, activity)
  session.controllers[index] = if aide: "aide" else: "external"

proc snapshot[T](session: sink Recording, source: T, completed: bool,
    encode: proc(data: T): string {.nimcall, gcsafe.}): EncodeRecording =
  var
    data = source
    frozen = move session
  # A controller can still be polled while the results screen is visible.
  for direct in frozen.direct.mitems:
    let copy = DirectActivity()
    copy[] = direct.activity[]
    direct.activity = copy
  let ended = max(nowMs(), frozen.started)
  result = proc(): string {.gcsafe.} =
    encodeEvidence(frozen, move data, ended, completed, encode)

proc finish*[T](session: var Recording, data: T, completed: bool,
    encode: proc(data: T): string {.nimcall, gcsafe.}) =
  if session.started == 0 or data.hashes.len == 0: return
  try:
    enqueueRecording(snapshot(move session, data, completed, encode))
  except CatchableError:
    reportUpload "Polyworld could not capture this recording."
