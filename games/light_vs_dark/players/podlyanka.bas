' Podlyanka (Подлянка): hidden proxy Barracks and enemy gold denial.
' Independent bot fork of site policy 140, run 209 (2026.12.8.2).
' Includes forward Guard Tower and local Lumber Mill with home fallback.
' User recipe: 2gold,2wood,1hiddenproxy; homeFarm; immediate Warrior gold denial.
dim pRoles(8192)
dim pIds(8192)
dim qNX(31)
dim qNY(31)
dim cSeen(4095)
dim cLast(4095)
dim cMode(4095)
dim cGX(4095)
dim cGY(4095)
dim cUid(63)
dim cUx(63)
dim cUy(63)
dim cUk(63)
dim cUs(63)
dim cWid(31)
dim cWx(31)
dim cWy(31)
dim cWs(31)
dim cAx(15)
dim cAy(15)

' Focused user proxy opening. Exact 8.2 food is reserved at TRAIN admission.

sub proxyHomePlace(pKind)
  pPlaced = 0
  if pHomeWorker = 0 or canBuild(pKind) = 0 then
    exit sub
  end if
  pWi = obsIndexOf(pHomeWorker)
  if pWi < 0 then
    exit sub
  end if
  if plannedBuildKind(pHomeWorker) >= 0 then
    exit sub
  end if
  pTry = 0
  while pTry < 16 and pPlaced = 0
    pSlot = pHomeCursor mod 8
    pRadius = 4 + 2 * ((pHomeCursor \ 8) mod 4)
    pHomeCursor = pHomeCursor + 1
    pDx = 0
    pDy = 0
    if pSlot = 0 or pSlot = 4 or pSlot = 7 then pDx = 1
    if pSlot = 2 or pSlot = 5 or pSlot = 6 then pDx = -1
    if pSlot = 1 or pSlot = 4 or pSlot = 5 then pDy = 1
    if pSlot = 3 or pSlot = 6 or pSlot = 7 then pDy = -1
    pBx = pHx + pDx * pRadius
    pBy = pHy + pDy * pRadius
    if pBx >= 1 and pBy >= 1 and pBx + buildWidth(pKind) < mapSize - 1 and pBy + buildDepth(pKind) < mapSize - 1 then
      if canPlaceFor(pHomeWorker, pKind, pBx, pBy) <> 0 then
        pLane = 1
        pEdge = pBx - 1
        while pEdge <= pBx + buildWidth(pKind)
          if tilePassable(pEdge, pBy - 1) = 0 or tilePassable(pEdge, pBy + buildDepth(pKind)) = 0 then
            pLane = 0
          end if
          pEdge = pEdge + 1
        wend
        if pLane = 1 then
          if build(pHomeWorker, pKind, pBx, pBy) <> 0 then
            pPlaced = 1
            pGold = pGold - buildCostGold(pKind)
            pWood = pWood - buildCostWood(pKind)
            print "PR homeplan " + str$(worldTick) + " kind " + str$(pKind) + " worker " + str$(pHomeWorker) + " at " + str$(pBx) + "," + str$(pBy)
          end if
        end if
      end if
    end if
    pTry = pTry + 1
  wend
end sub

