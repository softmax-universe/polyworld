# Attack-move siege and ranged retaliation vision

Catapults fire at range **4–8**. Each stone hits a circle **2.4 tiles in diameter**
centered on its exact landing point. An exposed unit of any owner can take
damage if its center is on or inside the circle. A hostile building can take
damage where the circle touches its footprint. Direct hits use basic damage
reduced by armor. Splash deals 63 piercing damage.

Attack Ground aims at the visible terrain, bridge deck, or water surface under
the cursor. At release, a faint red circle marks the damage area and a dot
marks its center. The stone trails flame and embers in flight. On impact,
flames flare briefly around the circle’s edge.

Automatic shots require a splash area clear of owned or allied units, checked
again at release. A friendly that enters after release can still be hit.
**Self Preservation** starts on. An exposed unit in the splash area can
sidestep a visible stone from either side if it has enough time and room to
escape. It aims 20% beyond the blast radius to leave room for crowd pressure.
If time or obstacles limit the dodge, it takes the safest reachable spot
outside the blast. Its current order and queue resume after the dodge. A unit on Hold
Position returns to its original spot once it is safe. Catapults are too slow
to use Self Preservation and continue their orders through incoming shots.
**Hold Fire** disables automatic shots but keeps explicit entity attacks and
**Attack Ground** available. Ground targeting can hit empty terrain and bypasses
the friendly-unit precaution; minimum range always applies. Stop cancels the
active target while preserving the Hold Fire setting.
Manual ground impacts reveal the firing location to hostile players whose units
or buildings are hit, using the normal retaliation-vision timer.

Hold Fire and Attack Ground use authoritative replay actions 20 and 19,
respectively. Ground orders retain exact tile offsets and support the unit FIFO.
A queued successor advances after one ground shot launches.

- Automatic acquisition considers visible hostile units and buildings. Attack-move prefers low-health units already in range, then prioritizes military units and Towers over workers and other buildings. Catapults exclude targets inside their minimum range or with friendly units in the splash area.
- Bomber is the display name of `CatapultUnit`. Maximum range remains 8 and sight remains 10. Combat stops in firing range and resumes the original attack-move destination after destruction.
- An actual ranged shot (`rangeTiles > 1`) or Tower shot reveals its firing location to the target owner. Misses also reveal; acquisition, chase and cooldown alone do not. Melee attacks do not reveal.
- `World.rangedReveals` is authoritative, hashed, snapshot-copied state. Each `(sourceId, recipient)` has the last shot origin, full source footprint and an absolute `expiresTick`. Repeated shots replace that entry and refresh it to `world.tick + RangedRevealTicks` (48 ticks / two seconds). Expiration occurs exactly at that tick.
- The source footprint plus a two-tile king-distance border (`RangedRevealRadius`) is currently visible through ordinary `visible`, `unitVisible` and `buildingVisible`. This small local flash patch bypasses occlusion. It shares with the recipient's current vision allies, not unrelated players; alliance changes take effect while the flash remains live. Exploration survives expiration but current sight does not. The patch stays at the shot position, rather than tracking a moving attacker.
- Rendering must use those normal visibility predicates; it must not mutate the world or maintain its own reveal timer. Projectile/effect rendering is a separate integration responsibility.

## Native evidence

`test_wc1_combat.nim` covers friendly splash, automatic safety before release,
minimum range, ground-target approach movement and hostile-victim reveal.
`test_catapult_commands.nim` covers validation, Hold Fire persistence, exact aim,
queued successors, state cloning and BASIC commands.

`test_catapult_network.nim` uses two human control queues and an in-process
relay. Both peers agree through 360 ticks, and both serialized tapes replay
every hash from the same explicit combat fixture. The test does not claim that
custom fixture entities are serialized into ordinary action-only tapes.

`test_attack_input.nim` and `test_worker_commands_ui.nim` exercise real native
input callbacks and HUD buttons. Shortcut, order-marker, tooltip and range tests
cover the remaining presentation helpers. Run focused simulation tests from the
repository root with `nim c -r -d:headless`; graphical callback tests need the
native backend.
