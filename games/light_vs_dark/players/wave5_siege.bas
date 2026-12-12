dim spendring(63)
dim cmdid(511)
dim cmdready(511)
dim ordtag(511)
dim unitrole(1023)
dim prodtbl(2047)
dim ownhalls(35)
dim ownbarracks(31)
dim bases(191)
dim mineid(47)
dim minex(47)
dim miney(47)
dim minegold(47)
dim mineminers(47)
dim minevisit(95)
dim mineok(47)
dim minehid(63)
dim minehidx(63)
dim enlive(7)
dim enhx(7)
dim enhy(7)
dim encleared(7)
dim enseen(7)
dim enemyhalls(119)
dim clerics(35)
dim catid(11)
dim catobs(11)
dim cattgt(11)
dim catfired(11)
dim catphase(11)
dim cataimxy(11)
dim catimpact(11)
dim projcache(191)
dim enemycats(23)
dim enemyclerics(35)
dim rangedstate(35)
dim raidtargets(31)
dim esoldxy(19)
dim corpxy(11)
dim allies(7)
dim lanestate(5)
nowtick = worldtick
actmoves = 0
actatks = 0
actmicro = 0
if (initdone = 0) then
  initdone = 1
  selfseat = selfplayer
  mapdim = mapsize
  unitcap = unitlimit()
  starthx = homex
  starthy = homey
  prevgold = gold
  prevwood = wood
  estdelay = 12
  probeissuetick = (-1)
  probedone = 0
  pendbldkind = (-1)
  pendblduntil = 0
  if (starthx < (mapdim \ 2)) then
    sidedir = 1
    teamoffset = 0
    enemyoffset = 3
  else
    sidedir = (-1)
    teamoffset = 3
    enemyoffset = 0
  end if
  if (playercount = 2) then
    macromode = 1
    seatrole = 0
    estdelay = 4
  else
    macromode = 0
    seatrole = (selfseat mod 3)
  end if
  if (seatrole = 2) then
    knightswing = 1
  else
    knightswing = 0
  end if
  mainmineidx = (-1)
  nataidx = (-1)
  natbidx = (-1)
  outaidx = (-1)
  outbidx = (-1)
  helplane = (-1)
  focuslane = 1
  focusenemy = (enemyoffset + 1)
  focusswitchedtick = (-300)
  laneevaltick = 0
  lanestate(0) = 0
  lanestate(1) = 0
  lanestate(2) = 0
  lanestate(3) = (-1000)
  lanestate(4) = (-1000)
  lanestate(5) = (-1000)
  opphase = 0
  oplaunchtick = 4800
  opr0 = 0
  opr1 = 0
  opr2 = 0
  opbarriersince = 0
  ophuntuntil = 0
  oprvx = ((mapdim \ 2) - (14 * sidedir))
  oprvy = 89
  lastdmtick = (-100)
  lastpingtick = (-100)
  lasthelpdmtick = (-100)
  lastdvtick = (-200)
  pllastkind = (-1)
  worstbaseidx = (-1)
  i = 0
  while (i < 16)
    spendring(i) = (-100)
    spendring((16 + i)) = 0
    spendring((32 + i)) = 0
    spendring((48 + i)) = 0
    i = (i + 1)
  wend
  i = 0
  while (i < 64)
    minehid(i) = 0
    minehidx(i) = (-1)
    i = (i + 1)
  wend
  i = 0
  while (i < 24)
    enemyhalls(i) = 0
    enemyhalls((96 + i)) = 0
    i = (i + 1)
  wend
  i = 0
  while (i < 12)
    catid(i) = 0
    catobs(i) = (-1)
    cattgt(i) = 0
    catfired(i) = 0
    catphase(i) = 0
    cataimxy(i) = 0
    catimpact(i) = 0
    rangedstate(i) = 0
    rangedstate((12 + i)) = 0
    rangedstate((24 + i)) = 0
    bases((i * 16)) = 0
    i = (i + 1)
  wend
  i = 0
  while (i < 8)
    enlive(i) = 0
    encleared(i) = 0
    enseen(i) = 0
    if (sidedir = 1) then
      enhx(i) = (mapdim - 18)
    else
      enhx(i) = 16
    end if
    if ((i mod 3) = 0) then
      enhy(i) = 43
    end if
    if ((i mod 3) = 1) then
      enhy(i) = 89
    end if
    if ((i mod 3) = 2) then
      enhy(i) = 135
    end if
    i = (i + 1)
  wend
  if (enemyplayer >= 0) then
    if (enemyplayer < 8) then
      enhx(enemyplayer) = enemyhomex
      enhy(enemyplayer) = enemyhomey
    end if
  end if
  stagex = (starthx + (14 * sidedir))
  stagey = starthy
end if
if (pendbldkind >= 0) then
  if (nowtick >= pendblduntil) then
    pendbldkind = (-1)
  end if
end if
aux1 = gold
aux2 = wood
prevgold = aux1
prevwood = aux2
k = (nowtick mod 16)
spendring(k) = nowtick
spendring((16 + k)) = 0
spendring((32 + k)) = 0
spendring((48 + k)) = 0
costg = 0
costw = 0
costf = 0
i = 0
while (i < 16)
  if ((nowtick - spendring(i)) >= estdelay) then
    spendring((16 + i)) = 0
    spendring((32 + i)) = 0
    spendring((48 + i)) = 0
  else
    costg = (costg + spendring((16 + i)))
    costw = (costw + spendring((32 + i)))
    costf = (costf + spendring((48 + i)))
  end if
  i = (i + 1)
wend
spendgold = (aux1 - costg)
spendwood = (aux2 - costw)
freefood = ((foodcap - foodused) - costf)
resgold = 0
reswood = 0
if (spendgold < 0) then
  spendgold = 0
end if
if (spendwood < 0) then
  spendwood = 0
end if
hallcnt = 0
halldonecnt = 0
raxcnt = 0
raxdonecnt = 0
twrcnt = 0
unarmedtwr = 0
farmcnt = 0
millid = 0
milldone = 0
millalmost = 0
smithid = 0
smithdone = 0
smithalmost = 0
churchid = 0
churchdone = 0
churchalmost = 0
stablesid = 0
stablesdone = 0
stablesalmost = 0
busysites = 0
foodcoming = 0
stallidx = (-1)
repairbld = 0
repairx = 0
repairy = 0
repairurgent = 0
hallcrisis = 0
obsunpaidgold = 0
obsunpaidwood = 0
obsqueuedfood = 0
resqueuedmask = 0
macropaidpeons = 0
macropaidbldg = 0
macropaidbldw = 0
planfarmcnt = 0
planraxcnt = 0
planmill = 0
plansmith = 0
planchurch = 0
planstables = 0
plantwrcnt = 0
planhallcnt = 0
peoncnt = 0
peonqueued = 0
peonmini = 999999
peonmaxi = (-1)
idlepeoncnt = 0
minercnt = 0
lumbercnt = 0
soldcnt = 0
archcnt = 0
knightcnt = 0
knightqueued = 0
catcnt = 0
catqueued = 0
clericcnt = 0
clericqueued = 0
skelcnt = 0
armycnt = 0
homeguardcnt = 0
homeguardstr = 0
homedefstr = 0
defneedstr = 0
defgold = 0
defwood = 0
deffood = 0
raidercnt = 0
earlyraidcnt = 0
armysumx = 0
armysumy = 0
armyfrontn = 0
prevleadx = leadx
prevleady = leady
leadx = 0
leady = 0
leadbest = 999999
formsumx = 0
formsumy = 0
formn = 0
assaultcnt = 0
rvreadycnt = 0
allyrvcnt = 0
lp0 = 0
lp1 = 0
lp2 = 0
clcnt = 0
catlistcnt = 0
leadcatx = 0
leadcaty = 0
leadcatbest = 999999
ecatcnt = 0
eclcnt = 0
eraidcnt = 0
esoldcnt = 0
corpcnt = 0
i = 0
while (i < 12)
  catobs(i) = (-1)
  i = (i + 1)
wend
homeencnt = 0
homeenstr = 0
homeenid = 0
homeenx = 0
homeeny = 0
proxyid = 0
proxyx = 0
proxyy = 0
entwrid = 0
entwrx = 0
entwry = 0
entwrcnt = 0
enarchcnt = 0
visenbldid = 0
visenbldx = 0
visenbldy = 0
visenhallid = 0
visenhallx = 0
visenhally = 0
allyfrontcnt = 0
allysumx = 0
allysumy = 0
i = 0
while (i < 8)
  enlive(i) = 0
  i = (i + 1)
wend
enlivecnt = 0
allycnt = 0
i = 0
cnt = neighborcount
while (i < cnt)
  id = neighbor(i)
  if (id >= 0) then
    if (id < 8) then
      k = relation(id)
      if (k = 2) then
        enlive(id) = 1
        enlivecnt = (enlivecnt + 1)
      end if
      if (k = 3) then
        if (allycnt < 4) then
          allies(allycnt) = id
          ty = 89
          if ((id mod 3) = 0) then
            ty = 43
          end if
          if ((id mod 3) = 2) then
            ty = 135
          end if
          allies((4 + allycnt)) = ((starthx * 256) + ty)
          allycnt = (allycnt + 1)
        end if
      end if
    end if
  end if
  i = (i + 1)
wend
i = 0
while (i < minecnt)
  mineminers(i) = 0
  i = (i + 1)
wend
aux1 = ownbuildings
aux2 = (aux1 + ownunits)
aux3 = obscount
i = 0
while (i < basecnt)
  bases(((i * 16) + 3)) = (-1)
  i = (i + 1)
wend
i = 0
while (i < aux1)
  osub = obssub(i)
  id = obsid(i)
  ux = obsx(i)
  uy = obsy(i)
  k = obsunderconstruction(i)
  if (k <> 0) then
    if (pendbldkind = osub) then
      pendbldkind = (-1)
    end if
  end if
  if (k <> 0) then
    busysites = (busysites + 1)
    if (osub = 1) then
      foodcoming = (foodcoming + 4)
    end if
    if (osub = 0) then
      foodcoming = (foodcoming + 10)
    end if
    if (stallidx < 0) then
      if (obsneedsbuilder(i) <> 0) then
        stallidx = i
      end if
    end if
  else
    tx = obshp(i)
    ty = obsmaxhp(i)
    if (tx < ty) then
      if (osub = 0) then
        if ((tx * 100) < (ty * 60)) then
          repairurgent = 1
        end if
        if ((tx * 100) < (ty * 45)) then
          hallcrisis = 1
        end if
        if ((repairbld = 0) or ((tx * 100) < (ty * 80))) then
          repairbld = id
          repairx = ux
          repairy = uy
        end if
      else
        if (osub = 4) then
          if (repairbld = 0) then
            repairbld = id
            repairx = ux
            repairy = uy
          end if
        end if
      end if
    end if
  end if
  if (osub = 0) then
    if (hallcnt < 12) then
      ownhalls(hallcnt) = id
      ownhalls((12 + hallcnt)) = ((ux * 256) + uy)
      if (k = 0) then
        ownhalls((24 + hallcnt)) = 2
        halldonecnt = (halldonecnt + 1)
      else
        if ((obshp(i) * 100) >= (obsmaxhp(i) * 88)) then
          ownhalls((24 + hallcnt)) = 1
        else
          ownhalls((24 + hallcnt)) = 0
        end if
      end if
      call scantrainqueue(id)
      if (probedone = 0) then
        if (probeissuetick >= 0) then
          if (trainingcount(id) > 0) then
            tx = (nowtick - probeissuetick)
            if (tx < 4) then
              tx = 4
            end if
            if (tx > 14) then
              tx = 14
            end if
            estdelay = tx
            probedone = 1
          end if
        end if
      end if
      j = 0
      flag = 0
      bestidx = (-1)
      while ((j < basecnt) and (flag = 0))
        if (bases((j * 16)) = id) then
          bestidx = j
          flag = 1
        end if
        j = (j + 1)
      wend
      if (flag = 0) then
        if (basecnt < 12) then
          bestidx = basecnt
          basecnt = (basecnt + 1)
        end if
      end if
      if (bestidx >= 0) then
        key = (bestidx * 16)
        if (flag = 0) then
          bases(key) = id
          bases((key + 9)) = 0
          bases((key + 10)) = 0
          bases((key + 15)) = 0
        end if
        bases((key + 1)) = ((ux * 256) + uy)
        tx = 20
        if (distance(ux, uy, starthx, starthy) <= 12) then
          tx = 32
        else
          if (nataidx >= 0) then
            if (distance(ux, uy, nathx, nathy) <= 14) then
              tx = 22
            end if
          end if
        end if
        bases((key + 2)) = tx
        tx = obsmaxhp(i)
        if (tx > 0) then
          bases((key + 3)) = ((obshp(i) * 100) \ tx)
        else
          bases((key + 3)) = 100
        end if
        bases((key + 4)) = 0
        bases((key + 5)) = 0
        bases((key + 6)) = 0
        bases((key + 7)) = 0
        bases((key + 8)) = 0
        bases((key + 11)) = 0
        bases((key + 12)) = 0
        bases((key + 13)) = 0
        bases((key + 14)) = 0
      end if
      hallcnt = (hallcnt + 1)
    end if
  end if
  if (osub = 1) then
    farmcnt = (farmcnt + 1)
  end if
  if (osub = 2) then
    if (raxcnt < 16) then
      ownbarracks(raxcnt) = id
      if (k = 0) then
        ownbarracks((16 + raxcnt)) = 2
        raxdonecnt = (raxdonecnt + 1)
      else
        if ((obshp(i) * 100) >= (obsmaxhp(i) * 88)) then
          ownbarracks((16 + raxcnt)) = 1
        else
          ownbarracks((16 + raxcnt)) = 0
        end if
      end if
      call scantrainqueue(id)
      raxcnt = (raxcnt + 1)
    end if
  end if
  if (osub = 3) then
    if ((millid = 0) or (k = 0)) then
      millid = id
      if (k = 0) then
        milldone = 1
        millalmost = 1
      else
        if ((obshp(i) * 100) >= (obsmaxhp(i) * 88)) then
          millalmost = 1
        end if
      end if
    end if
    call scanresearchqueue(id)
  end if
  if (osub = 4) then
    tx = towerupgradetarget(id)
    if (unarmedtwr = 0) then
      if (towerupgrade(id) = 0) then
        if (tx = 0) then
          if ((k = 0) or ((obshp(i) * 100) >= (obsmaxhp(i) * 85))) then
            unarmedtwr = id
          end if
        end if
      end if
    end if
    if (towerupgradedeferred(id) <> 0) then
      if (tx <> 0) then
        obsunpaidgold = (obsunpaidgold + towerupgradegold(tx))
        obsunpaidwood = (obsunpaidwood + towerupgradewood(tx))
      end if
    end if
    twrcnt = (twrcnt + 1)
  end if
  if (osub = 5) then
    if ((stablesid = 0) or (k = 0)) then
      stablesid = id
      if (k = 0) then
        stablesdone = 1
        stablesalmost = 1
      else
        if ((obshp(i) * 100) >= (obsmaxhp(i) * 88)) then
          stablesalmost = 1
        end if
      end if
    end if
    call scanresearchqueue(id)
  end if
  if (osub = 6) then
    if ((churchid = 0) or (k = 0)) then
      churchid = id
      if (k = 0) then
        churchdone = 1
        churchalmost = 1
      else
        if ((obshp(i) * 100) >= (obsmaxhp(i) * 88)) then
          churchalmost = 1
        end if
      end if
    end if
    call scantrainqueue(id)
    call scanresearchqueue(id)
  end if
  if (osub = 7) then
    if ((smithid = 0) or (k = 0)) then
      smithid = id
      if (k = 0) then
        smithdone = 1
        smithalmost = 1
      else
        if ((obshp(i) * 100) >= (obsmaxhp(i) * 88)) then
          smithalmost = 1
        end if
      end if
    end if
    call scanresearchqueue(id)
  end if
  i = (i + 1)
wend
i = 0
while (i < basecnt)
  key = (i * 16)
  if (bases((key + 3)) < 0) then
    basecnt = (basecnt - 1)
    if (i < basecnt) then
      tx = (basecnt * 16)
      j = 0
      while (j < 16)
        bases((key + j)) = bases((tx + j))
        j = (j + 1)
      wend
    end if
    bases((basecnt * 16)) = 0
  else
    i = (i + 1)
  end if
wend
i = aux1
while (i < aux2)
  osub = obssub(i)
  id = obsid(i)
  ux = obsx(i)
  uy = obsy(i)
  key = (id mod 512)
  if (cmdid(key) <> id) then
    cmdid(key) = id
    cmdready(key) = 0
    ordtag(key) = 0
    unitrole(key) = 0
    unitrole((512 + key)) = 0
  end if
  if (osub = 0) then
    peoncnt = (peoncnt + 1)
    if (i < peonmini) then
      peonmini = i
    end if
    if (i > peonmaxi) then
      peonmaxi = i
    end if
    if (obsidle(i) <> 0) then
      idlepeoncnt = (idlepeoncnt + 1)
    end if
    k = obsmineassignment(i)
    if (k <> 0) then
      minercnt = (minercnt + 1)
      tx = (k mod 64)
      if (minehid(tx) = k) then
        j = minehidx(tx)
        if (j >= 0) then
          if (j < minecnt) then
            mineminers(j) = (mineminers(j) + 1)
          end if
        end if
      else
        j = 0
        flag = 0
        while ((j < minecnt) and (flag = 0))
          if (mineid(j) = k) then
            mineminers(j) = (mineminers(j) + 1)
            minehid(tx) = k
            minehidx(tx) = j
            flag = 1
          end if
          j = (j + 1)
        wend
      end if
    else
      tx = obsstate(i)
      if (tx <> 12) then
        if (tx <> 13) then
          if (obsidle(i) = 0) then
            lumbercnt = (lumbercnt + 1)
          end if
        end if
      end if
    end if
    tx = plannedbuildkind(id)
    cnt = 0
    if ((obsstate(i) = 12) or (tx >= 0)) then
      cnt = buildqueuecount(id)
    end if
    if (cnt > 0) then
      j = 0
      while (j < cnt)
        tx = buildqueuekind(id, j)
        ty = buildqueuepaid(id, j)
        busysites = (busysites + 1)
        if (tx = 0) then
          planhallcnt = (planhallcnt + 1)
          foodcoming = (foodcoming + 10)
        end if
        if (tx = 1) then
          planfarmcnt = (planfarmcnt + 1)
          foodcoming = (foodcoming + 4)
        end if
        if (tx = 2) then
          planraxcnt = (planraxcnt + 1)
        end if
        if (tx = 3) then
          planmill = 1
        end if
        if (tx = 4) then
          plantwrcnt = (plantwrcnt + 1)
        end if
        if (tx = 5) then
          planstables = 1
        end if
        if (tx = 6) then
          planchurch = 1
        end if
        if (tx = 7) then
          plansmith = 1
        end if
        if (ty = 0) then
          obsunpaidgold = (obsunpaidgold + buildcostgold(tx))
          obsunpaidwood = (obsunpaidwood + buildcostwood(tx))
        else
          macropaidbldg = (macropaidbldg + buildcostgold(tx))
          macropaidbldw = (macropaidbldw + buildcostwood(tx))
        end if
        if (pendbldkind = tx) then
          pendbldkind = (-1)
        end if
        j = (j + 1)
      wend
    else
      tx = plannedbuildkind(id)
      if (obsstate(i) = 12) then
        if (tx >= 0) then
          busysites = (busysites + 1)
          if (tx = 0) then
            planhallcnt = (planhallcnt + 1)
            foodcoming = (foodcoming + 10)
          end if
          if (tx = 1) then
            planfarmcnt = (planfarmcnt + 1)
            foodcoming = (foodcoming + 4)
          end if
          if (tx = 2) then
            planraxcnt = (planraxcnt + 1)
          end if
          if (tx = 3) then
            planmill = 1
          end if
          if (tx = 4) then
            plantwrcnt = (plantwrcnt + 1)
          end if
          if (tx = 5) then
            planstables = 1
          end if
          if (tx = 6) then
            planchurch = 1
          end if
          if (tx = 7) then
            plansmith = 1
          end if
          macropaidbldg = (macropaidbldg + buildcostgold(tx))
          macropaidbldw = (macropaidbldw + buildcostwood(tx))
          if (pendbldkind = tx) then
            pendbldkind = (-1)
          end if
        end if
      end if
    end if
  else
    armycnt = (armycnt + 1)
    if (osub = 1) then
      soldcnt = (soldcnt + 1)
    end if
    if (osub = 2) then
      archcnt = (archcnt + 1)
    end if
    if (osub = 4) then
      knightcnt = (knightcnt + 1)
    end if
    if (osub = 5) then
      catcnt = (catcnt + 1)
      if (atkx > 0) then
        dist = distance(ux, uy, atkx, atky)
        if (dist < leadcatbest) then
          leadcatbest = dist
          leadcatx = ux
          leadcaty = uy
        end if
      end if
      j = 0
      flag = 0
      bestidx = (-1)
      while ((j < 12) and (flag = 0))
        if (catid(j) = id) then
          catobs(j) = i
          flag = 1
        else
          if (catid(j) = 0) then
            if (bestidx < 0) then
              bestidx = j
            end if
          end if
        end if
        j = (j + 1)
      wend
      if (flag = 0) then
        if (bestidx >= 0) then
          catid(bestidx) = id
          catobs(bestidx) = i
          cattgt(bestidx) = 0
          catfired(bestidx) = 0
          catphase(bestidx) = 0
          cataimxy(bestidx) = 0
          catimpact(bestidx) = 0
        end if
      end if
    end if
    if (osub = 6) then
      clericcnt = (clericcnt + 1)
      if (clcnt < 12) then
        clerics(clcnt) = id
        clerics((12 + clcnt)) = ((ux * 256) + uy)
        clerics((24 + clcnt)) = mana(id)
        clcnt = (clcnt + 1)
      end if
    end if
    if (osub = 8) then
      skelcnt = (skelcnt + 1)
    end if
    k = unitrole(key)
    tx = 2
    if (osub = 4) then
      tx = 3
    end if
    if (osub = 5) then
      tx = 4
    end if
    if ((osub = 6) or (osub = 8)) then
      tx = 1
    end if
    if (k = 1) then
      homeguardcnt = (homeguardcnt + 1)
      homeguardstr = (homeguardstr + tx)
      bestid = unitrole((512 + key))
      if (bestid <> 0) then
        j = 0
        flag = 0
        while ((j < basecnt) and (flag = 0))
          if (bases((j * 16)) = bestid) then
            bases(((j * 16) + 7)) = (bases(((j * 16) + 7)) + tx)
            flag = 1
          end if
          j = (j + 1)
        wend
        if (flag = 0) then
          unitrole(key) = 0
          unitrole((512 + key)) = 0
          k = 0
        end if
      end if
    end if
    if (k = 3) then
      raidercnt = (raidercnt + 1)
    end if
    if (k = 5) then
      earlyraidcnt = (earlyraidcnt + 1)
    end if
    if (osub <> 6) then
      if ((obshp(i) * 100) >= (obsmaxhp(i) * 35)) then
        best = 999
        bestidx = (-1)
        j = 0
        while (j < basecnt)
          ty = bases(((j * 16) + 1))
          costg = (ux - (ty \ 256))
          if (costg < 0) then
            costg = (0 - costg)
          end if
          costw = (uy - (ty mod 256))
          if (costw < 0) then
            costw = (0 - costw)
          end if
          dist = costg
          if (costw > dist) then
            dist = costw
          end if
          if (dist <= bases(((j * 16) + 2))) then
            if (dist < best) then
              best = dist
              bestidx = j
            end if
          end if
          j = (j + 1)
        wend
        if (bestidx >= 0) then
          bases(((bestidx * 16) + 6)) = (bases(((bestidx * 16) + 6)) + tx)
        end if
      end if
    end if
    if (osub <> 6) then
      if (osub <> 5) then
        if (id <> scoutid) then
          if (k <> 3) then
            if (k <> 5) then
              if (k <> 1) then
                if (k <> 2) then
                  if ((obshp(i) * 100) >= (obsmaxhp(i) * 35)) then
                    assaultcnt = (assaultcnt + 1)
                    if ((opphase = 1) or (opphase = 2)) then
                      if (distance(ux, uy, oprvx, oprvy) <= 14) then
                        rvreadycnt = (rvreadycnt + 1)
                      end if
                    end if
                  end if
                  if ((armycnt < 12) or (distance(ux, uy, starthx, starthy) > 14)) then
                    armysumx = (armysumx + ux)
                    armysumy = (armysumy + uy)
                    armyfrontn = (armyfrontn + 1)
                    if (prevleadx > 0) then
                      if (distance(ux, uy, prevleadx, prevleady) <= 18) then
                        formsumx = (formsumx + ux)
                        formsumy = (formsumy + uy)
                        formn = (formn + 1)
                      end if
                    end if
                    if (atkx > 0) then
                      dist = distance(ux, uy, atkx, atky)
                      if (dist < leadbest) then
                        leadbest = dist
                        leadx = ux
                        leady = uy
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  i = (i + 1)
wend
if (macromode = 0) then
  spendgold = (spendgold - obsunpaidgold)
  if (spendgold < 0) then
    spendgold = 0
  end if
  spendwood = (spendwood - obsunpaidwood)
  if (spendwood < 0) then
    spendwood = 0
  end if
