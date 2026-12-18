## Only the executable starts these workers. A slow receiver cannot hold up
## saving the next recording or the player's own replay library.
import std/[atomics, monotimes, os, random, strutils, times]
import windy/filesystem
import crunchy/[common, sha256]
import recordingconfig, recordingdrain, recordinghttp, recordingpermission, replaystores

const
  Outbox = FileStore(database: "polyworld-recording-uploads-v1")
  Budget = FileStoreLimits(maxFiles: 64, maxBytes: 256 * 1024 * 1024)

type
  EncodeRecording* = proc(): string {.closure, gcsafe.}
  DeliveryState = enum Idle, Sending, BackingOff
  DeliveryMode = enum InProcess, HandOff, DrainOnly

var
  started: bool
  mode: DeliveryMode
  enabled: Atomic[bool]
  jobs: Channel[EncodeRecording]
  wake: Channel[bool]
  writer, sender: Thread[string]
  pendingWrites: Atomic[int]
  changed: Atomic[bool]
  delivery: Atomic[DeliveryState]

proc recordingUploadsEnabled*(): bool = enabled.load()

proc uploadPermission*(): tuple[allowed: bool, revision: string] =
  if getEnv("POLYWORLD_RECORDINGS_URL", DefaultReceiver) == DefaultReceiver:
    return localPermission()
  (true, "")

proc pauseRecordings*() =
  enabled.store(false)

proc reportUpload*(message: string) =
  if mode == DrainOnly: return
  try:
    stderr.writeLine message
  except IOError:
    discard

proc queueDirectory(endpoint: string): string =
  # Carry the built-in receiver's backlog across its hostname change. An
  # explicit override to the old host must not share that queue.
  case endpoint
  of DefaultReceiver: LegacyReceiver
  of LegacyReceiver: "override:" & endpoint
  else: endpoint

proc dispatch(endpoint, directory, key: string) =
  if mode == HandOff:
    if not recordingUploadsEnabled(): return
    try:
      launchDrain(directory, endpoint)
      reportUpload "Polyworld queued recording rec_" & key
    except CatchableError:
      reportUpload "Polyworld retained recording rec_" & key & " for the next launch."
    return
  changed.store(true)
  # One outstanding wake covers all writes while delivery is busy.
  discard wake.trySend(true)

proc persist(endpoint: string) {.thread.} =
  let directory = queueDirectory(endpoint)
  while true:
    let encode = jobs.recv()
    try:
      let bytes = encode()
      if bytes.len notin 1..MaxUploadBytes:
        reportUpload "Polyworld skipped recording with invalid size (" & $bytes.len & " bytes)."
        continue
      let key = sha256(bytes).toHex
      discard Outbox.beginFileWrite(directory, key, bytes, limits = Budget)
        .finishReplayStoreRequest()
      dispatch(endpoint, directory, key)
    except CatchableError:
      reportUpload "Polyworld could not queue the recording. The local replay is unaffected."
    finally:
      discard pendingWrites.fetchSub(1)

proc pendingFiles(directory: string, rejected: var seq[string]): seq[FileStoreEntry] =
  let files = Outbox.beginFileList(directory).finishReplayStoreRequest().entries
  # Don't keep uploading a poison file. Retry it only after a restart
  # (for example, with a receiver that accepts a newer recording format).
  var retained: seq[string]
  for file in files:
    if file.name in rejected: retained.add file.name
    else: result.add file
  rejected = move retained

proc mayDispatch(endpoint: string): bool =
  # A separate window can opt out while this process is waiting for a grant.
  if endpoint == DefaultReceiver and not localUploadsAllowed(): pauseRecordings()
  recordingUploadsEnabled()

proc flush(endpoint, directory: string, files: openArray[FileStoreEntry],
    rejected: var seq[string]): string =
  for file in files:
    if not recordingUploadsEnabled(): return
    if file.size notin 1..MaxUploadBytes:
      rejected.add file.name
      reportUpload "Polyworld skipped queued recording with invalid size (" & $file.size & " bytes)."
      continue
    var bytes: string
    try:
      bytes = Outbox.beginFileRead(directory, file.name, MaxUploadBytes)
        .finishReplayStoreRequest().data
    except CatchableError:
      # Another running game may already have delivered and removed this file.
      rejected.add file.name
      continue
    if sha256(bytes).toHex != file.name:
      rejected.add file.name
      reportUpload "Polyworld skipped a corrupted recording."
      continue
    let trace = "rec_" & file.name
    try:
      if not uploadRecording(endpoint, file.name, bytes, mayDispatch): return
    except RejectedRecording as error:
      rejected.add file.name
      reportUpload "Polyworld receiver rejected " & trace & " (" & error.msg & "). Kept for recovery."
      continue
    except RecordingUploadError as error:
      return trace & " (" & error.msg & ")"
    except CatchableError:
      return trace & " (transport)"
    discard Outbox.beginFileRemove(directory, file.name).finishReplayStoreRequest()
    reportUpload "Polyworld uploaded recording " & trace

