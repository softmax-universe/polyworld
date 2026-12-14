' Light vs Dark overlord: "a-nost" (turn 283, release 2026.12.10.4).
'
' a-instr without Stables: the Mill, second Church rule and extra Barracks wait for the Blacksmith.
'
' a-instr header follows.
'
' Light vs Dark overlord: "a-instr" (turn 283, release 2026.12.10.4).
'
' nightjar:v41 with the same decisions in fewer BASIC instructions: v41 crossed the 300,000-instruction
' decision limit in 16 / 360 lvd-cheap games (the engine then disables the policy). Observation scan nested
' on kind / owner, each mine's distance computed once, cleric follow over a fighter list, and squad points
' memoized (tools/gen/a_instr.py).
'
' nightjar:v41 header follows.
'
' Light vs Dark overlord: "a-cheapc" (turn 282, release 2026.12.10.4).
'
' a-cheap with one cleric per 4 fighters up to 8 and up to 6 Barracks.
'
' nightjar:v40 header follows.
'
' Light vs Dark overlord: "a-mraid" (turn 277, release 2026.12.10.3).
'
' nightjar:v39 with a counter-raid. When macromackie is not the mirrored
' foe it razes one of our allies first (median ~8.2k) while its home holds
' 1-2 units and its army is ~100 tiles away; it does not recall the army
' when its home is hit (records/turn277-raid counterraid.out). Change:
'   * An at-war owner with raidMin (4) troops within raidR (8) of a
'     damaged finished allied building is razing an ally. If its home is
'     not on our row (the mirrored foe is the stream's target already),
'     the pressure stream goes to its home (across the map, its row: the
'     Battle Map rows are raidRow 46 apart; a seen Hall of that owner
'     within 20 replaces the estimate) until raidHold (3600) ticks after
'     the last such sighting. Each new raid prints a RAID line.
'
' nightjar:v39 header follows.
'
' Light vs Dark overlord: "a-huntr" (turn 275, release 2026.12.10.3).
'
' nightjar:v38 with continuous pressure on the mirrored foe. In lvd-seat40
' (turn 274, records/turn274-seat40) macromackie v40 in OUR seat beat v38
' 50 v 6 on the same 299 rosters (macro-foe W 47 v 18). It does not trade
' better (~1:1 before 12k v v38's ~1.8:1); it streams troops into the foe
' across its row: first foe peon kill 6.2k, first building razed 8.1k
' (v38 10.7k, none by 12k in 180 / 299), and it kills the opposing macro
' itself in 43 / 47 macro-foe wins. Turn 250's a-doct moved macro's
' production onto v36 but kept the gather-to-laneGo strike (6 v 48).
' Changes:
'   * Production, rush and knights as in v38.
'   * Hunt (a-hunt / a-huntr): the first wave leaves at pressMin (8)
'     troopers and the stream keeps going while pressKeep (3) stand. An
'     idle trooper within huntR (15) of the goal attacks (attackUnit) the
'     nearest at-war peon within huntR of the goal (up to 8 tracked from
'     last tick's goal), else fights as before. In lvd-seat40 mack40
'     locked onto peons in 8.2%% of unit-slots at 4.8-12k (v38 0.5%%) and
'     aimed 36%% of them at the mirrored home (v38 7%%).
'   * Pressure: until the army is ready (armyReady) and with no threat at
'     home, every trooper once pressMin (4) stand streams by attack-move
'     to the mirrored foe's Hall (same row, across the Battle Map; a seen
'     at-war Hall within 12 of the estimate replaces it) and fights what
'     it meets there (idle troopers leash onto foes within 12: peons,
'     troops, buildings). New trainees rally home, then follow. Once a
'     trooper arrives and no at-war Hall is known there, the stream goes
'     to the nearest at-war home (enemyHomeX / enemyHomeY) instead.
'
' nightjar:v38 header follows.
'
' Light vs Dark overlord: "a-chopw" (turn 266, release 2026.12.10.3).
'
' a-chop with fewer woodcutters. lvd-chop (records/turn266-chop) REJECT 18 v
' 21: wood +31% at 4.8k but gold -27% and troops 6 v 10 at 9.6k -- the early
' wood unlocks v37's wood-gated building plans, whose reserved gold stops
' peon training (local seed 4401: free gold -300 at tick 732 v 900).
' Change on top of a-chop:
'   * woodWant is scaled by chopNum / chopDen (3 / 4: wood per wood-state
'     peon-tick 0.099 -> 0.13-0.14 once walking is counted), so wood income
'     stays near v37's and the freed peons mine gold. 11 / 20 (the raw
'     chop-rate ratio) starved wood locally (gold banked 4-10k).
'   * The re-take runs only before chopUntil (14,400) ticks: one lvd-chop
'     game hit the BASIC instruction limit late.
'
' a-chop header follows.
'
' Light vs Dark overlord: "a-chop" (turn 266, release 2026.12.10.3).
'
' nightjar:v37 whose woodcutters re-take their tree every chopEvery ticks.
' Engine (sim.nim handleChopping): a load is 20 hits of 5 wood; the first
' hit lands FirstChopHitTicks = 17 ticks after a peon enters Chopping, then
' one hit per ChopSwingTicks = 37. A harvest order on a tree re-enters
' Chopping (stateTicks = ChopTicks = 720), so the next hit is again 17
' ticks away. Replays of 3 lvd-adopt macro-foe games (records/turn266-battle
' woodcycle.out, bin/lvd103t per-tick peon trace): macromackie's cutters
' re-enter Chopping one tick after every hit (5 wood per 18 ticks, 0.24-0.25
' wood per chopping tick); ours swing the full 37 (0.132). Over 1.2-3.6k
' macromackie gathers more wood with 3.7 wood peons than we do with 4.3.
' Change:
'   * Every chopEvery (20) ticks, each own peon in Chopping (obsState 9) gets
'     harvest() on the nearest tree to where it stands (its own or an
'     adjacent one), staggered by unit id over the order ticks. With the
'     3-tick command delay the order lands every 20 ticks, after the hit,
'     so each cutter makes 5 wood per 20 ticks instead of per 37.
'
' nightjar:v37 header follows.
'
' Light vs Dark overlord: "a-adopt" (turn 263, release 2026.12.10.3).
'
' nightjar:v36 that finishes abandoned foundations. In lvd-praid (turn
' 262) v36 never completed a Barracks in 13 / 493 games (12 losses; 12
' with cogent-lvd-core as a foe, 12% of its foe games): gold piled up to
' 15-37k with 0 troops. Hosted debug reruns of three of those seeds
' (records/turn263-bstall) show the Barracks foundation laid at 2.7-4.7k
' and never finished: the pkMax peons nearest a raider peon (cogent's
' wandering worker) include the peon constructing next to our Hall, and
' the engine pauses a foundation "until another peon adopts the site".
' haveBarracks counts the foundation, so no Barracks is planned again and
' nothing that needs a finished one (Blacksmith, troops) follows.
' Changes:
'   * Peons walking to a site or constructing (states 12 / 13) or
'     holding a plan are never drafted against a raider peon.
'   * An own foundation within adoptReach of home whose hp has not risen
'     for adoptStall ticks is adopted by the nearest free peon: build() on the foundation's own
'     origin resumes it (pw103 resumableSite) without paying again.
'     ADOPT lines go to the slot log.
'
' nightjar:v36 header follows.
'
' Light vs Dark overlord: "a-healef" (turn 245, release 2026.12.10.3).
'
' nightjar:v35 with Flesh Bind clerics. In lvd-seat37 (turn 241) and
' lvd-macro (turn 244) the first seat to fall decides: v35 converts 17-30%
' of games where an ally falls first and 80-82% where a foe falls first;
' macromackie v37 in our seat converts 64% and 97%, with 41 v 15 troops
' when the ally falls, and keeps ~5 clerics (losing only ~1.4 per game).
' pw103: clerics auto-heal by default (8 tiles, up to 25 hp per 7 ticks,
' 0.3 mana per hp; 85 mana at birth, +1 per 20 ticks, max 255 = ~850 hp)
' once Flesh Bind (750 g) is known at a Church (800 g + 500 wood). Changes:
'   * A Church once the Blacksmith is placed, ahead of the Stables (not while saving for a Hall),
'     then Flesh Bind there.
'   * Clerics at the Church: one per clericEvery (6) fighters, up to
'     clericMax (5). Clerics do not count toward combatCount (strike
'     thresholds unchanged), hold fire (each attack burns 5 mana) and walk
'     to their nearest own fighter every clericPeriod ticks.
'
' nightjar:v35 header follows.
'
' Light vs Dark overlord: "a-trush" (turn 239, release 2026.12.10.3).
'
' nightjar:v34 + an opening Tower rush on the lane foe, after Beliy v14
' (the #1 entrant). In lvd-long103 (records/turn239-rush) Beliy in our
' seat had its own Tower by 9.6k in 116 / 169 games; against v34 in the
' same seat and roster the foe team had 6 fewer peons and 5k less gold
' at 9.6k, and a foe seat lost its last Hall by 14.4k in 113 v 98 games.
' A first foe seat lost decides most games (turn 186). Changes:
'   * One peon (hold fire) walks at once to 7 tiles short of the foe Hall
'     mirrored across the Battle Map (a seen foe Hall within 12 replaces
'     the estimate).
'   * While it walks, a Lumber Mill comes before the first Barracks (the
'     Guard upgrade needs one); once a Mill stands, 550 gold / 200 wood
'     are held back for the Tower.
'   * The Tower goes within 7 of the foe Hall centre, nearest the middle
'     of the Hall and its mine (it covers the mining line; each refused
'     placement moves the site one more tile off that line), then becomes
'     a Guard Tower (500 / 150, held back too) and the peon repairs it.
'   * No foundation by rushEnd ticks, a lost peon or a lost Tower ends
'     the rush and the peon returns to work.
'
' Light vs Dark overlord: "a-twr" (turn 235, release 2026.12.10.3).
'
' nightjar:v33 + a home-tower response. In lvd-ff102 (turn 234) Beliy v14
' was a foe in all 21 games where v33 was eliminated with under 30k
' gathered. Locally (seed 3902) its worker builds a Tower beside our Hall
' at ~2,600 ticks and upgrades it to a Guard Tower; nearestEnemy returns
' buildings, so idle troopers leash onto it one at a time and die, peons
' fall 16 -> 7 and we never build an army. The threat check ignored
' peons and buildings. Changes:
'   * The pkMax own peons nearest an at-war peon within peonReach of home
'     attack it; they are released once it is gone.
'   * An at-war Tower within twrReach of home is the army's goal: at once
'     while it is a foundation or an unarmed base Tower (max hp 200), after
'     twrMass troops when armed. Until then the gather point keeps out of
'     its range and idle troopers do not leash onto it.
'
' Light vs Dark overlord: "a-ff" (turn 234, release 2026.12.10.2).
'
' nightjar:v32 ported to fire-and-forget commands. On 2026.12.10.2 every
' command returns 0 and lands bot_command_delay_ticks (3) later. v32 read
' build()'s 1 as "placed", so each wanted building swept build() over every
' open site in its search ring (local seed 3801: 2,405 accepted and 8,054
' refused builds in 14.4k ticks), and still-idle builders got harvest
' orders that landed after their build orders. Changes:
'   * trySite marks the site placed once its build() is sent.
'   * attackUnit on a seen goal Hall counts as sent (no attackMove after it).
'   * Economy orders (harvest assignment, build, research, training, rally)
'     and idle-unit orders go out only every ordPeriod ticks, after the
'     previous ones have landed.
'
' Light vs Dark overlord: "a-hallguard" (turn 232, release 2026.12.8.2).
'
' One change on a-pkg: enemy troops within defendRadius of ANY own Hall
' (last tick's list, finished or not), not only of home, count as a threat
' and pull the army there. Turn 232 doctrine diagnostic (records/turn232-
' doctrine): in the 56 lineups where v31 is eliminated and cogent v25 in
' our seat survives, cogent kills 44.7 troops (loses 36.9) at its
' expansion Halls, its army ~50 tiles out among them; a-pkg builds the
' same Halls but kills 3.4 there while losing 16.8 peons, its army 75-102
' tiles away. Expansion Halls become a defended line instead of food.
'
' a-pkg header follows.
'
' Light vs Dark overlord: "a-pkg" (turn 231, release 2026.12.8.2).
'
' Turn 231 seat diagnostic (records/turn231-seat82): cogent v25 / Beliy v10
' in OUR seat on the 400 lvd-odds3c82 rosters win 205 / 203 v v31 190
' (38 v 23 discordant, p .036, under the .025 diagnostic gate) and lose
' 85 v 144. Same seat, same lineups: Hall #2 7.2k v 9.6k, 2nd Barracks
' 8.4k v 14.4k, Halls 3.7 v 1.5 at 19.2k, gold +28% at 9.6k, troops
' trained 114 v 85 at 19.2k, while v31 banks ~5k idle wood. Each piece
' was REJECTed alone on 7.x (a-nsw, a-bar2h, a-exp5); this stacks them:
'   * a-nsw Hall #2 save: boomTick 3600, hallFloor 3, the save holds
'     while gold < 2000 OR wood < 1200, and the Barracks train nothing
'     while saving for Hall #2 (extra Barracks then follow Hall #2).
'   * hallMax 4 (Halls #3 / #4 at 9.6k / 15.6k earliest). While saving
'     for Halls #3 / #4 the Barracks keep v31's one-slot queue, so the
'     12-17k army is not starved as in a-exp5.
'   * Halls #3 / #4 wait for the 2nd Barracks (cogent 2 Barracks by 8.4k;
'     locally the Hall #3 save from 9.6k held it to 14.4k).
'
' a-v31-trace (nightjar:v31 + print-only trace) header follows.
'
' Light vs Dark overlord: "a-plansg0" (turn 215, release 2026.12.7.1).
'
' a-plan with siegeMax 0 (no catapults). On 2026.12.7.1 units faster than a
' catapult dodge visible stones by default (Self Preservation), so v25/v26's
' catapult gain (measured on 2026.12.2.4/2.2.5) may not carry over.
'
' a-plan header follows.
'
' nightjar:v30 ported to release 2026.12.7.1, where build() makes an unpaid
' plan: the worker walks to the site and the cost is charged only when the
' foundation is laid, so canBuild stays true after the order. v30 then
' issued duplicate plans (3 Barracks by 8,400 locally) and trained units
' with the gold its plans were waiting for (2-4 peons parked in state 12).
'   * A worker's pending plan (plannedBuildKind) counts as a busy site, and
'     no new site is ordered while one is pending.
'   * Pending plan costs are reserved: training and research use only the
'     gold and wood left after them, as when build() paid at once.
'
' Light vs Dark overlord: "a-smithpre" (turn 211, release 2026.12.2.5).
'
' One change on nightjar:v29 (a-kn0): the Blacksmith (900 g + 400 w) no
' longer waits for the second Town Hall (expFirst); it waits only while the
' due expansion saves gold (hallSave). Turn 211: v29's first weapons level
' lands at a median 11.1k vs aaron 6.0k / macromackie 7.8k because the
' Blacksmith, Stables and research all wait for Hall #2 (median 8.4k; TE1
' follows 1.8k later), so smithAfter is inert (a-smith2: 200 / 200 games
' identical). Research and Stables still wait for Hall #2.
'
' Light vs Dark overlord: "a-kn0" (turn 210, release 2026.12.2.5).
'
' Dose step on a-knfloor (turn 209, soldierFloor 3: REJECT 7 v 5 but
' kill-positive: lost 65.0 v 69.1, killed 91.8 v 88.0, eliminated 53 v
' 58). One change on nightjar:v28 (a-amove): soldierFloor 8 -> 0, so once
' Stables and Blacksmith stand the Barracks train only knights (and
' catapults); soldiers are trained only before that.
'
' Light vs Dark overlord: "a-amove" (turn 206, release 2026.12.2.5).
'
' One change on nightjar:v27 (a-boom8): a trooper sent at a nearby foe (idle
' troopers within leashReach, edge squads within foeReach) attack-moves to
' the foe's tile instead of attackUnit. Turn 206 raid trace (records/
' turn206-raidtrace, 10 same-seed reruns of v27 home raids, all identical):
' when a raid hits, most of our troops are UnitChasing (17818: 14 of 14 at
' t 7,741) and 4-7 aaron soldiers kill 14 of ours for 1. Engine (pw225 sim
' handleCombat / acquireTarget, bots nearestEnemy): nearestEnemy is the
' nearest at-war entity of any kind (peon, Farm), an explicit attackUnit
' chases that one target and never strikes the units hitting it, while an
' attack-move unit rescans and strikes in-range units lowest hp first.
'
' nightjar:v27 (a-boom8) header follows.
'
' Light vs Dark overlord: "a-boom8" (turn 190, release 2026.12.2.5).
'
' An expansion economy on nightjar:v26, timed from live replays of the
' league #1 cogent-lvd-core:v8 (turn 190, tools/lvd_econ.nim, 8 live games,
' records/turn190-econ): cogent puts about half its peons on wood early
' (5 of 11 by t 2,400, 8 of 15 by 4,800; v26 3 of 10, 5 of 13), founds a
' second Town Hall about 25-38 tiles out by the nearest outer mine and
' takes its first gold there at t ~7,000, then mines ~850 gold per gold
' peon per 2,400 ticks (v26 ~530-610 with one depot). v26 instead holds
' 1,600-3,300 idle gold from t 2,400 to 7,200 while wood-starved.
'   * Half the peons cut wood until a second Hall is finished.
'   * From boomTick, one new Hall per boomGap ticks (up to hallMax), by the
'     mine nearest home holding expandMin gold whose nearest own Hall is
'     more than hallSpace away (within boomReach of home), once
'     hallFloor troops stand and home is not threatened. While saving for
'     it, Farms, extra Barracks and research wait and the Barracks queue
'     one soldier at a time (cogent bq=1; v26 2).
'   * Expansion first: until the second Hall stands or boomTick + boomGap,
'     the Blacksmith, Stables and research wait (cogent has none by 8,400)
'     and peons stop at hallPeons (cogent 15-16 from t 4,200 to 7,200).
'   * Extra Barracks follow the second Hall without waiting for Stables
'     (cogent 2 Barracks by 9,600).
'   * Gold mines are ranked by distance to the nearest finished own Hall;
'     up to 2 + Halls mines are worked; an idle peon takes the nearest mine
'     that is not saturated.
'   * Every finished Hall trains peons, up to peonCap + peonPerHall for each
'     extra finished Hall.
'
' nightjar:v26 (a-sg10) header follows.
'
' Light vs Dark overlord: "a-sg10" (turn 179, release 2026.12.2.4).
'
' Catapult dose on nightjar:v25 (a-siegem): catapults are the measured
' lever (turn 178, 15 vs 3 vs v24), present in 116/200 final states at the
' cap of 6. Raise the cap to 10 and allow one per 3 combat units (was 5).
'
' a-siegem header follows.
'
' Light vs Dark overlord: "a-siegem" (turn 178, release 2026.12.2.4).
'
' a-siege's catapult support (turn 163) stacked on nightjar:v24 (a-techm).
' On v22 / a-tech, catapults cut losses by ~1/3 and raised kills ~40% in
' three blocks (12 v 11, 13 v 7, 6 v 10) but slowed the strike: class-11
' wins became draws. The leashed, upgraded v24 converts trade gains that
' were null on v22 (a-leash, mine3, a-tech), and its draws end with the
' last foe's base standing (turn 176), which catapults raze fastest.
'   * Once Blacksmith and Stables stand, build a Lumber Mill (500 + 300)
'     before more Barracks.
'   * With the Mill standing, a Barracks trains a catapult instead of a
'     knight while catapults < siegeMax and catapults * siegeEvery <
'     combat units; knights wait for its gold.
'   * Catapults never join an edge-patrol squad; they march with the army.
'
' a-techm header follows.
'
' Light vs Dark overlord: "a-techm" (turn 177, release 2026.12.2.4).
'
' a-tech's tech path (turn 160) stacked on nightjar:v23 (a-leashm). On
' v22, a-tech closed the upgrade gap (gold trade 2.60 -> 1.53; TE1 7.8k,
' RP1 8.4k, TE2 12.6k vs 12.6k / 12.0k / almost never) but went 8 vs 9:
' the trade gain died with troopers lost alone (idle chase) and the
' reserve cost ~7 troops at the 9.6k strike. v23 keeps the army together
' (leash) and gathers +14% gold (mine3), the same stack lesson that turned
' two nulls into 19 vs 5.
'   * Blacksmith first (ahead of Farms) once smithAfter soldiers exist;
'     Blacksmith and Stables before the second Barracks.
'   * Weapons before armor (alternating), since the army is soldiers.
'   * Soldiers train only above techReserve gold (900 while the Blacksmith
'     is due, then the next research's price while it is idle).
'   * NOT a-tech's wood rule (miners beyond goldCrew cut wood): mine3
'     already sends those miners to outer mines.
'
' a-leashm header follows.
'
' Light vs Dark overlord: "a-leashm" (turn 176, release 2026.12.2.4).
'
' a-leash plus a-mine3's gold routing (turn 159), stacked. Turn-176 draw
' study (records/turn176-signal): in 221 draws that end with one foe left,
' at its last ally's death our army holds 13 troops (21 in wins), sits
' ~100 tiles from the foe and is gold-dead (turn 158: median gold 300,
' 10.8k wood banked). a-mine3 alone gathered +13% gold on hosted games but
' its extra trainees died (trained 84 vs 72, lost 72 vs 66); a-leash stops
' idle trainees walking off alone to foes seen through allied vision.
'   * goldReach 34; nearest mine filled to 6 tracked miners, then outer
'     mines to 8; woodWant peonTotal \ 6 while wood >= 2,000.
'
' a-leash header follows.
'
' Light vs Dark overlord: "a-leash" (turn 174, release 2026.12.2.4).
'
' One change on nightjar:v22 (a-lane). An idle trooper attacked
' nearestEnemy(id), which the host answers with the nearest at-war entity
' anywhere in the snapshot, with no range limit (src bots.nim
' nearestEnemyProc), including foes seen only through allied vision. Local
' lvd223 battle seed 3741 (a-technl, records/turn174-technl): with the
' march off, 18-20 idle soldiers walked ~33 tiles toward an allied row at
' ~10k and all 20 died; onset.out (records/turn174-guard): in 92 / 100
' eliminations our army was last seen at >= half strength > 40 tiles out.
'   * Idle troopers engage only a foe within leashReach (12) tiles of
'     themselves; otherwise they gather or follow the army's destination.
'
' a-lane header follows.
'
' Light vs Dark overlord: "a-lane" (turn 158, release 2026.12.2.1).
'
' One change on a-bfirst. Turn-157 march study (records/turn157-march,
' tools/lvd_march.nim, v21's 80 Battle Map games): v21 holds >= 12 troops
' and >= 1.5x its lane opponent's at a median t 10,800 (51 games) but its
' army leaves home at a median t 15,600; 13 games lead and never march
' (armyGo 32 is never reached), and the lane opponent dies in only 19.
'   * The army also marches at laneGo troops when it holds laneRatio/2
'     times the most troops of the target (enemyPlayer, the lane opponent
'     while it lives) seen at once in the last laneMemory ticks.
'
' a-bfirst header follows.
'
' Light vs Dark overlord: "a-bfirst" (turn 157, release 2026.12.2.1).
'
' One change on nightjar:v21 (a-farm). Release 2026.12.2.1 (upstream 7d04550,
' live from round 2638) plays the 3v3 Competition on Battle Map: teammates
' share a side, one lane per opposing pair, enemies arrive early. Local
' lvd21 seed 3402 (a-farm + 5 x base, battle): a-farm built four Farms
' (1,200 wood) before its first Barracks at t 6,000, had 0 troops when ~12
' base soldiers arrived and was eliminated at t 8,400.
'   * Until the first Barracks exists, a Farm is built only when food is
'     full, so the wood goes to the Barracks first.
'   * Includes a-fix: squadPoint scans ring borders only (same tile, under
'     a third of the cost; the full-square scan hit the 300k instruction
'     limit at edge-squad start on Battle Map).
'
' a-farm header follows.
'
' Light vs Dark overlord: "a-farm" (turn 156, release 2026.12.1.5).
'
' One change on nightjar:v20 (a-corners3): food comes from Farms instead of
' Town Halls. Release 2026.12.1.4 (upstream 1e604be) raised the Town Hall
' to 2000 gold + 1200 wood (was 400 + 400) for 10 food; a Farm is 500 + 300
' for 4. Live round 2636 (first 3v3 round, 1.5, lvd15 traces): v20 sat at
' food 10/10 with 0 troops and 4 idle barracks from t 1,800 to ~12,600 in
' all 10 of its games (median 0 troops at t 12,000; Beliy v4, the only
' farm builder among Hall-food bots, 16) and was eliminated in 8.
'   * The food building is a Farm when food is within foodSlack of the cap.
'
' a-corners3 header follows.
'
' Light vs Dark overlord: "a-corners3" (turn 150, release 2026.12.1.3).
'
' Fix on a-corners. Seed 6110 of block turn150-corners: cogent-lvd-macro's
' last structure was a Hall shell (hp 1, no peons) at the corner 3,3 while
' a-corners stood at 78 troops, at war with it. The top-left patrol point
' 6,6 was forest; the diagonal nudge gave up at 18,18, 15 tiles away, and
' troops see 5-6 tiles, so no squad ever saw the shell.
'   * A patrol point is the open tile nearest the point on the edge line
'     (inset huntInset 3, where the corner Halls stand), searched within
'     pointReach tiles, instead of a diagonal nudge from inset 6.
'   * squadPoints 13 per edge (about 12 tiles apart), for sight 5-6.
'
' a-corners header follows.
'
' Light vs Dark overlord: "a-corners" (turn 150, release 2026.12.1.3).
'
' Changes on nightjar:v19 (a-mass32). Turn-149 live-like block (records/
' turn149-perim): in 42 of v19's 80 games v19 survived to a draw with its
' army (typically 78 troops); in 35 of those every surviving rival had no
' army, and in 23 the only survivor was cogent-lvd-macro, alive on Town
' Halls (often unfinished) in the map corners and along the edges that
' v19's army never visits. a-perim toured the edges with the WHOLE army and
' abandoned armed rivals; this keeps the main army as it is.
'   * Hall memory keeps every rival's Halls, not only those at war, so a
'     Hall scouted early is known when its owner becomes the target.
'   * From huntTick, while the army has huntMin troops (it keeps hunting
'     down to huntOff), troops with obsId mod squadMod < squadShare form four
'     squads;
'     squad q patrols map edge q back and forth over squadPoints points
'     (inset huntInset), razing at-war Halls, peons and troops it sees
'     within foeReach. A point counts as reached after squadTimeout ticks.
'     Defense of home still takes every troop.
'
' a-mass32 header follows.
'
' Light vs Dark overlord: "a-mass32" (turn 140, release 2026.12.1.3).
'
' One change on nightjar:v18 (a-defend): the army marches out at armyGo = 32
' troops instead of 16. Turn-140 kill traces of 80 hosted games: where
' macromackie v13 razed v18 first, v18 marched at 16 (~t=8,400-9,000), lost
' half its army to a neighbor, and v13, still massing at home (25-33
' soldiers), then beat the remnant 2.7:1 in gold and razed the base.
'
' a-defend header follows.
'
' Change on top of a-reorder, from v17's live loss in round 2617
' (ereq_fbf01843): its first wave marched to a farther player while
' macromackie v12, its close neighbor, ground the base down in waves.
'   * When at least threatMin enemy troops are within defendRadius of home,
'     the destination becomes the first of them (on a 4-tile grid so it does
'     not change every tick) and every troop, ready army or not, goes there.
'
' Turn 138 change on top of a-hallknight (nightjar:v17), from six of v17's
' seven live draws in round 2617 traced per unit: from about tick 22,800
' the whole army (39-78 troops) stayed in the Moving state toward stale
' points to the end, while weak opponents (one only an unfinished Hall)
' survived. Only idle troops took orders, and a crowd attack-moving to a
' point it cannot all reach never goes idle.
'   * When the destination changes, and every reorderTicks, every military
'     unit in the Moving state (obsState 1) is re-ordered to it.
'   * A Hall-less destination counts as reached after goTimeout ticks.
'
' a-hallknight header follows.
'
' Turn 137 changes on top of a-conquer, from the traced live win of
' macromackie-lvd:v11 (round 2615, ereq_16eec663):
'   * Food comes from Town Halls (10 food, 400g/400w, 2500 HP, a drop site
'     and elimination insurance) instead of Farms (4 food, 500g/300w).
'   * Each mine admits one miner at a time, so nearestMine piles every miner
'     into one queue. Gold peons rotate over the goldK nearest mines to home.
'   * One Barracks, Blacksmith, Stables, then more Barracks; Runed Plating and
'     Tempered Edges (armor first) and knights once both exist. A soldier
'     deals 9 basic + 1 piercing, so +4 armor on a 5-armor knight leaves it 1.
'   * Production queues are kept short so gold is not locked in queues.
'   * The army regroups (armyReady clears) when it falls below armyRegroup.
'   * Trainees spawn only on a free tile beside their producer, and idle
'     troops crowding a Barracks froze its queue for ~4,000 ticks locally:
'     every Barracks rallies to a gather point rallyDist tiles toward the
'     nearest enemy, and idle troops at home walk there.
'   * Wood/gold peons are balanced by observed counts (states 8-11 wood,
'     4-7 gold); a miner is retasked to wood while gold piles up.
'   * The target is enemyPlayer (the host's nearest at-war player, whose
'     home enemyHomeX/Y names); a-conquer used neighbor(0), a different
'     distance ranking, and its army then swept mines instead of the home.
'     Halls of every at-war player are remembered with their owner. After
'     the home, the army sweeps unvisited mines nearest the target's home.
'     Arrival counts any troop near the point, not only idle ones (a
'     crowded attack-move never goes idle, which froze the sweep locally).
'
' a-conquer header follows.
'
' Release 2026.12.1.x changed the win rule: a match that reaches the tick
' limit with more than one survivor has NO winner (sim.nim checkVictory:
' winner = -1, every seat scores 0). Only the last player standing scores.
' nightjar:v16 never declares war, so it cannot win any game. This policy
' starts from the bundled 2026.12.1.2 base.bas (current economy, unit
' roster and BASIC dialect) and changes three things:
'   * Diplomacy: one war target at a time, the nearest living opponent,
'     once the army is ready; every other opponent is offered an alliance
'     (shared vision, no combat) and its offers are accepted.
'   * Army: idle troops fight what they see, else attack the target's
'     remembered Town Halls (an elimination needs every Hall razed), else
'     its home, else sweep gold mines where expansion Halls stand.
'   * Peons are capped by peon count (peonCap), not by total units, so the
'     economy keeps growing with the army.
'   * Production: farms foodSlack ahead of need up to the 100 cap, up to
'     barracksMax barracks once gold piles up, training at every barracks;
'     up to siteMax sites at once, drafting a woodcutter when no peon is
'     idle (base.bas only builds with an idle peon, so it banks 20k gold);
'     idle peons split gold/wood 1:1 instead of 2:1.
'
'
' You command one player, not one unit. Every decision runs from the top of
' this file with a fresh instruction budget each tick. Globals and
' arrays survive between decisions; registers do not.
'
' BUDGET. You get 300000 instructions and 400000 work units per decision.
' That sounds like a lot and it is not: a loop over every unit nested inside
' a loop over every unit will blow through it, the script will be marked
' failed, and your player will stand still for the rest of the match. Scan
' the observation list ONCE and use the nearest* host calls, which do their
' searching inside the host where it is cheap.
'
' READ-ONLY VALUES
'   selfPlayer enemyPlayer playerCount enemyHomeX enemyHomeY
'   worldTick gold wood foodUsed foodCap
' enemyPlayer is the nearest player at war with us, or -1 when at peace.
' neighborCount and neighbor(rank) list living opponents, closest first.
' Ranking uses starting-base distance, with player IDs breaking ties.
' tickRate is the number of simulation ticks per second.
'   obsCount ownUnits ownBuildings homeX homeY mapSize decisionPeriod
'
' OBSERVATIONS, index 0 to obsCount - 1. The list is ordered: your buildings
' first, then your units, then whatever of the enemy's you can currently see,
' then gold mines, then the nearest tree tiles. Fog of war is real; anything
' you cannot see is simply absent.
'   obsId(i) obsKind(i) obsOwner(i) obsSub(i) obsX(i) obsY(i)
'   obsHp(i) obsMaxHp(i) obsState(i) obsResource(i) obsIndexOf(id)
'   obsIdle(i) obsUnderConstruction(i) obsFailed(i) obsDropOff(i)
'   obsCarrying(i)
' obsKind: 1 building, 2 unit, 3 gold mine, 4 tree.
' obsSub for units: 0 peon, 1 soldier, 2 archer, 3 mage,
'   4 knight, 5 catapult, 6 cleric, 7 summon.
' obsSub for buildings: 0 hall, 1 farm, 2 barracks, 3 lumber mill,
'   4 tower, 5 stables, 6 church, 7 blacksmith.
' obsIdle is true for a unit taking no orders or a finished building.
' For a tree, obsId is a tile index and obsResource is the wood left.
'
' Bassy `and`, `or`, and `not` are bitwise. Comparisons return -1 or 0.
' Host condition readers return 1 or 0; use reader(i) = 0 to negate one.
'
' QUERIES
'   distance(x1, y1, x2, y2)   nearestEnemy(unitId)
'   nearestOwnIdle(kind, x, y) nearestMine(x, y)   nearestTree(x, y)
'   nearestDropOff(x, y, wantWood)                 canPlace(kind, x, y)
'   tilePassable(x, y) tileVisible(x, y) tileExplored(x, y)
'   unitCostGold(k) unitCostWood(k) unitFood(k) unitTrainTicks(k)
'   unitRange(k) unitHp(k)
'   buildCostGold(k) buildCostWood(k) buildTicks(k) buildFootprint(k)
'   buildWidth(k) buildDepth(k)
'   buildFood(k) canBuild(k) canTrain(buildingId, unitKind)
'   canUpgradeTower(buildingId, path) towerUpgrade(buildingId)
' Building positions are the minimum x/y corner; width runs along x and
' depth along y. buildFootprint returns the larger of the two dimensions.
'
' COMMANDS, all return 1 when accepted and 0 when refused.
'   moveUnit(id, x, y)          attackMove(id, x, y)
'   attackUnit(id, targetId)
'   harvest(id, target, isTree) build(peonId, kind, x, y)
'   train(buildingId, kind)     setRally(buildingId, x, y)
'   upgradeTower(buildingId, path)
'   cancel(id)                  orderFailed(id)
' Tower paths are 1 Guard and 2 Cannon; a base Tower cannot attack.
' harvest wants a mine id with isTree 0, or a tile index with isTree 1.
' attackMove marches to a tile but stops to fight whoever it sees.
' moveUnit ignores everyone and walks through.
'
' DIPLOMACY
' relation(player): 0 neutral, 1 warning, 2 war, 3 allied, 4 ending.
' Only war permits combat. Direct allies share vision.
' relationTicks(player), relationInitiator(player), sharesVision(player)
' offerKind(player): 0 none, 1 peace, 2 alliance.
' offerSender(player), offerId(player), offerTicks(player)
' declareWar(player), withdrawWar(player), endAlliance(player)
' offerPeace(player), offerAlliance(player)
' acceptOffer(player, id), declineOffer(player, id), withdrawOffer(player, id)
' Reply with the exact current offer ID. Commands return 1 or 0.

