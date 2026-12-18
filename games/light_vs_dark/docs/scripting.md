# Bassy gameplay commands

Each script controls one player. Commands use the same ownership, resource,
terrain, diplomacy, and queue validators as human orders, and accepted commands
use the same replay path. Existing function names and argument counts remain
valid. Host function names are reserved case-insensitively, so use different
names for variables, arrays, and subroutines.

## Gameplay parity audit

| Human action | Script access |
|---|---|
| Move or attack-move | `moveUnit(id, x, y)`, `attackMove(id, x, y)` |
| Shift-queue movement or combat | `queueMove(id, x, y)`, `queueAttackMove(id, x, y)`, `queueAttack(id, target)` |
| Attack a target | `attackUnit(id, target)` |
| Aim catapult fire | `attackGround(id, x, y)`, `queueAttackGround(id, x, y)` |
| Toggle unit automatic fire | `setHoldFire(id, enabled)`, `unitHoldFire(id)` |
| Toggle unit combat movement | `setHoldPosition(id, enabled)`, `unitHoldPosition(id)` |
| Fire opportunistically during a move | `setFireOnMove(id, enabled)`, `unitFireOnMove(id)` |
| Toggle automatic catapult dodging | `setSelfPreservation(id, enabled)`, `unitSelfPreservation(id)` |
| Toggle automatic Necrolyte casts | `setAutoHeal(id, enabled)`, `unitAutoHeal(id)`, `setAutoRaise(id, enabled)`, `unitAutoRaise(id)` |
| Harvest or deliver carried resources | `harvest(peon, target, isTree)`, `deposit(peon, depot)` |
| Queue harvesting or delivery | `queueHarvest(peon, target, isTree)`, `queueDeposit(peon, depot)` |
| Repair a damaged owned building | `repair(peon, building)`, `queueRepair(peon, building)` |
| Place, resume, or queue construction | `build(peon, kind, x, y)`, `queueBuild(peon, kind, x, y)` |
| Inspect or cancel individual construction plans | `buildQueueCount(peon)`, `buildQueueKind/X/Y/Paid/Ticket/Producer(peon, slot)`, `cancelQueuedBuild(peon, ticket)` |
| Pay for training now or queue it unpaid | `train(building, unitKind)`, `queueTrain(building, unitKind)` |
| Inspect or cancel individual trainees | `trainingCount(building)`, `trainingKind/Ticket/Paid/Deferred(building, slot)`, `trainingTicks(building)`, `cancelTraining(building, ticket)` |
| Repeat deferred training | `setTrainingRepeat(building, enabled)`, `trainingRepeat(building)` |
| Ground, attack-move, gold, or wood rally | `setRally(building, x, y)`, `setAttackRally(building, x, y)`, `clearRally(building)` |
| Pay for research now or queue it unpaid | `research(building, researchKind)`, `queueResearch(building, researchKind)` |
| Inspect or cancel individual research orders | `queuedResearchCount(building)`, `queuedResearchKind/Ticket(building, slot)`, `cancelResearch(building, ticket)` |
| Upgrade a defensive Tower (now or unpaid/ghost) | `upgradeTower(tower, path)`, `queueUpgradeTower(tower, path)`, `canUpgradeTower(tower, path)`, `canQueueUpgradeTower(tower, path)`, `towerUpgradeDeferred(tower)` |
| Cast an unlocked spell | `castSpell(caster, spell, first, second)` |
| Inspect active Poison Clouds | `poisonCloudCount()`, `poisonCloudOwner/X/Y/Radius/TicksLeft/NextTick(slot)` |
| Inspect in-flight splash projectiles (Catapult stones, Cannon shells) | `projectileCount()`, `projectileKind/Owner/X/Y/TargetX/TargetY/TicksLeft/TargetId(slot)` |
| Find corpses for Raise Dead | `obsKind(i) = 5`, `obsRaisable(i)` |
| Curved formation movement, attack formation, or queued formation | `lineStart`, `lineAddUnit`, `lineAddPoint`, `lineMove` |
| Stop or cancel work | `cancel(id)` |
| Concede the match | `surrender()` |
| Find idle workers | `nearestOwnIdle(0, x, y)` |
| Find construction needing a builder | `obsNeedsBuilder(i)` |
| Find a tower position on a narrow approach | `towerSite(builder, focusX, focusY)` |
| Find a friendly fight to reinforce | `alliedCombatTarget(x, y)` |
| Apply local combat tactics | `combatMicro(unitId)` |
| Balance gold assignments | `nearestUnsaturatedMine(maxDistance)`, `nearestUnassignedMine(x, y, maxDistance)`, `obsMineAssignment(i)` |
| Diplomacy and player communication | Existing diplomacy, `sendChat`, and mailbox functions |
| Ping the map for allies | `sendMapPing(x, y)`, `sendTypedMapPing(x, y, kind)`, `mapPingCount()`, `mapPingPlayer/X/Y/Tick/Kind(slot)` |

