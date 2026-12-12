' Chernoknizhnik (Чернокнижник, Warlock): two-base Daemon rush.
' Guard Towers secure the approach; separate Cannon Towers form the second layer.
' Early Warlocks charge behind the wall while the economy funds Daemon research.
' Never attack with a Warlock or buy cheaper spells: save the full 255 mana.
' Daemons leave immediately because their magic decays; the casters stay home.
dim workerId(8191)
dim workerJob(8191)
dim sentId(8191)
dim sentEnemy(8191)
dim towerId(4095)
dim towerPath(4095)
dim towerBase(4095)
dim towerX(31)
dim towerY(31)
dim towerPlan(31)
dim towerPlanBase(31)
dim workerTowerPath(8191)
dim workerTowerBase(8191)
dim siteRing(127)
dim siteOffset(127)
dim cmdReadyTick(255)

sub pickBuilder(ax, ay)
  builder = 0
  best = 2000000000
  j = ownBuildings
  while j < ownBuildings + ownUnits
    if obsSub(j) = 0 then
      uid = obsId(j)
      state = obsState(j)
      if plannedBuildKind(uid) < 0 and state <> 5 and state <> 12 and state <> 13 and state <> 15 and state <> 16 and state <> 17 then
        rating = distance(obsX(j), obsY(j), ax, ay)
        if workerId(uid mod 8192) = uid and workerJob(uid mod 8192) = 1 then rating = rating + mapSize
        if rating < best then
          best = rating
          builder = uid
        end if
      end if
    end if
    j = j + 1
  wend
end sub

sub acceptSite(kind, x, y)
  if placed <> 0 or canPlaceFor(builder, kind, x, y) = 0 then exit sub
  lane = 1
  edge = x - 1
  while edge <= x + buildWidth(kind)
    if tilePassable(edge, y - 1) = 0 or tilePassable(edge, y + buildDepth(kind)) = 0 then lane = 0
    edge = edge + 1
  wend
  edge = y
  while edge < y + buildDepth(kind)
    if tilePassable(x - 1, edge) = 0 or tilePassable(x + buildWidth(kind), edge) = 0 then lane = 0
    edge = edge + 1
  wend
  if lane = 0 then exit sub
  discarded = build(builder, kind, x, y)
  placed = 1
  didBuild = 1
  constructionWorker = builder
  cash = cash - buildCostGold(kind)
  timber = timber - buildCostWood(kind)
  if kind = 4 then
    slot = towerSerial mod 32
    towerSerial = towerSerial + 1
    towerX(slot) = x
    towerY(slot) = y
    towerPlan(slot) = wantedPath
    towerPlanBase(slot) = buildBase
    workerTowerPath(builder mod 8192) = wantedPath
    workerTowerBase(builder mod 8192) = buildBase
  end if
end sub

sub buildNear(kind, ax, ay, baseSlot)
  placed = 0
  buildBase = baseSlot
  if cash < buildCostGold(kind) or timber < buildCostWood(kind) or canBuild(kind) = 0 then exit sub
  call pickBuilder(ax, ay)
  if builder = 0 then exit sub
  ' Use the actual narrow approach for the first base's Guard screen.
  if kind = 4 and wantedPath = 1 and baseSlot = 0 and enemyPlayer >= 0 then
    site = towerSite(builder, enemyHomeX, enemyHomeY)
    if site >= 0 then call acceptSite(kind, site mod mapSize, site \ mapSize)
    if placed <> 0 then exit sub
  end if
  key = kind * 16 + baseSlot * 4
  if kind = 4 then key = key + wantedPath
  radius = siteRing(key)
  if radius < 4 then radius = 4
  cursor = siteOffset(key)
  attempts = 0
  while attempts < 48 and placed = 0
    side = cursor \ (2 * radius)
    offset = cursor mod (2 * radius)
    x = ax - radius
    y = ay - radius
    if side = 0 then x = x + offset
    if side = 1 then
      x = ax + radius
      y = y + offset
    end if
    if side = 2 then
      x = ax + radius - offset
      y = ay + radius
    end if
    if side = 3 then y = ay + radius - offset
    cursor = cursor + 1
    if cursor >= 8 * radius then
      cursor = 0
      radius = radius + 1
      if radius > 20 then radius = 4
    end if
    allowed = 1
    if kind = 4 then
      ' Cannon positions sit behind the outer Guard screen, facing the enemy.
      if wantedPath = 2 and distance(x, y, ax, ay) > 9 then allowed = 0
      if enemyPlayer >= 0 then
        if (x - ax) * (enemyHomeX - ax) + (y - ay) * (enemyHomeY - ay) < 0 then allowed = 0
      end if
    end if
    if allowed <> 0 then call acceptSite(kind, x, y)
    attempts = attempts + 1
  wend
  siteRing(key) = radius
  siteOffset(key) = cursor
