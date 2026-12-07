dim pcvData(96)
' team5 fin: rivals left = enemies only; pocket drop-off priced by the engine (runs/team5/patch_fin.py).
' lane6 def: raid defence and group march against every rival (runs/lane6/patch_def.py).
' lane6 pos: Battle Map start halls from the mine ids (runs/lane6/patch_pos.py).
' endgame2 hold: late, the njP hold asks at most gkHoldPct % of the army at home (runs/endgame2/patch_hold.py).
' endgame2 known: a target with no known standing hall yields to a rival with one (runs/endgame2/patch_known.py).
' endgame egdef: raid defence against any rival while the Catapults march (runs/endgame/patch_egdef.py).
' endgame eg: late group march, Catapults march with few rivals (runs/endgame/patch_eg.py).
' army2 cp: Catapults that guard home (runs/army2/patch_cp.py).
' f2mctko: c9sfl + second front at f2Army (runs/order/patch_front2.py).
' nightjar defence (runs/nightjar/patch_nj.py): K3def's home defence, only while the researched-Knight rival lives.
' aaron v8 first (runs/aaron8/patch_a8.py): the rival with a far Town Hall at tick 2 is the target while it lives.
' c9sf: eco2's economy core (globals "ec*") with conq1g's army (globals "mx*").
' Food comes from extra Town Halls, not Farms: 10 food for 400 gold and 400 wood,
' and every hall is a drop-off and keeps us alive when another hall falls.
' A hall beside the second mine doubles gold; banked gold orders more Barracks.
' The first food hall stands beside home; later ones stand 12 tiles out in six
' directions, so a raid on one leaves the others (rushb6 places its halls 9 to 18 out).
' Diplomacy is off in the league: everyone is at war from tick 0.
' Only the last player alive wins, so the army razes one rival hall after another.

dim ecPid(48)
dim ecRole(48)
dim ecTree(48)
dim ecNeed(48)
dim ecSeen(48)
dim ecAt(48)
dim scId(8)
dim scHp(8)
dim scTick(8)
dim ecArmyId(100)
dim ecDirX(6)
dim ecDirY(6)
dim mxCos(6)
dim mxSin(6)
dim mcCell(2916)
dim mxLive(8)
dim tmA(8)
dim tmF(8)
dim tmAx(8)
dim tmAy(8)
dim tmCnt(8)
dim tmDef(8)
dim tmBd(8)
dim tmBx(8)
dim tmBy(8)
dim dfSx(8)
dim dfSy(8)
dim dfOwnX(16)
dim dfOwnY(16)
dim dfOwnHurt(16)
dim dfNearW(8)
dim dfNearK(8)
dim dfRunA(225)
dim hnBase(10239)
dim hnCosK(6)
dim hnSinK(6)
dim fnSgx(8)
dim fnSux(8)
dim fnSgc(8)
dim fnSuc(8)
dim fnSuy(8)
dim fnDsx(6)
dim fnDsy(6)
dim fnSgy(8)
dim fnL0(2099)
dim fnC(16383)
dim fnTk(16383)
dim fnQ(8191)
dim fnTx(8)
dim fnTy(8)
dim fnDx(4)
dim fnDy(4)
dim gkHx(64)
dim gkHy(64)
dim gkKn(8)
dim gkNo(8)

' ===== KNOBS (name = value ' range) =====
if ecInit = 0 then
  ecMiners = 5          ' 1..8 peons on the main mine; 6 saturates it (2,560 gold/1,000 ticks)
  ecMinersLate = 6      ' 1..8 miners once ecBarracks2Army army units are trained
  ecCutters = 3         ' 0..10 woodcutters before the first Barracks is placed
  ecCuttersMax = 5      ' 0..10 woodcutters once ecBarracks2Army army units are trained
  ecCuttersLate = 4     ' 0..10 woodcutters after the first Barracks is placed
  ecBarracksMax = 2     ' 1..4 Barracks to build
  ecBarracks2Army = 6   ' 0..30 army units trained before Barracks 2+ are built
  ecPeonsFirst = 0      ' 0/1: 1 trains peons up to target before the first Barracks
  ecArmyKind = 1        ' 1 Soldier, 2 Archer, 4 Knight, 5 Catapult (unit kind trained)
  ecFarmLead = 1        ' 0..6 build a food building when free food (incl. sites) <= this
  ecFoodKind = 1        ' 0 Town Hall (10 food, 400g/400w, drop-off, spare hall) or 1 Farm (4 food, 500g/300w)
  ecHallRetry = 1200    ' ticks of Farms after a food hall finds no site
  ecHallNear = 2        ' 1..10 halls kept beside home; later halls stand out in the six directions below
  ecDirX(0) = -12
  ecDirY(0) = 0
  ecDirX(1) = 6
  ecDirY(1) = 10
  ecDirX(2) = 6
  ecDirY(2) = -10
  ecDirX(3) = -6
  ecDirY(3) = 10
  ecDirX(4) = -6
  ecDirY(4) = -10
  ecDirX(5) = 12
  ecDirY(5) = 0
  ecMine2Army = 6       ' 0..40 army units trained before the second mine gets a hall and miners
  ecMiners2 = 6         ' 0..6 miners on the second mine once that hall is placed
  ecMine2Far = 30       ' 15..60 the second mine is at most this many tiles from home
  ecMine2Tries = 2      ' 1..6 site searches that may fail before the second-mine hall is given up
  ecBarracksTop = 4     ' 2..6 Barracks in all; each one past ecBarracksMax waits for ecBarracksGold
  ecBarracksGold = 1200 ' 800..3000 banked gold that orders another Barracks
  ecBuildFails = 3      ' 1..5 failed build() calls a decision (each costs 300 work)
  scStall = 1920        ' 960..4800 ticks a site may gain no hp before it is cancelled (full refund)
  tkArmy = 8           ' 5..90 army units alive before technology starts
  tkBank = 400         ' 400..9000 gold banked before technology starts (both conditions, then it stays on)
  tkPlating = 2         ' 0..2 levels of Runed Plating (+2 armour each; 750 then 1,500 gold); 0 = none
  tkEdges = 2           ' 0..2 levels of Tempered Edges (+2 melee damage each; 750 then 1,500 gold)
  tkKnights = 1         ' 0/1: 1 = Stables (1,000 gold, 400 wood), then Knights (850 gold) in place of ecArmyKind
  tkKnightGold = 850   ' 850..9000 gold banked for a Knight; with less the Barracks train ecArmyKind as before
  tkKnightOnly = 1      ' 0/1: 1 = from the first Knight on, no more ecArmyKind units: Knights take every free slot
  tkStablesLate = 0     ' 0/1: 1 = the Stables wait for the last research level, 0 = they follow the Blacksmith
  tkSpeed = 0           ' 0..2 levels of Windrunner Training at the Stables (faster Knights; 750 then 1,500 gold)
  mxWave = 5            ' 1..30 army units alive before the first attack; later units stream
  mxGuard = 14          ' 8..20 enemy military within this many tiles of the hall is a threat
  dfScanAt = 2400       ' 0..4000 tick of the scan for a new Town Hall beside each rival's start hall (0: no scan)
  dfNearR = 60          ' 30..120 the scan looks only at rivals whose start hall is this close to ours
  dfSmithBy = 6800      ' 0..12000 a rival Blacksmith seen before this tick marks that rival (njP)
  dfKnightBy = 8900     ' 0..12000 a rival Knight seen before this tick marks that rival
  dfMarchBy = 10800     ' 0..28800 a rival army near our halls before this tick marks that rival:
  dfWaveW = 8           ' 1..40   its fighters away from its base within dfSeeR of a hall weigh this much, with a Knight
  dfGroup = 5           ' 1..30 units at home march at njP only when this many are within 20 tiles
  dfEdgesFirst = 1      ' 0/1: 1 = Tempered Edges before Runed Plating while njP lives
  dfMarchPct = 200      ' 50..400 a group marches at this % of the most njP fighter weight seen in one tick
  dfLossKeep = 7        ' 0..8 eighths of the recent army losses kept every 600 ticks; they add to dfGroup
  dfSeeR = 40           ' 20..90 an njP Knight within this many tiles of our hall starts the danger hold
  dfHomeR = 20          ' 10..40 rival fighters this close to their own start hall count for neither
  dfDanger = 2400       ' 600..9000 ticks the danger hold lasts after the last such Knight
  dfGatherR = 0         ' 0..14 the gather point is this many tiles from home, away from the raid (0: beside the hall)
  dfGatherMove = 0      ' 0/1: 1 = units walk to the gather point without fighting (moveUnit), 0 = attackMove
  dfFocusR = 8          ' 0..16 in a fight, our units this close to the raid's weakest fighter all attack it (0: never)
  dfPullR = 12          ' 6..40 below the raid's weight, units farther than this from the gather point break off and walk home
  dfCallR = 30          ' 15..60 our units within this many tiles of a raid answer it
  dfNeedPct = 120       ' 50..300 our weight there, % of the raid's, before they fight; less: they gather
  dfArmyW = 6           ' 2..30 a raid this heavy at a hall recalls the whole army
  dfAlarm = 600         ' 200..3000 ticks after a raid without peons or tech buildings, Edges researched first
  dfSeeAlarm = 35       ' 14..50 enemy fighters this close to a hall are a raid when they weigh dfAlarmW or more,
  dfAlarmW = 3          ' 1..20   or when one is within mxGuard tiles
  dfFoodBank = 1200     ' 600..5000 banked gold: a second food hall may be on the way, and wood is cut for it
  dfFoodShort = 4       ' 1..10 free food (with halls on the way) at or below which that holds
  dfWoodMore = 3        ' 0..6 miners moved to wood for 600 ticks when banked gold waits on wood for a hall
  njP = -1
  a8At = 20             ' 3..800 tick of the scan for a far new Town Hall beside each rival's start hall (one rival a tick)
  a8R = 30              ' 10..40 the scan looks this many tiles round each start hall
  a8MinD = 4            ' 4..20 the new hall's origin is at least this many tiles from the start hall (aaron v8: 5 to 26)
  a8Reach = 100         ' 60..200 aaron is the target only while its start hall is this close (farther, our stream dies on the way)
  a8Stuck = 2400        ' 600..9000 ticks the hall hunt may keep one goal cell while aaron is the target; then it counts as explained
  a8Gc = -1
  a8P = -1
  nhA8Off = 1           ' 0/1: 1 = once the hall scan marks njP (a near nightjar), aaron (a8P) is never the target
  nhFirst = 0            ' 0/1: 1 = njP from the hall scan is the target while it lives, ahead of the nearest rival
  nhHall = 0
  tmHelpMin = 3         ' 1..10 enemy fighters near an ally's start hall before the army goes to help
  tmNeedPct = 50        ' 25..200 help while helpers + the ally's defence weigh this % of the raid at its hall
  tmReach = 120         ' 30..200 our units within this many tiles of the ally's hall can help
  tmSiegeR = 14         ' 6..30 units this close to the target's start hall or its hall in sight stay on the siege
  tmFocus = 0           ' 0..1 1: copies share one target (patch_team); 0: each copy keeps its own nearest enemy
  l6Def = 1            ' 0/1 1: the raid defence (dfOn) runs while any enemy lives, not only njP (lane6)
  l6Grp = 1            ' 0/1 1: the group march holds for every target, not only njP (lane6)
  l6Cap = 12            ' 0..60 the group march never asks more than this many units at home (0: no cap) (lane6)
  t5Cat = 2            ' 0..3 Catapults march with the army while at most this many enemies live (team5)
  t5Drop = 3           ' 0/3 pocket drop-off kind first: 3 Lumber Mill, 0 Town Hall (team5)
  t5Stuck = 1          ' 0/1 1: a hunt goal unexplained for a8Stuck ticks is dropped for any target (team5)
  t5Known = 1          ' 0/1 1: the hunt marches to the target's nearest remembered standing hall first (team5)
  t5Reset = 1          ' 0/1 1: a new hunt target unexplains every cell open at tick 0 (team5)
  twMax = 1  ' beliy5 hall towers (patch_tower.py)
  twAt = 8400  ' beliy5 hall towers (patch_tower.py)
  twPath = 2  ' beliy5 hall towers (patch_tower.py)
  twKeep = 0  ' beliy5 hall towers (patch_tower.py)
  twPri = 1  ' beliy5 hall towers (patch_tower.py)
  twX = 5  ' beliy5 hall towers (patch_tower.py)
  twY = 3  ' beliy5 hall towers (patch_tower.py)
  twNear = 1  ' beliy5 hall towers (patch_tower.py)
  twRaid = 0  ' beliy5 hall towers (patch_tower.py)
  pnMin = 11  ' beliy5 peon recovery (patch_peon.py)
  pnAt = 6000  ' beliy5 peon recovery (patch_peon.py)
  pnOpen = 0  ' beliy5 peon recovery (patch_peon.py)
  tcStab = 1  ' macro44 tech order (patch_tech.py)
  tcAlarm = 1  ' macro44 tech order (patch_tech.py)
  tcCat = 1  ' macro44 tech order (patch_tech.py)
  tcCatAt = 10800  ' macro44 tech order (patch_tech.py)
  tcRes = 0  ' macro44 tech order (patch_tech.py)
  tcMarch = 28800  ' macro44 tech order (patch_tech.py)
  tcTow = 2  ' macro44 tech order (patch_tech.py)
  tmHold = 720          ' 0..2000 ticks the army keeps marching on the last enemy seen there after it is out of sight
  f2Army = 60           ' 30..83 army units before half the army (odd ids) takes a second living rival
  f2Reach = 3000        ' 1500..6000 ticks the second group may march without seeing its hall before it rejoins
  cpArmy = 15           ' 0..80 army units alive before the Lumber Mill and Catapults (after the research and the Stables)
  cpPct = 30            ' 0..50 Catapults kept at this % of the army
  cpMax = 12             ' 0..20 Catapults at most
  cpWood = 400          ' 0..2000 wood kept for a food hall while food is short (free food at most ecFarmLead + 2): a Catapult then waits for 200 + this, the Mill for free food
  cpLast = 1            ' 0/1: 1 = with one rival left the Catapults march with the army
  egAt = 16800          ' 0..28800 tick from which units at home march at the target only as a group
  egN = 0              ' 0..80 the group: this many marching units at home (0: no group rule)
  egPct = 70            ' 10..100 or this % of the marching army, whichever is smaller
  egArmyW = 20          ' 3..80 while the defence runs only for the Catapults, only a raid this heavy is answered (with the whole army)
  egDef = 1             ' 0/1: 1 = while the Catapults march, the raid defence runs against any rival
  gkOn = 1              ' 0/1: a target with no known standing hall yields to a rival with one
  gkGrace = 1200        ' 0..6000 ticks the natural target has no known hall before it yields
  gkHoldAt = 16800      ' 0..28800 tick from which the njP hold asks at most gkHoldPct % of the army at home
  gkHoldPct = 70        ' 0..100 (0: off)
  egCat = 3             ' 1..5 the Catapults march with the army while at most this many rivals live
  cpHomeR = 5           ' 2..12 an idle Catapult farther than this from the home hall walks back
  mxSweepAfter = 720    ' ticks without seeing the target hall before the army circles its site
  hnStep = 500         ' hall hunt lattice cells scanned a tick
  fnNearR = 30         ' with a target hall in sight, split fighters this near it go for it
  fnSplitStep = 300     ' lattice cells the split hunt looks at a tick
  fnDeadR = 20         ' hunt cells this near a defeated seat's start are visited last (0 = off)
  fnRaidN = 6          ' fighters sent to raze a pocket's building once its corridor opens (0 = off)
  fnRaidT = 7200       ' ticks a raid lasts at most
  fnSplitMax = 4       ' 0..8 goals the army splits over when the target is the last rival and out of sight
  fnSplitGap = 20      ' 8..60 tiles between two split goals
  fnBAt = 7200          ' 0..28800 first tick of the pocket search (0: never); the hider's sites come at ~3,200-8,100
  fnGap = 1200          ' 600..6000 ticks between pocket searches
  fnStep = 100          ' 50..400 BFS tiles taken from the queue a decision
  fnMaxT = 8            ' 1..8 most trees a corridor may need
  fnHallFar = 12        ' 8..80 a corridor mouth farther than this from our halls gets a drop-off hall beside it
  fnStall = 3600        ' 1000..9000 ticks without a tree cut before a corridor is given up (its pocket is searched again)
  fnRivR = 0            ' 0..60 a pocket this near a living rival's estimated start waits until that rival falls
end if

' ===== ECONOMY CORE (ec*) =====
if ecInit = 0 then
  ecInit = 1
  ecSlots = 48
  ecMine = nearestMine(homeX, homeY)
  ecHallX = homeX
  ecHallY = homeY
  ecPendKind = -1
  ecArmyTrained = 0
end if

' --- one scan of the observation list ---
ecHall = 0
ecHallAny = 0
ecHallN = 0
ecBarracksN = 0
ecBarracksDone = 0
ecFoodComing = 0
tkSmithN = 0
tkSmith = 0
tkStableN = 0
tkStable = 0
ecSites = 0
ecPeons = 0
ecArmyCount = 0
ecTreeFirst = -1
ecTreeLast = -1
ecNear2 = 0
ecNear2Any = 0
ecPick2 = 0
ecPick2D = ecMine2Far + 1
ecK = 0
while ecK < ecSlots
  ecSeen(ecK) = 0
  ecK = ecK + 1