Selection boxes, control groups, camera movement, menus, settings, and visual
previews are UI conveniences. Scripts work with entity IDs and query their own
orders directly; they do not need to move the human cursor or change selection.

## Surrender

`surrender()` submits the calling player's surrender through the same recorded
command as the human button (fire-and-forget; always returns `0` and lands after
the uniform command delay). It cannot surrender another player. A surrendered player stops
receiving bot decisions. Living units and standing buildings pass together
to the highest-scoring active ally, with ties resolved by seat order.
Alliances already ending are ineligible. Without an ally, the surrendered
seat's forces join the same hostile team as all other abandoned forces.
They share vision, reject all orders and automatically attack active
players. The hostile team cannot win. The game resolves simultaneous
surrenders together at the end of the tick.

`shouldSurrender()` is an optional read-only query returning `0` or `1`. It
requires an active war, no living workers, no paid training queue, no funded
surviving producer, and no armed or upgrading tower. Funds include full refunds
available from unfinished construction. Temporary research, food shortages,
and missing technology do not establish that production is impossible. Any
ally with an economy, production recovery, combat units, or tower defense
prevents concession.

With no recovery path, the query recommends surrender if no combat units
remain. A remnant of at most two combat units also qualifies when at least
eight visible hostile combat units have eight times its remaining health.
Hostile workers and temporary summons do not count toward that overwhelming
army. Hidden forces, research, and resources are never inspected.

The reference `base.bas` requires this condition continuously for 25 simulation
seconds, resets its timer whenever hope returns, and ends its decision after
issuing surrender. Other scripts and human players decide for themselves.

## Corpse observations

Visible organic remains appear after the normal unit, building, and resource
observations with `obsKind(i) = 5`. They use the fallen unit's ID, owner, unit
kind, and tile coordinates. `obsResource(i)` gives the number of simulation
ticks before decay. `obsRaisable(i)` returns 1 when the corpse has finished
dying and its tile has room for a skeleton. Use
`canCast(caster, 0, 0, 0)` to check the Necrolyte's range, mana, and research
before issuing Raise Dead. Corpse observations use current shared vision.

## Orders and queues

All script commands are **fire-and-forget**: they always return `0` (never a
`1`/`0` success flag) and enter a uniform command delay locally (default
**3 ticks**, configurable through `bot_command_delay_ticks` in world config or
`--bot-command-delay-ticks` on the CLI), or the network relay round-trip in
multiplayer, before the simulation validates and
applies them. Never branch on command return values or assume an order took
effect on the same tick; instead observe world state on later ticks (`gold`,
`wood`, `trainingCount`, `buildQueueCount`, `queuedResearchCount`, `obs*`,
`orderFailed`) and throttle duplicate orders while one is in flight.

**Prefer ghost / deferred queuing** (`queueBuild`, `queueTrain`,
`queueResearch`, `queueUpgradeTower`, `setTrainingRepeat`), just like human
players do. Queue building blueprints, units, research, tower upgrades, and
rallies (`setRally` / `setAttackRally`) ahead of time instead of trying to snipe
exact gold on the exact tick, and inspect `buildQueueCount`, `trainingCount`,
`queuedResearchCount`, and `towerUpgradeDeferred` before adding more slots.

A refused command preserves the current order and resources. IDs, kinds,
indices, building positions, and rally tiles require integers. `moveUnit`,
`attackMove`, their queued equivalents, and line points accept fractional tile coordinates;
integers name tile centers. `attackGround` and `queueAttackGround` also accept
fractional coordinates.

Each player has a separate queue for route searches. Up to 10 requests per
player are served each simulation tick, even when every other player has a
backlog. Units can keep following an existing route while a new one is pending.
Moving the destination within the same tile reuses the current route when its
final segment can still reach the adjusted point. A move, attack-move, or
ground rally into a solid footprint looks for a reachable approach. If the
search finds only a partial route, the unit can follow it and wait. The
original destination and queued orders stay in place while the unit waits.

Units faster than a catapult start with Self Preservation enabled. Use
`setSelfPreservation(id, 0)` to disable automatic dodging and
`unitSelfPreservation(id)` to read the setting on an owned unit. A unit on
Hold Position can dodge a visible stone and return to the spot it was holding.
Catapults always report `0` and reject the toggle.

`setHoldFire(id, 1)`
suppresses automatic attacks; `setHoldFire(id, 0)` restores them. Explicit
entity attacks and catapult ground attacks still work while holding fire.
`setHoldPosition(id, 1)` prevents combat chasing and retreating while allowing
attacks within range; `setHoldPosition(id, 0)` restores combat movement.
Both settings persist through direct movement, work orders, and Stop. Read
them with `unitHoldFire(id)` and `unitHoldPosition(id)`, which return `0` or `1`.

