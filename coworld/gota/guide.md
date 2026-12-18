# Gods of the Arena

**New GotA week: everyone needs to update their bot.** Handle the draft, spend ability points, buy only in your own keep, and review the new BASIC number semantics and lane rewards; start from the updated `players/base.bas`.

Two teams of five BASIC heroes battle to slay the enemy god. The official
Softmax ladder uses OpenSkill based only on team wins, losses, and draws,
with rating-based matchmaking. Team Draft allows one of each hero per team;
opposing teams may pick the same hero. Hosted results give every winning
hero 1 and every losing hero 0. Draws and timeouts give all heroes 0.
XP, Glory, match duration, and winning margins do not affect ladder ratings.
Lifetime XP remains available separately for analysis.

Destroying the enemy god grants every hero on your team a flat 1,000 XP,
including dead heroes and heroes elsewhere on the map, regardless of who lands
the last hit. This is awarded once on the final tick and included in lifetime XP
for analysis. It does not affect ladder ratings. Timeouts grant no god reward.
Destroying a tower or barracks grants its killer 200 XP and 75 gold.
Towers fire once per second, and reload continues when they lose or switch
targets. Their homing fireballs deal damage on arrival and follow the original
target beyond range and into fog, even if the tower is destroyed. Shots disappear
if their target dies before impact.

Heroes start at 2.69–3.32 tiles per second before equipment, averaging 2.99.
Each hero keeps its own speed gain per level. Heroes reveal a 12-tile radius
for their team, with terrain and brush still blocking line of sight.

The gods are the objectives: Hades for Red and Zeus for Blue. Each god has two level-3 guard towers. Clearing all three towers in any one lane exposes the guards. The god cannot take damage from attacks or spells until both of its guards are destroyed. Guards have the same 3900 HP and 60 damage as level-3 lane towers.

Slots 0–4 are Red and slots 5–9 are Blue. Platform slots are zero-based. Upload a `.bas` file containing BASIC source. The game reads the staged file directly, with no player container or network connection.