wend
ecI = 0
pkMillN = 0
pkMill = 0
pkArchN = 0
archerScreenN = 0
siegeHealthy = 0
archerQueuedN = 0
cpCatN = 0
while ecI < obsCount
  ecKind = obsKind(ecI)
  if ecKind <= 2 and obsOwner(ecI) = selfPlayer then
    if ecKind = 1 and obsSub(ecI) = 3 then
      pkMillN = pkMillN + 1
      if obsUnderConstruction(ecI) = 0 then pkMill = obsId(ecI)
    end if
    if ecKind = 2 and obsSub(ecI) = 2 then pkArchN = pkArchN + 1
    if ecKind = 2 and (obsSub(ecI) = 1 or obsSub(ecI) = 4) then archerScreenN = archerScreenN + 1
    if ecKind = 2 and (obsSub(ecI) = 1 or obsSub(ecI) = 4) and obsHp(ecI) >= 36 then
      siegeHealthy = siegeHealthy + 1
    end if
    if ecKind = 2 and obsSub(ecI) = 5 then cpCatN = cpCatN + 1
  end if
  if tcTw = 0 and ecKind = 1 and obsOwner(ecI) <> selfPlayer then
    if obsSub(ecI) = 4 and obsMaxHp(ecI) > 100 and relation(obsOwner(ecI)) = 2 then tcTw = 1
  end if
  if tkSeen = 0 and ecKind <= 2 and obsOwner(ecI) <> selfPlayer then
    if relation(obsOwner(ecI)) <> 3 then
      ecSub = obsSub(ecI)
      if ecKind = 2 and ecSub = 4 then tkSeen = 1
      if ecKind = 1 and (ecSub = 5 or ecSub = 7) then tkSeen = 1
    end if
  end if
  if ecKind = 1 then
    if obsOwner(ecI) = selfPlayer then
      ecSub = obsSub(ecI)
      ecUc = obsUnderConstruction(ecI)
      if ecUc = 1 then
        ecSites = ecSites + 1
        if ecSub = 0 then
          ecFoodComing = ecFoodComing + 10
        end if
        if ecSub = 1 then
          ecFoodComing = ecFoodComing + 4
        end if
      end if
      if ecSub = 0 then
        ecHallAny = obsId(ecI)
        ecHallN = ecHallN + 1
        ' home is our oldest finished hall; homeX/homeY jump to the map centre without one
        if ecUc = 0 and ecHall = 0 then
          ecHall = ecHallAny
          ecHallX = obsX(ecI)
          ecHallY = obsY(ecI)
        end if
        if ecMine2 <> 0 then
          if distance(obsX(ecI), obsY(ecI), ecMine2X, ecMine2Y) <= 10 then
            ecNear2Any = 1
            if ecUc = 0 then
              ecNear2 = 1
            end if
          end if
        end if
      end if
      if ecSub = 2 then
        ecBarracksN = ecBarracksN + 1
        if ecUc = 0 then
          ecBarracksDone = ecBarracksDone + 1
          archerQueueIndex = 0
          archerQueueLength = trainingCount(obsId(ecI))
          while archerQueueIndex < archerQueueLength
            if trainingKind(obsId(ecI), archerQueueIndex) = 2 then archerQueuedN = archerQueuedN + 1
            archerQueueIndex = archerQueueIndex + 1
          wend
        end if
      end if
      if ecSub = 7 then
        tkSmithN = tkSmithN + 1
        if ecUc = 0 then
          tkSmith = obsId(ecI)
        end if
      end if
      if ecSub = 5 then
        tkStableN = tkStableN + 1
        if ecUc = 0 then
          tkStable = obsId(ecI)
        end if
      end if
    end if
  end if
  if ecKind = 2 then
    if obsOwner(ecI) = selfPlayer then
      ecId = obsId(ecI)
      if obsSub(ecI) = 0 then
        ecPeons = ecPeons + 1
        ' find or allocate this peon's slot
        ecS = 0
        ecFree = -1
        ecFound = -1
        while ecS < ecSlots and ecFound < 0
          if ecPid(ecS) = ecId then
            ecFound = ecS
          end if
          if ecFree < 0 and ecPid(ecS) = 0 then
            ecFree = ecS
          end if
          ecS = ecS + 1
        wend
        if ecFound < 0 then
          ecFound = ecFree
          ecPid(ecFound) = ecId
          ecAt(ecFound) = 0
          ecRole(ecFound) = 0
          ecTree(ecFound) = -1
          ecNeed(ecFound) = 0
        end if
        ecSeen(ecFound) = ecI + 1
      else
        if ecArmyCount < 100 then
          ecArmyId(ecArmyCount) = ecId
          ecArmyCount = ecArmyCount + 1
        end if
      end if
    end if
  end if
  if ecKind = 3 then
    ' second mine: the nearest other mine with gold (mines are listed after our buildings)
    if obsId(ecI) <> ecMine and obsId(ecI) <> ecMine2Skip and obsResource(ecI) > 0 then
      ecD = distance(obsX(ecI), obsY(ecI), ecHallX, ecHallY)
      if ecD < ecPick2D then
        ecPick2D = ecD
        ecPick2 = obsId(ecI)
        ecPick2X = obsX(ecI)
        ecPick2Y = obsY(ecI)
      end if
    end if
  end if
  if ecKind = 4 then
    if ecTreeFirst < 0 then
      ecTreeFirst = ecI
    end if
    ecTreeLast = ecI
  end if
  ecI = ecI + 1
wend

ecMine2 = ecPick2
ecMine2X = ecPick2X
ecMine2Y = ecPick2Y

siegeFoot = ecArmyCount - cpCatN
if worldTick mod 24 = 0 or siegeHomeReady = 0 then
  siegeHomeReady = 1
  siegeHomeEnemy = 0
  siegeHomeCover = 0
  siegeOi = 0
  while siegeOi < obsCount
    if obsKind(siegeOi) = 2 and obsSub(siegeOi) > 0 and obsSub(siegeOi) <> 5 then
      if distance(obsX(siegeOi), obsY(siegeOi), ecHallX, ecHallY) <= 18 then
        if relation(obsOwner(siegeOi)) = 2 then
          siegeHomeEnemy = siegeHomeEnemy + 1
        else
          if obsOwner(siegeOi) = selfPlayer or relation(obsOwner(siegeOi)) = 3 then
            siegeHomeCover = siegeHomeCover + 1
          end if
        end if
      end if
    end if
    siegeOi = siegeOi + 1
  wend
end if
siegeSafe = 0
if siegeHomeEnemy < 4 or siegeHomeCover >= siegeHomeEnemy + 2 then siegeSafe = 1
if cpOn = 0 and tkSmith <> 0 and ecArmyCount >= cpArmy and ((tkStable <> 0 and researchLevel(1) >= tkEdges and researchLevel(2) >= tkPlating) or (tcCat = 1 and (tcTow = 2 or tcTw = 1) and worldTick >= tcCatAt and researchLevel(1) >= tcRes and researchLevel(2) >= tcRes)) then
  cpOn = 1
end if
' --- peon roles: 1 gold, 2 wood, 3 builder ---
ecWantCut = ecCutters
if ecBarracksN > 0 then
  ecWantCut = ecCuttersLate
end if
ecWantMine = ecMiners
if ecArmyTrained >= ecBarracks2Army then
  ecWantMine = ecMinersLate
  ecWantCut = ecCuttersMax
end if
if ecNear2Any = 1 and ecArmyTrained >= ecMine2Army then
  ecWantMine = ecWantMine + ecMiners2
end if
' technology (tk*): on for good once the army and the bank allow, or once rival armour (Knights, Stables, Blacksmith) is seen
if tkOn = 0 and ((ecArmyCount >= tkArmy and gold > tkBank) or tkSeen = 1) then
  tkOn = 1
  tkFoot = ecArmyKind
end if
if ecHall = 0 then
  ecWantCut = 10
end if
if dfOn = 1 and foodCap + ecFoodComing - foodUsed <= dfFoodShort and gold >= dfFoodBank and wood < 400 then
  dfWoodUntil = worldTick + 600
end if
if worldTick < dfWoodUntil then
  ecWantCut = ecWantCut + dfWoodMore
  ecWantMine = ecWantMine - dfWoodMore
end if
if pkOn = 1 and pkMill = 0 then
  ecWantCut = ecWantCut + 4
else
  if pkMillN = 0 and archerScreenN >= 2 and wood < buildCostWood(3) and worldTick >= dfAlarmUntil then
    ecWantCut = ecWantCut + 2
  end if
end if
ecGoldN = 0
ecGold2N = 0
ecWoodN = 0
ecS = 0
while ecS < ecSlots
  if ecPid(ecS) <> 0 then
    if ecSeen(ecS) = 0 then
      ecPid(ecS) = 0
      ecRole(ecS) = 0
    else
      if ecRole(ecS) = 1 then
        ecGoldN = ecGoldN + 1
        if ecAt(ecS) = ecMine2 then
          ecGold2N = ecGold2N + 1
        end if
      end if
      if ecRole(ecS) = 2 then
        ecWoodN = ecWoodN + 1
      end if
    end if
  end if
  ecS = ecS + 1
wend
ecMineI = obsIndexOf(ecMine)
if ecMineI < 0 then
  ecMine = nearestMine(ecHallX, ecHallY)
else
  if obsResource(ecMineI) <= 0 then
    ecMine = nearestMine(ecHallX, ecHallY)
  end if
end if
ecBuilderCand = 0
ecS = 0
while ecS < ecSlots
  ecI = ecSeen(ecS) - 1
  if ecI >= 0 then
    ecId = ecPid(ecS)
    ecSt = obsState(ecI)
    ecIdle = obsIdle(ecI)
    if ecRole(ecS) = 3 and ecIdle = 1 then
      ecRole(ecS) = 0
    end if
    if ecRole(ecS) = 0 then
      if ecWoodN < ecWantCut and ecGoldN >= 2 then
        ecRole(ecS) = 2
        ecWoodN = ecWoodN + 1
        ecNeed(ecS) = 1
      else
        ecRole(ecS) = 1
        ecGoldN = ecGoldN + 1
        ecIdle = 1
      end if
    end if
    ' rebalance one peon a decision, never one holding cargo
    if obsCarrying(ecI) = 0 and ecSt <> 5 and ecSt <> 17 then
      if ecRole(ecS) = 1 and ecWoodN < ecWantCut and ecGoldN > ecWantMine then
        ecRole(ecS) = 2
        ecGoldN = ecGoldN - 1
        ecWoodN = ecWoodN + 1
        ecNeed(ecS) = 1
      else
        if ecRole(ecS) = 2 and ecGoldN < ecWantMine and (ecWoodN > ecWantCut or (ecPeons < pnMin and worldTick >= pnAt and ecGoldN < ecWoodN)) then
          ecRole(ecS) = 1
          ecWoodN = ecWoodN - 1
          ecGoldN = ecGoldN + 1
          ecTree(ecS) = -1
          ecIdle = 1
        end if
      end if
    end if
    if ecRole(ecS) = 1 then
      ' the main mine takes ecMinersLate; the rest move to the second mine once its hall stands
      if ecNear2 = 1 and ecAt(ecS) <> ecMine2 and ecGoldN - ecGold2N > ecMinersLate and obsCarrying(ecI) = 0 and ecSt <> 5 and ecSt <> 17 then
        ecAt(ecS) = ecMine2
        ecGold2N = ecGold2N + 1
        ecR = harvest(ecId, ecMine2, 0)
      else
        if ecIdle = 1 and ecMine <> 0 then
          ecAt(ecS) = ecMine
          ecR = harvest(ecId, ecMine, 0)
        end if
      end if
      if ecSt = 4 and obsCarrying(ecI) = 0 then
        ecBuilderCand = ecId
      end if
    end if
    if ecRole(ecS) = 2 then
      ' One tree holds one load: give every cutter its own tree each trip.
      if ecSt >= 10 and ecSt <> 12 then
        ecNeed(ecS) = 1
      end if
      if ecIdle = 1 or (ecNeed(ecS) = 1 and (ecSt = 8 or ecSt = 0)) then
        ecPick = -1
        ecT = ecTreeFirst
        while ecT >= 0 and ecT <= ecTreeLast and ecPick < 0
          ecTid = obsId(ecT)
          ecC = 0
          ecClash = 0
          while ecC < ecSlots and ecClash = 0
            if ecTree(ecC) = ecTid and ecC <> ecS and ecPid(ecC) <> 0 then
              ecClash = 1
            end if
            ecC = ecC + 1
          wend
          if ecClash = 0 then
            ecPick = ecTid
          end if
          ecT = ecT + 1
        wend
        if ecPick < 0 then
          ecPick = nearestTree(ecHallX, ecHallY)
        end if
        if ecPick >= 0 then
          ecR = harvest(ecId, ecPick, 1)
          ecTree(ecS) = ecPick
          ecNeed(ecS) = 0
        end if
      end if
    end if
  end if
  ecS = ecS + 1
wend

' --- spending ---
ecResG = 0
ecResW = 0
if ecPendKind >= 0 then
  ' a builder is walking to a site; its cost is charged on arrival
  if worldTick > ecPendTick + 400 or ecSites > ecPendSites then
    ecPendKind = -1
  else
    ecResG = buildCostGold(ecPendKind)
    ecResW = buildCostWood(ecPendKind)
  end if
end if
' the pocket breach's drop-off, found and not yet ordered, is paid first (patch_drop)
if fnBs = 3 and fnHallTo = 4 and fnAs >= 0 then
  ecResG = ecResG + fnHg
  ecResW = ecResW + fnHwd
end if
ecG = gold - ecResG
ecW = wood - ecResW
ecWant = -1
if ecHallAny = 0 then
  ecWant = 0
end if
ecFreeFood = foodCap + ecFoodComing - foodUsed
ecFood = -1
ecAtMine = 0
if ecWant < 0 and ecPendKind < 0 and ecHall <> 0 then
  if (ecFreeFood <= ecFarmLead or (dfOn = 1 and ecFreeFood <= dfFoodShort and ecFoodComing <= 10 and ecG >= dfFoodBank)) and foodCap + ecFoodComing < 100 and ecBarracksN > 0 then
    ecFood = ecFoodKind
    if worldTick < ecFarmUntil then
      ecFood = 1
    end if
    ecWant = ecFood
  end if
  if ecWant < 0 and ecBarracksN = 0 then
    if ecPeonsFirst = 0 or ecPeons >= ecMiners + ecCutters then
      ecWant = 2
    end if
  end if
  if ecWant < 0 and pkMillN = 0 and ecBarracksDone > 0 and archerScreenN >= 2 and ecFreeFood > ecFarmLead + 1 and worldTick >= dfAlarmUntil then
    if ecW >= buildCostWood(3) then
      ecWant = 3
    end if
  end if
  if ecWant < 0 and ecBarracksN < ecBarracksMax and ecArmyTrained >= ecBarracks2Army then
    ecWant = 2
  end if
  if ecFood >= 0 and ecFreeFood > 0 and ecBarracksN < ecBarracksMax and ecArmyTrained >= ecBarracks2Army then
    ecWant = 2
  end if
  ' a hall beside the second mine: the next food hall goes there, or one is ordered for it
  if ecWant <= 0 and ecMine2 <> 0 and ecNear2Any = 0 and ecArmyTrained >= ecMine2Army and ecMine2Fails < ecMine2Tries then
    ecWant = 0
    ecAtMine = 1
  end if
  ' another Barracks when gold piles up
  if ecWant < 0 and ecBarracksN >= ecBarracksMax and ecBarracksN < ecBarracksTop and ecBarracksN = ecBarracksDone and ecG >= ecBarracksGold and (tcStab = 0 or (tcTow >= 1 and tcTw = 0) or tkOn = 0 or tkKnights = 0 or tkStableN > 0) then
    ecWant = 2
  end if
  ' technology: the Blacksmith before the next food hall (never before a mine hall or a Barracks);
  ' the Stables after the research, when nothing else is wanted and the Knight gold is banked
  if tkOn = 1 and ecAtMine = 0 and ecWant <> 2 and worldTick >= tkSkipUntil and (worldTick >= dfAlarmUntil or (tcAlarm = 1 and (tcTow = 0 or tcTw = 1))) then
    if tkSmithN = 0 then
      if tkPlating + tkEdges > 0 or tkKnights = 1 then
        ecWant = 7
      end if
    else
      if ecWant < 0 and tkStableN = 0 and tkKnights = 1 and ecG >= tkKnightGold then
        if tkStablesLate = 0 or (researchLevel(1) >= tkEdges and researchLevel(2) >= tkPlating) then
          ecWant = 5
        end if
      end if
    end if
  end if
end if
if (pkOn = 1 or (cpOn = 1 and wood >= 500 and ecFreeFood > ecFarmLead + 2)) and pkMillN = 0 and ecHallAny <> 0 and ecAtMine = 0 and ecHall <> 0 then
  ecWant = 3
