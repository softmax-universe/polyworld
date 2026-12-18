# Neutral healing and mana sustain — gameplay 190

Update: [gameplay 192](gota-reborn-unit-mana.md) adds siphoning and current/max
mana queries for the four ported neutral resource profiles.

Thicket Keeper now supports its group with a targeted autocast heal and a
friendly mana-regeneration aura. The latter also replenishes the two existing
neutral area casters when they are nearby. This ports the two abilities on the
reference small-camp healer without adding a hero or item.

## Authority

Source: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The archive checksum was verified. Fresh script, ability binary, UnitAbilities,
UnitBalance, UnitWeapons, AbilityData and Neutral/HumanAbilityStrings extracts
were byte-compared against the local research copies. Fresh ability bytes
match the audited binary parse: Anh1 has no overrides; A2AF overrides apply
only at level four. Both flattened ability rows declare one level. No raw
reference files or assets are committed.

The normal small-pool routine XTO creates `nftb,nftb,nfsh` for EO (Player 12).
UnitAbilities `nfsh` carries `Anh1,A2AF` and enables `auto=Anh1`. Its active
mana fields are `mana0=500`, `manaN=500`, `regenMana=.75`; stale `realM=300`
is not used. Its upgrade list is empty.

| Rule | Source | Port |
|---|---|---|
| Targeted heal | Anh1 / Anhe DataA1 | 15 HP, renamed Verdant Mend |
| Cost | Anh1 Cost1 | 5 mana |
| Cooldown | Anh1 Cool1 | 0.5 seconds, starting on release |
| Target range | Anh1 Rng1 | 350 reference units |
| Allowed targets | Anh1 targs1 | Friendly wounded organic non-ancient actors, including self |
| Cast point / backswing | nfsh UnitWeapons | 0.5 / 0.5 seconds |
| Initial / max mana | nfsh UnitBalance | 500 / 500 |
| Base mana regeneration | nfsh regenMana | 0.75 mana/sec |
| Mana aura | A2AF / AHab DataA1, Area1 | +2 mana/sec in a 900-unit radius, including self |

Active ability strings corroborate the heal's friendly/non-mechanical targeting
and the aura's +2 mana regeneration. Research tooltips and higher-rank rows do
not replace the normal one-level creature data.

## Behavior

Healing is available in resting and fighting camp states. It chooses the
eligible in-range neutral actor with the greatest absolute health deficit,
including fractional injury; lifetime ID breaks ties independently of storage
order. Casters also release in lifetime-ID order, so unit-storage permutations
cannot decide which healer spends mana when one heal fills a shared patient.
The target is retained during windup. Death, invalidation, restored full
health or moving out of range cancels release without a cost or cooldown.
A valid release spends mana, records healing and starts cooldown/recovery.
The existing stun/silence/hex/forced-movement interruption rules also apply.
A returning caster does not initiate a heal.

Healing caps at maximum HP. A fractional deficit at displayed full health can
still be healed; overshooting the cap clears the damage remainder. Eligible
friends are ordinary neutral camp actors, not heroes or player-owned lane
units. Bosses are ancient; wards and mechanical actors are excluded.

The mana aura uses neutral ownership rather than navigation-side Team.
Duplicate sources take the maximum bonus, not a sum. It remains active while
the caster is silenced, expires on the next aura sample after source loss or
range exit, and adds to authored base regeneration before fractional cadence
rounding. Mana restores only up to the supported caster's maximum. For example,
Thicket Keeper gains 2.75 mana/sec with its own aura, while nearby Horn Colossus
and Bramble Crusher gain 2 mana/sec from it. Only the three currently ported
caster resource profiles are restored; other neutral mana pools and mana-drain
interoperability remain separate work.

Selection already shows caster mana and the renamed cast status. Its cast and
release use an own green range halo; this is presentation of single-target
reach, not an area heal or an imported reference effect.

## Adapters and limits

The map delegates autocast target selection and scheduling to the engine.
Greatest-injury selection, in-range admission without seeking a distant patient,
and release revalidation are explicit GotA policies. The existing cast framework
uses the authored unit cast point and backswing; native Anhe special scheduling
and automatic backswing cancellation remain unverified. Thus a 0.5-second
cooldown is not a claim of two completed heals per second. Durations round up
once to the 30 ms simulation tick.

The current shared spell eligibility excludes spell-immune and untargetable
patients. Native beneficial-heal exceptions for these engine states remain
unresolved; the port does not claim those edge cases are reproduced. Native
aura linger/sampling phase is also unresolved; the mana aura uses the same
sampled presence adapter as the other neutral auras. Other active spells,
neutral XP and ancient camps remain separate work.

Healing target IDs and mana-aura values are included through the existing
canonical object hashes and snapshots. Gameplay increases to 190; container
format stays 9.

## Validation

The new suite checks amount, cost, cooldown, cast/recovery timing, patient
selection, self-healing, fractional caps, ineligible targets, full-health
admission, out-of-range release cancellation, interruption, storage-order ties,
mana regeneration and caps, duplicate/radius behavior, dead-source removal,
events and snapshot/hash replay. Generated camp tests verify initial mana.
Related neutral, combat, replay/host and hero checks plus a native build cover
shared behavior and presentation.