sub proxyEconomy()
  pGold = gold
  pWood = wood
  pHall = 0
  pFarms = 0
  pFarmWork = 0
  pMill = 0
  pMillWork = 0
  pPeons = 0
  pWoodWorkers = 0
  pHomeWorker = 0
  pI = 0
  while pI < obsCount
    if obsOwner(pI) = selfPlayer then
      if obsKind(pI) = 1 then
        if obsSub(pI) = 0 and obsUnderConstruction(pI) = 0 and pHall = 0 then
          pHall = obsId(pI)
        elseif obsSub(pI) = 1 then
          pFarms = pFarms + 1
          if obsUnderConstruction(pI) <> 0 then
            pFarmWork = 1
          end if
        elseif obsSub(pI) = 3 then
          pMillWork = 1
          if obsUnderConstruction(pI) = 0 then
            pMill = obsId(pI)
          end if
        end if
      elseif obsKind(pI) = 2 and obsSub(pI) = 0 then
        pPeons = pPeons + 1
        pId = obsId(pI)
        pKey = pId mod 8192
        if pIds(pKey) <> pId then
          pIds(pKey) = pId
          pAssigned = pAssigned + 1
          if pAssigned <= 5 then
            pRoles(pKey) = pAssigned
          elseif pAssigned = 7 then
            pRoles(pKey) = 3
          else
            pRoles(pKey) = 1
          end if
          if pAssigned = 5 then
            pFw = pId
          end if
          print "PR worker " + str$(worldTick) + " id " + str$(pId) + " role " + str$(pRoles(pKey))
        end if
        if pRoles(pKey) = 3 or pRoles(pKey) = 4 then
          pWoodWorkers = pWoodWorkers + 1
        end if
        if pRoles(pKey) = 1 or pRoles(pKey) = 2 then
          if pHomeWorker = 0 then
            pHomeWorker = pId
          end if
        end if
        if plannedBuildKind(pId) = 1 then
          pFarmWork = 1
        elseif plannedBuildKind(pId) = 3 then
          pMillWork = 1
        end if
        if pId <> pFw and plannedBuildKind(pId) < 0 then
          if obsIdle(pI) <> 0 or obsFailed(pI) <> 0 or worldTick = 0 then
            if pRoles(pKey) = 3 or pRoles(pKey) = 4 then
              pTree = nearestTree(obsX(pI), obsY(pI))
              if pTree >= 0 then
                pDiscard = harvest(pId, pTree, 1)
              end if
            else
              pHomeMine = nearestMine(homeX, homeY)
              if pHomeMine <> 0 then
                pDiscard = harvest(pId, pHomeMine, 0)
              end if
            end if
          end if
        end if
      end if
    end if
    pI = pI + 1
  wend
  pNeedFarm = 0
  if pFarms = 0 or foodCap - foodUsed <= 3 then
    pNeedFarm = 1
  end if
  if pNeedFarm = 1 and pFarmWork = 0 and foodCap < 300 then
    if pGold >= 500 and pWood >= 300 then
      call proxyHomePlace(1)
      if pPlaced <> 0 then
        pFarmWork = 1
      end if
    end if
  end if
  ' Mill follows six actually observed Warriors, never six TRAIN calls.
  if pWarriors >= 6 and pMillWork = 0 then
    if pGold >= 1000 and pWood >= 500 and pNeedFarm = 0 then
      fDue = 1
    end if
  end if
end sub

sub proxyProduction()
  pBarIndex = obsIndexOf(pBar)
  pReady = 0
  if pBarIndex >= 0 then
    if obsUnderConstruction(pBarIndex) = 0 then
      pReady = 1
    end if
  end if
  pReserveGold = 0
  pReserveWood = 0
  if pNeedFarm = 1 and pFarmWork = 0 then
    pReserveGold = 500
    pReserveWood = 300
  end if
  if pReady = 1 then
    pTroop = 1
    if pMill <> 0 and pTrainSeq mod 2 = 1 then
      pTroop = 2
    end if
    if trainingCount(pBar) < 2 and pGold >= unitCostGold(pTroop) + pReserveGold and pWood >= unitCostWood(pTroop) + pReserveWood then
      if canTrain(pBar, pTroop) <> 0 then
        if train(pBar, pTroop) <> 0 then
          pGold = pGold - unitCostGold(pTroop)
          pWood = pWood - unitCostWood(pTroop)
          pTrainSeq = pTrainSeq + 1
          print "PR train " + str$(worldTick) + " kind " + str$(pTroop) + " bar " + str$(pBar)
        end if
      end if
    end if
    if trainingCount(pBar) = 0 and worldTick >= pNextIdleNote then
      pNextIdleNote = worldTick + 24 * 10
      print "PR baridle " + str$(worldTick) + " gold " + str$(gold) + " wood " + str$(wood) + " food " + str$(foodUsed) + "/" + str$(foodCap) + " canTrain " + str$(canTrain(pBar, pTroop))
    end if
    ' Grow home economy only after the proxy is producing; save next Warrior.
    if pHall <> 0 and pPeons < 12 and pGold >= 800 + pReserveGold then
      if trainingCount(pHall) = 0 and canTrain(pHall, 0) <> 0 then
        if train(pHall, 0) <> 0 then
          pGold = pGold - unitCostGold(0)
        end if
      end if
    end if
  end if