sub trySite(siteX, siteY)
  if placed <> 0 or canPlace(wanted, siteX, siteY) = 0 then
    exit sub
  end if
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
  discardResult = build(builderPeon, wanted, siteX, siteY)
  placed = 1
end sub

' Sets squad q's patrol point: step sqStep(q) of squadPoints along map edge q
' (top, right, bottom, left), inset huntInset, moved to the nearest open tile
' within pointReach.
sub pointAt(q, ptStep, ptForce)
  ' a-instr: squad point ptStep of edge q into ptX, ptY; memoized unless ptForce.
  memoK = q * squadPoints + ptStep
  ' A point with no open tile within pointReach (sqMF 0) stays the edge tile itself.
  memoOk = 0
  if ptForce = 0 and sqMT(memoK) > 0 and worldTick - sqMT(memoK) < squadMemo then
    if sqMF(memoK) = 0 or tilePassable(sqMX(memoK), sqMY(memoK)) = 1 then
      memoOk = 1
    end if
  end if
  if memoOk = 1 then
    ptX = sqMX(memoK)
    ptY = sqMY(memoK)
  else
    perLo = huntInset
    perHi = mapSize - 1 - huntInset
    edgePos = perLo + (perHi - perLo) * ptStep \ (squadPoints - 1)
    if q = 0 then
      edgeX = edgePos
      edgeY = perLo
    end if
    if q = 1 then
      edgeX = perHi
      edgeY = edgePos
    end if
    if q = 2 then
      edgeX = edgePos
      edgeY = perHi
    end if
    if q = 3 then
      edgeX = perLo
      edgeY = edgePos
    end if
    ptX = edgeX
    ptY = edgeY
    bestReach = 100000
    ring = 0
    while ring <= pointReach and bestReach > ring
      dy = 0 - ring
      while dy <= ring
        ' Only the ring's border, in the old row-major order: interior rows
        ' visit dx = -ring and dx = ring only.
        dx = 0 - ring
        dxStep = 1
        if dy > 0 - ring and dy < ring and ring > 0 then
          dxStep = ring + ring
        end if
        while dx <= ring
          px = edgeX + dx
          py = edgeY + dy
          if px >= 0 and py >= 0 and px < mapSize and py < mapSize then
            if tilePassable(px, py) = 1 and bestReach > ring then
              bestReach = ring
              ptX = px
              ptY = py
            end if
          end if
          dx = dx + dxStep
        wend
        dy = dy + 1
      wend
      ring = ring + 1
    wend
    sqMX(memoK) = ptX
    sqMY(memoK) = ptY
    sqMT(memoK) = worldTick
    sqMF(memoK) = 0
    if bestReach <= pointReach then
      sqMF(memoK) = 1
    end if
  end if
