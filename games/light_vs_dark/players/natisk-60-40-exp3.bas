' Natisk 60/40: gold-heavy Soldier rush, three expansions beyond the starting Hall.
' Military includes Barracks, Soldiers, essential Farms and Blacksmith upgrades.
' Reserve 40% of new gold income for workers and expansion Halls; the opening
' treasury funds the Barracks and first Soldier. Unspent economy gold is kept.
' Farms can borrow from the economy reserve; future military income repays it.
' Only the expansion cap differs between the exp1, exp2 and exp3 experiments.
' Queue and live-unit food forecasting works with food reserved at training
' admission or at deployment. No waves: every Soldier attacks on arrival.
dim sentId(8191)
dim sentEnemy(8191)
dim workerId(8191)
dim workerJob(8191)
dim farmRing(31)
dim farmOffset(31)
maxExpansions = 3

sub placeBuilding(kind, centerX, centerY)
  placed = 0
  if builder = 0 or canBuild(kind) = 0 then exit sub
  if searchKind <> kind or searchX <> centerX or searchY <> centerY then
    searchKind = kind
    searchX = centerX
    searchY = centerY
    searchCursor = 0
    searchRadius = 4
  end if
  if kind = 1 then
    searchRadius = farmRing(anchor)
    if searchRadius < 4 then searchRadius = 4
    searchCursor = farmOffset(anchor)
  end if
  attempts = 0
  while attempts < 48 and placed = 0
    edgeLength = 2 * searchRadius
    direction = searchCursor \ edgeLength
    offset = searchCursor mod edgeLength
    bx = centerX - searchRadius
    by = centerY - searchRadius
    if direction = 0 then bx = bx + offset
    if direction = 1 then
      bx = centerX + searchRadius
      by = by + offset
    end if
    if direction = 2 then
      bx = centerX + searchRadius - offset
      by = centerY + searchRadius
    end if
    if direction = 3 then by = centerY + searchRadius - offset
    searchCursor = searchCursor + 1
    if searchCursor >= 8 * searchRadius then
      searchCursor = 0
      searchRadius = searchRadius + 1
      if searchRadius > 24 then searchRadius = 4
    end if
    if canPlaceFor(builder, kind, bx, by) <> 0 then
      lane = 1
      edge = bx - 1
      while edge <= bx + buildWidth(kind)
        if tilePassable(edge, by - 1) = 0 or tilePassable(edge, by + buildDepth(kind)) = 0 then lane = 0
        edge = edge + 1
      wend
      edge = by
      while edge < by + buildDepth(kind)
        if tilePassable(bx - 1, edge) = 0 or tilePassable(bx + buildWidth(kind), edge) = 0 then lane = 0
        edge = edge + 1
      wend
      if lane <> 0 then
        dr = build(builder, kind, bx, by)
        placed = 1
        if placed <> 0 then
          cost = buildCostGold(kind)
          timber = timber - buildCostWood(kind)
          if kind = 0 then
            economyBank = economyBank - cost
            economySpent = economySpent + cost
          else
            cash = cash - cost
            militarySpent = militarySpent + cost
          end if
        end if
      end if
    end if
    attempts = attempts + 1
  wend
  if kind = 1 then
    farmRing(anchor) = searchRadius
    farmOffset(anchor) = searchCursor
  end if
end sub

' Immediate orders for fresh arrivals; retain ongoing attacks and pursuits.
i = ownBuildings
while i < ownBuildings + ownUnits
  if obsKind(i) = 2 and obsSub(i) = 1 and enemyPlayer >= 0 then
    id = obsId(i)
    key = id mod 8192
    if sentId(key) <> id or sentEnemy(key) <> enemyPlayer or obsIdle(i) <> 0 or obsFailed(i) <> 0 then
      dr = attackMove(id, enemyHomeX, enemyHomeY)
      sentId(key) = id
      sentEnemy(key) = enemyPlayer
    end if
  end if
  i = i + 1
wend

if worldTick < nextEconomy then end
nextEconomy = worldTick + tickRate
if budgetReady = 0 then
  budgetReady = 1
  lastBalance = gold
end if
income = gold - lastBalance
if income > 0 then
  allocation = income * 2 + budgetRemainder
  economyShare = allocation \ 5
  budgetRemainder = allocation mod 5
  repayment = income - economyShare
  if repayment > farmDebt then repayment = farmDebt
  economyBank = economyBank + economyShare + repayment
  farmDebt = farmDebt - repayment
