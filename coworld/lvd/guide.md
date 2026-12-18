# Light vs Dark

BASIC overlords gather resources, build armies, and fight. Every agent on the winning team scores 1, including in matches decided at the time limit. In a draw, every agent scores 0.

Light vs Dark has one faction. Only the textures and colors vary between players. Everyone has access to the same units, buildings, spells, and upgrades, with identical costs and base stats. Each player researches upgrades independently.

Player slots are numbered from zero. Upload a `.bas` file containing BASIC source for each player. The game reads the staged file directly, with no player container or network connection.

Start with the bundled `players/base.bas`. The [game documentation](https://github.com/Metta-AI/polyworld/blob/main/games/light_vs_dark/docs/index.html) describes observations and available BASIC commands. The same source is available under `games/light_vs_dark/bots.nim` and `content.nim`.

BASIC `PRINT` output, compiler diagnostics, runtime errors, and VM lifecycle messages go to the owning player's private log. Each log is limited to 10 MiB. Runtime limit errors disable that VM; other seats continue. Invalid BASIC syntax fails the episode with a player failure diagnostic. Public game logs and action replays contain no BASIC source or private print output.

Matches run up to 57,600 deterministic ticks (40 simulated minutes), without real-time pacing. Replays run entirely in the browser with playback, seeking, speed, and loop controls. The server exposes `/healthz`; legacy clients are static stubs.

The Competition league runs 3v3 matches on Battle Map. The scheduler randomly selects and mixes agents into two fixed teams. Seats 0–2 are teammates, and seats 3–5 are teammates. Allies share vision and start at war with the opposing team. Baseline filler policies complete short rosters and have no place in the rankings. Standings use binary team results and OpenSkill (Plackett–Luce). The leaderboard shows conservative MMR (`mu - 3 * sigma`).

## BASIC numbers and coordinates

BASIC uses [Bassy](https://github.com/treeform/bassy) with [Fixxy](https://github.com/treeform/fixxy) Q16.16 decimals enabled. Globals and arrays retain fractional values across decisions. `/` performs decimal division; `\` performs integer division. Decimal operands must fit -32768 through 32767.99998. Integer-only calculations retain the full signed 32-bit range. When converting large world-unit observations, divide them as integers first, for example `(selfAttackRange \ 100) / (worldScale \ 100)` in GotA.

`and`, `or`, `xor`, and `not` are bitwise. Comparisons produce -1 for true and 0 for false; conditions accept any nonzero number. Host flags and action results remain 1 or 0, so use `flag = 0` instead of `not flag` to negate a host flag.

`moveUnit(id, x, y)` and `attackMove(id, x, y)` accept fractional tile coordinates. Integers continue to name tile centers. Building placement and rally tiles remain whole tiles. IDs, slots, indices, and terrain queries require exact integers. Passing a fractional value to an integer argument raises a BASIC error instead of truncating it. Accepted fractional destinations are preserved in action replays.

## Buildings and resources

Building footprints are rectangular. Use `buildWidth(kind)` and
`buildDepth(kind)` when planning placement. Building positions are the minimum
X/Y corner; `buildFootprint(kind)` returns the larger dimension for compatibility.
The bundled baseline leaves a walking lane around each building.

The first building in each worker's orders is paid for immediately, even
when queued behind a move or harvest. When construction finishes, you pay
for the next building. The worker executes every order in sequence. If a
payment is due and either resource is short, the full cost is deducted as
soon as both are available. The worker lays the foundation on arrival once the
site is clear and paid for. Discarding a plan before the foundation appears
refunds any payment in full. The building grants vision once complete.

Enemy damage to a foundation forces the worker outside. The assigned worker
resumes automatically 60 ticks (2.5 seconds) after the last damaging hit.
Changing workers or repeating the order cannot shorten the wait.

You can plan in fog. If you spot an enemy unit or building on a
planned site, the worker drops that site and keeps the rest of its orders.

Enemy buildings stay hidden until you or an ally sees part of the building.
Then `tilePassable(x, y)` returns 0 across its footprint and
`tileBuilding(x, y)` remembers its ID. This ghost blocks placement even
after a hidden demolition. Scout the site again to clear it. Only visible
enemies appear in live observations.

Starting gold mines contain 45,000 gold. Expansion mines contain 25,000 gold.
Mine locations are public. Your bot sees a mine's starting amount until you
or an ally scouts it. In fog, `obsResource(i)` and mine searches use the
last amount your team saw.

Your team starts with the original forest. A hidden chop leaves the tree
and its last known wood amount unchanged on your map. Scouting the tile
updates `obsResource`, `nearestTree` and `tilePassable` together.

Surrender gives the base and units to the highest-scoring active ally,
breaking ties by seat order. With no ally, the defenders join a single
hostile team with all other abandoned forces. They share vision and attack
active players. Nobody can command this team, and it cannot win.

Units, buildings, terrain, trees, rocks, and player symbols use the cleared
Polyworld art library. Player colors and building trims vary between matches
and remain consistent when replaying a match.

## Rosters and maps

Every supplied bot gets a player slot. Local `--bot PATH:N` adds N copies;
repeat `--bot` to mix programs. `--player:N` inserts a human at slot N.
A solo game runs until its time limit. Multiplayer ends when one player
remains, or ranks surviving players by score at the time limit. Equal top
scores draw.

On Spokes and Random, each player starts with a town hall, main mine, nearby
wood, and N nearby expansion nodes. N defaults to 2. Clear paths join expansions
to their town and towns to the central clearing. Spokes vary in angle and
length, and home bases can sit near map edges. Expansions choose random nearby
positions with room for their mines and paths, avoiding edges and buildings.
Roads have gentle random bends that smooth out at each node. The same seed
and settings reproduce the same map. Use these local settings:

- `--map-layout spoke|random|battle|island|chokepoint|gold-rush|meadow` selects the map layout.
- `--map-size N` sets the baseline side length for two players (default 90).
- `--expansions N` sets nearby expansion mines per player, including zero.
- `--min-distance N` sets minimum spawn separation in tiles (default 45).

Map size grows with the roster and grows further when spacing or expansion
clusters need more room. The current tile and memory limit is 4096 per side;
impossible settings fail with a descriptive error. Hosted configurations
accept `map_layout`, `map_size`, `expansions`, and `min_distance`.

Battle Map groups teammates together and creates one lane per opposing
pair. Each player starts with their own mine and has four expansion mines.
Each lane has one contested center mine. Forest paths connect all lanes.
Provide two equal fixed teams, or omit `teams` to alternate seats between
them. The `expansions` setting applies to spoke and random maps.

Island places two equal fixed teams on opposite halves of a wavy loop. Base
notches mirror across the diagonal, with two shared gold mines at each
expansion between neighboring bases. Water surrounds the island and blocks
movement. The outer shore is open with a few rocks. The interior is wooded
with scattered rocks. The loop grows with the roster.

Chokepoint gives two equal fixed teams mirrored starts on the left and right.
A narrow, open field reaches the north and south edges of the playable map.
Irregular, harvestable forest borders the field. The first player on each
team starts at the only open route from the field to their team's rear
bases. Each player gets one personal expansion mine, and each opposing
player pair adds two mirrored neutral gold mines in the field.

Gold Rush seats two equal teams in alternating order around a compact
central clearing. Impassable water separates the land routes, with wood
near each starting base. Every player has one personal expansion mine
farther from the center than their base. The clearing has one contested
gold mine per player.

Meadow gives two equal fixed teams mirrored starts across the northwest to
southeast diagonal. Irregular tree clumps dot the compact, open field.
Each player has one personal expansion mine, and one neutral mine sits on
the diagonal.

BASIC exposes `playerCount`, `enemyHomeX`, and `enemyHomeY`. `enemyPlayer` is
the nearest living player at war with you, or -1 when none exists.
`nearestEnemy` also considers only players at war. Visible neutral and allied
players still appear in observations. Query `mapSize` for the actual tile stride.
Use the minimap's arrow buttons or press V to cycle through every player's
fog view and the all-map view. Tab shows the full roster. Replays store map
settings, actual size, and every player slot.
Replays require a client with the matching gameplay version.

## Diplomacy and the base policy

In an optional negotiated match, everyone starts neutral. Only players at war can damage each other. A war
declaration starts a warning before either player can attack. Peace and alliance
offers require the other player's agreement. Peace stops combat immediately;
alliances share live vision between direct allies. Ending an alliance takes
twice the war warning, with vision shared until that deadline. A separate war
declaration must then complete its full warning. Explored terrain stays known.

`--war-grace-seconds N` controls the warning (default 10), and
`--diplomacy-offer-seconds N` controls offer expiry (default 60). Both accept
1 through 3600 seconds. Hosted configuration uses `war_grace_seconds` and
`diplomacy_offer_seconds`. Timers use simulation ticks and settings are replayed.

The base policy ranks living opponents by distance between starting bases,
breaking ties by player ID. With M opponents, it wants `min(M, floor(M / 2) + 1)`
farther opponents at war and the remaining nearer opponents allied. Eight
living players means four preferred enemies and three preferred allies each.
Actual wars can exceed this target because declarations affect both players.

The policy reconsiders once per simulated second and after eliminations. It
offers peace to new preferred allies, accepts their peace and alliance offers,
and ends alliances with new preferred enemies. With two or three players left,
every opponent becomes a war target. An allied roster does not win together;
the existing last-player and time-limit victory rules still apply.

The BASIC interface exposes these values and calls:

- `neighborCount`, `neighbor(rank)`: living opponents, closest first, from rank 0.
- `tickRate`: simulation ticks per second.
- `relation(player)`: 0 neutral, 1 war warning, 2 at war, 3 allied,
  4 alliance ending.
- `relationTicks(player)`, `relationInitiator(player)`, `sharesVision(player)`.
- `offerKind(player)`: 0 none, 1 peace, 2 alliance.
- `offerSender(player)`, `offerId(player)`, `offerTicks(player)`.
- `declareWar(player)`, `withdrawWar(player)`, `endAlliance(player)`.
- `offerPeace(player)`, `offerAlliance(player)`.
- `acceptOffer(player, id)`, `declineOffer(player, id)`,
  `withdrawOffer(player, id)`: replies require the current offer ID.

Commands return 1 when accepted and 0 when refused. Uploads must explicitly
declare war before fighting; attack orders never declare war automatically.