end if
if (macromode <> 0) then
  tx = ((peoncnt + macropaidpeons) - 5)
  if (tx < 0) then
    tx = 0
  end if
  ty = 0
  if (millid <> 0) then
    ty = 1
  end if
  aux1 = (hallcnt - 1)
  if (aux1 < 0) then
    aux1 = 0
  end if
  estgoldgath = ((((((gold + (tx * unitcostgold(0))) + (aux1 * buildcostgold(0))) + (farmcnt * buildcostgold(1))) + (ty * buildcostgold(3))) + (raxcnt * buildcostgold(2))) - 1000)
  estwoodgath = (((((wood + (aux1 * buildcostwood(0))) + (farmcnt * buildcostwood(1))) + (ty * buildcostwood(3))) + (raxcnt * buildcostwood(2))) - 400)
  if (estgoldgath < 0) then
    estgoldgath = 0
  end if
  if (estwoodgath < 0) then
    estwoodgath = 0
  end if
end if
j = 0
while (j < 12)
  if (catid(j) <> 0) then
    if (catobs(j) < 0) then
      catid(j) = 0
      cattgt(j) = 0
      catfired(j) = 0
      catphase(j) = 0
      cataimxy(j) = 0
      catimpact(j) = 0
    else
      catlistcnt = (catlistcnt + 1)
    end if
  end if
  j = (j + 1)
wend
i = aux2
while (i < aux3)
  kind = obskind(i)
  if (kind = 3) then
    id = obsid(i)
    ux = obsx(i)
    uy = obsy(i)
    k = obsresource(i)
    call recordmine(id, ux, uy, k)
    if (nowtick <= 24) then
      if (k >= 40000) then
        if (((sidedir = 1) and (ux > (mapdim \ 2))) or ((sidedir = (-1)) and (ux < (mapdim \ 2)))) then
          tx = 1
          if (uy < 66) then
            tx = 0
          end if
          if (uy > 112) then
            tx = 2
          end if
          j = (enemyoffset + tx)
          if (sidedir = 1) then
            enhx(j) = (ux + 8)
          else
            enhx(j) = (ux - 9)
          end if
          enhy(j) = uy
        end if
      end if
    end if
  end if
  if ((kind = 1) or (kind = 2)) then
    owner = obsowner(i)
    if (owner >= 0) then
      if (owner < 8) then
        if (owner <> selfseat) then
          k = relation(owner)
          if (k = 3) then
            osub = obssub(i)
            if (kind = 1) then
              if (osub = 0) then
                ux = obsx(i)
                uy = obsy(i)
                j = 0
                while (j < allycnt)
                  if (allies(j) = owner) then
                    ty = (allies((4 + j)) mod 256)
                    if (distance(ux, uy, starthx, ty) < 24) then
                      allies((4 + j)) = ((ux * 256) + uy)
                    end if
                  end if
                  j = (j + 1)
                wend
              end if
            end if
            if (kind = 2) then
              if (osub <> 0) then
                if (osub <> 6) then
                  if (osub <> 5) then
                    ux = obsx(i)
                    uy = obsy(i)
                    if ((opphase = 1) or (opphase = 2)) then
                      if (distance(ux, uy, oprvx, oprvy) <= 16) then
                        allyrvcnt = (allyrvcnt + 1)
                      end if
                    end if
                    if (seatrole = 1) then
                      if (((i + nowtick) mod 2) = 0) then
                        flag = 0
                        if (atkx > 0) then
                          if (distance(ux, uy, atkx, atky) <= 64) then
                            flag = 1
                          end if
                        end if
                        if (flag = 0) then
                          if (distance(ux, uy, starthx, starthy) > 22) then
                            if (((uy - starthy) >= (-26)) and ((uy - starthy) <= 26)) then
                              flag = 1
                            end if
                          end if
                        end if
                        if (flag <> 0) then
                          allysumx = (allysumx + ux)
                          allysumy = (allysumy + uy)
                          allyfrontcnt = (allyfrontcnt + 1)
                          if (prevleadx > 0) then
                            if (distance(ux, uy, prevleadx, prevleady) <= 18) then
                              formsumx = (formsumx + ux)
                              formsumy = (formsumy + uy)
                              formn = (formn + 1)
                            end if
                          end if
                          if (atkx > 0) then
                            dist = distance(ux, uy, atkx, atky)
                            if (dist < leadbest) then
                              leadbest = dist
                              leadx = ux
                              leady = uy
                            end if
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
              end if
            end if
            if (kind = 2) then
              if (osub = 6) then
                if (clcnt < 12) then
                  clerics(clcnt) = obsid(i)
                  clerics((12 + clcnt)) = ((obsx(i) * 256) + obsy(i))
                  clerics((24 + clcnt)) = 80
                  clcnt = (clcnt + 1)
                end if
              end if
            end if
          end if
          if (k = 2) then
            id = obsid(i)
            osub = obssub(i)
            ux = obsx(i)
            uy = obsy(i)
            if (kind = 1) then
              best = 999
              bestidx = (-1)
              j = 0
              while (j < basecnt)
                ty = bases(((j * 16) + 1))
                costg = (ux - (ty \ 256))
                if (costg < 0) then
                  costg = (0 - costg)
                end if
                costw = (uy - (ty mod 256))
                if (costw < 0) then
                  costw = (0 - costw)
                end if
                dist = costg
                if (costw > dist) then
                  dist = costw
                end if
                if (dist <= 34) then
                  if (dist < best) then
                    best = dist
                    bestidx = j
                  end if
                end if
                j = (j + 1)
              wend
              if (bestidx >= 0) then
                if (bases(((bestidx * 16) + 13)) = 0) then
                  bases(((bestidx * 16) + 13)) = id
                  bases(((bestidx * 16) + 14)) = ((ux * 256) + uy)
                end if
              end if
              if (osub = 0) then
                call recordenemyhall(id, owner, ux, uy)
                enhx(owner) = ux
                enhy(owner) = uy
                encleared(owner) = 0
                enseen(owner) = nowtick
                if (((visenhallid = 0) or (owner = focusenemy)) or (owner = (enemyoffset + seatrole))) then
                  visenhallid = id
                  visenhallx = ux
                  visenhally = uy
                end if
              else
                if (osub <> 1) then
                  if (distance(ux, uy, enhx(owner), enhy(owner)) <= 16) then
                    enseen(owner) = nowtick
                  end if
                end if
              end if
              if (osub = 4) then
                entwrcnt = (entwrcnt + 1)
                if ((entwrid = 0) or (owner = focusenemy)) then
                  entwrid = id
                  entwrx = ux
                  entwry = uy
                end if
                if (((sidedir = 1) and (ux >= ((mapdim \ 2) - 16))) or ((sidedir = (-1)) and (ux <= ((mapdim \ 2) + 16)))) then
                  if (uy < 68) then
                    lp0 = (lp0 + 10)
                  else
                    if (uy > 112) then
                      lp2 = (lp2 + 10)
                    else
                      lp1 = (lp1 + 10)
                    end if
                  end if
                end if
              end if
              if (((visenbldid = 0) or (owner = focusenemy)) or (owner = (enemyoffset + seatrole))) then
                visenbldid = id
                visenbldx = ux
                visenbldy = uy
              end if
            end if
            if (kind = 2) then
              if (osub <> 0) then
                if (((sidedir = 1) and (ux <= (mapdim \ 2))) or ((sidedir = (-1)) and (ux >= (mapdim \ 2)))) then
                  encrosseduntil = (nowtick + 360)
                end if
                if (((sidedir = 1) and (ux >= ((mapdim \ 2) - 16))) or ((sidedir = (-1)) and (ux <= ((mapdim \ 2) + 16)))) then
                  tx = 2
                  if (osub = 4) then
                    tx = 3
                  end if
                  if (osub = 5) then
                    tx = 6
                  end if
                  if (osub = 6) then
                    tx = 3
                  end if
                  if (osub = 3) then
                    tx = 4
                  end if
                  if (uy < 68) then
                    lp0 = (lp0 + tx)
                  else
                    if (uy > 112) then
                      lp2 = (lp2 + tx)
                    else
                      lp1 = (lp1 + tx)
                    end if
                  end if
                end if
              end if
              if (osub = 2) then
                enarchcnt = (enarchcnt + 1)
              end if
              if (osub = 5) then
                if (ecatcnt < 12) then
                  enemycats(ecatcnt) = id
                  enemycats((12 + ecatcnt)) = ((ux * 256) + uy)
                  ecatcnt = (ecatcnt + 1)
                end if
              end if
              if (osub = 6) then
                if (eclcnt < 12) then
                  enemyclerics(eclcnt) = id
                  enemyclerics((12 + eclcnt)) = ((ux * 256) + uy)
                  enemyclerics((24 + eclcnt)) = obshp(i)
                  eclcnt = (eclcnt + 1)
                else
                  if (formx > 0) then
                    if (distance(ux, uy, formx, formy) <= 22) then
                      j = 0
                      best = 0
                      bestidx = (-1)
                      while (j < 12)
                        tx = distance((enemyclerics((12 + j)) \ 256), (enemyclerics((12 + j)) mod 256), formx, formy)
                        if (tx > best) then
                          best = tx
                          bestidx = j
                        end if
                        j = (j + 1)
                      wend
                      if (bestidx >= 0) then
                        if (distance(ux, uy, formx, formy) < best) then
                          enemyclerics(bestidx) = id
                          enemyclerics((12 + bestidx)) = ((ux * 256) + uy)
                          enemyclerics((24 + bestidx)) = obshp(i)
                        end if
                      end if
                    end if
                  end if
                end if
              end if
              if (osub = 0) then
                if (eraidcnt < 16) then
                  raidtargets(eraidcnt) = id
                  raidtargets((16 + eraidcnt)) = ((ux * 256) + uy)
                  eraidcnt = (eraidcnt + 1)
                end if
              end if
              if (osub = 1) then
                if (esoldcnt < 20) then
                  esoldxy(esoldcnt) = ((ux * 256) + uy)
                  esoldcnt = (esoldcnt + 1)
                else
                  if (formx > 0) then
                    if (distance(ux, uy, formx, formy) <= 14) then
                      esoldxy((id mod 20)) = ((ux * 256) + uy)
                    end if
                  end if
                end if
              end if
              best = 999
              bestidx = (-1)
              j = 0
              while (j < basecnt)
                ty = bases(((j * 16) + 1))
                costg = (ux - (ty \ 256))
                if (costg < 0) then
                  costg = (0 - costg)
                end if
                costw = (uy - (ty mod 256))
                if (costw < 0) then
                  costw = (0 - costw)
                end if
                dist = costg
                if (costw > dist) then
                  dist = costw
                end if
                if (dist <= bases(((j * 16) + 2))) then
                  if (dist < best) then
                    best = dist
                    bestidx = j
                  end if
                end if
                j = (j + 1)
              wend
              if (bestidx >= 0) then
                key = (bestidx * 16)
                bases((key + 5)) = (bases((key + 5)) + 1)
                tx = 2
                if ((osub = 0) or (osub = 6)) then
                  tx = 1
                end if
                if (osub = 3) then
                  tx = 4
                end if
                if (osub = 4) then
                  tx = 3
                end if
                if (osub = 5) then
                  tx = 6
                end if
                bases((key + 4)) = (bases((key + 4)) + tx)
                if (bases((key + 11)) = 0) then
                  bases((key + 11)) = id
                  bases((key + 12)) = ((ux * 256) + uy)
                end if
                if (nowtick < 5000) then
                  if (rushseentick = 0) then
                    rushseentick = nowtick
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (clericcnt >= 2) then
    if (corpcnt < 12) then
      if ((nowtick mod 12) = 3) then
        if (kind <> 1) then
          if (kind <> 2) then
            if (kind <> 3) then
              if (obsraisable(i) <> 0) then
                corpxy(corpcnt) = ((obsx(i) * 256) + obsy(i))
                corpcnt = (corpcnt + 1)
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  i = (i + 1)
wend
worstbaseidx = (-1)
worstbasehall = 0
worstbasedef = (-999)
best = (-999999)
i = 0
while (i < basecnt)
  key = (i * 16)
  if (bases(key) <> 0) then
    tx = bases((key + 4))
    ty = bases((key + 13))
    if ((tx >= 4) or (ty <> 0)) then
      bases((key + 10)) = (nowtick + 240)
      if (tx > bases((key + 9))) then
        bases((key + 9)) = tx
      end if
      if (ty <> 0) then
        if (bases((key + 9)) < 8) then
          bases((key + 9)) = 8
        end if
      end if
    else
      if (nowtick > bases((key + 10))) then
        bases((key + 9)) = 0
      end if
    end if
    if (((tx > 0) or (ty <> 0)) or (nowtick <= bases((key + 10)))) then
      aux1 = tx
      if (bases((key + 9)) > aux1) then
        aux1 = bases((key + 9))
      end if
      aux2 = ((((aux1 * 5) + 3) \ 4) + 2)
      if (aux2 < 4) then
        aux2 = 4
      end if
      bases((key + 8)) = aux2
    else
      if ((((bases((key + 2)) = 32) and (armycnt >= 10)) and (sweepmode = 0)) and ((enlivecnt > 1) or (nowtick < 16000))) then
        bases((key + 8)) = 4
      else
        bases((key + 8)) = 0
      end if
    end if
    aux1 = bases((key + 6))
    if ((((bases((key + 3)) < 45) or (ty <> 0)) or (tx >= 16)) or ((tx >= 6) and (aux1 < tx))) then
      bases((key + 15)) = 1
    else
      if (tx = 0) then
        if (nowtick > (bases((key + 10)) - 144)) then
          bases((key + 15)) = 0
        end if
      end if
    end if
    aux2 = (bases((key + 8)) - aux1)
    aux3 = ((aux2 * 10) + (tx * 4))
    if (bases((key + 15)) <> 0) then
      aux3 = (aux3 + 1000)
    end if
    if (ty <> 0) then
      aux3 = (aux3 + 500)
    end if
    if (bases((key + 3)) < 60) then
      aux3 = (aux3 + 300)
    end if
    if ((((tx > 0) or (ty <> 0)) or (bases((key + 8)) > 0)) or (bases((key + 15)) <> 0)) then
      if (aux3 > best) then
        best = aux3
        worstbaseidx = i
        worstbasehall = bases(key)
        worstbasedef = aux2
      end if
    end if
  end if
  i = (i + 1)
wend
if (worstbaseidx >= 0) then
  key = (worstbaseidx * 16)
  homeenstr = bases((key + 4))
  homeencnt = bases((key + 5))
  homedefstr = bases((key + 6))
  defneedstr = bases((key + 8))
  homeenpeak = bases((key + 9))
  homethreatuntil = bases((key + 10))
  homeenid = bases((key + 11))
  homeenx = (bases((key + 12)) \ 256)
  homeeny = (bases((key + 12)) mod 256)
  proxyid = bases((key + 13))
  proxyx = (bases((key + 14)) \ 256)
  proxyy = (bases((key + 14)) mod 256)
  homeemerg = bases((key + 15))
else
  homeemerg = 0
  defneedstr = 0
  homeenpeak = 0
end if
if (macromode = 0) then
  if (raxdonecnt >= 1) then
    if ((((homeenstr >= 4) or (proxyid <> 0)) or (homeemerg <> 0)) or ((nowtick <= homethreatuntil) and (homedefstr < defneedstr))) then
      defgold = (raxdonecnt * 600)
      if (defgold > 1200) then
        defgold = 1200
      end if
      if (milldone <> 0) then
        defwood = 100
      end if
      deffood = 2
    else
      if (nowtick < 5800) then
        if (armycnt < 8) then
          defgold = 500
          if (milldone <> 0) then
            defwood = 50
          end if
          deffood = 1
        end if
      end if
    end if
  end if
end if
if (enarchcnt >= 8) then
  enarchseen = 1
end if
if (lp0 > 0) then
  lanestate(0) = lp0
  lanestate(3) = nowtick
else
  if ((nowtick - lanestate(3)) > 360) then
    if (lanestate(0) > 0) then
      lanestate(0) = (lanestate(0) \ 2)
      lanestate(3) = (nowtick - 180)
    end if
  end if
end if
if (lp1 > 0) then
  lanestate(1) = lp1
  lanestate(4) = nowtick
else
  if ((nowtick - lanestate(4)) > 360) then
    if (lanestate(1) > 0) then
      lanestate(1) = (lanestate(1) \ 2)
      lanestate(4) = (nowtick - 180)
    end if
  end if
end if
if (lp2 > 0) then
  lanestate(2) = lp2
  lanestate(5) = nowtick
else
  if ((nowtick - lanestate(5)) > 360) then
    if (lanestate(2) > 0) then
      lanestate(2) = (lanestate(2) \ 2)
      lanestate(5) = (nowtick - 180)
    end if
  end if
end if
if (armyfrontn > 0) then
  armycx = (armysumx \ armyfrontn)
  armycy = (armysumy \ armyfrontn)
else
  armycx = stagex
  armycy = stagey
end if
if (allyfrontcnt > 0) then
  allyfrontx = (allysumx \ allyfrontcnt)
  allyfronty = (allysumy \ allyfrontcnt)
else
  allyfrontx = armycx
  allyfronty = armycy
end if
if (leadx = 0) then
  leadx = armycx
  leady = armycy
end if
if (formn >= 3) then
  formx = (formsumx \ formn)
  formy = (formsumy \ formn)
else
  if ((seatrole = 1) and (allyfrontcnt >= 6)) then
    formx = ((leadx + allyfrontx) \ 2)
    formy = ((leady + allyfronty) \ 2)
  else
    formx = ((armycx + leadx) \ 2)
    formy = ((armycy + leady) \ 2)
  end if
end if
totalminecap = 0
i = 0
while (i < minecnt)
  tx = minex(i)
  ty = miney(i)
  k = minevisit((48 + i))
  if ((nowtick - minevisit(i)) > 900) then
    if ((((k and 6) = 6) or ((k and 10) = 10)) or ((k and 12) = 12)) then
      minevisit((48 + i)) = 0
      k = 0
    end if
  end if
  if ((sweepmode <> 0) or ((nowtick mod 4) = 2)) then
    if (tilevisible(tx, ty) <> 0) then
      k = (k or 1)
      aux1 = (tx - (6 * sidedir))
      if (aux1 < 2) then
        aux1 = 2
      end if
      if (aux1 > (mapdim - 3)) then
        aux1 = (mapdim - 3)
      end if
      if (tilevisible(aux1, ty) <> 0) then
        k = (k or 2)
      end if
      aux2 = (tx + (6 * sidedir))
      if (aux2 < 2) then
        aux2 = 2
      end if
      if (aux2 > (mapdim - 3)) then
        aux2 = (mapdim - 3)
      end if
      if (tilevisible(aux2, ty) <> 0) then
        k = (k or 4)
      end if
      aux3 = (ty + 6)
      if (aux3 > (mapdim - 3)) then
        aux3 = (ty - 6)
      end if
      if (tilevisible(tx, aux3) <> 0) then
        k = (k or 8)
      end if
      minevisit((48 + i)) = k
      cnt = 0
      if ((k and 2) <> 0) then
        cnt = (cnt + 1)
      end if
      if ((k and 4) <> 0) then
        cnt = (cnt + 1)
      end if
      if ((k and 8) <> 0) then
        cnt = (cnt + 1)
      end if
      if (cnt >= 2) then
        minevisit(i) = nowtick
      end if
    end if
  end if
  mineok(i) = 0
  if (minegold(i) > 0) then
    k = 0
    flag = 0
    while ((k < hallcnt) and (flag = 0))
      if (ownhalls((24 + k)) >= 2) then
        if (distance(minex(i), miney(i), (ownhalls((12 + k)) \ 256), (ownhalls((12 + k)) mod 256)) <= 20) then
          mineok(i) = 1
          totalminecap = (totalminecap + 6)
          flag = 1
        end if
      end if
      k = (k + 1)
    wend
  end if
  i = (i + 1)