end if
cash = gold - economyBank
timber = wood
bars = 0
readyBars = 0
readyHalls = 0
queued = 0
hall = 0
halls = 0
farms = 0
farmPending = 0
hallPending = 0
smithPending = 0
smith = 0
workers = 0
soldiers = 0
queuedWorkers = 0
busyBuilders = 0
stalled = -1
builder = 0
bestBuilder = 2000000000

' Foundations, live units, training queues and paid ghost plans all count.
i = 0
while i < ownBuildings + ownUnits
  id = obsId(i)
  kind = obsSub(i)
  if obsKind(i) = 1 then
    if obsUnderConstruction(i) <> 0 then
      busyBuilders = busyBuilders + 1
      if obsNeedsBuilder(i) <> 0 then stalled = i
    end if
    if kind = 0 then
      halls = halls + 1
      queuedWorkers = queuedWorkers + trainingCount(id)
      queued = queued + trainingCount(id)
      if obsUnderConstruction(i) = 0 then
        readyHalls = readyHalls + 1
        if hall = 0 then hall = id
      end if
    elseif kind = 1 then
      farms = farms + 1
      if obsUnderConstruction(i) <> 0 then farmPending = farmPending + 1
    elseif kind = 2 then
      bars = bars + 1
      queued = queued + trainingCount(id)
      if obsUnderConstruction(i) = 0 then readyBars = readyBars + 1
    elseif kind = 7 then
      smithPending = 1
      if obsUnderConstruction(i) = 0 then smith = id
    end if
  elseif obsKind(i) = 2 then
    if kind = 0 then
      workers = workers + 1
      plan = plannedBuildKind(id)
      if plan >= 0 then
        busyBuilders = busyBuilders + 1
        if plan = 0 then hallPending = hallPending + 1
        if plan = 1 then farmPending = farmPending + 1
        if plan = 2 then bars = bars + 1
        if plan = 7 then smithPending = 1
      end if
      state = obsState(i)
      if plan < 0 and state <> 5 and state <> 12 and state <> 13 and state <> 17 then
        rating = distance(obsX(i), obsY(i), homeX, homeY)
        if obsCarrying(i) <> 0 then rating = rating + mapSize \ 4
        if obsMineAssignment(i) <> 0 then rating = rating + mapSize
        ' Preserve the small lumber crew when a gold worker can build instead.
        if workerId(id mod 8192) = id and workerJob(id mod 8192) = 1 then rating = rating + 3 * mapSize
        if rating < bestBuilder then
          bestBuilder = rating
          builder = id
        end if
      end if
    elseif kind = 1 then
      soldiers = soldiers + 1
    end if
  end if
  i = i + 1
wend

projectedFood = workers + soldiers + queued
needFarm = 0
farmHorizon = buildTicks(1) + 20 * tickRate
trainHorizon = (farmHorizon + unitTrainTicks(1) - 1) \ unitTrainTicks(1)
workerHorizon = (farmHorizon + unitTrainTicks(0) - 1) \ unitTrainTicks(0)
futureFood = projectedFood + readyBars * trainHorizon + readyHalls * workerHorizon + 2
coveredFood = foodCap + farmPending * buildFood(1)
if firstSoldier <> 0 and foodCap < unitLimit() then
  if farms = 0 and farmPending = 0 then needFarm = 1
  if futureFood >= coveredFood then needFarm = 1
end if
farmGold = 0
farmWood = 0
if needFarm <> 0 then
  farmGold = buildCostGold(1)
  farmWood = buildCostWood(1)
  ' Supply is essential: borrow against the 60% share if its cash is short.
  advance = farmGold - cash
  if advance > economyBank then advance = economyBank
  if advance > 0 then
    economyBank = economyBank - advance
    cash = cash + advance
    farmDebt = farmDebt + advance
  end if
end if

' Essential construction: first Barracks, then supply for its reinforcements.
placed = 0
if stalled >= 0 and builder <> 0 then
  dr = build(builder, obsSub(stalled), obsX(stalled), obsY(stalled))
  placed = 1
