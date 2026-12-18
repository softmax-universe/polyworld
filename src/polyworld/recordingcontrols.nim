## Interactive games share one upload preference because they drain one outbox.
## The setting is independent of saving and watching replays.
import std/[os, strutils]
import recordingevidence
when not defined(emscripten):
  import recordingpermission

type Toggle = proc(enabled: bool) {.nimcall.}
var
  toggle: Toggle
  enabled, locked, temporary: bool

when defined(emscripten):
  {.emit: """
  #include <emscripten.h>
  EM_JS(int, observeUploads, (void *change), {
    const key = 'POLYWORLD_RECORDINGS';
    const allowed = value => !['off','false','0'].includes((value || '').toLowerCase());
    addEventListener('storage', event => {
      if (event.key === key || event.key === null)
        getWasmTableEntry(change)(allowed(event.newValue) ? 1 : 0);
    });
    try { return allowed(localStorage.getItem(key)); }
    catch (_) { return 1; }
  });
  EM_JS(int, uploadRevision, (char *out), {
    try {
      const revision = localStorage.getItem('POLYWORLD_RECORDINGS_REVISION') || '';
      if (!revision) return 0;
      if (!/^[0-9a-fA-F]{32}$/.test(revision)) return -1;
      for (let i = 0; i < 32; ++i) HEAPU8[out+i] = revision.charCodeAt(i);
      return 32;
    } catch (_) { return -1; }
  });
  EM_JS(int, saveUploads, (int allow, const char *revision), {
    try {
      localStorage.setItem('POLYWORLD_RECORDINGS', allow ? 'on' : 'off');
      if (!allow) localStorage.setItem('POLYWORLD_RECORDINGS_REVISION', UTF8ToString(revision));
      return 1;
    } catch (_) { return 0; }
  });
  """.}
  proc observeUploads(change: pointer): cint {.importc, nodecl.}
  proc uploadRevision(outBuffer: pointer): cint {.importc, nodecl.}
  proc saveUploads(allow: cint, revision: cstring): cint {.importc, nodecl.}

  proc changed(allow: cint) {.cdecl.} =
    if temporary or locked or (allow != 0) == enabled: return
    enabled = allow != 0
    toggle(enabled)

proc recordingControlVisible*(): bool = toggle != nil
proc recordingControlLocked*(): bool = locked
proc recordingControlEnabled*(): bool = enabled
proc recordingControlTemporary*(): bool = temporary

proc recordingOptOutId*(): string =
  ## Local only. An intervening opt-out invalidates the saved host session.
  if temporary or locked or not enabled: return "-"
  when defined(emscripten):
    result = newString(32)
    let size = uploadRevision(addr result[0])
    if size < 0: return "-"
    result.setLen(size)
  else:
    let state = localPermission()
    result = if state.allowed: state.revision else: "-"
  if result.len != 0 and (result.len != 32 or not result.allCharsInSet(HexDigits)):
    return "-"

proc startInteractiveRecordings*(onChange: Toggle) =
  toggle = onChange
  locked = getEnv("POLYWORLD_RECORDINGS", "on").toLowerAscii in ["off", "false", "0"]
  if locked: return
  when defined(emscripten):
    enabled = observeUploads(cast[pointer](changed)) != 0
  else:
    enabled = localUploadsAllowed()
  toggle(enabled)

proc setRecordingControl*(allow: bool) =
  if locked or toggle == nil: return
  enabled = allow
  if not allow: toggle(false)
  var revision = ""
  if not allow:
    revision = recordingNonce()
    if revision.len == 0: revision = "-"
  when defined(emscripten):
    temporary = saveUploads(allow.cint, revision.cstring) == 0
  else:
    try:
      saveUploadPermission(allow, if allow: localPermission().revision else: revision)
      temporary = false
    except CatchableError:
      temporary = true
      # If the saved opt-out persists, all senders must keep respecting it.
      enabled = false
  if enabled: toggle(true)