end sub

' pFw worker; pHx,pHy home; pEx,pEy enemy Hall; pGold,pWood spendable bank.
' pPx,pPy site; pBar Barracks ID; pPhase 0 search,1 travel,2 planned,3 complete,4 failed.
' Call once/sec from tick0. q-prefixed names private. Estimated concealment, not enemy-vision oracle.
sub proxyChoose()
  qDist = distance(pHx, pHy, pEx, pEy)
  if qSearching = 0 then
    qSearching = 1
    qCursor = 0
    qBest = 2000000000
    qFound = 0
    qEnemies = 0
    qI = 0
    while qI < obsCount and qI < 256 and qEnemies < 32
      if obsOwner(qI) >= 0 then
        if relation(obsOwner(qI)) = 2 then
          qNX(qEnemies) = obsX(qI)
          qNY(qEnemies) = obsY(qI)
          qEnemies = qEnemies + 1
        end if
      end if
      qI = qI + 1
    wend
    qSafeDist = qDist
    if qSafeDist < 1 then qSafeDist = 1
    qScoutX = (pHx + pEx) \ 2 - (pHy - pEy) * 10 \ qSafeDist
    qScoutY = (pHy + pEy) \ 2 + (pHx - pEx) * 10 \ qSafeDist
    if qScoutX >= 1 and qScoutY >= 1 and qScoutX < mapSize - 1 and qScoutY < mapSize - 1 then
      if tilePassable(qScoutX, qScoutY) <> 0 then
        qDr = moveUnit(pFw, qScoutX, qScoutY)
        print "PH depart " + str$(worldTick) + " worker " + str$(pFw)
      end if
    end if
  end if
  qChecks = 0
  if qDist > 30 then
    while qCursor < 162 and qChecks < 12
          qAlong = 8 + (qCursor \ 54) * 4
          qSide = 10 + ((qCursor \ 18) mod 3) * 4
          qSign = -1 + ((qCursor \ 9) mod 2) * 2
          qOx = -3 + ((qCursor \ 3) mod 3) * 3
          qOy = -3 + (qCursor mod 3) * 3
          qAx = pEx + (pHx - pEx) * qAlong \ qDist - (pHy - pEy) * qSide * qSign \ qDist
          qAy = pEy + (pHy - pEy) * qAlong \ qDist + (pHx - pEx) * qSide * qSign \ qDist
              qX = qAx + qOx
              qY = qAy + qOy
              qSafe = 0
              if qX >= 2 and qY >= 2 and qX < mapSize - 5 and qY < mapSize - 5 then
                if distance(qX + 1, qY + 1, pEx + 2, pEy + 1) >= 15 then
                  if qX <> qOldX or qY <> qOldY then
                    if canPlace(2, qX, qY) <> 0 then
                      qSafe = 1
                      qI = 0
                      while qI < qEnemies and qSafe = 1
                        if distance(qX + 1, qY + 1, qNX(qI), qNY(qI)) < 13 then qSafe = 0
                        qI = qI + 1
                      wend
                    end if
                  end if
                end if
              end if
              if qSafe = 1 then
                qScore = distance(qX, qY, pHx, pHy) + 2 * distance(qX, qY, pEx, pEy)
                if qScore < qBest then
                  qBest = qScore
                  pPx = qX
                  pPy = qY
                  qFound = 1
                end if
              end if
          qCursor = qCursor + 1
          qChecks = qChecks + 1
    wend
  end if
  if qFound = 1 then
    qSearching = 0
    qAttempts = qAttempts + 1
    qDepartTick = worldTick
    qWpX = (pHx + pPx) \ 2 + (pPx - pEx) \ 3
    qWpY = (pHy + pPy) \ 2 + (pPy - pEy) \ 3
    qStage = 0
    if qWpX < 1 or qWpY < 1 or qWpX >= mapSize - 1 or qWpY >= mapSize - 1 then
      qStage = 1
    else
      if tilePassable(qWpX, qWpY) = 0 then qStage = 1
    end if
    pPhase = 1
    if qStage = 0 then
      qDr = moveUnit(pFw, qWpX, qWpY)
    else
      qDr = moveUnit(pFw, pPx, pPy)
    end if
    print "PH choose " + str$(worldTick) + " worker " + str$(pFw) + " site " + str$(pPx) + "," + str$(pPy) + " dogleg " + str$(qStage)
  elseif qCursor >= 162 or qDist <= 30 then
    pPhase = 4
    print "PH no-hidden-site " + str$(worldTick)
  end if
