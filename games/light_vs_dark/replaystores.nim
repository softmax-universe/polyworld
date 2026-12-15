## LvD's recordings over the shared Windy replay store.
import std/times
import polyworld/replaystores as sharedStores
import replaylibraries, replays

export sharedStores.ReplayStoreLocation, sharedStores.FileStoreRequest,
  sharedStores.pending, sharedStores.pollFileRequest, sharedStores.discardFileRequest

proc replayStem(): string =
  "LvD-" & now().format("yyyyMMdd-HHmmss")

proc beginReplayStoreList*(): FileStoreRequest =
  Library.beginReplayStoreList()

proc beginReplayStoreLoad*(id: string): FileStoreRequest =
  Library.beginReplayStoreLoad(id)

proc replayStoreEntries*(files: openArray[FileStoreEntry]): seq[ReplayEntry] =
  Library.replayStoreEntries(files)

when defined(emscripten):
  import polyworld/tapes
  export sharedStores.downloadBrowserFile

  var
    saveRequest: FileStoreRequest
    saveBytes, saveName: string
    browserReplaySaveStatus*: string
    browserReplaySaveFailed*: bool

  proc beginBrowserReplayImport*(bytes, name: string): FileStoreRequest =
    Library.beginReplayStoreImport(bytes, name).request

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
    ## Keeps the encoded recording until the write commits or it is downloaded.
    pumpBrowserReplaySave()
    if browserReplaySavePending(): return false
    let bytes = encodeReplay(data)
    let name = replayStem() & ".replay"
    saveRequest = Library.beginReplayStoreWrite(bytes, name, data.hashes.len)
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
else:
  proc saveStoredReplay*(data: ReplayData): string =
    Library.beginReplayStoreWrite(encodeReplay(data), uniqueReplayName(replayStem()), data.hashes.len)
      .finishReplayStoreRequest().data

  proc listStoredReplays*(): seq[ReplayEntry] =
    replayStoreEntries(beginReplayStoreList().finishReplayStoreRequest().entries)

  proc readStoredReplayBytes*(id: string, maxBytes = MaxReplayBytes): string =
    Library.beginReplayStoreLoad(id, maxBytes).finishReplayStoreRequest().data

  proc loadStoredReplay*(id: string): ReplayData =
    decodeReplay(readStoredReplayBytes(id))

  proc importStoredReplay*(source: string): string =
    Library.importStoredReplay(source).path

  proc storeReplayBytes*(bytes, name: string): ReplayEntry =
    Library.storeImportedReplay(bytes, name, id = name)
