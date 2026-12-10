' Natisk (Натиск, Onslaught): continuous Soldier rush with an 80/20 budget.
' Military includes Barracks, Soldiers, essential Farms and Blacksmith upgrades.
' Reserve 20% of new gold income for workers and expansion Halls; the opening
' treasury funds the Barracks and first Soldier. Unspent economy gold is kept.
' Economy purchases also stay below military spending / 4.
' Queue and live-unit food forecasting works with food reserved at training
' admission or at deployment. No waves: every Soldier attacks on arrival.
dim sentId(8191)
dim sentEnemy(8191)
dim workerId(8191)
dim workerJob(8191)

sub placeBuilding(kind, centerX, centerY)
  placed = 0
  if builder = 0 or canBuild(kind) = 0 then exit sub
  if searchKind <> kind or searchX <> centerX or searchY <> centerY then
    searchKind = kind
    searchX = centerX
    searchY = centerY
    searchCursor = 0
  end if
  attempts = 0
  while attempts < 48 and placed = 0
    radius = 4 + ((searchCursor \ 8) mod 12)
    direction = searchCursor mod 8
    searchCursor = searchCursor + 1
    dx = 0
    dy = 0
    if direction = 0 or direction = 4 or direction = 7 then dx = 1
    if direction = 2 or direction = 5 or direction = 6 then dx = -1
    if direction = 1 or direction = 4 or direction = 5 then dy = 1
    if direction = 3 or direction = 6 or direction = 7 then dy = -1
    bx = centerX + dx * radius
    by = centerY + dy * radius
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
        placed = build(builder, kind, bx, by)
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
end sub

' Immediate orders for fresh arrivals; retain ongoing attacks and pursuits.
i = ownBuildings
while i < ownBuildings + ownUnits
  if obsKind(i) = 2 and obsSub(i) = 1 and enemyPlayer >= 0 then
    id = obsId(i)
    key = id mod 8192
    if sentId(key) <> id or sentEnemy(key) <> enemyPlayer or obsIdle(i) <> 0 or obsFailed(i) <> 0 then
      if attackMove(id, enemyHomeX, enemyHomeY) <> 0 then
        sentId(key) = id
        sentEnemy(key) = enemyPlayer
      end if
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
if income > 0 then economyBank = economyBank + income \ 5
cash = gold - economyBank
timber = wood
bars = 0
readyBars = 0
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
      if obsUnderConstruction(i) = 0 and hall = 0 then hall = id
    elseif kind = 1 then
      farms = farms + 1
      if obsUnderConstruction(i) <> 0 then farmPending = 1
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
        if plan = 0 then hallPending = 1
        if plan = 1 then farmPending = 1
        if plan = 2 then bars = bars + 1
        if plan = 7 then smithPending = 1
      end if
      state = obsState(i)
      if plan < 0 and state <> 5 and state <> 12 and state <> 13 and state <> 17 and obsCarrying(i) = 0 then
        rating = distance(obsX(i), obsY(i), homeX, homeY)
        if obsMineAssignment(i) <> 0 then rating = rating + mapSize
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
if farmPending = 0 and foodCap < unitLimit() then
  if firstSoldier <> 0 and farms = 0 then needFarm = 1
  if projectedFood + readyBars + 2 >= foodCap then needFarm = 1
end if
farmGold = 0
farmWood = 0
if needFarm <> 0 then
  farmGold = buildCostGold(1)
  farmWood = buildCostWood(1)
end if

' Essential construction: first Barracks, then supply for its reinforcements.
placed = 0
if stalled >= 0 and builder <> 0 then
  placed = build(builder, obsSub(stalled), obsX(stalled), obsY(stalled))
elseif busyBuilders = 0 then
  if bars = 0 and cash >= buildCostGold(2) and timber >= buildCostWood(2) then
    call placeBuilding(2, homeX, homeY)
  elseif needFarm <> 0 and cash >= farmGold and timber >= farmWood then
    call placeBuilding(1, homeX, homeY)
    if placed <> 0 then
      farmGold = 0
      farmWood = 0
      farmPending = 1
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
        if train(id, 1) <> 0 then
          cash = cash - unitCostGold(1)
          militarySpent = militarySpent + unitCostGold(1)
          projectedFood = projectedFood + 1
          firstSoldier = 1
        end if
      end if
    end if
  end if
  i = i + 1
wend

' A queued Soldier is already paid for. Reserve gold only at producers
' without a successor, so funded reinforcements do not freeze the 20% share.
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
economyAllowance = militarySpent \ 4 - economySpent

' Expand onto an unclaimed mine using only the economy's 20% share.
if firstSoldier <> 0 and busyBuilders = 0 and hallPending = 0 then
  if economyAllowance >= buildCostGold(0) and economyBank >= buildCostGold(0) and spare >= 0 and spareWood >= buildCostWood(0) then
    mine = nearestUnassignedMine(homeX, homeY, mapSize)
    mi = obsIndexOf(mine)
    if mi >= 0 then
      safe = 1
      if enemyPlayer >= 0 then
        if distance(obsX(mi), obsY(mi), enemyHomeX, enemyHomeY) < distance(obsX(mi), obsY(mi), homeX, homeY) then safe = 0
      end if
      if safe <> 0 then
        call placeBuilding(0, obsX(mi), obsY(mi))
        if placed <> 0 then busyBuilders = busyBuilders + 1
      end if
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
    if research(smith, upgrade) <> 0 then
      cash = cash - price
      militarySpent = militarySpent + price
    end if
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
if firstSoldier <> 0 and hall <> 0 and workers + queuedWorkers < 5 + halls * 3 then
  if militarySpent \ 4 - economySpent >= unitCostGold(0) and projectedFood + readyBars + 1 < foodCap then
    if economyBank >= unitCostGold(0) and cash >= soldierReserve + farmGold and trainingCount(hall) = 0 and canTrain(hall, 0) <> 0 then
      if train(hall, 0) <> 0 then
        economyBank = economyBank - unitCostGold(0)
        economySpent = economySpent + unitCostGold(0)
      end if
    end if
  end if
end if

' Mostly gold: use two lumber workers for the opening and urgent supply,
' otherwise one. Extra lumber is collected once an expansion can be funded.
woodGoal = 1
if bars = 0 or wood < buildCostWood(1) then woodGoal = 2
if economyBank >= buildCostGold(0) and wood < buildCostWood(0) + buildCostWood(1) then woodGoal = 2
if workers < 4 then woodGoal = 1
woodAssigned = 0
i = ownBuildings
while i < ownBuildings + ownUnits
  if obsSub(i) = 0 then
    id = obsId(i)
    state = obsState(i)
    if plannedBuildKind(id) < 0 and state <> 12 and state <> 13 and (placed = 0 or id <> builder) then
      job = 0
      if woodAssigned < woodGoal then
        job = 1
        woodAssigned = woodAssigned + 1
      end if
      key = id mod 8192
      if workerId(key) <> id or workerJob(key) <> job or obsIdle(i) <> 0 or obsFailed(i) <> 0 then
        if state <> 5 and state <> 17 and obsCarrying(i) = 0 then
          accepted = 0
          if job = 1 then
            tree = nearestTree(obsX(i), obsY(i))
            if tree >= 0 then accepted = harvest(id, tree, 1)
          else
            mine = nearestUnsaturatedMine(mapSize)
            if mine = 0 then mine = nearestMine(obsX(i), obsY(i))
            if mine <> 0 then accepted = harvest(id, mine, 0)
          end if
          if accepted <> 0 then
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
