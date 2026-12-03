## Fullscreen keyboard grab, so other applications' hotkeys reach the game.

import
  windy,
  polyworld/displays

proc keyboardGrabAllowed*(focused, fullscreen, closing: bool): bool =
  ## Grabs only for a focused fullscreen window that is staying open.
  focused and fullscreen and not closing

when defined(macosx) and not defined(emscripten):
  import windy/platforms/macos/macdefs

  const
    GlobalHotKeyEnable = 0.cint
    GlobalHotKeyDisable = 1.cint

  # The same WindowServer call as SDL's keyboard grab; no public API does this.
  proc defaultConnection(): cint {.cdecl, importc: "_CGSDefaultConnection".}
    ## Returns this process's WindowServer connection.
  proc setGlobalHotKeyOperatingMode(connection, mode: cint): cint
      {.cdecl, importc: "CGSSetGlobalHotKeyOperatingMode".}
    ## Enables or disables global hotkeys while this application is in front.

  var keyboardGrabbed: bool

  proc setKeyboardGrab(grab: bool) =
    ## Talks to WindowServer only when the wanted state changes.
    if grab == keyboardGrabbed:
      return
    keyboardGrabbed = grab
    discard setGlobalHotKeyOperatingMode(defaultConnection(),
      if grab: GlobalHotKeyDisable else: GlobalHotKeyEnable)

proc releaseKeyboardGrab*() =
  ## Gives global hotkeys back before the window closes or the game exits.
  when defined(macosx) and not defined(emscripten):
    setKeyboardGrab(false)

proc updateKeyboardGrab*(window: Window) =
  ## Follows focus and fullscreen; a window between modes holds no grab.
  when defined(macosx) and not defined(emscripten):
    if window == nil or window.closed or window.desktopFullscreenChanging:
      releaseKeyboardGrab()
      return
    setKeyboardGrab(keyboardGrabAllowed(
      window.focused and NSApp.isActive, window.isFullscreen,
      window.closeRequested))