else
  if bars = 0 and busyBuilders = 0 and cash >= buildCostGold(2) and timber >= buildCostWood(2) then
    call placeBuilding(2, homeX, homeY)
  elseif needFarm <> 0 and cash >= farmGold and timber >= farmWood then
    ' Spread Farms over completed bases rather than exhaust the home clearing.
    anchor = 0
    if readyHalls > 0 then anchor = farmAnchor mod readyHalls
    farmX = homeX
    farmY = homeY
    hallNumber = 0
    i = 0
    while i < ownBuildings
      if obsSub(i) = 0 and obsUnderConstruction(i) = 0 then
        if hallNumber = anchor then
          farmX = obsX(i)
          farmY = obsY(i)
        end if
        hallNumber = hallNumber + 1
      end if
      i = i + 1
    wend
    builder = 0
    bestBuilder = 2000000000
    i = ownBuildings
    while i < ownBuildings + ownUnits
      if obsSub(i) = 0 then
        id = obsId(i)
        state = obsState(i)
        if plannedBuildKind(id) < 0 and state <> 5 and state <> 12 and state <> 13 and state <> 17 then
          rating = distance(obsX(i), obsY(i), farmX, farmY)
          if workerId(id mod 8192) = id and workerJob(id mod 8192) = 1 then rating = rating + 3 * mapSize
          if rating < bestBuilder then
            bestBuilder = rating
            builder = id
          end if
        end if
      end if
      i = i + 1
    wend
    call placeBuilding(1, farmX, farmY)
    if placed <> 0 then
      farmGold = 0
      farmWood = 0
      farmPending = farmPending + 1
      farmAnchor = farmAnchor + 1
    else
      farmAnchor = farmAnchor + 1
    end if
  end if
end if
if placed <> 0 then busyBuilders = busyBuilders + 1

' Every Barracks gets first claim on gold. Keep one successor in training.
i = 0
while i < ownBuildings
  if obsSub(i) = 2 and obsUnderConstruction(i) = 0 then
    id = obsId(i)
    if trainingCount(id) < 2 and cash >= unitCostGold(1) + farmGold then
      if canTrain(id, 1) <> 0 then
        dr = train(id, 1)
        cash = cash - unitCostGold(1)
        militarySpent = militarySpent + unitCostGold(1)
        projectedFood = projectedFood + 1
        firstSoldier = 1
      end if
    end if
  end if
  i = i + 1
wend

' A queued Soldier is already paid for. Reserve gold only at producers
' without a successor, so funded reinforcements do not freeze the 40% share.
soldierReserve = 0
i = 0
while i < ownBuildings
  if obsSub(i) = 2 and obsUnderConstruction(i) = 0 then
    if trainingCount(obsId(i)) = 0 then soldierReserve = soldierReserve + unitCostGold(1)
  end if
  i = i + 1
wend
if bars = 0 then soldierReserve = unitCostGold(1)
spare = cash - soldierReserve - farmGold
spareWood = timber - farmWood

' Buy an unserved mine depot from the economy share, up to the chosen cap.
if firstSoldier <> 0 and busyBuilders = 0 and halls + hallPending < 1 + maxExpansions then
  if economyBank >= buildCostGold(0) and spareWood >= buildCostWood(0) then
    expansionMine = -1
    bestMine = 2000000000
    mi = 0
    while mi < obsCount
      if obsKind(mi) = 3 and obsResource(mi) > 0 then
        safe = 1
        depot = obsIndexOf(nearestDropOff(obsX(mi), obsY(mi), 0))
        if depot >= 0 then
          if distance(obsX(mi), obsY(mi), obsX(depot), obsY(depot)) < 9 then safe = 0
        end if
        mineDistance = distance(obsX(mi), obsY(mi), homeX, homeY)
        if enemyPlayer >= 0 then
          if distance(obsX(mi), obsY(mi), enemyHomeX, enemyHomeY) < mineDistance then safe = 0
        end if
        if safe <> 0 and mineDistance < bestMine then
          expansionMine = mi
          bestMine = mineDistance
        end if
      end if
      mi = mi + 1
    wend
    if expansionMine >= 0 then
      call placeBuilding(0, obsX(expansionMine), obsY(expansionMine))
      if placed <> 0 then busyBuilders = busyBuilders + 1
    end if
  end if
end if

' Blacksmith and equipment never borrow the next reinforcement's resources.
if firstSoldier <> 0 and busyBuilders = 0 and smithPending = 0 then
  if spare >= buildCostGold(7) and spareWood >= buildCostWood(7) then
    call placeBuilding(7, homeX, homeY)
    if placed <> 0 then busyBuilders = busyBuilders + 1
  end if
end if
if smith <> 0 then
  upgrade = 1
  if researchLevel(1) > researchLevel(2) then upgrade = 2
  price = 750 * (researchLevel(upgrade) + 1)
  if cash >= price + soldierReserve + farmGold and canResearch(smith, upgrade) <> 0 then
    dr = research(smith, upgrade)
    cash = cash - price
    militarySpent = militarySpent + price
  end if
end if

