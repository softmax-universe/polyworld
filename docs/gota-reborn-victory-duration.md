# Victory-driven match duration — gameplay 181

Ordinary live GotA matches previously stopped at 20 minutes even when both
ancients survived. This prevented a full late game regardless of creep upgrades,
hero progression or objective balance. Live matches now continue until the
existing ancient-destruction victory condition resolves. A positive configured
time limit remains an explicit simulation or custom-match choice.

## Authoritative reference

The downloaded 6.78c archive matches the SHA-256 in AGENTS.md. Freshly extracted
scripts/war3map.j and war3mapMisc.txt matched the saved extracts byte for byte.
The normal startup creates the Sentinel ancient etol as TQ and the Scourge
ancient unpl as BV0. The initialization registers their death events on JK and
YK, dispatching to N7O and N9O respectively. Those paths choose the winning side
(SW0), then call N6O/N5O/N2O for end-of-match processing. The GotA audit's 20-minute
limit was a diagnostic harness policy, not a copied normal-match victory rule.
This change removes that policy from ordinary live matches. It does not claim
to add surrender, disconnect victories, special-mode endings or the reference's
end-screen presentation.

## Configuration and presentation

- GotaConfig defaults maxTicks to zero, meaning no configured match time limit.
  JSON accepts zero and rejects negative values. Explicit positive limits retain
  their existing battle-clock semantics, excluding draft and preparation.
- The shared configuration type gains an opt-in unlimited default. Other games
  keep their existing 20-minute defaults and clocks.
- The lobby accepts zero and labels its meaning. The statistics panel shows
  elapsed MATCH TIME for unlimited games; timed games retain TIME REMAINING.
- Unlimited games produce neither a three-minute warning nor a TimeLimit end
  event. Existing ancient victory, simultaneous destruction and result handling
  remain authoritative.
- Graphical CLI launches default to unlimited. Headless CLI runs retain a
  1200-second diagnostic fallback when no positive duration was supplied.
  --seconds, --minutes and --ticks still select positive limits in both clients.
  Direct simulation APIs can deliberately use zero to run until victory.

## Replays and transport

Replay setup/config preserve zero rather than replacing it with a fake long
match duration. Recording grows normally and keeps the existing independent
hash/action/byte safety limits. These are recording bounds, not copied match
rules. Playback duration comes from recorded hashes. Live transport uses its
existing zero-duration support, allowing a growing timeline until a real result.
Gameplay version 181 rejects older-rule tapes; container version 9 is unchanged.
No new simulation state or reference assets are introduced.

## Validation

Regressions cover omitted/zero/negative/positive configuration, other-game
default preservation, native and headless CLI defaults, explicit 90-minute
limits, actual simulation ticks at 20 and 90 minutes, absent timeout events and
warnings, ancient destruction afterward, elapsed-clock formatting with draft
and preparation offsets, and unlimited replay recording/codec round trips.

Fifteen GotA modules pass: match timing, presets, replays, host, CLI, preparation,
match results, results lifecycle, all five match-notice modules, multiplayer and
sparse matches. CLI also passes in a native build. Shared tapes and CLI tests
pass, and the native client builds. The result lifecycle fixture was refreshed
for the existing recording-session dependency and floating-point tick-rate API;
that fixture repair is committed separately. Archive/extracts remain ignored.