end sub

sub proxyWorker()
  qWi = obsIndexOf(pFw)
  if qWi < 0 then
    if pPhase <> 4 then print "PH worker-missing " + str$(worldTick)
    pPhase = 4
  else
    if pPhase = 0 then call proxyChoose()
    if pPhase = 1 then
      if qStage = 0 then
        if distance(obsX(qWi), obsY(qWi), qWpX, qWpY) <= 3 then
          qStage = 1
          qDr = moveUnit(pFw, pPx, pPy)
        end if
      else
        if pGold >= 600 and pWood >= 500 then
          if canQueueBuild(pFw, 2, pPx, pPy) <> 0 then
            if build(pFw, 2, pPx, pPy) <> 0 then
              pGold = pGold - 600
              pWood = pWood - 500
              pPhase = 2
              qPlanTick = worldTick
              print "PH plan " + str$(worldTick) + " worker " + str$(pFw) + " site " + str$(pPx) + "," + str$(pPy)
            end if
          end if
        end if
      end if
      if worldTick > qDepartTick + 24 * (2 * qDist + 45) then
        qOldX = pPx
        qOldY = pPy
        pPhase = 0
        if qAttempts >= 3 then pPhase = 4
        print "PH travel-timeout " + str$(worldTick)
      end if
    end if
    if pPhase = 2 then
      qI = 0
      while qI < obsCount and pBar = 0
        if obsKind(qI) = 1 and obsOwner(qI) = selfPlayer and obsSub(qI) = 2 then
          if distance(obsX(qI), obsY(qI), pPx, pPy) <= 1 then
            pBar = obsId(qI)
            print "PH foundation " + str$(worldTick) + " id " + str$(pBar)
          end if
        end if
        qI = qI + 1
      wend
      if pBar <> 0 then
        qBi = obsIndexOf(pBar)
        if qBi >= 0 then
          if obsUnderConstruction(qBi) = 0 then
            pPhase = 3
            print "PH complete " + str$(worldTick) + " id " + str$(pBar)
          end if
        else
          pPhase = 4
          print "PH foundation-missing " + str$(worldTick)
        end if
      else
        if worldTick > qPlanTick + 24 * 10 and plannedBuildKind(pFw) < 0 then
          qOldX = pPx
          qOldY = pPy
          pPhase = 0
          if qAttempts >= 3 then pPhase = 4
          print "PH dropped-plan " + str$(worldTick)
        end if
      end if
    end if
    if pPhase = 3 and obsIdle(qWi) = 1 then
      qTree = nearestTree(pPx, pPy)
      if qTree >= 0 then qDr = harvest(pFw, qTree, 1)
    end if
  end if
end sub

' Declaration block: copy these dims before all executable opening code.