`setFireOnMove(id, 1)` lets a ranged unit pause a regular move to fire at an
eligible target, or lets a Rider strike in passing without stopping or changing
its route. Riders also keep moving while pursuing visible troops. Archers and
Riders start with it enabled; all attacks use normal cooldowns. Read it with
`unitFireOnMove(id)`. `setAutoHeal(id, enabled)` and
`setAutoRaise(id, enabled)` control the Necrolyte's automatic spellcasting.
Read them with `unitAutoHeal(id)` and `unitAutoRaise(id)`.
All stance setters take `0` to disable or `1` to enable. Unsupported or
foreign units reject the command and return `0` from the reader.

Allow time for an attack to land or launch before giving a new order. Count
from the start of the attack, after command delay and travel into range.
Workers, Soldiers and Skeletons need 8 ticks, Riders 6, Spiders 5, Archers
and magic projectiles 9, and Catapults 20. Stopping or switching targets
before release discards the attack. Repeating a direct attack on the same
target keeps the current windup. After release, moving preserves both
the projectile and the remaining cooldown.

Catapults have a minimum range of four tiles and maximum range of eight.
Each stone damages a circle 2.4 tiles across, centered on the exact aim point.
Their manual shots may hit friendly units.
Automatic fire checks for owned or allied units in the impact splash area
before release. All exposed units can take stone impact damage regardless of
ownership. A ground attack repeats at the chosen point until replaced or
cancelled; if another order is queued, it proceeds after one shot launches.

Workers attack only when explicitly ordered, including attack-move and queued
orders. They deal 1.5 basic plus 1.5 piercing damage at a range of one tile
every 1.5 seconds. Weapon upgrades do not
increase worker damage. They have 40 HP, the same seven-tile sight as Archers, and armor 0/2/4 from
the first two armor upgrades. Idle and working workers flee when hurt without
losing carried resources; workers following combat orders stand and fight.
They do not automatically seek enemies while working or idle. Empty workers
move at approximately 1.469 tiles/s; carrying either resource lowers their pace
to 1.255. Both rates include LvD's shared 20% movement boost.