end sub

sub squadPoint(q)
  call pointAt(q, sqStep(q), 0)
  sqX(q) = ptX
  sqY(q) = ptY
end sub


dim tgtId(48)
dim tgtX(48)
dim tgtY(48)
dim tgtSeen(48)
dim tgtOwner(48)
dim visitedMine(48)
dim mineX(48)
dim mineY(48)
dim mineIdA(48)
dim mineLeft(48)
dim goldMine(8)
dim goldMX(8)
dim goldMY(8)
dim ownHX(8)
dim ownHY(8)
dim ownHId(8)
dim keepHX(8)
dim keepHY(8)
dim gwId(4)
dim sqStep(4)
dim sqDir(4)
dim sqSince(4)
dim sqX(4)
dim sqY(4)
dim sqArr(4)
dim sqNew(4)
dim asgId(41)
dim asgMine(41)
dim asgSeen(41)
dim mineCnt(8)
dim pkId(8)
dim stId(6)
dim stHp(6)
dim stT(6)
dim stSeen(6)
dim huntId(8)
dim huntX(8)
dim huntY(8)
dim dmgX(4)
dim dmgY(4)
dim raidCnt(8)
dim mineD(48)
dim flX(160)
dim flY(160)
dim flI(160)
dim sqMX(52)
dim sqMY(52)
dim sqMT(52)
dim sqMF(52)