end if
ecWantG = 0
ecWantW = 0
if ecWant >= 0 then
  ecWantG = buildCostGold(ecWant)
  ecWantW = buildCostWood(ecWant)
  if ecHallAny = 0 then
    ecResG = 0
    ecResW = 0
    ecG = gold
    ecW = wood
  end if
  if ecG >= ecWantG and ecW >= ecWantW and canBuild(ecWant) <> 0 then
    ecBuilder = ecBuilderCand
    if ecBuilder = 0 then
      ecS = 0
      while ecS < ecSlots and ecBuilder = 0
        ecI = ecSeen(ecS) - 1
        if ecI >= 0 then
          if obsCarrying(ecI) = 0 and obsState(ecI) <> 5 and obsState(ecI) <> 17 and obsState(ecI) <> 13 and ecRole(ecS) <> 4 then
            ecBuilder = ecPid(ecS)
          end if
        end if
        ecS = ecS + 1
      wend
    end if
    if ecBuilder <> 0 then
      ecPlaced = 0
      ecFails = 0
      ecLane = 1
      ecSiteW = buildWidth(ecWant)
      ecSiteD = buildDepth(ecWant)
      if ecHallAny = 0 then
        call ecTrySite(ecHallX, ecHallY)
      end if
      if ecAtMine = 1 then
        ' the four sites 5 clear tiles from the mine, the sides facing home first
        ecSxA = ecMine2X + 8
        if ecHallX < ecMine2X then
          ecSxA = ecMine2X - 9
        end if
        ecSyA = ecMine2Y + 8
        if ecHallY < ecMine2Y then
          ecSyA = ecMine2Y - 8
        end if
        ecLane = 0
        call ecTrySite(ecSxA, ecMine2Y)
        call ecTrySite(ecMine2X, ecSyA)
        call ecTrySite(ecMine2X, 2 * ecMine2Y - ecSyA)
        call ecTrySite(2 * ecMine2X - 1 - ecSxA, ecMine2Y)
        ecLane = 1
        if ecPlaced <= 0 then
          ' no site at this mine: the next mine gets a try; a food hall still gets its ring search now
          ecMine2Skip = ecMine2
          ecMine2Fails = ecMine2Fails + 1
          ecAtMine = 0
          ecPlaced = -1
          if ecFood = 0 then
            ecPlaced = 0
            ecFails = 0
          end if
        end if
      end if
      ' rings around home, or around a point 12 tiles out for a spare hall
      ecCx = ecHallX
      ecCy = ecHallY
      ecCw = 4
      ecCd = 3
      if ecWant = 0 and ecHallN >= ecHallNear then
        ecCx = ecHallX + 2 + ecDirX(ecHallN mod 6)
        ecCy = ecHallY + 1 + ecDirY(ecHallN mod 6)
        ecCw = 1
        ecCd = 1
      end if
      ecGap = 1
      while ecGap < 16 and ecPlaced = 0
        ecLeft = ecCx - ecSiteW - ecGap
        ecRight = ecCx + ecCw + ecGap
        ecTop = ecCy - ecSiteD - ecGap
        ecBottom = ecCy + ecCd + ecGap
        ecO = ecLeft
        while ecO <= ecRight and ecPlaced = 0
          call ecTrySite(ecO, ecTop)
          call ecTrySite(ecO, ecBottom)
          ecO = ecO + 2
        wend
        ecO = ecTop + 1
        while ecO < ecBottom and ecPlaced = 0
          call ecTrySite(ecLeft, ecO)
          call ecTrySite(ecRight, ecO)
          ecO = ecO + 2
        wend
        ecGap = ecGap + 2
      wend
      if ecPlaced <= 0 and ecFood = 0 and ecWant = 0 and ecAtMine = 0 then
        ecFarmUntil = worldTick + ecHallRetry
      end if
      if ecPlaced <= 0 and tkOn = 1 and (ecWant = 5 or ecWant = 7) then
        ' no site for the Blacksmith or the Stables: the next try is 600 ticks later
        tkSkipUntil = worldTick + 600
      end if
      if ecPlaced > 0 then
        ecPendKind = ecWant
        ecPendTick = worldTick
        ecPendSites = ecSites
        ecS = 0
        while ecS < ecSlots
          if ecPid(ecS) = ecBuilder then
            ecRole(ecS) = 3
            ecTree(ecS) = -1
          end if
          ecS = ecS + 1
        wend
        ecG = ecG - ecWantG
        ecW = ecW - ecWantW
      end if
    end if
  end if
  ' Do not spend the gold the wanted building is waiting for.
  if ecPendKind < 0 then
    ecG = ecG - ecWantG
  end if
end if

' technology: gold is held for the next research while its building is free (armour, then edges, then speed)
if tkOn = 1 then
  if tkSmith <> 0 then
    if researchKind(tkSmith) < 0 then
      tkR = -1
      if researchLevel(1) < tkEdges then
        tkR = 1
      end if
      if researchLevel(2) < tkPlating then
        tkR = 2
      end if
      ' Tempered Edges first while njP lives (our Soldier hits a plated Knight for 1, not 5)
      if researchLevel(1) < tkEdges and dfOn = 1 and dfEdgesFirst = 1 then
        tkR = 1
      end if
      if tkR >= 0 then
        tkC = 750 * (researchLevel(tkR) + 1)
        if ecG >= tkC then
          ecR = research(tkSmith, tkR)
        end if
        ecG = ecG - tkC
      end if
    end if
  end if
  if tkStable <> 0 and tkSmith <> 0 then
    if researchKind(tkStable) < 0 and researchLevel(3) < tkSpeed then
      tkC = 750 * (researchLevel(3) + 1)
      if ecG >= tkC then
        ecR = research(tkStable, 3)
      end if
      ecG = ecG - tkC
    end if
  end if
  ' Knights while the bank holds tkKnightGold and both buildings stand; else the unit from before the latch
  ecArmyKind = tkFoot
  if tkKnights = 1 and tkSmith <> 0 and tkStable <> 0 then
    if ecG >= tkKnightGold then
      ecArmyKind = 4
      tkOnly = tkKnightOnly
    end if
    if tkOnly = 1 or tkSeen = 1 then
      ecArmyKind = 4
    end if
  end if
end if
' --- orphan sites: every 96 ticks a site gets the nearest free peon. build() on the site's own tile adopts it
' without paying again and is refused while a builder is assigned (repair from agent foesA's fa_rush2). ---
if worldTick mod 96 = 0 then
  ' stalled sites: forget the ones that finished or fell
  scK = 0
  while scK < 8
    if scId(scK) <> 0 then
      scJ = obsIndexOf(scId(scK))
      if scJ < 0 then
        scId(scK) = 0
      else
        if obsUnderConstruction(scJ) = 0 then
          scId(scK) = 0
        end if
      end if
    end if
    scK = scK + 1
  wend
  ecI = 0
  while ecI < ownBuildings
    if obsUnderConstruction(ecI) = 1 then
      scAdopt = 0
      ecOrphan = -1
      ecNearD = 9999
      ecS = 0
      while ecS < ecSlots
        ecJ = ecSeen(ecS) - 1
        if ecJ >= 0 and ecRole(ecS) < 3 then
          if (obsCarrying(ecJ) = 0 or obsState(ecJ) = 8 or obsState(ecJ) = 9) and obsState(ecJ) <> 5 and obsState(ecJ) <> 17 then
            ecD = distance(obsX(ecJ), obsY(ecJ), obsX(ecI), obsY(ecI))
            if ecD < ecNearD then
              ecNearD = ecD
              ecOrphan = ecS
            end if
          end if
        end if
        ecS = ecS + 1
      wend
      if ecOrphan >= 0 then
        if build(ecPid(ecOrphan), obsSub(ecI), obsX(ecI), obsY(ecI)) <> 0 then
          ecRole(ecOrphan) = 3
          ecTree(ecOrphan) = -1
          scAdopt = 1
        end if
      end if
      ' watch the site's hp; a new builder restarts its clock
      scF = -1
      scFree = -1
      scK = 0
      while scK < 8
        if scId(scK) = obsId(ecI) then
          scF = scK
        end if
        if scFree < 0 and scId(scK) = 0 then
          scFree = scK
        end if
        scK = scK + 1
      wend
      if scF < 0 and scFree >= 0 then
        scId(scFree) = obsId(ecI)
        scHp(scFree) = obsHp(ecI)
        scTick(scFree) = worldTick
      end if
      if scF >= 0 then
        if obsHp(ecI) > scHp(scF) or scAdopt = 1 then
          scHp(scF) = obsHp(ecI)
          scTick(scF) = worldTick
        else
          if worldTick - scTick(scF) >= scStall and (obsSub(ecI) <> 0 or ecHall <> 0) then
            if cancel(obsId(ecI)) <> 0 then
              scId(scF) = 0
              if obsSub(ecI) = 0 then
                ecMine2Fails = ecMine2Fails + 1
                ecFarmUntil = worldTick + ecHallRetry
              end if
            end if
          end if
        end if
      end if
    end if
    ecI = ecI + 1
  wend
end if

' ===== POCKET BREACH (fn*, agent finish) =====
' A rival building in a forest pocket no unit can reach: peons cut the fewest trees between home and it.
if fnInit = 0 and hnInit = 1 and mapSize * mapSize <= 16384 and hnRows * hnCols <= 2100 and fnBAt > 0 then
  fnInit = 1
  fnK = 0
  while fnK < hnRows * hnCols
    fnL0(fnK) = hnBase(fnK)
    fnK = fnK + 1
  wend
  fnDx(0) = 1
  fnDy(0) = 0
  fnDx(1) = -1
  fnDy(1) = 0
  fnDx(2) = 0
  fnDy(2) = 1
  fnDx(3) = 0
  fnDy(3) = -1
  fnQn = 8192
  fnNext = fnBAt