proc backOff(failure: string, failures: var int, rng: var Rand) =
  failures = min(8, failures + 1)
  let delay = (1 shl failures) + rng.rand(1 shl (failures - 1))
  reportUpload "Polyworld recording delivery deferred for " & failure & ". Retrying in " & $delay & "s."
  sleep(delay * 1000)

proc drain(endpoint, directory: string, rejected: var seq[string], rng: var Rand): string =
  var failures = 0
  while recordingUploadsEnabled():
    var files = pendingFiles(directory, rejected)
    if files.len == 0: return
    var lease: DrainLease
    if not lease.tryAcquire(directory):
      if mode != DrainOnly: return
      # The parent releases its launch lease as soon as spawn returns.
      sleep(25)
      if not lease.tryAcquire(directory): return
    defer: lease.release()

    while true:
      let failure = flush(endpoint, directory, files, rejected)
      if not recordingUploadsEnabled(): return
      if failure != "":
        if mode != DrainOnly or failures >= 2: return failure
        backOff(failure, failures, rng)
      if mode != DrainOnly: break
      # Stay available for a burst of short runs. An idle game never polls.
      files = pendingFiles(directory, rejected)
      for i in 0..<5:
        if files.len > 0: break
        sleep(200)
        files = pendingFiles(directory, rejected)
      if files.len == 0: break
    # Recheck after releasing the lease. A writer may have observed it after
    # our last scan and left its new file for us instead of launching a child.

proc deliver(endpoint: string) {.thread.} =
  let directory = queueDirectory(endpoint)
  var
    rng = initRand()
    failures = 0
    rejected: seq[string]
  while true:
    delivery.store(Sending)
    changed.store(false)
    var failure: string
    try:
      failure = drain(endpoint, directory, rejected, rng)
    except CatchableError:
      failure = "local storage"
    if mode == DrainOnly: return
    if failure == "":
      failures = 0
      delivery.store(Idle)
      discard wake.recv()
    else:
      delivery.store(BackingOff)
      backOff(failure, failures, rng)
      discard wake.tryRecv()

proc allowed(endpoint: string): bool =
  getEnv("POLYWORLD_RECORDINGS", "on").toLowerAscii notin ["off", "false", "0"] and
    (endpoint != DefaultReceiver or localUploadsAllowed())

proc initHeadlessRecordings*() =
  ## Call before parsing game arguments, only in single-match executables.
  let endpoint = getEnv("POLYWORLD_RECORDINGS_URL", DefaultReceiver)
  if paramCount() == 1 and paramStr(1) == DrainArgument:
    try:
      if endpoint == DefaultReceiver and allowed(endpoint):
        mode = DrainOnly
        enabled.store(true)
        createThread(sender, deliver, endpoint)
        let deadline = getMonoTime() + initDuration(seconds = 90)
        while sender.running and getMonoTime() < deadline: sleep(100)
    except CatchableError:
      discard # A future launch can recover any files without a receipt.
    quit(QuitSuccess)
  if endpoint == DefaultReceiver: mode = HandOff

proc startRecordings*() =
  let endpoint = getEnv("POLYWORLD_RECORDINGS_URL", DefaultReceiver)
  if not allowed(endpoint):
    pauseRecordings()
    return
  if started:
    if not enabled.exchange(true):
      changed.store(true)
      discard wake.trySend(true)
    return
  try:
    if not validReceiver(endpoint):
      reportUpload "Polyworld recording uploads unavailable. Invalid POLYWORLD_RECORDINGS_URL."
      return
    jobs.open(2)
    wake.open(1)
    # A short headless run may finish before the sender gets scheduled.
    changed.store(true)
    enabled.store(true)
    createThread(writer, persist, endpoint)
    if mode != HandOff: createThread(sender, deliver, endpoint)
    started = true
  except CatchableError:
    pauseRecordings()
    reportUpload "Polyworld recording uploads unavailable."

proc submit(job: sink EncodeRecording) =
  discard pendingWrites.fetchAdd(1)
  if not jobs.trySend(move job):
    discard pendingWrites.fetchSub(1)
    reportUpload "Polyworld recording queue busy. The local replay is unaffected."

template enqueueRecording*(encode: EncodeRecording) =
  # ORC tracks cycles per thread. A copied closure cannot safely cross threads.
  if recordingUploadsEnabled(): submit(ensureMove(encode))

proc finishRecordings*() =
  ## Only called at process exit. Prefer finishing a local write. Bound
  ## network grace separately so a slow request never delays the next game.
  if not started: return
  let diskDeadline = getMonoTime() + initDuration(milliseconds = 1000)
  var attempt = 0
  while pendingWrites.load() > 0 and getMonoTime() < diskDeadline:
    waitForStore(attempt)
  if pendingWrites.load() > 0:
    reportUpload "Polyworld exited before recording persistence completed."
    return
  if mode == HandOff or not recordingUploadsEnabled(): return
  let deadline = getMonoTime() + initDuration(milliseconds = 200)
  while getMonoTime() < deadline:
    let pending = changed.load()
    case delivery.load()
    of BackingOff: return
    of Idle:
      if not pending: return
    of Sending: discard
    sleep(5)
