' Light vs Dark reference overlord.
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
' then gold mines, the nearest tree tiles, and visible organic corpses.
'   obsId(i) obsKind(i) obsOwner(i) obsSub(i) obsX(i) obsY(i)
'   obsHp(i) obsMaxHp(i) obsState(i) obsResource(i) obsIndexOf(id)
'   obsIdle(i) obsUnderConstruction(i) obsFailed(i) obsDropOff(i)
'   obsCarrying(i) obsMineAssignment(i)
'   obsNeedsBuilder(i) obsRaisable(i)
' obsKind: 1 building, 2 unit, 3 gold mine, 4 tree, 5 corpse.
' obsSub for units: 0 peon, 1 soldier, 2 archer, 3 mage,
'   4 knight, 5 catapult, 6 cleric, 7 summon.
' obsSub for buildings: 0 hall, 1 farm, 2 barracks, 3 lumber mill,
'   4 tower, 5 stables, 6 church, 7 blacksmith.
' obsIdle is true for a unit taking no orders or a finished building.
' For a mine, obsResource is the gold your team last saw, or the starting
' amount if unscouted. Mine searches use the same information.
' For a tree, obsId is a tile index and obsResource is the last known wood.
' Hidden chops stay unknown until you or an ally sees the tree again.
' For a corpse, obsResource is the ticks until decay. obsRaisable is 1 once
' the corpse has finished dying and its tile has room for a skeleton.
'
' Bassy `and`, `or`, and `not` are bitwise. Comparisons return -1 or 0.
' Host condition readers return 1 or 0; use reader(i) = 0 to negate one.
'
' QUERIES
'   distance(x1, y1, x2, y2)   nearestEnemy(unitId)
'   alliedCombatTarget(x, y)   towerSite(peonId, focusX, focusY)
'   nearestOwnIdle(kind, x, y) nearestMine(x, y)   nearestTree(x, y)
'   nearestUnassignedMine(x, y, maxDistance)
'   nearestUnsaturatedMine(maxDistance)
'   nearestDropOff(x, y, wantWood)                 canPlace(kind, x, y)
'   tilePassable(x, y) tileBuilding(x, y) tileVisible(x, y) tileExplored(x, y)
' A scouted building blocks tilePassable until you see that it is gone.
' tileBuilding returns its last known ID, or 0 if no building is known.
'   canPlaceFor(peonId, kind, x, y) trainingCount(buildingId)
'   unitCostGold(k) unitCostWood(k) unitFood(k) unitTrainTicks(k)
'   unitRange(k) unitHp(k)
'   unitFirepower(k) unitLimit()
'   buildCostGold(k) buildCostWood(k) buildTicks(k) buildFootprint(k)
'   buildWidth(k) buildDepth(k) plannedBuildKind(peonId)
'   buildFood(k) canBuild(k) canTrain(buildingId, unitKind)
'   canUpgradeTower(buildingId, path) towerUpgrade(buildingId)
'   towerUpgradeTarget(buildingId) towerUpgradeGold(path) towerUpgradeWood(path)
' Building positions are the minimum x/y corner; width runs along x and
' depth along y. buildFootprint returns the larger of the two dimensions.
'
' COMMANDS are fire-and-forget and always return 0. Local/hosted commands
' land after bot_command_delay_ticks (default 3); multiplayer uses the relay.
' Confirm later with live observations/queues and throttle in-flight orders.
'   moveUnit(id, x, y)          attackMove(id, x, y)
'   attackUnit(id, targetId)
'   harvest(id, target, isTree) build(peonId, kind, x, y)
'   deposit(id, hallId)
'   train(buildingId, kind)     setRally(buildingId, x, y)
'   upgradeTower(buildingId, path)
'   cancel(id)
' orderFailed(id) is a read-only query, not a command acknowledgement.
'   combatMicro(id)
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
' Reply with the exact current offer ID. Commands always return 0.