wend
if (minesclassified = 0) then
  if (minecnt >= 3) then
    minesclassified = 1
    best = 999999
    bestidx = (-1)
    i = 0
    while (i < minecnt)
      dist = distance(minex(i), miney(i), starthx, starthy)
      if (dist < best) then
        best = dist
        bestidx = i
      end if
      i = (i + 1)
    wend
    mainmineidx = bestidx
    best = 999999
    bestid = (-1)
    bestidx = (-1)
    i = 0
    while (i < minecnt)
      ty = (miney(i) - starthy)
      if (ty < 0) then
        ty = (0 - ty)
      end if
      if (i <> mainmineidx) then
        if (ty <= 24) then
          j = (i + 1)
          while (j < minecnt)
            tx = (miney(j) - starthy)
            if (tx < 0) then
              tx = (0 - tx)
            end if
            if (j <> mainmineidx) then
              if (tx <= 24) then
                k = distance(minex(i), miney(i), minex(j), miney(j))
                if (k <= 16) then
                  dist = (distance(minex(i), miney(i), starthx, starthy) + distance(minex(j), miney(j), starthx, starthy))
                  if (dist < best) then
                    best = dist
                    bestid = i
                    bestidx = j
                  end if
                end if
              end if
            end if
            j = (j + 1)
          wend
        end if
      end if
      i = (i + 1)
    wend
    nataidx = bestid
    natbidx = bestidx
    if ((nataidx >= 0) and (natbidx >= 0)) then
      nathx = ((minex(nataidx) + minex(natbidx)) \ 2)
      nathy = ((miney(nataidx) + miney(natbidx)) \ 2)
    end if
    best = 999999
    bestid = (-1)
    bestidx = (-1)
    i = 0
    while (i < minecnt)
      ty = (miney(i) - starthy)
      if (ty < 0) then
        ty = (0 - ty)
      end if
      if (i <> mainmineidx) then
        if (i <> nataidx) then
          if (i <> natbidx) then
            if (ty <= 24) then
              j = (i + 1)
              while (j < minecnt)
                tx = (miney(j) - starthy)
                if (tx < 0) then
                  tx = (0 - tx)
                end if
                if (j <> mainmineidx) then
                  if (j <> nataidx) then
                    if (j <> natbidx) then
                      if (tx <= 24) then
                        k = distance(minex(i), miney(i), minex(j), miney(j))
                        if (k <= 16) then
                          dist = (distance(minex(i), miney(i), starthx, starthy) + distance(minex(j), miney(j), starthx, starthy))
                          if (dist < best) then
                            best = dist
                            bestid = i
                            bestidx = j
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
                j = (j + 1)
              wend
            end if
          end if
        end if
      end if
      i = (i + 1)
    wend
    outaidx = bestid
    outbidx = bestidx
    if ((outaidx >= 0) and (outbidx >= 0)) then
      outhx = ((minex(outaidx) + minex(outbidx)) \ 2)
      outhy = ((miney(outaidx) + miney(outbidx)) \ 2)
    end if
  end if
end if
hasnathall = 0
nathalldone = 0
hasouthall = 0
outhalldone = 0
i = 0
while (i < hallcnt)
  if (nataidx >= 0) then
    if (distance((ownhalls((12 + i)) \ 256), (ownhalls((12 + i)) mod 256), nathx, nathy) <= 14) then
      hasnathall = 1
      if (ownhalls((24 + i)) >= 2) then
        nathalldone = 1
      end if
    end if
  end if
  if (outaidx >= 0) then
    if (distance((ownhalls((12 + i)) \ 256), (ownhalls((12 + i)) mod 256), outhx, outhy) <= 14) then
      hasouthall = 1
      if (ownhalls((24 + i)) >= 2) then
        outhalldone = 1
      end if
    end if
  end if
  i = (i + 1)
wend
if (macromode = 0) then
  if (nowtick >= nextallytgttick) then
    nextallytgttick = (nowtick + 24)
    allytgtid = alliedcombattarget(starthx, starthy)
    allytgtx = 0
    allytgty = 0
    if (allytgtid <> 0) then
      k = obsindexof(allytgtid)
      flag = 0
      if (k >= 0) then
        if (relation(obsowner(k)) = 2) then
          allytgtx = obsx(k)
          allytgty = obsy(k)
          flag = 1
        end if
      end if
      if (flag = 0) then
        allytgtid = 0
      end if
    end if
  end if
end if
if (macromode = 0) then
  if (ehcnt = 0) then
    if (nowtick >= 24) then
      k = 0
      while (k < 3)
        j = (enemyoffset + k)
        if (enlive(j) <> 0) then
          if (ehcnt < 24) then
            enemyhalls(ehcnt) = (0 - (j + 1))
            enemyhalls((24 + ehcnt)) = j
            enemyhalls((48 + ehcnt)) = ((enhx(j) * 256) + enhy(j))
            enemyhalls((72 + ehcnt)) = 0
            enemyhalls((96 + ehcnt)) = 1
            ehcnt = (ehcnt + 1)
          end if
        end if
        k = (k + 1)
      wend
    end if
  end if
end if
if (macromode = 0) then
  i = 0
  while (i < ehcnt)
    if (enemyhalls((96 + i)) <> 0) then
      owner = enemyhalls((24 + i))
      flag = 0
      if ((owner < 0) or (owner >= 8)) then
        flag = 1
      else
        if (enlive(owner) = 0) then
          flag = 1
        end if
      end if
      if (flag <> 0) then
        enemyhalls((96 + i)) = 0
      else
        tx = (enemyhalls((48 + i)) \ 256)
        ty = (enemyhalls((48 + i)) mod 256)
        if (tilevisible(tx, ty) <> 0) then
          if (tilevisible((tx + 3), ty) <> 0) then
            if (tilevisible(tx, (ty + 2)) <> 0) then
              if (tilevisible((tx + 3), (ty + 2)) <> 0) then
                if ((nowtick - enemyhalls((72 + i))) > 6) then
                  if (enemyhalls(i) < 0) then
                    enemyhalls((96 + i)) = 0
                  else
                    if (obsindexof(enemyhalls(i)) < 0) then
                      enemyhalls((96 + i)) = 0
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
    i = (i + 1)
  wend
  k = 0
  while (k < 3)
    j = (enemyoffset + k)
    if (enlive(j) <> 0) then
      flag = 0
      i = 0
      while ((i < ehcnt) and (flag = 0))
        if (enemyhalls((96 + i)) <> 0) then
          if (enemyhalls((24 + i)) = j) then
            enhx(j) = (enemyhalls((48 + i)) \ 256)
            enhy(j) = (enemyhalls((48 + i)) mod 256)
            encleared(j) = 0
            flag = 1
          end if
        end if
        i = (i + 1)
      wend
      if (flag = 0) then
        if (encleared(j) = 0) then
          tx = enhx(j)
          ty = enhy(j)
          if (tilevisible(tx, ty) <> 0) then
            if ((nowtick - enseen(j)) > 6) then
              encleared(j) = 1
              if (j = focusenemy) then
                if (opphase = 3) then
                  if ((nowtick < 18000) or (enlivecnt <= 1)) then
                    opphase = 4
                    ophuntuntil = (nowtick + 120)
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
    k = (k + 1)
  wend
end if
if (macromode = 0) then
  cnt = 0
  while ((mailboxcount() > 0) and (cnt < 8))
    mail$ = pullmailbox$()
    mailfrom = mailboxid()
    if (mailfrom >= 0) then
      if (mailfrom < 8) then
        if (relation(mailfrom) = 3) then
          k = (mailfrom mod 3)
          if (mail$ = "H2 HI") then
            if (k = 0) then
              h2a0 = 1
            end if
            if (k = 1) then
              h2a1 = 1
            end if
            if (k = 2) then
              h2a2 = 1
            end if
          end if
          if ((k = 1) or ((nowtick - focusfrommid) > 192)) then
            if (mail$ = "H2 F0") then
              focuslane = 0
              focusenemy = enemyoffset
              focusfrommid = nowtick
              h2a1 = 1
            end if
            if (mail$ = "H2 F1") then
              focuslane = 1
              focusenemy = (enemyoffset + 1)
              focusfrommid = nowtick
              h2a1 = 1
            end if
            if (mail$ = "H2 F2") then
              focuslane = 2
              focusenemy = (enemyoffset + 2)
              focusfrommid = nowtick
              h2a1 = 1
            end if
          end if
          if (mail$ = "H2 R0") then
            opr0 = 1
            h2a0 = 1
          end if
          if (mail$ = "H2 R1") then
            opr1 = 1
            h2a1 = 1
          end if
          if (mail$ = "H2 R2") then
            opr2 = 1
            h2a2 = 1
          end if
          if (mail$ = "H2 GO0") then
            focuslane = 0
            focusenemy = enemyoffset
            opphase = 3
            focusfrommid = nowtick
          end if
          if (mail$ = "H2 GO1") then
            focuslane = 1
            focusenemy = (enemyoffset + 1)
            opphase = 3
            focusfrommid = nowtick
          end if
          if (mail$ = "H2 GO2") then
            focuslane = 2
            focusenemy = (enemyoffset + 2)
            opphase = 3
            focusfrommid = nowtick
          end if
          if (mail$ = "H2 H0") then
            if (helplane <> 0) then
              helpx = 0
              helpy = 0
            end if
            helplane = 0
            helpuntil = (nowtick + 240)
          end if
          if (mail$ = "H2 H1") then
            if (helplane <> 1) then
              helpx = 0
              helpy = 0
            end if
            helplane = 1
            helpuntil = (nowtick + 240)
          end if
          if (mail$ = "H2 H2") then
            if (helplane <> 2) then
              helpx = 0
              helpy = 0
            end if
            helplane = 2
            helpuntil = (nowtick + 240)
          end if
          if (mail$ = "H2 C0") then
            if ((nowtick - enseen(enemyoffset)) > 240) then
              encleared(enemyoffset) = 1
            end if
          end if
          if (mail$ = "H2 C1") then
            if ((nowtick - enseen((enemyoffset + 1))) > 240) then
              encleared((enemyoffset + 1)) = 1
            end if
          end if
          if (mail$ = "H2 C2") then
            if ((nowtick - enseen((enemyoffset + 2))) > 240) then
              encleared((enemyoffset + 2)) = 1
            end if
          end if
          if (mail$ = "H2 ARCH") then
            enarchseen = 1
          end if
        end if
      end if
    end if
    cnt = (cnt + 1)
  wend
  i = 0
  cnt = mappingcount()
  while (i < cnt)
    owner = mappingplayer(i)
    if (owner >= 0) then
      if (owner <> selfseat) then
        if (relation(owner) = 3) then
          aux1 = mappingtick(i)
          if ((nowtick - aux1) <= 120) then
            kind = mappingkind(i)
            if ((kind = 2) or (kind = 3)) then
              helplane = (owner mod 3)
              helpx = mappingx(i)
              helpy = mappingy(i)
              helpuntil = (aux1 + 240)
            end if
          end if
        end if
      end if
    end if
    i = (i + 1)
  wend
  if (nowtick > helpuntil) then
    helplane = (-1)
    helpx = 0
    helpy = 0
  end if
  if (helplane >= 0) then
    if (helpx = 0) then
      j = 0
      while (j < allycnt)
        if ((allies(j) mod 3) = helplane) then
          helpx = (allies((4 + j)) \ 256)
          helpy = (allies((4 + j)) mod 256)
        end if
        j = (j + 1)
      wend
    end if
  end if
  flag = 0
  if ((focusenemy < 0) or (focusenemy >= 8)) then
    flag = 1
  else
    if ((enlive(focusenemy) = 0) or ((encleared(focusenemy) <> 0) and (opphase <> 4))) then
      flag = 1
    end if
  end if
  if (opphase = 4) then
    aux1 = 0
    if (nowtick >= ophuntuntil) then
      aux1 = 1
    end if
    if (focusenemy >= 0) then
      if (focusenemy < 8) then
        if (enlive(focusenemy) = 0) then
          aux1 = 1
        end if
      end if
    end if
    if (aux1 <> 0) then
      opphase = 3
      flag = 1
    end if
  end if
  if (((seatrole = 1) or ((nowtick - focusfrommid) > 192)) or (flag <> 0)) then
    if ((flag <> 0) or (nowtick >= laneevaltick)) then
      laneevaltick = (nowtick + 48)
      bestidx = (-1)
      best = 999999
      aux2 = 999999
      k = 0
      while (k < 3)
        j = (enemyoffset + k)
        if (enlive(j) <> 0) then
          if (encleared(j) = 0) then
            costg = 90
            if (k = 1) then
              costg = 60
            end if
            costg = (costg + (lanestate(k) * 2))
            costg = (costg + (distance(armycx, armycy, enhx(j), enhy(j)) \ 2))
            if ((nowtick - lanestate((3 + k))) > 600) then
              costg = (costg + 12)
            end if
            i = 0
            aux1 = 0
            while ((i < ehcnt) and (aux1 = 0))
              if (enemyhalls((96 + i)) <> 0) then
                if (enemyhalls((24 + i)) = j) then
                  aux1 = 1
                end if
              end if
              i = (i + 1)
            wend
            if (aux1 <> 0) then
              costg = (costg - 45)
            end if
            if (k = focuslane) then
              aux2 = costg
            end if
            if (costg < best) then
              best = costg
              bestidx = k
            end if
          end if
        end if
        k = (k + 1)
      wend
      if (bestidx < 0) then
        k = 0
        while ((k < 3) and (bestidx < 0))
          if (enlive((enemyoffset + k)) <> 0) then
            bestidx = k
          end if
          k = (k + 1)
        wend
      end if
      if (bestidx >= 0) then
        aux3 = 0
        if ((flag <> 0) or (bestidx = focuslane)) then
          aux3 = 1
        else
          if ((nowtick - focusswitchedtick) >= 240) then
            if ((best * 4) <= (aux2 * 3)) then
              if ((opphase < 3) or ((lanestate(focuslane) >= 36) and (distance(armycx, armycy, atkx, atky) > 28))) then
                aux3 = 1
              end if
            end if
          end if
        end if
        if (aux3 <> 0) then
          if (bestidx <> focuslane) then
            focuslane = bestidx
            focusenemy = (enemyoffset + bestidx)
            focusswitchedtick = nowtick
            if ((opphase = 1) or (opphase = 2)) then
              opphase = 1
              opr0 = 0
              opr1 = 0
              opr2 = 0
              opbarriersince = 0
            end if
            if (seatrole = 1) then
              if (nowtick >= (lastpingtick + 72)) then
                res = sendtypedmapping(enhx(focusenemy), enhy(focusenemy), 1)
                lastpingtick = nowtick
              end if
            end if
          else
            focuslane = bestidx
            focusenemy = (enemyoffset + bestidx)
          end if
        end if
      end if
    end if
  end if
  if (focusenemy >= 0) then
    if (focusenemy < 8) then
      k = focusenemy
      if (seatrole <> 1) then
        if (opphase >= 3) then
          if (enlivecnt >= 2) then
            j = (enemyoffset + seatrole)
            if (enlive(j) <> 0) then
              if (encleared(j) = 0) then
                if ((((enlive((enemyoffset + 1)) = 0) or (encleared((enemyoffset + 1)) <> 0)) and (armycnt >= 18)) or ((armycnt >= 28) and (nowtick >= 16500))) then
                  k = j
                end if
              end if
            end if
          end if
        end if
      end if
      atkx = enhx(k)
      atky = enhy(k)
      best = 999999
      i = 0
      while (i < ehcnt)
        if (enemyhalls((96 + i)) <> 0) then
          if (enemyhalls((24 + i)) = k) then
            tx = (enemyhalls((48 + i)) \ 256)
            ty = (enemyhalls((48 + i)) mod 256)
            dist = distance(armycx, armycy, tx, ty)
            if (dist < best) then
              best = dist
              atkx = tx
              atky = ty
            end if
          end if
        end if
        i = (i + 1)
      wend
      oprvx = ((mapdim \ 2) - (18 * sidedir))
      oprvy = (enhy(focusenemy) + ((seatrole - 1) * 5))
      if (oprvnudge = 1) then
        oprvy = (oprvy - 4)
      end if
      if (oprvnudge = 2) then
        oprvy = (oprvy + 4)
      end if
      if (oprvnudge = 3) then
        oprvx = (oprvx - (4 * sidedir))
      end if
      if (oprvnudge = 4) then
        oprvx = (oprvx + (4 * sidedir))
      end if
      if (oprvnudge = 5) then
        oprvx = (oprvx - (4 * sidedir))
        oprvy = (oprvy - 5)
      end if
      if (oprvnudge = 6) then
        oprvx = (oprvx - (4 * sidedir))
        oprvy = (oprvy + 5)
      end if
      if (oprvnudge = 7) then
        oprvx = (oprvx + (5 * sidedir))
        oprvy = (oprvy + 5)
      end if
      if (oprvx < 6) then
        oprvx = 6
      end if
      if (oprvx > (mapdim - 6)) then
        oprvx = (mapdim - 6)
      end if
      if (oprvy < 6) then
        oprvy = 6
      end if
      if (oprvy > (mapdim - 6)) then
        oprvy = (mapdim - 6)
      end if
    end if
  end if
  if (opphase = 0) then
    if ((nowtick >= (oplaunchtick - 600)) or (assaultcnt >= 12)) then
      if ((((h2a0 + h2a1) + h2a2) = 0) and (nowtick >= 240)) then
        opphase = 3
      else
        opphase = 1
        opr0 = 0
        opr1 = 0
        opr2 = 0
        opbarriersince = 0
      end if
    end if
  end if
  if ((opphase = 1) or (opphase = 2)) then
    k = 5
    if (seatrole = 1) then
      k = 5
    end if
    flag = 0
    if (homeemerg = 0) then
      if (rvreadycnt >= k) then
        if (((rvreadycnt * 2) >= assaultcnt) or (rvreadycnt >= 8)) then
          flag = 1
        end if
      end if
    end if
    if (seatrole = 0) then
      opr0 = flag
    end if
    if (seatrole = 1) then
      opr1 = flag
    end if
    if (seatrole = 2) then
      opr2 = flag
    end if
    aux1 = ((opr0 + opr1) + opr2)
    aux2 = 0
    if (((aux1 >= 3) or (((aux1 >= 2) and (allyrvcnt >= 6)) and (nowtick >= oplaunchtick))) or (((flag <> 0) and (allyrvcnt >= 8)) and (nowtick >= (oplaunchtick + 200)))) then
      aux2 = 1
    end if
    if (opphase = 1) then
      if (aux2 <> 0) then
        if (homeemerg = 0) then
          opphase = 2
          opbarriersince = nowtick
        end if
      end if
    else
      if ((aux2 = 0) or (homeemerg <> 0)) then
        opphase = 1
        opbarriersince = 0
      end if
    end if
    if (((opphase = 2) and ((nowtick - opbarriersince) >= 108)) or (((nowtick >= (oplaunchtick + 600)) and (rvreadycnt >= 5)) and (homeemerg = 0))) then
      opphase = 3
      if (seatrole = 1) then
        call dmalliesgo()
        if (nowtick >= (lastpingtick + 72)) then
          res = sendtypedmapping(atkx, atky, 1)
          lastpingtick = nowtick
        end if
      end if
    end if
  end if
  if (((homeemerg <> 0) or (homeencnt >= 4)) or (proxyid <> 0)) then
    if (nowtick >= (lasthelpdmtick + 96)) then
      lasthelpdmtick = nowtick
      call dmallieshelp()
      if (proxyid <> 0) then
        res = sendtypedmapping(proxyx, proxyy, 3)
      else
        if (homeenx > 0) then
          res = sendtypedmapping(homeenx, homeeny, 2)
        else
          res = sendtypedmapping(starthx, starthy, 2)
        end if
      end if
      lastpingtick = nowtick
    end if
  end if
  if (allycnt > 0) then
    if (nowtick >= (lastdmtick + 48)) then
      lastdmtick = nowtick
      if (nowtick <= 192) then
        j = 0
        while (j < allycnt)
          res = sendchat(allies(j), "H2 HI")
          j = (j + 1)
        wend
      end if
      if (seatrole = 1) then
        call dmalliesfocus()
      end if
      if ((opphase = 1) or (opphase = 2)) then
        flag = 0
        if (seatrole = 0) then
          if (opr0 <> 0) then
            flag = 1
          end if
        end if
        if (seatrole = 1) then
          if (opr1 <> 0) then
            flag = 1
          end if
        end if
        if (seatrole = 2) then
          if (opr2 <> 0) then
            flag = 1
          end if
        end if
        if (flag <> 0) then
          call dmalliesready()
        end if
      end if
      k = 0
      while (k < 3)
        i = (enemyoffset + k)
        if (enlive(i) <> 0) then
          if (encleared(i) <> 0) then
            if ((nowtick - enseen(i)) > 180) then
              j = 0
              while (j < allycnt)
                if (k = 0) then
                  res = sendchat(allies(j), "H2 C0")
                end if
                if (k = 1) then
                  res = sendchat(allies(j), "H2 C1")
                end if
                if (k = 2) then
                  res = sendchat(allies(j), "H2 C2")
                end if
                j = (j + 1)
              wend
            end if
          end if
        end if
        k = (k + 1)
      wend
      if (enarchseen <> 0) then
        j = 0
        while (j < allycnt)
          res = sendchat(allies(j), "H2 ARCH")
          j = (j + 1)
        wend
      end if
    end if
  end if
