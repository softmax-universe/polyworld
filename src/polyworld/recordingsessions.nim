## A recording owns no game state. The game hands off one detached snapshot
## of the same accepted commands it would use for local replay.
import std/times
import recordingevidence, roomclients, rooms
when defined(emscripten):
  import std/monotimes
  import browserrecordings as delivery
else:
  import recordinguploads as delivery

export recordingevidence, finishRecordings
when not (defined(emscripten) or defined(coworld)):
  export delivery.initHeadlessRecordings

proc startRecordings*() =
  when not (defined(replayViewer) or defined(embedViewer) or defined(takeScreenshot) or
      defined(backendBench) or defined(frameBench) or defined(cacBench) or defined(coworld)):
    delivery.startRecordings()

var generation: int

when not defined(headless):
  proc setRecordingUploads*(enabled: bool) =
    if enabled:
      startRecordings()
    else:
      # Never upload a match that spans a change in recording consent.
      inc generation
      delivery.pauseRecordings()

proc nowMs(): int64 = (epochTime() * 1000).int64

proc beginRecording*(human = -1, client: RoomClient = nil,
    local = false, runtime = DefaultRuntime): Recording =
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
  when not defined(emscripten):
    let permission = uploadPermission()
    if not permission.allowed: return
    result.permissionRevision = permission.revision
  result.nonce = recordingNonce()
  if result.nonce.len == 0:
    reportUpload "Polyworld could not identify this recording."
    return
  result.generation = generation
  result.runtime = runtime
  when defined(emscripten):
    result.checkpointAt = getMonoTime() + initDuration(seconds = 30)
  result.mode = if client == nil or local: "local" else: "relay"
  result.human = human
  result.started = nowMs()

proc resumeRecording*(session: var Recording) =
  ## Replace a recovered host checkpoint as soon as catch-up has a valid tick.
  when defined(emscripten):
    session.checkpointAt = getMonoTime()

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
  # A results screen can report completion on every frame. Consume the
  # recording once, including when another window revoked permission.
  var finished = move session
  if finished.generation != generation or not recordingUploadsEnabled(): return
  try:
    when defined(emscripten):
      let id = finished.nonce
      enqueueRecording(snapshot(move finished, data, completed, encode), id, false)
    else:
      let permission = uploadPermission()
      if permission.allowed and permission.revision == finished.permissionRevision:
        enqueueRecording(snapshot(move finished, data, completed, encode))
  except CatchableError:
    reportUpload "Polyworld could not capture this recording."

when defined(emscripten):
  proc checkpointDue(session: var Recording, ticks, actions: int): bool =
    if session.started == 0 or session.generation != generation or
        ticks <= session.checkpointTicks: return
    let now = getMonoTime()
    let hidden = takeCheckpointRequest()
    if now < session.checkpointAt and not hidden: return
    # A hidden tab can be discarded without any final callback. Limit how
    # frequently we copy a growing tape, even in a long match.
    session.checkpointAt = now + initDuration(seconds = 60)
    # Very large tapes can exceed a frame even before IndexedDB starts.
    # Still allow a last checkpoint when the player backgrounds the tab.
    if not hidden and (actions > 32_768 or ticks > 262_144): return
    if not canCheckpoint(session.nonce): return
    session.checkpointTicks = ticks
    true

proc updateRecording*[T](session: var Recording, data: T, completed: bool,
    encode: proc(data: T): string {.nimcall, gcsafe.}) =
  if completed:
    session.finish(data, true, encode)
  else:
    when defined(emscripten):
      if session.checkpointDue(data.hashes.len, data.actions.len):
        try:
          enqueueRecording(snapshot(session, data, false, encode), session.nonce, true,
            session.mode == "relay")
        except CatchableError:
          reportUpload "Polyworld could not checkpoint this recording."