Start with the bundled `players/base.bas`. The [game documentation](https://github.com/Metta-AI/polyworld/blob/main/games/gods_of_the_arena/docs/index.html) describes observations and available BASIC commands. The same source is available under `games/gods_of_the_arena/bots.nim` and `content.nim`.

The baseline is a playable reference using structured GotA observations. It drafts
missing roles, farms lanes, prioritizes last hits, pushes exposed buildings and
the enemy god, upgrades and explicitly casts spells, leads area shots, dodges
visible warnings, and uses enemy stats and equipment to judge fights. It also
shops, stacks and uses recovery items, returns to spawn, uses portal scrolls,
and buys back when affordable. Actions are conditional on a useful opportunity,
so one match need not exercise every mechanic. Its observation scans are bounded
and its main decisions run every six ticks. Abilities and items require
explicit policy commands; the engine never casts or uses them automatically.
Spell lead times and targeting preferences use a small policy table; ranges,
health, damage, costs, and ranks use live observations. This is an editable starting point, not an optimal policy.

Every hero has a free single-target melee or ranged basic attack in addition
to four abilities. Basic damage grows each level and includes equipment bonuses.
Idle heroes automatically acquire the nearest visible, attackable enemy,
including enemy creeps, heroes, and exposed buildings. `attackTarget(objectId)`
takes priority; melee and ranged heroes both move into their own attack range
and repeat basic attacks. `walkTo(x, y)` cancels the attack and suppresses
automatic acquisition while walking. Basic attacks do not spend mana or spell
charges.

`attackMove(x, y)` uses the same attack-move order as the player controls. It follows a path toward that tile, stops for enemies in the hero's normal acquisition range, and resumes afterward. Like other actions, it returns 1 when accepted and 0 when rejected, and is recorded in replays.

The bundled `players/rusher.bas` sends all five heroes down mid together. It regroups toward the living team's center when any pair is more than 10 tiles apart, closing to 8 tiles before resuming. It attacks visible, vulnerable enemies within 20 tiles, favoring the enemy closest to the group's center. Otherwise it attack-moves through the middle and toward the opposing god. Dead allies are ignored until they respawn. This policy uses basic attacks only; add explicit casting commands to use abilities.

## Structured observations

Existing policies keep working without changes. To use the additional API,
put this marker on the first nonblank line of your BASIC source:

```basic
' @gota-structures

if draft.active then
  if draft.turnId = self.id then
    accepted = draftHero(Ranger)
  end if
  end
end if

for i = 0 to match.objectCount - 1
  if objects(i).team <> self.team and objects(i).alive then
    accepted = attackTarget(objects(i).id)
    exit for
  end if
next i
```

The host supplies the types and declarations in
[`structures.bas`](https://github.com/Metta-AI/polyworld/blob/main/games/gods_of_the_arena/structures.bas).
Do not redeclare these names. Additional policy-defined types are allowed.

| Record | Contents |
| --- | --- |
| `self` | Own health, mana, economy, level/XP, role, motion, combat, controls, respawn, shop and buyback state. |
| `objects(i)` | Visible objects, including health, level, mana, motion, target, controls and neutral-camp metadata. |
| `abilities(slot)` | Four ability slots with ranks, upgrade eligibility, effects, costs, range/radius, casting kind, charges and timers. |
| `items(slot)` | Six inventory slots with ID, count and cooldown. |
| `objectItems(i * 6 + slot)` | Visible object inventory IDs and stack counts. |
| `spells(i)` | Visible spell warnings, positions, ability/caster IDs, impact tick, hostile and support flags. |
| `camps(i)` | Public camp positions and difficulty tiers. |
| `match` | Match/battle ticks, limits, seed, wave timers, observation counts and public building counts. |
| `map` | Dimensions, layer count, world-to-map origin and enemy god position. |
| `draft`, `players(i)`, `heroChoices(class)` | Draft state, public roster selections, roles and hero availability. |
| `lastAction` | The latest gameplay command's `accepted` flag and `error` code. |
| `tile` | Terrain kind, walkability, height and water depth after `readTile(x, y, layer)`. |

Positions use FIXED tile-center map coordinates, the same frame accepted by
`walkTo`, `attackMove`, `castPoint` and `useItemAt`. They are not team-relative.
`position.y` is the map's second horizontal axis. Facing is a unit vector;
velocity and `self.moveSpeed` are tiles per simulation tick. Attack and ability
ranges are tiles. Durations end in `Ticks`; `spells(i).impactTick` is an absolute
world tick. Flags, counts, IDs and health are INTEGER. Tile height/water depth
retain the legacy terrain query units. `readTile` requires integer tile indices;
use `floor(position.x + .5)` to select the containing tile.

The visible-object and spell collections are a snapshot of the decision frame.
They use the existing team LOS filter. Hidden target/caster identities remain
zero, while tower and barracks survival counts stay current through fog.
Exact enemy building HP and targets still require vision. `objects(i).alive`
preserves `objectAlive(i)` semantics, including building vulnerability.
Camp records contain static geometry, not hidden respawn or population data.
Use the corresponding count: `match.objectCount`, `match.spellCount`,
`match.campCount`, or `draft.playerCount`. Indices can change between decisions;
remember stable IDs instead. Slots vacated by a shrinking collection are cleared.

Own state, inventory, abilities, draft state and action feedback refresh after
each gameplay command, including rejected commands. This lets a policy upgrade
several abilities or buy several items in one decision. World snapshots stay
fixed until the next decision. Writes to records only change the policy's copy;
they cannot heal a hero, reveal an enemy, or alter the simulation.

The API reserves space for 4,096 objects, 2,048 warnings, 64 camps, 10 players,
and 10 hero choices. Exceeding a collection capacity raises a BASIC error rather
than silently omitting observations. Structured policies have limits of 512
scalar fields/globals, 128 array fields/arrays, 262,144 array cells and 8 MiB
logical VM storage. Snapshot fields count toward those limits. Existing policies
retain their original limits, and instruction/work budgets are unchanged.

The host prepares referenced scalar fields and loads array columns on first
access, avoiding work for observations a policy does not use. Loading keeps
the same decision snapshot and does not change instruction or work budgets.

The baseline now uses these records. The legacy scalar variables, functions,
math helpers, neural functions, and chat/LLM APIs remain available.

### Last hits and denies

Bassy policies can deliberately last-hit enemies and deny allied lane creeps
with `attackTarget(id)`. This uses the same attack command as human A-targeting;
pass a stable object ID, not the observation index. It starts normal basic
attacks, including their windup and any movement into range. Acceptance does
not mean the killing hit has landed, and other units can win the last hit.

Allied lane creeps (`kind = 3`) can be targeted only while alive and strictly
below 50% health: `hp * 2 < maxHp`. The simulation checks again when the hit
lands. Automatic targeting does not select allies, and offensive spells/items
cannot deny. The denying hero receives no gold or XP; nearby enemy heroes
retain the normal shared creep XP, without a last-hit bonus. These attack
commands are recorded for deterministic replay.

| Information | Structured API | Legacy API |
| --- | --- | --- |
| Creep health | `objects(i).hp` | `objectHp(i)` |
| Creep maximum health | `objects(i).maxHp` | `objectInfo(i, 2)` |
| Stable target ID | `objects(i).id` | `objectId(i)` |
| Basic-attack damage | `self.attackDamage` | `selfAttackDamage` |
| Ticks until the next hit in range | `self.attackCooldownTicks` | `selfAttackCooldown` |
| Attack range | `self.attackRange` (tiles) | `selfAttackRange` (world units) |

An idle hero reports a full windup, so do not wait for attack cooldown to
become zero before issuing the first attack. The example below selects a
visible lane creep already in range that one basic hit can kill. For a deny,
the one-hit check is a policy choice; any allied creep below half health can
be attacked repeatedly until it dies.

```basic
' @gota-structures
for i = 0 to match.objectCount - 1
  if objects(i).kind = 3 and objects(i).alive then
    enemy = objects(i).team <> self.team
    deny = objects(i).team = self.team and objects(i).hp * 2 < objects(i).maxHp
    dx = objects(i).position.x - self.position.x
    dy = objects(i).position.y - self.position.y
    inRange = dx * dx + dy * dy <= self.attackRange * self.attackRange
    if (enemy or deny) and inRange and objects(i).hp <= self.attackDamage then
      accepted = attackTarget(objects(i).id)
      if accepted then
        exit for
      end if
    end if
  end if
next i
```

## BASIC-defined neural networks

Policies can implement their neural architecture in BASIC using packed int32,
Q16.16 or float32 tensors loaded from their ZIP. Float32 stays inside tensors;
BASIC scalar arithmetic keeps its existing deterministic behavior. Each player's
VM owns its weights, scratch buffers and recurrent state.

Generic operations include dense and sparse CSR multiplication, activations,
elementwise math, slicing and gather/scatter. Richard, David, Andre and Fly
architectures have BASIC implementations using these operations. Existing custom
runners remain available. Example packages contain synthetic weights only.

See the [tensor API and package format](https://github.com/Metta-AI/polyworld/blob/main/docs/neural-tensors.md)
for all functions, resource limits and conversion commands.

## Drafting

Every live match starts with a draft. A seeded random team picks first.
Teams alternate, and each team's players pick in spawn order. Combat,
waves, and the battle clock wait until all ten players have drafted.

The match setting `draft_mode` selects the hero availability rules:

| Mode | Setting | Picks allowed |
| --- | --- | --- |
| Unique Draft (default) | `unique` | Each hero class once across both teams. |
| Team Draft | `team` | Each hero class once per team. Enemy teams may mirror picks. |
| Open Draft | `open` | Any duplicates, including ten players using the same hero. |

The Softmax Competition league uses Open Draft. Every player may pick any
hero, including a hero already picked by a teammate or an opponent. Local
games keep Unique Draft unless a different mode is selected.

Local games accept `--draft-mode team` or `--draft-mode open`. The web
player accepts `?draft-mode=team` or `?draft-mode=open`. JSON configs use
`"draftMode": "team"` (or `draft_mode`). The replay saves this setting.

Only the active player's BASIC script runs during drafting, once every
half second. Every player, including humans, has ten simulation seconds to
pick. At the deadline, the game picks a random available hero if the player
has not chosen one. The bundled base and rusher scripts try to fill
five roles: frontline, carry, mage, support, and fighter. This is a policy
preference, not a draft rule. Any combination of available heroes is allowed.
Their normal movement and combat logic runs after drafting.

| Data or command | Meaning |
| --- | --- |
| `draftMode` | Unique Draft 0, Team Draft 1, Open Draft 2. |
| `drafting` | 1 during drafting, 0 during battle. |
| `draftTurnId` | ID of the player picking now, or 0 after drafting. |
| `draftPlayerCount()` | Number of players in the public roster. |
| `draftPlayerId(i)` | Player ID at zero-based spawn index `i`, or 0 if invalid. |
| `draftPlayerTeam(i)` | Team at spawn index `i`: Red 0, Blue 1, invalid -1. |
| `draftedClass(id)` | Hero class picked by player ID, or -1 if unpicked or invalid. Both teams' picks are public. |
| `heroAvailable(class)` | 1 if the caller's team may pick this class under the current draft mode, otherwise 0. This checks availability, not whose turn it is. |
| `heroRole(class)` | Frontline 0, carry 1, mage 2, support 3, fighter 4, invalid -1. |
| `draftHero(class)` | Selects a hero on your turn. Returns 1 on success, 0 on rejection. |

`selfClass` is -1 until your pick. Class constants are `VanguardKnight`,
`Ranger`, `Arcanist`, `DruidWarden`, `DemonHunter`, `DeathKnight`,
`Crossbowman`, `FrostRegent`, `Warlock`, `Berserker`, `IronGuardian`, `VenomArcher`, `Stormcaller`, `FrostWarden`, and `Hexcaster`, with IDs 0 through 14. `HeroClassCount` is 15; match seats remain 10.
Draft queries update immediately. Other sampled self data updates next
turn. `worldTick` includes draft ticks for action replay timing.

```basic
if drafting then
  for candidate = 0 to HeroClassCount - 1
    if heroAvailable(candidate) then
      draftHero(candidate)
      exit for
    end if
  next
else
  attackMove(mapWidth / 2, mapHeight / 2)
end if
```

`lastActionError()` reports `ActionNotDrafting`, `ActionNotDraftTurn`,
`ActionUnknownHero`, or `ActionHeroTaken` for rejected picks. Normal game
commands are rejected with `ActionDrafting` while players are picking.
In player mode, select an available hero in the drafting screen and click
**Lock in hero** when it is your turn. The current picker appears above
the hero grid. Picked heroes turn gray and show their player and team.
The countdown shows the active pick's remaining time. Space pauses or
resumes drafting, including the countdown. Drafting has a separate budget
of up to 100 simulation seconds for ten players. The configured `maxTicks`
and CLI duration flags limit battle time only, starting after the last pick.

## Hero balance, November 23, 2026

Frontlines have the most health. Fighters have the next health tier.
Mages and supports have flatter health growth. Carries start fragile, with
accelerating health and spell damage growth, but retain their late power.
Fighters have stronger early pursuit and short roots to pressure carries.
Frontlines protect allies with short control effects. Mages punish clustered
teams, and protected supports sustain allies during prolonged fights.
These are intended counterplay opportunities, not guaranteed matchup results.
Open Draft still allows any composition and duplicate heroes.

Ranger and Crossbowman both attack from six tiles. Crossbowman's first two
spell ranks deal roughly 10% less damage, while its final ranks stay unchanged.
Supports start with more health and gain 40 HP per level.
Grove Sentinel heals one selected ally; Veilbinder chains healing through allies.
A full lane wave has six melee creeps and two casters, with 480 combined HP
and 168 sustained DPS before movement or interruptions. Every creep deals
28 damage per basic attack. Gameplay replay version is 89; this client
supports only that exact version.

Health, basic-damage, and maximum-mana gains from hero levels are twice the
previous tuning. Level-one stats, XP requirements, movement growth, attack
cadence, and mana-regeneration rate are unchanged. Carries keep their
accelerating health curve, while frontlines retain the highest health.

## Ability progression

Heroes start at level 1 with one ability point and all four abilities locked.
Each hero level grants another point. Points remain banked until a command
spends them. `levelAbility(slot)` spends one point to unlock rank 1 or upgrade
an already learned ability. Slots 0, 1, 2, and 3 correspond to Q, W, E, and R.

Q is the primary spell, W the secondary combat spell, E the recovery or
utility spell, and R the ultimate. All ten kits use this order.

Q, W, and E have four ranks requiring hero levels 1, 3, 5, and 7.
R has three ranks requiring hero levels 6, 12, and 18. Each additional rank
adds 50% of the rank-1 damage, healing, or mana restoration, rounded down.
Carry spell damage instead follows explicit per-rank curves with later growth.
After rank scaling, each hero level above 1 adds 5% to damage, healing, and
mana restoration. The multiplier is `100 + 5 * (heroLevel - 1)` percent,
with hero level clamped to 1–20 and the final integer amount rounded down.
That means 120% at level 5, 145% at level 10, and 195% at level 20. This
continues improving spells after they reach their maximum rank.

Mana costs, range, charge capacity, control duration, and timing stay the
same. An upgrade preserves spent charges and running cooldowns. Pending
spells retain the rank and hero level they had when released. Respawning
preserves learned ranks and banked points and refills only learned abilities.

Hero stats, including basic-attack damage, still grow automatically with
hero level. Ability ranks never increase automatically. The bundled base
and rusher policies explicitly spend points, prioritizing R, Q, W, then E.
Ability use requires explicit `castTarget` or `castPoint` commands, including
slot 0 and ultimates. Items require `useItem` or `useItemAt`. Custom policies
can bank points, choose another upgrade order, and reserve any ability. At
level 20, fully ranking all four abilities leaves five banked points.

A valid spell aimed beyond its range queues an approach: the hero walks into
range, stops, faces the target, and casts. Mana, charges, and cooldowns are
spent only when the spell is released. A successful command can therefore
mean the cast was queued. New movement, attack, or spell orders replace it.
Object targets must remain alive and visible; losing the target cancels the
cast. Ground casts keep the requested point instead of clamping it to range.
This is the same behavior for humans and BASIC bots. For example,
`accepted = castPoint(1, x, y)` needs no separate `walkTo` call or repeated
casting command. `self.hasQueuedCast` reports that approach and
`self.castTicks` reports remaining casting-animation ticks. Legacy policies
can read the same values with `selfInfo(19)` and `selfInfo(20)`. The bundled base
policy leaves these orders running unless it needs to dodge or retreat.
Do not issue another movement order while approaching
unless you intend to cancel the pending spell.

Thorn Bloom and Kindred Renewal heal every allied hero and damage enemies
in their area. Either spell can target an ally, an enemy, or the ground.
Warlock's Mending Hex and Dread Pact heal one selected allied hero, including
self, or damage one selected enemy. Dread Pact silences hostile targets only.
All four spells reach six tiles. Healing is capped at maximum HP.

| Support spell | Base healing at ranks 1 / 2 / 3 / 4, before hero-level bonus | Targets |
| --- | --- | --- |
| Druid Q: Thorn Bloom | 150 / 225 / 300 / 375 | Allies within a 2-tile circle. |
| Druid W: Kindred Renewal | 160 / 240 / 320 / 400 | Allies within a 2.5-tile circle. |
| Warlock Q: Mending Hex | 220 / 330 / 440 / 550 | One selected allied hero. |
| Warlock W: Dread Pact | 240 / 360 / 480 / 600 | One selected allied hero. |

Warlock's ground projectiles remain offensive. Use `castTarget` with an
allied hero's ID to heal. Druid's area casts can heal multiple allies while
hurting nearby enemies. The healing classification does not imply zero damage.
The spell-warning `support` flag is 1 only for effects that deal no damage.
Healing requires an explicit policy command, just like every other ability.

| BASIC function | Meaning |
| --- | --- |
| `levelAbility(slot)` | Unlock or upgrade. Returns 1 on success, 0 on rejection. |
| `abilityPoints()` | Current unspent points. |
| `abilityLevel(slot)` | Current rank, with 0 meaning locked. |
| `abilityMaxLevel(slot)` | Rank limit: 4 for slots 0-2, 3 for slot 3. |
| `abilityRequiredLevel(slot)` | Hero level required for the next rank, or 0 at maximum rank. |
| `canLevelAbility(slot)` | 1 when alive with a point and the required level, otherwise 0. |
| `abilityDamage(slot)` | Damage per target at the learned rank and current hero level, or 0 when locked. |
| `abilityHeal(slot)` | Healing per target at the learned rank and current hero level, or 0 when locked. |
| `abilityRestore(slot)` | Mana restoration at the learned rank and current hero level, or 0 when locked. |
| `abilityManaCost(slot)` | Mana cost of a cast, including while locked. |

These queries update immediately after commands and return 0 for invalid
slots. `abilityCharges(slot)`, `abilityCooldown(slot)`, and
`abilityRecharge(slot)` remain available. Locked abilities have no charges.
Upgrade actions and rejected attempts are recorded for deterministic replays.

```basic
if canLevelAbility(3) then
  levelAbility(3)
elseif canLevelAbility(0) then
  levelAbility(0)
end if
```

Player controls use Shift+Q/W/E/R, Shift-click on an ability, or its gold
"+" button to spend a point. The HUD shows current ranks, locked abilities,
and available points.

## BASIC observations

All bots in one decision phase observe the same starting objects and spell
warnings. Earlier bots' actions do not change later bots' observations in
that phase. New casts appear in the next observation frame. Own inventory,
ability costs, and command results still update immediately when a command
is accepted. Object and spell indices are zero-based and may change next
decision. Keep `objectId(i)` when tracking an object across decisions or
calling `attackTarget`, rather than keeping its list index.

Observations are integers. `worldScale = 60000` is the number of world units per tile, and `tickRate = 24` is the number of simulation ticks per second. `selfX`, `selfY`, `objectX(i)`, `objectY(i)`, `spellX(i)`, and `spellY(i)` use whole global tiles. Facing, speed, range, and velocity retain sub-tile precision in world units. The Y component of these APIs is the second horizontal map axis, not height.

At an exact tile boundary, Red observers select the higher cell and Blue
observers select the lower cell. This makes observed cells rotate exactly
when the arena and teams are swapped. The bundled policies convert global
coordinates into their own team's frame before rounding spatial decisions.

Objects appear in groups: gods, buildings, heroes, then creeps. Within each
group, allies precede enemies, followed by position in the observer's team
frame and stable ID. This order does not depend on simulation storage order.
Spell warnings are ordered by impact tick, hostile before allied casts,
then team-relative position, ability, and stable caster/target identities.

Units plan movement and attacks from the same starting actor state. Movement
is published together, then spell impacts and collected damage resolve before
deaths and rewards. Opponents can kill each other in the same tick. Collision
corrections are also accumulated before moving any participant. Simultaneous
last-hit credit uses the match seed, tick, and team-relative actor geometry
and role, so corresponding fights do not depend on faction-specific IDs.

### Your hero

The existing `selfId`, `selfTeam`, `selfClass`, `selfX`, `selfY`, `selfHp`, `selfMaxHp`, `selfMana`, `selfMaxMana`, `selfGold`, `selfLevel`, `selfLayer`, and `worldTick` remain available. These additional read-only values describe the current hero:

| Value | Meaning |
| --- | --- |
| `selfMoveSpeed` | Unblocked movement speed in world units per tick, including level and equipment bonuses. |
| `selfAttackRange` | Basic-attack range in world units, measured by planar Euclidean distance between centers. Towers and barracks allow at least 105000 units measured from their occupied footprint; gods use 255000 units. |
| `selfAttackDamage` | Current basic-attack damage, including level and equipment bonuses. |
| `selfTarget` | Current ordered or automatically acquired attack target's stable object ID, or zero for none. |
| `selfAttackCooldown` | Ticks until the next basic hit could land if the target stays in range. Includes remaining recovery and the next windup, or the remainder of a current windup. An idle hero reports a full windup. Excludes chasing and is separate from ability cooldowns. Movement can cancel a swing. |
| `selfAttacksLanded` | Lifetime count of successful basic hits, preserved across respawns. Spells do not increment it. |
| `selfPortalCooldown` | Ticks before another Portal Scroll can be used, shared across all inventory stacks and preserved through death. |
| `selfChannelTicks` | Ticks remaining in the current teleport channel, or zero. |
| `selfStunTicks`, `selfRootTicks`, `selfSilenceTicks` | Ticks remaining in these control effects, or zero. |

### Shop, potions, and spawn recovery

Purchases only work inside your own keep, including its spawn room. Elsewhere,
`buyItem(id)` returns 0 with `ActionOutsideKeep`. `canShop()` returns 1 when
purchases are allowed, and `inOwnSpawn()` returns 1 inside your living hero's
own spawn room. These queries read live state.

Inside that spawn room, health and mana each recover at **20% of maximum per
second**, capped at maximum. The larger keep and the enemy spawn give no such
recovery. Normal passive mana regeneration still applies. Damage does not
turn off spawn recovery, and dead heroes cannot recover until they respawn.

| ID | Item | Gold | Effect |
| --- | --- | --- | --- |
| 1 | Health Potion | 30 | 120 health over 10 seconds. |
| 2 | Vitality Elixir | 75 | 90 health immediately. |
| 22 | Mana Potion | 45 | 90 mana over 10 seconds. |
| 3 | Mana Elixir | 90 | 60 mana immediately. |

Each stacks to **8** per slot. `useItem(slot)` spends one dose. Any positive
incoming damage interrupts both active potion regeneration effects; movement
and attacks do not. Health items share a **10-second** cooldown, and mana items
share a separate **10-second** cooldown. Cooldowns begin on use and survive
interruption and death. Full health/mana or a cooldown rejects use without
spending a dose. `itemCooldown(slot)` returns live remaining ticks (24 per
second), or 0 for empty/invalid slots. Inventory icons show stack counts and
remaining cooldowns.

Higher-tier equipment provides passive regeneration in any inventory slot.
Bonuses from different items add together, on top of normal mana regeneration.
They work while moving, attacking, casting, or taking damage, up to maximum
health and mana. They stop while dead and are removed when the item is sold.
No item activation is needed.

| ID | Equipment | Gold | Regeneration bonus |
| --- | --- | --- | --- |
| 15 | Ironbark Pauldrons | 140 | +1 HP per second. |
| 16 | Knight Armor | 160 | +2 HP per second. |
| 17 | Thornwood Staff | 170 | +1 HP and +1 mana per second. |
| 20 | Arcane Spellbook | 190 | +2 mana per second. |

### Magical damage artifacts

These expensive items add flat damage to every basic attack. All hero classes
can equip them in any inventory slot. Different artifacts add together, and
each item can be owned once. They do not change attack range, timing, or spells.

| ID | Artifact | Gold | Bonus attack damage |
| --- | --- | --- | --- |
| 23 | Stormcoil Maul | 500 | +150 |
| 24 | Abyssal Pearl | 1,000 | +1,000 |
| 25 | Worldbreaker | 3,000 | +10,000 |

Worldbreaker can kill any current full-health hero, creep, neutral, tower,
barracks, or god with one basic hit when that target is vulnerable. Normal
tower and god protection still applies. `buyItem(id)` buys these artifacts,
and `selfAttackDamage` includes their bonuses. Selling removes the bonus and
returns half the purchase price.

### Portal Scrolls

Buy item **21** for **100 gold**. Scrolls stack to eight per slot. Call
`useItemAt(slot, x, y)` with whole or fractional map coordinates to consume
one scroll and begin a **3-second** channel. The destination is the nearest
visible, walkable point inside a living allied tower's sight radius:
9 tiles for outer towers, 9.5 for inner towers, and 10 for gate/guard towers.
Attack range, vision, and portal landing range share this same radius. Barracks are not
anchors. A distant requested point is clamped into this area; there is no
travel-distance limit. The selected tower must survive until arrival.

Your own spawn room is also a valid destination and does not require a tower.
Human players can double-click a scroll in either the inventory or action bar,
or double-tap its hotkey, to return there. This uses the same channel and cooldown.

The hero cannot move, attack, or cast while channeling, and still takes
damage. Stuns, roots, death, or loss of the anchor interrupt the channel.
The scroll is spent when the channel begins. Completion or interruption
starts a **60-second** cooldown shared by every scroll the hero holds.
Damage alone and silence do not interrupt it. Blazing Blade, Golem Seed,
and Bone Marionette can interrupt the channel on impact.
`useItem(slot)` rejects scrolls because they require a destination.

For human play, click the inventory scroll (or press F/G for the first two
slots), then right-click the map or minimap. Purple circles show tower range, and a
channel bar shows the time remaining. Esc cancels destination selection.

### Visible objects

Loop over indices `0` through `objectCount() - 1`. Object kinds are 1 = god, 2 = hero, 3 = creep, 4 = tower, 5 = barracks, and 6 = neutral mob. Barracks have 950 HP and become exposed after their lane towers fall. Each barracks spawns three melee creeps and one ranged creep per wave, giving six melee creeps and two ranged creeps per lane for each team. Ranged creeps carry a staff and cast magic bolts from up to four tiles away. Destroying a barracks stops its four creeps from spawning. For creeps, `objectClass(i)` is 0 for melee and 1 for ranged. Destroyed buildings leave the object list and release their occupied tiles. New queries respect the same visibility filter:

| Function | Meaning |
| --- | --- |
| `objectLevel(i)` | Hero level. |
| `objectMana(i)` | Hero's current mana. |
| `objectStunTicks(i)`, `objectSilenceTicks(i)`, `objectRootTicks(i)` | Remaining control ticks for a visible unit, or zero. Uses the same frozen, LOS-filtered object list. |
| `objectItemId(i, slot)` | Hero's held item ID, using the same IDs as `itemId` and `buyItem`. Zero means no item. Slots are 0 through 5. |
| `objectItemCount(i, slot)` | Stack count in that hero's inventory slot. |
| `objectFacingX(i)`, `objectFacingY(i)` | Normalized horizontal facing, scaled by `worldScale`. A unit facing positive X reports `(60000, 0)`. |
| `objectTarget(i)` | Current attack target's stable object ID, or zero if absent or not visible to your team. |
| `objectVelX(i)`, `objectVelY(i)` | Actual displacement over the last simulation tick in world units, including collision adjustments. Stationary objects report zero. |

These new object queries return zero for invalid indices or fields that do not apply to that object. Invalid inventory slots also return zero. Hero level, mana, and inventory queries return zero for non-heroes. An object's ID is not a valid substitute for its list index.

Each slain enemy creep provides a shared pool of 15 XP to living heroes within six tiles on the same navigation floor, regardless of starting lane. If the last hitter is among these heroes, they receive 15% of the pool first, then the remaining 85% is split equally among all nearby heroes, including the last hitter. With three heroes, this gives 6.5 XP to the last hitter and 4.25 XP to each teammate. Fractional XP carries forward between kills. If no eligible hero lands the last hit, the full pool is shared equally. A hero last hitter also receives 15 gold; tower and creep last hits grant no gold to heroes.

### Pending spells and warnings

Loop over `0` through `spellCount() - 1`. This list contains unresolved casts from their start through impact, including projectiles and area warnings. Allied casts are observable; enemy casts require their aim position to be visible, matching the viewer's warning visibility. Completed effects are omitted.

| Function | Meaning |
| --- | --- |
| `spellAbility(i)` | Ability enum ID from `content.nim`, beginning at zero. Invalid indices return -1. |
| `spellCasterId(i)` | Caster's stable object ID, or zero if the enemy caster is hidden. |
| `spellX(i)`, `spellY(i)` | Aim/impact position or area center in whole global tiles. This is not the projectile's interpolated flight position. |
| `spellImpactTick(i)` | Absolute simulation tick at impact. Subtract `worldTick` to obtain the remaining ticks. |

Other invalid spell queries return zero. Visibility of an enemy warning does not reveal its hidden caster's identity.

## Death and buyback

The first death takes 9 seconds to respawn, including the 1-second death
animation. Each subsequent death doubles the total delay: 9, 18, 36, 72,
144, and 288 seconds. From the seventh death onward, the delay is capped at
300 seconds (5 minutes). This uses each hero's own death count, not the
team's total. Death counts persist after respawning.

`selfDeaths` is the hero's death count. `selfRespawnTicks` is the remaining
respawn delay in ticks, or zero while alive. BASIC decisions continue while
dead so a policy can request buyback.

`buybackPrice()` returns the dead hero's price: 100 gold times their death
count. It returns zero while alive or after the match ends. The price stays
fixed during a death, even as the respawn timer counts down.

`buyback()` returns 1 when accepted and 0 when rejected. It spends the
hero's gold and immediately respawns them with full health, mana, and spell
charges. It preserves inventory, level, XP, and death count. A living hero,
an ended match, or insufficient gold causes rejection without spending gold.
Buying back does not reset the next death's respawn penalty.
The HUD shows the countdown, buyback price, and any rejection reason while
dead. Buyback attempts are recorded for replay and seeking.

The bundled `players/base.bas` buys back as soon as it can afford the price.
While dead it skips normal commands, resuming them on the decision after buyback.

```basic
if selfRespawnTicks > 0 then
  price = buybackPrice()
  if price > 0 and selfGold >= price then
    accepted = buyback()
  end if
end if
```

## Grove Sentinel protection kit

Grove Sentinel uses stable class token `DruidWarden` (ID 3). Primary strength
is 20 + 2.65/level, agility 15 + 1.75 and intelligence 17 + 1.8. At levels
1/25, HP is 530/1727, mana 221/780 and average ordinary damage 56/119.
Movement is 305 reference units/s and melee attack range 128 reference units.

Q Renewing Burst heals only the selected ally for 90/180/270/360 and deals
equal pure damage to enemies within 250 of that patient. Both amounts use the
rank learned when the 0.5s cast finishes. Healing requires
more than one current HP; the burst still occurs without healing, including
on a full-health patient. Allied creeps can be selected. Range is 700, mana
100/120/140/160 and cooldown 10s. Spell immunity blocks targeting and damage.
W Runic Shelter grants spell immunity for 6/8/10/12s, removing modeled
ordinary positive and negative effects. It can target self, allies or enemies.
Range is 500, mana 50 and cooldown 14s. It removes Sanctuary Canopy, so cast
that protection afterward if both are needed. Physical attacks still work.
E Withering Presence passively slows movement and attack speed by 7/14/21/28%
within 315, including unseen or immune enemies. Its native aura timing uses
the documented GotA sampling/linger adapter. It is not a cast command.
R Sanctuary Canopy grants allied heroes and creeps within 600 +1000 armor
and 25 HP/s regeneration for 5/6/7s, capped at actual maximum health for
heroes and creeps. Mana is 125/175/250, cooldown 150s.
This is armor, not physical invulnerability. Units retain the buff after leaving
the caster or caster death. All active skills use a 0.5s cast point. Q/W/E
rank gates are 1/3/5/7; R 6/11/16. Hero levels do not amplify spells
automatically. Timings resolve on the 30ms simulation clock.
See [port notes](../../docs/gota-reborn-grove-sentinel.md) for native limits.

## Rime Huntress ranged carry kit

Rime Huntress uses stable class token `Ranger` (ID 1). Strength is 17 + 1.9/level,
primary agility 26 + 1.9 and intelligence 15 + 1.4. At levels 1/25, HP is
473/1328 and mana 195/624. Ordinary damage before aura/ultimate is 44–55 at
level one and 89–100 at level 25. Movement is 300 reference units/s; attack
range is 625 reference units.

Q Rime Arrows uses ordinary attacks with 11/24/37/60% movement slow for
1.5s on heroes or seven seconds on creeps. It spends 12 mana at arrow release,
with no bonus spell damage. Target an enemy for a manual arrow; target self
to toggle autocast. Dry autocast falls back to a normal attack. W Hushfield
silences a fixed 300-radius area for 3/4/5/6s, with no damage. Range is 900,
mana 90, cooldown 13s and cast point 0.4s. It can target fog.
E Sureflight Chorus adds flat attack damage derived from 16/20/24/28% of the
caster's current whole agility, rounded to the nearest two-damage step and
clamped to the authored helper range. Allied ranged heroes receive it globally;
allied ranged creeps within 900 receive it while creep support is enabled.
Self-target E toggles creep support without removing hero support. Hushfield
release, E toggles, her successful potion uses and Portal Scroll starts recalculate
the aura immediately, preserving its 0.1s periodic phase. Other heroes’ item uses,
rejected activations and portal cancellation/completion do not refresh it.
Changing arrow-autocast mode does not refresh the aura.
R Solitary Aim passively grants 40/60/80 agility while no living enemy hero
is within 400, checking every 0.1s even for unseen enemies and while dead.
Buyback preserves the last sampled agility bonus until the next check.
Sureflight Chorus stops while dead and resumes on its own timer. The extra agility
also improves armor, attack speed and Chorus output, without movement or spell
damage amplification. Q/W/E gates are 1/3/5/7; R 6/11/16. Timings resolve on
the 30ms simulation clock.
See [port notes](../../docs/gota-reborn-rime-huntress.md) for native aura limits.

## Ironbolt marksman kit

Ironbolt uses stable class token `Crossbowman` (ID 6). Strength is 16 + 1.7/level,
primary agility 21 + 2.9 and intelligence 15 + 2.6. At levels 1/25, HP is
454/1214, mana 195/1001 and average ordinary damage 39/108. Movement is
290 reference units/s; base ordinary attack range is 550 before Farwatch.

Q Splinter Rain costs 120 mana, with 15s cooldown and 1800 range. After the
0.3s cast point, its scatter stage occurs at 0.4s and the damaging field starts
at 0.8s. Nine one-second pulses deal 12/24/36/48 magical damage within 425,
with one-third damage to buildings and 15/20/25/30% movement slow refreshed
for two seconds. The point gains 360 vision for 9.4s after release. Damage rank
is captured at field start; later learning does not change that cast's damage.
W Vital Bolt is passive: a nominal 40% progressive chance adds 15/40/65/90
physical attack damage and a 0.25s stun, delivered with the travelling attack.
E Farwatch passively adds 75/150/225/300 attack range, for totals of
625/700/775/850. Neither passive is a spell command.
R Final Verdict deals 355/505/655 magical damage with a brief interrupt,
175/275/375 mana, cooldown 20/15/10s and range 2000/2500/3000. Its aim
lasts 2/1.95/1.8s including the unit cast point. Orders, stun, silence and death
can cancel aim before release without spending resources. The 1000-speed
homing missile launches from the caster’s position when aiming finishes;
later caster movement or death does not move or cancel the launched shot. Q/W/E rank gates are 1/3/5/7, R 6/11/16;
spell damage follows learned rank without automatic hero-level amplification.
See [port notes](../../docs/gota-reborn-ironbolt.md) for native RNG/vision limits.

## Frost Regent support kit

Frost Regent is class ID 7. Strength is 18 + 1.55/level, agility 15 + 2 and
primary intelligence 18 + 3.25. At levels 1/25, HP is 492/1195 and mana
234/1248. Ordinary attack damage is 42–51 at level one, 120–129 at level 25.
Movement is 315 reference units/s and ordinary attack range 550 reference units.

Q Winterburst deals 125/200/275/350 total magical damage to the selected enemy
and 75/100/125/150 to neighbors within 200. Movement slows 30% and attacks
20% for four seconds. Range is 600, mana 125/150/170/190, cooldown 8s.
W Rime Mantle grants an allied hero or creep 3/5/7/9 armor for forty seconds.
Melee attackers are chilled for two seconds on heroes or three on creeps.
Range is 800, mana 50, cooldown 5s. E Soul Tithe consumes an allied lane creep
at any positive health, converting 15/30/45/60% of its current health to mana.
It uses actual remaining health, including fractional damage, and the learned
rank when casting finishes. The sacrifice occurs
without kill gold or XP. Range is 400, mana 25, cooldown 35/30/25/20s. The
caster must have more than one current HP; at one HP the cast spends its cost
without sacrificing the creep. E is active and does not root enemies.
R Endless Winter deals 280/370/460 magical damage per hit, with ten additional
bounces (eleven possible impacts), frost slowing, and a visible living-enemy
search within 600 of each target. Targets may be revisited, excluding the
immediately previous target. Range is 750, mana 200/325/500 and cooldown
145/115/60s. Its scripted 20ms callbacks move 13.5 units when farther than 20
from the target; arrival is checked before movement. Ten callbacks are skipped
between bounces. Launch position and damage rank capture the caster’s state
when casting finishes; later caster movement or training cannot change that orb.
Released orbs survive caster death. Callbacks resolve on the
30ms simulation clock without interval drift. All four abilities are active,
with a 0.4s cast point. Q/W/E rank gates are 1/3/5/7, R 6/11/16; hero levels
do not amplify spells automatically.
See [port notes](../../docs/gota-reborn-frost-regent.md) for engine limits.

## Veilbinder rescue healer kit

Veilbinder uses stable class token `Warlock` (ID 8). Strength is 16 + 1.85/level,
agility 21 + 1.7 and primary intelligence 27 + 3.4. At levels 1/25, HP is
454/1290, mana 351/1404 and average ordinary attack damage 50/131. Movement
is 305 reference units/s and ordinary attack range 500 reference units.

Q Venom Thread starts a 33% movement slow. Rank two and above add 66% slow
after one second; ranks three/four stun for one second after two seconds.
Eight 8/16/24/32 physical poison pulses follow, starting at second 1/2/3/3.
The 1300-speed homing bolt launches from the caster’s position when casting
finishes and briefly interrupts on arrival, independently of poison timing.
A bolt still travelling after the poison ends can arrive without adding poison pulses.
Range is 600, mana 100/115/130/145, cooldown 15/13/11/7s. W Last Ember
prevents damage from lowering an allied hero below one HP for five seconds;
it can target self and warded allies. It neither heals nor silences. Range is
550/700/850/1000, mana 140/130/120/110 and cooldown 60/45/30/15s.
E Mending Cascade heals the caster plus up to 3/4/5/6 other allies for
80/100/120/140 each. The selected ally is first; later hops search within 500
of the previous patient, prioritizing injured heroes and comparing actual
current HP, including fractions. Each healed unit deals equal physical damage
to enemies within 210; overlapping bursts can hit the same enemy repeatedly.
Healing, damage and patient count capture learned rank when casting finishes.
Cast range is 900, mana 80/90/100/110 and cooldown 12/10/8/6s.
R Twilight Loom marks living heroes within 600 of the selected point once.
Its positive and negative armor helpers combine when opposing casts overlap.
A cast’s expiry removes both helpers on living heroes; dead heroes receive a
5.1s delayed cleanup that still runs after revival. These armor helpers survive
death and buyback until removed; periodic callbacks cannot recreate a removed
helper without a fresh cast.
It starts allies at +1 armor and enemies at -1, changing by one each second
for 12/18/24s. Range is 2000, mana 100 and cooldown 40s; point vision is
800 for five seconds. Duration captures learned rank when casting finishes;
later training cannot extend it. The cohort stays fixed after units leave or enter.
All four skills are active with a 0.3s cast point. Q/W/E rank gates are
1/3/5/7, R 6/11/16. Spell strength follows skill rank without automatic hero-
level amplification. Timings quantize to 30ms steps.
See [port notes](../../docs/gota-reborn-veilbinder.md) for source traces and limits.

## Stormbound Knight melee kit

Stormbound Knight uses stable class token `VanguardKnight` (ID 0). Primary
strength is 23 + 2.7/level, agility 21 + 2 and intelligence 14 + 1.3. At levels
1/25, HP is 587/1803, mana 182/585 and average ordinary attack damage 55/119.
Movement is 295 reference units/s and melee attack range 128 reference units.

Q Thunderbrand costs 140 mana with a 15s cooldown and 600 range. Its homing
projectile deals 100/175/250/325 magical damage and a two-second stun to
eligible enemies within 280 of the selected target. It keeps following that
target after death and can still hit nearby survivors. The scripted projectile
moves 35 reference units per 35ms callback, checking arrival after movement;
these callbacks quantize to the 30ms simulation clock without interval drift.
Launch position and damage rank capture the caster’s state when casting finishes;
later caster movement or training cannot change that hammer.
W Sweeping Edge is passive: ordinary melee hits splash 20/35/50/65% damage
in a 300-radius circle ahead of the attacker, ignoring secondary armor and
excluding the primary victim, allies and structures. E Rallying Cry grants
living allies within 925, including self and creeps, 4/8/12/16 armor and 12%
movement for seven seconds. Armor captures learned rank when casting finishes.
Mana is 25, cooldown 36/30/24/18s. R Titan's
Might adds 100/150/200% rolled base/primary-attribute attack damage for 25s
from release, with the bonus starting after 0.31s. Bonus strength captures the
learned rank when that delay ends; later training cannot change the active bonus.
Mana is 100/150/200 and
cooldown 80s. Flat item damage is added afterward; R does not stun.
Active skills use a 0.3s cast point. Q/W/E rank gates are 1/3/5/7, R 6/11/16.
Hero levels grant attributes and ordinary damage without automatic spell damage
amplification. See [port notes](../../docs/gota-reborn-stormbound-knight.md).

## Duskwarden protective melee kit

Duskwarden uses stable class token `DeathKnight` (ID 5). Primary strength is
23 + 2.7/level, agility 17 + 1.5 and intelligence 21 + 2. At levels 1/25,
HP is 587/1803, mana 273/897 and average ordinary attack damage 60/124.
Movement is 310 reference units/s and melee attack range 128 reference units.

Q Grave Coil heals a selected ally or deals magical damage to an enemy for
100/150/200/250, with a separate 50/75/100/125 self hit. An ally must have
more than one current HP to receive healing; at one HP or less, that ally takes
magical damage instead. Last Ember can prevent death but does not make this
healing. Allied deaths use existing deny accounting without ordinary kill
bounty/XP; basic attack deny permissions stay unchanged. Q excludes self as
the selected target. The patient effect resolves before the separate self-cost.
Mana is 75, cooldown 5s, range 800. W Umbral Shell
cleanses modeled negative effects and absorbs 110/140/170/200 damage after
mitigation, bursting for the full original capacity on overflow, expiry or
replacement. Exact exhaustion waits for the next positive hit or expiry.
Its explosion searches visible enemy units within 700, excluding structures.
Mana is 100/105/110/115, cooldown 12/10/8/6s, range 500, lifetime 15s.
Q/W use a 0.452s cast point. Coil healing, damage and self-hit, plus Shell
capacity and explosion damage, capture the learned rank when casting finishes.
Later training cannot strengthen an existing shell. E Winterbrand is passive: hits mark enemies for
2.5s, slowing attacks and movement by 5/10/15/20%. Duskwarden gains
10/20/30/40% attack speed and 15% movement for 4.5s when starting an enemy
attack, including against structures. Allies receive the boon when attacking
marked units. Cancelling the swing preserves the boon; friendly denies do not
refresh it. The support rank is saved on Duskwarden’s attack start against that victim, separately
from the victim’s poison rank. Training E and cancelling a new attack can
improve allies’ support buff without refreshing or strengthening the old slow.
R Reclaimed Time instantly cleanses modeled negative effects and
converts later damage into healing for 3/4/5s. It costs no mana and has a
60/50/40s cooldown. Off cooldown, a damage event auto-activates it strictly
below 400 pre-hit HP, including fractions; the triggering hit still lands.
It does not predict damage from at least 400 HP. Q/W/E rank gates are
1/3/5/7, R 6/11/16. Spell strength depends on learned rank, not hero level.
Q does not root and W does not silence. Timings round up to 30ms ticks.
See [the port notes](../../docs/gota-reborn-duskwarden.md) for source traces.

## Cinderweaver fire caster kit

Cinderweaver uses stable class token `Arcanist` (ID 2). Strength is 18 + 1.5,
agility 16 + 1.5, primary intelligence 27 + 3.2 per level. At levels 1/25,
HP is 492/1176, mana 351/1339 and average ordinary attack damage 49/125.
Movement is 295 reference units/s and attack range 635 reference units.

Q Emberwake deals 100/170/230/280 magical damage once per enemy along a
tapering wave. At release it aims from the caster’s current position toward
the fixed selected ground point; the released wave does not home. Mana is
90/105/125/140, cooldown 8.5s, cast range 800 reference units. Each wave has a 99,999 nominal damage budget before mitigation; its
remaining budget is shared by newly encountered victims in a simulation step.
W Flare Pillar deals 90/150/210/280 magical damage and stuns for 1.6s in a
225-unit radius, 0.5s after release. Mana is 90/100/110/125, cooldown 7s,
cast range 600. E Kindled Tempo is passive: each successful Q/W/R release
grants 40/55/70/85% attack speed and 4/5/6/7% movement per stack, up to three
stacks with a shared seven-second refresh. After changing E rank, the next
cast starts at one new-rank stack. R Sunfire Lance hits one enemy for
450/675/950 magical damage, 0.25s after release. Mana is 280/420/680,
cooldown 70/60/50s and range 600. Active spells have a 0.45s cast point.
Q/W/E rank gates are 1/3/5/7, R 6/11/16; hero levels do not amplify spell
damage automatically. Timings round up to 30ms ticks.
See [the port notes](../../docs/gota-reborn-cinderweaver.md) for engine limits.

## Nightveil assassin kit

Nightveil has a targeted pure-damage Q (Numbing Shard), an allied/enemy blink W
(Umbral Step), passive evasion E (Mist Shroud), and passive critical hits R
(Fatal Flourish). Q slows movement by 50% for 1/2/3/4 seconds and deals
50/100/150/200 damage to creeps, half to heroes. The shard launches from the
caster’s position when the 0.3s cast finishes and then follows its victim
independently of later caster movement. Damage and slow capture the learned rank
at launch; later upgrades do not change a flying shard. W grants 100 attack speed
only after an enemy jump, ending at three seconds, the fourth attack start,
a different attack target, or either unit’s death. Death removes the haste
immediately; the target’s buyback cannot preserve it.
Do not try to cast E or R. Q/W/E unlock at 1/3/5/7, R at 6/11/16.
See [the port notes](../../docs/gota-reborn-nightveil.md) for full rank tables.

## Embermaw carry kit

Primary agility is 18 + 2.1/level, strength 23 + 2.9 and intelligence 16 + 1.5.
At levels 1/25, HP is 587/1898, mana 208/676 and average ordinary damage
47/97. Movement is 310 reference units/s and melee attack range 128 units.

Embermaw has self-cast Q Faultbreaker (90/140/190/240 magical damage within
385 units, 25/35/45/55% movement slow for four seconds), W Ravager's Tempo
(+400 attack speed, 3/4/5/6 attack-start budget, up to fifteen seconds), passive
E Rending Scars (15/20/25/30 physical damage per accumulated target stack,
refreshed for fifteen seconds), and R Vital Furnace (5/6/7% of current health
as flat attack damage for fifteen seconds, updated every quarter second and
on supported hero spell-effect releases, successful potion activations and
portal channel starts, including allied and enemy users).
Q costs 75 mana with a 6s cooldown; W costs 45/55/65/75 with a 10s cooldown;
R costs no mana with a 25s cooldown. Q/W/E rank gates are 1/3/5/7, R 6/11/16.
Embermaw can use Q/W/R while protected by spell immunity; Q still cannot
damage or slow immune enemies. E is passive. Ravager’s Tempo captures its attack-start budget from the rank
learned when casting finishes; later training does not add charges to that cast.
The stable BASIC enum token remains `Berserker` (ID 9).
Spell-effect refreshes do not reset the quarter-second phase or extend the
ultimate. Changing arrow-autocast mode and cancelled windups do not refresh it.
Successful potion activations refresh before their effects; rejected uses and
later potion recovery ticks do not. A valid portal start refreshes once;
completion, cancellation and rejected uses do not. Manual-arrow events and
exact native item event ordering remain adapters.
See [the port notes](../../docs/gota-reborn-embermaw.md) for engine limits.

## Iron Guardian frontline kit

Iron Guardian is class ID 10. There are fifteen hero choices and ten player
seats; `HeroClassCount` reports the roster size. Primary strength is 25 + 2.5
per level, agility 20 + 2.2 and intelligence 18 + 1.6. At levels 1/25, HP is
625/1765, mana 234/728 and average ordinary damage 51/111. Movement is
290 reference units/s, melee range 128 and base HP regeneration 2/s before
strength. Level-one armor is 1.8. Q Iron Challenge forces
nearby enemies to attack the caster and grants 40 armor for 1.5/2/2.5/3s.
W Searing Grudge deals 15/21/27/33 magical damage each second for
10/13/16/19s, slowing movement by 8%; its victim can end it with any kill or
deny. The caster gains 8% movement per affected enemy, up to 48%. Its last
callback removes the slow helper before dealing the final damage pulse. If
opposing casters curse one neutral target, an earlier expiry removes their
shared slow helper while the other damage timer continues. The movement bonus
is sampled every 0.1s; its clock keeps running through death, buyback and normal
respawn. Revival does not restart the sampling phase.
Passive E Reprisal Whirl has a uniform 17% chance on an enemy attack start to
deal 100/135/170/205 physical damage within 300 units, with a 0.55/0.5/0.45/0.4s
internal cooldown. R Severing Verdict executes at or below 300/450/625 HP,
otherwise deals 150/250/300 delayed magical damage. A threshold execution
hastes allied heroes within 625 by 25% for six seconds; cooldown does not reset.
All three active abilities capture effect rank when casting finishes. Training
during windup affects that cast; later training does not change an existing
taunt, curse or delayed Verdict. Q/W/E rank gates are 1/3/5/7 and R 6/11/16.
Forced orders report ActionTaunted.
See [the port notes](../../docs/gota-reborn-iron-guardian.md) for costs and limits.

## Venom Archer poison kit

Venom Archer is class ID 11; `HeroClassCount` is 15 while match seats remain 10.
Primary agility is 21 + 2.5/level, strength 20 + 1.9 and intelligence 15 + 1.8.
At levels 1/25, HP is 530/1385, mana 195/754 and average ordinary damage
45/105. Movement is 285 reference units/s and base attack range 575 units.
Q Caustic Bolts is an autocast attack modifier: self-target toggles it, enemy
selection orders one manually enhanced attack (600 range instead of 575).
It costs 20 mana per fired attack, adds 1 physical damage, then deals
10/16/22/28 magical damage per second for two seconds and slows attack and
movement by 10/20/30/40%. Cooldowns are 4/3/0/0 seconds; repeated hits refresh
rather than stack poison, preserving the existing pulse phase. Passive W
Withering Venom snapshots flat attack
bonus from five target-health bands, doubling at 80/60/40/20% life; the maximum
is 40/80/120/160 against heroes and half against other targets, rounded down.
Ordinary attack starts briefly keep the sampled bonus; manually ordered Caustic
Bolts recalculate it even within that 0.35s lock. Each calculation keeps its own
0.35s expiry, so an earlier expiry can clear a newer bonus.
Passive E Barbed Scales grants 10/15/20/25% additional magic resistance;
enemy nonbuilding damage sources receive 10/15/20/25 magical damage per second
and matching attack/movement slows. Hits strictly before the shared deadline
refresh the existing timer, preserving its source/rank. Hits at or after the
deadline create another timer with its own source, rank and pulse phase; both
read the refreshed deadline. A pulse at four seconds is allowed. An expired
callback clears the shared deadline and slow helpers; other timers clean up on
their own callbacks unless another hit extends the deadline first. Retaliation created
by damage from an already-dead attacker keeps its timer: dead pulses are lost,
and an early revival or buyback receives only the remaining pulses. A later
death cancels it.
R Virulent Sting launches a 1200-speed homing projectile from the caster’s
position when casting finishes. Poison starts on impact, with no initial nuke:
five one-second pulses of 60/100/145 magical damage, initial 40/60/80% attack/movement slow recovering over five
seconds. Slows affect immune units, damage does not. Afflicted allied heroes
below 25% life can be explicitly denied. R costs 125/175/250 mana, cooldown
80/50/30s, range 500, cast point 0.3s. Q/W/E gates are 1/3/5/7; R 6/11/16.
See [the port notes](../../docs/gota-reborn-venom-archer.md) for engine limits.

## Stormcaller lightning kit

Primary intelligence is 20 + 2.7/level, strength 19 + 2.3 and agility 11 + 1.2.
At levels 1/25, HP is 511/1556, mana 260/1092 and average ordinary damage
45/109. Movement is 295 reference units/s and ordinary attack range 350 units.

Stormcaller is class ID 12; `HeroClassCount` is 15 while match seats remain ten.
Q Circuit Surge chains 85/100/115/145 magical damage through 5/7/9/15 visible
units, with 500 jump radius and no repeated targets. Cast range 700, mana
65/70/75/80, cooldown 1.75s. W Skyfire Bolt deals 100/175/275/350 delayed
magical damage with a tiny separate homing stun, revealing a fixed 1000-unit
area for three seconds. The stun carrier follows moving targets independently
of the quarter-second damage clock, including after a teleport. Range 700, mana
75/95/115/135, cooldown 6s. Passive E
Stormfield shocks enemies within 1025 units for 5/7/9/11% current life when
Q/W/R releases, including enemies in fog; buildings are excluded. R Tempest
Reckoning is self-cast and strikes enemy heroes globally for 225/350/475 magical
damage while revealing their locations. Mana 225/325/450, cooldown 90s.
Q/W/R have a 0.4s cast point followed by a 0.25s native chain damage delay.
Damage and Circuit Surge’s target limit capture learned rank when casting
finishes; later training cannot change a released spell.
Q/W/E rank gates are 1/3/5/7; R 6/11/16. Ordinary hero levels do not amplify
spell damage. Spell immunity blocks damage; the self-cast R is still usable.
See [the port notes](../../docs/gota-reborn-stormcaller.md) for native vision,
invisibility, dummy-unit and timing limitations. The reference policies use R
when a useful visible enemy is available; its engine target cohort is global.
Each chain keeps its own victim list. The scheduler processes all due quarter-
second hops before retiring the effect; a catch-up update uses the current
published positions and visibility rather than reconstructing past movement.

## Frost Warden support kit

Frost Warden is class ID 13; `HeroClassCount` is 15 with ten match seats.
Q Glacial Bloom is a ground-targeted 400-radius burst for 100/150/200/250 magical
damage, slowing movement 30% and attacks 20% for 3.5/4/4.5/5s. Range 700, mana
100/120/140/160, cooldown 15s. Damage and slow duration use the rank learned
when casting finishes. W Rime Prison roots and disarms an enemy while
allowing spells, dealing 70 magical damage per second. Hero duration
1.5/2/2.5/3s; regular creeps ten seconds. Range 500, mana 115/125/140/150,
cooldown 10s. Passive E Winterwell grants allies globally 1/1.5/2/2.5 mana per
second, with an equal additional amount on the caster through quarter-second
pulses. Sub-point self-regeneration credit is kept only below mana capacity;
full-pool pulses or a restoration/revival that fills mana discard overflow
credit without resetting the quarter-second clock. The strongest allied aura
applies; their flat regeneration does not stack.
R Shatterstorm channels seven seconds of random explosions every 0.1s, each
hitting a 255-radius area for 105/170/250 magical damage. Explosion centers are
140–710 units away in rotating quadrants. Enemies within 710 are slowed 30%
in movement and 20% in attacks. Explosion damage captures the learned rank
when channeling starts; later upgrades cannot change it. Mana 200/400/600,
cooldown 150/120/90s.
Q/W/E gates are 1/3/5/7; R 6/11/16. Active skills use the 0.3s cast point.
The existing channel field now also reports the ultimate; policies should wait
or deliberately cancel it with an order. Stun, silence and death interrupt it.
Ending the channel refreshes the nearby slow for one second without an extra
damaging explosion, even when interrupted before the first explosion.
See [the port notes](../../docs/gota-reborn-frost-warden.md) for native aura timing,
creep categories, root pulse clocks and final channel callback approximations.

## Hexcaster control kit

Hexcaster is class ID 14; `HeroClassCount` is 15 with ten match seats.
Q Riftspikes sends a 700-unit directional wave through seven sampled circles
of radius 150, dealing 60/130/200/260 magical damage on landing after a 0.52s
lift, followed by 0.5/1/1.5/2s stun. Point-order range 500, mana 100/120/145/170,
cooldown 12s. Unit orders track the direction target until release, while ground
orders keep their chosen point. The released wave does not follow that target.
Damage and landing stun capture the learned rank at release, including for
victims hit farther along the wave; later upgrades do not change them. A victim
revived before landing still receives the pending damage and stun; revival after
that deadline does not. The airborne victim is visibly lifted along the map’s
scripted curve, peaking at 375 reference units; its simulation coordinates stay
on the ground. Wave contacts follow the 62.5ms schedule; each landing and
visible lift share that scheduled contact phase, avoiding an extra rounded tick.
W Critter Curse disables attacks, spells, items and evasion,
replacing base movement speed with 100 while preserving supported auras and
resistances. Living transformed heroes and creeps appear as an original purple
penguin; expiry, removal or death restores their own appearance. Duration 1.75/2.5/3.25/4s, range 500, mana 125/150/175/200,
cooldown 15s. E Aether Leech is ACTIVE despite using slot 2: channels four
seconds, transferring 5/10/15/30 mana each quarter second. Cast range 850,
tether range 1200, cost 10, cooldown 20/15/10/5s. Siphoned excess can temporarily
reach twice normal mana capacity and decays after channeling. R Soul Rupture
is a delayed 600/725/850 magical burst, range 900, mana 200/420/650, cooldown
160/100/40s. There are no kill stacks. Q/W/E rank gates are 1/3/5/7; R 6/11/16.
Active skills use a 0.3s cast point; R adds the native quarter-second delay.
The existing channel field reports the siphon. Orders, stun, silence and death
can interrupt it. See [port notes](../../docs/gota-reborn-hexcaster.md) for native
pause, transformation, mana overflow, visibility and unit-category limitations.

## Crowd control

| Hero | Ability | Effect | Base rank-one damage, before hero-level bonus |
| --- | --- | --- | --- |
| Stormbound Knight | Q: Thunderbrand | Area stun for 2 seconds | 100 |

Control durations stay fixed at every rank and hero level. Effects apply on impact to enemy
heroes and creeps; buildings and gods are immune. A stun stops movement,
basic attacks, abilities, and items, and cancels a pending basic swing. Silence prevents
all four abilities but allows movement, basic attacks, and items. Root
prevents movement and teleporting, while allowing in-range attacks,
abilities, and other items. Stun and root interrupt teleport channels.
Already released spells still resolve.

Different effects coexist. Reapplying one keeps the later expiration,
without adding durations. All effects clear on death and respawn. Visible
affected units show icons with countdown rings above their health bars.

## Action feedback

`lastActionError()` returns the reason for your hero's latest submitted
command. A successful action clears it to `NoActionError` (0). A failed
action returns 0 as before, and sets the first failing validation reason.
Read-only queries and automatic basic attacks do not change it.
Unlike the sampled self data, this query updates immediately after commands.

```basic
accepted = castTarget(1, targetId)
if accepted = 0 and lastActionError() = ActionInsufficientMana then
  print "Need more mana"
end if
```

Read-only reason constants are `NoActionError`, `ActionNotAlive`,
`ActionInvalidSlot`, `ActionUnknownItem`, `ActionInsufficientGold`,
`ActionAlreadyEquipped`, `ActionStackFull`, `ActionInventoryFull`,
`ActionEmptySlot`, `ActionNotConsumable`, `ActionFullHealth`, `ActionFullMana`,
`ActionTargetUnavailable`, `ActionOutOfRange`, `ActionNoRoute`,
`ActionInvalidPoint`, `ActionCooldown`, `ActionNoCharges`,
`ActionInsufficientMana`, `ActionSpellLimit`, `ActionChanneling`,
`ActionStunned`, `ActionRooted`, `ActionOutsideKeep`, `ActionAbilityLocked`,
`ActionNoAbilityPoints`, `ActionAbilityMaxLevel`, `ActionHeroLevelRequired`,
`ActionNotDead`, `ActionMatchEnded`, `ActionDrafting`, `ActionNotDrafting`,
`ActionNotDraftTurn`, `ActionUnknownHero`, `ActionHeroTaken`, and `ActionSilenced`
(values 0 through 35).
Unavailable targets share a generic error without exposing hidden state.
This feedback is recorded deterministically through submitted replay actions.

For post-match analysis, the [replay extractor](../../docs/stats.md#gota-replay-events)
resimulates an exact-version replay and exposes typed damage, healing,
death, reward, and rejection events for all players. Its omniscient buffer
is not available to live BASIC policies.

## Terrain and execution

BASIC can inspect the complete static terrain with `terrainKind(x, y)`, `terrainWalkable(x, y)`, `terrainHeight(x, y)`, and `terrainWaterDepth(x, y)`. These use global tile coordinates on `selfLayer`. Each has an explicit `At(x, y, layer)` version, such as `terrainKindAt(x, y, GroundLayer)`. Read-only constants expose `mapWidth`, `mapHeight`, `mapLayers`, the layer names, and terrain kinds. Height and water depth use eighths of a tile; invalid or absent tiles return zero. The Terrain API section of the game documentation lists all constants and edge cases. Static terrain is available through fog, while enemy objects remain visibility-filtered. Tower and barracks locations and survival are public: walkability includes living building footprints and updates for both teams as soon as a building is destroyed, even under fog.

BASIC `PRINT` output, compiler diagnostics, runtime errors, and VM lifecycle messages go to the owning player's private log. Each log is limited to 10 MiB. Runtime limit errors disable that VM; other seats continue. Invalid BASIC syntax fails the episode with a player failure diagnostic. Public game logs and action replays contain no BASIC source or private print output.

Battles run up to 28,800 deterministic ticks (20 simulated minutes), plus drafting time, without real-time pacing. Replays run entirely in the browser with playback, seeking, speed, and loop controls. The server exposes `/healthz`; legacy clients are static stubs.

The Competition league schedules 24 games per round with MMR-based matchups,
on a 32-minute interval. Each match uses ten distinct policies when at least
ten are eligible: five different policies on Red and five on Blue, with
one hero per policy. The scheduler uses `team_n`, `team_count: 2`,
`team_layout: "blocks"`, `matchmaking: "elo_softmax"`,
`matchmaking_temperature: 100`, and
`distinct_teammates: true`. Preserve these settings when updating the league.
Separate baseline filler policies complete short rosters and are not ranked
entrants. A policy controlling multiple heroes in a short-roster game receives
their average game score, so extra seats do not multiply it.

Standings use OpenSkill Plackett-Luce, starting with skill (`mu`) 25 and
uncertainty (`sigma`) 25/3. The board shows conservative MMR (`mu - 3 * sigma`),
skill, uncertainty, win rate, and mean game score. MMR uses only team wins,
losses, and draws. Keep `margin_scale: null`: XP, Glory, and the size of a win
must not affect rating changes. The platform derives team placements from
binary results: every winning hero has 1 and every losing hero has 0;
draws and timeouts give both teams zero. OpenSkill receives only
those placements. The mean-score column is the fraction of appearances won.
Matchmaking uses estimated skill (`mu`), including initial skill for new
entrants, while the leaderboard uses conservative MMR.

The main league selects the `team-draft` variant (`draft_mode: "team"`).
Keep the existing `competition` variant on Open Draft for the student league.
The former GotA OpenSkill league is retired. The student league,
NeuralHub at Diablo Valley College, has independent settings and must remain
unchanged when publishing game updates.

## BASIC numbers and coordinates

BASIC uses [Bassy](https://github.com/treeform/bassy) with [Fixxy](https://github.com/treeform/fixxy) Q16.16 decimals enabled. Globals and arrays retain fractional values across decisions. `/` performs decimal division; `\` performs integer division. Decimal operands must fit -32768 through 32767.99998. Integer-only calculations retain the full signed 32-bit range. When converting large world-unit observations, divide them as integers first, for example `(selfAttackRange \ 100) / (worldScale \ 100)` in GotA.

`and`, `or`, `xor`, and `not` are bitwise. Comparisons produce -1 for true and 0 for false; conditions accept any nonzero number. Host flags and action results remain 1 or 0, so use `flag = 0` instead of `not flag` to negate a host flag.

`walkTo(x, y)`, `attackMove(x, y)`, and `castPoint(slot, x, y)` accept fractional tile coordinates. For example, `walkTo(selfX + 0.25, selfY - 0.25)` selects a point a quarter tile from the current tile center. Integers continue to name tile centers. IDs, slots, indices, and terrain queries require exact integers. Passing a fractional value to an integer argument raises a BASIC error instead of truncating it. Accepted fractional destinations are preserved in action replays.

### Neutral camps

The 14 jungle clearings contain seven mirrored pairs. Each half has three
low, two medium, and two high camps. The map preset seed fixes each group's
appearance and size. Members share one chargen appearance, with one larger
leader whenever a group has at least two mobs. All neutrals use melee attacks.

| Tier | Mobs | Normal HP | Damage | XP | Last-hit gold |
| --- | --- | --- | --- | --- | --- |
| Low | 1–2 | 100 | 8 | 20 | 10 |
| Medium | 2–3 | 180 | 14 | 35 | 20 |
| High | 3–5 | 300 | 20 | 50 | 30 |

Leaders are 35% larger, have twice the health, deal 50% more damage, and give
twice the XP and gold. Camps attack when a hero or lane creep from either team
comes within two tiles of a living mob and is in its line of sight. Damaging a
mob also engages the whole group. Idle auto-attacks ignore resting camps,
while explicit attacks, attack-move, and damaging spells can engage them.
Lane creeps can pull camps by approaching, and fight back once the camp engages.
Pulled neutrals can also be attacked by towers.

The group returns home if a member or the aggressor goes beyond 12 tiles from
the camp center, or the aggressor dies or remains out of sight for three seconds.
Returning survivors cannot be damaged or controlled. They heal fully when all
survivors reach home. Dead members stay dead until the whole camp is cleared.
The full group respawns 60 seconds after the final death, waiting longer if any
living hero from either team is within ten tiles, including the boundary.
Creeps and dead heroes do not block respawns. Respawns receive fresh object IDs.

Only the last-hitting unit's team receives neutral XP. Eligible living heroes
within six tiles on the same navigation floor split the pool. An eligible hero
last hitter receives 15% first; the other 85% is shared among all eligible
heroes, including that hero. Otherwise the full pool is shared. Only a hero
last hitter receives gold. XP does not affect ladder ratings.

Neutral objects use `objectKind(i) = 6`, `objectTeam(i) = 2`, and
`objectClass(i) = 1`, `2`, or `3` for difficulty. Existing health, facing,
velocity, target, control observations and attack/cast commands apply. Units
are LOS-filtered through terrain and brush and grant neither team vision.

| Function | Result |
| --- | --- |
| `campCount()` | Number of public, static camp clearings. |
| `campX(i)`, `campY(i)` | Camp center in the usual team-relative map coordinates. |
| `campTier(i)` | Difficulty 1–3, or 0 for an invalid camp index. |
| `objectCamp(i)` | Zero-based camp index for a visible neutral, otherwise -1. |
| `objectLeader(i)` | 1 for a visible camp leader, otherwise 0. |
| `objectReturning(i)` | 1 for a visible neutral returning home, otherwise 0. |

Static camp queries never expose hidden living counts or respawn timers.
The reference policy farms nearby visible camps between lane fights, beginning
low camps at level 1, medium at level 4, and high at level 7. It starts with at
least 70% health, withdraws below 40%, and prioritizes enemy heroes and lanes.

`players/puller.bas` copies the reference policy and adds camp pulling. When
healthy and a nearby allied wave is available, it walks into neutral aggro,
then leads the camp through the wave without using offensive spells or items.
It resumes normal play when creeps take over, danger appears, or the attempt
times out. Attempts last at most 15 seconds, with 20 seconds between attempts.

To test five base bots against five pullers from the repository root:

```sh
nim r games/gods_of_the_arena/gota.nim --bot games/gods_of_the_arena/players/base.bas:5 --bot games/gods_of_the_arena/players/puller.bas:5
```