end sub

' The caster controller is deliberately separate from the Daemon controller.
i = ownBuildings
while i < ownBuildings + ownUnits
  id = obsId(i)
  kind = obsSub(i)
  key = id mod 8192
  if kind = 3 and worldTick >= cmdReadyTick(key mod 256) then
    casterOrderIssued = 0
    if unitHoldFire(id) = 0 then
      discarded = setHoldFire(id, 1)
      casterOrderIssued = 1
    end if
    if unitSelfPreservation(id) = 0 then
      discarded = setSelfPreservation(id, 1)
      casterOrderIssued = 1
    end if
    if mana(id) >= spellManaCost(5) and canCast(id, 5, 0, 0) <> 0 then
      discarded = castSpell(id, 5, 0, 0)
      casterOrderIssued = 1
      daemonCastOrders = daemonCastOrders + 1
    end if
    parkX = homeX + 2
    parkY = homeY + 2
    if secondHallReady <> 0 and expArmedGuards > 0 and expArmedCannons > 0 and key mod 2 = 1 then
      parkX = secondX + 2
      parkY = secondY + 2
    end if
    if enemyPlayer >= 0 then
      if enemyHomeX > parkX then parkX = parkX - 4
      if enemyHomeX < parkX then parkX = parkX + 4
      if enemyHomeY > parkY then parkY = parkY - 4
      if enemyHomeY < parkY then parkY = parkY + 4
    end if
    parkX = parkX + key mod 5 - 2
    parkY = parkY + (key \ 5) mod 5 - 2
    if obsIdle(i) <> 0 or obsFailed(i) <> 0 then
      if distance(obsX(i), obsY(i), parkX, parkY) > 2 and tilePassable(parkX, parkY) <> 0 then
        discarded = moveUnit(id, parkX, parkY)
        casterOrderIssued = 1
      end if
    end if
    if casterOrderIssued <> 0 then cmdReadyTick(key mod 256) = worldTick + tickRate + 1
  elseif kind = 7 and enemyPlayer >= 0 then
    if worldTick >= cmdReadyTick(key mod 256) and (sentId(key) <> id or sentEnemy(key) <> enemyPlayer or obsIdle(i) <> 0 or obsFailed(i) <> 0) then
      discarded = attackMove(id, enemyHomeX, enemyHomeY)
      sentId(key) = id
      sentEnemy(key) = enemyPlayer
      cmdReadyTick(key mod 256) = worldTick + tickRate + 1
    end if
  end if
  i = i + 1
wend

if worldTick < nextEconomy then end
nextEconomy = worldTick + tickRate
cash = gold
timber = wood
didBuild = 0
constructionWorker = 0
activeSites = 0
stalled = -1
halls = 0
readyHalls = 0
pendingHall = 0
secondHall = 0
secondHallReady = 0
mill = 0
barracks = 0
smith = 0
churches = 0
readyChurches = 0
firstChurch = 0
researchPending = 0
workers = 0
casters = 0
queued = 0
queuedWorkers = 0
repairers = 0
pendingFarms = 0
homeGuards = 0
homeCannons = 0
expGuards = 0
expCannons = 0
expArmedGuards = 0
expArmedCannons = 0
armedCannons = 0
armedGuards = 0
repairTarget = -1

' Find the two bases before classifying their towers.
i = 0
while i < ownBuildings
  if obsSub(i) = 0 then
    halls = halls + 1
    if obsUnderConstruction(i) = 0 then readyHalls = readyHalls + 1
    if obsX(i) <> homeX or obsY(i) <> homeY then
      secondHall = obsId(i)
      secondX = obsX(i)
      secondY = obsY(i)
      if obsUnderConstruction(i) = 0 then secondHallReady = 1
    end if
  end if
  i = i + 1
