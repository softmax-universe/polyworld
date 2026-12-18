## Light vs Dark executable entry point.

when not defined(coworld):
  import polyworld/recordingsessions

when defined(headless):
  import game
  when not defined(coworld): initHeadlessRecordings()
  initializeOptions()
  initializeMatch()
  when not defined(coworld):
    import replays
    if not run.replayMode: startRecordings()
    var session = beginRecording(options.playerSlot.int - 1)
  runHeadless()
  when not defined(coworld):
    if not run.replayMode and run.recorder != nil:
      session.finish(run.recorder.data, true, encodeReplay)
    finishRecordings()
  when defined(coworld):
    import polyworld/coworld
    import sim
    finishCoworld(CoworldResults(
      scores: run.world.scores(),
      ticks: run.world.tick,
      seed: options.seed,
      outcome: "winner_" & $run.world.winner
    ))
else:
  import polyworld/recordingcontrols
  import std/os, windy, polyworld/[common, menus, pointers, keygrabs, sounds, viewers],
    game, graphics, frontend,
    lobbies, assets, resultsactions, cogentchat, cogentpanels
  when defined(emscripten):
    import replaysettings
  else:
    if not dirExists(DataRoot) and dirExists(getAppDir() / DataRoot):
      setCurrentDir(getAppDir())
  initializeOptions()
  configureCapture(options.capture, "light_vs_dark.png")
  if not captureActive():
    startInteractiveRecordings(setRecordingUploads)
  configureSoundLaunch(captureActive() or options.soundMuted,
    captureActive() or options.soundOverride)
  try:
    var preferences = readLvdPreferences()
    configureSounds(
      false, preferences.mainVolume,
      preferences.fxVolume, preferences.uiVolume, preferences.musicVolume
    )
    initSounds(MusicPath)
    startCogent(live = not captureActive())
    restoreCogentPanel()
    if playerNameOverride.len > 0:
      preferences.name = playerNameOverride
      preferences.savePreferences("Polyworld LvD")
    if options.botGroups.len > 0 or options.replayPath.len > 0 or
        options.playerSlot > 0 or defined(takeScreenshot):
      while true:
        run = nil
        initializeMatch(preferences.name)
        when defined(emscripten):
          var automaticSave = ReplayPreferences().saveReplay
          try:
            automaticSave = readReplayPreferences().saveReplay
          except MenusError:
            discard
          runGraphics(autoSaveReplay = automaticSave)
        else:
          runGraphics()
        if matchExitAction == WatchReplay:
          playCompletedReplay()
        if window.closeRequested or matchExitAction != Rematch: break
        preferences = readLvdPreferences()
      run = nil
    if window == nil or not window.closeRequested:
      runFrontend()
  finally:
    closeCogent()
    releaseCursorConfinement()
    releaseKeyboardGrab()
    closeSounds()
    finishRecordings()
