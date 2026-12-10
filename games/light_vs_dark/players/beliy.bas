' Beliy v11: site policy 81, Beliy-tower-validated-lane-target144.bas.
' core c6 v2.2.85 implements docs/STRATEGY.md v2.2.43; version history in docs/CORE_CHANGELOG.md (source cap 256 KiB). v2.2.91p = league v8 (v2.2.91) + v128 build-plan fix. Opening knobs = STRATEGY plan block.
' core.bas: the new core (aim 28, docs/CORE_DESIGN.md). One file, one owner per decision area.
dim role(8191)
dim ordP(4095)
dim ordI(4095)
dim siteSeen(8191)
dim badCell(8191)
dim omX(7)
dim omY(7)
dim mineLost(255)
dim uw(10)
dim eCx(128)
dim eCy(128)
dim eCw(128)
dim eCc(128)
dim zhK(511)
dim zhS(511)
dim zhI(511)
dim ownHx(32)
dim ownHy(32)
dim fW(8)
dim fT(8)
dim fBar(8)
dim fHall(8)
dim fTech(8)
dim ehX(8)
dim ehY(8)
dim ehT(8)
dim catX(24)
dim catY(24)
dim catId(72)
dim xbX(16)
dim xbY(16)
dim atk(4095)
dim arX(8)
dim grX(16)
dim bf(2840)
dim oCx(128)
dim oCy(128)
dim oCw(128)
dim oCc(128)
dim hnt(4095)
dim hlp(4095)
dim twX(16)
dim twY(16)
dim incX(8)
dim incY(8)
dim incWt(8)
dim twId(16)
dim grY(16)
dim grW(16)
dim grN(16)
dim arY(8)
dim arW(8)
dim arT(8)
dim arPx(8)
dim arPy(8)
dim eAx(8)
dim eAy(8)
dim eAn(8)
dim eAw(8)
dim aLx(128)
dim alHx(16)
dim alHy(16)
dim aLy(128)
dim aLw(128)

PeonKind = 0
SoldierKind = 1
KnightKind = 4
CatapultKind = 5
HallKind = 0
FarmKind = 1
BarracksKind = 2
LumberKind = 3
TowerKind = 4
StablesKind = 5
BlacksmithKind = 7
ResEdges = 1
ResPlating = 2
ResWind = 3

