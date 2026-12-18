' lvd-bot rush -- forward-Barracks archer rush (card L4).
'
' Opening: train a few Peons, then save. One Peon walks to a spot about
' FwdDist tiles in front of the target enemy Town Hall and builds a Barracks
' there, while home builds a Lumber Mill (archers need a completed Mill
' anywhere; techMet is player-wide). Archers trained at the forward Barracks
' are on the enemy within seconds instead of a 100 s walk, and hit before the
' enemy has an army. Afterwards the home economy restarts and the v1 macro
' (farms, home Barracks, insurance hall, soldiers -> knights, hall defense)
' takes over while the forward Barracks keeps feeding archers.
'
' KNOBS (constants set at the top of every decision; runs/rush_sweep.py
' rewrites these lines to make variants):
'   Opening           Which rush (all share placement, builders, saving,
'                     resume and the v1 macro afterwards):
'                       0 = archers from the forward Barracks (home Lumber
'                           Mill built while saving);
'                       1 = soldier rush (L5 A): forward Barracks, Soldiers
'                           only, no Lumber Mill (see MillAfterSoldiers);
'                       2 = Barracks first (L5 B): forward Barracks, then
'                           the home Mill; EarlySoldiers Soldiers, then archers;
'                       3 = tower rush (L5 C): no forward Barracks; builder
'                           Peon(s) build TowerCount Towers near the target,
'                           upgraded to Guard Towers (home Mill needed); home
'                           Barracks delayed to TowerHomeBar.
'   MillAfterSoldiers Opening 1: once this many Soldiers are trained, build a
'                     home Lumber Mill and switch the forward Barracks to
'                     archers when it stands. 0 = never.
'   EarlySoldiers     Opening 2: Soldiers trained before the archers.
'   TowerCount        Opening 3: Towers to build (1 or 2; the second goes
'                     1-4 tiles from the first, so each covers the other).
'   TowerPlace        Opening 3 site: 0 = by the target's gold mine (on our
'                     side of it), 1 = halfway between its hall and mine
'                     (the mining path), 2 = TowerDist tiles in front of
'                     the hall toward us.
'   TowerDist         Opening 3, TowerPlace 2: tiles from the hall centre.
'   TowerHomeBar      Opening 3: home Barracks at this many seconds (or as
'                     soon as our hall is threatened or the tower is lost).
'   PeonsBeforeSave   Peons trained at the start before saving (5 start + N).
'   SendMode          When the builder leaves home:
'                       0 = at SendTick seconds;
'                       1 = once SendAfterPeon Peons have been trained (0 = at once);
'                       2 = once projected gold/wood at its arrival covers the
'                           Barracks (+ the Lumber Mill if not yet placed),
'                           minus SendSlack seconds of income.
'   SendTick          Mode 0 departure time, seconds.
'   SendAfterPeon     Mode 1 departure after this many trained Peons.
'   SendSlack         Mode 2: leave this many seconds earlier than the
'                     projection says (the builder can wait at the site; an
'                     unpaid plan is charged automatically once affordable).
'   RushBuilders      Peons sent forward (1-3). Only one can build; extras are
'                     backups that take over if the builder dies, then go home.
'   FwdDist           Tiles (x) from the target hall centre to the forward site
'                     (hall sight 6, tower sight 9).
'   FwdLateral        Tiles (y) off the hall row toward our side, to keep the
'                     site off the road the target's waves walk.
'   SiteMode          Forward Barracks site: 0 = FwdDist/FwdLateral spot (L4);
'                     1 = hidden search (hideSearch): HideDMin..HideDMax tiles
'                     out from the target hall, up to HideLat off its row,
'                     away from its mine and mining path, off the lane,
'                     tucked against trees/rock.
'   HideDMin/HideDMax/HideLat  SiteMode 1 search box (tiles).
'   Openings 4-5 (no forward Barracks; archers from home):
'     4 = HomeBarracks Barracks at home (the first once HomeBarPeons Peons
'         exist; Lumber Mill after PeonsBeforeSave trained Peons), Peons
'         to HomePeonGoal, archers from every home Barracks, waves of
'         HomeWave archers (regroup at home below 2), second hall at
'         ExpandMin minutes for a second gold mine.
'     5 = as 4, plus Keenflight Arrows to KeenLevel researched as soon as
'         the Mill can (gold reserved for it first); the first wave leaves
'         when level 1 research has started (KeenGo 1: it lands on the
'         way) or finished (KeenGo 2), with at least HomeWave archers.
'   HomeRallyDist     Openings 4-5: archers gather this far in front of our hall.
'   HomeSoldiers      Openings 4-5: the home Barracks train this many Soldiers
'                     first (no Mill needed; the home army defends with them).
'   FarmFirst         Openings 4-5: 2 = as 1, and the first Farm goes down
'                     before the first Barracks.
'                     1 = once a Barracks exists, a Farm before
'                     anything else when food is tight (even beside one other
'                     construction).
'   MillWait          1 = no Lumber Mill until the HomeSoldiers are queued.
'   TowerEngV         Engage: each known armed enemy tower near the contact
'                     counts as this many enemy units (0 = towers ignored).
'   CatOn             Openings 4-5: 1 = once an armed enemy tower is known (and
'                     CatArch archers exist), a Blacksmith, then up to CatMax
'                     Catapults while a known tower stands (range 8 > Guard
'                     Tower 6), paid before archers. Catapults shell known
'                     towers within 14, else follow 3 tiles behind the archers.
'                     Archers then wait at the tower staging point (9+ from
'                     every known tower) instead of assaulting it, unless no
'                     Catapult has come within CatWait s.
'   CatPre            CatOn: this many Catapults even before any tower is seen
'                     (they march behind the archers).
'   SmithMin          CatOn: the Blacksmith from this minute even with no
'                     tower known (99 = only once a tower is seen).
'   TeamFix           1 = team-game safety: hold points off the map edge (and,
'                     with HoldSide 1, or 2 in a team game, never past the
'                     centre line; else the rally point); the held enemy count
'                     decays 25% per 30 s; archers defend any of our halls
'                     (not only while we have one); archers (and home Soldiers)
'                     help an ally hall when they outnumber its attackers;
'                     once an ally is gone the rally point moves 40% of the way
'                     toward its old hall (the new approach route). Archers go
'                     to an ally for AllyArchMin+ attackers and stay until it
'                     is quiet 15 s; home Soldiers take smaller raids and hunt
'                     a proxy Barracks.
'   ExtraBar          Openings 4-5: up to this many Barracks in all; one more
'                     whenever gold reaches ExtraBarGold (0 = HomeBarracks only).
'   ScoutClear        Openings 4-5: 1 = the first home Soldier walks the area a
'                     hidden forward Barracks would use (HideDMin-HideDMax out
'                     toward the enemy, +-HideLat). Nothing found: Soldiers stop
'                     and the Mill is released (archers). An enemy building or
'                     fighting unit within ScoutR of our hall, or the scout
'                     dying, keeps the Soldier opening and walks the scout home
'                     to fight with the others. Logged as SCOUT lines.
'   MillNearWood      1 = place the Lumber Mill at the forest edge nearest our
'                     hall (shorter wood trips) instead of next to the hall.
'   MillByCutter      With MillNearWood: the woodcutter nearest the site builds
'                     the Mill (no walk from the hall).
'   KeepGoldLane      1 = never build on the box between a Town Hall and its
'                     gold mine (padded 1 tile), so miners walk straight.
'   HomeDefendThr     All rush archers go home while our only hall has enemy
'                     army of at least this value within 20 tiles (unit 1,
'                     knight/catapult 2); 0 = never.
'   ArchDodge         1 = an archer hit while its nearest enemy is an archer,
'                     at or below DodgeHp% health, steps DodgeLen tiles away
'                     for DodgeTicks ticks, then fights again (DodgeCd ticks
'                     before it may again). Enemy archers retarget rather
'                     than chase, so their fire spreads (skirmishes: 12v12
'                     archer wins ~45% -> ~75%).
'   TowerAny          AntiTower: 1 = a known tower within 9 of any archer starts
'                     the tower routine (stage, wait for Catapults, assault as one
'                     group), not only one near the army's centre or the goal.
'   CatHoldMin        CatOn: archers wait at the staging point for Catapults only
'                     when this many live known towers lie within 8 of the
'                     target tower (1 = always wait); else they assault as one wave.
'   TowerSpots        AntiTower: 1 = in an assault, archers take attack tiles found by
'                     a flood fill from their positions (walkable, 3-4 from the
'                     tower's footprint); if the nearest such tile is inside another
'                     known tower's reach, only tiles outside every other tower's
'                     reach are used (attack from an angle). Tiles are handed out
'                     nearest first, at least 2 apart (out of Cannon splash), the
'                     leftover archers sharing the rest.
'   RepKill           AntiTower: 1 = enemy workers repairing the target tower (state
'                     16) are shot first, and dropped as soon as they stop. With 14+
'                     assaulting archers, archers walk to one only if it stands
'                     outside other towers' reach (else only when within 4).
'   PxHunt            TeamFix proxy hunt (Soldiers at 4+, archers at 4+, an enemy
'                     Barracks within 40 of our or the ally's hall): 1 always,
'                     2 team games only, 0 never.
'   AllyWatch         1 = team games: a home Soldier watches halfway from the
'                     ally hall to the centre line from minute 5; an enemy army
'                     of AllyWatchMin+ (weights in tenths) passing it, or the
'                     lookout dying, sends the
'                     archers to the ally hall for AllyWatchT s.
'   SolGroup          1 = defending home without more army than the threat,
'                     Soldiers gather at the hall (fight only within 3) instead
'                     of meeting attackers one at a time.
'   WaveSafe          1 = home waves need WaveIn% of the weighted enemy army
'                     (EngW weights) seen in the last WaveMem s, by unit id, and
'                     regroup below WaveOut% (HomeArcherCap archers go anyway);
'                     with no enemy army seen yet, WaveBlind archers.
'                     2 = only while no ally has been seen (1v1).
'   EngW              1 = Engage counts by weight in tenths (Soldier 5, archer
'                     10, Knight 22, catapult 20, mage 15, other 5; a tower
'                     TowerEngV*10), both sides within EngGrp tiles; falls
'                     back below EngOut% and re-engages at EngIn% of the
'                     remembered enemy, at most once per EngMinT seconds.
'   Engage            1 = near the enemy, archers fight only when they
'                     outnumber the enemy army there: ours within EngR of the
'                     archer in contact vs enemy army value within EngR of its
'                     contact (largest recent count). At or below EngRatio%
'                     they all move (not attack-move) to a hold point EngBack
'                     tiles back toward the rally and wait; they re-engage
'                     once the group at the hold point is above
'                     EngRatio + EngHyst % of the enemy. Defending a hall
'                     (or the forward Barracks) overrides it.
'   EngMain           Engage: 1 = our side is the main group (archers within
'                     EngR of the densest archer, refreshed every 24 ticks)
'                     for both fall back and re-engage; a contact more than
'                     EngR + 4 from it (a straggler or scout) doesn't move the
'                     army.
'   EngNear           Engage: 1 = the hold point stays EngBack tiles back from
'                     the contact even on the enemy half (TeamFix's HoldSide
'                     rule sends it to the rally point instead; map-edge rule kept).
'   EngDwell          Engage: 1 = at most one switch per EngMinT s (also with
'                     EngW 0), and fall back only when strictly outnumbered.
'   Probe             Openings 4-5 with ScoutClear: 1 = once the search is
'                     clear, Soldiers keep training to HomeSoldiers, then all go
'                     to the enemy across; at each enemy start base they punish
'                     while they win the Engage comparison there (enemy fighters
'                     near them + TowerEngV per known tower): expansion Town
'                     Halls first, then workers; else (or nothing left) they
'                     move on to the nearest untried enemy start. A threat to our
'                     halls, or fewer than 3 Soldiers, ends it. PROBE log lines.
'   Regroup           1 = once enemy fighters are seen near our archers, archers
'                     within RgMax of the engaged archer nearest our hall but
'                     more than RegroupR from it walk to it first (unless melee is
'                     within KiteGap); 2 = the same, not during tower gather/assault.
'   AntiTower         1 = armed enemy towers (Guard/Cannon, seen and
'                     remembered) near the archers' objective stop the wave
'                     at a staging point StageDist tiles out (toward us);
'                     archers already in range step back. Once TowerWave
'                     archers are at the stage (or TowerWait s have passed
'                     with TowerRegroup), every archer within 16 tiles
'                     focus-fires the tower nearest the group
'                     (attackUnit; kiting from melee still applies), tower
'                     by tower. Below TowerRegroup near it: back to gather.
'   TowerAvoid        1 = the archers' target hall switches to another live
'                     enemy hall with fewer known armed towers when the
'                     current one has 2 or more.
'   FwdBarracks       1 or 2 forward Barracks. With 2, the builder stays and
'                     places the second next to the first once the first
'                     stands and we hold Bar2Gold gold beyond its cost (it
'                     then walks home); both train rush units.
'   TargetMode        0 = the enemy in the lane opposite our hall;
'                     1 = the nearest adjacent-lane (diagonal) enemy, whose
'                         own nearest enemy (where its first waves go) is not us.
'   ResumeAfterArchers Peon production and farms (beyond the food the rush
'                     needs) resume once this many archers are trained
'                     (0 = as soon as the forward Barracks is paid for) ...
'   ResumeLatest      ... or at this time (seconds) at the latest.
'   RushWave          Archers gather at the forward Barracks until this many
'                     are ready, then go in (later ones join one by one).
'   ArcherCap         Most archers alive at once from the forward Barracks.
'   HomeBarAfter      Home Barracks (v1 melee macro) once this many archers
'                     have been trained (or the rush has failed).
'
' Archer micro is scenarios/kite2.bas: kite only from melee while reloading
' (fire time tracked from the Attacking state, 29-tick cooldown); otherwise
' attack-move so the engine focus-fires the lowest-HP enemy in range. Orders
' are re-issued only when a unit's mode changes or it goes idle.
'
' Instrumentation: PRINT lines (collected by lvd_match --log-seats) mark
' target, send, placement, payment, completion, first archer, resume, fail.
'
' Defaults below are the L4 sweep's pick (players/RUSH.md): 4 Peons before
' saving, builder leaves at tick 0, opposite lane, resume after 2 archers.

Opening = 5
PeonsBeforeSave = 4
SendMode = 0
SendTick = 0
SendAfterPeon = 2
SendSlack = 0
RushBuilders = 1
FwdDist = 13
' FwdLateral = 0 (inlined)
TargetMode = 0
ResumeAfterArchers = 2
' ResumeLatest = 240 (inlined)
RushWave = 1
ArcherCap = 12
' HomeBarAfter = 4 (inlined)
MillAfterSoldiers = 0
EarlySoldiers = 1
TowerCount = 1
TowerPlace = 0
TowerDist = 8
TowerHomeBar = 240
SiteMode = 1
FwdBarracks = 1
' Bar2Gold = 0 (inlined)
HomeBarracks = 2
HomeBarPeons = 5
HomePeonGoal = 16
HomeWave = 4
HomeArcherCap = 80
HomeRallyDist = 12
' ExpandMin = 5 (inlined)
KeenLevel = 1
KeenGo = 1
HomeDefendThr = 3
MillNearWood = 1
KeepGoldLane = 1
MillByCutter = 1
HideDMin = 16
HideDMax = 26
HideLat = 14
AntiTower = 1
TowerWave = 14
TowerRegroup = 6
StageDist = 10
' TowerWait = 90 (inlined)
TowerAvoid = 0
Engage = 1
HomeSoldiers = 6
FarmFirst = 1
MillWait = 1
ScoutClear = 1
ExtraBar = 6
' ExtraBarGold = 1500 (inlined)
TeamFix = 1
HoldSide = 2
AllyArchMin = 3
AllyHelpPct = 120
AllyWatch = 1
PxHunt = 1
TowerAny = 1
TowerSpots = 1
' SpCheap (instruction limit; results/ilim.md): 1 the tower-spot tile test checks only the known towers
'   near the 10x10 window (same result, ~1/10 the cost); 2 the spot sort + spacing run one tick later.
SpCheap = 1
RepKill = 1
Regroup = 2
EngMain = 1
EngNear = 1
EngDwell = 1
Probe = 0
' InFlight 1: orders are in flight until their effect shows (multiplayer
' rooms return 1 when an order is queued and apply it ~0.5 s later, or drop
' it). Pending orders hold their gold/wood, their producer and their build
' kind; counters roll back when an order times out (72 ticks).
InFlight = 1
' OpenSplit (card t_4ea6fd6e): 1 = harvest orders in flight count toward the
' gold/wood split (a peon with a harvest order younger than 1 s is counted by
' that order and not re-ordered; without it, idle-looking peons are re-ordered
' every tick until the lagged orders land, and the last order wins).
' 2/3/4 = 1 + a fixed opening split of 3/4/2 wood cutters (rest and new
' workers on gold) until the first Barracks is placed or OsSecs pass.
OpenSplit = 1
OsSecs = 120
RegroupR = 3
' RgMax = 12 (inlined)
' RgSee = 8 (inlined)
' MarchRg 1: on a long march (no enemy fighters near, no tower, not falling
' back) a strung-out army gathers at its densest group before going on: the
' anchor is the sampled archer (within 40 of the front) with most archers
' within 8; if that group is under MrPct% of the archers up to 40 behind the
' front (MrSpan; 999 = all), the goal becomes the anchor until MrGo% are within 10 or MrWait s
' pass, then the army marches 20 s before the next check. Not within MrNear
' of the goal. CohLog 1: every 10 s print cohesion (archers within 8 of
' their centroid) while marching. RfBatch N: while the army is out, new
' archers wait at the rally point and leave in batches of N (or after RfWait s).
' Hunt 1: with no live enemy hall known, the archers visit the gold mines
' nobody of ours has seen for 90 s, nearest first (a hidden hall is at one).
' Hunt 2: also an 8 x 8 grid of points; a point targeted 60 s counts as seen.
MarchRg = 0
' MrPct = 50 (inlined)
' MrGo = 75 (inlined)
' MrWait = 25 (inlined)
' MrNear = 12 (inlined)
MrSpan = 40
CohLog = 0
RfBatch = 0
' RfWait = 40 (inlined)
Hunt = 1
CatHoldMin = 2
' Replay fixes (Dec 15 human game, results/replay_fix1.md):
' EngCat1 1 = in the Engage count, known towers stop counting as enemy army
' once ONE catapult is with the army (within 20 of the contact, or of the hold
' point while falling back), not two; the remembered enemy count then drops its
' tower share at once (unit-only memory) instead of decaying 25% per 30 s.
' 2 = the same, only at an ally's base (an ally hall within 40 of the fight).
EngCat1 = 0
' SmithEarly (CatOn) 1 = once an armed enemy tower is known within 40 of one
' of our or an ally's halls, the Blacksmith goes first: ahead of Barracks #2,
' the 2nd hall and Farms, without the 6-archer gate, beside one other
' construction; 2 = also on a tower foundation seen there (unarmed); 3 = as 1,
' but only from minute 4 with 4+ archers and after Barracks #2 (HomeBarracks).
SmithEarly = 1
' CatHomeFix 1 = CatRally: the catapults' toward-home flag (plain moves, no
' TgtPri 4 building shots) is recomputed when the rally point drifts, so an
' advancing army's catapults attack-move and shoot buildings in reach; in tower
' mode an attacking catapult is put back onto the target tower between swings
' (not left on a unit it auto-acquired); no such order inside a 20-tick wind-up.
CatHomeFix = 0
' TgStep 1 = an archer shooting while its nearest enemy unit is beyond its
' reach (4.5 + Keenflight level, plus a margin) and a known enemy Town Hall is
' in reach (so it shoots the hall) steps toward an enemy
' fighter at most ~2 tiles beyond that reach (to 3 tiles from it; then attack-move as usual,
' engine focus fire kept), only between its release and its next swing,
' never into a known armed tower's reach.
TgStep = 0
' Replay fixes 2 (Dec 17 human games, results/replay_fix2.md); all 0 = the old play.
' CatFirst 1 = a catapult's target is the nearest seen enemy Catapult 5 to 8.5
' tiles away (outside the 4-tile minimum, in range 8) ahead of any building
' (TgtPri 4 pick, tower mode) or unit; 2 = up to 10 tiles (walks into range).
' No new order inside the catapult's 20-tick wind-up (hard rule 4).
CatFirst = 1
' CatNoLead 1 = with no building or tower order, a catapult that is nearer the
' enemy (the nearest seen enemy fighter within 14, else the army's objective)
' than the archers' main group walks back to 3 tiles behind that group instead
' of its rally point (plain move).
CatNoLead = 0
' HallMore N = up to N halls: with every hall done, from minute HmMin, once we
' have HmPeon Peons per done hall and nothing threatens home, the next hall goes
' to the nearest free mine more than 12 from our halls (EcoMine's safety rules,
' TvHall path rule, our half), its cost reserved (archers wait); the worker goal
' grows by 12 per hall beyond two.
HallMore = 4
HmMin = 8
HmPeon = 13
' HmTeam 1 = HallMore only in team games (2+ enemy start halls at tick 1).
HmTeam = 1
' SolCut 1 = no more home Soldiers once our own scout found no rush (also
' during the ally sweep); 2 = none once an enemy tower is known (towers, not
' an army, are the threat); 3 = both.
SolCut = 1
' SolJob 1 = home Soldiers with nothing to do (no home or ally threat, no
' other job) attack-move with the archers' main group, 2 tiles behind it,
' once it has 6+ archers and is 15+ tiles from our main hall.
SolJob = 0
' BarInc N = Barracks beyond HomeBarracks (ExtraBar/EcoBar) only while
' nBarAll < gold workers \ N (about 620 gold/min per gold worker; an archer
' Barracks spends ~1,930/min).
BarInc = 0
' PlanCount 1 = a Peon walking to an unlaid build plan counts as a busy site
' and as that building (Farm, Barracks, ...) for the build order.
PlanCount = 1
' SplitDef 1 = a home threat while the archers' main group is 20+ tiles from
' it: send only the SdMul * threat + 2 archers nearest it (if that is at most
' half the archers); the rest keep their objective; the detachment stays until
' home has been quiet 10 s. Otherwise the old rule (all archers home).
SplitDef = 0
SdMul = 2
' EngCatMin: the Engage comparison stops counting enemy towers as enemy
' strength once this many of our Catapults are alive (2 = the old rule).
EngCatMin = 1
' CatAngle 1: while gathering, run the TowerSpots search; if CatAngMin+
' reachable attack tiles on the target are out of every other tower's reach
' (only the target can shoot the archers there), don't wait for Catapults.
CatAngle = 0
CatAngMin = 4
' CatRally 1: outside tower mode, catapults go where the army stages, not to
' the centroid of every archer (which includes reinforcements walking up):
' the hold point while falling back, the goal (rally / defence point) before
' the archers go, else CatBack tiles behind the lead group (archers within 8
' of the one nearest the goal). Moves toward home apply at once; moves away
' from home only after the new point has held for 5 seconds.
CatRally = 1
CatLog = 0
CatBack = 3
' CatLead 1 (with CatRally): the lead group must hold max(3, nArch / 4)
' archers, else the catapults stage on the main (densest) archer group.
CatLead = 1
' Engage fixes (Dec 11 human game): EngHp 1 = each of our archers counts by
' its HP share (2: only in the re-engage test); EngMemD 1 = the enemy memory decays 25% per 8 s (never
' below what is visible) instead of resetting to the visible count;
' EngWait s > 0 = before re-engaging, wait (at most EngWait s) while
' archers walking up (between the group radius and EngWaitR tiles) number
' EngWaitPct % of the group or more.
EngHp = 2
EngMemD = 0
EngWait = 10
EngWaitR = 15
' EngWaitPct = 30 (inlined)
' Economy scale-up, all only while no rush defence / home threat (ecoSafe):
' EcoHall 1 = the 2nd hall from minute EcoHallMin ahead of the Blacksmith,
' Church and Farms (unless food is out; 2 = also wood saved for it from a
' minute before); EcoHall3 = minute for a 3rd hall
' (0 = never). EcoCap > 0 = from minute EcoMin the worker goal is
' HomePeonGoal + EcoPer per extra hall, capped at EcoCap (else 30).
' EcoWood > 0 = woodcutters move to gold once wood exceeds EcoWood.
' EcoBar 1 = another Barracks (up to ExtraBar) once gold reaches EcoBarGold
' with wood 700 and food for 2 (instead of ExtraBarGold, no busy sites).
EcoHall = 2
EcoHallMin = 4
EcoHall3 = 0
EcoCap = 35
' EcoPer = 12 (inlined)
EcoMin = 6
EcoWood = 800
EcoBar = 1
' EcoBarGold = 800 (inlined)
EcoTeam = 1
' EcoMine 1 = keep expanding as mines run out: when the gold left in mines
' next to our completed halls drops below EmLow (and no hall is being
' built, up to EmMaxHall halls), the next hall goes to the nearest free
' mine (gold > EmMinGold, on our half, no hall of anyone within 9, no known
' enemy tower within 10), ahead of tech and Farms, with its full cost
' reserved. EmAlly 1 also allows mines at a live ally hall that no ally
' Peon works. Workers with no near mine try mines up to EmFar from a
' depot once wood exceeds EmWood and our near mines are nearly empty.
' EmRsv 1 = reserve the hall's cost (archers wait); 0 = place it only when
' the gold and wood are already banked (no reservation); 2 = like 0, and
' reserve once the gold left near our halls is below 10000.
EcoMine = 1
EmRsv = 0
EmLow = 25000
EmMinGold = 5000
' EmMaxHall = 6 (inlined)
EmAlly = 1
EmFar = 70
EmWood = 2000
' EmUse N (EcoMine 1): N+ gold workers on one mine far from our halls put the
' next hall at that mine (any side; see the scan).
EmUse = 4
' EmCheap 1 (EcoMine 1): the same mine scan at a lower instruction cost
' (ally Peons and enemy fighters listed once per pass, one distance per
' known tower); play-identical. Long 3v3 peak decisions spent 60-80k here.
EmCheap = 1
AllyWatchMin = 30
AllyWatchT = 60
' AwSize 1: the lookout's death raises the ally alert only if an army of at
' least AllyWatchMin / 2 (EngW tenths) was seen at the watch point in the
' 10 s before (strays that pick off the lookout don't pull the archers).
AwSize = 1
' RetFight 1: falling-back archers turn and fight a fighter on their heels
' or in their way when the archers within 4 outnumber its group; when
' outnumbered and it blocks the way home, they step 5 tiles round it.
RetFight = 0
' TowerRet 1: falling-back archers (hold point) whose straight path passes
' within reach + 2 of a remembered armed enemy tower walk round it (sub twWay);
' 2 = the same and print each detour order (TWRET).
TowerRet = 1
' ThrRet 1: never fall back into what we flee from. Falling-back units are
' clustered (6-tile cells); each cluster with enemy fighters within 12 (and
' then armed towers near it) and more than 5 from the hold point keeps the
' hold point only if that bearing is open and the straight walk clear, else
' walks to a flee point in the open gap (3+ sectors of 22.5 degrees) whose
' direction is nearest home, else the widest gap (subs rtPlanA/B, re-planned
' every 1 s); without fighters, archers walk round towers (twWay).
' 2 = the same and print every cluster plan (RETRT).
ThrRet = 0
' ThrNar (with ThrRet): narrower rule, threats on the walk home only. A
' cluster plans round enemy fighters only when one stands ahead of it on the
' straight walk to the hold point (within ThrCor tiles of the line, past the
' cluster centre, at most 3 beyond the hold point); fighters chasing from
' behind or from the side are ignored and the cluster walks straight home
' (towers: TowerRet routing as before).
ThrNar = 0
ThrCor = 5
' ThrPair (with ThrRet, 0 = off): no cluster plan while archers x visible
' enemy units exceed ThrPair (biggest fights: everyone walks to the hold point
' with TowerRet routing as before).
ThrPair = 0
' RetCoh 1 (diagnostic, prints only): RETCOH line when a fall back ends
' (re-engage or hold cancelled): archers near the main group / hold point,
' flee and tower-detour walkers, clusters and their distance to the hold point.
RetCoh = 0
' TgtPri (bits, 0 = off): target priority at a town. The engine's attack-move
' takes any building in sight over a unit more than ~5.6 tiles away (1.25 x
' archer reach), so archers stood shooting a Town Hall while Peons worked 6-7
' tiles off. 1: an archer whose nearest enemy unit is a Peon or 7-8 tiles away
' and with no enemy
' fighter within 6 shoots the nearest Peon within TgR (not in a mine or hall)
' by an explicit attack order, unless the Peon is in known armed tower reach or
' more than TgLeash from the archers' goal (else attack-move as before; units
' out of reach fall back to the march order). 2: also an explicit order on the
' nearest enemy fighter when it is 6-8 tiles away (beyond the engine's pursuit
' radius; hysteresis 5). 4: catapults (outside tower mode, not falling back)
' with no enemy fighter within 4 shoot an armed tower, else the nearest other
' enemy building, 5-9 tiles away, by an explicit order. 8: print (TGT).
TgtPri = 5
TgR = 7
TgLeash = 14
' TgTw > 0: no Peon hunting (TgtPri 1) by an archer within reach + TgTw of a
' known armed enemy tower.
TgTw = 0
TowerEngV = 4
CatOn = 1
' CatArch = 6 (inlined)
CatMax = 3
' CatWait = 180 (inlined)
CatPre = 0
SmithMin = 99
' Early catapults: CatGap s between catapult queues (was fixed 35);
' SmithArch N > 0 = the Blacksmith also once N archers exist (CatPre then
' follows), regardless of SmithMin.
CatGap = 35
SmithArch = 0
' Tower sieges (all 0 = off). Reach = range + 1 from a known armed tower's
' footprint centre (Guard 7, Cannon 8).
' SgStage 1: the staging point stands reach + SgStageM (enemy archer range 4
' + 1) from every known armed tower (12 Guard / 13 Cannon), still on the
' approach line (out to StageDist + 24; else the old rule); "staged" = within
' 6 of it, or within 10 and no nearer the target tower than it.
' SgCalm 1 (gathering): enemies within reach + 2 of any armed tower near the
' target are ignored unless within 4 (our range) of the archer; an archer
' inside reach + 1 of any of them walks out to the staging point round
' towers (twWay) instead of the target-only dT <= 9 rule.
' SgBleed 1 (catapult wait): SgBleedN archers lost since the wait (or the last
' back-off) began backs the staging point off 6 tiles from the tower (at most
' twice; toward the forward rally when blocked); 2 = the same, but end the wait (assault) when TowerWave+
' are staged; 3 = 2, and a group still short of TowerWave after both
' back-offs falls back 12 tiles further toward the forward rally (fwdX, fwdY)
' and waits there (staging restored to the first point when the wait ends).
' Losses = drops in the archer count while waiting (any archer). SgBleedP > 0:
' the loss trigger is also SgBleedP % of the archers at the wait start
' (whichever is fewer, but at least 3). SgEta > 0: end the wait when the nearest catapult is more
' than SgEta s from the staging point (catapults walk 0.67 tiles/s) and
' TowerWave+ are staged.
' With SgStage 1 or after a back-off, the assault takes in archers within
' the staging point's distance + 10 of the target (not only 16), so a group
' staged further out joins the assault.
' SgLog 1 (prints only): RUSH siege lines with the staging point and its
' reach, the enemies the gather ignores (count per 5 s) and why the catapult
' wait ended.
' SgCatFwd 1: outside tower mode, while armed towers are known or a siege
' staged within SgCatT s, catapults rally at the last staging point when the
' army's lead group is no nearer the enemy (not to ally help / home-side
' moves unless home is under attack); while gathering they go to the
' staging point at once.
' SgCatRet 1: catapults with fewer than SgEsc archers within 8 and an enemy
' fighter within 9 (or an armed tower within reach + 2) walk to the hold /
' forward rally and stay there 45 s unless escorted again.
' SgCatPro 1: catapult production also while 2+ armed towers were ever seen
' (they get rebuilt where they stood), not only while one is known alive.
SgStage = 0
SgStageM = 5
SgCalm = 0
SgBleed = 0
SgBleedN = 6
SgBleedP = 0
SgEta = 0
SgLog = 0
SgCatFwd = 0
SgCatT = 300
SgCatRet = 0
SgEsc = 3
SgCatPro = 0
' CatBomb 1: blanket volleys at enemy unit clumps near our catapults (port of
' the siege bot's controller, players/siege.bas): the densest clump (units
' within BmClumpR) within BmJoinR of ready catapults; pattern by stone count
' (diamond / centre+diamond / pentagon / filled hexagon s 2 + outer ring);
' each point gets the nearest ready catapult 4+ tiles away; catapults step
' toward their point (facing), those out of BmFireR walk closer, then fire
' orders go out staggered by flight time so the stones land together, and
' the bombard is cancelled after the shot. No volley while one of our units
' is within BmFfC (Chebyshev) of the clump centre; single points with one of
' ours within BmFfR/10 tiles are dropped. Only outside tower mode.
' BmHold 1 = catapults never fire on their own (keeps reloads in step).
CatBomb = 0
BmHold = 1
' BmJoinR = 12 (inlined)
BmClumpR = 3
BmClumpMin = 3
BmVolMin = 2
BmFireR = 7
' BmFfC = 3 (inlined)
' BmFfR = 25 (inlined)
' BmAim = 30 (inlined)
BmLog = 1
' BmFlee N > 0: catapults with an enemy army unit within N tiles step away.
BmFlee = 0
' Catapult reload in ticks (cooldown 320 WC1 ticks), tracked by the controller.
' CatReload = 190 (inlined)
' ScoutR = 34 (inlined)
EngRatio = 100
EngHyst = 20
EngR = 9
ArchDodge = 1
' DodgeHp = 70 (inlined)
' DodgeLen = 3 (inlined)
' DodgeTicks = 12 (inlined)
' DodgeCd = 48 (inlined)
EngW = 0
WaveSafe = 2
' WaveIn = 115 (inlined)
' WaveOut = 70 (inlined)
WaveMem = 60
WaveBlind = 8
SolGroup = 1
ArchRR = 24
' WkGrid 1: work savings that play the same games as 0. With 40+ live enemy
' units seen, they go into 12-tile cells once per decision, so the archers'
' nearest-enemy scan and the Engage contact search only look at the 3 x 3
' cells round each archer; EngMain counts on archer positions cached once;
' enemy units outside the box of our (and allied) halls plus the guard radius
' skip the per-hall threat loops.
' 2 = also: EngMain (32+ archers) is refreshed on its own tick (mod 24 = 11)
' instead of inside the Engage check; above 64 archers only (beyond the 55
' cap): scheduled archer control (an archer with an enemy within 12 at its
' last check is handled every HotMod ticks, others every ColdMod ticks, at
' most AlBudget archers per decision, round robin from where the last budget
' ran out); the Engage contact search tries at most 8 of those hot archers;
' EngMain from ~16 sampled candidates.
' 3 = 1 + the schedule only, 4 = 1 + the Engage sampling only (diagnostics),
' 5 = 1 + uniform cadence extended above 4 * ArchRR archers (option a).
WkGrid = 2
' WkPair (with WkGrid 2): the above-64-archer regime (sampled Engage contact
' search and EngMain, scheduled archer control) also runs while our archers x
' visible live enemy units exceed WkPair (0 = off): in joint fights 47 archers
' met 97 enemy units at 367k work / 286k instructions.
WkPair = 1500
' RgGrid (bits, 0 = off; card t_23d6849d; exact: every bit plays the same
' games as 0). 1: the Regroup anchor check (every 3rd tick: which archers
' have an enemy fighter within 8) looks only at the fighters in the 3 x 3
' cells of an 8-tile grid round each archer instead of all of them (up to
' 64): 77 archers x 64 fighters cost 160k work per decision (VM fault at 72+
' archers in long 3v3 games). 2 (WkGrid 1+): the archers' nearest-enemy
' scan reads the own 12-tile cell first and skips neighbour cells whose
' nearest tile is farther than the best so far. 4 (WkGrid 1+): the same
' pruning in the Engage contact search.
RgGrid = 7
' RgCheap 1 (RgGrid 1): the same Regroup anchor at a lower instruction cost;
' play-identical (card t_17aace76). An archer no nearer our hall than the
' best anchor so far is not searched, and each 8-tile cell keeps the box of
' its fighters: a cell whose box misses the archer's 8-tile square is
' skipped, a hit in a non-corner cell needs no walk. Long 3v3 decisions spent
' up to 92k here (80 archers x 64 fighters just out of reach).
RgCheap = 1
' SsCheap 1: the AntiTower tower-spot sort + spacing (tick 2 of the spot
' search, SpCheap bit 2 off) at a lower instruction cost; play-identical
' (card t_1200f173). The selection sort over up to 64 spots plus the spacing
' pass cost up to 66k in long 3v3 decisions; with the knob a few k.
SsCheap = 1
' EcCheap 1 (WkGrid 1+, RgGrid 4): the same Engage contact pair at a lower
' instruction cost; play-identical (card t_bc3792bb). Each 12-tile cell keeps
' the box of its listed fighters (and one box for all of them): an archer or
' cell whose box is farther than the best pair so far (or as far, from
' another archer) is not walked. 21 archers x 64 fighters in contact cost up
' to 76k per Engage decision in long 3v3 games.
EcCheap = 1
' Unstick: a unit the engine reports as moving that has not left its tile for
' 3 s, with no enemy within 8 and not near its goal, side-steps 3-5 tiles
' across its heading, then gets its order back (unstick section at the end).
' 1 = archer-group units (archers, rush Soldiers, summons) on a travel order
' more than 5 tiles from its goal (march, walk, fall back, regroup, out of
' tower reach) + Peons walking to a mine / tree / drop-off (not at the mine
' exit or the drop-off). 2 = 1 + Peons walking to a build or repair.
' 3 = the archer group only. 4 = every unit kind (home army, catapults,
' casters too: they park next to unreachable goals, so it misfires). 0 = off.
Unstick = 3
' HotMod = 2 (inlined)
' ColdMod = 8 (inlined)
AlBudget = 16
EngGrp = 15
EngIn = 115
EngOut = 90
EngMinT = 5
' EngSight = 12 (inlined)
' EngBack = 10 (inlined)
' RushDef: 1 = once the scout sees the rush, until RdArmy Soldiers stand at
' home with no threat there: no Peons beyond RdPeons (the mine is saturated),
' Soldiers only, Mill held. 2 = also the 2nd home Barracks at once.
' With RushDef: an enemy building within RdBldR of our main hall (a proxy
' tower or Barracks) is the home Soldiers' target, its builder first; once
' armed (Guard/Cannon) only with RdTwArmy+ army strength.
RushDef = 1
RdPeons = 10
' RdArmy = 8 (inlined)
' RdBldR = 20 (inlined)
RdTwArmy = 4
' Tower-rush defence (card t_869fac21, results/trush_defence.md; 0 = off).
' TvCover 1: the home Soldiers' trespasser target (RushDef / Territory) is
' never an armed enemy tower, nor a building or builder within reach + 1 of
' a known armed enemy tower (a Soldier does 1 damage per hit to a Tower; the
' Guard kills it in ~6 s). Once only such buildings trespass the target is
' empty, so the rush defence (Peon cap, Mill hold) can end as usual.
TvCover = 1
' TvHall 1: no expansion hall at a mine within reach + 4 of a known armed
' enemy tower, or whose straight line from the main hall passes within
' reach + 1 of one (plain expansion and EcoMine).
TvHall = 1
' TvRally 1 (home mode): the archers' home rally (fwdX, fwdY) and the home
' Soldiers' rally (rpX, rpY) move along the line through the main hall
' (toward it, then past it) to the first passable point outside reach + 3
' of every known armed enemy tower (back when the towers fall).
TvRally = 1
' TvRd 1: an enemy Tower more than 12 tiles from our hall centre (scout
' sighting or a trespassing building) does not switch the rush defence on
' (Peon cap, Mill hold, Soldiers only): it is a tower chain, not a proxy in
' our base; the home Soldiers still take unarmed, uncovered trespassers.
TvRd = 1
' TvSol N > 0 (with TvRd): once a tower chain is recognised, HomeSoldiers
' drops to N (Soldiers cannot hurt towers; Blacksmith and catapults sooner).
TvSol = 0
' TvSiege 1: with a catapult alive and a known armed enemy tower within 40
' of our main hall, the archer wave may go at HomeWave archers without the
' WaveSafe gates (WaveBlind with no enemy army seen): AntiTower then takes
' the towers down with the catapults.
TvSiege = 1
' RdMil Peons (militia) attack the builder of an unarmed base building.
' RdMil = 4 (inlined)
' Territory (home defence): our territory = within TerR tiles of any of our
' buildings (a TerCell-tile grid restamped every 48 ticks). Every enemy unit
' or building inside it is a trespasser to remove: units count toward the
' nearest hall's threat (not just within HallGuardRadius of a hall), buildings
' are attacked (towers first, builder first); the Soldiers go in once they
' outweigh the enemy near the target by TerIn %, else gather at the hall.
' ReScout 1 (after the opening scout's clear): one Soldier patrols our (and
' the ally's) territory nonstop - hide-spot rows, round each hall - and drops
' out to fight while there is something to defend; another Soldier (trained if
' needed) walks the enemy bases every EsPeriod s. Until minute ReScRushMin a
' rush sighting re-opens the rush defence (the clear is provisional).
' OpenMix 1: a per-game draw mixR 0-99 (no RNG host call: a hash of the
' forest pattern in the 31x31 tiles round our own start, so each seat draws
' independently and a seed + seat always draws the same). mixR < MixProxy:
' proxy-Barracks Soldier opening (ProxyMacro); next MixWave: the home Soldier
' wave (Probe); else the default opening.
OpenMix = 0
' ProxyMacro 1 (with Opening 1): the forward (proxy) Soldier Barracks hands
' over to the home archer + catapult macro once it has trained ProxySol
' Soldiers or failed; if an enemy unit comes within ProxySeenR of the site or
' builder before the Barracks stands, the proxy is abandoned (foundation
' cancelled) and the macro starts at once.
ProxyMacro = 0
' ProxySol = 6 (inlined)
ProxySeenR = 7
MixProxy = 25
' MixWave = 25 (inlined)
' Healers 1: a Church from minute HealMin once the Mill stands and HealArch
' archers exist, Flesh Bind research, then one Cleric per HealPer archers (at
' most HealMax). Clerics follow the archers' centre 2 tiles back toward home
' and heal on their own (Auto Heal is on by default).
' Healers 2: also Raise Dead (after Flesh Bind; Clerics auto-raise).
' HealBank: the Church and Clerics only while this much gold is banked.
' Late spending (all off by default). FoodMax: Farms are built while the food
' cap is below it (engine max 300). LateCat: from minute LateMin with LateGold+
' banked, Catapults up to LateCat even without a known tower. Mages (max
' count): from minute LateMin with LateGold+ banked, a Church, Daemon research
' (8,000) and Mages; a Mage with 255 mana casts Daemon when an enemy fighter is
' within 8 of it; summons join the archer group. CastLead 1: Clerics and Mages
' follow the main archer group (EngMain) instead of the centroid of all archers.
FoodMax = 150
LateCat = 6
LateMin = 14
LateGold = 2500
Mages = 2
CastLead = 1
Healers = 1
HealMin = 8
HealArch = 12
HealPer = 2
HealMax = 16
HealBank = 2000
' HealRsv 1 (card t_3b0f4323): no HealBank wait; wanting the Church reserves its cost, the
' Flesh Bind gold (750) is held back from the Barracks until the research starts, and a due
' Cleric reserves its 700 (all 0 = the old play).
HealRsv = 1
' HealEngV: archer-equivalents a nearby Cleric (30+ mana) adds to the Engage
' count (it heals the archers), so the army does not fall back from fights the
' healing wins.
HealEngV = 1
ReScout = 0
' ScoutNat 1 (with ScoutClear): after its own points the opening scout also
' walks to our natural (the nearest mine that is not the home mine) before
' the search counts as clear and before the ally sweep. An enemy building or
' fighter within 10 of that mine counts as a rush seen.
ScoutNat = 1
EsMin = 0
EsPeriod = 90
' ReScRushMin = 6 (inlined)
Territory = 1
' TerR = 14 (inlined)
' TerAlly 1: an enemy tower or Barracks within TerAllyR of a live ally hall
' (and within TerAllyD of our main hall, outside our own territory) is a
' target too: an unfinished one goes to the Soldiers like a building in our
' territory (no rush defence, no militia), and the archers make it their
' objective (from 4 archers if unarmed, TowerWave if an armed tower, where
' AntiTower takes over) while nothing threatens home.
TerAlly = 1
' TerAllyR = 14 (inlined)
' TerAllyD = 70 (inlined)
TerCell = 6
' TerIn = 115 (inlined)
MilPer = 0
MilMax = 16
MilR = 10
MilPull = 2
MilLead = 0
' TeamLT: team mail in Andre's LT protocol (beliy.bas mzSend / mzKnob): a
' 21-byte DM "LT" + kind + tx ty cx cy (3 digits) + w (6) to each allied seat,
' kind M march, S staged/coming, E entering, H holding at the target; t = the
' target hall, c = our archer centroid, w = sum of his unit weights (archer
' 194, Soldier 100, Knight 323, Catapult 300). 1 = read + act + send,
' 2 = send only (reads and logs, acts on nothing), 3 = read + act, no send.
' Acting: join a fresh allied S/E/H (or M heavier than us) target within
' reach, wait up to 40 s at a stage 22 short of a shared target for a slower
' allied group, count allied E/H weight within 15 of our main group in Engage.
TeamLT = 1
' TeamAct: which TeamLT 1/3 reactions run (sum): 1 join, 2 team wait, 4 Engage
' counts allied E/H weight.
TeamAct = 6
' JoinPct: the join needs an allied M weight >= JoinPct% of ours (S/E/H:
' >= JoinPct/2 % and 500). Variants before JoinPct joined any S/E/H >= 500.
JoinPct = 100
' Pings 1: map pings for allies (humans): Attack at our wave/engage/tower
' targets, Defend at our hall / an ally hall we help, Warning at a sighted
' threat, Fallback at the hold point; 10 s per kind, 3 s between any two.
Pings = 1
' PingNo (bits, 0 = off; card t_45c06a04): Pings 1 sends no ping of kind K when
' bit 2^K is set (2 Attack, 4 Defend, 8 Warning, 16 Fallback). Wave13 obeys
' allied Defend pings (sends its army to the pinged hall) and Attack pings.
PingNo = 0
' MmComms (bits, 0 = off): speak macromackie v40's H2 ally DM protocol, only
' with allied seats that sent us "H2 HI" (his opening handshake). 1 reply HI
' once per such ally and send C<lane> once when an enemy start hall falls;
' 2 his Mid's focus lane (F/GO) is our rush target; 4 his Mid's GO launches
' our waiting archers (2+); 8 with a v40 Mid ally, before his first GO and
' 5:00, hold our waves at his river staging point and vote R<our lane>
' there (5+ archers); 16 send H<our lane> (every 96 ticks, before 15000)
' while MmHThr+ enemy units threaten a hall within 25 of our start hall
' (each H pulls his army to our start hall for 4 s); 32 reply HI only once
' his Mid seat has said HI (his HI repeats every 2 s until 0:08), so a lone
' v40 wing keeps Solo-Carry; 64 on his Mid's first GO our Soldiers
' attack-move with his push onto the focus hall for up to 4 min (until a
' home threat of 3+). TEAM mc / TEAM mcsum / TEAM mcjoin log lines.
' MmMid (we are the Mid seat, seat mod 3 = 1): 0 no handshake (his seats
' stay Solo-Carry), 1 handshake and follow, 2 also send F<our target lane>
' every 2 s and GO<lane> at each of our waves.
MmComms = 0
MmMid = 0
MmHThr = 8
' CoOp (bits, 0 = off; card t_45c06a04): fight together with macromackie v40
' allies (the seats that sent us "H2 HI"). 1 listen: read his H2 mail (no
' MmComms needed; nothing is sent), track his field army by shared vision
' every 24 ticks, COOP log lines. 2 also reply H2 HI once per v40 ally, only
' once a v40 Mid seat has said HI (his handshake: a lone v40 Mid leaves
' Solo-Carry for team mode; a lone v40 wing keeps Solo-Carry). 4 / 8: our waves
' walk with his field army / hold while he has none (see 'CoOp 4' below).
' 16: our home Soldiers join his first push before CoJoinT s ('CoOp 16').
' 32: when our engaged group falls back while his field army is within 25 of
' the fight, our Fallback ping goes to his army's centre instead of our hold
' point (Wave13 obeys an allied Fallback near its formation; v40 ignores it).
' 64: send no Defend ping while a macromackie ally (one that sent H2 HI) is in
' the game (Wave13 sends its army to every allied Defend ping; v40 ignores them).
' 128 (with 2): the HI reply waits until 4 s and goes to the Mid seat only, and
' only when that Mid is our only macromackie ally.
' CoField: a fighter is in the field CoField+ tiles out from our map edge.
' CoMinN: his field army counts from CoMinN fighters. CoHoldT: max hold, s.
' CoFwd: bit 4 follows only while his army's centre is CoFwd+ tiles out from
' our map edge (90 = in the enemy half: join his attacks, not his waiting).
CoOp = 195
CoField = 40
CoMinN = 6
CoHoldT = 60
CoJoinT = 300
CoFwd = 0
' TeamDef (bits, 0 = off; team games): early team defence against a
' coordinated rush on one of our seats (macromackie v40's three-seat Soldier
' ball lands on our middle seat at ~5:00).
' 1: detect. Every 0.5 s before minute TdMin: the friendly hall (ours or an
'    ally's) with the most enemy fighter weight (unitValueW tenths: Soldier 5,
'    archer 10) within TdR; TdN Soldier-equivalents or more (TdN * 5) raise the
'    alert for that hall (TD lines; a Defend ping with Pings 1). It ends once
'    the weight within TdR + 8 of it stays below half of that for 15 s, or the
'    hall is gone.
' 2: an ally's hall alerted and no threat at our home (homeThr < 3): the
'    archers go to its defence point (TdBack tiles behind the hall, away from
'    the enemy side) and stay while the alert lasts; no Engage fall back.
' 4: the home Soldiers go there too (as one group).
' 8: our own hall alerted: the archers hold at its defence point instead of
'    walking out to the nearest attacker (no Engage fall back), and the home
'    Soldiers hold at the hall, fighting only enemies within TdHoldR of it.
' 16: print the alert state every 2 s while it is on (TDS lines).
TeamDef = 7
TdN = 8
TdR = 28
TdMin = 6
TdBack = 3
TdHoldR = 8
' TdWork 1 = cheaper alert scan (other phase, bounding-box prefilter); 0 = as first tested.
TdWork = 1
' TeEco (bits, 0 = off): team-game economy (team = 2+ enemy start halls at
' tick 1, home mode). 1 the 2nd hall from TeHallS seconds, right after the
' first Barracks (ahead of Barracks #2, tech and Farms), unless our own hall
' is the TeamDef target or homeThr >= 3; TeMidToo 0 = side seats only (our
' start hall not between two allied halls), 1 = every seat. 2 worker goal
' TePeon on one hall, TePeon2 once two are up (middle seat: only from
' minute TdMin; with 256 only once the hall may go). 4 once the 2nd hall is up:
' banked wood over TeWood sends cutters to gold, and the gold/wood
' rebalance moves a worker every 0.5 s. 8 no Keenflight research while
' that hall is wanted and unplaced. 16 the hall ahead of Farms and the
' Lumber Mill too (only with no other site going). 32 TES debug prints.
' 64 opening (first TeOpS s): the start mine is filled (6) before wood,
' then wood for the hall while it is wanted. 128 while wood binds that
' hall, gold is held back only in proportion to the wood banked.
' 256 the hall waits out the opening fight: never while a TD alert is on,
' and before TeHallS2 s only once an alert has come and gone.
' TE log lines.
TeEco = 0
TeHallS2 = 330
TeOpS = 150
TeHallS = 180
TeMidToo = 0
TePeon = 20
TePeon2 = 32
TeWood = 600
' KeenArch (0 = off): Keenflight waits until we own N archers (N < 0: team
' games only); wave 1 doesn't wait for the research then.
KeenArch = 0
' MirScan (bits, 0 = off): mirror-invariant scans for the left seats (side 1).
' The battle map mirrors each lane in x, but west-to-east scans and
' first-found ties pick different mirrored spots on the two sides.
' 1 ringPlace (Barracks, Farms, Mill, halls) scans east to west on the left.
MirScan = 1
' TePeonMax N (0 = off): in team games (2+ enemy start halls, home mode)
' the worker goal is at most N until a 2nd hall is done (lean opening).
TePeonMax = 0
' Bar2S N (0 = off): Barracks #2 (the HomeBarracks rule) not before N s;
' N < 0: only in team games, not before -N s.
Bar2S = 0
' ---- rules audit 1, section 7 (runs/rush_rules.py, results/rush_rules1.md); all 0 = the old play.
' EtReuse 1 (HARD RULE 5): the known armed enemy tower list (nEt) reuses a slot whose tower is
' down (etAlive 0) before appending, and holds 64 towers instead of 32.
EtReuse = 0
' RaWind (bits, 0 = off; HARD RULE 4): no new order inside an attack wind-up (pw6: archers 9 ticks).
'   1 the archer kite (stepAway from melee) waits until RaKiteW ticks after the swing was first seen
'     (the old rule took the first sight of state 3 as the release, a pw5 assumption);
'   2 the Regroup 12-tick move and 4 the ArchDodge step skip an archer inside that window;
'   8 Cleric / Mage follow moves and 16 the SolGroup 24-tick refresh and the focusHall attack skip a
'     unit in state 3 (Attacking); 32 the micro's switch to attackMove (from rally, regroup, TgtPri
'     or a new enemy) waits for the archer's swing to land.
'   64 that switch and 128 the rally / regroup attackMove skip an archer in state 3 (Attacking).
'   256 (with 2 / 4): an archer inside reach + 1 of a known armed tower (etAlive) is not held by bits
'     2 and 4 (it obeys Regroup / ArchDodge in its wind-up; HARD RULE 1 wins over rule 4).
'   512 the TgtPri attackUnit waits out the wind-up (as bit 2); 1024 it skips an archer in state 3.
RaWind = 0
RaKiteW = 7
' EngCap 1 (HARD RULE 5): Engage tries up to 32 hot archers (not 8) as the contact archer, and counts
' up to 128 enemy fighters (not 64; nEa and the WkGrid index gcQ stay equal).
EngCap = 0
' IdSlot 1 (HARD RULE 5): a per-unit slot (id mod 1024: Unstick, archer micro) held by another live
' unit is not stolen; the newer unit waits until the slot frees (no thrash between two live units).
IdSlot = 0
' RaEmpty 1 (HARD RULE 3): the MillByCutter builder is an empty-handed woodcutter.
RaEmpty = 0
' TwSafe (bits, 0 = off; HARD RULE 1) keeps builders and units out of known armed towers' reach:
'   1 the stalled-site helper skips a site within reach + 2 of one; 2 trySite rejects such a site;
'   4 TeamDef's defence point does not override the staging goal in tower mode (tMode >= 1);
'   8 a catapult closing on an unseen tower steps to 8 then 7 tiles, never 6 or into the tower;
'   16 the fallback staging point keeps reach + 3 (not 8) from every tower;
'   32 EcoMine rejects a mine within reach + 12 (not 10) of a tower.
TwSafe = 0
' Opening contract (results/compose.md): parts (parts/open/*.bas) are pasted after the
' '@slot lines by tools/compose.py; without parts these lines are comments and every op*
' name below is 0. Slots: knobs, subs, step (after the in-flight resolve), build (before
' the building chooser), train (home troops).
'@slot knobs
' ==== part open_v10: knobs
DIM mlId(31)
DIM mlTg(31)
DIM mlOut(511)
DIM swX(9)
DIM swY(9)
' ==== end part open_v10: knobs

' Militia Peons by id mod 512 (the worker loop leaves them alone; set by the v10 part's militia).
' DIMmed here because the host reads it: an array a part DIMs is missing without the part.
DIM mlFlag(511)

DIM eaI(127)
' RgGrid: 8-tile cell heads (stamp worldTick * 64 + fighter + 1) and chain links.
DIM rgHd(1023)
DIM rgNx(63)
' RgCheap: the box (min/max x and y) of each cell's fighters, valid while rgHd's stamp is current.
DIM rgLoX(1023)
DIM rgHiX(1023)
DIM rgLoY(1023)
DIM rgHiY(1023)
' EcCheap: ebSt cell stamp; ebX0-ebY1 box per listed occupied cell (ebCl id, ebCa / ebCb x / y);
' per 6-tile quarter (4 * cell + quarter) a stamp, chain head and box; per fighter x, y, next.
DIM ebSt(1023)
DIM ebX0(1023)
DIM ebX1(1023)
DIM ebY0(1023)
DIM ebY1(1023)
DIM ebS6(4095)
DIM ebH6(4095)
DIM ebU0(4095)
DIM ebU1(4095)
DIM ebV0(4095)
DIM ebV1(4095)
DIM ebFx(127)
DIM ebFy(127)
DIM ebFn(127)
DIM ebCl(127)
DIM ebCa(127)
DIM ebCb(127)
' SsCheap: per-distance heads and links of the spot sort, stamped 12 x 12 grid of kept tiles.
DIM ssHd(15)
DIM ssNx(63)
DIM ssGd(143)
DIM etId(63)
DIM spTq(63)
DIM etX(63)
DIM etY(63)
DIM etAlive(63)
DIM etSeen(63)
DIM ehX(39)
DIM ehY(39)
DIM ehOwn(39)
DIM ehAlive(39)
DIM ehSeen(39)
DIM ehId(39)
DIM hId(9)
DIM hX(9)
DIM hY(9)
DIM hHp(9)
DIM hDone(9)
DIM hThr(9)
DIM hThrX(9)
DIM hThrY(9)
DIM hThrD(9)
DIM aX(15)
DIM aY(15)
DIM aOwn(15)
DIM aThr(15)
DIM aThrX(15)
DIM aThrY(15)
DIM aThrD(15)
DIM amId(127)
DIM amX(127)
DIM amY(127)
DIM amSub(127)
DIM amIdle(127)
DIM barId(7)
DIM mnX(63)
DIM mnY(63)
DIM mnId(63)
' EmCheap lists (sub emScan): ally mining Peons, enemy non-Peon units.
DIM emPx(255)
DIM emPy(255)
DIM emFx(255)
DIM emFy(255)
DIM mnVisit(63)
DIM blkX(7)
DIM blkY(7)
DIM catId(15)
DIM catI(15)
DIM rbId(3)
DIM rbHome(3)
DIM acId(127)
DIM acI(127)
DIM fireId(1023)
DIM leI(255)
DIM wpI(31)
DIM lnX0(9)
DIM lnY0(9)
DIM lnX1(9)
DIM lnY1(9)
DIM fireTick(1023)
DIM kMode(1023)
' dgInfo: 0-1023 dodge, 1024-2047 WaveSafe memory, 2048-2079 known tower reach,
' 2080-2335 attack tiles (x, y), 2336-3687 flood fill, 3688-4711 per-unit tile,
' 4712-5735 per-unit last order, 5736-5863 tile owner.
' 8200-8215 Cleric ids (Healers); 8216-8223 Mage ids, 8228-8235 last cast tick (Mages).
' 8100-8131 patrol points (x, y); 8140-8159 enemy-scout points (x, y).
' 6240-8088 territory grid (Territory: TerCell-tile cells = stamp tick when ours).
' 6100-6227 in-flight orders (16 x 8: type, target, kind, tick, gold, wood, base, tag).
' CatBomb (slot = catapult id mod 1024): 8240 ready tick, 9264 fire-order tick,
' 10288 / 11312 landing point x / y, 12336 flight ticks / fired flag, 13360 last
' fire tick, 14384 busy-until tick, 15408 id (init check); per catapult list
' index: 16432 point, 16448 joined; 16464 / 16480 pattern along / across (16),
' 16496 volley victim ids (32), 16528 clump member ids (32), 16560 zone list (64).
' EcoMine: 16640-16703 per mine (mnId index): skip as a hall site until tick.
' RfBatch: 16768-17791 released archer id (slot = id mod 1024). Hunt 2: 17792-17855 grid cell seen tick.
' WkGrid: 17856-18879 cell heads (tick * 512 + leI slot + 1); per leI slot 18880 next, 19136 x, 19392 y,
' 19648 Engage index (-1 = Peon / past 64); 19904-20927 per archer slot (id mod 1024): tick handled * 2 + hot.
' 20928 / 21056 archer x / y cache (EngMain, 128 each); 21184-21187 ally hall box, 21188-21191 own hall box
' (min x, max x, min y, max y of the halls listed so far this decision).
' Unstick: 21192-27335 (six blocks of 1024 per unit slot, see the unstick section).
' 27336-28871 OpenSplit pending harvest orders per peon slot (id mod 512):
' 27336 + slot issue tick, 27848 + slot resource (1 gold, 2 wood), 28360 + slot id.
' TeamLT/Pings 28872-28959: per allied seat o (0-7) 28872 + o last LT tick,
' 28880 kind (1 S, 2 E, 3 H, 4 M), 28888 tx, 28896 ty, 28904 cx, 28912 cy,
' 28920 w; 28928 + kind last ping tick, 28935 last ping (any); 28936 last send
' tick, 28937 last send kind, 28938 rx log tick, 28939 joined ally + 1,
' 28940 join tick, 28943 team wait on, 28944 its start, 28945 / 28946 stage point,
' 28947 its target (x * 1000 + y),
' 28948 sends, 28949 pings, 28950 messages read, 28951 / 28952 last Defend ping.
' 28960 + slot: TowerRet detour waypoint issued (x * 256 + y).
' 29984-29991: EmUse far-mine tally (4 mine ids, 4 worker counts).
DIM dgInfo(29999)
' ThrRet state (see sub rtPlanA for the layout).
DIM rtA(15199)
' Soldiers first seen next to the forward Barracks belong to the rush group.
DIM clsId(1023)
DIM rsTag(1023)
' TgtPri 4: obs indices of enemy non-tower buildings seen this decision;
' per catapult slot (id mod 1024) the building it was ordered onto (0 = none).
DIM tgB(63)
DIM tgCt(1023)
' CatHomeFix: tick a catapult (id mod 1024) was first seen attacking (0 = not).
DIM tgCw(1023)
' MmComms state (see sub mcRx).
DIM mcSt(63)
' SgCalm: armed towers near the target tower (x, y, reach per entry).
DIM sgTw(47)
' rules audit 1: one-shot CAP log flags; armed-tower reach (was etR(q)).
DIM capLg(63)
DIM etR(63)
' Replay fixes 2: SplitDef detachment (see the r2 subs).
DIM r2A(2143)

' In-flight orders (InFlight = 1). flAdd records one; flResolve (once per
' tick, after the scan) clears the ones whose effect shows, drops the ones
' older than 72 ticks (rolling back their counter), and totals the rest.
sub flAdd(fty, ftg, fkd, fgo, fwo, fbs, ftag)
  if InFlight = 0 then
    exit sub
  end if
  for fj = 0 to 15
    fb = 6100 + fj * 8
    if dgInfo(fb) = 0 then
      dgInfo(fb) = fty
      dgInfo(fb + 1) = ftg
      dgInfo(fb + 2) = fkd
      dgInfo(fb + 3) = worldTick
      dgInfo(fb + 4) = fgo
      dgInfo(fb + 5) = fwo
      dgInfo(fb + 6) = fbs
      dgInfo(fb + 7) = ftag
      flGold = flGold + fgo
      flWood = flWood + fwo
      gNow = gNow - fgo
      wNow = wNow - fwo
      flSent = flSent + 1
      flN = flN + 1
      exit sub
    end if
  next
  if capLg(18) = 0 then
    capLg(18) = 1
    print "CAP in-flight order table full (16): order not tracked t "; worldTick
  end if
end sub

sub flBusy(fbt)
  flB = 0
  if InFlight = 0 then
    exit sub
  end if
  for fj = 0 to 15
    fb = 6100 + fj * 8
    if dgInfo(fb) <> 0 and dgInfo(fb + 1) = fbt then
      flB = 1
    end if
  next
end sub

sub flKindPending(fkp)
  flB = 0
  if InFlight = 0 then
    exit sub
  end if
  for fj = 0 to 15
    fb = 6100 + fj * 8
    if dgInfo(fb) = 2 and dgInfo(fb + 2) = fkp then
      flB = 1
    end if
  next
end sub

sub flResolve()
  gNow = gold
  wNow = wood
  flGold = 0
  flWood = 0
  flUnits = 0
  flPeons = 0
  flBuilds = 0
  flN = 0
  if InFlight = 0 then
    exit sub
  end if
  ' Adaptive timeout: twice the measured lag plus 0.5 s, at most 72 ticks.
  flLim = 72
  if flLag >= 0 and 2 * flLag + 12 < flLim then
    flLim = 2 * flLag + 12
  end if
  if flLim < 24 then
    flLim = 24
  end if
  for fj = 0 to 15
    fb = 6100 + fj * 8
    fty = dgInfo(fb)
    if fty <> 0 then
      ftg = dgInfo(fb + 1)
      fkd = dgInfo(fb + 2)
      fage = worldTick - dgInfo(fb + 3)
      fok = 0
      if fty = 1 then
        if trainingCount(ftg) <> dgInfo(fb + 6) then
          fok = 1
        end if
      elseif fty = 3 then
        if researchTicks(ftg) > 0 then
          fok = 1
        end if
      elseif fty = 4 then
        ' A tower upgrade (flAdd type 4, parts only) has landed once it runs or is done.
        if towerUpgradeTicks(ftg) > 0 or towerUpgrade(ftg) > 0 then
          fok = 1
        end if
      elseif fty = 2 then
        if plannedBuildKind(ftg) = fkd then
          fok = 1
        else
          fbx = dgInfo(fb + 6) \ 1000
          fby = dgInfo(fb + 6) mod 1000
          for fi = 0 to ownBuildings - 1
            if obsSub(fi) = fkd and obsX(fi) = fbx and obsY(fi) = fby then
              fok = 1
            end if
          next
        end if
      end if
      if fok = 1 then
        if flLag < 0 then
          flLag = fage
        else
          flLag = (3 * flLag + fage) \ 4
        end if
        flOk = flOk + 1
        dgInfo(fb) = 0
      elseif fage > flLim then
        ftag = dgInfo(fb + 7)
        if ftag = 1 then
          homeSold = homeSold - 1
        elseif ftag = 2 then
          archersTrained = archersTrained - 1
        elseif ftag = 3 then
          peonsQueued = peonsQueued - 1
        elseif ftag = 5 then
          keenStarted = keenStarted - 1
        elseif ftag = 6 then
          archersTrained = archersTrained - 1
          soldiersTrained = soldiersTrained - 1
        end if
        flDrop = flDrop + 1
        print "FLIGHT dropped type "; fty; " kind "; fkd; " tag "; ftag; " age "; fage
        dgInfo(fb) = 0
      else
        flN = flN + 1
        flGold = flGold + dgInfo(fb + 4)
        flWood = flWood + dgInfo(fb + 5)
        if fty = 1 then
          flUnits = flUnits + 1
          if dgInfo(fb + 7) = 3 then
            flPeons = flPeons + 1
          end if
        elseif fty = 2 then
          flBuilds = flBuilds + 1
          if fkd = MillKind then
            millAny = 1
          elseif fkd = FarmKind then
            nFarm = nFarm + 1
          elseif fkd = BarracksKind then
            nBarAll = nBarAll + 1
          elseif fkd = BlacksmithKind then
            smithAny = 1
          elseif fkd = ChurchKind then
            churchAny = 1
          elseif fkd = StablesKind then
            stablesAny = 1
          end if
        end if
      end if
    end if
  next
  gNow = gold - flGold
  wNow = wood - flWood
  busySites = busySites + flBuilds
  peonCount = peonCount + flPeons
end sub

' trySite: place `wanted` with builderPeon at (siteX, siteY) if legal.
' Outputs: placed (1 once a site is taken; later calls return at once),
' placedX, placedY (the site's top-left).
sub trySite(siteX, siteY)
  if placed <> 0 then
    exit sub
  end if
  ' TwSafe 2: not within reach + 2 of a known armed enemy tower.
  if (TwSafe \ 2) mod 2 = 1 then
    for lq = 0 to nEt - 1
      if etAlive(lq) = 1 then
        if distance(siteX + siteWidth \ 2, siteY + siteDepth \ 2, etX(lq), etY(lq)) <= etR(lq) + 2 then
          exit sub
        end if
      end if
    next
  end if
  if canPlaceFor(builderPeon, wanted, siteX, siteY) = 0 then
    exit sub
  end if
  for lq = 0 to nLane - 1
    if siteX <= lnX1(lq) and siteX + siteWidth - 1 >= lnX0(lq) then
      if siteY <= lnY1(lq) and siteY + siteDepth - 1 >= lnY0(lq) then
        exit sub
      end if
    end if
  next
  ' Leave a walking lane around the full rectangular footprint.
  edge = siteX - 1
  while edge <= siteX + siteWidth
    if tilePassable(edge, siteY - 1) = 0 then
      exit sub
    end if
    if tilePassable(edge, siteY + siteDepth) = 0 then
      exit sub
    end if
    edge = edge + 1
  wend
  edge = siteY
  while edge < siteY + siteDepth
    if tilePassable(siteX - 1, edge) = 0 then
      exit sub
    end if
    if tilePassable(siteX + siteWidth, edge) = 0 then
      exit sub
    end if
    edge = edge + 1
  wend
  ' The engine's own placement rules (mine clearance, friendly plans): with
  ' fire-and-forget commands the build's result is no longer a validator.
  if canQueueBuild(builderPeon, wanted, siteX, siteY) = 0 then
    exit sub
  end if
  if probeOnly = 1 then
    placed = 1
  else
    discardResult = build(builderPeon, wanted, siteX, siteY)
    placed = 1
  end if
  if placed <> 0 then
    placedX = siteX
    placedY = siteY
  end if
end sub

' Ring search around a rectangle (cx, cy, cw, cd) from gap g0 to g1.
sub ringPlace(cx, cy, cw, cd, g0, g1)
  siteWidth = buildWidth(wanted)
  siteDepth = buildDepth(wanted)
  gap = g0
  while gap <= g1 and placed = 0
    left = cx - siteWidth - gap
    right = cx + cw + gap
    top = cy - siteDepth - gap
    bottom = cy + cd + gap
    if MirScan mod 2 = 1 and side = 1 then
      ' Left seat: the mirror image of the right seat's scan.
      offset = right
      while offset >= left and placed = 0
        call trySite(offset, top)
        call trySite(offset, bottom)
        offset = offset - 1
      wend
      offset = top + 1
      while offset < bottom and placed = 0
        call trySite(right, offset)
        call trySite(left, offset)
        offset = offset + 1
      wend
    else
      offset = left
      while offset <= right and placed = 0
        call trySite(offset, top)
        call trySite(offset, bottom)
        offset = offset + 1
      wend
      offset = top + 1
      while offset < bottom and placed = 0
        call trySite(left, offset)
        call trySite(right, offset)
        offset = offset + 1
      wend
    end if
    gap = gap + 1
  wend
end sub

' Hidden forward site (SiteMode 1): scan a box on our side of the target
' hall, HideDMin..HideDMax tiles out (x) and up to HideLat tiles off the
' hall row (y). Skip spots near the target's gold mine or its mining path.
' Score: lateral offset (off the lane its waves walk), blocked tiles
' (trees/rock) around the site (tucked into cover, off any walking route),
' minus extra distance. Sets rSiteX/rSiteY (top-left) when a site is found.
' Outputs: rSiteX, rSiteY, hsCovBest (best cover score; caller sets -1 first),
' wanted (= fwdKind); placed/placedX/placedY via trySite.
sub hideSearch(hsMx, hsMy)
  wanted = fwdKind
  siteWidth = buildWidth(wanted)
  siteDepth = buildDepth(wanted)
  hsBest = -99999
  hsDx = HideDMin
  while hsDx <= HideDMax
    hsX = rTX - side * hsDx
    hsDy = 0 - HideLat
    while hsDy <= HideLat
      hsY = rTY + hsDy
      hsOk = 1
      if distance(hsX, hsY, hsMx, hsMy) < 9 then
        hsOk = 0
      end if
      ' Sites already found blocked (enemy building on or near them).
      for hsq = 0 to nBlk - 1
        if distance(hsX, hsY, blkX(hsq), blkY(hsq)) <= 9 then
          hsOk = 0
        end if
      next
      ' Mining path: the box between the hall and its mine, padded by 4.
      if hsOk = 1 then
        hsLo = rTX
        hsHi = hsMx
        if hsMx < rTX then
          hsLo = hsMx
          hsHi = rTX
        end if
        if hsX >= hsLo - 4 and hsX <= hsHi + 4 then
          hsLo = rTY
          hsHi = hsMy
          if hsMy < rTY then
            hsLo = hsMy
            hsHi = rTY
          end if
          if hsY >= hsLo - 4 and hsY <= hsHi + 4 then
            hsOk = 0
          end if
        end if
      end if
      if hsOk = 1 then
        hsLat = hsDy
        if hsLat < 0 then
          hsLat = 0 - hsLat
        end if
        if hsLat > 12 then
          hsLat = 12
        end if
        hsScore = 3 * hsLat - 2 * (hsDx - HideDMin)
        ' Upper bound with full cover; skip the cover count if it can't win.
        if hsScore + 24 > hsBest then
          hsCov = 0
          for hcx = hsX - 3 to hsX + 3
            for hcy = hsY - 3 to hsY + 3
              if tilePassable(hcx, hcy) = 0 then
                hsCov = hsCov + 1
              end if
            next
          next
          hsScore = hsScore + hsCov \ 2
          if hsScore > hsBest then
            placed = 0
            call trySite(hsX - 1, hsY - 1)
            if placed <> 0 then
              hsBest = hsScore
              rSiteX = hsX - 1
              rSiteY = hsY - 1
              hsCovBest = hsCov
            end if
            placed = 0
          end if
        end if
      end if
      hsDy = hsDy + 2
    wend
    hsDx = hsDx + 2
  wend
end sub

' Remember an enemy Town Hall seen at (x, y).
sub noteEnemyHall(nid, nx, ny, nowner)
  found = -1
  for q = 0 to nEh - 1
    if ehX(q) = nx and ehY(q) = ny then
      found = q
    end if
  next
  if capLg(11) = 0 then
    if found < 0 and nEh >= 40 then
      capLg(11) = 1
      print "CAP enemy hall list full (nEh 40) t "; worldTick
    end if
  end if
  if found < 0 and nEh < 40 then
    found = nEh
    nEh = nEh + 1
    ehX(found) = nx
    ehY(found) = ny
  end if
  if found >= 0 then
    ehId(found) = nid
    ehOwn(found) = nowner
    ehAlive(found) = 1
    ehSeen(found) = 1
  end if
end sub

sub unitValueW(uk)
  uv = 5
  if uk = 0 then
    uv = 0
  elseif uk = 2 then
    uv = 10
  elseif uk = 3 then
    uv = 15
  elseif uk = 4 then
    uv = 22
  elseif uk = 5 then
    uv = 20
  end if
end sub

sub unitValue(uk)
  uv = 1
  if uk = 4 or uk = 5 then
    uv = 2
  end if
  if uk = 0 then
    uv = 0
  end if
end sub

sub orderUnit(slot, ox, oy)
  ' Attack-move one army unit to (ox, oy); never Hold Position.
  discardResult = attackMove(amId(slot), ox, oy)
  issued = issued + 1
end sub

' isR = 1 when pid is a reserved rush builder.
sub checkRusher(pid)
  isR = 0
  for rq = 0 to RushBuilders - 1
    if rbId(rq) = pid and pid <> 0 then
      isR = 1
    end if
  next
  ' Opening contract: opWorker is the opening's own worker (left alone).
  if pid = opWorker and pid <> 0 then
    isR = 1
  end if
  ' A worker with an order in flight (a build that has not landed yet) is
  ' left alone, so a harvest order cannot land after it and cancel it.
  if isR = 0 and flN > 0 then
    call flBusy(pid)
    isR = flB
  end if
end sub

sub tryStep(unitId, tx, ty)
  if tx < 1 or ty < 1 or tx > mapSize - 2 or ty > mapSize - 2 then
    exit sub
  end if
  if tilePassable(tx, ty) = 0 then
    exit sub
  end if
  discardResult = moveUnit(unitId, tx, ty)
  moved = 1
end sub
' SpCheap 1: the live known towers (not tTi) whose reach + 2 overlaps the 10x10 spot window.
sub spList()
  spNq = 0
  for spQ = 0 to nEt - 1
    if spQ <> tTi and etAlive(spQ) = 1 then
      spQr = etR(spQ) + 2
      if etX(spQ) >= twOx - 4 - spQr and etX(spQ) <= twOx + 5 + spQr then
        if etY(spQ) >= twOy - 4 - spQr and etY(spQ) <= twOy + 5 + spQr then
          spTq(spNq) = spQ
          spNq = spNq + 1
        end if
      end if
    end if
  next
end sub

' SpCheap 2: the spot sort + spacing (a copy of the inline passes), run on the tick after the tile scan.
sub spSort()
  if SsCheap = 1 then
    call spSortC()
  else
  ' Nearest first; then tiles at least 2 apart to the front (spNs of them).
  for q = 0 to spN - 1
    dgInfo(5736 + q) = distance(dgInfo(2080 + q), dgInfo(2208 + q), cxs, cys)
  next
  for q = 0 to spN - 2
    bq = q
    for q2 = q + 1 to spN - 1
      if dgInfo(5736 + q2) < dgInfo(5736 + bq) then
        bq = q2
      end if
    next
    t1 = dgInfo(2080 + q)
    dgInfo(2080 + q) = dgInfo(2080 + bq)
    dgInfo(2080 + bq) = t1
    t1 = dgInfo(2208 + q)
    dgInfo(2208 + q) = dgInfo(2208 + bq)
    dgInfo(2208 + bq) = t1
    t1 = dgInfo(5736 + q)
    dgInfo(5736 + q) = dgInfo(5736 + bq)
    dgInfo(5736 + bq) = t1
  next
  spNs = 0
  for q = 0 to spN - 1
    okq = 1
    for q2 = 0 to spNs - 1
      if okq = 1 and distance(dgInfo(2080 + q), dgInfo(2208 + q), dgInfo(2080 + q2), dgInfo(2208 + q2)) < 2 then
        okq = 0
      end if
    next
    if okq = 1 then
      t1 = dgInfo(2080 + spNs)
      dgInfo(2080 + spNs) = dgInfo(2080 + q)
      dgInfo(2080 + q) = t1
      t1 = dgInfo(2208 + spNs)
      dgInfo(2208 + spNs) = dgInfo(2208 + q)
      dgInfo(2208 + q) = t1
      spNs = spNs + 1
    end if
  next
  angOk = 0
  if nSafe >= CatAngMin then
    angOk = 1
  end if
  print "RUSH tower spots "; spN; " spaced "; spNs; " angle "; spAng; " safe "; nSafe
  end if
end sub

' SsCheap 1: spSort's result (same order of dgInfo 2080/2208/5736, same spNs)
' at a lower cost (card t_1200f173). The selection sort takes, at each step q,
' the first tail position holding the smallest distance; the tail positions of
' each distance are kept in an ascending linked list (ssHd/ssNx), so a step is
' a list pop plus one sorted insert for the swapped-out tile instead of a scan
' of the tail. The spots lie in a 10 x 10 window, so their distances to
' (cxs, cys) span at most 10 values. Spacing (distance < 2 to a kept tile)
' becomes a 3 x 3 lookup in a stamped 12 x 12 grid of the kept tiles.
sub spSortC()
  ssK = 999999
  ssX0 = 999999
  ssY0 = 999999
  for q = 0 to spN - 1
    dgInfo(5736 + q) = distance(dgInfo(2080 + q), dgInfo(2208 + q), cxs, cys)
    if dgInfo(5736 + q) < ssK then
      ssK = dgInfo(5736 + q)
    end if
    if dgInfo(2080 + q) < ssX0 then
      ssX0 = dgInfo(2080 + q)
    end if
    if dgInfo(2208 + q) < ssY0 then
      ssY0 = dgInfo(2208 + q)
    end if
  next
  for ssM = 0 to 15
    ssHd(ssM) = 9999
  next
  q = spN - 1
  while q >= 0
    ssM = dgInfo(5736 + q) - ssK
    ssNx(q) = ssHd(ssM)
    ssHd(ssM) = q
    q = q - 1
  wend
  ssM = 0
  for q = 0 to spN - 2
    while ssHd(ssM) = 9999
      ssM = ssM + 1
    wend
    bq = ssHd(ssM)
    ssHd(ssM) = ssNx(bq)
    if bq <> q then
      ' q heads the list of its own distance: drop it, insert bq in order.
      ssQ = dgInfo(5736 + q) - ssK
      ssHd(ssQ) = ssNx(q)
      ssP = ssHd(ssQ)
      if bq < ssP then
        ssNx(bq) = ssP
        ssHd(ssQ) = bq
      else
        while ssNx(ssP) < bq
          ssP = ssNx(ssP)
        wend
        ssNx(bq) = ssNx(ssP)
        ssNx(ssP) = bq
      end if
      t1 = dgInfo(2080 + q)
      dgInfo(2080 + q) = dgInfo(2080 + bq)
      dgInfo(2080 + bq) = t1
      t1 = dgInfo(2208 + q)
      dgInfo(2208 + q) = dgInfo(2208 + bq)
      dgInfo(2208 + bq) = t1
      t1 = dgInfo(5736 + q)
      dgInfo(5736 + q) = dgInfo(5736 + bq)
      dgInfo(5736 + bq) = t1
    end if
  next
  ssE = ssE + 1
  spNs = 0
  for q = 0 to spN - 1
    ssC = (dgInfo(2208 + q) - ssY0 + 1) * 12 + dgInfo(2080 + q) - ssX0 + 1
    okq = 1
    if ssGd(ssC - 13) = ssE or ssGd(ssC - 12) = ssE or ssGd(ssC - 11) = ssE then
      okq = 0
    end if
    if ssGd(ssC - 1) = ssE or ssGd(ssC) = ssE or ssGd(ssC + 1) = ssE then
      okq = 0
    end if
    if ssGd(ssC + 11) = ssE or ssGd(ssC + 12) = ssE or ssGd(ssC + 13) = ssE then
      okq = 0
    end if
    if okq = 1 then
      ssGd(ssC) = ssE
      t1 = dgInfo(2080 + spNs)
      dgInfo(2080 + spNs) = dgInfo(2080 + q)
      dgInfo(2080 + q) = t1
      t1 = dgInfo(2208 + spNs)
      dgInfo(2208 + spNs) = dgInfo(2208 + q)
      dgInfo(2208 + q) = t1
      spNs = spNs + 1
    end if
  next
  angOk = 0
  if nSafe >= CatAngMin then
    angOk = 1
  end if
  print "RUSH tower spots "; spN; " spaced "; spNs; " angle "; spAng; " safe "; nSafe
end sub

' twUnsafe over the short list spTq(0 .. spNq - 1) (SpCheap 1: towers near the spot window).
sub twUnsL(ulx, uly)
  twUns = 0
  for ulq = 0 to spNq - 1
    ulk = spTq(ulq)
    uldx = 2 * ulx - 2 * etX(ulk) + 1
    uldy = 2 * uly - 2 * etY(ulk) + 1
    ulr = 2 * (etR(ulk) + 1)
    if uldx * uldx + uldy * uldy <= ulr * ulr then
      twUns = 1
    end if
  next
end sub


' twUns = 1 if tile (upx, upy) lies inside the reach (+1) of a live known tower
' other than the target tTi.
sub twUnsafe(upx, upy)
  twUns = 0
  for kk = 0 to nEt - 1
    if kk <> tTi and etAlive(kk) = 1 then
      twUdx = 2 * upx - 2 * etX(kk) + 1
      twUdy = 2 * upy - 2 * etY(kk) + 1
      twUr = 2 * (etR(kk) + 1)
      if twUdx * twUdx + twUdy * twUdy <= twUr * twUr then
        twUns = 1
      end if
    end if
  next
end sub

' TgtPri 1/2 (see the knob), for the archer at (tpx, tpy) whose nearest enemy
' unit (within 8) is ei at bestE: tgDo = 1 and tgTi = the obs index to attack
' by an explicit order. Peons: nearest within TgR outside mines/halls, no enemy
' fighter within 6, outside known tower reach, within TgLeash of the goal.
sub tgPick(tpx, tpy)
  tgDo = 0
  tgTi = -1
  tgFd = 99
  if obsSub(ei) = PeonKind or bestE >= 7 then
    tgPd = 99
    tgPi = -1
    if WkGrid >= 1 and gcT < 2000000000 then
      for tgGb = tpy \ 12 - 1 to tpy \ 12 + 1
        for tgGa = tpx \ 12 - 1 to tpx \ 12 + 1
          if tgGa >= 0 and tgGb >= 0 and tgGa < gcN and tgGb < gcN then
            tgS = dgInfo(17856 + tgGb * gcN + tgGa) - gcT - 1
            while tgS >= 0
              tgL = leI(tgS)
              tgQd = distance(tpx, tpy, dgInfo(19136 + tgS), dgInfo(19392 + tgS))
              if obsSub(tgL) = PeonKind then
                if tgQd < tgPd and obsState(tgL) <> 5 and obsState(tgL) <> 17 then
                  tgPd = tgQd
                  tgPi = tgL
                end if
              elseif tgQd < tgFd then
                tgFd = tgQd
              end if
              tgS = dgInfo(18880 + tgS)
            wend
          end if
        next
      next
    else
      for tgS = 0 to nLe - 1
        tgL = leI(tgS)
        tgQd = distance(tpx, tpy, obsX(tgL), obsY(tgL))
        if obsSub(tgL) = PeonKind then
          if tgQd < tgPd and obsState(tgL) <> 5 and obsState(tgL) <> 17 then
            tgPd = tgQd
            tgPi = tgL
          end if
        elseif tgQd < tgFd then
          tgFd = tgQd
        end if
      next
    end if
    if tgFd > 6 and kMode(sl) = 13 then
      ' Keep the current Peon while it still qualifies (no flipping between
      ' Peons at equal distance).
      tgOld = obsIndexOf(dgInfo(4712 + sl))
      if tgOld >= 0 then
        if obsSub(tgOld) = PeonKind and obsKind(tgOld) = 2 and obsHp(tgOld) > 0 then
          if distance(tpx, tpy, obsX(tgOld), obsY(tgOld)) <= TgR and obsState(tgOld) <> 5 and obsState(tgOld) <> 17 then
            tgPi = tgOld
            tgPd = distance(tpx, tpy, obsX(tgOld), obsY(tgOld))
          end if
        end if
      end if
    end if
    if tgFd > 6 and tgPd <= TgR then
      if distance(obsX(tgPi), obsY(tgPi), gx, gy) <= TgLeash then
        ' Not into (or across) the reach + 1 of any known armed tower,
        ' including the one tower mode is gathering against.
        twUns = 0
        tgMx = (tpx + obsX(tgPi)) \ 2
        tgMy = (tpy + obsY(tgPi)) \ 2
        for tgS = 0 to nEt - 1
          if etAlive(tgS) = 1 then
            if distance(obsX(tgPi), obsY(tgPi), etX(tgS), etY(tgS)) <= etR(tgS) + 1 or distance(tgMx, tgMy, etX(tgS), etY(tgS)) <= etR(tgS) then
              twUns = 1
            end if
            if TgTw > 0 then
              if distance(tpx, tpy, etX(tgS), etY(tgS)) <= etR(tgS) + TgTw then
                twUns = 1
              end if
            end if
          end if
        next
        if twUns = 0 then
          tgDo = 1
          tgTi = tgPi
        end if
      end if
    end if
  end if
  if tgDo = 0 and tgF = 1 and obsKind(ei) = 2 and obsSub(ei) <> PeonKind then
    ' A fighter beyond the engine's pursuit radius (attack-move would take a
    ' building in sight instead); hysteresis: keep the order down to 5.
    if bestE >= 6 or (bestE = 5 and kMode(sl) = 13) then
      twUns = 0
      for tgS = 0 to nEt - 1
        if etAlive(tgS) = 1 then
          if distance(obsX(ei), obsY(ei), etX(tgS), etY(tgS)) <= etR(tgS) + 1 then
            twUns = 1
          end if
        end if
      next
      if twUns = 0 then
        tgDo = 1
        tgTi = ei
      end if
    end if
  end if
end sub

' TgtPri 4: for the catapult at obs index tci, tgCid = the id of the building
' to shoot (armed tower first, else the nearest other enemy building, centre 5-9
' tiles away), 0 when none or an enemy fighter is within 4 of it.
sub tgCatPick(tci)
  tgCid = 0
  tgPx = obsX(tci)
  tgPy = obsY(tci)
  tgThr = 0
  for tgS = 0 to nLe - 1
    tgL = leI(tgS)
    if obsSub(tgL) <> PeonKind then
      if distance(tgPx, tgPy, obsX(tgL), obsY(tgL)) <= 4 then
        tgThr = 1
      end if
    end if
  next
  if tgThr = 0 then
    tgBd = 99
    for tgS = 0 to nEt - 1
      if etAlive(tgS) = 1 and etSeen(tgS) = 1 then
        tgQd = distance(tgPx, tgPy, etX(tgS), etY(tgS))
        if tgQd >= 5 and tgQd <= 9 and tgQd < tgBd then
          tgBd = tgQd
          tgCid = etId(tgS)
        end if
      end if
    next
    if tgCid = 0 then
      for tgS = 0 to nTgB - 1
        tgL = tgB(tgS)
        tgQd = distance(tgPx, tgPy, obsX(tgL) + 1, obsY(tgL) + 1)
        if tgQd >= 5 and tgQd <= 9 and tgQd < tgBd then
          tgBd = tgQd
          tgCid = obsId(tgL)
        end if
      next
    end if
  end if
end sub

' ---- Replay fixes (results/replay_fix1.md). Subs, not inline: the main
' routine is at the 512-register limit. State in dgInfo 29992-29997:
' 29992 Engage unit-only memory, 29993 SmithEarly 2 foundation (x*256+y+1),
' 29994 smith-early logged, 29995 TgStep steps, 29996 EngCat1 catapult along,
' 29997 Engage unit-only count this decision.

' SmithEarly 2: an enemy tower (any state) at obs index si, owner so.
sub rfSeTw(si, so)
  if dgInfo(29993) = 0 and obsSub(si) = TowerKind then
    if relation(so) = 2 then
      dgInfo(29993) = obsX(si) * 256 + obsY(si) + 1
    end if
  end if
end sub

' SmithEarly: an (armed) enemy tower near our or an ally's hall: the
' Blacksmith first (catapults outrange towers). Overrides wanted / expand.
sub rfSmith()
  if SmithEarly = 3 and (minute < 4 or nArch < 4 or nBarAll < HomeBarracks) then
    exit sub
  end if
  if homeMode = 1 and CatOn = 1 and smithAny = 0 and nBarAll >= 1 and nHall >= 1 and busySites <= 1 and expand <> 2 and wanted <> MillKind and wanted <> BlacksmithKind then
    t1 = 0
    for q2 = 0 to nEt - 1
      if etAlive(q2) = 1 then
        for q = 0 to nHall - 1
          if distance(etX(q2), etY(q2), hX(q) + 2, hY(q) + 1) <= 40 then
            t1 = 1
          end if
        next
        for q = 0 to nAlly - 1
          if distance(etX(q2), etY(q2), aX(q) + 2, aY(q) + 1) <= 40 then
            t1 = 1
          end if
        next
      end if
    next
    if dgInfo(29993) > 0 and t1 = 0 then
      cx2 = (dgInfo(29993) - 1) \ 256
      cy2 = (dgInfo(29993) - 1) mod 256
      for q = 0 to nHall - 1
        if distance(cx2, cy2, hX(q) + 2, hY(q) + 1) <= 40 then
          t1 = 1
        end if
      next
      for q = 0 to nAlly - 1
        if distance(cx2, cy2, aX(q) + 2, aY(q) + 1) <= 40 then
          t1 = 1
        end if
      next
      if t1 = 0 then
        ' Seen far from every hall: look again.
        dgInfo(29993) = 0
      end if
    end if
    if t1 = 1 then
      if dgInfo(29994) = 0 then
        dgInfo(29994) = 1
        print "RUSH smith early (was "; wanted; ") busy "; busySites; " g "; gNow; " w "; wNow; " arch "; nArch
      end if
      wanted = BlacksmithKind
      expand = 0
    end if
  end if
end sub

' EngCat1: dgInfo(29996) = 1 when a catapult is within 20 of the fight (the
' hold point while falling back, else the main group, else the archer in
' contact); EngCat1 2: and an ally hall is within 40 of it.
sub rfEcOk()
  dgInfo(29996) = 0
  dgInfo(29997) = 0
  if nCat > 0 then
    cx2 = -1
    if engRet = 1 then
      cx2 = engHX
      cy2 = engHY
    elseif EngMain = 1 and emN > 0 then
      cx2 = emX
      cy2 = emY
    elseif fq >= 0 then
      cx2 = obsX(fq)
      cy2 = obsY(fq)
    end if
    if cx2 >= 0 then
      for qe = 0 to nCat - 1
        if distance(obsX(catI(qe)), obsY(catI(qe)), cx2, cy2) <= 20 then
          dgInfo(29996) = 1
        end if
      next
      if EngCat1 = 2 and dgInfo(29996) = 1 then
        dgInfo(29996) = 0
        for qe = 0 to nAlly - 1
          if distance(aX(qe) + 2, aY(qe) + 1, cx2, cy2) <= 40 then
            dgInfo(29996) = 1
          end if
        next
      end if
    end if
  end if
end sub

' EngCat1: towers near the contact count as enemy army unless EngCatMin+ catapults
' exist or one is along (dgInfo(29996)); records the unit-only count.
sub rfEcTw()
  dgInfo(29997) = engEn
  for qt = 0 to nEt - 1
    if etAlive(qt) = 1 and nCat < EngCatMin and dgInfo(29996) = 0 then
      if distance(etX(qt), etY(qt), engEX, engEY) <= EngR + 3 then
        engEn = engEn + TowerEngV * engU
      end if
    end if
  next
end sub

' EngCat1: unit-only memory beside engMem; with a catapult along, engMem
' drops its tower share at once.
sub rfEcMem()
  if dgInfo(29997) > dgInfo(29992) then
    dgInfo(29992) = dgInfo(29997)
  end if
  if dgInfo(29992) > engMem then
    dgInfo(29992) = engMem
  end if
  if dgInfo(29996) = 1 and engMem > dgInfo(29992) and nEtLive > 0 then
    print "RUSH engage cat along: enemy memory "; engMem; " -> "; dgInfo(29992); " ret "; engRet
    engMem = dgInfo(29992)
  end if
end sub

' TgStep (archer micro, fight branch; ai, id, sl, ux, uy, ex, ey, d, melee
' set): moved = 1 -> step to (ddx, ddy) now; 2 -> keep walking (no new
' attack-move); 0 -> as before.
sub rfTgStep()
  if kMode(sl) = 15 and obsIdle(ai) = 1 then
    kMode(sl) = 0
  end if
  if obsKind(ei) = 2 and melee = 0 and obsSub(ai) = ArcherKind then
    tgQd = (ux - ex) * (ux - ex) + (uy - ey) * (uy - ey)
    ' Our reach (squared, tiles): radius 4.5 + Keenflight level.
    dd = ((9 + 2 * researchLevel(0)) * (9 + 2 * researchLevel(0))) \ 4
    if kMode(sl) = 15 then
      if tgQd > dd then
        moved = 2
      end if
    elseif engRet = 0 and obsState(ai) = 3 and tgQd > dd + 4 and tgQd <= dd + 29 and worldTick - fireTick(sl) >= 8 and worldTick - fireTick(sl) <= Cooldown - 6 then
      ' Attacking with the nearest enemy unit out of reach (margin: positions
      ' lag), so a building: only when a known enemy Town Hall (4x3) is in
      ' reach. A ranged enemy fighter up to ~2 tiles beyond our reach: step in
      ' (after the release, before the next swing), outside armed tower reach.
      t1 = 0
      for q2 = 0 to nEh - 1
        if ehAlive(q2) = 1 then
          cx2 = 0
          if ux < ehX(q2) then
            cx2 = ehX(q2) - ux
          elseif ux > ehX(q2) + 3 then
            cx2 = ux - ehX(q2) - 3
          end if
          cy2 = 0
          if uy < ehY(q2) then
            cy2 = ehY(q2) - uy
          elseif uy > ehY(q2) + 2 then
            cy2 = uy - ehY(q2) - 2
          end if
          if cx2 * cx2 + cy2 * cy2 <= dd then
            t1 = 1
          end if
        end if
      next
      if t1 = 1 then
      ddx = ex + ((ux - ex) * 3) \ d
      ddy = ey + ((uy - ey) * 3) \ d
      if tilePassable(ddx, ddy) <> 0 then
        moved = 1
      end if
      for tgS = 0 to nEt - 1
        if etAlive(tgS) = 1 then
          if distance(ddx, ddy, etX(tgS), etY(tgS)) <= etR(tgS) + 1 then
            moved = 0
          end if
        end if
      next
      if moved = 1 then
        dgInfo(29995) = dgInfo(29995) + 1
      end if
      end if
    end if
  end if
end sub

' CatHomeFix (CatRally small drift): drifting away from home ends the
' toward-home flag.
sub rfCatHome()
  if catHome = 1 and engRet = 0 then
    if distance(catRX, catRY, mainX, mainY) >= distance(catGX, catGY, mainX, mainY) then
      catHome = 0
    end if
  end if
end sub

' CatHomeFix wind-up guard for the catapult at obs index wci (slot tgCs):
' attack start seen on the 12-tick loop; a stone is released 20 ticks into
' each swing, swings ~154 ticks apart. sx = 0: no new order now.
sub rfCatWU(wci)
  if obsState(wci) = 3 then
    if tgCw(tgCs) <= 0 then
      tgCw(tgCs) = worldTick
    end if
    dd = (worldTick + 3 - tgCw(tgCs)) mod 154
    if dd < 21 or dd >= 140 then
      sx = 0
    end if
  else
    tgCw(tgCs) = 0
  end if
end sub

' CatHomeFix, tower mode: an attacking catapult (maybe auto-acquired on a
' unit) goes back onto the target tower tq between swings (sy = 1).
sub rfCatTw(wci)
  if sx = 1 and obsState(wci) = 3 and etSeen(tq) = 1 then
    if distance(obsX(wci), obsY(wci), etX(tq), etY(tq)) <= 9 then
      sy = 1
    end if
  end if
end sub

' ---- Replay fixes 2 (results/replay_fix2.md). Subs only (main routine at
' the register limit); state in r2A: 0-1023 detached archer id by slot (id
' mod 1024), 1024-2047 that slot's detachment epoch (SplitDef); 2048-2143
' the enemy catapults seen this catapult pass (r2CatPrep).

' CatFirst / CatNoLead, once per catapult pass (one scan of the enemy list):
' r2Nc enemy Catapults seen (ids r2A(2048 + k), x 2080 + k, y 2112 + k, up to
' 32, CAP log beyond); (r2Ex, r2Ey) = the enemy fighter nearest the catapults'
' centre (ccx, ccy) within 14, else the objective (gx, gy); (r2Ax, r2Ay) = the
' archers' main group (emX, emY with 3+ archers, else their centroid).
sub r2CatPrep()
  ' Every 6 ticks only (instruction budget: a full enemy-list scan each tick
  ' crossed the 300,000 limit in a late c3 game); r2CatPick re-reads positions.
  if worldTick < r2CN then
    exit sub
  end if
  r2CN = worldTick + 6
  r2Nc = 0
  r2Ex = gx
  r2Ey = gy
  r2Bd = 15
  for r2S = 0 to nLe - 1
    r2L = leI(r2S)
    r2K = obsSub(r2L)
    if r2K <> PeonKind then
      if r2K = CatapultKind then
        if r2Nc < 32 then
          r2A(2048 + r2Nc) = obsId(r2L)
          r2A(2080 + r2Nc) = obsX(r2L)
          r2A(2112 + r2Nc) = obsY(r2L)
          r2Nc = r2Nc + 1
        elseif capLg(40) = 0 then
          capLg(40) = 1
          print "CAP CatFirst enemy catapult list full (32) t "; worldTick
        end if
      end if
      if CatNoLead = 1 then
        r2D = distance(ccx, ccy, obsX(r2L), obsY(r2L))
        if r2D < r2Bd then
          r2Bd = r2D
          r2Ex = obsX(r2L)
          r2Ey = obsY(r2L)
        end if
      end if
    end if
  next
  if CatNoLead = 1 and nArch >= 3 then
    if EngMain = 1 and emN >= 3 then
      r2Ax = emX
      r2Ay = emY
    else
      r2Ax = 0
      r2Ay = 0
      for r2S = 0 to nArch - 1
        r2Ax = r2Ax + obsX(acI(r2S))
        r2Ay = r2Ay + obsY(acI(r2S))
      next
      r2Ax = r2Ax \ nArch
      r2Ay = r2Ay \ nArch
    end if
  end if
end sub

' CatFirst: tgCid = the nearest seen enemy Catapult 5..8.5 tiles (CatFirst 2:
' ..10) from the catapult at obs index r2ci (squared Euclidean, centre to
' centre: outside the 4-tile minimum, inside range 8 + half a tile).
sub r2CatPick(r2ci)
  r2Cx = obsX(r2ci)
  r2Cy = obsY(r2ci)
  r2Bd = 999
  r2Mx = 72
  if CatFirst >= 2 then
    r2Mx = 100
  end if
  for r2S = 0 to r2Nc - 1
    r2L = obsIndexOf(r2A(2048 + r2S))
    if r2L >= 0 then
      r2Dx = obsX(r2L) - r2Cx
      r2Dy = obsY(r2L) - r2Cy
      r2D = r2Dx * r2Dx + r2Dy * r2Dy
      if r2D >= 25 and r2D <= r2Mx and r2D < r2Bd then
        r2Bd = r2D
        tgCid = r2A(2048 + r2S)
      end if
    end if
  next
end sub

' CatNoLead: r2Bk = 1 when the catapult at obs index r2ci is nearer the enemy
' point (r2Ex, r2Ey) than the archers' main group (r2Ax, r2Ay) is;
' (r2Bx, r2By) = 3 tiles behind that group, away from the enemy point.
sub r2CatLead(r2ci)
  r2Bk = 0
  if nArch < 3 then
    exit sub
  end if
  r2Cx = obsX(r2ci)
  r2Cy = obsY(r2ci)
  r2D = distance(r2Ax, r2Ay, r2Ex, r2Ey)
  if distance(r2Cx, r2Cy, r2Ex, r2Ey) + 1 < r2D then
    r2Bk = 1
    if r2D < 1 then
      r2D = 1
    end if
    r2Bx = r2Ax + ((r2Ax - r2Ex) * 3) \ r2D
    r2By = r2Ay + ((r2Ay - r2Ey) * 3) \ r2D
    if r2Bx < 2 then
      r2Bx = 2
    end if
    if r2By < 2 then
      r2By = 2
    end if
    if r2Bx > mapSize - 3 then
      r2Bx = mapSize - 3
    end if
    if r2By > mapSize - 3 then
      r2By = mapSize - 3
    end if
  end if
end sub

' Catapult loop hook for the catapult at obs index r2ci: CatFirst (wind-up
' guard sx via rfCatWU, then the enemy-catapult pick over tgCid) and
' CatNoLead (r2Bk) when no building / tower order applies.
sub r2CatQ(r2ci)
  if CatFirst >= 1 and bmSkip = 0 then
    call rfCatWU(r2ci)
    call r2CatPick(r2ci)
  end if
  r2Bk = 0
  if CatNoLead = 1 and tgCid = 0 and tq < 0 and catHome = 0 and engRet = 0 and bmSkip = 0 then
    call r2CatLead(r2ci)
  end if
end sub

' CatNoLead order for catapult q (obs index r2ci): walk to (r2Bx, r2By).
sub r2CatBack(r2q, r2ci)
  if obsIdle(r2ci) = 1 or worldTick mod 48 = 7 or tgCt(tgCs) <> 0 then
    if distance(obsX(r2ci), obsY(r2ci), r2Bx, r2By) > 2 then
      discardResult = moveUnit(catId(r2q), r2Bx, r2By)
    end if
  end if
  tgCt(tgCs) = 0
end sub

' HallMore: every 2 s, r2Hb = the nearest free mine (EcoMine's rules) more than
' 12 from every hall of ours; emWant / emBest when its conditions hold.
sub r2Hall()
  if worldTick >= r2HN and worldTick mod 12 = 2 then
    r2HN = worldTick + 2 * tickRate
    r2Hb = -1
    r2HD = 9999
    for r2S = 0 to nMine - 1
      r2L = obsIndexOf(mnId(r2S))
      r2Ok = 0
      if r2L >= 0 then
        if obsResource(r2L) > EmMinGold and worldTick >= dgInfo(16640 + r2S) then
          r2Ok = 1
        end if
      end if
      if side * (mnX(r2S) - mapSize \ 2) > 0 then
        r2Ok = 0
      end if
      r2D = 9999
      if r2Ok = 1 then
        for r2H = 0 to nHall - 1
          r2Dx = distance(mnX(r2S) + 1, mnY(r2S) + 1, hX(r2H) + 2, hY(r2H) + 1)
          if r2Dx < r2D then
            r2D = r2Dx
          end if
        next
        if r2D <= 12 or r2D >= r2HD then
          r2Ok = 0
        end if
      end if
      if r2Ok = 1 then
        for r2H = 0 to nAlly - 1
          if distance(mnX(r2S) + 1, mnY(r2S) + 1, aX(r2H) + 2, aY(r2H) + 1) <= 9 then
            r2Ok = 0
          end if
        next
        for r2H = 0 to nEh - 1
          if ehAlive(r2H) = 1 then
            if distance(mnX(r2S) + 1, mnY(r2S) + 1, ehX(r2H) + 2, ehY(r2H) + 1) <= 9 then
              r2Ok = 0
            end if
          end if
        next
        for r2H = 0 to nEt - 1
          if etAlive(r2H) = 1 then
            if distance(mnX(r2S) + 1, mnY(r2S) + 1, etX(r2H), etY(r2H)) <= etR(r2H) + 6 then
              r2Ok = 0
            end if
          end if
        next
      end if
      if r2Ok = 1 then
        r2HD = r2D
        r2Hb = r2S
      end if
    next
    ' TvHall: the walk from the main hall to the best mine (one tvPath call per
    ' pass, work budget); refused: skip that mine 30 s, the next pass looks again.
    if r2Hb >= 0 and TvHall >= 1 then
      call tvPath(mnX(r2Hb) + 1, mnY(r2Hb) + 1)
      if tvP = 1 then
        dgInfo(16640 + r2Hb) = worldTick + 30 * tickRate
        r2Hb = -1
      end if
    end if
  end if
  if r2Hb >= 0 and emWant = 0 and emBld = 0 and nHall = nHallDone and nHall >= 2 and nHall < HallMore and minute >= HmMin and peonCount >= HmPeon * nHallDone and ecoSafe = 1 and nBarAll >= 1 and (HmTeam = 0 or nStart0 >= 2) then
    emWant = 1
    emBest = r2Hb
    if worldTick - r2HL > 30 * tickRate then
      r2HL = worldTick
      print "ECO more halls: next "; mnX(r2Hb); " "; mnY(r2Hb); " d "; r2HD; " halls "; nHall; " peons "; peonCount
    end if
  end if
end sub

' HallMore: the worker goal grows by 12 per done hall beyond two.
sub r2Goal()
  if nHallDone >= 3 and ecoSafe = 1 and homeMode = 1 then
    r2D = HomePeonGoal + 12 * (nHallDone - 1)
    if peonGoal < r2D then
      peonGoal = r2D
    end if
  end if
end sub

' SolCut: r2SolOk = 0 stops the home Soldiers.
sub r2Sol()
  r2SolOk = 1
  if SolCut mod 2 = 1 and swState = 2 then
    r2SolOk = 0
  end if
  if SolCut >= 2 and nEtLive > 0 then
    r2SolOk = 0
  end if
  if pxId <> 0 then
    r2SolOk = 1
  end if
end sub

' SolJob: r2Sj = 1 and (r2Sx, r2Sy) = 2 tiles behind the archers' main group
' (toward our main hall) when the home Soldiers have nothing else to do.
sub r2SolJob()
  r2Sj = 0
  if mode = 0 and homeThr = 0 and allyThr = 0 and nArch >= 6 then
    if EngMain = 1 and emN >= 3 then
      r2Sx = emX
      r2Sy = emY
    else
      r2Sx = 0
      r2Sy = 0
      for r2S = 0 to nArch - 1
        r2Sx = r2Sx + obsX(acI(r2S))
        r2Sy = r2Sy + obsY(acI(r2S))
      next
      r2Sx = r2Sx \ nArch
      r2Sy = r2Sy \ nArch
    end if
    r2D = distance(r2Sx, r2Sy, mainX + 2, mainY + 1)
    if r2D >= 15 then
      r2Sj = 1
      r2Sx = r2Sx + ((mainX + 2 - r2Sx) * 2) \ r2D
      r2Sy = r2Sy + ((mainY + 1 - r2Sy) * 2) \ r2D
    end if
  end if
end sub

sub r2SolOrd(r2q)
  if distance(amX(r2q), amY(r2q), r2Sx, r2Sy) > 4 then
    if changed = 1 or amIdle(r2q) = 1 or worldTick mod 48 = 0 then
      call orderUnit(r2q, r2Sx, r2Sy)
    end if
  end if
end sub

' BarInc: r2BarOk = 0 holds the Barracks beyond HomeBarracks.
sub r2Bar()
  r2BarOk = 1
  if BarInc > 0 then
    if nBarAll >= goldN \ BarInc then
      r2BarOk = 0
    end if
  end if
end sub

' PlanCount: Peons walking to an unlaid plan count as sites / buildings.
sub r2Plans()
  for r2S = ownBuildings to ownBuildings + ownUnits - 1
    if obsSub(r2S) = PeonKind then
      r2D = plannedBuildKind(obsId(r2S))
      if r2D >= 0 then
        busySites = busySites + 1
        if r2D = FarmKind then
          nFarm = nFarm + 1
        elseif r2D = BarracksKind then
          nBarAll = nBarAll + 1
        elseif r2D = MillKind then
          millAny = 1
        elseif r2D = BlacksmithKind then
          smithAny = 1
        elseif r2D = ChurchKind then
          churchAny = 1
        elseif r2D = StablesKind then
          stablesAny = 1
        end if
      end if
    end if
  next
end sub

' SplitDef, before the archers' home-defence rule: r2Sd = 1 while a
' detachment (epoch r2Ep) holds home; homeThr is then hidden (r2Ht keeps it)
' from the main group's objective rules until r2SplitEnd.
sub r2Split()
  r2Ht = homeThr
  if homeThr > 0 then
    r2SdQ = worldTick
  end if
  if r2Sd = 1 and homeThr = 0 and worldTick - r2SdQ > 10 * tickRate then
    call r2Reset()
    r2Sd = 0
    print "SPLIT home quiet, detachment rejoins"
  end if
  if homeThr >= HomeDefendThr and defendHome = 0 then
    r2K = SdMul * homeThr + 2
    if r2K * 2 > nArch then
      if r2Sd = 1 then
        print "SPLIT threat "; homeThr; " too big for a detachment, all home"
        call r2Reset()
      end if
      r2Sd = 0
    else
      ' Main group far from the threat? (EngMain group, else centroid)
      if EngMain = 1 and emN >= 3 then
        r2Ax = emX
        r2Ay = emY
      else
        r2Ax = 0
        r2Ay = 0
        for r2S = 0 to nArch - 1
          r2Ax = r2Ax + obsX(acI(r2S))
          r2Ay = r2Ay + obsY(acI(r2S))
        next
        r2Ax = r2Ax \ nArch
        r2Ay = r2Ay \ nArch
      end if
      r2N = 0
      if r2Sd = 1 then
        for r2S = 0 to nArch - 1
          r2L = acId(r2S) mod 1024
          if r2A(r2L) = acId(r2S) and r2A(1024 + r2L) = r2Ep then
            r2N = r2N + 1
          end if
        next
      end if
      if r2Sd = 0 and distance(r2Ax, r2Ay, homeThrX, homeThrY) >= 20 then
        r2Sd = 1
        r2Ep = r2Ep + 1
        r2N = 0
        print "SPLIT threat "; homeThr; " at "; homeThrX; " "; homeThrY; " send "; r2K; " of "; nArch
      end if
      if r2Sd = 1 then
        ' Top up to r2K: the archers nearest the threat not yet detached
        ' (at most 6 per decision, the rest on the next ones: work budget).
        r2It = 0
        while r2N < r2K and r2It < 6
          r2It = r2It + 1
          r2Bd = 9999
          r2Hb = -1
          for r2S = 0 to nArch - 1
            r2L = acId(r2S) mod 1024
            if r2A(r2L) <> acId(r2S) or r2A(1024 + r2L) <> r2Ep then
              r2D = distance(obsX(acI(r2S)), obsY(acI(r2S)), homeThrX, homeThrY)
              if r2D < r2Bd then
                r2Bd = r2D
                r2Hb = r2S
              end if
            end if
          next
          if r2Hb < 0 then
            r2N = r2K
          else
            r2L = acId(r2Hb) mod 1024
            r2A(r2L) = acId(r2Hb)
            r2A(1024 + r2L) = r2Ep
            kMode(r2L) = 0
            r2N = r2N + 1
          end if
        wend
      end if
    end if
  end if
  if r2Sd = 1 then
    r2Hx = homeThrX
    r2Hy = homeThrY
    if homeThr = 0 then
      r2Hx = rpX
      r2Hy = rpY
    end if
    if distance(r2Hx, r2Hy, r2Px, r2Py) > 4 then
      ' The detachment's point moved: its archers re-issue.
      call r2Reset()
      r2Px = r2Hx
      r2Py = r2Hy
    end if
    homeThr = 0
  end if
end sub

' SplitDef: detached archers (this epoch) get their order again (kMode 0).
sub r2Reset()
  for r2S = 0 to nArch - 1
    r2L = acId(r2S) mod 1024
    if r2A(r2L) = acId(r2S) and r2A(1024 + r2L) = r2Ep then
      kMode(r2L) = 0
    end if
  next
end sub

sub r2SplitEnd()
  homeThr = r2Ht
end sub

' SplitDef: r2Dt = 1 for a detached archer (id r2id): its point is (r2Hx, r2Hy).
sub r2Det(r2id)
  r2Dt = 0
  if r2Sd = 1 then
    if r2A(r2id mod 1024) = r2id and r2A(1024 + r2id mod 1024) = r2Ep then
      r2Dt = 1
    end if
  end if
end sub

' Step StepLen tiles straight away from (ex, ey) (kite2.bas).
sub stepAway(unitId, ux, uy, ex, ey)
  sx = 0
  if ux > ex then
    sx = 1
  end if
  if ux < ex then
    sx = -1
  end if
  sy = 0
  if uy > ey then
    sy = 1
  end if
  if uy < ey then
    sy = -1
  end if
  if sx = 0 and sy = 0 then
    sx = 0 - side
  end if
  moved = 0
  call tryStep(unitId, ux + sx * StepLen, uy + sy * StepLen)
  if moved = 0 then
    call tryStep(unitId, ux + sx * StepLen, uy)
  end if
  if moved = 0 then
    call tryStep(unitId, ux, uy + sy * StepLen)
  end if
  if moved = 0 then
    call tryStep(unitId, ux + sx * StepLen, uy + StepLen)
  end if
  if moved = 0 then
    call tryStep(unitId, ux + sx * StepLen, uy - StepLen)
  end if
end sub

' Hold point EngBack tiles from (hpx, hpy) toward the rally (fwdX, fwdY),
' on open ground.
' EcCheap: this decision's listed Engage fighters (grid index = dgInfo 19648 =
' eaI's index; ebFx / ebFy / ebFn) chained per 6-tile quarter of a 12-tile cell
' (id 4 * cell + quarter: ebS6 stamp, ebH6 head, box ebU0-ebV1); the occupied
' cells in a list (ebNc: ebCa / ebCb cell x / y, ebCl id, box ebX0-ebY1) and
' the box of all of them (ebGx0-ebGy1, ebN fighters).
sub ebBoxes()
  ebN = 0
  ebNc = 0
  for ebq = 0 to nLe - 1
    ebF = dgInfo(19648 + ebq)
    if ebF >= 0 then
      ebPx = dgInfo(19136 + ebq)
      ebPy = dgInfo(19392 + ebq)
      ebFx(ebF) = ebPx
      ebFy(ebF) = ebPy
      ebC = (ebPy \ 12) * gcN + ebPx \ 12
      ebE = 4 * ebC + ((ebPy \ 6) mod 2) * 2 + (ebPx \ 6) mod 2
      if ebS6(ebE) <> worldTick then
        ebS6(ebE) = worldTick
        ebH6(ebE) = -1
        ebU0(ebE) = ebPx
        ebU1(ebE) = ebPx
        ebV0(ebE) = ebPy
        ebV1(ebE) = ebPy
        if ebSt(ebC) <> worldTick then
          ebSt(ebC) = worldTick
          ebCl(ebNc) = ebC
          ebCa(ebNc) = ebPx \ 12
          ebCb(ebNc) = ebPy \ 12
          ebNc = ebNc + 1
        end if
      else
        if ebPx < ebU0(ebE) then
          ebU0(ebE) = ebPx
        elseif ebPx > ebU1(ebE) then
          ebU1(ebE) = ebPx
        end if
        if ebPy < ebV0(ebE) then
          ebV0(ebE) = ebPy
        elseif ebPy > ebV1(ebE) then
          ebV1(ebE) = ebPy
        end if
      end if
      ebFn(ebF) = ebH6(ebE)
      ebH6(ebE) = ebF
      ebN = ebN + 1
    end if
  next
  ' Cell boxes from their quarters, and the box of all fighters.
  ebGx0 = 99999
  ebGx1 = -99999
  ebGy0 = 99999
  ebGy1 = -99999
  for ebK = 0 to ebNc - 1
    ebX0(ebK) = 99999
    ebX1(ebK) = -99999
    ebY0(ebK) = 99999
    ebY1(ebK) = -99999
    for ebE = 4 * ebCl(ebK) to 4 * ebCl(ebK) + 3
      if ebS6(ebE) = worldTick then
        if ebU0(ebE) < ebX0(ebK) then
          ebX0(ebK) = ebU0(ebE)
        end if
        if ebU1(ebE) > ebX1(ebK) then
          ebX1(ebK) = ebU1(ebE)
        end if
        if ebV0(ebE) < ebY0(ebK) then
          ebY0(ebK) = ebV0(ebE)
        end if
        if ebV1(ebE) > ebY1(ebK) then
          ebY1(ebK) = ebV1(ebE)
        end if
      end if
    next
    if ebX0(ebK) < ebGx0 then
      ebGx0 = ebX0(ebK)
    end if
    if ebX1(ebK) > ebGx1 then
      ebGx1 = ebX1(ebK)
    end if
    if ebY0(ebK) < ebGy0 then
      ebGy0 = ebY0(ebK)
    end if
    if ebY1(ebK) > ebGy1 then
      ebGy1 = ebY1(ebK)
    end if
  next
end sub

' EcCheap: the RgGrid 4 contact search for archer q (obs index ai, at ex, ey):
' the fighters in the occupied cells of the 3 x 3 round it, walked by 6-tile
' quarter, skipping a cell or quarter whose box is farther than bestC (or as
' far, unless q already holds the best pair). The result is the minimum of
' (distance, archer order, fighter index) over those fighters, as in the walk
' of the whole 3 x 3.
sub ebArch()
  ebA = ex \ 12
  ebB = ey \ 12
  for ebK = 0 to ebNc - 1
    if ebCa(ebK) >= ebA - 1 and ebCa(ebK) <= ebA + 1 and ebCb(ebK) >= ebB - 1 and ebCb(ebK) <= ebB + 1 then
      call ebLow(ebX0(ebK), ebX1(ebK), ebY0(ebK), ebY1(ebK))
      if ebLb < bestC or (ebLb = bestC and q = gcQ) then
        for ebE = 4 * ebCl(ebK) to 4 * ebCl(ebK) + 3
          if ebS6(ebE) = worldTick then
            call ebLow(ebU0(ebE), ebU1(ebE), ebV0(ebE), ebV1(ebE))
            if ebLb < bestC or (ebLb = bestC and q = gcQ) then
              ebF = ebH6(ebE)
              while ebF >= 0
                dq = distance(ex, ey, ebFx(ebF), ebFy(ebF))
                if dq < bestC then
                  bestC = dq
                  fq = ai
                  gcQ = q
                  gcI = ebF
                elseif dq = bestC and q = gcQ and ebF < gcI then
                  gcI = ebF
                end if
                ebF = ebFn(ebF)
              wend
            end if
          end if
        next
      end if
    end if
  next
end sub

' EcCheap: Chebyshev distance from (ex, ey) to the box [ebAx, ebBx] x [ebAy, ebBy] in ebLb.
sub ebLow(ebAx, ebBx, ebAy, ebBy)
  ebLb = 0
  if ebAx > ex then
    ebLb = ebAx - ex
  elseif ex > ebBx then
    ebLb = ex - ebBx
  end if
  if ebAy > ey then
    if ebAy - ey > ebLb then
      ebLb = ebAy - ey
    end if
  elseif ey > ebBy then
    if ey - ebBy > ebLb then
      ebLb = ey - ebBy
    end if
  end if
end sub

' Clerics (30+ mana) within cvR of (cvx, cvy), times HealEngV * engU, in cvOut.
sub clerVal(cvx, cvy, cvR)
  cvOut = 0
  if HealEngV > 0 then
    for cvq = 0 to nCler - 1
      cvi = obsIndexOf(dgInfo(8200 + cvq))
      if cvi >= 0 then
        if distance(obsX(cvi), obsY(cvi), cvx, cvy) <= cvR and mana(dgInfo(8200 + cvq)) >= 30 then
          cvOut = cvOut + HealEngV * engU
        end if
      end if
    next
  end if
end sub

' Append a patrol (rsK 0) or enemy-scout (rsK 1) point, snapped to the
' nearest passable tile within 8.
sub addRsPoint(rpx, rpy)
  if rsK = 0 and ptN >= 16 then
    exit sub
  end if
  if rsK = 1 and esN >= 10 then
    exit sub
  end if
  rpOk = 0
  rpr = 0
  while rpOk = 0 and rpr <= 8
    for rpdx = 0 - rpr to rpr
      for rpdy = 0 - rpr to rpr
        if rpOk = 0 and rpx + rpdx >= 2 and rpx + rpdx <= mapSize - 3 and rpy + rpdy >= 2 and rpy + rpdy <= mapSize - 3 then
          if tilePassable(rpx + rpdx, rpy + rpdy) <> 0 then
            rpOk = 1
            if rsK = 0 then
              dgInfo(8100 + 2 * ptN) = rpx + rpdx
              dgInfo(8101 + 2 * ptN) = rpy + rpdy
              ptN = ptN + 1
            else
              dgInfo(8140 + 2 * esN) = rpx + rpdx
              dgInfo(8141 + 2 * esN) = rpy + rpdy
              esN = esN + 1
            end if
          end if
        end if
      next
    next
    rpr = rpr + 1
  wend
end sub

' Probe: mark the current enemy start tried; go to the nearest untried one.
sub probeNext()
  dgInfo(6000 + pbT) = 1
  pbBd = 99999
  pbQ = -1
  for pq = 0 to nStart0 - 1
    if dgInfo(6000 + pq) = 0 and ehAlive(pq) = 1 then
      dm = distance(ehX(pq) + 2, ehY(pq) + 1, pbX, pbY)
      if dm < pbBd then
        pbBd = dm
        pbQ = pq
      end if
    end if
  next
  pbSw = worldTick
  pbTg = 0
  if pbQ < 0 then
    pbState = 4
    print "PROBE done, home"
  else
    pbT = pbQ
    pbState = 2
    print "PROBE next enemy at "; ehX(pbT) + 2; " "; ehY(pbT) + 1
  end if
end sub

sub holdPoint(hpx, hpy)
  hd = distance(hpx, hpy, fwdX, fwdY)
  engHX = fwdX
  engHY = fwdY
  if hd > 10 then
    hb = 10
    hok = 0
    while hok = 0 and hb < hd
      engHX = hpx + ((fwdX - hpx) * hb) \ hd
      engHY = hpy + ((fwdY - hpy) * hb) \ hd
      if tilePassable(engHX, engHY) <> 0 then
        hok = 1
        if TowerRet >= 1 then
          ' and out of reach (+ 2) of every remembered armed enemy tower
          for twI = 0 to nEt - 1
            if etAlive(twI) = 1 then
              twH = etR(twI) + 2
              if (etX(twI) - engHX) * (etX(twI) - engHX) + (etY(twI) - engHY) * (etY(twI) - engHY) < twH * twH then
                hok = 0
              end if
            end if
          next
        end if
      end if
      hb = hb + 2
    wend
    if hok = 0 then
      engHX = fwdX
      engHY = fwdY
    end if
  end if
  if TeamFix = 1 then
    if (EngNear = 0 and (HoldSide = 1 or (HoldSide = 2 and allySeen = 1)) and side * (engHX - mapSize \ 2) > 0) or engHY < 4 or engHY > mapSize - 5 then
      engHX = fwdX
      engHY = fwdY
    end if
  end if
end sub

' TowerRet 1: an archer at (ux, uy) walking to (twX, twY) whose straight line
' passes within reach + 2 of a remembered armed enemy tower (reach = range + 1
' from the footprint centre, etR(q)) gets a waypoint round the first
' such tower instead: the tangent point at radius reach + 4, or 45 degrees
' round it once that close, turning the shorter way; a waypoint inside another
' tower's reach or on a blocked tile tries the other way, then 4 and 8 tiles
' wider. Out: (twX, twY), twQ = the tower (-1 = straight line is clear).
sub twWay()
  twQ = -1
  twT = 99999
  twA = twX - ux
  twB = twY - uy
  twL = twA * twA + twB * twB
  if twL > 0 then
    for twI = 0 to nEt - 1
      if etAlive(twI) = 1 then
        twR = etR(twI) + 2
        twE = (etX(twI) - ux) * twA + (etY(twI) - uy) * twB
        twD = (etX(twI) - twX) * (etX(twI) - twX) + (etY(twI) - twY) * (etY(twI) - twY)
        if twE > 0 and twD > twR * twR then
          twS = (twE * 1024) \ twL
          if twS > 1024 then
            twS = 1024
          end if
          twF = etX(twI) - ux - (twA * twS) \ 1024
          twG = etY(twI) - uy - (twB * twS) \ 1024
          if twF * twF + twG * twG < twR * twR and twS < twT then
            twT = twS
            twQ = twI
          end if
        end if
      end if
    next
  end if
  if twQ >= 0 then
    twVx = ux - etX(twQ)
    twVy = uy - etY(twQ)
    if twVx = 0 and twVy = 0 then
      twVx = 0 - side
    end if
    ' shorter way: the goal's side of the line tower -> archer
    twK = 1
    if twVx * (twY - etY(twQ)) - twVy * (twX - etX(twQ)) < 0 then
      twK = -1
    end if
    twL = twVx * twVx + twVy * twVy
    twD = twVx
    if twD < 0 then
      twD = 0 - twD
    end if
    if twVy < 0 then
      twD = twD - twVy
    else
      twD = twD + twVy
    end if
    for twI = 1 to 5
      twD = (twD + twL \ twD) \ 2
    next
    if twD < 1 then
      twD = 1
    end if
    twOk = 0
    twRho = etR(twQ) + 4
    while twOk = 0 and twRho <= etR(twQ) + 12
      for twG = 0 to 1
        if twOk = 0 then
          twS = twK
          if twG = 1 then
            twS = 0 - twK
          end if
          if twL * 1000 <= 2000 * twRho * twRho then
            twF = etX(twQ) + (twRho * 724 * (twVx - twS * twVy)) \ (1024 * twD)
            twE = etY(twQ) + (twRho * 724 * (twVy + twS * twVx)) \ (1024 * twD)
          else
            twH = twL - twRho * twRho
            twT = twD
            for twI = 1 to 5
              twT = (twT + twH \ twT) \ 2
            next
            twF = etX(twQ) + (twRho * (twRho * twVx - twS * twT * twVy)) \ twL
            twE = etY(twQ) + (twRho * (twRho * twVy + twS * twT * twVx)) \ twL
          end if
          twOk = 0
          if twF >= 1 and twE >= 1 and twF < mapSize - 1 and twE < mapSize - 1 then
            twOk = tilePassable(twF, twE)
          end if
          if twOk <> 0 then
            for twI = 0 to nEt - 1
              if etAlive(twI) = 1 and twI <> twQ then
                twH = etR(twI) + 1
                if (etX(twI) - twF) * (etX(twI) - twF) + (etY(twI) - twE) * (etY(twI) - twE) < twH * twH then
                  twOk = 0
                end if
              end if
            next
          end if
        end if
      next
      twRho = twRho + 4
    wend
    if twOk <> 0 then
      twX = twF
      twY = twE
    else
      twQ = -1
    end if
  end if
end sub

' ThrRet helpers. rtCs: cos of rtCk * 22.5 degrees (rtCk 0..4) x 1000 in rtCv.
sub rtCs(rtCk)
  rtCv = 0
  if rtCk = 0 then
    rtCv = 1000
  elseif rtCk = 1 then
    rtCv = 924
  elseif rtCk = 2 then
    rtCv = 707
  elseif rtCk = 3 then
    rtCv = 383
  end if
end sub

' rtSec: bearing sector 0..15 (22.5 degrees each, 0 = +x, 4 = +y) of (sx, sy) in rtS.
sub rtSec(sx, sy)
  rtAx = sx
  if rtAx < 0 then
    rtAx = 0 - rtAx
  end if
  rtAy = sy
  if rtAy < 0 then
    rtAy = 0 - rtAy
  end if
  rtS = 0
  if rtAx + rtAy > 0 then
    rtD = (rtAy * 1000) \ (rtAx + rtAy)
    rtKq = 4
    if rtD < 166 then
      rtKq = 0
    elseif rtD < 401 then
      rtKq = 1
    elseif rtD < 599 then
      rtKq = 2
    elseif rtD < 834 then
      rtKq = 3
    end if
    if sx >= 0 and sy >= 0 then
      rtS = rtKq
    elseif sx < 0 and sy >= 0 then
      rtS = 8 - rtKq
    elseif sx < 0 then
      rtS = 8 + rtKq
    else
      rtS = (16 - rtKq) mod 16
    end if
  end if
end sub

' rtDir: unit vector x 1000 of sector rtDs in (rtDx, rtDy).
sub rtDir(rtDs)
  if rtDs <= 4 then
    call rtCs(rtDs)
    rtDx = rtCv
    call rtCs(4 - rtDs)
    rtDy = rtCv
  elseif rtDs <= 8 then
    call rtCs(8 - rtDs)
    rtDx = 0 - rtCv
    call rtCs(rtDs - 4)
    rtDy = rtCv
  elseif rtDs <= 12 then
    call rtCs(rtDs - 8)
    rtDx = 0 - rtCv
    call rtCs(12 - rtDs)
    rtDy = 0 - rtCv
  else
    call rtCs(16 - rtDs)
    rtDx = rtCv
    call rtCs(rtDs - 12)
    rtDy = 0 - rtCv
  end if
end sub

' rtBlk: mark sectors rtBs - rtBw .. rtBs + rtBw blocked (rtA 7300-7315).
sub rtBlk(rtBs, rtBw)
  for rtJ = 0 - rtBw to rtBw
    rtA(7300 + (rtBs + rtJ + 16) mod 16) = 1
  next
end sub

' rtCor (ThrNar): rtIn = 1 if the fighter (rtFx0, rtFy0) stands ahead on the
' cluster's walk home: projection on centre (rtCx, rtCy) -> hold point past
' the centre and at most 3 tiles beyond the hold point, and within ThrCor of
' the line.
sub rtCor(rtFx0, rtFy0)
  rtIn = 0
  rtVa = engHX - rtCx
  rtVb = engHY - rtCy
  rtVl = rtVa * rtVa + rtVb * rtVb
  if rtVl > 0 then
    rtWp = (rtFx0 - rtCx) * rtVa + (rtFy0 - rtCy) * rtVb
    ' past the centre, and along the line at most len + 3 (w / len)
    if rtWp > 0 then
      rtLn = distance(rtCx, rtCy, engHX, engHY)
      if rtLn < 1 then
        rtLn = 1
      end if
      if rtWp \ rtLn <= rtLn + 3 then
        rtW = (rtWp * 1024) \ rtVl
        if rtW > 1024 then
          rtW = 1024
        end if
        rtQx = rtCx + (rtVa * rtW) \ 1024 - rtFx0
        rtQy = rtCy + (rtVb * rtW) \ 1024 - rtFy0
        if rtQx * rtQx + rtQy * rtQy <= ThrCor * ThrCor then
          rtIn = 1
        end if
      end if
    end if
  end if
end sub

' rtSeg: 1 in rtOk if the walk (rtSx, rtSy) -> (rtTx, rtTy) keeps 4+ tiles from
' every fighter threat of the cluster (rtA 7400 list) and out of every live
' remembered tower's reach + 2.
sub rtSeg(rtSx, rtSy, rtTx, rtTy)
  rtOk = 1
  rtVa = rtTx - rtSx
  rtVb = rtTy - rtSy
  rtVl = rtVa * rtVa + rtVb * rtVb
  for rtJ = 0 to rtNf + rtNt - 1
    rtPx = rtA(7400 + 3 * rtJ)
    rtPy = rtA(7401 + 3 * rtJ)
    rtPr = rtA(7402 + 3 * rtJ)
    rtW = 0
    if rtVl > 0 then
      rtW = ((rtPx - rtSx) * rtVa + (rtPy - rtSy) * rtVb) * 1024 \ rtVl
    end if
    if rtW < 0 then
      rtW = 0
    end if
    if rtW > 1024 then
      rtW = 1024
    end if
    rtQx = rtSx + (rtVa * rtW) \ 1024 - rtPx
    rtQy = rtSy + (rtVb * rtW) \ 1024 - rtPy
    if rtQx * rtQx + rtQy * rtQy < rtPr * rtPr then
      ' a fighter right next to the start always "blocks": only count it past the start
      if rtPr > 4 or rtW > 0 then
        rtOk = 0
      end if
    end if
  next
end sub

' ThrRet (see the knob): cluster the falling-back army (acI) on 6-tile cells
' (8-neighbour flood fill: units within 6 always link, never beyond 11 per
' axis; units within 5 of the hold point are left out: they hold),
' then for the 4 largest clusters of 2+ (others keep the hold point): threats
' = enemy fighters within 12 of its box (at most 10) and, only when there is
' one, live remembered armed towers within reach + 6 of the
' centre (without fighters twWay walks each archer round towers); a cluster
' within 5 of the hold point holds as before; blocked bearings (16 sectors) ->
' the old hold point if its bearing is open and the straight walk is clear,
' else a flee point in the open gap of 3+ sectors whose interior direction is
' nearest home (the previous direction instead if open and within 2 sectors),
' else the previous direction if open, else the widest gap's centre; the flee
' point = first passable spot 6-30 tiles out that is out of every tower's
' reach + 2 and 10+ from every fighter threat.
' rtA: slot (id mod 1024) -> plan tick * 16 + cluster; 1024 + slot issued
' flee target (x * 256 + y); 4096 + cell label (6-tile cells, plan tick * 64
' + cluster); 6000-6999 fill stack; 7000 + k * 16 cluster (n, sum x, sum y,
' min x, max x, min y, max y, tx, ty, mode, sector, prev); 7300-7315 blocked
' sectors; 7400-7495 threat list (x, y, radius); 7500-7627 enemy fighters
' (x, y); 7700 + q cell of acI(q); per cell 9400 count, 10700 sum x, 12000
' sum y, 13300 last flee direction (tick * 32 + sector + 1); fighters in 8-tile
' cells: 14600 + cell head (tick * 128 + k + 1), 7630 + k next.
sub rtPlanA()
  rtPend = worldTick
  rtCw = mapSize \ 6 + 1
  rtNc = 0
  rtSt = worldTick * 64
  rtNq = nArch
  if rtNq > 256 then
    rtNq = 256
  end if
  for rtQ = 0 to rtNq - 1
    rtUx = obsX(acI(rtQ))
    rtUy = obsY(acI(rtQ))
    rtC = (rtUy \ 6) * rtCw + rtUx \ 6
    if rtC < 0 or rtC >= 1300 then
      rtC = -1
    elseif (rtUx - engHX) * (rtUx - engHX) + (rtUy - engHY) * (rtUy - engHY) <= 25 then
      ' at the hold point: holds as before, not planned
      rtC = -1
    elseif rtA(4096 + rtC) <> rtSt then
      rtA(4096 + rtC) = rtSt
      rtA(9400 + rtC) = 1
      rtA(10700 + rtC) = rtUx
      rtA(12000 + rtC) = rtUy
    else
      rtA(9400 + rtC) = rtA(9400 + rtC) + 1
      rtA(10700 + rtC) = rtA(10700 + rtC) + rtUx
      rtA(12000 + rtC) = rtA(12000 + rtC) + rtUy
    end if
    rtA(7700 + rtQ) = rtC
  next
  for rtQ = 0 to rtNq - 1
    rtC = rtA(7700 + rtQ)
    if rtC >= 0 and rtNc < 12 then
      if rtA(4096 + rtC) = rtSt then
        rtNc = rtNc + 1
        rtB = 7000 + rtNc * 16
        rtA(rtB) = 0
        rtA(rtB + 1) = 0
        rtA(rtB + 2) = 0
        rtA(rtB + 3) = 9999
        rtA(rtB + 4) = -1
        rtA(rtB + 5) = 9999
        rtA(rtB + 6) = -1
        rtA(rtB + 9) = 0
        rtA(rtB + 11) = -1
        rtA(4096 + rtC) = rtSt + rtNc
        rtA(6000) = rtC
        rtSp = 1
        while rtSp > 0
          rtSp = rtSp - 1
          rtE = rtA(6000 + rtSp)
          rtEx = rtE mod rtCw
          rtEy = rtE \ rtCw
          ' this cell's units into the cluster (box from the cell: +-4 tiles)
          rtA(rtB) = rtA(rtB) + rtA(9400 + rtE)
          rtA(rtB + 1) = rtA(rtB + 1) + rtA(10700 + rtE)
          rtA(rtB + 2) = rtA(rtB + 2) + rtA(12000 + rtE)
          if rtEx * 6 < rtA(rtB + 3) then
            rtA(rtB + 3) = rtEx * 6
          end if
          if rtEx * 6 + 5 > rtA(rtB + 4) then
            rtA(rtB + 4) = rtEx * 6 + 5
          end if
          if rtEy * 6 < rtA(rtB + 5) then
            rtA(rtB + 5) = rtEy * 6
          end if
          if rtEy * 6 + 5 > rtA(rtB + 6) then
            rtA(rtB + 6) = rtEy * 6 + 5
          end if
          if rtA(rtB + 11) < 0 and rtA(13300 + rtE) > 0 then
            if worldTick - rtA(13300 + rtE) \ 32 <= 72 then
              rtA(rtB + 11) = rtA(13300 + rtE) mod 32 - 1
            end if
          end if
          for rtJy = rtEy - 1 to rtEy + 1
            rtF0 = rtJy * rtCw
            for rtJx = rtEx - 1 to rtEx + 1
              rtF = rtF0 + rtJx
              if rtJx >= 0 and rtJx < rtCw and rtF >= 0 and rtF < 1300 then
                if rtA(4096 + rtF) = rtSt then
                  rtA(4096 + rtF) = rtSt + rtNc
                  rtA(6000 + rtSp) = rtF
                  rtSp = rtSp + 1
                end if
              end if
            next
          next
        wend
      end if
    end if
  next
end sub

' rtPlanB (same decision, after rtPlanA): per cluster threats, gaps, flee point.
sub rtPlanB()
  rtPn = 0
  rtGw = mapSize \ 8 + 1
  ' enemy fighters (live, not Peons) once: 7500 + 2 * k = x, y (at most 64)
  ' (only those within 12 of the clusters' union box: allies' fights elsewhere
  ' are visible too in team games)
  rtX0 = 9999
  rtX1 = -1
  rtY0 = 9999
  rtY1 = -1
  for rtK = 1 to rtNc
    rtB = 7000 + rtK * 16
    if rtA(rtB) >= 2 then
      if rtA(rtB + 3) < rtX0 then
        rtX0 = rtA(rtB + 3)
      end if
      if rtA(rtB + 4) > rtX1 then
        rtX1 = rtA(rtB + 4)
      end if
      if rtA(rtB + 5) < rtY0 then
        rtY0 = rtA(rtB + 5)
      end if
      if rtA(rtB + 6) > rtY1 then
        rtY1 = rtA(rtB + 6)
      end if
    end if
  next
  rtX0 = rtX0 - 12
  rtX1 = rtX1 + 12
  rtY0 = rtY0 - 12
  rtY1 = rtY1 + 12
  rtNe = 0
  for rtQe = 0 to nLe - 1
    rtLi = leI(rtQe)
    rtXe = obsX(rtLi)
    rtYe = obsY(rtLi)
    if rtXe >= rtX0 and rtXe <= rtX1 and rtYe >= rtY0 and rtYe <= rtY1 and rtNe < 64 then
      if obsSub(rtLi) <> PeonKind then
        rtA(7500 + 2 * rtNe) = rtXe
        rtA(7501 + 2 * rtNe) = rtYe
        ' bucket into 8-tile cells: head 14600 + cell (tick * 128 + k + 1), next 7630 + k
        rtG = (rtYe \ 8) * rtGw + rtXe \ 8
        rtA(7630 + rtNe) = -1
        if rtA(14600 + rtG) \ 128 = worldTick then
          rtA(7630 + rtNe) = rtA(14600 + rtG) mod 128 - 1
        end if
        rtA(14600 + rtG) = worldTick * 128 + rtNe + 1
        rtNe = rtNe + 1
      end if
    end if
  next
  rtPc = 0
  ' plan the 4 largest clusters of 2+ (rtA(cluster + 12) = 1); a lone archer
  ' or a small extra group keeps the hold point (twWay still walks it round towers)
  for rtK = 1 to rtNc
    rtA(7000 + rtK * 16 + 12) = 0
  next
  for rtJ = 1 to 4
    rtBestS = 0
    rtBest = 1
    for rtK = 1 to rtNc
      rtB = 7000 + rtK * 16
      if rtA(rtB + 12) = 0 and rtA(rtB) > rtBest then
        rtBest = rtA(rtB)
        rtBestS = rtK
      end if
    next
    if rtBestS > 0 then
      rtA(7000 + rtBestS * 16 + 12) = 1
    end if
  next
  for rtK = 1 to rtNc
    rtB = 7000 + rtK * 16
    rtN = rtA(rtB)
    ' the 4 largest clusters of 2+ (rtPlanB selection above); others hold course
    if rtA(rtB + 12) = 1 then
      rtPc = rtPc + 1
      rtCx = rtA(rtB + 1) \ rtN
      rtCy = rtA(rtB + 2) \ rtN
      for rtJ = 0 to 15
        rtA(7300 + rtJ) = 0
      next
      rtNf = 0
      rtNt = 0
      rtX0 = rtA(rtB + 3) - 12
      rtX1 = rtA(rtB + 4) + 12
      rtY0 = rtA(rtB + 5) - 12
      rtY1 = rtA(rtB + 6) + 12
      ' fighters from the 8-tile grid cells overlapping the box (+12)
      rtGx0 = rtX0 \ 8
      if rtX0 < 0 then
        rtGx0 = 0
      end if
      rtGy0 = rtY0 \ 8
      if rtY0 < 0 then
        rtGy0 = 0
      end if
      rtGx1 = rtX1 \ 8
      if rtGx1 >= rtGw then
        rtGx1 = rtGw - 1
      end if
      rtGy1 = rtY1 \ 8
      if rtGy1 >= rtGw then
        rtGy1 = rtGw - 1
      end if
      for rtGy = rtGy0 to rtGy1
        for rtGx = rtGx0 to rtGx1
          rtQe = -1
          if rtA(14600 + rtGy * rtGw + rtGx) \ 128 = worldTick then
            rtQe = rtA(14600 + rtGy * rtGw + rtGx) mod 128 - 1
          end if
          while rtQe >= 0
            rtXe = rtA(7500 + 2 * rtQe)
            rtYe = rtA(7501 + 2 * rtQe)
            if rtXe >= rtX0 and rtXe <= rtX1 and rtYe >= rtY0 and rtYe <= rtY1 and rtNf < 10 then
              rtIn = 1
              if ThrNar >= 1 then
                ' ThrNar: only fighters ahead on the walk home (within ThrCor of the
                ' straight segment centre -> hold point, past the centre, at most
                ' 3 tiles beyond the hold point)
                call rtCor(rtXe, rtYe)
              end if
            end if
            if rtXe >= rtX0 and rtXe <= rtX1 and rtYe >= rtY0 and rtYe <= rtY1 and rtNf < 10 and rtIn = 1 then
              rtA(7400 + 3 * rtNf) = rtXe
              rtA(7401 + 3 * rtNf) = rtYe
              rtA(7402 + 3 * rtNf) = 4
              rtNf = rtNf + 1
              call rtSec(rtXe - rtCx, rtYe - rtCy)
              rtW = 1
              if rtAx <= 4 and rtAy <= 4 then
                rtW = 2
              end if
              rtJ0 = rtS + 16 - rtW
              for rtJ = rtJ0 to rtJ0 + 2 * rtW
                rtA(7300 + rtJ mod 16) = 1
              next
            end if
            rtQe = rtA(7630 + rtQe)
          wend
        next
      next
      for rtQt = 0 to nEt - 1
        if etAlive(rtQt) = 1 and rtNf > 0 and rtNf + rtNt < 32 then
          rtR = etR(rtQt) + 2
          rtD2 = distance(etX(rtQt), etY(rtQt), rtCx, rtCy)
          ' Towers only shape the flight from fighters (blocked bearings, walk
          ' and flee point out of reach): a cluster with no fighter threat keeps
          ' the hold point, and twWay walks each archer round towers (a centroid
          ' test alone misfires when a detour splits the group either side).
          if rtD2 <= rtR + 4 then
            rtA(7400 + 3 * (rtNf + rtNt)) = etX(rtQt)
            rtA(7401 + 3 * (rtNf + rtNt)) = etY(rtQt)
            rtA(7402 + 3 * (rtNf + rtNt)) = rtR
            rtNt = rtNt + 1
            call rtSec(etX(rtQt) - rtCx, etY(rtQt) - rtCy)
            rtW = 3
            if rtD2 > rtR then
              rtR2 = (rtR * 1000) \ rtD2
              rtW = 0
              if rtR2 >= 831 then
                rtW = 3
              elseif rtR2 >= 556 then
                rtW = 2
              elseif rtR2 >= 195 then
                rtW = 1
              end if
            end if
            call rtBlk(rtS, rtW)
          end if
        end if
      next
      rtA(rtB + 7) = engHX
      rtA(rtB + 8) = engHY
      rtA(rtB + 10) = -1
      call rtSec(engHX - rtCx, engHY - rtCy)
      rtHs = rtS
      rtWhy = 0
      ' At the hold point (within 5) the cluster holds and fights as before
      ' ("fall back further" moves the hold point when pushed).
      if rtNf + rtNt > 0 and distance(rtCx, rtCy, engHX, engHY) > 5 then
        rtWhy = 1
        if rtA(7300 + rtHs) = 0 then
          call rtSeg(rtCx, rtCy, engHX, engHY)
          if rtOk = 1 then
            rtWhy = 2
          end if
        end if
      end if
      if rtWhy = 1 then
        ' gaps: start at a blocked sector, walk once round
        rtB0 = -1
        for rtJ = 0 to 15
          if rtA(7300 + rtJ) = 1 then
            rtB0 = rtJ
          end if
        next
        rtDsel = -1
        rtBest = 0
        rtBestS = -1
        rtHg = -1
        rtPg = -1
        rtPs = rtA(rtB + 11)
        if rtB0 >= 0 then
          rtRun = 0
          rtRs = 0
          for rtJ = rtB0 + 1 to rtB0 + 16
            rtJj = rtJ mod 16
            if rtA(7300 + rtJj) = 0 then
              if rtRun = 0 then
                rtRs = rtJ
              end if
              rtRun = rtRun + 1
            end if
            if rtA(7300 + rtJj) = 1 or rtJ = rtB0 + 16 then
              if rtRun > 0 then
                ' gap rtRs .. rtRs + rtRun - 1 (unwrapped)
                if rtRun > rtBest then
                  rtBest = rtRun
                  rtBestS = rtRs
                end if
                if rtRun >= 3 then
                  ' an opening of 3+ sectors: its interior direction nearest home
                  rtO = (rtHs - rtRs + 32) mod 16
                  rtCost = 0
                  rtCand = rtHs
                  if rtO < 1 or rtO > rtRun - 2 then
                    rtE1 = (rtRs + 1) mod 16
                    rtE2 = (rtRs + rtRun - 2) mod 16
                    rtD1 = (rtHs - rtE1 + 32) mod 16
                    if 16 - rtD1 < rtD1 then
                      rtD1 = 16 - rtD1
                    end if
                    rtD2 = (rtHs - rtE2 + 32) mod 16
                    if 16 - rtD2 < rtD2 then
                      rtD2 = 16 - rtD2
                    end if
                    rtCost = rtD1
                    rtCand = rtE1
                    if rtD2 < rtD1 then
                      rtCost = rtD2
                      rtCand = rtE2
                    end if
                  end if
                  if rtHg < 0 or rtCost < rtHc or (rtCost = rtHc and rtRun > rtHw) then
                    rtHg = rtCand
                    rtHc = rtCost
                    rtHw = rtRun
                  end if
                end if
                if rtPs >= 0 and rtRun >= 2 and (rtPs - rtRs + 32) mod 16 < rtRun then
                  rtPg = rtPs
                end if
              end if
              rtRun = 0
            end if
          next
          if rtHg >= 0 then
            rtDsel = rtHg
            ' hysteresis: keep the previous direction if still open and close
            if rtPg >= 0 then
              rtD1 = (rtPg - rtHg + 32) mod 16
              if 16 - rtD1 < rtD1 then
                rtD1 = 16 - rtD1
              end if
              if rtD1 <= 2 then
                rtDsel = rtPg
              end if
            end if
          elseif rtPg >= 0 then
            rtDsel = rtPg
          elseif rtBest > 0 then
            rtDsel = (rtBestS + (rtBest - 1) \ 2) mod 16
          end if
        end if
        if rtDsel >= 0 then
          call rtDir(rtDsel)
          rtFx = -1
          rtLx = -1
          rtLy = -1
          rtT = 6
          while rtT <= 30 and rtFx < 0
            rtBx = rtCx + (rtDx * rtT) \ 1000
            rtBy = rtCy + (rtDy * rtT) \ 1000
            if rtBx >= 2 and rtBy >= 2 and rtBx < mapSize - 2 and rtBy < mapSize - 2 then
              if tilePassable(rtBx, rtBy) <> 0 then
                rtLx = rtBx
                rtLy = rtBy
                rtOk = 1
                ' 10+ from every fighter threat
                for rtJ = 0 to rtNf - 1
                  rtQx = rtA(7400 + 3 * rtJ) - rtBx
                  rtQy = rtA(7401 + 3 * rtJ) - rtBy
                  if rtQx * rtQx + rtQy * rtQy < 100 then
                    rtOk = 0
                  end if
                next
                ' and out of reach + 2 of every live tower
                for rtQt = 0 to nEt - 1
                  if etAlive(rtQt) = 1 then
                    rtR = etR(rtQt) + 2
                    if (etX(rtQt) - rtBx) * (etX(rtQt) - rtBx) + (etY(rtQt) - rtBy) * (etY(rtQt) - rtBy) < rtR * rtR then
                      rtOk = 0
                    end if
                  end if
                next
                if rtOk = 1 then
                  rtFx = rtBx
                  rtFy = rtBy
                end if
              end if
            end if
            rtT = rtT + 3
          wend
          if rtFx < 0 and rtLx >= 0 then
            rtFx = rtLx
            rtFy = rtLy
          end if
          if rtFx >= 0 then
            rtA(rtB + 7) = rtFx
            rtA(rtB + 8) = rtFy
            rtA(rtB + 9) = 1
            rtA(rtB + 10) = rtDsel
          end if
        end if
      end if
      if rtWhy >= 1 and rtPn < 4 and (ThrRet = 2 or (rtA(rtB + 9) = 1 and rtA(rtB + 10) <> rtA(rtB + 11))) then
        rtPn = rtPn + 1
        print "RETRT cl "; rtK; " n "; rtN; " at "; rtCx; " "; rtCy; " thr "; rtNf; " "; rtNt; " home "; rtHs; " dir "; rtA(rtB + 10); " prev "; rtA(rtB + 11); " go "; rtA(rtB + 7); " "; rtA(rtB + 8); " hold "; engHX; " "; engHY
      end if
    end if
  next
  ' publish the plan: each archer of rtPlanA (same decision, same acI order)
  ' gets its cell's cluster; each cell remembers the flee direction (tick * 32
  ' + sector + 1) for the next plan's hysteresis
  for rtQ = 0 to rtNq - 1
    rtSl = acId(rtQ) mod 1024
    rtA(rtSl) = 0
    rtC = rtA(7700 + rtQ)
    if rtC >= 0 then
      rtK = rtA(4096 + rtC) - rtSt
      if rtK >= 1 and rtK <= 12 then
        rtA(rtSl) = rtPend * 16 + rtK
        rtB = 7000 + rtK * 16
        rtA(13300 + rtC) = 0
        if rtA(rtB + 9) = 1 then
          rtA(13300 + rtC) = worldTick * 32 + rtA(rtB + 10) + 1
        end if
      end if
    end if
  next
  rtLast = rtPend
end sub

' RetCoh 1 (diagnostic, prints only): army cohesion when a fall back ends
' (rcEv 1 = "RUSH engage", 2 = "hold cancelled"). Prints seconds since the
' fall back, archers, archers within 8 of the main group (EngMain) and of the
' hold point, within 16 / 24 of the hold point, archers walking to a flee
' point (kMode 12) / round a tower (11), then greedy clusters (leader + all
' unassigned within 8, at most 12): size and centre distance to the hold point.
' rtA 8000 + q = cluster of acI(q); 8300 + 3k = n, sum x, sum y.
sub rcLog(rcEv)
  rcNq = nArch
  if rcNq > 256 then
    rcNq = 256
  end if
  rcM = -1
  if EngMain = 1 and emN > 0 then
    rcM = 0
  end if
  rcH8 = 0
  rcH16 = 0
  rcH24 = 0
  rcFl = 0
  rcTw = 0
  for rcQ = 0 to rcNq - 1
    rcUx = obsX(acI(rcQ))
    rcUy = obsY(acI(rcQ))
    rtA(8000 + rcQ) = 0
    if rcM >= 0 then
      if distance(rcUx, rcUy, emX, emY) <= 8 then
        rcM = rcM + 1
      end if
    end if
    rcD = distance(rcUx, rcUy, engHX, engHY)
    if rcD <= 8 then
      rcH8 = rcH8 + 1
    end if
    if rcD <= 16 then
      rcH16 = rcH16 + 1
    end if
    if rcD <= 24 then
      rcH24 = rcH24 + 1
    end if
    rcSl = acId(rcQ) mod 1024
    if kMode(rcSl) = 12 then
      rcFl = rcFl + 1
    elseif kMode(rcSl) = 11 then
      rcTw = rcTw + 1
    end if
  next
  rcK = 0
  for rcQ = 0 to rcNq - 1
    if rtA(8000 + rcQ) = 0 and rcK < 12 then
      rcK = rcK + 1
      rcLx = obsX(acI(rcQ))
      rcLy = obsY(acI(rcQ))
      rtA(8300 + 3 * rcK) = 0
      rtA(8301 + 3 * rcK) = 0
      rtA(8302 + 3 * rcK) = 0
      for rcQ2 = rcQ to rcNq - 1
        if rtA(8000 + rcQ2) = 0 then
          rcUx = obsX(acI(rcQ2))
          rcUy = obsY(acI(rcQ2))
          if distance(rcUx, rcUy, rcLx, rcLy) <= 8 then
            rtA(8000 + rcQ2) = rcK
            rtA(8300 + 3 * rcK) = rtA(8300 + 3 * rcK) + 1
            rtA(8301 + 3 * rcK) = rtA(8301 + 3 * rcK) + rcUx
            rtA(8302 + 3 * rcK) = rtA(8302 + 3 * rcK) + rcUy
          end if
        end if
      next
    end if
  next
  ' cluster k: rtA 8340 + k = size, 8360 + k = centre distance to the hold point
  for rcJ = 1 to 12
    rtA(8340 + rcJ) = 0
    rtA(8360 + rcJ) = 0
  next
  for rcJ = 1 to rcK
    rcN = rtA(8300 + 3 * rcJ)
    rtA(8340 + rcJ) = rcN
    rtA(8360 + rcJ) = distance(rtA(8301 + 3 * rcJ) \ rcN, rtA(8302 + 3 * rcJ) \ rcN, engHX, engHY)
  next
  print "RETCOH ev "; rcEv; " s "; (worldTick - engSwT) \ tickRate; " arch "; nArch; " main "; rcM; " hold8 "; rcH8; " hold16 "; rcH16; " hold24 "; rcH24; " flee "; rcFl; " tw "; rcTw; " le "; nLe; " hold "; engHX; " "; engHY; " cl "; rtA(8341); " "; rtA(8361); " "; rtA(8342); " "; rtA(8362); " "; rtA(8343); " "; rtA(8363); " "; rtA(8344); " "; rtA(8364); " "; rtA(8345); " "; rtA(8365); " "; rtA(8346); " "; rtA(8366); " "; rtA(8347); " "; rtA(8367); " "; rtA(8348); " "; rtA(8368); " "; rtA(8349); " "; rtA(8369); " "; rtA(8350); " "; rtA(8370); " "; rtA(8351); " "; rtA(8371); " "; rtA(8352); " "; rtA(8372)
end sub

' CatBomb helpers. bmToi: integer part of a fixed-point value 0..511 (bmI).
sub bmToi(bmFv)
  bmI = 0
  bmFp = 256
  while bmFp >= 1
    if bmFv >= bmI + bmFp then
      bmI = bmI + bmFp
    end if
    bmFp = bmFp \ 2
  wend
end sub

' bmDist: Euclidean distance (bmEd) between two fixed-point points (Newton).
sub bmDist(bax, bay, bbx, bby)
  bmEx = bax - bbx
  bmEy = bay - bby
  bmV = bmEx * bmEx + bmEy * bmEy
  bmEd = 0
  if bmV > 0 then
    bmEd = bmV
    if bmV > 4 then
      bmEd = bmV / 4
    end if
    if bmV > 64 then
      bmEd = bmV / 10
    end if
    for bmSi = 1 to 6
      bmEd = (bmEd + bmV / bmEd) / 2
    next
  end if
end sub

' Volley pattern offsets (along the fire line, across it) for n stones:
' dgInfo 16464 + k along, 16480 + k across; bmPatK = pattern id.
sub bmPattern(bmPn)
  for bmPk = 0 to 15
    dgInfo(16464 + bmPk) = 0
    dgInfo(16480 + bmPk) = 0
  next
  if bmPn <= 4 then
    ' Diamond, side 1.75: vertices 1.24 out along and across the line.
    bmPatK = 4
    dgInfo(16464) = 124 / 100
    dgInfo(16465) = 0 - 124 / 100
    dgInfo(16482) = 124 / 100
    dgInfo(16483) = 0 - 124 / 100
  elseif bmPn = 5 then
    bmPatK = 5
    dgInfo(16465) = 14 / 10
    dgInfo(16466) = 0 - 14 / 10
    dgInfo(16483) = 14 / 10
    dgInfo(16484) = 0 - 14 / 10
  elseif bmPn = 6 then
    ' Centre + pentagon r 1.5.
    bmPatK = 6
    dgInfo(16465) = 15 / 10
    dgInfo(16466) = 46 / 100
    dgInfo(16482) = 143 / 100
    dgInfo(16467) = 0 - 121 / 100
    dgInfo(16483) = 88 / 100
    dgInfo(16468) = 0 - 121 / 100
    dgInfo(16484) = 0 - 88 / 100
    dgInfo(16469) = 46 / 100
    dgInfo(16485) = 0 - 143 / 100
  else
    ' Filled hexagon, spacing 2 (centre + 6 at r 2), then the next ring.
    bmPatK = 7
    dgInfo(16465) = 2
    dgInfo(16466) = 1
    dgInfo(16482) = 1732 / 1000
    dgInfo(16467) = 0 - 1
    dgInfo(16483) = 1732 / 1000
    dgInfo(16468) = 0 - 2
    dgInfo(16469) = 0 - 1
    dgInfo(16485) = 0 - 1732 / 1000
    dgInfo(16470) = 1
    dgInfo(16486) = 0 - 1732 / 1000
    dgInfo(16487) = 346 / 100
    dgInfo(16488) = 0 - 346 / 100
    dgInfo(16473) = 3
    dgInfo(16489) = 1732 / 1000
    dgInfo(16474) = 3
    dgInfo(16490) = 0 - 1732 / 1000
    dgInfo(16475) = 0 - 3
    dgInfo(16491) = 1732 / 1000
    dgInfo(16476) = 0 - 3
    dgInfo(16492) = 0 - 1732 / 1000
  end if
end sub

' TeamLT: digits of tcS$ from 1-based tcP, tcL long -> tcV (-1 if not digits).
sub tcNum(tcP, tcL)
  tcV = 0
  for tcA = 0 to tcL - 1
    tcJ = asc(mid$(tcS$, tcP + tcA, 1)) - 48
    if tcJ < 0 or tcJ > 9 or tcV < 0 then
      tcV = -1
    else
      tcV = tcV * 10 + tcJ
    end if
  next
end sub

' TeamLT: append tcV zero-padded to tcL digits to tcM$.
sub tcPut(tcV, tcL)
  if tcV < 0 then
    tcV = 0
  end if
  if tcL = 3 and tcV > 999 then
    tcV = 999
  end if
  if tcV > 999999 then
    tcV = 999999
  end if
  tcF$ = trim$(str$(tcV))
  while len(tcF$) < tcL
    tcF$ = "0" + tcF$
  wend
  tcM$ = tcM$ + tcF$
end sub

' TeamLT: DM "LT" + kind tcK (1 S, 2 E, 3 H, 4 M) about target rTX, rTY,
' group lmX, lmY, weight lmW to every allied seat.
sub tcSend(tcK)
  tcM$ = "LTM"
  if tcK = 1 then
    tcM$ = "LTS"
  elseif tcK = 2 then
    tcM$ = "LTE"
  elseif tcK = 3 then
    tcM$ = "LTH"
  end if
  call tcPut(rTX, 3)
  call tcPut(rTY, 3)
  call tcPut(lmX, 3)
  call tcPut(lmY, 3)
  call tcPut(lmW, 6)
  tcO = 0
  while tcO < 8 and tcO < mailboxPlayers()
    if tcO <> selfPlayer and relation(tcO) <> 2 then
      discardResult = sendChat(tcO, tcM$)
    end if
    tcO = tcO + 1
  wend
  dgInfo(28936) = worldTick
  dgInfo(28937) = tcK
  dgInfo(28948) = dgInfo(28948) + 1
  if dgInfo(28948) <= 3 or dgInfo(28948) mod 20 = 0 or tcK <> 4 then
    print "TEAM tx "; tcM$; " n "; dgInfo(28948)
  end if
end sub

' TeamLT 1/3 Engage: allied groups that mailed E or H in the last 6 s with
' their centre within 15 of (pgX, pgY) -> tcA engage units (w / 120).
sub tcAllyW(pgX, pgY)
  tcA = 0
  if (TeamLT = 1 or TeamLT = 3) and (TeamAct \ 4) mod 2 = 1 then
    for tcO = 0 to 7
      if dgInfo(28872 + tcO) > 0 and worldTick - dgInfo(28872 + tcO) <= 6 * tickRate then
        if dgInfo(28880 + tcO) = 2 or dgInfo(28880 + tcO) = 3 then
          if distance(dgInfo(28904 + tcO), dgInfo(28912 + tcO), pgX, pgY) <= 15 then
            tcA = tcA + dgInfo(28920 + tcO) \ 120
          end if
        end if
      end if
    next
  end if
end sub

' MmComms: send mcM$ to every v40 ally (seats that said HI); count in mcSt(mcSl).
' mcSt: 0-7 seat said HI (tick + 1); 8-15 HI sent to seat; rx counts 16 HI,
' 17 F, 18 R, 19 GO, 20 H, 21 C, 22 ARCH, 23 other; tx counts 24 HI, 25 F,
' 26 R, 27 GO, 28 H, 29 C; 30 last Mid F tick; 31 last H sent; 32 last F
' sent; 33 last R sent; 35 waves launched on GO; 36 first GO tick; 37 join
' logs done; 38 / 39 last H received tick / lane; 40-42 enemy start hall
' (eh index) per lane; 45-47 C sent per lane.
sub mcTx(mcSl)
  for mcO = 0 to 7
    if mcSt(mcO) > 0 and mcO <> selfPlayer then
      discardResult = sendChat(mcO, mcM$)
      mcSt(mcSl) = mcSt(mcSl) + 1
    end if
  next
end sub

' MmComms: lane (0-2) of the enemy start hall at our rush target -> mcTL (-1 none).
sub mcTgLane()
  mcTL = -1
  for mcB = 0 to 2
    mcQ = mcSt(40 + mcB)
    if mcQ >= 0 then
      if distance(ehX(mcQ) + 2, ehY(mcQ) + 1, rTX, rTY) <= 3 then
        mcTL = mcB
      end if
    end if
  next
end sub

' MmComms: one received mail tcS$ from seat tcO (0-7).
sub mcRx()
  if tcO = selfPlayer or relation(tcO) <> 3 then
    exit sub
  end if
  mcK = tcO mod 3
  mcL = asc(mid$(tcS$, len(tcS$), 1)) - 48
  mcC$ = mid$(tcS$, 4, 1)
  if tcS$ = "H2 HI" then
    mcSt(16) = mcSt(16) + 1
    if mcSt(tcO) = 0 then
      mcSt(tcO) = worldTick + 1
      mcN = mcN + 1
      if mcK = 1 then
        mcMid = 1
      end if
      print "TEAM mc hi from "; tcO; " lane "; mcK; " n "; mcN; " our lane "; mcLane
    end if
    if mcSt(8 + tcO) = 0 and (mcLane <> 1 or MmMid >= 1) and ((MmComms \ 32) mod 2 = 0 or mcMid = 1) and (CoOp = 0 or ((CoOp \ 2) mod 2 = 1 and mcMid = 1 and (CoOp \ 128) mod 2 = 0)) then
      discardResult = sendChat(tcO, "H2 HI")
      mcSt(8 + tcO) = 1
      mcSt(24) = mcSt(24) + 1
    end if
  elseif tcS$ = "H2 ARCH" then
    mcSt(22) = mcSt(22) + 1
  elseif mcSt(tcO) = 0 then
    mcSt(23) = mcSt(23) + 1
  elseif len(tcS$) = 6 and mid$(tcS$, 4, 2) = "GO" and mcL >= 0 and mcL <= 2 then
    mcSt(19) = mcSt(19) + 1
    if mcK = 1 then
      mcFoc = mcL
      mcSt(30) = worldTick
      mcGo = 1
      if (MmComms \ 64) mod 2 = 1 and mcSt(36) = 0 and mcSt(40 + mcL) >= 0 then
        mcJn = 1
        mcJX = ehX(mcSt(40 + mcL)) + 2
        mcJY = ehY(mcSt(40 + mcL)) + 1
        print "TEAM mc soldiers join GO "; mcJX; " "; mcJY
      end if
      if mcSt(36) = 0 then
        mcSt(36) = worldTick
      end if
      print "TEAM mc GO "; mcL; " from "; tcO
    end if
  elseif len(tcS$) = 5 and mcL >= 0 and mcL <= 2 then
    if mcC$ = "F" then
      mcSt(17) = mcSt(17) + 1
      if mcK = 1 or worldTick - mcSt(30) > 192 then
        if mcK = 1 then
          mcSt(30) = worldTick
        end if
        if mcFoc <> mcL then
          print "TEAM mc focus "; mcL; " from "; tcO
        end if
        mcFoc = mcL
      end if
    elseif mcC$ = "R" then
      mcSt(18) = mcSt(18) + 1
    elseif mcC$ = "H" then
      mcSt(20) = mcSt(20) + 1
      if mcL = mcK then
        if worldTick - mcSt(38) > 20 * tickRate then
          print "TEAM mc help asked lane "; mcL; " from "; tcO
        end if
        mcSt(38) = worldTick
        mcSt(39) = mcL
      end if
    elseif mcC$ = "C" then
      mcSt(21) = mcSt(21) + 1
    else
      mcSt(23) = mcSt(23) + 1
    end if
  else
    mcSt(23) = mcSt(23) + 1
  end if
end sub

' Pings: a typed map ping (pgK: 1 Attack, 2 Defend, 3 Warning, 4 Fallback),
' at most one per kind per 10 s and one per 3 s overall.
sub tcPing(pgX, pgY, pgK)
  pgB = PingNo
  for pgI = 1 to pgK
    pgB = pgB \ 2
  next
  if (CoOp \ 64) mod 2 = 1 and mcN > 0 and pgK = 2 then
    ' CoOp 64: no Defend pings while a macromackie ally (H2 HI) is in the game
    pgB = 1
  end if
  if Pings = 1 and pgX > 0 and pgY > 0 and pgB mod 2 = 0 then
    if worldTick - dgInfo(28928 + pgK) >= 10 * tickRate and worldTick - dgInfo(28935) >= 3 * tickRate then
      discardResult = sendTypedMapPing(pgX, pgY, pgK)
      dgInfo(28928 + pgK) = worldTick
      dgInfo(28935) = worldTick
      dgInfo(28949) = dgInfo(28949) + 1
      print "PING "; pgK; " "; pgX; " "; pgY
    end if
  end if
end sub

' Tower-rush defence. tvCov: tvC = 1 when (tvX, tvY) is within reach + tvM
' of a known live armed enemy tower (etX/etY footprint centre, reach in
' etR(q): Guard 7, Cannon 8).
sub tvCov(tvX, tvY, tvM)
  tvC = 0
  for tvQ = 0 to nEt - 1
    if etAlive(tvQ) = 1 then
      if distance(tvX, tvY, etX(tvQ), etY(tvQ)) <= etR(tvQ) + tvM then
        tvC = 1
      end if
    end if
  next
end sub

' TvCover: the enemy building at obs index tvI is no Soldier target (btIn = 0)
' when it is an armed tower or covered by one.
sub tvBt(tvI)
  if obsSub(tvI) = TowerKind and obsMaxHp(tvI) > 200 and obsUnderConstruction(tvI) = 0 then
    btIn = 0
  else
    call tvCov(obsX(tvI) + 1, obsY(tvI) + 1, 1)
    if tvC = 1 then
      btIn = 0
    end if
  end if
end sub

' TvHall: tvP = 1 when a hall at the mine (tvMx, tvMy) would stand within
' reach + 4 of a known armed enemy tower or the walk there from the main hall
' (straight line, 8 steps) passes within reach + 1 of one.
sub tvPath(tvMx, tvMy)
  tvP = 0
  call tvCov(tvMx, tvMy, 4)
  if tvC = 1 then
    tvP = 1
  end if
  for tvK = 1 to 7
    if tvP = 0 then
      call tvCov(mainX + 2 + ((tvMx - mainX - 2) * tvK) \ 8, mainY + 1 + ((tvMy - mainY - 1) * tvK) \ 8, 1)
      if tvC = 1 then
        tvP = 1
      end if
    end if
  next
end sub

' EmCheap 1 (EcoMine, play-identical; card t_87a0a024): the 2 s mine scan
' tested every observed object once per ally-hall mine (up to 3) and once
' per far mine (EmUse): ~10k instructions each, with 590 objects in long
' 3v3s. emScan lists the ally mining Peons (emPx/emPy) and the enemy
' non-Peon units (emFx/emFy) in one pass, on first use in a pass (emSc).
' A list over 256 entries is marked (emPo/emFo) and the check falls back to
' the full scan, so the result is always the old one.
sub emScan()
  emSc = 1
  emPn = 0
  emFn = 0
  emPo = 0
  emFo = 0
  for emI = ownBuildings + ownUnits to obsCount - 1
    if obsKind(emI) = 2 then
      emRl = relation(obsOwner(emI))
      if obsSub(emI) = PeonKind then
        if emRl = 3 then
          emSt = obsState(emI)
          if emSt >= 4 and emSt <= 7 then
            if emPn < 256 then
              emPx(emPn) = obsX(emI)
              emPy(emPn) = obsY(emI)
              emPn = emPn + 1
            else
              emPo = 1
            end if
          end if
        end if
      elseif emRl = 2 then
        if emFn < 256 then
          emFx(emFn) = obsX(emI)
          emFy(emFn) = obsY(emI)
          emFn = emFn + 1
        else
          emFo = 1
        end if
      end if
    end if
  next
end sub

' emOk = 0 when an ally Peon in a mining state stands within 6 of (emMx, emMy).
sub emChkA(emMx, emMy)
  if emSc = 0 then
    call emScan()
  end if
  if emPo = 1 then
    for emI = ownBuildings + ownUnits to obsCount - 1
      if obsKind(emI) = 2 then
        if obsSub(emI) = PeonKind then
          if distance(obsX(emI), obsY(emI), emMx, emMy) <= 6 then
            if relation(obsOwner(emI)) = 3 and obsState(emI) >= 4 and obsState(emI) <= 7 then
              emOk = 0
            end if
          end if
        end if
      end if
    next
  else
    emJ = 0
    while emJ < emPn and emOk = 1
      if distance(emPx(emJ), emPy(emJ), emMx, emMy) <= 6 then
        emOk = 0
      end if
      emJ = emJ + 1
    wend
  end if
end sub

' emOk = 0 when an enemy non-Peon unit stands within 15 of (emMx, emMy).
sub emChkF(emMx, emMy)
  if emSc = 0 then
    call emScan()
  end if
  if emFo = 1 then
    for emI = ownBuildings + ownUnits to obsCount - 1
      if obsKind(emI) = 2 then
        if obsSub(emI) <> PeonKind and relation(obsOwner(emI)) = 2 then
          if distance(emMx, emMy, obsX(emI), obsY(emI)) <= 15 then
            emOk = 0
          end if
        end if
      end if
    next
  else
    emJ = 0
    while emJ < emFn and emOk = 1
      if distance(emMx, emMy, emFx(emJ), emFy(emJ)) <= 15 then
        emOk = 0
      end if
      emJ = emJ + 1
    wend
  end if
end sub

' emOk = 0 when a known live armed enemy tower stands within 10 of (emMx, emMy)
' (the EcoMine test with TwSafe bit 32 off).
sub emChkT(emMx, emMy)
  emJ = 0
  while emJ < nEt and emOk = 1
    if etAlive(emJ) = 1 then
      if distance(emMx, emMy, etX(emJ), etY(emJ)) <= 10 then
        emOk = 0
      end if
    end if
    emJ = emJ + 1
  wend
end sub

' TvRally: (tvRX, tvRY) = the first passable point from (tvX0, tvY0) along
' the line through the main hall centre (quarter steps; up to as far past
' the hall as the point was before it) outside reach + 3 of every known
' armed enemy tower; the hall centre if none.
sub tvRly(tvX0, tvY0)
  tvRX = mainX + 2
  tvRY = mainY + 1
  tvF = 0
  for tvK = 0 to 8
    if tvF = 0 then
      tvCx = tvX0 + ((mainX + 2 - tvX0) * tvK) \ 4
      tvCy = tvY0 + ((mainY + 1 - tvY0) * tvK) \ 4
      if tvCx >= 2 and tvCy >= 2 and tvCx <= mapSize - 3 and tvCy <= mapSize - 3 then
        if tilePassable(tvCx, tvCy) <> 0 then
          call tvCov(tvCx, tvCy, 3)
          if tvC = 0 then
            tvF = 1
            tvRX = tvCx
            tvRY = tvCy
          end if
        end if
      end if
    end if
  next
end sub

' TvHall: tvHB = 1 (refreshed every 24 ticks) while we have one hall and
' every mine the expansion could use is behind or under known armed enemy
' towers (tvPath) and at least one was refused for that: no 2nd hall then
' (not even the insurance hall by the main), so the expansion waits for
' the mine to be freed.
sub tvHallB()
  if worldTick mod 24 = 0 then
    tvHB = 0
    if TvHall >= 1 and nEtLive > 0 and nHall = 1 then
      tvOk = 0
      tvBl = 0
      for tvM2 = 0 to nMine - 1
        tvMi = obsIndexOf(mnId(tvM2))
        if tvMi >= 0 then
          if obsResource(tvMi) > 2000 and side * (mnX(tvM2) - mapSize \ 2) <= 0 and distance(mnX(tvM2), mnY(tvM2), hX(0), hY(0)) > 9 then
            call tvPath(mnX(tvM2) + 1, mnY(tvM2) + 1)
            if tvP = 1 then
              tvBl = 1
            else
              tvOk = 1
            end if
          end if
        end if
      next
      if tvBl = 1 and tvOk = 0 then
        tvHB = 1
      end if
    end if
  end if
end sub

' TvRd: tvRdOk = 0 when the enemy object at obs index tvI is a Tower more
' than 12 tiles from our hall centre (a tower chain, not a proxy in base).
sub tvRdS(tvI)
  if obsKind(tvI) = 1 and obsSub(tvI) = TowerKind then
    if distance(obsX(tvI), obsY(tvI), homeX + 2, homeY + 1) > 12 then
      tvRdOk = 0
      call tvChainOn()
    end if
  end if
end sub

' A tower chain is recognised (TvRd): TvSol caps the home Soldiers (they
' cannot hurt towers; the gold goes to the Blacksmith path instead).
sub tvChainOn()
  if tvChain = 0 then
    tvChain = 1
    print "TV chain seen"
    if TvSol > 0 and HomeSoldiers > TvSol then
      HomeSoldiers = TvSol
    end if
  end if
end sub

' TvSiege: tvNT = 1 when a known live armed enemy tower stands within 40 of
' our main hall.
sub tvNearT()
  tvNT = 0
  for tvQ = 0 to nEt - 1
    if etAlive(tvQ) = 1 then
      if distance(etX(tvQ), etY(tvQ), mainX + 2, mainY + 1) <= 40 then
        tvNT = 1
      end if
    end if
  next
end sub

' TvCover 2: home Soldiers (not the scout, not a wave, a probe or a
' building attack) standing within reach of a known armed enemy tower walk
' back to the Soldiers' rally (they chase the rusher into tower range).
sub tvPull()
  for tvA = 0 to nArmy - 1
    if tvA <> scQ and amSub(tvA) = SoldierKind then
      call tvCov(amX(tvA), amY(tvA), 0)
      if tvC = 1 then
        discardResult = moveUnit(amId(tvA), rpX, rpY)
      end if
    end if
  next
end sub

'@slot subs
' ==== part open_v10: subs
' Append a scout point, snapped to the nearest passable tile within 5.
sub addScoutPoint(apx, apy)
  if nSw >= 10 then
    if voCapSw = 0 then
      voCapSw = 1
      print "CAP scout point list full (10) t "; worldTick
    end if
    exit sub
  end if
  apOk = 0
  apr = 0
  while apOk = 0 and apr <= 5
    for apdx = 0 - apr to apr
      for apdy = 0 - apr to apr
        if apOk = 0 and apx + apdx >= 2 and apx + apdx <= mapSize - 3 and apy + apdy >= 2 and apy + apdy <= mapSize - 3 then
          if tilePassable(apx + apdx, apy + apdy) <> 0 then
            apOk = 1
            swX(nSw) = apx + apdx
            swY(nSw) = apy + apdy
          end if
        end if
      next
    next
    apr = apr + 1
  wend
  if apOk = 1 then
    nSw = nSw + 1
  end if
end sub
' ==== end part open_v10: subs

' ---------------------------------------------------------------- constants
PeonKind = 0
SoldierKind = 1
ArcherKind = 2
KnightKind = 4
CatapultKind = 5
HallKind = 0
FarmKind = 1
BarracksKind = 2
MillKind = 3
TowerKind = 4
StablesKind = 5
ChurchKind = 6
ClericKind = 6
FleshBindRes = 6
BlacksmithKind = 7
MineRadius = 22
HallGuardRadius = 20
AllyGuardRadius = 15
Cooldown = 29
KiteGap = 3
StepLen = 3
' Income per worker used by SendMode 2, per 10 s (measured: ~60 gold, ~25 wood).
GoldPer10s = 60
WoodPer10s = 25

decisions = decisions + 1

' Per-game choices made at tick 1 (OpenMix) or later (proxy hand-over) are
' re-applied here: the knob lines above run again every decision.
if mixPick = 1 then
  Opening = 1
  ProxyMacro = 1
elseif mixPick = 2 then
  Probe = 1
end if
if pxDone = 1 then
  Opening = 5
end if

' ---------------------------------------------------------------- one-time init
if inited = 0 then
  inited = 1
  DebugOn = 0
  side = 1
  if homeX > mapSize \ 2 then
    side = -1
  end if
  mixH = homeX * 31 + homeY
  for mdy = -15 to 15
    for mdx = -15 to 15
      mixB = 0
      if tilePassable(homeX + 2 + mdx, homeY + 1 + mdy) = 0 then
        mixB = 1
      end if
      mixH = (mixH * 2 + mixB) mod 1000003
    next
  next
  mixR = mixH mod 100
  mixPick = 0
  if OpenMix = 1 then
    if mixR < MixProxy then
      mixPick = 1
      Opening = 1
      ProxyMacro = 1
    elseif mixR < MixProxy + 25 then
      mixPick = 2
      Probe = 1
    end if
  end if
  print "MIX r "; mixR; " pick "; mixPick
  nEh = 0
  waveNeed = 18
  attackState = 0
  lastMode = -1
  ' The battle map mirrors across the vertical axis: every enemy start hall
  ' is the mirror of an allied start hall (x' = mapSize - 4 - x). Ours first.
  call noteEnemyHall(0, mapSize - 4 - homeX, homeY, -1)
  for i = 0 to obsCount - 1
    if obsKind(i) = 1 then
      if obsOwner(i) >= 0 and obsOwner(i) <> selfPlayer and obsSub(i) = HallKind then
        if relation(obsOwner(i)) = 3 then
          call noteEnemyHall(0, mapSize - 4 - obsX(i), obsY(i), -1)
        end if
      end if
    end if
  next
  nStart0 = nEh
  ' MmComms: enemy start hall per lane (0 top, 1 mid, 2 bottom: rank by y).
  for mcB = 0 to 2
    mcSt(40 + mcB) = -1
  next
  if nStart0 = 3 then
    for mcQ = 0 to 2
      mcA = 0
      for mcB = 0 to 2
        if ehY(mcB) < ehY(mcQ) then
          mcA = mcA + 1
        end if
      next
      mcSt(40 + mcA) = mcQ
    next
  end if
  mcLane = selfPlayer mod 3
  mcFoc = -1
  ' Rush target among the (up to 3) mirrored start halls.
  ' TargetMode 0: opposite lane. 1: an adjacent (diagonal) lane enemy, i.e.
  ' one whose own nearest enemy is not us, so its first waves walk elsewhere.
  tgtE = 0
  if TargetMode = 1 and nEh >= 3 then
    bestD = 99999
    for q = 1 to nEh - 1
      dm = distance(0, ehY(q), 0, homeY)
      if dm < bestD then
        bestD = dm
        tgtE = q
      end if
    next
  end if
  rTX = ehX(tgtE) + 2
  rTY = ehY(tgtE) + 1
  latSign = 1
  if homeY < rTY then
    latSign = -1
  end if
  fwdX = rTX - side * FwdDist
  fwdY = rTY + latSign * 0
  rushState = 0
  ' Opening -> what goes forward and what is trained there.
  ' fwdKind: the forward building (Barracks, or a Tower for Opening 3).
  ' rushUnit: the unit the forward Barracks starts with (curUnit below
  ' switches it per opening). needMill: a home Lumber Mill is part of the
  ' opening (archers and Guard Towers need a completed one).
  fwdKind = BarracksKind
  fwdW = 3
  rushUnit = ArcherKind
  needMill = 1
  if Opening = 1 then
    rushUnit = SoldierKind
    needMill = 0
  elseif Opening = 2 then
    rushUnit = SoldierKind
  elseif Opening = 3 then
    fwdKind = TowerKind
    fwdW = 2
    rushUnit = -1
  end if
  fwdCG = buildCostGold(fwdKind)
  fwdCW = buildCostWood(fwdKind)
  homeMode = 0
  if Opening >= 4 then
    homeMode = 1
    rushState = 8
    resumed = 1
    fwdX = homeX + 2 + side * HomeRallyDist
    fwdY = homeY + 1
'@slot init
' ==== part open_v10: init
    swState = 0
    nSw = 0
    if ScoutClear = 1 then
      swState = 1
      ' Two rows at +-11 (Soldier sight 5 covers 6..16 each side, where
      ' hidden sites score best): near, far, far, near.
      for q = 0 to 3
        dx = HideDMin + 1
        if q = 1 or q = 2 then
          dx = HideDMax - 1
        end if
        dy = (q \ 2) * 22 - 11
        wx = homeX + 2 + side * dx
        wy = homeY + 1 + dy
        call addScoutPoint(wx, wy)
      next
      swWp = 0
      scId = 0
    end if
' ==== end part open_v10: init
  end if
  print "RUSH target "; rTX; " "; rTY; " fwd "; fwdX; " "; fwdY; " mode "; TargetMode; " opening "; Opening
end if

' ---------------------------------------------------------------- observation pass
' TvSol: the knob lines above reset HomeSoldiers every decision.
if TvSol > 0 and tvChain = 1 and HomeSoldiers > TvSol then
  HomeSoldiers = TvSol
end if
nHall = 0
nHallDone = 0
mainHall = 0
nBar = 0
nBarAll = 0
nFarm = 0
myMill = 0
mySmith = 0
myStables = 0
myChurch = 0
churchAny = 0
smithAny = 0
stablesAny = 0
millAny = 0
millDone = 0
busySites = 0
stalledSite = -1
peonCount = 0
goldN = 0
woodN = 0
builderPeon = 0
builderDistance = 3 * mapSize
nWp = 0
nArmy = 0
nCat = 0
nCler = 0
nMage = 0
pxSeen = 0
armyStr = 0
nArch = 0
nLe = 0
' TgtPri bits (see the knob) and the enemy building list for catapults (tgB).
tgA = TgtPri mod 2
tgF = (TgtPri \ 2) mod 2
tgC = (TgtPri \ 4) mod 2
tgD = (TgtPri \ 8) mod 2
nTgB = 0
btId = 0
btD = 99
btArm = 0
btAlly = 0
taId = 0
taD = 99999
taArm = 0
fieldEnemy = 0
feD = 99
nAlly = 0
if WkGrid >= 1 then
  ' hall boxes for the enemy-unit pass (WkGrid): empty
  dgInfo(21184) = 9999
  dgInfo(21185) = -9999
  dgInfo(21186) = 9999
  dgInfo(21187) = -9999
  dgInfo(21188) = 9999
  dgInfo(21189) = -9999
  dgInfo(21190) = 9999
  dgInfo(21191) = -9999
end if
enemyArmyVis = 0
sumX = 0
sumY = 0
fwdBar = 0
fwdBarI = -1
fwdThr = 0
fwdThrD = 99
nArchers = 0
tw2 = 0
tw2I = -1
fb2 = 0
fb2I = -1
for q = 0 to nEh - 1
  ehSeen(q) = 0
next
for q = 0 to nEt - 1
  etSeen(q) = 0
next

i = 0
scanning = 1
while i < obsCount and scanning = 1
  k = obsKind(i)
  o = obsOwner(i)
  if o = selfPlayer then
    if k = 1 then
      s = obsSub(i)
      uc = obsUnderConstruction(i)
      isFwd = 0
      if s = fwdKind and rushState >= 2 then
        if distance(obsX(i), obsY(i), fwdPX, fwdPY) <= 1 then
          isFwd = 1
          fwdBar = obsId(i)
          fwdBarI = i
        end if
      end if
      if s = BarracksKind and FwdBarracks >= 2 and isFwd = 0 and rushState >= 4 then
        if distance(obsX(i), obsY(i), fwdPX, fwdPY) <= 8 then
          isFwd = 1
          fb2 = obsId(i)
          fb2I = i
        end if
      end if
      if s = TowerKind and (Opening = 3 or opTowers = 1) and isFwd = 0 then
        ' Any other own tower is the rush's second tower; never sent a
        ' home builder (the stalled-site helper would walk 140 tiles).
        isFwd = 1
        tw2 = obsId(i)
        tw2I = i
      end if
      if uc = 1 and isFwd = 0 then
        busySites = busySites + 1
        twSk = 0
        if TwSafe mod 2 = 1 and stalledSite < 0 and obsNeedsBuilder(i) = 1 then
          call tvCov(obsX(i) + buildWidth(s) \ 2, obsY(i) + buildDepth(s) \ 2, 2)
          twSk = tvC
        end if
        if stalledSite < 0 and obsNeedsBuilder(i) = 1 and twSk = 0 then
          stalledSite = i
        end if
      end if
      if capLg(0) = 0 then
        if s = HallKind and nHall >= 10 then
          capLg(0) = 1
          print "CAP own halls list full (10) t "; worldTick
        end if
      end if
      if s = HallKind and nHall < 10 then
        hId(nHall) = obsId(i)
        hX(nHall) = obsX(i)
        hY(nHall) = obsY(i)
        hHp(nHall) = obsHp(i)
        hDone(nHall) = 1 - uc
        hThr(nHall) = 0
        hThrD(nHall) = 99
        if uc = 0 then
          nHallDone = nHallDone + 1
          if mainHall = 0 then
            mainHall = obsId(i)
            mainX = obsX(i)
            mainY = obsY(i)
          end if
        end if
        if WkGrid >= 1 then
          if obsX(i) < dgInfo(21188) then
            dgInfo(21188) = obsX(i)
          end if
          if obsX(i) > dgInfo(21189) then
            dgInfo(21189) = obsX(i)
          end if
          if obsY(i) < dgInfo(21190) then
            dgInfo(21190) = obsY(i)
          end if
          if obsY(i) > dgInfo(21191) then
            dgInfo(21191) = obsY(i)
          end if
        end if
        nHall = nHall + 1
      elseif s = BarracksKind then
        if isFwd = 0 then
          nBarAll = nBarAll + 1
          if capLg(1) = 0 then
            if uc = 0 and nBar >= 8 then
              capLg(1) = 1
              print "CAP own Barracks list full (8) t "; worldTick
            end if
          end if
          if uc = 0 and nBar < 8 then
            barId(nBar) = obsId(i)
            nBar = nBar + 1
          end if
        end if
      elseif s = FarmKind then
        nFarm = nFarm + 1
      elseif s = MillKind then
        millAny = 1
        if uc = 0 then
          myMill = obsId(i)
          millDone = 1
        end if
      elseif s = BlacksmithKind then
        smithAny = 1
        if uc = 0 then
          mySmith = obsId(i)
        end if
      elseif s = ChurchKind then
        churchAny = 1
        if uc = 0 then
          myChurch = obsId(i)
        end if
      elseif s = StablesKind then
        stablesAny = 1
        if uc = 0 then
          myStables = obsId(i)
        end if
      end if
    elseif k = 2 then
      s = obsSub(i)
      if s = PeonKind then
        peonCount = peonCount + 1
        st = obsState(i)
        call checkRusher(obsId(i))
        if isR = 0 then
          osP = 0
          if OpenSplit >= 1 then
            if dgInfo(28360 + (obsId(i) mod 512)) = obsId(i) then
              if worldTick - dgInfo(27336 + (obsId(i) mod 512)) <= 24 then
                osP = dgInfo(27848 + (obsId(i) mod 512))
              end if
            end if
          end if
          if osP = 1 then
            goldN = goldN + 1
          elseif osP = 2 then
            woodN = woodN + 1
          elseif obsMineAssignment(i) <> 0 then
            goldN = goldN + 1
          elseif st >= 8 and st <= 11 then
            woodN = woodN + 1
            if capLg(2) = 0 then
              if nWp >= 32 then
                capLg(2) = 1
                print "CAP woodcutter list full (32) t "; worldTick
              end if
            end if
            if nWp < 32 then
              wpI(nWp) = i
              nWp = nWp + 1
            end if
          end if
          if st <> 5 and st <> 17 and st <> 12 and st <> 13 and obsCarrying(i) = 0 then
            cand = distance(homeX, homeY, obsX(i), obsY(i))
            if obsIdle(i) = 0 then
              cand = cand + 20
            end if
            if obsMineAssignment(i) <> 0 then
              cand = cand + 10
            end if
            if cand < builderDistance then
              builderPeon = obsId(i)
              builderDistance = cand
            end if
          end if
        end if
      else
        ' Rush group: every archer, plus Soldiers first seen next to the
        ' forward Barracks (home Barracks are ~140 tiles away).
        inRush = 0
        if s = ArcherKind then
          inRush = 1
          nArchers = nArchers + 1
        elseif s = SoldierKind then
          sl = obsId(i) mod 1024
          if clsId(sl) <> obsId(i) then
            clsId(sl) = obsId(i)
            rsTag(sl) = 0
            if fwdBar <> 0 and rushState >= 3 then
              if distance(obsX(i), obsY(i), fwdPX + 1, fwdPY + 1) <= 6 then
                rsTag(sl) = obsId(i)
              end if
            end if
          end if
          if rsTag(sl) = obsId(i) then
            inRush = 1
          end if
        end if
        if s = ClericKind and Healers >= 1 then
          if capLg(3) = 0 then
            if nCler >= 16 then
              capLg(3) = 1
              print "CAP Cleric list full (16) t "; worldTick
            end if
          end if
          if nCler < 16 then
            dgInfo(8200 + nCler) = obsId(i)
            nCler = nCler + 1
          end if
        elseif s = 3 and Mages >= 1 then
          ' Mages: ids in dgInfo(8216 + k).
          if capLg(4) = 0 then
            if nMage >= 8 then
              capLg(4) = 1
              print "CAP Mage list full (8) t "; worldTick
            end if
          end if
          if nMage < 8 then
            dgInfo(8216 + nMage) = obsId(i)
            nMage = nMage + 1
          end if
        elseif s >= 7 and Mages >= 1 and nArch < 128 then
          ' Summons (Daemon, skeletons, spiders) fight with the archers.
          acId(nArch) = obsId(i)
          acI(nArch) = i
          nArch = nArch + 1
        elseif s = CatapultKind and CatOn = 1 then
          if capLg(5) = 0 then
            if nCat >= 16 then
              capLg(5) = 1
              print "CAP catapult list full (16) t "; worldTick
            end if
          end if
          if nCat < 16 then
            catId(nCat) = obsId(i)
            catI(nCat) = i
            nCat = nCat + 1
          end if
        elseif inRush = 1 then
          if capLg(6) = 0 then
            if nArch >= 128 then
              capLg(6) = 1
              print "CAP archer list full (128) t "; worldTick
            end if
          end if
          if nArch < 128 then
            acId(nArch) = obsId(i)
            acI(nArch) = i
            nArch = nArch + 1
          end if
        elseif opOn = 1 and s = SoldierKind then
          ' Opening contract: while an opening runs its Soldiers are its own.
          inRush = 0
        elseif nArmy < 128 then
          amId(nArmy) = obsId(i)
          amX(nArmy) = obsX(i)
          amY(nArmy) = obsY(i)
          amSub(nArmy) = s
          amIdle(nArmy) = obsIdle(i)
          call unitValue(s)
          armyStr = armyStr + uv
          sumX = sumX + obsX(i)
          sumY = sumY + obsY(i)
          nArmy = nArmy + 1
        end if
      end if
    end if
  elseif o >= 0 then
    if RushDef > 0 and k = 1 then
      if relation(o) = 2 and obsHp(i) > 0 then
        d = distance(obsX(i), obsY(i), homeX + 2, homeY + 1)
        btIn = 0
        if d <= 20 then
          btIn = 1
        end if
        if Territory = 1 and terSt > 0 then
          btIn = 0
          if worldTick - dgInfo(6240 + (obsY(i) \ TerCell) * terN + obsX(i) \ TerCell) <= 48 then
            btIn = 1
          end if
          ' Towers first, then Barracks, then anything else; nearest within a class.
          if obsSub(i) = TowerKind then
            d = d - 2000
          elseif obsSub(i) = BarracksKind then
            d = d - 1000
          end if
        end if
        if TvCover >= 1 and btIn = 1 then
          call tvBt(i)
        end if
        if btIn = 1 and d < btD then
          btD = d
          btId = obsId(i)
          btX = obsX(i)
          btY = obsY(i)
          btArm = 0
          tvBtS = obsSub(i)
          if obsMaxHp(i) > 200 and obsUnderConstruction(i) = 0 and obsSub(i) = TowerKind then
            btArm = 1
          end if
        end if
        if TerAlly = 1 and btIn = 0 and (obsSub(i) = TowerKind or obsSub(i) = BarracksKind) then
          ' In a live ally's base (ally halls as of the last decision)?
          taIn = 0
          for q = 0 to taN - 1
            if distance(obsX(i), obsY(i), dgInfo(16704 + 2 * q) + 2, dgInfo(16705 + 2 * q) + 1) <= 14 then
              taIn = 1
            end if
          next
          tad2 = distance(obsX(i), obsY(i), mainX + 2, mainY + 1)
          if taIn = 1 and tad2 <= 70 then
            if obsSub(i) = TowerKind then
              tad2 = tad2 - 2000
            end if
            if tad2 < taD then
              taD = tad2
              taId = obsId(i)
              taX = obsX(i)
              taY = obsY(i)
              taArm = 0
              if obsMaxHp(i) > 200 and obsUnderConstruction(i) = 0 and obsSub(i) = TowerKind then
                taArm = 1
              end if
              ' Foundation: reachable (Soldiers ~1.25 t/s from our main) before
              ' it finishes (tower 15 s, Barracks 30 s for full HP)?
              taUc = obsUnderConstruction(i)
              taReach = 0
              if taUc = 1 and obsMaxHp(i) > 0 then
                tabs = 15
                if obsSub(i) = BarracksKind then
                  tabs = 30
                end if
                if (distance(obsX(i), obsY(i), mainX + 2, mainY + 1) * 4) \ 5 + 5 <= ((obsMaxHp(i) - obsHp(i)) * tabs) \ obsMaxHp(i) then
                  taReach = 1
                end if
              end if
            end if
          end if
        end if
      end if
    end if
    if TeamFix = 1 and k = 1 then
      if obsSub(i) = BarracksKind and relation(o) = 2 then
        pd = distance(obsX(i), obsY(i), homeX + 2, homeY + 1)
        if allySeen = 1 and allyGone = 0 then
          if distance(obsX(i), obsY(i), allyLX, allyLY) < pd then
            pd = distance(obsX(i), obsY(i), allyLX, allyLY)
          end if
        end if
        if pd <= 40 then
          if pxId <> obsId(i) then
            print "TEAM proxy barracks "; obsX(i); " "; obsY(i); " owner "; o
          end if
          pxId = obsId(i)
          pxX = obsX(i) + 1
          pxY = obsY(i) + 1
          pxSeen = 1
        end if
      end if
    end if
    if k = 1 and rushState = 1 then
      if relation(o) = 2 and distance(obsX(i), obsY(i), rSiteX + 1, rSiteY + 1) <= 6 then
        siteSeen = 1
      end if
    end if
'@slot obs
' ==== part open_v10: obs
    rsWatch = 0
    if swState = 1 then
      rsWatch = 1
    elseif ReScout = 1 and swState = 2 and minute < 6 and millAny = 0 then
      ' Provisional clear: only until the Mill is placed (archers defend after).
      rsWatch = 1
    end if
    if rsWatch = 1 then
      if relation(o) = 2 and (k = 1 or (k = 2 and obsSub(i) <> PeonKind)) then
        if distance(obsX(i), obsY(i), homeX + 2, homeY + 1) <= 34 or (snDone = 1 and distance(obsX(i), obsY(i), snX, snY) <= 10) then
          ' A re-opened (provisional) clear switches on the full rush
          ' defence only before the Mill is placed; later it just resumes
          ' the home Soldiers (archers follow once the Mill is done).
          if RushDef > 0 and (swState = 1 or millAny = 0) then
            tvRdOk = 1
            if TvRd >= 1 then
              call tvRdS(i)
            end if
            if tvRdOk = 1 then
              rdOn = 1
            end if
          end if
          swState = 3
          print "SCOUT rush seen kind "; k; " sub "; obsSub(i); " at "; obsX(i); " "; obsY(i)
          call tcPing(obsX(i), obsY(i), 3)
        end if
      end if
    end if
' ==== end part open_v10: obs
    if k = 1 then
      if SmithEarly >= 2 then
        call rfSeTw(i, o)
      end if
      if capLg(7) = 0 then
        if tgC = 1 and obsSub(i) <> TowerKind and nTgB >= 64 and relation(o) = 2 then
          capLg(7) = 1
          print "CAP enemy building list for catapults full (nTgB 64) t "; worldTick
        end if
      end if
      if tgC = 1 and obsSub(i) <> TowerKind and nTgB < 64 then
        if relation(o) = 2 then
          tgB(nTgB) = i
          nTgB = nTgB + 1
        end if
      end if
      if obsSub(i) = TowerKind and AntiTower = 1 then
        ' Armed (Guard/Cannon: max HP above a plain Tower's 200) enemy tower.
        if relation(o) = 2 and obsMaxHp(i) > 200 and obsUnderConstruction(i) = 0 then
          tf = -1
          for q = 0 to nEt - 1
            if etId(q) = obsId(i) then
              tf = q
            end if
          next
          ' EtReuse 1: a slot whose tower is down is reused first; the list holds 64.
          etNew = 0
          if tf < 0 and EtReuse = 1 then
            for q = 0 to nEt - 1
              if tf < 0 and etAlive(q) = 0 then
                tf = q
              end if
            next
            if tf >= 0 then
              etNew = 1
            end if
          end if
          if tf < 0 and (nEt < 32 or (EtReuse = 1 and nEt < 64)) then
            tf = nEt
            nEt = nEt + 1
            etNew = 1
          end if
          if capLg(19) = 0 then
            if tf < 0 then
              capLg(19) = 1
              print "CAP known armed enemy tower list full (nEt): new tower ignored t "; worldTick
            end if
          end if
          if etNew = 1 then
            etId(tf) = obsId(i)
            etX(tf) = obsX(i) + 1
            etY(tf) = obsY(i) + 1
            ' Reach + 1 from the footprint centre: Guard (range 6) 7, Cannon (range 7) 8.
            etR(tf) = 7
            if obsMaxHp(i) >= 380 then
              etR(tf) = 8
            end if
            print "RUSH tower seen "; etX(tf); " "; etY(tf); " owner "; o
          end if
          if tf >= 0 then
            etAlive(tf) = 1
            etSeen(tf) = 1
          end if
        end if
      end if
      if obsSub(i) = HallKind then
        rel = relation(o)
        if capLg(8) = 0 then
          if rel = 3 and nAlly >= 16 then
            capLg(8) = 1
            print "CAP ally hall list full (16) t "; worldTick
          end if
        end if
        if rel = 2 then
          call noteEnemyHall(obsId(i), obsX(i), obsY(i), o)
        elseif rel = 3 and nAlly < 16 then
          aX(nAlly) = obsX(i)
          aY(nAlly) = obsY(i)
          aOwn(nAlly) = o
          aThr(nAlly) = 0
          aThrD(nAlly) = 99
          if WkGrid >= 1 then
            if obsX(i) < dgInfo(21184) then
              dgInfo(21184) = obsX(i)
            end if
            if obsX(i) > dgInfo(21185) then
              dgInfo(21185) = obsX(i)
            end if
            if obsY(i) < dgInfo(21186) then
              dgInfo(21186) = obsY(i)
            end if
            if obsY(i) > dgInfo(21187) then
              dgInfo(21187) = obsY(i)
            end if
          end if
          nAlly = nAlly + 1
        end if
      end if
    elseif k = 2 then
      s = obsSub(i)
      ' Live enemy units for the rush micro (nearestEnemy also returns corpses,
      ' obsKind 5, which linger 31 s: archers stood on a dead Soldier's corpse).
      if capLg(9) = 0 then
        if relation(o) = 2 and obsHp(i) > 0 and nLe >= 256 then
          capLg(9) = 1
          print "CAP visible enemy unit list full (nLe 256) t "; worldTick
        end if
      end if
      if relation(o) = 2 and obsHp(i) > 0 and nLe < 256 then
        leI(nLe) = i
        nLe = nLe + 1
      end if
      if s <> PeonKind then
        if relation(o) = 2 then
          call unitValue(s)
          enemyArmyVis = enemyArmyVis + uv
          ex = obsX(i)
          ey = obsY(i)
          inT = 0
          if Territory = 1 and terSt > 0 then
            if worldTick - dgInfo(6240 + (ey \ TerCell) * terN + ex \ TerCell) <= 48 then
              inT = 1
            end if
          end if
          thq = -1
          if inT = 1 then
            tqd = 9999
            for q = 0 to nHall - 1
              d = distance(ex, ey, hX(q) + 2, hY(q) + 1)
              if d < tqd then
                tqd = d
                thq = q
              end if
            next
          end if
          ' WkGrid: skip the hall loops when the unit is outside the box of the
          ' halls listed so far plus the guard radius (no hall can count it).
          gcD = 1
          if WkGrid >= 1 and thq < 0 then
            gcD = 0
            if ex >= dgInfo(21188) + 2 - HallGuardRadius and ex <= dgInfo(21189) + 2 + HallGuardRadius and ey >= dgInfo(21190) + 1 - HallGuardRadius and ey <= dgInfo(21191) + 1 + HallGuardRadius then
              gcD = 1
            end if
          end if
          if gcD = 1 then
          for q = 0 to nHall - 1
            d = distance(ex, ey, hX(q) + 2, hY(q) + 1)
            if d <= HallGuardRadius or q = thq then
              hThr(q) = hThr(q) + uv
              if d < hThrD(q) then
                hThrD(q) = d
                hThrX(q) = ex
                hThrY(q) = ey
              end if
            end if
          next
          end if
          gcD = 1
          if WkGrid >= 1 then
            gcD = 0
            if ex >= dgInfo(21184) + 2 - AllyGuardRadius and ex <= dgInfo(21185) + 2 + AllyGuardRadius and ey >= dgInfo(21186) + 1 - AllyGuardRadius and ey <= dgInfo(21187) + 1 + AllyGuardRadius then
              gcD = 1
            end if
          end if
          if gcD = 1 then
          for q = 0 to nAlly - 1
            d = distance(ex, ey, aX(q) + 2, aY(q) + 1)
            if d <= AllyGuardRadius then
              aThr(q) = aThr(q) + uv
              if d < aThrD(q) then
                aThrD(q) = d
                aThrX(q) = ex
                aThrY(q) = ey
              end if
            end if
          next
          end if
          if nArmy > 0 and fieldOn = 1 then
            d = distance(ex, ey, fieldX, fieldY)
            if d <= 14 then
              fieldEnemy = fieldEnemy + uv
              if d < feD then
                feD = d
                feX = ex
                feY = ey
              end if
            end if
          end if
          if rushState >= 3 and rushState <= 4 then
            d = distance(ex, ey, fwdPX + 1, fwdPY + 1)
            if d <= 10 then
              fwdThr = fwdThr + uv
              if d < fwdThrD then
                fwdThrD = d
                fwdThrX = ex
                fwdThrY = ey
              end if
            end if
          end if
        end if
      end if
    end if
  elseif k = 3 then
    if capLg(10) = 0 then
      if nMine >= 64 and minesInit = 0 then
        capLg(10) = 1
        print "CAP mine list full (64) t "; worldTick
      end if
    end if
    if nMine < 64 and minesInit = 0 then
      mnX(nMine) = obsX(i)
      mnY(nMine) = obsY(i)
      mnId(nMine) = obsId(i)
      nMine = nMine + 1
    end if
  elseif k = 4 then
    scanning = 0
  end if
  i = i + 1
wend
minesInit = 1
if capLg(17) = 0 then
  if nArmy >= 128 then
    capLg(17) = 1
    print "CAP home army list full (nArmy 128) t "; worldTick
  end if
end if
' WkGrid: bucket the live enemy units (leI) into 12-tile cells; ex, ey scratch.
' (gcT huge = no grid this decision: every head reads as empty.)
gcT = 2000000000
if WkGrid >= 1 and nLe > 40 and nArch > 0 then
  gcN = mapSize \ 12 + 1
  gcT = worldTick * 512
  gcQ = 0
  for qe = 0 to nLe - 1
    li = leI(qe)
    ex = obsX(li)
    ey = obsY(li)
    dgInfo(19136 + qe) = ex
    dgInfo(19392 + qe) = ey
    dgInfo(19648 + qe) = -1
    if capLg(20) = 0 then
      if obsSub(li) <> PeonKind and gcQ >= 64 and (EngCap = 0 or gcQ >= 128) then
        capLg(20) = 1
        print "CAP WkGrid enemy fighter index full (gcQ) t "; worldTick
      end if
    end if
    if obsSub(li) <> PeonKind and (gcQ < 64 or (EngCap = 1 and gcQ < 128)) then
      dgInfo(19648 + qe) = gcQ
      gcQ = gcQ + 1
    end if
    gcS = 17856 + (ey \ 12) * gcN + ex \ 12
    gcD = dgInfo(gcS) - gcT - 1
    dgInfo(18880 + qe) = gcD
    dgInfo(gcS) = gcT + qe + 1
  next
end if
' TerAlly: ally halls for the next decision's pass (16704-16735: x, y).
if TerAlly = 1 then
  taN = nAlly
  for q = 0 to nAlly - 1
    dgInfo(16704 + 2 * q) = aX(q)
    dgInfo(16705 + 2 * q) = aY(q)
  next
  if taId <> 0 and btId = 0 and taArm = 0 and taUc = 1 and taReach = 1 then
    ' Foundation in an ally base that our Soldiers reach before it is done.
    btId = taId
    btX = taX
    btY = taY
    btArm = 0
    btAlly = 1
  end if
  if taId <> taLast then
    if taId <> 0 then
      print "TEAM ally-base building "; taX; " "; taY; " armed "; taArm
    end if
    taLast = taId
  end if
end if

' Enemy halls we remember but cannot see where we are looking: gone.
liveEh = 0
for q = 0 to nEh - 1
  if ehAlive(q) = 1 and ehSeen(q) = 0 then
    if tileVisible(ehX(q) + 2, ehY(q) + 1) <> 0 then
      ehAlive(q) = 0
    end if
  end if
  if ehAlive(q) = 1 then
    liveEh = liveEh + 1
  end if
next
' Remembered enemy towers whose tile we see but which are not there: gone.
for q = 0 to nEt - 1
  if etAlive(q) = 1 and etSeen(q) = 0 then
    if tileVisible(etX(q), etY(q)) <> 0 then
      etAlive(q) = 0
      print "RUSH tower down "; etX(q); " "; etY(q)
    end if
  end if
next
nEtLive = 0
for q = 0 to nEt - 1
  if etAlive(q) = 1 then
    nEtLive = nEtLive + 1
  end if
next

if mainHall = 0 then
  mainX = homeX
  mainY = homeY
end if

' EcoMine: gold left next to our completed halls, and the best free mine
' for the next hall (every 2 s).
if EcoMine >= 1 and worldTick >= emNext then
  emNext = worldTick + 2 * tickRate
  emSc = 0
  emGold = 0
  emLive = 0
  emBest = -1
  emBD = 9999
  emQ = 0
  for q = 0 to nMine - 1
    mi = obsIndexOf(mnId(q))
    emR = 0
    if mi >= 0 then
      emR = obsResource(mi)
    end if
    if emR > 0 then
      emNear = 0
      emD = 9999
      for h = 0 to nHall - 1
        d = distance(mnX(q) + 1, mnY(q) + 1, hX(h) + 2, hY(h) + 1)
        if hDone(h) = 1 and d <= 12 then
          emNear = 1
        end if
        if d < emD then
          emD = d
        end if
      next
      if emNear = 1 then
        emGold = emGold + emR
        emLive = emLive + 1
      end if
      emOk = 0
      if emR > EmMinGold and emD > 9 and worldTick >= dgInfo(16640 + q) then
        emOk = 1
      end if
      if side * (mnX(q) - mapSize \ 2) > 0 then
        emOk = 0
      end if
      if emOk = 1 then
        for h = 0 to nEh - 1
          if ehAlive(h) = 1 then
            if distance(mnX(q) + 1, mnY(q) + 1, ehX(h) + 2, ehY(h) + 1) <= 9 then
              emOk = 0
            end if
          end if
        next
        if EmCheap >= 1 and (TwSafe \ 32) mod 2 = 0 then
          ' EmCheap: one distance per tower (the TwSafe 32 term is off).
          call emChkT(mnX(q) + 1, mnY(q) + 1)
          h = nEt
        else
        for h = 0 to nEt - 1
          if etAlive(h) = 1 then
            if distance(mnX(q) + 1, mnY(q) + 1, etX(h), etY(h)) <= 10 or ((TwSafe \ 32) mod 2 = 1 and distance(mnX(q) + 1, mnY(q) + 1, etX(h), etY(h)) <= etR(h) + 12) then
              emOk = 0
            end if
          end if
        next
        end if
      end if
      if emOk = 1 then
        emA = 0
        for h = 0 to nAlly - 1
          if distance(mnX(q) + 1, mnY(q) + 1, aX(h) + 2, aY(h) + 1) <= 9 then
            emA = 1
          end if
        next
        if emA = 1 then
          emOk = 0
          if EmAlly = 1 and emQ < 3 then
            ' A live ally hall's mine is free only if no ally Peon is near it.
            emQ = emQ + 1
            emOk = 1
            if EmCheap >= 1 then
              ' EmCheap: the ally mining Peons listed once this pass (same test).
              call emChkA(mnX(q) + 1, mnY(q) + 1)
              i = ownBuildings + ownUnits
              if i < obsCount then
                i = obsCount
              end if
            else
            for i = ownBuildings + ownUnits to obsCount - 1
              if obsKind(i) = 2 then
                if obsSub(i) = PeonKind then
                  if distance(obsX(i), obsY(i), mnX(q) + 1, mnY(q) + 1) <= 6 then
                    if relation(obsOwner(i)) = 3 and obsState(i) >= 4 and obsState(i) <= 7 then
                      emOk = 0
                    end if
                  end if
                end if
              end if
            next
            end if
          end if
        end if
      end if
      if emOk = 1 then
        ' Nearest to our halls, and on our edge of the map (away from the lane).
        emS = mnX(q) - homeX
        if emS < 0 then
          emS = 0 - emS
        end if
        emS = emS + emD
      end if
      if emOk = 1 and emS < emBD then
        emBD = emS
        emBest = q
      end if
    end if
  next
  ' EmUse N: N+ of our gold workers mine one mine more than 12 from every
  ' done hall (far trips): the next hall goes there, whatever its side and
  ' whatever gold is left near our halls, when it has gold, no hall of anyone
  ' within 9, no known enemy tower within 10 and no enemy fighter seen within
  ' 15. Up to 4 far mines tallied: ids dgInfo(29984 + k), workers 29988 + k.
  emUz = 0
  if EmUse > 0 and nHall < 6 then
    for h = 0 to 7
      dgInfo(29984 + h) = 0
    next
    for i = ownBuildings to ownBuildings + ownUnits - 1
      if obsSub(i) = PeonKind and obsMineAssignment(i) <> 0 then
        mi = obsIndexOf(obsMineAssignment(i))
        if mi >= 0 then
          emD = 9999
          for h = 0 to nHall - 1
            d = distance(obsX(mi) + 1, obsY(mi) + 1, hX(h) + 2, hY(h) + 1)
            if hDone(h) = 1 and d < emD then
              emD = d
            end if
          next
          if emD > 12 then
            emFq = -1
            for h = 0 to 3
              if emFq < 0 and (dgInfo(29984 + h) = obsMineAssignment(i) or dgInfo(29984 + h) = 0) then
                emFq = h
              end if
            next
            if emFq >= 0 then
              dgInfo(29984 + emFq) = obsMineAssignment(i)
              dgInfo(29988 + emFq) = dgInfo(29988 + emFq) + 1
            end if
          end if
        end if
      end if
    next
    emFq = -1
    emD = EmUse - 1
    for h = 0 to 3
      if dgInfo(29988 + h) > emD then
        emD = dgInfo(29988 + h)
        emFq = dgInfo(29984 + h)
      end if
    next
    if emFq <> 0 and emFq <> -1 then
      mi = emFq
      emFq = -1
      for q = 0 to nMine - 1
        if mnId(q) = mi then
          emFq = q
        end if
      next
    else
      emFq = -1
    end if
    if emFq >= 0 then
      q = emFq
      mi = obsIndexOf(mnId(q))
      emOk = 0
      if mi >= 0 and worldTick >= dgInfo(16640 + q) then
        if obsResource(mi) > EmMinGold then
          emOk = 1
        end if
      end if
      if emOk = 1 then
        for h = 0 to nHall - 1
          if distance(mnX(q) + 1, mnY(q) + 1, hX(h) + 2, hY(h) + 1) <= 9 then
            emOk = 0
          end if
        next
        for h = 0 to nAlly - 1
          if distance(mnX(q) + 1, mnY(q) + 1, aX(h) + 2, aY(h) + 1) <= 9 then
            emOk = 0
          end if
        next
        for h = 0 to nEh - 1
          if ehAlive(h) = 1 and distance(mnX(q) + 1, mnY(q) + 1, ehX(h) + 2, ehY(h) + 1) <= 9 then
            emOk = 0
          end if
        next
        for h = 0 to nEt - 1
          if etAlive(h) = 1 and (distance(mnX(q) + 1, mnY(q) + 1, etX(h), etY(h)) <= 10 or ((TwSafe \ 32) mod 2 = 1 and distance(mnX(q) + 1, mnY(q) + 1, etX(h), etY(h)) <= etR(h) + 12)) then
            emOk = 0
          end if
        next
        if emOk = 1 and TvHall >= 1 then
          call tvPath(mnX(q) + 1, mnY(q) + 1)
          if tvP = 1 then
            emOk = 0
          end if
        end if
        if EmCheap >= 1 then
          ' EmCheap: the enemy fighters listed once this pass (same test).
          if emOk = 1 then
            call emChkF(mnX(q) + 1, mnY(q) + 1)
          end if
          i = ownBuildings + ownUnits
          if i < obsCount then
            i = obsCount
          end if
        else
        for i = ownBuildings + ownUnits to obsCount - 1
          if obsKind(i) = 2 then
            if obsSub(i) <> PeonKind and relation(obsOwner(i)) = 2 then
              if distance(mnX(q) + 1, mnY(q) + 1, obsX(i), obsY(i)) <= 15 then
                emOk = 0
              end if
            end if
          end if
        next
        end if
      end if
      if emOk = 1 then
        emBest = q
        emBD = emD
        emUz = 1
      end if
    end if
  end if
end if
emWant = 0
if EcoMine >= 1 and emBld <> 0 then
  ' A builder still walking to the last EcoMine hall site.
  if worldTick - emBldT > 2 * tickRate and (plannedBuildKind(emBld) <> HallKind or worldTick - emBldT > 90 * tickRate) then
    emBld = 0
  end if
end if
if EcoMine >= 1 and emBld = 0 and emBest >= 0 and nHall = nHallDone and nHall < 6 and nBarAll >= 1 and (emGold < EmLow or emUz = 1) and rdOn <> 1 and (EmRsv = 1 or (gNow >= 2000 and wNow >= 1200) or (EmRsv = 2 and emGold < 10000)) then
  emWant = 1
  if emLogT = 0 or worldTick - emLogT > 30 * tickRate then
    emLogT = worldTick
    print "ECO mines low gold "; emGold; " live "; emLive; " next "; mnX(emBest); " "; mnY(emBest); " d "; emBD; " halls "; nHall; " far "; emUz
  end if
end if
if HallMore > 0 then
  call r2Hall()
end if
rpX = mainX + 2 + side * 7
rpY = mainY + 1
if TvRally >= 1 and homeMode = 1 and nEtLive > 0 then
  ' Keep the base rally; fwdX/fwdY changed elsewhere since our last move is
  ' a new base.
  if fwdX <> tvAX or fwdY <> tvAY then
    tvBX = fwdX
    tvBY = fwdY
  end if
  call tvRly(tvBX, tvBY)
  if tvRX <> fwdX or tvRY <> fwdY then
    print "TV rally "; tvRX; " "; tvRY; " was "; tvBX; " "; tvBY
  end if
  fwdX = tvRX
  fwdY = tvRY
  tvAX = fwdX
  tvAY = fwdY
  call tvRly(rpX, rpY)
  rpX = tvRX
  rpY = tvRY
elseif TvRally >= 1 and tvAX <> 0 then
  if fwdX = tvAX and fwdY = tvAY then
    fwdX = tvBX
    fwdY = tvBY
    print "TV rally back "; fwdX; " "; fwdY
  end if
  tvAX = 0
  tvAY = 0
end if
if worldTick <= 1 then
  flLag = -1
end if
call flResolve()
if PlanCount = 1 then
  call r2Plans()
end if
'@slot step
foodFree = foodCap - foodUsed - flUnits
if InFlight = 1 and worldTick mod 1440 = 0 and worldTick > 0 then
  print "FLIGHT sent "; flSent; " ok "; flOk; " dropped "; flDrop; " lag "; flLag
end if
minute = worldTick \ (60 * tickRate)
secs = worldTick \ tickRate

' ---------------------------------------------------------------- rush state machine
' rushState: 0 saving at home, 1 builder walking, 2 plan placed (maybe unpaid),
' 3 foundation up, 4 forward Barracks done, 9 failed (Barracks lost / no site).
' Live rush builders (drop dead ones).
rbAlive = 0
for q = 0 to RushBuilders - 1
  if rbId(q) <> 0 then
    if obsIndexOf(rbId(q)) < 0 then
      rbId(q) = 0
    else
      rbAlive = rbAlive + 1
    end if
  end if
next
' The acting builder is the first live one.
rb = 0
for q = 0 to RushBuilders - 1
  if rbId(q) <> 0 and rb = 0 then
    rb = rbId(q)
  end if
next

if rushState = 0 then
  goNow = 0
  trainedP = peonCount - 5
  if SendMode = 0 then
    if secs >= SendTick then
      goNow = 1
    end if
  elseif SendMode = 1 then
    if trainedP >= SendAfterPeon then
      goNow = 1
    end if
  else
    ' Projected resources at arrival (walk ~ 0.7 s per Chebyshev tile).
    etaS = distance(homeX + 2, homeY + 1, fwdX, fwdY) * 7 \ 10 + SendSlack
    needG = fwdCG
    needW = fwdCW
    if needMill = 1 and millAny = 0 then
      needG = needG + 600
      needW = needW + 500
    end if
    if peonsQueued < PeonsBeforeSave then
      needG = needG + 400 * (PeonsBeforeSave - peonsQueued)
    end if
    workers = goldN + woodN
    projG = gNow + (goldN * etaS \ 10) * GoldPer10s
    projW = wNow + (woodN * etaS \ 10) * WoodPer10s
    if projG >= needG and projW >= needW and peonsQueued >= PeonsBeforeSave then
      goNow = 1
    end if
    ' Never later than 3 minutes.
    if secs >= 180 then
      goNow = 1
    end if
  end if
  if goNow = 1 and Opening = 3 and tsSet = 0 then
    ' Tower site from the target's gold mine (the nearest mine to its hall).
    tsSet = 1
    bestD = 99999
    tm = -1
    for q = 0 to nMine - 1
      dm = distance(mnX(q) + 1, mnY(q) + 1, rTX, rTY)
      if dm < bestD then
        bestD = dm
        tm = q
      end if
    next
    if TowerPlace = 2 or tm < 0 or bestD > 16 then
      fwdX = rTX - side * TowerDist
      fwdY = rTY
    elseif TowerPlace = 1 then
      fwdX = (rTX + mnX(tm) + 1) \ 2
      fwdY = (rTY + mnY(tm) + 1) \ 2
    else
      fwdX = mnX(tm) + 1 - side * 3
      fwdY = mnY(tm) + 1
    end if
    print "RUSH tower site "; fwdX; " "; fwdY; " mine "; bestD; " place "; TowerPlace
  end if
  if goNow = 1 then
    for q = 0 to RushBuilders - 1
      bestD = 99999
      pick = 0
      for i = ownBuildings to ownBuildings + ownUnits - 1
        if obsSub(i) = PeonKind then
          st = obsState(i)
          if st <> 5 and st <> 17 and st <> 13 then
            call checkRusher(obsId(i))
            if isR = 0 then
              dq = distance(obsX(i), obsY(i), fwdX, fwdY)
              if obsCarrying(i) = 1 then
                dq = dq + 30
              end if
              if dq < bestD then
                bestD = dq
                pick = obsId(i)
              end if
            end if
          end if
        end if
      next
      rbId(q) = pick
    next
    rushState = 1
    sentTick = worldTick
    rb = rbId(0)
    rbAlive = 1
    ' Pick the exact site now (terrain is known; unseen units count as
    ' clear) and walk straight to it.
    ' rSiteX/Y and fwdPX/Y are the rush's own copies: trySite's siteX/Y
    ' and placedX/Y are shared with every home placement.
    rSiteX = fwdX - 1
    rSiteY = fwdY - 1
    if rb <> 0 then
      placed = 0
      probeOnly = 1
      builderPeon = rb
      wanted = fwdKind
      if SiteMode = 1 and fwdKind = BarracksKind then
        ' Target mine: the mine nearest the target hall.
        tmD = 99999
        tmX = rTX
        tmY = rTY
        for q = 0 to nMine - 1
          dm = distance(mnX(q) + 1, mnY(q) + 1, rTX, rTY)
          if dm < tmD then
            tmD = dm
            tmX = mnX(q) + 1
            tmY = mnY(q) + 1
          end if
        next
        hsCovBest = -1
        call hideSearch(tmX, tmY)
        if hsCovBest >= 0 then
          placed = 1
          placedX = rSiteX
          placedY = rSiteY
          fwdX = rSiteX + 1
          fwdY = rSiteY + 1
          print "RUSH hidden site "; rSiteX; " "; rSiteY; " cover "; hsCovBest; " mine "; tmX; " "; tmY
        end if
      end if
      if placed = 0 then
        call ringPlace(fwdX - 1, fwdY - 1, fwdW, fwdW, 0, 10)
      end if
      probeOnly = 0
      builderPeon = 0
      if placed <> 0 then
        rSiteX = placedX
        rSiteY = placedY
      end if
      placed = 0
    end if
    for q = 0 to RushBuilders - 1
      if rbId(q) <> 0 then
        discardResult = moveUnit(rbId(q), rSiteX + 1, rSiteY + 1)
      end if
    next
    print "RUSH send peons "; peonCount; " gold "; gNow; " wood "; wNow; " mill "; millAny; " site "; rSiteX; " "; rSiteY
  end if
end if

if rushState = 1 or rushState = 2 then
  if rb = 0 then
    ' Every builder died on the way: send one more, at most twice.
    if rbRetries < 2 and peonCount >= 3 then
      rbRetries = rbRetries + 1
      rushState = 0
      print "RUSH builder lost, resend"
    else
      rushState = 9
      print "RUSH fail no builder"
    end if
  end if
end if

if rushState = 1 and rb <> 0 then
  ri = obsIndexOf(rb)
  if ri >= 0 then
    if distance(obsX(ri), obsY(ri), rSiteX + 1, rSiteY + 1) <= 3 and worldTick >= nextRushTry then
      nextRushTry = worldTick + 12
      discardResult = build(rb, fwdKind, rSiteX, rSiteY)
      placed = 1
      call flAdd(2, rb, fwdKind, buildCostGold(fwdKind), buildCostWood(fwdKind), rSiteX * 1000 + rSiteY, 0)
      if placed <> 0 then
        placedX = rSiteX
        placedY = rSiteY
      else
        hb = builderPeon
        builderPeon = rb
        wanted = fwdKind
        call ringPlace(rSiteX, rSiteY, fwdW, fwdW, 0, 6)
        builderPeon = hb
      end if
      if placed <> 0 then
        rushState = 2
        placeTick = worldTick
        fwdPX = placedX
        fwdPY = placedY
        print "RUSH placed "; fwdPX; " "; fwdPY; " gold "; gNow; " wood "; wNow
      else
        rushFails = rushFails + 1
        siteFails = siteFails + 1
        if siteFails >= 6 then
          doResite = 1
        end if
        if rushFails > 40 then
          rushState = 9
          print "RUSH fail no site"
        end if
      end if
    elseif obsIdle(ri) = 1 then
      discardResult = moveUnit(rb, rSiteX + 1, rSiteY + 1)
    end if
  end if
end if

' Site taken (an enemy building on or next to it, or 6 failed placements):
' search again away from every blocked site.
if rushState = 1 and siteSeen = 1 then
  doResite = 1
end if
siteSeen = 0
if doResite = 1 and rushState = 1 and rb <> 0 then
  doResite = 0
  siteFails = 0
  if nBlk < 8 then
    blkX(nBlk) = rSiteX + 1
    blkY(nBlk) = rSiteY + 1
    nBlk = nBlk + 1
  end if
  if tmX = 0 then
    tmX = rTX
    tmY = rTY
  end if
  ' Each retry widens the hidden-site box; failing that, rings around two
  ' fallback points (the other flank, then farther out on the lane).
  HideDMax = HideDMax + 6
  HideLat = HideLat + 4
  hsCovBest = -1
  probeOnly = 1
  hb = builderPeon
  builderPeon = rb
  call hideSearch(tmX, tmY)
  if hsCovBest < 0 then
    for fbq = 0 to 1
      if hsCovBest < 0 then
        placed = 0
        wanted = fwdKind
        fbX = rTX - side * 22
        fbY = rTY - latSign * 14
        if fbq = 1 then
          fbX = rTX - side * 32
          fbY = rTY
        end if
        call ringPlace(fbX, fbY, fwdW, fwdW, 0, 8)
        if placed <> 0 then
          fbOk = 1
          for hsq = 0 to nBlk - 1
            if distance(placedX + 1, placedY + 1, blkX(hsq), blkY(hsq)) <= 9 then
              fbOk = 0
            end if
          next
          if fbOk = 1 then
            rSiteX = placedX
            rSiteY = placedY
            hsCovBest = 0
          end if
        end if
      end if
    next
  end if
  probeOnly = 0
  builderPeon = hb
  placed = 0
  if hsCovBest >= 0 and nBlk < 8 then
    fwdX = rSiteX + 1
    fwdY = rSiteY + 1
    discardResult = moveUnit(rb, rSiteX + 1, rSiteY + 1)
    print "RUSH resite "; rSiteX; " "; rSiteY; " blocked "; nBlk
  else
    rushState = 9
    print "RUSH fail no site left"
  end if
end if

if rushState = 2 then
  if fwdBar <> 0 then
    rushState = 3
    print "RUSH paid "; worldTick - placeTick; " ticks after placing"
  elseif rb <> 0 then
    ' Plan dropped (e.g. an enemy on the footprint): place again. Wait a few
    ' decisions: a foundation laid this tick shows in the next snapshot.
    if plannedBuildKind(rb) < 0 and buildQueueCount(rb) = 0 then
      dropCount = dropCount + 1
      if dropCount >= 4 then
        rushState = 1
        dropCount = 0
        print "RUSH plan dropped"
      end if
    else
      dropCount = 0
    end if
  end if
end if

if rushState = 3 or rushState = 4 then
  if fwdBar = 0 then
    rushState = 9
    print "RUSH fail barracks lost"
  end if
end if

if rushState = 3 then
  if obsUnderConstruction(fwdBarI) = 0 then
    rushState = 4
    print "RUSH barracks done mill "; millDone
  elseif obsNeedsBuilder(fwdBarI) = 1 and rb <> 0 and worldTick >= nextRushTry then
    nextRushTry = worldTick + 48
    discardResult = build(rb, fwdKind, fwdPX, fwdPY)
  elseif rb = 0 then
    ' Builder killed with the Barracks unfinished: cancel it (refund) and
    ' fall back to the home macro.
    discardResult = cancel(fwdBar)
    rushState = 9
    print "RUSH fail builder killed during construction"
  end if
end if

' Opening 3: Guard upgrades, and a second tower next to the first.
twBusy = 0
if Opening = 3 then
  if fwdBar <> 0 and rushState = 4 then
    tu = towerUpgrade(fwdBar)
    if tu = 0 and towerUpgradeTicks(fwdBar) = 0 then
      if canUpgradeTower(fwdBar, 1) <> 0 then
        discardResult = upgradeTower(fwdBar, 1)
        guardPaid = 1
        print "RUSH guard started"
      end if
    elseif tu = 1 and guardDone = 0 then
      guardDone = 1
      print "RUSH guard done"
    end if
  end if
  if tw2 <> 0 then
    if obsUnderConstruction(tw2I) = 0 then
      if towerUpgrade(tw2) = 0 and towerUpgradeTicks(tw2) = 0 and guardPaid = 1 then
        if canUpgradeTower(tw2, 1) <> 0 then
          discardResult = upgradeTower(tw2, 1)
          print "RUSH guard2 started"
        end if
      end if
    else
      twBusy = 1
      if obsNeedsBuilder(tw2I) = 1 and rb <> 0 and worldTick >= nextRushTry then
        nextRushTry = worldTick + 48
        discardResult = build(rb, TowerKind, obsX(tw2I), obsY(tw2I))
      end if
    end if
  end if
  ' Second tower once the first stands and its upgrade is paid.
  if TowerCount >= 2 and tw2Placed = 0 and rushState = 4 and guardPaid = 1 and rb <> 0 then
    if tw2 <> 0 then
      tw2Placed = 1
    elseif gNow >= fwdCG and wNow >= fwdCW and worldTick >= nextRushTry then
      nextRushTry = worldTick + 12
      hb = builderPeon
      builderPeon = rb
      wanted = TowerKind
      placed = 0
      call ringPlace(fwdPX, fwdPY, 2, 2, 1, 4)
      builderPeon = hb
      if placed <> 0 then
        tw2Placed = 1
        print "RUSH tower2 placed "; placedX; " "; placedY
      else
        tw2Tries = tw2Tries + 1
        if tw2Tries > 20 then
          tw2Placed = 2
          print "RUSH tower2 no site"
        end if
      end if
      placed = 0
    end if
  end if
  if TowerCount >= 2 and tw2Placed = 0 and rushState = 4 then
    twBusy = 1
  end if
end if

' Second forward Barracks (FwdBarracks 2).
if FwdBarracks >= 2 and Opening <> 3 and rushState = 4 then
  if fb2 <> 0 then
    if fb2Placed = 0 then
      fb2Placed = 1
      print "RUSH barracks2 placed"
    end if
    if obsUnderConstruction(fb2I) = 1 then
      twBusy = 1
      if obsNeedsBuilder(fb2I) = 1 and rb <> 0 and worldTick >= nextRushTry then
        nextRushTry = worldTick + 48
        discardResult = build(rb, BarracksKind, obsX(fb2I), obsY(fb2I))
      end if
    elseif fb2Done = 0 then
      fb2Done = 1
      print "RUSH barracks2 done"
    end if
  elseif fb2Placed = 0 and rb <> 0 then
    twBusy = 1
    if gNow >= buildCostGold(BarracksKind) + 0 and wNow >= buildCostWood(BarracksKind) and worldTick >= nextRushTry then
      nextRushTry = worldTick + 12
      hb = builderPeon
      builderPeon = rb
      wanted = BarracksKind
      placed = 0
      call ringPlace(fwdPX, fwdPY, 3, 3, 1, 5)
      builderPeon = hb
      if placed = 0 then
        fb2Tries = fb2Tries + 1
        if fb2Tries > 20 then
          fb2Placed = 2
          print "RUSH barracks2 no site"
        end if
      end if
      placed = 0
    end if
  end if
end if

' After the forward building stands (or the rush failed) the builders walk
' home and rejoin the economy once near the hall.
if (rushState = 4 and twBusy = 0) or rushState = 9 then
  for q = 0 to RushBuilders - 1
    if rbId(q) <> 0 then
      ri = obsIndexOf(rbId(q))
      if ri >= 0 then
        if distance(obsX(ri), obsY(ri), mainX, mainY) <= 12 then
          rbId(q) = 0
        elseif obsIdle(ri) = 1 or rbHome(q) = 0 then
          discardResult = moveUnit(rbId(q), mainX + 2, mainY + 1)
          rbHome(q) = 1
        end if
      end if
    end if
  next
end if

' Resume full economy once the rush has its first archers (or a deadline).
if resumed = 0 then
  rLand = 0
  if ResumeAfterArchers = 0 and rushState >= 3 then
    rLand = 1
  end if
  if ResumeAfterArchers > 0 and archersTrained >= ResumeAfterArchers then
    rLand = 1
  end if
  ' Tower rush: resume once the (first) Guard upgrade is paid.
  if Opening = 3 and guardPaid = 1 then
    rLand = 1
  end if
  if rLand = 1 or secs >= 240 or rushState = 9 then
    resumed = 1
    print "RUSH resume archers "; archersTrained; " state "; rushState
  end if
end if

' Unit the forward Barracks trains next (Openings 1 and 2 switch to archers).
curUnit = rushUnit
if Opening = 1 then
  if MillAfterSoldiers > 0 and soldiersTrained >= MillAfterSoldiers then
    needMill = 1
    if millDone = 1 then
      curUnit = ArcherKind
    end if
  end if
elseif Opening = 2 then
  if soldiersTrained >= EarlySoldiers then
    curUnit = ArcherKind
  end if
end if

if ProxyMacro = 1 and homeMode = 1 and millDone = 1 then
  ' After the hand-over the proxy Barracks trains archers too.
  curUnit = ArcherKind
end if
if ProxyMacro = 1 and homeMode = 0 and Opening = 1 then
  pxGo = 0
  if rushState = 9 then
    pxGo = 1
  elseif soldiersTrained >= 6 then
    pxGo = 1
  elseif rushState >= 1 and rushState <= 3 and worldTick > 1 then
    pxbI = -1
    if rb <> 0 then
      pxbI = obsIndexOf(rb)
    end if
    for qe = 0 to nLe - 1
      li = leI(qe)
      if distance(obsX(li), obsY(li), rSiteX + 1, rSiteY + 1) <= ProxySeenR then
        pxGo = 2
      end if
      if pxbI >= 0 then
        if distance(obsX(li), obsY(li), obsX(pxbI), obsY(pxbI)) <= ProxySeenR and distance(obsX(pxbI), obsY(pxbI), homeX + 2, homeY + 1) > 30 then
          pxGo = 2
        end if
      end if
    next
  end if
  if pxGo > 0 then
    homeMode = 1
    Opening = 5
    pxDone = 1
    needMill = 1
    resumed = 1
    swState = 2
    if pxGo = 2 then
      if fwdBar <> 0 then
        discardResult = cancel(fwdBar)
      end if
      rushState = 9
      fwdBar = 0
      fwdX = homeX + 2 + side * HomeRallyDist
      fwdY = homeY + 1
      print "PROXY scouted, abandoned; home macro"
    else
      print "PROXY done soldiers "; soldiersTrained; " state "; rushState; "; home macro"
    end if
  end if
end if

' Territory grid: 2 of our buildings per tick (round robin) stamp the cells
' within TerR with the tick; a cell is ours if stamped in the last 48 ticks.
if Territory = 1 then
  terN = mapSize \ TerCell + 1
  terSt = 1
  trc = 14 \ TerCell + 1
  for tk = 1 to 2
    if terI >= ownBuildings then
      terI = 0
    end if
    terNear = 0
    if ownBuildings > 0 then
      for q = 0 to nHall - 1
        if distance(obsX(terI), obsY(terI), hX(q) + 2, hY(q) + 1) <= 25 then
          terNear = 1
        end if
      next
    end if
    if ownBuildings > 0 and terNear = 1 then
      terCx = obsX(terI) \ TerCell
      terCy = obsY(terI) \ TerCell
      for tdy = 0 - trc to trc
        if terCy + tdy >= 0 and terCy + tdy < terN then
          for tdx = 0 - trc to trc
            if terCx + tdx >= 0 and terCx + tdx < terN and tdx * tdx + tdy * tdy <= trc * trc then
              dgInfo(6240 + (terCy + tdy) * terN + terCx + tdx) = worldTick
            end if
          next
        end if
      next
    end if
    terI = terI + 1
  next
end if

' Enemy building in our base (RushDef): its builder (an enemy Peon within 3)
' is hit first, then the building.
btPe = 0
if btId <> 0 and btPeL <> 0 then
  ' Keep chasing the same builder while it stays near the site.
  bpi = obsIndexOf(btPeL)
  if bpi >= 0 then
    if obsHp(bpi) > 0 and distance(obsX(bpi), obsY(bpi), btX, btY) <= 8 then
      btPe = btPeL
      if TvCover >= 1 then
        call tvCov(obsX(bpi), obsY(bpi), 1)
        if tvC = 1 then
          btPe = 0
        end if
      end if
    end if
  end if
end if
if btId <> 0 and btPe = 0 then
  btPd = 4
  for qe = 0 to nLe - 1
    li = leI(qe)
    if obsSub(li) = PeonKind then
      dq = distance(obsX(li), obsY(li), btX, btY)
      if TvCover >= 1 and dq < btPd then
        call tvCov(obsX(li), obsY(li), 1)
        if tvC = 1 then
          dq = 99
        end if
      end if
      if dq < btPd then
        btPd = dq
        btPe = obsId(li)
      end if
    end if
  next
end if
btEV = 0
if btId <> 0 then
  for qe = 0 to nLe - 1
    li = leI(qe)
    if obsSub(li) <> PeonKind and distance(obsX(li), obsY(li), btX, btY) <= 6 then
      call unitValue(obsSub(li))
      btEV = btEV + uv
    end if
  next
  if btArm = 1 then
    btEV = btEV + RdTwArmy
  end if
end if
btPeL = btPe
btTg = btId
if btPe <> 0 then
  btTg = btPe
end if
btNew = 0
if btTg <> btLast then
  btNew = 1
  if btTg <> 0 then
    print "RUSH base building "; btId; " at "; btX; " "; btY; " armed "; btArm; " builder "; btPe
  end if
  btLast = btTg
end if

' ---------------------------------------------------------------- threats
homeThr = 0
homeThrX = 0
homeThrY = 0
homeThrHall = -1
for q = 0 to nHall - 1
  if hThr(q) > homeThr then
    homeThr = hThr(q)
    homeThrX = hThrX(q)
    homeThrY = hThrY(q)
    homeThrHall = q
  end if
next
'@slot threat
' ==== part open_v10: threat
if Territory = 1 and RushDef > 0 and rdOn = 0 and btId <> 0 and millDone = 0 and btAlly = 0 and TvRd >= 1 and tvBtS = TowerKind and distance(btX, btY, homeX + 2, homeY + 1) > 12 then
  call tvChainOn()
end if
if Territory = 1 and RushDef > 0 and rdOn = 0 and btId <> 0 and millDone = 0 and btAlly = 0 and (TvRd = 0 or tvBtS <> TowerKind or distance(btX, btY, homeX + 2, homeY + 1) <= 12) then
  rdOn = 1
  print "RUSH defence on: building in territory"
  call tcPing(btX, btY, 3)
end if
if rdOn = 1 and homeThr = 0 and btId = 0 and nArmy >= 8 then
  rdOn = 2
  print "RUSH defence over army "; nArmy
end if
' ==== end part open_v10: threat
allyThr = 0
allyThrX = 0
allyThrY = 0
for q = 0 to nAlly - 1
  if aThr(q) > allyThr then
    if distance(aX(q), aY(q), mainX, mainY) <= 100 then
      allyThr = aThr(q)
      allyThrX = aThrX(q)
      allyThrY = aThrY(q)
    end if
  end if
next
' Pings: Defend at our hall (3+ attackers) or else at an ally hall (3+), once
' per attack: again only 12+ tiles away from the last one or after 45 s.
if Pings = 1 and worldTick mod 12 = 7 then
  pgX = 0
  if homeThr >= 3 then
    pgX = homeThrX
    pgY = homeThrY
  elseif allyThr >= 3 then
    pgX = allyThrX
    pgY = allyThrY
  end if
  if pgX > 0 then
    if distance(pgX, pgY, dgInfo(28951), dgInfo(28952)) > 12 or worldTick - dgInfo(28930) > 45 * tickRate then
      dgInfo(28951) = pgX
      dgInfo(28952) = pgY
      call tcPing(pgX, pgY, 2)
    end if
  end if
end if

' Ally watch (TeamFix): remember an ally hall; once no ally hall is left,
' move the rally point 40% of the way toward where it stood.
if TeamFix = 1 then
  if nAlly > 0 then
    allyLX = aX(0) + 2
    allyLY = aY(0) + 1
    allySeen = 1
  elseif allySeen = 1 and allyGone = 0 and homeMode = 1 then
    allyGone = 1
    fwdX = homeX + 2 + (allyLX - homeX - 2) * 2 \ 5
    fwdY = homeY + 1 + (allyLY - homeY - 1) * 2 \ 5
    print "TEAM ally gone, rally "; fwdX; " "; fwdY
  end if
end if

' TeamLT: read allies' LT mail (Andre's protocol); keep the last valid one
' per allied seat (at most 8 messages per decision; others are dropped).
if TeamLT >= 1 or MmComms >= 1 or CoOp >= 1 then
  tcI = 0
  while tcI < 8 and mailboxCount() > 0
    tcS$ = pullMailbox$()
    tcO = mailboxId()
    tcI = tcI + 1
    if (MmComms >= 1 or CoOp >= 1) and tcO >= 0 and tcO < 8 and left$(tcS$, 3) = "H2 " then
      call mcRx()
    end if
    if TeamLT >= 1 and tcO >= 0 and tcO < 8 and len(tcS$) = 21 then
      if tcO <> selfPlayer and left$(tcS$, 2) = "LT" then
        if relation(tcO) <> 2 then
          tcK = 0
          tcF$ = mid$(tcS$, 3, 1)
          if tcF$ = "S" then
            tcK = 1
          elseif tcF$ = "E" then
            tcK = 2
          elseif tcF$ = "H" then
            tcK = 3
          elseif tcF$ = "M" then
            tcK = 4
          end if
          for tcN = 0 to 4
            if tcN < 4 then
              call tcNum(4 + 3 * tcN, 3)
            else
              call tcNum(16, 6)
            end if
            if tcV < 0 then
              tcK = 0
            end if
            dgInfo(28888 + 8 * tcN + tcO) = tcV
          next
          if tcK > 0 then
            dgInfo(28950) = dgInfo(28950) + 1
            if dgInfo(28880 + tcO) <> tcK or worldTick - dgInfo(28938) >= 20 * tickRate then
              dgInfo(28938) = worldTick
              print "TEAM rx "; tcO; " "; tcF$; " "; dgInfo(28888 + tcO); " "; dgInfo(28896 + tcO); " "; dgInfo(28904 + tcO); " "; dgInfo(28912 + tcO); " "; dgInfo(28920 + tcO)
            end if
            dgInfo(28872 + tcO) = worldTick
            dgInfo(28880 + tcO) = tcK
          else
            dgInfo(28872 + tcO) = 0
          end if
        end if
      end if
    end if
  wend
end if

' MmComms: H<lane> on a home threat, C<lane> per fallen enemy start hall,
' F<our target lane> as Mid (MmMid 2), a summary line each minute.
if MmComms >= 1 and mcN > 0 and (mcLane <> 1 or MmMid >= 1) then
  if (MmComms \ 16) mod 2 = 1 and homeThr >= MmHThr and worldTick < 15000 and worldTick - mcSt(31) >= 96 and distance(homeThrX, homeThrY, homeX + 2, homeY + 1) <= 25 then
    mcSt(31) = worldTick
    mcM$ = "H2 H" + trim$(str$(mcLane))
    call mcTx(28)
  end if
  if worldTick mod 24 = 13 then
    for mcB = 0 to 2
      mcQ = mcSt(40 + mcB)
      if mcQ >= 0 then
        if ehAlive(mcQ) = 0 and mcSt(45 + mcB) = 0 then
          mcSt(45 + mcB) = 1
          mcM$ = "H2 C" + trim$(str$(mcB))
          call mcTx(29)
          print "TEAM mc clear "; mcB
        end if
      end if
    next
  end if
  if mcLane = 1 and MmMid = 2 and worldTick - mcSt(32) >= 48 then
    mcSt(32) = worldTick
    call mcTgLane()
    if mcTL >= 0 then
      mcM$ = "H2 F" + trim$(str$(mcTL))
      call mcTx(25)
    end if
  end if
end if
if MmComms >= 1 and worldTick mod 1440 = 1439 and mcSt(16) > 0 then
  print "TEAM mcsum n "; mcN; " rx HI "; mcSt(16); " F "; mcSt(17); " R "; mcSt(18); " GO "; mcSt(19); " H "; mcSt(20); " C "; mcSt(21); " ARCH "; mcSt(22); " x "; mcSt(23); " tx HI "; mcSt(24); " F "; mcSt(25); " R "; mcSt(26); " GO "; mcSt(27); " H "; mcSt(28); " C "; mcSt(29); " foc "; mcFoc; " gowaves "; mcSt(35)
end if

' MmComms 64: the Soldiers' join ends after 4 min or on a home threat of 3+.
if mcJn = 1 then
  if worldTick > mcSt(36) + 240 * tickRate or homeThr >= 3 then
    mcJn = 0
    print "TEAM mc soldiers join end thr "; homeThr
  end if
end if
' CoOp: the v40 allies' fighters by shared vision, every 24 ticks (phase 17):
' coVN all of them; coFN / coFX / coFY those in the field (CoField+ tiles out
' from our map edge) and their centre; coFE enemy fighters within 12 of it.
' Only for the bits that use it (4, 8, 16, 32): the scan costs work.
if (CoOp \ 4) mod 16 > 0 and mcN > 0 and worldTick mod 24 = 17 then
  coVN = 0
  coFN = 0
  coFX = 0
  coFY = 0
  coFE = 0
  for coI = 0 to obsCount - 1
    if obsKind(coI) = 2 then
      coO = obsOwner(coI)
      if coO >= 0 and coO < 8 then
        if mcSt(coO) > 0 and coO <> selfPlayer and obsSub(coI) <> PeonKind and obsHp(coI) > 0 then
          coVN = coVN + 1
          coA = obsX(coI)
          if side = -1 then
            coA = mapSize - coA
          end if
          if coA >= CoField then
            coFN = coFN + 1
            coFX = coFX + obsX(coI)
            coFY = coFY + obsY(coI)
          end if
        end if
      end if
    end if
  next
  if coFN > 0 then
    coFX = coFX \ coFN
    coFY = coFY \ coFN
    for qe = 0 to nLe - 1
      li = leI(qe)
      if obsSub(li) <> PeonKind then
        if distance(obsX(li), obsY(li), coFX, coFY) <= 12 then
          coFE = coFE + 1
        end if
      end if
    next
  end if
  if worldTick mod 240 = 17 then
    coA = 0
    coB = 0
    for q = 0 to nArch - 1
      coA = coA + obsX(acI(q))
      coB = coB + obsY(acI(q))
    next
    if nArch > 0 then
      coA = coA \ nArch
      coB = coB \ nArch
    end if
    print "COOP v "; coVN; " f "; coFN; " "; coFX; " "; coFY; " e "; coFE; " arch "; nArch; " "; coA; " "; coB; " go "; archGo; " st "; coSt; " foc "; mcFoc
  end if
end if
' CoOp 128 (with 2): reply HI at 4 s, to the Mid seat only, and only when it
' is our only macromackie ally (two Wave13 allies already latch each other; our
' HI then adds a seat to its launch barrier).
if (CoOp \ 128) mod 2 = 1 and (CoOp \ 2) mod 2 = 1 and coHi = 0 and worldTick >= 96 then
  coHi = 1
  if mcN = 1 and mcMid = 1 and mcLane <> 1 then
    for coI = 0 to 7
      if mcSt(coI) > 0 and coI mod 3 = 1 and mcSt(8 + coI) = 0 then
        discardResult = sendChat(coI, "H2 HI")
        mcSt(8 + coI) = 1
        mcSt(24) = mcSt(24) + 1
        print "COOP hi to "; coI
      end if
    next
  end if
end if
if CoOp >= 1 and worldTick mod 1440 = 1439 and mcSt(16) > 0 then
  print "COOP sum n "; mcN; " rx HI "; mcSt(16); " F "; mcSt(17); " R "; mcSt(18); " GO "; mcSt(19); " H "; mcSt(20); " C "; mcSt(21); " x "; mcSt(23); " tx HI "; mcSt(24); " go1 "; mcSt(36)
end if
' CoOp 16: our home Soldiers go with his first push. Before CoJoinT s, once
' the v40 Mid ally's field army (CoMinN+) is within 20 of the centre line or
' past it, they attack-move on its centre (updated every 24 ticks) until
' 4 min after or a home threat of 3+ (the MmComms 64 Soldier order).
if (CoOp \ 16) mod 2 = 1 and mcMid = 1 and mcLane <> 1 and worldTick mod 24 = 17 and coFN >= CoMinN then
  coA = coFX
  if side = -1 then
    coA = mapSize - coA
  end if
  if mcJn = 0 and coJ = 0 and worldTick < CoJoinT * tickRate and coA >= mapSize \ 2 - 20 then
    coJ = 1
    mcJn = 1
    if mcSt(36) = 0 then
      mcSt(36) = worldTick
    end if
    print "COOP soldiers join "; coFX; " "; coFY; " his "; coFN
  end if
  if mcJn = 1 and coJ = 1 then
    mcJX = coFX
    mcJY = coFY
  end if
end if
'@slot militia
' ==== part open_v10: militia
' ---------------------------------------------------------------- militia
' Peons fight enemy troops at our most threatened hall while our own army
' there is smaller: MilPer Peons per unit of enemy army value beyond ours (at
' most MilMax), the nearest first, all on the weakest enemy within MilR of
' the hall; with MilLead > 0, until our army there leads theirs by MilLead.
' A Peon within MilPull enemy hits of death steps out and is not
' recruited again for 20 s; Peons more than MilR + 4 from the hall, and all
' of them once the hall is clear or our army matches theirs, go back to work.
if (MilPer > 0 or RushDef > 0) and worldTick mod 6 = 2 then
  mq = -1
  mBest = 0
  for q = 0 to nHall - 1
    if hThr(q) > mBest then
      mBest = hThr(q)
      mq = q
    end if
  next
  mEV = 0
  mOV = 0
  mTg = 0
  mHit = 0
  if mq >= 0 then
    mHX = hX(mq) + 2
    mHY = hY(mq) + 1
    mTgHp = 9999
    for qe = 0 to nLe - 1
      li = leI(qe)
      if obsSub(li) <> PeonKind and distance(obsX(li), obsY(li), mHX, mHY) <= MilR then
        call unitValue(obsSub(li))
        mEV = mEV + uv
        hk = 10
        if obsSub(li) = KnightKind then
          hk = 17
        elseif obsSub(li) = ArcherKind then
          hk = 7
        elseif obsSub(li) = CatapultKind then
          hk = 60
        end if
        if hk > mHit then
          mHit = hk
        end if
        if obsHp(li) < mTgHp then
          mTgHp = obsHp(li)
          mTg = obsId(li)
          mTX = obsX(li)
          mTY = obsY(li)
        end if
      end if
    next
    for i = ownBuildings to ownBuildings + ownUnits - 1
      if obsSub(i) <> PeonKind and obsHp(i) > 0 then
        if distance(obsX(i), obsY(i), mHX, mHY) <= MilR + 4 then
          call unitValue(obsSub(i))
          mOV = mOV + uv
        end if
      end if
    next
  end if
  mNeed = 0
  if RushDef > 0 and btPe <> 0 and btArm = 0 and mTg = 0 and btAlly = 0 then
    ' The builder of an enemy building in our base: Peons kill it before
    ' the tower is up (Soldiers barely scratch an armoured building).
    mNeed = 4
    mTg = btPe
    mTX = btX
    mTY = btY
    mHit = 3
    mHX = homeX + 2
    mHY = homeY + 1
  elseif MilPer > 0 and mEV > 0 and mEV + MilLead > mOV then
    mNeed = (mEV + MilLead - mOV) * MilPer
    if mNeed > MilMax then
      mNeed = MilMax
    end if
  end if
  if mNeed > 0 and milOn = 0 then
    milOn = 1
    print "MIL on enemy "; mEV; " ours "; mOV; " peons "; mNeed
  elseif mNeed = 0 and milOn = 1 then
    milOn = 0
    print "MIL off enemy "; mEV; " ours "; mOV
  end if
  ' Keep, pull out or release the current militia.
  q = 0
  while q < nMl
    mi = obsIndexOf(mlId(q))
    drop = 0
    if mi < 0 then
      drop = 1
    elseif mNeed = 0 or q >= mNeed then
      drop = 1
      discardResult = moveUnit(mlId(q), mHX, mHY)
    elseif obsHp(mi) <= MilPull * mHit then
      drop = 1
      mlOut(mlId(q) mod 512) = worldTick
      call stepAway(mlId(q), obsX(mi), obsY(mi), mTX, mTY)
      print "MIL out hp "; obsHp(mi)
    elseif distance(obsX(mi), obsY(mi), mHX, mHY) > MilR + 4 then
      drop = 1
      discardResult = moveUnit(mlId(q), mHX, mHY)
    elseif mlTg(q) <> mTg or obsIdle(mi) = 1 then
      discardResult = attackUnit(mlId(q), mTg)
      mlTg(q) = mTg
    end if
    if drop = 1 then
      mlFlag(mlId(q) mod 512) = 0
      nMl = nMl - 1
      mlId(q) = mlId(nMl)
      mlTg(q) = mlTg(nMl)
    else
      q = q + 1
    end if
  wend
  ' Recruit the nearest fit Peons up to the need.
  while nMl < mNeed and mTg <> 0
    bD = 9999
    bI = -1
    for i = ownBuildings to ownBuildings + ownUnits - 1
      if obsSub(i) = PeonKind and obsHp(i) > MilPull * mHit then
        pid = obsId(i)
        st = obsState(i)
        if mlFlag(pid mod 512) <> pid and pid <> scId and pid <> builderPeon and st <> 5 and st <> 12 and st <> 13 and st <> 14 and st <> 17 then
          if worldTick - mlOut(pid mod 512) > 20 * tickRate or mlOut(pid mod 512) = 0 then
            dq = distance(obsX(i), obsY(i), mTX, mTY)
            if dq < bD and distance(obsX(i), obsY(i), mHX, mHY) <= MilR + 4 then
              bD = dq
              bI = i
            end if
          end if
        end if
      end if
    next
    if bI < 0 then
      mNeed = nMl
    else
      mlId(nMl) = obsId(bI)
      mlTg(nMl) = mTg
      mlFlag(obsId(bI) mod 512) = obsId(bI)
      nMl = nMl + 1
      discardResult = attackUnit(obsId(bI), mTg)
    end if
  wend
end if
' ==== end part open_v10: militia

' ---------------------------------------------------------------- economy: workers
saving = 0
if resumed = 0 then
  saving = 1
end if
peonGoal = 12
if nHallDone >= 2 then
  peonGoal = 12 + 8 * (nHallDone - 1)
end if
if homeMode = 1 then
  peonGoal = HomePeonGoal + 8 * (nHallDone - 1)
end if
' ecoSafe: no rush defence and no threat at home (Eco* knobs act only then).
ecoSafe = 0
if rdOn <> 1 and homeThr = 0 and defendHome = 0 then
  ecoSafe = 1
end if
' EcoTeam (team games = 2+ enemy start halls at tick 1): 1 = no early 2nd
' hall there (EcoHall acts as 0), 2 = no Eco* knobs there at all.
if EcoTeam = 2 and nStart0 >= 2 then
  ecoSafe = 0
end if
ecoHallOk = ecoSafe
if TvHall >= 1 then
  call tvHallB()
  if tvHB = 1 then
    ecoHallOk = 0
  end if
end if
if EcoTeam = 1 and nStart0 >= 2 then
  ecoHallOk = 0
end if
if EcoCap > 0 and ecoSafe = 1 and minute >= EcoMin and homeMode = 1 then
  peonGoal = HomePeonGoal + 12 * (nHallDone - 1)
  if peonGoal > EcoCap then
    peonGoal = EcoCap
  end if
elseif peonGoal > 30 then
  peonGoal = 30
end if
if HallMore > 0 then
  call r2Goal()
end if
teOn = 0
if TeEco > 0 and nStart0 >= 2 and homeMode = 1 then
  teOn = 1
  if teChk = 0 and nAlly >= 2 then
    ' Middle seat: our start hall lies between two allied halls.
    teChk = 1
    teMid = 0
    for q = 0 to nAlly - 2
      for qm = q + 1 to nAlly - 1
        if (aX(q) - homeX) * (aX(qm) - homeX) + (aY(q) - homeY) * (aY(qm) - homeY) < 0 then
          teMid = 1
        end if
      next
    next
    print "TE mid "; teMid; " allies "; nAlly
  end if
  tePost = 1
  if (TeEco \ 256) mod 2 = 1 then
    tePost = 0
    if tdfOn = 0 and (tdfT0 > 0 or secs >= TeHallS2) then
      tePost = 1
    end if
  end if
  if (TeEco \ 2) mod 2 = 1 and tePost = 1 and (teMid = 0 or minute >= TdMin) then
    if nHallDone >= 2 then
      if peonGoal < TePeon2 then
        peonGoal = TePeon2
      end if
    elseif peonGoal < TePeon then
      peonGoal = TePeon
    end if
  end if
  if nHallDone >= 2 and teH2 = 0 then
    teH2 = 1
    print "TE hall2 done peons "; peonCount; " gold "; gNow; " wood "; wNow
  end if
end if
if TePeonMax > 0 and nStart0 >= 2 and homeMode = 1 and nHallDone < 2 and peonGoal > TePeonMax then
  peonGoal = TePeonMax
end if
if saving = 1 then
  ' Split workers so the gold and wood still needed arrive together
  ' (one worker brings ~2.4x more gold than wood per second).
  needG = 0
  needW = 0
  if curUnit >= 0 then
    needG = unitCostGold(curUnit)
    needW = unitCostWood(curUnit)
  end if
  if Opening = 3 and guardPaid = 0 then
    needG = needG + 500
    needW = needW + 150
  end if
  if rushState <= 2 then
    needG = needG + fwdCG
    needW = needW + fwdCW
  end if
  if needMill = 1 and millAny = 0 then
    needG = needG + 600
    needW = needW + 500
  end if
  gDef = needG - gNow
  if gDef < 0 then
    gDef = 0
  end if
  wDef = needW - wNow
  if wDef < 0 then
    wDef = 0
  end if
  wa = (wDef \ 10) * 12
  ga = (gDef \ 10) * 5
  workers = peonCount - rbAlive
  woodWant = workers \ 2
  if wa + ga > 0 then
    woodWant = (workers * wa + (wa + ga) \ 2) \ (wa + ga)
  end if
  if woodWant < 1 then
    woodWant = 1
  end if
  if woodWant > workers - 1 then
    woodWant = workers - 1
  end if
else
  woodWant = peonCount \ 2
  if wNow < 400 and gNow > 1000 then
    woodWant = (peonCount * 2) \ 3
  end if
  if wNow > 900 then
    woodWant = peonCount \ 4
  end if
  if wNow > 1600 then
    woodWant = 1
  end if
  if wNow > 1000 and gNow < 1000 then
    ' Plenty of wood but no gold (e.g. after a raid): everyone mines.
    woodWant = peonCount \ 5
  end if
  if wNow < reserveWood then
    woodWant = woodWant + 2
  end if
  if EcoWood > 0 and ecoSafe = 1 and wNow > EcoWood and wNow >= reserveWood + 300 then
    ' Banked wood: cutters go to gold (mines permitting).
    woodWant = peonCount \ 5
  end if
  if teOn = 1 and (TeEco \ 4) mod 2 = 1 and nHallDone >= 2 and wNow > TeWood and wNow >= reserveWood + 300 then
    woodWant = peonCount \ 5
  end if
  if EcoHall = 2 and ecoHallOk = 1 and nHall = 1 and minute >= EcoHallMin - 1 and wNow < 1200 then
    ' Wood for the 2nd hall (1200) ahead of time: it binds, not gold.
    woodWant = peonCount \ 2 + 2
  end if
  if teOn = 1 and (TeEco \ 64) mod 2 = 1 and nHallDone = 1 then
    if secs < TeOpS then
      ' TeEco 64: team-game opening, the start mine saturated (6) first,
      woodWant = peonCount - 6
      if woodWant < 1 then
        woodWant = 1
      end if
    elseif teGo = 1 and wNow < 1200 then
      ' then wood for the 2nd hall once it is wanted.
      woodWant = peonCount \ 2 + 2
    end if
  end if
end if
if OpenSplit >= 2 and nBarAll = 0 and secs < OsSecs then
  ' Fixed opening split: OpenSplit 2/3/4 = 3/4/2 cutters, everyone else mines.
  woodWant = 3
  if OpenSplit = 3 then
    woodWant = 4
  elseif OpenSplit = 4 then
    woodWant = 2
  end if
end if
' Opening contract: at least opWoodMin woodcutters while the opening asks for them.
if opWoodMin > woodWant then
  woodWant = opWoodMin
end if

unsatCalls = 0
if mainHall <> 0 then
  for i = ownBuildings to ownBuildings + ownUnits - 1
    if obsSub(i) = PeonKind and obsIdle(i) = 1 then
      pid = obsId(i)
      call checkRusher(pid)
      done = isR
      if mlFlag(pid mod 512) = pid then
        done = 1
      end if
      if done = 0 and OpenSplit >= 1 then
        if dgInfo(28360 + (pid mod 512)) = pid then
          if worldTick - dgInfo(27336 + (pid mod 512)) <= 24 then
            done = 1
          end if
        end if
      end if
      if done = 0 and obsCarrying(i) = 1 then
        depot = nearestDropOff(obsX(i), obsY(i), 0)
        if depot <> 0 then
          discardResult = deposit(pid, depot)
          done = 1
        end if
      end if
      if capLg(14) = 0 then
        if done = 0 and woodN >= woodWant and unsatCalls >= 3 then
          capLg(14) = 1
          print "CAP idle-worker mine searches used up (unsatCalls 3): worker sent to wood t "; worldTick
        end if
      end if
      if done = 0 and woodN >= woodWant and unsatCalls < 3 then
        unsatCalls = unsatCalls + 1
        mine = nearestUnsaturatedMine(MineRadius)
        if mine = 0 and EcoMine >= 1 and wNow > EmWood and emGold < EmMinGold then
          ' EcoMine: wood is banked and no near mine has room: a far one.
          unsatCalls = unsatCalls + 1
          mine = nearestUnsaturatedMine(EmFar)
        end if
        if mine <> 0 then
          discardResult = harvest(pid, mine, 0)
          if OpenSplit >= 1 then
            dgInfo(27336 + (pid mod 512)) = worldTick
            dgInfo(27848 + (pid mod 512)) = 1
            dgInfo(28360 + (pid mod 512)) = pid
          end if
          done = 1
          goldN = goldN + 1
        end if
      end if
      if done = 0 then
        tree = nearestTree(obsX(i), obsY(i))
        if tree >= 0 then
          discardResult = harvest(pid, tree, 1)
          if OpenSplit >= 1 then
            dgInfo(27336 + (pid mod 512)) = worldTick
            dgInfo(27848 + (pid mod 512)) = 2
            dgInfo(28360 + (pid mod 512)) = pid
          end if
          done = 1
          woodN = woodN + 1
        end if
      end if
    end if
  next
end if

' Rebalance wood/gold by moving one empty-handed worker (every 2 s while
' saving, 4 s after).
if worldTick >= nextRebalance and mainHall <> 0 then
  nextRebalance = worldTick + 4 * tickRate
  if saving = 1 then
    nextRebalance = worldTick + 2 * tickRate
  end if
  if teOn = 1 and (TeEco \ 4) mod 2 = 1 and nHallDone >= 2 then
    nextRebalance = worldTick + tickRate \ 2
  end if
  ecoWd = 1000
  if EcoWood > 0 and ecoSafe = 1 then
    ecoWd = EcoWood
  end if
  if woodN > woodWant + 1 or (woodN > woodWant and (saving = 1 or wNow > ecoWd)) then
    for i = ownBuildings to ownBuildings + ownUnits - 1
      if obsSub(i) = PeonKind and obsState(i) = 8 and obsCarrying(i) = 0 then
        call checkRusher(obsId(i))
        if isR = 0 then
          mine = nearestUnsaturatedMine(MineRadius)
          if mine = 0 and EcoMine >= 1 and wNow > EmWood and emGold < EmMinGold then
            mine = nearestUnsaturatedMine(EmFar)
          end if
          if mine <> 0 then
            discardResult = harvest(obsId(i), mine, 0)
            if OpenSplit >= 1 then
              dgInfo(27336 + (obsId(i) mod 512)) = worldTick
              dgInfo(27848 + (obsId(i) mod 512)) = 1
              dgInfo(28360 + (obsId(i) mod 512)) = obsId(i)
            end if
          end if
          exit for
        end if
      end if
    next
  elseif (woodN + 1 < woodWant and goldN > 4) or (saving = 1 and woodN < woodWant and goldN > 1) then
    for i = ownBuildings to ownBuildings + ownUnits - 1
      if obsSub(i) = PeonKind and obsState(i) = 4 and obsCarrying(i) = 0 then
        call checkRusher(obsId(i))
        if isR = 0 then
          tree = nearestTree(obsX(i), obsY(i))
          if tree >= 0 then
            discardResult = harvest(obsId(i), tree, 1)
            if OpenSplit >= 1 then
              dgInfo(27336 + (obsId(i) mod 512)) = worldTick
              dgInfo(27848 + (obsId(i) mod 512)) = 2
              dgInfo(28360 + (obsId(i) mod 512)) = obsId(i)
            end if
          end if
          exit for
        end if
      end if
    next
  end if
end if

'@slot build

' ---------------------------------------------------------------- economy: buildings
call r2Bar()
wanted = -1
expand = 0
reserveGold = 0
reserveWood = 0
prodSlots = nBar + nHallDone
if fwdBar <> 0 and Opening <> 3 then
  prodSlots = prodSlots + 1
end if
if fb2 <> 0 then
  prodSlots = prodSlots + 1
end if
teGo = 0
if teOn = 1 and TeEco mod 2 = 1 and nHall = 1 and nBarAll >= 1 and secs >= TeHallS and (teMid = 0 or TeMidToo = 1) and homeThr < 3 then
  if (TeEco \ 256) mod 2 = 1 then
    ' TeEco 256: after the opening fight: never while a TD alert is on,
    ' and before TeHallS2 only once an alert has come and gone.
    if tdfOn = 0 and (tdfT0 > 0 or secs >= TeHallS2) then
      teGo = 1
    end if
  elseif tdfOn = 0 or tdfOwn = 0 then
    teGo = 1
  end if
  if teGo = 1 and teW = 0 then
    teW = 1
    print "TE hall wanted g "; gNow; " w "; wNow; " peons "; peonCount
  end if
end if
rushFailed = 0
if rushState = 9 then
  rushFailed = 1
end if
b2Ok = 1
if Bar2S > 0 and secs < Bar2S then
  b2Ok = 0
elseif Bar2S < 0 and nStart0 >= 2 and secs < 0 - Bar2S then
  b2Ok = 0
end if
if nHall = 0 then
  ' No Town Hall at all: 15 s to place one or we are eliminated.
  wanted = HallKind
  expand = 2
elseif teGo = 1 and (((TeEco \ 16) mod 2 = 1 and busySites = 0) or ((TeEco \ 256) mod 2 = 1 and busySites <= 1)) then
  ' TeEco 16: the team-game 2nd hall ahead of Farms and the Lumber Mill
  ' too (it brings 10 food); 256: likewise once the opening fight is over.
  wanted = HallKind
  expand = 1
elseif FarmFirst = 1 and homeMode = 1 and nBarAll >= 1 and busySites <= 1 and foodFree <= 1 + prodSlots and foodCap < FoodMax and (foodCap - 10 * nHallDone) \ 4 >= nFarm then
  ' Anti-rush: a Farm ahead of the Mill (and next to one other building),
  ' so the first Barracks never stands idle on food.
  wanted = FarmKind
elseif needMill = 1 and millAny = 0 and (rdOn <> 1 or opMillOk = 1) and peonsQueued >= PeonsBeforeSave and (rushFailed = 0 or homeMode = 1) and (MillWait = 0 or homeSold >= HomeSoldiers or (swState = 2 and Probe = 0) or (opMillOk = 1 and nBarAll >= 1)) and (Opening <> 2 or rushState >= 3) then
  ' Archers need a completed Lumber Mill anywhere (Opening 2: only once
  ' the forward Barracks is paid).
  wanted = MillKind
elseif saving = 1 then
  ' Rush opening: only the farm the archers need.
  if rushState >= 3 and foodFree <= 1 and foodCap < FoodMax and busySites = 0 then
    wanted = FarmKind
  end if
elseif busySites = 0 or (busySites = 1 and gNow >= 1600 and wNow >= 600) then
  homeBarOk = 0
  if archersTrained >= 4 or rushFailed = 1 then
    homeBarOk = 1
  end if
  if Opening = 3 and (secs >= TowerHomeBar or homeThr > 0) then
    homeBarOk = 1
  end if
  smithGo = 0
  if minute >= SmithMin or nEtLive > 0 then
    smithGo = 1
  end if
  if SmithArch > 0 and nArch >= SmithArch then
    smithGo = 1
  end if
  if LateCat > 0 and minute >= LateMin and gNow >= LateGold then
    smithGo = 1
  end if
  if homeMode = 1 then
    if FarmFirst = 2 and nFarm = 0 and nBarAll = 0 and peonCount >= HomeBarPeons then
      wanted = FarmKind
    elseif teGo = 1 then
      ' TeEco 1: the team-game 2nd hall ahead of Barracks #2.
      wanted = HallKind
      expand = 1
    elseif nBarAll < HomeBarracks and peonCount >= HomeBarPeons and (nBarAll = 0 or MillWait = 0 or swState = 2 or homeSold >= HomeSoldiers or (RushDef = 2 and rdOn = 1)) and (nBarAll = 0 or b2Ok = 1) then
      wanted = BarracksKind
    elseif EcoHall >= 1 and ecoHallOk = 1 and nHall = 1 and nBarAll >= 1 and minute >= EcoHallMin and foodFree >= 1 then
      ' Economy: the 2nd hall (more mines) ahead of tech and Farms.
      wanted = HallKind
      expand = 1
    elseif EcoHall >= 1 and EcoHall3 > 0 and ecoHallOk = 1 and nHall = 2 and nHallDone = 2 and minute >= EcoHall3 and foodFree >= 1 then
      wanted = HallKind
      expand = 1
    elseif emWant = 1 then
      ' EcoMine: our mines are running out; next hall at the best free mine.
      wanted = HallKind
      expand = 1
    elseif CatOn = 1 and smithAny = 0 and smithGo = 1 and nArch >= 6 and foodFree >= 2 and busySites <= 1 then
      ' Catapult tech ahead of Farms (and a second hall) while some food is
      ' spare, once a tower is known (or from SmithMin).
      wanted = BlacksmithKind
    elseif Healers >= 1 and churchAny = 0 and minute >= HealMin and millDone = 1 and nArch >= HealArch and foodFree >= 2 and busySites <= 1 and (gNow >= HealBank or HealRsv = 1) then
      ' Healers ahead of Farms too (wanting it reserves its cost).
      wanted = ChurchKind
    elseif Mages >= 1 and churchAny = 0 and minute >= LateMin and gNow >= LateGold and busySites <= 1 then
      ' Mages: a Church from banked gold only.
      wanted = ChurchKind
    elseif foodFree <= 1 + prodSlots and foodCap < FoodMax and (foodCap - 10 * nHallDone) \ 4 >= nFarm then
      wanted = FarmKind
    elseif nHall = 1 and minute >= 5 and foodFree >= 1 and tvHB = 0 then
      wanted = HallKind
      expand = 1
    elseif CatOn = 1 and smithAny = 0 and smithGo = 1 and nArch >= 6 and busySites <= 1 then
      ' No gold check: wanting it reserves its cost, so archers wait.
      wanted = BlacksmithKind
    elseif ExtraBar > nBarAll and nBarAll >= HomeBarracks and gNow >= 1500 and wNow >= 600 and busySites = 0 and r2BarOk = 1 then
      ' Banked gold: another Barracks (up to ExtraBar).
      wanted = BarracksKind
    elseif EcoBar = 1 and ecoSafe = 1 and ExtraBar > nBarAll and nBarAll >= HomeBarracks and minute >= EcoMin and gNow >= 800 and wNow >= 700 and foodFree >= 2 and busySites <= 1 and r2BarOk = 1 then
      ' Gold left over while every Barracks trains: one more.
      wanted = BarracksKind
    end if
  elseif nBarAll = 0 and homeBarOk = 1 and peonCount >= 7 then
    wanted = BarracksKind
  elseif nHall = 1 and minute >= 5 and nBarAll >= 1 and foodFree >= 1 then
    ' Insurance hall (L2: one hall -> 49% eliminated, two -> 24%).
    wanted = HallKind
    expand = 1
  elseif foodFree <= 1 + prodSlots and foodCap < FoodMax and (foodCap - 10 * nHallDone) \ 4 >= nFarm then
    wanted = FarmKind
  elseif nHall = 1 and homeThr >= 3 and hHp(0) < 1500 and gNow >= 2000 and wNow >= 1200 then
    wanted = HallKind
    expand = 1
  elseif nBarAll = 1 and armyStr >= 4 and minute >= 6 then
    wanted = BarracksKind
  elseif smithAny = 0 and nBarAll >= 1 and minute >= 6 then
    wanted = BlacksmithKind
  elseif nBarAll < 3 and nHallDone >= 2 and gNow >= 1400 then
    wanted = BarracksKind
  elseif stablesAny = 0 and smithAny = 1 and minute >= 8 then
    wanted = StablesKind
  elseif nHall = 2 and minute >= 9 and gNow >= 2200 then
    wanted = HallKind
    expand = 1
  elseif nHall = 3 and minute >= 13 and gNow >= 2600 then
    wanted = HallKind
    expand = 1
  elseif nBarAll < 4 and nHallDone >= 2 and gNow >= 2500 and minute >= 10 then
    wanted = BarracksKind
  end if
end if
' Opening contract: opFarm 1 = a food-capped first Farm goes ahead of the Barracks while the
' opening's reserve (opResW) holds the Barracks' wood back.
if opFarm = 1 and homeMode = 1 and nFarm = 0 and foodFree <= 0 and busySites = 0 and nHall >= 1 then
  if wanted = BarracksKind and wNow < buildCostWood(BarracksKind) + opResW and btId = 0 and homeThr = 0 then
    wanted = FarmKind
  end if
end if
if SmithEarly >= 1 then
  call rfSmith()
end if
' Opening contract: while an opening runs it owns the first Barracks; opHold 1 = no
' tech, towers or extra Barracks (Farms and halls only), 2 = rush defence (Farms only).
if opOn = 1 and wanted >= 0 and expand <> 2 then
  if wanted = BarracksKind or (opHold >= 1 and wanted <> FarmKind and wanted <> HallKind) or (opHold >= 2 and wanted = HallKind) then
    wanted = -1
  end if
end if
if wanted >= 0 then
  reserveGold = buildCostGold(wanted)
  reserveWood = buildCostWood(wanted)
end if
' Opening contract: the opening's next costs (opResG/W) are held back too.
reserveGold = reserveGold + opResG
reserveWood = reserveWood + opResW
if teOn = 1 and (TeEco \ 128) mod 2 = 1 and wanted = HallKind and expand = 1 and wNow < reserveWood then
  ' TeEco 128: while wood binds the 2nd hall, hold back gold only in step
  ' with the wood banked (units keep training meanwhile).
  reserveGold = (reserveGold * wNow) \ reserveWood
end if
if teOn = 1 and (TeEco \ 32) mod 2 = 1 and worldTick mod 48 = 7 and nHallDone < 2 then
  print "TES want "; wanted; " go "; teGo; " busy "; busySites; " g "; gNow; " w "; wNow; " ff "; foodFree; " sav "; saving; " rd "; rdOn; " thr "; homeThr
end if

' Gold lanes: for each own completed hall, the box spanning the hall and
' its nearest mine (within 12), padded 1 tile. trySite skips them.
nLane = 0
if KeepGoldLane = 1 then
  for q = 0 to nHall - 1
    if hDone(q) = 1 and nLane < 10 then
      lbD = 99
      lbM = -1
      for qm = 0 to nMine - 1
        dm = distance(mnX(qm) + 1, mnY(qm) + 1, hX(q) + 2, hY(q) + 1)
        if dm < lbD then
          lbD = dm
          lbM = qm
        end if
      next
      if lbM >= 0 and lbD <= 12 then
        ' Inner edges: from the hall's side facing the mine to the mine's.
        lnX0(nLane) = hX(q)
        lnX1(nLane) = hX(q) + 3
        if mnX(lbM) < lnX0(nLane) then
          lnX0(nLane) = mnX(lbM)
        end if
        if mnX(lbM) + 2 > lnX1(nLane) then
          lnX1(nLane) = mnX(lbM) + 2
        end if
        lnY0(nLane) = hY(q)
        lnY1(nLane) = hY(q) + 2
        if mnY(lbM) < lnY0(nLane) then
          lnY0(nLane) = mnY(lbM)
        end if
        if mnY(lbM) + 2 > lnY1(nLane) then
          lnY1(nLane) = mnY(lbM) + 2
        end if
        lnX0(nLane) = lnX0(nLane) - 1
        lnY0(nLane) = lnY0(nLane) - 1
        lnX1(nLane) = lnX1(nLane) + 1
        lnY1(nLane) = lnY1(nLane) + 1
        nLane = nLane + 1
      end if
    end if
  next
end if

placed = 0
spent = 0
flB = 0
if wanted >= 0 then
  call flKindPending(wanted)
end if
if builderPeon <> 0 and stalledSite >= 0 and worldTick >= nextBuilderRetry then
  nextBuilderRetry = worldTick + 2 * tickRate
  discardResult = build(builderPeon, obsSub(stalledSite), obsX(stalledSite), obsY(stalledSite))
  placed = 1
elseif builderPeon <> 0 and wanted >= 0 and flB = 0 and gNow >= reserveGold and wNow >= reserveWood and worldTick >= nextPlaceTry then
  nextPlaceTry = worldTick + tickRate \ 2
  if wanted = HallKind then
    ' Expansion: nearest live mine on our side not next to a hall.
    bestMine = -1
    bestD = 9999
    emPick = 0
    if emWant = 1 and expand = 1 then
      ' EcoMine picked it (free, nearest to our halls).
      bestMine = emBest
      emPick = 1
    end if
    for q = 0 to nMine - 1
      mi = -1
      if emPick = 0 then
        mi = obsIndexOf(mnId(q))
      end if
      if mi >= 0 then
        if obsResource(mi) > 2000 then
          dm = distance(mnX(q), mnY(q), mainX, mainY)
          if expand = 2 then
            dm = distance(mnX(q), mnY(q), homeX, homeY)
          end if
          okm = 1
          for h = 0 to nHall - 1
            if distance(mnX(q), mnY(q), hX(h), hY(h)) <= 9 then
              okm = 0
            end if
          next
          if side * (mnX(q) - mapSize \ 2) > 0 then
            okm = 0
          end if
          if okm = 1 and nHall = 1 and homeThrHall = 0 and homeThr > 0 then
            if distance(mnX(q), mnY(q), homeThrX, homeThrY) < 20 then
              okm = 0
            end if
          end if
          if okm = 1 and TvHall >= 1 then
            call tvPath(mnX(q) + 1, mnY(q) + 1)
            if tvP = 1 then
              okm = 0
            end if
          end if
          if okm = 1 and dm < bestD and dm >= 6 then
            bestD = dm
            bestMine = q
          end if
        end if
      end if
    next
    if bestMine >= 0 then
      call ringPlace(mnX(bestMine), mnY(bestMine), 3, 3, 4, 8)
    end if
    if emWant = 1 and expand = 1 then
      if placed <> 0 then
        emBld = builderPeon
        emBldT = worldTick
        print "ECO hall placed "; placedX; " "; placedY; " gold left "; emGold
      else
        ' No legal spot next to that mine: skip it for 60 s.
        dgInfo(16640 + bestMine) = worldTick + 60 * tickRate
        emNext = 0
      end if
    elseif placed = 0 then
      call ringPlace(mainX, mainY, 4, 3, 2, 12)
    end if
  else
    if wanted = MillKind and MillNearWood = 1 then
      ' Forest edge nearest the hall: the tree nearest the hall's centre.
      ' Where the woodcutters are working (their centroid), else the hall.
      wcx = mainX + 2
      wcy = mainY + 1
      if nWp > 0 then
        wcx = 0
        wcy = 0
        for qw = 0 to nWp - 1
          wcx = wcx + obsX(wpI(qw))
          wcy = wcy + obsY(wpI(qw))
        next
        wcx = wcx \ nWp
        wcy = wcy \ nWp
      end if
      tr = nearestTree(wcx, wcy)
      if tr >= 0 then
        trX = tr mod mapSize
        trY = tr \ mapSize
        if distance(trX, trY, mainX + 2, mainY + 1) <= 16 then
          ' Build it with the woodcutter nearest that forest edge (no
          ' walk from the hall; MillByCutter 0 keeps the usual builder).
          if MillByCutter = 1 then
            wbD = 9999
            for qw = 0 to nWp - 1
              wi = wpI(qw)
              dw = distance(obsX(wi), obsY(wi), trX, trY)
              ' Not one mid-chop (state 9): it would lose the chop.
              if obsState(wi) <> 9 and dw < wbD and (RaEmpty = 0 or obsCarrying(wi) = 0) then
                wbD = dw
                builderPeon = obsId(wi)
              end if
            next
          end if
          call ringPlace(trX, trY, 1, 1, 1, 5)
        end if
      end if
    end if
    if placed = 0 then
      call ringPlace(mainX, mainY, 4, 3, 1, 13)
    end if
  end if
  spent = placed
  if placed <> 0 then
    call flAdd(2, builderPeon, wanted, buildCostGold(wanted), buildCostWood(wanted), placedX * 1000 + placedY, 0)
  end if
  if placed <> 0 and wanted = MillKind then
    print "RUSH mill placed gold "; gNow; " wood "; wNow
  end if
end if

' ---------------------------------------------------------------- production
' Reserve the forward building until its plan is paid.
if rushState <= 2 and rushFailed = 0 and secs < 240 then
  if peonsQueued >= PeonsBeforeSave then
    reserveGold = reserveGold + fwdCG
    reserveWood = reserveWood + fwdCW
  end if
end if
' Tower rush: hold the Guard upgrade's cost until it is paid.
if Opening = 3 and guardPaid = 0 and rushState >= 2 and rushState <= 4 then
  reserveGold = reserveGold + 500
  reserveWood = reserveWood + 150
end if
teKeep = 0
if teGo = 1 and (TeEco \ 256) mod 2 = 1 and wanted = HallKind and homeThr < 3 then
  ' TeEco 256: a small home threat doesn't release the hall's gold.
  teKeep = 1
end if
if homeThr > 0 and resumed = 1 and teKeep = 0 then
  reserveGold = 0
  reserveWood = 0
end if
' FarmFirst: the Farm keeps its reservation only while nothing can train.
if wanted = FarmKind and resumed = 1 and (FarmFirst = 0 or (nBar > 0 and foodFree > 0)) then
  reserveGold = 0
  reserveWood = 0
end if
if wanted = HallKind and expand = 1 and nHall >= 2 and emWant = 0 then
  reserveGold = reserveGold \ 2
end if
if reserveGold < opResG then
  reserveGold = opResG
end if
if reserveWood < opResW then
  reserveWood = opResW
end if
spendGold = gNow - reserveGold
' Healers: hold a Cleric's gold back from the Barracks while one is due.
hlRsv = 0
if Healers >= 1 and myChurch <> 0 then
  if researchLevel(FleshBindRes) > 0 then
    hlWant = nArch \ HealPer
    if hlWant > HealMax then
      hlWant = HealMax
    end if
    call flBusy(myChurch)
    if nCler < hlWant and trainingCount(myChurch) = 0 and flB = 0 and (gNow >= HealBank or HealRsv = 1) then
      ' Clerics go ahead of the Barracks and building reservations.
      if foodFree >= 1 and gNow >= unitCostGold(ClericKind) and canTrain(myChurch, ClericKind) <> 0 then
        discardResult = train(myChurch, ClericKind)
        call flAdd(1, myChurch, ClericKind, unitCostGold(ClericKind), 0, 0, 7)
        spendGold = spendGold - unitCostGold(ClericKind)
        print "HEAL cleric "; nCler + 1; " archers "; nArch
      else
        hlRsv = unitCostGold(ClericKind)
        spendGold = spendGold - hlRsv
      end if
    end if
  end if
end if
' HealRsv: hold Flesh Bind's gold back from the Barracks until it is started.
if HealRsv = 1 and Healers >= 1 and myChurch <> 0 then
  if researchLevel(FleshBindRes) = 0 and researchTicks(myChurch) = 0 then
    spendGold = spendGold - 750
  end if
end if
spendWood = wNow - reserveWood

' Rush units from the forward Barracks come first.
if fwdBar <> 0 and rushState = 4 and Opening <> 3 and (millDone = 1 or curUnit = SoldierKind) then
  call flBusy(fwdBar)
  if trainingCount(fwdBar) = 0 and flB = 0 and nArch < ArcherCap and foodFree >= 1 then
    if spendGold >= unitCostGold(curUnit) and spendWood >= unitCostWood(curUnit) then
      discardResult = train(fwdBar, curUnit)
      archersTrained = archersTrained + 1
      ftag = 2
      if curUnit = SoldierKind then
        soldiersTrained = soldiersTrained + 1
        ftag = 6
      end if
      call flAdd(1, fwdBar, curUnit, unitCostGold(curUnit), unitCostWood(curUnit), 0, ftag)
      spendGold = spendGold - unitCostGold(curUnit)
      spendWood = spendWood - unitCostWood(curUnit)
      if archersTrained = 1 then
        print "RUSH first unit queued "; curUnit
      end if
    end if
  end if
  if trainingCount(fwdBar) = 0 and nArch < ArcherCap and saving = 1 then
    ' Hold gold for the next rush unit while the rush is starting.
    spendGold = spendGold - unitCostGold(curUnit)
  end if
  if fb2 <> 0 and fb2Done = 1 then
    call flBusy(fb2)
    if trainingCount(fb2) = 0 and flB = 0 and nArch < ArcherCap and foodFree >= 2 then
      if spendGold >= unitCostGold(curUnit) and spendWood >= unitCostWood(curUnit) then
        discardResult = train(fb2, curUnit)
        archersTrained = archersTrained + 1
        call flAdd(1, fb2, curUnit, unitCostGold(curUnit), unitCostWood(curUnit), 0, 2)
        spendGold = spendGold - unitCostGold(curUnit)
        spendWood = spendWood - unitCostWood(curUnit)
      end if
    end if
  end if
end if

' Workers: PeonsBeforeSave at the start, the rest after the rush lands.
peonAllow = peonGoal
if resumed = 0 then
  peonAllow = 5 + PeonsBeforeSave
end if
'@slot peons
' ==== part open_v10: peons
if rdOn = 1 and peonAllow > RdPeons then
  peonAllow = RdPeons
end if
' ==== end part open_v10: peons
' Opening contract: Peon cap.
if opPeonCap > 0 and peonAllow > opPeonCap then
  peonAllow = opPeonCap
end if
' Soldier wave (Probe): workers wait at RdPeons until the wave has left.
if Probe = 1 and pbState = 0 and homeMode = 1 and peonAllow > RdPeons then
  peonAllow = RdPeons
end if
if peonCount < peonAllow and foodFree >= 1 then
  for q = 0 to nHall - 1
    call flBusy(hId(q))
    if hDone(q) = 1 and peonCount < peonAllow and flB = 0 then
      if trainingCount(hId(q)) = 0 and (spendGold >= 400 or (peonsQueued < PeonsBeforeSave and gNow >= 400)) then
        if canTrain(hId(q), PeonKind) <> 0 then
          discardResult = train(hId(q), PeonKind)
          peonCount = peonCount + 1
          peonsQueued = peonsQueued + 1
          call flAdd(1, hId(q), PeonKind, unitCostGold(PeonKind), unitCostWood(PeonKind), 0, 3)
          spendGold = spendGold - 400
        end if
      end if
    end if
  next
end if

' Healers: Flesh Bind at the Church, then Clerics (one per HealPer archers).
if Healers >= 1 and myChurch <> 0 then
  call flBusy(myChurch)
  if Healers = 2 and researchLevel(FleshBindRes) > 0 and researchLevel(4) = 0 and nCler >= 2 then
    if researchTicks(myChurch) = 0 and trainingCount(myChurch) = 0 and flB = 0 and canResearch(myChurch, 4) <> 0 and gNow >= 750 then
      discardResult = research(myChurch, 4)
      call flAdd(3, myChurch, 4, 750, 0, 0, 0)
      spendGold = spendGold - 750
      print "HEAL raise dead started"
    end if
  end if
  if researchLevel(FleshBindRes) = 0 then
    if researchTicks(myChurch) = 0 and flB = 0 and canResearch(myChurch, FleshBindRes) <> 0 then
      discardResult = research(myChurch, FleshBindRes)
      call flAdd(3, myChurch, FleshBindRes, 750, 0, 0, 0)
      spendGold = spendGold - 750
      print "HEAL flesh bind started"
    end if
  else
    ' (Clerics are trained before the Barracks, above.)
  end if
end if

' Mages: one Mage first (its mana regenerates during the research), Daemon
' research once 8,000 + LateGold / 2 is banked, then more Mages (up to
' Mages), each only from banked gold (LateGold left over).
if Mages >= 1 and myChurch <> 0 and minute >= LateMin then
  call flBusy(myChurch)
  if researchTicks(myChurch) = 0 and trainingCount(myChurch) = 0 and flB = 0 then
    if researchLevel(9) = 0 and nMage >= 1 and gNow >= 8000 + LateGold \ 2 and canResearch(myChurch, 9) <> 0 then
      discardResult = research(myChurch, 9)
      call flAdd(3, myChurch, 9, 8000, 0, 0, 0)
      spendGold = spendGold - 8000
      print "MAGE daemon research"
    elseif nMage < Mages and (nMage = 0 or researchLevel(9) > 0) and gNow >= 1500 + LateGold and foodFree >= 1 and canTrain(myChurch, 3) <> 0 then
      discardResult = train(myChurch, 3)
      call flAdd(1, myChurch, 3, 1500, 0, 0, 0)
      spendGold = spendGold - 1500
      print "MAGE train "; nMage + 1
    end if
  end if
end if

' Opening 5: Keenflight Arrows first (gold reserved for it). TeEco 8: not
' while the team-game 2nd hall is wanted and unplaced.
teHold = 0
if teOn = 1 and (TeEco \ 8) mod 2 = 1 and teGo = 1 then
  teHold = 1
end if
' KeenArch N: no Keenflight until we own N archers (N < 0: only in team
' games, i.e. 2+ enemy start halls); wave 1 then doesn't wait for it.
if KeenArch > 0 and keenStarted = 0 and nArch < KeenArch then
  teHold = 1
elseif KeenArch < 0 and keenStarted = 0 and nStart0 >= 2 and nArch < 0 - KeenArch then
  teHold = 1
end if
if Opening = 5 and myMill <> 0 and teHold = 0 then
  call flBusy(myMill)
  if researchTicks(myMill) = 0 and researchLevel(0) < KeenLevel and flB = 0 then
    if canResearch(myMill, 0) <> 0 then
      discardResult = research(myMill, 0)
      keenStarted = keenStarted + 1
      call flAdd(3, myMill, 0, 750 * keenStarted, 0, 0, 5)
      spendGold = spendGold - 750 * keenStarted
      print "RUSH keenflight started level "; keenStarted
    else
      spendGold = spendGold - 750 * (researchLevel(0) + 1)
    end if
  end if
end if

' Home troops: soldiers, knights once the tech is up and food is tight.
'@slot train
catNeed = 0
if CatOn = 1 and mySmith <> 0 and millDone = 1 and nCat < CatMax and (nEtLive > 0 or nCat < CatPre) then
  catNeed = 1
elseif SgCatPro = 1 and CatOn = 1 and mySmith <> 0 and millDone = 1 and nCat < CatMax and nEt >= 2 then
  ' Towers get rebuilt where they stood: keep catapults while 2+ were seen.
  catNeed = 1
elseif LateCat > nCat and CatOn = 1 and mySmith <> 0 and millDone = 1 and minute >= LateMin and gNow >= LateGold then
  catNeed = 1
end if
knightsOk = 0
if myStables <> 0 and mySmith <> 0 then
  knightsOk = 1
end if
call r2Sol()
for q = 0 to nBar - 1
  b = barId(q)
  call flBusy(b)
  if trainingCount(b) = 0 and flB = 0 and opOn = 0 then
    kind = SoldierKind
    if knightsOk = 1 and (foodUsed >= 36 or spendGold >= 1700) then
      kind = KnightKind
    end if
    if homeMode = 1 then
      kind = -1
      if rdOn = 1 then
        kind = SoldierKind
      elseif ReScout = 1 and swState = 2 and nSolA < 2 and minute >= 2 and (Probe = 0 or pbState >= 4) and homeThr = 0 and rsBusy = 0 and worldTick - rsTrainT > EsPeriod * tickRate then
        ' One scout Soldier per EsPeriod at most, never while under attack.
        kind = SoldierKind
        rsTrainT = worldTick
      elseif homeSold < HomeSoldiers and r2SolOk = 1 and (swState <> 2 or aSw = 1 or pxId <> 0 or (Probe = 1 and pbState = 0)) then
        kind = SoldierKind
      elseif catNeed = 1 and worldTick - catT > CatGap * tickRate then
        kind = CatapultKind
      elseif millDone = 1 and nArch < HomeArcherCap and (catNeed = 0 or spendGold >= 1350 or worldTick - catT <= CatGap * tickRate) then
        kind = ArcherKind
      elseif millDone = 0 and homeThr > 0 then
        kind = SoldierKind
      end if
    end if
    if kind >= 0 then
      if unitCostGold(kind) <= spendGold and unitCostWood(kind) <= spendWood then
        if canTrain(b, kind) <> 0 then
          discardResult = train(b, kind)
          spendGold = spendGold - unitCostGold(kind)
          spendWood = spendWood - unitCostWood(kind)
          ftag = 0
          if kind = ArcherKind then
            ftag = 2
          elseif kind = CatapultKind then
            ftag = 4
          elseif homeMode = 1 then
            ftag = 1
          end if
          call flAdd(1, b, kind, unitCostGold(kind), unitCostWood(kind), 0, ftag)
          if kind = ArcherKind then
            archersTrained = archersTrained + 1
            if archersTrained = 1 then
              print "RUSH first unit queued 2"
            end if
          elseif kind = CatapultKind then
            catT = worldTick
            print "RUSH catapult queued "; nCat + 1
          elseif homeMode = 1 then
            homeSold = homeSold + 1
            print "RUSH home soldier "; homeSold
          end if
        end if
      end if
    end if
  end if
next

' Research: archer arrows first, then weapons/armour at the smith.
if myMill <> 0 and spendGold >= 900 and nArchers >= 4 and (KeenArch = 0 or teHold = 0) then
  call flBusy(myMill)
  if researchTicks(myMill) = 0 and flB = 0 and canResearch(myMill, 0) <> 0 then
    discardResult = research(myMill, 0)
    call flAdd(3, myMill, 0, 750, 0, 0, 0)
    spendGold = spendGold - 750
  end if
end if
if mySmith <> 0 and spendGold >= 900 and armyStr >= 6 then
  call flBusy(mySmith)
  if researchTicks(mySmith) = 0 and flB = 0 then
    rk = 1
    if researchLevel(1) > researchLevel(2) then
      rk = 2
    end if
    if canResearch(mySmith, rk) <> 0 then
      discardResult = research(mySmith, rk)
      call flAdd(3, mySmith, rk, 0, 0, 0, 0)
    elseif canResearch(mySmith, 3 - rk) <> 0 then
      discardResult = research(mySmith, 3 - rk)
      call flAdd(3, mySmith, 3 - rk, 0, 0, 0, 0)
    end if
  end if
end if
if myStables <> 0 and spendGold >= 1500 and researchLevel(1) >= 1 then
  call flBusy(myStables)
  if researchTicks(myStables) = 0 and flB = 0 and canResearch(myStables, 3) <> 0 then
    discardResult = research(myStables, 3)
    call flAdd(3, myStables, 3, 0, 0, 0, 0)
  end if
end if

' ---------------------------------------------------------------- archers (rush group)
' Objective: the rush target while it stands, else the nearest remembered
' live enemy hall to the forward Barracks (or to our hall).
if worldTick mod 24 = 3 then
  tgtLive = 0
  for q = 0 to nEh - 1
    if ehAlive(q) = 1 and distance(ehX(q) + 2, ehY(q) + 1, rTX, rTY) <= 3 then
      tgtLive = 1
    end if
  next
  if tgtLive = 0 then
    bestD = 99999
    ox = fwdX
    oy = fwdY
    if rushFailed = 1 then
      ox = mainX
      oy = mainY
    end if
    for q = 0 to nEh - 1
      if ehAlive(q) = 1 then
        dm = distance(ehX(q) + 2, ehY(q) + 1, ox, oy)
        if dm < bestD then
          bestD = dm
          rTX = ehX(q) + 2
          rTY = ehY(q) + 1
        end if
      end if
    next
    if bestD < 99999 then
      print "RUSH retarget "; rTX; " "; rTY
    elseif Hunt >= 1 then
      ' Hunt: no live enemy hall known. Gold mines unseen for 90 s (by us or
      ' an ally) are where a hidden hall can be; go to the one nearest the
      ' archers, the next once it has been seen.
      for q = 0 to nMine - 1
        if tileVisible(mnX(q), mnY(q)) <> 0 then
          mnVisit(q) = worldTick
        end if
      next
      lx = ox
      ly = oy
      if nArch > 0 then
        lx = 0
        ly = 0
        for q = 0 to nArch - 1
          lx = lx + obsX(acI(q))
          ly = ly + obsY(acI(q))
        next
        lx = lx \ nArch
        ly = ly \ nArch
      end if
      ld = -1
      for q = 0 to nMine - 1
        if worldTick - mnVisit(q) > 90 * tickRate or mnVisit(q) = 0 then
          dm = distance(mnX(q), mnY(q), lx, ly)
          if dm < bestD then
            bestD = dm
            ld = q
          end if
        end if
      next
      ' Hunt 2: also the centres of an 8 x 8 grid (a hall need not stand at a
      ' mine); seen ticks in dgInfo(17792 + cell); a point targeted for 60 s
      ' without being seen (unreachable) counts as seen.
      if Hunt = 2 then
        cx2 = (mapSize + 7) \ 8
        for q = 0 to 63
          lx2 = (q mod 8) * cx2 + cx2 \ 2
          ly2 = (q \ 8) * cx2 + cx2 \ 2
          if tileVisible(lx2, ly2) <> 0 then
            dgInfo(17792 + q) = worldTick
          end if
          if worldTick - dgInfo(17792 + q) > 90 * tickRate or dgInfo(17792 + q) = 0 then
            dm = distance(lx2, ly2, lx, ly)
            if dm < bestD then
              bestD = dm
              ld = 100 + q
            end if
          end if
        next
        if ld = huQ and worldTick - huT > 60 * tickRate then
          if ld >= 100 then
            dgInfo(17692 + ld) = worldTick
          elseif ld >= 0 then
            mnVisit(ld) = worldTick
          end if
        elseif ld <> huQ then
          huQ = ld
          huT = worldTick
        end if
      end if
      if ld >= 100 then
        lx2 = ((ld - 100) mod 8) * cx2 + cx2 \ 2
        ly2 = ((ld - 100) \ 8) * cx2 + cx2 \ 2
        if distance(rTX, rTY, lx2, ly2) > 2 then
          print "RUSH hunt "; lx2; " "; ly2
        end if
        rTX = lx2
        rTY = ly2
      elseif ld >= 0 then
        if distance(rTX, rTY, mnX(ld) + 1, mnY(ld) + 1) > 2 then
          print "RUSH hunt "; mnX(ld) + 1; " "; mnY(ld) + 1
        end if
        rTX = mnX(ld) + 1
        rTY = mnY(ld) + 1
      else
        rTX = enemyHomeX + 2
        rTY = enemyHomeY + 1
      end if
    else
      rTX = enemyHomeX + 2
      rTY = enemyHomeY + 1
    end if
  end if
end if
' MmComms 2: his Mid's focus lane is our rush target while its hall stands.
if (MmComms \ 2) mod 2 = 1 and mcN > 0 and mcFoc >= 0 and (mcLane <> 1 or MmMid >= 1) and worldTick mod 24 = 3 then
  mcQ = mcSt(40 + mcFoc)
  if mcQ >= 0 then
    if ehAlive(mcQ) = 1 and distance(ehX(mcQ) + 2, ehY(mcQ) + 1, rTX, rTY) > 3 then
      rTX = ehX(mcQ) + 2
      rTY = ehY(mcQ) + 1
      print "TEAM mc target lane "; mcFoc; " "; rTX; " "; rTY
    end if
  end if
end if
' TeamLT 1/3 join: while our wave is out (and not on a tower), a fresh
' allied S/E/H message (w >= 500) or an M heavier than us about a known live
' enemy hall within reach (no more than 60 farther than our target) makes
' that hall our target; a joined target is kept 60 s.
if (TeamLT = 1 or TeamLT = 3) and worldTick mod 24 = 3 and archGo = 1 and tMode = 0 and nArch >= 2 then
  lmX = 0
  lmY = 0
  for q = 0 to nArch - 1
    lmX = lmX + obsX(acI(q))
    lmY = lmY + obsY(acI(q))
  next
  lmX = lmX \ nArch
  lmY = lmY \ nArch
  lmW = 194 * nArch + 300 * nCat
  if (dgInfo(28939) = 0 or worldTick - dgInfo(28940) > 60 * tickRate) and distance(lmX, lmY, rTX, rTY) > 25 and TeamAct mod 2 = 1 then
    tcJ = -1
    tcV = -1
    dm = distance(lmX, lmY, rTX, rTY) + 60
    for tcO = 0 to 7
      tcK = dgInfo(28880 + tcO)
      if dgInfo(28872 + tcO) > 0 and worldTick - dgInfo(28872 + tcO) <= 10 * tickRate then
        if (tcK <= 3 and dgInfo(28920 + tcO) >= 500 and dgInfo(28920 + tcO) * 200 >= lmW * JoinPct) or (tcK = 4 and dgInfo(28920 + tcO) * 100 >= lmW * JoinPct) then
          for q = 0 to nEh - 1
            if ehAlive(q) = 1 and distance(ehX(q) + 2, ehY(q) + 1, dgInfo(28888 + tcO), dgInfo(28896 + tcO)) <= 8 then
              if distance(ehX(q) + 2, ehY(q) + 1, lmX, lmY) <= dm and distance(ehX(q) + 2, ehY(q) + 1, rTX, rTY) > 8 then
                ' E beats H beats S beats M, then weight
                tcA = 1000000 + dgInfo(28920 + tcO)
                if tcK = 2 then
                  tcA = 4000000 + dgInfo(28920 + tcO)
                elseif tcK = 3 then
                  tcA = 3000000 + dgInfo(28920 + tcO)
                elseif tcK = 1 then
                  tcA = 2000000 + dgInfo(28920 + tcO)
                end if
                if tcA > tcV then
                  tcV = tcA
                  tcJ = q
                  tcN = tcO
                end if
              end if
            end if
          next
        end if
      end if
    next
    if tcJ >= 0 then
      rTX = ehX(tcJ) + 2
      rTY = ehY(tcJ) + 1
      dgInfo(28939) = tcN + 1
      dgInfo(28940) = worldTick
      print "TEAM join p "; tcN; " kind "; dgInfo(28880 + tcN); " w "; dgInfo(28920 + tcN); " ours "; lmW; " target "; rTX; " "; rTY
      call tcPing(rTX, rTY, 1)
    end if
  end if
end if
' WaveSafe: the largest weighted enemy army seen at once (tenths; decays
' 10% per 30 s without a larger sighting). Waves need WaveIn% of it and
' regroup below WaveOut% (or at HomeArcherCap archers, go anyway).
waveOk = 1
wsOn = 0
if WaveSafe = 1 or (WaveSafe = 2 and allySeen = 0) then
  wsOn = 1
end if
if wsOn = 1 then
  ' Enemy units seen in the last WaveMem s, by id: dgInfo(1024 + id mod 1024)
  ' = tick * 32 + weight.
  for qe = 0 to nLe - 1
    li = leI(qe)
    call unitValueW(obsSub(li))
    if uv > 0 then
      dgInfo(1024 + obsId(li) mod 1024) = worldTick * 32 + uv
    end if
  next
  if worldTick mod 48 = 11 then
    eNow = 0
    for q = 1024 to 2047
      v = dgInfo(q)
      if v > 0 then
        if worldTick - v \ 32 < WaveMem * tickRate then
          eNow = eNow + v mod 32
        end if
      end if
    next
    eArmyMax = eNow
  end if
  if nArch * 1000 < eArmyMax * 115 and nArch < HomeArcherCap then
    waveOk = 0
  end if
  if eArmyMax = 0 and nArch < WaveBlind then
    waveOk = 0
  end if
end if
' MmComms 8: with a v40 Mid ally, no wave of ours before his first GO (or 5:00).
if TvSiege >= 1 and nCat >= 1 and nEtLive > 0 and waveOk = 0 then
  call tvNearT()
  if tvNT = 1 then
    waveOk = 1
  end if
end if
if (MmComms \ 8) mod 2 = 1 and mcN > 0 and mcMid = 1 and mcSt(19) = 0 and mcLane <> 1 and worldTick < 300 * tickRate then
  waveOk = 0
end if
' Wave gate: archers wait at the forward Barracks until RushWave are ready.
if homeMode = 1 then
  if archGo = 1 and nArch < 2 then
    archGo = 0
    print "RUSH regroup "; nArch
  elseif archGo = 1 and wsOn = 1 and nArch * 1000 < eArmyMax * 70 and defendHome = 0 then
    archGo = 0
    print "RUSH regroup "; nArch; " vs seen "; eArmyMax
  end if
  if archGo = 0 and nArch >= HomeWave and waveOk = 1 then
    if Opening <> 5 or (KeenGo = 1 and keenStarted >= 1) or researchLevel(0) >= 1 or (KeenArch <> 0 and teHold = 1) then
      archGo = 1
      waves = waves + 1
      print "RUSH wave "; waves; " archers "; nArch; " keen "; researchLevel(0); " seen "; eArmyMax
      if MmComms >= 1 and MmMid = 2 and mcLane = 1 and mcN > 0 then
        call mcTgLane()
        if mcTL >= 0 then
          mcM$ = "H2 GO" + trim$(str$(mcTL))
          call mcTx(27)
          print "TEAM mc sent GO "; mcTL
        end if
      end if
      call tcPing(rTX, rTY, 1)
    end if
  end if
end if
if archGo = 0 and homeMode = 0 then
  if nArch >= RushWave or (nArch > 0 and fwdBar = 0) then
    archGo = 1
    print "RUSH archers go "; nArch
  end if
end if
' MmComms 4: his Mid's GO launches our waiting archers with his push.
if mcGo = 1 then
  if (MmComms \ 4) mod 2 = 1 and homeMode = 1 and archGo = 0 and nArch >= 2 and defendHome = 0 and (mcLane <> 1 or MmMid >= 1) then
    archGo = 1
    waves = waves + 1
    mcSt(35) = mcSt(35) + 1
    print "RUSH wave "; waves; " archers "; nArch; " on GO"
  end if
  mcGo = 0
end if
gx = rTX
gy = rTY
if archGo = 0 then
  gx = fwdX
  gy = fwdY
end if
' MmComms 8: before his first GO, wait at his river staging point and vote
' R<our lane> there (his rule: 5+ within 14 and half of ours or 8+).
if (MmComms \ 8) mod 2 = 1 and mcN > 0 and mcMid = 1 and mcSt(19) = 0 and archGo = 0 and homeMode = 1 and worldTick < 300 * tickRate and mcLane <> 1 then
  mcB = mcFoc
  if mcB < 0 then
    mcB = 1
  end if
  mcQ = mcSt(40 + mcB)
  if mcQ >= 0 then
    mcSX = mapSize \ 2 - 16 * side
    mcSY = ehY(mcQ) + 1 + 4 * (mcLane - 1)
    if mcB = 1 then
      mcSY = 89 + 4 * (mcLane - 1)
    end if
    gx = mcSX
    gy = mcSY
    if worldTick - mcSt(33) >= 48 then
      mcA = 0
      for mcI = 0 to nArch - 1
        if distance(obsX(acI(mcI)), obsY(acI(mcI)), mcSX, mcSY) <= 14 then
          mcA = mcA + 1
        end if
      next
      if mcA >= 5 and (mcA * 2 >= nArch or mcA >= 8) then
        mcSt(33) = worldTick
        mcM$ = "H2 R" + trim$(str$(mcLane))
        call mcTx(26)
      end if
    end if
  end if
end if
' CoOp 4: while our wave is out, it walks with the v40 Mid ally's field army
' (CoMinN+ of his fighters in the field; it stays his army down to CoMinN-2
' while we follow): their centre is our goal, so we
' attack where he attacks and come back when he comes back. CoOp 8: while
' he has no such army, the wave holds at our forward point (up to CoHoldT s
' per absence; then it goes on alone). Wings only (a v40 Mid ally said HI).
' Home threats, forward Barracks, ally help and team defence still win.
coGo = 0
if CoOp >= 4 and mcMid = 1 and mcLane <> 1 and archGo = 1 and homeMode = 1 then
  coA = coFX
  if side = -1 then
    coA = mapSize - coA
  end if
  if (coFN >= CoMinN or (coSt = 1 and coFN >= CoMinN - 2)) and coA >= CoFwd then
    coHT = 0
    if (CoOp \ 4) mod 2 = 1 then
      coGo = 1
      gx = coFX
      gy = coFY
    end if
  elseif (CoOp \ 8) mod 2 = 1 then
    if coHT = 0 then
      coHT = worldTick
    end if
    if worldTick - coHT < CoHoldT * tickRate then
      coGo = 2
      gx = fwdX
      gy = fwdY
    end if
  end if
end if
if coGo <> coSt then
  print "COOP state "; coGo; " was "; coSt; " his "; coFN; " at "; coFX; " "; coFY; " arch "; nArch
  coSt = coGo
end if
' MmComms log: our archers and allied fighters near them just after his
' first GO and 60 s later (does his push include our army?).
if MmComms >= 1 and mcSt(36) > 0 and mcSt(37) < 2 then
  if (mcSt(37) = 0 and worldTick > mcSt(36)) or (mcSt(37) = 1 and worldTick >= mcSt(36) + 60 * tickRate) then
    mcSt(37) = mcSt(37) + 1
    mcX = 0
    mcY = 0
    if nArch > 0 then
      for mcI = 0 to nArch - 1
        mcX = mcX + obsX(acI(mcI))
        mcY = mcY + obsY(acI(mcI))
      next
      mcX = mcX \ nArch
      mcY = mcY \ nArch
    end if
    mcA = 0
    mcB = 0
    for mcI = 0 to obsCount - 1
      if obsKind(mcI) = 2 and obsOwner(mcI) >= 0 and obsOwner(mcI) <> selfPlayer and obsSub(mcI) <> PeonKind then
        if relation(obsOwner(mcI)) = 3 then
          mcB = mcB + 1
          if nArch > 0 and distance(obsX(mcI), obsY(mcI), mcX, mcY) <= 12 then
            mcA = mcA + 1
          end if
        end if
      end if
    next
    print "TEAM mcjoin "; mcSt(37); " arch "; nArch; " go "; archGo; " at "; mcX; " "; mcY; " to target "; distance(mcX, mcY, rTX, rTY); " allies near "; mcA; " of "; mcB
    if mcJn = 1 then
      mcA = 0
      mcB = 0
      for mcI = 0 to nArmy - 1
        if amSub(mcI) = SoldierKind then
          mcA = mcA + 1
          mcB = mcB + distance(amX(mcI), amY(mcI), mcJX, mcJY)
        end if
      next
      mcX = 0
      mcY = 0
      for mcI = 0 to obsCount - 1
        if obsKind(mcI) = 2 and obsOwner(mcI) >= 0 and obsOwner(mcI) <> selfPlayer and obsSub(mcI) <> PeonKind then
          if relation(obsOwner(mcI)) = 3 then
            mcX = mcX + 1
            mcY = mcY + distance(obsX(mcI), obsY(mcI), mcJX, mcJY)
          end if
        end if
      next
      if mcA > 0 and mcX > 0 then
        print "TEAM mcjoin soldiers "; mcA; " mean dist "; mcB \ mcA; " allied fighters "; mcX; " mean dist "; mcY \ mcX
      end if
    end if
  end if
end if
if homeMode = 1 and homeThr > 0 and archGo = 0 then
  gx = homeThrX
  gy = homeThrY
end if
' Defend the forward Barracks (the archer source) when enemies reach it.
if fwdThr > 0 and fwdBar <> 0 then
  gx = fwdThrX
  gy = fwdThrY
end if
if SplitDef >= 1 then
  call r2Split()
end if
' Home first: with a single hall, an attack on it can eliminate us, so the
' archers come home until the threat is gone (HomeDefendThr 0 = never).
if HomeDefendThr > 0 then
  if homeThr >= HomeDefendThr and (nHallDone <= 1 or TeamFix = 1) then
    if defendHome = 0 then
      print "RUSH defend home "; homeThr
    end if
    defendHome = 1
  elseif homeThr = 0 then
    defendHome = 0
  end if
  if defendHome = 1 and homeThr > 0 then
    gx = homeThrX
    gy = homeThrY
  end if
end if
' Proxy hunt (TeamFix): an enemy Barracks seen within 40 of our or our
' ally's hall is the archers' target (when nothing threatens home) until
' its tile is seen empty.
if pxId <> 0 and pxSeen = 0 then
  if tileVisible(pxX, pxY) <> 0 then
    print "TEAM proxy gone "; pxX; " "; pxY
    pxId = 0
  end if
end if
if TeamFix = 1 and pxId <> 0 and defendHome = 0 and homeThr = 0 and nArch >= 4 and (PxHunt = 1 or (PxHunt = 2 and allySeen = 1)) then
  gx = pxX
  gy = pxY
end if
' TerAlly: an enemy tower/Barracks in a live ally's base is the archers'
' objective (AntiTower handles an armed tower there). An armed tower stays
' the objective after that ally's last hall falls, while it stands (it
' guards the free mines there).
if TerAlly = 1 then
  if taId <> 0 and taArm = 1 then
    taMem = 1
    taMx = taX
    taMy = taY
  elseif taId = 0 and taMem = 1 then
    taMem = 0
    for q = 0 to nEt - 1
      if etAlive(q) = 1 and distance(etX(q), etY(q), taMx, taMy) <= 2 then
        taMem = 1
      end if
    next
    if taMem = 1 then
      taId = 1
      taX = taMx
      taY = taMy
      taArm = 1
    end if
  end if
end if
if TerAlly = 1 and taId <> 0 and defendHome = 0 and homeThr = 0 and (nArch >= TowerWave or (taArm = 0 and nArch >= 4)) then
  gx = taX
  gy = taY
end if
' Ally help (TeamFix): an ally hall under attack, no threat at home, and we
' outnumber its attackers by 20%: go there.
' AllyWatch: a home Soldier watches halfway from the ally hall to the centre
' line (enemy armies heading for the ally pass it unseen otherwise); an enemy
' army of AllyWatchMin+ (EngW weights, tenths) within 6 of it sends the
' archers to the ally hall for AllyWatchT s.
if AllyWatch = 1 and TeamFix = 1 and allySeen = 1 and allyGone = 0 then
  awX = allyLX + (mapSize \ 2 - allyLX) \ 2
  awY = allyLY
  awV = 0
  for qe = 0 to nLe - 1
    li = leI(qe)
    if distance(obsX(li), obsY(li), awX, awY) <= 6 then
      call unitValueW(obsSub(li))
      awV = awV + uv
    end if
  next
  if awV >= AllyWatchMin then
    if worldTick - awT > AllyWatchT * tickRate then
      print "TEAM watch alert "; awV; " at "; awX; " "; awY
      call tcPing(awX, awY, 3)
    end if
    awT = worldTick
  end if
  ' AwSize: the largest army seen at the watch point in the last 10 s.
  if awV >= awPk or worldTick - awPkT > 10 * tickRate then
    awPk = awV
    awPkT = worldTick
  end if
  if awT > 0 and worldTick - awT < AllyWatchT * tickRate and defendHome = 0 and homeThr = 0 then
    gx = allyLX
    gy = allyLY
  end if
end if
' Only for AllyArchMin+ attackers (the home Soldiers take smaller raids);
' once there, stay until the ally hall has been quiet for 15 s.
allyGo = 0
if TeamFix = 1 and defendHome = 0 and homeThr = 0 then
  if allyThr >= AllyArchMin and nArch * 100 > allyThr * AllyHelpPct then
    allyGo = 1
    allyHX = allyThrX
    allyHY = allyThrY
    allyQuietT = worldTick
    if allyHelpOn = 0 then
      print "TEAM help ally "; allyThrX; " "; allyThrY; " theirs "; allyThr; " ours "; nArch
    end if
  elseif allyHelpOn = 1 and (allyThr > 0 or worldTick - allyQuietT < 15 * tickRate) then
    allyGo = 1
    if allyThr > 0 then
      allyHX = allyThrX
      allyHY = allyThrY
      allyQuietT = worldTick
    end if
  end if
  if allyGo = 1 then
    gx = allyHX
    gy = allyHY
  elseif allyHelpOn = 1 then
    print "TEAM ally quiet, back"
  end if
end if
allyHelpOn = allyGo
if r2Sd = 1 then
  call r2SplitEnd()
end if
' TeamDef: early team defence (see the knob notes). Alert state every 12
' ticks; tdfGo 1 = our army defends an ally's hall, 2 = our own hall.
tdfGo = 0
if TeamDef > 0 then
  ' TdWork 1: scan on phase 9 (Engage also runs on phase 5) with a bounding-box
  ' prefilter before distance / unitValueW (peak work).
  tdfPh = 5
  tdfBox = 999
  if TdWork = 1 then
    tdfPh = 9
    tdfBox = TdR + 8
  end if
  if worldTick mod 12 = tdfPh and (tdfOn = 1 or (minute < TdMin and nAlly > 0)) then
    tdfBV = 0
    tdfBO = 0
    tdfCur = 0
    tdfSeen = 0
    for tdfQ = 0 to nHall + nAlly - 1
      if tdfQ < nHall then
        tdfX = hX(tdfQ) + 2
        tdfY = hY(tdfQ) + 1
      else
        tdfX = aX(tdfQ - nHall) + 2
        tdfY = aY(tdfQ - nHall) + 1
      end if
      tdfS = 0
      tdfS2 = 0
      for qe = 0 to nLe - 1
        li = leI(qe)
        tdfDx = obsX(li) - tdfX
        tdfDy = obsY(li) - tdfY
        if tdfDx <= tdfBox and tdfDx >= 0 - tdfBox and tdfDy <= tdfBox and tdfDy >= 0 - tdfBox then
          dq = distance(obsX(li), obsY(li), tdfX, tdfY)
          if dq <= TdR + 8 then
            call unitValueW(obsSub(li))
            tdfS2 = tdfS2 + uv
            if dq <= TdR then
              tdfS = tdfS + uv
            end if
          end if
        end if
      next
      if tdfS > tdfBV then
        tdfBV = tdfS
        tdfBX = tdfX
        tdfBY = tdfY
        tdfBO = 0
        if tdfQ < nHall then
          tdfBO = 1
        end if
      end if
      if tdfOn = 1 then
        if distance(tdfX, tdfY, tdfHX, tdfHY) <= 2 then
          tdfSeen = 1
          tdfCur = tdfS2
        end if
      end if
    next
    if tdfOn = 0 then
      if tdfBV >= TdN * 5 and minute < TdMin then
        tdfOn = 1
        tdfHX = tdfBX
        tdfHY = tdfBY
        tdfOwn = tdfBO
        tdfQT = worldTick
        tdfT0 = worldTick
        print "TD alert hall "; tdfHX; " "; tdfHY; " own "; tdfOwn; " v "; tdfBV; " arch "; nArch; " sol "; armyStr
        call tcPing(tdfHX, tdfHY, 2)
      end if
    elseif tdfSeen = 0 then
      tdfOn = 0
      print "TD over: hall gone "; tdfHX; " "; tdfHY; " after "; (worldTick - tdfT0) \ tickRate
    elseif tdfCur * 2 >= TdN * 5 then
      tdfQT = worldTick
    elseif worldTick - tdfQT > 15 * tickRate then
      tdfOn = 0
      print "TD over: quiet "; tdfHX; " "; tdfHY; " after "; (worldTick - tdfT0) \ tickRate
    end if
  end if
  if tdfOn = 1 then
    tdfGX = tdfHX - side * TdBack
    tdfGY = tdfHY
    if tdfOwn = 0 and (TeamDef \ 2) mod 2 = 1 and homeThr < 3 then
      tdfGo = 1
    elseif tdfOwn = 1 and (TeamDef \ 8) mod 2 = 1 then
      tdfGo = 2
    end if
    if tdfGo > 0 then
      gx = tdfGX
      gy = tdfGY
    end if
    if (TeamDef \ 16) mod 2 = 1 and worldTick mod 48 = 5 then
      tdfN = 0
      for q = 0 to nArch - 1
        if distance(obsX(acI(q)), obsY(acI(q)), tdfGX, tdfGY) <= 10 then
          tdfN = tdfN + 1
        end if
      next
      print "TDS hall "; tdfHX; " "; tdfHY; " own "; tdfOwn; " v "; tdfCur; " go "; tdfGo; " arch "; nArch; " near "; tdfN; " sol "; armyStr; " homeThr "; homeThr
    end if
  end if
end if
' Anti-tower (AntiTower 1): the armed tower nearest the archers' centre,
' among remembered live towers within 12 of the objective or 10 of the
' archers. tMode 0 none, 1 gather at the stage, 2 assault.
if AntiTower = 1 then
  if TowerAvoid = 1 and worldTick mod 24 = 3 and tMode < 2 then
    ' Target hall with 2+ known towers: switch to the least-towered live one.
    bestD = 99999
    curTw = 0
    curD = 99999
    for q = 0 to nEh - 1
      if ehAlive(q) = 1 then
        nTwq = 0
        for qt = 0 to nEt - 1
          if etAlive(qt) = 1 and distance(etX(qt), etY(qt), ehX(q) + 2, ehY(q) + 1) <= 10 then
            nTwq = nTwq + 1
          end if
        next
        dm = nTwq * 1000 + distance(ehX(q) + 2, ehY(q) + 1, mainX, mainY)
        if distance(ehX(q) + 2, ehY(q) + 1, rTX, rTY) <= 3 then
          curTw = nTwq
          curD = dm
        end if
        if dm < bestD then
          bestD = dm
          bq = q
        end if
      end if
    next
    if bestD < 99999 and curTw >= 2 and bestD < curD - 999 then
      rTX = ehX(bq) + 2
      rTY = ehY(bq) + 1
      print "RUSH avoid towers, target "; rTX; " "; rTY
    end if
  end if
  cxs = 0
  cys = 0
  for q = 0 to nArch - 1
    cxs = cxs + obsX(acI(q))
    cys = cys + obsY(acI(q))
  next
  tTi = -1
  if nArch > 0 and archGo = 1 and defendHome = 0 and fwdThr = 0 then
    cxs = cxs \ nArch
    cys = cys \ nArch
    bestD = 99999
    for q = 0 to nEt - 1
      if etAlive(q) = 1 then
        dm = distance(etX(q), etY(q), cxs, cys)
        twNear = 0
        if TowerAny = 1 and dm > 10 then
          ' A strung-out army's centre can sit far from a tower its front
          ' archers are already fighting: any archer within 9 counts.
          twStr = 1
          if nArch > ArchRR then
            twStr = 2
          end if
          ' Hysteresis: the tower being handled stays while any archer is
          ' within 15 (its staging point is 9+ out).
          twR = 9
          if tMode > 0 and etId(q) = tId then
            twR = 15
          end if
          for qa = 0 to nArch - 1
            if twNear = 0 and qa mod twStr = 0 then
              if distance(obsX(acI(qa)), obsY(acI(qa)), etX(q), etY(q)) <= twR then
                twNear = 1
              end if
            end if
          next
        end if
        if dm <= 10 or twNear = 1 or distance(etX(q), etY(q), gx, gy) <= 12 then
          if dm < bestD then
            bestD = dm
            tTi = q
          end if
        end if
      end if
    next
  end if
  if tTi < 0 then
    if tMode > 0 then
      print "RUSH tower clear"
      if SgLog = 1 and sgHP = 1 then
        print "RUSH siege wait end: tower clear"
      end if
    end if
    sgHP = 0
    tMode = 0
    spT = -99999
    spN = 0
    spPh = 0
    repId = 0
  else
    tCX = etX(tTi)
    tCY = etY(tTi)
    if etId(tTi) <> tId or tMode = 0 then
      ' New tower: stage StageDist tiles out from it along the line to the
      ' archer nearest it (the way it came; that ground is reachable), on a
      ' passable tile at least 9 from every known tower.
      ld = 9999
      for q = 0 to nArch - 1
        dq = distance(obsX(acI(q)), obsY(acI(q)), tCX, tCY)
        if dq < ld then
          ld = dq
          lx = obsX(acI(q))
          ly = obsY(acI(q))
        end if
      next
      ddx = lx - tCX
      ddy = ly - tCY
      if ld < 1 then
        ld = 1
        ddx = 0 - side
        ddy = 0
      end if
      tSX = tCX - side * StageDist
      tSY = tCY
      sOk = 0
      if SgStage = 1 then
        ' Out of reach + SgStageM of every known armed tower, on the same line.
        sd = StageDist
        while sOk = 0 and sd <= StageDist + 24
          cx2 = tCX + ddx * sd \ ld
          cy2 = tCY + ddy * sd \ ld
          sOk = tilePassable(cx2, cy2)
          for qt = 0 to nEt - 1
            if etAlive(qt) = 1 and distance(etX(qt), etY(qt), cx2, cy2) <= etR(qt) + SgStageM then
              sOk = 0
            end if
          next
          if sOk <> 0 then
            tSX = cx2
            tSY = cy2
          end if
          sd = sd + 2
        wend
      end if
      sd = StageDist
      while sOk = 0 and sd <= StageDist + 12
        cx2 = tCX + ddx * sd \ ld
        cy2 = tCY + ddy * sd \ ld
        sOk = tilePassable(cx2, cy2)
        for qt = 0 to nEt - 1
          if etAlive(qt) = 1 and (distance(etX(qt), etY(qt), cx2, cy2) <= 8 or ((TwSafe \ 16) mod 2 = 1 and distance(etX(qt), etY(qt), cx2, cy2) <= etR(qt) + 3)) then
            sOk = 0
          end if
        next
        if sOk <> 0 then
          tSX = cx2
          tSY = cy2
        end if
        sd = sd + 2
      wend
      if sOk = 0 and ld >= 9 then
        tSX = lx
        tSY = ly
      end if
      sgSX = tSX
      sgSY = tSY
      sgLost = 0
      sgBack = 0
      sgEnd = 0
      sgPrevA = nArch
      sgA0 = nArch
      sgS0 = tSX * 256 + tSY
      if SgLog = 1 then
        if sgHP = 1 then
          print "RUSH siege wait end: target tower gone"
        end if
        sgHP = 0
        ' Nearest armed tower to the staging point, by distance minus reach.
        sgMr = 99
        sgRx = 0
        for qt = 0 to nEt - 1
          if etAlive(qt) = 1 then
            dq = distance(etX(qt), etY(qt), tSX, tSY) - etR(qt)
            if dq < sgMr then
              sgMr = dq
              sgRx = etR(qt)
            end if
          end if
        next
        print "RUSH siege stage "; tSX; " "; tSY; " tower "; tCX; " "; tCY; " dist "; distance(tSX, tSY, tCX, tCY); " reach "; sgRx; " margin "; sgMr; " want "; SgStageM; " archers "; nArch
      end if
    end if
    tId = etId(tTi)
    tVis = etSeen(tTi)
    nS = 0
    nT = 0
    dTS = distance(tSX, tSY, tCX, tCY)
    for q = 0 to nArch - 1
      dq = distance(obsX(acI(q)), obsY(acI(q)), tSX, tSY)
      sgIn = 0
      if SgStage = 1 then
        if dq <= 6 then
          sgIn = 1
        elseif dq <= 10 then
          if distance(obsX(acI(q)), obsY(acI(q)), tCX, tCY) >= dTS then
            sgIn = 1
          end if
        end if
      elseif dq <= 8 then
        sgIn = 1
      end if
      if sgIn = 1 then
        nS = nS + 1
      elseif distance(obsX(acI(q)), obsY(acI(q)), tCX, tCY) <= 12 then
        nT = nT + 1
      end if
    next
    sgST = worldTick
    if tMode = 0 then
      tMode = 1
      tGatherT = worldTick
      sgGT = worldTick
      sgCatA = 0
      print "RUSH tower gather "; tCX; " "; tCY; " archers "; nArch; " stage "; tSX; " "; tSY
    end if
    if tMode = 1 then
      catHold = 0
      if CatOn = 1 then
        catHold = 1
        if nCat = 0 and worldTick - tGatherT >= 180 * tickRate then
          catHold = 0
        end if
        if worldTick - tGatherT >= 2 * 180 * tickRate then
          catHold = 0
        end if
      end if
      if catHold = 1 and CatHoldMin > 1 then
        ' A lone tower falls to one grouped wave, repairs or not: wait for
        ' Catapults only when CatHoldMin+ live towers cover the target.
        twCov = 0
        for qt = 0 to nEt - 1
          if etAlive(qt) = 1 and distance(etX(qt), etY(qt), tCX, tCY) <= 8 then
            twCov = twCov + 1
          end if
        next
        if twCov < CatHoldMin then
          catHold = 0
        end if
      end if
      if catHold = 1 and CatAngle = 1 and angOk = 1 then
        catHold = 0
        if angLog <> tId then
          angLog = tId
          print "RUSH tower angle safe "; nSafe; " no catapult wait"
        end if
      end if
      if catHold = 1 and sgEnd = 1 then
        catHold = 0
      end if
      if catHold = 1 and SgBleed >= 1 then
        if nArch < sgPrevA then
          sgLost = sgLost + sgPrevA - nArch
        end if
        sgBt = SgBleedN
        if SgBleedP > 0 then
          dq = sgA0 * SgBleedP \ 100
          if dq < 3 then
            dq = 3
          end if
          if dq < sgBt then
            sgBt = dq
          end if
        end if
        if sgLost >= sgBt then
          if SgBleed >= 2 and nS >= TowerWave then
            sgEnd = 1
            catHold = 0
            print "RUSH siege end wait lost "; sgLost; " stage "; nS
          elseif sgBack < 2 then
            ' Back the staging point off 6 (else 8, 10) tiles from the tower.
            dq = dTS
            if dq < 1 then
              dq = 1
            end if
            sOk = 0
            sd = 6
            while sOk = 0 and sd <= 10
              cx2 = tSX + (tSX - tCX) * sd \ dq
              cy2 = tSY + (tSY - tCY) * sd \ dq
              sOk = tilePassable(cx2, cy2)
              if sOk <> 0 then
                tSX = cx2
                tSY = cy2
              end if
              sd = sd + 2
            wend
            if sOk = 0 then
              ' Blocked behind: 6 tiles toward the forward rally instead.
              dq = distance(tSX, tSY, fwdX, fwdY)
              if dq > 6 then
                cx2 = tSX + (fwdX - tSX) * 6 \ dq
                cy2 = tSY + (fwdY - tSY) * 6 \ dq
                if tilePassable(cx2, cy2) <> 0 then
                  tSX = cx2
                  tSY = cy2
                end if
              end if
            end if
            sgBack = sgBack + 1
            sgSX = tSX
            sgSY = tSY
            print "RUSH siege back "; sgBack; " lost "; sgLost; " stage "; tSX; " "; tSY
          elseif SgBleed = 3 and sgBack = 2 then
            ' Still bleeding, too few to assault: fall back 12 tiles further
            ' toward the forward rally (the hold side) and wait there.
            sgBack = 3
            dq = distance(tSX, tSY, fwdX, fwdY)
            sOk = 0
            sd = 12
            while sOk = 0 and sd < dq
              cx2 = tSX + (fwdX - tSX) * sd \ dq
              cy2 = tSY + (fwdY - tSY) * sd \ dq
              sOk = tilePassable(cx2, cy2)
              sd = sd + 2
            wend
            if sOk = 0 then
              cx2 = fwdX
              cy2 = fwdY
            end if
            tSX = cx2
            tSY = cy2
            sgSX = tSX
            sgSY = tSY
            print "RUSH siege fall back lost "; sgLost; " stage "; nS; " hold "; tSX; " "; tSY
          end if
          sgLost = 0
          sgA0 = nArch
        end if
      end if
      if catHold = 1 and SgEta > 0 and nCat > 0 and nS >= TowerWave then
        sgDc = 9999
        for q = 0 to nCat - 1
          dq = distance(obsX(catI(q)), obsY(catI(q)), tSX, tSY)
          if dq < sgDc then
            sgDc = dq
          end if
        next
        if sgDc * 3 \ 2 > SgEta then
          sgEnd = 1
          catHold = 0
          print "RUSH siege end wait cat "; sgDc; " stage "; nS
        end if
      end if
      if catHold = 0 and sgBack = 3 then
        ' The wait is over: stage at the first point again.
        sgBack = 4
        tSX = sgS0 \ 256
        tSY = sgS0 mod 256
        sgSX = tSX
        sgSY = tSY
        dTS = distance(tSX, tSY, tCX, tCY)
        print "RUSH siege restage "; tSX; " "; tSY
      end if
      if SgLog = 1 then
        if catHold = 0 and sgHP = 1 then
          if sgEnd = 1 then
            print "RUSH siege wait end: SgBleed/SgEta, stage "; nS
          elseif nCat = 0 and worldTick - tGatherT >= 180 * tickRate then
            print "RUSH siege wait end: no catapults after 180 s, stage "; nS
          elseif worldTick - tGatherT >= 2 * 180 * tickRate then
            print "RUSH siege wait end: 360 s timeout, stage "; nS; " cats "; nCat
          elseif CatAngle = 1 and angOk = 1 then
            print "RUSH siege wait end: safe angle, stage "; nS
          else
            print "RUSH siege wait end: fewer than CatHoldMin towers cover, stage "; nS
          end if
        end if
        sgHP = catHold
      end if
      sgPrevA = nArch
      if catHold = 1 then
        ' Catapults deal with the tower: hold the staging point.
      elseif nS >= TowerWave or (worldTick - tGatherT >= 90 * tickRate and nS >= TowerRegroup) then
        tMode = 2
        print "RUSH tower assault "; tCX; " "; tCY; " stage "; nS; " archers "; nArch
        call tcPing(tCX, tCY, 1)
      end if
    elseif nS + nT < TowerRegroup then
      tMode = 1
      tGatherT = worldTick
      print "RUSH tower regroup "; nS + nT
      sgPrevA = nArch
      sgLost = 0
      sgA0 = nArch
    end if
    nAs = nS + nT
    angRun = 0
    if CatAngle = 1 and tMode = 1 then
      angRun = 1
    end if
    if (tMode <> 2 and angRun = 0) or spTid <> tId then
      spT = -99999
      spN = 0
      spPh = 0
      spTid = tId
      angOk = 0
    end if
    spRun = 0
    if tMode = 2 and TowerSpots = 1 then
      spRun = 1
    end if
    if (spRun = 1 or angRun = 1) and (worldTick - spT >= 20 * tickRate or spPh = 2) then
      twOx = tCX - 1
      twOy = tCY - 1
      spWx = twOx - 12
      spWy = twOy - 12
      if spPh = 0 then
        ' Tick 1: flood fill over walkable tiles from the archers in a 26x26
        ' window round the tower.
        for c = 0 to 675
          dgInfo(2336 + c) = 0
          if tilePassable(spWx + c mod 26, spWy + c \ 26) = 0 then
            dgInfo(2336 + c) = 2
          end if
        next
        qh = 0
        qt = 0
        xx = tSX - spWx
        yy = tSY - spWy
        if xx >= 0 and xx < 26 and yy >= 0 and yy < 26 then
          c = yy * 26 + xx
          if dgInfo(2336 + c) = 0 then
            dgInfo(2336 + c) = 1
            dgInfo(3012 + qt) = c
            qt = qt + 1
          end if
        end if
        for q = 0 to nArch - 1
          xx = obsX(acI(q)) - spWx
          yy = obsY(acI(q)) - spWy
          if xx >= 0 and xx < 26 and yy >= 0 and yy < 26 then
            c = yy * 26 + xx
            if dgInfo(2336 + c) = 0 then
              dgInfo(2336 + c) = 1
              dgInfo(3012 + qt) = c
              qt = qt + 1
            end if
          end if
        next
        while qh < qt
          c = dgInfo(3012 + qh)
          qh = qh + 1
          xx = c mod 26
          yy = c \ 26
          if xx < 25 then
            if dgInfo(2337 + c) = 0 then
              dgInfo(2337 + c) = 1
              dgInfo(3012 + qt) = c + 1
              qt = qt + 1
            end if
          end if
          if xx > 0 then
            if dgInfo(2335 + c) = 0 then
              dgInfo(2335 + c) = 1
              dgInfo(3012 + qt) = c - 1
              qt = qt + 1
            end if
          end if
          if yy < 25 then
            if dgInfo(2362 + c) = 0 then
              dgInfo(2362 + c) = 1
              dgInfo(3012 + qt) = c + 26
              qt = qt + 1
            end if
          end if
          if yy > 0 then
            if dgInfo(2310 + c) = 0 then
              dgInfo(2310 + c) = 1
              dgInfo(3012 + qt) = c - 26
              qt = qt + 1
            end if
          end if
        wend
        spPh = 1
      elseif spPh = 2 then
        ' SpCheap 2, tick 3: sort + spacing of the tiles found on tick 2.
        spN = spNk
        spT = worldTick
        spPh = 0
        call spSort()
      else
        ' Tick 2: reachable tiles 3-4 from the footprint; the nearest walkable
        ' one to the archers is the direct spot.
        spPh = 0
        spT = worldTick
        spEp = (spEp + 1) mod 8000
        spNq = 0
        if SpCheap mod 2 = 1 then
          call spList()
        end if
        spN = 0
        nSafe = 0
        bestDs = 9999
        dsX = tCX
        dsY = tCY
        for x = twOx - 4 to twOx + 5
          for y = twOy - 4 to twOy + 5
            dxf = 0
            if x < twOx then
              dxf = twOx - x
            elseif x > twOx + 1 then
              dxf = x - twOx - 1
            end if
            dyf = 0
            if y < twOy then
              dyf = twOy - y
            elseif y > twOy + 1 then
              dyf = y - twOy - 1
            end if
            if dyf > dxf then
              dxf = dyf
            end if
            if dxf >= 3 then
              c = (y - spWy) * 26 + (x - spWx)
              if dgInfo(2336 + c) <> 2 then
                dd2 = distance(x, y, cxs, cys)
                if dd2 < bestDs then
                  bestDs = dd2
                  dsX = x
                  dsY = y
                end if
                if dgInfo(2336 + c) = 1 then
                  if SpCheap mod 2 = 1 then
                    call twUnsL(x, y)
                  else
                    call twUnsafe(x, y)
                  end if
                  dgInfo(2080 + spN) = x
                  dgInfo(2208 + spN) = y
                  dgInfo(5736 + spN) = 1 - twUns
                  nSafe = nSafe + 1 - twUns
                  spN = spN + 1
                end if
              end if
            end if
          next
        next
        call twUnsafe(dsX, dsY)
        spAng = 0
        if (twUns = 1 or (CatAngle = 1 and nSafe >= CatAngMin)) and nSafe > 0 then
          ' Only the safe tiles (the direct spot is exposed, or the angle rule
          ' sent the archers in without Catapults).
          spAng = 1
          n2 = 0
          for q = 0 to spN - 1
            if dgInfo(5736 + q) = 1 then
              dgInfo(2080 + n2) = dgInfo(2080 + q)
              dgInfo(2208 + n2) = dgInfo(2208 + q)
              n2 = n2 + 1
            end if
          next
          spN = n2
        end if
        if (SpCheap \ 2) mod 2 = 1 then
          spNk = spN
          spN = 0
          spPh = 2
        elseif SsCheap = 1 then
          call spSortC()
        else
          ' Nearest first; then tiles at least 2 apart to the front (spNs of them).
          for q = 0 to spN - 1
            dgInfo(5736 + q) = distance(dgInfo(2080 + q), dgInfo(2208 + q), cxs, cys)
          next
          for q = 0 to spN - 2
            bq = q
            for q2 = q + 1 to spN - 1
              if dgInfo(5736 + q2) < dgInfo(5736 + bq) then
                bq = q2
              end if
            next
            t1 = dgInfo(2080 + q)
            dgInfo(2080 + q) = dgInfo(2080 + bq)
            dgInfo(2080 + bq) = t1
            t1 = dgInfo(2208 + q)
            dgInfo(2208 + q) = dgInfo(2208 + bq)
            dgInfo(2208 + bq) = t1
            t1 = dgInfo(5736 + q)
            dgInfo(5736 + q) = dgInfo(5736 + bq)
            dgInfo(5736 + bq) = t1
          next
          spNs = 0
          for q = 0 to spN - 1
            okq = 1
            for q2 = 0 to spNs - 1
              if okq = 1 and distance(dgInfo(2080 + q), dgInfo(2208 + q), dgInfo(2080 + q2), dgInfo(2208 + q2)) < 2 then
                okq = 0
              end if
            next
            if okq = 1 then
              t1 = dgInfo(2080 + spNs)
              dgInfo(2080 + spNs) = dgInfo(2080 + q)
              dgInfo(2080 + q) = t1
              t1 = dgInfo(2208 + spNs)
              dgInfo(2208 + spNs) = dgInfo(2208 + q)
              dgInfo(2208 + q) = t1
              spNs = spNs + 1
            end if
          next
          angOk = 0
          if nSafe >= CatAngMin then
            angOk = 1
          end if
          print "RUSH tower spots "; spN; " spaced "; spNs; " angle "; spAng; " safe "; nSafe
        end if
      end if
    end if
    if tMode = 2 and spN > 0 and (spT = worldTick or worldTick mod 24 = 7) then
      ' Hand out tiles: archers keep a free spaced tile they hold; the rest
      ' take free spaced tiles, then share the leftovers.
      for q = 0 to spNs - 1
        dgInfo(5736 + q) = 0
      next
      for q = 0 to nArch - 1
        sl2 = acId(q) mod 1024
        a2 = dgInfo(3688 + sl2)
        if a2 \ 256 = spEp and a2 mod 256 >= 1 and a2 mod 256 <= spNs then
          if dgInfo(5736 + a2 mod 256 - 1) = 0 then
            dgInfo(5736 + a2 mod 256 - 1) = 1
          else
            dgInfo(3688 + sl2) = 0
          end if
        end if
      next
      fv = 0
      nLeft = 0
      for q = 0 to nArch - 1
        sl2 = acId(q) mod 1024
        a2 = dgInfo(3688 + sl2)
        keep = 0
        if a2 \ 256 = spEp and a2 mod 256 >= 1 and a2 mod 256 <= spNs then
          keep = 1
        end if
        if keep = 0 and distance(obsX(acI(q)), obsY(acI(q)), tCX, tCY) <= 16 then
          while fv < spNs and dgInfo(5736 + fv) = 1
            fv = fv + 1
          wend
          if fv < spNs then
            dgInfo(5736 + fv) = 1
            dgInfo(3688 + sl2) = spEp * 256 + fv + 1
          elseif spN > spNs then
            dgInfo(3688 + sl2) = spEp * 256 + spNs + nLeft mod (spN - spNs) + 1
            nLeft = nLeft + 1
          else
            dgInfo(3688 + sl2) = spEp * 256 + nLeft mod spN + 1
            nLeft = nLeft + 1
          end if
        end if
      next
    end if
    repId = 0
    if tMode = 2 and RepKill = 1 then
      ' The repairing enemy worker (state 16) at the target with the least HP.
      repHp = 9999
      for qe = 0 to nLe - 1
        li = leI(qe)
        if obsSub(li) = PeonKind and obsState(li) = 16 then
          if obsX(li) >= tCX - 4 and obsX(li) <= tCX + 3 and obsY(li) >= tCY - 4 and obsY(li) <= tCY + 3 then
            if obsHp(li) < repHp then
              repHp = obsHp(li)
              repId = obsId(li)
              repX = obsX(li)
              repY = obsY(li)
            end if
          end if
        end if
      next
      repSafe = 1
      if repId <> 0 and nAs >= 14 then
        call twUnsafe(repX, repY)
        repSafe = 1 - twUns
      end if
    end if
    gx = tSX
    gy = tSY
    sgAsR = 16
    if SgStage = 1 or sgBack > 0 then
      ' The assault takes in the archers staged further out.
      if dTS + 10 > 16 then
        sgAsR = dTS + 10
      end if
    end if
    if SgLog = 1 and tMode = 1 and worldTick - sgIgT >= 5 * tickRate then
      if sgIgn > 0 then
        print "RUSH siege ignored "; sgIgn; " archer-ticks in 5 s, last enemy "; sgIgP \ 256; " "; sgIgP mod 256; " stage "; tSX; " "; tSY; " hold "; catHold
      end if
      sgIgn = 0
      sgIgT = worldTick
    end if
    sgNt = 0
    if SgCalm = 1 and tMode = 1 then
      for qt = 0 to nEt - 1
        if etAlive(qt) = 1 and sgNt < 16 then
          if distance(etX(qt), etY(qt), tCX, tCY) <= 24 then
            sgTw(sgNt * 3) = etX(qt)
            sgTw(sgNt * 3 + 1) = etY(qt)
            sgTw(sgNt * 3 + 2) = etR(qt)
            sgNt = sgNt + 1
          end if
        end if
      next
    end if
  end if
end if
' EngMain under WkGrid 2 (32+ archers): refreshed every 24 ticks on a tick
' the Engage check doesn't run (mod 24 = 11, used at 17 and 5), so the two
' searches never share a decision's budget. Up to 64 archers the same search
' as the Engage block; above, at most ~16 candidates each counted against
' every gcA-th archer, then the winner's count exactly.
wkHv = 0
if nArch > 64 then
  wkHv = 1
elseif WkPair > 0 and nArch * nLe > WkPair then
  wkHv = 1
end if
if Engage = 1 and EngMain = 1 and (WkGrid = 2 or WkGrid = 4) and nArch > 32 and (worldTick mod 24 = 11 or emN = 0) then
  engRr = EngR
  if EngW = 1 then
    engRr = EngGrp
  end if
  engStr = 1
  if nArch > ArchRR then
    engStr = 2
  end if
  if nArch > 2 * ArchRR then
    engStr = 3
  end if
  gcA = 1
  if wkHv = 1 then
    engStr = nArch \ 16 + 1
    gcA = nArch \ 32 + 1
  end if
  emN = 0
  gcD = 0
  for q = 0 to nArch - 1
   if q mod engStr = 0 then
    emC = 0
    emAx = obsX(acI(q))
    emAy = obsY(acI(q))
    for q2 = 0 to nArch - 1
     if q2 mod gcA = 0 then
      if distance(obsX(acI(q2)), obsY(acI(q2)), emAx, emAy) <= engRr then
        emC = emC + 1
      end if
     end if
    next
    if emC > gcD then
      gcD = emC
      emX = emAx
      emY = emAy
    end if
   end if
  next
  emN = gcD
  if gcD > 0 and gcA > 1 then
    emN = 0
    for q2 = 0 to nArch - 1
      if distance(obsX(acI(q2)), obsY(acI(q2)), emX, emY) <= engRr then
        emN = emN + 1
      end if
    next
  end if
end if
' Engage rule (Engage 1): fight only when outnumbering the enemy near the
' archer in contact; otherwise hold out of range and wait for reinforcements.
if Engage = 1 and worldTick mod 12 = 5 then
  nEa = 0
  for qe = 0 to nLe - 1
    li = leI(qe)
    if capLg(21) = 0 then
      if obsSub(li) <> PeonKind and nEa >= 64 and (EngCap = 0 or nEa >= 128) then
        capLg(21) = 1
        print "CAP Engage enemy fighter list full (nEa) t "; worldTick
      end if
    end if
    if obsSub(li) <> PeonKind and (nEa < 64 or (EngCap = 1 and nEa < 128)) then
      eaI(nEa) = li
      nEa = nEa + 1
    end if
  next
  bestC = 99999
  fq = -1
  fe = -1
  ' Work budget: with many archers only every 2nd/3rd one is tried as
  ' the contact archer (the closest pair moves by a tile or two at most).
  engStr = 1
  if nArch > ArchRR then
    engStr = 2
  end if
  if nArch > 2 * ArchRR then
    engStr = 3
  end if
  ' WkGrid 2: at most ~16 archers are tried (contact search and EngMain).
  if (WkGrid = 2 or WkGrid = 4) and wkHv = 1 and nArch > 16 * engStr then
    engStr = nArch \ 16 + 1
  end if
  if WkGrid >= 1 and gcT < 2000000000 and 12 <= 12 then
    ' Same pair as the full search below whenever it lies within EngSight
    ' (ties: the first archer, then the first enemy in eaI order).
    gcQ = -1
    gcI = 99
    emC = 0
    if EcCheap = 1 then
      call ebBoxes()
    end if
    for q = 0 to nArch - 1
     engOur = 0
     if (WkGrid = 2 or WkGrid = 4) and wkHv = 1 then
      ' WkGrid 2: only archers with an enemy within 12 at their last check
      ' (hot, in the last 12 ticks), at most 8 of them.
      if capLg(22) = 0 then
        if emC >= 8 and (EngCap = 0 or emC >= 32) and dgInfo(19904 + acId(q) mod 1024) mod 2 = 1 and worldTick - dgInfo(19904 + acId(q) mod 1024) \ 2 <= 12 then
          capLg(22) = 1
          print "CAP Engage hot-archer candidates full (emC) t "; worldTick
        end if
      end if
      if emC < 8 or (EngCap = 1 and emC < 32) then
       gcD = dgInfo(19904 + acId(q) mod 1024)
       if gcD mod 2 = 1 and worldTick - gcD \ 2 <= 12 then
        engOur = 1
        emC = emC + 1
       end if
      end if
     elseif q mod engStr = 0 then
      engOur = 1
     end if
     if engOur = 1 then
      ai = acI(q)
      ex = obsX(ai)
      ey = obsY(ai)
      ebGo = 1
      if EcCheap = 1 and (RgGrid \ 4) mod 2 = 1 then
        ' EcCheap: no listed fighter nearer than bestC -> nothing to walk.
        ebGo = 0
        if ebN > 0 then
          call ebLow(ebGx0, ebGx1, ebGy0, ebGy1)
          if ebLb < bestC then
            ebGo = 1
          end if
        end if
      end if
      if ebGo = 0 then
        ebGo = 0
      elseif EcCheap = 1 and (RgGrid \ 4) mod 2 = 1 then
        call ebArch()
      elseif (RgGrid \ 4) mod 2 = 1 then
       ' RgGrid 4: skip neighbour cells whose nearest tile is beyond bestC
       ' (Chebyshev; the pair and its ties are the same).
       gcCx = ex \ 12
       gcCy = ey \ 12
       for gcK = 0 to 9
        gcA = gcCx - 1 + (gcK - 1) mod 3
        gcB = gcCy - 1 + (gcK - 1) \ 3
        if gcK = 0 then
          gcA = gcCx
          gcB = gcCy
        end if
        gcM = 0
        if gcA < gcCx then
          gcM = ex - gcA * 12 - 11
        elseif gcA > gcCx then
          gcM = gcA * 12 - ex
        end if
        if gcB < gcCy then
          gcD = ey - gcB * 12 - 11
        elseif gcB > gcCy then
          gcD = gcB * 12 - ey
        else
          gcD = 0
        end if
        if gcD > gcM then
          gcM = gcD
        end if
        if gcK <> 5 and gcM <= bestC and gcA >= 0 and gcB >= 0 and gcA < gcN and gcB < gcN then
            gcS = dgInfo(17856 + gcB * gcN + gcA) - gcT - 1
            while gcS >= 0
              gcD = dgInfo(19648 + gcS)
              if gcD >= 0 then
                dq = distance(ex, ey, dgInfo(19136 + gcS), dgInfo(19392 + gcS))
                if dq < bestC then
                  bestC = dq
                  fq = ai
                  gcQ = q
                  gcI = gcD
                elseif dq = bestC and q = gcQ and gcD < gcI then
                  gcI = gcD
                end if
              end if
              gcS = dgInfo(18880 + gcS)
            wend
        end if
       next
      else
      for gcB = ey \ 12 - 1 to ey \ 12 + 1
        for gcA = ex \ 12 - 1 to ex \ 12 + 1
          if gcA >= 0 and gcB >= 0 and gcA < gcN and gcB < gcN then
            gcS = dgInfo(17856 + gcB * gcN + gcA) - gcT - 1
            while gcS >= 0
              gcD = dgInfo(19648 + gcS)
              if gcD >= 0 then
                dq = distance(ex, ey, dgInfo(19136 + gcS), dgInfo(19392 + gcS))
                if dq < bestC then
                  bestC = dq
                  fq = ai
                  gcQ = q
                  gcI = gcD
                elseif dq = bestC and q = gcQ and gcD < gcI then
                  gcI = gcD
                end if
              end if
              gcS = dgInfo(18880 + gcS)
            wend
          end if
        next
      next
      end if
     end if
    next
    if gcQ >= 0 then
      fe = eaI(gcI)
    end if
  else
  for q = 0 to nArch - 1
   if q mod engStr = 0 then
    ai = acI(q)
    for qe = 0 to nEa - 1
      dq = distance(obsX(ai), obsY(ai), obsX(eaI(qe)), obsY(eaI(qe)))
      if dq < bestC then
        bestC = dq
        fq = ai
        fe = eaI(qe)
      end if
    next
   end if
  next
  end if
  engOur = 0
  engEn = 0
  engRr = EngR
  engU = 1
  if EngW = 1 then
    engRr = EngGrp
    engU = 10
  end if
  ' EngMain: the main group (densest archer, sampled like the contact search).
  ' (WkGrid 2 with 32+ archers: computed before this block, on its own tick.)
  if EngMain = 1 and (WkGrid = 2 or WkGrid = 4) and nArch > 32 and emN > 0 then
    emFar = 0
  elseif EngMain = 1 and WkGrid >= 1 and (worldTick mod 24 = 5 or emN = 0) then
    ' WkGrid: the same search on archer positions cached once (no host reads
    ' in the inner loop).
    for q = 0 to nArch - 1
      dgInfo(20928 + q) = obsX(acI(q))
      dgInfo(21056 + q) = obsY(acI(q))
    next
    emN = 0
    for q = 0 to nArch - 1
     if q mod engStr = 0 then
      emC = 0
      emAx = dgInfo(20928 + q)
      emAy = dgInfo(21056 + q)
      for q2 = 0 to nArch - 1
        if distance(dgInfo(20928 + q2), dgInfo(21056 + q2), emAx, emAy) <= engRr then
          emC = emC + 1
        end if
      next
      if emC > emN then
        emN = emC
        emX = emAx
        emY = emAy
      end if
     end if
    next
  elseif EngMain = 1 and (worldTick mod 24 = 5 or emN = 0) then
    emN = 0
    for q = 0 to nArch - 1
     if q mod engStr = 0 then
      emC = 0
      emAx = obsX(acI(q))
      emAy = obsY(acI(q))
      for q2 = 0 to nArch - 1
        if distance(obsX(acI(q2)), obsY(acI(q2)), emAx, emAy) <= engRr then
          emC = emC + 1
        end if
      next
      if emC > emN then
        emN = emC
        emX = emAx
        emY = emAy
      end if
     end if
    next
  end if
  emFar = 0
  if EngMain = 1 and fq >= 0 and emN > 0 then
    if distance(obsX(fq), obsY(fq), emX, emY) > EngR + 4 then
      emFar = 1
    end if
  end if
  if EngCat1 >= 1 then
    call rfEcOk()
  end if
  if fq >= 0 and bestC <= 12 and emFar = 0 then
    fxp = obsX(fq)
    fyp = obsY(fq)
    engEX = obsX(fe)
    engEY = obsY(fe)
    if EngMain = 1 and emN > 0 then
      fxp = emX
      fyp = emY
    end if
    egHp = 0
    for q = 0 to nArch - 1
      if distance(obsX(acI(q)), obsY(acI(q)), fxp, fyp) <= engRr then
        if EngHp = 1 then
          egHp = egHp + engU * obsHp(acI(q)) * 10 \ obsMaxHp(acI(q))
        else
          engOur = engOur + engU
        end if
      end if
    next
    engOur = engOur + (egHp + 5) \ 10
    call clerVal(fxp, fyp, engRr + 3)
    engOur = engOur + cvOut
    if TeamLT = 1 or TeamLT = 3 then
      call tcAllyW(fxp, fyp)
      engOur = engOur + tcA
    end if
    for qe = 0 to nEa - 1
      if distance(obsX(eaI(qe)), obsY(eaI(qe)), engEX, engEY) <= engRr then
        if EngW = 1 then
          call unitValueW(obsSub(eaI(qe)))
        else
          call unitValue(obsSub(eaI(qe)))
        end if
        engEn = engEn + uv
      end if
    next
    if EngCat1 >= 1 then
      call rfEcTw()
    else
    for qt = 0 to nEt - 1
      ' With EngCatMin+ Catapults along, towers are theirs to handle: units only.
      if etAlive(qt) = 1 and nCat < EngCatMin and distance(etX(qt), etY(qt), engEX, engEY) <= EngR + 3 then
        engEn = engEn + TowerEngV * engU
      end if
    next
    end if
  end if
  ' Enemy estimate: the largest recent count (held while we wait at the
  ' hold point, else forgotten after 8 s without a larger sighting).
  if engEn >= engMem then
    engMem = engEn
    engMemT = worldTick
  elseif engRet = 1 and TeamFix = 1 and worldTick - engMemT > 30 * tickRate then
    engMem = engMem * 3 \ 4
    engMemT = worldTick
  elseif engRet = 0 and worldTick - engMemT > 8 * tickRate then
    if EngMemD = 1 then
      ' Slow forgetting: a quarter per 8 s, never below what is visible.
      engMem = engMem * 3 \ 4
      if engMem < engEn then
        engMem = engEn
      end if
    else
      engMem = engEn
    end if
    engMemT = worldTick
  end if
  if EngCat1 >= 1 then
    call rfEcMem()
  end if
  engCut = engMem * EngRatio
  engAgain = engMem * (EngRatio + EngHyst)
  engMinOk = 1
  if EngW = 1 then
    ' fall back strictly below EngOut%: shift by one so <= works
    engCut = engMem * EngOut - 1
    engAgain = engMem * EngIn - 1
    if worldTick - engSwT < EngMinT * tickRate then
      engMinOk = 0
    end if
  end if
  if EngDwell = 1 then
    engCut = engCut - 1
    if worldTick - engSwT < EngMinT * tickRate then
      engMinOk = 0
    end if
  end if
  if engRet = 0 then
    if engEn > 0 and archGo = 1 and defendHome = 0 and fwdThr = 0 and engMinOk = 1 and engOur * 100 <= engCut and tdfGo = 0 then
      engRet = 1
      engSwT = worldTick
      egWt = 0
      call holdPoint(engEX, engEY)
      print "RUSH fall back ours "; engOur; " theirs "; engMem; " hold "; engHX; " "; engHY
      if RetCoh = 1 then
        print "RETFB arch "; nArch; " le "; nLe
      end if
      if (CoOp \ 32) mod 2 = 1 and coFN >= 3 and distance(coFX, coFY, engEX, engEY) <= 25 then
        ' CoOp 32: his field army is in this fight too: ping Fallback at its
        ' centre (Wave13 regroups on an allied Fallback near its formation).
        call tcPing(coFX, coFY, 4)
        print "COOP fallback ping his "; coFN; " at "; coFX; " "; coFY
      else
        call tcPing(engHX, engHY, 4)
      end if
    end if
  else
    nG = 0
    egHp = 0
    egWk = 0
    egHq = 0
    if EngMain = 1 and emN > 0 then
      for q = 0 to nArch - 1
        dq = distance(obsX(acI(q)), obsY(acI(q)), emX, emY)
        if dq <= engRr then
          if EngHp >= 1 then
            egHp = egHp + engU * obsHp(acI(q)) * 10 \ obsMaxHp(acI(q))
          else
            nG = nG + engU
          end if
          egHq = egHq + 1
        elseif dq <= EngWaitR then
          egWk = egWk + 1
        end if
      next
      nG = nG + (egHp + 5) \ 10
      call clerVal(emX, emY, engRr + 3)
      nG = nG + cvOut
      if TeamLT = 1 or TeamLT = 3 then
        call tcAllyW(emX, emY)
        nG = nG + tcA
      end if
    else
      for q = 0 to nArch - 1
        dq = distance(obsX(acI(q)), obsY(acI(q)), engHX, engHY)
        if dq <= engRr then
          if EngHp >= 1 then
            egHp = egHp + engU * obsHp(acI(q)) * 10 \ obsMaxHp(acI(q))
          else
            nG = nG + engU
          end if
          egHq = egHq + 1
        elseif dq <= EngWaitR then
          egWk = egWk + 1
        end if
      next
      nG = nG + (egHp + 5) \ 10
      if engOur > nG then
        nG = engOur
      end if
    end if
    pushed = 0
    for qe = 0 to nEa - 1
      if distance(obsX(eaI(qe)), obsY(eaI(qe)), engHX, engHY) <= 7 then
        pushed = 1
      end if
    next
    egGo = 0
    if nG * 100 > engAgain and engMinOk = 1 then
      egGo = 1
    end if
    ' Straggler wait: archers walking up join first (bounded by EngWait s).
    if egGo = 1 and EngWait > 0 and egWk * 100 >= 30 * egHq and egWk > 0 then
      if egWt = 0 then
        egWt = worldTick
        print "RUSH engage wait ours "; nG; " walking "; egWk; " theirs "; engMem
      end if
      if worldTick - egWt < EngWait * tickRate then
        egGo = 0
      end if
    end if
    if egGo = 1 then
      if RetCoh = 1 then
        call rcLog(1)
      end if
      engRet = 0
      engSwT = worldTick
      egWt = 0
      print "RUSH engage ours "; nG; " theirs "; engMem
      call tcPing(engEX, engEY, 1)
    elseif pushed = 1 and distance(engHX, engHY, fwdX, fwdY) > 4 then
      call holdPoint(engHX, engHY)
      print "RUSH fall back further ours "; nG; " theirs "; engMem; " hold "; engHX; " "; engHY
    end if
  end if
end if
if engRet = 1 and (defendHome = 1 or fwdThr > 0 or archGo = 0 or tdfGo > 0) then
  if RetCoh = 1 then
    call rcLog(2)
  end if
  engRet = 0
  print "RUSH hold cancelled (defend)"
end if
if engRet = 1 then
  gx = engHX
  gy = engHY
  ' ThrRet: per-cluster flee targets, every 1 s from 6 ticks after the fall
  ' back starts (mod 12 = 11: not the Engage block's decision).
  ' rtPlanA (clusters) then rtPlanB (flee points), on one decision: split over
  ' two decisions the stale clusters chose worse directions (fixture b/c/e).
  if ThrRet >= 1 and worldTick mod 12 = 11 then
    if ThrPair > 0 and nArch * nLe > ThrPair then
      ' too big a fight to plan: every archer walks to the hold point
      rtLast = -1
    elseif engSwT > rtPend or worldTick - rtPend >= 24 then
      call rtPlanA()
      call rtPlanB()
    end if
  end if
end if
' MarchRg (see the knob): gather a strung-out army on a long march.
dq = 0
if MarchRg = 1 and archGo = 1 and engRet = 0 and tMode = 0 and defendHome = 0 and fwdThr = 0 and rgOk = 0 and nArch >= 8 then
  dq = 1
end if
if dq = 0 and mrSt = 1 then
  mrSt = 0
  mrT = worldTick
  print "MARCH cancel"
end if
if dq = 1 and worldTick mod 24 = 5 then
  mrF = 99999
  for q = 0 to nArch - 1
    dm = distance(obsX(acI(q)), obsY(acI(q)), gx, gy)
    if dm < mrF then
      mrF = dm
    end if
  next
  if mrSt = 0 and worldTick - mrT > 20 * tickRate and mrF > 12 then
    ld = -1
    cx2 = nArch \ 12 + 1
    for q = 0 to nArch - 1
      if q mod cx2 = 0 then
        lx = obsX(acI(q))
        ly = obsY(acI(q))
        if distance(lx, ly, gx, gy) <= mrF + 40 then
          cy2 = 0
          for qa = 0 to nArch - 1
            if distance(obsX(acI(qa)), obsY(acI(qa)), lx, ly) <= 8 then
              cy2 = cy2 + 1
            end if
          next
          if cy2 > ld then
            ld = cy2
            mrX = lx
            mrY = ly
          end if
        end if
      end if
    next
    cy2 = 0
    for q = 0 to nArch - 1
      if distance(obsX(acI(q)), obsY(acI(q)), gx, gy) <= mrF + MrSpan then
        cy2 = cy2 + 1
      end if
    next
    if ld >= 0 and ld * 100 < 50 * cy2 then
      mrSt = 1
      mrT = worldTick
      print "MARCH gather "; mrX; " "; mrY; " group "; ld; " of "; cy2; " front "; mrF; " all "; nArch
    end if
  elseif mrSt = 1 then
    ld = 0
    cy2 = 0
    cx2 = distance(mrX, mrY, gx, gy) + MrSpan
    for q = 0 to nArch - 1
      lx = obsX(acI(q))
      ly = obsY(acI(q))
      if distance(lx, ly, gx, gy) <= cx2 then
        cy2 = cy2 + 1
        if distance(lx, ly, mrX, mrY) <= 10 then
          ld = ld + 1
        end if
      end if
    next
    if ld * 100 >= 75 * cy2 or worldTick - mrT > 25 * tickRate then
      print "MARCH go "; ld; " of "; cy2; " after "; (worldTick - mrT) \ tickRate
      mrSt = 0
      mrT = worldTick
    end if
  end if
end if
if mrSt = 1 then
  gx = mrX
  gy = mrY
end if
' CohLog: cohesion while marching (archers within 8 of their centroid).
if CohLog = 1 and worldTick mod 240 = 0 and archGo = 1 and engRet = 0 and tMode = 0 and defendHome = 0 and nArch >= 4 then
  lx = 0
  ly = 0
  for q = 0 to nArch - 1
    lx = lx + obsX(acI(q))
    ly = ly + obsY(acI(q))
  next
  lx = lx \ nArch
  ly = ly \ nArch
  ld = 0
  for q = 0 to nArch - 1
    if distance(obsX(acI(q)), obsY(acI(q)), lx, ly) <= 8 then
      ld = ld + 1
    end if
  next
  print "COH "; ld; " "; nArch; " rg "; rgOk; " mr "; mrSt; " d "; distance(lx, ly, gx, gy); " em "; emN
end if
if CohLog = 1 and worldTick mod 1440 = 720 then
  ld = 0
  for q = 0 to nEh - 1
    if ehAlive(q) = 1 then
      ld = ld + 1
    end if
  next
  print "GOAL "; gx; " "; gy; " tgt "; rTX; " "; rTY; " eh "; ld; " of "; nEh; " go "; archGo; " tm "; tMode; " er "; engRet; " dh "; defendHome; " wave "; waveOk; " ally "; allyGo; " aw "; awT; " ta "; taId; " px "; pxId
end if
' TeamLT 1/3 team wait: marching on our target while an allied group heading
' for the same target (S or M, at least half our weight) is 15+ farther from
' it, hold at a stage 22 short of it (14-32 out) until no slower ally is left,
' an ally enters (E, or H within 24 of it), or 40 s pass; once per target per
' 160 s. Every 24 ticks; the stage holds in between.
if (TeamLT = 1 or TeamLT = 3) and worldTick mod 24 = 4 and (TeamAct \ 2) mod 2 = 1 then
  tcK = 0
  if archGo = 1 and engRet = 0 and tMode = 0 and defendHome = 0 and fwdThr = 0 and allyGo = 0 and nArch >= 2 and lmW > 0 then
    if distance(gx, gy, rTX, rTY) <= 3 or dgInfo(28943) = 1 then
      dm = distance(lmX, lmY, rTX, rTY)
      if dm <= 32 and dm >= 14 then
        for tcO = 0 to 7
          if dgInfo(28872 + tcO) > 0 and worldTick - dgInfo(28872 + tcO) <= 6 * tickRate then
            if distance(dgInfo(28888 + tcO), dgInfo(28896 + tcO), rTX, rTY) <= 30 then
              tcA = distance(dgInfo(28904 + tcO), dgInfo(28912 + tcO), rTX, rTY)
              if dgInfo(28880 + tcO) = 2 or (dgInfo(28880 + tcO) = 3 and tcA <= 24) then
                tcK = -1
              elseif tcK = 0 and dgInfo(28880 + tcO) <> 3 and dgInfo(28920 + tcO) * 2 >= lmW and tcA > dm + 15 then
                tcK = 1
                tcN = tcO
              end if
            end if
          end if
        next
      end if
    end if
  end if
  if tcK = 1 and dgInfo(28943) = 0 then
    if dgInfo(28947) <> rTX * 1000 + rTY or worldTick - dgInfo(28944) > 160 * tickRate then
      dgInfo(28943) = 1
      dgInfo(28944) = worldTick
      dgInfo(28947) = rTX * 1000 + rTY
      dm = distance(lmX, lmY, rTX, rTY)
      dgInfo(28945) = rTX + (lmX - rTX) * 22 \ dm
      dgInfo(28946) = rTY + (lmY - rTY) * 22 \ dm
      print "TEAM wait for p "; tcN; " at "; dgInfo(28945); " "; dgInfo(28946); " target "; rTX; " "; rTY; " ours "; lmW; " his "; dgInfo(28920 + tcN)
    end if
  elseif dgInfo(28943) = 1 and (tcK <> 1 or worldTick - dgInfo(28944) > 40 * tickRate) then
    dgInfo(28943) = 0
    print "TEAM wait over "; tcK; " after "; (worldTick - dgInfo(28944)) \ tickRate
  end if
end if
if dgInfo(28943) = 1 then
  if archGo = 1 and engRet = 0 and tMode = 0 and defendHome = 0 and fwdThr = 0 and allyGo = 0 and tdfGo = 0 then
    gx = dgInfo(28945)
    gy = dgInfo(28946)
  else
    dgInfo(28943) = 0
    print "TEAM wait cancelled"
  end if
end if
' TeamLT 1/2 send: our state in his format, E/S/H every 3 s, M every 5 s,
' while the wave is out on an enemy target.
if (TeamLT = 1 or TeamLT = 2) and archGo = 1 and nArch >= 2 and defendHome = 0 and fwdThr = 0 and allyGo = 0 and worldTick - dgInfo(28936) >= 3 * tickRate then
  if distance(gx, gy, rTX, rTY) <= 3 or engRet = 1 or tMode >= 1 or mrSt = 1 or dgInfo(28943) = 1 then
    lmX = 0
    lmY = 0
    for q = 0 to nArch - 1
      lmX = lmX + obsX(acI(q))
      lmY = lmY + obsY(acI(q))
    next
    lmX = lmX \ nArch
    lmY = lmY \ nArch
    lmW = 194 * nArch + 300 * nCat
    dm = distance(lmX, lmY, rTX, rTY)
    tcK = 4
    if tMode = 2 and distance(tCX, tCY, rTX, rTY) <= 20 then
      tcK = 2
    elseif tMode = 1 and distance(tCX, tCY, rTX, rTY) <= 20 then
      tcK = 3
    elseif (engRet = 1 or dgInfo(28943) = 1) and dm <= 40 then
      tcK = 1
    elseif dm <= 20 then
      tcK = 2
    else
      ' coming: an ally staged/holding on our target waits for S, not M
      for tcO = 0 to 7
        if dgInfo(28872 + tcO) > 0 and worldTick - dgInfo(28872 + tcO) <= 6 * tickRate then
          if (dgInfo(28880 + tcO) = 1 or dgInfo(28880 + tcO) = 3) and distance(dgInfo(28888 + tcO), dgInfo(28896 + tcO), rTX, rTY) <= 30 then
            tcK = 1
          end if
        end if
      next
    end if
    if tcK <> 4 or worldTick - dgInfo(28936) >= 5 * tickRate then
      call tcSend(tcK)
    end if
  end if
end if

' TeamDef: the defence point wins over tower mode and marching goals.
if tdfGo > 0 and (tMode < 1 or (TwSafe \ 4) mod 2 = 0) then
  gx = tdfGX
  gy = tdfGY
end if
if distance(gx, gy, lastGx, lastGy) > 4 then
  if DebugOn = 1 then
    print "dbg goal "; gx; " "; gy; " tMode "; tMode; " archGo "; archGo; " defendHome "; defendHome; " fwdThr "; fwdThr; " nArch "; nArch
  end if
  lastGx = gx
  lastGy = gy
  ' Objective moved: every archer re-plans once.
  for q = 0 to nArch - 1
    kMode(acId(q) mod 1024) = 0
  next
end if
' Work budget: above ArchRR archers each is handled every other tick,
' above 2 * ArchRR every third tick.
rrMod = 1
if nArch > ArchRR then
  rrMod = 2
end if
if nArch > 2 * ArchRR then
  rrMod = 3
end if
if nArch > 3 * ArchRR then
  rrMod = 4
end if
' WkGrid 5 (= 1 + uniform interval extended, the card's option a): every
' (nArch \ ArchRR + 1)th tick above 4 * ArchRR (5th above 96, 6th at 120+).
if WkGrid = 5 and nArch > 4 * ArchRR then
  rrMod = nArch \ ArchRR + 1
end if
' Regroup (1 or 2): once enemy fighters (not workers) are seen within RgSee of our
' archers, the engaged archer nearest our hall is the anchor; archers within
' RgMax of it but more than RegroupR away walk to it before fighting, unless
' a melee enemy is within KiteGap (runs/basefight.py, mode 0g2). Enemy
' fighter positions: dgInfo(5872 + 2k), dgInfo(5873 + 2k).
' Regroup 2: not while gathering for or assaulting a tower (tMode >= 1).
' The anchor is refreshed every third tick.
rgOn = 0
if (Regroup = 1 or (Regroup = 2 and tMode = 0)) and engRet = 0 and nArch >= 2 then
  rgOn = 1
end if
if rgOn = 0 then
  rgOk = 0
end if
if rgOn = 1 and worldTick mod 3 = 0 then
  rgOk = 0
  nMlR = 0
  for qe = 0 to nLe - 1
    li = leI(qe)
    if capLg(12) = 0 then
      if obsKind(li) = 2 and nMlR >= 64 and (obsSub(li) = 1 or obsSub(li) = 4 or obsSub(li) >= 7) then
        capLg(12) = 1
        print "CAP Regroup melee list full (nMlR 64) t "; worldTick
      end if
    end if
    if obsKind(li) = 2 and nMlR < 64 then
      rgM = obsSub(li)
      if rgM = 1 or rgM = 4 or rgM = 7 or rgM = 8 or rgM = 9 then
        dgInfo(5872 + 2 * nMlR) = obsX(li)
        dgInfo(5873 + 2 * nMlR) = obsY(li)
        nMlR = nMlR + 1
      end if
    end if
  next
  ' RgGrid: bucket the fighters into 8-tile cells (a fighter within 8 of an
  ' archer lies in the 3 x 3 cells round it).
  rgGt = 2000000000
  if (RgGrid mod 2) = 1 and nMlR > 0 and mapSize <= 247 then
    rgGn = mapSize \ 8 + 1
    rgGt = worldTick * 64
    for rgM = 0 to nMlR - 1
      rgGs = (dgInfo(5873 + 2 * rgM) \ 8) * rgGn + dgInfo(5872 + 2 * rgM) \ 8
      rgNx(rgM) = rgHd(rgGs) - rgGt - 1
      rgHd(rgGs) = rgGt + rgM + 1
      if RgCheap = 1 then
        rgEx = dgInfo(5872 + 2 * rgM)
        rgEy = dgInfo(5873 + 2 * rgM)
        if rgNx(rgM) < 0 then
          rgLoX(rgGs) = rgEx
          rgHiX(rgGs) = rgEx
          rgLoY(rgGs) = rgEy
          rgHiY(rgGs) = rgEy
        else
          if rgEx < rgLoX(rgGs) then
            rgLoX(rgGs) = rgEx
          end if
          if rgEx > rgHiX(rgGs) then
            rgHiX(rgGs) = rgEx
          end if
          if rgEy < rgLoY(rgGs) then
            rgLoY(rgGs) = rgEy
          end if
          if rgEy > rgHiY(rgGs) then
            rgHiY(rgGs) = rgEy
          end if
        end if
      end if
    next
  end if
  ' RgCheap 1: the same anchor (nearest our hall, first in archer order on a
  ' tie): archers no nearer than the best so far are not searched, and cells
  ' are tested on their fighters' box first.
  if nMlR > 0 and RgCheap = 1 and rgGt < 2000000000 then
    rgBd = 99999
    for rgQ = 0 to nArch - 1
      rgN = acI(rgQ)
      if obsSub(rgN) = ArcherKind then
        rgEx = obsX(rgN)
        rgEy = obsY(rgN)
        rgD = distance(rgEx, rgEy, mainX, mainY)
        if rgD < rgBd then
          rgF = 0
          rgGb = rgEy \ 8 - 1
          while rgF = 0 and rgGb <= rgEy \ 8 + 1
            rgGa = rgEx \ 8 - 1
            while rgF = 0 and rgGa <= rgEx \ 8 + 1
              if rgGa >= 0 and rgGb >= 0 and rgGa < rgGn and rgGb < rgGn then
                rgGs = rgGb * rgGn + rgGa
                rgM = rgHd(rgGs) - rgGt - 1
                if rgM >= 0 then
                  if rgHiX(rgGs) >= rgEx - 8 and rgLoX(rgGs) <= rgEx + 8 and rgHiY(rgGs) >= rgEy - 8 and rgLoY(rgGs) <= rgEy + 8 then
                    ' Not a corner cell: the box edge that reaches the square is a fighter in reach.
                    if rgGa = rgEx \ 8 or rgGb = rgEy \ 8 then
                      rgF = 1
                    end if
                    while rgF = 0 and rgM >= 0
                      if distance(rgEx, rgEy, dgInfo(5872 + 2 * rgM), dgInfo(5873 + 2 * rgM)) <= 8 then
                        rgF = 1
                      end if
                      rgM = rgNx(rgM)
                    wend
                  end if
                end if
              end if
              rgGa = rgGa + 1
            wend
            rgGb = rgGb + 1
          wend
          if rgF = 1 then
            rgBd = rgD
            rgAx = rgEx
            rgAy = rgEy
            rgOk = 1
          end if
        end if
      end if
    next
  elseif nMlR > 0 then
    rgBd = 99999
    for rgQ = 0 to nArch - 1
      rgN = acI(rgQ)
      if obsSub(rgN) = ArcherKind then
        rgF = 0
        rgM = 0
        if rgGt < 2000000000 then
          rgEx = obsX(rgN)
          rgEy = obsY(rgN)
          rgGb = rgEy \ 8 - 1
          while rgF = 0 and rgGb <= rgEy \ 8 + 1
            rgGa = rgEx \ 8 - 1
            while rgF = 0 and rgGa <= rgEx \ 8 + 1
              if rgGa >= 0 and rgGb >= 0 and rgGa < rgGn and rgGb < rgGn then
                rgM = rgHd(rgGb * rgGn + rgGa) - rgGt - 1
                while rgF = 0 and rgM >= 0
                  if distance(rgEx, rgEy, dgInfo(5872 + 2 * rgM), dgInfo(5873 + 2 * rgM)) <= 8 then
                    rgF = 1
                  end if
                  rgM = rgNx(rgM)
                wend
              end if
              rgGa = rgGa + 1
            wend
            rgGb = rgGb + 1
          wend
          rgM = nMlR
        end if
        while rgF = 0 and rgM < nMlR
          if distance(obsX(rgN), obsY(rgN), dgInfo(5872 + 2 * rgM), dgInfo(5873 + 2 * rgM)) <= 8 then
            rgF = 1
          end if
          rgM = rgM + 1
        wend
        if rgF = 1 then
          rgD = distance(obsX(rgN), obsY(rgN), mainX, mainY)
          if rgD < rgBd then
            rgBd = rgD
            rgAx = obsX(rgN)
            rgAy = obsY(rgN)
            rgOk = 1
          end if
        end if
      end if
    next
  end if
end if
rfN = 0
' RfBatch: while the army is out, new archers wait at the rally point
' (fwdX, fwdY) and leave in batches of RfBatch (or after RfWait s) instead
' of walking to the goal one by one. dgInfo(16768 + id mod 1024) = id once
' released.
rfbGo = 0
if RfBatch > 0 then
  if archGo = 1 and defendHome = 0 and fwdThr = 0 and homeThr = 0 and engRet = 0 then
    rfbGo = 1
  end if
  rfbN = 0
  for q = 0 to nArch - 1
    sl = acId(q) mod 1024
    if dgInfo(16768 + sl) <> acId(q) then
      if rfbGo = 1 and obsSub(acI(q)) = ArcherKind and distance(obsX(acI(q)), obsY(acI(q)), fwdX, fwdY) <= 25 then
        rfbN = rfbN + 1
      else
        dgInfo(16768 + sl) = acId(q)
      end if
    end if
  next
  if rfbN = 0 then
    rfbT = worldTick
  elseif rfbN >= RfBatch or worldTick - rfbT > 40 * tickRate then
    print "MARCH batch "; rfbN
    for q = 0 to nArch - 1
      sl = acId(q) mod 1024
      if dgInfo(16768 + sl) <> acId(q) then
        dgInfo(16768 + sl) = acId(q)
        kMode(sl) = 0
      end if
    next
    rfbN = 0
    rfbT = worldTick
  end if
end if
' WkGrid 2: scheduled archer control above ArchRR archers (see the knob).
' The pass starts where the last decision's budget ran out (wsOff), so the
' archers left over then come first now.
wsN = 0
if (WkGrid = 2 or WkGrid = 3) and nArch > 0 then
  wsOff = wsOff mod nArch
end if
for gcQ = 0 to nArch - 1
 q = gcQ
 wsDo = 0
 if (WkGrid = 2 or WkGrid = 3) and wkHv = 1 then
  q = (gcQ + wsOff) mod nArch
  if capLg(13) = 0 then
    if wsN >= AlBudget then
      capLg(13) = 1
      print "CAP archer schedule budget used up (AlBudget), archers deferred t "; worldTick
    end if
  end if
  if wsN < AlBudget then
   gcD = dgInfo(19904 + acId(q) mod 1024)
   if (worldTick - gcD \ 2) >= 8 or (gcD mod 2 = 1 and (worldTick - gcD \ 2) >= 2) then
    wsDo = 1
    wsN = wsN + 1
    if wsN = AlBudget then
     wsOff = q + 1
    end if
   end if
  end if
 elseif (q + worldTick) mod rrMod = 0 then
  wsDo = 1
 end if
 ' IdSlot 1: the micro slot belongs to another live archer: no order for this one now.
 if IdSlot = 1 and wsDo = 1 then
   if fireId(acId(q) mod 1024) <> acId(q) and fireId(acId(q) mod 1024) <> 0 then
     if obsIndexOf(fireId(acId(q) mod 1024)) >= 0 then
       wsDo = 0
     end if
   end if
 end if
 if wsDo = 1 then
  id = acId(q)
  ai = acI(q)
  sl = id mod 1024
  if fireId(sl) <> id then
    if capLg(15) = 0 then
      if fireId(sl) <> 0 and obsIndexOf(fireId(sl)) >= 0 then
        capLg(15) = 1
        print "CAP archer slot (id mod 1024) taken from a live unit t "; worldTick
      end if
    end if
    fireId(sl) = id
    fireTick(sl) = -10000
    kMode(sl) = 0
    dgInfo(sl) = 0
    dgInfo(3688 + sl) = 0
    dgInfo(4712 + sl) = 0
  end if
  ready = worldTick - fireTick(sl) >= Cooldown
  if ready and obsState(ai) = 3 then
    fireTick(sl) = worldTick - 1
    ready = 0
  end if
  ' RaWind: inside the wind-up of the swing first seen at fireTick + 1?
  kWu = 0
  if RaWind > 0 and obsState(ai) = 3 and worldTick - fireTick(sl) < RaKiteW then
    kWu = 1
  end if
  ' RaWind 256: bits 2 and 4 still let an archer inside reach + 1 of a known armed tower move.
  kWr = kWu
  if kWu = 1 and RaWind >= 256 then
    if (RaWind \ 256) mod 2 = 1 and nEtLive > 0 then
      for kTq = 0 to nEt - 1
        if etAlive(kTq) = 1 then
          if distance(obsX(ai), obsY(ai), etX(kTq), etY(kTq)) <= etR(kTq) + 1 then
            kWr = 0
          end if
        end if
      next
    end if
  end if
  ' Rush Soldiers never kite: always attack-move.
  if obsSub(ai) = SoldierKind or obsSub(ai) >= 7 then
    ready = 1
  end if
  ' Nearest live enemy unit within 8 (see leI above; not nearestEnemy).
  ux = obsX(ai)
  uy = obsY(ai)
  ei = -1
  bestE = 9
  if WkGrid >= 2 then
    ' scan to 12 for the schedule's hot flag; the micro still sees only 8
    bestE = 13
  end if
  if WkGrid >= 1 and gcT < 2000000000 and (RgGrid \ 2) mod 2 = 1 then
    ' RgGrid 2: the archer's own cell first, then only the neighbour cells
    ' whose nearest tile is within bestE (Chebyshev; same enemy and ties).
    gcI = 9999
    gcCx = ux \ 12
    gcCy = uy \ 12
    for gcK = 0 to 9
      gcA = gcCx - 1 + (gcK - 1) mod 3
      gcB = gcCy - 1 + (gcK - 1) \ 3
      if gcK = 0 then
        gcA = gcCx
        gcB = gcCy
      end if
      gcM = 0
      if gcA < gcCx then
        gcM = ux - gcA * 12 - 11
      elseif gcA > gcCx then
        gcM = gcA * 12 - ux
      end if
      if gcB < gcCy then
        gcD = uy - gcB * 12 - 11
      elseif gcB > gcCy then
        gcD = gcB * 12 - uy
      else
        gcD = 0
      end if
      if gcD > gcM then
        gcM = gcD
      end if
      if gcK <> 5 and gcM <= bestE and gcA >= 0 and gcB >= 0 and gcA < gcN and gcB < gcN then
        gcS = dgInfo(17856 + gcB * gcN + gcA) - gcT - 1
        while gcS >= 0
          de = distance(ux, uy, dgInfo(19136 + gcS), dgInfo(19392 + gcS))
          if de < bestE then
            bestE = de
            gcI = gcS
          elseif de = bestE and gcS < gcI and gcI < 9999 then
            gcI = gcS
          end if
          gcS = dgInfo(18880 + gcS)
        wend
      end if
    next
    if gcI < 9999 then
      ei = leI(gcI)
    end if
  elseif WkGrid >= 1 and gcT < 2000000000 then
    ' Same enemy as the scan below (ties: the first in leI order).
    gcI = 9999
    for gcB = uy \ 12 - 1 to uy \ 12 + 1
      for gcA = ux \ 12 - 1 to ux \ 12 + 1
        if gcA >= 0 and gcB >= 0 and gcA < gcN and gcB < gcN then
          gcS = dgInfo(17856 + gcB * gcN + gcA) - gcT - 1
          while gcS >= 0
            de = distance(ux, uy, dgInfo(19136 + gcS), dgInfo(19392 + gcS))
            if de < bestE then
              bestE = de
              gcI = gcS
            elseif de = bestE and gcS < gcI and gcI < 9999 then
              gcI = gcS
            end if
            gcS = dgInfo(18880 + gcS)
          wend
        end if
      next
    next
    if gcI < 9999 then
      ei = leI(gcI)
    end if
  else
  for qe = 0 to nLe - 1
    li = leI(qe)
    de = distance(ux, uy, obsX(li), obsY(li))
    if de < bestE then
      bestE = de
      ei = li
    end if
  next
  end if
  if WkGrid >= 2 then
    ' Schedule: hot = an enemy within 12 now; then back to the micro's 8.
    dgInfo(19904 + sl) = worldTick * 2
    if ei >= 0 then
      dgInfo(19904 + sl) = worldTick * 2 + 1
    end if
    if bestE > 8 then
      bestE = 9
      ei = -1
    end if
  end if
  tDone = 0
  rfGo = 1
  r2Dt = 0
  if r2Sd = 1 then
    call r2Det(id)
  end if
  if engRet = 1 and RetFight = 1 and ei >= 0 and rfN < 10 then
    ' RetFight: a fighter on our heels (within 2) or standing between us
    ' and the hold point (within 6): turn and fight (normal micro) when the
    ' archers within 4 of us outnumber its group (within 4 of it, Knights
    ' and Catapults count 2); outnumbered and it blocks the way: step round it.
    if obsSub(ei) <> PeonKind and obsKind(ei) = 2 then
      rfWay = 0
      if distance(obsX(ei), obsY(ei), engHX, engHY) < distance(ux, uy, engHX, engHY) then
        rfWay = 1
      end if
      if bestE <= 2 or (rfWay = 1 and bestE <= 6) then
        rfN = rfN + 1
        rfO = 0
        for qa = 0 to nArch - 1
          if distance(obsX(acI(qa)), obsY(acI(qa)), ux, uy) <= 4 then
            rfO = rfO + 1
          end if
        next
        rfT = 0
        for qe = 0 to nLe - 1
          li = leI(qe)
          if obsSub(li) <> PeonKind and distance(obsX(li), obsY(li), obsX(ei), obsY(ei)) <= 4 then
            rfT = rfT + 1
            if obsSub(li) = KnightKind or obsSub(li) = CatapultKind then
              rfT = rfT + 1
            end if
          end if
        next
        if rfO > rfT then
          rfGo = 0
        elseif rfWay = 1 then
          ' Sidestep: 5 tiles across the line to the hold point, away from it.
          rdx = engHX - ux
          rdy = engHY - uy
          rdd = distance(ux, uy, engHX, engHY)
          if rdd < 1 then
            rdd = 1
          end if
          rdx = (rdx * 5) \ rdd
          rdy = (rdy * 5) \ rdd
          rpx2 = ux - rdy
          rpy2 = uy + rdx
          if distance(rpx2, rpy2, obsX(ei), obsY(ei)) < distance(ux + rdy, uy - rdx, obsX(ei), obsY(ei)) then
            rpx2 = ux + rdy
            rpy2 = uy - rdx
          end if
          if kMode(sl) <> 9 or obsIdle(ai) = 1 then
            discardResult = moveUnit(id, rpx2, rpy2)
            kMode(sl) = 9
          end if
          rfGo = 2
          tDone = 1
        end if
      end if
    end if
  end if
  if engRet = 1 and rfGo = 1 and r2Dt = 0 then
    ' Falling back: walk (no attack-move) to the hold point; at it, the
    ' normal micro below fights whatever follows.
    ' ThrRet: this archer's cluster may have a flee point instead (rtPlanB).
    rtGx = engHX
    rtGy = engHY
    rtM = 0
    if ThrRet >= 1 and rtLast >= engSwT then
      if rtA(sl) \ 16 = rtLast then
        rtK = rtA(sl) mod 16
        if rtA(7009 + rtK * 16) = 1 then
          rtGx = rtA(7007 + rtK * 16)
          rtGy = rtA(7008 + rtK * 16)
          rtM = 1
        end if
      end if
    end if
    if distance(ux, uy, rtGx, rtGy) > 3 then
      twQ = -1
      if (TowerRet >= 1 or ThrRet >= 1) and nEtLive > 0 then
        twX = rtGx
        twY = rtGy
        call twWay()
      end if
      if twQ >= 0 then
        ' round a tower: re-issue when the waypoint moved (dgInfo = x * 256 + y)
        if kMode(sl) <> 11 or obsIdle(ai) = 1 or distance(twX, twY, dgInfo(28960 + sl) \ 256, dgInfo(28960 + sl) mod 256) > 2 then
          discardResult = moveUnit(id, twX, twY)
          kMode(sl) = 11
          dgInfo(28960 + sl) = twX * 256 + twY
          if TowerRet = 2 then
            print "TWRET "; id; " at "; ux; " "; uy; " tower "; etX(twQ); " "; etY(twQ); " way "; twX; " "; twY; " hold "; rtGx; " "; rtGy
          end if
        end if
      elseif rtM = 1 then
        ' flee point: re-issue when it moved (rtA 1024 + slot = x * 256 + y)
        if kMode(sl) <> 12 or obsIdle(ai) = 1 or distance(rtGx, rtGy, rtA(1024 + sl) \ 256, rtA(1024 + sl) mod 256) > 2 then
          discardResult = moveUnit(id, rtGx, rtGy)
          kMode(sl) = 12
          rtA(1024 + sl) = rtGx * 256 + rtGy
        end if
      elseif kMode(sl) <> 6 or obsIdle(ai) = 1 then
        discardResult = moveUnit(id, engHX, engHY)
        kMode(sl) = 6
      end if
      tDone = 1
    elseif ei >= 0 then
      ' At the hold point: only answer enemies that come into range.
      if distance(ux, uy, obsX(ei), obsY(ei)) > 5 then
        ei = -1
      end if
    end if
  end if
  if rgOk = 1 and tDone = 0 and obsSub(ai) = ArcherKind and r2Dt = 0 then
    rgD = distance(ux, uy, rgAx, rgAy)
    if rgD > RegroupR and rgD <= 12 then
      rgF = 0
      if ei >= 0 then
        if obsKind(ei) = 2 and distance(ux, uy, obsX(ei), obsY(ei)) <= KiteGap then
          rgM = obsSub(ei)
          if rgM = 0 or rgM = 1 or rgM = 4 or rgM = 7 or rgM = 8 or rgM = 9 then
            rgF = 1
          end if
        end if
      end if
      if rgF = 0 then
        if (kMode(sl) <> 8 or obsIdle(ai) = 1 or worldTick mod 12 = 0) and (kWr = 0 or (RaWind \ 2) mod 2 = 0) then
          discardResult = moveUnit(id, rgAx, rgAy)
          kMode(sl) = 8
        end if
        tDone = 1
      end if
    end if
  end if
  ' Archer dodge (ArchDodge): dgInfo = dodge tick * 1024 + last HP.
  if obsSub(ai) = ArcherKind then
    dgTk = dgInfo(sl) \ 1024
    dgHp = dgInfo(sl) mod 1024
    hpNow = obsHp(ai)
    if ArchDodge = 1 and tDone = 0 and ei >= 0 and dgHp > 0 and hpNow < dgHp and (kWr = 0 or (RaWind \ 4) mod 2 = 0) then
      if obsKind(ei) = 2 and obsSub(ei) = ArcherKind and worldTick - dgTk >= 12 + 48 and hpNow * 100 <= obsMaxHp(ai) * 70 then
        dgTk = worldTick
        ddx = ux - obsX(ei)
        ddy = uy - obsY(ei)
        dd = distance(ux, uy, obsX(ei), obsY(ei))
        if dd < 1 then
          dd = 1
          ddx = 0 - side
        end if
        moved = 0
        call tryStep(id, ux + ddx * 3 \ dd, uy + ddy * 3 \ dd)
        if moved = 0 then
          call stepAway(id, ux, uy, obsX(ei), obsY(ei))
        end if
        kMode(sl) = 7
        nDodge = nDodge + 1
      end if
    end if
    if hpNow > 1023 then
      hpNow = 1023
    end if
    dgInfo(sl) = dgTk * 1024 + hpNow
    if dgTk > 0 and worldTick - dgTk < 12 then
      tDone = 1
    elseif kMode(sl) = 7 then
      kMode(sl) = 0
    end if
  end if
  if tMode >= 1 and tDone = 0 and r2Dt = 0 then
    dT = distance(ux, uy, tCX, tCY)
    kite = 0
    ufight = 0
    if ei >= 0 then
      if obsSub(ei) <> PeonKind and distance(ux, uy, obsX(ei), obsY(ei)) <= 5 then
        ufight = 1
      end if
    end if
    if ei >= 0 and ready = 0 and obsKind(ei) = 2 then
      esub = obsSub(ei)
      if esub = 0 or esub = 1 or esub = 4 or esub = 7 or esub = 8 or esub = 9 then
        if distance(ux, uy, obsX(ei), obsY(ei)) <= KiteGap then
          kite = 1
        end if
      end if
    end if
    if kite = 0 then
      sgOut = 0
      if tMode = 1 then
        if SgCalm = 1 then
          for qt = 0 to sgNt - 1
            if distance(ux, uy, sgTw(qt * 3), sgTw(qt * 3 + 1)) <= sgTw(qt * 3 + 2) + 1 then
              sgOut = 1
            end if
          next
        elseif dT <= 9 then
          sgOut = 1
        end if
      end if
      if sgOut = 1 and SgCalm = 1 then
        ' Inside reach + 1 of a tower near the target: walk out to the staging
        ' point round towers (re-issued when the waypoint moves).
        twX = tSX
        twY = tSY
        call twWay()
        if kMode(sl) <> 14 or obsIdle(ai) = 1 or distance(twX, twY, dgInfo(28960 + sl) \ 256, dgInfo(28960 + sl) mod 256) > 2 then
          discardResult = moveUnit(id, twX, twY)
          kMode(sl) = 14
          dgInfo(28960 + sl) = twX * 256 + twY
        end if
        tDone = 1
      elseif sgOut = 1 then
        ' In (or at the edge of) tower reach while gathering: walk out.
        if kMode(sl) <> 5 or obsIdle(ai) = 1 then
          discardResult = moveUnit(id, tSX, tSY)
          kMode(sl) = 5
        end if
        tDone = 1
      elseif tMode = 2 and (dT <= 16 or dT <= sgAsR) and ufight = 0 then
        ' Assault: the whole group focus-fires the tower (enemy troops
        ' within 5 are fought first by the normal micro below).
        tgt = tId
        if tVis = 0 then
          tgt = -1000
        end if
        if repId <> 0 then
          if repSafe = 1 or distance(ux, uy, repX, repY) <= 4 then
            tgt = repId
          end if
        end if
        a2 = dgInfo(3688 + sl)
        vq = -1
        if TowerSpots = 1 and spN > 0 and a2 \ 256 = spEp and a2 mod 256 >= 1 then
          vq = a2 mod 256 - 1
        end if
        if vq >= 0 then
          vx = dgInfo(2080 + vq)
          vy = dgInfo(2208 + vq)
          if distance(ux, uy, vx, vy) > 1 then
            tgt = -1 - vq
          end if
        end if
        if kMode(sl) <> 4 or obsIdle(ai) = 1 or dgInfo(4712 + sl) <> tgt then
          if tgt = -1000 then
            discardResult = attackMove(id, tCX, tCY)
          elseif tgt < 0 then
            discardResult = moveUnit(id, vx, vy)
          else
            discardResult = attackUnit(id, tgt)
          end if
          dgInfo(4712 + sl) = tgt
          kMode(sl) = 4
        end if
        tDone = 1
      elseif ei >= 0 and tMode = 1 then
        ' Gathering: ignore enemies standing under the tower.
        if SgLog = 1 then
          sgEx = obsX(ei)
          sgEy = obsY(ei)
        end if
        if SgCalm = 1 then
          ' ... under any tower near the target, unless already in our range.
          if distance(ux, uy, obsX(ei), obsY(ei)) > 4 then
            sgEx = obsX(ei)
            sgEy = obsY(ei)
            for qt = 0 to sgNt - 1
              if distance(sgEx, sgEy, sgTw(qt * 3), sgTw(qt * 3 + 1)) <= sgTw(qt * 3 + 2) + 2 then
                ei = -1
              end if
            next
          end if
        elseif distance(obsX(ei), obsY(ei), tCX, tCY) <= 8 then
          ei = -1
        end if
        if SgLog = 1 and ei < 0 then
          sgIgn = sgIgn + 1
          sgIgP = sgEx * 256 + sgEy
        end if
      end if
    end if
  end if
  if tDone = 1 then
    tDone = 0
  elseif ei < 0 or archGo = 0 then
    rpx2 = gx
    rpy2 = gy
    if r2Dt = 1 then
      rpx2 = r2Hx
      rpy2 = r2Hy
    end if
    if rfbGo = 1 then
      if dgInfo(16768 + sl) <> id then
        rpx2 = fwdX
        rpy2 = fwdY
      end if
    end if
    if (kMode(sl) <> 3 or obsIdle(ai) = 1) and (obsState(ai) <> 3 or (RaWind \ 128) mod 2 = 0) then
      if distance(ux, uy, rpx2, rpy2) <= 3 then
        kMode(sl) = 3
      else
        discardResult = attackMove(id, rpx2, rpy2)
        kMode(sl) = 3
      end if
    end if
  else
    tgDo = 0
    if tgA = 1 and engRet = 0 and obsSub(ai) = ArcherKind then
      call tgPick(ux, uy)
    end if
    if tgDo = 1 then
      ' TgtPri: explicit order (re-issued only when the target changes).
      tgId = obsId(tgTi)
      if (kMode(sl) <> 13 or obsIdle(ai) = 1 or dgInfo(4712 + sl) <> tgId) and (kWu = 0 or (RaWind \ 512) mod 2 = 0) and (obsState(ai) <> 3 or (RaWind \ 1024) mod 2 = 0) then
        discardResult = attackUnit(id, tgId)
        if tgD = 1 then
          print "TGT "; id; " at "; ux; " "; uy; " -> sub "; obsSub(tgTi); " at "; obsX(tgTi); " "; obsY(tgTi); " d "; distance(ux, uy, obsX(tgTi), obsY(tgTi)); " was "; kMode(sl)
        end if
        kMode(sl) = 13
        dgInfo(4712 + sl) = tgId
      end if
    else
    ex = obsX(ei)
    ey = obsY(ei)
    d = distance(ux, uy, ex, ey)
    esub = obsSub(ei)
    melee = 0
    if obsKind(ei) = 2 then
      if esub = 0 or esub = 1 or esub = 4 or esub = 7 or esub = 8 or esub = 9 then
        melee = 1
      end if
    end if
    moved = 0
    if TgStep = 1 then
      call rfTgStep()
    end if
    if moved = 1 then
      discardResult = moveUnit(id, ddx, ddy)
      kMode(sl) = 15
    elseif ready = 0 and melee = 1 and d <= KiteGap then
      if (kMode(sl) <> 2 or obsIdle(ai) = 1) and (kWu = 0 or RaWind mod 2 = 0) then
        call stepAway(id, ux, uy, ex, ey)
        kMode(sl) = 2
      end if
    elseif ready then
      if moved = 2 then
        ' TgStep: still walking into reach (attack-move now would take the
        ' building again).
      elseif kMode(sl) <> 1 or obsIdle(ai) = 1 then
        discardResult = attackMove(id, ex, ey)
        kMode(sl) = 1
      end if
    else
      if kMode(sl) = 2 and obsIdle(ai) = 1 then
        kMode(sl) = 0
      end if
      if (kMode(sl) = 0 or kMode(sl) = 3 or kMode(sl) = 8 or kMode(sl) = 13) and (kWu = 0 or (RaWind \ 32) mod 2 = 0) and (obsState(ai) <> 3 or (RaWind \ 64) mod 2 = 0) then
        discardResult = attackMove(id, ex, ey)
        kMode(sl) = 1
      end if
    end if
    end if
  end if
 end if
next

' ---------------------------------------------------------------- catapults
' In tower mode (archers holding the staging point out of the tower's
' range) each catapult walks to the staging point, then attacks the tower
' from there (range 8). Otherwise: trail 3 tiles behind the archers.
catEsc = 0
if nCat > 0 then
  ccx = 0
  ccy = 0
  for q = 0 to nCat - 1
    ccx = ccx + obsX(catI(q))
    ccy = ccy + obsY(catI(q))
  next
  ccx = ccx \ nCat
  ccy = ccy \ nCat
  tq = -1
  ' Only with an escort: TowerRegroup+ archers at the staging point.
  if AntiTower = 1 and tMode >= 1 and tTi >= 0 and nS >= TowerRegroup then
    tq = tTi
  end if
  if tq >= 0 then
    catEsc = 1
    catEX = ccx
    catEY = ccy
  end if
  ' Siege log: first catapult within 8 of the staging point (prints only).
  if tMode >= 1 and sgCatA = 0 then
    for q = 0 to nCat - 1
      if sgCatA = 0 and distance(obsX(catI(q)), obsY(catI(q)), tSX, tSY) <= 8 then
        sgCatA = 1
        print "RUSH siege cats at stage "; (worldTick - sgGT) \ tickRate; " s"
      end if
    next
  end if
end if
if nCat > 0 and worldTick mod 12 = 7 then
  ' SgCatRet: unescorted catapults with a threat near walk back (sgCr 1).
  sgCr = 0
  sgCrN = 0
  if SgCatRet = 1 then
    sgEn = 0
    for q = 0 to nArch - 1
      if distance(obsX(acI(q)), obsY(acI(q)), ccx, ccy) <= 8 then
        sgEn = sgEn + 1
      end if
    next
    if sgEn < SgEsc then
      sgThr = 0
      for qe = 0 to nLe - 1
        li = leI(qe)
        if obsKind(li) = 2 and obsSub(li) <> PeonKind then
          if distance(obsX(li), obsY(li), ccx, ccy) <= 9 then
            sgThr = 1
          end if
        end if
      next
      for qt = 0 to nEt - 1
        if etAlive(qt) = 1 and tq < 0 then
          if distance(etX(qt), etY(qt), ccx, ccy) <= etR(qt) + 2 then
            sgThr = 1
          end if
        end if
      next
      if sgThr = 1 then
        if sgCrT = 0 then
          print "RUSH cat back escort "; sgEn; " at "; ccx; " "; ccy
          sgCrN = 1
        end if
        sgCrT = worldTick
      end if
    end if
    if sgCrT > 0 then
      if worldTick - sgCrT < 45 * tickRate and sgEn < SgEsc + 3 and defendHome = 0 then
        sgCr = 1
        sgCrX = fwdX
        sgCrY = fwdY
        if engRet = 1 then
          sgCrX = engHX
          sgCrY = engHY
        end if
      else
        sgCrT = 0
      end if
    end if
  end if
  cxa = fwdX
  cya = fwdY
  if nArch > 0 then
    cxa = 0
    cya = 0
    for q = 0 to nArch - 1
      cxa = cxa + obsX(acI(q))
      cya = cya + obsY(acI(q))
    next
    cxa = cxa \ nArch - side * 3
    cya = cya \ nArch
  end if
  catNew = 0
  if CatRally = 1 and tq < 0 then
    ' Raw staging point (catRX, catRY).
    catRX = gx
    catRY = gy
    if engRet = 1 then
      catRX = engHX
      catRY = engHY
    elseif archGo = 1 and defendHome = 0 and fwdThr = 0 and nArch > 0 then
      catLd = -1
      catPX = 99999
      for q = 0 to nArch - 1
        dm = distance(obsX(acI(q)), obsY(acI(q)), gx, gy)
        if dm < catPX then
          catPX = dm
          catLd = acI(q)
        end if
      next
      crLx = 0
      crLy = 0
      catPY = 0
      for q = 0 to nArch - 1
        if distance(obsX(acI(q)), obsY(acI(q)), obsX(catLd), obsY(catLd)) <= 8 then
          crLx = crLx + obsX(acI(q))
          crLy = crLy + obsY(acI(q))
          catPY = catPY + 1
        end if
      next
      crLx = crLx \ catPY
      crLy = crLy \ catPY
      ' CatLead: a lone straggler or scout is not the lead group.
      if CatLead = 1 then
        clMinN = nArch \ 4
        if clMinN < 3 then
          clMinN = 3
        end if
        if catPY < clMinN then
          if EngMain = 1 and emN >= clMinN then
            crLx = emX
            crLy = emY
          else
            crLx = cxa + side * 3
            crLy = cya
          end if
        end if
      end if
      ' CatBack tiles back toward the forward rally (or home when at it).
      catRX = fwdX
      catRY = fwdY
      dm = distance(crLx, crLy, fwdX, fwdY)
      if dm <= CatBack then
        catRX = mainX
        catRY = mainY
        dm = distance(crLx, crLy, mainX, mainY)
      end if
      if dm > CatBack then
        catRX = crLx + ((catRX - crLx) * CatBack) \ dm
        catRY = crLy + ((catRY - crLy) * CatBack) \ dm
      else
        catRX = crLx
        catRY = crLy
      end if
    end if
    if SgCatFwd = 1 and engRet = 0 and defendHome = 0 and homeThr = 0 then
      if tMode >= 1 then
        ' Gathering (escort not staged yet): straight to the staging point.
        catRX = tSX
        catRY = tSY
      elseif sgST > 0 then
        sgOk = 0
        if worldTick - sgST < SgCatT * tickRate then
          sgOk = 1
        end if
        for qt = 0 to nEt - 1
          if etAlive(qt) = 1 then
            if distance(etX(qt), etY(qt), sgSX, sgSY) <= 24 then
              sgOk = 1
            end if
          end if
        next
        ' The last staging point, unless the rally is already nearer the enemy.
        if sgOk = 1 and distance(catRX, catRY, rTX, rTY) > distance(sgSX, sgSY, rTX, rTY) then
          catRX = sgSX
          catRY = sgSY
        end if
      end if
    end if
    if catGX = 0 and catGY = 0 then
      catGX = catRX
      catGY = catRY
      catNew = 1
    end if
    if distance(catRX, catRY, catGX, catGY) > 6 then
      if distance(catRX, catRY, mainX, mainY) < distance(catGX, catGY, mainX, mainY) then
        catGX = catRX
        catGY = catRY
        catNew = 1
        catHome = 1
        catPT = 0
      elseif catPT = 0 then
        catPT = worldTick
      elseif worldTick - catPT >= 5 * tickRate then
        catGX = catRX
        catGY = catRY
        catNew = 1
        catHome = 0
        catPT = 0
      end if
    else
      catPT = 0
      ' Small drift: follow it (keeps the point with a slowly moving army).
      if distance(catRX, catRY, catGX, catGY) > 2 then
        if CatHomeFix = 1 then
          call rfCatHome()
        end if
        catGX = catRX
        catGY = catRY
      end if
    end if
    if DebugOn = 1 and catNew = 1 then
      print "CAT rally "; catGX; " "; catGY; " home "; catHome; " engRet "; engRet
    end if
  end if
  if CatFirst + CatNoLead > 0 then
    call r2CatPrep()
  end if
  for q = 0 to nCat - 1
    ci = catI(q)
    bmSkip = 0
    if CatBomb = 1 then
      if dgInfo(14384 + (catId(q) mod 1024)) > worldTick then
        bmSkip = 1
      end if
    end if
    tgCid = 0
    tgCs = catId(q) mod 1024
    sx = 1
    if CatHomeFix = 1 then
      call rfCatWU(ci)
    end if
    if tgC = 1 and tq < 0 and bmSkip = 0 and engRet = 0 and catHome = 0 and sgCr = 0 then
      call tgCatPick(ci)
    end if
    if CatFirst + CatNoLead > 0 then
      call r2CatQ(ci)
    end if
    if bmSkip = 1 then
      ' In a volley (CatBomb): the bombard controller below moves it.
    elseif sgCr = 1 then
      ' SgCatRet: walk back to the hold / forward rally.
      if obsIdle(ci) = 1 or worldTick mod 48 = 7 or sgCrN = 1 then
        if distance(obsX(ci), obsY(ci), sgCrX, sgCrY) > 3 then
          discardResult = moveUnit(catId(q), sgCrX, sgCrY)
        end if
      end if
      tgCt(tgCs) = 1
    elseif tgCid <> 0 then
      ' TgtPri 4: a building in reach and no fighter close: shoot it.
      if (tgCt(tgCs) <> tgCid or obsIdle(ci) = 1) and sx = 1 then
        discardResult = attackUnit(catId(q), tgCid)
        if tgD = 1 then
          print "TGT cat "; catId(q); " at "; obsX(ci); " "; obsY(ci); " -> bldg "; tgCid; " d "; tgBd
        end if
        tgCt(tgCs) = tgCid
      end if
    elseif tq >= 0 then
      sy = 0
      if CatHomeFix = 1 then
        call rfCatTw(ci)
      end if
      if obsIdle(ci) = 1 or worldTick mod 48 = 7 or sy = 1 then
        dm = distance(obsX(ci), obsY(ci), etX(tq), etY(tq))
        if etSeen(tq) = 1 and dm <= 10 then
          discardResult = attackUnit(catId(q), etId(tq))
        elseif distance(obsX(ci), obsY(ci), tSX, tSY) <= 4 or dm <= 12 then
          ' Unseen from the staging point: close to 7 tiles (inside our
          ' range 8, outside the tower's 6) so it comes into sight.
          if dm < 1 then
            dm = 1
          end if
          moved = 0
          if (TwSafe \ 8) mod 2 = 1 then
            call tryStep(catId(q), etX(tq) + (obsX(ci) - etX(tq)) * 8 \ dm, etY(tq) + (obsY(ci) - etY(tq)) * 8 \ dm)
            if moved = 0 then
              call tryStep(catId(q), etX(tq) + (obsX(ci) - etX(tq)) * 7 \ dm, etY(tq) + (obsY(ci) - etY(tq)) * 7 \ dm)
            end if
          else
            call tryStep(catId(q), etX(tq) + (obsX(ci) - etX(tq)) * 7 \ dm, etY(tq) + (obsY(ci) - etY(tq)) * 7 \ dm)
            if moved = 0 then
              call tryStep(catId(q), etX(tq) + (obsX(ci) - etX(tq)) * 6 \ dm, etY(tq) + (obsY(ci) - etY(tq)) * 6 \ dm)
            end if
            if moved = 0 then
              discardResult = moveUnit(catId(q), etX(tq), etY(tq))
            end if
          end if
        else
          discardResult = moveUnit(catId(q), tSX, tSY)
        end if
      end if
    elseif r2Bk = 1 then
      ' CatNoLead: ahead of the archers with nothing to shoot: back behind them.
      call r2CatBack(q, ci)
    elseif CatRally = 1 then
      if tgCt(tgCs) <> 0 then
        ' TgtPri 4 order ended (threat, or nothing in reach): back to the rally.
        tgCt(tgCs) = 0
        if catHome = 1 then
          discardResult = moveUnit(catId(q), catGX, catGY)
        else
          discardResult = attackMove(catId(q), catGX, catGY)
        end if
      elseif catNew = 1 or obsIdle(ci) = 1 or worldTick mod 48 = 7 then
        if distance(obsX(ci), obsY(ci), catGX, catGY) > 2 then
          if catHome = 1 then
            discardResult = moveUnit(catId(q), catGX, catGY)
          else
            discardResult = attackMove(catId(q), catGX, catGY)
          end if
        end if
      end if
    elseif obsIdle(ci) = 1 or worldTick mod 48 = 7 then
      if distance(obsX(ci), obsY(ci), cxa, cya) > 3 then
        discardResult = attackMove(catId(q), cxa, cya)
      end if
    end if
  next
end if

' ---------------------------------------------------------------- bombard
' CatBomb 1: blanket volleys at enemy unit clumps (see the knob notes). State
' per catapult in dgInfo (ranges at the DIM). bmVol 0 idle, 1 approaching,
' 2 fire orders going out.
if CatBomb = 1 and nCat > 0 then
  for q = 0 to nCat - 1
    bmS = catId(q) mod 1024
    if dgInfo(15408 + bmS) <> catId(q) then
      ' New catapult: ready now; no automatic fire (BmHold).
      dgInfo(15408 + bmS) = catId(q)
      dgInfo(8240 + bmS) = worldTick
      dgInfo(9264 + bmS) = 0
      dgInfo(12336 + bmS) = 0
      dgInfo(13360 + bmS) = 0
      dgInfo(14384 + bmS) = 0
      if BmHold = 1 then
        discardResult = setHoldFire(catId(q), 1)
      end if
    end if
  next
  if bmVol = 2 then
    ' Staggered fire orders, then cancel the bombard once every stone is away.
    bmAll = 1
    for q = 0 to nCat - 1
      bmS = catId(q) mod 1024
      if dgInfo(9264 + bmS) > 0 then
        dgInfo(14384 + bmS) = worldTick + 12
        if dgInfo(12336 + bmS) = 0 then
          if worldTick >= dgInfo(9264 + bmS) then
            discardResult = attackGround(catId(q), dgInfo(10288 + bmS), dgInfo(11312 + bmS))
            dgInfo(12336 + bmS) = 1
            dgInfo(13360 + bmS) = worldTick
            dgInfo(8240 + bmS) = worldTick + 190
          else
            bmAll = 0
          end if
        end if
      end if
    next
    if bmAll = 1 and worldTick >= bmLast + 3 + 20 + 14 then
      for q = 0 to nCat - 1
        bmS = catId(q) mod 1024
        if dgInfo(9264 + bmS) > 0 then
          discardResult = moveUnit(catId(q), obsX(catI(q)), obsY(catI(q)))
          dgInfo(9264 + bmS) = 0
          dgInfo(12336 + bmS) = 0
          dgInfo(14384 + bmS) = 0
        end if
      next
      bmVol = 0
      bmPend = 1
    end if
  end if
  ' Volley result 2 s after landing: clump members dead or out of sight.
  if bmPend = 1 and worldTick >= bmLand + 48 then
    bmPend = 0
    bmGone = 0
    for q = 0 to bmVicN - 1
      bmVi = obsIndexOf(dgInfo(16496 + q))
      bmG1 = 1
      if bmVi >= 0 then
        if obsKind(bmVi) = 2 and obsHp(bmVi) > 0 then
          bmG1 = 0
        end if
      end if
      bmGone = bmGone + bmG1
    next
    bmNear = 0
    for q = 0 to nLe - 1
      if distance(obsX(leI(q)), obsY(leI(q)), bmCxi, bmCyi) <= BmClumpR then
        bmNear = bmNear + 1
      end if
    next
    bmTot = bmTot + 1
    bmKill = bmKill + bmGone
    if BmLog >= 1 then
      print "RUSH volley result n "; bmN; " pattern "; bmPat; " before "; bmVicN; " gone "; bmGone; " near after "; bmNear; " total "; bmTot; " gone "; bmKill
    end if
  end if
  if tq >= 0 and bmVol = 1 then
    bmVol = 0
  end if
  if bmVol <= 1 and tq < 0 and worldTick mod 6 = 1 then
    for q = 0 to nCat - 1
      dgInfo(16432 + q) = -1
      dgInfo(16448 + q) = 0
    next
    ' Zone: live enemy units near our catapults' centre.
    bmNZ = 0
    for q = 0 to nLe - 1
      if bmNZ < 64 then
        if distance(obsX(leI(q)), obsY(leI(q)), ccx, ccy) <= 12 + 6 then
          dgInfo(16560 + bmNZ) = leI(q)
          bmNZ = bmNZ + 1
        end if
      end if
    next
    ' Densest clump: at most ~16 sampled centres, members from the whole zone.
    bmBest = 0
    if bmNZ >= BmClumpMin then
      bmZs = 1 + bmNZ \ 16
      bmZa = 0
      while bmZa < bmNZ
        bmVi = dgInfo(16560 + bmZa)
        bmCn = 0
        for bmZb = 0 to bmNZ - 1
          bmVj = dgInfo(16560 + bmZb)
          if distance(obsX(bmVi), obsY(bmVi), obsX(bmVj), obsY(bmVj)) <= BmClumpR then
            bmCn = bmCn + 1
          end if
        next
        if bmCn > bmBest then
          bmBest = bmCn
          bmBQ = bmVi
        end if
        bmZa = bmZa + bmZs
      wend
    end if
    bmFf = 0
    bmNearC = 0
    bmReady = 0
    if bmBest >= BmClumpMin then
      bmCx = 0
      bmCy = 0
      bmPlN = 0
      for bmZb = 0 to bmNZ - 1
        bmVj = dgInfo(16560 + bmZb)
        if distance(obsX(bmBQ), obsY(bmBQ), obsX(bmVj), obsY(bmVj)) <= BmClumpR then
          bmCx = bmCx + obsX(bmVj)
          bmCy = bmCy + obsY(bmVj)
          if bmPlN < 32 then
            dgInfo(16528 + bmPlN) = obsId(bmVj)
            bmPlN = bmPlN + 1
          end if
        end if
      next
      bmCx = bmCx / bmBest + 1 / 2
      bmCy = bmCy / bmBest + 1 / 2
      call bmToi(bmCx)
      bmCxi = bmI
      call bmToi(bmCy)
      bmCyi = bmI
      ' Friendly fire: our own units near the clump centre hold the volley.
      for q = 0 to nArch - 1
        if distance(obsX(acI(q)), obsY(acI(q)), bmCxi, bmCyi) <= 3 then
          bmFf = 1
        end if
      next
      for q = 0 to nArmy - 1
        if distance(amX(q), amY(q), bmCxi, bmCyi) <= 3 then
          bmFf = 1
        end if
      next
      ' Catapults close enough join; the volley waits for them to reload.
      bmJx = 0
      bmJy = 0
      for q = 0 to nCat - 1
        if distance(obsX(catI(q)), obsY(catI(q)), bmCxi, bmCyi) <= 12 then
          dgInfo(16448 + q) = 1
          bmNearC = bmNearC + 1
          bmJx = bmJx + obsX(catI(q))
          bmJy = bmJy + obsY(catI(q))
          if worldTick >= dgInfo(8240 + (catId(q) mod 1024)) then
            bmReady = bmReady + 1
          end if
        end if
      next
      if bmNearC > 0 then
        bmGx = bmJx \ bmNearC
        bmGy = bmJy \ bmNearC
      end if
    end if
    bmNeed = bmNearC - 1
    if bmNeed > 13 then
      bmNeed = 13
    end if
    if BmLog = 2 and worldTick mod 48 = 1 then
      print "BMDBG t "; worldTick; " cats "; nCat; " zone "; bmNZ; " clump "; bmBest; " near "; bmNearC; " ready "; bmReady; " ff "; bmFf; " vol "; bmVol; " cc "; ccx; " "; ccy; " arch "; nArch
    end if
    if bmFf = 1 and bmBest >= BmClumpMin and bmReady >= BmVolMin and bmReady >= bmNeed and worldTick - bmFfLog >= 96 then
      bmFfLog = worldTick
      bmFfN = bmFfN + 1
      if BmLog >= 1 then
        print "RUSH volley blocked by own units at "; bmCxi; " "; bmCyi; " clump "; bmBest; " ready "; bmReady; " blocked "; bmFfN
      end if
    end if
    if bmBest >= BmClumpMin and bmReady >= BmVolMin and bmReady >= bmNeed and bmFf = 0 then
      ' Fire direction: joined catapults' centre -> clump centre.
      call bmDist(bmCx, bmCy, bmGx + 1 / 2, bmGy + 1 / 2)
      bmD = bmEd
      if bmD < 1 then
        bmD = 1
      end if
      bmUx = (bmCx - bmGx - 1 / 2) / bmD
      bmUy = (bmCy - bmGy - 1 / 2) / bmD
      bmNU = bmReady
      if bmNU > 13 then
        bmNU = 13
      end if
      call bmPattern(bmNU)
      ' Each point (centre first) takes the nearest free ready joined
      ' catapult 4+ tiles away; points next to our own units are dropped.
      bmNA = 0
      for bmPk = 0 to bmNU - 1
        bmPx = bmCx + dgInfo(16464 + bmPk) * bmUx - dgInfo(16480 + bmPk) * bmUy
        bmPy = bmCy + dgInfo(16464 + bmPk) * bmUy + dgInfo(16480 + bmPk) * bmUx
        bmPOk = 1
        for q = 0 to nArch - 1
          bmEx = bmPx - obsX(acI(q)) - 1 / 2
          bmEy = bmPy - obsY(acI(q)) - 1 / 2
          if bmEx * bmEx + bmEy * bmEy < 25 * 25 / 100 then
            bmPOk = 0
          end if
        next
        bmBD = 999
        bmBQ2 = -1
        if bmPOk = 1 then
          for q = 0 to nCat - 1
            if dgInfo(16448 + q) = 1 and dgInfo(16432 + q) = -1 then
              if worldTick >= dgInfo(8240 + (catId(q) mod 1024)) then
                bmEx = bmPx - obsX(catI(q)) - 1 / 2
                bmEy = bmPy - obsY(catI(q)) - 1 / 2
                bmV = bmEx * bmEx + bmEy * bmEy
                if bmV >= 16 and bmV < bmBD then
                  bmBD = bmV
                  bmBQ2 = q
                end if
              end if
            end if
          next
        end if
        if bmBQ2 >= 0 then
          bmS = catId(bmBQ2) mod 1024
          dgInfo(16432 + bmBQ2) = bmPk
          dgInfo(10288 + bmS) = bmPx
          dgInfo(11312 + bmS) = bmPy
          dgInfo(14384 + bmS) = worldTick + 8
          bmNA = bmNA + 1
        end if
      next
      if bmNA >= BmVolMin then
        if bmVol = 0 then
          bmVol = 1
          bmAp = worldTick
        end if
      elseif bmVol = 1 then
        bmVol = 0
      end if
      ' Approach: a short step toward the point first (so it faces it), and
      ' the ones out of BmFireR keep walking.
      bmAllIn = 1
      if bmVol = 1 then
        for q = 0 to nCat - 1
          if dgInfo(16432 + q) >= 0 then
            bmS = catId(q) mod 1024
            ci = catI(q)
            call bmDist(dgInfo(10288 + bmS), dgInfo(11312 + bmS), obsX(ci) + 1 / 2, obsY(ci) + 1 / 2)
            bmDq = bmEd
            bmStepOk = 1
            if bmDq <= BmFireR and dgInfo(13360 + bmS) > 0 and worldTick - dgInfo(13360 + bmS) < 400 then
              bmStepOk = 0
            end if
            if bmDq > BmFireR or (worldTick = bmAp and bmStepOk = 1) then
              bmStepL = bmDq - BmFireR + 1 / 2
              if bmStepL < 3 / 2 then
                bmStepL = 3 / 2
              end if
              if bmDq - bmStepL < 4 then
                bmStepL = 0
              end if
              if bmStepL > 0 then
                bmMx = obsX(ci) + 1 / 2 + (dgInfo(10288 + bmS) - obsX(ci) - 1 / 2) * bmStepL / bmDq
                bmMy = obsY(ci) + 1 / 2 + (dgInfo(11312 + bmS) - obsY(ci) - 1 / 2) * bmStepL / bmDq
                call bmToi(bmMx)
                bmMxi = bmI
                call bmToi(bmMy)
                discardResult = moveUnit(catId(q), bmMxi, bmI)
              end if
              if bmDq > BmFireR + 1 then
                bmAllIn = 0
              end if
            end if
          end if
        next
      end if
      if bmVol = 1 and worldTick - bmAp >= 30 and (bmAllIn = 1 or worldTick - bmAp > 8 * tickRate) then
        ' Fire: stagger orders so every stone lands on the same tick (flight
        ' 4 ticks per tile, 9..34); catapults still out of range sit it out.
        bmFMax = 0
        bmNA = 0
        bmMaxD = 0
        for q = 0 to nCat - 1
          if dgInfo(16432 + q) >= 0 then
            bmS = catId(q) mod 1024
            ci = catI(q)
            call bmDist(dgInfo(10288 + bmS), dgInfo(11312 + bmS), obsX(ci) + 1 / 2, obsY(ci) + 1 / 2)
            if bmEd > BmFireR + 1 or bmEd < 4 then
              dgInfo(16432 + q) = -1
            else
              bmNA = bmNA + 1
              if bmEd > bmMaxD then
                bmMaxD = bmEd
              end if
              call bmToi(bmEd * 4)
              bmFl = bmI + 1
              if bmFl < 9 then
                bmFl = 9
              end if
              if bmFl > 34 then
                bmFl = 34
              end if
              dgInfo(12336 + bmS) = bmFl
              if bmFl > bmFMax then
                bmFMax = bmFl
              end if
            end if
          end if
        next
        bmLast = worldTick
        for q = 0 to nCat - 1
          if dgInfo(16432 + q) >= 0 then
            bmS = catId(q) mod 1024
            dgInfo(9264 + bmS) = worldTick + bmFMax - dgInfo(12336 + bmS)
            if dgInfo(9264 + bmS) > bmLast then
              bmLast = dgInfo(9264 + bmS)
            end if
            dgInfo(12336 + bmS) = 0
            dgInfo(14384 + bmS) = worldTick + 12
          end if
        next
        if bmNA > 0 then
          bmLand = worldTick + 3 + 20 + bmFMax
          bmN = bmNA
          bmPat = bmPatK
          for q = 0 to bmPlN - 1
            dgInfo(16496 + q) = dgInfo(16528 + q)
          next
          bmVicN = bmPlN
          bmVol = 2
          if BmLog >= 1 then
            print "RUSH volley n "; bmNA; " pattern "; bmPatK; " clump "; bmBest; " at "; bmCxi; " "; bmCyi; " maxd "; bmMaxD; " spread "; bmLast - worldTick; " near "; bmNearC; " cats "; nCat
          end if
        else
          bmVol = 0
        end if
      end if
    elseif bmVol = 1 then
      bmVol = 0
    end if
  end if
  ' BmFlee: a catapult with an enemy army unit within BmFlee tiles steps away
  ' (it cannot shoot inside 4, and 120 HP dies fast to archers).
  if BmFlee > 0 and worldTick mod 6 = 1 then
    for q = 0 to nCat - 1
      bmS = catId(q) mod 1024
      ci = catI(q)
      if dgInfo(9264 + bmS) = 0 then
        bmFd = 99
        for q2 = 0 to nLe - 1
          bmVj = leI(q2)
          if obsSub(bmVj) <> PeonKind then
            dm = distance(obsX(bmVj), obsY(bmVj), obsX(ci), obsY(ci))
            if dm < bmFd then
              bmFd = dm
              bmFx = obsX(bmVj)
              bmFy = obsY(bmVj)
            end if
          end if
        next
        if bmFd <= BmFlee then
          call stepAway(catId(q), obsX(ci), obsY(ci), bmFx, bmFy)
          dgInfo(14384 + bmS) = worldTick + 12
          dgInfo(16432 + q) = -1
          bmFleeN = bmFleeN + 1
        end if
      end if
    next
  end if
end if

' CatLog 1 (measurement only): every 2 s print the catapults' mean distance to
' the lead archer group and whether that group is in contact (enemy within 9).
if CatLog = 1 and nCat > 0 and nArch > 0 and worldTick mod 48 = 11 then
  catLd = acI(0)
  catPX = 99999
  for q = 0 to nArch - 1
    dm = distance(obsX(acI(q)), obsY(acI(q)), gx, gy)
    if dm < catPX then
      catPX = dm
      catLd = acI(q)
    end if
  next
  crLx = 0
  crLy = 0
  catPY = 0
  for q = 0 to nArch - 1
    if distance(obsX(acI(q)), obsY(acI(q)), obsX(catLd), obsY(catLd)) <= 8 then
      crLx = crLx + obsX(acI(q))
      crLy = crLy + obsY(acI(q))
      catPY = catPY + 1
    end if
  next
  crLx = crLx \ catPY
  crLy = crLy \ catPY
  dm = 0
  for q = 0 to nCat - 1
    dm = dm + distance(obsX(catI(q)), obsY(catI(q)), crLx, crLy)
  next
  dy = 0
  for qe = 0 to nLe - 1
    if obsSub(leI(qe)) <> PeonKind and distance(obsX(leI(qe)), obsY(leI(qe)), crLx, crLy) <= 9 then
      dy = 1
    end if
  next
  ' Robust lead group (CatLead rule, for both arms): cl2N = catapults' mean
  ' distance to it, cl2X = contact there, cl2Y = mean distance to the main
  ' (densest) group.
  clx2 = crLx
  cly2 = crLy
  clMinN = nArch \ 4
  if clMinN < 3 then
    clMinN = 3
  end if
  if catPY < clMinN and EngMain = 1 and emN >= clMinN then
    clx2 = emX
    cly2 = emY
  end if
  cl2N = 0
  cl2Y = 0
  for q = 0 to nCat - 1
    cl2N = cl2N + distance(obsX(catI(q)), obsY(catI(q)), clx2, cly2)
    cl2Y = cl2Y + distance(obsX(catI(q)), obsY(catI(q)), emX, emY)
  next
  cl2N = cl2N \ nCat
  cl2Y = cl2Y \ nCat
  cl2X = 0
  for qe = 0 to nLe - 1
    if obsSub(leI(qe)) <> PeonKind and distance(obsX(leI(qe)), obsY(leI(qe)), clx2, cly2) <= 9 then
      cl2X = 1
    end if
  next
  print "CATLOG "; worldTick; " "; nCat; " "; dm \ nCat; " "; dy; " "; engRet; " "; catPY; " "; nArch; " "; tq; " "; cl2N; " "; cl2X; " "; cl2Y
end if

' ---------------------------------------------------------------- home army (v1)
fieldOn = 0
if nArmy > 0 then
  fieldX = sumX \ nArmy
  fieldY = sumY \ nArmy
  fieldOn = 1
end if

tgt = -1
bestD = 99999
for q = 0 to nEh - 1
  if ehAlive(q) = 1 then
    dm = ehX(q) - mainX
    if dm < 0 then
      dm = 0 - dm
    end if
    dy = ehY(q) - mainY
    if dy < 0 then
      dy = 0 - dy
    end if
    dm = dm + dy
    if dm < bestD then
      bestD = dm
      tgt = q
    end if
  end if
next

mode = 0
px = rpX
py = rpY
btWait = 0
if Territory = 1 and btId <> 0 and homeThr <= btEV then
  ' A trespassing building (and whatever guards it): remove it once we
  ' outweigh its guard, else gather at the hall and keep it as the target.
  if armyStr * 100 >= btEV * 115 then
    mode = 6
    px = btX
    py = btY
  else
    mode = 2
    btWait = 1
    px = btX
    py = btY
  end if
elseif Territory = 0 and btId <> 0 and (btArm = 0 or (homeThr = 0 and armyStr >= RdTwArmy)) then
  mode = 6
  px = btX
  py = btY
elseif homeThr > 0 then
  mode = 2
  px = homeThrX
  py = homeThrY
elseif TeamFix = 1 and pxId <> 0 and armyStr >= 4 and allyThr = 0 and (PxHunt = 1 or (PxHunt = 2 and allySeen = 1)) then
  mode = 5
  px = pxX
  py = pxY
elseif (allyThr >= 3 and armyStr >= 4) or (TeamFix = 1 and allyThr >= 1 and armyStr > allyThr and armyStr >= 3) then
  mode = 3
  px = allyThrX
  py = allyThrY
else
  if attackState = 1 then
    if armyStr < 3 or fieldEnemy * 2 > armyStr * 3 + 4 then
      attackState = 0
      waveNeed = armyStr + 4
      if waveNeed < 10 then
        waveNeed = 10
      end if
      retreatUntil = worldTick + 20 * tickRate
    end if
  elseif armyStr >= waveNeed and enemyPlayer >= 0 and worldTick >= retreatUntil and (nHallDone >= 2 or minute >= 8) then
    attackState = 1
  end if
  if attackState = 1 then
    mode = 1
    if tgt >= 0 then
      px = ehX(tgt) + 2
      py = ehY(tgt) + 1
    else
      bestD = 99999
      sw = -1
      for q = 0 to nMine - 1
        if side * (mnX(q) - mapSize \ 2) > 0 and worldTick - mnVisit(q) > 90 * tickRate then
          dm = distance(mnX(q), mnY(q), fieldX, fieldY)
          if dm < bestD then
            bestD = dm
            sw = q
          end if
        end if
      next
      if sw >= 0 then
        px = mnX(sw) + 1
        py = mnY(sw) + 1
        if tileVisible(px, py) <> 0 then
          mnVisit(sw) = worldTick
        end if
      else
        px = enemyHomeX + 2
        py = enemyHomeY + 1
      end if
    end if
  end if
  if mode = 0 and feD < 99 then
    mode = 4
    px = feX
    py = feY
  end if
end if
' TeamDef 4: the home Soldiers join the defence of an ally's hall.
if tdfGo = 1 and (TeamDef \ 4) mod 2 = 1 and homeThr = 0 and btId = 0 then
  mode = 3
  px = tdfGX
  py = tdfGY
end if
if SolJob >= 1 then
  call r2SolJob()
end if

changed = 0
if mode <> lastMode or distance(px, py, lastPx, lastPy) > 6 then
  changed = 1
  lastMode = mode
  lastPx = px
  lastPy = py
end if
issued = 0
focusHall = 0
if mode = 1 and tgt >= 0 then
  if ehId(tgt) <> 0 and ehSeen(tgt) = 1 then
    focusHall = ehId(tgt)
  end if
end if
topUp = worldTick mod 12 = 0
scQ = -1
'@slot scout
' ==== part open_v10: scout
if swState = 1 or aSw = 1 then
  for q = 0 to nArmy - 1
    if scId = 0 and amSub(q) = SoldierKind then
      scId = amId(q)
      swT = worldTick
      print "SCOUT out "; nSw; " points"
    end if
    if amId(q) = scId then
      scQ = q
    end if
  next
  if scId <> 0 and scQ < 0 and aSw = 1 then
    aSw = 0
    print "SCOUT died (ally sweep)"
  elseif scId <> 0 and scQ < 0 then
    swState = 4
    print "SCOUT died"
  elseif scQ >= 0 then
    ' Reached, or stopped near a blocked point, or 25 s on one point: next.
    dq = distance(amX(scQ), amY(scQ), swX(swWp), swY(swWp))
    if dq <= 2 or (amIdle(scQ) = 1 and swMv = 1 and dq <= 6) or worldTick - swT > 25 * tickRate then
      swWp = swWp + 1
      swMv = 0
    end if
    if ScoutNat = 1 and snDone = 0 and swWp >= nSw and swState = 1 and aSw = 0 then
      ' ScoutNat: one more point, our natural mine, before the clear.
      snDone = 1
      snB = -1
      snD = 9999
      for q = 0 to nMine - 1
        d = distance(mnX(q) + 1, mnY(q) + 1, homeX + 2, homeY + 1)
        if d > 12 and d < snD then
          snD = d
          snB = q
        end if
      next
      if snB >= 0 then
        snX = mnX(snB) + 1
        snY = mnY(snB) + 1
        call addScoutPoint(snX, snY)
        print "SCOUT natural "; snX; " "; snY; " dist "; snD
      end if
    end if
    if swWp >= nSw and swState = 1 and TeamFix = 1 and allySeen = 1 and allyGone = 0 and aSw = 0 then
      ' Our side is clear: the Mill goes; the scout sweeps the ally's side.
      swState = 2
      aSw = 1
      for q = 0 to 3
        dx = HideDMin + 1
        if q = 1 or q = 2 then
          dx = HideDMax - 1
        end if
        dy = (q \ 2) * 22 - 11
        call addScoutPoint(allyLX + side * dx, allyLY + dy)
      next
      print "SCOUT clear, ally sweep "; nSw - swWp; " points"
    end if
    if aSw = 1 and pxId <> 0 then
      aSw = 0
      scQ = -1
      discardResult = moveUnit(scId, homeX + 2, homeY + 1)
      print "SCOUT proxy found, home"
    elseif swWp >= nSw and aSw = 1 then
      aSw = 0
      scQ = -1
      print "SCOUT ally side clear"
    elseif swWp >= nSw then
      swState = 2
      scQ = -1
      print "SCOUT clear"
    elseif swMv = 0 or amIdle(scQ) = 1 or worldTick mod 72 = 0 then
      if swMv = 0 then
        swT = worldTick
      end if
      ' Always walk there: a blocked point (e.g. a hidden enemy building on
      ' it) is exactly what the scout is looking for; the 25 s timer and the
      ' idle-near test advance past points it cannot reach.
      discardResult = moveUnit(scId, swX(swWp), swY(swWp))
      swMv = 1
    end if
  end if
end if
' Rush seen: the scout walks home (ignoring fights) to join the Soldiers.
if swState = 3 then
  swState = 4
  for q = 0 to nArmy - 1
    if amId(q) = scId then
      discardResult = moveUnit(scId, homeX + 2, homeY + 1)
      print "SCOUT home"
    end if
  next
end if
if swState = 4 then
  scHere = 0
  for q = 0 to nArmy - 1
    if amId(q) = scId then
      scHere = 1
      if distance(amX(q), amY(q), homeX + 2, homeY + 1) > 8 then
        scQ = q
      else
        swState = 5
      end if
    end if
  next
  if scHere = 0 and ReScout = 1 then
    ' The scout died on the way home.
    swState = 5
  end if
end if
' ==== end part open_v10: scout
' Healers: Clerics follow the archers' centre, 2 tiles back toward home.
' Mages (Mages knob) follow the same point; CastLead 1: the main group.
if (Healers >= 1 and nCler > 0) or nMage > 0 then
  hcx = homeX + 2
  hcy = homeY + 1
  if CastLead = 1 and emN >= 3 then
    hcx = emX
    hcy = emY
    if homeX + 2 > hcx + 2 then
      hcx = hcx + 2
    elseif homeX + 2 < hcx - 2 then
      hcx = hcx - 2
    end if
  elseif nArch > 0 then
    hcx = 0
    hcy = 0
    for q = 0 to nArch - 1
      hcx = hcx + obsX(acI(q))
      hcy = hcy + obsY(acI(q))
    next
    hcx = hcx \ nArch
    hcy = hcy \ nArch
    if homeX + 2 > hcx + 2 then
      hcx = hcx + 2
    elseif homeX + 2 < hcx - 2 then
      hcx = hcx - 2
    end if
  end if
  for q = 0 to nCler - 1
    hci = obsIndexOf(dgInfo(8200 + q))
    if hci >= 0 then
      if distance(obsX(hci), obsY(hci), hcx, hcy) > 2 and (obsIdle(hci) = 1 or worldTick mod 12 = q mod 12) and (obsState(hci) <> 3 or (RaWind \ 8) mod 2 = 0) then
        discardResult = moveUnit(dgInfo(8200 + q), hcx, hcy)
      end if
    end if
  next
  for q = 0 to nMage - 1
    hci = obsIndexOf(dgInfo(8216 + q))
    if hci >= 0 then
      dq = 0
      if researchLevel(9) > 0 and mana(dgInfo(8216 + q)) >= 255 and worldTick - dgInfo(8228 + q) > 24 then
        for qe = 0 to nLe - 1
          li = leI(qe)
          if dq = 0 and obsKind(li) = 2 and obsSub(li) <> PeonKind then
            if distance(obsX(li), obsY(li), obsX(hci), obsY(hci)) <= 8 then
              dq = 1
            end if
          end if
        next
      end if
      if dq = 1 then
        discardResult = castSpell(dgInfo(8216 + q), 5, 0, 0)
        dgInfo(8228 + q) = worldTick
        print "MAGE cast daemon "; obsX(hci); " "; obsY(hci)
      elseif distance(obsX(hci), obsY(hci), hcx, hcy) > 2 and (obsIdle(hci) = 1 or worldTick mod 12 = q mod 12) and (obsState(hci) <> 3 or (RaWind \ 8) mod 2 = 0) then
        discardResult = moveUnit(dgInfo(8216 + q), hcx, hcy)
      end if
    end if
  next
end if

' ReScout: patrol our territory with one Soldier, scout the enemy with another.
ptQ = -1
esQ = -1
nSolA = 0
if ReScout = 1 and (swState = 2 or swState = 5) and aSw = 0 and (Probe = 0 or pbState >= 4) then
  rsBusy = 0
  if rdOn = 1 or homeThr > 0 or btId <> 0 or mode = 2 or mode = 3 or mode = 5 or mode = 6 then
    rsBusy = 1
    rsBusyT = worldTick
  elseif rsBusyT > 0 and worldTick - rsBusyT < 10 * tickRate then
    ' Stay with the army until 10 s quiet.
    rsBusy = 2
  end if
  for q = 0 to nArmy - 1
    if amSub(q) = SoldierKind and q <> scQ then
      nSolA = nSolA + 1
      if amId(q) = ptId then
        ptQ = q
      end if
      if amId(q) = esId then
        esQ = q
      end if
    end if
  next
  if esId <> 0 and esQ < 0 then
    esId = 0
    esNext = worldTick + 60 * tickRate
    print "RESCOUT enemy scout lost"
  end if
  if ptId <> 0 and ptQ < 0 then
    ptId = 0
  end if
  if rsBusy = 2 then
    ptId = 0
    ptQ = -1
    esQ = -1
  elseif rsBusy = 1 then
    ' Something to defend: both join the army (the patrol resumes later).
    if ptId <> 0 or esId <> 0 then
      print "RESCOUT busy, scouts join the army"
    end if
    ptId = 0
    ptQ = -1
    if esId <> 0 then
      esId = 0
      esNext = worldTick + 30 * tickRate
    end if
    esQ = -1
  else
    ' Patrol: the Soldier nearest home.
    if ptId = 0 then
      bD = 9999
      for q = 0 to nArmy - 1
        if amSub(q) = SoldierKind and q <> scQ and amId(q) <> esId then
          dq = distance(amX(q), amY(q), homeX + 2, homeY + 1)
          if dq < bD then
            bD = dq
            ptQ = q
          end if
        end if
      next
      if ptQ >= 0 then
        ptId = amId(ptQ)
        ptN = 0
        ptW = 0
        ptMv = 0
        rsK = 0
        for q = 0 to 3
          dx = HideDMin + 1
          if q = 1 or q = 2 then
            dx = HideDMax - 1
          end if
          call addRsPoint(homeX + 2 + side * dx, homeY + 1 + (q \ 2) * 22 - 11)
        next
        for q = 0 to nHall - 1
          call addRsPoint(hX(q) + 2, hY(q) - 9)
          call addRsPoint(hX(q) + 2 - side * 10, hY(q) + 1)
          call addRsPoint(hX(q) + 2, hY(q) + 11)
        next
        if TeamFix = 1 and allySeen = 1 and allyGone = 0 then
          call addRsPoint(allyLX + side * (HideDMin + 1), allyLY - 11)
          call addRsPoint(allyLX + side * (HideDMax - 1), allyLY)
          call addRsPoint(allyLX + side * (HideDMin + 1), allyLY + 11)
          call addRsPoint(allyLX, allyLY)
        end if
        print "RESCOUT patrol "; ptN; " points"
      end if
    end if
    ' Enemy scout: another Soldier; train one if there is none spare.
    if esId = 0 and worldTick >= esNext and minute >= EsMin then
      ' The healthiest spare Soldier, at 80%+ HP.
      bD = 0
      for q = 0 to nArmy - 1
        if amSub(q) = SoldierKind and q <> scQ and q <> ptQ then
          esI = obsIndexOf(amId(q))
          if esI >= 0 then
            if obsHp(esI) * 10 >= obsMaxHp(esI) * 8 and obsHp(esI) > bD then
              bD = obsHp(esI)
              esId = amId(q)
              esQ = q
            end if
          end if
        end if
      next
      if esId <> 0 then
        esN = 0
        esW = 0
        esMv = 0
        esHome = 0
        rsK = 1
        for q = 0 to nEh - 1
          if ehAlive(q) = 1 then
            call addRsPoint(ehX(q) + 2 - side * 12, ehY(q) + 1)
            call addRsPoint(ehX(q) + 2 - side * 6, ehY(q) - 9)
            call addRsPoint(ehX(q) + 2 - side * 6, ehY(q) + 11)
          end if
        next
        for q = 0 to nMine - 1
          if side * (mnX(q) - mapSize \ 2) > 0 then
            call addRsPoint(mnX(q) + 1, mnY(q) + 1)
          end if
        next
        print "RESCOUT enemy scout "; esN; " points"
      end if
    end if
  end if
  ' Patrol orders: loop forever.
  if ptQ >= 0 and ptN > 0 then
    if ptW >= ptN then
      ptW = 0
    end if
    dq = distance(amX(ptQ), amY(ptQ), dgInfo(8100 + 2 * ptW), dgInfo(8101 + 2 * ptW))
    if dq <= 2 or (amIdle(ptQ) = 1 and ptMv = 1 and dq <= 6) or (ptMv = 1 and worldTick - ptT > 25 * tickRate) then
      ptW = ptW + 1
      ptMv = 0
      if ptW >= ptN then
        ptW = 0
      end if
    end if
    if ptMv = 0 or (amIdle(ptQ) = 1 and worldTick mod 24 = 0) then
      if ptMv = 0 then
        ptT = worldTick
      end if
      discardResult = moveUnit(ptId, dgInfo(8100 + 2 * ptW), dgInfo(8101 + 2 * ptW))
      ptMv = 1
    end if
  end if
  ' Enemy-scout orders: walk the points, home when hurt or done, then rest.
  if esQ >= 0 and esN > 0 then
    esI = obsIndexOf(esId)
    if esHome = 0 and esI >= 0 then
      if obsHp(esI) * 10 < obsMaxHp(esI) * 6 then
        esHome = 1
        esMv = 0
        print "RESCOUT enemy scout hurt, home"
      end if
    end if
    if esHome = 0 then
      dq = distance(amX(esQ), amY(esQ), dgInfo(8140 + 2 * esW), dgInfo(8141 + 2 * esW))
      if dq <= 3 or (amIdle(esQ) = 1 and esMv = 1 and dq <= 6) or (esMv = 1 and worldTick - esT > 30 * tickRate) then
        esW = esW + 1
        esMv = 0
        if esW >= esN then
          esHome = 1
        end if
      end if
      if esHome = 0 and (esMv = 0 or (amIdle(esQ) = 1 and worldTick mod 24 = 0)) then
        if esMv = 0 then
          esT = worldTick
        end if
        discardResult = moveUnit(esId, dgInfo(8140 + 2 * esW), dgInfo(8141 + 2 * esW))
        esMv = 1
      end if
    end if
    if esHome = 1 then
      if esMv = 0 then
        discardResult = moveUnit(esId, homeX + 2, homeY + 1)
        esMv = 1
      end if
      if distance(amX(esQ), amY(esQ), homeX + 2, homeY + 1) <= 8 then
        print "RESCOUT enemy scout back"
        esId = 0
        esQ = -1
        esNext = worldTick + EsPeriod * tickRate
      end if
    end if
  end if
end if

' Team modes: gather on the group's centre before going in, so units
' arrive together rather than one at a time.
grpOk = 1
if TeamFix = 1 and (mode = 3 or mode = 5) then
  gsx = 0
  gsy = 0
  gn = 0
  for q = 0 to nArmy - 1
    if q <> scQ then
      gsx = gsx + amX(q)
      gsy = gsy + amY(q)
      gn = gn + 1
    end if
  next
  if gn > 0 then
    gsx = gsx \ gn
    gsy = gsy \ gn
    gnear = 0
    for q = 0 to nArmy - 1
      if q <> scQ and distance(amX(q), amY(q), gsx, gsy) > 7 then
        grpOk = 0
      end if
      if q <> scQ and distance(amX(q), amY(q), px, py) <= 12 then
        gnear = gnear + 1
      end if
    next
    ' Already there in force: late units just join.
    if gnear * 2 >= gn then
      grpOk = 1
    end if
  end if
end if
' SolGroup: defending home without the numbers, Soldiers gather at the
' threatened hall (fighting only what comes within 3) instead of meeting
' attackers one at a time; they go out once armyStr > homeThr.
sgHold = 0
if btWait = 1 then
  sgHold = 1
  sgX = homeX + 2
  sgY = homeY + 1
  if sgOn = 0 then
    print "RUSH soldiers wait at hall ours "; armyStr; " guard "; btEV
  end if
elseif tdfGo = 2 and (TeamDef \ 8) mod 2 = 1 then
  ' TeamDef 8: our hall alerted - hold at it, fight only what comes near it.
  sgHold = 2
  sgX = tdfHX
  sgY = tdfHY
  if sgOn = 0 then
    print "TD soldiers hold hall ours "; armyStr; " theirs "; tdfCur
  end if
elseif SolGroup = 1 and mode = 2 and homeThrHall >= 0 and armyStr <= homeThr then
  sgHold = 1
  sgX = hX(homeThrHall) + 2
  sgY = hY(homeThrHall) + 1
  if sgOn = 0 then
    print "RUSH soldiers hold hall ours "; armyStr; " theirs "; homeThr
  end if
end if
sgOn = sgHold
' Probe (Probe 1): search clear and HomeSoldiers Soldiers -> all of them go
' to the enemy across, punish while they outnumber the defence there, else
' move on (probeNext). States: 1 gather, 2 march, 3 punish, 4 over.
pbOn = 0
if Probe = 1 and pbState = 0 and swState = 2 and aSw = 0 and homeThr = 0 then
  pbN = 0
  for q = 0 to nArmy - 1
    if amSub(q) = SoldierKind and q <> scQ then
      pbN = pbN + 1
    end if
  next
  if pbN >= HomeSoldiers or (homeSold >= HomeSoldiers and pbN >= 4) then
    pbState = 1
    pbT = tgtE
    pbSw = worldTick
    pbTg = 0
    pbKey = -1
    for pq = 0 to 15
      dgInfo(6000 + pq) = 0
    next
    print "PROBE go "; pbN; " soldiers, enemy at "; ehX(pbT) + 2; " "; ehY(pbT) + 1
  end if
end if
if pbState >= 1 and pbState <= 3 and homeThr > 0 then
  pbState = 4
  print "PROBE home threat, back"
end if
if pbState >= 1 and pbState <= 3 then
  pbN = 0
  pbX = 0
  pbY = 0
  for q = 0 to nArmy - 1
    if amSub(q) = SoldierKind and q <> scQ then
      pbN = pbN + 1
      pbX = pbX + amX(q)
      pbY = pbY + amY(q)
    end if
  next
  if pbN < 3 then
    pbState = 4
    print "PROBE too few soldiers, back"
  end if
end if
if pbState >= 1 and pbState <= 3 then
  pbOn = 1
  pbX = pbX \ pbN
  pbY = pbY \ pbN
  pbHX = ehX(pbT) + 2
  pbHY = ehY(pbT) + 1
  pbE = 0
  pbCd = 99
  for qe = 0 to nLe - 1
    li = leI(qe)
    if obsSub(li) <> PeonKind and distance(obsX(li), obsY(li), pbX, pbY) <= 10 then
      call unitValueW(obsSub(li))
      pbE = pbE + uv
      dm = distance(obsX(li), obsY(li), pbX, pbY)
      if dm < pbCd then
        pbCd = dm
        pbCx = obsX(li)
        pbCy = obsY(li)
      end if
    end if
  next
  for qt = 0 to nEt - 1
    if etAlive(qt) = 1 and distance(etX(qt), etY(qt), pbX, pbY) <= 10 then
      pbE = pbE + TowerEngV * 10
    end if
  next
  ' Our side in the same tenths (a Soldier is 5).
  pbV = pbN * 5
  pbOk = 0
  if worldTick - pbSw >= EngMinT * tickRate then
    pbOk = 1
  end if
  pbFight = 0
  if pbState = 1 then
    pbFar = 0
    for q = 0 to nArmy - 1
      if amSub(q) = SoldierKind and q <> scQ and distance(amX(q), amY(q), pbX, pbY) > 4 then
        pbFar = 1
      end if
    next
    if pbFar = 0 or worldTick - pbSw > 20 * tickRate then
      pbState = 2
      pbSw = worldTick
    end if
  elseif pbState = 2 then
    ' En route (more than 12 from the hall, not just leaving a base):
    ' enemies we beat are fought; if they outnumber us, the probe is over.
    pbFight = 0
    if pbE > 0 and distance(pbX, pbY, pbHX, pbHY) > 12 and worldTick - pbSw >= 15 * tickRate then
      if pbV * 100 > pbE * (EngRatio + EngHyst) then
        pbFight = 1
      elseif pbV * 100 < pbE * EngRatio and pbOk = 1 then
        ' Blocked near the target base: it's defended, try the next one.
        ' Blocked in the open: the probe is over.
        if distance(pbX, pbY, pbHX, pbHY) <= 25 then
          print "PROBE defended ours "; pbV; " theirs "; pbE; " at "; pbX; " "; pbY
          call probeNext()
        else
          pbState = 4
          print "PROBE blocked ours "; pbV; " theirs "; pbE; " at "; pbX; " "; pbY; ", home"
        end if
      end if
    end if
    ' Decide only on arrival (en route, defenders of a base we left are
    ' still around): within 12 of the hall, with what is seen there.
    if distance(pbX, pbY, pbHX, pbHY) <= 12 and (pbE > 0 or distance(pbX, pbY, pbHX, pbHY) <= 9) then
      if pbV * 100 > pbE * (EngRatio + EngHyst) then
        pbState = 3
        pbSw = worldTick
        pbTg = 0
        print "PROBE punish ours "; pbV; " theirs "; pbE; " at "; pbHX; " "; pbHY
      elseif pbOk = 1 then
        print "PROBE defended ours "; pbV; " theirs "; pbE; " at "; pbHX; " "; pbHY
        call probeNext()
      end if
    end if
  elseif pbState = 3 then
    if pbV * 100 < pbE * EngRatio and pbOk = 1 then
      print "PROBE now defended ours "; pbV; " theirs "; pbE
      call probeNext()
    elseif worldTick mod 12 = 0 or pbTg = 0 then
      ' Target: an enemy Town Hall that isn't a start hall (expansion, site or
      ' done) within 30, else the nearest worker within 15, else walk to the
      ' hall; at the hall with nothing in sight, move on.
      pbTg = 0
      pbBd = 99
      for i = 0 to obsCount - 1
        if obsKind(i) = 1 and obsSub(i) = HallKind then
          o = obsOwner(i)
          if o >= 0 and o <> selfPlayer then
            if relation(o) = 2 then
              pbSt = 0
              for pq = 0 to nStart0 - 1
                if distance(obsX(i), obsY(i), ehX(pq), ehY(pq)) <= 4 then
                  pbSt = 1
                end if
              next
              dm = distance(obsX(i) + 2, obsY(i) + 1, pbX, pbY)
              if pbSt = 0 and dm <= 30 and dm < pbBd then
                pbBd = dm
                pbTg = obsId(i)
                pbTx = obsX(i) + 2
                pbTy = obsY(i) + 1
              end if
            end if
          end if
        end if
      next
      if pbTg = 0 then
        pbBd = 16
        for qe = 0 to nLe - 1
          li = leI(qe)
          if obsSub(li) = PeonKind then
            dm = distance(obsX(li), obsY(li), pbX, pbY)
            if dm < pbBd then
              pbBd = dm
              pbTg = obsId(li)
              pbTx = obsX(li)
              pbTy = obsY(li)
            end if
          end if
        next
      end if
      if pbTg = 0 then
        if distance(pbX, pbY, pbHX, pbHY) > 5 then
          pbTg = -1
          pbTx = pbHX
          pbTy = pbHY
        else
          print "PROBE nothing to hit at "; pbHX; " "; pbHY
          call probeNext()
        end if
      end if
    end if
  end if
end if
if pbState = 4 then
  pbOn = 0
end if
pbNew = 0
if pbOn = 1 then
  pbK = pbState * 100000000 + pbTg + pbT * 10000000 + pbFight * 3000000
  if pbE > 0 then
    pbK = pbK + 50000000
  end if
  if distance(pbX, pbY, pbHX, pbHY) > 12 then
    pbK = pbK + 1000000000
  end if
  if pbK <> pbKey then
    pbKey = pbK
    pbNew = 1
  end if
end if
' AllyWatch lookout: one Soldier (re-picked if it dies) from minute 5.
awOn = 0
if AllyWatch = 1 and TeamFix = 1 and allySeen = 1 and allyGone = 0 and minute >= 5 and mode <> 2 and pbOn = 0 then
  awOn = 1
  awF = 0
  for q = 0 to nArmy - 1
    if amId(q) = awId then
      awF = 1
    end if
  next
  if awF = 0 then
    if awId <> 0 then
      ' The lookout died: treat it as an alert (AwSize 1: only if an army of
      ' at least half AllyWatchMin was seen there in the last 10 s).
      if AwSize = 1 and awPk * 2 < AllyWatchMin then
        print "TEAM lookout lost, no army seen "; awPk
      else
        if worldTick - awT > AllyWatchT * tickRate then
          print "TEAM watch alert lookout lost"
        end if
        awT = worldTick
      end if
    end if
    awId = 0
    for q = 0 to nArmy - 1
      if awId = 0 and q <> scQ and amSub(q) = SoldierKind then
        awId = amId(q)
      end if
    next
    if awId <> 0 then
      print "TEAM watcher to "; awX; " "; awY
    end if
  end if
end if
for q = 0 to nArmy - 1
  if q = scQ or q = ptQ or q = esQ then
    ' the scouts are ordered above
  elseif mcJn = 1 and amSub(q) = SoldierKind then
    ' MmComms 64: our Soldiers attack-move with his push (see mcRx GO).
    if amIdle(q) = 1 or worldTick mod 48 = 0 then
      call orderUnit(q, mcJX, mcJY)
    end if
  elseif pbOn = 1 and amSub(q) = SoldierKind then
    if pbState = 1 then
      if distance(amX(q), amY(q), pbX, pbY) > 3 and (pbNew = 1 or amIdle(q) = 1 or worldTick mod 48 = 0) then
        discardResult = moveUnit(amId(q), pbX, pbY)
      end if
    elseif pbState = 2 then
      ' Marching: walk (no fighting) while enemies are near and the hall is
      ' still far (leaving a defended base); attack-move otherwise.
      if pbNew = 1 or amIdle(q) = 1 then
        if pbFight = 1 then
          call orderUnit(q, pbCx, pbCy)
        elseif pbE > 0 and distance(pbX, pbY, pbHX, pbHY) > 12 then
          discardResult = moveUnit(amId(q), pbHX, pbHY)
        else
          call orderUnit(q, pbHX, pbHY)
        end if
      end if
    elseif pbNew = 1 or amIdle(q) = 1 then
      ' Fighters near: attack-move (engine focus fire); else hit the target.
      if pbE > 0 or pbTg < 0 then
        call orderUnit(q, pbTx, pbTy)
      elseif pbTg > 0 then
        discardResult = attackUnit(amId(q), pbTg)
      end if
    end if
  elseif awOn = 1 and amId(q) = awId then
    if distance(amX(q), amY(q), awX, awY) > 2 and (amIdle(q) = 1 or worldTick mod 48 = 0) then
      discardResult = moveUnit(amId(q), awX, awY)
    end if
  elseif sgHold >= 1 then
    sgD = 99
    sgE = -1
    for qe = 0 to nLe - 1
      li = leI(qe)
      dq = distance(amX(q), amY(q), obsX(li), obsY(li))
      if sgHold = 2 then
        ' TeamDef 8: any enemy within TdHoldR of the hall counts as near.
        if distance(obsX(li), obsY(li), sgX, sgY) <= TdHoldR then
          dq = 0 - 100 + dq
        end if
      end if
      if dq < sgD then
        sgD = dq
        sgE = li
      end if
    next
    if sgE >= 0 and sgD <= 3 then
      if changed = 1 or amIdle(q) = 1 or (worldTick mod 24 = 0 and ((RaWind \ 16) mod 2 = 0 or obsState(obsIndexOf(amId(q))) <> 3)) then
        call orderUnit(q, obsX(sgE), obsY(sgE))
      end if
    elseif distance(amX(q), amY(q), sgX, sgY) > 3 then
      if changed = 1 or amIdle(q) = 1 or worldTick mod 24 = 0 then
        discardResult = moveUnit(amId(q), sgX, sgY)
      end if
    end if
  elseif grpOk = 0 then
    if (changed = 1 or amIdle(q) = 1 or worldTick mod 48 = 0) and distance(amX(q), amY(q), gsx, gsy) > 3 then
      discardResult = moveUnit(amId(q), gsx, gsy)
    end if
  elseif mode = 6 then
    if changed = 1 or btNew = 1 or amIdle(q) = 1 then
      discardResult = attackUnit(amId(q), btTg)
    end if
  elseif mode = 2 then
    dq = distance(amX(q), amY(q), px, py)
    if dq > 20 and homeThr >= 4 then
      if changed = 1 or worldTick mod 48 = 0 or amIdle(q) = 1 then
        discardResult = moveUnit(amId(q), hX(homeThrHall) + 2, hY(homeThrHall) + 1)
        issued = issued + 1
      end if
    elseif changed = 1 or amIdle(q) = 1 or (dq > 20 and worldTick mod 48 = 0) then
      if homeThr >= 4 or dq <= 45 then
        call orderUnit(q, px, py)
      end if
    end if
  elseif mode = 3 or mode = 4 then
    if changed = 1 or amIdle(q) = 1 then
      call orderUnit(q, px, py)
    end if
  elseif mode = 5 then
    ' Proxy Barracks: attack-move there, then hit the building.
    if changed = 1 or amIdle(q) = 1 then
      if distance(amX(q), amY(q), px, py) <= 6 then
        discardResult = attackUnit(amId(q), pxId)
      else
        call orderUnit(q, px, py)
      end if
    end if
  elseif mode = 1 then
    nearHome = distance(amX(q), amY(q), rpX, rpY) <= 12
    if changed = 1 then
      call orderUnit(q, px, py)
    elseif amIdle(q) = 1 and topUp then
      if focusHall <> 0 and distance(amX(q), amY(q), px, py) <= 10 then
        discardResult = attackUnit(amId(q), focusHall)
        issued = issued + 1
      elseif nearHome = 0 then
        call orderUnit(q, px, py)
      else
        if reinforce >= 5 then
          call orderUnit(q, px, py)
        end if
      end if
    end if
  elseif r2Sj = 1 and amSub(q) = SoldierKind then
    ' SolJob: with the archers' main group.
    call r2SolOrd(q)
  else
    if changed = 1 or (amIdle(q) = 1 and topUp) then
      if distance(amX(q), amY(q), rpX, rpY) > 5 then
        call orderUnit(q, rpX, rpY)
      end if
    end if
  end if
next
if TvCover >= 2 and mode <> 1 and mode <> 6 and pbOn = 0 and nEtLive > 0 and worldTick mod 12 = 0 then
  call tvPull()
end if
if mode = 1 and topUp then
  reinforce = 0
  for q = 0 to nArmy - 1
    if amIdle(q) = 1 and distance(amX(q), amY(q), rpX, rpY) <= 12 then
      reinforce = reinforce + 1
    end if
  next
end if

if mode = 1 and focusHall <> 0 and worldTick mod 24 = 6 then
  fi = obsIndexOf(focusHall)
  if fi >= 0 then
    if fieldEnemy <= 2 then
      for q = 0 to nArmy - 1
        if distance(amX(q), amY(q), px, py) <= 9 and ((RaWind \ 16) mod 2 = 0 or obsState(obsIndexOf(amId(q))) <> 3) then
          discardResult = attackUnit(amId(q), focusHall)
          issued = issued + 1
        end if
      next
    end if
  end if
end if

' ---------------------------------------------------------------- unstick
' Unstick (knob): a unit the engine reports as moving that has not left its
' tile for 72 ticks (3 s), with no enemy within 8 and not at its goal, walks to
' a passable tile 3 (then 5) tiles to the side of its heading; once there (or
' after 3 s) it gets its order back: archer-group units through kMode 0 (their
' loop re-issues), Peons their gather / deposit job, others through their own
' idle / periodic re-issue. Every own unit is checked about once a second
' (one slice of the own-unit list per decision). Repeated strikes back off.
' dgInfo per slot (id mod 1024): 21192 id, 22216 anchor (x * 1024 + y) * 16 +
' heading code, 23240 anchor tick, 24264 side-step end tick * 8 + strikes (> 0 under way, negated once resumed),
' 25288 saved state * 1048576 + side point x * 1024 + y, 26312 saved mine id.
' Scratch names (all written before use elsewhere): kk, rq, dgTk, dgHp, hpNow,
' dd, ddx, ddy, sx, sy, foe, fi, moved, tree, depot.
if Unstick >= 1 and ownUnits > 0 then
  kk = ownBuildings + worldTick mod 24
  while kk < ownBuildings + ownUnits
    rq = obsId(kk) mod 1024
    dgTk = obsX(kk)
    dgHp = obsY(kk)
    hpNow = obsState(kk)
    ' IdSlot 1: the slot belongs to another live unit: leave this one alone.
    rqSk = 0
    if IdSlot = 1 then
      if dgInfo(21192 + rq) <> obsId(kk) and dgInfo(21192 + rq) <> 0 then
        if obsIndexOf(dgInfo(21192 + rq)) >= 0 then
          rqSk = 1
        end if
      end if
    end if
    if rqSk = 1 then
      rqSk = 0
    elseif dgInfo(21192 + rq) <> obsId(kk) then
      if capLg(16) = 0 then
        if dgInfo(21192 + rq) <> 0 and obsIndexOf(dgInfo(21192 + rq)) >= 0 then
          capLg(16) = 1
          print "CAP Unstick slot (id mod 1024) taken from a live unit t "; worldTick
        end if
      end if
      dgInfo(21192 + rq) = obsId(kk)
      dgInfo(22216 + rq) = (dgTk * 1024 + dgHp) * 16 + 4
      dgInfo(23240 + rq) = worldTick
      dgInfo(24264 + rq) = 0
      dgInfo(25288 + rq) = 0
    else
      ' Side step under way: resume once there or after 3 s.
      dd = 0
      if dgInfo(24264 + rq) > 0 then
        dd = dgInfo(24264 + rq) \ 8
      end if
      if dd > 0 then
        sx = dgInfo(25288 + rq) mod 1048576
        if worldTick >= dd or distance(dgTk, dgHp, sx \ 1024, sx mod 1024) <= 1 then
          dgInfo(24264 + rq) = 0 - dgInfo(24264 + rq)
          sy = dgInfo(25288 + rq) \ 1048576
          if obsSub(kk) = PeonKind then
            if sy = 4 and dgInfo(26312 + rq) <> 0 then
              discardResult = harvest(obsId(kk), dgInfo(26312 + rq), 0)
            elseif sy = 6 or sy = 10 then
              depot = nearestDropOff(dgTk, dgHp, sy \ 10)
              if depot <> 0 then
                discardResult = deposit(obsId(kk), depot)
              end if
            elseif sy = 8 then
              tree = nearestTree(dgTk, dgHp)
              if tree >= 0 then
                discardResult = harvest(obsId(kk), tree, 1)
              end if
            end if
          elseif fireId(rq) = obsId(kk) then
            kMode(rq) = 0
          end if
          dgInfo(22216 + rq) = (dgTk * 1024 + dgHp) * 16 + dgInfo(22216 + rq) mod 16
          dgInfo(23240 + rq) = worldTick
        end if
      else
        dd = dgInfo(22216 + rq) \ 16
        if distance(dgTk, dgHp, dd \ 1024, dd mod 1024) >= 1 then
          ddx = 0
          if dgTk > dd \ 1024 then
            ddx = 1
          elseif dgTk < dd \ 1024 then
            ddx = -1
          end if
          ddy = 0
          if dgHp > dd mod 1024 then
            ddy = 1
          elseif dgHp < dd mod 1024 then
            ddy = -1
          end if
          dgInfo(22216 + rq) = (dgTk * 1024 + dgHp) * 16 + (ddx + 1) * 3 + ddy + 1
          dgInfo(23240 + rq) = worldTick
        elseif worldTick - dgInfo(23240 + rq) >= 72 then
          ' Candidate: in a moving state? (1 Moving, 2 Chasing, 4 ToMine,
          ' 6 ToDropGold, 8 ToTree, 10 ToDropWood; 12 ToBuild, 15 ToRepair
          ' with Unstick 2.)
          moved = 0
          if hpNow = 1 or hpNow = 2 or hpNow = 4 or hpNow = 6 or hpNow = 8 or hpNow = 10 then
            moved = 1
          end if
          if Unstick = 2 and (hpNow = 12 or hpNow = 15) then
            moved = 1
          end if
          if Unstick = 3 and obsSub(kk) = PeonKind then
            moved = 0
          end if
          if moved = 1 then
            foe = nearestEnemy(obsId(kk))
            fi = obsIndexOf(foe)
            if fi >= 0 then
              if distance(dgTk, dgHp, obsX(fi), obsY(fi)) <= 8 then
                moved = 0
              end if
            end if
          end if
          if moved = 1 and obsSub(kk) = PeonKind then
            ' At the mine (queued to enter, or just out with a load) or at
            ' the drop-off already: not stuck.
            if (hpNow = 4 or hpNow = 6) and obsMineAssignment(kk) <> 0 then
              fi = obsIndexOf(obsMineAssignment(kk))
              if fi >= 0 then
                if distance(dgTk, dgHp, obsX(fi) + 1, obsY(fi) + 1) <= 5 then
                  moved = 0
                end if
              end if
            end if
            if hpNow = 6 or hpNow = 10 then
              fi = obsIndexOf(nearestDropOff(dgTk, dgHp, hpNow \ 10))
              if fi >= 0 then
                if distance(dgTk, dgHp, obsX(fi) + 1, obsY(fi) + 1) <= 4 then
                  moved = 0
                end if
              end if
            end if
            ' A worker with an order in flight is left alone.
            if moved = 1 and flN > 0 then
              call flBusy(obsId(kk))
              if flB = 1 then
                moved = 0
              end if
            end if
          end if
          if moved = 1 and obsSub(kk) <> PeonKind then
            ' Combat units: archer-group units (archers, rush Soldiers,
            ' summons) on a travel order whose goal we know, and more than
            ' 5 tiles from it: march / walk (kMode 3, 9: gx, gy or the
            ' forward point), fall back (6), regroup (8), out of tower reach
            ' (5). Other kModes are fights or fresh. Unstick 4: every unit.
            if fireId(rq) = obsId(kk) then
              dd = kMode(rq)
              if dd = 3 or dd = 9 then
                if distance(dgTk, dgHp, gx, gy) <= 5 or distance(dgTk, dgHp, fwdX, fwdY) <= 5 then
                  moved = 0
                end if
              elseif dd = 6 then
                if distance(dgTk, dgHp, engHX, engHY) <= 5 then
                  moved = 0
                end if
              elseif dd = 8 then
                if distance(dgTk, dgHp, rgAx, rgAy) <= 5 then
                  moved = 0
                end if
              elseif dd = 5 then
                if distance(dgTk, dgHp, tSX, tSY) <= 5 then
                  moved = 0
                end if
              elseif dd = 12 then
                ' ThrRet flee point
                if distance(dgTk, dgHp, rtA(1024 + rq) \ 256, rtA(1024 + rq) mod 256) <= 5 then
                  moved = 0
                end if
              elseif Unstick < 4 then
                moved = 0
              end if
            elseif Unstick < 4 then
              moved = 0
            end if
          end if
          ' Back-off: from the 3rd strike within 30 s, wait 30 s per extra strike.
          dd = dgInfo(24264 + rq)
          if dd < 0 then
            dd = 0 - dd
          end if
          sy = dd mod 8
          dd = dd \ 8
          if moved = 1 and sy >= 2 then
            if worldTick - dd < 720 * (sy - 1) then
              moved = 0
            end if
          end if
          if moved = 1 then
            if worldTick - dd > 720 + 720 * sy then
              sy = 0
            end if
            ' Heading (from the last move), else toward the enemy side.
            dd = dgInfo(22216 + rq) mod 16
            ddx = dd \ 3 - 1
            ddy = dd mod 3 - 1
            if ddx = 0 and ddy = 0 then
              ddx = side
            end if
            ' Perpendicular (sx, ddy); odd strikes start on the other side.
            sx = 0 - ddy
            ddy = ddx
            if sy mod 2 = 1 then
              sx = 0 - sx
              ddy = 0 - ddy
            end if
            moved = 0
            call tryStep(obsId(kk), dgTk + sx * 3, dgHp + ddy * 3)
            if moved = 1 then
              dd = (dgTk + sx * 3) * 1024 + dgHp + ddy * 3
            else
              call tryStep(obsId(kk), dgTk - sx * 3, dgHp - ddy * 3)
              if moved = 1 then
                dd = (dgTk - sx * 3) * 1024 + dgHp - ddy * 3
              else
                call tryStep(obsId(kk), dgTk + sx * 5, dgHp + ddy * 5)
                if moved = 1 then
                  dd = (dgTk + sx * 5) * 1024 + dgHp + ddy * 5
                else
                  call tryStep(obsId(kk), dgTk - sx * 5, dgHp - ddy * 5)
                  if moved = 1 then
                    dd = (dgTk - sx * 5) * 1024 + dgHp - ddy * 5
                  end if
                end if
              end if
            end if
            if moved = 1 then
              sy = sy + 1
              if sy > 7 then
                sy = 7
              end if
              dgInfo(24264 + rq) = (worldTick + 72) * 8 + sy
              dgInfo(25288 + rq) = hpNow * 1048576 + dd
              dgInfo(26312 + rq) = 0
              if hpNow = 4 then
                dgInfo(26312 + rq) = obsMineAssignment(kk)
              end if
              print "UNSTICK "; obsId(kk) mod 100000; " "; obsSub(kk); " "; hpNow; " "; dgTk; " "; dgHp; " "; sy; " "; kMode(rq)
            end if
            dgInfo(23240 + rq) = worldTick
          end if
        end if
      end if
    end if
    kk = kk + 24
  wend
end if

if worldTick mod 1440 = 0 and worldTick > 0 then
  print "RUSH m "; minute; " g "; gNow; " w "; wNow; " peon "; peonCount; " gN "; goldN; " wN "; woodN; " arch "; nArch; " army "; nArmy; " food "; foodUsed; "/"; foodCap; " state "; rushState; " halls "; nHall; " dodges "; nDodge; " cat "; nCat; " cler "; nCler; " mage "; nMage
  if TgStep = 1 then
    print "RUSH tgstep "; dgInfo(29995)
  end if
end if
if DebugOn = 1 and worldTick mod 48 = 0 and rb <> 0 and rushState >= 1 and rushState <= 3 then
  ri = obsIndexOf(rb)
  if ri >= 0 then
    foe = nearestEnemy(rb)
    fi = obsIndexOf(foe)
    if fi >= 0 then
      print "dbg rb hp "; obsHp(ri); " st "; obsState(ri); " at "; obsX(ri); ","; obsY(ri); " foe k "; obsKind(fi); " s "; obsSub(fi); " o "; obsOwner(fi); " d "; distance(obsX(ri), obsY(ri), obsX(fi), obsY(fi)); " fst "; obsState(fi)
    end if
  end if
end if
if DebugOn = 1 and worldTick mod 120 = 0 then
  print "dbg g "; gNow; " w "; wNow; " peon "; peonCount; " gN "; goldN; " wN "; woodN; " want "; woodWant; " state "; rushState; " wanted "; wanted; " resG "; reserveGold; " q "; peonsQueued
end if