wend
i = 0
while i < ownBuildings + ownUnits
  id = obsId(i)
  kind = obsSub(i)
  if obsKind(i) = 1 then
    if obsUnderConstruction(i) <> 0 then
      activeSites = activeSites + 1
      if obsNeedsBuilder(i) <> 0 then stalled = i
    end if
    if kind = 0 then
      queued = queued + trainingCount(id)
      queuedWorkers = queuedWorkers + trainingCount(id)
    end if
    if kind = 1 and obsUnderConstruction(i) <> 0 then pendingFarms = pendingFarms + 1
    if kind = 2 then barracks = barracks + 1
    if kind = 3 then mill = mill + 1
    if kind = 7 then smith = smith + 1
    if kind = 6 then
      churches = churches + 1
      queued = queued + trainingCount(id)
      if obsUnderConstruction(i) = 0 then
        readyChurches = readyChurches + 1
        if firstChurch = 0 then firstChurch = id
      end if
      if researchKind(id) = 9 then researchPending = 1
    end if
    if kind = 4 then
      key = id mod 4096
      if towerId(key) <> id then
        towerId(key) = id
        towerPath(key) = 1
        towerBase(key) = 0
        p = 0
        while p < 32
          if towerPlan(p) <> 0 and towerX(p) = obsX(i) and towerY(p) = obsY(i) then
            towerPath(key) = towerPlan(p)
            towerBase(key) = towerPlanBase(p)
          end if
          p = p + 1
        wend
      end if
      path = towerPath(key)
      baseSlot = towerBase(key)
      if path = 1 then
        if baseSlot = 0 then homeGuards = homeGuards + 1
        if baseSlot = 1 then expGuards = expGuards + 1
      else
        if baseSlot = 0 then homeCannons = homeCannons + 1
        if baseSlot = 1 then expCannons = expCannons + 1
      end if
      if towerUpgrade(id) = 2 then armedCannons = armedCannons + 1
      if towerUpgrade(id) = 1 then armedGuards = armedGuards + 1
      if baseSlot = 1 and towerUpgrade(id) = 1 then expArmedGuards = expArmedGuards + 1
      if baseSlot = 1 and towerUpgrade(id) = 2 then expArmedCannons = expArmedCannons + 1
      if obsUnderConstruction(i) = 0 and obsHp(i) * 4 < obsMaxHp(i) * 3 then repairTarget = i
    end if
  elseif kind = 0 then
    workers = workers + 1
    if obsState(i) = 15 or obsState(i) = 16 then repairers = repairers + 1
    plan = plannedBuildKind(id)
    if plan >= 0 then
      activeSites = activeSites + 1
      if plan = 0 then pendingHall = pendingHall + 1
      if plan = 1 then pendingFarms = pendingFarms + 1
      if plan = 2 then barracks = barracks + 1
      if plan = 3 then mill = mill + 1
      if plan = 7 then smith = smith + 1
      if plan = 6 then churches = churches + 1
      if plan = 4 then
        if workerTowerPath(id mod 8192) = 2 then
          if workerTowerBase(id mod 8192) = 0 then homeCannons = homeCannons + 1
          if workerTowerBase(id mod 8192) = 1 then expCannons = expCannons + 1
        else
          if workerTowerBase(id mod 8192) = 0 then homeGuards = homeGuards + 1
          if workerTowerBase(id mod 8192) = 1 then expGuards = expGuards + 1
        end if
      end if
    end if
  elseif kind = 3 then
    casters = casters + 1
  end if
  i = i + 1
wend

farmGold = 0
farmWood = 0
workerGoal = 5
if armedGuards > 0 then workerGoal = 8
if readyHalls >= 2 then workerGoal = 20
farmHorizon = buildTicks(1) + 25 * tickRate
futureFood = workers + casters + queued + 2
futureFood = futureFood + readyChurches * ((farmHorizon + unitTrainTicks(3) - 1) \ unitTrainTicks(3))
if workers + queuedWorkers < workerGoal then futureFood = futureFood + readyHalls * ((farmHorizon + unitTrainTicks(0) - 1) \ unitTrainTicks(0))
if futureFood >= foodCap + pendingFarms * buildFood(1) and foodCap < unitLimit() then
  farmGold = buildCostGold(1)
  farmWood = buildCostWood(1)
  anchor = 0
  if secondHall <> 0 then anchor = farmSerial mod 2
  ax = homeX
  ay = homeY
  if anchor = 1 then
    ax = secondX
    ay = secondY
  end if
  call buildNear(1, ax, ay, anchor)
  if placed <> 0 then
    farmSerial = farmSerial + 1
    farmGold = 0
    farmWood = 0
  end if
