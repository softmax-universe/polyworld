## LvD's metadata and save lifecycle over the shared browser replay store.
import std/times
import jsony
import windy/filesystem
import polyworld/tapes
import replaylibraries, replays

export filesystem.BrowserFileRequest, filesystem.pending, filesystem.pollFileRequest,
  filesystem.discardFileRequest, filesystem.downloadBrowserFile

const
  ReplayStore = BrowserFileStore(database: "polyworld-replays")
  ReplayLimits = BrowserFileLimits(maxFiles: 40, maxBytes: 64 * 1024 * 1024,
    evictOldestOnQuota: true)
  BrowserReplayLibrary* = "This browser | " & $ReplayLimits.maxFiles &
    " replays or " & $(ReplayLimits.maxBytes div (1024 * 1024)) & " MiB, oldest removed first"

type
  ReplayMetadata = object
    name: string
    gameVersion, fileVersion, tapeVersion: uint16
    ticks: int

var
  saveRequest: BrowserFileRequest
  saveBytes, saveName: string
  browserReplaySaveStatus*: string
  browserReplaySaveFailed*: bool

proc browserReplaySavePending*(): bool =
  saveRequest.pending

proc pumpBrowserReplaySave*() =
  if not browserReplaySavePending(): return
  let response = pollFileRequest(saveRequest)
  if not response.ready: return
  browserReplaySaveFailed = response.error.len > 0
  if browserReplaySaveFailed:
    browserReplaySaveStatus = "Could not save replay: " & response.error
  else:
    browserReplaySaveStatus = "Replay saved in this browser."
    saveBytes = ""
    saveName = ""

proc saveBrowserReplay*(data: ReplayData): bool =
  ## Keep one encoded recording until the transaction commits or it is downloaded.
  pumpBrowserReplaySave()
  if browserReplaySavePending(): return false
  let bytes = encodeReplay(data)
  let name = "LvD-" & now().format("yyyyMMdd-HHmmss") & ".replay"
  let metadata = ReplayMetadata(name: name, ticks: data.hashes.len,
    gameVersion: ReplayGameVersion, fileVersion: ReplayFileVersion,
    tapeVersion: ReplayFormatVersion)
  saveRequest = ReplayStore.beginFileWrite(ReplayGame, "", bytes,
    metadata = metadata.toJson(), limits = ReplayLimits)
  if not browserReplaySavePending():
    raise newException(ReplayError, "Could not start the browser save.")
  saveBytes = bytes
  saveName = name
  browserReplaySaveStatus = "Saving replay..."
  browserReplaySaveFailed = false
  true

proc downloadUnsavedBrowserReplay*(): bool =
  ## Lets a player keep a recording if browser storage refuses the write.
  if not browserReplaySaveFailed or saveBytes.len == 0: return false
  if not downloadBrowserFile(saveName, saveBytes):
    browserReplaySaveStatus = "Could not download replay."
    return false
  browserReplaySaveStatus = "Replay downloaded."
  browserReplaySaveFailed = false
  saveBytes = ""
  saveName = ""
  true

proc beginBrowserReplayList*(): BrowserFileRequest =
  ReplayStore.beginFileList(ReplayGame)

proc beginBrowserReplayLoad*(id: string): BrowserFileRequest =
  ReplayStore.beginFileRead(ReplayGame, id, maxBytes = MaxReplayBytes)

proc browserReplayEntries*(files: openArray[BrowserFileEntry]): seq[ReplayEntry] =
  ## The replay browser reads metadata only. The selected tape is read on demand.
  for stored in files:
    var entry = ReplayEntry(path: stored.name, name: "LvD.replay",
      modified: fromUnix(stored.modifiedMs div 1000), size: stored.size)
    try:
      let metadata = stored.metadata.fromJson(ReplayMetadata)
      if metadata.name.len > 0:
        entry.name = metadata.name
      entry.gameVersion = metadata.gameVersion
      entry.fileVersion = metadata.fileVersion
      entry.tapeVersion = metadata.tapeVersion
      entry.ticks = metadata.ticks
      if metadata.fileVersion != ReplayFileVersion or
          metadata.tapeVersion != ReplayFormatVersion:
        entry.problem = "Incompatible replay format"
      elif metadata.gameVersion != ReplayGameVersion:
        entry.problem = "Requires LvD v" & $metadata.gameVersion
      elif stored.size <= 0 or stored.size > MaxReplayBytes or metadata.ticks < 0:
        entry.problem = "Invalid replay metadata"
      else:
        entry.playable = true
    except JsonError:
      entry.problem = "Could not read replay metadata"
    result.add entry