' Conquest diplomacy, reconsidered each second and after eliminations.
armyGo = 32
armyRegroup = 6
peonCap = 22
foodSlack = 6
siteMax = 2
barracksMax = 6
goldReach = 34
mineCap0 = 6
mineCapFar = 8
woodBank = 2000
soldierFloor = 0
' a-cheap: 0 = the Barracks never switch to knights.
knightOn = 0
rallyDist = 10
reorderTicks = 720
defendRadius = 16
threatMin = 3
goTimeout = 3600
huntTick = 15000
huntMin = 40
huntOff = 24
squadMod = 5
squadShare = 1
chopEvery = 20
chopNum = 3
chopDen = 4
chopUntil = 14400
squadPoints = 13
huntInset = 3
pointReach = 8
squadTimeout = 900
' a-instr: a squad point found in the last squadMemo ticks is reused while its tile is passable.
squadMemo = 3600
foeReach = 10
leashReach = 12
peonReach = 12
pkMax = 3
adoptStall = 600
adoptReach = 45
twrReach = 20
twrMass = 5
smithAfter = 4
laneGo = 16
laneRatio = 3
laneMemory = 3600
siegeEvery = 3
siegeMax = 0
hallMax = 4
hallFloor = 3
hallPeons = 16
boomTick = 3600
boomGap = 6000
expandMin = 8000
hallSpace = 14
boomReach = 70
peonPerHall = 6
rushEnd = 7200
FleshBindId = 6
clericEvery = 4
clericMax = 8
clericPeriod = 24
clericNear = 3
rushStage = 7
pressOn = 1
pressMin = 8
pressKeep = 3
pressHoldT = 600
huntR = 15
raidMin = 4
raidR = 8
raidHold = 3600
raidRow = 46
if worldTick >= nextDiplomacyTick or neighborCount <> lastNeighborCount then
  nextDiplomacyTick = worldTick + tickRate
  if neighborCount <> lastNeighborCount then
    ' Drop remembered Halls of eliminated players.
    k = 0
    while k < tgtN
      alive = 0
      r = 0
      while r < neighborCount
        if neighbor(r) = tgtOwner(k) then
          alive = 1
        end if
        r = r + 1
      wend
      if alive = 0 then
        tgtN = tgtN - 1
        tgtId(k) = tgtId(tgtN)
        tgtX(k) = tgtX(tgtN)
        tgtY(k) = tgtY(tgtN)
        tgtSeen(k) = tgtSeen(tgtN)
        tgtOwner(k) = tgtOwner(tgtN)
      else
        k = k + 1
      end if
    wend
  end if
  lastNeighborCount = neighborCount
  targetPlayer = 0 - 1
  if armyReady = 1 then
    if enemyPlayer >= 0 then
      targetPlayer = enemyPlayer
    else
      if neighborCount > 0 then
        targetPlayer = neighbor(0)
      end if
    end if
  end if
  if targetPlayer <> lastTarget then
    lastTarget = targetPlayer
    swept = 0
    visitedN = 0
  end if
  neighborRank = 0
  while neighborRank < neighborCount
    otherPlayer = neighbor(neighborRank)
    isTarget = 0
    if otherPlayer = targetPlayer then
      isTarget = 1
    end if
    pendingOffer = offerKind(otherPlayer)
    if pendingOffer <> 0 then
      pendingId = offerId(otherPlayer)
      if offerSender(otherPlayer) <> selfPlayer then
        if isTarget = 1 then
          discardResult = declineOffer(otherPlayer, pendingId)
        else
          discardResult = acceptOffer(otherPlayer, pendingId)
        end if
      else
        if isTarget = 1 then
          discardResult = withdrawOffer(otherPlayer, pendingId)
        end if
      end if
    end if

    ' 0 neutral, 1 war warning, 2 war, 3 allied, 4 alliance ending.
    diplomaticState = relation(otherPlayer)
    if isTarget = 1 then
      if diplomaticState = 3 then
        discardResult = endAlliance(otherPlayer)
      end if
      if diplomaticState = 0 then
        discardResult = declareWar(otherPlayer)
      end if
    else
      if diplomaticState = 1 and relationInitiator(otherPlayer) = selfPlayer then
        discardResult = withdrawWar(otherPlayer)
        diplomaticState = relation(otherPlayer)
      end if
      if diplomaticState = 0 then
        discardResult = offerAlliance(otherPlayer)
      end if
      if diplomaticState = 1 or diplomaticState = 2 then
        discardResult = offerPeace(otherPlayer)
      end if
    end if
    neighborRank = neighborRank + 1
  wend
end if

decisions = decisions + 1
' Orders sent this tick land after ordPeriod - 1 ticks at most.
ordPeriod = 4
ordTick = 0
if worldTick mod ordPeriod = 0 then
  ordTick = 1
end if

PeonKind = 0
SoldierKind = 1
ArcherKind = 2
MageKind = 3
KnightKind = 4
CatapultKind = 5
ClericKind = 6
GuardTowerPath = 1
HallKind = 0
FarmKind = 1
BarracksKind = 2
MillKind = 3
TowerKind = 4
StablesKind = 5
ChurchKind = 6
BlacksmithKind = 7

' One pass over the observation list. Everything below reads these.
myHall = 0
ownHN = 0
hallsDone = 0
myBarracks = 0
myMill = 0
myTower = 0
myStables = 0
myChurch = 0
myBlacksmith = 0
farmCount = 0
busySites = 0
planN = 0
planGold = 0
planWood = 0
peonsIdle = 0
soldierCount = 0
combatCount = 0
enemyTarget = 0
builderPeon = 0
spareBuilder = 0
peonTotal = 0
barracksCount = 0
haveBarracks = 0
haveSmith = 0
haveStables = 0
haveChurch = 0
clericCount = 0
haveMill = 0
catapultCount = 0
mineN = 0
woodPeons = 0
goldWalker = 0
gwN = 0
threatN = 0
laneNow = 0
pressOwn = 0
pressFoe = 0
huntN = 0
dmgN = 0
rk = 0
while rk < 8
  raidCnt(rk) = 0
  rk = rk + 1
wend
rushAt = 0 - 1
rushResG = 0
rushResW = 0
hTwr = 0
twrD = 1000
hPeon = 0
hPeonD = 1000
adoptId = 0