end if
if (macromode <> 0) then
  costg = unitcostgold(0)
  costf = unitfood(0)
  flag = 1
  if ((nowtick >= 3800) or ((peoncnt + peonqueued) >= 18)) then
    flag = 0
  end if
  if (raxcnt = 0) then
    if (planraxcnt = 0) then
      if (nowtick >= 3050) then
        if (spendgold < (costg + buildcostgold(2))) then
          flag = 0
        end if
      end if
    end if
  end if
  if (flag <> 0) then
    if (hallcnt > 0) then
      if (ownhalls(24) >= 2) then
        if (freefood >= costf) then
          if (spendgold >= costg) then
            id = ownhalls(0)
            call prodslot(id)
            key = subkey
            k = trainingcount(id)
            aux1 = 2
            if (millid = 0) then
              if (planmill = 0) then
                if (spendwood >= buildcostwood(3)) then
                  if (spendgold < (costg + buildcostgold(3))) then
                    aux1 = 1
                  end if
                end if
              end if
            end if
            if (nowtick >= prodtbl((key + 1))) then
              if (k < aux1) then
                if (canqueuetrain(id, 0) <> 0) then
                  res = queuetrain(id, 0)
                  if (probeissuetick < 0) then
                    probeissuetick = nowtick
                  end if
                  prodtbl((key + 1)) = (nowtick + 8)
                  peonqueued = (peonqueued + 1)
                  call reservespend(costg, 0, costf)
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  placedok = 0
  if (busysites < 2) then
    if (nowtick >= nextbuildtick) then
      if (millid = 0) then
        if (planmill = 0) then
          if (spendwood >= buildcostwood(3)) then
            if (spendgold >= buildcostgold(3)) then
              k = nearesttree(starthx, starthy)
              if (k >= 0) then
                call buildnearanchor(3, (k mod mapdim), (k \ mapdim))
              else
                call buildnearanchor(3, starthx, (starthy + 6))
              end if
            end if
          end if
        end if
      end if
      if (placedok = 0) then
        if ((foodcap + foodcoming) < 22) then
          if ((freefood + foodcoming) <= 2) then
            if ((farmcnt + planfarmcnt) < 3) then
              call buildnearanchor(1, (starthx - (2 * sidedir)), (starthy - 4))
            end if
          end if
        end if
      end if
      if (placedok = 0) then
        if (millid <> 0) then
          if (raxcnt = 0) then
            if (planraxcnt = 0) then
              if (nowtick >= 2800) then
                call buildnearanchor(2, (starthx + (4 * sidedir)), (starthy - 4))
              end if
            end if
          end if
        end if
      end if
      if (placedok = 0) then
        if (millid <> 0) then
          if (nowtick >= 3050) then
            if ((farmcnt + planfarmcnt) < 3) then
              if ((foodcap + foodcoming) < 22) then
                call buildnearanchor(1, (starthx - (2 * sidedir)), (starthy + 4))
              end if
            end if
          end if
        end if
      end if
    end if
  end if
end if
if (stallidx >= 0) then
  tx = obsx(stallidx)
  ty = obsy(stallidx)
  call pickbuilder(tx, ty)
  if (builderid <> 0) then
    res = build(builderid, obssub(stallidx), tx, ty)
    call setactorcd(builderid, (estdelay + 20))
  end if
end if
if (macromode = 0) then
  if (repairbld <> 0) then
    if (((repairurgent <> 0) and ((nowtick mod 4) = 1)) or ((nowtick mod 12) = 1)) then
      call pickbuilder(repairx, repairy)
      if (builderid <> 0) then
        res = repair(builderid, repairbld)
        call setactorcd(builderid, 36)
      end if
    end if
  end if
end if
if (macromode = 0) then
  if (expscoutid <> 0) then
    i = obsindexof(expscoutid)
    if ((((i < 0) or (nowtick > expscoutuntil)) or (homeencnt >= 4)) or ((hasnathall <> 0) and (hasouthall <> 0))) then
      expscoutid = 0
    else
      if (tilevisible(expscoutx, expscouty) = 0) then
        call actorready(expscoutid)
        if (subflag <> 0) then
          if (distance(obsx(i), obsy(i), expscoutx, expscouty) > 4) then
            res = moveunit(expscoutid, expscoutx, expscouty)
            call setactorcd(expscoutid, 36)
          end if
        end if
      else
        if (hasnathall <> 0) then
          if (distance(expscoutx, expscouty, nathx, nathy) <= 6) then
            expscoutid = 0
          end if
        end if
        if (hasouthall <> 0) then
          if (distance(expscoutx, expscouty, outhx, outhy) <= 6) then
            expscoutid = 0
          end if
        end if
      end if
    end if
  end if
  if (expscoutid = 0) then
    if (hasnathall = 0) then
      if (nataidx >= 0) then
        if (millid <> 0) then
          if (armycnt >= 2) then
            if (homeenstr < 6) then
              if (tilevisible(nathx, nathy) = 0) then
                call pickbuilder(nathx, nathy)
                if (builderid <> 0) then
                  expscoutid = builderid
                  expscoutx = nathx
                  expscouty = nathy
                  expscoutuntil = (nowtick + 1200)
                  res = moveunit(builderid, nathx, nathy)
                  call setactorcd(builderid, 36)
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (expscoutid = 0) then
    if (nathalldone <> 0) then
      if (hasouthall = 0) then
        if (outaidx >= 0) then
          if (armycnt >= 10) then
            if (homeenstr < 6) then
              if (tilevisible(outhx, outhy) = 0) then
                call pickbuilder(outhx, outhy)
                if (builderid <> 0) then
                  expscoutid = builderid
                  expscoutx = outhx
                  expscouty = outhy
                  expscoutuntil = (nowtick + 1200)
                  res = moveunit(builderid, outhx, outhy)
                  call setactorcd(builderid, 36)
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
end if
if (macromode <> 0) then
  cnt = 2
  if (peoncnt >= 6) then
    cnt = (peoncnt - 3)
  end if
  if (peoncnt >= 8) then
    cnt = (peoncnt - 4)
  end if
  if (peoncnt >= 13) then
    cnt = (peoncnt - 5)
  end if
  if (cnt > 13) then
    cnt = 13
  end if
  if (estwoodgath >= 2500) then
    cnt = 0
  else
    if (estgoldgath >= 7800) then
      cnt = (peoncnt - 1)
    end if
    if (estgoldgath >= 8000) then
      cnt = peoncnt
    end if
  end if
  if (cnt < 0) then
    cnt = 0
  end if
  if (cnt > peoncnt) then
    cnt = peoncnt
  end if
else
  cnt = 3
  if (raxcnt > 0) then
    cnt = 7
  end if
  if (hallcnt >= 2) then
    cnt = 10
  end if
  if (hallcnt >= 3) then
    cnt = 13
  end if
  if (hallcnt >= 4) then
    cnt = 15
  end if
  if (spendwood < 600) then
    if (spendgold >= 900) then
      cnt = (cnt + 2)
    end if
  end if
  if (spendwood >= 2600) then
    cnt = 5
  end if
  if (cnt < 2) then
    cnt = 2
  end if
  if (cnt > 16) then
    cnt = 16
  end if
end if
if (idlepeoncnt > 0) then
  if (mainmineidx >= 0) then
    if (minercnt < 3) then
      if (nowtick <= 120) then
        if (peonmaxi >= peonmini) then
          aux1 = minex(mainmineidx)
          aux2 = miney(mainmineidx)
          aux3 = mineid(mainmineidx)
          ty = 0
          while ((minercnt < 3) and (ty < 3))
            best = 999999
            bestid = 0
            bestidx = (-1)
            i = peonmini
            tx = (peonmaxi + 1)
            while (i < tx)
              if (obssub(i) = 0) then
                if (obsidle(i) <> 0) then
                  if (obscarrying(i) = 0) then
                    id = obsid(i)
                    if (id <> expscoutid) then
                      if (plannedbuildkind(id) < 0) then
                        if (buildqueuecount(id) = 0) then
                          call actorready(id)
                          if (subflag <> 0) then
                            dist = distance(obsx(i), obsy(i), aux1, aux2)
                            if (dist < best) then
                              best = dist
                              bestid = id
                              bestidx = i
                            end if
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
              end if
              i = (i + 1)
            wend
            if (bestid <> 0) then
              res = harvest(bestid, aux3, 0)
              call setactorcd(bestid, (estdelay + 4))
              minercnt = (minercnt + 1)
              mineminers(mainmineidx) = (mineminers(mainmineidx) + 1)
              ty = (ty + 1)
            else
              ty = 3
            end if
          wend
        end if
      end if
    end if
  end if
end if
if (idlepeoncnt > 0) then
  if (peonmaxi >= peonmini) then
    i = peonmini
    tx = (peonmaxi + 1)
    ty = 0
    while ((i < tx) and (ty < 6))
      if (obssub(i) = 0) then
        if (obsidle(i) <> 0) then
          id = obsid(i)
          if (id <> expscoutid) then
            if (plannedbuildkind(id) < 0) then
              if (buildqueuecount(id) = 0) then
                call actorready(id)
                if (subflag <> 0) then
                  ux = obsx(i)
                  uy = obsy(i)
                  flag = 0
                  if (obscarrying(i) <> 0) then
                    k = nearestdropoff(ux, uy, 1)
                    if (k = 0) then
                      if (hallcnt > 0) then
                        k = ownhalls(0)
                      end if
                    end if
                    if (k <> 0) then
                      res = deposit(id, k)
                      flag = 1
                    end if
                  end if
                  if (flag = 0) then
                    bestidx = 3
                    if (macromode <> 0) then
                      bestidx = 3
                      if (peoncnt >= 8) then
                        bestidx = 4
                      end if
                      if (peoncnt >= 13) then
                        bestidx = 5
                      end if
                      if (estgoldgath >= 7800) then
                        bestidx = 1
                      end if
                      if (estgoldgath >= 8000) then
                        bestidx = 0
                      end if
                    else
                      bestidx = 3
                      if (peoncnt >= 7) then
                        bestidx = 5
                      end if
                      if (halldonecnt >= 2) then
                        bestidx = 12
                      end if
                      if (halldonecnt >= 3) then
                        bestidx = 18
                      end if
                    end if
                    if (lumbercnt < cnt) then
                      if (minercnt >= bestidx) then
                        k = nearesttree(ux, uy)
                        if (k >= 0) then
                          res = harvest(id, k, 1)
                          lumbercnt = (lumbercnt + 1)
                          flag = 1
                        end if
                      end if
                    end if
                  end if
                  if (flag = 0) then
                    call pickbestmine(ux, uy)
                    if (subbestid <> 0) then
                      res = harvest(id, subbestid, 0)
                      minercnt = (minercnt + 1)
                      if (subbestidx >= 0) then
                        mineminers(subbestidx) = (mineminers(subbestidx) + 1)
                      end if
                      flag = 1
                    end if
                  end if
                  if (flag = 0) then
                    k = nearesttree(ux, uy)
                    if (k >= 0) then
                      res = harvest(id, k, 1)
                      lumbercnt = (lumbercnt + 1)
                      flag = 1
                    end if
                  end if
                  if (flag <> 0) then
                    call setactorcd(id, (estdelay + 4))
                    ty = (ty + 1)
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
      i = (i + 1)
    wend
  end if
end if
if (nowtick >= nextrebaltick) then
  if ((nowtick mod 24) = 7) then
    if (peonmaxi >= peonmini) then
      nextrebaltick = (nowtick + 20)
      bestidx = (-1)
      if (macromode <> 0) then
        if (lumbercnt > cnt) then
          call pickbestmine(starthx, starthy)
          bestidx = subbestidx
        end if
      else
        j = 0
        while ((j < minecnt) and (bestidx < 0))
          if (mineok(j) <> 0) then
            if (mineminers(j) < 5) then
              bestidx = j
            end if
          end if
          j = (j + 1)
        wend
      end if
      ty = 0
      if (bestidx >= 0) then
        i = peonmini
        tx = (peonmaxi + 1)
        while ((i < tx) and (ty < 3))
          if (obssub(i) = 0) then
            if (obscarrying(i) = 0) then
              id = obsid(i)
              k = obsstate(i)
              if (id <> expscoutid) then
                if (k <> 12) then
                  if (k <> 13) then
                    if (k <> 17) then
                      if (plannedbuildkind(id) < 0) then
                        if (buildqueuecount(id) = 0) then
                          call actorready(id)
                          if (subflag <> 0) then
                            flag = 0
                            aux1 = obsmineassignment(i)
                            if (aux1 = 0) then
                              if (lumbercnt > cnt) then
                                flag = 1
                              end if
                            end if
                            if (aux1 = 0) then
                              if (macromode = 0) then
                                if (lumbercnt > (cnt - 1)) then
                                  flag = 1
                                end if
                              end if
                            end if
                            if (aux1 <> 0) then
                              if (aux1 <> mineid(bestidx)) then
                                aux2 = (aux1 mod 64)
                                if (minehid(aux2) = aux1) then
                                  aux3 = minehidx(aux2)
                                  if (aux3 >= 0) then
                                    if (mineminers(aux3) > 7) then
                                      flag = 1
                                    end if
                                  end if
                                end if
                              end if
                            end if
                            if (flag <> 0) then
                              res = harvest(id, mineid(bestidx), 0)
                              call setactorcd(id, 24)
                              mineminers(bestidx) = (mineminers(bestidx) + 1)
                              if (aux1 = 0) then
                                lumbercnt = (lumbercnt - 1)
                              end if
                              ty = (ty + 1)
                            end if
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
          i = (i + 1)
        wend
      else
        aux1 = 6
        if (macromode <> 0) then
          aux1 = 5
          if (estgoldgath >= 7800) then
            aux1 = 1
          end if
          if (estgoldgath >= 8000) then
            aux1 = 0
          end if
        end if
        if ((lumbercnt + 1) <= cnt) then
          if (minercnt > aux1) then
            if (halldonecnt <= 1) then
              i = peonmini
              tx = (peonmaxi + 1)
              while ((i < tx) and (ty < 2))
                if (obssub(i) = 0) then
                  if (obscarrying(i) = 0) then
                    if (obsmineassignment(i) <> 0) then
                      id = obsid(i)
                      call actorready(id)
                      if (subflag <> 0) then
                        if (plannedbuildkind(id) < 0) then
                          if (buildqueuecount(id) = 0) then
                            k = nearesttree(obsx(i), obsy(i))
                            if (k >= 0) then
                              res = harvest(id, k, 1)
                              call setactorcd(id, 24)
                              lumbercnt = (lumbercnt + 1)
                              minercnt = (minercnt - 1)
                              ty = (ty + 1)
                            end if
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
                i = (i + 1)
              wend
            end if
          end if
        end if
      end if
    end if
  end if
end if
if (macromode = 0) then
  cnt = (totalminecap + 12)
  if (cnt < 15) then
    cnt = 15
  end if
  if (halldonecnt >= 2) then
    if (cnt < 30) then
      cnt = 30
    end if
  end if
  if (halldonecnt >= 3) then
    if (cnt < 44) then
      cnt = 44
    end if
  end if
  if (halldonecnt >= 4) then
    if (cnt < 52) then
      cnt = 52
    end if
  end if
  if (cnt > 52) then
    cnt = 52
  end if
  costg = unitcostgold(0)
  costf = unitfood(0)
  i = 0
  while (i < hallcnt)
    id = ownhalls(i)
    aux2 = ownhalls((24 + i))
    if ((peoncnt + peonqueued) < cnt) then
      if (freefood >= costf) then
        if (spendgold >= costg) then
          call prodslot(id)
          key = subkey
          k = trainingcount(id)
          aux3 = 0
          if (aux2 = 1) then
            if (k = 0) then
              if (homeemerg = 0) then
                if (spendgold >= (costg + 400)) then
                  aux3 = 1
                end if
              end if
            end if
          end if
          if (aux2 >= 2) then
            if ((k = 0) or ((k = 1) and (trainingticks(id) <= (estdelay + 6)))) then
              aux3 = 1
            end if
          end if
          if (aux3 <> 0) then
            if (nowtick >= prodtbl((key + 1))) then
              if (canqueuetrain(id, 0) <> 0) then
                flag = 1
                if (raxcnt = 0) then
                  if ((peoncnt + peonqueued) >= 7) then
                    if (spendgold < (costg + buildcostgold(2))) then
                      flag = 0
                    end if
                  end if
                end if
                if (defgold > 0) then
                  if ((peoncnt + peonqueued) >= 12) then
                    if (halldonecnt <= 1) then
                      if (((spendgold - defgold) < costg) or ((freefood - deffood) < costf)) then
                        flag = 0
                      end if
                    end if
                  end if
                  if (((homeenstr > 0) or (proxyid <> 0)) or (homeemerg <> 0)) then
                    if ((peoncnt + peonqueued) >= 10) then
                      if (homedefstr < defneedstr) then
                        if (((spendgold - defgold) < costg) or ((freefood - deffood) < costf)) then
                          flag = 0
                        end if
                      end if
                    end if
                  end if
                end if
                if (homeencnt >= 3) then
                  if (armycnt < 6) then
                    if (peoncnt >= 6) then
                      flag = 0
                    end if
                  end if
                end if
                if (flag <> 0) then
                  res = queuetrain(id, 0)
                  if (probeissuetick < 0) then
                    probeissuetick = nowtick
                  end if
                  prodtbl((key + 1)) = ((nowtick + estdelay) + 4)
                  peonqueued = (peonqueued + 1)
                  call reservespend(costg, 0, costf)
                end if
              end if
            end if
          end if
        end if
      end if
    end if
    i = (i + 1)
  wend
