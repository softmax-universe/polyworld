## The game only hands off detached snapshots. Separate callbacks let new
## recordings reach IndexedDB even if the receiver is offline.
import std/[os, random, strutils]
import windy/filesystem
import recordingconfig

const
  Outbox = FileStore(database: "polyworld-recording-uploads-v1")
  Budget = FileStoreLimits(maxFiles: 32, maxBytes: 96 * 1024 * 1024, evictOldestOnQuota: true)

type
  EncodeRecording* = proc(): string {.closure, gcsafe.}
  Snapshot = object
    encode: EncodeRecording
    id: string
    draft, relay: bool
  Task = iterator(): int {.closure.}

{.emit: """
#include <emscripten.h>
EM_JS(void, pauseBrowserRecordings, (int paused), {
  Module['recordingPaused'] = paused;
});
EM_JS(int, recordingEnabled, (), {
  if (Module['recordingPaused']) return 0;
  try {
    return !['off','false','0'].includes((localStorage.getItem('POLYWORLD_RECORDINGS') || '').toLowerCase());
  } catch (_) { return 1; }
});
EM_JS(int, recordingLocks, (), {
  try { return !!navigator.locks && !Module['recordingLocksDenied']; }
  catch (_) { return 0; }
});
EM_JS(int, recordingLock, (const char *id, int writer), {
  const locks = Module['recordingLocks'] ||= new Map();
  const name = 'polyworld-recording-' + UTF8ToString(id);
  const key = writer + name;
  if (locks.has(key)) return locks.get(key).state;
  const slot = {state: 0};
  locks.set(key, slot);
  async function claim() {
    await navigator.locks.request(name, {ifAvailable: true}, lock => {
      slot.state = lock ? 1 : -1;
      if (lock) return new Promise(resolve => slot.release = resolve);
    });
  }
  claim().catch(() => {
    Module['recordingLocksDenied'] = true;
    slot.state = -1;
  });
  return 0;
});
EM_JS(void, recordingUnlock, (const char *id, int writer), {
  const key = writer + 'polyworld-recording-' + UTF8ToString(id);
  const locks = Module['recordingLocks'];
  locks?.get(key)?.release?.();
  locks?.delete(key);
});
EM_JS(void, sendRecordingBytes, (const char *url, const char *data, int length), {
  const endpoint = UTF8ToString(url);
  // The WebAssembly heap can grow or reuse the buffer before the grant arrives.
  const bytes = HEAPU8.slice(data, data + length);
  const control = new AbortController();
  const timeout = setTimeout(() => control.abort(), 75000);
  Module['recordingStatus'] = 0;
  async function request(method, body, ticket) {
    if (!recordingEnabled()) throw -1;
    const headers = {'Content-Type': 'application/octet-stream'};
    if (ticket) headers.Authorization = 'Bearer ' + ticket;
    const response = await fetch(endpoint, {
      method, body, headers, signal: control.signal,
      redirect: 'error', credentials: 'omit', referrerPolicy: 'no-referrer'
    });
    if (response.status !== 200) throw response.status;
    return response.text();
  }
  async function deliver() {
    const hash = await crypto.subtle.digest('SHA-256', bytes);
    const digest = Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2,'0')).join('');
    const ticket = await request('POST', digest + ' ' + length);
    if (ticket.length !== 64 || !/^[0-9a-f]{64}$/.test(ticket)) return -1;
    if (await request('PUT', bytes, ticket) !== digest) return -1;
    console.info('Polyworld uploaded recording rec_' + digest);
    return 1;
  }
  deliver().catch(code => code === 413 || code === 422 ? -2 : -1).then(status => {
    clearTimeout(timeout);
    Module['recordingStatus'] = status;
  });
});
EM_JS(int, recordingStatus, (), { return Module['recordingStatus']; });
EM_JS(int, recordingPageHidden, (), {
  if (!Module['recordingVisibility']) {
    const state = Module['recordingVisibility'] = {pending: false, last: -Infinity};
    document.addEventListener('visibilitychange', () => {
      const now = performance.now();
      state.pending = document.hidden && now - state.last >= 5000;
      if (state.pending) state.last = now;
    });
  }
  const state = Module['recordingVisibility'];
  if (!state.pending) return 0;
  state.pending = false;
  return 1;
});
EM_JS(double, measureRecordingDraft, (double start), {
  const end = performance.now();
  const name = 'polyworld-recording-draft';
  try {
    performance.clearMeasures(name);
    performance.measure(name, {start, end});
  } catch (_) {}
  return end - start;
});
""".}