if inited = 0 then
  inited = 1
  fwdOk = 1
  planWood = 9
  planWoodLate = 8
  planGoldPerMine = 6
  planBar1Food = 7
  planFarm2Gap = 3
  planBar2 = 240
  planSmithAfterBar = 2
  planBar2First = 0
  planSplitOn = 1
  planSplit = 297
  goldShift = 2
  hallGold = 2000
  hallWood = 1200
  peonBase = 20
  peonPerExp = 6
  peonMax = 34
  barMax = 5
  bankBar = 3000
  resGate = 1
  sfKnob = 0
  wbKnob = 0
  reKnob = 1
  expAt = 24 * 245
  leanD = 15
  osKnob = 1
  hcKnob = 1
  hcDrop = 1
  fhcK = -1
  dgcK = -1
  bbKnob = 1
  bbOn = 0
  tbKnob = 1
  bfLife = 60
  etKnob = 1
  etMin = 400
  etR = 14
  etH = 30
  etOw = 0
  etAw = 0
  nlKnob = 1
  hmCost = 3
  hrK = 3
  lostT = -99999
  leanT0 = 230
  leanT1 = 480
  attackMin0 = 6
  attackMin = 10
  advIn = 150
  pkT = 420
  pkIn = 110
  nsBar = 1
  nsT = 420
  fmKnob = 1
  capFd = 90
  hMin = 0
  hAlly = 10000
  hDetF = 50
  ' todo 357 (seed 2026 rerun): a detachment that the fight outgrows calls in the whole free army (re-sized every decision)
  esKnob = 1
  ' 376: attack orders deduplicated (attackUnit re-issued every decision cleared the chase path while the sim's
  ' 60-tick repath cooldown ran, so divers stood still ~80% of the time); per-unit Catapult dive
  dvKnob = 1
  ' 376 step 2 (lvd-reviewer 1f1620b: Knight pairs dived Catapult groups, lost ~28 for 6): a Catapult is dived only
  ' when my weight within 16 of it is >= dvMin (8 Soldiers; an escort ratio test made it worse: m2231 lost 1488 vs 1321)
  dvGate = 1
  dvMin = 800
  ' 386 step 5: a Catapult is in play within dvR of my group, hold or Halls; Knights dive with up to dvK per Catapult
  dvR = 16
  dvK = 8
  ' escorts, 51 splash deaths): a Catapult is seen only for 2 s after each shot (ranged reveal) and fires every ~6 s, so
  ' the dive dropped between shots. cmKnob: remember each seen enemy Catapult (catX/catY(12+k), id catId(36+k), last
  ' seen catId(48+k)) for cmT s; a remembered unseen one is in play like a seen one (flag catId(60+j) = 1) and its divers
  ' MOVE onto its last spot (the attack resumes when it shows again)
  cmKnob = 1
  cmT = 7
  ' 376 step 3: a marching unit (launched group in move mode) fights back when an enemy is within 6 of it
  fbKnob = 1
  ' 376 step 5 (James: no blobbing, spread approach; Catapult splash hits every unit 1 tile from the impact): a launched
  ' unit goes to its own slot of a spGap-spaced line spCols wide, across the march direction, around the group centre
  ' while it closes up and around the target after that (log 'S ... sp')
  spKnob = 1
  spCols = 6
  spGap = 2
  nSp = 0
  ' 398 (repeated orders audit): a move/attack-move to a destination that moved less than otTol tiles (or under a
  ' quarter of the unit's distance to it) is not re-issued, a switch from attack-move to move to about the same
  ' place is not re-issued, and the lookout holds its retreat until no enemy is within 10 (log 'S ... os' = skipped)
  wkKnob = 1
  otKnob = 1
  otTol = 3
  nOrdS = 0
  wchBk = 0
  ' 386 (lvd-reviewer 37fb5d2 'drop a dead march target'; m2233 3010: 115 units stood 3 min at a razed forward Hall
  ' while the last enemy Hall stood 33 tiles on): a remembered enemy Hall (ehX) seen empty is forgotten; an enemy
  ' start seen empty is marked dead; the march then goes to the next known Hall (bf 208-215 Hall stamps, 216-223 start dead,
  ' 224-231 start stamps); a memory of 32 seen enemy buildings (bf 232 + 4k: x, y, owner+1, stamp) gives the last targets
  dtKnob = 1
  ' 376 step 4 (STRATEGY 'Catapults are offensive siege'): Lumber Mill once Smith + Stables + 3 Halls (or 10:00);
  ' up to cpMax Catapults (2 below 80 food); they march with the main and shell towers, then buildings, in reach
  cpKnob = 1
  cpMax = 4
  ' 350+402 (James 17:5x: Catapults are the strongest unit until friendly fire lands): early Mill (emKnob): the Lumber
  ' Mill goes up as soon as the Smith is placed, before the Stables, sited at the treeline my wood peons chop
  ' (tryMill; the game returns wood to the nearest drop-off); Catapults in numbers: cpWant = 2 + army \ 8 up to
  ' cpMax 8, one started every cpGap s (was 45)
  ' haGr s and then leave only on local odds < 1/haOut (0.7) counting every ally within 20 of us or 28 of the fight
  ' (the helped seat's units too); an own-Hall threat ends a help only if it is 30+ from the fight. fwKnob: the
  ' fallback to the Hall line only when the whole army + allies there is below 1.3x the threat (it saw only units
  ' within 30: 'ours w 0' mid-march). htR: a launch turns home for a home threat only if the threat is >= htR% of the group (was 33)
  haKnob = 1
  haGr = 15
  haOut = 143
  fwKnob = 1
  htR = 33
  if haKnob = 1 then
    htR = 60
  end if
  ' 409 (lvd-reviewer v2242a N1: helpers counted 11 Beliy Soldiers as w2463 vs our 1600 and left). euKnob: enemy
  ' upgrades from observation, per player: x1.3/x1.6 only after its Smith/Stables/Knights were seen (+60/+150 s);
  ' never seen: x1.0 to 6:40, x1.15 to 10:00, then x1.3 (prior for the unscouted). ghKnob: a tracked group in contact
  ' (my units within 8) is fully seen: its weight = the sighting, no partial ghost on top. foKnob: 'fight over' only
  ' after 15 s with no foe (seen or ghost) near the helped Hall
  euKnob = 1
  ghKnob = 1
  foKnob = 1
  emKnob = 1
  ' emSave 1: the early Mill ranks above the Hall save (it waits for 600 g / 500 w only)
  emSave = 1
  cpGap = 45
  if emKnob = 1 then
    cpMax = 8
    cpGap = 25
  end if
  ' lived a median 260 s): counter-battery: my Catapult shells the nearest enemy Catapult within cbR first (one hit kills it)
  cbKnob = 0
  cbR = 9
  ' in play, 197 -> 46 for 12): pcKnob: every seen enemy Catapult is in play; each unit dives the nearest within dvR
  ' of ITSELF (Knights no cap, others 8 each); own Catapults shell enemy Catapults first (cbKnob); a launched group
  ' within 10 of an enemy Catapult does not turn back as 'group spent'
  pcKnob = 0
  if pcKnob = 1 then
    cbKnob = 1
  end if
  ' 410 (James 20:2x, quick fix for massed Catapults): clMin+ enemy Catapults within clR of each other, within clNear of
  ' a launched group, a helping group's target or the hold: the WHOLE group attack-moves onto the cluster centre and stays
  ' (no 'outweighed'/'group spent' abort) while clMin+ are seen there (Catapults cannot fire within 4; held 6 s in fog)
  clKnob = 0
  clR = 12
  clMin = 3
  clNear = 20
  ' field army (allied non-peons 25+ from every allied and own Hall, within jnR of my target and nearer it than my hold)
  ' of jnMin+ weight is an attack under way (from pkT only if jnEarly = 0): I join it at once, counting it in the launch ratio (log 'join')
  jnKnob = 1
  jnMin = 600
  ' Beliy razes (v2235a 9/48: 8 of 9 razed seats joined at ~4:00 with n6 w600, lost it, then were razed at 6-9 min):
  ' jnOwn = my own gathered weight needed to join; jnFx = % of the lane foe estimate the joint push must beat
  ' (a joint push of three seats meets more than one foe's army)
  jnOwn = 700
  jnFx = 100
  ' with a free mine 23 tiles off): the Hall cap counts live Halls (a mine with gold within 11); from 10:00 with
  ' fewer than 3 live Halls, any uncovered mine within 50 of one of my Halls and 15+ from every known enemy Hall
  ' may be taken, also past the old forward line (log 'reExpand')
  rxKnob = 1
  liveH = 0
  ' 0 gold from 16:00 on 4 Halls, a 2000 g Hall save it could never fill): from rmT s, a Hall whose mine holds under rmMin
  ' gold (~2 min of mining) no longer counts as healthy; fewer than rmK healthy Halls -> re-expansion opens (rx pick,
  ' any Hall count), so the next Hall is bought while the old mine still pays for it. Log in 'expand' (hh).
  ' kept hallSites 1 and blocked expansion for 346 s): an own Hall site at hp <= 2 for 30+ s gets a free builder sent
  ' to resume it every 20 s; still unbuilt at 120 s -> cancelled (refunds) and its cell marked bad. Log milestone 'hallStall'.
  stlKnob = 1
  stlId = 0
  stlT = 0
  ' mine halves it; teammates' Halls sat on my near mines, gold peons fell 22 -> 12 at 13:00 while 14-21 chopped against a
  ' want of 3): gsKnob: a mine with an allied Hall within 11 is covered (no new Hall there) and my Hall on it is not
  ' counted in hlH; from rmT, 6+ surplus choppers while gold peons are 6+ under target opens re-expansion too.
  ' Allied Halls listed in bf 2620-2659 (x, y; up to 20). Log in 'expand' (al, gs).
  gsKnob = 1
  gsN = 6
  alHN = 0
  gsOn = 0
  rmKnob = 1
  rmT = 480
  rmMin = 8000
  rmK = 4
  hlH = 0
  jnR = 999
  ' out 11 -> 22 of 48 and won 2 of 16; the gated rule changed nothing
  jnEarly = 1
  ' draws with ~3x the enemy's units): from fnT s at fnFd+ food with no home threat, while a launch is out, every fnBlk+
  ' units gathered at the hold march to the group as one block (atk = -nLaunch) and join it within 10 of its centre (log 'finish')
  ' v11 S4 (James 20:3x 'you only attack once'): the hold streams blocks of 8 to the launched group from 7:00, any food
  fnKnob = 1
  fnT = 420
  fnFd = 0
  fnBlk = 8
  ' v11 S1/S2 (v2245a: 4-unit detachments to a converging rush, mains 10 s later, forward hold lost 'allies w 0'):
  ' before mdT no detachments (the whole free army helps); the foe there = every tracked group within 40 of the fight;
  ' the forward-hold odds count allies within 45 (en route)
  mdKnob = 1
  mdT = 540
  ' v11 S5: Smith from smT whatever the Hall save (median was 7:10)
  smKnob = 1
  smT = 320
  ' v12 todo 412 (James 20:3x 'what happened to following up on victories? fragile and static'): per-group decision
  ' re-run every 2 s (log 'decide'): PRESS = a won ally help ('fight over') or a won home defence launches the group
  ' there at the nearest known enemy building within prR when fightOdds there >= prOdds (no gather, no relaunch wait);
  ' RE-TARGET = the launched group's target is its own (gTx), re-picked from the GROUP when the target is gone, and
  ' skipped for a weaker one when the local odds there are lost; MERGE = a group below 70% of its launch weight waits
  ' (up to mgMax s) for the stream from the hold when that stream is >= 25% of it. HOLD/RETURN stay the abort rules.
  gdKnob = 1
  ' v13 todo 413 (v2248d vs Beliy: lane foe est 1610-2000 at 7:00-9:00 against 9-10 real units: the 1840 seen in the
  ' 5:00 rush stayed in memory after we killed it, and the clock floor ignores kills -> first launch 8:58-11:08 though
  ' far ahead from 7:00): a won ally help ('fight over') or a won home defence SPENDS the peak foe weight seen in
  ' contact: fW(lane foe) -= it, and the clock floor drops by it / ekDiv (the kills spread over the enemy seats). Log 'spent'.
  ekKnob = 1
  ekDiv = 3
  ' A launched group teIn..teOut from its target, out of contact, with allied field units (not within 25 of a Hall)
  ' 22..55 from that target worth >= 25% of the group, waits at a stage point 20 short of the target until they are
  ' within 22 (staged or in) or teMax s pass; every seat runs the same rule, so groups staged around one target see each
  ' other "in" and enter on the same decision. Log 'decide ... team stage' / 'team entry'.
  teKnob = 1
  teIn = 20
  teOut = 34
  teMax = 25
  ' v2.2.50 (AB1): an allied unit up to teFar from the target counts as coming while it closes on it (per-unit
  ' distance memory bf 816-1009); teMx2 s cap while closing allies are counted
  taKnob = 1
  teFar = 90
  teMx2 = 40
  teMx3 = 80
  teT = 0
  ekW = 0
  hfeMx = 0
  dfMx = 0
  prWin = 20
  ' v13 (lvd-reviewer v2248d X1: 11 won helps at x 49-72, nearest Beliy building 86-109 away > prR 60 -> no press,
  ' silently): press reaches any known building within 130; odds still decide. Every no-press is logged with its reason.
  prR = 130
  ' allies hit the same area; no target behind the group), the odds re-target waits 10 s after any re-target (grT),
  ' and the merge wait is armed once per target (mgU)
  grT = 0
  mgU = 0
  prOdds = 130
  ' v13 todo 413 part 3 (lvd-reviewer Z2/W1/X2/Y1/AA1/AA4): PER-SEAT TARGET CLAIM + TARGET ODDS WITH MEMORY.
  ' tgtOdds = fightOdds against max(seen + ghosts, base memory) + remembered towers (twWt each): base memory = the enemy
  ' army last seen within 20 of that seat's Hall, fading over bmLife s; tower memory = seen towers until seen gone.
  ' A gone target -> (a) the rest of that base within 30 at tgtOdds >= ptOdds, else (b) the nearest known building of
  ' each enemy seat at tgtOdds >= ptOdds, sorted by distance, my rank among the live allied seats picks one (the seats
  ' of one ball split), else (c) hold forward where the group stands, re-decided every 2 s; after hfMax s abort
  ' 'no target'. Press and the odds re-target use tgtOdds too. jrKnob: a join launches without the relaunch wait.
  ptKnob = 1
  ptOdds = 150
  twWt = 400
  bmLife = 240
  hfMax = 45
  ' v2.2.51 (AE1/AE2): hold-forward abort timer every tick + relaunch 10 s after it; pooled claim with allies near
  pkKnob = 1
  ' 34 tiles from a forward Hall that 20+ allied units guarded; they never came within 25): htKnob: only a threat SEEN
  ' within baseR of my buildings (thrD) turns a launch home, and only when it outweighs own + allied units within 25 of
  ' the threatened building x1.2; ETA-only threats are met by the units at home. Home defence 'won' (ekSpend, press)
  ' only after a seen threat.
  htKnob = 1
  ' v2.2.53 (413 AG1, v2253d/v2254b: after the first enemy base fell no seat knew another enemy building, so the
  ' gone branch silently took the engine's enemyHome, the SAME next seat for all three: one ball walked p4 -> p5 -> p3).
  ' zsKnob: enemy starts estimated once from the battle-map mirror (enemy Hall x = mapSize - 4 - x of the same lane's
  ' start Hall of my team, lanes ordered by player index from the top; the lane foe from enemyHomeX exactly), checked
  ' against enemyHomeX (off -> no estimates); an estimate is dropped when seen with no building of that seat within
  ' 12. A gone target with no known building claims among the live estimates like among known bases.
  ' bf 1024-1031 est x, 1032-1039 est y (0 = none/dead), 1040 state (0 not yet, 1 ok, 2 off), 1048-1063 team starts.
  zsKnob = 1
  ' again; seat 2 stood with 55 units at an empty base 18:30-20:00). dsKnob: an estimated start seen empty becomes a
  ' dead site (bf 1064-1071 x, 1072-1079 y, 1080-1087 tick last seen); a dead site in sight refreshes its tick. A gone
  ' target with nothing to claim (no base at any odds known) marches to the stalest dead site not seen for dsAge s.
  dsKnob = 1
  ' mines out of sight longest (log 'fscout'); 1 = the old outer-choke watch post; 0 = none
  watchOn = 0
  dsAge = 120
  ' v2.2.55 (413 AJ2/AG2, lvd-reviewer v2255c: first push 8:54-9:42 although Beliy's army was spent: 'no press ... at
  ' 153 (max 130), ours there w 230 (min 400)', then 'wait gather 10-12 of 16-18'). ajKnob: press reaches prR2 and odds
  ' decide; the 400 minimum counts my hold group and allied units within 25 of the won fight; for 90 s after a won help
  ' or defence the launch needs no 80% gather.
  ajKnob = 1
  prR2 = 220
  pwT = 0
  ' >= teAbs count whatever my group's size; the 80-s hold at >= teAbs * 2), and the per-unit closing memory moves to
  ' 256 slots with a 4-slot probe (bf 1280-2047; the 64-slot id mod 64 table collided above 64 allied units).
  ' AH3: a staged group does not enter a defended target (enemy Catapults >= caCat within 16, or a remembered tower
  ' within 12) while its own Catapults are more than caLag from the group centre, nor while target odds counting the
  ' coming allies are below caOdds and allies still close; both hold up to teMx3 s from the stage. Log 'cat wait'.
  caKnob = 1
  teAbs = 1500
  caCat = 2
  caLag = 14
  caOdds = 130
  caSkip = 200
  ' v2.2.56 (413 AK1): stage skip only on a target in sight, odds count belief tracks within akR + the owner's unseen army
  akKnob = 1
  ' v2.2.56 (AL1): a partial sighting's ghost = track weight above all groups seen within 12 (a split group is not a hidden one)
  gmKnob = 1
  akR = 40
  ' 61/94 while s0 (w 10k) went in alone, pooled ~28k vs ~10k): the odds re-target counts allied units within pjR of the
  ' target (pooled odds) and never fires while my group is in contact; at the stage an ally within teOut + 6 that is not
  ' closing counts as 'in' (staged), not 'coming', so staged seats enter on the same decision
  pjKnob = 1
  pjR = 40
  ' spent' and relaunched at the strong p3): a group below 40% of its launch weight is 'spent' only when the pooled local
  ' odds (my group + allied units within fsR of it, against enemy weight within fsR of the target and of my group) are
  ' under fsOd/100; otherwise it keeps going and finishes the weak seat
  fsKnob = 1
  fsR = 30
  ' alone, 18 lost for 3): an allied unit whose distance to my target grew since my last decision (closing memory) is
  ' 'leaving': it is left out of the pooled odds re-target, and at the stage it counts neither 'in' nor 'coming'
  aoKnob = 1
  ' s1 then waited 80 s counting s0 'coming' while s0 was inside; serial entries 71 lost for 29): TEAM MAIL. A staged
  ' group DMs its allied seats 'LTS tx ty cx cy w' every 3 s, a group entering or inside its target 'LTE ...'. An
  ' allied seat on a target within 30 of mine counts 'in' when entered or at its stage, else 'coming'; an ally's
  ' entry makes my staged/closing group enter now (one team blow). AP2: the 'not spent' pool leaves out allies that
  ' are only staged near me. Bonus only: allies that never write change nothing. Log 'ally P entered', note 'mail'.
  mzKnob = 1
  ' on remembered towers and ghosts; p5 lived to 20:00): towers count in the spent pool only within aqTr of my group; a
  ' 'spent' group whose seen foe within 14 is <= aqLo% of it holds a SIEGE point 11 short of its target for up to aqMx s
  ' (allies, stream and Catapults close in; the pool re-check sends it in) instead of turning home. Log 'won field'.
  aqKnob = 1
  ' field', s0 'outweighed 9712 vs own 2907', s2 'spent' - while the pool was ~10.7k): the outweighed and spent aborts
  ' add the mail weight of allies whose E/H mail puts their group within psFr of mine; won field looks psSr around my
  ' group and also holds when allies mailed E/H near me and the pool is >= the seen foe; a holding group mails 'LTH'
  ' (counted like E in the pool, never triggers an entry) and sends no E while it holds. Log 'pool'.
  psKnob = 1
  ' 'not spent' and no foe near, so the stream stopped (gW < half of lW) while ~8k sat at the hold): blocks stop for a
  ' bled group only when its pooled local odds are < 2; a hold of isN+ units streams unless outweighed even with it.
  isKnob = 1
  isN = 30
  ' own odds at a target in sight (seen + tracks + the owner's unseen army + towers) are >= caSkip skips the stage AND
  ' the cat wait, also once staged and with enemy Catapults there; a cat wait lasts at most atCap s.
  atKnob = 0
  atCap = 20
  ' AT2: allied units kept per decision 64 -> alCap (late games had 100+ allied units; the rest were never pooled)
  alCap = 128
  ' group mails 'LTM' (marching: target, centre, w) every 5 s while not staged; a launch from sbT s on whose target
  ' already has allied mailers within 30 that hold odds >= sbR there alone goes to the nearest other enemy base (> 40
  ' from it) where my group alone has tgtOdds >= ptOdds. Log 'split'.
  sbKnob = 1
  sbT = 600
  sbR = 99999
  sbL = 0
  ' the same field because the hold needed pooled 1:1 by mail and the next check only saw the mail pool): once a siege
  ' hold runs, it stays while group + max(mail pool, allies within fsR) >= auHy% of the seen foe. Log 'won field'.
  auKnob = 1
  auHy = 80
  ' running ~6:1 against under p5's Catapults; spent 7-11 s later anyway): every xtW s the launched group compares
  ' the weight it lost (streams added back) with the foe weight gone within xtRd; losing >= xtR% (at least xtMin lost)
  ' while not outweighed, it goes onto the nearest Catapult (else remembered tower) for xtW s - neither hold nor
  ' 'spent'. Log 'exchange lost'.
  xtKnob = 1
  xtW = 10
  xtR = 300
  xtMin = 600
  xtRd = 14
  xtT = 0
  xtN = 0
  xtU = 0
  ' base' steps for 150 s while p5's LAST Hall stood 40 tiles west; only a Town Hall keeps a seat alive, 15 s grace):
  ' a gone target goes first to the nearest known enemy Hall within hqR of my group when my group + allied field
  ' units within 60 have tgtOdds >= ptOdds there; else the rest of the base as before. Log '-> enemy Hall'.
  ' losses, so an army kept alive at 20:00 is worth nothing): from egT s on, a team stage waits at most egS s and
  ' 'group spent' needs pooled odds < egOd/100 (not fsOd). Log 'endgame'.
  egKnob = 1
  egT = 1020
  egS = 15
  egOd = 100
  ' for me - and walked home): the pooled 'spent' bar is egOd at all times, not only from egT. Log as before.
  ayKnob = 1
  ' home and nobody attacked for 2-3 min, 86-140 army units alive at 20:00): from fzT s on, a launched group that would
  ' abort (spent, outweighed, no target at odds) instead moves to the heaviest allied group that mailed S/E/H/M within
  ' fzFr s (weight >= fzMw): to its centre while > fzR away, then onto its target. With no such ally, the relaunch
  ' wait is 10 s, not 45. Log 'finish'.
  ' picks (nearestEB) skip defeated seats' buildings from fkT on, the finish merge takes only allies within 40 of my
  ' group or of my finish lock (s1 alone on p5 main was sent 95 tiles north). No new scalar (global count at limit).
  fzKnob = 1
  fzT = 960
  fzFr = 10
  fzMw = 800
  fzR = 10
  fzLg = 0
  ' on, a launched group's target is a remembered enemy Hall (Hall memory bf 2368-2463: x, y, owner+1, stamp; dropped
  ' when its tile is in sight and it is not seen), the nearest to the group, locked until it is gone. Log 'finish: lock'.
  fkKnob = 1
  fkT = 960
  ' split the team: 65 Soldiers together at 160,90 went 2 seats to p3, 1 alone to p5, 63 lost for ~9; s0 locked p3 from
  ' home while s1+s2 took dying p5): ONE TEAM LOCK. The heaviest fresh allied mailer (mail <= tlAge s, w above mine,
  ' tie: lower seat) leads. A gone-target claim takes its mailed target when that is a known enemy building and its
  ' group is within tlR of mine; with an ally near, my own claim is the nearest base, not a rank split. In finish mode
  ' my lock follows its target when that is a remembered Hall of a live seat (switch only when not at my own lock,
  ' 15, and the leader is tlHy% heavier). Log 'team lock'.
  ' buildings left 113 vs 85; finish follow alone fired once in 12 logs (3007 won 19:40 vs 19:15). Splitting seats over
  ' 413 BH1: gone-target claims by allocation over the live enemy seats (zqAlloc, log 'alloc'): each seat's need is
  ' zqF% of its remembered army + towers, the cheapest filled first by the nearest team groups
  ' armies are rarely known (needs of 1 without a floor; with the mean-group floor a lone seat is pulled onto the first
  ' seat), and each seat sees a different team (stale mail), so 2-3 seats pile onto one enemy: the block again. The
  ' deterministic rank split (2 top, 1 bottom) stays.
  zqKnob = 0
  zqF = 150
  tlKnob = 0
  tlAge = 8
  tlR = 60
  tlHy = 110
  ' the second seat (8 seeds 3W5D vs 5W3D), so OFF; the finish-lock follow stays
  tlC = 0
  tlCt = 0
  fkX = 0
  fkY = 0
  fmQ = 45
  fkTm = 0
  hqKnob = 0
  hqR = 45
  ' engine's automatic stones skip a target with a friendly unit in the splash; my explicit shell orders did not. Before
  ' each explicit shell order (enemy Catapult, tower, building) count own + allied units within ffR of the aim point;
  ' if any, no explicit order (the Catapult keeps its group order and auto-acquires a safe target). Log 'ffskip'.
  ffKnob = 2
  ffR = 2
  ' at Catapult pace, arriving 1170-1185): bf(2751) = 1 (bjKnob) = from fzT on, while the belief tracks seen in the
  ' last 30 s weigh under 3 Soldiers (bf(2750) = 1, log 'bj'), no merge wait, no team stage / cat wait, and the
  ' spread slots skip the regroup on the centre so fast units go ahead of the Catapults
  bf(2751) = 0
  ' stood at 20:00, and a seat is out 15 s after its last Hall): bf(2754) = 1 (hlKnob) = a launched group with a seen
  ' enemy Hall within 15 of its centre and no known Tower within 9 of that Hall attacks the Hall explicitly, unit by
  ' unit, while no enemy army is within 5 of the unit; 2 = the same from fkT only (bf 2755-2757 = Hall id, x, y; log 'hallhit')
  bf(2754) = 0
  ' 413 BK1: bf(2760) = 1 (mkKnob) = mine-scout split: +80 on a mine by an ally's mailed target, -40 within 30 of a dead start
  bf(2760) = 1
  ' aim 30: bf(2761) = 1 (ckKnob) = commit: 'outweighed'/'group spent' abort only when the foe near outweighs group +
  ' allies bf(2764)% or all I can bring 150%; else rear forward (bf 2762 = tick of the last commit, 2763 = log time);
  ' 2 = also the abort's foe weight counts SEEN enemies only, no belief ghosts (bf 2767 = saved noGh); needs group w >= 300; 2 = also an outweighed group with no allies holds its spot till the rear arrives; 3 = commit only spent with foe <= group+allies, or foe <= 1.35x and group+allies+stream+rear >= 1.3x foe (no seen-only)
  bf(2761) = 4
  ' CA2: bf(2772) = 1 (fsKnob) = in finish an aborting group within 20 of a live enemy building that the foe near
  ' does not outweigh 1.2x stays and presses it instead of merging with a far ally
  ' m2292a (ck4+CA2) 2W6D, m2292b (ck0+CA2) 5W3D vs control 6W2D: OFF
  bf(2772) = 0
  ' CA3 (V7-3): bf(2773) = 1 = finish split by work left: see 'finish: split' (bf 2774 split tick, 2775/2776 target)
  bf(2773) = 1
  bf(2764) = 250
  hqT = 900
  psFr = 15
  psSr = 20
  ' 3002 860: s0 'entered' from 63 tiles on its stage timer, s1 went in on that mail and was spent alone at 870)
  psE = 35
  psW = 0
  aqTr = 9
  aqLo = 30
  aqMin = 1000
  aqMx = 60
  aqT = 0
  aqX = 0
  aqY = 0
  mzLs = 0
  mzNt = 0
  fsOd = 200
  thrD = 0
  fsT = 0
  ptHt = 0
  ptAb = 0
  jrKnob = 1
  mgMax = 30
  prT = 0
  dfWas = 0
  gdT = -100000
  mgT = 0
  gTx = 0
  gTy = 0
  jnT2 = -100000
  noGh = 0
  fnS = -100000
  jnW = 0
  jnT = -100000
  cpLast = -100000
  hpDet = 0
  advOut = 120
  aheadIn = 150
  behindIn = 75
  tier2Army = 16
  scoutAt = 24 * 60
  baseR = 16
  dgKnob = 1
  annMax = 950
  uw(0) = 100
  uw(1) = 100
  uw(2) = 194
  uw(3) = 133
  uw(4) = 323
  uw(5) = 300
  uw(6) = 76
  uw(7) = 100
  uw(8) = 100
  uw(9) = 100
  ' ---- state ----
  mineId = nearestMine(homeX + 2, homeY + 1)
  woodWant = 3
  plan$ = "open"
  lastPlan$ = ""
  launched = 0
  relaunchAt = 0
  scoutId = 0
  scoutMode = 0
  watchId = 0
  ringR = 1
  ringK = 0
  latBase = 0
  nextScanTick = 0
  peonsMade = 5
  dxe = enemyHomeX - homeX
  dye = enemyHomeY - homeY
  ade = dxe
  if ade < 0 then
    ade = 0 - ade
  end if
  ady = dye
  if ady < 0 then
    ady = 0 - ady
  end if
  if ady > ade then
    ade = ady
  end if
  if ade < 1 then
    ade = 1
  end if
  g0x = homeX + 2 + (dxe * 7) \ ade
  g0y = homeY + 1 + (dye * 7) \ ade
  call laneWalk(homeX + 1, homeY + 1, enemyHomeX)
  if lwDx < 0 then
    lwDx = g0x
    lwDy = g0y
  end if
  if lwHx < 0 then
    lwHx = lwDx
    lwHy = lwDy
  end if
  if lwCx < 0 then
    lwCx = lwHx
    lwCy = lwHy
  end if
  holdX = g0x
  holdY = g0y
  call note("lanePts", "home " + str$(g0x) + "," + str$(g0y) + " exit " + str$(lwDx) + "," + str$(lwDy) + " outer " + str$(lwHx) + "," + str$(lwHy) + " centre " + str$(lwCx) + "," + str$(lwCy), "")
end if

sub laneWalk(sx, sy, ex)
  ' cheap lane walk: step from home toward the enemy along x, follow the corridor; width = open run length.
  ' exit = narrowest at dx 8-25, outer = narrowest at dx 26-45, centre = narrowest at dx 46-75 (not past half way)
  lwDx = -1
  lwDy = -1
  lwHx = -1
  lwHy = -1
  lwCx = -1
  lwCy = -1
  lwDw = 99
  lwHw = 99
  lwCw = 99
  sg = 1
  if ex < sx then
    sg = -1
  end if
  half = (ex - sx) * sg \ 2
  wy = sy
  wdx = 4
  while wdx < 76
    wx = sx + sg * wdx
    if wx < 0 or wx >= mapSize or wdx > half then
      wdx = 99
    else
      yy = -1
      wo = 0
      while wo < 6 and yy < 0
        wc = wy + wo
        if wc >= 0 and wc < mapSize then
          if tilePassable(wx, wc) = 1 then
            yy = wc
          end if
        end if
        if yy < 0 then
          wc = wy - wo
          if wc >= 0 and wc < mapSize then
            if tilePassable(wx, wc) = 1 then
              yy = wc
            end if
          end if
        end if
        wo = wo + 1
      wend
      if yy >= 0 then
        wa = yy
        wgo = 1
        while wgo = 1
          wgo = 0
          if wa - 1 >= 0 and yy - wa < 8 then
            if tilePassable(wx, wa - 1) = 1 then
              wa = wa - 1
              wgo = 1
            end if
          end if
        wend
        wb = yy
        wgo = 1
        while wgo = 1
          wgo = 0
          if wb + 1 < mapSize and wb - yy < 8 then
            if tilePassable(wx, wb + 1) = 1 then
              wb = wb + 1
              wgo = 1
            end if
          end if
        wend
        wm = (wa + wb) \ 2 - yy
        if wm > 1 then
          wm = 1
        end if
        if wm < -1 then
          wm = -1
        end if
        wy = yy + wm
        ww = wb - wa + 1
        if wdx >= 8 and wdx <= 25 and ww < lwDw then
          lwDw = ww
          lwDx = wx
          lwDy = wy
        end if
        if wdx >= 26 and wdx <= 45 and ww < lwHw then
          lwHw = ww
          lwHx = wx
          lwHy = wy
        end if
        if wdx >= 46 and wdx <= 75 and ww < lwCw then
          lwCw = ww
          lwCx = wx
          lwCy = wy
        end if
      end if
      wdx = wdx + 1
    end if
  wend
end sub

sub openSpot(px, py, rad)
  ' todo 371: nearest tile to px,py (Chebyshev rings up to rad) whose 5x5 is all open; osOk = 1 when found,
  ' else the most open one seen (osB = open tiles of 25). tilePassable costs 3 work units.
  osOk = 0
  osX = px
  osY = py
  osB = -1
  osR = 0
  while osR <= rad and osOk = 0
    osA = 0 - osR
    while osA <= osR and osOk = 0
      osC = 0 - osR
      while osC <= osR and osOk = 0
        if osA = 0 - osR or osA = osR or osC = 0 - osR or osC = osR then
          osQx = px + osA
          osQy = py + osC
          if osQx >= 2 and osQy >= 2 and osQx < mapSize - 2 and osQy < mapSize - 2 then
            if tilePassable(osQx, osQy) = 1 then
              osK = 0
              osF = 0
              osI = -2
              while osI <= 2 and osF <= 25 - osB
                osJ = -2
                while osJ <= 2
                  if tilePassable(osQx + osI, osQy + osJ) = 1 then
                    osK = osK + 1
                  else
                    osF = osF + 1
                  end if
                  osJ = osJ + 1
                wend
                osI = osI + 1
              wend
              if osK > osB and osI > 2 then
                osB = osK
                osX = osQx
                osY = osQy
                if osK = 25 then
                  osOk = 1
                end if
              end if
            end if
          end if
        end if
        osC = osC + 1
      wend
      osA = osA + 1
    wend
    osR = osR + 1
  wend
end sub

sub bubbleMap()
  ' todo 374 (James 07:0x, map geography): each seat has a home clearing, a forward bubble holding 2 mines, a road
  ' from the bubble to the open centre (its centre exit), and roads to the neighbouring bubbles. Bubble centre bbOx,bbOy
  ' = mid of the 2 nearest non-home mines on my side; the natural pair bbNx,bbNy = the 2 mines nearest the bubble
  ' that are 12+ closer to the enemy. Walk cross-sections (s -14..14) from the bubble toward the natural pair,
  ' tracking the open run: the choke is the narrowest run (bbCx,bbCy, width bbW), the mouth is the last run 10+ wide
  ' before it (bbHx,bbHy = the hold: inside the bubble at its centre exit, facing the centre). bbOn 1 ok, -1 failed.
  bbOn = -1
  zqbm1 = 0
  zqbm2 = 0
  zqbd1 = 999
  zqbd2 = 999
  zqbdHE = distance(homeX + 2, homeY + 1, enemyHomeX + 2, enemyHomeY + 1)
  j = ownUnits + ownBuildings
  while j < obsCount
    if obsKind(j) = 3 and obsId(j) <> mineId then
      zqbx = obsX(j) + 1
      zqby = obsY(j) + 1
      dd = distance(zqbx, zqby, homeX + 2, homeY + 1)
      if dd < 40 and distance(zqbx, zqby, enemyHomeX + 2, enemyHomeY + 1) < zqbdHE then
        if dd < zqbd1 then
          zqbd2 = zqbd1
          zqbm2 = zqbm1
          zqbd1 = dd
          zqbm1 = zqbx * 1000 + zqby
        elseif dd < zqbd2 then
          zqbd2 = dd
          zqbm2 = zqbx * 1000 + zqby
        end if
      end if
    end if
    j = j + 1
  wend
  if zqbm2 = 0 then
    call note("bubble", "failed: fewer than 2 bubble mines seen", "")
    exit sub
  end if
  bbOx = (zqbm1 \ 1000 + zqbm2 \ 1000) \ 2
  bbOy = (zqbm1 mod 1000 + zqbm2 mod 1000) \ 2
  zqbdOE = distance(bbOx, bbOy, enemyHomeX + 2, enemyHomeY + 1)
  zqbm1 = 0
  zqbm2 = 0
  zqbd1 = 999
  zqbd2 = 999
  j = ownUnits + ownBuildings
  while j < obsCount
    if obsKind(j) = 3 then
      zqbx = obsX(j) + 1
      zqby = obsY(j) + 1
      dd = distance(zqbx, zqby, bbOx, bbOy)
      if dd < 35 and distance(zqbx, zqby, enemyHomeX + 2, enemyHomeY + 1) + 12 < zqbdOE then
        if dd < zqbd1 then
          zqbd2 = zqbd1
          zqbm2 = zqbm1
          zqbd1 = dd
          zqbm1 = zqbx * 1000 + zqby
        elseif dd < zqbd2 then
          zqbd2 = dd
          zqbm2 = zqbx * 1000 + zqby
        end if
      end if
    end if
    j = j + 1
  wend
  if zqbm2 = 0 then
    bbNx = enemyHomeX + 2
    bbNy = enemyHomeY + 1
  else
    bbNx = (zqbm1 \ 1000 + zqbm2 \ 1000) \ 2
    bbNy = (zqbm1 mod 1000 + zqbm2 mod 1000) \ 2
  end if
  ' unit vector (x100) from the bubble to the natural pair; integer sqrt of the length
  zqbdx = bbNx - bbOx
  zqbdy = bbNy - bbOy
  zqbq = zqbdx * zqbdx + zqbdy * zqbdy
  zqbL = 1
  while (zqbL + 1) * (zqbL + 1) <= zqbq
    zqbL = zqbL + 1
  wend
  bbUx = (zqbdx * 100) \ zqbL
  bbUy = (zqbdy * 100) \ zqbL
  zqbsc = 0
  bbW = 99
  zqbcD = -1
  zqbmD = -1
  zqbmS = 0
  zqbmW = 0
  zqbD = 4
  while zqbD <= 30
    ' nearest open offset to the tracked centre
    zqbk = 0
    zqbs = 99
    while zqbk <= 14 and zqbs = 99
      if zqbsc + zqbk <= 14 then
        if tilePassable(bbOx + (zqbD * bbUx - (zqbsc + zqbk) * bbUy) \ 100, bbOy + (zqbD * bbUy + (zqbsc + zqbk) * bbUx) \ 100) = 1 then
          zqbs = zqbsc + zqbk
        end if
      end if
      if zqbs = 99 and zqbsc - zqbk >= -14 then
        if tilePassable(bbOx + (zqbD * bbUx - (zqbsc - zqbk) * bbUy) \ 100, bbOy + (zqbD * bbUy + (zqbsc - zqbk) * bbUx) \ 100) = 1 then
          zqbs = zqbsc - zqbk
        end if
      end if
      zqbk = zqbk + 1
    wend
    if zqbs <> 99 then
      zqba = zqbs
      zqbgo = 1
      while zqbgo = 1 and zqba > -14
        zqbgo = tilePassable(bbOx + (zqbD * bbUx - (zqba - 1) * bbUy) \ 100, bbOy + (zqbD * bbUy + (zqba - 1) * bbUx) \ 100)
        if zqbgo = 1 then
          zqba = zqba - 1
        end if
      wend
      zqbb = zqbs
      zqbgo = 1
      while zqbgo = 1 and zqbb < 14
        zqbgo = tilePassable(bbOx + (zqbD * bbUx - (zqbb + 1) * bbUy) \ 100, bbOy + (zqbD * bbUy + (zqbb + 1) * bbUx) \ 100)
        if zqbgo = 1 then
          zqbb = zqbb + 1
        end if
      wend
      zqbw = zqbb - zqba + 1
      if zqbw < 29 then
        zqbsc = (zqba + zqbb) \ 2
      end if
      if zqbD >= 8 and zqbw < bbW then
        bbW = zqbw
        zqbcD = zqbD
        zqbcS = zqbsc
        ' the mouth: the last run 10+ wide before this choke
        zqbmD = zqbLD
        zqbmS = zqbLS
        zqbmW = zqbLW
      end if
      if zqbw >= 10 then
        zqbLD = zqbD
        zqbLS = zqbsc
        zqbLW = zqbw
      end if
    end if
    zqbD = zqbD + 1
  wend
  if zqbcD < 0 then
    call note("bubble", "failed: no road from bubble " + str$(bbOx) + "," + str$(bbOy), "")
    exit sub
  end if
  if zqbmD < 0 then
    zqbmD = zqbcD
    zqbmS = zqbcS
  end if
  bbCx = bbOx + (zqbcD * bbUx - zqbcS * bbUy) \ 100
  bbCy = bbOy + (zqbcD * bbUy + zqbcS * bbUx) \ 100
  bbHx = bbOx + (zqbmD * bbUx - zqbmS * bbUy) \ 100
  bbHy = bbOy + (zqbmD * bbUy + zqbmS * bbUx) \ 100
  bbOn = 1
  call note("bubble", "bubble " + str$(bbOx) + "," + str$(bbOy) + " natural " + str$(bbNx) + "," + str$(bbNy) + " choke " + str$(bbCx) + "," + str$(bbCy) + " w" + str$(bbW) + " d" + str$(zqbcD) + " mouth/hold " + str$(bbHx) + "," + str$(bbHy) + " w" + str$(zqbmW) + " d" + str$(zqbmD), "")
end sub

sub milestone(name$)
  print "M " + name$ + " " + str$(worldTick) + " g" + str$(gold) + " w" + str$(wood) + " food" + str$(foodUsed) + "/" + str$(foodCap)
  sp = instr(name$, " ")
  if sp > 0 then
    k$ = left$(name$, sp - 1)
  else
    k$ = name$
  end if
  fromMs = 1
  call note(k$, name$, "")
  fromMs = 0
end sub

sub mzNum(mzP, mzL)
  ' digits of mzS$ from 1-based mzP, mzL long -> mzV (-1 when not all digits)
  mzV = 0
  mzQ = 0
  while mzQ < mzL
    mzA = asc(mid$(mzS$, mzP + mzQ, 1)) - 48
    if mzA < 0 or mzA > 9 or mzV < 0 then
      mzV = -1
    else
      mzV = mzV * 10 + mzA
    end if
    mzQ = mzQ + 1
  wend
end sub

sub mzPut(mzPv, mzPl)
  if mzPv < 0 then
    mzPv = 0
  end if
  if mzPl = 3 and mzPv > 999 then
    mzPv = 999
  end if
  if mzPv > 999999 then
    mzPv = 999999
  end if
  mzF$ = trim$(str$(mzPv))
  while len(mzF$) < mzPl
    mzF$ = "0" + mzF$
  wend
  mzM$ = mzM$ + mzF$
end sub

sub mzSend(mzKd$, mzTx, mzTy, mzCx, mzCy, mzWw)
  ' DM every allied seat: LT + kind + tx ty cx cy (3 digits) + w (6) = 21 bytes
  mzM$ = "LT" + mzKd$
  call mzPut(mzTx, 3)
  call mzPut(mzTy, 3)
  call mzPut(mzCx, 3)
  call mzPut(mzCy, 3)
  call mzPut(mzWw, 6)
  mzN = mailboxPlayers()
  mzO = 0
  while mzO < 8 and mzO < mzN
    if mzO <> selfPlayer and relation(mzO) <> 2 then
      mzR = sendChat(mzO, mzM$)
    end if
    mzO = mzO + 1
  wend
  mzLs = worldTick
end sub

sub note(kind$, msg$, extra$)
  ' ANNOTATE(time, kind, function, argsJson), at most annMax records (host limit 1000 a seat a game)
  if fromMs = 0 then
    print "N " + kind$ + " " + str$(worldTick \ 24) + " " + msg$
  end if
  if annOff = 1 or annCount >= annMax then
    exit sub
  end if
  q$ = chr$(34)
  j$ = "{" + q$ + "msg" + q$ + ":" + q$ + msg$ + q$ + "," + q$ + "t" + q$ + ":" + str$(worldTick \ 24) + "," + q$ + "g" + q$ + ":" + str$(gold) + "," + q$ + "w" + q$ + ":" + str$(wood) + "," + q$ + "food" + q$ + ":" + str$(foodUsed) + "," + q$ + "army" + q$ + ":" + str$(army) + extra$ + "}"
  st0 = ANNOTATE(worldTick, kind$, "core", j$)
  if st0 = 1 then
    annOff = 1
  elseif st0 = 0 then
    annCount = annCount + 1
  else
    annErr = annErr + 1
    if annErr > 5 then
      annOff = 1
    end if
  end if
end sub

sub ekSpend(ew, ewhy$)
  ' v13 todo 413: a won fight spends the foe weight met there (see ekKnob)
  ek0 = fW(foe)
  fW(foe) = fW(foe) - ew
  if fW(foe) < 0 then
    fW(foe) = 0
  end if
  ekW = ekW + ew \ ekDiv
  call note("spent", "foe w" + str$(ew) + " " + ewhy$ + ": lane foe memory " + str$(ek0) + " -> " + str$(fW(foe)) + ", clock floor -" + str$(ekW), "")
end sub

sub cSlot(ck)
  cs = ck mod 509
  while zhS(cs) = cStamp and zhK(cs) <> ck
    cs = (cs + 1) mod 512
  wend
end sub

sub nearEW(px, py, rr)
  ' enemy army weight (uw, hundredths of a Soldier) within rr of (px, py), from this decision's cluster list
  nw = 0
  jj = 0
  while jj < eCn
    if distance(eCx(jj), eCy(jj), px, py) <= rr then
      nw = nw + eCw(jj)
    end if
    jj = jj + 1
  wend
  ' todo 378: plus the belief state's ghosts (groups not seen now, predicted, weight x confidence)
  jj = 0
  if noGh = 1 then
    jj = nGh
  end if
  while jj < nGh
    if distance(bf(160 + jj * 3 + 0), bf(160 + jj * 3 + 1), px, py) <= rr then
      nw = nw + bf(160 + jj * 3 + 2)
    end if
    jj = jj + 1
  wend
end sub

sub nearOW(px, py, rr)
  ' our army weight within rr of (px, py), from this decision's own cell list
  ow = 0
  jj = 0
  while jj < oCn
    if distance(oCx(jj), oCy(jj), px, py) <= rr then
      ow = ow + oCw(jj)
    end if
    jj = jj + 1
  wend
end sub

sub ffNear(px, py)
  ' 413 AZ1: own or allied units (peons too) within ffR (Chebyshev) of a shell's aim point
  ffN = 0
  jj = 0
  while jj < obsCount and ffN = 0
    if obsKind(jj) = 2 and relation(obsOwner(jj)) <> 2 then
      if distance(obsX(jj), obsY(jj), px, py) <= ffR then
        ffN = 1
      end if
    end if
    jj = jj + 1
  wend
end sub

sub nearAW(px, py, rr)
  ' allies' army weight within rr of (px, py)
  aw = 0
  jj = 0
  while jj < nAl
    if distance(aLx(jj), aLy(jj), px, py) <= rr then
      aw = aw + aLw(jj)
    end if
    jj = jj + 1
  wend
end sub

sub tlPick(tlM, tlMin)
  ' 413 BE2: the heaviest fresh allied mailer above tlMin weight whose target is valid (tlM 1: a remembered Hall of a
  ' live seat, any distance; tlM 0: a known enemy building within 6, its group within tlR of mine). tlNr = fresh
  ' allied mailers within tlR of my group.
  tlO = -1
  tlNr = 0
  tlW = tlMin
  tlCx = gcx * (gW + 1)
  tlCy = gcy * (gW + 1)
  tlCw = gW + 1
  tlQ = 0
  while tlQ < 8
    if tlQ <> selfPlayer and relation(tlQ) <> 2 and bf(2048 + tlQ) > 0 and worldTick - bf(2048 + tlQ) <= 24 * tlAge then
      tlD = distance(bf(2048 + 40 + tlQ), bf(2048 + 48 + tlQ), gcx, gcy)
      if tlD <= tlR then
        tlNr = tlNr + 1
        tlCx = tlCx + bf(2048 + 40 + tlQ) * (bf(2048 + 32 + tlQ) + 1)
        tlCy = tlCy + bf(2048 + 48 + tlQ) * (bf(2048 + 32 + tlQ) + 1)
        tlCw = tlCw + bf(2048 + 32 + tlQ) + 1
      end if
      tlA = bf(2048 + 32 + tlQ)
      if tlA > tlW or (tlA = tlW and tlQ < selfPlayer) then
        tlV = 0
        tlTx = bf(2048 + 16 + tlQ)
        tlTy = bf(2048 + 24 + tlQ)
        if tlM = 1 then
          tlI = 0
          while tlI < 24
            if bf(2370 + tlI * 4) > 0 and distance(bf(2368 + tlI * 4), bf(2369 + tlI * 4), tlTx, tlTy) <= 2 then
              if bf(2464 + bf(2370 + tlI * 4) - 1) = 1 then
                tlV = 1
                tlTx = bf(2368 + tlI * 4)
                tlTy = bf(2369 + tlI * 4)
                tlB = bf(2370 + tlI * 4) - 1
              end if
            end if
            tlI = tlI + 1
          wend
        elseif tlD <= tlR then
          tlSd = zebD
          tlSx = zebX
          tlSy = zebY
          call nearestEB(tlTx, tlTy)
          if zebD <= 6 then
            tlV = 1
          end if
          zebD = tlSd
          zebX = tlSx
          zebY = tlSy
        end if
        if tlV = 1 then
          tlO = tlQ
          tlW = tlA
          tlLd = tlD
          tlX = tlTx
          tlY = tlTy
        end if
      end if
    end if
    tlQ = tlQ + 1
  wend
  tlCx = tlCx \ tlCw
  tlCy = tlCy \ tlCw
end sub

sub zqAlloc()
  ' seats. Each live seat's base nearest the team centre needs zqF% (150) x (remembered army or seen + towers). The
  ' team's groups (mine + fresh allied mailers) fill the cheapest need first, nearest groups first; a need that the
  ' rest cannot bring to odds >= 1 gives its groups to the first filled seat; when even the cheapest cannot be filled,
  ' the whole team blocks onto it. Sets zqS (seat, -1 none), zqX, zqY; bf 2660-2699 scratch. Log 'alloc'.
  zqS = -1
  zqX = 0
  zqY = 0
  zqCx = gcx * (gW + 1)
  zqCy = gcy * (gW + 1)
  zqCw = gW + 1
  zqO = 0
  while zqO < 8
    bf(2692 + zqO) = 0
    bf(2684 + zqO) = 3
    if zqO = selfPlayer then
      bf(2692 + zqO) = 1
    elseif relation(zqO) <> 2 and bf(2048 + zqO) > 0 and worldTick - bf(2048 + zqO) <= 24 * tlAge then
      bf(2692 + zqO) = 1
      zqCx = zqCx + bf(2048 + 40 + zqO) * (bf(2048 + 32 + zqO) + 1)
      zqCy = zqCy + bf(2048 + 48 + zqO) * (bf(2048 + 32 + zqO) + 1)
      zqCw = zqCw + bf(2048 + 32 + zqO) + 1
    end if
    zqO = zqO + 1
  wend
  zqCx = zqCx \ zqCw
  zqCy = zqCy \ zqCw
  ' team group, as the seats are symmetric
  zqW = 0
  zqK = 0
  zqO = 0
  while zqO < 8
    if bf(2692 + zqO) = 1 then
      zqK = zqK + 1
      if zqO = selfPlayer then
        zqW = zqW + gW
      else
        zqW = zqW + bf(2048 + 32 + zqO)
      end if
    end if
    zqO = zqO + 1
  wend
  zqW = zqW \ zqK
  zqN = 0
  zqE = 0
  while zqE < 8
    if zqE <> selfPlayer and relation(zqE) = 2 and (fkKnob = 0 or bf(2464 + zqE) = 1) then
      call nearEBo(zqCx, zqCy, zqE)
      if zboD >= 9999 and zsKnob = 1 and bf(1024 + zqE) > 0 then
        zboX = bf(1024 + zqE)
        zboY = bf(1032 + zqE)
        zboD = 0
      end if
      if zboD < 9999 then
        call tgtOdds(zboX, zboY, 0)
        zqM = tgM
        if bf(704 + zqE) > zqM then
          zqM = bf(704 + zqE)
        end if
        if zqW > zqM then
          zqM = zqW
        end if
        bf(2660 + zqE) = (zqF * (zqM + tgTw)) \ 100 + 1
        bf(2668 + zqE) = zboX
        bf(2676 + zqE) = zboY
        bf(2684 + zqE) = 0
        zqN = zqN + 1
      end if
    end if
    zqE = zqE + 1
  wend
  if zqN = 0 then
    exit sub
  end if
  zqL$ = ""
  zqK = -1
  zqG = 0
  while zqG < zqN
    ' the cheapest unvisited need
    zqE = -1
    zqO = 0
    while zqO < 8
      if bf(2684 + zqO) = 0 then
        if zqE < 0 then
          zqE = zqO
        elseif bf(2660 + zqO) < bf(2660 + zqE) then
          zqE = zqO
        end if
      end if
      zqO = zqO + 1
    wend
    zqW = 0
    zqA = 1
    while zqW < bf(2660 + zqE) and zqA = 1
      zqA = 0
      zqD = 9999
      zqP = -1
      zqO = 0
      while zqO < 8
        if bf(2692 + zqO) = 1 then
          if zqO = selfPlayer then
            zqH = distance(gcx, gcy, bf(2668 + zqE), bf(2676 + zqE))
          else
            zqH = distance(bf(2048 + 40 + zqO), bf(2048 + 48 + zqO), bf(2668 + zqE), bf(2676 + zqE))
          end if
          if zqH < zqD then
            zqD = zqH
            zqP = zqO
          end if
        end if
        zqO = zqO + 1
      wend
      if zqP >= 0 then
        zqA = 1
        bf(2692 + zqP) = 10 + zqE
        if zqP = selfPlayer then
          zqW = zqW + gW
        else
          zqW = zqW + bf(2048 + 32 + zqP)
        end if
      end if
    wend
    if zqW >= bf(2660 + zqE) then
      bf(2684 + zqE) = 1
      if zqK < 0 then
        zqK = zqE
      end if
    else
      bf(2684 + zqE) = 2
      if zqK < 0 then
        ' even the cheapest need cannot be filled: the whole team blocks onto it (every group is already on it)
        zqK = zqE
      elseif zqW * zqF < bf(2660 + zqE) * 50 then
        ' floor every lone seat was pulled onto the first, a block again, 2W2D vs 3W1D; a lone seat's pressure on the
        zqO = 0
        while zqO < 8
          if bf(2692 + zqO) = 10 + zqE then
            bf(2692 + zqO) = 10 + zqK
          end if
          zqO = zqO + 1
        wend
      end if
    end if
    zqL$ = zqL$ + " p" + str$(zqE) + " need " + str$(bf(2660 + zqE)) + " got " + str$(zqW) + " at " + str$(bf(2668 + zqE)) + "," + str$(bf(2676 + zqE)) + ";"
    zqG = zqG + 1
  wend
  if bf(2692 + selfPlayer) = 1 then
    ' every need filled before my turn: the nearest filled seat
    zqD = 9999
    zqO = 0
    while zqO < 8
      if bf(2684 + zqO) = 1 and distance(gcx, gcy, bf(2668 + zqO), bf(2676 + zqO)) < zqD then
        zqD = distance(gcx, gcy, bf(2668 + zqO), bf(2676 + zqO))
        bf(2692 + selfPlayer) = 10 + zqO
      end if
      zqO = zqO + 1
    wend
  end if
  if bf(2692 + selfPlayer) >= 10 then
    zqS = bf(2692 + selfPlayer) - 10
    zqX = bf(2668 + zqS)
    zqY = bf(2676 + zqS)
  end if
  call note("alloc", "me -> p" + str$(zqS) + " " + str$(zqX) + "," + str$(zqY) + " (w" + str$(gW) + ") |" + zqL$, "")
end sub

sub nearestEB(px, py)
  ' v12: nearest known enemy building to (px, py): live lane-foe buildings, remembered ones, known enemy Halls
  zebD = 9999
  zebX = 0
  zebY = 0
  jj = 0
  if fzKnob = 2 and worldTick >= 24 * fkT then
    ' 413 BG2: refresh the live seats (bf 2464-2471) and skip a defeated seat's buildings
    while jj < 8
      bf(2464 + jj) = 0
      jj = jj + 1
    wend
    jj = 0
    while jj < neighborCount
      if neighbor(jj) >= 0 and neighbor(jj) < 8 then
        bf(2464 + neighbor(jj)) = 1
      end if
      jj = jj + 1
    wend
    jj = 0
    if enemyPlayer >= 0 and enemyPlayer < 8 then
      if bf(2464 + enemyPlayer) = 0 then
        jj = nXb
      end if
    end if
  end if
  while jj < nXb
    dd2 = distance(xbX(jj), xbY(jj), px, py)
    if dd2 < zebD then
      zebD = dd2
      zebX = xbX(jj)
      zebY = xbY(jj)
    end if
    jj = jj + 1
  wend
  jj = 0
  while jj < 32
    if bf(234 + jj * 4) > 0 then
      if relation(bf(234 + jj * 4) - 1) = 2 then
        dd2 = distance(bf(232 + jj * 4), bf(233 + jj * 4), px, py)
        if fzKnob = 2 and worldTick >= 24 * fkT then
          if bf(2464 + bf(234 + jj * 4) - 1) = 0 then
            dd2 = 9999
          end if
        end if
        if dd2 < zebD then
          zebD = dd2
          zebX = bf(232 + jj * 4)
          zebY = bf(233 + jj * 4)
        end if
      end if
    end if
    jj = jj + 1
  wend
  jj = 0
  while jj < 8
    if jj <> selfPlayer and ehT(jj) > 0 then
      if relation(jj) = 2 then
        dd2 = distance(ehX(jj), ehY(jj), px, py)
        if fzKnob = 2 and worldTick >= 24 * fkT then
          if bf(2464 + jj) = 0 then
            dd2 = 9999
          end if
        end if
        if dd2 < zebD then
          zebD = dd2
          zebX = ehX(jj)
          zebY = ehY(jj)
        end if
      end if
    end if
    jj = jj + 1
  wend
end sub

sub nearEBo(px, py, po)
  ' v13 413 part 3: nearest known building of enemy seat po to (px, py) (lane-foe list, building memory, its Hall)
  zboD = 9999
  zboX = 0
  zboY = 0
  jj = 0
  if po = enemyPlayer then
    while jj < nXb
      dd2 = distance(xbX(jj), xbY(jj), px, py)
      if dd2 < zboD then
        zboD = dd2
        zboX = xbX(jj)
        zboY = xbY(jj)
      end if
      jj = jj + 1
    wend
  end if
  jj = 0
  while jj < 32
    if bf(234 + jj * 4) = po + 1 then
      dd2 = distance(bf(232 + jj * 4), bf(233 + jj * 4), px, py)
      if dd2 < zboD then
        zboD = dd2
        zboX = bf(232 + jj * 4)
        zboY = bf(233 + jj * 4)
      end if
    end if
    jj = jj + 1
  wend
  if ehT(po) > 0 then
    dd2 = distance(ehX(po), ehY(po), px, py)
    if dd2 < zboD then
      zboD = dd2
      zboX = ehX(po)
      zboY = ehY(po)
    end if
  end if
end sub

sub addGh(gmX, gmY, gmW)
  ' AL1 (v2258b 3001 354: ghosts 953 at 36,85 + 1188 at 34,83 were one ~10-Soldier group held by two tracks; with the
  ' 1000 seen, help turned back on 'outweighed w 3141'): a ghost within 6 of one already listed is the same group,
  ' so the larger of the two counts, not the sum
  gmD = -1
  if gmKnob = 1 then
    gmI = 0
    while gmI < nGh and gmD < 0
      if distance(bf(160 + gmI * 3 + 0), bf(160 + gmI * 3 + 1), gmX, gmY) <= 6 then
        gmD = gmI
      end if
      gmI = gmI + 1
    wend
  end if
  if gmD >= 0 then
    if gmW > bf(160 + gmD * 3 + 2) then
      bf(160 + gmD * 3 + 0) = gmX
      bf(160 + gmD * 3 + 1) = gmY
      bf(160 + gmD * 3 + 2) = gmW
    end if
  elseif nGh < 16 then
    bf(160 + nGh * 3 + 0) = gmX
    bf(160 + nGh * 3 + 1) = gmY
    bf(160 + nGh * 3 + 2) = gmW
    nGh = nGh + 1
  end if
end sub

sub tgtOdds(px, py, ours)
  ' v13 413 part 3: fightOdds against max(seen + ghosts, fading base memory) + remembered towers within 12
  call fightOdds(px, py, 14, ours)
  tgM = oddE
  bmO = 0
  while bmO < 8
    if bmO <> selfPlayer and ehT(bmO) > 0 and bf(712 + bmO) > 0 then
      if relation(bmO) = 2 and distance(ehX(bmO), ehY(bmO), px, py) <= 25 then
        bmA = worldTick - bf(712 + bmO)
        if bmA > 48 and bmA < 24 * bmLife then
          bmA = (bf(704 + bmO) * (24 * bmLife - bmA)) \ (24 * bmLife)
          if bmA > tgM then
            tgM = bmA
          end if
        end if
      end if
    end if
    bmO = bmO + 1
  wend
  tgTw = 0
  jj = 0
  while jj < 16
    if bf(688 + jj) > 0 then
      if distance(bf(656 + jj), bf(672 + jj), px, py) <= 12 then
        tgTw = tgTw + twWt
      end if
    end if
    jj = jj + 1
  wend
  oddE = tgM + tgTw
  fo = ((ours + oddA + oddI) * 100) \ (oddE + 1)
  if fo > 999 then
    fo = 999
  end if
end sub

sub terrD(px, py)
  ' c6 r2b (STRATEGY v2.2.4 no invisible line): distance from (px, py) to my NEAREST Hall (any Hall, not home)
  tdist = 9999
  jj = 0
  while jj < nH
    dd2 = distance(ownHx(jj), ownHy(jj), px, py)
    if dd2 < tdist then
      tdist = dd2
    end if
    jj = jj + 1
  wend
  if nH = 0 then
    tdist = distance(homeX + 2, homeY + 1, px, py)
  end if
end sub

sub fightOdds(px, py, rr, ours)
  ' c6 r2b (STRATEGY Principle 2): the ONE local odds, in percent: (ours + allies within rr) / (foes within rr + 6).
  ' 'ours' = what we bring there (the group, or the whole army when it can arrive in time). Sets fo, oddE, oddA.
  call nearEW(px, py, rr)
  call nearAW(px, py, rr)
  oddE = nw
  oddA = aw
  ' c6 r2c (showcase a9c32338/f4c8f62b: odds 0.76 at 5:04 ignored 2 Barracks mid-training): units in training at a
  ' building within 40 tiles arrive in time and count as ours
  oddI = 0
  jj = 0
  while jj < nInc
    if distance(incX(jj), incY(jj), px, py) <= 40 then
      oddI = oddI + incWt(jj)
    end if
    jj = jj + 1
  wend
  fo = ((ours + aw + oddI) * 100) \ (nw + 1)
  if fo > 999 then
    fo = 999
  end if
end sub

sub etaScan()
  ' todo 377: closest approach of each live track (seen within 8 s, moving >= 0.3 tiles/s) to my Halls and the allied
  ' Halls within etH s. Sets etOw/etOx/etOy/etOt (mine) and etAw/etAx/etAy/etAt (allied), earliest hit each.
  etOw = 0
  etOt = 999
  etAw = 0
  etAt = 999
  etk = 0
  while etk < 16
    if bf(etk * 10 + 5) > 0 and bf(etk * 10 + 4) >= etMin then
      etAg = worldTick - bf(etk * 10 + 5)
      etVx = bf(etk * 10 + 2)
      etVy = bf(etk * 10 + 3)
      etVv = etVx * etVx + etVy * etVy
      if etAg <= 24 * 8 and etVv >= 9 then
        etPx = bf(etk * 10 + 0) + (etVx * etAg) \ 24
        etPy = bf(etk * 10 + 1) + (etVy * etAg) \ 24
        etj = 0
        while etj < nH + alHall and etj < nH + 16
          if etj < nH then
            etTx = ownHx(etj) * 10
            etTy = ownHy(etj) * 10
          else
            etTx = alHx(etj - nH) * 10
            etTy = alHy(etj - nH) * 10
          end if
          etDx = etTx - etPx
          etDy = etTy - etPy
          etT = (etDx * etVx + etDy * etVy) \ etVv
          if etT > 0 and etDx * etDx + etDy * etDy > (baseR * 10) * (baseR * 10) then
            if etT > etH then
              etT = etH
            end if
            etCx = etPx + etVx * etT - etTx
            etCy = etPy + etVy * etT - etTy
            if etCx * etCx + etCy * etCy <= (etR * 10) * (etR * 10) then
              if etj < nH then
                if etT < etOt then
                  etOt = etT
                  etOw = bf(etk * 10 + 4)
                  etOx = etTx \ 10
                  etOy = etTy \ 10
                  etOk = etk
                end if
              elseif etT < etAt then
                etAt = etT
                etAw = bf(etk * 10 + 4)
                etAx = etTx \ 10
                etAy = etTy \ 10
                etAk = etk
              end if
            end if
          end if
          etj = etj + 1
        wend
      end if
    end if
    etk = etk + 1
  wend
end sub

sub tryLattice(kind)
  ' walk the placement lattice around home from the saved cursor; 3x3 cells (2x2 footprint + lane)
  tries = 0
  placedId = 0
  latX = homeX + 1
  latY = homeY + 1
  if latBase > 0 and latBase < nH then
    latX = ownHx(latBase)
    latY = ownHy(latBase)
  end if
  while tries < 24 and placedId = 0 and ringR < 5
    side = 2 * ringR
    seg = ringK \ side
    pos = ringK mod side
    if seg = 0 then
      li = 0 - ringR + pos
      lj = 0 - ringR
    elseif seg = 1 then
      li = ringR
      lj = 0 - ringR + pos
    elseif seg = 2 then
      li = ringR - pos
      lj = ringR
    else
      li = 0 - ringR
      lj = ringR - pos
    end if
    sx = latX + 5 * li
    sy = latY + 4 * lj
    ok = 1
    if sx < 2 or sy < 2 or sx > mapSize - 4 or sy > mapSize - 4 then
      ok = 0
    end if
    if ok = 1 then
      if sx + 3 >= cx0 and sx - 1 <= cx1 and sy + 3 >= cy0 and sy - 1 <= cy1 then
        ok = 0
      end if
    end if
    if ok = 1 then
      if badCell((sx * 157 + sy) mod 8192) = 1 then
        ok = 0
      end if
    end if
    if ok = 1 then
      if canQueueBuild(builder, kind, sx, sy) = 0 then
        ok = 0
      end if
    end if
    blocked = 0
    if ok = 1 then
      if build(builder, kind, sx, sy) <> 0 then
        placedId = 1
      else
        blocked = 1
        tries = 99
      end if
    end if
    if blocked = 0 then
      ringK = ringK + 1
      if ringK >= 8 * ringR then
        ringK = 0
        ringR = ringR + 1
      end if
    end if
    tries = tries + 1
  wend
  if ringR >= 5 then
    ringR = 1
    ringK = 0
    latBase = latBase + 1
    if latBase >= nH then
      latBase = 0
    end if
  end if
end sub

sub tryMill()
  ' 350: Lumber Mill beside the tree nearest home (where the wood peons chop), on the home side of it; else the lattice
  placedId = 0
  tmT = nearestTree(homeX + 1, homeY + 1)
  if tmT >= 0 then
    tmX = tmT mod mapSize
    tmY = tmT \ mapSize
    tmDh = distance(tmX, tmY, homeX + 1, homeY + 1)
    tmB = 999
    tmBx = -1
    tmR = 2
    while tmR <= 4 and tmBx < 0
      tmK = 0
      while tmK < 8
        sx = tmX + tmR * ((tmK mod 3) - 1)
        sy = tmY + tmR * ((tmK \ 3) - 1)
        if tmK >= 4 then
          sx = tmX + tmR * (((tmK + 1) mod 3) - 1)
          sy = tmY + tmR * (((tmK + 1) \ 3) - 1)
        end if
        if sx >= 2 and sy >= 2 and sx <= mapSize - 4 and sy <= mapSize - 4 then
          tmD = distance(sx, sy, homeX + 1, homeY + 1)
          if tmD <= tmDh + 1 and tmD < tmB then
            if canQueueBuild(builder, LumberKind, sx, sy) <> 0 then
              tmB = tmD
              tmBx = sx
              tmBy = sy
            end if
          end if
        end if
        tmK = tmK + 1
      wend
      tmR = tmR + 1
    wend
    if tmBx >= 0 then
      if build(builder, LumberKind, tmBx, tmBy) <> 0 then
        placedId = 1
        call note("millSite", "treeline " + str$(tmX) + "," + str$(tmY) + " at " + str$(tmBx) + "," + str$(tmBy) + " home dist " + str$(tmDh), "")
      end if
    end if
  end if
  if placedId = 0 then
    call tryLattice(LumberKind)
  end if
end sub

sub tryExpHall(cx, cy)
  ' Hall (4x3) origins near a 3x3 mine centred at cx, cy. q 0-7 (polyworld f0d3ff7+, circular exclusion: every Hall
  ' tile centre must be > 5 tiles from the mine centre): diagonal corners (nearest cell 4,4) then sides (5,1);
  ' canPlace refuses them under the old square rule (5 clear tiles), so q 8-15 are the old sites as fallback.
  placedId = 0
  q = 0
  if hcKnob = 0 then
    q = 8
  end if
  ' a close site must not sit within 11 (pickMine's cover test) of another mine with gold: that mine would count as
  ' covered and never get its own Hall (local f0d3ff7 v2225f: Hall 3 ~1 min later at paired mines)
  omN = 0
  if q = 0 then
    j = ownUnits + ownBuildings
    while j < obsCount and omN < 8
      if obsKind(j) = 3 and obsResource(j) > 4000 and distance(obsX(j) + 1, obsY(j) + 1, cx, cy) > 2 and distance(obsX(j) + 1, obsY(j) + 1, cx, cy) < 25 then
        omX(omN) = obsX(j) + 1
        omY(omN) = obsY(j) + 1
        omN = omN + 1
      end if
      j = j + 1
    wend
  end if
  while q < 16 and placedId = 0
    if q = 0 then
      ex = cx + 4
      ey = cy + 4
    elseif q = 1 then
      ex = cx - 7
      ey = cy - 6
    elseif q = 2 then
      ex = cx + 4
      ey = cy - 6
    elseif q = 3 then
      ex = cx - 7
      ey = cy + 4
    elseif q = 4 then
      ex = cx + 5
      ey = cy + 1
    elseif q = 5 then
      ex = cx - 8
      ey = cy + 1
    elseif q = 6 then
      ex = cx + 1
      ey = cy + 5
    elseif q = 7 then
      ex = cx + 1
      ey = cy - 7
    elseif q = 8 then
      ex = cx + 7
      ey = cy - 1
    elseif q = 9 then
      ex = cx - 10
      ey = cy - 1
    elseif q = 10 then
      ex = cx - 2
      ey = cy + 7
    elseif q = 11 then
      ex = cx - 2
      ey = cy - 9
    elseif q = 12 then
      ex = cx + 7
      ey = cy - 5
    elseif q = 13 then
      ex = cx + 7
      ey = cy + 3
    elseif q = 14 then
      ex = cx - 10
      ey = cy - 5
    else
      ex = cx - 10
      ey = cy + 3
    end if
    hcOk = 1
    if q < 8 then
      j = 0
      while j < omN
        if distance(ex, ey, omX(j), omY(j)) <= 11 then
          hcOk = 0
        end if
        j = j + 1
      wend
    end if
    if hcOk = 1 and ex >= 1 and ey >= 1 and ex < mapSize - 5 and ey < mapSize - 4 then
      if badCell((ex * 157 + ey) mod 8192) = 0 and canQueueBuild(builder, HallKind, ex, ey) <> 0 then
        if build(builder, HallKind, ex, ey) <> 0 then
          placedId = 1
          if q < 8 then
            hcN = hcN + 1
          end if
        end if
      end if
    end if
    q = q + 1
  wend
end sub