end if
if (macromode = 0) then
  if (unarmedtwr <> 0) then
    if (millalmost <> 0) then
      costg = towerupgradegold(1)
      costw = towerupgradewood(1)
      call prodslot(unarmedtwr)
      key = subkey
      if (nowtick >= prodtbl((key + 1))) then
        if (nowtick >= prodtbl((key + 10))) then
          if (spendgold >= costg) then
            if (spendwood >= costw) then
              if (canqueueupgradetower(unarmedtwr, 1) <> 0) then
                res = queueupgradetower(unarmedtwr, 1)
                prodtbl((key + 1)) = ((nowtick + estdelay) + 5)
                prodtbl((key + 10)) = ((nowtick + estdelay) + 5)
                call reservespend(costg, costw, 0)
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (churchalmost <> 0) then
    if (researchlevel(6) = 0) then
      call tryresearch(churchid, 6, 750)
      if ((resqueuedmask and 64) = 0) then
        if (resgold < 750) then
          resgold = 750
        end if
      end if
    end if
    if (churchdone <> 0) then
      if (researchlevel(6) > 0) then
        if (researchlevel(4) = 0) then
          if ((clericcnt + clericqueued) >= 2) then
            call tryresearch(churchid, 4, 750)
            if ((resqueuedmask and 16) = 0) then
              if (spendgold >= 450) then
                if (resgold < 750) then
                  resgold = 750
                end if
              end if
            end if
          end if
        end if
      end if
    end if
    if (churchdone <> 0) then
      if (researchlevel(6) > 0) then
        if (researchlevel(4) > 0) then
          if (researchlevel(5) = 0) then
            if ((sweepmode <> 0) or ((nowtick >= 10500) and (clericcnt >= 4))) then
              call tryresearch(churchid, 5, 1500)
            end if
          end if
        end if
      end if
    end if
  end if
  if (millalmost <> 0) then
    if ((archcnt >= 3) or (hasnathall <> 0)) then
      if (researchlevel(0) = 0) then
        call tryresearch(millid, 0, 750)
        if ((resqueuedmask and 1) = 0) then
          if (spendgold >= 450) then
            if (resgold < 750) then
              resgold = 750
            end if
          end if
        end if
      end if
      if (milldone <> 0) then
        if (researchlevel(0) = 1) then
          if (archcnt >= 7) then
            if (hasnathall <> 0) then
              call tryresearch(millid, 0, 1500)
              if ((resqueuedmask and 1) = 0) then
                if (spendgold >= 950) then
                  if (resgold < 1500) then
                    resgold = 1500
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (smithalmost <> 0) then
    if (armycnt >= 6) then
      if (researchlevel(2) = 0) then
        call tryresearch(smithid, 2, 750)
        if ((resqueuedmask and 4) = 0) then
          if (spendgold >= 450) then
            if (resgold < 750) then
              resgold = 750
            end if
          end if
        end if
      end if
      if (smithdone <> 0) then
        if (researchlevel(2) >= 1) then
          if (researchlevel(1) = 0) then
            call tryresearch(smithid, 1, 750)
            if ((resqueuedmask and 2) = 0) then
              if (spendgold >= 450) then
                if (resgold < 750) then
                  resgold = 750
                end if
              end if
            end if
          end if
        end if
      end if
      if (smithdone <> 0) then
        if (researchlevel(2) = 1) then
          if (researchlevel(1) >= 1) then
            if (hasnathall <> 0) then
              call tryresearch(smithid, 2, 1500)
              if ((resqueuedmask and 4) = 0) then
                if (spendgold >= 1000) then
                  if (resgold < 1500) then
                    resgold = 1500
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
      if (smithdone <> 0) then
        if (researchlevel(2) >= 2) then
          if (researchlevel(1) = 1) then
            if (hasnathall <> 0) then
              call tryresearch(smithid, 1, 1500)
              if ((resqueuedmask and 2) = 0) then
                if (spendgold >= 1000) then
                  if (resgold < 1500) then
                    resgold = 1500
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (stablesalmost <> 0) then
    if (knightswing <> 0) then
      if ((stablesdone = 0) or ((knightcnt + knightqueued) >= 1)) then
        if (researchlevel(3) = 0) then
          call tryresearch(stablesid, 3, 750)
          if ((resqueuedmask and 8) = 0) then
            if (spendgold >= 500) then
              if (resgold < 750) then
                resgold = 750
              end if
            end if
          end if
        end if
        if (stablesdone <> 0) then
          if (researchlevel(3) = 1) then
            if ((knightcnt + knightqueued) >= 2) then
              call tryresearch(stablesid, 3, 1500)
              if ((resqueuedmask and 8) = 0) then
                if (spendgold >= 1000) then
                  if (resgold < 1500) then
                    resgold = 1500
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  wantkind = (-1)
  wantax = (starthx + (4 * sidedir))
  wantay = starthy
  if (hallcnt = 0) then
    if (planhallcnt = 0) then
      wantkind = 0
      wantax = starthx
      wantay = starthy
    end if
  end if
  cnt = (3 + (raxdonecnt * 2))
  if (cnt > 12) then
    cnt = 12
  end if
  if (hasnathall = 0) then
    if (nataidx >= 0) then
      if (homeemerg = 0) then
        if (cnt > 4) then
          cnt = 4
        end if
      end if
    end if
  end if
  if (((raxcnt + planraxcnt) = 0) or ((millid = 0) and (planmill = 0))) then
    cnt = 1
  end if
  if (wantkind < 0) then
    if ((foodcap + foodcoming) < unitcap) then
      if ((freefood + foodcoming) <= cnt) then
        if (busysites < 3) then
          wantkind = 1
          wantax = (starthx - (4 * sidedir))
          wantay = starthy
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if ((raxcnt + planraxcnt) = 0) then
      if (peoncnt >= 6) then
        if (busysites < 2) then
          wantkind = 2
          wantax = (starthx + (4 * sidedir))
          wantay = (starthy + 6)
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (millid = 0) then
      if (planmill = 0) then
        if (raxcnt > 0) then
          if (busysites < 2) then
            wantkind = 3
            k = nearesttree(starthx, starthy)
            if (k >= 0) then
              wantax = (k mod mapdim)
              wantay = (k \ mapdim)
            else
              wantax = starthx
              wantay = (starthy + 6)
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (millid <> 0) then
      if ((twrcnt + plantwrcnt) < 2) then
        if (busysites < 3) then
          if ((((twrcnt + plantwrcnt) = 0) and (((homeenstr >= 6) or (proxyid <> 0)) or (homeemerg <> 0))) or ((((twrcnt + plantwrcnt) = 1) and (homeemerg <> 0)) and (worstbasedef >= 6))) then
            wantkind = 4
            if (worstbaseidx >= 0) then
              k = bases(((worstbaseidx * 16) + 1))
              wantax = ((k \ 256) + (7 * sidedir))
              wantay = (k mod 256)
            else
              wantax = (starthx + (8 * sidedir))
              wantay = starthy
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (hasnathall = 0) then
      if (planhallcnt = 0) then
        if (nataidx >= 0) then
          if (millid <> 0) then
            if (raxcnt >= 1) then
              if (homeenstr = 0) then
                if (proxyid = 0) then
                  if (homeemerg = 0) then
                    if (rushseentick = 0) then
                      if (nowtick > encrosseduntil) then
                        if ((armycnt >= 3) or (nowtick >= 3400)) then
                          if (busysites < 3) then
                            wantkind = 0
                            wantax = nathx
                            wantay = nathy
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (seatrole = 1) then
      if (milldone <> 0) then
        if (churchid = 0) then
          if (planchurch = 0) then
            if (hasnathall <> 0) then
              if (homeenstr = 0) then
                if (proxyid = 0) then
                  if (homeemerg = 0) then
                    if (busysites < 3) then
                      if (canbuild(6) <> 0) then
                        wantkind = 6
                        wantax = (starthx - (2 * sidedir))
                        wantay = (starthy - 6)
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (millid <> 0) then
      if ((raxcnt + planraxcnt) < 2) then
        if (busysites < 3) then
          if (((((((hasnathall <> 0) or (planhallcnt > 0)) or (homeencnt > 0)) or (proxyid <> 0)) or (rushseentick <> 0)) or (nowtick <= encrosseduntil)) or (nowtick >= 4200)) then
            wantkind = 2
            wantax = (starthx + (7 * sidedir))
            wantay = (starthy - 5)
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (hasnathall = 0) then
      if (planhallcnt = 0) then
        if (nataidx >= 0) then
          if (millid <> 0) then
            if (raxcnt >= 2) then
              if (homeenstr < 6) then
                if (proxyid = 0) then
                  if (homeemerg = 0) then
                    if ((armycnt >= 5) or (nowtick >= 4000)) then
                      if (busysites < 3) then
                        wantkind = 0
                        wantax = nathx
                        wantay = nathy
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (seatrole = 1) then
      if (milldone <> 0) then
        if (churchid = 0) then
          if (planchurch = 0) then
            if (homeemerg = 0) then
              if (busysites < 3) then
                if (((hasnathall <> 0) or ((nowtick >= 3800) and (armycnt >= 6))) and (canbuild(6) <> 0)) then
                  wantkind = 6
                  wantax = (starthx - (2 * sidedir))
                  wantay = (starthy - 6)
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (milldone <> 0) then
      if (smithid = 0) then
        if (plansmith = 0) then
          if (raxdonecnt >= 1) then
            if ((hasnathall <> 0) or (armycnt >= 7)) then
              if (busysites < 3) then
                if (canbuild(7) <> 0) then
                  wantkind = 7
                  wantax = (starthx - (2 * sidedir))
                  wantay = (starthy + 6)
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (knightswing <> 0) then
      if (stablesid = 0) then
        if (planstables = 0) then
          if (smithdone <> 0) then
            if (hasnathall <> 0) then
              if (raxcnt >= 2) then
                if (homeemerg = 0) then
                  if (busysites < 3) then
                    if (canbuild(5) <> 0) then
                      wantkind = 5
                      wantax = (starthx + (5 * sidedir))
                      wantay = (starthy + 7)
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (seatrole = 0) then
      if (churchid = 0) then
        if (planchurch = 0) then
          if (milldone <> 0) then
            if (homeemerg = 0) then
              if (busysites < 3) then
                if (((((smithdone <> 0) and (nathalldone <> 0)) and (raxcnt >= 3)) or (((nowtick >= 7200) and (clcnt = 0)) and (raxcnt >= 2))) and (canbuild(6) <> 0)) then
                  wantkind = 6
                  wantax = (starthx - (2 * sidedir))
                  wantay = (starthy - 6)
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (seatrole = 2) then
      if (churchid = 0) then
        if (planchurch = 0) then
          if (stablesdone <> 0) then
            if (raxcnt >= 5) then
              if (nowtick >= 13000) then
                if (spendgold >= 1600) then
                  if (busysites < 3) then
                    if (canbuild(6) <> 0) then
                      wantkind = 6
                      wantax = (starthx - (2 * sidedir))
                      wantay = (starthy - 6)
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (smithid <> 0) then
      if ((raxcnt + planraxcnt) < 4) then
        if (busysites < 3) then
          if ((nathalldone <> 0) or ((((hasnathall <> 0) and ((raxcnt + planraxcnt) < 3)) and (spendgold >= 1600)) and (spendwood >= 550))) then
            wantkind = 2
            wantax = (nathx + (4 * sidedir))
            wantay = (nathy + 5)
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (nathalldone <> 0) then
      if (hasouthall = 0) then
        if (planhallcnt = 0) then
          if (outaidx >= 0) then
            if (armycnt >= 12) then
              if (raxcnt >= 2) then
                if (homeenstr < 6) then
                  if (homeemerg = 0) then
                    if (busysites < 3) then
                      wantkind = 0
                      wantax = outhx
                      wantay = outhy
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (outhalldone <> 0) then
      if (hallcnt < 4) then
        if (planhallcnt = 0) then
          if (armycnt >= 22) then
            if (homeemerg = 0) then
              if (homeenstr = 0) then
                if (spendgold >= 1500) then
                  if (spendwood >= 900) then
                    if (busysites < 3) then
                      best = 999999
                      bestidx = (-1)
                      j = 0
                      while (j < minecnt)
                        if (mineok(j) = 0) then
                          if (minegold(j) >= 15000) then
                            dist = distance(starthx, starthy, minex(j), miney(j))
                            if (dist <= 92) then
                              if (dist < best) then
                                best = dist
                                bestidx = j
                              end if
                            end if
                          end if
                        end if
                        j = (j + 1)
                      wend
                      if (bestidx >= 0) then
                        wantkind = 0
                        wantax = (minex(bestidx) - (4 * sidedir))
                        wantay = miney(bestidx)
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (wantkind < 0) then
    if (nathalldone <> 0) then
      if (busysites < 3) then
        cnt = 6
        if (spendgold >= 2000) then
          if ((freefood + foodcoming) >= 5) then
            cnt = 8
          end if
        end if
        if (spendgold >= 3200) then
          if (spendwood >= 1000) then
            if ((freefood + foodcoming) >= 8) then
              cnt = 9
            end if
          end if
        end if
        if ((raxcnt + planraxcnt) < cnt) then
          if (spendgold >= 1200) then
            wantkind = 2
            wantax = (nathx + (5 * sidedir))
            wantay = (nathy - 5)
          end if
        end if
      end if
    end if
  end if
  if (wantkind >= 0) then
    if (wantkind = 0) then
      if ((hasnathall = 0) or (spendwood >= 900)) then
        if (homeenstr < 6) then
          if (homeemerg = 0) then
            if (armycnt >= 3) then
              costw = buildcostwood(0)
              if (reswood < costw) then
                reswood = costw
              end if
              if (spendwood >= 750) then
                costg = buildcostgold(0)
                if (resgold < costg) then
                  resgold = costg
                end if
              end if
            end if
          end if
        end if
      end if
    else
      if (((((((wantkind = 1) or (wantkind = 3)) or (wantkind = 4)) or (wantkind = 5)) or (wantkind = 6)) or (wantkind = 7)) or ((wantkind = 2) and (raxcnt < 3))) then
        costg = buildcostgold(wantkind)
        costw = buildcostwood(wantkind)
        if (resgold < costg) then
          resgold = costg
        end if
        if (reswood < costw) then
          reswood = costw
        end if
      end if
    end if
    call buildnearanchor(wantkind, wantax, wantay)
  end if
  if (churchdone <> 0) then
    if (researchlevel(6) > 0) then
      cnt = 2
      if (researchlevel(4) > 0) then
        cnt = 6
        if (seatrole = 1) then
          if (armycnt >= 20) then
            cnt = 8
          end if
        end if
        if (seatrole = 1) then
          if (armycnt >= 36) then
            cnt = 10
          end if
        end if
        if (seatrole = 0) then
          if (armycnt >= 28) then
            cnt = 7
          end if
        end if
        if (seatrole = 2) then
          cnt = 4
        end if
      end if
      if ((clericcnt + clericqueued) < cnt) then
        if (researchkind(churchid) < 0) then
          if (queuedresearchcount(churchid) = 0) then
            if ((researchlevel(4) > 0) or ((clericcnt + clericqueued) < 2)) then
              tx = resgold
              if (wantkind <> 1) then
                if (homeenstr = 0) then
                  if (proxyid = 0) then
                    resgold = 0
                  end if
                end if
              end if
              call trytrainunit(churchid, 6)
              resgold = tx
              if (subflag <> 0) then
                clericqueued = (clericqueued + 1)
              else
                if (trainingcount(churchid) = 0) then
                  if (homeenstr = 0) then
                    if (proxyid = 0) then
                      if (resgold < 700) then
                        resgold = 700
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (defgold > 0) then
    if ((wantkind = 1) and ((freefood + foodcoming) <= 2)) then
      resgold = buildcostgold(1)
      reswood = buildcostwood(1)
    else
      resgold = 0
      reswood = 0
    end if
  end if
  ux = stagex
  uy = stagey
  if ((homeemerg <> 0) and (homeenx > 0)) then
    ux = homeenx
    uy = homeeny
  else
    if ((opphase = 1) or (opphase = 2)) then
      ux = oprvx
      uy = oprvy
    end if
    if (opphase >= 3) then
      if (formx > 0) then
        ux = formx
        uy = formy
      end if
    end if
  end if
  if (ux < 4) then
    ux = 4
  end if
  if (ux > (mapdim - 4)) then
    ux = (mapdim - 4)
  end if
  if (uy < 4) then
    uy = 4
  end if
  if (uy > (mapdim - 4)) then
    uy = (mapdim - 4)
  end if
  i = 0
  while (i < raxcnt)
    id = ownbarracks(i)
    aux3 = ownbarracks((16 + i))
    call prodslot(id)
    key = subkey
    aux1 = prodtbl((key + 2))
    if ((aux1 = 0) or (distance((aux1 \ 256), (aux1 mod 256), ux, uy) > 8)) then
      res = setattackrally(id, ux, uy)
      prodtbl((key + 2)) = ((ux * 256) + uy)
    end if
    aux2 = 0
    if (aux3 >= 2) then
      aux2 = 1
    else
      if (aux3 = 1) then
        if (trainingcount(id) = 0) then
          if (spendgold >= 600) then
            aux2 = 1
          end if
        end if
      end if
    end if
    if (aux2 <> 0) then
      flag = 0
      if (armycnt < 4) then
        tx = resgold
        resgold = 0
        call trytrainunit(id, 1)
        resgold = tx
        if (subflag <> 0) then
          soldcnt = (soldcnt + 1)
          armycnt = (armycnt + 1)
          flag = 1
        end if
      end if
      if (flag = 0) then
        if (smithdone <> 0) then
          if (armycnt >= 8) then
            cnt = 3
            if (seatrole = 1) then
              cnt = 5
              if (armycnt >= 24) then
                cnt = 7
              end if
            end if
            if ((entwrcnt >= 2) or (enarchseen <> 0)) then
              cnt = (cnt + 2)
            end if
            if ((catcnt + catqueued) < cnt) then
              if (spendwood >= unitcostwood(5)) then
                call trytrainunit(id, 5)
                if (subflag <> 0) then
                  catqueued = (catqueued + 1)
                  armycnt = (armycnt + 1)
                  flag = 1
                end if
              end if
            end if
          end if
        end if
      end if
      if (flag = 0) then
        if (stablesdone <> 0) then
          if (knightswing <> 0) then
            cnt = 4
            if (armycnt >= 24) then
              cnt = 5
            end if
            if ((knightcnt + knightqueued) < cnt) then
              call trytrainunit(id, 4)
              if (subflag <> 0) then
                knightqueued = (knightqueued + 1)
                armycnt = (armycnt + 1)
                flag = 1
              end if
            end if
          end if
        end if
      end if
      if (flag = 0) then
        if (milldone <> 0) then
          if (soldcnt >= 4) then
            cnt = 68
            if (enarchseen <> 0) then
              cnt = 74
            end if
            if ((archcnt * 100) < (((soldcnt + archcnt) + 1) * cnt)) then
              call trytrainunit(id, 2)
              if (subflag <> 0) then
                archcnt = (archcnt + 1)
                armycnt = (armycnt + 1)
                flag = 1
              end if
            end if
          end if
        end if
      end if
      if (flag = 0) then
        call trytrainunit(id, 1)
        if (subflag <> 0) then
          soldcnt = (soldcnt + 1)
          armycnt = (armycnt + 1)
          flag = 1
        end if
      end if
    end if
    i = (i + 1)
  wend
end if
if (macromode = 0) then
  if (clericcnt > 0) then
    ux = (formx - (3 * sidedir))
    uy = formy
    if ((opphase = 1) or (opphase = 2)) then
      ux = (oprvx - (3 * sidedir))
      uy = oprvy
    end if
    if (homeemerg <> 0) then
      if (homeenid <> 0) then
        ux = (homeenx - (3 * sidedir))
        uy = homeeny
      end if
    end if
    if (ux < 4) then
      ux = 4
    end if
    if (ux > (mapdim - 4)) then
      ux = (mapdim - 4)
    end if
    i = 0
    while (i < clcnt)
      id = clerics(i)
      k = obsindexof(id)
      if (k >= 0) then
        if (obsowner(k) = selfseat) then
          call actorready(id)
          if (subflag <> 0) then
            flag = 0
            if (unitholdfire(id) = 0) then
              res = setholdfire(id, 1)
              flag = 1
            end if
            if (unitautoheal(id) = 0) then
              res = setautoheal(id, 1)
              flag = 1
            end if
            if (unitselfpreservation(id) = 0) then
              res = setselfpreservation(id, 1)
              flag = 1
            end if
            aux1 = clerics((24 + i))
            if (researchlevel(4) > 0) then
              if (aux1 >= 94) then
                if (unitautoraise(id) = 0) then
                  res = setautoraise(id, 1)
                  flag = 1
                end if
              end if
              if (aux1 < 78) then
                if (unitautoraise(id) <> 0) then
                  res = setautoraise(id, 0)
                  flag = 1
                end if
              end if
            end if
            if (flag = 0) then
              if (((sweepmode <> 0) or (opphase = 4)) or (nowtick >= 16500)) then
                if (researchlevel(5) > 0) then
                  if (sweepx > 0) then
                    if (nowtick >= (lastdvtick + 64)) then
                      if (aux1 >= (spellmanacost(1) + 25)) then
                        tx = (sweepx - (5 * sidedir))
                        ty = sweepy
                        if (sweepoff = 1) then
                          tx = (sweepx + (5 * sidedir))
                        end if
                        if (sweepoff = 2) then
                          tx = sweepx
                          ty = (sweepy + 5)
                        end if
                        if (sweepoff = 3) then
                          tx = sweepx
                          ty = (sweepy - 5)
                        end if
                        if (tx < 4) then
                          tx = 4
                        end if
                        if (tx > (mapdim - 4)) then
                          tx = (mapdim - 4)
                        end if
                        if (ty < 4) then
                          ty = 4
                        end if
                        if (ty > (mapdim - 4)) then
                          ty = (mapdim - 4)
                        end if
                        if (cancast(id, 1, tx, ty) <> 0) then
                          res = castspell(id, 1, tx, ty)
                          lastdvtick = nowtick
                          sweepoff = ((sweepoff + 1) mod 4)
                          flag = 1
                        end if
                      end if
                    end if
                  end if
                end if
              end if
            end if
            if (flag = 0) then
              if (actmoves < 14) then
                tx = ux
                ty = (uy + (((i mod 3) - 1) * 3))
                if (((((i = 0) and (leadcatx > 0)) and (homeemerg = 0)) and (opphase >= 3)) and (distance(leadcatx, leadcaty, formx, formy) <= 16)) then
                  tx = (leadcatx - (2 * sidedir))
                  ty = leadcaty
                else
                  if (i >= 2) then
                    if (aux1 >= 94) then
                      if (corpcnt > 0) then
                        j = (i mod corpcnt)
                        aux2 = (corpxy(j) \ 256)
                        aux3 = (corpxy(j) mod 256)
                        if (distance(aux2, aux3, ux, uy) <= 10) then
                          tx = aux2
                          ty = aux3
                        end if
                      end if
                    end if
                  end if
                end if
                if (tx < 4) then
                  tx = 4
                end if
                if (tx > (mapdim - 4)) then
                  tx = (mapdim - 4)
                end if
                if (ty < 4) then
                  ty = 4
                end if
                if (ty > (mapdim - 4)) then
                  ty = (mapdim - 4)
                end if
                if (distance(obsx(k), obsy(k), tx, ty) > 4) then
                  res = moveunit(id, tx, ty)
                  actmoves = (actmoves + 1)
                  flag = 1
                end if
              end if
            end if
            if (flag <> 0) then
              call setactorcd(id, 18)
            end if
          end if
        end if
      end if
      i = (i + 1)
    wend
  end if