proc pauseBrowserRecordings(paused: cint) {.importc, nodecl.}
proc recordingEnabled(): cint {.importc, nodecl.}
proc recordingLocks(): cint {.importc, nodecl.}
proc recordingLock(id: cstring, writer: cint): cint {.importc, nodecl.}
proc recordingUnlock(id: cstring, writer: cint) {.importc, nodecl.}
proc sendRecordingBytes(url, data: cstring, length: cint) {.importc, nodecl.}
proc recordingStatus(): cint {.importc, nodecl.}
proc recordingPageHidden(): cint {.importc, nodecl.}
proc emscripten_get_now(): cdouble {.importc, nodecl.}
proc measureRecordingDraft(start: cdouble): cdouble {.importc, nodecl.}
proc emscripten_async_call(fn: proc(arg: pointer) {.cdecl.}, arg: pointer, delay: cint) {.importc, nodecl.}

var
  started, changed: bool
  writer, sender: Task
  waitForRejoin: bool
  snapshots: seq[Snapshot]
  unsaved, slowDraft: string
  drafts, rejected: seq[string]

proc reportUpload*(message: string) =
  try:
    stderr.writeLine message
  except IOError:
    discard

proc recordingUploadsEnabled*(): bool = started and recordingEnabled() != 0
proc canCheckpoint*(id: string): bool =
  id != slowDraft and recordingUploadsEnabled() and recordingLocks() != 0

proc takeCheckpointRequest*(): bool =
  ## The next game update owns the snapshot. Never re-enter the game from JS.
  recordingPageHidden() != 0

proc advance(arg: pointer) {.cdecl.} =
  let task = cast[ptr Task](arg)
  try:
    let delay = task[]()
    if not task[].finished:
      emscripten_async_call(advance, arg, delay.cint)
      return
  except CatchableError:
    reportUpload "Polyworld recording delivery interrupted."
  task[] = nil

proc schedule(task: var Task, work: Task) =
  if task == nil:
    task = work
    emscripten_async_call(advance, addr task, 0)

template waitFor(operation: FileStoreRequest): FileStoreResponse =
  var request = operation
  var response: FileStoreResponse
  while true:
    response = request.pollFileRequest()
    if response.ready: break
    yield 16
  move response

template acquire(id: string, writing: bool): bool =
  var status: cint
  while true:
    status = recordingLock(id.cstring, writing.cint)
    if status != 0: break
    yield 16
  if status < 0: recordingUnlock(id.cstring, writing.cint)
  status > 0

iterator deliver(): int {.closure.} =
  var
    rng = initRand()
    failures = 0
  while recordingUploadsEnabled():
    changed = false
    var listing: FileStoreResponse
    if unsaved.len > 0:
      # Try the one volatile recording first. Resume durable delivery afterwards.
      listing.entries.add FileStoreEntry()
      changed = true
    else:
      listing = waitFor(Outbox.beginFileList(DefaultReceiver))
    # A blocked database can recover. A new write restarts delivery even
    # after these startup retries run out.
    var retry = listing.error.len > 0 and failures < 3
    for entry in listing.entries:
      let id = entry.name
      if id in rejected or (entry.metadata == "relay" and waitForRejoin): continue
      if not recordingUploadsEnabled(): return
      # A live tab holds its checkpoint lock through the final transaction.
      # Claim before reading and hold through deletion to avoid duplicate sends.
      var claimed = false
      if id.len > 0:
        if recordingLocks() != 0: claimed = acquire(id, false)
        if not claimed and (entry.metadata in ["draft", "relay"] or recordingLocks() != 0): continue
      try:
        var bytes: string
        if id.len == 0:
          bytes = move unsaved
        else:
          var read = waitFor(Outbox.beginFileRead(DefaultReceiver, id, MaxUploadBytes))
          if read.error.len > 0: continue
          bytes = move read.data
        if bytes.len == 0: continue
        sendRecordingBytes(DefaultReceiver.cstring, bytes.cstring, bytes.len.cint)
        if id.len > 0: bytes = ""
        while recordingStatus() == 0: yield 100
        if recordingStatus() == -1:
          # Private browsing may deny IndexedDB writes. Keep one volatile
          # match until it succeeds, a newer match arrives or this tab closes.
          if id.len == 0 and unsaved.len == 0 and recordingUploadsEnabled():
            unsaved = move bytes
          retry = true
          break
        if recordingStatus() == -2:
          reportUpload "Polyworld receiver rejected a recording."
          if id.len > 0:
            if rejected.len >= Budget.maxFiles: rejected.delete(0)
            rejected.add id
        elif id.len > 0:
          discard waitFor(Outbox.beginFileRemove(DefaultReceiver, id))
        failures = 0
      finally:
        if claimed: recordingUnlock(id.cstring, 0)
    if retry:
      failures = min(failures + 1, 8)
      let seconds = (1 shl failures) + rng.rand(1 shl (failures - 1))
      reportUpload "Polyworld recording delivery deferred. Retrying in " & $seconds & "s."
      yield seconds * 1000
    elif not changed:
      return