sub pickMine()
  ' the nearest mine with gold that none of our Halls covers, not lost lately, no enemy army seen near it
  mineB = 0
  mbX = -100
  mbY = -100
  bd = 9999
  ' 386 step 3: live Halls = my Halls with a mine of 1000+ gold within 11
  ' work budget (profiled at up to 167k when it scanned obs once per own building): mines with 1000+ gold listed
  ' once (bf 552-647: x, y; up to 48), then each own building checks the list
  liveH = 0
  lvN = 0
  alHN = 0
  j = ownUnits + ownBuildings
  while j < obsCount
    if obsKind(j) = 3 and lvN < 48 then
      if obsResource(j) > 1000 then
        bf(552 + lvN) = obsX(j) + 1
        if obsResource(j) > rmMin then
          bf(552 + lvN) = obsX(j) + 1001
        end if
        bf(600 + lvN) = obsY(j) + 1
        lvN = lvN + 1
      end if
    elseif gsKnob = 1 and obsKind(j) = 1 and alHN < 20 then
      if obsSub(j) = HallKind and obsOwner(j) >= 0 and obsOwner(j) <> selfPlayer then
        if relation(obsOwner(j)) <> 2 then
          bf(2620 + alHN) = obsX(j) + 2
          bf(2640 + alHN) = obsY(j) + 1
          alHN = alHN + 1
        end if
      end if
    end if
    j = j + 1
  wend
  h = 0
  hlH = 0
  while h < nH
    lvq = 0
    lvh = 0
    j = 0
    while j < lvN and lvh = 0
      if distance(ownHx(h), ownHy(h), bf(552 + j) mod 1000, bf(600 + j)) <= 11 then
        lvq = 1
        if bf(552 + j) > 1000 then
          lvh = 1
        end if
      end if
      j = j + 1
    wend
    liveH = liveH + lvq
    hlH = hlH + lvh
    h = h + 1
  wend
  if gsKnob = 1 and alHN > 0 then
    ' my Hall shares its mine with an allied Hall: not counted as a live Hall on a rich mine
    h = 0
    hlH = 0
    while h < nH
      lvh = 0
      j = 0
      while j < lvN and lvh = 0
        if bf(552 + j) > 1000 and distance(ownHx(h), ownHy(h), bf(552 + j) mod 1000, bf(600 + j)) <= 11 then
          lvh = 1
          gsK = 0
          while gsK < alHN
            if distance(bf(2620 + gsK), bf(2640 + gsK), bf(552 + j) mod 1000, bf(600 + j)) <= 11 then
              lvh = 0
            end if
            gsK = gsK + 1
          wend
        end if
        j = j + 1
      wend
      hlH = hlH + lvh
      h = h + 1
    wend
  end if
  rxOk = 0
  gsOn = 0
  if gsKnob = 1 and worldTick >= 24 * rmT and nH > 0 and woodPeons >= woodWant + gsN and goldPeons + gsN <= gTgt then
    gsOn = 1
    rxOk = 1
  end if
  if rxKnob = 1 and worldTick >= 24 * 600 and liveH < 3 and nH > 0 then
    rxOk = 1
  end if
  if rmKnob = 1 and worldTick >= 24 * rmT and hlH < rmK and nH > 0 then
    rxOk = 1
  end if
  j = ownUnits + ownBuildings
  while j < obsCount
    if obsKind(j) = 3 and obsId(j) <> mineId and obsResource(j) > 4000 then
      covered = 0
      h = 0
      while h < nH
        if distance(ownHx(h), ownHy(h), obsX(j) + 1, obsY(j) + 1) <= 11 then
          covered = 1
        end if
        h = h + 1
      wend
      if gsKnob = 1 then
        h = 0
        while h < alHN
          if distance(bf(2620 + h), bf(2640 + h), obsX(j) + 1, obsY(j) + 1) <= 11 then
            covered = 1
          end if
          h = h + 1
        wend
      end if
      ' c6 (STRATEGY v2.2 Principle 0): forward sites preferred; score = travel from home minus half the progress
      ' toward the enemy; never past the enemy's own half (60% of the way)
      fwd = 0
      dhe = distance(homeX + 2, homeY + 1, enemyHomeX + 2, enemyHomeY + 1)
      dme = distance(obsX(j) + 1, obsY(j) + 1, enemyHomeX + 2, enemyHomeY + 1)
      if dme * 100 < dhe * 40 then
        fwd = 1
      end if
      if covered = 0 and fwd = 0 and mineLost(obsId(j) mod 256) <= worldTick then
        dr0 = distance(obsX(j) + 1, obsY(j) + 1, homeX + 2, homeY + 1)
        dd = dr0 - (dhe - dme) \ 2
        if dd < bd and dr0 <= 50 then
          bd = dd
          mineB = obsId(j)
          mbX = obsX(j) + 1
          mbY = obsY(j) + 1
        end if
      end if
      if covered = 0 and rxOk = 1 and mineLost(obsId(j) mod 256) <= worldTick then
        ' 386 step 3: re-expansion: distance from my nearest Hall + 30 (a normal pick wins ties), no known enemy Hall within 15
        rxD = 9999
        h = 0
        while h < nH
          dd = distance(ownHx(h), ownHy(h), obsX(j) + 1, obsY(j) + 1)
          if dd < rxD then
            rxD = dd
          end if
          h = h + 1
        wend
        h = 0
        while h < 8 and rxD <= 50
          if h <> selfPlayer and ehT(h) > 0 then
            if distance(ehX(h), ehY(h), obsX(j) + 1, obsY(j) + 1) < 15 then
              rxD = 9999
            end if
          end if
          h = h + 1
        wend
        if rxD <= 50 and rxD + 30 < bd then
          bd = rxD + 30
          mineB = obsId(j)
          mbX = obsX(j) + 1
          mbY = obsY(j) + 1
        end if
      end if
    end if
    j = j + 1
  wend
end sub

sub atkOrd(oid, tid)
  ' 376: one attack order per unit per target; re-issue only when the unit is idle or merely moving (target lost)
  ok = oid mod 4096
  oc = -1 - tid
  if dvKnob = 0 or ordI(ok) <> oid or ordP(ok) <> oc or st < 2 then
    dr = attackUnit(oid, tid)
    ordI(ok) = oid
    ordP(ok) = oc
    nOrd = nOrd + 1
  end if
end sub

sub order(oid, tx, ty, am)
  ' one order per unit per destination: re-issue only on a new destination or when idle away from it
  ok = oid mod 4096
  oc = tx * 1000 + ty + am * 1000000
  oSk = 0
  if otKnob = 1 and ordI(ok) = oid and ordP(ok) >= 0 and st <> 0 then
    oAm = ordP(ok) \ 1000000
    oPx = (ordP(ok) mod 1000000) \ 1000
    oPy = ordP(ok) mod 1000
    oTl = distance(ux, uy, tx, ty) \ 4
    if oTl < otTol then
      oTl = otTol
    end if
    if oTl > 10 then
      oTl = 10
    end if
    if (oAm = am or (oAm = 1 and am = 0)) and distance(oPx, oPy, tx, ty) <= oTl then
      oSk = 1
      nOrdS = nOrdS + 1
    end if
  end if
  if oSk = 0 and (ordI(ok) <> oid or ordP(ok) <> oc or (st = 0 and distance(ux, uy, tx, ty) > 5 and worldTick mod 48 = 0)) then
    if am = 1 then
      dr = attackMove(oid, tx, ty)
    else
      dr = moveUnit(oid, tx, ty)
    end if
    ordI(ok) = oid
    ordP(ok) = oc
    nOrd = nOrd + 1
  end if
end sub

' re-scan the lattice and the mines every 60 s
if worldTick >= nextScanTick then
  nextScanTick = worldTick + 24 * 60
  ringR = 1
  ringK = 0
  m = nearestMine(homeX + 2, homeY + 1)
  if m <> 0 then
    mineId = m
  end if
  rescan = 1
end if

' act 4 times a second
if worldTick mod 6 <> 0 then
  end
end if

mineX = homeX
mineY = homeY
mi = obsIndexOf(mineId)
if mi >= 0 then
  mineX = obsX(mi) + 1
  mineY = obsY(mi) + 1
end if
cx0 = homeX - 2
cx1 = homeX + 5
cy0 = homeY - 2
cy1 = homeY + 4
if mineX - 2 < cx0 then
  cx0 = mineX - 2
end if
if mineX + 2 > cx1 then
  cx1 = mineX + 2
end if
if mineY - 2 < cy0 then
  cy0 = mineY - 2
end if
if mineY + 2 > cy1 then
  cy1 = mineY + 2
end if

' ---- 1. one pass over observations ----
barracksCount = 0
barracksDone = 0
barBusy = 0
smithCount = 0
smithDone = 0
smithId = 0
stablesCount = 0
stablesDone = 0
stablesId = 0
millCount = 0
millDone = 0
myCat = 0
hallsDone = 0
hallSites = 0
farmSites = 0
farmAll = 0
bf(2780) = 0
bf(2781) = 0
sites = 0
stlId = 0
peons = 0
goldPeons = 0
woodPeons = 0
army = 0
armyKn = 0
armyW = 0
builder = 0
builderAlt = 0
nH = 0
eCn = 0
oCn = 0
nCat = 0
nXb = 0
nEb = 0
nAl = 0
alHall = 0
nTw = 0
nInc = 0
cStamp = cStamp + 1
eKn = 0
if mzKnob = 1 then
  ' TEAM MAIL: drain up to 12 messages per decision; keep the last LT message of each allied seat
  mzI = 0
  while mzI < 12 and mailboxCount() > 0
    mzS$ = pullMailbox$()
    mzO = mailboxId()
    if mzO >= 0 and mzO < 8 and len(mzS$) = 21 then
      if left$(mzS$, 2) = "LT" and relation(mzO) <> 2 then
        mzG = 0
        if mid$(mzS$, 3, 1) = "S" then
          mzG = 1
        end if
        if mid$(mzS$, 3, 1) = "E" then
          mzG = 2
        end if
        if mid$(mzS$, 3, 1) = "H" then
          mzG = 3
        end if
        if mid$(mzS$, 3, 1) = "M" then
          mzG = 4
        end if
        call mzNum(4, 3)
        bf(2048 + 16 + mzO) = mzV
        call mzNum(7, 3)
        bf(2048 + 24 + mzO) = mzV
        call mzNum(10, 3)
        bf(2048 + 40 + mzO) = mzV
        call mzNum(13, 3)
        bf(2048 + 48 + mzO) = mzV
        call mzNum(16, 6)
        bf(2048 + 32 + mzO) = mzV
        if mzG > 0 and bf(2048 + 16 + mzO) >= 0 and bf(2048 + 24 + mzO) >= 0 and bf(2048 + 40 + mzO) >= 0 and bf(2048 + 48 + mzO) >= 0 and bf(2048 + 32 + mzO) >= 0 then
          bf(2048 + 8 + mzO) = mzG
          bf(2048 + mzO) = worldTick
          if worldTick - mzNt >= 24 * 20 then
            mzNt = worldTick
            call note("mail", "from p" + str$(mzO) + " " + mzS$, "")
          end if
        else
          bf(2048 + mzO) = 0
        end if
      end if
    end if
    mzI = mzI + 1
  wend
end if
' c4: enemy units are assumed upgraded like the top bots (Edges/Plating from ~4-6 min); ours count our real levels
eUp = 100
if worldTick >= 24 * 270 then
  eUp = 130
end if
if worldTick >= 24 * 400 then
  eUp = 160
end if
pp = 0
while pp < 8
  bf(648 + pp) = eUp
  if euKnob = 1 then
    if fTech(pp) > 0 then
      bf(648 + pp) = 100
      if worldTick >= 24 * 270 and worldTick >= fTech(pp) + 24 * 60 then
        bf(648 + pp) = 130
      end if
      if worldTick >= 24 * 400 and worldTick >= fTech(pp) + 24 * 150 then
        bf(648 + pp) = 160
      end if
    elseif worldTick >= 24 * 600 then
      bf(648 + pp) = 130
    elseif worldTick >= 24 * 400 then
      bf(648 + pp) = 115
    else
      bf(648 + pp) = 100
    end if
  end if
  pp = pp + 1
wend
if worldTick mod 240 = 0 or myUp = 0 then
  myUp = 100 + 15 * (researchLevel(ResEdges) + researchLevel(ResPlating))
end if
pp = 0
while pp < 8
  eAx(pp) = 0
  eAy(pp) = 0
  eAn(pp) = 0
  eAw(pp) = 0
  pp = pp + 1
wend
i = 0
while i < obsCount
  k = obsKind(i)
  o = obsOwner(i)
  if k = 1 and o = selfPlayer then
    s = obsSub(i)
    uc = obsUnderConstruction(i)
    if nH < 32 and s <> FarmKind then
      ownHx(nH) = obsX(i) + 1
      ownHy(nH) = obsY(i) + 1
      nH = nH + 1
    end if
    if uc = 1 then
      sites = sites + 1
      sk = obsId(i) mod 8192
      if siteSeen(sk) = 0 then
        siteSeen(sk) = worldTick
      end if
      if obsHp(i) <= 2 and s <> HallKind and worldTick - siteSeen(sk) > 1080 then
        dr = cancel(obsId(i))
        siteSeen(sk) = 0
        badCell((obsX(i) * 157 + obsY(i)) mod 8192) = 1
      end if
    end if
    if s = HallKind then
      if uc = 1 then
        hallSites = hallSites + 1
        if stlKnob = 1 and obsHp(i) <= 2 and worldTick - siteSeen(sk) > 24 * 30 then
          stlId = obsId(i)
          stlX = obsX(i)
          stlY = obsY(i)
          stlA = worldTick - siteSeen(sk)
        end if
      else
        hallsDone = hallsDone + 1
      end if
    elseif s = FarmKind then
      farmAll = farmAll + 1
      if uc = 1 then
        farmSites = farmSites + 1
      end if
    elseif s = BarracksKind then
      barracksCount = barracksCount + 1
      if uc = 0 then
        barracksDone = barracksDone + 1
        if trainingCount(obsId(i)) > 0 then
          barBusy = barBusy + 1
          ' c6 r2c: a unit in training is an arrival for fightOdds near this Barracks
          if nInc < 8 then
            incX(nInc) = obsX(i) + 1
            incY(nInc) = obsY(i) + 1
            incWt(nInc) = uw(SoldierKind)
            nInc = nInc + 1
          end if
        end if
      end if
    elseif s = LumberKind then
      millCount = millCount + 1
      if uc = 0 then
        millDone = 1
      end if
    elseif s = BlacksmithKind then
      smithCount = smithCount + 1
      if uc = 0 then
        smithDone = 1
        smithId = obsId(i)
      end if
    elseif s = StablesKind then
      stablesCount = stablesCount + 1
      if uc = 0 then
        stablesDone = 1
        stablesId = obsId(i)
        if trainingCount(obsId(i)) > 0 and nInc < 8 then
          incX(nInc) = obsX(i) + 1
          incY(nInc) = obsY(i) + 1
          incWt(nInc) = uw(KnightKind)
          nInc = nInc + 1
        end if
      end if
    end if
  elseif k = 2 and o = selfPlayer then
    s = obsSub(i)
    id = obsId(i)
    if s = PeonKind then
      if bf(2800) = 0 and bf(2801) = 0 and obsIdle(i) = 1 and obsState(i) < 12 and plannedBuildKind(id) < 0 then
        bf(2800) = id
        bf(2801) = 1
        dr = setHoldFire(id, 1)
        call milestone("towerRush worker " + str$(id))
      end if
      peons = peons + 1
      st = obsState(i)
      ' v128 build plans count as sites
      bf(2782) = plannedBuildKind(id)
      if bf(2782) >= 0 then
        sites = sites + 1
        bf(2780) = bf(2780) + buildCostGold(bf(2782))
        bf(2781) = bf(2781) + buildCostWood(bf(2782))
        if bf(2782) = HallKind then
          hallSites = hallSites + 1
        elseif bf(2782) = FarmKind then
          farmAll = farmAll + 1
          farmSites = farmSites + 1
        elseif bf(2782) = BarracksKind then
          barracksCount = barracksCount + 1
        elseif bf(2782) = LumberKind then
          millCount = millCount + 1
        elseif bf(2782) = BlacksmithKind then
          smithCount = smithCount + 1
        elseif bf(2782) = StablesKind then
          stablesCount = stablesCount + 1
        end if
      end if
      if id <> scoutId and id <> bf(2800) and bf(2782) < 0 then
        if st >= 4 and st <= 7 then
          role(id mod 8192) = 1
        elseif st >= 8 and st <= 11 then
          role(id mod 8192) = 2
          if builder = 0 and st = 8 and obsCarrying(i) = 0 then
            if queuedOrderCount(id) = 0 then
              builder = id
            end if
          end if
        elseif st >= 12 and st <= 16 then
          role(id mod 8192) = 5
        end if
        if obsIdle(i) = 1 then
          role(id mod 8192) = 0
          if builderAlt = 0 then
            builderAlt = id
          end if
        end if
        r = role(id mod 8192)
        if r = 1 then
          goldPeons = goldPeons + 1
          if builderAlt = 0 and obsCarrying(i) = 0 then
            if queuedOrderCount(id) = 0 then
              builderAlt = id
            end if
          end if
        elseif r = 2 then
          woodPeons = woodPeons + 1
        end if
      end if
    else
      army = army + 1
      if s = KnightKind then
        armyKn = armyKn + 1
      end if
      if s = CatapultKind then
        myCat = myCat + 1
      end if
      sw = (uw(s mod 10) * myUp) \ 100
      armyW = armyW + sw
      ' c3 locality: own units clustered by cell like the enemy's
      call cSlot(2000000 + (obsX(i) \ 3) * 1000 + obsY(i) \ 3)
      if zhS(cs) = cStamp then
        cqi = zhI(cs)
        oCx(cqi) = oCx(cqi) + obsX(i)
        oCy(cqi) = oCy(cqi) + obsY(i)
        oCw(cqi) = oCw(cqi) + sw
        oCc(cqi) = oCc(cqi) + 1
      elseif oCn < 128 then
        zhS(cs) = cStamp
        zhK(cs) = 2000000 + (obsX(i) \ 3) * 1000 + obsY(i) \ 3
        zhI(cs) = oCn
        oCx(oCn) = obsX(i)
        oCy(oCn) = obsY(i)
        oCw(oCn) = sw
        oCc(oCn) = 1
        oCn = oCn + 1
      end if
    end if
  elseif o >= 0 and o < 8 and o <> selfPlayer then
    if relation(o) <> 2 then
      bf(720 + o) = worldTick
    end if
    if relation(o) <> 2 and k = 1 then
      if obsSub(i) = HallKind then
        if alHall < 16 then
          alHx(alHall) = obsX(i)
          alHy(alHall) = obsY(i)
        end if
        alHall = alHall + 1
      end if
    end if
    if relation(o) <> 2 and k = 2 and nAl < alCap then
      if obsSub(i) <> PeonKind then
        aLx(nAl) = obsX(i)
        aLy(nAl) = obsY(i)
        aLw(nAl) = uw(obsSub(i) mod 10)
        bf(2112 + nAl) = obsId(i)
        nAl = nAl + 1
      end if
    end if
    if relation(o) = 2 then
      if k = 2 then
        s = obsSub(i)
        if s <> PeonKind then
          sw = (uw(s mod 10) * bf(648 + o)) \ 100
          eAx(o) = eAx(o) + obsX(i)
          eAy(o) = eAy(o) + obsY(i)
          eAn(o) = eAn(o) + 1
          eAw(o) = eAw(o) + sw
          if s = KnightKind then
            eKn = eKn + 1
            if fTech(o) = 0 then
              fTech(o) = worldTick
            end if
          end if
          if s = CatapultKind and nCat < 12 then
            catX(nCat) = obsX(i)
            catY(nCat) = obsY(i)
            catId(nCat) = obsId(i)
            catId(60 + nCat) = 0
            nCat = nCat + 1
          end if
          call cSlot(1000000 + (obsX(i) \ 3) * 1000 + obsY(i) \ 3)
          if zhS(cs) = cStamp then
            cqi = zhI(cs)
            eCx(cqi) = eCx(cqi) + obsX(i)
            eCy(cqi) = eCy(cqi) + obsY(i)
            eCw(cqi) = eCw(cqi) + sw
            eCc(cqi) = eCc(cqi) + 1
          elseif eCn < 128 then
            zhS(cs) = cStamp
            zhK(cs) = 1000000 + (obsX(i) \ 3) * 1000 + obsY(i) \ 3
            zhI(cs) = eCn
            eCx(eCn) = obsX(i)
            eCy(eCn) = obsY(i)
            eCw(eCn) = sw
            eCc(eCn) = 1
            eCn = eCn + 1
          end if
        end if
      elseif k = 1 then
        s = obsSub(i)
        if nEb < 64 then
          ' enemy buildings of this decision (bf 360-551: x, y, id; own Catapults pick siege targets from this list, not from obs)
          bf(360 + nEb) = obsX(i) + 1
          bf(424 + nEb) = obsY(i) + 1
          bf(488 + nEb) = obsId(i)
          nEb = nEb + 1
        end if
        if s = TowerKind and nTw < 16 then
          twX(nTw) = obsX(i) + 1
          twY(nTw) = obsY(i) + 1
          twId(nTw) = obsId(i)
          nTw = nTw + 1
        end if
        if nXb < 16 and o = enemyPlayer then
          xbX(nXb) = obsX(i) + 1
          xbY(nXb) = obsY(i) + 1
          nXb = nXb + 1
        end if
        if s = HallKind then
          if distance(obsX(i), obsY(i), enemyHomeX, enemyHomeY) > 4 then
            fHall(o) = 1
          end if
          if ehT(o) = 0 or distance(obsX(i) + 2, obsY(i) + 1, holdX, holdY) < distance(ehX(o), ehY(o), holdX, holdY) then
            ehX(o) = obsX(i) + 2
            ehY(o) = obsY(i) + 1
          end if
          ehT(o) = worldTick
          if distance(obsX(i) + 2, obsY(i) + 1, ehX(o), ehY(o)) <= 2 then
            bf(208 + o) = cStamp
          end if
          if o = enemyPlayer and distance(obsX(i), obsY(i), enemyHomeX, enemyHomeY) <= 2 then
            bf(224 + o) = cStamp
          end if
        elseif s = BarracksKind then
          barSeen = barSeen + 1
        elseif s = BlacksmithKind or s = StablesKind then
          if fTech(o) = 0 then
            fTech(o) = worldTick
          end if
        end if
      end if
    end if
  end if
  i = i + 1
wend
if builder = 0 then
  builder = builderAlt
end if
' One forward worker; base Tower needs Guard upgrade before it can fire.
bf(2815) = 0
bf(2816) = 0
bf(2819) = 0
bf(2813) = 0
bf(2814) = 0
if bf(2801) > 0 and bf(2801) < 9 then
  bf(2807) = obsIndexOf(bf(2800))
  if bf(2807) < 0 then
    bf(2801) = 9
    bf(2800) = 0
    call milestone("towerRush worker lost")
  elseif worldTick > 24 * 300 and bf(2802) = 0 then
    dr = moveUnit(bf(2800), homeX + 2, homeY + 1)
    bf(2801) = 9
    bf(2800) = 0
    call milestone("towerRush opening timeout")
  else
    if bf(2802) = 0 then
      bf(2813) = 1050
      bf(2814) = 350
      if bf(2801) = 2 then
        bf(2813) = 500
        bf(2814) = 150
      end if
      if bf(2801) = 2 then
        i = 0
        while i < ownBuildings and i < obsCount
          if obsKind(i) = 1 and obsOwner(i) = selfPlayer and obsSub(i) = TowerKind then
            if obsX(i) = bf(2803) and obsY(i) = bf(2804) then
              bf(2802) = obsId(i)
              call milestone("towerRush foundation " + str$(bf(2802)))
            end if
          end if
          i = i + 1
        wend
      end if
      if bf(2802) = 0 and worldTick - bf(2805) >= 48 then
        bf(2805) = worldTick
        if bf(2801) = 1 then
          if bf(2835) = 0 then
            bf(2833) = enemyHomeX + 2
            bf(2834) = enemyHomeY + 1
            bf(2836) = enemyPlayer
            if bf(1040) = 1 then
              bf(2837) = 9999
              bf(2822) = 0
              while bf(2822) < playerCount and bf(2822) < 8
                if relation(bf(2822)) = 2 and bf(1024 + bf(2822)) > 0 and bf(1032 + bf(2822)) > 0 then
                  bf(2838) = bf(1032 + bf(2822)) - homeY - 1
                  if bf(2838) < 0 then
                    bf(2838) = 0 - bf(2838)
                  end if
                  if bf(2838) < bf(2837) then
                    bf(2837) = bf(2838)
                    bf(2833) = bf(1024 + bf(2822))
                    bf(2834) = bf(1032 + bf(2822))
                    bf(2836) = bf(2822)
                  end if
                end if
                bf(2822) = bf(2822) + 1
              wend
            end if
          end if
          bf(2808) = bf(2833)
          bf(2809) = bf(2834)
          bf(2810) = nearestMine(bf(2808), bf(2809))
          bf(2811) = obsIndexOf(bf(2810))
          if bf(2811) >= 0 then
            if distance(obsX(bf(2811)), obsY(bf(2811)), bf(2808), bf(2809)) < 14 then
              bf(2808) = (bf(2808) + obsX(bf(2811)) + 1) \ 2
              bf(2809) = (bf(2809) + obsY(bf(2811)) + 1) \ 2
            end if
          end if
          if millCount > 0 and gold >= 1050 and wood >= 350 then
            bf(2820) = -1
            bf(2821) = 99999
            bf(2822) = -3
            while bf(2822) <= 3
              bf(2823) = -3
              while bf(2823) <= 3
                bf(2824) = bf(2808) + bf(2822) - 1
                bf(2825) = bf(2809) + bf(2823) - 1
                if distance(bf(2824) + 1, bf(2825) + 1, bf(2833), bf(2834)) <= 7 then
                  if canPlaceFor(bf(2800), TowerKind, bf(2824), bf(2825)) <> 0 then
                    bf(2826) = distance(bf(2824) + 1, bf(2825) + 1, bf(2808), bf(2809)) * 10 + distance(bf(2824), bf(2825), homeX, homeY)
                    if bf(2826) < bf(2821) then
                      bf(2821) = bf(2826)
                      bf(2820) = bf(2824)
                      bf(2827) = bf(2825)
                    end if
                  end if
                end if
                bf(2823) = bf(2823) + 1
              wend
              bf(2822) = bf(2822) + 1
            wend
            if bf(2820) >= 0 then
              if build(bf(2800), TowerKind, bf(2820), bf(2827)) <> 0 then
                if bf(2835) = 0 then
                  bf(2835) = 1
                  call milestone("towerRush lane foe " + str$(bf(2836)) + " center " + str$(bf(2833)) + "," + str$(bf(2834)) + " map " + str$(bf(1040)))
                end if
                bf(2803) = bf(2820)
                bf(2804) = bf(2827)
                bf(2801) = 2
                bf(2815) = 550
                bf(2816) = 200
                bf(2819) = 1
                bf(2813) = 500
                bf(2814) = 150
                call milestone("towerRush plan " + str$(bf(2803)) + "," + str$(bf(2804)))
              end if
            end if
          end if
          if bf(2801) = 1 then
            bf(2830) = distance(homeX, homeY, bf(2833) - 2, bf(2834) - 1)
            if bf(2830) > 0 then
              bf(2831) = bf(2833) + (homeX - bf(2833) + 2) * 7 \ bf(2830)
              bf(2832) = bf(2834) + (homeY - bf(2834) + 1) * 7 \ bf(2830)
              dr = moveUnit(bf(2800), bf(2831), bf(2832))
            end if
          end if
        elseif plannedBuildKind(bf(2800)) < 0 and obsState(bf(2807)) <> 12 and obsState(bf(2807)) <> 13 then
          bf(2801) = 1
        end if
      end if
    end if
    if bf(2802) <> 0 then
      bf(2806) = obsIndexOf(bf(2802))
      bf(2813) = 500
      bf(2814) = 150
      if bf(2806) < 0 then
        bf(2801) = 9
        bf(2800) = 0
        bf(2813) = 0
        bf(2814) = 0
        call milestone("towerRush tower lost")
      elseif obsUnderConstruction(bf(2806)) = 0 then
        if towerUpgrade(bf(2802)) = 0 and towerUpgradeTarget(bf(2802)) = 0 then
          if millDone = 1 and gold >= 500 and wood >= 150 then
            if upgradeTower(bf(2802), 1) <> 0 then
              bf(2815) = 500
              bf(2816) = 150
              bf(2801) = 3
              call milestone("towerRush Guard upgrade")
            end if
          end if
        else
          bf(2801) = 3
        end if
        if bf(2801) = 3 then
          bf(2813) = 25
          bf(2814) = 25
        end if
        if obsHp(bf(2806)) < obsMaxHp(bf(2806)) then
          if obsState(bf(2807)) <> 15 and obsState(bf(2807)) <> 16 then
            if repair(bf(2800), bf(2802)) <> 0 then
              if bf(2828) = 0 then
                bf(2828) = 1
                call milestone("towerRush first repair " + str$(bf(2802)) + " hp" + str$(obsHp(bf(2806))))
              end if
            end if
          end if
        end if
      elseif obsNeedsBuilder(bf(2806)) <> 0 then
        if worldTick mod 48 = 0 then
          dr = build(bf(2800), TowerKind, bf(2803), bf(2804))
        end if
      end if
    end if
  end if
end if


if cmKnob = 1 then
  cmS = nCat
  cmJ = 0
  while cmJ < cmS
    cmO = -1
    cmA = -1
    cmK = 0
    while cmK < 12
      if catId(36 + cmK) = catId(cmJ) then
        cmO = cmK
      end if
      if cmA < 0 and catId(36 + cmK) = 0 then
        cmA = cmK
      end if
      cmK = cmK + 1
    wend
    if cmO < 0 then
      cmO = cmA
    end if
    if cmO < 0 then
      ' full: replace the oldest
      cmO = 0
      cmK = 1
      while cmK < 12
        if catId(48 + cmK) < catId(48 + cmO) then
          cmO = cmK
        end if
        cmK = cmK + 1
      wend
    end if
    catId(36 + cmO) = catId(cmJ)
    catX(12 + cmO) = catX(cmJ)
    catY(12 + cmO) = catY(cmJ)
    catId(48 + cmO) = worldTick
    cmJ = cmJ + 1
  wend
  cmN = 0
  cmK = 0
  while cmK < 12
    if catId(36 + cmK) <> 0 then
      if worldTick - catId(48 + cmK) > 24 * cmT or catId(48 + cmK) > worldTick then
        catId(36 + cmK) = 0
      elseif catId(48 + cmK) <> worldTick and nCat < 12 then
        catX(nCat) = catX(12 + cmK)
        catY(nCat) = catY(12 + cmK)
        catId(nCat) = catId(36 + cmK)
        catId(60 + nCat) = 1
        nCat = nCat + 1
        cmN = cmN + 1
      end if
    end if
    cmK = cmK + 1
  wend
end if
cqi = 0
while cqi < eCn
  eCx(cqi) = eCx(cqi) \ eCc(cqi)
  eCy(cqi) = eCy(cqi) \ eCc(cqi)
  cqi = cqi + 1
wend
cqi = 0
while cqi < oCn
  oCx(cqi) = oCx(cqi) \ oCc(cqi)
  oCy(cqi) = oCy(cqi) \ oCc(cqi)
  cqi = cqi + 1
wend
' 386: a remembered enemy Hall in sight (my units within 5) but not seen this decision is gone; same for the lane foe's start
if dtKnob = 1 and worldTick mod 48 = 30 then
  ' work budget: on a decision without the army block (mod 12 = 6)
  ' building memory: add each seen enemy building (by position and owner), stamp it seen
  i = 0
  while i < obsCount
    if obsKind(i) = 1 then
      o = obsOwner(i)
      if o >= 0 and o < 8 and o <> selfPlayer then
        if relation(o) = 2 then
          kmF = -1
          kmE = -1
          kmK = 0
          while kmK < 32 and kmF < 0
            if bf(234 + kmK * 4) = o + 1 and bf(232 + kmK * 4) = obsX(i) + 1 and bf(233 + kmK * 4) = obsY(i) + 1 then
              kmF = kmK
            elseif bf(234 + kmK * 4) = 0 and kmE < 0 then
              kmE = kmK
            end if
            kmK = kmK + 1
          wend
          if kmF < 0 and kmE >= 0 then
            kmF = kmE
            bf(232 + kmF * 4) = obsX(i) + 1
            bf(233 + kmF * 4) = obsY(i) + 1
            bf(234 + kmF * 4) = o + 1
          end if
          if kmF >= 0 then
            bf(235 + kmF * 4) = cStamp
          end if
          if fkKnob = 1 and obsSub(i) = HallKind then
            fkF = -1
            fkE = -1
            fkI = 0
            while fkI < 24 and fkF < 0
              if bf(2370 + fkI * 4) = o + 1 and bf(2368 + fkI * 4) = obsX(i) + 2 and bf(2369 + fkI * 4) = obsY(i) + 1 then
                fkF = fkI
              elseif bf(2370 + fkI * 4) = 0 and fkE < 0 then
                fkE = fkI
              end if
              fkI = fkI + 1
            wend
            if fkF < 0 and fkE >= 0 then
              fkF = fkE
              bf(2368 + fkF * 4) = obsX(i) + 2
              bf(2369 + fkF * 4) = obsY(i) + 1
              bf(2370 + fkF * 4) = o + 1
            end if
            if fkF >= 0 then
              bf(2371 + fkF * 4) = cStamp
            end if
          end if
        end if
      end if
    end if
    i = i + 1
  wend
  ' a remembered building whose tile is in sight but was not seen now is gone
  kmK = 0
  while kmK < 32
    if bf(234 + kmK * 4) > 0 and bf(235 + kmK * 4) <> cStamp then
      if tileVisible(bf(232 + kmK * 4), bf(233 + kmK * 4)) = 1 then
        bf(234 + kmK * 4) = 0
      end if
    end if
    kmK = kmK + 1
  wend
  if fkKnob = 1 then
    ' mine memory (bf 2472-2615: x, y, last tick in sight; 48 mines) for the finish scout
    fmJ = ownUnits + ownBuildings
    while fmJ < obsCount
      if obsKind(fmJ) = 3 and obsResource(fmJ) > 500 then
        fmF = -1
        fmI = 0
        while fmI < 48 and fmF < 0
          if bf(2472 + fmI * 3) = obsX(fmJ) + 1 and bf(2473 + fmI * 3) = obsY(fmJ) + 1 then
            fmF = fmI
          elseif bf(2472 + fmI * 3) = 0 then
            fmF = fmI
            bf(2472 + fmI * 3) = obsX(fmJ) + 1
            bf(2473 + fmI * 3) = obsY(fmJ) + 1
            bf(2474 + fmI * 3) = 1
          end if
          fmI = fmI + 1
        wend
        if fmF >= 0 then
          if tileVisible(obsX(fmJ) + 1, obsY(fmJ) + 1) = 1 then
            bf(2474 + fmF * 3) = worldTick
          end if
        end if
      end if
      fmJ = fmJ + 1
    wend
    fkI = 0
    while fkI < 24
      if bf(2370 + fkI * 4) > 0 and bf(2371 + fkI * 4) <> cStamp then
        if tileVisible(bf(2368 + fkI * 4), bf(2369 + fkI * 4)) = 1 then
          call note("deadTarget", "Hall memory: p" + str$(bf(2370 + fkI * 4) - 1) + " Hall at " + str$(bf(2368 + fkI * 4)) + "," + str$(bf(2369 + fkI * 4)) + " is gone", "")
          bf(2370 + fkI * 4) = 0
        end if
      end if
      fkI = fkI + 1
    wend
  end if
  ' v13 413 part 3: tower memory (seen towers until their tile is seen empty) + base memory (army near each enemy Hall)
  if ptKnob = 1 then
    i = 0
    while i < nTw
      twF = -1
      twE = -1
      twK = 0
      while twK < 16 and twF < 0
        if bf(688 + twK) > 0 and bf(656 + twK) = twX(i) and bf(672 + twK) = twY(i) then
          twF = twK
        elseif bf(688 + twK) = 0 and twE < 0 then
          twE = twK
        end if
        twK = twK + 1
      wend
      if twF < 0 and twE >= 0 then
        twF = twE
        bf(656 + twF) = twX(i)
        bf(672 + twF) = twY(i)
      end if
      if twF >= 0 then
        bf(688 + twF) = cStamp
      end if
      i = i + 1
    wend
    twK = 0
    while twK < 16
      if bf(688 + twK) > 0 and bf(688 + twK) <> cStamp then
        if tileVisible(bf(656 + twK), bf(672 + twK)) = 1 then
          bf(688 + twK) = 0
        end if
      end if
      twK = twK + 1
    wend
    bmO = 0
    while bmO < 8
      if bmO <> selfPlayer and ehT(bmO) > 0 then
        if relation(bmO) = 2 then
          if tileVisible(ehX(bmO), ehY(bmO)) = 1 then
            bmA = 0
            jj = 0
            while jj < eCn
              if distance(eCx(jj), eCy(jj), ehX(bmO), ehY(bmO)) <= 20 then
                bmA = bmA + eCw(jj)
              end if
              jj = jj + 1
            wend
            bf(704 + bmO) = bmA
            bf(712 + bmO) = worldTick
          end if
        end if
      end if
      bmO = bmO + 1
    wend
  end if
  ' a remembered enemy Hall (ehX) in sight but not seen this decision is gone; same for the lane foe's start
  dtO = 0
  while dtO < 8
    if dtO <> selfPlayer and ehT(dtO) > 0 and bf(208 + dtO) <> cStamp then
      if tileVisible(ehX(dtO), ehY(dtO)) = 1 then
        ehT(dtO) = 0
        call note("deadTarget", "p" + str$(dtO) + " Hall at " + str$(ehX(dtO)) + "," + str$(ehY(dtO)) + " is gone", "")
      end if
    end if
    dtO = dtO + 1
  wend
  if enemyPlayer >= 0 and enemyPlayer < 8 then
    dtO = enemyPlayer
    if bf(216 + dtO) = 0 and bf(224 + dtO) <> cStamp then
      if tileVisible(enemyHomeX + 2, enemyHomeY + 1) = 1 then
        bf(216 + dtO) = 1
        call note("deadTarget", "p" + str$(dtO) + " start " + str$(enemyHomeX + 2) + "," + str$(enemyHomeY + 1) + " is empty", "")
      end if
    end if
  end if
