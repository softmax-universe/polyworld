' Beliy early infantry: eight reserved worker food, barracks before extra farms.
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
'   buildWidth(k) buildDepth(k) plannedBuildKind(peonId)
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
  placed = build(builderPeon, wanted, siteX, siteY)
  if placed <> 0 then
    spendGold = spendGold - buildCostGold(wanted)
    spendWood = spendWood - buildCostWood(wanted)
  end if
end sub

sub trainFromBudget(buildingId, troopKind)
  troopGold = unitCostGold(troopKind)
  troopWood = unitCostWood(troopKind)
  if spendGold >= troopGold and spendWood >= troopWood and canTrain(buildingId, troopKind) <> 0 then
    if train(buildingId, troopKind) <> 0 then
      spendGold = spendGold - troopGold
      spendWood = spendWood - troopWood
    end if
  end if
end sub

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

' One pass over the observation list. Everything below reads these.
myHall = 0
myBarracks = 0
myMill = 0
myTower = 0
myStables = 0
myChurch = 0
myBlacksmith = 0
farmCount = 0
busySites = 0
spendGold = gold
spendWood = wood
peonCount = 0
barracksCount = 0
peonsIdle = 0
soldierCount = 0
combatCount = 0
enemyTarget = 0
builderPeon = 0
builderFallback = 0
sweepAdvance = 0
sweepReachedHome = 0
sweepVisibleHall = 0
if sweepInitialized = 0 or sweepEnemy <> enemyPlayer then
  sweepInitialized = 1
  sweepEnemy = enemyPlayer
  sweepMode = 0
  sweepMine = 0
  sweepAfter = 0
  sweepAfterDistance = 0 - 1
  sweepCorner = 0
  sweepPointReady = 0
end if

index = 0
while index < obsCount
  kind = obsKind(index)
  owner = obsOwner(index)
  flags = obsIdle(index)
  underConstruction = obsUnderConstruction(index)

  if kind = 1 and owner = selfPlayer then
    what = obsSub(index)
    if what = HallKind and flags = 1 then
      myHall = obsId(index)
    end if
    if what = BarracksKind then
      barracksCount = barracksCount + 1
    end if
    if what = BarracksKind and flags = 1 then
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
    if underConstruction = 1 then
      busySites = busySites + 1
    end if
  end if

  if kind = 2 and owner = selfPlayer then
    what = obsSub(index)
    ' Prefer idle workers; otherwise borrow an empty-handed wood worker.
    ' State 8 is walking to a tree; state 9 is chopping (both outside).
    if what = PeonKind and builderFallback = 0 then
      if obsState(index) = 8 or obsState(index) = 9 then
        if obsCarrying(index) = 0 then
          builderFallback = obsId(index)
        end if
      end if
    end if
    if what = PeonKind then
      peonCount = peonCount + 1
      plan = plannedBuildKind(obsId(index))
      if plan >= 0 then
        busySites = busySites + 1
        spendGold = spendGold - buildCostGold(plan)
        spendWood = spendWood - buildCostWood(plan)
      end if
    end if
    if what = SoldierKind then
      soldierCount = soldierCount + 1
    end if
    if what <> PeonKind then
      combatCount = combatCount + 1
      if enemyPlayer >= 0 then
        if distance(obsX(index), obsY(index), enemyHomeX, enemyHomeY) <= 8 then
          sweepReachedHome = 1
        end if
      end if
      if sweepMode = 1 and sweepMine <> 0 and sweepPointReady = 1 then
        if distance(obsX(index), obsY(index), sweepX, sweepY) <= 1 then
          sweepAdvance = 1
        end if
      end if
    end if
    if what = PeonKind and flags = 1 then
      peonsIdle = peonsIdle + 1
      if builderPeon = 0 then
        builderPeon = obsId(index)
      end if
    end if
  end if

  if kind = 1 and owner = enemyPlayer and owner >= 0 then
    if obsSub(index) = HallKind and relation(owner) = 2 then
      if sweepVisibleHall = 0 then
        sweepVisibleHall = obsId(index)
      end if
    end if
  end if

  if kind = 2 and owner >= 0 and relation(owner) = 2 then
    if enemyTarget = 0 then
      enemyTarget = obsId(index)
    end if
  end if

  index = index + 1
wend

if builderPeon = 0 then
  builderPeon = builderFallback
end if

