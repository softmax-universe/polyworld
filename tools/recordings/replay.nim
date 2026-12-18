## The offline exporter and the receiver run the same game adapters.
import polyworld/[recordings, tapes]
import ../../games/light_vs_dark/recordingexports as lvdExport
import ../../games/light_vs_dark/replays as lvd
import ../../games/gods_of_the_arena/recordingexports as gotaExport
import ../../games/gods_of_the_arena/replays as gota
import ../../games/cac/core/recordingexports as cacExport
import ../../games/cac/core/replays as cac

proc adapter(game: string): tuple[version, format: uint16, run: ReplayVerifier] =
  case game
  of lvd.ReplayGame: (lvd.ReplayGameVersion, lvd.ReplayFormatVersion, ReplayVerifier(verifyLvd))
  of gota.ReplayGame: (gota.ReplayGameVersion, gota.ReplayFormatVersion, ReplayVerifier(verifyGota))
  of cac.ReplayGame: (cac.ReplayGameVersion, cac.ReplayFormatVersion, ReplayVerifier(verifyCac))
  else: raise newException(ReplayError, "No recording adapter for this game.")

proc verifyNativeReplay*(bytes: string): VerifiedReplay =
  adapter(bytes.replayFileHeader().game).run(bytes)

when defined(emscripten):
  import std/[json, strutils]

  # One instance per recording. The host writes only the tape, never a
  # controller script, and supplies no filesystem or network capabilities.
  var tape, report: string

  proc prepare(size: cint): pointer {.exportc, cdecl.} =
    tape = newString(size)
    addr tape[0]

  proc verify(format: cint): cstring {.exportc, cdecl.} =
    try:
      let header = tape.replayFileHeader()
      let game = adapter(header.game)
      if header.gameVersion != game.version or format != game.format.cint:
        return "unsupported"
      let replay = game.run(tape)
      var counts = newSeq[int](replay.seatCount)
      for action in replay.actions:
        if action.seat in 0..<counts.len: inc counts[action.seat]
      report = $ %*{
        "ticks": replay.totalTicks, "finalHash": replay.finalHash.toHex,
        "actions": replay.actions.len, "perSeat": counts,
        "seed": replay.seed, "finished": replay.finished,
        "timedOut": replay.timedOut, "winners": (if replay.finished: replay.winners else: @[])}
      return report.cstring
    except CatchableError, IndexDefect, RangeDefect:
      return "failed"