' Surplus production capacity, still Soldiers only.
if firstSoldier <> 0 and busyBuilders = 0 and bars < halls * 2 then
  if cash >= buildCostGold(2) + soldierReserve + farmGold and timber >= buildCostWood(2) + farmWood then
    call placeBuilding(2, homeX, homeY)
    if placed <> 0 then busyBuilders = busyBuilders + 1
  end if
end if

' A worker can be bought only AFTER Soldiers, from accrued economy budget.
if firstSoldier <> 0 and hall <> 0 and workers + queuedWorkers < 4 + readyHalls * 5 then
  if projectedFood + readyBars + 1 < foodCap then
    if economyBank >= unitCostGold(0) and timber >= 2 * buildCostWood(1) and trainingCount(hall) = 0 and canTrain(hall, 0) <> 0 then
      dr = train(hall, 0)
      economyBank = economyBank - unitCostGold(0)
      economySpent = economySpent + unitCostGold(0)
    end if
  end if
end if

' Gold-heavy: lumber covers the Farm pipeline and an affordable expansion.
' Keep a majority of the workforce available for gold/building. Brief lumber
' increases and delayed worker training protect the next two Farm purchases.
farmStock = buildCostWood(1) * ((readyBars + 1) \ 2 + 1)
woodStock = farmStock
if economyBank >= buildCostGold(0) and halls + hallPending < 1 + maxExpansions then woodStock = woodStock + buildCostWood(0)
woodGoal = 1
if bars = 0 or wood < woodStock then woodGoal = 2
if readyBars >= 3 and wood < farmStock then woodGoal = (readyBars + 1) \ 2 + 1
if economyBank >= buildCostGold(0) and halls + hallPending < 1 + maxExpansions and wood < woodStock then woodGoal = woodGoal + 2
if needFarm <> 0 and wood < 2 * buildCostWood(1) and woodGoal < 2 + readyHalls then woodGoal = 2 + readyHalls
if workers >= 5 and woodGoal > (workers - 1) \ 2 then woodGoal = (workers - 1) \ 2
if workers < 4 then woodGoal = 1
woodAssigned = 0
i = ownBuildings
while i < ownBuildings + ownUnits
  if obsSub(i) = 0 then
    id = obsId(i)
    if workerId(id mod 8192) = id and workerJob(id mod 8192) = 1 then
      if plannedBuildKind(id) < 0 and obsState(i) <> 12 and obsState(i) <> 13 and (placed = 0 or id <> builder) then woodAssigned = woodAssigned + 1
    end if
  end if
  i = i + 1
wend
i = ownBuildings
while i < ownBuildings + ownUnits
  if obsSub(i) = 0 then
    id = obsId(i)
    state = obsState(i)
    if plannedBuildKind(id) < 0 and state <> 12 and state <> 13 and (placed = 0 or id <> builder) then
      key = id mod 8192
      oldJob = -1
      if workerId(key) = id then oldJob = workerJob(key)
      job = 0
      if oldJob = 1 then job = 1
      ' Preserve existing lumber assignments; a temporary builder must not
      ' reshuffle the whole crew between mining and chopping each second.
      if woodAssigned < woodGoal and oldJob <> 1 then job = 1
      if woodAssigned > woodGoal and oldJob = 1 then job = 0
      if obsCarrying(i) <> 0 and obsIdle(i) <> 0 then
        depotId = nearestDropOff(obsX(i), obsY(i), carriedWood(id) > 0)
        if depotId <> 0 then discarded = deposit(id, depotId)
      end if
      if workerId(key) <> id or workerJob(key) <> job or obsIdle(i) <> 0 or obsFailed(i) <> 0 then
        if state <> 5 and state <> 17 and obsCarrying(i) = 0 then
          accepted = 0
          if job = 1 then
            tree = nearestTree(obsX(i), obsY(i))
            if tree >= 0 then
              dr = harvest(id, tree, 1)
              accepted = 1
            end if
          else
            mine = nearestUnsaturatedMine(28)
            if mine = 0 then mine = nearestMine(obsX(i), obsY(i))
            if mine <> 0 then
              dr = harvest(id, mine, 0)
              accepted = 1
            end if
          end if
          if accepted <> 0 then
            if oldJob <> 1 and job = 1 then woodAssigned = woodAssigned + 1
            if oldJob = 1 and job = 0 then woodAssigned = woodAssigned - 1
            workerId(key) = id
            workerJob(key) = job
          end if
        end if
      end if
    end if
  end if
  i = i + 1
wend
lastBalance = cash + economyBank