' Call once per simulated second after economy. Exclusive own Soldier/Archer control.
' Inputs eHX/eHY = target Hall ORIGIN, pEnemy, pX/pY = proxy origin, pBar.
' Outputs pMine/pMX/pMY = observed candidate mine ID/center; pWarriors = actual
' unique Soldier IDs first observed alive. Counters are not TRAIN or kill counts.
sub proxyCombat()
  cHallX = eHX + 2
  cHallY = eHY + 1
  if pMine = 0 or worldTick mod 120 = 0 then
    cM = nearestMine(cHallX, cHallY)
    cI = obsIndexOf(cM)
    if cI >= 0 then
      if obsResource(cI) > 0 and distance(obsX(cI), obsY(cI), cHallX, cHallY) <= 14 then
        pMine = cM
        pMX = obsX(cI) + 1
        pMY = obsY(cI) + 1
      end if
    end if
  end if
  if pMine <> 0 then
    cDX = cHallX - pMX
    cDY = cHallY - pMY
    cD = distance(cHallX, cHallY, pMX, pMY)
    if cD < 1 then
      cD = 1
    end if
    cCampX = pMX + cDX * 3 \ cD
    cCampY = pMY + cDY * 3 \ cD
  else
    cD = distance(pX, pY, cHallX, cHallY)
    if cD < 1 then
      cD = 1
    end if
    cCampX = cHallX + (pX - cHallX) * 6 \ cD
    cCampY = cHallY + (pY - cHallY) * 6 \ cD
  end if
  ' The mine or Hall footprint may occupy the exact route point. Bounded ring.
  if tilePassable(cCampX, cCampY) = 0 then
    cFound = 0
    cQ = 0
    while cQ < 25 and cFound = 0
      cTX = cCampX + (cQ mod 5) - 2
      cTY = cCampY + (cQ \ 5) - 2
      if cTX >= 0 and cTY >= 0 and cTX < mapSize and cTY < mapSize then
        if tilePassable(cTX, cTY) <> 0 then
          cCampX = cTX
          cCampY = cTY
          cFound = 1
        end if
      end if
      cQ = cQ + 1
    wend
  end if
  cN = 0
  cWN = 0
  cAN = 0
  cI = 0
  while cI < obsCount
    if obsKind(cI) = 2 and obsHp(cI) > 0 and obsState(cI) < 14 then
      cK = obsSub(cI)
      cO = obsOwner(cI)
      if cO = selfPlayer then
        if (cK = 1 or cK = 2) and cN < 64 then
          cUid(cN) = obsId(cI)
          cUx(cN) = obsX(cI)
          cUy(cN) = obsY(cI)
          cUk(cN) = cK
          cUs(cN) = obsState(cI)
          cSlot = cUid(cN) mod 4096
          if cSeen(cSlot) <> cUid(cN) then
            cSeen(cSlot) = cUid(cN)
            cMode(cSlot) = -1
            cLast(cSlot) = 0
            if cK = 1 then
              pWarriors = pWarriors + 1
              print "PR born " + str$(worldTick) + " unit " + str$(cUid(cN)) + " warriors " + str$(pWarriors)
            end if
          end if
          cN = cN + 1
        end if
      elseif cO >= 0 then
        if relation(cO) = 2 then
          if cK = 0 and cWN < 32 and distance(obsX(cI), obsY(cI), cCampX, cCampY) <= 12 then
            cWid(cWN) = obsId(cI)
            cWx(cWN) = obsX(cI)
            cWy(cWN) = obsY(cI)
            cWs(cWN) = obsState(cI)
            cWN = cWN + 1
          elseif cK = 2 and cAN < 16 then
            cAx(cAN) = obsX(cI)
            cAy(cAN) = obsY(cI)
            cAN = cAN + 1
          end if
        end if
      end if
    end if
    cI = cI + 1
  wend
  cI = 0
  while cI < cN
    cId = cUid(cI)
    cSlot = cId mod 4096
    cTarget = 0
    cBest = 9999
    cJ = 0
    while cJ < cWN
      cScore = distance(cUx(cI), cUy(cI), cWx(cJ), cWy(cJ))
      ' Gold approach/return states are visible; enemy mineAssignment is private.
      if cWs(cJ) >= 4 and cWs(cJ) <= 7 then
        cScore = cScore - 24
      elseif cWs(cJ) = 12 or cWs(cJ) = 13 then
        cScore = cScore - 12
      end if
      if cScore < cBest then
        cBest = cScore
        cTarget = cWid(cJ)
      end if
      cJ = cJ + 1
    wend
    cTX = cCampX
    cTY = cCampY
    cCmd = 1
    ' A lone Warrior sidesteps a close Archer rather than duelling it head-on.
    cCloseA = -1
    cJ = 0
    while cJ < cAN and cCloseA < 0
      if distance(cUx(cI), cUy(cI), cAx(cJ), cAy(cJ)) <= 5 then
        cCloseA = cJ
      end if
      cJ = cJ + 1
    wend
    cSupport = 0
    cJ = 0
    while cJ < cN and cSupport < 2
      if distance(cUx(cI), cUy(cI), cUx(cJ), cUy(cJ)) <= 6 then
        cSupport = cSupport + 1
      end if
      cJ = cJ + 1
    wend
    if cUk(cI) = 1 and cCloseA >= 0 and cSupport < 2 then
      cTarget = 0
      cCmd = 0
      cDX = cUx(cI) - cAx(cCloseA)
      cDY = cUy(cI) - cAy(cCloseA)
      cD = distance(cUx(cI), cUy(cI), cAx(cCloseA), cAy(cCloseA))
      if cD < 1 then
        cD = 1
        cDX = 1
      end if
      cTX = cUx(cI) + cDX * 4 \ cD
      cTY = cUy(cI) + cDY * 4 \ cD
      if distance(cTX, cTY, cCampX, cCampY) > 12 then
        cTX = cCampX
        cTY = cCampY
      end if
    end if
    if cTarget <> 0 then
      if cMode(cSlot) <> 2 or cLast(cSlot) <> cTarget or cUs(cI) < 2 then
        if attackUnit(cId, cTarget) <> 0 then
          cMode(cSlot) = 2
          cLast(cSlot) = cTarget
          print "PR worker " + str$(worldTick) + " unit " + str$(cId) + " target " + str$(cTarget) + " mine " + str$(pMine)
        end if
      end if
    elseif cTX >= 0 and cTY >= 0 and cTX < mapSize and cTY < mapSize then
      if cMode(cSlot) <> cCmd or cGX(cSlot) <> cTX or cGY(cSlot) <> cTY or cUs(cI) = 0 then
        cAccepted = 0
        if cCmd = 0 then
          cAccepted = moveUnit(cId, cTX, cTY)
        else
          cAccepted = attackMove(cId, cTX, cTY)
        end if
        if cAccepted <> 0 then
          cMode(cSlot) = cCmd
          cGX(cSlot) = cTX
          cGY(cSlot) = cTY
          print "PR camp " + str$(worldTick) + " unit " + str$(cId) + " at " + str$(cTX) + "," + str$(cTY) + " mode " + str$(cCmd) + " mine " + str$(pMine)
        end if
      end if
    end if
    cI = cI + 1
  wend