end if
if (macromode = 0) then
  if (catlistcnt > 0) then
    projcachecnt = 0
    aux3 = projectilecount()
    if (aux3 > 0) then
      if (projcursor >= aux3) then
        projcursor = 0
      end if
      cnt = 0
      bestidx = 24
      if (aux3 < bestidx) then
        bestidx = aux3
      end if
      while (cnt < bestidx)
        j = projcursor
        projcursor = (projcursor + 1)
        if (projcursor >= aux3) then
          projcursor = 0
        end if
        if (projectilekind(j) = 3) then
          if (projcachecnt < 24) then
            key = (projcachecnt * 8)
            tx = projectileticksleft(j)
            projcache(key) = 3
            projcache((key + 1)) = projectileowner(j)
            projcache((key + 2)) = projectiletargetid(j)
            projcache((key + 3)) = ((projectiletargetx(j) * 256) + projectiletargety(j))
            projcache((key + 4)) = ((projectilex(j) * 256) + projectiley(j))
            projcache((key + 5)) = (nowtick + tx)
            projcache((key + 6)) = nowtick
            projcache((key + 7)) = tx
            projcachecnt = (projcachecnt + 1)
          end if
        end if
        cnt = (cnt + 1)
      wend
    end if
    i = 0
    while (i < 12)
      id = catid(i)
      k = catobs(i)
      if (id <> 0) then
        if (k >= 0) then
          ux = obsx(k)
          uy = obsy(k)
          if (catphase(i) = 1) then
            costg = (nowtick - catfired(i))
            if (costg >= (16 + estdelay)) then
              if (cataimxy(i) > 0) then
                tx = (cataimxy(i) \ 256)
                ty = (cataimxy(i) mod 256)
                aux1 = cattgt(i)
                j = 0
                aux2 = 0
                best = 0
                while ((j < projcachecnt) and (aux2 = 0))
                  key = (j * 8)
                  if (projcache((key + 1)) = selfseat) then
                    flag = 0
                    if ((aux1 <> 0) and (projcache((key + 2)) = aux1)) then
                      flag = 1
                    else
                      if (projcache((key + 2)) = 0) then
                        costw = projcache((key + 3))
                        costf = projcache((key + 4))
                        if (distance((costw \ 256), (costw mod 256), tx, ty) <= 2) then
                          if (distance((costf \ 256), (costf mod 256), ux, uy) <= 10) then
                            flag = 1
                          end if
                        end if
                      end if
                    end if
                    if (flag <> 0) then
                      costw = ((nowtick + projcache((key + 7))) + 8)
                      cnt = 0
                      while ((cnt < 12) and (flag <> 0))
                        if (cnt <> i) then
                          if (catid(cnt) <> 0) then
                            if (catphase(cnt) = 2) then
                              if (cattgt(cnt) = aux1) then
                                bestidx = (catimpact(cnt) - costw)
                                if (bestidx < 0) then
                                  bestidx = (0 - bestidx)
                                end if
                                if (bestidx <= 3) then
                                  flag = 0
                                end if
                              end if
                            end if
                          end if
                        end if
                        cnt = (cnt + 1)
                      wend
                    end if
                    if (flag <> 0) then
                      aux2 = 1
                      best = projcache((key + 7))
                    end if
                  end if
                  j = (j + 1)
                wend
                if (aux2 <> 0) then
                  catphase(i) = 2
                  catimpact(i) = ((nowtick + best) + 8)
                  if (ecatcnt > 0) then
                    if (actmoves < 18) then
                      ty = (uy + ((((i mod 2) * 2) - 1) * 2))
                      if (ty > 3) then
                        if (ty < (mapdim - 3)) then
                          res = moveunit(id, ux, ty)
                          actmoves = (actmoves + 1)
                          call setactorcd(id, 24)
                        end if
                      end if
                    end if
                  end if
                else
                  if ((costg >= (46 + (estdelay * 2))) or (obsfailed(k) <> 0)) then
                    catphase(i) = 0
                    cattgt(i) = 0
                    cataimxy(i) = 0
                  end if
                end if
              end if
            end if
          end if
          if (catphase(i) = 2) then
            if (nowtick >= catimpact(i)) then
              cattgt(i) = 0
              cataimxy(i) = 0
              catphase(i) = 3
            end if
          end if
          if (catphase(i) = 3) then
            if ((nowtick - catfired(i)) >= 136) then
              catphase(i) = 0
            end if
          end if
          if (catphase(i) <> 1) then
            call actorready(id)
            if (subflag <> 0) then
              flag = 0
              if (clcnt > 0) then
                if ((obshp(k) * 100) < (obsmaxhp(k) * 70)) then
                  best = 999
                  bestidx = (-1)
                  j = 0
                  while (j < clcnt)
                    tx = (clerics((12 + j)) \ 256)
                    ty = (clerics((12 + j)) mod 256)
                    dist = distance(ux, uy, tx, ty)
                    if (dist < best) then
                      if (dist <= 14) then
                        best = dist
                        bestidx = j
                      end if
                    end if
                    j = (j + 1)
                  wend
                  if (bestidx >= 0) then
                    if (best > 6) then
                      if (actmoves < 18) then
                        tx = (clerics((12 + bestidx)) \ 256)
                        ty = (clerics((12 + bestidx)) mod 256)
                        res = moveunit(id, tx, ty)
                        actmoves = (actmoves + 1)
                        call setactorcd(id, 24)
                        flag = 1
                      end if
                    end if
                  end if
                end if
              end if
              if (flag = 0) then
                if (catphase(i) = 0) then
                  if (actatks < 8) then
                    if (ecatcnt > 0) then
                      best = 9999
                      bestid = 0
                      bestidx = 0
                      j = 0
                      while (j < ecatcnt)
                        aux1 = enemycats(j)
                        tx = (enemycats((12 + j)) \ 256)
                        ty = (enemycats((12 + j)) mod 256)
                        costg = (tx - ux)
                        costw = (ty - uy)
                        dist = ((costg * costg) + (costw * costw))
                        if (dist >= 16) then
                          if (dist <= 64) then
                            if (dist < best) then
                              aux2 = 0
                              cnt = 0
                              while ((cnt < 12) and (aux2 = 0))
                                if (cnt <> i) then
                                  if (catid(cnt) <> 0) then
                                    if (cattgt(cnt) = aux1) then
                                      if ((catphase(cnt) = 1) or (catphase(cnt) = 2)) then
                                        aux2 = 1
                                      end if
                                    end if
                                  end if
                                end if
                                cnt = (cnt + 1)
                              wend
                              cnt = 0
                              while ((cnt < projcachecnt) and (aux2 = 0))
                                key = (cnt * 8)
                                if (relation(projcache((key + 1))) <> 2) then
                                  if (projcache((key + 2)) = aux1) then
                                    aux2 = 1
                                  else
                                    costf = projcache((key + 3))
                                    if (distance((costf \ 256), (costf mod 256), tx, ty) <= 2) then
                                      aux2 = 1
                                    end if
                                  end if
                                end if
                                cnt = (cnt + 1)
                              wend
                              if (aux2 = 0) then
                                best = dist
                                bestid = aux1
                                bestidx = ((tx * 256) + ty)
                              end if
                            end if
                          end if
                        end if
                        j = (j + 1)
                      wend
                      if (bestid <> 0) then
                        res = attackunit(id, bestid)
                        cattgt(i) = bestid
                        cataimxy(i) = bestidx
                        catfired(i) = nowtick
                        catimpact(i) = (nowtick + 72)
                        catphase(i) = 1
                        actatks = (actatks + 1)
                        call setactorcd(id, 28)
                        flag = 1
                      end if
                    end if
                    if (flag = 0) then
                      if (eclcnt > 0) then
                        best = 9999
                        bestid = 0
                        bestidx = 0
                        j = 0
                        while (j < eclcnt)
                          aux1 = enemyclerics(j)
                          tx = (enemyclerics((12 + j)) \ 256)
                          ty = (enemyclerics((12 + j)) mod 256)
                          costg = (tx - ux)
                          costw = (ty - uy)
                          dist = ((costg * costg) + (costw * costw))
                          if (dist >= 16) then
                            if (dist <= 64) then
                              if (dist < best) then
                                aux2 = 0
                                cnt = 0
                                while ((cnt < 12) and (aux2 = 0))
                                  if (cnt <> i) then
                                    if (catid(cnt) <> 0) then
                                      if (cattgt(cnt) = aux1) then
                                        if ((catphase(cnt) = 1) or (catphase(cnt) = 2)) then
                                          aux2 = 1
                                        end if
                                      end if
                                    end if
                                  end if
                                  cnt = (cnt + 1)
                                wend
                                if (aux2 = 0) then
                                  best = dist
                                  bestid = aux1
                                  bestidx = ((tx * 256) + ty)
                                end if
                              end if
                            end if
                          end if
                          j = (j + 1)
                        wend
                        if (bestid <> 0) then
                          res = attackunit(id, bestid)
                          cattgt(i) = bestid
                          cataimxy(i) = bestidx
                          catfired(i) = nowtick
                          catimpact(i) = (nowtick + 72)
                          catphase(i) = 1
                          actatks = (actatks + 1)
                          call setactorcd(id, 28)
                          flag = 1
                        end if
                      end if
                    end if
                    if (flag = 0) then
                      if (entwrid <> 0) then
                        costg = (entwrx - ux)
                        costw = (entwry - uy)
                        dist = ((costg * costg) + (costw * costw))
                        if (dist >= 16) then
                          if (dist <= 75) then
                            res = attackunit(id, entwrid)
                            cattgt(i) = entwrid
                            cataimxy(i) = ((entwrx * 256) + entwry)
                            catfired(i) = nowtick
                            catimpact(i) = (nowtick + 72)
                            catphase(i) = 1
                            actatks = (actatks + 1)
                            call setactorcd(id, 28)
                            flag = 1
                          end if
                        end if
                      end if
                    end if
                    if (flag = 0) then
                      if (visenhallid <> 0) then
                        costg = (visenhallx - ux)
                        costw = (visenhally - uy)
                        dist = ((costg * costg) + (costw * costw))
                        if (dist >= 16) then
                          if (dist <= 85) then
                            res = attackunit(id, visenhallid)
                            cattgt(i) = visenhallid
                            cataimxy(i) = ((visenhallx * 256) + visenhally)
                            catfired(i) = nowtick
                            catimpact(i) = (nowtick + 72)
                            catphase(i) = 1
                            actatks = (actatks + 1)
                            call setactorcd(id, 28)
                            flag = 1
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
              end if
              if (flag = 0) then
                if (actmoves < 18) then
                  tx = (stagex - (3 * sidedir))
                  ty = (stagey + (((i mod 3) - 1) * 3))
                  if ((homeemerg <> 0) and (homeenid <> 0)) then
                    tx = (homeenx - (6 * sidedir))
                    ty = (homeeny + (((i mod 3) - 1) * 3))
                  else
                    if ((opphase = 1) or (opphase = 2)) then
                      tx = (oprvx - (4 * sidedir))
                      ty = (oprvy + (((i mod 3) - 1) * 3))
                    end if
                    if (opphase >= 3) then
                      if ((sweepmode <> 0) and (sweepx > 0)) then
                        tx = sweepx
                        ty = sweepy
                      else
                        aux1 = 0
                        costg = atkx
                        costw = atky
                        if ((entwrid <> 0) and (distance(formx, formy, entwrx, entwry) <= 18)) then
                          costg = entwrx
                          costw = entwry
                          aux1 = 1
                        end if
                        if (((aux1 = 0) and (visenhallid <> 0)) and (distance(formx, formy, visenhallx, visenhally) <= 18)) then
                          costg = visenhallx
                          costw = visenhally
                          aux1 = 1
                        end if
                        if ((aux1 = 0) and (distance(formx, formy, atkx, atky) <= 18)) then
                          aux1 = 1
                        end if
                        best = (formx - costg)
                        cnt = (formy - costw)
                        costf = best
                        if (costf < 0) then
                          costf = (0 - costf)
                        end if
                        bestidx = cnt
                        if (bestidx < 0) then
                          bestidx = (0 - bestidx)
                        end if
                        if (bestidx > costf) then
                          costf = bestidx
                        end if
                        if (costf < 2) then
                          best = (0 - (sidedir * 7))
                          cnt = 0
                          costf = 7
                        end if
                        if (aux1 <> 0) then
                          tx = (costg + ((best * 7) \ costf))
                          ty = (costw + ((cnt * 7) \ costf))
                        else
                          tx = (formx + ((best * 4) \ costf))
                          ty = (formy + ((cnt * 4) \ costf))
                        end if
                        bestidx = (((i mod 3) - 1) * 2)
                        tx = (tx - ((cnt * bestidx) \ costf))
                        ty = (ty + ((best * bestidx) \ costf))
                      end if
                    end if
                  end if
                  if (tx < 4) then
                    tx = 4
                  end if
                  if (tx > (mapdim - 4)) then
                    tx = (mapdim - 4)
                  end if
                  if (ty < 4) then
                    ty = 4
                  end if
                  if (ty > (mapdim - 4)) then
                    ty = (mapdim - 4)
                  end if
                  key = (id mod 512)
                  aux1 = ((tx * 256) + ty)
                  if ((obsidle(k) <> 0) or (ordtag(key) <> aux1)) then
                    if (catphase(i) = 3) then
                      res = moveunit(id, tx, ty)
                    else
                      res = attackmove(id, tx, ty)
                    end if
                    ordtag(key) = aux1
                    actmoves = (actmoves + 1)
                    call setactorcd(id, 24)
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
      i = (i + 1)
    wend
  end if
end if
if (macromode = 0) then
  earlyraidactive = 0
  if ((seatrole = 0) or (seatrole = 2)) then
    if (nowtick >= 4320) then
      if (nowtick < 6000) then
        if (homeemerg = 0) then
          if (homeenstr = 0) then
            if (proxyid = 0) then
              if (helplane < 0) then
                if (armycnt >= 8) then
                  earlyraidactive = 1
                  k = (enemyoffset + seatrole)
                  earlyraidx = (enhx(k) - (14 * sidedir))
                  earlyraidy = enhy(k)
                  if (earlyraidx < 8) then
                    earlyraidx = 8
                  end if
                  if (earlyraidx > (mapdim - 8)) then
                    earlyraidx = (mapdim - 8)
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  flag = 0
  if (knightswing <> 0) then
    if (knightcnt >= 3) then
      if (researchlevel(3) >= 1) then
        if (homeemerg = 0) then
          if ((homeenstr = 0) or (homedefstr >= defneedstr)) then
            if (((nowtick <= encrosseduntil) or (opphase >= 3)) or (nowtick >= 7200)) then
              flag = 1
            end if
          end if
        end if
      end if
    end if
  end if
  if (flag <> 0) then
    if ((raidgoalx = 0) or (nowtick >= raiduntil)) then
      raiduntil = (nowtick + 300)
      raidlane = 2
      if (focuslane = 2) then
        raidlane = 0
      end if
      k = (enemyoffset + raidlane)
      raidgoalx = (enhx(k) - (18 * sidedir))
      raidgoaly = enhy(k)
      if (raidgoalx < 10) then
        raidgoalx = 10
      end if
      if (raidgoalx > (mapdim - 10)) then
        raidgoalx = (mapdim - 10)
      end if
    end if
  end if
  if (((nowtick mod 2) = 0) and (((((earlyraidactive <> 0) or (earlyraidcnt > 0)) or (flag <> 0)) or (raidercnt > 0)) or (knightcnt > 0))) then
    i = ownbuildings
    cnt = (i + ownunits)
    while (i < cnt)
      osub = obssub(i)
      if (((osub = 1) or (osub = 2)) or (osub = 4)) then
        id = obsid(i)
        key = (id mod 512)
        if ((osub = 1) or (osub = 2)) then
          if (earlyraidactive <> 0) then
            aux2 = 2
            if (armycnt >= 11) then
              aux2 = 3
            end if
            if (unitrole(key) = 0) then
              if (id <> scoutid) then
                if (earlyraidcnt < aux2) then
                  if ((armycnt - earlyraidcnt) >= 6) then
                    if ((obshp(i) * 100) >= (obsmaxhp(i) * 70)) then
                      unitrole(key) = 5
                      earlyraidcnt = (earlyraidcnt + 1)
                    end if
                  end if
                end if
              end if
            end if
          else
            if (unitrole(key) = 5) then
              unitrole(key) = 0
            end if
          end if
          if (unitrole(key) = 5) then
            call actorready(id)
            if (subflag <> 0) then
              ux = obsx(i)
              uy = obsy(i)
              aux1 = 0
              if ((obshp(i) * 100) < (obsmaxhp(i) * 45)) then
                if (actmoves < 18) then
                  res = moveunit(id, (starthx + (12 * sidedir)), starthy)
                  actmoves = (actmoves + 1)
                  call setactorcd(id, 24)
                  aux1 = 1
                end if
              end if
              if (aux1 = 0) then
                if (eraidcnt > 0) then
                  if (actatks < 10) then
                    best = 999
                    bestid = 0
                    j = 0
                    while (j < eraidcnt)
                      tx = (raidtargets((16 + j)) \ 256)
                      ty = (raidtargets((16 + j)) mod 256)
                      dist = distance(ux, uy, tx, ty)
                      if (dist <= 16) then
                        if (dist < best) then
                          best = dist
                          bestid = raidtargets(j)
                        end if
                      end if
                      j = (j + 1)
                    wend
                    if (bestid <> 0) then
                      res = attackunit(id, bestid)
                      actatks = (actatks + 1)
                      call setactorcd(id, 18)
                      aux1 = 1
                    end if
                  end if
                end if
              end if
              if (aux1 = 0) then
                if (actmoves < 18) then
                  tx = earlyraidx
                  ty = earlyraidy
                  if (distance(ux, uy, tx, ty) <= 7) then
                    k = (enemyoffset + seatrole)
                    tx = (enhx(k) - (4 * sidedir))
                    ty = enhy(k)
                  end if
                  aux2 = ((tx * 256) + ty)
                  if ((obsidle(i) <> 0) or (ordtag(key) <> aux2)) then
                    res = attackmove(id, tx, ty)
                    ordtag(key) = aux2
                    actmoves = (actmoves + 1)
                    call setactorcd(id, 24)
                  end if
                end if
              end if
            end if
          end if
        end if
        if (osub = 4) then
          if (flag <> 0) then
            unitrole(key) = 3
          else
            if (unitrole(key) = 3) then
              unitrole(key) = 0
            end if
          end if
          if (unitrole(key) = 3) then
            call actorready(id)
            if (subflag <> 0) then
              ux = obsx(i)
              uy = obsy(i)
              aux1 = 0
              if (unitfireonmove(id) = 0) then
                res = setfireonmove(id, 1)
                call setactorcd(id, (estdelay + 6))
                aux1 = 1
              end if
              if (aux1 = 0) then
                if (actmoves < 16) then
                  if ((obshp(i) * 100) < (obsmaxhp(i) * 65)) then
                    tx = (starthx + (10 * sidedir))
                    ty = starthy
                    if (clcnt > 0) then
                      tx = (clerics(12) \ 256)
                      ty = (clerics(12) mod 256)
                    end if
                    res = moveunit(id, tx, ty)
                    actmoves = (actmoves + 1)
                    call setactorcd(id, 24)
                    aux1 = 1
                  end if
                end if
              end if
              if (aux1 = 0) then
                if (esoldcnt > 0) then
                  if (actmoves < 16) then
                    j = 0
                    aux2 = 0
                    while ((j < esoldcnt) and (aux2 = 0))
                      tx = (esoldxy(j) \ 256)
                      ty = (esoldxy(j) mod 256)
                      if (distance(ux, uy, tx, ty) <= 4) then
                        aux2 = 1
                      end if
                      j = (j + 1)
                    wend
                    if (aux2 <> 0) then
                      tx = (ux - (3 * sidedir))
                      ty = (uy + 6)
                      if (uy > (mapdim \ 2)) then
                        ty = (uy - 6)
                      end if
                      if (tx < 4) then
                        tx = 4
                      end if
                      if (tx > (mapdim - 4)) then
                        tx = (mapdim - 4)
                      end if
                      if (ty < 4) then
                        ty = 4
                      end if
                      if (ty > (mapdim - 4)) then
                        ty = (mapdim - 4)
                      end if
                      res = moveunit(id, tx, ty)
                      actmoves = (actmoves + 1)
                      call setactorcd(id, 14)
                      aux1 = 1
                    end if
                  end if
                end if
              end if
              if (aux1 = 0) then
                if ((eclcnt > 0) or (ecatcnt > 0)) then
                  if (actatks < 10) then
                    best = 9999
                    bestid = 0
                    j = 0
                    while (j < eclcnt)
                      tx = (enemyclerics((12 + j)) \ 256)
                      ty = (enemyclerics((12 + j)) mod 256)
                      dist = distance(ux, uy, tx, ty)
                      if (dist <= 24) then
                        costg = ((dist * 2) + (enemyclerics((24 + j)) \ 10))
                        aux2 = ((ux + tx) \ 2)
                        aux3 = ((uy + ty) \ 2)
                        k = 0
                        while (k < esoldcnt)
                          if (distance(aux2, aux3, (esoldxy(k) \ 256), (esoldxy(k) mod 256)) <= 3) then
                            costg = (costg + 40)
                          end if
                          k = (k + 1)
                        wend
                        if (costg < best) then
                          best = costg
                          bestid = enemyclerics(j)
                        end if
                      end if
                      j = (j + 1)
                    wend
                    j = 0
                    while (j < ecatcnt)
                      tx = (enemycats((12 + j)) \ 256)
                      ty = (enemycats((12 + j)) mod 256)
                      dist = distance(ux, uy, tx, ty)
                      if (dist <= 24) then
                        costg = (dist * 2)
                        aux2 = ((ux + tx) \ 2)
                        aux3 = ((uy + ty) \ 2)
                        k = 0
                        while (k < esoldcnt)
                          if (distance(aux2, aux3, (esoldxy(k) \ 256), (esoldxy(k) mod 256)) <= 3) then
                            costg = (costg + 40)
                          end if
                          k = (k + 1)
                        wend
                        if (costg < best) then
                          best = costg
                          bestid = enemycats(j)
                        end if
                      end if
                      j = (j + 1)
                    wend
                    if (bestid <> 0) then
                      if (best < 70) then
                        res = attackunit(id, bestid)
                        actatks = (actatks + 1)
                        call setactorcd(id, 18)
                        aux1 = 1
                      end if
                    end if
                  end if
                end if
              end if
              if (aux1 = 0) then
                if (eraidcnt > 0) then
                  if (actatks < 10) then
                    best = 999
                    bestid = 0
                    j = 0
                    while (j < eraidcnt)
                      tx = (raidtargets((16 + j)) \ 256)
                      ty = (raidtargets((16 + j)) mod 256)
                      dist = distance(ux, uy, tx, ty)
                      if (dist <= 24) then
                        if (dist < best) then
                          best = dist
                          bestid = raidtargets(j)
                        end if
                      end if
                      j = (j + 1)
                    wend
                    if (bestid <> 0) then
                      res = attackunit(id, bestid)
                      actatks = (actatks + 1)
                      call setactorcd(id, 18)
                      aux1 = 1
                    end if
                  end if
                end if
              end if
              if (aux1 = 0) then
                if (actmoves < 16) then
                  if (raidgoalx > 0) then
                    if (distance(ux, uy, raidgoalx, raidgoaly) > 8) then
                      res = moveunit(id, raidgoalx, raidgoaly)
                      actmoves = (actmoves + 1)
                      call setactorcd(id, 24)
                    else
                      raiduntil = nowtick
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
      i = (i + 1)
    wend
  end if