end if
' v2.2.53 (413 AG1): enemy start estimates (zsKnob)
if zsKnob = 1 and bf(1040) = 0 and worldTick >= 24 * 4 and enemyPlayer >= 0 then
  zsN = 1
  bf(1048) = homeX
  bf(1056) = homeY
  jj = 0
  while jj < alHall and jj < 16
    if alHx(jj) - homeX <= 8 and homeX - alHx(jj) <= 8 and zsN < 8 then
      zsI = zsN
      while zsI > 0 and bf(1056 + zsI - 1) > alHy(jj)
        bf(1048 + zsI) = bf(1048 + zsI - 1)
        bf(1056 + zsI) = bf(1056 + zsI - 1)
        zsI = zsI - 1
      wend
      bf(1048 + zsI) = alHx(jj)
      bf(1056 + zsI) = alHy(jj)
      zsN = zsN + 1
    end if
    jj = jj + 1
  wend
  zsT = 0
  zsE = 0
  jj = 0
  while jj < playerCount and jj < 8
    if jj = selfPlayer or relation(jj) <> 2 then
      zsT = zsT + 1
    end if
    jj = jj + 1
  wend
  bf(1040) = 2
  if zsT = zsN then
    jj = 0
    while jj < playerCount and jj < 8
      if jj <> selfPlayer and relation(jj) = 2 then
        if zsE < zsN then
          bf(1024 + jj) = mapSize - 4 - bf(1048 + zsE) + 2
          bf(1032 + jj) = bf(1056 + zsE) + 1
          if jj = enemyPlayer then
            if distance(bf(1024 + jj), bf(1032 + jj), enemyHomeX + 2, enemyHomeY + 1) <= 12 then
              bf(1040) = 1
            end if
            bf(1024 + jj) = enemyHomeX + 2
            bf(1032 + jj) = enemyHomeY + 1
          end if
        end if
        zsE = zsE + 1
      end if
      jj = jj + 1
    wend
  end if
  if bf(1040) = 2 then
    jj = 0
    while jj < 8
      bf(1024 + jj) = 0
      bf(1032 + jj) = 0
      jj = jj + 1
    wend
  end if
  zs$ = ""
  jj = 0
  while jj < 8
    if bf(1024 + jj) > 0 then
      zs$ = zs$ + " p" + str$(jj) + " " + str$(bf(1024 + jj)) + "," + str$(bf(1032 + jj))
    end if
    jj = jj + 1
  wend
  call note("enemyStarts", "state " + str$(bf(1040)) + " team " + str$(zsT) + " starts seen " + str$(zsN) + " mapSize " + str$(mapSize) + ":" + zs$, "")
end if
if zsKnob = 1 and bf(1040) = 1 and worldTick mod 24 = 12 then
  if enemyPlayer >= 0 and enemyPlayer < 8 then
    if bf(216 + enemyPlayer) = 0 then
      bf(1024 + enemyPlayer) = enemyHomeX + 2
      bf(1032 + enemyPlayer) = enemyHomeY + 1
    end if
  end if
  zsJ = 0
  while zsJ < 8
    if bf(1024 + zsJ) > 0 then
      zsV = 0
      if bf(216 + zsJ) = 1 then
        zsV = 1
      elseif tileVisible(bf(1024 + zsJ), bf(1032 + zsJ)) = 1 then
        call nearEBo(bf(1024 + zsJ), bf(1032 + zsJ), zsJ)
        if zboD > 12 then
          zsV = 1
        end if
      end if
      if zsV = 1 then
        call note("enemyStarts", "p" + str$(zsJ) + " start estimate " + str$(bf(1024 + zsJ)) + "," + str$(bf(1032 + zsJ)) + " seen empty", "")
        bf(1064 + zsJ) = bf(1024 + zsJ)
        bf(1072 + zsJ) = bf(1032 + zsJ)
        bf(1080 + zsJ) = worldTick
        bf(1024 + zsJ) = 0
        bf(1032 + zsJ) = 0
      end if
    end if
    if dsKnob = 1 and bf(1064 + zsJ) > 0 then
      if tileVisible(bf(1064 + zsJ), bf(1072 + zsJ)) = 1 then
        bf(1080 + zsJ) = worldTick
      end if
    end if
    zsJ = zsJ + 1
  wend
end if
' 403 work budget (wkKnob): pickMine (up to 52k) only on mod-12 = 6 decisions, off the army block
if rescan = 1 and (wkKnob = 0 or worldTick mod 12 = 6) then
  rescan = 0
  call pickMine()
end if

' ---- diplomacy: at war with everyone ----
if worldTick mod 240 = 0 then
  n = 0
  while n < neighborCount
    p = neighbor(n)
    if relation(p) = 0 then
      dr = declareWar(p)
    end if
    n = n + 1
  wend
end if

' ---- 2. what we know of the foe: seen army weight (lane foe = enemyPlayer), estimate with growth since seen ----
foe = enemyPlayer
if foe < 0 or foe > 7 then
  foe = 0
end if
eSeen = 0
cqi = 0
while cqi < eCn
  eSeen = eSeen + eCw(cqi)
  cqi = cqi + 1
wend
' a sighting replaces the memory only when bigger than what the memory has decayed to (0.5%/s): an army seen
' once is assumed alive (c1: a lone scout's 1 Soldier read as 'foe w100' launched us into 8)
if fW(foe) > 0 then
  fW(foe) = fW(foe) - (fW(foe) + 799) \ 800
end if
if eSeen > 0 and eSeen >= fW(foe) then
  fW(foe) = eSeen
  fT(foe) = worldTick
end if
if barSeen > fBar(foe) then
  fBar(foe) = barSeen
end if
barSeen = 0
' estimate: last seen weight plus what its Barracks could have made since (one Soldier per 14 s each, age <= 90 s);
' before any sighting, a one-Barracks opening from 2:30
if fT(foe) = 0 then
  estFoe = 0
  if worldTick > 24 * 150 then
    estFoe = ((worldTick - 24 * 150) \ (24 * 14)) * 100
  end if
else
  age = (worldTick - fT(foe)) \ 24
  if age > 90 then
    age = 90
  end if
  nb = fBar(foe)
  if nb < 1 then
    nb = 1
  end if
  estFoe = fW(foe) + (age * 100 * nb) \ 14
end if
if worldTick > 24 * 150 then
  mx = ((worldTick - 24 * 150) \ (24 * 14)) * 70
  if greedy = 1 then
    mx = (mx * 4) \ 7
  end if
  if mx > 2000 then
    mx = 2000
  end if
  if ekKnob = 1 then
    mx = mx - ekW
  end if
  if mx > estFoe then
    estFoe = mx
  end if
end if
' the lane foe's whole-army estimate is what an attack on its base meets
estLane = estFoe
' c3 (James 21:2x): each enemy player's army as an entity: position, weight, last seen, heading (aPx/aPy = position
' 10 s ago). 'Behind' compares only with the armies that can reach us: seen within 60 s and within 50 of our home,
' or the lane foe's estimate while it has not been seen. A home is empty when its army is seen 45+ from it.
reachW = 0
pp = 0
while pp < 8
  if eAn(pp) > 0 then
    if arT(pp) > 0 and worldTick - arT(pp) < 24 * 30 then
      arW(pp) = arW(pp) - (arW(pp) + 399) \ 400
    else
      arW(pp) = 0
    end if
    if eAw(pp) > arW(pp) then
      arW(pp) = eAw(pp)
    end if
    if arT(pp) = 0 or worldTick mod 240 = 0 then
      arPx(pp) = arX(pp)
      arPy(pp) = arY(pp)
    end if
    arX(pp) = eAx(pp) \ eAn(pp)
    arY(pp) = eAy(pp) \ eAn(pp)
    arT(pp) = worldTick
  end if
  pp = pp + 1
wend
' c3 (James 21:3x): strength is judged per GROUP. Enemy cells (3x3 clusters, fresh sightings only) join a group
' whose centre is within 8 tiles, else start one. The plan compares us with the groups that can reach us (centre
' within 40 of home) plus remembered players not seen for 30-60 s near us; not with everything ever seen.
nG = 0
cqi = 0
while cqi < eCn
  gj = 0
  gf = -1
  while gj < nG and gf < 0
    if distance(eCx(cqi), eCy(cqi), grX(gj) \ grN(gj), grY(gj) \ grN(gj)) <= 8 then
      gf = gj
    end if
    gj = gj + 1
  wend
  if gf < 0 and nG < 16 then
    gf = nG
    grX(gf) = 0
    grY(gf) = 0
    grW(gf) = 0
    grN(gf) = 0
    nG = nG + 1
  end if
  if gf >= 0 then
    grX(gf) = grX(gf) + eCx(cqi) * eCc(cqi)
    grY(gf) = grY(gf) + eCy(cqi) * eCc(cqi)
    grW(gf) = grW(gf) + eCw(cqi)
    grN(gf) = grN(gf) + eCc(cqi)
  end if
  cqi = cqi + 1
wend
reachW = 0
bigG = -1
gs$ = ""
gj = 0
while gj < nG
  grX(gj) = grX(gj) \ grN(gj)
  grY(gj) = grY(gj) \ grN(gj)
  call terrD(grX(gj), grY(gj))
  if tdist <= 40 then
    reachW = reachW + grW(gj)
  end if
  if bigG < 0 then
    bigG = gj
  elseif grW(gj) > grW(bigG) then
    bigG = gj
  end if
  if gj < 5 then
    gs$ = gs$ + " w" + str$(grW(gj)) + "@" + str$(grX(gj)) + "," + str$(grY(gj))
  end if
  gj = gj + 1
wend
' ---- todo 378 belief state (James 07:4x: each decision is not an independent estimate) ----
' Tracks (bf*, 16 slots, bfT 0 = free): position in tenths of a tile, velocity in tenths/s (from samples >= 2 s
' apart, smoothed 1/2), weight (a smaller sighting lowers it only by 1/4: fog shows part of a group), last seen.
' Each seen group matches the nearest unmatched track within 12 of its predicted position, else starts one.
' Unmatched tracks are ghosts: predicted forward (at most 15 s of motion), weight x confidence (1 -> 0 over bfLife s);
' a ghost whose predicted spot one of my cells can see (within 5) for 2+ s is dropped. nearEW adds the ghosts.
nGh = 0
if tbKnob = 1 then
  gj = 0
  while gj < nG
    bbt = -1
    bdd = 13
    bk = 0
    while bk < 16
      if bf(bk * 10 + 5) > 0 and bf(bk * 10 + 6) <> cStamp then
        bage = worldTick - bf(bk * 10 + 5)
        if bage > 360 then
          bage = 360
        end if
        bpx = (bf(bk * 10 + 0) + (bf(bk * 10 + 2) * bage) \ 24) \ 10
        bpy = (bf(bk * 10 + 1) + (bf(bk * 10 + 3) * bage) \ 24) \ 10
        dd = distance(bpx, bpy, grX(gj), grY(gj))
        if dd < bdd then
          bdd = dd
          bbt = bk
        end if
      end if
      bk = bk + 1
    wend
    if bbt < 0 then
      ' new track: a free slot, else the oldest
      bk = 0
      bage = -1
      while bk < 16
        if bf(bk * 10 + 5) = 0 then
          bbt = bk
          bk = 16
        elseif bage < 0 or bf(bk * 10 + 5) < bage then
          bage = bf(bk * 10 + 5)
          bbt = bk
        end if
        bk = bk + 1
      wend
      bf(bbt * 10 + 0) = grX(gj) * 10
      bf(bbt * 10 + 1) = grY(gj) * 10
      bf(bbt * 10 + 2) = 0
      bf(bbt * 10 + 3) = 0
      bf(bbt * 10 + 4) = grW(gj)
      bf(bbt * 10 + 7) = bf(bbt * 10 + 0)
      bf(bbt * 10 + 8) = bf(bbt * 10 + 1)
      bf(bbt * 10 + 9) = worldTick
    else
      bf(bbt * 10 + 0) = grX(gj) * 10
      bf(bbt * 10 + 1) = grY(gj) * 10
      ghC = 0
      if ghKnob = 1 and grW(gj) < bf(bbt * 10 + 4) then
        jj = 0
        while jj < oCn and ghC = 0
          if distance(oCx(jj), oCy(jj), grX(gj), grY(gj)) <= 8 then
            ghC = 1
          end if
          jj = jj + 1
        wend
      end if
      if grW(gj) >= bf(bbt * 10 + 4) or ghC = 1 then
        bf(bbt * 10 + 4) = grW(gj)
      else
        ' a smaller sighting: fog shows part of a group, or it lost units. The weight falls toward the sighting with
        ' a ~10 s time constant, and the unseen rest counts as a ghost at the group (v2227c 3006 s0 472 s: a group
        ' tracked at 1850 showed 100, and the forward odds jumped 0.78 -> 7.3 in 13 s)
        bf(bbt * 10 + 4) = bf(bbt * 10 + 4) - (bf(bbt * 10 + 4) - grW(gj)) \ 40
        ' AL1 (v2257b 3001 356: 'outweighed w 2863' = seen 800 + ghosts 923 + 1140 at 30,84/30,86 of one 21-Soldier
        ' group that had split into two seen clusters; each part left its track's 'unseen rest' as a ghost): the
        ' unseen rest is what the track holds above ALL groups seen within 12 of this sighting
        gmF = grW(gj)
        if gmKnob = 1 then
          gmF = 0
          gmI = 0
          while gmI < nG
            if distance(grX(gmI), grY(gmI), grX(gj), grY(gj)) <= 12 then
              gmF = gmF + grW(gmI)
            end if
            gmI = gmI + 1
          wend
        end if
        if bf(bbt * 10 + 4) > gmF then
          call addGh(grX(gj), grY(gj), bf(bbt * 10 + 4) - gmF)
        end if
      end if
      if worldTick - bf(bbt * 10 + 9) >= 48 then
        bvx = ((bf(bbt * 10 + 0) - bf(bbt * 10 + 7)) * 24) \ (worldTick - bf(bbt * 10 + 9))
        bvy = ((bf(bbt * 10 + 1) - bf(bbt * 10 + 8)) * 24) \ (worldTick - bf(bbt * 10 + 9))
        bf(bbt * 10 + 2) = (bf(bbt * 10 + 2) + bvx) \ 2
        bf(bbt * 10 + 3) = (bf(bbt * 10 + 3) + bvy) \ 2
        if bf(bbt * 10 + 2) > 30 then
          bf(bbt * 10 + 2) = 30
        elseif bf(bbt * 10 + 2) < -30 then
          bf(bbt * 10 + 2) = -30
        end if
        if bf(bbt * 10 + 3) > 30 then
          bf(bbt * 10 + 3) = 30
        elseif bf(bbt * 10 + 3) < -30 then
          bf(bbt * 10 + 3) = -30
        end if
        bf(bbt * 10 + 7) = bf(bbt * 10 + 0)
        bf(bbt * 10 + 8) = bf(bbt * 10 + 1)
        bf(bbt * 10 + 9) = worldTick
      end if
    end if
    bf(bbt * 10 + 5) = worldTick
    bf(bbt * 10 + 6) = cStamp
    gj = gj + 1
  wend
  bk = 0
  while bk < 16
    if bf(bk * 10 + 5) > 0 and bf(bk * 10 + 6) <> cStamp then
      bage = worldTick - bf(bk * 10 + 5)
      if bage >= 24 * bfLife then
        bf(bk * 10 + 5) = 0
      else
        bcf = 100 - (bage * 100) \ (24 * bfLife)
        if bage > 360 then
          bage = 360
        end if
        bpx = (bf(bk * 10 + 0) + (bf(bk * 10 + 2) * bage) \ 24) \ 10
        bpy = (bf(bk * 10 + 1) + (bf(bk * 10 + 3) * bage) \ 24) \ 10
        bsee = 0
        ' (checked once a second: a scan of my cells per ghost is the costliest part)
        if worldTick - bf(bk * 10 + 5) >= 48 and worldTick mod 24 = 0 then
          jj = 0
          while jj < oCn and bsee = 0
            if distance(oCx(jj), oCy(jj), bpx, bpy) <= 5 then
              bsee = 1
            end if
            jj = jj + 1
          wend
        end if
        ' a ghost within 8 of groups seen now may be (part of) them: count only its weight above theirs (fog shows
        ' part of a group; dropping the ghost let 1170 fall to 390 in a second, v2227c 3009 s1 327 s)
        bvn = 0
        jj = 0
        while jj < nG
          if distance(grX(jj), grY(jj), bpx, bpy) <= 8 then
            bvn = bvn + grW(jj)
          end if
          jj = jj + 1
        wend
        if bsee = 1 then
          bf(bk * 10 + 5) = 0
        elseif (bf(bk * 10 + 4) * bcf) \ 100 > bvn then
          call addGh(bpx, bpy, (bf(bk * 10 + 4) * bcf) \ 100 - bvn)
        end if
      end if
    end if
    bk = bk + 1
  wend
  if worldTick - bfNoteT >= 24 * 10 and fromMs = 0 then
    bfNoteT = worldTick
    bf$ = ""
    bk = 0
    bvn = 0
    while bk < 16
      if bf(bk * 10 + 5) > 0 and bvn < 8 then
        bf$ = bf$ + " w" + str$(bf(bk * 10 + 4)) + "@" + str$(bf(bk * 10 + 0) \ 10) + "," + str$(bf(bk * 10 + 1) \ 10) + "v" + str$(bf(bk * 10 + 2)) + "," + str$(bf(bk * 10 + 3)) + "a" + str$((worldTick - bf(bk * 10 + 5)) \ 24)
        bvn = bvn + 1
      end if
      bk = bk + 1
    wend
    if bvn > 0 then
      print "N belief " + str$(worldTick \ 24) + " ghosts " + str$(nGh) + bf$
    end if
  end if
end if
' 413 BJ1: finish with no enemy army seen (fresh tracks under 3 Soldiers in the last 30 s)
if bf(2751) = 1 and worldTick >= 24 * fzT then
  bvn = 0
  bk = 0
  while bk < 16
    if bf(bk * 10 + 5) > 0 and worldTick - bf(bk * 10 + 5) <= 24 * 30 then
      bvn = bvn + bf(bk * 10 + 4)
    end if
    bk = bk + 1
  wend
  bk = 0
  if bvn < 300 then
    bk = 1
  end if
  if bk <> bf(2750) then
    bf(2750) = bk
    call note("bj", "no foe army seen " + str$(bk) + " (fresh tracks w" + str$(bvn) + ")", "")
  end if
end if
' memory: a player seen near us 30-60 s ago and not seen now still counts
' todo 378: with the belief state, the unseen groups near us are its ghosts, not a per-player memory
gj = 0
while gj < nGh
  call terrD(bf(160 + gj * 3 + 0), bf(160 + gj * 3 + 1))
  if tdist <= 40 then
    reachW = reachW + bf(160 + gj * 3 + 2)
  end if
  gj = gj + 1
wend
pp = 0
while pp < 8 and tbKnob = 0
  if eAn(pp) = 0 and arT(pp) > 0 and worldTick - arT(pp) < 24 * 60 then
    call terrD(arX(pp), arY(pp))
    if tdist <= 40 then
      reachW = reachW + arW(pp)
    end if
  end if
  pp = pp + 1
wend
if arT(foe) = 0 or worldTick - arT(foe) >= 24 * 90 then
  ' the lane foe has not been seen for 90 s: its estimate may be on the way
  reachW = reachW + estLane \ 2
end if
if nG > 0 and worldTick - grpNoteT >= 24 * 30 then
  grpNoteT = worldTick
  call note("groups", "groups seen:" + gs$ + " reach w" + str$(reachW) + " ours w" + str$(armyW), "")
end if
estFoe = reachW
' LOCALITY (James 21:2x): our side counts only what is near home (own within 40, allies within 25)
call nearOW(homeX + 2, homeY + 1, 40)
call nearAW(homeX + 2, homeY + 1, 25)
homeW = ow
ratio = ((ow + aw) * 100) \ (estFoe + 100)

' ---- 3. threat at any of our buildings ----
thrW = 0
thrX = 0
thrY = 0
h = 0
while h < nH
  call nearEW(ownHx(h), ownHy(h), baseR)
  if nw > thrW then
    thrW = nw
    thrX = ownHx(h)
    thrY = ownHy(h)
  end if
  h = h + 1
wend
thrD = thrW
' todo 377: a tracked group on its way to one of my Halls is a threat before it arrives
if etKnob = 1 and tbKnob = 1 then
  if worldTick mod 24 = 0 then
    call etaScan()
  end if
  if etOw > thrW then
    thrW = etOw
    thrX = etOx
    thrY = etOy
    if worldTick - etNoteT >= 24 * 10 then
      etNoteT = worldTick
      call note("eta", "track w" + str$(etOw) + " at " + str$(bf(etOk * 10 + 0) \ 10) + "," + str$(bf(etOk * 10 + 1) \ 10) + " v" + str$(bf(etOk * 10 + 2)) + "," + str$(bf(etOk * 10 + 3)) + " reaches my Hall " + str$(etOx) + "," + str$(etOy) + " in " + str$(etOt) + " s -> defend now", "")
    end if
  end if
end if
' greedy foe: an extra Hall or tech seen while its army is small
greedy = 0
if fHall(foe) = 1 or fTech(foe) > 0 then
  if fW(foe) <= 300 and worldTick < 24 * 360 then
    greedy = 1
  end if
end if

' ---- 4. plan: defend / behind / even / ahead (re-decided each decision from what we know) ----
if thrW >= 200 then
  plan$ = "defend"
  defT = worldTick
elseif lastPlan$ = "defend" and worldTick - defT < 24 * 20 then
  plan$ = "defend"
elseif ratio < behindIn then
  plan$ = "behind"
elseif ratio >= aheadIn or greedy = 1 then
  plan$ = "ahead"
elseif lastPlan$ = "ahead" and ratio >= 120 then
  plan$ = "ahead"
elseif lastPlan$ = "behind" and ratio < 100 then
  plan$ = "behind"
else
  plan$ = "even"
end if
if plan$ <> lastPlan$ and worldTick - planNoteT >= 24 * 10 then
  planNoteT = worldTick
  lastPlan$ = plan$
  call note("plan", plan$ + ": ours w" + str$(armyW) + " foe est w" + str$(estFoe) + " seen w" + str$(fW(foe)) + " " + str$((worldTick - fT(foe)) \ 24) + " s ago, bar " + str$(fBar(foe)) + " hall " + str$(fHall(foe)) + " tech " + str$(fTech(foe)) + " threat w" + str$(thrW), "")
end if

' ---- 5. workers: opening roles, then gold to saturation and the rest wood ----
' opening (docs/build_order.md): peons 1-3 wood, 4-5 gold; 6 g, 7 g, 8 w, 9 g, 10 g, 11 w, 12 w, 13 g, then alternate
' c6: wood = plan (planWood in the opening, planWoodLate after 3:00), then by need after 4:00
if worldTick < 24 * 180 then
  woodWant = planWood
elseif worldTick < 24 * 240 then
  woodWant = planWoodLate
end if
if worldTick >= 24 * 240 and worldTick mod 240 = 0 then
  ' after the opening: wood follows need (wood binds early, gold later)
  if wood < 400 and gold > 1500 and woodWant < 12 then
    woodWant = woodWant + 1
  elseif wood > 1600 and woodWant > 3 then
    woodWant = woodWant - 1
  end if
end if
' c5 (c4 review Q3: 1500-5800 wood banked while gold-starved): wood piling up and gold short -> peons to gold fast
if worldTick >= 24 * 240 and worldTick mod 48 = 0 and wood > 1500 and gold < 300 and woodWant > 3 then
  woodWant = woodWant - 1
end if
' c6 r2c(2) (local j2 vs beliy: 2-4k gold banked 2:00-5:00 on one mine while wood binds the Hall and Barracks 2):
' gold far above what is held and wood short -> up to goldShift fewer gold peons (they chop instead)
gTgt = planGoldPerMine * hallsDone
' close Hall sites (f0d3ff7+) shorten the trip: one gold peon fewer per close Hall (hcDrop), the rest chop
if hcN > 0 and hallsDone > 1 then
  if hcN < hallsDone - 1 then
    gTgt = gTgt - hcDrop * hcN
  else
    gTgt = gTgt - hcDrop * (hallsDone - 1)
  end if
end if
if planSplitOn = 1 and worldTick < 24 * 255 then
  ' the plan's split: 2 starting gold peons + the gold bits of the peons trained so far
  spV = planSplit
  spG = 2
  spJ = 0
  while spJ <= peons - 6 and spJ < 20
    if spV mod 2 = 1 then
      spG = spG + 1
    end if
    spV = spV \ 2
    spJ = spJ + 1
  wend
  gTgt = spG
  woodWant = peons - spG
  if woodWant < 3 then
    woodWant = 3
  end if
  if spG <> lastSplitG then
    lastSplitG = spG
    call note("split", "g " + str$(spG) + " w " + str$(woodWant) + ": plan (peons " + str$(peons) + ", hashed split " + str$(planSplit) + ")", "")
  end if
elseif worldTick mod 48 = 12 then
  ' todo 360 (v2219r: gold 2-3k held for the 3rd Hall, wood 900-1200 short of its 1200 + the Smith's 400, and
  ' gold - holdGold never reached 1500, so no shift): wbKnob 1 shifts once the held gold is covered and wood is not
  wbOn = 0
  if gold - holdGold >= 1500 then
    wbOn = 1
  end if
  if wbKnob = 1 and holdGold > 0 and gold >= holdGold + 400 then
    wbOn = 1
  end if
  if gShift = 0 and wbOn = 1 and wood < holdWood + 500 and worldTick >= 24 * 90 then
    gShift = goldShift
    call note("woodBind", "gold " + str$(gold) + " held " + str$(holdGold) + " wood " + str$(wood) + " held " + str$(holdWood) + ": " + str$(goldShift) + " gold peons to wood", "")
  elseif gShift > 0 and ((gold - holdGold < 700 and (wbKnob = 0 or holdGold = 0 or gold < holdGold + 100)) or wood >= holdWood + 900) then
    gShift = 0
    call note("woodBind", "off: gold " + str$(gold) + " wood " + str$(wood), "")
  end if
end if
if gShift > 0 and gTgt > gShift then
  gTgt = gTgt - gShift
end if
i = 0
while i < ownUnits + ownBuildings and i < obsCount
  if obsKind(i) = 2 and obsOwner(i) = selfPlayer then
    if obsSub(i) = PeonKind and obsIdle(i) = 1 and obsId(i) <> scoutId and obsId(i) <> bf(2800) then
      id = obsId(i)
      done = 0
      ' plan: peons 1-3 wood, then gold to planGoldPerMine per mine, the rest wood
      if (goldPeons < gTgt and woodPeons >= 3) or woodPeons >= woodWant then
        um = nearestUnsaturatedMine(planGoldPerMine)
        if um <> 0 then
          if harvest(id, um, 0) <> 0 then
            role(id mod 8192) = 1
            goldPeons = goldPeons + 1
            done = 1
          end if
        end if
      end if
      if done = 0 then
        t = nearestTree(obsX(i), obsY(i))
        if t >= 0 then
          if harvest(id, t, 1) <> 0 then
            role(id mod 8192) = 2
            woodPeons = woodPeons + 1
          end if
        end if
      end if
    end if
  end if
  i = i + 1
wend
' too few choppers: one empty gold peon walking to the mine goes to wood, one per 2 s
if worldTick mod 48 = 24 and (woodPeons < woodWant or gShift > 0) and goldPeons > gTgt then
  i = 0
  moved = 0
  while i < ownUnits + ownBuildings and i < obsCount and moved = 0
    if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) = PeonKind and obsCarrying(i) = 0 and obsId(i) <> scoutId and obsId(i) <> bf(2800) then
      if role(obsId(i) mod 8192) = 1 and obsState(i) = 4 then
        t = nearestTree(obsX(i), obsY(i))
        if t >= 0 then
          if harvest(obsId(i), t, 1) <> 0 then
            role(obsId(i) mod 8192) = 2
            moved = 1
          end if
        end if
      end if
    end if
    i = i + 1
  wend
end if
' too many choppers and a mine below saturation: one chopper to gold, one per 2 s
if worldTick mod 48 = 0 and goldPeons < gTgt and woodPeons > woodWant then
  um = nearestUnsaturatedMine(planGoldPerMine)
  if um <> 0 then
    i = 0
    moved = 0
    while i < ownUnits + ownBuildings and i < obsCount and moved = 0
      if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) = PeonKind and obsCarrying(i) = 0 and obsId(i) <> scoutId and obsId(i) <> bf(2800) then
        if role(obsId(i) mod 8192) = 2 and obsState(i) >= 8 and obsState(i) <= 9 then
          if harvest(obsId(i), um, 0) <> 0 then
            role(obsId(i) mod 8192) = 1
            moved = 1
          end if
        end if
      end if
      i = i + 1
    wend
  end if
end if

' ---- 6. scouting: the first Soldier walks via the centre choke to their base, circles it (sight 5), then
' stays at the centre choke as the watch post (a peon scout cost ~1700 gold of mining and sees only 2 tiles) ----
if scoutMode = 0 then
  i = 0
  while i < ownUnits + ownBuildings and i < obsCount and scoutId = 0
    if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) = SoldierKind then
      scoutId = obsId(i)
    end if
    i = i + 1
  wend
  if scoutId <> 0 then
    scoutMode = 1
    scLeg = 0
    scX = enemyHomeX + 2
    scY = enemyHomeY + 1
    scDL = worldTick + 24 * 240
    call note("scout", "soldier " + str$(scoutId) + " via " + str$(lwCx) + "," + str$(lwCy) + " to " + str$(scX) + "," + str$(scY), "")
  end if
elseif scoutMode = 1 then
  si = obsIndexOf(scoutId)
  if si < 0 then
    scoutMode = 3
    scoutId = 0
    call note("scoutLost", "scout died at leg " + str$(scLeg) + "; foe seen w" + str$(fW(foe)) + " bar " + str$(fBar(foe)) + " hall " + str$(fHall(foe)), "")
  else
    ux = obsX(si)
    uy = obsY(si)
    ' legs: 0 centre, 1 their Hall, 2-5 a ring 9 tiles round it, then the centre as the watch post
    wpx = lwCx
    wpy = lwCy
    if scLeg = 1 then
      wpx = scX
      wpy = scY
    elseif scLeg = 2 then
      wpx = scX + 9
      wpy = scY - 9
    elseif scLeg = 3 then
      wpx = scX - 9
      wpy = scY - 9
    elseif scLeg = 4 then
      wpx = scX - 9
      wpy = scY + 9
    elseif scLeg = 5 then
      wpx = scX + 9
      wpy = scY + 9
    end if
    if wpx < 1 then
      wpx = 1
    end if
    if wpy < 1 then
      wpy = 1
    end if
    if wpx > mapSize - 2 then
      wpx = mapSize - 2
    end if
    if wpy > mapSize - 2 then
      wpy = mapSize - 2
    end if
    call nearEW(ux, uy, 5)
    if distance(ux, uy, wpx, wpy) <= 4 then
      scLeg = scLeg + 1
    elseif obsIdle(si) = 1 and scLeg >= 2 then
      scLeg = scLeg + 1
    end if
    if scLeg >= 6 then
      scoutMode = 2
    end if
    if scLeg >= 2 and (nw >= 300 or obsHp(si) < 45 or worldTick > scDL) then
      scoutMode = 2
    end if
    if scoutMode = 2 then
      sawBase = 1
      ' c6 r2 (STRATEGY v2.2.5: the screen replaces the paid watch post): the scout rejoins the main
      call note("scoutSaw", "leg " + str$(scLeg) + " at " + str$(ux) + "," + str$(uy) + " foe w" + str$(fW(foe)) + " bar " + str$(fBar(foe)) + " hall " + str$(fHall(foe)) + " tech " + str$(fTech(foe)) + " near w" + str$(nw), "")
    else
      if ordI(scoutId mod 4096) <> scoutId or ordP(scoutId mod 4096) <> wpx * 1000 + wpy or obsIdle(si) = 1 then
        dr = moveUnit(scoutId, wpx, wpy)
        ordI(scoutId mod 4096) = scoutId
        ordP(scoutId mod 4096) = wpx * 1000 + wpy
      end if
    end if
  end if
end if
if watchId <> 0 then
  if obsIndexOf(watchId) < 0 then
    watchId = 0
  end if
end if

' ---- 6b. threat scaling (STRATEGY v2.2.5): 1 enemy = a scout; ~3+ (weight >= 250) at the screen/hold point or a
' building = the screen is attacked: every Barracks makes Soldiers, the Hall pauses peons, no Hall saving, for 20 s
' after the last sighting (first 10 min). Timing math / plan B: next round.
if worldTick mod 24 = 0 and worldTick < 24 * 600 then
  call nearEW(holdX, holdY, 9)
  scrW = nw
  if thrW > scrW then
    scrW = thrW
  end if
  if scrW >= 250 then
    if worldTick - scrT > 24 * 20 then
      call note("screen", "attacked: foe w" + str$(scrW) + " at hold " + str$(holdX) + "," + str$(holdY) + " threat w" + str$(thrW) + " ours w" + str$(armyW) + " -> Soldiers from every Barracks, peons paused", "")
    end if
    scrT = worldTick
  end if
end if
scrOn = 0
if scrT > 0 and worldTick - scrT <= 24 * 20 then
  scrOn = 1
end if
' ---- 7. construction: one placement per decision, by priority ----
' supply on time-to-cap: food in use + what the Hall(s) and Barracks make in the next ~26 s >= cap incl. sites
foodPend = foodCap + 4 * farmSites + 10 * hallSites
prod = (hallsDone * 32) \ 15 + (barracksDone * 32) \ 12 + 1
needFood = 0
if foodPend < 100 and foodUsed + prod >= foodPend then
  needFood = 1
end if
' c6 (plan, C1): 6 gold peons per mine + wood need; one extra once Hall 2 is placed (it goes there)
if worldTick < 24 * 180 then
  peonTarget = planGoldPerMine * hallsDone + planWood
else
  peonTarget = planGoldPerMine * hallsDone + woodWant
end if
if hallSites > 0 and hallsDone = 1 then
  peonTarget = peonTarget + 1
end if
if wood > 2000 and worldTick mod 48 = 0 then
  if nearestUnsaturatedMine(8) = 0 then
    peonStop = 1
  else
    peonStop = 0
  end if
end if
if wood <= 2000 then
  peonStop = 0
end if
if peonStop = 1 and peons >= 14 then
  peonTarget = peons
end if
if peonTarget > peonMax then
  peonTarget = peonMax
end if
' gold held for a Hall: only while saving for the expansion (counted in production)
holdGold = 0
holdWood = 0
wantExp = 0
' c6 (plan, C2): the forward 2nd Hall is a fixed slot: gold held from expAt - 30 s, placed at expAt; no safe-site
' wait (the main covers it, section 9); only a real threat at our buildings delays it
' c6 (local j2: 3-3.4k gold banked at 4:00 waiting for Hall wood, army 9 at 5:00 vs beliy's 13): Barracks 2 first
' (gold is surplus on one mine once peons cap; wood binds), then the Hall hold
' todo 360 (v2219r: the 3rd-Hall save held 2000 g / 1200 w from the 2nd Hall on; wood bound, so the Smith waited
' 42 s median after Barracks 2): the Smith (sfKnob 1), and its first research (sfKnob 2), go before the 3rd-Hall save
sfOk = 1
if sfKnob >= 1 and hallsDone >= 2 and barracksDone >= 2 and smithCount = 0 then
  sfOk = 0
end if
if sfKnob >= 2 and hallsDone >= 2 and smithDone = 1 then
  if researchLevel(ResEdges) + researchLevel(ResPlating) = 0 and researchTicks(smithId) = 0 then
    sfOk = 0
  end if
end if
if stlId <> 0 then
  if stlA > 24 * 120 then
    dr = cancel(stlId)
    siteSeen(stlId mod 8192) = 0
    badCell((stlX * 157 + stlY) mod 8192) = 1
    hallSites = hallSites - 1
    call milestone("hallStall cancel " + str$(stlX) + "," + str$(stlY) + " age " + str$(stlA / 24))
  elseif builder <> 0 and worldTick - stlT >= 24 * 20 then
    if build(builder, HallKind, stlX, stlY) <> 0 then
      stlT = worldTick
      call milestone("hallStall resume " + str$(stlX) + "," + str$(stlY) + " age " + str$(stlA / 24) + " peon " + str$(builder))
      builder = 0
    end if
  end if
end if
if mineB <> 0 and worldTick >= expAt - 24 * 30 and hallSites = 0 and thrW < 200 and (hallsDone < 4 or (rxOk = 1 and (liveH < 3 or (rmKnob = 1 and hlH < rmK)))) and (planBar2First = 0 or barracksCount >= 2 or worldTick >= expAt + 24 * 60) and sfOk = 1 then
  call nearEW(mbX, mbY, 10)
  if nw = 0 then
    holdGold = hallGold
    holdWood = hallWood
    if worldTick >= expAt then
      wantExp = 1
    end if
  end if
end if
' a Farm that is due gets its gold first (c2: Farms waited for gold while Soldiers took it -> 10 s capped)
if scrOn = 1 then
  holdGold = 0
  holdWood = 0
  wantExp = 0
end if
hHold = holdGold
if needFood = 1 and farmAll >= 2 and gold < 500 + holdGold then
  holdGold = holdGold + 500
end if
' Barracks scale with income: all busy and gold still piling up
barWant = 1
' c6 (local runs: once the Hall stops training peons one mine feeds ~1.8 Barracks; 4-6k gold banked at 3-5 min with one):
' 2nd Barracks from banked gold; more need the 2nd Hall
' c6 (production gate: a Barracks the income cannot feed idles): every Barracks busy for the last 30 s AND gold piling
if barBusy < barracksDone or barracksDone = 0 then
  barIdleT = worldTick
end if
if worldTick >= 24 * 150 and (hallsDone >= 2 or hallSites > 0 or (barracksCount < 2 and planBar2First = 1) or (gold >= 600 + hallGold and wood >= 500 + hallWood)) and barracksCount = barracksDone and worldTick - barIdleT >= 24 * 30 and gold >= 1500 + holdGold then
  barWant = barracksCount + 1