end sub


' One optional Tower, from surplus after Farm/nextWarrior/uncommittedMill.
sub proxyGuardDefense()
  tHoldG = pReserveGold + 400
  tHoldW = pReserveWood
  tWi = obsIndexOf(pFw)
  tBi = obsIndexOf(pBar)
  if worldTick <= 24 * 600 and worldTick >= tGateNext then
    tGateNext = worldTick + 24 * 30
    tBarPresent = 0
    tWorkerPresent = 0
    if tBi >= 0 then tBarPresent = 1
    if tWi >= 0 then tWorkerPresent = 1
    print "PT gate " + str$(worldTick) + " bar " + str$(tBarPresent) + " worker " + str$(tWorkerPresent) + " phase " + str$(pPhase) + " warriors " + str$(pWarriors) + " bank " + str$(pGold) + "," + str$(pWood) + " hold " + str$(tHoldG) + "," + str$(tHoldW) + " mill " + str$(pMillWork)
  end if
  if tState = 0 and pWarriors >= 1 and pPhase = 3 and tWi >= 0 and tBi >= 0 then
    if pGold >= 550 + tHoldG and pWood >= 200 + tHoldW and plannedBuildKind(pFw) < 0 then
      tI = 0
      while tI < 8 and tState = 0
        tDx = (tI mod 3) - 1
        tDy = (tI \ 3) - 1
        if tI >= 4 then
          tDx = ((tI + 1) mod 3) - 1
          tDy = ((tI + 1) \ 3) - 1
        end if
        tX = pPx + 4 * tDx
        tY = pPy + 4 * tDy
        if tX >= 1 and tY >= 1 and tX < mapSize - 3 and tY < mapSize - 3 then
          if distance(tX + 1, tY + 1, cCampX, cCampY) > distance(pPx + 1, pPy + 1, cCampX, cCampY) then
            if canPlaceFor(pFw, 4, tX, tY) <> 0 then
              if build(pFw, 4, tX, tY) <> 0 then
                tX0 = tX
                tY0 = tY
                tState = 1
                tAt = worldTick
                pGold = pGold - 550
                pWood = pWood - 200
                print "PT plan " + str$(worldTick) + " at " + str$(tX) + "," + str$(tY)
              end if
            end if
          end if
        end if
        tI = tI + 1
      wend
      if tState = 0 and worldTick >= tNoSiteNext then
        tNoSiteNext = worldTick + 24 * 30
        print "PT no-legal-site " + str$(worldTick)
      end if
    end if
  end if
  if tState = 1 and tWi < 0 then
    tState = 4
    print "PT worker-missing " + str$(worldTick)
  end if
  if tState = 1 and tId = 0 then
    tI = 0
    while tI < obsCount and tId = 0
      if obsKind(tI) = 1 and obsOwner(tI) = selfPlayer and obsSub(tI) = 4 then
        if distance(obsX(tI), obsY(tI), tX0, tY0) <= 1 then
          tId = obsId(tI)
          print "PT foundation " + str$(worldTick) + " id " + str$(tId)
        end if
      end if
      tI = tI + 1
    wend
    if tWi < 0 then tState = 4
    if tWi >= 0 and worldTick > tAt + 240 and tId = 0 then
      if plannedBuildKind(pFw) < 0 then tState = 4
    end if
  end if
  if tId <> 0 then
    tTi = obsIndexOf(tId)
    if tTi < 0 then
      if tState <> 4 then print "PT lost " + str$(worldTick)
      tState = 4
    elseif obsUnderConstruction(tTi) = 0 then
      if tState = 1 or tState = 4 then
        tState = 2
        print "PT unarmed " + str$(worldTick)
      end if
      if tState = 2 and pMill <> 0 and pGold >= 500 + tHoldG and pWood >= 150 + tHoldW then
        if canUpgradeTower(tId, 1) <> 0 then
          if upgradeTower(tId, 1) <> 0 then
            tState = 3
            pGold = pGold - 500
            pWood = pWood - 150
            print "PT upgrade " + str$(worldTick)
          end if
        end if
      end if
      if tState = 3 and towerUpgrade(tId) = 1 and towerUpgradeTicks(tId) = 0 then
        tState = 5
        print "PT armed " + str$(worldTick)
      end if
    end if
  end if