index = 0
while index < obsCount
  kind = obsKind(index)
  ' a-instr: nested on kind and owner (same blocks, same order per observation).
  if kind = 2 then
    owner = obsOwner(index)
    if owner = selfPlayer then
      flags = obsIdle(index)
      what = obsSub(index)
      if what = SoldierKind then
        soldierCount = soldierCount + 1
      end if
      if what = CatapultKind then
        catapultCount = catapultCount + 1
      end if
      if what <> PeonKind and what <> ClericKind then
        combatCount = combatCount + 1
      end if
      if what = ClericKind then
        clericCount = clericCount + 1
      end if
      if what = PeonKind and obsId(index) = rushId and rushId <> 0 then
        rushAt = index
        pk = plannedBuildKind(rushId)
        if pk >= 0 then
          planGold = planGold + buildCostGold(pk)
          planWood = planWood + buildCostWood(pk)
        end if
      end if
      if what = PeonKind and (obsId(index) <> rushId or rushId = 0) then
        peonTotal = peonTotal + 1
        pk = plannedBuildKind(obsId(index))
        if pk >= 0 then
          planN = planN + 1
          planGold = planGold + buildCostGold(pk)
          planWood = planWood + buildCostWood(pk)
        end if
        ' Harvesting peons are rarely idle: a woodcutter on its way to a tree
        ' (state 8, empty-handed) is drafted as the builder.
        peonState = obsState(index)
        if peonState = 8 then
          spareBuilder = obsId(index)
        end if
        if peonState >= 8 and peonState <= 11 then
          woodPeons = woodPeons + 1
        end if
        if peonState = 4 and obsCarrying(index) = 0 then
          goldWalker = obsId(index)
          if gwN < 4 then
            gwId(gwN) = obsId(index)
            gwN = gwN + 1
          end if
        end if
      end if
      if what = PeonKind and flags = 1 and (obsId(index) <> rushId or rushId = 0) then
        peonsIdle = peonsIdle + 1
        if builderPeon = 0 then
          builderPeon = obsId(index)
        end if
      end if
      if pressLX > 0 then
        if what <> PeonKind and what <> CatapultKind and what <> ClericKind then
          if distance(pressLX, pressLY, obsX(index), obsY(index)) <= 12 then
            pressOwn = pressOwn + 1
          end if
        end if
      end if
      if owner = enemyPlayer and what <> PeonKind then
        laneNow = laneNow + 1
      end if
    else
      if owner >= 0 then
        what = obsSub(index)
        rel = relation(owner)
        if pressGX > 0 and huntN < 8 then
          if what = PeonKind and rel = 2 then
            if distance(pressGX, pressGY, obsX(index), obsY(index)) <= huntR then
              huntId(huntN) = obsId(index)
              huntX(huntN) = obsX(index)
              huntY(huntN) = obsY(index)
              huntN = huntN + 1
            end if
          end if
        end if
        if pressLX > 0 and rel = 2 then
          if what <> PeonKind and what <> CatapultKind and what <> ClericKind then
            if distance(pressLX, pressLY, obsX(index), obsY(index)) <= 12 then
              pressFoe = pressFoe + 1
            end if
          end if
        end if
        if owner = enemyPlayer and what <> PeonKind then
          laneNow = laneNow + 1
        end if
        if rel = 2 then
          if dmgN > 0 and owner < 8 and obsSub(index) <> PeonKind then
            rk = 0
            while rk < dmgN
              if distance(dmgX(rk) + 1, dmgY(rk) + 1, obsX(index), obsY(index)) <= raidR then
                raidCnt(owner) = raidCnt(owner) + 1
                rk = dmgN
              end if
              rk = rk + 1
            wend
          end if
          if enemyTarget = 0 then
            enemyTarget = obsId(index)
          end if
          if obsSub(index) <> PeonKind then
            nearOwn = 0
            if distance(homeX, homeY, obsX(index), obsY(index)) <= defendRadius then
              nearOwn = 1
            end if
            hk = 0
            while hk < keepHN and nearOwn = 0
              if distance(keepHX(hk), keepHY(hk), obsX(index), obsY(index)) <= defendRadius then
                nearOwn = 1
              end if
              hk = hk + 1
            wend
            if nearOwn = 1 then
              if threatN = 0 then
                threatX = obsX(index)
                threatY = obsY(index)
              end if
              threatN = threatN + 1
            end if
          end if
          if what = PeonKind then
            dTw = distance(homeX, homeY, obsX(index), obsY(index))
            if dTw <= peonReach and dTw < hPeonD then
              hPeonD = dTw
              hPeon = obsId(index)
              hPeonX = obsX(index)
              hPeonY = obsY(index)
            end if
          end if
        end if
      end if
    end if
  else
    if kind = 1 then
      owner = obsOwner(index)
      underConstruction = obsUnderConstruction(index)
      if owner = selfPlayer then
        flags = obsIdle(index)
        what = obsSub(index)
        if what = HallKind and flags = 1 then
          myHall = obsId(index)
        end if
        if what = HallKind and ownHN < 8 then
          ownHX(ownHN) = obsX(index) + 2
          ownHY(ownHN) = obsY(index) + 1
          ownHId(ownHN) = 0
          if underConstruction = 0 then
            ownHId(ownHN) = obsId(index)
            hallsDone = hallsDone + 1
          end if
          ownHN = ownHN + 1
        end if
        if what = BarracksKind and flags = 1 then
          barracksCount = barracksCount + 1
          myBarracks = obsId(index)
        end if
        if what = MillKind and flags = 1 then
          myMill = obsId(index)
        end if
        if what = TowerKind and flags = 1 then
          myTower = obsId(index)
        end if
        if what = StablesKind and flags = 1 then
          myStables = obsId(index)
        end if
        if what = ChurchKind and flags = 1 then
          myChurch = obsId(index)
        end if
        if what = BlacksmithKind and flags = 1 then
          myBlacksmith = obsId(index)
        end if
        if what = FarmKind then
          farmCount = farmCount + 1
        end if
        if what = BarracksKind then
          haveBarracks = haveBarracks + 1
        end if
        if what = BlacksmithKind then
          haveSmith = haveSmith + 1
        end if
        if what = StablesKind then
          haveStables = haveStables + 1
        end if
        if what = ChurchKind then
          haveChurch = haveChurch + 1
        end if
        if what = MillKind then
          haveMill = haveMill + 1
        end if
        if underConstruction = 1 then
          busySites = busySites + 1
          stK = 0 - 1
          stF = 0 - 1
          stJ = 0
          while stJ < 6
            if stId(stJ) = obsId(index) then
              stK = stJ
            end if
            if stF < 0 and (stId(stJ) = 0 or worldTick - stSeen(stJ) > 600) then
              stF = stJ
            end if
            stJ = stJ + 1
          wend
          if stK < 0 and stF >= 0 then
            stK = stF
            stId(stK) = obsId(index)
            stHp(stK) = obsHp(index)
            stT(stK) = worldTick
          end if
          if stK >= 0 then
            stSeen(stK) = worldTick
            if obsHp(index) > stHp(stK) then
              stHp(stK) = obsHp(index)
              stT(stK) = worldTick
            end if
            if worldTick - stT(stK) >= adoptStall and distance(homeX, homeY, obsX(index), obsY(index)) <= adoptReach then
              adoptId = obsId(index)
              adoptK = stK
              adoptKind = what
              adoptX = obsX(index)
              adoptY = obsY(index)
            end if
          end if
        end if
      else
        if owner >= 0 then
          if dmgN < 4 then
            if relation(owner) = 3 and underConstruction = 0 and obsHp(index) < obsMaxHp(index) then
              dmgX(dmgN) = obsX(index)
              dmgY(dmgN) = obsY(index)
              dmgN = dmgN + 1
            end if
          end if
          if obsSub(index) = HallKind then
            hallId = obsId(index)
            known = 0
            k = 0
            while k < tgtN
              if tgtId(k) = hallId then
                known = 1
                tgtSeen(k) = decisions
              end if
              k = k + 1
            wend
            if known = 0 and tgtN < 48 then
              tgtId(tgtN) = hallId
              tgtX(tgtN) = obsX(index)
              tgtY(tgtN) = obsY(index)
              tgtSeen(tgtN) = decisions
              tgtOwner(tgtN) = owner
              tgtN = tgtN + 1
            end if
          end if
          if obsSub(index) = TowerKind then
            if relation(owner) = 2 then
              dTw = distance(homeX, homeY, obsX(index), obsY(index))
              if dTw <= twrReach and dTw < twrD then
                twrD = dTw
                hTwr = obsId(index)
                hTwrX = obsX(index)
                hTwrY = obsY(index)
                hTwrArmed = 0
                if underConstruction = 0 and obsMaxHp(index) > 200 then
                  hTwrArmed = 1
                end if
              end if
            end if
          end if
        end if
      end if
    else
      if kind = 3 and mineN < 48 then
        mineX(mineN) = obsX(index)
        mineY(mineN) = obsY(index)
        mineIdA(mineN) = obsId(index)
        mineLeft(mineN) = obsResource(index)
        mineN = mineN + 1
      end if
    end if
  end if
  index = index + 1
wend
' Counter-raid: an off-row at-war army razing an ally.
rk = 0
while rk < 8
  if raidCnt(rk) >= raidMin and (rk mod 3) <> (selfPlayer mod 3) then
    if raidQ <> rk + 1 or worldTick >= raidUntil then
      print "RAID t="; worldTick; " q="; rk; " n="; raidCnt(rk)
    end if
    raidQ = rk + 1
    raidUntil = worldTick + raidHold
  end if
  rk = rk + 1
wend
' Keep this tick's Halls for next tick's threat check (Halls can follow
' enemy troops in the observation list).
keepHN = 0
while keepHN < ownHN
  keepHX(keepHN) = ownHX(keepHN)
  keepHY(keepHN) = ownHY(keepHN)
  keepHN = keepHN + 1
wend

' Pick the goldK mines nearest to a finished own Hall that still hold gold.
goldKMax = 2 + hallsDone
if goldKMax > 6 then
  goldKMax = 6
end if
' a-instr: each mine's distance is computed once, not once per chosen mine.
m = 0
while m < mineN
  if mineLeft(m) > 0 then
    d = distance(homeX, homeY, mineX(m) + 1, mineY(m) + 1)
    k = 0
    while k < ownHN
      if ownHId(k) <> 0 then
        dk = distance(ownHX(k), ownHY(k), mineX(m) + 1, mineY(m) + 1)
        if dk < d then
          d = dk
        end if
      end if
      k = k + 1
    wend
    mineD(m) = d
  end if
  m = m + 1
wend
goldK = 0
goldDone = 0
while goldK < goldKMax and goldDone = 0
  bestMine = 0 - 1
  bestDist = goldReach + 1
  m = 0
  while m < mineN
    if mineLeft(m) > 0 then
      d = mineD(m)
      taken = 0
      k = 0
      while k < goldK
        if goldMine(k) = mineIdA(m) then
          taken = 1
        end if
        k = k + 1
      wend
      if taken = 0 and d < bestDist then
        bestDist = d
        bestMine = m
      end if
    end if
    m = m + 1
  wend
  if bestMine < 0 then
    goldDone = 1
  else
    goldMine(goldK) = mineIdA(bestMine)
    goldMX(goldK) = mineX(bestMine) + 1
    goldMY(goldK) = mineY(bestMine) + 1
    goldK = goldK + 1
  end if
wend

' Keep every idle peon working: woodcutters up to woodWant, the rest rotate
' over the chosen mines so no single mine queue holds every miner.
woodWant = peonTotal \ 3
if hallsDone < 2 then
  woodWant = peonTotal \ 2
end if
if gold > 3000 and wood < 1000 then
  woodWant = peonTotal \ 2
end if
if wood >= woodBank then
  woodWant = peonTotal \ 6
end if

' Until the second Hall stands (or boomTick + boomGap), the Blacksmith,
' Stables and research wait for it.
expFirst = 0
if hallsDone < 2 and worldTick < boomTick + boomGap then
  expFirst = 1
end if
' Expansion: one new Hall per boomGap ticks from boomTick, by the mine
' nearest home that holds expandMin and has no own Hall within hallSpace.
expM = 0 - 1
hallSave = 0
hallWood = 0
hallTwo = 0
if ownHN < 2 then
  hallTwo = 1
end if
if ownHN < hallMax and (ownHN < 2 or haveBarracks >= 2) and worldTick >= boomTick + (ownHN - 1) * boomGap and combatCount >= hallFloor and threatN < threatMin then
  expDist = boomReach + 1
  m = 0
  while m < mineN
    if mineLeft(m) >= expandMin then
      dm = 100000
      k = 0
      while k < ownHN
        dk = distance(ownHX(k), ownHY(k), mineX(m) + 1, mineY(m) + 1)
        if dk < dm then
          dm = dk
        end if
        k = k + 1
      wend
      if dm > hallSpace then
        dh = distance(homeX, homeY, mineX(m) + 1, mineY(m) + 1)
        if dh < expDist then
          expDist = dh
          expM = m
        end if
      end if
    end if
    m = m + 1
  wend
  if expM >= 0 and (gold < 2000 or wood < 1200) then
    hallSave = 1
  end if
  if expM >= 0 and wood < 1200 then
    hallWood = 1
    woodWant = peonTotal \ 2
  end if
end if

' a-chopw: re-taken cutters chop ~1.8x faster; keep wood income, mine more.
if worldTick < chopUntil then
  woodWant = woodWant * chopNum \ chopDen
end if

' Count tracked miners per chosen mine. A peon inside a mine or Hall is not
' observed, so an entry is dropped when its peon cuts wood or builds, or has
' been unseen for 1,200 ticks (dead); an idle peon keeps it until re-assigned.
k = 0
while k < goldK
  mineCnt(k) = 0
  k = k + 1
wend
e = 0
while e < asgN
  keep = 1
  at = obsIndexOf(asgId(e))
  if at >= 0 then
    asgSeen(e) = worldTick
    st = obsState(at)
    ' States 8-16 cut wood, build or repair; 17 is a delivery inside the Hall.
    if st >= 8 and st <= 16 then
      keep = 0
    end if
  end if
  if worldTick - asgSeen(e) > 1200 then
    keep = 0
  end if
  if keep = 0 then
    asgN = asgN - 1
    asgId(e) = asgId(asgN)
    asgMine(e) = asgMine(asgN)
    asgSeen(e) = asgSeen(asgN)
  else
    k = 0
    while k < goldK
      if asgMine(e) = goldMine(k) then
        mineCnt(k) = mineCnt(k) + 1
      end if
      k = k + 1
    wend
    e = e + 1
  end if
wend
if woodPeons + 1 < woodWant and goldWalker <> 0 and worldTick >= nextRetaskTick and ordTick = 1 then
  nextRetaskTick = worldTick + tickRate
  tree = nearestTree(homeX, homeY)
  if tree >= 0 then
    discardResult = harvest(goldWalker, tree, 1)
    woodPeons = woodPeons + 1
  end if
end if
' A due expansion Hall needs its wood now: retask up to 4 walking miners.
if hallWood = 1 and ordTick = 1 then
  k = 0
  while k < gwN and woodPeons + 1 < woodWant
    if gwId(k) <> goldWalker then
      tree = nearestTree(homeX, homeY)
      if tree >= 0 then
        discardResult = harvest(gwId(k), tree, 1)
        woodPeons = woodPeons + 1
      end if
    end if
    k = k + 1
  wend
end if
' Opening Tower rush (a-trush): see the header.
if rushSt = 0 and worldTick >= 1 and ordTick = 1 then
  index = 0
  while index < obsCount and rushId = 0
    if obsKind(index) = 2 and obsOwner(index) = selfPlayer and obsSub(index) = PeonKind and obsCarrying(index) = 0 then
      if plannedBuildKind(obsId(index)) < 0 then
        rushId = obsId(index)
        rushAt = index
      end if
    end if
    index = index + 1
  wend
  if rushId <> 0 then
    rushSt = 1
    rushTX = mapSize - 4 - homeX + 2
    rushTY = homeY + 1
    discardResult = setHoldFire(rushId, 1)
    if builderPeon = rushId then
      builderPeon = 0
    end if
  end if
end if
if rushSt >= 1 and rushSt <= 3 and rushAt < 0 and rushId <> 0 then
  ' The peon is gone (or out of sight inside a building): wait 1,200 ticks.
  if rushLost = 0 then
    rushLost = worldTick
  end if
  if worldTick - rushLost > 1200 then
    rushSt = 9
    rushId = 0
  end if
end if
if rushAt >= 0 then
  rushLost = 0
end if
if rushSt = 1 and rushAt >= 0 and worldTick > rushEnd then
  discardResult = setHoldFire(rushId, 0)
  discardResult = moveUnit(rushId, homeX + 2, homeY + 1)
  rushSt = 9
  rushId = 0