end if
' James 03:1x: research outranks Barracks 3+. resSat = 1 when every available upgrade is researching or done:
' Smith busy or Edges 2 + Plating 2 done; Stables (if any) busy with Windrunner or it is done or no Knights to use it.
resSat = 0
if smithDone = 1 then
  if researchTicks(smithId) > 0 or (researchLevel(ResEdges) >= 2 and researchLevel(ResPlating) >= 2) then
    resSat = 1
  end if
end if
if resSat = 1 and stablesDone = 1 and armyKn >= 4 then
  if researchTicks(stablesId) = 0 and researchLevel(ResWind) < 2 then
    resSat = 0
  end if
end if
' c6 354 step 3 (local beliy3 h: bar 2/2 with 10-35k gold banked from ~10 min, food 74-95/100; barIdleT resets at each
' unit hand-off, so the busy rule never fired): a bank the 2 Barracks cannot spend buys another while food is not capped
if worldTick >= 24 * 360 and barracksCount = barracksDone and barracksDone >= 2 and gold >= bankBar + holdGold and foodUsed < 92 then
  barWant = barracksCount + 1
end if
if barWant > 2 and barracksCount >= 2 and resSat = 0 and resGate = 1 then
  barWant = barracksCount
end if
if worldTick >= 24 * planBar2 and barracksCount < 2 then
  barWant = 2
end if
if barWant > barMax then
  barWant = barMax
end if
' tech (James 19:50): Smith once 2 Barracks train nonstop and gold still accumulates; Stables right after;
' Knights seen -> both at once; ahead/greedy -> army first; defend -> Plating first
techOk = 0
' c4 (hosted c3: top bots had Edges by 4-5 min, Knights by 8; ours came at 8-12 min and lost 54-86 units to Knights):
' Smith as soon as the 2nd Barracks stands, Stables right after the Smith (James 19:50 benchmark: E2+P2 ~6:40)
if barracksDone >= 2 then
  techOk = 1
end if
if eKn >= 2 and barracksDone >= 1 then
  techOk = 1
end if
if foodUsed >= 90 and gold >= 1300 then
  techOk = 1
end if
bf(2817) = gold - bf(2813) - bf(2815)
bf(2818) = wood - bf(2814) - bf(2816)
if builder <> 0 and sites < 3 and bf(2819) = 0 then
  placedId = 0
  if bf(2801) > 0 and bf(2801) < 9 and millCount = 0 then
    if gold >= 600 and wood >= 500 then
      call tryLattice(LumberKind)
      if placedId = 1 then
        bf(2815) = bf(2815) + 600
        bf(2816) = bf(2816) + 500
        call milestone("towerRush Mill plan")
      end if
    end if
  elseif farmAll = 0 and foodUsed >= 7 and bf(2817) >= 500 and bf(2818) >= 300 then
    call tryLattice(FarmKind)
    if placedId = 1 then
      call milestone("farm1")
    end if
  elseif farmAll = 1 and barracksCount = 0 and foodUsed >= 11 and bf(2817) >= 500 and bf(2818) >= 300 then
    call tryLattice(FarmKind)
    if placedId = 1 then
      call milestone("farm2")
    end if
  elseif farmAll >= 1 and barracksCount = 0 and foodUsed >= planBar1Food and (farmAll >= 2 or foodUsed < foodCap - planFarm2Gap) then
    if bf(2817) >= 600 and bf(2818) >= 500 then
      call tryLattice(BarracksKind)
      if placedId = 1 then
        call milestone("barracks1")
      end if
    end if
  elseif needFood = 1 and farmAll >= 1 then
    fmG = 500 + holdGold
    if fmKnob = 1 then
      fmG = 500
    end if
    if bf(2817) >= fmG and bf(2818) >= 300 then
      call tryLattice(FarmKind)
      if placedId = 1 then
        call note("farm", "food " + str$(foodUsed) + "/" + str$(foodCap) + " pending " + str$(foodPend) + " prod " + str$(prod), "")
      end if
    end if
  elseif smKnob = 1 and techOk = 1 and smithCount = 0 and worldTick >= 24 * smT and bf(2817) >= 900 and bf(2818) >= 400 then
    call tryLattice(BlacksmithKind)
    if placedId = 1 then
      call milestone("smith early plan " + plan$)
    end if
  elseif wantExp = 1 and bf(2817) >= hallGold and bf(2818) >= hallWood then
    call tryExpHall(mbX, mbY)
    if placedId = 1 then
      expMine = mineB
      expT = worldTick
      call milestone("expand mine " + str$(mineB) + " at " + str$(mbX) + "," + str$(mbY) + " plan " + plan$ + " live " + str$(liveH) + " hh " + str$(hlH) + " rx " + str$(rxOk) + " al " + str$(alHN) + " gs " + str$(gsOn))
    else
      mineLost(mineB mod 256) = worldTick + 24 * 60
      rescan = 1
    end if
  elseif barracksCount < barWant and bf(2817) >= 600 + holdGold and bf(2818) >= 500 + holdWood and (barracksCount < 2 or smithCount > 0) and (barracksCount < 3 or stablesCount > 0) then
    call tryLattice(BarracksKind)
    if placedId = 1 then
      call milestone("barracks " + str$(barracksCount + 1))
    end if
  elseif techOk = 1 and smithCount = 0 and bf(2817) >= 900 + holdGold and bf(2818) >= 400 + holdWood then
    call tryLattice(BlacksmithKind)
    if placedId = 1 then
      call milestone("smith plan " + plan$ + " knights seen " + str$(eKn))
    end if
  elseif emKnob = 1 and cpKnob = 1 and techOk = 1 and smithCount > 0 and millCount = 0 and bf(2817) >= 600 + holdGold * (1 - emSave) and bf(2818) >= 500 + holdWood * (1 - emSave) then
    call tryMill()
    if placedId = 1 then
      call milestone("mill early")
    end if
  elseif techOk = 1 and smithDone = 1 and stablesCount = 0 and bf(2817) >= 1000 + holdGold and bf(2818) >= 400 + holdWood then
    call tryLattice(StablesKind)
    if placedId = 1 then
      call milestone("stables")
    end if
  elseif cpKnob = 1 and techOk = 1 and smithDone = 1 and stablesCount > 0 and millCount = 0 and (hallsDone >= 3 or worldTick >= 24 * 600) and bf(2817) >= 600 + holdGold and bf(2818) >= 500 + holdWood then
    call tryLattice(LumberKind)
    if placedId = 1 then
      call milestone("mill")
    end if
  end if
end if
' a lost expansion site: hold that mine 4 min before trying it again
if expMine <> 0 and hallSites = 0 and worldTick - expT > 24 * 5 and worldTick - expT < 24 * 200 then
  if hallsDone < expHalls + 1 then
    mineLost(expMine mod 256) = worldTick + 24 * 240
    call note("expLost", "mine " + str$(expMine), "")
    expMine = 0
    rescan = 1
  end if
end if
if expMine <> 0 and hallsDone > expHalls + 1 then
  expHalls = hallsDone - 1
  expMine = 0
  rescan = 1
end if

' todo 360 (v2219r 3003 s1: Smith done 6:18, research held 50 s for a 4th Hall's 2000 g): research goes above the
' save for a 4th+ Hall (STRATEGY: 2nd Hall at 4-5 min, then a 3rd), never above the 2nd or 3rd
rHold = holdGold + bf(2813) + bf(2815)
if reKnob = 1 and hallsDone >= 3 and holdGold >= hallGold then
  rHold = holdGold - hallGold + bf(2813) + bf(2815)
end if
' research: tier 1 once the Smith stands, tier 2 when the army has the size the plan needs; never idles a Barracks
rWantG = 0
if smithDone = 1 and researchTicks(smithId) = 0 then
  rk = ResEdges
  if plan$ = "defend" or plan$ = "behind" then
    rk = ResPlating
  end if
  lv = researchLevel(rk)
  ok2 = 0
  if lv = 0 then
    ok2 = 1
  elseif lv = 1 then
    ok2 = 1
  end if
  if researchLevel(ResEdges + ResPlating - rk) < lv then
    ok2 = 0
  end if
  if ok2 = 0 or canResearch(smithId, rk) = 0 then
    rk = ResEdges + ResPlating - rk
    lv = researchLevel(rk)
    ok2 = 0
    if lv = 0 then
      ok2 = 1
    elseif lv = 1 then
      ok2 = 1
    end if
  end if
  ' James 03:1x: an idle Smith with research left HOLDS its price from unit production (canResearch is 0 while poor)
  if ok2 = 1 and lv < 2 then
    rWantG = 750 * (lv + 1)
  end if
  if ok2 = 1 and gold >= 750 * (lv + 1) + rHold then
    if canResearch(smithId, rk) <> 0 then
      if research(smithId, rk) <> 0 then
        rWantG = 0
        call milestone("research " + str$(rk) + " tier " + str$(lv + 1) + " army " + str$(army))
      end if
    end if
  end if
end if

' James 03:1x: Windrunner (Knight speed, Stables, 2 levels) runs continuously once Knights are in the army
wWantG = 0
if stablesDone = 1 and armyKn >= 4 and researchTicks(stablesId) = 0 then
  lv = researchLevel(ResWind)
  if lv < 2 then
    wWantG = 750 * (lv + 1)
  end if
  if lv < 2 and gold >= 750 * (lv + 1) + rHold then
    if canResearch(stablesId, ResWind) <> 0 then
      if research(stablesId, ResWind) <> 0 then
        wWantG = 0
        call milestone("research " + str$(ResWind) + " tier " + str$(lv + 1) + " knights " + str$(armyKn))
      end if
    end if
  end if
end if

' ---- 8. production: peons nonstop to the target, then units from every Barracks ----
gLeft = gold - holdGold - bf(2780) - bf(2813) - bf(2815)
if resGate = 1 and scrOn = 0 then
  gLeft = gLeft - rWantG - wWantG
end if
fLeft = foodCap - foodUsed
pLeft = peonTarget - peons
if scrOn = 1 then
  pLeft = 0
end if
i = 0
while i < ownBuildings and i < obsCount
  if obsKind(i) = 1 and obsSub(i) = HallKind and obsUnderConstruction(i) = 0 then
    b = obsId(i)
    if trainingCount(b) > 0 then
      pLeft = pLeft - 1
    elseif pLeft > 0 and fLeft > 0 and gold >= 400 + bf(2813) + bf(2815) then
      if train(b, PeonKind) <> 0 then
        fLeft = fLeft - 1
        gLeft = gLeft - 400
        pLeft = pLeft - 1
      end if
    end if
  end if
  i = i + 1
wend
cpWant = 0
if cpKnob = 1 and millDone = 1 and smithDone = 1 then
  cpWant = 2
  if emKnob = 1 then
    cpWant = 2 + army \ 8
    if cpWant > cpMax then
      cpWant = cpMax
    end if
  elseif foodUsed >= 80 then
    cpWant = cpMax
  end if
end if
i = 0
nbI = 0
while i < ownBuildings and i < obsCount
  if obsKind(i) = 1 and obsSub(i) = BarracksKind and obsUnderConstruction(i) = 0 then
    b = obsId(i)
    gAv = 0
    if nbI < nsBar and worldTick < 24 * nsT and scrOn = 0 then
      gAv = hHold
    end if
    nbI = nbI + 1
    gLeft = gLeft + gAv
    if rallyKind(b) < 0 or worldTick mod 240 = 0 then
      if rallyX(b) <> holdX or rallyY(b) <> holdY then
        dr = setRally(b, holdX, holdY)
      end if
    end if
    if trainingCount(b) < 1 and fLeft > 0 and scrOn = 1 and gLeft >= 400 then
      ' Beliy: use completed cavalry tech during the emergency screen, too.
      if smithDone = 1 and stablesDone = 1 and gLeft >= 850 then
        if train(b, KnightKind) <> 0 then
          fLeft = fLeft - 1
          gLeft = gLeft - 850
        end if
      elseif train(b, SoldierKind) <> 0 then
        fLeft = fLeft - 1
        gLeft = gLeft - 400
      end if
    elseif trainingCount(b) < 1 and fLeft > 0 then
      if myCat < cpWant and gLeft >= 900 and wood >= 200 + holdWood + bf(2814) + bf(2816) and worldTick - cpLast > 24 * cpGap then
        ' one Catapult in training at a time (myCat counts only finished ones; no training-kind reader)
        if train(b, CatapultKind) <> 0 then
          cpLast = worldTick
          fLeft = fLeft - 1
          gLeft = gLeft - 900
          myCat = myCat + 1
          call milestone("catapult " + str$(myCat) + " of " + str$(cpWant))
        end if
      elseif smithDone = 1 and stablesDone = 1 and gLeft >= 850 then
        if train(b, KnightKind) <> 0 then
          fLeft = fLeft - 1
          gLeft = gLeft - 850
        end if
      elseif gLeft >= 400 and (stablesDone = 0 or gLeft < 850) then
        if smithDone = 1 and stablesDone = 1 and gLeft < 850 then
          ' Knights are better per food; wait for them unless the Barracks idles long
          barWait = barWait + 1
          if barWait > 16 then
            if train(b, SoldierKind) <> 0 then
              fLeft = fLeft - 1
              gLeft = gLeft - 400
              barWait = 0
            end if
          end if
        elseif train(b, SoldierKind) <> 0 then
          fLeft = fLeft - 1
          gLeft = gLeft - 400
        end if
      end if
    end if
    gLeft = gLeft - gAv
  end if
  i = i + 1
wend

' ---- 8b. want list (STRATEGY v2.2.5, James 23:5x): every 5 s, what I want, its cost, priority (1 = first) and
' whether gold is being saved for it; tools/lvd_review.py flags >10 s with an affordable want not bought ----
if worldTick mod 120 = 60 then
  hIdle = 0
  bIdle = 0
  i = 0
  while i < ownBuildings and i < obsCount
    if obsKind(i) = 1 and obsUnderConstruction(i) = 0 then
      if obsSub(i) = HallKind and trainingCount(obsId(i)) = 0 then
        hIdle = hIdle + 1
      elseif obsSub(i) = BarracksKind and trainingCount(obsId(i)) = 0 then
        bIdle = bIdle + 1
      end if
    end if
    i = i + 1
  wend
  w$ = ""
  sp$ = ""
  if scrOn = 1 and bIdle > 0 and foodUsed < foodCap then
    w$ = w$ + sp$ + "soldier-screen:400:0:1"
    sp$ = " ; "
  end if
  if needFood = 1 and farmAll >= 2 and builder <> 0 then
    w$ = w$ + sp$ + "farm:500:300:1"
    sp$ = " ; "
  end if
  if holdGold >= hallGold then
    w$ = w$ + sp$ + "hall:" + str$(hallGold) + ":" + str$(hallWood) + ":2:save"
    sp$ = " ; "
  end if
  if barracksCount < barWant and farmAll >= 1 and builder <> 0 and (barracksCount < 2 or smithCount > 0) and (barracksCount < 3 or stablesCount > 0) then
    w$ = w$ + sp$ + "barracks:600:500:3"
    sp$ = " ; "
  end if
  if techOk = 1 and smithCount = 0 and builder <> 0 then
    w$ = w$ + sp$ + "smith:900:400:3"
    sp$ = " ; "
  end if
  if techOk = 1 and smithDone = 1 and stablesCount = 0 and builder <> 0 then
    w$ = w$ + sp$ + "stables:1000:400:3"
    sp$ = " ; "
  end if
  if emKnob = 1 and cpKnob = 1 and techOk = 1 and smithCount > 0 and millCount = 0 and builder <> 0 then
    w$ = w$ + sp$ + "mill:600:500:3"
    sp$ = " ; "
  elseif emKnob = 0 and cpKnob = 1 and techOk = 1 and smithDone = 1 and stablesCount > 0 and millCount = 0 and (hallsDone >= 3 or worldTick >= 24 * 600) and builder <> 0 then
    w$ = w$ + sp$ + "mill:600:500:3"
    sp$ = " ; "
  end if
  if cpKnob = 1 and millDone = 1 and smithDone = 1 and myCat < cpWant and bIdle > 0 and foodUsed < foodCap then
    w$ = w$ + sp$ + "catapult:900:200:4"
    sp$ = " ; "
  end if
  if rWantG > 0 then
    w$ = w$ + sp$ + "research:" + str$(rWantG) + ":0:3"
    sp$ = " ; "
  end if
  if hIdle > 0 and peons < peonTarget and scrOn = 0 and foodUsed < foodCap then
    w$ = w$ + sp$ + "peon:400:0:4"
    sp$ = " ; "
  end if
  if bIdle > 0 and foodUsed < foodCap and scrOn = 0 then
    if smithDone = 1 and stablesDone = 1 then
      w$ = w$ + sp$ + "knight:850:0:5"
      sp$ = " ; "
    else
      w$ = w$ + sp$ + "soldier:400:0:5"
      sp$ = " ; "
    end if
  end if
  print "N want " + str$(worldTick \ 24) + " g" + str$(gold) + " w" + str$(wood) + " | " + w$
end if

' ---- 9. army: one owner decides the point; the group moves and fights as one ----
' 403 work budget (wkKnob): the join scan (up to 58k) runs at mod 24 = 6, off the mod-12 army block
if jnKnob >= 1 and launched = 0 and worldTick mod 24 = 6 and wkKnob = 1 then
  jnW = 0
  ' then marched to its own lane target p5, 55 tiles off): jnKnob 2 = with fresh allied field mail (S/E/H/M within
  ' 10 s, target within 130 of my hold), the join counts allied field units by the HEAVIEST mailer's target instead
  ' of mine, and a join launch marches to that target (bf 2700/2701; 0 = none). Log 'join' 'to mailed'.
  bf(2700) = tgX
  bf(2701) = tgY
  bf(2702) = 0
  if jnKnob = 2 and mzKnob = 1 then
    jq = 0
    jd1 = 0
    while jq < 8
      if bf(2048 + jq) > 0 and worldTick - bf(2048 + jq) <= 24 * 10 and bf(2048 + 8 + jq) >= 1 then
        if bf(2048 + 32 + jq) > jd1 and distance(holdX, holdY, bf(2048 + 16 + jq), bf(2048 + 24 + jq)) <= 130 then
          jd1 = bf(2048 + 32 + jq)
          bf(2700) = bf(2048 + 16 + jq)
          bf(2701) = bf(2048 + 24 + jq)
          bf(2702) = 1
        end if
      end if
      jq = jq + 1
    wend
  end if
  jd2 = distance(holdX, holdY, bf(2700), bf(2701))
  if worldTick < 24 * pkT and jnEarly = 0 then
    jd2 = 0
  end if
  if jd2 > jnR then
    jd2 = jnR
  end if
  jj = 0
  while jj < nAl
    if distance(aLx(jj), aLy(jj), bf(2700), bf(2701)) < jd2 then
      jd1 = 9999
      jq = 0
      while jq < alHall and jq < 16 and jd1 >= 25
        jd1 = distance(aLx(jj), aLy(jj), alHx(jq), alHy(jq))
        jq = jq + 1
      wend
      jq = 0
      while jq < nH and jd1 >= 25
        jd1 = distance(aLx(jj), aLy(jj), ownHx(jq), ownHy(jq))
        jq = jq + 1
      wend
      if jd1 >= 25 then
        jnW = jnW + aLw(jj)
      end if
    end if
    jj = jj + 1
  wend
end if