end if
if fnInit = 1 then
  if fnBs = 0 and worldTick >= fnNext and ecHall <> 0 then
    ' start a search from an open tile beside home
    fnSrc = -1
    fnR = 1
    while fnR <= 4 and fnSrc < 0
      fnVy = ecHallY - fnR
      while fnVy <= ecHallY + 2 + fnR and fnSrc < 0
        fnVx = ecHallX - fnR
        while fnVx <= ecHallX + 3 + fnR and fnSrc < 0
          if tilePassable(fnVx, fnVy) = 1 then
            fnSrc = fnVy * mapSize + fnVx
          end if
          fnVx = fnVx + 1
        wend
        fnVy = fnVy + 1
      wend
      fnR = fnR + 1
    wend
    fnNext = worldTick + fnGap
    if fnSrc >= 0 then
      fnGen = fnGen + 1
      fnC(fnSrc) = fnGen * 64
      fnHd = 0
      fnTl = 1
      fnQ(0) = fnSrc
      fnBs = 1
    end if
  end if
  if fnBs = 1 then
    fnK = 0
    while fnK < fnStep and fnHd <> fnTl
      fnU = fnQ(fnHd)
      fnHd = (fnHd + 1) mod fnQn
      fnUx = fnU mod mapSize
      fnUy = fnU \ mapSize
      fnUc = (fnC(fnU) \ 4) mod 16
      fnD = 0
      while fnD < 4
        fnVx = fnUx + fnDx(fnD)
        fnVy = fnUy + fnDy(fnD)
        if fnVx >= 0 and fnVx < mapSize and fnVy >= 0 and fnVy < mapSize then
          fnV2 = fnVy * mapSize + fnVx
          fnW = -1
          if tilePassable(fnVx, fnVy) = 1 then
            fnW = 0
          else
            if fnUc < fnMaxT then
              if fnTk(fnV2) \ 2 <> fnGen then
                fnTk(fnV2) = fnGen * 2
                if nearestTree(fnVx, fnVy) = fnV2 then
                  fnTk(fnV2) = fnGen * 2 + 1
                end if
              end if
              if fnTk(fnV2) mod 2 = 1 then
                fnW = 1
              end if
            end if
          end if
          if fnW >= 0 then
            fnNc = fnUc + fnW
            if fnC(fnV2) \ 64 <> fnGen or fnNc < (fnC(fnV2) \ 4) mod 16 then
              if (fnTl + 1) mod fnQn <> fnHd then
                fnC(fnV2) = fnGen * 64 + fnNc * 4 + fnD
                if fnW = 0 then
                  fnHd = (fnHd + fnQn - 1) mod fnQn
                  fnQ(fnHd) = fnV2
                else
                  fnQ(fnTl) = fnV2
                  fnTl = (fnTl + 1) mod fnQn
                end if
              end if
            end if
          end if
        end if
        fnD = fnD + 1
      wend
      fnK = fnK + 1
    wend
    if fnHd = fnTl then
      fnBs = 2
      fnEc = 0
      fnBest = 99
    end if
  end if
  if fnBs = 2 then
    ' buildings that appeared since tick 1; a pocket one has no reachable open tile in its box
    fnK = 0
    fnE = 0
    while fnK < 80 and fnE < 4 and fnEc < hnRows * hnCols
      fnCx = (fnEc mod hnCols) * 4 + 1
      fnCy = (fnEc \ hnCols) * 3 + 1
      if fnL0(fnEc) = 0 then
        if tilePassable(fnCx, fnCy) = 0 then
          fnE = fnE + 1
          fnM = 99
          fnVy = fnCy - 3
          while fnVy <= fnCy + 3 and fnM > 0
            fnVx = fnCx - 4
            while fnVx <= fnCx + 4 and fnM > 0
              if fnVx >= 0 and fnVx < mapSize and fnVy >= 0 and fnVy < mapSize then
                fnV2 = fnVy * mapSize + fnVx
                if fnC(fnV2) \ 64 = fnGen then
                  if (fnC(fnV2) \ 4) mod 16 < fnM and tilePassable(fnVx, fnVy) = 1 then
                    fnM = (fnC(fnV2) \ 4) mod 16
                    fnMt = fnV2
                  end if
                end if
              end if
              fnVx = fnVx + 1
            wend
            fnVy = fnVy + 1
          wend
          ' unreachable on foot: the hall hunt must not march at it (patch_hunt)
          if fnM > 0 then
            hnBase(fnEc) = 1
          end if
          if fnM > 0 and fnM < fnBest then
            fnBest = fnM
            fnBc = fnEc
            fnBt = fnMt
          end if
        end if
      end if
      fnEc = fnEc + 1
      fnK = fnK + 1
    wend
    if fnEc >= hnRows * hnCols then
      fnBs = 0
      if fnBest < 99 then
        ' the trees on the path, home side first
        fnTn = 0
        fnU = fnBt
        while (fnC(fnU) \ 4) mod 16 > 0
          fnUx = fnU mod mapSize
          fnUy = fnU \ mapSize
          if tilePassable(fnUx, fnUy) = 0 and nearestTree(fnUx, fnUy) = fnU then
            fnTn = fnTn + 1
          end if
          fnD = fnC(fnU) mod 4
          fnU = (fnUy - fnDy(fnD)) * mapSize + fnUx - fnDx(fnD)
        wend
        fnK = fnTn
        fnU = fnBt
        while (fnC(fnU) \ 4) mod 16 > 0
          fnUx = fnU mod mapSize
          fnUy = fnU \ mapSize
          if tilePassable(fnUx, fnUy) = 0 and nearestTree(fnUx, fnUy) = fnU then
            fnK = fnK - 1
            fnTx(fnK) = fnUx
            fnTy(fnK) = fnUy
          end if
          fnD = fnC(fnU) mod 4
          fnU = (fnUy - fnDy(fnD)) * mapSize + fnUx - fnDx(fnD)
        wend
        fnSx = fnU mod mapSize
        fnSy = fnU \ mapSize
        ' far from our halls a cutter would walk each tree home: it builds a drop-off hall near the corridor first
        fnHallTo = 0
        fnD = 999
        fnK = 0
        while fnK < dfOwnN
          if distance(dfOwnX(fnK), dfOwnY(fnK), fnSx, fnSy) < fnD then
            fnD = distance(dfOwnX(fnK), dfOwnY(fnK), fnSx, fnSy)
          end if
          fnK = fnK + 1
        wend
        fnHallN = 0
        fnHr = 0
        fnHb = 999
        fnHk = t5Drop
        fnHw = 4
        fnHh = 3
        if fnHk = 3 then
          fnHw = 2
          fnHh = 2
        end if
        fnHg = buildCostGold(fnHk)
        fnHwd = buildCostWood(fnHk)
        if fnD > fnHallFar then
          fnHallTo = 1
        end if
        ' a corridor mouth beside a living rival's base waits: the cutter and the drop-off hall there die to its army
        fnRs = 0
        fnR = 0
        while fnR < neighborCount and fnRs = 0
          fnPx = dfSx(neighbor(fnR)) + 2
          fnPy = dfSy(neighbor(fnR)) + 1
          if distance(fnSx, fnSy, fnPx, fnPy) < fnRivR then
            fnRs = 1
          end if
          fnR = fnR + 1
        wend
        if fnRs = 1 then
          fnNext = worldTick + fnGap
        else
          fnBs = 3
          fnFi = 0
          fnProg = worldTick
          fnAs = -1
          fnAs2 = -1
          ' the second cutter's waiting tile: 3-5 tiles from the mouth, reached with no tree, in the open (6+ open
          ' neighbours), so it never stands on the frontier tree's only approach tile or in a 1-wide lane
          fnWx = -1
          fnR = 3
          while fnR <= 5 and fnWx < 0
            fnE = 0
            while fnE < 8 * fnR and fnWx < 0
              if fnE < 2 * fnR then
                fnUx = fnSx - fnR + fnE
                fnUy = fnSy - fnR
              else
                if fnE < 4 * fnR then
                  fnUx = fnSx + fnR
                  fnUy = fnSy - fnR + fnE - 2 * fnR
                else
                  if fnE < 6 * fnR then
                    fnUx = fnSx + fnR - (fnE - 4 * fnR)
                    fnUy = fnSy + fnR
                  else
                    fnUx = fnSx - fnR
                    fnUy = fnSy + fnR - (fnE - 6 * fnR)
                  end if
                end if
              end if
              if tilePassable(fnUx, fnUy) = 1 then
                fnV2 = fnUy * mapSize + fnUx
                if fnC(fnV2) \ 64 = fnGen and (fnC(fnV2) \ 4) mod 16 = 0 then
                  fnNb = tilePassable(fnUx - 1, fnUy - 1) + tilePassable(fnUx, fnUy - 1) + tilePassable(fnUx + 1, fnUy - 1) + tilePassable(fnUx - 1, fnUy) + tilePassable(fnUx + 1, fnUy) + tilePassable(fnUx - 1, fnUy + 1) + tilePassable(fnUx, fnUy + 1) + tilePassable(fnUx + 1, fnUy + 1)
                  if fnNb >= 6 then
                    fnWx = fnUx
                    fnWy = fnUy
                  end if
                end if
              end if
              fnE = fnE + 1
            wend
            fnR = fnR + 1
          wend
          print "fnB", worldTick, fnBc, fnTn, fnTx(0), fnTy(0), fnSx, fnSy, fnHallTo
        end if
      end if
    end if
  end if
  if fnBs = 3 and worldTick mod 24 = 0 then
    while fnFi < fnTn and nearestTree(fnTx(fnFi), fnTy(fnFi)) <> fnTy(fnFi) * mapSize + fnTx(fnFi)
      fnFi = fnFi + 1
      fnProg = worldTick
    wend
    fnEnd = 0
    if fnFi >= fnTn then
      fnEnd = 1
      fnL0(fnBc) = 2
      hnBase(fnBc) = 0
      print "fnB open", worldTick, fnBc
      if fnRaidN > 0 then
        fnRon = 1
        fnRc = fnBc
        fnRat = worldTick
        fnRgx = fnSx
        fnRgy = fnSy
        if fnTn > 0 then
          fnRgx = fnTx(fnTn - 1)
          fnRgy = fnTy(fnTn - 1)
        end if
        fnVx = (fnBc mod hnCols) * 4 + 1
        fnVy = (fnBc \ hnCols) * 3 + 1
        fnOk = 0
        fnR = 1
        while fnR <= 4 and fnOk = 0
          fnE = 0
          while fnE < 8 * fnR and fnOk = 0
            if fnE < 2 * fnR then
              fnUx = fnVx - fnR + fnE
              fnUy = fnVy - fnR
            else
              if fnE < 4 * fnR then
                fnUx = fnVx + fnR
                fnUy = fnVy - fnR + fnE - 2 * fnR
              else
                if fnE < 6 * fnR then
                  fnUx = fnVx + fnR - (fnE - 4 * fnR)
                  fnUy = fnVy + fnR
                else
                  fnUx = fnVx - fnR
                  fnUy = fnVy + fnR - (fnE - 6 * fnR)
                end if
              end if
            end if
            if tilePassable(fnUx, fnUy) = 1 then
              fnOk = 1
              fnRgx = fnUx
              fnRgy = fnUy
            end if
            fnE = fnE + 1
          wend
          fnR = fnR + 1
        wend
        fnRid = 0
        f2Re = 1
      end if
    end if
    if fnHallTo = 1 or fnHallTo = 4 or (fnHallTo = 2 and fnHd = 0) then
      fnProg = worldTick
    end if
    if worldTick - fnProg > fnStall then
      fnEnd = 1
    end if
    ' one cutter at a time (one tile beside the tree is open, and a peon that finds it taken cuts another tree);
    ' it carries one tree home, then mines again and the next gold peon with empty hands takes its place
    if fnAs >= 0 then
      if ecPid(fnAs) <> fnAid or ecRole(fnAs) <> 4 then
        fnAs = -1
      end if
    end if
    if fnAs >= 0 then
      ecI = ecSeen(fnAs) - 1
      if ecI >= 0 then
        fnSt = obsState(ecI)
        ' our halls near the corridor mouth: finished (a drop-off) and any (a site still building)
        fnHd = 0
        fnHa = 0
        fnK = 0
        while fnK < ownBuildings
          if obsKind(fnK) = 1 and (obsSub(fnK) = 0 or obsSub(fnK) = 3) then
            if distance(obsX(fnK), obsY(fnK), fnSx, fnSy) <= fnHallFar then
              fnHa = 1
              if obsUnderConstruction(fnK) = 0 then
                fnHd = 1
              end if
            end if
          end if
          fnK = fnK + 1
        wend
        ' a drop-off site that died is ordered once more
        if fnHallTo = 2 and fnHa = 0 then
          fnHallTo = 1
          fnHr = 0
          fnHb = 999
          fnHallN = fnHallN + 1
          if fnHallN >= 3 then
            fnHallTo = 3
          end if
        end if
        if fnEnd = 1 or ((fnSt = 10 or fnSt = 11) and fnHd = 0) then
          ecRole(fnAs) = 1
          ecAt(fnAs) = ecMine
          ecR = harvest(fnAid, ecMine, 0)
          fnAs = -1
        else
          if fnHallTo = 1 then
            ' the drop-off site, one row of origins a call: the nearest Town Hall (4x3) or, where the gold mine gap leaves no
            ' room, Lumber Mill (2x2) with an open ring, one ring tile reached from home with no tree, 3 or more
            ' tiles from the corridor mouth
            fnVy = fnSy - 10 + fnHr
            fnVx = fnSx - 12
            while fnVx <= fnSx + 9 and fnHallTo = 1
              if distance(fnVx + 1, fnVy + 1, fnSx, fnSy) >= 3 and canPlace(fnHk, fnVx, fnVy) <> 0 then
                fnOk = 1
                fnRe = 0
                fnE = 0
                while fnE < (fnHw + 2) * (fnHh + 2) and fnOk = 1
                  fnUx = fnVx - 1 + (fnE mod (fnHw + 2))
                  fnUy = fnVy - 1 + (fnE \ (fnHw + 2))
                  if tilePassable(fnUx, fnUy) = 0 then
                    fnOk = 0
                  else
                    fnV2 = fnUy * mapSize + fnUx
                    if fnC(fnV2) \ 64 = fnGen and (fnC(fnV2) \ 4) mod 16 = 0 then
                      fnRe = 1
                    end if
                  end if
                  fnE = fnE + 1
                wend
                if fnOk = 1 and fnRe = 1 and distance(fnVx + 1, fnVy + 1, fnSx, fnSy) < fnHb then
                  fnHb = distance(fnVx + 1, fnVy + 1, fnSx, fnSy)
                  fnHx = fnVx
                  fnHy = fnVy
                end if
              end if
              fnVx = fnVx + 1
            wend
            fnHr = fnHr + 1
            if fnHr > 18 and fnHb < 999 then
              fnHallTo = 4
            end if
            if fnHallTo = 1 and fnHr > 18 then
              fnHallTo = 3
              if fnHk = 0 then
                fnHk = 3
                fnHw = 2
                fnHh = 2
                fnHg = buildCostGold(3)
                fnHwd = buildCostWood(3)
                fnHr = 0
                fnHb = 999
                fnHallTo = 1
              end if
            end if
          end if
          ' ordered when the cutter is near and empty-handed, so the site's stall rule does not cancel it
          if fnHallTo = 4 and gold >= fnHg and wood >= fnHwd and obsCarrying(ecI) = 0 and fnSt <> 5 and fnSt <> 17 and fnSt <> 12 and fnSt <> 13 and distance(obsX(ecI), obsY(ecI), fnSx, fnSy) <= 12 then
            if build(fnAid, fnHk, fnHx, fnHy) <> 0 then
              fnHallTo = 2
              ' the cutter now walks to build; the tree order below must not replace that
              fnSt = 12
              print "fnB hall", worldTick, fnHx, fnHy
            else
              fnHallTo = 1
              fnHr = 0
              fnHb = 999
              fnHallN = fnHallN + 1
              if fnHallN >= 3 then
                fnHallTo = 3
              end if
            end if
          end if
          if fnHallTo = 1 or fnHallTo = 4 then
            ' wait at the mouth, empty-handed, for the drop-off order
            if worldTick mod 96 = 0 and fnSt <> 5 and fnSt <> 17 and fnSt <> 12 and fnSt <> 13 and obsCarrying(ecI) = 0 and (fnSt = 8 or fnSt = 9 or (obsIdle(ecI) = 1 and distance(obsX(ecI), obsY(ecI), fnSx, fnSy) > 2)) then
              ecR = moveUnit(fnAid, fnSx, fnSy)
            end if
          else
            if worldTick mod 96 = 0 and fnAs2 < 0 and fnSt <> 5 and fnSt <> 17 and fnSt <> 12 and fnSt <> 13 and obsCarrying(ecI) = 0 and (distance(obsX(ecI), obsY(ecI), fnTx(fnFi), fnTy(fnFi)) > 1 or obsIdle(ecI) = 1) then
              ecR = harvest(fnAid, fnTy(fnFi) * mapSize + fnTx(fnFi), 1)
            end if
          end if
        end if
      end if
    end if
    if fnAs < 0 and fnEnd = 0 then
      fnBd = 9999
      ecS = 0
      while ecS < ecSlots
        ecI = ecSeen(ecS) - 1
        if ecI >= 0 and ecRole(ecS) = 1 then
          if obsCarrying(ecI) = 0 and obsState(ecI) <> 5 and obsState(ecI) <> 17 then
            fnD = distance(obsX(ecI), obsY(ecI), fnTx(fnFi), fnTy(fnFi))
            if fnD < fnBd then
              fnBd = fnD
              fnAs = ecS
            end if
          end if
        end if
        ecS = ecS + 1
      wend
      if fnAs >= 0 then
        fnAid = ecPid(fnAs)
        if fnHallTo = 1 or fnHallTo = 4 then
          fnOk = moveUnit(fnAid, fnSx, fnSy)
        else
          fnOk = harvest(fnAid, fnTy(fnFi) * mapSize + fnTx(fnFi), 1)
        end if
        if fnOk <> 0 then
          ecRole(fnAs) = 4
          ecTree(fnAs) = -1
        else
          fnAs = -1
        end if
      end if
    end if
    ' a second cutter (patch_cut2): the token holder chops the frontier tree, the other waits at the mouth; the token
    ' passes when its holder carries its wood away
    if fnAs2 >= 0 then
      if ecPid(fnAs2) <> fnAid2 or ecRole(fnAs2) <> 4 then
        fnAs2 = -1
      else
        if fnEnd = 1 or fnAs < 0 then
          ecRole(fnAs2) = 1
          ecAt(fnAs2) = ecMine
          ecR = harvest(fnAid2, ecMine, 0)
          fnAs2 = -1
        end if
      end if
    end if
    if fnAs2 < 0 then
      fnTok = 1
    end if
    if fnAs2 >= 0 and worldTick mod 48 = 0 then
      fnI1 = ecSeen(fnAs) - 1
      fnI2 = ecSeen(fnAs2) - 1
      if fnI1 >= 0 and fnI2 >= 0 then
        ' (a chopping peon already carries part of its tree: the token passes on states 10-11, to a peon at the mouth)
        if fnTok = 1 and (obsState(fnI1) = 10 or obsState(fnI1) = 11) and obsCarrying(fnI2) = 0 and distance(obsX(fnI2), obsY(fnI2), fnSx, fnSy) <= 6 then
          fnTok = 2
        else
          if fnTok = 2 and (obsState(fnI2) = 10 or obsState(fnI2) = 11) and obsCarrying(fnI1) = 0 and distance(obsX(fnI1), obsY(fnI1), fnSx, fnSy) <= 6 then
            fnTok = 1
          end if
        end if
        fnK = 1
        while fnK <= 2
          fnE = fnI1
          fnU = fnAid
          if fnK = 2 then
            fnE = fnI2
            fnU = fnAid2
          end if
          fnS2 = obsState(fnE)
          if obsCarrying(fnE) = 0 and fnS2 <> 5 and fnS2 <> 17 and fnS2 <> 12 and fnS2 <> 13 then
            if fnK = fnTok then
              if (fnS2 <> 8 and fnS2 <> 9) or distance(obsX(fnE), obsY(fnE), fnTx(fnFi), fnTy(fnFi)) > 1 then
                ecR = harvest(fnU, fnTy(fnFi) * mapSize + fnTx(fnFi), 1)
              end if
            else
              if fnS2 = 8 or fnS2 = 9 or (fnS2 = 0 and distance(obsX(fnE), obsY(fnE), fnWx, fnWy) > 1) then
                ecR = moveUnit(fnU, fnWx, fnWy)
              end if
            end if
          end if
          fnK = fnK + 1
        wend
      end if
    end if
    if fnAs2 < 0 and fnAs >= 0 and fnEnd = 0 and fnWx >= 0 and fnFi + 1 < fnTn and (fnHallTo = 0 or fnHd = 1) then
      fnBd = 9999
      ecS = 0
      while ecS < ecSlots
        ecI = ecSeen(ecS) - 1
        if ecI >= 0 and ecRole(ecS) = 1 then
          if obsCarrying(ecI) = 0 and obsState(ecI) <> 5 and obsState(ecI) <> 17 then
            fnD = distance(obsX(ecI), obsY(ecI), fnSx, fnSy)
            if fnD < fnBd then
              fnBd = fnD
              fnAs2 = ecS
            end if
          end if
        end if
        ecS = ecS + 1
      wend
      if fnAs2 >= 0 then
        fnAid2 = ecPid(fnAs2)
        if moveUnit(fnAid2, fnWx, fnWy) <> 0 then
          ecRole(fnAs2) = 4
          ecTree(fnAs2) = -1
          fnTok = 1
        else
          fnAs2 = -1
        end if
      end if
    end if
    if fnEnd = 1 then
      fnBs = 0
      fnNext = worldTick + fnGap
    end if
  end if
end if
' ===== END POCKET BREACH =====
' peons, then army
pnLow = 0
if ecPeons < pnMin and worldTick >= pnAt and gold - ecResG >= 400 then
  pnLow = 1
end if
if pnOpen > 0 and twNear = 1 and twTgt0 = 1 and worldTick < pnAt and ecPeons < pnOpen and gold - ecResG >= 400 then
  pnLow = 1
end if
if ecHall <> 0 and ecPeons + trainingCount(ecHall) < ecWantMine + ecWantCut and foodUsed < foodCap and (worldTick >= dfAlarmUntil or pnLow = 1) then
  if ecBarracksN > 0 or ecPeonsFirst = 1 or ecWant <> 2 or ecG >= 400 or pnLow = 1 then
    if (ecG >= 400 or pnLow = 1) and canTrain(ecHall, 0) <> 0 then
      if train(ecHall, 0) <> 0 then
        ecG = ecG - 400
      end if
    end if
  end if
end if
' ===== HALL TOWERS (tw*, beliy5) =====
' Armed Towers beside the home hall, toward the map centre; one new site only once every tower is armed.
' twTgt0: we are the host enemyPlayer of a living enemy (twNear=1), computed every decision
twTgt0 = 1
if twNear = 1 then
  twTgt0 = 0
end if
if twNear = 1 and dfInit = 1 then
  twE = 0
  while twE < neighborCount
    twP = neighbor(twE)
    if relation(twP) = 2 then
      twBest = selfPlayer
      twBd = distance(dfSx(twP), dfSy(twP), dfSx(selfPlayer), dfSy(selfPlayer))
      twQ = 0
      while twQ < neighborCount
        twR = neighbor(twQ)
        if relation(twR) = 3 then
          twD = distance(dfSx(twP), dfSy(twP), dfSx(twR), dfSy(twR))
          if twD < twBd or (twD = twBd and twR < twBest) then
            twBest = twR
            twBd = twD
          end if
        end if
        twQ = twQ + 1
      wend
      if twBest = selfPlayer then
        twTgt0 = 1
      end if
    end if
    twE = twE + 1
  wend
end if
if worldTick >= twAt and ecHall <> 0 and worldTick >= twNext then
  twN = 0
  twBare = 0
  ecI = 0
  while ecI < obsCount and obsKind(ecI) = 1
    if obsOwner(ecI) = selfPlayer and obsSub(ecI) = 4 then
      twN = twN + 1
      if obsUnderConstruction(ecI) = 1 then
        twBare = 1
      else
        twId = obsId(ecI)
        if towerUpgrade(twId) = 0 and towerUpgradeTarget(twId) = 0 then
          twBare = 1
          if canUpgradeTower(twId, twPath) <> 0 and gold >= towerUpgradeGold(twPath) and wood >= towerUpgradeWood(twPath) then
            if upgradeTower(twId, twPath) <> 0 then
              ecG = ecG - towerUpgradeGold(twPath)
            end if
          else
            ecG = ecG - towerUpgradeGold(twPath)
          end if
        end if
        if towerUpgradeTarget(twId) <> 0 then
          twBare = 1
        end if
      end if
    end if
    ecI = ecI + 1
  wend
  twKind = 4
  if twPath = 1 and pkMillN = 0 then
    twKind = 3
  end if
  twTgt = twTgt0
  if twRaid > 0 and dfFoeW >= twRaid then
    twRaided = 1
  end if
  if twRaid > 0 and twRaided = 0 then
    twTgt = 0
  end if
  twFree = gold - ecResG
  if twPri = 0 then
    twFree = ecG
  end if
  if twN < twMax and twBare = 0 and twTgt = 1 and (twPath = 1 or tkSmith <> 0) and (twKind = 4 or pkMillN = 0) then
    if twFree >= buildCostGold(twKind) + twKeep and wood - ecResW >= buildCostWood(twKind) then
      twB = ecBuilderCand
      twBs = -1
      ecS = 0
      while ecS < ecSlots
        ecI = ecSeen(ecS) - 1
        if ecI >= 0 then
          if ecPid(ecS) = twB then
            twBs = ecS
          end if
          if twB = 0 and obsCarrying(ecI) = 0 and obsState(ecI) <> 5 and obsState(ecI) <> 17 and obsState(ecI) <> 13 and ecRole(ecS) <> 3 and ecRole(ecS) <> 4 then
            twB = ecPid(ecS)
            twBs = ecS
          end if
        end if
        ecS = ecS + 1
      wend
      if twB <> 0 then
        twSide = 1
        if ecHallX + 2 > mapSize \ 2 then
          twSide = -1
        end if
        twAx = ecHallX + 1 + twSide * twX
        twAy = ecHallY + twY
        if twN mod 2 = 0 then
          twAy = ecHallY - 1 - twY
        end if
        if twKind = 3 then
          twAx = ecHallX + 1 - twSide * twX
          twAy = ecHallY
        end if
        twKeepWant = ecWant
        twKeepB = ecBuilder
        ecWant = twKind
        ecBuilder = twB
        ecSiteW = buildWidth(twKind)
        ecSiteD = buildDepth(twKind)
        ecLane = 1
        ecPlaced = 0
        ecFails = 0
        call ecTrySite(twAx, twAy)
        twGap = 1
        while twGap <= 6 and ecPlaced = 0
          twO = twAx - twGap
          while twO <= twAx + twGap and ecPlaced = 0
            call ecTrySite(twO, twAy - twGap)
            call ecTrySite(twO, twAy + twGap)
            twO = twO + 1
          wend
          twO = twAy - twGap + 1
          while twO < twAy + twGap and ecPlaced = 0
            call ecTrySite(twAx - twGap, twO)
            call ecTrySite(twAx + twGap, twO)
            twO = twO + 1
          wend
          twGap = twGap + 1
        wend
        if ecPlaced > 0 then
          ecG = ecG - buildCostGold(twKind)
          if twBs >= 0 then
            ecRole(twBs) = 3
            ecTree(twBs) = -1
          end if
          twNext = worldTick + 48
        else
          twNext = worldTick + 240
        end if
        ecWant = twKeepWant
        ecBuilder = twKeepB
      end if
    end if
  end if
end if
' ===== END HALL TOWERS =====
pkKeep = ecArmyKind
archerWoodReserve = 0
if ecFreeFood <= ecFarmLead + 2 then
  archerWoodReserve = buildCostWood(1)
end if
cpW = 200
if ecFreeFood <= ecFarmLead + 2 then
  cpW = 200 + cpWood
end if
hybridSiegeReady = 0
if pkMill <> 0 and tkSmith <> 0 and pkArchN > 0 and siegeHealthy >= 8 and siegeSafe = 1 then
  if tcTw = 1 or cpOn = 1 then hybridSiegeReady = 1
end if
if ecBarracksDone > 0 then
  ecI = 0
  while ecI < obsCount and obsKind(ecI) = 1
    if obsOwner(ecI) = selfPlayer and obsSub(ecI) = 2 and obsUnderConstruction(ecI) = 0 then
      ecBid = obsId(ecI)
      archerTrainKind = ecArmyKind
      if obsIdle(ecI) = 1 and (ecArmyKind = 1 or ecArmyKind = 4) and pkMill <> 0 and archerScreenN >= 2 and pkArchN + archerQueuedN < archerScreenN then
        if ecG >= unitCostGold(2) and ecW >= unitCostWood(2) + archerWoodReserve and canTrain(ecBid, 2) <> 0 then
          archerTrainKind = 2
        end if
      end if
      if obsIdle(ecI) = 1 and hybridSiegeReady = 1 and ecW >= cpW and cpCatN < 10 and cpCatN * 3 < siegeFoot then
        if ecG >= unitCostGold(5) and canTrain(ecBid, 5) <> 0 then
          archerTrainKind = 5
        end if
      end if
      if obsIdle(ecI) = 1 and ecG >= unitCostGold(archerTrainKind) and foodUsed < foodCap then
        if canTrain(ecBid, archerTrainKind) <> 0 then
          if train(ecBid, archerTrainKind) <> 0 then
            ecG = ecG - unitCostGold(archerTrainKind)
            ecW = ecW - unitCostWood(archerTrainKind)
            ecArmyTrained = ecArmyTrained + 1
            if archerTrainKind = 2 then archerQueuedN = archerQueuedN + 1
            if archerTrainKind = 5 then
              cpCatN = cpCatN + 1
              ecArmyKind = pkKeep
            end if
          end if
        end if
      end if
    end if
    ecI = ecI + 1
  wend
end if
ecArmyKind = pkKeep
' ===== END ECONOMY CORE =====

' ===== ARMY (conq1g) =====
' Inputs from the core: ecArmyCount, ecArmyId(), ecHallX/Y.
if mxInit = 0 then
  mxInit = 1
  mcEvery = 2           ' 0..8 ticks between combatMicro calls for a fighter in contact (0 = never; 400 work a call)
  mxTarget = -1
  mxCos(0) = 1000
  mxSin(0) = 0
  mxCos(1) = 500
  mxSin(1) = 866
  mxCos(2) = -500
  mxSin(2) = 866
  mxCos(3) = -1000
  mxSin(3) = 0
  mxCos(4) = -500
  mxSin(4) = -866
  mxCos(5) = 500
  mxSin(5) = -866
end if

' Target: aaron v8 (a8P) while it lives, if its start hall is within a8Reach tiles; else the nearest living rival (the host gives its start hall).
a8Want = enemyPlayer
mxHomeX = enemyHomeX
mxHomeY = enemyHomeY
if a8P >= 0 and ((nhHall = 0 and worldTick >= dfScanAt + 8) or nhA8Off = 0) then
  mxK = 0
  while mxK < neighborCount
    if neighbor(mxK) = a8P and distance(homeX, homeY, dfSx(a8P), dfSy(a8P)) <= a8Reach then
      a8Want = a8P
      mxHomeX = dfSx(a8P)
      mxHomeY = dfSy(a8P)
    end if
    mxK = mxK + 1
  wend
end if
if nhHall = 1 and nhFirst = 1 then
  mxK = 0
  while mxK < neighborCount
    if neighbor(mxK) = njP then
      a8Want = njP
      mxHomeX = dfSx(njP)
      mxHomeY = dfSy(njP)
    end if
    mxK = mxK + 1
  wend
end if

' our halls and hall sites: raids are measured from each; a finished hall below half hp is hurt
dfOwnN = 0
mxI = 0
while mxI < ownBuildings
  if obsSub(mxI) = 0 and dfOwnN < 16 then
    dfOwnX(dfOwnN) = obsX(mxI)
    dfOwnY(dfOwnN) = obsY(mxI)
    dfOwnHurt(dfOwnN) = 0
    if obsUnderConstruction(mxI) = 0 and obsHp(mxI) * 2 < obsMaxHp(mxI) then
      dfOwnHurt(dfOwnN) = 1
    end if
    dfOwnN = dfOwnN + 1
  end if
  mxI = mxI + 1
wend
' each seat's start hall (Battle Map, lane6 patch_pos): lane k's mines are ids 10 + 11k (left seat k), 15 + 11k (right seat k + 3);
' the start hall origin is the mine origin - (9, 0) on the left half, + (8, 0) on the right half
if dfInit = 0 then
  dfInit = 1
  mxK = 0
  while mxK < 8
    dfSx(mxK) = -999
    dfSy(mxK) = -999
    if mxK < playerCount then
      mxI = obsIndexOf(10 + 11 * (mxK mod (playerCount \ 2)) + 5 * (mxK \ (playerCount \ 2)))
      if mxI >= 0 then
        dfSx(mxK) = obsX(mxI) - 9
        if obsX(mxI) * 2 > mapSize then
          dfSx(mxK) = obsX(mxI) + 8
        end if
        dfSy(mxK) = obsY(mxI)
      end if
    end if
    mxK = mxK + 1
  wend
end if
' known halls (patch_known): 8 a seat, its start hall first, then each of its halls seen; a razed one is forgotten
if gkInit = 0 then
  gkInit = 1
  gkK = 0
  while gkK < 64
    gkHx(gkK) = -999
    gkK = gkK + 1
  wend
  gkK = 0
  while gkK < 8
    if gkK <> selfPlayer and dfSx(gkK) > -999 then
      gkHx(gkK * 8) = dfSx(gkK)
      gkHy(gkK * 8) = dfSy(gkK)
    end if
    gkNo(gkK) = -1
    gkK = gkK + 1
  wend
end if
gkRem = 0
if worldTick mod 24 = 0 then
  gkRem = 1
  gkK = 0
  while gkK < 8
    gkKn(gkK) = 0
    gkJ = 0
    while gkJ < 8
      gkC = gkK * 8 + gkJ
      if gkHx(gkC) > -999 then
        if tilePassable(gkHx(gkC) + 1, gkHy(gkC) + 1) = 1 then
          gkHx(gkC) = -999
        else
          gkKn(gkK) = gkKn(gkK) + 1
        end if
      end if
      gkJ = gkJ + 1
    wend
    if gkKn(gkK) > 0 then
      gkNo(gkK) = -1
    else
      if gkNo(gkK) < 0 then
        gkNo(gkK) = worldTick
      end if
    end if
    gkK = gkK + 1
  wend
end if
if gkOn = 1 and a8Want >= 0 then
  if gkKn(a8Want) = 0 and gkNo(a8Want) >= 0 and worldTick - gkNo(a8Want) >= gkGrace then
    gkPick = -1
    gkBest = 9999
    gkK = 0
    while gkK < neighborCount
      gkP = neighbor(gkK)
      if relation(gkP) = 2 and gkKn(gkP) > 0 then
        gkD = distance(homeX, homeY, dfSx(gkP), dfSy(gkP))
        if gkP = mxTarget then
          gkD = -1
        end if
        if gkD < gkBest then
          gkBest = gkD
          gkPick = gkP
        end if
      end if
      gkK = gkK + 1
    wend
    if gkPick >= 0 then
      a8Want = gkPick
      gkBest = 9999
      gkJ = 0
      while gkJ < 8
        gkC = gkPick * 8 + gkJ
        if gkHx(gkC) > -999 then
          gkD = distance(gkHx(gkC), gkHy(gkC), dfSx(gkPick), dfSy(gkPick))
          if gkD < gkBest then
            gkBest = gkD
            mxHomeX = gkHx(gkC)
            mxHomeY = gkHy(gkC)
          end if
        end if
        gkJ = gkJ + 1
      wend
    end if
  end if
end if
' the hall scan (nightjar's second hall stands 5 and 4 tiles off its start hall): one rival a tick from dfScanAt;
' a closed 4x3 block within 7 tiles, its start hall left out, is a new hall (none at tick 1 on N1, N5, G0)
dfK = worldTick - dfScanAt
if dfScanAt > 0 and dfK >= 0 and dfK < 8 and njP < 0 then
  if dfK <> selfPlayer and relation(dfK) <> 3 and dfSx(dfK) > -999 then
    if distance(homeX, homeY, dfSx(dfK), dfSy(dfK)) <= dfNearR then
      dfJ = 0
      while dfJ < 15
        dfRun = 0
        dfI = 0
        while dfI < 15
          dfRun = dfRun + 1
          dfAx = dfI - 7
          dfAy = dfJ - 7
          if tilePassable(dfSx(dfK) + dfAx, dfSy(dfK) + dfAy) = 1 or (dfAx >= 0 and dfAx <= 3 and dfAy >= 0 and dfAy <= 2) then
            dfRun = 0
          end if
          dfRunA(dfJ * 15 + dfI) = dfRun
          if dfJ >= 2 and dfRun >= 4 then
            if dfRunA((dfJ - 1) * 15 + dfI) >= 4 and dfRunA((dfJ - 2) * 15 + dfI) >= 4 then
              njP = dfK
            end if
          end if
          dfI = dfI + 1
        wend
        dfJ = dfJ + 1
      wend
      if njP >= 0 then
        nhHall = 1
        print "njP", njP, "hall", worldTick
      end if
    end if
  end if