sub trySite(siteX, siteY)
  if placed <> 0 or canPlaceFor(builderPeon, wanted, siteX, siteY) = 0 then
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
  if canQueueBuild(builderPeon, wanted, siteX, siteY) = 0 then
    exit sub
  end if
  discardResult = cancel(builderPeon)
  discardResult = queueBuild(builderPeon, wanted, siteX, siteY)
  placed = 1
  nextBuildOrderTick = worldTick + 6
end sub

sub trainTroop(troopKind)
  if trained = 0 and unitCostGold(troopKind) <= spendGold and unitCostWood(troopKind) <= spendWood then
    if canQueueTrain(myBarracks, troopKind) <> 0 then
      discardResult = queueTrain(myBarracks, troopKind)
      trained = 1
      nextBarracksTrainTick = worldTick + 6
    end if
  end if
end sub

' Concede only after an irreversible loss persists for 25 simulation seconds.
' A worker, production recovery, useful ally, or renewed fighting chance
' clears the timer. The query never uses hidden enemy forces or resources.
if shouldSurrender() <> 0 then
  if surrenderPending = 0 then
    surrenderPending = 1
    surrenderSince = worldTick
  end if
  if worldTick - surrenderSince >= 25 * tickRate then
    discardResult = surrender()
    end
  end if
else
  surrenderPending = 0
end if

' Diplomacy is reconsidered each second and immediately after eliminations.
' Prefer nearby allies and a strict majority of distant opponents as enemies.
if worldTick >= nextDiplomacyTick or neighborCount <> lastNeighborCount then
  nextDiplomacyTick = worldTick + tickRate
  lastNeighborCount = neighborCount
  warCount = (neighborCount \ 2) + 1
  if warCount > neighborCount then
    warCount = neighborCount
  end if
  allyCount = neighborCount - warCount
  neighborRank = 0
  while neighborRank < neighborCount
    otherPlayer = neighbor(neighborRank)
    wantsAlliance = neighborRank < allyCount
    pendingOffer = offerKind(otherPlayer)
    if pendingOffer <> 0 then
      pendingId = offerId(otherPlayer)
      if offerSender(otherPlayer) <> selfPlayer then
        if wantsAlliance then
          discardResult = acceptOffer(otherPlayer, pendingId)
        else
          discardResult = declineOffer(otherPlayer, pendingId)
        end if
      else
        if wantsAlliance = 0 then
          discardResult = withdrawOffer(otherPlayer, pendingId)
        end if
      end if
    end if

    ' 0 neutral, 1 war warning, 2 war, 3 allied, 4 alliance ending.
    diplomaticState = relation(otherPlayer)
    if wantsAlliance then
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
    else
      if diplomaticState = 3 then
        discardResult = endAlliance(otherPlayer)
      end if
      if diplomaticState = 0 then
        discardResult = declareWar(otherPlayer)
      end if
    end if
    neighborRank = neighborRank + 1
  wend
end if

decisions = decisions + 1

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
InMineState = 5
ToBuildState = 12
BuildingState = 13
InHallState = 17
OpeningArmySize = 4
StagingRadius = 18
MineRadius = 22
TowerGoal = 2
WorkerGoal = 5
EconomyWorkerGoal = 9

' One pass over the observation list. Everything below reads these.
myHall = 0
myBarracks = 0
myMill = 0
towerCount = 0
unarmedTower = 0
myStables = 0
myChurch = 0
myBlacksmith = 0
busySites = 0
stalledSite = -1
peonCount = 0
miningJobs = 0
soldierCount = 0
combatCount = 0
builderPeon = 0
builderDistance = 3 * mapSize

