# Backdoor defense

Gameplay 173 replaces the flat quarter-damage approximation with the reference
map's damage reduction, permanent push-damage tracking and periodic restoration.
This changes siege strategy without adding heroes or items.

## Reference trace

Authority: local `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The archive hash was verified for this change. The following locations refer to
the locally extracted readable normal-map script; raw content stays ignored.

- `L6O` through `MIO`, around lines 25400–25885, handle damage for second-tier
  towers and base structures. `LXO` is the first second-tier tower's handler.
  If its region flag is true, or the attacker is allied, the full incoming
  damage is added to that structure's cumulative permanent-damage counter.
  Otherwise the handler restores 25% of event damage, or 75% for an illusion.
  The effective protected hit is therefore 75%, or 25% for an illusion.
- `S20 = 90`, declared near line 1611. `L3O`, around line 25110, restores 90 HP
  when protection is active and current life plus 90 is **strictly less than**
  maximum life minus cumulative permanent damage. It does not clamp the last
  partial pulse. Its repeating timer is one second, registered near line 88897.
- `M9O`, around line 25930, clears and rechecks the presence flags every five
  seconds. `MOO`–`M8O` recognize units owned by the opposing creep-team player.
  Separate rectangles surround each second-tier tower; each side's base shares
  a flag across several rectangles. This produces sampled activation and
  deactivation, rather than a fresh radius test on every hit.
- The damage handlers are registered near lines 88777–88895. Outer towers
  (`RQ`, `PQ`, `QQ` and the other team's equivalents) have no such registration.
  Second-tier towers (`UQ`, `I00`, `II0`), the later towers, barracks and ancients
  are registered. Base structures share their side's presence flag.

## GotA implementation

Each defended structure stores its sampled `backdoorOpen` state and cumulative
`backdoorDamage`. Both are checkpointed and included in replay state hashes.
Enemy damage under protection is reduced after the existing attack-type and
armor calculation. Open-region damage and allied damage are remembered and
cannot be recovered by backdoor healing. Fortification still blocks damage
before either health or permanent-damage state changes. Dead buildings stay dead.
Healing emits normal replay healing events. The ancient's ordinary 3 HP/s
regeneration remains independent of backdoor restoration.

The generated map needs its own region geometry. Existing 900-reference-unit
proximity checks provide second-tier tower regions; proximity to any generated
base tower, barracks or ancient opens the whole defending base. Living opposing
lane creeps qualify. Heroes, neutral camps and Echoes do not. The five-second
sample uses the battle clock, excluding drafting and preparation; one-second
restoration uses that clock as well.

## Explicit adaptations and limits

- The reference's hand-authored rectangles are not imported. Generated-site
  radii and shared base membership are adapters, not measured copies of those
  rectangles. Source ownership checks can also recognize creep-player units
  that have no counterpart in GotA's current lane-creep classification.
- GotA resolves integer damage directly instead of Warcraft's floating-point
  pre-damage life restoration. Fractional remainders are rounded down. A lethal
  protected hit can still destroy a building; healing never revives it. Native
  pre-damage maximum-life clamping and simultaneous timer ordering have not
  been compared in a live Warcraft runtime.
- Echoes uses GotA's existing temporary-fighter implementation. Its attacks get
  the reference illusion reduction, but this change does not port full hero
  illusion rules.
- Cumulative permanent damage saturates at maximum HP, since any larger value
  equally prevents restoration. Ordinary regeneration may separately recover
  some HP; the permanent counter is deliberately never reset by that healing.

## Validation

`test_backdoor` covers actual hero hits, timed restoration and strict final-pulse
behavior, wave arrival/departure samples, remembered push damage, invalid wave
units, shared base activation, outer-tower exemption, ancient healing, glyph
protection, dead structures, snapshot restoration and hash changes. Generated
map fixtures also exercise actual ordinary-creep and Echoes attacks against an
ancient. Related combat, siege, denial, event, replay and host tests are run
before committing.