end if
if (macromode = 0) then
  if (scoutid <> 0) then
    if (obsindexof(scoutid) < 0) then
      scoutid = 0
    end if
  end if
  if (scoutid = 0) then
    if (nowtick >= 2600) then
      if (armycnt >= 6) then
        i = ownbuildings
        cnt = (i + ownunits)
        while ((i < cnt) and (scoutid = 0))
          osub = obssub(i)
          if (osub = 1) then
            id = obsid(i)
            key = (id mod 512)
            if (unitrole(key) = 0) then
              scoutid = id
              unitrole(key) = 4
            end if
          end if
          i = (i + 1)
        wend
      end if
    end if
  end if
  if (minecnt > 0) then
    flag = 0
    if ((sweepx = 0) or ((nowtick - sweepsince) > 900)) then
      flag = 1
    else
      if (sweepidx >= 0) then
        if (sweepidx < minecnt) then
          if (minevisit(sweepidx) >= sweepsince) then
            if ((nowtick - sweepsince) > 48) then
              flag = 1
            end if
          end if
        end if
      end if
    end if
    if (flag <> 0) then
      call picknextsweepmine()
    end if
  end if
  flag = 0
  tx = stagex
  ty = stagey
  sweepmode = 1
  k = 0
  while (k < 3)
    j = (enemyoffset + k)
    if (enlive(j) <> 0) then
      if (encleared(j) = 0) then
        sweepmode = 0
      end if
    end if
    k = (k + 1)
  wend
  bestidx = (-1)
  k = 0
  while (k < ehcnt)
    if (enemyhalls((96 + k)) <> 0) then
      sweepmode = 0
      if ((bestidx < 0) or (enemyhalls((24 + k)) = focusenemy)) then
        bestidx = k
      end if
    end if
    k = (k + 1)
  wend
  if ((((homeemerg <> 0) or (proxyid <> 0)) or ((homeenstr > 0) and (homedefstr < defneedstr))) or ((homeencnt > 0) and (opphase < 3))) then
    flag = 1
    if (proxyid <> 0) then
      tx = proxyx
      ty = proxyy
    else
      tx = homeenx
      ty = homeeny
    end if
  end if
  if (flag = 0) then
    if (armycnt >= 6) then
      if (armycnt < 44) then
        aux1 = 24
        if (armycnt >= 34) then
          aux1 = 44
        end if
        if (enlivecnt <= 2) then
          aux1 = 52
        end if
        if (helplane >= 0) then
          if (helplane <> seatrole) then
            if (helpx > 0) then
              if (nowtick < 17500) then
                if ((enlivecnt >= 3) or (armycnt < 26)) then
                  if ((opphase < 3) or (distance(formx, formy, atkx, atky) > aux1)) then
                    flag = 2
                    tx = helpx
                    ty = helpy
                  end if
                end if
              end if
            end if
          end if
        end if
        if (flag = 0) then
          if (seatrole = 1) then
            if (allytgtid <> 0) then
              if (allytgtx > 0) then
                if (nowtick < 15000) then
                  if ((enlivecnt >= 3) or (armycnt < 26)) then
                    if ((opphase < 3) or (distance(formx, formy, atkx, atky) > aux1)) then
                      if (((sidedir = 1) and (allytgtx < (mapdim \ 2))) or ((sidedir = (-1)) and (allytgtx > (mapdim \ 2)))) then
                        flag = 2
                        tx = allytgtx
                        ty = allytgty
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
  end if
  if (flag = 0) then
    if (opphase = 4) then
      if (armycnt >= 5) then
        flag = 5
        if (visenhallid <> 0) then
          tx = visenhallx
          ty = visenhally
        else
          if (eraidcnt > 0) then
            tx = (raidtargets(16) \ 256)
            ty = (raidtargets(16) mod 256)
          else
            tx = (atkx - (12 * sidedir))
            ty = atky
          end if
        end if
      end if
    end if
  end if
  if (flag = 0) then
    if (visenhallid <> 0) then
      if (opphase >= 3) then
        if (armycnt >= 6) then
          if ((enlivecnt <= 1) or (distance(armycx, armycy, visenhallx, visenhally) <= 52)) then
            flag = 3
            tx = visenhallx
            ty = visenhally
          end if
        end if
      end if
    end if
    if (flag = 0) then
      if (visenbldid <> 0) then
        if (opphase >= 3) then
          if (armycnt >= 5) then
            if (((sweepmode <> 0) or ((enlivecnt <= 2) and (distance(armycx, armycy, visenbldx, visenbldy) <= 32))) or ((enlivecnt <= 1) and ((tilevisible(atkx, atky) <> 0) or (nowtick >= 16500)))) then
              flag = 3
              tx = visenbldx
              ty = visenbldy
            end if
          end if
        end if
      end if
    end if
    if (flag = 0) then
      if (sweepmode <> 0) then
        if (armycnt >= 5) then
          flag = 4
          tx = sweepx
          ty = sweepy
        end if
      end if
    end if
    if (flag = 0) then
      if ((opphase = 1) or (opphase = 2)) then
        if (armycnt >= 5) then
          flag = 3
          tx = oprvx
          ty = oprvy
        end if
      end if
    end if
    if (flag = 0) then
      if ((opphase >= 3) or (foodused >= (unitcap - 12))) then
        if ((armycnt >= 6) or (nowtick >= 7200)) then
          flag = 3
          tx = atkx
          ty = atky
        end if
      end if
    end if
  end if
  if (flag = 1) then
    if (nowtick < 5500) then
      if (armycnt < (homeencnt + 1)) then
        if (peoncnt >= 5) then
          cnt = 0
          i = ownbuildings
          j = (i + ownunits)
          while ((i < j) and (cnt < 4))
            if (obssub(i) = 0) then
              if (obscarrying(i) = 0) then
                if (obsstate(i) <> 5) then
                  id = obsid(i)
                  call actorready(id)
                  if (subflag <> 0) then
                    if (distance(obsx(i), obsy(i), tx, ty) <= 18) then
                      if (proxyid <> 0) then
                        res = attackunit(id, proxyid)
                      else
                        res = attackmove(id, tx, ty)
                      end if
                      call setactorcd(id, 24)
                      cnt = (cnt + 1)
                    end if
                  end if
                end if
              end if
            end if
            i = (i + 1)
          wend
        end if
      end if
    end if
  end if
  if (scoutid <> 0) then
    if (sweepx > 0) then
      if (actmoves < 14) then
        k = obsindexof(scoutid)
        if (k >= 0) then
          call actorready(scoutid)
          if (subflag <> 0) then
            costg = (sweepx - (5 * sidedir))
            costw = sweepy
            if (sweepidx >= 0) then
              if (sweepidx < minecnt) then
                aux1 = minevisit((48 + sweepidx))
                if (((aux1 and 2) <> 0) and ((aux1 and 4) = 0)) then
                  costg = (sweepx + (5 * sidedir))
                else
                  if (((aux1 and 2) <> 0) and ((aux1 and 8) = 0)) then
                    costg = sweepx
                    costw = (sweepy + 5)
                  end if
                end if
              end if
            end if
            if (costg < 4) then
              costg = 4
            end if
            if (costg > (mapdim - 4)) then
              costg = (mapdim - 4)
            end if
            if (costw < 4) then
              costw = 4
            end if
            if (costw > (mapdim - 4)) then
              costw = (mapdim - 4)
            end if
            if ((obsidle(k) <> 0) or (distance(obsx(k), obsy(k), costg, costw) > 5)) then
              res = attackmove(scoutid, costg, costw)
              actmoves = (actmoves + 1)
              call setactorcd(scoutid, 30)
            end if
          end if
        end if
      end if
    end if
  end if
  if (archcnt >= 4) then
    i = 0
    while (i < 12)
      id = rangedstate(i)
      if (id <> 0) then
        k = obsindexof(id)
        aux1 = 0
        if (k < 0) then
          aux1 = 1
        else
          key = (id mod 512)
          if ((((obssub(k) <> 2) or (unitrole(key) = 1)) or (unitrole(key) = 2)) or (unitrole(key) = 5)) then
            aux1 = 1
          end if
        end if
        if (aux1 <> 0) then
          rangedstate(i) = 0
          rangedstate((12 + i)) = 0
          rangedstate((24 + i)) = 0
        else
          if (nowtick >= rangedstate((24 + i))) then
            rangedstate((12 + i)) = 0
          end if
        end if
      end if
      i = (i + 1)
    wend
    if ((eclcnt > 0) and (homeemerg = 0)) then
      costf = (2 + researchlevel(0))
      if (costf < 2) then
        costf = 2
      end if
      i = 0
      while (i < 12)
        if (((i mod 3) = (nowtick mod 3)) and (actatks < 10)) then
          id = rangedstate(i)
          if (id <> 0) then
            k = obsindexof(id)
            if (k >= 0) then
              aux1 = 0
              if (rangedstate((12 + i)) <> 0) then
                if (nowtick < rangedstate((24 + i))) then
                  if (obsindexof(rangedstate((12 + i))) >= 0) then
                    aux1 = 1
                  end if
                end if
              end if
              if (aux1 = 0) then
                call actorready(id)
                if (subflag <> 0) then
                  ux = obsx(k)
                  uy = obsy(k)
                  best = 999999
                  bestid = 0
                  j = 0
                  while (j < eclcnt)
                    aux3 = enemyclerics(j)
                    costg = ((enemyclerics((12 + j)) \ 256) - ux)
                    costw = ((enemyclerics((12 + j)) mod 256) - uy)
                    dist = ((costg * costg) + (costw * costw))
                    if (dist <= 20) then
                      cnt = 0
                      bestidx = 0
                      while (bestidx < 12)
                        if (rangedstate((12 + bestidx)) = aux3) then
                          if (rangedstate((24 + bestidx)) > nowtick) then
                            cnt = (cnt + 1)
                          end if
                        end if
                        bestidx = (bestidx + 1)
                      wend
                      if (cnt < (((enemyclerics((24 + j)) + costf) \ costf) + 2)) then
                        bestidx = ((enemyclerics((24 + j)) * 4) + dist)
                        if (bestidx < best) then
                          best = bestidx
                          bestid = aux3
                        end if
                      end if
                    end if
                    j = (j + 1)
                  wend
                  if (bestid <> 0) then
                    res = attackunit(id, bestid)
                    rangedstate((12 + i)) = bestid
                    rangedstate((24 + i)) = ((nowtick + 22) + estdelay)
                    actatks = (actatks + 1)
                    call setactorcd(id, (20 + estdelay))
                  end if
                end if
              end if
            end if
          end if
        end if
        i = (i + 1)
      wend
    end if
  end if
  aux1 = ownbuildings
  aux2 = ownunits
  if (aux2 > 0) then
    if (combatcursor >= aux2) then
      combatcursor = 0
    end if
    bestidx = 0
    while ((bestidx < 26) and (bestidx < aux2))
      i = (aux1 + combatcursor)
      combatcursor = (combatcursor + 1)
      if (combatcursor >= aux2) then
        combatcursor = 0
      end if
      bestidx = (bestidx + 1)
      osub = obssub(i)
      if (osub <> 0) then
        if (osub <> 5) then
          if (osub <> 6) then
            id = obsid(i)
            if (id <> scoutid) then
              key = (id mod 512)
              k = unitrole(key)
              if ((k <> 3) and (k <> 5)) then
                ux = obsx(i)
                uy = obsy(i)
                aux3 = 0
                if (osub = 4) then
                  call actorready(id)
                  if (subflag <> 0) then
                    if (unitfireonmove(id) = 0) then
                      res = setfireonmove(id, 1)
                      call setactorcd(id, 10)
                      aux3 = 1
                    end if
                  end if
                end if
                if (osub = 2) then
                  if (k = 0) then
                    if (archcnt >= 4) then
                      j = 0
                      costg = 0
                      costw = (-1)
                      while ((j < 12) and (costg = 0))
                        if (rangedstate(j) = id) then
                          costg = 1
                          if (rangedstate((12 + j)) <> 0) then
                            if (nowtick < rangedstate((24 + j))) then
                              aux3 = 1
                            end if
                          end if
                        else
                          if (rangedstate(j) = 0) then
                            if (costw < 0) then
                              costw = j
                            end if
                          end if
                        end if
                        j = (j + 1)
                      wend
                      if (costg = 0) then
                        if (costw >= 0) then
                          rangedstate(costw) = id
                          rangedstate((12 + costw)) = 0
                          rangedstate((24 + costw)) = 0
                        end if
                      end if
                    end if
                  end if
                end if
                costg = 2
                if (osub = 4) then
                  costg = 3
                end if
                if (osub = 8) then
                  costg = 1
                end if
                if (k = 0) then
                  if (worstbaseidx >= 0) then
                    if (((osub = 1) or (osub = 2)) or (osub = 4)) then
                      costf = (worstbaseidx * 16)
                      if (bases((costf + 7)) < bases((costf + 8))) then
                        costw = bases((costf + 1))
                        if (distance(ux, uy, (costw \ 256), (costw mod 256)) <= 38) then
                          unitrole(key) = 1
                          unitrole((512 + key)) = worstbasehall
                          bases((costf + 7)) = (bases((costf + 7)) + costg)
                          homeguardcnt = (homeguardcnt + 1)
                          homeguardstr = (homeguardstr + costg)
                          k = 1
                        end if
                      end if
                    end if
                  end if
                end if
                if (k = 1) then
                  bestid = unitrole((512 + key))
                  costf = (-1)
                  j = 0
                  while ((j < basecnt) and (costf < 0))
                    if (bases((j * 16)) = bestid) then
                      if (bestid <> 0) then
                        costf = (j * 16)
                      end if
                    end if
                    j = (j + 1)
                  wend
                  if (costf < 0) then
                    unitrole(key) = 0
                    unitrole((512 + key)) = 0
                    k = 0
                  else
                    if (bases((costf + 4)) = 0) then
                      if (bases((costf + 13)) = 0) then
                        if (nowtick > bases((costf + 10))) then
                          if ((bases((costf + 7)) > (bases((costf + 8)) + 2)) or (sweepmode <> 0)) then
                            unitrole(key) = 0
                            unitrole((512 + key)) = 0
                            bases((costf + 7)) = (bases((costf + 7)) - costg)
                            k = 0
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
                if (aux3 = 0) then
                  if (clcnt > 0) then
                    if ((osub = 2) or (osub = 4)) then
                      costg = obshp(i)
                      costw = obsmaxhp(i)
                      if (k = 2) then
                        if ((costg * 100) >= (costw * 85)) then
                          unitrole(key) = 0
                          k = 0
                        end if
                      else
                        costf = 35
                        if (osub = 4) then
                          costf = 65
                        end if
                        if ((costg * 100) < (costw * costf)) then
                          best = 999
                          bestid = (-1)
                          j = 0
                          while (j < clcnt)
                            dist = distance(ux, uy, (clerics((12 + j)) \ 256), (clerics((12 + j)) mod 256))
                            if (dist < best) then
                              if (dist <= 14) then
                                best = dist
                                bestid = j
                              end if
                            end if
                            j = (j + 1)
                          wend
                          if (bestid >= 0) then
                            unitrole(key) = 2
                            k = 2
                          end if
                        end if
                      end if
                      if (k = 2) then
                        if (actmoves < 14) then
                          call actorready(id)
                          if (subflag <> 0) then
                            best = 999
                            bestid = (-1)
                            j = 0
                            while (j < clcnt)
                              dist = distance(ux, uy, (clerics((12 + j)) \ 256), (clerics((12 + j)) mod 256))
                              if (dist < best) then
                                if (dist <= 18) then
                                  best = dist
                                  bestid = j
                                end if
                              end if
                              j = (j + 1)
                            wend
                            if (bestid < 0) then
                              unitrole(key) = 0
                              k = 0
                            else
                              if (best > 5) then
                                res = moveunit(id, (clerics((12 + bestid)) \ 256), (clerics((12 + bestid)) mod 256))
                                actmoves = (actmoves + 1)
                                call setactorcd(id, 18)
                                aux3 = 1
                              end if
                            end if
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
                if (aux3 = 0) then
                  if (k = 1) then
                    if (actmoves < 18) then
                      call actorready(id)
                      if (subflag <> 0) then
                        bestid = unitrole((512 + key))
                        costf = (-1)
                        j = 0
                        while ((j < basecnt) and (costf < 0))
                          if (bases((j * 16)) = bestid) then
                            if (bestid <> 0) then
                              costf = (j * 16)
                            end if
                          end if
                          j = (j + 1)
                        wend
                        if (costf >= 0) then
                          if ((bases((costf + 5)) > 0) or (bases((costf + 13)) <> 0)) then
                            if (bases((costf + 13)) <> 0) then
                              costg = (bases((costf + 14)) \ 256)
                              costw = (bases((costf + 14)) mod 256)
                            else
                              costg = (bases((costf + 12)) \ 256)
                              costw = (bases((costf + 12)) mod 256)
                            end if
                            best = ((costg * 256) + costw)
                            if ((obsidle(i) <> 0) or (ordtag(key) <> best)) then
                              res = attackmove(id, costg, costw)
                              ordtag(key) = best
                              actmoves = (actmoves + 1)
                              call setactorcd(id, 20)
                              aux3 = 1
                            end if
                          else
                            costg = ((bases((costf + 1)) \ 256) + (8 * sidedir))
                            costw = (bases((costf + 1)) mod 256)
                            if (costg < 4) then
                              costg = 4
                            end if
                            if (costg > (mapdim - 4)) then
                              costg = (mapdim - 4)
                            end if
                            if (obsidle(i) <> 0) then
                              if (distance(ux, uy, costg, costw) > 8) then
                                res = attackmove(id, costg, costw)
                                actmoves = (actmoves + 1)
                                call setactorcd(id, 30)
                                aux3 = 1
                              end if
                            end if
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
                if (aux3 = 0) then
                  if (k = 0) then
                    if (actmoves < 18) then
                      call actorready(id)
                      if (subflag <> 0) then
                        if ((flag = 4) and (minecnt > 0)) then
                          if (((obsidle(i) <> 0) or (obsfailed(i) <> 0)) or (ordtag(key) < 65536)) then
                            if ((id mod 2) = 0) then
                              j = (((sweepidx + ((id mod 6) * 5)) + (nowtick \ 300)) mod minecnt)
                              costf = ((id + (nowtick \ 200)) mod 4)
                              costg = (minex(j) - (6 * sidedir))
                              costw = miney(j)
                              if (costf = 1) then
                                costg = (minex(j) + (6 * sidedir))
                              end if
                              if (costf = 2) then
                                costg = minex(j)
                                costw = (miney(j) + 6)
                              end if
                              if (costf = 3) then
                                costg = minex(j)
                                costw = (miney(j) - 6)
                              end if
                            else
                              j = (((id \ 2) + ((nowtick \ 240) * 3)) mod 36)
                              costf = (j mod 6)
                              if (sidedir = 1) then
                                costg = ((mapdim - 10) - (costf * 28))
                              else
                                costg = (10 + (costf * 28))
                              end if
                              costw = (14 + ((j \ 6) * 28))
                            end if
                            if (costg < 5) then
                              costg = 5
                            end if
                            if (costg > (mapdim - 5)) then
                              costg = (mapdim - 5)
                            end if
                            if (costw < 5) then
                              costw = 5
                            end if
                            if (costw > (mapdim - 5)) then
                              costw = (mapdim - 5)
                            end if
                            costf = ((65536 + (costg * 256)) + costw)
                            res = attackmove(id, costg, costw)
                            ordtag(key) = costf
                            actmoves = (actmoves + 1)
                            call setactorcd(id, 30)
                            aux3 = 1
                          end if
                        else
                          if ((((flag = 1) or (flag = 2)) or (flag = 3)) or (flag = 5)) then
                            costg = tx
                            costw = ty
                            if (flag = 1) then
                              if (hallcrisis = 0) then
                                if (proxyid = 0) then
                                  if (distance(ux, uy, starthx, starthy) > 62) then
                                    costg = atkx
                                    costw = atky
                                  end if
                                end if
                              end if
                            end if
                            costf = ((costg * 256) + costw)
                            if (((obsidle(i) <> 0) or (obsfailed(i) <> 0)) or (ordtag(key) <> costf)) then
                              if ((obsidle(i) <> 0) or (obsfailed(i) <> 0)) then
                                if (ordtag(key) = costf) then
                                  if (distance(ux, uy, costg, costw) > 8) then
                                    if ((flag = 3) and ((opphase = 1) or (opphase = 2))) then
                                      oprvnudge = ((oprvnudge + 1) mod 8)
                                    end if
                                    costw = (costw + ((((id mod 2) * 2) - 1) * 4))
                                    if (costw < 4) then
                                      costw = 4
                                    end if
                                    if (costw > (mapdim - 4)) then
                                      costw = (mapdim - 4)
                                    end if
                                  end if
                                end if
                              end if
                              res = attackmove(id, costg, costw)
                              ordtag(key) = costf
                              actmoves = (actmoves + 1)
                              call setactorcd(id, 24)
                              aux3 = 1
                            end if
                          else
                            if (obsidle(i) <> 0) then
                              if (distance(ux, uy, stagex, stagey) > 9) then
                                res = attackmove(id, stagex, stagey)
                                actmoves = (actmoves + 1)
                                call setactorcd(id, 30)
                                aux3 = 1
                              end if
                            end if
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
                if (aux3 = 0) then
                  if (k = 0) then
                    if (actmicro < 3) then
                      if (((i + nowtick) mod 12) = 0) then
                        call actorready(id)
                        if (subflag <> 0) then
                          if (obsidle(i) = 0) then
                            res = combatmicro(id)
                            actmicro = (actmicro + 1)
                          end if
                        end if
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    wend
  end if
end if
sub reservespend(g, w, f)
  subk = (nowtick mod 16)
  spendring((16 + subk)) = (spendring((16 + subk)) + g)
  spendring((32 + subk)) = (spendring((32 + subk)) + w)
  spendring((48 + subk)) = (spendring((48 + subk)) + f)
  spentgoldtot = (spentgoldtot + g)
  spentwoodtot = (spentwoodtot + w)
  spendgold = (spendgold - g)
  if (spendgold < 0) then
    spendgold = 0
  end if
  spendwood = (spendwood - w)
  if (spendwood < 0) then
    spendwood = 0
  end if
  freefood = (freefood - f)
end sub
sub actorready(aid)
  subkey = (aid mod 512)
  if (cmdid(subkey) <> aid) then
    subflag = 1
  else
    if (nowtick >= cmdready(subkey)) then
      subflag = 1
    else
      subflag = 0
    end if
  end if
end sub
sub setactorcd(aid, cdticks)
  subkey = (aid mod 512)
  if (cmdid(subkey) <> aid) then
    cmdid(subkey) = aid
    ordtag(subkey) = 0
    unitrole(subkey) = 0
    unitrole((512 + subkey)) = 0
  end if
  cmdready(subkey) = (nowtick + cdticks)