end if

' Arm the Guard screen first; Cannon upgrades require their own shells.
i = 0
while i < ownBuildings
  if obsSub(i) = 4 and obsUnderConstruction(i) = 0 then
    id = obsId(i)
    path = towerPath(id mod 4096)
    if towerUpgrade(id) = 0 and towerUpgradeTarget(id) = 0 then
      if cash >= towerUpgradeGold(path) + farmGold and timber >= towerUpgradeWood(path) + farmWood and canUpgradeTower(id, path) <> 0 then
        discarded = upgradeTower(id, path)
        cash = cash - towerUpgradeGold(path)
        timber = timber - towerUpgradeWood(path)
      end if
    end if
  end if
  i = i + 1
wend

' Train two early Warlocks so mana charges while the research is funded.
totalCasters = casters
i = 0
while i < ownBuildings
  if obsSub(i) = 6 then totalCasters = totalCasters + trainingCount(obsId(i))
  i = i + 1
wend
if firstChurch <> 0 and totalCasters < 2 and homeGuards >= 2 then
  if cash >= unitCostGold(3) + farmGold and trainingCount(firstChurch) = 0 and canTrain(firstChurch, 3) <> 0 then
    discarded = train(firstChurch, 3)
    cash = cash - unitCostGold(3)
    totalCasters = totalCasters + 1
  end if
end if
if researchLevel(9) = 0 and researchPending = 0 and firstChurch <> 0 and armedCannons >= 1 then
  if cash >= 8000 + farmGold and canResearch(firstChurch, 9) <> 0 then
    discarded = research(firstChurch, 9)
    cash = cash - 8000
    researchPending = 1
  end if
end if

wanted = -1
wantedBase = 0
wantedPath = 1
if mill = 0 then
  wanted = 3
elseif homeGuards < 2 then
  wanted = 4
elseif barracks = 0 then
  wanted = 2
elseif churches = 0 then
  wanted = 6
elseif totalCasters > 0 and halls + pendingHall < 2 then
  wanted = 0
elseif smith = 0 then
  wanted = 7
elseif homeCannons < 1 then
  wanted = 4
  wantedPath = 2
elseif researchLevel(9) <> 0 then
  if homeCannons < 2 then
    wanted = 4
    wantedPath = 2
  elseif expGuards < 1 then
    wanted = 4
    wantedBase = 1
  elseif expCannons < 1 then
    wanted = 4
    wantedPath = 2
    wantedBase = 1
  elseif churches < 6 then
    wanted = 6
    wantedBase = churches mod 2
  end if
end if

if didBuild = 0 and stalled >= 0 then
  call pickBuilder(obsX(stalled), obsY(stalled))
  if builder <> 0 then
    discarded = build(builder, obsSub(stalled), obsX(stalled), obsY(stalled))
    didBuild = 1
    constructionWorker = builder
  end if
end if
if didBuild = 0 and activeSites < 2 and wanted >= 0 then
  if cash >= buildCostGold(wanted) + farmGold and timber >= buildCostWood(wanted) + farmWood then
    ax = homeX
    ay = homeY
    if wantedBase = 1 and secondHall <> 0 then
      ax = secondX
      ay = secondY
    end if
    if wanted = 0 then
      expansion = -1
      best = 2000000000
      m = ownBuildings + ownUnits
      while m < obsCount
        if obsKind(m) = 3 and obsResource(m) > 0 then
          depot = obsIndexOf(nearestDropOff(obsX(m), obsY(m), 0))
          allowed = 1
          if depot >= 0 then
            if distance(obsX(m), obsY(m), obsX(depot), obsY(depot)) < 10 then allowed = 0
          end if
          dist = distance(obsX(m), obsY(m), homeX, homeY)
          if enemyPlayer >= 0 then
            if distance(obsX(m), obsY(m), enemyHomeX, enemyHomeY) < dist then allowed = 0
          end if
          if allowed <> 0 and dist < best then
            best = dist
            expansion = m
          end if
        end if
        m = m + 1
      wend
      if expansion >= 0 then call buildNear(0, obsX(expansion), obsY(expansion), 1)
    else
      call buildNear(wanted, ax, ay, wantedBase)
    end if
  end if