index = 0
while index < ownBuildings + ownUnits
  kind = obsKind(index)
  owner = obsOwner(index)
  flags = obsIdle(index)
  underConstruction = obsUnderConstruction(index)

  if kind = 1 and owner = selfPlayer then
    what = obsSub(index)
    if what = HallKind and flags = 1 then
      myHall = obsId(index)
    end if
    if what = BarracksKind and flags = 1 then
      myBarracks = obsId(index)
    end if
    if what = MillKind and flags = 1 then
      myMill = obsId(index)
    end if
    if what = TowerKind then
      towerCount = towerCount + 1
      if unarmedTower = 0 then
        tower = obsId(index)
        if towerUpgrade(tower) = 0 and towerUpgradeTarget(tower) = 0 then
          unarmedTower = tower
        end if
      end if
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
    if underConstruction = 1 then
      busySites = busySites + 1
      if stalledSite < 0 and obsNeedsBuilder(index) = 1 then
        stalledSite = index
      end if
    end if
  end if

  if kind = 2 and owner = selfPlayer then
    what = obsSub(index)
    if what = SoldierKind then
      soldierCount = soldierCount + 1
    end if
    if what = PeonKind then
      peonCount = peonCount + 1
      mineAssignment = obsMineAssignment(index)
      if mineAssignment <> 0 then
        miningJobs = miningJobs + 1
      end if
      state = obsState(index)
      if state = ToBuildState then
        if plannedBuildKind(obsId(index)) >= 0 then
          busySites = busySites + 1
        end if
      end if
      if state <> InMineState and state <> InHallState and state <> ToBuildState and state <> BuildingState and obsCarrying(index) = 0 then
        candidateDistance = distance(homeX, homeY, obsX(index), obsY(index))
        if flags = 0 then
          candidateDistance = candidateDistance + mapSize
        end if
        if mineAssignment <> 0 then
          candidateDistance = candidateDistance + mapSize
        end if
        if candidateDistance < builderDistance then
          builderPeon = obsId(index)
          builderDistance = candidateDistance
        end if
      end if
    else
      combatCount = combatCount + 1
    end if
  end if

  index = index + 1
wend

if combatCount >= OpeningArmySize then
  openingReady = 1
end if

' Get four troops out of the opening Barracks, then reserve the next
' purchase explicitly so ongoing production cannot consume the tower budget.
wanted = -1
reserveGold = 0
reserveWood = 0
' Finish arming the tower before taking on another purchase.
if busySites = 0 and (unarmedTower = 0 or myMill = 0) then
  if myBarracks = 0 then
    wanted = BarracksKind
  elseif foodCap - foodUsed <= 1 and foodCap < unitLimit() and (foodCap <= 10 or combatCount < OpeningArmySize or towerCount >= TowerGoal) then
    wanted = FarmKind
  elseif openingReady = 1 then
    if myMill = 0 then
      wanted = MillKind
    elseif towerCount < TowerGoal then
      if worldTick >= nextTowerSearch then
        wanted = TowerKind
      end if
    elseif gold >= 1400 then
      if myStables = 0 and canBuild(StablesKind) <> 0 then
        wanted = StablesKind
      elseif myBlacksmith = 0 and canBuild(BlacksmithKind) <> 0 then
        wanted = BlacksmithKind
      elseif myChurch = 0 and canBuild(ChurchKind) <> 0 then
        wanted = ChurchKind
      end if
    end if
  end if
end if
if wanted >= 0 then
  reserveGold = buildCostGold(wanted)
  reserveWood = buildCostWood(wanted)
end if
if wanted = TowerKind or unarmedTower <> 0 then
  reserveGold = reserveGold + towerUpgradeGold(GuardTowerPath)
  reserveWood = reserveWood + towerUpgradeWood(GuardTowerPath)
end if

placed = 0
spent = 0
if unarmedTower <> 0 and gold >= towerUpgradeGold(GuardTowerPath) and wood >= towerUpgradeWood(GuardTowerPath) then
  if canUpgradeTower(unarmedTower, GuardTowerPath) <> 0 and worldTick >= nextTowerUpgradeTick then
    discardResult = upgradeTower(unarmedTower, GuardTowerPath)
    spent = 1
    nextTowerUpgradeTick = worldTick + 6
  end if
end if
if spent = 0 and builderPeon <> 0 and stalledSite >= 0 and worldTick >= nextBuilderRetry then
  nextBuilderRetry = worldTick + 2 * tickRate
  discardResult = build(builderPeon, obsSub(stalledSite), obsX(stalledSite), obsY(stalledSite))
  placed = 1