proc releaseDraft(id: string, index: int) =
  drafts.delete(index)
  recordingUnlock(id.cstring, 1)
  changed = true
  schedule(sender, deliver)

iterator persist(): int {.closure.} =
  while snapshots.len > 0:
    let job = snapshots[0]
    snapshots.delete(0)
    if not recordingUploadsEnabled(): continue
    if job.draft and not canCheckpoint(job.id): continue
    let previous = drafts.find(job.id)
    if job.draft and previous < 0 and not acquire(job.id, true): continue
    let began = if job.draft: emscripten_get_now() else: 0.0
    var bytes: string
    try:
      bytes = job.encode()
      if bytes.len notin 1..MaxUploadBytes: raise newException(ValueError, "Invalid size")
    except CatchableError:
      if job.draft and previous < 0: recordingUnlock(job.id.cstring, 1)
      if not job.draft and previous >= 0: releaseDraft(job.id, previous)
      reportUpload "Polyworld could not encode a recording."
      continue
    let marker = if not job.draft: "" elif job.relay: "relay" else: "draft"
    # A best-effort draft must not trigger quota retries that discard
    # completed matches. The normal directory cap still applies.
    var limits = Budget
    limits.evictOldestOnQuota = not job.draft
    let write = Outbox.beginFileWrite(DefaultReceiver, job.id, bytes, marker, limits)
    # Only measure main-thread work. IndexedDB may take arbitrarily longer.
    if job.draft and measureRecordingDraft(began) > 16:
      slowDraft = job.id
      reportUpload "Polyworld paused checkpoints for this match to protect frame time."
    let written = waitFor(write)
    if written.error.len > 0:
      reportUpload "Polyworld recording storage unavailable."
      if job.draft:
        if previous < 0: recordingUnlock(job.id.cstring, 1)
        continue
      # Don't leave a different digest for this match on disk. If both
      # transactions fail, keep the recoverable checkpoint as the sole copy.
      if previous >= 0:
        let removed = waitFor(Outbox.beginFileRemove(DefaultReceiver, job.id))
        if removed.error.len > 0:
          releaseDraft(job.id, previous)
          continue
      unsaved = move bytes
    elif job.draft:
      if previous < 0: drafts.add job.id
      continue
    if previous >= 0:
      releaseDraft(job.id, previous)
    else:
      changed = true
      schedule(sender, deliver)

proc rejoinElapsed(arg: pointer) {.cdecl.} =
  waitForRejoin = false
  if recordingUploadsEnabled():
    changed = true
    schedule(sender, deliver)

proc pauseRecordings*() =
  pauseBrowserRecordings(1)
  snapshots.setLen(0)
  unsaved = ""

proc startRecordings*() =
  if getEnv("POLYWORLD_RECORDINGS", "on").toLowerAscii in ["off", "false", "0"]: return
  if not started:
    # A saved room can resume under the same nonce. Give the host time to
    # reclaim its last checkpoint without delaying normal offline uploads.
    waitForRejoin = true
    emscripten_async_call(rejoinElapsed, nil, 120_000)
    started = true
  pauseBrowserRecordings(0)
  schedule(sender, deliver)

proc enqueueRecording*(encode: sink EncodeRecording, id: string, draft: bool, relay = false) =
  if not recordingUploadsEnabled(): return
  let job = Snapshot(encode: move encode, id: id, draft: draft, relay: relay)
  for pending in snapshots.mitems:
    if pending.id == id:
      if pending.draft: pending = job
      return
  if snapshots.len >= 2:
    reportUpload "Polyworld recording queue busy."
    return
  snapshots.add job
  schedule(writer, persist)

proc finishRecordings*() =
  discard # Browser shutdown cannot wait for network requests.