end if
' aaron v8's scan: a cell of the hall-hunt lattice (open at tick 0) now blocked within a8R tiles of a rival's start
' hall, inside a closed 4x3 block a8MinD or more tiles from its owner's start hall (owner: seat of the nearest mine)
a8K = worldTick - a8At
if a8K >= 0 and a8K < 8 and a8P < 0 then
  if a8K <> selfPlayer and relation(a8K) <> 3 and dfSx(a8K) > -999 then
    a8J = (dfSy(a8K) + 1 - a8R) \ 3
    if a8J < 0 then
      a8J = 0
    end if
    while a8J * 3 + 1 <= dfSy(a8K) + 1 + a8R and a8J < hnRows
      a8I = (dfSx(a8K) + 2 - a8R) \ 4
      if a8I < 0 then
        a8I = 0
      end if
      while a8I * 4 + 1 <= dfSx(a8K) + 2 + a8R and a8I < hnCols
        a8X = a8I * 4 + 1
        a8Y = a8J * 3 + 1
        if hnBase(a8J * hnCols + a8I) = 0 and tilePassable(a8X, a8Y) = 0 then
          ' the owner: the seat of the nearest mine (seat p's mines are ids 10 + 3p to 12 + 3p)
          a8Own = -1
          a8D = 9999
          a8M = 10
          while a8M < 10 + 11 * (playerCount \ 2)
            if (a8M - 10) mod 11 < 10 then
              a8E = distance(a8X, a8Y, obsX(obsIndexOf(a8M)), obsY(obsIndexOf(a8M)))
              if a8E < a8D then
                a8D = a8E
                a8Own = (a8M - 10) \ 11 + (playerCount \ 2) * (((a8M - 10) mod 11) \ 5)
              end if
            end if
            a8M = a8M + 1
          wend
          a8Best = 999
          a8Nj = 0
          a8Oy = a8Y - 2
          while a8Oy <= a8Y
            a8Ox = a8X - 3
            while a8Ox <= a8X
              a8Shut = 1
              a8B = 0
              while a8B < 12 and a8Shut = 1
                if tilePassable(a8Ox + (a8B mod 4), a8Oy + (a8B \ 4)) = 1 then
                  a8Shut = 0
                end if
                a8B = a8B + 1
              wend
              ' a closed block on nightjar's tick-1 hall spot, (-5, -4) or (-5, 4) from its start hall (16 of 16 N6
              ' games, 11 of 11 in round 2620), is nightjar's hall, not aaron's
              if a8Shut = 1 and a8Ox - dfSx(a8Own) = -5 and (a8Oy - dfSy(a8Own) = -4 or a8Oy - dfSy(a8Own) = 4) then
                a8Nj = 1
              end if
              if a8Shut = 1 and distance(a8Ox, a8Oy, dfSx(a8Own), dfSy(a8Own)) < a8Best then
                a8Best = distance(a8Ox, a8Oy, dfSx(a8Own), dfSy(a8Own))
              end if
              a8Ox = a8Ox + 1
            wend
            a8Oy = a8Oy + 1
          wend
          if a8Nj = 1 then
            a8Best = 999
          end if
          if a8Best >= a8MinD and a8Best < 999 and a8Own <> selfPlayer and relation(a8Own) <> 3 then
            a8P = a8Own
            print "a8P", a8P, "hall", worldTick, a8X, a8Y, a8Best
          end if
        end if
        a8I = a8I + 1
      wend
      a8J = a8J + 1
    wend
  end if
end if
mxK = 0
while mxK < 8
  dfNearW(mxK) = 0
  dfNearK(mxK) = 0
  mxK = mxK + 1
wend
dfFoeW = 0
dfTgtNow = 0
dfFocusHp = 99999
dfBest = 999
dfHitK = 0
dfThreat = 0
' --- one scan for the target hall and for threats at home ---
mxHall = 0
f2Hall = 0
mxThreat = 0
mxI = 0
while mxI < 8
  mxLive(mxI) = 0
  mxI = mxI + 1
wend
mxI = 0
tmN = 0
t5En = 0
while mxI < neighborCount
  tmP = neighbor(mxI)
  if relation(tmP) = 2 then
    mxLive(tmP) = 1
    t5En = t5En + 1
  end if
  if relation(tmP) = 3 then
    tmA(tmN) = tmP
    tmAx(tmN) = dfSx(tmP)
    tmAy(tmN) = dfSy(tmP)
    tmCnt(tmN) = 0
    tmDef(tmN) = 0
    tmBd(tmN) = 999
    tmN = tmN + 1
  end if
  mxI = mxI + 1
wend
tmFN = 0
if tmN > 0 then
  if tmSent = 0 and tmFocus = 1 then
    tmSent = 1
    tmQ = 0
    while tmQ < tmN
      tmR = sendChat(tmA(tmQ), "lvd team f2")
      tmQ = tmQ + 1
    wend
  end if
  while mailboxCount() > 0
    tmM$ = pullMailbox$()
    if tmM$ = "lvd team f2" and mailboxId() >= 0 and mailboxId() < 8 then
      tmF(mailboxId()) = 1
    end if
  wend
  tmQ = 0
  while tmQ < tmN
    tmFN = tmFN + tmF(tmA(tmQ))
    tmQ = tmQ + 1
  wend
end if
tmWant = a8Want
mxEx = mxHomeX
mxEy = mxHomeY
if tmFN > 0 and tmFocus = 1 then
  tmSx = dfSx(selfPlayer)
  tmSy = dfSy(selfPlayer)
  tmBest = 999999
  tmR = 0
  while tmR < neighborCount
    tmP = neighbor(tmR)
    if relation(tmP) = 2 then
      tmEx = dfSx(tmP)
      tmEy = dfSy(tmP)
      tmS = distance(tmEx, tmEy, tmSx, tmSy)
      tmQ = 0
      while tmQ < tmN
        tmS = tmS + tmF(tmA(tmQ)) * distance(tmEx, tmEy, tmAx(tmQ), tmAy(tmQ))
        tmQ = tmQ + 1
      wend
      if tmS < tmBest or (tmS = tmBest and tmP < tmWant) then
        tmBest = tmS
        tmWant = tmP
        mxEx = tmEx
        mxEy = tmEy
      end if
    end if
    tmR = tmR + 1
  wend
end if
if tmWant <> mxTarget then
  mxTarget = tmWant
  mxSeenTick = worldTick
  mxSweep = 0
end if
mxHomeX = mxEx
mxHomeY = mxEy
mxI = 0
while mxI < obsCount
  mxOwner = obsOwner(mxI)
  if mxOwner >= 0 and mxOwner <> selfPlayer then
    if obsKind(mxI) = 1 then
      if mxOwner = f2T and obsSub(mxI) = 0 and f2T >= 0 then
        f2Hall = obsId(mxI)
        f2HallX = obsX(mxI)
        f2HallY = obsY(mxI)
      end if
      if njP < 0 and obsSub(mxI) = 7 and worldTick < dfSmithBy and mxOwner <> a8P and relation(mxOwner) <> 3 then
        njP = mxOwner
        print "njP", njP, "smith", worldTick
      end if
      if gkRem = 1 and obsSub(mxI) = 0 and mxLive(mxOwner) = 1 then
        gkB = mxOwner * 8
        gkF = -1
        gkJ = 0
        while gkJ < 8
          if gkHx(gkB + gkJ) = obsX(mxI) and gkHy(gkB + gkJ) = obsY(mxI) then
            gkF = 99
          end if
          if gkF < 0 and gkHx(gkB + gkJ) = -999 then
            gkF = gkJ
          end if
          gkJ = gkJ + 1
        wend
        if gkF >= 0 and gkF < 8 then
          gkHx(gkB + gkF) = obsX(mxI)
          gkHy(gkB + gkF) = obsY(mxI)
        end if
      end if
      if mxOwner = mxTarget and obsSub(mxI) = 0 then
        mxHall = obsId(mxI)
        mxHallX = obsX(mxI)
        mxHallY = obsY(mxI)
        mxSeenTick = worldTick
      end if
    end if
    if obsKind(mxI) = 2 then
      if obsSub(mxI) <> 0 and mxLive(mxOwner) = 1 then
        mcCell(obsX(mxI) \ 4 + 1 + 54 * (obsY(mxI) \ 4 + 1)) = worldTick + 1
      end if
      if tmN > 0 and obsSub(mxI) <> 0 and mxLive(mxOwner) = 1 then
        tmWt = 1
        if obsSub(mxI) = 4 then
          tmWt = 2
        end if
        tmQ = 0
        while tmQ < tmN
          tmD = distance(obsX(mxI), obsY(mxI), tmAx(tmQ), tmAy(tmQ))
          if tmD < mxGuard then
            tmCnt(tmQ) = tmCnt(tmQ) + tmWt
            if tmD < tmBd(tmQ) then
              tmBd(tmQ) = tmD
              tmBx(tmQ) = obsX(mxI)
              tmBy(tmQ) = obsY(mxI)
            end if
          end if
          tmQ = tmQ + 1
        wend
      end if
      if tmN > 0 and obsSub(mxI) <> 0 and relation(mxOwner) = 3 then
        tmQ = 0
        while tmQ < tmN
          if tmA(tmQ) = mxOwner and distance(obsX(mxI), obsY(mxI), tmAx(tmQ), tmAy(tmQ)) < mxGuard then
            tmDef(tmQ) = tmDef(tmQ) + 1
            if obsSub(mxI) = 4 then
              tmDef(tmQ) = tmDef(tmQ) + 1
            end if
          end if
          tmQ = tmQ + 1
        wend
      end if
      if obsSub(mxI) <> 0 and mxLive(mxOwner) = 1 and distance(obsX(mxI), obsY(mxI), ecHallX, ecHallY) < mxGuard then
        mxThreat = 1
        mxThreatX = obsX(mxI)
        mxThreatY = obsY(mxI)
      end if
      if obsSub(mxI) <> 0 and mxLive(mxOwner) = 1 then
        dfD = 999
        mxK = 0
        while mxK < dfOwnN
          dfE = distance(obsX(mxI), obsY(mxI), dfOwnX(mxK), dfOwnY(mxK))
          if dfE < dfD then
            dfD = dfE
            dfDk = mxK
          end if
          mxK = mxK + 1
        wend
        ' a rival's fighters within dfHomeR tiles of its own start hall are at home, not a raid
        dfOut = 0
        if distance(obsX(mxI), obsY(mxI), dfSx(mxOwner), dfSy(mxOwner)) > dfHomeR then
          dfOut = 1
        end if
        dfW = 1
        if obsSub(mxI) = 4 then
          dfW = 2
          if njP < 0 and worldTick < dfKnightBy and mxOwner <> a8P then
            njP = mxOwner
            print "njP", njP, "knight", worldTick
          end if
          if dfD < dfSeeR and dfOut = 1 then
            dfNearK(mxOwner) = 1
            if mxOwner = njP then
              dfDangerUntil = worldTick + dfDanger
            end if
          end if
        end if
        if dfD < dfSeeR and dfOut = 1 then
          dfNearW(mxOwner) = dfNearW(mxOwner) + dfW
        end if
        if mxOwner = mxTarget then
          dfTgtNow = dfTgtNow + dfW
        end if
        if dfD < mxGuard then
          dfOut = 1
        end if
        if dfD < dfSeeAlarm and dfOut = 1 then
          dfFoeW = dfFoeW + dfW
          if obsHp(mxI) < dfFocusHp then
            dfFocusHp = obsHp(mxI)
            dfFocus = obsId(mxI)
            dfFocusX = obsX(mxI)
            dfFocusY = obsY(mxI)
          end if
          if dfD < mxGuard then
            dfThreat = 1
          end if
          if dfD < dfBest then
            dfBest = dfD
            dfHitK = dfDk
            dfThX = obsX(mxI)
            dfThY = obsY(mxI)
          end if
        end if
      end if
    end if
  end if
  mxI = mxI + 1
wend

' the researched-Knight rival: its army near our halls early also marks it; the defence runs while it lives
mxK = 0
while mxK < 8 and njP < 0
  if worldTick < dfMarchBy and dfNearK(mxK) = 1 and dfNearW(mxK) >= dfWaveW and mxK <> a8P then
    njP = mxK
    print "njP", njP, "march", worldTick
  end if
  mxK = mxK + 1
wend
dfOn = 0
if njP >= 0 then
  if mxLive(njP) = 1 then
    dfOn = 1
  end if
end if
if l6Def = 1 and mxTarget >= 0 then
  dfOn = 1
end if
egDefOnly = 0
if egDef = 1 and cpOn = 1 and cpLast = 1 and t5En <= t5Cat and dfOn = 0 then
  dfOn = 1
  egDefOnly = 1
end if
if dfOn = 1 then
  mxThreat = dfThreat
  mxThreatX = dfThX
  mxThreatY = dfThY
end if
' --- where the army marches ---
mxTx = mxHomeX
mxTy = mxHomeY
if mxHall <> 0 then
  mxTx = mxHallX
  mxTy = mxHallY
end if
if mxTarget >= 0 and worldTick - mxSeenTick > mxSweepAfter then
  if worldTick >= mxNextSweep then
    mxNextSweep = worldTick + 480
    mxSweep = mxSweep + 1
  end if
  mxK = mxSweep mod 6
  mxTx = mxHomeX + (12 * mxCos(mxK)) \ 1000
  mxTy = mxHomeY + (12 * mxSin(mxK)) \ 1000
end if
' ===== HALL HUNT BLOCK (hn*, agent conquest) =====
' Finds a rival's other halls and hall sites after its start hall is out of sight.
' tilePassable has no fog test: a grid cell (x = 4i+1, y = 3j+1 hits every 4x3 hall)
' that is blocked now but was open at tick 0, or opened since, is a new building.
' Needs three top-level lines before any code:
'   dim hnBase(10239)
'   dim hnCosK(6)
'   dim hnSinK(6)
' Inputs:  mxTarget (rival id or -1), mxHall (0 when no hall of the target is in sight
'          this tick), mxSeenTick (last tick a target hall was seen), mxHomeX/Y.
' Outputs: hnActive (1 while hunting); when 1, mxTx/mxTy are set to a passable tile
'          beside the nearest unexplained block (radius 30 around the start hall,
'          then the whole map, skipping other living rivals' start areas).
' Attach:  after mxTx/mxTy are computed (after the sweep), before the order loop.
if hnInit = 0 then
  hnInit = 1
  hnCols = (mapSize + 3) \ 4
  hnRows = (mapSize + 2) \ 3
  hnJ = 0
  while hnJ < hnRows
    hnI = 0
    while hnI < hnCols
      hnC = hnJ * hnCols + hnI
      hnBase(hnC) = 0
      if tilePassable(hnI * 4 + 1, hnJ * 3 + 1) = 0 then
        hnBase(hnC) = 1
      end if
      hnI = hnI + 1
    wend
    hnJ = hnJ + 1
  wend
  hnTgt = -1
  hnGc = -1
  hnSelfDx = homeX + 2 - mapSize \ 2
  hnSelfDy = homeY + 1 - mapSize \ 2
  hnCosK(0) = 1000
  hnSinK(0) = 0
  hnCosK(1) = 500
  hnSinK(1) = 866
  hnCosK(2) = -500
  hnSinK(2) = 866
  hnCosK(3) = -1000
  hnSinK(3) = 0
  hnCosK(4) = -500
  hnSinK(4) = -866
  hnCosK(5) = 500
  hnSinK(5) = -866
