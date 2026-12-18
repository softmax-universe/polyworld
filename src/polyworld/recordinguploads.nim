## Only the executable starts these workers. A slow receiver cannot hold up
## saving the next recording or the player's own replay library.
import std/[atomics, monotimes, os, random, strutils, times]
import windy/filesystem
import crunchy/[common, sha256]
import recordinghttp, replaystores, tapes

const
  DefaultReceiver* = "https://polyworld.gg/next/recordings"
  Outbox = FileStore(database: "polyworld-recording-uploads-v1")
  Budget = FileStoreLimits(maxFiles: 64, maxBytes: 256 * 1024 * 1024)
  MaxUploadBytes* = DefaultMaxReplayBytes + 64 * 1024

type
  EncodeRecording* = proc(): string {.closure, gcsafe.}
  DeliveryState = enum Idle, Sending, BackingOff

var
  started: bool
  jobs: Channel[EncodeRecording]
  writer, sender: Thread[string]
  pendingWrites: Atomic[int]
  changed: Atomic[bool]
  delivery: Atomic[DeliveryState]

proc reportUpload*(message: string) =
  try:
    stderr.writeLine message
  except IOError:
    discard

proc persist(directory: string) {.thread.} =
  while true:
    let encode = jobs.recv()
    try:
      let bytes = encode()
      if bytes.len notin 1..MaxUploadBytes:
        raise newException(ValueError, "Invalid recording size")
      let key = sha256(bytes).toHex
      discard Outbox.beginFileWrite(directory, key, bytes, limits = Budget)
        .finishReplayStoreRequest()
      changed.store(true)
    except CatchableError:
      reportUpload "Polyworld could not queue the recording. The local replay is unaffected."
    finally:
      discard pendingWrites.fetchSub(1)

proc flush(endpoint: string, rejected: var seq[string]): bool =
  let files = Outbox.beginFileList(endpoint).finishReplayStoreRequest().entries
  # Don't keep uploading a poison file. Retry it only after a restart
  # (for example, with a receiver that accepts a newer recording format).
  var retained: seq[string]
  for file in files:
    if file.name in rejected: retained.add file.name
  rejected = move retained
  for file in files:
    if file.name in rejected: continue
    var bytes: string
    try:
      bytes = Outbox.beginFileRead(endpoint, file.name, MaxUploadBytes)
        .finishReplayStoreRequest().data
    except CatchableError:
      # Another running game may already have delivered and removed this file.
      continue
    if sha256(bytes).toHex != file.name:
      rejected.add file.name
      reportUpload "Polyworld skipped a corrupted recording."
      continue
    try:
      if not uploadRecording(endpoint, file.name, bytes): return false
    except RejectedRecording:
      rejected.add file.name
      reportUpload "Polyworld receiver rejected pw-" & file.name & ". Kept for recovery."
      continue
    discard Outbox.beginFileRemove(endpoint, file.name).finishReplayStoreRequest()
    reportUpload "Polyworld uploaded recording pw-" & file.name
  true

proc deliver(endpoint: string) {.thread.} =
  var
    rng = initRand()
    failures = 0
    rejected: seq[string]
    next = getMonoTime()
  while true:
    if getMonoTime() >= next or (failures == 0 and changed.load()):
      delivery.store(Sending)
      changed.store(false)
      var delivered = false
      try:
        delivered = flush(endpoint, rejected)
      except CatchableError:
        discard
      delivery.store(if delivered: Idle else: BackingOff)
      if delivered:
        failures = 0
        next = getMonoTime() + initDuration(seconds = 60)
      else:
        failures = min(8, failures + 1)
        let delay = (1 shl failures) + rng.rand(1 shl (failures - 1))
        reportUpload "Polyworld recording delivery deferred. Retrying in " & $delay & "s."
        next = getMonoTime() + initDuration(seconds = delay)
    sleep(50)

proc startRecordings*() =
  if started or getEnv("POLYWORLD_RECORDINGS", "on").toLowerAscii in ["off", "false", "0"]:
    return
  try:
    let endpoint = getEnv("POLYWORLD_RECORDINGS_URL", DefaultReceiver)
    if not validReceiver(endpoint):
      raise newException(ValueError, "Invalid recording receiver")
    jobs.open(2)
    # A short headless run may finish before the sender gets scheduled.
    changed.store(true)
    createThread(writer, persist, endpoint)
    createThread(sender, deliver, endpoint)
    started = true
  except CatchableError:
    reportUpload "Polyworld recording uploads unavailable."

proc recordingUploadsEnabled*(): bool = started

proc enqueueRecording*(encode: sink EncodeRecording) =
  if not started: return
  discard pendingWrites.fetchAdd(1)
  if not jobs.trySend(move encode):
    discard pendingWrites.fetchSub(1)
    reportUpload "Polyworld recording queue busy. The local replay is unaffected."

proc finishRecordings*() =
  ## Only called at process exit. Prefer finishing a local write. Bound
  ## network grace separately so a slow request never delays the next game.
  if not started: return
  let diskDeadline = getMonoTime() + initDuration(milliseconds = 1000)
  while pendingWrites.load() > 0 and getMonoTime() < diskDeadline:
    sleep(5)
  if pendingWrites.load() > 0:
    reportUpload "Polyworld exited before recording persistence completed."
    return
  let deadline = getMonoTime() + initDuration(milliseconds = 200)
  while getMonoTime() < deadline:
    case delivery.load()
    of BackingOff: return
    of Idle:
      if not changed.load(): return
    of Sending: discard
    sleep(5)