end if
if rushSt = 1 and haveMill > 0 then
  rushResG = 550
  rushResW = 200
end if
if rushSt >= 2 and rushSt <= 3 and rushUp = 0 then
  rushResG = 500
  rushResW = 150
end if
if rushSt = 1 and rushAt >= 0 and worldTick >= rushNext and ordTick = 1 then
  rushNext = worldTick + 48
  k = 0
  while k < tgtN
    if relation(tgtOwner(k)) = 2 and distance(tgtX(k) + 2, tgtY(k) + 1, mapSize - 4 - homeX + 2, homeY + 1) <= 12 then
      rushTX = tgtX(k) + 2
      rushTY = tgtY(k) + 1
    end if
    k = k + 1
  wend
  rushMX = rushTX
  rushMY = rushTY
  rm = nearestMine(rushTX, rushTY)
  rmAt = obsIndexOf(rm)
  if rmAt >= 0 then
    if distance(obsX(rmAt), obsY(rmAt), rushTX, rushTY) < 14 then
      rushMX = (rushTX + obsX(rmAt) + 1) \ 2
      rushMY = (rushTY + obsY(rmAt) + 1) \ 2
    end if
  end if
  placedR = 0
  if haveMill > 0 and gold - planGold >= 550 and wood - planWood >= 200 and canBuild(TowerKind) <> 0 then
    bestR = 99999
    rushOff = rushFail
    if rushOff > 4 then
      rushOff = 4
    end if
    dx = 0 - 4
    while dx <= 4
      dy = 0 - 4
      while dy <= 4
        px = rushMX + dx - 1
        py = rushMY + dy - 1
        if distance(px + 1, py + 1, rushTX, rushTY) <= 7 and distance(px + 1, py + 1, rushMX, rushMY) >= rushOff then
          if canPlaceFor(rushId, TowerKind, px, py) <> 0 then
            sc = distance(px + 1, py + 1, rushMX, rushMY) * 10 + distance(px, py, homeX, homeY)
            if sc < bestR then
              bestR = sc
              rushPX = px
              rushPY = py
              placedR = 1
            end if
          end if
        end if
        dy = dy + 1
      wend
      dx = dx + 1
    wend
  end if
  if placedR = 1 then
    discardResult = build(rushId, TowerKind, rushPX, rushPY)
    rushSt = 2
    rushPlan = worldTick
    rushResG = 0
    rushResW = 0
    planGold = planGold + 550
    planWood = planWood + 200
  else
    dH = distance(homeX, homeY, rushTX - 2, rushTY - 1)
    if dH > 0 then
      discardResult = moveUnit(rushId, rushTX + (homeX - rushTX + 2) * rushStage \ dH, rushTY + (homeY - rushTY + 1) * rushStage \ dH)
    end if
  end if
end if
if rushSt >= 2 and rushSt <= 3 and rushTwr = 0 then
  index = 0
  while index < ownBuildings and index < obsCount
    if obsKind(index) = 1 and obsOwner(index) = selfPlayer and obsSub(index) = TowerKind then
      if obsX(index) = rushPX and obsY(index) = rushPY then
        rushTwr = obsId(index)
        rushSt = 3
      end if
    end if
    index = index + 1
  wend
  if rushSt = 2 and rushAt >= 0 and worldTick - rushPlan > 96 and plannedBuildKind(rushId) < 0 then
    ' Refused plan (often foe peons crossing the site): try again, each
    ' time one tile further off the Hall-mine line.
    rushSt = 1
    rushFail = rushFail + 1
  end if
end if
if rushSt = 3 and rushTwr <> 0 then
  tAt = obsIndexOf(rushTwr)
  if tAt < 0 then
    rushSt = 9
    if rushAt >= 0 then
      discardResult = setHoldFire(rushId, 0)
    end if
    rushId = 0
  else
    if obsUnderConstruction(tAt) = 0 then
      if towerUpgrade(rushTwr) <> 0 or towerUpgradeTarget(rushTwr) <> 0 then
        rushUp = 1
      end if
      if rushUp = 0 and myMill <> 0 and gold - planGold >= 500 and wood - planWood >= 150 and ordTick = 1 then
        if canUpgradeTower(rushTwr, GuardTowerPath) <> 0 then
          discardResult = upgradeTower(rushTwr, GuardTowerPath)
          rushUp = 1
        end if
      end if
      if rushAt >= 0 and obsHp(tAt) < obsMaxHp(tAt) and ordTick = 1 then
        if obsState(rushAt) <> 15 and obsState(rushAt) <> 16 then
          discardResult = repair(rushId, rushTwr)
        end if
      end if
    else
      if rushAt >= 0 and obsNeedsBuilder(tAt) <> 0 and worldTick mod 48 = 0 then
        discardResult = build(rushId, TowerKind, rushPX, rushPY)
      end if
    end if
  end if
end if
if rushUp = 1 then
  rushResG = 0
  rushResW = 0
end if

index = 0
while index < obsCount
  if obsKind(index) = 2 and obsOwner(index) = selfPlayer and (obsId(index) <> rushId or rushId = 0) then
    ' a-chop: re-take the tree so the next hit is FirstChopHitTicks away.
    if obsSub(index) = PeonKind and obsState(index) = 9 and ordTick = 1 and worldTick < chopUntil then
      if ((worldTick \ ordPeriod) + obsId(index)) mod (chopEvery \ ordPeriod) = 0 then
        chopTree = nearestTree(obsX(index), obsY(index))
        if chopTree >= 0 then
          discardResult = harvest(obsId(index), chopTree, 1)
        end if
      end if
    end if
    if obsSub(index) = PeonKind and obsIdle(index) = 1 and ordTick = 1 then
      ' Every idle peon works, the builder included. A build order issued
      ' further down overrides whatever this assigns, and a peon holding a
      ' load delivers it before taking the new job, so nothing is wasted.
      id = obsId(index)
      if woodPeons < woodWant then
        woodPeons = woodPeons + 1
        tree = nearestTree(obsX(index), obsY(index))
        if tree >= 0 then
          discardResult = harvest(id, tree, 1)
        end if
      else
        mine = 0
        if goldK > 0 then
          ' Fill the nearest mine to saturation, then overflow outward.
          mine = goldMine(0)
          pick = 0 - 1
          pickDist = 100000
          k = 0
          while k < goldK
            cap = mineCapFar
            if k = 0 then
              cap = mineCap0
            end if
            if mineCnt(k) < cap then
              dk = distance(obsX(index), obsY(index), goldMX(k), goldMY(k))
              if dk < pickDist then
                pickDist = dk
                pick = k
              end if
            end if
            k = k + 1
          wend
          if pick >= 0 then
            mine = goldMine(pick)
            mineCnt(pick) = mineCnt(pick) + 1
          end if
          e = 0
          while e < asgN and asgId(e) <> id
            e = e + 1
          wend
          if e = asgN and asgN < 40 then
            asgN = asgN + 1
          end if
          if e < asgN then
            asgId(e) = id
            asgMine(e) = mine
            asgSeen(e) = worldTick
          end if
        else
          mine = nearestMine(obsX(index), obsY(index))
        end if
        if mine <> 0 then
          discardResult = harvest(id, mine, 0)
        end if
      end if
    end if
  end if
  index = index + 1
wend

' Home raider peon (often a tower builder): the pkMax nearest own peons
' attack it, re-picked every 96 ticks; released once it is gone.
if hPeon <> 0 and ordTick = 1 and (hPeon <> pkTgt or worldTick >= pkNext) then
  pkTgt = hPeon
  pkNext = worldTick + 96
  pk = 0
  while pk < pkMax
    pkId(pk) = 0
    pkBestD = 17
    index = 0
    while index < obsCount
      if obsKind(index) = 2 and obsOwner(index) = selfPlayer and obsSub(index) = PeonKind and obsId(index) <> builderPeon and (obsId(index) <> rushId or rushId = 0) then
        dTw = distance(hPeonX, hPeonY, obsX(index), obsY(index))
        if obsState(index) = 12 or obsState(index) = 13 then
          dTw = 1000
        end if
        if dTw < pkBestD then
          if plannedBuildKind(obsId(index)) >= 0 then
            dTw = 1000
          end if
        end if
        if dTw < pkBestD then
          pkPick = 1
          j = 0
          while j < pk
            if pkId(j) = obsId(index) then
              pkPick = 0
            end if
            j = j + 1
          wend
          if pkPick = 1 then
            pkBestD = dTw
            pkId(pk) = obsId(index)
          end if
        end if
      end if
      index = index + 1
    wend
    if pkId(pk) <> 0 then
      discardResult = attackUnit(pkId(pk), hPeon)
    end if
    pk = pk + 1
  wend
end if
if hPeon = 0 and pkTgt <> 0 and ordTick = 1 then
  pk = 0
  while pk < pkMax
    if pkId(pk) <> 0 then
      if obsIndexOf(pkId(pk)) >= 0 then
        discardResult = cancel(pkId(pk))
      end if
      pkId(pk) = 0
    end if
    pk = pk + 1
  wend
  pkTgt = 0
end if

' A foundation whose hp has not risen for adoptStall ticks lost its builder:
' the nearest peon that is not inside a building, building, raiding or
' chasing a raider peon adopts it (build() on its own origin).
if adoptId <> 0 and ordTick = 1 then
  adoptPeon = 0
  adoptD = 100000
  index = 0
  while index < obsCount
    if obsKind(index) = 2 and obsOwner(index) = selfPlayer and obsSub(index) = PeonKind and (obsId(index) <> rushId or rushId = 0) then
      st = obsState(index)
      if st <> 5 and st <> 12 and st <> 13 and st <> 14 and st <> 17 then
        d = distance(adoptX, adoptY, obsX(index), obsY(index))
        if d < adoptD and pkTgt <> 0 then
          if obsId(index) = pkId(0) or obsId(index) = pkId(1) or obsId(index) = pkId(2) then
            d = 100000
          end if
        end if
        if d < adoptD then
          if plannedBuildKind(obsId(index)) < 0 then
            adoptD = d
            adoptPeon = obsId(index)
          end if
        end if
      end if
    end if
    index = index + 1
  wend
  if adoptPeon <> 0 then
    discardResult = build(adoptPeon, adoptKind, adoptX, adoptY)
    print "ADOPT t="; worldTick; " k="; adoptKind; " x="; adoptX; " y="; adoptY; " p="; adoptPeon; " stall="; worldTick - stT(adoptK)
    if builderPeon = adoptPeon then
      builderPeon = 0
    end if
  end if
  stT(adoptK) = worldTick
end if

' Build out the base. One site at a time, so a rejected placement does not
' spend the whole treasury guessing. First match wins.
if builderPeon = 0 then
  builderPeon = spareBuilder
end if
freeGold = gold - planGold - rushResG
freeWood = wood - planWood - rushResW
if builderPeon <> 0 and busySites + planN < siteMax and planN = 0 and ordTick = 1 then
  wanted = 0 - 1
  smithWait = 0
  if haveSmith = 0 and soldierCount >= smithAfter and hallSave = 0 then
    if canBuild(BlacksmithKind) <> 0 then
      wanted = BlacksmithKind
    else
      smithWait = 1
    end if
  end if
  if wanted < 0 and foodCap - foodUsed <= foodSlack and foodCap < 100 and canBuild(FarmKind) <> 0 then
    if ((haveBarracks > 0 and smithWait = 0 and hallSave = 0 and hallWood = 0) or foodUsed >= foodCap) then
      wanted = FarmKind
    end if
  end if
  if wanted < 0 and rushSt = 1 and haveMill = 0 and canBuild(MillKind) <> 0 then
    wanted = MillKind
  end if
  if wanted < 0 and haveBarracks = 0 and canBuild(BarracksKind) <> 0 then
    wanted = BarracksKind
  end if
  if wanted < 0 and myBarracks <> 0 and haveSmith = 0 and hallSave = 0 and canBuild(BlacksmithKind) <> 0 then
    wanted = BlacksmithKind
  end if
  if wanted < 0 and myBarracks <> 0 and haveSmith > 0 and haveChurch = 0 and hallSave = 0 and hallWood = 0 and canBuild(ChurchKind) <> 0 then
    wanted = ChurchKind
  end if
  ' a-nost: no Stables (no knights to train).
  if wanted < 0 and knightOn <> 0 and myBarracks <> 0 and haveStables = 0 and expFirst = 0 and canBuild(StablesKind) <> 0 then
    wanted = StablesKind
  end if
  if wanted < 0 and haveSmith > 0 and haveMill = 0 and canBuild(MillKind) <> 0 then
    wanted = MillKind
  end if
  if wanted < 0 and haveSmith > 0 and haveChurch = 0 and hallSave = 0 and hallWood = 0 and canBuild(ChurchKind) <> 0 then
    wanted = ChurchKind
  end if
  if wanted < 0 and (haveSmith > 0 or hallsDone >= 2) and haveBarracks < barracksMax and gold >= 1500 and hallSave = 0 and hallWood = 0 then
    if canBuild(BarracksKind) <> 0 then
      wanted = BarracksKind
    end if
  end if

  ' A due expansion Hall goes first.
  if expM >= 0 and canBuild(HallKind) <> 0 then
    wanted = HallKind
  end if
  if wanted >= 0 then
    ' Search around the hall's edges using the new building's dimensions.
    siteWidth = buildWidth(wanted)
    siteDepth = buildDepth(wanted)
    hallWidth = buildWidth(HallKind)
    hallDepth = buildDepth(HallKind)
    cX = homeX
    cY = homeY
    gap = 1
    gapEnd = 20
    if wanted = HallKind then
      ' Around the 3 x 3 mine, outside the Town Hall mine gap of 5.
      cX = mineX(expM)
      cY = mineY(expM)
      hallWidth = 3
      hallDepth = 3
      gap = 5
      gapEnd = 12
    end if
    placed = 0
    while gap < gapEnd and placed = 0
      left = cX - siteWidth - gap
      right = cX + hallWidth + gap
      top = cY - siteDepth - gap
      bottom = cY + hallDepth + gap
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
      gap = gap + 1
    wend
    ' The new plan's cost is reserved like a pending one.
    if placed <> 0 then
      freeGold = freeGold - buildCostGold(wanted)
      freeWood = freeWood - buildCostWood(wanted)
    end if
  end if