' Keep every idle peon working. Alternate gold and wood so both stockpiles
' grow; wood is the tighter constraint early because farms and barracks want
' a lot of it.
index = 0
while index < obsCount
  if obsKind(index) = 2 and obsOwner(index) = selfPlayer then
    if obsSub(index) = PeonKind and obsIdle(index) = 1 then
      ' Every idle peon works, the builder included. A build order issued
      ' further down overrides whatever this assigns, and a peon holding a
      ' load delivers it before taking the new job, so nothing is wasted.
      id = obsId(index)
      harvestTurn = harvestTurn + 1
      if harvestTurn mod 3 <> 0 then
        tree = nearestTree(obsX(index), obsY(index))
        if tree >= 0 then
          discardResult = harvest(id, tree, 1)
        end if
      else
        mine = nearestMine(obsX(index), obsY(index))
        if mine <> 0 then
          discardResult = harvest(id, mine, 0)
        end if
      end if
    end if
  end if
  index = index + 1
wend

' Build out the base. One site at a time, so a rejected placement does not
' spend the whole treasury guessing. First match wins.
if builderPeon <> 0 and busySites = 0 then
  wanted = 0 - 1
  ' Reserve the first military queue before optional extra supply.
  if foodCap - foodUsed <= 0 and canBuild(FarmKind) <> 0 then
    wanted = FarmKind
  end if
  if wanted < 0 and farmCount = 0 and canBuild(FarmKind) <> 0 then
    wanted = FarmKind
  end if
  if wanted < 0 and farmCount >= 1 and barracksCount = 0 then
    if canBuild(BarracksKind) <> 0 then
      wanted = BarracksKind
    end if
  end if
  if wanted < 0 and barracksCount >= 1 then
    if foodCap - foodUsed <= 2 and canBuild(FarmKind) <> 0 then
      wanted = FarmKind
    end if
  end if
  if wanted < 0 and barracksCount = 1 and gold >= 1200 and wood >= 1000 then
    if canBuild(BarracksKind) <> 0 then
      wanted = BarracksKind
    end if
  end if

  if wanted >= 0 then
    ' Search around the hall's edges using the new building's dimensions.
    siteWidth = buildWidth(wanted)
    siteDepth = buildDepth(wanted)
    hallWidth = buildWidth(HallKind)
    hallDepth = buildDepth(HallKind)
    gap = 1
    placed = 0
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
end if

' Count the real hall queue: reserve eight workers and then fund the army.
if myHall <> 0 then
  reservedWorkers = peonCount + trainingCount(myHall)
  if reservedWorkers < 8 then
    call trainFromBudget(myHall, PeonKind)
  end if
end if
productionIndex = 0
while productionIndex < obsCount
  if obsKind(productionIndex) = 1 and obsOwner(productionIndex) = selfPlayer then
    if obsSub(productionIndex) = BarracksKind and obsIdle(productionIndex) = 1 then
      productionBarracks = obsId(productionIndex)
      call trainFromBudget(productionBarracks, SoldierKind)
    end if
  end if
  productionIndex = productionIndex + 1
wend

' Fight. Combat units defend themselves when idle. The march is an
' attack-move, so they stop and shoot whoever they see on the way.
attacking = 0
if combatCount >= 8 then
  attacking = 1
end if

' Confirm empty original-home terrain with visible observations before searching.
if enemyPlayer >= 0 and sweepReachedHome = 1 and sweepVisibleHall = 0 then
  if tileVisible(enemyHomeX, enemyHomeY) <> 0 then
    sweepMode = 1
  end if
end if