end sub
sub prodslot(bid)
  subbestidx = (bid mod 128)
  subkey = (-1)
  subbest = (-1)
  subj = 0
  while ((subj < 4) and (subkey < 0))
    subi = (((subbestidx + subj) mod 128) * 16)
    subid = prodtbl(subi)
    if (subid = bid) then
      subkey = subi
      prodtbl((subi + 7)) = nowtick
    else
      if (subbest < 0) then
        if ((subid = 0) or ((nowtick - prodtbl((subi + 7))) > 240)) then
          subbest = subi
        end if
      end if
    end if
    subj = (subj + 1)
  wend
  if (subkey < 0) then
    if (subbest >= 0) then
      subkey = subbest
    else
      subkey = (subbestidx * 16)
    end if
    prodtbl(subkey) = bid
    prodtbl((subkey + 1)) = 0
    prodtbl((subkey + 2)) = 0
    prodtbl((subkey + 3)) = 0
    prodtbl((subkey + 4)) = 0
    prodtbl((subkey + 5)) = 0
    prodtbl((subkey + 6)) = 0
    prodtbl((subkey + 7)) = nowtick
    prodtbl((subkey + 8)) = (-1)
    prodtbl((subkey + 9)) = 0
    prodtbl((subkey + 10)) = 0
  end if
end sub
sub recordmine(mid, mx, my, mg)
  subkey = (mid mod 64)
  if (minehid(subkey) = mid) then
    subj = minehidx(subkey)
    if (subj >= 0) then
      if (subj < minecnt) then
        minex(subj) = mx
        miney(subj) = my
        minegold(subj) = mg
        exit sub
      end if
    end if
  end if
  subj = 0
  subflag = 0
  while ((subj < minecnt) and (subflag = 0))
    if (mineid(subj) = mid) then
      minex(subj) = mx
      miney(subj) = my
      minegold(subj) = mg
      minehid(subkey) = mid
      minehidx(subkey) = subj
      subflag = 1
    end if
    subj = (subj + 1)
  wend
  if (subflag = 0) then
    if (minecnt < 48) then
      mineid(minecnt) = mid
      minex(minecnt) = mx
      miney(minecnt) = my
      minegold(minecnt) = mg
      mineminers(minecnt) = 0
      minevisit(minecnt) = 0
      minevisit((48 + minecnt)) = 0
      mineok(minecnt) = 0
      minehid(subkey) = mid
      minehidx(subkey) = minecnt
      minecnt = (minecnt + 1)
    end if
  end if
end sub
sub recordenemyhall(hid, hown, hx, hy)
  subj = 0
  subflag = 0
  subbestidx = (-1)
  while ((subj < ehcnt) and (subflag = 0))
    if (enemyhalls(subj) = hid) then
      enemyhalls((24 + subj)) = hown
      enemyhalls((48 + subj)) = ((hx * 256) + hy)
      enemyhalls((72 + subj)) = nowtick
      enemyhalls((96 + subj)) = 1
      subflag = 1
    else
      if (enemyhalls((96 + subj)) <> 0) then
        if (enemyhalls(subj) < 0) then
          if (enemyhalls((24 + subj)) = hown) then
            subx = (enemyhalls((48 + subj)) \ 256)
            suby = (enemyhalls((48 + subj)) mod 256)
            if (distance(subx, suby, hx, hy) <= 10) then
              enemyhalls(subj) = hid
              enemyhalls((48 + subj)) = ((hx * 256) + hy)
              enemyhalls((72 + subj)) = nowtick
              subflag = 1
            end if
          end if
        end if
      end if
      if (enemyhalls((96 + subj)) = 0) then
        if (subbestidx < 0) then
          subbestidx = subj
        end if
      end if
    end if
    subj = (subj + 1)
  wend
  if (subflag = 0) then
    if (subbestidx >= 0) then
      enemyhalls(subbestidx) = hid
      enemyhalls((24 + subbestidx)) = hown
      enemyhalls((48 + subbestidx)) = ((hx * 256) + hy)
      enemyhalls((72 + subbestidx)) = nowtick
      enemyhalls((96 + subbestidx)) = 1
    else
      if (ehcnt < 24) then
        enemyhalls(ehcnt) = hid
        enemyhalls((24 + ehcnt)) = hown
        enemyhalls((48 + ehcnt)) = ((hx * 256) + hy)
        enemyhalls((72 + ehcnt)) = nowtick
        enemyhalls((96 + ehcnt)) = 1
        ehcnt = (ehcnt + 1)
      else
        ehoverflow = 1
      end if
    end if
  end if
end sub
sub markresmask(rk)
  if (rk = 0) then
    resqueuedmask = (resqueuedmask or 1)
  end if
  if (rk = 1) then
    resqueuedmask = (resqueuedmask or 2)
  end if
  if (rk = 2) then
    resqueuedmask = (resqueuedmask or 4)
  end if
  if (rk = 3) then
    resqueuedmask = (resqueuedmask or 8)
  end if
  if (rk = 4) then
    resqueuedmask = (resqueuedmask or 16)
  end if
  if (rk = 5) then
    resqueuedmask = (resqueuedmask or 32)
  end if
  if (rk = 6) then
    resqueuedmask = (resqueuedmask or 64)
  end if
end sub
sub scantrainqueue(bid)
  subk = trainingcount(bid)
  subj = 0
  while (subj < subk)
    subid = trainingkind(bid, subj)
    subflag = trainingpaid(bid, subj)
    if (subflag = 0) then
      obsunpaidgold = (obsunpaidgold + unitcostgold(subid))
      obsunpaidwood = (obsunpaidwood + unitcostwood(subid))
    end if
    if (subid = 0) then
      peonqueued = (peonqueued + 1)
      if (subflag <> 0) then
        macropaidpeons = (macropaidpeons + 1)
      end if
    end if
    if (subid = 4) then
      knightqueued = (knightqueued + 1)
    end if
    if (subid = 5) then
      catqueued = (catqueued + 1)
    end if
    if (subid = 6) then
      clericqueued = (clericqueued + 1)
    end if
    subj = (subj + 1)
  wend
end sub
sub scanresearchqueue(bid)
  subid = researchkind(bid)
  if (subid >= 0) then
    call markresmask(subid)
  end if
  subk = queuedresearchcount(bid)
  subj = 0
  while (subj < subk)
    subid = queuedresearchkind(bid, subj)
    if (subid >= 0) then
      call markresmask(subid)
      subcg = 750
      if ((subid = 5) or (researchlevel(subid) >= 1)) then
        subcg = 1500
      end if
      obsunpaidgold = (obsunpaidgold + subcg)
    end if
    subj = (subj + 1)
  wend
end sub
sub dmalliesfocus()
  subj = 0
  while (subj < allycnt)
    if (focuslane = 0) then
      res = sendchat(allies(subj), "H2 F0")
    end if
    if (focuslane = 1) then
      res = sendchat(allies(subj), "H2 F1")
    end if
    if (focuslane = 2) then
      res = sendchat(allies(subj), "H2 F2")
    end if
    subj = (subj + 1)
  wend
end sub
sub dmallieshelp()
  subj = 0
  while (subj < allycnt)
    if (seatrole = 0) then
      res = sendchat(allies(subj), "H2 H0")
    end if
    if (seatrole = 1) then
      res = sendchat(allies(subj), "H2 H1")
    end if
    if (seatrole = 2) then
      res = sendchat(allies(subj), "H2 H2")
    end if
    subj = (subj + 1)
  wend
end sub
sub dmalliesready()
  subj = 0
  while (subj < allycnt)
    if (seatrole = 0) then
      res = sendchat(allies(subj), "H2 R0")
    end if
    if (seatrole = 1) then
      res = sendchat(allies(subj), "H2 R1")
    end if
    if (seatrole = 2) then
      res = sendchat(allies(subj), "H2 R2")
    end if
    subj = (subj + 1)
  wend
end sub
sub dmalliesgo()
  subj = 0
  while (subj < allycnt)
    if (focuslane = 0) then
      res = sendchat(allies(subj), "H2 GO0")
    end if
    if (focuslane = 1) then
      res = sendchat(allies(subj), "H2 GO1")
    end if
    if (focuslane = 2) then
      res = sendchat(allies(subj), "H2 GO2")
    end if
    subj = (subj + 1)
  wend
end sub
sub pickbuilder(ax, ay)
  builderid = 0
  if (peonmaxi < peonmini) then
    exit sub
  end if
  subbest = 999999
  subi = peonmini
  subk = (peonmaxi + 1)
  while (subi < subk)
    if (obssub(subi) = 0) then
      subid = obsid(subi)
      if (subid <> expscoutid) then
        subj = obsstate(subi)
        call actorready(subid)
        if (subflag <> 0) then
          if (subj <> 5) then
            if (subj <> 12) then
              if (subj <> 13) then
                if (subj <> 17) then
                  if (plannedbuildkind(subid) < 0) then
                    if (buildqueuecount(subid) = 0) then
                      subdist = distance(obsx(subi), obsy(subi), ax, ay)
                      if (obscarrying(subi) <> 0) then
                        subdist = (subdist + 80)
                      end if
                      if (macromode <> 0) then
                        if (obsmineassignment(subi) = 0) then
                          if (obsidle(subi) = 0) then
                            subdist = (subdist + 400)
                          end if
                        end if
                      else
                        if (obsmineassignment(subi) <> 0) then
                          subdist = (subdist + 120)
                        end if
                      end if
                      if (obsidle(subi) = 0) then
                        subdist = (subdist + 14)
                      end if
                      if (subdist < subbest) then
                        subbest = subdist
                        builderid = subid
                      end if
                    end if
                  end if
                end if
              end if
            end if
          end if
        end if
      end if
    end if
    subi = (subi + 1)
  wend
end sub
sub tryplacesite(sx, sy, checklane)
  if (placedok <> 0) then
    exit sub
  end if
  pltries = (pltries + 1)
  if ((((sx < 2) or (sy < 2)) or ((sx + sitew) >= (mapdim - 2))) or ((sy + sited) >= (mapdim - 2))) then
    exit sub
  end if
  if (tilevisible(sx, sy) = 0) then
    exit sub
  end if
  if (canplacefor(builderid, wantkind, sx, sy) = 0) then
    exit sub
  end if
  if (checklane <> 0) then
    siteok = 1
    subj = (sx - 1)
    while ((subj <= (sx + sitew)) and (siteok <> 0))
      rsvistile0 = 0
      if (tilevisible(subj, (sy - 1)) <> 0) then
        rsvistile0 = tilepassable(subj, (sy - 1))
      end if
      rsvistile1 = 0
      if (tilevisible(subj, (sy + sited)) <> 0) then
        rsvistile1 = tilepassable(subj, (sy + sited))
      end if
      if ((rsvistile0 = 0) or (rsvistile1 = 0)) then
        siteok = 0
      end if
      subj = (subj + 1)
    wend
    subj = sy
    while ((subj < (sy + sited)) and (siteok <> 0))
      rsvistile0 = 0
      if (tilevisible((sx - 1), subj) <> 0) then
        rsvistile0 = tilepassable((sx - 1), subj)
      end if
      rsvistile1 = 0
      if (tilevisible((sx + sitew), subj) <> 0) then
        rsvistile1 = tilepassable((sx + sitew), subj)
      end if
      if ((rsvistile0 = 0) or (rsvistile1 = 0)) then
        siteok = 0
      end if
      subj = (subj + 1)
    wend
    if (siteok = 0) then
      exit sub
    end if
  end if
  if (macromode <> 0) then
    res = cancel(builderid)
  end if
  res = build(builderid, wantkind, sx, sy)
  call setactorcd(builderid, (estdelay + 14))
  if (builderid = expscoutid) then
    expscoutid = 0
  end if
  placedok = 1
  pllastkind = (-1)
  nextbuildtick = ((nowtick + estdelay) + 4)
  pendbldkind = wantkind
  pendblduntil = ((nowtick + estdelay) + 2)
  pendbldax = sx
  pendblday = sy
  call reservespend(buildcostgold(wantkind), buildcostwood(wantkind), 0)
end sub
sub buildnearanchor(bkind, ax, ay)
  placedok = 0
  if (nowtick < nextbuildtick) then
    exit sub
  end if
  if (pendbldkind = bkind) then
    if (nowtick < pendblduntil) then
      exit sub
    end if
  end if
  if (canbuild(bkind) = 0) then
    exit sub
  end if
  subcg = buildcostgold(bkind)
  subcw = buildcostwood(bkind)
  if ((spendgold < subcg) or (spendwood < subcw)) then
    exit sub
  end if
  if (macromode = 0) then
    if (defgold > 0) then
      subflag = 1
      if ((bkind = 1) or (bkind = 4)) then
        subflag = 0
      end if
      if (bkind = 2) then
        if (raxcnt < 2) then
          subflag = 0
        end if
      end if
      if (bkind = 3) then
        if (millid = 0) then
          if (homeenstr = 0) then
            if (proxyid = 0) then
              subflag = 0
            end if
          end if
        end if
      end if
      if (bkind = 0) then
        if ((hallcnt = 0) or (((homeenstr < 4) and (proxyid = 0)) and (homeemerg = 0))) then
          subflag = 0
        end if
      end if
      if (subflag <> 0) then
        if (((spendgold - defgold) < subcg) or ((spendwood - defwood) < subcw)) then
          exit sub
        end if
      end if
    end if
  end if
  wantkind = bkind
  wantax = ax
  wantay = ay
  builderid = 0
  if (bkind = 0) then
    if (expscoutid <> 0) then
      subi = obsindexof(expscoutid)
      if (subi >= 0) then
        if (distance(obsx(subi), obsy(subi), ax, ay) <= 20) then
          builderid = expscoutid
        end if
      end if
    end if
  end if
  if (builderid = 0) then
    call pickbuilder(ax, ay)
  end if
  if (builderid = 0) then
    exit sub
  end if
  if (bkind = 0) then
    if (tilevisible(ax, ay) = 0) then
      subflag = 0
      if (expscoutid = 0) then
        subflag = 1
      else
        if (obsindexof(expscoutid) < 0) then
          subflag = 1
        end if
      end if
      if (subflag <> 0) then
        expscoutid = builderid
        expscoutx = ax
        expscouty = ay
        expscoutuntil = (nowtick + 320)
        res = moveunit(builderid, ax, ay)
        call setactorcd(builderid, 40)
      end if
      exit sub
    end if
  end if
  sitew = buildwidth(bkind)
  sited = builddepth(bkind)
  if (((bkind <> pllastkind) or (ax <> pllastax)) or (ay <> pllastay)) then
    pllastkind = bkind
    pllastax = ax
    pllastay = ay
    plring = 1
    if (bkind = 0) then
      plring = 0
    end if
    plside = 0
    ploff = 0
  end if
  pltries = 0
  subbest = 14
  if (bkind = 0) then
    subbest = 24
  end if
  while (((plring <= 12) and (placedok = 0)) and (pltries < subbest))
    if (plring = 0) then
      call tryplacesite(ax, ay, 0)
      plring = 1
      plside = 0
      ploff = 0
    else
      subk = (2 * plring)
      if (plside = 0) then
        plx = ((ax - plring) + ploff)
        ply = (ay - plring)
      end if
      if (plside = 1) then
        plx = (ax + plring)
        ply = ((ay - plring) + ploff)
      end if
      if (plside = 2) then
        plx = ((ax + plring) - ploff)
        ply = (ay + plring)
      end if
      if (plside = 3) then
        plx = (ax - plring)
        ply = ((ay + plring) - ploff)
      end if
      if (((bkind = 0) or (bkind = 3)) or (plring > 7)) then
        call tryplacesite(plx, ply, 0)
      else
        call tryplacesite(plx, ply, 1)
      end if
      if (((bkind = 0) and (plring <= 8)) or (plring <= 4)) then
        ploff = (ploff + 1)
      else
        ploff = (ploff + 2)
      end if
      if (ploff >= subk) then
        ploff = 0
        plside = (plside + 1)
        if (plside >= 4) then
          plside = 0
          plring = (plring + 1)
        end if
      end if
    end if
  wend
  if (placedok = 0) then
    if (plring > 12) then
      pllastkind = (-1)
      nextbuildtick = (nowtick + 24)
    end if
  end if
end sub
sub pickbestmine(wx, wy)
  subbestid = 0
  subbest = 999999
  subbestidx = (-1)
  if (macromode <> 0) then
    if (mainmineidx >= 0) then
      if (minegold(mainmineidx) > 0) then
        if (mineminers(mainmineidx) < 6) then
          subbestid = mineid(mainmineidx)
          subbestidx = mainmineidx
          exit sub
        end if
      end if
    end if
    subj = 0
    while (subj < minecnt)
      if (subj <> mainmineidx) then
        if (minegold(subj) > 0) then
          if (mineminers(subj) < 8) then
            subdist = (distance(starthx, starthy, minex(subj), miney(subj)) + (mineminers(subj) * 2))
            if (subdist < subbest) then
              subbest = subdist
              subbestid = mineid(subj)
              subbestidx = subj
            end if
          end if
        end if
      end if
      subj = (subj + 1)
    wend
    if (subbestid <> 0) then
      exit sub
    end if
  end if
  subj = 0
  while (subj < minecnt)
    if (mineok(subj) <> 0) then
      if (mineminers(subj) < 7) then
        subdist = (distance(wx, wy, minex(subj), miney(subj)) + (mineminers(subj) * 8))
        if (subdist < subbest) then
          subbest = subdist
          subbestid = mineid(subj)
          subbestidx = subj
        end if
      end if
    end if
    subj = (subj + 1)
  wend
  if (subbestid = 0) then
    subj = 0
    while (subj < minecnt)
      if (minegold(subj) > 0) then
        if (mineminers(subj) < 8) then
          subdist = distance(wx, wy, minex(subj), miney(subj))
          if (subdist <= 42) then
            if (subdist < subbest) then
              subbest = subdist
              subbestid = mineid(subj)
              subbestidx = subj
            end if
          end if
        end if
      end if
      subj = (subj + 1)
    wend
  end if
end sub
sub tryresearch(bld, rkind, rcost)
  if (bld = 0) then
    exit sub
  end if
  subflag = 0
  if (rkind = 0) then
    if ((resqueuedmask and 1) <> 0) then
      subflag = 1
    end if
  end if
  if (rkind = 1) then
    if ((resqueuedmask and 2) <> 0) then
      subflag = 1
    end if
  end if
  if (rkind = 2) then
    if ((resqueuedmask and 4) <> 0) then
      subflag = 1
    end if
  end if
  if (rkind = 3) then
    if ((resqueuedmask and 8) <> 0) then
      subflag = 1
    end if
  end if
  if (rkind = 4) then
    if ((resqueuedmask and 16) <> 0) then
      subflag = 1
    end if
  end if
  if (rkind = 5) then
    if ((resqueuedmask and 32) <> 0) then
      subflag = 1
    end if
  end if
  if (rkind = 6) then
    if ((resqueuedmask and 64) <> 0) then
      subflag = 1
    end if
  end if
  if (subflag <> 0) then
    exit sub
  end if
  call prodslot(bld)
  if (nowtick < prodtbl((subkey + 1))) then
    exit sub
  end if
  if (prodtbl((subkey + 8)) = rkind) then
    if (nowtick < prodtbl((subkey + 9))) then
      exit sub
    end if
  end if
  if (spendgold < rcost) then
    exit sub
  end if
  if (defgold > 0) then
    if (((homeenstr > 0) or (proxyid <> 0)) or (homeemerg <> 0)) then
      if ((spendgold - defgold) < rcost) then
        exit sub
      end if
    end if
  end if
  if (((researchkind(bld) >= 0) or (queuedresearchcount(bld) > 0)) or (trainingcount(bld) > 0)) then
    exit sub
  end if
  if (canqueueresearch(bld, rkind) <> 0) then
    res = queueresearch(bld, rkind)
    prodtbl((subkey + 1)) = ((nowtick + estdelay) + 5)
    prodtbl((subkey + 8)) = rkind
    prodtbl((subkey + 9)) = ((nowtick + estdelay) + 3)
    call markresmask(rkind)
    call reservespend(rcost, 0, 0)
  end if
end sub
sub trytrainunit(bld, ukind)
  subflag = 0
  if (bld = 0) then
    exit sub
  end if
  call prodslot(bld)
  if (nowtick < prodtbl((subkey + 1))) then
    exit sub
  end if
  subk = trainingcount(bld)
  if (subk >= 2) then
    exit sub
  end if
  if (subk = 1) then
    if (trainingticks(bld) > (estdelay + 6)) then
      exit sub
    end if
  end if
  subcg = unitcostgold(ukind)
  subcw = unitcostwood(ukind)
  subcf = unitfood(ukind)
  if (freefood < subcf) then
    exit sub
  end if
  if (subcg > 0) then
    if ((spendgold - resgold) < subcg) then
      exit sub
    end if
  end if
  if (subcw > 0) then
    if ((spendwood - reswood) < subcw) then
      exit sub
    end if
  end if
  if (canqueuetrain(bld, ukind) <> 0) then
    res = queuetrain(bld, ukind)
    prodtbl((subkey + 1)) = ((nowtick + estdelay) + 4)
    call reservespend(subcg, subcw, subcf)
    subflag = 1
  end if
end sub
sub picknextsweepmine()
  subbest = 2000000000
  subbestidx = (-1)
  subj = 0
  while (subj < minecnt)
    subk = ((subj + (seatrole * 11)) mod minecnt)
    subx = minevisit(subk)
    subdist = minevisit((48 + subk))
    if ((((subdist and 6) = 6) or ((subdist and 10) = 10)) or ((subdist and 12) = 12)) then
      subx = (subx + 400)
    end if
    if (((sidedir = 1) and (minex(subk) < (mapdim \ 2))) or ((sidedir = (-1)) and (minex(subk) > (mapdim \ 2)))) then
      subx = (subx + 3500)
    end if
    suby = miney(subk)
    subid = 1
    if (suby < 68) then
      subid = 0
    end if
    if (suby > 112) then
      subid = 2
    end if
    if (enlive((enemyoffset + subid)) = 0) then
      subx = (subx + 2000)
    end if
    subflag = 0
    if (seatrole = subid) then
      subflag = 1
    end if
    if (subflag = 0) then
      subx = (subx + 900)
    end if
    if (subx < subbest) then
      subbest = subx
      subbestidx = subk
    end if
    subj = (subj + 1)
  wend
  if (subbestidx >= 0) then
    sweepidx = subbestidx
    sweepx = minex(subbestidx)
    sweepy = miney(subbestidx)
    sweepsince = nowtick
  end if
end sub
