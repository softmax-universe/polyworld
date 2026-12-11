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

' Reconcile real payments from later observations, never command returns.
dim receiptBuilding(4095)
dim receiptTraining(4095)
dim receiptResearchId(4095)
dim receiptResearchKind(4095)
dim intentX(63)
dim intentY(63)
dim intentKind(63)
dim marchReady(8191)

sub observePayments()
  paidMilitary = 0
  paidEconomy = 0
  unpaidMilitary = 0
  unpaidEconomy = 0
  unpaidWood = 0
  li = 0
  while li < ownBuildings + ownUnits
    lid = obsId(li)
    if obsKind(li) = 1 then
      lk = lid mod 4096
      if receiptBuilding(lk) <> lid then
        if obsUnderConstruction(li) <> 0 then
          call recordBuildPayment(lid, obsSub(li), obsX(li), obsY(li))
        else
          receiptBuilding(lk) = lid
        end if
      end if
      ls = 0
      while ls < trainingCount(lid)
        lt = trainingTicket(lid, ls)
        lu = trainingKind(lid, ls)
        if lt > 0 and lu >= 0 then
          if trainingPaid(lid, ls) <> 0 then
            if receiptTraining(lt mod 4096) <> lt then
              receiptTraining(lt mod 4096) = lt
              if budgetReady <> 0 then
                if lu = 0 then
                  paidEconomy = paidEconomy + unitCostGold(lu)
                else
                  paidMilitary = paidMilitary + unitCostGold(lu)
                end if
              end if
              if lu = 1 then firstSoldier = 1
            end if
          else
            if lu = 0 then
              unpaidEconomy = unpaidEconomy + unitCostGold(lu)
            else
              unpaidMilitary = unpaidMilitary + unitCostGold(lu)
            end if
            unpaidWood = unpaidWood + unitCostWood(lu)
          end if
        end if
        ls = ls + 1
      wend
      lr = researchKind(lid)
      if lr = 1 or lr = 2 then
        if receiptResearchId(lk) <> lid or receiptResearchKind(lk) <> lr then
          if budgetReady <> 0 then paidMilitary = paidMilitary + 750 * (researchLevel(lr) + 1)
        end if
      end if
      ls = 0
      while ls < queuedResearchCount(lid)
        lr = queuedResearchKind(lid, ls)
        if lr = 1 or lr = 2 then unpaidMilitary = unpaidMilitary + 750 * (researchLevel(lr) + 1)
        ls = ls + 1
      wend
      receiptResearchId(lk) = lid
      receiptResearchKind(lk) = researchKind(lid)
    elseif obsSub(li) = 0 then
      ls = 0
      while ls < buildQueueCount(lid)
        lu = buildQueueKind(lid, ls)
        if lu >= 0 then
          if buildQueuePaid(lid, ls) = 0 then
            unpaidGold = buildCostGold(lu)
            ' Resuming a paid foundation does not buy another building.
            lsite = obsIndexOf(buildQueueProducer(lid, ls))
            if lsite >= 0 then unpaidGold = 0
            if lu = 0 then
              unpaidEconomy = unpaidEconomy + unpaidGold
            else
              unpaidMilitary = unpaidMilitary + unpaidGold
            end if
            if unpaidGold > 0 then unpaidWood = unpaidWood + buildCostWood(lu)
          else
            call recordBuildPayment(buildQueueProducer(lid, ls), lu, buildQueueX(lid, ls), buildQueueY(lid, ls))
          end if
        end if
        ls = ls + 1
      wend
    end if
    li = li + 1
  wend
  if budgetReady = 0 then
    budgetReady = 1
    lastObservedGold = gold
  end if
  income = gold - lastObservedGold + paidMilitary + paidEconomy
  if income > 0 then ledgerIncomeTotal = ledgerIncomeTotal + income
  militarySpent = militarySpent + paidMilitary
  economySpent = economySpent + paidEconomy
  economyBank = economyBank - paidEconomy
  lastObservedGold = gold
end sub

sub rememberBuild(kind, x, y)
  lp = intentSerial mod 64
  intentSerial = intentSerial + 1
  intentX(lp) = x
  intentY(lp) = y
  intentKind(lp) = kind + 1
end sub

