import
  silky, windy,
  polyworld/replaymenus as sharedReplayMenus,
  content, replaylibraries, replays

export sharedReplayMenus except drawReplayBrowser

const LvdReplayBrowserStyle = ReplayBrowserStyle(
  browserStorage: defined(emscripten), managedStorage: true
)

proc drawReplayBrowser*(
  sk: Silky, window: Window, ui: var ReplayBrowserUi,
  entries: openArray[ReplayEntry], folder: string, message = ""
): ReplayBrowserResult =
  ## Supplies LvD's replay version and clock to the shared replay browser.
  sharedReplayMenus.drawReplayBrowser(
    sk, window, ui, entries, folder, ReplayGameVersion, TickRate, message,
    style = LvdReplayBrowserStyle, useHudScale = true
  )

proc drawReplayBrowser*(
  sk: Silky, window: Window, browser: var ReplayBrowserState
): ReplayBrowserResult =
  ## Supplies LvD's replay metadata to the shared library controller.
  sharedReplayMenus.drawReplayBrowser(
    sk, window, browser, ReplayGameVersion, TickRate,
    style = LvdReplayBrowserStyle, useHudScale = true
  )
