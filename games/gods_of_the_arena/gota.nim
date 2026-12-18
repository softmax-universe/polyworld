## Gods of the Arena executable entry point.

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
      outcome: run.world.outcome()
    ), run.world.totalXp())
else:
  import polyworld/recordingcontrols
  import
    windy, polyworld/[menus, sounds, viewers],
    assets, game, graphics, frontend, pointers, settings
  initializeOptions()
  configureCapture(options.capture, "games/gods_of_the_arena/gota_shot.png")
  if not captureActive():
    startInteractiveRecordings(setRecordingUploads)
  configureSoundLaunch(captureActive() or options.soundMuted,
    captureActive() or options.soundOverride)
  try:
    var preferences = readGotaPreferences()
    configureSounds(
      false, preferences.mainVolume,
      preferences.fxVolume, preferences.uiVolume, preferences.musicVolume
    )
    if not captureActive():
      initSounds(GotaMusicPath)
    if playerNameOverride.len > 0:
      preferences.name = playerNameOverride
      preferences.savePreferences("Polyworld GotA")
    localPlayerName = preferences.name
    if options.botGroups.len > 0 or options.replayPath.len > 0 or
      options.playerSlot > 0:
        initializeMatch()
        runGraphics()
    if window == nil or not window.closeRequested:
      runFrontend()
  finally:
    releaseCursorConfinement()
    releaseGotaCapture()
    closeSounds()
    finishRecordings()