if worldTick mod 12 = 0 then
  ' hold point by plan (changes at most every 45 s, with a note)
  oHx = holdX
  oHy = holdY
  ' c6 (STRATEGY v2.2 Principle 0, critique #1): from the 2nd Hall's slot on, the hold point is in front of my MOST
  ' FORWARD Hall (or the chosen site, before it is placed), 6 tiles toward the enemy; only a computed home defence
  ' ("defend") pulls it back
  fwX = -1
  fwY = -1
  ' c6 r2 (STRATEGY v2.2.5 opening screen): the first Soldiers already stand in front of the planned forward site
  if worldTick >= 24 * 60 then
    bd = distance(homeX + 2, homeY + 1, enemyHomeX + 2, enemyHomeY + 1) - 8
    h = 0
    while h < nH
      dd = distance(ownHx(h), ownHy(h), enemyHomeX + 2, enemyHomeY + 1)
      if dd < bd then
        bd = dd
        fwX = ownHx(h)
        fwY = ownHy(h)
      end if
      h = h + 1
    wend
    if fwX < 0 and hallsDone < 2 and mineB <> 0 then
      fwX = mbX
      fwY = mbY
    end if
  end if
  if bbKnob = 1 and bbOn = 0 then
    call bubbleMap()
  end if
  bbUse = 0
  if fwX >= 0 and bbOn = 1 then
    if distance(fwX, fwY, bbOx, bbOy) <= 14 then
      bbUse = 1
    end if
  end if
  if fwX >= 0 then
    dd = distance(fwX, fwY, enemyHomeX + 2, enemyHomeY + 1)
    if dd < 1 then
      dd = 1
    end if
    fhX = fwX + (6 * (enemyHomeX + 2 - fwX)) \ dd
    fhY = fwY + (6 * (enemyHomeY + 1 - fwY)) \ dd
    ' todo 374: the forward Hall is in my bubble -> hold at the bubble's centre exit (mouth), facing the centre; no lean
    if bbUse = 1 then
      fhX = bbHx
      fhY = bbHy
    end if
    fbX = fhX
    fbY = fhY
    lnOn = 0
    if bbUse = 0 and leanD > 0 and alHall > 0 and worldTick >= 24 * leanT0 and worldTick < 24 * leanT1 then
      lnx = 0
      lny = 0
      jj = 0
      while jj < alHall and jj < 16
        lnx = lnx + alHx(jj)
        lny = lny + alHy(jj)
        jj = jj + 1
      wend
      lnx = lnx \ jj
      lny = lny \ jj
      lnd = distance(fhX, fhY, lnx, lny)
      if lnd > 20 then
        dd = leanD
        if dd > lnd \ 2 then
          dd = lnd \ 2
        end if
        lnvx = (dd * (lnx - fhX)) \ lnd
        lnvy = (dd * (lny - fhY)) \ lnd
        ' todo 374 (James 07:0x): the lean only slides sideways along the front, never backward: drop its
        ' component along the line to the enemy home
        lnex = enemyHomeX + 2 - fhX
        lney = enemyHomeY + 1 - fhY
        lnee = lnex * lnex + lney * lney
        if lnee > 0 then
          lnk = ((lnvx * lnex + lnvy * lney) * 100) \ lnee
          lnvx = lnvx - (lnk * lnex) \ 100
          lnvy = lnvy - (lnk * lney) \ 100
        end if
        fhX = fhX + lnvx
        fhY = fhY + lnvy
        lnOn = 1
      end if
    end if
    ' todo 371 (James 06:2x, seed 2026 2v2: armies piled in the forest between the allied lanes): the straight-line
    ' hold (and its lean toward allied Halls) often lands in trees. Snap it to the nearest tile with a fully open
    ' 5x5 around it; if the leaned point has none within 4, halve the lean, then drop it (snap within 10).
    ' Cached on the raw point, so the search runs only when the hold target changes.
    if osKnob = 1 then
      fhK = fhX * 1000 + fhY
      if fhK <> fhcK then
        fhcK = fhK
        call openSpot(fhX, fhY, 4)
        if osOk = 0 and lnOn = 1 then
          call openSpot((fhX + fbX) \ 2, (fhY + fbY) \ 2, 4)
        end if
        if osOk = 0 then
          call openSpot(fbX, fbY, 10)
        end if
        fhcX = osX
        fhcY = osY
        if osX <> fhX or osY <> fhY then
          call note("holdSnap", "raw " + str$(fhX) + "," + str$(fhY) + " -> open " + str$(osX) + "," + str$(osY) + " clear " + str$(osB), "")
        end if
      end if
      fhX = fhcX
      fhY = fhcY
    end if
  end if
  ' c6 r2b: the forward hold is left only when fightOdds there (whole army + allies vs foes within 20) < 0.8, and
  ' re-taken at >= 1.0 (hysteresis); a threat elsewhere is answered by the defence job, not by moving the hold
  if fwX >= 0 then
    call fightOdds(fhX, fhY, 20, armyW)
    if mdKnob = 1 then
      call nearAW(fhX, fhY, 45)
      if aw > oddA then
        oddA = aw
        fo = ((armyW + aw + oddI) * 100) \ (oddE + 1)
      end if
    end if
    if fwdOk = 1 and fo < 80 and oddE >= 300 then
      fwdOk = 0
      lostT = worldTick
      call note("hold", "forward hold lost: odds " + str$(fo) + " ours w" + str$(armyW) + " allies w" + str$(oddA) + " training w" + str$(oddI) + " foes w" + str$(oddE), "")
    elseif fwdOk = 0 and fo >= 100 + hrK * distance(fhX, fhY, holdX, holdY) and nlKnob = 1 then
      ' todo 378 switch cost (no lock): going forward again costs the walk (hrK % odds a tile), so it is taken
      ' only when the odds there beat even by more than that
      fwdOk = 1
      call note("switch", "back -> forward hold gain odds " + str$(fo) + " cost " + str$(100 + hrK * distance(fhX, fhY, holdX, holdY)), "")
    elseif fwdOk = 0 and fo >= 100 and nlKnob = 0 then
      fwdOk = 1
    end if
  end if
  ' todo 374: from the bubble mouth, fall back ONE step: to the bubble centre (the forward Hall) when the fight there
  ' is not computed lost, else to the home exit
  bbBack = 0
  if fwX >= 0 and fwdOk = 0 and bbUse = 1 then
    call fightOdds(bbOx, bbOy, 20, armyW)
    if nlKnob = 0 then
      if fo >= 80 then
        bbBack = 1
      end if
    else
      ' todo 378: the same switch cost as the forward hold: leave the bubble centre when its fight is computed lost
      ' (< 0.8); come back to it from the home exit only when the odds beat even by more than the walk
      if bbBk = 1 and fo < 80 then
        bbBk = 0
      elseif bbBk = 0 and fo >= 100 + hrK * distance(bbOx, bbOy, holdX, holdY) then
        bbBk = 1
        call note("switch", "home exit -> bubble centre gain odds " + str$(fo) + " cost " + str$(100 + hrK * distance(bbOx, bbOy, holdX, holdY)), "")
      end if
      bbBack = bbBk
    end if
  else
    bbBk = 1
  end if
  if fwX >= 0 and fwdOk = 1 then
    holdX = fhX
    holdY = fhY
  elseif bbBack = 1 then
    call openSpot(bbOx, bbOy, 6)
    holdX = osX
    holdY = osY
  elseif plan$ = "behind" then
    holdX = g0x
    holdY = g0y
  elseif plan$ = "ahead" and worldTick >= 24 * 600 then
    holdX = lwHx
    holdY = lwHy
  else
    holdX = lwDx
    holdY = lwDy
  end if
  if holdX <> oHx or holdY <> oHy then
    ' todo 374: the 45-s lock no longer delays a move FORWARD (seed 2026: the middle seat's hold sat 16 tiles back
    ' from 245 to 275 s while macromackie's six razed its Hall site)
    hfwd = 0
    if worldTick - lostT >= 24 * 45 and distance(holdX, holdY, enemyHomeX + 2, enemyHomeY + 1) + 3 <= distance(oHx, oHy, enemyHomeX + 2, enemyHomeY + 1) then
      hfwd = 1
    end if
    ' todo 378 (James 07:4x: no time locks): nlKnob 1 recomputes the hold every decision; a move costs walking, so a
    ' shift under hmCost tiles is not taken (the inputs are smoothed by the belief state instead of locked)
    hmv = distance(holdX, holdY, oHx, oHy)
    if nlKnob = 1 and hmv < hmCost and holdT > 0 then
      holdX = oHx
      holdY = oHy
    elseif nlKnob = 0 and worldTick - holdT < 24 * 45 and holdT > 0 and hfwd = 0 then
      holdX = oHx
      holdY = oHy
    else
      holdT = worldTick
      call note("hold", "move hold " + str$(oHx) + "," + str$(oHy) + " -> " + str$(holdX) + "," + str$(holdY) + " cost " + str$(hmv) + " fwdOk " + str$(fwdOk) + " plan " + plan$ + " ratio " + str$(ratio) + " ours w" + str$(armyW) + " foe est w" + str$(estFoe), "")
    end if
  end if
  ' c2: the attack group is the units tagged at launch (atk = nLaunch); everyone else gathers at the hold point.
  ' hW = weight gathered within 10 of the hold point; gW / gcx,gcy = the attack group's weight and centre
  sx = 0
  sy = 0
  sn = 0
  gW = 0
  gCn = 0
  gCsx = 0
  gCsy = 0
  hW = 0
  hN = 0
  aN = 0
  sfW = 0
  bf(2765) = 0
  bf(2766) = 0
  fdN = 0
  i = 0
  while i < ownUnits + ownBuildings and i < obsCount
    if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and obsId(i) <> watchId and obsId(i) <> scoutId then
      if helpOn = 0 or hpDet = 0 or hlp(obsId(i) mod 4096) <> helpId then
        aN = aN + 1
      end if
      if launched = 1 and atk(obsId(i) mod 4096) = nLaunch then
        sx = sx + obsX(i)
        sy = sy + obsY(i)
        sn = sn + 1
        gW = gW + uw(obsSub(i) mod 10)
        if obsSub(i) = CatapultKind then
          gCn = gCn + 1
          gCsx = gCsx + obsX(i)
          gCsy = gCsy + obsY(i)
        end if
      elseif launched = 1 and atk(obsId(i) mod 4096) = 0 - nLaunch then
        sfW = sfW + uw(obsSub(i) mod 10)
        bf(2765) = bf(2765) + obsX(i) * uw(obsSub(i) mod 10)
        bf(2766) = bf(2766) + obsY(i) * uw(obsSub(i) mod 10)
        fdN = fdN + 1
      elseif distance(obsX(i), obsY(i), holdX, holdY) > 40 then
        fdN = fdN + 1
      elseif distance(obsX(i), obsY(i), holdX, holdY) <= 10 and (helpOn = 0 or hlp(obsId(i) mod 4096) <> helpId) and (launched = 0 or atk(obsId(i) mod 4096) <> 0 - nLaunch) then
        hW = hW + uw(obsSub(i) mod 10)
        hN = hN + 1
      end if
    end if
    i = i + 1
  wend
  if sn > 0 then
    gcx = sx \ sn
    gcy = sy \ sn
  else
    gcx = holdX
    gcy = holdY
  end if
  ' objective: the lane foe's nearest known building to our hold point, else its home
  tgX = enemyHomeX + 2
  tgY = enemyHomeY + 1
  bd = 9999
  j = 0
  while j < nXb
    dd = distance(xbX(j), xbY(j), holdX, holdY)
    if dd < bd then
      bd = dd
      tgX = xbX(j)
      tgY = xbY(j)
    end if
    j = j + 1
  wend
  if nXb = 0 and ehT(foe) > 0 then
    tgX = ehX(foe)
    tgY = ehY(foe)
  elseif nXb = 0 and dtKnob = 1 and bf(216 + foe) = 1 then
    ' 386: the lane foe's start is empty and no Hall of it is known: its nearest remembered building, else the
    ' nearest known Hall of any enemy, else the nearest remembered building of any enemy
    bd = 9999
    j = 0
    while j < 32
      if bf(234 + j * 4) = foe + 1 then
        dd = distance(bf(232 + j * 4), bf(233 + j * 4), holdX, holdY)
        if dd < bd then
          bd = dd
          tgX = bf(232 + j * 4)
          tgY = bf(233 + j * 4)
        end if
      end if
      j = j + 1
    wend
    if bd = 9999 then
      j = 0
      while j < 32
        if bf(234 + j * 4) > 0 then
          dd = distance(bf(232 + j * 4), bf(233 + j * 4), holdX, holdY) + 40
          if dd < bd then
            bd = dd
            tgX = bf(232 + j * 4)
            tgY = bf(233 + j * 4)
          end if
        end if
        j = j + 1
      wend
    end if
    j = 0
    while j < 8
      if j <> selfPlayer and ehT(j) > 0 then
        if relation(j) = 2 then
          dd = distance(ehX(j), ehY(j), holdX, holdY)
          if dd < bd then
            bd = dd
            tgX = ehX(j)
            tgY = ehY(j)
          end if
        end if
      end if
      j = j + 1
    wend
  end if
  ' defence with odds: our army + allies near the threat vs the threat; an outlying building we cannot hold is
  ' given up and the army holds at home (hosted c1: 60 units lost defending an expansion against a 3-player push)
  defGo = 0
  if thrW > 0 then
    ' c6 r2b: EVERY Hall is defended at fightOdds >= 0.8 counting the whole army (it can arrive) + allies there;
    ' the last Hall is always defended (the fallback below picks where)
    call fightOdds(thrX, thrY, 16, armyW)
    if nH <= 1 then
      defGo = 1
    elseif fo >= 80 then
      defGo = 1
    elseif worldTick - giveT > 24 * 30 then
      giveT = worldTick
      call note("giveUp", "building at " + str$(thrX) + "," + str$(thrY) + " threat w" + str$(thrW) + " ours w" + str$(armyW) + " allies w" + str$(aw) + " -> give it up, hold forward", "")
    end if
  end if
  ' c5 fallback (c4 review Q5: 75fd7ce1 saw 16 Knights, met them in the open at home, lost 44 for 4): a home
  ' threat that outweighs us + allies there by 1.3x is met at the Hall line (g0), not walked into
  fallB = 0
  if defGo = 1 and thrW > 0 then
    call nearOW(thrX, thrY, 30)
    call nearAW(thrX, thrY, 16)
    if (ow + aw) * 130 < thrW * 100 and (fwKnob = 0 or (armyW + aw) * 130 < thrW * 100) then
      fallB = 1
      if worldTick - fallT > 24 * 30 then
        fallT = worldTick
        call note("fallback", "threat w" + str$(thrW) + " at " + str$(thrX) + "," + str$(thrY) + " vs ours w" + str$(ow) + " + allies w" + str$(aw) + " -> fight at the Hall line " + str$(g0x) + "," + str$(g0y), "")
      end if
    end if
  end if
  ' c6 357 r3 defence gather (103fe16b 10:51: 29 units reached our threatened Hall as 5/8/10/16 and lost ~15 to a
  ' weaker 28): while what is already at the Hall (ours within 10 + allies within 16) is outweighed, the rest
  ' gathers at a stage 14 short of the Hall on the hold side and enters together once stage + Hall >= the threat,
  ' or after 20 s (the Hall cannot wait long). Units already in the fight stay in it.
  dgOn = 0
  if defGo = 1 and fallB = 0 and thrW >= 200 and dgKnob = 1 then
    dgD = distance(holdX, holdY, thrX, thrY)
    if dgD > 20 then
      call nearOW(thrX, thrY, 10)
      dgE = ow
      call nearAW(thrX, thrY, 16)
      dgE = dgE + aw
      if dgE * 100 < thrW * 100 then
        if dgT = 0 then
          dgT = worldTick
        end if
        dgX = thrX + ((holdX - thrX) * 14) \ dgD
        dgY = thrY + ((holdY - thrY) * 14) \ dgD
        if osKnob = 1 then
          if dgX * 1000 + dgY <> dgcK then
            dgcK = dgX * 1000 + dgY
            call openSpot(dgX, dgY, 6)
            dgcX = osX
            dgcY = osY
          end if
          dgX = dgcX
          dgY = dgcY
        end if
        call nearOW(dgX, dgY, 8)
        dgW = ow
        if (dgW + dgE) * 100 < thrW * 100 and worldTick - dgT < 24 * 20 then
          dgOn = 1
          if worldTick - dgK > 24 * 15 then
            dgK = worldTick
            call note("defGather", "stage " + str$(dgX) + "," + str$(dgY) + " w" + str$(dgW) + " + at Hall w" + str$(dgE) + " vs threat w" + str$(thrW) + " at " + str$(thrX) + "," + str$(thrY), "")
          end if
        end if
      else
        dgT = 0
      end if
    end if
  else
    dgT = 0
  end if
  ' c5 ally help (c3+c4 review Q1: 7 of 53 joins arrived; the old order lasted 20 s and was re-checked against the
  ' group still at the hold point, so it lapsed half way). Now a state: the main is tagged and marches to the ally's
  ' fight, re-ordered every decision, until it arrives and the fight is over, or turns back with a reason.
  ' Start: local odds at the fight (main + allies there vs foes there) >= 1.1 and nothing SEEN that can reach home
  ' outweighs what stays (imperfect info: watch post + team vision). L7: an ally's base under attack is such a fight.
  helpGo = 0
  if helpOn = 1 then
    if worldTick mod 48 = 0 then
      s0 = alliedCombatTarget(hpX, hpY)
      if s0 <> 0 then
        si = obsIndexOf(s0)
        if si >= 0 then
          if distance(obsX(si), obsY(si), hpX, hpY) <= 20 then
            hpX = obsX(si)
            hpY = obsY(si)
          end if
        end if
      end if
    end if
    hk = 0
    hpw = 0
    sx = 0
    sy = 0
    i = 0
    while i < ownUnits + ownBuildings and i < obsCount
      if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind then
        if hlp(obsId(i) mod 4096) = helpId then
          hk = hk + 1
          hpw = hpw + uw(obsSub(i) mod 10)
          sx = sx + obsX(i)
          sy = sy + obsY(i)
        end if
      end if
      i = i + 1
    wend
    why$ = ""
    if hk = 0 then
      why$ = "group lost"
    else
      hcx = sx \ hk
      hcy = sy \ hk
      stW = 0
      if thrW > 0 then
        call nearOW(thrX, thrY, 30)
        stW = ow
      end if
      ' c6 r2c(3) L8 team convergence (local 3v3 vs beliy 0-4: helpers arrived one at a time, each outweighed, and
      ' turned home). Weigh the WHOLE fight: foes within 16 of it (or 12 of us), allies within 20 of it (or 12 of us).
      ' Outweighed before contact -> stage 18 short and wait for allies (45 s); engage when we + allies >= foes.
      call nearEW(hcx, hcy, 12)
      ngw = nw
      hfe = nw
      if ekKnob = 1 and hpArr = 1 and ngw > hfeMx then
        hfeMx = ngw
      end if
      call nearEW(hpX, hpY, 16)
      if nw > hfe then
        hfe = nw
      end if
      call nearAW(hcx, hcy, 12)
      hfa = aw
      call nearAW(hpX, hpY, 28)
      if aw > hfa then
        hfa = aw
      end if
      if hpStg = 1 then
        call nearAW(spX, spY, 14)
        if aw > hfa then
          hfa = aw
        end if
      end if
      hfc = hfa
      if haKnob = 1 then
        call nearAW(hcx, hcy, 20)
        if aw > hfc then
          hfc = aw
        end if
      end if
      hfb = hfa
      if hpArr = 0 then
        call nearAW(hpX, hpY, 50)
        if aw > hfb then
          hfb = aw
        end if
      end if
      hDist = distance(hcx, hcy, hpX, hpY)
      if hpArr = 0 and hDist <= 12 then
        hpArr = 1
        hpArrT = worldTick
        hpZt = 0
        call note("allyHelp", "arrived at " + str$(hpX) + "," + str$(hpY) + " n" + str$(hk) + " w" + str$(hpw) + " foe w" + str$(hfe) + " allies w" + str$(hfa) + " after " + str$((worldTick - hpT0) \ 24) + " s", "")
      end if
      if hpArr = 0 and hpStg = 0 and hDist <= 26 and (hpw + hfa) * 100 < hfe * 100 then
        hpStg = 1
        hpWt = worldTick
        spX = hcx
        spY = hcy
        if hDist > 18 then
          spX = hpX + ((hcx - hpX) * 18) \ hDist
          spY = hpY + ((hcy - hpY) * 18) \ hDist
        end if
        ' 357 pt3 arrive together: stage at the allied Hall nearest the fight (8-30 from it) so every helper meets there
        stbd = 999
        stj = 0
        while stj < alHall and stj < 16
          if distance(alHx(stj), alHy(stj), hpX, hpY) >= 8 and distance(alHx(stj), alHy(stj), hpX, hpY) <= 30 and distance(alHx(stj), alHy(stj), hpX, hpY) < stbd then
            stbd = distance(alHx(stj), alHy(stj), hpX, hpY)
            spX = alHx(stj)
            spY = alHy(stj)
          end if
          stj = stj + 1
        wend
        call note("allyHelp", "stage at " + str$(spX) + "," + str$(spY) + " n" + str$(hk) + " w" + str$(hpw) + " foe w" + str$(hfe) + " allies w" + str$(hfa) + ": wait for allies", "")
      end if
      if hpStg = 1 and (hpw + hfa) * 100 >= hfe * 100 then
        hpStg = 2
        hpArrT = worldTick
        hpZt = 0
        call note("allyHelp", "engage from stage after " + str$((worldTick - hpWt) \ 24) + " s: w" + str$(hpw) + " + allies w" + str$(hfa) + " vs foe w" + str$(hfe), "")
      end if
      if esKnob = 1 and hpDet = 1 and launched = 0 and thrW < 300 and (hpw + hfa) * 100 < hfe * 120 then
        esN = 0
        esW = 0
        i = 0
        while i < ownUnits + ownBuildings and i < obsCount
          if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and obsId(i) <> watchId and obsId(i) <> scoutId then
            if hlp(obsId(i) mod 4096) <> helpId and distance(obsX(i), obsY(i), holdX, holdY) <= 30 then
              hlp(obsId(i) mod 4096) = helpId
              esN = esN + 1
              esW = esW + uw(obsSub(i) mod 10)
            end if
          end if
          i = i + 1
        wend
        hpDet = 0
        if esN > 0 then
          hpw = hpw + esW
          hk = hk + esN
          call note("allyHelp", "escalate: foe w" + str$(hfe) + " outgrew the detachment w" + str$(hpw - esW) + " + allies w" + str$(hfa) + "; main n" + str$(esN) + " w" + str$(esW) + " joins", "")
        end if
      end if
      if hfe * 100 > (hpw + hfb) * 250 then
        why$ = "hopeless w" + str$(hfe) + " vs ours w" + str$(hpw) + " + allies w" + str$(hfb)
      elseif hpStg = 1 and worldTick - hpWt > 24 * 45 then
        why$ = "staged 45 s, no allies: foe w" + str$(hfe) + " vs ours w" + str$(hpw) + " + allies w" + str$(hfa)
      elseif haKnob = 0 and (hpArr = 1 or hpStg = 2) and hfe * 100 > (hpw + hfa) * 130 then
        why$ = "outweighed w" + str$(hfe) + " vs ours w" + str$(hpw) + " + allies w" + str$(hfa)
      elseif haKnob = 1 and (hpArr = 1 or hpStg = 2) and hfe * 100 > (hpw + hfa) * haOut and worldTick - hpArrT > 24 * haGr and hfe * 100 > (hpw + hfc) * haOut then
        why$ = "outweighed w" + str$(hfe) + " vs ours w" + str$(hpw) + " + allies w" + str$(hfc)
      elseif thrW >= 300 and thrW * 100 > stW * 120 and (haKnob = 0 or distance(thrX, thrY, hpX, hpY) > 30) then
        why$ = "Hall threat w" + str$(thrW) + " at " + str$(thrX) + "," + str$(thrY)
      elseif hpArr = 1 and ngw = 0 then
        ' v12 (v2247a V1: ghosts aged 40+ s kept a help open 3 min): the fight is over on SEEN units
        noGh = gdKnob
        call nearEW(hpX, hpY, 14)
        noGh = 0
        if nw > 0 then
          hpZt = 0
        end if
        if nw = 0 and hpEta = 1 and etAw > 0 and distance(etAx, etAy, hpX, hpY) <= 20 and worldTick - hpT0 < 24 * 90 then
          ' todo 377: came ahead of the attackers; wait at the allied Hall while they are still on their way
          why$ = ""
        elseif nw = 0 and foKnob = 1 and (hpZt = 0 or worldTick - hpZt < 24 * 15) then
          ' 409: the foe may only have stepped out of sight: wait 15 s before calling the fight over
          if hpZt = 0 then
            hpZt = worldTick
          end if
          why$ = ""
        elseif nw = 0 then
          ' 357 pt2: the target is the attacking group; follow it while it is still fighting on allied ground
          why$ = "fight over"
          s0 = alliedCombatTarget(hpX, hpY)
          if s0 <> 0 then
            si = obsIndexOf(s0)
            if si >= 0 then
              if distance(obsX(si), obsY(si), hpX, hpY) <= 30 then
                hpX = obsX(si)
                hpY = obsY(si)
                hpArr = 0
                why$ = ""
                call note("allyHelp", "follow attackers to " + str$(hpX) + "," + str$(hpY), "")
              end if
            end if
          end if
        end if
      elseif hpArr = 0 and worldTick - hpT0 > 24 * 240 then
        why$ = "time"
      end if
    end if
    if why$ <> "" then
      if ekKnob = 1 and why$ = "fight over" and hfeMx > 0 then
        call ekSpend(hfeMx, "ally help won at " + str$(hpX) + "," + str$(hpY))
      end if
      hfeMx = 0
      if gdKnob = 1 and why$ = "fight over" then
        prT = worldTick
        pwT = worldTick
        prX = hpX
        prY = hpY
        prK$ = "ally help won"
      end if
      helpOn = 0
      hpDet = 0
      helpId = helpId + 1
      call note("allyHelp", "back to hold: " + why$ + " (arrived " + str$(hpArr) + ")", "")
    else
      helpGo = 1
    end if
  end if
  if helpOn = 0 and launched = 0 and huntOn = 0 and thrW < 200 and worldTick mod 48 = 0 and aN >= 5 then
    s0 = alliedCombatTarget(homeX + 2, homeY + 1)
    hpEtaN = 0
    si = -1
    if s0 <> 0 then
      si = obsIndexOf(s0)
    elseif etKnob = 1 and etAw > 0 then
      ' todo 377: no allied fight yet, but a tracked group is on its way to an allied Hall: go before it arrives
      hpEtaN = 1
    end if
    if si >= 0 or hpEtaN = 1 then
      if hpEtaN = 1 then
        hfx = etAx
        hfy = etAy
      else
        hfx = obsX(si)
        hfy = obsY(si)
      end if
      if 1 = 1 then
        ' the ally's fight must be on allied/own territory (within 30 of any allied or own Hall), in reach of our hold
        call terrD(hfx, hfy)
        alhd = tdist
        jj = 0
        while jj < alHall and jj < 16
          if distance(alHx(jj), alHy(jj), hfx, hfy) < alhd then
            alhd = distance(alHx(jj), alHy(jj), hfx, hfy)
          end if
          jj = jj + 1
        wend
        if distance(hfx, hfy, holdX, holdY) <= 110 and alhd <= 30 then
          ' c6 r2c(3): the free army = every unit within 30 of the hold point (not only the 10 gathered there)
          hFree = 0
          i = 0
          while i < ownUnits + ownBuildings and i < obsCount
            if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and obsId(i) <> watchId and obsId(i) <> scoutId then
              if distance(obsX(i), obsY(i), holdX, holdY) <= 30 then
                hFree = hFree + uw(obsSub(i) mod 10)
              end if
            end if
            i = i + 1
          wend
          call nearEW(hfx, hfy, 20)
          hfw = nw
          if hpEtaN = 1 and etAw > hfw then
            hfw = etAw
          end if
          if mdKnob = 1 then
            mdW = 0
            gj = 0
            while gj < nG
              if distance(grX(gj), grY(gj), hfx, hfy) <= 40 then
                mdW = mdW + grW(gj)
              end if
              gj = gj + 1
            wend
            if mdW > hfw then
              hfw = mdW
            end if
          end if
          ' 357 pt1: count arrivals = every allied army within 50 of the fight (the other helper too)
          call nearAW(hfx, hfy, 50)
          ' what else is seen in reach of home (groups within 45 of home, not the ones at the ally's fight)
          oth = 0
          gj = 0
          while gj < nG
            call terrD(grX(gj), grY(gj))
            if tdist <= 45 and distance(grX(gj), grY(gj), hfx, hfy) > 20 then
              oth = oth + grW(gj)
            end if
            gj = gj + 1
          wend
          ' 357 pt1 bug: homeW - hFree went negative when the hold is forward (hFree not near home), so oth=0 still blocked help
          hRem = homeW - hFree
          if hRem < 0 then
            hRem = 0
          end if
          if hfw > 0 and hfw >= hMin and aw * 100 < hfw * hAlly and hFree >= 500 and (hFree + aw) * 100 >= hfw * 80 and oth * 100 <= hRem * 120 + 30000 then
            helpOn = 1
            hfeMx = 0
            hpZt = 0
            helpId = helpId + 1
            hpEta = hpEtaN
            hpX = hfx
            hpY = hfy
            hpT0 = worldTick
            hpArr = 0
            hpStg = 0
            hpDet = 0
            hdNeed = (hfw * 160) \ 100 - aw
            if hdNeed < 400 then
              hdNeed = 400
            end if
            if hdNeed * 100 <= hFree * hDetF and (mdKnob = 0 or worldTick >= 24 * mdT) then
              hpDet = 1
            else
              hdNeed = 1000000
            end if
            hdSent = 0
            hk = 0
            i = 0
            while i < ownUnits + ownBuildings and i < obsCount and hdSent < hdNeed
              if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and obsId(i) <> watchId and obsId(i) <> scoutId then
                if distance(obsX(i), obsY(i), holdX, holdY) <= 30 then
                  hlp(obsId(i) mod 4096) = helpId
                  hk = hk + 1
                  hdSent = hdSent + uw(obsSub(i) mod 10)
                end if
              end if
              i = i + 1
            wend
            helpGo = 1
            if hpDet = 1 then
              call note("allyHelp", "detachment n" + str$(hk) + " w" + str$(hdSent) + " of free w" + str$(hFree) + " (need " + str$(hdNeed) + "); the main stays", "")
            end if
            if hpEta = 1 then
              call note("allyHelp", "eta: track w" + str$(etAw) + " reaches the allied Hall " + str$(etAx) + "," + str$(etAy) + " in " + str$(etAt) + " s", "")
            end if
            call note("allyHelp", "go n" + str$(hk) + " w" + str$(hFree) + " to " + str$(hfx) + "," + str$(hfy) + " (" + str$(distance(hfx, hfy, homeX + 2, homeY + 1)) + " from home) foe w" + str$(hfw) + " allies w" + str$(aw) + " other seen near home w" + str$(oth), "")
          end if
        end if
      end if
    end if
  end if
  ' c3 detachment (James 21:3x): a seen enemy group within 35 of home that a part of the hold group beats 1.6:1
  ' locally (that group + any foe within 12 of it) gets a detachment of just enough units; the rest holds the point
  ' if it still beats what else can reach home. Ends when the target is gone, after 45 s, or outweighed: merge back.
  if huntOn = 1 then
    huntGo = 0
    call nearEW(huX, huY, 14)
    hk = 0
    huw = 0
    i = 0
    while i < ownUnits + ownBuildings and i < obsCount
      if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind then
        if hnt(obsId(i) mod 4096) = huntId then
          hk = hk + 1
          huw = huw + uw(obsSub(i) mod 10)
          hcx = obsX(i)
          hcy = obsY(i)
        end if
      end if
      i = i + 1
    wend
    if hk > 0 then
      call nearEW(hcx, hcy, 10)
      call nearAW(hcx, hcy, 10)
    end if
    why$ = ""
    if hk = 0 then
      why$ = "detachment lost"
    elseif worldTick - huT > 24 * 45 then
      why$ = "time"
    elseif nw = 0 and distance(hcx, hcy, huX, huY) <= 4 then
      why$ = "target gone"
    elseif nw * 100 > (huw + aw) * 110 then
      why$ = "outweighed w" + str$(nw) + " vs " + str$(huw)
    end if
    if why$ <> "" then
      huntOn = 0
      huntId = huntId + 1
      call note("merge", "detachment (" + str$(hk) + ") back to hold " + str$(holdX) + "," + str$(holdY) + " because " + why$, "")
    end if
  end if
  huR = 35
  if alHall = 0 then
    huR = 30
  end if
  if huntOn = 0 and helpOn = 0 and launched = 0 and thrW = 0 and worldTick mod 24 = 0 and hN >= 6 then
    gj = 0
    while gj < nG and huntOn = 0
      call terrD(grX(gj), grY(gj))
      dd = distance(grX(gj), grY(gj), holdX, holdY)
      if dd < tdist then
        tdist = dd
      end if
      if tdist <= huR then
        call nearEW(grX(gj), grY(gj), 12)
        call nearAW(grX(gj), grY(gj), 12)
        need = (nw * 160) \ 100 - aw
        if need < 300 then
          need = 300
        end if
        if hW >= need and (hW - need) * 100 + 20000 >= (reachW - nw) * 100 then
          huntOn = 1
          huntId = huntId + 1
          huT = worldTick
          huX = grX(gj)
          huY = grY(gj)
          sent = 0
          sk = 0
          i = 0
          while i < ownUnits + ownBuildings and i < obsCount and sent < need
            if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and obsId(i) <> watchId and obsId(i) <> scoutId then
              if distance(obsX(i), obsY(i), holdX, holdY) <= 10 then
                hnt(obsId(i) mod 4096) = huntId
                sent = sent + uw(obsSub(i) mod 10)
                sk = sk + 1
              end if
            end if
            i = i + 1
          wend
          call note("split", "hold " + str$(hN) + " -> detachment " + str$(sk) + " (w" + str$(sent) + ") to group w" + str$(grW(gj)) + " at " + str$(huX) + "," + str$(huY) + " (local foe w" + str$(nw) + ", allies w" + str$(aw) + "), " + str$(hN - sk) + " hold; reach w" + str$(reachW), "")
        end if
      end if
      gj = gj + 1
    wend
  end if
  ' launch on seen advantage with the GATHERED group, never a clock
  amin = attackMin
  if worldTick < 24 * 300 then
    amin = attackMin0
  end if
  gRatio = (hW * 100) \ (estLane + 100)
  ' c3: before 10 min only an exposed target (away from the foe's main) is worth a raid; from 10 min, a maxed army
  ' with gold piling up pushes at a lower ratio (the game is only won by taking Halls)
  exposed = 0
  if distance(tgX, tgY, enemyHomeX + 2, enemyHomeY + 1) > 15 then
    exposed = 1
  end if
  if worldTick < 24 * pkT and exposed = 0 then
    gRatio = 0
  end if
  if worldTick >= 24 * pkT and gRatio >= pkIn then
    gRatio = advIn
  end if
  if worldTick >= 24 * 600 and foodUsed >= 85 and gold >= 3000 and gRatio >= 110 then
    gRatio = advIn
  end if
  ' 386 step 2: join an allied attack under way (jnW, refreshed every second)
  ' work budget (profiled at up to 53k): scan only when my gathered weight could join (hW >= jnOwn)
  if jnKnob = 1 and launched = 0 and worldTick mod 24 = 0 and wkKnob = 0 then
    jnW = 0
    jd2 = distance(holdX, holdY, tgX, tgY)
    if worldTick < 24 * pkT and jnEarly = 0 then
      jd2 = 0
    end if
    if jd2 > jnR then
      jd2 = jnR
    end if
    jj = 0
    while jj < nAl
      if distance(aLx(jj), aLy(jj), tgX, tgY) < jd2 then
        jd1 = 9999
        jq = 0
        while jq < alHall and jq < 16 and jd1 >= 25
          jd1 = distance(aLx(jj), aLy(jj), alHx(jq), alHy(jq))
          jq = jq + 1
        wend
        jq = 0
        while jq < nH and jd1 >= 25
          jd1 = distance(aLx(jj), aLy(jj), ownHx(jq), ownHy(jq))
          jq = jq + 1
        wend
        if jd1 >= 25 then
          jnW = jnW + aLw(jj)
        end if
      end if
      jj = jj + 1
    wend
  end if
  jnGo = 0
  if jnKnob >= 1 and launched = 0 and jnW >= jnMin and hW >= jnOwn then
    jq = ((hW + jnW) * 100) \ ((estLane * jnFx) \ 100 + 100)
    if jq >= advIn then
      jnGo = 1
      if gRatio < advIn and worldTick - jnT >= 240 then
        jnT = worldTick
        call note("join", "allied field army w" + str$(jnW) + " toward " + str$(tgX) + "," + str$(tgY) + ": ratio with it " + str$(jq) + " (alone " + str$(gRatio) + ")", "")
      end if
      gRatio = advIn
    end if
  end if
  ' c5 (c4 review Q2: capped at 100 food with 14-36k gold, partial launches aborted, 4 of 5 draws winnable):
  ' capped from 8 min -> the whole main goes for the nearest enemy Hall; nothing more can be built anyway
  capGo = 0
  if worldTick >= 24 * 480 and foodUsed >= capFd and gold >= 2000 and hW >= 1500 then
    capGo = 1
    gRatio = advIn
  end if
  ' gather first: a launch takes the main only when >= 80% of the army is at the hold point
  gathOk = 0
  if hN * 100 >= aN * 80 then
    gathOk = 1
  end if
  ' launches now with what is at the hold
  ' v12 (v2247a V1/V3: 'wait gather 22 of 53' while the rest was helping 40+ tiles out; 49 vs 27 units waited 1-2 min):
  ' units in the field (40+ from the hold) are not missing; far ahead (ratio 2x the bar) needs no gather
  if gdKnob = 1 and gathOk = 0 and hN >= amin then
    if hN * 100 >= (aN - fdN) * 80 or gRatio >= advIn * 2 then
      gathOk = 1
    end if
  end if
  if ajKnob = 1 and gathOk = 0 and pwT > 0 and worldTick - pwT <= 24 * 90 and hN >= amin then
    ' AJ2: the lane foe was just beaten -> no gather wait
    gathOk = 1
  end if
  if gdKnob = 1 and jnGo = 1 and gathOk = 0 then
    gathOk = 1
    if (worldTick >= relaunchAt or jrKnob = 1) and worldTick - jnT2 >= 240 then
      jnT2 = worldTick
      call note("decide", "join now: hold n" + str$(hN) + " w" + str$(hW) + " of army " + str$(aN) + " + allied field army w" + str$(jnW) + ", no gather wait", "")
    end if
  end if
  ' c5 L6 (v58 599c9e0a: last of the team chased 78 tiles out, home razed by an unseen army): with no allied Hall
  ' left, launch only on a 2:1 margin over everything estimated, or when capped and the target is within 50 of home
  if alHall = 0 and worldTick >= 24 * 120 then
    if hW * 100 < (estFoe + 100) * 200 then
      if capGo = 0 or distance(tgX, tgY, holdX, holdY) > 50 then
        gRatio = 0
      end if
    end if
  end if
  if ekKnob = 1 then
    if thrW = 0 and dfMx > 0 then
      call ekSpend(dfMx, "home defence won")
      dfMx = 0
    end if
    if defGo = 1 and thrW >= 200 and thrW > dfMx and (htKnob = 0 or thrD >= 200) then
      dfMx = thrW
    end if
  end if
  ' v12 PRESS: a home defence ends won (the threat is gone, the army there stands) -> press from there
  if gdKnob = 1 then
    if thrW = 0 and dfWas = 1 then
      prT = worldTick
      pwT = worldTick
      prX = dfX
      prY = dfY
      prK$ = "defence won"
    end if
    dfWas = 0
    if defGo = 1 and thrW >= 200 and (htKnob = 0 or thrD >= 200) then
      dfWas = 1
      dfX = thrX
      dfY = thrY
    end if
  end if
  if gdKnob = 1 and launched = 0 and thrW = 0 and helpOn = 0 and prT > 0 and worldTick - prT <= 24 * prWin and worldTick >= 24 * 240 then
    call nearestEB(prX, prY)
    if zebD >= 9999 and tgX > 0 then
      ' no enemy building seen yet: the lane target (the enemy base the beaten group came from)
      zebX = tgX
      zebY = tgY
      zebD = distance(prX, prY, tgX, tgY)
    end if
    call nearOW(prX, prY, 20)
    prOw = ow
    prAl = 0
    prRx = prR
    if ajKnob = 1 then
      prRx = prR2
      jj = 0
      while jj < nAl
        if distance(aLx(jj), aLy(jj), prX, prY) <= 25 then
          prAl = prAl + aLw(jj)
        end if
        jj = jj + 1
      wend
      prAl = prAl + hW
    end if
    if zebD <= prRx and prOw + prAl >= 400 then
      if ptKnob = 1 then
        call tgtOdds(zebX, zebY, prOw + hW)
      else
        call fightOdds(zebX, zebY, 14, prOw + hW)
      end if
      if fo >= prOdds then
        launched = 1
        nLaunch = nLaunch + 1
        strikeP = -1
        lN = 0
        lW = 0
        i = 0
        while i < ownUnits + ownBuildings and i < obsCount
          if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and obsId(i) <> watchId and obsId(i) <> scoutId then
            if distance(obsX(i), obsY(i), prX, prY) <= 20 or distance(obsX(i), obsY(i), holdX, holdY) <= 10 then
              atk(obsId(i) mod 4096) = nLaunch
              lN = lN + 1
              lW = lW + uw(obsSub(i) mod 10)
            end if
          end if
          i = i + 1
        wend
        gW = lW
        gcx = prX
        gcy = prY
        teT = 0
        mgU = 0
        ptHt = 0
        ptAb = 0
        sn = lN
        gTx = zebX
        gTy = zebY
        gdT = worldTick
        mgT = 0
        call note("decide", "g" + str$(nLaunch) + " press after " + prK$ + " at " + str$(prX) + "," + str$(prY) + " -> " + str$(zebX) + "," + str$(zebY) + " (" + str$(zebD) + " away) n" + str$(lN) + " w" + str$(lW) + " foe there w" + str$(oddE) + " allies w" + str$(oddA) + " odds " + str$(fo), "")
        prT = 0
      elseif worldTick - prT >= 24 * prWin - 6 then
        call note("decide", "no press after " + prK$ + ": odds " + str$(fo) + " at " + str$(zebX) + "," + str$(zebY) + " (ours w" + str$(prOw) + " + hold w" + str$(hW) + " vs foe w" + str$(oddE) + ")", "")
        prT = 0
      end if
    else
      call note("decide", "no press after " + prK$ + ": nearest enemy building " + str$(zebX) + "," + str$(zebY) + " at " + str$(zebD) + " (max " + str$(prRx) + "), ours there w" + str$(prOw) + " + hold/allies w" + str$(prAl) + " (min 400)", "")
      prT = 0
    end if
  end if
  ' v12 (v2247a V1: home production idle at the hold for 3-4 min while the first army helped): with gdKnob the units at
  ' the hold may launch while a whole-army help is out (the helpers keep helping)
  hgOk = 0
  if helpGo = 0 or hpDet = 1 or gdKnob = 1 then
    hgOk = 1
  end if
  ' c3: strike an empty home: a player whose army is seen 45+ from its known Hall, and we get there 25 s before
  ' it can walk back; and nothing else in reach of our home outweighs what stays behind
  strikeO = -1
  if launched = 0 and thrW = 0 and hgOk = 1 and worldTick >= relaunchAt and hN >= amin and worldTick >= 24 * 240 then
    pp = 0
    while pp < 8 and strikeO < 0
      if pp <> selfPlayer and ehT(pp) > 0 and arT(pp) > 0 and worldTick - arT(pp) < 24 * 15 then
        if relation(pp) = 2 then
          rd = distance(arX(pp), arY(pp), ehX(pp), ehY(pp))
          td = distance(holdX, holdY, ehX(pp), ehY(pp))
          if rd >= 45 and td + 30 < rd and td <= 80 then
            if (homeW - hW) * 100 + 30000 >= (reachW - arW(pp)) * 100 then
              strikeO = pp
            end if
          end if
        end if
      end if
      pp = pp + 1
    wend
    if strikeO >= 0 then
      tgX = ehX(strikeO)
      tgY = ehY(strikeO)
      gRatio = advIn
      strikeP = strikeO
      call note("strike", "empty home p" + str$(strikeO) + " at " + str$(tgX) + "," + str$(tgY) + ": its army w" + str$(arW(strikeO)) + " at " + str$(arX(strikeO)) + "," + str$(arY(strikeO)) + " is " + str$(rd) + " from it, we are " + str$(td), "")
    end if
  end if
  if launched = 0 and thrW = 0 and hgOk = 1 and worldTick >= relaunchAt and hN >= amin and gRatio >= advIn and gathOk = 0 and worldTick mod 240 = 0 then
    call note("attack", "wait gather: " + str$(hN) + " of " + str$(aN) + " at the hold point", "")
  end if
  if launched = 0 and thrW = 0 and hgOk = 1 and (worldTick >= relaunchAt or (jrKnob = 1 and jnGo = 1)) and hN >= amin and gRatio >= advIn and gathOk = 1 then
    if strikeO < 0 then
      strikeP = -1
    end if
    if sbKnob = 1 and sbL = 1 and mzKnob = 1 and strikeO < 0 and worldTick >= 24 * sbT then
      ' 413 AT4: the target already has enough allies on it -> the next enemy base my group can take alone
      sbW = 0
      sbO = 0
      while sbO < 8
        if bf(2048 + sbO) > 0 and worldTick - bf(2048 + sbO) <= 24 * 8 then
          if distance(bf(2048 + 16 + sbO), bf(2048 + 24 + sbO), tgX, tgY) <= 30 then
            sbW = sbW + bf(2048 + 32 + sbO)
          end if
        end if
        sbO = sbO + 1
      wend
      if sbW > 0 then
        call tgtOdds(tgX, tgY, sbW)
        if fo >= sbR then
          sbR2 = fo
          sbX = 0
          sbY = 0
          sbD = 9999
          sbI = 0
          while sbI < 8
            if sbI <> selfPlayer and relation(sbI) = 2 then
              call nearEBo(holdX, holdY, sbI)
              if zboD >= 9999 and zsKnob = 1 and bf(1024 + sbI) > 0 then
                zboX = bf(1024 + sbI)
                zboY = bf(1032 + sbI)
                zboD = distance(holdX, holdY, zboX, zboY)
              end if
              if zboD < sbD and distance(zboX, zboY, tgX, tgY) > 40 then
                call tgtOdds(zboX, zboY, hW)
                if fo >= ptOdds then
                  sbD = zboD
                  sbX = zboX
                  sbY = zboY
                end if
              end if
            end if
            sbI = sbI + 1
          wend
          if sbX > 0 then
            call note("split", "target " + str$(tgX) + "," + str$(tgY) + " has allies w" + str$(sbW) + " at odds " + str$(sbR2) + " -> " + str$(sbX) + "," + str$(sbY) + " (d " + str$(sbD) + ") with w" + str$(hW), "")
            tgX = sbX
            tgY = sbY
          end if
        end if
      end if
    end if
    if jnKnob = 2 and jnGo = 1 and bf(2702) = 1 and strikeO < 0 then
      call note("join", "to mailed " + str$(bf(2700)) + "," + str$(bf(2701)) + " (was " + str$(tgX) + "," + str$(tgY) + ") allies w" + str$(jnW), "")
      tgX = bf(2700)
      tgY = bf(2701)
    end if
    launched = 1
    nLaunch = nLaunch + 1
    lN = 0
    i = 0
    while i < ownUnits + ownBuildings and i < obsCount
      if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and obsId(i) <> watchId and obsId(i) <> scoutId then
        if distance(obsX(i), obsY(i), holdX, holdY) <= 10 and (helpOn = 0 or hlp(obsId(i) mod 4096) <> helpId) then
          atk(obsId(i) mod 4096) = nLaunch
          lN = lN + 1
        end if
      end if
      i = i + 1
    wend
    lW = hW
    gW = hW
    gcx = holdX
    gcy = holdY
    sn = lN
    gTx = tgX
    gTy = tgY
    gdT = worldTick
    mgT = 0
    teT = 0
    mgU = 0
    ptHt = 0
    ptAb = 0
    call note("attack", "launch " + str$(nLaunch) + " to " + str$(tgX) + "," + str$(tgY) + " group n" + str$(lN) + " w" + str$(hW) + " lane foe est w" + str$(estLane) + " reach w" + str$(estFoe) + " ratio " + str$(gRatio) + " plan " + plan$ + " capped " + str$(capGo) + " of army " + str$(aN), "")
  end if
  if launched = 1 then
    lTx = tgX
    lTy = tgY
    if strikeP >= 0 then
      lTx = ehX(strikeP)
      lTy = ehY(strikeP)
    elseif gdKnob = 1 then
      ' v12: the group's own decision, re-run every 2 s from where the GROUP is
      if worldTick - gdT >= 48 then
        gdT = worldTick
        gd$ = ""
        if fkKnob = 1 then
          ' live seats (bf 2464-2471): neighbor() lists the players not defeated
          fkI = 0
          while fkI < 8
            bf(2464 + fkI) = 0
            fkI = fkI + 1
          wend
          fkI = 0
          while fkI < neighborCount
            fkO = neighbor(fkI)
            if fkO >= 0 and fkO < 8 then
              bf(2464 + fkO) = 1
            end if
            fkI = fkI + 1
          wend
        end if
        if fkKnob = 1 and worldTick >= 24 * fkT then
          ' 413 BB1: finish mode targets the remembered enemy Halls of live seats, nearest first, locked until gone; a
          fkS = -1
          if fkX > 0 then
            fkI = 0
            while fkI < 24
              if bf(2370 + fkI * 4) > 0 and bf(2368 + fkI * 4) = fkX and bf(2369 + fkI * 4) = fkY then
                if bf(2464 + bf(2370 + fkI * 4) - 1) = 1 then
                  fkS = fkI
                end if
              end if
              fkI = fkI + 1
            wend
            fkI = 0
            while fkI < 8
              if bf(2464 + fkI) = 1 and bf(1024 + fkI) = fkX and bf(1032 + fkI) = fkY then
                fkS = 99
              end if
              fkI = fkI + 1
            wend
            fkI = 0
            while fkI < 48 and fkS < 0
              if bf(2472 + fkI * 3) = fkX and bf(2473 + fkI * 3) = fkY and worldTick - bf(2474 + fkI * 3) > 24 * 10 then
                ' when its seat is defeated
                fkV = 0
                if fkB >= 0 and fkB < 8 then
                  fkV = bf(2464 + fkB)
                end if
                if distance(gcx, gcy, fkX, fkY) > 8 and worldTick - fkTm < 24 * 40 and fkV = 1 then
                  fkS = 97
                else
                  bf(2474 + fkI * 3) = worldTick
                end if
              end if
              fkI = fkI + 1
            wend
            fkI = 0
            while fkI < 32 and fkS < 0
              if bf(234 + fkI * 4) > 0 and bf(232 + fkI * 4) = fkX and bf(233 + fkI * 4) = fkY then
                if bf(2464 + bf(234 + fkI * 4) - 1) = 1 then
                  fkS = 98
                end if
              end if
              fkI = fkI + 1
            wend
          end if
          if bf(2773) = 1 and fkS >= 0 and fkB >= 0 and fkB < 8 and worldTick - bf(2774) > 24 * 30 then
            ' CA3 split: allies nearer my lock than me hold w>=15 and 1.5x the foe there -> I take another live seat
            fmV = 0
            fkE = 0
            while fkE < 8
              if fkE <> selfPlayer and relation(fkE) <> 2 and bf(2048 + fkE) > 0 and worldTick - bf(2048 + fkE) <= 24 * 20 then
                if distance(bf(2048 + 40 + fkE), bf(2048 + 48 + fkE), fkX, fkY) <= 25 and distance(bf(2048 + 40 + fkE), bf(2048 + 48 + fkE), fkX, fkY) < distance(gcx, gcy, fkX, fkY) then
                  fmV = fmV + bf(2048 + 32 + fkE)
                end if
              end if
              fkE = fkE + 1
            wend
            call nearEW(fkX, fkY, 20)
            if fmV >= 1500 and fmV * 100 >= nw * 150 then
              fkD = 9999
              fmI = -1
              fkO = 0
              while fkO < 8
                if fkO <> selfPlayer and fkO <> fkB and relation(fkO) = 2 and bf(2464 + fkO) = 1 then
                  fkE = 0
                  fkI = 0
                  while fkI < 24
                    if bf(2370 + fkI * 4) = fkO + 1 then
                      fkE = 1
                    end if
                    if bf(2370 + fkI * 4) = fkO + 1 and distance(bf(2368 + fkI * 4), bf(2369 + fkI * 4), gcx, gcy) < fkD then
                      fkD = distance(bf(2368 + fkI * 4), bf(2369 + fkI * 4), gcx, gcy)
                      bf(2775) = bf(2368 + fkI * 4)
                      bf(2776) = bf(2369 + fkI * 4)
                      fmI = fkO
                    end if
                    fkI = fkI + 1
                  wend
                  if fkE = 0 and bf(1024 + fkO) > 0 and distance(bf(1024 + fkO), bf(1032 + fkO), gcx, gcy) < fkD then
                    fkD = distance(bf(1024 + fkO), bf(1032 + fkO), gcx, gcy)
                    bf(2775) = bf(1024 + fkO)
                    bf(2776) = bf(1032 + fkO)
                    fmI = fkO
                  end if
                end if
                fkO = fkO + 1
              wend
              if fmI >= 0 then
                gd$ = "finish: split p" + str$(fkB) + " held by allies w" + str$(fmV) + " foe w" + str$(nw) + " -> p" + str$(fmI) + " " + str$(bf(2775)) + "," + str$(bf(2776)) + " (" + str$(fkD) + " away, mine w" + str$(gW) + ")"
                fkX = bf(2775)
                fkY = bf(2776)
                fkB = fmI
                fkS = 95
                fkTm = worldTick
                bf(2774) = worldTick
              end if
            end if
          end if
          if tlKnob = 1 and fkS >= 0 and worldTick - bf(2774) > 24 * 60 then
            ' locked: a heavier leader within tlR on another live Hall takes me along unless I am at my lock
            call tlPick(1, (gW * tlHy) \ 100)
            if tlO >= 0 and tlLd <= tlR then
              if distance(tlX, tlY, fkX, fkY) > 8 and distance(gcx, gcy, fkX, fkY) > 15 then
                gd$ = "finish: team lock p" + str$(tlB) + " Hall " + str$(tlX) + "," + str$(tlY) + " of p" + str$(tlO) + " w" + str$(tlW) + " (mine w" + str$(gW) + ", was " + str$(fkX) + "," + str$(fkY) + ")"
                fkX = tlX
                fkY = tlY
                fkB = tlB
                fkS = 96
                fkTm = worldTick
              end if
            end if
          end if
          if fkS < 0 then
            fkD = 9999
            fkB = -1
            fkI = 0
            while fkI < 24
              if bf(2370 + fkI * 4) > 0 then
                fkO = bf(2370 + fkI * 4) - 1
                if relation(fkO) = 2 and bf(2464 + fkO) = 1 and distance(bf(2368 + fkI * 4), bf(2369 + fkI * 4), gcx, gcy) < fkD then
                  fkD = distance(bf(2368 + fkI * 4), bf(2369 + fkI * 4), gcx, gcy)
                  fkS = fkI
                  fkX = bf(2368 + fkI * 4)
                  fkY = bf(2369 + fkI * 4)
                  fkB = fkO
                end if
              end if
              fkI = fkI + 1
            wend
            fkO = 0
            while fkO < 8
              if fkO <> selfPlayer and relation(fkO) = 2 and bf(2464 + fkO) = 1 and bf(1024 + fkO) > 0 then
                fkE = 0
                fkI = 0
                while fkI < 24
                  if bf(2370 + fkI * 4) = fkO + 1 then
                    fkE = 1
                  end if
                  fkI = fkI + 1
                wend
                if fkE = 0 and distance(bf(1024 + fkO), bf(1032 + fkO), gcx, gcy) < fkD then
                  fkD = distance(bf(1024 + fkO), bf(1032 + fkO), gcx, gcy)
                  fkS = 99
                  fkX = bf(1024 + fkO)
                  fkY = bf(1032 + fkO)
                  fkB = fkO
                end if
              elseif fkO <> selfPlayer and relation(fkO) = 2 and bf(2464 + fkO) = 1 then
                ' Hall): its nearest remembered building, to look around there
                fkE = 0
                fkI = 0
                while fkI < 24
                  if bf(2370 + fkI * 4) = fkO + 1 then
                    fkE = 1
                  end if
                  fkI = fkI + 1
                wend
                if fkE = 0 then
                  ' 413 AV4: the Hall must stand by a gold mine; the nearest mine out of sight for fmQ s
                  fmI = 0
                  while fmI < 48
                    if bf(2472 + fmI * 3) > 0 and worldTick - bf(2474 + fmI * 3) >= 24 * fmQ then
                      ' were empty corners; the last Hall stood mid-map where nobody had looked for minutes)
                      fmV = distance(bf(2472 + fmI * 3), bf(2473 + fmI * 3), gcx, gcy) - (worldTick - bf(2474 + fmI * 3)) \ 48
                      if bf(2760) = 1 then
                        ' stood on dead p5's side): a mine by an ally's fresh mailed target is taken (+80), a mine within
                        ' 30 of a dead enemy start is first (-40)
                        fkE = 0
                        while fkE < 8
                          if fkE <> selfPlayer and relation(fkE) <> 2 and bf(2048 + fkE) > 0 and worldTick - bf(2048 + fkE) <= 24 * 20 then
                            if distance(bf(2048 + 16 + fkE), bf(2048 + 24 + fkE), bf(2472 + fmI * 3), bf(2473 + fmI * 3)) <= 10 then
                              fmV = fmV + 80
                            end if
                          end if
                          if bf(1064 + fkE) > 0 then
                            if distance(bf(1064 + fkE), bf(1072 + fkE), bf(2472 + fmI * 3), bf(2473 + fmI * 3)) <= 30 then
                              fmV = fmV - 40
                            end if
                          end if
                          fkE = fkE + 1
                        wend
                      end if
                      if fmV < fkD then
                        fkD = fmV
                        fkS = 97
                        fkX = bf(2472 + fmI * 3)
                        fkY = bf(2473 + fmI * 3)
                        fkB = fkO
                      end if
                    end if
                    fmI = fmI + 1
                  wend
                  call nearEBo(gcx, gcy, fkO)
                  if fkS <> 97 and zboD < fkD then
                    fkD = zboD
                    fkS = 98
                    fkX = zboX
                    fkY = zboY
                    fkB = fkO
                  end if
                end if
              end if
              fkO = fkO + 1
            wend
            if tlKnob = 1 then
              ' new lock: follow a heavier leader's live Hall when its group is within tlR of mine or its Hall is at
              call tlPick(1, gW)
              if tlO >= 0 and (tlLd <= tlR or distance(gcx, gcy, tlX, tlY) <= fkD + 30) then
                if fkS < 0 or distance(tlX, tlY, fkX, fkY) > 8 then
                  fkD = distance(gcx, gcy, tlX, tlY)
                  fkX = tlX
                  fkY = tlY
                  fkB = tlB
                  fkS = 96
                end if
              end if
            end if
            if fkS >= 0 then
              fkTm = worldTick
              gd$ = "finish: lock p" + str$(fkB) + " kind " + str$(fkS) + " at " + str$(fkX) + "," + str$(fkY) + " (" + str$(fkD) + " away, was " + str$(gTx) + "," + str$(gTy) + ")"
            else
              fkX = 0
              fkY = 0
            end if
          end if
          if fkS >= 0 and distance(gTx, gTy, fkX, fkY) > 2 then
            if gd$ = "" then
              gd$ = "finish: back onto lock " + str$(fkS) + " " + str$(fkX) + "," + str$(fkY) + " (was " + str$(gTx) + "," + str$(gTy) + ")"
            end if
            gTx = fkX
            gTy = fkY
            teT = 0
            ptHt = 0
          end if
        end if
        if tlKnob = 1 and tlC = 1 and tlCt > 0 and worldTick - tlCt <= 24 * 30 and worldTick < 24 * fkT then
          ' 413 BE2: for 30 s after my claim, a heavier allied group within tlR on another known target takes mine along
          call tlPick(0, (gW * tlHy) \ 100)
          if tlO >= 0 and distance(tlX, tlY, gTx, gTy) > 8 and distance(gcx, gcy, gTx, gTy) > 15 then
            gd$ = "team lock: onto " + str$(tlX) + "," + str$(tlY) + " of p" + str$(tlO) + " w" + str$(tlW) + " (mine w" + str$(gW) + ", was " + str$(gTx) + "," + str$(gTy) + ")"
            gTx = tlX
            gTy = tlY
            teT = 0
            ptHt = 0
            tlCt = 0
          end if
        end if
        call nearestEB(gTx, gTy)
        ptG = 0
        if zebD > 4 and ptKnob = 1 and (zebD < 9999 or (zsKnob = 1 and bf(1040) = 1)) then
          ' gone = no known building there AND the target tile is in sight (or the group is on it); an unseen lane
          ' target (start estimate) is not gone
          if tileVisible(gTx, gTy) = 1 or distance(gcx, gcy, gTx, gTy) <= 12 then
            ptG = 1
          end if
        end if
        if ptG = 1 then
          ' v13 413 part 3: target gone -> (a) rest of that base, (b) per-seat claim, (c) hold forward
          ptBx = 0
          ptBy = 0
          ptN = 0
          ptQ = 0
          ptQx = 0
          ptQy = 0
          sbS = 0
          if sbKnob = 1 and mzKnob = 1 and zebD <= 30 and worldTick >= 24 * sbT then
            ' 413 AT4: the rest of this base already has allied mailers within 30 that hold odds >= sbR alone -> claim
            ' another base (none within 40 of this one)
            sbW = 0
            sbO = 0
            while sbO < 8
              if bf(2048 + sbO) > 0 and worldTick - bf(2048 + sbO) <= 24 * 8 then
                if distance(bf(2048 + 16 + sbO), bf(2048 + 24 + sbO), zebX, zebY) <= 30 or distance(bf(2048 + 40 + sbO), bf(2048 + 48 + sbO), zebX, zebY) <= 30 then
                  sbW = sbW + bf(2048 + 32 + sbO)
                end if
              end if
              sbO = sbO + 1
            wend
            if sbW > 0 then
              call tgtOdds(zebX, zebY, sbW)
              if fo >= sbR then
                sbS = 1
                sbX = zebX
                sbY = zebY
                sbR2 = fo
              end if
            end if
          end if
          if hqKnob = 1 and sbS = 0 and worldTick >= 24 * hqT then
            hqD = 9999
            hqO = 0
            while hqO < 8
              if hqO <> selfPlayer and ehT(hqO) > 0 then
                if relation(hqO) = 2 and distance(ehX(hqO), ehY(hqO), gcx, gcy) < hqD then
                  hqD = distance(ehX(hqO), ehY(hqO), gcx, gcy)
                  hqX = ehX(hqO)
                  hqY = ehY(hqO)
                end if
              end if
              hqO = hqO + 1
            wend
            if hqD <= hqR and distance(hqX, hqY, gTx, gTy) > 4 then
              hqW = gW
              hqP = 0
              while hqP < nAl
                if distance(aLx(hqP), aLy(hqP), gcx, gcy) <= 60 then
                  hqW = hqW + aLw(hqP)
                end if
                hqP = hqP + 1
              wend
              call tgtOdds(hqX, hqY, hqW)
              if fo >= ptOdds then
                ptBx = hqX
                ptBy = hqY
                gd$ = "retarget (target gone) " + str$(gTx) + "," + str$(gTy) + " -> enemy Hall " + str$(hqX) + "," + str$(hqY) + " (" + str$(hqD) + " away) odds " + str$(fo) + " with allies w" + str$(hqW - gW)
              end if
            end if
          end if
          if zebD <= 30 and sbS = 0 and ptBx = 0 then
            call tgtOdds(zebX, zebY, gW)
            if fo >= ptOdds then
              ptBx = zebX
              ptBy = zebY
              gd$ = "retarget (target gone) " + str$(gTx) + "," + str$(gTy) + " -> rest of the base " + str$(zebX) + "," + str$(zebY) + " odds " + str$(fo)
            else
              ptQ = fo
              ptQx = zebX
              ptQy = zebY
            end if
          end if
          tlNr = 0
          if tlKnob = 1 and tlC = 1 and ptBx = 0 then
            call tlPick(0, gW)
            if tlO >= 0 and distance(tlX, tlY, gTx, gTy) > 6 then
              ptBx = tlX
              ptBy = tlY
              gd$ = "retarget (target gone) " + str$(gTx) + "," + str$(gTy) + " -> team lock " + str$(tlX) + "," + str$(tlY) + " of p" + str$(tlO) + " w" + str$(tlW) + " (mine w" + str$(gW) + ")"
            end if
          end if
          if ptBx = 0 and zqKnob = 1 then
            call zqAlloc()
            if zqS >= 0 then
              ptBx = zqX
              ptBy = zqY
              tlCt = worldTick
              gd$ = "retarget (target gone) " + str$(gTx) + "," + str$(gTy) + " -> alloc p" + str$(zqS) + " " + str$(zqX) + "," + str$(zqY) + " |" + zqL$
            end if
          end if
          if ptBx = 0 then
            ptI = 0
            while ptI < 8
              if ptI <> selfPlayer and relation(ptI) = 2 and (fkKnob = 0 or bf(2464 + ptI) = 1) then
                call nearEBo(gcx, gcy, ptI)
                if zboD >= 9999 and zsKnob = 1 and bf(1024 + ptI) > 0 then
                  ' 413 AG1: no building of this seat known: its estimated start
                  zboX = bf(1024 + ptI)
                  zboY = bf(1032 + ptI)
                  zboD = distance(gcx, gcy, zboX, zboY)
                end if
                if zboD < 9999 and sbS = 1 then
                  if distance(zboX, zboY, sbX, sbY) <= 40 then
                    zboD = 9999
                  end if
                end if
                if zboD < 9999 then
                  call tgtOdds(zboX, zboY, gW)
                  if fo >= ptOdds and ptN < 8 then
                    ' v2.2.53: the same order for every seat (by y = lane, top first; seats rank top to bottom too),
                    ' so the ranks split over the bases (by distance each seat sorted differently: v2255b 3002)
                    if zsKnob = 1 then
                      zboD = zboY
                    end if
                    ptJ = ptN
                    while ptJ > 0 and bf(744 + ptJ - 1) > zboD
                      bf(728 + ptJ) = bf(728 + ptJ - 1)
                      bf(736 + ptJ) = bf(736 + ptJ - 1)
                      bf(744 + ptJ) = bf(744 + ptJ - 1)
                      ptJ = ptJ - 1
                    wend
                    bf(728 + ptJ) = zboX
                    bf(736 + ptJ) = zboY
                    bf(744 + ptJ) = zboD
                    ptN = ptN + 1
                  elseif fo > ptQ then
                    ptQ = fo
                    ptQx = zboX
                    ptQy = zboY
                  end if
                end if
              end if
              ptI = ptI + 1
            wend
            ptRk = 0
            ptAl = 1
            ptI = 0
            while ptI < 8
              if ptI <> selfPlayer and relation(ptI) <> 2 and bf(720 + ptI) > 0 and worldTick - bf(720 + ptI) < 24 * 30 then
                ptAl = ptAl + 1
                if ptI < selfPlayer then
                  ptRk = ptRk + 1
                end if
              end if
              ptI = ptI + 1
            wend
            if sbS = 1 then
              call note("split", "rest of base " + str$(sbX) + "," + str$(sbY) + " has allies w" + str$(sbW) + " at odds " + str$(sbR2) + ": " + str$(ptN) + " other bases at odds", "")
            end if
            if ptN > 0 then
              ' v2.2.53: spread the seats over the bases in rank order (3 seats, 2 bases: 0,0,1), not rank mod bases
              ' (0,1,0 sent ranks 0 and 2 to the same base while rank 1 was razed: v2255a 3001)
              ptK = ptRk mod ptN
              if zsKnob = 1 and ptAl > ptN then
                ptK = (ptRk * ptN) \ ptAl
              end if
              if tlKnob = 1 and tlC = 1 and tlNr > 0 then
                ' by each group's own centre the seats still split 39 vs 54 tiles)
                tlD = 9999
                tlI = 0
                while tlI < ptN
                  if distance(bf(728 + tlI), bf(736 + tlI), tlCx, tlCy) < tlD then
                    tlD = distance(bf(728 + tlI), bf(736 + tlI), tlCx, tlCy)
                    ptK = tlI
                  end if
                  tlI = tlI + 1
                wend
                ptRk = -1
              end if
              ptBx = bf(728 + ptK)
              ptBy = bf(736 + ptK)
              tlCt = worldTick
              gd$ = "retarget (target gone) " + str$(gTx) + "," + str$(gTy) + " -> claim " + str$(ptBx) + "," + str$(ptBy) + " (" + str$(ptK + 1) + " of " + str$(ptN) + " bases at odds >= " + str$(ptOdds) + ", rank " + str$(ptRk) + " of " + str$(ptAl) + " seats)"
            end if
          end if
          if ptBx = 0 and sbS = 1 then
            ptBx = sbX
            ptBy = sbY
            gd$ = "retarget (target gone) " + str$(gTx) + "," + str$(gTy) + " -> rest of the base " + str$(sbX) + "," + str$(sbY) + " (allies there, no other base at odds)"
          end if
          if ptBx = 0 and ptQx > 0 and pkKnob = 1 then
            ' AE2: no seat can take a base alone -> pool: allied field units within 60 of my group count toward the
            ' best base; the team entry then stages every seat on it
            ptW = 0
            ptP = 0
            while ptP < nAl
              if distance(aLx(ptP), aLy(ptP), gcx, gcy) <= 60 then
                ptW = ptW + aLw(ptP)
              end if
              ptP = ptP + 1
            wend
            if gW > 0 and (ptQ * (gW + ptW)) \ gW >= ptOdds then
              ptBx = ptQx
              ptBy = ptQy
              gd$ = "retarget (target gone) " + str$(gTx) + "," + str$(gTy) + " -> pooled " + str$(ptBx) + "," + str$(ptBy) + " odds " + str$(ptQ) + " alone, allies near w" + str$(ptW)
            end if
          end if
          if ptBx = 0 and ptQx = 0 and dsKnob = 1 then
            ' AH4: nothing known to claim -> look again at the stalest dead start site (a seat may have rebuilt there)
            dsB = -1
            ptI = 0
            while ptI < 8
              if bf(1064 + ptI) > 0 and worldTick - bf(1080 + ptI) >= 24 * dsAge then
                if dsB < 0 then
                  dsB = ptI
                elseif bf(1080 + ptI) < bf(1080 + dsB) then
                  dsB = ptI
                end if
              end if
              ptI = ptI + 1
            wend
            if dsB >= 0 then
              ptBx = bf(1064 + dsB)
              ptBy = bf(1072 + dsB)
              bf(1080 + dsB) = worldTick
              gd$ = "rescout (target gone, nothing known) " + str$(gTx) + "," + str$(gTy) + " -> dead site of p" + str$(dsB) + " " + str$(ptBx) + "," + str$(ptBy)
            end if
          end if
          grT = worldTick
          mgU = 0
          if ptBx > 0 then
            gTx = ptBx
            gTy = ptBy
            teT = 0
            ptHt = 0
          else
            if ptHt = 0 then
              ptHt = worldTick
              ptHx = gcx
              ptHy = gcy
              gd$ = "hold forward at " + str$(gcx) + "," + str$(gcy) + ": no base at odds >= " + str$(ptOdds) + " (best " + str$(ptQ) + " at " + str$(ptQx) + "," + str$(ptQy) + ")"
            elseif worldTick - ptHt >= 24 * hfMax then
              ptAb = 1
            end if
          end if
        elseif zebD > 4 and (ptKnob = 0 or zebD >= 9999) and (zsKnob = 0 or bf(1040) <> 1 or ptKnob = 0) then
          ' target gone (razed or forgotten): the nearest known enemy building to the group
          gzD = zebD
          if gzD > 30 then
            call nearestEB(gcx, gcy)
          end if
          grT = worldTick
          mgU = 0
          if zebD < 9999 then
            gd$ = "retarget (target gone) " + str$(gTx) + "," + str$(gTy) + " -> " + str$(zebX) + "," + str$(zebY)
            gTx = zebX
            gTy = zebY
            teT = 0
          else
            gTx = tgX
            gTy = tgY
          end if
        end if
        pjW = 0
        pjC = 0
        if pjKnob = 1 then
          ' AK3: allies converging on the same target pool their weight; no odds re-target in contact
          jj = 0
          while jj < nAl
            pjD = distance(aLx(jj), aLy(jj), gTx, gTy)
            if pjD > 14 and pjD <= pjR then
              aoL = 0
              if aoKnob = 1 and caKnob = 1 and bf(1008) = gTx and bf(1009) = gTy then
                teI = bf(2112 + jj)
                teH = teI mod 256
                teP = 0
                while teP < 4
                  if bf(1280 + teH) = teI then
                    if worldTick - bf(1792 + teH) <= 24 * 5 and pjD - bf(1536 + teH) >= 1 then
                      aoL = 1
                    end if
                    teP = 9
                  else
                    teH = (teH + 1) mod 256
                    teP = teP + 1
                  end if
                wend
              end if
              if aoL = 0 then
                pjW = pjW + aLw(jj)
              end if
            end if
            jj = jj + 1
          wend
          call nearEW(gcx, gcy, 12)
          if nw * 100 >= gW * 20 then
            pjC = 1
          end if
        end if
        if ptKnob = 1 then
          call tgtOdds(gTx, gTy, gW + pjW)
        else
          call fightOdds(gTx, gTy, 14, gW + pjW)
        end if
        if fo < advIn and pjC = 0 and distance(gcx, gcy, gTx, gTy) > 20 and worldTick - grT >= 240 and ptHt = 0 then
          ' lost at the target: a weaker known building near the group instead (within 50 of it)
          gq = fo
          gqX = gTx
          gqY = gTy
          call nearestEB(gcx, gcy)
          if zebD <= 50 and distance(zebX, zebY, gTx, gTy) > 8 then
            if ptKnob = 1 then
              call tgtOdds(zebX, zebY, gW + pjW)
            else
              call fightOdds(zebX, zebY, 14, gW)
            end if
            if fo >= advIn then
              grT = worldTick
              mgU = 0
              gd$ = "retarget (odds " + str$(gq) + " at " + str$(gqX) + "," + str$(gqY) + " pooled allies w" + str$(pjW) + ") -> " + str$(zebX) + "," + str$(zebY) + " odds " + str$(fo)
              gTx = zebX
              gTy = zebY
              teT = 0
            end if
          end if
        end if
        ' merge: spent below 70% with a stream on its way worth 25%+ of the group: wait for it
        call nearEW(gcx, gcy, 12)
        if fnKnob = 1 and bf(2750) = 0 and (fzKnob < 2 or worldTick < 24 * 1080) and gW * 100 < lW * 70 and sfW * 100 >= gW * 25 and nw * 100 < gW * 30 and (mgT > 0 or mgU = 0) and (mgT = 0 or worldTick - mgT < 24 * mgMax) then
          if mgT = 0 then
            mgT = worldTick
            mgU = 1
            gd$ = gd$ + " merge: wait for the stream w" + str$(sfW) + " (group w" + str$(gW) + " of " + str$(lW) + ")"
          end if
        elseif mgT > 0 then
          mgT = 0
          gd$ = gd$ + " merge done: press on w" + str$(gW)
        end if
        ' v13 TEAM ENTRY (teKnob): stage 20 short while allies converge on the same target
        if teKnob = 1 and mgT = 0 then
          teD = distance(gcx, gcy, gTx, gTy)
          teA = 0
          teB = 0
          aoX = 0
          call nearEW(gcx, gcy, 12)
          teK = 0
          teLo = teIn
          if taKnob = 1 and teT > 0 and teX > 0 then
            ' staged: the stage point itself is teIn short, so the group centre may sit a little inside it
            teLo = teIn - 10
          end if
          if taKnob = 1 then
            ' AB1: per-unit closing memory, kept every decision so the first staged decision has a history
            if bf(1008) <> gTx or bf(1009) <> gTy then
              jj = 0
              while jj < 64
                bf(816 + jj) = -1
                jj = jj + 1
              wend
              if caKnob = 1 then
                jj = 0
                while jj < 256
                  bf(1280 + jj) = -1
                  jj = jj + 1
                wend
              end if
              bf(1008) = gTx
              bf(1009) = gTy
            end if
            jj = 0
            while jj < nAl
              teJ = distance(aLx(jj), aLy(jj), gTx, gTy)
              teI = bf(2112 + jj)
              teC = 0
              if caKnob = 1 then
                ' 256 slots, probe up to 4 past a slot held by another id seen within 5 s
                teH = teI mod 256
                teP = 0
                while teP < 4
                  if bf(1280 + teH) = teI or bf(1280 + teH) < 0 or worldTick - bf(1792 + teH) > 24 * 5 then
                    teP = 9
                  else
                    teH = (teH + 1) mod 256
                    teP = teP + 1
                  end if
                wend
                if teP = 9 then
                  if bf(1280 + teH) = teI and worldTick - bf(1792 + teH) <= 24 * 5 and bf(1536 + teH) - teJ >= 1 then
                    teC = 1
                  end if
                  if aoKnob = 1 and bf(1280 + teH) = teI and worldTick - bf(1792 + teH) <= 24 * 5 and teJ - bf(1536 + teH) >= 1 then
                    teC = -1
                  end if
                  bf(1280 + teH) = teI
                  bf(1536 + teH) = teJ
                  bf(1792 + teH) = worldTick
                end if
              else
                teH = teI mod 64
                if bf(816 + teH) = teI and worldTick - bf(944 + teH) <= 24 * 5 and bf(880 + teH) - teJ >= 1 then
                  teC = 1
                end if
                bf(816 + teH) = teI
                bf(880 + teH) = teJ
                bf(944 + teH) = worldTick
              end if
              if pjKnob = 1 then
                bf(2240 + jj) = teC
              end if
              if teC = 1 and teJ > 22 and teJ <= teFar and teD >= teLo and teD <= teOut and (taKnob = 1 or nw * 100 < gW * 30) then
                teK = teK + aLw(jj)
              end if
              jj = jj + 1
            wend
          end if
          if teD >= teLo and teD <= teOut and (taKnob = 1 or nw * 100 < gW * 30) then
            jj = 0
            while jj < nAl
              teJ = distance(aLx(jj), aLy(jj), gTx, gTy)
              if teJ <= 55 then
                jd1 = 9999
                jq = 0
                while jq < alHall and jq < 16 and jd1 >= 25
                  jd1 = distance(aLx(jj), aLy(jj), alHx(jq), alHy(jq))
                  jq = jq + 1
                wend
                if jd1 >= 25 then
                  if aoKnob = 1 and taKnob = 1 and bf(2240 + jj) < 0 then
                    aoX = aoX + aLw(jj)
                  elseif teJ <= 22 or (pjKnob = 1 and taKnob = 1 and teJ <= teOut + 6 and bf(2240 + jj) = 0) then
                    teA = teA + aLw(jj)
                  else
                    teB = teB + aLw(jj)
                  end if
                end if
              end if
              jj = jj + 1
            wend
          end if
          ' TEAM MAIL (AP1): allied seats that wrote about a target within 30 of mine in the last 6 s
          mzIn = 0
          mzCo = 0
          mzEn = -1
          if mzKnob = 1 then
            mzO = 0
            while mzO < 8
              if bf(2048 + mzO) > 0 and worldTick - bf(2048 + mzO) <= 24 * 6 and bf(2048 + 8 + mzO) <> 4 then
                if distance(bf(2048 + 16 + mzO), bf(2048 + 24 + mzO), gTx, gTy) <= 30 then
                  if bf(2048 + 8 + mzO) = 2 and (psKnob = 0 or distance(bf(2048 + 40 + mzO), bf(2048 + 48 + mzO), gTx, gTy) <= psE) then
                    mzEn = mzO
                    mzIn = mzIn + bf(2048 + 32 + mzO)
                  elseif distance(bf(2048 + 40 + mzO), bf(2048 + 48 + mzO), bf(2048 + 16 + mzO), bf(2048 + 24 + mzO)) <= teIn + 4 then
                    mzIn = mzIn + bf(2048 + 32 + mzO)
                  else
                    mzCo = mzCo + bf(2048 + 32 + mzO)
                  end if
                end if
              end if
              mzO = mzO + 1
            wend
            if mzIn > teA then
              teA = mzIn
            end if
            if mzCo > teB then
              teB = mzCo
            end if
          end if
          ' closing allies beyond 55 (or still near their Hall) count as coming too
          if teK > teB then
            teB = teK
          end if
          teM = teMax
          if taKnob = 1 and (teK * 100 >= gW * 25 or (caKnob = 1 and teK >= teAbs)) then
            teM = teMx2
          end if
          ' AH3: composition hold (own Catapults behind a defended target, or low odds while allies still close)
          caW$ = ""
          if caKnob = 1 and teD >= teLo and teD <= teOut then
            caE = 0
            caN = 0
            caNw = nw
            jj = 0
            while jj < nCat
              if distance(catX(jj), catY(jj), gTx, gTy) <= 16 then
                caE = caE + 1
              end if
              if distance(catX(jj), catY(jj), gcx, gcy) <= 14 then
                caN = caN + 1
              end if
              jj = jj + 1
            wend
            call tgtOdds(gTx, gTy, gW + teB)
            caF = fo
            if gCn > 0 and (caE >= caCat or tgTw > 0) then
              caG = distance(gCsx \ gCn, gCsy \ gCn, gcx, gcy)
              if caG > caLag then
                caW$ = "cats " + str$(gCn) + " at d" + str$(caG) + " vs foe cats " + str$(caE) + " towers w" + str$(tgTw)
              end if
            end if
            if caW$ = "" and caF < caOdds and teK > 0 then
              caW$ = "odds " + str$(caF) + " closing w" + str$(teK)
            end if
            if caW$ <> "" and (caN > 0 or caNw * 100 >= gW * 20) then
              ' no place to wait; go in
              if worldTick mod 240 < 48 then
                gd$ = gd$ + " cat wait off: foe cats on me " + str$(caN) + " foe w" + str$(caNw)
              end if
              caW$ = ""
              teB = 0
              teK = 0
            end if
            if (caW$ = "" and caE = 0 and teT = 0) or atKnob = 1 then
              ' AJ1 (v2255c: 80-s holds at an undefended Beliy base, 'foe w 0'): my group's odds alone at the target
              ' (seen + base memory + remembered towers) >= caSkip -> no stage, enter now and let allies stream in
              call tgtOdds(gTx, gTy, gW)
              if akKnob = 1 and fo >= caSkip then
                ' tiles off, lost 39 for 11): skip only on a target in sight now; the odds also count every belief
                ' track within akR at its tracked weight (not decayed) and the last seen army of the base's owner
                ' while that army is out of sight (240 s)
                skV = tileVisible(gTx, gTy)
                skW = 0
                bk = 0
                while bk < 16
                  if bf(bk * 10 + 5) > 0 then
                    skD = distance(bf(bk * 10 + 0) \ 10, bf(bk * 10 + 1) \ 10, gTx, gTy)
                    if skD <= akR and (bf(bk * 10 + 6) <> cStamp or skD > 14) then
                      skW = skW + bf(bk * 10 + 4)
                    end if
                  end if
                  bk = bk + 1
                wend
                skO = 0
                while skO < 8
                  if relation(skO) = 2 and ehT(skO) > 0 and eAn(skO) = 0 and arT(skO) > 0 then
                    if worldTick - arT(skO) < 24 * 240 and distance(ehX(skO), ehY(skO), gTx, gTy) <= 25 then
                      skW = skW + arW(skO)
                    end if
                  end if
                  skO = skO + 1
                wend
                fo = ((gW + oddA + oddI) * 100) \ (oddE + skW + 1)
                if fo > 999 then
                  fo = 999
                end if
                if skV = 0 or fo < caSkip then
                  if worldTick mod 240 < 48 then
                    gd$ = gd$ + " no stage skip: seen " + str$(skV) + " odds " + str$(fo) + " tracks+army w" + str$(skW)
                  end if
                  fo = 0
                end if
              end if
              if fo >= caSkip then
                if (teB * 100 >= gW * 25 or teB >= teAbs or caW$ <> "") and worldTick mod 240 < 48 then
                  gd$ = gd$ + " stage skip odds " + str$(fo)
                end if
                teB = 0
                teK = 0
                caW$ = ""
              end if
            end if
            if caW$ <> "" then
              teM = teMx3
              if atKnob = 1 then
                teM = atCap
              end if
              if teB * 100 < gW * 25 then
                teB = (gW * 25) \ 100 + 1
              end if
            end if
          end if
          if htKnob = 1 and (teK * 100 >= gW * 50 or (caKnob = 1 and teK >= teAbs * 2)) then
            ' v2.2.52 (lvd-reviewer AF2, 3001 s0 974 'after 40 s: in w 0 coming w 14520', 34 lost for 14): while allies
            ' worth half my group or more are still closing on the target, the stage holds up to teMx3 s
            teM = teMx3
          end if
          if caKnob = 1 and teK >= teAbs and teB < teK then
            teB = teK
          end if
          if mzKnob = 1 and mzEn >= 0 then
            ' an allied seat entered (or is inside) this target: one team blow, go in now
            if teT > 0 and teX > 0 then
              gd$ = gd$ + " ally p" + str$(mzEn) + " entered"
            end if
            teB = 0
            teK = 0
            caW$ = ""
          end if
          if bf(2750) = 1 then
            ' 413 BJ1: no enemy army seen anywhere: no stage, no cat wait
            if teT > 0 and teX > 0 then
              gd$ = gd$ + " no foe army seen"
            end if
            teB = 0
            teK = 0
            caW$ = ""
          end if
          mzGo = 0
          if egKnob = 1 and worldTick >= 24 * egT and teM > egS then
            teM = egS
          end if
          if (teB * 100 >= gW * 25 or (caKnob = 1 and teB >= teAbs)) and (teT = 0 or worldTick - teT < 24 * teM) then
            if caW$ <> "" and worldTick mod 240 < 48 then
              gd$ = gd$ + " cat wait: " + caW$
            end if
            if teT = 0 then
              teT = worldTick
              teX = gTx + ((gcx - gTx) * 20) \ teD
              teY = gTy + ((gcy - gTy) * 20) \ teD
              call openSpot(teX, teY, 3)
              teX = osX
              teY = osY
              gd$ = gd$ + " team stage at " + str$(teX) + "," + str$(teY) + ": allies coming w" + str$(teB) + " in w" + str$(teA)
            end if
          elseif teT > 0 and teX > 0 then
            gd$ = gd$ + " team entry after " + str$((worldTick - teT) \ 24) + " s: allies in w" + str$(teA) + " coming w" + str$(teB) + " leaving w" + str$(aoX) + " (d " + str$(teD) + " foe w" + str$(nw) + ")"
            teX = 0
            mzGo = 1
          end if
          if mzKnob = 1 then
            if (psKnob = 0 or aqT = 0) and ((mzGo = 1 and (psKnob = 0 or teD <= psE)) or (teD <= teIn and teX = 0 and worldTick - mzLs >= 24 * 3)) then
              call mzSend("E", gTx, gTy, gcx, gcy, gW)
            elseif teT > 0 and teX > 0 and worldTick - mzLs >= 24 * 3 then
              call mzSend("S", gTx, gTy, gcx, gcy, gW)
            elseif sbKnob = 1 and teT = 0 and worldTick - mzLs >= 24 * 5 then
              call mzSend("M", gTx, gTy, gcx, gcy, gW)
            end if
          end if
        end if
        if gd$ <> "" then
          call note("decide", "g" + str$(nLaunch) + " " + gd$ + " | group w" + str$(gW) + " of " + str$(lW) + " at " + str$(gcx) + "," + str$(gcy) + " stream w" + str$(sfW), "")
        end if
      end if
      lTx = gTx
      lTy = gTy
      if mgT > 0 then
        lTx = gcx
        lTy = gcy
      end if
      if teKnob = 1 and teT > 0 and teX > 0 then
        lTx = teX
        lTy = teY
      end if
      if ptKnob = 1 and ptHt > 0 then
        lTx = ptHx
        lTy = ptHy
      end if
      ' ckKnob 4: before contact the group waits (up to 40 s, bf 2770) for a stream of 30%+ of it still > 12 away
      if bf(2761) >= 4 and sfW * 100 >= gW * 30 and mgT = 0 and gW > 0 then
        call nearEW(gcx, gcy, 12)
        if nw * 100 < gW * 15 and distance(gcx, gcy, lTx, lTy) > 20 and distance(gcx, gcy, bf(2765) \ sfW, bf(2766) \ sfW) > 12 and distance(gcx, gcy, bf(2765) \ sfW, bf(2766) \ sfW) <= 35 then
          if bf(2770) = 0 then
            bf(2770) = worldTick
          end if
          if worldTick - bf(2770) < 24 * 40 then
            lTx = gcx
            lTy = gcy
            if worldTick - bf(2769) >= 24 * 10 then
              bf(2769) = worldTick
              call note("attack", "gather: wait for stream w" + str$(sfW) + " at " + str$(bf(2765) \ sfW) + "," + str$(bf(2766) \ sfW) + " group w" + str$(gW) + " at " + str$(gcx) + "," + str$(gcy), "")
            end if
          end if
        else
          bf(2770) = 0
        end if
      else
        bf(2770) = 0
      end if
    end if
    htDw = 0
    htE = thrW
    if htKnob = 1 then
      htE = 0
      if thrD >= 300 then
        call nearOW(thrX, thrY, 25)
        call nearAW(thrX, thrY, 25)
        htDw = ow + aw
        if thrD * 100 > htDw * 120 then
          htE = thrD
        end if
      end if
    end if
    psW = 0
    if psKnob = 1 then
      ' AS1: allied groups that mailed E (entering) or H (holding) within psFr of my group fight this fight with me
      psO = 0
      while psO < 8
        if bf(2048 + psO) > 0 and worldTick - bf(2048 + psO) <= 24 * 6 and bf(2048 + 8 + psO) >= 2 and bf(2048 + 8 + psO) <= 3 then
          if distance(bf(2048 + 40 + psO), bf(2048 + 48 + psO), gcx, gcy) <= psFr then
            psW = psW + bf(2048 + 32 + psO)
          end if
        end if
        psO = psO + 1
      wend
    end if
    if bf(2761) = 2 then
      bf(2767) = noGh
      noGh = 1
    end if
    call nearEW(gcx, gcy, 12)
    if bf(2761) = 2 then
      noGh = bf(2767)
    end if
    call nearAW(gcx, gcy, 12)
    if aw < psW then
      aw = psW
    end if
    why$ = ""
    if nw * 100 > (gW + aw) * advOut then
      why$ = "outweighed"
    elseif htE >= 300 and defGo = 1 and thrW * 100 > homeW * 120 and htE * 100 >= gW * htR then
      why$ = "home threat"
    elseif gW * 100 < lW * 40 then
      why$ = "group spent"
      if fsKnob = 1 then
        fsN = nw
        fsA = aw
        call nearEW(gTx, gTy, fsR)
        fsE = nw
        call nearEW(gcx, gcy, fsR)
        if nw > fsE then
          fsE = nw
        end if
        ' killed a 'not spent' group with no enemy unit in sight)
        jj = 0
        while jj < 16
          if bf(688 + jj) > 0 then
            if aqKnob = 1 then
              ' AQ1: a tower counts only within its range (7) + 2 of my group
              if distance(bf(656 + jj), bf(672 + jj), gcx, gcy) <= aqTr then
                fsE = fsE + twWt
              end if
            elseif distance(bf(656 + jj), bf(672 + jj), gcx, gcy) <= 12 or distance(bf(656 + jj), bf(672 + jj), gTx, gTy) <= 12 then
              fsE = fsE + twWt
            end if
          end if
          jj = jj + 1
        wend
        call nearAW(gcx, gcy, fsR)
        if mzKnob = 1 then
          ' AP2: allies only staged near me (mail 'S') are not in this fight
          mzO = 0
          while mzO < 8
            if bf(2048 + mzO) > 0 and worldTick - bf(2048 + mzO) <= 24 * 6 and bf(2048 + 8 + mzO) = 1 then
              if distance(bf(2048 + 40 + mzO), bf(2048 + 48 + mzO), gcx, gcy) <= fsR + 10 then
                aw = aw - bf(2048 + 32 + mzO)
              end if
            end if
            mzO = mzO + 1
          wend
          if aw < 0 then
            aw = 0
          end if
        end if
        if aw < psW then
          aw = psW
        end if
        egO = fsOd
        if (egKnob = 1 and worldTick >= 24 * egT) or ayKnob = 1 then
          egO = egOd
        end if
        if (gW + aw) * 100 >= fsE * egO then
          why$ = ""
          if worldTick - fsT >= 24 * 10 then
            fsT = worldTick
            call note("attack", "not spent: group w" + str$(gW) + " of " + str$(lW) + " + allies w" + str$(aw) + " vs foe+towers w" + str$(fsE) + " near target " + str$(gTx) + "," + str$(gTy), "")
          end if
        end if
        if aqKnob = 1 and why$ <> "" then
          ' AQ1 won field: the enemy units seen at my group are (nearly) all dead, only towers/ghosts keep the pooled
          ' odds low -> siege hold just outside the target's tower range instead of turning home, up to aqMx s
          aqE = 0
          psD = 14
          if psKnob = 1 then
            psD = psSr
          end if
          jj = 0
          while jj < eCn
            if distance(eCx(jj), eCy(jj), gcx, gcy) <= psD then
              aqE = aqE + eCw(jj)
            end if
            jj = jj + 1
          wend
          psH = 0
          if psKnob = 1 and psW > 0 and (gW + psW) >= aqE then
            ' AS1: a team fight at even pooled odds holds together instead of three separate retreats
            psH = 1
          end if
          if auKnob = 1 and psH = 0 and aqT > 0 and worldTick - aqT < 24 * aqMx then
            ' AU5: a running siege hold stays while my group + the allies on the field (fsR, staged left out) still
            ' hold the seen foe at auHy% - one bar, no hold-then-'spent' flip 1 s later
            auA = psW
            if aw > auA then
              auA = aw
            end if
            if (gW + auA) * 100 >= aqE * auHy then
              psH = 1
            end if
          end if
          if (aqE * 100 <= (gW + psW) * aqLo or psH = 1) and gW >= aqMin and (aqT = 0 or worldTick - aqT < 24 * aqMx) then
            why$ = ""
            if aqT = 0 then
              aqT = worldTick
              aqD = distance(gcx, gcy, gTx, gTy)
              aqX = gcx
              aqY = gcy
              if aqD > 11 then
                aqX = gTx + ((gcx - gTx) * 11) \ aqD
                aqY = gTy + ((gcy - gTy) * 11) \ aqD
              end if
              call openSpot(aqX, aqY, 3)
              aqX = osX
              aqY = osY
              call note("attack", "won field: siege hold at " + str$(aqX) + "," + str$(aqY) + " seen foe w" + str$(aqE) + " group w" + str$(gW) + " of " + str$(lW) + " + allies w" + str$(aw) + " pool w" + str$(psW) + " team " + str$(psH) + " vs foe+towers w" + str$(fsE) + " target " + str$(gTx) + "," + str$(gTy), "")
            end if
            lTx = aqX
            lTy = aqY
            if psKnob = 1 and mzKnob = 1 and worldTick - mzLs >= 24 * 3 then
              call mzSend("H", gTx, gTy, gcx, gcy, gW)
            end if
          end if
        end if
        nw = fsN
        aw = fsA
      end if
      if pcKnob = 1 then
        j = 0
        while j < nCat
          if distance(catX(j), catY(j), gcx, gcy) <= 10 then
            why$ = ""
            j = nCat
          end if
          j = j + 1
        wend
      end if
    end if
    if pkKnob = 1 and ptKnob = 1 and ptHt > 0 and worldTick - ptHt >= 24 * hfMax then
      ' AE1: the hold-forward timer runs every tick, not only while the old target is in sight
      ptAb = 1
    end if
    if why$ = "" and ptAb = 1 then
      why$ = "no target at odds"
    end if
    if clKnob = 1 and zclL = 1 and zclT > 0 and worldTick - zclT <= 24 * 6 and why$ <> "home threat" then
      why$ = ""
    end if
    if xtKnob = 1 then
      ' AW2: 10-s exchange trend of the launched group: my weight lost (streams added back) vs the foe weight gone
      ' near it; losing >= xtR% while not outweighed -> the group goes onto the nearest Catapult (else tower) for xtW s
      xtSn = nw
      xtSa = aw
      if xtN <> nLaunch or xtT = 0 then
        xtN = nLaunch
        xtT = worldTick
        xtG = gW
        xtL = lW
        call nearEW(gcx, gcy, xtRd)
        xtE = nw
        xtU = 0
      elseif worldTick - xtT >= 24 * xtW then
        xtLo = xtG + (lW - xtL) - gW
        if xtLo < 0 then
          xtLo = 0
        end if
        call nearEW(gcx, gcy, xtRd)
        xtFe = nw
        xtFo = xtE - xtFe
        if xtFo < 0 then
          xtFo = 0
        end if
        call nearAW(gcx, gcy, xtRd)
        if xtLo >= xtMin and xtLo * 100 >= xtFo * xtR and (gW + aw) >= xtFe and worldTick >= xtU then
          xtB = -1
          xtD = 999
          xtK = 0
          while xtK < nCat
            if distance(catX(xtK), catY(xtK), gcx, gcy) < xtD and distance(catX(xtK), catY(xtK), gcx, gcy) <= xtRd + 6 then
              xtD = distance(catX(xtK), catY(xtK), gcx, gcy)
              xtB = xtK
            end if
            xtK = xtK + 1
          wend
          if xtB >= 0 then
            xtX = catX(xtB)
            xtY = catY(xtB)
            xtU = worldTick + 24 * xtW
            call note("attack", "exchange lost w" + str$(xtLo) + " for w" + str$(xtFo) + " in " + str$(xtW) + " s -> catapult at " + str$(xtX) + "," + str$(xtY) + " group w" + str$(gW) + " allies w" + str$(aw) + " foe w" + str$(xtFe), "")
          else
            xtK = 0
            while xtK < 16
              if bf(688 + xtK) > 0 and distance(bf(656 + xtK), bf(672 + xtK), gcx, gcy) < xtD and distance(bf(656 + xtK), bf(672 + xtK), gcx, gcy) <= xtRd then
                xtD = distance(bf(656 + xtK), bf(672 + xtK), gcx, gcy)
                xtB = xtK
              end if
              xtK = xtK + 1
            wend
            if xtB >= 0 then
              xtX = bf(656 + xtB)
              xtY = bf(672 + xtB)
              xtU = worldTick + 24 * xtW
              call note("attack", "exchange lost w" + str$(xtLo) + " for w" + str$(xtFo) + " in " + str$(xtW) + " s -> tower at " + str$(xtX) + "," + str$(xtY) + " group w" + str$(gW) + " allies w" + str$(aw) + " foe w" + str$(xtFe), "")
            else
              call note("attack", "exchange lost w" + str$(xtLo) + " for w" + str$(xtFo) + " in " + str$(xtW) + " s, no catapult or tower near; group w" + str$(gW) + " foe w" + str$(xtFe), "")
            end if
          end if
        end if
        xtT = worldTick
        xtG = gW
        xtL = lW
        xtE = xtFe
      end if
      if xtU > worldTick then
        ' follow the Catapult if it is still known (it moves); the dive code sends divers too
        xtD = 6
        xtK = 0
        while xtK < nCat
          if distance(catX(xtK), catY(xtK), xtX, xtY) <= xtD then
            xtD = distance(catX(xtK), catY(xtK), xtX, xtY)
            xtB = xtK
          end if
          xtK = xtK + 1
        wend
        if xtD < 6 then
          xtX = catX(xtB)
          xtY = catY(xtB)
        end if
        if why$ = "group spent" then
          why$ = ""
        end if
        if why$ = "" then
          lTx = xtX
          lTy = xtY
        end if
      end if
      nw = xtSn
      aw = xtSa
    end if
    if bf(2761) >= 1 and gW >= 300 and (why$ = "outweighed" or why$ = "group spent") then
      ' aim 30 (James 07:5x 12-05): commit. Abort only on a dramatic change: the foe near the group outweighs the
      ' group + allies there bf(2764)/100 x, or everything I can bring (+ stream + hold) 1.5 x. Else keep going and
      ' send the rear (hold) forward to the group.
      bf(2768) = 0
      if nw * 100 <= (gW + aw) * bf(2764) and nw * 100 <= (gW + aw + sfW + hW) * 150 then
        bf(2768) = 1
      end if
      if bf(2761) >= 3 then
        ' spent group the foe near does not outweigh, or a near-even fight the rear + stream can tip 1.3x
        bf(2768) = 0
        if nw <= gW + aw or (nw * 100 <= (gW + aw) * 135 and (gW + aw + sfW + hW) * 100 >= nw * 130) then
          bf(2768) = 1
        end if
      end if
      if bf(2761) >= 4 and bf(2768) = 0 and sfW * 100 >= gW * 30 and (gW + aw + sfW + hW) * 100 >= nw * 130 then
        ' ckKnob 4: fall back on the stream (and call the rear) instead of going home
        if distance(gcx, gcy, bf(2765) \ sfW, bf(2766) \ sfW) > 10 and distance(gcx, gcy, bf(2765) \ sfW, bf(2766) \ sfW) <= 35 then
          bf(2768) = 2
        end if
      end if
      if bf(2761) >= 4 and bf(2768) = 0 and worldTick - bf(2762) <= 24 * 20 and nw * 100 < bf(2771) * 150 and (gW + aw + sfW + hW) >= nw then
        ' CA1: a fresh commit holds unless the foe grew 1.5x over its snapshot (bf 2771)
        bf(2768) = 3
      end if
      if bf(2768) >= 1 then
        if worldTick - bf(2762) > 24 * 20 or (bf(2768) = 1 and nw > bf(2771)) then
          bf(2771) = nw
        end if
        bf(2762) = worldTick
        if worldTick - bf(2763) >= 24 * 10 then
          bf(2763) = worldTick
          call note("attack", "commit: not " + why$ + " at " + str$(gcx) + "," + str$(gcy) + " foe near w" + str$(nw) + " group w" + str$(gW) + " of " + str$(lW) + " allies w" + str$(aw) + " stream w" + str$(sfW) + " rear w" + str$(hW) + " -> rear forward c" + str$(bf(2768)), "")
        end if
        why$ = ""
        if bf(2761) >= 2 and aw * 2 < gW and nw * 10 > gW * 12 and sfW + hW > 0 then
          lTx = gcx
          lTy = gcy
        end if
        if bf(2768) = 2 then
          lTx = bf(2765) \ sfW
          lTy = bf(2766) \ sfW
        end if
      end if
    end if
    if fzKnob >= 1 and why$ <> "" and why$ <> "home threat" and worldTick >= 24 * fzT and mzKnob = 1 then
      ' finish mode: merge with the heaviest fresh allied group instead of going home
      fzB = -1
      fzBw = fzMw - 1
      fzO = 0
      if bf(2772) = 1 then
        call nearestEB(gcx, gcy)
        if zebD <= 20 and zebX > 0 and nw * 100 <= (gW + aw) * 120 then
          lTx = zebX
          lTy = zebY
          fzO = 8
          if worldTick - fzLg >= 24 * 10 then
            fzLg = worldTick
            call note("attack", "finish: not " + why$ + ", stay at base " + str$(zebX) + "," + str$(zebY) + " group w" + str$(gW) + " allies w" + str$(aw) + " foe near w" + str$(nw), "")
          end if
          why$ = ""
        end if
      end if
      while fzO < 8
        if bf(2048 + fzO) > 0 and worldTick - bf(2048 + fzO) <= 24 * fzFr and bf(2048 + 8 + fzO) >= 1 and bf(2048 + 8 + fzO) <= 4 then
          fzD = 1
          if fzKnob = 2 then
            ' 413 BG2: only allies near me or near my finish lock
            fzD = 0
            if distance(gcx, gcy, bf(2048 + 40 + fzO), bf(2048 + 48 + fzO)) <= 40 then
              fzD = 1
            end if
            if fkX > 0 then
              if distance(fkX, fkY, bf(2048 + 40 + fzO), bf(2048 + 48 + fzO)) <= 40 then
                fzD = 1
              end if
            end if
          end if
          if bf(2048 + 32 + fzO) > fzBw and fzD = 1 then
            fzBw = bf(2048 + 32 + fzO)
            fzB = fzO
          end if
        end if
        fzO = fzO + 1
      wend
      if fzB >= 0 then
        fzD = distance(gcx, gcy, bf(2048 + 40 + fzB), bf(2048 + 48 + fzB))
        if fzD > fzR then
          lTx = bf(2048 + 40 + fzB)
          lTy = bf(2048 + 48 + fzB)
        else
          lTx = bf(2048 + 16 + fzB)
          lTy = bf(2048 + 24 + fzB)
        end if
        if worldTick - fzLg >= 24 * 10 then
          fzLg = worldTick
          call note("attack", "finish: not " + why$ + ", merge with p" + str$(fzB) + " w" + str$(fzBw) + " at " + str$(bf(2048 + 40 + fzB)) + "," + str$(bf(2048 + 48 + fzB)) + " dist " + str$(fzD) + " -> " + str$(lTx) + "," + str$(lTy) + " group w" + str$(gW) + " foe near w" + str$(nw), "")
        end if
        why$ = ""
      end if
    end if
    if why$ <> "" then
      launched = 0
      aqT = 0
      relaunchAt = worldTick + 24 * 45
      if pkKnob = 1 and why$ = "no target at odds" then
        relaunchAt = worldTick + 24 * 10
      end if
      if fzKnob >= 1 and worldTick >= 24 * fzT then
        relaunchAt = worldTick + 24 * 10
      end if
      call note("attack", "abort " + why$ + " at " + str$(gcx) + "," + str$(gcy) + " foe near w" + str$(nw) + " group w" + str$(gW) + " of " + str$(lW) + " home threat w" + str$(thrW) + " seen w" + str$(thrD) + " guard w" + str$(htDw) + " pool w" + str$(psW) + " allies w" + str$(aw) + " nAl " + str$(nAl), "")
    end if
  end if
  ' 386 step 4: finishing flow: blocks from the hold stream to the launched group; arrivals join it
  if fnKnob = 1 and launched = 1 then
    fnN = 0
    fnW = 0
    fnJ = 0
    fnGo = 0
    if (worldTick >= 24 * fnT and foodUsed >= fnFd and thrW = 0 and hN >= fnBlk and (helpGo = 0 or hpDet = 1)) or (bf(2762) = worldTick and worldTick > 0 and thrW = 0 and hN >= 1) then
      fnGo = 1
      if gdKnob = 1 and bf(2762) <> worldTick then
        call nearEW(gcx, gcy, 12)
        call nearAW(gcx, gcy, 12)
        if isKnob = 0 then
          if gW * 100 < lW * 50 or nw * 100 > (gW + aw) * 100 then
            fnGo = 0
          end if
        else
          ' v2.2.63 (413 AR3): a bled group still gets blocks while its local pool has odds >= 2; a big idle hold
          ' (isN+ units) goes unless even group + allies + the whole hold are outweighed there
          if hN >= isN then
            if nw * 100 > (gW + aw + hW) * 100 then
              fnGo = 0
            end if
          elseif (gW * 100 < lW * 50 and (gW + aw) * 100 < nw * 200) or nw * 100 > (gW + aw) * 100 then
            fnGo = 0
          end if
        end if
      end if
    end if
    i = 0
    while i < ownUnits + ownBuildings and i < obsCount
      if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and obsId(i) <> watchId and obsId(i) <> scoutId then
        id = obsId(i) mod 4096
        if atk(id) = 0 - nLaunch and distance(obsX(i), obsY(i), gcx, gcy) <= 10 then
          atk(id) = nLaunch
          lW = lW + uw(obsSub(i) mod 10)
          fnJ = fnJ + 1
        elseif fnGo = 1 and atk(id) <> nLaunch and atk(id) <> 0 - nLaunch and distance(obsX(i), obsY(i), holdX, holdY) <= 10 then
          if helpOn = 0 or hlp(id) <> helpId then
            atk(id) = 0 - nLaunch
            fnN = fnN + 1
            fnW = fnW + uw(obsSub(i) mod 10)
          end if
        end if
      end if
      i = i + 1
    wend
    if fnN > 0 or (fnJ > 0 and worldTick - fnS > 24 * 20) then
      fnS = worldTick
      call note("finish", "block n" + str$(fnN) + " w" + str$(fnW) + " to group " + str$(nLaunch) + " at " + str$(gcx) + "," + str$(gcy) + " (group w" + str$(gW) + "); joined " + str$(fnJ), "")
    end if
  end if
  ' siege (376): a Catapult is in play within 16 of the group centre, the hold or any of my Halls; every unit within 16
  ' of one dives its nearest in play (max 5 divers each, Knights up to 8). catId(12+j) = in play, catId(24+j) = divers
  cT = -1
  j = 0
  while j < nCat
    catId(12 + j) = 0
    catId(24 + j) = 0
    if pcKnob = 1 or distance(catX(j), catY(j), gcx, gcy) <= dvR or distance(catX(j), catY(j), holdX, holdY) <= dvR then
      catId(12 + j) = 1
    end if
    h = 0
    while h < nH and catId(12 + j) = 0
      if distance(catX(j), catY(j), ownHx(h), ownHy(h)) <= dvR then
        catId(12 + j) = 1
      end if
      h = h + 1
    wend
    if catId(12 + j) = 1 and dvGate = 1 then
      call nearOW(catX(j), catY(j), 16)
      call nearEW(catX(j), catY(j), 10)
      if ow < dvMin then
        catId(12 + j) = 0
        if worldTick - dvNoT > 24 * 30 then
          dvNoT = worldTick
          call note("siege", "catapult at " + str$(catX(j)) + "," + str$(catY(j)) + " not dived: ours w" + str$(ow) + " foe w" + str$(nw), "")
        end if
      end if
    end if
    if catId(12 + j) = 1 and cT < 0 then
      cT = j
    end if
    j = j + 1
  wend
  ' 410: Catapult cluster (clKnob)
  zclGo = 0
  if clKnob = 1 and nCat >= clMin then
    zclBn = 0
    zclB = 0
    j = 0
    while j < nCat
      zclN = 0
      zk = 0
      while zk < nCat
        if distance(catX(j), catY(j), catX(zk), catY(zk)) <= clR then
          zclN = zclN + 1
        end if
        zk = zk + 1
      wend
      if zclN > zclBn then
        zclBn = zclN
        zclB = j
      end if
      j = j + 1
    wend
    if zclBn >= clMin then
      zclSx = 0
      zclSy = 0
      zk = 0
      while zk < nCat
        if distance(catX(zclB), catY(zclB), catX(zk), catY(zk)) <= clR then
          zclSx = zclSx + catX(zk)
          zclSy = zclSy + catY(zk)
        end if
        zk = zk + 1
      wend
      zclNx = zclSx \ zclBn
      zclNy = zclSy \ zclBn
      zclNl = 0
      zclNh = 0
      zclNd = 0
      if launched = 1 and distance(zclNx, zclNy, gcx, gcy) <= clNear then
        zclNl = 1
      end if
      if helpGo = 1 and (distance(zclNx, zclNy, hpX, hpY) <= clNear + 10 or distance(zclNx, zclNy, spX, spY) <= clNear) then
        zclNh = 1
      end if
      if distance(zclNx, zclNy, holdX, holdY) <= clNear then
        zclNd = 1
      end if
      if zclNl + zclNh + zclNd > 0 then
        if worldTick - zclT > 24 * 20 then
          call note("siege", "catapult cluster n" + str$(zclBn) + " at " + str$(zclNx) + "," + str$(zclNy) + " -> group L" + str$(zclNl) + " H" + str$(zclNh) + " D" + str$(zclNd), "")
        end if
        zclT = worldTick
        zclX = zclNx
        zclY = zclNy
        zclL = zclNl
        zclH = zclNh
        zclD = zclNd
      end if
    end if
  end if
  if clKnob = 1 and zclT > 0 and worldTick - zclT <= 24 * 6 then
    zclGo = 1
  end if
  ' c5 siege reflex (c4 review Q4: 53 units stood in tower + Catapult range, lost 45 for 7): an enemy tower within
  ' 9 of the group / hold point is either taken down (enough of us there) or stepped away from
  twN = -1
  twGo = 0
  twDiv = 0
  j = 0
  while j < nTw and twN < 0
    if distance(twX(j), twY(j), gcx, gcy) <= 11 or distance(twX(j), twY(j), holdX, holdY) <= 11 then
      twN = j
    end if
    j = j + 1
  wend
  if twN >= 0 then
    call nearEW(twX(twN), twY(twN), 10)
    call nearOW(twX(twN), twY(twN), 12)
    if ow * 100 >= (nw + 300) * 130 then
      twGo = 1
    end if
    if worldTick - siegeT > 24 * 30 then
      siegeT = worldTick
      call note("siege", "tower at " + str$(twX(twN)) + "," + str$(twY(twN)) + " ours near w" + str$(ow) + " foe w" + str$(nw) + " -> " + str$(twGo), "")
    end if
  end if
  bf(2755) = 0
  if bf(2754) >= 1 and launched = 1 and (bf(2754) = 1 or worldTick >= 24 * fkT) then
    cpD = 16
    j = 0
    while j < obsCount
      if obsKind(j) = 1 and obsSub(j) = HallKind and obsOwner(j) >= 0 then
        if relation(obsOwner(j)) = 2 then
          dd = distance(obsX(j), obsY(j), gcx, gcy)
          if dd < cpD then
            jj = 0
            while jj < nTw and dd < cpD
              if distance(twX(jj), twY(jj), obsX(j), obsY(j)) <= 9 then
                dd = 99
              end if
              jj = jj + 1
            wend
            if dd < cpD then
              cpD = dd
              bf(2755) = obsId(j)
              bf(2756) = obsX(j)
              bf(2757) = obsY(j)
            end if
          end if
        end if
      end if
      j = j + 1
    wend
    if bf(2755) <> 0 and worldTick - bf(2758) > 24 * 20 then
      bf(2758) = worldTick
      call note("hallhit", "group at " + str$(gcx) + "," + str$(gcy) + " -> Hall " + str$(bf(2755)) + " at " + str$(bf(2756)) + "," + str$(bf(2757)), "")
    end if
  end if
  ' c6 354 (3005 draw, 3004 slow finish): attack-moving launched groups chased passing raiders 70-90 tiles back
  ' west, away from the last enemy base. Far (> 25) from the target with nothing that matters at the group (< 15% of
  ' it within 8), the group MARCHES (move); raiders are home defence's job. Near the target or in a fight: attack-move.
  lMove = 0
  if launched = 1 then
    if distance(gcx, gcy, lTx, lTy) > 25 then
      call nearEW(gcx, gcy, 8)
      if nw * 100 < gW * 15 then
        lMove = 1
      end if
    end if
  end if
  ' 376 step 5: spread slots: unit vector (x100) of the march, rows centred on the group
  zspK = 0
  if spKnob = 1 and launched = 1 then
    ' quantised to 8 directions, so slots (and orders) stay put while the centre moves
    zspDx = lTx - gcx
    zspDy = lTy - gcy
    zspSx = 1
    if zspDx < 0 then
      zspSx = -1
      zspDx = 0 - zspDx
    end if
    zspSy = 1
    if zspDy < 0 then
      zspSy = -1
      zspDy = 0 - zspDy
    end if
    if zspDx * 10 > zspDy * 24 then
      zspUx = 100 * zspSx
      zspUy = 0
    elseif zspDy * 10 > zspDx * 24 then
      zspUx = 0
      zspUy = 100 * zspSy
    else
      zspUx = 71 * zspSx
      zspUy = 71 * zspSy
    end if
    zspRows = (sn + spCols - 1) \ spCols
  end if
  ' orders