end if

' Gold the Barracks leave for the Blacksmith and its next research.
techReserve = 0
if haveSmith = 0 and soldierCount >= smithAfter and hallSave = 0 then
  techReserve = 900
end if
' Research weapons, then armor, at the Blacksmith; knight speed at Stables.
if myBlacksmith <> 0 and hallSave = 0 and expFirst = 0 then
  researchPick = 1
  if researchLevel(2) < researchLevel(1) then
    researchPick = 2
  end if
  if researchTicks(myBlacksmith) = 0 and researchLevel(researchPick) < 2 then
    techReserve = 750 * (researchLevel(researchPick) + 1)
  end if
  if freeGold >= 750 * (researchLevel(researchPick) + 1) and canResearch(myBlacksmith, researchPick) <> 0 and ordTick = 1 then
    discardResult = research(myBlacksmith, researchPick)
    freeGold = freeGold - 750 * (researchLevel(researchPick) + 1)
  else
    if freeGold >= 750 * (researchLevel(3 - researchPick) + 1) and canResearch(myBlacksmith, 3 - researchPick) <> 0 and ordTick = 1 then
      discardResult = research(myBlacksmith, 3 - researchPick)
    end if
  end if
end if
' Flesh Bind at the Church: clerics then auto-heal wounded troops nearby.
if myChurch <> 0 and hallSave = 0 and researchLevel(FleshBindId) = 0 and researchTicks(myChurch) = 0 then
  if freeGold >= 750 and canResearch(myChurch, FleshBindId) <> 0 and ordTick = 1 then
    discardResult = research(myChurch, FleshBindId)
    freeGold = freeGold - 750
  end if
end if
if knightOn <> 0 and myStables <> 0 and hallSave = 0 and researchLevel(2) >= 2 and researchLevel(1) >= 2 then
  if freeGold >= 750 * (researchLevel(3) + 1) and canResearch(myStables, 3) <> 0 and ordTick = 1 then
    discardResult = research(myStables, 3)
  end if
end if

' Keep production running with short queues: every finished Hall trains
' peons up to peonCap plus peonPerHall per extra finished Hall.
peonCapNow = peonCap
if hallsDone > 1 then
  peonCapNow = peonCap + peonPerHall * (hallsDone - 1)
end if
if peonCapNow > 38 then
  peonCapNow = 38
end if
if hallsDone < 2 and peonCapNow > hallPeons then
  peonCapNow = hallPeons
end if
k = 0
while k < ownHN
  h = ownHId(k)
  if h <> 0 and peonTotal < peonCapNow then
    if trainingCount(h) = 0 and freeGold >= unitCostGold(PeonKind) and canTrain(h, PeonKind) <> 0 and ordTick = 1 then
      discardResult = train(h, PeonKind)
      freeGold = freeGold - unitCostGold(PeonKind)
      peonTotal = peonTotal + 1
    end if
  end if
  k = k + 1
wend
' Soldiers up to soldierFloor, then only knights once Stables and
' Blacksmith stand (gold is saved for them), else soldiers.
knightsReady = 0
if myStables <> 0 and myBlacksmith <> 0 then
  knightsReady = knightOn
end if
' Gather point rallyDist tiles from home toward the nearest enemy home.
gatherX = homeX + 2
gatherY = homeY + rallyDist
if enemyPlayer >= 0 then
  enemyDist = distance(homeX, homeY, enemyHomeX, enemyHomeY)
  if enemyDist > rallyDist then
    gatherX = homeX + (enemyHomeX - homeX) * rallyDist \ enemyDist
    gatherY = homeY + (enemyHomeY - homeY) * rallyDist \ enemyDist
  end if
end if
' Step back toward home until the point is open ground.
gatherStep = 0
while gatherStep < rallyDist and tilePassable(gatherX, gatherY) = 0
  gatherStep = gatherStep + 1
  gatherX = homeX + 2 + (gatherX - homeX - 2) * (rallyDist - gatherStep) \ rallyDist
  gatherY = homeY + 2 + (gatherY - homeY - 2) * (rallyDist - gatherStep) \ rallyDist
wend
' Armed home Tower and too few troops: gather out of its range.
twrGo = 0
if hTwr <> 0 then
  if hTwrArmed = 0 or combatCount >= twrMass then
    twrGo = 1
  else
    dTw = distance(gatherX, gatherY, hTwrX, hTwrY)
    if dTw < 9 then
      if dTw = 0 then
        gatherX = homeX + 2
        gatherY = homeY + 2
        dTw = distance(gatherX, gatherY, hTwrX, hTwrY)
      end if
      if dTw > 0 then
        twX = hTwrX + (gatherX - hTwrX) * 9 \ dTw
        twY = hTwrY + (gatherY - hTwrY) * 9 \ dTw
        if tilePassable(twX, twY) <> 0 then
          gatherX = twX
          gatherY = twY
        end if
      end if
    end if
  end if
end if
' Clerics: one per clericEvery fighters, up to clericMax, once Flesh Bind
' is known.
if myChurch <> 0 and ordTick = 1 then
  if rallyKind(myChurch) <> 0 or rallyX(myChurch) <> gatherX or rallyY(myChurch) <> gatherY then
    discardResult = setRally(myChurch, gatherX, gatherY)
  end if
  if hallSave = 0 and researchLevel(FleshBindId) > 0 and clericCount < clericMax and clericCount * clericEvery < combatCount then
    if trainingCount(myChurch) = 0 and freeGold >= unitCostGold(ClericKind) and canTrain(myChurch, ClericKind) <> 0 then
      discardResult = train(myChurch, ClericKind)
      freeGold = freeGold - unitCostGold(ClericKind)
      clericCount = clericCount + 1
    end if
  end if
end if
index = 0
while index < obsCount
  if obsKind(index) = 1 and obsOwner(index) = selfPlayer then
    if obsSub(index) = BarracksKind and obsIdle(index) = 1 then
      myBarracks = obsId(index)
      if ordTick = 1 and (rallyKind(myBarracks) <> 0 or rallyX(myBarracks) <> gatherX or rallyY(myBarracks) <> gatherY) then
        discardResult = setRally(myBarracks, gatherX, gatherY)
      end if
      if trainingCount(myBarracks) < 2 - hallSave - hallSave * hallTwo and ordTick = 1 then
        if soldierCount < soldierFloor or knightsReady = 0 then
          if canTrain(myBarracks, SoldierKind) <> 0 and freeGold >= techReserve + 400 then
            discardResult = train(myBarracks, SoldierKind)
            freeGold = freeGold - unitCostGold(SoldierKind)
            soldierCount = soldierCount + 1
          end if
        else
          ' A wanted catapult waits for its gold rather than losing it to
          ' a knight.
          if myMill <> 0 and wood >= 200 and catapultCount < siegeMax and catapultCount * siegeEvery < combatCount then
            if freeGold >= unitCostGold(CatapultKind) and freeWood >= unitCostWood(CatapultKind) and canTrain(myBarracks, CatapultKind) <> 0 then
              discardResult = train(myBarracks, CatapultKind)
              freeGold = freeGold - unitCostGold(CatapultKind)
              catapultCount = catapultCount + 1
            end if
          else
            if freeGold >= unitCostGold(KnightKind) and canTrain(myBarracks, KnightKind) <> 0 then
              discardResult = train(myBarracks, KnightKind)
              freeGold = freeGold - unitCostGold(KnightKind)
            end if
          end if
        end if
      end if
    end if
  end if
  index = index + 1
wend

' Forget remembered target Halls whose site is in view but no Hall was seen.
k = 0
while k < tgtN
  if tgtSeen(k) <> decisions and tileVisible(tgtX(k) + 1, tgtY(k) + 1) = 1 then
    tgtN = tgtN - 1
    tgtId(k) = tgtId(tgtN)
    tgtX(k) = tgtX(tgtN)
    tgtY(k) = tgtY(tgtN)
    tgtSeen(k) = tgtSeen(tgtN)
    tgtOwner(k) = tgtOwner(tgtN)
  else
    k = k + 1
  end if
wend

' Fight. Idle troops fight what they see; otherwise, once the army is ready
' and the target is at war, they raze its Halls (an elimination needs all
' of them), then its home, then sweep the gold mines for expansion Halls.
' Remember the most target troops seen at once, for laneMemory ticks.
if enemyPlayer <> lanePlayer then
  lanePlayer = enemyPlayer
  laneMax = 0
end if
if laneNow >= laneMax or worldTick - laneMaxTick >= laneMemory then
  laneMax = laneNow
  laneMaxTick = worldTick
end if
if combatCount >= armyGo then
  armyReady = 1
end if
if combatCount >= laneGo and combatCount * 2 >= laneMax * laneRatio then
  armyReady = 1
end if
if combatCount < armyRegroup then
  armyReady = 0
end if
attacking = 0
if armyReady = 1 and targetPlayer >= 0 then
  if relation(targetPlayer) = 2 then
    attacking = 1
  end if
end if
goX = 0 - 1
goY = 0 - 1
goHall = 0
goMine = 0
if attacking = 1 then
  k = 0
  while k < tgtN and goHall = 0
    if tgtOwner(k) = targetPlayer then
      goHall = tgtId(k)
      goX = tgtX(k) + 1
      goY = tgtY(k) + 1
    end if
    k = k + 1
  wend
  if goHall = 0 then
    sweepX = homeX
    sweepY = homeY
    if enemyPlayer = targetPlayer then
      sweepX = enemyHomeX
      sweepY = enemyHomeY
    end if
    if swept = 0 then
      goX = sweepX
      goY = sweepY
    else
      ' The unvisited mine nearest the target's home; start over when done.
      bestDist = 100000
      m = 0
      while m < mineN
        seenMine = 0
        k = 0
        while k < visitedN
          if visitedMine(k) = mineIdA(m) then
            seenMine = 1
          end if
          k = k + 1
        wend
        if seenMine = 0 then
          d = distance(sweepX, sweepY, mineX(m), mineY(m))
          if d < bestDist then
            bestDist = d
            goMine = mineIdA(m)
            goX = mineX(m) + 1
            goY = mineY(m) + 1
          end if
        end if
        m = m + 1
      wend
      if goMine = 0 then
        visitedN = 0
        swept = 0
      end if
    end if
  end if
end if

' Defend home: enemy troops near the base override the attack destination.
defending = 0
if threatN >= threatMin then
  defending = 1
  goX = (threatX \ 4) * 4 + 2
  goY = (threatY \ 4) * 4 + 2
  goHall = 0
  goMine = 0
end if
' Home Tower: every trooper attacks it (unarmed at once, armed at twrMass).
if twrGo = 1 and defending = 0 then
  defending = 1
  goX = hTwrX
  goY = hTwrY
  goHall = hTwr
  goMine = 0
end if

' Pressure: until the army is ready, troopers stream to the mirrored foe's
' Hall (same row) and fight there; then to the nearest at-war home. When
' outweighed near the lead trooper, all walk back and the next wave is larger.
pressing = 0
pressBack = 0
raiding = 0
if pressNeed = 0 then
  pressNeed = pressMin
