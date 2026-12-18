# Unit mana targeting and siphoning — gameplay 192

Aether Leech now targets supported mana-bearing neutral actors as well as
heroes. Previously the new neutral casters had real mana pools, but the siphon's
validation and channel resolved heroes only; the existing objectMana query
also reported zero for every neutral. This connects the resource and targeting
systems without adding a hero or item.

## Source authority

Source: `tmp/dota-6.78c/DotA v6.78c.w3x`, SHA-256
`ecff987f7df6cbb3c5b1cc82c8eab32b3f96ac2e95b86789d02e6b5fbdd7b087`.
The checksum was verified. Fresh script, ability binary, AbilityData,
UnitAbilities, UnitBalance and HumanAbilityStrings extracts were byte-compared
with local research copies. Fresh ability bytes match the audited binary
parse; A02N has no overrides. No archive, raw exports or source assets are
committed.

A02N is the native AHdr object used by the existing Hexcaster port. Every rank
allows `air,enemies,ground,notself,organic`, rather than a hero-only target
category. Its transfer behavior is inherited from the engine, not a recovered
JASS transfer loop. The existing [Hexcaster analysis](gota-reborn-hexcaster.md)
remains the authority trace for interpreting the drain fields.

| Field | Map value / unchanged interpretation |
|---|---|
| Rng1–4 / Area1–4 | 850-unit admission / 1200-unit tether |
| Dur / HeroDur | Four seconds |
| Cost1–4 | 10 mana |
| Cool1–4 | 20 / 15 / 10 / 5 seconds |
| DataB / DataE | 5 / 10 / 15 / 30 per transfer |
| DataC | 0.25-second interval, sixteen pulses |
| DataH / DataI | Existing adapter: one extra maximum-mana pool and 3 mana/sec excess decay |

The four ported neutral resource profiles are Horn Colossus (ncnk, 200),
Bramble Crusher (nfpu, 300), Thicket Keeper (nfsh, 500), and Briar Overseer
(nsth, 600). These use their previously audited active mana0/manaN fields,
not stale realM columns. Other neutral pools remain outside this migration.

## Behavior and observations

Capacity and current mana can be read by lifetime ID through unitMaxMana and
unitMana. Siphon admission uses capacity rather than current contents: a unit
with an empty supported pool can still be channelled, including to intercept
new regeneration. Mechanical siege actors and wards are not eligible; enemy
and ordinary immunity/visibility rules still apply. A unit's navigation-side
Team does not make a neutral friendly to that player's hero.

The channel resolves the retained identity as either a hero or a footman and
transfers the correct live resource field. Each pulse removes exactly what the
caster receives, capped by available mana and room below twice the caster's
normal maximum. The neutral pool cannot become negative. This does not raise
normal maximum mana, and normal restoration/excess decay behavior is unchanged.
Target death/removal, immunity or tether break and the existing caster/order
interruptions end the channel. Invalid windups spend nothing. Draining a
neutral below its spell cost prevents or cancels its pending release through
the same resource checks as ordinary spending.

Both script-visible and direct spell-target object views now contain current
and normal maximum mana. The existing objectMana(index) query therefore works
on neutrals. A new objectMaxMana(index) query exposes capacity, so BASIC policies
can distinguish a depleted supported caster from a unit without a ported pool.
These use the existing visible/frozen object view; no hidden-unit resource query
is added to policies. Unknown indices return zero. Object views read their already located
actor directly rather than performing another linear identity search per row.

Own cyan particles flow from the live target to the caster during the channel,
for both hero and neutral targets. Cancelled/resolved channels stop the stream.
No reference art or new ability name is imported.

## Scope and inherited adapters

Only resource profiles already ported to GotA are supported. Unmigrated neutral
mana pools, summoned/illusion mana and native illusion destruction remain work
for later ports. Ethereal drain amplification, exact native excess-cap/decay,
initial pulse ordering and visibility-update behavior retain the unresolved
status described in the original hero analysis. This change preserves the
existing quarter-second integer adapter instead of claiming new engine parity.
An empty pool does not by itself terminate the four-second channel in this
adapter. Existing camp proximity/guard rules are unchanged; native mana-only
aggro ordering is not newly reproduced.

NPC resource changes already participate in canonical hashes. Unit-category transfers
and resource queries change gameplay/policy behavior, so gameplay
version increases to 192. Replay container format remains 9.

## Validation

The dedicated suite checks real casts on all four neutral profiles, all ranks'
quarter-second pulses and full totals, no-pool/mechanical/immunity rejection,
empty-pool admission, death/removal/interruption, exact tether boundaries,
receiving-cap conservation, depletion and denied neutral spell releases,
windup invalidation, actual BASIC mana/current-capacity queries, paired events,
regeneration intercepted by a live channel, and snapshot/hash repeatability.
Existing hero-only siphon regressions remain active. Related neutral, combat,
event, observation, host/replay and hero suites plus a native build cover shared
paths and channel presentation.