end if

' Once unlocked, every Church pumps Warlocks. Leave roster room for summons.
if researchLevel(9) <> 0 and totalCasters + totalCasters \ 2 + workers + 8 < unitLimit() then
  i = 0
  while i < ownBuildings
    if obsSub(i) = 6 and obsUnderConstruction(i) = 0 then
      id = obsId(i)
      if totalCasters + totalCasters \ 2 + workers + 8 < unitLimit() and cash >= unitCostGold(3) + farmGold and trainingCount(id) < 1 and canTrain(id, 3) <> 0 then
        discarded = train(id, 3)
        cash = cash - unitCostGold(3)
        totalCasters = totalCasters + 1
      end if
    end if
    i = i + 1
  wend
end if

' Build income on two bases, protecting Farm stock and the first tower buys.
if workers + queuedWorkers < workerGoal and workers + casters + queued + 2 < foodCap then
  reserve = farmGold
  if wanted >= 0 and workers >= 8 then reserve = reserve + buildCostGold(wanted)
  if workers < 8 or timber >= 2 * buildCostWood(1) then
    i = 0
    while i < ownBuildings
      if obsSub(i) = 0 and obsUnderConstruction(i) = 0 then
        id = obsId(i)
        if cash >= unitCostGold(0) + reserve and trainingCount(id) = 0 and workers + queuedWorkers < workerGoal and canTrain(id, 0) <> 0 then
          discarded = train(id, 0)
          cash = cash - unitCostGold(0)
          queued = queued + 1
          queuedWorkers = queuedWorkers + 1
        end if
      end if
      i = i + 1
    wend
  end if
end if

' Repair the wall with one worker, without commandeering active builders.
repairWorker = 0
if repairTarget >= 0 and repairers = 0 and didBuild = 0 and cash >= 100 and timber >= 100 then
  call pickBuilder(obsX(repairTarget), obsY(repairTarget))
  if builder <> 0 then
    discarded = repair(builder, obsId(repairTarget))
    repairWorker = builder
  end if
end if

woodStock = 900
if wanted >= 0 then woodStock = woodStock + buildCostWood(wanted)
woodGoal = 2 + (readyChurches + 1) \ 2
if researchLevel(9) = 0 and timber < woodStock then woodGoal = 4
if farmGold > 0 and timber < 600 then woodGoal = woodGoal + 1
if workers >= 5 and woodGoal > (workers - 1) \ 2 then woodGoal = (workers - 1) \ 2
if timber >= woodStock + 600 then woodGoal = 2
woodAssigned = 0
i = ownBuildings
while i < ownBuildings + ownUnits
  if obsSub(i) = 0 then
    id = obsId(i)
    if workerId(id mod 8192) = id and workerJob(id mod 8192) = 1 then woodAssigned = woodAssigned + 1
  end if
  i = i + 1
wend
i = ownBuildings
while i < ownBuildings + ownUnits
  if obsSub(i) = 0 then
    id = obsId(i)
    state = obsState(i)
    if plannedBuildKind(id) < 0 and state <> 12 and state <> 13 and state <> 15 and state <> 16 and id <> constructionWorker and id <> repairWorker then
      key = id mod 8192
      oldJob = -1
      if workerId(key) = id then oldJob = workerJob(key)
      job = 0
      if oldJob = 1 then job = 1
      if woodAssigned < woodGoal and oldJob <> 1 then job = 1
      if woodAssigned > woodGoal and oldJob = 1 then job = 0
      if obsCarrying(i) <> 0 and obsIdle(i) <> 0 then
        depotId = nearestDropOff(obsX(i), obsY(i), carriedWood(id) > 0)
        if depotId <> 0 then discarded = deposit(id, depotId)
      end if
      if oldJob <> job or workerId(key) <> id or obsIdle(i) <> 0 or obsFailed(i) <> 0 then
        if state <> 5 and state <> 17 and obsCarrying(i) = 0 then
          accepted = 0
          if job = 1 then
            tree = nearestTree(obsX(i), obsY(i))
            if tree >= 0 then
              discarded = harvest(id, tree, 1)
              accepted = 1
            end if
          else
            mine = nearestUnsaturatedMine(28)
            if mine = 0 then mine = nearestMine(obsX(i), obsY(i))
            if mine <> 0 then
              discarded = harvest(id, mine, 0)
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