end if
hnActive = 0
if mxTarget >= 0 and mxHall = 0 and worldTick - mxSeenTick > 480 then
  if hnTgt = mxTarget or tileVisible(mxHomeX + 1, mxHomeY + 1) = 1 then
    if hnTgt <> mxTarget and t5Reset = 1 and hnTgt >= 0 and fnInit = 1 then
      t5C = 0
      while t5C < hnRows * hnCols
        if fnL0(t5C) <> 1 then
          hnBase(t5C) = 0
        end if
        t5C = t5C + 1
      wend
    end if
    if hnTgt <> mxTarget then
      hnTgt = mxTarget
      hnGc = -1
      hnRad = 30
      hnScan = 0
      hnTxOk = 0
      hnSx = mxHomeX + 2
      hnSy = mxHomeY + 1
    end if
    hnActive = 1
  end if
end if
if hnActive = 1 then
  ' The goal cell is explained once it is in sight with no target hall visible.
  if hnGc >= 0 then
    if tileVisible((hnGc mod hnCols) * 4 + 1, (hnGc \ hnCols) * 3 + 1) = 1 then
      hnBase(hnGc) = 1
      hnGc = -1
    end if
  end if
  if hnScan = 0 and (hnGc < 0 or worldTick >= hnNext) then
    hnScan = 1
    hnNext = worldTick + 96
    if hnRad >= mapSize then
      hnNext = worldTick + 480
    end if
    hnBest = 9999
    hnScGc = -1
    hnJ0 = (hnSy - hnRad) \ 3
    hnJ1 = (hnSy + hnRad) \ 3
    hnI0 = (hnSx - hnRad) \ 4
    hnI1 = (hnSx + hnRad) \ 4
    if hnJ0 < 0 then
      hnJ0 = 0
    end if
    if hnI0 < 0 then
      hnI0 = 0
    end if
    if hnJ1 >= hnRows then
      hnJ1 = hnRows - 1
    end if
    if hnI1 >= hnCols then
      hnI1 = hnCols - 1
    end if
    ' Other living rivals' start areas, estimated on the spawn ring (60 degrees apart).
    hnJ = hnJ0
    hnI = hnI0
  end if
  if hnScan = 1 then
    ' hnStep cells a tick from where the last tick stopped (patch_hunt2)
    hnCx = mapSize \ 2
    hnE = 0
    while hnJ <= hnJ1 and hnE < hnStep
      if hnI <= hnI1 then
        while hnI <= hnI1 and hnE < hnStep
          hnC = hnJ * hnCols + hnI
          hnX = hnI * 4 + 1
          hnY = hnJ * 3 + 1
          if tilePassable(hnX, hnY) = 1 then
            hnBase(hnC) = 0
          else
            if hnBase(hnC) = 0 then
              if tileVisible(hnX, hnY) = 1 then
                hnBase(hnC) = 1
              else
                hnD = distance(hnX, hnY, hnSx, hnSy)
                if hnD < hnBest and hnD > 30 then
                  hnR = 0
                  while hnR < neighborCount and hnD < 9999
                    hnP = neighbor(hnR)
                    if hnP <> mxTarget and relation(hnP) = 2 then
                      hnPx = dfSx(hnP) + 2
                      hnPy = dfSy(hnP) + 1
                      if distance(hnX, hnY, hnPx, hnPy) < 20 then
                        hnD = 9999
                      end if
                    end if
                    hnR = hnR + 1
                  wend
                end if
                ' near a defeated seat's start: most likely its neutral leftovers (patch_split2)
                if hnD < 9999 then
                  fnK = 0
                  while fnK < fnDn
                    if distance(hnX, hnY, fnDsx(fnK), fnDsy(fnK)) < fnDeadR then
                      hnD = hnD + 200
                      fnK = fnDn
                    end if
                    fnK = fnK + 1
                  wend
                end if
                if hnD < hnBest then
                  hnBest = hnD
                  hnScGc = hnC
                end if
              end if
            end if
          end if
          hnI = hnI + 1
          hnE = hnE + 1
        wend
      end if
      if hnI > hnI1 then
        hnI = hnI0
        hnJ = hnJ + 1
      end if
    wend
    if hnJ > hnJ1 then
      hnScan = 0
      hnGc = hnScGc
      if hnGc < 0 then
        hnRad = mapSize
      end if
    end if
  end if
  ' while a scan runs with no goal, the army keeps the last goal's tile
  if hnGc < 0 and hnScan = 1 and hnTxOk = 1 then
    mxTx = hnTx
    mxTy = hnTy
  end if
  if hnGc >= 0 then
    hnGx = (hnGc mod hnCols) * 4 + 1
    hnGy = (hnGc \ hnCols) * 3 + 1
    ' March to an open tile beside the block: an order to a blocked tile never ends.
    hnFound = 0
    hnR = 1
    while hnR <= 4 and hnFound = 0
      hnO = 0 - hnR
      while hnO <= hnR and hnFound = 0
        if tilePassable(hnGx + hnO, hnGy - hnR) = 1 then
          hnTx = hnGx + hnO
          hnTy = hnGy - hnR
          hnFound = 1
        else
          if tilePassable(hnGx + hnO, hnGy + hnR) = 1 then
            hnTx = hnGx + hnO
            hnTy = hnGy + hnR
            hnFound = 1
          else
            if tilePassable(hnGx - hnR, hnGy + hnO) = 1 then
              hnTx = hnGx - hnR
              hnTy = hnGy + hnO
              hnFound = 1
            else
              if tilePassable(hnGx + hnR, hnGy + hnO) = 1 then
                hnTx = hnGx + hnR
                hnTy = hnGy + hnO
                hnFound = 1
              end if
            end if
          end if
        end if
        hnO = hnO + 1
      wend
      hnR = hnR + 1
    wend
    if hnFound = 1 then
      mxTx = hnTx
      mxTy = hnTy
      hnTxOk = 1
    else
      hnBase(hnGc) = 1
      hnGc = -1
    end if
  end if
end if
' a goal cell the army has not explained in a8Stuck ticks while aaron is the target (a pocket it cannot see into,
' N6 s023: 39 units stood 20 tiles from aaron's last hall site for 14,000 ticks) counts as explained
if hnActive = 1 and hnGc >= 0 and (mxTarget = a8P or t5Stuck = 1) then
  if hnGc <> a8Gc then
    a8Gc = hnGc
    a8GcAt = worldTick
  end if
  if worldTick - a8GcAt > a8Stuck then
    hnBase(hnGc) = 1
    hnGc = -1
    a8Gc = -1
  end if
end if
' team5: a remembered standing hall of the target goes first (its site may have been marked explained while in sight)
t5Kn = 0
if t5Known = 1 and hnActive = 1 and mxTarget >= 0 then
  t5Bd = 9999
  t5J = 0
  while t5J < 8
    t5C = mxTarget * 8 + t5J
    if gkHx(t5C) > -999 then
      t5D = distance(gkHx(t5C), gkHy(t5C), ecHallX, ecHallY)
      if t5D < t5Bd then
        t5R = 1
        while t5R <= 3 and t5D < t5Bd
          t5O = 0 - t5R
          while t5O <= t5R + 3 and t5D < t5Bd
            t5X = gkHx(t5C) + t5O
            t5Y = gkHy(t5C) - t5R
            if tilePassable(t5X, t5Y) = 0 then
              t5Y = gkHy(t5C) + 2 + t5R
            end if
            if tilePassable(t5X, t5Y) = 1 then
              t5Bd = t5D
              t5Kx = t5X
              t5Ky = t5Y
            end if
            t5O = t5O + 1
          wend
          t5R = t5R + 1
        wend
      end if
    end if
    t5J = t5J + 1
  wend
  if t5Bd < 9999 then
    t5Kn = 1
    mxTx = t5Kx
    mxTy = t5Ky
  end if