end if
' 403 work budget (wkKnob): the per-unit orders loop runs on half the units each decision (even ids at mod 12 = 0, odd
' ids at mod 12 = 6), so each unit still gets an order every 12 ticks but the peak per decision halves
if worldTick mod 12 = 0 or (wkKnob = 1 and worldTick mod 12 = 6) then
  ordPar = (worldTick \ 6) mod 2
  if worldTick mod 12 = 0 then
    divers = 0
  end if
  i = 0
  while i < ownUnits + ownBuildings and i < obsCount
    if obsKind(i) = 2 and obsOwner(i) = selfPlayer and obsSub(i) <> PeonKind and (wkKnob = 0 or (obsId(i) mod 2) = ordPar) then
      id = obsId(i)
      ux = obsX(i)
      uy = obsY(i)
      st = obsState(i)
      twd = 99
      if twN >= 0 then
        twd = distance(ux, uy, twX(twN), twY(twN))
      end if
      cj = -1
      if cT >= 0 and obsSub(i) <> CatapultKind then
        cdd = dvR + 1
        j = 0
        while j < nCat
          if catId(12 + j) = 1 then
            dd = distance(ux, uy, catX(j), catY(j))
            if dd < cdd and (catId(24 + j) < 5 or (obsSub(i) = KnightKind and catId(24 + j) < dvK) or (pcKnob = 1 and (obsSub(i) = KnightKind or catId(24 + j) < 8))) then
              cdd = dd
              cj = j
            end if
          end if
          j = j + 1
        wend
      end if
      cpT = 0
      cbN = 0
      if cpKnob = 1 and obsSub(i) = CatapultKind then
        ' 376 step 4: a tower within 10 first; else, with no enemy army of weight 300 within 8, the nearest enemy building within 9
        cpD = 99
        cbN = 0
        if cbKnob = 1 then
          j = 0
          while j < nCat
            dd = distance(ux, uy, catX(j), catY(j))
            if dd <= cbR and dd < cpD and catId(60 + j) = 0 then
              cpD = dd
              cpT = catId(j)
              cpX = catX(j)
              cpY = catY(j)
              cbN = 1
            end if
            j = j + 1
          wend
        end if
        j = 0
        while j < nTw and cbN = 0
          dd = distance(ux, uy, twX(j), twY(j))
          if dd <= 10 and dd < cpD then
            cpD = dd
            cpT = twId(j)
            cpX = twX(j)
            cpY = twY(j)
          end if
          j = j + 1
        wend
        if cpT = 0 then
          call nearEW(ux, uy, 8)
          if nw < 300 then
            j = 0
            while j < nEb
              dd = distance(ux, uy, bf(360 + j), bf(424 + j))
              if dd <= 9 and dd < cpD then
                cpD = dd
                cpT = bf(488 + j)
                cpX = bf(360 + j)
                cpY = bf(424 + j)
              end if
              j = j + 1
            wend
          end if
        end if
        ffN = 0
        if cpT <> 0 and ffKnob >= 1 then
          call ffNear(cpX, cpY)
          if ffN > 0 then
            if worldTick - ffS > 24 * 10 then
              ffS = worldTick
              call note("ffskip", "own catapult " + str$(id) + " holds shell on " + str$(cpT) + " at " + str$(cpX) + "," + str$(cpY) + ": friendly within " + str$(ffR) + " hf " + str$(ffKnob - 1 - cbN), "")
            end if
            ffC = ffC + 1
            if cbN = 1 then
              ffN = 0
            end if
            cpT = 0
            cbN = 0
          end if
        end if
        if ffKnob = 3 and ffN = 0 and cpT = 0 then
          ' while clear and nothing re-checked it): with no explicit shell this decision the Catapult keeps a running or
          ' auto-acquired one, so with no enemy army within 8, hold fire while any enemy building within 10 has a
          ' friendly within ffR of it (nw is saved in bf(2752))
          bf(2752) = nw
          call nearEW(ux, uy, 8)
          if nw < 300 then
            ' the engine auto-acquires the nearest: only the nearest enemy building within 10 counts (bf(2753) = its slot)
            cpD = 11
            bf(2753) = -1
            j = 0
            while j < nEb
              dd = distance(ux, uy, bf(360 + j), bf(424 + j))
              if dd < cpD then
                cpD = dd
                bf(2753) = j
              end if
              j = j + 1
            wend
            if bf(2753) >= 0 then
              call ffNear(bf(360 + bf(2753)), bf(424 + bf(2753)))
            end if
            if ffN > 0 and bf(2710 + (id mod 40)) = 0 and worldTick - ffS > 24 * 10 then
              ffS = worldTick
              call note("ffskip", "own catapult " + str$(id) + " holds running shell: friendly by building " + str$(bf(488 + bf(2753))), "")
            end if
          end if
          nw = bf(2752)
        end if
        if ffKnob >= 2 then
          ' checks friendlies around the building's centre tile but lands on its origin tile, so melee on the
          ' origin side are hit. On a skipped building shell the Catapult holds fire (also drops a pending stone)
          ' until no friendly is near its building target; bf(2710 + id mod 40) = 1 while held.
          if ffN > 0 and bf(2710 + (id mod 40)) = 0 then
            dr = setHoldFire(id, 1)
            bf(2710 + (id mod 40)) = 1
          elseif ffN = 0 and bf(2710 + (id mod 40)) = 1 then
            dr = setHoldFire(id, 0)
            bf(2710 + (id mod 40)) = 0
          end if
        end if
        if cbN = 1 then
          nCb = nCb + 1
        end if
        if cpT <> 0 and worldTick - cpS > 24 * 30 then
          cpS = worldTick
          call note("siege", "own catapult " + str$(id) + " shells " + str$(cpT) + " at range " + str$(cpD), "")
        end if
      end if
      if watchOn = 1 and watchId = 0 and scoutMode >= 2 and hN >= 8 and obsSub(i) = SoldierKind and atk(id mod 4096) <> nLaunch and hnt(id mod 4096) <> huntId then
        watchId = id
        call note("watch", "soldier " + str$(id) + " to the outer choke " + str$(lwHx) + "," + str$(lwHy), "")
      end if
      if watchOn = 2 and watchId = 0 and worldTick >= 24 * 720 and aN >= 20 and (obsSub(i) = KnightKind or obsSub(i) = SoldierKind) and atk(id mod 4096) <> nLaunch then
        ' until 1196): from 12:00 one hold unit tours the gold mines out of sight longest (finish scout); a Hall it
        ' sees enters the Hall memory and the finish lock (fkKnob) takes it. watchOn 2 = this, watchId = the unit
        watchId = id
        wchBk = 0
        call note("fscout", "unit " + str$(id) + " kind " + str$(obsSub(i)) + " tours stale mines", "")
      end if
      if id = scoutId and scoutMode = 1 then
        dr = 0
      elseif id = watchId and watchOn = 2 then
        ' wchBk = mine slot + 1 of the current leg; a new leg when that mine was seen in the last fmQ s
        if wchBk > 0 then
          if distance(ux, uy, bf(2472 + (wchBk - 1) * 3), bf(2473 + (wchBk - 1) * 3)) <= 4 then
            ' reached (a dry mine is no longer in the memory scan): counts as seen
            bf(2474 + (wchBk - 1) * 3) = worldTick
          end if
          if worldTick - bf(2474 + (wchBk - 1) * 3) < 24 * fmQ then
            wchBk = 0
          end if
        end if
        if wchBk = 0 then
          fmV = 99999
          fmI = 0
          while fmI < 48
            fkE = 0
            if bf(2472 + fmI * 3) > 0 and worldTick - bf(2474 + fmI * 3) >= 24 * fmQ then
              ' a mine by a remembered enemy Hall or a live seat's start is known ground (the finish lock goes there);
              fmJ = 0
              while fmJ < 24 and fkE = 0
                if bf(2370 + fmJ * 4) > 0 and distance(bf(2368 + fmJ * 4), bf(2369 + fmJ * 4), bf(2472 + fmI * 3), bf(2473 + fmI * 3)) <= 12 then
                  fkE = 1
                end if
                fmJ = fmJ + 1
              wend
              fmJ = 0
              while fmJ < 8 and fkE = 0
                if bf(2464 + fmJ) = 1 and bf(1024 + fmJ) > 0 and distance(bf(1024 + fmJ), bf(1032 + fmJ), bf(2472 + fmI * 3), bf(2473 + fmI * 3)) <= 12 then
                  fkE = 1
                end if
                fmJ = fmJ + 1
              wend
            end if
            if fkE = 0 and bf(2472 + fmI * 3) > 0 and worldTick - bf(2474 + fmI * 3) >= 24 * fmQ then
              ' nearest, minus a tile per 2 s out of sight
              fkE = distance(bf(2472 + fmI * 3), bf(2473 + fmI * 3), ux, uy) - (worldTick - bf(2474 + fmI * 3)) \ 48
              if fkE < fmV then
                fmV = fkE
                wchBk = fmI + 1
              end if
            end if
            fmI = fmI + 1
          wend
          if wchBk > 0 then
            call note("fscout", "unit " + str$(id) + " at " + str$(ux) + "," + str$(uy) + " -> mine " + str$(bf(2472 + (wchBk - 1) * 3)) + "," + str$(bf(2473 + (wchBk - 1) * 3)) + " unseen " + str$((worldTick - bf(2474 + (wchBk - 1) * 3)) \ 24) + " s", "")
          end if
        end if
        if wchBk > 0 then
          call order(id, bf(2472 + (wchBk - 1) * 3), bf(2473 + (wchBk - 1) * 3), 0)
        else
          call order(id, holdX, holdY, 0)
        end if
      elseif id = watchId then
        call nearEW(ux, uy, 6)
        if nw >= 300 then
          wchBk = 1
        elseif otKnob = 1 and wchBk = 1 then
          call nearEW(ux, uy, 10)
          if nw = 0 then
            wchBk = 0
          end if
        else
          wchBk = 0
        end if
        if wchBk = 1 then
          call order(id, holdX, holdY, 0)
        else
          call order(id, lwHx, lwHy, 0)
        end if
      elseif cpT <> 0 and (defGo = 0 or thrW < 200 or cbN = 1) then
        call atkOrd(id, cpT)
      elseif cj >= 0 then
        if catId(60 + cj) = 1 then
          call order(id, catX(cj), catY(cj), 0)
        else
          call atkOrd(id, catId(cj))
        end if
        catId(24 + cj) = catId(24 + cj) + 1
        divers = divers + 1
        if worldTick - siegeT > 24 * 30 then
          siegeT = worldTick
          call note("siege", "catapult at " + str$(catX(cj)) + "," + str$(catY(cj)) + " dived (" + str$(nCat) + " seen, " + str$(cmN) + " remembered)", "")
        end if
      elseif zclGo = 1 and obsSub(i) <> CatapultKind and ((zclL = 1 and atk(id mod 4096) = nLaunch) or (zclH = 1 and helpGo = 1 and hlp(id mod 4096) = helpId) or (zclD = 1 and atk(id mod 4096) <> nLaunch and distance(ux, uy, holdX, holdY) <= 24)) then
        call order(id, zclX, zclY, 1)
      elseif twd <= 9 and twGo = 1 and twDiv < 14 then
        if twN >= 0 then
          call atkOrd(id, twId(twN))
        end if
        twDiv = twDiv + 1
      elseif twd <= 9 and twGo = 0 and atk(id mod 4096) <> nLaunch then
        call order(id, holdX, holdY, 0)
      elseif defGo = 1 and fallB = 1 and atk(id mod 4096) <> nLaunch then
        call order(id, g0x, g0y, 1)
      elseif dgOn = 1 and distance(ux, uy, thrX, thrY) > 10 and (thrW >= 200 or distance(ux, uy, thrX, thrY) <= 30) and atk(id mod 4096) <> nLaunch then
        call order(id, dgX, dgY, 1)
      elseif defGo = 1 and (thrW >= 200 or distance(ux, uy, thrX, thrY) <= 30) and atk(id mod 4096) <> nLaunch then
        call order(id, thrX, thrY, 1)
      elseif defGo = 1 and thrW >= 300 and (atk(id mod 4096) <> nLaunch or distance(ux, uy, thrX, thrY) <= 30) then
        ' c6 354 (3005 draw: 2-9 raiders pulled three launched armies 100+ tiles home): a launched unit answers a
        ' home threat only from within 30; a threat worth aborting for ends the launch above ('home threat')
        call order(id, thrX, thrY, 1)
      elseif thrW > 0 and defGo = 0 and atk(id mod 4096) <> nLaunch then
        call order(id, g0x, g0y, 1)
      elseif launched = 1 and fnKnob = 1 and atk(id mod 4096) = 0 - nLaunch then
        call order(id, gcx, gcy, 1)
      elseif launched = 1 and atk(id mod 4096) = nLaunch then
        bf(2759) = 0
        if bf(2755) <> 0 and obsSub(i) <> CatapultKind and twd > 9 then
          if distance(ux, uy, bf(2756), bf(2757)) <= 15 then
            call nearEW(ux, uy, 5)
            if nw = 0 then
              bf(2759) = 1
            end if
          end if
        end if
        if bf(2759) = 1 then
          call atkOrd(id, bf(2755))
        else
        lmU = lMove
        if lMove = 1 and fbKnob = 1 then
          ' 376 step 3: fight back on the march: a marching unit with an enemy within 6 of it attack-moves
          call nearEW(ux, uy, 6)
          if nw > 0 then
            lmU = 0
            nFb = nFb + 1
          end if
        end if
        if spKnob = 1 then
          ' lateral (across the march) and back offsets of my slot, in tiles
          zspC = (zspK mod spCols) * 2 - (spCols - 1)
          zspR = (zspK \ spCols) * 2 - (zspRows - 1)
          zspK = zspK + 1
          zspOx = (0 - zspUy * zspC * spGap \ 2 - zspUx * zspR * spGap \ 2) \ 100
          zspOy = (zspUx * zspC * spGap \ 2 - zspUy * zspR * spGap \ 2) \ 100
          if distance(ux, uy, gcx + zspOx, gcy + zspOy) > 8 and bf(2750) = 0 then
            zspX = gcx + zspOx
            zspY = gcy + zspOy
          else
            zspX = lTx + zspOx
            zspY = lTy + zspOy
          end if
          if zspX < 2 or zspY < 2 or zspX >= mapSize - 2 or zspY >= mapSize - 2 then
            zspX = lTx
            zspY = lTy
          elseif tilePassable(zspX, zspY) = 0 then
            zspX = lTx
            zspY = lTy
          else
            nSp = nSp + 1
          end if
          call order(id, zspX, zspY, 1 - lmU)
        elseif distance(ux, uy, gcx, gcy) > 8 then
          ' the group keeps together: stragglers close on its centre
          call order(id, gcx, gcy, 1 - lmU)
        else
          call order(id, lTx, lTy, 1 - lmU)
        end if
        end if
      elseif huntOn = 1 and hnt(id mod 4096) = huntId then
        call order(id, huX, huY, 1)
      elseif helpGo = 1 and hlp(id mod 4096) = helpId and hpStg = 1 then
        call order(id, spX, spY, 1)
      elseif helpGo = 1 and hlp(id mod 4096) = helpId then
        call order(id, hpX, hpY, 1)
      else
        call order(id, holdX, holdY, 1)
      end if
    end if
    i = i + 1
  wend
end if

if worldTick mod 1440 = 0 then
  print "S " + str$(worldTick \ 24) + " g" + str$(gold) + " w" + str$(wood) + " f" + str$(foodUsed) + "/" + str$(foodCap) + " p" + str$(peons) + " gp" + str$(goldPeons) + " wp" + str$(woodPeons) + "/" + str$(woodWant) + " a" + str$(army) + " w" + str$(armyW) + " bar" + str$(barracksCount) + "/" + str$(barracksDone) + " busy" + str$(barBusy) + " sm" + str$(smithDone) + " st" + str$(stablesDone) + " r" + str$(researchLevel(ResEdges)) + str$(researchLevel(ResPlating)) + " halls" + str$(hallsDone) + " plan " + plan$ + " est" + str$(estFoe) + " L" + str$(launched) + " ord" + str$(nOrd) + " hN" + str$(hN) + " aN" + str$(aN) + " gR" + str$(gRatio) + " eL" + str$(estLane) + " thr" + str$(thrW) + " hG" + str$(helpGo) + str$(hpDet) + " gO" + str$(gathOk) + " fb" + str$(nFb) + " cb" + str$(nCb) + " sp" + str$(nSp) + " os" + str$(nOrdS)
end if