elseif spent = 0 and builderPeon <> 0 and wanted >= 0 and worldTick >= nextBuildOrderTick and buildQueueCount(builderPeon) = 0 and gold >= reserveGold and wood >= reserveWood then
  if wanted = TowerKind then
    focusX = mapSize \ 2
    focusY = focusX
    if enemyPlayer >= 0 then
      focusX = enemyHomeX
      focusY = enemyHomeY
    end if
    site = towerSite(builderPeon, focusX, focusY)
    if site >= 0 and canQueueBuild(builderPeon, wanted, site mod mapSize, site \ mapSize) <> 0 then
      discardResult = cancel(builderPeon)
      discardResult = queueBuild(builderPeon, wanted, site mod mapSize, site \ mapSize)
      placed = 1
      nextBuildOrderTick = worldTick + 6
    end if
    if placed = 0 then
      nextTowerSearch = worldTick + 5 * tickRate
      reserveGold = 0
      reserveWood = 0
    end if
  else
    ' Search around the hall while preserving walking lanes.
    siteWidth = buildWidth(wanted)
    siteDepth = buildDepth(wanted)
    hallWidth = buildWidth(HallKind)
    hallDepth = buildDepth(HallKind)
    gap = 1
    while gap < 14 and placed = 0
      left = homeX - siteWidth - gap
      right = homeX + hallWidth + gap
      top = homeY - siteDepth - gap
      bottom = homeY + hallDepth + gap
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
  end if
  spent = placed
end if

' Fill the nearest mine up to its round-trip capacity, then the next mine.
' Keep two workers available for lumber when the workforce can spare them.
if worldTick >= nextPeonAssignTick then
  anyPeonAssigned = 0
  index = ownBuildings
  while index < ownBuildings + ownUnits and anyPeonAssigned = 0
    if obsSub(index) = PeonKind and obsIdle(index) = 1 then
      id = obsId(index)
      if placed = 0 or id <> builderPeon then
        assigned = 0
        if myHall <> 0 and obsCarrying(index) = 1 then
          discardResult = deposit(id, myHall)
          assigned = 1
        elseif myHall <> 0 and (miningJobs < peonCount - 2 or miningJobs = 0) then
          mine = nearestUnsaturatedMine(MineRadius)
          if mine <> 0 then
            discardResult = harvest(id, mine, 0)
            assigned = 1
            miningJobs = miningJobs + 1
          end if
        end if
        if assigned = 0 then
          tree = nearestTree(obsX(index), obsY(index))
          if tree >= 0 then
            discardResult = harvest(id, tree, 1)
            assigned = 1
          end if
        end if
        if assigned <> 0 then
          anyPeonAssigned = 1
        end if
      end if
    end if
    index = index + 1
  wend
  if anyPeonAssigned <> 0 then
    nextPeonAssignTick = worldTick + 4
  end if
end if

' Keep a small field force even while saving. Grow production only as the
' economy can pay for it, and replace lost workers before optional training.
if spent = 0 and myHall <> 0 and trainingCount(myHall) = 0 and worldTick >= nextHallTrainTick then
  growEconomy = 0
  if openingReady = 1 and peonCount < EconomyWorkerGoal and foodCap - foodUsed > 1 and gold >= reserveGold + unitCostGold(PeonKind) + unitCostGold(SoldierKind) then
    growEconomy = wood < reserveWood or nearestUnsaturatedMine(MineRadius) <> 0
  end if
  if peonCount < WorkerGoal or growEconomy then
    if gold >= unitCostGold(PeonKind) and canQueueTrain(myHall, PeonKind) <> 0 then
      discardResult = queueTrain(myHall, PeonKind)
      spent = 1
      nextHallTrainTick = worldTick + 6
    end if
  end if
end if
spendGold = gold - reserveGold
spendWood = wood - reserveWood
if spent = 0 and myBarracks <> 0 and worldTick >= nextBarracksTrainTick then
  queued = trainingCount(myBarracks)
  if queued < 2 then
    trained = 0
    if combatCount + queued < 2 and gold >= unitCostGold(SoldierKind) and canQueueTrain(myBarracks, SoldierKind) <> 0 then
      discardResult = queueTrain(myBarracks, SoldierKind)
      trained = 1
      nextBarracksTrainTick = worldTick + 6
    end if
    if soldierCount < 6 then
      call trainTroop(SoldierKind)
    end if
    call trainTroop(KnightKind)
    call trainTroop(CatapultKind)
    call trainTroop(ArcherKind)
    call trainTroop(SoldierKind)
    spent = trained
  end if