end if
if pressOn = 1 and attacking = 0 and defending = 0 then
  if worldTick < pressHold then
    pressBack = 1
  else
    if combatCount < pressNeed then
      pressNeed = pressMin
    end if
    if combatCount >= pressNeed then
      if pressSt = 0 then
        goX = mapSize - 4 - homeX + 2
        goY = homeY + 1
        pressEX = goX
        k = 0
        while k < tgtN
          if relation(tgtOwner(k)) = 2 then
            if distance(tgtX(k) + 1, tgtY(k) + 1, pressEX, homeY + 1) <= 12 then
              goX = tgtX(k) + 1
              goY = tgtY(k) + 1
            end if
          end if
          k = k + 1
        wend
      else
        if enemyPlayer >= 0 then
          goX = enemyHomeX
          goY = enemyHomeY
        end if
      end if
      if raidQ > 0 and worldTick < raidUntil then
        if relation(raidQ - 1) = 2 then
          raiding = 1
          goX = mapSize - 4 - homeX + 2
          goY = homeY + 1 + raidRow * (((raidQ - 1) mod 3) - (selfPlayer mod 3))
          rEX = goX
          rEY = goY
          k = 0
          while k < tgtN
            if tgtOwner(k) = raidQ - 1 then
              if distance(tgtX(k) + 1, tgtY(k) + 1, rEX, rEY) <= 20 then
                goX = tgtX(k) + 1
                goY = tgtY(k) + 1
              end if
            end if
            k = k + 1
          wend
        end if
      end if
      if goX >= 0 then
        pressing = 1
        pressNeed = pressKeep
        if pressFoe > 0 and pressOwn * 4 < pressFoe * 5 and pressKeep = 0 then
          pressHold = worldTick + pressHoldT
          if pressFoe * 5 \ 4 + 1 > pressNeed then
            pressNeed = pressFoe * 5 \ 4 + 1
          end if
          pressBack = 1
        end if
      end if
    end if
  end if
  if pressBack = 1 then
    pressing = 1
    goX = gatherX
    goY = gatherY
  end if
  if pressing = 1 then
    goHall = 0
    goMine = 0
  end if
end if
pressGX = 0
pressGY = 0
if pressing = 1 and pressBack = 0 then
  pressGX = goX
  pressGY = goY
end if

' Re-order marching troops when the destination changes and periodically.
reorder = 0
if goX < 0 then
  lastGoX = 0 - 1
else
  if goX <> lastGoX or goY <> lastGoY then
    lastGoX = goX
    lastGoY = goY
    goSince = worldTick
    reorder = 1
  end if
  if worldTick >= nextReorderTick then
    nextReorderTick = worldTick + reorderTicks
    reorder = 1
  end if
end if

' Edge squads: a fifth of the troops patrol the four map edges late.
' a-instr: refresh one squad point every 24 ticks (off the cleric tick) so a huntOn start finds them all.
if worldTick mod 24 = 12 then
  call pointAt(sqWarm \ squadPoints, sqWarm mod squadPoints, 1)
  sqWarm = (sqWarm + 1) mod (4 * squadPoints)
end if
if huntOn = 1 and combatCount < huntOff then
  huntOn = 0
end if
if huntOn = 0 and worldTick >= huntTick and combatCount >= huntMin then
  huntOn = 1
  ' Each squad starts from the end of its edge nearer home.
  q = 0
  while q < 4
    sqStep(q) = squadPoints - 1
    call squadPoint(q)
    farEnd = distance(homeX, homeY, sqX(q), sqY(q))
    sqStep(q) = 0
    call squadPoint(q)
    sqDir(q) = 1
    if farEnd < distance(homeX, homeY, sqX(q), sqY(q)) then
      sqStep(q) = squadPoints - 1
      sqDir(q) = 0 - 1
      call squadPoint(q)
    end if
    sqSince(q) = worldTick
    sqNew(q) = 1
    q = q + 1
  wend
end if
q = 0
while q < 4
  sqArr(q) = 0
  q = q + 1
wend

arrived = 0
pressBest = 100000
pressNX = 0 - 1
pressNY = 0 - 1
index = 0
while index < obsCount
  isSquad = 0
  if obsKind(index) = 2 and obsOwner(index) = selfPlayer and huntOn = 1 and defending = 0 then
    if obsSub(index) <> PeonKind and obsSub(index) <> CatapultKind and obsSub(index) <> ClericKind and (obsId(index) mod squadMod) < squadShare then
      isSquad = 1
    end if
  end if
  if isSquad = 1 then
    q = (obsId(index) \ squadMod) mod 4
    if distance(obsX(index), obsY(index), sqX(q), sqY(q)) <= 4 then
      sqArr(q) = 1
    end if
    squadOrder = obsIdle(index) * ordTick
    if obsState(index) = 1 then
      if sqNew(q) = 1 or reorder = 1 then
        squadOrder = 1
      end if
    end if
    if squadOrder = 1 then
      id = obsId(index)
      foe = nearestEnemy(id)
      foeNear = 0
      if foe <> 0 then
        foeIndex = obsIndexOf(foe)
        if foeIndex >= 0 then
          if distance(obsX(index), obsY(index), obsX(foeIndex), obsY(foeIndex)) <= foeReach then
            foeNear = 1
          end if
        end if
      end if
      if foeNear = 1 then
        discardResult = attackMove(id, obsX(foeIndex), obsY(foeIndex))
      else
        discardResult = attackMove(id, sqX(q), sqY(q))
      end if
    end if
  end if
  if isSquad = 0 and obsKind(index) = 2 and obsOwner(index) = selfPlayer and obsSub(index) <> ClericKind then
    if pressing = 1 and pressBack = 0 and obsSub(index) <> PeonKind and obsSub(index) <> CatapultKind then
      d = distance(obsX(index), obsY(index), goX, goY)
      if d < pressBest then
        pressBest = d
        pressNX = obsX(index)
        pressNY = obsY(index)
      end if
    end if
    if reorder = 1 and obsSub(index) <> PeonKind and (obsState(index) = 1 or pressBack = 1) then
      id = obsId(index)
      hallSeen = 0
      if pressBack = 1 then
        discardResult = moveUnit(id, goX, goY)
        hallSeen = 1
      end if
      if goHall <> 0 and hallSeen = 0 then
        if obsIndexOf(goHall) >= 0 then
          discardResult = attackUnit(id, goHall)
          hallSeen = 1
        end if
      end if
      if hallSeen = 0 then
        discardResult = attackMove(id, goX, goY)
      end if
    end if
    if goX >= 0 and arrived = 0 and obsSub(index) <> PeonKind then
      if distance(obsX(index), obsY(index), goX, goY) <= 4 then
        arrived = 1
      end if
    end if
    if obsSub(index) <> PeonKind and obsIdle(index) = 1 and ordTick = 1 then
      id = obsId(index)
      foe = nearestEnemy(id)
      ' Hunt: near the stream's goal, lock onto the nearest tracked peon.
      huntSent = 0
      if huntN > 0 and pressGX > 0 then
        if distance(obsX(index), obsY(index), pressGX, pressGY) <= huntR then
          huntBest = 0 - 1
          huntD = 100000
          hk = 0
          while hk < huntN
            d = distance(obsX(index), obsY(index), huntX(hk), huntY(hk))
            if d < huntD then
              huntD = d
              huntBest = hk
            end if
            hk = hk + 1
          wend
          if huntBest >= 0 then
            discardResult = attackUnit(id, huntId(huntBest))
            huntSent = 1
            foe = 0
          end if
        end if
      end if
      ' Leash: only a foe within leashReach of this trooper; farther ones
      ' (often seen through allied vision) would draw it off alone.
      if foe <> 0 then
        foeIndex = obsIndexOf(foe)
        if foeIndex < 0 then
          foe = 0
        else
          if distance(obsX(index), obsY(index), obsX(foeIndex), obsY(foeIndex)) > leashReach then
            foe = 0
          end if
        end if
      end if
      if foe <> 0 and foe = hTwr and twrGo = 0 then
        foe = 0
      end if
      if foe <> 0 then
        ' Attack-move onto the foe: the engine rescans and strikes in-range
        ' units (lowest hp first) instead of chasing one locked target.
        discardResult = attackMove(id, obsX(foeIndex), obsY(foeIndex))
      else
        if goX < 0 and distance(obsX(index), obsY(index), gatherX, gatherY) > 6 then
          discardResult = moveUnit(id, gatherX, gatherY)
        end if
        if goX >= 0 and pressBack = 1 then
          if distance(obsX(index), obsY(index), goX, goY) > 6 then
            discardResult = moveUnit(id, goX, goY)
          end if
        end if
        if goX >= 0 and pressBack = 0 and huntSent = 0 then
          hallSeen = 0
          if goHall <> 0 then
            if obsIndexOf(goHall) >= 0 then
              discardResult = attackUnit(id, goHall)
              hallSeen = 1
            end if
          end if
          if hallSeen = 0 then
            discardResult = attackMove(id, goX, goY)
          end if
        end if
      end if
    end if
  end if
  index = index + 1
wend

pressLX = pressNX
pressLY = pressNY

' Clerics hold fire (each attack burns heal mana) and walk to their nearest
' own fighter; with none, to the gather point.
if clericCount > 0 and worldTick mod clericPeriod = 0 then
  ' a-instr: own fighters listed once, in observation order.
  flN = 0
  index = 0
  while index < obsCount
    if obsOwner(index) = selfPlayer then
      if obsKind(index) = 2 then
        clSub = obsSub(index)
        if clSub <> PeonKind and clSub <> ClericKind and clSub <> CatapultKind and flN < 160 then
          flX(flN) = obsX(index)
          flY(flN) = obsY(index)
          flI(flN) = index
          flN = flN + 1
        end if
      end if
    end if
    index = index + 1
  wend
  index = 0
  while index < obsCount
    if obsKind(index) = 2 and obsOwner(index) = selfPlayer and obsSub(index) = ClericKind then
      id = obsId(index)
      if unitHoldFire(id) = 0 then
        discardResult = setHoldFire(id, 1)
      end if
      clBestD = 1000
      clBest = 0 - 1
      clJ = 0
      clX = obsX(index)
      clY = obsY(index)
      while clJ < flN
        clD = distance(clX, clY, flX(clJ), flY(clJ))
        if clD < clBestD then
          clBestD = clD
          clBest = flI(clJ)
        end if
        clJ = clJ + 1
      wend
      if clBest >= 0 then
        if clBestD > clericNear then
          discardResult = moveUnit(id, obsX(clBest), obsY(clBest))
        end if
      else
        if distance(obsX(index), obsY(index), gatherX, gatherY) > 6 then
          discardResult = moveUnit(id, gatherX, gatherY)
        end if
      end if
    end if
    index = index + 1
  wend
end if

' A squad at its point, or out of time, moves on along its edge.
q = 0
while q < 4
  sqNew(q) = 0
  if huntOn = 1 then
    if sqArr(q) = 1 or worldTick - sqSince(q) >= squadTimeout then
      nextStep = sqStep(q) + sqDir(q)
      if nextStep < 0 or nextStep > squadPoints - 1 then
        sqDir(q) = 0 - sqDir(q)
        nextStep = sqStep(q) + sqDir(q)
      end if
      sqStep(q) = nextStep
      call squadPoint(q)
      sqSince(q) = worldTick
      sqNew(q) = 1
    end if
  end if
  q = q + 1
wend

' A pressing trooper at the mirrored Hall estimate with no at-war Hall
' known there: stream to the nearest at-war home from now on.
if pressing = 1 then
  if arrived = 1 and pressSt = 0 and raiding = 0 then
    pressHall = 0
    k = 0
    while k < tgtN
      if relation(tgtOwner(k)) = 2 then
        if distance(tgtX(k) + 1, tgtY(k) + 1, goX, goY) <= 12 then
          pressHall = 1
        end if
      end if
      k = k + 1
    wend
    if pressHall = 0 then
      pressSt = 1
    end if
  end if
  arrived = 0
end if
if goX >= 0 and goHall = 0 and pressing = 0 and worldTick - goSince >= goTimeout then
  arrived = 1
end if
if defending = 1 then
  arrived = 0
end if

' Any trooper at the home or sweep point and no Hall there: move on.
if arrived = 1 and goHall = 0 then
  if swept = 0 then
    swept = 1
  else
    if goMine <> 0 and visitedN < 48 then
      visitedMine(visitedN) = goMine
      visitedN = visitedN + 1
    end if
  end if
end if