sub recordBuildPayment(paymentId, paymentKind, paymentX, paymentY)
  if paymentId <= 0 then exit sub
  if receiptBuilding(paymentId mod 4096) = paymentId then exit sub
  receiptBuilding(paymentId mod 4096) = paymentId
  lp = 0
  while lp < 64
    if intentKind(lp) = paymentKind + 1 and intentX(lp) = paymentX and intentY(lp) = paymentY then
      if budgetReady <> 0 then
        if paymentKind = 0 then
          paidEconomy = paidEconomy + buildCostGold(paymentKind)
        else
          paidMilitary = paidMilitary + buildCostGold(paymentKind)
        end if
      end if
      intentKind(lp) = 0
      exit sub
    end if
    lp = lp + 1
  wend
end sub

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
      if lane <> 0 and canQueueBuild(builder, kind, bx, by) <> 0 then
        dr = cancel(builder)
        dr = queueBuild(builder, kind, bx, by)
        call rememberBuild(kind, bx, by)
        placed = 1
        cost = buildCostGold(kind)
        timber = timber - buildCostWood(kind)
        if kind = 0 then
          economyAvailable = economyAvailable - cost
        else
          cash = cash - cost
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
    if worldTick >= marchReady(key) and (sentId(key) <> id or sentEnemy(key) <> enemyPlayer or obsIdle(i) <> 0 or obsFailed(i) <> 0) then
      dr = attackMove(id, enemyHomeX, enemyHomeY)
      sentId(key) = id
      sentEnemy(key) = enemyPlayer
      marchReady(key) = worldTick + tickRate + 1
    end if
  end if
  i = i + 1
wend

' Payments are receipts from live queues, plans and foundations.
call observePayments()
if income > 0 then
  allocation = income + budgetRemainder
  economyBank = economyBank + allocation \ 5
  budgetRemainder = allocation mod 5
end if
if worldTick < nextEconomy then end
nextEconomy = worldTick + tickRate
cash = gold - economyBank - unpaidMilitary
if cash > gold - unpaidMilitary - unpaidEconomy then cash = gold - unpaidMilitary - unpaidEconomy
if cash < 0 then cash = 0
economyAvailable = economyBank - unpaidEconomy
timber = wood - unpaidWood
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
      if plan < 0 and buildQueueCount(id) = 0 and state <> 5 and state <> 12 and state <> 13 and state <> 17 and obsCarrying(i) = 0 then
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
  dr = cancel(builder)
  dr = queueBuild(builder, obsSub(stalled), obsX(stalled), obsY(stalled))
  placed = 1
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
      if canQueueTrain(id, 1) <> 0 then
        dr = queueTrain(id, 1)
        cash = cash - unitCostGold(1)
        projectedFood = projectedFood + 1
      end if
    end if
  end if
  i = i + 1
wend

' Unpaid queue slots are reserved above until their payment is observed.
' Producers without a successor also reserve gold, protecting the 20% share.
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
  if economyAllowance >= buildCostGold(0) and economyAvailable >= buildCostGold(0) and spare >= 0 and spareWood >= buildCostWood(0) then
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
  if cash >= price + soldierReserve + farmGold and researchTicks(smith) = 0 and queuedResearchCount(smith) = 0 and canQueueResearch(smith, upgrade) <> 0 then
    dr = queueResearch(smith, upgrade)
    cash = cash - price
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
    if economyAvailable >= unitCostGold(0) and cash >= soldierReserve + farmGold and trainingCount(hall) = 0 and canQueueTrain(hall, 0) <> 0 then
      dr = queueTrain(hall, 0)
      economyAvailable = economyAvailable - unitCostGold(0)
    end if
  end if
end if

' Mostly gold: use two lumber workers for the opening and urgent supply,
' otherwise one. Extra lumber is collected once an expansion can be funded.
woodGoal = 1
if bars = 0 or wood < buildCostWood(1) then woodGoal = 2
if economyAvailable >= buildCostGold(0) and wood < buildCostWood(0) + buildCostWood(1) then woodGoal = 2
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
          issued = 0
          if job = 1 then
            tree = nearestTree(obsX(i), obsY(i))
            if tree >= 0 then
              dr = harvest(id, tree, 1)
              issued = 1
            end if
          else
            mine = nearestUnsaturatedMine(mapSize)
            if mine = 0 then mine = nearestMine(obsX(i), obsY(i))
            if mine <> 0 then
              dr = harvest(id, mine, 0)
              issued = 1
            end if
          end if
          if issued <> 0 then
            workerId(key) = id
            workerJob(key) = job
          end if
        end if
      end if
    end if
  end if
  i = i + 1
wend