end if
if spent = 0 and myChurch <> 0 and trainingCount(myChurch) = 0 and worldTick >= nextChurchTrainTick then
  ' Alternate Warlocks and Necrolytes through their shared Church queue.
  casterKind = MageKind
  if casterTurn mod 2 = 1 then
    casterKind = ClericKind
  end if
  if unitCostGold(casterKind) <= spendGold and unitCostWood(casterKind) <= spendWood and canQueueTrain(myChurch, casterKind) <> 0 then
    discardResult = queueTrain(myChurch, casterKind)
    casterTurn = casterTurn + 1
    nextChurchTrainTick = worldTick + 6
  end if
end if

if waveTarget = 0 then
  waveTarget = OpeningArmySize * unitFirepower(SoldierKind)
end if

if worldTick >= nextSupportCheck then
  nextSupportCheck = worldTick + tickRate
  supportTarget = alliedCombatTarget(homeX, homeY)
end if
supportIndex = -1
if supportTarget <> 0 then
  supportIndex = obsIndexOf(supportTarget)
  if supportIndex >= 0 and relation(obsOwner(supportIndex)) = 2 then
    supportX = obsX(supportIndex)
    supportY = obsY(supportIndex)
  else
    supportIndex = -1
  end if
end if

' Assemble at home. Returning survivors can join the next wave.
stagedCount = 0
stagedStrength = 0
regroup = worldTick >= nextRegroupTick
if regroup then
  nextRegroupTick = worldTick + 3 * tickRate
end if
index = ownBuildings
while index < ownBuildings + ownUnits
  troopKind = obsSub(index)
  if troopKind <> PeonKind and obsIdle(index) = 1 then
    if distance(homeX, homeY, obsX(index), obsY(index)) <= StagingRadius then
      stagedCount = stagedCount + 1
      stagedStrength = stagedStrength + unitFirepower(troopKind)
    elseif regroup then
      fieldEnemy = obsIndexOf(nearestEnemy(obsId(index)))
      if fieldEnemy < 0 or distance(obsX(index), obsY(index), obsX(fieldEnemy), obsY(fieldEnemy)) > 5 then
        discardResult = moveUnit(obsId(index), homeX, homeY)
      end if
    end if
  end if
  index = index + 1
wend

' Prefer a visible teammate fight, then attack a hostile base. At the roster
' cap, a fully assembled army can move even if it cannot reach the next target.
launchStrength = waveTarget
if ownUnits >= unitLimit() and stagedCount = combatCount and stagedStrength < launchStrength then
  launchStrength = stagedStrength
end if
if launchStrength > 0 and stagedStrength >= launchStrength and enemyPlayer >= 0 and worldTick >= nextWaveTick then
  waveX = enemyHomeX
  waveY = enemyHomeY
  if supportIndex >= 0 then
    waveX = supportX
    waveY = supportY
  end if
  sentStrength = 0
  sentCount = 0
  index = ownBuildings
  while index < ownBuildings + ownUnits and sentStrength < launchStrength
    troopKind = obsSub(index)
    if troopKind <> PeonKind and obsIdle(index) = 1 then
      if distance(homeX, homeY, obsX(index), obsY(index)) <= StagingRadius then
        discardResult = attackMove(obsId(index), waveX, waveY)
        sentStrength = sentStrength + unitFirepower(troopKind)
        sentCount = sentCount + 1
      end if
    end if
    index = index + 1
  wend
  if sentStrength >= launchStrength then
    waveNumber = waveNumber + 1
    waveTarget = 2 * sentStrength
    nextWaveTick = worldTick + 6
  end if
end if

if worldTick mod 4 = 0 then
  index = ownBuildings
  while index < ownBuildings + ownUnits
    if obsSub(index) <> PeonKind then
      discardResult = combatMicro(obsId(index))
    end if
    index = index + 1
  wend
end if