end if
' ===== END HALL HUNT BLOCK =====

if ecArmyCount >= mxWave then
  mxWaveSent = 1
end if
' No stream into njP: units at home march at it only in a group of dfGroup plus recent losses, and at least
' dfMarchPct % of the most of its fighter weight seen in one tick; in danger only after both researches, in a double group.
if mxTarget <> dfTgtFor then
  dfTgtFor = mxTarget
  dfTgtW = 0
end if
if dfTgtNow > dfTgtW then
  dfTgtW = dfTgtNow
end if
' losses: army units lost, dfLossKeep eighths kept every 600 ticks
if ecArmyCount < dfPrevN then
  dfLoss = dfLoss + dfPrevN - ecArmyCount
end if
dfPrevN = ecArmyCount
if worldTick mod 600 = 0 then
  dfLoss = (dfLoss * dfLossKeep) \ 8
end if
dfHold = 0
if dfOn = 1 and (mxTarget = njP or l6Grp = 1 or worldTick < dfDangerUntil) then
  dfGroupNow = (dfTgtW * dfMarchPct) \ 100
  if dfGroupNow < dfGroup + dfLoss then
    dfGroupNow = dfGroup + dfLoss
  end if
  if l6Cap > 0 and dfGroupNow > l6Cap then
    dfGroupNow = l6Cap
  end if
  if worldTick < dfDangerUntil then
    dfGroupNow = 2 * dfGroup
    if researchLevel(1) < tkEdges or researchLevel(2) < tkPlating then
      dfGroupNow = 999
    end if
  end if
  if gkHoldPct > 0 and worldTick >= gkHoldAt then
    gkCap = (ecArmyCount * gkHoldPct) \ 100
    if dfGroupNow > gkCap then
      dfGroupNow = gkCap
    end if
  end if
  dfHomeN = 0
  ecK = 0
  while ecK < ecArmyCount
    mxI = obsIndexOf(ecArmyId(ecK))
    if distance(obsX(mxI), obsY(mxI), ecHallX, ecHallY) < 20 then
      dfHomeN = dfHomeN + 1
    end if
    ecK = ecK + 1
  wend
  if dfHomeN < dfGroupNow then
    dfHold = 1
  end if
end if
' late group: from egAt, units at home march only as a group of min(egN, egPct % of the marching army)
if egN > 0 and worldTick >= egAt and dfHold = 0 then
  egAll = 0
  egHome = 0
  ecK = 0
  while ecK < ecArmyCount
    mxI = obsIndexOf(ecArmyId(ecK))
    if obsSub(mxI) <> 5 or t5En <= t5Cat then
      egAll = egAll + 1
      if distance(obsX(mxI), obsY(mxI), ecHallX, ecHallY) < 20 then
        egHome = egHome + 1
      end if
    end if
    ecK = ecK + 1
  wend
  egNeed = (egAll * egPct) \ 100
  if egNeed > egN then
    egNeed = egN
  end if
  if egHome < egNeed then
    dfHold = 1
  end if
end if
' Raid: gather beside the hall until our weight answers it, then fight together.
dfFightNow = 0
dfCall = dfCallR
dfRaidOn = 0
if dfOn = 1 and (mxThreat = 1 or dfFoeW >= dfAlarmW) and (egDefOnly = 0 or dfFoeW >= egArmyW) then
  dfRaidOn = 1
  dfAlarmUntil = worldTick + dfAlarm
  dfHit = dfOwnHurt(dfHitK)
  if dfFoeW >= dfArmyW then
    dfCall = 999
  end if
  if dfRaid = 0 then
    ' the gather point: dfGatherR tiles from home, away from the raid; beside the hall while that tile is blocked
    dfRaid = 1
    dfE = distance(mxThreatX, mxThreatY, ecHallX + 2, ecHallY + 1)
    if dfE < 1 then
      dfE = 1
    end if
    mxK = dfGatherR
    dfGx = ecHallX + 2
    dfGy = ecHallY + 4
    while mxK >= 4
      dfAx = ecHallX + 2 + (mxK * (ecHallX + 2 - mxThreatX)) \ dfE
      dfAy = ecHallY + 1 + (mxK * (ecHallY + 1 - mxThreatY)) \ dfE
      if tilePassable(dfAx, dfAy) = 1 then
        dfGx = dfAx
        dfGy = dfAy
        mxK = 0
      end if
      mxK = mxK - 2
    wend
  end if
  dfOurW = 0
  ecK = 0
  while ecK < ecArmyCount
    mxI = obsIndexOf(ecArmyId(ecK))
    if distance(obsX(mxI), obsY(mxI), mxThreatX, mxThreatY) < dfCall or distance(obsX(mxI), obsY(mxI), dfGx, dfGy) < 6 then
      dfOurW = dfOurW + 1
      if obsSub(mxI) = 4 then
        dfOurW = dfOurW + 1
      end if
    end if
    ecK = ecK + 1
  wend
  dfNeed = (dfFoeW * dfNeedPct) \ 100
  if dfFight = 0 and (dfOurW >= dfNeed or dfHit = 1) then
    dfFight = 1
    dfFightNow = 1
  end if
  if dfFight = 1 and dfOurW * 2 < dfNeed and dfHit = 0 then
    dfFight = 0
    dfFightNow = 1
  end if
else
  dfFight = 0
  dfRaid = 0
end if
' ===== SECOND FRONT (f2*, agent order) =====
f2Re = 0
f2Want = -1
if ecArmyCount >= f2Army and neighborCount >= 2 then
  ' keep the current second target while it lives and is not the main target; else the nearest other rival
  f2Q = 0
  while f2Q < neighborCount
    if neighbor(f2Q) = f2T and f2T <> mxTarget and relation(f2T) = 2 then
      f2Want = f2T
    end if
    f2Q = f2Q + 1
  wend
  f2Q = 0
  while f2Q < neighborCount and f2Want < 0
    if neighbor(f2Q) <> mxTarget and relation(neighbor(f2Q)) = 2 then
      f2Want = neighbor(f2Q)
    end if
    f2Q = f2Q + 1
  wend
end if
if f2Want <> f2T then
  f2T = f2Want
  f2Re = 1
  f2Join = 0
  f2Seen = 0
  f2Start = worldTick
  if f2T >= 0 then
    ' seat p's main mine is mine id 10 + 3p; its start hall origin is the mine origin - (9, 0)
    f2Sx = dfSx(f2T)
    f2Sy = dfSy(f2T)
  end if
end if
if f2Hall <> 0 then
  f2Seen = 1
  f2SeenTick = worldTick
end if
if f2T >= 0 and f2Join = 0 then
  if (f2Seen = 1 and worldTick - f2SeenTick > mxSweepAfter) or (f2Seen = 0 and worldTick - f2Start > f2Reach) then
    f2Join = 1
    f2Re = 1
  end if
end if
f2On = 0
if f2T >= 0 and f2Join = 0 then
  f2On = 1
end if
' march point: its hall in sight, else an open tile below its start hall
f2Tx = f2Sx + 1
f2Ty = f2Sy + 3
if f2Hall <> 0 then
  f2Tx = f2HallX
  f2Ty = f2HallY
end if
' ===== END SECOND FRONT =====
tmGo = 0
tmTop = 0
if tmN > 0 and mxWaveSent = 1 then
  tmQ = 0
  while tmQ < tmN
    if tmCnt(tmQ) > tmTop then
      tmTop = tmCnt(tmQ)
      tmTx = tmBx(tmQ)
      tmTy = tmBy(tmQ)
      tmHx = tmAx(tmQ)
      tmHy = tmAy(tmQ)
      tmDw = tmDef(tmQ)
    end if
    tmQ = tmQ + 1
  wend
  if tmTop >= tmHelpMin and tmDw < tmTop then
    ' our army weight; helpers in reach and not in a siege, all of them and those at home
    ' units at home or on the way to the ally: within 12 tiles of the straight path
    tmPath = distance(ecHallX, ecHallY, tmHx, tmHy) + 12
    tmAw = 0
    tmW = 0
    tmWh = 0
    ecK = 0
    while ecK < ecArmyCount
      mxI = obsIndexOf(ecArmyId(ecK))
      tmWt = 1
      if obsSub(mxI) = 4 then
        tmWt = 2
      end if
      tmAw = tmAw + tmWt
      if distance(obsX(mxI), obsY(mxI), tmHx, tmHy) < tmReach and distance(obsX(mxI), obsY(mxI), mxEx, mxEy) >= tmSiegeR then
        if mxHall = 0 or distance(obsX(mxI), obsY(mxI), mxHallX, mxHallY) >= tmSiegeR then
          tmW = tmW + tmWt
          if distance(obsX(mxI), obsY(mxI), ecHallX, ecHallY) + distance(obsX(mxI), obsY(mxI), tmHx, tmHy) < tmPath then
            tmWh = tmWh + tmWt
          end if
        end if
      end if
      ecK = ecK + 1
    wend
    ' an attack that matches the most of the target's fighter weight seen keeps its units; only the home group helps
    tmAll = 0
    if tmAw < dfTgtW then
      tmAll = 1
    end if
    if tmAll = 0 then
      tmW = tmWh
    end if
    if (tmW + tmDw) * 100 >= tmTop * tmNeedPct and tmW > 0 then
      tmGo = 1
      tmLast = worldTick
    end if
  end if
end if
if tmHelp = 1 and tmTop = 0 and worldTick - tmLast < tmHold then
  tmGo = 1
end if
if tmGo <> tmHelp then
  tmHelp = tmGo
  f2Re = 1
end if

' ===== DEFEATED SEATS (patch_split2, agent finish) =====
' the hunt above uses the last tick's list
fnDn = 0
if playerCount = 6 and hnInit = 1 and fnDeadR > 0 then
  fnP = 0
  while fnP < 6
    if fnP <> selfPlayer and fnP <> mxTarget then
      fnOk = 0
      fnR = 0
      while fnR < neighborCount
        if neighbor(fnR) = fnP then
          fnOk = 1
        end if
        fnR = fnR + 1
      wend
      if fnOk = 0 then
        fnDsx(fnDn) = dfSx(fnP) + 2
        fnDsy(fnDn) = dfSy(fnP) + 1
        fnDn = fnDn + 1
      end if
    end if
    fnP = fnP + 1
  wend
end if
' ===== SPLIT HUNT (patch_split, stepped by patch_split2, agent finish) =====
if t5En > 1 or t5Kn = 1 or fnSplitMax = 0 or mxTarget < 0 or hnTgt <> mxTarget then
  if fnSn > 0 then
    f2Re = 1
  end if
  fnSn = 0
  fnSw = 0
  fnSa = 0
  while fnSa < 8
    fnSgc(fnSa) = 0
    fnSa = fnSa + 1
  wend
else
  if fnSw = 0 and worldTick >= fnSwNext then
    fnSw = 1
    fnSwNext = worldTick + 96
    fnSc = 0
    fnSm = 0
    fnPass = 0
  end if
  if fnSw = 1 then
    fnSe = fnSc + fnSplitStep
    while fnSc < hnRows * hnCols and fnSc < fnSe
      if hnBase(fnSc) = 0 then
        fnVx = (fnSc mod hnCols) * 4 + 1
        fnVy = (fnSc \ hnCols) * 3 + 1
        if tilePassable(fnVx, fnVy) = 0 then
          if tileVisible(fnVx, fnVy) = 1 then
            if mxHall = 0 then
              hnBase(fnSc) = 1
            end if
          else
            if fnSm < fnSplitMax then
              fnOk = 1
              fnK = 0
              while fnK < fnDn and fnOk = 1
                if distance(fnVx, fnVy, fnDsx(fnK), fnDsy(fnK)) < fnDeadR then
                  fnOk = fnPass
                end if
                fnK = fnK + 1
              wend
              fnK = 0
              while fnK < fnSm and fnOk = 1
                if distance(fnVx, fnVy, fnSux(fnK), fnSuy(fnK)) < fnSplitGap then
                  fnOk = 0
                end if
                fnK = fnK + 1
              wend
              if fnOk = 1 then
                fnR = 1
                fnOk = 0
                while fnR <= 4 and fnOk = 0
                  fnE = 0
                  while fnE < 8 * fnR and fnOk = 0
                    ' the ring of radius fnR, walked side by side
                    if fnE < 2 * fnR then
                      fnUx = fnVx - fnR + fnE
                      fnUy = fnVy - fnR
                    else
                      if fnE < 4 * fnR then
                        fnUx = fnVx + fnR
                        fnUy = fnVy - fnR + fnE - 2 * fnR
                      else
                        if fnE < 6 * fnR then
                          fnUx = fnVx + fnR - (fnE - 4 * fnR)
                          fnUy = fnVy + fnR
                        else
                          fnUx = fnVx - fnR
                          fnUy = fnVy + fnR - (fnE - 6 * fnR)
                        end if
                      end if
                    end if
                    if tilePassable(fnUx, fnUy) = 1 then
                      fnOk = 1
                      fnSux(fnSm) = fnUx
                      fnSuy(fnSm) = fnUy
                      fnSuc(fnSm) = fnSc
                      fnSm = fnSm + 1
                    end if
                    fnE = fnE + 1
                  wend
                  fnR = fnR + 1
                wend
              end if
            end if
          end if
        end if
      end if
      fnSc = fnSc + 1
    wend
    if fnSc >= hnRows * hnCols then
      if fnPass = 0 and fnSm < fnSplitMax and fnDn > 0 then
        ' a second pass for cells near defeated seats' starts
        fnPass = 1
        fnSc = 0
      else
        fnSw = 0
        ' a goal whose cell is explained or open empties (patch_split3)
        fnSa = 0
        while fnSa < fnSplitMax
          if fnSgc(fnSa) > 0 then
            fnSb = fnSgc(fnSa) - 1
            if hnBase(fnSb) <> 0 or tilePassable((fnSb mod hnCols) * 4 + 1, (fnSb \ hnCols) * 3 + 1) = 1 then
              fnSgc(fnSa) = 0
              f2Re = 1
            end if
          end if
          fnSa = fnSa + 1
        wend
        ' empty goals take the sweep's cells in order, away from the kept goals
        fnSn = 0
        fnJ = 0
        fnSa = 0
        while fnSa < fnSplitMax
          if fnSgc(fnSa) = 0 then
            fnOk = 0
            while fnJ < fnSm and fnOk = 0
              fnOk = 1
              fnSb = 0
              while fnSb < fnSplitMax and fnOk = 1
                if fnSgc(fnSb) > 0 then
                  if fnSgc(fnSb) = fnSuc(fnJ) + 1 or distance(fnSux(fnJ), fnSuy(fnJ), fnSgx(fnSb), fnSgy(fnSb)) < fnSplitGap then
                    fnOk = 0
                  end if
                end if
                fnSb = fnSb + 1
              wend
              if fnOk = 1 then
                fnSgc(fnSa) = fnSuc(fnJ) + 1
                fnSgx(fnSa) = fnSux(fnJ)
                fnSgy(fnSa) = fnSuy(fnJ)
                f2Re = 1
              end if
              fnJ = fnJ + 1
            wend
          end if
          if fnSgc(fnSa) > 0 then
            fnSn = fnSn + 1
          end if
          fnSa = fnSa + 1
        wend
      end if
    end if
  end if
end if
' ===== END SPLIT HUNT =====

' ===== POCKET RAID (patch_raid, agent finish) =====
if fnRon = 1 then
  fnRcx = (fnRc mod hnCols) * 4 + 1
  fnRcy = (fnRc \ hnCols) * 3 + 1
  if tilePassable(fnRcx, fnRcy) = 1 or worldTick - fnRat > fnRaidT then
    fnRon = 0
    f2Re = 1
  else
    if worldTick mod 24 = 0 then
      fnRid = 0
      fnK = 0
      while fnK < obsCount and fnRid = 0
        if obsKind(fnK) = 1 then
          fnRo = obsOwner(fnK)
          if fnRo >= 0 and fnRo <> selfPlayer then
            if mxLive(fnRo) = 1 and distance(obsX(fnK), obsY(fnK), fnRcx, fnRcy) <= 4 then
              fnRid = obsId(fnK)
            end if
          end if
        end if
        fnK = fnK + 1
      wend
      if fnRid = 0 and tileVisible(fnRcx, fnRcy) = 1 then
        fnRon = 0
        f2Re = 1
      end if
    end if
  end if
end if
' ===== END POCKET RAID =====

' Reserve a mobile group for one threatened Hall until its relief window ends.
pcvRefresh = 0
if t5En < 2 or worldTick < 10800 then
  pcvCount = 0
else
  if worldTick >= pcvNext then
    pcvNext = worldTick + 96
    pcvRefresh = 1
    if pcvCount > 0 then
      if obsIndexOf(pcvActiveHall) < 0 or worldTick >= pcvUntil then
        pcvCount = 0
        pcvReady = worldTick + 480
      end if
    else
      if ecArmyCount >= 10 and worldTick >= pcvReady then
        call pcvFindHall()
        if pcvSeat >= 0 then call pcvAssign()
      end if
    end if
  end if