end sub

' Substitute a local Mill for the existing six-Warrior home Mill when feasible.
' Caller retains original affordability/food/Warrior trigger; fPlaced=0 permits home fallback.
sub proxyForwardMill()
  fPlaced = 0
  fWi = obsIndexOf(pFw)
  if fWi < 0 or tState < 2 then exit sub
  if plannedBuildKind(pFw) >= 0 then exit sub
  if obsState(fWi) = 12 or obsState(fWi) = 13 then exit sub
  if pGold < 1000 or pWood < 500 or canBuild(3) = 0 then exit sub
  fI = 0
  while fI < 16 and fPlaced = 0
    fProbe = fCursor mod 16
    fCursor = fCursor + 1
    fSlot = fProbe mod 8
    fRadius = 4 + 2 * (fProbe \ 8)
    fDx = 0
    fDy = 0
    if fSlot = 0 or fSlot = 4 or fSlot = 7 then fDx = 1
    if fSlot = 2 or fSlot = 5 or fSlot = 6 then fDx = -1
    if fSlot = 1 or fSlot = 4 or fSlot = 5 then fDy = 1
    if fSlot = 3 or fSlot = 6 or fSlot = 7 then fDy = -1
    fX = pPx + fDx * fRadius
    fY = pPy + fDy * fRadius
    if fX >= 1 and fY >= 1 and fX < mapSize - 3 and fY < mapSize - 3 then
      if canPlaceFor(pFw, 3, fX, fY) <> 0 then
        if build(pFw, 3, fX, fY) <> 0 then
          fPlaced = 1
          fMillX = fX
          fMillY = fY
          fMillAt = worldTick
          fStage = 1
          fId = 0
          pGold = pGold - 600
          pWood = pWood - 500
          print "PF plan " + str$(worldTick) + " worker " + str$(pFw) + " from " + str$(obsX(fWi)) + "," + str$(obsY(fWi)) + " at " + str$(fX) + "," + str$(fY)
        end if
      end if
    end if
    fI = fI + 1
  wend
  if fPlaced = 0 then print "PF home-fallback " + str$(worldTick)