' Four inner corners and eight outer-ring points per public mine.
' Ring center is the mine center; outer offsets leave a four-tile search band.
' No enemy replacement coordinates are used. Arrival tolerance is one tile.
if sweepMode = 1 and enemyPlayer >= 0 then
  if sweepMine <> 0 and sweepPointReady = 1 then
    if worldTick >= sweepDeadline then
      sweepAdvance = 1
    end if
    if sweepAdvance = 1 then
      sweepCorner = sweepCorner + 1
      sweepPointReady = 0
      if sweepCorner >= 12 then
        sweepAfter = sweepMine
        sweepAfterDistance = sweepMineDistance
        sweepMine = 0
        sweepCorner = 0
      end if
    end if
  end if
  if sweepMine = 0 then
    sweepFirstMine = 0
    sweepNextMine = 0
    sweepFirstDistance = 0
    sweepNextDistance = 0
    sweepIndex = 0
    while sweepIndex < obsCount
      if obsKind(sweepIndex) = 3 then
        sweepNodeId = obsId(sweepIndex)
        ' Order public nodes outward from the cleared enemy original home.
        ' Squared distance uses integer arithmetic; IDs break equal-distance ties.
        sweepDeltaX = obsX(sweepIndex) - enemyHomeX
        sweepDeltaY = obsY(sweepIndex) - enemyHomeY
        sweepNodeDistance = sweepDeltaX * sweepDeltaX + sweepDeltaY * sweepDeltaY
        sweepFirstBetter = sweepFirstMine = 0 or sweepNodeDistance < sweepFirstDistance
        if sweepNodeDistance = sweepFirstDistance and sweepNodeId < sweepFirstMine then
          sweepFirstBetter = 1
        end if
        if sweepFirstBetter then
          sweepFirstMine = sweepNodeId
          sweepFirstDistance = sweepNodeDistance
        end if
        sweepAfterKey = sweepNodeDistance > sweepAfterDistance
        if sweepNodeDistance = sweepAfterDistance and sweepNodeId > sweepAfter then
          sweepAfterKey = 1
        end if
        if sweepAfterKey then
          sweepNextBetter = sweepNextMine = 0 or sweepNodeDistance < sweepNextDistance
          if sweepNodeDistance = sweepNextDistance and sweepNodeId < sweepNextMine then
            sweepNextBetter = 1
          end if
          if sweepNextBetter then
            sweepNextMine = sweepNodeId
            sweepNextDistance = sweepNodeDistance
          end if
        end if
      end if
      sweepIndex = sweepIndex + 1
    wend
    if sweepNextMine = 0 then
      sweepNextMine = sweepFirstMine
      sweepNextDistance = sweepFirstDistance
    end if
    sweepMine = sweepNextMine
    sweepMineDistance = sweepNextDistance
    sweepCorner = 0
    sweepPointReady = 0
  end if
  if sweepMine <> 0 and sweepPointReady = 0 then
    sweepMineIndex = obsIndexOf(sweepMine)
    if sweepMineIndex >= 0 then
      sweepMineX = obsX(sweepMineIndex)
      sweepMineY = obsY(sweepMineIndex)
      while sweepCorner < 12 and sweepPointReady = 0
        if sweepCorner = 0 then
          sweepX = sweepMineX - 1
          sweepY = sweepMineY - 1
        elseif sweepCorner = 1 then
          sweepX = sweepMineX + 3
          sweepY = sweepMineY - 1
        elseif sweepCorner = 2 then
          sweepX = sweepMineX + 3
          sweepY = sweepMineY + 3
        elseif sweepCorner = 3 then
          sweepX = sweepMineX - 1
          sweepY = sweepMineY + 3
        elseif sweepCorner = 4 then
          sweepX = sweepMineX - 5
          sweepY = sweepMineY - 5
        elseif sweepCorner = 5 then
          sweepX = sweepMineX + 1
          sweepY = sweepMineY - 5
        elseif sweepCorner = 6 then
          sweepX = sweepMineX + 7
          sweepY = sweepMineY - 5
        elseif sweepCorner = 7 then
          sweepX = sweepMineX + 7
          sweepY = sweepMineY + 1
        elseif sweepCorner = 8 then
          sweepX = sweepMineX + 7
          sweepY = sweepMineY + 7
        elseif sweepCorner = 9 then
          sweepX = sweepMineX + 1
          sweepY = sweepMineY + 7
        elseif sweepCorner = 10 then
          sweepX = sweepMineX - 5
          sweepY = sweepMineY + 7
        else
          sweepX = sweepMineX - 5
          sweepY = sweepMineY + 1
        end if
        if tilePassable(sweepX, sweepY) <> 0 then
          sweepPointReady = 1
          sweepDeadline = worldTick + 20 * tickRate
        else
          sweepCorner = sweepCorner + 1
        end if
      wend
    end if
    if sweepPointReady = 0 then
      sweepAfter = sweepMine
      sweepAfterDistance = sweepMineDistance
      sweepMine = 0
      sweepCorner = 0
    end if
  end if
end if

index = 0
while index < obsCount
  if obsKind(index) = 2 and obsOwner(index) = selfPlayer then
    if obsSub(index) <> PeonKind and obsIdle(index) = 1 then
      id = obsId(index)
      foe = nearestEnemy(id)
      ' Local pursuit leash applies only during the post-home scouting phase.
      if sweepMode = 1 and foe <> 0 then
        sweepFoeIndex = obsIndexOf(foe)
        if sweepFoeIndex >= 0 then
          if distance(obsX(index), obsY(index), obsX(sweepFoeIndex), obsY(sweepFoeIndex)) > 10 then
            foe = 0
          end if
        else
          foe = 0
        end if
      end if
      if foe <> 0 then
        discardResult = attackUnit(id, foe)
      else
        if attacking = 1 and enemyPlayer >= 0 then
          if relation(enemyPlayer) = 2 then
            if sweepMode = 1 and sweepVisibleHall = 0 then
              if sweepMine <> 0 and sweepPointReady = 1 then
                discardResult = attackMove(id, sweepX, sweepY)
              end if
            else
              discardResult = attackMove(id, enemyHomeX, enemyHomeY)
            end if
          end if
        end if
      end if
    end if
  end if
  index = index + 1
wend