end if
mxReorder = 0
if worldTick >= mxNextReorder or f2Re = 1 or dfFightNow = 1 then
  mxNextReorder = worldTick + 48
  mxReorder = 1
end if

' --- orders: guard home, else attack the target, else wait where trained ---
' (a unit sent to a tile that gets built over never goes idle again, so no waiting point)
ecK = 0
while ecK < ecArmyCount
  mxId = ecArmyId(ecK)
  mxI = obsIndexOf(mxId)
  cpMe = 0
  if obsSub(mxI) = 5 and (cpLast = 0 or (t5En > t5Cat and (worldTick < tcMarch or (tcTow = 1 and tcTw = 0)))) then
    cpMe = 1
    if obsIdle(mxI) = 1 and distance(obsX(mxI), obsY(mxI), ecHallX + 2, ecHallY + 1) > cpHomeR then
      ecR = attackMove(mxId, ecHallX + 2, ecHallY + 1)
    end if
  end if
  if cpMe = 0 and pcvCount > 0 then
    pcvMember = 0
    while pcvMember < pcvCount
      if mxId = pcvData(88 + pcvMember) then
        if pcvRefresh = 1 or obsIdle(mxI) = 1 or obsFailed(mxI) = 1 then
          if distance(obsX(mxI), obsY(mxI), pcvGoalX, pcvGoalY) > 3 then
            cpMe = attackMove(mxId, pcvGoalX, pcvGoalY)
          else
            cpMe = 1
          end if
        else
          cpMe = 1
        end if
      end if
      pcvMember = pcvMember + 1
    wend
  end if
  if cpMe = 0 and fnRon = 1 and ecK < fnRaidN then
    cpMe = 1
    if mxReorder = 1 or obsIdle(mxI) = 1 then
      if fnRid <> 0 then
        ecR = attackUnit(mxId, fnRid)
      else
        if distance(obsX(mxI), obsY(mxI), fnRgx, fnRgy) > 2 then
          ecR = attackMove(mxId, fnRgx, fnRgy)
        end if
      end if
    end if
  end if
  if cpMe = 0 then
  fnSk = 0
  if fnSn > 0 and (mxHall = 0 or distance(obsX(mxI), obsY(mxI), mxHallX, mxHallY) > fnNearR) then
    fnSk = 1
    fnSkx = mxTx
    fnSky = mxTy
    fnSa = mxId mod fnSplitMax
    while fnSgc(fnSa) = 0
      fnSa = (fnSa + 1) mod fnSplitMax
    wend
    mxTx = fnSgx(fnSa)
    mxTy = fnSgy(fnSa)
  end if
  f2Me = 0
  if f2On = 1 and mxId mod 2 = 1 then
    f2Me = 1
    f2Kx = mxTx
    f2Ky = mxTy
    f2Kh = mxHall
    f2Khx = mxHallX
    f2Khy = mxHallY
    f2Kn = hnN
    mxTx = f2Tx
    mxTy = f2Ty
    mxHall = f2Hall
    mxHallX = f2HallX
    mxHallY = f2HallY
    hnN = 0
  end if
  tmMe = 0
  if tmHelp = 1 then
    if distance(obsX(mxI), obsY(mxI), tmHx, tmHy) < tmReach and distance(obsX(mxI), obsY(mxI), mxEx, mxEy) >= tmSiegeR and (tmAll = 1 or distance(obsX(mxI), obsY(mxI), ecHallX, ecHallY) + distance(obsX(mxI), obsY(mxI), tmHx, tmHy) < tmPath) then
      if mxHall = 0 or distance(obsX(mxI), obsY(mxI), mxHallX, mxHallY) >= tmSiegeR then
        tmMe = 1
        tmKx = mxTx
        tmKy = mxTy
        tmKh = mxHall
        mxTx = tmTx
        mxTy = tmTy
        mxHall = 0
      end if
    end if
  end if
  if f2Re = 1 and obsIdle(mxI) = 0 then
    ' a moving unit is never idle: a unit not fighting takes its group's new march point at once
    f2Fo = nearestEnemy(mxId)
    f2Fd = 999
    if f2Fo <> 0 then
      f2Fi = obsIndexOf(f2Fo)
      if f2Fi >= 0 then
        f2Fd = distance(obsX(mxI), obsY(mxI), obsX(f2Fi), obsY(f2Fi))
      end if
    end if
    if f2Fd >= 8 and mxWaveSent = 1 then
      ecR = attackMove(mxId, mxTx, mxTy)
    end if
  end if
  mxIdle = obsIdle(mxI)
  if mxIdle = 1 or mxReorder = 1 then
    mxUx = obsX(mxI)
    mxUy = obsY(mxI)
    mxFoe = nearestEnemy(mxId)
    mxFd = 999
    if mxFoe <> 0 then
      mxFi = obsIndexOf(mxFoe)
      if mxFi >= 0 then
        mxFd = distance(mxUx, mxUy, obsX(mxFi), obsY(mxFi))
      end if
    end if
    dfMine = 0
    if dfRaidOn = 1 then
      if distance(mxUx, mxUy, mxThreatX, mxThreatY) < dfCall then
        dfMine = 1
      end if
    end if
    if dfMine = 1 then
      dfSt = obsState(mxI)
      if dfFight = 1 then
        ' focus: units near the raid's weakest fighter all hit it; the rest attack-move to the raid
        if distance(mxUx, mxUy, dfFocusX, dfFocusY) < dfFocusR then
          if mxIdle = 1 or dfSt = 1 or mxReorder = 1 then
            ecR = attackUnit(mxId, dfFocus)
          end if
        else
          if mxIdle = 1 or dfSt = 1 then
            ecR = attackMove(mxId, mxThreatX, mxThreatY)
          end if
        end if
      else
        ' far out (more than dfPullR tiles from the gather point) even a unit in a fight walks home without fighting
        dfGd = distance(mxUx, mxUy, dfGx, dfGy)
        if dfGd > dfPullR and (mxIdle = 1 or mxReorder = 1) then
          ecR = moveUnit(mxId, dfGx, dfGy)
        else
          if (mxIdle = 1 or dfSt = 1) and dfGd > 3 then
            if dfGatherMove = 1 then
              ecR = moveUnit(mxId, dfGx, dfGy)
            else
              ecR = attackMove(mxId, dfGx, dfGy)
            end if
          end if
        end if
      end if
    else
    if dfOn = 0 and mxThreat = 1 and distance(mxUx, mxUy, ecHallX, ecHallY) < 20 then
      if mxIdle = 1 then
        ecR = attackMove(mxId, mxThreatX, mxThreatY)
      end if
    else
      if mxWaveSent = 1 and mxTarget >= 0 and (dfHold = 0 or tmMe = 1 or distance(mxUx, mxUy, ecHallX, ecHallY) >= 20) then
        finishHallRange = 10
        if obsSub(mxI) = 5 and t5En = 1 and tmN > 0 and tmMe = 0 then
          if mxThreat = 0 and dfRaidOn = 0 and worldTick >= dfAlarmUntil and distance(mxUx, mxUy, ecHallX, ecHallY) >= 20 then
            finishHallRange = 26
          end if
        end if
        if mxHall <> 0 and distance(mxUx, mxUy, mxHallX, mxHallY) < finishHallRange and mxFd > 3 then
          ecR = attackUnit(mxId, mxHall)
        else
          if mxIdle = 1 then
            if mxFd < 8 then
              ecR = attackUnit(mxId, mxFoe)
            else
              ecR = attackMove(mxId, mxTx, mxTy)
            end if
          end if
        end if
      else
        if mxIdle = 1 and mxFd < 6 then
          ecR = attackUnit(mxId, mxFoe)
        end if
      end if
    end if
    end if
  end if
  if tmMe = 1 then
    mxTx = tmKx
    mxTy = tmKy
    mxHall = tmKh
  end if
  if f2Me = 1 then
    mxTx = f2Kx
    mxTy = f2Ky
    mxHall = f2Kh
    mxHallX = f2Khx
    mxHallY = f2Khy
    hnN = f2Kn
  end if
  if fnSk = 1 then
    mxTx = fnSkx
    mxTy = fnSky
  end if
  ' combat micro: a fighter in contact with an enemy fighter in its cell of 4 tiles or one beside it. The call comes
  ' after our own order, so it is the last order of the decision; a unit it moves back is not idle and gets no
  ' order from us until it stops.
  if mcEvery > 0 then
    mcSt = obsState(mxI)
    if (mcSt = 2 or mcSt = 3) and (worldTick + ecK) mod mcEvery = 0 then
      mcNear = 0
      mcCx = obsX(mxI) \ 4
      mcCy = obsY(mxI) \ 4
      mcB = mcCy
      while mcB <= mcCy + 2
        mcA = mcCx + 54 * mcB
        if mcCell(mcA) = worldTick + 1 or mcCell(mcA + 1) = worldTick + 1 or mcCell(mcA + 2) = worldTick + 1 then
          mcNear = 1
        end if
        mcB = mcB + 1
      wend
      if mcNear = 1 then
        mcR = combatMicro(mxId)
      end if
    end if
  end if
  end if
  ecK = ecK + 1
wend
pkSeen = 0
if mxHall <> 0 then
  if obsUnderConstruction(obsIndexOf(mxHall)) = 1 then
    pkSeen = mxHall
  end if
end if
if hnActive = 1 and hnGc >= 0 then
  pkSeen = 0 - 1 - hnGc
end if
if pkSeen = 0 then
  pkLast = 0
else
  if pkSeen <> pkLast then
    pkLast = pkSeen
    pkSince = worldTick
  end if
  if worldTick - pkSince > 900 then
    pkOn = 1
  end if
end if
if hnActive = 1 and hnGc >= 0 then
  if pkOn = 1 then
    ecK = 0
    while ecK < ecArmyCount
      mxI = obsIndexOf(ecArmyId(ecK))
      if obsSub(mxI) = 2 and obsIdle(mxI) = 1 then
        pkK = (worldTick \ 240 + ecK) mod 6
        ecR = attackMove(ecArmyId(ecK), mxTx + (7 * mxCos(pkK)) \ 1000, mxTy + (7 * mxSin(pkK)) \ 1000)
      end if
      ecK = ecK + 1
    wend
  end if
end if
' ===== END ARMY =====

sub ecTrySite(ecSx, ecSy)
  if ecPlaced <> 0 then
    exit sub
  end if
  if canPlace(ecWant, ecSx, ecSy) = 0 then
    exit sub
  end if
  ' keep a walking lane around the footprint (not for a hall out at a mine)
  ecE = ecSx - 1
  while ecE <= ecSx + ecSiteW and ecLane = 1
    if tilePassable(ecE, ecSy - 1) = 0 or tilePassable(ecE, ecSy + ecSiteD) = 0 then
      exit sub
    end if
    ecE = ecE + 1
  wend
  ecE = ecSy
  while ecE < ecSy + ecSiteD and ecLane = 1
    if tilePassable(ecSx - 1, ecE) = 0 or tilePassable(ecSx + ecSiteW, ecE) = 0 then
      exit sub
    end if
    ecE = ecE + 1
  wend
  ecPlaced = build(ecBuilder, ecWant, ecSx, ecSy)
  if ecPlaced = 0 then
    ecFails = ecFails + 1
    if ecFails >= ecBuildFails then
      ecPlaced = -1
    end if
  end if
end sub

sub pcvFindHall()
  pcvSeat = -1
  pcvHigh = 0
  pcvN = 0
  pcvP = 0
  while pcvP < playerCount
    pcvData(0 + pcvP) = 0
    pcvData(8 + pcvP) = 0
    pcvData(16 + pcvP) = 99
    pcvData(24 + pcvP) = 0
    pcvData(32 + pcvP) = 0
    pcvP = pcvP + 1
  wend
  pcvI = 0
  while pcvI < obsCount
    pcvP = obsOwner(pcvI)
    if pcvP >= 0 and obsKind(pcvI) = 1 and obsSub(pcvI) = 0 then
      if pcvP = selfPlayer or relation(pcvP) = 3 then
        if distance(obsX(pcvI), obsY(pcvI), dfSx(pcvP), dfSy(pcvP)) <= 2 then
          pcvData(0 + pcvP) = obsId(pcvI)
          pcvData(40 + pcvP) = obsHp(pcvI)
          pcvData(48 + pcvP) = obsX(pcvI) + 2
          pcvData(56 + pcvP) = obsY(pcvI) + 1
        end if
      end if
    end if
    pcvI = pcvI + 1
  wend
  call pcvCountContact()
  pcvP = 0
  while pcvP < playerCount
    if pcvData(0 + pcvP) <> 0 then
      pcvScore = 0
      if pcvData(8 + pcvP) >= 10 and pcvData(32 + pcvP) < pcvData(8 + pcvP) then
        pcvScore = pcvData(8 + pcvP) - pcvData(32 + pcvP)
      end if
      if pcvP = selfPlayer and pcvData(16 + pcvP) <= 38 and pcvData(24 + pcvP) > 0 and pcvData(32 + pcvP) <= 3 then
        pcvScore = pcvScore + 8
      end if
      if pcvData(40 + pcvP) <= 1900 and pcvData(40 + pcvP) < pcvData(64 + pcvP) and pcvData(16 + pcvP) <= 12 then
        pcvScore = pcvScore + 8
      end if
      if pcvScore > pcvHigh then
        pcvSeat = pcvP
        pcvHigh = pcvScore
      end if
      pcvData(64 + pcvP) = pcvData(40 + pcvP)
    end if
    pcvP = pcvP + 1
  wend
end sub

sub pcvCountContact()
  pcvI = 0
  while pcvI < obsCount
    pcvOwner = obsOwner(pcvI)
    if pcvOwner >= 0 and pcvOwner <> selfPlayer and obsKind(pcvI) = 2 and obsSub(pcvI) > 0 and obsSub(pcvI) < 6 then
      pcvRole = relation(pcvOwner)
      pcvWeight = 1
      if obsSub(pcvI) >= 4 then pcvWeight = 2
      pcvP = 0
      while pcvP < playerCount
        if pcvData(0 + pcvP) <> 0 then
          pcvD = distance(obsX(pcvI), obsY(pcvI), pcvData(48 + pcvP), pcvData(56 + pcvP))
          if pcvRole = 3 and pcvD <= 22 then pcvData(32 + pcvP) = pcvData(32 + pcvP) + pcvWeight
          if pcvRole = 2 and pcvD <= 38 then
            pcvData(8 + pcvP) = pcvData(8 + pcvP) + pcvWeight
            if obsSub(pcvI) = 4 then pcvData(24 + pcvP) = pcvData(24 + pcvP) + 1
            if pcvD < pcvData(16 + pcvP) then
              pcvData(16 + pcvP) = pcvD
              pcvData(72 + pcvP) = obsX(pcvI)
              pcvData(80 + pcvP) = obsY(pcvI)
            end if
          end if
        end if
        pcvP = pcvP + 1
      wend
    end if
    pcvI = pcvI + 1
  wend
end sub

sub pcvAssign()
  pcvGoalX = pcvData(48 + pcvSeat)
  pcvGoalY = pcvData(56 + pcvSeat)
  pcvDx = pcvData(72 + pcvSeat) - pcvGoalX
  pcvDy = pcvData(80 + pcvSeat) - pcvGoalY
  pcvAxisX = pcvDx
  pcvAxisY = pcvDy
  if pcvAxisX < 0 then pcvAxisX = 0 - pcvAxisX
  if pcvAxisY < 0 then pcvAxisY = 0 - pcvAxisY
  if pcvAxisX >= pcvAxisY then
    if pcvDx > 0 then
      pcvGoalX = pcvGoalX + 8
    else
      pcvGoalX = pcvGoalX - 8
    end if
  else
    if pcvDy > 0 then
      pcvGoalY = pcvGoalY + 7
    else
      pcvGoalY = pcvGoalY - 7
    end if
  end if
  pcvLimit = ecArmyCount \ 2
  if pcvLimit > 8 then pcvLimit = 8
  pcvUntil = worldTick + 1200
  pcvActiveHall = pcvData(0 + pcvSeat)
  while pcvCount < pcvLimit
    call pcvClosest()
    if pcvChoice = 0 then
      if pcvCount < 4 then pcvCount = 0
      exit sub
    end if
    pcvData(88 + pcvCount) = pcvChoice
    pcvCount = pcvCount + 1
  wend
end sub

sub pcvClosest()
  pcvBest = 999
  pcvChoice = 0
  pcvArmy = 0
  while pcvArmy < ecArmyCount
    pcvId = ecArmyId(pcvArmy)
    pcvI = obsIndexOf(pcvId)
    if pcvI >= 0 then
      pcvKind = obsSub(pcvI)
      pcvState = obsState(pcvI)
      if (pcvKind = 1 or pcvKind = 4) and pcvState <> 3 and obsHp(pcvI) >= 26 then
        pcvD = distance(obsX(pcvI), obsY(pcvI), pcvGoalX, pcvGoalY)
        pcvCost = 4 * pcvD
        if pcvKind = 4 then pcvCost = 3 * pcvD
        if pcvD <= 58 and pcvCost < pcvBest then
          pcvUsed = 0
          pcvJ = 0
          while pcvJ < pcvCount
            if pcvData(88 + pcvJ) = pcvId then pcvUsed = 1
            pcvJ = pcvJ + 1
          wend
          if pcvUsed = 0 then
            pcvBest = pcvCost
            pcvChoice = pcvId
          end if
        end if
      end if
    end if
    pcvArmy = pcvArmy + 1
  wend
end sub