end sub

' Read-only observation; call once per callback before the next Mill admission.
sub proxyForwardMillStatus()
  if fStage = 0 or fStage = 4 then exit sub
  fWi = obsIndexOf(pFw)
  if fStage = 1 and fId = 0 then
    fI = 0
    while fI < obsCount and fId = 0
      if obsKind(fI) = 1 and obsOwner(fI) = selfPlayer and obsSub(fI) = 3 then
        if distance(obsX(fI), obsY(fI), fMillX, fMillY) <= 1 then
          fId = obsId(fI)
          print "PF foundation " + str$(worldTick) + " id " + str$(fId)
          if fWi >= 0 then print "PF builder-foundation " + str$(worldTick) + " xy " + str$(obsX(fWi)) + "," + str$(obsY(fWi))
        end if
      end if
      fI = fI + 1
    wend
    if fWi < 0 then
      if fId = 0 then fStage = 4
      print "PF worker-missing " + str$(worldTick)
    elseif fId = 0 and worldTick > fMillAt + 240 then
      if plannedBuildKind(pFw) < 0 then
        fStage = 4
        print "PF dropped-plan " + str$(worldTick)
      end if
    end if
  end if
  if fId <> 0 then
    fMi = obsIndexOf(fId)
    if fMi < 0 then
      fStage = 4
      print "PF lost " + str$(worldTick)
    elseif obsUnderConstruction(fMi) = 0 and fStage = 1 then
      fStage = 2
      print "PF complete " + str$(worldTick) + " id " + str$(fId)
      if fWi >= 0 then print "PF builder-complete " + str$(worldTick) + " xy " + str$(obsX(fWi)) + "," + str$(obsY(fWi))
    end if
  end if
end sub


' One bounded decision each simulated second. No base-policy army staging.
if worldTick < pNextDecision then
  end
end if
pNextDecision = worldTick + 24
pHx = homeX
pHy = homeY
pEx = enemyHomeX
pEy = enemyHomeY
eHX = enemyHomeX
eHY = enemyHomeY
if pEnemy <> enemyPlayer then
  pMine = 0
end if
pEnemy = enemyPlayer
call proxyForwardMillStatus()
fDue = 0
call proxyEconomy()
call proxyWorker()
if fDue = 1 then
  call proxyForwardMill()
  if fPlaced = 0 then
    call proxyHomePlace(3)
  end if
end if
pX = pPx
pY = pPy
call proxyProduction()
call proxyCombat()
call proxyGuardDefense()
if worldTick >= pNextReport then
  pNextReport = worldTick + 24 * 30
  print "PR state " + str$(worldTick) + " phase " + str$(pPhase) + " peons " + str$(pPeons) + " warriorsBorn " + str$(pWarriors) + " food " + str$(foodUsed) + "/" + str$(foodCap) + " bank " + str$(gold) + "," + str$(wood)
end if
end