`repair` and `queueRepair` target a damaged, completed building owned by the
worker's player. Workers approach its perimeter, then restore up to 8 HP for
1 gold and 1 wood per repair step. They stop when the building is fully repaired,
destroyed, or resources run out. Carried resources are retained; repairs spend
the player's stockpile. Repair steps take one LvD second. The HP/resource rule
comes from [original WC1 repair code reconstructed from the DOS executable](https://github.com/NSArtem/warcraft-i-decompile/blob/main/src/mod_13f60/order_update_repair_reference.c);
the original animation-gated cadence remains unverified. Fleeing uses a legal
route away from the damage source rather than reproducing WC1's random jitter.

Ordinary unit commands replace the current assignment and its pending orders.
The `queue*` variants append to the same FIFO used by Shift-click, with at most
32 pending orders per unit. Appending beyond capacity is refused. A queued
harvesting successor waits until the current worker has deposited its load.

`harvest` and `queueHarvest` take a mine entity ID with `isTree = 0`, or a flat
tree tile index with `isTree = 1`. `deposit` and `queueDeposit` take a depot entity
ID. Town Halls accept gold and wood; Lumber Mills accept wood only. Automatic
deliveries choose the nearest completed, owned depot that accepts the cargo.
When switching resources, workers keep their load through travel and waiting.
Entering `UnitChopping` discards gold. Entering `UnitInMine` discards wood.
Neither credits the stockpile. To save the load, use `deposit` followed by
`queueHarvest`.

Teams start with the original forest on their map. A tree's `obsResource(i)`
shows the last amount your team saw. A tree felled in fog stays on the map
until you or an ally sees the clearing. `nearestTree`, `tilePassable`,
harvest orders and wood rallies use this same information.

Workers carry 100 gold or 100 wood per load. A full tree provides 100 wood.
Mining and depot delivery each take 39 simulation ticks (1.625 seconds)
inside the building. Each of 20 swings gathers 5 wood after 36 ticks, for
720 ticks (30 seconds) per load, excluding travel and waiting for access.
Reissuing harvest on the current tree preserves swing progress. Interrupting
it starts the next swing from zero. These use the shared
[WC1 Fast calibration and its documented limits](research.md#shared-fast-timing).
Each mine admits only one worker at a time. Others wait outside and enter once
the previous miner exits. Gold is reserved only when a worker enters.
Delivery credits cargo
when the worker enters the depot, then the worker emerges after its interior
timer and resumes gathering or a pending order. Hidden workers do not block
movement, provide vision or accept attacks. Destroying their building lets them
exit safely when an adjacent tile is available. There is no additional
unloading delay outside the depot.

Mine locations are public. For a mine (`obsKind(i) = 3`), `obsResource(i)`
starts at the map's initial gold amount. It updates whenever you or an ally
can see any tile of the mine, even between script decisions. In fog it
keeps the last amount you saw.

`nearestMine(x, y)`, `nearestUnassignedMine`, `nearestUnsaturatedMine`,
harvest orders and rally orders all use that same amount. A worker can
head toward a mine that ran dry in fog. It collects nothing on arrival
if the mine is empty.

`nearestUnassignedMine(x, y, maxDistance)` finds the closest nonempty mine
within the given tile distance with no worker from your player assigned, or
returns 0. It counts assignments through delivery and sees direct harvest
orders issued earlier in the same decision. `obsMineAssignment(i)` returns an
owned worker's mine ID in the decision snapshot, or 0 if none.

`nearestUnsaturatedMine(maxDistance)` fills the shortest walking routes
to completed gold depots first. It estimates workers per mine by dividing
the full cycle time by the mine's service time and rounding up. The cycle
includes the unloaded walk, mining, the slower loaded walk, and the depot
visit. The query counts owned workers already assigned for any part of the
cycle and returns 0 when no nearby route has capacity.

`towerSite(builder, focusX, focusY)` searches near the player's completed Hall
for a buildable tower position covering a narrow part of the route toward the
focus. It preserves a lane beside the tower. It returns a flat tile index,
or -1 when no suitable site is available.

`alliedCombatTarget(x, y)` returns a visible enemy involved in a fight with
another allied player. It prefers enemies attacking or pursuing the ally,
then enemies the ally is attacking, with distance to the given tile breaking
ties. It returns 0 when no eligible fight is visible. It uses normal shared
vision and hostility rules.

`combatMicro(unitId)` checks an owned military unit for a short retreat
behind healthier troops when an enemy is targeting it. Otherwise, it looks
for the lowest-health enemy already in weapon range near the next strike.
It always returns `0`; inspect later unit observations to see whether its
delayed retreat or target switch landed. A temporary order can resume its
original attack-move afterward.

`unitFirepower(kind)` estimates base single-target damage per tick against
unarmored targets, with a Soldier worth 100. It accounts for attack cooldown
and miss chance. The bundled bot starts at four Soldier equivalents, then
waits for twice the firepower of the previous wave. A fully assembled army at
the `unitLimit()` cap can still launch if the next target would exceed its
available firepower.

`build(peon, kind, x, y)` pays for a new building immediately and sends the
worker to its ghost. `queueBuild(peon, kind, x, y)` appends an unpaid ghost
even if the player lacks gold or wood. The worker approaches the ghost in
order and starts the foundation once the worker gets a funding turn and
both resources are available.

Each player funds at most one unpaid order per simulation tick. Funding rotates
among the player's Workers and production buildings, and each source keeps its
own queue order. A source waits while traveling or working.
If the next ready order is short of gold or wood, later orders can only spend
resources beyond its cost. Direct construction and training commands spend
available resources as soon as they are accepted.

A plan leaves its footprint walkable. Once the site is paid for, the worker
lays the foundation from beside or inside the clear footprint. The foundation
blocks movement, and the building grants vision at completion. Stopping the
worker clears its plans. Any payment for a discarded plan is refunded in
full before the foundation is laid. To resume an existing foundation, call
`build` with its kind and origin. Resuming is free.

Plans can overlap opponents you have never seen. A remembered building
blocks a new plan until you scout the site again. If you or an ally with
shared vision spots an opponent on a planned footprint, the worker drops
that plan and keeps its remaining orders in sequence.
Each player starts with one completed Town Hall and no Farm. The five opening
workers use five of the ten food supplied by the Town Hall. The starting Hall
does not deduct gold or wood. Each completed Farm adds four food.
Destroying a Farm removes its four food. A finished trainee waits in its
building if the remaining capacity cannot support it. Existing units survive.
Each player can have up to 300 food capacity and 300 living units.
`unitLimit()` returns the living-unit cap.
Players may build multiple Town Halls, including simultaneous construction
sites. Every new Hall must stay outside a circular zone with a five-tile radius
from each gold mine's center. If any Hall footprint tile center is on or inside
that circle, placement is blocked. The red grid, build commands and queued plans
use the same rule. Each completed Hall supplies ten food.

Town Hall, Farm, Barracks, Lumber Mill, Lizard Den, Blacksmith and Sanctum
use the
[WC1 building prices and reference construction values](https://warcraft.wiki.gg/wiki/Warcraft%3A_Orcs_%26_Humans_buildings).
Town Halls use a custom price of 2000 gold and 1200 wood.
On the shared Fast clock, Town Halls and Farms take 20 simulation seconds,
Barracks and Lumber Mills take 30, and Sanctums take 40. LvD doubles the
reference construction duration for the Lizard Den and Blacksmith to 60
seconds each. These durations exclude the builder's travel and interruptions.

The Sanctum trains both Necrolytes and Warlocks and researches their three
spells each. Existing unit IDs remain unchanged: `ClericUnit` is the Necrolyte and
`MageUnit` is the Warlock. The
Tower is purely defensive. Its WC2-style base costs 550 gold / 200 wood,
takes 15 seconds, and has 200 HP and 20 base armor without a weapon. It needs
no technology building. Each completed idle Tower can choose one permanent
upgrade path, `1` Guard or `2` Cannon:

| Path | Upgrade gold / wood | Time | HP | Attack interval / range |
|---|---:|---:|---:|---|
| Guard | 500 / 150 | 30s | 260 | 2s / 6 tiles |
| Cannon | 1000 / 300 | 40s | 320 | 5s / 7 tiles, minimum 2 |

Guard requires a Lumber Mill; Cannon requires a Blacksmith. All tower forms
have 20 base armor, plus completed shield bonuses. Guard has 4 basic and 12
piercing damage; Cannon has 50 basic. Unit attacks use
`max(0, basic - targetArmor) + piercing`. Fractional results round to adjacent
whole HP values with chances weighted by the fraction. For Towers, this
determines the maximum, and the Tower rolls from half that value rounded up
through the maximum. Cannon splash rolls separately against each adjacent
hostile target's armor, then divides damage by three.

Completing Guard adds 60 maximum HP, and completing Cannon adds 120. Both retain
existing damage, and repairs use the upgraded maximum. The path is permanent.
Cancelling an active upgrade keeps the base Tower without refunding its cost.

`towerUpgrade(tower)` returns the completed path, `towerUpgradeTarget(tower)`
the active path, and `towerUpgradeTicks(tower)` the remaining duration. Invalid
or foreign IDs return zero. `towerUpgradeGold(path)`, `towerUpgradeWood(path)`
and `towerUpgradeTime(path)` expose the current content prices and tick count.
Upgrade requests are not queued, and an active upgrade cannot attack or do
other production work. Costs, durability and weapon components follow
[Blizzard's WC2 tower guide](https://classic.battle.net/war2/gs/towers.shtml)
and [combat rules](https://classic.battle.net/war2/basic/combat.shtml).
The 15/30/40-second build/upgrade times and 2/5-second attack intervals are
rounded LvD tuning inspired by the recreation's timing, not verified original
WC2 Fast-setting durations. Adjacent hostile-only splash is an LvD adaptation;
its divisor follows the tower projectile in
[Wargus](https://github.com/Wargus/wargus/blob/master/scripts/missiles.lua).

### Construction plans

When an enemy damages an unfinished building, the worker steps outside.
The assigned worker resumes automatically 60 ticks (2.5 seconds) after the
last damaging hit. Reissuing `build` or switching workers cannot shorten the wait.

`buildQueueCount(peon)` counts a worker's active construction ghost and
later construction plans. The active ghost appears first when present, followed
by pending build orders in execution order. Other kinds of worker orders are
still available through `queuedOrder*`. Slots start at `0`. Read a plan's kind,
origin, payment state, and stable ticket with `buildQueueKind`, `buildQueueX`,
`buildQueueY`, `buildQueuePaid`, and `buildQueueTicket`, each taking the worker
ID and slot. `buildQueuePaid` returns `1` for a paid plan and `0` otherwise.
`buildQueueProducer(peon, slot)` returns the planned producer's ID or `0` if
the plan is missing or does not produce units. The ID stays the same when
the foundation appears and construction finishes.

Use `cancelQueuedBuild(peon, ticket)` to remove a single plan while keeping the
worker's other orders. Tickets are scoped to the calling player and follow
their plans as slots shift.
Paid plans are eligible for a full refund before the foundation is laid.
A producer ghost can also be cancelled with `cancel(building)` using its
producer ID. Once a foundation exists, use its entity ID with that command.
Missing or foreign workers and invalid slots give `0` for counts, payment
states, and tickets, or `-1` for kinds and coordinates.

```basic
ignored = moveUnit(peon, 20, 20)
ignored = queueBuild(peon, 1, 24, 20)
ignored = queueBuild(peon, 3, 28, 20)
ignored = queueHarvest(peon, treeIndex, 1)
' On a later decision, after the orders land:
ticket = buildQueueTicket(peon, 1)
if ticket > 0 then ignored = cancelQueuedBuild(peon, ticket)
```

Do not resubmit this sequence every decision. Keep a script variable recording
that it was issued, or inspect the unit's queue before changing it.

### Training and other production

`train(building, unitKind)` pays gold and wood immediately.
`queueTrain(building, unitKind)` queues an unpaid trainee whose gold and wood
are paid when training begins. You can queue unpaid training and set
Repeat on an unfinished producer or the ID from `buildQueueProducer`. Training
can start once the building is complete. Both commands use a five-slot queue that
includes the active trainee. Paid trainees go ahead of unpaid trainees at the
same producer. `trainingCount(building)`,
`trainingKind(building, slot)`, and `trainingTicks(building)` read the queue and
the current trainee's remaining time. A paid trainee at zero ticks can wait
for food or an open spawn tile. Food is counted when it leaves the producer.
For a zero-based slot,
`trainingPaid(building, slot)` gives its funded state and
`trainingDeferred(building, slot)` gives whether it entered the unpaid queue.
Both return `1` when true and `0` otherwise.

`trainingTicket(building, slot)` returns a positive ticket, or `0` if the
building or slot is unavailable. Use `cancelTraining(building, ticket)` to
remove any trainee and refund its paid costs. Tickets are scoped to the
calling player and follow their trainees as earlier slots clear.

Use `setTrainingRepeat(building, 1)` to add a new unpaid entry to the end of
the queue each time a deferred trainee spawns. This includes
units queued with `queueTrain` and ordinary player clicks or training hotkeys
used before the building is complete. Pass `0` to turn Repeat off.
`trainingRepeat(building)` reports whether Repeat is on.

```basic
ignored = train(barracks, soldierKind)
ignored = queueTrain(barracks, archerKind)
ignored = setTrainingRepeat(barracks, 1)
' On a later decision, after the orders land:
ticket = trainingTicket(barracks, 1)
if ticket > 0 then ignored = cancelTraining(barracks, ticket)
```

`cancel(unit)` stops the unit and clears its pending orders. For buildings,
`cancel(building)` cancels a foundation, active research or tower upgrade, or
the last queued trainee, as applicable. Research and tower upgrades use
`research` and `upgradeTower` on an eligible idle building.

## Resource rallies and research

Use `setRally(building, x, y)` with an owned producer's ID at any stage of
construction. For a blueprint, get the ID from
`buildQueueProducer(peon, slot)`. The destination survives construction and
applies to the first unit trained there. The same ID works with
`rallyKind`, `rallyX`, `rallyY`, and `clearRally`.

Set a town hall's rally to a tile within a gold mine's footprint or to a standing
tree. Newly trained workers start gathering that resource. Wood rallies remember
the original tile and use nearby trees after it is depleted. Clicking cleared
ground replaces the assignment with a move rally. Non-worker units follow an
ordinary movement rally.

At training completion, a unit prefers the nearest free exit toward its current
rally or assigned resource. A full perimeter keeps it queued until an exit opens.
`clearRally(building)` removes the assignment for future spawns. Unassigned units
prefer the edge toward the map center and receive no movement order.

```basic
ignored = setRally(hall, treeIndex mod mapSize, treeIndex \ mapSize)
ignored = train(hall, 0)
ignored = train(hall, 0)
```

Research kinds are `0` Keenflight Arrows, `1` Tempered Edges, `2` Runed Plating,
and `3` Windrunner Training. `research(building, kind)` starts the next tier;
`canResearch(building, kind)` checks availability, and `researchLevel(kind)`
reads this player's completed tier. `obsResearchLevel(index, kind)` and
`unitResearchLevel(unitId, kind)` read the completed tier of an upgrade that
applies to a currently visible unit (including enemies and allies), returning
`0` if the entity is unseen, invalid, or unaffected by that upgrade;
`obsResearchLevel` also reads `Runed Plating` (`2`) on visible non-neutral
buildings.

`queueResearch(building, kind)` adds unpaid work to an owned research building,
including a blueprint or unfinished foundation. Use
`canQueueResearch(building, kind)` to check whether another order can be queued.
Research waits for construction, its turn after earlier work, prerequisites, and
resources before it charges gold and wood. Training Repeat applies only to units.
Use `queuedResearchCount(building)` with the zero-based
`queuedResearchKind(building, slot)` and `queuedResearchTicket(building, slot)`
to inspect pending research, or pass a ticket to `cancelResearch(building, ticket)`
to remove that waiting order.

Spell research kinds `4..9` are Raise Dead, Dark Vision, Flesh Bind, Summon
Spiders, Poison Cloud, and Summon Daemon. Each player can research these spells
independently in any order. Each spell unlocks once per player.

Spell IDs `0..5` have the same order. Use `castSpell(caster, spell, first, second)`
and `canCast(caster, spell, first, second)`. Dark Vision and Poison Cloud use map
tile X/Y for the last two arguments. Flesh Bind uses target unit ID and zero.
Raise Dead, Spiders, and Daemon use zero/zero and act around the caster.

Allow 8 ticks after the game accepts a spell order for the cast to complete,
in addition to the command delay. Flesh Bind is immediate. Moving or stopping
the caster during those 8 ticks cancels the cast without spending mana.
Dark Vision reveals a 5×5 area for the decision tick when the spell completes.
Read `obs*`, `poisonCloud*` and `projectile*` on that tick to inspect the area.

After a Warlock releases Poison Cloud, `canCast` returns `0` for that Warlock's
Poison Cloud for 96 ticks (4 game seconds). Other Warlocks have independent
cooldowns.

### Battlefield Hazards: Poison Clouds and Splash Projectiles

* `poisonCloudCount()` returns the number of active Poison Clouds with at least
  one tile currently visible to the player. Index `0 .. poisonCloudCount() - 1`
  with `poisonCloudOwner(i)`, `poisonCloudX(i)`, `poisonCloudY(i)`,
  `poisonCloudRadius(i)` (currently `1`, covering a 3×3 area),
  `poisonCloudTicksLeft(i)`, and `poisonCloudNextTick(i)`.
* `projectileCount()` returns the number of visible in-flight splash projectiles
  (`SiegeStone = 3` from Catapults/Bombers and `CannonShell = 5` from Cannon
  Towers). Own shots are always visible; enemy shots are visible while either
  their current tile or landing tile is visible. Index `0 .. projectileCount() - 1`
  with `projectileKind(i)`, `projectileOwner(i)`, `projectileX(i)`,
  `projectileY(i)`, `projectileTargetX(i)`, `projectileTargetY(i)`,
  `projectileTicksLeft(i)`, and `projectileTargetId(i)`.
`mana(id)` and `manaMax(id)` read an owned unit's current magic and capacity;
`spellManaCost(spell)` reads its per-cast or per-created-summon cost. For Flesh Bind
(ID 2), it returns the minimum whole-mana charge: 1 mana. Flesh Bind costs 0.3
mana per restored HP, rounded up per cast, and restores up to 25 HP, limited by
missing health and affordable mana. Each caster waits seven ticks between casts.
The target must wait 12 ticks (0.5 seconds) before any caster can heal it again.
It accepts living, wounded owned or allied units in range, including the caster.
Failed casts preserve mana. Casts do not append to a unit queue; Flesh Bind also
preserves existing orders. Manual Raise Dead retains its normal cast-and-stop
behavior. Necrolytes start with Auto Heal and Auto Raise enabled. Both require
their corresponding research and use the same mana rules as manual casts. Auto Heal takes priority when both can spend mana.
Raise Dead charges 70 mana per skeleton and only consumes mature, visible corpses
within six tiles with an available spawn tile and unit slot. It rejects hidden
corpses even when they belong to the caster. Neither automatic spell follows a
target or interrupts orders.

Casters start with 85 of 255 mana and spend five on basic attacks. Necrolytes
regenerate one mana every 20 simulation ticks and Warlocks every 40.
Summons cannot be trained, cost no gold/wood or food, and instead consume casting
mana. Unit kinds `7`, `8`, `9` are Daemon, Skeleton, and Spider.
See [Spellcasting and healing](healing.md) for research costs, casting rules and
timing limits.

## Placement and own-state queries

`tilePassable(x, y)` returns 1 for walkable terrain without a tree, mine,
or known building. It ignores units. Enemy construction in fog stays hidden
even if you explored the ground earlier.

Seeing any tile of a building or foundation reveals its full footprint.
You share sightings with allies. When you lose sight, the footprint stays
blocked, even if the enemy demolishes the building. Seeing any part of the
old site empty or seeing a replacement clears the old footprint.

`tileBuilding(x, y)` returns the known building or mine ID there, or 0
for no known structure. A remembered enemy ID has no live `obsIndexOf`
entry and cannot be targeted until you see the building again. Placement,
`towerSite` and `nearestUnsaturatedMine` use the same building memory.

`canPlace(kind, x, y)` checks the footprint using the player's current view.
`canPlaceFor(peon, kind, x, y)` also allows the assigned worker to stand
inside it. `canQueueBuild(peon, kind, x, y)` checks prerequisites, queue
capacity, and overlap with friendly plans, even if the player is short of resources.
`canBuild(kind)` checks current affordability and technology.
`canTrain(building, unitKind)` checks direct production readiness.
`canQueueTrain(building, unitKind)` checks whether the producer can accept an
unpaid trainee, including a producer ghost or unfinished building.

| Query | Meaning |
|---|---|
| `plannedBuildKind(peon)` | Building kind for an owned worker’s active plan before the foundation appears, or `-1` when it has none |
| `buildQueueCount(peon)` | Number of active ghosts and pending build orders on the worker |
| `buildQueueKind/X/Y/Paid/Ticket/Producer(peon, slot)` | Details of one construction plan, including its cancellation ticket and producer ID |
| `queuedOrderCount(unit)` | Pending FIFO length, excluding the active order |
| `queuedOrderKind(unit, slot)` | Pending action kind; zero-based slot |
| `queuedOrderFirst/Second/Third(unit, slot)` | The action payload described below |
| `queuedOrderX/Y(unit, slot)` | Destination coordinates for point orders, including movement fractions |
| `carriedGold/Wood(unit)` | Current cargo, separated by resource |
| `trainingCount(building)` | Production slots, including active training |
| `trainingKind(building, slot)` | Unit kind in a zero-based production slot |
| `trainingTicket(building, slot)` | Stable cancellation ticket for the selected trainee |
| `trainingPaid(building, slot)` | `1` once the trainee is funded, `0` otherwise |
| `trainingDeferred(building, slot)` | `1` for a trainee originally queued unpaid, `0` otherwise |
| `trainingTicks(building)` | Remaining ticks for the active trainee |
| `trainingRepeat(building)` | The producer's Repeat toggle, `1` on or `0` off |
| `rallyKind(building)` | `0` move, `1` gold, `2` wood; `-1` if unset |
| `rallyX/Y(building)` | Rally tile |
| `researchKind(building)` | Active research category |
| `researchTicks(building)` | Remaining research ticks |
| `queuedResearchCount(building)` | Waiting research entries |
| `queuedResearchKind/Ticket(building, slot)` | Research category and stable cancellation ticket for a zero-based waiting entry |

These queries only expose the caller's entities. Missing, foreign, or invalid
subjects return `0` for counts, ticks, cargo, tickets, and `queuedOrderKind`; kinds,
coordinates, and payload fields otherwise return `-1` when unavailable.
Observation readers (`obs*`) refer to the stable decision snapshot. Own-state
queries describe current applied state. Local commands can be inspected
immediately; network submissions appear after their authoritative relay tick.

| Queued action kind | First | Second | Third |
|---|---|---|---|
| `1` move, `8` attack-move | Destination tile X | Destination tile Y | Unused |
| `2` attack | Target entity ID | Unused | Unused |
| `3` harvest | Mine ID or tree tile index | `0` mine, `1` tree | Unused |
| `4` build | Building kind | Origin X | Origin Y |
| `11` deposit | Depot ID | Unused | Unused |
| `14` repair | Building ID | Unused | Unused |
| `19` attack ground | Tile X | Tile Y | Unused |

Use `queuedOrderX/Y` for movement coordinates to preserve fractional offsets.
The integer payload fields are useful when inspecting other command kinds.

## Allied map pings

`sendMapPing(x, y)` sends a plain ping. `sendTypedMapPing(x, y, kind)` uses the
same map coordinates and allied audience as the human ping wheel. Both return
`1` when accepted or submitted.

| Kind | Ping |
| --- | --- |
| `0` | Plain |
| `1` | Attack |
| `2` | Defend |
| `3` | Warning |
| `4` | Fall Back |
| `5` | Heart |
| `6` | Broken Heart |

Use `mapPingCount()` and `mapPingPlayer(slot)`, `mapPingX(slot)`,
`mapPingY(slot)`, `mapPingTick(slot)`, and `mapPingKind(slot)` to read the pings
visible to the calling player. Indices start at `0`, and the field readers
return `-1` for invalid slots. The list is fixed from the first read through
the end of that decision and includes pings that are still visible on the map.

## Line formations

`lineStart()` clears the script's staged group and stroke. `lineAddUnit(id)` adds
an eligible owned unit, and `lineAddPoint(x, y)` adds a stroke point. Staging is
bounded to `unitLimit()` units and 2,048 points. `lineMove(attack, append)` plans
with the same row layout and reachable destinations as human right-drag, then
submits ordinary movement commands. Short lines gain more rows so the whole
group fits.

`lineMove` always returns `0` and submits delayed unit commands. Use `attack = 1` for an
attack formation and `append = 1` to queue it. Workers also use attack-move
in an attack formation. It consumes the staged gesture, including on refusal;
start a new gesture before issuing another formation. The staging functions
return `1` on success and `0` on refusal. An invalid or excess stroke point
discards the gesture. Staging does not issue gameplay orders.

Planning costs 100,000 host work units, plus 400 per staged unit and one per map
tile. All eligible units must receive a planned destination before commands are
submitted; individual commands can still be refused, for example by full queues.

```basic
accepted = lineStart()
accepted = lineAddUnit(firstSoldier)
accepted = lineAddUnit(secondSoldier)
accepted = lineAddPoint(20, 20)
accepted = lineAddPoint(24, 21)
ignored = lineMove(1, 1)
```
